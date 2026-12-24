// @contract
// Owned state:    TopicTimingsQueue (account-isolated reading timing batch queue; backoff/challenge policy delegated to Rust lindo-core)
// Inputs/Events:  syncOwner, consolidateBatch, drain, clearPendingTopicTimings, pauseAndDropPendingTopicTimingsForColdVerify
// Forbidden:      UI components, poisoning clearance tickets on timings challenges, duplicating Rust screentrack backoff rules
// Log tag:        [harmony.topic.timings]
// Targeted test:  node scripts/test-harmony-regressions.cjs

import { DiagnosticLogger } from '../../core/diagnostics/DiagnosticLogger';
import { ArkWebApiBridge } from '../../core/network/ArkWebApiBridge';
import { DiscourseClient, TimingsSendResult } from '../../core/network/DiscourseClient';
import { NetworkPolicyEngine } from '../../core/network/NetworkPolicyEngine';

class ConsolidatedTimingBatch {
  owner: string = '';
  generation: number = ArkWebApiBridge.shared().getSessionGen();
  topicId: number;
  topicTimeMs: number;
  timings: Map<number, number>;
  attempts: number = 0;
  nextRetryAtMs: number = 0;

  constructor(topicId: number, topicTimeMs: number, timings: Map<number, number>) {
    this.topicId = topicId;
    this.topicTimeMs = topicTimeMs;
    this.timings = timings;
  }
}

/**
 * 账号隔离的阅读时长重试队列（对齐 Android `ScreenTrackEngine`，退避/3-hit 挑战隔离/静默期完全委托 Rust `lindo-core`）：
 * - 切号 / 退出登录时调用 `clearPendingTopicTimings()`（或 `TopicTimingsQueue.clearPendingTimings()`）清空旧账号待发批次，
 *   并通过 `sessionGen` 守卫禁止在途失败请求在切号后回灌到新账号队列。
 */
export class TopicTimingsQueue {
  private static queue: Map<number, ConsolidatedTimingBatch> = new Map<number, ConsolidatedTimingBatch>();
  private static blockUntilMs: number = 0;
  private static consecutiveVerificationBlocks: number = 0;
  private static drainInFlight: boolean = false;
  private static sessionGen: number = 0;
  private static ownerKey: string = '';
  private static ownerGeneration: number = -1;

  private static readonly MAX_PER_POST_MS: number = 360000;
  private static readonly RATE_LIMIT_MIN_BLOCK_MS: number = 30000;
  private static readonly MAX_RETRIES: number = 4;
  private static readonly RETRY_BACKOFFS_MS: number[] = [5000, 10000, 20000, 40000];
  private static readonly MAX_QUEUED_TOPICS: number = 24;
  private static readonly MIN_DISPATCH_SPACING_MS: number = 15000;
  private static lastPacedDispatchAtMs: number = 0;
  private static deferredDrainTimerId: number = -1;

  static verificationBlockDelayMsForStreak(streak: number): number {
    return NetworkPolicyEngine.verificationBlockDelayMsForStreak(streak);
  }

  static getTimingBackoffRemainingMs(nowMs: number = Date.now()): number {
    if (TopicTimingsQueue.ownerGeneration < 0) {
      return 0;
    }
    return NetworkPolicyEngine.getReadingTimingBackoffRemainingMs(TopicTimingsQueue.ownerGeneration, nowMs);
  }

  static deferTimings(nowMs: number = Date.now()): number {
    const gen: number = TopicTimingsQueue.ownerGeneration >= 0
      ? TopicTimingsQueue.ownerGeneration
      : ArkWebApiBridge.shared().getSessionGen();
    return NetworkPolicyEngine.deferReadingTimings(gen, nowMs);
  }

  static isReadingSyncVerifyNeeded(): boolean {
    return NetworkPolicyEngine.isReadingSyncVerifyNeeded();
  }

  static getReadingSyncStatus(): Record<string, Object> | null {
    return NetworkPolicyEngine.getReadingSyncStatus();
  }

  static noteHardChallenge(cfKey: string = '', nowMs: number = Date.now(), netSig: string = ''): boolean {
    return NetworkPolicyEngine.noteTimingsHardChallenge(cfKey, nowMs, netSig);
  }

  static dismissReadingSyncVerifyHint(cfKey: string = '', nowMs: number = Date.now(), netSig: string = ''): void {
    NetworkPolicyEngine.dismissReadingSyncVerifyNotice(cfKey, nowMs, netSig);
  }

  static armReadingSyncForceVerify(): void {
    NetworkPolicyEngine.armReadingSyncForceVerify();
  }

  static consumeReadingSyncForceVerify(): boolean {
    return NetworkPolicyEngine.consumeReadingSyncForceVerify();
  }

  static onVerificationFinishedWithoutPass(nowMs: number = Date.now(), netSig: string = ''): void {
    NetworkPolicyEngine.onReadingSyncVerifyFinishedWithoutPass(nowMs, netSig);
  }

  private static clearDeferredTimer(): void {
    if (TopicTimingsQueue.deferredDrainTimerId >= 0) {
      clearTimeout(TopicTimingsQueue.deferredDrainTimerId);
      TopicTimingsQueue.deferredDrainTimerId = -1;
    }
  }

  private static scheduleDeferredDrain(delayMs: number): void {
    if (TopicTimingsQueue.deferredDrainTimerId >= 0 || TopicTimingsQueue.queue.size === 0) {
      return;
    }
    const clampedMs: number = Math.max(350, Math.min(35000, delayMs));
    TopicTimingsQueue.deferredDrainTimerId = setTimeout(() => {
      TopicTimingsQueue.deferredDrainTimerId = -1;
      TopicTimingsQueue.drain();
    }, clampedMs);
  }

  static clearPendingTimings(): void {
    TopicTimingsQueue.sessionGen += 1;
    TopicTimingsQueue.clearDeferredTimer();
    TopicTimingsQueue.queue.clear();
    TopicTimingsQueue.blockUntilMs = 0;
    TopicTimingsQueue.consecutiveVerificationBlocks = 0;
    TopicTimingsQueue.lastPacedDispatchAtMs = 0;
    TopicTimingsQueue.ownerKey = '';
    TopicTimingsQueue.ownerGeneration = -1;
    NetworkPolicyEngine.resetReadingSyncChallengeState();
  }

  static pauseAndDropQueuedBatchesForColdVerify(): void {
    TopicTimingsQueue.clearDeferredTimer();
    TopicTimingsQueue.queue.clear();
    TopicTimingsQueue.consecutiveVerificationBlocks = 0;
    if (TopicTimingsQueue.ownerGeneration >= 0) {
      NetworkPolicyEngine.deferReadingTimings(TopicTimingsQueue.ownerGeneration, Date.now());
    }
  }

  static syncOwner(isLoggedIn: boolean, username: string): boolean {
    const nextOwner: string = isLoggedIn ? username.trim().toLowerCase() : '';
    if (!isLoggedIn || nextOwner.length === 0) {
      const hadOwnerOrWork: boolean = TopicTimingsQueue.ownerKey.length > 0 || TopicTimingsQueue.queue.size > 0;
      TopicTimingsQueue.clearPendingTimings();
      return hadOwnerOrWork;
    }
    const bridge = ArkWebApiBridge.shared();
    const generation = bridge.getSessionGen();
    if (!bridge.matchesAccount(nextOwner, generation)) {
      return true;
    }
    const changed = TopicTimingsQueue.ownerKey.length > 0 &&
      (TopicTimingsQueue.ownerKey !== nextOwner || TopicTimingsQueue.ownerGeneration !== generation);
    if (changed) {
      TopicTimingsQueue.clearPendingTimings();
    }
    TopicTimingsQueue.ownerKey = nextOwner;
    TopicTimingsQueue.ownerGeneration = generation;
    return changed;
  }

  private static currentOwner(): boolean {
    return ArkWebApiBridge.shared().matchesAccount(TopicTimingsQueue.ownerKey, TopicTimingsQueue.ownerGeneration);
  }

  static hasPending(): boolean {
    return TopicTimingsQueue.queue.size > 0;
  }

  static consolidateBatch(
    topicId: number,
    topicTimeMs: number,
    timings: Map<number, number>,
    attempts: number = 0,
    nextRetryAtMs: number = 0
  ): void {
    if (topicId <= 0 || timings.size === 0 || !TopicTimingsQueue.currentOwner()) {
      return;
    }
    const existing: ConsolidatedTimingBatch | undefined = TopicTimingsQueue.queue.get(topicId);
    if (existing !== undefined) {
      existing.topicTimeMs += Math.max(0, topicTimeMs);
      timings.forEach((ms: number, floor: number) => {
        const prev: number = existing.timings.get(floor) ?? 0;
        const sum: number = Math.min(TopicTimingsQueue.MAX_PER_POST_MS, prev + Math.max(0, ms));
        existing.timings.set(floor, sum);
      });
      existing.attempts = Math.max(existing.attempts, attempts);
      existing.nextRetryAtMs = Math.max(existing.nextRetryAtMs, nextRetryAtMs);
      return;
    }
    if (TopicTimingsQueue.queue.size >= TopicTimingsQueue.MAX_QUEUED_TOPICS) {
      const queuedKeys: number[] = [];
      TopicTimingsQueue.queue.forEach((_val: ConsolidatedTimingBatch, key: number) => {
        queuedKeys.push(key);
      });
      if (queuedKeys.length > 0) {
        TopicTimingsQueue.queue.delete(queuedKeys[0]);
      }
    }
    const copied: Map<number, number> = new Map<number, number>();
    timings.forEach((ms: number, floor: number) => {
      copied.set(floor, Math.min(TopicTimingsQueue.MAX_PER_POST_MS, Math.max(0, ms)));
    });
    const batch: ConsolidatedTimingBatch = new ConsolidatedTimingBatch(topicId, Math.max(0, topicTimeMs), copied);
    batch.owner = TopicTimingsQueue.ownerKey;
    batch.attempts = attempts;
    batch.nextRetryAtMs = nextRetryAtMs;
    TopicTimingsQueue.queue.set(topicId, batch);
  }

  static async drain(): Promise<void> {
    if (
      TopicTimingsQueue.drainInFlight ||
      TopicTimingsQueue.queue.size === 0 ||
      TopicTimingsQueue.ownerKey.length === 0
    ) {
      return;
    }
    if (!TopicTimingsQueue.currentOwner()) {
      TopicTimingsQueue.clearPendingTimings();
      return;
    }
    const nowMs: number = Date.now();
    const timingBackoffRemainMs: number = TopicTimingsQueue.getTimingBackoffRemainingMs(nowMs);
    const timingBackoffUntilMs: number = timingBackoffRemainMs > 0 ? (nowMs + timingBackoffRemainMs) : 0;
    const globalBlockUntil: number = Math.max(
      TopicTimingsQueue.blockUntilMs,
      timingBackoffUntilMs,
      DiscourseClient.getCfBlockUntilMs(),
      DiscourseClient.getServerRateLimitUntilMs(),
      ArkWebApiBridge.shared().getBackgroundChallengeCooldownUntilMs(),
      NetworkPolicyEngine.getBackgroundReadWaitUntilMs(nowMs)
    );
    if (nowMs < globalBlockUntil) {
      TopicTimingsQueue.scheduleDeferredDrain(globalBlockUntil - nowMs + 120);
      return;
    }
    const bridge: ArkWebApiBridge = ArkWebApiBridge.shared();
    if (bridge.isPostVerifyBackgroundQuietActive(nowMs)) {
      TopicTimingsQueue.scheduleDeferredDrain(bridge.getPostVerifyBackgroundQuietRemainingMs(nowMs) + 120);
      return;
    }
    if (
      bridge.isVerifyingOrHasInFlightForeground() ||
      bridge.isWithinPostForegroundQuietWindow(nowMs) ||
      NetworkPolicyEngine.shouldBlockBackgroundForRateLimit(nowMs)
    ) {
      TopicTimingsQueue.scheduleDeferredDrain(TopicTimingsQueue.MIN_DISPATCH_SPACING_MS);
      return;
    }
    if (
      TopicTimingsQueue.lastPacedDispatchAtMs > 0 &&
      (nowMs - TopicTimingsQueue.lastPacedDispatchAtMs) >= 0 &&
      (nowMs - TopicTimingsQueue.lastPacedDispatchAtMs) < TopicTimingsQueue.MIN_DISPATCH_SPACING_MS
    ) {
      TopicTimingsQueue.scheduleDeferredDrain(
        TopicTimingsQueue.MIN_DISPATCH_SPACING_MS - (nowMs - TopicTimingsQueue.lastPacedDispatchAtMs) + 50
      );
      return;
    }
    const dueBatches: ConsolidatedTimingBatch[] = [];
    let earliestFutureMs: number = 0;
    TopicTimingsQueue.queue.forEach((batch: ConsolidatedTimingBatch) => {
      if (batch.nextRetryAtMs <= nowMs) {
        dueBatches.push(batch);
      } else if (earliestFutureMs === 0 || batch.nextRetryAtMs < earliestFutureMs) {
        earliestFutureMs = batch.nextRetryAtMs;
      }
    });
    if (dueBatches.length === 0) {
      if (earliestFutureMs > nowMs) {
        TopicTimingsQueue.scheduleDeferredDrain(earliestFutureMs - nowMs + 80);
      }
      return;
    }
    TopicTimingsQueue.clearDeferredTimer();
    TopicTimingsQueue.lastPacedDispatchAtMs = nowMs;
    const activeBatch: ConsolidatedTimingBatch = dueBatches[0];
    const sessionGenAtStart: number = TopicTimingsQueue.sessionGen;
    const ownerAtStart: string = TopicTimingsQueue.ownerKey;
    TopicTimingsQueue.queue.delete(activeBatch.topicId);
    TopicTimingsQueue.drainInFlight = true;
    try {
      const res: TimingsSendResult = await DiscourseClient.sendTopicTimingsWithResult(
        activeBatch.topicId,
        activeBatch.topicTimeMs,
        activeBatch.timings,
        activeBatch.owner,
        activeBatch.generation
      );
      if (TopicTimingsQueue.sessionGen !== sessionGenAtStart || TopicTimingsQueue.ownerKey !== ownerAtStart ||
        !TopicTimingsQueue.currentOwner()) {
        return;
      }
      if (res.ok) {
        TopicTimingsQueue.blockUntilMs = 0;
        TopicTimingsQueue.consecutiveVerificationBlocks = 0;
        NetworkPolicyEngine.noteTimingsHealthy();
      } else if (res.challengeRequired) {
        const nowAfter: number = Date.now();
        TopicTimingsQueue.consecutiveVerificationBlocks += 1;
        const streakDelayMs: number = TopicTimingsQueue.verificationBlockDelayMsForStreak(
          TopicTimingsQueue.consecutiveVerificationBlocks
        );
        const existingBackoffMs: number = NetworkPolicyEngine.getReadingTimingBackoffRemainingMs(
          TopicTimingsQueue.ownerGeneration,
          nowAfter
        );
        const backoffMs: number = existingBackoffMs > 0
          ? existingBackoffMs
          : NetworkPolicyEngine.deferReadingTimings(TopicTimingsQueue.ownerGeneration, nowAfter);
        const blockUntil: number = nowAfter + Math.max(streakDelayMs, backoffMs);
        TopicTimingsQueue.blockUntilMs = Math.max(TopicTimingsQueue.blockUntilMs, blockUntil);
        if (activeBatch.attempts < TopicTimingsQueue.MAX_RETRIES) {
          TopicTimingsQueue.consolidateBatch(
            activeBatch.topicId,
            activeBatch.topicTimeMs,
            activeBatch.timings,
            activeBatch.attempts + 1,
            blockUntil
          );
        }
      } else if (res.rateLimited) {
        const nowAfter: number = Date.now();
        let backoffMs: number = res.retryAfterMs;
        if (backoffMs <= 0) {
          const existingBackoffMs: number = NetworkPolicyEngine.getReadingTimingBackoffRemainingMs(
            TopicTimingsQueue.ownerGeneration,
            nowAfter
          );
          backoffMs = existingBackoffMs > 0
            ? existingBackoffMs
            : NetworkPolicyEngine.deferReadingTimings(TopicTimingsQueue.ownerGeneration, nowAfter);
        }
        const blockMs: number = Math.max(TopicTimingsQueue.RATE_LIMIT_MIN_BLOCK_MS, backoffMs);
        const blockUntil: number = nowAfter + blockMs;
        TopicTimingsQueue.blockUntilMs = Math.max(TopicTimingsQueue.blockUntilMs, blockUntil);
        if (activeBatch.attempts < TopicTimingsQueue.MAX_RETRIES) {
          TopicTimingsQueue.consolidateBatch(
            activeBatch.topicId,
            activeBatch.topicTimeMs,
            activeBatch.timings,
            activeBatch.attempts + 1,
            blockUntil
          );
        }
      } else if (res.transientError) {
        if (activeBatch.attempts < TopicTimingsQueue.MAX_RETRIES) {
          const idx: number = Math.min(
            TopicTimingsQueue.RETRY_BACKOFFS_MS.length - 1,
            activeBatch.attempts
          );
          const backoffMs: number = TopicTimingsQueue.RETRY_BACKOFFS_MS[idx];
          TopicTimingsQueue.consolidateBatch(
            activeBatch.topicId,
            activeBatch.topicTimeMs,
            activeBatch.timings,
            activeBatch.attempts + 1,
            Date.now() + backoffMs
          );
        } else {
          DiagnosticLogger.warn(
            'NETWORK',
            'Timings',
            'Dropped timing batch after max retries topicId=' + activeBatch.topicId.toString()
          );
        }
      }
    } catch (_err) {
      if (TopicTimingsQueue.sessionGen !== sessionGenAtStart || TopicTimingsQueue.ownerKey !== ownerAtStart ||
        !TopicTimingsQueue.currentOwner()) {
        return;
      }
      if (activeBatch.attempts < TopicTimingsQueue.MAX_RETRIES) {
        const idx: number = Math.min(
          TopicTimingsQueue.RETRY_BACKOFFS_MS.length - 1,
          activeBatch.attempts
        );
        const backoffMs: number = TopicTimingsQueue.RETRY_BACKOFFS_MS[idx];
        TopicTimingsQueue.consolidateBatch(
          activeBatch.topicId,
          activeBatch.topicTimeMs,
          activeBatch.timings,
          activeBatch.attempts + 1,
          Date.now() + backoffMs
        );
      }
    } finally {
      TopicTimingsQueue.drainInFlight = false;
    }

    if (
      TopicTimingsQueue.sessionGen === sessionGenAtStart &&
      TopicTimingsQueue.ownerKey === ownerAtStart &&
      TopicTimingsQueue.queue.size > 0
    ) {
      TopicTimingsQueue.scheduleDeferredDrain(TopicTimingsQueue.MIN_DISPATCH_SPACING_MS);
    }
  }
}

export function clearPendingTopicTimings(): void {
  TopicTimingsQueue.clearPendingTimings();
}

export function pauseAndDropPendingTopicTimingsForColdVerify(): void {
  TopicTimingsQueue.pauseAndDropQueuedBatchesForColdVerify();
}
