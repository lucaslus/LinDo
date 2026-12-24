// @contract
// Owned state:    none (Tauri IPC wrappers for bootstrap, files, icons, ECH, caches, drafts, uploads, updates, titlebar)
// Inputs/Events:  bootstrapApp, downloadAndOpenSiteAttachment, uploadMediaToSite, lookupUploadShortUrls, checkAppUpdateInRust
// Forbidden:      putting Discourse read/write business parsers in bootstrap
// Log tag:        [desktop.bootstrap]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/updatePrompt.test.ts

import { ForumUnread, forumTotal, isPrivateNotice, splitSessionUnread } from "./messageUnread";
import { clearTopicPositions } from "./topicResume";
import { chatFile, messageRows, optionValues, type Options } from "./communityTools";
import { siteEmojiGroup } from "./siteEmojiPacks";
import { invoke } from "@tauri-apps/api/core";
import { DiscourseClientError, LindoDiscourseClient } from "./LindoDiscourseClient";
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
} from "./types";
import { clearCookedMemoryCaches, parseInternalTopicLink } from "./cooked";
import { extractUsernameFromAvatarUrl, resolveAvatarUrl, resolveForumAssetUrl } from "./palette";
import {
  diagLog,
  formatLast10sApiTraffic,
  normalizeApiPathForDiag,
  recordApiTraffic,
  recordDiagBreadcrumb,
  registerDiagMemoryCollector,
} from "./diagnostics";
import { FORUM_CONNECTION_PENDING } from "./verificationStatus";
import { parseForumTemplates } from "./composerTemplates";
import {
  clearForumMediaBlobCache,
  getCachedUploadShortUrl,
  registerShortUrlResolver,
  rememberUploadShortUrl,
} from "./forumMedia";
import { registerCustomSiteEmojis } from "./markdownPreview";
import {
  ScreenTrackController,
  type TimingBatchPayload,
  type TimingSendOutcome,
} from "./screenTrack";
import { buildOwnerExpectedSession, extractTauriErrorMessage, getJsonOrThrow, mutateJsonOrThrow, rethrowDiscourseAsSiteError, safeJson, siteRequest, SiteError, desktopSessionUsername } from "./session/desktopSessionContext";
import { clearTopicDetailCache, clearLocalTopicHistory, clearCachedConnectReport } from "./cache/topicDetailCache";
import { resetNotificationReadState } from "./notifications/api";
import { clearBrowseTagSearchCache } from "./search/api";
import { buildChallengeSiteError, extractDiscourseError, formatHttpDiagDetail, isLocalResponse, responseEndpoint, siteRateLimitError, updateDesktopSessionContext, type ExpectedSession } from "./session/desktopSessionContext";
import { CANONICAL_NAME_BY_ID, findCategoryMeta, followFeedCursors, getCachedTopicDetail, knownBadgesCache, userAvatarMemoryCache } from "./cache/topicDetailCache";
import { clearCachedSiteCustomEmojis } from "./topics/api";
import { categoryAllowedTagCache, directoryUserSearchCache, linkPickerSearchCache, mentionUserSearchCache, clearRecentLinkTopicsCache } from "./search/api";
import { IMAGE_ATTACHMENT_EXTENSIONS, WEB_PAGE_EXTENSIONS } from "./session/desktopSessionContext";

export async function bootstrapApp(): Promise<BootstrapPayload> {
  const payload = await invoke<BootstrapPayload>("bootstrap_state");
  updateDesktopSessionContext(
    payload?.isAuthorized ? (payload.state?.currentUser?.username ?? "") : "",
    payload?.sessionGeneration,
    payload?.isAuthorized
  );
  return payload;
}


export function normalizeSiteAttachmentUrl(rawUrl: string): string | null {
  const trimmed = (rawUrl || "").trim();
  if (!trimmed) return null;
  if (
    !trimmed.startsWith("https://") &&
    !trimmed.startsWith("http://") &&
    !trimmed.startsWith("//") &&
    !trimmed.startsWith("/")
  ) {
    return null;
  }
  let parsed: URL;
  try {
    const normalized = trimmed.startsWith("//") ? `https:${trimmed}` : trimmed;
    parsed = new URL(normalized, "https://linux.do");
  } catch {
    return null;
  }
  if (parsed.protocol !== "https:" && parsed.protocol !== "http:") return null;
  if (parsed.username || parsed.password) return null;

  const host = parsed.hostname.toLowerCase().replace(/\.$/, "");
  const isLinuxDo = host === "linux.do" || host === "www.linux.do";
  const isLdstatic = host === "ldstatic.com" || host.endsWith(".ldstatic.com");
  if (!isLinuxDo && !isLdstatic) return null;

  const pathname = parsed.pathname;
  const lowerPath = pathname.toLowerCase();
  if (pathname.split("/").some((seg) => seg === "..")) return null;

  if (isLinuxDo) {
    if (lowerPath === "/uploads/lookup-urls" || lowerPath.startsWith("/uploads/lookup-urls/")) {
      return null;
    }
    const rest = lowerPath.startsWith("/uploads/short-url/")
      ? lowerPath.slice("/uploads/short-url/".length)
      : lowerPath.startsWith("/uploads/default/")
        ? lowerPath.slice("/uploads/default/".length)
        : lowerPath.startsWith("/secure-uploads/")
          ? lowerPath.slice("/secure-uploads/".length)
          : lowerPath.startsWith("/uploads/")
            ? lowerPath.slice("/uploads/".length)
            : null;
    if (!rest || !rest.replace(/^\/+|\/+$/g, "")) return null;
  } else {
    const rest = lowerPath.startsWith("/original/")
      ? lowerPath.slice("/original/".length)
      : lowerPath.startsWith("/uploads/")
        ? lowerPath.slice("/uploads/".length)
        : lowerPath.startsWith("/optimized/")
          ? lowerPath.slice("/optimized/".length)
          : null;
    if (!rest || !rest.replace(/^\/+|\/+$/g, "")) return null;
  }

  let hasDownloadFlag = false;
  parsed.searchParams.forEach((v, k) => {
    const kl = k.toLowerCase();
    const vl = v.trim().toLowerCase();
    if ((kl === "dl" || kl === "download") && (vl === "1" || vl === "true")) {
      hasDownloadFlag = true;
    }
  });

  const lastSeg = lowerPath.split("/").pop() || "";
  const dotIdx = lastSeg.lastIndexOf(".");
  const rawExt = dotIdx > 0 ? lastSeg.slice(dotIdx + 1) : "";
  const ext = /^[a-z0-9]{1,16}$/.test(rawExt) ? rawExt : "";

  if (!hasDownloadFlag) {
    if (ext) {
      if (IMAGE_ATTACHMENT_EXTENSIONS.has(ext) || WEB_PAGE_EXTENSIONS.has(ext)) {
        return null;
      }
    } else if (!lowerPath.startsWith("/uploads/short-url/")) {
      return null;
    }
  } else if (ext && WEB_PAGE_EXTENSIONS.has(ext)) {
    return null;
  }

  if (parsed.protocol === "http:") {
    parsed.protocol = "https:";
  }
  return parsed.href;
}

export function isSiteAttachmentUrl(rawUrl: string): boolean {
  return normalizeSiteAttachmentUrl(rawUrl) !== null;
}

export interface SiteAttachmentDownloadOutcome {
  ok: boolean;
  status: number;
  errorKind?: "challenge" | "cdn_challenge" | "auth_required" | "cancelled" | "not_found" | "too_large" | "invalid_url" | "error" | string | null;
  errorMessage?: string | null;
  fileName?: string | null;
  savedPath?: string | null;
  contentType?: string | null;
  bytes: number;
  opened: boolean;
}

export interface DownloadedSiteAttachment {
  fileName: string;
  savedPath: string;
  contentType: string;
  bytes: number;
  opened: boolean;
}

const inflightSiteAttachmentDownloads = new Map<string, Promise<DownloadedSiteAttachment>>();
const recentAttachmentChallengeAtByUrl = new Map<string, number>();
const ATTACHMENT_VERIFY_LOOP_GUARD_MS = 15_000;

export async function downloadAndOpenSiteAttachment(
  rawUrl: string,
  suggestedFileName?: string
): Promise<DownloadedSiteAttachment> {
  const normalizedUrl = normalizeSiteAttachmentUrl(rawUrl);
  if (!normalizedUrl) {
    throw new SiteError("不支持的社区附件链接", { status: 400 });
  }
  const existing = inflightSiteAttachmentDownloads.get(normalizedUrl);
  if (existing) return existing;

  const run = (async (): Promise<DownloadedSiteAttachment> => {
    const t0 = performance.now();
    const diagPath = normalizeApiPathForDiag(normalizedUrl);
    try {
      const payload: { url: string; suggestedFileName?: string } = { url: normalizedUrl };
      const cleanSuggested = (suggestedFileName || "").trim();
      if (cleanSuggested) payload.suggestedFileName = cleanSuggested;
      const res = await invoke<SiteAttachmentDownloadOutcome>(
        "download_and_open_site_attachment",
        payload
      );
      const ms = Math.round(performance.now() - t0);
      if (!res?.ok) {
        const kind = res?.errorKind || "error";
        const msg = res?.errorMessage || "附件下载失败，请稍后重试";
        if (kind === "cancelled") {
          throw new SiteError(msg || "已取消保存", { isCancelled: true, status: 0 });
        }
        diagLog(
          "WARN",
          kind === "auth_required" ? "AUTH" : "NETWORK",
          "AttachmentDownload",
          `GET ${diagPath} -> ${kind} (HTTP ${res?.status ?? 0}, ${ms}ms)`,
          `path: ${diagPath}\nerrorKind: ${kind}\nmessage: ${msg}`,
          { method: "GET", path: diagPath, status: res?.status ?? 0, durationMs: ms, note: msg }
        );
        if (kind === "challenge") {
          const now = Date.now();
          const prevChallengeAt = recentAttachmentChallengeAtByUrl.get(normalizedUrl) ?? 0;
          recentAttachmentChallengeAtByUrl.set(normalizedUrl, now);
          if (prevChallengeAt > 0 && now - prevChallengeAt < ATTACHMENT_VERIFY_LOOP_GUARD_MS) {
            throw new SiteError(
              "站点验证刚刚通过，但附件下载通道仍被拦截，请稍候重试或在浏览器中打开原链接下载",
              { status: res?.status || 403 }
            );
          }
          throw new SiteError(msg, { isVerification: true, status: res?.status || 403 });
        }
        if (kind === "auth_required") {
          throw new SiteError(msg, { isAuthRequired: true, status: res?.status || 401 });
        }
        throw new SiteError(msg, { status: res?.status || 0 });
      }
      recentAttachmentChallengeAtByUrl.delete(normalizedUrl);
      const fileName = String(res.fileName || "attachment");
      const savedPath = String(res.savedPath || "");
      const safeBasename = savedPath.split(/[\\/]/).filter(Boolean).pop() || fileName;
      diagLog(
        "INFO",
        "NETWORK",
        "AttachmentDownload",
        `附件已保存：${fileName} (${Math.max(1, Math.round((res.bytes || 0) / 1024))}KB, ${ms}ms)`,
        `path: ${diagPath}\nsavedFile: ${safeBasename}\nopened: false`,
        { method: "GET", path: diagPath, status: res.status || 200, durationMs: ms, note: fileName }
      );
      return {
        fileName,
        savedPath,
        contentType: String(res.contentType || ""),
        bytes: Number(res.bytes || 0),
        opened: false,
      };
    } catch (err) {
      if (err instanceof SiteError) throw err;
      const msg = extractTauriErrorMessage(err, "附件下载失败，请稍后重试");
      throw new SiteError(msg);
    }
  })();

  inflightSiteAttachmentDownloads.set(normalizedUrl, run);
  try {
    return await run;
  } finally {
    if (inflightSiteAttachmentDownloads.get(normalizedUrl) === run) {
      inflightSiteAttachmentDownloads.delete(normalizedUrl);
    }
  }
}

export async function saveBinaryFileInRust(
  fileName: string,
  dataBase64: string
): Promise<string | null> {
  const saved = await invoke<string | null>("save_binary_file", {
    fileName,
    dataBase64,
  });
  return saved ? String(saved) : null;
}

export async function printMainWebviewInRust(): Promise<void> {
  await invoke("print_main_webview");
}

export async function openInAppForumPanel(
  url: string,
  isDark: boolean,
  opts?: { compact?: boolean }
): Promise<void> {
  return invoke("open_in_app_forum_panel", {
    url,
    isDark,
    ...(opts?.compact ? { compact: true } : {}),
  });
}

export async function savePreferencesToRust(preferences: UserPreferences): Promise<void> {
  return invoke("save_preferences", { preferences });
}

export async function setDesktopAppIcon(key: string, pngBase64: string): Promise<string> {
  return invoke<string>("set_desktop_app_icon", { key, pngBase64 });
}

export async function clearNetworkMemory(): Promise<void> {
  recentAttachmentChallengeAtByUrl.clear();
  return invoke("clear_network_memory");
}

export async function getEchStatus(): Promise<EchDesktopSnapshot> {
  return invoke<EchDesktopSnapshot>("get_ech_status");
}

export async function recheckEchStatus(): Promise<EchDesktopSnapshot> {
  return invoke<EchDesktopSnapshot>("recheck_ech_status");
}

export async function scanVpnBypassClients(): Promise<VpnBypassScanReport> {
  return invoke<VpnBypassScanReport>("scan_vpn_bypass_clients");
}

export async function switchToForceDirectAndRetrySiteWindow(): Promise<EchDesktopSnapshot> {
  return invoke<EchDesktopSnapshot>("switch_to_force_direct_and_retry_site_window");
}

export async function recordReadFloorInRust(topicId: number, floor: number): Promise<void> {
  return invoke("record_read_floor", { topicId, floor });
}

export async function clearReadHistoryInRust(): Promise<void> {
  return invoke("clear_read_history");
}

export async function clearLocalCachesInRust(): Promise<ClearLocalCachesResult> {
  clearTopicDetailCache();
  clearCookedMemoryCaches();
  clearCachedConnectReport();
  userAvatarMemoryCache.clear();
  knownBadgesCache.clear();
  followFeedCursors.clear();
  clearCachedSiteCustomEmojis();
  clearRecentLinkTopicsCache();
  directoryUserSearchCache.clear();
  mentionUserSearchCache.clear();
  categoryAllowedTagCache.clear();
  linkPickerSearchCache.clear();
  const clearedBlobEntries = clearForumMediaBlobCache();

  try {
    const res = await invoke<ClearLocalCachesResult>("clear_local_caches");
    return {
      freedBytes: Number(res?.freedBytes ?? 0),
      clearedEntries: Number(res?.clearedEntries ?? 0) + clearedBlobEntries,
    };
  } catch {
    return {
      freedBytes: 0,
      clearedEntries: clearedBlobEntries,
    };
  }
}

export async function saveLocalDraftInRust(draft: LocalDraftRecord): Promise<void> {
  return invoke("save_local_draft", { draft });
}

export async function deleteLocalDraftInRust(key: string): Promise<void> {
  return invoke("delete_local_draft", { key });
}

export const MAX_PINNED_TOPICS = 20;

function sanitizePinnedText(raw: string | null | undefined, maxLen: number): string {
  if (!raw) return "";
  return raw
    .replace(/[\r\n\t]+/g, " ")
    .replace(/[\x00-\x1F\x7F]/g, "")
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, maxLen);
}

export function normalizePinnedTopicList(raw: PinnedTopicRecord[]): PinnedTopicRecord[] {
  const seen = new Set<number>();
  const out: PinnedTopicRecord[] = [];
  for (const item of raw) {
    const topicId = Math.floor(Number(item?.topicId || 0));
    if (!Number.isFinite(topicId) || topicId <= 0 || seen.has(topicId)) continue;
    seen.add(topicId);
    const title = sanitizePinnedText(item.title, 180) || `话题 #${topicId}`;
    const slug = sanitizePinnedText(item.slug, 160);
    const categoryName = sanitizePinnedText(item.categoryName, 64);
    const categoryColorHex = sanitizePinnedText(item.categoryColorHex, 16);
    const categoryRestricted = Boolean(item.categoryRestricted);
    const authorUsername = sanitizePinnedText(item.authorUsername, 64);
    const authorAvatarTemplate = sanitizePinnedText(item.authorAvatarTemplate, 300);
    const opVerified = Boolean(item.opVerified && authorUsername);
    const tags: string[] = [];
    if (Array.isArray(item.tags)) {
      const seenTags = new Set<string>();
      for (const rawTag of item.tags) {
        const cleanTag = sanitizePinnedText(rawTag, 36);
        if (!cleanTag) continue;
        const lower = cleanTag.toLowerCase();
        if (seenTags.has(lower)) continue;
        seenTags.add(lower);
        tags.push(cleanTag);
        if (tags.length >= 5) break;
      }
    }
    const pinnedAt = Math.max(0, Math.floor(Number(item.pinnedAt || 0)));
    out.push({
      topicId,
      title,
      ...(slug ? { slug } : {}),
      ...(categoryName ? { categoryName } : {}),
      ...(categoryColorHex ? { categoryColorHex } : {}),
      ...(categoryRestricted ? { categoryRestricted: true } : {}),
      ...(tags.length > 0 ? { tags } : {}),
      ...(authorUsername ? { authorUsername } : {}),
      ...(authorAvatarTemplate ? { authorAvatarTemplate } : {}),
      ...(opVerified ? { opVerified: true } : {}),
      pinnedAt,
    });
    if (out.length >= MAX_PINNED_TOPICS) break;
  }
  return out;
}

export function parsePinnedTopicInput(raw: string): { topicId: number; slug?: string } | null {
  const trimmed = (raw || "").trim();
  if (!trimmed) return null;
  const idMatch = trimmed.match(/^#?(\d{1,12})$/);
  if (idMatch) {
    const topicId = Number(idMatch[1]);
    return Number.isSafeInteger(topicId) && topicId > 0 ? { topicId } : null;
  }
  const internal = parseInternalTopicLink(trimmed);
  if (internal && internal.topicId > 0) {
    let slug: string | undefined;
    try {
      const normalized = trimmed.startsWith("//") ? `https:${trimmed}` : trimmed;
      const u = new URL(normalized, "https://linux.do");
      const m = u.pathname.match(/^\/t\/([^/]+)\/\d+/i);
      if (m && m[1] && m[1].toLowerCase() !== "topic") {
        slug = decodeURIComponent(m[1]);
      }
    } catch {
      // ignore slug decode errors
    }
    return { topicId: internal.topicId, slug };
  }
  return null;
}

export async function savePinnedTopicsInRust(topics: PinnedTopicRecord[]): Promise<void> {
  await invoke("save_pinned_topics", { topics: normalizePinnedTopicList(topics) });
}

export interface PinnedTopicOpMetadata {
  topicId: number;
  title?: string;
  categoryId?: number;
  categoryName?: string;
  categoryColorHex?: string;
  tags?: string[];
  opUsername: string;
  opAvatarTemplate: string;
}

/**
 * Lightweight background lookup (`Discourse-Background: true`, `track_visit` omitted)
 * that resolves the authoritative Original Poster (`details.created_by` or `#1`) for
 * a legacy/unverified pinned topic so previously corrupted mid-thread commenter avatars
 * self-heal silently without triggering foreground Cloudflare verification.
 */
export async function fetchPinnedTopicOpMetadata(
  topicId: number
): Promise<PinnedTopicOpMetadata | null> {
  if (!(topicId > 0)) return null;
  const cached = getCachedTopicDetail(topicId);
  if (cached?.opUsername && cached?.opAvatarTemplate) {
    return {
      topicId,
      title: cached.title || undefined,
      categoryId: cached.categoryId,
      categoryName: cached.categoryName,
      categoryColorHex: cached.categoryColorHex,
      tags: cached.tags,
      opUsername: cached.opUsername,
      opAvatarTemplate: cached.opAvatarTemplate,
    };
  }
  try {
    const data = await LindoDiscourseClient.fetchTopicDetail({
      topicId,
      background: true,
      trackVisit: false,
      retryTransientWithoutTrack: false,
    });
    const createdByObj = (data.createdBy as Record<string, unknown> | null) ?? null;
    const rawPosts = Array.isArray(data.posts) ? (data.posts as Array<Record<string, unknown>>) : [];
    const opPost =
      rawPosts.find((p) => Number(p?.postNumber) === 1) ??
      rawPosts.find((p) => Boolean(p?.topicOwner));
    const opUsername = String(createdByObj?.username || opPost?.username || "").trim();
    const opAvatarTemplate = String(
      createdByObj?.avatarTemplate || opPost?.avatarTemplate || ""
    ).trim();
    if (!opUsername) return null;
    const catId = data.categoryId != null ? Number(data.categoryId) : undefined;
    const catMeta = findCategoryMeta(catId);
    const tags: string[] = Array.isArray(data.tags)
      ? data.tags.map((tg) => String(tg || "")).filter(Boolean).slice(0, 5)
      : [];
    return {
      topicId,
      title: String(data.title || "").trim() || undefined,
      categoryId: catId,
      categoryName:
        catMeta?.displayName || (catId ? CANONICAL_NAME_BY_ID.get(catId) : undefined),
      categoryColorHex: catMeta?.colorHex,
      tags: tags.length > 0 ? tags : undefined,
      opUsername,
      opAvatarTemplate,
    };
  } catch {
    return null;
  }
}

export async function setChatBadgeInRust(chatOwner: string, chatCount: number): Promise<void> {
  return invoke("set_unread_badge", { chatOwner, chatCount: Math.min(100, chatCount) });
}

export async function setUnreadBadgeInRust(count: number): Promise<void> {
  return invoke("set_unread_badge", { count });
}

export interface ClipboardMediaItem {
  filename: string;
  mime: string;
  dataBase64: string;
}

export interface ClipboardMediaResult {
  source: "none" | "file-url" | "image-data" | string;
  items: ClipboardMediaItem[];
}

export async function readClipboardMediaInRust(
  onlyFileUrls = false
): Promise<ClipboardMediaResult> {
  try {
    return await invoke<ClipboardMediaResult>("read_clipboard_media", { onlyFileUrls });
  } catch {
    return { source: "none", items: [] };
  }
}

export async function readDroppedFilesInRust(paths: string[]): Promise<ClipboardMediaItem[]> {
  if (!paths.length) return [];
  try {
    return await invoke<ClipboardMediaItem[]>("read_dropped_files", { paths });
  } catch {
    return [];
  }
}

export async function cancelSiteUploadInRust(uploadId: string): Promise<void> {
  if (!uploadId) return;
  await invoke("cancel_site_upload", { uploadId }).catch(() => {});
}

export async function uploadMediaToSite(
  filename: string,
  mime: string,
  dataBase64: string,
  expectedSession?: ExpectedSession,
  uploadType?: string,
  uploadId?: string
): Promise<{ uploadId?: number; shortUrl: string; url: string; width: number; height: number; originalFilename: string }> {
  const t0 = performance.now();
  const approxBytes = Math.floor((dataBase64.length * 3) / 4);
  const res = await invoke<SiteHttpResponse>("site_upload", {
    filename,
    mime,
    dataBase64,
    ...(expectedSession && { expectedSession }),
    ...(uploadType && { uploadType }),
    ...(uploadId && { uploadId }),
  }).catch(err => {
    if (err === FORUM_CONNECTION_PENDING) throw new SiteError(FORUM_CONNECTION_PENDING);
    throw typeof err === "string" ? new SiteError(err) : err;
  });
  const durationMs = Math.round(performance.now() - t0);
  const parsed = safeJson(res.body);
  const endpoint = responseEndpoint("POST", "/uploads.json", res);
  const local = isLocalResponse(res);
  const failed = res.isChallenge || res.isUnauthenticated || res.status < 200 || res.status >= 300 || !parsed;
  if (!local) recordApiTraffic(endpoint.method, endpoint.path, res.status, durationMs, "fg", Boolean(res.isChallenge));
  const details = [`sizeBytesApprox=${approxBytes}`];
  if (failed) {
    details.push(formatHttpDiagDetail("/uploads.json", "POST", res, durationMs, "fg", false));
    const trail = formatLast10sApiTraffic();
    if (trail) details.push(`last10s_requests: ${trail}`);
  }
  diagLog(
    failed ? "WARN" : "INFO",
    res.isUnauthenticated ? "AUTH" : "NETWORK",
    "Upload",
    `${endpoint.method} ${endpoint.path} -> ${local ? "本地暂停" : `HTTP ${res.status}`} (${durationMs}ms)`,
    details.join("\n"),
    { ...endpoint, status: local ? undefined : res.status, durationMs }
  );
  if (res.status === 429) throw siteRateLimitError(res);
  if (res.isChallenge) throw buildChallengeSiteError(res, "需要完成安全确认");
  if (res.isUnauthenticated) {
    throw new SiteError("请先登录账号", { isAuthRequired: true, status: res.status });
  }
  if (res.status < 200 || res.status >= 300 || !parsed) {
    const serverReason = extractDiscourseError(parsed);
    const errMsg =
      serverReason ||
      (res.status === 413
        ? "文件过大，超出社区上传大小限制（HTTP 413），请压缩或更换较小的文件"
        : res.status === 415
          ? "不支持该文件格式（HTTP 415），请更换社区允许的图片或附件类型"
          : `文件上传失败 (HTTP ${res.status})`);
    throw new SiteError(errMsg, { status: res.status });
  }
  const shortUrl = String(parsed.short_url || parsed.url || "");
  const shortPath = typeof parsed.short_path === "string" ? parsed.short_path.trim() : "";
  const rawUrl = typeof parsed.url === "string" ? parsed.url.trim() : "";
  const url =
    rawUrl && !/^upload:\/\//i.test(rawUrl)
      ? rawUrl
      : shortPath.startsWith("/")
        ? shortPath
        : /^upload:\/\//i.test(shortUrl)
          ? "/uploads/short-url/" + shortUrl.slice("upload://".length).replace(/^\/+/, "")
          : rawUrl || shortUrl;
  if (shortUrl.startsWith("upload://") && url && !url.includes("/uploads/short-url/")) {
    rememberUploadShortUrl(shortUrl, url);
  }
  return {
    uploadId: parsed.id,
    shortUrl,
    url,
    width: Number(parsed.width || 0),
    height: Number(parsed.height || 0),
    originalFilename: String(parsed.original_filename || filename),
  };
}

const inflightShortUrlLookups = new Map<string, Promise<string | null>>();

/**
 * Resolves Discourse `upload://<hash>.<ext>` short URLs into canonical CDN / image URLs via official
 * `POST https://linux.do/uploads/lookup-urls`, avoiding cross-origin 302 CORS errors on `/uploads/short-url/...`.
 */
export async function lookupUploadShortUrls(
  shortUrls: string[]
): Promise<Record<string, string>> {
  const resolved: Record<string, string> = {};
  const uniqueMissing: string[] = [];
  const pendingPromises: Array<Promise<void>> = [];

  for (const raw of shortUrls) {
    const key = (raw || "").trim();
    if (!key.startsWith("upload://")) continue;
    const cached = getCachedUploadShortUrl(key);
    if (cached) {
      resolved[key] = cached;
      continue;
    }
    const existing = inflightShortUrlLookups.get(key);
    if (existing) {
      pendingPromises.push(
        existing.then((url) => {
          if (url) resolved[key] = url;
        })
      );
      continue;
    }
    if (!uniqueMissing.includes(key)) {
      uniqueMissing.push(key);
    }
  }

  if (uniqueMissing.length > 0) {
    const batch = uniqueMissing.slice(0, 50);
    const batchPromise = (async (): Promise<Record<string, string>> => {
      try {
        const res = await LindoDiscourseClient.fetchUploadShortUrls(batch);
        const found: Record<string, string> = {};
        for (const [sUrl, target] of Object.entries(res?.resolved ?? {})) {
          const fullUrl = resolveForumAssetUrl(String(target || ""));
          if (sUrl.startsWith("upload://") && fullUrl) {
            rememberUploadShortUrl(sUrl, fullUrl);
            found[sUrl] = fullUrl;
          }
        }
        return found;
      } catch {
        return {};
      }
    })();

    for (const key of batch) {
      const itemPromise = batchPromise
        .then((map) => map[key] ?? null)
        .finally(() => {
          if (inflightShortUrlLookups.get(key) === itemPromise) {
            inflightShortUrlLookups.delete(key);
          }
        });
      inflightShortUrlLookups.set(key, itemPromise);
    }

    const batchFound = await batchPromise;
    Object.assign(resolved, batchFound);
  }

  if (pendingPromises.length > 0) {
    await Promise.all(pendingPromises);
  }
  return resolved;
}

registerShortUrlResolver(lookupUploadShortUrls);


export async function checkAppUpdateInRust(): Promise<DesktopUpdateInfo> {
  return invoke<DesktopUpdateInfo>("check_app_update");
}

export async function checkBetaAppUpdateInRust(): Promise<DesktopUpdateInfo> {
  return invoke<DesktopUpdateInfo>("check_beta_app_update");
}

export async function downloadAndInstallUpdateInRust(
  info: DesktopUpdateInfo,
  channel: "stable" | "beta" = "stable"
): Promise<string> {
  return invoke<string>(
    "download_and_install_update",
    channel === "beta"
      ? { expectedVersion: info.latestVersion, channel: "beta" }
      : { expectedVersion: info.latestVersion }
  );
}

export async function requestUserArchive(): Promise<void> {
  try {
    await LindoDiscourseClient.requestUserArchive();
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "导出申请未成功");
  }
}

/**
 * Surgical window drag handler ONLY for narrow top header strips (`<=52px`).
 * Never uses `-webkit-app-region: drag` and only initiates native window drag after `>= 5px` intentional pointer movement,
 * so screenshot overlays (`⌘⇧4` / Snipaste / Shottr / WeChat / Feishu) and clicks/drags across the app are NEVER interrupted!
 */
export function handleTitlebarMouseDown(e: React.MouseEvent): void {
  if (e.button !== 0) return;
  const target = e.target as HTMLElement | null;
  if (!target) return;
  if (
    target.closest(
      "button, a, input, textarea, select, [role='button'], .lindo-no-drag, .lindo-selectable, .lindo-cooked"
    )
  ) {
    return;
  }
  if (e.detail === 2) {
    getCurrentWindow().toggleMaximize().catch(() => {});
    return;
  }
  const startX = e.screenX;
  const startY = e.screenY;
  let started = false;

  const cleanup = () => {
    window.removeEventListener("mousemove", onMove, true);
    window.removeEventListener("mouseup", cleanup, true);
    window.removeEventListener("blur", cleanup, true);
  };

  const onMove = (ev: MouseEvent) => {
    if (started) return;
    if ((ev.buttons & 1) === 0) {
      cleanup();
      return;
    }
    const dx = ev.screenX - startX;
    const dy = ev.screenY - startY;
    if (dx * dx + dy * dy >= 25) {
      started = true;
      cleanup();
      getCurrentWindow().startDragging().catch(() => {});
    }
  };

  window.addEventListener("mousemove", onMove, true);
  window.addEventListener("mouseup", cleanup, true);
  window.addEventListener("blur", cleanup, true);
}
