// @contract
// Owned state:    none (pure Discourse JSON/HTML parsers and model mappers)
// Inputs/Events:  parsePostModel, mapTopicListEntry, parseConnectHtml, parseSuggestedTopicsFromTopicDetail
// Forbidden:      network I/O, Tauri invoke, mutable global caches
// Log tag:        [desktop.mappers]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/wave2Parity.test.ts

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
import { findCategoryMeta, knownBadgesCache, MAX_KNOWN_BADGES_CACHE, setBoundedMapEntry, userAvatarMemoryCache, MAX_USER_AVATAR_MEMORY_CACHE, type ConnectBaselineSummary } from "../cache/topicDetailCache";
import { CANONICAL_NAME_BY_ID, getCachedCategories } from "../cache/topicDetailCache";
import { safeJson } from "../session/desktopSessionContext";
import { isPostOwnedByCurrentUser } from "../posts/api";

export function parseFlairFromObj(obj: any): FlairInfo | null {
  if (!obj || typeof obj !== "object") return null;
  const url = obj.flair_url ? String(obj.flair_url).trim() : "";
  if (!url) return null;
  return {
    url,
    name: obj.flair_name ? String(obj.flair_name) : null,
    bgColorHex: obj.flair_bg_color ? String(obj.flair_bg_color) : null,
    fgColorHex: obj.flair_color ? String(obj.flair_color) : null,
    groupId: obj.flair_group_id != null ? Number(obj.flair_group_id) : null,
  };
}


export function parseGrantedBadgeObj(
  obj: any,
  fallbackId = 0,
  isFirstGrant = false
): GrantedBadge | null {
  if (!obj || typeof obj !== "object") return null;
  const nested = obj.badge && typeof obj.badge === "object" ? obj.badge : null;
  const target = nested || obj;
  const resolvedId = Number(nested?.id ?? obj.badge_id ?? target.id ?? fallbackId ?? 0);
  const known = resolvedId ? knownBadgesCache.get(resolvedId) : undefined;
  const rawName = String(target.name || obj.badge_name || known?.name || "").trim();
  if (!resolvedId && !rawName) return null;
  const badge: GrantedBadge = {
    id: resolvedId || known?.id || 0,
    name: rawName || `徽章 #${resolvedId}`,
    description: stripHtmlTags(String(target.description ?? known?.description ?? "")),
    longDescription: stripHtmlTags(
      String(target.long_description ?? known?.longDescription ?? "")
    ),
    badgeTypeId: Number(target.badge_type_id ?? known?.badgeTypeId ?? 3),
    icon: target.icon !== undefined ? (target.icon ? String(target.icon) : null) : known?.icon ?? null,
    imageUrl:
      target.image_url !== undefined || target.image !== undefined
        ? String(target.image_url || target.image || "") || null
        : known?.imageUrl ?? null,
    slug: String(target.slug || obj.badge_slug || known?.slug || ""),
    grantCount: Number(target.grant_count ?? known?.grantCount ?? 0),
    allowTitle: Boolean(target.allow_title ?? known?.allowTitle ?? false),
    badgeGroupingId: Number(target.badge_grouping_id ?? known?.badgeGroupingId ?? 0),
    isFirstTimeGrant: isFirstGrant,
    count: Number(obj.count ?? target.count ?? 1),
    grantedAt: String(obj.granted_at || target.granted_at || "").slice(0, 10) || undefined,
    isEarned: true,
  };
  if (badge.id > 0 && (target.name || obj.badge_name) && !isFirstGrant) {
    setBoundedMapEntry(knownBadgesCache, badge.id, badge, MAX_KNOWN_BADGES_CACHE);
  }
  return badge;
}

export function readBadgeDefinitionsAny(elem: any): GrantedBadge[] {
  if (!elem) return [];
  if (Array.isArray(elem)) {
    return elem
      .map((x) => parseGrantedBadgeObj(x))
      .filter((x): x is GrantedBadge => Boolean(x));
  }
  if (typeof elem === "object") {
    return Object.entries(elem)
      .map(([k, v]) => parseGrantedBadgeObj(v, Number(k) || 0))
      .filter((x): x is GrantedBadge => Boolean(x));
  }
  return [];
}

export function parsePostGrantedBadgesList(rawArr: any): GrantedBadge[] {
  if (!Array.isArray(rawArr) || rawArr.length === 0) return [];
  const seen = new Set<number>();
  const out: GrantedBadge[] = [];
  for (const item of rawArr) {
    let badge: GrantedBadge | null = null;
    if (typeof item === "number" || typeof item === "string") {
      const cached = knownBadgesCache.get(Number(item));
      if (cached) badge = { ...cached, isFirstTimeGrant: true };
    } else if (item && typeof item === "object") {
      badge = parseGrantedBadgeObj(item, 0, true);
    }
    if (badge && badge.id > 0 && !seen.has(badge.id)) {
      seen.add(badge.id);
      out.push(badge);
    }
  }
  return out;
}

export function isTodayMonthDay(rawDate?: string | null, requirePreviousYear = false): boolean {
  if (!rawDate) return false;
  const m = String(rawDate).trim().match(/^(\d{4})-(\d{2})-(\d{2})/);
  if (!m) return false;
  const now = new Date();
  const yr = Number(m[1]);
  const mo = Number(m[2]);
  const dy = Number(m[3]);
  if (requirePreviousYear && yr >= now.getFullYear()) return false;
  return mo === now.getMonth() + 1 && dy === now.getDate();
}

export function localizeSmallActionCode(code: string): string {
  const c = code.toLowerCase();
  if (c === "closed.enabled") return "已关闭此话题";
  if (c === "closed.disabled") return "已重新开启此话题";
  if (c === "archived.enabled") return "已归档此话题";
  if (c === "archived.disabled") return "已取消归档此话题";
  if (c === "pinned.enabled" || c === "pinned_globally.enabled") return "已置顶此话题";
  if (c === "pinned.disabled" || c === "pinned_globally.disabled") return "已取消置顶";
  if (c === "visible.enabled" || c === "public_topic") return "已设为公开话题";
  if (c === "visible.disabled") return "已设为隐藏话题";
  if (c === "split_topic") return "已拆分部分回复至新话题";
  if (c === "invited_user" || c === "invited_group") return "邀请了成员参与讨论";
  if (c === "autobumped") return "话题已自动顶起";
  return "更新了话题状态";
}

export function mapTopicListEntry(t: any, usersMap: Map<number, any>): TopicSummary {
  const opEntry =
    (t.posters ?? []).find(
      (p: any) =>
        String(p.description || "").includes("Original Poster") ||
        String(p.description || "").includes("原始发帖人")
    ) ?? t.posters?.[0];
  const opUser = (opEntry && usersMap.get(Number(opEntry.user_id))) || t.user || {};
  const catId = t.category_id ? Number(t.category_id) : undefined;
  const catMeta = findCategoryMeta(catId);
  const fallbackCatName = catId ? CANONICAL_NAME_BY_ID.get(catId) : undefined;
  const tags: string[] = Array.isArray(t.tags)
    ? t.tags.map((tg: any) => (typeof tg === "string" ? tg : String(tg?.name || ""))).filter(Boolean)
    : [];

  const opUsername = String(opUser.username || t.last_poster_username || "linuxdo");
  const opTpl = String(opUser.avatar_template || "");
  if (opUsername && opTpl) {
    setBoundedMapEntry(userAvatarMemoryCache, opUsername.toLowerCase(), opTpl, MAX_USER_AVATAR_MEMORY_CACHE);
  }

  return {
    id: Number(t.id),
    title: String(t.fancy_title ? stripHtmlEntities(t.title || stripHtmlTags(t.fancy_title)) : t.title || ""),
    slug: String(t.slug || "topic"),
    excerpt: t.excerpt ? stripHtmlTags(String(t.excerpt)) : undefined,
    postsCount: Number(t.posts_count || 1),
    replyCount: Math.max(0, Number(t.posts_count || 1) - 1, Number(t.reply_count || 0)),
    views: Number(t.views || 0),
    likeCount: Number(t.like_count || 0),
    highestPostNumber: Number(t.highest_post_number || t.posts_count || 1),
    lastReadPostNumber: t.last_read_post_number != null ? Number(t.last_read_post_number) : undefined,
    unreadPosts: Number(t.unread_posts || t.unread || 0),
    unseen: Boolean(t.unseen),
    pinned: Boolean(t.pinned || t.pinned_globally),
    closed: Boolean(t.closed),
    archived: Boolean(t.archived),
    bookmarked: Boolean(t.bookmarked),
    hasAcceptedAnswer: Boolean(t.has_accepted_answer),
    categoryId: catId,
    categoryName: catMeta?.displayName || fallbackCatName,
    categoryColorHex: catMeta?.colorHex,
    tags,
    createdAt: String(t.created_at || ""),
    lastPostedAt: String(t.last_posted_at || t.bumped_at || t.created_at || ""),
    originalPoster: {
      userId: Number(opUser.id || 0),
      username: opUsername,
      name: opUser.name ? String(opUser.name) : undefined,
      avatarTemplate: opTpl,
      animatedAvatar: opUser.animated_avatar ? String(opUser.animated_avatar) : null,
      primaryGroupName: opUser.primary_group_name ? String(opUser.primary_group_name) : null,
      flair: parseFlairFromObj(opUser),
    },
  };
}


export function parsePollsOnPost(p: any): PostPollModel[] {
  if (!Array.isArray(p?.polls) || p.polls.length === 0) return [];
  const userPollsVotes = p.polls_votes && typeof p.polls_votes === "object" ? p.polls_votes : {};
  return p.polls
    .map((pl: any): PostPollModel | null => {
      const name = String(pl?.name || "poll");
      const rawOptions: any[] = Array.isArray(pl?.options) ? pl.options : [];
      if (rawOptions.length === 0) return null;
      const myVotesRaw = userPollsVotes[name];
      const myVotes = Array.isArray(myVotesRaw) ? myVotesRaw.map((v: any) => String(v)) : [];
      return {
        name,
        type: pl.type === "multiple" ? "multiple" : pl.type === "number" ? "number" : "regular",
        status: String(pl.status || "open").toLowerCase() === "closed" ? "closed" : "open",
        results: pl.results || "always",
        options: rawOptions.map((o: any) => ({
          id: String(o.id || ""),
          html: String(o.html || ""),
          votes: Number(o.votes || 0),
        })),
        voters: Number(pl.voters || 0),
        min: pl.min != null ? Number(pl.min) : undefined,
        max: pl.max != null ? Number(pl.max) : undefined,
        title: pl.title ? String(pl.title) : undefined,
        isPublic: pl.public === true || String(pl.public || "").toLowerCase() === "true",
        myVotes,
        // 投票截止时间（ISO 字符串）与显式投票权限（兼容 snake_case / camelCase）。
        close: pl.close ? String(pl.close) : undefined,
        canVote:
          typeof pl.can_vote === "boolean"
            ? pl.can_vote
            : typeof pl.canVote === "boolean"
              ? pl.canVote
              : undefined,
      };
    })
    .filter((x: PostPollModel | null): x is PostPollModel => Boolean(x));
}

export function parsePostModel(
  p: any,
  fallbackTopicId: number,
  authorBadgesMap?: Map<number, GrantedBadge[]>,
  lastReadPostNumber?: number | null
): PostItemModel {
  const reactions: PostReactionItem[] = Array.isArray(p.reactions)
    ? p.reactions
        .map((r: any) => ({ id: String(r.id || ""), count: Number(r.count || 0) }))
        .filter((r: PostReactionItem) => r.id && r.count > 0)
    : [];

  const currentReaction = p.current_user_reaction?.id
    ? String(p.current_user_reaction.id)
    : p.current_user_used_main_reaction
      ? "heart"
      : null;

  const hasBoostsField = Array.isArray(p.boosts);
  const hasCanBoostField = typeof p.can_boost === "boolean";
  const boosts: PostBoostItem[] = hasBoostsField
    ? p.boosts.map((b: any) => ({
        id: Number(b.id || 0),
        username: String(b.user?.username || b.username || ""),
        displayName: b.user?.name ? String(b.user.name) : undefined,
        avatarTemplate: String(b.user?.avatar_template || b.avatar_template || ""),
        cooked: String(b.cooked || b.raw || ""),
        canDelete: Boolean(b.can_delete),
      }))
    : [];

  const linkCounts: PostLinkCountItem[] = Array.isArray(p.link_counts)
    ? (() => {
        const seen = new Set<string>();
        const out: PostLinkCountItem[] = [];
        for (const rawLink of p.link_counts) {
          const url = String(rawLink?.url || "").trim();
          const title = stripHtmlTags(String(rawLink?.title || "")).trim();
          if (!url || !title) continue;
          const internal = Boolean(rawLink?.internal);
          const reflection = Boolean(rawLink?.reflection);
          const parsedTopic = parseInternalTopicLink(url);
          const dedupeKey = parsedTopic
            ? `t:${parsedTopic.topicId}:${reflection ? 1 : 0}`
            : `u:${url}:${reflection ? 1 : 0}`;
          if (seen.has(dedupeKey)) continue;
          seen.add(dedupeKey);
          out.push({
            url,
            title,
            clicks: Number(rawLink?.clicks || 0),
            internal: internal || Boolean(parsedTopic),
            reflection,
            topicId: parsedTopic?.topicId,
            postNumber: parsedTopic?.postNumber,
          });
        }
        return out;
      })()
    : [];

  const userId = Number(p.user_id || 0);
  const username = String(p.username || "");
  const avatarTemplate = String(p.avatar_template || "");
  if (username && avatarTemplate) {
    setBoundedMapEntry(userAvatarMemoryCache, username.toLowerCase(), avatarTemplate, MAX_USER_AVATAR_MEMORY_CACHE);
  }

  const postNumber = Number(p.post_number || 1);
  const postType = Number(p.post_type || 1);
  const actionCode = p.action_code ? String(p.action_code).trim() : "";
  const isSmallAction = postType === 3 || Boolean(actionCode);
  const rawCooked = String(p.cooked || "").trim();
  const isDeletedTombstone =
    Boolean(p.user_deleted) ||
    rawCooked.includes("(帖子已被作者删除)") ||
    rawCooked.includes("（帖子已被作者删除）");

  const cookedHtml =
    !rawCooked && isSmallAction
      ? `<p><em>${actionCode ? localizeSmallActionCode(actionCode) : "话题动态更新"}</em></p>`
      : rawCooked;

  const userStatusObj = p.user_status && typeof p.user_status === "object" ? p.user_status : null;
  const userStatus =
    userStatusObj && (userStatusObj.emoji || userStatusObj.description)
      ? {
          emoji: userStatusObj.emoji ? String(userStatusObj.emoji) : null,
          description: userStatusObj.description ? String(userStatusObj.description) : null,
        }
      : null;

  const rawRead = typeof p.read === "boolean" ? p.read : undefined;
  const isRead =
    rawRead === true
      ? true
      : lastReadPostNumber != null && lastReadPostNumber > 0
        ? postNumber <= lastReadPostNumber && rawRead !== false
        : rawRead === false
          ? false
          : true;

  const likeAction = Array.isArray(p.actions_summary)
    ? p.actions_summary.find((a: any) => Number(a?.id) === 2)
    : undefined;
  const yours = Boolean(p.yours);
  const canLike = yours
    ? false
    : typeof likeAction?.can_act === "boolean"
      ? likeAction.can_act
      : undefined;

  const replyUser = p.reply_to_user || {};
  return {
    id: Number(p.id),
    topicId: Number(p.topic_id || fallbackTopicId),
    postNumber,
    userId,
    username,
    displayName: String(p.name || p.display_username || username),
    avatarTemplate,
    animatedAvatar: p.animated_avatar ? String(p.animated_avatar) : null,
    primaryGroupName: p.primary_group_name ? String(p.primary_group_name) : null,
    userTitle: p.user_title ? String(p.user_title) : null,
    titleIsGroup: Boolean(p.title_is_group),
    trustLevel: Number(p.trust_level ?? 1),
    isModerator: Boolean(p.moderator),
    isGroupModerator: Boolean(p.group_moderator || p.category_group_moderator),
    isAdmin: Boolean(p.admin),
    flair: parseFlairFromObj(p),
    userStatus,
    iosDeviceName: p.ios_device_name ? String(p.ios_device_name).trim() || null : null,
    isTodayBirthday: isTodayMonthDay(p.user_birthdate, false),
    isTodayCakeday: isTodayMonthDay(p.user_cakedate, true),
    badgesGranted: parsePostGrantedBadgesList(p.badges_granted),
    authorBadges: authorBadgesMap?.get(userId) ?? [],
    createdAt: String(p.created_at || ""),
    cookedHtml,
    raw: p.raw ? String(p.raw) : undefined,
    replyCount: Number(p.reply_count || 0),
    replyToPostNumber: p.reply_to_post_number ? Number(p.reply_to_post_number) : null,
    replyToUsername: replyUser.username ? String(replyUser.username) : null,
    replyToDisplayName: replyUser.name
      ? String(replyUser.name)
      : replyUser.username
        ? String(replyUser.username)
        : null,
    replyToAvatarTemplate: replyUser.avatar_template
      ? String(replyUser.avatar_template)
      : replyUser.username
        ? userAvatarMemoryCache.get(String(replyUser.username).toLowerCase()) || null
        : null,
    likeCount:
      reactions.reduce((acc, r) => acc + r.count, 0) ||
      Number((p.actions_summary ?? []).find((a: any) => Number(a.id) === 2)?.count || p.like_count || 0),
    liked: Boolean(
      currentReaction || (p.actions_summary ?? []).find((a: any) => Number(a.id) === 2)?.acted
    ),
    isRead,
    currentUserReaction: currentReaction,
    reactions,
    boosts,
    linkCounts,
    canBoost: hasCanBoostField ? Boolean(p.can_boost) : false,
    hasBoostsField,
    hasCanBoostField,
    polls: parsePollsOnPost(p),
    bookmarked: Boolean(p.bookmarked),
    bookmarkId: p.bookmark_id ? Number(p.bookmark_id) : null,
    bookmarkName: p.bookmark_name ? String(p.bookmark_name) : null,
    bookmarkReminderAt: p.bookmark_reminder_at ? String(p.bookmark_reminder_at) : null,
    version: Number(p.version || 1),
    updatedAt: p.updated_at ? String(p.updated_at) : null,
    canViewEditHistory:
      p.can_view_edit_history !== undefined
        ? Boolean(p.can_view_edit_history)
        : Number(p.version || 1) > 1,
    editReason: p.edit_reason ? String(p.edit_reason) : null,
    canEdit: Boolean(p.can_edit ?? p.yours),
    canDelete:
      p.can_delete !== undefined && p.can_delete !== null
        ? Boolean(p.can_delete)
        : postNumber > 1 && Boolean(yours),
    yours,
    canLike,
    isSmallAction,
    actionCode: actionCode || null,
    isDeletedTombstone,
    acceptedAnswer: Boolean(p.accepted_answer),
    canAcceptAnswer: Boolean(p.can_accept_answer),
    userSignature: typeof p.user_signature === "string" && p.user_signature.trim() ? p.user_signature.trim() : null,
  };
}

export const TOPIC_DETAIL_CACHE_TTL_MS = 90_000;
export const TOPIC_DETAIL_CACHE_MAX = 16;

export function parseSuggestedTopicsFromTopicDetail(
  data: any,
  currentTopicId: number,
  fallbackPosts: PostItemModel[] = []
): TopicSummary[] {
  const rawSuggested: any[] =
    Array.isArray(data?.suggested_topics) && data.suggested_topics.length > 0
      ? data.suggested_topics
      : Array.isArray(data?.related_topics)
        ? data.related_topics
        : [];
  if (rawSuggested.length === 0) return [];

  const userById = new Map<number, any>();
  const userByUsername = new Map<string, any>();
  const indexUserObj = (u: any) => {
    if (!u || typeof u !== "object") return;
    const uid = Number(u.id || 0);
    const uname = String(u.username || "").trim();
    if (uid > 0) {
      const prev = userById.get(uid);
      if (!prev || (!prev.avatar_template && u.avatar_template)) {
        userById.set(uid, u);
      }
    }
    if (uname) {
      const key = uname.toLowerCase();
      const prev = userByUsername.get(key);
      if (!prev || (!prev.avatar_template && u.avatar_template)) {
        userByUsername.set(key, u);
      }
    }
  };

  for (const list of [data?.users, data?.suggested_users, data?.details?.participants]) {
    if (Array.isArray(list)) {
      for (const u of list) indexUserObj(u);
    }
  }
  indexUserObj(data?.details?.created_by);
  indexUserObj(data?.details?.last_poster);
  for (const p of fallbackPosts) {
    indexUserObj({
      id: p.userId,
      username: p.username,
      name: p.displayName,
      avatar_template: p.avatarTemplate,
      animated_avatar: p.animatedAvatar,
      primary_group_name: p.primaryGroupName,
    });
  }

  const selfId = Number(data?.id || currentTopicId);
  return rawSuggested
    .filter((st: any) => Number(st?.id || 0) > 0 && Number(st?.id) !== selfId)
    .slice(0, 6)
    .map((st: any) => {
      const sCatId = st.category_id ? Number(st.category_id) : undefined;
      const sCatMeta = findCategoryMeta(sCatId);
      const sTags: string[] = Array.isArray(st.tags)
        ? st.tags
            .map((tg: any) => (typeof tg === "string" ? tg : String(tg?.name || "")))
            .filter(Boolean)
        : [];
      const posters: any[] = Array.isArray(st.posters) ? st.posters : [];
      for (const p of posters) {
        if (p?.user && typeof p.user === "object") {
          indexUserObj(p.user);
        }
      }
      const opEntry =
        posters.find((p: any) =>
          /original poster|原始|creator/i.test(String(p?.description || "") + " " + String(p?.extras || ""))
        ) ??
        posters[0] ??
        null;

      const resolvePosterUser = (entry: any): any => {
        if (!entry) return null;
        if (entry.user && typeof entry.user === "object") return entry.user;
        if (entry.user_id != null) return userById.get(Number(entry.user_id)) ?? null;
        return null;
      };

      let opUser = resolvePosterUser(opEntry);
      if (!opUser) {
        for (const p of posters) {
          const candidate = resolvePosterUser(p);
          if (candidate) {
            opUser = candidate;
            break;
          }
        }
      }
      if (!opUser && st?.user && typeof st.user === "object") {
        opUser = st.user;
      }
      if (!opUser && st?.last_poster_username) {
        opUser = userByUsername.get(String(st.last_poster_username).toLowerCase()) ?? null;
      }

      return {
        id: Number(st.id),
        title: stripHtmlTags(String(st.title || st.fancy_title || `话题 #${st.id}`)),
        slug: String(st.slug || "topic"),
        categoryId: sCatId,
        categoryName: sCatMeta?.displayName || (sCatId ? CANONICAL_NAME_BY_ID.get(sCatId) : undefined),
        categoryColorHex: sCatMeta?.colorHex,
        tags: sTags,
        postsCount: Number(st.posts_count || 1),
        replyCount: Math.max(0, Number(st.reply_count ?? Number(st.posts_count || 1) - 1)),
        views: Number(st.views || 0),
        likeCount: Number(st.like_count || 0),
        highestPostNumber: Number(st.highest_post_number || st.posts_count || 1),
        unreadPosts: Number(st.unread_posts || 0),
        unseen: Boolean(st.unseen),
        pinned: Boolean(st.pinned),
        closed: Boolean(st.closed),
        archived: Boolean(st.archived),
        bookmarked: Boolean(st.bookmarked),
        createdAt: String(st.created_at || ""),
        lastPostedAt: String(st.last_posted_at || st.bumped_at || st.created_at || ""),
        originalPoster: {
          userId: Number(opUser?.id ?? opEntry?.user_id ?? 0),
          username: String(opUser?.username || st.last_poster_username || "linuxdo"),
          name: opUser?.name ? String(opUser.name) : undefined,
          avatarTemplate: String(opUser?.avatar_template || st.avatar_template || ""),
          animatedAvatar: opUser?.animated_avatar ? String(opUser.animated_avatar) : null,
          primaryGroupName: opUser?.primary_group_name ? String(opUser.primary_group_name) : null,
          flair: opUser ? parseFlairFromObj(opUser) : null,
        },
      };
    });
}

export function isLotteryTopicTags(tags?: readonly string[] | null): boolean {
  if (!Array.isArray(tags)) return false;
  return tags.some((t) => {
    const clean = String(t || "").trim().toLowerCase();
    return clean === "抽奖" || clean === "lottery";
  });
}

export function extractLotteryReplyCostFromOpHtml(cookedOrText?: string | null): number {
  if (!cookedOrText) return 0;
  const plain = String(cookedOrText)
    .replace(/<br\s*\/?>/gi, "\n")
    .replace(/<\/(p|div|li|tr|h[1-6]|blockquote)>/gi, "\n")
    .replace(/<[^>]+>/g, " ")
    .replace(/&nbsp;/gi, " ")
    .replace(/[ \t]+/g, " ");
  const m = plain.match(
    /(?:回复[^。\n]{0,20})?(?:自动)?(?:扣|扣除|消耗)\s*(\d{1,4})\s*社区(?:点数|积分)/i
  );
  if (!m) return 0;
  const n = Number(m[1]);
  return Number.isFinite(n) && n > 0 ? Math.floor(n) : 0;
}

export function resolveTopicReplyCost(
  rawReplyCost: unknown,
  tags?: readonly string[] | null,
  opCookedHtml?: string | null
): number {
  const direct = Number(rawReplyCost);
  if (Number.isFinite(direct) && direct > 0) return Math.floor(direct);
  if (isLotteryTopicTags(tags)) {
    return extractLotteryReplyCostFromOpHtml(opCookedHtml);
  }
  return 0;
}

export function hasViewerParticipatedInTopic(
  detail: TopicDetailModel | null | undefined,
  currentUser?: Pick<UserProfile, "userId" | "username"> | null
): boolean {
  if (!detail) return false;
  if (detail.viewerParticipated) return true;
  const viewerLower = currentUser?.username?.trim().toLowerCase() || "";
  if (viewerLower && Array.isArray(detail.participantUsernames)) {
    if (detail.participantUsernames.some((u) => u.toLowerCase() === viewerLower)) {
      return true;
    }
  }
  if (Array.isArray(detail.posts)) {
    for (const p of detail.posts) {
      if (p.yours) return true;
      if (currentUser && isPostOwnedByCurrentUser(p, currentUser)) return true;
    }
  }
  return false;
}

export function mapDiscourseBadge(raw: any, isFirstTimeGrant = false): GrantedBadge | null {
  if (!raw || typeof raw !== "object") return null;
  const id = Number(raw.id || 0);
  if (!(id > 0)) return null;
  const cached = knownBadgesCache.get(id);
  const badge: GrantedBadge = {
    id,
    name: String(raw.name || cached?.name || `徽章 #${id}`),
    description: String(raw.description || cached?.description || ""),
    longDescription: String(raw.longDescription || cached?.longDescription || ""),
    slug: String(raw.slug || cached?.slug || ""),
    icon: raw.icon ? String(raw.icon) : cached?.icon ?? null,
    imageUrl: raw.imageUrl ? String(raw.imageUrl) : cached?.imageUrl ?? null,
    badgeTypeId: Number(raw.badgeTypeId ?? cached?.badgeTypeId ?? 3),
    badgeGroupingId: Number(raw.badgeGroupingId ?? cached?.badgeGroupingId ?? 0),
    grantCount: Number(raw.grantCount ?? cached?.grantCount ?? 0),
    allowTitle: Boolean(raw.allowTitle ?? cached?.allowTitle ?? false),
    grantedAt: raw.grantedAt ? String(raw.grantedAt).slice(0, 10) : undefined,
    count: Number(raw.count ?? 1),
    isFirstTimeGrant,
  };
  if (badge.name && !badge.name.startsWith("徽章 #")) {
    setBoundedMapEntry(knownBadgesCache, id, badge, MAX_KNOWN_BADGES_CACHE);
  }
  return badge;
}

export function mapDiscoursePostModel(
  p: Record<string, any>,
  fallbackTopicId: number,
  fallbackAuthorBadges?: Map<number, GrantedBadge[]>,
  lastReadPostNumber?: number | null
): PostItemModel {
  const reactions: PostReactionItem[] = Array.isArray(p.reactions)
    ? p.reactions
        .map((r: any) => ({ id: String(r.id || ""), count: Number(r.count || 0) }))
        .filter((r: PostReactionItem) => r.id && r.count > 0)
    : [];
  const currentReaction = p.currentUserReactionId
    ? String(p.currentUserReactionId)
    : p.currentUserUsedMainReaction
      ? "heart"
      : null;
  const hasBoostsField = Boolean(p.hasBoostsField);
  const hasCanBoostField = p.serverCanBoost !== null && p.serverCanBoost !== undefined;
  const boosts: PostBoostItem[] = Array.isArray(p.boosts)
    ? p.boosts.map((b: any) => ({
        id: Number(b.id || 0),
        username: String(b.user?.username || ""),
        displayName: b.user?.name ? String(b.user.name) : undefined,
        avatarTemplate: String(b.user?.avatarTemplate || ""),
        cooked: String(b.cooked || b.raw || ""),
        canDelete: Boolean(b.canDelete),
      }))
    : [];
  const linkCounts: PostLinkCountItem[] = Array.isArray(p.linkCounts)
    ? (() => {
        const seen = new Set<string>();
        const out: PostLinkCountItem[] = [];
        for (const rawLink of p.linkCounts) {
          const url = String(rawLink?.url || "").trim();
          const title = stripHtmlTags(String(rawLink?.title || "")).trim();
          if (!url || !title) continue;
          const internal = Boolean(rawLink?.internal);
          const reflection = Boolean(rawLink?.reflection);
          const parsedTopic = parseInternalTopicLink(url);
          const dedupeKey = parsedTopic
            ? `t:${parsedTopic.topicId}:${reflection ? 1 : 0}`
            : `u:${url}:${reflection ? 1 : 0}`;
          if (seen.has(dedupeKey)) continue;
          seen.add(dedupeKey);
          out.push({
            url,
            title,
            clicks: Number(rawLink?.clicks || 0),
            internal: internal || Boolean(parsedTopic),
            reflection,
            topicId: parsedTopic?.topicId,
            postNumber: parsedTopic?.postNumber,
          });
        }
        return out;
      })()
    : [];

  const userId = Number(p.userId || 0);
  const username = String(p.username || "");
  const avatarTemplate = String(p.avatarTemplate || "");
  if (username && avatarTemplate) {
    setBoundedMapEntry(userAvatarMemoryCache, username.toLowerCase(), avatarTemplate, MAX_USER_AVATAR_MEMORY_CACHE);
  }
  const postNumber = Number(p.postNumber || 1);
  const postType = Number(p.postType || 1);
  const actionCode = p.actionCode ? String(p.actionCode).trim() : "";
  const isSmallAction = postType === 3 || Boolean(actionCode);
  const rawCooked = String(p.cooked || "").trim();
  const isDeletedTombstone =
    Boolean(p.userDeleted) ||
    rawCooked.includes("(帖子已被作者删除)") ||
    rawCooked.includes("（帖子已被作者删除）");
  const cookedHtml =
    !rawCooked && isSmallAction
      ? `<p><em>${p.actionCodeLabel || (actionCode ? localizeSmallActionCode(actionCode) : "话题动态更新")}</em></p>`
      : rawCooked;

  const flairRaw = p.flair && typeof p.flair === "object" ? p.flair : null;
  const flair: FlairInfo | null = flairRaw
    ? {
        url: flairRaw.url ? String(flairRaw.url) : null,
        name: flairRaw.name ? String(flairRaw.name) : null,
        bgColorHex: flairRaw.bgColorHex ? String(flairRaw.bgColorHex) : null,
        fgColorHex: flairRaw.fgColorHex ? String(flairRaw.fgColorHex) : null,
        groupId: flairRaw.groupId != null ? Number(flairRaw.groupId) : null,
      }
    : null;
  const stRaw = p.userStatus && typeof p.userStatus === "object" ? p.userStatus : null;
  const userStatus =
    stRaw && (stRaw.emoji || stRaw.description)
      ? {
          emoji: stRaw.emoji ? String(stRaw.emoji) : null,
          description: stRaw.description ? String(stRaw.description) : null,
        }
      : null;

  const rawRead = typeof p.rawRead === "boolean" ? p.rawRead : undefined;
  const isRead =
    rawRead === true
      ? true
      : lastReadPostNumber != null && lastReadPostNumber > 0
        ? postNumber <= lastReadPostNumber && rawRead !== false
        : rawRead === false
          ? false
          : true;
  const yours = Boolean(p.yours);
  const canLike = yours
    ? false
    : typeof p.serverCanLike === "boolean"
      ? p.serverCanLike
      : undefined;
  const replyUser = p.replyToUser && typeof p.replyToUser === "object" ? p.replyToUser : null;
  const replyToUsername = replyUser?.username ? String(replyUser.username) : null;
  const parsedAuthorBadges: GrantedBadge[] = Array.isArray(p.authorBadges)
    ? p.authorBadges.map((b: any) => mapDiscourseBadge(b, false)).filter((x): x is GrantedBadge => Boolean(x))
    : [];
  const authorBadges =
    parsedAuthorBadges.length > 0 ? parsedAuthorBadges : (fallbackAuthorBadges?.get(userId) ?? []);
  const badgesGranted: GrantedBadge[] = Array.isArray(p.badgesGranted)
    ? p.badgesGranted.map((b: any) => mapDiscourseBadge(b, true)).filter((x): x is GrantedBadge => Boolean(x))
    : [];
  const polls: PostPollModel[] = Array.isArray(p.polls)
    ? p.polls.map((pl: any) => ({
        name: String(pl.name || "poll"),
        type: (pl.pollType === "multiple" || pl.pollType === "number" ? pl.pollType : "regular") as PostPollModel["type"],
        status: (pl.status === "closed" ? "closed" : "open") as PostPollModel["status"],
        results: (
          pl.resultsMode === "on_vote" ||
          pl.resultsMode === "on_close" ||
          pl.resultsMode === "staff_only"
            ? pl.resultsMode
            : "always"
        ) as PostPollModel["results"],
        voters: Number(pl.voters || 0),
        myVotes: Array.isArray(pl.myVotes) ? pl.myVotes.map((v: any) => String(v)) : [],
        min: pl.min != null ? Number(pl.min) : undefined,
        max: pl.max != null ? Number(pl.max) : undefined,
        title: pl.title ? String(pl.title) : undefined,
        public: Boolean(pl.public),
        close: pl.close ? String(pl.close) : undefined,
        canVote: typeof pl.canVote === "boolean" ? pl.canVote : undefined,
        options: Array.isArray(pl.options)
          ? pl.options.map((o: any) => ({
              id: String(o.id || ""),
              html: String(o.html || ""),
              text: String(o.text || ""),
              votes: Number(o.votes || 0),
            }))
          : [],
      }))
    : [];

  return {
    id: Number(p.id || 0),
    topicId: Number(p.topicId || fallbackTopicId),
    postNumber,
    userId,
    username,
    displayName: String(p.displayUsername || p.name || username),
    avatarTemplate,
    animatedAvatar: p.animatedAvatar ? String(p.animatedAvatar) : null,
    primaryGroupName: p.primaryGroupName ? String(p.primaryGroupName) : null,
    userTitle: p.userTitle ? String(p.userTitle) : null,
    titleIsGroup: Boolean(p.titleIsGroup),
    trustLevel: Number(p.trustLevel ?? 1),
    isModerator: Boolean(p.moderator),
    isGroupModerator: Boolean(p.groupModerator || p.categoryGroupModerator),
    isAdmin: Boolean(p.admin),
    flair,
    userStatus,
    iosDeviceName: p.iosDeviceName ? String(p.iosDeviceName).trim() || null : null,
    isTodayBirthday: isTodayMonthDay(p.userBirthdate, false),
    isTodayCakeday: isTodayMonthDay(p.userCakedate, true),
    badgesGranted,
    authorBadges,
    createdAt: String(p.createdAt || ""),
    cookedHtml,
    raw: p.raw ? String(p.raw) : undefined,
    replyCount: Number(p.replyCount || 0),
    replyToPostNumber: p.replyToPostNumber ? Number(p.replyToPostNumber) : null,
    replyToUsername,
    replyToDisplayName: replyUser?.name ? String(replyUser.name) : replyToUsername,
    replyToAvatarTemplate: replyUser?.avatarTemplate
      ? String(replyUser.avatarTemplate)
      : replyToUsername
        ? userAvatarMemoryCache.get(replyToUsername.toLowerCase()) || null
        : null,
    likeCount:
      reactions.reduce((acc, r) => acc + r.count, 0) ||
      Number(p.actionsLikeCount ?? p.likeCount ?? 0),
    liked: Boolean(currentReaction || p.likedByMe),
    isRead,
    currentUserReaction: currentReaction,
    reactions,
    boosts,
    linkCounts,
    canBoost: Boolean(p.canBoost),
    hasBoostsField,
    hasCanBoostField,
    polls,
    bookmarked: Boolean(p.bookmarked),
    bookmarkId: p.bookmarkId ? Number(p.bookmarkId) : null,
    bookmarkName: p.bookmarkName ? String(p.bookmarkName) : null,
    bookmarkReminderAt: p.bookmarkReminderAt ? String(p.bookmarkReminderAt) : null,
    version: Number(p.version || 1),
    updatedAt: p.updatedAt ? String(p.updatedAt) : null,
    canViewEditHistory:
      typeof p.rawCanViewEditHistory === "boolean"
        ? p.rawCanViewEditHistory
        : Number(p.version || 1) > 1,
    editReason: p.editReason ? String(p.editReason) : null,
    canEdit: typeof p.rawCanEdit === "boolean" ? p.rawCanEdit : yours,
    canDelete:
      typeof p.rawCanDelete === "boolean" ? p.rawCanDelete : postNumber > 1 && yours,
    yours,
    canLike,
    isSmallAction,
    actionCode: actionCode || null,
    isDeletedTombstone,
    acceptedAnswer: Boolean(p.acceptedAnswer),
    canAcceptAnswer: Boolean(p.canAcceptAnswer),
    userSignature: typeof p.userSignature === "string" && p.userSignature.trim() ? p.userSignature.trim() : null,
  };
}


export function mapDiscoursePollModel(pl: Record<string, any>): PostPollModel {
  return {
    name: String(pl.name || "poll"),
    type: (pl.pollType === "multiple" || pl.pollType === "number" ? pl.pollType : "regular") as PostPollModel["type"],
    status: (pl.status === "closed" ? "closed" : "open") as PostPollModel["status"],
    results: (
      pl.resultsMode === "on_vote" ||
      pl.resultsMode === "on_close" ||
      pl.resultsMode === "staff_only"
        ? pl.resultsMode
        : "always"
    ) as PostPollModel["results"],
    voters: Number(pl.voters || 0),
    myVotes: Array.isArray(pl.myVotes) ? pl.myVotes.map((v: any) => String(v)) : [],
    min: pl.min != null ? Number(pl.min) : undefined,
    max: pl.max != null ? Number(pl.max) : undefined,
    title: pl.title ? String(pl.title) : undefined,
    isPublic: Boolean(pl.public),
    close: pl.close ? String(pl.close) : undefined,
    canVote: typeof pl.canVote === "boolean" ? pl.canVote : undefined,
    options: Array.isArray(pl.options)
      ? pl.options.map((o: any) => ({
          id: String(o.id || ""),
          html: String(o.html || ""),
          text: String(o.text || ""),
          votes: Number(o.votes || 0),
        }))
      : [],
  };
}


export function mapRawUserActionItem(raw: any): UserActivityItem | null {
  if (!raw || typeof raw !== "object") return null;
  const topicId = Number(raw.topic_id || 0);
  if (!topicId) return null;
  const postNumber = Number(raw.post_number || 1);
  const categoryId = raw.category_id != null ? Number(raw.category_id) : undefined;
  const catMeta = categoryId
    ? getCachedCategories().find((c) => c.id === categoryId)
    : undefined;
  return {
    id: Number(raw.post_id || topicId * 1000 + postNumber),
    topicId,
    postNumber,
    title: stripHtmlTags(String(raw.title || `话题 #${topicId}`)),
    excerpt: raw.excerpt ? stripHtmlTags(String(raw.excerpt)) : "",
    actionType: Number(raw.action_type ?? 5),
    createdAt: String(raw.created_at || ""),
    categoryId,
    categoryName:
      catMeta?.displayName ||
      catMeta?.name ||
      (categoryId ? CANONICAL_NAME_BY_ID.get(categoryId) : undefined),
    categoryColorHex: catMeta?.colorHex,
  };
}


export function mapSiteBadgeList(rawList: any[], isEarned = false): GrantedBadge[] {
  if (!Array.isArray(rawList)) return [];
  const out: GrantedBadge[] = [];
  const seen = new Set<number>();
  for (const item of rawList) {
    const parsed = parseGrantedBadgeObj(item);
    if (parsed && parsed.id > 0 && !seen.has(parsed.id)) {
      seen.add(parsed.id);
      out.push({ ...parsed, isEarned });
    }
  }
  return out;
}


export const DEFAULT_ENABLED_REACTIONS: readonly string[] = [
  "heart",
  "+1",
  "laughing",
  "open_mouth",
  "clap",
  "confetti_ball",
  "hugs",
  "distorted_face",
  "tieba_087",
  "bili_057",
];

export function decodeHtmlEntities(raw: string): string {
  return raw
    .replace(/&quot;|&#34;|&#x22;/gi, '"')
    .replace(/&apos;|&#39;|&#x27;/gi, "'")
    .replace(/&lt;/gi, "<")
    .replace(/&gt;/gi, ">")
    .replace(/&amp;/gi, "&");
}

export function parseJsonMaybeString(raw: unknown): Record<string, any> | null {
  if (raw && typeof raw === "object" && !Array.isArray(raw)) {
    return raw as Record<string, any>;
  }
  if (typeof raw === "string" && raw.trim()) {
    const parsed = safeJson(raw);
    if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
      return parsed as Record<string, any>;
    }
  }
  return null;
}

/**
 * 解析 Discourse 首页 HTML 中 `data-preloaded` 的 `siteSettings.discourse_reactions_enabled_reactions`
 * 与 `discourse_reactions_reaction_for_like`，对齐 FluxDO / CFluxDo 的动态楼层表态白名单逻辑。
 */
export function parseEnabledReactionsFromPreloadedHtml(html: string): string[] | null {
  if (!html || !html.includes("data-preloaded")) return null;
  let preloadedRaw: string | null = null;
  const scriptMatch = html.match(
    /<script[^>]*\bid=["']data-preloaded["'][^>]*>([\s\S]*?)<\/script>/i
  );
  if (scriptMatch && scriptMatch[1]?.trim()) {
    preloadedRaw = scriptMatch[1].trim();
  } else {
    const anchoredAttrMatch = html.match(
      /<[^>]*\bid=["']data-preloaded["'][^>]*\bdata-preloaded=(?:"([^"]+)"|'([^']+)')/i
    );
    const attrMatch =
      anchoredAttrMatch ?? html.match(/\bdata-preloaded=(?:"([^"]+)"|'([^']+)')/i);
    const encoded = attrMatch?.[1] ?? attrMatch?.[2];
    if (encoded) {
      preloadedRaw = decodeHtmlEntities(encoded);
    }
  }
  if (!preloadedRaw) return null;

  const preloaded = parseJsonMaybeString(preloadedRaw);
  const siteSettings = parseJsonMaybeString(preloaded?.siteSettings);
  const rawEnabled = siteSettings?.discourse_reactions_enabled_reactions;
  if (typeof rawEnabled !== "string" || !rawEnabled.trim()) return null;

  const rawLike =
    typeof siteSettings?.discourse_reactions_reaction_for_like === "string"
      ? siteSettings.discourse_reactions_reaction_for_like.trim().replace(/^:|:$/g, "")
      : "";
  const likeId = rawLike || "heart";
  const ordered: string[] = [];
  const seen = new Set<string>();
  const push = (id: string) => {
    const clean = id.trim().replace(/^:|:$/g, "");
    if (!clean) return;
    const key = clean.toLowerCase();
    if (seen.has(key)) return;
    seen.add(key);
    ordered.push(clean);
  };
  push(likeId);
  for (const part of rawEnabled.split("|")) {
    push(part);
  }
  return ordered.length > 0 ? ordered : null;
}


export function parseCssCustomPropInt(styleAttr: string | null | undefined, varName: string): number {
  if (!styleAttr) return 0;
  const m = styleAttr.match(new RegExp(`${varName}\\s*:\\s*([0-9.]+)`));
  return m ? Math.round(Number(m[1]) || 0) : 0;
}

export function parseFirstIntInText(raw: string | null | undefined): number {
  if (!raw) return 0;
  const cleaned = raw.replace(/[,，]/g, "").trim();
  const m = cleaned.match(/-?\d+/);
  return m ? Number(m[0]) || 0 : 0;
}


export function parseConnectHtml(
  htmlContent: string,
  fallbackUsername?: string,
  fallbackSummary?: ConnectBaselineSummary
): ConnectTrustLevelReport | null {
  if (
    !htmlContent ||
    (!htmlContent.includes("tl3-ring") &&
      !htmlContent.includes("tl3-bar-item") &&
      !htmlContent.includes("empty-state") &&
      !htmlContent.includes("card-title") &&
      !/<table/i.test(htmlContent))
  ) {
    return null;
  }

  const doc = new DOMParser().parseFromString(htmlContent, "text/html");
  const titleEl = doc.querySelector("h2.card-title, .card-title");
  let title = (titleEl?.textContent || "").trim();
  if (!title) {
    const headingMatch = Array.from(doc.querySelectorAll("h1, h2, h3")).find((h) =>
      /信任(?:等级|级别)/.test(h.textContent || "")
    );
    title = (headingMatch?.textContent || "").trim() || "信任级别 3 的要求";
  }

  const subEl = doc.querySelector(".card-subtitle");
  const rawSubtitle = (subEl?.textContent || "").trim() || "过去 100 天内的数据";
  const cleanUser = (fallbackUsername || "").trim().replace(/^@/, "");
  const subtitle =
    cleanUser && !rawSubtitle.includes("@")
      ? `@${cleanUser} · ${rawSubtitle}`
      : rawSubtitle;
  const periodMatch = rawSubtitle.match(/(\d+)\s*(?:天|days)/i);
  const periodDays = periodMatch ? Number(periodMatch[1]) || 100 : 100;

  const badgeEl = doc.querySelector("span[class*='badge'], .badge");
  const badgeClasses = badgeEl?.getAttribute("class") || "";
  const badgeText =
    (badgeEl?.textContent || "").trim() ||
    (htmlContent.includes("符合信任") || htmlContent.includes("已达到")
      ? "已达到"
      : "Connect 实时数据");

  const metrics: ConnectMetricItem[] = [];
  const makeItem = (
    label: string,
    cur: number,
    target: number,
    dispCur: string,
    dispTarget: string,
    isMet: boolean,
    kind: ConnectMetricItem["kind"]
  ): ConnectMetricItem => ({
    label,
    currentValue: cur,
    targetValue: target,
    displayCurrent: dispCur,
    displayTarget: dispTarget,
    isMet,
    progress: target > 0 ? Math.max(0, Math.min(1, cur / target)) : isMet ? 1 : 0,
    kind,
  });

  // 1. 环形指标 (.tl3-ring)
  doc.querySelectorAll(".tl3-ring").forEach((ring) => {
    const label = (ring.querySelector(".tl3-ring-label")?.textContent || "").trim();
    const circle = ring.querySelector(".tl3-ring-circle");
    const style = circle?.getAttribute("style") || "";
    const curText = (ring.querySelector(".tl3-ring-current")?.textContent || "").trim();
    const cssVal = parseCssCustomPropInt(style, "--val");
    const cur = curText ? parseFirstIntInText(curText) : cssVal;
    const max = Math.max(1, parseCssCustomPropInt(style, "--max"));
    const isMet = Boolean(circle?.classList.contains("met")) || cur >= max;
    if (label) {
      metrics.push(makeItem(label, cur, max, String(cur), String(max), isMet, "ring"));
    }
  });

  // 2. 条形指标 (.tl3-bar-item)
  doc.querySelectorAll(".tl3-bar-item").forEach((bar) => {
    const label = (bar.querySelector(".tl3-bar-label")?.textContent || "").trim();
    const nums = (bar.querySelector(".tl3-bar-nums")?.textContent || "").trim();
    const fill = bar.querySelector(".tl3-bar-fill");
    const style = fill?.getAttribute("style") || "";
    const cssVal = parseCssCustomPropInt(style, "--val");
    const cssMax = Math.max(1, parseCssCustomPropInt(style, "--max"));
    const parsedNum = parseFirstIntInText(nums);
    const cur = parsedNum > 0 ? parsedNum : cssVal;
    const isMet = Boolean(fill?.classList.contains("met")) || cur >= cssMax;
    if (label) {
      metrics.push(makeItem(label, cur, cssMax, String(cur), String(cssMax), isMet, "bar"));
    }
  });

  // 3. 举报/违规上限配额 (.tl3-quota-card)
  doc.querySelectorAll(".tl3-quota-card").forEach((card) => {
    const label = (card.querySelector(".tl3-quota-label")?.textContent || "").trim();
    const nums = (card.querySelector(".tl3-quota-nums")?.textContent || "").trim();
    const m = nums.match(/(\d+)\s*\/\s*(\d+)/);
    if (label && m) {
      const cur = Number(m[1]) || 0;
      const limit = Number(m[2]) || 0;
      metrics.push({
        label,
        currentValue: cur,
        targetValue: limit,
        displayCurrent: String(cur),
        displayTarget: String(limit),
        isMet: cur <= limit,
        progress: limit > 0 ? Math.max(0, Math.min(1, cur / limit)) : 0,
        kind: "quota",
      });
    }
  });

  // 4. 合规记录状态卡片（优先 `.tl3-veto-item` 正反面卡片，兜底 `.tl3-status-card` · 过去 6 个月）
  doc.querySelectorAll(".tl3-veto-item").forEach((vetoEl) => {
    const isMet = !vetoEl.classList.contains("unmet");
    const face =
      (isMet ? vetoEl.querySelector(".tl3-veto-front") : vetoEl.querySelector(".tl3-veto-back")) ||
      vetoEl.querySelector(".tl3-veto-front") ||
      vetoEl;
    const rawLabel = (face?.querySelector(".tl3-veto-label")?.textContent || "").trim();
    const normalizedLabel = rawLabel.includes("禁言")
      ? "被禁言"
      : rawLabel.includes("封禁")
        ? "被封禁"
        : rawLabel;
    if (!normalizedLabel || metrics.some((m) => m.label === normalizedLabel)) return;
    const sub = (face?.querySelector(".tl3-veto-desc")?.textContent || "").trim() || "过去 6 个月";
    const valStr = (face?.querySelector(".tl3-veto-value")?.textContent || "").trim();
    const count = parseFirstIntInText(valStr);
    metrics.push({
      label: normalizedLabel,
      currentValue: count,
      targetValue: 0,
      displayCurrent: valStr || String(count),
      displayTarget: "0",
      isMet: isMet && count === 0,
      progress: isMet && count === 0 ? 1 : 0,
      kind: "status",
      sublabel: sub,
    });
  });

  const parsePenaltyStatusCard = (targetLabel: "被禁言" | "被封禁") => {
    if (metrics.some((m) => m.label === targetLabel)) return true;
    const candidates = Array.from(doc.querySelectorAll("div, span, strong, p, td")).filter(
      (el) => el.children.length === 0 && (el.textContent || "").trim() === targetLabel
    );
    for (const leaf of candidates) {
      let curEl: HTMLElement | null = leaf.parentElement;
      for (let depth = 0; depth < 4 && curEl; depth += 1) {
        const rawText = (curEl.textContent || "").replace(/\s+/g, " ").trim();
        if (rawText.length > 80) break;
        const periodSubMatch = rawText.match(/(?:过去|近)\s*\d+\s*个?(?:月|天)/);
        const stripped = rawText
          .replace(targetLabel, " ")
          .replace(/(?:过去|近)\s*\d+\s*个?(?:月|天)/g, " ")
          .trim();
        const numMatches = stripped.match(/\b\d+\b/g);
        if (numMatches && numMatches.length > 0) {
          const count = Number(numMatches[numMatches.length - 1]) || 0;
          const cls = (curEl.getAttribute("class") || "").toLowerCase();
          const explicitlyBad =
            cls.includes("unmet") || cls.includes("danger") || cls.includes("fail");
          metrics.push({
            label: targetLabel,
            currentValue: count,
            targetValue: 0,
            displayCurrent: String(count),
            displayTarget: "0",
            isMet: !explicitlyBad && count === 0,
            progress: count === 0 ? 1 : 0,
            kind: "status",
            sublabel: periodSubMatch ? periodSubMatch[0] : "过去 6 个月",
          });
          return true;
        }
        curEl = curEl.parentElement;
      }
    }
    return false;
  };
  const foundSilence = parsePenaltyStatusCard("被禁言");
  const foundBan = parsePenaltyStatusCard("被封禁");

  // 5. 经典表格布局兜底 (<table><tr><td>)
  if (metrics.length === 0) {
    doc.querySelectorAll("tr").forEach((tr) => {
      const tds = Array.from(tr.querySelectorAll("td"));
      if (tds.length >= 3) {
        const rawLabel = (tds[0].textContent || "").trim();
        const rawCur = (tds[1].textContent || "").trim();
        const rawTarget = (tds[2].textContent || "").trim();
        const curVal = parseFirstIntInText(rawCur);
        const targetVal = parseFirstIntInText(rawTarget);
        if (rawLabel && !rawLabel.includes("项目")) {
          if (rawLabel.includes("禁言") || rawLabel.includes("封禁")) {
            metrics.push({
              label: rawLabel.includes("禁言") ? "被禁言" : "被封禁",
              currentValue: curVal,
              targetValue: 0,
              displayCurrent: String(curVal),
              displayTarget: "0",
              isMet: curVal === 0,
              progress: curVal === 0 ? 1 : 0,
              kind: "status",
              sublabel: "过去 6 个月",
            });
          } else if (targetVal > 0) {
            const td1Html = tds[1].outerHTML.toLowerCase();
            const trHtml = tr.outerHTML.toLowerCase();
            const isUnmet = td1Html.includes("red") || trHtml.includes("unmet");
            const isMet = td1Html.includes("green") ? true : isUnmet ? false : curVal >= targetVal;
            metrics.push(
              makeItem(
                rawLabel,
                curVal,
                targetVal,
                rawCur || String(curVal),
                rawTarget || String(targetVal),
                isMet,
                "bar"
              )
            );
          }
        }
      }
    });
  }

  // 6. 解析已登录低等级用户 `div.card.empty-state`（Lv.0 / Lv.1 尚未进入 TL3 周期表），生成真实晋升进度条
  if (metrics.length === 0) {
    const emptyCard = doc.querySelector("div.card.empty-state, .empty-state");
    const hasLoginTrigger = Boolean(
      doc.querySelector(
        'a[href*="/login"], a[href*="/oauth"], a[href*="/auth"], a[href*="/oidc"], form[action*="/login"]'
      )
    );
    if (emptyCard && !hasLoginTrigger) {
      const paragraphs = Array.from(emptyCard.querySelectorAll("p"))
        .map((p) => (p.textContent || "").trim())
        .filter(Boolean);
      const allEmptyText = [title, ...paragraphs].join(" ");
      const lvlMatch =
        allEmptyText.match(/当前\s*(\d+)\s*级/) ||
        allEmptyText.match(/当前信任(?:等级|级别)[:：]?\s*(\d+)/) ||
        allEmptyText.match(/(\d+)\s*级用户/);
      const parsedLevel = lvlMatch ? Number(lvlMatch[1]) : fallbackSummary?.trustLevel;
      if (parsedLevel === 0 || parsedLevel === 1) {
        const readMinutes = Math.floor((fallbackSummary?.timeReadSeconds ?? 0) / 60);
        const mkReq = (label: string, cur: number, target: number, suffix = ""): ConnectMetricItem =>
          makeItem(label, cur, target, `${cur}${suffix}`, `${target}${suffix}`, cur >= target, "bar");
        const reqMetrics =
          parsedLevel === 0
            ? [
                mkReq("浏览话题", fallbackSummary?.topicsEntered ?? 0, 5),
                mkReq("已读帖子", fallbackSummary?.postsReadCount ?? 0, 30),
                mkReq("阅读时间", readMinutes, 10, " 分钟"),
              ]
            : [
                mkReq("访问天数", fallbackSummary?.daysVisited ?? 0, 15, " 天"),
                mkReq("送出赞", fallbackSummary?.likesGiven ?? 0, 1),
                mkReq("获赞", fallbackSummary?.likesReceived ?? 0, 1),
                mkReq("发表回复", fallbackSummary?.postCount ?? 0, 3),
                mkReq("浏览话题", fallbackSummary?.topicsEntered ?? 0, 20),
                mkReq("已读帖子", fallbackSummary?.postsReadCount ?? 0, 100),
                mkReq("阅读时间", readMinutes, 60, " 分钟"),
              ];
        const rawSub = paragraphs[0] || `当前 ${parsedLevel} 级，达到 2 级后解锁 100 天保级详情面板`;
        const subWithUser =
          cleanUser && !rawSub.includes("@") ? `@${cleanUser} · ${rawSub}` : rawSub;
        const footer = paragraphs.slice(1).join(" ") || undefined;
        return {
          title,
          subtitle: subWithUser,
          statusBadgeText: `Lv.${parsedLevel} → Lv.${parsedLevel + 1} 晋升进度`,
          isQualified: Boolean(fallbackSummary) && reqMetrics.every((m) => m.isMet),
          timePeriodDays: 100,
          metrics: reqMetrics,
          isLiveConnectData: true,
          footerSummary: footer,
        };
      }
    }
  }

  if (metrics.length === 0) return null;

  const lowerBadge = `${badgeClasses} ${badgeText}`.toLowerCase();
  const explicitlyUnqualified =
    lowerBadge.includes("不符合") ||
    lowerBadge.includes("未达") ||
    lowerBadge.includes("danger") ||
    lowerBadge.includes("unmet") ||
    lowerBadge.includes("fail");
  const explicitlyQualified =
    !explicitlyUnqualified &&
    (lowerBadge.includes("符合") ||
      lowerBadge.includes("已达") ||
      lowerBadge.includes("success") ||
      lowerBadge.includes("met"));

  const isQualified = explicitlyQualified
    ? true
    : explicitlyUnqualified
      ? false
      : metrics.every((m) => m.isMet);

  // 若为现代 TL3 卡片布局但部分精简片段未包含禁言/封禁节点且整体已达标，补齐标准 0 次状态卡保持与 Web 端一致
  const hasTl3ModernLayout = metrics.some((m) => m.kind === "ring" || m.kind === "quota");
  if (hasTl3ModernLayout && isQualified) {
    if (!foundSilence && !metrics.some((m) => m.label === "被禁言")) {
      metrics.push({
        label: "被禁言",
        currentValue: 0,
        targetValue: 0,
        displayCurrent: "0",
        displayTarget: "0",
        isMet: true,
        progress: 1,
        kind: "status",
        sublabel: "过去 6 个月",
      });
    }
    if (!foundBan && !metrics.some((m) => m.label === "被封禁")) {
      metrics.push({
        label: "被封禁",
        currentValue: 0,
        targetValue: 0,
        displayCurrent: "0",
        displayTarget: "0",
        isMet: true,
        progress: 1,
        kind: "status",
        sublabel: "过去 6 个月",
      });
    }
  }

  let footerSummary: string | undefined;
  const bodyText = (doc.body?.textContent || "").replace(/\s+/g, " ");
  const summaryMatch = bodyText.match(
    /((?:已达到|尚未达到|未达到|符合|不符合)[^。！!\n]*信任(?:级别|等级)\s*\d+[^。！!\n]*[。！!]?)/
  );
  if (summaryMatch) {
    footerSummary = summaryMatch[1].trim();
  } else if (hasTl3ModernLayout) {
    footerSummary = isQualified
      ? "已达到信任级别 3 要求，请保持。"
      : "尚未达到信任级别 3 要求，请继续保持活跃。";
  }

  return {
    title,
    subtitle,
    statusBadgeText: badgeText,
    isQualified,
    timePeriodDays: periodDays,
    metrics,
    isLiveConnectData: true,
    footerSummary,
  };
}

export function stripHtmlTags(s: string): string {
  return stripHtmlEntities(s.replace(/<[^>]*>/g, " ").replace(/\s+/g, " ").trim());
}

export function stripHtmlEntities(s: string): string {
  return s
    .replace(/&amp;/g, "&")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/&hellip;/g, "…")
    .replace(/&nbsp;/g, " ");
}

/* ==================== 7. 浏览历史（服务端 /read.json + 本地富元数据缓存）与客户端静默更新 ==================== */

