// @contract
// Owned state:    none (pure typed Discourse DTO mappers)
// Inputs/Events:  mapDiscoursePostModel, mapDiscourseBadge
// Forbidden:      network I/O, Tauri invoke, mutable global caches, raw snake_case post re-parsing
// Log tag:        [desktop.mappers]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/boostEligibility.test.ts

import { knownBadgesCache, MAX_KNOWN_BADGES_CACHE, MAX_USER_AVATAR_MEMORY_CACHE, setBoundedMapEntry, userAvatarMemoryCache } from "../cache/topicDetailCache";
import { parseInternalTopicLink } from "../cooked";
import type {
FlairInfo,
GrantedBadge,
PostBoostItem,
PostItemModel,
PostLinkCountItem,
PostPollModel,
PostReactionItem,
TopicDetailModel,
UserProfile
} from "../types";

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

function localizeSmallActionCode(code: string): string {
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

export function isLotteryTopicTags(tags?: readonly string[] | null): boolean {
  if (!Array.isArray(tags)) return false;
  return tags.some((t) => {
    const clean = String(t || "").trim().toLowerCase();
    return clean === "抽奖" || clean === "lottery";
  });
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

export function mapDiscourseBadge(
  raw: any,
  isFirstTimeGrant = false,
  isEarnedOverride?: boolean
): GrantedBadge | null {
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
    ...(isEarnedOverride !== undefined
      ? { isEarned: isEarnedOverride }
      : typeof raw.isEarned === "boolean"
        ? { isEarned: raw.isEarned }
        : {}),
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

