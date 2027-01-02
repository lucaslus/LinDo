import { webview } from '@kit.ArkWeb';
import { deviceInfo } from '@kit.BasicServicesKit';
import { ArkWebApiBridge } from '../core/network/ArkWebApiBridge';
import { EchGatewayBridge } from '../core/network/EchGatewayBridge';
import { LindoDiscourseClient } from '../core/network/LindoDiscourseClient';
import {
  APP_STORAGE_BRIDGE_MASK_DARK,
  APP_STORAGE_BRIDGE_MASK_MESSAGE,
  APP_STORAGE_BRIDGE_MASK_VISIBLE,
  APP_STORAGE_BRIDGE_MODAL_LOADING,
  APP_STORAGE_BRIDGE_MODAL_LOGIN,
  APP_STORAGE_BRIDGE_MODAL_URL,
  APP_STORAGE_BRIDGE_MODAL_VISIBLE,
  APP_STORAGE_BRIDGE_RESCUE_LABEL,
  APP_STORAGE_BRIDGE_RESCUE_MODE,
  APP_STORAGE_BRIDGE_RESCUE_REASON,
  APP_STORAGE_BRIDGE_RESCUE_VISIBLE,
  APP_STORAGE_BRIDGE_RESCUE_VPN_YIELDED,
  HarmonyLindoWebViewHost,
} from '../core/network/HarmonyLindoWebViewHost';
import { DiagnosticLogger } from '../core/diagnostics/DiagnosticLogger';
import { WebBridgeContract } from '../core/network/WebBridgeContract';
import { buildLinDoPalette } from '../core/theme/LinDoPalette';
import { LinDoIcon } from './LinDoIcon';
import { VerificationFaqSheetDialog } from '../ui/VerificationFaqControls';
import {
  APP_STORAGE_BOTTOM_AVOID_VP,
  APP_STORAGE_LEFT_AVOID_VP,
  APP_STORAGE_RIGHT_AVOID_VP,
  APP_STORAGE_TOP_AVOID_VP,
  BackNavigationBridge,
} from '../ui/layout/LayoutMetrics';

/**
 * 统一单实例常驻 ArkWeb 宿主（对齐 Android 单 WebView reparent 与 macOS/iOS 单 WKWebView 显隐模型）：
 * - 空闲/隐藏态：保持 `1×1 opacity(0.01) HitTestMode.None zIndex(0)`（避免渲染剔除导致定时器/JS 节流）；
 * - 当 Rust `BridgeEngine` 发出 `"show"` 指令时：`bridgeModalVisible` 置为 `true`，同一个已挂载 `Web`
 *   实例直接原地展开为全屏验证/登录面板（`zIndex(999)` + 顶栏 + 一键切换内置直连 + 过盾 404 防露底遮罩），
 *   零 WebView 销毁重建、零双 WebView 分脑；
 * - `"hide"` 或用户点击关闭时原地折叠回隐蔽常驻态。
 */
@Component
export struct HiddenApiWebHost {
  private controller: webview.WebviewController = new webview.WebviewController();
  private bridge: ArkWebApiBridge = ArkWebApiBridge.shared();
  private bootstrapHttpChallenged: boolean = false;
  private pageEpoch: number = 0;

  @StorageProp(APP_STORAGE_TOP_AVOID_VP) topAvoidVp: number = 0;
  @StorageProp(APP_STORAGE_BOTTOM_AVOID_VP) bottomAvoidVp: number = 0;
  @StorageProp(APP_STORAGE_LEFT_AVOID_VP) leftAvoidVp: number = 0;
  @StorageProp(APP_STORAGE_RIGHT_AVOID_VP) rightAvoidVp: number = 0;
  @StorageLink(APP_STORAGE_BRIDGE_MODAL_VISIBLE) @Watch('onBridgeModalVisibleChanged') bridgeModalVisible: boolean = false;
  @StorageLink(APP_STORAGE_BRIDGE_MODAL_LOGIN) bridgeModalLogin: boolean = false;
  @StorageLink(APP_STORAGE_BRIDGE_MASK_VISIBLE) bridgeMaskVisible: boolean = false;
  @StorageLink(APP_STORAGE_BRIDGE_MASK_MESSAGE) bridgeMaskMessage: string = '';
  @StorageLink(APP_STORAGE_BRIDGE_MASK_DARK) bridgeMaskDark: boolean = true;
  @StorageLink(APP_STORAGE_BRIDGE_RESCUE_VISIBLE) bridgeRescueVisible: boolean = false;
  @StorageLink(APP_STORAGE_BRIDGE_RESCUE_MODE) bridgeRescueMode: string = '';
  @StorageLink(APP_STORAGE_BRIDGE_RESCUE_VPN_YIELDED) bridgeRescueVpnYielded: boolean = false;
  @StorageLink(APP_STORAGE_BRIDGE_RESCUE_LABEL) bridgeRescueLabel: string = '';
  @StorageLink(APP_STORAGE_BRIDGE_RESCUE_REASON) bridgeRescueReason: string = 'widget_blocked';
  @StorageLink(APP_STORAGE_BRIDGE_MODAL_URL) bridgeModalUrl: string = '';
  @StorageLink(APP_STORAGE_BRIDGE_MODAL_LOADING) @Watch('onBridgeLoadingChanged') bridgeModalLoading: boolean = false;
  @State private switchingRescueMode: boolean = false;
  @State private showVerifyFaqDialog: boolean = false;
  @State private loadingSweepRatio: number = -0.35;
  private loadingSweepMounted: boolean = false;
  private backInterceptorId: number = 0;

  private onBridgeModalVisibleChanged(): void {
    if (!this.bridgeModalVisible && this.showVerifyFaqDialog) {
      this.showVerifyFaqDialog = false;
    }
  }

  private onBridgeLoadingChanged(): void {
    if (!this.loadingSweepMounted) {
      return;
    }
    if (this.bridgeModalLoading) {
      this.startLoadingSweep();
    } else {
      try {
        this.getUIContext().animateTo({ duration: 0, iterations: 1 }, () => {
          this.loadingSweepRatio = -0.35;
        });
      } catch (_err) {
        this.loadingSweepRatio = -0.35;
      }
    }
  }

  private startLoadingSweep(): void {
    try {
      this.getUIContext().animateTo({ duration: 0, iterations: 1 }, () => {
        this.loadingSweepRatio = -0.35;
      });
      this.getUIContext().animateTo(
        { duration: 1100, curve: Curve.EaseInOut, iterations: -1, playMode: PlayMode.Normal },
        () => {
          this.loadingSweepRatio = 1.05;
        }
      );
    } catch (_err) {
      this.loadingSweepRatio = 0.2;
    }
  }

  aboutToAppear(): void {
    this.backInterceptorId = BackNavigationBridge.register((): boolean => {
      if (this.bridgeModalVisible && this.showVerifyFaqDialog) {
        this.showVerifyFaqDialog = false;
        return true;
      }
      return false;
    }, 110);
    try {
      webview.WebCookieManager.putAcceptCookieEnabled(true);
      webview.WebCookieManager.putAcceptThirdPartyCookieEnabled(true);
    } catch (_err) {
      // ignore
    }
    this.bridge.setLifecycleHooks(
      (paused: boolean) => {
        try {
          if (paused) {
            this.controller.onInactive();
          } else {
            this.controller.onActive();
          }
        } catch (_err) {
          // ignore if controller not yet attached
        }
      },
      (reason: string) => {
        this.bootstrapHttpChallenged = false;
        DiagnosticLogger.info('NETWORK', 'ApiBridge', 'HiddenApiWebHost reset bootstrap state for recycle=' + reason);
      }
    );
  }

  aboutToDisappear(): void {
    if (this.backInterceptorId > 0) {
      BackNavigationBridge.unregister(this.backInterceptorId);
      this.backInterceptorId = 0;
    }
    this.pageEpoch += 1;
    this.bridge.setLifecycleHooks(null, null);
    this.bridge.detachController(this.controller);
  }

  private async probeOrigin(url: string, retryIndex: number = 0): Promise<void> {
    const epoch: number = this.pageEpoch;
    const bridgeManaged: boolean = HarmonyLindoWebViewHost.shared().isRegistered();
    if (bridgeManaged) {
      if (!HarmonyLindoWebViewHost.shouldRunBridgeDocumentJsProbes(
        url,
        retryIndex === 0 && HarmonyLindoWebViewHost.shared().isMainFrameChallengeActive()
      )) {
        // Keep `/challenge`, `/login`, `/session/otp`, and HTTP 403/429/503 challenge documents
        // completely untouched by host JS probes while allowing non-`/challenge` HTTP 200 DOM
        // retries (retryIndex >= 1) to promote `interactiveRequired` when needed.
        this.bridge.markOriginLeftValidHost(url);
        return;
      }
      // BridgeEngine 统一托管时绝不清空 Turnstile 挑战 DOM，只检测并上报真实挑战/交互态
      try {
        const res: string = await this.controller.runJavaScript(
          '(function(){try{if(!window.location||window.location.origin!=="https://linux.do")return "bad_origin";' +
            'if(document.querySelector("#data-preloaded, header.d-header"))return "ok";' +
            'var turnstileEl=document.querySelector(".cf-turnstile,iframe[src*=\'challenges.cloudflare.com\']");' +
            'var hasTurnstile=false;' +
            'if(turnstileEl){var rect=turnstileEl.getBoundingClientRect?turnstileEl.getBoundingClientRect():null;' +
            'var cs=window.getComputedStyle?window.getComputedStyle(turnstileEl):null;' +
            'var vis=!cs||(cs.display!=="none"&&cs.visibility!=="hidden"&&cs.opacity!=="0");' +
            'hasTurnstile=vis&&(!rect||(rect.width>2&&rect.height>2));}' +
            'var t=(document.title||"").trim();' +
            'var ch=hasTurnstile||Boolean(document.querySelector("#challenge-running,#challenge-stage,#challenge-form"))||' +
            '/^(Just a moment|请稍候|Attention Required|Security Check)/i.test(t);' +
            'if(ch)return hasTurnstile?"interactive":"challenge";' +
            'return "ok";}catch(_){return "bad_origin";}})()'
        );
        if (epoch !== this.pageEpoch) {
          return;
        }
        if (res.includes('interactive')) {
          this.bridge.markOriginLeftValidHost(url);
          HarmonyLindoWebViewHost.shared().noteModalChallengeDetected(true);
        } else if (res.includes('challenge')) {
          this.bridge.markOriginLeftValidHost(url);
          HarmonyLindoWebViewHost.shared().noteModalChallengeDetected(false);
          if (retryIndex < 3) {
            const delayMs: number = retryIndex === 0 ? 1100 : (retryIndex === 1 ? 1500 : 1900);
            setTimeout(() => {
              if (epoch === this.pageEpoch &&
                HarmonyLindoWebViewHost.shared().isMainFrameChallenged() &&
                !HarmonyLindoWebViewHost.shared().isInteractiveRequired()) {
                this.probeOrigin(url, retryIndex + 1);
              }
            }, delayMs);
          }
        } else if (res.includes('ok')) {
          HarmonyLindoWebViewHost.shared().noteOriginProbeClean(url);
          if (!HarmonyLindoWebViewHost.isChallengeOrAuthPathUrl(url) &&
            !HarmonyLindoWebViewHost.shared().isOrigin404OrError() &&
            !HarmonyLindoWebViewHost.shared().isBridgeModalVisible()) {
            this.bridge.markOriginCommitted(url);
          }
        }
      } catch (_err) {
        // ignore transient probe error during rapid navigation
      }
      return;
    }

    const forceNeutralize: string = this.bootstrapHttpChallenged ? 'true' : 'false';
    try {
      const res: string = await this.controller.runJavaScript(
        '(function(){try{if(!window.location||window.location.origin!=="https://linux.do")return "bad_origin";' +
          'var t=(document.title||"").trim();' +
          'var ch=' + forceNeutralize + '||Boolean(document.querySelector("#challenge-running,#challenge-stage,#challenge-form,.cf-turnstile,iframe[src*=\'challenges.cloudflare.com\']"))||' +
          '/^(Just a moment|请稍候|Attention Required|Security Check)/i.test(t);' +
          'if(ch){if(document&&document.documentElement){document.documentElement.innerHTML="<head><title>LinDo Bridge</title></head><body></body>";}' +
          'window.__lindoCsrf=null;window.__lindoCsrfPromise=null;return "challenge";}' +
          'return "ok";}catch(_){return "bad_origin";}})()'
      );
      if (epoch !== this.pageEpoch) {
        return;
      }
      if (res.includes('challenge')) {
        this.bridge.markOriginChallenge();
      } else if (res.includes('ok')) {
        this.bridge.markOriginCommitted(url);
      } else {
        this.bridge.markOriginFailed('origin_mismatch_after_page_end');
      }
    } catch (_err) {
      if (epoch !== this.pageEpoch) {
        return;
      }
      this.bridge.markOriginFailed('eval_origin_failed');
    }
  }

  private reloadBridgeWeb(): void {
    try {
      const liveUrl: string = (this.controller.getUrl() ?? '').trim();
      if (HarmonyLindoWebViewHost.isLiveReloadableLinuxDoUrl(liveUrl)) {
        HarmonyLindoWebViewHost.shared().notePageBegin(liveUrl);
        this.controller.refresh();
      } else {
        const target: string = HarmonyLindoWebViewHost.shared().getReloadTargetUrl(this.bridgeModalLogin);
        HarmonyLindoWebViewHost.shared().notePageBegin(target);
        this.controller.loadUrl(target);
      }
    } catch (_err) {
      // ignore
    }
  }

  private async switchNetworkModeAndReload(targetMode: string): Promise<void> {
    if (this.switchingRescueMode || targetMode.trim().length === 0) {
      return;
    }
    const normalized: string = (targetMode === 'ech_force_direct' || targetMode === 'system_default')
      ? targetMode
      : 'smart_auto';
    this.switchingRescueMode = true;
    try {
      await EchGatewayBridge.setRoutingMode(normalized).catch(() => {
        // ignore transient routing store error
      });
      await EchGatewayBridge.awaitReconcileAndProxyReady(2500).catch(() => false);
      if (HarmonyLindoWebViewHost.shared().isRegistered()) {
        const args: Record<string, Object> = {};
        args['targetMode'] = normalized;
        await LindoDiscourseClient.invokeCoreAsync('switch_site_window_network_mode', args).catch(() => {
          this.reloadBridgeWeb();
        });
      } else {
        this.reloadBridgeWeb();
      }
    } finally {
      this.switchingRescueMode = false;
    }
  }

  private resolvedRescueHintText(): string {
    if (this.bridgeRescueMode.length === 0 && this.bridgeRescueVpnYielded) {
      return '当前 VPN 拦截了直连，请切为全局代理模式后重试';
    }
    if (this.bridgeRescueMode.length === 0 && this.bridgeRescueReason === 'challenge_loop') {
      return '验证反复跳转或触发限流，请在代理软件固定单节点并稍候重试';
    }
    if (this.bridgeRescueMode.length === 0) {
      return '验证码加载较慢，请检查代理节点后点右上角刷新';
    }
    if (this.bridgeRescueReason === 'challenge_loop') {
      return '验证反复跳转，可切换线路重试';
    }
    return '当前线路验证较慢，可切换重试';
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // Permanently mounted scrim (child 0) so the sibling Column hosting `Web` (child 1)
      // NEVER shifts child index and ArkUI never recreates/destroys the single live ArkWeb.
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.bridgeMaskDark ? '#99000000' : '#6B000000')
        .visibility(this.bridgeModalVisible && !this.bridgeModalLogin ? Visibility.Visible : Visibility.None)
        .hitTestBehavior(this.bridgeModalVisible && !this.bridgeModalLogin ? HitTestMode.Default : HitTestMode.None)
        .onClick(() => {
          if (this.bridgeModalVisible && !this.bridgeModalLogin) {
            HarmonyLindoWebViewHost.shared().noteModalDismissedByUser();
          }
        })

      Column() {
        if (this.bridgeModalVisible) {
          Row({ space: 6 }) {
            Row() {
              Text('关闭')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.bridgeMaskDark ? '#9CA3AF' : '#6B7280')
                .maxLines(1)
            }
            .constraintSize({ minHeight: 44, minWidth: 44 })
            .padding({ left: 8, right: 8 })
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              HarmonyLindoWebViewHost.shared().noteModalDismissedByUser();
            })

            Column({ space: 2 }) {
              Text(this.bridgeModalLogin ? '登录 LINUX DO' : '安全确认')
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.bridgeMaskDark ? '#F3F4F6' : '#18181B')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(this.bridgeModalUrl.replace(/^https?:\/\//, '') || 'linux.do')
                .fontSize(11)
                .fontColor(this.bridgeMaskDark ? '#9CA3AF' : '#6B7280')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Stack({ alignContent: Alignment.Center }) {
              LinDoIcon({
                name: 'InfoCircle',
                sizeVp: 18,
                color: this.bridgeMaskDark ? '#9CA3AF' : '#6B7280'
              })
            }
            .width(44)
            .height(44)
            .accessibilityText('登录与验证常见问题')
            .onClick(() => {
              this.showVerifyFaqDialog = true;
            })

            Row() {
              Text('刷新')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.bridgeMaskDark ? '#F3F4F6' : '#18181B')
                .maxLines(1)
            }
            .constraintSize({ minHeight: 44, minWidth: 44 })
            .padding({ left: 8, right: 8 })
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              this.reloadBridgeWeb();
            })
          }
          .width('100%')
          .padding({
            left: this.bridgeModalLogin ? Math.max(8, this.leftAvoidVp + 4) : 8,
            right: this.bridgeModalLogin ? Math.max(8, this.rightAvoidVp + 4) : 8,
            top: this.bridgeModalLogin ? Math.max(4, this.topAvoidVp + 2) : 4,
            bottom: 4,
          })
          .alignItems(VerticalAlign.Center)
          .backgroundColor(this.bridgeMaskDark ? '#1C1E23' : '#FFFFFF')

          Divider()
            .strokeWidth(0.5)
            .color(this.bridgeMaskDark ? '#2B2E36' : '#E5E7EB')

          if (this.bridgeRescueVisible) {
            Row({ space: 8 }) {
              Row()
                .width(6)
                .height(6)
                .borderRadius(999)
                .backgroundColor('#E89B2D')

              Text(this.resolvedRescueHintText())
                .fontSize(12)
                .fontColor(this.bridgeMaskDark ? '#9CA3AF' : '#6B7280')
                .maxLines(this.bridgeRescueMode.length === 0 ? 2 : 1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)

              if (this.bridgeRescueMode.length > 0) {
                Text(this.switchingRescueMode ? '切换中…' : (this.bridgeRescueLabel.length > 0 ? this.bridgeRescueLabel : '切代理优先'))
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.bridgeMaskDark ? '#F3B353' : '#B86E08')
                  .backgroundColor(this.bridgeMaskDark ? '#29E89B2D' : '#1FE89B2D')
                  .opacity(this.switchingRescueMode ? 0.55 : 1.0)
                  .border({
                    width: 0.5,
                    color: this.bridgeMaskDark ? '#61E89B2D' : '#57E89B2D',
                    radius: 999
                  })
                  .padding({ left: 11, right: 11, top: 5, bottom: 5 })
                  .enabled(!this.switchingRescueMode)
                  .onClick(() => {
                    this.switchNetworkModeAndReload(this.bridgeRescueMode);
                  })
              }

              Stack({ alignContent: Alignment.Center }) {
                Text('×')
                  .fontSize(15)
                  .fontColor(this.bridgeMaskDark ? '#9CA3AF' : '#6B7280')
              }
              .width(36)
              .height(36)
              .borderRadius(18)
              .accessibilityText('关闭切换提示')
              .onClick(() => {
                HarmonyLindoWebViewHost.shared().dismissRescueBanner();
              })
            }
            .width('100%')
            .padding({ left: 14, right: 8, top: 5, bottom: 5 })
            .alignItems(VerticalAlign.Center)
            .backgroundColor(this.bridgeMaskDark ? '#1D1B17' : '#FFFBF3')

            Divider()
              .strokeWidth(0.5)
              .color(this.bridgeMaskDark ? '#2B2E36' : '#E5E7EB')
          }

          // Reserve fixed 2vp slot so embedded ArkWeb height never jitters as loading toggles.
          Stack({ alignContent: Alignment.Start }) {
            if (this.bridgeModalLoading) {
              Row()
                .width('35%')
                .height(2)
                .backgroundColor('#E89B2D')
                .borderRadius(1)
                .translate({ x: (this.loadingSweepRatio * 280).toFixed(1) + '%' })
                .onAppear(() => {
                  this.loadingSweepMounted = true;
                  this.startLoadingSweep();
                })
                .onDisAppear(() => {
                  this.loadingSweepMounted = false;
                })
            }
          }
          .width('100%')
          .height(2)
          .clip(true)
          .backgroundColor(this.bridgeModalLoading ? (this.bridgeMaskDark ? '#2B2E36' : '#F3F4F6') : Color.Transparent)
        }

        Stack({ alignContent: Alignment.Center }) {
        Web({ src: WebBridgeContract.BRIDGE_BOOTSTRAP_URL, controller: this.controller })
          .width(this.bridgeModalVisible ? '100%' : 360)
          .height(this.bridgeModalVisible ? '100%' : 640)
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .databaseAccess(true)
          .mixedMode(MixedMode.Compatible)
          .fileAccess(false)
          .cacheMode(CacheMode.Default)
          .textZoomRatio(100)
          .darkMode(WebDarkMode.Off)
          .javaScriptProxy({
            object: this.bridge.proxyObject,
            name: 'LinDoJsBridge',
            methodList: this.bridge.proxyMethodList,
            controller: this.controller
          })
          .onControllerAttached(() => {
            this.bridge.attachController(this.controller);
          })
          .onInterceptRequest((event) => {
            if (event !== undefined) {
              const reqUrl: string = event.request.getRequestUrl();
              if (reqUrl === WebBridgeContract.BRIDGE_BOOTSTRAP_URL ||
                reqUrl.startsWith(WebBridgeContract.BRIDGE_BOOTSTRAP_URL + '?')) {
                const resp: WebResourceResponse = new WebResourceResponse();
                resp.setResponseData(WebBridgeContract.BRIDGE_BOOTSTRAP_HTML);
                resp.setResponseEncoding('utf-8');
                resp.setResponseMimeType('text/html');
                resp.setResponseCode(200);
                resp.setReasonMessage('OK');
                resp.setResponseHeader([{ headerKey: 'Cache-Control', headerValue: 'no-store' }]);
                resp.setResponseIsReady(true);
                return resp;
              }
              if (reqUrl.startsWith(WebBridgeContract.LOCAL_SVG_RASTER_PREFIX)) {
                const resp: WebResourceResponse = new WebResourceResponse();
                const svgBuf: ArrayBuffer | null = this.bridge.consumeLocalSvgRasterPayload(reqUrl);
                if (svgBuf !== null && svgBuf.byteLength > 0) {
                  resp.setResponseData(svgBuf);
                  resp.setResponseEncoding('utf-8');
                  resp.setResponseMimeType('image/svg+xml');
                  resp.setResponseCode(200);
                  resp.setReasonMessage('OK');
                  resp.setResponseHeader([
                    { headerKey: 'Cache-Control', headerValue: 'no-store' },
                    { headerKey: 'Content-Security-Policy', headerValue: "default-src 'none'; img-src data:; style-src 'unsafe-inline'" }
                  ]);
                } else {
                  resp.setResponseData('');
                  resp.setResponseEncoding('utf-8');
                  resp.setResponseMimeType('text/plain');
                  resp.setResponseCode(404);
                  resp.setReasonMessage('Not Found');
                  resp.setResponseHeader([{ headerKey: 'Cache-Control', headerValue: 'no-store' }]);
                }
                resp.setResponseIsReady(true);
                return resp;
              }
            }
            return null;
          })
          .onPageBegin((event) => {
            this.pageEpoch += 1;
            const pageUrl: string = event !== undefined ? event.url : '';
            const preservedHttpError: boolean = HarmonyLindoWebViewHost.shared().notePageBegin(pageUrl);
            this.bootstrapHttpChallenged = preservedHttpError &&
              HarmonyLindoWebViewHost.shared().isMainFrameChallengeActive();
            if (pageUrl.length > 0 &&
              (!WebBridgeContract.isValidLinuxDoDocumentUrl(pageUrl) ||
                HarmonyLindoWebViewHost.isChallengeOrAuthPathUrl(pageUrl))) {
              // C3 / Major 1: Rust idle eviction (`about:blank`) or active `/challenge`/`/login` navigation
              // must drop ArkWebApiBridge.originReady so binary fetches never inject JS into Turnstile pages.
              this.bridge.markOriginLeftValidHost(pageUrl);
            } else {
              this.bridge.markOriginNavigationStarted();
            }
          })
          .onHttpErrorReceive((event) => {
            if (event === undefined || !event.request.isMainFrame()) {
              return;
            }
            const code: number = event.response.getResponseCode();
            let cfMitigated: string = '';
            const headers: Array<Header> = event.response.getResponseHeader();
            for (let i = 0; i < headers.length; i++) {
              if (headers[i].headerKey.toLowerCase() === 'cf-mitigated') {
                cfMitigated = headers[i].headerValue.toLowerCase();
                break;
              }
            }
            const isCfChallenge: boolean = (code === 403 || code === 429 || code === 503) &&
              cfMitigated.includes('challenge');
            HarmonyLindoWebViewHost.shared().noteMainFrameNavigation(
              event.request.getRequestUrl(),
              code,
              isCfChallenge
            );
            if (isCfChallenge) {
              this.bootstrapHttpChallenged = true;
            }
          })
          .onPageEnd((event) => {
            const url: string = event !== undefined ? event.url : '';
            const isValid: boolean = WebBridgeContract.isValidLinuxDoDocumentUrl(url);
            HarmonyLindoWebViewHost.shared().notePageEnd(url, isValid);
            if (!isValid) {
              return;
            }
            if (HarmonyLindoWebViewHost.shared().isRegistered() &&
              !HarmonyLindoWebViewHost.shouldRunBridgeDocumentJsProbes(
                url,
                HarmonyLindoWebViewHost.shared().isMainFrameChallengeActive()
              )) {
              this.bridge.markOriginLeftValidHost(url);
              return;
            }
            this.probeOrigin(url);
          })
          .onErrorReceive((event) => {
            if (event !== undefined && event.request.isMainFrame()) {
              const errCode: number = event.error.getErrorCode();
              const errInfo: string = event.error.getErrorInfo();
              // Round 14 (🔴 #5): Ignore aborted/superseded main-frame errors BEFORE updating
              // HarmonyLindoWebViewHost state so stale ERR_ABORTED never releases an active
              // challenge lease or rolls back loading/originCommitted/currentUrl.
              if (errCode === -3 || errInfo.includes('ERR_ABORTED')) {
                return;
              }
              HarmonyLindoWebViewHost.shared().noteNavigationError(event.request.getRequestUrl(), errInfo);
              this.bridge.markOriginFailed('main_frame_error:' + errInfo);
            }
          })
          .onSslErrorEvent((event) => {
            const targetUrl: string = event.url.length > 0 ? event.url : WebBridgeContract.LINUX_DO_ORIGIN;
            const chain: Array<Uint8Array> | undefined = deviceInfo.sdkApiVersion >= 20 ? event.certChainData : undefined;
            if (EchGatewayBridge.verifyGatewaySslCert(targetUrl, chain)) {
              event.handler.handleConfirm();
            } else {
              DiagnosticLogger.warn(
                'NETWORK',
                'ApiBridge',
                'Rejected non-ECH SSL error host=' + EchGatewayBridge.extractHostFromUrl(targetUrl)
              );
              event.handler.handleCancel();
            }
          })
          .onRenderExited(() => {
            DiagnosticLogger.warn('NETWORK', 'ApiBridge', 'Hidden ArkWeb render process exited; aborting pending & reloading origin');
            this.pageEpoch += 1;
            const willAutoRecover: boolean =
              this.bridge.isAppInForeground() || HarmonyLindoWebViewHost.shared().isCoreExclusiveActive();
            HarmonyLindoWebViewHost.shared().noteRenderExited(willAutoRecover);
            this.bridge.onRendererExit(this.controller);
          })

        if (this.bridgeModalVisible && this.bridgeMaskVisible) {
          Column({ space: 12 }) {
            LoadingProgress()
              .width(34)
              .height(34)
              .color('#E89B2D')
            Text(this.bridgeMaskMessage.length > 0 ? this.bridgeMaskMessage : '验证已通过，正在返回…')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.bridgeMaskDark ? '#F3F4F6' : '#18181B')
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .backgroundColor(this.bridgeMaskDark ? '#141518' : '#FAFAFB')
        }
        }
        .width(this.bridgeModalVisible ? '100%' : 1)
        .height(this.bridgeModalVisible ? undefined : 1)
        .layoutWeight(this.bridgeModalVisible ? 1 : 0)
      }
      .width(this.bridgeModalVisible ? (this.bridgeModalLogin ? '100%' : '92%') : 1)
      .height(this.bridgeModalVisible ? (this.bridgeModalLogin ? '100%' : 460) : 1)
      .constraintSize(
        this.bridgeModalVisible && !this.bridgeModalLogin
          ? { maxWidth: 460, maxHeight: '82%' }
          : { maxWidth: '100%', maxHeight: '100%' }
      )
      .borderRadius(this.bridgeModalVisible && !this.bridgeModalLogin ? 16 : 0)
      .border(
        this.bridgeModalVisible && !this.bridgeModalLogin
          ? { width: 0.5, color: this.bridgeMaskDark ? '#14FFFFFF' : '#E5E7EB', radius: 16 }
          : { width: 0, color: Color.Transparent, radius: 0 }
      )
      .shadow(
        this.bridgeModalVisible && !this.bridgeModalLogin
          ? { radius: 24, color: '#66000000', offsetX: 0, offsetY: 8 }
          : { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 }
      )
      .backgroundColor(this.bridgeModalVisible ? (this.bridgeMaskDark ? '#141518' : '#FAFAFB') : Color.Transparent)
      .padding(this.bridgeModalVisible && this.bridgeModalLogin
        ? { bottom: this.bottomAvoidVp }
        : 0)
      .margin(this.bridgeModalVisible && !this.bridgeModalLogin
        ? {
            top: Math.max(16, this.topAvoidVp),
            bottom: Math.max(16, this.bottomAvoidVp),
            left: Math.max(0, this.leftAvoidVp),
            right: Math.max(0, this.rightAvoidVp),
          }
        : 0)
      .clip(true)
      .onClick(() => {
        // Consume taps on the card chrome so they never fall through to the dimmed scrim.
      })

      if (this.bridgeModalVisible && this.showVerifyFaqDialog) {
        VerificationFaqSheetDialog({
          palette: buildLinDoPalette(this.bridgeMaskDark, 'WARM_ORANGE', false),
          enableAnimations: true,
          onDismiss: () => {
            this.showVerifyFaqDialog = false;
          }
        })
      }
    }
    .width(this.bridgeModalVisible ? '100%' : 1)
    .height(this.bridgeModalVisible ? '100%' : 1)
    .clip(!this.bridgeModalVisible)
    .opacity(this.bridgeModalVisible ? 1 : 0.01)
    .hitTestBehavior(this.bridgeModalVisible ? HitTestMode.Default : HitTestMode.None)
    .focusable(this.bridgeModalVisible)
    .zIndex(this.bridgeModalVisible ? 999 : 0)
  }
}
