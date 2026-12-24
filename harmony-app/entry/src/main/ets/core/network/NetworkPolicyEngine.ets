// @contract
// Owned state:    none (thin ArkTS adapter delegating policy decisions to Rust core)
// Inputs/Events:  NetworkPolicyEngine, BackgroundChallengeTracker, challengeReadKey
// Forbidden:      re-implementing Rust policy engines in ArkTS
// Log tag:        [harmony.net_policy]
// Targeted test:  node scripts/test-harmony-static-gates.mjs

import { DiagnosticLogger } from '../diagnostics/DiagnosticLogger';
import { asRecord, readBool, readNum, readStr } from '../model/LinuxDoModels';
import { HarmonyRustSync, LindoCoreSyncDispatcher } from './LindoCoreSyncDispatcher';
import { sha256Hex } from './NetworkHistory';
import { BridgeHttpResponse } from './WebBridgeContract';

import {
  AdaptiveTokenBucket,
  BackgroundChallengeDecision,
  BackgroundChallengeTracker,
  Cf429AdaptiveClassifier,
  Cf429Classification,
  Cf429DecisionKind,
  ChallengeLoopDetector,
  ForegroundChallenge429Kind,
  ForegroundChallenge429Result,
  ReadCoalescer,
  ReadingTimingBackoff,
  challengeReadKey,
  isPassiveBackgroundPollUrl
} from './policy/PolicyFallbackAdapters';
export {
  AdaptiveTokenBucket,
  BackgroundChallengeDecision,
  BackgroundChallengeTracker,
  Cf429AdaptiveClassifier,
  Cf429Classification,
  Cf429DecisionKind,
  ChallengeLoopDetector,
  ForegroundChallenge429Kind,
  ForegroundChallenge429Result,
  ReadCoalescer,
  ReadingTimingBackoff,
  challengeReadKey,
  isPassiveBackgroundPollUrl
} from './policy/PolicyFallbackAdapters';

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

  private static readonly tokenBucket: AdaptiveTokenBucket = new AdaptiveTokenBucket(2.0, 0.5, 2.0, 6.0, true, 'api');
  private static readonly mediaTokenBucket: AdaptiveTokenBucket = new AdaptiveTokenBucket(2.0, 0.8, 2.5, 3.0, true, 'media');
  private static readonly cf429Classifier: Cf429AdaptiveClassifier = new Cf429AdaptiveClassifier(true);
  static readonly challengeLoopDetector: ChallengeLoopDetector = new ChallengeLoopDetector(true);
  private static readonly readingTimingBackoff: ReadingTimingBackoff = new ReadingTimingBackoff();
  private static readonly readCoalescer: ReadCoalescer<BridgeHttpResponse> = new ReadCoalescer<BridgeHttpResponse>();
  private static timingsHardChallengeStreak: number = 0;
  private static readingSyncVerifyNeeded: boolean = false;
  private static dismissedReadingSyncCfKey: string = '';
  private static lastNonEmptyTimingsCfKey: string = '';
  private static hasUnresolvedTimingsChallengeFlag: boolean = false;
  private static readingSyncVerifyArmedInFlight: boolean = false;
  private static readingSyncSnoozedUntilMs: number = 0;
  private static readingSyncSnoozedNetSig: string = '';

  private static serverRateLimitUntilMs: number = 0;
  private static backgroundReadWaitUntilMs: number = 0;
  private static mediaCooldownUntilMs: number = 0;
  private static rateLimitEpoch: number = 0;
  private static fgChallenge429CooldownUntilMs: number = 0;
  private static cfBlockUntilMs: number = 0;
  private static verifyAttentionNeeded: boolean = false;

  private static readRecoveryListeners: Array<() => void> = [];
  private static canaryAttempt: number = 0;
  private static canaryTimerId: number = -1;
  private static networkChangeEpoch: number = 0;

  private static queryStatus(
    nowMs: number = Date.now(),
    isVerifying: boolean = false,
    bgChallengeCooldownUntilMs: number = 0
  ): Record<string, Object> | null {
    if (!LindoCoreSyncDispatcher.hasInvoker()) {
      return null;
    }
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
    if (st !== null) {
      return Math.floor(readNum(st, 'networkChangeEpoch', 0));
    }
    return NetworkPolicyEngine.networkChangeEpoch;
  }

  static getRateLimitEpoch(): number {
    const st: Record<string, Object> | null = NetworkPolicyEngine.queryStatus();
    if (st !== null) {
      return Math.floor(readNum(st, 'rateLimitEpoch', 0));
    }
    return NetworkPolicyEngine.rateLimitEpoch;
  }

  static deferReadingTimings(sessionGen: number, nowMs: number = Date.now()): number {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      return Math.max(0, Math.floor(HarmonyRustSync.callNum(
        'ug_net_defer_reading_timings',
        HarmonyRustSync.scopedPrefix() +
          ',"sessionGen":' + HarmonyRustSync.encodeInt(sessionGen) +
          ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}',
        0
      )));
    }
    return NetworkPolicyEngine.readingTimingBackoff.record(sessionGen, nowMs);
  }

  static getReadingTimingBackoffRemainingMs(sessionGen: number, nowMs: number = Date.now()): number {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      return Math.max(0, Math.floor(HarmonyRustSync.callNum(
        'ug_net_reading_timings_remaining_ms',
        HarmonyRustSync.scopedPrefix() +
          ',"sessionGen":' + HarmonyRustSync.encodeInt(sessionGen) +
          ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}',
        0
      )));
    }
    return NetworkPolicyEngine.readingTimingBackoff.remainingMs(sessionGen, nowMs);
  }

  static noteTimingsHardChallenge(cfKey: string = '', nowMs: number = Date.now(), netSig: string = ''): boolean {
    const effectiveSig: string = netSig.length > 0 ? netSig : ('net_' + NetworkPolicyEngine.getNetworkChangeEpoch().toString());
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const res: Record<string, Object> | null = HarmonyRustSync.callObj(
        'ug_net_note_reading_sync_challenge',
        HarmonyRustSync.scopedPrefix() +
          ',"carriedCf":' + HarmonyRustSync.encodeStr(cfKey) +
          ',"netSig":' + HarmonyRustSync.encodeStr(effectiveSig) +
          ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}'
      );
      if (res !== null) {
        NetworkPolicyEngine.readingSyncVerifyNeeded = readBool(res, 'readingSyncVerifyNeeded', false);
        return NetworkPolicyEngine.readingSyncVerifyNeeded;
      }
    }
    NetworkPolicyEngine.hasUnresolvedTimingsChallengeFlag = true;
    const cleanKey: string = cfKey.trim() || '__none__';
    if (
      NetworkPolicyEngine.readingSyncSnoozedUntilMs > 0 &&
      (nowMs >= NetworkPolicyEngine.readingSyncSnoozedUntilMs || NetworkPolicyEngine.readingSyncSnoozedNetSig !== effectiveSig)
    ) {
      NetworkPolicyEngine.readingSyncSnoozedUntilMs = 0;
      NetworkPolicyEngine.readingSyncSnoozedNetSig = '';
      NetworkPolicyEngine.dismissedReadingSyncCfKey = '';
      NetworkPolicyEngine.timingsHardChallengeStreak = 0;
    }
    if (cleanKey !== '__none__' && NetworkPolicyEngine.lastNonEmptyTimingsCfKey !== cleanKey) {
      if (NetworkPolicyEngine.lastNonEmptyTimingsCfKey.length > 0) {
        NetworkPolicyEngine.timingsHardChallengeStreak = 0;
      }
      NetworkPolicyEngine.lastNonEmptyTimingsCfKey = cleanKey;
    }
    NetworkPolicyEngine.timingsHardChallengeStreak += 1;
    if (NetworkPolicyEngine.timingsHardChallengeStreak < 3) {
      return false;
    }
    if (NetworkPolicyEngine.dismissedReadingSyncCfKey === cleanKey) {
      return false;
    }
    const brandNewNonEmptyTicket: boolean =
      cleanKey !== '__none__' &&
      NetworkPolicyEngine.dismissedReadingSyncCfKey.length > 0 &&
      NetworkPolicyEngine.dismissedReadingSyncCfKey !== cleanKey;
    if (
      !brandNewNonEmptyTicket &&
      NetworkPolicyEngine.readingSyncSnoozedUntilMs > nowMs &&
      NetworkPolicyEngine.readingSyncSnoozedNetSig === effectiveSig
    ) {
      return false;
    }
    NetworkPolicyEngine.readingSyncVerifyNeeded = true;
    return true;
  }

  static noteTimingsHealthy(): void {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      HarmonyRustSync.callBool(
        'ug_net_note_reading_sync_healthy',
        HarmonyRustSync.scopedPrefix() + '}'
      );
    }
    NetworkPolicyEngine.timingsHardChallengeStreak = 0;
    NetworkPolicyEngine.readingSyncVerifyNeeded = false;
    NetworkPolicyEngine.dismissedReadingSyncCfKey = '';
    NetworkPolicyEngine.lastNonEmptyTimingsCfKey = '';
    NetworkPolicyEngine.hasUnresolvedTimingsChallengeFlag = false;
    NetworkPolicyEngine.readingSyncVerifyArmedInFlight = false;
    NetworkPolicyEngine.readingSyncSnoozedUntilMs = 0;
    NetworkPolicyEngine.readingSyncSnoozedNetSig = '';
  }

  static isReadingSyncVerifyNeeded(): boolean {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const res: Record<string, Object> | null = HarmonyRustSync.callObj(
        'ug_net_reading_sync_status',
        HarmonyRustSync.scopedPrefix() + '}'
      );
      if (res !== null) {
        NetworkPolicyEngine.readingSyncVerifyNeeded = readBool(res, 'readingSyncVerifyNeeded', false);
        return NetworkPolicyEngine.readingSyncVerifyNeeded;
      }
    }
    return NetworkPolicyEngine.readingSyncVerifyNeeded;
  }

  static dismissReadingSyncVerifyNotice(cfKey: string = '', nowMs: number = Date.now(), netSig: string = ''): void {
    const effectiveSig: string = netSig.length > 0 ? netSig : ('net_' + NetworkPolicyEngine.getNetworkChangeEpoch().toString());
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      HarmonyRustSync.callObj(
        'ug_net_dismiss_reading_sync_hint',
        HarmonyRustSync.scopedPrefix() +
          ',"carriedCf":' + HarmonyRustSync.encodeStr(cfKey) +
          ',"netSig":' + HarmonyRustSync.encodeStr(effectiveSig) +
          ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}'
      );
    }
    NetworkPolicyEngine.readingSyncVerifyNeeded = false;
    NetworkPolicyEngine.dismissedReadingSyncCfKey = cfKey.trim() || '__none__';
    NetworkPolicyEngine.readingSyncSnoozedUntilMs = nowMs + 30 * 60 * 1000;
    NetworkPolicyEngine.readingSyncSnoozedNetSig = effectiveSig;
  }

  static resetReadingSyncChallengeState(): void {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      HarmonyRustSync.callBool(
        'ug_net_reset_reading_sync_challenge',
        HarmonyRustSync.scopedPrefix() + ',"clearDismiss":true}'
      );
      HarmonyRustSync.callBool(
        'ug_net_reset_reading_timings',
        HarmonyRustSync.scopedPrefix() + '}'
      );
    }
    NetworkPolicyEngine.timingsHardChallengeStreak = 0;
    NetworkPolicyEngine.readingSyncVerifyNeeded = false;
    NetworkPolicyEngine.dismissedReadingSyncCfKey = '';
    NetworkPolicyEngine.lastNonEmptyTimingsCfKey = '';
    NetworkPolicyEngine.hasUnresolvedTimingsChallengeFlag = false;
    NetworkPolicyEngine.readingSyncVerifyArmedInFlight = false;
    NetworkPolicyEngine.readingSyncSnoozedUntilMs = 0;
    NetworkPolicyEngine.readingSyncSnoozedNetSig = '';
    NetworkPolicyEngine.readingTimingBackoff.reset();
  }

  static reserveMediaPaceDelayMs(nowMs: number = Date.now()): number {
    return NetworkPolicyEngine.mediaTokenBucket.reserveDelayMs(nowMs, 1.0);
  }

  static onMediaSuccess2xx(): void {
    NetworkPolicyEngine.mediaTokenBucket.onSuccess2xx();
  }

  static mediaRecoveryDelayMs(nowMs: number = Date.now()): number {
    const st: Record<string, Object> | null = NetworkPolicyEngine.queryStatus(nowMs);
    if (st !== null) {
      return Math.max(0, Math.floor(readNum(st, 'mediaRecoveryDelayMs', 0)));
    }
    return Math.max(0, NetworkPolicyEngine.mediaCooldownUntilMs - nowMs,
      NetworkPolicyEngine.getServerRateLimitRemainingMs(nowMs), NetworkPolicyEngine.getBackgroundReadWaitRemainingMs(nowMs),
      NetworkPolicyEngine.getCfBlockUntilMs(nowMs) - nowMs, NetworkPolicyEngine.getCf429BackoffRemainingMs(nowMs));
  }

  static isMediaInCooldown(nowMs: number = Date.now()): boolean {
    const st: Record<string, Object> | null = NetworkPolicyEngine.queryStatus(nowMs);
    if (st !== null) {
      return readBool(st, 'mediaInCooldown', false);
    }
    return nowMs < NetworkPolicyEngine.mediaCooldownUntilMs;
  }

  static noteMediaRateLimit(
    isChallenge: boolean,
    retryAfterHeader: string = '',
    nowMs: number = Date.now()
  ): number {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      return Math.max(0, Math.floor(HarmonyRustSync.callNum(
        'ug_net_note_media_rate_limit',
        HarmonyRustSync.scopedPrefix() +
          ',"isChallenge":' + (isChallenge ? 'true' : 'false') +
          ',"retryAfterHeader":' + HarmonyRustSync.encodeStr(retryAfterHeader) +
          ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}',
        isChallenge ? 8000 : 4000
      )));
    }
    NetworkPolicyEngine.mediaTokenBucket.onTrue429(nowMs);
    const defaultMs: number = isChallenge ? 8000 : 4000;
    const rawHintMs: number = NetworkPolicyEngine.serverRetryAfterMs(retryAfterHeader, '', '', nowMs);
    const clampedHintMs: number = rawHintMs > 0 ? Math.max(4000, Math.min(60_000, rawHintMs)) : defaultMs;
    const waitMs: number = Math.max(defaultMs, clampedHintMs);
    NetworkPolicyEngine.mediaCooldownUntilMs = Math.max(NetworkPolicyEngine.mediaCooldownUntilMs, nowMs + waitMs);
    return waitMs;
  }

  static clearMediaCooldown(): void {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      HarmonyRustSync.callBool('ug_net_clear_media_cooldown', HarmonyRustSync.scopedPrefix() + '}');
    }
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
    NetworkPolicyEngine.resetReadRecoveryCanary();
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const res: Record<string, Object> | null = HarmonyRustSync.callObj(
        'ug_net_on_healthy_2xx',
        HarmonyRustSync.scopedPrefix() +
          ',"confirmedReadKey":' + HarmonyRustSync.encodeNullableStr(confirmedReadKey) +
          ',"wasManualRetry":' + (wasManualRetry ? 'true' : 'false') +
          ',"dispatchedRateLimitEpoch":' + HarmonyRustSync.encodeInt(dispatchedRateLimitEpoch) +
          ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}'
      );
      return readBool(res, 'confirmedChallenge', false);
    }
    NetworkPolicyEngine.tokenBucket.onSuccess2xx();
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
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const safeArg: string = Number.isFinite(waitMs) ? HarmonyRustSync.encodeInt(waitMs) : 'null';
      HarmonyRustSync.callBool(
        'ug_net_record_server_rate_limit',
        HarmonyRustSync.scopedPrefix() + ',"waitMs":' + safeArg + ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}'
      );
      return;
    }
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
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const safeArg: string = Number.isFinite(waitMs) ? HarmonyRustSync.encodeInt(waitMs) : 'null';
      HarmonyRustSync.callBool(
        'ug_net_record_bg_rate_limit',
        HarmonyRustSync.scopedPrefix() + ',"waitMs":' + safeArg + ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}'
      );
      return;
    }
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
    const st: Record<string, Object> | null = NetworkPolicyEngine.queryStatus(nowMs);
    if (st !== null) {
      return Math.max(0, Math.floor(readNum(st, 'backgroundReadWaitUntilMs', 0)));
    }
    if (NetworkPolicyEngine.backgroundReadWaitUntilMs > 0 && nowMs >= NetworkPolicyEngine.backgroundReadWaitUntilMs) {
      NetworkPolicyEngine.backgroundReadWaitUntilMs = 0;
    }
    return NetworkPolicyEngine.backgroundReadWaitUntilMs;
  }

  static getBackgroundReadWaitRemainingMs(nowMs: number = Date.now()): number {
    const st: Record<string, Object> | null = NetworkPolicyEngine.queryStatus(nowMs);
    if (st !== null) {
      return Math.max(0, Math.floor(readNum(st, 'backgroundReadWaitRemainingMs', 0)));
    }
    const until: number = NetworkPolicyEngine.getBackgroundReadWaitUntilMs(nowMs);
    return until > nowMs ? (until - nowMs) : 0;
  }

  static getServerRateLimitUntilMs(nowMs: number = Date.now()): number {
    const st: Record<string, Object> | null = NetworkPolicyEngine.queryStatus(nowMs);
    if (st !== null) {
      return Math.max(0, Math.floor(readNum(st, 'serverRateLimitUntilMs', 0)));
    }
    if (NetworkPolicyEngine.serverRateLimitUntilMs > 0 && nowMs >= NetworkPolicyEngine.serverRateLimitUntilMs) {
      NetworkPolicyEngine.serverRateLimitUntilMs = 0;
    }
    return NetworkPolicyEngine.serverRateLimitUntilMs;
  }

  static getServerRateLimitRemainingMs(nowMs: number = Date.now()): number {
    const st: Record<string, Object> | null = NetworkPolicyEngine.queryStatus(nowMs);
    if (st !== null) {
      return Math.max(0, Math.floor(readNum(st, 'serverRateLimitRemainingMs', 0)));
    }
    const until: number = NetworkPolicyEngine.getServerRateLimitUntilMs(nowMs);
    return until > nowMs ? (until - nowMs) : 0;
  }

  static shouldBlockBackgroundForRateLimit(nowMs: number = Date.now()): boolean {
    const st: Record<string, Object> | null = NetworkPolicyEngine.queryStatus(nowMs);
    if (st !== null) {
      return readBool(st, 'shouldBlockBackgroundForRateLimit', false);
    }
    return NetworkPolicyEngine.getServerRateLimitRemainingMs(nowMs) > 0 ||
      NetworkPolicyEngine.getBackgroundReadWaitRemainingMs(nowMs) > 0 ||
      NetworkPolicyEngine.cf429Classifier.isBackingOff(nowMs) ||
      NetworkPolicyEngine.verifyAttentionNeeded;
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
    if (st !== null) {
      return readBool(st, 'verifyAttentionNeeded', false);
    }
    return NetworkPolicyEngine.verifyAttentionNeeded;
  }

  static setVerifyAttentionNeeded(needed: boolean): void {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      HarmonyRustSync.callBool(
        'ug_net_set_verify_attention',
        HarmonyRustSync.scopedPrefix() + ',"needed":' + (needed ? 'true' : 'false') + '}'
      );
    }
    NetworkPolicyEngine.verifyAttentionNeeded = needed;
  }

  static isPausedChallengeRead(readKey: string, nowMs: number = Date.now()): boolean {
    return readKey.length > 0 && NetworkPolicyEngine.cf429Classifier.isPausedRead(readKey, nowMs);
  }

  static clearChallenge429BackoffOnVerifyPass(): void {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      HarmonyRustSync.callBool('ug_net_clear_429_on_verify_pass', HarmonyRustSync.scopedPrefix() + '}');
    }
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
    const st: Record<string, Object> | null = NetworkPolicyEngine.queryStatus(nowMs, isVerifying, bgChallengeCooldownUntilMs);
    if (st !== null) {
      return readBool(st, 'canResumePostImage', false);
    }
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
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      return Math.max(0, Math.floor(HarmonyRustSync.callNum(
        'ug_effective_global_challenge_429_cooldown_ms',
        '{"classifierRemainingMs":' + HarmonyRustSync.encodeInt(classifierRemainingMs) +
          ',"sessionHits":' + HarmonyRustSync.encodeInt(sessionHits) +
          ',"missingClearanceColdChallenge":' + (missingClearanceColdChallenge ? 'true' : 'false') + '}',
        0
      )));
    }
    const safeRemain: number = Math.max(0, classifierRemainingMs);
    if (sessionHits <= 1 && !missingClearanceColdChallenge) {
      return Math.min(safeRemain, NetworkPolicyEngine.FIRST_SOFT_CHALLENGE429_CROSS_OP_GUARD_MS);
    }
    return safeRemain;
  }

  static noteForegroundChallenge429CrossOpCooldown(cooldownMs: number, nowMs: number = Date.now()): void {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      HarmonyRustSync.callBool(
        'ug_net_note_fg_429_cross_op',
        HarmonyRustSync.scopedPrefix() +
          ',"cooldownMs":' + HarmonyRustSync.encodeInt(cooldownMs) +
          ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}'
      );
      return;
    }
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

  static handleForegroundChallenge429(
    status: number,
    rawBody: string,
    retryAfterHeader: string,
    hasHealthyIncumbentOrManual: boolean,
    nowMs: number = Date.now(),
    targetKey: string = 'default'
  ): ForegroundChallenge429Result {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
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
      if (res !== null) {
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
    }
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
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      HarmonyRustSync.callBool(
        'ug_net_note_cf_challenge',
        HarmonyRustSync.scopedPrefix() +
          ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) +
          ',"durationMs":' + HarmonyRustSync.encodeInt(durationMs) + '}'
      );
      return;
    }
    const safeDuration: number = Math.max(5000, durationMs);
    const nextUntil: number = nowMs + safeDuration;
    if (nextUntil > NetworkPolicyEngine.cfBlockUntilMs) {
      NetworkPolicyEngine.cfBlockUntilMs = nextUntil;
    }
  }

  static getCfBlockUntilMs(nowMs: number = Date.now()): number {
    const st: Record<string, Object> | null = NetworkPolicyEngine.queryStatus(nowMs);
    if (st !== null) {
      return Math.max(0, Math.floor(readNum(st, 'cfBlockUntilMs', 0)));
    }
    if (NetworkPolicyEngine.cfBlockUntilMs > 0 && nowMs >= NetworkPolicyEngine.cfBlockUntilMs) {
      NetworkPolicyEngine.cfBlockUntilMs = 0;
    }
    return NetworkPolicyEngine.cfBlockUntilMs;
  }

  static clearCfBlock(): void {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      HarmonyRustSync.callBool('ug_net_clear_cf_block', HarmonyRustSync.scopedPrefix() + '}');
    }
    NetworkPolicyEngine.cfBlockUntilMs = 0;
  }

  /**
   * 1:1 对齐 Android `v1.1.66` `prepareForManualRecovery`：
   * - 仅开启 5 秒手动重试窗口（`cf429Classifier.markManualRetry`）并重置自愈探测标志；
   * - 严禁清零滑动窗口 pacer、ECH micro-pacer 或绕过活跃 `serverRateLimitUntilMs` / 跨操作冷却。
   */
  static prepareForManualRecovery(nowMs: number = Date.now(), explicitRetry: boolean = true): void {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      HarmonyRustSync.callBool(
        'ug_net_prepare_manual_recovery',
        HarmonyRustSync.scopedPrefix() +
          ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) +
          ',"explicitRetry":' + (explicitRetry ? 'true' : 'false') + '}'
      );
      NetworkPolicyEngine.resetReadRecoveryCanary();
    } else {
      if (explicitRetry) {
        NetworkPolicyEngine.cf429Classifier.markManualRetry(nowMs);
      }
      NetworkPolicyEngine.clearMediaCooldown();
      NetworkPolicyEngine.resetReadRecoveryCanary();
    }
    DiagnosticLogger.info(
      'NETWORK',
      'PolicyEngine',
      'Armed recovery window (explicitRetry=' + (explicitRetry ? 'true' : 'false') + ', active server Retry-After and pacers preserved)'
    );
  }

  static resetForTest(): void {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      HarmonyRustSync.callBool(
        'ug_net_reset_for_testing',
        HarmonyRustSync.scopedPrefix() + ',"nowMs":' + HarmonyRustSync.encodeInt(Date.now()) + '}'
      );
    }
    NetworkPolicyEngine.serverRateLimitUntilMs = 0;
    NetworkPolicyEngine.backgroundReadWaitUntilMs = 0;
    NetworkPolicyEngine.mediaCooldownUntilMs = 0;
    NetworkPolicyEngine.rateLimitEpoch = 0;
    NetworkPolicyEngine.fgChallenge429CooldownUntilMs = 0;
    NetworkPolicyEngine.cfBlockUntilMs = 0;
    NetworkPolicyEngine.verifyAttentionNeeded = false;
    NetworkPolicyEngine.cf429Classifier.reset();
    NetworkPolicyEngine.challengeLoopDetector.reset();
    NetworkPolicyEngine.tokenBucket.reset();
    NetworkPolicyEngine.mediaTokenBucket.reset();
    NetworkPolicyEngine.resetReadRecoveryCanary();
  }

  static resetOnNetworkChange(): void {
    let epochLog: number = 0;
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const res: Record<string, Object> | null = HarmonyRustSync.callObj(
        'ug_net_reset_on_network_change',
        HarmonyRustSync.scopedPrefix() +
          ',"nowMs":' + HarmonyRustSync.encodeInt(Date.now()) +
          ',"keepRateLimit":false,"resetCfAuth":false,"resetReadingSync":false}'
      );
      epochLog = Math.floor(readNum(res, 'networkChangeEpoch', 1));
    } else {
      NetworkPolicyEngine.networkChangeEpoch += 1;
      NetworkPolicyEngine.tokenBucket.reset();
      NetworkPolicyEngine.clearMediaCooldown();
      NetworkPolicyEngine.challengeLoopDetector.reset();
      epochLog = NetworkPolicyEngine.networkChangeEpoch;
    }
    NetworkPolicyEngine.resetReadRecoveryCanary();
    DiagnosticLogger.info(
      'NETWORK',
      'PolicyEngine',
      'Reset network pacer on route/network change (epoch=' + epochLog.toString() + ')'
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
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      return Math.max(1000, Math.floor(HarmonyRustSync.callNum(
        'ug_parse_retry_after_ms',
        '{"retryAfterHeader":' + HarmonyRustSync.encodeStr(retryAfterHeader) +
          ',"rateLimitResetHeader":' + HarmonyRustSync.encodeStr(rateLimitResetHeader) +
          ',"bodyText":' + HarmonyRustSync.encodeStr(body) +
          ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}',
        2000
      )));
    }
    const parsed: number = NetworkPolicyEngine.serverRetryAfterMs(retryAfterHeader, rateLimitResetHeader, body, nowMs);
    return parsed > 0 ? parsed : 2000;
  }

  static effectiveRetryAfter(
    status: number,
    retryAfterHeader: string,
    rateLimitResetHeader: string = '',
    nowMs: number = Date.now()
  ): string {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      return HarmonyRustSync.callStr(
        'ug_effective_retry_after',
        '{"status":' + HarmonyRustSync.encodeInt(status) +
          ',"retryAfter":' + HarmonyRustSync.encodeStr(retryAfterHeader) +
          ',"rateLimitReset":' + HarmonyRustSync.encodeStr(rateLimitResetHeader) +
          ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}'
      );
    }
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
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const parsed: number | null = HarmonyRustSync.callNullableNum(
        'ug_server_retry_after_ms',
        '{"retryAfterHeader":' + HarmonyRustSync.encodeStr(retryAfterHeader) +
          ',"rateLimitResetHeader":' + HarmonyRustSync.encodeStr(rateLimitResetHeader) +
          ',"bodyText":' + HarmonyRustSync.encodeStr(body) +
          ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}'
      );
      return parsed !== null && parsed > 0 ? Math.floor(parsed) : 0;
    }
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
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      return HarmonyRustSync.callBool(
        'ug_is_transient_transport_failure',
        '{"status":' + HarmonyRustSync.encodeInt(status) +
          ',"body":' + HarmonyRustSync.encodeStr(body) + '}'
      );
    }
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

  private static sleepMs(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(() => resolve(), ms);
    });
  }
}
