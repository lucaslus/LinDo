import { beforeEach, describe, expect, it, vi } from "vitest";
import { invoke } from "@tauri-apps/api/core";
import { LindoDiscourseClient } from "../lib/LindoDiscourseClient";
import {
  clearDiagEntries,
  formatLast10sApiTraffic,
  getDiagBreadcrumbs,
  getDiagEntries,
} from "../lib/diagnostics";
import { SiteError, currentRecoveryEpoch, markManualRetryIntent } from "../lib/session/desktopSessionContext";
import { deleteCloudDraft, fetchCloudDrafts } from "../lib/drafts/api";
import { fetchPostRawMarkdown } from "../lib/posts/api";
import { fetchReadHistoryTopics } from "../lib/topics/api";

vi.mock("@tauri-apps/api/core", () => ({
  invoke: vi.fn(),
}));

const mockedInvoke = vi.mocked(invoke);

describe("LindoDiscourseClient unified facade & Desktop api.ts regression contracts", () => {
  beforeEach(() => {
    mockedInvoke.mockReset();
  });

  it("injects desktop scope, links forceRetry, and resolves category fallback + replyCount on read history (M5, Minor 5)", async () => {
    mockedInvoke.mockResolvedValue({
      topics: [
        {
          id: 101,
          title: "多楼层历史话题",
          slug: "multi-floor",
          postsCount: 12,
          replyCount: 0,
          categoryId: 4,
          categoryName: "",
          categoryColorHex: "0E76BD",
          originalPoster: { userId: 1, username: "alice", avatarTemplate: "" },
        },
      ],
      hasMore: true,
    });

    markManualRetryIntent();
    const res = await fetchReadHistoryTopics(1);
    expect(mockedInvoke).toHaveBeenCalledWith("discourse_call", {
      op: "fetch_read_history_topics",
      params: { scope: "desktop", page: 1, background: false, forceRetry: true },
    });
    expect(res.hasMore).toBe(true);
    expect(res.topics).toHaveLength(1);
    expect(res.topics[0].categoryName).toBe("开发调优");
    expect(res.topics[0].replyCount).toBe(11);
  });

  it("preserves M1/M2 error semantics: 403 challenge triggers verification while 429 challenge stays RateLimited with retryAfterMs", async () => {
    const epochBefore = currentRecoveryEpoch();
    mockedInvoke.mockRejectedValueOnce(
      JSON.stringify({
        code: "challenge",
        messageZh: "需要完成站点验证",
        status: 403,
        retryable: true,
        isChallenge: true,
        isUnauthenticated: false,
      })
    );
    await expect(fetchPostRawMarkdown(900)).rejects.toMatchObject({
      name: "SiteError",
      status: 403,
      isVerification: true,
      isChallenge429: false,
    });
    expect(currentRecoveryEpoch()).toBeGreaterThan(epochBefore);

    const epochBefore429 = currentRecoveryEpoch();
    // 429 challenge WITHOUT Retry-After -> verifiable escape (isChallenge429=true, retryAfterMs=0)
    mockedInvoke.mockRejectedValueOnce(
      JSON.stringify({
        code: "rate_limited",
        messageZh: "站点安全检查返回 HTTP 429，请稍后再试",
        status: 429,
        retryable: true,
        isChallenge: true,
        isChallenge429: true,
        isUnauthenticated: false,
      })
    );
    try {
      await fetchPostRawMarkdown(901);
      expect.unreachable("should throw SiteError");
    } catch (err) {
      expect(err).toBeInstanceOf(SiteError);
      const se = err as SiteError;
      expect(se.status).toBe(429);
      expect(se.isVerification).toBe(false);
      expect(se.isChallenge429).toBe(true);
      expect(se.wasChallengedResponse).toBe(true);
      expect(se.retryAfterMs).toBe(0);
    }
    expect(currentRecoveryEpoch()).toBeGreaterThan(epochBefore429);

    // 429 challenge WITH explicit server Retry-After -> countdown wait, must NOT offer "去验证" (isChallenge429=false)
    mockedInvoke.mockRejectedValueOnce(
      JSON.stringify({
        code: "rate_limited",
        messageZh: "请求过于频繁，请稍后重试",
        status: 429,
        retryable: true,
        isChallenge: true,
        isChallenge429: true,
        isUnauthenticated: false,
        rateLimitedMs: 18_000,
      })
    );
    try {
      await fetchPostRawMarkdown(902);
      expect.unreachable("should throw SiteError");
    } catch (err) {
      expect(err).toBeInstanceOf(SiteError);
      const se = err as SiteError;
      expect(se.status).toBe(429);
      expect(se.isVerification).toBe(false);
      expect(se.isChallenge429).toBe(false);
      expect(se.wasChallengedResponse).toBe(true);
      expect(se.retryAfterMs).toBe(18_000);
    }
  });

  it("forwards verify flag on deleteCloudDraft (M6) and parses rateLimitedMs on DiscourseCallError", async () => {
    mockedInvoke.mockResolvedValue({ deleted: true });
    await deleteCloudDraft("new_topic", 3, false);
    expect(mockedInvoke).toHaveBeenCalledWith("discourse_call", {
      op: "delete_cloud_draft",
      params: expect.objectContaining({
        scope: "desktop",
        draftKey: "new_topic",
        sequence: 3,
        verify: false,
      }),
    });

    const parsed = LindoDiscourseClient.parseDiscourseError(
      JSON.stringify({
        code: "rate_limited",
        messageZh: "请求过于频繁，请稍后重试",
        status: 429,
        retryable: true,
        isChallenge: false,
        isUnauthenticated: false,
        rateLimitedMs: 12_000,
      })
    );
    expect(parsed?.rateLimitedMs).toBe(12_000);
    expect(LindoDiscourseClient.parseDiscourseError("plain error")).toBeNull();
  });

  it("propagates localCooldown without bumping recoveryEpoch (M4) and retains recipients-only PM drafts (Minor 4)", async () => {
    const epochBefore = currentRecoveryEpoch();
    mockedInvoke.mockRejectedValueOnce(
      JSON.stringify({
        code: "rate_limited",
        messageZh: "请求过于频繁，请稍后重试",
        status: 429,
        retryable: true,
        isChallenge: false,
        isUnauthenticated: false,
        localCooldown: true,
        rateLimitedMs: 24_000,
      })
    );
    try {
      await fetchPostRawMarkdown(902);
      expect.unreachable("should throw SiteError");
    } catch (err) {
      expect(err).toBeInstanceOf(SiteError);
      const se = err as SiteError;
      expect(se.status).toBe(429);
      expect(se.isLocalCooldown).toBe(true);
      expect(se.localCooldownMs).toBe(24_000);
      expect(se.retryAfterMs).toBe(0);
    }
    expect(currentRecoveryEpoch()).toBe(epochBefore);

    mockedInvoke.mockResolvedValueOnce({
      drafts: [
        {
          draftKey: "new_private_message",
          sequence: 1,
          actionCode: "PRIVATE_MESSAGE",
          title: "",
          raw: "",
          recipients: "alice,bob",
        },
      ],
    });
    const drafts = await fetchCloudDrafts();
    expect(drafts).toHaveLength(1);
    expect(drafts[0].recipients).toBe("alice,bob");
  });

  it("reports truthful send_topic_timings challenges in diagnostics without bumping recoveryEpoch or logging locallyDeferred as 200", async () => {
    clearDiagEntries();
    const epochBefore = currentRecoveryEpoch();

    // 1. Real 403 CF challenge returned inside resolved TopicTimingsOutcome:
    //    must log HTTP 403 (CF) truthfully while keeping recoveryEpoch untouched (ScreenTrack isolation).
    mockedInvoke.mockResolvedValueOnce({
      ok: false,
      status: 403,
      isChallenge: true,
      isRateLimited: false,
      isUnauthenticated: false,
      localCooldown: false,
      locallyDeferred: false,
      transientError: false,
    });
    const challengeOutcome = await LindoDiscourseClient.sendTopicTimings({
      topicId: 12345,
      topicTimeMs: 4000,
      timings: { "1": 4000 },
    });
    expect(challengeOutcome.status).toBe(403);
    expect(challengeOutcome.isChallenge).toBe(true);
    expect(currentRecoveryEpoch()).toBe(epochBefore);

    const trafficAfterChallenge = formatLast10sApiTraffic() ?? "";
    expect(trafficAfterChallenge).toContain("/discourse/send_topic_timings->403");
    expect(trafficAfterChallenge).toContain("chl");
    const crumbsAfterChallenge = getDiagBreadcrumbs();
    expect(crumbsAfterChallenge.some((b) => b.action.includes("send_topic_timings -> 403") && b.action.includes("[cf]"))).toBe(true);
    const diagAfterChallenge = getDiagEntries("NETWORK");
    expect(diagAfterChallenge.some((e) => e.level === "WARN" && e.summary.includes("send_topic_timings HTTP 403 (CF)"))).toBe(true);

    // 2. Locally deferred timing flush (e.g. cooldown/paused/idle):
    //    must be suppressed silently (never reported as fake HTTP 200 or ERROR HTTP 0).
    clearDiagEntries();
    mockedInvoke.mockResolvedValueOnce({
      ok: false,
      status: 0,
      isChallenge: false,
      isRateLimited: false,
      isUnauthenticated: false,
      localCooldown: false,
      locallyDeferred: true,
      transientError: false,
    });
    const deferredOutcome = await LindoDiscourseClient.sendTopicTimings({
      topicId: 12345,
      topicTimeMs: 1000,
      timings: { "2": 1000 },
    });
    expect(deferredOutcome.locallyDeferred).toBe(true);
    expect(currentRecoveryEpoch()).toBe(epochBefore);
    expect(formatLast10sApiTraffic()).toBeNull();
    expect(getDiagBreadcrumbs()).toHaveLength(0);
    expect(getDiagEntries("NETWORK")).toHaveLength(0);
  });
});
