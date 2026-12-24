// @contract
// Owned state:    shortNotifCache, notificationOwner, notifCacheEpoch, pending mark-read state
// Inputs/Events:  fetchNotificationsPage, drainPendingMarkReads, markAllNotificationsRead, markSingleNotificationRead
// Forbidden:      importing UI components
// Log tag:        [desktop.notifications]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/notificationUnreadSync.test.ts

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
import { buildOwnerExpectedSession, getJsonOrThrow, mutateJsonOrThrow, rethrowDiscourseAsSiteError, safeJson, siteRequest, SiteError, desktopSessionUsername } from "../session/desktopSessionContext";
import { findCategoryMeta } from "../cache/topicDetailCache";
import { bumpRecoveryEpoch, forceNextRetryUntilMs, inflightGetRequests } from "../session/desktopSessionContext";
import { MAX_USER_AVATAR_MEMORY_CACHE, setBoundedMapEntry, SHORT_LIST_CACHE_TTL_MS, userAvatarMemoryCache } from "../cache/topicDetailCache";
import { cardReads, forum, publishForumBadges } from "../topics/api";
import { resetForumUnread } from "../topics/api";

let shortNotifCache: (NotificationPageResult & { ts: number; headSize: number }) | null = null;
let notifCacheEpoch = 0;
let markAllNotificationsVersion = 0;

const MAX_TRACKED_NOTIF_IDS = 1000;
const MAX_PENDING_MARK_READ_IDS = 500;
const POST_FLOOR_READABLE_NOTIF_TYPES = new Set([1, 2, 3, 6, 7, 9, 15, 17, 36, 37, 38, 801, 802]);
let notificationOwner = "";

function isNotifAutoReadableByTopicFloor(item: NotificationItem): boolean {
  return (
    Boolean(item.topicId && item.topicId > 0) &&
    Boolean(item.postNumber && item.postNumber > 0) &&
    !item.isConsolidatedReplies &&
    (item.count ?? 0) <= 1 &&
    POST_FLOOR_READABLE_NOTIF_TYPES.has(item.notificationType)
  );
}
const locallyReadNotifIds = new Set<number>();
export const pendingMarkReadNotifIds = new Set<number>();
export const confirmedTopicReadFloors = new Map<number, number>();
let inFlightMarkReadDrain: Promise<void> | null = null;

function addBoundedSetId(set: Set<number>, id: number, maxEntries: number): boolean {
  if (id <= 0) return false;
  if (set.has(id)) return false;
  set.add(id);
  while (set.size > maxEntries) {
    const oldest = set.values().next().value;
    if (oldest === undefined) break;
    set.delete(oldest);
  }
  return true;
}

export function ensureNotificationOwner(username?: string | null): void {
  const clean = String(username || "").trim().toLowerCase();
  if (!clean) return;
  if (notificationOwner && notificationOwner !== clean) {
    resetForumUnread();
    locallyReadNotifIds.clear();
    pendingMarkReadNotifIds.clear();
    confirmedTopicReadFloors.clear();
    invalidateNotificationShortCache();
  }
  notificationOwner = clean;
}

export function resetNotificationReadState(): void {
  bumpRecoveryEpoch();
  inflightGetRequests.clear();
  LindoDiscourseClient.clearInflightReads();
  cardReads.clear();
  notificationOwner = "";
  resetForumUnread();
  publishForumBadges("reset", false);
  locallyReadNotifIds.clear();
  pendingMarkReadNotifIds.clear();
  confirmedTopicReadFloors.clear();
  invalidateNotificationShortCache();
}

export function invalidateNotificationShortCache(): void {
  notifCacheEpoch += 1;
  shortNotifCache = null;
  LindoDiscourseClient.clearInflightReadsForOp("fetch_notifications_page");
  for (const key of inflightGetRequests.keys()) {
    if (key.endsWith(":https://linux.do/notifications.json?limit=60&silent=true")) {
      inflightGetRequests.delete(key);
    }
  }
}

export { resolveAuthoritativeUnreadCount } from "../messageUnread";

export function overlayNotificationsWithLocalState(items: NotificationItem[]): NotificationItem[] {
  if (items.length === 0) return items;
  return items.map((item) => {
    if (item.read) {
      pendingMarkReadNotifIds.delete(item.id);
      return item;
    }
    const readLocally = locallyReadNotifIds.has(item.id);
    const confirmedFloor = item.topicId && item.topicId > 0
      ? confirmedTopicReadFloors.get(item.topicId) ?? 0
      : 0;
    const readByTopicFloor =
      isNotifAutoReadableByTopicFloor(item) &&
      confirmedFloor >= (item.postNumber ?? 0);
    if (readLocally || readByTopicFloor) {
      addBoundedSetId(locallyReadNotifIds, item.id, MAX_TRACKED_NOTIF_IDS);
      if (readByTopicFloor) {
        addBoundedSetId(pendingMarkReadNotifIds, item.id, MAX_PENDING_MARK_READ_IDS);
      }
      return { ...item, read: true };
    }
    return item;
  });
}

function applySingleNotifReadLocally(notificationId: number, clicked?: NotificationItem): void {
  const addedToLedger = addBoundedSetId(locallyReadNotifIds, notificationId, MAX_TRACKED_NOTIF_IDS);
  addBoundedSetId(pendingMarkReadNotifIds, notificationId, MAX_PENDING_MARK_READ_IDS);
  let transitioned = false;
  if (shortNotifCache) {
    shortNotifCache = {
      ...shortNotifCache,
      items: shortNotifCache.items.map((item) => {
        if (item.id === notificationId && !item.read) {
          transitioned = true;
          return { ...item, read: true };
        }
        return item;
      }),
    };
  }
  if (transitioned && shortNotifCache) {
    forum.list(shortNotifCache.items, forumTotal(forum.badges) - 1);
    publishForumBadges("read");
  } else if (addedToLedger && clicked && !clicked.read && !isPrivateNotice(clicked)) {
    // The first page may have expired while the row was still on screen.
    forum.readNotification();
    publishForumBadges("read");
  }
}

export function hasLocalNotificationRead(id: number): boolean {
  return locallyReadNotifIds.has(id);
}

export function recordConfirmedTopicFloorForNotifications(topicId: number, floor: number): number {
  if (topicId <= 0 || floor <= 0) return 0;
  const prev = confirmedTopicReadFloors.get(topicId) ?? 0;
  const updatedFloor = Math.max(prev, floor);
  if (updatedFloor > prev) {
    confirmedTopicReadFloors.delete(topicId);
    confirmedTopicReadFloors.set(topicId, updatedFloor);
    while (confirmedTopicReadFloors.size > 1500) {
      const oldest = confirmedTopicReadFloors.keys().next().value;
      if (oldest === undefined) break;
      confirmedTopicReadFloors.delete(oldest);
    }
  }
  const before = forum.badges;
  forum.readThrough(topicId, updatedFloor);
  if (!shortNotifCache || shortNotifCache.items.length === 0) {
    if (before !== forum.badges) publishForumBadges("pm-read");
    return 0;
  }
  let newlyMarked = 0;
  shortNotifCache = {
    ...shortNotifCache,
    items: shortNotifCache.items.map((item) => {
      if (
        !item.read &&
        isNotifAutoReadableByTopicFloor(item) &&
        item.topicId === topicId &&
        updatedFloor >= (item.postNumber ?? 0)
      ) {
        newlyMarked += 1;
        addBoundedSetId(locallyReadNotifIds, item.id, MAX_TRACKED_NOTIF_IDS);
        addBoundedSetId(pendingMarkReadNotifIds, item.id, MAX_PENDING_MARK_READ_IDS);
        return { ...item, read: true };
      }
      return item;
    }),
  };
  if (newlyMarked > 0) {
    forum.list(shortNotifCache.items, forumTotal(before) - newlyMarked);
    void drainPendingMarkReads();
  }
  if (before !== forum.badges) publishForumBadges("floor");
  return newlyMarked;
}

export function getShortCachedUnreadCount(): number | null {
  if (!shortNotifCache) return null;
  return shortNotifCache.items.filter((x) => !x.read && !isPrivateNotice(x)).length;
}


const CONSOLIDATED_COUNT_RE =
  /^(\d+)\s*(?:个|条|位|次)?\s*(?:新)?(?:回复|消息|用户|人|发言|赞|replies|users|messages|notifications).*$/i;

const DOTTED_I18N_KEY_RE = /^[a-z0-9_]+(?:\.[a-z0-9_]+)+$/i;

export function translateNotificationCustomMessage(rawMessage?: string | null): string {
  const msg = String(rawMessage || "").trim();
  if (!msg) return "";
  if (!DOTTED_I18N_KEY_RE.test(msg)) return msg;
  const lower = msg.toLowerCase();
  if (lower.includes("solved") || lower.includes("accepted_notification")) {
    return "采纳了你的回答为解决方案";
  }
  if (lower.includes("assign")) {
    return "指派了话题给你";
  }
  if (lower.includes("follow")) {
    return "关注了你";
  }
  if (lower.includes("vote")) {
    return "投票额度已归还";
  }
  if (lower.includes("approval") || lower.includes("approved")) {
    return "你的帖子已通过审核";
  }
  if (lower.includes("policy")) {
    return "提醒你确认政策条款";
  }
  if (lower.includes("lottery") || lower.includes("raffle")) {
    return "抽奖结果通知";
  }
  // Unknown raw dotted i18n key: omit rather than leaking bare English identifier into title/UI.
  return "";
}

export function formatNotificationGroupSummary(
  notificationType: number,
  rawGroupName?: string | null,
  count = 0
): string {
  const g = String(rawGroupName || "").trim();
  if (!g) return "";
  switch (notificationType) {
    case 22:
      return `已通过加入群组「${g}」的申请`;
    case 23:
      return count > 1
        ? `收到 ${count} 条加入群组「${g}」的申请`
        : `收到加入群组「${g}」的申请`;
    case 15:
      return `提及了群组 @${g}`;
    case 16:
      return count > 0 ? `群组「${g}」有 ${count} 条新消息` : `群组「${g}」新消息`;
    default:
      return count > 0 ? `群组「${g}」(${count} 条消息)` : `群组「${g}」`;
  }
}

export interface NotificationPageResult {
  items: NotificationItem[];
  nextPageUrl: string | null;
}

export function normalizeNotificationsLoadMoreUrl(raw: unknown): string | null {
  if (typeof raw !== "string") return null;
  const trimmed = raw.trim();
  if (!trimmed) return null;
  const withoutFragment = trimmed.split("#")[0].trim();
  const lower = withoutFragment.toLowerCase();
  let relPath: string;
  if (lower.startsWith("https://linux.do/")) {
    relPath = withoutFragment.slice("https://linux.do".length);
  } else if (withoutFragment.startsWith("/") && !withoutFragment.startsWith("//")) {
    relPath = withoutFragment;
  } else {
    return null;
  }
  const queryIdx = relPath.indexOf("?");
  if (queryIdx < 0) return null;
  const path = relPath.slice(0, queryIdx);
  const query = relPath.slice(queryIdx + 1).trim();
  if (!query) return null;
  if (path !== "/notifications" && path !== "/notifications.json") return null;
  return `https://linux.do/notifications.json?${query}`;
}


export async function fetchNotificationsPage(
  nextPageUrl: string | null = null,
  forceRefresh = false,
  backgroundCheck?: () => boolean
): Promise<NotificationPageResult> {
  const isFirstPage = !nextPageUrl;
  if (
    isFirstPage &&
    !forceRefresh &&
    Date.now() >= forceNextRetryUntilMs &&
    shortNotifCache &&
    Date.now() - shortNotifCache.ts <= SHORT_LIST_CACHE_TTL_MS
  ) {
    return {
      // Cached read flags already include optimistic reads. Only the server
      // response may acknowledge them and remove a pending receipt.
      items: shortNotifCache.items,
      nextPageUrl: shortNotifCache.nextPageUrl,
    };
  }
  const requestUrl = isFirstPage
    ? "https://linux.do/notifications.json?limit=60&silent=true"
    : normalizeNotificationsLoadMoreUrl(nextPageUrl);
  if (!requestUrl) {
    throw new Error("无效的通知分页链接");
  }
  const requestEpoch = notifCacheEpoch;
  const requestOwner = forum;
  const version = forum.pageVersion;
  const readAllAtDispatch = markAllNotificationsVersion;
  let data: Awaited<ReturnType<typeof LindoDiscourseClient.fetchNotificationsPage>>;
  try {
    data = await LindoDiscourseClient.fetchNotificationsPage({
      nextPageUrl: isFirstPage ? null : requestUrl,
      background: Boolean(backgroundCheck),
    });
  } catch (err) {
    if (backgroundCheck && err instanceof DiscourseClientError && err.discourseError.code === "invalid_payload") {
      throw new Error("Invalid notification list");
    }
    rethrowDiscourseAsSiteError(err, "加载消息通知失败");
  }
  if (requestOwner !== forum || requestEpoch !== notifCacheEpoch ||
      (backgroundCheck && (!backgroundCheck() || version !== forum.pageVersion))) {
    return { items: shortNotifCache?.items ?? [], nextPageUrl: shortNotifCache?.nextPageUrl ?? null };
  }
  const resolvedNextUrl = data?.nextPageUrl && data.nextPageUrl !== requestUrl ? data.nextPageUrl : null;

  for (const w of data?.avatarWarmups ?? []) {
    if (w?.username && w?.avatarTemplate) {
      setBoundedMapEntry(
        userAvatarMemoryCache,
        String(w.username).toLowerCase(),
        String(w.avatarTemplate),
        MAX_USER_AVATAR_MEMORY_CACHE
      );
    }
  }

  const parsed: NotificationItem[] = (data?.items ?? []).map((n: any) => {
    const primaryActor = n?.primaryActor ? String(n.primaryActor) : "";
    const actorUsername = n?.actorUsername ? String(n.actorUsername) : "系统";
    const actorAvatarTemplate =
      (n?.actorAvatarTemplate ? String(n.actorAvatarTemplate) : "") ||
      (primaryActor ? userAvatarMemoryCache.get(primaryActor.toLowerCase()) || "" : "") ||
      undefined;
    const countNum = Number(n?.count || 0);
    return {
      id: Number(n.id),
      notificationType: Number(n.notificationType || 0),
      isPrivateMessage: Boolean(n.isPrivateMessage),
      read: Boolean(n.read),
      createdAt: String(n.createdAt || ""),
      topicId: n.topicId != null ? Number(n.topicId) : undefined,
      postNumber: Number(n.postNumber || 1),
      originalPostId: n.originalPostId != null ? Number(n.originalPostId) : undefined,
      slug: n.slug ? String(n.slug) : undefined,
      title: String(n.title || ""),
      actorUsername,
      actorAvatarTemplate,
      excerpt: n.excerpt ? String(n.excerpt) : undefined,
      count: countNum > 0 ? countNum : undefined,
      reactionIcon: n.reactionIcon ? String(n.reactionIcon) : undefined,
      isConsolidatedReplies: Boolean(n.isConsolidatedReplies),
      badgeId: n.badgeId != null ? Number(n.badgeId) : undefined,
      badgeName: n.badgeName ? String(n.badgeName) : undefined,
      chatChannelId: n.chatChannelId != null ? Number(n.chatChannelId) : undefined,
      chatChannelTitle: n.chatChannelTitle ? String(n.chatChannelTitle) : undefined,
      groupName: n.groupName ? String(n.groupName) : undefined,
      customActionLabel: n.customActionLabel ? String(n.customActionLabel) : undefined,
    };
  });

  // A historical page already in flight when mark-all succeeded is read too.
  const overlayed = !isFirstPage && readAllAtDispatch !== markAllNotificationsVersion
    ? parsed.map(item => ({ ...item, read: true }))
    : overlayNotificationsWithLocalState(parsed);

  const page = { items: overlayed, nextPageUrl: resolvedNextUrl };
  const cached = shortNotifCache;
  if (isFirstPage) {
    const anchor = cached && resolvedNextUrl && overlayed.length && cached.items.length > cached.headSize
      ? cached.items.findIndex(item => item.id === overlayed[overlayed.length - 1].id)
      : -1;
    if (cached && anchor >= 0 && anchor < cached.items.length - 1) {
      const ids = new Set(overlayed.map(item => item.id));
      page.items = [...overlayed, ...cached.items.slice(anchor + 1).filter(item => !ids.has(item.id))];
      page.nextPageUrl = cached.nextPageUrl;
    }
    shortNotifCache = { ...page, ts: Date.now(), headSize: overlayed.length };
  } else if (cached && cached.nextPageUrl === requestUrl) {
    const seen = new Set(cached.items.map(item => item.id));
    const items = cached.items.slice();
    for (const item of overlayed) {
      if (seen.has(item.id)) continue;
      seen.add(item.id);
      items.push(item);
    }
    shortNotifCache = { ...cached, items, nextPageUrl: items.length > cached.items.length ? resolvedNextUrl : null };
  } else return page;
  forum.list(shortNotifCache.items, forumTotal(forum.badges));
  if (!backgroundCheck) publishForumBadges(isFirstPage ? "list" : "older");
  if (pendingMarkReadNotifIds.size > 0) void drainPendingMarkReads();
  return page;
}

export async function fetchNotifications(
  nextPageUrl: string | null = null,
  forceRefresh = false
): Promise<NotificationItem[]> {
  const page = await fetchNotificationsPage(nextPageUrl, forceRefresh);
  return page.items;
}

function isPermanentPerItemNotificationReadError(res: {
  status: number;
  isChallenge: boolean;
  isUnauthenticated: boolean;
}): boolean {
  return (
    !res.isChallenge &&
    !res.isUnauthenticated &&
    (res.status === 400 || res.status === 404 || res.status === 410 || res.status === 422)
  );
}

export async function drainPendingMarkReads(): Promise<void> {
  const owner = forum;
  if (inFlightMarkReadDrain) {
    await inFlightMarkReadDrain;
  }
  if (inFlightMarkReadDrain || pendingMarkReadNotifIds.size === 0) return;

  const task = (async () => {
    const snapshot = Array.from(pendingMarkReadNotifIds);
    for (const id of snapshot) {
      if (owner !== forum) return;
      if (!pendingMarkReadNotifIds.has(id)) continue;
      if (!Number.isInteger(id) || id <= 0) {
        pendingMarkReadNotifIds.delete(id);
        continue;
      }
      try {
        await LindoDiscourseClient.markNotificationsRead({ notificationId: id, background: true });
        if (owner !== forum) return;
        pendingMarkReadNotifIds.delete(id);
      } catch (err) {
        if (owner !== forum) return;
        if (err instanceof DiscourseClientError && isPermanentPerItemNotificationReadError(err)) {
          pendingMarkReadNotifIds.delete(id);
          continue;
        }
        break;
      }
    }
  })().finally(() => {
    if (inFlightMarkReadDrain === task) {
      inFlightMarkReadDrain = null;
    }
  });
  inFlightMarkReadDrain = task;
  await task;
}

export async function markAllNotificationsRead(): Promise<void> {
  const owner = forum;
  try {
    await LindoDiscourseClient.markNotificationsRead({ background: false });
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "标记全部已读失败");
  }
  if (owner !== forum) return;
  markAllNotificationsVersion++;
  if (shortNotifCache) {
    for (const item of shortNotifCache.items) {
      addBoundedSetId(locallyReadNotifIds, item.id, MAX_TRACKED_NOTIF_IDS);
    }
    shortNotifCache = {
      ...shortNotifCache,
      ts: Date.now(),
      items: shortNotifCache.items.map((x) => ({ ...x, read: true })),
    };
  }
  pendingMarkReadNotifIds.clear();
  forum.markNotificationsRead();
  publishForumBadges("all-read");
}

export async function markSingleNotificationRead(id: number, clicked?: NotificationItem): Promise<void> {
  if (!Number.isInteger(id) || id <= 0) return;
  const owner = forum;
  applySingleNotifReadLocally(id, clicked);
  try {
    await LindoDiscourseClient.markNotificationsRead({ notificationId: id, background: true });
    if (owner !== forum) return;
    pendingMarkReadNotifIds.delete(id);
  } catch (err) {
    if (owner !== forum) return;
    if (err instanceof DiscourseClientError && isPermanentPerItemNotificationReadError(err)) {
      pendingMarkReadNotifIds.delete(id);
    }
    // keep id in pendingMarkReadNotifIds so drainPendingMarkReads retries after recovery
  }
}

/* ==================== 6. 全站搜索、快速引用搜索与 @提及联想 ==================== */

