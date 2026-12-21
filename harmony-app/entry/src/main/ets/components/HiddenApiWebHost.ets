import { webview } from '@kit.ArkWeb';
import { deviceInfo } from '@kit.BasicServicesKit';
import { ArkWebApiBridge } from '../core/network/ArkWebApiBridge';
import { EchGatewayBridge } from '../core/network/EchGatewayBridge';
import { DiagnosticLogger } from '../core/diagnostics/DiagnosticLogger';
import { WebBridgeContract } from '../core/network/WebBridgeContract';

/**
 * 1×1 不可交互隐蔽常驻 ArkWeb 宿主（对齐 Android `attachApiWebViewInTinyHost`）：
 * - 使用 `opacity(0.01)` 避免渲染剔除导致定时器/JS 节流；
 * - 拦截加载本地合成同源页 `https://linux.do/__lindo_bridge__`，零网络冷启建立 `https://linux.do` 同源上下文，
 *   供 `ArkWebApiBridge` 发起全部 Discourse API 请求。
 */
@Component
export struct HiddenApiWebHost {
  private controller: webview.WebviewController = new webview.WebviewController();
  private bridge: ArkWebApiBridge = ArkWebApiBridge.shared();
  private bootstrapHttpChallenged: boolean = false;
  private pageEpoch: number = 0;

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

  build() {
    Stack() {
      Web({ src: WebBridgeContract.BRIDGE_BOOTSTRAP_URL, controller: this.controller })
        .width(360)
        .height(640)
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
        .onPageBegin(() => {
          this.pageEpoch += 1;
          this.bootstrapHttpChallenged = false;
          this.bridge.markOriginNavigationStarted();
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
          if ((code === 403 || code === 429 || code === 503) &&
            (cfMitigated.includes('challenge') || code === 403)) {
            this.bootstrapHttpChallenged = true;
          }
        })
        .onPageEnd((event) => {
          const url: string = event !== undefined ? event.url : '';
          if (!WebBridgeContract.isValidLinuxDoDocumentUrl(url)) {
            return;
          }
          this.probeOrigin(url);
        })
        .onErrorReceive((event) => {
          if (event !== undefined && event.request.isMainFrame()) {
            const errCode: number = event.error.getErrorCode();
            const errInfo: string = event.error.getErrorInfo();
            if ((errCode === -3 || errInfo.includes('ERR_ABORTED')) && this.bridge.isOriginReloadInFlight()) {
              return;
            }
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
          this.bridge.onRendererExit(this.controller);
        })
    }
    .width(1)
    .height(1)
    .clip(true)
    .opacity(0.01)
    .hitTestBehavior(HitTestMode.None)
    .focusable(false)
  }
}
