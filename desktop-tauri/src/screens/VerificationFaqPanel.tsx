// @contract
// Owned state:    expanded FAQ item index
// Inputs/Events:  VerificationFaqPanel, VERIFICATION_FAQ_ITEMS
// Forbidden:      network calls inside FAQ panel
// Log tag:        [desktop.screens.verify_faq]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/verificationRecovery.test.ts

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


export const VERIFICATION_FAQ_ITEMS: ReadonlyArray<{ question: string; answer: string }> = [
  {
    question: "用 Lindo 需要开梯子/代理吗？",
    answer:
      "不用，国内网络推荐直接裸连。Lindo 内置了免代理直连通道（DoH + ECH），使用自己的宽带/5G 独享 IP，比共用代理节点更稳、更少弹验证。",
  },
  {
    question: "验证框一直转圈刷不出来，或浏览器点完“允许”回 Lindo 还是登不上？",
    answer:
      "当前代理的“分流规则”把 L 站和验证码拆到了不同线路。任选一种即可解决：① 点弹窗里的「切换内置直连」，让 Lindo 自动绕开代理直连；② 若仍想走代理，把代理软件从“规则模式”临时切到「全局模式（Global）」，过完验证即可。",
  },
  {
    question: "刚过完验证，刷几下又弹验证或提示请求频繁（429）？",
    answer:
      "说明当前代理节点共用人数太多，或开启了“自动测速换节点”（中途变 IP 会让刚过的验证失效）。建议切到「内部默认」，或固定一个干净单节点。",
  },
  {
    question: "安卓端验证界面文字全变成小圆圈 ○○○○ 怎么办？",
    answer:
      "部分手机自定义字体与测试版系统 WebView 的兼容问题：① 先切到「内部默认」（干净 IP 大多免弹验证直接进站）；② 若仍需验证，恢复手机默认系统字体，或卸载 Android System WebView Beta 更新。",
  },
  {
    question: "校园网 / 公司内网直连也连不上怎么办？",
    answer:
      "部分内网屏蔽了公共加密 DNS（223.5.5.5 / 1.12.12.12），可先切换手机热点完成登录。",
  },
];

export function VerificationFaqPanel({
  initiallyOpen = false,
  compact = false,
}: {
  initiallyOpen?: boolean;
  compact?: boolean;
}) {
  const [open, setOpen] = useState(initiallyOpen);
  return (
    <div
      data-testid="verification-faq-panel"
      className={compact ? "mt-2 rounded-xl overflow-hidden" : "mt-2.5 rounded-xl overflow-hidden"}
      style={{
        backgroundColor: "var(--subtle-surface)",
        border: "0.5px solid var(--hairline)",
      }}
    >
      <button
        type="button"
        data-testid="verification-faq-toggle"
        onClick={() => setOpen((v) => !v)}
        className="lindo-interactive flex w-full items-center justify-between gap-2 px-3 py-2 text-left text-[12px] font-medium cursor-pointer"
        style={{ color: "var(--ink-primary)" }}
      >
        <span className="inline-flex items-center gap-1.5">
          <LinDoIcons.InfoCircle size={13.5} style={{ color: "var(--ink-secondary)" }} />
          <span>登录与验证常见问题</span>
        </span>
        <span className="text-[11px]" style={{ color: "var(--ink-tertiary)" }}>
          {open ? "收起" : "展开"}
        </span>
      </button>
      {open && (
        <div
          data-testid="verification-faq-content"
          className="space-y-2.5 px-3 pb-3 pt-1.5 text-[11.5px] leading-relaxed"
          style={{ borderTop: "0.5px solid var(--hairline)" }}
        >
          {VERIFICATION_FAQ_ITEMS.map((item, idx) => (
            <div key={idx} className="space-y-0.5">
              <div className="font-semibold" style={{ color: "var(--ink-primary)" }}>
                {idx + 1}. {item.question}
              </div>
              <div style={{ color: "var(--ink-secondary)" }}>{item.answer}</div>
            </div>
          ))}
        </div>
      )}
    </div>
  );
}

