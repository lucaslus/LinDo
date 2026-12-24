// @contract
// Owned state:    none (stateless Discourse write/reaction/bookmark/moderation operations)
// Inputs/Events:  togglePostReaction, sendPostBoost, publishTopic, publishReply, updateExistingPost
// Forbidden:      auto-retrying unconfirmed write mutations
// Log tag:        [desktop.posts]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/boostEligibility.test.ts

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
import { mapDiscoursePollModel, mapDiscoursePostModel } from "../mappers/discourseMappers";
import { clearTopicDetailCache } from "../cache/topicDetailCache";

export async function togglePostReaction(postId: number, reactionId = "heart"): Promise<PostItemModel | null> {
  try {
    const res = await LindoDiscourseClient.togglePostReaction({
      postId,
      reactionId,
      allowCoreLikeFallback: false,
    });
    if (res?.post) {
      return mapDiscoursePostModel(res.post as Record<string, any>, Number(res.post.topicId || 0));
    }
    return null;
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "表态失败，请稍后重试");
  }
}

/**
 * 标准 Discourse 核心点赞（经统一 Rust `toggle_core_post_like` 状态机）。
 */
export async function toggleCorePostLike(
  postId: number,
  wasLiked: boolean
): Promise<PostItemModel | null> {
  if (!postId || postId <= 0) return null;
  try {
    const res = await LindoDiscourseClient.toggleCorePostLike(postId, wasLiked);
    if (res?.post && Number(res.post.postNumber || 0) > 0) {
      return mapDiscoursePostModel(res.post as Record<string, any>, Number(res.post.topicId || 0));
    }
    return null;
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "点赞操作失败，请稍后重试");
  }
}

/**
 * 权威判定某楼层/回复是否属于当前登录用户：
 * 优先尊重 Discourse 服务端下发的 `yours === true`，再回退 `userId` / `username` 匹配，
 * 避免用户信息尚未同步或大小写差异导致误判。
 */
export function isPostOwnedByCurrentUser(
  post: Pick<PostItemModel, "yours" | "userId" | "username">,
  currentUser?: Pick<UserProfile, "userId" | "username"> | null
): boolean {
  if (post.yours === true) return true;
  if (currentUser?.userId && currentUser.userId > 0 && post.userId && post.userId > 0) {
    return post.userId === currentUser.userId;
  }
  return Boolean(
    currentUser?.username &&
      post.username &&
      post.username.toLowerCase() === currentUser.username.toLowerCase()
  );
}

/**
 * 权威判定某楼层/回复的点赞与表情回应按钮是否应置灰拦截：
 * 本人帖子、已删除墓碑帖、系统小动作帖、已归档话题或服务端显式拒绝点赞且当前未表态时，
 * 直接在 UI 层面禁用拦截，避免点击后触发 Discourse 403 `You are not allowed...` 报错。
 */
export function isPostReactionBlocked(params: {
  post: Pick<
    PostItemModel,
    | "yours"
    | "userId"
    | "username"
    | "isDeletedTombstone"
    | "isSmallAction"
    | "canLike"
    | "liked"
    | "currentUserReaction"
  >;
  currentUser?: Pick<UserProfile, "userId" | "username"> | null;
  topicArchived?: boolean;
}): boolean {
  const { post, currentUser, topicArchived } = params;
  if (isPostOwnedByCurrentUser(post, currentUser)) return true;
  if (post.isDeletedTombstone || post.isSmallAction || topicArchived) return true;
  const hasMyReaction = Boolean(post.currentUserReaction || post.liked);
  if (post.canLike === false && !hasMyReaction) return true;
  return false;
}

/**
 * 权威判定某楼层是否应当展示小火箭短评 (`discourse-boosts`) 入口：
 * 仅当当前用户已登录、非本人楼层、非删除/系统小动作楼层、话题未归档、
 * 服务端 `can_boost === true`（未达每楼上限、未被禁言、插件启用）且本人尚未发过短评时才展示。
 */
export function canShowPostBoostAction(params: {
  isAuthorized: boolean;
  isOwnPost: boolean;
  isDeletedTombstone?: boolean;
  isSmallAction?: boolean;
  topicArchived?: boolean;
  canBoost?: boolean;
  hasMyBoost: boolean;
}): boolean {
  return (
    params.isAuthorized &&
    !params.isOwnPost &&
    !params.isDeletedTombstone &&
    !params.isSmallAction &&
    !params.topicArchived &&
    params.canBoost === true &&
    !params.hasMyBoost
  );
}

/**
 * 识别发送短评时的服务端拒绝原因（如并发场景下短评恰好达到上限）：
 * 当 `disableCanBoost = true` 时调用方应立即隐藏该楼层短评按钮与输入条，避免重复碰壁。
 */
export function classifyBoostSubmitFailure(err: unknown): {
  disableCanBoost: boolean;
  message: string;
} {
  if (err instanceof SiteError && err.isAuthRequired) {
    return { disableCanBoost: false, message: "站点未识别本次登录，短评未发送。文字已保留，可稍后重试。" };
  }
  const raw = String((err as any)?.message || err || "").trim();
  const lower = raw.toLowerCase();
  if (
    lower.includes("maximum number of boosts") ||
    lower.includes("post_boost_limit_reached") ||
    lower.includes("reached the maximum") ||
    raw.includes("短评已达上限") ||
    raw.includes("达到上限")
  ) {
    return { disableCanBoost: true, message: "该楼层短评已达上限" };
  }
  if (
    lower.includes("already boosted") ||
    lower.includes("already_boosted") ||
    raw.includes("已经发过短评") ||
    raw.includes("已发过短评")
  ) {
    return { disableCanBoost: true, message: "你已发过短评" };
  }
  if (
    lower.includes("cannot boost") ||
    lower.includes("not allowed to boost") ||
    lower.includes("can_boost")
  ) {
    return { disableCanBoost: true, message: "当前楼层暂不支持发短评" };
  }
  return { disableCanBoost: false, message: raw || "发送短评失败" };
}

/**
 * Sends a Discourse Boost via unified Rust `create_post_boost`.
 */
export async function sendPostBoost(
  postId: number,
  content: string,
  opts?: { topicId?: number; refererUrl?: string }
): Promise<PostBoostItem | null> {
  const trimmed = content.trim();
  const rawRef = opts?.refererUrl?.trim();
  const cleanReferer =
    rawRef && rawRef.startsWith("https://linux.do/")
      ? rawRef
      : opts?.topicId && opts.topicId > 0
        ? `https://linux.do/t/topic/${opts.topicId}`
        : "https://linux.do/";
  try {
    const res = await LindoDiscourseClient.createPostBoost({
      postId,
      raw: trimmed,
      referer: cleanReferer,
    });
    const b = (res?.boost as Record<string, any> | null) ?? null;
    if (!b || !(Number(b.id) > 0)) return null;
    const u = (b.user as Record<string, any> | null) ?? null;
    return {
      id: Number(b.id),
      username: String(u?.username || ""),
      displayName: u?.name ? String(u.name) : undefined,
      avatarTemplate: String(u?.avatarTemplate || ""),
      cooked: String(b.cooked || trimmed),
      canDelete: true,
    };
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "发送短评失败");
  }
}

export async function deletePostBoost(boostId: number): Promise<void> {
  try {
    await LindoDiscourseClient.deletePostBoost(boostId);
    clearTopicDetailCache();
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "删除短评失败");
  }
}

export async function deletePostFloor(postId: number): Promise<void> {
  try {
    await LindoDiscourseClient.deletePost(postId);
    clearTopicDetailCache();
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "删除回复失败");
  }
}

export async function acceptPostSolution(postId: number, accept = true): Promise<void> {
  try {
    if (accept) {
      await LindoDiscourseClient.acceptSolution(postId);
    } else {
      await LindoDiscourseClient.unacceptSolution(postId);
    }
    clearTopicDetailCache();
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "操作解决方案失败");
  }
}

/**
 * 举报违规楼层 (`POST /post_actions.json`)
 * `flagTypeId`: 8=垃圾广告, 4=不当内容, 3=偏离主题, 7=其他问题（上报版主，需附带说明）
 */
export async function flagPost(
  postId: number,
  flagTypeId: 3 | 4 | 7 | 8,
  message?: string
): Promise<void> {
  try {
    await LindoDiscourseClient.flagPost(postId, flagTypeId, message?.trim() || "");
    clearTopicDetailCache();
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "举报失败");
  }
}

export async function voteInPoll(
  postId: number,
  pollName: string,
  options: string[]
): Promise<{ poll: PostPollModel | null; myVotes: string[] }> {
  try {
    const res = await LindoDiscourseClient.voteInPoll(postId, pollName, options);
    const myVotes = Array.isArray(res?.vote) ? res.vote.map((v) => String(v)) : options;
    const parsed = res?.poll ? mapDiscoursePollModel(res.poll as Record<string, any>) : null;
    return { poll: parsed, myVotes };
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "投票失败，请稍后重试");
  }
}

export async function removePollVote(
  postId: number,
  pollName: string
): Promise<PostPollModel | null> {
  try {
    const res = await LindoDiscourseClient.removePollVote(postId, pollName);
    return res?.poll ? mapDiscoursePollModel(res.poll as Record<string, any>) : null;
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "撤回投票失败，请稍后重试");
  }
}

export async function setTopicNotificationLevel(topicId: number, level: number): Promise<void> {
  try {
    await LindoDiscourseClient.setTopicNotificationLevel(topicId, level);
    clearTopicDetailCache();
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "设置通知级别失败");
  }
}

export async function togglePostBookmark(
  postId: number,
  existingBookmarkId?: number | null
): Promise<number | null> {
  try {
    if (existingBookmarkId) {
      await LindoDiscourseClient.deleteBookmark(existingBookmarkId);
      return null;
    }
    const res = await LindoDiscourseClient.saveBookmark({
      bookmarkableId: postId,
      bookmarkableType: "Post",
    });
    const id = Number(res?.id || 0);
    if (!(id > 0)) throw new SiteError("未收到书签编号，请刷新收藏列表确认");
    return id;
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "书签操作失败");
  }
}

export async function deleteBookmarkById(bookmarkId: number): Promise<void> {
  try {
    await LindoDiscourseClient.deleteBookmark(bookmarkId);
    clearTopicDetailCache();
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "取消收藏失败");
  }
}

export async function removeTopicBookmarks(topicId: number): Promise<void> {
  try {
    await LindoDiscourseClient.removeTopicBookmarks(topicId);
    clearTopicDetailCache();
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "取消收藏失败");
  }
}

export async function openOrCreateDirectMessageChannel(
  targetUsername: string
): Promise<{ id: number; rawChannel: any }> {
  const clean = targetUsername.trim().replace(/^[@＠]+/, "").trim();
  if (!clean) throw new SiteError("目标用户名无效");
  try {
    const res = await LindoDiscourseClient.openDirectChatChannel({ targetUsername: clean });
    const id = Number(res?.id || 0);
    if (!(id > 0)) {
      throw new SiteError("无法向该用户发起聊天");
    }
    return { id, rawChannel: res?.channel };
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "无法向该用户发起聊天");
  }
}

export async function saveBookmarkWithDetails(params: {
  postId: number;
  bookmarkableType?: "Post" | "Topic";
  existingBookmarkId?: number | null;
  name?: string;
  reminderAt?: string | null;
  autoDeletePreference?: number;
}): Promise<{ id: number; name?: string | null; reminderAt?: string | null }> {
  const cleanName = (params.name || "").trim();
  try {
    const res = await LindoDiscourseClient.saveBookmark({
      bookmarkableId: params.postId,
      bookmarkableType: params.bookmarkableType === "Topic" ? "Topic" : "Post",
      existingBookmarkId: params.existingBookmarkId ?? null,
      name: cleanName,
      reminderAt: params.reminderAt ?? null,
      autoDeletePreference: params.autoDeletePreference ?? 3,
      includeEmptyName: true,
    });
    const id = Number(res?.id || params.existingBookmarkId || 0);
    if (!(id > 0)) throw new SiteError("未收到书签编号，请刷新收藏列表确认");
    return {
      id,
      name: cleanName || null,
      reminderAt: params.reminderAt || null,
    };
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "保存书签失败");
  }
}

export async function fetchPostRevision(
  postId: number,
  revision?: number
): Promise<PostRevisionDetail> {
  try {
    const data = await LindoDiscourseClient.fetchPostRevisions(postId, revision);
    return {
      postId,
      currentRevision: Number(data.currentRevision ?? revision ?? 2),
      previousRevision: data.previousRevision != null ? Number(data.previousRevision) : null,
      nextRevision: data.nextRevision != null ? Number(data.nextRevision) : null,
      versionCount: Number(data.versionCount ?? data.currentRevision ?? 2),
      username: String(data.username || ""),
      displayName: data.displayName ? String(data.displayName) : undefined,
      avatarTemplate: String(data.avatarTemplate || ""),
      createdAt: String(data.createdAt || ""),
      editReason: data.editReason ? String(data.editReason) : null,
      bodyChangesHtml: data.bodyChangesHtml ? String(data.bodyChangesHtml) : null,
      titleChangesHtml: data.titleChangesHtml ? String(data.titleChangesHtml) : null,
    };
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "加载编辑历史失败");
  }
}

export async function fetchPostReactionUsers(postId: number): Promise<ReactionUserGroup[]> {
  try {
    const res = await LindoDiscourseClient.fetchReactionUsers(postId);
    return (res.groups ?? [])
      .map((g: any) => ({
        id: String(g?.id || "heart"),
        count: Number(g?.count || g?.users?.length || 0),
        users: Array.isArray(g?.users)
          ? g.users
              .filter((u: any) => Boolean(u?.username))
              .map((u: any) => ({
                username: String(u.username),
                name: u.name ? String(u.name) : undefined,
                avatarTemplate: String(u.avatarTemplate || ""),
              }))
          : [],
      }))
      .filter((g) => g.users.length > 0 || g.count > 0);
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "加载表态用户失败");
  }
}

export async function fetchPollVoters(
  postId: number,
  pollName: string,
  optionId: string,
  page = 1
): Promise<PollVoterItem[]> {
  try {
    const res = await LindoDiscourseClient.fetchPollVoters(postId, pollName, optionId, page);
    return (res.voters ?? [])
      .filter((u: any) => Boolean(u?.username))
      .map((u: any) => ({
        username: String(u.username),
        name: u.name ? String(u.name) : undefined,
        avatarTemplate: String(u.avatarTemplate || ""),
      }));
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "加载投票成员失败");
  }
}

export async function inviteUserToPm(topicId: number, username: string): Promise<void> {
  const clean = username.trim().replace(/^@/, "");
  if (!clean) throw new Error("请输入用户名");
  try {
    await LindoDiscourseClient.invitePmUser(topicId, clean);
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "邀请成员失败");
  }
}

export async function removeUserFromPm(topicId: number, username: string): Promise<void> {
  const clean = username.trim().replace(/^@/, "");
  if (!clean) return;
  try {
    await LindoDiscourseClient.removePmUser(topicId, clean);
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "移除成员失败");
  }
}

// Real dwell-time ScreenTrack engine (`src/lib/screenTrack.ts`) backed by unified Rust `send_topic_timings`.

export async function fetchPostRawMarkdown(postId: number): Promise<string> {
  try {
    const res = await LindoDiscourseClient.fetchPostRaw(postId);
    const raw = res?.raw;
    if (typeof raw !== "string" || !raw.trim()) {
      throw new SiteError("无法读取原帖正文，请重新打开编辑器");
    }
    return raw;
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "无法读取原帖正文，请重新打开编辑器");
  }
}

export async function publishTopic(params: {
  title: string;
  raw: string;
  categoryId: number;
  tags: string[];
  typingDurationMs?: number;
  composerOpenDurationMs?: number;
}): Promise<{ topicId: number; pendingReview: boolean }> {
  const openMs = Math.max(1200, Math.round(params.composerOpenDurationMs ?? 3200));
  const typingMs = Math.max(800, Math.min(openMs, Math.round(params.typingDurationMs ?? 2100)));
  try {
    const res = await LindoDiscourseClient.createTopic({
      title: params.title.trim(),
      raw: params.raw,
      categoryId: params.categoryId,
      tags: params.tags,
      archetype: "regular",
      isWarning: false,
      draftKey: "new_topic",
      typingDurationMs: typingMs,
      composerOpenDurationMs: openMs,
      referer: "https://linux.do/latest",
    });
    if (res?.enqueued) {
      return { topicId: 0, pendingReview: true };
    }
    const topicId = Number(res?.topicId || 0);
    if (!(topicId > 0)) throw new SiteError("未收到发帖回执，请先查看话题列表再决定是否重发");
    return { topicId, pendingReview: false };
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "发布话题失败，请稍后重试");
  }
}

export async function publishReply(params: {
  topicId: number;
  raw: string;
  replyToPostNumber?: number;
  typingDurationMs?: number;
  composerOpenDurationMs?: number;
}): Promise<{ post: PostItemModel | null; pendingReview: boolean }> {
  const openMs = Math.max(1000, Math.round(params.composerOpenDurationMs ?? 2800));
  const typingMs = Math.max(600, Math.min(openMs, Math.round(params.typingDurationMs ?? 1800)));
  try {
    const res = await LindoDiscourseClient.createReply({
      topicId: params.topicId,
      raw: params.raw,
      replyToPostNumber: params.replyToPostNumber,
      archetype: "regular",
      isWarning: false,
      draftKey: `topic_${params.topicId}`,
      typingDurationMs: typingMs,
      composerOpenDurationMs: openMs,
      referer: `https://linux.do/t/topic/${params.topicId}`,
    });
    if (res?.enqueued) {
      return { post: null, pendingReview: true };
    }
    if (!res?.post) throw new SiteError("未收到回复回执，请先查看话题再决定是否重发");
    return {
      post: mapDiscoursePostModel(res.post as Record<string, any>, params.topicId),
      pendingReview: false,
    };
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "发布回复失败，请稍后重试");
  }
}

export async function updateTopicMetadata(
  topicId: number,
  changes: { title?: string; categoryId?: number; tags?: string[] }
): Promise<string | undefined> {
  try {
    const res = await LindoDiscourseClient.updateTopicMetadata({
      topicId,
      title: changes.title,
      categoryId: changes.categoryId,
      tags: changes.tags,
      includeCategoryAndTags: changes.categoryId !== undefined || changes.tags !== undefined,
    });
    clearTopicDetailCache();
    return res?.title;
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "更新话题信息失败");
  }
}

export async function updateExistingPost(params: {
  postId: number;
  topicId: number;
  raw: string;
  editReason?: string;
}): Promise<PostItemModel> {
  try {
    const res = await LindoDiscourseClient.updatePost({
      postId: params.postId,
      topicId: params.topicId,
      raw: params.raw,
      editReason: params.editReason,
      referer: `https://linux.do/t/topic/${params.topicId}`,
    });
    if (!res?.post) throw new SiteError("未收到修改回执，请先查看原帖确认");
    return mapDiscoursePostModel(res.post as Record<string, any>, params.topicId);
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "修改帖子失败，请稍后重试");
  }
}

/* ==================== 8. 私信中心、云端草稿、关注与粉丝、徽章与个人资料 ==================== */

