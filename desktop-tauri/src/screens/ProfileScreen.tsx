// @contract
// Owned state:    local profile/settings/feedback modal state
// Inputs/Events:  ProfileSettingsView, buildAuthorFeedbackPayload, formatSiteVerifyStatusLabel
// Forbidden:      mutating session_generation outside BridgeEngine
// Log tag:        [desktop.screens.profile]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/pinnedButtonAndFeedbackModal.test.ts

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
import { PanelRightToggleIcon } from "./MessagesScreen";
import { ConfirmDialog } from "./AuthModals";
import { BetaUpdateConfirmModal, ExternalLinkSafetyModal } from "./UpdateNotice";
import { SettingRow, SettingsFontSlider, SettingsSegmentedChoices, SettingsThemeSwatches, ToggleSettingRow } from "./SettingsScreen";
import { historyCloudSearchCache, formatProfileReadTime, userActionTypeLabel } from "./SearchScreen";
import { classifyVerifyRecoveryError, resolveVerifyRecoveryLabel, type SubLoadErrorState } from "./DiscoverScreen";
import { NetworkRoutingSetting, VisualStyleChoices } from "./SettingsScreen";
import { VerificationFaqPanel } from "./VerificationFaqPanel";

import { AuthorFeedbackModal, buildAuthorFeedbackPayload, desktopPlatformName, type FeedbackCategoryKey } from "./profile/AuthorFeedbackModal";
import { AppearancePreviewVisual, ExpandableSetting, GroupHeader, hexLuminance } from "./profile/ProfileSettingPrimitives";
export { AuthorFeedbackModal, buildAuthorFeedbackPayload, type FeedbackCategoryKey } from "./profile/AuthorFeedbackModal";
export { AppearancePreviewVisual, ExpandableSetting, GroupHeader, hexLuminance } from "./profile/ProfileSettingPrimitives";

export function formatSiteVerifyStatusLabel(params: {
  cfAttentionNeeded?: boolean;
  verifyActive?: boolean;
  connectionRecovering?: boolean;
  connectionPending?: boolean;
  lastVerifiedAtMs?: number | null;
  nowMs?: number;
}): string {
  if (params.connectionRecovering) return "网页验证已通过，正在读取论坛数据…";
  if (params.connectionPending) return "连接未恢复 · 重试连接";
  if (params.verifyActive) return "验证中…";
  if (params.cfAttentionNeeded) return "待验证";
  if (params.lastVerifiedAtMs != null) {
    const now = params.nowMs ?? Date.now();
    const elapsedMs = Math.max(0, now - params.lastVerifiedAtMs);
    if (elapsedMs < 60_000) return "刚刚已验证";
    if (elapsedMs < 3_600_000) {
      return `${Math.floor(elapsedMs / 60_000)} 分钟前已验证`;
    }
  }
  return "刷新验证票据";
}

/* ==================== 3. 个人中心与设置 (CommunityProfileScreen 1:1 对齐) ==================== */
export function resolveConnectQuickChipLabel(trustLevel?: number | null): string {
  if (typeof trustLevel === "number" && Number.isFinite(trustLevel) && trustLevel >= 0 && trustLevel <= 1) {
    return "Connect 进度";
  }
  return "Connect";
}

export const ProfileSettingsView: React.FC<{
  isAuthorized: boolean;
  isDark: boolean;
  currentUser: UserProfile | null;
  savedAccounts: SavedAccountEntry[];
  preferences: UserPreferences;
  readFloors: Record<string, number>;
  drafts: Record<string, LocalDraftRecord>;
  knownTopics: TopicSummary[];
  onUpdatePreferences: (next: UserPreferences) => void;
  onToggleDark: () => void;
  onRequestLogin: () => void;
  onOpenAuthSheet: () => void;
  onOpenQrLoginSheet: () => void;
  onRequestGuestLogin: (title: string, subtitle: string) => void;
  onOpenInAppUrl: (url: string) => void;
  onDiagnosticChat?: (channel: number) => void;
  onRequestLogout: () => void;
  onOpenTopicById: (
    topicId: number,
    title: string,
    postNumber?: number,
    opts?: { newTab?: boolean }
  ) => void;
  onOpenWorkbench?: (
    section: ProfileWorkbenchSection,
    opts?: { activityFilter?: "1,4,5" | "4" | "5" | "1" | "pending" }
  ) => void;
  onResumeComposerDraft: (req: ComposerLaunchRequest) => void;
  onInspectUser: (username: string) => void;
  onInspectBadge?: (badge: GrantedBadge) => void;
  onHistoryCleared: () => void;
  onDraftsChanged: () => void;
  onProfileUpdated: () => void;
  updateInfo?: DesktopUpdateInfo | null;
  checkingUpdate?: boolean;
  onCheckUpdate?: () => void;
  checkingBetaUpdate?: boolean;
  installingBetaUpdate?: boolean;
  betaUpdateProgress?: UpdateProgressPayload | null;
  onConfirmBetaUpdate?: () => void;
  onOpenMessages?: () => void;
  onStartPm?: (recipient: string) => void;
  pinnedTopics?: Array<{
    topicId: number;
    title: string;
    slug?: string;
    categoryName?: string;
    pinnedAt: number;
  }>;
  onUnpinTopic?: (topicId: number) => void;
  onMovePinnedTopic?: (topicId: number, direction: "up" | "down") => void;
  openSheetRequest?: {
    sheet: "activity";
    activityFilter: "pending";
    nonce: number;
  } | null;
  onConsumeOpenSheetRequest?: () => void;
  resetNonce?: number;
  cfAttentionNeeded?: boolean;
  verifyActive?: boolean;
  connectionRecovering?: boolean;
  connectionPending?: boolean;
  lastVerifiedAtMs?: number | null;
  onTriggerVerify?: () => void;
  systemDark?: boolean;
  onSelectAppIcon?: (nextIconKey: string) => Promise<void> | void;
  appIconStatus?: { error?: string | null; appliedKey?: string | null };
}> = ({
  isAuthorized,
  isDark,
  currentUser,
  savedAccounts,
  preferences,
  readFloors,
  drafts,
  knownTopics,
  onUpdatePreferences,
  onToggleDark,
  onRequestLogin,
  onOpenAuthSheet,
  onOpenQrLoginSheet,
  onRequestGuestLogin,
  onOpenInAppUrl,
  onDiagnosticChat,
  onRequestLogout,
  onOpenTopicById,
  onOpenWorkbench,
  onResumeComposerDraft,
  onInspectUser,
  onInspectBadge,
  onHistoryCleared,
  onDraftsChanged,
  onProfileUpdated,
  updateInfo,
  checkingUpdate = false,
  onCheckUpdate,
  checkingBetaUpdate = false,
  installingBetaUpdate = false,
  betaUpdateProgress = null,
  onConfirmBetaUpdate,
  onOpenMessages,
  onStartPm,
  pinnedTopics = [],
  onUnpinTopic,
  onMovePinnedTopic,
  openSheetRequest,
  onConsumeOpenSheetRequest,
  resetNonce = 0,
  lastVerifiedAtMs = null,
  onTriggerVerify,
  systemDark,
  onSelectAppIcon,
  appIconStatus,
}) => {
  const platformName = desktopPlatformName();
  const profileScrollRef = useRef<HTMLDivElement | null>(null);
  const [expandedRow, setExpandedRow] = useState<
    | "appearance"
    | "themeStyle"
    | "colorScheme"
    | "theme"
    | "app_icon"
    | "density"
    | "font"
    | "defaultFeedSort"
    | "shortcuts"
    | null
  >(null);
  const [subSheet, setSubSheet] = useState<
    | "bookmarks"
    | "history"
    | "drafts"
    | "activity"
    | "follows"
    | "badges"
    | "about"
    | null
  >(null);
  const [showDiagnosticsExport, setShowDiagnosticsExport] = useState(false);
  const [showAuthorFeedback, setShowAuthorFeedback] = useState(false);

  const prevResetNonceRef = useRef(resetNonce);
  useEffect(() => {
    if (resetNonce === prevResetNonceRef.current) return;
    prevResetNonceRef.current = resetNonce;
    setSubSheet(null);
    setShowDiagnosticsExport(false);
    setShowAuthorFeedback(false);
    setShowBetaConfirm(false);
    profileScrollRef.current?.scrollTo({ top: 0, behavior: "smooth" });
  }, [resetNonce]);

  useEffect(() => {
    if (!showAuthorFeedback) return;
    const onKeyDown = (ev: KeyboardEvent) => {
      if (isImeComposingEvent(ev)) return;
      if (ev.key === "Escape") {
        ev.preventDefault();
        setShowAuthorFeedback(false);
      }
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [showAuthorFeedback]);
  const [showBetaConfirm, setShowBetaConfirm] = useState(false);
  const [showClearCacheConfirm, setShowClearCacheConfirm] = useState(false);
  const [cacheClearedNotice, setCacheClearedNotice] = useState<string | null>(null);
  const [showArchiveConfirm, setShowArchiveConfirm] = useState(false);
  const [archiveState, setArchiveState] = useState<"idle" | "pending" | "requested" | "quota">("idle");
  const [archiveError, setArchiveError] = useState<string | null>(null);

  useEffect(() => {
    setArchiveState("idle");
    setArchiveError(null);
    setShowArchiveConfirm(false);
  }, [currentUser?.username, isAuthorized]);

  const [bookmarks, setBookmarks] = useState<any[]>([]);
  const [bookmarksPage, setBookmarksPage] = useState(0);
  const [bookmarksHasMore, setBookmarksHasMore] = useState(false);
  const [loadingMoreBookmarks, setLoadingMoreBookmarks] = useState(false);
  const [bookmarksError, setBookmarksError] = useState<SubLoadErrorState | null>(null);
  const [historyTopics, setHistoryTopics] = useState<TopicSummary[]>([]);
  const [localHistory, setLocalHistory] = useState<LocalHistoryItem[]>([]);
  const [historyPage, setHistoryPage] = useState(0);
  const [historyHasMore, setHistoryHasMore] = useState(false);
  const [loadingMoreHistory, setLoadingMoreHistory] = useState(false);
  const [historyError, setHistoryError] = useState<SubLoadErrorState | null>(null);
  const historySearchInput = useImeSearchInput("");
  const historySearchQuery = historySearchInput.committedValue;
  const deferredHistorySearchQuery = useDeferredValue(historySearchQuery);
  const readFloorsRef = useRef(readFloors);
  readFloorsRef.current = readFloors;
  const historySearchSeqRef = useRef(0);
  const [historyCloudHits, setHistoryCloudHits] = useState<SearchableHistoryItem[]>([]);
  const [historyCloudSearching, setHistoryCloudSearching] = useState(false);
  const [cloudDrafts, setCloudDrafts] = useState<CloudDraftItem[]>([]);
  const [draftsError, setDraftsError] = useState<SubLoadErrorState | null>(null);
  const [showClearAllDraftsConfirm, setShowClearAllDraftsConfirm] = useState(false);
  const [activityFilter, setActivityFilter] = useState<"1,4,5" | "4" | "5" | "1" | "pending">("1,4,5");
  const [activities, setActivities] = useState<any[]>([]);
  const [pendingPosts, setPendingPosts] = useState<PendingPostItem[]>([]);
  const [expandedPendingId, setExpandedPendingId] = useState<number | null>(null);
  const [activityHasMore, setActivityHasMore] = useState(false);
  const [loadingMoreActivity, setLoadingMoreActivity] = useState(false);
  const [activityError, setActivityError] = useState<SubLoadErrorState | null>(null);
  const [followTab, setFollowTab] = useState<"following" | "followers">("following");
  const [followUsers, setFollowUsers] = useState<FollowUserEntry[]>([]);
  const [followsError, setFollowsError] = useState<SubLoadErrorState | null>(null);
  const [badgeTab, setBadgeTab] = useState<"mine" | "site">("mine");
  const [badges, setBadges] = useState<any[]>([]);
  const [badgesError, setBadgesError] = useState<SubLoadErrorState | null>(null);
  const [earnedBadgeIds, setEarnedBadgeIds] = useState<Set<number>>(new Set());
  const badgeSearchInput = useImeSearchInput("");
  const deferredBadgeSearch = useDeferredValue(badgeSearchInput.committedValue);
  const [badgeTierFilter, setBadgeTierFilter] = useState<"ALL" | "GOLD" | "SILVER" | "BRONZE" | "EARNED">("ALL");

  const filteredBadges = useMemo(() => {
    if (subSheet !== "badges") return [];
    const bq = deferredBadgeSearch.trim().toLowerCase();
    return badges.filter((b: any) => {
      const bId = Number(b.id ?? 0);
      const bType = Number(b.badge_type_id ?? 3);
      const isEarned = badgeTab === "mine" || earnedBadgeIds.has(bId);
      if (badgeTierFilter === "GOLD" && bType !== 1) return false;
      if (badgeTierFilter === "SILVER" && bType !== 2) return false;
      if (badgeTierFilter === "BRONZE" && bType !== 3) return false;
      if (badgeTierFilter === "EARNED" && !isEarned) return false;
      if (bq) {
        const hay = `${String(b.name || "")} ${String(b.description || "")}`.toLowerCase();
        if (!hay.includes(bq)) return false;
      }
      return true;
    });
  }, [subSheet, badges, badgeTab, earnedBadgeIds, badgeTierFilter, deferredBadgeSearch]);
  const [subRetryNonce, setSubRetryNonce] = useState(0);
  const [subLoading, setSubLoading] = useState(false);
  const [toast, setToast] = useState<string | null>(null);
  const [editingBookmarkRow, setEditingBookmarkRow] = useState<any | null>(null);
  const lastHandledVerifyAtRef = useRef<number | null>(lastVerifiedAtMs);

  useEffect(() => {
    if (!cacheClearedNotice) return;
    const t = setTimeout(() => setCacheClearedNotice(null), 2600);
    return () => clearTimeout(t);
  }, [cacheClearedNotice]);

  useEffect(() => {
    setPendingPosts([]);
    setExpandedPendingId(null);
  }, [currentUser?.username, isAuthorized]);

  useEffect(() => {
    if (!openSheetRequest) return;
    if (openSheetRequest.sheet === "activity") {
      if (onOpenWorkbench) {
        onOpenWorkbench("activity", { activityFilter: openSheetRequest.activityFilter });
      } else {
        setActivityFilter(openSheetRequest.activityFilter);
        setSubSheet("activity");
        setSubRetryNonce((n) => n + 1);
      }
    }
    onConsumeOpenSheetRequest?.();
  }, [openSheetRequest, onConsumeOpenSheetRequest, onOpenWorkbench]);

  useEffect(() => {
    if (!toast) return;
    const t = setTimeout(() => setToast(null), 2600);
    return () => clearTimeout(t);
  }, [toast]);

  useEffect(() => {
    if (!subSheet) {
      setSubLoading(false);
      return;
    }
    if (subSheet === "about") {
      setSubLoading(false);
      return;
    }
    let cancelled = false;
    if (subSheet === "bookmarks" && isAuthorized && currentUser?.username) {
      setSubLoading(true);
      setBookmarksError(null);
      setBookmarksPage(0);
      fetchUserBookmarksPage(currentUser.username, 0)
        .then((res) => {
          if (cancelled) return;
          setBookmarks(res.bookmarks);
          setBookmarksHasMore(res.hasMore);
          ingestBookmarkNamesIntoHistory(
            currentUser.username,
            res.bookmarks.map((b: any) => b?.name)
          );
        })
        .catch((err: any) => {
          if (cancelled) return;
          setBookmarksError(classifyVerifyRecoveryError(err, "书签加载失败，请重试"));
        })
        .finally(() => {
          if (!cancelled) setSubLoading(false);
        });
    } else if (subSheet === "history") {
      const localSnap = getLocalTopicHistory();
      setLocalHistory(localSnap);
      setHistoryPage(0);
      setHistoryError(null);
      historySearchInput.setDirect("");
      setHistoryCloudHits([]);
      setHistoryCloudSearching(false);
      if (isAuthorized) {
        setSubLoading(localSnap.length === 0);
        fetchReadHistoryTopics(0)
          .then((res) => {
            if (cancelled) return;
            setHistoryTopics(res.topics);
            setHistoryHasMore(res.hasMore);
            setHistoryError(null);
          })
          .catch((err: any) => {
            if (cancelled) return;
            setHistoryTopics([]);
            setHistoryHasMore(false);
            setHistoryError(classifyVerifyRecoveryError(err, "云端阅读历史加载失败，请重试"));
          })
          .finally(() => {
            if (!cancelled) setSubLoading(false);
          });
      } else {
        setHistoryTopics([]);
        setHistoryHasMore(false);
        setSubLoading(false);
      }
    } else if (subSheet === "drafts" && isAuthorized) {
      setSubLoading(true);
      setDraftsError(null);
      fetchCloudDrafts()
        .then((list) => {
          if (cancelled) return;
          setCloudDrafts(list);
          setDraftsError(null);
        })
        .catch((err: any) => {
          if (cancelled) return;
          setCloudDrafts([]);
          setDraftsError(classifyVerifyRecoveryError(err, "云端草稿加载失败，请重试"));
        })
        .finally(() => {
          if (!cancelled) setSubLoading(false);
        });
    } else if (subSheet === "activity" && isAuthorized && currentUser?.username) {
      setSubLoading(true);
      setActivityError(null);
      if (activityFilter === "pending") {
        setActivityHasMore(false);
        fetchPendingPosts(currentUser.username)
          .then((list) => {
            if (cancelled) return;
            setPendingPosts(list);
            setActivityError(null);
          })
          .catch((err: any) => {
            if (cancelled) return;
            setPendingPosts([]);
            setActivityError(classifyVerifyRecoveryError(err, "待审核列表加载失败，请重试"));
          })
          .finally(() => {
            if (!cancelled) setSubLoading(false);
          });
      } else {
        fetchUserActions(currentUser.username, activityFilter, 0)
          .then((list) => {
            if (cancelled) return;
            setActivities(list);
            setActivityHasMore(list.length >= 25);
          })
          .catch((err: any) => {
            if (cancelled) return;
            setActivityError(classifyVerifyRecoveryError(err, "动态加载失败，请重试"));
          })
          .finally(() => {
            if (!cancelled) setSubLoading(false);
          });
      }
    } else if (subSheet === "follows" && isAuthorized && currentUser?.username) {
      setSubLoading(true);
      setFollowsError(null);
      fetchUserFollowList(currentUser.username, followTab === "followers", currentUser.username)
        .then((list) => {
          if (cancelled) return;
          setFollowUsers(list);
          setFollowsError(null);
        })
        .catch((err: any) => {
          if (cancelled) return;
          setFollowUsers([]);
          setFollowsError(classifyVerifyRecoveryError(err, "关注列表加载失败，请重试"));
        })
        .finally(() => {
          if (!cancelled) setSubLoading(false);
        });
    } else if (subSheet === "badges") {
      setSubLoading(true);
      setBadgesError(null);
      const isMine = badgeTab === "mine" && isAuthorized && Boolean(currentUser?.username);
      const p = isMine
        ? fetchUserBadges(currentUser!.username)
        : Promise.all([
            fetchSiteBadges(),
            isAuthorized && currentUser?.username
              ? fetchUserBadges(currentUser.username).catch(() => [])
              : Promise.resolve([]),
          ]).then(([siteList, mineList]) => {
            if (!cancelled) {
              setEarnedBadgeIds(new Set(mineList.map((m: any) => Number(m.id ?? m.badge_id ?? 0)).filter(Boolean)));
            }
            return siteList;
          });
      p.then((list) => {
        if (cancelled) return;
        setBadges(list);
        setBadgesError(null);
        if (isMine) {
          setEarnedBadgeIds(new Set(list.map((m: any) => Number(m.id ?? m.badge_id ?? 0)).filter(Boolean)));
        }
      })
        .catch((err: any) => {
          if (cancelled) return;
          setBadgesError(classifyVerifyRecoveryError(err, "徽章数据加载失败，请重试"));
        })
        .finally(() => {
          if (!cancelled) setSubLoading(false);
        });
    }
    return () => {
      cancelled = true;
    };
  }, [subSheet, isAuthorized, currentUser?.username, activityFilter, followTab, badgeTab, subRetryNonce]);

  useEffect(() => {
    if (!lastVerifiedAtMs || lastVerifiedAtMs === lastHandledVerifyAtRef.current) return;
    lastHandledVerifyAtRef.current = lastVerifiedAtMs;
    if (!subSheet || subSheet === "about") return;
    const shouldRecover =
      (subSheet === "bookmarks" && Boolean(bookmarksError)) ||
      (subSheet === "history" && Boolean(historyError)) ||
      (subSheet === "drafts" && Boolean(draftsError)) ||
      (subSheet === "activity" && Boolean(activityError)) ||
      (subSheet === "follows" && Boolean(followsError)) ||
      (subSheet === "badges" && Boolean(badgesError));
    if (shouldRecover) {
      setSubRetryNonce((n) => n + 1);
    }
  }, [
    lastVerifiedAtMs,
    subSheet,
    bookmarksError,
    historyError,
    draftsError,
    activityError,
    followsError,
    badgesError,
  ]);

  // 阅读历史云端深度补查（已登录时防抖请求 Discourse `in:seen`，仅响应已上屏词 + 60s 缓存 + 竞态保护）
  useEffect(() => {
    if (subSheet !== "history" || !isAuthorized) {
      historySearchSeqRef.current += 1;
      setHistoryCloudHits([]);
      setHistoryCloudSearching(false);
      return;
    }
    const seenQuery = buildSeenHistorySearchQuery(historySearchQuery);
    if (!seenQuery) {
      historySearchSeqRef.current += 1;
      setHistoryCloudHits([]);
      setHistoryCloudSearching(false);
      return;
    }
    const cached = historyCloudSearchCache.get(seenQuery);
    if (cached) {
      historySearchSeqRef.current += 1;
      setHistoryCloudHits(cached);
      setHistoryCloudSearching(false);
      return;
    }
    const seq = ++historySearchSeqRef.current;
    let cancelled = false;
    const timer = setTimeout(() => {
      if (cancelled || seq !== historySearchSeqRef.current) return;
      setHistoryCloudSearching(true);
      searchCommunity(seenQuery, 1)
        .then((res) => {
          if (cancelled || seq !== historySearchSeqRef.current) return;
          const mapped: SearchableHistoryItem[] = [];
          const seenTopicIds = new Set<number>();
          const floors = readFloorsRef.current;
          for (const hit of res.posts) {
            if (!hit.topicId || seenTopicIds.has(hit.topicId)) continue;
            seenTopicIds.add(hit.topicId);
            mapped.push({
              topicId: hit.topicId,
              title: hit.title,
              categoryName: hit.categoryName,
              categoryColorHex: hit.categoryColorHex,
              authorUsername: hit.username,
              authorAvatar: hit.avatarTemplate,
              replyCount: Math.max(0, (hit.postsCount || 1) - 1),
              timeIso: hit.createdAt,
              resumeFloor: floors[String(hit.topicId)] || hit.postNumber || undefined,
              fromCloudSearch: true,
            });
          }
          historyCloudSearchCache.set(seenQuery, mapped);
          setHistoryCloudHits(mapped);
        })
        .catch(() => {
          if (!cancelled && seq === historySearchSeqRef.current) setHistoryCloudHits([]);
        })
        .finally(() => {
          if (!cancelled && seq === historySearchSeqRef.current) setHistoryCloudSearching(false);
        });
    }, 360);
    return () => {
      cancelled = true;
      clearTimeout(timer);
    };
  }, [subSheet, isAuthorized, historySearchQuery]);

  const currentThemeSpec =
    BRAND_THEMES.find((t) => t.key === preferences.themeOption) ?? BRAND_THEMES[0];
  const currentFontPreset = nearestFontPreset(preferences.fontScale);
  const appearanceLabel =
    preferences.appearance === "light"
      ? "浅色"
      : preferences.appearance === "dark"
        ? "深色"
        : "跟随系统";

  const localDraftList = Object.values(drafts);

  return (
    <div
      className="flex h-full w-full flex-col"
      style={{ backgroundColor: "var(--card-surface)" }}
    >
      {/* 顶栏：我的 + 昼夜切换 */}
      <header
        onMouseDown={handleTitlebarMouseDown}
        className="lindo-hairline-b lindo-topbar-inset flex h-[50px] shrink-0 items-center justify-between pl-5"
        style={{ paddingRight: "calc(20px + var(--win-caption-width))" }}
      >
        <h1
          className="text-[19px] font-bold tracking-tight"
          style={{ color: "var(--ink-primary)" }}
        >
          我的
        </h1>
        <button
          type="button"
          onClick={onToggleDark}
          title={isDark ? "切换浅色模式" : "切换深色模式"}
          className="lindo-no-drag lindo-interactive flex h-8.5 w-8.5 items-center justify-center rounded-full"
          style={{ color: "var(--ink-primary)" }}
        >
          {isDark ? <LinDoIcons.Sun size={18} /> : <LinDoIcons.Moon size={18} />}
        </button>
      </header>

      <div ref={profileScrollRef} data-profile-scroll="1" className="lindo-scroll flex-1 min-h-0">
        <div data-profile-container="1" className="mx-auto w-full max-w-3xl pb-16">
          {/* 1. 个人信息 + 4 项线性图标快捷栏 */}
          <div className="@container lindo-hairline-b px-5 py-4">
            <div className={isAuthorized ? "grid items-center gap-3.5 @xl:grid-cols-[minmax(0,1fr)_auto]" : "grid gap-3.5"}>
              <div className="flex min-w-0 flex-wrap items-center justify-between gap-2">
                <div className="flex min-w-0 items-center gap-3">
                  {isAuthorized && currentUser ? (
                    <AvatarWithFlair
                      username={currentUser.username}
                      avatarTemplate={currentUser.avatarTemplate}
                      animatedAvatar={currentUser.animatedAvatar}
                      sizePx={52}
                    />
                  ) : (
                    <button
                      type="button"
                      onClick={() =>
                        onRequestGuestLogin(
                          "登录 LINUX DO",
                          "同步个人资料、收藏与通知"
                        )
                      }
                      aria-label="登录 LINUX DO"
                      className="flex h-[52px] w-[52px] shrink-0 items-center justify-center rounded-full cursor-pointer"
                      style={{
                        backgroundColor: "var(--subtle-surface)",
                        border: "0.5px solid var(--hairline)",
                        color: "var(--ink-secondary)",
                      }}
                    >
                      <LinDoIcons.User size={22} />
                    </button>
                  )}

                  <div className="min-w-0">
                    {isAuthorized && currentUser ? (
                      <>
                        <div className="flex items-center gap-2">
                          <span
                            className="truncate text-[18px] font-bold leading-tight"
                            style={{ color: "var(--ink-primary)" }}
                          >
                            {currentUser.displayName || currentUser.username}
                          </span>
                          {Number.isFinite(currentUser.trustLevel) && (
                            <span
                              title={trustLevelLabel(currentUser.trustLevel)}
                              className="shrink-0 rounded-full bg-[var(--active-chip-bg)] px-2 py-0.5 text-[11px] font-semibold text-[var(--active-chip-text)]"
                            >
                              Lv.{currentUser.trustLevel}
                            </span>
                          )}
                        </div>
                        <div className="mt-1 flex flex-wrap items-center gap-x-2 gap-y-1 text-[12px] text-[var(--ink-secondary)]">
                          <span className="max-w-full truncate">@{currentUser.username}</span>
                          {currentUser.userTitle?.trim() && (
                            <span
                              className={
                                isHolographicTitle(currentUser.userTitle)
                                  ? "lindo-title-holo max-w-full truncate"
                                  : "max-w-full truncate"
                              }
                            >
                              {currentUser.userTitle}
                            </span>
                          )}
                        </div>
                      </>
                    ) : (
                      <>
                        <div className="text-[18px] font-bold" style={{ color: "var(--ink-primary)" }}>
                          未登录游客
                        </div>
                        <div className="mt-0.5 text-[12.5px]" style={{ color: "var(--ink-secondary)" }}>
                          登录后同步个人资料、收藏与通知
                        </div>
                      </>
                    )}
                  </div>
                </div>

                {!isAuthorized && (
                  <div className="flex items-center gap-1.5">
                    {savedAccounts.length > 0 && (
                      <button
                        type="button"
                        onClick={onOpenAuthSheet}
                        className="lindo-interactive rounded-lg px-2.5 py-1.5 text-[13.5px] font-medium"
                        style={{ color: "var(--ink-secondary)" }}
                      >
                        切换账号
                      </button>
                    )}
                    <button
                      type="button"
                      onClick={onRequestLogin}
                      className="lindo-interactive rounded-lg px-2.5 py-1.5 text-[14px] font-semibold"
                      style={{ color: "var(--active-chip-text)" }}
                    >
                      登录
                    </button>
                  </div>
                )}
              </div>

              {/* 顶部 5 项线性图标快捷栏：我的帖子 | 收藏 | 历史 | 草稿 | 活动 */}
              <div role="group" aria-label="快捷入口" className="grid grid-cols-5 rounded-xl bg-[var(--subtle-surface)] p-1">
                {[
                  {
                    key: "topics",
                    label: "我的帖子",
                    icon: <LinDoIcons.BookOpen size={19} />,
                    guestTitle: "登录后查看我的帖子",
                    guestSub: "登录 LINUX DO 账号后可随时查看你发布过的所有话题",
                  },
                  {
                    key: "bookmarks",
                    label: "收藏",
                    icon: <LinDoIcons.Bookmark size={19} />,
                    guestTitle: "登录后使用我的收藏",
                    guestSub: "随时收藏干货好帖，跨端同步书签记录",
                  },
                  {
                    key: "history",
                    label: "历史",
                    icon: <LinDoIcons.HistoryClock size={19} />,
                    guestTitle: "",
                    guestSub: "",
                  },
                  {
                    key: "drafts",
                    label: "草稿",
                    icon: <LinDoIcons.FileText size={19} />,
                    guestTitle: "",
                    guestSub: "",
                  },
                  {
                    key: "activity",
                    label: "活动",
                    icon: <LinDoIcons.Calendar size={19} />,
                    guestTitle: "登录后查看个人动态",
                    guestSub: "登录 LINUX DO 账号后可查看发帖、回复与点赞记录",
                  },
                ].map((item) => (
                  <button
                    key={item.key}
                    type="button"
                    onClick={() => {
                      if ((item.key === "topics" || item.key === "bookmarks" || item.key === "activity") && !isAuthorized) {
                        onRequestGuestLogin(item.guestTitle, item.guestSub);
                      } else if (onOpenWorkbench) {
                        onOpenWorkbench(item.key as ProfileWorkbenchSection);
                      } else if (item.key === "topics") {
                        setActivityFilter("4");
                        setSubSheet("activity");
                      } else {
                        setSubSheet(item.key as any);
                      }
                    }}
                    className="lindo-interactive flex min-h-11 min-w-0 flex-wrap items-center justify-center gap-x-1.5 overflow-hidden rounded-lg px-1 @xl:px-2.5 cursor-pointer"
                  >
                    <span className="inline-flex shrink-0" style={{ color: "var(--ink-primary)" }}>{item.icon}</span>
                    <span className="max-w-full truncate whitespace-nowrap text-[12.8px] font-medium" style={{ color: "var(--ink-secondary)" }}>
                      {item.label}
                    </span>
                  </button>
                ))}
              </div>
            </div>

            {/* 社区资产与成长快捷入口：Connect / Credit 积分 / CDK（复用既有内置链接，零后台请求） */}
            <div role="group" aria-label="社区资产入口" className="mt-3 grid w-full grid-cols-3 gap-2">
                {[
                  {
                    key: "connect",
                    label: resolveConnectQuickChipLabel(isAuthorized ? currentUser?.trustLevel : null),
                    url: "https://connect.linux.do/",
                    icon: <LinDoIcons.ShieldCheck size={14.5} style={{ color: "#3B82F6" }} />,
                    guestTitle: "登录后访问 Connect 中心",
                    guestSub: "查看信任等级进度、保级指标与专属社区权益",
                  },
                  {
                    key: "credit",
                    label: "Credit 积分",
                    url: "https://credit.linux.do/",
                    icon: <LinDoIcons.Coins size={14.5} style={{ color: "#F59E0B" }} />,
                    guestTitle: "登录后查看 Credit 积分",
                    guestSub: "登录 LINUX DO 账号后可访问 Credit 积分中心",
                  },
                  {
                    key: "cdk",
                    label: "CDK",
                    url: "https://cdk.linux.do/",
                    icon: <LinDoIcons.Gift size={14.5} style={{ color: "#EC4899" }} />,
                    guestTitle: "登录后访问 CDK 分发",
                    guestSub: "登录 LINUX DO 账号后可发布与领取社区福利",
                  },
                ].map((asset) => (
                  <button
                    key={asset.key}
                    type="button"
                    data-testid={`profile-asset-${asset.key}`}
                    onClick={() => {
                      if (isAuthorized) onOpenInAppUrl(asset.url);
                      else onRequestGuestLogin(asset.guestTitle, asset.guestSub);
                    }}
                    className="lindo-interactive flex min-h-9 min-w-0 items-center justify-center gap-1.5 overflow-hidden rounded-[10px] px-2.5 text-[12px] font-medium whitespace-nowrap cursor-pointer"
                    style={{
                      backgroundColor: "var(--subtle-surface)",
                      border: "0.5px solid var(--hairline)",
                      color: "var(--ink-primary)",
                    }}
                  >
                    <span className="inline-flex shrink-0">{asset.icon}</span>
                    <span className="min-w-0 truncate">{asset.label}</span>
                  </button>
                ))}
            </div>
          </div>

          {/* 2. 社区与账号 */}
          <div className="lindo-hairline-b">
            <GroupHeader title="社区与账号" />
            <SettingRow
              icon={<LinDoIcons.Trophy size={19} />}
              title="社区徽章墙"
              onClick={() => {
                setBadgeTab(isAuthorized ? "mine" : "site");
                setSubSheet("badges");
              }}
            />
            <SettingRow
              icon={<LinDoIcons.Users size={19} />}
              title="关注与粉丝"
              onClick={() => {
                if (isAuthorized && currentUser) {
                  setSubSheet("follows");
                } else {
                  onRequestGuestLogin(
                    "登录后查看关注与粉丝",
                    "关注感兴趣的佬友，订阅他们的最新动态"
                  );
                }
              }}
            />
            <SettingRow
              icon={<LinDoIcons.Sparkles size={19} />}
              title="个人资料与站点偏好"
              onClick={() => isAuthorized ? onOpenInAppUrl("https://linux.do/my/preferences")
                : onRequestGuestLogin("登录后编辑资料", "登录后管理个人资料和通知偏好")}
            />
            <SettingRow
              icon={<LinDoIcons.Globe size={19} />}
              title="账号管理"
              value={
                isAuthorized && currentUser
                  ? `@${currentUser.username}`
                  : savedAccounts.length > 0
                    ? `已保存 ${savedAccounts.length} 个账号`
                    : "登录 / 切换账号"
              }
              onClick={onOpenAuthSheet}
            />
            <SettingRow
              icon={<LinDoIcons.QrCode size={19} />}
              title="登录二维码"
              value={isAuthorized && currentUser ? "生成二维码与口令" : "二维码 / 口令登录"}
              hideDivider
              onClick={onOpenQrLoginSheet}
            />
          </div>

          {/* 3. 外观与动效 */}
          <div className="lindo-hairline-b">
            <GroupHeader title="外观与动效" />
            <ExpandableSetting
              icon={<LinDoIcons.Sun size={19} />}
              title="外观"
              value={appearanceLabel}
              valueVisual={<AppearancePreviewVisual mode={preferences.appearance} />}
              expanded={expandedRow === "appearance"}
              onToggle={() =>
                setExpandedRow(expandedRow === "appearance" ? null : "appearance")
              }
            >
              <SettingsSegmentedChoices
                options={[
                  {
                    key: "light" as const,
                    label: "浅色",
                    visual: <AppearancePreviewVisual mode="light" />,
                  },
                  {
                    key: "dark" as const,
                    label: "深色",
                    visual: <AppearancePreviewVisual mode="dark" />,
                  },
                  {
                    key: "system" as const,
                    label: "跟随系统",
                    visual: <AppearancePreviewVisual mode="system" />,
                  },
                ]}
                selected={preferences.appearance}
                onSelect={(next) =>
                  onUpdatePreferences({ ...preferences, appearance: next })
                }
              />
            </ExpandableSetting>

            <ExpandableSetting
              icon={<LinDoIcons.Layers size={19} />}
              title="界面主题"
              value={normalizeThemeStyle(preferences.themeStyle) === "lightweight" ? "轻量" : "标准"}
              expanded={expandedRow === "themeStyle"}
              onToggle={() =>
                setExpandedRow(expandedRow === "themeStyle" ? null : "themeStyle")
              }
            >
              <div className="space-y-2">
                <div className="flex justify-end"><CopyFeature id="appearance"/></div>
                <VisualStyleChoices value={preferences.themeStyle}
                  onSelect={themeStyle => onUpdatePreferences({ ...preferences, themeStyle })} />
                <p className="text-[11.5px] leading-relaxed" style={{ color: "var(--ink-tertiary)" }}>
                  {normalizeThemeStyle(preferences.themeStyle) === "lightweight"
                    ? "保留主题色，自动关闭装饰动效并隐藏看板娘形象"
                    : "标准主题（默认）：保留毛玻璃层次、品牌主题色与社区视觉细节"}
                </p>
              </div>
            </ExpandableSetting>

            {(() => {
              const currentPresetKey = normalizeColorSchemePreset(preferences.colorSchemePreset);
              const currentPresetSpec =
                COLOR_SCHEME_PRESETS.find((item) => item.key === currentPresetKey) ??
                COLOR_SCHEME_PRESETS[0];
              return (
                <ExpandableSetting
                  icon={<LinDoIcons.Sliders size={19} />}
                  title="配色预设"
                  value={currentPresetSpec.label}
                  valueVisual={
                    <span className="inline-flex items-center -space-x-1">
                      <span
                        className="h-[14px] w-[14px] rounded-full"
                        style={{
                          backgroundColor: currentPresetSpec.lightCanvas,
                          border: "0.5px solid var(--hairline)",
                        }}
                      />
                      <span
                        className="h-[14px] w-[14px] rounded-full"
                        style={{
                          backgroundColor: currentPresetSpec.darkCanvas,
                          border: "0.5px solid var(--hairline)",
                        }}
                      />
                    </span>
                  }
                  expanded={expandedRow === "colorScheme"}
                  onToggle={() =>
                    setExpandedRow(expandedRow === "colorScheme" ? null : "colorScheme")
                  }
                >
                  <div className="space-y-2">
                    <SettingsSegmentedChoices
                      options={COLOR_SCHEME_PRESETS.map((preset) => ({
                        key: preset.key,
                        label: preset.label,
                        visual: (
                          <span
                            className="inline-block h-3 w-3 rounded-full shrink-0"
                            style={{
                              backgroundColor: isDark ? preset.darkCanvas : preset.lightCanvas,
                              border: "0.5px solid var(--hairline)",
                            }}
                          />
                        ),
                      }))}
                      selected={currentPresetKey}
                      onSelect={(colorSchemePreset) =>
                        onUpdatePreferences({ ...preferences, colorSchemePreset })
                      }
                    />
                    <p
                      className="text-[11.5px] leading-relaxed"
                      style={{ color: "var(--ink-tertiary)" }}
                    >
                      {currentPresetSpec.description}
                    </p>
                  </div>
                </ExpandableSetting>
              );
            })()}

            <ExpandableSetting
              icon={<LinDoIcons.Palette size={19} />}
              title="主题色"
              value={currentThemeSpec.label}
              valueVisual={
                <span
                  className="h-[18px] w-[18px] rounded-full"
                  style={{
                    backgroundColor: currentThemeSpec.swatchColor,
                    border: "0.5px solid var(--hairline)",
                  }}
                />
              }
              expanded={expandedRow === "theme"}
              onToggle={() => setExpandedRow(expandedRow === "theme" ? null : "theme")}
            >
              <div className="space-y-1.5">
                <SettingsThemeSwatches
                  selectedKey={preferences.themeOption}
                  onSelect={(nextKey) =>
                    onUpdatePreferences({ ...preferences, themeOption: nextKey })
                  }
                />
              </div>
            </ExpandableSetting>

            {(() => {
              const currentIconKey = preferences.appIcon || DEFAULT_DESKTOP_APP_ICON;
              const effectiveSystemDark = systemDark ?? isDark;
              const parsedIcon = parseDesktopAppIcon(currentIconKey);
              const visualMode = resolveUiVisualMode(
                preferences.themeStyle,
                preferences.hideMascot,
                preferences.enableAnimations
              );
              const displayedArtwork = resolveDisplayedDesktopArtwork(
                parsedIcon.artwork,
                visualMode.hideMascot
              );
              return (
                <ExpandableSetting
                  icon={<LinDoIcons.AppsGrid size={19} />}
                  title="应用图标"
                  value={displayedArtwork.label}
                  valueVisual={
                    <AppIconTile
                      iconKey={currentIconKey}
                      systemDark={effectiveSystemDark}
                      sizePx={22}
                      respectHideMascot={true}
                    />
                  }
                  expanded={expandedRow === "app_icon"}
                  onToggle={() =>
                    setExpandedRow(expandedRow === "app_icon" ? null : "app_icon")
                  }
                >
                  <AppIconPickerPanel
                    selectedKey={currentIconKey}
                    systemDark={effectiveSystemDark}
                    appliedKey={appIconStatus?.appliedKey}
                    errorMessage={appIconStatus?.error}
                    onSelect={(nextKey) => {
                      if (onSelectAppIcon) {
                        void onSelectAppIcon(nextKey);
                      } else {
                        onUpdatePreferences({ ...preferences, appIcon: nextKey });
                      }
                    }}
                  />
                </ExpandableSetting>
              );
            })()}

            {(() => {
              const isLite = normalizeThemeStyle(preferences.themeStyle) === "lightweight";
              const visualMode = resolveUiVisualMode(
                preferences.themeStyle,
                preferences.hideMascot,
                preferences.enableAnimations
              );
              return (
                <>
                  <ToggleSettingRow
                    icon={<LinDoIcons.Sparkles size={19} />}
                    title="界面过渡与头像动效"
                    statusNote={isLite ? "轻量主题下已关闭" : undefined}
                    info="开启分栏展开、主题切换等平滑过渡动画，并在鼠标悬停头像时预览动态头像与等级光环（最多播放 5 秒后自动静止）。"
                    checked={isLite ? false : preferences.enableAnimations}
                    disabled={isLite}
                    onChange={(v) => onUpdatePreferences({ ...preferences, enableAnimations: v })}
                  />
                  <ToggleSettingRow
                    icon={<LinDoIcons.User size={19} />}
                    title="隐藏看板娘形象"
                    statusNote={visualMode.lightweight ? "轻量主题已自动联动" : undefined}
                    info="隐藏侧边栏首页图标、空白页与状态提示中的零度娘插画，让界面保持简洁克制，适合办公等低调场景。"
                    checked={visualMode.hideMascot}
                    disabled={visualMode.lightweight}
                    onChange={(hideMascot) => onUpdatePreferences({ ...preferences, hideMascot })}
                  />
                </>
              );
            })()}

            <ToggleSettingRow
              icon={<LinDoIcons.Quote size={19} />}
              title="首页顶部标语"
              info="在首页话题列表顶部展示社区格言「真诚 · 友善 · 团结 · 专业」。"
              checked={preferences.showHomeMotto === true}
              onChange={(showHomeMotto) => onUpdatePreferences({ ...preferences, showHomeMotto })}
              hideDivider
            />
          </div>

          {/* 4. 阅读与排版 */}
          <div className="lindo-hairline-b">
            <GroupHeader title="阅读与排版" />
            <ExpandableSetting
              icon={
                preferences.compactFeed ? (
                  <LinDoIcons.LayoutCompact size={19} />
                ) : (
                  <LinDoIcons.LayoutCards size={19} />
                )
              }
              title="首页列表视图"
              value={preferences.compactFeed ? "紧凑" : "宽松"}
              valueVisual={
                preferences.compactFeed ? (
                  <LinDoIcons.LayoutCompact size={16} />
                ) : (
                  <LinDoIcons.LayoutCards size={16} />
                )
              }
              expanded={expandedRow === "density"}
              onToggle={() => setExpandedRow(expandedRow === "density" ? null : "density")}
            >
              <SettingsSegmentedChoices
                options={[
                  {
                    key: "compact" as const,
                    label: "紧凑",
                    visual: <LinDoIcons.LayoutCompact size={15} />,
                  },
                  {
                    key: "loose" as const,
                    label: "宽松",
                    visual: <LinDoIcons.LayoutCards size={15} />,
                  },
                ]}
                selected={preferences.compactFeed ? "compact" : "loose"}
                onSelect={(next) =>
                  onUpdatePreferences({ ...preferences, compactFeed: next === "compact" })
                }
              />
            </ExpandableSetting>

            <ExpandableSetting
              icon={<LinDoIcons.Sliders size={19} />}
              title="阅读字号"
              value={currentFontPreset.label}
              valueVisual={
                <span
                  data-fixed-scale="1"
                  aria-hidden="true"
                  className="inline-flex min-w-[22px] items-center justify-center leading-none font-medium"
                  style={{
                    fontSize: `${Math.round(13.5 * currentFontPreset.scale * 10) / 10}px`,
                    color: "var(--ink-secondary)",
                  }}
                >
                  Aa
                </span>
              }
              expanded={expandedRow === "font"}
              onToggle={() => setExpandedRow(expandedRow === "font" ? null : "font")}
            >
              <SettingsFontSlider
                currentScale={preferences.fontScale}
                onSelectScale={(scale) =>
                  onUpdatePreferences({ ...preferences, fontScale: scale })
                }
              />
            </ExpandableSetting>

            <ToggleSettingRow
              icon={<LinDoIcons.BookOpen size={19} />}
              title="快捷沉浸阅读"
              info="在话题阅读区右下角评论按钮左侧提供沉浸阅读快捷开关（共用同一胶囊按钮区），点击或按 Ctrl+Alt+R 即可一键切换；关闭后仍可在顶栏与「更多」菜单中使用沉浸阅读。"
              checked={preferences.quickImmersiveReader !== false}
              onChange={(quickImmersiveReader) =>
                onUpdatePreferences({ ...preferences, quickImmersiveReader })
              }
            />
            <ToggleSettingRow
              icon={<LinDoIcons.Sparkles size={19} />}
              title="默认沉浸阅读"
              info="打开话题时默认进入沉浸阅读模式，自动收折周边干扰专注正文阅读；阅读过程中仍可随时点击按钮或按 Ctrl+Alt+R 退出。"
              checked={preferences.defaultImmersiveReader === true}
              onChange={(defaultImmersiveReader) =>
                onUpdatePreferences({ ...preferences, defaultImmersiveReader })
              }
            />

            <ToggleSettingRow
              icon={<LinDoIcons.LayoutCompact size={19} />}
              title="按楼层顺序平铺阅读"
              info="严格按 #1 到末楼的发帖先后顺序线性排布，不再将子回复折叠在父楼下方；需要查看被回复的原楼时，点按引用条即可原地展开。"
              checked={preferences.flatPostStreamLayout === true}
              onChange={(flatPostStreamLayout) =>
                onUpdatePreferences({ ...preferences, flatPostStreamLayout })
              }
            />
            {preferences.flatPostStreamLayout !== true && (
              <ToggleSettingRow
                icon={<LinDoIcons.MessageCircle size={19} />}
                title="默认展开楼中楼回复"
                info="打开帖子时自动展开每层楼下方的关联回复串，无需逐层手动点击展开。"
                checked={preferences.expandFloorRepliesByDefault === true}
                onChange={(expandFloorRepliesByDefault) =>
                  onUpdatePreferences({ ...preferences, expandFloorRepliesByDefault })
                }
              />
            )}
            <ToggleSettingRow
              icon={<LinDoIcons.Calendar size={19} />}
              title="显示具体发帖时间"
              info="将「3 小时前」这类相对时间改为本地具体日期与分钟（如 12-17 03:20），方便对照精确时间线。"
              checked={preferences.showExactPostTime === true}
              onChange={(showExactPostTime) => onUpdatePreferences({ ...preferences, showExactPostTime })}
            />
            <ToggleSettingRow
              icon={<LinDoIcons.Edit size={19} />}
              title="显示楼层个人签名"
              info="展示作者在帖子与回复正文底部设置的个性化签名档与图片小尾巴。"
              checked={preferences.showPostSignatures !== false}
              onChange={(showPostSignatures) =>
                onUpdatePreferences({ ...preferences, showPostSignatures })
              }
            />
            {preferences.showPostSignatures !== false && (() => {
              const visualMode = resolveUiVisualMode(
                preferences.themeStyle,
                preferences.hideMascot,
                preferences.enableAnimations
              );
              const forceStaticSig = visualMode.lightweight;
              return (
                <ToggleSettingRow
                  icon={<LinDoIcons.Sparkles size={19} />}
                  title="自动播放动态签名"
                  statusNote={forceStaticSig ? "轻量主题下静态显示" : undefined}
                  info="停留在当前屏幕阅读时按需播放签名区的动图；快速滚动或切出屏幕时自动暂停以减少资源占用。"
                  checked={preferences.playAnimatedSignatures !== false && !forceStaticSig}
                  disabled={forceStaticSig}
                  onChange={(playAnimatedSignatures) =>
                    onUpdatePreferences({ ...preferences, playAnimatedSignatures })
                  }
                />
              );
            })()}
            <ToggleSettingRow
              icon={<LinDoIcons.Bell size={19} />}
              title="仅提醒新发布的话题"
              info="首页「动态」流顶部的新帖提示条只统计刚发布的新话题，忽略老帖子因为新增回复而被顶起的变动。"
              checked={preferences.pendingFeedNewTopicsOnly === true}
              onChange={(pendingFeedNewTopicsOnly) =>
                onUpdatePreferences({ ...preferences, pendingFeedNewTopicsOnly })
              }
            />
            <ToggleSettingRow
              icon={<LinDoIcons.BookOpen size={19} />}
              title="增强阅读"
              info="开启后在列表页点击话题将以居中大弹窗速览整帖，支持树形楼中楼、按需补载中间楼层、点赞回复与阅读进度同步。"
              checked={preferences.enhanceReading === true}
              onChange={(enhanceReading) =>
                onUpdatePreferences({ ...preferences, enhanceReading })
              }
              hideDivider
            />
          </div>

          {/* 5. 导航与交互 */}
          <div className="lindo-hairline-b">
            <GroupHeader title="导航与交互" />
            <ToggleSettingRow
              icon={<LinDoIcons.Layers size={19} />}
              title="多标签页阅读"
              info="在右侧阅读区顶部保留已打开的话题标签栏，方便在多篇帖子之间来回对照阅读。"
              checked={Boolean(preferences.keepOpenTopics)}
              onChange={(keepOpenTopics) => onUpdatePreferences({ ...preferences, keepOpenTopics })}
            />
            {preferences.keepOpenTopics && (
              <ToggleSettingRow
                icon={<LinDoIcons.ExternalLink size={19} />}
                title="左键在当前标签切换"
                info="点击左侧列表时直接在当前激活标签切换帖子；想在后台新开标签页时，使用鼠标中键或按住 ⌘/Ctrl 点击即可。"
                checked={Boolean(preferences.multiTabBrowserClickMode)}
                onChange={(multiTabBrowserClickMode) =>
                  onUpdatePreferences({ ...preferences, multiTabBrowserClickMode })
                }
              />
            )}
            <ExpandableSetting
              icon={<LinDoIcons.Flame size={19} />}
              title="启动默认首页页签"
              value={
                (
                  {
                    latest: "动态",
                    hot: "热门",
                    new: "新帖",
                    unread: "未读",
                    follow: "关注",
                  } as Record<DefaultFeedSortPref, string>
                )[preferences.defaultFeedSort ?? "latest"] ?? "动态"
              }
              expanded={expandedRow === "defaultFeedSort"}
              onToggle={() =>
                setExpandedRow(expandedRow === "defaultFeedSort" ? null : "defaultFeedSort")
              }
            >
              <SettingsSegmentedChoices
                options={[
                  { key: "latest" as DefaultFeedSortPref, label: "动态" },
                  { key: "hot" as DefaultFeedSortPref, label: "热门" },
                  { key: "new" as DefaultFeedSortPref, label: "新帖" },
                  { key: "unread" as DefaultFeedSortPref, label: "未读" },
                  { key: "follow" as DefaultFeedSortPref, label: "关注" },
                ]}
                selected={preferences.defaultFeedSort ?? "latest"}
                onSelect={(defaultFeedSort) =>
                  onUpdatePreferences({ ...preferences, defaultFeedSort })
                }
              />
              <p
                className="mt-2 text-[12px] leading-relaxed"
                style={{ color: "var(--ink-tertiary)" }}
              >
                设置每次启动应用进入首页时默认打开的列表页签；若选择了需登录的页签但当前未登录，会自动回退到「动态」。
              </p>
            </ExpandableSetting>
            <ToggleSettingRow
              icon={<LinDoIcons.BookOpen size={19} />}
              title="启动后自动打开首帖"
              info="在双栏宽屏模式下进入首页时，自动在右侧阅读区加载列表第一篇话题，免去空白等待。"
              checked={preferences.autoOpenFirstTopic === true}
              onChange={(autoOpenFirstTopic) => onUpdatePreferences({ ...preferences, autoOpenFirstTopic })}
            />
            <ToggleSettingRow
              icon={<LinDoIcons.Bookmark size={19} />}
              title="一键快速收藏"
              info="点击收藏图标时立即加入书签，不再每次弹出备注与提醒设置窗；收藏后仍可在「我的 → 收藏」中补充备注。"
              checked={preferences.quickSilentBookmark === true}
              onChange={(quickSilentBookmark) =>
                onUpdatePreferences({ ...preferences, quickSilentBookmark })
              }
            />
            <ToggleSettingRow
              icon={<LinDoIcons.Refresh size={19} />}
              title="悬浮刷新按钮"
              info="在界面边缘提供一个可自由上下拖动吸附的快捷刷新圆钮，长帖阅读或单手操作时刷新更顺手。"
              checked={preferences.floatingRefreshButton === true}
              onChange={(floatingRefreshButton) =>
                onUpdatePreferences({ ...preferences, floatingRefreshButton })
              }
            />
            <ToggleSettingRow
              icon={<LinDoIcons.Layers size={19} />}
              title="右侧纵向楼层滑块"
              info="在长帖阅读页右侧边缘提供纵向快速拖动滑块，松手即可直达目标楼层；已预留边缘安全边距。"
              checked={preferences.verticalFloorScrubber === true}
              onChange={(verticalFloorScrubber) =>
                onUpdatePreferences({ ...preferences, verticalFloorScrubber })
              }
            />
            <ToggleSettingRow
              icon={<LinDoIcons.ArrowLeft size={19} />}
              title="鼠标侧键收起列表栏"
              info="双栏阅读时按一下鼠标侧边的返回键，即可快速收起或展开左侧话题列表，留出更宽的阅读视野。"
              checked={preferences.mouseSideButtonToggleFeed === true}
              onChange={(mouseSideButtonToggleFeed) =>
                onUpdatePreferences({ ...preferences, mouseSideButtonToggleFeed })
              }
            />
            <ToggleSettingRow
              icon={<PanelRightToggleIcon size={19} />}
              title="显示侧边栏收起按钮"
              info="在窗口左上角显示收起/展开最左侧主导航栏的按钮，适合小窗口或专注阅读时腾出横向空间。"
              checked={preferences.showSidebarToggleButton === true}
              onChange={(showSidebarToggleButton) =>
                onUpdatePreferences({ ...preferences, showSidebarToggleButton })
              }
            />
            <ToggleSettingRow
              icon={<LinDoIcons.Sliders size={19} />}
              title="显示首页顶栏收起按钮"
              info="在首页右上角提供收起品牌顶栏的按钮，把操作收纳进排序栏，给话题列表留出更多纵向空间。"
              checked={preferences.showTopHeaderToggleButton === true}
              onChange={(showTopHeaderToggleButton) =>
                onUpdatePreferences({ ...preferences, showTopHeaderToggleButton })
              }
            />
            <NavigationOrderSettings
              saved={preferences.navOrder}
              onChange={(navOrder) => onUpdatePreferences({ ...preferences, navOrder })}
            />
            <DiscoverSectionOrderSettings
              saved={preferences.discoverSectionOrder}
              hideDivider
              onChange={(discoverSectionOrder) =>
                onUpdatePreferences({ ...preferences, discoverSectionOrder })
              }
            />
          </div>

          {/* 6. 网络与系统 */}
          <div className="lindo-hairline-b">
            <GroupHeader title="网络与系统" />
            {!isAuthorized && <GuestPreference/>}
            <NetworkRoutingSetting
              mode={preferences.echRoutingMode}
              onSelect={(echRoutingMode) => onUpdatePreferences({ ...preferences, echRoutingMode })}
            />
            <SettingRow
              icon={<LinDoIcons.Trash size={19} />}
              title="清理本地缓存"
              value={cacheClearedNotice ?? ""}
              onClick={() => setShowClearCacheConfirm(true)}
            />
            {isAuthorized && currentUser && (
              <>
                <SettingRow
                  icon={<LinDoIcons.FileText size={19} />}
                  title="导出我的数据"
                  value={
                    archiveState === "pending"
                      ? "正在申请…"
                      : archiveState === "requested"
                        ? "查看私信"
                        : archiveState === "quota"
                          ? "今日已申请 · 查看私信"
                          : ""
                  }
                  onClick={() => {
                    if (archiveState === "pending") return;
                    if (archiveState === "requested" || archiveState === "quota") {
                      onOpenMessages?.();
                      return;
                    }
                    setShowArchiveConfirm(true);
                  }}
                />
                {(archiveState === "requested" || archiveState === "quota" || archiveError) && (
                  <div
                    className="ml-[52px] mr-5 flex items-center justify-between gap-3 py-2 text-[12px]"
                    style={{
                      color: archiveError ? "#F59E0B" : "var(--ink-tertiary)",
                      borderBottom: "0.5px solid var(--hairline)",
                    }}
                  >
                    <span className="min-w-0 flex-1 leading-relaxed">
                      {archiveError
                        ? archiveError
                        : archiveState === "quota"
                          ? "今日已申请过个人数据导出（每 24 小时限 1 次），可前往站内私信查看下载链接。"
                          : "导出任务已提交，生成完成后将通过站内私信发送下载链接（含逐日访问记录）。"}
                    </span>
                    {onOpenMessages && (
                      <button
                        type="button"
                        onClick={onOpenMessages}
                        className="shrink-0 rounded-full px-2.5 py-1 text-[11.5px] font-medium cursor-pointer"
                        style={{
                          backgroundColor: "var(--active-chip-bg)",
                          color: "var(--active-chip-text)",
                        }}
                      >
                        查看私信
                      </button>
                    )}
                  </div>
                )}
              </>
            )}
            <ExpandableSetting
              icon={<KeyboardIcon />}
              title="操作快捷键"
              value={platformName}
              fullWidth
              expanded={expandedRow === "shortcuts"}
              onToggle={() => setExpandedRow(expandedRow === "shortcuts" ? null : "shortcuts")}
            >
              <div className="flex justify-end"><CopyFeature id="shortcuts"/></div>
              <ShortcutGuide
                platform={platformName}
                keepOpenTopics={preferences.keepOpenTopics}
                mouseSideButtonToggleFeed={preferences.mouseSideButtonToggleFeed === true}
              />
            </ExpandableSetting>
            <SettingRow
              icon={<LinDoIcons.MessageCircle size={19} />}
              title="问题与建议反馈"
              value={`主贴 / @${LINDO_AUTHOR_USERNAME} / GitHub`}
              onClick={() => setShowAuthorFeedback(true)}
            />
            <SettingRow
              icon={<LinDoIcons.FileText size={19} />}
              title="导出诊断日志"
              onClick={() => setShowDiagnosticsExport(true)}
            />
            <SettingRow
              icon={
                checkingUpdate ? (
                  <SmoothRefreshIcon spinning size={19} />
                ) : (
                  <LinDoIcons.Download size={19} />
                )
              }
              title="检查更新"
              dot={Boolean(updateInfo?.hasUpdate) && !checkingUpdate}
              highlightValue={Boolean(updateInfo?.hasUpdate) && !checkingUpdate}
              value={
                checkingUpdate
                  ? "检查中..."
                  : updateInfo?.hasUpdate
                    ? `v${updateInfo.latestVersion}`
                    : `v${updateInfo?.currentVersion || DESKTOP_APP_VERSION}`
              }
              onClick={() => {
                onCheckUpdate?.();
              }}
            />
            <SettingRow
              icon={
                checkingBetaUpdate || installingBetaUpdate ? (
                  <SmoothRefreshIcon spinning size={19} />
                ) : (
                  <LinDoIcons.Rocket size={19} />
                )
              }
              title="Beta 版本"
              value={
                checkingBetaUpdate
                  ? "检查中..."
                  : installingBetaUpdate
                    ? `更新中 ${Math.max(1, Math.min(100, betaUpdateProgress?.percent ?? 1))}%`
                    : "抢先体验测试版"
              }
              onClick={() => {
                if (checkingBetaUpdate || installingBetaUpdate) return;
                setShowBetaConfirm(true);
              }}
            />
            <SettingRow
              icon={<LinDoIcons.InfoCircle size={19} />}
              title="关于 Lindo"
              hideDivider
              onClick={() => setSubSheet("about")}
            />
          </div>

          {/* 6. 退出当前账号 */}
          {isAuthorized && (
            <button
              type="button"
              onClick={onRequestLogout}
              className="lindo-interactive lindo-hairline-b flex h-[48px] w-full items-center justify-center gap-2 text-[14.5px] font-medium"
              style={{ color: "#EF4444" }}
            >
              <LinDoIcons.LogOut size={16.5} />
              <span>退出当前账号</span>
            </button>
          )}
        </div>
      </div>

      {/* Beta 测试版体验确认框 */}
      {showBetaConfirm && (
        <BetaUpdateConfirmModal
          onCancel={() => setShowBetaConfirm(false)}
          onConfirm={() => {
            setShowBetaConfirm(false);
            onConfirmBetaUpdate?.();
          }}
        />
      )}

      {/* 精简版一键诊断日志导出弹窗（无逐条日志预览列表） */}
      {showDiagnosticsExport && (
        <DiagnosticExportModal
          authorized={isAuthorized}
          user={currentUser?.username}
          version={updateInfo?.currentVersion}
          notify={setToast}
          onChat={
            onDiagnosticChat
              ? (id) => {
                  setShowDiagnosticsExport(false);
                  onDiagnosticChat(id);
                }
              : undefined
          }
          onClose={() => setShowDiagnosticsExport(false)}
        />
      )}

      {showClearCacheConfirm && (
        <ConfirmDialog
          title="清理缓存？"
          detail="将清理本地图片、接口与解析缓存，不会退出已登录账号，也不会删除草稿与偏好设置。"
          confirmLabel="清理"
          onCancel={() => setShowClearCacheConfirm(false)}
          onConfirm={async () => {
            setShowClearCacheConfirm(false);
            const res = await clearLocalCachesInRust();
            const label =
              res.freedBytes >= 1024 * 1024
                ? `已清理 ${(res.freedBytes / (1024 * 1024)).toFixed(1)} MB`
                : res.freedBytes >= 1024
                  ? `已清理 ${Math.round(res.freedBytes / 1024)} KB`
                  : res.clearedEntries > 0
                    ? `已清理 ${res.clearedEntries} 项缓存`
                    : "已清理";
            setCacheClearedNotice(label);
            setToast(label);
          }}
        />
      )}

      {/* 清空全部草稿确认框 (`P1-4`) */}
      {showClearAllDraftsConfirm && (
        <ConfirmDialog
          title="清空全部草稿？"
          detail="将永久删除所有本地与云端未发送草稿，此操作不可撤销。"
          confirmLabel="全部清空"
          destructive
          onCancel={() => setShowClearAllDraftsConfirm(false)}
          onConfirm={async () => {
            setShowClearAllDraftsConfirm(false);
            await Promise.all([
              ...localDraftList.map((d) => deleteLocalDraftInRust(d.key).catch(() => {})),
              ...cloudDrafts.map((cd) => deleteCloudDraft(cd.draftKey, cd.sequence).catch(() => {})),
            ]);
            setCloudDrafts([]);
            onDraftsChanged();
            setToast("已清空全部草稿");
          }}
        />
      )}

      {/* 导出个人数据二次确认框 */}
      {showArchiveConfirm && (
        <ConfirmDialog
          title="确认导出个人数据？"
          detail={"社区将在后台打包你的个人数据归档（含发帖、互动、书签与逐日访问记录），生成完成后会通过「站内私信」发送下载链接给你。\n\n注：社区服务端限制每 24 小时仅可申请导出 1 次。"}
          confirmLabel="确认导出"
          onCancel={() => setShowArchiveConfirm(false)}
          onConfirm={async () => {
            setShowArchiveConfirm(false);
            setArchiveState("pending");
            setArchiveError(null);
            try {
              await requestUserArchive();
              setArchiveState("requested");
              setToast("导出申请已提交，完成后将发送至站内私信");
            } catch (e: any) {
              const msg = String(e?.message || "未能确认导出结果，请先查看私信");
              if (/每天只能导出一次|once per day|24/i.test(msg)) {
                setArchiveState("quota");
                setToast("今日已申请过数据导出，可前往站内私信查看");
              } else {
                setArchiveState("idle");
                setArchiveError(msg);
              }
            }
          }}
        />
      )}

      {/* 快捷子抽屉：收藏 / 历史 / 草稿 / 活动 / 关注与粉丝 / 徽章 / 关于 */}
      {subSheet && (
        <div
          className="fixed inset-0 z-50 flex items-center justify-center bg-black/56 p-4"
          onClick={() => setSubSheet(null)}
        >
          <div
            className={`flex flex-col rounded-[14px] shadow-2xl overflow-hidden ${
              subSheet === "about"
                ? "w-[396px] max-w-full"
                : "h-[min(640px,82vh)] w-[640px] max-w-full"
            }`}
            style={{
              backgroundColor: "var(--card-surface)",
              border: "0.5px solid var(--hairline)",
            }}
            onClick={(e) => e.stopPropagation()}
          >
            <div className="lindo-hairline-b flex h-[46px] shrink-0 items-center justify-between px-4">
              <span className="text-[14.5px] font-semibold" style={{ color: "var(--ink-primary)" }}>
                {subSheet === "bookmarks"
                  ? "我的书签与收藏"
                  : subSheet === "history"
                    ? "阅读历史"
                    : subSheet === "drafts"
                      ? "草稿箱（云端 + 本地）"
                      : subSheet === "activity"
                        ? "我的社区活动"
                        : subSheet === "follows"
                          ? "关注与粉丝"
                          : subSheet === "badges"
                            ? "社区徽章墙"
                            : "关于 Lindo"}
              </span>

              <div className="flex items-center gap-1">
                {subSheet === "drafts" && (localDraftList.length > 0 || cloudDrafts.length > 0) && (
                  <button
                    type="button"
                    aria-label="清空全部草稿"
                    title="清空全部草稿"
                    onClick={() => setShowClearAllDraftsConfirm(true)}
                    className="lindo-interactive lindo-feature-icon"
                    style={{ color: "#EF4444" }}
                  >
                    <LinDoIcons.Trash size={15.5} />
                    <span className="sr-only">清空全部草稿</span>
                  </button>
                )}
                {subSheet === "history" && localHistory.length > 0 && (
                  <button
                    type="button"
                    aria-label="清空本地阅读记录"
                    title="清空本地阅读记录"
                    onClick={async () => {
                      clearLocalTopicHistory();
                      setLocalHistory([]);
                      await clearReadHistoryInRust().catch(() => {});
                      onHistoryCleared();
                      setToast("已清空本地阅读记录");
                    }}
                    className="lindo-interactive lindo-feature-icon"
                  >
                    <LinDoIcons.Trash size={15.5} />
                    <span className="sr-only">清空本地记录</span>
                  </button>
                )}
                <button
                  type="button"
                  title="关闭"
                  aria-label="关闭"
                  onClick={() => setSubSheet(null)}
                  className="lindo-interactive lindo-feature-icon"
                >
                  <LinDoIcons.Close size={16} />
                </button>
              </div>
            </div>

            {/* 二级切换标签栏 / 阅读历史搜索栏 */}
            {subSheet === "history" && (
              <div className="lindo-hairline-b shrink-0 px-4 pb-3 pt-1">
                <div
                  className="flex h-9 items-center gap-2 rounded-lg px-3"
                  style={{
                    backgroundColor: "var(--subtle-surface)",
                    border: "0.5px solid var(--hairline)",
                  }}
                >
                  <LinDoIcons.Search
                    size={14}
                    className="shrink-0"
                    style={{ color: "var(--ink-tertiary)" }}
                  />
                  <input
                    type="text"
                    {...historySearchInput.inputProps}
                    placeholder="搜索历史帖子标题、作者、版块或 #ID…"
                    aria-label="搜索阅读历史"
                    className="min-w-0 flex-1 bg-transparent text-[13px] outline-none"
                    style={{ color: "var(--ink-primary)" }}
                  />
                  {historyCloudSearching && (
                    <span
                      aria-label="正在检索"
                      className="inline-flex shrink-0 items-center"
                      style={{ color: "var(--ink-tertiary)" }}
                    >
                      <SmoothRefreshIcon spinning size={13.5} />
                    </span>
                  )}
                  {historySearchInput.inputValue && (
                    <button
                      type="button"
                      onClick={() => historySearchInput.setDirect("")}
                      aria-label="清空历史搜索"
                      className="lindo-interactive flex h-5 w-5 shrink-0 items-center justify-center rounded-full cursor-pointer"
                      style={{ color: "var(--ink-tertiary)" }}
                    >
                      <LinDoIcons.Close size={12.5} />
                    </button>
                  )}
                </div>
              </div>
            )}

            {subSheet === "activity" && (
              <div className="lindo-hairline-b no-scrollbar flex shrink-0 items-center gap-1.5 overflow-x-auto px-4 py-2">
                {[
                  { key: "1,4,5", label: "全部动态" },
                  { key: "4", label: "发布主帖" },
                  { key: "5", label: "我的回复" },
                  { key: "1", label: "送出的赞" },
                  {
                    key: "pending",
                    label: pendingPosts.length > 0 ? `待审核 (${pendingPosts.length})` : "待审核",
                  },
                ].map((tab) => (
                  <button
                    key={tab.key}
                    type="button"
                    onClick={() => setActivityFilter(tab.key as any)}
                    className="shrink-0 rounded-full px-3 py-1 text-[12px] font-medium cursor-pointer"
                    style={{
                      backgroundColor:
                        activityFilter === tab.key
                          ? "var(--active-chip-bg)"
                          : "var(--subtle-surface)",
                      color:
                        activityFilter === tab.key
                          ? "var(--active-chip-text)"
                          : "var(--ink-secondary)",
                    }}
                  >
                    {tab.label}
                  </button>
                ))}
              </div>
            )}

            {subSheet === "follows" && (
              <div className="lindo-hairline-b flex shrink-0 items-center gap-2 px-4 py-2">
                {[
                  { key: "following", label: "正在关注" },
                  { key: "followers", label: "我的粉丝" },
                ].map((tab) => (
                  <button
                    key={tab.key}
                    type="button"
                    onClick={() => setFollowTab(tab.key as any)}
                    className="rounded-full px-3.5 py-1 text-[12px] font-medium cursor-pointer"
                    style={{
                      backgroundColor:
                        followTab === tab.key ? "var(--active-chip-bg)" : "var(--subtle-surface)",
                      color:
                        followTab === tab.key
                          ? "var(--active-chip-text)"
                          : "var(--ink-secondary)",
                    }}
                  >
                    {tab.label}
                  </button>
                ))}
              </div>
            )}

            {subSheet === "badges" && (
              <div className="lindo-hairline-b shrink-0 space-y-2 px-4 py-2">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  {isAuthorized && (
                    <div className="flex items-center gap-1.5">
                      {[
                        { key: "mine", label: "已获徽章" },
                        { key: "site", label: "全站徽章" },
                      ].map((tab) => (
                        <button
                          key={tab.key}
                          type="button"
                          onClick={() => setBadgeTab(tab.key as any)}
                          className="rounded-full px-3 py-1 text-[12px] font-medium cursor-pointer"
                          style={{
                            backgroundColor:
                              badgeTab === tab.key ? "var(--active-chip-bg)" : "var(--subtle-surface)",
                            color:
                              badgeTab === tab.key
                                ? "var(--active-chip-text)"
                                : "var(--ink-secondary)",
                          }}
                        >
                          {tab.label}
                        </button>
                      ))}
                    </div>
                  )}
                  <div
                    className="flex h-7 min-w-[160px] flex-1 max-w-[240px] items-center gap-1.5 rounded-lg px-2.5"
                    style={{
                      backgroundColor: "var(--subtle-surface)",
                      border: "0.5px solid var(--hairline)",
                    }}
                  >
                    <LinDoIcons.Search size={12.5} style={{ color: "var(--ink-tertiary)" }} />
                    <input
                      type="text"
                      {...badgeSearchInput.inputProps}
                      placeholder="搜索徽章..."
                      className="min-w-0 flex-1 bg-transparent text-[12px] outline-none"
                      style={{ color: "var(--ink-primary)" }}
                    />
                  </div>
                </div>
                <div className="no-scrollbar flex items-center gap-1.5 overflow-x-auto">
                  {(
                    [
                      { key: "ALL", label: "全部" },
                      { key: "GOLD", label: "金" },
                      { key: "SILVER", label: "银" },
                      { key: "BRONZE", label: "铜" },
                      { key: "EARNED", label: "已获得" },
                    ] as const
                  ).map((tierPill) => {
                    const active = badgeTierFilter === tierPill.key;
                    return (
                      <button
                        key={tierPill.key}
                        type="button"
                        onClick={() => setBadgeTierFilter(tierPill.key)}
                        className="shrink-0 rounded-full px-2.5 py-0.5 text-[11.5px] font-medium cursor-pointer"
                        style={{
                          backgroundColor: active
                            ? "var(--active-chip-bg)"
                            : "var(--subtle-surface)",
                          color: active ? "var(--active-chip-text)" : "var(--ink-secondary)",
                        }}
                      >
                        {tierPill.label}
                      </button>
                    );
                  })}
                </div>
              </div>
            )}

            <div className="lindo-scroll flex-1 divide-y">
              {subLoading ? (
                subSheet === "badges" ? (
                  <div className="grid grid-cols-2 gap-2.5 p-4 border-b-0">
                    {Array.from({ length: 8 }).map((_, i) => (
                      <div
                        key={i}
                        className="rounded-xl p-3 space-y-2.5"
                        style={{
                          backgroundColor: "var(--subtle-surface)",
                          border: "0.5px solid var(--hairline)",
                        }}
                      >
                        <div className="flex items-center justify-between gap-2">
                          <div className="flex items-center gap-2">
                            <div className="lindo-shimmer h-4 w-4 rounded-full" />
                            <div className="lindo-shimmer h-4 w-24 rounded" />
                          </div>
                          <div className="lindo-shimmer h-3.5 w-12 rounded" />
                        </div>
                        <div className="space-y-1.5">
                          <div className="lindo-shimmer h-3 w-full rounded" />
                          <div className="lindo-shimmer h-3 w-3/4 rounded" />
                        </div>
                      </div>
                    ))}
                  </div>
                ) : (
                  <div>
                    {Array.from({ length: 7 }).map((_, i) => (
                      <div key={i} className="flex items-center gap-3 px-4 py-3.5">
                        <div className="lindo-shimmer h-9 w-9 shrink-0 rounded-full" />
                        <div className="min-w-0 flex-1 space-y-2">
                          <div className="lindo-shimmer h-4 w-3/4 rounded" />
                          <div className="lindo-shimmer h-3 w-2/5 rounded" />
                        </div>
                      </div>
                    ))}
                  </div>
                )
              ) : subSheet === "bookmarks" ? (
                bookmarksError && bookmarks.length === 0 ? (
                  <div className="flex flex-col items-center justify-center px-6 py-12 text-center">
                    <p className="text-[13px]" style={{ color: "var(--ink-secondary)" }}>
                      {bookmarksError.message}
                    </p>
                    <div className="mt-3 flex items-center gap-2">
                      {resolveVerifyRecoveryLabel(bookmarksError) && onTriggerVerify && (
                        <button
                          type="button"
                          onClick={onTriggerVerify}
                          className="rounded-full px-4 py-1 text-[12px] font-semibold cursor-pointer"
                          style={{
                            backgroundColor: "var(--publish-btn-bg)",
                            color: "var(--publish-btn-fg)",
                          }}
                        >
                          {resolveVerifyRecoveryLabel(bookmarksError)}
                        </button>
                      )}
                      <button
                        type="button"
                        onClick={() => setSubRetryNonce((n) => n + 1)}
                        className="rounded-full px-4 py-1 text-[12px] font-semibold cursor-pointer"
                        style={
                          resolveVerifyRecoveryLabel(bookmarksError) && onTriggerVerify
                            ? {
                                backgroundColor: "var(--subtle-surface)",
                                color: "var(--ink-primary)",
                                border: "0.5px solid var(--hairline)",
                              }
                            : {
                                backgroundColor: "var(--publish-btn-bg)",
                                color: "var(--publish-btn-fg)",
                              }
                        }
                      >
                        重试
                      </button>
                    </div>
                  </div>
                ) : bookmarks.length === 0 ? (
                  <div className="p-10 text-center text-[13px]" style={{ color: "var(--ink-tertiary)" }}>
                    暂无收藏的书签
                  </div>
                ) : (
                  <>
                    {bookmarks.map((bm: any) => {
                      const catId = bm.category_id ? Number(bm.category_id) : undefined;
                      const catMeta = catId ? findCategoryMeta(catId) : undefined;
                      const cv = catMeta ? resolveCategoryVisual(catMeta.name, catMeta.colorHex) : null;
                      const floorNum = Number(bm.linked_post_number || bm.post_number || 1);
                      const parsedBm = parseBookmarkName(String(bm.name || ""));
                      const bmTags = parsedBm.tags;
                      const bmNote = parsedBm.note;
                      const reminderIso = String(bm.reminder_at || "").trim();
                      const bmTime = String(bm.updated_at || bm.created_at || "").trim();
                      const excerptText = bm.excerpt
                        ? String(bm.excerpt).replace(/<[^>]+>/g, " ").replace(/\s+/g, " ").trim()
                        : "";
                      return (
                        <div
                          key={bm.id}
                          className="flex items-start justify-between gap-2 px-4 py-3"
                        >
                          <button
                            type="button"
                            onClick={() => {
                              setSubSheet(null);
                              onOpenTopicById(
                                Number(bm.topic_id || bm.bookmarkable_id),
                                String(bm.title || bm.fancy_title || "收藏话题"),
                                floorNum
                              );
                            }}
                            className="min-w-0 flex-1 text-left cursor-pointer"
                          >
                            <div className="flex items-center justify-between gap-2">
                              <span
                                className="truncate text-[13.6px] font-semibold"
                                style={{ color: "var(--ink-primary)" }}
                              >
                                {bm.title || bm.fancy_title || "收藏话题"}
                              </span>
                              {bmTime && (
                                <span
                                  className="shrink-0 text-[11px] tabular-nums"
                                  style={{ color: "var(--ink-tertiary)" }}
                                >
                                  {formatRelativeTime(bmTime)}
                                </span>
                              )}
                            </div>
                            <div
                              className="mt-1 flex flex-wrap items-center gap-1.5 text-[11.5px]"
                              style={{ color: "var(--ink-tertiary)" }}
                            >
                              {catMeta && cv && (
                                <LinDoCategoryBadge
                                  name={catMeta.displayName || catMeta.name}
                                  fallbackColor={cv.dotColor}
                                  iconSize={10.5}
                                  className="text-[11px]"
                                />
                              )}
                              <span>#{floorNum} 楼</span>
                              {bmTags.map((tag) => (
                                <span
                                  key={tag}
                                  className="rounded-full px-1.5 py-[0.5px] text-[10.8px] font-medium"
                                  style={{
                                    backgroundColor: "var(--active-chip-bg)",
                                    color: "var(--active-chip-text)",
                                  }}
                                >
                                  #{tag}
                                </span>
                              ))}
                              {bmNote && (
                                <span
                                  className="rounded px-1.5 py-[0.5px] text-[10.8px] font-medium"
                                  style={{
                                    backgroundColor: "var(--subtle-surface)",
                                    color: "var(--ink-secondary)",
                                    border: "0.5px solid var(--hairline)",
                                  }}
                                >
                                  备注：{bmNote}
                                </span>
                              )}
                              {reminderIso && (
                                <span
                                  className="rounded px-1.5 py-[0.5px] text-[10.8px] font-medium tabular-nums"
                                  style={{
                                    backgroundColor: "var(--subtle-surface)",
                                    color: "var(--brand-gold)",
                                    border: "0.5px solid var(--hairline)",
                                  }}
                                >
                                  提醒：{reminderIso.slice(0, 16).replace("T", " ")}
                                </span>
                              )}
                            </div>
                            {excerptText && (
                              <p
                                className="mt-1 line-clamp-2 text-[12px] leading-relaxed"
                                style={{ color: "var(--ink-secondary)" }}
                              >
                                {excerptText}
                              </p>
                            )}
                          </button>
                          <div className="mt-0.5 flex shrink-0 items-center gap-0.5">
                            <button
                              type="button"
                              title="编辑书签"
                              onClick={() => setEditingBookmarkRow(bm)}
                              className="lindo-interactive rounded-full p-1.5"
                              style={{ color: "var(--ink-tertiary)" }}
                            >
                              <LinDoIcons.Edit size={13.5} />
                            </button>
                            <button
                              type="button"
                              title="移除书签"
                              onClick={async () => {
                                try {
                                  await deleteBookmarkById(Number(bm.id));
                                  setBookmarks((prev) => prev.filter((x) => x.id !== bm.id));
                                  setToast("已移除书签");
                                } catch {
                                  setToast("移除失败");
                                }
                              }}
                              className="lindo-interactive rounded-full p-1.5"
                              style={{ color: "var(--ink-tertiary)" }}
                            >
                              <LinDoIcons.Trash size={14} />
                            </button>
                          </div>
                        </div>
                      );
                    })}
                    {bookmarksError && (
                      <div
                        className="flex flex-wrap items-center justify-between gap-2 px-4 py-2.5 text-[12px]"
                        style={{
                          backgroundColor: "var(--subtle-surface)",
                          color: "var(--error-fg)",
                        }}
                      >
                        <span>{bookmarksError.message}</span>
                        <div className="flex items-center gap-2">
                          {resolveVerifyRecoveryLabel(bookmarksError) && onTriggerVerify && (
                            <button
                              type="button"
                              onClick={onTriggerVerify}
                              className="rounded-full px-3 py-0.5 text-[11.5px] font-semibold cursor-pointer"
                              style={{
                                backgroundColor: "var(--publish-btn-bg)",
                                color: "var(--publish-btn-fg)",
                              }}
                            >
                              {resolveVerifyRecoveryLabel(bookmarksError)}
                            </button>
                          )}
                          <button
                            type="button"
                            onClick={() => setSubRetryNonce((n) => n + 1)}
                            className="rounded-full px-3 py-0.5 text-[11.5px] font-medium cursor-pointer"
                            style={{
                              backgroundColor: "var(--card-surface)",
                              color: "var(--ink-primary)",
                              border: "0.5px solid var(--hairline)",
                            }}
                          >
                            重试
                          </button>
                        </div>
                      </div>
                    )}
                    {bookmarksHasMore && (
                      <div className="py-3 text-center">
                        <button
                          type="button"
                          disabled={loadingMoreBookmarks}
                          onClick={async () => {
                            if (!currentUser?.username || loadingMoreBookmarks) return;
                            const nextPage = bookmarksPage + 1;
                            setLoadingMoreBookmarks(true);
                            setBookmarksError(null);
                            try {
                              const res = await fetchUserBookmarksPage(currentUser.username, nextPage);
                              ingestBookmarkNamesIntoHistory(
                                currentUser.username,
                                res.bookmarks.map((b: any) => b?.name)
                              );
                              setBookmarks((prev) => {
                                const seen = new Set(prev.map((x) => x.id));
                                return [...prev, ...res.bookmarks.filter((x) => !seen.has(x.id))];
                              });
                              setBookmarksPage(nextPage);
                              setBookmarksHasMore(res.hasMore);
                            } catch (err: any) {
                              setBookmarksError(classifyVerifyRecoveryError(err, "加载更多书签失败，请重试"));
                            } finally {
                              setLoadingMoreBookmarks(false);
                            }
                          }}
                          className="lindo-interactive rounded-full px-4 py-1 text-[12px] font-medium"
                          style={{ color: "var(--active-chip-text)" }}
                        >
                          {loadingMoreBookmarks
                            ? "正在加载..."
                            : bookmarksError
                              ? "重试加载更多书签"
                              : "加载更多书签"}
                        </button>
                      </div>
                    )}
                    {editingBookmarkRow && (
                      <BookmarkReminderModal
                        postId={Number(editingBookmarkRow.bookmarkable_id || editingBookmarkRow.topic_id || 0)}
                        postNumber={Number(
                          editingBookmarkRow.linked_post_number || editingBookmarkRow.post_number || 1
                        )}
                        bookmarkableType={
                          String(editingBookmarkRow.bookmarkable_type || "Post") === "Topic"
                            ? "Topic"
                            : "Post"
                        }
                        topicId={Number(editingBookmarkRow.topic_id || 0) || null}
                        isCurrentlyBookmarked={true}
                        existingBookmarkId={Number(editingBookmarkRow.id)}
                        initialName={editingBookmarkRow.name ? String(editingBookmarkRow.name) : null}
                        initialReminderAt={
                          editingBookmarkRow.reminder_at ? String(editingBookmarkRow.reminder_at) : null
                        }
                        accountUsername={currentUser?.username ?? null}
                        knownBookmarkNames={bookmarks.map((b: any) => b?.name)}
                        onSaved={({ id, name, reminderAt }) => {
                          if (!id) {
                            setBookmarks((prev) =>
                              prev.filter((x) => Number(x.id) !== Number(editingBookmarkRow.id))
                            );
                            setToast("已移除书签");
                          } else {
                            setBookmarks((prev) =>
                              prev.map((x) =>
                                Number(x.id) === Number(editingBookmarkRow.id)
                                  ? {
                                      ...x,
                                      id,
                                      name: name ?? "",
                                      reminder_at: reminderAt ?? null,
                                    }
                                  : x
                              )
                            );
                            setToast("已更新书签");
                          }
                        }}
                        onClose={() => setEditingBookmarkRow(null)}
                      />
                    )}
                  </>
                )
              ) : subSheet === "history" ? (
                (() => {
                  const mergedMap = new Map<number, SearchableHistoryItem>();

                  // 1. 优先展示本次/本地真实访问记录（含完整标题、作者、分类、时间）
                  for (const loc of localHistory) {
                    mergedMap.set(loc.topicId, {
                      topicId: loc.topicId,
                      title: loc.title,
                      categoryName: loc.categoryName,
                      categoryColorHex: loc.categoryColorHex,
                      authorUsername: loc.authorUsername,
                      authorName: loc.authorName,
                      authorAvatar: loc.authorAvatar,
                      replyCount: loc.replyCount,
                      timeIso: loc.visitedAt,
                      resumeFloor: readFloors[String(loc.topicId)] || undefined,
                    });
                  }

                  // 2. 合并服务端跨设备 `/read.json` 完整阅读历史
                  for (const st of historyTopics) {
                    if (!mergedMap.has(st.id)) {
                      mergedMap.set(st.id, {
                        topicId: st.id,
                        title: st.title,
                        categoryName: st.categoryName,
                        categoryColorHex: st.categoryColorHex,
                        authorUsername: st.originalPoster.username,
                        authorName: st.originalPoster.name,
                        authorAvatar:
                          st.originalPoster.animatedAvatar || st.originalPoster.avatarTemplate,
                        replyCount: st.replyCount,
                        timeIso: st.lastPostedAt || st.createdAt,
                        tags: st.tags,
                        resumeFloor:
                          readFloors[String(st.id)] || st.lastReadPostNumber || undefined,
                      });
                    }
                  }

                  // 3. 仅补全当前已知真实标题的条目（绝不展示无意义的「话题 #3187333」裸编号！）
                  for (const [tidStr, floor] of Object.entries(readFloors).reverse()) {
                    const tid = Number(tidStr);
                    if (!tid || mergedMap.has(tid)) continue;
                    const matched = knownTopics.find((t) => t.id === tid);
                    if (matched && matched.title && !/^话题\s*#\d+$/.test(matched.title)) {
                      mergedMap.set(tid, {
                        topicId: tid,
                        title: matched.title,
                        categoryName: matched.categoryName,
                        categoryColorHex: matched.categoryColorHex,
                        authorUsername: matched.originalPoster.username,
                        authorName: matched.originalPoster.name,
                        authorAvatar:
                          matched.originalPoster.animatedAvatar ||
                          matched.originalPoster.avatarTemplate,
                        replyCount: matched.replyCount,
                        timeIso: matched.lastPostedAt || matched.createdAt,
                        tags: matched.tags,
                        resumeFloor: floor,
                      });
                    }
                  }

                  const allHistory = Array.from(mergedMap.values());
                  const hasSearchQuery = deferredHistorySearchQuery.trim().length > 0;
                  const displayHistory = filterAndMergeHistoryItems(
                    allHistory,
                    historyCloudHits,
                    deferredHistorySearchQuery
                  );
                  if (displayHistory.length === 0) {
                    if (historyError && !hasSearchQuery) {
                      return (
                        <div className="flex flex-col items-center justify-center px-6 py-12 text-center">
                          <p className="text-[13px]" style={{ color: "var(--ink-secondary)" }}>
                            {historyError.message}
                          </p>
                          <div className="mt-3 flex items-center gap-2">
                            {resolveVerifyRecoveryLabel(historyError) && onTriggerVerify && (
                              <button
                                type="button"
                                onClick={onTriggerVerify}
                                className="rounded-full px-4 py-1 text-[12px] font-semibold cursor-pointer"
                                style={{
                                  backgroundColor: "var(--publish-btn-bg)",
                                  color: "var(--publish-btn-fg)",
                                }}
                              >
                                {resolveVerifyRecoveryLabel(historyError)}
                              </button>
                            )}
                            <button
                              type="button"
                              onClick={() => setSubRetryNonce((n) => n + 1)}
                              className="rounded-full px-4 py-1 text-[12px] font-semibold cursor-pointer"
                              style={
                                resolveVerifyRecoveryLabel(historyError) && onTriggerVerify
                                  ? {
                                      backgroundColor: "var(--subtle-surface)",
                                      color: "var(--ink-primary)",
                                      border: "0.5px solid var(--hairline)",
                                    }
                                  : {
                                      backgroundColor: "var(--publish-btn-bg)",
                                      color: "var(--publish-btn-fg)",
                                    }
                              }
                            >
                              重试
                            </button>
                          </div>
                        </div>
                      );
                    }
                    return (
                      <div
                        className="flex h-full flex-col items-center justify-center gap-2 p-10 text-center text-[13px]"
                        style={{ color: "var(--ink-tertiary)" }}
                      >
                        <MascotIllustration
                          pose={historyCloudSearching ? "waiting" : "rest"}
                          sizePx={28}
                          className="opacity-80"
                        />
                        <span>
                          {hasSearchQuery
                            ? historyCloudSearching
                              ? `正在检索「${historySearchQuery.trim()}」的阅读记录…`
                              : `未找到包含「${historySearchQuery.trim()}」的历史帖子`
                            : "暂无浏览记录"}
                        </span>
                      </div>
                    );
                  }

                  return (
                    <>
                      {historyError && (
                        <div
                          className="flex flex-wrap items-center justify-between gap-2 px-4 py-2.5 text-[12px]"
                          style={{
                            backgroundColor: "var(--subtle-surface)",
                            color: "var(--error-fg)",
                          }}
                        >
                          <span>{historyError.message}</span>
                          <div className="flex items-center gap-2">
                            {resolveVerifyRecoveryLabel(historyError) && onTriggerVerify && (
                              <button
                                type="button"
                                onClick={onTriggerVerify}
                                className="rounded-full px-3 py-0.5 text-[11.5px] font-semibold cursor-pointer"
                                style={{
                                  backgroundColor: "var(--publish-btn-bg)",
                                  color: "var(--publish-btn-fg)",
                                }}
                              >
                                {resolveVerifyRecoveryLabel(historyError)}
                              </button>
                            )}
                            <button
                              type="button"
                              onClick={() => setSubRetryNonce((n) => n + 1)}
                              className="rounded-full px-3 py-0.5 text-[11.5px] font-medium cursor-pointer"
                              style={{
                                backgroundColor: "var(--card-surface)",
                                color: "var(--ink-primary)",
                                border: "0.5px solid var(--hairline)",
                              }}
                            >
                              重试
                            </button>
                          </div>
                        </div>
                      )}
                      {displayHistory.map((h) => {
                        const cv = resolveCategoryVisual(
                          h.categoryName || "",
                          h.categoryColorHex
                        );
                        return (
                          <button
                            key={h.topicId}
                            type="button"
                            onClick={() => {
                              setSubSheet(null);
                              onOpenTopicById(h.topicId, h.title, h.resumeFloor);
                            }}
                            className="cursor-pointer flex w-full items-start gap-3 px-4 py-3 text-left"
                          >
                            <AvatarWithFlair
                              username={h.authorUsername}
                              avatarTemplate={h.authorAvatar}
                              sizePx={36}
                              className="mt-0.5"
                            />
                            <div className="min-w-0 flex-1">
                              <div className="flex items-baseline justify-between gap-3">
                                <span
                                  className="line-clamp-1 text-[14.5px] font-semibold leading-snug"
                                  style={{ color: "var(--ink-primary)" }}
                                >
                                  {h.title}
                                </span>
                                {h.timeIso && (
                                  <span
                                    className="shrink-0 text-[11.5px] tabular-nums"
                                    style={{ color: "var(--ink-tertiary)" }}
                                  >
                                    {formatRelativeTime(h.timeIso)}
                                  </span>
                                )}
                              </div>
                              <div
                                className="mt-1 flex flex-wrap items-center gap-1.5 text-[12px]"
                                style={{ color: "var(--ink-secondary)" }}
                              >
                                {h.categoryName && (
                                  <>
                                    <LinDoCategoryBadge
                                      name={h.categoryName}
                                      fallbackColor={cv.dotColor}
                                      iconSize={11.5}
                                      className="text-[12px]"
                                    />
                                    <span style={{ color: "var(--ink-tertiary)" }}>·</span>
                                  </>
                                )}
                                <span>{h.authorName || `@${h.authorUsername}`}</span>
                                {h.replyCount > 0 && (
                                  <>
                                    <span style={{ color: "var(--ink-tertiary)" }}>·</span>
                                    <span style={{ color: "var(--ink-tertiary)" }}>
                                      {formatCompactCount(h.replyCount)} 条回复
                                    </span>
                                  </>
                                )}
                                {h.fromCloudSearch && (
                                  <span
                                    className="rounded px-1.5 py-[0.5px] text-[10.5px] font-medium"
                                    style={{
                                      backgroundColor: "var(--subtle-surface)",
                                      color: "var(--ink-tertiary)",
                                    }}
                                  >
                                    更早记录
                                  </span>
                                )}
                              </div>
                            </div>
                          </button>
                        );
                      })}

                      {!hasSearchQuery && isAuthorized && historyHasMore && (
                        <div className="py-3 text-center">
                          <button
                            type="button"
                            disabled={loadingMoreHistory}
                            onClick={async () => {
                              if (loadingMoreHistory) return;
                              const nextP = historyPage + 1;
                              setLoadingMoreHistory(true);
                              try {
                                const more = await fetchReadHistoryTopics(nextP);
                                setHistoryTopics((prev) => {
                                  const seen = new Set(prev.map((x) => x.id));
                                  return [
                                    ...prev,
                                    ...more.topics.filter((x) => !seen.has(x.id)),
                                  ];
                                });
                                setHistoryPage(nextP);
                                setHistoryHasMore(more.hasMore);
                                setHistoryError(null);
                              } catch (err: any) {
                                setHistoryError(classifyVerifyRecoveryError(err, "加载更早浏览记录失败，请重试"));
                              } finally {
                                setLoadingMoreHistory(false);
                              }
                            }}
                            className="lindo-interactive rounded-full px-4 py-1 text-[12px] font-medium"
                            style={{ color: "var(--active-chip-text)" }}
                          >
                            {loadingMoreHistory ? "正在加载..." : "加载更早浏览记录"}
                          </button>
                        </div>
                      )}
                    </>
                  );
                })()
              ) : subSheet === "drafts" ? (
                (() => {
                  const matchKey = (draft: LocalDraftRecord | CloudDraftItem, key: string) => {
                    if (draft.action === "REPLY" && draft.topicId) return `reply_${draft.topicId}_${draft.replyToPostNumber ?? 0}`;
                    if (draft.action === "EDIT" && draft.postId) return `edit_${draft.postId}`;
                    return key;
                  };

                  type MergedDraftRow = {
                    canonicalKey: string;
                    local?: LocalDraftRecord;
                    cloud?: CloudDraftItem;
                  };
                  const mergedMap = new Map<string, MergedDraftRow>();
                  for (const ld of localDraftList) {
                    const ck = matchKey(ld, ld.key);
                    // Separate local drafts can now address the same floor after an in-place retarget.
                    const rowKey = mergedMap.has(ck) ? `local:${ld.key}` : ck;
                    mergedMap.set(rowKey, { canonicalKey: rowKey, local: ld });
                  }
                  for (const cd of cloudDrafts) {
                    const ck = matchKey(cd, cd.draftKey);
                    const prev = mergedMap.get(ck);
                    if (prev) {
                      prev.cloud = cd;
                    } else {
                      mergedMap.set(ck, { canonicalKey: ck, cloud: cd });
                    }
                  }
                  const mergedRows = Array.from(mergedMap.values());

                  if (mergedRows.length === 0) {
                    if (draftsError) {
                      return (
                        <div className="flex flex-col items-center justify-center px-6 py-12 text-center">
                          <p className="text-[13px]" style={{ color: "var(--ink-secondary)" }}>
                            {draftsError.message}
                          </p>
                          <div className="mt-3 flex items-center gap-2">
                            {resolveVerifyRecoveryLabel(draftsError) && onTriggerVerify && (
                              <button
                                type="button"
                                onClick={onTriggerVerify}
                                className="rounded-full px-4 py-1 text-[12px] font-semibold cursor-pointer"
                                style={{
                                  backgroundColor: "var(--publish-btn-bg)",
                                  color: "var(--publish-btn-fg)",
                                }}
                              >
                                {resolveVerifyRecoveryLabel(draftsError)}
                              </button>
                            )}
                            <button
                              type="button"
                              onClick={() => setSubRetryNonce((n) => n + 1)}
                              className="rounded-full px-4 py-1 text-[12px] font-semibold cursor-pointer"
                              style={
                                resolveVerifyRecoveryLabel(draftsError) && onTriggerVerify
                                  ? {
                                      backgroundColor: "var(--subtle-surface)",
                                      color: "var(--ink-primary)",
                                      border: "0.5px solid var(--hairline)",
                                    }
                                  : {
                                      backgroundColor: "var(--publish-btn-bg)",
                                      color: "var(--publish-btn-fg)",
                                    }
                              }
                            >
                              重试
                            </button>
                          </div>
                        </div>
                      );
                    }
                    return (
                      <div className="p-10 text-center text-[13px]" style={{ color: "var(--ink-tertiary)" }}>
                        暂无草稿记录
                      </div>
                    );
                  }

                  return (
                    <>
                      {draftsError && (
                        <div
                          className="flex flex-wrap items-center justify-between gap-2 px-4 py-2.5 text-[12px]"
                          style={{
                            backgroundColor: "var(--subtle-surface)",
                            color: "var(--error-fg)",
                          }}
                        >
                          <span>{draftsError.message}</span>
                          <div className="flex items-center gap-2">
                            {resolveVerifyRecoveryLabel(draftsError) && onTriggerVerify && (
                              <button
                                type="button"
                                onClick={onTriggerVerify}
                                className="rounded-full px-3 py-0.5 text-[11.5px] font-semibold cursor-pointer"
                                style={{
                                  backgroundColor: "var(--publish-btn-bg)",
                                  color: "var(--publish-btn-fg)",
                                }}
                              >
                                {resolveVerifyRecoveryLabel(draftsError)}
                              </button>
                            )}
                            <button
                              type="button"
                              onClick={() => setSubRetryNonce((n) => n + 1)}
                              className="rounded-full px-3 py-0.5 text-[11.5px] font-medium cursor-pointer"
                              style={{
                                backgroundColor: "var(--card-surface)",
                                color: "var(--ink-primary)",
                                border: "0.5px solid var(--hairline)",
                              }}
                            >
                              重试
                            </button>
                          </div>
                        </div>
                      )}
                      {mergedRows.map((row) => {
                        const isPm = row.cloud?.action === "PRIVATE_MESSAGE";
                        const primaryTitle =
                          row.local?.title ||
                          row.cloud?.title ||
                          (isPm
                            ? row.cloud?.recipients
                              ? `私信给 ${row.cloud.recipients}`
                              : "站内私信草稿"
                            : row.local?.topicId || row.cloud?.topicId
                              ? `回复话题 #${row.local?.topicId || row.cloud?.topicId}`
                              : "未命名新话题");
                        const primaryRaw = row.local?.raw || row.cloud?.raw || "";
                        const badgeText =
                          row.local && row.cloud
                            ? "本地 + 云端"
                            : row.local
                              ? "本地"
                              : "云端";
                        return (
                          <div
                            key={row.canonicalKey}
                            className="flex items-center justify-between gap-3 px-4 py-3"
                          >
                            <button
                              type="button"
                              onClick={() => {
                                setSubSheet(null);
                                if (isPm && onOpenMessages) {
                                  onOpenMessages();
                                  return;
                                }
                                const src = row.local;
                                const csrc = row.cloud;
                                const action: "NEW_TOPIC" | "REPLY" | "EDIT" =
                                  src?.action ??
                                  (csrc?.action === "EDIT"
                                    ? "EDIT"
                                    : csrc?.action === "REPLY"
                                      ? "REPLY"
                                      : "NEW_TOPIC");
                                onResumeComposerDraft({
                                  action,
                                  topicId: src?.topicId ?? csrc?.topicId ?? undefined,
                                  postId: src?.postId ?? csrc?.postId ?? undefined,
                                  replyToPostNumber:
                                    src?.replyToPostNumber ?? csrc?.replyToPostNumber ?? undefined,
                                  initialCategoryId:
                                    src?.categoryId ?? csrc?.categoryId ?? undefined,
                                  initialTitle: src?.title ?? csrc?.title ?? "",
                                  initialRaw: src?.raw ?? csrc?.raw ?? "",
                                  initialTags: src?.tags ?? csrc?.tags ?? [],
                                  draftKeyOverride: src?.key ?? (action === "EDIT" ? csrc?.draftKey : undefined),
                                });
                              }}
                              className="min-w-0 flex-1 text-left cursor-pointer"
                            >
                              <div className="flex items-center gap-1.5">
                                <span
                                  className="shrink-0 rounded px-1.5 py-[1px] text-[10px] font-semibold"
                                  style={
                                    row.cloud
                                      ? {
                                          backgroundColor: "var(--active-chip-bg)",
                                          color: "var(--brand-gold)",
                                        }
                                      : {
                                          backgroundColor: "var(--tonal-pill)",
                                          color: "var(--ink-secondary)",
                                        }
                                  }
                                >
                                  {badgeText}
                                </span>
                                {isPm && (
                                  <span
                                    className="shrink-0 rounded px-1.5 py-[1px] text-[10px] font-semibold"
                                    style={{
                                      backgroundColor: "var(--subtle-surface)",
                                      color: "var(--ink-secondary)",
                                      border: "0.5px solid var(--hairline)",
                                    }}
                                  >
                                    私信
                                  </span>
                                )}
                                <span
                                  className="truncate text-[13.5px] font-semibold"
                                  style={{ color: "var(--ink-primary)" }}
                                >
                                  {primaryTitle}
                                </span>
                              </div>
                              {primaryRaw && (
                                <p
                                  className="mt-1 line-clamp-2 text-[12px]"
                                  style={{ color: "var(--ink-secondary)" }}
                                >
                                  {primaryRaw}
                                </p>
                              )}
                            </button>
                            <button
                              type="button"
                              title="删除草稿"
                              onClick={async () => {
                                try {
                                  if (row.local) {
                                    await deleteLocalDraftInRust(row.local.key).catch(() => {});
                                    onDraftsChanged();
                                  }
                                  if (row.cloud) {
                                    await deleteCloudDraft(row.cloud.draftKey, row.cloud.sequence);
                                    setCloudDrafts((prev) =>
                                      prev.filter((x) => x.draftKey !== row.cloud!.draftKey)
                                    );
                                  }
                                } catch {
                                  setToast("删除云端草稿失败");
                                }
                              }}
                              className="lindo-interactive rounded-full p-1.5"
                              style={{ color: "var(--ink-tertiary)" }}
                            >
                              <LinDoIcons.Trash size={14} />
                            </button>
                          </div>
                        );
                      })}
                    </>
                  );
                })()
              ) : subSheet === "activity" ? (
                activityFilter === "pending" ? (
                  activityError && pendingPosts.length === 0 ? (
                    <div className="flex flex-col items-center justify-center px-6 py-12 text-center">
                      <p className="text-[13px]" style={{ color: "var(--ink-secondary)" }}>
                        {activityError.message}
                      </p>
                      <div className="mt-3 flex items-center gap-2">
                        {resolveVerifyRecoveryLabel(activityError) && onTriggerVerify && (
                          <button
                            type="button"
                            onClick={onTriggerVerify}
                            className="rounded-full px-4 py-1 text-[12px] font-semibold cursor-pointer"
                            style={{
                              backgroundColor: "var(--publish-btn-bg)",
                              color: "var(--publish-btn-fg)",
                            }}
                          >
                            {resolveVerifyRecoveryLabel(activityError)}
                          </button>
                        )}
                        <button
                          type="button"
                          onClick={() => setSubRetryNonce((n) => n + 1)}
                          className="rounded-full px-4 py-1 text-[12px] font-semibold cursor-pointer"
                          style={
                            resolveVerifyRecoveryLabel(activityError) && onTriggerVerify
                              ? {
                                  backgroundColor: "var(--subtle-surface)",
                                  color: "var(--ink-primary)",
                                  border: "0.5px solid var(--hairline)",
                                }
                              : {
                                  backgroundColor: "var(--publish-btn-bg)",
                                  color: "var(--publish-btn-fg)",
                                }
                          }
                        >
                          重试
                        </button>
                      </div>
                    </div>
                  ) : pendingPosts.length === 0 ? (
                    <div className="p-10 text-center">
                      <p className="text-[13px]" style={{ color: "var(--ink-secondary)" }}>
                        暂无待审核内容
                      </p>
                      <p className="mt-1.5 text-[11.5px]" style={{ color: "var(--ink-tertiary)" }}>
                        提交需社区人工审核的主帖或回复后会显示在这里，审核通过后自动公开
                      </p>
                    </div>
                  ) : (
                    <>
                      {pendingPosts.map((item) => {
                        const catMeta = item.categoryId ? findCategoryMeta(item.categoryId) : undefined;
                        const cv = catMeta ? resolveCategoryVisual(catMeta.name, catMeta.colorHex) : null;
                        const isReplyPending = Boolean(item.topicId && item.topicId > 0);
                        const isExpanded = expandedPendingId === item.id;
                        return (
                          <button
                            key={`pending_${item.id}`}
                            type="button"
                            onClick={() => {
                              if (isReplyPending && item.topicId) {
                                setSubSheet(null);
                                onOpenTopicById(item.topicId, item.title || "待审核话题", 1);
                              } else {
                                setExpandedPendingId((prev) => (prev === item.id ? null : item.id));
                              }
                            }}
                            className="cursor-pointer flex w-full flex-col px-4 py-3 text-left transition-colors hover:bg-black/[0.02] dark:hover:bg-white/[0.02]"
                          >
                            <div className="flex items-center justify-between gap-2">
                              <div className="flex min-w-0 items-center gap-1.5">
                                <span
                                  className="shrink-0 rounded px-1.5 py-[1px] text-[10px] font-semibold"
                                  style={{
                                    backgroundColor: "color-mix(in srgb, var(--brand-gold) 18%, transparent)",
                                    color: "var(--brand-gold)",
                                  }}
                                >
                                  审核中
                                </span>
                                <span
                                  className="truncate text-[13.6px] font-semibold"
                                  style={{ color: "var(--ink-primary)" }}
                                >
                                  {item.title || (isReplyPending ? `回复话题 #${item.topicId}` : "待审核新话题")}
                                </span>
                              </div>
                              <span
                                className="shrink-0 text-[11px] tabular-nums"
                                style={{ color: "var(--ink-tertiary)" }}
                              >
                                {formatRelativeTime(item.createdAt)}
                              </span>
                            </div>
                            <div
                              className="mt-1 flex flex-wrap items-center gap-1.5 text-[11px]"
                              style={{ color: "var(--ink-tertiary)" }}
                            >
                              {catMeta && cv && (
                                <LinDoCategoryBadge
                                  name={catMeta.displayName || catMeta.name}
                                  fallbackColor={cv.dotColor}
                                  iconSize={10.5}
                                  className="text-[11px]"
                                />
                              )}
                              <span>{isReplyPending ? "回复待审核 · 点击查看原帖" : "新话题待审核 · 点击展开预览"}</span>
                            </div>
                            {item.rawText && (
                              <p
                                className={`mt-1.5 whitespace-pre-wrap break-words text-[12px] ${
                                  isExpanded ? "" : "line-clamp-2"
                                }`}
                                style={{ color: "var(--ink-secondary)" }}
                              >
                                {item.rawText}
                              </p>
                            )}
                          </button>
                        );
                      })}
                    </>
                  )
                ) : activityError && activities.length === 0 ? (
                  <div className="flex flex-col items-center justify-center px-6 py-12 text-center">
                    <p className="text-[13px]" style={{ color: "var(--ink-secondary)" }}>
                      {activityError.message}
                    </p>
                    <div className="mt-3 flex items-center gap-2">
                      {resolveVerifyRecoveryLabel(activityError) && onTriggerVerify && (
                        <button
                          type="button"
                          onClick={onTriggerVerify}
                          className="rounded-full px-4 py-1 text-[12px] font-semibold cursor-pointer"
                          style={{
                            backgroundColor: "var(--publish-btn-bg)",
                            color: "var(--publish-btn-fg)",
                          }}
                        >
                          {resolveVerifyRecoveryLabel(activityError)}
                        </button>
                      )}
                      <button
                        type="button"
                        onClick={() => setSubRetryNonce((n) => n + 1)}
                        className="rounded-full px-4 py-1 text-[12px] font-semibold cursor-pointer"
                        style={
                          resolveVerifyRecoveryLabel(activityError) && onTriggerVerify
                            ? {
                                backgroundColor: "var(--subtle-surface)",
                                color: "var(--ink-primary)",
                                border: "0.5px solid var(--hairline)",
                              }
                            : {
                                backgroundColor: "var(--publish-btn-bg)",
                                color: "var(--publish-btn-fg)",
                              }
                        }
                      >
                        重试
                      </button>
                    </div>
                  </div>
                ) : activities.length === 0 ? (
                  <div className="p-10 text-center text-[13px]" style={{ color: "var(--ink-tertiary)" }}>
                    暂无相关社区动态
                  </div>
                ) : (
                  <>
                    {activities.map((act: any, idx: number) => {
                      const catId = act.category_id ? Number(act.category_id) : undefined;
                      const catMeta = catId ? findCategoryMeta(catId) : undefined;
                      const cv = catMeta ? resolveCategoryVisual(catMeta.name, catMeta.colorHex) : null;
                      const postNum = Number(act.post_number || 1);
                      return (
                        <button
                          key={`${act.topic_id}_${act.post_number}_${idx}`}
                          type="button"
                          onClick={() => {
                            setSubSheet(null);
                            onOpenTopicById(
                              Number(act.topic_id),
                              String(act.title || "社区动态"),
                              postNum
                            );
                          }}
                          className="cursor-pointer flex w-full flex-col px-4 py-3 text-left"
                        >
                          <div className="flex items-center justify-between gap-2">
                            <span
                              className="truncate text-[13.6px] font-semibold"
                              style={{ color: "var(--ink-primary)" }}
                            >
                              {act.title}
                            </span>
                            <span
                              className="shrink-0 text-[11px] tabular-nums"
                              style={{ color: "var(--ink-tertiary)" }}
                            >
                              {formatRelativeTime(act.created_at)}
                            </span>
                          </div>
                          <div
                            className="mt-0.5 flex flex-wrap items-center gap-1.5 text-[11px]"
                            style={{ color: "var(--ink-tertiary)" }}
                          >
                            {catMeta && cv && (
                              <LinDoCategoryBadge
                                name={catMeta.displayName || catMeta.name}
                                fallbackColor={cv.dotColor}
                                iconSize={10.5}
                                className="text-[11px]"
                              />
                            )}
                            <span>#{postNum} 楼</span>
                          </div>
                          {act.excerpt && (
                            <SafeForumExcerptHtml
                              as="span"
                              html={act.excerpt}
                              className="lindo-excerpt-html mt-1 line-clamp-2 text-[12px]"
                              style={{ color: "var(--ink-secondary)" }}
                            />
                          )}
                        </button>
                      );
                    })}
                    {activityError && (
                      <div
                        className="flex flex-wrap items-center justify-between gap-2 px-4 py-2.5 text-[12px]"
                        style={{
                          backgroundColor: "var(--subtle-surface)",
                          color: "var(--error-fg)",
                        }}
                      >
                        <span>{activityError.message}</span>
                        <div className="flex items-center gap-2">
                          {resolveVerifyRecoveryLabel(activityError) && onTriggerVerify && (
                            <button
                              type="button"
                              onClick={onTriggerVerify}
                              className="rounded-full px-3 py-0.5 text-[11.5px] font-semibold cursor-pointer"
                              style={{
                                backgroundColor: "var(--publish-btn-bg)",
                                color: "var(--publish-btn-fg)",
                              }}
                            >
                              {resolveVerifyRecoveryLabel(activityError)}
                            </button>
                          )}
                          <button
                            type="button"
                            onClick={() => setSubRetryNonce((n) => n + 1)}
                            className="rounded-full px-3 py-0.5 text-[11.5px] font-medium cursor-pointer"
                            style={{
                              backgroundColor: "var(--card-surface)",
                              color: "var(--ink-primary)",
                              border: "0.5px solid var(--hairline)",
                            }}
                          >
                            重试
                          </button>
                        </div>
                      </div>
                    )}
                    {activityHasMore && (
                      <div className="py-3 text-center">
                        <button
                          type="button"
                          disabled={loadingMoreActivity}
                          onClick={async () => {
                            if (!currentUser?.username || loadingMoreActivity) return;
                            setLoadingMoreActivity(true);
                            setActivityError(null);
                            try {
                              const more = await fetchUserActions(
                                currentUser.username,
                                activityFilter,
                                activities.length
                              );
                              setActivities((prev) => [...prev, ...more]);
                              setActivityHasMore(more.length >= 25);
                            } catch (err: any) {
                              setActivityError(classifyVerifyRecoveryError(err, "加载更多动态失败，请重试"));
                            } finally {
                              setLoadingMoreActivity(false);
                            }
                          }}
                          className="lindo-interactive rounded-full px-4 py-1 text-[12px] font-medium"
                          style={{ color: "var(--active-chip-text)" }}
                        >
                          {loadingMoreActivity
                            ? "正在加载..."
                            : activityError
                              ? "重试加载更多动态"
                              : "加载更多动态"}
                        </button>
                      </div>
                    )}
                  </>
                )
              ) : subSheet === "follows" ? (
                followsError && followUsers.length === 0 ? (
                  <div className="flex flex-col items-center justify-center px-6 py-12 text-center">
                    <p className="text-[13px]" style={{ color: "var(--ink-secondary)" }}>
                      {followsError.message}
                    </p>
                    <div className="mt-3 flex items-center gap-2">
                      {resolveVerifyRecoveryLabel(followsError) && onTriggerVerify && (
                        <button
                          type="button"
                          onClick={onTriggerVerify}
                          className="rounded-full px-4 py-1 text-[12px] font-semibold cursor-pointer"
                          style={{
                            backgroundColor: "var(--publish-btn-bg)",
                            color: "var(--publish-btn-fg)",
                          }}
                        >
                          {resolveVerifyRecoveryLabel(followsError)}
                        </button>
                      )}
                      <button
                        type="button"
                        onClick={() => setSubRetryNonce((n) => n + 1)}
                        className="rounded-full px-4 py-1 text-[12px] font-semibold cursor-pointer"
                        style={
                          resolveVerifyRecoveryLabel(followsError) && onTriggerVerify
                            ? {
                                backgroundColor: "var(--subtle-surface)",
                                color: "var(--ink-primary)",
                                border: "0.5px solid var(--hairline)",
                              }
                            : {
                                backgroundColor: "var(--publish-btn-bg)",
                                color: "var(--publish-btn-fg)",
                              }
                        }
                      >
                        重试
                      </button>
                    </div>
                  </div>
                ) : followUsers.length === 0 ? (
                  <div className="p-10 text-center text-[13px]" style={{ color: "var(--ink-tertiary)" }}>
                    {followTab === "following" ? "暂未关注任何社区成员" : "暂无粉丝记录"}
                  </div>
                ) : (
                  <>
                    {followsError && (
                      <div
                        className="flex flex-wrap items-center justify-between gap-2 px-4 py-2.5 text-[12px]"
                        style={{
                          backgroundColor: "var(--subtle-surface)",
                          color: "var(--error-fg)",
                        }}
                      >
                        <span>{followsError.message}</span>
                        <div className="flex items-center gap-2">
                          {resolveVerifyRecoveryLabel(followsError) && onTriggerVerify && (
                            <button
                              type="button"
                              onClick={onTriggerVerify}
                              className="rounded-full px-3 py-0.5 text-[11.5px] font-semibold cursor-pointer"
                              style={{
                                backgroundColor: "var(--publish-btn-bg)",
                                color: "var(--publish-btn-fg)",
                              }}
                            >
                              {resolveVerifyRecoveryLabel(followsError)}
                            </button>
                          )}
                          <button
                            type="button"
                            onClick={() => setSubRetryNonce((n) => n + 1)}
                            className="rounded-full px-3 py-0.5 text-[11.5px] font-medium cursor-pointer"
                            style={{
                              backgroundColor: "var(--card-surface)",
                              color: "var(--ink-primary)",
                              border: "0.5px solid var(--hairline)",
                            }}
                          >
                            重试
                          </button>
                        </div>
                      </div>
                    )}
                    {followUsers.map((fu) => (
                    <div
                      key={fu.username}
                      className="flex items-center justify-between gap-3 px-4 py-3"
                    >
                      <button
                        type="button"
                        onClick={() => {
                          setSubSheet(null);
                          onInspectUser(fu.username);
                        }}
                        className="flex min-w-0 flex-1 items-center gap-3 text-left cursor-pointer"
                      >
                        <AvatarWithFlair
                          username={fu.username}
                          avatarTemplate={fu.avatarTemplate}
                          animatedAvatar={fu.animatedAvatar}
                          sizePx={36}
                        />
                        <div className="min-w-0 flex-1">
                          <div
                            className="flex flex-wrap items-center gap-1.5 text-[13.5px] font-semibold"
                            style={{ color: "var(--ink-primary)" }}
                          >
                            <span className="truncate">{fu.displayName}</span>
                            <span
                              className="text-[11.5px] font-normal"
                              style={{ color: "var(--ink-tertiary)" }}
                            >
                              @{fu.username}
                            </span>
                            {fu.trustLevel != null && (
                              <span
                                className="rounded px-1.5 py-[0.5px] text-[10.2px] font-medium tabular-nums"
                                style={{
                                  backgroundColor: "var(--subtle-surface)",
                                  color: "var(--ink-secondary)",
                                  border: "0.5px solid var(--hairline)",
                                }}
                              >
                                Lv.{fu.trustLevel}
                              </span>
                            )}
                            {fu.title && (
                              <span
                                className="truncate rounded px-1.5 py-[0.5px] text-[10.2px] font-medium"
                                style={{
                                  backgroundColor: "var(--active-chip-bg)",
                                  color: "var(--brand-gold)",
                                }}
                              >
                                {fu.title}
                              </span>
                            )}
                          </div>
                          {fu.bio && (
                            <div
                              className="mt-0.5 truncate text-[11.5px]"
                              style={{ color: "var(--ink-secondary)" }}
                            >
                              {fu.bio}
                            </div>
                          )}
                        </div>
                      </button>

                      <button
                        type="button"
                        onClick={async () => {
                          const nextState = !fu.isFollowing;
                          try {
                            await toggleFollowUser(fu.username, nextState);
                            setFollowUsers((prev) =>
                              prev.map((x) =>
                                x.username === fu.username
                                  ? { ...x, isFollowing: nextState }
                                  : x
                              )
                            );
                          } catch {
                            setToast("关注状态更新失败");
                          }
                        }}
                        className="shrink-0 rounded-full px-3 py-1 text-[12px] font-semibold cursor-pointer"
                        style={{
                          backgroundColor: fu.isFollowing
                            ? "var(--subtle-surface)"
                            : "var(--publish-btn-bg)",
                          border: "0.5px solid var(--hairline)",
                          color: fu.isFollowing
                            ? "var(--ink-secondary)"
                            : "var(--publish-btn-fg)",
                        }}
                      >
                        {fu.isFollowing ? "已关注" : "回关"}
                      </button>
                    </div>
                    ))}
                  </>
                )
              ) : subSheet === "badges" ? (
                (() => {
                  if (badgesError && badges.length === 0) {
                    return (
                      <div className="flex flex-col items-center justify-center px-6 py-12 text-center">
                        <p className="text-[13px]" style={{ color: "var(--ink-secondary)" }}>
                          {badgesError.message}
                        </p>
                        <div className="mt-3 flex items-center gap-2">
                          {resolveVerifyRecoveryLabel(badgesError) && onTriggerVerify && (
                            <button
                              type="button"
                              onClick={onTriggerVerify}
                              className="rounded-full px-4 py-1 text-[12px] font-semibold cursor-pointer"
                              style={{
                                backgroundColor: "var(--publish-btn-bg)",
                                color: "var(--publish-btn-fg)",
                              }}
                            >
                              {resolveVerifyRecoveryLabel(badgesError)}
                            </button>
                          )}
                          <button
                            type="button"
                            onClick={() => setSubRetryNonce((n) => n + 1)}
                            className="rounded-full px-4 py-1 text-[12px] font-semibold cursor-pointer"
                            style={
                              resolveVerifyRecoveryLabel(badgesError) && onTriggerVerify
                                ? {
                                    backgroundColor: "var(--subtle-surface)",
                                    color: "var(--ink-primary)",
                                    border: "0.5px solid var(--hairline)",
                                  }
                                : {
                                    backgroundColor: "var(--publish-btn-bg)",
                                    color: "var(--publish-btn-fg)",
                                  }
                            }
                          >
                            重试
                          </button>
                        </div>
                      </div>
                    );
                  }
                  return (
                    <>
                      {badgesError && (
                        <div
                          className="flex flex-wrap items-center justify-between gap-2 px-4 py-2.5 text-[12px]"
                          style={{
                            backgroundColor: "var(--subtle-surface)",
                            color: "var(--error-fg)",
                          }}
                        >
                          <span>{badgesError.message}</span>
                          <div className="flex items-center gap-2">
                            {resolveVerifyRecoveryLabel(badgesError) && onTriggerVerify && (
                              <button
                                type="button"
                                onClick={onTriggerVerify}
                                className="rounded-full px-3 py-0.5 text-[11.5px] font-semibold cursor-pointer"
                                style={{
                                  backgroundColor: "var(--publish-btn-bg)",
                                  color: "var(--publish-btn-fg)",
                                }}
                              >
                                {resolveVerifyRecoveryLabel(badgesError)}
                              </button>
                            )}
                            <button
                              type="button"
                              onClick={() => setSubRetryNonce((n) => n + 1)}
                              className="rounded-full px-3 py-0.5 text-[11.5px] font-medium cursor-pointer"
                              style={{
                                backgroundColor: "var(--card-surface)",
                                color: "var(--ink-primary)",
                                border: "0.5px solid var(--hairline)",
                              }}
                            >
                              重试
                            </button>
                          </div>
                        </div>
                      )}
                      {filteredBadges.length === 0 ? (
                        <div className="p-10 text-center text-[13px]" style={{ color: "var(--ink-tertiary)" }}>
                          暂无匹配的徽章数据
                        </div>
                      ) : (
                      <div className="grid grid-cols-2 gap-2.5 p-4 border-b-0">
                      {filteredBadges.map((b: any) => {
                        const isCurrentTitle =
                          Boolean(currentUser?.userTitle) && currentUser?.userTitle === b.name;
                        const isEarned = badgeTab === "mine" || earnedBadgeIds.has(Number(b.id ?? 0));
                        const canWearTitle = Boolean(isEarned && b.allow_title && currentUser);
                        const mappedBadge: GrantedBadge = {
                          id: Number(b.id ?? 0),
                          name: String(b.name || ""),
                          description: String(b.description || ""),
                          longDescription: b.long_description ? String(b.long_description) : undefined,
                          badgeTypeId: Number(b.badge_type_id ?? 3),
                          icon: b.icon ?? null,
                          imageUrl: b.image_url ?? b.image ?? null,
                          grantCount: Number(b.grant_count ?? 0),
                          allowTitle: Boolean(b.allow_title),
                          count: Number(b.count ?? 1),
                          isEarned,
                        };
                        return (
                          <div
                            key={`${b.id}_${b.user_badge_id || 0}`}
                            onClick={() => onInspectBadge?.(mappedBadge)}
                            className="lindo-interactive group flex flex-col justify-between rounded-xl p-3 cursor-pointer"
                            style={{
                              backgroundColor: "var(--subtle-surface)",
                              border: "0.5px solid var(--hairline)",
                            }}
                          >
                            {/* 顶栏：左侧徽章图标+名称，右侧紧凑「佩戴中 / 设为头衔」胶囊 + 获取人数（绝不撑高底栏！） */}
                            <div className="flex items-center justify-between gap-2">
                              <span
                                className="flex min-w-0 items-center gap-1.5 text-[13.5px] font-bold"
                                style={{ color: "var(--ink-primary)" }}
                              >
                                <OfficialBadgeIcon badge={mappedBadge} size={16} />
                                <span className="truncate">{b.name}</span>
                              </span>

                              <div className="flex shrink-0 items-center gap-1.5">
                                {canWearTitle && (
                                  <button
                                    type="button"
                                    onClick={async (e) => {
                                      e.stopPropagation();
                                      if (!currentUser) return;
                                      try {
                                        await updateUserProfileInfo(currentUser.username, {
                                          title: isCurrentTitle ? "" : String(b.name),
                                        });
                                        await refreshCurrentUserSession().catch(() => {});
                                        onProfileUpdated();
                                        setToast(
                                          isCurrentTitle ? "已取消佩戴头衔" : `已佩戴头衔「${b.name}」`
                                        );
                                      } catch {
                                        setToast("设置头衔失败");
                                      }
                                    }}
                                    className="rounded-full px-2 py-[1px] text-[10.5px] font-semibold transition-opacity cursor-pointer"
                                    style={{
                                      backgroundColor: isCurrentTitle
                                        ? "var(--active-chip-bg)"
                                        : "var(--card-surface)",
                                      color: isCurrentTitle
                                        ? "var(--active-chip-text)"
                                        : "var(--ink-secondary)",
                                      border: "0.5px solid var(--hairline)",
                                    }}
                                  >
                                    {isCurrentTitle ? "佩戴中" : "佩戴头衔"}
                                  </button>
                                )}
                                {b.grant_count > 0 && (
                                  <span
                                    className="text-[10.5px] tabular-nums"
                                    style={{ color: "var(--ink-tertiary)" }}
                                  >
                                    {formatCompactCount(b.grant_count)} 人
                                  </span>
                                )}
                              </div>
                            </div>

                            <SafeForumExcerptHtml
                              html={b.description || "社区荣誉徽章"}
                              className="lindo-excerpt-html mt-1.5 line-clamp-2 min-h-[34px] text-[11.5px] leading-[1.45]"
                              style={{ color: "var(--ink-secondary)" }}
                            />
                          </div>
                        );
                      })}
                      </div>
                      )}
                    </>
                  );
                })()
              ) : (
                <div className="px-5 py-5">
                  <div className="flex items-center gap-3.5">
                    <BrandMarkIcon sizePx={46} alt="Lindo" />
                    <div>
                      <div className="text-[16px] font-semibold" style={{ color: "var(--ink-primary)" }}>
                        Lindo Desktop
                      </div>
                      <div className="mt-0.5 text-[12.2px] tabular-nums" style={{ color: "var(--ink-tertiary)" }}>
                        v{updateInfo?.currentVersion || DESKTOP_APP_VERSION} · LINUX DO 原生客户端
                      </div>
                    </div>
                  </div>
                  <p className="mt-3.5 text-[12.8px] leading-relaxed" style={{ color: "var(--ink-secondary)" }}>
                    真诚 · 友善 · 团结 · 专业。遇到问题或有改进建议，欢迎在站内联系 @{LINDO_AUTHOR_USERNAME} 或前往 GitHub 交流。
                  </p>
                  <div className="mt-4 flex items-center justify-end gap-2 pt-3" style={{ borderTop: "0.5px solid var(--hairline-soft)" }}>
                    <button
                      type="button"
                      onClick={() => openUrl("https://github.com/lucaslus/LinDo")}
                      className="lindo-settings-button"
                    >
                      项目主页
                    </button>
                    <button
                      type="button"
                      onClick={() => openUrl("https://github.com/lucaslus/LinDo/issues")}
                      className="lindo-settings-button"
                    >
                      GitHub Issues
                    </button>
                  </div>
                </div>
              )}
            </div>
          </div>
        </div>
      )}

      {showAuthorFeedback && (
        <div
          className="fixed inset-0 z-[60] flex items-center justify-center bg-black/56 p-4"
          onClick={() => setShowAuthorFeedback(false)}
        >
          <div
            role="dialog"
            aria-modal="true"
            aria-labelledby="lindo-feedback-dialog-title"
            className="w-full max-w-[396px] overflow-hidden rounded-[14px] shadow-2xl"
            style={{
              backgroundColor: "var(--card-surface)",
              border: "0.5px solid var(--hairline)",
            }}
            onClick={(e) => e.stopPropagation()}
          >
            <div className="lindo-hairline-b flex h-[46px] items-center justify-between px-4">
              <span
                id="lindo-feedback-dialog-title"
                className="text-[14.5px] font-semibold"
                style={{ color: "var(--ink-primary)" }}
              >
                问题与建议反馈
              </span>
              <button
                type="button"
                title="关闭"
                aria-label="关闭"
                onClick={() => setShowAuthorFeedback(false)}
                className="lindo-interactive lindo-feature-icon"
              >
                <LinDoIcons.Close size={16} />
                <span className="sr-only">关闭</span>
              </button>
            </div>

            <div className="divide-y divide-[var(--hairline)]">
              <button
                type="button"
                onClick={() => {
                  setShowAuthorFeedback(false);
                  onOpenTopicById(3328943, "Lindo 社区主贴与更新日志");
                }}
                className="lindo-interactive flex w-full items-center gap-3.5 px-4 py-3.5 text-left cursor-pointer"
              >
                <span className="inline-flex shrink-0" style={{ color: "var(--ink-secondary)" }}>
                  <LinDoIcons.BookOpen size={18} />
                </span>
                <span className="min-w-0 flex-1">
                  <span
                    className="block text-[13.8px] font-medium leading-snug"
                    style={{ color: "var(--ink-primary)" }}
                  >
                    社区主贴与更新日志
                  </span>
                  <span
                    className="mt-0.5 block text-[12px] leading-snug"
                    style={{ color: "var(--ink-tertiary)" }}
                  >
                    应用内打开官方主贴，查看版本更新与留言交流
                  </span>
                </span>
                <LinDoIcons.ChevronRight
                  size={14}
                  className="shrink-0"
                  style={{ color: "var(--ink-tertiary)" }}
                />
              </button>

              <button
                type="button"
                onClick={() => {
                  setShowAuthorFeedback(false);
                  if (onStartPm) {
                    onStartPm(LINDO_AUTHOR_USERNAME);
                  } else {
                    onInspectUser(LINDO_AUTHOR_USERNAME);
                  }
                }}
                className="lindo-interactive flex w-full items-center gap-3.5 px-4 py-3.5 text-left cursor-pointer"
              >
                <span className="inline-flex shrink-0" style={{ color: "var(--ink-secondary)" }}>
                  <LinDoIcons.MessageCircle size={18} />
                </span>
                <span className="min-w-0 flex-1">
                  <span
                    className="block text-[13.8px] font-medium leading-snug"
                    style={{ color: "var(--ink-primary)" }}
                  >
                    私信作者 @{LINDO_AUTHOR_USERNAME}
                  </span>
                  <span
                    className="mt-0.5 block text-[12px] leading-snug"
                    style={{ color: "var(--ink-tertiary)" }}
                  >
                    通过站内私信直接沟通问题与建议
                  </span>
                </span>
                <LinDoIcons.ChevronRight
                  size={14}
                  className="shrink-0"
                  style={{ color: "var(--ink-tertiary)" }}
                />
              </button>

              <button
                type="button"
                onClick={() => {
                  setShowAuthorFeedback(false);
                  openUrl("https://github.com/lucaslus/LinDo/issues");
                }}
                className="lindo-interactive flex w-full items-center gap-3.5 px-4 py-3.5 text-left cursor-pointer"
              >
                <span className="inline-flex shrink-0" style={{ color: "var(--ink-secondary)" }}>
                  <LinDoIcons.ExternalLink size={18} />
                </span>
                <span className="min-w-0 flex-1">
                  <span
                    className="block text-[13.8px] font-medium leading-snug"
                    style={{ color: "var(--ink-primary)" }}
                  >
                    前往 GitHub Issues
                  </span>
                  <span
                    className="mt-0.5 block text-[12px] leading-snug"
                    style={{ color: "var(--ink-tertiary)" }}
                  >
                    提交 Bug 复现步骤或功能提案
                  </span>
                </span>
                <LinDoIcons.ChevronRight
                  size={14}
                  className="shrink-0"
                  style={{ color: "var(--ink-tertiary)" }}
                />
              </button>
            </div>
          </div>
        </div>
      )}

      {toast && (
        <div
          className="pointer-events-none fixed bottom-8 left-1/2 z-[70] -translate-x-1/2 rounded-full px-4 py-1.5 text-[12.5px] font-medium shadow-xl"
          style={{
            backgroundColor: "var(--subtle-surface)",
            border: "0.5px solid var(--hairline)",
            color: "var(--ink-primary)",
          }}
        >
          {toast}
        </div>
      )}
    </div>
  );
};

