import { MarkdownUploadController } from '../compose/ComposerUploadGuard';
import { util } from '@kit.ArkTS';
import { webview } from '@kit.ArkWeb';
import { connection, http } from '@kit.NetworkKit';
import { DiagnosticLogger } from '../diagnostics/DiagnosticLogger';
import { asRecord, readBool, readNum, readStr } from '../model/LinuxDoModels';
import { SessionStore } from '../storage/SessionStore';
import { EchGatewayBridge } from './EchGatewayBridge';
import { LindoDiscourseClient, DiscourseCallResult } from './LindoDiscourseClient';
import { HarmonyLindoWebViewHost } from './HarmonyLindoWebViewHost';
import { HarmonyRustSync, LindoCoreSyncDispatcher } from './LindoCoreSyncDispatcher';
import {
  BackgroundChallengeDecision,
  BackgroundChallengeTracker,
  ForegroundChallenge429Result,
  NetworkPolicyEngine,
  challengeReadKey,
  isPassiveBackgroundPollUrl
} from './NetworkPolicyEngine';
import { sha256Hex } from './NetworkHistory';
import {
  BridgeHttpResponse,
  WebBridgeContract
} from './WebBridgeContract';

interface DispatchOptions {
  singleAttempt?: boolean;
  allowDispatch?: () => boolean;
  sessionCheck?: string;
}

export class BinaryFetchResult {
  ok: boolean;
  base64: string;
  status: number;
  transientFailure: boolean;
  cfChallenge: boolean;
  retryAfterMs: number;
  tooLarge: boolean;
  errorCode: string;

  constructor(
    ok: boolean,
    base64: string = '',
    status: number = 0,
    transientFailure: boolean = false,
    cfChallenge: boolean = false,
    retryAfterMs: number = 0,
    tooLarge: boolean = false,
    errorCode: string = ''
  ) {
    this.ok = ok;
    this.base64 = base64;
    this.status = status;
    this.transientFailure = transientFailure;
    this.cfChallenge = cfChallenge;
    this.retryAfterMs = retryAfterMs;
    this.tooLarge = tooLarge;
    this.errorCode = errorCode;
  }
}

export class SvgWebRasterOutcome {
  ok: boolean;
  base64: string;
  transientFailure: boolean;
  reason: string;

  constructor(
    ok: boolean,
    base64: string = '',
    transientFailure: boolean = false,
    reason: string = ''
  ) {
    this.ok = ok;
    this.base64 = base64;
    this.transientFailure = transientFailure;
    this.reason = reason;
  }
}

export type ChallengeLoopNetworkEnv = 'side_router_fake_ip' | 'local_vpn' | 'system_proxy' | 'direct';

export const VERIFY_LOOP_GUIDE_URL: string = 'https://lucaslus.github.io/LinDo/docs/verification/#proxy-verify-loop';

interface PendingHttpCall {
  resolve: (resp: BridgeHttpResponse) => void;
  timerId: number;
  isBackground: boolean;
  isRead: boolean;
  url: string;
  createdAtMs: number;
}

interface PendingBinaryCall {
  resolve: (b64: string) => void;
  timerId: number;
}

class AsyncSemaphore {
  private readonly maxPermits: number;
  private active: number = 0;
  private waiters: Array<() => void> = [];

  constructor(maxPermits: number) {
    this.maxPermits = Math.max(1, maxPermits);
  }

  acquire(): Promise<void> {
    if (this.active < this.maxPermits) {
      this.active += 1;
      return Promise.resolve();
    }
    return new Promise<void>((resolve: () => void) => {
      this.waiters.push(resolve);
    });
  }

  release(): void {
    const next: (() => void) | undefined = this.waiters.shift();
    if (next !== undefined) {
      next();
    } else {
      this.active = Math.max(0, this.active - 1);
    }
  }
}

/**
 * 注入至 ArkWeb `window.LinDoJsBridge` 的原生回调代理对象。
 * ArkTS 严格要求暴露给 `javaScriptProxy` 的方法名在 `methodList` 中显式声明。
 */
export class LinDoJsBridgeProxy {
  private owner: ArkWebApiBridge;

  constructor(owner: ArkWebApiBridge) {
    this.owner = owner;
  }

  onHttpResultDiag(
    reqId: string,
    status: number,
    body: string,
    cfMitigated: string,
    retryAfter: string,
    loggedOutHeader: string,
    cfRay: string,
    serverHdr: string,
    csrfSrc: string,
    responseSource: string,
    targetDispatched: boolean,
    rateLimitReset: string = ''
  ): void {
    const cleanReset: string = (rateLimitReset ?? '').trim();
    const waitHeader: string = NetworkPolicyEngine.effectiveRetryAfter(status, retryAfter ?? '', cleanReset);
    const resp: BridgeHttpResponse = new BridgeHttpResponse(
      status,
      body,
      cfMitigated,
      waitHeader,
      loggedOutHeader,
      cfRay,
      serverHdr,
      csrfSrc,
      responseSource,
      targetDispatched,
      cleanReset
    );
    this.owner.completeHttpRequest(reqId, resp);
  }

  onCsrfTokenUpdated(token: string): void {
    this.owner.updateCachedCsrf(token);
  }

  onBinaryResult(reqId: string, ok: boolean, dataOrErr: string): void {
    this.owner.completeBinaryRequest(reqId, ok, dataOrErr);
  }

  onCoreEvalResolve(reqIdStr: string, resultJson: string): void {
    HarmonyLindoWebViewHost.shared().resolveCoreEval(reqIdStr, resultJson);
  }

  onCoreEvalReject(reqIdStr: string, errorMsg: string): void {
    HarmonyLindoWebViewHost.shared().rejectCoreEval(reqIdStr, errorMsg);
  }
}

/**
 * 鸿蒙常驻隐蔽 ArkWeb API Bridge 单例：
 * - 与可见登录/验证 ArkWeb 共享同一应用沙箱 Chromium Cookie 存储（`WebCookieManager`）；
 * - 全部 Discourse 读写经由 `https://linux.do` 同源 `fetch` 发出，保持一致的 TLS 指纹与 `cf_clearance`；
 * - 提供 Level-1 浏览器环境重置（清理 CF Cookie/WebStorage/缓存，同时保活 `_t` 与 `_forum_session`）。
 */
export class ArkWebApiBridge {
  private static instance: ArkWebApiBridge | null = null;

  static shared(): ArkWebApiBridge {
    if (ArkWebApiBridge.instance === null) {
      ArkWebApiBridge.instance = new ArkWebApiBridge();
    }
    return ArkWebApiBridge.instance;
  }

  readonly proxyObject: LinDoJsBridgeProxy;
  readonly proxyMethodList: string[] = [
    'onHttpResultDiag',
    'onCsrfTokenUpdated',
    'onBinaryResult',
    'onCoreEvalResolve',
    'onCoreEvalReject',
  ];

  private static readonly COOKIE_MAX_AGE_ATTR: string = '; Path=/; Secure; HttpOnly; SameSite=Lax; Max-Age=5184000';
  private static readonly CSRF_COOLDOWN_MS: number = 30_000;
  private static readonly POST_FOREGROUND_BG_GATE_MS: number = 3_000;
  private static readonly POST_VERIFY_BG_QUIET_WINDOW_MS: number = 20_000;
  private static readonly LOOP_DISMISS_TTL_MS: number = 24 * 3600_000;
  private static readonly LONG_PAUSE_RECYCLE_THRESHOLD_MS: number = 300_000;
  private static readonly SAME_ROUTE_RECYCLE_COALESCE_WINDOW_MS: number = 5_000;
  private static readonly MAX_CHALLENGED_CLEARANCES: number = 4;
  private static readonly UNCERTAIN_SESSION_WINDOW_MS: number = 30_000;
  private static readonly APP_IN_FOREGROUND_KEY: string = 'lindoAppInForeground';
  private static readonly SUBDOMAIN_COOKIE_HOSTS: string[] = [
    'connect.linux.do',
    'credit.linux.do',
    'cdk.linux.do',
    'hub.linux.do',
    'lottery.linux.do'
  ];
  private static readonly CF_PRESERVED_COOKIE_NAMES: string[] = [
    'cf_clearance',
    '__cf_bm',
    '_cfuvid',
    '__cfuvid',
    '__cflb'
  ];
  static isOriginAttachment(url: string): boolean {
    return /^https:\/\/linux\.do\/(?:uploads|secure-uploads|secure-media-uploads)\//i.test(url.trim());
  }

  mediaCacheKey(url: string): string {
    if (!ArkWebApiBridge.isOriginAttachment(url)) {
      return url;
    }
    return 'attachment|' + this.csrfOwnerTag.toLowerCase() + '|' + url;
  }

  private controller: webview.WebviewController | null = null;
  private originReady: boolean = false;
  private originReloadInFlight: boolean = false;
  private originReloadSafetyTimerId: number = -1;
  private originReadyWaiters: Array<(ok: boolean) => void> = [];
  private pendingCalls: Map<string, PendingHttpCall> = new Map<string, PendingHttpCall>();
  private pendingBinaryCalls: Map<string, PendingBinaryCall> = new Map<string, PendingBinaryCall>();
  private localSvgRasterPayloads: Map<string, ArrayBuffer> = new Map<string, ArrayBuffer>();
  private reqSeq: number = 0;
  private sessionGen: number = 0;
  private cachedCsrf: string = '';
  private lastCsrfClearAtMs: number = 0;
  private cachedUserAgent: string = '';
  private startupAgentCheck: Promise<void> | null = null;
  private csrfOwnerTag: string = 'guest';
  private onChallengeDetected: (() => void) | null = null;
  private onLoopHintChanged: ((visible: boolean) => void) | null = null;
  private onSessionExpired: ((expectedSessionGen: number) => void) | null = null;
  private onPauseStateChanged: ((paused: boolean) => void) | null = null;
  private onRecycleCallback: ((reason: string) => void) | null = null;
  private onColdChallengePauseTimings: (() => void) | null = null;
  private bridgePaused: boolean = false;
  private lastRecycleAtMs: number = 0;
  private lastRecycleRouteSig: string = '';
  private backgroundChallengeUntilMs: number = 0;
  private pendingRendererExitRecovery: boolean = false;
  private postVerifyBgQuietUntilMs: number = 0;
  private forceNextRetryUntilMs: number = 0;
  private inFlightForegroundCount: number = 0;
  private lastForegroundFinishedAtMs: number = 0;
  private lastActivityMs: number = 0;
  private readonly binaryTotalSemaphore: AsyncSemaphore = new AsyncSemaphore(3);
  private readonly binaryEmojiSemaphore: AsyncSemaphore = new AsyncSemaphore(2);
  private readonly binaryAvatarSemaphore: AsyncSemaphore = new AsyncSemaphore(1);
  private readonly binaryMediaSemaphore: AsyncSemaphore = new AsyncSemaphore(2);
  private unresolvedWriteChallenge: boolean = false;
  private writeChallengeStreak: number = 0;
  private challengedClearances: Set<string> = new Set<string>();
  private hardChallengedClearances: Set<string> = new Set<string>();
  private verifyPassedSeq: number = 0;
  private loopHintVisibleState: boolean = false;
  private sessionCheckInFlight: boolean = false;
  private sessionCheckPromise: Promise<string> | null = null;

  // v1.1.62/v1.1.64 登录交接锁、验证状态与被动掉登录防抖/防回种状态
  private loginOwners: Set<Object> = new Set<Object>();
  private verifyingActive: boolean = false;
  private passiveMissKey: string = '';
  private passiveMissAtMs: number = 0;
  private latestPrivateReadKey: string = '';
  private latestPrivateReadAtMs: number = 0;
  private suspectOrRevokedT: Set<string> = new Set<string>();
  private lastPersistedRuntimeT: string = '';
  private previousValidTToken: string = '';
  private previousValidTGeneration: number = -1;
  private coldStartFallbackCookiePair: string = '';
  private persistCookieChain: Promise<void> = Promise.resolve();

  // AccountSessionGate RW-barrier (对齐 Android SavedAccounts.kt AccountSessionGate，仅最外层账号操作进入写队列)
  private accountGateReaders: number = 0;
  private accountGateWriterActive: boolean = false;
  private accountGatePendingWriters: number = 0;
  private accountGateReaderWaiters: Array<() => void> = [];
  private accountGateWriterWaiters: Array<() => void> = [];
  private readonly bgChallengeTracker: BackgroundChallengeTracker = new BackgroundChallengeTracker();

  private constructor() {
    this.proxyObject = new LinDoJsBridgeProxy(this);
    EchGatewayBridge.setBusyChecker(() => this.isVerifyingOrHasInFlightForeground());
    DiagnosticLogger.setGuardStateSnapshotProvider((nowMs: number): string => {
      const serverWaitMs: number = NetworkPolicyEngine.getServerRateLimitRemainingMs(nowMs);
      const bgWaitMs: number = NetworkPolicyEngine.getBackgroundReadWaitRemainingMs(nowMs);
      const bgChlRemainMs: number = Math.max(0, this.backgroundChallengeUntilMs - nowMs);
      const cfCooldownActive: boolean = NetworkPolicyEngine.getCfBlockUntilMs(nowMs) > nowMs;
      const cf429BackoffMs: number = NetworkPolicyEngine.getCf429BackoffRemainingMs(nowMs);
      return 'rateLimited=' + ((serverWaitMs > 0 || bgWaitMs > 0) ? 'true' : 'false') +
        '(remain=' + bgWaitMs.toString() + 'ms, serverWait=' + serverWaitMs.toString() + 'ms), ' +
        'cfCooldown=' + (cfCooldownActive ? 'true' : 'false') + ', ' +
        'bgChlRemain=' + bgChlRemainMs.toString() + 'ms, ' +
        'cf429Backoff=' + cf429BackoffMs.toString() + 'ms, ' +
        'cf429Hits=' + NetworkPolicyEngine.getCf429ConsecutiveHits().toString() + '/' +
        NetworkPolicyEngine.getCf429SessionHits().toString() + ', ' +
        'verifyAttention=' + (NetworkPolicyEngine.isVerifyAttentionNeeded() ? 'true' : 'false') + ', ' +
        'proxyOverride=' + EchGatewayBridge.proxyOverrideDiagnosticTag();
    });
  }

  getSessionGen(): number {
    return this.sessionGen;
  }

  getBackgroundChallengeCooldownUntilMs(): number {
    return this.backgroundChallengeUntilMs;
  }

  beginLogin(owner: Object): void {
    this.loginOwners.add(owner);
  }

  endLogin(owner: Object): void {
    this.loginOwners.delete(owner);
  }

  isSigningIn(): boolean {
    return this.loginOwners.size > 0;
  }

  setVerifying(active: boolean): void {
    this.verifyingActive = active;
  }

  clearPostVerifyCooldowns(): void {
    this.verifyingActive = false;
    this.backgroundChallengeUntilMs = 0;
  }

  noteCoreVerifiedClearance(cfValue: string, updatedAtMs: number): void {
    const clean: string = cfValue.trim();
    if (clean.length === 0) {
      return;
    }
    this.challengedClearances.delete(clean);
    this.hardChallengedClearances.delete(clean);
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const nowMs: number = Date.now();
      const issueTs: number = updatedAtMs > 0 ? Math.floor(updatedAtMs) : 0;
      const issuePart: string = issueTs > 0
        ? ',"issueUpdatedAtMs":' + HarmonyRustSync.encodeInt(issueTs)
        : '';
      HarmonyRustSync.callBool(
        'ug_cf_note_verify_rotated',
        HarmonyRustSync.scopedPrefix() +
          ',"value":' + HarmonyRustSync.encodeStr(clean) +
          ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) +
          issuePart + '}'
      );
    }
  }

  recoverPendingRendererExitIfNeeded(): void {
    if (!this.pendingRendererExitRecovery || !this.isAppInForeground()) {
      return;
    }
    if (HarmonyLindoWebViewHost.shared().recoverModalAfterRendererExit()) {
      this.pendingRendererExitRecovery = false;
      return;
    }
    if (HarmonyLindoWebViewHost.shared().hasActiveNavigationOrEval(true)) {
      return;
    }
    this.pendingRendererExitRecovery = false;
    this.reloadOriginDocument(true, true);
  }

  isVerifying(): boolean {
    return this.verifyingActive;
  }

  isVerifyingOrHasInFlightForeground(): boolean {
    return this.verifyingActive || this.loginOwners.size > 0 || this.inFlightForegroundCount > 0;
  }

  canResumePostImage(nowMs: number = Date.now()): boolean {
    return NetworkPolicyEngine.canResumePostImage(nowMs, this.verifyingActive || this.isSigningIn(), this.backgroundChallengeUntilMs);
  }

  setChallengeHandler(handler: (() => void) | null): void {
    this.onChallengeDetected = handler;
  }

  setLoopHintHandler(handler: ((visible: boolean) => void) | null): void {
    this.onLoopHintChanged = handler;
  }

  setSessionExpiredHandler(handler: ((expectedSessionGen: number) => void) | null): void {
    this.onSessionExpired = handler;
  }

  setColdChallengePauseTimingsHandler(handler: (() => void) | null): void {
    this.onColdChallengePauseTimings = handler;
  }

  armPostVerifyBackgroundQuietWindow(nowMs: number = Date.now()): void {
    this.postVerifyBgQuietUntilMs = Math.max(
      this.postVerifyBgQuietUntilMs,
      nowMs + ArkWebApiBridge.POST_VERIFY_BG_QUIET_WINDOW_MS
    );
  }

  isPostVerifyBackgroundQuietActive(nowMs: number = Date.now()): boolean {
    return nowMs < this.postVerifyBgQuietUntilMs;
  }

  getPostVerifyBackgroundQuietRemainingMs(nowMs: number = Date.now()): number {
    return this.postVerifyBgQuietUntilMs > nowMs ? (this.postVerifyBgQuietUntilMs - nowMs) : 0;
  }

  sinceLastForegroundApiFinishedMs(nowMs: number = Date.now()): number {
    if (this.lastForegroundFinishedAtMs <= 0) {
      return Number.MAX_SAFE_INTEGER;
    }
    return Math.max(0, nowMs - this.lastForegroundFinishedAtMs);
  }

  setLifecycleHooks(
    onPauseChanged: ((paused: boolean) => void) | null,
    onRecycle: ((reason: string) => void) | null
  ): void {
    this.onPauseStateChanged = onPauseChanged;
    this.onRecycleCallback = onRecycle;
  }

  isAppInForeground(): boolean {
    if (this.bridgePaused) {
      return false;
    }
    const fg: boolean | undefined = AppStorage.get<boolean>(ArkWebApiBridge.APP_IN_FOREGROUND_KEY);
    return fg !== false;
  }

  // A detached ArkWeb can throw immediately or reject after onBackground.
  // Cancellation and CSRF resets are best-effort. A dispatch failure must
  // finish its own pending request, unless a callback already consumed it.
  private runBridgeScript(ctrl: webview.WebviewController, script: string, reqId: string = ''): void {
    try {
      ctrl.runJavaScript(script).catch(() => {
        this.finishRejectedScript(reqId);
      });
    } catch (_err) {
      this.finishRejectedScript(reqId);
    }
  }

  private finishRejectedScript(reqId: string): void {
    if (reqId.length === 0) {
      return;
    }
    const pending: PendingHttpCall | undefined = this.pendingCalls.get(reqId);
    if (pending !== undefined) {
      this.pendingCalls.delete(reqId);
      clearTimeout(pending.timerId);
      pending.resolve(new BridgeHttpResponse(0, '[BRIDGE_DIAG:run_js_failed]'));
      return;
    }
    const binary: PendingBinaryCall | undefined = this.pendingBinaryCalls.get(reqId);
    if (binary !== undefined) {
      this.pendingBinaryCalls.delete(reqId);
      clearTimeout(binary.timerId);
      binary.resolve('ERR:run_js_failed');
    }
  }

  markUserActivity(): void {
    const now: number = Date.now();
    if (Math.abs(now - this.lastActivityMs) >= 1000 && this.isAppInForeground()) {
      this.lastActivityMs = now;
    }
  }

  setBridgePaused(paused: boolean): void {
    if (this.bridgePaused === paused) {
      return;
    }
    this.bridgePaused = paused;
    this.lastActivityMs = 0;
    if (this.onPauseStateChanged !== null) {
      try {
        this.onPauseStateChanged(paused);
      } catch (_err) {
        // ignore lifecycle callback error
      }
    }
  }

  /**
   * 计算当前 `cf_clearance` 的不可逆 6 位十六进制短指纹（绝不暴露原始令牌值）。
   */
  getCurrentClearanceTag(): string {
    const vals: string[] = this.readCurrentClearanceValues();
    if (vals.length === 0) {
      return '';
    }
    const raw: string = vals[vals.length - 1];
    let hash: number = 0x811c9dc5;
    for (let i = 0; i < raw.length; i++) {
      hash ^= raw.charCodeAt(i);
      hash = Math.imul(hash, 0x01000193) >>> 0;
    }
    const hex: string = (hash & 0xffffff).toString(16).padStart(6, '0');
    return 'cf:' + hex;
  }

  private clearChallengedClearances(): void {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      HarmonyRustSync.callBool('ug_cf_reset', HarmonyRustSync.scopedPrefix() + '}');
    }
    this.challengedClearances.clear();
    this.hardChallengedClearances.clear();
  }

  clearManualRecoveryCooldowns(explicitRetry: boolean = true): void {
    NetworkPolicyEngine.prepareForManualRecovery(Date.now(), explicitRetry);
    if (explicitRetry) {
      this.forceNextRetryUntilMs = Date.now() + 2_500;
    }
    if (!HarmonyLindoWebViewHost.shared().isAsyncBridgeReady()) {
      this.ensureOriginLoaded();
    }
    if (this.csrfOwnerTag !== 'guest' && !this.isSigningIn()) {
      this.restoreAuthCookiesFromStore(true).catch(() => {
        // best-effort cookie restore
      });
    }
    DiagnosticLogger.info(
      'NETWORK',
      'ApiBridge',
      'Armed recovery window without wiping challenge state (explicitRetry=' + (explicitRetry ? 'true' : 'false') + ')'
    );
  }

  consumeForceRetryFlag(isBackground: boolean): boolean {
    if (isBackground || this.forceNextRetryUntilMs <= 0) {
      return false;
    }
    const nowMs: number = Date.now();
    const armed: boolean = nowMs <= this.forceNextRetryUntilMs;
    this.forceNextRetryUntilMs = 0;
    return armed;
  }

  resetNetworkMemoryState(): void {
    this.verifyPassedSeq += 1;
    this.backgroundChallengeUntilMs = 0;
    this.unresolvedWriteChallenge = false;
    this.writeChallengeStreak = 0;
    this.lastCsrfClearAtMs = 0;
    this.clearChallengedClearances();
    this.bgChallengeTracker.reset();
    NetworkPolicyEngine.resetOnNetworkChange();
    if (!HarmonyLindoWebViewHost.shared().isAsyncBridgeReady()) {
      this.ensureOriginLoaded();
    }
  }

  private acquireAccountReadGate(): Promise<void> {
    if (!this.accountGateWriterActive && this.accountGatePendingWriters === 0) {
      this.accountGateReaders += 1;
      return Promise.resolve();
    }
    return new Promise<void>((resolve: () => void) => {
      this.accountGateReaderWaiters.push(() => {
        this.accountGateReaders += 1;
        resolve();
      });
    });
  }

  private releaseAccountReadGate(): void {
    this.accountGateReaders = Math.max(0, this.accountGateReaders - 1);
    if (this.accountGateReaders === 0 && this.accountGateWriterWaiters.length > 0 && !this.accountGateWriterActive) {
      const nextWriter: (() => void) | undefined = this.accountGateWriterWaiters.shift();
      if (nextWriter !== undefined) {
        nextWriter();
      }
    }
  }

  // Only top-level transitions enter this queue. A concurrent caller is never a nested owner.
  async runUnderAccountSwitchGate<T>(fn: () => Promise<T>): Promise<T> {
    this.accountGatePendingWriters += 1;
    try {
      if (this.accountGateWriterActive || this.accountGateReaders > 0) {
        await new Promise<void>((resolve: () => void, reject: (err: Error) => void) => {
          let settled: boolean = false;
          const wake = (): void => {
            if (!settled) {
              settled = true;
              clearTimeout(safetyTimer);
              // Reserve before resolving. Another switch can arrive synchronously
              // before the queued writer resumes on the next microtask.
              this.accountGateWriterActive = true;
              resolve();
            }
          };
          const safetyTimer: number = setTimeout(() => {
            const idx: number = this.accountGateWriterWaiters.indexOf(wake);
            if (idx >= 0) {
              this.accountGateWriterWaiters.splice(idx, 1);
            }
            settled = true;
            reject(new Error('account_drain_timeout'));
          }, 30000);
          this.accountGateWriterWaiters.push(wake);
        });
      }
      this.accountGateWriterActive = true;
      try {
        return await fn();
      } finally {
        this.accountGateWriterActive = false;
      }
    } finally {
      this.accountGatePendingWriters = Math.max(0, this.accountGatePendingWriters - 1);
      if (this.accountGateWriterWaiters.length > 0 && this.accountGateReaders === 0 && !this.accountGateWriterActive) {
        const nextWriter: (() => void) | undefined = this.accountGateWriterWaiters.shift();
        if (nextWriter !== undefined) {
          nextWriter();
        }
      } else if (this.accountGatePendingWriters === 0 && !this.accountGateWriterActive) {
        const readers: Array<() => void> = this.accountGateReaderWaiters.slice();
        this.accountGateReaderWaiters = [];
        for (let i = 0; i < readers.length; i++) {
          readers[i]();
        }
      }
    }
  }

  /**
   * 清理 `linux.do` 全部生态子站的非 Cloudflare 会话 Cookie（对齐 Android `MainActivity.kt:4600-4608`），
   * 防止切换账号或退出登录后 `connect` / `credit` / `cdk` / `hub` / `lottery` 残留上一账号会话。
   */
  async clearSubdomainCookies(): Promise<void> {
    try {
      for (let h = 0; h < ArkWebApiBridge.SUBDOMAIN_COOKIE_HOSTS.length; h++) {
        const host: string = ArkWebApiBridge.SUBDOMAIN_COOKIE_HOSTS[h];
        const origin: string = 'https://' + host;
        const raw: string = webview.WebCookieManager.fetchCookieSync(origin) ?? '';
        const names: Set<string> = new Set<string>();
        names.add('_t');
        names.add('_forum_session');
        if (raw.length > 0) {
          const segs: string[] = raw.split(';');
          for (let i = 0; i < segs.length; i++) {
            const eq: number = segs[i].indexOf('=');
            if (eq > 0) {
              const nm: string = segs[i].slice(0, eq).trim();
              if (nm.length > 0) {
                names.add(nm);
              }
            }
          }
        }
        names.forEach((cookieName: string) => {
          if (ArkWebApiBridge.CF_PRESERVED_COOKIE_NAMES.includes(cookieName) || cookieName.startsWith('cf_chl_')) {
            return;
          }
          const specs: string[] = [
            cookieName + '=; Max-Age=0; Path=/; Secure; HttpOnly',
            cookieName + '=; Max-Age=0; Domain=' + host + '; Path=/; Secure; HttpOnly',
            cookieName + '=; Max-Age=0; Domain=.' + host + '; Path=/; Secure; HttpOnly'
          ];
          for (let s = 0; s < specs.length; s++) {
            try {
              HarmonyLindoWebViewHost.safeConfigCookieSync(origin, specs[s], false, true);
            } catch (_cfgErr) {
              // ignore individual spec failures
            }
          }
        });
      }
      await this.saveCookieAsyncBounded();
    } catch (_err) {
      // ignore subdomain cleanup errors
    }
  }

  isLoopHintVisible(): boolean {
    return this.loopHintVisibleState;
  }

  private addChallengedClearanceCapped(raw: string, soft429: boolean = false): void {
    const trimmed: string = raw.trim();
    if (trimmed.length === 0) {
      return;
    }
    if (this.challengedClearances.has(trimmed)) {
      this.challengedClearances.delete(trimmed);
    } else {
      while (this.challengedClearances.size >= ArkWebApiBridge.MAX_CHALLENGED_CLEARANCES) {
        const iter: IterableIterator<string> = this.challengedClearances.values();
        const oldest: IteratorResult<string> = iter.next();
        if (oldest.done) {
          break;
        }
        this.challengedClearances.delete(oldest.value);
        this.hardChallengedClearances.delete(oldest.value);
      }
    }
    this.challengedClearances.add(trimmed);
    if (!soft429) {
      this.hardChallengedClearances.delete(trimmed);
      this.hardChallengedClearances.add(trimmed);
    }
  }

  noteChallengedClearance(token: string = '', soft429: boolean = false): void {
    const trimmed: string = token.trim();
    // When attributing a challenge to a specific dispatched `cf_clearance` token, mark ONLY
    // that token so a brand-new clearance rotated in the live cookie jar is never poisoned.
    const vals: string[] = trimmed.length > 0
      ? []
      : ArkWebApiBridge.extractAllCookieValues(this.readCookies(), 'cf_clearance');
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      HarmonyRustSync.callBool(
        'ug_cf_note_challenged',
        HarmonyRustSync.scopedPrefix() +
          ',"carriedValue":' + HarmonyRustSync.encodeNullableStr(trimmed.length > 0 ? trimmed : null) +
          ',"cookieValues":' + HarmonyRustSync.encodeStrArr(vals) +
          ',"soft429":' + (soft429 ? 'true' : 'false') + '}'
      );
      return;
    }
    this.addChallengedClearanceCapped(trimmed, soft429);
    for (let i = 0; i < vals.length; i++) {
      this.addChallengedClearanceCapped(vals[i], soft429);
    }
  }

  rehabilitateSoft429IfConfirmed(healthyCf?: string): boolean {
    const liveCf: string = (healthyCf !== undefined && healthyCf.trim().length > 0)
      ? healthyCf.trim()
      : ArkWebApiBridge.extractCookieValue(this.readCookies(), 'cf_clearance').trim();
    if (liveCf.length === 0) {
      return false;
    }
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const removedAny: boolean = HarmonyRustSync.callBool(
        'ug_cf_rehabilitate_soft_429',
        HarmonyRustSync.scopedPrefix() +
          ',"healthyValue":' + HarmonyRustSync.encodeStr(liveCf) +
          ',"nowMs":' + HarmonyRustSync.encodeInt(Date.now()) + '}'
      );
      if (removedAny) {
        NetworkPolicyEngine.setVerifyAttentionNeeded(false);
      }
      return removedAny;
    }
    if (this.hardChallengedClearances.has(liveCf)) {
      return false;
    }
    const removedAny: boolean = this.challengedClearances.delete(liveCf);
    if (removedAny) {
      NetworkPolicyEngine.setVerifyAttentionNeeded(false);
    }
    return removedAny;
  }

  isClearanceChallenged(val: string): boolean {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      return HarmonyRustSync.callBool(
        'ug_cf_is_challenged',
        HarmonyRustSync.scopedPrefix() + ',"value":' + HarmonyRustSync.encodeStr(val) + '}'
      );
    }
    const clean: string = val.trim();
    return clean.length > 0 && this.challengedClearances.has(clean);
  }

  isClearanceHardChallenged(val: string): boolean {
    const clean: string = val.trim();
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      return HarmonyRustSync.callBool(
        'ug_cf_is_hard_challenged',
        HarmonyRustSync.scopedPrefix() + ',"value":' + HarmonyRustSync.encodeStr(clean) + '}'
      );
    }
    return clean.length > 0 && this.hardChallengedClearances.has(clean);
  }

  hasHealthyUnchallengedClearance(): boolean {
    const vals: string[] = ArkWebApiBridge.extractAllCookieValues(this.readCookies(), 'cf_clearance');
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const res: Record<string, Object> | null = HarmonyRustSync.callObj(
        'ug_cf_inspect_values',
        HarmonyRustSync.scopedPrefix() + ',"values":' + HarmonyRustSync.encodeStrArr(vals) + '}'
      );
      return readBool(res, 'hasHealthy', false);
    }
    for (let i = 0; i < vals.length; i++) {
      const v: string = vals[i].trim();
      if (v.length > 0 && !this.challengedClearances.has(v)) {
        return true;
      }
    }
    return false;
  }

  readCurrentClearanceValues(): string[] {
    return ArkWebApiBridge.extractAllCookieValues(this.readCookies(), 'cf_clearance');
  }

  private async saveCookieAsyncBounded(timeoutMs: number = 2000): Promise<void> {
    await new Promise<void>((resolve: () => void) => {
      let settled: boolean = false;
      const done = (): void => {
        if (settled) {
          return;
        }
        settled = true;
        clearTimeout(timer);
        resolve();
      };
      const timer: number = setTimeout(done, timeoutMs);
      try {
        webview.WebCookieManager.saveCookieAsync().then(done, done);
      } catch (_err) {
        done();
      }
    });
  }

  async flushCookiesAsync(): Promise<void> {
    try {
      await this.saveCookieAsyncBounded();
    } catch (_err) {
      // ignore flush errors
    }
  }

  async sanitizeStaleClearanceCookiesBeforeVerify(
    maxDurationMs: number = 2500,
    purgeIfOnlyChallenged: boolean = false
  ): Promise<void> {
    let mainRaw: string = '';
    let wwwRaw: string = '';
    try {
      mainRaw = webview.WebCookieManager.fetchCookieSync('https://linux.do') ?? '';
      wwwRaw = webview.WebCookieManager.fetchCookieSync('https://www.linux.do') ?? '';
    } catch (_err) {
      return;
    }
    const mainVals: string[] = ArkWebApiBridge.extractAllCookieValues(mainRaw, 'cf_clearance');
    const wwwVals: string[] = ArkWebApiBridge.extractAllCookieValues(wwwRaw, 'cf_clearance');
    const combined: string[] = mainVals.concat(wwwVals);
    let hasChallenged: boolean = false;
    let allChallenged: boolean = combined.length > 0;
    for (let i = 0; i < combined.length; i++) {
      if (this.isClearanceChallenged(combined[i])) {
        hasChallenged = true;
      } else {
        allChallenged = false;
      }
    }
    const hasDuplicate: boolean = mainVals.length > 1 || wwwVals.length > 1 || (mainVals.length > 0 && wwwVals.length > 0);
    // v1.1.63: 默认仅在重复 cf_clearance 冲突时清理；升级跳转 /challenge 前若场上仅剩已被拒票据，则单独过期 cf_clearance（完整保留 __cf_bm/_cfuvid/_t/WebStorage）
    const shouldPurgeStale: boolean = hasDuplicate || (purgeIfOnlyChallenged && allChallenged);
    if (!shouldPurgeStale) {
      return;
    }
    const origins: string[] = ['https://linux.do', 'https://www.linux.do'];
    const expireSpecs: string[] = [
      'cf_clearance=; Path=/; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT',
      'cf_clearance=; Path=/; Secure; HttpOnly; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT',
      'cf_clearance=; Path=/; Domain=linux.do; Secure; HttpOnly; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT',
      'cf_clearance=; Path=/; Domain=.linux.do; Secure; HttpOnly; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT',
      'cf_clearance=; Path=/; Domain=.linux.do; Secure; HttpOnly; SameSite=None; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT',
      'cf_clearance=; Path=/; Domain=.linux.do; Secure; HttpOnly; SameSite=None; Partitioned; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT'
    ];
    const maxRounds: number = 5;
    const deadlineMs: number = Date.now() + Math.max(400, maxDurationMs);
    let prevRemainingCf: number = combined.length > 0 ? combined.length : 999;
    let remainingCf: number = combined.length;
    let roundsRun: number = 0;
    let timedOut: boolean = false;
    try {
      for (let round = 1; round <= maxRounds; round++) {
        if (Date.now() >= deadlineMs) {
          timedOut = true;
          break;
        }
        roundsRun = round;
        for (let oi = 0; oi < origins.length; oi++) {
          for (let si = 0; si < expireSpecs.length; si++) {
            HarmonyLindoWebViewHost.safeConfigCookieSync(origins[oi], expireSpecs[si], false, true);
          }
        }
        await this.saveCookieAsyncBounded();
        const afterMain: string = webview.WebCookieManager.fetchCookieSync('https://linux.do') ?? '';
        const afterWww: string = webview.WebCookieManager.fetchCookieSync('https://www.linux.do') ?? '';
        remainingCf =
          ArkWebApiBridge.extractAllCookieValues(afterMain, 'cf_clearance').length +
          ArkWebApiBridge.extractAllCookieValues(afterWww, 'cf_clearance').length;
        if (remainingCf === 0 || remainingCf >= prevRemainingCf) {
          break;
        }
        prevRemainingCf = remainingCf;
      }
      DiagnosticLogger.info(
        'NETWORK',
        'SiteVerify',
        'Purged stale/duplicate cf_clearance before verify (rounds=' + roundsRun.toString() +
          ', remainingCfCount=' + remainingCf.toString() + ', timedOut=' + (timedOut ? 'true' : 'false') +
          ', duplicate=' + (hasDuplicate ? 'true' : 'false') + ', challenged=' + (hasChallenged ? 'true' : 'false') + ')'
      );
    } catch (err) {
      DiagnosticLogger.warn('NETWORK', 'SiteVerify', 'sanitizeStaleClearanceCookiesBeforeVerify failed: ' + JSON.stringify(err));
    }
  }

  clearBackgroundChallengeCooldown(force: boolean = false): void {
    if (force || !this.unresolvedWriteChallenge) {
      this.backgroundChallengeUntilMs = 0;
      if (force) {
        this.unresolvedWriteChallenge = false;
        this.writeChallengeStreak = 0;
      }
    }
  }

  isBackgroundChallengeCooldownActive(): boolean {
    return Date.now() < this.backgroundChallengeUntilMs;
  }

  private noteBackgroundChallenge(isWrite: boolean, isTelemetryPoll: boolean = false): BackgroundChallengeDecision {
    const now: number = Date.now();
    if (isWrite && !isTelemetryPoll) {
      this.unresolvedWriteChallenge = true;
      this.writeChallengeStreak += 1;
    }
    const decision: BackgroundChallengeDecision = this.bgChallengeTracker.onBackgroundChallenge(
      isWrite,
      this.hasHealthyUnchallengedClearance(),
      now,
      isTelemetryPoll
    );
    const coolMs: number = (isWrite && !isTelemetryPoll && decision.writeStreak === 1) ? 10_000 : 30_000;
    if (!isTelemetryPoll) {
      this.backgroundChallengeUntilMs = Math.max(this.backgroundChallengeUntilMs, now + coolMs);
    }
    if (decision.rotateEchStickyIp && NetworkPolicyEngine.challengeLoopDetector.tryAcquireBackgroundStickyRotate(
      EchGatewayBridge.isEchDirectActive(),
      this.isVerifying(),
      now
    )) {
      const stickyLabel: string = EchGatewayBridge.getStickyIp().trim();
      DiagnosticLogger.info(
        'NETWORK',
        'EchGateway',
        'Rotating sticky IP after repeated background challenges (stickyIp=' +
          (stickyLabel.length > 0 ? stickyLabel : 'auto') +
          ', telemetry=' + (isTelemetryPoll ? 'true' : 'false') + ')'
      );
      EchGatewayBridge.rotateStickyIpForChallenge('bg_repeated_challenge');
    }
    return decision;
  }

  private async currentNetworkSignature(): Promise<string> {
    try {
      const hasDefault: boolean = connection.hasDefaultNetSync();
      if (!hasDefault) {
        return 'offline';
      }
      const handle: connection.NetHandle = await connection.getDefaultNet();
      const caps: connection.NetCapabilities = await connection.getNetCapabilities(handle);
      const bearer: string = (caps.bearerTypes ?? []).join(',');
      return bearer.length > 0 ? ('net|' + bearer) : 'default';
    } catch (_err) {
      return 'default';
    }
  }

  async resolveChallengeLoopNetworkEnv(): Promise<ChallengeLoopNetworkEnv> {
    if (EchGatewayBridge.isFakeIpDetected()) {
      return 'side_router_fake_ip';
    }
    if (EchGatewayBridge.hasSystemHttpProxyDetected()) {
      return 'system_proxy';
    }
    try {
      const handle: connection.NetHandle = await connection.getDefaultNet();
      const caps: connection.NetCapabilities = await connection.getNetCapabilities(handle);
      const bearers: connection.NetBearType[] = caps.bearerTypes ?? [];
      if (bearers.includes(connection.NetBearType.BEARER_VPN)) {
        return 'local_vpn';
      }
    } catch (_err) {
      // ignore
    }
    return 'direct';
  }

  async noteVerifyPassed(challengeObserved: boolean): Promise<void> {
    this.verifyPassedSeq += 1;
    this.clearBackgroundChallengeCooldown(true);
    this.lastCsrfClearAtMs = 0;
    this.clearChallengedClearances();
    this.bgChallengeTracker.reset();
    NetworkPolicyEngine.clearChallenge429BackoffOnVerifyPass();
    const now: number = Date.now();
    this.armPostVerifyBackgroundQuietWindow(now);
    if (challengeObserved) {
      NetworkPolicyEngine.challengeLoopDetector.noteVerifyPassed(now);
    }
    await this.refreshLoopHintVisibility();
  }

  notifyLoginSucceeded(): void {
    this.sessionGen += 1;
    LindoDiscourseClient.cancelAllPending('login_succeeded');
    this.verifyPassedSeq += 1;
    this.clearBackgroundChallengeCooldown(true);
    this.postVerifyBgQuietUntilMs = 0;
    this.lastCsrfClearAtMs = 0;
    this.cachedCsrf = '';
    this.clearChallengedClearances();
    this.bgChallengeTracker.reset();
    this.passiveMissKey = '';
    this.latestPrivateReadKey = '';
    this.latestPrivateReadAtMs = 0;
    this.suspectOrRevokedT.clear();
    this.sessionCheckInFlight = false;
    NetworkPolicyEngine.clearChallenge429BackoffOnVerifyPass();
    if (this.controller !== null) {
      this.runBridgeScript(this.controller,
        'window.__lindoCsrf=null;window.__lindoCsrfPromise=null;window.__lindoCsrfCookieOwner=null;window.__lindoIgnoreDomCsrf=true;');
    }
    this.abortAllPending('login_succeeded');
  }

  private async noteChallenge429(nowMs: number): Promise<void> {
    NetworkPolicyEngine.challengeLoopDetector.noteChallenge429(nowMs);
    await this.refreshLoopHintVisibility();
  }

  async dismissChallengeLoopHint(): Promise<void> {
    const sig: string = await this.currentNetworkSignature();
    const map: Record<string, number> = SessionStore.loadChallengeLoopDismissMap();
    map[sig] = Date.now() + ArkWebApiBridge.LOOP_DISMISS_TTL_MS;
    SessionStore.saveChallengeLoopDismissMap(map);
    this.setLoopHintVisible(false);
  }

  private async refreshLoopHintVisibility(): Promise<void> {
    const now: number = Date.now();
    if (!NetworkPolicyEngine.challengeLoopDetector.isLoopDetected(now)) {
      this.setLoopHintVisible(false);
      return;
    }
    const sig: string = await this.currentNetworkSignature();
    const map: Record<string, number> = SessionStore.loadChallengeLoopDismissMap();
    const until: number = map[sig] ?? 0;
    this.setLoopHintVisible(!(until > now));
  }

  private setLoopHintVisible(visible: boolean): void {
    if (this.loopHintVisibleState !== visible) {
      this.loopHintVisibleState = visible;
      if (this.onLoopHintChanged !== null) {
        this.onLoopHintChanged(visible);
      }
    }
  }

  attachController(controller: webview.WebviewController): void {
    this.controller = controller;
    try {
      this.cachedUserAgent = controller.getUserAgent();
      EchGatewayBridge.syncBrowserUserAgent(this.cachedUserAgent);
    } catch (_err) {
      // ignore before controller initialization
    }
    HarmonyLindoWebViewHost.shared().attachController(controller, this.cachedUserAgent);
    HarmonyLindoWebViewHost.shared().bindExclusiveStateListener((active: boolean) => {
      this.setVerifying(active);
      if (!active) {
        this.recoverPendingRendererExitIfNeeded();
      }
    });
    HarmonyLindoWebViewHost.shared().bindBridgeIntegrationHooks(
      (committedUrl: string) => {
        this.markOriginCommitted(committedUrl);
      },
      () => this.isSigningIn(),
      () => this.sessionGen,
      () => this.csrfOwnerTag,
      (cfValue: string, updatedAtMs: number) => {
        this.noteCoreVerifiedClearance(cfValue, updatedAtMs);
      },
      (rawCookies: string, expectedGen: number, expectedOwner: string, refreshSavedUsername: string) =>
        this.persistVerifiedSessionCookiesSerialized(rawCookies, expectedGen, expectedOwner, refreshSavedUsername)
    );
    this.markOriginNavigationStarted();
    DiagnosticLogger.info('NETWORK', 'ApiBridge', 'Attached hidden ArkWeb controller');
  }

  markOriginNavigationStarted(): void {
    if (this.originReady) {
      return;
    }
    this.originReloadInFlight = true;
    if (this.originReloadSafetyTimerId < 0) {
      this.originReloadSafetyTimerId = setTimeout(() => {
        this.originReloadSafetyTimerId = -1;
        this.originReloadInFlight = false;
      }, 8000);
    }
  }

  isOriginReloadInFlight(): boolean {
    return this.originReloadInFlight;
  }

  async prepareStartupBrowser(): Promise<void> {
    await SessionStore.whenReady();
    const agent: string = this.cachedUserAgent.trim();
    if (agent.length === 0) {
      return;
    }
    if (this.startupAgentCheck === null) {
      const created: Promise<void> = this.checkBrowserAgent(agent);
      this.startupAgentCheck = created;
      await created;
      return;
    }
    const existing: Promise<void> = this.startupAgentCheck;
    await existing;
  }

  private async checkBrowserAgent(agent: string): Promise<void> {
    // A new application build alone never invalidates the browser's live session.
    if (SessionStore.browserAgentChanged(sha256Hex(agent))) {
      this.noteChallengedClearance();
      await this.sanitizeStaleClearanceCookiesBeforeVerify(2500, true);
    }
  }

  getUserAgent(): string {
    return this.cachedUserAgent;
  }

  detachController(controller: webview.WebviewController): void {
    HarmonyLindoWebViewHost.shared().detachController(controller);
    if (this.controller === controller) {
      HarmonyLindoWebViewHost.shared().bindExclusiveStateListener(null);
      HarmonyLindoWebViewHost.shared().bindBridgeIntegrationHooks(null, null);
      this.setVerifying(false);
      this.controller = null;
      this.localSvgRasterPayloads.clear();
      this.markOriginFailed('controller_detached');
      this.abortAllPending('controller_detached');
    }
  }

  onRendererExit(ctrl: webview.WebviewController): void {
    if (ctrl !== this.controller) {
      return;
    }
    this.localSvgRasterPayloads.clear();
    this.markOriginFailed('render_exited');
    this.abortAllPending('render_exited');
    // M10: Recover active modal directly to its live target URL; otherwise recover hidden bridge
    // immediately in foreground or defer until foreground return.
    // M10: Never blindly reload in background; defer until foreground return.
    if (!this.isAppInForeground()) {
      this.pendingRendererExitRecovery = true;
      return;
    }
    if (HarmonyLindoWebViewHost.shared().recoverModalAfterRendererExit()) {
      this.pendingRendererExitRecovery = false;
      return;
    }
    if (!HarmonyLindoWebViewHost.shared().hasActiveNavigationOrEval(true)) {
      this.pendingRendererExitRecovery = false;
      this.reloadOriginDocument(true, true);
    } else {
      this.pendingRendererExitRecovery = true;
    }
  }

  private clearOriginReloadInFlight(): void {
    this.originReloadInFlight = false;
    if (this.originReloadSafetyTimerId >= 0) {
      clearTimeout(this.originReloadSafetyTimerId);
      this.originReloadSafetyTimerId = -1;
    }
  }

  markOriginCommitted(url: string): void {
    if (!WebBridgeContract.isValidLinuxDoDocumentUrl(url)) {
      return;
    }
    if (this.cachedUserAgent.length === 0 && this.controller !== null) {
      try {
        this.cachedUserAgent = this.controller.getUserAgent();
      } catch (_err) {
        // ignore
      }
    }
    if (this.cachedUserAgent.length > 0) {
      EchGatewayBridge.syncBrowserUserAgent(this.cachedUserAgent);
    }
    this.clearOriginReloadInFlight();
    this.pendingRendererExitRecovery = false;
    this.originReady = true;
    const waiters: Array<(ok: boolean) => void> = this.originReadyWaiters.slice();
    this.originReadyWaiters = [];
    for (let i = 0; i < waiters.length; i++) {
      waiters[i](true);
    }
    DiagnosticLogger.info('NETWORK', 'ApiBridge', 'Hidden ArkWeb origin ready: ' + url);
  }

  markOriginChallenge(): void {
    // 文档已提交到 https://linux.do 同源且挑战 DOM 已被隐藏宿主中和，
    // 保持 originReady=true 以免后续 API 调用触发死循环 reload，同时通知 UI 展示安全确认入口。
    this.clearOriginReloadInFlight();
    this.pendingRendererExitRecovery = false;
    this.originReady = true;
    const waiters: Array<(ok: boolean) => void> = this.originReadyWaiters.slice();
    this.originReadyWaiters = [];
    for (let i = 0; i < waiters.length; i++) {
      waiters[i](true);
    }
    DiagnosticLogger.warn('NETWORK', 'ApiBridge', 'Hidden ArkWeb hit Cloudflare interstitial during bootstrap (DOM neutralized)');
    if (this.onChallengeDetected !== null) {
      this.onChallengeDetected();
    }
  }

  markOriginLeftValidHost(url: string): void {
    this.clearOriginReloadInFlight();
    this.originReady = false;
    const waiters: Array<(ok: boolean) => void> = this.originReadyWaiters.slice();
    this.originReadyWaiters = [];
    for (let i = 0; i < waiters.length; i++) {
      waiters[i](false);
    }
    DiagnosticLogger.info('NETWORK', 'ApiBridge', 'Hidden ArkWeb navigated off linux.do origin: ' + url);
  }

  markOriginFailed(reason: string): void {
    this.clearOriginReloadInFlight();
    this.originReady = false;
    const waiters: Array<(ok: boolean) => void> = this.originReadyWaiters.slice();
    this.originReadyWaiters = [];
    for (let i = 0; i < waiters.length; i++) {
      waiters[i](false);
    }
    DiagnosticLogger.warn('NETWORK', 'ApiBridge', 'Hidden ArkWeb origin load failed: ' + reason);
  }

  ensureOriginLoaded(): void {
    if (HarmonyLindoWebViewHost.shared().isAsyncBridgeReady() &&
      HarmonyLindoWebViewHost.shared().hasActiveNavigationOrEval()) {
      return;
    }
    if (!this.originReady && this.controller !== null) {
      this.reloadOriginDocument();
    }
  }

  reloadOriginDocument(force: boolean = false, ignoreLoading: boolean = false): void {
    if (HarmonyLindoWebViewHost.shared().isRegistered() &&
      HarmonyLindoWebViewHost.shared().hasActiveNavigationOrEval(ignoreLoading)) {
      // C3/C8: Never hijack the shared single ArkWeb controller while Rust BridgeEngine owns
      // an active verification/login modal, navigation, or in-flight JS evaluation.
      // (`ignoreLoading = true` is passed only from renderer-exit recovery where `loading` was set
      // by `noteRenderExited` itself.)
      return;
    }
    const ctrl: webview.WebviewController | null = this.controller;
    if (ctrl === null) {
      return;
    }
    if (this.originReloadInFlight && !force) {
      return;
    }
    this.clearOriginReloadInFlight();
    this.originReady = false;
    this.originReloadInFlight = true;
    this.originReloadSafetyTimerId = setTimeout(() => {
      this.originReloadSafetyTimerId = -1;
      this.originReloadInFlight = false;
    }, 8000);
    try {
      ctrl.loadUrl(WebBridgeContract.BRIDGE_BOOTSTRAP_URL);
    } catch (err) {
      this.clearOriginReloadInFlight();
      DiagnosticLogger.warn('NETWORK', 'ApiBridge', 'reloadOriginDocument failed: ' + JSON.stringify(err));
    }
  }

  updateCachedCsrf(token: string): void {
    const clean: string = token.trim();
    // 绝不因 CSRF 被清除（如 403/422 过期重置）触发冷却，否则会导致随后 30 秒内所有写操作全部被锁死；
    // CSRF 冷却仅由 `/session/csrf.json` 明确返回 429/503/Challenge 时置位。
    if (clean.length > 0) {
      this.lastCsrfClearAtMs = 0;
    }
    this.cachedCsrf = clean;
  }

  accountOwner(): string {
    return this.csrfOwnerTag;
  }

  matchesAccount(username: string, generation: number): boolean {
    return generation === this.sessionGen && !this.isSigningIn() && this.accountGatePendingWriters === 0 &&
      this.csrfOwnerTag !== 'guest' && username.trim().toLowerCase() === this.csrfOwnerTag.toLowerCase();
  }

  setCsrfOwner(ownerTag: string, confirmedExistingToken: boolean = false): void {
    const clean: string = ownerTag.trim();
    const next: string = (clean.length > 0 && clean !== 'linuxdo_user') ? clean : 'guest';
    if (this.csrfOwnerTag.toLowerCase() !== next.toLowerCase()) {
      // Resolving the name of the already authenticated cold-start session (including when _t rotated in-flight) is not a switch.
      if (this.csrfOwnerTag !== 'guest' || !confirmedExistingToken) {
        this.sessionGen += 1;
        LindoDiscourseClient.cancelAllPending('owner_changed');
      }
      this.csrfOwnerTag = next;
      this.cachedCsrf = '';
      this.lastCsrfClearAtMs = 0;
    } else if (this.csrfOwnerTag !== next) {
      this.csrfOwnerTag = next;
    }
  }

  recordSameSessionRotation(generation: number, oldToken: string, newToken: string): void {
    const prev: string = oldToken.trim();
    const next: string = newToken.trim();
    if (prev.length === 0 || next.length === 0 || prev === next ||
      prev === 'demo_session_token' || next === 'demo_session_token') {
      return;
    }
    this.previousValidTToken = prev;
    this.previousValidTGeneration = generation;
  }

  peekSameSessionRotatedFromToken(expectedGen: number, activeToken: string): string {
    const active: string = activeToken.trim();
    if (active.length === 0 || active === 'demo_session_token') {
      return '';
    }
    const candidate: string = this.previousValidTToken;
    if (
      candidate.length > 0 &&
      candidate !== 'demo_session_token' &&
      this.previousValidTGeneration === expectedGen &&
      candidate !== active
    ) {
      return candidate;
    }
    return '';
  }

  consumeFallbackTToken(expectedGen: number, failedCurrentToken: string): string {
    const candidate: string = this.previousValidTToken;
    const candidateGen: number = this.previousValidTGeneration;
    this.previousValidTToken = '';
    this.previousValidTGeneration = -1;
    if (
      candidate.length > 0 &&
      candidate !== 'demo_session_token' &&
      candidateGen === expectedGen &&
      candidate !== failedCurrentToken.trim() &&
      !this.suspectOrRevokedT.has(candidate)
    ) {
      return candidate;
    }
    return '';
  }

  /**
   * 应用退后台 / 窗口销毁时立即强制将 ArkWeb 内存 Cookie 刷入 SQLite 磁盘并同步最新 `_t`，
   * 彻底消除 ArkWeb 默认 30s 周期刷盘导致冷启读回旧 `_t` 的掉登录窗口。
   */
  flushCookiesOnLifecyclePause(): void {
    if (!this.isSigningIn()) {
      const raw: string = this.readCookies();
      const liveT: string = ArkWebApiBridge.extractCookieValue(raw, '_t');
      if (
        liveT.length > 0 &&
        liveT !== 'demo_session_token' &&
        !this.suspectOrRevokedT.has(liveT) &&
        liveT !== this.lastPersistedRuntimeT
      ) {
        const prevT: string = this.lastPersistedRuntimeT;
        this.persistAuthCookiesToStore(false, prevT).catch(() => {});
        return;
      }
    }
    try {
      webview.WebCookieManager.saveCookieAsync().catch(() => {});
    } catch (_err) {
      // ignore if engine not initialized
    }
  }

  readCookies(): string {
    try {
      return webview.WebCookieManager.fetchCookieSync(WebBridgeContract.LINUX_DO_ORIGIN) ?? '';
    } catch (_err) {
      return '';
    }
  }

  hasAuthCookie(): boolean {
    const raw: string = this.readCookies();
    const token: string = ArkWebApiBridge.extractCookieValue(raw, '_t');
    return token.length > 0;
  }

  getAuthCookiePair(): string {
    const raw: string = this.readCookies();
    const tVal: string = ArkWebApiBridge.extractCookieValue(raw, '_t');
    const sessVal: string = ArkWebApiBridge.extractCookieValue(raw, '_forum_session');
    const parts: string[] = [];
    if (tVal.length > 0) {
      parts.push('_t=' + tVal);
    }
    if (sessVal.length > 0) {
      parts.push('_forum_session=' + sessVal);
    }
    return parts.join('; ');
  }

  async applyAccountCookies(cookieHeader: string, expectedGen: number = this.sessionGen): Promise<boolean> {
    const tVal: string = ArkWebApiBridge.extractCookieValue(cookieHeader, '_t');
    const sessVal: string = ArkWebApiBridge.extractCookieValue(cookieHeader, '_forum_session');
    if (tVal.length === 0) {
      return false;
    }
    return this.runUnderAccountSwitchGate<boolean>(async () => {
      if (this.sessionGen !== expectedGen) {
        return false;
      }
      this.sessionGen += 1;
      this.abortAllPending('switch_account');
      this.cachedCsrf = '';
      this.lastCsrfClearAtMs = 0;
      this.csrfOwnerTag = 'guest';
      this.lastPersistedRuntimeT = '';
      this.previousValidTToken = '';
      this.previousValidTGeneration = -1;
      this.coldStartFallbackCookiePair = '';
      this.passiveMissKey = '';
      this.passiveMissAtMs = 0;
      this.suspectOrRevokedT.clear();
      const preSwitchRawCookies: string = this.readCookies();
      const preservedCfClearance: string = ArkWebApiBridge.extractCookieValue(preSwitchRawCookies, 'cf_clearance');
      const keepCfClearance: boolean = preservedCfClearance.length > 0 && !this.isClearanceHardChallenged(preservedCfClearance);
      const preservedCfBm: string = ArkWebApiBridge.extractCookieValue(preSwitchRawCookies, '__cf_bm');
      this.clearChallengedClearances();
      this.bgChallengeTracker.reset();
      NetworkPolicyEngine.clearCfBlock();
      NetworkPolicyEngine.clearMediaCooldown();
      NetworkPolicyEngine.resetReadRecoveryCanary();
      NetworkPolicyEngine.resetReadingSyncChallengeState();
      this.postVerifyBgQuietUntilMs = 0;
      this.lastForegroundFinishedAtMs = 0;
      try {
        webview.WebCookieManager.clearAllCookiesSync();
        await this.clearSubdomainCookies();
        try {
          webview.WebStorage.deleteAllData();
        } catch (_storageErr) {
          // ignore
        }
        if (this.controller !== null) {
          try {
            this.controller.removeCache(true);
          } catch (_cacheErr) {
            // ignore
          }
        }
        if (keepCfClearance) {
          try {
            HarmonyLindoWebViewHost.safeConfigCookieSync(
              WebBridgeContract.LINUX_DO_ORIGIN,
              'cf_clearance=' + preservedCfClearance + '; Domain=.linux.do; Path=/; Secure; HttpOnly; SameSite=None',
              false,
              true
            );
          } catch (_cfErr) {
            // ignore
          }
        }
        if (preservedCfBm.length > 0) {
          try {
            HarmonyLindoWebViewHost.safeConfigCookieSync(
              WebBridgeContract.LINUX_DO_ORIGIN,
              '__cf_bm=' + preservedCfBm + '; Domain=.linux.do; Path=/; Secure; HttpOnly; SameSite=None',
              false,
              true
            );
          } catch (_bmErr) {
            // ignore
          }
        }
        HarmonyLindoWebViewHost.safeConfigCookieSync(
          WebBridgeContract.LINUX_DO_ORIGIN,
          '_t=' + tVal + ArkWebApiBridge.COOKIE_MAX_AGE_ATTR,
          false,
          true
        );
        if (sessVal.length > 0) {
          HarmonyLindoWebViewHost.safeConfigCookieSync(
            WebBridgeContract.LINUX_DO_ORIGIN,
            '_forum_session=' + sessVal + '; Path=/; Secure; HttpOnly; SameSite=Lax',
            false,
            true
          );
        }
        try {
          await this.saveCookieAsyncBounded();
        } catch (_flushErr) {
          // ignore
        }
        // Post-swap `_t` Cookie 强一致性断言（对齐 Android MainActivity.kt:4618-4619）
        let observedT: string = ArkWebApiBridge.extractCookieValue(this.readCookies(), '_t');
        if (observedT !== tVal) {
          HarmonyLindoWebViewHost.safeConfigCookieSync(
            WebBridgeContract.LINUX_DO_ORIGIN,
            '_t=' + tVal + ArkWebApiBridge.COOKIE_MAX_AGE_ATTR,
            false,
            true
          );
          try {
            await this.saveCookieAsyncBounded();
          } catch (_retryFlushErr) {
            // ignore
          }
          observedT = ArkWebApiBridge.extractCookieValue(this.readCookies(), '_t');
          if (observedT !== tVal) {
            DiagnosticLogger.error('AUTH', 'ApiBridge', 'Account cookie replacement assertion failed (_t mismatch)');
            return false;
          }
        }
        await SessionStore.saveSessionCookies(
          sessVal.length > 0 ? ('_t=' + tVal + '; _forum_session=' + sessVal) : ('_t=' + tVal)
        );
        this.lastPersistedRuntimeT = tVal;
        this.reloadOriginDocument(true);
        return true;
      } catch (err) {
        DiagnosticLogger.warn('AUTH', 'ApiBridge', 'applyAccountCookies failed: ' + JSON.stringify(err));
        return false;
      }
    }).catch(() => false);
  }

  // The writer drains old readers before OTP can replace the browser cookies. Only
  // these two requests may run inside it, without re-entering the account read gate.
  async runOtpHandoff<T>(exchange: (previous: string) => Promise<T>, confirmedOwner: (value: T) => string): Promise<T> {
    const generation = this.sessionGen;
    return this.runUnderAccountSwitchGate<T>(async () => {
      if (generation !== this.sessionGen || this.isSigningIn()) {
        throw new Error('login_superseded');
      }
      const previous = this.getAuthCookiePair();
      const owner = this.csrfOwnerTag;
      const previousToken = ArkWebApiBridge.extractCookieValue(previous, '_t');
      if (owner !== 'guest' && previousToken.length === 0) {
        throw new Error('login_snapshot_unavailable');
      }
      this.beginLogin(this);
      this.sessionGen++;
      this.cachedCsrf = '';
      this.csrfOwnerTag = 'guest';
      let committed = false;
      let saving = false;
      try {
        const result = await exchange(previous);
        const next = confirmedOwner(result);
        if (next.length > 0) {
          const token = ArkWebApiBridge.extractCookieValue(this.readCookies(), '_t');
          if (!token || token === 'demo_session_token' || (token === previousToken && owner !== 'guest' &&
            owner.toLowerCase() !== next.toLowerCase())) {
            throw new Error('login_token_mismatch');
          }
          this.setCsrfOwner(next);
          saving = true;
          await this.persistAuthCookiesToStore(true);
          if (SessionStore.isSessionRestoreIncomplete() || this.lastPersistedRuntimeT !== token ||
            token !== ArkWebApiBridge.extractCookieValue(this.readCookies(), '_t')) {
            throw new Error('login_persistence_failed');
          }
          committed = true;
        }
        return result;
      } finally {
        try {
          if (!committed) {
            this.cachedCsrf = '';
            this.csrfOwnerTag = 'guest';
            this.sessionGen++;
            for (let attempt = 0; attempt < 2 && !this.loginCookiesMatch(previous); attempt++) {
              this.restorePreviousLogin(previous);
              await this.flushCookiesAsync();
            }
            if (saving) {
              await SessionStore.saveSessionCookies(previous);
            }
            if (!this.loginCookiesMatch(previous)) {
              throw new Error('login_rollback_failed');
            }
            this.lastPersistedRuntimeT = previousToken;
            this.csrfOwnerTag = owner;
            HarmonyLindoWebViewHost.shared().syncHostSessionAuth(
              owner !== 'guest' && previousToken.length > 0,
              owner !== 'guest' ? owner : '',
              0,
              this.sessionGen,
              this.readCookies()
            );
          }
        } finally {
          this.endLogin(this);
        }
      }
    });
  }

  private loginCookiesMatch(previous: string): boolean {
    const raw = this.readCookies();
    for (const name of ['_t', '_forum_session']) {
      const expected = ArkWebApiBridge.extractCookieValue(previous, name);
      const values = ArkWebApiBridge.extractAllCookieValues(raw, name);
      if ((expected.length > 0 && values.length === 0) || values.some((value: string) => value !== expected)) {
        return false;
      }
    }
    return true;
  }

  private restorePreviousLogin(previous: string): void {
    const origin = WebBridgeContract.LINUX_DO_ORIGIN;
    // The API 11 overload supports replacing HttpOnly cookies when the
    // attribute is present in both the expiration and the replacement.
    for (const name of ['_forum_session', '_t']) {
      const expire = name + '=; Path=/; Secure; HttpOnly; Max-Age=0';
      const specs: string[] = [expire, expire + '; Domain=.linux.do'];
      const value = ArkWebApiBridge.extractCookieValue(previous, name);
      if (value.length > 0) {
        const attrs = name === '_t' ? ArkWebApiBridge.COOKIE_MAX_AGE_ATTR : '; Path=/; Secure; HttpOnly; SameSite=Lax';
        specs.push(name + '=' + value + attrs);
      }
      for (const spec of specs) {
        try {
          HarmonyLindoWebViewHost.safeConfigCookieSync(origin, spec, false);
        } catch (_) {
          // Continue restoring the other variants. The caller verifies the whole jar.
          DiagnosticLogger.warn('AUTH', 'OtpExchange', 'Could not restore a browser cookie variant');
        }
      }
    }
  }

  async executeOtpRequest(otp: string = '', headers?: Map<string, string>): Promise<BridgeHttpResponse> {
    if (!this.accountGateWriterActive || !this.loginOwners.has(this)) {
      return this.staleSessionResponse();
    }
    const otpGen: number = this.sessionGen;
    const read = otp.length === 0;
    const method = read ? 'GET' : 'POST';
    const url = WebBridgeContract.LINUX_DO_ORIGIN + (read ? '/session/current.json' : '/session/otp/' + encodeURIComponent(otp));
    const key = read ? challengeReadKey(otpGen, method, url) : '';
    if (NetworkPolicyEngine.getServerRateLimitRemainingMs() > 0 || (read && NetworkPolicyEngine.isPausedChallengeRead(key))) {
      return new BridgeHttpResponse(429, '请求较频繁，请稍后再试');
    }
    if (!await HarmonyLindoWebViewHost.shared().awaitAsyncBridgeReady(1500)) {
      return new BridgeHttpResponse(
        0,
        '[BRIDGE_DIAG:native_unavailable] 核心网络组件未就绪，请重启应用后重试',
        '',
        '',
        '',
        '',
        '',
        '',
        'local',
        false
      );
    }
    if (!this.accountGateWriterActive || !this.loginOwners.has(this) || otpGen !== this.sessionGen) {
      return this.staleSessionResponse();
    }
    return this.executeHttpViaRustBridgeEngine(
      url,
      method,
      headers,
      '',
      false,
      WebBridgeContract.LINUX_DO_ORIGIN + '/',
      otpGen
    );
  }

  async persistAuthCookiesToStore(
    confirmedOtp: boolean = false,
    rotatedFromToken: string = '',
    expectedGen: number = -1
  ): Promise<void> {
    if (this.loginOwners.has(this) && !confirmedOtp) {
      return;
    }
    const enqueuedGen: number = expectedGen >= 0 ? expectedGen : this.sessionGen;
    const runPersist = async (): Promise<void> => {
      if (!confirmedOtp && (this.isSigningIn() || this.accountGateWriterActive || this.accountGatePendingWriters > 0)) {
        return;
      }
      if (enqueuedGen !== this.sessionGen) {
        return;
      }
      const owner: string = this.csrfOwnerTag;
      const gen: number = this.sessionGen;
      const raw: string = this.readCookies();
      const tVal: string = ArkWebApiBridge.extractCookieValue(raw, '_t');
      const sessVal: string = ArkWebApiBridge.extractCookieValue(raw, '_forum_session');
      const parts: string[] = [];
      if (tVal.length > 0 && tVal !== 'demo_session_token') {
        parts.push('_t=' + tVal);
      }
      if (sessVal.length > 0) {
        parts.push('_forum_session=' + sessVal);
      }
      const pair: string = parts.join('; ');
      if (pair.length > 0 && tVal.length > 0 && tVal !== 'demo_session_token') {
        if (!confirmedOtp && (this.suspectOrRevokedT.has(tVal) || gen !== this.sessionGen ||
          this.accountGateWriterActive || this.accountGatePendingWriters > 0)) {
          return;
        }
        if (enqueuedGen !== this.sessionGen) {
          return;
        }
        this.coldStartFallbackCookiePair = '';
        await SessionStore.saveSessionCookies(pair);
        if (gen !== this.sessionGen ||
          (owner !== 'guest' && this.csrfOwnerTag !== 'guest' && owner.toLowerCase() !== this.csrfOwnerTag.toLowerCase()) ||
          tVal !== ArkWebApiBridge.extractCookieValue(this.readCookies(), '_t')) {
          return;
        }
        this.lastPersistedRuntimeT = tVal;
        if (!confirmedOtp && (this.isSigningIn() || this.accountGateWriterActive || this.accountGatePendingWriters > 0)) {
          return;
        }
        const effectiveOwner: string = this.csrfOwnerTag !== 'guest' ? this.csrfOwnerTag : owner;
        if (effectiveOwner !== 'guest') {
          await SessionStore.refreshSavedAccountCookiesIfPresent(effectiveOwner, pair).catch(() => {
            DiagnosticLogger.warn('AUTH', 'ApiBridge', 'Could not persist refreshed account');
          });
        } else if (rotatedFromToken.trim().length > 0) {
          await SessionStore.refreshSavedAccountCookiesMatchingOldT(
            rotatedFromToken.trim(),
            pair,
            SessionStore.loadLastUsername()
          ).catch(() => {});
        }
      }
      try {
        await this.saveCookieAsyncBounded();
      } catch (_err) {
        // ignore flush error
      }
    };
    // Always serialize on `persistCookieChain` (including `confirmedOtp === true`) so an older
    // in-flight non-OTP `saveSessionCookies` can never finish after login and overwrite the new pair.
    const chained: Promise<void> = this.persistCookieChain.then(runPersist, runPersist);
    this.persistCookieChain = chained.catch(() => {
      // keep chain alive
    });
    return chained;
  }

  /**
   * Serializes a session cookie persist on `persistCookieChain` with execution-time generation
   * and owner re-validation right before writing HUKS, preventing late push events or restore
   * callbacks from bypassing the persist chain and clobbering a newer account session.
   */
  persistVerifiedSessionCookiesSerialized(
    rawCookies: string,
    expectedGen: number,
    expectedOwner: string,
    refreshSavedUsername: string = ''
  ): Promise<boolean> {
    const cleanCookies: string = rawCookies.trim();
    const cleanOwner: string = expectedOwner.trim();
    if (cleanCookies.length === 0 || cleanOwner.length === 0 || cleanOwner === 'guest') {
      return Promise.resolve(false);
    }
    const runPersist = async (): Promise<boolean> => {
      if (this.isSigningIn() || this.accountGateWriterActive || this.accountGatePendingWriters > 0) {
        return false;
      }
      if (expectedGen !== this.sessionGen) {
        return false;
      }
      const liveOwner: string = this.csrfOwnerTag.trim();
      if (liveOwner.length === 0 || liveOwner === 'guest' || liveOwner.toLowerCase() !== cleanOwner.toLowerCase()) {
        return false;
      }
      await SessionStore.saveSessionCookies(cleanCookies);
      if (expectedGen !== this.sessionGen || this.csrfOwnerTag.trim().toLowerCase() !== cleanOwner.toLowerCase()) {
        return false;
      }
      const refreshUser: string = refreshSavedUsername.trim();
      if (refreshUser.length > 0 && refreshUser !== 'linuxdo_user') {
        await SessionStore.refreshSavedAccountCookiesIfPresent(refreshUser, cleanCookies).catch(() => {
          // ignore
        });
      }
      return true;
    };
    const chained: Promise<boolean> = this.persistCookieChain.then(runPersist, runPersist);
    this.persistCookieChain = chained.then(() => undefined, () => undefined);
    return chained;
  }

  async restoreAuthCookiesFromStore(missingOnly: boolean = false): Promise<boolean> {
    const generation = this.sessionGen;
    const owner = this.csrfOwnerTag;
    if (this.isSigningIn() || this.accountGatePendingWriters > 0) {
      return false;
    }
    let liveCookies: string = this.readCookies();
    let liveTValues: string[] = ArkWebApiBridge.extractAllCookieValues(liveCookies, '_t')
      .filter((v: string): boolean => v.length > 0 && v !== 'demo_session_token');
    let liveT: string = liveTValues.length > 0 ? liveTValues[liveTValues.length - 1] : '';
    // v1.1.64: 当已登录状态下单次 fetchCookieSync 未读到 _t 时，短暂等待 120ms 重读一次，防止服务端刚轮换写入新 _t 瞬间的空读把新票据误覆盖回旧快照
    if (liveT.length === 0 && this.csrfOwnerTag !== 'guest' && !this.isSigningIn()) {
      await new Promise<void>((resolve: () => void) => {
        setTimeout(() => resolve(), 120);
      });
      if (generation !== this.sessionGen || owner !== this.csrfOwnerTag || this.isSigningIn() ||
        this.accountGatePendingWriters > 0) {
        return false;
      }
      liveCookies = this.readCookies();
      liveTValues = ArkWebApiBridge.extractAllCookieValues(liveCookies, '_t')
        .filter((v: string): boolean => v.length > 0 && v !== 'demo_session_token');
      liveT = liveTValues.length > 0 ? liveTValues[liveTValues.length - 1] : '';
    }
    if (missingOnly && liveT.length > 0) {
      return false;
    }
    // v1.1.64 (`4c08746`): 检测到多条重复 _t（如旧 Domain=.linux.do 与新轮换 Host-Only linux.do 并存）时，折叠清除重复并仅保留唯一胜出 Host-Only _t
    if (liveTValues.length > 1 && !this.suspectOrRevokedT.has(liveT)) {
      const variantTags: string = liveTValues.map((v: string): string => DiagnosticLogger.secretTag('t', v)).join(',');
      DiagnosticLogger.warn(
        'AUTH',
        'CookieSweep',
        'Collapsed ' + liveTValues.length.toString() + ' duplicate _t variants in ArkWeb CookieManager (variants=[' +
          variantTags + '], winner=' + DiagnosticLogger.secretTag('t', liveT) + ')'
      );
      try {
        const expireDuplicateSpecs: string[] = [
          '_t=; Path=/; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT',
          '_t=; Path=/; Secure; HttpOnly; SameSite=Lax; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT',
          '_t=; Domain=.linux.do; Path=/; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT',
          '_t=; Domain=.linux.do; Path=/; Secure; HttpOnly; SameSite=Lax; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT'
        ];
        for (let i = 0; i < expireDuplicateSpecs.length; i++) {
          HarmonyLindoWebViewHost.safeConfigCookieSync(WebBridgeContract.LINUX_DO_ORIGIN, expireDuplicateSpecs[i], false, true);
        }
        HarmonyLindoWebViewHost.safeConfigCookieSync(
          WebBridgeContract.LINUX_DO_ORIGIN,
          '_t=' + liveT + ArkWebApiBridge.COOKIE_MAX_AGE_ATTR,
          false,
          true
        );
      } catch (_sweepErr) {
        // ignore
      }
    }
    if (liveT.length > 0) {
      if (this.suspectOrRevokedT.has(liveT)) {
        return false;
      }
      // 冷启动尚未经 /session/current.json 验活前，若 SessionStore 持有与 ArkWeb SQLite 不同的有效 `_t`，
      // 先保留为冷启救援候选而不盲目覆盖（防止上次进程在 ArkWeb 30s 未刷盘窗口被杀导致旧 SQLite `_t` 冲掉 SessionStore 新票据）。
      if (this.csrfOwnerTag === 'guest') {
        const storedPair: string = await SessionStore.loadSessionCookies();
        const storedT: string = ArkWebApiBridge.extractCookieValue(storedPair, '_t');
        if (storedT.length > 0 && storedT !== 'demo_session_token' && storedT !== liveT && !this.suspectOrRevokedT.has(storedT)) {
          this.coldStartFallbackCookiePair = storedPair;
          this.lastPersistedRuntimeT = liveT;
          DiagnosticLogger.info(
            'AUTH',
            'ApiBridge',
            'Live ArkWeb session cookie active; preserved distinct SessionStore backup until /session/current.json confirms'
          );
          return generation === this.sessionGen && owner === this.csrfOwnerTag && !this.isSigningIn();
        }
      }
      // 浏览器实时会话优先，同步回存到安全存储而不反向覆盖。
      await this.persistAuthCookiesToStore();
      DiagnosticLogger.info('AUTH', 'ApiBridge', 'Live ArkWeb session cookie active; synced to SessionStore');
      return generation === this.sessionGen && owner === this.csrfOwnerTag && !this.isSigningIn();
    }
    // Never hold the account gate over a potentially slow vault read.
    const saved: string = await SessionStore.loadSessionCookies();
    if (saved.length === 0) {
      return false;
    }
    return this.runUnderAccountSwitchGate<boolean>(async () => {
      if (generation !== this.sessionGen || owner !== this.csrfOwnerTag || this.isSigningIn()) {
        return false;
      }
      // A failed browser read is not evidence of a missing cookie.
      const latest = webview.WebCookieManager.fetchCookieSync(WebBridgeContract.LINUX_DO_ORIGIN) ?? '';
      if (ArkWebApiBridge.extractCookieValue(latest, '_t').length > 0) {
        return false;
      }
      const restored = await this.reseedSessionCookies(saved, ArkWebApiBridge.extractCookieValue(latest, '_forum_session'));
      return restored && generation === this.sessionGen && owner === this.csrfOwnerTag && !this.isSigningIn() &&
        ArkWebApiBridge.extractCookieValue(this.readCookies(), '_t') === ArkWebApiBridge.extractCookieValue(saved, '_t');
    }).catch(() => false);
  }

  private async reseedSessionCookies(saved: string, liveSess: string): Promise<boolean> {
    const tVal: string = ArkWebApiBridge.extractCookieValue(saved, '_t');
    const sessVal: string = ArkWebApiBridge.extractCookieValue(saved, '_forum_session');
    if (tVal.length === 0 || this.suspectOrRevokedT.has(tVal)) {
      return false;
    }
    try {
      HarmonyLindoWebViewHost.safeConfigCookieSync(
        WebBridgeContract.LINUX_DO_ORIGIN,
        '_t=' + tVal + ArkWebApiBridge.COOKIE_MAX_AGE_ATTR,
        false,
        true
      );
      let restoredFs: boolean = false;
      if (sessVal.length > 0 && liveSess.length === 0) {
        HarmonyLindoWebViewHost.safeConfigCookieSync(
          WebBridgeContract.LINUX_DO_ORIGIN,
          '_forum_session=' + sessVal + '; Path=/; Secure; HttpOnly; SameSite=Lax',
          false,
          true
        );
        restoredFs = true;
      }
      try {
        await this.saveCookieAsyncBounded();
      } catch (_flushErr) {
        // ignore
      }
      DiagnosticLogger.info(
        'AUTH',
        'CookieReseed',
        'Restored missing _t into ArkWeb CookieManager (t=' + DiagnosticLogger.secretTag('t', tVal) +
          ', fsRestored=' + (restoredFs ? 'true' : 'false') + ', hadLiveFs=' + (liveSess.length > 0 ? 'true' : 'false') + ')'
      );
      return true;
    } catch (err) {
      DiagnosticLogger.warn('AUTH', 'ApiBridge', 'Restore cookies failed: ' + JSON.stringify(err));
      return false;
    }
  }

  /**
   * 仅当浏览器 `_t` 真正缺失且已从 SessionStore 成功回填时返回 `true`（对齐 Android `canRecoverMissingBrowserSession`），
   * 避免话题真实被删时连续触发两次 404 请求。
   */
  async tryHealMissingSessionCookie(): Promise<boolean> {
    if (this.isSigningIn()) {
      return false;
    }
    const beforeT: string = ArkWebApiBridge.extractCookieValue(this.readCookies(), '_t');
    if (beforeT.length > 0) {
      return false;
    }
    const generation = this.sessionGen;
    const ok: boolean = await this.restoreAuthCookiesFromStore(true);
    if (!ok || generation !== this.sessionGen || this.isSigningIn() || this.accountGatePendingWriters > 0) {
      return false;
    }
    const afterT: string = ArkWebApiBridge.extractCookieValue(this.readCookies(), '_t');
    return afterT.length > 0 && afterT !== beforeT;
  }

  async clearAllSessionData(
    expectedGen: number = this.sessionGen,
    expired: boolean = false,
    authoritativeCoreExpiry: boolean = false
  ): Promise<boolean> {
    return this.runUnderAccountSwitchGate<boolean>(async () => {
      const currentToken = ArkWebApiBridge.extractCookieValue(this.readCookies(), '_t');
      if (this.sessionGen !== expectedGen) {
        return false;
      }
      if (expired) {
        if (this.isSigningIn() || this.isVerifying()) {
          return false;
        }
        if (!authoritativeCoreExpiry &&
          ((currentToken.length > 0 && !this.suspectOrRevokedT.has(currentToken)) ||
            (currentToken.length === 0 && this.suspectOrRevokedT.size === 0))) {
          return false;
        }
      }
      const preLogoutRawCookies: string = this.readCookies();
      const preservedCfClearance: string = ArkWebApiBridge.extractCookieValue(preLogoutRawCookies, 'cf_clearance');
      const keepCfClearance: boolean =
        preservedCfClearance.length > 0 && !this.isClearanceHardChallenged(preservedCfClearance);
      const preservedCfBm: string = ArkWebApiBridge.extractCookieValue(preLogoutRawCookies, '__cf_bm');
      this.sessionGen += 1;
      this.abortAllPending('logout');
      this.cachedCsrf = '';
      this.lastCsrfClearAtMs = 0;
      this.csrfOwnerTag = 'guest';
      this.lastPersistedRuntimeT = '';
      this.clearChallengedClearances();
      this.bgChallengeTracker.reset();
      NetworkPolicyEngine.clearCfBlock();
      NetworkPolicyEngine.clearMediaCooldown();
      NetworkPolicyEngine.resetReadRecoveryCanary();
      this.postVerifyBgQuietUntilMs = 0;
      this.lastForegroundFinishedAtMs = 0;
      try {
        webview.WebCookieManager.clearAllCookiesSync();
        await this.clearSubdomainCookies();
        try {
          webview.WebStorage.deleteAllData();
        } catch (_storageErr) {
          // ignore
        }
        if (this.controller !== null) {
          try {
            this.controller.removeCache(true);
          } catch (_cacheErr) {
            // ignore
          }
        }
        if (keepCfClearance) {
          try {
            HarmonyLindoWebViewHost.safeConfigCookieSync(
              WebBridgeContract.LINUX_DO_ORIGIN,
              'cf_clearance=' + preservedCfClearance + '; Domain=.linux.do; Path=/; Secure; HttpOnly; SameSite=None',
              false,
              true
            );
          } catch (_cfErr) {
            // ignore
          }
        }
        if (preservedCfBm.length > 0) {
          try {
            HarmonyLindoWebViewHost.safeConfigCookieSync(
              WebBridgeContract.LINUX_DO_ORIGIN,
              '__cf_bm=' + preservedCfBm + '; Domain=.linux.do; Path=/; Secure; HttpOnly; SameSite=None',
              false,
              true
            );
          } catch (_bmErr) {
            // ignore
          }
        }
        await this.saveCookieAsyncBounded();
      } catch (_err) {
        // ignore
      }
      await SessionStore.clearSessionCookies();
      this.reloadOriginDocument(true);
      return true;
    }).catch(() => false);
  }

  /**
   * 当 `/session/current.json` 在冷启动或刚发生同会话轮换后返回 401/404 时，尝试使用独立持久化的新/前驱 `_t` 单次自愈：
   * 1) 冷启动保留的 `coldStartFallbackCookiePair`（`SessionStore` 中不同于未刷盘 SQLite 的票据）；
   * 2) 同代 `consumeFallbackTToken`（刚刚轮换前仍有效的 `_t`）；
   * 3) 当前最近登录用户名在 `SavedAccounts`（`AssetStore`）中保存且不同于 `failedToken` 的票据。
   */
  async tryRecoverSessionWithFallbackCookie(
    expectedGen: number,
    failedToken: string,
    preferredUsername: string = ''
  ): Promise<boolean> {
    if (this.isSigningIn() || this.accountGatePendingWriters > 0 || expectedGen !== this.sessionGen) {
      return false;
    }
    const cleanFailed: string = failedToken.trim();
    let candidatePair: string = '';

    if (this.coldStartFallbackCookiePair.length > 0) {
      const fbT: string = ArkWebApiBridge.extractCookieValue(this.coldStartFallbackCookiePair, '_t');
      const pair: string = this.coldStartFallbackCookiePair;
      this.coldStartFallbackCookiePair = '';
      if (fbT.length > 0 && fbT !== cleanFailed && !this.suspectOrRevokedT.has(fbT)) {
        candidatePair = pair;
      }
    }

    if (candidatePair.length === 0) {
      const rotatedFallbackT: string = this.consumeFallbackTToken(expectedGen, cleanFailed);
      if (rotatedFallbackT.length > 0) {
        const curFs: string = ArkWebApiBridge.extractCookieValue(this.readCookies(), '_forum_session');
        candidatePair = curFs.length > 0
          ? ('_t=' + rotatedFallbackT + '; _forum_session=' + curFs)
          : ('_t=' + rotatedFallbackT);
      }
    }

    if (candidatePair.length === 0 && preferredUsername.trim().length > 0) {
      try {
        const accounts = await SessionStore.loadSavedAccounts();
        const targetLower: string = preferredUsername.trim().toLowerCase();
        for (let i = 0; i < accounts.length; i++) {
          if (accounts[i].username.toLowerCase() === targetLower && !accounts[i].needsLogin && accounts[i].cookies.length > 0) {
            const accT: string = ArkWebApiBridge.extractCookieValue(accounts[i].cookies, '_t');
            if (accT.length > 0 && accT !== cleanFailed && !this.suspectOrRevokedT.has(accT)) {
              candidatePair = accounts[i].cookies;
            }
            break;
          }
        }
      } catch (_err) {
        // ignore vault read failure
      }
    }

    if (candidatePair.length === 0) {
      return false;
    }
    const targetT: string = ArkWebApiBridge.extractCookieValue(candidatePair, '_t');
    if (targetT.length === 0 || targetT === cleanFailed || this.suspectOrRevokedT.has(targetT)) {
      return false;
    }

    return this.runUnderAccountSwitchGate<boolean>(async () => {
      if (expectedGen !== this.sessionGen || this.isSigningIn()) {
        return false;
      }
      if (cleanFailed.length > 0) {
        this.suspectOrRevokedT.add(cleanFailed);
      }
      const expireSpecs: string[] = [
        '_t=; Path=/; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT',
        '_t=; Path=/; Secure; HttpOnly; SameSite=Lax; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT',
        '_t=; Domain=.linux.do; Path=/; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT',
        '_t=; Domain=.linux.do; Path=/; Secure; HttpOnly; SameSite=Lax; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT'
      ];
      for (let i = 0; i < expireSpecs.length; i++) {
        try {
          HarmonyLindoWebViewHost.safeConfigCookieSync(WebBridgeContract.LINUX_DO_ORIGIN, expireSpecs[i], false, true);
        } catch (_e) {
          // ignore
        }
      }
      const liveSess: string = ArkWebApiBridge.extractCookieValue(this.readCookies(), '_forum_session');
      const ok: boolean = await this.reseedSessionCookies(candidatePair, liveSess);
      const rescued: boolean = ok && ArkWebApiBridge.extractCookieValue(this.readCookies(), '_t') === targetT;
      if (rescued) {
        this.lastPersistedRuntimeT = targetT;
        const syncOwner: string = preferredUsername.trim().length > 0
          ? preferredUsername.trim()
          : (this.csrfOwnerTag !== 'guest' ? this.csrfOwnerTag : '');
        HarmonyLindoWebViewHost.shared().syncHostSessionAuth(
          true,
          syncOwner,
          0,
          this.sessionGen,
          this.readCookies()
        );
        DiagnosticLogger.info(
          'AUTH',
          'SessionRescue',
          'Reseeded fallback session token after stale _t 404 (failed=' +
            DiagnosticLogger.secretTag('t', cleanFailed) + ' -> rescue=' + DiagnosticLogger.secretTag('t', targetT) + ')'
        );
      }
      return rescued;
    }).catch(() => false);
  }

  /**
   * 仅清理登录态 Cookie（用于已登录状态下添加第 2 个账号，或未登录态进入网页登录前清理残留失效 `_t`，保留 cf_clearance）。
   */
  async clearAuthCookiesOnlyForAddAccount(): Promise<boolean> {
    const expectedGen: number = this.sessionGen;
    return this.runUnderAccountSwitchGate<boolean>(async () => {
      if (this.sessionGen !== expectedGen) {
        return false;
      }
      this.sessionGen += 1;
      this.abortAllPending('add_account');
      this.cachedCsrf = '';
      this.lastCsrfClearAtMs = 0;
      this.csrfOwnerTag = 'guest';
      this.lastPersistedRuntimeT = '';
      try {
        const expireSpecs: string[] = [
          '_rt=; Path=/; Max-Age=0; Secure; HttpOnly',
          'authentication_data=; Path=/; Max-Age=0; Secure; HttpOnly',
          '_t=; Path=/; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT',
          '_t=; Path=/; Secure; HttpOnly; SameSite=Lax; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT',
          '_forum_session=; Path=/; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT',
          '_forum_session=; Path=/; Secure; HttpOnly; SameSite=Lax; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT'
        ];
        for (let i = 0; i < expireSpecs.length; i++) {
          HarmonyLindoWebViewHost.safeConfigCookieSync(WebBridgeContract.LINUX_DO_ORIGIN, expireSpecs[i], false, true);
        }
        await this.clearSubdomainCookies();
        await this.saveCookieAsyncBounded();
        return !this.hasAuthCookie();
      } catch (_err) {
        return false;
      }
    }).catch(() => false);
  }

  async waitForOriginReady(timeoutMs: number = 8000): Promise<boolean> {
    if (this.originReady && this.controller !== null) {
      return true;
    }
    return new Promise<boolean>((resolve: (ok: boolean) => void) => {
      let settled: boolean = false;
      const waiter = (ok: boolean): void => {
        if (!settled) {
          settled = true;
          clearTimeout(timerId);
          resolve(ok);
        }
      };
      const timerId: number = setTimeout(() => {
        if (!settled) {
          settled = true;
          const idx: number = this.originReadyWaiters.indexOf(waiter);
          if (idx >= 0) {
            this.originReadyWaiters.splice(idx, 1);
          }
          resolve(this.originReady && this.controller !== null);
        }
      }, timeoutMs);
      this.originReadyWaiters.push(waiter);
    });
  }

  isWithinPostForegroundQuietWindow(nowMs: number = Date.now()): boolean {
    if (this.inFlightForegroundCount > 0) {
      return true;
    }
    return this.lastForegroundFinishedAtMs > 0 &&
      (nowMs - this.lastForegroundFinishedAtMs) >= 0 &&
      (nowMs - this.lastForegroundFinishedAtMs) < ArkWebApiBridge.POST_FOREGROUND_BG_GATE_MS;
  }

  private staleSessionResponse(): BridgeHttpResponse {
    return new BridgeHttpResponse(
      0,
      '[BRIDGE_DIAG:account_changed] 账号已切换，请在原账号中确认操作',
      '',
      '',
      '',
      '',
      '',
      '',
      'session_changed',
      true
    );
  }

  static isActiveSessionInvalidationProbe(sessionCheck?: string): boolean {
    return sessionCheck === 'auth-denial' || sessionCheck === 'confirm' || sessionCheck === 'fallback';
  }

  private static parseFormUrlEncoded(raw: string): Record<string, string> {
    const out: Record<string, string> = {};
    if (!raw || raw.trim().length === 0) {
      return out;
    }
    const arrayKeyCounts: Map<string, number> = new Map();
    const parts: string[] = raw.split('&');
    for (let i = 0; i < parts.length; i++) {
      const part: string = parts[i];
      if (part.length === 0) {
        continue;
      }
      const eq: number = part.indexOf('=');
      const rawKey: string = eq >= 0 ? part.slice(0, eq) : part;
      const rawVal: string = eq >= 0 ? part.slice(eq + 1) : '';
      let k: string = rawKey;
      let v: string = rawVal;
      try {
        k = decodeURIComponent(rawKey.replace(/\+/g, ' '));
      } catch (_e) {
        k = rawKey;
      }
      try {
        v = decodeURIComponent(rawVal.replace(/\+/g, ' '));
      } catch (_e) {
        v = rawVal;
      }
      if (k.length === 0) {
        continue;
      }
      // C7: Preserve multi-value Rails array fields (e.g. `options[]=a&options[]=b`, `tags[]=x&tags[]=y`)
      // as indexed keys (`options[0]`, `options[1]`) which Rust `BridgeEngine` expands back to repeated `[]`.
      if (k.endsWith('[]')) {
        const base: string = k.slice(0, k.length - 2);
        const idx: number = arrayKeyCounts.get(base) ?? 0;
        arrayKeyCounts.set(base, idx + 1);
        out[base + '[' + idx.toString() + ']'] = v;
      } else {
        out[k] = v;
      }
    }
    return out;
  }

  private async executeHttpViaRustBridgeEngine(
    url: string,
    method: string,
    rawHeaders?: Map<string, string>,
    formBody: string = '',
    isBackground: boolean = false,
    referer: string = 'https://linux.do/',
    requestGen: number = this.sessionGen,
    options?: DispatchOptions
  ): Promise<BridgeHttpResponse> {
    if (requestGen !== this.sessionGen || (options?.allowDispatch !== undefined && !options.allowDispatch())) {
      return this.staleSessionResponse();
    }
    const upperMethod: string = method.toUpperCase();
    const isRead: boolean = upperMethod === 'GET' || upperMethod === 'HEAD';
    const isSilentTiming: boolean = url.includes('/topics/timings');
    const routeTicket: string = EchGatewayBridge.getRouteTicket();
    const dispatchedCookies: string = this.readCookies();
    const dispatchedCf: string = ArkWebApiBridge.extractCookieValue(dispatchedCookies, 'cf_clearance');
    const dispatchedT: string = ArkWebApiBridge.extractCookieValue(dispatchedCookies, '_t');
    const dispatchedVerifyPassSeq: number = this.verifyPassedSeq;
    const dispatchedRateLimitEpoch: number = NetworkPolicyEngine.getRateLimitEpoch();
    const isEffectiveBg: boolean = isBackground || isPassiveBackgroundPollUrl(upperMethod, url);
    const isTelemetryPoll: boolean = isSilentTiming || url.includes('/message-bus/');
    const readKey: string = isRead ? challengeReadKey(requestGen, upperMethod, url) : '';
    const manualChallengeRetry: boolean = !isEffectiveBg &&
      ((rawHeaders !== undefined && rawHeaders.get('X-LinDo-Force-Retry') === '1'));
    const startedAtMs: number = Date.now();
    const headersObj: Record<string, string> = {};
    if (rawHeaders !== undefined) {
      rawHeaders.forEach((v: string, k: string) => {
        headersObj[k] = v;
      });
    }
    if (isBackground && headersObj['Discourse-Background'] === undefined) {
      headersObj['Discourse-Background'] = 'true';
    }
    if (!isBackground &&
      headersObj['X-LinDo-Force-Retry'] === undefined &&
      this.consumeForceRetryFlag(false)) {
      headersObj['X-LinDo-Force-Retry'] = '1';
    }
    if (!isBackground &&
      url.includes('/about.json') &&
      headersObj['X-LinDo-Connection-Probe'] === undefined) {
      headersObj['X-LinDo-Connection-Probe'] = '1';
    }
    if (referer.startsWith('https://linux.do/') &&
      headersObj['X-LinDo-Referer'] === undefined &&
      headersObj['Referer'] === undefined) {
      headersObj['X-LinDo-Referer'] = referer;
    }
    const args: Record<string, Object> = {};
    args['url'] = url;
    args['method'] = upperMethod;
    args['headers'] = headersObj as Object;
    if ((!isRead || isSilentTiming) && !url.includes('/session/otp/') && this.csrfOwnerTag !== 'guest' && this.csrfOwnerTag.length > 0) {
      const expSession: Record<string, Object> = {};
      expSession['username'] = this.csrfOwnerTag;
      expSession['generation'] = 0;
      expSession['hostGeneration'] = requestGen;
      args['expectedSession'] = expSession as Object;
    }
    const trimmedBody: string = formBody.trim();
    if (trimmedBody.length > 0) {
      const ct: string = (headersObj['Content-Type'] ?? headersObj['content-type'] ?? '').toLowerCase();
      if (ct.includes('application/json') || trimmedBody.startsWith('{') || trimmedBody.startsWith('[')) {
        const jsonForm: Record<string, string> = {};
        jsonForm['__lindo_json_body__'] = formBody;
        args['form'] = jsonForm as Object;
      } else {
        args['form'] = ArkWebApiBridge.parseFormUrlEncoded(formBody) as Object;
      }
    }
    if (!isBackground) {
      this.inFlightForegroundCount += 1;
    }
    let res: DiscourseCallResult;
    try {
      res = await LindoDiscourseClient.invokeCoreAsync('site_request', args, undefined, isBackground, isRead);
    } finally {
      if (!isBackground) {
        this.inFlightForegroundCount = Math.max(0, this.inFlightForegroundCount - 1);
        this.lastForegroundFinishedAtMs = Date.now();
      }
    }
    const elapsedMs: number = Math.max(0, Date.now() - startedAtMs);
    if (requestGen !== this.sessionGen || (options?.allowDispatch !== undefined && !options.allowDispatch())) {
      return this.staleSessionResponse();
    }
    if (isBackground && !isSilentTiming && !this.isAppInForeground()) {
      return new BridgeHttpResponse(0, '[BRIDGE_DIAG:app_paused] skippedAfterBg=true');
    }
    if (!res.ok || res.data === null) {
      if (res.isChallenge || res.errorCode === 'challenge') {
        DiagnosticLogger.recordHttpFailure(upperMethod, url, 403, elapsedMs, 'RustBridge', res.errorMessageZh, true, isBackground);
        const blockedResp: BridgeHttpResponse = new BridgeHttpResponse(
          403,
          '[CF_MITIGATED:challenge]preblocked: ' + res.errorMessageZh,
          'challenge',
          '',
          '',
          '',
          '',
          '',
          'local',
          false
        );
        if (isRead) {
          blockedResp.isPausedChallengeRead = true;
        }
        return blockedResp;
      }
      if (res.isUnauthenticated || res.errorCode === 'unauthenticated') {
        DiagnosticLogger.recordHttpFailure(upperMethod, url, 403, elapsedMs, 'RustBridge', res.errorMessageZh, false, isBackground);
        return new BridgeHttpResponse(
          403,
          '{"errors":["not_logged_in"],"error_type":"not_logged_in"}',
          '',
          '',
          'true',
          '',
          '',
          '',
          'local',
          false
        );
      }
      if (res.errorCode === 'rate_limited' || res.status === 429) {
        const waitSec: string = res.rateLimitedMs !== undefined && res.rateLimitedMs > 0
          ? Math.max(1, Math.ceil(res.rateLimitedMs / 1000)).toString()
          : '5';
        DiagnosticLogger.recordHttpFailure(upperMethod, url, 429, elapsedMs, 'RustBridge', res.errorMessageZh, false, isBackground);
        return new BridgeHttpResponse(
          429,
          res.errorMessageZh,
          '',
          waitSec,
          '',
          '',
          '',
          '',
          'local',
          false
        );
      }
      DiagnosticLogger.recordHttpFailure(upperMethod, url, 0, elapsedMs, 'RustBridge', res.errorMessageZh, false, isBackground);
      if (!isBackground && isRead) {
        NetworkPolicyEngine.scheduleReadRecoveryCanary('fg_get_bridge_err');
      }
      const msgText: string = res.errorMessageZh || '';
      const isExplicitPreSend: boolean =
        msgText.includes('内容尚未提交') ||
        msgText.includes('发送前的连接准备中断') ||
        msgText.includes('请先完成登录') ||
        msgText.includes('pre_send_abort');
      if (isExplicitPreSend) {
        return new BridgeHttpResponse(
          0,
          '[BRIDGE_DIAG:pre_send_abort] ' + msgText,
          '',
          '',
          '',
          '',
          '',
          '',
          'local',
          false
        );
      }
      return new BridgeHttpResponse(
        0,
        '[BRIDGE_DIAG:bridge_engine_err] ' + msgText,
        '',
        '',
        '',
        '',
        '',
        '',
        'bridge_err',
        true
      );
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    const status: number = readNum(rec, 'status', 0);
    const body: string = readStr(rec, 'body', '');
    const isChallenge: boolean = readBool(rec, 'isChallenge', false);
    const isUnauthenticated: boolean = readBool(rec, 'isUnauthenticated', false);
    const rateLimitedMs: number = readNum(rec, 'rateLimitedMs', 0);
    const diagRec: Record<string, Object> | null = asRecord(rec !== null ? rec['diag'] : null);
    const localCooldown: boolean = readBool(diagRec, 'localCooldown', false);
    const isLocalSyntheticPause: boolean = localCooldown || body === '[CF_MITIGATED:challenge]verifying';
    const responseSource: string = isLocalSyntheticPause ? 'local' : readStr(diagRec, 'responseSource', 'target');
    const retryAfterSec: string = (!isLocalSyntheticPause && rateLimitedMs > 0)
      ? Math.max(1, Math.ceil(rateLimitedMs / 1000)).toString()
      : readStr(diagRec, 'retryAfter', '');
    const resp: BridgeHttpResponse = new BridgeHttpResponse(
      status,
      body,
      isChallenge ? 'challenge' : '',
      retryAfterSec,
      isUnauthenticated ? 'true' : '',
      readStr(diagRec, 'cfRay', ''),
      '',
      '',
      responseSource,
      readBool(diagRec, 'targetDispatched', !isLocalSyntheticPause),
      readStr(diagRec, 'rateLimitReset', '')
    );
    const isSharedCsrf: boolean = readBool(diagRec, 'sharedCsrf', false);
    if (isLocalSyntheticPause) {
      resp.isPausedChallengeRead = true;
    } else {
      DiagnosticLogger.recordHttpObservation(upperMethod, url, status, elapsedMs, 'RustBridge', isChallenge, isBackground);
      if (isChallenge) {
        const nowChlMs: number = Date.now();
        if (isSharedCsrf) {
          // Waiter sharing the single in-flight `/session/csrf.json` exchange: leader already
          // recorded challenge/429 accounting; never double-count hits or cooldowns.
        } else if (status === 429 && !isEffectiveBg) {
          // Round 14 (🔴 #3 & 🟠 #1): Mirror fallback `handleForegroundChallenge429` contract:
          // - challenge-429 WITH Retry-After -> server rate-limit ONLY (never poison cf_clearance / loop)
          // - no-Retry-After challenge-429 -> soft-mark ONLY on >= 2 hits in same verify pass epoch
          const action: ForegroundChallenge429Result = NetworkPolicyEngine.handleForegroundChallenge429(
            429,
            body,
            retryAfterSec,
            manualChallengeRetry,
            nowChlMs,
            readKey.length > 0 ? readKey : url
          );
          if (action.kind === 'short_cooldown' || action.kind === 'escalate_passive_attention') {
            const markedSoft: boolean = action.sessionHits >= 2;
            if (markedSoft && dispatchedVerifyPassSeq === this.verifyPassedSeq && dispatchedCf.length > 0) {
              this.noteChallengedClearance(dispatchedCf, true);
            }
            if (!isRead || action.kind === 'escalate_passive_attention') {
              this.noteBackgroundChallenge(!isRead, isTelemetryPoll);
            }
            const missingCfCold: boolean =
              this.readCurrentClearanceValues().length === 0 &&
              !this.hasHealthyUnchallengedClearance() &&
              retryAfterSec.trim().length === 0;
            const globalCooldownMs: number = NetworkPolicyEngine.effectiveGlobalChallenge429CooldownMs(
              action.cooldownMs,
              action.sessionHits,
              missingCfCold
            );
            NetworkPolicyEngine.noteForegroundChallenge429CrossOpCooldown(globalCooldownMs, nowChlMs);
            NetworkPolicyEngine.deferReadingTimings(this.sessionGen, nowChlMs);
            this.noteChallenge429(nowChlMs);
            if (missingCfCold) {
              if (this.onColdChallengePauseTimings !== null) {
                try {
                  this.onColdChallengePauseTimings();
                } catch (_err) {
                  // ignore callback errors
                }
              }
              NetworkPolicyEngine.setVerifyAttentionNeeded(true);
            }
          } else {
            const waitMs: number = rateLimitedMs > 0
              ? rateLimitedMs
              : NetworkPolicyEngine.parseRetryAfterMs(retryAfterSec, resp.rateLimitReset, body);
            NetworkPolicyEngine.recordServerRateLimit(waitMs);
          }
        } else if (isEffectiveBg) {
          // Round 14 (🔴 #2 & 🟠 #1): Isolate background / message-bus / timings challenges from
          // the unique healthy `cf_clearance` and 90s global `cfBlock`.
          if (isSilentTiming) {
            NetworkPolicyEngine.deferReadingTimings(this.sessionGen, nowChlMs);
            if (status !== 429 && dispatchedCf.length > 0) {
              NetworkPolicyEngine.noteTimingsHardChallenge(dispatchedCf);
            }
          }
          const bgDecision: BackgroundChallengeDecision = this.noteBackgroundChallenge(!isRead, isTelemetryPoll);
          if (status === 429) {
            NetworkPolicyEngine.challengeLoopDetector.noteBackgroundChallenge429(nowChlMs);
          } else if (
            !isTelemetryPoll &&
            bgDecision.invalidateClearance &&
            dispatchedVerifyPassSeq === this.verifyPassedSeq &&
            dispatchedCf.length > 0
          ) {
            this.noteChallengedClearance(dispatchedCf, false);
          }
        } else {
          if (!isTelemetryPoll) {
            if (dispatchedVerifyPassSeq === this.verifyPassedSeq && dispatchedCf.length > 0) {
              this.noteChallengedClearance(dispatchedCf, false);
            }
            NetworkPolicyEngine.noteCfChallenge(nowChlMs);
          } else if (isSilentTiming) {
            NetworkPolicyEngine.deferReadingTimings(this.sessionGen, nowChlMs);
            if (status !== 429 && dispatchedCf.length > 0) {
              NetworkPolicyEngine.noteTimingsHardChallenge(dispatchedCf);
            }
          }
          this.noteBackgroundChallenge(!isRead, isTelemetryPoll);
        }
        DiagnosticLogger.recordHttpFailure(upperMethod, url, status, elapsedMs, 'RustBridge', '', true, isBackground);
      } else if (status >= 200 && status < 300) {
        if (isSilentTiming) {
          NetworkPolicyEngine.noteTimingsHealthy();
        }
        const trimmedOk: string = body.trim();
        const isJsonOk: boolean = trimmedOk.startsWith('{') || trimmedOk.startsWith('[');
        if (isJsonOk && !isEffectiveBg) {
          this.bgChallengeTracker.noteHealthyResponse(!isRead);
          if (isRead) {
            EchGatewayBridge.noteSuccessfulRead(routeTicket);
          }
          const hadPending429Read: boolean = isRead && NetworkPolicyEngine.hasPendingChallenge429Read();
          const confirmed429: boolean = NetworkPolicyEngine.onHealthy2xx(
            isRead ? readKey : null,
            manualChallengeRetry,
            dispatchedRateLimitEpoch,
            Date.now()
          );
          if (!isSilentTiming && (!isRead || (hadPending429Read && confirmed429 && !this.unresolvedWriteChallenge))) {
            if (!isRead) {
              NetworkPolicyEngine.clearChallenge429BackoffOnVerifyPass();
            }
            this.rehabilitateSoft429IfConfirmed();
          }
        } else {
          NetworkPolicyEngine.onHealthy2xx(null, false, dispatchedRateLimitEpoch, Date.now());
        }
        if (!isEffectiveBg && !isTelemetryPoll) {
          if (!isRead) {
            this.clearBackgroundChallengeCooldown(true);
          } else {
            this.clearBackgroundChallengeCooldown(false);
          }
        }
        // 记录近期成功私密读时间戳并清除陈旧被动掉登录标记（兼容同会话 _t 轮换）
        const livePostT: string = ArkWebApiBridge.extractCookieValue(this.readCookies(), '_t');
        const effectivePrivateT: string = (livePostT.length > 0 && livePostT !== 'demo_session_token') ? livePostT : dispatchedT;
        if (
          isJsonOk &&
          requestGen === this.sessionGen &&
          effectivePrivateT.length > 0 &&
          (url.includes('/notifications.json') || url.includes('/chat/api/me/channels') ||
            (url.includes('/session/current.json') && this.isCurrentSessionProbeDenied(resp) === 'alive'))
        ) {
          if (dispatchedT.length > 0 && effectivePrivateT !== dispatchedT) {
            this.recordSameSessionRotation(requestGen, dispatchedT, effectivePrivateT);
          }
          const activeProbeKey: string = this.buildAuthCheckKey(requestGen, this.csrfOwnerTag, effectivePrivateT);
          const dispatchedProbeKey: string = dispatchedT.length > 0
            ? this.buildAuthCheckKey(requestGen, this.csrfOwnerTag, dispatchedT)
            : activeProbeKey;
          const rotatedFromT: string = this.peekSameSessionRotatedFromToken(requestGen, effectivePrivateT);
          const rotatedOriginKey: string = rotatedFromT.length > 0
            ? this.buildAuthCheckKey(requestGen, this.csrfOwnerTag, rotatedFromT)
            : '';
          this.latestPrivateReadKey = activeProbeKey;
          this.latestPrivateReadAtMs = Date.now();
          if (
            this.passiveMissKey === activeProbeKey ||
            this.passiveMissKey === dispatchedProbeKey ||
            (rotatedOriginKey.length > 0 && this.passiveMissKey === rotatedOriginKey)
          ) {
            this.passiveMissKey = '';
            this.passiveMissAtMs = 0;
          }
        }
        // 服务端轮换新 `_t` 后实时同步回存至 SessionStore 与多账号槽位（覆盖冷启首拍 csrfOwnerTag === 'guest' 阶段）
        if (
          requestGen === this.sessionGen &&
          !this.isSigningIn() &&
          !isUnauthenticated
        ) {
          const postT: string = livePostT;
          const rotatedOnThisCall: boolean = dispatchedT.length > 0 && postT.length > 0 && postT !== dispatchedT;
          if (
            postT.length > 0 &&
            postT !== 'demo_session_token' &&
            !this.suspectOrRevokedT.has(postT) &&
            (postT !== this.lastPersistedRuntimeT || rotatedOnThisCall)
          ) {
            if (rotatedOnThisCall) {
              this.recordSameSessionRotation(requestGen, dispatchedT, postT);
            }
            const mustAwaitCookieSync: boolean =
              !isRead || url.toLowerCase().includes('/session/') || this.csrfOwnerTag === 'guest';
            const originOldT: string = rotatedOnThisCall ? dispatchedT : '';
            if (mustAwaitCookieSync) {
              await this.persistAuthCookiesToStore(false, originOldT, requestGen);
            } else {
              this.persistAuthCookiesToStore(false, originOldT, requestGen).catch(() => {});
            }
          }
        }
      } else if (status === 0 || status >= 400) {
        DiagnosticLogger.recordHttpFailure(upperMethod, url, status, elapsedMs, 'RustBridge', '', false, isBackground);
        if (!isBackground && isRead && NetworkPolicyEngine.isTransientTransportFailure(status, body)) {
          NetworkPolicyEngine.scheduleReadRecoveryCanary('fg_get_status_' + status.toString());
        }
      }
      // 被动掉登录不确定窗同步（不重复发网络探测，权威探测由 Rust BridgeEngine confirm_passive_expiry 驱动；
      // 同步更新 passiveMissKey 以保证 uploadMultipartBase64 的 ensureWriteSessionReady 同样感知不确定态；排除遥测）
      if (!url.includes('/session/current.json') && !isTelemetryPoll && !isChallenge && status !== 429 &&
        resp.targetDispatched && responseSource !== 'csrf' && responseSource !== 'guest') {
        const lowerUrl: string = url.toLowerCase();
        const isPublicStatic2xx: boolean = status >= 200 && status < 300 && (
          lowerUrl.includes('/emojis.json') ||
          lowerUrl.includes('/about.json') ||
          lowerUrl.includes('/site.json') ||
          lowerUrl.includes('/site/basic-info.json') ||
          (isEffectiveBg && /\/u\/[^/?#]+\.json(?:[?#]|$)/i.test(lowerUrl))
        );
        const loggedOutHdr: boolean = !isPublicStatic2xx && isUnauthenticated;
        const jsonNotLoggedIn: boolean = status === 403 &&
          body.trim().startsWith('{') && body.includes('not_logged_in');
        const unauthWrite401: boolean = !isRead && status === 401;
        const currentT: string = ArkWebApiBridge.extractCookieValue(this.readCookies(), '_t');
        const rotatedInSameSession: boolean = currentT.length > 0 && currentT !== dispatchedT;
        if (
          (loggedOutHdr || jsonNotLoggedIn || unauthWrite401) &&
          !rotatedInSameSession &&
          requestGen === this.sessionGen &&
          !this.isSigningIn() &&
          !this.isVerifying() &&
          this.csrfOwnerTag !== 'guest' &&
          dispatchedT.length > 0 &&
          (currentT.length === 0 || dispatchedT === currentT)
        ) {
          const probeKey: string = this.buildAuthCheckKey(requestGen, this.csrfOwnerTag, dispatchedT);
          if (this.passiveMissKey !== probeKey) {
            this.passiveMissKey = probeKey;
            this.passiveMissAtMs = Date.now();
          }
        }
      }
      // C2 & M7: Only record global rate limit on reads or non-JSON gateway/CF 429s; action-level write JSON 429s
      // MUST NOT freeze global forum reads, and CSRF-preflight 429 slows token bucket without global read freeze.
      const isActionWriteJson429: boolean =
        !isRead && !isChallenge && body.trim().startsWith('{') && responseSource === 'target';
      const isWriteCsrf429: boolean = !isRead && !isChallenge && responseSource === 'csrf';
      const effectiveRateLimitedMs: number = rateLimitedMs > 0
        ? rateLimitedMs
        : (status === 429 ? NetworkPolicyEngine.parseRetryAfterMs(retryAfterSec, resp.rateLimitReset, body) : 0);
      if (status === 429 && !isChallenge && !isActionWriteJson429) {
        if (isSilentTiming) {
          NetworkPolicyEngine.deferReadingTimings(this.sessionGen);
        } else if (isWriteCsrf429) {
          NetworkPolicyEngine.onTrue429(Date.now());
        } else if (effectiveRateLimitedMs > 0) {
          if (isEffectiveBg) {
            NetworkPolicyEngine.recordBackgroundRateLimit(effectiveRateLimitedMs);
          } else {
            NetworkPolicyEngine.recordServerRateLimit(effectiveRateLimitedMs);
          }
        }
      }
    }
    return resp;
  }

  async executeHttp(
    url: string,
    method: string = 'GET',
    rawHeaders?: Map<string, string>,
    formBody: string = '',
    isBackground: boolean = false,
    referer: string = 'https://linux.do/',
    options?: DispatchOptions
  ): Promise<BridgeHttpResponse> {
    const requestGen: number = this.sessionGen;
    const upperMethod: string = method.toUpperCase();
    const isRead: boolean = upperMethod === 'GET' || upperMethod === 'HEAD';
    const isMessageBus: boolean = url.includes('/message-bus/');
    const isSilentTiming: boolean = url.includes('/topics/timings');
    const isApiKeyRevoke: boolean = url.includes('/user-api-key/revoke');
    const isOtpExchange: boolean = url.includes('/session/otp/');
    const isCsrfUrl: boolean = url.includes('/session/csrf');
    const isTestConnection: boolean = url.includes('/about.json') && !isBackground;
    const isEffectiveBg: boolean = isBackground || isMessageBus;

    // 网页登录交接期间禁止并发桥接请求竞争/污染 Cookie（对齐 v1.1.62-beta.1 d054f52）
    if (this.isSigningIn() && !isApiKeyRevoke) {
      return new BridgeHttpResponse(0, '[BRIDGE_DIAG:signing_in] skippedDuringLoginHandoff=true');
    }

    // C7: 后台休眠态阻断普通后台轮询必须在统一 BridgeEngine 切入之前，杜绝退后台后继续唤醒轮询
    if (!this.isAppInForeground() && isEffectiveBg && !isSilentTiming && !isApiKeyRevoke) {
      return new BridgeHttpResponse(0, '[BRIDGE_DIAG:app_paused] skippedInBg=true');
    }

    if (isSilentTiming && NetworkPolicyEngine.getReadingTimingBackoffRemainingMs(this.sessionGen) > 0) {
      return new BridgeHttpResponse(429, '{"localCooldown":true,"reason":"timings_backoff"}');
    }

    // 过盾后 20s 后台静默期：压制被动后台轮询与阅读曝光，但放行主动退登确认探针
    if (
      isEffectiveBg &&
      !isApiKeyRevoke &&
      this.isPostVerifyBackgroundQuietActive() &&
      !ArkWebApiBridge.isActiveSessionInvalidationProbe(options?.sessionCheck) &&
      isPassiveBackgroundPollUrl(upperMethod, url)
    ) {
      return new BridgeHttpResponse(429, '{"localCooldown":true,"errors":["请求较频繁，请稍后再试"]}');
    }

    if (!HarmonyLindoWebViewHost.isAllowedLinuxDoUrl(url)) {
      return new BridgeHttpResponse(0, '[BRIDGE_DIAG:invalid_url] Blocked non-linux.do request', '', '', '', '', '', '', 'local', false);
    }

    // 统一单通道模式：所有 linux.do HTTP 请求仅通过 Rust BridgeEngine::site_request 派发；
    // 若原生核心或单实例 ArkWeb 宿主尚未就绪，等待启动附着窗口后 fail-closed，不再回退双轨 ArkTS HTTP 引擎。
    if (!await HarmonyLindoWebViewHost.shared().awaitAsyncBridgeReady(1500)) {
      return new BridgeHttpResponse(
        0,
        '[BRIDGE_DIAG:native_unavailable] 核心网络组件未就绪，请重启应用后重试',
        '',
        '',
        '',
        '',
        '',
        '',
        'local',
        false
      );
    }

    // Re-check session generation, login handoff, and foreground pause AFTER startup readiness wait
    // so a login modal or background transition that began during the wait never races cookies.
    if (requestGen !== this.sessionGen) {
      return this.staleSessionResponse();
    }
    if (this.isSigningIn() && !isApiKeyRevoke) {
      return new BridgeHttpResponse(0, '[BRIDGE_DIAG:signing_in] skippedDuringLoginHandoff=true');
    }
    if (!this.isAppInForeground() && isEffectiveBg && !isSilentTiming && !isApiKeyRevoke) {
      return new BridgeHttpResponse(0, '[BRIDGE_DIAG:app_paused] skippedInBg=true');
    }

    const canShareUnifiedRead: boolean =
      isRead && !isOtpExchange && !isCsrfUrl && !isTestConnection && formBody.length === 0 &&
      this.forceNextRetryUntilMs <= Date.now() &&
      !(rawHeaders !== undefined && rawHeaders.get('X-LinDo-Force-Retry') === '1');
    if (canShareUnifiedRead) {
      const coalesceKey: string = (options?.singleAttempt === true ? 'once:' : '') +
        (isEffectiveBg ? 'bg:' : 'fg:') + this.sessionGen.toString() + ':' + url;
      return NetworkPolicyEngine.shareRead(coalesceKey, () =>
        this.executeHttpViaRustBridgeEngine(url, upperMethod, rawHeaders, formBody, isEffectiveBg, referer, requestGen, options)
      );
    }
    return this.executeHttpViaRustBridgeEngine(url, upperMethod, rawHeaders, formBody, isEffectiveBg, referer, requestGen, options);
  }

  private buildAuthCheckKey(gen: number, owner: string, token: string): string {
    return gen.toString() + '|' + owner + '|' + sha256Hex(token).slice(0, 16);
  }

  private isStrictHtmlGuestPage(html: string): boolean {
    const low: string = html.toLowerCase();
    // 若页面仍含任一已登录 DOM 标记，绝不判定为访客
    if (
      /<html[^>]*class="[^"]*\blogged-in\b/i.test(html) ||
      low.includes('id="current-user"') ||
      low.includes('id="toggle-current-user"') ||
      low.includes('header-dropdown-toggle current-user') ||
      (html.includes('currentUser') && !html.includes('currentUser&quot;:null') && !html.includes('"currentUser":null'))
    ) {
      return false;
    }
    if (/<html[^>]*class="[^"]*\banon\b/i.test(html)) {
      return true;
    }
    const hasPreloadedSite: boolean = html.includes('data-preloaded') && (html.includes('&quot;site&quot;') || html.includes('"site"'));
    const hasDiscourseMeta: boolean = low.includes('name="csrf-token"') || low.includes('name="discourse_current_homepage"');
    const explicitGuest = /(?:currentUser|current_user)(?:&quot;|")\s*:\s*null/i.test(html);
    return explicitGuest && hasPreloadedSite && hasDiscourseMeta;
  }

  private isCurrentSessionProbeDenied(res: BridgeHttpResponse): string {
    if (res.isCloudflareChallenge() || res.status === 0 || res.status >= 500 || res.status === 429) {
      return 'inconclusive';
    }
    if (res.status === 401) {
      return 'denied';
    }
    if (res.status === 404) {
      const trimmed404: string = res.body.trim();
      if (trimmed404.startsWith('{') && (trimmed404.includes('"errors"') || trimmed404.includes('not_found') || trimmed404.includes('not_logged_in'))) {
        return 'needs_html';
      }
      return 'inconclusive';
    }
    if (res.status === 200) {
      try {
        const parsed: Object = JSON.parse(res.body) as Object;
        if (parsed !== null && typeof parsed === 'object' && !Array.isArray(parsed)) {
          const rec: Record<string, Object> = parsed as Record<string, Object>;
          const cu: Object | undefined = rec['current_user'];
          if (cu === null) {
            return 'denied';
          }
          if (cu === undefined || typeof cu !== 'object' || Array.isArray(cu)) {
            return 'inconclusive';
          }
          const uRec: Record<string, Object> = cu as Record<string, Object>;
          const uid: Object | undefined = uRec['id'];
          const uname: Object | undefined = uRec['username'];
          const validId: boolean = typeof uid === 'number' && uid > 0;
          const validName: boolean = typeof uname === 'string' && uname.trim().length > 0;
          return (validId && validName && (this.csrfOwnerTag === 'guest' ||
            String(uname).trim().toLowerCase() === this.csrfOwnerTag.toLowerCase())) ? 'alive' : 'inconclusive';
        }
      } catch (_parseErr) {
        return 'inconclusive';
      }
    }
    return 'inconclusive';
  }

  private makeSyntheticUnauthWriteResponse(): BridgeHttpResponse {
    return new BridgeHttpResponse(
      401,
      '{"errors":["not_logged_in"],"error_type":"not_logged_in"}',
      '',
      '',
      'true',
      '',
      '',
      '',
      'local',
      false
    );
  }

  // Never start another network probe while holding a permit or the account read gate.
  private sessionChangedWhileQueued(): boolean {
    const token = ArkWebApiBridge.extractCookieValue(this.readCookies(), '_t');
    const key = this.buildAuthCheckKey(this.sessionGen, this.csrfOwnerTag, token);
    return token.length === 0 || this.suspectOrRevokedT.has(token) ||
      this.sessionCheckPromise !== null || (this.passiveMissKey === key &&
        Date.now() - this.passiveMissAtMs < ArkWebApiBridge.UNCERTAIN_SESSION_WINDOW_MS);
  }

  private async ensureWriteSessionReady(isSilentTiming: boolean): Promise<BridgeHttpResponse | null> {
    if (!this.hasAuthCookie()) {
      if (this.csrfOwnerTag !== 'guest') {
        await this.restoreAuthCookiesFromStore();
      }
      if (!this.hasAuthCookie()) {
        return this.makeSyntheticUnauthWriteResponse();
      }
    }
    if (isSilentTiming) {
      const curT: string = ArkWebApiBridge.extractCookieValue(this.readCookies(), '_t');
      if (curT.length > 0 && this.suspectOrRevokedT.has(curT)) {
        return this.makeSyntheticUnauthWriteResponse();
      }
      return null;
    }
    const token: string = ArkWebApiBridge.extractCookieValue(this.readCookies(), '_t');
    if (this.suspectOrRevokedT.has(token)) {
      return this.makeSyntheticUnauthWriteResponse();
    }
    const key: string = this.buildAuthCheckKey(this.sessionGen, this.csrfOwnerTag, token);
    const uncertain: boolean = this.passiveMissKey === key &&
      Date.now() - this.passiveMissAtMs < ArkWebApiBridge.UNCERTAIN_SESSION_WINDOW_MS;
    if (this.sessionCheckPromise !== null || uncertain) {
      const verdict: string = await this.verifySessionExpiryInBackground(false, this.sessionGen, this.csrfOwnerTag, token);
      if (verdict === 'expired') {
        return this.makeSyntheticUnauthWriteResponse();
      }
      if (verdict !== 'alive' || !this.hasAuthCookie() || this.csrfOwnerTag === 'guest') {
        return new BridgeHttpResponse(0, '[BRIDGE_DIAG:session_uncertain] 登录状态尚未确认，操作未发送');
      }
    }
    return null;
  }

  private verifySessionExpiryInBackground(
    passive: boolean,
    genSnap: number,
    ownerSnap: string,
    tokenSnap: string
  ): Promise<string> {
    if (this.sessionCheckPromise !== null) {
      return this.sessionCheckPromise;
    }
    if (this.sessionCheckInFlight || this.onSessionExpired === null || this.isSigningIn() || this.isVerifying()) {
      return Promise.resolve('unknown');
    }
    if (tokenSnap.trim().length === 0) {
      return Promise.resolve('unknown');
    }
    let checkedToken: string = tokenSnap;
    let probeKey: string = this.buildAuthCheckKey(genSnap, ownerSnap, checkedToken);
    // 1:1 对齐 Android v1.1.62/v1.1.63 two-strike 防抖：首次被动掉登录信号只记录 missKey 与时间戳，写操作在 30s 不确定窗内主动复核
    if (passive && this.passiveMissKey !== probeKey) {
      this.passiveMissKey = probeKey;
      this.passiveMissAtMs = Date.now();
      DiagnosticLogger.info('AUTH', 'SessionGuard', 'First passive logged-out signal debounced (awaiting second confirmation)');
      return Promise.resolve('unknown');
    }
    const probeStartMs: number = Date.now();
    const adoptSameSessionRotation = (): boolean => {
      const liveT: string = ArkWebApiBridge.extractCookieValue(this.readCookies(), '_t');
      if (
        liveT.length > 0 &&
        liveT !== 'demo_session_token' &&
        liveT !== checkedToken &&
        this.sessionGen === genSnap &&
        this.csrfOwnerTag === ownerSnap &&
        this.peekSameSessionRotatedFromToken(genSnap, liveT) === checkedToken
      ) {
        checkedToken = liveT;
        probeKey = this.buildAuthCheckKey(genSnap, ownerSnap, checkedToken);
        return true;
      }
      return false;
    };
    const sameActiveSession = (): boolean => {
      return this.sessionGen === genSnap && this.csrfOwnerTag === ownerSnap && ownerSnap !== 'guest' &&
        !this.isSigningIn() && !this.isVerifying();
    };
    const denialStillCurrent = (): boolean => {
      if (!sameActiveSession()) {
        return false;
      }
      adoptSameSessionRotation();
      const liveT: string = ArkWebApiBridge.extractCookieValue(this.readCookies(), '_t');
      if (liveT.length > 0 && liveT !== checkedToken) {
        return false;
      }
      if (this.latestPrivateReadKey === probeKey && this.latestPrivateReadAtMs > probeStartMs) {
        return false;
      }
      return true;
    };

    this.passiveMissKey = probeKey;
    this.passiveMissAtMs = Date.now();
    this.sessionCheckInFlight = true;
    const runVerify = async (): Promise<string> => {
      try {
        // 遵守服务端 Retry-After 限流窗，绝不顶着 429 强发会话探测
        const rlWaitMs: number = Math.max(
          NetworkPolicyEngine.getServerRateLimitRemainingMs(),
          NetworkPolicyEngine.getBackgroundReadWaitRemainingMs()
        );
        if (rlWaitMs > 0) {
          if (rlWaitMs > 15_000) {
            return 'unknown';
          }
          await new Promise<void>((resolve: () => void) => {
            setTimeout(() => resolve(), rlWaitMs + 200);
          });
          if (!denialStillCurrent()) {
            return 'unknown';
          }
        }
        // v1.1.64: 全网络模式（ECH / VPN / 系统代理 / 内部默认）统一启用后台退登核验节流间隔（1200ms -> 1600ms -> 1800ms），杜绝 4 连发触发 Cloudflare 突发限流
        if (passive) {
          await new Promise<void>((resolve: () => void) => {
            setTimeout(() => resolve(), 1200);
          });
          if (!denialStillCurrent()) {
            return 'unknown';
          }
        }
        const res1: BridgeHttpResponse = await this.executeHttp(
          WebBridgeContract.LINUX_DO_ORIGIN + '/session/current.json',
          'GET',
          undefined,
          '',
          true,
          WebBridgeContract.LINUX_DO_ORIGIN + '/',
          { sessionCheck: passive ? 'auth-denial' : 'confirm' }
        );
        if (!sameActiveSession()) {
          return 'unknown';
        }
        adoptSameSessionRotation();
        const verdict1: string = this.isCurrentSessionProbeDenied(res1);
        if (verdict1 === 'alive') {
          this.passiveMissKey = '';
          this.passiveMissAtMs = 0;
          await this.persistAuthCookiesToStore();
          return 'alive';
        }
        if (!denialStillCurrent() || verdict1 === 'inconclusive') {
          return 'unknown';
        }
        await new Promise<void>((resolve: () => void) => {
          setTimeout(() => resolve(), passive ? 1600 : 1000);
        });
        if (!denialStillCurrent()) {
          return 'unknown';
        }
        const res2: BridgeHttpResponse = await this.executeHttp(
          WebBridgeContract.LINUX_DO_ORIGIN + '/session/current.json',
          'GET',
          undefined,
          '',
          true,
          WebBridgeContract.LINUX_DO_ORIGIN + '/',
          { sessionCheck: 'confirm' }
        );
        if (!sameActiveSession()) {
          return 'unknown';
        }
        adoptSameSessionRotation();
        const verdict2: string = this.isCurrentSessionProbeDenied(res2);
        if (verdict2 === 'alive') {
          this.passiveMissKey = '';
          this.passiveMissAtMs = 0;
          await this.persistAuthCookiesToStore();
          return 'alive';
        }
        if (!denialStillCurrent() || verdict2 === 'inconclusive') {
          return 'unknown';
        }

        // 严格 HTML 访客页面复核（Cache-Control: no-cache + 排除登录态 DOM 标记）
        let confirmedExpired: boolean = false;
        if (verdict2 === 'needs_html' || verdict2 === 'denied') {
          if (passive) {
            await new Promise<void>((resolve: () => void) => {
              setTimeout(() => resolve(), 1800);
            });
            if (!denialStillCurrent()) {
              return 'unknown';
            }
          }
          const docHdrs: Map<string, string> = new Map<string, string>();
          docHdrs.set('Accept', 'text/html,application/xhtml+xml,*/*;q=0.8');
          docHdrs.set('Cache-Control', 'no-cache');
          const docRes: BridgeHttpResponse = await this.executeHttp(
            WebBridgeContract.LINUX_DO_ORIGIN + '/',
            'GET',
            docHdrs,
            '',
            true,
            WebBridgeContract.LINUX_DO_ORIGIN + '/',
            { sessionCheck: 'fallback' }
          );
          if (!denialStillCurrent()) {
            return 'unknown';
          }
          if (docRes.isCloudflareChallenge() || docRes.status !== 200) {
            return 'unknown';
          } else {
            confirmedExpired = this.isStrictHtmlGuestPage(docRes.body);
          }
        }
        // 最后防线（对齐 Android consumeFallbackTToken）：若新轮换 _t 偶发失效且存在同代前驱/备份 _t，单次重种探测救援
        if (confirmedExpired && denialStillCurrent()) {
          const rescued: boolean = await this.tryRecoverSessionWithFallbackCookie(genSnap, checkedToken, ownerSnap);
          if (rescued && sameActiveSession()) {
            const rescueRes: BridgeHttpResponse = await this.executeHttp(
              WebBridgeContract.LINUX_DO_ORIGIN + '/session/current.json',
              'GET',
              undefined,
              '',
              true,
              WebBridgeContract.LINUX_DO_ORIGIN + '/',
              { sessionCheck: 'fallback' }
            );
            if (sameActiveSession() && this.isCurrentSessionProbeDenied(rescueRes) === 'alive') {
              this.passiveMissKey = '';
              this.passiveMissAtMs = 0;
              await this.persistAuthCookiesToStore();
              DiagnosticLogger.info('AUTH', 'SessionRescue', 'Recovered live session via fallback _t during background expiry check');
              return 'alive';
            }
          }
        }
        if (confirmedExpired && denialStillCurrent()) {
          // 仅将本次真实发包携带的 checkedToken 标记为吊销，绝不污染 SessionStore 或新轮转的 _t
          this.suspectOrRevokedT.add(checkedToken);
          this.passiveMissKey = '';
          this.passiveMissAtMs = 0;
          DiagnosticLogger.warn(
            'AUTH',
            'SessionGuard',
            'Confirmed session expiry via double /session/current.json + strict HTML check (status=' +
              res2.status.toString() + ', t=' + DiagnosticLogger.secretTag('t', checkedToken) + ')'
          );
          if (this.onSessionExpired !== null) {
            this.onSessionExpired(genSnap);
          }
          return 'expired';
        }
        return 'unknown';
      } finally {
        this.sessionCheckInFlight = false;
        this.sessionCheckPromise = null;
      }
    };
    const promise: Promise<string> = runVerify().catch(() => {
      this.sessionCheckInFlight = false;
      this.sessionCheckPromise = null;
      return 'unknown';
    });
    this.sessionCheckPromise = promise;
    return promise;
  }

  private static shouldOmitFailureSnippet(url: string, status: number, isChallenge: boolean): boolean {
    if (isChallenge || status === 401 || status === 403 || status === 429) {
      return true;
    }
    const lower: string = url.toLowerCase();
    return lower.includes('/session/') || lower.includes('/uploads');
  }

  completeHttpRequest(reqId: string, response: BridgeHttpResponse): void {
    const pending: PendingHttpCall | undefined = this.pendingCalls.get(reqId);
    if (pending === undefined) {
      return;
    }
    this.pendingCalls.delete(reqId);
    clearTimeout(pending.timerId);
    if (response.status === 0 || response.status >= 400) {
      const omitBody: boolean = ArkWebApiBridge.shouldOmitFailureSnippet(
        pending.url,
        response.status,
        response.isCloudflareChallenge()
      );
      const snippet: string = omitBody
        ? 'body=<omitted>'
        : DiagnosticLogger.formatHttpResponseSnippet(
            response.status,
            response.body,
            response.cfMitigated
          );
      DiagnosticLogger.warn(
        'NETWORK',
        'ApiBridge',
        'HTTP status=' + response.status.toString() + ' cf=' + response.cfMitigated + ' src=' + response.responseSource + ' ' + snippet
      );
      if (response.body.includes('[BRIDGE_DIAG:origin_lost]')) {
        this.originReady = false;
        this.reloadOriginDocument();
      }
    }
    pending.resolve(response);
  }

  completeBinaryRequest(reqId: string, ok: boolean, dataOrErr: string): void {
    const pending: PendingBinaryCall | undefined = this.pendingBinaryCalls.get(reqId);
    if (pending === undefined) {
      return;
    }
    this.pendingBinaryCalls.delete(reqId);
    clearTimeout(pending.timerId);
    pending.resolve(ok ? ('OK:' + dataOrErr) : ('ERR:' + dataOrErr));
  }

  shouldPauseBinaryFetch(nowMs: number = Date.now()): boolean {
    return !this.canResumePostImage(nowMs);
  }

  mediaRecoveryDelayMs(nowMs: number = Date.now()): number {
    return Math.max(NetworkPolicyEngine.mediaRecoveryDelayMs(nowMs), this.backgroundChallengeUntilMs - nowMs);
  }

  private selectBinaryLaneSemaphore(url: string): AsyncSemaphore {
    const lower: string = url.toLowerCase();
    if (lower.includes('/images/emoji/')) {
      return this.binaryEmojiSemaphore;
    }
    if (lower.includes('/user_avatar/') || lower.includes('/letter_avatar')) {
      return this.binaryAvatarSemaphore;
    }
    return this.binaryMediaSemaphore;
  }

  private async fetchBinaryViaNativeHttpAnonymous(
    url: string,
    abandoned?: () => boolean
  ): Promise<BinaryFetchResult | null> {
    if (!url.startsWith('https://') || abandoned?.() || this.shouldPauseBinaryFetch()) {
      return null;
    }
    const hostMatch: RegExpMatchArray | null = url.match(/^https:\/\/([^\/:?#]+)/i);
    const host: string = hostMatch !== null ? hostMatch[1].toLowerCase() : '';
    const hdr: Record<string, string> = {
      'Accept': 'image/*,*/*;q=0.8'
    };
    const ua: string = this.cachedUserAgent.trim();
    if (ua.length > 0) {
      hdr['User-Agent'] = ua;
    }
    let req: http.HttpRequest | null = null;
    const startMs: number = Date.now();
    try {
      req = http.createHttp();
      const opts: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        header: hdr,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        maxLimit: 25 * 1024 * 1024,
        connectTimeout: 8000,
        readTimeout: 10000
      };
      if (host.length > 0 && EchGatewayBridge.isGatewayActive() &&
        EchGatewayBridge.shouldMitmHost(host) && EchGatewayBridge.getListenPort() > 0) {
        const proxySpec: connection.HttpProxy = {
          host: '127.0.0.1',
          port: EchGatewayBridge.getListenPort(),
          exclusionList: []
        };
        opts.usingProxy = proxySpec;
        const caPath: string = EchGatewayBridge.getCaCertPath();
        if (caPath.length > 0) {
          opts.caPath = caPath;
        }
      }
      const res: http.HttpResponse = await req.request(url, opts);
      const elapsedMs: number = Math.max(0, Date.now() - startMs);
      const status: number = res.responseCode;
      DiagnosticLogger.recordMediaObservation(status, elapsedMs, 'native_http_bin');
      const headerRec: Record<string, Object> | undefined =
        (res.header !== undefined && res.header !== null && typeof res.header === 'object')
          ? (res.header as Record<string, Object>)
          : undefined;
      let contentType: string = '';
      if (headerRec !== undefined) {
        const keys: string[] = Object.keys(headerRec);
        for (let i = 0; i < keys.length; i++) {
          if (keys[i].toLowerCase() === 'content-type') {
            contentType = String(headerRec[keys[i]]).toLowerCase();
            break;
          }
        }
      }
      if (contentType.includes('text/html') || status < 200 || status >= 300) {
        return null;
      }
      if (res.result instanceof ArrayBuffer && res.result.byteLength > 0 && res.result.byteLength <= 25 * 1024 * 1024) {
        const helper: util.Base64Helper = new util.Base64Helper();
        const b64: string = helper.encodeToStringSync(new Uint8Array(res.result));
        if (b64.length > 0) {
          NetworkPolicyEngine.onMediaSuccess2xx();
          return new BinaryFetchResult(true, b64, status, false, false, 0, false, '');
        }
      }
      return null;
    } catch (_err) {
      return null;
    } finally {
      if (req !== null) {
        try {
          req.destroy();
        } catch (_destroyErr) {
          // ignore
        }
      }
    }
  }

  async fetchBinaryBase64Detailed(url: string, abandoned?: () => boolean,
    onAttempt?: (elapsedMs: number) => void): Promise<BinaryFetchResult> {
    const generation = this.sessionGen;
    const startedAt = Date.now();
    const first = await this.fetchBinaryOnce(url, abandoned, onAttempt);
    if (!first.ok && first.errorCode.startsWith('net_err:') && url.startsWith('https://') &&
      generation === this.sessionGen && !abandoned?.() && !this.shouldPauseBinaryFetch()) {
      const nativeRes: BinaryFetchResult | null = await this.fetchBinaryViaNativeHttpAnonymous(url, abandoned);
      if (nativeRes !== null && nativeRes.ok) {
        return nativeRes;
      }
    }
    const retryable = first.errorCode.startsWith('net_err:') || (first.errorCode.startsWith('http_') &&
      (first.status === 502 || first.status === 503 || first.status === 504));
    if (!retryable || first.retryAfterMs > 0 || first.errorCode.includes(':ra=') || first.cfChallenge ||
      generation !== this.sessionGen || abandoned?.() || this.shouldPauseBinaryFetch() || Date.now() - startedAt > 10800) {
      return first;
    }
    // Re-enter the native policy and cancellation gates for every physical fetch.
    await new Promise<void>((resolve: () => void) => { setTimeout(resolve, 200); });
    if (generation !== this.sessionGen || abandoned?.() || this.shouldPauseBinaryFetch()) {
      return first;
    }
    return this.fetchBinaryOnce(url, abandoned, onAttempt);
  }

  private async fetchBinaryOnce(url: string, abandoned?: () => boolean,
    onAttempt?: (elapsedMs: number) => void): Promise<BinaryFetchResult> {
    // A view may disappear while the media job is still waiting for the origin,
    // foreground work, a lane or pacing. Never send an abandoned queued request.
    const cancelled = (): BinaryFetchResult => new BinaryFetchResult(false, '', 0, false, false, 0, false, 'cancelled');
    const generation = this.sessionGen;
    const attachment = ArkWebApiBridge.isOriginAttachment(url);
    if (abandoned?.()) {
      return cancelled();
    }
    if (this.isSigningIn()) {
      return new BinaryFetchResult(false, '', 0, true, false, 0, false, 'signing_in');
    }
    if (this.shouldPauseBinaryFetch()) {
      return new BinaryFetchResult(false, '', 0, true, false, 0, false, 'media_paused');
    }
    if (!this.originReady && this.controller !== null) {
      this.reloadOriginDocument();
    }
    const ready: boolean = await this.waitForOriginReady(6000);
    const ctrl: webview.WebviewController | null = this.controller;
    if (!ready || ctrl === null) {
      return new BinaryFetchResult(false, '', 0, true, false, 0, false, 'not_ready');
    }

    let fgYieldMs: number = 0;
    while (
      fgYieldMs < 560 &&
      (this.inFlightForegroundCount > 0 || this.sinceLastForegroundApiFinishedMs() < 1000)
    ) {
      await new Promise<void>((resolve: () => void) => {
        setTimeout(() => resolve(), 80);
      });
      if (abandoned?.()) {
        return cancelled();
      }
      fgYieldMs += 80;
    }

    const laneSem: AsyncSemaphore = this.selectBinaryLaneSemaphore(url);
    await laneSem.acquire();
    let rawOutcome: string = '';
    let binElapsedMs: number = 0;
    try {
      await this.binaryTotalSemaphore.acquire();
      try {
        if (abandoned?.()) {
          return cancelled();
        }
        const mediaPaceMs: number = NetworkPolicyEngine.reserveMediaPaceDelayMs();
        if (mediaPaceMs > 0) {
          await new Promise<void>((resolve: () => void) => {
            setTimeout(() => resolve(), mediaPaceMs);
          });
        }
        if (abandoned?.()) {
          return cancelled();
        }
        if (this.shouldPauseBinaryFetch()) {
          return new BinaryFetchResult(false, '', 0, true, false, 0, false, 'media_paused');
        }
        const liveCtrl: webview.WebviewController | null = this.controller;
        if (!this.originReady || liveCtrl === null) {
          return new BinaryFetchResult(false, '', 0, true, false, 0, false, 'not_ready');
        }
        const reqId: string = 'bin_' + (++this.reqSeq).toString() + '_' + Date.now().toString();
        const binStartMs: number = Date.now();
        if (attachment && (generation !== this.sessionGen || this.isSigningIn())) {
          return new BinaryFetchResult(false, '', 0, false, false, 0, false, 'session_changed');
        }
        // Limit cookies to authenticated Linux.do attachments, including after redirects.
        const credMode: string = attachment && this.csrfOwnerTag !== 'guest' ? 'same-origin' : 'omit';
        const script: string =
          '(async function(){var id=' + JSON.stringify(reqId) + ',u=' + JSON.stringify(url) + ',cred=' + JSON.stringify(credMode) + ';' +
          'window.__lindoActiveHttp=window.__lindoActiveHttp||{};' +
          'window.__lindoCancelHttp=window.__lindoCancelHttp||function(k){var fn=window.__lindoActiveHttp&&window.__lindoActiveHttp[k];if(fn){delete window.__lindoActiveHttp[k];try{fn();}catch(_){}}};' +
          'var curAc=null;var done=false;window.__lindoActiveHttp[id]=function(){done=true;if(curAc){try{curAc.abort();}catch(_){}}};' +
          'function fin(ok,payload){if(done)return;done=true;try{window.LinDoJsBridge.onBinaryResult(id,ok,payload);}catch(_){}}' +
          'try{if(!window.location||window.location.origin!=="https://linux.do"){fin(false,"origin_lost");return;}' +
          'var deadline=Date.now()+12000;var maxBytes=25*1024*1024;' +
          'var rem=deadline-Date.now();if(rem<=500){fin(false,"timeout");return;}' +
          'var ac=new AbortController();curAc=ac;var tId=setTimeout(function(){try{ac.abort();}catch(_){}},Math.min(8500,rem));' +
          'var parsed=new URL(u,location.origin);' +
          'if(parsed.origin!==location.origin||!/^\\/(uploads|secure-uploads|secure-media-uploads)\\//i.test(parsed.pathname)){cred="omit";}' +
          'try{var r=await fetch(u,{credentials:cred,signal:ac.signal});clearTimeout(tId);' +
          'var cf=(r.headers&&r.headers.get("cf-mitigated"))||"";' +
          'var ra=(r.headers&&r.headers.get("Retry-After"))||"";' +
          'var ct=((r.headers&&r.headers.get("content-type"))||"").toLowerCase();' +
          'if(cf.toLowerCase().indexOf("challenge")>=0){fin(false,"cf_challenge:"+(r.ok?415:r.status)+(ra?(":ra="+ra):""));return;}' +
          'if(ct.indexOf("text/html")>=0){fin(false,"html_response:"+r.status+(ra?(":ra="+ra):""));return;}' +
          'if(!r.ok){' +
          'fin(false,"http_"+r.status+(ra?(":ra="+ra):""));return;}' +
          'var cl=Number((r.headers&&r.headers.get("content-length"))||"0");if(isFinite(cl)&&cl>maxBytes){fin(false,"too_large:413");return;}' +
          'var b=await r.blob();if(b.size>maxBytes){fin(false,"too_large:413");return;}' +
          'var b64=await new Promise(function(res,rej){var fr=new FileReader();fr.onloadend=function(){var s=String(fr.result||"");var i=s.indexOf(",");res(i>=0?s.slice(i+1):"");};fr.onerror=function(){rej("reader_err");};fr.readAsDataURL(b);});' +
          'fin(true,b64);return;' +
          '}catch(err){clearTimeout(tId);fin(false,"net_err:"+String(err));return;}' +
          '}catch(e){fin(false,"net_err:"+String(e));}finally{if(window.__lindoActiveHttp)delete window.__lindoActiveHttp[id];}})();';

        rawOutcome = await new Promise<string>((resolve: (val: string) => void) => {
          const timerId: number = setTimeout(() => {
            this.pendingBinaryCalls.delete(reqId);
            this.runBridgeScript(liveCtrl, 'window.__lindoCancelHttp && window.__lindoCancelHttp(' + JSON.stringify(reqId) + ');');
            resolve('ERR:timeout');
          }, 14500);
          this.pendingBinaryCalls.set(reqId, { resolve: resolve, timerId: timerId });
          this.runBridgeScript(liveCtrl, script, reqId);
        });
        binElapsedMs = Math.max(0, Date.now() - binStartMs);
        onAttempt?.(binElapsedMs);
      } finally {
        this.binaryTotalSemaphore.release();
      }
    } finally {
      laneSem.release();
    }

    if (attachment && (generation !== this.sessionGen || this.isSigningIn())) {
      return new BinaryFetchResult(false, '', 0, false, false, 0, false, 'session_changed');
    }
    if (rawOutcome.startsWith('OK:')) {
      const b64: string = rawOutcome.slice(3);
      DiagnosticLogger.recordMediaObservation(b64.length > 0 ? 200 : 0, binElapsedMs, 'wv_bin');
      if (b64.length > 0) {
        NetworkPolicyEngine.onMediaSuccess2xx();
      }
      return new BinaryFetchResult(b64.length > 0, b64, 200, b64.length === 0, false, 0, false, b64.length > 0 ? '' : 'empty');
    }
    const errTag: string = rawOutcome.startsWith('ERR:') ? rawOutcome.slice(4) : rawOutcome;
    if (errTag.startsWith('cf_challenge')) {
      const raIdx: number = errTag.indexOf(':ra=');
      const statusSlice: string = errTag.startsWith('cf_challenge:')
        ? (raIdx >= 0 ? errTag.slice('cf_challenge:'.length, raIdx) : errTag.slice('cf_challenge:'.length))
        : '';
      const raRaw: string = raIdx >= 0 ? errTag.slice(raIdx + 4) : '';
      const status: number = Number(statusSlice) || 403;
      DiagnosticLogger.recordMediaObservation(status, binElapsedMs, 'wv_bin');
      const waitMs: number = NetworkPolicyEngine.noteMediaRateLimit(true, raRaw);
      this.noteBackgroundChallenge(false);
      if (status === 429) {
        this.noteChallenge429(Date.now());
      }
      return new BinaryFetchResult(false, '', status, true, true, waitMs, false, errTag);
    }
    if (errTag.startsWith('too_large')) {
      DiagnosticLogger.recordMediaObservation(413, binElapsedMs, 'wv_bin');
      return new BinaryFetchResult(false, '', 413, false, false, 0, true, errTag);
    }
    if (errTag.startsWith('html_response')) {
      const raIdx: number = errTag.indexOf(':ra=');
      const statusSlice: string = errTag.startsWith('html_response:')
        ? (raIdx >= 0 ? errTag.slice('html_response:'.length, raIdx) : errTag.slice('html_response:'.length))
        : '';
      const raRaw: string = raIdx >= 0 ? errTag.slice(raIdx + 4) : '';
      const status: number = Number(statusSlice) || 403;
      const isHtmlChallenge: boolean = status === 403 || status === 429 || status === 503;
      DiagnosticLogger.recordMediaObservation(status, binElapsedMs, 'wv_bin');
      let waitMs: number = 0;
      if (isHtmlChallenge) {
        waitMs = NetworkPolicyEngine.noteMediaRateLimit(true, raRaw);
        this.noteBackgroundChallenge(false);
        if (status === 429) {
          this.noteChallenge429(Date.now());
        }
      }
      return new BinaryFetchResult(false, '', status, isHtmlChallenge, isHtmlChallenge, waitMs, false, errTag);
    }
    if (errTag.startsWith('http_')) {
      const raIdx: number = errTag.indexOf(':ra=');
      const statusPart: string = raIdx >= 0 ? errTag.slice(5, raIdx) : errTag.slice(5);
      const raRaw: string = raIdx >= 0 ? errTag.slice(raIdx + 4) : '';
      const status: number = Number(statusPart) || 0;
      DiagnosticLogger.recordMediaObservation(status, binElapsedMs, 'wv_bin');
      let retryAfterMs: number = raRaw.length > 0 ? NetworkPolicyEngine.parseRetryAfterMs(raRaw, '', '') : 0;
      if (status === 429 || (status >= 500 && raRaw.length > 0)) {
        const mediaWaitMs: number = NetworkPolicyEngine.noteMediaRateLimit(false, raRaw);
        retryAfterMs = Math.max(retryAfterMs, mediaWaitMs);
        if (raRaw.length > 0) {
          NetworkPolicyEngine.recordBackgroundRateLimit(retryAfterMs);
        }
      }
      const transient: boolean = status === 0 || status === 500 || status === 502 || status === 429 || retryAfterMs > 0;
      return new BinaryFetchResult(false, '', status, transient, false, retryAfterMs, status === 413, errTag);
    }
    DiagnosticLogger.recordMediaObservation(0, binElapsedMs, 'wv_bin');
    return new BinaryFetchResult(false, '', 0, true, false, 0, false, errTag);
  }

  async fetchBinaryBase64(url: string): Promise<string> {
    const res: BinaryFetchResult = await this.fetchBinaryBase64Detailed(url);
    return res.ok ? res.base64 : '';
  }

  consumeLocalSvgRasterPayload(reqUrl: string): ArrayBuffer | null {
    const clean: string = reqUrl.split('?')[0].split('#')[0];
    const buf: ArrayBuffer | undefined = this.localSvgRasterPayloads.get(clean);
    if (buf === undefined) {
      return null;
    }
    this.localSvgRasterPayloads.delete(clean);
    return buf;
  }

  async rasterizeSvgToPngBase64(
    svgBuffer: ArrayBuffer,
    targetW: number,
    targetH: number,
    abandoned?: () => boolean
  ): Promise<SvgWebRasterOutcome> {
    if (abandoned?.()) {
      return new SvgWebRasterOutcome(false, '', true, 'cancelled');
    }
    const safeW: number = Math.max(1, Math.min(2048, Math.round(targetW)));
    const safeH: number = Math.max(1, Math.min(2048, Math.round(targetH)));
    if (!this.originReady && this.controller !== null) {
      this.reloadOriginDocument();
    }
    const ready: boolean = await this.waitForOriginReady(6000);
    if (abandoned?.()) {
      return new SvgWebRasterOutcome(false, '', true, 'cancelled');
    }
    const ctrl: webview.WebviewController | null = this.controller;
    if (!ready || !this.originReady || ctrl === null) {
      return new SvgWebRasterOutcome(false, '', true, 'not_ready');
    }
    const reqId: string = 'svg_' + (++this.reqSeq).toString() + '_' + Date.now().toString();
    const localUrl: string = WebBridgeContract.LOCAL_SVG_RASTER_PREFIX + reqId + '.svg';
    this.localSvgRasterPayloads.set(localUrl, svgBuffer);
    let rawOutcome: string = '';
    try {
      const script: string =
        '(function(){var id=' + JSON.stringify(reqId) + ',u=' + JSON.stringify(localUrl) +
        ',w=' + safeW.toString() + ',h=' + safeH.toString() + ';' +
        'window.__lindoActiveHttp=window.__lindoActiveHttp||{};' +
        'window.__lindoCancelHttp=window.__lindoCancelHttp||function(k){var fn=window.__lindoActiveHttp&&window.__lindoActiveHttp[k];if(fn){delete window.__lindoActiveHttp[k];try{fn();}catch(_){}}};' +
        'var done=false;var img=null;var tId=-1;' +
        'function fin(ok,payload){if(done)return;done=true;if(tId>=0){clearTimeout(tId);tId=-1;}' +
        'if(img){try{img.onload=null;img.onerror=null;img.src="";}catch(_){}img=null;}' +
        'if(window.__lindoActiveHttp)delete window.__lindoActiveHttp[id];' +
        'try{window.LinDoJsBridge.onBinaryResult(id,ok,payload);}catch(_){}}' +
        'window.__lindoActiveHttp[id]=function(){fin(false,"cancelled");};' +
        'try{if(!window.location||window.location.origin!=="https://linux.do"){fin(false,"origin_lost");return;}' +
        'tId=setTimeout(function(){fin(false,"timeout");},8500);' +
        'img=new Image();img.decoding="async";' +
        'img.onload=function(){try{var c=document.createElement("canvas");c.width=w;c.height=h;' +
        'var ctx=c.getContext("2d");if(!ctx){fin(false,"svg_canvas_err:no_ctx");return;}' +
        'ctx.clearRect(0,0,w,h);ctx.drawImage(img,0,0,w,h);' +
        'var d=c.toDataURL("image/png");var i=d.indexOf(",");var b64=i>=0?d.slice(i+1):"";' +
        'c.width=1;c.height=1;if(!b64){fin(false,"svg_canvas_err:empty");return;}' +
        'fin(true,b64);}catch(e){fin(false,"svg_canvas_err:"+String(e));}};' +
        'img.onerror=function(){fin(false,"img_err");};' +
        'img.src=u;}catch(e){fin(false,"svg_canvas_err:"+String(e));}})();';

      rawOutcome = await new Promise<string>((resolve: (val: string) => void) => {
        const timerId: number = setTimeout(() => {
          this.pendingBinaryCalls.delete(reqId);
          this.runBridgeScript(ctrl, 'window.__lindoCancelHttp && window.__lindoCancelHttp(' + JSON.stringify(reqId) + ');');
          resolve('ERR:timeout');
        }, 10_000);
        this.pendingBinaryCalls.set(reqId, { resolve: resolve, timerId: timerId });
        this.runBridgeScript(ctrl, script, reqId);
      });
    } finally {
      this.localSvgRasterPayloads.delete(localUrl);
    }

    if (rawOutcome.startsWith('OK:')) {
      const b64: string = rawOutcome.slice(3);
      if (b64.length > 0) {
        return new SvgWebRasterOutcome(true, b64, false, '');
      }
      return new SvgWebRasterOutcome(false, '', false, 'empty');
    }
    const reason: string = rawOutcome.startsWith('ERR:') ? rawOutcome.slice(4) : (rawOutcome.length > 0 ? rawOutcome : 'aborted');
    const isPermanent: boolean = reason === 'img_err' || reason.startsWith('svg_canvas_err') || reason === 'empty';
    return new SvgWebRasterOutcome(false, '', !isPermanent, reason);
  }

  async uploadMultipartBase64(
    fileName: string,
    mimeType: string,
    base64Data: string,
    uploadType: string = 'composer',
    controller?: MarkdownUploadController
  ): Promise<BridgeHttpResponse> {
    if (this.isSigningIn()) {
      return new BridgeHttpResponse(0, '[BRIDGE_DIAG:signing_in] Upload skipped during login handoff');
    }
    const rlRemainMs: number = NetworkPolicyEngine.getServerRateLimitRemainingMs();
    if (rlRemainMs > 0) {
      const remainSec: number = Math.max(1, Math.ceil(rlRemainMs / 1000));
      return new BridgeHttpResponse(
        429,
        '{"errors":["请求较频繁，请等待 ' + remainSec.toString() + ' 秒后再试"],"extras":{"wait_seconds":' + remainSec.toString() + '}}',
        '',
        remainSec.toString()
      );
    }
    const generation: number = this.sessionGen;
    const epoch: number = controller?.currentEpoch() ?? 0;
    const deniedUpload: BridgeHttpResponse | null = await this.ensureWriteSessionReady(false);
    if (deniedUpload !== null) {
      return deniedUpload;
    }
    if (!this.originReady && this.controller !== null) {
      this.reloadOriginDocument();
    }
    const ready: boolean = await this.waitForOriginReady(9000);
    const ctrl: webview.WebviewController | null = this.controller;
    if (!ready || ctrl === null) {
      return new BridgeHttpResponse(0, '[BRIDGE_DIAG:not_ready] Hidden ArkWeb origin not ready');
    }
    await this.acquireAccountReadGate();
    try {
      if (generation !== this.sessionGen || this.isSigningIn() || (controller !== undefined && epoch !== controller.currentEpoch())) {
        return this.staleSessionResponse();
      }
      if (this.sessionChangedWhileQueued()) {
        return new BridgeHttpResponse(0, '[BRIDGE_DIAG:session_uncertain] 登录状态发生变化，上传未发送');
      }
      return await this.dispatchUpload(ctrl, fileName, mimeType, base64Data, uploadType, controller);
    } finally {
      if (controller !== undefined && epoch === controller.currentEpoch()) {
        controller.bindAbort(null);
      }
      this.releaseAccountReadGate();
    }
  }

  private async dispatchUpload(ctrl: webview.WebviewController, fileName: string, mimeType: string,
    base64Data: string, uploadType: string, controller?: MarkdownUploadController): Promise<BridgeHttpResponse> {
    const reqId: string = 'up_' + (++this.reqSeq).toString() + '_' + Date.now().toString();
    const safeUploadType: string = uploadType.trim().length > 0 ? uploadType.trim() : 'composer';
    const dispatchedSessionGen: number = this.sessionGen;
    const rawUploadCookies: string = this.readCookies();
    const dispatchedT: string = ArkWebApiBridge.extractCookieValue(rawUploadCookies, '_t');
    const dispatchedCf: string = ArkWebApiBridge.extractCookieValue(rawUploadCookies, 'cf_clearance');
    const dispatchedVerifyPassSeq: number = this.verifyPassedSeq;
    const dispatchedAtMs: number = Date.now();
    this.inFlightForegroundCount += 1;
    const script: string =
      '(async function(){var id=' + JSON.stringify(reqId) + ';var nativeCsrf=' + JSON.stringify(this.cachedCsrf) + ';var curOwner=' + JSON.stringify(this.csrfOwnerTag) + ';var ut=' + JSON.stringify(safeUploadType) + ';' +
      'window.__lindoActiveHttp=window.__lindoActiveHttp||{};' +
      'window.__lindoCancelHttp=window.__lindoCancelHttp||function(k){var fn=window.__lindoActiveHttp&&window.__lindoActiveHttp[k];if(fn){delete window.__lindoActiveHttp[k];try{fn();}catch(_){}}};' +
      'var ac=new AbortController();var cancelled=false;var reported=false;var dispatched=false;' +
      'window.__lindoActiveHttp[id]=function(){cancelled=true;try{ac.abort();}catch(_){}};' +
      'function rep(st,bd,cf,lo,ra,ray,srv,src,hdrs){if(cancelled||reported)return;reported=true;var rlr=(hdrs&&(hdrs.get("x-ratelimit-reset")||hdrs.get("ratelimit-reset")||hdrs.get("x-rate-limit-reset")))||"";try{window.LinDoJsBridge.onHttpResultDiag(id,st,bd||"",cf||"",ra||"",lo||"",ray||"",srv||"","",src||"target",dispatched,rlr);}catch(_){}}' +
      'try{if(!window.location||window.location.origin!=="https://linux.do"){rep(0,"[BRIDGE_DIAG:origin_lost]","","","","","","local",null);return;}' +
      'var hadPrior=typeof window.__lindoCsrfCookieOwner==="string";' +
      'var ownerChanged=hadPrior&&window.__lindoCsrfCookieOwner!==curOwner;' +
      'if(window.__lindoCsrfCookieOwner!==curOwner){if(ownerChanged){window.__lindoCsrf=null;window.__lindoCsrfPromise=null;window.__lindoIgnoreDomCsrf=true;}window.__lindoCsrfCookieOwner=curOwner;}' +
      'if(nativeCsrf&&!ownerChanged&&!window.__lindoCsrf){window.__lindoCsrf=nativeCsrf;}' +
      'async function getCsrf(force){if(!force&&window.__lindoCsrf)return {ok:true,csrf:window.__lindoCsrf};' +
      'if(!force&&!window.__lindoIgnoreDomCsrf){var m=document.querySelector("meta[name=csrf-token]");var mv=m?m.getAttribute("content")||"":"";if(mv)return {ok:true,csrf:mv};}' +
      'var cr=await fetch("https://linux.do/session/csrf.json",{credentials:"include",cache:"no-store",signal:ac.signal,headers:{"X-Requested-With":"XMLHttpRequest","Accept":"application/json"}});' +
      'var ccf=(cr.headers&&cr.headers.get("cf-mitigated"))||"";var cray=(cr.headers&&cr.headers.get("cf-ray"))||"";var csrv=(cr.headers&&cr.headers.get("server"))||"";var cra=(cr.headers&&cr.headers.get("Retry-After"))||"";var clo=(cr.headers&&cr.headers.get("discourse-logged-out"))||"";' +
      'if(!cr.ok||ccf){var ctxt=await cr.text();return {ok:false,st:cr.status,bd:ctxt,cf:ccf,lo:clo,ra:cra,ray:cray,srv:csrv,hdrs:cr.headers};}' +
      'var cj=await cr.json();var tok=cj&&cj.csrf?cj.csrf:"";if(tok){window.__lindoCsrf=tok;window.__lindoIgnoreDomCsrf=false;if(window.LinDoJsBridge&&window.LinDoJsBridge.onCsrfTokenUpdated)window.LinDoJsBridge.onCsrfTokenUpdated(tok);return {ok:true,csrf:tok};}' +
      'return {ok:false,st:0,bd:"[BRIDGE_DIAG:csrf_failed] phase=upload_csrf",cf:"",lo:"",ra:"",ray:"",srv:"",hdrs:null};}' +
      'var b64=' + JSON.stringify(base64Data) + ';var bin=atob(b64);var arr=new Uint8Array(bin.length);for(var i=0;i<bin.length;i++)arr[i]=bin.charCodeAt(i);' +
      'var blob=new Blob([arr],{type:' + JSON.stringify(mimeType) + '});var fname=' + JSON.stringify(fileName) + ';' +
      'for(var attempt=0;attempt<2;attempt++){' +
      'var cRes=await getCsrf(attempt>0);if(!cRes.ok){rep(cRes.st,cRes.bd,cRes.cf,cRes.lo,cRes.ra,cRes.ray,cRes.srv,"csrf",cRes.hdrs);return;}' +
      'var fd=new FormData();fd.append("upload_type",ut);fd.append("type",ut);fd.append("synchronous","true");fd.append("files[]",blob,fname);' +
      'dispatched=true;' +
      'var res=await fetch("https://linux.do/uploads.json",{method:"POST",credentials:"include",signal:ac.signal,headers:{"X-Requested-With":"XMLHttpRequest","Accept":"application/json","X-CSRF-Token":cRes.csrf},body:fd});' +
      'var txt=await res.text();var cf=(res.headers&&res.headers.get("cf-mitigated"))||"";var ray=(res.headers&&res.headers.get("cf-ray"))||"";var srv=(res.headers&&res.headers.get("server"))||"";var ra=(res.headers&&res.headers.get("Retry-After"))||"";var lo=(res.headers&&res.headers.get("discourse-logged-out"))||"";' +
      'var badCsrf=!cf&&(res.status===403||res.status===422)&&/csrf|invalid authenticity token|bad csrf/i.test(txt);' +
      'if(badCsrf){window.__lindoCsrf=null;window.__lindoIgnoreDomCsrf=true;if(window.LinDoJsBridge&&window.LinDoJsBridge.onCsrfTokenUpdated)window.LinDoJsBridge.onCsrfTokenUpdated("");if(attempt===0)continue;}' +
      'rep(res.status,txt,cf,lo,ra,ray,srv,"target",res.headers);return;}' +
      '}catch(e){rep(0,"[BRIDGE_DIAG:upload_err] "+String(e),"","","","","","local",null);}finally{if(window.__lindoActiveHttp)delete window.__lindoActiveHttp[id];}})();';

    let response: BridgeHttpResponse;
    try {
      response = await new Promise<BridgeHttpResponse>((resolve: (resp: BridgeHttpResponse) => void) => {
        const timerId: number = setTimeout(() => {
          this.pendingCalls.delete(reqId);
          this.runBridgeScript(ctrl, 'window.__lindoCancelHttp && window.__lindoCancelHttp(' + JSON.stringify(reqId) + ');');
          resolve(new BridgeHttpResponse(0, '[BRIDGE_DIAG:native_timeout] Upload timeout'));
        }, 95000);
        this.pendingCalls.set(reqId, {
          resolve: resolve,
          timerId: timerId,
          isBackground: false,
          isRead: false,
          url: 'https://linux.do/uploads.json',
          createdAtMs: dispatchedAtMs
        });
        controller?.bindAbort(() => {
          if (this.pendingCalls.delete(reqId)) {
            clearTimeout(timerId);
            this.runBridgeScript(ctrl, 'window.__lindoCancelHttp && window.__lindoCancelHttp(' + JSON.stringify(reqId) + ');');
            resolve(new BridgeHttpResponse(0, '[BRIDGE_DIAG:upload_cancelled]'));
          }
        });
        this.runBridgeScript(ctrl, script, reqId);
      });
    } finally {
      this.inFlightForegroundCount = Math.max(0, this.inFlightForegroundCount - 1);
      this.lastForegroundFinishedAtMs = Date.now();
    }

    if (dispatchedSessionGen !== this.sessionGen) {
      return this.staleSessionResponse();
    }
    const elapsedMs: number = Math.max(0, Date.now() - dispatchedAtMs);
    const isChallenged: boolean = response.isCloudflareChallenge();
    if (WebBridgeContract.requiresExternalStickyRotateForLocal502(response.status, response.body)) {
      EchGatewayBridge.rotateStickyIp();
    }
    if (response.status >= 200 && response.status < 300 && !isChallenged) {
      this.lastCsrfClearAtMs = 0;
      this.clearBackgroundChallengeCooldown(true);
      NetworkPolicyEngine.clearChallenge429BackoffOnVerifyPass();
      this.rehabilitateSoft429IfConfirmed();
      DiagnosticLogger.recordHttpObservation('POST', 'https://linux.do/uploads.json', response.status, elapsedMs, 'ArkWeb', false, false);
    } else {
      if (isChallenged) {
        if (response.status === 429) {
          const upAction: ForegroundChallenge429Result = NetworkPolicyEngine.handleForegroundChallenge429(
            429,
            response.body,
            response.retryAfter,
            true,
            Date.now(),
            'https://linux.do/uploads.json'
          );
          if (upAction.kind === 'short_cooldown' || upAction.kind === 'escalate_passive_attention') {
            const markedSoft: boolean = upAction.sessionHits >= 2;
            if (markedSoft && dispatchedVerifyPassSeq === this.verifyPassedSeq && dispatchedCf.length > 0) {
              this.noteChallengedClearance(dispatchedCf, true);
            }
            this.noteBackgroundChallenge(true);
            this.noteChallenge429(Date.now());
            DiagnosticLogger.info(
              'NETWORK',
              'SiteVerify',
              'Foreground upload challenge-429 (request=' + reqId.slice(0, 8) +
                ', backoffMs=' + upAction.cooldownMs.toString() +
                ', hits=' + upAction.consecutiveHits.toString() + '/' + upAction.sessionHits.toString() +
                ', markedChallenged=' + (markedSoft ? 'true' : 'false') + ')'
            );
          } else {
            const waitMs: number = NetworkPolicyEngine.parseRetryAfterMs(response.retryAfter, response.rateLimitReset, response.body);
            NetworkPolicyEngine.recordServerRateLimit(waitMs);
          }
        } else {
          if (dispatchedVerifyPassSeq === this.verifyPassedSeq && dispatchedCf.length > 0) {
            this.noteChallengedClearance(dispatchedCf, false);
          }
          NetworkPolicyEngine.noteCfChallenge();
          this.noteBackgroundChallenge(true);
        }
      }
      if (response.responseSource === 'csrf' && (response.status === 429 || response.status === 503 || isChallenged)) {
        this.lastCsrfClearAtMs = Date.now();
      }
      if (!isChallenged && response.status === 429) {
        if (response.body.trim().startsWith('{') &&
          (response.responseSource === 'target' || response.responseSource === 'csrf')) {
          NetworkPolicyEngine.onTrue429();
        } else {
          const waitMs: number = NetworkPolicyEngine.parseRetryAfterMs(response.retryAfter, response.rateLimitReset, response.body);
          NetworkPolicyEngine.recordServerRateLimit(waitMs);
        }
      }
      if (!isChallenged) {
        const loggedOutHdr: boolean = response.loggedOutHeader.toLowerCase() === 'true';
        const jsonNotLoggedIn: boolean = response.status === 403 && response.body.includes('not_logged_in');
        const currentT: string = ArkWebApiBridge.extractCookieValue(this.readCookies(), '_t');
        if (
          (response.status === 401 || loggedOutHdr || jsonNotLoggedIn) &&
          dispatchedSessionGen === this.sessionGen &&
          !this.isSigningIn() &&
          !this.isVerifying() &&
          this.csrfOwnerTag !== 'guest' &&
          dispatchedT.length > 0 &&
          (currentT.length === 0 || dispatchedT === currentT)
        ) {
          this.verifySessionExpiryInBackground(false, dispatchedSessionGen, this.csrfOwnerTag, dispatchedT);
        }
      }
      DiagnosticLogger.recordHttpFailure('POST', 'https://linux.do/uploads.json', response.status, elapsedMs, 'ArkWeb', '', isChallenged, false);
    }
    return response;
  }

  abortPendingBackgroundRequests(): number {
    const ctrl: webview.WebviewController | null = this.controller;
    const keys: string[] = [];
    this.pendingCalls.forEach((val: PendingHttpCall, key: string) => {
      if (val.isBackground && val.isRead) {
        keys.push(key);
      }
    });
    let aborted: number = 0;
    for (let i = 0; i < keys.length; i++) {
      const key: string = keys[i];
      const pending: PendingHttpCall | undefined = this.pendingCalls.get(key);
      if (pending !== undefined) {
        clearTimeout(pending.timerId);
        this.pendingCalls.delete(key);
        if (ctrl !== null) {
          this.runBridgeScript(ctrl, 'window.__lindoCancelHttp && window.__lindoCancelHttp(' + JSON.stringify(key) + ');');
        }
        pending.resolve(new BridgeHttpResponse(0, '[BRIDGE_DIAG:app_paused] bg_aborted'));
        aborted += 1;
      }
    }
    const binKeys: string[] = [];
    this.pendingBinaryCalls.forEach((_val: PendingBinaryCall, key: string) => {
      binKeys.push(key);
    });
    for (let i = 0; i < binKeys.length; i++) {
      const key: string = binKeys[i];
      const pendingBin: PendingBinaryCall | undefined = this.pendingBinaryCalls.get(key);
      if (pendingBin !== undefined) {
        clearTimeout(pendingBin.timerId);
        this.pendingBinaryCalls.delete(key);
        if (ctrl !== null) {
          this.runBridgeScript(ctrl, 'window.__lindoCancelHttp && window.__lindoCancelHttp(' + JSON.stringify(key) + ');');
        }
        pendingBin.resolve('');
        aborted += 1;
      }
    }
    aborted += LindoDiscourseClient.cancelPendingBackgroundReads('app_paused');
    if (aborted > 0) {
      DiagnosticLogger.info('NETWORK', 'ApiBridge', 'Aborted ' + aborted.toString() + ' pending background/binary calls on pause');
    }
    return aborted;
  }

  /**
   * 恢复前台时清理暂停期间滞留的陈旧挂起请求，并在深度休眠 ≥ 300s 时触发隐蔽桥接重建（对齐 Android `MainActivity.onResume` + `ApiWebViewRecyclePolicy`）。
   */
  reapStaleRequests(pauseMs: number): number {
    let reaped: number = 0;
    const nowMs: number = Date.now();
    if (pauseMs >= 15_000) {
      const ctrl: webview.WebviewController | null = this.controller;
      const staleKeys: string[] = [];
      this.pendingCalls.forEach((val: PendingHttpCall, key: string) => {
        const ageMs: number = nowMs - val.createdAtMs;
        const maxAgeMs: number = (val.isRead || val.isBackground) ? 12_000 : 20_000;
        if (ageMs >= maxAgeMs) {
          staleKeys.push(key);
        }
      });
      for (let i = 0; i < staleKeys.length; i++) {
        const key: string = staleKeys[i];
        const pending: PendingHttpCall | undefined = this.pendingCalls.get(key);
        if (pending !== undefined) {
          clearTimeout(pending.timerId);
          this.pendingCalls.delete(key);
          if (ctrl !== null) {
            this.runBridgeScript(ctrl, 'window.__lindoCancelHttp && window.__lindoCancelHttp(' + JSON.stringify(key) + ');');
          }
          pending.resolve(new BridgeHttpResponse(0, '[BRIDGE_DIAG:stale_after_pause] pausedMs=' + pauseMs.toString()));
          reaped += 1;
        }
      }
      reaped += LindoDiscourseClient.reapStalePending(pauseMs);
      if (reaped > 0) {
        DiagnosticLogger.info('NETWORK', 'ApiBridge', 'Reaped ' + reaped.toString() + ' stale requests after pause=' + pauseMs.toString() + 'ms');
      }
    }
    if (pauseMs >= ArkWebApiBridge.LONG_PAUSE_RECYCLE_THRESHOLD_MS) {
      const pausedAtMs: number = nowMs - pauseMs;
      const alreadyRecycledSincePause: boolean = this.lastRecycleAtMs > 0 &&
        (this.lastRecycleAtMs >= pausedAtMs || (nowMs - this.lastRecycleAtMs) < ArkWebApiBridge.SAME_ROUTE_RECYCLE_COALESCE_WINDOW_MS);
      if (!alreadyRecycledSincePause && !HarmonyLindoWebViewHost.shared().isAsyncBridgeReady()) {
        this.recycleHiddenBridge('long_resume_recycle');
      }
    }
    return reaped;
  }

  /**
   * 回收并刷新常驻隐蔽 ArkWeb 桥接上下文（带 5s 同路由合流防抖，对齐 `ApiWebViewRecyclePolicy`）。
   */
  recycleHiddenBridge(reason: string): void {
    const nowMs: number = Date.now();
    const routeSig: string =
      'mode=' + EchGatewayBridge.getActiveRouteMode() +
      ':port=' + EchGatewayBridge.getListenPort().toString() +
      ':vpn=' + (EchGatewayBridge.hasVpnDetected() ? '1' : '0') +
      ':fake=' + (EchGatewayBridge.isFakeIpDetected() ? '1' : '0');

    const isSameRouteCoalesce: boolean =
      (reason.startsWith('net') || reason === 'long_resume_recycle' || reason === 'long_pause_resume') &&
      this.originReady &&
      this.controller !== null &&
      routeSig === this.lastRecycleRouteSig &&
      this.lastRecycleAtMs > 0 &&
      (nowMs - this.lastRecycleAtMs) < ArkWebApiBridge.SAME_ROUTE_RECYCLE_COALESCE_WINDOW_MS;
    if (isSameRouteCoalesce) {
      return;
    }

    this.lastRecycleAtMs = nowMs;
    this.lastRecycleRouteSig = routeSig;
    DiagnosticLogger.info(
      'NETWORK',
      'ApiBridge',
      'Recycling hidden ArkWeb bridge (reason=' + reason +
        ', proxyOverride=' + EchGatewayBridge.proxyOverrideDiagnosticTag() + ', ' + routeSig + ')'
    );
    this.abortAllPending('recycle_' + reason);
    this.cachedCsrf = '';
    this.lastCsrfClearAtMs = 0;
    if (this.onRecycleCallback !== null) {
      try {
        this.onRecycleCallback(reason);
      } catch (_err) {
        // ignore recycle hook error
      }
    }
    this.reloadOriginDocument(true);
  }

  abortAllPending(reason: string): void {
    this.localSvgRasterPayloads.clear();
    LindoDiscourseClient.cancelAllPending(reason);
    const ctrl: webview.WebviewController | null = this.controller;
    const keys: string[] = [];
    this.pendingCalls.forEach((_val: PendingHttpCall, key: string) => {
      keys.push(key);
    });
    for (let i = 0; i < keys.length; i++) {
      const key: string = keys[i];
      const pending: PendingHttpCall | undefined = this.pendingCalls.get(key);
      if (pending !== undefined) {
        clearTimeout(pending.timerId);
        this.pendingCalls.delete(key);
        if (ctrl !== null) {
          this.runBridgeScript(ctrl, 'window.__lindoCancelHttp && window.__lindoCancelHttp(' + JSON.stringify(key) + ');');
        }
        pending.resolve(new BridgeHttpResponse(0, '[BRIDGE_DIAG:aborted] ' + reason));
      }
    }
    const binKeys: string[] = [];
    this.pendingBinaryCalls.forEach((_val: PendingBinaryCall, key: string) => {
      binKeys.push(key);
    });
    for (let i = 0; i < binKeys.length; i++) {
      const key: string = binKeys[i];
      const pendingBin: PendingBinaryCall | undefined = this.pendingBinaryCalls.get(key);
      if (pendingBin !== undefined) {
        clearTimeout(pendingBin.timerId);
        this.pendingBinaryCalls.delete(key);
        if (ctrl !== null) {
          this.runBridgeScript(ctrl, 'window.__lindoCancelHttp && window.__lindoCancelHttp(' + JSON.stringify(key) + ');');
        }
        pendingBin.resolve('');
      }
    }
  }

  static extractAllCookieValues(rawCookieHeader: string, targetName: string): string[] {
    const out: string[] = [];
    if (rawCookieHeader.trim().length === 0) {
      return out;
    }
    const segments: string[] = rawCookieHeader.split(';');
    for (let i = 0; i < segments.length; i++) {
      const seg: string = segments[i].trim();
      const eq: number = seg.indexOf('=');
      if (eq > 0 && seg.slice(0, eq).trim() === targetName) {
        const val: string = seg.slice(eq + 1).trim();
        if (val.length > 0) {
          out.push(val);
        }
      }
    }
    return out;
  }

  static extractCookieValue(rawCookieHeader: string, targetName: string): string {
    const all: string[] = ArkWebApiBridge.extractAllCookieValues(rawCookieHeader, targetName);
    return all.length > 0 ? all[all.length - 1] : '';
  }
}
