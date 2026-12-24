// @contract
// Owned state:    none (welcome / guest / login entry screen)
// Inputs/Events:  WelcomeLoginScreen props
// Forbidden:      bypassing Rust session auth state machine
// Log tag:        [desktop.screens.welcome]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/loginUnification.test.ts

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

export const WelcomeLoginScreen: React.FC<{
  isDark: boolean;
  isMacos?: boolean;
  showHeader?: boolean;
  statusMessage?: string | null;
  hasSavedAccounts?: boolean;
  onPrimaryWebLogin: () => void;
  onBrowserOneClickAuth: () => void;
  onOpenQrLogin?: () => void;
  onOpenSavedAccounts?: () => void;
  onGuestBrowse?: (saved: boolean) => void;
  networkSettings?: React.ReactNode;
  onToggleDark?: () => void;
}> = ({
  isDark,
  isMacos = false,
  showHeader = true,
  statusMessage,
  hasSavedAccounts = false,
  onPrimaryWebLogin,
  onBrowserOneClickAuth,
  onOpenQrLogin,
  onOpenSavedAccounts,
  onGuestBrowse,
  networkSettings,
  onToggleDark,
}) => {
  const isWaitingBrowserCallback = Boolean(
    statusMessage && statusMessage.includes("浏览器")
  );
  return (
    <div
      className="flex h-full w-full flex-col items-center justify-between select-none"
      style={{ backgroundColor: "var(--canvas)", color: "var(--ink-primary)" }}
    >
      {showHeader && (
        <header
          onMouseDown={handleTitlebarMouseDown}
          className={`flex h-12 w-full items-center justify-between ${
            isMacos ? "pl-[80px]" : "pl-5"
          }`}
          style={{ paddingRight: "calc(16px + var(--win-caption-width))" }}
        >
          <div className="flex items-center gap-2">
            <BrandMarkIcon sizePx={28} alt="Lindo" />
            <span className="text-[19px] font-extrabold tracking-tight">
              <span>Lin</span>
              <span style={{ color: "var(--logo-do)" }}>do</span>
            </span>
            <span className="ml-1 text-[11.5px]" style={{ color: "var(--ink-tertiary)" }}>
              真诚 · 友善 · 团结 · 专业
            </span>
          </div>
          {onToggleDark && (
            <button
              type="button"
              onClick={onToggleDark}
              title={isDark ? "切换至浅色模式" : "切换至深色模式"}
              className="lindo-no-drag lindo-interactive flex h-9 w-9 items-center justify-center rounded-full"
              style={{ color: "var(--ink-secondary)" }}
            >
              {isDark ? <LinDoIcons.Sun size={19} /> : <LinDoIcons.Moon size={19} />}
            </button>
          )}
        </header>
      )}

      <div className="flex w-full max-w-[440px] flex-1 flex-col justify-between px-6 py-5">
        <div className="flex flex-1 flex-col items-center justify-center py-4 text-center">
          <MascotIllustration pose="greeting" sizePx={144} alt="零度娘向你挥手" />
          <h1
            className="mt-4 text-[24px] font-semibold tracking-tight"
            style={{ color: "var(--ink-primary)" }}
          >
            登录 Lindo
          </h1>
          {statusMessage && (
            <p className="mt-3 text-[13px] leading-5" style={{ color: "var(--ink-secondary)" }}>
              {statusMessage}
            </p>
          )}
        </div>

        <div className="w-full space-y-2.5">
          <button
            type="button"
            onClick={onPrimaryWebLogin}
            className="flex min-h-[52px] w-full items-center justify-center gap-2.5 rounded-2xl px-5 py-3.5 text-[15px] font-bold transition-opacity hover:opacity-92 cursor-pointer"
            style={{
              backgroundColor: "var(--publish-btn-bg)",
              color: "var(--publish-btn-fg)",
            }}
          >
            <span>使用 Linuxdo 登录</span>
            <LinDoIcons.ArrowRight size={18} />
          </button>

          <button
            type="button"
            onClick={onBrowserOneClickAuth}
            className="lindo-interactive flex min-h-[50px] w-full items-center justify-center gap-2 rounded-2xl px-5 py-3 text-[14.5px] font-medium"
            style={{
              border: "0.5px solid var(--hairline)",
              color: "var(--ink-primary)",
            }}
          >
            <LinDoIcons.Globe size={17} style={{ color: "var(--ink-secondary)" }} />
            <span>
              {isWaitingBrowserCallback
                ? "重新打开浏览器授权"
                : "系统浏览器授权"}
            </span>
          </button>

          {onOpenQrLogin && (
            <button
              type="button"
              onClick={onOpenQrLogin}
              className="lindo-interactive flex min-h-[46px] w-full items-center justify-center gap-2 rounded-2xl px-5 py-2.5 text-[14px] font-medium"
              style={{
                border: "0.5px solid var(--hairline)",
                color: "var(--ink-primary)",
              }}
            >
              <LinDoIcons.QrCode size={16} style={{ color: "var(--ink-secondary)" }} />
              <span>二维码 / 口令登录</span>
            </button>
          )}

          {hasSavedAccounts && onOpenSavedAccounts && (
            <button
              type="button"
              onClick={onOpenSavedAccounts}
              className="lindo-interactive flex min-h-[42px] w-full items-center justify-center rounded-xl text-[14px] font-medium"
              style={{ color: "var(--ink-secondary)" }}
            >
              切换账号
            </button>
          )}

          {onGuestBrowse && <GuestWelcome browse={onGuestBrowse} />}
          {networkSettings}

          {showHeader && (
            <div
              className="pt-2 text-center text-[10.5px] tracking-wider"
              style={{ color: "var(--ink-tertiary)" }}
            >
              LINUX DO 第三方客户端
            </div>
          )}
        </div>
      </div>
    </div>
  );
};

