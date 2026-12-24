// @contract
// Owned state:    local modal form state (category, title, body, attachments, submitting)
// Inputs/Events:  AuthorFeedbackModal, buildAuthorFeedbackPayload, FeedbackCategoryKey
// Forbidden:      module-level mutable singletons, leaking sensitive tokens into diagnostic snippets
// Log tag:        [desktop.profile.feedback]
// Targeted test:  scripts/fast-verify.sh --desktop-ts-only

// @contract
// Owned state:    local profile/settings/feedback modal state
// Inputs/Events:  ProfileSettingsView, buildAuthorFeedbackPayload, formatSiteVerifyStatusLabel
// Forbidden:      mutating session_generation outside BridgeEngine
// Log tag:        [desktop.screens.profile]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/pinnedButtonAndFeedbackModal.test.ts

import { isPrivateNotice } from "../../lib/messageUnread";
import { copyTextSafely } from "../../lib/clipboard";
import { pastedFeature, type GuestTarget } from "../../lib/guestAndLinks";
import { LINDO_AUTHOR_USERNAME, saveBinaryFileInRust } from "../../lib/api";
import { DiagnosticExportModal, FeatureFrame, GuestWelcome, GuestPreference, CopyFeature, FeaturePicker } from "../../components/FeatureControls";
import { VpnBypassAssistantPanel } from "../../components/VpnBypassAssistantPanel";
import { AppIconPickerPanel, AppIconTile } from "../../components/AppIconControls";
import { BrandMarkIcon, MascotIllustration } from "../../components/MascotIllustration";
import {
  DEFAULT_DESKTOP_APP_ICON,
  parseDesktopAppIcon,
  resolveDisplayedDesktopArtwork,
} from "../../lib/appIcons";
import { normalizeThemeStyle, resolveUiVisualMode, useUiVisualMode } from "../../lib/uiVisualMode";
import { isBackgroundMotionAllowed, subscribeBackgroundMotion } from "../../lib/scrollActivity";
import {
  DiscoverSectionOrderSettings,
  NavigationOrderSettings,
} from "../../components/NavigationOrderSettings";
import { KeyboardIcon, ShortcutGuide } from "../../components/ShortcutGuide";
import { BookmarkReminderModal } from "../../components/ReaderEnhancements";
import { ingestBookmarkNamesIntoHistory, parseBookmarkName } from "../../lib/bookmarkTags";
import { discoverSectionOrder } from "../../lib/customization";
import type { DefaultFeedSortPref, DiscoverSectionId, ProfileWorkbenchSection } from "../../lib/types";
import React, { useCallback, useDeferredValue, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { getCurrentWebview } from "@tauri-apps/api/webview";
import { listen } from "@tauri-apps/api/event";
import { openUrl } from "@tauri-apps/plugin-opener";
import { isImeComposingEvent, matchesShortcutCode } from "../../lib/imeGuard";
import { readRecentSearches, saveRecentSearches, withRecentSearch } from "../../lib/recentSearches";
import { SearchResultLruCache, useImeSearchInput } from "../../lib/imeSearch";
import {
  LinDoCategoryBadge,
  LinDoIcons,
  resolveOfficialCategoryVisual,
  resolveOfficialTagVisual,
} from "../../components/LinDoIcons";
import {
  classifyExternalUrl,
  extractPastedLinuxDoTopicLink,
  parseInternalForumLink,
  prepareCookedHtml,
  sanitizeForumExcerpt,
  rememberTrustedExternalHost,
  type ExternalUrlAssessment,
  type PastedLinuxDoLinkTarget,
} from "../../lib/cooked";
import {
  fetchSearchDirectLinkPreview,
  formatSearchDirectLinkFallbackTitle,
  getCachedSearchDirectLinkPreview,
  searchDirectLinkPreviewKey,
} from "../../lib/searchDirectLinkPreview";
import { renderDiscourseMarkdownPreview } from "../../lib/markdownPreview";
import {
  fetchForumMediaBlobUrl,
  needsSameOriginMediaBridge,
  observeCookedForumImages,
  TRANSPARENT_1PX_GIF,
  useForumImageSrc,
  discardFailedBlob,
  reloadDirectImageCache,
} from "../../lib/forumMedia";
import { observeCookedRichContent } from "../../lib/richDecorators";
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
} from "../../lib/diagnostics";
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
} from "../../lib/types";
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
} from "../../lib/api";
import { forumRecoveryAction, shouldOfferManualVerifyEscape } from "../../lib/verificationStatus";
import {
  buildUploadPlaceholder,
  extractSyncClipboardFiles,
  fileToPreparedUpload,
  formatUploadedMarkdown,
  handleComposerTextareaPaste,
  isImageMimeOrName,
  type PreparedUploadFile,
} from "../../lib/composerMedia";
import {
  decodeQrFromBase64Image,
  decodeQrFromBlob,
  encodeQrSvg,
  isQrLoginUri,
  parseQrLoginPayload,
} from "../../lib/qrLogin";
import {
  FONT_SCALE_PRESETS,
  nearestFontPreset,
} from "../../lib/typographyScale";
import {
  buildSeenHistorySearchQuery,
  filterAndMergeHistoryItems,
  type SearchableHistoryItem,
} from "../../lib/historySearch";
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
} from "../../lib/palette";

import { AvatarWithFlair, classifyNotificationCategory, isReactionOrBoostNotification, notificationFallbackVerb, notificationInlineActionLabel, OfficialBadgeIcon, resolveNotificationCornerIcon, SafeForumExcerptHtml, SmoothRefreshIcon, StatusEmojiIcon, trustLevelLabel } from "../sharedUi";
import { PanelRightToggleIcon } from "../MessagesScreen";
import { ConfirmDialog } from "../AuthModals";
import { BetaUpdateConfirmModal, ExternalLinkSafetyModal } from "../UpdateNotice";
import { SettingRow, SettingsFontSlider, SettingsSegmentedChoices, SettingsThemeSwatches, ToggleSettingRow } from "../SettingsScreen";
import { historyCloudSearchCache, formatProfileReadTime, userActionTypeLabel } from "../SearchScreen";
import { classifyVerifyRecoveryError, resolveVerifyRecoveryLabel, type SubLoadErrorState } from "../DiscoverScreen";
import { NetworkRoutingSetting, VisualStyleChoices } from "../SettingsScreen";
import { VerificationFaqPanel } from "../VerificationFaqPanel";

export type FeedbackCategoryKey = "bug" | "ux" | "feature" | "other";

const FEEDBACK_CATEGORIES: Array<{ key: FeedbackCategoryKey; label: string }> = [
  { key: "bug", label: "Bug 反馈" },
  { key: "ux", label: "体验建议" },
  { key: "feature", label: "功能需求" },
  { key: "other", label: "其他问题" },
];

export function buildAuthorFeedbackPayload(params: {
  category: FeedbackCategoryKey;
  title: string;
  body: string;
  version: string;
  platformLabel: string;
  includeEnv: boolean;
  diagLogSnippet?: string | null;
}): { title: string; raw: string } {
  const catLabel =
    FEEDBACK_CATEGORIES.find((c) => c.key === params.category)?.label || "反馈";
  const cleanTitle = params.title.trim();
  const prefixedTitle = cleanTitle.startsWith("[Lindo")
    ? cleanTitle
    : `[Lindo PC · ${catLabel}] ${cleanTitle}`;

  const sections: string[] = [params.body.trim()];
  if (params.includeEnv) {
    sections.push(
      `---\n**客户端版本**：Lindo Desktop v${params.version}\n**运行平台**：${params.platformLabel}`
    );
  }
  if (params.diagLogSnippet && params.diagLogSnippet.trim()) {
    const capped = params.diagLogSnippet.trim().slice(0, 8000);
    sections.push(
      `[details="诊断日志摘要（已脱敏）"]\n\`\`\`text\n${capped}\n\`\`\`\n[/details]`
    );
  }
  return {
    title: prefixedTitle,
    raw: sections.filter(Boolean).join("\n\n"),
  };
}

export function desktopPlatformName() {
  const platform = typeof document !== "undefined" ? document.documentElement.dataset.platform : undefined;
  return platform === "windows" ? "Windows" : platform === "linux" ? "Linux" : "macOS";
}

export const AuthorFeedbackModal: React.FC<{
  appVersion: string;
  currentUsername?: string | null;
  isAuthorized: boolean;
  onInspectAuthor: (username: string) => void;
  onSent: (topicId: number, title: string) => void;
  onClose: () => void;
}> = ({ appVersion, currentUsername, isAuthorized, onInspectAuthor, onSent, onClose }) => {
  const [category, setCategory] = useState<FeedbackCategoryKey>("bug");
  const [title, setTitle] = useState("");
  const [body, setBody] = useState("");
  const [includeEnv, setIncludeEnv] = useState(true);
  const [includeDiag, setIncludeDiag] = useState(false);
  const [uploading, setUploading] = useState(false);
  const [sending, setSending] = useState(false);
  const [attempted, setAttempted] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const textareaRef = useRef<HTMLTextAreaElement | null>(null);
  const fileInputRef = useRef<HTMLInputElement | null>(null);
  const bodyRef = useRef(body);
  bodyRef.current = body;
  const uploadSeqRef = useRef(0);

  const platformLabel = desktopPlatformName();
  const isNonMac = platformLabel !== "macOS";
  const submitShortcut = isNonMac ? "Ctrl+Enter" : "⌘+Enter";
  const isAuthorSelf =
    Boolean(currentUsername) &&
    currentUsername!.toLowerCase() === LINDO_AUTHOR_USERNAME.toLowerCase();

  const handleSubmitRef = useRef<() => Promise<void>>(async () => {});

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (isImeComposingEvent(e)) return;
      if ((e.metaKey || e.ctrlKey) && !e.altKey && e.key === "Enter" && !e.defaultPrevented) {
        e.preventDefault();
        void handleSubmitRef.current();
        return;
      }
      if (e.key === "Escape" && !sending && !uploading) {
        e.preventDefault();
        onClose();
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [sending, uploading, onClose]);

  const insertTextAtCursor = (text: string) => {
    if (!text) return;
    const el = textareaRef.current;
    const cur = bodyRef.current;
    if (!el) {
      const next = `${cur}${text}`;
      bodyRef.current = next;
      setBody(next);
      return;
    }
    const start = el.selectionStart ?? cur.length;
    const end = el.selectionEnd ?? cur.length;
    const next = `${cur.slice(0, start)}${text}${cur.slice(end)}`;
    bodyRef.current = next;
    setBody(next);
    requestAnimationFrame(() => {
      el.focus();
      const cursor = start + text.length;
      el.setSelectionRange(cursor, cursor);
    });
  };

  const uploadFiles = async (files: PreparedUploadFile[]) => {
    if (files.length === 0) return;
    setError(null);
    const entries = files.map((file) => {
      uploadSeqRef.current += 1;
      return {
        file,
        placeholder: buildUploadPlaceholder(
          file.filename,
          file.isImage,
          `feedback-up-${uploadSeqRef.current}`
        ),
      };
    });
    const el = textareaRef.current;
    const cur = bodyRef.current;
    const start = el ? (el.selectionStart ?? cur.length) : cur.length;
    const end = el ? (el.selectionEnd ?? cur.length) : cur.length;
    const before = cur.slice(0, start);
    const after = cur.slice(end);
    const needLeadNl = before.length > 0 && !before.endsWith("\n");
    const block = `${needLeadNl ? "\n" : ""}${entries.map((e) => e.placeholder).join("\n")}\n`;
    const nextWithPh = `${before}${block}${after}`;
    bodyRef.current = nextWithPh;
    setBody(nextWithPh);

    setUploading(true);
    try {
      for (const { file, placeholder } of entries) {
        try {
          const uploaded = await uploadMediaToSite(
            file.filename,
            file.mime || "application/octet-stream",
            file.dataBase64
          );
          const snippet = formatUploadedMarkdown(uploaded, file.isImage);
          setBody((prev) => {
            const next = prev.includes(placeholder)
              ? prev.replace(placeholder, snippet)
              : `${prev}\n${snippet}\n`;
            bodyRef.current = next;
            return next;
          });
        } catch (err: any) {
          setBody((prev) => {
            const next = prev
              .replace(`\n${placeholder}\n`, "\n")
              .replace(`${placeholder}\n`, "")
              .replace(placeholder, "");
            bodyRef.current = next;
            return next;
          });
          setError(err?.message || "截图上传失败，请重试");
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
      setUploading(false);
    }
  };

  const titleErr =
    title.trim().length === 0
      ? "请填写简要标题"
      : Array.from(title.trim()).length < 3
        ? "标题至少 3 个字"
        : null;
  const bodyErr =
    body.trim().length === 0
      ? "请填写反馈内容"
      : Array.from(body.trim()).length < 5
        ? "内容至少 5 个字"
        : null;

  const handleSubmit = async () => {
    if (sending || uploading) return;
    if (titleErr || bodyErr) {
      setAttempted(true);
      return;
    }
    setSending(true);
    setError(null);
    try {
      let diagSnippet: string | null = null;
      if (includeDiag) {
        const snap = await fetchDiagRuntimeSnapshot().catch(() => null);
        diagSnippet = buildDiagReport(
          appVersion,
          isAuthorized,
          "ERROR",
          snap,
          currentUsername ?? undefined
        );
      }
      const payload = buildAuthorFeedbackPayload({
        category,
        title,
        body,
        version: appVersion,
        platformLabel,
        includeEnv,
        diagLogSnippet: diagSnippet,
      });
      const topicId = await sendPrivateMessage({
        recipients: LINDO_AUTHOR_USERNAME,
        title: payload.title,
        raw: payload.raw,
      });
      onSent(topicId, payload.title);
    } catch (e: any) {
      setError(e?.message || "私信发送未成功，请稍后重试");
    } finally {
      setSending(false);
    }
  };
  handleSubmitRef.current = handleSubmit;

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center bg-black/58 p-5"
      onMouseDown={(e) => {
        if (e.target === e.currentTarget && !sending && !uploading) onClose();
      }}
    >
      <div
        className="flex h-[min(580px,84vh)] w-[min(640px,92vw)] flex-col overflow-hidden rounded-2xl shadow-2xl"
        style={{
          backgroundColor: "var(--card-surface)",
          border: "0.5px solid var(--hairline)",
        }}
        onMouseDown={(e) => e.stopPropagation()}
      >
        <header className="lindo-hairline-b flex h-[50px] shrink-0 items-center justify-between gap-3 px-5">
          <div className="flex min-w-0 items-center gap-2">
            <button
              type="button"
              disabled={sending || uploading}
              onClick={onClose}
              title="关闭"
              className="lindo-interactive flex h-7 w-7 shrink-0 items-center justify-center rounded-full"
              style={{ color: "var(--ink-secondary)" }}
            >
              <LinDoIcons.Close size={15.5} />
            </button>
            <span className="truncate text-[15px] font-semibold" style={{ color: "var(--ink-primary)" }}>
              私信作者反馈
            </span>
            <button
              type="button"
              onClick={() => onInspectAuthor(LINDO_AUTHOR_USERNAME)}
              className="rounded-full px-2 py-0.5 text-[11.5px] font-medium hover:underline cursor-pointer"
              style={{
                backgroundColor: "var(--subtle-surface)",
                color: "var(--active-chip-text)",
              }}
            >
              @{LINDO_AUTHOR_USERNAME}
            </button>
          </div>
          <button
            type="button"
            disabled={sending || uploading}
            onClick={() => void handleSubmit()}
            className="rounded-full px-4 py-1 text-[13px] font-semibold transition-opacity hover:opacity-90 cursor-pointer disabled:opacity-45"
            style={{
              backgroundColor: "var(--publish-btn-bg)",
              color: "var(--publish-btn-fg)",
            }}
          >
            {sending ? "发送中..." : "发送私信"}
          </button>
        </header>

        {/* 反馈类型选择条 */}
        <div className="lindo-hairline-b flex shrink-0 flex-wrap items-center justify-between gap-2 px-5 py-2.5">
          <div className="flex flex-wrap items-center gap-1.5">
            {FEEDBACK_CATEGORIES.map((item) => {
              const active = category === item.key;
              return (
                <button
                  key={item.key}
                  type="button"
                  onClick={() => setCategory(item.key)}
                  className="rounded-full px-3 py-1 text-[12px] font-medium transition-colors cursor-pointer"
                  style={{
                    backgroundColor: active ? "var(--active-chip-bg)" : "var(--subtle-surface)",
                    color: active ? "var(--active-chip-text)" : "var(--ink-secondary)",
                  }}
                >
                  {item.label}
                </button>
              );
            })}
          </div>
          {isAuthorSelf && (
            <span className="text-[11px]" style={{ color: "var(--ink-tertiary)" }}>
              当前为作者本人账号
            </span>
          )}
        </div>

        {/* 标题栏 */}
        <div
          className="flex shrink-0 items-center gap-2 px-5 py-2.5"
          style={{
            borderBottom:
              attempted && titleErr
                ? "0.5px solid var(--error-border)"
                : "0.5px solid var(--hairline)",
          }}
        >
          <input
            type="text"
            autoFocus
            value={title}
            onChange={(e) => setTitle(e.target.value)}
            onKeyDown={(e) => {
              if (isImeComposingEvent(e)) return;
              if ((e.metaKey || e.ctrlKey) && e.key === "Enter") {
                e.preventDefault();
                void handleSubmit();
              } else if (e.key === "Enter") {
                e.preventDefault();
                textareaRef.current?.focus();
              }
            }}
            placeholder="简要概括遇到的问题或建议..."
            className="flex-1 bg-transparent text-[15px] font-semibold outline-none"
            style={{ color: "var(--ink-primary)" }}
          />
          {attempted && titleErr && (
            <span className="shrink-0 text-[11.5px]" style={{ color: "var(--error-fg)" }}>
              {titleErr}
            </span>
          )}
        </div>

        {/* 错误提示 */}
        {error && (
          <div
            className="shrink-0 px-5 py-2 text-[12px]"
            style={{
              backgroundColor: "var(--error-bg)",
              borderBottom: "0.5px solid var(--error-border)",
              color: "var(--error-fg)",
            }}
          >
            {error}
          </div>
        )}

        {/* 正文编辑区（支持直接粘贴截图上传） */}
        <textarea
          ref={textareaRef}
          value={body}
          onChange={(e) => setBody(e.target.value)}
          onPaste={(e) =>
            handleComposerTextareaPaste(e, {
              textarea: textareaRef.current,
              value: bodyRef.current,
              onUploadFiles: (files) => void uploadFiles(files),
              onInsertText: insertTextAtCursor,
            })
          }
          onKeyDown={(e) => {
            if (isImeComposingEvent(e)) return;
            if ((e.metaKey || e.ctrlKey) && e.key === "Enter") {
              e.preventDefault();
              void handleSubmit();
            }
          }}
          placeholder={`详细描述复现步骤、现象或建议（支持直接 ${isNonMac ? "Ctrl+V" : "⌘+V"} 粘贴截图上传，${submitShortcut} 发送）`}
          className="lindo-scroll flex-1 min-h-0 resize-none bg-transparent px-5 py-3.5 text-[14px] leading-[1.68] outline-none select-text"
          style={{ color: "var(--ink-body)" }}
        />

        {/* 底部工具条（截图上传 / 附带环境 / 附带脱敏日志） */}
        <footer
          className="flex shrink-0 flex-wrap items-center justify-between gap-2 px-5 py-2.5 text-[12px]"
          style={{
            borderTop:
              attempted && bodyErr
                ? "0.5px solid var(--error-border)"
                : "0.5px solid var(--hairline-soft)",
            color: "var(--ink-secondary)",
          }}
        >
          <div className="flex flex-wrap items-center gap-3">
            <input
              ref={fileInputRef}
              type="file"
              accept="image/*,*/*"
              multiple
              className="hidden"
              onChange={async (e) => {
                const list = e.target.files ? Array.from(e.target.files) : [];
                e.target.value = "";
                if (list.length === 0) return;
                const prepared = await Promise.all(
                  list.map((f, idx) => fileToPreparedUpload(f, idx))
                );
                void uploadFiles(prepared);
              }}
            />
            <button
              type="button"
              disabled={uploading}
              onClick={() => fileInputRef.current?.click()}
              className="lindo-interactive inline-flex items-center gap-1.5 rounded-lg px-2 py-1 text-[12px]"
              style={{ color: uploading ? "var(--active-chip-text)" : "var(--ink-secondary)" }}
            >
              <LinDoIcons.Image size={14.5} />
              <span>{uploading ? "上传中..." : "添加截图"}</span>
            </button>

            <label className="inline-flex items-center gap-1.5 text-[11.8px] select-none cursor-pointer">
              <input
                type="checkbox"
                checked={includeEnv}
                onChange={(e) => setIncludeEnv(e.target.checked)}
                className="accent-amber-400 cursor-pointer"
              />
              <span>附带版本环境</span>
            </label>

            <label className="inline-flex items-center gap-1.5 text-[11.8px] select-none cursor-pointer">
              <input
                type="checkbox"
                checked={includeDiag}
                onChange={(e) => setIncludeDiag(e.target.checked)}
                className="accent-amber-400 cursor-pointer"
              />
              <span>附带异常日志（脱敏）</span>
            </label>
          </div>

          <span className="shrink-0 text-[11.5px]" style={{ color: attempted && bodyErr ? "var(--error-fg)" : "var(--ink-tertiary)" }}>
            {attempted && bodyErr ? bodyErr : `通过站内私信直达 · ${submitShortcut}`}
          </span>
        </footer>
      </div>
    </div>
  );
};

