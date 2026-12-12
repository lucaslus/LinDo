import { DiagnosticLogger } from '../diagnostics/DiagnosticLogger';
import { asRecord, readNum } from '../model/LinuxDoModels';
import { BridgeHttpResponse } from './WebBridgeContract';

export type RequestPriority = 'low' | 'normal' | 'high';

export type Cf429DecisionKind = 'short_cooldown' | 'escalate_verify';

export class Cf429Classification {
  kind: Cf429DecisionKind;
  cooldownMs: number;

  constructor(kind: Cf429DecisionKind, cooldownMs: number = 0) {
    this.kind = kind;
    this.cooldownMs = cooldownMs;
  }
}

export type ForegroundChallenge429Kind = 'ignore' | 'short_cooldown' | 'escalate_passive_attention';

export class ForegroundChallenge429Result {
  kind: ForegroundChallenge429Kind;
  cooldownMs: number;
  consecutiveHits: number;

  constructor(kind: ForegroundChallenge429Kind, cooldownMs: number = 0, consecutiveHits: number = 0) {
    this.kind = kind;
    this.cooldownMs = cooldownMs;
    this.consecutiveHits = consecutiveHits;
  }
}

/**
 * 精确滑动时间窗速率限制器（对齐 Android `SlidingWindowPacer(6, 3000ms)`）：
 * 3s 滑窗内前 6 个请求零延迟直通，第 7 个起平滑错峰，杜绝突发请求触发 CF 429 速率盾。
 */
export class SlidingWindowPacer {
  private readonly maxPerWindow: number;
  private readonly windowMs: number;
  private departuresMs: number[] = [];

  constructor(maxPerWindow: number = 6, windowMs: number = 3000) {
    this.maxPerWindow = maxPerWindow;
    this.windowMs = windowMs;
  }

  reserveDelayMs(nowMs: number = Date.now()): number {
    const cutoff: number = nowMs - this.windowMs;
    while (this.departuresMs.length > 0 && this.departuresMs[0] <= cutoff) {
      this.departuresMs.shift();
    }
    if (this.departuresMs.length < this.maxPerWindow) {
      this.departuresMs.push(nowMs);
      return 0;
    }
    const oldest: number = this.departuresMs.shift() ?? nowMs;
    const departureAt: number = Math.max(nowMs, oldest + this.windowMs);
    this.departuresMs.push(departureAt);
    return Math.max(0, departureAt - nowMs);
  }

  reset(): void {
    this.departuresMs = [];
  }
}

/**
 * AIMD 自适应拥塞控制令牌桶（对齐 Android `AdaptiveTokenBucket`）：
 * - 真 429：乘性降速 ×0.55 并清空突发余额；
 * - 正常 2xx：加性恢复 +0.12 req/s 直至上限。
 */
export class AdaptiveTokenBucket {
  private readonly initialRate: number;
  private readonly minRate: number;
  private readonly maxRate: number;
  private readonly maxBurst: number;
  private rate: number;
  private tokens: number;
  private lastRefillMs: number;
  private total429Count: number = 0;

  constructor(
    initialRate: number = 2.0,
    minRate: number = 1.0,
    maxRate: number = 4.2,
    maxBurst: number = 4.5
  ) {
    this.initialRate = initialRate;
    this.minRate = minRate;
    this.maxRate = maxRate;
    this.maxBurst = maxBurst;
    this.rate = Math.max(minRate, Math.min(maxRate, initialRate));
    this.tokens = maxBurst;
    this.lastRefillMs = Date.now();
  }

  currentRate(): number {
    return this.rate;
  }

  total429s(): number {
    return this.total429Count;
  }

  reserveDelayMs(nowMs: number = Date.now(), cost: number = 1.0): number {
    const elapsedSec: number = Math.max(0, nowMs - this.lastRefillMs) / 1000.0;
    this.tokens = Math.min(this.maxBurst, this.tokens + elapsedSec * this.rate);
    this.lastRefillMs = nowMs;
    this.tokens -= cost;
    if (this.tokens >= 0) {
      return 0;
    }
    const safeRate: number = Math.max(0.2, this.rate);
    const waitMs: number = Math.floor(((-this.tokens) / safeRate) * 1000.0);
    return Math.max(0, Math.min(4000, waitMs));
  }

  onTrue429(nowMs: number = Date.now()): void {
    this.total429Count += 1;
    this.rate = Math.max(this.minRate, this.rate * 0.55);
    this.tokens = Math.min(this.tokens, 0);
    this.lastRefillMs = nowMs;
  }

  onSuccess2xx(): void {
    this.rate = Math.min(this.maxRate, this.rate + 0.12);
  }

  reset(nowMs: number = Date.now()): void {
    this.rate = Math.max(this.minRate, Math.min(this.maxRate, this.initialRate));
    this.tokens = this.maxBurst;
    this.lastRefillMs = nowMs;
    this.total429Count = 0;
  }
}

class GateWaiter {
  seq: number;
  priority: RequestPriority;
  enqueuedAtMs: number;
  resolve: (permit: PriorityPermit) => void;

  constructor(
    seq: number,
    priority: RequestPriority,
    enqueuedAtMs: number,
    resolve: (permit: PriorityPermit) => void
  ) {
    this.seq = seq;
    this.priority = priority;
    this.enqueuedAtMs = enqueuedAtMs;
    this.resolve = resolve;
  }
}

export class PriorityPermit {
  private readonly owner: PriorityGate;
  private readonly isLow: boolean;
  private released: boolean = false;

  constructor(owner: PriorityGate, isLow: boolean) {
    this.owner = owner;
    this.isLow = isLow;
  }

  release(): void {
    if (this.released) {
      return;
    }
    this.released = true;
    this.owner.releasePermit(this.isLow);
  }
}

/**
 * 3 级优先级并发门控（含 4s Aging 防饥饿 + 后台并发上限，对齐 Android `PriorityGate(3, 1, 4000ms)`）。
 */
export class PriorityGate {
  private readonly maxInflight: number;
  private readonly maxLowInflight: number;
  private readonly agingBoostAfterMs: number;
  private seqGen: number = 0;
  private inflight: number = 0;
  private lowInflight: number = 0;
  private waiters: GateWaiter[] = [];

  constructor(maxInflight: number = 3, maxLowInflight: number = 1, agingBoostAfterMs: number = 4000) {
    this.maxInflight = maxInflight;
    this.maxLowInflight = maxLowInflight;
    this.agingBoostAfterMs = agingBoostAfterMs;
  }

  private static priorityWeight(priority: RequestPriority): number {
    if (priority === 'high') {
      return 2;
    }
    if (priority === 'normal') {
      return 1;
    }
    return 0;
  }

  acquire(priority: RequestPriority, nowMs: number = Date.now()): Promise<PriorityPermit> {
    const isLow: boolean = priority === 'low';
    const canEnter: boolean =
      this.inflight < this.maxInflight &&
      (!isLow || this.lowInflight < this.maxLowInflight) &&
      this.waiters.length === 0;
    if (canEnter) {
      this.inflight += 1;
      if (isLow) {
        this.lowInflight += 1;
      }
      return Promise.resolve(new PriorityPermit(this, isLow));
    }
    return new Promise<PriorityPermit>((resolve: (permit: PriorityPermit) => void) => {
      const waiter: GateWaiter = new GateWaiter(++this.seqGen, priority, nowMs, resolve);
      this.waiters.push(waiter);
    });
  }

  releasePermit(wasLow: boolean): void {
    this.inflight = Math.max(0, this.inflight - 1);
    if (wasLow) {
      this.lowInflight = Math.max(0, this.lowInflight - 1);
    }
    const nowMs: number = Date.now();
    while (this.inflight < this.maxInflight && this.waiters.length > 0) {
      const idx: number = this.pickNextEligibleIndex(nowMs);
      if (idx < 0) {
        break;
      }
      const next: GateWaiter = this.waiters.splice(idx, 1)[0];
      const isLow: boolean = next.priority === 'low';
      this.inflight += 1;
      if (isLow) {
        this.lowInflight += 1;
      }
      next.resolve(new PriorityPermit(this, isLow));
    }
  }

  private pickNextEligibleIndex(nowMs: number): number {
    let bestIdx: number = -1;
    let bestScore: number = -1;
    let bestSeq: number = Number.MAX_SAFE_INTEGER;
    for (let i = 0; i < this.waiters.length; i++) {
      const w: GateWaiter = this.waiters[i];
      if (w.priority === 'low' && this.lowInflight >= this.maxLowInflight) {
        continue;
      }
      const aged: number = (nowMs - w.enqueuedAtMs) >= this.agingBoostAfterMs ? 1 : 0;
      const score: number = Math.min(2, PriorityGate.priorityWeight(w.priority) + aged);
      if (score > bestScore || (score === bestScore && w.seq < bestSeq)) {
        bestScore = score;
        bestSeq = w.seq;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  getInflightCount(): number {
    return this.inflight;
  }
}

/**
 * 自适应两段式 CF 429 分类器（对齐 Android `Cf429AdaptiveClassifier`）：
 * - 持有健康在位 `cf_clearance` 且首次突发 CF 429：短冷却 2.5s 保护健康票据；
 * - 12s 内连续第 2 次命中或无健康票据：升级进入验证提醒/轮换。
 */
export class Cf429AdaptiveClassifier {
  private readonly burstWindowMs: number;
  private readonly firstHitCooldownMs: number;
  private consecutiveHits: number = 0;
  private lastHitAtMs: number = 0;

  constructor(burstWindowMs: number = 12000, firstHitCooldownMs: number = 2500) {
    this.burstWindowMs = burstWindowMs;
    this.firstHitCooldownMs = firstHitCooldownMs;
  }

  classify(hasHealthyIncumbent: boolean, nowMs: number = Date.now()): Cf429Classification {
    if (this.lastHitAtMs > 0 && (nowMs - this.lastHitAtMs) > this.burstWindowMs) {
      this.consecutiveHits = 0;
    }
    this.lastHitAtMs = nowMs;
    this.consecutiveHits += 1;
    if (hasHealthyIncumbent && this.consecutiveHits === 1) {
      return new Cf429Classification('short_cooldown', this.firstHitCooldownMs);
    }
    return new Cf429Classification('escalate_verify', 0);
  }

  currentConsecutiveHits(): number {
    return this.consecutiveHits;
  }

  noteHealthy2xx(): void {
    this.consecutiveHits = 0;
    this.lastHitAtMs = 0;
  }

  reset(): void {
    this.consecutiveHits = 0;
    this.lastHitAtMs = 0;
  }
}

/**
 * 幂等请求重试预算（对齐 Android `AttemptBudget`）：
 * 仅允许 GET/HEAD/OPTIONS 对瞬时传输故障 (0/502/503/504) 退避重放，严禁自动重放写请求。
 */
export class AttemptBudget {
  readonly isIdempotent: boolean;
  private readonly maxTransientRetries: number;
  private transientUsed: number = 0;

  constructor(method: string, maxTransientRetries: number = 1) {
    const upper: string = method.toUpperCase();
    this.isIdempotent = upper === 'GET' || upper === 'HEAD' || upper === 'OPTIONS';
    this.maxTransientRetries = maxTransientRetries;
  }

  canRetryTransient(): boolean {
    return this.isIdempotent && this.transientUsed < this.maxTransientRetries;
  }

  consumeTransient(): boolean {
    if (!this.canRetryTransient()) {
      return false;
    }
    this.transientUsed += 1;
    return true;
  }
}

/**
 * 强类型并发读请求合并器（零 `as Promise` 强制类型转换，完全符合 ArkTS 严格类型规范）。
 */
export class ReadCoalescer<T> {
  private readonly flights: Map<string, Promise<T>> = new Map<string, Promise<T>>();

  share(key: string, send: () => Promise<T>): Promise<T> {
    const existing: Promise<T> | undefined = this.flights.get(key);
    if (existing !== undefined) {
      return existing;
    }
    const flight: Promise<T> = send().finally(() => {
      if (this.flights.get(key) === flight) {
        this.flights.delete(key);
      }
    });
    this.flights.set(key, flight);
    return flight;
  }
}

/**
 * 统一网络治理策略引擎（对齐 Android `v1.1.59` `NetworkPolicyEngine.kt` / `ReadRateLimitRecovery.kt` / `NetworkRecoveryPolicy.kt`）：
 * - 滑动窗限速 (`6 req / 3s`) + AIMD 令牌桶 (`2.0 req/s`, ×0.55 / +0.12) + 3 级优先级并发门控 (`maxInflight=3, maxLow=1`)；
 * - 同 URL 在途 GET 合并 (`shareRead`)；
 * - 4 来源 `Retry-After` 解析 + 429 恢复门控（冷却期阻断后台读，单前台探针等待 ≤10s）；
 * - `Cf429AdaptiveClassifier` 保护健康 `cf_clearance`；
 * - `observeReadRecovery` 4s → 8s → 16s 金丝雀自动恢复订阅。
 */
export class NetworkPolicyEngine {
  private static readonly MAX_RETRY_AFTER_MS: number = 604_800_000;
  private static readonly MAX_AUTO_RATE_LIMIT_WAIT_MS: number = 10_000;
  private static readonly DEFAULT_CF_BLOCK_MS: number = 90_000;
  private static readonly CANARY_DELAYS_MS: number[] = [4000, 8000, 16000];
  private static readonly CN_WAIT_RE: RegExp =
    /(?:等待|请稍候|再试|间隔)\s*(\d+)\s*(秒|分钟|分|小时|天)|(\d+)\s*(秒|分钟|分|小时|天)\s*(?:后|之后)?(?:再试|重试)/;
  private static readonly EN_WAIT_RE: RegExp =
    /(?:wait|try again in|retry in|again in)\s+(\d+)\s*(seconds?|secs?|minutes?|mins?|hours?|hrs?|days?)/i;

  private static readonly pacer: SlidingWindowPacer = new SlidingWindowPacer(6, 3000);
  private static readonly tokenBucket: AdaptiveTokenBucket = new AdaptiveTokenBucket(2.0, 1.0, 4.2, 4.5);
  private static readonly priorityGate: PriorityGate = new PriorityGate(3, 1, 4000);
  private static readonly cf429Classifier: Cf429AdaptiveClassifier = new Cf429AdaptiveClassifier(12000, 2500);
  private static readonly readCoalescer: ReadCoalescer<BridgeHttpResponse> = new ReadCoalescer<BridgeHttpResponse>();

  private static serverRateLimitUntilMs: number = 0;
  private static fgChallenge429CooldownUntilMs: number = 0;
  private static cfBlockUntilMs: number = 0;
  private static fgProbeInFlight: boolean = false;
  private static fgProbeExhausted: boolean = false;
  private static fgProbeWaiters: Array<() => void> = [];

  private static readRecoveryListeners: Array<() => void> = [];
  private static canaryAttempt: number = 0;
  private static canaryTimerId: number = -1;
  private static networkChangeEpoch: number = 0;

  static getNetworkChangeEpoch(): number {
    return NetworkPolicyEngine.networkChangeEpoch;
  }

  static acquirePermit(priority: RequestPriority): Promise<PriorityPermit> {
    return NetworkPolicyEngine.priorityGate.acquire(priority);
  }

  static async paceOutgoingRequest(isBackground: boolean): Promise<void> {
    const now: number = Date.now();
    const pacerWait: number = NetworkPolicyEngine.pacer.reserveDelayMs(now);
    const bucketCost: number = isBackground ? 1.0 : 0.85;
    const bucketWait: number = NetworkPolicyEngine.tokenBucket.reserveDelayMs(now, bucketCost);
    const short429Wait: number = NetworkPolicyEngine.fgChallenge429CooldownUntilMs > now
      ? Math.min(3500, NetworkPolicyEngine.fgChallenge429CooldownUntilMs - now)
      : 0;
    const delayMs: number = Math.max(pacerWait, bucketWait, short429Wait);
    if (delayMs > 0) {
      await NetworkPolicyEngine.sleepMs(delayMs);
    }
  }

  static shareRead(key: string, send: () => Promise<BridgeHttpResponse>): Promise<BridgeHttpResponse> {
    return NetworkPolicyEngine.readCoalescer.share(key, send);
  }

  static onTrue429(nowMs: number = Date.now()): void {
    NetworkPolicyEngine.tokenBucket.onTrue429(nowMs);
  }

  static onHealthy2xx(): void {
    NetworkPolicyEngine.tokenBucket.onSuccess2xx();
    NetworkPolicyEngine.cf429Classifier.noteHealthy2xx();
    NetworkPolicyEngine.fgProbeExhausted = false;
    NetworkPolicyEngine.fgChallenge429CooldownUntilMs = 0;
    NetworkPolicyEngine.cfBlockUntilMs = 0;
    NetworkPolicyEngine.resetReadRecoveryCanary();
  }

  static recordServerRateLimit(waitMs: number, nowMs: number = Date.now()): void {
    const safeMs: number = Number.isFinite(waitMs)
      ? Math.max(1000, Math.min(NetworkPolicyEngine.MAX_RETRY_AFTER_MS, Math.floor(waitMs)))
      : 2000;
    const nextUntil: number = nowMs + safeMs;
    if (nextUntil > NetworkPolicyEngine.serverRateLimitUntilMs) {
      NetworkPolicyEngine.serverRateLimitUntilMs = nextUntil;
    }
    NetworkPolicyEngine.tokenBucket.onTrue429(nowMs);
  }

  static getServerRateLimitUntilMs(nowMs: number = Date.now()): number {
    if (NetworkPolicyEngine.serverRateLimitUntilMs > 0 && nowMs >= NetworkPolicyEngine.serverRateLimitUntilMs) {
      NetworkPolicyEngine.serverRateLimitUntilMs = 0;
      NetworkPolicyEngine.fgProbeExhausted = false;
    }
    return NetworkPolicyEngine.serverRateLimitUntilMs;
  }

  static getServerRateLimitRemainingMs(nowMs: number = Date.now()): number {
    const until: number = NetworkPolicyEngine.getServerRateLimitUntilMs(nowMs);
    return until > nowMs ? (until - nowMs) : 0;
  }

  static shouldBlockBackgroundForRateLimit(nowMs: number = Date.now()): boolean {
    return NetworkPolicyEngine.getServerRateLimitRemainingMs(nowMs) > 0 || NetworkPolicyEngine.fgProbeInFlight;
  }

  static tryAcquireForegroundRateLimitProbe(nowMs: number = Date.now()): boolean {
    const remaining: number = NetworkPolicyEngine.getServerRateLimitRemainingMs(nowMs);
    if (remaining <= 0) {
      NetworkPolicyEngine.fgProbeExhausted = false;
      return true;
    }
    if (NetworkPolicyEngine.fgProbeExhausted || NetworkPolicyEngine.fgProbeInFlight) {
      return false;
    }
    if (remaining > NetworkPolicyEngine.MAX_AUTO_RATE_LIMIT_WAIT_MS) {
      return false;
    }
    NetworkPolicyEngine.fgProbeInFlight = true;
    return true;
  }

  static releaseForegroundRateLimitProbe(probeFailedWith429: boolean = false): void {
    if (probeFailedWith429) {
      NetworkPolicyEngine.fgProbeExhausted = true;
    }
    NetworkPolicyEngine.fgProbeInFlight = false;
    const waiters: Array<() => void> = NetworkPolicyEngine.fgProbeWaiters.slice();
    NetworkPolicyEngine.fgProbeWaiters = [];
    for (let i = 0; i < waiters.length; i++) {
      waiters[i]();
    }
  }

  /**
   * 前台读请求在活跃 429 冷却期内的单飞等待/探针门控（对齐 `ReadRateLimitRecovery.kt`）：
   * - 若无冷却期直接返回 `true`；
   * - 若已有前台探针运行，等待其结束再检查剩余冷却；
   * - 若剩余冷却 ≤ 10s 且尚未耗尽重试，独占探针并等待至冷却结束返回 `true`（调用方结束后必须调用 `releaseForegroundRateLimitProbe`）；
   * - 若剩余冷却 > 10s 或前一次探针仍返回 429，直接返回 `false` 避免 UI 无限转圈。
   */
  static async acquireForegroundRateLimitWindow(): Promise<boolean> {
    while (NetworkPolicyEngine.fgProbeInFlight) {
      await new Promise<void>((resolve: () => void) => {
        NetworkPolicyEngine.fgProbeWaiters.push(resolve);
      });
    }
    const now: number = Date.now();
    const remaining: number = NetworkPolicyEngine.getServerRateLimitRemainingMs(now);
    if (remaining <= 0) {
      NetworkPolicyEngine.fgProbeExhausted = false;
      return true;
    }
    if (NetworkPolicyEngine.fgProbeExhausted || remaining > NetworkPolicyEngine.MAX_AUTO_RATE_LIMIT_WAIT_MS) {
      return false;
    }
    NetworkPolicyEngine.fgProbeInFlight = true;
    const startedMs: number = now;
    while (true) {
      const curNow: number = Date.now();
      const rem: number = NetworkPolicyEngine.getServerRateLimitRemainingMs(curNow);
      if (rem <= 0) {
        return true;
      }
      if (rem > (NetworkPolicyEngine.MAX_AUTO_RATE_LIMIT_WAIT_MS - (curNow - startedMs))) {
        NetworkPolicyEngine.releaseForegroundRateLimitProbe(false);
        return false;
      }
      await NetworkPolicyEngine.sleepMs(Math.min(rem, 1000));
    }
  }

  static isForegroundRateLimitProbeActive(): boolean {
    return NetworkPolicyEngine.fgProbeInFlight;
  }

  /**
   * 供已持有前台探针（例如 `DiscourseClient.executeReadHttp` 已调用 `tryAcquireForegroundRateLimitProbe`）的调用链
   * 等待剩余冷却期结束再发包，避免重入 `acquireForegroundRateLimitWindow()` 造成自锁。
   */
  static async waitHeldForegroundRateLimitWindow(): Promise<boolean> {
    const startedMs: number = Date.now();
    while (true) {
      const curNow: number = Date.now();
      const rem: number = NetworkPolicyEngine.getServerRateLimitRemainingMs(curNow);
      if (rem <= 0) {
        return true;
      }
      if (rem > (NetworkPolicyEngine.MAX_AUTO_RATE_LIMIT_WAIT_MS - (curNow - startedMs))) {
        return false;
      }
      await NetworkPolicyEngine.sleepMs(Math.min(rem, 1000));
    }
  }

  static handleForegroundChallenge429(
    status: number,
    rawBody: string,
    retryAfterHeader: string,
    hasHealthyIncumbent: boolean,
    nowMs: number = Date.now()
  ): ForegroundChallenge429Result {
    if (status !== 429) {
      return new ForegroundChallenge429Result('ignore', 0, 0);
    }
    const trimmed: string = rawBody.trim();
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      return new ForegroundChallenge429Result('ignore', 0, 0);
    }
    const serverWait: number = NetworkPolicyEngine.serverRetryAfterMs(retryAfterHeader, '', '', nowMs);
    if (serverWait > 0) {
      return new ForegroundChallenge429Result('ignore', 0, 0);
    }
    const decision: Cf429Classification = NetworkPolicyEngine.cf429Classifier.classify(hasHealthyIncumbent, nowMs);
    const hits: number = NetworkPolicyEngine.cf429Classifier.currentConsecutiveHits();
    if (decision.kind === 'short_cooldown') {
      NetworkPolicyEngine.fgChallenge429CooldownUntilMs = Math.max(
        NetworkPolicyEngine.fgChallenge429CooldownUntilMs,
        nowMs + decision.cooldownMs
      );
      return new ForegroundChallenge429Result('short_cooldown', decision.cooldownMs, hits);
    }
    return new ForegroundChallenge429Result('escalate_passive_attention', 0, hits);
  }

  static noteCfChallenge(nowMs: number = Date.now(), durationMs: number = NetworkPolicyEngine.DEFAULT_CF_BLOCK_MS): void {
    const safeDuration: number = Math.max(5000, durationMs);
    const nextUntil: number = nowMs + safeDuration;
    if (nextUntil > NetworkPolicyEngine.cfBlockUntilMs) {
      NetworkPolicyEngine.cfBlockUntilMs = nextUntil;
    }
  }

  static getCfBlockUntilMs(nowMs: number = Date.now()): number {
    if (NetworkPolicyEngine.cfBlockUntilMs > 0 && nowMs >= NetworkPolicyEngine.cfBlockUntilMs) {
      NetworkPolicyEngine.cfBlockUntilMs = 0;
    }
    return NetworkPolicyEngine.cfBlockUntilMs;
  }

  static clearCfBlock(): void {
    NetworkPolicyEngine.cfBlockUntilMs = 0;
  }

  static prepareForManualRecovery(): void {
    NetworkPolicyEngine.serverRateLimitUntilMs = 0;
    NetworkPolicyEngine.fgChallenge429CooldownUntilMs = 0;
    NetworkPolicyEngine.cfBlockUntilMs = 0;
    NetworkPolicyEngine.fgProbeExhausted = false;
    NetworkPolicyEngine.cf429Classifier.reset();
    NetworkPolicyEngine.pacer.reset();
    NetworkPolicyEngine.resetReadRecoveryCanary();
    DiagnosticLogger.info('NETWORK', 'PolicyEngine', 'Cleared rate-limit & CF cooldowns for manual recovery');
  }

  static resetOnNetworkChange(): void {
    NetworkPolicyEngine.networkChangeEpoch += 1;
    NetworkPolicyEngine.cf429Classifier.reset();
    NetworkPolicyEngine.pacer.reset();
    NetworkPolicyEngine.tokenBucket.reset();
    NetworkPolicyEngine.fgChallenge429CooldownUntilMs = 0;
    NetworkPolicyEngine.fgProbeExhausted = false;
    NetworkPolicyEngine.cfBlockUntilMs = 0;
    NetworkPolicyEngine.resetReadRecoveryCanary();
    DiagnosticLogger.info(
      'NETWORK',
      'PolicyEngine',
      'Reset network policy on route/network change (epoch=' + NetworkPolicyEngine.networkChangeEpoch.toString() + ')'
    );
    NetworkPolicyEngine.notifyReadRecoveryListeners();
  }

  /**
   * 订阅瞬时错误金丝雀自动恢复回调（对齐 Android `observeReadRecovery` 4s → 8s → 16s）：
   * 返回取消订阅函数。
   */
  static subscribeReadRecovery(listener: () => void): () => void {
    if (!NetworkPolicyEngine.readRecoveryListeners.includes(listener)) {
      NetworkPolicyEngine.readRecoveryListeners.push(listener);
    }
    return () => {
      const idx: number = NetworkPolicyEngine.readRecoveryListeners.indexOf(listener);
      if (idx >= 0) {
        NetworkPolicyEngine.readRecoveryListeners.splice(idx, 1);
      }
    };
  }

  static scheduleReadRecoveryCanary(reason: string = 'transient_read_error'): void {
    if (NetworkPolicyEngine.canaryTimerId >= 0) {
      return;
    }
    if (NetworkPolicyEngine.canaryAttempt >= NetworkPolicyEngine.CANARY_DELAYS_MS.length) {
      return;
    }
    const delayMs: number = NetworkPolicyEngine.CANARY_DELAYS_MS[NetworkPolicyEngine.canaryAttempt];
    NetworkPolicyEngine.canaryAttempt += 1;
    DiagnosticLogger.info(
      'NETWORK',
      'ReadRecovery',
      'Scheduled canary retry #' + NetworkPolicyEngine.canaryAttempt.toString() + ' in ' + delayMs.toString() + 'ms (' + reason + ')'
    );
    NetworkPolicyEngine.canaryTimerId = setTimeout(() => {
      NetworkPolicyEngine.canaryTimerId = -1;
      const now: number = Date.now();
      if (NetworkPolicyEngine.getCfBlockUntilMs(now) > now) {
        return;
      }
      if (NetworkPolicyEngine.getServerRateLimitRemainingMs(now) > NetworkPolicyEngine.MAX_AUTO_RATE_LIMIT_WAIT_MS) {
        return;
      }
      NetworkPolicyEngine.notifyReadRecoveryListeners();
    }, delayMs);
  }

  static resetReadRecoveryCanary(): void {
    NetworkPolicyEngine.canaryAttempt = 0;
    if (NetworkPolicyEngine.canaryTimerId >= 0) {
      clearTimeout(NetworkPolicyEngine.canaryTimerId);
      NetworkPolicyEngine.canaryTimerId = -1;
    }
  }

  private static notifyReadRecoveryListeners(): void {
    const snapshot: Array<() => void> = NetworkPolicyEngine.readRecoveryListeners.slice();
    for (let i = 0; i < snapshot.length; i++) {
      try {
        snapshot[i]();
      } catch (_err) {
        // isolate subscriber errors
      }
    }
  }

  /**
   * 4 来源 `Retry-After` 解析（对齐 Android `NetworkPolicyEngine.parseRetryAfterMillis`）：
   * 1. `Retry-After` 响应头（秒数、RFC-7231 HTTP-Date 或 ISO-8601）；
   * 2. `X-RateLimit-Reset` 响应头（Unix epoch 秒或相对秒数）；
   * 3. Discourse JSON `extras.wait_seconds` / `extras.time_left`；
   * 4. 中英文错误提示文本（如 "请等待 2 分钟" / "try again in 15 seconds"）。
   */
  static parseRetryAfterMs(
    retryAfterHeader: string,
    rateLimitResetHeader: string = '',
    body: string = '',
    nowMs: number = Date.now()
  ): number {
    const parsed: number = NetworkPolicyEngine.serverRetryAfterMs(retryAfterHeader, rateLimitResetHeader, body, nowMs);
    return parsed > 0 ? parsed : 2000;
  }

  static serverRetryAfterMs(
    retryAfterHeader: string,
    rateLimitResetHeader: string = '',
    body: string = '',
    nowMs: number = Date.now()
  ): number {
    const nowSec: number = Math.floor(nowMs / 1000);

    // 1. Retry-After header
    const ra: string = retryAfterHeader.trim();
    if (ra.length > 0) {
      if (/^\d+$/.test(ra)) {
        const secs: number = Number(ra);
        if (Number.isFinite(secs) && secs >= 0) {
          return Math.min(604_800, Math.floor(secs)) * 1000;
        }
      }
      const parsedDateMs: number = Date.parse(ra);
      if (Number.isFinite(parsedDateMs) && parsedDateMs > 0) {
        const diff: number = parsedDateMs - nowMs;
        return Math.max(0, Math.min(NetworkPolicyEngine.MAX_RETRY_AFTER_MS, diff));
      }
    }

    // 2. X-RateLimit-Reset header (Unix epoch or delta seconds)
    const rl: string = rateLimitResetHeader.trim();
    if (rl.length > 0 && /^\d+$/.test(rl)) {
      const raw: number = Number(rl);
      if (Number.isFinite(raw)) {
        const secs: number = raw > 1_000_000_000 ? (raw - nowSec) : raw;
        if (secs > 0) {
          return Math.max(1, Math.min(604_800, Math.floor(secs))) * 1000;
        }
      }
    }

    // 3. Discourse JSON extras.wait_seconds / extras.time_left
    const trimmedBody: string = body.trim();
    if (trimmedBody.length > 0) {
      if (trimmedBody.startsWith('{')) {
        try {
          const parsed: Record<string, Object> | null = asRecord(JSON.parse(trimmedBody) as Object);
          if (parsed !== null) {
            const extras: Record<string, Object> | null = asRecord(parsed['extras']) ?? parsed;
            const waitSec: number = readNum(extras, 'wait_seconds', 0);
            if (Number.isFinite(waitSec) && waitSec > 0) {
              return Math.ceil(Math.min(604_800, waitSec)) * 1000;
            }
            const timeLeft: number = readNum(extras, 'time_left', 0);
            if (Number.isFinite(timeLeft) && timeLeft > 0) {
              return Math.ceil(Math.min(604_800, timeLeft)) * 1000;
            }
          }
        } catch (_parseErr) {
          // ignore non-JSON body
        }
      }

      // 4. CN / EN natural-language wait hints
      const cnMatch: RegExpExecArray | null = NetworkPolicyEngine.CN_WAIT_RE.exec(trimmedBody);
      if (cnMatch !== null) {
        const numStr: string = (cnMatch[1] ?? '').length > 0 ? (cnMatch[1] ?? '') : (cnMatch[3] ?? '');
        const unit: string = (cnMatch[2] ?? '').length > 0 ? (cnMatch[2] ?? '') : (cnMatch[4] ?? '');
        const n: number = Number(numStr);
        if (Number.isFinite(n) && n > 0) {
          let secs: number = n;
          if (unit === '天') {
            secs = n * 86_400;
          } else if (unit === '小时') {
            secs = n * 3_600;
          } else if (unit.startsWith('分')) {
            secs = n * 60;
          }
          return Math.max(1, Math.min(604_800, Math.floor(secs))) * 1000;
        }
      }

      const enMatch: RegExpExecArray | null = NetworkPolicyEngine.EN_WAIT_RE.exec(trimmedBody);
      if (enMatch !== null) {
        const n: number = Number(enMatch[1] ?? '');
        const unit: string = (enMatch[2] ?? '').toLowerCase();
        if (Number.isFinite(n) && n > 0) {
          let secs: number = n;
          if (unit.startsWith('day')) {
            secs = n * 86_400;
          } else if (unit.startsWith('hour') || unit.startsWith('hr')) {
            secs = n * 3_600;
          } else if (unit.startsWith('min')) {
            secs = n * 60;
          }
          return Math.max(1, Math.min(604_800, Math.floor(secs))) * 1000;
        }
      }
    }

    return 0;
  }

  static isTransientTransportFailure(status: number, body: string): boolean {
    if (status === 502 || status === 503 || status === 504) {
      return true;
    }
    if (status === 0) {
      if (body.includes('[BRIDGE_DIAG:native_cancelled]') ||
        body.includes('[BRIDGE_DIAG:app_paused]') ||
        body.includes('[BRIDGE_DIAG:logout]') ||
        body.includes('[BRIDGE_DIAG:switch_account]') ||
        body.includes('[BRIDGE_DIAG:add_account]')) {
        return false;
      }
      return true;
    }
    return false;
  }

  static buildDiagnosticSummary(): string {
    const now: number = Date.now();
    const rlRem: number = NetworkPolicyEngine.getServerRateLimitRemainingMs(now);
    const cfRem: number = Math.max(0, NetworkPolicyEngine.getCfBlockUntilMs(now) - now);
    return 'rate=' + NetworkPolicyEngine.tokenBucket.currentRate().toFixed(2) + '/s' +
      ' 429s=' + NetworkPolicyEngine.tokenBucket.total429s().toString() +
      ' inflight=' + NetworkPolicyEngine.priorityGate.getInflightCount().toString() +
      ' rlRemMs=' + rlRem.toString() +
      ' cfRemMs=' + cfRem.toString();
  }

  private static sleepMs(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(() => resolve(), ms);
    });
  }
}
