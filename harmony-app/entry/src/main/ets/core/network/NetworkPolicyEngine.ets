import { DiagnosticLogger } from '../diagnostics/DiagnosticLogger';
import { asRecord, readNum } from '../model/LinuxDoModels';
import { sha256Hex } from './NetworkHistory';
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
  sessionHits: number;

  constructor(
    kind: ForegroundChallenge429Kind,
    cooldownMs: number = 0,
    consecutiveHits: number = 0,
    sessionHits: number = 0
  ) {
    this.kind = kind;
    this.cooldownMs = cooldownMs;
    this.consecutiveHits = consecutiveHits;
    this.sessionHits = sessionHits;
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
  private nextQueuedSlotMs: number = 0;

  constructor(maxPerWindow: number = 6, windowMs: number = 3000) {
    this.maxPerWindow = maxPerWindow;
    this.windowMs = windowMs;
  }

  reserveDelayMs(nowMs: number = Date.now()): number {
    const cutoff: number = nowMs - this.windowMs;
    while (this.departuresMs.length > 0 && this.departuresMs[0] <= cutoff) {
      this.departuresMs.shift();
    }
    const available: number = this.departuresMs.length >= this.maxPerWindow
      ? ((this.departuresMs.shift() ?? nowMs) + this.windowMs)
      : nowMs;
    const queuedSlot: number = this.nextQueuedSlotMs > 0 ? this.nextQueuedSlotMs : nowMs;
    const departureAt: number = Math.max(nowMs, available, queuedSlot);
    this.nextQueuedSlotMs = departureAt > nowMs ? (departureAt + 100) : 0;
    this.departuresMs.push(departureAt);
    return Math.max(0, departureAt - nowMs);
  }

  reset(): void {
    this.departuresMs = [];
    this.nextQueuedSlotMs = 0;
  }
}

/**
 * 无代理 `Native ECH` 直连专属平滑微节流器（1:1 对齐 Android `EchDirectMicroPacer`）：
 * - 任意 6s 窗口内前 3 个请求 0ms 零延迟直通，保持首屏与正常看帖秒开体感；
 * - 连续快刷时从第 4 个请求起自动垫入至少 280ms 微间隔（封顶 1400ms），削平大陆直连打向单一 `-HKG` Anycast 边缘节点的瞬时毛刺；
 * - 代理 / VPN / `system_default`（`echActive === false`）下完全旁路（0ms）。
 */
export class EchDirectMicroPacer {
  private readonly freeBurst: number;
  private readonly windowMs: number;
  private readonly stepSpacingMs: number;
  private readonly maxWaitMs: number;
  private scheduledDeparturesMs: number[] = [];

  constructor(
    freeBurst: number = 3,
    windowMs: number = 6000,
    stepSpacingMs: number = 280,
    maxWaitMs: number = 1400
  ) {
    this.freeBurst = freeBurst;
    this.windowMs = windowMs;
    this.stepSpacingMs = stepSpacingMs;
    this.maxWaitMs = maxWaitMs;
  }

  reserveDelayMs(echActive: boolean, nowMs: number = Date.now()): number {
    if (!echActive) {
      return 0;
    }
    const cutoff: number = nowMs - this.windowMs;
    while (this.scheduledDeparturesMs.length > 0 && this.scheduledDeparturesMs[0] <= cutoff) {
      this.scheduledDeparturesMs.shift();
    }
    if (this.scheduledDeparturesMs.length < this.freeBurst) {
      this.scheduledDeparturesMs.push(nowMs);
      return 0;
    }
    const lastDep: number = this.scheduledDeparturesMs.length > 0
      ? this.scheduledDeparturesMs[this.scheduledDeparturesMs.length - 1]
      : nowMs;
    const departureAt: number = Math.min(nowMs + this.maxWaitMs, Math.max(nowMs, lastDep + this.stepSpacingMs));
    this.scheduledDeparturesMs.push(departureAt);
    return Math.max(0, departureAt - nowMs);
  }

  reset(): void {
    this.scheduledDeparturesMs = [];
  }
}

export class BackgroundChallengeDecision {
  readonly invalidateClearance: boolean;
  readonly requestPrewarm: boolean;
  readonly streak: number;
  readonly writeStreak: number;
  readonly rotateEchStickyIp: boolean;

  constructor(
    invalidateClearance: boolean,
    requestPrewarm: boolean,
    streak: number,
    writeStreak: number,
    rotateEchStickyIp: boolean = false
  ) {
    this.invalidateClearance = invalidateClearance;
    this.requestPrewarm = requestPrewarm;
    this.streak = streak;
    this.writeStreak = writeStreak;
    this.rotateEchStickyIp = rotateEchStickyIp;
  }
}

/**
 * 后台挑战追踪器（1:1 对齐 Android `v1.1.66-beta.4` `BackgroundChallengeTracker`）：
 * - 遥测/心跳（MessageBus / timings）挑战不污染健康 `cf_clearance`，连续 3 次撞盾则请求静默切换 ECH 出口；
 * - 后台读/写连续撞盾 >= 2 波直接触发 ECH Sticky IP 轮换。
 */
export class BackgroundChallengeTracker {
  private static readonly WINDOW_MS: number = 180_000;
  private static readonly READ_WAVE_COOLDOWN_MS: number = 25_000;

  private readWaves: number = 0;
  private lastReadWaveAtMs: number = 0;
  private consecutiveWriteHits: number = 0;
  private telemetryHitsWithoutCf: number = 0;
  private consecutiveTelemetryHits: number = 0;
  private lastHitAtMs: number = 0;

  onBackgroundChallenge(
    isWrite: boolean,
    hasHealthyClearance: boolean,
    nowMs: number = Date.now(),
    isTelemetryPoll: boolean = false
  ): BackgroundChallengeDecision {
    if (this.lastHitAtMs > 0 && (nowMs - this.lastHitAtMs) > BackgroundChallengeTracker.WINDOW_MS) {
      this.readWaves = 0;
      this.lastReadWaveAtMs = 0;
      this.consecutiveWriteHits = 0;
      this.telemetryHitsWithoutCf = 0;
      this.consecutiveTelemetryHits = 0;
    }
    this.lastHitAtMs = nowMs;
    if (isTelemetryPoll) {
      this.consecutiveTelemetryHits += 1;
      const rotateSticky: boolean = this.consecutiveTelemetryHits >= 3;
      if (rotateSticky) {
        this.consecutiveTelemetryHits = 0;
      }
      if (!hasHealthyClearance) {
        this.telemetryHitsWithoutCf += 1;
      } else {
        this.telemetryHitsWithoutCf = 0;
      }
      return new BackgroundChallengeDecision(
        false,
        !hasHealthyClearance && this.telemetryHitsWithoutCf === 1,
        this.readWaves + this.consecutiveWriteHits + this.telemetryHitsWithoutCf,
        this.consecutiveWriteHits,
        rotateSticky
      );
    }
    if (isWrite) {
      this.consecutiveWriteHits += 1;
      return new BackgroundChallengeDecision(
        false,
        true,
        this.readWaves + this.consecutiveWriteHits,
        this.consecutiveWriteHits,
        (this.readWaves + this.consecutiveWriteHits) >= 2
      );
    }
    if (this.lastReadWaveAtMs === 0 || (nowMs - this.lastReadWaveAtMs) >= BackgroundChallengeTracker.READ_WAVE_COOLDOWN_MS) {
      this.readWaves += 1;
      this.lastReadWaveAtMs = nowMs;
    }
    const shouldEscalate: boolean = this.consecutiveWriteHits >= 2 || this.readWaves >= 3;
    return new BackgroundChallengeDecision(
      shouldEscalate,
      shouldEscalate,
      this.readWaves + this.consecutiveWriteHits,
      this.consecutiveWriteHits,
      shouldEscalate
    );
  }

  noteHealthyResponse(isWrite: boolean): void {
    if (isWrite) {
      this.readWaves = 0;
      this.lastReadWaveAtMs = 0;
      this.consecutiveWriteHits = 0;
      this.consecutiveTelemetryHits = 0;
      this.lastHitAtMs = 0;
    } else {
      this.readWaves = 0;
      this.lastReadWaveAtMs = 0;
      if (this.consecutiveWriteHits === 0 && this.consecutiveTelemetryHits === 0) {
        this.lastHitAtMs = 0;
      }
    }
  }

  reset(): void {
    this.readWaves = 0;
    this.lastReadWaveAtMs = 0;
    this.consecutiveWriteHits = 0;
    this.telemetryHitsWithoutCf = 0;
    this.consecutiveTelemetryHits = 0;
    this.lastHitAtMs = 0;
  }
}

/**
 * 验证循环检测器与短间隔 `challenge-429` ECH Sticky IP 轮换决策器（1:1 对齐 Android `ChallengeLoopDetector`）。
 */
export class ChallengeLoopDetector {
  static readonly PASS_WINDOW_MS: number = 15 * 60_000;
  static readonly POST_PASS_429_WINDOW_MS: number = 10 * 60_000;
  static readonly SHORT_POST_PASS_ROTATE_WINDOW_MS: number = 5 * 60_000;
  static readonly STICKY_ROTATE_COOLDOWN_MS: number = 60_000;

  private passTimesMs: number[] = [];
  private challenge429TimesMs: number[] = [];
  private lastPassAtMs: number = 0;
  private lastStickyRotateAtMs: number = 0;
  private loopActive: boolean = false;

  private prune(nowMs: number): void {
    const passCutoff: number = nowMs - ChallengeLoopDetector.PASS_WINDOW_MS;
    while (this.passTimesMs.length > 0 && this.passTimesMs[0] < passCutoff) {
      this.passTimesMs.shift();
    }
    const hitCutoff: number = nowMs - ChallengeLoopDetector.POST_PASS_429_WINDOW_MS;
    while (this.challenge429TimesMs.length > 0 && this.challenge429TimesMs[0] < hitCutoff) {
      this.challenge429TimesMs.shift();
    }
    if (this.loopActive && (this.passTimesMs.length < 2 || this.challenge429TimesMs.length === 0)) {
      this.loopActive = false;
    }
  }

  noteVerifyPassed(nowMs: number = Date.now()): void {
    this.prune(nowMs);
    this.passTimesMs.push(nowMs);
    this.lastPassAtMs = nowMs;
  }

  noteChallenge429(nowMs: number = Date.now()): boolean {
    this.prune(nowMs);
    this.challenge429TimesMs.push(nowMs);
    if (
      this.passTimesMs.length >= 2 &&
      this.lastPassAtMs > 0 &&
      (nowMs - this.lastPassAtMs) <= ChallengeLoopDetector.POST_PASS_429_WINDOW_MS
    ) {
      this.loopActive = true;
    }
    return this.loopActive;
  }

  isLoopDetected(nowMs: number = Date.now()): boolean {
    this.prune(nowMs);
    return this.loopActive;
  }

  lastPassAgeSecs(nowMs: number = Date.now()): number {
    if (this.lastPassAtMs <= 0) {
      return -1;
    }
    return Math.floor(Math.max(0, nowMs - this.lastPassAtMs) / 1000);
  }

  recentChallenge429Count(nowMs: number = Date.now()): number {
    this.prune(nowMs);
    return this.challenge429TimesMs.length;
  }

  shouldRotateEchStickyIpOnChallenge429(
    echActive: boolean,
    verifying: boolean,
    nowMs: number = Date.now()
  ): boolean {
    if (!echActive || verifying) {
      return false;
    }
    this.prune(nowMs);
    if (
      this.lastStickyRotateAtMs > 0 &&
      nowMs >= this.lastStickyRotateAtMs &&
      (nowMs - this.lastStickyRotateAtMs) < ChallengeLoopDetector.STICKY_ROTATE_COOLDOWN_MS
    ) {
      return false;
    }
    const shortPostPassRepeat: boolean =
      this.lastPassAtMs > 0 &&
      nowMs >= this.lastPassAtMs &&
      (nowMs - this.lastPassAtMs) <= ChallengeLoopDetector.SHORT_POST_PASS_ROTATE_WINDOW_MS;
    const repeatedRecentChallenge429: boolean = this.challenge429TimesMs.length >= 2;
    if (!shortPostPassRepeat && !repeatedRecentChallenge429 && !this.isLoopDetected(nowMs)) {
      return false;
    }
    this.lastStickyRotateAtMs = nowMs;
    return true;
  }

  tryAcquireBackgroundStickyRotate(
    echActive: boolean,
    verifying: boolean,
    nowMs: number = Date.now()
  ): boolean {
    if (!echActive || verifying) {
      return false;
    }
    if (
      this.lastStickyRotateAtMs > 0 &&
      nowMs >= this.lastStickyRotateAtMs &&
      (nowMs - this.lastStickyRotateAtMs) < ChallengeLoopDetector.STICKY_ROTATE_COOLDOWN_MS
    ) {
      return false;
    }
    this.lastStickyRotateAtMs = nowMs;
    return true;
  }

  reset(): void {
    this.passTimesMs = [];
    this.challenge429TimesMs = [];
    this.lastPassAtMs = 0;
    this.lastStickyRotateAtMs = 0;
    this.loopActive = false;
  }
}

export function isPassiveBackgroundPollUrl(method: string, url: string): boolean {
  const trimmed: string = url.trim();
  const withoutOrigin: string = trimmed.startsWith('https://linux.do/')
    ? trimmed.slice('https://linux.do/'.length)
    : (trimmed.startsWith('/') ? trimmed.slice(1) : trimmed);
  const qIdx: number = withoutOrigin.indexOf('?');
  const noQuery: string = qIdx >= 0 ? withoutOrigin.slice(0, qIdx) : withoutOrigin;
  const hIdx: number = noQuery.indexOf('#');
  const cleanPath: string = hIdx >= 0 ? noQuery.slice(0, hIdx) : noQuery;
  const upperMethod: string = method.trim().toUpperCase();
  if (upperMethod === 'POST') {
    return cleanPath === 'topics/timings' || cleanPath === 'drafts.json' || cleanPath.startsWith('message-bus/');
  }
  if (upperMethod === 'GET') {
    if (
      cleanPath === 'latest.json' ||
      cleanPath === 'hot.json' ||
      cleanPath === 'new.json' ||
      cleanPath === 'unread.json' ||
      cleanPath === 'top.json' ||
      cleanPath === 'session/current.json' ||
      cleanPath === 'notifications.json' ||
      cleanPath === 'chat/api/me/channels' ||
      cleanPath === 'chat/api/me/channels.json'
    ) {
      return true;
    }
    return cleanPath.startsWith('t/') && cleanPath.endsWith('/posts.json');
  }
  return false;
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
    minRate: number = 0.5,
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

  private effectiveBurst(): number {
    if (this.total429Count === 0 || this.rate >= this.initialRate) {
      return this.maxBurst;
    }
    const scaled: number = this.maxBurst * (this.rate / Math.max(0.1, this.initialRate));
    return Math.max(2.0, Math.min(this.maxBurst, scaled));
  }

  currentMaxBurst(): number {
    return this.effectiveBurst();
  }

  reserveDelayMs(nowMs: number = Date.now(), cost: number = 1.0): number {
    const elapsedSec: number = Math.max(0, nowMs - this.lastRefillMs) / 1000.0;
    this.tokens = Math.min(this.effectiveBurst(), this.tokens + elapsedSec * this.rate);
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
      (this.waiters.length === 0 || this.pickNextEligibleIndex(nowMs) < 0);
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

export function challengeReadKey(generation: number, method: string, url: string): string {
  let target: string = url;
  if (url.startsWith('https://linux.do/t/') && url.includes('track_visit=')) {
    const qIdx: number = url.indexOf('?');
    if (qIdx >= 0) {
      const base: string = url.slice(0, qIdx);
      const rawParams: string[] = url.slice(qIdx + 1).split('&');
      const kept: string[] = [];
      for (let i: number = 0; i < rawParams.length; i++) {
        if (!rawParams[i].startsWith('track_visit=')) {
          kept.push(rawParams[i]);
        }
      }
      target = kept.length > 0 ? (base + '?' + kept.join('&')) : base;
    }
  }
  return sha256Hex(generation.toString() + '|' + method.toUpperCase() + '|' + target);
}

/**
 * 按操作维度退避的 CF 429 分类器（1:1 对齐 Android `v1.1.61` `Cf429AdaptiveClassifier`）：
 * - 首次命中 CF 429：按该读操作键退避 `30s`；
 * - 手动重试再次命中同一操作：升级退避 `60s`；
 * - 仅当同一读操作在有效窗口/手动重试下返回真实 2xx JSON 才确认清除，不被其他 2xx 或切网误清。
 */
export class Cf429AdaptiveClassifier {
  static readonly FIRST_BACKOFF_MS: number = 30_000;
  static readonly REPEAT_BACKOFF_MS: number = 60_000;
  static readonly MANUAL_RETRY_WINDOW_MS: number = 5_000;

  private consecutiveHits: number = 0;
  private sessionHits: number = 0;
  private backoffUntilMs: number = 0;
  private operation: string | null = null;
  private manualUntilMs: number = 0;
  private earlyRetryUsed: boolean = false;

  markManualRetry(nowMs: number = Date.now()): void {
    if (this.operation !== null) {
      this.manualUntilMs = nowMs + Cf429AdaptiveClassifier.MANUAL_RETRY_WINDOW_MS;
    }
  }

  consumeRetry(target: string | null, nowMs: number = Date.now()): boolean {
    if (target === null || target !== this.operation || nowMs >= this.manualUntilMs) {
      return false;
    }
    if (nowMs < this.backoffUntilMs && this.earlyRetryUsed) {
      return false;
    }
    this.earlyRetryUsed = nowMs < this.backoffUntilMs;
    this.manualUntilMs = 0;
    return true;
  }

  challengeBackoff(nowMs: number, target: string | null = 'default', manual: boolean = true): number {
    this.sessionHits += 1;
    if (nowMs >= this.backoffUntilMs) {
      const repeat: boolean = manual && target !== null && target === this.operation;
      this.operation = target;
      this.manualUntilMs = 0;
      this.earlyRetryUsed = false;
      if (!repeat) {
        this.consecutiveHits = 0;
      }
      const wait: number = repeat
        ? Cf429AdaptiveClassifier.REPEAT_BACKOFF_MS
        : Cf429AdaptiveClassifier.FIRST_BACKOFF_MS;
      this.backoffUntilMs = nowMs + wait;
      this.consecutiveHits += 1;
    }
    return Math.max(0, this.backoffUntilMs - nowMs);
  }

  currentConsecutiveHits(): number {
    return this.consecutiveHits;
  }

  totalHitsSinceReset(): number {
    return this.sessionHits;
  }

  backoffRemainingMs(nowMs: number = Date.now()): number {
    return Math.max(0, this.backoffUntilMs - nowMs);
  }

  isBackingOff(nowMs: number = Date.now()): boolean {
    return nowMs < this.backoffUntilMs;
  }

  confirm(target: string | null, nowMs: number = Date.now(), manualRetry: boolean = false): boolean {
    if (this.operation !== null && target !== this.operation) {
      return false;
    }
    if (nowMs < this.backoffUntilMs && !(manualRetry && target !== null && target === this.operation)) {
      return false;
    }
    this.reset();
    return true;
  }

  hasPendingRead(): boolean {
    return this.operation !== null;
  }

  isPausedRead(target: string, nowMs: number = Date.now()): boolean {
    return this.operation === target && nowMs < this.backoffUntilMs;
  }

  reset(): void {
    this.operation = null;
    this.manualUntilMs = 0;
    this.earlyRetryUsed = false;
    this.consecutiveHits = 0;
    this.sessionHits = 0;
    this.backoffUntilMs = 0;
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
 * 阅读进度上报专属退避器（1:1 对齐 Android `v1.1.68` / `v1.1.70` `ReadingTimingBackoff`）：
 * - 按 `sessionGeneration` 隔离；
 * - 命中 `/topics/timings` 429 或前台 `challenge-429` 时退避 `120s → 240s → 300s`（10 分钟空闲重置，`<4s` 重复命中合并）；
 * - 仅推迟 `POST /topics/timings`，绝不锁死 `/notifications.json`、聊天轮询或全局 API 令牌桶。
 */
export class ReadingTimingBackoff {
  private static readonly MIN_BACKOFF_MS: number = 120_000;
  private static readonly MAX_BACKOFF_MS: number = 300_000;
  private static readonly IDLE_RESET_MS: number = 600_000;
  private static readonly DEDUPE_MS: number = 4_000;

  private ownerGen: number = -1;
  private durationMs: number = 0;
  private untilMs: number = 0;
  private lastHitAtMs: number = 0;

  record(sessionGen: number, nowMs: number = Date.now()): number {
    if (this.lastHitAtMs > 0 && nowMs >= this.lastHitAtMs && (nowMs - this.lastHitAtMs) < ReadingTimingBackoff.DEDUPE_MS && this.ownerGen === sessionGen) {
      return Math.max(0, this.untilMs - nowMs);
    }
    if (this.durationMs <= 0 || this.ownerGen !== sessionGen || nowMs < this.lastHitAtMs || (nowMs - this.lastHitAtMs) > ReadingTimingBackoff.IDLE_RESET_MS) {
      this.durationMs = ReadingTimingBackoff.MIN_BACKOFF_MS;
      this.untilMs = 0;
    } else {
      this.durationMs = Math.min(ReadingTimingBackoff.MAX_BACKOFF_MS, Math.max(ReadingTimingBackoff.MIN_BACKOFF_MS, this.durationMs * 2));
    }
    this.ownerGen = sessionGen;
    this.lastHitAtMs = nowMs;
    this.untilMs = Math.max(this.untilMs, nowMs + this.durationMs);
    return Math.max(0, this.untilMs - nowMs);
  }

  remainingMs(sessionGen: number, nowMs: number = Date.now()): number {
    if (this.ownerGen !== sessionGen || this.untilMs <= nowMs) {
      return 0;
    }
    return this.untilMs - nowMs;
  }

  reset(): void {
    this.ownerGen = -1;
    this.durationMs = 0;
    this.untilMs = 0;
    this.lastHitAtMs = 0;
  }
}

/**
 * 统一网络治理策略引擎（对齐 Android `v1.1.59`–`v1.1.71` `NetworkPolicyEngine.kt` / `ReadRateLimitRecovery.kt` / `NetworkRecoveryPolicy.kt`）：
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
  static readonly FIRST_SOFT_CHALLENGE429_CROSS_OP_GUARD_MS: number = 6_000;
  private static readonly CANARY_DELAYS_MS: number[] = [4000, 8000, 16000];
  private static readonly CN_WAIT_RE: RegExp =
    /(?:等待|请稍候|再试|间隔)\s*(\d+)\s*(秒|分钟|分|小时|天)|(\d+)\s*(秒|分钟|分|小时|天)\s*(?:后|之后)?(?:再试|重试)/;
  private static readonly EN_WAIT_RE: RegExp =
    /(?:wait|try again in|retry in|again in)\s+(\d+)\s*(seconds?|secs?|minutes?|mins?|hours?|hrs?|days?)/i;

  private static readonly pacer: SlidingWindowPacer = new SlidingWindowPacer(6, 3000);
  private static readonly echDirectMicroPacer: EchDirectMicroPacer = new EchDirectMicroPacer();
  private static readonly tokenBucket: AdaptiveTokenBucket = new AdaptiveTokenBucket(2.0, 0.5, 4.2, 6.0);
  private static readonly mediaTokenBucket: AdaptiveTokenBucket = new AdaptiveTokenBucket(2.0, 0.8, 2.5, 3.0);
  private static readonly priorityGate: PriorityGate = new PriorityGate(3, 1, 4000);
  private static readonly cf429Classifier: Cf429AdaptiveClassifier = new Cf429AdaptiveClassifier();
  static readonly challengeLoopDetector: ChallengeLoopDetector = new ChallengeLoopDetector();
  private static readonly readingTimingBackoff: ReadingTimingBackoff = new ReadingTimingBackoff();
  private static readonly readCoalescer: ReadCoalescer<BridgeHttpResponse> = new ReadCoalescer<BridgeHttpResponse>();
  private static timingsHardChallengeStreak: number = 0;
  private static readingSyncVerifyNeeded: boolean = false;
  private static dismissedReadingSyncCfKey: string = '';

  private static serverRateLimitUntilMs: number = 0;
  private static backgroundReadWaitUntilMs: number = 0;
  private static mediaCooldownUntilMs: number = 0;
  private static rateLimitEpoch: number = 0;
  private static fgChallenge429CooldownUntilMs: number = 0;
  private static cfBlockUntilMs: number = 0;
  private static verifyAttentionNeeded: boolean = false;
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

  static getRateLimitEpoch(): number {
    return NetworkPolicyEngine.rateLimitEpoch;
  }

  static acquirePermit(priority: RequestPriority): Promise<PriorityPermit> {
    return NetworkPolicyEngine.priorityGate.acquire(priority);
  }

  static async paceOutgoingRequest(isBackground: boolean, echDirectActive: boolean = false): Promise<void> {
    const now: number = Date.now();
    const pacerWait: number = NetworkPolicyEngine.pacer.reserveDelayMs(now);
    const bucketCost: number = isBackground ? 1.0 : 0.85;
    const bucketWait: number = NetworkPolicyEngine.tokenBucket.reserveDelayMs(now, bucketCost);
    // 前台交互读（如点击打开帖子）不垫入后台预热累积的 ECH 微节流等待，仅记录发包槽位以保护后续后台突发
    const echMicroWait: number = isBackground
      ? NetworkPolicyEngine.echDirectMicroPacer.reserveDelayMs(echDirectActive, now)
      : Math.min(120, NetworkPolicyEngine.echDirectMicroPacer.reserveDelayMs(echDirectActive, now));
    const short429Wait: number = NetworkPolicyEngine.fgChallenge429CooldownUntilMs > now
      ? Math.min(NetworkPolicyEngine.FIRST_SOFT_CHALLENGE429_CROSS_OP_GUARD_MS, NetworkPolicyEngine.fgChallenge429CooldownUntilMs - now)
      : 0;
    const delayMs: number = Math.max(pacerWait, bucketWait, echMicroWait, short429Wait);
    if (delayMs > 0) {
      await NetworkPolicyEngine.sleepMs(delayMs);
    }
  }

  static deferReadingTimings(sessionGen: number, nowMs: number = Date.now()): number {
    return NetworkPolicyEngine.readingTimingBackoff.record(sessionGen, nowMs);
  }

  static getReadingTimingBackoffRemainingMs(sessionGen: number, nowMs: number = Date.now()): number {
    return NetworkPolicyEngine.readingTimingBackoff.remainingMs(sessionGen, nowMs);
  }

  static noteTimingsHardChallenge(cfKey: string = ''): boolean {
    NetworkPolicyEngine.timingsHardChallengeStreak += 1;
    if (NetworkPolicyEngine.timingsHardChallengeStreak >= 3) {
      const cleanKey: string = cfKey.trim() || '__missing_cf__';
      if (NetworkPolicyEngine.dismissedReadingSyncCfKey !== cleanKey) {
        NetworkPolicyEngine.readingSyncVerifyNeeded = true;
      }
    }
    return NetworkPolicyEngine.readingSyncVerifyNeeded;
  }

  static noteTimingsHealthy(): void {
    NetworkPolicyEngine.timingsHardChallengeStreak = 0;
    NetworkPolicyEngine.readingSyncVerifyNeeded = false;
    NetworkPolicyEngine.dismissedReadingSyncCfKey = '';
  }

  static isReadingSyncVerifyNeeded(): boolean {
    return NetworkPolicyEngine.readingSyncVerifyNeeded;
  }

  static dismissReadingSyncVerifyNotice(cfKey: string = ''): void {
    NetworkPolicyEngine.readingSyncVerifyNeeded = false;
    NetworkPolicyEngine.dismissedReadingSyncCfKey = cfKey.trim() || '__missing_cf__';
  }

  static resetReadingSyncChallengeState(): void {
    NetworkPolicyEngine.timingsHardChallengeStreak = 0;
    NetworkPolicyEngine.readingSyncVerifyNeeded = false;
    NetworkPolicyEngine.dismissedReadingSyncCfKey = '';
    NetworkPolicyEngine.readingTimingBackoff.reset();
  }

  static reserveMediaPaceDelayMs(nowMs: number = Date.now()): number {
    return NetworkPolicyEngine.mediaTokenBucket.reserveDelayMs(nowMs, 1.0);
  }

  static onMediaSuccess2xx(): void {
    NetworkPolicyEngine.mediaTokenBucket.onSuccess2xx();
  }

  static currentMediaRate(): number {
    return NetworkPolicyEngine.mediaTokenBucket.currentRate();
  }

  static mediaRecoveryDelayMs(nowMs: number = Date.now()): number {
    return Math.max(0, NetworkPolicyEngine.mediaCooldownUntilMs - nowMs,
      NetworkPolicyEngine.getServerRateLimitRemainingMs(nowMs), NetworkPolicyEngine.getBackgroundReadWaitRemainingMs(nowMs),
      NetworkPolicyEngine.getCfBlockUntilMs(nowMs) - nowMs, NetworkPolicyEngine.getCf429BackoffRemainingMs(nowMs));
  }

  static isMediaInCooldown(nowMs: number = Date.now()): boolean {
    return nowMs < NetworkPolicyEngine.mediaCooldownUntilMs;
  }

  static noteMediaRateLimit(
    isChallenge: boolean,
    retryAfterHeader: string = '',
    nowMs: number = Date.now()
  ): number {
    NetworkPolicyEngine.mediaTokenBucket.onTrue429(nowMs);
    const defaultMs: number = isChallenge ? 8000 : 4000;
    const rawHintMs: number = NetworkPolicyEngine.serverRetryAfterMs(retryAfterHeader, '', '', nowMs);
    const clampedHintMs: number = rawHintMs > 0 ? Math.max(4000, Math.min(60_000, rawHintMs)) : defaultMs;
    const waitMs: number = Math.max(defaultMs, clampedHintMs);
    NetworkPolicyEngine.mediaCooldownUntilMs = Math.max(NetworkPolicyEngine.mediaCooldownUntilMs, nowMs + waitMs);
    return waitMs;
  }

  static clearMediaCooldown(): void {
    NetworkPolicyEngine.mediaCooldownUntilMs = 0;
  }

  static shareRead(key: string, send: () => Promise<BridgeHttpResponse>): Promise<BridgeHttpResponse> {
    return NetworkPolicyEngine.readCoalescer.share(key, send);
  }

  static onTrue429(nowMs: number = Date.now()): void {
    NetworkPolicyEngine.tokenBucket.onTrue429(nowMs);
  }

  static onHealthy2xx(
    confirmedReadKey: string | null = null,
    wasManualRetry: boolean = false,
    dispatchedRateLimitEpoch: number = -1,
    nowMs: number = Date.now()
  ): boolean {
    NetworkPolicyEngine.tokenBucket.onSuccess2xx();
    NetworkPolicyEngine.fgProbeExhausted = false;
    NetworkPolicyEngine.resetReadRecoveryCanary();
    const confirmedChallenge: boolean = confirmedReadKey !== null
      ? NetworkPolicyEngine.cf429Classifier.confirm(confirmedReadKey, nowMs, wasManualRetry)
      : (!NetworkPolicyEngine.cf429Classifier.hasPendingRead());
    if (confirmedChallenge) {
      NetworkPolicyEngine.fgChallenge429CooldownUntilMs = 0;
      NetworkPolicyEngine.cfBlockUntilMs = 0;
      NetworkPolicyEngine.verifyAttentionNeeded = false;
    }
    if (
      dispatchedRateLimitEpoch >= 0 &&
      dispatchedRateLimitEpoch === NetworkPolicyEngine.rateLimitEpoch &&
      NetworkPolicyEngine.serverRateLimitUntilMs > 0 &&
      nowMs >= NetworkPolicyEngine.serverRateLimitUntilMs
    ) {
      NetworkPolicyEngine.serverRateLimitUntilMs = 0;
    }
    return confirmedChallenge;
  }

  static recordServerRateLimit(waitMs: number, nowMs: number = Date.now()): void {
    const safeMs: number = Number.isFinite(waitMs)
      ? Math.max(1000, Math.min(NetworkPolicyEngine.MAX_RETRY_AFTER_MS, Math.floor(waitMs)))
      : 2000;
    const nextUntil: number = nowMs + safeMs;
    if (nextUntil > NetworkPolicyEngine.serverRateLimitUntilMs) {
      NetworkPolicyEngine.serverRateLimitUntilMs = nextUntil;
      NetworkPolicyEngine.rateLimitEpoch += 1;
    }
    NetworkPolicyEngine.tokenBucket.onTrue429(nowMs);
  }

  static recordBackgroundRateLimit(waitMs: number, nowMs: number = Date.now()): void {
    const safeMs: number = Number.isFinite(waitMs)
      ? Math.max(2000, Math.min(NetworkPolicyEngine.MAX_RETRY_AFTER_MS, Math.floor(waitMs)))
      : 10_000;
    const nextUntil: number = nowMs + safeMs;
    if (nextUntil > NetworkPolicyEngine.backgroundReadWaitUntilMs) {
      NetworkPolicyEngine.backgroundReadWaitUntilMs = nextUntil;
    }
    NetworkPolicyEngine.tokenBucket.onTrue429(nowMs);
  }

  static getBackgroundReadWaitUntilMs(nowMs: number = Date.now()): number {
    if (NetworkPolicyEngine.backgroundReadWaitUntilMs > 0 && nowMs >= NetworkPolicyEngine.backgroundReadWaitUntilMs) {
      NetworkPolicyEngine.backgroundReadWaitUntilMs = 0;
    }
    return NetworkPolicyEngine.backgroundReadWaitUntilMs;
  }

  static getBackgroundReadWaitRemainingMs(nowMs: number = Date.now()): number {
    const until: number = NetworkPolicyEngine.getBackgroundReadWaitUntilMs(nowMs);
    return until > nowMs ? (until - nowMs) : 0;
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
    return NetworkPolicyEngine.getServerRateLimitRemainingMs(nowMs) > 0 ||
      NetworkPolicyEngine.getBackgroundReadWaitRemainingMs(nowMs) > 0 ||
      NetworkPolicyEngine.cf429Classifier.isBackingOff(nowMs) ||
      NetworkPolicyEngine.verifyAttentionNeeded ||
      NetworkPolicyEngine.fgProbeInFlight;
  }

  static hasPendingChallenge429Read(): boolean {
    return NetworkPolicyEngine.cf429Classifier.hasPendingRead();
  }

  static getCf429ConsecutiveHits(): number {
    return NetworkPolicyEngine.cf429Classifier.currentConsecutiveHits();
  }

  static getCf429SessionHits(): number {
    return NetworkPolicyEngine.cf429Classifier.totalHitsSinceReset();
  }

  static getCf429BackoffRemainingMs(nowMs: number = Date.now()): number {
    return NetworkPolicyEngine.cf429Classifier.backoffRemainingMs(nowMs);
  }

  static isVerifyAttentionNeeded(): boolean {
    return NetworkPolicyEngine.verifyAttentionNeeded;
  }

  static setVerifyAttentionNeeded(needed: boolean): void {
    NetworkPolicyEngine.verifyAttentionNeeded = needed;
  }

  static isPausedChallengeRead(readKey: string, nowMs: number = Date.now()): boolean {
    return readKey.length > 0 && NetworkPolicyEngine.cf429Classifier.isPausedRead(readKey, nowMs);
  }

  static consumeManualChallengeRetry(readKey: string, nowMs: number = Date.now()): boolean {
    return readKey.length > 0 && NetworkPolicyEngine.cf429Classifier.consumeRetry(readKey, nowMs);
  }

  static isChallenge429BackingOff(nowMs: number = Date.now()): boolean {
    return NetworkPolicyEngine.cf429Classifier.isBackingOff(nowMs);
  }

  static clearChallenge429BackoffOnVerifyPass(): void {
    NetworkPolicyEngine.cf429Classifier.reset();
    NetworkPolicyEngine.fgChallenge429CooldownUntilMs = 0;
    NetworkPolicyEngine.cfBlockUntilMs = 0;
    NetworkPolicyEngine.verifyAttentionNeeded = false;
    NetworkPolicyEngine.clearMediaCooldown();
    NetworkPolicyEngine.resetReadingSyncChallengeState();
  }

  static canResumePostImage(
    nowMs: number = Date.now(),
    isVerifying: boolean = false,
    bgChallengeCooldownUntilMs: number = 0
  ): boolean {
    if (isVerifying) {
      return false;
    }
    if (NetworkPolicyEngine.isMediaInCooldown(nowMs)) {
      return false;
    }
    if (NetworkPolicyEngine.getServerRateLimitRemainingMs(nowMs) > 0) {
      return false;
    }
    if (NetworkPolicyEngine.getBackgroundReadWaitRemainingMs(nowMs) > 0) {
      return false;
    }
    if (NetworkPolicyEngine.getCfBlockUntilMs(nowMs) > nowMs) {
      return false;
    }
    if (bgChallengeCooldownUntilMs > nowMs) {
      return false;
    }
    if (NetworkPolicyEngine.cf429Classifier.isBackingOff(nowMs)) {
      return false;
    }
    return true;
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

  /**
   * 首次软 `challenge-429`（`sessionHits <= 1`）且持有未受挑战的 `cf_clearance`（`!missingClearanceColdChallenge`）时：
   * - 同一操作（`same_op`）继续由 `cf429Classifier` 维持 30s 退避；
   * - 全局跨操作本地冷却仅施加 6s 突发缓冲，避免单个列表接口偶发 1 次软 429 就把点开其他话题一刀切本地锁死 30s；
   * - 若跨操作或重试触发第 2 次 `challenge-429`（`sessionHits >= 2`）或本就缺失健康 `cf_clearance`，则升级为完整全局退避。
   */
  static effectiveGlobalChallenge429CooldownMs(
    classifierRemainingMs: number,
    sessionHits: number,
    missingClearanceColdChallenge: boolean
  ): number {
    const safeRemain: number = Math.max(0, classifierRemainingMs);
    if (sessionHits <= 1 && !missingClearanceColdChallenge) {
      return Math.min(safeRemain, NetworkPolicyEngine.FIRST_SOFT_CHALLENGE429_CROSS_OP_GUARD_MS);
    }
    return safeRemain;
  }

  static noteForegroundChallenge429CrossOpCooldown(cooldownMs: number, nowMs: number = Date.now()): void {
    const clamped: number = Math.max(0, Math.floor(cooldownMs));
    if (clamped <= 0) {
      NetworkPolicyEngine.fgChallenge429CooldownUntilMs = 0;
      return;
    }
    const nextUntil: number = nowMs + clamped;
    if (nextUntil > NetworkPolicyEngine.fgChallenge429CooldownUntilMs) {
      NetworkPolicyEngine.fgChallenge429CooldownUntilMs = nextUntil;
    }
  }

  static getForegroundChallenge429CrossOpRemainingMs(nowMs: number = Date.now()): number {
    if (NetworkPolicyEngine.fgChallenge429CooldownUntilMs > 0 && nowMs >= NetworkPolicyEngine.fgChallenge429CooldownUntilMs) {
      NetworkPolicyEngine.fgChallenge429CooldownUntilMs = 0;
    }
    return NetworkPolicyEngine.fgChallenge429CooldownUntilMs > nowMs
      ? (NetworkPolicyEngine.fgChallenge429CooldownUntilMs - nowMs)
      : 0;
  }

  static handleForegroundChallenge429(
    status: number,
    rawBody: string,
    retryAfterHeader: string,
    hasHealthyIncumbentOrManual: boolean,
    nowMs: number = Date.now(),
    targetKey: string = 'default'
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
    const waitMs: number = NetworkPolicyEngine.cf429Classifier.challengeBackoff(
      nowMs,
      targetKey.length > 0 ? targetKey : 'default',
      hasHealthyIncumbentOrManual
    );
    NetworkPolicyEngine.verifyAttentionNeeded = true;
    const hits: number = NetworkPolicyEngine.cf429Classifier.currentConsecutiveHits();
    const sessionHits: number = NetworkPolicyEngine.cf429Classifier.totalHitsSinceReset();
    if (hits <= 1) {
      NetworkPolicyEngine.fgChallenge429CooldownUntilMs = Math.max(
        NetworkPolicyEngine.fgChallenge429CooldownUntilMs,
        nowMs + Math.min(waitMs, NetworkPolicyEngine.FIRST_SOFT_CHALLENGE429_CROSS_OP_GUARD_MS)
      );
      return new ForegroundChallenge429Result('short_cooldown', waitMs, hits, sessionHits);
    }
    return new ForegroundChallenge429Result('escalate_passive_attention', waitMs, hits, sessionHits);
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

  /**
   * 1:1 对齐 Android `v1.1.66` `prepareForManualRecovery`：
   * - 仅开启 5 秒手动重试窗口（`cf429Classifier.markManualRetry`）并重置自愈探测标志；
   * - 严禁清零滑动窗口 pacer、ECH micro-pacer 或绕过活跃 `serverRateLimitUntilMs` / 跨操作冷却。
   */
  static prepareForManualRecovery(nowMs: number = Date.now(), explicitRetry: boolean = true): void {
    if (explicitRetry) {
      NetworkPolicyEngine.cf429Classifier.markManualRetry(nowMs);
    }
    NetworkPolicyEngine.fgProbeExhausted = false;
    NetworkPolicyEngine.clearMediaCooldown();
    NetworkPolicyEngine.resetReadRecoveryCanary();
    DiagnosticLogger.info(
      'NETWORK',
      'PolicyEngine',
      'Armed recovery window (explicitRetry=' + (explicitRetry ? 'true' : 'false') + ', active server Retry-After and pacers preserved)'
    );
  }

  static resetForTest(): void {
    NetworkPolicyEngine.serverRateLimitUntilMs = 0;
    NetworkPolicyEngine.backgroundReadWaitUntilMs = 0;
    NetworkPolicyEngine.mediaCooldownUntilMs = 0;
    NetworkPolicyEngine.rateLimitEpoch = 0;
    NetworkPolicyEngine.fgChallenge429CooldownUntilMs = 0;
    NetworkPolicyEngine.cfBlockUntilMs = 0;
    NetworkPolicyEngine.verifyAttentionNeeded = false;
    NetworkPolicyEngine.fgProbeInFlight = false;
    NetworkPolicyEngine.fgProbeExhausted = false;
    NetworkPolicyEngine.cf429Classifier.reset();
    NetworkPolicyEngine.challengeLoopDetector.reset();
    NetworkPolicyEngine.pacer.reset();
    NetworkPolicyEngine.echDirectMicroPacer.reset();
    NetworkPolicyEngine.tokenBucket.reset();
    NetworkPolicyEngine.mediaTokenBucket.reset();
    NetworkPolicyEngine.resetReadRecoveryCanary();
  }

  static resetOnNetworkChange(): void {
    NetworkPolicyEngine.networkChangeEpoch += 1;
    NetworkPolicyEngine.pacer.reset();
    NetworkPolicyEngine.echDirectMicroPacer.reset();
    NetworkPolicyEngine.tokenBucket.reset();
    NetworkPolicyEngine.clearMediaCooldown();
    NetworkPolicyEngine.challengeLoopDetector.reset();
    NetworkPolicyEngine.fgProbeExhausted = false;
    NetworkPolicyEngine.resetReadRecoveryCanary();
    DiagnosticLogger.info(
      'NETWORK',
      'PolicyEngine',
      'Reset network pacer on route/network change (epoch=' + NetworkPolicyEngine.networkChangeEpoch.toString() + ')'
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

  static effectiveRetryAfter(
    status: number,
    retryAfterHeader: string,
    rateLimitResetHeader: string = '',
    nowMs: number = Date.now()
  ): string {
    if (status !== 429) {
      return retryAfterHeader;
    }
    const waitMs: number = NetworkPolicyEngine.serverRetryAfterMs(retryAfterHeader, rateLimitResetHeader, '', nowMs);
    if (waitMs <= 0) {
      return '';
    }
    return Math.floor(waitMs / 1000).toString();
  }

  static serverRetryAfterMs(
    retryAfterHeader: string,
    rateLimitResetHeader: string = '',
    body: string = '',
    nowMs: number = Date.now()
  ): number {
    const nowSec: number = Math.floor(nowMs / 1000);

    // 1. Retry-After header (whole-second clock matching Rust/Android; zero or expired hints must NOT mask reset/body)
    const ra: string = retryAfterHeader.trim();
    if (ra.length > 0) {
      if (/^\d+$/.test(ra)) {
        const secs: number = Number(ra);
        if (Number.isFinite(secs) && secs > 0) {
          return Math.min(604_800, Math.floor(secs)) * 1000;
        }
      } else {
        const parsedDateMs: number = Date.parse(ra);
        if (Number.isFinite(parsedDateMs) && parsedDateMs > 0) {
          const diffSecs: number = Math.floor(parsedDateMs / 1000) - nowSec;
          if (diffSecs > 0) {
            return Math.min(604_800, diffSecs) * 1000;
          }
        }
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

    // 3. Discourse JSON extras.wait_seconds / extras.time_left (supports number or numeric string)
    const trimmedBody: string = body.trim();
    if (trimmedBody.length > 0) {
      if (trimmedBody.startsWith('{')) {
        try {
          const parsed: Record<string, Object> | null = asRecord(JSON.parse(trimmedBody) as Object);
          if (parsed !== null) {
            const extras: Record<string, Object> | null = asRecord(parsed['extras']) ?? parsed;
            const waitKeys: string[] = ['wait_seconds', 'time_left'];
            for (let k = 0; k < waitKeys.length; k++) {
              const rawVal: Object | undefined = extras[waitKeys[k]];
              let hintSec: number = 0;
              if (typeof rawVal === 'number') {
                hintSec = rawVal;
              } else if (typeof rawVal === 'string') {
                hintSec = Number(rawVal.trim());
              } else {
                hintSec = readNum(extras, waitKeys[k], 0);
              }
              if (Number.isFinite(hintSec) && hintSec > 0) {
                return Math.ceil(Math.min(604_800, hintSec)) * 1000;
              }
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
