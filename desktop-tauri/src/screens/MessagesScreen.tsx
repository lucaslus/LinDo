// @contract
// Owned state:    view-local pagination/filter state for notifications, PMs & chat entry
// Inputs/Events:  MessagesView, PanelRightToggleIcon
// Forbidden:      auto-retrying unconfirmed PM writes
// Log tag:        [desktop.screens.messages]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/notificationUnreadSync.test.ts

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
import { ConfirmDialog } from "./AuthModals";
import { isValidSearchQuery } from "./SearchScreen";
import { classifyVerifyRecoveryError, resolveVerifyRecoveryLabel, type SubLoadErrorState } from "./DiscoverScreen";

export const PanelRightToggleIcon: React.FC<{ collapsed?: boolean; size?: number }> = ({
  collapsed = false,
  size = 16,
}) => (
  <svg
    width={size}
    height={size}
    viewBox="0 0 24 24"
    fill="none"
    aria-hidden="true"
  >
    <path
      d={
        collapsed
          ? "M5 4 H19 C20.1 4 21 4.9 21 6 V18 C21 19.1 20.1 20 19 20 H5 C3.9 20 3 19.1 3 18 V6 C3 4.9 3.9 4 5 4 Z M15 4 V20 M10 15 L7 12 L10 9"
          : "M5 4 H19 C20.1 4 21 4.9 21 6 V18 C21 19.1 20.1 20 19 20 H5 C3.9 20 3 19.1 3 18 V6 C3 4.9 3.9 4 5 4 Z M15 4 V20 M8 9 L11 12 L8 15"
      }
      stroke="currentColor"
      strokeWidth={1.85}
      strokeLinecap="round"
      strokeLinejoin="round"
    />
  </svg>
);

/* ==================== 2. 消息中心 (CommunityMessagesScreen 1:1 对齐) ==================== */
function MessageUnreadDot() {
  return <span role="img" aria-label="未读" className="h-2 w-2 shrink-0 self-center rounded-full bg-[#eb3649]" />;
}

export const MessagesView: React.FC<{
  isAuthorized: boolean;
  isDark?: boolean;
  currentUser: UserProfile | null;
  selectedTopicId?: number | null;
  unreadCount?: number;
  pmUnreadCount?: number;
  pmRefreshNonce?: number;
  notifRefreshNonce?: number;
  tabActivateNonce?: number;
  jumpNonce?: number;
  manualRefreshNonce?: number;
  onRefreshStateChange?: (state: { loading: boolean; failed: boolean }) => void;
  initialComposeRecipient?: string | null;
  onConsumeInitialRecipient?: () => void;
  onOpenNotificationTopic: (
    topicId: number,
    title: string,
    postNumber?: number,
    opts?: { focusFooter?: boolean }
  ) => void;
  onUnreadCleared?: () => void;
  onInspectUser?: (username: string) => void;
  onInspectBadge?: (badge: GrantedBadge) => void;
  onOpenAuth: () => void;
  chatUnread?: boolean;
  chatUnreadCount?: number;
  onOpenChat: (id?: number) => void;
  chat?: { list: React.ReactNode; loading?: boolean; failed?: boolean; onRefresh?: () => void; onWeb: () => void; onLeave: () => void };
  onTriggerVerify?: () => void;
  cfAttentionNeeded?: boolean;
  lastVerifiedAtMs?: number | null;
  readerCollapsed?: boolean;
  winCaptionInset?: boolean;
  centeredFeedMaxWidthPx?: number;
  onToggleReaderCollapse?: () => void;
}> = ({
  isAuthorized,
  isDark = true,
  currentUser,
  selectedTopicId,
  unreadCount = 0,
  pmUnreadCount = 0,
  pmRefreshNonce = 0,
  notifRefreshNonce = 0,
  tabActivateNonce = 0,
  jumpNonce = 0,
  manualRefreshNonce = 0,
  onRefreshStateChange,
  initialComposeRecipient,
  onConsumeInitialRecipient,
  onOpenNotificationTopic,
  onUnreadCleared,
  onInspectUser,
  onInspectBadge,
  onOpenAuth,
  chatUnread,
  chatUnreadCount = 0,
  onOpenChat,
  chat,
  onTriggerVerify,
  lastVerifiedAtMs = null,
  readerCollapsed = false,
  winCaptionInset = false,
  centeredFeedMaxWidthPx,
  onToggleReaderCollapse,
}) => {
  const [mailTab, setSubTab] = useState<"NOTIFICATIONS" | "PM" | "COMPOSE_PM">("NOTIFICATIONS");
  const subTab = chat ? "CHAT" : mailTab;
  const [catFilter, setCatFilter] = useState<
    "ALL" | "UNREAD" | "REPLY" | "REACTION" | "MENTION" | "SYSTEM"
  >("ALL");
  const [pmBox, setPmBox] = useState<PrivateMailbox>("inbox");

  const [items, setItems] = useState<NotificationItem[]>([]);
  const [nextNotifsUrl, setNextNotifsUrl] = useState<string | null>(null);
  const [hasMoreNotifs, setHasMoreNotifs] = useState(false);
  const [loadingMoreNotifs, setLoadingMoreNotifs] = useState(false);
  const [notifsLoadMoreErr, setNotifsLoadMoreErr] = useState<string | null>(null);
  const [pmList, setPmList] = useState<PrivateMessageSummary[]>([]);
  useEffect(() => {
    if (!isAuthorized || subTab !== "PM" || pmBox !== "inbox") return;
    return subscribeInboxRefresh(rows => {
      const ids = new Set(rows.map(row => row.id));
      setPmList(prev => [...rows, ...prev.slice(25).filter(row => !ids.has(row.id))]);
    });
  }, [isAuthorized, subTab, pmBox, currentUser?.username]);
  // Reuse a loaded mailbox only when cancelling a composer opened from that mailbox.
  const pmResume = useRef<{ owner: string; box: PrivateMailbox; nonce: number; top: number } | null>(null);
  const [movingPm, setMovingPm] = useState<number | null>(null);
  const [pmPage, setPmPage] = useState(0);
  const [pmHasMore, setPmHasMore] = useState(false);
  const [loadingMorePms, setLoadingMorePms] = useState(false);
  const [pmLoadMoreErr, setPmLoadMoreErr] = useState<string | null>(null);
  const [loading, setLoading] = useState(false);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [loadErrorChallenge429, setLoadErrorChallenge429] = useState(false);
  const [retryAt, setRetryAt] = useState(0);
  const loadErrorWaitingVerifyRef = useRef(false);
  const lastHandledVerifyAtRef = useRef<number | null>(lastVerifiedAtMs);

  const [pmRecipient, setPmRecipient] = useState("");
  const [pmTitle, setPmTitle] = useState("");
  const [pmBody, setPmBody] = useState("");
  const [pmPreviewMode, setPmPreviewMode] = useState(false);
  const [pmEmojiOpen, setPmEmojiOpen] = useState(false);
  const [pmLinkOpen, setPmLinkOpen] = useState(false);
  const [pmLinkMode, setPmLinkMode] = useState<"TOPIC" | "URL" | "FEATURE">("TOPIC");
  const pmTopicQueryInput = useImeSearchInput("");
  const pmTopicQuery = pmTopicQueryInput.committedValue;
  const [pmTopicHits, setPmTopicHits] = useState<CommunitySearchHit[]>([]);
  const [pmRecentTopics, setPmRecentTopics] = useState<CommunitySearchHit[]>([]);
  const [pmTopicLoading, setPmTopicLoading] = useState(false);
  const [pmLinkUrl, setPmLinkUrl] = useState("");
  const [pmLinkText, setPmLinkText] = useState("");
  const [pmLinkErr, setPmLinkErr] = useState(false);
  const [pmCustomEmojis, setPmCustomEmojis] = useState<CustomEmojiItem[]>([]);
  const [pmPendingExitAction, setPmPendingExitAction] = useState<(() => void) | null>(null);
  const [pmAttempted, setPmAttempted] = useState(false);
  const [pmSending, setPmSending] = useState(false);
  const [pmUploading, setPmUploading] = useState(false);
  const [pmFeedback, setPmFeedback] = useState<string | null>(null);
  const [msgOffscreenDir, setMsgOffscreenDir] = useState<"above" | "below" | null>(null);
  const msgScrollRef = useRef<HTMLDivElement | null>(null);
  const pmTextareaRef = useRef<HTMLTextAreaElement | null>(null);
  const pmPreviewRef = useRef<HTMLDivElement | null>(null);
  const pmImageInputRef = useRef<HTMLInputElement | null>(null);
  const pmFileInputRef = useRef<HTMLInputElement | null>(null);
  const pmBodyRef = useRef(pmBody);
  pmBodyRef.current = pmBody;
  const pmUploadSeqRef = useRef(0);

  const insertPmTextAtCursor = (text: string) => {
    if (!text) return;
    const el = pmTextareaRef.current;
    const cur = pmBodyRef.current;
    if (!el) {
      const next = `${cur}${text}`;
      pmBodyRef.current = next;
      setPmBody(next);
      return;
    }
    const start = el.selectionStart ?? cur.length;
    const end = el.selectionEnd ?? cur.length;
    const next = `${cur.slice(0, start)}${text}${cur.slice(end)}`;
    pmBodyRef.current = next;
    setPmBody(next);
    requestAnimationFrame(() => {
      el.focus();
      const cursor = start + text.length;
      el.setSelectionRange(cursor, cursor);
    });
  };

  const uploadPmFiles = async (files: PreparedUploadFile[]) => {
    if (files.length === 0) return;
    setPmFeedback(null);
    const entries = files.map((file) => {
      pmUploadSeqRef.current += 1;
      return {
        file,
        placeholder: buildUploadPlaceholder(file.filename, file.isImage, `uploading-${pmUploadSeqRef.current}`),
      };
    });
    const el = pmTextareaRef.current;
    const cur = pmBodyRef.current;
    const start = el ? (el.selectionStart ?? cur.length) : cur.length;
    const end = el ? (el.selectionEnd ?? cur.length) : cur.length;
    const before = cur.slice(0, start);
    const after = cur.slice(end);
    const needLeadNl = before.length > 0 && !before.endsWith("\n");
    const block = `${needLeadNl ? "\n" : ""}${entries.map((e) => e.placeholder).join("\n")}\n`;
    const nextWithPh = `${before}${block}${after}`;
    pmBodyRef.current = nextWithPh;
    setPmBody(nextWithPh);

    setPmUploading(true);
    try {
      for (const { file, placeholder } of entries) {
        try {
          const uploaded = await uploadMediaToSite(
            file.filename,
            file.mime || "application/octet-stream",
            file.dataBase64
          );
          const snippet = formatUploadedMarkdown(uploaded, file.isImage);
          setPmBody((prev) => {
            const next = prev.includes(placeholder)
              ? prev.replace(placeholder, snippet)
              : `${prev}\n${snippet}\n`;
            pmBodyRef.current = next;
            return next;
          });
        } catch (err: any) {
          setPmBody((prev) => {
            const next = prev
              .replace(`\n${placeholder}\n`, "\n")
              .replace(`${placeholder}\n`, "")
              .replace(placeholder, "");
            pmBodyRef.current = next;
            return next;
          });
          setPmFeedback(err?.message || "上传失败，请重试");
        } finally {
          if (file.localPreviewUrl) {
            try {
              URL.revokeObjectURL(file.localPreviewUrl);
            } catch {
              // ignore
            }
          }
        }
      }
    } finally {
      setPmUploading(false);
    }
  };

  const pickPmFiles = async (event: React.ChangeEvent<HTMLInputElement>) => {
    const input = event.currentTarget;
    const files = Array.from(input.files ?? []);
    input.value = "";
    if (!files.length || pmUploading || pmSending) return;
    if (input === pmImageInputRef.current && files.some(f => !isImageMimeOrName(f.type, f.name))) {
      setPmFeedback("非图片文件请使用「上传附件」");
      return;
    }
    setPmPreviewMode(false);
    setPmUploading(true);
    try {
      const prepared = await Promise.all(files.map((file, idx) => fileToPreparedUpload(file, idx)));
      await uploadPmFiles(prepared);
    } catch {
      setPmFeedback("无法读取文件，请重新选择");
      setPmUploading(false);
    }
  };

  useEffect(() => {
    if (initialComposeRecipient) {
      setPmRecipient(initialComposeRecipient);
      setSubTab("COMPOSE_PM");
      onConsumeInitialRecipient?.();
    }
  }, [initialComposeRecipient, onConsumeInitialRecipient]);

  const messageListRequest = useRef(0);
  const hasLoadedNotifsOnceRef = useRef(false);
  const silentSyncFailedRef = useRef(false);
  const lastAutoSyncForUnreadRef = useRef<{ unread: number; nonce: number }>({ unread: -1, nonce: -1 });
  const loadNotifications = async (forceRefresh = false, silent = false) => {
    if (!isAuthorized) {
      hasLoadedNotifsOnceRef.current = false;
      silentSyncFailedRef.current = false;
      setItems([]);
      setNextNotifsUrl(null);
      setHasMoreNotifs(false);
      setNotifsLoadMoreErr(null);
      setLoadError(null);
      return;
    }
    const generation = ++messageListRequest.current;
    if (!silent) {
      setLoadingMorePms(false);
      setLoadingMoreNotifs(false);
      setNotifsLoadMoreErr(null);
      setLoading(true);
      setLoadError(null);
      setLoadErrorChallenge429(false);
      setRetryAt(0);
      loadErrorWaitingVerifyRef.current = false;
    }
    try {
      const page = await fetchNotificationsPage(null, forceRefresh);
      if (generation !== messageListRequest.current) return;
      hasLoadedNotifsOnceRef.current = true;
      silentSyncFailedRef.current = false;
      if (silent) {
        setItems((prev) => {
          if (prev.length === 0) return page.items;
          const freshIds = new Set(page.items.map((x) => x.id));
          return [...page.items, ...prev.filter((x) => !freshIds.has(x.id))];
        });
        if (page.nextPageUrl) {
          setNextNotifsUrl((prev) => prev ?? page.nextPageUrl);
          setHasMoreNotifs(true);
        }
      } else {
        setItems(page.items);
        setNextNotifsUrl(page.nextPageUrl);
        setHasMoreNotifs(Boolean(page.nextPageUrl));
      }
    } catch (err: any) {
      if (generation !== messageListRequest.current) return;
      if (silent) {
        silentSyncFailedRef.current = true;
      } else {
        loadErrorWaitingVerifyRef.current = err instanceof SiteError && err.retryReadAfterVerification;
        setLoadErrorChallenge429(err instanceof SiteError && err.isChallenge429);
        setRetryAt(serverRetryDeadline(err));
        setLoadError(err?.message || "通知加载失败，请重试");
      }
    } finally {
      if (!silent && generation === messageListRequest.current) setLoading(false);
    }
  };

  const loadMoreNotifications = async () => {
    const cursorUrl = nextNotifsUrl;
    if (!isAuthorized || loadingMoreNotifs || !hasMoreNotifs || !cursorUrl) return;
    const generation = messageListRequest.current;
    setLoadingMoreNotifs(true);
    setNotifsLoadMoreErr(null);
    try {
      const page = await fetchNotificationsPage(cursorUrl, true);
      if (generation !== messageListRequest.current) return;
      const existingIds = new Set(items.map((x) => x.id));
      const newlyAdded = page.items.filter((x) => !existingIds.has(x.id));
      setItems((prev) => {
        const seen = new Set(prev.map((x) => x.id));
        return [...prev, ...page.items.filter((x) => !seen.has(x.id))];
      });
      const resolvedNext = page.nextPageUrl && page.nextPageUrl !== cursorUrl ? page.nextPageUrl : null;
      setNextNotifsUrl(resolvedNext);
      setHasMoreNotifs(Boolean(resolvedNext) && newlyAdded.length > 0);
    } catch (err: any) {
      if (generation !== messageListRequest.current) return;
      setNotifsLoadMoreErr(err?.message || "加载更早通知失败，请重试");
    } finally {
      if (generation === messageListRequest.current) setLoadingMoreNotifs(false);
    }
  };

  const selectMailbox = (box: PrivateMailbox) => {
    if (box === pmBox) return;
    setPmBox(box);
    setPmActionNotice(null);
    msgScrollRef.current?.scrollTo?.({ top: 0 });
  };

  const loadPms = async (box: PrivateMailbox = pmBox) => {
    if (!isAuthorized || !currentUser?.username) return;
    const generation = ++messageListRequest.current;
    setLoadingMorePms(false);
    setLoadingMoreNotifs(false);
    setLoading(true);
    setLoadError(null);
    setLoadErrorChallenge429(false);
    setRetryAt(0);
    setPmLoadMoreErr(null);
    loadErrorWaitingVerifyRef.current = false;
    try {
      const list = await fetchPrivateMessages(currentUser.username, box, 0);
      if (generation !== messageListRequest.current) return;
      setPmList(list);
      setPmPage(0);
      setPmHasMore(list.length >= 25);
    } catch (err: any) {
      if (generation !== messageListRequest.current) return;
      loadErrorWaitingVerifyRef.current = err instanceof SiteError && err.retryReadAfterVerification;
      setLoadErrorChallenge429(err instanceof SiteError && err.isChallenge429);
      setRetryAt(serverRetryDeadline(err));
      setLoadError(err?.message || "私信加载失败，请重试");
    } finally {
      if (generation === messageListRequest.current) setLoading(false);
    }
  };

  const loadMorePms = async () => {
    if (!isAuthorized || !currentUser?.username || loadingMorePms || !pmHasMore) return;
    const nextPage = pmPage + 1;
    const generation = messageListRequest.current;
    setLoadingMorePms(true);
    setPmLoadMoreErr(null);
    try {
      const more = await fetchPrivateMessages(currentUser.username, pmBox, nextPage);
      if (generation !== messageListRequest.current) return;
      setPmList((prev) => {
        const seen = new Set(prev.map((x) => x.id));
        return [...prev, ...more.filter((x) => !seen.has(x.id))];
      });
      setPmPage(nextPage);
      setPmHasMore(more.length >= 25);
    } catch (err: any) {
      if (generation !== messageListRequest.current) return;
      setPmLoadMoreErr(err?.message || "加载更多私信失败，请重试");
    } finally {
      if (generation === messageListRequest.current) setLoadingMorePms(false);
    }
  };

  useEffect(() => {
    if (!pmEmojiOpen || pmCustomEmojis.length > 0) return;
    let alive = true;
    fetchSiteCustomEmojis()
      .then((list) => {
        if (alive) setPmCustomEmojis(list);
      })
      .catch(() => {});
    return () => {
      alive = false;
    };
  }, [pmEmojiOpen, pmCustomEmojis.length]);

  useEffect(() => {
    if (!pmLinkOpen || pmLinkMode !== "TOPIC") return;
    const q = pmTopicQuery.trim();
    let cancelled = false;
    if (!q) {
      setPmTopicHits([]);
      if (pmRecentTopics.length === 0) {
        setPmTopicLoading(true);
        fetchRecentTopicsForLinkPicker(15)
          .then((list) => {
            if (!cancelled) setPmRecentTopics(list);
          })
          .catch(() => {
            if (!cancelled) setPmRecentTopics([]);
          })
          .finally(() => {
            if (!cancelled) setPmTopicLoading(false);
          });
      }
      return () => {
        cancelled = true;
      };
    }
    if (!isValidSearchQuery(q)) {
      setPmTopicHits([]);
      return;
    }
    const timer = setTimeout(() => {
      setPmTopicLoading(true);
      searchTopicsForLinkPicker(q)
        .then((list) => {
          if (!cancelled) setPmTopicHits(list);
        })
        .catch(() => {
          if (!cancelled) setPmTopicHits([]);
        })
        .finally(() => {
          if (!cancelled) setPmTopicLoading(false);
        });
    }, 240);
    return () => {
      cancelled = true;
      clearTimeout(timer);
    };
  }, [pmLinkOpen, pmLinkMode, pmTopicQuery, pmRecentTopics.length]);

  const pmPreviewHtml = useMemo(() => {
    if (!pmPreviewMode || !pmBody.trim()) return "";
    return prepareCookedHtml(renderDiscourseMarkdownPreview(pmBody));
  }, [pmPreviewMode, pmBody]);

  useEffect(() => {
    if (!pmPreviewMode || !pmPreviewHtml) return;
    const cleanupImgs = observeCookedForumImages(pmPreviewRef.current);
    const cleanupRich = observeCookedRichContent(pmPreviewRef.current);
    return () => {
      cleanupImgs();
      cleanupRich();
    };
  }, [pmPreviewMode, pmPreviewHtml]);

  const hasUnsavedPmContent =
    subTab === "COMPOSE_PM" &&
    Boolean(pmRecipient.trim() || pmTitle.trim() || pmBody.trim());

  const guardPmExit = (action: () => void) => {
    if (pmSending || pmUploading) return;
    if (hasUnsavedPmContent) {
      setPmPendingExitAction(() => action);
    } else {
      action();
    }
  };

  const wrapPmSelection = (before: string, after = "", placeholder = "") => {
    const el = pmTextareaRef.current;
    const cur = pmBodyRef.current;
    if (!el) {
      const next = `${cur}${before}${placeholder}${after}`;
      pmBodyRef.current = next;
      setPmBody(next);
      return;
    }
    const start = el.selectionStart ?? cur.length;
    const end = el.selectionEnd ?? cur.length;
    const selected = cur.slice(start, end) || placeholder;
    const next = `${cur.slice(0, start)}${before}${selected}${after}${cur.slice(end)}`;
    pmBodyRef.current = next;
    setPmBody(next);
    requestAnimationFrame(() => {
      el.focus();
      const cursor = start + before.length + selected.length;
      el.setSelectionRange(cursor, cursor);
    });
  };

  const [pmActionNotice, setPmActionNotice] = useState<string | null>(null);

  useEffect(() => {
    if (!pmActionNotice) return;
    const timer = setTimeout(() => setPmActionNotice(null), 2200);
    return () => clearTimeout(timer);
  }, [pmActionNotice]);

  const messageRecoveryAction = forumRecoveryAction(loadError);
  const msgWait = useServerWait(loadError ? retryAt : 0);
  const showMessageVerifyEscape =
    Boolean(onTriggerVerify) &&
    shouldOfferManualVerifyEscape({
      message: loadError,
      isChallenge429: loadErrorChallenge429,
      retrySecs: msgWait.seconds,
      retryAt,
    });

  useEffect(() => {
    if (!lastVerifiedAtMs || lastVerifiedAtMs === lastHandledVerifyAtRef.current) return;
    lastHandledVerifyAtRef.current = lastVerifiedAtMs;
    if (!loadErrorWaitingVerifyRef.current || loading) return;
    loadErrorWaitingVerifyRef.current = false;
    if (subTab === "PM") void loadPms(pmBox);
    else if (subTab === "NOTIFICATIONS") void loadNotifications(true);
  }, [lastVerifiedAtMs, loading, subTab, pmBox]);

  const lastHandledNotifNonceRef = useRef(notifRefreshNonce);
  const unreadCountLatestRef = useRef(unreadCount);
  unreadCountLatestRef.current = unreadCount;
  const visibleUnreadCount = useMemo(
    () => items.reduce((acc, item) => acc + (item.read || isPrivateNotice(item) ? 0 : 1), 0),
    [items]
  );

  useEffect(() => {
    if (subTab === "COMPOSE_PM" && isAuthorized) return;
    const resume = pmResume.current;
    pmResume.current = null;
    if (subTab === "PM") {
      if (isAuthorized && resume && resume.owner === currentUser?.username &&
          resume.box === pmBox && resume.nonce === pmRefreshNonce) {
        msgScrollRef.current?.scrollTo?.({ top: resume.top });
        return;
      }
      void loadPms(pmBox);
    } else if (subTab === "NOTIFICATIONS") {
      const pendingNonce = notifRefreshNonce !== lastHandledNotifNonceRef.current;
      if (pendingNonce) lastHandledNotifNonceRef.current = notifRefreshNonce;
      const cachedUnread = getShortCachedUnreadCount();
      const cacheMissingUnread =
        unreadCountLatestRef.current > 0 &&
        (cachedUnread === null || cachedUnread < unreadCountLatestRef.current);
      const shouldForceFresh = pendingNonce || cacheMissingUnread;
      if (shouldForceFresh) {
        lastAutoSyncForUnreadRef.current = {
          unread: unreadCountLatestRef.current,
          nonce: notifRefreshNonce,
        };
      }
      void loadNotifications(shouldForceFresh);
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [isAuthorized, subTab, pmBox, currentUser?.username, pmRefreshNonce]);

  useEffect(() => {
    if (notifRefreshNonce === lastHandledNotifNonceRef.current) return;
    if (!isAuthorized || subTab !== "NOTIFICATIONS") return;
    lastHandledNotifNonceRef.current = notifRefreshNonce;
    lastAutoSyncForUnreadRef.current = { unread: unreadCountLatestRef.current, nonce: notifRefreshNonce };
    // A background list reconciliation may already have fetched the new rows.
    void loadNotifications(getShortCachedUnreadCount() !== unreadCountLatestRef.current, hasLoadedNotifsOnceRef.current && items.length > 0);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [notifRefreshNonce, isAuthorized, subTab]);

  // Self-heal when global unread badge exceeds visible unread items (e.g. boot session sync,
  // same-count 1->1 replacement, or unread arriving while MessagesView stayed mounted).
  useEffect(() => {
    if (!isAuthorized || subTab !== "NOTIFICATIONS" || loading || loadError) return;
    if (!hasLoadedNotifsOnceRef.current) return;
    if (unreadCount <= visibleUnreadCount) return;
    const last = lastAutoSyncForUnreadRef.current;
    if (last.unread === unreadCount && last.nonce === notifRefreshNonce) return;
    lastAutoSyncForUnreadRef.current = { unread: unreadCount, nonce: notifRefreshNonce };
    invalidateNotificationShortCache();
    void loadNotifications(true, items.length > 0);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [isAuthorized, subTab, loading, loadError, unreadCount, visibleUnreadCount, notifRefreshNonce]);

  const lastHandledTabActivateRef = useRef(tabActivateNonce);
  useEffect(() => {
    if (tabActivateNonce === lastHandledTabActivateRef.current) return;
    lastHandledTabActivateRef.current = tabActivateNonce;
    if (!isAuthorized || subTab !== "NOTIFICATIONS" || loading) return;
    if (unreadCount > visibleUnreadCount || silentSyncFailedRef.current) {
      lastAutoSyncForUnreadRef.current = { unread: unreadCount, nonce: notifRefreshNonce };
      silentSyncFailedRef.current = false;
      invalidateNotificationShortCache();
      void loadNotifications(true, items.length > 0);
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [tabActivateNonce, isAuthorized, subTab, loading, unreadCount, visibleUnreadCount, notifRefreshNonce]);

  const lastHandledManualRefreshRef = useRef(manualRefreshNonce);
  useEffect(() => {
    if (manualRefreshNonce === lastHandledManualRefreshRef.current) return;
    lastHandledManualRefreshRef.current = manualRefreshNonce;
    if (!isAuthorized) return;
    if (subTab === "PM") {
      void loadPms(pmBox);
    } else if (subTab === "NOTIFICATIONS") {
      void loadNotifications(true);
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [manualRefreshNonce, isAuthorized, subTab, pmBox]);

  useEffect(() => {
    onRefreshStateChange?.({ loading, failed: Boolean(loadError) });
  }, [loading, loadError, onRefreshStateChange]);

  const filteredItems = items.map(n => !n.read && hasLocalNotificationRead(n.id) ? { ...n, read: true } : n).filter((n) => {
    if (catFilter === "ALL") return true;
    if (catFilter === "UNREAD") return !n.read && !isPrivateNotice(n);
    return classifyNotificationCategory(n) === catFilter;
  });

  const [scrolled, setScrolled] = useState(false);
  const unreadIndex = subTab === "PM"
    ? pmList.findIndex(isPrivateThreadUnread)
    : filteredItems.findIndex((n) => !n.read);
  const jumpToLatest = useCallback(() => {
    const root = msgScrollRef.current;
    if (!root) return;
    const unread = root.querySelector<HTMLElement>("[data-msg-latest-unread]");
    // Only scroll this pane. The adjacent reader and any draft keep their positions.
    root.scrollTop = unread
      ? Math.max(0, root.scrollTop + unread.getBoundingClientRect().top - root.getBoundingClientRect().top)
      : 0;
  }, []);
  const lastJump = useRef(jumpNonce);
  const pendingJump = useRef<string | null>(null);
  useLayoutEffect(() => {
    const list = [subTab, catFilter, pmBox, currentUser?.username].join("/");
    if (lastJump.current !== jumpNonce) {
      lastJump.current = jumpNonce;
      pendingJump.current = list;
    }
    if (pendingJump.current !== list || !isAuthorized || subTab === "COMPOSE_PM" || subTab === "CHAT" || loadError) {
      pendingJump.current = null;
    } else if (!loading) {
      pendingJump.current = null;
      jumpToLatest();
    }
  }, [jumpNonce, isAuthorized, subTab, catFilter, pmBox, currentUser?.username, loading, loadError, jumpToLatest]);

  const msgSelectedInList =
    selectedTopicId !== null &&
    subTab !== "COMPOSE_PM" && subTab !== "CHAT" &&
    (subTab === "PM"
      ? pmList.some((pm) => pm.id === selectedTopicId)
      : filteredItems.some((n) => n.topicId === selectedTopicId));

  useEffect(() => {
    const root = msgScrollRef.current;
    if (!root || !selectedTopicId || !msgSelectedInList || loading) {
      setMsgOffscreenDir(null);
      return;
    }
    const targetEl = root.querySelector<HTMLElement>(`[data-msg-topic-id="${selectedTopicId}"]`);
    if (!targetEl) {
      setMsgOffscreenDir(null);
      return;
    }
    const observer = new IntersectionObserver(
      (entries) => {
        const entry = entries[0];
        if (!entry) return;
        if (entry.isIntersecting) {
          setMsgOffscreenDir(null);
        } else {
          const rootTop = entry.rootBounds?.top ?? root.getBoundingClientRect().top;
          setMsgOffscreenDir(entry.boundingClientRect.top < rootTop ? "above" : "below");
        }
      },
      { root, threshold: 0.15 }
    );
    observer.observe(targetEl);
    return () => observer.disconnect();
  }, [selectedTopicId, msgSelectedInList, loading, subTab, catFilter, pmBox, pmList.length, filteredItems.length]);

  const centeredTrackStyle = centeredFeedMaxWidthPx
    ? { maxWidth: `${centeredFeedMaxWidthPx}px` }
    : undefined;

  return (
    <div
      data-reader-collapsed={readerCollapsed ? "true" : "false"}
      className="lindo-pane-divider-r relative flex h-full w-full flex-col"
      style={{
        backgroundColor: "var(--feed-surface)",
        ...(centeredFeedMaxWidthPx ? { ["--centered-track-max" as string]: `${centeredFeedMaxWidthPx}px` } : {}),
      }}
    >
      <div
        onMouseDown={handleTitlebarMouseDown}
        className="lindo-hairline-b shrink-0"
      >
        <div className="lindo-feed-centered-track px-4 pt-3 pb-0" style={centeredTrackStyle}>
        <div
          className={`lindo-feed-topbar-row flex h-9 items-center justify-between${
            winCaptionInset ? " lindo-win-top-edge" : ""
          }`}
        >
          <h2
            className="text-[19px] font-bold tracking-tight"
            style={{ color: "var(--ink-primary)" }}
          >
            {isAuthorized && subTab === "PM" && pmBox === "archive" ? "已归档" : "消息"}
          </h2>
          {isAuthorized && subTab !== "COMPOSE_PM" && subTab !== "CHAT" && !loading && !loadError && (scrolled || unreadIndex > 0) && (
            <button
              type="button"
              onClick={jumpToLatest}
              className="lindo-no-drag lindo-interactive ml-2 mr-auto whitespace-nowrap rounded-lg px-2 py-1 text-[12px]"
              style={{ color: "var(--ink-secondary)" }}
            >
              {unreadIndex >= 0 ? "最新未读" : "回到顶部"}
            </button>
          )}
          <div className="lindo-no-drag flex items-center gap-1">
            {!isAuthorized ? (
              <button
                type="button"
                onClick={onOpenAuth}
                className="lindo-interactive rounded-lg px-2.5 py-1 text-[13.5px] font-semibold"
                style={{ color: "var(--active-chip-text)" }}
              >
                登录
              </button>
            ) : chat ? (
              <>
                <button
                  type="button"
                  onClick={chat.onWeb}
                  className="lindo-interactive flex h-8 items-center gap-1.5 rounded-lg px-2 text-[12px]"
                  style={{ color: "var(--ink-secondary)" }}
                >
                  网页版聊天<LinDoIcons.ExternalLink size={14} />
                </button>
                {chat.onRefresh && (
                  <button
                    type="button"
                    onClick={chat.onRefresh}
                    title="刷新聊天"
                    aria-label="刷新聊天"
                    className="lindo-interactive flex h-7 w-7 items-center justify-center rounded-full"
                    style={{ color: "var(--ink-secondary)" }}
                  >
                    <SmoothRefreshIcon spinning={Boolean(chat.loading)} failed={Boolean(chat.failed)} size={15} />
                  </button>
                )}
              </>
            ) : subTab === "NOTIFICATIONS" ? (
              <>
                <button
                  type="button"
                  onClick={async () => {
                    try {
                      await markAllNotificationsRead();
                      setItems((prev) => prev.map((x) => ({ ...x, read: true })));
                      onUnreadCleared?.();
                    } catch (err) {
                      setPmActionNotice(err instanceof Error ? err.message : "未能将通知标为已读");
                    }
                  }}
                  title="全部标为已读"
                  className="lindo-interactive flex items-center gap-1 rounded-lg px-2 py-1 text-[12px] font-medium"
                  style={{ color: "var(--ink-secondary)" }}
                >
                  <LinDoIcons.Check size={14} />
                  <span>全部标为已读</span>
                </button>
                <button
                  type="button"
                  onClick={() => {
                    markManualRetryIntent();
                    void loadNotifications(true);
                  }}
                  title="刷新通知"
                  className="lindo-interactive flex h-7 w-7 items-center justify-center rounded-full"
                  style={{ color: "var(--ink-secondary)" }}
                >
                  <SmoothRefreshIcon spinning={loading} failed={Boolean(loadError)} size={15} />
                </button>
              </>
            ) : (
              <button
                type="button"
                onClick={() => {
                  const switchSub = () => {
                    setPmAttempted(false);
                    setPmFeedback(null);
                    setPmPreviewMode(false);
                    setPmEmojiOpen(false);
                    if (subTab === "PM" && currentUser?.username && !loading && !loadError) {
                      pmResume.current = {
                        owner: currentUser.username, box: pmBox, nonce: pmRefreshNonce,
                        top: msgScrollRef.current?.scrollTop ?? 0,
                      };
                    }
                    setSubTab(subTab === "COMPOSE_PM" ? "PM" : "COMPOSE_PM");
                  };
                  if (subTab === "COMPOSE_PM") guardPmExit(switchSub);
                  else switchSub();
                }}
                title={subTab === "COMPOSE_PM" ? "返回私信箱" : "写私信"}
                aria-label={subTab === "COMPOSE_PM" ? "返回私信箱" : "写私信"}
                className="lindo-interactive flex h-8 w-8 items-center justify-center rounded-full"
                style={{ color: "var(--active-chip-text)" }}
              >
                {subTab === "COMPOSE_PM" ? <LinDoIcons.ArrowLeft size={19} /> : <LinDoIcons.Edit size={18} />}
              </button>
            )}
            {onToggleReaderCollapse && (() => {
              const isNonMacPlatform =
                (typeof document !== "undefined" &&
                  (document.documentElement.dataset.platform === "windows" ||
                    document.documentElement.dataset.platform === "linux")) ||
                (typeof document !== "undefined" &&
                  document.documentElement.dataset.platform !== "macos" &&
                  typeof navigator !== "undefined" &&
                  `${navigator.platform || ""} ${navigator.userAgent || ""}`
                    .toLowerCase()
                    .match(/win|linux/) !== null);
              const modKey = isNonMacPlatform ? "Ctrl+" : "⌘";
              return (
              <button
                type="button"
                onClick={onToggleReaderCollapse}
                title={readerCollapsed ? `展开右侧阅读栏 (${modKey}←)` : `收起右侧阅读栏，居中浏览 (${modKey}→)`}
                aria-label={readerCollapsed ? "展开右侧阅读栏" : "收起右侧阅读栏"}
                aria-pressed={readerCollapsed}
                className="lindo-interactive flex h-7 w-7 items-center justify-center rounded-full"
                style={{ color: "var(--ink-secondary)" }}
              >
                <PanelRightToggleIcon collapsed={readerCollapsed} size={16} />
              </button>
              );
            })()}
          </div>
        </div>

        {isAuthorized && (
          <div className="lindo-no-drag mt-2 flex select-none items-center gap-5 text-[13.5px]">
            {([
              { key: "NOTIFICATIONS", label: "通知", count: unreadCount },
              { key: "PM", label: "私信", count: pmUnreadCount },
              { key: "CHAT", label: "聊天", count: chatUnreadCount || (chatUnread ? 1 : 0) },
            ] as const).map((t) => {
              const active =
                t.key === "PM" ? subTab === "PM" || subTab === "COMPOSE_PM" : subTab === t.key;
              return (
                <button
                  key={t.key}
                  type="button"
                  aria-pressed={active}
                  onClick={() => {
                    const go = () => {
                      if (t.key === "CHAT") onOpenChat();
                      else {
                        chat?.onLeave();
                        setSubTab(t.key);
                      }
                    };
                    if (subTab === "COMPOSE_PM") guardPmExit(go);
                    else go();
                  }}
                  className="relative pb-2 transition-colors cursor-pointer"
                  style={{
                    color: active ? "var(--ink-primary)" : "var(--ink-secondary)",
                    fontWeight: active ? 600 : 400,
                  }}
                >
                  <span className="inline-flex items-center">
                    <span className="lindo-tab-label" data-label={t.label}>
                      <span>{t.label}</span>
                    </span>
                    {t.count > 0 && (
                      <span
                        role="img"
                        aria-label={`有未读${t.label}`}
                        title={`${t.count} 条未读${t.label}`}
                        data-count={t.count > 99 ? "99+" : String(t.count)}
                        className="lindo-chat-tab-badge"
                      />
                    )}
                  </span>
                  {active && (
                    <span
                      className="absolute inset-x-0.5 bottom-0 h-[2.5px] rounded-full"
                      style={{ backgroundColor: "var(--tab-indicator)" }}
                    />
                  )}
                </button>
              );
            })}
          </div>
        )}
        </div>
      </div>

      {/* 通知筛选胶囊条：no-scrollbar 彻底消灭水平黑色滚动槽！ */}
      {isAuthorized && subTab === "NOTIFICATIONS" && (
        <div className="lindo-hairline-b shrink-0">
        <div className="lindo-feed-centered-track no-scrollbar flex items-center gap-1.5 overflow-x-auto px-3.5 py-2" style={centeredTrackStyle}>
          {[
            { key: "ALL", label: "全部" },
            { key: "UNREAD", label: "未读" },
            { key: "REPLY", label: "回复" },
            { key: "REACTION", label: "表态" },
            { key: "MENTION", label: "提及" },
            { key: "SYSTEM", label: "系统" },
          ].map((f) => {
            const selected = catFilter === f.key;
            return (
              <button
                key={f.key}
                type="button"
                onClick={() => {
                  setCatFilter(f.key as any);
                  if (
                    f.key === "UNREAD" &&
                    isAuthorized &&
                    !loading &&
                    (unreadCount > visibleUnreadCount || silentSyncFailedRef.current)
                  ) {
                    lastAutoSyncForUnreadRef.current = { unread: unreadCount, nonce: notifRefreshNonce };
                    silentSyncFailedRef.current = false;
                    invalidateNotificationShortCache();
                    void loadNotifications(true, items.length > 0);
                  }
                }}
                className="shrink-0 rounded-full px-3 py-1 text-[12px] font-medium transition-colors cursor-pointer"
                style={{
                  backgroundColor: selected ? "var(--active-chip-bg)" : "var(--subtle-surface)",
                  color: selected ? "var(--active-chip-text)" : "var(--ink-secondary)",
                }}
              >
                {f.label}
              </button>
            );
          })}
        </div>
        </div>
      )}

      {/* 私信箱切换 */}
      {isAuthorized && subTab === "PM" && (
        <div className="lindo-hairline-b shrink-0">
          <div className="lindo-feed-centered-track flex items-center gap-2 px-3.5 py-1.5" style={centeredTrackStyle}>
            <div className="no-scrollbar flex min-w-0 flex-1 items-center gap-1.5 overflow-x-auto">
              {([
                { key: "inbox", label: "收件箱" },
                { key: "sent", label: "已发送" },
                { key: "new", label: "新消息" },
                { key: "unread", label: "未读" },
              ] as const).map((b) => {
                const selected = pmBox === b.key;
                return (
                  <button
                    key={b.key}
                    type="button"
                    aria-pressed={selected}
                    onClick={() => selectMailbox(b.key)}
                    className="shrink-0 rounded-full px-2.5 py-1 text-[12px] font-medium transition-colors cursor-pointer"
                    style={{
                      backgroundColor: selected ? "var(--active-chip-bg)" : "var(--subtle-surface)",
                      color: selected ? "var(--active-chip-text)" : "var(--ink-secondary)",
                    }}
                  >
                    {b.label}
                  </button>
                );
              })}
            </div>
            <button
              type="button"
              aria-label="已归档"
              title="已归档"
              aria-pressed={pmBox === "archive"}
              onClick={() => selectMailbox("archive")}
              className="lindo-interactive flex h-8 w-8 shrink-0 items-center justify-center rounded-full"
              style={{
                backgroundColor: pmBox === "archive" ? "var(--active-chip-bg)" : undefined,
                color: pmBox === "archive" ? "var(--active-chip-text)" : "var(--ink-secondary)",
              }}
            >
              <LinDoIcons.Archive size={18} />
            </button>
          </div>
        </div>
      )}

      {!isAuthorized ? (
        <div className="flex flex-1 flex-col items-center justify-center px-6 text-center">
          <div
            className="mb-3 flex h-11 w-11 items-center justify-center rounded-full"
            style={{ backgroundColor: "var(--subtle-surface)", color: "var(--ink-secondary)" }}
          >
            <LinDoIcons.Lock size={20} />
          </div>
          <p className="text-[13.5px]" style={{ color: "var(--ink-secondary)" }}>
            登录后查看社区通知与站内私信
          </p>
          <button
            type="button"
            onClick={onOpenAuth}
            className="mt-3.5 rounded-full px-5 py-1.5 text-[13px] font-semibold cursor-pointer"
            style={{
              backgroundColor: "var(--publish-btn-bg)",
              color: "var(--publish-btn-fg)",
            }}
          >
            去登录
          </button>
        </div>
      ) : chat ? chat.list : (
        <div
          ref={msgScrollRef}
          className={
            subTab === "COMPOSE_PM"
              ? "lindo-scroll flex flex-1 min-h-0 flex-col"
              : "lindo-scroll flex-1 min-h-0"
          }
          onScroll={(event) => setScrolled(event.currentTarget.scrollTop > 0)}
        >
          <div
            className={
              subTab === "COMPOSE_PM"
                ? "lindo-feed-centered-track flex flex-1 min-h-0 flex-col"
                : "lindo-feed-centered-track"
            }
            style={centeredTrackStyle}
          >
          {subTab === "COMPOSE_PM" ? (() => {
            const isNonMacPmPlatform =
              (typeof document !== "undefined" &&
                (document.documentElement.dataset.platform === "windows" ||
                  document.documentElement.dataset.platform === "linux")) ||
              (typeof document !== "undefined" &&
                document.documentElement.dataset.platform !== "macos" &&
                typeof navigator !== "undefined" &&
                `${navigator.platform || ""} ${navigator.userAgent || ""}`
                  .toLowerCase()
                  .match(/win|linux/) !== null);
            const pmModKey = isNonMacPmPlatform ? "Ctrl + " : "⌘ + ";
            const submitPm = async () => {
              if (pmSending || pmUploading) return;
              if (!pmRecipient.trim() || !pmTitle.trim() || !pmBody.trim()) {
                setPmAttempted(true);
                return;
              }
              setPmSending(true);
              setPmFeedback(null);
              try {
                const tid = await sendPrivateMessage({
                  recipients: pmRecipient,
                  title: pmTitle,
                  raw: pmBody,
                });
                setPmRecipient("");
                setPmTitle("");
                setPmBody("");
                pmResume.current = null;
                setSubTab("PM");
                if (tid > 0) onOpenNotificationTopic(tid, pmTitle, 1);
                else setPmActionNotice("私信已提交审核");
              } catch (err: any) {
                setPmFeedback(err?.message || "发送失败，内容已保留");
              } finally {
                setPmSending(false);
              }
            };
            return (
            <div
              data-testid="pm-compose-container"
              className="flex flex-1 min-h-0 flex-col gap-2.5 px-4 pt-3 pb-3.5"
            >
              <div className="shrink-0 space-y-2">
                <div className="text-[14px] font-bold" style={{ color: "var(--ink-primary)" }}>
                  站内私信
                </div>
                <div
                  className="flex items-center gap-2 py-1.5"
                  style={{
                    borderBottom:
                      pmAttempted && !pmRecipient.trim()
                        ? "0.5px solid var(--error-border)"
                        : "0.5px solid var(--hairline)",
                  }}
                >
                  <input
                    type="text"
                    value={pmRecipient}
                    onChange={(e) => setPmRecipient(e.target.value)}
                    placeholder="接收人（用户名，多人用逗号分隔）"
                    className="min-w-0 flex-1 bg-transparent text-[13.5px] outline-none"
                    style={{ color: "var(--ink-primary)" }}
                  />
                  {pmAttempted && !pmRecipient.trim() && (
                    <span className="shrink-0 text-[11.5px] font-medium" style={{ color: "var(--error-fg)" }}>
                      必填
                    </span>
                  )}
                </div>

                <div
                  className="flex items-center gap-2 py-1.5"
                  style={{
                    borderBottom:
                      pmAttempted && !pmTitle.trim()
                        ? "0.5px solid var(--error-border)"
                        : "0.5px solid var(--hairline)",
                  }}
                >
                  <input
                    type="text"
                    value={pmTitle}
                    onChange={(e) => setPmTitle(e.target.value)}
                    placeholder="私信主题"
                    className="min-w-0 flex-1 bg-transparent text-[14px] font-semibold outline-none"
                    style={{ color: "var(--ink-primary)" }}
                  />
                  {pmAttempted && !pmTitle.trim() && (
                    <span className="shrink-0 text-[11.5px] font-medium" style={{ color: "var(--error-fg)" }}>
                      必填
                    </span>
                  )}
                </div>

                {/* PM Markdown 工具栏 + 表情选择 + 编辑/预览切换 (`P1-7`)：单行紧凑排布，窄屏自动折行 */}
                <div className="flex min-w-0 flex-wrap items-center gap-x-1 gap-y-1 pt-0.5">
                  <div role="group" aria-label="插入内容" className="inline-flex min-w-0 items-center gap-0.5">
                    <input ref={pmImageInputRef} aria-label="选择图片文件" type="file" className="hidden"
                      accept="image/*,.heic,.heif" multiple onChange={pickPmFiles} />
                    <input ref={pmFileInputRef} aria-label="选择附件文件" type="file" className="hidden"
                      multiple onChange={pickPmFiles} />
                    <button type="button" title="上传图片" aria-label="上传图片" disabled={pmSending || pmUploading}
                      className="lindo-interactive flex h-8 w-8 shrink-0 items-center justify-center rounded-md"
                      style={{ color: "var(--ink-secondary)" }} onClick={() => pmImageInputRef.current?.click()}>
                      <LinDoIcons.Image size={16} />
                    </button>
                    <button type="button" title="上传附件" aria-label="上传附件" disabled={pmSending || pmUploading}
                      className="lindo-interactive flex h-8 w-8 shrink-0 items-center justify-center rounded-md"
                      style={{ color: "var(--ink-secondary)" }} onClick={() => pmFileInputRef.current?.click()}>
                      <LinDoIcons.FileUpload size={16} />
                    </button>
                    <button
                      type="button"
                      title="插入表情"
                      onClick={() => setPmEmojiOpen((v) => !v)}
                      className="lindo-interactive flex h-8 w-8 shrink-0 items-center justify-center rounded-md"
                      style={{
                        color: pmEmojiOpen ? "var(--brand-gold)" : "var(--ink-secondary)",
                      }}
                    >
                      <LinDoIcons.Smile size={16} />
                    </button>
                    <button
                      type="button"
                      title="引用社区帖子或插入链接"
                      onClick={() => {
                        setPmPreviewMode(false);
                        setPmEmojiOpen(false);
                        if (pmLinkOpen && pmLinkMode !== "FEATURE") {
                          setPmLinkOpen(false);
                        } else {
                          setPmLinkMode("TOPIC");
                          setPmLinkOpen(true);
                        }
                      }}
                      className="lindo-interactive flex h-8 w-8 shrink-0 items-center justify-center rounded-md"
                      style={{ color: pmLinkOpen && pmLinkMode !== "FEATURE" ? "var(--brand-gold)" : "var(--ink-secondary)" }}
                    >
                      <LinDoIcons.Link size={16} />
                    </button>
                    <button type="button" title="插入功能链接" aria-label="插入功能链接"
                      className="lindo-interactive flex h-8 w-8 shrink-0 items-center justify-center rounded-md"
                      style={{color:pmLinkOpen && pmLinkMode==="FEATURE"?"var(--brand-gold)":"var(--ink-secondary)"}}
                      onClick={() => {
                        setPmPreviewMode(false);
                        setPmEmojiOpen(false);
                        setPmLinkOpen(!pmLinkOpen || pmLinkMode !== "FEATURE");
                        setPmLinkMode("FEATURE");
                      }}>
                      <LinDoIcons.AppsGrid size={16}/>
                    </button>
                  </div>
                  <span
                    aria-hidden="true"
                    className="mx-0.5 h-4 w-[1px] shrink-0"
                    style={{ backgroundColor: "var(--hairline)" }}
                  />
                  <div role="group" aria-label="设置格式" className="inline-flex min-w-0 items-center gap-0.5">
                    <button
                      type="button"
                      title="粗体"
                      onClick={() => {
                        setPmPreviewMode(false);
                        wrapPmSelection("**", "**", "粗体文字");
                      }}
                      className="lindo-interactive flex h-8 w-8 shrink-0 items-center justify-center rounded-md"
                      style={{ color: "var(--ink-secondary)" }}
                    >
                      <LinDoIcons.Bold size={16} />
                    </button>
                    <button
                      type="button"
                      title="斜体"
                      onClick={() => {
                        setPmPreviewMode(false);
                        wrapPmSelection("*", "*", "斜体文字");
                      }}
                      className="lindo-interactive flex h-8 w-8 shrink-0 items-center justify-center rounded-md"
                      style={{ color: "var(--ink-secondary)" }}
                    >
                      <LinDoIcons.Italic size={16} />
                    </button>
                    <button
                      type="button"
                      title="引用"
                      onClick={() => {
                        setPmPreviewMode(false);
                        wrapPmSelection("\n> ", "", "引用内容");
                      }}
                      className="lindo-interactive flex h-8 w-8 shrink-0 items-center justify-center rounded-md"
                      style={{ color: "var(--ink-secondary)" }}
                    >
                      <LinDoIcons.Quote size={16} />
                    </button>
                    <button
                      type="button"
                      title="代码"
                      onClick={() => {
                        setPmPreviewMode(false);
                        wrapPmSelection("`", "`", "代码");
                      }}
                      className="lindo-interactive flex h-8 w-8 shrink-0 items-center justify-center rounded-md"
                      style={{ color: "var(--ink-secondary)" }}
                    >
                      <LinDoIcons.Code size={16} />
                    </button>
                  </div>

                  <div
                    className="ml-auto flex shrink-0 items-center rounded-md p-0.5 text-[11.5px]"
                    style={{
                      backgroundColor: "var(--subtle-surface)",
                      border: "0.5px solid var(--hairline)",
                    }}
                  >
                    <button
                      type="button"
                      onClick={() => setPmPreviewMode(false)}
                      className="rounded px-2 py-0.5 font-medium cursor-pointer"
                      style={{
                        backgroundColor: !pmPreviewMode ? "var(--card-surface)" : "transparent",
                        color: !pmPreviewMode ? "var(--ink-primary)" : "var(--ink-tertiary)",
                      }}
                    >
                      编辑
                    </button>
                    <button
                      type="button"
                      onClick={() => setPmPreviewMode(true)}
                      className="rounded px-2 py-0.5 font-medium cursor-pointer"
                      style={{
                        backgroundColor: pmPreviewMode ? "var(--card-surface)" : "transparent",
                        color: pmPreviewMode ? "var(--ink-primary)" : "var(--ink-tertiary)",
                      }}
                    >
                      预览
                    </button>
                  </div>
                </div>
              </div>

              {pmLinkOpen && pmLinkMode === "FEATURE" && (
                <div className="shrink-0">
                  <FeaturePicker
                    selected={() => {
                      const field = pmTextareaRef.current;
                      return field ? field.value.slice(field.selectionStart,field.selectionEnd) : "";
                    }}
                    select={text => { insertPmTextAtCursor(text); setPmLinkOpen(false); }}
                  />
                </div>
              )}
              {pmLinkOpen && pmLinkMode !== "FEATURE" && (
                <div
                  className="shrink-0 space-y-2 rounded-xl p-2.5"
                  style={{
                    backgroundColor: "var(--subtle-surface)",
                    border: "0.5px solid var(--hairline)",
                  }}
                >
                  <div role="tablist" aria-label="私信链接模式" className="flex items-center gap-1.5 text-[11.5px]">
                    {[
                      { key: "TOPIC", label: "引用社区帖子" },
                      { key: "URL", label: "外部链接" },
                    ].map((m) => (
                      <button
                        key={m.key}
                        type="button"
                        role="tab"
                        aria-selected={pmLinkMode === m.key}
                        onClick={() => setPmLinkMode(m.key as "TOPIC" | "URL")}
                        className="rounded-full px-2.5 py-0.5 font-medium cursor-pointer"
                        style={{
                          backgroundColor:
                            pmLinkMode === m.key ? "var(--active-chip-bg)" : "var(--card-surface)",
                          color:
                            pmLinkMode === m.key ? "var(--active-chip-text)" : "var(--ink-secondary)",
                        }}
                      >
                        {m.label}
                      </button>
                    ))}
                  </div>
                  {pmLinkMode === "TOPIC" ? (
                    (() => {
                      const q = pmTopicQuery.trim();
                      const list = q ? pmTopicHits : pmRecentTopics;
                      return (
                        <div className="space-y-1.5">
                          <input
                            type="text"
                            autoFocus
                            {...pmTopicQueryInput.inputProps}
                            placeholder="搜索要引用的社区帖子（支持单字中文）..."
                            className="h-7 w-full rounded-lg px-2.5 text-[12px] outline-none"
                            style={{
                              backgroundColor: "var(--card-surface)",
                              border: "0.5px solid var(--hairline)",
                              color: "var(--ink-primary)",
                            }}
                          />
                          {pmTopicLoading ? (
                            <div className="text-[11.5px]" style={{ color: "var(--ink-tertiary)" }}>
                              {q ? "正在检索话题..." : "正在加载近期社区话题..."}
                            </div>
                          ) : list.length > 0 ? (
                            <div
                              className="max-h-[130px] overflow-y-auto rounded-lg divide-y lindo-scroll"
                              style={{
                                backgroundColor: "var(--card-surface)",
                                border: "0.5px solid var(--hairline)",
                              }}
                            >
                              {list.map((hit) => (
                                <button
                                  key={hit.id}
                                  type="button"
                                  onClick={() => {
                                    const url =
                                      hit.postNumber > 1
                                        ? `https://linux.do/t/topic/${hit.topicId}/${hit.postNumber}`
                                        : `https://linux.do/t/topic/${hit.topicId}`;
                                    insertPmTextAtCursor(`[${hit.title}](${url}) `);
                                    pmTopicQueryInput.setDirect("");
                                    setPmLinkOpen(false);
                                  }}
                                  className="lindo-interactive flex w-full items-center justify-between gap-2 px-2.5 py-1.5 text-left text-[12px]"
                                >
                                  <span className="truncate font-medium" style={{ color: "var(--ink-primary)" }}>
                                    {hit.title}
                                  </span>
                                  <span className="shrink-0 text-[10.8px]" style={{ color: "var(--ink-tertiary)" }}>
                                    @{hit.username}
                                  </span>
                                </button>
                              ))}
                            </div>
                          ) : null}
                        </div>
                      );
                    })()
                  ) : (
                    <div className="flex flex-wrap items-center gap-1.5">
                      <input
                        type="text"
                        autoFocus
                        value={pmLinkUrl}
                        onChange={(e) => {
                          setPmLinkUrl(e.target.value);
                          setPmLinkErr(false);
                        }}
                        placeholder="https://..."
                        className="h-7 flex-1 min-w-[140px] rounded-lg px-2 text-[12px] outline-none"
                        style={{
                          backgroundColor: "var(--card-surface)",
                          border: pmLinkErr
                            ? "0.5px solid var(--error-border)"
                            : "0.5px solid var(--hairline)",
                          color: "var(--ink-primary)",
                        }}
                      />
                      <input
                        type="text"
                        value={pmLinkText}
                        onChange={(e) => setPmLinkText(e.target.value)}
                        placeholder="显示文本（选填）"
                        className="h-7 w-28 rounded-lg px-2 text-[12px] outline-none"
                        style={{
                          backgroundColor: "var(--card-surface)",
                          border: "0.5px solid var(--hairline)",
                          color: "var(--ink-primary)",
                        }}
                      />
                      <button
                        type="button"
                        onClick={() => {
                          const addr = pmLinkUrl.trim();
                          const normalized =
                            addr && !/^https?:\/\//i.test(addr) ? `https://${addr}` : addr;
                          try {
                            const u = new URL(normalized);
                            if (!u.hostname) throw new Error("invalid");
                            const label = pmLinkText.trim() || normalized;
                            insertPmTextAtCursor(`[${label}](<${normalized}>) `);
                            setPmLinkUrl("");
                            setPmLinkText("");
                            setPmLinkOpen(false);
                          } catch {
                            setPmLinkErr(true);
                          }
                        }}
                        className="rounded-lg px-2.5 py-1 text-[11.8px] font-semibold cursor-pointer"
                        style={{
                          backgroundColor: "var(--publish-btn-bg)",
                          color: "var(--publish-btn-fg)",
                        }}
                      >
                        插入链接
                      </button>
                    </div>
                  )}
                </div>
              )}

              {pmEmojiOpen && (
                <div
                  className="shrink-0 space-y-1.5 rounded-xl p-2"
                  style={{
                    backgroundColor: "var(--subtle-surface)",
                    border: "0.5px solid var(--hairline)",
                  }}
                >
                  <div className="flex flex-wrap gap-0.5">
                    {["😀", "😂", "👍", "🙏", "🎉", "🔥", "❤️", "🚀", "🤔", "🫡", "🤝", "✨"].map(
                      (em) => (
                        <button
                          key={em}
                          type="button"
                          onClick={() => {
                            setPmPreviewMode(false);
                            insertPmTextAtCursor(em);
                          }}
                          className="lindo-interactive rounded p-1 text-[15px] cursor-pointer"
                        >
                          {em}
                        </button>
                      )
                    )}
                  </div>
                  {pmCustomEmojis.length > 0 && (
                    <div
                      className="flex flex-wrap gap-1 pt-1"
                      style={{ borderTop: "0.5px solid var(--hairline)" }}
                    >
                      {pmCustomEmojis.slice(0, 16).map((ce) => (
                        <button
                          key={ce.name}
                          type="button"
                          title={`:${ce.name}:`}
                          onClick={() => {
                            setPmPreviewMode(false);
                            insertPmTextAtCursor(` :${ce.name}: `);
                          }}
                          className="lindo-interactive inline-flex items-center gap-1 rounded px-1.5 py-0.5 text-[11px]"
                          style={{
                            backgroundColor: "var(--card-surface)",
                            border: "0.5px solid var(--hairline)",
                            color: "var(--ink-secondary)",
                          }}
                        >
                          <img src={ce.url} alt={`:${ce.name}:`} className="h-3.5 w-3.5 object-contain" />
                          <span>:{ce.name}:</span>
                        </button>
                      ))}
                    </div>
                  )}
                </div>
              )}

              <div
                data-testid="pm-compose-body-region"
                className="relative flex flex-1 min-h-[220px] flex-col"
              >
                {pmPreviewMode ? (
                  <div
                    ref={pmPreviewRef}
                    data-testid="pm-compose-preview"
                    className="lindo-cooked lindo-scroll flex-1 min-h-[220px] w-full overflow-y-auto rounded-xl p-3.5 text-[13.5px] leading-relaxed"
                    style={{
                      backgroundColor: "var(--subtle-surface)",
                      border: "0.5px solid var(--hairline)",
                      color: "var(--ink-primary)",
                    }}
                    dangerouslySetInnerHTML={{
                      __html: pmPreviewHtml || '<p style="opacity:0.55">暂无私信内容可预览</p>',
                    }}
                  />
                ) : (
                  <textarea
                    ref={pmTextareaRef}
                    data-testid="pm-compose-textarea"
                    value={pmBody}
                    onChange={(e) => setPmBody(e.target.value)}
                    onKeyDown={(e) => {
                      if (
                        (e.metaKey || e.ctrlKey) &&
                        e.key === "Enter" &&
                        !e.nativeEvent.isComposing
                      ) {
                        e.preventDefault();
                        void submitPm();
                      }
                    }}
                    onPaste={(e) => {
                      const field = e.currentTarget;
                      const markup = pastedFeature(e.clipboardData.getData("text/plain"), field.value.slice(0,field.selectionStart),
                        field.value.slice(field.selectionEnd), field.value.slice(field.selectionStart,field.selectionEnd));
                      if (markup && !e.clipboardData.files.length) {
                        e.preventDefault();
                        insertPmTextAtCursor(markup);
                        return;
                      }
                      handleComposerTextareaPaste(e, {
                        textarea: pmTextareaRef.current,
                        value: pmBodyRef.current,
                        onUploadFiles: (files) => {
                          void uploadPmFiles(files);
                        },
                        onInsertText: insertPmTextAtCursor,
                      });
                    }}
                    placeholder="写下私信内容（支持 Markdown 与直接粘贴图片）..."
                    className="lindo-scroll flex-1 min-h-[220px] w-full rounded-xl bg-transparent p-3.5 text-[13.5px] leading-relaxed outline-none resize-none"
                    style={{
                      backgroundColor: "var(--subtle-surface)",
                      border:
                        pmAttempted && !pmBody.trim()
                          ? "0.5px solid var(--error-border)"
                          : "0.5px solid var(--hairline)",
                      color: "var(--ink-primary)",
                    }}
                  />
                )}
              </div>

              <div className="shrink-0 space-y-1.5 pt-0.5">
                {pmFeedback && (
                  <p className="text-[12.5px]" style={{ color: "var(--error-fg)" }}>
                    {pmFeedback}
                  </p>
                )}

                <div className="flex flex-wrap items-center justify-between gap-2.5">
                  <div className="flex min-w-0 items-center gap-2.5">
                    <button
                      type="button"
                      disabled={pmSending || pmUploading}
                      onClick={() => void submitPm()}
                      className="inline-flex min-w-0 shrink-0 whitespace-nowrap items-center gap-1.5 rounded-full px-5 py-2 text-[13px] font-bold cursor-pointer disabled:opacity-50"
                      style={{
                        backgroundColor: "var(--publish-btn-bg)",
                        color: "var(--publish-btn-fg)",
                      }}
                    >
                      <LinDoIcons.Send size={15} />
                      <span>{pmSending ? "发送中..." : "发送私信"}</span>
                    </button>
                    {pmUploading && <span role="status" className="text-[12.5px]" style={{ color: "var(--brand-gold)" }}>
                      上传中…
                    </span>}
                  </div>
                  <span
                    className="shrink-0 select-none text-[11.5px]"
                    style={{ color: "var(--ink-tertiary)" }}
                  >
                    {pmModKey}Enter 发送
                  </span>
                </div>
              </div>
            </div>
            );
          })() : loading ? (
            /* 温润线性流光骨架屏 + 0.5px 内缩细线 */
            <div>
              {Array.from({ length: 6 }).map((_, idx) => (
                <React.Fragment key={idx}>
                  <div className="flex items-start gap-3 px-4 py-3.5">
                    <div className="lindo-shimmer h-8 w-8 shrink-0 rounded-full" />
                    <div className="min-w-0 flex-1 space-y-2">
                      <div className="lindo-shimmer h-3.5 w-28 rounded" />
                      <div className="lindo-shimmer h-4 w-4/5 rounded" />
                    </div>
                  </div>
                  <div className="lindo-divider-inset" />
                </React.Fragment>
              ))}
            </div>
          ) : loadError ? (
            <div className="flex flex-col items-center justify-center px-6 py-16 text-center">
              <MascotIllustration pose="retry" sizePx={54} className="mb-3" />
              <p className="text-[13px]" style={{ color: "var(--ink-secondary)" }}>
                {msgWait.hint ?? loadError}
              </p>
              {(showMessageVerifyEscape || messageRecoveryAction === "去验证") && onTriggerVerify ? (
                <div className="mt-3 flex items-center justify-center gap-2.5">
                  <button
                    type="button"
                    onClick={onTriggerVerify}
                    className="rounded-full px-4 py-1.5 text-[12px] font-semibold cursor-pointer"
                    style={{
                      backgroundColor: "var(--publish-btn-bg)",
                      color: "var(--publish-btn-fg)",
                    }}
                  >
                    去验证
                  </button>
                  <button
                    type="button"
                    onClick={() => {
                      markManualRetryIntent();
                      if (subTab === "PM") void loadPms(pmBox);
                      else void loadNotifications(true);
                    }}
                    title="直接刷新重试（误判时无需验证）"
                    className="inline-flex items-center gap-1 rounded-full px-4 py-1.5 text-[12px] font-semibold cursor-pointer"
                    style={{
                      backgroundColor: "var(--subtle-surface)",
                      color: "var(--ink-primary)",
                      border: "0.5px solid var(--hairline)",
                    }}
                  >
                    <LinDoIcons.Refresh size={12} />
                    <span>重试</span>
                  </button>
                </div>
              ) : (
                <button
                  disabled={msgWait.seconds > 0}
                  type="button"
                  onClick={() => {
                    if (messageRecoveryAction && onTriggerVerify) {
                      onTriggerVerify();
                    } else {
                      markManualRetryIntent();
                      if (subTab === "PM") void loadPms(pmBox);
                      else void loadNotifications(true);
                    }
                  }}
                  className="mt-3 rounded-full px-4 py-1.5 text-[12px] font-semibold cursor-pointer"
                  style={{
                    backgroundColor: "var(--publish-btn-bg)",
                    color: "var(--publish-btn-fg)",
                  }}
                >
                  {messageRecoveryAction ?? "重试"}
                </button>
              )}
            </div>
          ) : subTab === "PM" ? (
            pmList.length === 0 ? (
              <div className="p-12 text-center text-[13px]" style={{ color: "var(--ink-tertiary)" }}>
                {{ inbox: "暂无私信", sent: "暂无已发送私信", new: "暂无新私信", unread: "暂无未读私信", archive: "暂无已归档私信" }[pmBox]}
              </div>
            ) : (
              <div>
                {pmList.map((pm, index) => {
                const contact = pm.recipients[0] ?? pm.originalPoster;
                const selected = selectedTopicId === pm.id;
                const canArchiveToggle = pmBox === "inbox" || pmBox === "archive";
                return (
                  <React.Fragment key={pm.id}>
                    <div
                      data-msg-topic-id={pm.id}
                      data-msg-latest-unread={index === unreadIndex || undefined}
                      className="group relative flex w-full items-center"
                      style={{
                        backgroundColor: selected ? "var(--subtle-surface)" : "transparent",
                      }}
                    >
                      <button
                        type="button"
                        onClick={() =>
                          onOpenNotificationTopic(pm.id, pm.title, pm.highestPostNumber)
                        }
                        className="cursor-pointer flex min-w-0 flex-1 items-center gap-3 px-4 py-3 text-left"
                      >
                        <AvatarWithFlair
                          username={contact.username}
                          avatarTemplate={contact.avatarTemplate}
                          animatedAvatar={contact.animatedAvatar}
                          sizePx={36}
                        />
                        <div className="min-w-0 flex-1">
                          <div className="flex items-center gap-1.5">
                            {isPrivateThreadUnread(pm) && <MessageUnreadDot />}
                            <span
                              className={`line-clamp-2 break-words text-[14px] leading-5 ${isPrivateThreadUnread(pm) ? "font-semibold" : "font-medium"}`}
                              style={{ color: "var(--ink-primary)" }}
                            >
                              {pm.title}
                            </span>
                          </div>
                          <div className="mt-1 flex items-center justify-between gap-2 text-[12px]" style={{ color: "var(--ink-tertiary)" }}>
                            <span className="truncate" style={{ color: "var(--ink-secondary)" }}>
                              {contact.name || "@" + contact.username}
                              {pm.recipients.length > 1 && ` 等 ${pm.recipients.length} 人`}
                            </span>
                            <span className="shrink-0">
                              {pm.postsCount > 1 && `${pm.postsCount} 条 · `}{formatRelativeTime(pm.lastPostedAt)}
                            </span>
                          </div>
                        </div>
                      </button>

                      {canArchiveToggle && (
                        <button
                          type="button"
                          title={pmBox === "inbox" ? "归档私信" : "移回收件箱"}
                          aria-label={pmBox === "inbox" ? "归档私信" : "移回收件箱"}
                          disabled={movingPm !== null}
                          aria-busy={movingPm === pm.id}
                          onClick={async () => {
                            if (movingPm !== null) return;
                            const targetArchive = pmBox === "inbox";
                            const generation = messageListRequest.current;
                            setMovingPm(pm.id);
                            try {
                              await archivePrivateMessage(pm.id, targetArchive);
                              if (messageListRequest.current !== generation) return;
                              setPmList((cur) => cur.filter((x) => x.id !== pm.id));
                              setPmActionNotice(targetArchive ? "私信已归档" : "已移回收件箱");
                            } catch (err: unknown) {
                              if (messageListRequest.current === generation) {
                                setPmActionNotice(err instanceof Error ? err.message : "操作未成功");
                              }
                            } finally {
                              setMovingPm(null);
                            }
                          }}
                          className="lindo-interactive mr-2 flex h-9 w-9 shrink-0 items-center justify-center rounded-full disabled:opacity-50"
                          style={{ color: "var(--ink-secondary)" }}
                        >
                          {movingPm === pm.id ? (
                            <SmoothRefreshIcon spinning size={17} />
                          ) : pmBox === "inbox" ? (
                            <LinDoIcons.Archive size={17} />
                          ) : (
                            <LinDoIcons.Inbox size={18} />
                          )}
                        </button>
                      )}
                    </div>
                    <div className="lindo-divider-inset" />
                  </React.Fragment>
                );
              })}
                {pmHasMore && (
                  <div className="py-3 text-center">
                    {pmLoadMoreErr && (
                      <div className="mb-1 text-[11.5px]" style={{ color: "var(--error-fg)" }}>
                        {pmLoadMoreErr}
                      </div>
                    )}
                    <button
                      type="button"
                      disabled={loadingMorePms}
                      onClick={() => void loadMorePms()}
                      className="lindo-interactive rounded-full px-4 py-1 text-[12px] font-medium"
                      style={{ color: "var(--active-chip-text)" }}
                    >
                      {loadingMorePms
                        ? "正在加载更多..."
                        : pmLoadMoreErr
                          ? "重试加载更多私信"
                          : "加载更多私信"}
                    </button>
                  </div>
                )}
              </div>
            )
          ) : filteredItems.length === 0 ? (
            <div className="p-12 text-center">
              <div className="text-[13px]" style={{ color: "var(--ink-tertiary)" }}>
                {catFilter === "UNREAD" ? "太棒了，所有通知均已读" : "暂无该类别通知"}
              </div>
              {hasMoreNotifs && (
                <div className="mt-4">
                  {notifsLoadMoreErr && (
                    <div className="mb-1 text-[11.5px]" style={{ color: "var(--error-fg)" }}>
                      {notifsLoadMoreErr}
                    </div>
                  )}
                  <button
                    type="button"
                    disabled={loadingMoreNotifs}
                    onClick={loadMoreNotifications}
                    className="lindo-interactive rounded-full px-4 py-1 text-[12px] font-medium"
                    style={{ color: "var(--active-chip-text)" }}
                  >
                    {loadingMoreNotifs
                      ? "正在加载更多..."
                      : notifsLoadMoreErr
                        ? "重试加载更早通知"
                        : "加载更早通知"}
                  </button>
                </div>
              )}
            </div>
          ) : (
            <div>
              {filteredItems.map((n, index) => {
                const selected = Boolean(n.topicId && selectedTopicId === n.topicId);
                const useCommunityMark =
                  Boolean(n.isConsolidatedReplies) ||
                  n.actorUsername === "系统" ||
                  !n.actorAvatarTemplate;
                const cornerIcon = resolveNotificationCornerIcon(n);

                const primaryLine = n.isConsolidatedReplies
                  ? `${n.count && n.count > 1 ? n.count : 2} 个回复`
                  : n.notificationType === 12
                    ? "获得徽章"
                    : n.notificationType === 20
                      ? "帖子已通过审核"
                      : n.count && n.count > 1 && [5, 19].includes(n.notificationType)
                        ? `${n.actorUsername} 等 ${n.count} 人`
                        : n.actorUsername;

                const cleanTitle =
                  n.title && n.title !== "社区动态通知" && n.title !== "社区通知"
                    ? n.title.trim()
                    : "";
                const fallbackVerb = notificationFallbackVerb(n);
                const secondaryLine =
                  n.notificationType === 12
                    ? n.badgeName
                      ? `授予「${n.badgeName}」徽章`
                      : cleanTitle || "授予社区徽章"
                    : n.notificationType === 20
                      ? cleanTitle || n.excerpt || "你的帖子已通过审核，现已公开发布"
                      : !n.topicId && [36, 800].includes(n.notificationType) && !cleanTitle
                        ? "关注了你"
                        : cleanTitle || n.excerpt || fallbackVerb;
                const hasDistinctSubjectLine =
                  Boolean(cleanTitle) &&
                  !n.isConsolidatedReplies &&
                  n.notificationType !== 12 &&
                  n.notificationType !== 20 &&
                  secondaryLine !== fallbackVerb;
                const rawInlineAction = hasDistinctSubjectLine ? notificationInlineActionLabel(n) : "";
                const inlineActionTag =
                  rawInlineAction && rawInlineAction !== secondaryLine ? rawInlineAction : "";

                const rowBg = selected
                  ? !n.read
                    ? isDark
                      ? "rgba(14, 165, 233, 0.24)"
                      : "rgba(14, 165, 233, 0.14)"
                    : "var(--subtle-surface)"
                  : !n.read
                    ? isDark
                      ? "rgba(14, 116, 144, 0.22)"
                      : "rgba(14, 165, 233, 0.08)"
                    : "transparent";

                const cutoutRingColor = !n.read
                  ? isDark
                    ? "#122B35"
                    : "color-mix(in srgb, #0EA5E9 9%, var(--feed-surface))"
                  : selected
                    ? "var(--subtle-surface)"
                    : "var(--card-surface)";

                return (
                  <React.Fragment key={n.id}>
                    <button
                      type="button"
                      data-msg-topic-id={n.topicId || undefined}
                      data-msg-latest-unread={index === unreadIndex || undefined}
                      onClick={() => {
                        if (!n.read) {
                          setItems((prev) =>
                            prev.map((item) =>
                              item.id === n.id ? { ...item, read: true } : item
                            )
                          );
                          markSingleNotificationRead(n.id, n).catch(() => {});
                        }
                        if (n.topicId) {
                          const focusFooter = isReactionOrBoostNotification(n);
                          if (focusFooter) {
                            onOpenNotificationTopic(n.topicId, n.title, n.postNumber || 1, {
                              focusFooter: true,
                            });
                          } else {
                            onOpenNotificationTopic(n.topicId, n.title, n.postNumber);
                          }
                        } else if (n.badgeId && n.badgeId > 0 && onInspectBadge) {
                          onInspectBadge({
                            id: n.badgeId,
                            name: n.badgeName || cleanTitle || "社区徽章",
                            description: n.excerpt || "",
                            badgeTypeId: 3,
                            isEarned: true,
                          });
                        } else if (n.chatChannelId) {
                          onOpenChat(n.chatChannelId);
                        } else if ([6, 7, 16].includes(n.notificationType)) {
                          setSubTab("PM");
                        } else if (
                          n.actorUsername &&
                          n.actorUsername !== "系统" &&
                          !n.isConsolidatedReplies &&
                          onInspectUser
                        ) {
                          onInspectUser(n.actorUsername);
                        }
                      }}
                      className="cursor-pointer flex w-full items-start gap-3 px-4 py-3 text-left"
                      style={{ backgroundColor: rowBg }}
                    >
                      {/* 左侧 38px 圆形头像（或 Linux.do 三色圆标）+ 右上角镂空语义动作角标 */}
                      <div className="relative mt-0.5 h-[38px] w-[38px] shrink-0">
                        {useCommunityMark ? (
                          <img
                            src="/brand/linuxdo-mark.svg"
                            alt="LINUX DO"
                            className="h-[38px] w-[38px] rounded-full object-cover"
                            style={{ backgroundColor: "var(--subtle-surface)" }}
                          />
                        ) : (
                          <AvatarWithFlair
                            username={n.actorUsername}
                            avatarTemplate={n.actorAvatarTemplate}
                            sizePx={38}
                          />
                        )}
                        <span
                          className="pointer-events-none absolute -top-1 -right-1 flex h-[18px] w-[18px] items-center justify-center rounded-full"
                          style={{
                            backgroundColor: !n.read ? "#0EA5E9" : cutoutRingColor,
                            color: !n.read
                              ? "#FFFFFF"
                              : isDark
                                ? "#E5E7EB"
                                : "#4B5563",
                            boxShadow: `0 0 0 1.5px ${cutoutRingColor}`,
                          }}
                        >
                          {cornerIcon}
                        </span>
                      </div>

                      {/* 右侧极简直观双层结构：第一行粗体发送者 + 轻量动作说明 + 时间；第二行双行标题/具体动作 */}
                      <div className="min-w-0 flex-1">
                        <div className="flex items-baseline justify-between gap-2">
                          <div className="flex min-w-0 items-baseline gap-1.5">
                            {!n.read && <MessageUnreadDot />}
                            <span
                              className="truncate text-[13.8px] font-bold leading-snug"
                              style={{ color: "var(--ink-primary)" }}
                            >
                              {primaryLine}
                            </span>
                            {inlineActionTag && (
                              <span
                                data-notif-action-tag="1"
                                className="shrink-0 whitespace-nowrap text-[11.8px] font-normal leading-snug"
                                style={{ color: "var(--ink-tertiary)" }}
                              >
                                {inlineActionTag}
                              </span>
                            )}
                          </div>
                          <span
                            className="shrink-0 text-[11px] tabular-nums"
                            style={{ color: "var(--ink-tertiary)" }}
                          >
                            {formatRelativeTime(n.createdAt)}
                          </span>
                        </div>

                        <div
                          className="mt-0.5 line-clamp-2 text-[13.5px] leading-[1.42]"
                          style={{
                            color: !n.read ? "var(--ink-primary)" : "var(--ink-secondary)",
                            fontWeight: !n.read ? 500 : 400,
                          }}
                        >
                          {secondaryLine}
                        </div>
                      </div>
                    </button>
                    <div className="lindo-divider-inset" />
                  </React.Fragment>
                );
              })}

              {hasMoreNotifs && (
                <div className="py-3 text-center">
                  {notifsLoadMoreErr && (
                    <div className="mb-1 text-[11.5px]" style={{ color: "var(--error-fg)" }}>
                      {notifsLoadMoreErr}
                    </div>
                  )}
                  <button
                    type="button"
                    disabled={loadingMoreNotifs}
                    onClick={loadMoreNotifications}
                    className="lindo-interactive rounded-full px-4 py-1 text-[12px] font-medium"
                    style={{ color: "var(--active-chip-text)" }}
                  >
                    {loadingMoreNotifs
                      ? "正在加载更多..."
                      : notifsLoadMoreErr
                        ? "重试加载更早通知"
                        : "加载更早通知"}
                  </button>
                </div>
              )}
            </div>
          )}
          </div>
        </div>
      )}

      {msgSelectedInList && msgOffscreenDir && (
        <button
          type="button"
          onClick={() => {
            if (!selectedTopicId) return;
            msgScrollRef.current
              ?.querySelector<HTMLElement>(`[data-msg-topic-id="${selectedTopicId}"]`)
              ?.scrollIntoView({ behavior: "smooth", block: "center" });
          }}
          title="回到正在阅读的消息"
          aria-label="回到正在阅读的消息"
          className="lindo-interactive absolute right-3.5 bottom-3.5 z-20 flex h-8 w-8 items-center justify-center rounded-full shadow-lg"
          style={{
            backgroundColor: "var(--subtle-surface)",
            border: "0.5px solid var(--hairline)",
            color: "var(--ink-secondary)",
          }}
        >
          <svg width={15} height={15} viewBox="0 0 24 24" fill="none">
            {msgOffscreenDir === "above" ? (
              <path
                d="M12 18.5V5.5M12 5.5L6.5 11M12 5.5L17.5 11"
                stroke="currentColor"
                strokeWidth="1.9"
                strokeLinecap="round"
                strokeLinejoin="round"
              />
            ) : (
              <path
                d="M12 5.5V18.5M12 18.5L6.5 13M12 18.5L17.5 13"
                stroke="currentColor"
                strokeWidth="1.9"
                strokeLinecap="round"
                strokeLinejoin="round"
              />
            )}
          </svg>
        </button>
      )}

      {pmActionNotice && (
        <div
          className="pointer-events-none fixed bottom-7 left-1/2 z-50 -translate-x-1/2 rounded-full px-4 py-1.5 text-[12.5px] font-medium shadow-xl"
          style={{
            backgroundColor: "var(--subtle-surface)",
            border: "0.5px solid var(--hairline)",
            color: "var(--ink-primary)",
          }}
        >
          {pmActionNotice}
        </div>
      )}

      {pmPendingExitAction && (
        <ConfirmDialog
          title="放弃未发送的私信？"
          detail="当前编写的私信内容尚未发送，离开后将不会保留。"
          confirmLabel="确认离开"
          destructive
          onCancel={() => setPmPendingExitAction(null)}
          onConfirm={() => {
            const act = pmPendingExitAction;
            setPmPendingExitAction(null);
            setPmRecipient("");
            setPmTitle("");
            setPmBody("");
            setPmPreviewMode(false);
            setPmEmojiOpen(false);
            act();
          }}
        />
      )}
    </div>
  );
};

export { LINDO_AUTHOR_USERNAME };

