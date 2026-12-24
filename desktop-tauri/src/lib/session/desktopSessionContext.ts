// @contract
// Owned state:    desktopSessionGeneration, desktopSessionUsername, recoveryEpoch, inflightVerifyReplayPromise
// Inputs/Events:  updateDesktopSessionContext, siteRequest, siteVerify, triggerInteractiveVerifyOnce, account/auth IPC
// Forbidden:      importing UI components or sibling API domain modules
// Log tag:        [desktop.session]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/verificationRecovery.test.ts

import { ForumUnread, forumTotal, isPrivateNotice, splitSessionUnread } from "../messageUnread";
import { clearTopicPositions } from "../topicResume";
import { chatFile, messageRows, optionValues, type Options } from "../communityTools";
import { siteEmojiGroup } from "../siteEmojiPacks";
import { invoke } from "@tauri-apps/api/core";
import { DiscourseClientError, LindoDiscourseClient } from "../LindoDiscourseClient";
import { getCurrentWindow } from "@tauri-apps/api/window";
import { useEffect, useState } from "react";
import type React from "react";
import type {
  BootstrapPayload,
  CategoryMeta,
  ClearLocalCachesResult,
  CloudDraftItem,
  CommunitySearchFilters,
  CommunitySearchTagHit,
  CommunitySearchUserHit,
  ConnectMetricItem,
  ConnectTrustLevelReport,
  CustomEmojiItem,
  CustomTopOrder,
  DesktopUpdateInfo,
  EchDesktopSnapshot,
  VpnBypassScanReport,
  FlairInfo,
  FollowUserEntry,
  GrantedBadge,
  LocalDraftRecord,
  LocalHistoryItem,
  MentionUserCandidate,
  NotificationItem,
  PendingPostItem,
  PinnedTopicRecord,
  PollVoterItem,
  PostBoostItem,
  PostItemModel,
  PostLinkCountItem,
  PostPollModel,
  PostReactionItem,
  PostRevisionDetail,
  PublicUserProfile,
  ReactionUserGroup,
  SiteHttpResponse,
  TagChoiceOption,
  TagChoiceResult,
  TopicDetailModel,
  TopicMapInfo,
  TopicMapLink,
  TopicMapParticipant,
  TopicPoster,
  TopicSummary,
  UserAccountPreferencesSnapshot,
  UserActivityItem,
  UserPreferences,
  UserProfile,
} from "../types";
import { clearCookedMemoryCaches, parseInternalTopicLink } from "../cooked";
import { extractUsernameFromAvatarUrl, resolveAvatarUrl, resolveForumAssetUrl } from "../palette";
import {
  diagLog,
  formatLast10sApiTraffic,
  normalizeApiPathForDiag,
  recordApiTraffic,
  recordDiagBreadcrumb,
  registerDiagMemoryCollector,
} from "../diagnostics";
import { FORUM_CONNECTION_PENDING } from "../verificationStatus";
import { parseForumTemplates } from "../composerTemplates";
import {
  clearForumMediaBlobCache,
  getCachedUploadShortUrl,
  registerShortUrlResolver,
  rememberUploadShortUrl,
} from "../forumMedia";
import { registerCustomSiteEmojis } from "../markdownPreview";
import {
  ScreenTrackController,
  type TimingBatchPayload,
  type TimingSendOutcome,
} from "../screenTrack";
import { clearCachedConnectReport, clearTopicDetailCache, shortFeedCache, topicDetailMemoryCache } from "../cache/topicDetailCache";
import { invalidateNotificationShortCache, resetNotificationReadState } from "../notifications/api";
import { cardReads } from "../topics/api";
import { desktopScreenTrack } from "../timings/api";

export class SiteError extends Error {
  get retryReadAfterVerification(): boolean {
    return this.isVerification || this.isChallenge429 || this.message === FORUM_CONNECTION_PENDING;
  }
  readonly isVerification: boolean;
  readonly isChallenge429: boolean;
  readonly isAuthRequired: boolean;
  readonly isCancelled: boolean;
  readonly isLocalCooldown: boolean;
  readonly localCooldownMs: number;
  readonly wasChallengedResponse: boolean;
  readonly status: number;
  readonly retryAfterMs: number;

  constructor(
    message: string,
    opts: {
      isVerification?: boolean;
      isChallenge429?: boolean;
      isAuthRequired?: boolean;
      isCancelled?: boolean;
      isLocalCooldown?: boolean;
      localCooldownMs?: number;
      wasChallengedResponse?: boolean;
      status?: number;
      retryAfterMs?: number;
    } = {}
  ) {
    super(message);
    this.name = "SiteError";
    this.isVerification = Boolean(opts.isVerification);
    this.isChallenge429 = Boolean(opts.isChallenge429);
    this.isAuthRequired = Boolean(opts.isAuthRequired);
    this.isCancelled = Boolean(opts.isCancelled);
    this.isLocalCooldown = Boolean(opts.isLocalCooldown);
    this.localCooldownMs = opts.localCooldownMs ?? 0;
    this.wasChallengedResponse = Boolean(
      opts.wasChallengedResponse || opts.isVerification || opts.isChallenge429
    );
    this.status = opts.status ?? 0;
    this.retryAfterMs = opts.retryAfterMs ?? 0;
  }
}

export function serverRetryDeadline(error: unknown): number {
  return error instanceof SiteError && error.status === 429 && error.retryAfterMs > 0
    ? Date.now() + error.retryAfterMs : 0;
}

export let forceNextRetryUntilMs = 0;
export let recoveryEpoch = 0;
export function bumpRecoveryEpoch(): void { recoveryEpoch += 1; }
export let desktopSessionGeneration = 0;
export let desktopSessionUsername = "";
export function currentRecoveryEpoch(): number { return recoveryEpoch; }

export function updateDesktopSessionContext(
  username?: string | null,
  generation?: number | null,
  isAuthorized?: boolean
): void {
  const validGen =
    typeof generation === "number" && Number.isFinite(generation) && generation > 0
      ? Math.floor(generation)
      : 0;
  if (validGen > 0) {
    // Strictly monotonic guard: stale bootstrap/event responses with an older generation
    // must NEVER roll back `desktopSessionGeneration` or clobber the active username.
    if (validGen < desktopSessionGeneration) {
      return;
    }
    const genAdvanced = validGen > desktopSessionGeneration;
    desktopSessionGeneration = validGen;
    if (isAuthorized === false) {
      desktopSessionUsername = "";
    } else if (typeof username === "string") {
      desktopSessionUsername = username.trim();
    } else if (username === null || genAdvanced) {
      // Generation moved forward without a known username: clear stale owner until hydrated
      // so outgoing requests fall back to username-only sentinel instead of mis-pairing.
      desktopSessionUsername = "";
    }
    return;
  }
  if (isAuthorized === false) {
    desktopSessionUsername = "";
  } else if (desktopSessionGeneration === 0 && username !== undefined) {
    // When a monotonic session generation is already established, never overwrite
    // `desktopSessionUsername` from a gen-less call (prevents stale username/gen mis-pairing).
    desktopSessionUsername = (username ?? "").trim();
  }
}

export function buildOwnerExpectedSession(owner?: string): { username: string; generation?: number } | undefined {
  const clean = owner?.trim() ?? "";
  if (!clean) return undefined;
  if (
    desktopSessionGeneration > 0 &&
    desktopSessionUsername.length > 0 &&
    desktopSessionUsername.toLowerCase() === clean.toLowerCase()
  ) {
    return { username: clean, generation: desktopSessionGeneration };
  }
  return { username: clean };
}

LindoDiscourseClient.setObserver({
  shouldForceRetry: (background) => {
    if (background || forceNextRetryUntilMs <= Date.now()) return false;
    forceNextRetryUntilMs = 0;
    return true;
  },
  getWriteExpectedSession: () => {
    if (desktopSessionGeneration > 0 && desktopSessionUsername) {
      return { username: desktopSessionUsername, generation: desktopSessionGeneration };
    }
    return undefined;
  },
  onOutcome: ({
    op,
    durationMs,
    background,
    status,
    isChallenge,
    isChallenge429,
    isUnauthenticated,
    localCooldown,
    rateLimitedMs,
    errorMessage,
  }) => {
    if (localCooldown) {
      return;
    }
    if (isUnauthenticated || isChallenge || status === 429) {
      recoveryEpoch++;
    }
    recordApiTraffic(
      "CALL",
      `/discourse/${op}`,
      status,
      durationMs,
      background ? "bg" : "fg",
      isChallenge
    );
    const isWrite =
      op === "fetch_upload_short_urls" ||
      op === "fetch_topic_ai_summary" ||
      (!op.startsWith("fetch_") && !op.startsWith("search_"));
    if (isWrite || status >= 400 || status === 0 || isChallenge) {
      recordDiagBreadcrumb(
        isWrite ? "Write" : "Discourse",
        `${op} -> ${status} (${durationMs}ms)${isChallenge ? " [cf]" : ""}`
      );
    }
    if (status === 429 || isChallenge || status >= 500 || status === 0) {
      diagLog(
        status === 429 || isChallenge ? "WARN" : "ERROR",
        "NETWORK",
        "DiscourseCall",
        `${op} HTTP ${status}${isChallenge429 ? " (CF 429)" : isChallenge ? " (CF)" : ""}`,
        `lane=${background ? "bg" : "fg"} ms=${durationMs} waitMs=${rateLimitedMs ?? 0} err=${errorMessage ?? ""}`
      );
    }
  },
});

export const inflightGetRequests = new Map<string, Promise<SiteHttpResponse>>();

/**
 * Arms a 2s window where manual user retry buttons bypass local short-circuiting
 * and invalidate short SWR caches so an explicit click on 「重试 / 刷新」 performs a live probe.
 */
export function markManualRetryIntent(): void {
  forceNextRetryUntilMs = Date.now() + 2000;
  shortFeedCache.clear();
  invalidateNotificationShortCache();
}

/** A server deadline only changes what the user can do. Timers never send requests. */
export function useServerWait(deadline: number) {
  const [now, setNow] = useState(Date.now);
  useEffect(() => {
    if (!deadline) return;
    let timer: ReturnType<typeof setTimeout>;
    const tick = () => {
      const time = Date.now();
      setNow(time);
      if (time < deadline) timer = setTimeout(tick, Math.min(1_000, deadline - time));
    };
    tick();
    return () => clearTimeout(timer);
  }, [deadline]);

  const seconds = Math.max(0, Math.ceil((deadline - now) / 1_000));
  const hint = seconds > 0 ? `站点要求等待，${seconds} 秒后可重试` : deadline ? "等待已结束，可以重试" : null;
  return { seconds, hint };
}


export function responseEndpoint(method: string, url: string, res: SiteHttpResponse) {
  if (res.diag?.responseSource === "csrf") return { method: "GET", path: "/session/csrf.json" };
  return { method, path: normalizeApiPathForDiag(url) };
}

export function isLocalResponse(res: SiteHttpResponse): boolean {
  return Boolean(res.diag?.localCooldown || res.diag?.responseSource === "local");
}

export function hasChallengeHeader(res: SiteHttpResponse): boolean {
  return res.diag?.cfMitigated?.trim().toLowerCase() === "challenge";
}

function summarizeDiagBody(rawBody: string, maxLen = 680): string {
  const clean = (rawBody || "")
    .replace(/^<!--lindo-cf-challenge-->/i, "")
    .replace(/\r?\n+/g, " ")
    .replace(/\s+/g, " ")
    .trim();
  if (!clean) return "";
  if (clean.startsWith("<")) {
    const titleMatch = clean.match(/<title[^>]*>([^<]{1,120})<\/title>/i);
    const title = titleMatch?.[1]?.trim();
    return title ? `<HTML title="${title}"> (${clean.length}B)` : `<HTML> ${clean.slice(0, 220)}`;
  }
  return clean.length > maxLen ? `${clean.slice(0, maxLen)}…` : clean;
}

export function formatHttpDiagDetail(
  url: string,
  method: string,
  res: SiteHttpResponse,
  ms: number,
  bgKey: string,
  includeBody = true
): string {
  const d = res.diag;
  const endpoint = responseEndpoint(method, url, res);
  const local = isLocalResponse(res);
  const lines: string[] = [
    `url: ${endpoint.path}`,
    `meta: method=${endpoint.method} status=${res.status} duration=${ms}ms lane=${bgKey} bodyBytes=${d?.bodyBytes ?? new TextEncoder().encode(res.body ?? "").length}`,
  ];
  if (d?.responseSource === "csrf") lines.push(`operation=${method} ${normalizeApiPathForDiag(url)}`);
  const hdrParts: string[] = [];
  if (d?.cfMitigated) hdrParts.push(`cf-mitigated=${d.cfMitigated}`);
  if (d?.cfRay) hdrParts.push(`cf-ray=${d.cfRay}`);
  if (d?.retryAfter) hdrParts.push(`retry-after=${d.retryAfter}`);
  if (d?.rateLimitReset) hdrParts.push(`rate-limit-reset=${d.rateLimitReset}`);
  if (d?.contentType) hdrParts.push(`content-type=${d.contentType}`);
  if (d?.requestId) hdrParts.push(`x-request-id=${d.requestId}`);
  if (hdrParts.length > 0) {
    lines.push(`headers: ${hdrParts.join(" | ")}`);
  }
  const bridgeParts: string[] = [];
  if (d?.localCooldown) bridgeParts.push("localCooldown=true");
  if (d?.responseSource) bridgeParts.push(`source=${d.responseSource}`);
  if (d?.sharedCsrf) bridgeParts.push("sharedCsrf=true");
  if (d?.targetDispatched != null) bridgeParts.push(`targetDispatched=${d.targetDispatched}`);
  if (!local && hasChallengeHeader(res)) bridgeParts.push("challengeSource=header");
  else if (!local && res.isChallenge) bridgeParts.push("challengeSource=client");
  if (d?.isChallenge429) bridgeParts.push("challenge429=true");
  if (!local && res.status === 429) bridgeParts.push(`waitSource=${d?.waitSource ?? "unknown"}`);
  if (res.rateLimitedMs != null) bridgeParts.push(`${local ? "localRemainingMs" : "waitHintMs"}=${res.rateLimitedMs}`);
  if (d?.cooldownWaitMs) bridgeParts.push(`cooldownWait=${d.cooldownWaitMs}ms`);
  if (d?.paceWaitMs) bridgeParts.push(`paceWait=${d.paceWaitMs}ms`);
  if (d?.retried) bridgeParts.push("retried=true");
  if (d?.silentCfRevalidated) bridgeParts.push("cfRevalidated=true");
  if (d?.verifyAttempted) bridgeParts.push("verifyAttempted=true");
  if (d?.verifyRound) bridgeParts.push(`verifyRound=${d.verifyRound}`);
  if (d?.verifyCooldownMs) bridgeParts.push(`verifyCooldown=${d.verifyCooldownMs}ms`);
  if (d?.ineffectiveClearance) bridgeParts.push("ineffectiveClearance=true");
  if (d?.csrfRefreshed) bridgeParts.push("csrfRefreshed=true");
  if (d?.guestFallback) bridgeParts.push("guestFallback=true");
  if (bridgeParts.length > 0) {
    lines.push(`bridge: ${bridgeParts.join(" | ")}`);
  }
  if (d?.routeStart) lines.push(`routeStart: ${d.routeStart}`);
  if (d?.routeEnd) lines.push(`routeEnd: ${d.routeEnd}`);
  const sensitive = res.isChallenge || res.isUnauthenticated || [401, 403, 429].includes(res.status)
    || endpoint.path.startsWith("/session/") || endpoint.path.startsWith("/uploads");
  if (includeBody && !sensitive && res.body) {
    const snippet = summarizeDiagBody(res.body);
    if (snippet) {
      lines.push(`body: ${snippet}`);
    }
  }
  return lines.join("\n");
}

export async function testForumConnection() {
  const response = await siteRequest("https://linux.do/about.json", "GET", undefined, {
    "Cache-Control": "no-cache",
    "X-LinDo-Connection-Probe": "1",
  });
  return {
    status: response.status,
    challenge: !!response.isChallenge,
    deferred: !!response.diag?.localCooldown,
  };
}

export type ExpectedSession = { username: string; generation: number };

export async function siteRequest(
  url: string,
  method: "GET" | "POST" | "PUT" | "DELETE" = "GET",
  form?: Record<string, string>,
  headers?: Record<string, string>,
  opts?: { silentDiag?: boolean; readOwner?: string; expectedSession?: ExpectedSession }
): Promise<SiteHttpResponse> {
  const isGet = method === "GET";
  const isWrite = method === "POST" || method === "PUT" || method === "DELETE";
  const isForceRetry = headers?.["X-LinDo-Force-Retry"] === "1";
  const bgKey = headers?.["Discourse-Background"] === "true" ? "bg" : "fg";
  // A manual read skips stale cache entries, but simultaneous taps share one live request.
  const dedupeKey = isGet ? `${opts?.readOwner ?? ""}:${bgKey}:${isForceRetry ? "manual" : "auto"}:${url}` : null;
  const diagPath = normalizeApiPathForDiag(url);

  if (dedupeKey) {
    const existing = inflightGetRequests.get(dedupeKey);
    if (existing) return existing;
  }

  const run = (async (): Promise<SiteHttpResponse> => {
    const t0 = performance.now();
    const silent = Boolean(opts?.silentDiag);
    try {
      const res = await invoke<SiteHttpResponse>("site_request", {
        url, method, form, headers, ...(opts?.expectedSession && { expectedSession: opts.expectedSession })
      });
      const ms = Math.round(performance.now() - t0);
      // A poll skipped by the native bridge is neither a network response nor
      // a new failure of the visible reader's recovery.
      const localPause = isLocalResponse(res);
      const endpoint = responseEndpoint(method, url, res);
      const label = `${endpoint.method} ${endpoint.path}`;
      const reportFailure = !silent || (!localPause && (res.status === 403 || res.status === 429));
      if (res.isUnauthenticated || ((bgKey === "fg" || !localPause) && (res.isChallenge || res.status === 429))) {
        recoveryEpoch++;
      }
      if (!localPause && !res.diag?.sharedCsrf) recordApiTraffic(endpoint.method, endpoint.path, res.status, ms, bgKey, Boolean(res.isChallenge));
      const withTrafficTrail = (baseDetail: string): string => {
        const trail = formatLast10sApiTraffic();
        return trail ? `${baseDetail}\nlast10s_requests: ${trail}` : baseDetail;
      };
      if (res.isChallenge && !(res.status === 429 && (res.rateLimitedMs ?? 0) > 0)) {
        if (reportFailure && !localPause) {
          diagLog(
            "WARN",
            "NETWORK",
            hasChallengeHeader(res) ? "Cloudflare" : "Challenge",
            `${label} -> HTTP ${res.status} (站点验证挑战, ${ms}ms)`,
            withTrafficTrail(formatHttpDiagDetail(url, method, res, ms, bgKey, true)),
            { ...endpoint, status: res.status, durationMs: ms, note: "需站点验证挑战" }
          );
        }
      } else if (res.isUnauthenticated) {
        if (reportFailure) {
          diagLog(
            "WARN",
            "AUTH",
            "Session",
            `${label} -> HTTP ${res.status} (未授权或登录态失效, ${ms}ms)`,
            formatHttpDiagDetail(url, method, res, ms, bgKey, true),
            { ...endpoint, status: res.status, durationMs: ms, note: "未授权或登录态失效" }
          );
        }
      } else if (res.status === 429) {
        const wait = res.rateLimitedMs ? ` · 等待 ${Math.ceil(res.rateLimitedMs / 1000)} 秒` : "";
        if (reportFailure && (!localPause || (isWrite && bgKey === "fg"))) {
          const source = localPause ? "本地冷却" : res.diag?.sharedCsrf ? "复用会话检查结果" : "收到限流响应";
          const sourceNote = source + wait;
          diagLog(
            "WARN",
            "NETWORK",
            localPause ? "LocalCooldown" : "RateLimit",
            `${label} -> ${localPause ? "本地暂停" : "HTTP 429"} (${sourceNote}, ${ms}ms)`,
            withTrafficTrail(formatHttpDiagDetail(url, method, res, ms, bgKey, true)),
            { ...endpoint, status: localPause ? undefined : 429, durationMs: ms, note: sourceNote }
          );
        }
      } else if ((res.status < 200 || res.status >= 300) && reportFailure) {
        const errHint = [401, 403].includes(res.status) || endpoint.path.startsWith("/session/")
          ? undefined : extractDiscourseError(safeJson(res.body));
        const rawDetail = formatHttpDiagDetail(url, method, res, ms, bgKey, true);
        diagLog(
          res.status >= 500 ? "ERROR" : "WARN",
          "NETWORK",
          "HttpStatus",
          `${label} -> ${localPause ? "本地暂停" : `HTTP ${res.status}`} (${ms}ms)`,
          res.status >= 500 || res.status === 403 ? withTrafficTrail(rawDetail) : rawDetail,
          {
            ...endpoint,
            status: localPause ? undefined : res.status,
            durationMs: ms,
            note: errHint || undefined,
          }
        );
      } else if (!silent) {
        const isTimings = url.includes("/topics/timings");
        if (isWrite && !isTimings) {
          const flags: string[] = [];
          if (res.diag?.csrfRefreshed) flags.push("已刷新 CSRF");
          if (res.diag?.silentCfRevalidated) flags.push("静默验证恢复");
          if (res.diag?.cooldownWaitMs) flags.push(`等待冷却 ${res.diag.cooldownWaitMs}ms`);
          if (res.diag?.retried) flags.push("已自动重试");
          const isNotableWrite = flags.length > 0 || ms >= 3000;
          if (isNotableWrite) {
            diagLog(
              ms >= 3000 ? "WARN" : "INFO",
              "NETWORK",
              "Mutation",
              `${method} ${normalizeApiPathForDiag(url)} -> HTTP ${res.status} (${ms}ms)`,
              formatHttpDiagDetail(url, method, res, ms, bgKey, false),
              {
                method,
                path: diagPath,
                status: res.status,
                durationMs: ms,
                note: flags.length > 0 ? flags.join(" · ") : "响应较慢",
              }
            );
          } else {
            recordDiagBreadcrumb("Write", `${method} ${normalizeApiPathForDiag(url)} -> ${res.status} (${ms}ms)`);
          }
        } else if (ms >= 3000 && !isTimings) {
          const waitNotes: string[] = [];
          if (res.diag?.cooldownWaitMs) waitNotes.push(`冷却等待 ${res.diag.cooldownWaitMs}ms`);
          if (res.diag?.paceWaitMs) waitNotes.push(`节流排队 ${res.diag.paceWaitMs}ms`);
          if (res.diag?.silentCfRevalidated) waitNotes.push("静默验证恢复");
          if (res.diag?.retried) waitNotes.push("已自动重试");
          diagLog(
            "WARN",
            "NETWORK",
            "SlowRequest",
            `${method} ${diagPath} -> HTTP ${res.status} (慢请求 ${ms}ms)`,
            formatHttpDiagDetail(url, method, res, ms, bgKey, false),
            {
              method,
              path: diagPath,
              status: res.status,
              durationMs: ms,
              note: waitNotes.length > 0 ? `慢响应 · ${waitNotes.join(" · ")}` : "响应较慢",
            }
          );
        }
      }
      return res;
    } catch (err: any) {
      const ms = Math.round(performance.now() - t0);
      if (err === FORUM_CONNECTION_PENDING) throw new SiteError(FORUM_CONNECTION_PENDING);
      recordApiTraffic(method, url, 0, ms, bgKey, false);
      if (!silent) {
        const errMsg = String(err?.message || err || "未知异常").replaceAll(url, diagPath);
        diagLog(
          "ERROR",
          "NETWORK",
          "BridgeIPC",
          `${method} ${diagPath} 调用异常 (${ms}ms)`,
          `url: ${diagPath}\nmeta: method=${method} lane=${bgKey} duration=${ms}ms\nerror: ${errMsg}`,
          { method, path: diagPath, durationMs: ms, note: errMsg }
        );
      }
      throw typeof err === "string" ? new SiteError(err) : err;
    }
  })();

  if (dedupeKey) {
    inflightGetRequests.set(dedupeKey, run);
    try {
      return await run;
    } finally {
      if (inflightGetRequests.get(dedupeKey) === run) inflightGetRequests.delete(dedupeKey);
    }
  }
  return run;
}

export let currentApiDarkTheme = true;
let inflightVerifyReplayPromise: Promise<boolean> | null = null;

export function setApiDarkTheme(isDark: boolean): void {
  currentApiDarkTheme = isDark;
}

export interface InteractiveVerifyOptions {
  manual?: boolean;
  forceRefresh?: boolean;
  source?: "settings" | "sidebar" | "page" | "pill";
}

export function triggerInteractiveVerifyOnce(
  manualOrOpts: boolean | InteractiveVerifyOptions = true
): Promise<boolean> {
  const manual =
    typeof manualOrOpts === "boolean" ? manualOrOpts : (manualOrOpts.manual ?? true);
  const forceRefresh =
    typeof manualOrOpts === "boolean" ? false : Boolean(manual && manualOrOpts.forceRefresh);
  if (inflightVerifyReplayPromise) return inflightVerifyReplayPromise;
  inflightVerifyReplayPromise = siteVerify(
    false,
    currentApiDarkTheme,
    manual,
    forceRefresh,
    typeof manualOrOpts === "object" ? manualOrOpts.source : undefined
  ).finally(() => {
    inflightVerifyReplayPromise = null;
  });
  return inflightVerifyReplayPromise;
}

export async function siteVerify(
  login: boolean,
  isDark: boolean,
  manual = true,
  forceRefresh = false,
  source?: InteractiveVerifyOptions["source"]
): Promise<boolean> {
  const effectiveForceRefresh = Boolean(!login && manual && forceRefresh);
  diagLog(
    "INFO",
    "AUTH",
    "AuthPending",
    login
      ? "已打开内置登录窗口，等待完成登录"
      : effectiveForceRefresh
        ? "已请求重新验证"
        : "已请求检查站点连接",
    source ? `source=${source}` : undefined
  );
  const started = performance.now();
  const ok = await invoke<boolean>("site_verify", {
    login,
    isDark,
    manual,
    forceRefresh: effectiveForceRefresh,
  });
  if (ok) {
    if (login) {
      cardReads.clear();
      topicDetailMemoryCache.clear();
      inflightGetRequests.clear();
      LindoDiscourseClient.clearInflightReads();
      recoveryEpoch++;
    }
    shortFeedCache.clear();
    invalidateNotificationShortCache();
  }
  diagLog(
    ok ? "INFO" : "WARN",
    "AUTH",
    ok ? "AuthSuccess" : "WebVerify",
    ok
      ? (login ? "内置窗口登录已完成" : "站点安全验证已通过")
      : (login ? "登录窗口已关闭（未完成）" : "站点验证窗口已结束"),
    `totalMs=${Math.round(performance.now() - started)}`
  );
  return ok;
}

export function buildChallengeSiteError(res: SiteHttpResponse, defaultMsg: string): SiteError {
  if (res.status === 429) return siteRateLimitError(res);
  return new SiteError(defaultMsg, { isVerification: true, status: res.status });
}

export async function startBrowserOneClickAuth(): Promise<string> {
  const url = await invoke<string>("start_browser_auth");
  diagLog(
    "INFO",
    "AUTH",
    "AuthPending",
    "已打开默认浏览器授权页，等待点击「授权」返回应用"
  );
  return url;
}

export async function updateCurrentUserInRust(profile: UserProfile): Promise<void> {
  return invoke("update_current_user", { profile });
}

export async function clearExpiredNoticeInRust(): Promise<void> {
  return invoke("clear_expired_notice");
}

export async function switchSavedAccount(username: string): Promise<boolean> {
  clearTopicDetailCache();
  resetNotificationReadState();
  diagLog("INFO", "AUTH", "AccountSwitch", "切换至已保存账号");
  const ok = await invoke<boolean>("switch_account", { username });
  if (!ok) {
    diagLog("WARN", "AUTH", "AccountSwitch", "切换已保存账号未成功");
  }
  return ok;
}

export async function logoutAccount(removeSaved = true): Promise<void> {
  clearTopicDetailCache();
  resetNotificationReadState();
  if (removeSaved) {
    clearCachedConnectReport();
    desktopScreenTrack.clearPersistedAccount(desktopScreenTrack.getAccountScope());
  }
  diagLog("INFO", "AUTH", "Logout", removeSaved ? "退出登录并移除本地凭据" : "退出当前会话（保留已保存账号）");
  return invoke("logout_account", { removeSaved });
}

export async function removeSavedAccountInRust(username: string): Promise<void> {
  clearCachedConnectReport(username);
  desktopScreenTrack.clearPersistedAccount(username);
  return invoke("remove_saved_account", { username });
}

export async function addAccountWebLoginInRust(isDark: boolean): Promise<boolean> {
  clearTopicDetailCache();
  resetNotificationReadState();
  return invoke<boolean>("add_account_web_login", { isDark });
}

export interface QrLoginGrantDto {
  uri: string;
  username: string;
  expiresAtEpochMs: number;
}

export async function generateQrLoginInRust(): Promise<QrLoginGrantDto> {
  return invoke<QrLoginGrantDto>("generate_qr_login");
}

export async function importManualCredentialInRust(rawInput: string, isDark: boolean): Promise<boolean> {
  clearTopicDetailCache();
  resetNotificationReadState();
  return invoke<boolean>("import_manual_credential", { rawInput, isDark });
}

export function extractTauriErrorMessage(err: unknown, fallback: string): string {
  if (typeof err === "string") {
    const trimmed = err.trim();
    if (trimmed) return trimmed;
  }
  if (err && typeof err === "object") {
    const maybeMessage = (err as { message?: unknown }).message;
    if (typeof maybeMessage === "string" && maybeMessage.trim()) {
      return maybeMessage.trim();
    }
    const maybeError = (err as { error?: unknown }).error;
    if (typeof maybeError === "string" && maybeError.trim()) {
      return maybeError.trim();
    }
  }
  return fallback;
}

export const IMAGE_ATTACHMENT_EXTENSIONS = new Set([
  "png",
  "jpg",
  "jpeg",
  "gif",
  "webp",
  "avif",
  "bmp",
  "svg",
  "ico",
  "heic",
  "heif",
  "tif",
  "tiff",
]);

export const WEB_PAGE_EXTENSIONS = new Set([
  "html",
  "htm",
  "xhtml",
  "php",
  "asp",
  "aspx",
  "jsp",
]);


export function safeJson(raw: string): any {
  try {
    return JSON.parse(raw);
  } catch {
    return null;
  }
}

export function stripErrorHtml(raw: string): string {
  return raw.replace(/<[^>]+>/g, " ").replace(/\s+/g, " ").trim();
}

export function extractDiscourseError(obj: any): string | null {
  if (!obj || typeof obj !== "object") return null;
  if (Array.isArray(obj.errors) && obj.errors.length > 0) {
    const joined = obj.errors
      .map((item: unknown) => (typeof item === "string" ? stripErrorHtml(item) : String(item ?? "")))
      .filter((item: string) => item.length > 0)
      .join("；");
    if (joined) return joined.slice(0, 400);
  }
  if (typeof obj.error === "string" && obj.error.trim()) {
    return stripErrorHtml(obj.error).slice(0, 400);
  }
  if (typeof obj.message === "string" && obj.message.trim()) {
    return stripErrorHtml(obj.message).slice(0, 400);
  }
  return null;
}

export function siteRateLimitError(res: SiteHttpResponse): SiteError {
  const isPureLocalCooldown = Boolean(res.diag?.localCooldown && !res.diag?.isChallenge429 && !res.isChallenge);
  const localWaitMs = isPureLocalCooldown ? Math.max(0, res.rateLimitedMs ?? 0) : 0;
  const wait = res.diag?.localCooldown ? 0 : res.rateLimitedMs ?? 0;
  const serverErr = extractDiscourseError(safeJson(res.body));
  const localChallengeBackoff = res.diag?.localCooldown && res.diag.isChallenge429;
  const isChallenge429 = Boolean(localChallengeBackoff || (res.isChallenge && wait === 0 && !res.diag?.localCooldown && !serverErr));
  const reason = res.isChallenge ? "站点安全检查返回 HTTP 429" : "请求过于频繁";
  const fallback = wait > 0 ? `${reason}，请在 ${Math.ceil(wait / 1000)} 秒后再试` : `${reason}，请稍后再试`;
  const message = isChallenge429 ? "站点安全检查返回 HTTP 429，可直接重试" : serverErr || fallback;
  return new SiteError(message, {
    status: 429,
    retryAfterMs: wait,
    isChallenge429,
    isLocalCooldown: isPureLocalCooldown,
    localCooldownMs: localWaitMs,
    wasChallengedResponse: Boolean(res.isChallenge || res.diag?.isChallenge429),
  });
}

export async function getJsonOrThrow(
  url: string,
  background = false,
  extraHeaders?: Record<string, string>,
  readOwner?: string
): Promise<any> {
  const headers: Record<string, string> = { ...(extraHeaders ?? {}) };
  if (background) {
    headers["Discourse-Background"] = "true";
  } else if (Date.now() < forceNextRetryUntilMs) {
    headers["X-LinDo-Force-Retry"] = "1";
    forceNextRetryUntilMs = 0;
  }
  const res = await siteRequest(url, "GET", undefined, Object.keys(headers).length ? headers : undefined, { readOwner });
  if (res.status === 429) throw siteRateLimitError(res);
  if (res.isChallenge) {
    throw buildChallengeSiteError(res, "需要完成站点验证");
  }
  if (res.isUnauthenticated) {
    if (background) {
      throw new SiteError("", { isAuthRequired: true, status: res.status });
    }
    throw new SiteError("登录状态已过期，请重新登录", { isAuthRequired: true, status: res.status });
  }
  const data = safeJson(res.body);
  if (res.status < 200 || res.status >= 300 || !data) {
    const rawErr = extractDiscourseError(data);
    const localizedErr =
      res.status === 404 &&
      (!rawErr || /could not be found|not_found/i.test(rawErr) || data?.error_type === "not_found")
        ? "内容不存在，或当前账号暂未获得访问权限"
        : rawErr;
    throw new SiteError(localizedErr || `加载失败 (${res.status})`, { status: res.status });
  }
  return data;
}

export async function mutateJsonOrThrow(
  url: string,
  method: "POST" | "PUT" | "DELETE",
  form?: Record<string, string>,
  extraHeaders?: Record<string, string>,
  expectedSession?: ExpectedSession
): Promise<any> {
  const res = await siteRequest(url, method, form, extraHeaders, { expectedSession });
  if (res.status === 429) throw siteRateLimitError(res);
  if (res.isChallenge) {
    throw buildChallengeSiteError(res, "需要完成安全确认");
  }
  if (res.isUnauthenticated) {
    throw new SiteError("请先登录账号后再执行此操作", { isAuthRequired: true, status: res.status });
  }
  const data = safeJson(res.body);
  if (res.status < 200 || res.status >= 300) {
    throw new SiteError(extractDiscourseError(data) || `操作未成功 (${res.status})`, { status: res.status });
  }
  const error = extractDiscourseError(data);
  if (error || data?.success === false) throw new SiteError(error || "操作未成功");
  if (!url.startsWith("https://linux.do/drafts") && !url.startsWith("https://linux.do/notifications/") && !url.startsWith("https://linux.do/chat/")) {
    clearTopicDetailCache();
  }
  return data ?? {};
}

/* ==================== 1. 官方中文版块目录与权限同步引擎 (1:1 对齐 LinDoNetworkStack.kt) ==================== */


export function pausedRead(error: unknown): boolean {
  return error instanceof SiteError &&
    (error.status === 429 || error.retryReadAfterVerification || error.isAuthRequired);
}


export function rethrowDiscourseAsSiteError(err: unknown, fallback = "操作失败，请稍后重试"): never {
  if (err instanceof SiteError) throw err;
  const detail =
    err instanceof DiscourseClientError
      ? err.discourseError
      : LindoDiscourseClient.parseDiscourseError(err);
  if (detail) {
    const is429 = detail.status === 429;
    const isLocalCd = Boolean(detail.localCooldown);
    const waitMs = isLocalCd ? 0 : Math.max(0, detail.rateLimitedMs ?? 0);
    const rawIsChallenge429 = Boolean(detail.isChallenge429 || (is429 && detail.isChallenge));
    const localChallengeBackoff = isLocalCd && rawIsChallenge429;
    // Align 1:1 with `api.ts` SiteHttpResponse 429 handling: when the server supplied an explicit
    // `Retry-After` / `rateLimitedMs` wait window, treat it as a server countdown (isChallenge429=false)
    // so Desktop never misleads the user with a "去验证" button during server rate-limit cooldown.
    const isChallenge429 = Boolean(
      localChallengeBackoff || (rawIsChallenge429 && waitMs === 0 && !isLocalCd && !detail.rawError)
    );
    const isPureLocalCd = isLocalCd && !rawIsChallenge429 && !detail.isChallenge;
    const rateLimitCountdownMsg =
      is429 && !isChallenge429 && waitMs > 0 && !/\d+\s*秒/.test(detail.messageZh || "")
        ? `${rawIsChallenge429 ? "站点安全检查返回 HTTP 429" : "请求过于频繁"}，请在 ${Math.ceil(waitMs / 1000)} 秒后再试`
        : null;
    const message = isChallenge429
      ? "站点安全检查返回 HTTP 429，可直接重试"
      : rateLimitCountdownMsg || detail.messageZh || fallback;
    throw new SiteError(message, {
      status: detail.status,
      // Strict v1.1.76 invariant (M2): 429 NEVER triggers interactive /challenge verification.
      isVerification: !is429 && !isLocalCd && detail.isChallenge,
      isAuthRequired: !isLocalCd && detail.isUnauthenticated,
      isChallenge429,
      wasChallengedResponse: Boolean(detail.isChallenge || rawIsChallenge429),
      isLocalCooldown: isPureLocalCd,
      localCooldownMs: isPureLocalCd ? Math.max(0, detail.rateLimitedMs ?? 0) : 0,
      retryAfterMs: waitMs,
    });
  }
  throw err instanceof Error ? err : new SiteError(String(err || fallback));
}

