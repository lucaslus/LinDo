// @contract
// Owned state:    per-session discover cache returned by createDiscoverSession
// Inputs/Events:  DiscoverView, classifyVerifyRecoveryError, resolveVerifyRecoveryLabel
// Forbidden:      global mutable cross-account discover state
// Log tag:        [desktop.screens.discover]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/uxWaveUiPolish.test.ts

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

export type SubLoadErrorState = {
  message: string;
  needsVerify: boolean;
};

export function classifyVerifyRecoveryError(err: unknown, fallbackMessage: string): SubLoadErrorState {
  const message =
    err instanceof Error && err.message.trim()
      ? err.message.trim()
      : typeof (err as any)?.message === "string" && String((err as any).message).trim()
        ? String((err as any).message).trim()
        : fallbackMessage;
  const isSiteErr = err instanceof SiteError;
  const needsVerify =
    Boolean(forumRecoveryAction(message)) ||
    (isSiteErr && (err.isVerification || err.isChallenge429 || err.retryReadAfterVerification)) ||
    shouldOfferManualVerifyEscape({
      message,
      isChallenge429: isSiteErr ? err.isChallenge429 : undefined,
    });
  return { message, needsVerify };
}

export function resolveVerifyRecoveryLabel(err: SubLoadErrorState | null): string | null {
  if (!err) return null;
  return forumRecoveryAction(err.message) ?? (err.needsVerify ? "去验证" : null);
}

/* ==================== 1. 发现页 (CommunityDiscoverScreen 1:1 对齐) ==================== */
type HotPeriod = "daily" | "weekly";
type HotRanking = {
  topics: TopicSummary[];
  loading: boolean;
  error: SubLoadErrorState | null;
  verifiedAt: number | null;
};

// Owned by App for one account. Leaving Discover unmounts its UI, not the two
// rankings or their in-flight requests. No polling or persistent storage.
export function createDiscoverSession() {
  const rankings: Partial<Record<HotPeriod, HotRanking>> = {};
  const listeners = new Set<() => void>();
  function publish(period: HotPeriod, entry: HotRanking) {
    rankings[period] = entry;
    listeners.forEach(listener => listener());
  }
  return {
    period: "daily" as HotPeriod,
    scrollTop: 0,
    expandedParentId: null as number | null,
    subscribe(listener: () => void) {
      listeners.add(listener);
      return () => { listeners.delete(listener); };
    },
    read: (period: HotPeriod) => rankings[period],
    async load(period: HotPeriod, verifiedAt: number | null, manual = false) {
      const previous = rankings[period];
      if (previous?.loading) return;
      const verifiedSinceFailure = previous?.error?.needsVerify && verifiedAt && verifiedAt !== previous.verifiedAt;
      if (previous && !manual && !verifiedSinceFailure) return;
      const topics = previous?.topics ?? [];
      publish(period, { topics, loading: true, error: null, verifiedAt });
      try {
        const res = await fetchTopicFeed({ sort: "top", topPeriod: period, background: true });
        publish(period, { topics: res.topics.filter(t => !t.pinned).slice(0, 10), loading: false, error: null, verifiedAt });
      } catch (err) {
        publish(period, { topics, loading: false, error: classifyVerifyRecoveryError(err, "热门话题加载失败，请重试"), verifiedAt });
      }
    },
  };
}

export const DiscoverView: React.FC<{
  session?: ReturnType<typeof createDiscoverSession>;
  readerCollapsed?: boolean;
  winCaptionInset?: boolean;
  onToggleReaderCollapse?: () => void;
  selectedTopicId?: number;
  categories: CategoryMeta[];
  isAuthorized: boolean;
  keepOpenTopics?: boolean;
  sectionOrder?: readonly string[];
  onSelectTopic: (
    topic: TopicSummary,
    resumeFloor?: number | null,
    opts?: { newTab?: boolean }
  ) => void;
  onSelectCategoryInHome: (categoryId: number) => void;
  onSelectTagInHome: (tag: string) => void;
  onOpenGlobalSearch: () => void;
  onOpenPortalUrl: (
    url: string,
    requiresAuth: boolean,
    guestTitle: string,
    guestSubtitle: string
  ) => void;
  lastVerifiedAtMs?: number | null;
  onTriggerVerify?: () => void;
  manualRefreshNonce?: number;
  onRefreshStateChange?: (state: { loading: boolean; failed: boolean }) => void;
}> = ({
  session,
  readerCollapsed = false,
  winCaptionInset = false,
  onToggleReaderCollapse,
  selectedTopicId,
  categories,
  isAuthorized,
  keepOpenTopics = false,
  sectionOrder,
  onSelectTopic,
  onSelectCategoryInHome,
  onSelectTagInHome,
  onOpenGlobalSearch,
  onOpenPortalUrl,
  lastVerifiedAtMs = null,
  onTriggerVerify,
  manualRefreshNonce = 0,
  onRefreshStateChange,
}) => {
  const cache = useMemo(() => session ?? createDiscoverSession(), [session]);
  const [hotPeriod, setHotPeriod] = useState(cache.period);
  const [expandedParentId, setExpandedParentId] = useState(cache.expandedParentId);
  const scroll = useRef<HTMLDivElement>(null);
  const ranking = React.useSyncExternalStore(cache.subscribe, () => cache.read(hotPeriod), () => undefined);
  const hotTopics = ranking?.topics ?? [];
  const loading = ranking?.loading ?? true;
  const hotError = ranking?.error;
  const loadHot = () => void cache.load(hotPeriod, lastVerifiedAtMs, true);

  useLayoutEffect(() => {
    if (scroll.current) scroll.current.scrollTop = cache.scrollTop;
  }, [cache]);
  const lastHandledManualRefreshRef = useRef(manualRefreshNonce);
  useEffect(() => {
    const manual = manualRefreshNonce !== lastHandledManualRefreshRef.current;
    lastHandledManualRefreshRef.current = manualRefreshNonce;
    void cache.load(hotPeriod, lastVerifiedAtMs, manual);
  }, [cache, hotPeriod, lastVerifiedAtMs, manualRefreshNonce, hotError]);

  useEffect(() => {
    onRefreshStateChange?.({ loading, failed: Boolean(hotError) });
  }, [loading, hotError, onRefreshStateChange]);

  const popularTags = [
    "人工智能",
    "OpenAI",
    "Claude",
    "Docker",
    "Linux",
    "开源项目",
    "Cursor",
    "DeepSeek",
    "VPS",
    "自建服务",
    "福利",
    "抽奖",
  ];

  const ecoPortals = [
    {
      title: "Connect 中心",
      sub: "保级 / 邮箱 / DeepLX",
      url: "https://connect.linux.do/",
      color: "#3B82F6",
      requiresAuth: true,
      guestTitle: "登录后访问 Connect 中心",
      guestSub: "查看信任等级进度、保级指标与专属社区权益",
      icon: <LinDoIcons.ShieldCheck size={19} />,
    },
    {
      title: "全站徽章墙",
      sub: "荣誉徽章与头衔规则",
      url: "https://linux.do/badges",
      color: "#EAB308",
      requiresAuth: false,
      guestTitle: "",
      guestSub: "",
      icon: <LinDoIcons.Trophy size={19} />,
    },
    {
      title: "Credit 积分",
      sub: "积分流转与服务认证",
      url: "https://credit.linux.do/",
      color: "#F59E0B",
      requiresAuth: true,
      guestTitle: "登录后访问 Credit 积分",
      guestSub: "积分流转与服务认证需通过 LINUX DO 账号授权",
      icon: <LinDoIcons.Coins size={19} />,
    },
    {
      title: "CDK 分发",
      sub: "社区福利领取与发布",
      url: "https://cdk.linux.do/",
      color: "#EC4899",
      requiresAuth: true,
      guestTitle: "登录后访问 CDK 分发",
      guestSub: "领取或发布社区福利需登录 LINUX DO 账号",
      icon: <LinDoIcons.Gift size={19} />,
    },
    {
      title: "LD Hub",
      sub: "生态 AI 与聚合中心",
      url: "https://hub.linux.do/",
      color: "#8B5CF6",
      requiresAuth: true,
      guestTitle: "登录后访问 LD Hub",
      guestSub: "访问生态 AI 与聚合中心需登录 LINUX DO 账号",
      icon: <LinDoIcons.Sparkles size={19} />,
    },
    {
      title: "应用广场",
      sub: "微应用与本地收藏",
      url: "https://linux.do/apps",
      color: "#D97706",
      requiresAuth: false,
      guestTitle: "",
      guestSub: "",
      icon: <LinDoIcons.AppsGrid size={19} />,
    },
    {
      title: "社区 Wiki",
      sub: "共建指南与文档库",
      url: "https://wiki.linux.do/",
      color: "#10B981",
      requiresAuth: false,
      guestTitle: "",
      guestSub: "",
      icon: <LinDoIcons.BookOpen size={19} />,
    },
    {
      title: "IDC Flare",
      sub: "官方云与主机生态站",
      url: "https://idcflare.com/",
      color: "#06B6D4",
      requiresAuth: false,
      guestTitle: "",
      guestSub: "",
      icon: <LinDoIcons.CloudServer size={19} />,
    },
    {
      title: "Lottery 抽奖",
      sub: "官方楼层开奖工具",
      url: "https://lottery.linux.do/",
      color: "#F97316",
      requiresAuth: true,
      guestTitle: "登录后访问 Lottery 抽奖",
      guestSub: "使用官方楼层开奖与抽奖工具需登录 LINUX DO 账号",
      icon: <LinDoIcons.AwardBadge size={19} />,
    },
  ];

  const parentCats = useMemo(() => categories.filter((c) => !c.parentId), [categories]);

  return (
    <div
      className="flex h-full w-full flex-col"
      style={{ backgroundColor: "var(--card-surface)" }}
    >
      <header
        onMouseDown={handleTitlebarMouseDown}
        className="lindo-hairline-b lindo-topbar-inset flex h-[50px] shrink-0 items-center justify-between pl-5"
        style={{
          paddingRight: winCaptionInset ? "calc(20px + var(--win-caption-width))" : "20px",
        }}
      >
        <h1
          className="text-[19px] font-bold tracking-tight"
          style={{ color: "var(--ink-primary)" }}
        >
          发现
        </h1>
        <button
          type="button"
          onClick={() => onOpenPortalUrl("https://linux.do/apps", false, "", "")}
          title="应用广场"
          className="lindo-no-drag lindo-interactive ml-auto mr-3 flex h-9 items-center gap-1.5 rounded-md px-1.5 text-[14px] font-medium"
          style={{ color: "var(--ink-primary)" }}
        >
          <LinDoIcons.AppsGrid size={18} />微应用
        </button>
        <button
          type="button"
          onClick={onOpenGlobalSearch}
          title="全站搜索"
          className="lindo-no-drag lindo-interactive flex h-8 w-8 items-center justify-center rounded-full"
          style={{ color: "var(--ink-primary)" }}
        >
          <LinDoIcons.Search size={18} />
        </button>
        {onToggleReaderCollapse && (
          <button
            type="button"
            onClick={onToggleReaderCollapse}
            title={readerCollapsed ? "展开右侧阅读栏" : "收起右侧阅读栏"}
            aria-label={readerCollapsed ? "展开右侧阅读栏" : "收起右侧阅读栏"}
            aria-pressed={readerCollapsed}
            className="lindo-no-drag lindo-interactive ml-1 flex h-8 w-8 items-center justify-center rounded-full"
            style={{ color: "var(--ink-secondary)" }}
          >
            <PanelRightToggleIcon collapsed={readerCollapsed} size={16} />
          </button>
        )}
      </header>

      <div ref={scroll} data-discover-scroll="1" className="@container lindo-scroll flex-1 min-h-0"
           onScroll={e => { cache.scrollTop = e.currentTarget.scrollTop; }}>
        <div
          data-discover-container="1"
          className="mx-auto w-full max-w-5xl space-y-6 px-5 py-5 pb-12"
        >
        {(() => {
          const orderedSections = discoverSectionOrder(sectionOrder);
          const sectionNodes: Record<DiscoverSectionId, React.ReactNode> = {
            "hot-topics": (
              /* 1. 热门话题榜（默认置顶第一板块，支持 今日 / 本周 切换） */
              <section key="hot-topics" data-discover-section="hot-topics">
          <div className="mb-2.5 flex items-center justify-between">
            <div className="flex items-center gap-3">
              <div
                className="flex items-center gap-1.5 text-[13px] font-semibold"
                style={{ color: "var(--ink-secondary)" }}
              >
                <LinDoIcons.Flame size={15} style={{ color: "#F59E0B" }} />
                <span>热门话题</span>
              </div>
              <div className="flex items-center gap-1">
                {([
                  { key: "daily", label: "今日" },
                  { key: "weekly", label: "本周" },
                ] as const).map((p) => (
                  <button
                    key={p.key}
                    type="button"
                    aria-pressed={hotPeriod === p.key}
                    onClick={() => { cache.period = p.key; setHotPeriod(p.key); }}
                    className="rounded-full px-2.5 py-0.5 text-[11px] font-medium cursor-pointer"
                    style={{
                      backgroundColor:
                        hotPeriod === p.key ? "var(--active-chip-bg)" : "var(--subtle-surface)",
                      color:
                        hotPeriod === p.key ? "var(--active-chip-text)" : "var(--ink-secondary)",
                    }}
                  >
                    {p.label}
                  </button>
                ))}
              </div>
            </div>
            <button
              type="button"
              onClick={loadHot}
              className="lindo-interactive flex h-7 w-7 items-center justify-center rounded-full"
              style={{ color: "var(--ink-tertiary)" }}
              title="刷新热门" disabled={loading}
            >
              <SmoothRefreshIcon spinning={loading} failed={Boolean(hotError)} size={15} />
            </button>
          </div>
          <div
            className="divide-y rounded-2xl overflow-hidden"
            style={{
              backgroundColor: "var(--subtle-surface)",
              border: "0.5px solid var(--hairline)",
            }}
          >
            {loading && !hotTopics.length ? (
              <div className="space-y-3 p-4">
                {Array.from({ length: 5 }).map((_, i) => (
                  <div key={i} className="lindo-shimmer h-5 rounded" />
                ))}
              </div>
            ) : hotError && hotTopics.length === 0 ? (
              <div className="flex flex-col items-center justify-center px-6 py-10 text-center">
                <p className="text-[13px]" style={{ color: "var(--ink-secondary)" }}>
                  {hotError.message}
                </p>
                <div className="mt-3 flex items-center gap-2">
                  {resolveVerifyRecoveryLabel(hotError) && onTriggerVerify && (
                    <button
                      type="button"
                      onClick={onTriggerVerify}
                      className="rounded-full px-4 py-1 text-[12px] font-semibold cursor-pointer"
                      style={{
                        backgroundColor: "var(--publish-btn-bg)",
                        color: "var(--publish-btn-fg)",
                      }}
                    >
                      {resolveVerifyRecoveryLabel(hotError)}
                    </button>
                  )}
                  <button
                    type="button"
                    onClick={loadHot}
                    className="rounded-full px-4 py-1 text-[12px] font-semibold cursor-pointer"
                    style={
                      resolveVerifyRecoveryLabel(hotError) && onTriggerVerify
                        ? {
                            backgroundColor: "var(--card-surface)",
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
            ) : (
              <>
                {hotError && (
                  <div
                    className="flex flex-wrap items-center justify-between gap-2 px-4 py-2.5 text-[12px]"
                    style={{ color: "var(--error-fg)" }}
                  >
                    <span>{hotError.message}</span>
                    <div className="flex items-center gap-2">
                      {resolveVerifyRecoveryLabel(hotError) && onTriggerVerify && (
                        <button
                          type="button"
                          onClick={onTriggerVerify}
                          className="rounded-full px-3 py-0.5 text-[11.5px] font-semibold cursor-pointer"
                          style={{
                            backgroundColor: "var(--publish-btn-bg)",
                            color: "var(--publish-btn-fg)",
                          }}
                        >
                          {resolveVerifyRecoveryLabel(hotError)}
                        </button>
                      )}
                      <button
                        type="button"
                        onClick={loadHot}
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
                {hotTopics.map((t, idx) => (
                  <button
                    key={t.id}
                    type="button"
                    onMouseDown={(e) => {
                      if (e.button === 1 && keepOpenTopics) e.preventDefault();
                    }}
                    onAuxClick={(e) => {
                      if (e.button === 1) {
                        e.preventDefault();
                        onSelectTopic(t, undefined, { newTab: true });
                      }
                    }}
                    onClick={(e) => {
                      if (e.metaKey || e.ctrlKey) {
                        onSelectTopic(t, undefined, { newTab: true });
                      } else {
                        onSelectTopic(t);
                      }
                    }}
                    aria-current={selectedTopicId === t.id || undefined}
                    style={{ backgroundColor: selectedTopicId === t.id ? "var(--active-chip-bg)" : undefined }}
                    className="cursor-pointer flex w-full items-center gap-3 px-4 py-3 text-left"
                  >
                    <span
                      className="w-5 shrink-0 text-center text-[13px] font-extrabold tabular-nums"
                      style={{
                        color: idx < 3 ? "var(--brand-gold)" : "var(--ink-tertiary)",
                      }}
                    >
                      {idx + 1}
                    </span>
                    <span
                      className="min-w-0 flex-1 line-clamp-2 break-words text-[13.8px] font-medium @min-[500px]:line-clamp-1"
                      style={{ color: "var(--ink-primary)" }}
                    >
                      {t.title}
                    </span>
                    <span
                      className="hidden shrink-0 text-[11.5px] tabular-nums @min-[500px]:block"
                      style={{ color: "var(--ink-tertiary)" }}
                    >
                      {formatCompactCount(t.replyCount)} 回复 · {formatCompactCount(t.views)} 浏览
                    </span>
                  </button>
                ))}
              </>
            )}
          </div>
              </section>
            ),
            categories: (
              /* 2. 社区版块 */
              <section key="categories" data-discover-section="categories">
          <div
            className="mb-2.5 text-[13px] font-semibold"
            style={{ color: "var(--ink-secondary)" }}
          >
            社区版块
          </div>
          <div className="grid grid-cols-1 gap-2.5 @min-[480px]:grid-cols-2 @min-[700px]:grid-cols-3">
            {parentCats.map((cat) => {
              const vis = resolveCategoryVisual(cat.name, cat.colorHex);
              const offVis = resolveOfficialCategoryVisual(
                cat.name,
                vis.dotColor,
                undefined,
                cat.readRestricted
              );
              const CatIcon = offVis.Icon;
              const subs = categories.filter((s) => s.parentId === cat.id);
              const isExpanded = expandedParentId === cat.id;
              return (
                <div
                  key={cat.id}
                  className="rounded-xl overflow-hidden"
                  style={{
                    backgroundColor: "var(--subtle-surface)",
                    border: "0.5px solid var(--hairline)",
                  }}
                >
                  <div className="flex items-center justify-between px-3.5 py-3">
                    <button
                      type="button"
                      onClick={() => onSelectCategoryInHome(cat.id)}
                      className="flex min-w-0 flex-1 items-center gap-2 text-left cursor-pointer"
                    >
                      <CatIcon size={14} style={{ color: offVis.color }} />
                      <span
                        className="truncate text-[13.8px] font-semibold"
                        style={{ color: "var(--ink-primary)" }}
                      >
                        {cat.name}
                      </span>
                      {cat.readRestricted && (
                        <LinDoIcons.FaLock size={11} style={{ color: "var(--ink-tertiary)" }} />
                      )}
                    </button>
                    {subs.length > 0 && (
                      <button
                        type="button"
                        onClick={() => {
                          cache.expandedParentId = isExpanded ? null : cat.id;
                          setExpandedParentId(cache.expandedParentId);
                        }}
                        className="lindo-interactive ml-1 inline-flex items-center gap-0.5 rounded-md px-1.5 py-0.5 text-[11px]"
                        style={{ color: "var(--ink-tertiary)" }}
                      >
                        <span>{subs.length} 子项</span>
                        {isExpanded ? (
                          <LinDoIcons.ChevronUp size={11} />
                        ) : (
                          <LinDoIcons.ChevronDown size={11} />
                        )}
                      </button>
                    )}
                  </div>
                  {isExpanded && subs.length > 0 && (
                    <div
                      className="lindo-hairline-t flex flex-wrap gap-1.5 px-3 py-2"
                      style={{ backgroundColor: "var(--card-surface)" }}
                    >
                      {subs.map((sub) => (
                        <button
                          key={sub.id}
                          type="button"
                          onClick={() => onSelectCategoryInHome(sub.id)}
                          className="lindo-interactive inline-flex items-center gap-1 rounded-full px-2.5 py-0.5 text-[11.5px]"
                          style={{
                            border: "0.5px solid var(--hairline)",
                            color: "var(--ink-secondary)",
                          }}
                        >
                          {sub.readRestricted && <LinDoIcons.FaLock size={9.5} />}
                          <span>{sub.subLabel || sub.name}</span>
                        </button>
                      ))}
                    </div>
                  )}
                </div>
              );
            })}
          </div>
              </section>
            ),
            tags: (
              /* 3. 热门标签（1:1 对齐移动端官方矢量标签图标） */
              <section key="tags" data-discover-section="tags">
          <div
            className="mb-2.5 text-[13px] font-semibold"
            style={{ color: "var(--ink-secondary)" }}
          >
            热门标签
          </div>
          <div className="flex flex-wrap gap-2">
            {popularTags.map((tg) => {
              const tVis = resolveOfficialTagVisual(tg);
              const TagIcon = tVis ? tVis.Icon : LinDoIcons.FaTag;
              return (
                <button
                  key={tg}
                  type="button"
                  onClick={() => onSelectTagInHome(tg)}
                  className="lindo-interactive inline-flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-[12.8px] font-medium"
                  style={{
                    backgroundColor: "var(--subtle-surface)",
                    border: "0.5px solid var(--hairline)",
                    color: "var(--ink-primary)",
                  }}
                >
                  <TagIcon
                    size={12}
                    style={{ color: tVis ? tVis.color : "var(--ink-tertiary)" }}
                  />
                  <span>{tg}</span>
                </button>
              );
            })}
          </div>
              </section>
            ),
            ecosystem: (
              /* 4. 官方生态 */
              <section key="ecosystem" data-discover-section="ecosystem">
          <div
            className="mb-2.5 text-[13px] font-semibold"
            style={{ color: "var(--ink-secondary)" }}
          >
            官方生态
          </div>
          <div className="grid grid-cols-2 gap-2.5 @min-[640px]:grid-cols-4">
            {ecoPortals.map((p) => (
              <button
                key={p.title}
                type="button"
                onClick={() =>
                  onOpenPortalUrl(p.url, p.requiresAuth, p.guestTitle, p.guestSub)
                }
                className="lindo-interactive flex flex-col items-start justify-between rounded-2xl p-3.5 text-left"
                style={{
                  backgroundColor: "var(--subtle-surface)",
                  border: "0.5px solid var(--hairline)",
                }}
              >
                <span
                  className="mb-2.5 inline-flex rounded-xl p-2"
                  style={{
                    backgroundColor: `${p.color}1F`,
                    color: p.color,
                  }}
                >
                  {p.icon}
                </span>
                <div>
                  <div className="text-[13.5px] font-semibold" style={{ color: "var(--ink-primary)" }}>
                    {p.title}
                  </div>
                  <div className="mt-0.5 text-[11.5px]" style={{ color: "var(--ink-secondary)" }}>
                    {p.sub}
                  </div>
                </div>
              </button>
            ))}
          </div>
              </section>
            ),
          };
          return orderedSections.map((id) => sectionNodes[id]);
        })()}
        </div>
      </div>
    </div>
  );
};

