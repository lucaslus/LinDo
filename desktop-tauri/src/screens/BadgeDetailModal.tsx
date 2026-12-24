// @contract
// Owned state:    none (presentational badge detail modal)
// Inputs/Events:  BadgeDetailModal props
// Forbidden:      permanent transform/contain on modal root
// Log tag:        [desktop.screens.badge]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/richFeatures.test.ts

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

import { AvatarWithFlair, classifyNotificationCategory, isReactionOrBoostNotification, notificationFallbackVerb, notificationInlineActionLabel, OfficialBadgeIcon, resolveNotificationCornerIcon, SafeForumExcerptHtml, SmoothRefreshIcon, StatusEmojiIcon, trustLevelLabel } from "./sharedUi";

export const BadgeDetailModal: React.FC<{
  badge: GrantedBadge;
  isAuthorized?: boolean;
  currentUser?: UserProfile | null;
  onProfileUpdated?: () => void;
  onClose: () => void;
}> = ({ badge, isAuthorized = false, currentUser = null, onProfileUpdated, onClose }) => {
  const [detailBadge, setDetailBadge] = useState<GrantedBadge>(badge);
  const [equipping, setEquipping] = useState(false);
  const [equipFeedback, setEquipFeedback] = useState<string | null>(null);
  const [localEquippedTitle, setLocalEquippedTitle] = useState<string | null | undefined>(
    currentUser?.userTitle
  );

  useEffect(() => {
    setDetailBadge(badge);
    setEquipFeedback(null);
    setLocalEquippedTitle(currentUser?.userTitle);
  }, [badge, currentUser?.userTitle]);

  useEffect(() => {
    if (!badge.id || badge.id <= 0) return;
    let alive = true;
    fetchBadgeDetailById(badge.id)
      .then((fetched) => {
        if (!alive || !fetched) return;
        setDetailBadge((prev) => ({
          ...prev,
          ...fetched,
          longDescription: fetched.longDescription || prev.longDescription,
          description: fetched.description || prev.description,
          grantCount: fetched.grantCount || prev.grantCount,
          allowTitle: fetched.allowTitle ?? prev.allowTitle,
          imageUrl: fetched.imageUrl || prev.imageUrl,
          icon: fetched.icon || prev.icon,
          count: prev.count ?? fetched.count,
          grantedAt: prev.grantedAt || fetched.grantedAt,
          isFirstTimeGrant: prev.isFirstTimeGrant,
          isEarned: prev.isEarned,
        }));
      })
      .catch(() => {});
    return () => {
      alive = false;
    };
  }, [badge.id]);

  const tier = badgeTierMeta(detailBadge.badgeTypeId);
  const descHtml =
    detailBadge.longDescription ||
    detailBadge.description ||
    "由 LINUX DO 社区颁发的荣誉徽章。";
  const canToggleTitle = Boolean(
    isAuthorized && currentUser && detailBadge.allowTitle && detailBadge.isEarned
  );
  const isEquipped =
    Boolean(localEquippedTitle) &&
    localEquippedTitle!.trim() === detailBadge.name.trim();

  const handleToggleTitle = async () => {
    if (!currentUser || equipping) return;
    setEquipping(true);
    setEquipFeedback(null);
    const nextTitle = isEquipped ? "" : detailBadge.name;
    try {
      await updateUserProfileInfo(currentUser.username, { title: nextTitle });
      await refreshCurrentUserSession().catch(() => {});
      setLocalEquippedTitle(nextTitle || null);
      onProfileUpdated?.();
      setEquipFeedback(nextTitle ? `已设为个人头衔「${detailBadge.name}」` : "已取消个人头衔");
    } catch (err: any) {
      setEquipFeedback(err?.message || "设置头衔失败，请稍后重试");
    } finally {
      setEquipping(false);
    }
  };

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center bg-black/62 p-4"
      onClick={onClose}
    >
      <div
        className="w-[380px] max-w-full rounded-2xl p-5 shadow-2xl"
        style={{
          backgroundColor: "var(--card-surface)",
          border: "0.5px solid var(--hairline)",
        }}
        onClick={(e) => e.stopPropagation()}
      >
        <div className="flex items-start justify-between">
          <span
            className="inline-flex items-center gap-1.5 rounded-full px-2.5 py-0.5 text-[11.5px] font-semibold"
            style={{
              backgroundColor: `${tier.color}1C`,
              color: tier.color,
            }}
          >
            <span className="h-2 w-2 rounded-full" style={{ backgroundColor: tier.color }} />
            <span>{tier.label}</span>
          </span>
          <button
            type="button"
            onClick={onClose}
            className="lindo-interactive flex h-7 w-7 items-center justify-center rounded-full"
            style={{ color: "var(--ink-secondary)" }}
          >
            <LinDoIcons.Close size={15} />
          </button>
        </div>

        <div className="mt-4 flex flex-col items-center text-center">
          <div
            className="flex h-16 w-16 items-center justify-center rounded-2xl"
            style={{
              backgroundColor: `${tier.color}16`,
              border: `0.5px solid ${tier.color}40`,
            }}
          >
            <OfficialBadgeIcon badge={detailBadge} size={34} />
          </div>

          <h3 className="mt-3 text-[17px] font-bold" style={{ color: "var(--ink-primary)" }}>
            {detailBadge.name}
          </h3>

          <SafeForumExcerptHtml
            html={descHtml}
            className="lindo-cooked lindo-excerpt-html mt-2 text-[13px] leading-relaxed"
            style={{ color: "var(--ink-secondary)" }}
            onLinkClick={(href) => openUrl(href)}
          />

          <div
            className="mt-4 flex flex-wrap items-center justify-center gap-2 text-[11.5px]"
            style={{ color: "var(--ink-tertiary)" }}
          >
            {Boolean(detailBadge.grantCount && detailBadge.grantCount > 0) && (
              <span
                className="rounded-full px-2.5 py-0.5 tabular-nums"
                style={{ backgroundColor: "var(--subtle-surface)" }}
              >
                共 {formatCompactCount(detailBadge.grantCount)} 人获得
              </span>
            )}
            {detailBadge.isFirstTimeGrant && (
              <span
                className="rounded-full px-2.5 py-0.5 font-medium"
                style={{
                  backgroundColor: "var(--active-chip-bg)",
                  color: "var(--brand-gold)",
                }}
              >
                首次于此楼解锁
              </span>
            )}
            {detailBadge.count && detailBadge.count > 1 && (
              <span
                className="rounded-full px-2.5 py-0.5 font-semibold tabular-nums"
                style={{ backgroundColor: "var(--subtle-surface)", color: tier.color }}
              >
                已获 ×{detailBadge.count}
              </span>
            )}
          </div>

          {canToggleTitle && (
            <div className="mt-4 w-full">
              <button
                type="button"
                disabled={equipping}
                onClick={() => void handleToggleTitle()}
                className="w-full rounded-xl py-2 text-[13px] font-semibold cursor-pointer disabled:opacity-55"
                style={
                  isEquipped
                    ? {
                        backgroundColor: "var(--subtle-surface)",
                        border: "0.5px solid var(--hairline)",
                        color: "var(--ink-secondary)",
                      }
                    : {
                        backgroundColor: "var(--publish-btn-bg)",
                        color: "var(--publish-btn-fg)",
                      }
                }
              >
                {equipping ? "保存中..." : isEquipped ? "取消头衔" : "设为个人头衔"}
              </button>
              {equipFeedback && (
                <p className="mt-1.5 text-[11.8px]" style={{ color: "var(--ink-secondary)" }}>
                  {equipFeedback}
                </p>
              )}
            </div>
          )}
        </div>
      </div>
    </div>
  );
};

/* ==================== 0. 欢迎首屏 (LinDoWelcomeScreen 1:1 对齐) ==================== */
