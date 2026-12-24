// @contract
// Owned state:    local modal form/QR state
// Inputs/Events:  AuthModal, QrLoginModal, GuestLoginGuideModal, ConfirmDialog
// Forbidden:      logging OTP/API keys or leaving permanent transform/contain on modal roots
// Log tag:        [desktop.screens.auth_modals]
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
import { WelcomeLoginScreen } from "./WelcomeLoginScreen";
import { VerificationFaqPanel } from "./VerificationFaqPanel";

export const AuthModal: React.FC<{
  isAuthorized: boolean;
  isDark: boolean;
  currentUser: UserProfile | null;
  savedAccounts: SavedAccountEntry[];
  statusHint?: string | null;
  initialAdding?: boolean;
  onWebLogin: () => void;
  onAddAccountWebLogin: () => void;
  onBrowserOneClick: () => void;
  onOpenQrLogin?: () => void;
  onOpenQrGenerate?: () => void;
  onRequestGuestLogin?: (title?: string, subtitle?: string) => void;
  onSwitchAccount: (username: string) => void;
  onRemoveAccount: (username: string) => void;
  onLogout: () => void;
  onClose: () => void;
}> = ({
  isAuthorized,
  isDark,
  currentUser,
  savedAccounts,
  statusHint,
  initialAdding,
  onWebLogin,
  onAddAccountWebLogin,
  onBrowserOneClick,
  onOpenQrLogin,
  onOpenQrGenerate,
  onRequestGuestLogin,
  onSwitchAccount,
  onRemoveAccount,
  onLogout,
  onClose,
}) => {
  const [managing, setManaging] = useState(false);
  const [adding, setAdding] = useState(Boolean(initialAdding));
  const [removingUsername, setRemovingUsername] = useState<string | null>(null);

  useEffect(() => {
    if (initialAdding) {
      setAdding(true);
      setManaging(false);
    }
  }, [initialAdding]);

  const effectiveAccounts = useMemo(() => {
    const list = [...savedAccounts];
    if (
      isAuthorized &&
      currentUser &&
      !list.some((a) => a.profile.username.toLowerCase() === currentUser.username.toLowerCase())
    ) {
      list.unshift({
        profile: currentUser,
        needsLogin: false,
      });
    }
    return list;
  }, [savedAccounts, isAuthorized, currentUser]);

  const showWelcomeBody = adding || (effectiveAccounts.length === 0 && !isAuthorized);
  const canReturnToAccountList = adding && (effectiveAccounts.length > 0 || isAuthorized);

  const handleBack = () => {
    if (canReturnToAccountList) {
      setAdding(false);
    } else if (managing) {
      setManaging(false);
    } else {
      onClose();
    }
  };

  // data-lindo-* 标记供增强阅读弹窗判断上层浮层优先级，避免 Esc 越级关闭增强阅读弹窗。
  return (
    <div
      data-lindo-auth-modal="true"
      className="fixed inset-0 z-50 flex items-center justify-center bg-black/62"
      onClick={onClose}
    >
      <div
        className="flex max-h-[85vh] w-[440px] flex-col rounded-2xl shadow-2xl overflow-hidden"
        style={{
          backgroundColor: "var(--card-surface)",
          border: "0.5px solid var(--hairline)",
        }}
        onClick={(e) => e.stopPropagation()}
      >
        <div className="flex h-12 shrink-0 items-center justify-between px-3">
          <div className="flex items-center gap-1.5">
            <button
              type="button"
              onClick={handleBack}
              className="lindo-interactive flex h-8 w-8 items-center justify-center rounded-full"
              style={{ color: "var(--ink-primary)" }}
            >
              {canReturnToAccountList || managing ? (
                <LinDoIcons.ArrowLeft size={17} />
              ) : (
                <LinDoIcons.Close size={17} />
              )}
            </button>
            <span className="text-[16px] font-bold" style={{ color: "var(--ink-primary)" }}>
              {canReturnToAccountList
                ? "添加账号"
                : adding
                  ? "登录 LINUX DO"
                  : "账号管理"}
            </span>
          </div>

          {!showWelcomeBody && effectiveAccounts.length > 0 && (
            <button
              type="button"
              onClick={() => setManaging((v) => !v)}
              className="lindo-interactive rounded-lg px-2.5 py-1 text-[13px] font-medium"
              style={{ color: "var(--ink-secondary)" }}
            >
              {managing ? "完成" : "管理"}
            </button>
          )}
        </div>

        <div className="lindo-scroll flex-1 min-h-0">
          {showWelcomeBody ? (
            <div className="pb-5">
              <WelcomeLoginScreen
                isDark={isDark}
                showHeader={false}
                statusMessage={statusHint}
                onPrimaryWebLogin={() => {
                  onClose();
                  if (adding && isAuthorized) onAddAccountWebLogin();
                  else onWebLogin();
                }}
                onBrowserOneClickAuth={() => {
                  onBrowserOneClick();
                }}
                onOpenQrLogin={
                  onOpenQrLogin
                    ? () => {
                        onClose();
                        onOpenQrLogin();
                      }
                    : undefined
                }
              />
            </div>
          ) : (
            <div className="py-2">
              {effectiveAccounts.map((acc) => {
                const current =
                  isAuthorized &&
                  currentUser?.username.toLowerCase() === acc.profile.username.toLowerCase();
                return (
                  <div key={acc.profile.username}>
                    <div className="flex min-h-[72px] items-center px-4">
                      <button
                        type="button"
                        onClick={() => {
                          if (acc.needsLogin) {
                            if (isAuthorized || !onRequestGuestLogin) {
                              setManaging(false);
                              setAdding(true);
                            } else {
                              onClose();
                              onRequestGuestLogin(
                                "重新登录 LINUX DO",
                                `@${acc.profile.username} 需要重新登录，请选择登录方式`
                              );
                            }
                          } else if (!current) {
                            onSwitchAccount(acc.profile.username);
                            onClose();
                          }
                        }}
                        className="lindo-interactive flex flex-1 items-center gap-3 rounded-xl px-2 py-2.5 text-left"
                      >
                        <AvatarWithFlair
                          username={acc.profile.username}
                          avatarTemplate={acc.profile.avatarTemplate}
                          animatedAvatar={acc.profile.animatedAvatar}
                          sizePx={40}
                        />
                        <div className="min-w-0 flex-1">
                          <div
                            className="truncate text-[15.5px]"
                            style={{
                              fontWeight: current ? 600 : 500,
                              color: current ? "var(--brand-gold)" : "var(--ink-primary)",
                            }}
                          >
                            {acc.profile.displayName || acc.profile.username}
                          </div>
                          <div className="text-[12px]" style={{ color: "var(--ink-secondary)" }}>
                            @{acc.profile.username}
                          </div>
                          {acc.needsLogin && (
                            <div className="text-[12px]" style={{ color: "var(--ink-tertiary)" }}>
                              需登录
                            </div>
                          )}
                        </div>
                        {current && (
                          <LinDoIcons.Check size={19} style={{ color: "var(--brand-gold)" }} />
                        )}
                      </button>

                      {!current && managing && (
                        <button
                          type="button"
                          onClick={() => setRemovingUsername(acc.profile.username)}
                          className="lindo-interactive ml-2 rounded-lg px-2.5 py-1.5 text-[12px]"
                          style={{ color: "var(--ink-tertiary)" }}
                        >
                          移除
                        </button>
                      )}
                    </div>
                    <div className="mx-4 h-[0.5px]" style={{ backgroundColor: "var(--hairline)" }} />
                  </div>
                );
              })}

              {statusHint && (
                <p className="px-5 py-3 text-[13px]" style={{ color: "var(--ink-secondary)" }}>
                  {statusHint}
                </p>
              )}

              <button
                type="button"
                onClick={() => {
                  if (isAuthorized || !onRequestGuestLogin) {
                    setManaging(false);
                    setAdding(true);
                  } else {
                    onClose();
                    onRequestGuestLogin();
                  }
                }}
                className="lindo-interactive flex h-[48px] w-full items-center justify-between px-5 text-left text-[14px]"
                style={{ color: "var(--ink-primary)" }}
              >
                <span className="flex items-center gap-2.5">
                  <LinDoIcons.Plus size={16} style={{ color: "var(--ink-secondary)" }} />
                  <span>添加账号</span>
                </span>
                <LinDoIcons.ChevronRight size={14} style={{ color: "var(--ink-tertiary)" }} />
              </button>

              {isAuthorized && currentUser && onOpenQrGenerate && (
                <button
                  type="button"
                  onClick={() => {
                    onClose();
                    onOpenQrGenerate();
                  }}
                  className="lindo-interactive flex h-[48px] w-full items-center justify-between px-5 text-left text-[14px]"
                  style={{ color: "var(--ink-primary)" }}
                >
                  <span className="flex items-center gap-2.5">
                    <LinDoIcons.QrCode size={16} style={{ color: "var(--ink-secondary)" }} />
                    <span>登录二维码</span>
                  </span>
                  <span
                    className="flex items-center gap-1.5 text-[12px]"
                    style={{ color: "var(--ink-tertiary)" }}
                  >
                    <span>扫码或复制口令登录其他设备</span>
                    <LinDoIcons.ChevronRight size={14} />
                  </span>
                </button>
              )}

              {isAuthorized && (
                <>
                  <div className="my-2 h-[0.5px]" style={{ backgroundColor: "var(--hairline)" }} />
                  <button
                    type="button"
                    onClick={() => {
                      onClose();
                      onLogout();
                    }}
                    className="lindo-interactive flex h-[48px] w-full items-center justify-between px-5 text-left text-[14px] font-medium"
                    style={{ color: "#EF4444" }}
                  >
                    <span>退出登录</span>
                    <LinDoIcons.LogOut size={16} />
                  </button>
                </>
              )}
            </div>
          )}
        </div>
      </div>

      {removingUsername && (
        <ConfirmDialog
          title={`移除 @${removingUsername}？`}
          detail="仅移除此设备保存的账号，不会删除社区账号。"
          confirmLabel="移除"
          destructive
          onCancel={() => setRemovingUsername(null)}
          onConfirm={() => {
            onRemoveAccount(removingUsername);
            setRemovingUsername(null);
          }}
        />
      )}
    </div>
  );
};

/* ==================== 4B. 跨端登录二维码弹窗（生成登录码供手机扫码 / 识别手机二维码或口令） ==================== */
export const QrLoginModal: React.FC<{
  isAuthorized: boolean;
  isDark: boolean;
  currentUser: UserProfile | null;
  initialMode?: "generate" | "redeem";
  initialToken?: string;
  deepLinkUsername?: string;
  onImported: () => void;
  onClose: () => void;
}> = ({ isAuthorized, isDark, currentUser, initialMode, initialToken, deepLinkUsername, onImported, onClose }) => {
  // The entry point fixes the role for this dialog, even when adding a second account.
  const mode = isAuthorized && initialMode !== "redeem" ? "generate" : "redeem";
  const title = mode === "generate" ? "登录二维码" : "二维码 / 口令登录";

  // Generate state (PC 已登录 -> 生成二维码供手机扫码)
  const [generating, setGenerating] = useState(false);
  const [grant, setGrant] = useState<QrLoginGrantDto | null>(null);
  const [qrSvg, setQrSvg] = useState<{ size: number; path: string } | null>(null);
  const [genError, setGenError] = useState<string | null>(null);
  const [copiedToken, setCopiedToken] = useState(false);
  const genSeqRef = useRef(0);

  // Redeem state (手机已登录 -> 识别二维码图片或口令登录 PC)
  const [redeemTab, setRedeemTab] = useState<"token" | "image">("token");
  const [manualToken, setManualToken] = useState(initialToken ?? "");
  const [showDeepLinkBanner, setShowDeepLinkBanner] = useState(Boolean(initialToken));
  const [redeeming, setRedeeming] = useState(false);
  const [decodingImage, setDecodingImage] = useState(false);
  const [redeemError, setRedeemError] = useState<string | null>(null);
  const [dragActive, setDragActive] = useState(false);
  const fileInputRef = useRef<HTMLInputElement | null>(null);
  const redeemingRef = useRef(false);

  const generateQr = async () => {
    if (!isAuthorized) return;
    const seq = ++genSeqRef.current;
    setGrant(null);
    setQrSvg(null);
    setGenerating(true);
    setGenError(null);
    setCopiedToken(false);
    try {
      const dto = await generateQrLoginInRust();
      if (seq !== genSeqRef.current) return;
      if (dto.username && currentUser && dto.username.toLowerCase() !== currentUser.username.toLowerCase()) {
        setGenError("当前账号已切换，请关闭后重新打开登录二维码");
        return;
      }
      setGrant(dto);
      try {
        setQrSvg(encodeQrSvg(dto.uri, 2, "M"));
      } catch {
        setGenError("二维码显示失败，请复制登录口令");
      }
    } catch (err: any) {
      if (seq !== genSeqRef.current) return;
      setGenError(String(err?.message || err || "生成登录二维码失败，请稍后重试"));
    } finally {
      if (seq === genSeqRef.current) {
        setGenerating(false);
      }
    }
  };

  useEffect(() => {
    if (mode !== "generate") return;
    // Avoid issuing two single-use grants on a StrictMode effect remount.
    const seq = genSeqRef.current;
    queueMicrotask(() => {
      if (seq === genSeqRef.current) void generateQr();
    });
    return () => {
      genSeqRef.current += 1;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [mode, currentUser?.username]);

  useEffect(() => {
    if (!copiedToken) return;
    const t = setTimeout(() => setCopiedToken(false), 2200);
    return () => clearTimeout(t);
  }, [copiedToken]);

  const submitQrPayload = async (raw: string) => {
    if (redeemingRef.current) return;
    const trimmed = raw.trim();
    const parsed = parseQrLoginPayload(trimmed);
    if (!parsed.valid) {
      setRedeemError(parsed.message);
      return;
    }
    redeemingRef.current = true;
    setRedeeming(true);
    setRedeemError(null);
    try {
      const ok = await importManualCredentialInRust(trimmed, isDark);
      if (ok) {
        onImported();
        onClose();
      } else {
        setRedeemError("登录码已失效或已使用，请重新生成");
      }
    } catch (err: any) {
      setRedeemError(String(err?.message || err || "登录失败，请重新生成后再试"));
    } finally {
      redeemingRef.current = false;
      setRedeeming(false);
    }
  };

  const handleImageFile = async (file: File) => {
    if (redeemingRef.current) return;
    setRedeemTab("image");
    setDecodingImage(true);
    setRedeemError(null);
    try {
      const decoded = await decodeQrFromBlob(file);
      if (!decoded) {
        setRedeemError("未能从图片中识别到二维码，请确认二维码清晰完整");
        return;
      }
      await submitQrPayload(decoded);
    } finally {
      setDecodingImage(false);
    }
  };

  // Native OS file drag-and-drop in redeem mode (works from either tab)
  useEffect(() => {
    if (mode !== "redeem") return;
    let active = true;
    let unlisten: (() => void) | null = null;
    void (async () => {
      try {
        const webview = getCurrentWebview();
        const off = await webview.onDragDropEvent((event) => {
          if (!active) return;
          const payload = event.payload;
          if (payload.type === "enter" || payload.type === "over") {
            setRedeemTab("image");
            setDragActive(true);
          } else if (payload.type === "leave") {
            setDragActive(false);
          } else if (payload.type === "drop") {
            setDragActive(false);
            const droppedPaths = payload.paths;
            if (droppedPaths && droppedPaths.length > 0) {
              setRedeemTab("image");
              void (async () => {
                setDecodingImage(true);
                setRedeemError(null);
                try {
                  const items = await readDroppedFilesInRust(droppedPaths);
                  const imgItem = items.find((it) => isImageMimeOrName(it.mime, it.filename));
                  if (!imgItem) {
                    setRedeemError("请拖入包含登录二维码的图片文件");
                    return;
                  }
                  const decoded = await decodeQrFromBase64Image(imgItem.dataBase64, imgItem.mime);
                  if (!decoded) {
                    setRedeemError("未能从图片中识别到二维码，请确认二维码清晰完整");
                    return;
                  }
                  await submitQrPayload(decoded);
                } finally {
                  if (active) setDecodingImage(false);
                }
              })();
            }
          }
        });
        if (active) unlisten = off;
        else off();
      } catch {
        // Ignore outside Tauri runtime (e.g. unit tests)
      }
    })();
    return () => {
      active = false;
      if (unlisten) unlisten();
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [mode, isDark]);

  // Global paste support (Ctrl+V / Cmd+V screenshot or QR URI) in redeem mode (works from either tab)
  useEffect(() => {
    if (mode !== "redeem") return;
    const onPaste = (e: ClipboardEvent) => {
      if (redeemingRef.current) return;
      const dt = e.clipboardData;
      if (!dt) return;
      const files = extractSyncClipboardFiles(dt).filter((f) => isImageMimeOrName(f.type, f.name));
      if (files.length > 0) {
        e.preventDefault();
        void handleImageFile(files[0]);
        return;
      }
      const plain = (dt.getData("text/plain") || "").trim();
      if (plain && isQrLoginUri(plain)) {
        const target = e.target as HTMLElement | null;
        if (!target || (target.tagName !== "INPUT" && target.tagName !== "TEXTAREA")) {
          e.preventDefault();
          setRedeemTab("token");
          setManualToken(plain);
          void submitQrPayload(plain);
        }
        return;
      }
      if (!plain) {
        void readClipboardMediaInRust(false).then(async (res) => {
          const imgItem = res.items?.find((it) => isImageMimeOrName(it.mime, it.filename));
          if (!imgItem) return;
          setRedeemTab("image");
          setDecodingImage(true);
          setRedeemError(null);
          try {
            const decoded = await decodeQrFromBase64Image(imgItem.dataBase64, imgItem.mime);
            if (!decoded) {
              setRedeemError("未能从剪贴板图片中识别到二维码");
              return;
            }
            await submitQrPayload(decoded);
          } finally {
            setDecodingImage(false);
          }
        });
      }
    };
    window.addEventListener("paste", onPaste);
    return () => window.removeEventListener("paste", onPaste);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [mode, isDark]);

  const handlePasteTokenButton = async () => {
    if (redeemingRef.current) return;
    setRedeemError(null);
    try {
      const clipText = (await navigator.clipboard.readText().catch(() => "")).trim();
      if (clipText && isQrLoginUri(clipText)) {
        setManualToken(clipText);
        if (showDeepLinkBanner) setShowDeepLinkBanner(false);
        await submitQrPayload(clipText);
        return;
      }
      const media = await readClipboardMediaInRust(false);
      const imgItem = media.items?.find((it) => isImageMimeOrName(it.mime, it.filename));
      if (imgItem) {
        setRedeemTab("image");
        setDecodingImage(true);
        try {
          const decoded = await decodeQrFromBase64Image(imgItem.dataBase64, imgItem.mime);
          if (decoded) {
            await submitQrPayload(decoded);
            return;
          }
          setRedeemError("未能从剪贴板图片中识别到有效登录二维码");
          return;
        } finally {
          setDecodingImage(false);
        }
      }
      if (clipText) {
        setManualToken(clipText);
        if (showDeepLinkBanner) setShowDeepLinkBanner(false);
        setRedeemError("剪贴板内容不是有效登录口令");
      } else {
        setRedeemError("剪贴板暂无登录口令");
      }
    } catch {
      setRedeemError("无法读取剪贴板，请在输入框按 Ctrl+V / ⌘V 粘贴");
    }
  };

  const handlePasteImageFromClipboardButton = async () => {
    if (redeemingRef.current) return;
    setRedeemError(null);
    try {
      const media = await readClipboardMediaInRust(false);
      const imgItem = media.items?.find((it) => isImageMimeOrName(it.mime, it.filename));
      if (imgItem) {
        setDecodingImage(true);
        try {
          const decoded = await decodeQrFromBase64Image(imgItem.dataBase64, imgItem.mime);
          if (decoded) {
            await submitQrPayload(decoded);
            return;
          }
          setRedeemError("未能从剪贴板图片中识别到有效登录二维码");
          return;
        } finally {
          setDecodingImage(false);
        }
      }
      const clipText = (await navigator.clipboard.readText().catch(() => "")).trim();
      if (clipText && isQrLoginUri(clipText)) {
        setRedeemTab("token");
        setManualToken(clipText);
        await submitQrPayload(clipText);
        return;
      }
      setRedeemError("剪贴板暂无二维码截图");
    } catch {
      setRedeemError("无法读取剪贴板，请拖入截图或点击上方选图");
    }
  };

  // 标记二维码登录浮层，供增强阅读弹窗在按 Esc 时优先让本浮层关闭。
  return (
    <div
      data-lindo-qr-modal="true"
      className="fixed inset-0 z-50 flex items-center justify-center bg-black/62"
      onClick={onClose}
    >
      <div
        className="flex max-h-[86vh] w-[440px] flex-col rounded-2xl shadow-2xl overflow-hidden"
        style={{
          backgroundColor: "var(--card-surface)",
          border: "0.5px solid var(--hairline)",
        }}
        onClick={(e) => e.stopPropagation()}
      >
        {/* 顶栏 */}
        <div className="lindo-hairline-b flex h-12 shrink-0 items-center justify-between px-3">
          <div className="flex items-center gap-1.5">
            <button
              type="button"
              onClick={onClose}
              aria-label={"关闭" + title}
              className="lindo-interactive flex h-8 w-8 items-center justify-center rounded-full"
              style={{ color: "var(--ink-primary)" }}
            >
              <LinDoIcons.Close size={17} />
            </button>
            <span className="text-[16px] font-bold" style={{ color: "var(--ink-primary)" }}>
              {title}
            </span>
          </div>
        </div>

        {/* 主体内容 */}
        <div className="lindo-scroll flex-1 min-h-0 px-6 py-5">
          {mode === "generate" ? (
            <div className="flex flex-col items-center text-center">
              {currentUser && (
                <div className="flex items-center gap-2">
                  <AvatarWithFlair
                    username={currentUser.username}
                    avatarTemplate={currentUser.avatarTemplate}
                    animatedAvatar={currentUser.animatedAvatar}
                    sizePx={24}
                  />
                  <span className="text-[14.5px] font-semibold" style={{ color: "var(--ink-primary)" }}>
                    @{grant?.username || currentUser.username}
                  </span>
                </div>
              )}

              <p
                className="mt-2 max-w-[360px] text-[12.5px] leading-relaxed"
                style={{ color: "var(--ink-secondary)" }}
              >
                用另一台设备扫码，或复制口令登录。使用后自动失效，请勿分享给他人。
              </p>

              <div
                className="mt-5 flex h-[236px] w-[236px] items-center justify-center rounded-[20px] p-3.5 shadow-sm"
                style={{
                  backgroundColor: "#FFFFFF",
                  border: "1px solid var(--hairline)",
                }}
              >
                {qrSvg && !generating ? (
                  <svg
                    viewBox={`0 0 ${qrSvg.size} ${qrSvg.size}`}
                    shapeRendering="crispEdges"
                    className="h-full w-full"
                    aria-label="Lindo 跨设备登录二维码"
                  >
                    <rect width={qrSvg.size} height={qrSvg.size} fill="#FFFFFF" />
                    <path d={qrSvg.path} fill="#111827" />
                  </svg>
                ) : generating ? (
                  <div className="flex flex-col items-center gap-2.5 text-[#4B5563]">
                    <SmoothRefreshIcon spinning size={24} />
                    <span className="text-[12.5px] font-medium">正在生成…</span>
                  </div>
                ) : (
                  <div className="flex flex-col items-center gap-2 px-4 text-[#6B7280]">
                    <LinDoIcons.QrCode size={42} />
                    <span className="text-[12px]">{grant ? "请复制下方登录口令" : "点击下方生成登录码"}</span>
                  </div>
                )}
              </div>

              <div className="mt-3 flex h-[20px] max-w-[360px] items-center justify-center">
                {genError ? (
                  <p
                    className="truncate text-[12px] leading-5"
                    style={{ color: "#EF4444" }}
                    title={genError}
                  >
                    {genError}
                  </p>
                ) : qrSvg ? (
                  <p className="text-[12px] leading-5" style={{ color: "var(--ink-tertiary)" }}>
                    约 10 分钟内有效
                  </p>
                ) : null}
              </div>

              <div className="mt-5 flex w-full max-w-[340px] flex-col gap-2.5">
                {grant?.uri && (
                  <button
                    type="button"
                    onClick={async () => {
                      const seq = genSeqRef.current;
                      try {
                        const ok = await copyTextSafely(grant.uri);
                        if (seq !== genSeqRef.current) return;
                        if (ok) {
                          setCopiedToken(true);
                          setGenError(null);
                        } else {
                          setCopiedToken(false);
                          setGenError("复制失败，请检查剪贴板权限后重试");
                        }
                      } catch {
                        if (seq !== genSeqRef.current) return;
                        setCopiedToken(false);
                        setGenError("复制失败，请检查剪贴板权限后重试");
                      }
                    }}
                    className="lindo-interactive flex h-[44px] w-full items-center justify-center gap-2 rounded-xl text-[13.5px] font-medium"
                    style={{
                      border: "0.5px solid var(--hairline)",
                      color: copiedToken ? "var(--brand-gold)" : "var(--ink-primary)",
                    }}
                  >
                    {copiedToken ? <LinDoIcons.Check size={15} /> : <LinDoIcons.Copy size={15} />}
                    <span>{copiedToken ? "已复制登录口令" : "复制登录口令"}</span>
                  </button>
                )}

                <button
                  type="button"
                  disabled={generating}
                  onClick={() => void generateQr()}
                  className="flex h-[44px] w-full items-center justify-center gap-2 rounded-xl text-[13.5px] font-bold transition-opacity hover:opacity-92 cursor-pointer disabled:opacity-55"
                  style={{
                    backgroundColor: "var(--publish-btn-bg)",
                    color: "var(--publish-btn-fg)",
                  }}
                >
                  <SmoothRefreshIcon spinning={generating} size={15} />
                  <span>
                    {generating
                      ? "正在生成…"
                      : grant
                        ? "重新生成"
                        : "生成登录码"}
                  </span>
                </button>
              </div>
            </div>
          ) : (
            <div
              className="flex flex-col"
              onDragOver={(e) => {
                e.preventDefault();
                setRedeemTab("image");
                setDragActive(true);
              }}
              onDragLeave={(e) => {
                if (e.currentTarget === e.target) setDragActive(false);
              }}
              onDrop={(e) => {
                e.preventDefault();
                setDragActive(false);
                const files = extractSyncClipboardFiles(e.dataTransfer).filter((f) =>
                  isImageMimeOrName(f.type, f.name)
                );
                if (files.length > 0) {
                  void handleImageFile(files[0]);
                } else {
                  setRedeemTab("image");
                  setRedeemError("请拖入包含登录二维码的图片文件");
                }
              }}
            >
              <p
                className="text-center text-[12.5px] leading-relaxed"
                style={{ color: "var(--ink-secondary)" }}
              >
                在已登录设备的「我的 → 登录二维码」复制口令，或识别二维码图片登录。
              </p>

              {/* 精简 2-Tab 切换（默认「口令登录」，与「识图登录」共用同一主内容区，零冗余堆叠） */}
              <div
                role="tablist"
                aria-label="跨设备登录方式"
                className="mt-4 grid grid-cols-2 rounded-xl p-1 text-[13px]"
                style={{
                  backgroundColor: "var(--subtle-surface)",
                  border: "0.5px solid var(--hairline)",
                }}
              >
                <button
                  type="button"
                  role="tab"
                  aria-selected={redeemTab === "token"}
                  onClick={() => {
                    setRedeemTab("token");
                    setRedeemError(null);
                  }}
                  className="flex h-[34px] select-none items-center justify-center gap-1.5 rounded-lg font-medium transition-colors cursor-pointer"
                  style={{
                    backgroundColor: redeemTab === "token" ? "var(--card-surface)" : "transparent",
                    color: redeemTab === "token" ? "var(--ink-primary)" : "var(--ink-secondary)",
                    boxShadow:
                      redeemTab === "token" ? "0 1px 2px rgba(15, 23, 42, 0.08)" : "none",
                  }}
                >
                  <LinDoIcons.Copy size={14} />
                  <span>口令登录</span>
                </button>
                <button
                  type="button"
                  role="tab"
                  aria-selected={redeemTab === "image"}
                  onClick={() => {
                    setRedeemTab("image");
                    setRedeemError(null);
                  }}
                  className="flex h-[34px] select-none items-center justify-center gap-1.5 rounded-lg font-medium transition-colors cursor-pointer"
                  style={{
                    backgroundColor: redeemTab === "image" ? "var(--card-surface)" : "transparent",
                    color: redeemTab === "image" ? "var(--ink-primary)" : "var(--ink-secondary)",
                    boxShadow:
                      redeemTab === "image" ? "0 1px 2px rgba(15, 23, 42, 0.08)" : "none",
                  }}
                >
                  <LinDoIcons.QrCode size={14} />
                  <span>识图登录</span>
                </button>
              </div>

              <input
                ref={fileInputRef}
                type="file"
                accept="image/*"
                className="hidden"
                onChange={(e) => {
                  const file = e.target.files?.[0];
                  e.target.value = "";
                  if (file) void handleImageFile(file);
                }}
              />

              {/* 共用主内容区（无深链提示条时锁定 264px 防抖动，有提示条时自动伸展避免压扁输入框） */}
              <div
                role="tabpanel"
                aria-label={redeemTab === "token" ? "口令登录" : "识图登录"}
                className={
                  showDeepLinkBanner && redeemTab === "token"
                    ? "mt-4 flex min-h-[264px] flex-col"
                    : "mt-4 flex h-[264px] min-h-[264px] flex-col"
                }
              >
                {redeemTab === "token" ? (
                  <div className="flex flex-1 flex-col justify-between">
                    {showDeepLinkBanner ? (
                      <div
                        className="flex flex-1 flex-col justify-center gap-3 rounded-xl px-4 py-4 text-[12px] leading-relaxed"
                        style={{
                          backgroundColor: "var(--warning-tint, rgba(245, 158, 11, 0.12))",
                          border: "0.5px solid var(--warning-border, rgba(245, 158, 11, 0.35))",
                          color: "var(--ink-primary)",
                        }}
                      >
                        <div>
                          收到外部链接登录请求（链接声称账号：
                          <strong>{deepLinkUsername ? `@${deepLinkUsername}` : "未知账号"}</strong>
                          ，未校验，实际登录账号以凭证为准）。请仅确认由你自己其他设备生成的登录链接，切勿点击他人发送的链接。
                        </div>
                        <div className="flex items-center justify-between gap-2 rounded-lg px-3 py-2 text-[11px]"
                          style={{
                            backgroundColor: "var(--subtle-surface)",
                            border: "0.5px solid var(--hairline)",
                            color: "var(--ink-secondary)",
                          }}
                        >
                          <span className="truncate">已安全载入外部登录凭证（已隐藏明文）</span>
                          <button
                            type="button"
                            className="shrink-0 font-medium underline underline-offset-2"
                            style={{ color: "var(--ink-primary)" }}
                            onClick={() => {
                              setManualToken("");
                              setShowDeepLinkBanner(false);
                              if (redeemError) setRedeemError(null);
                            }}
                          >
                            切换手动粘贴
                          </button>
                        </div>
                      </div>
                    ) : (
                      <textarea
                        rows={4}
                        value={manualToken}
                        onChange={(e) => {
                          setManualToken(e.target.value);
                          if (redeemError) setRedeemError(null);
                        }}
                        onKeyDown={(e) => {
                          if (e.key === "Enter" && !e.shiftKey) {
                            e.preventDefault();
                            if (manualToken.trim() && !redeeming) {
                              void submitQrPayload(manualToken);
                            }
                          }
                        }}
                        spellCheck={false}
                        autoComplete="off"
                        placeholder="粘贴 lindo://qr-login?... 登录口令"
                        className="w-full flex-1 min-h-[96px] resize-none rounded-xl px-3.5 py-3 text-[13px] leading-relaxed break-all outline-none"
                        style={{
                          backgroundColor: "var(--subtle-surface)",
                          border: redeemError
                            ? "0.5px solid var(--error-border)"
                            : "0.5px solid var(--hairline)",
                          color: "var(--ink-primary)",
                        }}
                      />
                    )}

                    <div
                      role="alert"
                      aria-live="polite"
                      className="flex h-[24px] shrink-0 items-center justify-center px-1"
                    >
                      {redeemError && (
                        <p
                          className="truncate text-[12px] leading-5"
                          style={{ color: "#EF4444" }}
                          title={redeemError}
                        >
                          {redeemError}
                        </p>
                      )}
                    </div>

                    <div className="flex shrink-0 flex-col gap-2.5">
                      <button
                        type="button"
                        disabled={redeeming || decodingImage}
                        onClick={() => void handlePasteTokenButton()}
                        className="lindo-interactive flex h-[42px] w-full items-center justify-center gap-2 rounded-xl text-[13.5px] font-medium disabled:opacity-55"
                        style={{
                          border: "0.5px solid var(--hairline)",
                          color: "var(--ink-primary)",
                        }}
                      >
                        <LinDoIcons.Copy size={15} style={{ color: "var(--ink-secondary)" }} />
                        <span>粘贴口令</span>
                      </button>

                      <button
                        type="button"
                        disabled={!manualToken.trim() || redeeming || decodingImage}
                        onClick={() => void submitQrPayload(manualToken)}
                        className="flex h-[44px] w-full items-center justify-center rounded-xl text-[13.5px] font-bold transition-opacity hover:opacity-92 cursor-pointer disabled:opacity-50"
                        style={{
                          backgroundColor: "var(--publish-btn-bg)",
                          color: "var(--publish-btn-fg)",
                        }}
                      >
                        {redeeming ? "正在登录…" : "确认登录"}
                      </button>
                    </div>
                  </div>
                ) : (
                  <div className="flex h-full flex-col justify-between">
                    <button
                      type="button"
                      disabled={redeeming || decodingImage}
                      onClick={() => fileInputRef.current?.click()}
                      className="lindo-interactive flex w-full flex-1 min-h-0 flex-col items-center justify-center rounded-2xl px-4 py-5 text-center transition-colors disabled:opacity-60"
                      style={{
                        backgroundColor: "var(--subtle-surface)",
                        border: dragActive
                          ? "1.5px dashed var(--brand-gold)"
                          : "1px dashed var(--hairline)",
                      }}
                    >
                      {decodingImage || redeeming ? (
                        <>
                          <SmoothRefreshIcon spinning size={26} />
                          <span
                            className="mt-2.5 text-[13.5px] font-semibold"
                            style={{ color: "var(--ink-primary)" }}
                          >
                            {decodingImage ? "识别二维码中…" : "正在登录…"}
                          </span>
                        </>
                      ) : (
                        <>
                          <span style={{ color: "var(--brand-gold)" }}>
                            <LinDoIcons.QrCode size={32} />
                          </span>
                          <span
                            className="mt-2.5 text-[14px] font-semibold"
                            style={{ color: "var(--ink-primary)" }}
                          >
                            选择或拖入二维码截图
                          </span>
                          <span
                            className="mt-1 text-[12px]"
                            style={{ color: "var(--ink-tertiary)" }}
                          >
                            支持点击选图、拖入文件或按 Ctrl+V / ⌘V 粘贴
                          </span>
                        </>
                      )}
                    </button>

                    <div
                      role="alert"
                      aria-live="polite"
                      className="flex h-[24px] shrink-0 items-center justify-center px-1"
                    >
                      {redeemError && (
                        <p
                          className="truncate text-[12px] leading-5"
                          style={{ color: "#EF4444" }}
                          title={redeemError}
                        >
                          {redeemError}
                        </p>
                      )}
                    </div>

                    <button
                      type="button"
                      disabled={redeeming || decodingImage}
                      onClick={() => void handlePasteImageFromClipboardButton()}
                      className="lindo-interactive flex h-[44px] w-full shrink-0 items-center justify-center gap-2 rounded-xl text-[13.5px] font-medium disabled:opacity-55"
                      style={{
                        border: "0.5px solid var(--hairline)",
                        color: "var(--ink-primary)",
                      }}
                    >
                      <LinDoIcons.Image size={15} style={{ color: "var(--ink-secondary)" }} />
                      <span>从剪贴板识图</span>
                    </button>
                  </div>
                )}
              </div>
            </div>
          )}
        </div>
      </div>
    </div>
  );
};

/* ==================== 5. 游客登录引导弹窗 ==================== */
export const GuestLoginGuideModal: React.FC<{
  title: string;
  subtitle: string;
  dismissLabel?: string;
  hasSavedAccounts?: boolean;
  onPrimaryWebLogin: () => void;
  onBrowserOneClickAuth: () => void;
  onOpenQrLogin: () => void;
  onOpenSavedAccounts?: () => void;
  onDismiss: () => void;
}> = ({
  title,
  subtitle,
  dismissLabel = "继续以游客浏览",
  hasSavedAccounts = false,
  onPrimaryWebLogin,
  onBrowserOneClickAuth,
  onOpenQrLogin,
  onOpenSavedAccounts,
  onDismiss,
}) => (
  // 标记游客登录引导浮层，供增强阅读弹窗判断 Esc 关闭优先级。
  <div
    data-lindo-guest-login="true"
    className="fixed inset-0 z-50 flex items-center justify-center bg-black/62 p-4"
    onClick={onDismiss}
  >
    <div
      className="w-[380px] max-w-full rounded-2xl p-6 text-center shadow-2xl"
      style={{
        backgroundColor: "var(--card-surface)",
        border: "0.5px solid var(--hairline)",
      }}
      onClick={(e) => e.stopPropagation()}
    >
      <MascotIllustration pose="greeting" sizePx={64} className="mx-auto block" />
      <h3
        className="mt-3.5 text-[18.5px] font-bold tracking-tight"
        style={{ color: "var(--ink-primary)" }}
      >
        {title}
      </h3>
      <p
        className="mt-1.5 text-[13.2px] leading-relaxed"
        style={{ color: "var(--ink-secondary)" }}
      >
        {subtitle}
      </p>

      <div className="mt-5 space-y-2.5">
        <button
          type="button"
          onClick={onPrimaryWebLogin}
          className="flex h-[46px] w-full items-center justify-center rounded-xl text-[14.5px] font-bold transition-opacity hover:opacity-92 cursor-pointer"
          style={{
            backgroundColor: "var(--publish-btn-bg)",
            color: "var(--publish-btn-fg)",
          }}
        >
          使用 Linuxdo 登录
        </button>

        <button
          type="button"
          onClick={onBrowserOneClickAuth}
          className="lindo-interactive flex h-[46px] w-full items-center justify-center gap-2 rounded-xl text-[14px] font-semibold"
          style={{
            backgroundColor: "var(--subtle-surface)",
            border: "0.5px solid var(--hairline)",
            color: "var(--ink-primary)",
          }}
        >
          <LinDoIcons.Globe size={16} />
          <span>系统浏览器授权</span>
        </button>

        <button
          type="button"
          onClick={onOpenQrLogin}
          className="lindo-interactive flex h-[46px] w-full items-center justify-center gap-2 rounded-xl text-[14px] font-semibold"
          style={{
            backgroundColor: "var(--subtle-surface)",
            border: "0.5px solid var(--hairline)",
            color: "var(--ink-primary)",
          }}
        >
          <LinDoIcons.QrCode size={16} />
          <span>二维码 / 口令登录</span>
        </button>

        {hasSavedAccounts && onOpenSavedAccounts && (
          <div className="pt-0.5">
            <button
              type="button"
              onClick={onOpenSavedAccounts}
              className="lindo-interactive rounded-lg px-3 py-1 text-[13px] font-medium"
              style={{ color: "var(--active-chip-text)" }}
            >
              切换已保存账号
            </button>
          </div>
        )}

        <button
          type="button"
          onClick={onDismiss}
          className="lindo-interactive inline-flex rounded-lg px-4 py-1.5 text-[13px] font-medium"
          style={{ color: "var(--ink-tertiary)" }}
        >
          {dismissLabel}
        </button>
      </div>
    </div>
  </div>
);

/* ==================== 6. 通用确认对话框 ==================== */
export const ConfirmDialog: React.FC<{
  title: string;
  detail?: string;
  confirmLabel: string;
  cancelLabel?: string;
  destructive?: boolean;
  alternateLabel?: string;
  onAlternate?: () => void;
  onCancel: () => void;
  onConfirm: () => void;
}> = ({
  title,
  detail,
  confirmLabel,
  cancelLabel = "取消",
  destructive,
  alternateLabel,
  onAlternate,
  onCancel,
  onConfirm,
}) => (
  <FeatureFrame compact title={title} close={onCancel}>
    {detail && <p className="text-[13px] leading-relaxed text-[var(--ink-secondary)]">{detail}</p>}
    <div className="lindo-settings-actions">
      {alternateLabel && onAlternate && (
        <button type="button" onClick={onAlternate} className="lindo-settings-button col-span-2">
          {alternateLabel}
        </button>
      )}
      <button type="button" onClick={onCancel} className="lindo-settings-button">{cancelLabel}</button>
      <button type="button" onClick={onConfirm}
        className={destructive ? "lindo-settings-button is-danger" : "lindo-settings-button is-primary"}>
        {confirmLabel}
      </button>
    </div>
  </FeatureFrame>
);

/* ==================== 7. 全站搜索（支持高级筛选、用户/标签直达、相关性/最新/获赞/浏览排序与分页） ==================== */
