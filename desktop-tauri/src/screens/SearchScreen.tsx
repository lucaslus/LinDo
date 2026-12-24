// @contract
// Owned state:    historyCloudSearchCache (bounded LRU), modal query/filter state
// Inputs/Events:  GlobalSearchModal, isValidSearchQuery, HOT_SEARCH_KEYWORDS
// Forbidden:      triggering foreground CF verification for background search
// Log tag:        [desktop.screens.search]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/tagBrowsingUx.test.ts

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
import { classifyVerifyRecoveryError, resolveVerifyRecoveryLabel, type SubLoadErrorState } from "./DiscoverScreen";

export const historyCloudSearchCache = new SearchResultLruCache<SearchableHistoryItem[]>(24, 60_000);

const CJK_CHAR_RE = /[\u4e00-\u9fff\u3400-\u4dbf\u3040-\u30ff\uac00-\ud7af]/;

export function isValidSearchQuery(raw: string): boolean {
  const q = raw.trim();
  if (!q) return false;
  if (CJK_CHAR_RE.test(q)) return q.length >= 1;
  return q.length >= 2;
}

export const HOT_SEARCH_KEYWORDS = [
  "Claude",
  "Cursor",
  "公益站",
  "Linux",
  "Docker",
  "API",
  "保级",
  "教程",
] as const;

/** 全站搜索结果行内容（普通搜索命中与粘贴帖子链接预览共用，保证两者视觉完全一致） */
const SearchHitRowBody: React.FC<{ hit: CommunitySearchHit; opened: boolean }> = ({ hit: h, opened }) => {
  const cv = resolveCategoryVisual(h.categoryName || "", h.categoryColorHex);
  return (
    <>
      <AvatarWithFlair
        username={h.username}
        avatarTemplate={h.avatarTemplate}
        sizePx={32}
        className="mt-0.5"
      />
      <div className="min-w-0 flex-1">
        <div className="min-w-0">
          <div title={opened ? "已浏览" : undefined} className="text-[13.8px] font-semibold"
            style={{ color: opened ? "var(--ink-secondary)" : "var(--ink-primary)" }}>
            {h.title}
            {h.postNumber > 1 && (
              <span
                className="ml-1.5 text-[11.5px]"
                style={{ color: "var(--brand-gold)" }}
              >
                #{h.postNumber} 楼
              </span>
            )}
          </div>
        </div>
        {h.blurb && (
          <p
            className="mt-0.5 line-clamp-2 text-[12px]"
            style={{ color: "var(--ink-secondary)" }}
          >
            {h.blurb}
          </p>
        )}
        <div
          className="mt-1 flex flex-wrap items-center gap-2 text-[11px]"
          style={{ color: "var(--ink-tertiary)" }}
        >
          {h.categoryName && (
            <LinDoCategoryBadge
              name={h.categoryName}
              fallbackColor={cv.dotColor}
              iconSize={10.5}
              className="text-[11px]"
            />
          )}
          {h.username && <span>@{h.username}</span>}
          {h.username && h.createdAt && <span>·</span>}
          {h.createdAt && <span>{formatRelativeTime(h.createdAt)}</span>}
          {h.postsCount > 0 && <span>· {h.postsCount} 帖</span>}
          {h.likeCount > 0 && <span>· {h.likeCount} 赞</span>}
        </div>
      </div>
    </>
  );
};

export const GlobalSearchModal: React.FC<{
  visible?: boolean;
  historyOwner?: string;
  readFloors?: Record<string, number>;
  categories?: CategoryMeta[];
  keepOpenTopics?: boolean;
  lastVerifiedAtMs?: number | null;
  onTriggerVerify?: () => void;
  onSelectHit: (
    topicId: number,
    title: string,
    postNumber?: number,
    opts?: { newTab?: boolean }
  ) => void;
  onInspectUser?: (username: string) => void;
  onSelectTag?: (tag: string) => void;
  onClose: () => void;
}> = ({
  visible = true,
  historyOwner = "guest",
  readFloors = {},
  categories = [],
  keepOpenTopics = false,
  lastVerifiedAtMs,
  onTriggerVerify,
  onSelectHit,
  onInspectUser,
  onSelectTag,
  onClose,
}) => {
  const globalSearchCache = useMemo(() => new SearchResultLruCache<Awaited<ReturnType<typeof searchCommunity>>>(32, 60_000), [historyOwner]);
  const userDirectoryCache = useMemo(() => new SearchResultLruCache<CommunitySearchUserHit[]>(24, 60_000), [historyOwner]);
  const [recent, setRecent] = useState(() => readRecentSearches(historyOwner));
  const inputRef = useRef<HTMLInputElement>(null);
  const queryInput = useImeSearchInput("");
  const query = queryInput.inputValue;
  const [searchScope, setSearchScope] = useState<"all" | "users">("all");
  const [submitted, setSubmitted] = useState<{
    scope: "all" | "users";
    query: string;
    order: "" | "latest" | "likes" | "views";
    filters: CommunitySearchFilters;
  } | null>(null);
  const [immediateNonce, setImmediateNonce] = useState(0);
  const [order, setOrder] = useState<"" | "latest" | "likes" | "views">("");
  const [showFilters, setShowFilters] = useState(false);
  const [categorySlug, setCategorySlug] = useState("");
  const tagFilterInput = useImeSearchInput("");
  const authorFilterInput = useImeSearchInput("");
  const tagFilter = tagFilterInput.committedValue;
  const authorFilter = authorFilterInput.committedValue;
  const [authorSuggestions, setAuthorSuggestions] = useState<CommunitySearchUserHit[]>([]);
  const [authorSuggestOpen, setAuthorSuggestOpen] = useState(false);
  const authorSuggestSeqRef = useRef(0);
  const [inTitle, setInTitle] = useState(false);
  const [solvedOnly, setSolvedOnly] = useState(false);
  const [afterDays, setAfterDays] = useState<number>(0);

  const [hits, setHits] = useState<CommunitySearchHit[]>([]);
  const displayedSearch = useRef("");
  const [openedResults, setOpenedResults] = useState<ReadonlySet<string>>(() => new Set());
  const [userHits, setUserHits] = useState<CommunitySearchUserHit[]>([]);
  const [tagHits, setTagHits] = useState<CommunitySearchTagHit[]>([]);
  const [page, setPage] = useState(1);
  const [hasMore, setHasMore] = useState(false);
  const [searching, setSearching] = useState(false);
  const [loadingMore, setLoadingMore] = useState(false);
  const [loadMoreError, setLoadMoreError] = useState<SubLoadErrorState | null>(null);
  const [error, setError] = useState<SubLoadErrorState | null>(null);
  const [resolvingDirectLink, setResolvingDirectLink] = useState(false);
  const searchSeqRef = useRef(0);
  const lastImmediateNonceRef = useRef(0);
  const lastHandledVerifyAtRef = useRef<number | null>(lastVerifiedAtMs ?? null);
  const recognizedLink = useMemo(() => extractPastedLinuxDoTopicLink(query), [query]);
  const previewOwner = historyOwner || "guest";
  const recognizedLinkKey = recognizedLink ? searchDirectLinkPreviewKey(recognizedLink, previewOwner) : "";
  const [directPreview, setDirectPreview] = useState<{
    key: string;
    hit: CommunitySearchHit | null;
    loading: boolean;
  }>({ key: "", hit: null, loading: false });
  useEffect(() => {
    if (!recognizedLink) {
      setDirectPreview({ key: "", hit: null, loading: false });
      return;
    }
    const key = recognizedLinkKey;
    const cached = getCachedSearchDirectLinkPreview(recognizedLink, previewOwner);
    if (cached || recognizedLink.kind !== "topic") {
      setDirectPreview({ key, hit: cached, loading: false });
      return;
    }
    setDirectPreview({ key, hit: null, loading: true });
    let cancelled = false;
    // 粘贴/输入过程中短暂去抖，避免逐字符触发请求
    const timer = setTimeout(() => {
      void fetchSearchDirectLinkPreview(recognizedLink, previewOwner).then((hit) => {
        if (!cancelled) setDirectPreview({ key, hit, loading: false });
      });
    }, 260);
    return () => {
      cancelled = true;
      clearTimeout(timer);
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [recognizedLinkKey]);
  const activeDirectPreview = directPreview.key === recognizedLinkKey ? directPreview : null;

  function openRecognizedLink(
    target: PastedLinuxDoLinkTarget,
    opts?: { newTab?: boolean }
  ) {
    if (target.kind === "topic") {
      onSelectHit(target.topicId, `话题 #${target.topicId}`, target.postNumber, opts);
      onClose();
      return;
    }
    if (resolvingDirectLink) return;
    setResolvingDirectLink(true);
    setError(null);
    void fetchPostLocationById(target.postId)
      .then((loc) => {
        if (loc && loc.topicId > 0) {
          onSelectHit(loc.topicId, `话题 #${loc.topicId}`, loc.postNumber, opts);
          onClose();
        } else {
          setError({
            message: `未能解析楼层短链 #${target.postId}，请检查链接是否有效`,
            needsVerify: false,
          });
        }
      })
      .catch((err) => {
        setError(classifyVerifyRecoveryError(err, `解析楼层短链 #${target.postId} 失败，请稍后重试`));
      })
      .finally(() => {
        setResolvingDirectLink(false);
      });
  }

  function updateRecent(next: string[]) {
    if (recent === next) return;
    setRecent(next);
    saveRecentSearches(historyOwner, next);
  }

  function recordTerm(raw: string) {
    if (isValidSearchQuery(raw) && !extractPastedLinuxDoTopicLink(raw)) {
      updateRecent(withRecentSearch(recent, raw));
    }
  }

  function canSubmitForScope(
    raw: string,
    scope: "all" | "users",
    filters: CommunitySearchFilters
  ): boolean {
    if (extractPastedLinuxDoTopicLink(raw)) {
      return true;
    }
    if (scope === "users") {
      return raw.trim().replace(/^[@＠]/, "").trim().length >= 1;
    }
    const fCount =
      (filters.categorySlug ? 1 : 0) +
      (filters.tag ? 1 : 0) +
      (filters.author ? 1 : 0) +
      (filters.inTitle ? 1 : 0) +
      (filters.solved ? 1 : 0) +
      (filters.afterDays && filters.afterDays > 0 ? 1 : 0);
    return isValidSearchQuery(raw) || fCount > 0;
  }

  function submitTerm(
    raw: string,
    overrides?: {
      scope?: "all" | "users";
      order?: "" | "latest" | "likes" | "views";
      filters?: CommunitySearchFilters;
      skipRecord?: boolean;
    }
  ) {
    if (queryInput.isComposing) return;
    const directLink = extractPastedLinuxDoTopicLink(raw);
    if (directLink) {
      setAuthorSuggestOpen(false);
      openRecognizedLink(directLink);
      return;
    }
    const nextScope = overrides?.scope ?? searchScope;
    const nextOrder = overrides?.order ?? order;
    const nextFilters = overrides?.filters ?? activeFilters;
    if (!canSubmitForScope(raw, nextScope, nextFilters)) return;
    const cleanQuery = raw.trim();
    const next = {
      scope: nextScope,
      query: cleanQuery,
      order: nextScope === "all" ? nextOrder : "",
      filters: nextScope === "all" ? nextFilters : {},
    };
    if (!overrides?.skipRecord) recordTerm(raw);
    queryInput.setDirect(raw);
    setAuthorSuggestOpen(false);
    if (JSON.stringify(submitted) === JSON.stringify(next)) {
      if (!searching) setImmediateNonce(n => n + 1);
    } else {
      setSubmitted(next);
    }
  }

  useEffect(() => {
    if (visible) inputRef.current?.focus({ preventScroll: true });
  }, [visible]);

  const activeFilters: CommunitySearchFilters = useMemo(
    () => ({
      categorySlug: categorySlug || undefined,
      tag: tagFilter.trim() || undefined,
      author: authorFilter.trim() || undefined,
      inTitle: inTitle || undefined,
      solved: solvedOnly || undefined,
      afterDays: afterDays > 0 ? afterDays : undefined,
    }),
    [categorySlug, tagFilter, authorFilter, inTitle, solvedOnly, afterDays]
  );

  const activeFilterCount =
    (categorySlug ? 1 : 0) +
    (tagFilter.trim() ? 1 : 0) +
    (authorFilter.trim() ? 1 : 0) +
    (inTitle ? 1 : 0) +
    (solvedOnly ? 1 : 0) +
    (afterDays > 0 ? 1 : 0);

  const topCategories = useMemo(
    () => categories.filter((c) => !c.parentId && c.slug),
    [categories]
  );

  const applyDiscreteSearchUpdate = (next: {
    order?: "" | "latest" | "likes" | "views";
    filters?: CommunitySearchFilters;
  }) => {
    if (!submitted || submitted.scope !== "all" || searchScope !== "all") return;
    const nextOrder = next.order ?? order;
    const nextFilters = next.filters ?? activeFilters;
    const effectiveQuery = query.trim() || submitted.query;
    if (!canSubmitForScope(effectiveQuery, "all", nextFilters)) {
      setSubmitted(null);
      return;
    }
    const payload = {
      scope: "all" as const,
      query: effectiveQuery,
      order: nextOrder,
      filters: nextFilters,
    };
    if (JSON.stringify(submitted) !== JSON.stringify(payload)) {
      setSubmitted(payload);
    }
  };

  const switchSearchScope = (nextScope: "all" | "users") => {
    if (nextScope === searchScope) return;
    setSearchScope(nextScope);
    setAuthorSuggestOpen(false);
    if (nextScope === "users") {
      setShowFilters(false);
      const targetQ = query.trim() || submitted?.query || "";
      if (canSubmitForScope(targetQ, "users", {})) {
        setSubmitted({ scope: "users", query: targetQ, order: "", filters: {} });
      } else {
        setSubmitted(null);
      }
    } else {
      const targetQ = query.trim() || submitted?.query || "";
      if (canSubmitForScope(targetQ, "all", activeFilters)) {
        setSubmitted({ scope: "all", query: targetQ, order, filters: activeFilters });
      } else {
        setSubmitted(null);
      }
    }
  };

  const searchPostsByAuthor = (username: string) => {
    const clean = username.trim().replace(/^[@＠]/, "");
    if (!clean) return;
    const nextFilters: CommunitySearchFilters = {
      ...activeFilters,
      author: clean,
    };
    setSearchScope("all");
    setShowFilters(true);
    setAuthorSuggestOpen(false);
    queryInput.setDirect("");
    authorFilterInput.setDirect(clean);
    setSubmitted({
      scope: "all",
      query: "",
      order,
      filters: nextFilters,
    });
  };

  useEffect(() => {
    if (!showFilters || searchScope !== "all" || authorFilterInput.isComposing) {
      setAuthorSuggestions([]);
      return;
    }
    const clean = authorFilterInput.inputValue.trim().replace(/^[@＠]/, "").trim();
    if (!clean) {
      setAuthorSuggestions([]);
      return;
    }
    const seq = ++authorSuggestSeqRef.current;
    const timer = setTimeout(() => {
      searchDirectoryUsers(clean, 6)
        .then((users) => {
          if (authorSuggestSeqRef.current === seq) {
            setAuthorSuggestions(users);
          }
        })
        .catch(() => {
          if (authorSuggestSeqRef.current === seq) {
            setAuthorSuggestions([]);
          }
        });
    }, 240);
    return () => clearTimeout(timer);
  }, [showFilters, searchScope, authorFilterInput.inputValue, authorFilterInput.isComposing]);

  const draftChanged =
    !!submitted &&
    (submitted.scope !== searchScope ||
      submitted.query !== query.trim() ||
      (searchScope === "all" &&
        (submitted.order !== order ||
          JSON.stringify(submitted.filters) !== JSON.stringify(activeFilters))));

  useEffect(() => {
    const seq = ++searchSeqRef.current;
    setLoadingMore(false);
    setLoadMoreError(null);
    setError(null);
    setPage(1);
    setHasMore(false);
    const scope = JSON.stringify([submitted?.scope, submitted?.query, submitted?.filters]);
    if (displayedSearch.current !== scope) {
      displayedSearch.current = scope;
      setOpenedResults(new Set());
    }
    setHits([]);
    setUserHits([]);
    setTagHits([]);
    if (!submitted) {
      setSearching(false);
      return;
    }
    const cacheKey = JSON.stringify(submitted);
    const forceRefresh = lastImmediateNonceRef.current !== immediateNonce;
    lastImmediateNonceRef.current = immediateNonce;

    if (submitted.scope === "users") {
      const cachedUsers = !forceRefresh && userDirectoryCache.get(cacheKey);
      if (cachedUsers) {
        setUserHits(cachedUsers);
        setSearching(false);
        return;
      }
      let cancelled = false;
      setSearching(true);
      searchDirectoryUsers(submitted.query, 20)
        .then((users) => {
          if (cancelled || searchSeqRef.current !== seq) return;
          userDirectoryCache.set(cacheKey, users);
          setUserHits(users);
        })
        .catch((err) => {
          if (!cancelled) setError(classifyVerifyRecoveryError(err, "搜索用户失败，请稍后重试"));
        })
        .finally(() => {
          if (!cancelled) setSearching(false);
        });
      return () => {
        cancelled = true;
      };
    }

    const cached = !forceRefresh && globalSearchCache.get(cacheKey);
    const show = (res: Awaited<ReturnType<typeof searchCommunity>>) => {
      setHits(res.posts);
      setUserHits(res.users);
      setTagHits(res.tags);
      setHasMore(res.hasMore);
    };
    if (cached) {
      show(cached);
      setSearching(false);
      return;
    }
    let cancelled = false;
    setSearching(true);
    searchCommunity(submitted.query, 1, submitted.order || null, submitted.filters)
      .then(res => {
        if (cancelled || searchSeqRef.current !== seq) return;
        globalSearchCache.set(cacheKey, res);
        show(res);
      })
      .catch(err => {
        if (!cancelled) setError(classifyVerifyRecoveryError(err, "搜索失败，请稍后重试"));
      })
      .finally(() => { if (!cancelled) setSearching(false); });
    return () => { cancelled = true; };
  }, [submitted, immediateNonce, globalSearchCache, userDirectoryCache]);

  const handleLoadMore = async () => {
    if (!submitted || submitted.scope !== "all" || draftChanged || searching || loadingMore || !hasMore) return;
    const nextPage = page + 1;
    const seq = searchSeqRef.current;
    setLoadingMore(true);
    setLoadMoreError(null);
    try {
      const res = await searchCommunity(submitted.query, nextPage, submitted.order || null, submitted.filters);
      if (seq !== searchSeqRef.current) return;
      setHits((prev) => [...prev, ...res.posts]);
      setPage(nextPage);
      setHasMore(res.hasMore);
    } catch (err: any) {
      if (seq === searchSeqRef.current) {
        setLoadMoreError(classifyVerifyRecoveryError(err, "加载更多结果失败，请重试"));
      }
    } finally {
      if (seq === searchSeqRef.current) setLoadingMore(false);
    }
  };

  useEffect(() => {
    if (!visible || !lastVerifiedAtMs || lastVerifiedAtMs === lastHandledVerifyAtRef.current) return;
    lastHandledVerifyAtRef.current = lastVerifiedAtMs;
    if (error) {
      setImmediateNonce((n) => n + 1);
    } else if (loadMoreError && hasMore) {
      void handleLoadMore();
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [visible, lastVerifiedAtMs, error, loadMoreError, hasMore]);

  const resetFilters = () => {
    setCategorySlug("");
    tagFilterInput.setDirect("");
    authorFilterInput.setDirect("");
    setAuthorSuggestions([]);
    setAuthorSuggestOpen(false);
    setInTitle(false);
    setSolvedOnly(false);
    setAfterDays(0);
    applyDiscreteSearchUpdate({ filters: {} });
  };

  return (
    <div
      role="dialog" aria-label="全站搜索"
      aria-modal={visible ? "true" : undefined}
      aria-hidden={visible ? undefined : true}
      style={visible ? undefined : { display: "none" }}
      className="fixed inset-0 z-50 flex items-start justify-center bg-black/62 pt-12 px-4"
      onClick={onClose}
    >
      <div
        className="flex h-[min(620px,82vh)] w-[680px] max-w-full flex-col rounded-2xl shadow-2xl overflow-hidden"
        style={{
          backgroundColor: "var(--card-surface)",
          border: "0.5px solid var(--hairline)",
        }}
        onClick={(e) => e.stopPropagation()}
      >
        <div className="flex items-center gap-2.5 px-4 py-3">
          <LinDoIcons.Search size={17} style={{ color: "var(--brand-gold)" }} />
          <input
            type="text"
            ref={inputRef}
            {...queryInput.inputProps}
            onKeyDown={(e) => {
              if (isImeComposingEvent(e)) return;
              if (e.key === "Enter") {
                e.preventDefault();
                submitTerm(query);
              }
            }}
            placeholder={
              searchScope === "users"
                ? "输入用户名或昵称查找佬友..."
                : "搜索话题、#标签、@用户 或粘贴帖子链接..."
            }
            className="flex-1 bg-transparent text-[14.5px] outline-none"
            style={{ color: "var(--ink-primary)" }}
          />
          {query && (
            <button
              type="button"
              aria-label="清空搜索词"
              onClick={() => { setSubmitted(null); setError(null); queryInput.setDirect(""); inputRef.current?.focus(); }}
              className="lindo-interactive rounded-full p-1"
            >
              <LinDoIcons.Close size={13.5} style={{ color: "var(--ink-tertiary)" }} />
            </button>
          )}
          <button
            type="button"
            disabled={queryInput.isComposing || resolvingDirectLink || !canSubmitForScope(query, searchScope, activeFilters)}
            onClick={() => submitTerm(query)}
            className="lindo-interactive rounded-lg px-2 py-1 text-sm font-semibold disabled:opacity-40"
            style={{ color: "var(--active-chip-text)" }}
          >
            {recognizedLink ? (resolvingDirectLink ? "解析中" : "直达") : "搜索"}
          </button>
          <button
            type="button"
            aria-label="关闭搜索" onClick={onClose}
            className="lindo-interactive rounded-full p-1"
          >
            <LinDoIcons.Close size={15} />
          </button>
        </div>

        {/* 范围切换（综合 / 用户）+ 搜索排序切换条 + 高级筛选展开 */}
        <div className="lindo-hairline-b flex items-center justify-between gap-2 px-4 py-2">
          <div className="no-scrollbar flex items-center gap-1.5 overflow-x-auto">
            <div
              className="mr-1 inline-flex shrink-0 items-center rounded-full p-0.5"
              style={{
                backgroundColor: "var(--subtle-surface)",
                border: "0.5px solid var(--hairline)",
              }}
            >
              {(
                [
                  { key: "all", label: "综合" },
                  { key: "users", label: "用户" },
                ] as const
              ).map((tab) => (
                <button
                  key={tab.key}
                  type="button"
                  data-search-scope={tab.key}
                  onClick={() => switchSearchScope(tab.key)}
                  className="shrink-0 rounded-full px-2.5 py-0.5 text-[11.8px] font-semibold cursor-pointer transition-colors"
                  style={{
                    backgroundColor:
                      searchScope === tab.key ? "var(--active-chip-bg)" : "transparent",
                    color:
                      searchScope === tab.key ? "var(--active-chip-text)" : "var(--ink-secondary)",
                  }}
                >
                  {tab.label}
                </button>
              ))}
            </div>

            {searchScope === "all" ? (
              [
                { key: "", label: "相关性" },
                { key: "latest", label: "最新发帖" },
                { key: "likes", label: "最多获赞" },
                { key: "views", label: "最多浏览" },
              ].map((opt) => (
                <button
                  key={opt.key}
                  type="button"
                  onClick={() => {
                    const nextOrder = opt.key as "" | "latest" | "likes" | "views";
                    setOrder(nextOrder);
                    applyDiscreteSearchUpdate({ order: nextOrder });
                  }}
                  className="shrink-0 rounded-full px-3 py-0.5 text-[11.8px] font-medium cursor-pointer"
                  style={{
                    backgroundColor:
                      order === opt.key ? "var(--active-chip-bg)" : "var(--subtle-surface)",
                    color:
                      order === opt.key ? "var(--active-chip-text)" : "var(--ink-secondary)",
                  }}
                >
                  {opt.label}
                </button>
              ))
            ) : (
              <span className="text-[11.5px]" style={{ color: "var(--ink-tertiary)" }}>
                按用户名或昵称直达主页与帖子
              </span>
            )}
          </div>

          {searchScope === "all" && (
            <button
              type="button"
              onClick={() => setShowFilters((v) => !v)}
              className="lindo-interactive flex shrink-0 items-center gap-1 rounded-full px-2.5 py-0.5 text-[11.8px] font-medium"
              style={{
                backgroundColor:
                  showFilters || activeFilterCount > 0
                    ? "var(--active-chip-bg)"
                    : "var(--subtle-surface)",
                color:
                  showFilters || activeFilterCount > 0
                    ? "var(--active-chip-text)"
                    : "var(--ink-secondary)",
              }}
            >
              <span>高级筛选{activeFilterCount > 0 ? ` (${activeFilterCount})` : ""}</span>
              {showFilters ? <LinDoIcons.ChevronUp size={11.5} /> : <LinDoIcons.ChevronDown size={11.5} />}
            </button>
          )}
        </div>

        {/* 高级过滤条件面板 */}
        {searchScope === "all" && showFilters && (
          <div
            className="lindo-hairline-b space-y-2.5 px-4 py-2.5 text-[12px]"
            style={{ backgroundColor: "var(--subtle-surface)" }}
          >
            <div className="grid grid-cols-1 gap-2 sm:grid-cols-3">
              <select
                value={categorySlug}
                onChange={(e) => {
                  const nextSlug = e.target.value;
                  setCategorySlug(nextSlug);
                  applyDiscreteSearchUpdate({
                    filters: { ...activeFilters, categorySlug: nextSlug || undefined },
                  });
                }}
                className="h-8 rounded-lg px-2.5 text-[12px] outline-none"
                style={{
                  backgroundColor: "var(--card-surface)",
                  border: "0.5px solid var(--hairline)",
                  color: "var(--ink-primary)",
                }}
              >
                <option value="">全部版块</option>
                {topCategories.map((c) => (
                  <option key={c.id} value={c.slug}>
                    {c.displayName}
                  </option>
                ))}
              </select>
              <input
                type="text"
                {...tagFilterInput.inputProps}
                onKeyDown={(e) => {
                  if (isImeComposingEvent(e)) return;
                  if (e.key === "Enter") {
                    e.preventDefault();
                    submitTerm(query);
                  }
                }}
                placeholder="限定标签（如 Claude）"
                className="h-8 rounded-lg px-2.5 text-[12px] outline-none"
                style={{
                  backgroundColor: "var(--card-surface)",
                  border: "0.5px solid var(--hairline)",
                  color: "var(--ink-primary)",
                }}
              />
              <div className="relative">
                <input
                  type="text"
                  {...authorFilterInput.inputProps}
                  onFocus={() => setAuthorSuggestOpen(true)}
                  onBlur={() => setTimeout(() => setAuthorSuggestOpen(false), 160)}
                  onChange={(e) => {
                    authorFilterInput.inputProps.onChange(e);
                    setAuthorSuggestOpen(true);
                  }}
                  onKeyDown={(e) => {
                    if (isImeComposingEvent(e)) return;
                    if (e.key === "Enter") {
                      e.preventDefault();
                      setAuthorSuggestOpen(false);
                      submitTerm(query);
                    } else if (e.key === "Escape") {
                      setAuthorSuggestOpen(false);
                    }
                  }}
                  placeholder="限定作者（@用户名）"
                  className="h-8 w-full rounded-lg px-2.5 text-[12px] outline-none"
                  style={{
                    backgroundColor: "var(--card-surface)",
                    border: "0.5px solid var(--hairline)",
                    color: "var(--ink-primary)",
                  }}
                />
                {authorSuggestOpen && authorSuggestions.length > 0 && (
                  <div
                    data-author-suggestions="1"
                    className="absolute left-0 right-0 top-9 z-30 max-h-48 overflow-y-auto rounded-lg py-1 shadow-xl"
                    style={{
                      backgroundColor: "var(--card-surface)",
                      border: "0.5px solid var(--hairline)",
                    }}
                  >
                    {authorSuggestions.map((u) => (
                      <button
                        key={u.username}
                        type="button"
                        data-author-suggestion={u.username}
                        onMouseDown={(e) => {
                          e.preventDefault();
                          authorFilterInput.setDirect(u.username);
                          setAuthorSuggestOpen(false);
                          applyDiscreteSearchUpdate({
                            filters: { ...activeFilters, author: u.username },
                          });
                        }}
                        className="lindo-interactive flex w-full items-center gap-2 px-2.5 py-1.5 text-left text-[12px]"
                        style={{ color: "var(--ink-primary)" }}
                      >
                        <AvatarWithFlair
                          username={u.username}
                          avatarTemplate={u.avatarTemplate}
                          sizePx={18}
                        />
                        <span className="truncate font-medium">@{u.username}</span>
                        {u.name && u.name !== u.username && (
                          <span className="truncate text-[11px]" style={{ color: "var(--ink-tertiary)" }}>
                            {u.name}
                          </span>
                        )}
                      </button>
                    ))}
                  </div>
                )}
              </div>
            </div>

            <div className="flex flex-wrap items-center justify-between gap-2">
              <div className="flex flex-wrap items-center gap-1.5">
                <button
                  type="button"
                  onClick={() => {
                    const nextVal = !inTitle;
                    setInTitle(nextVal);
                    applyDiscreteSearchUpdate({
                      filters: { ...activeFilters, inTitle: nextVal || undefined },
                    });
                  }}
                  className="rounded-full px-2.5 py-0.5 text-[11.5px] font-medium cursor-pointer"
                  style={{
                    backgroundColor: inTitle ? "var(--active-chip-bg)" : "var(--card-surface)",
                    color: inTitle ? "var(--active-chip-text)" : "var(--ink-secondary)",
                    border: "0.5px solid var(--hairline)",
                  }}
                >
                  仅搜标题
                </button>
                <button
                  type="button"
                  onClick={() => {
                    const nextVal = !solvedOnly;
                    setSolvedOnly(nextVal);
                    applyDiscreteSearchUpdate({
                      filters: { ...activeFilters, solved: nextVal || undefined },
                    });
                  }}
                  className="rounded-full px-2.5 py-0.5 text-[11.5px] font-medium cursor-pointer"
                  style={{
                    backgroundColor: solvedOnly ? "var(--active-chip-bg)" : "var(--card-surface)",
                    color: solvedOnly ? "var(--active-chip-text)" : "var(--ink-secondary)",
                    border: "0.5px solid var(--hairline)",
                  }}
                >
                  仅已解答
                </button>
                {(
                  [
                    { days: 7, label: "近 7 天" },
                    { days: 30, label: "近 30 天" },
                    { days: 365, label: "近一年" },
                  ] as const
                ).map((d) => (
                  <button
                    key={d.days}
                    type="button"
                    onClick={() => {
                      const nextDays = afterDays === d.days ? 0 : d.days;
                      setAfterDays(nextDays);
                      applyDiscreteSearchUpdate({
                        filters: { ...activeFilters, afterDays: nextDays > 0 ? nextDays : undefined },
                      });
                    }}
                    className="rounded-full px-2.5 py-0.5 text-[11.5px] font-medium cursor-pointer"
                    style={{
                      backgroundColor:
                        afterDays === d.days ? "var(--active-chip-bg)" : "var(--card-surface)",
                      color:
                        afterDays === d.days ? "var(--active-chip-text)" : "var(--ink-secondary)",
                      border: "0.5px solid var(--hairline)",
                    }}
                  >
                    {d.label}
                  </button>
                ))}
              </div>
              {activeFilterCount > 0 && (
                <button
                  type="button"
                  onClick={resetFilters}
                  className="text-[11.5px] hover:underline cursor-pointer"
                  style={{ color: "var(--ink-tertiary)" }}
                >
                  清空筛选
                </button>
              )}
            </div>
          </div>
        )}

        <div className="lindo-scroll flex-1 divide-y">
          {recognizedLink && (
            <button
              type="button"
              data-testid="search-direct-topic-link"
              disabled={resolvingDirectLink}
              onMouseDown={(e) => {
                if (e.button === 1 && keepOpenTopics) e.preventDefault();
              }}
              onAuxClick={(e) => {
                if (e.button === 1) {
                  e.preventDefault();
                  openRecognizedLink(recognizedLink, { newTab: true });
                }
              }}
              onClick={(e) => {
                openRecognizedLink(
                  recognizedLink,
                  e.metaKey || e.ctrlKey ? { newTab: true } : undefined
                );
              }}
              className="lindo-interactive flex w-full items-start gap-3 px-4 py-3 text-left disabled:opacity-60"
            >
              {activeDirectPreview?.hit ? (
                <SearchHitRowBody hit={activeDirectPreview.hit} opened={activeDirectPreview.hit.visited === true} />
              ) : (
                <>
                  {activeDirectPreview?.loading ? (
                    <div className="lindo-shimmer mt-0.5 h-8 w-8 shrink-0 rounded-full" />
                  ) : (
                    <div
                      className="mt-0.5 flex h-8 w-8 shrink-0 items-center justify-center rounded-full"
                      style={{ backgroundColor: "var(--subtle-surface)", color: "var(--ink-tertiary)" }}
                    >
                      <LinDoIcons.Link size={14} />
                    </div>
                  )}
                  <div className="min-w-0 flex-1">
                    <div className="text-[13.8px] font-semibold" style={{ color: "var(--ink-primary)" }}>
                      {formatSearchDirectLinkFallbackTitle(recognizedLink)}
                    </div>
                    {activeDirectPreview?.loading ? (
                      <div className="mt-1.5 space-y-1.5">
                        <div className="lindo-shimmer h-3 w-full rounded" />
                        <div className="lindo-shimmer h-3 w-1/3 rounded" />
                      </div>
                    ) : (
                      <p className="mt-0.5 truncate text-[12px]" style={{ color: "var(--ink-tertiary)" }}>
                        {recognizedLink.matchedUrl}
                      </p>
                    )}
                  </div>
                </>
              )}
            </button>
          )}
          {!query.trim() && recent.length > 0 && (
            <section aria-label="搜索记录" className="space-y-2 px-6 pt-4 pb-3">
              <div className="flex items-center justify-between text-[12px]" style={{ color: "var(--ink-secondary)" }}>
                <span>搜索记录</span>
                <button type="button" onClick={() => updateRecent([])} className="lindo-interactive rounded px-2 py-1">清空记录</button>
              </div>
              <div className="flex flex-wrap gap-2">
                {recent.map(term => (
                  <div key={term} className="inline-flex max-w-full items-center rounded-full text-[12px]" style={{ backgroundColor: "var(--subtle-surface)" }}>
                    <button type="button" className="min-w-0 truncate rounded-full pl-3 pr-1 py-1" onClick={() => submitTerm(term)}>{term}</button>
                    <button type="button" className="lindo-interactive shrink-0 rounded-full p-1.5" aria-label={`删除搜索记录：${term}`} onClick={() => updateRecent(recent.filter(t => t !== term))}>
                      <LinDoIcons.Close size={13} />
                    </button>
                  </div>
                ))}
              </div>
            </section>
          )}
          {draftChanged && !recognizedLink ? (
            <p className="p-6 text-center text-[12.5px]" style={{ color: "var(--ink-secondary)" }}>点击搜索或按回车查看结果</p>
          ) : searching ? (
            <div>
              {Array.from({ length: 6 }).map((_, i) => (
                <div key={i} className="flex items-start gap-3 px-4 py-3.5">
                  <div className="lindo-shimmer mt-0.5 h-8 w-8 shrink-0 rounded-full" />
                  <div className="min-w-0 flex-1 space-y-2">
                    <div className="lindo-shimmer h-4 w-3/4 rounded" />
                    <div className="lindo-shimmer h-3 w-full rounded" />
                    <div className="lindo-shimmer h-3 w-1/3 rounded" />
                  </div>
                </div>
              ))}
            </div>
          ) : error ? (
            <div className="flex flex-col items-center justify-center p-8 text-center">
              <p className="text-[12.5px]" style={{ color: "var(--error-fg)" }}>
                {error.message}
              </p>
              <div className="mt-3 flex items-center gap-2">
                {resolveVerifyRecoveryLabel(error) && onTriggerVerify && (
                  <button
                    type="button"
                    onClick={onTriggerVerify}
                    className="rounded-full px-4 py-1 text-[12px] font-semibold cursor-pointer"
                    style={{
                      backgroundColor: "var(--publish-btn-bg)",
                      color: "var(--publish-btn-fg)",
                    }}
                  >
                    {resolveVerifyRecoveryLabel(error)}
                  </button>
                )}
                <button
                  type="button"
                  onClick={() => setImmediateNonce((n) => n + 1)}
                  className="rounded-full px-4 py-1 text-[12px] font-semibold cursor-pointer"
                  style={
                    resolveVerifyRecoveryLabel(error) && onTriggerVerify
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
          ) : hits.length === 0 && userHits.length === 0 && tagHits.length === 0 ? (
            recognizedLink && !submitted ? null : !submitted ? (
              searchScope === "users" ? (
                <div className="p-8 text-center text-[12.5px]" style={{ color: "var(--ink-tertiary)" }}>
                  输入用户名或昵称后按回车，快速查看佬友主页或 TA 发布的帖子
                </div>
              ) : (
                <div className="space-y-4 p-6">
                  <div className="text-center text-[12.5px]" style={{ color: "var(--ink-tertiary)" }}>
                    输入关键词或选择版块后，点击搜索或按回车
                  </div>
                  <div className="space-y-2">
                    <div className="text-[11.5px] font-medium" style={{ color: "var(--ink-tertiary)" }}>
                      热门搜索
                    </div>
                    <div className="flex flex-wrap gap-1.5">
                      {HOT_SEARCH_KEYWORDS.map((kw) => (
                        <button
                          key={kw}
                          type="button"
                          onClick={() => submitTerm(kw)}
                          className="lindo-interactive rounded-full px-3 py-1 text-[12px] font-medium"
                          style={{
                            backgroundColor: "var(--subtle-surface)",
                            border: "0.5px solid var(--hairline)",
                            color: "var(--ink-primary)",
                          }}
                        >
                          {kw}
                        </button>
                      ))}
                    </div>
                  </div>
                </div>
              )
            ) : (
              <div className="p-8 text-center text-[12.5px]" style={{ color: "var(--ink-tertiary)" }}>
                {searchScope === "users"
                  ? "未找到匹配的佬友，试试检查用户名拼写"
                  : "未找到匹配结果，试试其他关键词或放宽筛选"}
              </div>
            )
          ) : searchScope === "users" ? (
            <div className="divide-y">
              {userHits.map((u) => (
                <div
                  key={u.username}
                  data-user-search-card={u.username}
                  className="flex items-center justify-between gap-3 px-4 py-3"
                >
                  <button
                    type="button"
                    onClick={() => {
                      if (onInspectUser) {
                        onClose();
                        onInspectUser(u.username);
                      } else {
                        searchPostsByAuthor(u.username);
                      }
                    }}
                    className="lindo-interactive flex min-w-0 flex-1 items-center gap-3 rounded-xl p-1 text-left"
                  >
                    <AvatarWithFlair
                      username={u.username}
                      avatarTemplate={u.avatarTemplate}
                      sizePx={36}
                    />
                    <div className="min-w-0 flex-1">
                      <div className="flex items-center gap-1.5">
                        <span
                          className="truncate text-[13.8px] font-semibold"
                          style={{ color: "var(--ink-primary)" }}
                        >
                          {u.name && u.name !== u.username ? u.name : `@${u.username}`}
                        </span>
                        {typeof u.trustLevel === "number" && (
                          <span
                            className="shrink-0 rounded px-1.5 py-[1px] text-[10.5px] font-medium tabular-nums"
                            style={{
                              backgroundColor: "var(--subtle-surface)",
                              color: "var(--ink-tertiary)",
                            }}
                          >
                            Lv{u.trustLevel}
                          </span>
                        )}
                      </div>
                      <div className="truncate text-[12px]" style={{ color: "var(--ink-secondary)" }}>
                        @{u.username}
                      </div>
                    </div>
                  </button>
                  <div className="flex shrink-0 items-center gap-1.5">
                    {onInspectUser && (
                      <button
                        type="button"
                        data-user-action-profile={u.username}
                        onClick={() => {
                          onClose();
                          onInspectUser(u.username);
                        }}
                        className="lindo-interactive rounded-full px-2.5 py-1 text-[11.5px] font-medium"
                        style={{
                          backgroundColor: "var(--subtle-surface)",
                          border: "0.5px solid var(--hairline)",
                          color: "var(--ink-primary)",
                        }}
                      >
                        看主页
                      </button>
                    )}
                    <button
                      type="button"
                      data-user-action-posts={u.username}
                      onClick={() => searchPostsByAuthor(u.username)}
                      className="lindo-interactive rounded-full px-2.5 py-1 text-[11.5px] font-medium"
                      style={{
                        backgroundColor: "var(--active-chip-bg)",
                        color: "var(--active-chip-text)",
                      }}
                    >
                      看他的帖子
                    </button>
                  </div>
                </div>
              ))}
            </div>
          ) : (
            <>
              {(userHits.length > 0 || tagHits.length > 0) && (
                <div className="space-y-2 px-4 py-2.5" style={{ backgroundColor: "color-mix(in srgb, var(--subtle-surface) 45%, transparent)" }}>
                  {userHits.length > 0 && (
                    <div className="flex flex-wrap items-center gap-1.5">
                      <span className="text-[11px]" style={{ color: "var(--ink-tertiary)" }}>
                        相关用户
                      </span>
                      {userHits.map((u) => (
                        <div
                          key={u.username}
                          data-inline-user-hit={u.username}
                          className="inline-flex items-center overflow-hidden rounded-full text-[11.8px]"
                          style={{
                            backgroundColor: "var(--card-surface)",
                            border: "0.5px solid var(--hairline)",
                            color: "var(--ink-primary)",
                          }}
                        >
                          <button
                            type="button"
                            onClick={() => {
                              if (onInspectUser) {
                                onClose();
                                onInspectUser(u.username);
                              } else {
                                searchPostsByAuthor(u.username);
                              }
                            }}
                            className="lindo-interactive inline-flex items-center gap-1.5 py-0.5 pl-1 pr-2"
                          >
                            <AvatarWithFlair
                              username={u.username}
                              avatarTemplate={u.avatarTemplate}
                              sizePx={16}
                            />
                            <span className="font-medium">@{u.username}</span>
                            {u.name && u.name !== u.username && (
                              <span className="max-w-[84px] truncate text-[11px]" style={{ color: "var(--ink-tertiary)" }}>
                                {u.name}
                              </span>
                            )}
                          </button>
                          <button
                            type="button"
                            data-inline-user-posts={u.username}
                            title={`查看 @${u.username} 的帖子`}
                            onClick={() => searchPostsByAuthor(u.username)}
                            className="lindo-interactive border-l px-2 py-0.5 text-[11px] font-medium"
                            style={{
                              borderColor: "var(--hairline)",
                              color: "var(--active-chip-text)",
                            }}
                          >
                            看帖
                          </button>
                        </div>
                      ))}
                    </div>
                  )}
                  {tagHits.length > 0 && (
                    <div className="flex flex-wrap items-center gap-1.5">
                      <span className="text-[11px]" style={{ color: "var(--ink-tertiary)" }}>
                        标签
                      </span>
                      {tagHits.map((tg) => (
                        <button
                          key={tg.name}
                          type="button"
                          onClick={() => {
                            if (onSelectTag) {
                              onClose();
                              onSelectTag(tg.name);
                            }
                          }}
                          className="lindo-interactive inline-flex items-center gap-1 rounded-md px-2 py-0.5 text-[11.5px]"
                          style={{
                            backgroundColor: "var(--card-surface)",
                            border: "0.5px solid var(--hairline)",
                            color: "var(--active-chip-text)",
                          }}
                        >
                          <span>#{tg.name}</span>
                          {tg.topicCount > 0 && (
                            <span style={{ color: "var(--ink-tertiary)" }}>{tg.topicCount}</span>
                          )}
                        </button>
                      ))}
                    </div>
                  )}
                </div>
              )}

              {hits.map((h) => {
                const resultKey = `${h.topicId}:${h.postNumber}`;
                const opened = openedResults.has(resultKey) || (readFloors[String(h.topicId)] ?? 0) > 0 || h.visited === true;
                return (
                  <button
                    key={h.id}
                    type="button"
                    onMouseDown={(e) => {
                      if (e.button === 1 && keepOpenTopics) e.preventDefault();
                    }}
                    onAuxClick={(e) => {
                      if (e.button === 1) {
                        e.preventDefault();
                        setOpenedResults((previous) =>
                          previous.has(resultKey) ? previous : new Set(previous).add(resultKey)
                        );
                        onSelectHit(h.topicId, h.title, h.postNumber, { newTab: true });
                        onClose();
                      }
                    }}
                    onClick={(e) => {
                      setOpenedResults((previous) =>
                        previous.has(resultKey) ? previous : new Set(previous).add(resultKey)
                      );
                      if (e.metaKey || e.ctrlKey) {
                        onSelectHit(h.topicId, h.title, h.postNumber, { newTab: true });
                      } else {
                        onSelectHit(h.topicId, h.title, h.postNumber);
                      }
                      onClose();
                    }}
                    className="lindo-interactive flex w-full items-start gap-3 px-4 py-3 text-left"
                  >
                    <SearchHitRowBody hit={h} opened={opened} />
                  </button>
                );
              })}

              {hasMore && (
                <div className="py-3 text-center">
                  {loadMoreError && (
                    <div
                      className="mb-1.5 flex items-center justify-center gap-2 text-[11.5px]"
                      style={{ color: "var(--error-fg)" }}
                    >
                      <span>{loadMoreError.message}</span>
                      {resolveVerifyRecoveryLabel(loadMoreError) && onTriggerVerify && (
                        <button
                          type="button"
                          onClick={onTriggerVerify}
                          className="rounded-full px-2.5 py-0.5 text-[11px] font-semibold cursor-pointer"
                          style={{
                            backgroundColor: "var(--publish-btn-bg)",
                            color: "var(--publish-btn-fg)",
                          }}
                        >
                          {resolveVerifyRecoveryLabel(loadMoreError)}
                        </button>
                      )}
                    </div>
                  )}
                  <button
                    type="button"
                    disabled={loadingMore}
                    onClick={handleLoadMore}
                    className="lindo-interactive rounded-full px-4 py-1 text-[12px] font-medium"
                    style={{ color: "var(--active-chip-text)" }}
                  >
                    {loadingMore
                      ? "加载中..."
                      : loadMoreError
                        ? "重试加载更多"
                        : "加载更多搜索结果"}
                  </button>
                </div>
              )}
            </>
          )}
        </div>
      </div>
    </div>
  );
};

/* ==================== 8. 公开用户名片（完整资料、统计、4 分栏动态/徽章、关注与私信） ==================== */
export function formatProfileReadTime(seconds: number): string {
  if (!seconds || seconds <= 0) return "0 分钟";
  const hours = Math.floor(seconds / 3600);
  if (hours > 0) return `${hours} 小时`;
  return `${Math.max(1, Math.floor(seconds / 60))} 分钟`;
}

export function userActionTypeLabel(actionType: number): string {
  switch (actionType) {
    case 1:
      return "送出赞";
    case 2:
      return "获得赞";
    case 4:
      return "发表主题";
    case 5:
      return "发表回复";
    default:
      return "社区动态";
  }
}

