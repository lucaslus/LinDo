import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { webview } from '@kit.ArkWeb';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { inputMethod } from '@kit.IMEKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { LinDoCopy } from '../core/copy/LinDoCopy';
import { DiagnosticLogger } from '../core/diagnostics/DiagnosticLogger';
import {
  ArkWebApiBridge,
  ClearanceSettleTracker,
  FORUM_DOM_SETTLE_WITHOUT_PAGE_FINISH_MS,
  POST_CHALLENGE_SETTLE_404_BUDGET_MS,
  POST_CHALLENGE_SETTLE_MAX_BUDGET_MS,
  POST_CHALLENGE_SETTLE_POLL_MS,
  POST_CHALLENGE_SETTLE_WINDOW_MS,
  VERIFY_LOOP_GUIDE_URL
} from '../core/network/ArkWebApiBridge';
import { DiscourseClient } from '../core/network/DiscourseClient';
import { EchGatewayBridge, EchStatusSnapshot } from '../core/network/EchGatewayBridge';
import { HarmonyLindoWebViewHost } from '../core/network/HarmonyLindoWebViewHost';
import { HarmonyRustSync, LindoCoreSyncDispatcher } from '../core/network/LindoCoreSyncDispatcher';
import { NetworkPolicyEngine } from '../core/network/NetworkPolicyEngine';
import {
  CHALLENGE_LOOP_MIN_ELAPSED_MS,
  CHALLENGE_LOOP_MIN_RESPONSES,
  canOfferForceDirectRecovery,
  canOfferSmartAutoRecovery,
  describeChallengeWidgetSubresourceBlocked,
  describeDirectFailedWithEchDisabled,
  isChallengeFramePageLoopingConsoleMessage,
  isCriticalChallengeWidgetSubresourceFailure,
  isVerificationChallengeLooping
} from '../core/network/WebBridgeContract';
import { SessionStore } from '../core/storage/SessionStore';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import { APP_STORAGE_KEYBOARD_HEIGHT_VP, BackNavigationBridge, WebModalMode } from '../state/AppState';
import { LinDoIcon } from '../ui/components/LinDoIcons';
import { LinDoWaveDots } from '../ui/LinDoMascot';
import { ChallengeLoopGuidanceNotice } from '../ui/VerificationInlineStatus';

/**
 * 1:1 复刻 Android `AndroidWebLoginModal`：
 * - 登录模式（全屏）：注入 `visible-forum-page.js` + `visible-login-session.js` 自动检测登录完成；
 * - 验证模式（居中 460×460vp 圆角 16vp 卡片）：跟踪开窗前旧 `cf_clearance`，严防 1.2s 误关，升级 `/challenge` 与兜底恢复条；
 * - 浏览模式（全屏）：承载 Connect / Credit / CDK / LD Hub / Wiki 等官方生态页。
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
  @Prop loopHintVisible: boolean = false;
  @Prop enableAnimations: boolean = true;
  onClose: () => void = () => {};
  onLoginSucceeded: () => void = () => {};
  onVerifyPassed: () => void = () => {};
  onOriginReachedWithoutChallenge: () => void = () => {};
  onResetEnv: () => void = () => {};
  onOpenExternalGuide: (url: string) => void = () => {};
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
  @State private resettingEnv: boolean = false;
  @State private challengeCount: number = 0;
  @State private slowLoadDetected: boolean = false;
  @State private loginSlowHintVisible: boolean = false;
  @State private loginRetryConfirmVisible: boolean = false;
  @State private loginCompactScale: boolean = false;
  @State private presentVerifyCard: boolean = true;
  @State private noChallengePrompted: boolean = false;
  @State private verifyCookieReady: boolean = true;
  @State private circuitBroken: boolean = false;
  @State private circuitBreakerDetail: string = '';
  @State private renderExited: boolean = false;
  @State private verifyNetworkErrorMsg: string = '';
  @State private challengeWidgetBlocked: boolean = false;
  @State private switchingToSystemNetwork: boolean = false;
  @State private jsPromptVisible: boolean = false;
  @State private jsPromptMessage: string = '';
  @State private jsPromptInput: string = '';
  private pendingPromptResult: JsResult | null = null;
  @StorageProp(APP_STORAGE_KEYBOARD_HEIGHT_VP) private keyboardHeightVp: number = 0;
  @State private canGoBack: boolean = false;
  @State private storedAnimationsEnabled: boolean = true;
  private backInterceptorId: number = -1;
  private controllerAttached: boolean = false;
  private lastLoadedModalKey: string = '';
  private probeTimerId: number = -1;
  private slowTimerId: number = -1;
  private loginSlowTimerId: number = -1;
  private verifyPresentTimerId: number = -1;
  private forumInspectScript: string = '';
  private loginSessionScript: string = '';
  private loginFrameLayoutScript: string = '';
  private completed: boolean = false;
  private verifySettling: boolean = false;
  private disposed: boolean = false;
  private sawChallenge: boolean = false;
  private reloadedAfterChallenge: boolean = false;
  private escalatedToChallenge: boolean = false;
  private fallbackToRootAttempted: boolean = false;
  private pendingGatewayFailureUrl: string = '';
  private pageFinished: boolean = false;
  private verificationWindowId: number = 0;
  private preVerifyClearances: string[] = [];
  private consoleErrCount: number = 0;
  private httpErrLogCount: number = 0;
  private subresNetErrCount: number = 0;
  private openedAtMs: number = 0;
  private cfTagAtOpen: string = 'none';
  private seenConsoleErrors: Set<string> = new Set<string>();
  private seenSubresourceHttpErrors: Set<string> = new Set<string>();
  private loginGateOwned: boolean = false;
  private verifyGateOwned: boolean = false;
  private loginProbeOwner: string = '';
  private loginProbeSeq: number = 0;
  private navEpoch: number = 0;
  private finishedEpoch: number = -1;
  private failedEpoch: number = -1;
  private challengedEpoch: number = -1;
  private forumDomObservedEpoch: number = -1;
  private forumDomObservedAtMs: number = 0;
  private unchallengedApiProbedEpoch: number = -1;
  private unchallengedApiProbeInFlight: boolean = false;
  private closingSalvageInFlight: boolean = false;
  private pendingErrorBeforeBegin: boolean = false;
  private pendingChallengeBeforeBegin: boolean = false;
  private firstChallengeAtMs: number = 0;
  private challengeLoopTimerId: number = -1;
  @State private challengeLooping: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.storedAnimationsEnabled = SessionStore.loadPreferences().enableAnimations;
    this.currentTitle = this.title;
    this.currentUrl = this.resolvedInitialUrl();
    this.lastLoadedModalKey = this.mode + '|' + this.currentUrl;
    this.completed = false;
    this.verifySettling = false;
    this.sawChallenge = false;
    this.reloadedAfterChallenge = false;
    this.preVerifyClearances = [];
    this.consoleErrCount = 0;
    this.httpErrLogCount = 0;
    this.subresNetErrCount = 0;
    this.openedAtMs = Date.now();
    const rawCfTag: string = ArkWebApiBridge.shared().getCurrentClearanceTag();
    this.cfTagAtOpen = rawCfTag.length > 0 ? rawCfTag : 'none';
    this.seenConsoleErrors.clear();
    this.seenSubresourceHttpErrors.clear();
    this.escalatedToChallenge = false;
    this.fallbackToRootAttempted = false;
    this.pendingGatewayFailureUrl = '';
    this.pageFinished = false;
    this.challengeCount = 0;
    this.slowLoadDetected = false;
    this.loginSlowHintVisible = false;
    this.loginRetryConfirmVisible = false;
    this.loginCompactScale = false;
    this.noChallengePrompted = false;
    this.circuitBroken = false;
    this.circuitBreakerDetail = '';
    this.renderExited = false;
    this.verifyNetworkErrorMsg = '';
    this.challengeWidgetBlocked = false;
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
    this.finishedEpoch = -1;
    this.failedEpoch = -1;
    this.challengedEpoch = -1;
    this.forumDomObservedEpoch = -1;
    this.forumDomObservedAtMs = 0;
    this.unchallengedApiProbedEpoch = -1;
    this.unchallengedApiProbeInFlight = false;
    this.closingSalvageInFlight = false;
    this.pendingErrorBeforeBegin = false;
    this.pendingChallengeBeforeBegin = false;
    this.firstChallengeAtMs = 0;
    this.challengeLooping = false;
    this.clearChallengeLoopTimer();
    this.backInterceptorId = BackNavigationBridge.register(() => this.handleSystemBack(), 100);
    try {
      webview.WebCookieManager.putAcceptCookieEnabled(true);
      webview.WebCookieManager.putAcceptThirdPartyCookieEnabled(true);
    } catch (_err) {
      // ignore
    }
    this.loadRawScripts();
    this.syncBridgeGatesForMode(this.mode);
    if (this.mode === 'verify') {
      this.presentVerifyCard = false;
      this.verifyCookieReady = false;
      this.verificationWindowId = ArkWebApiBridge.shared().bumpVerificationWindow();
      ArkWebApiBridge.shared().noteChallengedClearance();
      DiagnosticLogger.info(
        'NETWORK',
        'SiteVerify',
        'Visible verification card opened window=' + this.verificationWindowId.toString() +
          ' proxyOverride=' + EchGatewayBridge.proxyOverrideDiagnosticTag() +
          ' cf429Hits=' + NetworkPolicyEngine.getCf429ConsecutiveHits().toString() + '/' +
          NetworkPolicyEngine.getCf429SessionHits().toString() +
          ' cfBefore=' + this.cfTagAtOpen +
          ' recentFg=' + ArkWebApiBridge.shared().recentForegroundVerifyRequests().join(',')
      );
      this.startVerifyPresentTimer();
      this.startSlowTimer();
      this.prepareVerifyCookiesAndProbe();
    } else {
      this.presentVerifyCard = true;
      this.verifyCookieReady = true;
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
  }

  aboutToDisappear(): void {
    this.clearChallengeLoopTimer();
    const visibleMs: number = this.openedAtMs > 0 ? Math.max(0, Date.now() - this.openedAtMs) : 0;
    if (this.mode === 'verify') {
      const rawAfter: string = ArkWebApiBridge.shared().getCurrentClearanceTag();
      const cfAfter: string = rawAfter.length > 0 ? rawAfter : 'none';
      DiagnosticLogger.info(
        'NETWORK',
        'SiteVerify',
        'Visible verification page closed (visibleMs=' + visibleMs.toString() +
          ', forumReached=' + (this.completed ? 'true' : 'false') +
          ', challengeObserved=' + (this.sawChallenge ? 'true' : 'false') +
          ', reloadedAfterChallenge=' + (this.reloadedAfterChallenge ? 'true' : 'false') +
          ', circuitBroken=' + (this.circuitBroken ? 'true' : 'false') +
          ', challengeEscalated=' + (this.escalatedToChallenge ? 'true' : 'false') +
          ', noChallengePrompted=' + (this.noChallengePrompted ? 'true' : 'false') +
          ', subresNetErr=' + this.subresNetErrCount.toString() +
          ', subresHttpErr=' + this.httpErrLogCount.toString() +
          ', proxyOverride=' + EchGatewayBridge.proxyOverrideDiagnosticTag() +
          ', cf=' + this.cfTagAtOpen + '->' + cfAfter + ')'
      );
    } else if (this.mode === 'login') {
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
    this.stopSlowTimer();
    this.stopLoginSlowTimer();
    this.stopVerifyPresentTimer();
  }

  private nextLoginProbeOwner(): string {
    this.loginProbeSeq += 1;
    return 'harmony_login_' + Date.now().toString() + '_' + this.loginProbeSeq.toString();
  }

  private syncBridgeGatesForMode(mode: WebModalMode): void {
    const bridge: ArkWebApiBridge = ArkWebApiBridge.shared();
    if (mode === 'login') {
      if (this.verifyGateOwned) {
        bridge.setVerifying(false);
        this.verifyGateOwned = false;
      }
      if (!this.loginGateOwned) {
        bridge.beginLogin(this);
        this.loginGateOwned = true;
      }
    } else if (mode === 'verify') {
      if (this.loginGateOwned) {
        bridge.endLogin(this);
        this.loginGateOwned = false;
      }
      if (!this.verifyGateOwned) {
        bridge.setVerifying(true);
        this.verifyGateOwned = true;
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
    if (this.verifyGateOwned) {
      bridge.setVerifying(false);
      this.verifyGateOwned = false;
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

  private startVerifyPresentTimer(): void {
    this.stopVerifyPresentTimer();
    this.verifyPresentTimerId = setTimeout(() => {
      this.verifyPresentTimerId = -1;
      if (!this.disposed && this.mode === 'verify') {
        this.presentVerifyCard = true;
      }
    }, 1200);
  }

  private stopVerifyPresentTimer(): void {
    if (this.verifyPresentTimerId >= 0) {
      clearTimeout(this.verifyPresentTimerId);
      this.verifyPresentTimerId = -1;
    }
  }

  private revealVerifyCardNow(): void {
    this.stopVerifyPresentTimer();
    if (!this.presentVerifyCard) {
      this.presentVerifyCard = true;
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
    this.loginRetryConfirmVisible = false;
    this.loginProbeOwner = this.nextLoginProbeOwner();
    this.statusHint = '正在重新确认登录态…';
    this.runSessionProbe(false);
  }

  private handleSystemBack(): boolean {
    if (this.jsPromptVisible) {
      this.cancelPendingJsPrompt();
      return true;
    }
    if (this.mode === 'verify') {
      this.requestVerifyDismiss();
      return true;
    }
    if (this.mode === 'browse' && this.controllerAttached && !this.renderExited) {
      try {
        if (this.controller.accessBackward()) {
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
    this.verifySettling = false;
    this.loginSlowHintVisible = false;
    this.loginRetryConfirmVisible = false;
    this.loginCompactScale = false;
    this.cancelPendingJsPrompt();
    this.syncBridgeGatesForMode(this.mode);
    if (this.mode === 'verify') {
      this.presentVerifyCard = false;
      this.verifyCookieReady = false;
      this.sawChallenge = false;
      this.escalatedToChallenge = false;
      this.fallbackToRootAttempted = false;
      this.challengeCount = 0;
      this.slowLoadDetected = false;
      this.noChallengePrompted = false;
      this.circuitBroken = false;
      this.circuitBreakerDetail = '';
      this.reloadedAfterChallenge = false;
      this.verifyNetworkErrorMsg = '';
      this.pendingGatewayFailureUrl = '';
      this.switchingToSystemNetwork = false;
      this.stopLoginSlowTimer();
      this.startVerifyPresentTimer();
      this.startSlowTimer();
      this.prepareVerifyCookiesAndProbe();
      return;
    }
    this.stopSlowTimer();
    this.stopVerifyPresentTimer();
    this.presentVerifyCard = true;
    this.verifyCookieReady = true;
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

  private async prepareVerifyCookiesAndProbe(): Promise<void> {
    try {
      await ArkWebApiBridge.shared().sanitizeStaleClearanceCookiesBeforeVerify(1500, false);
    } catch (_err) {
      // continue even if sanitize fails
    }
    if (!this.disposed) {
      if (!this.reloadedAfterChallenge) {
        this.preVerifyClearances = ArkWebApiBridge.shared().readCurrentClearanceValues();
      }
      ArkWebApiBridge.shared().seedChallengeRejectionInitialTag();
      this.verifyCookieReady = true;
      this.startProbeLoop();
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
    if (!isMainFrame && (lower.startsWith('blob:') || lower.startsWith('data:'))) {
      return true;
    }
    return false;
  }

  private hasSystemTunnel(): boolean {
    return EchGatewayBridge.hasVpnDetected() ||
      EchGatewayBridge.hasSystemHttpProxyDetected() ||
      EchGatewayBridge.isFakeIpDetected();
  }

  private canOfferSystemSwitch(): boolean {
    return EchGatewayBridge.isEchDirectActive() && this.hasSystemTunnel();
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
      return;
    }
    if (this.challengeCount >= CHALLENGE_LOOP_MIN_RESPONSES && this.challengeLoopTimerId < 0) {
      const remainMs: number = Math.max(100, CHALLENGE_LOOP_MIN_ELAPSED_MS - elapsedMs);
      this.challengeLoopTimerId = setTimeout(() => {
        this.challengeLoopTimerId = -1;
        if (!this.disposed && !this.completed && this.challengeCount >= CHALLENGE_LOOP_MIN_RESPONSES) {
          this.challengeLooping = true;
        }
      }, remainMs);
    }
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

  private activeWidgetBlockedHint(): string {
    if ((this.mode !== 'verify' && this.mode !== 'login') || (!this.challengeWidgetBlocked && !this.challengeLooping) ||
      this.verifyNetworkErrorMsg.length > 0 || this.circuitBroken || this.noChallengePrompted) {
      return '';
    }
    if (this.challengeLooping && !this.challengeWidgetBlocked) {
      if (this.canOfferForceDirectSwitch()) {
        return '验证反复跳转，可一键切换内置直连重试';
      }
      return EchGatewayBridge.getSnapshot().vpnLockdownYielded
        ? '验证反复跳转，当前 VPN 禁止绕过，可切换代理为全局模式后重试'
        : '验证反复跳转，请检查代理节点或重新加载';
    }
    if (this.canOfferForceDirectSwitch()) {
      return '验证码加载受阻，可一键切换内置直连绕过异常代理分流';
    }
    const snap: EchStatusSnapshot = EchGatewayBridge.getSnapshot();
    const canSmart: boolean = this.canOfferSmartEchSwitch();
    if (!canSmart) {
      if (LindoCoreSyncDispatcher.hasInvoker()) {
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
      } else if (snap.supported && !snap.vpnLockdownYielded &&
        (EchGatewayBridge.getRoutingMode() === 'ech_force_direct' || snap.active)) {
        return '';
      }
    }
    return describeChallengeWidgetSubresourceBlocked(
      this.hasSystemTunnel(),
      canSmart
    );
  }

  private isLinuxDoMainHostUrl(rawUrl: string): boolean {
    const clean: string = rawUrl.trim().toLowerCase();
    return clean === 'https://linux.do' || clean.startsWith('https://linux.do/');
  }

  private requestVerifyDismiss(): void {
    if (this.completed || this.disposed || this.closingSalvageInFlight) {
      return;
    }
    if (this.noChallengePrompted) {
      this.stopProbeLoop();
      this.stopSlowTimer();
      this.releaseAllBridgeGates();
      this.onOriginReachedWithoutChallenge();
      return;
    }
    const canTrySalvage: boolean =
      this.mode === 'verify' &&
      !this.circuitBroken &&
      !this.noChallengePrompted &&
      this.verifyNetworkErrorMsg.length === 0 &&
      (this.sawChallenge || this.reloadedAfterChallenge) &&
      this.navEpoch >= 2 &&
      this.challengedEpoch !== this.navEpoch &&
      this.isLinuxDoMainHostUrl(this.currentUrl) &&
      this.hasFreshHealthyVerifyClearance();
    if (!canTrySalvage) {
      this.onClose();
      return;
    }
    this.closingSalvageInFlight = true;
    ArkWebApiBridge.shared().flushCookiesAsync().then(async () => {
      if (this.disposed || this.completed) {
        return;
      }
      if (this.hasFreshHealthyVerifyClearance()) {
        this.completed = true;
        this.stopProbeLoop();
        this.stopSlowTimer();
        this.syncPreloadedReactionsFromPage();
        DiagnosticLogger.info(
          'NETWORK',
          'SiteVerify',
          'Salvaged manual verification close after fresh cf_clearance rotation (epoch=' + this.navEpoch.toString() + ')'
        );
        await ArkWebApiBridge.shared().noteVerifyPassed(true);
        ArkWebApiBridge.shared().clearChallengeRejectionTracker();
        await ArkWebApiBridge.shared().persistAuthCookiesToStore();
        this.releaseAllBridgeGates();
        ArkWebApiBridge.shared().ensureOriginLoaded();
        if (!this.disposed) {
          this.onVerifyPassed();
        }
      } else {
        this.onClose();
      }
    }).finally(() => {
      this.closingSalvageInFlight = false;
    });
  }

  private hasFreshHealthyVerifyClearance(): boolean {
    if (!ArkWebApiBridge.shared().hasHealthyUnchallengedClearance()) {
      return false;
    }
    const liveVals: string[] = ArkWebApiBridge.shared().readCurrentClearanceValues();
    for (let i = 0; i < liveVals.length; i++) {
      const val: string = liveVals[i].trim();
      if (
        val.length > 0 &&
        !this.preVerifyClearances.includes(val) &&
        !ArkWebApiBridge.shared().isClearanceChallenged(val)
      ) {
        return true;
      }
    }
    return false;
  }

  private async switchVerifyToSystemNetwork(): Promise<void> {
    if (this.switchingToSystemNetwork) {
      return;
    }
    this.switchingToSystemNetwork = true;
    this.statusHint = '正在切换至系统网络…';
    try {
      await EchGatewayBridge.setRoutingMode('system_default');
    } catch (_err) {
      // ignore
    } finally {
      this.switchingToSystemNetwork = false;
    }
    if (!this.disposed) {
      this.sawChallenge = false;
      this.reloadedAfterChallenge = false;
      this.challengeWidgetBlocked = false;
      this.notifyToast('已切换为跟随系统网络');
      if (this.mode === 'verify') {
        this.restartVerificationLoad();
      } else {
        try {
          this.controller.loadUrl(this.resolvedInitialUrl());
        } catch (_err) {
          // ignore
        }
      }
    }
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
      this.sawChallenge = false;
      this.reloadedAfterChallenge = false;
      this.challengeCount = 0;
      this.firstChallengeAtMs = 0;
      this.challengeLooping = false;
      this.clearChallengeLoopTimer();
      this.challengeWidgetBlocked = false;
      this.notifyToast('已切换内置直连');
      if (this.mode === 'verify') {
        this.restartVerificationLoad();
      } else {
        try {
          this.controller.loadUrl(this.resolvedInitialUrl());
        } catch (_err) {
          // ignore
        }
      }
    }
  }

  private async switchToSmartAutoAndReload(): Promise<void> {
    if (this.switchingToSystemNetwork) {
      return;
    }
    this.switchingToSystemNetwork = true;
    this.statusHint = '正在开启智能推荐直连…';
    try {
      await EchGatewayBridge.setRoutingMode('smart_auto');
    } catch (_err) {
      // ignore
    } finally {
      this.switchingToSystemNetwork = false;
    }
    if (!this.disposed) {
      this.sawChallenge = false;
      this.reloadedAfterChallenge = false;
      this.challengeWidgetBlocked = false;
      this.notifyToast('已开启智能推荐直连');
      if (this.mode === 'verify') {
        this.restartVerificationLoad();
      } else {
        try {
          this.controller.loadUrl(this.resolvedInitialUrl());
        } catch (_err) {
          // ignore
        }
      }
    }
  }

  private restartVerificationLoad(): void {
    if (this.verifySettling) {
      return;
    }
    const wasCircuitBroken: boolean = this.circuitBroken;
    this.reloadedAfterChallenge = wasCircuitBroken ? false : (this.sawChallenge || this.reloadedAfterChallenge);
    this.sawChallenge = false;
    this.escalatedToChallenge = false;
    this.challengeCount = 0;
    this.firstChallengeAtMs = 0;
    this.challengeLooping = false;
    this.clearChallengeLoopTimer();
    this.circuitBroken = false;
    this.circuitBreakerDetail = '';
    this.noChallengePrompted = false;
    this.slowLoadDetected = false;
    this.renderExited = false;
    this.verifyNetworkErrorMsg = '';
    this.challengeWidgetBlocked = false;
    this.pendingGatewayFailureUrl = '';
    this.pageFinished = false;
    this.fallbackToRootAttempted = false;
    this.statusHint = '';
    this.navEpoch = 0;
    this.finishedEpoch = -1;
    this.failedEpoch = -1;
    this.challengedEpoch = -1;
    this.forumDomObservedEpoch = -1;
    this.forumDomObservedAtMs = 0;
    this.unchallengedApiProbedEpoch = -1;
    this.unchallengedApiProbeInFlight = false;
    this.pendingErrorBeforeBegin = false;
    this.pendingChallengeBeforeBegin = false;
    ArkWebApiBridge.shared().clearChallengeRejectionTracker();
    this.startSlowTimer();
    this.startProbeLoop();
    try {
      this.controller.loadUrl(this.resolvedInitialUrl());
    } catch (_err) {
      // ignore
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

  private shouldFallbackSubpathHttpErrorToForumRoot(url: string, statusCode: number, challenged: boolean): boolean {
    if (this.fallbackToRootAttempted || challenged) {
      return false;
    }
    const eligibleCode: boolean = statusCode === 403 ||
      statusCode === 404 ||
      statusCode === 410 ||
      (statusCode >= 500 && statusCode <= 599);
    if (!eligibleCode) {
      return false;
    }
    const noHash: string = url.trim().split('#')[0] ?? '';
    const noQuery: string = noHash.split('?')[0] ?? '';
    const lower: string = noQuery.toLowerCase();
    if (!lower.startsWith('https://linux.do/')) {
      return false;
    }
    const rawPath: string = noQuery.slice('https://linux.do'.length).replace(/\/+$/, '');
    if (rawPath.length === 0 || rawPath.toLowerCase() === '/challenge') {
      return false;
    }
    return true;
  }

  private tripCircuitBreaker(hint: string, detail: string = ''): void {
    if (this.circuitBroken) {
      return;
    }
    this.circuitBroken = true;
    this.circuitBreakerDetail = detail;
    this.revealVerifyCardNow();
    this.stopProbeLoop();
    this.statusHint = hint;
    DiagnosticLogger.warn('NETWORK', 'SiteVerify', 'Verification circuit breaker tripped: ' + hint);
    try {
      this.controller.stop();
    } catch (_err) {
      // ignore
    }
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
    if (this.mode === 'verify') {
      this.restartVerificationLoad();
      return;
    }
    try {
      this.controller.loadUrl(this.activeBrowseUrl());
    } catch (_err) {
      // ignore
    }
  }

  private resolvedInitialUrl(): string {
    const trimmed: string = this.url.trim();
    if (this.mode === 'verify' && (trimmed.length === 0 || trimmed.startsWith('https://linux.do/challenge'))) {
      return 'https://linux.do/';
    }
    return trimmed.length > 0 ? trimmed : 'https://linux.do/';
  }

  private isCurrentNavigationClean2xx(): boolean {
    return this.pageFinished &&
      this.navEpoch > 0 &&
      this.finishedEpoch === this.navEpoch &&
      this.failedEpoch !== this.navEpoch &&
      this.challengedEpoch !== this.navEpoch;
  }

  private isForumDomSettledForVerify(): boolean {
    if (this.navEpoch <= 0 || this.failedEpoch === this.navEpoch || this.challengedEpoch === this.navEpoch) {
      return false;
    }
    if (this.pageFinished && this.finishedEpoch === this.navEpoch) {
      return true;
    }
    return this.forumDomObservedEpoch === this.navEpoch &&
      this.forumDomObservedAtMs > 0 &&
      (Date.now() - this.forumDomObservedAtMs) >= FORUM_DOM_SETTLE_WITHOUT_PAGE_FINISH_MS;
  }

  private showNoChallengePrompt(hint: string = '当前页面没有可完成的安全验证。请返回原页面，手动重试刚才的操作。'): void {
    this.noChallengePrompted = true;
    this.stopProbeLoop();
    this.stopSlowTimer();
    this.revealVerifyCardNow();
    this.statusHint = hint;
    try {
      this.controller.stop();
    } catch (_err) {
      // ignore
    }
  }

  private async escalateToChallengeRoute(hintText: string): Promise<void> {
    this.escalatedToChallenge = true;
    this.pageFinished = false;
    this.forumDomObservedEpoch = -1;
    this.forumDomObservedAtMs = 0;
    this.statusHint = hintText;
    try {
      await ArkWebApiBridge.shared().sanitizeStaleClearanceCookiesBeforeVerify(1200, true);
    } catch (_err) {
      // ignore cookie hygiene failure
    }
    if (this.disposed || this.completed || this.circuitBroken) {
      return;
    }
    try {
      this.controller.loadUrl('https://linux.do/challenge');
    } catch (_err) {
      // ignore
    }
  }

  private startSlowTimer(): void {
    this.stopSlowTimer();
    this.slowTimerId = setTimeout(() => {
      if (!this.completed && this.mode === 'verify') {
        this.slowLoadDetected = true;
        this.revealVerifyCardNow();
      }
    }, 12000);
  }

  private stopSlowTimer(): void {
    if (this.slowTimerId >= 0) {
      clearTimeout(this.slowTimerId);
      this.slowTimerId = -1;
    }
  }

  private showRecoveryFooter(): boolean {
    return this.slowLoadDetected || this.challengeCount >= 2 || this.noChallengePrompted || this.circuitBroken;
  }

  private animEnabled(): boolean {
    return this.enableAnimations && this.storedAnimationsEnabled;
  }

  private gentleFadeTransition(): TransitionEffect {
    if (!this.animEnabled()) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.OPACITY.animation({ duration: 170, curve: Curve.EaseOut });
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

  private verifyCardTransition(): TransitionEffect {
    if (!this.animEnabled()) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.95, y: 0.95 }))
        .animation({ duration: 195, curve: Curve.FastOutSlowIn }),
      TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.97, y: 0.97 }))
        .animation({ duration: 145, curve: Curve.EaseIn })
    ).combine(TransitionEffect.IDENTITY);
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
    const intervalMs: number = this.mode === 'login' ? 300 : 1000;
    this.probeTimerId = setInterval(() => {
      if (this.completed) {
        return;
      }
      this.runSessionProbe(false);
    }, intervalMs);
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
    } else if (this.mode === 'verify') {
      const script: string = '(function(){try{var fn=' + this.forumInspectScript +
        ';return JSON.stringify(fn(document,true,true,false));}catch(e){return "{}";}})()';
      this.controller.runJavaScript(script).then((raw: string) => {
        if (this.disposed || capturedEpoch !== this.navEpoch) {
          return;
        }
        this.handleVerifyProbeResult(raw);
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
      this.completed = true;
      this.loginSlowHintVisible = false;
      this.loginRetryConfirmVisible = false;
      this.stopProbeLoop();
      this.stopLoginSlowTimer();
      this.dismissLoginKeyboard();
      this.syncPreloadedReactionsFromPage();
      DiagnosticLogger.info('AUTH', 'WebModal', 'Detected completed LINUX DO login in ArkWeb');
      ArkWebApiBridge.shared().persistAuthCookiesToStore().then(() => {
        if (this.disposed) {
          return;
        }
        this.releaseAllBridgeGates();
        ArkWebApiBridge.shared().ensureOriginLoaded();
        this.onLoginSucceeded();
      });
    }
  }

  private async completeVerifySuccess(
    reason: string,
    challengeRoute404: boolean = false,
    freshClearanceObserved: boolean = false
  ): Promise<void> {
    if (this.completed || this.verifySettling || this.circuitBroken || this.noChallengePrompted) {
      return;
    }
    this.verifySettling = true;
    this.stopProbeLoop();
    this.stopSlowTimer();
    const observed: boolean = this.sawChallenge;
    const requireFresh: boolean = challengeRoute404 || this.reloadedAfterChallenge;
    let settledClearance: string = '';
    try {
      if (observed || this.reloadedAfterChallenge || freshClearanceObserved || challengeRoute404) {
        this.statusHint = '正在完成安全令牌落盘…';
        const settleStartMs: number = Date.now();
        const tracker: ClearanceSettleTracker = new ClearanceSettleTracker(
          this.preVerifyClearances,
          settleStartMs,
          POST_CHALLENGE_SETTLE_WINDOW_MS,
          requireFresh ? POST_CHALLENGE_SETTLE_404_BUDGET_MS : POST_CHALLENGE_SETTLE_MAX_BUDGET_MS
        );
        try {
          while (!this.disposed && !this.circuitBroken && !this.noChallengePrompted) {
            await ArkWebApiBridge.shared().flushCookiesAsync();
            const liveVals: string[] = ArkWebApiBridge.shared().readCurrentClearanceValues();
            const candidates: string[] = [];
            for (let i = 0; i < liveVals.length; i++) {
              if (!requireFresh || !ArkWebApiBridge.shared().isClearanceChallenged(liveVals[i])) {
                candidates.push(liveVals[i]);
              }
            }
            if (tracker.evaluateAll(candidates, Date.now())) {
              settledClearance = tracker.settledClearance;
              break;
            }
            await new Promise<void>((resolve: () => void) => {
              setTimeout(() => resolve(), POST_CHALLENGE_SETTLE_POLL_MS);
            });
          }
        } finally {
          tracker.close();
        }
        DiagnosticLogger.info(
          'NETWORK',
          'SiteVerify',
          'Post-challenge clearance observation ended (stable=' + (settledClearance.length > 0 ? 'true' : 'false') +
            ', settleMs=' + (Date.now() - settleStartMs).toString() + ')'
        );
        if (this.disposed || this.circuitBroken || this.noChallengePrompted) {
          return;
        }
      }
      await ArkWebApiBridge.shared().flushCookiesAsync();
      if (this.disposed || this.circuitBroken || this.noChallengePrompted) {
        return;
      }
      if (requireFresh) {
        const currentVals: string[] = ArkWebApiBridge.shared().readCurrentClearanceValues();
        const provenFresh: boolean = settledClearance.length > 0 &&
          currentVals.includes(settledClearance) &&
          !ArkWebApiBridge.shared().isClearanceChallenged(settledClearance);
        if (!provenFresh) {
          this.showNoChallengePrompt();
          return;
        }
      }
      this.completed = true;
      this.syncPreloadedReactionsFromPage();
      DiagnosticLogger.info(
        'NETWORK',
        'SiteVerify',
        'Verification passed window=' + this.verificationWindowId.toString() + ' reason=' + reason +
          ' challengeObserved=' + (observed ? 'true' : 'false')
      );
      await ArkWebApiBridge.shared().noteVerifyPassed(observed || settledClearance.length > 0);
      ArkWebApiBridge.shared().clearChallengeRejectionTracker();
      await ArkWebApiBridge.shared().persistAuthCookiesToStore();
      this.releaseAllBridgeGates();
      ArkWebApiBridge.shared().ensureOriginLoaded();
      if (!this.disposed) {
        this.onVerifyPassed();
      }
    } finally {
      if (!this.completed) {
        this.verifySettling = false;
      }
    }
  }

  private async probeUnchallengedOriginApiHealth(expectedEpoch: number): Promise<void> {
    if (
      this.unchallengedApiProbeInFlight ||
      this.disposed ||
      this.completed ||
      this.circuitBroken ||
      this.noChallengePrompted ||
      !this.controllerAttached
    ) {
      return;
    }
    this.unchallengedApiProbeInFlight = true;
    this.unchallengedApiProbedEpoch = expectedEpoch;
    const slotId: string = 'vp_' + Date.now().toString() + '_' + Math.floor(Math.random() * 10000).toString();
    try {
      const startScript: string =
        '(function(){try{' +
        'if(!window.location||window.location.origin!=="https://linux.do")return "bad_origin";' +
        'window.__lindoVerifyProbes=window.__lindoVerifyProbes||{};' +
        'var slot={done:false,status:0,challenged:false,csrf:""};' +
        'window.__lindoVerifyProbes[' + JSON.stringify(slotId) + ']=slot;' +
        'var ctrl=new AbortController();var timer=setTimeout(function(){try{ctrl.abort();}catch(_){}},3000);' +
        'fetch("https://linux.do/session/csrf.json",{method:"GET",credentials:"include",cache:"no-store",' +
        'headers:{"Accept":"application/json","X-Requested-With":"XMLHttpRequest"},signal:ctrl.signal})' +
        '.then(function(r){var cf=(r.headers.get("cf-mitigated")||"").toLowerCase();' +
        'var ct=(r.headers.get("content-type")||"").toLowerCase();' +
        'return r.text().then(function(txt){var csrf="";' +
        'if(txt&&txt.trim().indexOf("{")===0){try{csrf=String((JSON.parse(txt)||{}).csrf||"");}catch(_){}}' +
        'var bodyChl=/cf-turnstile|challenges\\.cloudflare\\.com|_cf_chl_opt|Just a moment/i.test(txt||"");' +
        'slot.status=r.status||0;' +
        'slot.challenged=cf.indexOf("challenge")>=0||((r.status===403||r.status===429||r.status===503)&&(bodyChl||ct.indexOf("text/html")>=0));' +
        'slot.csrf=(!slot.challenged&&r.status>=200&&r.status<300)?csrf:"";slot.done=true;});})' +
        '.catch(function(){slot.done=true;}).finally(function(){clearTimeout(timer);});' +
        'return "started";}catch(_){return "err";}})()';
      const launchRaw: string = await this.controller.runJavaScript(startScript);
      if (this.unwrapJsString(launchRaw) !== 'started') {
        if (!this.disposed && !this.completed && expectedEpoch === this.navEpoch) {
          this.showNoChallengePrompt();
        }
        return;
      }
      const deadlineMs: number = Date.now() + 3300;
      let probeStatus: number = 0;
      let probeChallenged: boolean = false;
      let probeCsrf: string = '';
      while (Date.now() < deadlineMs && !this.disposed && !this.completed && expectedEpoch === this.navEpoch) {
        await new Promise<void>((resolve: () => void) => {
          setTimeout(() => resolve(), 95);
        });
        const pollRaw: string = await this.controller.runJavaScript(
          '(function(){try{var p=window.__lindoVerifyProbes&&window.__lindoVerifyProbes[' + JSON.stringify(slotId) + '];' +
            'if(!p||!p.done)return "";delete window.__lindoVerifyProbes[' + JSON.stringify(slotId) + '];' +
            'return JSON.stringify(p);}catch(_){return "err";}})()'
        );
        const unwrapped: string = this.unwrapJsString(pollRaw);
        if (unwrapped.length === 0) {
          continue;
        }
        if (unwrapped !== 'err' && unwrapped.startsWith('{')) {
          try {
            const rec: Record<string, Object> = JSON.parse(unwrapped) as Record<string, Object>;
            probeStatus = typeof rec['status'] === 'number' ? (rec['status'] as number) : 0;
            probeChallenged = rec['challenged'] === true;
            probeCsrf = typeof rec['csrf'] === 'string' ? (rec['csrf'] as string).trim() : '';
          } catch (_parseErr) {
            // fall through
          }
        }
        break;
      }
      if (this.disposed || this.completed || this.circuitBroken || this.noChallengePrompted || expectedEpoch !== this.navEpoch) {
        return;
      }
      if (!probeChallenged && probeStatus >= 200 && probeStatus < 300 && probeCsrf.length > 0) {
        ArkWebApiBridge.shared().updateCachedCsrf(probeCsrf);
        DiagnosticLogger.info(
          'NETWORK',
          'SiteVerify',
          'Origin HTML unchallenged and /session/csrf.json healthy (status=' + probeStatus.toString() + '); completing verification recovery'
        );
        await this.completeVerifySuccess('unchallenged_origin_healthy_csrf', false, false);
      } else if (probeChallenged && !this.escalatedToChallenge) {
        ArkWebApiBridge.shared().noteChallengedClearance();
        DiagnosticLogger.info(
          'NETWORK',
          'SiteVerify',
          'Origin HTML unchallenged but /session/csrf.json challenged (status=' + probeStatus.toString() + '); escalating once to /challenge'
        );
        await this.escalateToChallengeRoute('正在请求站点安全校验页…');
      } else {
        this.showNoChallengePrompt();
      }
    } catch (_err) {
      if (!this.disposed && !this.completed && expectedEpoch === this.navEpoch) {
        this.showNoChallengePrompt();
      }
    } finally {
      this.unchallengedApiProbeInFlight = false;
    }
  }

  private handleVerifyProbeResult(raw: string): void {
    if (this.completed || this.verifySettling || this.circuitBroken || this.noChallengePrompted) {
      return;
    }
    const text: string = this.unwrapJsString(raw);
    if (text.includes('"challenge":true')) {
      this.sawChallenge = true;
      if (this.navEpoch > 0) {
        this.challengedEpoch = this.navEpoch;
      }
      this.noChallengePrompted = false;
      this.forumDomObservedEpoch = -1;
      this.forumDomObservedAtMs = 0;
      this.statusHint = '请按页面提示完成安全确认';
      if (text.includes('"widgetVisible":true')) {
        this.revealVerifyCardNow();
      }
      return;
    }
    if (text.includes('"forum":true')) {
      if (this.challengeWidgetBlocked) {
        this.challengeWidgetBlocked = false;
      }
      if (this.forumDomObservedEpoch !== this.navEpoch) {
        this.forumDomObservedEpoch = this.navEpoch;
        this.forumDomObservedAtMs = Date.now();
      }
      if (!this.isForumDomSettledForVerify()) {
        if (
          (this.sawChallenge || this.reloadedAfterChallenge) &&
          this.navEpoch >= 2 &&
          this.failedEpoch !== this.navEpoch &&
          this.challengedEpoch !== this.navEpoch &&
          this.isLinuxDoMainHostUrl(this.currentUrl) &&
          this.hasFreshHealthyVerifyClearance()
        ) {
          this.completeVerifySuccess('fast_track_post_challenge', false, true);
        }
        return;
      }
      const freshRotated: boolean = this.hasFreshHealthyVerifyClearance();
      if (this.sawChallenge || this.reloadedAfterChallenge || freshRotated) {
        this.completeVerifySuccess(
          (freshRotated && !this.sawChallenge) ? 'silent_clearance_rotated' : 'challenge_resolved',
          false,
          freshRotated
        );
      } else if (ArkWebApiBridge.shared().hasHealthyUnchallengedClearance()) {
        if (this.unchallengedApiProbedEpoch !== this.navEpoch) {
          this.probeUnchallengedOriginApiHealth(this.navEpoch);
        }
      } else if (!this.escalatedToChallenge) {
        this.escalateToChallengeRoute('正在请求站点安全校验页…');
      } else {
        this.showNoChallengePrompt();
      }
    } else {
      this.forumDomObservedEpoch = -1;
      this.forumDomObservedAtMs = 0;
      if (
        (this.sawChallenge || this.reloadedAfterChallenge) &&
        this.navEpoch >= 2 &&
        this.failedEpoch !== this.navEpoch &&
        this.challengedEpoch !== this.navEpoch &&
        this.isLinuxDoMainHostUrl(this.currentUrl) &&
        this.hasFreshHealthyVerifyClearance()
      ) {
        this.completeVerifySuccess('fast_track_post_challenge', false, true);
      }
    }
  }

  private async handleResetEnvironment(): Promise<void> {
    if (this.resettingEnv) {
      return;
    }
    this.resettingEnv = true;
    this.statusHint = '正在重置浏览器安全环境…';
    await ArkWebApiBridge.shared().resetBrowserEnvironmentPreserveLogin();
    if (this.disposed) {
      return;
    }
    this.onResetEnv();
    this.resettingEnv = false;
    this.preVerifyClearances = [];
    this.sawChallenge = false;
    this.reloadedAfterChallenge = false;
    this.escalatedToChallenge = false;
    this.fallbackToRootAttempted = false;
    this.noChallengePrompted = false;
    this.circuitBroken = false;
    this.circuitBreakerDetail = '';
    this.renderExited = false;
    this.verifyNetworkErrorMsg = '';
    this.pendingGatewayFailureUrl = '';
    this.challengeCount = 0;
    this.slowLoadDetected = false;
    this.pageFinished = false;
    this.navEpoch = 0;
    this.finishedEpoch = -1;
    this.failedEpoch = -1;
    this.challengedEpoch = -1;
    this.forumDomObservedEpoch = -1;
    this.forumDomObservedAtMs = 0;
    this.unchallengedApiProbedEpoch = -1;
    this.unchallengedApiProbeInFlight = false;
    this.pendingErrorBeforeBegin = false;
    this.pendingChallengeBeforeBegin = false;
    this.startSlowTimer();
    this.startProbeLoop();
    try {
      this.controller.loadUrl(this.resolvedInitialUrl());
    } catch (_err) {
      // ignore
    }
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
      .multiWindowAccess(this.mode !== 'verify')
      .cacheMode(CacheMode.Default)
      .fileAccess(false)
      .zoomAccess(this.mode !== 'verify')
      .darkMode(this.palette.isDark && this.mode !== 'verify' ? WebDarkMode.On : WebDarkMode.Off)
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
        if (!event.isUserTrigger || this.mode === 'verify') {
          return;
        }
        const targetUrl: string = event.targetUrl.trim();
        if (!this.isAllowedWebLoadUrl(targetUrl, true) || targetUrl.toLowerCase() === 'about:blank') {
          return;
        }
        if (this.mode === 'login' || this.isInModalNavigationHost(targetUrl)) {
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
        if (this.mode === 'verify') {
          this.revealVerifyCardNow();
        }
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
          if ((this.mode === 'verify' || this.mode === 'login') && !this.completed &&
            isChallengeFramePageLoopingConsoleMessage(msg)) {
            this.challengeWidgetBlocked = true;
            if (this.mode === 'verify') {
              this.revealVerifyCardNow();
            }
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
        if (this.pendingGatewayFailureUrl.length > 0 && beginUrl === this.pendingGatewayFailureUrl) {
          this.pendingGatewayFailureUrl = '';
        } else {
          this.verifyNetworkErrorMsg = '';
          this.pendingGatewayFailureUrl = '';
        }
        if (this.mode === 'login') {
          this.dismissLoginKeyboard();
        }
        this.navEpoch += 1;
        this.pageFinished = false;
        this.forumDomObservedEpoch = -1;
        this.forumDomObservedAtMs = 0;
        if (this.pendingErrorBeforeBegin) {
          this.failedEpoch = this.navEpoch;
          if (this.pendingChallengeBeforeBegin) {
            this.challengedEpoch = this.navEpoch;
          }
          this.pendingErrorBeforeBegin = false;
          this.pendingChallengeBeforeBegin = false;
        }
      })
      .onRefreshAccessedHistory((event) => {
        if (event !== undefined && event.url.length > 0) {
          this.currentUrl = event.url;
        }
        if (this.mode === 'browse') {
          try {
            this.canGoBack = this.controller.accessBackward();
          } catch (_err) {
            this.canGoBack = false;
          }
        } else if (this.mode === 'login' && this.currentUrl.startsWith('https://linux.do') && !this.completed) {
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
        let cfMitigated: string = '';
        let contentType: string = '';
        const headers: Array<Header> = event.response.getResponseHeader();
        for (let i = 0; i < headers.length; i++) {
          const hk: string = headers[i].headerKey.toLowerCase();
          if (hk === 'cf-mitigated') {
            cfMitigated = headers[i].headerValue.toLowerCase();
          } else if (hk === 'content-type') {
            contentType = headers[i].headerValue.toLowerCase();
          }
        }
        const isChallengeResp: boolean = (code === 403 || code === 429 || (code >= 500 && code <= 599)) &&
          cfMitigated.includes('challenge');
        if (code >= 400) {
          if (this.navEpoch === 0 || this.finishedEpoch === this.navEpoch) {
            this.pendingErrorBeforeBegin = true;
            if (isChallengeResp) {
              this.pendingChallengeBeforeBegin = true;
            }
          } else {
            this.failedEpoch = this.navEpoch;
            if (isChallengeResp) {
              this.challengedEpoch = this.navEpoch;
            }
          }
        }
        DiagnosticLogger.info('NETWORK', 'WebModal', 'MainFrame HTTP ' + code.toString() + ' cf=' + cfMitigated + ' epoch=' + this.navEpoch.toString() + ' url=' + reqUrl);
        if (this.mode === 'verify') {
          HarmonyLindoWebViewHost.shared().noteMainFrameNavigation(reqUrl, code, isChallengeResp);
        }
        if (isChallengeResp) {
          ArkWebApiBridge.shared().noteChallengedClearance();
          this.sawChallenge = true;
          this.noChallengePrompted = false;
          this.challengeCount += 1;
          this.noteChallengeResponseObserved();
          if (this.mode === 'verify' && this.challengeCount >= 2) {
            HarmonyLindoWebViewHost.shared().noteModalChallengeDetected(true);
          }
          if (this.challengeCount >= 2) {
            this.revealVerifyCardNow();
          }
          this.statusHint = '请按页面提示完成安全确认';
          if (this.mode === 'verify' && !this.completed && !this.circuitBroken && !this.resettingEnv) {
            const clearanceTag: string = ArkWebApiBridge.shared().getCurrentClearanceTag();
            const action: 'none' | 'circuit_break' =
              ArkWebApiBridge.shared().recordChallengeRejection(clearanceTag);
            if (action === 'circuit_break') {
              const echActive: boolean = EchGatewayBridge.isEchDirectActive();
              const vpnOrProxy: boolean = EchGatewayBridge.hasVpnDetected() ||
                EchGatewayBridge.hasSystemHttpProxyDetected() ||
                EchGatewayBridge.isFakeIpDetected();
              this.tripCircuitBreaker(
                '安全确认连续被拒绝，已暂停自动重试',
                ArkWebApiBridge.describeCircuitBreakerRecovery(echActive, vpnOrProxy)
              );
            }
          }
          return;
        }
        const isGetReq: boolean = event.request.getRequestMethod().toUpperCase() === 'GET';
        const isGatewayPlainError: boolean = isGetReq && code >= 502 && code <= 504 &&
          (contentType.includes('text/plain') || EchGatewayBridge.isEchDirectActive());
        if (this.mode === 'verify' && !this.completed && !this.circuitBroken && !this.resettingEnv && isGatewayPlainError) {
          this.pendingGatewayFailureUrl = reqUrl;
          this.verifyNetworkErrorMsg = '网络连接失败，请检查网络或代理设置';
          this.statusHint = '网络连接失败，请检查网络或代理设置';
          this.slowLoadDetected = true;
          this.revealVerifyCardNow();
          DiagnosticLogger.warn('NETWORK', 'SiteVerify', 'MainFrame gateway HTTP ' + code.toString() + ' shown as native offline overlay');
          return;
        }
        if (
          this.mode === 'verify' &&
          !this.completed &&
          !this.circuitBroken &&
          !this.resettingEnv &&
          this.shouldFallbackSubpathHttpErrorToForumRoot(reqUrl, code, isChallengeResp)
        ) {
          this.fallbackToRootAttempted = true;
          this.pageFinished = false;
          this.statusHint = '当前子页不可用，正在返回首页继续验证…';
          DiagnosticLogger.info(
            'NETWORK',
            'SiteVerify',
            'Subpath non-challenge HTTP ' + code.toString() + ' fallback to forum root from ' +
              DiagnosticLogger.normalizePathForTelemetry(reqUrl)
          );
          try {
            this.controller.loadUrl('https://linux.do/');
          } catch (_err) {
            // ignore
          }
          return;
        }
        const challengePrefix: string = 'https://linux.do/challenge';
        const challengeNextChar: string = reqUrl.length > challengePrefix.length
          ? reqUrl.charAt(challengePrefix.length)
          : '';
        const isChallengeRoute: boolean = reqUrl.startsWith(challengePrefix) &&
          (challengeNextChar === '' || challengeNextChar === '/' || challengeNextChar === '?' || challengeNextChar === '#');
        if (this.mode === 'verify' && code === 404 && isChallengeRoute) {
          if (this.sawChallenge || this.reloadedAfterChallenge) {
            this.completeVerifySuccess('challenge_route_404', true);
          } else {
            this.showNoChallengePrompt();
          }
        }
      })
      .onErrorReceive((event) => {
        if (event === undefined) {
          return;
        }
        if (!event.request.isMainFrame()) {
          if ((this.mode === 'verify' || this.mode === 'login') && !this.completed) {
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
              if (this.mode === 'verify') {
                this.revealVerifyCardNow();
              }
            }
            if (relevant) {
              this.subresNetErrCount += 1;
              if (this.subresNetErrCount <= 12) {
                const normPath: string = DiagnosticLogger.normalizePathForTelemetry(reqUrl);
                const sinceOpenMs: number = this.openedAtMs > 0 ? Math.max(0, Date.now() - this.openedAtMs) : 0;
                DiagnosticLogger.warn(
                  this.mode === 'verify' ? 'NETWORK' : 'AUTH',
                  this.mode === 'verify' ? 'SiteVerify' : 'WebLogin',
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
        this.failedEpoch = this.navEpoch > 0 ? this.navEpoch : this.failedEpoch;
        this.slowLoadDetected = true;
        if (this.mode === 'verify') {
          this.pendingGatewayFailureUrl = event.request.getRequestUrl();
          this.verifyNetworkErrorMsg = this.canOfferSmartEchSwitch()
            ? describeDirectFailedWithEchDisabled()
            : '网络连接失败，请检查网络或代理设置';
          this.statusHint = '网络连接失败，请检查网络或代理设置';
          this.revealVerifyCardNow();
        }
        DiagnosticLogger.warn('NETWORK', 'WebModal', 'MainFrame net error: ' + event.error.getErrorInfo() + ' code=' + event.error.getErrorCode().toString() + ' url=' + event.request.getRequestUrl());
      })
      .onPageEnd(() => {
        this.pageFinished = true;
        this.finishedEpoch = this.navEpoch;
        if (this.mode === 'login') {
          this.loginSlowHintVisible = false;
          this.stopLoginSlowTimer();
          if (this.loginCompactScale) {
            try {
              this.controller.runJavaScript(
                '(function(){try{if(document&&document.documentElement){document.documentElement.style.zoom="0.86";}}catch(_){}})()'
              ).catch(() => {});
            } catch (_err) {
              // ignore
            }
          }
        }
        if (this.mode === 'browse') {
          try {
            this.canGoBack = this.controller.accessBackward();
          } catch (_err) {
            this.canGoBack = false;
          }
        }
        if (this.mode === 'login' && !this.circuitBroken) {
          if (this.loginFrameLayoutScript.length > 0) {
            try {
              this.controller.runJavaScript(this.loginFrameLayoutScript).catch((_err: BusinessError) => {});
            } catch (_err) {
              // The page may have closed while loading.
            }
          }
          this.runSessionProbe(true);
        } else if (this.mode === 'verify' && !this.circuitBroken) {
          this.runSessionProbe(false);
        }
      })
      .onSslErrorEvent((event) => {
        const targetUrl: string = event.url.length > 0 ? event.url : 'https://linux.do/';
        const chain: Array<Uint8Array> | undefined = deviceInfo.sdkApiVersion >= 20 ? event.certChainData : undefined;
        if (EchGatewayBridge.verifyGatewaySslCert(targetUrl, chain)) {
          event.handler.handleConfirm();
        } else {
          DiagnosticLogger.warn(
            this.mode === 'verify' ? 'NETWORK' : 'AUTH',
            this.mode === 'verify' ? 'SiteVerify' : 'WebModal',
            'Rejected non-ECH SSL error (host=' + EchGatewayBridge.extractHostFromUrl(targetUrl) +
              ', proxyOverride=' + EchGatewayBridge.proxyOverrideDiagnosticTag() + ')'
          );
          event.handler.handleCancel();
        }
      })
  }

  private verifyCardCornerRadius(): number {
    const inset: number = Math.max(0, Math.min(16, (this.windowWidthVp - 344) / 2));
    if (inset >= 8) {
      return 16;
    }
    if (inset > 0) {
      return 12;
    }
    return 0;
  }

  private verifyCardSurfaceHex(): string {
    return this.palette.elevatedCardSurface;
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

  build() {
    Stack({ alignContent: Alignment.Center }) {
    if (this.mode === 'verify') {
      // 1:1 复刻 Android VerificationPageSurface 居中 460×460vp 圆角 16vp 模态验证卡片
      Stack({ alignContent: Alignment.Center }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(this.presentVerifyCard ? (this.palette.isDark ? '#99000000' : '#6B000000') : Color.Transparent)
          .hitTestBehavior(this.presentVerifyCard ? HitTestMode.Default : HitTestMode.None)
          .onClick(() => {
            if (this.presentVerifyCard) {
              this.requestVerifyDismiss();
            }
          })

        Column({ space: 0 }) {
          // Header 48vp
          Row({ space: 8 }) {
            LinDoIcon({ name: 'ShieldCheck', sizeVp: 16, color: this.palette.brandGold })
            Column({ space: 1 }) {
              Row({ space: 5 }) {
                Text('安全确认')
                  .fontSize(14)
                  .fontWeight(600)
                  .fontColor(this.palette.inkPrimary)
                  .maxLines(1)
                Text('· linux.do')
                  .fontSize(12)
                  .fontColor(this.palette.inkTertiary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(VerticalAlign.Center)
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

            Stack({ alignContent: Alignment.Center }) {
              LinDoIcon({ name: 'Refresh', sizeVp: 17, color: this.palette.inkSecondary })
            }
            .width(40)
            .height(40)
            .borderRadius(20)
            .onClick(() => {
              this.restartVerificationLoad();
            })

            Stack({ alignContent: Alignment.Center }) {
              LinDoIcon({ name: 'Close', sizeVp: 17.5, color: this.palette.inkSecondary })
            }
            .width(40)
            .height(40)
            .borderRadius(20)
            .onClick(() => {
              this.requestVerifyDismiss();
            })
          }
          .width('100%')
          .height(48)
          .padding({ left: 16, right: 6 })
          .backgroundColor(this.verifyCardSurfaceHex())
          .alignItems(VerticalAlign.Center)

          // 常驻 2vp 进度槽，防止 WebView 加载时内容高度跳变（空闲时透明，避免粗横线）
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

          if (this.loopHintVisible) {
            ChallengeLoopGuidanceNotice({
              palette: this.palette,
              compact: true,
              onOpenGuideUrl: (guideUrl: string) => {
                this.onOpenExternalGuide(guideUrl);
              }
            })
          }

          if (this.activeWidgetBlockedHint().length > 0) {
            Row({ space: 8 }) {
              Text(this.activeWidgetBlockedHint())
                .fontSize(11.5)
                .fontColor(this.palette.inkSecondary)
                .lineHeight(16)
                .layoutWeight(1)
              Text(this.canOfferForceDirectSwitch()
                ? (this.switchingToSystemNetwork ? '切换中…' : '切换内置直连')
                : this.canOfferSmartEchSwitch()
                  ? (this.switchingToSystemNetwork ? '切换中…' : '开启智能推荐')
                  : '重新加载')
                .fontSize(11.5)
                .fontWeight(600)
                .fontColor(this.palette.onAccent)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(12)
                .backgroundColor(this.palette.brandGold)
                .onClick(() => {
                  if (this.canOfferForceDirectSwitch()) {
                    this.switchToForceDirectAndReload();
                  } else if (this.canOfferSmartEchSwitch()) {
                    this.switchToSmartAutoAndReload();
                  } else {
                    this.restartVerificationLoad();
                  }
                })
            }
            .width('100%')
            .padding({ left: 12, right: 10, top: 8, bottom: 8 })
            .backgroundColor(withHexAlpha(this.palette.brandGold, this.palette.isDark ? '1E' : '14'))
            .border({ width: { bottom: 0.5 }, color: this.palette.hairline })
            .alignItems(VerticalAlign.Center)
          }

          if (this.verifyCookieReady) {
            Stack({ alignContent: Alignment.Center }) {
              this.buildWebContent()

              if (this.circuitBroken) {
                Column({ space: 10 }) {
                  LinDoIcon({ name: 'AlertTriangle', sizeVp: 26, color: this.palette.brandGold })
                  Text('安全验证连续被拒绝，已暂停自动重试')
                    .fontSize(14)
                    .fontWeight(600)
                    .fontColor(this.palette.inkPrimary)
                    .textAlign(TextAlign.Center)
                  Text(
                    this.circuitBreakerDetail.length > 0
                      ? this.circuitBreakerDetail
                      : '站点连续拒收验证结果，请切换网络环境后点击重新加载，或稍后再试。'
                  )
                    .fontSize(12)
                    .fontColor(this.palette.inkSecondary)
                    .lineHeight(18)
                    .textAlign(TextAlign.Center)
                    .padding({ left: 18, right: 18 })
                  Row({ space: 10 }) {
                    Text('查看排查指南')
                      .fontSize(12.5)
                      .fontWeight(600)
                      .fontColor(this.palette.accent)
                      .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                      .borderRadius(14)
                      .backgroundColor(withHexAlpha(this.palette.accent, '16'))
                      .onClick(() => {
                        this.onOpenExternalGuide(VERIFY_LOOP_GUIDE_URL);
                      })
                    if (this.canOfferForceDirectSwitch() && (this.challengeLooping || this.challengeWidgetBlocked || this.hasSystemTunnel())) {
                  Text(this.switchingToSystemNetwork ? '切换中…' : '切换内置直连')
                    .fontSize(12)
                    .fontWeight(600)
                    .fontColor(this.palette.onAccent)
                    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                    .borderRadius(12)
                    .backgroundColor(this.palette.brandGold)
                    .onClick(() => {
                      this.switchToForceDirectAndReload();
                    })
                } else if (this.canOfferSystemSwitch()) {
                      Text(this.switchingToSystemNetwork ? '切换中…' : '切换为跟随系统网络并重试')
                        .fontSize(12.5)
                        .fontWeight(600)
                        .fontColor(this.palette.onAccent)
                        .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                        .borderRadius(14)
                        .backgroundColor(this.palette.brandGold)
                        .onClick(() => {
                          this.switchVerifyToSystemNetwork();
                        })
                    } else {
                      Text('重新加载')
                        .fontSize(12.5)
                        .fontWeight(600)
                        .fontColor(this.palette.onAccent)
                        .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                        .borderRadius(14)
                        .backgroundColor(this.palette.brandGold)
                        .onClick(() => {
                          this.restartVerificationLoad();
                        })
                    }
                  }
                  .padding({ top: 4 })
                }
                .width('100%')
                .height('100%')
                .padding(16)
                .justifyContent(FlexAlign.Center)
                .alignItems(HorizontalAlign.Center)
                .backgroundColor(this.verifyCardSurfaceHex())
                .transition(this.gentleFadeTransition())
              } else if (this.renderExited) {
                Column({ space: 10 }) {
                  LinDoIcon({ name: 'AlertTriangle', sizeVp: 26, color: this.palette.brandGold })
                  Text('页面渲染进程已中断')
                    .fontSize(14)
                    .fontWeight(600)
                    .fontColor(this.palette.inkPrimary)
                    .textAlign(TextAlign.Center)
                  Text('点击下方重新加载即可恢复当前验证页面。')
                    .fontSize(12)
                    .fontColor(this.palette.inkSecondary)
                    .textAlign(TextAlign.Center)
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
                .padding(16)
                .justifyContent(FlexAlign.Center)
                .alignItems(HorizontalAlign.Center)
                .backgroundColor(this.verifyCardSurfaceHex())
                .transition(this.gentleFadeTransition())
              } else if (this.verifyNetworkErrorMsg.length > 0) {
                Column({ space: 10 }) {
                  LinDoIcon({ name: 'AlertTriangle', sizeVp: 26, color: this.palette.brandGold })
                  Text(this.verifyNetworkErrorMsg)
                    .fontSize(14)
                    .fontWeight(600)
                    .fontColor(this.palette.inkPrimary)
                    .textAlign(TextAlign.Center)
                    .lineHeight(20)
                  if (!this.canOfferSmartEchSwitch()) {
                    Text('如正在使用代理或 VPN，请确认节点可用后重试。')
                      .fontSize(12)
                      .fontColor(this.palette.inkSecondary)
                      .lineHeight(18)
                      .textAlign(TextAlign.Center)
                      .padding({ left: 18, right: 18 })
                  }
                  Row({ space: 10 }) {
                    if (this.canOfferForceDirectSwitch()) {
                      Text('重试')
                        .fontSize(12.5)
                        .fontWeight(600)
                        .fontColor(this.palette.inkSecondary)
                        .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                        .borderRadius(14)
                        .backgroundColor(this.palette.subtleSurface)
                        .onClick(() => {
                          this.restartVerificationLoad();
                        })
                      Text(this.switchingToSystemNetwork ? '切换中…' : '切换内置直连')
                        .fontSize(12.5)
                        .fontWeight(600)
                        .fontColor(this.palette.onAccent)
                        .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                        .borderRadius(14)
                        .backgroundColor(this.palette.brandGold)
                        .onClick(() => {
                          this.switchToForceDirectAndReload();
                        })
                    } else if (this.canOfferSystemSwitch()) {
                      Text('重试')
                        .fontSize(12.5)
                        .fontWeight(600)
                        .fontColor(this.palette.inkSecondary)
                        .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                        .borderRadius(14)
                        .backgroundColor(this.palette.subtleSurface)
                        .onClick(() => {
                          this.restartVerificationLoad();
                        })
                      Text(this.switchingToSystemNetwork ? '切换中…' : '切换系统网络')
                        .fontSize(12.5)
                        .fontWeight(600)
                        .fontColor(this.palette.accent)
                        .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                        .borderRadius(14)
                        .backgroundColor(withHexAlpha(this.palette.accent, '16'))
                        .onClick(() => {
                          this.switchVerifyToSystemNetwork();
                        })
                    } else if (this.canOfferSmartEchSwitch()) {
                      Text('重试')
                        .fontSize(12.5)
                        .fontWeight(600)
                        .fontColor(this.palette.inkSecondary)
                        .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                        .borderRadius(14)
                        .backgroundColor(this.palette.subtleSurface)
                        .onClick(() => {
                          this.restartVerificationLoad();
                        })
                      Text(this.switchingToSystemNetwork ? '开启中…' : '开启智能推荐并重试')
                        .fontSize(12.5)
                        .fontWeight(600)
                        .fontColor(this.palette.onAccent)
                        .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                        .borderRadius(14)
                        .backgroundColor(this.palette.brandGold)
                        .onClick(() => {
                          this.switchToSmartAutoAndReload();
                        })
                    } else {
                      Text('重试')
                        .fontSize(12.5)
                        .fontWeight(600)
                        .fontColor(this.palette.onAccent)
                        .padding({ left: 16, right: 16, top: 7, bottom: 7 })
                        .borderRadius(14)
                        .backgroundColor(this.palette.brandGold)
                        .onClick(() => {
                          this.restartVerificationLoad();
                        })
                    }
                  }
                  .padding({ top: 4 })
                }
                .width('100%')
                .height('100%')
                .padding(16)
                .justifyContent(FlexAlign.Center)
                .alignItems(HorizontalAlign.Center)
                .backgroundColor(this.verifyCardSurfaceHex())
                .transition(this.gentleFadeTransition())
              }
            }
            .width('100%')
            .layoutWeight(1)
          } else {
            Column({ space: 10 }) {
              LoadingProgress().width(28).height(28).color(this.palette.brandGold)
              Row({ space: 4 }) {
                Text('正在准备安全验证环境')
                  .fontSize(12.5)
                  .fontColor(this.palette.inkSecondary)
                LinDoWaveDots({
                  colorHex: this.palette.inkSecondary,
                  dotSizeVp: 3.5,
                  enableAnimations: this.animEnabled()
                })
              }
              .alignItems(VerticalAlign.Center)
            }
            .width('100%')
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
          }

          if (this.showRecoveryFooter()) {
            Column({ space: 6 }) {
              if (
                EchGatewayBridge.hasVpnDetected() ||
                EchGatewayBridge.hasSystemHttpProxyDetected() ||
                EchGatewayBridge.isFakeIpDetected()
              ) {
                Text('验证无响应？请确认 linux.do 与 challenges.cloudflare.com 走同一节点')
                  .fontSize(11)
                  .fontColor(this.palette.inkTertiary)
                  .width('100%')
                  .lineHeight(15)
              }
              Row({ space: 8 }) {
                if (this.noChallengePrompted) {
                  Text('返回原页面')
                    .fontSize(12)
                    .fontWeight(600)
                    .fontColor(this.palette.onAccent)
                    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                    .borderRadius(12)
                    .backgroundColor(this.palette.brandGold)
                    .onClick(() => {
                      this.stopProbeLoop();
                      this.stopSlowTimer();
                      this.releaseAllBridgeGates();
                      this.onOriginReachedWithoutChallenge();
                    })
                } else {
                  Text(this.canOfferSystemSwitch() ? '加载较慢？可切换系统网络或重试' : '加载较慢？可重试验证')
                    .fontSize(12)
                    .fontColor(this.palette.inkSecondary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }

                Blank()

                if (this.canOfferForceDirectSwitch() && (this.challengeLooping || this.challengeWidgetBlocked || this.hasSystemTunnel())) {
                  Text(this.switchingToSystemNetwork ? '切换中…' : '切换内置直连')
                    .fontSize(12)
                    .fontWeight(600)
                    .fontColor(this.palette.onAccent)
                    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                    .borderRadius(12)
                    .backgroundColor(this.palette.brandGold)
                    .onClick(() => {
                      this.switchToForceDirectAndReload();
                    })
                } else if (this.canOfferSystemSwitch()) {
                  Text(this.switchingToSystemNetwork ? '切换中…' : '切换系统网络')
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.accent)
                    .padding({ left: 8, right: 8, top: 6, bottom: 6 })
                    .onClick(() => {
                      this.switchVerifyToSystemNetwork();
                    })
                }

                Text('重新加载')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.brandGold)
                  .padding({ left: 8, right: 8, top: 6, bottom: 6 })
                  .onClick(() => {
                    this.restartVerificationLoad();
                  })

                Text(this.resettingEnv ? '重置中…' : '重置环境')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.inkSecondary)
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .borderRadius(12)
                  .backgroundColor(this.palette.subtleSurface)
                  .onClick(() => {
                    this.handleResetEnvironment();
                  })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }
            .width('100%')
            .padding({ left: 14, right: 10, top: 8, bottom: 8 })
            .backgroundColor(this.palette.isDark ? withHexAlpha(this.palette.tonalPill, '8C') : this.palette.subtleSurface)
            .border({ width: { top: 0.5 }, color: this.palette.hairline })
            .transition(this.gentleFadeTransition())
          }
        }
        .width(Math.min(460, Math.max(260, this.windowWidthVp - 32)))
        .height(this.loopHintVisible ? 520 : 460)
        .constraintSize({ maxWidth: 460, maxHeight: '86%' })
        .borderRadius(this.verifyCardCornerRadius())
        .clip(true)
        .backgroundColor(this.verifyCardSurfaceHex())
        .border({ width: 0.5, color: this.palette.isDark ? '#14FFFFFF' : this.palette.hairline })
        .shadow({ radius: this.palette.isDark ? 24 : 16, color: '#40000000', offsetX: 0, offsetY: 10 })
        .opacity(this.presentVerifyCard ? 1.0 : 0.01)
        .hitTestBehavior(this.presentVerifyCard ? HitTestMode.Default : HitTestMode.None)
        .transition(this.verifyCardTransition())
        .onClick(() => {
          // absorb taps on card chrome so scrim does not dismiss
        })

        if (!this.presentVerifyCard) {
          Row({ space: 10 }) {
            LoadingProgress().width(16).height(16).color(this.palette.brandGold)
            Text('正在连接站点…')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.inkPrimary)
              .layoutWeight(1)
            Text('展开')
              .fontSize(12.5)
              .fontWeight(600)
              .fontColor(this.palette.brandGold)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .onClick(() => {
                this.revealVerifyCardNow();
              })
            Text('关闭')
              .fontSize(12.5)
              .fontColor(this.palette.inkSecondary)
              .padding({ left: 6, right: 6, top: 4, bottom: 4 })
              .onClick(() => {
                this.requestVerifyDismiss();
              })
          }
          .width(Math.min(360, Math.max(240, this.windowWidthVp - 32)))
          .padding({ left: 14, right: 10, top: 10, bottom: 10 })
          .borderRadius(16)
          .backgroundColor(this.verifyCardSurfaceHex())
          .border({ width: 0.5, color: this.palette.hairline })
          .shadow({ radius: 16, color: '#33000000', offsetX: 0, offsetY: 6 })
          .position({ x: '50%', y: '100%' })
          .markAnchor({ x: '50%', y: 76 + this.bottomAvoidVp })
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(this.presentVerifyCard ? HitTestMode.Default : HitTestMode.Transparent)
    } else if (this.mode === 'browse' && this.compactSheet) {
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
                try {
                  this.controller.backward();
                } catch (_err) {
                  // ignore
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
              this.renderExited = false;
              try {
                this.controller.refresh();
              } catch (_err) {
                // ignore
              }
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

          Stack({ alignContent: Alignment.Center }) {
            this.buildWebContent()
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
                try {
                  this.controller.backward();
                } catch (_err) {
                  // ignore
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

            Stack({ alignContent: Alignment.Center }) {
              LinDoIcon({ name: 'Refresh', sizeVp: 17, color: this.palette.inkSecondary })
            }
            .width(44)
            .height(44)
            .onClick(() => {
              this.renderExited = false;
              try {
                this.controller.refresh();
              } catch (_err) {
                // ignore
              }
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

          if (this.activeWidgetBlockedHint().length > 0) {
            Row({ space: 8 }) {
              Text(this.activeWidgetBlockedHint())
                .fontSize(11.5)
                .fontColor(this.palette.inkSecondary)
                .lineHeight(16)
                .layoutWeight(1)
              Text(this.canOfferForceDirectSwitch()
                ? (this.switchingToSystemNetwork ? '切换中…' : '切换内置直连')
                : (this.canOfferSmartEchSwitch()
                  ? (this.switchingToSystemNetwork ? '切换中…' : '开启内置直连')
                  : '重新加载'))
                .fontSize(11.5)
                .fontWeight(600)
                .fontColor(this.palette.onAccent)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(12)
                .backgroundColor(this.palette.brandGold)
                .onClick(() => {
                  if (this.canOfferForceDirectSwitch()) {
                    this.switchToForceDirectAndReload();
                  } else if (this.canOfferSmartEchSwitch()) {
                    this.switchToSmartAutoAndReload();
                  } else {
                    try {
                      this.challengeWidgetBlocked = false;
                      this.challengeLooping = false;
                      this.controller.refresh();
                    } catch (_err) {
                      // ignore
                    }
                  }
                })
            }
            .width('100%')
            .padding({ left: 14, right: 12, top: 8, bottom: 8 })
            .backgroundColor(withHexAlpha(this.palette.brandGold, this.palette.isDark ? '1E' : '14'))
            .border({ width: { bottom: 0.5 }, color: this.palette.hairline })
            .alignItems(VerticalAlign.Center)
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
    }
    .width('100%')
    .height('100%')
  }
}
