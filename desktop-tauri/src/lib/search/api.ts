// @contract
// Owned state:    directory/mention/tag/link-picker bounded search caches & in-flight deduplicators
// Inputs/Events:  searchCommunity, searchDirectoryUsers, searchUsersForMention, fetchCategoryAllowedTags, searchBrowseTags
// Forbidden:      triggering foreground Cloudflare verification for background autocomplete
// Log tag:        [desktop.search]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/tagBrowsingUx.test.ts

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
import { buildOwnerExpectedSession, getJsonOrThrow, mutateJsonOrThrow, rethrowDiscourseAsSiteError, safeJson, siteRequest, SiteError } from "../session/desktopSessionContext";
import { findCategoryMeta, getCachedCategories, getSiteCanCreateTag } from "../cache/topicDetailCache";
import { parseFlairFromObj } from "../mappers/discourseMappers";
import { CANONICAL_NAME_BY_ID } from "../cache/topicDetailCache";
import { fetchTopicFeed } from "../topics/api";
import { getLocalTopicHistory } from "../cache/topicDetailCache";

export interface CommunitySearchHit {
  id: string;
  topicId: number;
  postNumber: number;
  visited?: boolean;
  title: string;
  blurb: string;
  username: string;
  avatarTemplate: string;
  createdAt: string;
  categoryId?: number;
  categoryName?: string;
  categoryColorHex?: string;
  likeCount: number;
  postsCount: number;
}

function mapDiscourseSearchHit(raw: Record<string, any>): CommunitySearchHit {
  const tid = Number(raw.topicId || 0);
  const postNum = Number(raw.postNumber || 1);
  const catId = raw.categoryId != null && Number(raw.categoryId) > 0 ? Number(raw.categoryId) : undefined;
  const catMeta = findCategoryMeta(catId);
  return {
    id: String(raw.id || `p_${tid}_${postNum}`),
    topicId: tid,
    visited: Boolean(raw.visited),
    postNumber: postNum,
    title: String(raw.title || `话题 #${tid}`),
    blurb: String(raw.blurb || ""),
    username: String(raw.username || "linuxdo"),
    avatarTemplate: String(raw.avatarTemplate || ""),
    createdAt: String(raw.createdAt || ""),
    categoryId: catId,
    categoryName:
      catMeta?.displayName ||
      (typeof raw.categoryName === "string" && raw.categoryName ? raw.categoryName : undefined) ||
      (catId ? CANONICAL_NAME_BY_ID.get(catId) : undefined),
    categoryColorHex:
      catMeta?.colorHex ||
      (typeof raw.categoryColorHex === "string" && raw.categoryColorHex ? raw.categoryColorHex : undefined),
    likeCount: Number(raw.likeCount || 0),
    postsCount: Number(raw.postsCount || 1),
  };
}

function mapDiscourseSearchUser(raw: Record<string, any>): CommunitySearchUserHit | null {
  const username = String(raw.username || "").trim();
  if (!username) return null;
  return {
    username,
    name: raw.name ? String(raw.name) : undefined,
    avatarTemplate: String(raw.avatarTemplate || ""),
    trustLevel: raw.trustLevel != null ? Number(raw.trustLevel) : undefined,
  };
}

export function buildDiscourseSearchQuery(
  rawQuery: string,
  order?: string | null,
  filters?: CommunitySearchFilters
): string {
  const parts: string[] = [];
  const cleanQ = rawQuery.trim();
  if (cleanQ) parts.push(cleanQ);
  if (filters?.categorySlug) {
    parts.push(`#${filters.categorySlug.replace(/^#/, "").trim()}`);
  }
  if (filters?.tag) {
    parts.push(`tags:${filters.tag.replace(/^#/, "").trim()}`);
  }
  if (filters?.author) {
    parts.push(`@${filters.author.replace(/^@/, "").trim()}`);
  }
  if (filters?.inTitle) {
    parts.push("in:title");
  }
  if (filters?.solved) {
    parts.push("status:solved");
  }
  if (filters?.afterDays && filters.afterDays > 0) {
    const d = new Date(Date.now() - filters.afterDays * 86_400_000);
    const iso = d.toISOString().slice(0, 10);
    parts.push(`after:${iso}`);
  }
  if (order) {
    parts.push(`order:${order}`);
  }
  return parts.join(" ").trim();
}

const SEARCH_CJK_RE = /[\u4e00-\u9fff\u3400-\u4dbf\u3040-\u30ff\uac00-\ud7af]/;

/**
 * 提取适合并行补查 `/u/search/users.json` 的用户关键词：
 * - 显式 `@用户名` 始终提取（去掉前缀 `@`/`＠`）；
 * - 无高级筛选的单个纯净关键词（不含空格/操作符 `:`/`#`，中文 >=1 字或英文 >=2 字）提取；
 * - 带筛选条件或多词长句返回 `null`，避免触发额外请求。
 */
export function extractInlineUserSearchTerm(
  rawQuery: string,
  filters?: CommunitySearchFilters
): string | null {
  if (
    filters &&
    (filters.categorySlug ||
      filters.tag ||
      filters.author ||
      filters.inTitle ||
      filters.solved ||
      (filters.afterDays && filters.afterDays > 0))
  ) {
    return null;
  }
  const trimmed = rawQuery.trim();
  if (!trimmed) return null;
  if (trimmed.startsWith("@") || trimmed.startsWith("＠")) {
    const handle = trimmed.slice(1).trim().split(/\s+/)[0] || "";
    return handle.length >= 1 ? handle : null;
  }
  if (/[\s:#]/.test(trimmed)) return null;
  if (SEARCH_CJK_RE.test(trimmed)) return trimmed.length >= 1 ? trimmed : null;
  return trimmed.length >= 2 ? trimmed : null;
}

export function mergeSearchUserHits(
  primary: CommunitySearchUserHit[],
  secondary: CommunitySearchUserHit[],
  term?: string | null,
  limit = 6
): CommunitySearchUserHit[] {
  const byKey = new Map<string, CommunitySearchUserHit>();
  for (const list of [primary, secondary]) {
    for (const u of list) {
      const uname = u.username?.trim();
      if (!uname) continue;
      const key = uname.toLowerCase();
      const prev = byKey.get(key);
      if (!prev) {
        byKey.set(key, {
          username: uname,
          name: u.name?.trim() || undefined,
          avatarTemplate: u.avatarTemplate || "",
          trustLevel: u.trustLevel,
        });
      } else {
        byKey.set(key, {
          username: prev.username,
          name: prev.name || u.name?.trim() || undefined,
          avatarTemplate: prev.avatarTemplate || u.avatarTemplate || "",
          trustLevel: prev.trustLevel ?? u.trustLevel,
        });
      }
    }
  }
  const merged = Array.from(byKey.values());
  const normalizedTerm = term?.trim().replace(/^[@＠]/, "").toLowerCase();
  if (normalizedTerm) {
    merged.sort((a, b) => {
      const aExact = a.username.toLowerCase() === normalizedTerm ? 0 : 1;
      const bExact = b.username.toLowerCase() === normalizedTerm ? 0 : 1;
      if (aExact !== bExact) return aExact - bExact;
      const aPrefix = a.username.toLowerCase().startsWith(normalizedTerm) ? 0 : 1;
      const bPrefix = b.username.toLowerCase().startsWith(normalizedTerm) ? 0 : 1;
      return aPrefix - bPrefix;
    });
  }
  return merged.slice(0, Math.max(1, limit));
}

export const directoryUserSearchCache = new Map<string, { expiresAt: number; items: CommunitySearchUserHit[] }>();
const directoryUserSearchInFlight = new Map<string, Promise<CommunitySearchUserHit[]>>();
export const mentionUserSearchCache = new Map<string, { expiresAt: number; items: MentionUserCandidate[] }>();
const mentionUserSearchInFlight = new Map<string, Promise<MentionUserCandidate[]>>();
export const categoryAllowedTagCache = new Map<string, { expiresAt: number; result: TagChoiceResult }>();
const categoryAllowedTagInFlight = new Map<string, Promise<TagChoiceResult>>();
export const linkPickerSearchCache = new Map<string, { expiresAt: number; items: CommunitySearchHit[] }>();
const linkPickerSearchInFlight = new Map<string, Promise<CommunitySearchHit[]>>();

function putBoundedCache<T>(map: Map<string, T>, key: string, value: T, maxSize = 64): void {
  map.delete(key);
  while (map.size >= maxSize) {
    const oldest = map.keys().next().value;
    if (oldest === undefined) break;
    map.delete(oldest);
  }
  map.set(key, value);
}

export async function searchDirectoryUsers(
  term: string,
  limit = 15,
  background = true,
  useCache = true
): Promise<CommunitySearchUserHit[]> {
  const clean = term.trim().replace(/^[@＠]/, "").trim();
  if (!clean) return [];
  const safeLimit = Math.max(1, Math.min(30, limit));
  const cacheKey = `${clean.toLowerCase()}|${safeLimit}`;
  if (useCache) {
    const now = Date.now();
    const cached = directoryUserSearchCache.get(cacheKey);
    if (cached && cached.expiresAt > now) {
      return cached.items;
    }
  }
  const inflight = directoryUserSearchInFlight.get(cacheKey);
  if (inflight) return inflight;

  const task = (async (): Promise<CommunitySearchUserHit[]> => {
    try {
      const res = await LindoDiscourseClient.searchDirectoryUsers(clean, safeLimit, background);
      const merged = (res?.users ?? [])
        .map((u) => mapDiscourseSearchUser(u as Record<string, any>))
        .filter((u): u is CommunitySearchUserHit => Boolean(u));
      if (useCache) {
        putBoundedCache(directoryUserSearchCache, cacheKey, { expiresAt: Date.now() + 30_000, items: merged });
      }
      return merged;
    } catch (err) {
      if (
        background &&
        ((err instanceof DiscourseClientError && (err.isChallenge || err.status === 429)) ||
          (err instanceof SiteError && (err.isVerification || err.status === 429)))
      ) {
        return [];
      }
      rethrowDiscourseAsSiteError(err, "搜索用户失败");
    } finally {
      directoryUserSearchInFlight.delete(cacheKey);
    }
  })();

  directoryUserSearchInFlight.set(cacheKey, task);
  return task;
}

export async function searchCommunity(
  query: string,
  page = 1,
  order?: string | null,
  filters?: CommunitySearchFilters
): Promise<{
  posts: CommunitySearchHit[];
  users: CommunitySearchUserHit[];
  tags: CommunitySearchTagHit[];
  hasMore: boolean;
}> {
  const fullQ = buildDiscourseSearchQuery(query, order, filters);
  if (!fullQ) return { posts: [], users: [], tags: [], hasMore: false };
  const safePage = Math.max(1, page);
  try {
    const res = await LindoDiscourseClient.searchCommunity({
      query,
      page: safePage,
      order: order || null,
      filters: filters || null,
      background: false,
      includeInlineUsers: safePage === 1,
      inlineUserLimit: 6,
    });
    const posts = (res?.posts ?? []).map((p) => mapDiscourseSearchHit(p as Record<string, any>));
    const users = (res?.users ?? [])
      .slice(0, 6)
      .map((u) => mapDiscourseSearchUser(u as Record<string, any>))
      .filter((u): u is CommunitySearchUserHit => Boolean(u));
    const tags: CommunitySearchTagHit[] = (res?.tags ?? [])
      .slice(0, 8)
      .map((tg: any) => ({
        name: String(tg?.name || ""),
        topicCount: Number(tg?.topicCount || 0),
      }))
      .filter((tg) => Boolean(tg.name));
    return {
      posts,
      users,
      tags,
      hasMore: Boolean(res?.hasMore),
    };
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "搜索社区内容失败");
  }
}

export let recentLinkTopicsCache: { at: number; items: CommunitySearchHit[] } | null = null;

export async function fetchRecentTopicsForLinkPicker(limit = 15): Promise<CommunitySearchHit[]> {
  const now = Date.now();
  if (recentLinkTopicsCache && now - recentLinkTopicsCache.at < 45_000 && recentLinkTopicsCache.items.length > 0) {
    return recentLinkTopicsCache.items.slice(0, limit);
  }
  const mapTopicToHit = (t: TopicSummary): CommunitySearchHit => ({
    id: `recent_${t.id}`,
    topicId: t.id,
    postNumber: 1,
    title: t.title,
    blurb: "",
    username: t.originalPoster?.username || "linuxdo",
    avatarTemplate: t.originalPoster?.avatarTemplate || "",
    createdAt: t.lastPostedAt || t.createdAt || "",
    categoryId: t.categoryId,
    categoryName: t.categoryName,
    categoryColorHex: t.categoryColorHex,
    likeCount: t.likeCount || 0,
    postsCount: t.postsCount || 1,
  });

  try {
    const { topics } = await fetchTopicFeed({ sort: "latest", page: 0 });
    const hits = topics.slice(0, limit).map(mapTopicToHit);
    if (hits.length > 0) {
      recentLinkTopicsCache = { at: now, items: hits };
      return hits;
    }
  } catch {
    // Graceful fallback to local visited history if network fails
  }
  return getLocalTopicHistory()
    .slice(0, limit)
    .map((h) => ({
      id: `hist_${h.topicId}`,
      topicId: h.topicId,
      postNumber: 1,
      title: h.title,
      blurb: "",
      username: h.authorUsername || "linuxdo",
      avatarTemplate: h.authorAvatar || "",
      createdAt: h.visitedAt || "",
      categoryId: h.categoryId,
      categoryName: h.categoryName,
      categoryColorHex: h.categoryColorHex,
      likeCount: 0,
      postsCount: (h.replyCount || 0) + 1,
    }));
}

export async function searchTopicsForLinkPicker(query: string): Promise<CommunitySearchHit[]> {
  const cleanQ = query.trim();
  if (!cleanQ) return [];
  const cacheKey = cleanQ.toLowerCase();
  const now = Date.now();
  const cached = linkPickerSearchCache.get(cacheKey);
  if (cached && cached.expiresAt > now) {
    return cached.items;
  }
  const inflight = linkPickerSearchInFlight.get(cacheKey);
  if (inflight) return inflight;

  const task = (async (): Promise<CommunitySearchHit[]> => {
    try {
      const res = await LindoDiscourseClient.searchTopicsForLinkPicker(cleanQ, 12, true);
      const items = (res?.posts ?? []).map((p) => mapDiscourseSearchHit(p as Record<string, any>));
      putBoundedCache(linkPickerSearchCache, cacheKey, { expiresAt: Date.now() + 30_000, items });
      return items;
    } catch (err) {
      if (
        (err instanceof DiscourseClientError && (err.isChallenge || err.status === 429)) ||
        (err instanceof SiteError && (err.isVerification || err.status === 429))
      ) {
        return [];
      }
      rethrowDiscourseAsSiteError(err, "搜索引用话题失败");
    } finally {
      linkPickerSearchInFlight.delete(cacheKey);
    }
  })();

  linkPickerSearchInFlight.set(cacheKey, task);
  return task;
}

export async function searchUsersForMention(
  term: string,
  topicId?: number | null
): Promise<MentionUserCandidate[]> {
  const clean = term.trim().replace(/^[@＠]/, "");
  const cacheKey = `${clean.toLowerCase()}|${topicId ?? 0}`;
  const now = Date.now();
  const cached = mentionUserSearchCache.get(cacheKey);
  if (cached && cached.expiresAt > now) {
    return cached.items;
  }
  const inflight = mentionUserSearchInFlight.get(cacheKey);
  if (inflight) return inflight;

  const task = (async (): Promise<MentionUserCandidate[]> => {
    try {
      const res = await LindoDiscourseClient.searchMentionUsers({
        term: clean,
        topicId: topicId && topicId > 0 ? topicId : null,
        limit: 8,
        background: true,
      });
      const users: MentionUserCandidate[] = (res?.users ?? []).map((u: any) => ({
        username: String(u?.username || ""),
        name: u?.name ? String(u.name) : undefined,
        avatarTemplate: String(u?.avatarTemplate || ""),
        isGroup: false,
      }));
      const groups: MentionUserCandidate[] = (res?.groups ?? []).map((g: any) => ({
        username: String(g?.name || ""),
        name: g?.fullName ? String(g.fullName) : "群组",
        avatarTemplate: "",
        isGroup: true,
      }));
      const items = [...users, ...groups].filter((x) => Boolean(x.username));
      putBoundedCache(mentionUserSearchCache, cacheKey, { expiresAt: Date.now() + 45_000, items });
      return items;
    } catch (err) {
      if (
        (err instanceof DiscourseClientError && (err.isChallenge || err.status === 429)) ||
        (err instanceof SiteError && (err.isVerification || err.status === 429))
      ) {
        return [];
      }
      rethrowDiscourseAsSiteError(err, "搜索提及用户失败");
    } finally {
      mentionUserSearchInFlight.delete(cacheKey);
    }
  })();

  mentionUserSearchInFlight.set(cacheKey, task);
  return task;
}

/* ==================== 7. 创作台版块可选标签查询 (1:1 对齐 fetchCategoryAllowedTags) ==================== */

export async function fetchForumTemplates(owner: string) {
  try {
    const res = await LindoDiscourseClient.fetchForumTemplates(owner);
    return parseForumTemplates({ templates: res?.templates ?? [] });
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "加载社区模板失败");
  }
}

export async function recordForumTemplateUse(id: number) {
  try {
    await LindoDiscourseClient.recordTemplateUse(id);
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "记录模板使用失败");
  }
}

export async function fetchCategoryAllowedTags(
  categoryId: number,
  query: string,
  selectedTags: string[],
  selectedTagIds?: Record<string, number | null>
): Promise<TagChoiceResult> {
  const cleanQ = query.trim().replace(/^#/, "").trim();
  const cleanSelected = selectedTags.map((t) => t.trim()).filter(Boolean);
  const resolvedIds = cleanSelected.map((name) => {
    const rawId = selectedTagIds?.[name] ?? selectedTagIds?.[name.toLowerCase()];
    return typeof rawId === "number" && Number.isInteger(rawId) && rawId > 0 ? rawId : null;
  });
  const allIdsResolved = cleanSelected.length > 0 && resolvedIds.every((id): id is number => id !== null);

  const cacheKey = `${categoryId}|${cleanQ.toLowerCase()}|${cleanSelected.map((s) => s.toLowerCase()).sort().join(",")}|${resolvedIds.join(",")}`;
  const now = Date.now();
  const cached = categoryAllowedTagCache.get(cacheKey);
  if (cached && cached.expiresAt > now) {
    return cached.result;
  }
  const inflight = categoryAllowedTagInFlight.get(cacheKey);
  if (inflight) return inflight;

  const task = (async (): Promise<TagChoiceResult> => {
    try {
      const res = await LindoDiscourseClient.fetchCategoryAllowedTags({
        categoryId,
        query: cleanQ,
        selectedTags: cleanSelected,
        selectedTagIds: allIdsResolved ? (resolvedIds as number[]) : undefined,
        prioritizeRecentWhenBlank: true,
        allowLimit5Fallback: true,
        background: true,
      });
      const options: TagChoiceOption[] = (res?.options ?? []).map((r: any) => ({
        name: String(r?.name || ""),
        id: typeof r?.id === "number" ? r.id : null,
        count: Number(r?.count || 0),
        disabled: Boolean(r?.disabled),
        reason: r?.reason ? String(r.reason) : null,
      })).filter((o) => Boolean(o.name));

      const result: TagChoiceResult = {
        options,
        requiredGroup: res?.requiredGroup ? String(res.requiredGroup) : null,
        forbiddenMessage: res?.forbiddenMessage
          ? String(res.forbiddenMessage)
          : res?.forbidden
            ? "该版块限制使用此标签"
            : null,
        canCreateTag: getSiteCanCreateTag(),
      };
      putBoundedCache(categoryAllowedTagCache, cacheKey, { expiresAt: Date.now() + 30_000, result });
      return result;
    } catch (err) {
      if (
        (err instanceof DiscourseClientError && (err.isChallenge || err.status === 429 || err.isUnauthenticated)) ||
        (err instanceof SiteError && (err.isVerification || err.status === 429 || err.isAuthRequired))
      ) {
        return {
          options: [],
          requiredGroup: null,
          forbiddenMessage: null,
          canCreateTag: getSiteCanCreateTag(),
        };
      }
      rethrowDiscourseAsSiteError(err, "加载可选标签失败");
    } finally {
      categoryAllowedTagInFlight.delete(cacheKey);
    }
  })();

  categoryAllowedTagInFlight.set(cacheKey, task);
  return task;
}

export interface BrowseTagSuggestion {
  name: string;
  count: number;
}

const BROWSE_TAG_SEARCH_CACHE_TTL_MS = 5 * 60 * 1000;
const BROWSE_TAG_SEARCH_CACHE_MAX = 40;
const browseTagSearchCache = new Map<
  string,
  { expiresAt: number; items: BrowseTagSuggestion[] }
>();
const browseTagSearchInFlight = new Map<string, Promise<BrowseTagSuggestion[]>>();

export function normalizeBrowseTagInput(raw: string): string {
  return raw.trim().replace(/^#+/, "").trim();
}

export function clearBrowseTagSearchCache(): void {
  browseTagSearchCache.clear();
  browseTagSearchInFlight.clear();
}

/**
 * 429-safe cached tag search for Home Feed browsing/switching (GitHub Issue #8).
 * Uses `background = true` (`Discourse-Background: true`) so autocomplete NEVER triggers
 * interactive Cloudflare verification dialogs or disrupts reading, omits `filterForInput`
 * so read-only/announcement tags remain browseable, and omits `limit` to avoid Discourse
 * `max_tag_search_results` 400 rejections.
 */
export async function searchBrowseTags(query: string): Promise<BrowseTagSuggestion[]> {
  const cleanQ = normalizeBrowseTagInput(query);
  if (!cleanQ) return [];

  const cacheKey = cleanQ.toLowerCase();
  const now = Date.now();
  const cached = browseTagSearchCache.get(cacheKey);
  if (cached) {
    if (cached.expiresAt > now) {
      // Refresh LRU position
      browseTagSearchCache.delete(cacheKey);
      browseTagSearchCache.set(cacheKey, cached);
      return cached.items;
    }
    browseTagSearchCache.delete(cacheKey);
  }

  const inflight = browseTagSearchInFlight.get(cacheKey);
  if (inflight) {
    return inflight;
  }

  const task = (async (): Promise<BrowseTagSuggestion[]> => {
    try {
      const res = await LindoDiscourseClient.searchBrowseTags({
        query: cleanQ,
        maxResults: 24,
        background: true,
      });
      const items: BrowseTagSuggestion[] = (res?.tags ?? [])
        .map((r: any) => ({
          name: String(r?.name || "").trim(),
          count: Math.max(0, Math.trunc(Number(r?.count || 0))),
        }))
        .filter((x) => Boolean(x.name));

      while (browseTagSearchCache.size >= BROWSE_TAG_SEARCH_CACHE_MAX) {
        const oldestKey = browseTagSearchCache.keys().next().value;
        if (!oldestKey) break;
        browseTagSearchCache.delete(oldestKey);
      }
      browseTagSearchCache.set(cacheKey, {
        expiresAt: Date.now() + BROWSE_TAG_SEARCH_CACHE_TTL_MS,
        items,
      });
      return items;
    } catch {
      return [];
    } finally {
      browseTagSearchInFlight.delete(cacheKey);
    }
  })();

  browseTagSearchInFlight.set(cacheKey, task);
  return task;
}


export function clearRecentLinkTopicsCache(): void { recentLinkTopicsCache = null; }
