// @contract
// Owned state:    desktopScreenTrack (canonical ScreenTrackController instance)
// Inputs/Events:  sendTopicTimingsBatch, pauseAndDropPendingTimings, resumeTimingsAfterVerify, flushTopicTimingsNow
// Forbidden:      bypassing ScreenTrackController challenge isolation
// Log tag:        [desktop.timings]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/cpuOptimization.test.ts

import { LindoDiscourseClient } from "../LindoDiscourseClient";
import { recordConfirmedTopicFloorForNotifications } from "../notifications/api";
import { registerAccountCleanupListener } from "../session/desktopSessionContext";
import {
ScreenTrackController,
type TimingBatchPayload,
type TimingSendOutcome,
} from "../screenTrack";

export async function sendTopicTimingsBatch(
  batch: TimingBatchPayload
): Promise<TimingSendOutcome> {
  const timings: Record<string, number> = {};
  let validCount = 0;
  for (const [k, ms] of Object.entries(batch.timings)) {
    if (Number(k) > 0 && Number.isFinite(ms) && ms > 0) {
      timings[String(k)] = Math.max(100, Math.round(ms));
      validCount += 1;
    }
  }
  if (batch.topicId <= 0 || validCount === 0) return "ok";

  try {
    const res = await LindoDiscourseClient.sendTopicTimings({
      topicId: batch.topicId,
      topicTimeMs: Math.max(100, Math.round(batch.topicTimeMs)),
      timings,
      isPresent: batch.isPresent,
    });
    if (res.ok) {
      return "ok";
    }
    const local = Boolean(res.localCooldown);
    if (
      !res.isUnauthenticated &&
      ((local && res.status === 403) ||
        (res.status === 429 && (local || !res.isChallenge || (res.retryAfterMs ?? 0) > 0)))
    ) {
      return { deferMs: Math.max(1_000, res.retryAfterMs ?? 5_000), local };
    }
    if (res.isChallenge && !res.isUnauthenticated) {
      return { deferMs: Math.max(30_000, res.retryAfterMs ?? 90_000), local: true };
    }
    if (res.isUnauthenticated || res.status === 401 || res.status === 403 || res.status === 404) {
      return "drop";
    }
    return "retryable";
  } catch {
    return "retryable";
  }
}

export const desktopScreenTrack = new ScreenTrackController({
  sendBatch: sendTopicTimingsBatch,
  minSendIntervalMs: 15_000,
  postVerifyQuietMs: 20_000,
  startupQuietMs: 15_000,
  onConfirmed: (topicId, maxPostNum) => {
    recordConfirmedTopicFloorForNotifications(topicId, maxPostNum);
  },
});

registerAccountCleanupListener((username) => {
  desktopScreenTrack.clearPersistedAccount(username ?? desktopScreenTrack.getAccountScope());
});

/**
 * Cloudflare 验证期间暂停发送阅读时长批次但完整保留队列（合并去重），
 * 避免丢失任何 Connect 阅读统计，并在过盾后经静默窗口与节流间隔平滑补发。
 */
export function pauseAndDropPendingTimings(): void {
  desktopScreenTrack.pauseAndDropPending();
}

export function resumeTimingsAfterVerify(): void {
  desktopScreenTrack.resumeAfterVerify();
}

export async function flushTopicTimingsNow(): Promise<void> {
  await desktopScreenTrack.flushNow();
}

/* ==================== 5. 社区通知中心 (1:1 对齐 fetchUserNotifications & parseNotificationItemsFromRoot) ==================== */

