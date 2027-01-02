// @contract
// Owned state:    WebModalOverlay UI frame & theme chrome
// Inputs/Events:  WebModalRequest
// Forbidden:      bypassing HarmonyLindoWebViewHost
// Log tag:        [harmony.web_modal]
// Targeted test:  node scripts/test-harmony-static-gates.mjs

import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { webview } from '@kit.ArkWeb';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { inputMethod } from '@kit.IMEKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { LinDoCopy } from '../core/copy/LinDoCopy';
import { DiagnosticLogger } from '../core/diagnostics/DiagnosticLogger';
import { ArkWebApiBridge } from '../core/network/ArkWebApiBridge';
import { DiscourseClient } from '../core/network/DiscourseClient';
import { DiscourseCallResult, LindoDiscourseClient } from '../core/network/LindoDiscourseClient';
import { EchGatewayBridge, EchStatusSnapshot } from '../core/network/EchGatewayBridge';
import { HarmonyLindoWebViewHost } from '../core/network/HarmonyLindoWebViewHost';
import { HarmonyRustSync } from '../core/network/LindoCoreSyncDispatcher';
import { PostLoginSettlePolicy, PostLoginSettleResult } from '../core/network/PostLoginSettlePolicy';
import {
  BridgeHttpResponse,
  CHALLENGE_LOOP_MIN_ELAPSED_MS,
  CHALLENGE_LOOP_MIN_RESPONSES,
  ParsedProxyEndpoint,
  canOfferForceDirectRecovery,
  canOfferSmartAutoRecovery,
  decideLoginChallengePivot,
  describeChallengeLoopingHint,
  describeChallengeWidgetSubresourceBlocked,
  isChallengeFramePageLoopingConsoleMessage,
  isCriticalChallengeWidgetSubresourceFailure,
  isVerificationChallengeLooping,
  parseProxyHostPort,
  resolveModalPostChallengeReturnUrl,
  shouldEnableModalLinuxDoChallengeProtection,
  shouldNavigateBackInsideModal
} from '../core/network/WebBridgeContract';
import { SessionStore } from '../core/storage/SessionStore';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import { APP_STORAGE_KEYBOARD_HEIGHT_VP, BackNavigationBridge, WebModalMode } from '../ui/layout/LayoutMetrics';
import { VerificationFaqSheetDialog } from '../ui/VerificationFaqControls';
import { LinDoIcon } from './LinDoIcon';

/**
 * 承载全屏内嵌登录页与官方生态浏览页（Connect / Credit / CDK / LD Hub / Wiki 等）。
 * 站点安全验证统一由 Rust `BridgeEngine` + `HarmonyLindoWebViewHost` 单通道驱动，不再走此组件。
 */
@Component
export struct WebModalOverlay {
  @Prop @Watch('onModalUrlOrModeChanged') mode: WebModalMode = 'browse';
  @Prop title: string = LinDoCopy.WEB_MODAL_LOGIN_TITLE;
  @Prop @Watch('onModalUrlOrModeChanged') url: string = 'https://linux.do/';
  @Prop compactSheet: boolean = false;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop topAvoidVp: number = 0;
  @Prop bottomAvoidVp: number = 0;
  @Prop windowWidthVp: number = 390;
  @Prop enableAnimations: boolean = true;
  onClose: () => void = () => {};
  onLoginSucceeded: () => void = () => {};
  onOpenInSystemBrowser: (url: string) => void = () => {};
  onToast: ((msg: string) => void) | null = null;

  private controller: webview.WebviewController = new webview.WebviewController();
  private downloadDelegate: webview.WebDownloadDelegate = new webview.WebDownloadDelegate();
  private downloadDelegateBound: boolean = false;
  private pendingDownloadNames: Map<string, string> = new Map<string, string>();
  @State private progress: number = 0;
  @State private currentTitle: string = '';
  @State private currentUrl: string = '';
  @State private statusHint: string = '';
  @State private challengeCount: number = 0;
  @State private loginSlowHintVisible: boolean = false;
  @State private loginRetryConfirmVisible: boolean = false;
  @State private loginCompactScale: boolean = false;
  @State private renderExited: boolean = false;
  @State private challengeWidgetBlocked: boolean = false;
  @State private switchingToSystemNetwork: boolean = false;
  @State private jsPromptVisible: boolean = false;
  @State private jsPromptMessage: string = '';
  @State private jsPromptInput: string = '';
  private pendingPromptResult: JsResult | null = null;
  @StorageProp(APP_STORAGE_KEYBOARD_HEIGHT_VP) private keyboardHeightVp: number = 0;
  @State private canGoBack: boolean = false;
  private backInterceptorId: number = -1;
  private controllerAttached: boolean = false;
  private lastLoadedModalKey: string = '';
  private probeTimerId: number = -1;
  private loginSlowTimerId: number = -1;
  private forumInspectScript: string = '';
  private loginSessionScript: string = '';
  private loginFrameLayoutScript: string = '';
  private completed: boolean = false;
  private disposed: boolean = false;
  private pageFinished: boolean = false;
  private consoleErrCount: number = 0;
  private httpErrLogCount: number = 0;
  private subresNetErrCount: number = 0;
  private openedAtMs: number = 0;
  private seenConsoleErrors: Set<string> = new Set<string>();
  private seenSubresourceHttpErrors: Set<string> = new Set<string>();
  private loginGateOwned: boolean = false;
  private loginProbeOwner: string = '';
  private loginProbeSeq: number = 0;
  private navEpoch: number = 0;
  private firstChallengeAtMs: number = 0;
  private challengeLoopTimerId: number = -1;
  private pageFinishedAtMs: number = 0;
  private settleStartedAtMs: number = 0;
  private settleSessionGen: number = -1;
  private settleBaselineT: string = '';
  private settleBaselineRt: string = '';
  private settleRtRotated: boolean = false;
  private settleTimerId: number = -1;
  @State private challengeLooping: boolean = false;
  @State private loopEgressHint: string = '';
  private loopEgressProbed: boolean = false;
  private loopEgressCancelFn: (() => void) | null = null;
  @State private rescueBannerDismissed: boolean = false;
  @State private showVerifyFaqDialog: boolean = false;
  @State private transitionMaskMessage: string = '';
  private alreadyPivotedToChallenge: boolean = false;
  private pivotedFromUrl: string = '';
  private returningFromChallenge: boolean = false;
  private pivotEpoch: number = 0;

  aboutToAppear(): void {
    this.disposed = false;
    this.currentTitle = this.title;
    this.currentUrl = this.resolvedInitialUrl();
    this.lastLoadedModalKey = this.mode + '|' + this.currentUrl;
    this.completed = false;
    this.consoleErrCount = 0;
    this.httpErrLogCount = 0;
    this.subresNetErrCount = 0;
    this.openedAtMs = Date.now();
    this.seenConsoleErrors.clear();
    this.seenSubresourceHttpErrors.clear();
    this.pageFinished = false;
    this.challengeCount = 0;
    this.loginSlowHintVisible = false;
    this.loginRetryConfirmVisible = false;
    this.loginCompactScale = false;
    this.renderExited = false;
    this.challengeWidgetBlocked = false;
    this.rescueBannerDismissed = false;
    this.showVerifyFaqDialog = false;
    this.switchingToSystemNetwork = false;
    this.jsPromptVisible = false;
    this.jsPromptMessage = '';
    this.jsPromptInput = '';
    this.pendingPromptResult = null;
    this.canGoBack = false;
    this.controllerAttached = false;
    this.downloadDelegateBound = false;
    this.pendingDownloadNames.clear();
    this.navEpoch = 0;
    this.firstChallengeAtMs = 0;
    this.challengeLooping = false;
    this.loopEgressHint = '';
    this.loopEgressProbed = false;
    this.transitionMaskMessage = '';
    this.alreadyPivotedToChallenge = false;
    this.pivotedFromUrl = '';
    this.returningFromChallenge = false;
    this.pivotEpoch = 0;
    this.clearChallengeLoopTimer();
    this.resetPostLoginSettleState();
    this.backInterceptorId = BackNavigationBridge.register(() => this.handleSystemBack(), 100);
    try {
      webview.WebCookieManager.putAcceptCookieEnabled(true);
      webview.WebCookieManager.putAcceptThirdPartyCookieEnabled(true);
    } catch (_err) {
      // ignore
    }
    this.loadRawScripts();
    this.syncBridgeGatesForMode(this.mode);
    if (this.mode === 'login') {
      DiagnosticLogger.info(
        'AUTH',
        'WebLogin',
        'Visible login page opened (proxyOverride=' + EchGatewayBridge.proxyOverrideDiagnosticTag() +
          ', target=' + DiagnosticLogger.normalizePathForTelemetry(this.currentUrl) + ')'
      );
      this.loginProbeOwner = this.nextLoginProbeOwner();
      this.startLoginSlowTimer();
      this.startProbeLoop();
    }
  }

  aboutToDisappear(): void {
    this.clearChallengeLoopTimer();
    this.cancelInFlightLoopEgressDiagnosis();
    const visibleMs: number = this.openedAtMs > 0 ? Math.max(0, Date.now() - this.openedAtMs) : 0;
    if (this.mode === 'login') {
      DiagnosticLogger.info(
        'AUTH',
        'WebLogin',
        'Visible login page closed (visibleMs=' + visibleMs.toString() +
          ', authenticated=' + (this.completed ? 'true' : 'false') +
          ', subresNetErr=' + this.subresNetErrCount.toString() +
          ', subresHttpErr=' + this.httpErrLogCount.toString() +
          ', proxyOverride=' + EchGatewayBridge.proxyOverrideDiagnosticTag() + ')'
      );
    }
    this.disposed = true;
    this.releaseAllBridgeGates();
    this.cancelPendingJsPrompt();
    this.pendingDownloadNames.clear();
    BackNavigationBridge.unregister(this.backInterceptorId);
    this.backInterceptorId = -1;
    this.stopProbeLoop();
    this.stopLoginSlowTimer();
    this.resetPostLoginSettleState();
  }

  private resetPostLoginSettleState(): void {
    if (this.settleTimerId >= 0) {
      clearInterval(this.settleTimerId);
      this.settleTimerId = -1;
    }
    this.pageFinishedAtMs = 0;
    this.settleStartedAtMs = 0;
    this.settleSessionGen = -1;
    this.settleBaselineT = '';
    this.settleBaselineRt = '';
    this.settleRtRotated = false;
  }

  private nextLoginProbeOwner(): string {
    this.loginProbeSeq += 1;
    return 'harmony_login_' + Date.now().toString() + '_' + this.loginProbeSeq.toString();
  }

  private syncBridgeGatesForMode(mode: WebModalMode): void {
    const bridge: ArkWebApiBridge = ArkWebApiBridge.shared();
    if (mode === 'login') {
      if (!this.loginGateOwned) {
        bridge.beginLogin(this);
        this.loginGateOwned = true;
      }
    } else {
      this.releaseAllBridgeGates();
    }
  }

  private releaseAllBridgeGates(): void {
    const bridge: ArkWebApiBridge = ArkWebApiBridge.shared();
    if (this.loginGateOwned) {
      bridge.endLogin(this);
      this.loginGateOwned = false;
    }
  }

  private startLoginSlowTimer(): void {
    this.stopLoginSlowTimer();
    this.loginSlowHintVisible = false;
    this.loginSlowTimerId = setTimeout(() => {
      this.loginSlowTimerId = -1;
      if (!this.disposed && !this.completed && this.mode === 'login' && !this.pageFinished) {
        this.loginSlowHintVisible = true;
      }
    }, 4000);
  }

  private stopLoginSlowTimer(): void {
    if (this.loginSlowTimerId >= 0) {
      clearTimeout(this.loginSlowTimerId);
      this.loginSlowTimerId = -1;
    }
  }

  private toggleLoginViewportScale(): void {
    this.loginCompactScale = !this.loginCompactScale;
    const zoomStr: string = this.loginCompactScale ? '0.86' : '1';
    try {
      this.controller.runJavaScript(
        '(function(){try{if(document&&document.documentElement){document.documentElement.style.zoom="' +
          zoomStr + '";window.dispatchEvent(new Event("resize"));}}catch(_){}})()'
      ).catch(() => {});
    } catch (_err) {
      // ignore
    }
  }

  private retryLoginConfirmNow(): void {
    this.completed = false;
    this.loginRetryConfirmVisible = false;
    this.resetPostLoginSettleState();
    this.syncBridgeGatesForMode(this.mode);
    this.loginProbeOwner = this.nextLoginProbeOwner();
    this.statusHint = '正在重新确认登录态…';
    if (this.mode === 'login' && this.probeTimerId < 0) {
      this.startProbeLoop();
    }
    this.runSessionProbe(false);
  }

  private handleSystemBack(): boolean {
    if (this.showVerifyFaqDialog) {
      this.showVerifyFaqDialog = false;
      return true;
    }
    if (this.jsPromptVisible) {
      this.cancelPendingJsPrompt();
      return true;
    }
    if (this.controllerAttached && !this.renderExited) {
      try {
        const rawCanGoBack: boolean = this.controller.accessBackward();
        if (shouldNavigateBackInsideModal(this.mode === 'login', rawCanGoBack, this.currentUrl)) {
          this.controller.backward();
          return true;
        }
      } catch (_err) {
        // ignore
      }
    }
    return false;
  }

  private onModalUrlOrModeChanged(): void {
    const nextUrl: string = this.resolvedInitialUrl();
    const nextKey: string = this.mode + '|' + nextUrl;
    if (nextKey === this.lastLoadedModalKey) {
      return;
    }
    this.lastLoadedModalKey = nextKey;
    this.currentTitle = this.title;
    this.currentUrl = nextUrl;
    this.statusHint = '';
    this.progress = 0;
    this.canGoBack = false;
    this.renderExited = false;
    this.completed = false;
    this.loginSlowHintVisible = false;
    this.loginRetryConfirmVisible = false;
    this.loginCompactScale = false;
    this.showVerifyFaqDialog = false;
    this.rescueBannerDismissed = false;
    this.transitionMaskMessage = '';
    this.alreadyPivotedToChallenge = false;
    this.pivotedFromUrl = '';
    this.returningFromChallenge = false;
    this.pivotEpoch += 1;
    this.resetPostLoginSettleState();
    this.cancelPendingJsPrompt();
    this.syncBridgeGatesForMode(this.mode);
    if (this.mode === 'login') {
      this.loginProbeOwner = this.nextLoginProbeOwner();
      this.startLoginSlowTimer();
      this.startProbeLoop();
    } else {
      this.stopLoginSlowTimer();
      this.stopProbeLoop();
    }
    if (this.controllerAttached) {
      try {
        this.controller.loadUrl(nextUrl);
      } catch (_err) {
        // ignore
      }
    }
  }

  private activeBrowseUrl(): string {
    const live: string = this.currentUrl.trim();
    if (live.startsWith('http://') || live.startsWith('https://')) {
      return live;
    }
    return this.resolvedInitialUrl();
  }

  private isAllowedWebLoadUrl(rawUrl: string, isMainFrame: boolean): boolean {
    const lower: string = rawUrl.trim().toLowerCase();
    if (lower.length === 0) {
      return false;
    }
    if (lower.startsWith('https://') || lower.startsWith('http://') || lower === 'about:blank') {
      return true;
    }
    if (
      !isMainFrame &&
      (lower.startsWith('blob:') ||
        lower.startsWith('data:') ||
        lower.startsWith('about:blank#') ||
        lower.startsWith('about:blank%23') ||
        lower.startsWith('about:blank?') ||
        lower === 'about:srcdoc' ||
        lower.startsWith('about:srcdoc#') ||
        lower.startsWith('about:srcdoc%23') ||
        lower.startsWith('about:srcdoc?'))
    ) {
      return true;
    }
    return false;
  }

  private hasSystemTunnel(): boolean {
    return EchGatewayBridge.hasVpnDetected() ||
      EchGatewayBridge.hasSystemHttpProxyDetected() ||
      EchGatewayBridge.isFakeIpDetected();
  }

  private clearChallengeLoopTimer(): void {
    if (this.challengeLoopTimerId >= 0) {
      clearTimeout(this.challengeLoopTimerId);
      this.challengeLoopTimerId = -1;
    }
  }

  private noteChallengeResponseObserved(): void {
    const nowMs: number = Date.now();
    if (this.firstChallengeAtMs <= 0) {
      this.firstChallengeAtMs = nowMs;
    }
    const elapsedMs: number = Math.max(0, nowMs - this.firstChallengeAtMs);
    if (isVerificationChallengeLooping(this.challengeCount, elapsedMs)) {
      this.challengeLooping = true;
      this.clearChallengeLoopTimer();
      this.triggerVerifyLoopEgressDiagnosis();
      return;
    }
    if (this.challengeCount >= CHALLENGE_LOOP_MIN_RESPONSES && this.challengeLoopTimerId < 0) {
      const remainMs: number = Math.max(100, CHALLENGE_LOOP_MIN_ELAPSED_MS - elapsedMs);
      this.challengeLoopTimerId = setTimeout(() => {
        this.challengeLoopTimerId = -1;
        if (!this.disposed && !this.completed && this.challengeCount >= CHALLENGE_LOOP_MIN_RESPONSES) {
          this.challengeLooping = true;
          this.triggerVerifyLoopEgressDiagnosis();
        }
      }, remainMs);
    }
  }

  private cancelInFlightLoopEgressDiagnosis(): void {
    const cancelFn: (() => void) | null = this.loopEgressCancelFn;
    this.loopEgressCancelFn = null;
    if (cancelFn !== null) {
      try {
        cancelFn();
      } catch (_err) {
        // ignore
      }
    }
  }

  private resetLoopEgressDiagnosisState(): void {
    this.cancelInFlightLoopEgressDiagnosis();
    this.loopEgressHint = '';
    this.loopEgressProbed = false;
  }

  private triggerVerifyLoopEgressDiagnosis(): void {
    if (
      this.loopEgressProbed ||
      this.disposed ||
      this.completed ||
      this.challengeWidgetBlocked ||
      !this.isChallengeProtectedModal() ||
      EchGatewayBridge.getRoutingMode() === 'ech_force_direct'
    ) {
      return;
    }
    const snap: EchStatusSnapshot = EchGatewayBridge.getSnapshot();
    if (snap.active || snap.vpnLockdownYielded || !this.hasSystemTunnel()) {
      return;
    }
    const hasSysProxy: boolean = EchGatewayBridge.hasSystemHttpProxyDetected();
    const parsedProxy: ParsedProxyEndpoint | null = hasSysProxy
      ? parseProxyHostPort(EchGatewayBridge.getActiveSystemProxyKey())
      : null;
    if (hasSysProxy && parsedProxy === null) {
      this.loopEgressProbed = true;
      return;
    }
    this.loopEgressProbed = true;
    const args: Record<string, Object> = {
      'hasSysProxy': hasSysProxy
    };
    if (parsedProxy !== null) {
      args['proxyHost'] = parsedProxy.host;
      args['proxyPort'] = parsedProxy.port;
    }
    const capturedEpoch: number = this.pivotEpoch;
    LindoDiscourseClient.invokeCoreAsync(
      'diagnose_verify_loop_egress',
      args,
      5000,
      true,
      true,
      (cancelFn: () => void) => {
        this.loopEgressCancelFn = cancelFn;
      }
    )
      .then((res: DiscourseCallResult) => {
        if (this.pivotEpoch === capturedEpoch) {
          this.loopEgressCancelFn = null;
        }
        if (this.disposed || this.completed || this.pivotEpoch !== capturedEpoch) {
          return;
        }
        const rec: Record<string, Object> | null =
          (res.ok && res.data !== null && typeof res.data === 'object')
            ? (res.data as Record<string, Object>)
            : null;
        if (rec !== null && typeof rec['hintZh'] === 'string') {
          const hint: string = (rec['hintZh'] as string).trim();
          if (hint.length > 0) {
            this.loopEgressHint = hint;
          }
        }
      })
      .catch(() => {
        if (this.pivotEpoch === capturedEpoch) {
          this.loopEgressCancelFn = null;
        }
      });
  }

  private canOfferForceDirectSwitch(): boolean {
    const snap: EchStatusSnapshot = EchGatewayBridge.getSnapshot();
    return canOfferForceDirectRecovery(
      EchGatewayBridge.getRoutingMode(),
      snap.supported,
      snap.active,
      snap.vpnLockdownYielded,
      snap.hasIpv4Route,
      snap.lastError
    );
  }

  private canOfferSmartEchSwitch(): boolean {
    const snap: EchStatusSnapshot = EchGatewayBridge.getSnapshot();
    return canOfferSmartAutoRecovery(
      EchGatewayBridge.getRoutingMode(),
      snap.supported,
      snap.active,
      this.hasSystemTunnel(),
      snap.hasIpv4Route,
      snap.lastError
    );
  }

  private reverseRescueTargetMode(): string {
    if (this.canOfferForceDirectSwitch() || this.canOfferSmartEchSwitch()) {
      return '';
    }
    const mode: string = EchGatewayBridge.getRoutingMode();
    const snap: EchStatusSnapshot = EchGatewayBridge.getSnapshot();
    if (mode === 'ech_force_direct' || snap.active) {
      return 'smart_auto';
    }
    return '';
  }

  private isChallengeRoute(rawUrl: string): boolean {
    return /^https:\/\/(?:www\.)?linux\.do\/challenge(?:\/|\?|#|$)/i.test(rawUrl.trim());
  }

  private isChallengeProtectedModal(): boolean {
    return shouldEnableModalLinuxDoChallengeProtection(
      this.mode,
      this.resolvedInitialUrl(),
      this.currentUrl
    );
  }

  private handleToolbarRefresh(forcePurgeClearance: boolean = false, forceStartUrl: boolean = false): void {
    const lowerCurCheck: string = this.currentUrl.trim().toLowerCase();
    const onChallengeNow: boolean = this.isChallengeRoute(this.currentUrl) || lowerCurCheck.includes('cloudflare.com');
    const hadChallengeOrLoop: boolean =
      forcePurgeClearance ||
      this.challengeLooping ||
      this.challengeWidgetBlocked ||
      this.challengeCount > 0 ||
      this.returningFromChallenge ||
      onChallengeNow;
    const savedPrePivot: string = forceStartUrl ? '' : this.pivotedFromUrl;
    this.renderExited = false;
    this.challengeCount = 0;
    this.firstChallengeAtMs = 0;
    this.challengeLooping = false;
    this.resetLoopEgressDiagnosisState();
    this.clearChallengeLoopTimer();
    this.challengeWidgetBlocked = false;
    this.alreadyPivotedToChallenge = false;
    this.pivotedFromUrl = '';
    this.returningFromChallenge = false;
    this.transitionMaskMessage = '';
    const capturedEpoch: number = ++this.pivotEpoch;
    if (hadChallengeOrLoop && this.isChallengeProtectedModal()) {
      const restoreUrl: string = resolveModalPostChallengeReturnUrl(
        this.mode,
        this.resolvedInitialUrl(),
        savedPrePivot
      );
      ArkWebApiBridge.shared().noteChallengedClearance();
      HarmonyLindoWebViewHost.shared().purgeAllForumClearanceCookies().then(() => {
        if (!this.disposed && !this.completed && capturedEpoch === this.pivotEpoch) {
          this.currentUrl = restoreUrl;
          try {
            this.controller.loadUrl(restoreUrl);
          } catch (_err) {
            // ignore
          }
        }
      }).catch(() => {
        // ignore
      });
      return;
    }
    try {
      const lowerCur: string = this.currentUrl.trim().toLowerCase();
      if (forceStartUrl || this.isChallengeRoute(this.currentUrl) || lowerCur.includes('cloudflare.com')) {
        const restoreUrl: string = resolveModalPostChallengeReturnUrl(
          this.mode,
          this.resolvedInitialUrl(),
          savedPrePivot
        );
        this.currentUrl = restoreUrl;
        this.controller.loadUrl(restoreUrl);
      } else {
        this.controller.refresh();
      }
    } catch (_err) {
      // ignore
    }
  }

  private activeWidgetBlockedHint(): string {
    if (!this.isChallengeProtectedModal() || (!this.challengeWidgetBlocked && !this.challengeLooping)) {
      return '';
    }
    const reverseMode: string = this.reverseRescueTargetMode();
    if (reverseMode.length > 0) {
      return this.challengeLooping && !this.challengeWidgetBlocked
        ? '直连验证反复跳转，可一键切换代理优先重试'
        : '直连验证码受阻，可一键切换代理优先重试';
    }
    if (this.challengeLooping && !this.challengeWidgetBlocked) {
      return describeChallengeLoopingHint(
        EchGatewayBridge.getSnapshot().vpnLockdownYielded,
        false,
        false,
        this.loopEgressHint
      );
    }
    const snap: EchStatusSnapshot = EchGatewayBridge.getSnapshot();
    const canSmart: boolean = this.canOfferSmartEchSwitch();
    if (!canSmart) {
      const res: Record<string, Object> | null = HarmonyRustSync.callObj(
        'ug_decide_rescue_banner',
        '{"reason":"widget_blocked"' +
          ',"echSupported":' + (snap.supported ? 'true' : 'false') +
          ',"echActive":' + (snap.active ? 'true' : 'false') +
          ',"echMode":' + HarmonyRustSync.encodeStr(EchGatewayBridge.getRoutingMode()) +
          ',"vpnYielded":' + (snap.vpnLockdownYielded ? 'true' : 'false') + '}'
      );
      if (res !== null && res['suppressed'] === true) {
        return '';
      }
    }
    return describeChallengeWidgetSubresourceBlocked(
      this.hasSystemTunnel(),
      canSmart
    );
  }

  private async switchToForceDirectAndReload(): Promise<void> {
    if (this.switchingToSystemNetwork) {
      return;
    }
    this.switchingToSystemNetwork = true;
    this.statusHint = '正在切换内置直连…';
    try {
      await EchGatewayBridge.setRoutingMode('ech_force_direct');
      await EchGatewayBridge.awaitReconcileAndProxyReady(2500);
    } catch (_err) {
      // ignore
    } finally {
      this.switchingToSystemNetwork = false;
    }
    if (!this.disposed) {
      this.notifyToast('已切换内置直连');
      this.handleToolbarRefresh(true, this.mode === 'login');
    }
  }

  private async switchToSmartAutoAndReload(): Promise<void> {
    if (this.switchingToSystemNetwork) {
      return;
    }
    this.switchingToSystemNetwork = true;
    this.statusHint = '正在切换代理优先…';
    try {
      await EchGatewayBridge.setRoutingMode('smart_auto');
      await EchGatewayBridge.awaitReconcileAndProxyReady(2500);
    } catch (_err) {
      // ignore
    } finally {
      this.switchingToSystemNetwork = false;
    }
    if (!this.disposed) {
      this.notifyToast('已切换代理优先');
      this.handleToolbarRefresh(true, this.mode === 'login');
    }
  }

  private async switchToSystemDefaultAndReload(): Promise<void> {
    if (this.switchingToSystemNetwork) {
      return;
    }
    this.switchingToSystemNetwork = true;
    this.statusHint = '正在切换跟随系统网络…';
    try {
      await EchGatewayBridge.setRoutingMode('system_default');
      await EchGatewayBridge.awaitReconcileAndProxyReady(2500);
    } catch (_err) {
      // ignore
    } finally {
      this.switchingToSystemNetwork = false;
    }
    if (!this.disposed) {
      this.notifyToast('已切换跟随系统网络');
      this.handleToolbarRefresh(true, this.mode === 'login');
    }
  }

  private notifyToast(message: string): void {
    const clean: string = message.trim();
    if (clean.length === 0) {
      return;
    }
    if (this.onToast !== null) {
      this.onToast(clean);
      return;
    }
    try {
      this.getUIContext().getPromptAction().showToast({ message: clean, duration: 2200 });
    } catch (_err) {
      // ignore
    }
  }

  private cancelPendingJsPrompt(): void {
    if (this.pendingPromptResult !== null) {
      const pending: JsResult = this.pendingPromptResult;
      this.pendingPromptResult = null;
      try {
        pending.handleCancel();
      } catch (_err) {
        // ignore
      }
    }
    this.jsPromptVisible = false;
    this.jsPromptMessage = '';
    this.jsPromptInput = '';
  }

  private confirmPendingJsPrompt(): void {
    const value: string = this.jsPromptInput;
    if (this.pendingPromptResult !== null) {
      const pending: JsResult = this.pendingPromptResult;
      this.pendingPromptResult = null;
      try {
        pending.handlePromptConfirm(value);
      } catch (_err) {
        // ignore
      }
    }
    this.jsPromptVisible = false;
    this.jsPromptMessage = '';
    this.jsPromptInput = '';
  }

  private showWebAlertDialog(message: string, result: JsResult): void {
    let settled: boolean = false;
    const finish = (): void => {
      if (settled) {
        return;
      }
      settled = true;
      try {
        result.handleConfirm();
      } catch (_err) {
        // ignore
      }
    };
    try {
      this.getUIContext().showAlertDialog({
        title: '网页提示',
        message: message.length > 0 ? message : '页面提示信息',
        autoCancel: true,
        confirm: {
          value: '确定',
          action: () => {
            finish();
          }
        },
        cancel: () => {
          finish();
        }
      });
    } catch (_err) {
      finish();
    }
  }

  private showWebConfirmDialog(message: string, result: JsResult): void {
    let settled: boolean = false;
    const resolveChoice = (accepted: boolean): void => {
      if (settled) {
        return;
      }
      settled = true;
      try {
        if (accepted) {
          result.handleConfirm();
        } else {
          result.handleCancel();
        }
      } catch (_err) {
        // ignore
      }
    };
    try {
      this.getUIContext().showAlertDialog({
        title: '网页确认',
        message: message.length > 0 ? message : '确认继续执行该操作吗？',
        autoCancel: true,
        primaryButton: {
          value: '取消',
          action: () => {
            resolveChoice(false);
          }
        },
        secondaryButton: {
          value: '确定',
          action: () => {
            resolveChoice(true);
          }
        },
        cancel: () => {
          resolveChoice(false);
        }
      });
    } catch (_err) {
      resolveChoice(false);
    }
  }

  private isInModalNavigationHost(rawUrl: string): boolean {
    const match: RegExpExecArray | null = /^https?:\/\/([^/?#:]+)/i.exec(rawUrl.trim());
    if (match === null) {
      return false;
    }
    const host: string = (match[1] ?? '').toLowerCase();
    return host === 'linux.do' ||
      host.endsWith('.linux.do') ||
      host === 'challenges.cloudflare.com' || host.endsWith('.challenges.cloudflare.com') ||
      host === 'github.com' ||
      host.endsWith('.github.com') ||
      host === 'accounts.google.com' ||
      host === 'google.com' ||
      host.endsWith('.google.com');
  }

  private isMediaOnlyAcceptList(acceptTypes: Array<string>): boolean {
    if (acceptTypes.length === 0) {
      return false;
    }
    for (let i = 0; i < acceptTypes.length; i++) {
      const t: string = acceptTypes[i].trim().toLowerCase();
      if (t.length === 0) {
        continue;
      }
      const isMedia: boolean = t.startsWith('image/') ||
        t.startsWith('video/') ||
        t === '.png' ||
        t === '.jpg' ||
        t === '.jpeg' ||
        t === '.webp' ||
        t === '.gif' ||
        t === '.bmp' ||
        t === '.heic' ||
        t === '.mp4' ||
        t === '.mov';
      if (!isMedia) {
        return false;
      }
    }
    return true;
  }

  private async handleWebFileSelector(result: FileSelectorResult, fileSelector: FileSelectorParam): Promise<void> {
    try {
      const acceptTypes: Array<string> = fileSelector.getAcceptType();
      const isMultiple: boolean = fileSelector.getMode() === FileSelectorMode.FileOpenMultipleMode;
      const maxCount: number = isMultiple ? 9 : 1;
      if (this.isMediaOnlyAcceptList(acceptTypes)) {
        const photoPicker: photoAccessHelper.PhotoViewPicker = new photoAccessHelper.PhotoViewPicker();
        const opts: photoAccessHelper.PhotoSelectOptions = new photoAccessHelper.PhotoSelectOptions();
        let hasVideo: boolean = false;
        let hasImage: boolean = false;
        for (let i = 0; i < acceptTypes.length; i++) {
          const item: string = acceptTypes[i].trim().toLowerCase();
          if (item.startsWith('video/') || item === '.mp4' || item === '.mov') {
            hasVideo = true;
          } else {
            hasImage = true;
          }
        }
        if (hasVideo && !hasImage) {
          opts.MIMEType = photoAccessHelper.PhotoViewMIMETypes.VIDEO_TYPE;
        } else if (hasVideo && hasImage) {
          opts.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_VIDEO_TYPE;
        } else {
          opts.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
        }
        opts.maxSelectNumber = maxCount;
        const selected: photoAccessHelper.PhotoSelectResult = await photoPicker.select(opts);
        result.handleFileList(selected.photoUris.length > 0 ? selected.photoUris : []);
        return;
      }

      const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(ctx);
      const docOpts: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
      docOpts.maxSelectNumber = maxCount;
      const suffixes: Array<string> = [];
      for (let i = 0; i < acceptTypes.length; i++) {
        const raw: string = acceptTypes[i].trim();
        if (raw.startsWith('.') && raw.length <= 16) {
          suffixes.push(raw);
        }
      }
      if (suffixes.length > 0) {
        docOpts.fileSuffixFilters = suffixes;
      }
      const uris: Array<string> = await docPicker.select(docOpts);
      result.handleFileList(uris.length > 0 ? uris : []);
    } catch (err) {
      DiagnosticLogger.warn('NETWORK', 'WebModal', 'File selector aborted/failed: ' + JSON.stringify(err));
      try {
        result.handleFileList([]);
      } catch (_ignored) {
        // ignore
      }
    }
  }

  private sanitizeDownloadFileName(suggested: string, downloadUrl: string): string {
    let raw: string = suggested.trim();
    if (raw.length === 0) {
      const noQuery: string = (downloadUrl.split('?')[0] ?? '').split('#')[0] ?? '';
      const segs: string[] = noQuery.split('/');
      const lastSeg: string = segs.length > 0 ? (segs[segs.length - 1] ?? '') : '';
      try {
        raw = decodeURIComponent(lastSeg).trim();
      } catch (_err) {
        raw = lastSeg.trim();
      }
    }
    const cleaned: string = raw.replace(/[\/\\:*?"<>|\r\n]+/g, '_').replace(/^\.+/, '').trim();
    if (cleaned.length > 0) {
      return cleaned.slice(0, 120);
    }
    return 'lindo_download_' + Date.now().toString();
  }

  private cleanupTempDownloadFile(filePath: string): void {
    if (filePath.length === 0) {
      return;
    }
    try {
      fileIo.unlinkSync(filePath);
    } catch (_err) {
      // ignore
    }
  }

  private attachDownloadDelegateIfNeeded(): void {
    if (this.downloadDelegateBound) {
      return;
    }
    try {
      this.downloadDelegate.onBeforeDownload((item: webview.WebDownloadItem) => {
        this.handleBeforeDownload(item);
      });
      this.downloadDelegate.onDownloadFinish((item: webview.WebDownloadItem) => {
        this.handleDownloadFinish(item);
      });
      this.downloadDelegate.onDownloadFailed((item: webview.WebDownloadItem) => {
        this.handleDownloadFailed(item);
      });
      this.controller.setDownloadDelegate(this.downloadDelegate);
      this.downloadDelegateBound = true;
    } catch (err) {
      DiagnosticLogger.warn('NETWORK', 'WebModal', 'setDownloadDelegate failed: ' + JSON.stringify(err));
    }
  }

  private handleBeforeDownload(item: webview.WebDownloadItem): void {
    try {
      const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const safeName: string = this.sanitizeDownloadFileName(item.getSuggestedFileName(), item.getUrl());
      const downloadDir: string = ctx.cacheDir + '/web_downloads';
      try {
        fileIo.mkdirSync(downloadDir, true);
      } catch (_exists) {
        // directory already exists
      }
      const tempPath: string = downloadDir + '/' + Date.now().toString() + '_' + safeName;
      this.pendingDownloadNames.set(item.getGuid(), safeName);
      item.start(tempPath);
      this.notifyToast('开始下载：' + safeName);
    } catch (err) {
      DiagnosticLogger.warn('NETWORK', 'WebModal', 'onBeforeDownload start failed: ' + JSON.stringify(err));
      try {
        item.cancel();
      } catch (_ignored) {
        // ignore
      }
      this.notifyToast('启动下载失败，请重试');
    }
  }

  private async handleDownloadFinish(item: webview.WebDownloadItem): Promise<void> {
    const guid: string = item.getGuid();
    const safeName: string = this.pendingDownloadNames.get(guid) ??
      this.sanitizeDownloadFileName(item.getSuggestedFileName(), item.getUrl());
    this.pendingDownloadNames.delete(guid);
    const fullPath: string = item.getFullPath();
    if (fullPath.length === 0) {
      this.notifyToast('下载完成：' + safeName);
      return;
    }
    try {
      const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const saveOpts: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      saveOpts.newFileNames = [safeName];
      const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(ctx);
      const uris: Array<string> = await docPicker.save(saveOpts);
      if (uris.length === 0) {
        this.cleanupTempDownloadFile(fullPath);
        this.notifyToast('已取消保存');
        return;
      }
      const destFile: fileIo.File = fileIo.openSync(
        uris[0],
        fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC
      );
      try {
        fileIo.copyFileSync(fullPath, destFile.fd);
      } finally {
        fileIo.closeSync(destFile);
      }
      this.cleanupTempDownloadFile(fullPath);
      this.notifyToast('已保存：' + safeName);
    } catch (err) {
      DiagnosticLogger.warn('NETWORK', 'WebModal', 'DocumentViewPicker save failed: ' + JSON.stringify(err));
      this.notifyToast('已下载至应用缓存：' + safeName);
    }
  }

  private handleDownloadFailed(item: webview.WebDownloadItem): void {
    const guid: string = item.getGuid();
    this.pendingDownloadNames.delete(guid);
    this.cleanupTempDownloadFile(item.getFullPath());
    DiagnosticLogger.warn(
      'NETWORK',
      'WebModal',
      'Web download failed code=' + String(item.getLastErrorCode())
    );
    this.notifyToast('下载失败，请稍后重试');
  }

  private reloadAfterRenderExit(): void {
    this.renderExited = false;
    this.statusHint = '';
    try {
      this.controller.loadUrl(this.activeBrowseUrl());
    } catch (_err) {
      // ignore
    }
  }

  private resolvedInitialUrl(): string {
    const trimmed: string = this.url.trim();
    return trimmed.length > 0 ? trimmed : 'https://linux.do/';
  }

  private animEnabled(): boolean {
    return this.enableAnimations;
  }

  private compactSheetTransition(): TransitionEffect {
    if (!this.animEnabled()) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 40 }))
        .animation({ duration: 210, curve: Curve.FastOutSlowIn }),
      TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 28 }))
        .animation({ duration: 150, curve: Curve.EaseIn })
    );
  }

  private loadRawScripts(): void {
    try {
      const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
      const forumBytes: Uint8Array = ctx.resourceManager.getRawFileContentSync('visible-forum-page.js');
      const loginBytes: Uint8Array = ctx.resourceManager.getRawFileContentSync('visible-login-session.js');
      this.forumInspectScript = decoder.decodeToString(forumBytes);
      this.loginSessionScript = decoder.decodeToString(loginBytes);
      this.loginFrameLayoutScript = decoder.decodeToString(ctx.resourceManager.getRawFileContentSync('login-frame-layout.js'));
    } catch (err) {
      DiagnosticLogger.warn('NETWORK', 'WebModal', 'Could not load rawfile probe scripts: ' + JSON.stringify(err));
    }
  }

  private startProbeLoop(): void {
    this.stopProbeLoop();
    this.probeTimerId = setInterval(() => {
      if (this.completed) {
        return;
      }
      this.runSessionProbe(false);
    }, 300);
  }

  private stopProbeLoop(): void {
    if (this.probeTimerId >= 0) {
      clearInterval(this.probeTimerId);
      this.probeTimerId = -1;
    }
  }

  private runSessionProbe(localOnly: boolean = false): void {
    if (this.forumInspectScript.length === 0 || !this.controllerAttached || this.disposed) {
      return;
    }
    if (
      this.mode === 'login' &&
      (this.returningFromChallenge || this.currentUrl.toLowerCase().startsWith('https://linux.do/challenge'))
    ) {
      return;
    }
    const capturedEpoch: number = this.navEpoch;
    if (this.mode === 'login' && this.loginSessionScript.length > 0) {
      const owner: string = this.loginProbeOwner.length > 0 ? this.loginProbeOwner : 'harmony_modal';
      const script: string = '(function(){try{var fn=' + this.forumInspectScript + ';var run=' +
        this.loginSessionScript + ';return run(' + JSON.stringify(owner) + ', fn, ' +
        (localOnly ? 'true' : 'false') + ', true);}catch(e){return JSON.stringify({state:"idle"});}})()';
      this.controller.runJavaScript(script).then((raw: string) => {
        if (this.disposed || capturedEpoch !== this.navEpoch) {
          return;
        }
        this.handleLoginProbeResult(raw);
      }).catch(() => {
        // wait for next tick
      });
    }
  }

  private unwrapJsString(raw: string): string {
    const trimmed: string = raw.trim();
    if (trimmed.startsWith('"') && trimmed.endsWith('"')) {
      try {
        return JSON.parse(trimmed) as string;
      } catch (_err) {
        return trimmed;
      }
    }
    return trimmed;
  }

  private completeTier2ChallengeAndReturnToInitialUrl(): void {
    if (this.returningFromChallenge) {
      return;
    }
    this.returningFromChallenge = true;
    const capturedPivotEpoch: number = ++this.pivotEpoch;
    this.transitionMaskMessage = '正在确认验证结果…';
    this.challengeCount = 0;
    this.firstChallengeAtMs = 0;
    this.challengeLooping = false;
    this.resetLoopEgressDiagnosisState();
    this.clearChallengeLoopTimer();
    this.challengeWidgetBlocked = false;
    try {
      this.controller.stop();
    } catch (_err) {
      // ignore
    }
    const finalizeReturn = async (): Promise<void> => {
      try {
        await webview.WebCookieManager.saveCookieAsync();
      } catch (_err) {
        // ignore
      }
      let freshCf: string = '';
      for (let attempt = 0; attempt < 6; attempt++) {
        if (this.disposed || this.completed || capturedPivotEpoch !== this.pivotEpoch) {
          return;
        }
        freshCf = ArkWebApiBridge.shared().noteVerifyRotatedFromCookieJar();
        if (freshCf.length > 0) {
          break;
        }
        if (attempt < 5) {
          await new Promise<void>((resolve) => {
            setTimeout(() => resolve(), 100);
          });
        }
      }
      if (this.disposed || this.completed || capturedPivotEpoch !== this.pivotEpoch) {
        return;
      }
      DiagnosticLogger.info(
        'AUTH',
        'WebLogin',
        'Tier-2 /challenge completed (cfTag=' + DiagnosticLogger.secretTag('cf', freshCf) +
          ', mode=' + this.mode + '); returning to modal target'
      );
      const restoreUrl: string = resolveModalPostChallengeReturnUrl(
        this.mode,
        this.resolvedInitialUrl(),
        this.pivotedFromUrl
      );
      this.currentUrl = restoreUrl;
      try {
        this.controller.loadUrl(restoreUrl);
      } catch (_err) {
        this.transitionMaskMessage = '';
      }
    };
    finalizeReturn().catch(() => {
      if (capturedPivotEpoch === this.pivotEpoch) {
        this.transitionMaskMessage = '';
      }
    });
  }

  private dismissLoginKeyboard(): void {
    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch (_err) {
      // ignore
    }
    try {
      inputMethod.getController().stopInputSession().catch(() => {
        // ignore
      });
    } catch (_err) {
      // ignore
    }
  }

  private syncPreloadedReactionsFromPage(): void {
    try {
      this.controller.runJavaScript(
        '(function(){try{var el=document.getElementById("data-preloaded");return el?(el.getAttribute("data-preloaded")||el.textContent||""):"";}catch(e){return "";}})()'
      ).then((raw: string) => {
        const jsonStr: string = this.unwrapJsString(raw);
        if (jsonStr.length > 0) {
          DiscourseClient.syncEnabledReactionsFromPreloadedJson(jsonStr);
        }
      }).catch(() => {
        // ignore
      });
    } catch (_err) {
      // ignore
    }
  }

  private handleLoginProbeResult(raw: string): void {
    if (this.completed) {
      return;
    }
    const text: string = this.unwrapJsString(raw);
    if (text.includes('"state":"challenge"')) {
      this.loginSlowHintVisible = false;
      this.loginRetryConfirmVisible = false;
      this.statusHint = '正在完成安全确认…';
      return;
    }
    if (text.includes('"state":"settling"') || text.includes('"state":"waiting"')) {
      this.loginSlowHintVisible = false;
      this.loginRetryConfirmVisible = false;
      this.statusHint = '正在同步登录状态…';
      return;
    }
    if (text.includes('"state":"login"')) {
      this.loginRetryConfirmVisible = false;
      return;
    }
    if (
      text.includes('"state":"guest"') ||
      text.includes('"state":"lookupChallenge"') ||
      text.includes('"state":"denied"') ||
      text.includes('"state":"error"')
    ) {
      this.loginRetryConfirmVisible = true;
      this.statusHint = text.includes('"state":"lookupChallenge"')
        ? '安全确认后请点击重新确认登录'
        : '暂未读取到登录态，可点击重新确认登录';
      return;
    }
    if (text.includes('"state":"ready"')) {
      this.beginPostLoginSettle();
    }
  }

  private beginPostLoginSettle(): void {
    if (this.completed || this.settleStartedAtMs > 0) {
      return;
    }
    this.loginSlowHintVisible = false;
    this.loginRetryConfirmVisible = false;
    this.statusHint = '正在同步登录状态…';
    this.stopProbeLoop();
    this.stopLoginSlowTimer();
    this.dismissLoginKeyboard();
    this.syncPreloadedReactionsFromPage();
    const cookies: string = ArkWebApiBridge.shared().readCookies();
    this.settleSessionGen = ArkWebApiBridge.shared().getSessionGen();
    this.settleBaselineT = ArkWebApiBridge.extractCookieValue(cookies, '_t');
    this.settleBaselineRt = ArkWebApiBridge.extractCookieValue(cookies, '_rt');
    this.settleRtRotated = false;
    this.settleStartedAtMs = Date.now();
    // Always re-anchor `pageFinishedAtMs` to settle start so a pre-login `/login` load timestamp
    // accumulated while typing credentials can never satisfy the 6.5s floor at `parkedElapsedMs = 0ms`.
    this.pageFinishedAtMs = this.pageFinished ? this.settleStartedAtMs : 0;
    this.evaluatePostLoginSettleStep();
    if (!this.completed && this.settleStartedAtMs > 0 && this.settleTimerId < 0) {
      this.settleTimerId = setInterval(() => {
        this.evaluatePostLoginSettleStep();
      }, PostLoginSettlePolicy.POLL_INTERVAL_MS);
    }
  }

  private evaluatePostLoginSettleStep(): void {
    if (this.completed || this.settleStartedAtMs <= 0) {
      return;
    }
    const nowMs: number = Date.now();
    const liveCookies: string = ArkWebApiBridge.shared().readCookies();
    const liveT: string = ArkWebApiBridge.extractCookieValue(liveCookies, '_t');
    const liveRt: string = ArkWebApiBridge.extractCookieValue(liveCookies, '_rt');
    if (liveRt.length > 0 && liveRt !== this.settleBaselineRt) {
      this.settleRtRotated = true;
      this.settleBaselineRt = liveRt;
    }
    if (this.settleBaselineT.length === 0 && liveT.length > 0) {
      this.settleBaselineT = liveT;
    }
    const genMatches: boolean = this.settleSessionGen < 0 ||
      ArkWebApiBridge.shared().getSessionGen() === this.settleSessionGen;
    const sessionStillMatches: boolean = !this.disposed &&
      this.mode === 'login' &&
      genMatches &&
      (this.settleBaselineT.length === 0 || (liveT.length > 0 && liveT === this.settleBaselineT));
    const parkedElapsedMs: number = Math.max(0, nowMs - this.settleStartedAtMs);
    const pageFinishedElapsedMs: number | null = this.pageFinishedAtMs > 0
      ? Math.max(0, nowMs - this.pageFinishedAtMs)
      : null;
    const verdict: PostLoginSettleResult = PostLoginSettlePolicy.evaluateSettleTick(
      parkedElapsedMs,
      pageFinishedElapsedMs,
      this.settleRtRotated,
      sessionStillMatches
    );
    if (verdict.decision === 'abort_session_changed') {
      DiagnosticLogger.warn('AUTH', 'WebModal', 'Aborted post-login settle: ' + verdict.reason);
      this.resetPostLoginSettleState();
      this.statusHint = '';
      if (!this.disposed && this.mode === 'login') {
        this.loginRetryConfirmVisible = true;
        this.loginProbeOwner = this.nextLoginProbeOwner();
        this.startProbeLoop();
      }
      return;
    }
    if (verdict.decision === 'complete') {
      this.completePostLoginSettle(verdict.reason);
      return;
    }
    if (sessionStillMatches && parkedElapsedMs >= PostLoginSettlePolicy.HARD_MAX_PARK_MS) {
      this.completePostLoginSettle('hard_cap_fallback');
    }
  }

  private completePostLoginSettle(reason: string): void {
    if (this.completed) {
      return;
    }
    this.completed = true;
    this.resetPostLoginSettleState();
    DiagnosticLogger.info('AUTH', 'WebModal', 'Detected completed LINUX DO login in ArkWeb (settle=' + reason + ')');
    PostLoginSettlePolicy.resetVerifyCoordinatorOnSessionChange(Date.now());
    ArkWebApiBridge.shared().persistAuthCookiesToStore().then(() => {
      if (this.disposed) {
        this.releaseAllBridgeGates();
        return;
      }
      this.releaseAllBridgeGates();
      ArkWebApiBridge.shared().ensureOriginLoaded();
      this.onLoginSucceeded();
    }).catch((err: Object) => {
      DiagnosticLogger.warn(
        'AUTH',
        'WebModal',
        'Failed to persist auth cookies after post-login settle: ' + String(err)
      );
      this.releaseAllBridgeGates();
      if (this.disposed) {
        return;
      }
      this.completed = false;
      this.statusHint = '';
      this.loginRetryConfirmVisible = true;
    });
  }

  @Builder
  private buildWebContent() {
    Web({ src: this.resolvedInitialUrl(), controller: this.controller })
      .width('100%')
      .layoutWeight(1)
      .javaScriptAccess(true)
      .domStorageAccess(true)
      .databaseAccess(true)
      .mixedMode(MixedMode.Compatible)
      .multiWindowAccess(true)
      .cacheMode(CacheMode.Default)
      .fileAccess(false)
      .zoomAccess(true)
      // Pin text zoom at 100% on login/verification modals so system font scaling (e.g. 1.15x+)
      // never distorts fixed-dimension Cloudflare Turnstile iframes (aligned with Android).
      .textZoomRatio(100)
      // Never enable ArkWeb algorithmic dark-mode inversion on login/challenge modals:
      // Cloudflare Turnstile natively respects dark styles and algorithmic inversion
      // corrupts Turnstile SVG/checkbox layers into broken white dots/squares.
      .darkMode(WebDarkMode.Off)
      .onControllerAttached(() => {
        this.controllerAttached = true;
        this.attachDownloadDelegateIfNeeded();
      })
      .onLoadIntercept((event) => {
        if (event === undefined) {
          return false;
        }
        const reqUrl: string = event.data.getRequestUrl();
        const mainFrame: boolean = event.data.isMainFrame();
        if (!this.isAllowedWebLoadUrl(reqUrl, mainFrame)) {
          DiagnosticLogger.warn(
            'NETWORK',
            'WebModal',
            'Blocked non-HTTP web load main=' + (mainFrame ? '1' : '0') + ' scheme=' + reqUrl.slice(0, 32)
          );
          return true;
        }
        return false;
      })
      .onAlert((event) => {
        if (event !== undefined) {
          this.showWebAlertDialog(event.message, event.result);
        }
        return true;
      })
      .onConfirm((event) => {
        if (event !== undefined) {
          this.showWebConfirmDialog(event.message, event.result);
        }
        return true;
      })
      .onPrompt((event) => {
        if (event !== undefined) {
          this.cancelPendingJsPrompt();
          this.pendingPromptResult = event.result;
          this.jsPromptMessage = event.message.length > 0 ? event.message : '请输入内容';
          this.jsPromptInput = event.value;
          this.jsPromptVisible = true;
        }
        return true;
      })
      .onBeforeUnload((event) => {
        if (event !== undefined) {
          event.result.handleConfirm();
        }
        return true;
      })
      .onWindowNew((event) => {
        if (event === undefined) {
          return;
        }
        try {
          event.handler.setWebController(null);
        } catch (_err) {
          // ignore
        }
        if (!event.isUserTrigger) {
          return;
        }
        const targetUrl: string = event.targetUrl.trim();
        if (!this.isAllowedWebLoadUrl(targetUrl, true) || targetUrl.toLowerCase() === 'about:blank') {
          return;
        }
        if (this.mode === 'login' || this.mode === 'browse' || this.isInModalNavigationHost(targetUrl)) {
          try {
            this.controller.loadUrl(targetUrl);
          } catch (_err) {
            // ignore
          }
        } else {
          this.onOpenInSystemBrowser(targetUrl);
        }
      })
      .onShowFileSelector((event) => {
        if (event === undefined) {
          return false;
        }
        this.handleWebFileSelector(event.result, event.fileSelector);
        return true;
      })
      .onRenderExited((event) => {
        this.renderExited = true;
        this.pageFinished = false;
        this.pageFinishedAtMs = 0;
        this.statusHint = '页面渲染进程已中断，请点击重新加载';
        DiagnosticLogger.warn(
          'NETWORK',
          'WebModal',
          'ArkWeb render exited mode=' + this.mode + ' reason=' +
            (event !== undefined ? String(event.renderExitReason) : 'unknown')
        );
      })
      .onConsole((event) => {
        if (event !== undefined) {
          const msg: string = event.message.getMessage();
          const srcHost: string = EchGatewayBridge.extractHostFromUrl(event.message.getSourceId());
          if (this.isChallengeProtectedModal() && !this.completed && isChallengeFramePageLoopingConsoleMessage(msg)) {
            this.challengeWidgetBlocked = true;
          }
          if (event.message.getMessageLevel() === MessageLevel.Error && this.consoleErrCount < 12) {
            if (DiagnosticLogger.isNoisyWebViewConsoleError(srcHost, msg)) {
              return false;
            }
            const dedupeKey: string = srcHost + '|' + msg.slice(0, 120);
            if (this.seenConsoleErrors.has(dedupeKey)) {
              return false;
            }
            this.seenConsoleErrors.add(dedupeKey);
            this.consoleErrCount += 1;
            DiagnosticLogger.warn(
              'NETWORK',
              'WebConsole',
              '[' + this.mode + '] ' + msg.slice(0, 180)
            );
          }
        }
        return false;
      })
      .onPageBegin((event) => {
        const beginUrl: string = event !== undefined ? event.url : '';
        if (beginUrl.length > 0) {
          this.currentUrl = beginUrl;
        }
        this.renderExited = false;
        if (this.mode === 'login') {
          this.dismissLoginKeyboard();
        }
        this.navEpoch += 1;
        this.pageFinished = false;
        this.pageFinishedAtMs = 0;
      })
      .onRefreshAccessedHistory((event) => {
        if (event !== undefined && event.url.length > 0) {
          this.currentUrl = event.url;
        }
        if (this.mode === 'browse') {
          try {
            this.canGoBack = shouldNavigateBackInsideModal(false, this.controller.accessBackward(), this.currentUrl);
          } catch (_err) {
            this.canGoBack = false;
          }
        } else if (
          this.mode === 'login' &&
          this.currentUrl.startsWith('https://linux.do') &&
          !this.isChallengeRoute(this.currentUrl) &&
          !this.completed
        ) {
          this.runSessionProbe(true);
        }
      })
      .onProgressChange((event) => {
        if (event !== undefined) {
          this.progress = event.newProgress;
        }
      })
      .onTitleReceive((event) => {
        if (event !== undefined && event.title.trim().length > 0 && this.mode === 'browse') {
          this.currentTitle = event.title.trim();
        }
      })
      .onHttpErrorReceive((event) => {
        if (event === undefined) {
          return;
        }
        const reqUrl: string = event.request.getRequestUrl();
        const code: number = event.response.getResponseCode();
        let cfMitigated: string = '';
        const headers: Array<Header> = event.response.getResponseHeader();
        for (let i = 0; i < headers.length; i++) {
          if (headers[i].headerKey.toLowerCase() === 'cf-mitigated') {
            cfMitigated = headers[i].headerValue.toLowerCase();
            break;
          }
        }
        const isChallengeResp: boolean = new BridgeHttpResponse(code, '', cfMitigated).isCloudflareChallenge();
        if (this.isChallengeProtectedModal() && !this.completed && !this.disposed) {
          const candidateReturnUrl: string = event.request.isMainFrame()
            ? reqUrl
            : (this.currentUrl.length > 0 ? this.currentUrl : this.resolvedInitialUrl());
          const pivotAction: string = decideLoginChallengePivot(
            this.currentUrl,
            reqUrl,
            event.request.isMainFrame(),
            code,
            isChallengeResp,
            this.alreadyPivotedToChallenge
          );
          if (pivotAction === 'pivot_to_tier2_challenge' && !this.alreadyPivotedToChallenge) {
            this.alreadyPivotedToChallenge = true;
            this.pivotedFromUrl = candidateReturnUrl;
            this.returningFromChallenge = false;
            const capturedPivotEpoch: number = ++this.pivotEpoch;
            this.transitionMaskMessage = '正在准备安全确认…';
            this.challengeCount = 0;
            this.firstChallengeAtMs = 0;
            this.challengeLooping = false;
            this.resetLoopEgressDiagnosisState();
            this.clearChallengeLoopTimer();
            try {
              this.controller.stop();
            } catch (_err) {
              // ignore
            }
            ArkWebApiBridge.shared().noteChallengedClearance();
            HarmonyLindoWebViewHost.shared().purgeAllForumClearanceCookies().then(() => {
              if (!this.disposed && !this.completed && capturedPivotEpoch === this.pivotEpoch) {
                this.currentUrl = 'https://linux.do/challenge';
                try {
                  this.controller.loadUrl('https://linux.do/challenge');
                } catch (_err) {
                  this.transitionMaskMessage = '';
                }
              }
            }).catch(() => {
              if (capturedPivotEpoch === this.pivotEpoch) {
                this.transitionMaskMessage = '';
              }
            });
            return;
          }
          if (pivotAction === 'return_from_tier2_challenge_to_login' && !this.returningFromChallenge) {
            this.completeTier2ChallengeAndReturnToInitialUrl();
            return;
          }
        }
        if (!event.request.isMainFrame()) {
          const subHost: string = EchGatewayBridge.extractHostFromUrl(reqUrl);
          const subPath: string = DiagnosticLogger.normalizePathForTelemetry(reqUrl);
          if (DiagnosticLogger.isBenignModalHttpError(subHost, subPath, code, false)) {
            return;
          }
          if (
            code >= 400 &&
            this.httpErrLogCount < 12 &&
            (reqUrl.includes('linux.do') || reqUrl.includes('challenges.cloudflare.com'))
          ) {
            const subKey: string = code.toString() + '|' + subHost + '|' + subPath;
            if (this.seenSubresourceHttpErrors.has(subKey)) {
              return;
            }
            this.seenSubresourceHttpErrors.add(subKey);
            this.httpErrLogCount += 1;
            DiagnosticLogger.warn(
              'NETWORK',
              'WebModal',
              'Subresource HTTP ' + code.toString() + ' url=' + subPath
            );
          }
          return;
        }
        DiagnosticLogger.info('NETWORK', 'WebModal', 'MainFrame HTTP ' + code.toString() + ' cf=' + cfMitigated + ' epoch=' + this.navEpoch.toString() + ' url=' + reqUrl);
        if (isChallengeResp) {
          this.transitionMaskMessage = '';
          ArkWebApiBridge.shared().noteChallengedClearance();
          this.challengeCount += 1;
          this.noteChallengeResponseObserved();
          this.statusHint = '请按页面提示完成安全确认';
        }
      })
      .onErrorReceive((event) => {
        if (event === undefined) {
          return;
        }
        if (!event.request.isMainFrame()) {
          if (this.isChallengeProtectedModal() && !this.completed) {
            const reqUrl: string = event.request.getRequestUrl();
            const reqHost: string = EchGatewayBridge.extractHostFromUrl(reqUrl).toLowerCase();
            const queryIdx: number = reqUrl.indexOf('?');
            const cleanReqUrl: string = queryIdx >= 0 ? reqUrl.slice(0, queryIdx) : reqUrl;
            const schemeIdx: number = cleanReqUrl.indexOf('://');
            const slashIdx: number = schemeIdx >= 0 ? cleanReqUrl.indexOf('/', schemeIdx + 3) : cleanReqUrl.indexOf('/');
            const reqPath: string = slashIdx >= 0 ? cleanReqUrl.slice(slashIdx) : '';
            const errCode: number = event.error.getErrorCode();
            const desc: string = event.error.getErrorInfo().trim().slice(0, 80);
            const relevant: boolean = reqHost.includes('cloudflare.com') ||
              reqHost.includes('hcaptcha.com') ||
              reqHost.includes('recaptcha.net') ||
              reqHost.endsWith('linux.do');
            if (isCriticalChallengeWidgetSubresourceFailure(reqHost, desc, errCode, reqPath)) {
              this.challengeWidgetBlocked = true;
            }
            if (relevant) {
              this.subresNetErrCount += 1;
              if (this.subresNetErrCount <= 12) {
                const normPath: string = DiagnosticLogger.normalizePathForTelemetry(reqUrl);
                const sinceOpenMs: number = this.openedAtMs > 0 ? Math.max(0, Date.now() - this.openedAtMs) : 0;
                DiagnosticLogger.warn(
                  'AUTH',
                  'WebLogin',
                  'Subresource network error (host=' + reqHost +
                    ', path=' + normPath +
                    ', code=' + errCode.toString() +
                    ', desc=' + (desc.length > 0 ? desc : 'none') +
                    ', sinceOpenMs=' + sinceOpenMs.toString() +
                    ', proxyOverride=' + EchGatewayBridge.proxyOverrideDiagnosticTag() + ')'
                );
              }
            }
          }
          return;
        }
        const mainErrCode: number = event.error.getErrorCode();
        const mainErrInfo: string = event.error.getErrorInfo();
        DiagnosticLogger.warn('NETWORK', 'WebModal', 'MainFrame net error: ' + mainErrInfo + ' code=' + mainErrCode.toString() + ' url=' + event.request.getRequestUrl());
        if (mainErrCode !== -3 && !mainErrInfo.toUpperCase().includes('ERR_ABORTED')) {
          this.returningFromChallenge = false;
          this.transitionMaskMessage = '';
        }
      })
      .onPageEnd(() => {
        this.pageFinished = true;
        if (this.pageFinishedAtMs <= 0) {
          this.pageFinishedAtMs = Date.now();
        }
        const onChallengeDoc: boolean = this.isChallengeRoute(this.currentUrl);
        const hasActiveChallengePivot: boolean = this.alreadyPivotedToChallenge || this.returningFromChallenge;
        let justClearedHistory: boolean = false;
        if (this.mode === 'login' || hasActiveChallengePivot) {
          if (onChallengeDoc) {
            if (this.alreadyPivotedToChallenge && !this.returningFromChallenge) {
              this.transitionMaskMessage = '';
              const capturedEpoch: number = this.pivotEpoch;
              try {
                this.controller.runJavaScript(
                  '(function(){try{var d=document;if(!d||d.readyState==="loading")return "loading";' +
                    'if(d.getElementById("challenge-form")||d.querySelector("[id^=\\"cf-chl-widget-\\"],script[src*=\\"/cdn-cgi/challenge-platform/\\"],iframe[src*=\\"challenges.cloudflare.com\\"]"))return "cf";' +
                    'return (d.getElementById("data-preloaded")||d.getElementById("d-splash")||d.querySelector(".page-not-found"))?"origin":"other";' +
                    '}catch(_){return "err";}})()'
                ).then((rawState: string) => {
                  if (!this.disposed && !this.completed &&
                    capturedEpoch === this.pivotEpoch &&
                    this.alreadyPivotedToChallenge && !this.returningFromChallenge &&
                    this.unwrapJsString(rawState) === 'origin') {
                    this.completeTier2ChallengeAndReturnToInitialUrl();
                  }
                }).catch(() => {});
              } catch (_err) {
                // ignore
              }
            } else if (!this.returningFromChallenge) {
              this.transitionMaskMessage = '';
            }
          } else {
            if (!(this.alreadyPivotedToChallenge && !this.returningFromChallenge && this.transitionMaskMessage === '正在准备安全确认…')) {
              this.transitionMaskMessage = '';
              if (this.returningFromChallenge) {
                this.returningFromChallenge = false;
                if (this.challengeCount === 0) {
                  this.pivotedFromUrl = '';
                }
                justClearedHistory = true;
                try {
                  this.controller.clearHistory();
                } catch (_err) {
                  // ignore
                }
              }
            }
          }
        }
        if (this.mode === 'login') {
          this.loginSlowHintVisible = false;
          this.stopLoginSlowTimer();
          if (!onChallengeDoc &&
            !(this.alreadyPivotedToChallenge && !this.returningFromChallenge && this.transitionMaskMessage === '正在准备安全确认…')) {
            if (this.loginCompactScale) {
              try {
                this.controller.runJavaScript(
                  '(function(){try{if(document&&document.documentElement){document.documentElement.style.zoom="0.86";}}catch(_){}})()'
                ).catch(() => {});
              } catch (_err) {
                // ignore
              }
            }
            if (this.loginFrameLayoutScript.length > 0) {
              try {
                this.controller.runJavaScript(this.loginFrameLayoutScript).catch((_err: BusinessError) => {});
              } catch (_err) {
                // The page may have closed while loading.
              }
            }
            this.runSessionProbe(true);
          }
        } else if (this.mode === 'browse') {
          if (justClearedHistory) {
            this.canGoBack = false;
          } else {
            try {
              this.canGoBack = shouldNavigateBackInsideModal(false, this.controller.accessBackward(), this.currentUrl);
            } catch (_err) {
              this.canGoBack = false;
            }
          }
        }
      })
      .onSslErrorEvent((event) => {
        const targetUrl: string = event.url.length > 0 ? event.url : 'https://linux.do/';
        const chain: Array<Uint8Array> | undefined = deviceInfo.sdkApiVersion >= 20 ? event.certChainData : undefined;
        if (EchGatewayBridge.verifyGatewaySslCert(targetUrl, chain)) {
          event.handler.handleConfirm();
        } else {
          DiagnosticLogger.warn(
            'AUTH',
            'WebModal',
            'Rejected non-ECH SSL error (host=' + EchGatewayBridge.extractHostFromUrl(targetUrl) +
              ', proxyOverride=' + EchGatewayBridge.proxyOverrideDiagnosticTag() + ')'
          );
          event.handler.handleCancel();
        }
      })
  }

  @Builder
  private renderJsPromptOverlay() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#73000000')
        .onClick(() => {
          this.cancelPendingJsPrompt();
        })

      Column({ space: 14 }) {
        Text('网页输入')
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.inkPrimary)
          .width('100%')

        Text(this.jsPromptMessage)
          .fontSize(13.5)
          .lineHeight(20)
          .fontColor(this.palette.inkSecondary)
          .width('100%')

        TextInput({ text: this.jsPromptInput, placeholder: '请输入内容' })
          .width('100%')
          .height(40)
          .fontSize(14)
          .fontColor(this.palette.inkPrimary)
          .placeholderColor(this.palette.inkTertiary)
          .backgroundColor(this.palette.subtleSurface)
          .borderRadius(10)
          .padding({ left: 12, right: 12 })
          .onChange((val: string) => {
            this.jsPromptInput = val;
          })
          .onSubmit(() => {
            this.confirmPendingJsPrompt();
          })

        Row({ space: 10 }) {
          Blank()
          Text('取消')
            .fontSize(13.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.inkSecondary)
            .padding({ left: 14, right: 14, top: 8, bottom: 8 })
            .borderRadius(10)
            .backgroundColor(this.palette.subtleSurface)
            .onClick(() => {
              this.cancelPendingJsPrompt();
            })

          Text('确定')
            .fontSize(13.5)
            .fontWeight(600)
            .fontColor(this.palette.onAccent)
            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
            .borderRadius(10)
            .backgroundColor(this.palette.brandGold)
            .onClick(() => {
              this.confirmPendingJsPrompt();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width(Math.min(340, Math.max(260, this.windowWidthVp - 48)))
      .padding(20)
      .borderRadius(16)
      .backgroundColor(this.palette.elevatedCardSurface)
      .border({ width: 0.5, color: this.palette.hairline })
      .shadow({ radius: 22, color: '#45000000', offsetX: 0, offsetY: 8 })
      .onClick(() => {
        // absorb dialog card taps
      })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private renderRescueBanner() {
    Row({ space: 8 }) {
      Row()
        .width(6)
        .height(6)
        .borderRadius(3)
        .backgroundColor(this.palette.brandGold)
      Text(this.activeWidgetBlockedHint())
        .fontSize(11.5)
        .fontColor(this.palette.inkSecondary)
        .lineHeight(16)
        .layoutWeight(1)
      Text((this.reverseRescueTargetMode().length > 0 || this.canOfferSmartEchSwitch())
        ? (this.switchingToSystemNetwork ? '切换中…' : '切换代理优先')
        : '重新加载')
        .fontSize(11.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette.isDark ? '#F3B353' : '#B86E08')
        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
        .borderRadius(this.palette.isLightweight ? 0 : 999)
        .backgroundColor(withHexAlpha(this.palette.brandGold, this.palette.isDark ? '29' : '1F'))
        .border({ width: 0.5, color: withHexAlpha(this.palette.brandGold, this.palette.isDark ? '61' : '57') })
        .onClick(() => {
          const reverseMode: string = this.reverseRescueTargetMode();
          if (reverseMode.length > 0 || this.canOfferSmartEchSwitch()) {
            this.switchToSmartAutoAndReload();
          } else {
            this.handleToolbarRefresh();
          }
        })

      Stack({ alignContent: Alignment.Center }) {
        LinDoIcon({ name: 'Close', sizeVp: 14, color: this.palette.inkTertiary })
      }
      .width(36)
      .height(36)
      .accessibilityText('关闭切换提示')
      .onClick(() => {
        this.rescueBannerDismissed = true;
      })
    }
    .width('100%')
    .padding({ left: 14, right: 6, top: 6, bottom: 6 })
    .backgroundColor(this.palette.isDark ? '#1D1B17' : '#FFFBF3')
    .border({ width: { bottom: 0.5 }, color: this.palette.hairline })
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.mode === 'browse' && this.compactSheet) {
        // v1.1.59 紧凑半屏内嵌页（88% 高、顶部圆角 20vp、适配 LDC 红包 / CDK / 社区小应用）
        Stack({ alignContent: Alignment.Bottom }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor(this.palette.isDark ? '#8A000000' : '#59000000')
            .onClick(() => {
              this.onClose();
            })

          Column({ space: 0 }) {
            Row() {
              Column()
                .width(36)
                .height(4)
                .borderRadius(2)
                .backgroundColor(withHexAlpha(this.palette.inkTertiary, '55'))
            }
            .width('100%')
            .padding({ top: 8, bottom: 2 })
            .justifyContent(FlexAlign.Center)

            Row({ space: 2 }) {
              if (this.canGoBack) {
                Stack({ alignContent: Alignment.Center }) {
                  LinDoIcon({ name: 'ArrowLeft', sizeVp: 17.5, color: this.palette.inkPrimary })
                }
                .width(38)
                .height(40)
                .onClick(() => {
                  if (!this.handleSystemBack()) {
                    this.onClose();
                  }
                })
              }

              Column({ space: 1 }) {
                Text(this.currentTitle.length > 0 ? this.currentTitle : this.title)
                  .fontSize(14)
                  .fontWeight(600)
                  .fontColor(this.palette.inkPrimary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                if (this.statusHint.length > 0) {
                  Text(this.statusHint)
                    .fontSize(10.5)
                    .fontColor(this.palette.inkSecondary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
              .padding({ left: this.canGoBack ? 2 : 12, right: 4 })

              Stack({ alignContent: Alignment.Center }) {
                LinDoIcon({ name: 'Refresh', sizeVp: 16.5, color: this.palette.inkSecondary })
              }
              .width(38)
              .height(40)
              .onClick(() => {
                this.handleToolbarRefresh();
              })

              Stack({ alignContent: Alignment.Center }) {
                LinDoIcon({ name: 'ExternalLink', sizeVp: 16.5, color: this.palette.inkSecondary })
              }
              .width(38)
              .height(40)
              .onClick(() => {
                this.onOpenInSystemBrowser(this.activeBrowseUrl());
              })

              Stack({ alignContent: Alignment.Center }) {
                LinDoIcon({ name: 'Close', sizeVp: 17.5, color: this.palette.inkSecondary })
              }
              .width(38)
              .height(40)
              .onClick(() => {
                this.onClose();
              })
            }
            .width('100%')
            .height(44)
            .padding({ left: 4, right: 6 })
            .alignItems(VerticalAlign.Center)

            Stack({ alignContent: Alignment.Top }) {
              Divider().color(this.palette.hairline).strokeWidth(0.5)
              if (this.progress > 0 && this.progress < 100) {
                Progress({ value: this.progress, total: 100, type: ProgressType.Linear })
                  .width('100%')
                  .height(2)
                  .color(this.palette.brandGold)
                  .backgroundColor(Color.Transparent)
              }
            }
            .width('100%')
            .height(2)

            if (!this.rescueBannerDismissed && this.activeWidgetBlockedHint().length > 0) {
              this.renderRescueBanner()
            }

            Stack({ alignContent: Alignment.Center }) {
              this.buildWebContent()
              if (this.transitionMaskMessage.length > 0 && !this.renderExited) {
                Column({ space: 10 }) {
                  LoadingProgress()
                    .width(24)
                    .height(24)
                    .color(this.palette.brandGold)
                  Text(this.transitionMaskMessage)
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.inkSecondary)
                }
                .width('100%')
                .height('100%')
                .justifyContent(FlexAlign.Center)
                .alignItems(HorizontalAlign.Center)
                .backgroundColor(this.palette.cardSurface)
              }
              if (this.renderExited) {
                Column({ space: 10 }) {
                  LinDoIcon({ name: 'AlertTriangle', sizeVp: 26, color: this.palette.brandGold })
                  Text('页面渲染进程已中断')
                    .fontSize(14)
                    .fontWeight(600)
                    .fontColor(this.palette.inkPrimary)
                  Text('重新加载')
                    .fontSize(12.5)
                    .fontWeight(600)
                    .fontColor(this.palette.onAccent)
                    .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                    .borderRadius(14)
                    .backgroundColor(this.palette.brandGold)
                    .onClick(() => {
                      this.reloadAfterRenderExit();
                    })
                }
                .width('100%')
                .height('100%')
                .justifyContent(FlexAlign.Center)
                .alignItems(HorizontalAlign.Center)
                .backgroundColor(this.palette.cardSurface)
              }
            }
            .width('100%')
            .layoutWeight(1)
          }
          .width('100%')
          .constraintSize({ maxWidth: 520 })
          .height('88%')
          .padding({ bottom: this.keyboardHeightVp > 0 ? 0 : this.bottomAvoidVp })
          .backgroundColor(this.palette.cardSurface)
          .borderRadius({ topLeft: 20, topRight: 20, bottomLeft: 0, bottomRight: 0 })
          .clip(true)
          .border({
            width: { top: 0.5, left: 0.5, right: 0.5 },
            color: this.palette.isDark ? '#1AFFFFFF' : this.palette.hairline
          })
          .shadow({ radius: 22, color: '#40000000', offsetX: 0, offsetY: -6 })
          .transition(this.compactSheetTransition())
          .onClick(() => {
            // absorb taps on sheet chrome
          })
        }
        .width('100%')
        .height('100%')
      } else {
        // 登录模式 & 官方生态浏览模式（全屏）
        Column() {
          Column() {
            Row({ space: 2 }) {
              if (this.mode === 'browse' && this.canGoBack) {
                Stack({ alignContent: Alignment.Center }) {
                  LinDoIcon({ name: 'ArrowLeft', sizeVp: 18, color: this.palette.inkPrimary })
                }
                .width(42)
                .height(44)
                .onClick(() => {
                  if (!this.handleSystemBack()) {
                    this.onClose();
                  }
                })
              }

              Stack({ alignContent: Alignment.Center }) {
                LinDoIcon({ name: 'Close', sizeVp: 18, color: this.palette.inkPrimary })
              }
              .width(44)
              .height(44)
              .onClick(() => {
                this.onClose();
              })

              Column({ space: 1 }) {
                Text(this.currentTitle.length > 0 ? this.currentTitle : this.title)
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.inkPrimary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                if (this.statusHint.length > 0) {
                  Text(this.statusHint)
                    .fontSize(11)
                    .fontColor(this.palette.inkSecondary)
                    .maxLines(1)
                }
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
              .padding({ left: 4, right: 4 })

              if (this.mode === 'login') {
                Text(this.loginCompactScale ? '还原大小' : '适应屏幕')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.inkSecondary)
                  .padding({ left: 8, right: 8, top: 6, bottom: 6 })
                  .borderRadius(12)
                  .backgroundColor(this.palette.subtleSurface)
                  .onClick(() => {
                    this.toggleLoginViewportScale();
                  })
              }

              if (this.mode === 'login' && this.keyboardHeightVp > 0) {
                Text('收起键盘')
                  .fontSize(12.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.brandGold)
                  .padding({ left: 8, right: 8, top: 8, bottom: 8 })
                  .onClick(() => {
                    this.dismissLoginKeyboard();
                  })
              }

              if (this.mode === 'browse') {
                Stack({ alignContent: Alignment.Center }) {
                  LinDoIcon({ name: 'ExternalLink', sizeVp: 17, color: this.palette.inkSecondary })
                }
                .width(42)
                .height(44)
                .onClick(() => {
                  this.onOpenInSystemBrowser(this.activeBrowseUrl());
                })
              }

              if (this.mode === 'login') {
                Stack({ alignContent: Alignment.Center }) {
                  LinDoIcon({ name: 'InfoCircle', sizeVp: 17, color: this.palette.inkSecondary })
                }
                .width(44)
                .height(44)
                .accessibilityText('登录与验证常见问题')
                .onClick(() => {
                  this.showVerifyFaqDialog = true;
                })
              }

              Stack({ alignContent: Alignment.Center }) {
                LinDoIcon({ name: 'Refresh', sizeVp: 17, color: this.palette.inkSecondary })
              }
              .width(44)
              .height(44)
              .onClick(() => {
                this.handleToolbarRefresh();
              })
            }
            .width('100%')
            .height(48)
            .padding({ left: 4, right: 4 })
            .alignItems(VerticalAlign.Center)

            Stack({ alignContent: Alignment.Top }) {
              Divider().color(this.palette.hairline).strokeWidth(0.5)
              if (this.progress > 0 && this.progress < 100) {
                Progress({ value: this.progress, total: 100, type: ProgressType.Linear })
                  .width('100%')
                  .height(2)
                  .color(this.palette.brandGold)
                  .backgroundColor(Color.Transparent)
              }
            }
            .width('100%')
            .height(2)

            if (!this.rescueBannerDismissed && this.activeWidgetBlockedHint().length > 0) {
              this.renderRescueBanner()
            }

            if (this.mode === 'login' && (this.loginSlowHintVisible || this.loginRetryConfirmVisible)) {
              Row({ space: 8 }) {
                Text(
                  this.loginRetryConfirmVisible
                    ? '已完成登录但暂未同步？可手动重新确认。'
                    : '正在加载登录页。也可以返回选择扫码登录。'
                )
                  .fontSize(12)
                  .fontColor(this.palette.inkSecondary)
                  .layoutWeight(1)
                  .maxLines(2)
                if (this.loginRetryConfirmVisible) {
                  Text('重新确认登录')
                    .fontSize(12)
                    .fontWeight(600)
                    .fontColor(this.palette.onAccent)
                    .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                    .borderRadius(12)
                    .backgroundColor(this.palette.brandGold)
                    .onClick(() => {
                      this.retryLoginConfirmNow();
                    })
                } else {
                  Text('返回')
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.brandGold)
                    .padding({ left: 8, right: 8, top: 5, bottom: 5 })
                    .onClick(() => {
                      this.onClose();
                    })
                }
              }
              .width('100%')
              .padding({ left: 14, right: 12, top: 8, bottom: 8 })
              .backgroundColor(this.palette.subtleSurface)
              .border({ width: { bottom: 0.5 }, color: this.palette.hairline })
              .alignItems(VerticalAlign.Center)
            }
          }
          .width('100%')
          .padding({ top: this.topAvoidVp })
          .backgroundColor(this.palette.cardSurface)

          Stack({ alignContent: Alignment.Center }) {
            this.buildWebContent()
            if (this.transitionMaskMessage.length > 0 && !this.renderExited) {
              Column({ space: 10 }) {
                LoadingProgress()
                  .width(24)
                  .height(24)
                  .color(this.palette.brandGold)
                Text(this.transitionMaskMessage)
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.inkSecondary)
              }
              .width('100%')
              .height('100%')
              .justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Center)
              .backgroundColor(this.palette.cardSurface)
            }
            if (this.renderExited) {
              Column({ space: 10 }) {
                LinDoIcon({ name: 'AlertTriangle', sizeVp: 28, color: this.palette.brandGold })
                Text('页面渲染进程已中断')
                  .fontSize(14.5)
                  .fontWeight(600)
                  .fontColor(this.palette.inkPrimary)
                Text('重新加载')
                  .fontSize(13)
                  .fontWeight(600)
                  .fontColor(this.palette.onAccent)
                  .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                  .borderRadius(16)
                  .backgroundColor(this.palette.brandGold)
                  .onClick(() => {
                    this.reloadAfterRenderExit();
                  })
              }
              .width('100%')
              .height('100%')
              .justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Center)
              .backgroundColor(this.palette.cardSurface)
            }
          }
          .width('100%')
          .layoutWeight(1)
        }
        .width('100%')
        .height('100%')
        .padding({ bottom: this.keyboardHeightVp > 0 ? 0 : this.bottomAvoidVp })
        .backgroundColor(this.palette.cardSurface)
      }

      if (this.jsPromptVisible) {
        this.renderJsPromptOverlay()
      }

      if (this.showVerifyFaqDialog) {
        VerificationFaqSheetDialog({
          palette: this.palette,
          enableAnimations: this.enableAnimations,
          onDismiss: () => {
            this.showVerifyFaqDialog = false;
          }
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}
