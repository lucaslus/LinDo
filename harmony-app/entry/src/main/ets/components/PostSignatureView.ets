import { fileIo } from '@kit.CoreFileKit';
import { EchImageCache } from '../core/network/EchImageCache';
import { webview } from '@kit.ArkWeb';
import { deviceInfo } from '@kit.BasicServicesKit';
import { EchImage } from './EchImage';
import { EchGatewayBridge } from '../core/network/EchGatewayBridge';
import {
  AnimatedSignatureSlotPool,
  buildSignatureWebViewDocument,
  isAllowedSignatureWebViewRequestUrl,
  normalizeAndClassifySignature,
  NormalizedPostSignature,
  isDirectSignatureImageAssetHref,
  isSignatureSvgDocument,
  isSignatureSvgResource,
  signatureLoadFailed,
  SIGNATURE_DOCUMENT_URL,
  SIGNATURE_SAFE_HTTPS_BASE_URL
} from '../core/render/PostSignatureClassifier';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import { APP_STORAGE_READER_SCROLLING } from '../ui/layout/LayoutMetrics';

/**
 * 楼层个人签名（`user_signature`）展示组件（1:1 对齐 Android `PostSignatureView.kt` v1.1.64）：
 * - 沉浸阅读模式开启时自动隐藏；
 * - 动态签名独立于 `enableAnimations`（仅受 `playAnimatedSignatures`、非轻量主题、前台状态与停滚 240ms 控制）；
 * - 辅助沙箱 `Web` 严禁以 `https://linux.do/` 为 baseUrl 或请求 `linux.do` 子资源，加载完成前保持透明显示静态回退，遇任意错误静默降级静态回退。
 */
@Component
export struct PostSignatureView {
  @Prop postId: number = 0;
  @Prop @Watch('onSignaturePropsChanged') userSignature: string = '';
  @Prop @Watch('onSignaturePropsChanged') isDeletedPostHint: boolean = false;
  @Prop @Watch('onSignaturePropsChanged') showPostSignatures: boolean = true;
  @Prop @Watch('onSignaturePropsChanged') playAnimatedSignatures: boolean = true;
  @Prop @Watch('onSignaturePropsChanged') enableAnimations: boolean = false;
  @Prop @Watch('onSignaturePropsChanged') immersiveReaderActive: boolean = false;
  @Prop @Watch('onSignaturePropsChanged') isListScrolling: boolean = false;
  @Prop @Watch('onThemeChanged') palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @StorageProp('lindoAppInForeground') @Watch('onSignaturePropsChanged') private appInForeground: boolean = true;
  @StorageProp(APP_STORAGE_READER_SCROLLING) @Watch('onSignaturePropsChanged') private readerListScrolling: boolean = false;
  onOpenLink: (url: string) => void = () => {};

  @State private isInViewport: boolean = false;
  @State private acquiredSlotToken: number = 0;
  @State private webFailed: boolean = false;
  @State private webReady: boolean = false;
  @State private normalized: NormalizedPostSignature = new NormalizedPostSignature();

  private webController: webview.WebviewController | null = null;
  private webControllerAttached: boolean = false;
  private loadedDocKey: string = '';
  private lastRawSig: string = '';
  private slotAcquireTimerId: number = -1;
  private disposed: boolean = false;

  private ensureWebController(): webview.WebviewController {
    if (this.webController === null) {
      this.webController = new webview.WebviewController();
    }
    return this.webController;
  }

  aboutToAppear(): void {
    this.disposed = false;
    this.recomputeNormalized();
    this.reconcileSlot();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.clearSlotAcquireTimer();
    this.releaseSlotIfHeld();
    this.webControllerAttached = false;
    this.loadedDocKey = '';
  }

  private clearSlotAcquireTimer(): void {
    if (this.slotAcquireTimerId >= 0) {
      clearTimeout(this.slotAcquireTimerId);
      this.slotAcquireTimerId = -1;
    }
  }

  private onSignaturePropsChanged(): void {
    this.recomputeNormalized();
    this.reconcileSlot();
  }

  private onThemeChanged(): void {
    if (this.webFailed) {
      this.webFailed = false;
      this.reconcileSlot();
    }
    if (this.shouldRenderAnimatedWeb()) {
      this.loadSignatureHtmlIntoWeb();
    }
  }

  private recomputeNormalized(): void {
    const raw: string = this.userSignature.trim();
    if (raw === this.lastRawSig) {
      return;
    }
    this.lastRawSig = raw;
    this.webFailed = false;
    this.webReady = false;
    this.loadedDocKey = '';
    this.normalized = normalizeAndClassifySignature(raw);
    if (this.shouldRenderAnimatedWeb()) {
      this.loadSignatureHtmlIntoWeb();
    }
  }

  private isDeletedPost(): boolean {
    return this.isDeletedPostHint;
  }

  private shouldDisplaySignature(): boolean {
    if (this.immersiveReaderActive || !this.showPostSignatures) {
      return false;
    }
    if (this.isDeletedPost()) {
      return false;
    }
    return this.normalized.kind !== 'empty';
  }

  private allowAnimated(): boolean {
    return this.playAnimatedSignatures && !this.palette.isLightweight && this.appInForeground;
  }

  private shouldWantAnimatedSlot(): boolean {
    return this.shouldDisplaySignature() &&
      this.allowAnimated() &&
      this.normalized.kind === 'animated_svg' &&
      this.isInViewport &&
      !this.webFailed;
  }

  private shouldRenderAnimatedWeb(): boolean {
    return this.acquiredSlotToken > 0 && this.shouldWantAnimatedSlot();
  }

  private degradeToFallback(): void {
    this.webReady = false;
    this.webFailed = true;
    this.clearSlotAcquireTimer();
    this.releaseSlotIfHeld();
    if (this.webControllerAttached && this.webController !== null) {
      try {
        this.webController.stop();
      } catch (_err) {
        // ignore
      }
    }
  }

  private releaseSlotIfHeld(): void {
    if (this.acquiredSlotToken > 0) {
      AnimatedSignatureSlotPool.release(this.acquiredSlotToken);
      this.acquiredSlotToken = 0;
    }
    this.webReady = false;
    this.webControllerAttached = false;
    this.loadedDocKey = '';
  }

  private reconcileSlot(): void {
    const scrollingNow: boolean = this.isListScrolling || this.readerListScrolling;
    const wantSlot: boolean = this.shouldWantAnimatedSlot();
    if (!wantSlot) {
      if (this.slotAcquireTimerId < 0 && this.acquiredSlotToken === 0) {
        return;
      }
      this.clearSlotAcquireTimer();
      this.releaseSlotIfHeld();
      return;
    }
    if (scrollingNow) {
      // Pause acquiring NEW ArkWeb surfaces during active fling, but keep mounted viewport Web alive until scrolled offscreen.
      this.clearSlotAcquireTimer();
      return;
    }
    if (this.acquiredSlotToken > 0 || this.slotAcquireTimerId >= 0) {
      return;
    }
    // 停滚稳定 240ms 后再按需挂载 GPU 合成 WebView，快速滑帖过程 0 WebView 创建开销
    this.slotAcquireTimerId = setTimeout(() => {
      this.slotAcquireTimerId = -1;
      if (this.disposed || this.isListScrolling || this.readerListScrolling ||
        !this.shouldWantAnimatedSlot() || this.acquiredSlotToken > 0) {
        return;
      }
      this.acquiredSlotToken = AnimatedSignatureSlotPool.tryAcquire();
    }, 240);
  }

  private loadSignatureHtmlIntoWeb(): void {
    if (!this.webControllerAttached || this.webController === null || this.normalized.sanitizedHtml.length === 0) {
      return;
    }
    const docKey: string = (this.palette.isDark ? 'dark|' : 'light|') + this.normalized.sanitizedHtml;
    if (docKey === this.loadedDocKey) {
      return;
    }
    this.webReady = false;
    try {
      this.webController.loadUrl(SIGNATURE_DOCUMENT_URL);
      this.loadedDocKey = docKey;
    } catch (_err) {
      this.degradeToFallback();
    }
  }

  private localResponse(url: string, main: boolean): WebResourceResponse | null {
    let content: string = '';
    if (main && url === SIGNATURE_DOCUMENT_URL) {
      content = buildSignatureWebViewDocument(this.normalized.sanitizedHtml, this.palette.isDark);
    } else if (!main && isSignatureSvgResource(url)) {
      try {
        const path: string = EchImageCache.getCachedFilePath(url.split('#')[0]);
        if (path.length === 0 || fileIo.statSync(path).size > 512 * 1024) {
          return null;
        }
        content = fileIo.readTextSync(path);
        if (!isSignatureSvgDocument(content)) {
          return null;
        }
      } catch (_err) {
        return null;
      }
    } else {
      return null;
    }
    const resp: WebResourceResponse = new WebResourceResponse();
    resp.setResponseData(content);
    resp.setResponseEncoding('utf-8');
    resp.setResponseMimeType(main ? 'text/html' : 'image/svg+xml');
    resp.setResponseCode(200);
    resp.setReasonMessage('OK');
    resp.setResponseHeader([{ headerKey: 'Cache-Control', headerValue: 'no-store' }]);
    resp.setResponseIsReady(true);
    return resp;
  }

  @Builder
  private renderStaticFallback() {
    Column({ space: 3 }) {
      if (this.normalized.resolveStaticImageUrl(this.palette.isDark).length > 0) {
        Row() {
          EchImage({
            url: this.normalized.resolveStaticImageUrl(this.palette.isDark),
            maxImgHeight: this.normalized.plainTextFallback.length > 0 ? 42 : 58,
            fit: ImageFit.Contain,
            radiusVp: 4,
            placeholderBg: '#00000000',
            enableAnimations: this.allowAnimated(),
            isDarkSurface: this.palette.isDark,
            allowRecoveryAutoResume: true
          })
        }
        .width('100%')
        .constraintSize({ maxHeight: this.normalized.plainTextFallback.length > 0 ? 42 : 58 })
        .justifyContent(FlexAlign.Start)
        .alignItems(VerticalAlign.Center)
        .clip(true)
      }
      if (this.normalized.plainTextFallback.length > 0) {
        Text(this.normalized.plainTextFallback)
          .fontSize(11.8)
          .lineHeight(16)
          .fontColor(this.palette.inkTertiary)
          .maxLines(this.normalized.resolveStaticImageUrl(this.palette.isDark).length > 0 ? 1 : 2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
    }
    .width('100%')
    .constraintSize({ maxHeight: 60 })
    .alignItems(HorizontalAlign.Start)
    .onClick(() => {
      if (this.normalized.primaryLinkUrl.length > 0) {
        this.onOpenLink(this.normalized.primaryLinkUrl);
      }
    })
  }

  build() {
    if (this.shouldDisplaySignature()) {
      Column({ space: 0 }) {
        Divider()
          .color(withHexAlpha(this.palette.hairline, '8C'))
          .strokeWidth(0.5)
          .margin({ bottom: 7 })

        if (this.shouldRenderAnimatedWeb()) {
          Stack({ alignContent: Alignment.Center }) {
            if (!this.webReady) {
              this.renderStaticFallback()
            }

            Web({ src: 'about:blank', controller: this.ensureWebController() })
              .width('100%')
              .height(58)
              .opacity(this.webReady ? 1.0 : 0.0)
              .backgroundColor(Color.Transparent)
              .javaScriptAccess(false)
              .fileAccess(false)
              .domStorageAccess(false)
              .databaseAccess(false)
              .zoomAccess(false)
              .mixedMode(MixedMode.None)
              .cacheMode(CacheMode.Online)
              .onControllerAttached(() => {
                this.webControllerAttached = true;
                this.loadSignatureHtmlIntoWeb();
              })
              .onInterceptRequest((event) => {
                if (event === undefined) {
                  return null;
                }
                return this.localResponse(event.request.getRequestUrl(), event.request.isMainFrame());
              })
              .onLoadIntercept((event) => {
                if (event === undefined) {
                  return false;
                }
                const reqUrl: string = event.data.getRequestUrl().trim();
                const isMain: boolean = event.data.isMainFrame();
                if (isMain) {
                  if (!event.data.isRedirect() && isAllowedSignatureWebViewRequestUrl(reqUrl, true)) {
                    return false;
                  }
                  const lower: string = reqUrl.toLowerCase();
                  if (lower.startsWith('https://') || lower.startsWith('http://')) {
                    if (!isDirectSignatureImageAssetHref(reqUrl) && this.normalized.primaryLinkUrl.length > 0) {
                      this.onOpenLink(reqUrl);
                    }
                  } else {
                    this.degradeToFallback();
                  }
                  return true;
                }
                return !isAllowedSignatureWebViewRequestUrl(reqUrl, false);
              })
              .onPageEnd((event) => {
                const url: string = event !== undefined ? event.url.trim().toLowerCase() : '';
                if (!this.webFailed && url === SIGNATURE_DOCUMENT_URL) {
                  this.webReady = true;
                }
              })
              .onErrorReceive((event) => {
                if (event !== undefined && signatureLoadFailed(event.request.getRequestUrl(), event.request.isMainFrame())) {
                  this.degradeToFallback();
                }
              })
              .onHttpErrorReceive((event) => {
                if (event !== undefined && event.response.getResponseCode() >= 400 &&
                  signatureLoadFailed(event.request.getRequestUrl(), event.request.isMainFrame())) {
                  this.degradeToFallback();
                }
              })
              .onSslErrorEvent((event) => {
                const targetUrl: string = event.url.length > 0 ? event.url : SIGNATURE_SAFE_HTTPS_BASE_URL;
                const chain: Array<Uint8Array> | undefined = deviceInfo.sdkApiVersion >= 20 ? event.certChainData : undefined;
                if (EchGatewayBridge.verifyGatewaySslCert(targetUrl, chain)) {
                  event.handler.handleConfirm();
                } else {
                  event.handler.handleCancel();
                  if (signatureLoadFailed(targetUrl, targetUrl === SIGNATURE_DOCUMENT_URL)) {
                    this.degradeToFallback();
                  }
                }
              })
              .onRenderExited(() => {
                this.degradeToFallback();
              })

            if (this.normalized.primaryLinkUrl.length > 0) {
              Column()
                .width('100%')
                .height(58)
                .backgroundColor('#00000000')
                .onClick(() => {
                  this.onOpenLink(this.normalized.primaryLinkUrl);
                })
            }
          }
          .width('100%')
          .constraintSize({ maxHeight: 60 })
          .clip(true)
        } else {
          this.renderStaticFallback()
        }
      }
      .width('100%')
      .padding({ top: 10 })
      .constraintSize({ maxHeight: 68 })
      .clip(true)
      .onVisibleAreaChange([0.05], (isVisible: boolean, currentRatio: number) => {
        const nextVisible: boolean = isVisible && currentRatio >= 0.05;
        if (nextVisible !== this.isInViewport) {
          this.isInViewport = nextVisible;
          this.reconcileSlot();
        }
      })
    }
  }
}
