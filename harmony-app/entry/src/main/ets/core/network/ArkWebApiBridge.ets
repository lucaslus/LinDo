import { webview } from '@kit.ArkWeb';
import { connection } from '@kit.NetworkKit';
import { DiagnosticLogger } from '../diagnostics/DiagnosticLogger';
import { SessionStore } from '../storage/SessionStore';
import { EchGatewayBridge } from './EchGatewayBridge';
import {
  AttemptBudget,
  ForegroundChallenge429Result,
  NetworkPolicyEngine,
  PriorityPermit,
  RequestPriority
} from './NetworkPolicyEngine';
import {
  BridgeHttpRequestConfig,
  BridgeHttpResponse,
  BridgeTimeoutBudget,
  WebBridgeContract
} from './WebBridgeContract';

export type ChallengeLoopNetworkEnv = 'side_router_fake_ip' | 'local_vpn' | 'system_proxy' | 'direct';
export type ChallengeRejectionAction = 'none' | 'level1_reset' | 'circuit_break';

export const VERIFY_LOOP_GUIDE_URL: string = 'https://lucaslus.github.io/LinDo/docs/verification/#proxy-verify-loop';

export const POST_CHALLENGE_SETTLE_WINDOW_MS: number = 1250;
export const POST_CHALLENGE_SETTLE_MAX_BUDGET_MS: number = 2500;
export const POST_CHALLENGE_SETTLE_POLL_MS: number = 250;

/**
 * 验证通过后的 `cf_clearance` 稳定收敛跟踪器（对齐 Android `ClearanceSettleTracker`）：
 * 等待一个全新（不在验证前初始集合中）的 `cf_clearance` 稳定持续 1250ms（总预算上限 2500ms），
 * 避免在 Cloudflare 最终跳转轮转 Cookie 尚未落盘时过早关闭验证弹窗。
 */
export class ClearanceSettleTracker {
  private initialCleanSet: Set<string> = new Set<string>();
  private startedAtMs: number;
  private settleWindowMs: number;
  private maxBudgetMs: number;
  private lastObserved: string = '';
  private stableSinceMs: number;

  constructor(
    initialClearances: string[],
    startedAtMs: number,
    settleWindowMs: number = POST_CHALLENGE_SETTLE_WINDOW_MS,
    maxBudgetMs: number = POST_CHALLENGE_SETTLE_MAX_BUDGET_MS
  ) {
    for (let i = 0; i < initialClearances.length; i++) {
      const cleaned: string = initialClearances[i].trim();
      if (cleaned.length > 0) {
        this.initialCleanSet.add(cleaned);
      }
    }
    this.startedAtMs = startedAtMs;
    this.settleWindowMs = settleWindowMs;
    this.maxBudgetMs = maxBudgetMs;
    this.stableSinceMs = startedAtMs;
  }

  evaluateAll(observedClearances: string[], nowMs: number): boolean {
    if ((nowMs - this.startedAtMs) >= this.maxBudgetMs) {
      return true;
    }
    const cleaned: string[] = [];
    for (let i = 0; i < observedClearances.length; i++) {
      const t: string = observedClearances[i].trim();
      if (t.length > 0) {
        cleaned.push(t);
      }
    }
    if (cleaned.length === 0) {
      this.lastObserved = '';
      this.stableSinceMs = nowMs;
      return false;
    }
    let fresh: string = '';
    for (let i = cleaned.length - 1; i >= 0; i--) {
      if (!this.initialCleanSet.has(cleaned[i])) {
        fresh = cleaned[i];
        break;
      }
    }
    if (fresh.length === 0) {
      this.lastObserved = cleaned[cleaned.length - 1];
      this.stableSinceMs = nowMs;
      return false;
    }
    if (fresh !== this.lastObserved) {
      this.lastObserved = fresh;
      this.stableSinceMs = nowMs;
      return false;
    }
    return (nowMs - this.stableSinceMs) >= this.settleWindowMs;
  }
}

class VerifyTraceHit {
  id: string;
  window: number;
  at: number;

  constructor(id: string, window: number, at: number) {
    this.id = id;
    this.window = window;
    this.at = at;
  }
}

class VerificationReadTrace {
  private pending: Map<string, VerifyTraceHit> = new Map<string, VerifyTraceHit>();
  private static readonly RETENTION_MS: number = 10 * 60_000;
  private static readonly RAY_RE: RegExp = /^[a-fA-F0-9]{12,24}(?:-[A-Za-z0-9]{2,8})?$/;

  recentForegroundRequests(now: number): string[] {
    const out: string[] = [];
    this.pending.forEach((hit: VerifyTraceHit, key: string) => {
      if (!key.startsWith('bg:') && now - hit.at <= VerificationReadTrace.RETENTION_MS) {
        out.push(hit.id);
      }
    });
    return out.length > 4 ? out.slice(out.length - 4) : out;
  }

  observe(
    url: string,
    background: boolean,
    id: string,
    window: number,
    dispatchedAt: number,
    now: number,
    status: number,
    challenged: boolean,
    cfRay: string
  ): string {
    const staleKeys: string[] = [];
    this.pending.forEach((hit: VerifyTraceHit, key: string) => {
      if (now - hit.at > VerificationReadTrace.RETENTION_MS) {
        staleKeys.push(key);
      }
    });
    for (let i = 0; i < staleKeys.length; i++) {
      this.pending.delete(staleKeys[i]);
    }
    if (!challenged && this.pending.size === 0) {
      return '';
    }
    if (!url.startsWith('https://linux.do/')) {
      return '';
    }
    const routePart: string = url.slice('https://linux.do/'.length).split('?')[0].split('/')[0];
    let label: string = '';
    if (routePart === 't') {
      label = 'topic';
    } else if (routePart === 'notifications.json') {
      label = 'notifications';
    } else if (routePart === 'chat') {
      label = 'chat';
    } else if (routePart === 'user_actions.json') {
      label = 'activity';
    } else if (routePart === 'u') {
      label = 'user';
    } else if (
      routePart === 'latest.json' || routePart === 'new.json' ||
      routePart === 'unread.json' || routePart === 'top.json' || routePart === 'hot.json'
    ) {
      label = 'feed';
    } else {
      return '';
    }
    const key: string = (background ? 'bg:' : 'fg:') + url;
    const prev: VerifyTraceHit | undefined = this.pending.get(key);
    if (prev !== undefined && (dispatchedAt <= prev.at || window < prev.window)) {
      return '';
    }
    if (prev === undefined && !challenged) {
      return '';
    }
    this.pending.delete(key);
    if (challenged) {
      if (this.pending.size >= 32) {
        const iter = this.pending.keys().next();
        if (!iter.done) {
          this.pending.delete(iter.value);
        }
      }
      this.pending.set(key, new VerifyTraceHit(id, window, now));
    }
    const ray: string = VerificationReadTrace.RAY_RE.test(cfRay.trim()) ? cfRay.trim() : 'none';
    const result: string = prev === undefined ? 'challenge' : 'next_same_get';
    return 'event=' + result + ' request=' + id + ' previous=' + (prev !== undefined ? prev.id : 'none') +
      ' route=' + label + ' bg=' + (background ? 'true' : 'false') + ' window=' + window.toString() +
      ' previousWindow=' + (prev !== undefined ? prev.window : 0).toString() +
      ' status=' + status.toString() + ' challenge=' + (challenged ? 'true' : 'false') +
      ' ray=' + ray + ' gapMs=' + (prev !== undefined ? (now - prev.at) : 0).toString();
  }
}

interface PendingHttpCall {
  resolve: (resp: BridgeHttpResponse) => void;
  timerId: number;
  isBackground: boolean;
  isRead: boolean;
  createdAtMs: number;
}

interface PendingBinaryCall {
  resolve: (b64: string) => void;
  timerId: number;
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
    targetDispatched: boolean
  ): void {
    const resp: BridgeHttpResponse = new BridgeHttpResponse(
      status,
      body,
      cfMitigated,
      retryAfter,
      loggedOutHeader,
      cfRay,
      serverHdr,
      csrfSrc,
      responseSource,
      targetDispatched
    );
    this.owner.completeHttpRequest(reqId, resp);
  }

  onCsrfTokenUpdated(token: string): void {
    this.owner.updateCachedCsrf(token);
  }

  onBinaryResult(reqId: string, ok: boolean, dataOrErr: string): void {
    this.owner.completeBinaryRequest(reqId, ok, dataOrErr);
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
  readonly proxyMethodList: string[] = ['onHttpResultDiag', 'onCsrfTokenUpdated', 'onBinaryResult'];

  private static readonly COOKIE_MAX_AGE_ATTR: string = '; Path=/; Secure; HttpOnly; SameSite=Lax; Max-Age=5184000';
  private static readonly CSRF_COOLDOWN_MS: number = 30_000;
  private static readonly POST_FOREGROUND_BG_GATE_MS: number = 3_000;
  private static readonly PASS_WINDOW_MS: number = 15 * 60_000;
  private static readonly POST_PASS_429_WINDOW_MS: number = 10 * 60_000;
  private static readonly LOOP_DISMISS_TTL_MS: number = 24 * 3600_000;
  private static readonly AUTO_RESET_COOLDOWN_MS: number = 10 * 60_000;
  private static readonly LONG_PAUSE_RECYCLE_THRESHOLD_MS: number = 300_000;
  private static readonly SAME_ROUTE_RECYCLE_COALESCE_WINDOW_MS: number = 5_000;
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

  private controller: webview.WebviewController | null = null;
  private originReady: boolean = false;
  private originReloadInFlight: boolean = false;
  private originReloadSafetyTimerId: number = -1;
  private originReadyWaiters: Array<(ok: boolean) => void> = [];
  private pendingCalls: Map<string, PendingHttpCall> = new Map<string, PendingHttpCall>();
  private pendingBinaryCalls: Map<string, PendingBinaryCall> = new Map<string, PendingBinaryCall>();
  private reqSeq: number = 0;
  private sessionGen: number = 0;
  private cachedCsrf: string = '';
  private lastCsrfClearAtMs: number = 0;
  private cachedUserAgent: string = '';
  private csrfOwnerTag: string = 'guest';
  private onChallengeDetected: (() => void) | null = null;
  private onLoopHintChanged: ((visible: boolean) => void) | null = null;
  private onSessionExpired: (() => void) | null = null;
  private onPauseStateChanged: ((paused: boolean) => void) | null = null;
  private onRecycleCallback: ((reason: string) => void) | null = null;
  private bridgePaused: boolean = false;
  private lastRecycleAtMs: number = 0;
  private lastRecycleRouteSig: string = '';
  private backgroundChallengeUntilMs: number = 0;
  private inFlightForegroundCount: number = 0;
  private lastForegroundFinishedAtMs: number = 0;
  private unresolvedWriteChallenge: boolean = false;
  private writeChallengeStreak: number = 0;
  private challengedClearances: Set<string> = new Set<string>();
  private verificationWindowSeq: number = 0;
  private passTimesMs: number[] = [];
  private challenge429TimesMs: number[] = [];
  private lastPassAtMs: number = 0;
  private loopActive: boolean = false;
  private loopHintVisibleState: boolean = false;
  private sessionCheckInFlight: boolean = false;
  private readTrace: VerificationReadTrace = new VerificationReadTrace();

  // Cross-modal ClearanceRejectionTracker (对齐 Android AndroidVerificationEnginePolicy.ClearanceRejectionTracker)
  private lastAutoResetAtMs: number = 0;
  private rejectionLastClearanceTag: string = '';
  private rejectionFreshCount: number = 0;
  private rejectionResetAttempted: boolean = false;
  private rejectionCircuitBroken: boolean = false;

  // AccountSessionGate RW-barrier (对齐 Android SavedAccounts.kt AccountSessionGate)
  private accountGateReaders: number = 0;
  private accountGateWriterActive: boolean = false;
  private accountGatePendingWriters: number = 0;
  private accountGateReaderWaiters: Array<() => void> = [];
  private accountGateWriterWaiters: Array<() => void> = [];

  private constructor() {
    this.proxyObject = new LinDoJsBridgeProxy(this);
  }

  setChallengeHandler(handler: (() => void) | null): void {
    this.onChallengeDetected = handler;
  }

  setLoopHintHandler(handler: ((visible: boolean) => void) | null): void {
    this.onLoopHintChanged = handler;
  }

  setSessionExpiredHandler(handler: (() => void) | null): void {
    this.onSessionExpired = handler;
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

  setBridgePaused(paused: boolean): void {
    if (this.bridgePaused === paused) {
      return;
    }
    this.bridgePaused = paused;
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

  seedChallengeRejectionInitialTag(tag: string = ''): void {
    const effective: string = tag.trim().length > 0 ? tag.trim() : this.getCurrentClearanceTag();
    this.rejectionLastClearanceTag = effective === 'none' ? '' : effective;
  }

  canRunCrossModalAutoReset(nowMs: number = Date.now()): boolean {
    if (this.lastAutoResetAtMs <= 0) {
      return true;
    }
    const elapsed: number = nowMs - this.lastAutoResetAtMs;
    return elapsed < 0 || elapsed >= ArkWebApiBridge.AUTO_RESET_COOLDOWN_MS;
  }

  markCrossModalAutoReset(nowMs: number = Date.now()): void {
    this.lastAutoResetAtMs = nowMs;
    this.rejectionResetAttempted = true;
    this.rejectionFreshCount = 0;
    this.rejectionLastClearanceTag = '';
  }

  /**
   * 跨弹窗 `ClearanceRejectionTracker`（对齐 Android `AndroidVerificationEnginePolicy.ClearanceRejectionTracker`）：
   * - 仅统计「新签发的不同 `cf_clearance` 指纹」连续被拒次数，重复同一票据不计次；
   * - 连续 2 张新票据被拒且不在 10 分钟跨弹窗冷却窗内 -> 返回 `'level1_reset'`；
   * - 已重置过或仍在 10 分钟冷却窗内再拒 2 张新票据 -> 返回 `'circuit_break'` 立即熔断止损。
   */
  recordChallengeRejection(clearanceTag: string): ChallengeRejectionAction {
    if (this.rejectionCircuitBroken) {
      return 'circuit_break';
    }
    const cleanTag: string = clearanceTag.trim();
    if (cleanTag.length === 0 || cleanTag === 'none') {
      this.rejectionLastClearanceTag = '';
      return 'none';
    }
    if (cleanTag === this.rejectionLastClearanceTag) {
      return 'none';
    }
    this.rejectionLastClearanceTag = cleanTag;
    this.rejectionFreshCount += 1;
    if (this.rejectionFreshCount >= 2) {
      if (!this.rejectionResetAttempted && this.canRunCrossModalAutoReset()) {
        this.rejectionResetAttempted = true;
        this.rejectionFreshCount = 0;
        this.rejectionLastClearanceTag = '';
        return 'level1_reset';
      }
      this.rejectionCircuitBroken = true;
      return 'circuit_break';
    }
    return 'none';
  }

  clearChallengeRejectionTracker(): void {
    this.rejectionLastClearanceTag = '';
    this.rejectionFreshCount = 0;
    this.rejectionResetAttempted = false;
    this.rejectionCircuitBroken = false;
  }

  clearManualRecoveryCooldowns(): void {
    this.backgroundChallengeUntilMs = 0;
    this.unresolvedWriteChallenge = false;
    this.writeChallengeStreak = 0;
    this.lastCsrfClearAtMs = 0;
    this.challengedClearances.clear();
    this.clearChallengeRejectionTracker();
    NetworkPolicyEngine.prepareForManualRecovery();
    this.ensureOriginLoaded();
    DiagnosticLogger.info('NETWORK', 'ApiBridge', 'Cleared manual recovery cooldowns');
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

  /**
   * 账号切换读写隔离屏障（对齐 Android `SavedAccounts.kt` `AccountSessionGate`）：
   * 阻塞新请求并排空在途请求后再执行 Cookie 切换，避免跨账号请求串号污染。
   */
  async runUnderAccountSwitchGate<T>(fn: () => Promise<T>): Promise<T> {
    this.accountGatePendingWriters += 1;
    try {
      if (this.accountGateWriterActive || this.accountGateReaders > 0) {
        await new Promise<void>((resolve: () => void) => {
          let settled: boolean = false;
          const wake = (): void => {
            if (!settled) {
              settled = true;
              clearTimeout(safetyTimer);
              resolve();
            }
          };
          const safetyTimer: number = setTimeout(() => {
            const idx: number = this.accountGateWriterWaiters.indexOf(wake);
            if (idx >= 0) {
              this.accountGateWriterWaiters.splice(idx, 1);
            }
            wake();
          }, 4000);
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
              webview.WebCookieManager.configCookieSync(origin, specs[s], false, true);
            } catch (_cfgErr) {
              // ignore individual spec failures
            }
          }
        });
      }
      await webview.WebCookieManager.saveCookieAsync();
    } catch (_err) {
      // ignore subdomain cleanup errors
    }
  }

  isLoopHintVisible(): boolean {
    return this.loopHintVisibleState;
  }

  getVerificationWindow(): number {
    return this.verificationWindowSeq;
  }

  bumpVerificationWindow(): number {
    this.verificationWindowSeq += 1;
    return this.verificationWindowSeq;
  }

  recentForegroundVerifyRequests(): string[] {
    return this.readTrace.recentForegroundRequests(Date.now());
  }

  noteChallengedClearance(token: string = ''): void {
    const trimmed: string = token.trim();
    if (trimmed.length > 0) {
      this.challengedClearances.add(trimmed);
    }
    const vals: string[] = ArkWebApiBridge.extractAllCookieValues(this.readCookies(), 'cf_clearance');
    for (let i = 0; i < vals.length; i++) {
      this.challengedClearances.add(vals[i]);
    }
  }

  getChallengedClearance(): string {
    const vals: string[] = ArkWebApiBridge.extractAllCookieValues(this.readCookies(), 'cf_clearance');
    for (let i = 0; i < vals.length; i++) {
      if (this.challengedClearances.has(vals[i])) {
        return vals[i];
      }
    }
    return '';
  }

  hasHealthyUnchallengedClearance(): boolean {
    const vals: string[] = ArkWebApiBridge.extractAllCookieValues(this.readCookies(), 'cf_clearance');
    if (vals.length !== 1) {
      return false;
    }
    return !this.challengedClearances.has(vals[0]);
  }

  readCurrentClearanceValues(): string[] {
    return ArkWebApiBridge.extractAllCookieValues(this.readCookies(), 'cf_clearance');
  }

  async flushCookiesAsync(): Promise<void> {
    try {
      await webview.WebCookieManager.saveCookieAsync();
    } catch (_err) {
      // ignore flush errors
    }
  }

  async sanitizeStaleClearanceCookiesBeforeVerify(maxDurationMs: number = 2500): Promise<void> {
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
    for (let i = 0; i < combined.length; i++) {
      if (this.challengedClearances.has(combined[i])) {
        hasChallenged = true;
        break;
      }
    }
    const hasDuplicate: boolean = mainVals.length > 1 || wwwVals.length > 1 || (mainVals.length > 0 && wwwVals.length > 0);
    if (!hasChallenged && !hasDuplicate) {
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
            webview.WebCookieManager.configCookieSync(origins[oi], expireSpecs[si], false, true);
          }
        }
        await webview.WebCookieManager.saveCookieAsync();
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

  private noteBackgroundChallenge(isWrite: boolean): void {
    const now: number = Date.now();
    if (isWrite) {
      this.unresolvedWriteChallenge = true;
      this.writeChallengeStreak += 1;
    }
    const coolMs: number = (isWrite && this.writeChallengeStreak === 1) ? 10_000 : 30_000;
    this.backgroundChallengeUntilMs = Math.max(this.backgroundChallengeUntilMs, now + coolMs);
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

  private pruneLoopWindows(nowMs: number): void {
    const passCutoff: number = nowMs - ArkWebApiBridge.PASS_WINDOW_MS;
    while (this.passTimesMs.length > 0 && this.passTimesMs[0] < passCutoff) {
      this.passTimesMs.shift();
    }
    const hitCutoff: number = nowMs - ArkWebApiBridge.POST_PASS_429_WINDOW_MS;
    while (this.challenge429TimesMs.length > 0 && this.challenge429TimesMs[0] < hitCutoff) {
      this.challenge429TimesMs.shift();
    }
    if (this.loopActive && (this.passTimesMs.length < 2 || this.challenge429TimesMs.length === 0)) {
      this.loopActive = false;
    }
  }

  async noteVerifyPassed(challengeObserved: boolean): Promise<void> {
    this.clearBackgroundChallengeCooldown(true);
    this.lastCsrfClearAtMs = 0;
    this.challengedClearances.clear();
    this.clearChallengeRejectionTracker();
    NetworkPolicyEngine.clearCfBlock();
    const now: number = Date.now();
    this.pruneLoopWindows(now);
    if (challengeObserved) {
      this.passTimesMs.push(now);
      this.lastPassAtMs = now;
    }
    await this.refreshLoopHintVisibility();
  }

  notifyLoginSucceeded(): void {
    this.sessionGen += 1;
    this.clearBackgroundChallengeCooldown(true);
    this.lastCsrfClearAtMs = 0;
    this.cachedCsrf = '';
    this.challengedClearances.clear();
    this.clearChallengeRejectionTracker();
    NetworkPolicyEngine.clearCfBlock();
    if (this.controller !== null) {
      try {
        this.controller.runJavaScript(
          'window.__lindoCsrf=null;window.__lindoCsrfPromise=null;window.__lindoIgnoreDomCsrf=true;'
        );
      } catch (_err) {
        // ignore
      }
    }
    this.abortAllPending('login_succeeded');
  }

  private async noteChallenge429(nowMs: number): Promise<void> {
    this.pruneLoopWindows(nowMs);
    this.challenge429TimesMs.push(nowMs);
    if (this.passTimesMs.length >= 2 && this.lastPassAtMs > 0 && (nowMs - this.lastPassAtMs) <= ArkWebApiBridge.POST_PASS_429_WINDOW_MS) {
      this.loopActive = true;
    }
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
    this.pruneLoopWindows(now);
    if (!this.loopActive) {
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
    } catch (_err) {
      // ignore before controller initialization
    }
    DiagnosticLogger.info('NETWORK', 'ApiBridge', 'Attached hidden ArkWeb controller');
  }

  getUserAgent(): string {
    return this.cachedUserAgent;
  }

  detachController(controller: webview.WebviewController): void {
    if (this.controller === controller) {
      this.controller = null;
      this.originReady = false;
      this.clearOriginReloadInFlight();
      this.abortAllPending('controller_detached');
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
    this.clearOriginReloadInFlight();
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
    if (!this.originReady && this.controller !== null) {
      this.reloadOriginDocument();
    }
  }

  reloadOriginDocument(force: boolean = false): void {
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

  setCsrfOwner(ownerTag: string): void {
    const clean: string = ownerTag.trim();
    const next: string = (clean.length > 0 && clean !== 'linuxdo_user') ? clean : 'guest';
    if (this.csrfOwnerTag !== next) {
      this.sessionGen += 1;
      this.csrfOwnerTag = next;
      this.cachedCsrf = '';
      this.lastCsrfClearAtMs = 0;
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

  async applyAccountCookies(cookieHeader: string): Promise<boolean> {
    const tVal: string = ArkWebApiBridge.extractCookieValue(cookieHeader, '_t');
    const sessVal: string = ArkWebApiBridge.extractCookieValue(cookieHeader, '_forum_session');
    if (tVal.length === 0) {
      return false;
    }
    return this.runUnderAccountSwitchGate<boolean>(async () => {
      this.sessionGen += 1;
      this.abortAllPending('switch_account');
      this.cachedCsrf = '';
      this.lastCsrfClearAtMs = 0;
      this.csrfOwnerTag = 'guest';
      this.challengedClearances.clear();
      this.clearChallengeRejectionTracker();
      NetworkPolicyEngine.clearCfBlock();
      NetworkPolicyEngine.resetReadRecoveryCanary();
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
        webview.WebCookieManager.configCookieSync(
          WebBridgeContract.LINUX_DO_ORIGIN,
          '_t=' + tVal + ArkWebApiBridge.COOKIE_MAX_AGE_ATTR,
          false,
          true
        );
        if (sessVal.length > 0) {
          webview.WebCookieManager.configCookieSync(
            WebBridgeContract.LINUX_DO_ORIGIN,
            '_forum_session=' + sessVal + '; Path=/; Secure; HttpOnly; SameSite=Lax',
            false,
            true
          );
        }
        try {
          await webview.WebCookieManager.saveCookieAsync();
        } catch (_flushErr) {
          // ignore
        }
        // Post-swap `_t` Cookie 强一致性断言（对齐 Android MainActivity.kt:4618-4619）
        let observedT: string = ArkWebApiBridge.extractCookieValue(this.readCookies(), '_t');
        if (observedT !== tVal) {
          webview.WebCookieManager.configCookieSync(
            WebBridgeContract.LINUX_DO_ORIGIN,
            '_t=' + tVal + ArkWebApiBridge.COOKIE_MAX_AGE_ATTR,
            false,
            true
          );
          try {
            await webview.WebCookieManager.saveCookieAsync();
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
        this.reloadOriginDocument(true);
        return true;
      } catch (err) {
        DiagnosticLogger.warn('AUTH', 'ApiBridge', 'applyAccountCookies failed: ' + JSON.stringify(err));
        return false;
      }
    });
  }

  async persistAuthCookiesToStore(): Promise<void> {
    const pair: string = this.getAuthCookiePair();
    if (pair.length > 0) {
      await SessionStore.saveSessionCookies(pair);
    }
    try {
      await webview.WebCookieManager.saveCookieAsync();
    } catch (_err) {
      // ignore flush error
    }
  }

  async restoreAuthCookiesFromStore(): Promise<boolean> {
    const liveCookies: string = this.readCookies();
    const liveT: string = ArkWebApiBridge.extractCookieValue(liveCookies, '_t');
    const liveSess: string = ArkWebApiBridge.extractCookieValue(liveCookies, '_forum_session');
    if (liveT.length > 0) {
      // 浏览器实时会话优先，同步回存到安全存储而不反向覆盖。
      await this.persistAuthCookiesToStore();
      DiagnosticLogger.info('AUTH', 'ApiBridge', 'Live ArkWeb session cookie active; synced to SessionStore');
      return true;
    }
    const saved: string = await SessionStore.loadSessionCookies();
    if (saved.length === 0) {
      return false;
    }
    const tVal: string = ArkWebApiBridge.extractCookieValue(saved, '_t');
    const sessVal: string = ArkWebApiBridge.extractCookieValue(saved, '_forum_session');
    if (tVal.length === 0) {
      return false;
    }
    try {
      webview.WebCookieManager.configCookieSync(
        WebBridgeContract.LINUX_DO_ORIGIN,
        '_t=' + tVal + ArkWebApiBridge.COOKIE_MAX_AGE_ATTR,
        false,
        true
      );
      if (sessVal.length > 0 && liveSess.length === 0) {
        webview.WebCookieManager.configCookieSync(
          WebBridgeContract.LINUX_DO_ORIGIN,
          '_forum_session=' + sessVal + '; Path=/; Secure; HttpOnly; SameSite=Lax',
          false,
          true
        );
      }
      try {
        await webview.WebCookieManager.saveCookieAsync();
      } catch (_flushErr) {
        // ignore
      }
      DiagnosticLogger.info('AUTH', 'ApiBridge', 'Restored missing auth cookies into ArkWeb CookieManager');
      return true;
    } catch (err) {
      DiagnosticLogger.warn('AUTH', 'ApiBridge', 'Restore cookies failed: ' + JSON.stringify(err));
      return false;
    }
  }

  /**
   * Level-1 浏览器环境原地重置（对齐 Android `BrowserEnvironmentReset.resetInPlace`）：
   * 清空全部 Cookie、WebStorage 与 HTTP 缓存，但自动回填 `_t` 与 `_forum_session` 保持登录态。
   */
  async resetBrowserEnvironmentPreserveLogin(): Promise<boolean> {
    const beforeCookies: string = this.readCookies();
    const savedT: string = ArkWebApiBridge.extractCookieValue(beforeCookies, '_t');
    const savedSession: string = ArkWebApiBridge.extractCookieValue(beforeCookies, '_forum_session');

    this.abortAllPending('browser_env_reset');
    this.cachedCsrf = '';
    this.challengedClearances.clear();

    try {
      webview.WebCookieManager.clearAllCookiesSync();
      webview.WebStorage.deleteAllData();
      if (this.controller !== null) {
        this.controller.removeCache(true);
      }
      if (savedT.length > 0) {
        webview.WebCookieManager.configCookieSync(
          WebBridgeContract.LINUX_DO_ORIGIN,
          '_t=' + savedT + ArkWebApiBridge.COOKIE_MAX_AGE_ATTR,
          false,
          true
        );
      }
      if (savedSession.length > 0) {
        webview.WebCookieManager.configCookieSync(
          WebBridgeContract.LINUX_DO_ORIGIN,
          '_forum_session=' + savedSession + '; Path=/; Secure; HttpOnly; SameSite=Lax',
          false,
          true
        );
      }
      try {
        await webview.WebCookieManager.saveCookieAsync();
      } catch (_flushErr) {
        // ignore
      }
      this.reloadOriginDocument();
      DiagnosticLogger.info('NETWORK', 'BrowserEnv', 'Level-1 ArkWeb reset completed (authPreserved=' + (savedT.length > 0 ? 'true' : 'false') + ')');
      return true;
    } catch (err) {
      DiagnosticLogger.error('NETWORK', 'BrowserEnv', 'Level-1 ArkWeb reset failed: ' + JSON.stringify(err));
      return false;
    }
  }

  async clearAllSessionData(): Promise<void> {
    await this.runUnderAccountSwitchGate<void>(async () => {
      this.sessionGen += 1;
      this.abortAllPending('logout');
      this.cachedCsrf = '';
      this.lastCsrfClearAtMs = 0;
      this.csrfOwnerTag = 'guest';
      this.challengedClearances.clear();
      this.clearChallengeRejectionTracker();
      NetworkPolicyEngine.clearCfBlock();
      NetworkPolicyEngine.resetReadRecoveryCanary();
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
        await webview.WebCookieManager.saveCookieAsync();
      } catch (_err) {
        // ignore
      }
      await SessionStore.clearSessionCookies();
      this.reloadOriginDocument(true);
    });
  }

  /**
   * 仅清理登录态 Cookie（用于已登录状态下添加第 2 个账号，保留 cf_clearance，取消时可无损恢复）。
   */
  async clearAuthCookiesOnlyForAddAccount(): Promise<void> {
    await this.runUnderAccountSwitchGate<void>(async () => {
      this.sessionGen += 1;
      this.abortAllPending('add_account');
      this.cachedCsrf = '';
      this.lastCsrfClearAtMs = 0;
      this.csrfOwnerTag = 'guest';
      this.clearChallengeRejectionTracker();
      try {
        const expireSpecs: string[] = [
          '_t=; Path=/; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT',
          '_t=; Path=/; Secure; HttpOnly; SameSite=Lax; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT',
          '_forum_session=; Path=/; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT',
          '_forum_session=; Path=/; Secure; HttpOnly; SameSite=Lax; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT'
        ];
        for (let i = 0; i < expireSpecs.length; i++) {
          webview.WebCookieManager.configCookieSync(WebBridgeContract.LINUX_DO_ORIGIN, expireSpecs[i], false, true);
        }
        await this.clearSubdomainCookies();
        await webview.WebCookieManager.saveCookieAsync();
      } catch (_err) {
        // ignore
      }
    });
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

  private async waitForForegroundQuietWindow(): Promise<void> {
    const deadlineMs: number = Date.now() + ArkWebApiBridge.POST_FOREGROUND_BG_GATE_MS;
    while (Date.now() < deadlineMs) {
      const now: number = Date.now();
      const quietElapsed: number = this.lastForegroundFinishedAtMs > 0
        ? (now - this.lastForegroundFinishedAtMs)
        : ArkWebApiBridge.POST_FOREGROUND_BG_GATE_MS;
      if (this.inFlightForegroundCount <= 0 && quietElapsed >= ArkWebApiBridge.POST_FOREGROUND_BG_GATE_MS) {
        return;
      }
      const stepMs: number = Math.min(220, Math.max(50, deadlineMs - now));
      await new Promise<void>((resolve: () => void) => {
        setTimeout(() => resolve(), stepMs);
      });
    }
  }

  async executeHttp(
    url: string,
    method: string = 'GET',
    rawHeaders?: Map<string, string>,
    formBody: string = '',
    isBackground: boolean = false,
    referer: string = 'https://linux.do/'
  ): Promise<BridgeHttpResponse> {
    const upperMethod: string = method.toUpperCase();
    const isRead: boolean = upperMethod === 'GET' || upperMethod === 'HEAD';
    const isMessageBus: boolean = url.includes('/message-bus/');
    const isSilentTiming: boolean = url.includes('/topics/timings');
    const isApiKeyRevoke: boolean = url.includes('/user-api-key/revoke');
    const isOtpExchange: boolean = url.includes('/session/otp/');
    const isCsrfUrl: boolean = url.includes('/session/csrf');
    const isEffectiveBg: boolean = isBackground || isMessageBus;

    // 后台休眠态阻断普通后台轮询，杜绝 ArkWeb 挂起导致假超时或唤醒风暴
    if (!this.isAppInForeground() && isEffectiveBg && !isSilentTiming && !isApiKeyRevoke) {
      return new BridgeHttpResponse(0, '[BRIDGE_DIAG:app_paused] skippedInBg=true');
    }

    if (isEffectiveBg && !isApiKeyRevoke && this.isBackgroundChallengeCooldownActive()) {
      return new BridgeHttpResponse(403, 'cooldown', 'challenge');
    }

    // 429 冷却门控：阻断后台请求，前台读走单飞探针等待（≤10s）
    if (isEffectiveBg && !isApiKeyRevoke && NetworkPolicyEngine.shouldBlockBackgroundForRateLimit()) {
      return new BridgeHttpResponse(429, '{"errors":["请求较频繁，请稍后再试"]}');
    }

    const canCoalesce: boolean = isRead && !isOtpExchange && !isCsrfUrl && formBody.length === 0;
    if (canCoalesce) {
      const coalesceKey: string = (isEffectiveBg ? 'bg:' : 'fg:') + this.sessionGen.toString() + ':' + url;
      return NetworkPolicyEngine.shareRead(coalesceKey, () =>
        this.executeHttpWithPolicy(url, upperMethod, isRead, rawHeaders, formBody, isEffectiveBg, isBackground, isSilentTiming, isApiKeyRevoke, isOtpExchange, referer)
      );
    }

    return this.executeHttpWithPolicy(url, upperMethod, isRead, rawHeaders, formBody, isEffectiveBg, isBackground, isSilentTiming, isApiKeyRevoke, isOtpExchange, referer);
  }

  private async executeHttpWithPolicy(
    url: string,
    upperMethod: string,
    isRead: boolean,
    rawHeaders: Map<string, string> | undefined,
    formBody: string,
    isEffectiveBg: boolean,
    isBackground: boolean,
    isSilentTiming: boolean,
    isApiKeyRevoke: boolean,
    isOtpExchange: boolean,
    referer: string
  ): Promise<BridgeHttpResponse> {
    let acquiredFgRlProbe: boolean = false;
    if (!isEffectiveBg && isRead && !isOtpExchange && NetworkPolicyEngine.getServerRateLimitRemainingMs() > 0) {
      if (NetworkPolicyEngine.isForegroundRateLimitProbeActive()) {
        // 调用方（如 DiscourseClient.executeReadHttp）已通过 tryAcquireForegroundRateLimitProbe 持有探针，
        // 仅等待剩余冷却窗结束，绝不重入等待自己释放而自锁。
        const waitedOk: boolean = await NetworkPolicyEngine.waitHeldForegroundRateLimitWindow();
        if (!waitedOk) {
          return new BridgeHttpResponse(429, '{"errors":["请求较频繁，请稍后再试"]}');
        }
      } else {
        const canProceed: boolean = await NetworkPolicyEngine.acquireForegroundRateLimitWindow();
        if (!canProceed) {
          return new BridgeHttpResponse(429, '{"errors":["请求较频繁，请稍后再试"]}');
        }
        acquiredFgRlProbe = NetworkPolicyEngine.isForegroundRateLimitProbeActive();
      }
    }

    if (isEffectiveBg && !isSilentTiming && !isApiKeyRevoke) {
      await this.waitForForegroundQuietWindow();
      if (!this.isAppInForeground()) {
        return new BridgeHttpResponse(0, '[BRIDGE_DIAG:app_paused] skippedAfterQuietWait=true');
      }
      if (this.isBackgroundChallengeCooldownActive()) {
        return new BridgeHttpResponse(403, 'cooldown', 'challenge');
      }
      if (NetworkPolicyEngine.shouldBlockBackgroundForRateLimit()) {
        return new BridgeHttpResponse(429, '{"errors":["请求较频繁，请稍后再试"]}');
      }
    }

    const priority: RequestPriority = isEffectiveBg ? 'low' : (!isRead ? 'high' : 'normal');
    const permit: PriorityPermit = await NetworkPolicyEngine.acquirePermit(priority);
    const budget: AttemptBudget = new AttemptBudget(upperMethod, (!isEffectiveBg && isRead && !isOtpExchange) ? 1 : 0);
    let originLostRetried: boolean = false;

    try {
      while (true) {
        if (!isOtpExchange && !isApiKeyRevoke) {
          await NetworkPolicyEngine.paceOutgoingRequest(isEffectiveBg);
        }
        await this.acquireAccountReadGate();
        let response: BridgeHttpResponse;
        try {
          response = await this.executeHttpOnce(
            url,
            upperMethod,
            isRead,
            rawHeaders,
            formBody,
            isEffectiveBg,
            isBackground,
            isSilentTiming,
            referer
          );
        } finally {
          this.releaseAccountReadGate();
        }

        // 前台幂等 GET 遇到 origin_lost 时重载同源文档后透明重试 1 次
        if (!isEffectiveBg && isRead && !isOtpExchange && !originLostRetried &&
          response.status === 0 && response.body.includes('[BRIDGE_DIAG:origin_lost]')) {
          originLostRetried = true;
          this.reloadOriginDocument(true);
          const restored: boolean = await this.waitForOriginReady(6000);
          if (restored && this.isAppInForeground()) {
            DiagnosticLogger.info('NETWORK', 'ApiBridge', 'Retrying foreground GET once after origin_lost recovery: ' + url);
            continue;
          }
        }

        // 前台幂等 GET 遇到瞬时传输故障 (0/502/503/504) 按 AttemptBudget 退避重试 1 次
        const isChallenged: boolean = response.isCloudflareChallenge();
        if (!isEffectiveBg && !isChallenged &&
          NetworkPolicyEngine.isTransientTransportFailure(response.status, response.body) &&
          budget.consumeTransient()) {
          if (response.status === 0 || WebBridgeContract.isLocalGatewayTransportFailure502(response.status, response.body)) {
            EchGatewayBridge.rotateStickyIp('fg_transient_retry');
          }
          DiagnosticLogger.info(
            'NETWORK',
            'ApiBridge',
            'Retrying foreground GET once after transient status=' + response.status.toString() + ' url=' + url
          );
          await new Promise<void>((resolve: () => void) => {
            setTimeout(() => resolve(), 450);
          });
          if (this.isAppInForeground()) {
            continue;
          }
        }

        if (acquiredFgRlProbe) {
          const stillOrdinary429: boolean = response.status === 429 && !isChallenged;
          NetworkPolicyEngine.releaseForegroundRateLimitProbe(stillOrdinary429);
          acquiredFgRlProbe = false;
        }

        // 若前台读最终仍因瞬时故障失败，注册 4s -> 8s -> 16s 金丝雀自动恢复通知
        if (!isEffectiveBg && isRead && !isChallenged &&
          NetworkPolicyEngine.isTransientTransportFailure(response.status, response.body)) {
          NetworkPolicyEngine.scheduleReadRecoveryCanary('fg_get_status_' + response.status.toString());
        }

        return response;
      }
    } finally {
      if (acquiredFgRlProbe) {
        NetworkPolicyEngine.releaseForegroundRateLimitProbe(false);
      }
      permit.release();
    }
  }

  private async executeHttpOnce(
    url: string,
    upperMethod: string,
    isRead: boolean,
    rawHeaders: Map<string, string> | undefined,
    formBody: string,
    isEffectiveBg: boolean,
    isBackground: boolean,
    isSilentTiming: boolean,
    referer: string
  ): Promise<BridgeHttpResponse> {
    if (!this.originReady && this.controller !== null) {
      this.reloadOriginDocument();
    }
    const ready: boolean = await this.waitForOriginReady(9000);
    const ctrl: webview.WebviewController | null = this.controller;
    if (!ready || ctrl === null) {
      DiagnosticLogger.warn('NETWORK', 'ApiBridge', 'Aborting ' + upperMethod + ' ' + url + ' (hidden ArkWeb origin not reachable)');
      return new BridgeHttpResponse(0, '[BRIDGE_DIAG:not_ready] Hidden ArkWeb origin not ready');
    }

    const budget: BridgeTimeoutBudget = WebBridgeContract.computeTimeouts(isRead, isBackground);
    const reqId: string = 'hm_' + (++this.reqSeq).toString() + '_' + Date.now().toString();
    const headerMap: Map<string, string> = rawHeaders ?? new Map<string, string>();
    const sanitizedHeaders: Record<string, string> = WebBridgeContract.sanitizeJsHeaders(
      headerMap,
      this.hasAuthCookie()
    );
    const csrfCooldownActive: boolean = this.lastCsrfClearAtMs > 0 &&
      (Date.now() - this.lastCsrfClearAtMs) < ArkWebApiBridge.CSRF_COOLDOWN_MS;
    const dispatchedWindow: number = this.verificationWindowSeq;
    const dispatchedAtMs: number = Date.now();
    const trackForeground: boolean = !isEffectiveBg;
    if (trackForeground) {
      this.inFlightForegroundCount += 1;
    }

    const cfg: BridgeHttpRequestConfig = new BridgeHttpRequestConfig(
      reqId,
      url,
      upperMethod,
      sanitizedHeaders,
      formBody,
      referer,
      this.csrfOwnerTag,
      this.cachedCsrf,
      csrfCooldownActive,
      isBackground,
      budget
    );
    const script: string = WebBridgeContract.buildHttpBridgeScript(cfg);

    let response: BridgeHttpResponse;
    try {
      response = await new Promise<BridgeHttpResponse>((resolve: (resp: BridgeHttpResponse) => void) => {
        const timerId: number = setTimeout(() => {
          this.pendingCalls.delete(reqId);
          try {
            ctrl.runJavaScript('window.__lindoCancelHttp && window.__lindoCancelHttp(' + JSON.stringify(reqId) + ');');
          } catch (_err) {
            // ignore
          }
          resolve(new BridgeHttpResponse(0, '[BRIDGE_DIAG:native_timeout] Timeout after ' + budget.nativeTimeoutMs.toString() + 'ms'));
        }, budget.nativeTimeoutMs);

        this.pendingCalls.set(reqId, {
          resolve: resolve,
          timerId: timerId,
          isBackground: isEffectiveBg,
          isRead: isRead,
          createdAtMs: dispatchedAtMs
        });
        try {
          ctrl.runJavaScript(script);
        } catch (err) {
          clearTimeout(timerId);
          this.pendingCalls.delete(reqId);
          resolve(new BridgeHttpResponse(0, '[BRIDGE_DIAG:run_js_failed] ' + JSON.stringify(err)));
        }
      });
    } finally {
      if (trackForeground) {
        this.inFlightForegroundCount = Math.max(0, this.inFlightForegroundCount - 1);
        this.lastForegroundFinishedAtMs = Date.now();
      }
    }

    const elapsedMs: number = Math.max(0, Date.now() - dispatchedAtMs);
    const isChallenged: boolean = response.isCloudflareChallenge();
    if (WebBridgeContract.requiresExternalStickyRotateForLocal502(response.status, response.body)) {
      EchGatewayBridge.rotateStickyIp('local_gw_502');
    }
    if (!isSilentTiming) {
      if (response.status >= 200 && response.status < 300 && !isChallenged) {
        DiagnosticLogger.recordHttpObservation(upperMethod, url, response.status, elapsedMs, 'ArkWeb', false, isEffectiveBg);
      } else {
        const detail: string = WebBridgeContract.isLocalGatewayTransportFailure502(response.status, response.body)
          ? ('local_gw_502=' + response.body.trim().slice(0, 96))
          : (response.cfRay.length > 0 ? ('cfRay=' + response.cfRay) : '');
        DiagnosticLogger.recordHttpFailure(upperMethod, url, response.status, elapsedMs, 'ArkWeb', detail, isChallenged, isEffectiveBg);
      }
    }
    if (isRead && response.responseSource === 'target' && response.targetDispatched) {
      const traceMsg: string = this.readTrace.observe(
        url,
        isBackground,
        reqId.slice(0, 8),
        dispatchedWindow,
        dispatchedAtMs,
        Date.now(),
        response.status,
        isChallenged,
        response.cfRay
      );
      if (traceMsg.length > 0) {
        DiagnosticLogger.info('NETWORK', 'VerifyRead', traceMsg);
      }
    }

    if (response.responseSource === 'csrf' && (response.status === 429 || response.status === 503 || isChallenged)) {
      this.lastCsrfClearAtMs = Date.now();
    }
    if (isChallenged) {
      if (response.status === 429 && !isEffectiveBg) {
        // 对齐 Android Cf429AdaptiveClassifier：存在健康在位 cf_clearance 时首次突发 429 走 2.5s 短冷却，绝不误杀健康票据
        const action: ForegroundChallenge429Result = NetworkPolicyEngine.handleForegroundChallenge429(
          429,
          response.body,
          response.retryAfter,
          this.hasHealthyUnchallengedClearance()
        );
        if (action.kind === 'short_cooldown') {
          this.noteChallenge429(Date.now());
          DiagnosticLogger.info(
            'NETWORK',
            'SiteVerify',
            'Foreground challenge-429 protected healthy incumbent via short cooldown (' +
              action.cooldownMs.toString() + 'ms, hits=' + action.consecutiveHits.toString() + ')'
          );
        } else if (action.kind === 'escalate_passive_attention') {
          this.noteChallengedClearance();
          NetworkPolicyEngine.noteCfChallenge();
          this.noteBackgroundChallenge(!isRead);
          this.noteChallenge429(Date.now());
        } else {
          const waitMs: number = NetworkPolicyEngine.parseRetryAfterMs(response.retryAfter, '', response.body);
          NetworkPolicyEngine.recordServerRateLimit(waitMs);
        }
      } else {
        this.noteChallengedClearance();
        NetworkPolicyEngine.noteCfChallenge();
        this.noteBackgroundChallenge(!isRead);
        if (response.status === 429) {
          this.noteChallenge429(Date.now());
        }
      }
    } else if (response.status === 429) {
      // 仅读请求或非 JSON 边缘 429 写入全局读限流冷却，避免发帖/点赞等动作级 JSON 429 误锁全站列表读
      const trimmed429: string = response.body.trim();
      const isActionOnlyWrite429: boolean = !isRead && trimmed429.startsWith('{');
      if (isActionOnlyWrite429) {
        NetworkPolicyEngine.onTrue429();
      } else {
        const waitMs: number = NetworkPolicyEngine.parseRetryAfterMs(response.retryAfter, '', response.body);
        NetworkPolicyEngine.recordServerRateLimit(waitMs);
      }
    } else if (response.status >= 200 && response.status < 300) {
      NetworkPolicyEngine.onHealthy2xx();
      if (!isRead) {
        this.lastCsrfClearAtMs = 0;
        this.clearBackgroundChallengeCooldown(true);
      } else if (!isBackground) {
        this.clearBackgroundChallengeCooldown(false);
      }
    } else if (!url.includes('/session/current.json') && !isChallenged) {
      const loggedOutHdr: boolean = response.loggedOutHeader.toLowerCase() === 'true';
      const jsonNotLoggedIn: boolean = response.status === 403 && response.body.includes('not_logged_in');
      if ((loggedOutHdr || jsonNotLoggedIn) && this.csrfOwnerTag !== 'guest' && this.hasAuthCookie()) {
        this.verifySessionExpiryInBackground();
      }
    }
    return response;
  }

  private verifySessionExpiryInBackground(): void {
    if (this.sessionCheckInFlight || this.onSessionExpired === null) {
      return;
    }
    const genSnap: number = this.sessionGen;
    const ownerSnap: string = this.csrfOwnerTag;
    this.sessionCheckInFlight = true;
    this.executeHttp(WebBridgeContract.LINUX_DO_ORIGIN + '/session/current.json', 'GET', undefined, '', true)
      .then(async (res: BridgeHttpResponse) => {
        try {
          if (this.sessionGen !== genSnap || this.csrfOwnerTag !== ownerSnap || ownerSnap === 'guest') {
            return;
          }
          if (res.isCloudflareChallenge() || res.status === 0 || res.status >= 500 || res.status === 429) {
            return;
          }
          let confirmedExpired: boolean = false;
          let needsHtmlDoubleCheck: boolean = false;
          if (res.status === 401) {
            confirmedExpired = true;
          } else if (res.status === 404) {
            const trimmed404: string = res.body.trim();
            if (trimmed404.startsWith('{') && (trimmed404.includes('"errors"') || trimmed404.includes('not_found') || trimmed404.includes('not_logged_in'))) {
              needsHtmlDoubleCheck = true;
            }
          } else if (res.status === 200) {
            try {
              const parsed: Object = JSON.parse(res.body) as Object;
              if (parsed !== null && typeof parsed === 'object' && !Array.isArray(parsed)) {
                const rec: Record<string, Object> = parsed as Record<string, Object>;
                const cu: Object | undefined = rec['current_user'];
                if (cu === null || cu === undefined || typeof cu !== 'object' || Array.isArray(cu)) {
                  confirmedExpired = true;
                } else {
                  const uRec: Record<string, Object> = cu as Record<string, Object>;
                  const uid: Object | undefined = uRec['id'];
                  const uname: Object | undefined = uRec['username'];
                  const validId: boolean = typeof uid === 'number' && uid > 0;
                  const validName: boolean = typeof uname === 'string' && uname.trim().length > 0;
                  if (!validId || !validName) {
                    confirmedExpired = true;
                  }
                }
              }
            } catch (_parseErr) {
              // 非 JSON 响应可能是代理/网关瞬断页，不触发误登出
              confirmedExpired = false;
            }
          }
          // 遇到 404 JSON 时向首页 HTML 做二次确认，防止单次边缘瞬断误清登录态
          if (needsHtmlDoubleCheck) {
            const docHdrs: Map<string, string> = new Map<string, string>();
            docHdrs.set('Accept', 'text/html,application/xhtml+xml,*/*;q=0.8');
            const docRes: BridgeHttpResponse = await this.executeHttp(
              WebBridgeContract.LINUX_DO_ORIGIN + '/',
              'GET',
              docHdrs,
              '',
              true
            );
            if (this.sessionGen !== genSnap || this.csrfOwnerTag !== ownerSnap || ownerSnap === 'guest') {
              return;
            }
            if (!docRes.isCloudflareChallenge() && docRes.status === 200 && docRes.body.includes('data-preloaded')) {
              const hasPreloadedUser: boolean = docRes.body.includes('currentUser') && !docRes.body.includes('currentUser&quot;:null');
              if (!hasPreloadedUser) {
                confirmedExpired = true;
              }
            }
          }
          if (confirmedExpired) {
            DiagnosticLogger.warn('AUTH', 'SessionGuard', 'Confirmed passive session expiry via /session/current.json (status=' + res.status.toString() + ')');
            if (this.onSessionExpired !== null) {
              this.onSessionExpired();
            }
          }
        } finally {
          this.sessionCheckInFlight = false;
        }
      })
      .catch(() => {
        this.sessionCheckInFlight = false;
      });
  }

  completeHttpRequest(reqId: string, response: BridgeHttpResponse): void {
    const pending: PendingHttpCall | undefined = this.pendingCalls.get(reqId);
    if (pending === undefined) {
      return;
    }
    this.pendingCalls.delete(reqId);
    clearTimeout(pending.timerId);
    if (response.status === 0 || response.status >= 400) {
      const snippet: string = DiagnosticLogger.formatHttpResponseSnippet(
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
    pending.resolve(ok ? dataOrErr : '');
  }

  async fetchBinaryBase64(url: string): Promise<string> {
    if (!this.originReady && this.controller !== null) {
      this.reloadOriginDocument();
    }
    const ready: boolean = await this.waitForOriginReady(6000);
    const ctrl: webview.WebviewController | null = this.controller;
    if (!ready || ctrl === null) {
      return '';
    }
    const reqId: string = 'bin_' + (++this.reqSeq).toString() + '_' + Date.now().toString();
    const script: string =
      '(async function(){var id=' + JSON.stringify(reqId) + ',u=' + JSON.stringify(url) + ';' +
      'window.__lindoActiveHttp=window.__lindoActiveHttp||{};' +
      'window.__lindoCancelHttp=window.__lindoCancelHttp||function(k){var fn=window.__lindoActiveHttp&&window.__lindoActiveHttp[k];if(fn){delete window.__lindoActiveHttp[k];try{fn();}catch(_){}}};' +
      'var ac=new AbortController();var done=false;window.__lindoActiveHttp[id]=function(){done=true;try{ac.abort();}catch(_){}};' +
      'try{if(!window.location||window.location.origin!=="https://linux.do"){if(!done)window.LinDoJsBridge.onBinaryResult(id,false,"origin_lost");return;}' +
      'var r=await fetch(u,{credentials:"include",signal:ac.signal});if(!r.ok){if(!done)window.LinDoJsBridge.onBinaryResult(id,false,"http_"+r.status);return;}' +
      'var b=await r.blob();var fr=new FileReader();fr.onloadend=function(){if(done)return;var s=String(fr.result||"");var i=s.indexOf(",");' +
      'window.LinDoJsBridge.onBinaryResult(id,true,i>=0?s.slice(i+1):"");};fr.onerror=function(){if(!done)window.LinDoJsBridge.onBinaryResult(id,false,"reader_err");};' +
      'fr.readAsDataURL(b);}catch(e){if(!done){try{window.LinDoJsBridge.onBinaryResult(id,false,String(e));}catch(_){}}}finally{if(window.__lindoActiveHttp)delete window.__lindoActiveHttp[id];}})();';

    return new Promise<string>((resolve: (b64: string) => void) => {
      const timerId: number = setTimeout(() => {
        this.pendingBinaryCalls.delete(reqId);
        try {
          ctrl.runJavaScript('window.__lindoCancelHttp && window.__lindoCancelHttp(' + JSON.stringify(reqId) + ');');
        } catch (_err) {
          // ignore
        }
        resolve('');
      }, 15000);
      this.pendingBinaryCalls.set(reqId, { resolve: resolve, timerId: timerId });
      try {
        ctrl.runJavaScript(script);
      } catch (_err) {
        clearTimeout(timerId);
        this.pendingBinaryCalls.delete(reqId);
        resolve('');
      }
    });
  }

  async uploadMultipartBase64(fileName: string, mimeType: string, base64Data: string): Promise<BridgeHttpResponse> {
    if (!this.originReady && this.controller !== null) {
      this.reloadOriginDocument();
    }
    const ready: boolean = await this.waitForOriginReady(9000);
    const ctrl: webview.WebviewController | null = this.controller;
    if (!ready || ctrl === null) {
      return new BridgeHttpResponse(0, '[BRIDGE_DIAG:not_ready] Hidden ArkWeb origin not ready');
    }
    const reqId: string = 'up_' + (++this.reqSeq).toString() + '_' + Date.now().toString();
    const dispatchedAtMs: number = Date.now();
    this.inFlightForegroundCount += 1;
    const script: string =
      '(async function(){var id=' + JSON.stringify(reqId) + ';var nativeCsrf=' + JSON.stringify(this.cachedCsrf) + ';var curOwner=' + JSON.stringify(this.csrfOwnerTag) + ';' +
      'window.__lindoActiveHttp=window.__lindoActiveHttp||{};' +
      'window.__lindoCancelHttp=window.__lindoCancelHttp||function(k){var fn=window.__lindoActiveHttp&&window.__lindoActiveHttp[k];if(fn){delete window.__lindoActiveHttp[k];try{fn();}catch(_){}}};' +
      'var ac=new AbortController();var cancelled=false;var reported=false;' +
      'window.__lindoActiveHttp[id]=function(){cancelled=true;try{ac.abort();}catch(_){}};' +
      'function rep(st,bd,cf,lo,ra,ray,srv,src){if(cancelled||reported)return;reported=true;try{window.LinDoJsBridge.onHttpResultDiag(id,st,bd||"",cf||"",lo||"",ra||"",ray||"",srv||"","",src||"target",true);}catch(_){}}' +
      'try{if(!window.location||window.location.origin!=="https://linux.do"){rep(0,"[BRIDGE_DIAG:origin_lost]","","","","","","local");return;}' +
      'var hadPrior=typeof window.__lindoCsrfCookieOwner==="string"&&window.__lindoCsrfCookieOwner.length>0;' +
      'var ownerChanged=hadPrior&&window.__lindoCsrfCookieOwner!==curOwner;' +
      'if(window.__lindoCsrfCookieOwner!==curOwner){if(ownerChanged){window.__lindoCsrf=null;window.__lindoCsrfPromise=null;window.__lindoIgnoreDomCsrf=true;}window.__lindoCsrfCookieOwner=curOwner;}' +
      'if(nativeCsrf&&!ownerChanged&&!window.__lindoCsrf){window.__lindoCsrf=nativeCsrf;}' +
      'async function getCsrf(force){if(!force&&window.__lindoCsrf)return {ok:true,csrf:window.__lindoCsrf};' +
      'if(!force&&!window.__lindoIgnoreDomCsrf){var m=document.querySelector("meta[name=csrf-token]");var mv=m?m.getAttribute("content")||"":"";if(mv)return {ok:true,csrf:mv};}' +
      'var cr=await fetch("https://linux.do/session/csrf.json",{credentials:"include",cache:"no-store",signal:ac.signal,headers:{"X-Requested-With":"XMLHttpRequest","Accept":"application/json"}});' +
      'var ccf=(cr.headers&&cr.headers.get("cf-mitigated"))||"";var cray=(cr.headers&&cr.headers.get("cf-ray"))||"";var csrv=(cr.headers&&cr.headers.get("server"))||"";var cra=(cr.headers&&cr.headers.get("Retry-After"))||"";var clo=(cr.headers&&cr.headers.get("discourse-logged-out"))||"";' +
      'if(!cr.ok||ccf){var ctxt=await cr.text();return {ok:false,st:cr.status,bd:ctxt,cf:ccf,lo:clo,ra:cra,ray:cray,srv:csrv};}' +
      'var cj=await cr.json();var tok=cj&&cj.csrf?cj.csrf:"";if(tok){window.__lindoCsrf=tok;window.__lindoIgnoreDomCsrf=false;if(window.LinDoJsBridge&&window.LinDoJsBridge.onCsrfTokenUpdated)window.LinDoJsBridge.onCsrfTokenUpdated(tok);return {ok:true,csrf:tok};}' +
      'return {ok:false,st:0,bd:"[BRIDGE_DIAG:csrf_failed] phase=upload_csrf",cf:"",lo:"",ra:"",ray:"",srv:""};}' +
      'var b64=' + JSON.stringify(base64Data) + ';var bin=atob(b64);var arr=new Uint8Array(bin.length);for(var i=0;i<bin.length;i++)arr[i]=bin.charCodeAt(i);' +
      'var blob=new Blob([arr],{type:' + JSON.stringify(mimeType) + '});var fname=' + JSON.stringify(fileName) + ';' +
      'for(var attempt=0;attempt<2;attempt++){' +
      'var cRes=await getCsrf(attempt>0);if(!cRes.ok){rep(cRes.st,cRes.bd,cRes.cf,cRes.lo,cRes.ra,cRes.ray,cRes.srv,"csrf");return;}' +
      'var fd=new FormData();fd.append("type","composer");fd.append("synchronous","true");fd.append("files[]",blob,fname);' +
      'var res=await fetch("https://linux.do/uploads.json",{method:"POST",credentials:"include",signal:ac.signal,headers:{"X-Requested-With":"XMLHttpRequest","Accept":"application/json","X-CSRF-Token":cRes.csrf},body:fd});' +
      'var txt=await res.text();var cf=(res.headers&&res.headers.get("cf-mitigated"))||"";var ray=(res.headers&&res.headers.get("cf-ray"))||"";var srv=(res.headers&&res.headers.get("server"))||"";var ra=(res.headers&&res.headers.get("Retry-After"))||"";var lo=(res.headers&&res.headers.get("discourse-logged-out"))||"";' +
      'var badCsrf=!cf&&(res.status===403||res.status===422)&&/csrf|invalid authenticity token|bad csrf/i.test(txt);' +
      'if(badCsrf){window.__lindoCsrf=null;window.__lindoIgnoreDomCsrf=true;if(window.LinDoJsBridge&&window.LinDoJsBridge.onCsrfTokenUpdated)window.LinDoJsBridge.onCsrfTokenUpdated("");if(attempt===0)continue;}' +
      'rep(res.status,txt,cf,lo,ra,ray,srv,"target");return;}' +
      '}catch(e){rep(0,"[BRIDGE_DIAG:upload_err] "+String(e),"","","","","","local");}finally{if(window.__lindoActiveHttp)delete window.__lindoActiveHttp[id];}})();';

    let response: BridgeHttpResponse;
    try {
      response = await new Promise<BridgeHttpResponse>((resolve: (resp: BridgeHttpResponse) => void) => {
        const timerId: number = setTimeout(() => {
          this.pendingCalls.delete(reqId);
          try {
            ctrl.runJavaScript('window.__lindoCancelHttp && window.__lindoCancelHttp(' + JSON.stringify(reqId) + ');');
          } catch (_err) {
            // ignore
          }
          resolve(new BridgeHttpResponse(0, '[BRIDGE_DIAG:native_timeout] Upload timeout'));
        }, 95000);
        this.pendingCalls.set(reqId, {
          resolve: resolve,
          timerId: timerId,
          isBackground: false,
          isRead: false,
          createdAtMs: dispatchedAtMs
        });
        try {
          ctrl.runJavaScript(script);
        } catch (err) {
          clearTimeout(timerId);
          this.pendingCalls.delete(reqId);
          resolve(new BridgeHttpResponse(0, '[BRIDGE_DIAG:run_js_failed] ' + JSON.stringify(err)));
        }
      });
    } finally {
      this.inFlightForegroundCount = Math.max(0, this.inFlightForegroundCount - 1);
      this.lastForegroundFinishedAtMs = Date.now();
    }

    const elapsedMs: number = Math.max(0, Date.now() - dispatchedAtMs);
    const isChallenged: boolean = response.isCloudflareChallenge();
    if (WebBridgeContract.requiresExternalStickyRotateForLocal502(response.status, response.body)) {
      EchGatewayBridge.rotateStickyIp();
    }
    if (response.status >= 200 && response.status < 300 && !isChallenged) {
      this.lastCsrfClearAtMs = 0;
      this.clearBackgroundChallengeCooldown(true);
      DiagnosticLogger.recordHttpObservation('POST', 'https://linux.do/uploads.json', response.status, elapsedMs, 'ArkWeb', false, false);
    } else {
      if (isChallenged) {
        this.noteChallengedClearance();
        this.noteBackgroundChallenge(true);
        if (response.status === 429) {
          this.noteChallenge429(Date.now());
        }
      }
      if (response.responseSource === 'csrf' && (response.status === 429 || response.status === 503 || isChallenged)) {
        this.lastCsrfClearAtMs = Date.now();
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
          try {
            ctrl.runJavaScript('window.__lindoCancelHttp && window.__lindoCancelHttp(' + JSON.stringify(key) + ');');
          } catch (_err) {
            // ignore
          }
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
          try {
            ctrl.runJavaScript('window.__lindoCancelHttp && window.__lindoCancelHttp(' + JSON.stringify(key) + ');');
          } catch (_err) {
            // ignore
          }
        }
        pendingBin.resolve('');
        aborted += 1;
      }
    }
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
            try {
              ctrl.runJavaScript('window.__lindoCancelHttp && window.__lindoCancelHttp(' + JSON.stringify(key) + ');');
            } catch (_err) {
              // ignore
            }
          }
          pending.resolve(new BridgeHttpResponse(0, '[BRIDGE_DIAG:stale_after_pause] pausedMs=' + pauseMs.toString()));
          reaped += 1;
        }
      }
      if (reaped > 0) {
        DiagnosticLogger.info('NETWORK', 'ApiBridge', 'Reaped ' + reaped.toString() + ' stale requests after pause=' + pauseMs.toString() + 'ms');
      }
    }
    if (pauseMs >= ArkWebApiBridge.LONG_PAUSE_RECYCLE_THRESHOLD_MS) {
      const pausedAtMs: number = nowMs - pauseMs;
      const alreadyRecycledSincePause: boolean = this.lastRecycleAtMs > 0 &&
        (this.lastRecycleAtMs >= pausedAtMs || (nowMs - this.lastRecycleAtMs) < ArkWebApiBridge.SAME_ROUTE_RECYCLE_COALESCE_WINDOW_MS);
      if (!alreadyRecycledSincePause) {
        this.recycleHiddenBridge('long_pause_resume');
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
      reason.startsWith('net') &&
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
    DiagnosticLogger.info('NETWORK', 'ApiBridge', 'Recycling hidden ArkWeb bridge (reason=' + reason + ', ' + routeSig + ')');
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
          try {
            ctrl.runJavaScript('window.__lindoCancelHttp && window.__lindoCancelHttp(' + JSON.stringify(key) + ');');
          } catch (_err) {
            // ignore
          }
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
          try {
            ctrl.runJavaScript('window.__lindoCancelHttp && window.__lindoCancelHttp(' + JSON.stringify(key) + ');');
          } catch (_err) {
            // ignore
          }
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
