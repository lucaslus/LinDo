// @contract
// Owned state:    BackgroundChallengeTracker, Cf429AdaptiveClassifier, ReadCoalescer, ReadingTimingBackoff (per-instance / Rust-delegated)
// Inputs/Events:  challengeReadKey, adaptive token bucket, soft/hard CF429 classifier, timing backoff
// Forbidden:      UI imports, ArkWeb, DiscourseClient
// Log tag:        [harmony.net_policy.adapters]
// Targeted test:  node scripts/test-harmony-regressions.cjs && node scripts/test-harmony-parity-probes.cjs

import { asRecord, readBool, readNum, readStr } from '../../model/LinuxDoModels';
import { HarmonyRustSync, LindoCoreSyncDispatcher } from '../LindoCoreSyncDispatcher';
import { sha256Hex } from '../NetworkHistory';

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

  private readonly useScopeSingleton: boolean;
  private rustHandle: number = -1;
  private readWaves: number = 0;
  private lastReadWaveAtMs: number = 0;
  private consecutiveWriteHits: number = 0;
  private telemetryHitsWithoutCf: number = 0;
  private consecutiveTelemetryHits: number = 0;
  private lastHitAtMs: number = 0;

  constructor(useScopeSingleton: boolean = false) {
    this.useScopeSingleton = useScopeSingleton;
    if (!useScopeSingleton) {
      this.ensureHandle();
    }
  }

  private ensureHandle(): number {
    if (this.useScopeSingleton || !LindoCoreSyncDispatcher.hasInvoker()) {
      return -1;
    }
    if (this.rustHandle <= 0) {
      this.rustHandle = Math.floor(HarmonyRustSync.callNum(
        'ug_bg_tracker_create',
        HarmonyRustSync.scopedPrefix() +
          ',"staleResetWindowMs":180000,"readWaveWindowMs":25000,"writeBypassesHealthyClearance":false}',
        0
      ));
    }
    return this.rustHandle;
  }

  onBackgroundChallenge(
    isWrite: boolean,
    hasHealthyClearance: boolean,
    nowMs: number = Date.now(),
    isTelemetryPoll: boolean = false
  ): BackgroundChallengeDecision {
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.ensureHandle() > 0)) {
      let args: string = HarmonyRustSync.scopedPrefix();
      if (!this.useScopeSingleton) {
        args += ',"handle":' + this.rustHandle.toString();
      }
      args += ',"isWrite":' + (isWrite ? 'true' : 'false') +
        ',"hasHealthyClearance":' + (hasHealthyClearance ? 'true' : 'false') +
        ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) +
        ',"isTelemetryPoll":' + (isTelemetryPoll ? 'true' : 'false') + '}';
      const res: Record<string, Object> | null = HarmonyRustSync.callObj('ug_bg_tracker_on_challenge', args);
      if (res !== null) {
        return new BackgroundChallengeDecision(
          readBool(res, 'invalidateClearance', false),
          readBool(res, 'requestPrewarm', false),
          Math.floor(readNum(res, 'streak', 0)),
          Math.floor(readNum(res, 'writeStreak', 0)),
          readBool(res, 'rotateEchStickyIp', false)
        );
      }
    }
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
        false
      );
    }
    if (isWrite) {
      this.consecutiveWriteHits += 1;
    } else if (this.lastReadWaveAtMs === 0 || (nowMs - this.lastReadWaveAtMs) >= BackgroundChallengeTracker.READ_WAVE_COOLDOWN_MS) {
      this.readWaves += 1;
      this.lastReadWaveAtMs = nowMs;
    }
    if (!hasHealthyClearance) {
      return new BackgroundChallengeDecision(
        false,
        true,
        this.readWaves + this.consecutiveWriteHits,
        this.consecutiveWriteHits,
        (this.readWaves + this.consecutiveWriteHits) >= 2
      );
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
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.ensureHandle() > 0)) {
      let args: string = HarmonyRustSync.scopedPrefix();
      if (!this.useScopeSingleton) {
        args += ',"handle":' + this.rustHandle.toString();
      }
      HarmonyRustSync.callBool(
        'ug_bg_tracker_note_healthy',
        args + ',"isWrite":' + (isWrite ? 'true' : 'false') + '}'
      );
      return;
    }
    this.telemetryHitsWithoutCf = 0;
    this.consecutiveTelemetryHits = 0;
    this.readWaves = 0;
    this.lastReadWaveAtMs = 0;
    if (isWrite) {
      this.consecutiveWriteHits = 0;
      this.lastHitAtMs = 0;
    } else if (this.consecutiveWriteHits === 0) {
      this.lastHitAtMs = 0;
    }
  }

  reset(): void {
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.rustHandle > 0)) {
      let args: string = HarmonyRustSync.scopedPrefix();
      if (!this.useScopeSingleton) {
        args += ',"handle":' + this.rustHandle.toString();
      }
      HarmonyRustSync.callBool('ug_bg_tracker_reset', args + '}');
    }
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

  private readonly useScopeSingleton: boolean;
  private rustHandle: number = -1;
  private passTimesMs: number[] = [];
  private challenge429TimesMs: number[] = [];
  private lastPassAtMs: number = 0;
  private lastStickyRotateAtMs: number = 0;
  private loopActive: boolean = false;

  constructor(useScopeSingleton: boolean = false) {
    this.useScopeSingleton = useScopeSingleton;
    if (!useScopeSingleton) {
      this.ensureHandle();
    }
  }

  private ensureHandle(): number {
    if (this.useScopeSingleton || !LindoCoreSyncDispatcher.hasInvoker()) {
      return -1;
    }
    if (this.rustHandle <= 0) {
      this.rustHandle = Math.floor(HarmonyRustSync.callNum(
        'ug_loop_detector_create',
        HarmonyRustSync.scopedPrefix() + '}',
        0
      ));
    }
    return this.rustHandle;
  }

  private loopArgs(nowMs?: number): string {
    let args: string = HarmonyRustSync.scopedPrefix();
    if (!this.useScopeSingleton) {
      const h: number = this.ensureHandle();
      if (h > 0) {
        args += ',"handle":' + h.toString();
      }
    }
    if (nowMs !== undefined) {
      args += ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs);
    }
    return args;
  }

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
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.ensureHandle() > 0)) {
      HarmonyRustSync.callBool('ug_loop_note_verify_passed', this.loopArgs(nowMs) + '}');
      return;
    }
    this.prune(nowMs);
    this.passTimesMs.push(nowMs);
    this.lastPassAtMs = nowMs;
  }

  noteChallenge429(nowMs: number = Date.now()): boolean {
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.ensureHandle() > 0)) {
      return HarmonyRustSync.callBool('ug_loop_note_challenge_429', this.loopArgs(nowMs) + ',"background":false}');
    }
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

  noteBackgroundChallenge429(nowMs: number = Date.now()): void {
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.ensureHandle() > 0)) {
      HarmonyRustSync.callBool('ug_loop_note_challenge_429', this.loopArgs(nowMs) + ',"background":true}');
      return;
    }
    this.prune(nowMs);
    this.challenge429TimesMs.push(nowMs);
  }

  isLoopDetected(nowMs: number = Date.now()): boolean {
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.ensureHandle() > 0)) {
      return HarmonyRustSync.callBool('ug_loop_is_detected', this.loopArgs(nowMs) + '}');
    }
    this.prune(nowMs);
    return this.loopActive;
  }

  lastPassAgeSecs(nowMs: number = Date.now()): number {
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.ensureHandle() > 0)) {
      const status: Record<string, Object> | null = HarmonyRustSync.callObj('ug_loop_status', this.loopArgs(nowMs) + '}');
      return status !== null ? Math.floor(readNum(status, 'lastPassAgeSecs', -1)) : -1;
    }
    if (this.lastPassAtMs <= 0) {
      return -1;
    }
    return Math.floor(Math.max(0, nowMs - this.lastPassAtMs) / 1000);
  }

  recentChallenge429Count(nowMs: number = Date.now()): number {
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.ensureHandle() > 0)) {
      const status: Record<string, Object> | null = HarmonyRustSync.callObj('ug_loop_status', this.loopArgs(nowMs) + '}');
      return status !== null ? Math.floor(readNum(status, 'recentChallenge429Count', 0)) : 0;
    }
    this.prune(nowMs);
    return this.challenge429TimesMs.length;
  }

  shouldRotateEchStickyIpOnChallenge429(
    echActive: boolean,
    verifying: boolean,
    nowMs: number = Date.now()
  ): boolean {
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.ensureHandle() > 0)) {
      return HarmonyRustSync.callBool(
        'ug_loop_should_rotate_sticky_ip',
        this.loopArgs(nowMs) +
          ',"echActive":' + (echActive ? 'true' : 'false') +
          ',"verifying":' + (verifying ? 'true' : 'false') + '}'
      );
    }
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
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.ensureHandle() > 0)) {
      return HarmonyRustSync.callBool(
        'ug_loop_try_acquire_bg_sticky_rotate',
        this.loopArgs(nowMs) +
          ',"echActive":' + (echActive ? 'true' : 'false') +
          ',"verifying":' + (verifying ? 'true' : 'false') + '}'
      );
    }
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
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.rustHandle > 0)) {
      HarmonyRustSync.callBool('ug_loop_reset', this.loopArgs() + ',"clearDismiss":false}');
    }
    this.passTimesMs = [];
    this.challenge429TimesMs = [];
    this.lastPassAtMs = 0;
    this.lastStickyRotateAtMs = 0;
    this.loopActive = false;
  }
}

export function isPassiveBackgroundPollUrl(method: string, url: string): boolean {
  if (LindoCoreSyncDispatcher.hasInvoker()) {
    return HarmonyRustSync.callBool(
      'ug_is_passive_background_poll_url',
      '{"method":' + HarmonyRustSync.encodeStr(method) + ',"url":' + HarmonyRustSync.encodeStr(url) + '}'
    );
  }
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
  private readonly useScopeSingleton: boolean;
  private readonly scopeBucketName: string;
  private rustHandle: number = -1;
  private rate: number;
  private tokens: number;
  private lastRefillMs: number;
  private total429Count: number = 0;

  constructor(
    initialRate: number = 2.0,
    minRate: number = 0.5,
    maxRate: number = 2.0,
    maxBurst: number = 4.5,
    useScopeSingleton: boolean = false,
    scopeBucketName: string = 'api'
  ) {
    this.initialRate = initialRate;
    this.minRate = minRate;
    this.maxRate = maxRate;
    this.maxBurst = maxBurst;
    this.useScopeSingleton = useScopeSingleton;
    this.scopeBucketName = scopeBucketName;
    this.rate = Math.max(minRate, Math.min(maxRate, initialRate));
    this.tokens = maxBurst;
    this.lastRefillMs = Date.now();
    if (!useScopeSingleton) {
      this.ensureHandle();
    }
  }

  private ensureHandle(): number {
    if (this.useScopeSingleton || !LindoCoreSyncDispatcher.hasInvoker()) {
      return -1;
    }
    if (this.rustHandle <= 0) {
      this.rustHandle = Math.floor(HarmonyRustSync.callNum(
        'ug_bucket_create',
        HarmonyRustSync.scopedPrefix() +
          ',"initialRate":' + HarmonyRustSync.encodeFloat(this.initialRate) +
          ',"minRate":' + HarmonyRustSync.encodeFloat(this.minRate) +
          ',"maxRate":' + HarmonyRustSync.encodeFloat(this.maxRate) +
          ',"maxBurst":' + HarmonyRustSync.encodeFloat(this.maxBurst) +
          ',"nowMs":' + HarmonyRustSync.encodeInt(this.lastRefillMs) + '}',
        0
      ));
    }
    return this.rustHandle;
  }

  private bucketArgs(nowMs?: number): string {
    let args: string = HarmonyRustSync.scopedPrefix();
    if (this.useScopeSingleton) {
      args += ',"bucket":' + HarmonyRustSync.encodeStr(this.scopeBucketName);
    } else {
      const h: number = this.ensureHandle();
      if (h > 0) {
        args += ',"handle":' + h.toString();
      }
    }
    if (nowMs !== undefined) {
      args += ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs);
    }
    return args;
  }

  currentRate(): number {
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.ensureHandle() > 0)) {
      const st: Record<string, Object> | null = HarmonyRustSync.callObj('ug_bucket_status', this.bucketArgs() + '}');
      if (st !== null) {
        return readNum(st, 'rate', this.rate);
      }
    }
    return this.rate;
  }

  total429s(): number {
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.ensureHandle() > 0)) {
      const st: Record<string, Object> | null = HarmonyRustSync.callObj('ug_bucket_status', this.bucketArgs() + '}');
      if (st !== null) {
        return Math.floor(readNum(st, 'total429s', this.total429Count));
      }
    }
    return this.total429Count;
  }

  private effectiveBurst(): number {
    if (this.total429Count === 0 || this.rate >= this.initialRate) {
      return this.maxBurst;
    }
    const scaled: number = this.maxBurst * (this.rate / Math.max(0.1, this.initialRate));
    return Math.max(2.0, Math.min(this.maxBurst, scaled));
  }

  reserveDelayMs(nowMs: number = Date.now(), cost: number = 1.0): number {
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.ensureHandle() > 0)) {
      return Math.max(0, Math.floor(HarmonyRustSync.callNum(
        'ug_bucket_reserve_delay_ms',
        this.bucketArgs(nowMs) + ',"cost":' + HarmonyRustSync.encodeFloat(cost) + '}',
        0
      )));
    }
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
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.ensureHandle() > 0)) {
      HarmonyRustSync.callBool('ug_bucket_on_true_429', this.bucketArgs(nowMs) + '}');
      return;
    }
    this.total429Count += 1;
    this.rate = Math.max(this.minRate, this.rate * 0.55);
    this.tokens = Math.min(this.tokens, 0);
    this.lastRefillMs = nowMs;
  }

  onSuccess2xx(): void {
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.ensureHandle() > 0)) {
      HarmonyRustSync.callBool('ug_bucket_on_success_2xx', this.bucketArgs() + '}');
      return;
    }
    this.rate = Math.min(this.maxRate, this.rate + 0.12);
  }

  reset(nowMs: number = Date.now()): void {
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.rustHandle > 0)) {
      HarmonyRustSync.callBool('ug_bucket_reset', this.bucketArgs(nowMs) + '}');
    }
    this.rate = Math.max(this.minRate, Math.min(this.maxRate, this.initialRate));
    this.tokens = this.maxBurst;
    this.lastRefillMs = nowMs;
    this.total429Count = 0;
  }
}

export function challengeReadKey(generation: number, method: string, url: string): string {
  if (LindoCoreSyncDispatcher.hasInvoker()) {
    return HarmonyRustSync.callStr(
      'ug_challenge_read_key',
      '{"generation":' + HarmonyRustSync.encodeInt(generation) +
        ',"method":' + HarmonyRustSync.encodeStr(method) +
        ',"url":' + HarmonyRustSync.encodeStr(url) + '}'
    );
  }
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

  private readonly useScopeSingleton: boolean;
  private rustHandle: number = -1;
  private consecutiveHits: number = 0;
  private sessionHits: number = 0;
  private backoffUntilMs: number = 0;
  private operation: string | null = null;
  private manualUntilMs: number = 0;
  private earlyRetryUsed: boolean = false;

  constructor(useScopeSingleton: boolean = false) {
    this.useScopeSingleton = useScopeSingleton;
    if (!useScopeSingleton) {
      this.ensureHandle();
    }
  }

  private ensureHandle(): number {
    if (this.useScopeSingleton || !LindoCoreSyncDispatcher.hasInvoker()) {
      return -1;
    }
    if (this.rustHandle <= 0) {
      this.rustHandle = Math.floor(HarmonyRustSync.callNum(
        'ug_cf429_create',
        HarmonyRustSync.scopedPrefix() + '}',
        0
      ));
    }
    return this.rustHandle;
  }

  private cfArgs(nowMs?: number): string {
    let args: string = HarmonyRustSync.scopedPrefix();
    if (!this.useScopeSingleton) {
      const h: number = this.ensureHandle();
      if (h > 0) {
        args += ',"handle":' + h.toString();
      }
    }
    if (nowMs !== undefined) {
      args += ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs);
    }
    return args;
  }

  markManualRetry(nowMs: number = Date.now()): void {
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.ensureHandle() > 0)) {
      HarmonyRustSync.callBool('ug_cf429_mark_manual_retry', this.cfArgs(nowMs) + '}');
      return;
    }
    if (this.operation !== null) {
      this.manualUntilMs = nowMs + Cf429AdaptiveClassifier.MANUAL_RETRY_WINDOW_MS;
    }
  }

  consumeRetry(target: string | null, nowMs: number = Date.now()): boolean {
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.ensureHandle() > 0)) {
      return HarmonyRustSync.callBool(
        'ug_cf429_consume_retry',
        this.cfArgs(nowMs) + ',"target":' + HarmonyRustSync.encodeNullableStr(target) + '}'
      );
    }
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
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.ensureHandle() > 0)) {
      return Math.max(0, Math.floor(HarmonyRustSync.callNum(
        'ug_cf429_challenge_backoff',
        this.cfArgs(nowMs) +
          ',"target":' + HarmonyRustSync.encodeNullableStr(target) +
          ',"manual":' + (manual ? 'true' : 'false') + '}',
        0
      )));
    }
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
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.ensureHandle() > 0)) {
      const st: Record<string, Object> | null = HarmonyRustSync.callObj('ug_cf429_status', this.cfArgs(Date.now()) + '}');
      if (st !== null) {
        return Math.floor(readNum(st, 'consecutiveHits', 0));
      }
    }
    return this.consecutiveHits;
  }

  totalHitsSinceReset(): number {
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.ensureHandle() > 0)) {
      const st: Record<string, Object> | null = HarmonyRustSync.callObj('ug_cf429_status', this.cfArgs(Date.now()) + '}');
      if (st !== null) {
        return Math.floor(readNum(st, 'sessionHits', 0));
      }
    }
    return this.sessionHits;
  }

  backoffRemainingMs(nowMs: number = Date.now()): number {
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.ensureHandle() > 0)) {
      const st: Record<string, Object> | null = HarmonyRustSync.callObj('ug_cf429_status', this.cfArgs(nowMs) + '}');
      if (st !== null) {
        return Math.max(0, Math.floor(readNum(st, 'backoffRemainingMs', 0)));
      }
    }
    return Math.max(0, this.backoffUntilMs - nowMs);
  }

  isBackingOff(nowMs: number = Date.now()): boolean {
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.ensureHandle() > 0)) {
      const st: Record<string, Object> | null = HarmonyRustSync.callObj('ug_cf429_status', this.cfArgs(nowMs) + '}');
      if (st !== null) {
        return readBool(st, 'isBackingOff', false);
      }
    }
    return nowMs < this.backoffUntilMs;
  }

  confirm(target: string | null, nowMs: number = Date.now(), manualRetry: boolean = false): boolean {
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.ensureHandle() > 0)) {
      return HarmonyRustSync.callBool(
        'ug_cf429_confirm',
        this.cfArgs(nowMs) +
          ',"target":' + HarmonyRustSync.encodeNullableStr(target) +
          ',"manualRetry":' + (manualRetry ? 'true' : 'false') + '}'
      );
    }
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
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.ensureHandle() > 0)) {
      const st: Record<string, Object> | null = HarmonyRustSync.callObj('ug_cf429_status', this.cfArgs(Date.now()) + '}');
      if (st !== null) {
        return readBool(st, 'hasPendingRead', false);
      }
    }
    return this.operation !== null;
  }

  isPausedRead(target: string, nowMs: number = Date.now()): boolean {
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.ensureHandle() > 0)) {
      const st: Record<string, Object> | null = HarmonyRustSync.callObj(
        'ug_cf429_status',
        this.cfArgs(nowMs) + ',"target":' + HarmonyRustSync.encodeStr(target) + '}'
      );
      if (st !== null) {
        return readBool(st, 'isPausedRead', false);
      }
    }
    return this.operation === target && nowMs < this.backoffUntilMs;
  }

  reset(): void {
    if (LindoCoreSyncDispatcher.hasInvoker() && (this.useScopeSingleton || this.rustHandle > 0)) {
      HarmonyRustSync.callBool('ug_cf429_reset', this.cfArgs() + '}');
    }
    this.operation = null;
    this.manualUntilMs = 0;
    this.earlyRetryUsed = false;
    this.consecutiveHits = 0;
    this.sessionHits = 0;
    this.backoffUntilMs = 0;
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

