// @contract
// Owned state:    none (thin single-track ArkTS adapter delegating policy decisions to Rust lindo-core)
// Inputs/Events:  NetworkPolicyEngine, BackgroundChallengeTracker, ChallengeLoopDetector, challengeReadKey
// Forbidden:      re-implementing Rust policy engines in ArkTS
// Log tag:        [harmony.net_policy]
// Targeted test:  node scripts/test-harmony-regressions.cjs

import { DiagnosticLogger } from '../diagnostics/DiagnosticLogger';
import { readBool, readNum, readStr } from '../model/LinuxDoModels';
import { HarmonyRustSync } from './LindoCoreSyncDispatcher';
import { BridgeHttpResponse } from './WebBridgeContract';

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
  readonly isTelemetryPoll: boolean;
  readonly cooldownMs: number;

  constructor(
    invalidateClearance: boolean,
    requestPrewarm: boolean,
    streak: number,
    writeStreak: number,
    rotateEchStickyIp: boolean = false,
    isTelemetryPoll: boolean = false,
    cooldownMs: number = 30_000
  ) {
    this.invalidateClearance = invalidateClearance;
    this.requestPrewarm = requestPrewarm;
    this.streak = streak;
    this.writeStreak = writeStreak;
    this.rotateEchStickyIp = rotateEchStickyIp;
    this.isTelemetryPoll = isTelemetryPoll;
    this.cooldownMs = cooldownMs;
  }
}

export class BackgroundChallengeTracker {
  private readonly useScopeSingleton: boolean;
  private rustHandle: number = 0;

  constructor(useScopeSingleton: boolean = false) {
    this.useScopeSingleton = useScopeSingleton;
    if (!useScopeSingleton) {
      this.ensureHandle();
    }
  }

  private ensureHandle(): number {
    if (this.useScopeSingleton) {
      return 0;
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
    isTelemetryPoll: boolean = false,
    url: string = ''
  ): BackgroundChallengeDecision {
    if (!this.useScopeSingleton && this.ensureHandle() <= 0) {
      return new BackgroundChallengeDecision(false, false, 0, 0, false, isTelemetryPoll, isTelemetryPoll ? 0 : 30_000);
    }
    let args: string = HarmonyRustSync.scopedPrefix();
    if (!this.useScopeSingleton) {
      args += ',"handle":' + this.rustHandle.toString();
    }
    args += ',"isWrite":' + (isWrite ? 'true' : 'false') +
      ',"hasHealthyClearance":' + (hasHealthyClearance ? 'true' : 'false') +
      ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) +
      ',"isTelemetryPoll":' + (isTelemetryPoll ? 'true' : 'false');
    if (url.length > 0) {
      args += ',"url":' + HarmonyRustSync.encodeStr(url);
    }
    args += '}';
    const res: Record<string, Object> | null = HarmonyRustSync.callObj('ug_bg_tracker_on_challenge', args);
    if (res === null) {
      return new BackgroundChallengeDecision(false, false, 0, 0, false, isTelemetryPoll, isTelemetryPoll ? 0 : 30_000);
    }
    return new BackgroundChallengeDecision(
      readBool(res, 'invalidateClearance', false),
      readBool(res, 'requestPrewarm', false),
      Math.floor(readNum(res, 'streak', 0)),
      Math.floor(readNum(res, 'writeStreak', 0)),
      readBool(res, 'rotateEchStickyIp', false),
      readBool(res, 'isTelemetryPoll', isTelemetryPoll),
      Math.floor(readNum(res, 'cooldownMs', isTelemetryPoll ? 0 : 30_000))
    );
  }

  noteHealthyResponse(isWrite: boolean): void {
    if (!this.useScopeSingleton && this.ensureHandle() <= 0) {
      return;
    }
    let args: string = HarmonyRustSync.scopedPrefix();
    if (!this.useScopeSingleton) {
      args += ',"handle":' + this.rustHandle.toString();
    }
    HarmonyRustSync.callBool(
      'ug_bg_tracker_note_healthy',
      args + ',"isWrite":' + (isWrite ? 'true' : 'false') + '}'
    );
  }

  hasUnresolvedWriteChallenges(): boolean {
    if (!this.useScopeSingleton && this.rustHandle <= 0) {
      return false;
    }
    let args: string = HarmonyRustSync.scopedPrefix();
    if (!this.useScopeSingleton) {
      args += ',"handle":' + this.rustHandle.toString();
    }
    return HarmonyRustSync.callBool('ug_bg_tracker_has_unresolved_writes', args + '}');
  }

  reset(): void {
    if (!this.useScopeSingleton && this.rustHandle <= 0) {
      return;
    }
    let args: string = HarmonyRustSync.scopedPrefix();
    if (!this.useScopeSingleton) {
      args += ',"handle":' + this.rustHandle.toString();
    }
    HarmonyRustSync.callBool('ug_bg_tracker_reset', args + '}');
  }
}

export class ChallengeLoopDetector {
  private readonly useScopeSingleton: boolean;
  private rustHandle: number = 0;

  constructor(useScopeSingleton: boolean = false) {
    this.useScopeSingleton = useScopeSingleton;
    if (!useScopeSingleton) {
      this.ensureHandle();
    }
  }

  private ensureHandle(): number {
    if (this.useScopeSingleton) {
      return 0;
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
      args += ',"handle":' + this.ensureHandle().toString();
    }
    if (nowMs !== undefined) {
      args += ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs);
    }
    return args;
  }

  noteVerifyPassed(nowMs: number = Date.now()): void {
    if (!this.useScopeSingleton && this.ensureHandle() <= 0) {
      return;
    }
    HarmonyRustSync.callBool('ug_loop_note_verify_passed', this.loopArgs(nowMs) + '}');
  }

  noteChallenge429(nowMs: number = Date.now()): boolean {
    if (!this.useScopeSingleton && this.ensureHandle() <= 0) {
      return false;
    }
    return HarmonyRustSync.callBool('ug_loop_note_challenge_429', this.loopArgs(nowMs) + ',"background":false}');
  }

  noteBackgroundChallenge429(nowMs: number = Date.now()): void {
    if (!this.useScopeSingleton && this.ensureHandle() <= 0) {
      return;
    }
    HarmonyRustSync.callBool('ug_loop_note_challenge_429', this.loopArgs(nowMs) + ',"background":true}');
  }

  isLoopDetected(nowMs: number = Date.now()): boolean {
    if (!this.useScopeSingleton && this.ensureHandle() <= 0) {
      return false;
    }
    return HarmonyRustSync.callBool('ug_loop_is_detected', this.loopArgs(nowMs) + '}');
  }

  lastPassAgeSecs(nowMs: number = Date.now()): number {
    if (!this.useScopeSingleton && this.ensureHandle() <= 0) {
      return -1;
    }
    const status: Record<string, Object> | null = HarmonyRustSync.callObj('ug_loop_status', this.loopArgs(nowMs) + '}');
    return status !== null ? Math.floor(readNum(status, 'lastPassAgeSecs', -1)) : -1;
  }

  recentChallenge429Count(nowMs: number = Date.now()): number {
    if (!this.useScopeSingleton && this.ensureHandle() <= 0) {
      return 0;
    }
    const status: Record<string, Object> | null = HarmonyRustSync.callObj('ug_loop_status', this.loopArgs(nowMs) + '}');
    return status !== null ? Math.floor(readNum(status, 'recentChallenge429Count', 0)) : 0;
  }

  shouldRotateEchStickyIpOnChallenge429(
    echActive: boolean,
    verifying: boolean,
    nowMs: number = Date.now()
  ): boolean {
    if (!this.useScopeSingleton && this.ensureHandle() <= 0) {
      return false;
    }
    return HarmonyRustSync.callBool(
      'ug_loop_should_rotate_sticky_ip',
      this.loopArgs(nowMs) +
        ',"echActive":' + (echActive ? 'true' : 'false') +
        ',"verifying":' + (verifying ? 'true' : 'false') + '}'
    );
  }

  tryAcquireBackgroundStickyRotate(
    echActive: boolean,
    verifying: boolean,
    nowMs: number = Date.now()
  ): boolean {
    if (!this.useScopeSingleton && this.ensureHandle() <= 0) {
      return false;
    }
    return HarmonyRustSync.callBool(
      'ug_loop_try_acquire_bg_sticky_rotate',
      this.loopArgs(nowMs) +
        ',"echActive":' + (echActive ? 'true' : 'false') +
        ',"verifying":' + (verifying ? 'true' : 'false') + '}'
    );
  }

  reset(): void {
    if (!this.useScopeSingleton && this.rustHandle <= 0) {
      return;
    }
    HarmonyRustSync.callBool('ug_loop_reset', this.loopArgs() + ',"clearDismiss":false}');
  }
}

export function isPassiveBackgroundPollUrl(method: string, url: string): boolean {
  return HarmonyRustSync.callBool(
    'ug_is_passive_background_poll_url',
    '{"method":' + HarmonyRustSync.encodeStr(method) + ',"url":' + HarmonyRustSync.encodeStr(url) + '}'
  );
}

export class AdaptiveTokenBucket {
  private readonly initialRate: number;
  private readonly minRate: number;
  private readonly maxRate: number;
  private readonly maxBurst: number;
  private readonly useScopeSingleton: boolean;
  private readonly scopeBucketName: string;
  private rustHandle: number = 0;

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
    if (!useScopeSingleton) {
      this.ensureHandle();
    }
  }

  private ensureHandle(): number {
    if (this.useScopeSingleton) {
      return 0;
    }
    if (this.rustHandle <= 0) {
      this.rustHandle = Math.floor(HarmonyRustSync.callNum(
        'ug_bucket_create',
        HarmonyRustSync.scopedPrefix() +
          ',"initialRate":' + HarmonyRustSync.encodeFloat(this.initialRate) +
          ',"minRate":' + HarmonyRustSync.encodeFloat(this.minRate) +
          ',"maxRate":' + HarmonyRustSync.encodeFloat(this.maxRate) +
          ',"maxBurst":' + HarmonyRustSync.encodeFloat(this.maxBurst) +
          ',"nowMs":' + HarmonyRustSync.encodeInt(Date.now()) + '}',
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
      args += ',"handle":' + this.ensureHandle().toString();
    }
    if (nowMs !== undefined) {
      args += ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs);
    }
    return args;
  }

  currentRate(): number {
    if (!this.useScopeSingleton && this.ensureHandle() <= 0) {
      return this.initialRate;
    }
    const st: Record<string, Object> | null = HarmonyRustSync.callObj('ug_bucket_status', this.bucketArgs() + '}');
    return st !== null ? readNum(st, 'rate', this.initialRate) : this.initialRate;
  }

  total429s(): number {
    if (!this.useScopeSingleton && this.ensureHandle() <= 0) {
      return 0;
    }
    const st: Record<string, Object> | null = HarmonyRustSync.callObj('ug_bucket_status', this.bucketArgs() + '}');
    return st !== null ? Math.floor(readNum(st, 'total429s', 0)) : 0;
  }

  reserveDelayMs(nowMs: number = Date.now(), cost: number = 1.0): number {
    if (!this.useScopeSingleton && this.ensureHandle() <= 0) {
      return 0;
    }
    return Math.max(0, Math.floor(HarmonyRustSync.callNum(
      'ug_bucket_reserve_delay_ms',
      this.bucketArgs(nowMs) + ',"cost":' + HarmonyRustSync.encodeFloat(cost) + '}',
      0
    )));
  }

  onTrue429(nowMs: number = Date.now()): void {
    if (!this.useScopeSingleton && this.ensureHandle() <= 0) {
      return;
    }
    HarmonyRustSync.callBool('ug_bucket_on_true_429', this.bucketArgs(nowMs) + '}');
  }

  onSuccess2xx(): void {
    if (!this.useScopeSingleton && this.ensureHandle() <= 0) {
      return;
    }
    HarmonyRustSync.callBool('ug_bucket_on_success_2xx', this.bucketArgs() + '}');
  }

  reset(nowMs: number = Date.now()): void {
    if (!this.useScopeSingleton && this.rustHandle <= 0) {
      return;
    }
    HarmonyRustSync.callBool('ug_bucket_reset', this.bucketArgs(nowMs) + '}');
  }
}

export function challengeReadKey(generation: number, method: string, url: string): string {
  return HarmonyRustSync.callStr(
    'ug_challenge_read_key',
    '{"generation":' + HarmonyRustSync.encodeInt(generation) +
      ',"method":' + HarmonyRustSync.encodeStr(method) +
      ',"url":' + HarmonyRustSync.encodeStr(url) + '}'
  );
}

export class Cf429AdaptiveClassifier {
  private readonly useScopeSingleton: boolean;
  private rustHandle: number = 0;

  constructor(useScopeSingleton: boolean = false) {
    this.useScopeSingleton = useScopeSingleton;
    if (!useScopeSingleton) {
      this.ensureHandle();
    }
  }

  private ensureHandle(): number {
    if (this.useScopeSingleton) {
      return 0;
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
      args += ',"handle":' + this.ensureHandle().toString();
    }
    if (nowMs !== undefined) {
      args += ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs);
    }
    return args;
  }

  currentConsecutiveHits(): number {
    if (!this.useScopeSingleton && this.ensureHandle() <= 0) {
      return 0;
    }
    const st: Record<string, Object> | null = HarmonyRustSync.callObj('ug_cf429_status', this.cfArgs(Date.now()) + '}');
    return st !== null ? Math.floor(readNum(st, 'consecutiveHits', 0)) : 0;
  }

  totalHitsSinceReset(): number {
    if (!this.useScopeSingleton && this.ensureHandle() <= 0) {
      return 0;
    }
    const st: Record<string, Object> | null = HarmonyRustSync.callObj('ug_cf429_status', this.cfArgs(Date.now()) + '}');
    return st !== null ? Math.floor(readNum(st, 'sessionHits', 0)) : 0;
  }

  backoffRemainingMs(nowMs: number = Date.now()): number {
    if (!this.useScopeSingleton && this.ensureHandle() <= 0) {
      return 0;
    }
    const st: Record<string, Object> | null = HarmonyRustSync.callObj('ug_cf429_status', this.cfArgs(nowMs) + '}');
    return st !== null ? Math.max(0, Math.floor(readNum(st, 'backoffRemainingMs', 0))) : 0;
  }

  hasPendingRead(): boolean {
    if (!this.useScopeSingleton && this.ensureHandle() <= 0) {
      return false;
    }
    const st: Record<string, Object> | null = HarmonyRustSync.callObj('ug_cf429_status', this.cfArgs(Date.now()) + '}');
    return st !== null && readBool(st, 'hasPendingRead', false);
  }

  isPausedRead(target: string, nowMs: number = Date.now()): boolean {
    if (!this.useScopeSingleton && this.ensureHandle() <= 0) {
      return false;
    }
    const st: Record<string, Object> | null = HarmonyRustSync.callObj(
      'ug_cf429_status',
      this.cfArgs(nowMs) + ',"target":' + HarmonyRustSync.encodeStr(target) + '}'
    );
    return st !== null && readBool(st, 'isPausedRead', false);
  }

  reset(): void {
    if (!this.useScopeSingleton && this.rustHandle <= 0) {
      return;
    }
    HarmonyRustSync.callBool('ug_cf429_reset', this.cfArgs() + '}');
  }
}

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
 * 统一网络治理策略薄适配层（100% 委托 Rust `lindo-core` `unified_net_guard` 状态机，零 ArkTS 回退镜像）。
 */
export class NetworkPolicyEngine {
  private static readonly MAX_AUTO_RATE_LIMIT_WAIT_MS: number = 10_000;
  private static readonly DEFAULT_CF_BLOCK_MS: number = 90_000;
  static readonly FIRST_SOFT_CHALLENGE429_CROSS_OP_GUARD_MS: number = 6_000;
  private static readonly CANARY_DELAYS_MS: number[] = [4000, 8000, 16000];

  private static readonly tokenBucket: AdaptiveTokenBucket = new AdaptiveTokenBucket(2.0, 0.5, 2.0, 6.0, true, 'api');
  private static readonly mediaTokenBucket: AdaptiveTokenBucket = new AdaptiveTokenBucket(2.0, 0.8, 2.5, 3.0, true, 'media');
  private static readonly cf429Classifier: Cf429AdaptiveClassifier = new Cf429AdaptiveClassifier(true);
  static readonly challengeLoopDetector: ChallengeLoopDetector = new ChallengeLoopDetector(true);
  private static readonly readCoalescer: ReadCoalescer<BridgeHttpResponse> = new ReadCoalescer<BridgeHttpResponse>();

  private static readRecoveryListeners: Array<() => void> = [];
  private static canaryAttempt: number = 0;
  private static canaryTimerId: number = -1;

  private static queryStatus(
    nowMs: number = Date.now(),
    isVerifying: boolean = false,
    bgChallengeCooldownUntilMs: number = 0
  ): Record<string, Object> | null {
    return HarmonyRustSync.callObj(
      'ug_net_query_status',
      HarmonyRustSync.scopedPrefix() +
        ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) +
        ',"isVerifying":' + (isVerifying ? 'true' : 'false') +
        ',"bgChallengeCooldownUntilMs":' + HarmonyRustSync.encodeInt(bgChallengeCooldownUntilMs) + '}'
    );
  }

  static getNetworkChangeEpoch(): number {
    const st: Record<string, Object> | null = NetworkPolicyEngine.queryStatus();
    return st !== null ? Math.floor(readNum(st, 'networkChangeEpoch', 0)) : 0;
  }

  static getRateLimitEpoch(): number {
    const st: Record<string, Object> | null = NetworkPolicyEngine.queryStatus();
    return st !== null ? Math.floor(readNum(st, 'rateLimitEpoch', 0)) : 0;
  }

  static deferReadingTimings(sessionGen: number, nowMs: number = Date.now()): number {
    return Math.max(0, Math.floor(HarmonyRustSync.callNum(
      'ug_net_defer_reading_timings',
      HarmonyRustSync.scopedPrefix() +
        ',"sessionGen":' + HarmonyRustSync.encodeInt(sessionGen) +
        ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}',
      0
    )));
  }

  static getReadingTimingBackoffRemainingMs(sessionGen: number, nowMs: number = Date.now()): number {
    return Math.max(0, Math.floor(HarmonyRustSync.callNum(
      'ug_net_reading_timings_remaining_ms',
      HarmonyRustSync.scopedPrefix() +
        ',"sessionGen":' + HarmonyRustSync.encodeInt(sessionGen) +
        ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}',
      0
    )));
  }

  static noteTimingsHardChallenge(cfKey: string = '', nowMs: number = Date.now(), netSig: string = ''): boolean {
    const effectiveSig: string = netSig.length > 0 ? netSig : ('net_' + NetworkPolicyEngine.getNetworkChangeEpoch().toString());
    const res: Record<string, Object> | null = HarmonyRustSync.callObj(
      'ug_net_note_reading_sync_challenge',
      HarmonyRustSync.scopedPrefix() +
        ',"carriedCf":' + HarmonyRustSync.encodeStr(cfKey) +
        ',"netSig":' + HarmonyRustSync.encodeStr(effectiveSig) +
        ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}'
    );
    return res !== null && readBool(res, 'readingSyncVerifyNeeded', false);
  }

  static noteTimingsHealthy(): void {
    HarmonyRustSync.callBool(
      'ug_net_note_reading_sync_healthy',
      HarmonyRustSync.scopedPrefix() + '}'
    );
  }

  static isReadingSyncVerifyNeeded(): boolean {
    const res: Record<string, Object> | null = HarmonyRustSync.callObj(
      'ug_net_reading_sync_status',
      HarmonyRustSync.scopedPrefix() + '}'
    );
    return res !== null && readBool(res, 'readingSyncVerifyNeeded', false);
  }

  static getReadingSyncStatus(): Record<string, Object> | null {
    return HarmonyRustSync.callObj(
      'ug_net_reading_sync_status',
      HarmonyRustSync.scopedPrefix() + '}'
    );
  }

  static verificationBlockDelayMsForStreak(streak: number): number {
    return Math.max(90_000, Math.floor(HarmonyRustSync.callNum(
      'ug_screentrack_verification_block_delay_ms',
      '{"streak":' + HarmonyRustSync.encodeInt(streak) + '}',
      90_000
    )));
  }

  static armReadingSyncForceVerify(): void {
    HarmonyRustSync.callObj(
      'ug_net_arm_reading_sync_force_verify',
      HarmonyRustSync.scopedPrefix() + '}'
    );
  }

  static consumeReadingSyncForceVerify(): boolean {
    return HarmonyRustSync.callBool(
      'ug_net_consume_reading_sync_force_verify',
      HarmonyRustSync.scopedPrefix() + '}'
    );
  }

  static onReadingSyncVerifyFinishedWithoutPass(nowMs: number = Date.now(), netSig: string = ''): void {
    const effectiveSig: string = netSig.length > 0 ? netSig : ('net_' + NetworkPolicyEngine.getNetworkChangeEpoch().toString());
    HarmonyRustSync.callObj(
      'ug_net_on_verify_finished_without_pass',
      HarmonyRustSync.scopedPrefix() +
        ',"netSig":' + HarmonyRustSync.encodeStr(effectiveSig) +
        ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}'
    );
  }

  static dismissReadingSyncVerifyNotice(cfKey: string = '', nowMs: number = Date.now(), netSig: string = ''): void {
    const effectiveSig: string = netSig.length > 0 ? netSig : ('net_' + NetworkPolicyEngine.getNetworkChangeEpoch().toString());
    HarmonyRustSync.callObj(
      'ug_net_dismiss_reading_sync_hint',
      HarmonyRustSync.scopedPrefix() +
        ',"carriedCf":' + HarmonyRustSync.encodeStr(cfKey) +
        ',"netSig":' + HarmonyRustSync.encodeStr(effectiveSig) +
        ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}'
    );
  }

  static resetReadingSyncChallengeState(): void {
    HarmonyRustSync.callBool(
      'ug_net_reset_reading_sync_challenge',
      HarmonyRustSync.scopedPrefix() + ',"clearDismiss":true}'
    );
    HarmonyRustSync.callBool(
      'ug_net_reset_reading_timings',
      HarmonyRustSync.scopedPrefix() + '}'
    );
  }

  static reserveMediaPaceDelayMs(nowMs: number = Date.now()): number {
    return NetworkPolicyEngine.mediaTokenBucket.reserveDelayMs(nowMs, 1.0);
  }

  static onMediaSuccess2xx(): void {
    NetworkPolicyEngine.mediaTokenBucket.onSuccess2xx();
  }

  static mediaRecoveryDelayMs(nowMs: number = Date.now()): number {
    const st: Record<string, Object> | null = NetworkPolicyEngine.queryStatus(nowMs);
    return st !== null ? Math.max(0, Math.floor(readNum(st, 'mediaRecoveryDelayMs', 0))) : 0;
  }

  static isMediaInCooldown(nowMs: number = Date.now()): boolean {
    const st: Record<string, Object> | null = NetworkPolicyEngine.queryStatus(nowMs);
    return st !== null && readBool(st, 'mediaInCooldown', false);
  }

  static noteMediaRateLimit(
    isChallenge: boolean,
    retryAfterHeader: string = '',
    nowMs: number = Date.now()
  ): number {
    return Math.max(0, Math.floor(HarmonyRustSync.callNum(
      'ug_net_note_media_rate_limit',
      HarmonyRustSync.scopedPrefix() +
        ',"isChallenge":' + (isChallenge ? 'true' : 'false') +
        ',"retryAfterHeader":' + HarmonyRustSync.encodeStr(retryAfterHeader) +
        ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}',
      isChallenge ? 8000 : 4000
    )));
  }

  static clearMediaCooldown(): void {
    HarmonyRustSync.callBool('ug_net_clear_media_cooldown', HarmonyRustSync.scopedPrefix() + '}');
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
    nowMs: number = Date.now(),
    allowClearChallengeGates: boolean = true
  ): boolean {
    if (allowClearChallengeGates) {
      NetworkPolicyEngine.resetReadRecoveryCanary();
    }
    const res: Record<string, Object> | null = HarmonyRustSync.callObj(
      'ug_net_on_healthy_2xx',
      HarmonyRustSync.scopedPrefix() +
        ',"confirmedReadKey":' + HarmonyRustSync.encodeNullableStr(confirmedReadKey) +
        ',"wasManualRetry":' + (wasManualRetry ? 'true' : 'false') +
        ',"dispatchedRateLimitEpoch":' + HarmonyRustSync.encodeInt(dispatchedRateLimitEpoch) +
        ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) +
        ',"allowClearChallengeGates":' + (allowClearChallengeGates ? 'true' : 'false') + '}'
    );
    return readBool(res, 'confirmedChallenge', false);
  }

  static recordServerRateLimit(waitMs: number, nowMs: number = Date.now()): void {
    const safeArg: string = Number.isFinite(waitMs) ? HarmonyRustSync.encodeInt(waitMs) : 'null';
    HarmonyRustSync.callBool(
      'ug_net_record_server_rate_limit',
      HarmonyRustSync.scopedPrefix() + ',"waitMs":' + safeArg + ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}'
    );
  }

  static recordBackgroundRateLimit(waitMs: number, nowMs: number = Date.now()): void {
    const safeArg: string = Number.isFinite(waitMs) ? HarmonyRustSync.encodeInt(waitMs) : 'null';
    HarmonyRustSync.callBool(
      'ug_net_record_bg_rate_limit',
      HarmonyRustSync.scopedPrefix() + ',"waitMs":' + safeArg + ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}'
    );
  }

  static getBackgroundReadWaitUntilMs(nowMs: number = Date.now()): number {
    const st: Record<string, Object> | null = NetworkPolicyEngine.queryStatus(nowMs);
    return st !== null ? Math.max(0, Math.floor(readNum(st, 'backgroundReadWaitUntilMs', 0))) : 0;
  }

  static getBackgroundReadWaitRemainingMs(nowMs: number = Date.now()): number {
    const st: Record<string, Object> | null = NetworkPolicyEngine.queryStatus(nowMs);
    return st !== null ? Math.max(0, Math.floor(readNum(st, 'backgroundReadWaitRemainingMs', 0))) : 0;
  }

  static getServerRateLimitUntilMs(nowMs: number = Date.now()): number {
    const st: Record<string, Object> | null = NetworkPolicyEngine.queryStatus(nowMs);
    return st !== null ? Math.max(0, Math.floor(readNum(st, 'serverRateLimitUntilMs', 0))) : 0;
  }

  static getServerRateLimitRemainingMs(nowMs: number = Date.now()): number {
    const st: Record<string, Object> | null = NetworkPolicyEngine.queryStatus(nowMs);
    return st !== null ? Math.max(0, Math.floor(readNum(st, 'serverRateLimitRemainingMs', 0))) : 0;
  }

  static shouldBlockBackgroundForRateLimit(nowMs: number = Date.now()): boolean {
    const st: Record<string, Object> | null = NetworkPolicyEngine.queryStatus(nowMs);
    return st !== null && readBool(st, 'shouldBlockBackgroundForRateLimit', false);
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
    const st: Record<string, Object> | null = NetworkPolicyEngine.queryStatus();
    return st !== null && readBool(st, 'verifyAttentionNeeded', false);
  }

  static hasUnresolvedForegroundWriteChallenge(): boolean {
    const st: Record<string, Object> | null = NetworkPolicyEngine.queryStatus();
    return st !== null && readBool(st, 'hasUnresolvedForegroundWriteChallenge', false);
  }

  static setVerifyAttentionNeeded(needed: boolean): void {
    HarmonyRustSync.callBool(
      'ug_net_set_verify_attention',
      HarmonyRustSync.scopedPrefix() + ',"needed":' + (needed ? 'true' : 'false') + '}'
    );
  }

  static isPausedChallengeRead(readKey: string, nowMs: number = Date.now()): boolean {
    return readKey.length > 0 && NetworkPolicyEngine.cf429Classifier.isPausedRead(readKey, nowMs);
  }

  static clearChallenge429BackoffOnVerifyPass(): void {
    HarmonyRustSync.callBool('ug_net_clear_429_on_verify_pass', HarmonyRustSync.scopedPrefix() + '}');
    NetworkPolicyEngine.clearMediaCooldown();
    NetworkPolicyEngine.resetReadingSyncChallengeState();
  }

  static canResumePostImage(
    nowMs: number = Date.now(),
    isVerifying: boolean = false,
    bgChallengeCooldownUntilMs: number = 0
  ): boolean {
    const st: Record<string, Object> | null = NetworkPolicyEngine.queryStatus(nowMs, isVerifying, bgChallengeCooldownUntilMs);
    return st !== null ? readBool(st, 'canResumePostImage', !isVerifying) : !isVerifying;
  }

  static effectiveGlobalChallenge429CooldownMs(
    classifierRemainingMs: number,
    sessionHits: number,
    missingClearanceColdChallenge: boolean
  ): number {
    return Math.max(0, Math.floor(HarmonyRustSync.callNum(
      'ug_effective_global_challenge_429_cooldown_ms',
      '{"classifierRemainingMs":' + HarmonyRustSync.encodeInt(classifierRemainingMs) +
        ',"sessionHits":' + HarmonyRustSync.encodeInt(sessionHits) +
        ',"missingClearanceColdChallenge":' + (missingClearanceColdChallenge ? 'true' : 'false') + '}',
      0
    )));
  }

  static noteForegroundChallenge429CrossOpCooldown(cooldownMs: number, nowMs: number = Date.now()): void {
    HarmonyRustSync.callBool(
      'ug_net_note_fg_429_cross_op',
      HarmonyRustSync.scopedPrefix() +
        ',"cooldownMs":' + HarmonyRustSync.encodeInt(cooldownMs) +
        ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}'
    );
  }

  static handleForegroundChallenge429(
    status: number,
    rawBody: string,
    retryAfterHeader: string,
    hasHealthyIncumbentOrManual: boolean,
    nowMs: number = Date.now(),
    targetKey: string = 'default'
  ): ForegroundChallenge429Result {
    const op: string = targetKey.length > 0 ? targetKey : 'default';
    const res: Record<string, Object> | null = HarmonyRustSync.callObj(
      'ug_net_fg_handle_challenge_429',
      HarmonyRustSync.scopedPrefix() +
        ',"status":' + HarmonyRustSync.encodeInt(status) +
        ',"rawBody":' + HarmonyRustSync.encodeStr(rawBody) +
        ',"retryAfterHeader":' + HarmonyRustSync.encodeStr(retryAfterHeader) +
        ',"rateLimitResetHeader":""' +
        ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) +
        ',"operation":' + HarmonyRustSync.encodeStr(op) +
        ',"manualRetry":' + (hasHealthyIncumbentOrManual ? 'true' : 'false') +
        ',"requireChallengeHtml":false' +
        ',"recordLoopDetector":false}'
    );
    if (res === null) {
      return new ForegroundChallenge429Result('ignore', 0, 0, 0);
    }
    const rawKind: string = readStr(res, 'kind', 'ignore');
    const mappedKind: ForegroundChallenge429Kind = rawKind === 'short_cooldown'
      ? 'short_cooldown'
      : (rawKind === 'escalate_passive_attention' ? 'escalate_passive_attention' : 'ignore');
    return new ForegroundChallenge429Result(
      mappedKind,
      Math.max(0, Math.floor(readNum(res, 'cooldownMs', 0))),
      Math.max(0, Math.floor(readNum(res, 'consecutiveHits', 0))),
      Math.max(0, Math.floor(readNum(res, 'sessionHits', 0)))
    );
  }

  static noteCfChallenge(nowMs: number = Date.now(), durationMs: number = NetworkPolicyEngine.DEFAULT_CF_BLOCK_MS): void {
    HarmonyRustSync.callBool(
      'ug_net_note_cf_challenge',
      HarmonyRustSync.scopedPrefix() +
        ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) +
        ',"durationMs":' + HarmonyRustSync.encodeInt(durationMs) + '}'
    );
  }

  static getCfBlockUntilMs(nowMs: number = Date.now()): number {
    const st: Record<string, Object> | null = NetworkPolicyEngine.queryStatus(nowMs);
    return st !== null ? Math.max(0, Math.floor(readNum(st, 'cfBlockUntilMs', 0))) : 0;
  }

  static clearCfBlock(): void {
    HarmonyRustSync.callBool('ug_net_clear_cf_block', HarmonyRustSync.scopedPrefix() + '}');
  }

  static prepareForManualRecovery(nowMs: number = Date.now(), explicitRetry: boolean = true): void {
    HarmonyRustSync.callBool(
      'ug_net_prepare_manual_recovery',
      HarmonyRustSync.scopedPrefix() +
        ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) +
        ',"explicitRetry":' + (explicitRetry ? 'true' : 'false') + '}'
    );
    NetworkPolicyEngine.resetReadRecoveryCanary();
    DiagnosticLogger.info(
      'NETWORK',
      'PolicyEngine',
      'Armed recovery window (explicitRetry=' + (explicitRetry ? 'true' : 'false') + ', active server Retry-After and pacers preserved)'
    );
  }

  static resetForTest(): void {
    HarmonyRustSync.callBool(
      'ug_net_reset_for_testing',
      HarmonyRustSync.scopedPrefix() + ',"nowMs":' + HarmonyRustSync.encodeInt(Date.now()) + '}'
    );
    NetworkPolicyEngine.resetReadRecoveryCanary();
  }

  static resetOnNetworkChange(): void {
    const res: Record<string, Object> | null = HarmonyRustSync.callObj(
      'ug_net_reset_on_network_change',
      HarmonyRustSync.scopedPrefix() +
        ',"nowMs":' + HarmonyRustSync.encodeInt(Date.now()) +
        ',"keepRateLimit":false,"resetCfAuth":false,"resetReadingSync":false}'
    );
    const epochLog: number = Math.floor(readNum(res, 'networkChangeEpoch', 1));
    NetworkPolicyEngine.resetReadRecoveryCanary();
    DiagnosticLogger.info(
      'NETWORK',
      'PolicyEngine',
      'Reset network pacer on route/network change (epoch=' + epochLog.toString() + ')'
    );
    NetworkPolicyEngine.notifyReadRecoveryListeners();
  }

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

  static parseRetryAfterMs(
    retryAfterHeader: string,
    rateLimitResetHeader: string = '',
    body: string = '',
    nowMs: number = Date.now()
  ): number {
    return Math.max(1000, Math.floor(HarmonyRustSync.callNum(
      'ug_parse_retry_after_ms',
      '{"retryAfterHeader":' + HarmonyRustSync.encodeStr(retryAfterHeader) +
        ',"rateLimitResetHeader":' + HarmonyRustSync.encodeStr(rateLimitResetHeader) +
        ',"bodyText":' + HarmonyRustSync.encodeStr(body) +
        ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}',
      2000
    )));
  }

  static effectiveRetryAfter(
    status: number,
    retryAfterHeader: string,
    rateLimitResetHeader: string = '',
    nowMs: number = Date.now()
  ): string {
    return HarmonyRustSync.callStr(
      'ug_effective_retry_after',
      '{"status":' + HarmonyRustSync.encodeInt(status) +
        ',"retryAfter":' + HarmonyRustSync.encodeStr(retryAfterHeader) +
        ',"rateLimitReset":' + HarmonyRustSync.encodeStr(rateLimitResetHeader) +
        ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}'
    );
  }

  static serverRetryAfterMs(
    retryAfterHeader: string,
    rateLimitResetHeader: string = '',
    body: string = '',
    nowMs: number = Date.now()
  ): number {
    const parsed: number | null = HarmonyRustSync.callNullableNum(
      'ug_server_retry_after_ms',
      '{"retryAfterHeader":' + HarmonyRustSync.encodeStr(retryAfterHeader) +
        ',"rateLimitResetHeader":' + HarmonyRustSync.encodeStr(rateLimitResetHeader) +
        ',"bodyText":' + HarmonyRustSync.encodeStr(body) +
        ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}'
    );
    return parsed !== null && parsed > 0 ? Math.floor(parsed) : 0;
  }

  static isTransientTransportFailure(status: number, body: string): boolean {
    return HarmonyRustSync.callBool(
      'ug_is_transient_transport_failure',
      '{"status":' + HarmonyRustSync.encodeInt(status) +
        ',"body":' + HarmonyRustSync.encodeStr(body) + '}'
    );
  }
}
