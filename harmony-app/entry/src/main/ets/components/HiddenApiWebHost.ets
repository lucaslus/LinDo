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
  APP_STORAGE_BRIDGE_RESCUE_VISIBLE,
  HarmonyLindoWebViewHost,
} from '../core/network/HarmonyLindoWebViewHost';
import { DiagnosticLogger } from '../core/diagnostics/DiagnosticLogger';
import { WebBridgeContract } from '../core/network/WebBridgeContract';
import { APP_STORAGE_TOP_AVOID_VP } from '../ui/layout/LayoutMetrics';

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
  @StorageLink(APP_STORAGE_BRIDGE_MODAL_VISIBLE) bridgeModalVisible: boolean = false;
  @StorageLink(APP_STORAGE_BRIDGE_MODAL_LOGIN) bridgeModalLogin: boolean = false;
  @StorageLink(APP_STORAGE_BRIDGE_MASK_VISIBLE) bridgeMaskVisible: boolean = false;
  @StorageLink(APP_STORAGE_BRIDGE_MASK_MESSAGE) bridgeMaskMessage: string = '';
  @StorageLink(APP_STORAGE_BRIDGE_MASK_DARK) bridgeMaskDark: boolean = true;
  @StorageLink(APP_STORAGE_BRIDGE_RESCUE_VISIBLE) bridgeRescueVisible: boolean = false;
  @StorageLink(APP_STORAGE_BRIDGE_RESCUE_MODE) bridgeRescueMode: string = 'ech_force_direct';
  @StorageLink(APP_STORAGE_BRIDGE_RESCUE_LABEL) bridgeRescueLabel: string = '切换内置直连';
  @StorageLink(APP_STORAGE_BRIDGE_MODAL_URL) bridgeModalUrl: string = '';
  @StorageLink(APP_STORAGE_BRIDGE_MODAL_LOADING) bridgeModalLoading: boolean = false;

  aboutToAppear(): void {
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
    this.pageEpoch += 1;
    this.bridge.setLifecycleHooks(null, null);
    this.bridge.detachController(this.controller);
  }

  private async probeOrigin(url: string): Promise<void> {
    const epoch: number = this.pageEpoch;
    const bridgeManaged: boolean = HarmonyLindoWebViewHost.shared().isRegistered();
    if (bridgeManaged) {
      // BridgeEngine 统一托管时绝不清空 Turnstile 挑战 DOM，只检测并上报真实挑战/交互态
      try {
        const res: string = await this.controller.runJavaScript(
          '(function(){try{if(!window.location||window.location.origin!=="https://linux.do")return "bad_origin";' +
            'var hasTurnstile=Boolean(document.querySelector(".cf-turnstile,iframe[src*=\'challenges.cloudflare.com\']"));' +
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

  private switchNetworkModeAndReload(targetMode: string): void {
    const normalized: string = (targetMode === 'smart_auto' || targetMode === 'system_default')
      ? targetMode
      : 'ech_force_direct';
    EchGatewayBridge.setRoutingMode(normalized)
      .catch(() => {
        // ignore
      })
      .then(() => {
        if (HarmonyLindoWebViewHost.shared().isRegistered()) {
          const args: Record<string, Object> = {};
          args['targetMode'] = normalized;
          LindoDiscourseClient.invokeCoreAsync('switch_site_window_network_mode', args).catch(() => {
            this.reloadBridgeWeb();
          });
        } else {
          this.reloadBridgeWeb();
        }
      });
  }

  build() {
    Column() {
      if (this.bridgeModalVisible) {
        Row({ space: 10 }) {
          Text('关闭')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.bridgeMaskDark ? '#9CA3AF' : '#6B7280')
            .padding({ left: 8, right: 8, top: 6, bottom: 6 })
            .onClick(() => {
              HarmonyLindoWebViewHost.shared().noteModalDismissedByUser();
            })

          Column({ space: 2 }) {
            Text(this.bridgeModalLogin ? '登录 LINUX DO' : '站点安全验证')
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

          if (this.bridgeRescueVisible) {
            Text(this.bridgeRescueLabel.length > 0 ? this.bridgeRescueLabel : '切换内置直连')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .backgroundColor('#E89B2D')
              .borderRadius(999)
              .padding({ left: 10, right: 10, top: 6, bottom: 6 })
              .onClick(() => {
                this.switchNetworkModeAndReload(this.bridgeRescueMode);
              })
          }

          Text('刷新')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.bridgeMaskDark ? '#F3F4F6' : '#18181B')
            .padding({ left: 8, right: 8, top: 6, bottom: 6 })
            .onClick(() => {
              this.reloadBridgeWeb();
            })
        }
        .width('100%')
        .padding({
          left: 12,
          right: 12,
          top: Math.max(10, this.topAvoidVp + 6),
          bottom: 10,
        })
        .backgroundColor(this.bridgeMaskDark ? '#1C1E23' : '#FFFFFF')

        Divider()
          .strokeWidth(0.5)
          .color(this.bridgeMaskDark ? '#2B2E36' : '#E5E7EB')

        if (this.bridgeModalLoading) {
          Progress({ value: 45, total: 100, type: ProgressType.Linear })
            .width('100%')
            .height(2)
            .color('#E89B2D')
        }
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
            this.bootstrapHttpChallenged = false;
            const pageUrl: string = event !== undefined ? event.url : '';
            if (pageUrl.length > 0 &&
              (!WebBridgeContract.isValidLinuxDoDocumentUrl(pageUrl) ||
                HarmonyLindoWebViewHost.isChallengeOrAuthPathUrl(pageUrl))) {
              // C3 / Major 1: Rust idle eviction (`about:blank`) or active `/challenge`/`/login` navigation
              // must drop ArkWebApiBridge.originReady so binary fetches never inject JS into Turnstile pages.
              this.bridge.markOriginLeftValidHost(pageUrl);
            } else {
              this.bridge.markOriginNavigationStarted();
            }
            HarmonyLindoWebViewHost.shared().notePageBegin(pageUrl);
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
    .width(this.bridgeModalVisible ? '100%' : 1)
    .height(this.bridgeModalVisible ? '100%' : 1)
    .backgroundColor(this.bridgeModalVisible ? (this.bridgeMaskDark ? '#141518' : '#FAFAFB') : Color.Transparent)
    .clip(!this.bridgeModalVisible)
    .opacity(this.bridgeModalVisible ? 1 : 0.01)
    .hitTestBehavior(this.bridgeModalVisible ? HitTestMode.Default : HitTestMode.None)
    .focusable(this.bridgeModalVisible)
    .zIndex(this.bridgeModalVisible ? 999 : 0)
  }
}
