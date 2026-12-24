// @contract
// Owned state:    none (shared notification classifiers, icons, AvatarWithFlair, SafeForumExcerptHtml)
// Inputs/Events:  imported by screens/*, components/*, and SecondaryScreens barrel
// Forbidden:      importing App.tsx or owning session state
// Log tag:        [desktop.screens.shared]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/notificationClarity.test.ts

import { isPrivateNotice } from "../lib/messageUnread";
import { copyTextSafely } from "../lib/clipboard";
import { pastedFeature, type GuestTarget } from "../lib/guestAndLinks";
import { LINDO_AUTHOR_USERNAME, saveBinaryFileInRust } from "../lib/api";
import { DiagnosticExportModal, FeatureFrame, GuestWelcome, GuestPreference, CopyFeature, FeaturePicker } from "../components/FeatureControls";
import { VpnBypassAssistantPanel } from "../components/VpnBypassAssistantPanel";
import { AppIconPickerPanel, AppIconTile } from "../components/AppIconControls";
import { BrandMarkIcon, MascotIllustration } from "../components/MascotIllustration";
import {
  DEFAULT_DESKTOP_APP_ICON,
  parseDesktopAppIcon,
  resolveDisplayedDesktopArtwork,
} from "../lib/appIcons";
import { normalizeThemeStyle, resolveUiVisualMode, useUiVisualMode } from "../lib/uiVisualMode";
import { isBackgroundMotionAllowed, subscribeBackgroundMotion } from "../lib/scrollActivity";
import {
  DiscoverSectionOrderSettings,
  NavigationOrderSettings,
} from "../components/NavigationOrderSettings";
import { KeyboardIcon, ShortcutGuide } from "../components/ShortcutGuide";
import { BookmarkReminderModal } from "../components/ReaderEnhancements";
import { ingestBookmarkNamesIntoHistory, parseBookmarkName } from "../lib/bookmarkTags";
import { discoverSectionOrder } from "../lib/customization";
import type { DefaultFeedSortPref, DiscoverSectionId, ProfileWorkbenchSection } from "../lib/types";
import React, { useCallback, useDeferredValue, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { getCurrentWebview } from "@tauri-apps/api/webview";
import { listen } from "@tauri-apps/api/event";
import { openUrl } from "@tauri-apps/plugin-opener";
import { isImeComposingEvent, matchesShortcutCode } from "../lib/imeGuard";
import { readRecentSearches, saveRecentSearches, withRecentSearch } from "../lib/recentSearches";
import { SearchResultLruCache, useImeSearchInput } from "../lib/imeSearch";
import {
  LinDoCategoryBadge,
  LinDoIcons,
  resolveOfficialCategoryVisual,
  resolveOfficialTagVisual,
} from "../components/LinDoIcons";
import {
  classifyExternalUrl,
  extractPastedLinuxDoTopicLink,
  parseInternalForumLink,
  prepareCookedHtml,
  sanitizeForumExcerpt,
  rememberTrustedExternalHost,
  type ExternalUrlAssessment,
  type PastedLinuxDoLinkTarget,
} from "../lib/cooked";
import {
  fetchSearchDirectLinkPreview,
  formatSearchDirectLinkFallbackTitle,
  getCachedSearchDirectLinkPreview,
  searchDirectLinkPreviewKey,
} from "../lib/searchDirectLinkPreview";
import { renderDiscourseMarkdownPreview } from "../lib/markdownPreview";
import {
  fetchForumMediaBlobUrl,
  needsSameOriginMediaBridge,
  observeCookedForumImages,
  TRANSPARENT_1PX_GIF,
  useForumImageSrc,
  discardFailedBlob,
  reloadDirectImageCache,
} from "../lib/forumMedia";
import { observeCookedRichContent } from "../lib/richDecorators";
import {
  buildDiagReport,
  clearDiagEntries,
  DESKTOP_APP_VERSION,
  getEffectiveDesktopAppVersion,
  type DiagCategory,
  diagLog,
  fetchDiagRuntimeSnapshot,
  getDiagEntries,
  normalizeApiPathForDiag,
  subscribeDiagEntries,
} from "../lib/diagnostics";
import type {
  CategoryMeta,
  CloudDraftItem,
  CommunitySearchFilters,
  CommunitySearchTagHit,
  CommunitySearchUserHit,
  ComposerLaunchRequest,
  CustomEmojiItem,
  DesktopUpdateInfo,
  DiagRuntimeSnapshot,
  EchDesktopSnapshot,
  EchRoutingModePref,
  FlairInfo,
  FollowUserEntry,
  GrantedBadge,
  LocalDraftRecord,
  LocalHistoryItem,
  NotificationItem,
  PendingPostItem,
  PublicUserProfile,
  SavedAccountEntry,
  TopicSummary,
  UpdateProgressPayload,
  UserActivityItem,
  UserPreferences,
  UserProfile,
} from "../lib/types";
import {
  type CommunitySearchHit,
  archivePrivateMessage,
  clearLocalCachesInRust,
  clearLocalTopicHistory,
  clearReadHistoryInRust,
  deleteBookmarkById,
  deleteCloudDraft,
  deleteLocalDraftInRust,
  fetchBadgeDetailById,
  fetchCloudDrafts,
  fetchNotificationsPage,
  fetchPendingPosts,
  fetchPostLocationById,
  fetchPrivateMessages,
  isPrivateThreadUnread,
  hasLocalNotificationRead,
  subscribeInboxRefresh,
  type PrivateMailbox,
  type PrivateMessageSummary,
  fetchPublicUserProfile,
  getEchStatus,
  recheckEchStatus,
  clearNetworkMemory,
  testForumConnection,
  markManualRetryIntent,
  useServerWait,
  serverRetryDeadline,
  fetchReadHistoryTopics,
  fetchRecentTopicsForLinkPicker,
  fetchSiteBadges,
  fetchSiteCustomEmojis,
  fetchTopicFeed,
  fetchUserActions,
  fetchUserActivityItems,
  fetchUserBadges,
  fetchUserBookmarks,
  fetchUserBookmarksPage,
  fetchUserFollowList,
  findCategoryMeta,
  generateQrLoginInRust,
  getLocalTopicHistory,
  getShortCachedUnreadCount,
  handleTitlebarMouseDown,
  importManualCredentialInRust,
  invalidateNotificationShortCache,
  mapSiteBadgeList,
  markAllNotificationsRead,
  markSingleNotificationRead,
  type QrLoginGrantDto,
  readClipboardMediaInRust,
  readDroppedFilesInRust,
  refreshCurrentUserSession,
  requestUserArchive,
  searchCommunity,
  searchDirectoryUsers,
  searchTopicsForLinkPicker,
  sendPrivateMessage,
  SiteError,
  toggleFollowUser,
  updateUserProfileInfo,
  uploadMediaToSite,
} from "../lib/api";
import { forumRecoveryAction, shouldOfferManualVerifyEscape } from "../lib/verificationStatus";
import {
  buildUploadPlaceholder,
  extractSyncClipboardFiles,
  fileToPreparedUpload,
  formatUploadedMarkdown,
  handleComposerTextareaPaste,
  isImageMimeOrName,
  type PreparedUploadFile,
} from "../lib/composerMedia";
import {
  decodeQrFromBase64Image,
  decodeQrFromBlob,
  encodeQrSvg,
  isQrLoginUri,
  parseQrLoginPayload,
} from "../lib/qrLogin";
import {
  FONT_SCALE_PRESETS,
  nearestFontPreset,
} from "../lib/typographyScale";
import {
  buildSeenHistorySearchQuery,
  filterAndMergeHistoryItems,
  type SearchableHistoryItem,
} from "../lib/historySearch";
import {
  badgeTierMeta,
  BRAND_THEMES,
  COLOR_SCHEME_PRESETS,
  formatCompactCount,
  formatRelativeTime,
  isHolographicTitle,
  isSquareAvatar,
  normalizeColorSchemePreset,
  parseLetterAvatarMeta,
  resolveAvatarGlowClass,
  resolveAvatarUrl,
  resolveBadgeArtwork,
  resolveCategoryVisual,
  resolveEmojiShortcodeUrl,
  resolveFlairVisual,
  resolveOriginalLinuxDoAvatarUrl,
} from "../lib/palette";


export function trustLevelLabel(level?: number): string {
  switch (level ?? 1) {
    case 0:
      return "Lv.0 新用户";
    case 1:
      return "Lv.1 基本用户";
    case 2:
      return "Lv.2 成员";
    case 3:
      return "Lv.3 活跃用户";
    case 4:
      return "Lv.4 领袖";
    default:
      return `Lv.${level}`;
  }
}

export type NotificationCategoryBucket = "REPLY" | "REACTION" | "MENTION" | "SYSTEM";

/**
 * Aligns 1:1 with Android `DiscourseNotificationKind` (`LinDoCopyContract.kt:132-275`):
 * - `3` (QUOTED) & `38` (FOLLOWING_REPLIED) & `11` (LINKED) belong to REPLY (NOT Boost/Reaction or Mention!)
 * - `17` (WATCHING_FIRST_POST), `37` (FOLLOWING_CREATED_TOPIC), `801` (PLUGIN_FOLLOW_TOPIC) belong to SYSTEM
 * - `5/19/25/39/40/43/803/900` belong to REACTION
 */
export function classifyNotificationCategory(
  n: Pick<NotificationItem, "notificationType" | "isConsolidatedReplies">
): NotificationCategoryBucket {
  if (n.isConsolidatedReplies || [2, 3, 9, 11, 38, 802].includes(n.notificationType)) {
    return "REPLY";
  }
  if ([5, 19, 25, 39, 40, 43, 803, 900].includes(n.notificationType)) {
    return "REACTION";
  }
  if ([1, 15, 29, 32, 33].includes(n.notificationType)) {
    return "MENTION";
  }
  return "SYSTEM";
}

export function notificationFallbackVerb(
  typeOrItem: number | Partial<NotificationItem>
): string {
  const hasCtx = typeof typeOrItem === "object" && typeOrItem !== null;
  const ctx = hasCtx ? typeOrItem : null;
  const type = hasCtx ? Number(typeOrItem.notificationType ?? 0) : Number(typeOrItem);

  if (ctx?.customActionLabel) {
    return ctx.customActionLabel;
  }

  switch (type) {
    case 1:
      return "提及了你";
    case 2:
      return "回复了你";
    case 9:
      return "回复了话题";
    case 3:
      return "引用了你";
    case 4:
      return "编辑了帖子";
    case 5:
    case 19:
      if (ctx) {
        return (ctx.postNumber ?? 0) > 1
          ? "赞了你的回复"
          : ctx.topicId
            ? "赞了你的主帖"
            : "赞同了你的帖子";
      }
      return "赞同了你的帖子";
    case 6:
      return "发来站内私信";
    case 7:
      return ctx ? "邀请你参与私信" : "发来站内私信";
    case 8:
      return "接受了你的邀请";
    case 10:
      return "移动了帖子";
    case 11:
      return "关联了你的帖子";
    case 12:
      return ctx?.badgeName ? `授予「${ctx.badgeName}」徽章` : "获得社区徽章";
    case 13:
      return "邀请你参与话题";
    case 14:
      return "社区互动提醒";
    case 15:
      return ctx?.groupName ? `提及了群组 @${ctx.groupName}` : "提及了你";
    case 16:
      if (ctx?.groupName) {
        return (ctx.count ?? 0) > 0
          ? `群组「${ctx.groupName}」有 ${ctx.count} 条新消息`
          : `群组「${ctx.groupName}」新消息`;
      }
      return "发来站内私信";
    case 17:
      return ctx ? "发布了关注分类的新话题" : "发布了新话题";
    case 18:
      return "话题定时提醒";
    case 20:
      return "你的帖子已通过审核";
    case 21:
      return "代码审查已通过";
    case 22:
      return ctx?.groupName
        ? `已通过加入群组「${ctx.groupName}」的申请`
        : "群组加入申请已通过";
    case 23:
      return ctx?.groupName
        ? (ctx.count ?? 0) > 1
          ? `收到 ${ctx.count} 条加入群组「${ctx.groupName}」的申请`
          : `收到加入群组「${ctx.groupName}」的申请`
        : "收到新的群组加入申请";
    case 24:
      return ctx ? "书签定时提醒" : "书签提醒";
    case 25:
      if (ctx) {
        return ctx.reactionIcon
          ? "给你的帖子加了表情回应"
          : (ctx.postNumber ?? 0) > 1
            ? "赞了你的回复"
            : "赞同了你的帖子";
      }
      return "赞同了你的帖子";
    case 26:
      return "投票额度已归还";
    case 27:
      return ctx ? "活动即将开始提醒" : "活动提醒";
    case 28:
      return "邀请你参加活动";
    case 29:
      return ctx ? "在聊天中提及了你" : "提及了你";
    case 30:
      return "发来新聊天消息";
    case 31:
      return "邀请你加入聊天频道";
    case 32:
      return ctx
        ? ctx.groupName
          ? `在聊天中提及了 @${ctx.groupName}`
          : "在聊天中提及了群组"
        : "提及了你";
    case 33:
      return ctx ? "在聊天中引用了你" : "引用了你";
    case 34:
      return ctx ? "指派了话题给你" : "分配了任务给你";
    case 35:
      return "评论了问答帖子";
    case 36:
      return ctx?.topicId ? "发布了关注分类/标签的新帖" : "关注了你";
    case 37:
      return ctx && !ctx.topicId ? "社区新功能通知" : "发布了新话题";
    case 38:
      return ctx && !ctx.topicId ? "站点管理提醒" : "发表了新回复";
    case 39:
      if (ctx) {
        return ctx.reactionIcon
          ? "给你的帖子加了表情回应"
          : ctx.topicId
            ? "关联了你的帖子"
            : "赞同了你的帖子";
      }
      return "赞同了你的帖子";
    case 40:
      return ctx?.chatChannelId ? "关注的聊天串有新消息" : "给你的帖子发了短评";
    case 41:
    case 42:
      return "站点功能更新提醒";
    case 43:
    case 803:
      return "给你的帖子发了短评";
    case 44:
      return "对你的帖子提出了修改建议";
    case 45:
      return "采纳了你的帖子修改建议";
    case 800:
      return "关注了你";
    case 801:
      return "发布了新话题";
    case 802:
      return "发表了新回复";
    case 900:
      return ctx ? "圈子有了新动态" : "赞同了你的帖子";
    case 1000:
      return "邀请你参与实时互动";
    default:
      return "系统消息提醒";
  }
}

export function notificationInlineActionLabel(n: Partial<NotificationItem>): string {
  if (n.customActionLabel) {
    if (n.customActionLabel.includes("采纳")) return "采纳了回答";
    if (n.customActionLabel.includes("指派")) return "指派了话题";
    return n.customActionLabel;
  }
  switch (n.notificationType) {
    case 1:
      return "提及了你";
    case 2:
      return "回复了你";
    case 9:
      return "回复了话题";
    case 3:
      return "引用了你";
    case 4:
      return "编辑了帖子";
    case 5:
    case 19:
      return (n.postNumber ?? 0) > 1 ? "赞了回复" : "赞了主帖";
    case 6:
      return "发来私信";
    case 7:
      return "私信邀请";
    case 8:
      return "接受了邀请";
    case 10:
      return "移动了帖子";
    case 11:
      return "关联了帖子";
    case 13:
      return "邀请参与话题";
    case 14:
      return "互动提醒";
    case 15:
      return n.groupName ? `提及 @${n.groupName}` : "群组提及";
    case 16:
      return "群组消息";
    case 17:
      return "关注分类新帖";
    case 18:
      return "话题提醒";
    case 21:
      return "代码审查通过";
    case 22:
    case 23:
      return "群组申请";
    case 24:
      return "书签提醒";
    case 25:
      return "加了表情";
    case 26:
      return "投票已归还";
    case 27:
      return "活动提醒";
    case 28:
      return "活动邀请";
    case 29:
    case 32:
      return "聊天提及";
    case 30:
      return "聊天消息";
    case 31:
      return "聊天邀请";
    case 33:
      return "聊天引用";
    case 34:
      return "指派了话题";
    case 35:
      return "评论了问答";
    case 36:
      return n.topicId ? "关注分类新帖" : "关注了你";
    case 37:
      return n.topicId ? "发布了新话题" : "新功能通知";
    case 38:
      return n.topicId ? "发表了新回复" : "站点提醒";
    case 39:
      return n.reactionIcon ? "加了表情" : "关联了帖子";
    case 40:
      return n.chatChannelId ? "关注聊天串" : "发了短评";
    case 41:
    case 42:
      return "功能更新";
    case 43:
    case 803:
      return "发了短评";
    case 44:
      return "提出修改建议";
    case 45:
      return "采纳修改建议";
    case 800:
      return "关注了你";
    case 801:
      return "发布了新话题";
    case 802:
      return "发表了新回复";
    case 900:
      return "圈子动态";
    case 1000:
      return "实时互动邀请";
    default:
      return "";
  }
}

export function isReactionOrBoostNotification(
  n: Pick<
    NotificationItem,
    "notificationType" | "reactionIcon" | "isConsolidatedReplies" | "badgeId" | "chatChannelId" | "topicId"
  >
): boolean {
  if (n.isConsolidatedReplies) return false;
  if (n.badgeId && n.badgeId > 0) return false;
  if (n.notificationType === 40 && n.chatChannelId) return false;
  if (n.notificationType === 39 && !n.reactionIcon && n.topicId) return false;
  const rx = (n.reactionIcon || "").toLowerCase();
  if (rx === "rocket" || [40, 43, 803].includes(n.notificationType)) return true;
  if ([5, 19, 25, 39, 900].includes(n.notificationType)) return true;
  return Boolean(rx);
}

export function resolveNotificationCornerIcon(n: NotificationItem): React.ReactNode {
  const rx = (n.reactionIcon || "").toLowerCase();
  if (n.notificationType === 40 && n.chatChannelId) {
    return <LinDoIcons.MessageCircle size={10.5} />;
  }
  if (rx === "rocket" || [40, 43, 803].includes(n.notificationType)) {
    return <LinDoIcons.BoostRocket size={10.5} />;
  }
  if (["+1", "thumbsup", "clap", "tieba_087"].includes(rx)) {
    return <LinDoIcons.ThumbUp size={10.5} />;
  }
  if (["fire", "flame"].includes(rx)) {
    return <LinDoIcons.FaFire size={10.5} />;
  }
  if (["tada", "confetti_ball", "sparkles"].includes(rx)) {
    return <LinDoIcons.Sparkles size={10.5} />;
  }
  if (["laughing", "joy", "open_mouth", "hugs", "distorted_face"].includes(rx)) {
    return <LinDoIcons.Smile size={10.5} />;
  }
  if (n.notificationType === 39 && !rx && n.topicId) {
    return <LinDoIcons.Link size={10.5} />;
  }
  if ([5, 19, 25, 39, 900].includes(n.notificationType)) {
    if (n.isConsolidatedReplies) return <LinDoIcons.Reply size={10.5} />;
    if (n.badgeId && n.badgeId > 0) return <LinDoIcons.Trophy size={10.5} />;
    return <LinDoIcons.HeartFilled size={10.5} />;
  }
  if (n.isConsolidatedReplies || [2, 9, 17, 37, 38, 801, 802, 35].includes(n.notificationType)) {
    return <LinDoIcons.Reply size={10.5} />;
  }
  if ([11].includes(n.notificationType)) {
    return <LinDoIcons.Link size={10.5} />;
  }
  if ([3, 33].includes(n.notificationType)) {
    return <LinDoIcons.Quote size={10.5} />;
  }
  if ([1, 15, 29, 32].includes(n.notificationType)) {
    return <LinDoIcons.AtSign size={10.5} />;
  }
  if ([6, 7, 16].includes(n.notificationType)) {
    return <LinDoIcons.Mail size={10.5} />;
  }
  if ([30, 31].includes(n.notificationType)) {
    return <LinDoIcons.MessageCircle size={10.5} />;
  }
  if (n.notificationType === 12 || Boolean(n.badgeId && n.badgeId > 0)) {
    return <LinDoIcons.Trophy size={10.5} />;
  }
  if (
    n.notificationType === 21 ||
    (n.notificationType === 14 && n.customActionLabel?.includes("采纳"))
  ) {
    return <LinDoIcons.CheckCircleFilled size={10.5} style={{ color: "#16A34A" }} />;
  }
  if (n.notificationType === 20) {
    return <LinDoIcons.ShieldCheck size={10.5} style={{ color: "#16A34A" }} />;
  }
  if ([4, 44, 45].includes(n.notificationType)) {
    return <LinDoIcons.Edit size={10.5} />;
  }
  if ([18, 24].includes(n.notificationType)) {
    return <LinDoIcons.Bookmark size={10.5} />;
  }
  if ([22, 23].includes(n.notificationType)) {
    return <LinDoIcons.Users size={10.5} />;
  }
  if ([27, 28].includes(n.notificationType)) {
    return <LinDoIcons.Calendar size={10.5} />;
  }
  if (n.notificationType === 800 || n.notificationType === 8 || (n.notificationType === 36 && !n.topicId)) {
    return <LinDoIcons.UserPlus size={10.5} />;
  }
  return <LinDoIcons.BellSelected size={10.5} />;
}

/* ==================== 100% 几何同心双弧刷新图标（1:1 共享移动端 LinDoIcons.Refresh） ==================== */
export const SmoothRefreshIcon: React.FC<{
  spinning?: boolean;
  failed?: boolean;
  showSuccessCheck?: boolean;
  doneDurationMs?: number;
  resetKey?: string | number;
  size?: number;
  className?: string;
}> = ({
  spinning = false,
  failed = false,
  showSuccessCheck = true,
  doneDurationMs = 1150,
  resetKey,
  size = 16,
  className = "",
}) => {
  const px = Math.round(size);
  const [showDone, setShowDone] = useState(false);
  const wasSpinningRef = useRef(false);
  const doneTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  const clearDoneTimer = useCallback(() => {
    if (doneTimerRef.current !== null) {
      clearTimeout(doneTimerRef.current);
      doneTimerRef.current = null;
    }
  }, []);

  useEffect(() => {
    clearDoneTimer();
    wasSpinningRef.current = false;
    setShowDone(false);
  }, [resetKey, clearDoneTimer]);

  useEffect(() => {
    if (spinning) {
      clearDoneTimer();
      setShowDone(false);
      wasSpinningRef.current = true;
      return;
    }
    if (wasSpinningRef.current) {
      wasSpinningRef.current = false;
      if (showSuccessCheck && !failed) {
        clearDoneTimer();
        setShowDone(true);
        doneTimerRef.current = setTimeout(() => {
          doneTimerRef.current = null;
          setShowDone(false);
        }, doneDurationMs);
      } else {
        clearDoneTimer();
        setShowDone(false);
      }
    }
  }, [spinning, failed, showSuccessCheck, doneDurationMs, clearDoneTimer]);

  useEffect(() => clearDoneTimer, [clearDoneTimer]);

  if (spinning) {
    return (
      <svg
        width={px}
        height={px}
        viewBox="0 0 24 24"
        fill="none"
        stroke="currentColor"
        strokeWidth={2.1}
        strokeLinecap="round"
        data-refresh-state="spinning"
        className={`block shrink-0 lindo-spin-concentric ${className}`}
      >
        <circle cx="12" cy="12" r="8" strokeOpacity={0.22} />
        <path d="M12 4a8 8 0 0 1 8 8" />
      </svg>
    );
  }
  if (showDone) {
    return (
      <span
        data-refresh-state="done"
        data-refresh-done="1"
        className="lindo-refresh-done-pop inline-flex items-center justify-center"
        style={{ color: "var(--solved-fg)" }}
      >
        <LinDoIcons.Check size={px} className={`block shrink-0 ${className}`} />
      </span>
    );
  }
  return (
    <LinDoIcons.Refresh
      size={px}
      data-refresh-state="idle"
      className={`block shrink-0 ${className}`}
    />
  );
};

export const StatusEmojiIcon: React.FC<{
  emoji?: string | null;
  size?: number;
  className?: string;
}> = ({ emoji, size = 14, className = "" }) => {
  const [imgFailed, setImgFailed] = useState(false);
  useEffect(() => {
    setImgFailed(false);
  }, [emoji]);

  if (!emoji) return null;
  const shortcodeUrl = resolveEmojiShortcodeUrl(emoji);
  if (!shortcodeUrl) {
    return (
      <span
        className={`inline-flex shrink-0 items-center leading-none ${className}`}
        style={{ fontSize: size }}
      >
        {emoji}
      </span>
    );
  }
  if (imgFailed) {
    return null;
  }
  return (
    <img
      src={shortcodeUrl}
      alt=""
      decoding="async"
      onError={() => setImgFailed(true)}
      style={{ width: size, height: size }}
      className={`inline-block shrink-0 object-contain align-[-2px] ${className}`}
    />
  );
};

/* ==================== 通用官方徽章图标 / 头像 Flair 角标 / 徽章详情弹窗 ==================== */
export const OfficialBadgeIcon: React.FC<{
  badge: {
    id?: number;
    name?: string;
    badgeTypeId?: number;
    badge_type_id?: number;
    icon?: string | null;
    imageUrl?: string | null;
    image_url?: string | null;
  };
  size?: number;
  title?: string;
  className?: string;
  onClick?: (e: React.MouseEvent) => void;
}> = ({ badge, size = 14, title, className = "", onClick }) => {
  const [imgFailed, setImgFailed] = useState(false);
  const typeId = badge.badgeTypeId ?? badge.badge_type_id ?? 3;
  const tier = badgeTierMeta(typeId);
  const art = resolveBadgeArtwork({
    id: badge.id,
    name: badge.name,
    icon: badge.icon,
    imageUrl: badge.imageUrl ?? badge.image_url,
  });
  const customBadgeSrc = useForumImageSrc(art.isCustomImage ? art.url : null);

  const content =
    art.isCustomImage && !imgFailed ? (
      <img
        src={customBadgeSrc}
        alt={badge.name || ""}
        onError={() => setImgFailed(true)}
        style={{ width: size, height: size }}
        className="shrink-0 object-contain"
      />
    ) : (
      <span
        aria-label={badge.name || ""}
        className="inline-block shrink-0"
        style={{
          width: size,
          height: size,
          backgroundColor: tier.color,
          WebkitMaskImage: `url("${art.isCustomImage ? "/brand/badges/certificate.svg" : art.url}")`,
          maskImage: `url("${art.isCustomImage ? "/brand/badges/certificate.svg" : art.url}")`,
          WebkitMaskSize: "contain",
          maskSize: "contain",
          WebkitMaskRepeat: "no-repeat",
          maskRepeat: "no-repeat",
          WebkitMaskPosition: "center",
          maskPosition: "center",
        }}
      />
    );

  if (onClick) {
    return (
      <button
        type="button"
        title={title ?? badge.name}
        onClick={onClick}
        className={`inline-flex shrink-0 items-center justify-center rounded-full transition-opacity hover:opacity-80 cursor-pointer ${className}`}
      >
        {content}
      </button>
    );
  }

  return (
    <span title={title ?? badge.name} className={`inline-flex shrink-0 items-center ${className}`}>
      {content}
    </span>
  );
};

// Module-level cache of CDN-failed avatars -> bridged `blob:` URL or `null` (render crisp native Letter Avatar immediately)
const avatarOriginFallbackCache = new Map<string, string | null>();
const loggedAvatarFallbackUrls = new Set<string>();

// Single shared IntersectionObserver so offscreen animated GIF/WebP avatars & breathing halos
// cleanly unmount and release WebKit `org.webkit.ImageDecoder` threads when outside the viewport.
const avatarVisibilityCallbacks = new WeakMap<Element, (visible: boolean) => void>();
let sharedAvatarVisibilityObserver: IntersectionObserver | null = null;
let sharedAvatarVisibilityObserverCtor: typeof IntersectionObserver | null = null;

function observeAvatarInViewport(el: Element, cb: (visible: boolean) => void): () => void {
  if (typeof IntersectionObserver === "undefined") {
    cb(true);
    return () => {};
  }
  if (!sharedAvatarVisibilityObserver || sharedAvatarVisibilityObserverCtor !== IntersectionObserver) {
    sharedAvatarVisibilityObserver?.disconnect();
    sharedAvatarVisibilityObserverCtor = IntersectionObserver;
    sharedAvatarVisibilityObserver = new IntersectionObserver(
      (entries) => {
        for (const entry of entries) {
          const handler = avatarVisibilityCallbacks.get(entry.target);
          if (handler) handler(Boolean(entry.isIntersecting));
        }
      },
      { rootMargin: "80px 0px" }
    );
  }
  avatarVisibilityCallbacks.set(el, cb);
  sharedAvatarVisibilityObserver.observe(el);
  return () => {
    avatarVisibilityCallbacks.delete(el);
    sharedAvatarVisibilityObserver?.unobserve(el);
  };
}

export const AvatarWithFlair: React.FC<{
  username: string;
  avatarTemplate?: string | null;
  animatedAvatar?: string | null;
  primaryGroupName?: string | null;
  flair?: FlairInfo | null;
  sizePx?: number;
  className?: string;
  allowOriginFallback?: boolean;
}> = React.memo(({
  username,
  avatarTemplate,
  animatedAvatar,
  primaryGroupName,
  flair,
  sizePx = 36,
  className = "",
  allowOriginFallback = true,
}) => {
  const { lightweight, enableAnimations } = useUiVisualMode();
  const flairVis = !lightweight && sizePx >= 28 ? resolveFlairVisual(flair) : null;
  // Unify <=48px CSS avatars onto Discourse's 96px bucket (~3KB, 2.6x Retina) so Feed, Notifications, and Topic floors hit 100% RAM cache!
  const targetBucket = sizePx <= 48 ? 96 : sizePx <= 96 ? 144 : 288;
  const hasTemplate = Boolean(avatarTemplate && avatarTemplate.trim());
  const staticAvatarSrc = hasTemplate ? resolveAvatarUrl(avatarTemplate, targetBucket) : "";
  const staticNeedsBridge = needsSameOriginMediaBridge(staticAvatarSrc);
  const bridgedPrimarySrc = useForumImageSrc(staticNeedsBridge ? staticAvatarSrc : null, "");
  const primaryResolvedSrc = staticNeedsBridge ? bridgedPrimarySrc : staticAvatarSrc;

  const [fallbackState, setFallbackState] = useState<{
    key: string;
    stage: "primary" | "bridged_origin" | "letter";
    bridgedUrl: string | null;
  }>(() => {
    if (!staticAvatarSrc) return { key: "", stage: "letter", bridgedUrl: null };
    if (avatarOriginFallbackCache.has(staticAvatarSrc)) {
      const hit = avatarOriginFallbackCache.get(staticAvatarSrc) ?? null;
      return hit
        ? { key: staticAvatarSrc, stage: "bridged_origin", bridgedUrl: hit }
        : { key: staticAvatarSrc, stage: "letter", bridgedUrl: null };
    }
    return { key: staticAvatarSrc, stage: "primary", bridgedUrl: null };
  });

  const activeFallback = useMemo(() => {
    if (!staticAvatarSrc) {
      return { key: "", stage: "letter" as const, bridgedUrl: null };
    }
    if (fallbackState.key === staticAvatarSrc) {
      return fallbackState;
    }
    if (avatarOriginFallbackCache.has(staticAvatarSrc)) {
      const hit = avatarOriginFallbackCache.get(staticAvatarSrc) ?? null;
      return hit
        ? { key: staticAvatarSrc, stage: "bridged_origin" as const, bridgedUrl: hit }
        : { key: staticAvatarSrc, stage: "letter" as const, bridgedUrl: null };
    }
    return { key: staticAvatarSrc, stage: "primary" as const, bridgedUrl: null };
  }, [staticAvatarSrc, fallbackState]);

  const latestKeyRef = useRef(staticAvatarSrc);
  latestKeyRef.current = staticAvatarSrc;
  const mountedRef = useRef(true);
  useEffect(() => {
    mountedRef.current = true;
    return () => {
      mountedRef.current = false;
    };
  }, []);

  const handleStaticError = () => {
    const failedKey = staticAvatarSrc;
    if (!failedKey) return;
    if (!allowOriginFallback) {
      setFallbackState({ key: failedKey, stage: "letter", bridgedUrl: null });
      return;
    }
    if (loggedAvatarFallbackUrls.size < 20 && !loggedAvatarFallbackUrls.has(failedKey)) {
      loggedAvatarFallbackUrls.add(failedKey);
      diagLog(
        "INFO",
        "NETWORK",
        "AvatarFallback",
        "头像直连加载失败，已启用降级恢复",
        `path=${normalizeApiPathForDiag(failedKey)}`
      );
    }

    if (activeFallback.stage === "primary" && !staticNeedsBridge) {
      const originUrl = resolveOriginalLinuxDoAvatarUrl(avatarTemplate, targetBucket);
      if (originUrl && needsSameOriginMediaBridge(originUrl)) {
        setFallbackState({ key: failedKey, stage: "bridged_origin", bridgedUrl: null });
        void fetchForumMediaBlobUrl(originUrl).then((blobUrl) => {
          if (avatarOriginFallbackCache.size > 400) avatarOriginFallbackCache.clear();
          avatarOriginFallbackCache.set(failedKey, blobUrl);
          if (!mountedRef.current || latestKeyRef.current !== failedKey) return;
          if (blobUrl) {
            setFallbackState({ key: failedKey, stage: "bridged_origin", bridgedUrl: blobUrl });
          } else {
            setFallbackState({ key: failedKey, stage: "letter", bridgedUrl: null });
          }
        });
        return;
      }
    }

    if (avatarOriginFallbackCache.size > 400) avatarOriginFallbackCache.clear();
    avatarOriginFallbackCache.set(failedKey, null);
    setFallbackState({ key: failedKey, stage: "letter", bridgedUrl: null });
  };

  const displayImgSrc =
    activeFallback.stage === "letter"
      ? ""
      : activeFallback.stage === "bridged_origin"
        ? activeFallback.bridgedUrl || ""
        : primaryResolvedSrc;

  const shapeClass = isSquareAvatar(username, avatarTemplate) ? "lindo-avatar-square" : "rounded-full";
  const glowClass = resolveAvatarGlowClass(username, primaryGroupName, avatarTemplate);
  const shapeAndGlow = `h-full w-full ${shapeClass} ${glowClass} object-cover`.trim();
  const haloClass =
    !lightweight && sizePx >= 24
      ? glowClass === "lindo-glow-gold"
        ? "lindo-avatar-halo lindo-avatar-halo-gold"
        : glowClass === "lindo-glow-blue"
          ? "lindo-avatar-halo lindo-avatar-halo-blue"
          : ""
      : "";
  const hasAnimCandidate = Boolean(animatedAvatar && animatedAvatar !== avatarTemplate);
  // CSS frame limits do not throttle GIF/WebP decoders. Preview one avatar
  // on deliberate hover, and stop even when the pointer is parked on it.
  const previewable = enableAnimations && (hasAnimCandidate || Boolean(haloClass));
  const [previewing, setPreviewing] = useState(false);
  const previewTimer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const stopPreview = useCallback(() => {
    clearTimeout(previewTimer.current);
    setPreviewing(false);
  }, []);
  const startPreview = () => {
    clearTimeout(previewTimer.current);
    previewTimer.current = setTimeout(() => {
      if (!isBackgroundMotionAllowed()) return;
      setPreviewing(true);
      previewTimer.current = setTimeout(stopPreview, 5000);
    }, 180);
  };
  useEffect(() => {
    stopPreview();
    return () => clearTimeout(previewTimer.current);
  }, [previewable, username, animatedAvatar, stopPreview]);
  const needsMotionGate = previewable && previewing;

  const wrapRef = useRef<HTMLDivElement | null>(null);
  const [inViewport, setInViewport] = useState<boolean>(
    () => typeof IntersectionObserver === "undefined"
  );
  const [motionAllowed, setMotionAllowed] = useState<boolean>(() => isBackgroundMotionAllowed());

  useEffect(() => {
    if (!needsMotionGate) {
      setInViewport(typeof IntersectionObserver === "undefined");
      return;
    }
    setMotionAllowed(isBackgroundMotionAllowed());
    const unsubMotion = subscribeBackgroundMotion(setMotionAllowed);
    const el = wrapRef.current;
    const unobserve = el ? observeAvatarInViewport(el, setInViewport) : () => {};
    return () => {
      unsubMotion();
      unobserve();
    };
  }, [needsMotionGate]);

  const canAnimateNow = needsMotionGate && inViewport && motionAllowed;
  const rawAnimUrl =
    hasAnimCandidate && canAnimateNow
      ? resolveAvatarUrl(animatedAvatar, targetBucket)
      : null;
  const animatedSrc = useForumImageSrc(rawAnimUrl, "");
  const flairImgSrc = useForumImageSrc(flairVis?.isImage ? flairVis.url : null);
  const badgeSize = sizePx >= 50 ? 21 : sizePx >= 38 ? 17 : 15;
  const innerSize = flairVis?.isImage
    ? flairVis.bg
      ? Math.round(badgeSize * 0.76)
      : badgeSize
    : flairVis?.bg
      ? Math.round(badgeSize * 0.66)
      : Math.round(badgeSize * 0.8);

  const letterMeta = useMemo(
    () => parseLetterAvatarMeta(avatarTemplate, username),
    [avatarTemplate, username]
  );
  const letterFontSize = Math.max(9, Math.round(sizePx * 0.46));

  return (
    <div
      ref={wrapRef}
      onMouseEnter={previewable ? startPreview : undefined}
      onMouseLeave={previewable ? stopPreview : undefined}
      className={`lindo-avatar-wrap relative inline-flex shrink-0 ${className}`}
      style={{ width: sizePx, height: sizePx }}
    >
      {/* Dedicated GPU-composited breathing halo behind avatar (mounted only when animations enabled, in viewport & window active) */}
      {haloClass && canAnimateNow && (
        <span
          aria-hidden="true"
          className={`pointer-events-none absolute inset-0 z-0 ${shapeClass} ${haloClass}`}
        />
      )}
      {/* Base layer: instant ~3KB static edge CDN avatar, or crisp Discourse Letter Avatar when CDN/origin fails (NEVER WebKit `[?]`) */}
      {displayImgSrc ? (
        <img
          src={displayImgSrc}
          alt={username}
          decoding="async"
          onError={handleStaticError}
          className={`relative z-[1] ${shapeAndGlow}`}
          style={{ backgroundColor: "var(--subtle-surface)" }}
        />
      ) : (
        <div
          aria-label={username}
          className={`relative z-[1] ${shapeAndGlow} flex items-center justify-center select-none font-semibold ${lightweight ? "" : "text-white"}`}
          style={{
            backgroundColor: lightweight
              ? "var(--subtle-surface)"
              : activeFallback.stage === "letter"
                ? letterMeta.bgColor
                : "var(--subtle-surface)",
            color: lightweight ? "var(--ink-primary)" : undefined,
            border: lightweight ? "1px solid var(--hairline)" : undefined,
            fontSize: letterFontSize,
            lineHeight: 1,
          }}
        >
          {activeFallback.stage === "letter" ? letterMeta.letter : null}
        </div>
      )}
      {/* Overlay layer: mounts animated GIF/WebP ONLY when animations enabled, in viewport & window focused so WebKit releases offscreen/background ImageDecoder threads */}
      {canAnimateNow && animatedSrc && animatedSrc !== displayImgSrc && (
        <img
          src={animatedSrc}
          alt=""
          decoding="async"
          onError={(e) => {
            (e.currentTarget as HTMLImageElement).style.display = "none";
          }}
          className={`lindo-avatar-anim absolute inset-0 z-[2] h-full w-full ${shapeClass} object-cover`}
        />
      )}
      {flairVis && (
        <span
          title={flairVis.name || primaryGroupName || undefined}
          className="lindo-avatar-flair pointer-events-none absolute -right-[3px] -bottom-[2px] z-[3] flex items-center justify-center rounded-full"
          style={{
            width: badgeSize,
            height: badgeSize,
            backgroundColor: flairVis.bg || "transparent",
          }}
        >
          {flairVis.isImage ? (
            <img
              src={flairImgSrc}
              alt={flairVis.name || ""}
              style={{ width: innerSize, height: innerSize }}
              className="object-contain"
              onError={(e) => {
                (e.currentTarget as HTMLImageElement).style.display = "none";
              }}
            />
          ) : (
            <span
              className="inline-block"
              style={{
                width: innerSize,
                height: innerSize,
                backgroundColor: flairVis.fg || "var(--ink-primary)",
                WebkitMaskImage: `url("${flairVis.url}")`,
                maskImage: `url("${flairVis.url}")`,
                WebkitMaskSize: "contain",
                maskSize: "contain",
                WebkitMaskRepeat: "no-repeat",
                maskRepeat: "no-repeat",
                WebkitMaskPosition: "center",
                maskPosition: "center",
              }}
            />
          )}
        </span>
      )}
    </div>
  );
});

export const SafeForumExcerptHtml: React.FC<{
  html: string;
  as?: "div" | "span";
  className?: string;
  style?: React.CSSProperties;
  dataTestId?: string;
  onLinkClick?: (resolvedHref: string, anchor: HTMLAnchorElement) => void;
}> = React.memo(({ html, as = "div", className, style, dataTestId, onLinkClick }) => {
  const ref = useRef<HTMLElement | null>(null);
  const sanitized = useMemo(() => sanitizeForumExcerpt(html), [html]);
  const onLinkClickRef = useRef(onLinkClick);
  onLinkClickRef.current = onLinkClick;

  useLayoutEffect(() => {
    const root = ref.current;
    if (!root) return;

    const handleBrokenImg = (img: HTMLImageElement) => {
      if (img.dataset.lindoExcerptFallbackApplied === "1") return;
      if (
        img.hasAttribute("data-lindo-src") ||
        img.getAttribute("data-lindo-hydrating") === "1"
      ) {
        return;
      }
      const srcAttr = img.getAttribute("src") || "";
      if (srcAttr === TRANSPARENT_1PX_GIF) return;

      img.dataset.lindoExcerptFallbackApplied = "1";
      img.style.display = "none";

      const rawAlt = (img.getAttribute("alt") || img.getAttribute("title") || "").trim();
      const isUrlAlt = /^https?:\/\//i.test(rawAlt);
      const isEmojiCode = /^:[^:\s]+:$/.test(rawAlt);
      if (rawAlt && !isUrlAlt && !isEmojiCode && rawAlt.length <= 48) {
        const parentText = (img.parentElement?.textContent || "").trim();
        if (!parentText.includes(rawAlt)) {
          const badge = document.createElement("span");
          badge.className = "lindo-excerpt-img-fallback";
          badge.setAttribute("data-excerpt-img-fallback", "1");
          badge.textContent = rawAlt;
          img.insertAdjacentElement("afterend", badge);
        }
      }
    };

    const cleanupBridge = observeCookedForumImages(root);

    const isJsdom =
      typeof navigator !== "undefined" && /jsdom/i.test(navigator.userAgent || "");
    const checkExisting = () => {
      root.querySelectorAll<HTMLImageElement>("img").forEach((img) => {
        if (img.getAttribute("data-lindo-icon-error") === "1") {
          handleBrokenImg(img);
          return;
        }
        if (isJsdom) return;
        const srcAttr = img.getAttribute("src") || "";
        if (
          srcAttr &&
          srcAttr !== TRANSPARENT_1PX_GIF &&
          !img.hasAttribute("data-lindo-src") &&
          img.complete &&
          img.naturalWidth === 0
        ) {
          handleBrokenImg(img);
        }
      });
    };

    const onImgErrorCapture = (ev: Event) => {
      const target = ev.target;
      if (target instanceof HTMLImageElement && root.contains(target)) {
        handleBrokenImg(target);
      }
    };

    const attrObserver =
      typeof MutationObserver !== "undefined"
        ? new MutationObserver((records) => {
            for (const rec of records) {
              if (
                rec.type === "attributes" &&
                rec.target instanceof HTMLImageElement &&
                rec.target.getAttribute("data-lindo-icon-error") === "1"
              ) {
                handleBrokenImg(rec.target);
              }
            }
          })
        : null;
    attrObserver?.observe(root, {
      subtree: true,
      attributes: true,
      attributeFilter: ["data-lindo-icon-error"],
    });

    root.addEventListener("error", onImgErrorCapture, true);
    checkExisting();

    return () => {
      cleanupBridge();
      attrObserver?.disconnect();
      root.removeEventListener("error", onImgErrorCapture, true);
    };
  }, [sanitized]);

  const handleClick = useCallback((e: React.MouseEvent<HTMLElement>) => {
    if (!onLinkClickRef.current) return;
    const anchor = (e.target as HTMLElement).closest("a") as HTMLAnchorElement | null;
    const rawHref = (anchor?.getAttribute("href") || "").trim();
    if (!anchor || !rawHref) return;
    e.preventDefault();
    e.stopPropagation();
    const normalized = rawHref.startsWith("//")
      ? `https:${rawHref}`
      : rawHref.startsWith("/")
        ? `https://linux.do${rawHref}`
        : rawHref;
    onLinkClickRef.current(normalized, anchor);
  }, []);

  const Tag = as;
  return (
    <Tag
      ref={ref as any}
      data-testid={dataTestId}
      className={className}
      style={style}
      onClick={onLinkClick ? handleClick : undefined}
      dangerouslySetInnerHTML={{ __html: sanitized }}
    />
  );
});

