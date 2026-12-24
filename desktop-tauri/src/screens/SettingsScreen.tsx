// @contract
// Owned state:    local ECH/routing accordion UI state
// Inputs/Events:  NetworkRoutingSetting, VisualStyleChoices
// Forbidden:      legacy background-only ECH controls removed in v1.1.77
// Log tag:        [desktop.screens.settings]
// Targeted test:  node scripts/test-desktop-qr-login.mjs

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
import { ExpandableSetting, hexLuminance } from "./ProfileScreen";
import { VerificationFaqPanel } from "./VerificationFaqPanel";

export function NetworkRoutingSetting({ mode, onSelect, initiallyOpen = false }: {
  initiallyOpen?: boolean;
  mode: UserPreferences["echRoutingMode"];
  onSelect: (mode: EchRoutingModePref) => void;
}) {
  const { enableAnimations } = useUiVisualMode();
  const [expanded, setExpanded] = useState(initiallyOpen);
  const [status, setStatus] = useState<EchDesktopSnapshot>();
  const [action, setAction] = useState<"idle" | "testing" | "ok" | "verify" | "limited" | "failed" | "confirm" | "clearing" | "cleared" | "clearFailed">("idle");
  const generation = useRef(0);
  const busy = useRef(false);
  const [pending, setPending] = useState(false);
  const selected: EchRoutingModePref =
    mode === "system_default"
      ? "system_default"
      : mode === "smart_auto"
        ? "smart_auto"
        : "ech_force_direct";
  useLayoutEffect(() => {
    generation.current++;
    setAction("idle");
    return () => { generation.current++; };
  }, [selected, expanded]);
  useEffect(() => {
    if (action === "idle" || action === "testing" || action === "clearing") return;
    const timer = window.setTimeout(() => setAction("idle"), action === "confirm" ? 6000 : 3200);
    return () => window.clearTimeout(timer);
  }, [action]);
  useEffect(() => {
    if (!expanded) return;
    let active = true;
    let updated = false;
    const unlisten = listen<EchDesktopSnapshot>("lindo://ech-updated", ({ payload }) => {
      updated = true;
      if (active) setStatus(payload);
    }).catch(() => undefined);
    void getEchStatus().then((next) => { if (active && !updated) setStatus(next); }).catch(() => {});
    return () => {
      active = false;
      void unlisten.then((remove) => remove?.());
    };
  }, [expanded]);
  async function runAction(clear: boolean) {
    if (busy.current || (!clear && status?.mode !== selected)) return;
    const request = ++generation.current;
    busy.current = true;
    setPending(true);
    setAction(clear ? "clearing" : "testing");
    try {
      if (clear) {
        await clearNetworkMemory();
        if (generation.current === request) setAction("cleared");
      } else {
        const result = await testForumConnection();
        if (generation.current !== request) return;
        setAction(result.challenge ? "verify" : result.deferred || result.status === 429 ? "limited" :
          result.status >= 200 && result.status < 300 ? "ok" : "failed");
      }
    } catch {
      if (generation.current === request) setAction(clear ? "clearFailed" : "failed");
    } finally {
      busy.current = false;
      setPending(false);
    }
  }
  const options = [
    { key: "ech_force_direct", label: "内部默认" },
    { key: "smart_auto", label: "代理优先" },
    { key: "system_default", label: "跟随系统网络" },
  ] as const satisfies ReadonlyArray<{ key: EchRoutingModePref; label: string }>;
  const labels = { idle:"测试连接", testing:"测试中", ok:"连接正常", verify:"需要验证", limited:"请求受限",
    failed:"未能连接", confirm:"取消", clearing:"清除中", cleared:"已清除记忆", clearFailed:"清除失败" };
  const success = action === "ok" || action === "cleared";
  const failure = action === "failed" || action === "clearFailed";
  const confirm = action === "confirm";
  const working = action === "testing" || action === "clearing";
  const Icon = success ? LinDoIcons.Check : confirm ? LinDoIcons.Close
    : failure || action === "verify" || action === "limited" ? LinDoIcons.AlertTriangle : LinDoIcons.WifiSpeed;
  const controls = (
      <div className="lindo-route-controls">
        <SettingsSegmentedChoices options={[...options]} selected={selected} onSelect={key => { if (selected !== key) onSelect(key); }} />
        <div className="mt-2 flex gap-2">
          <button type="button" onClick={() => confirm ? setAction("idle") : void runAction(false)}
            disabled={!confirm && (pending || status?.mode !== selected)}
            className="lindo-interactive lindo-route-test flex-1"
            style={{background: success ? "var(--solved-bg)" : "var(--subtle-surface)",
              color: success ? "var(--solved-fg)" : failure ? "var(--error-fg)" : confirm ? "var(--ink-secondary)" : "var(--accent)"}}>
            <span key={action} aria-hidden="true" className={!enableAnimations ? "inline-flex" : working ? "lindo-route-spin" : "lindo-route-icon"}>
              {(!working || !enableAnimations) && <Icon size={16}/>}
            </span>
            <span aria-live="polite">{labels[action]}</span>
          </button>
          <button type="button" disabled={pending} title="清除网络记忆" aria-label={confirm ? "确认清除网络记忆" : "清除网络记忆"}
            className="lindo-interactive lindo-route-clear" onClick={() => confirm ? void runAction(true) : setAction("confirm")}
            style={{color: confirm ? "var(--error-fg)" : "var(--ink-secondary)"}}>
            <LinDoIcons.Trash size={16}/>{confirm && "清除记忆"}
          </button>
        </div>
        <VpnBypassAssistantPanel
          mode={status?.mode ?? selected}
          echActive={status?.active}
          tunActive={status?.tunActive}
          vpnYielded={status?.vpnYielded}
          onRecheckRoute={async () => {
            const next = await recheckEchStatus();
            setStatus(next);
            return next;
          }}
        />
        <VerificationFaqPanel />
      </div>
  );
  if (initiallyOpen) return controls;
  return (
    <ExpandableSetting
      icon={<LinDoIcons.Globe size={19} />} title="网络设置"
      value={options.find(({ key }) => key === selected)?.label ?? ""}
      expanded={expanded} onToggle={() => setExpanded(open => !open)}
      extra={expanded && <CopyFeature id="network"/>}
    >
      {controls}
    </ExpandableSetting>
  );
}

export function VisualStyleChoices({value, onSelect}: {
  value: UserPreferences["themeStyle"];
  onSelect: (value: NonNullable<UserPreferences["themeStyle"]>) => void;
}) {
  return <SettingsSegmentedChoices
    options={[
      {key: "standard" as const, label: "标准", visual: <LinDoIcons.Sparkles size={15} />},
      {key: "lightweight" as const, label: "轻量", visual: <LinDoIcons.Layers size={15} />},
    ]}
    selected={normalizeThemeStyle(value)}
    onSelect={onSelect}
  />;
}

/** 1:1 对齐移动端 SettingsChoices：无硬描边等宽柔和圆角分段块 */
export function SettingsSegmentedChoices<K extends string>({
  options,
  selected,
  onSelect,
}: {
  options: Array<{ key: K; label: string; visual?: React.ReactNode }>;
  selected: K;
  onSelect: (key: K) => void;
}) {
  const perColWidth = options.some((opt) => opt.label.length > 5) ? 144 : 124;
  return (
    <div
      role="radiogroup"
      className="grid gap-1.5"
      style={{
        gridTemplateColumns: `repeat(${options.length}, minmax(0, 1fr))`,
        maxWidth: `${options.length * perColWidth}px`,
      }}
    >
      {options.map((opt) => {
        const active = opt.key === selected;
        return (
          <button
            key={opt.key}
            type="button"
            role="radio"
            aria-checked={active}
            onClick={() => onSelect(opt.key)}
            className="lindo-interactive flex h-[36px] select-none items-center justify-center gap-1.5 rounded-[7px] px-2.5 text-[13px] font-medium whitespace-nowrap cursor-pointer"
            style={{
              backgroundColor: active
                ? "var(--active-chip-bg)"
                : "color-mix(in srgb, var(--subtle-surface) 68%, transparent)",
              color: active ? "var(--active-chip-text)" : "var(--ink-secondary)",
            }}
          >
            {opt.visual ? <span className="inline-flex items-center">{opt.visual}</span> : null}
            <span>{opt.label}</span>
          </button>
        );
      })}
    </div>
  );
}

/** 1:1 对齐移动端 SettingsThemeChoices：纯粹精致的双环圆色盘 + 亮度自适应对勾 */
export const SettingsThemeSwatches: React.FC<{
  selectedKey: UserPreferences["themeOption"];
  onSelect: (key: UserPreferences["themeOption"]) => void;
}> = ({ selectedKey, onSelect }) => (
  <div role="radiogroup" className="flex flex-wrap items-center gap-1">
    {BRAND_THEMES.map((theme) => {
      const active = theme.key === selectedKey;
      const checkColor = hexLuminance(theme.swatchColor) > 0.4 ? "#101217" : "#FFFFFF";
      return (
        <button
          key={theme.key}
          type="button"
          role="radio"
          aria-checked={active}
          aria-label={theme.label}
          title={theme.label}
          onClick={() => onSelect(theme.key)}
          className="lindo-interactive group flex h-11 w-11 items-center justify-center rounded-full cursor-pointer"
        >
          <span
            className="flex h-[30px] w-[30px] items-center justify-center rounded-full transition-colors"
            style={{
              border: active ? "1.2px solid var(--active-chip-text)" : "1.2px solid transparent",
            }}
          >
            <span
              className="flex h-[22px] w-[22px] items-center justify-center rounded-full"
              style={{ backgroundColor: theme.swatchColor }}
            >
              {active && <LinDoIcons.Check size={13} style={{ color: checkColor }} />}
            </span>
          </span>
        </button>
      );
    })}
  </div>
);

/** 1:1 对齐移动端 SettingsFontSlider：最小/当前档位/最大 + 5 档步进金色滑杆 + 无边框实时字号预览句 */
export const SettingsFontSlider: React.FC<{
  currentScale: number;
  onSelectScale: (scale: number) => void;
}> = ({ currentScale, onSelectScale }) => {
  const trackRef = useRef<HTMLDivElement | null>(null);
  const committedIdx = useMemo(() => {
    const preset = nearestFontPreset(currentScale);
    const idx = FONT_SCALE_PRESETS.findIndex((p) => p.label === preset.label);
    return idx >= 0 ? idx : 2;
  }, [currentScale]);

  const [dragIdx, setDragIdx] = useState<number | null>(null);
  const activeIdx = dragIdx ?? committedIdx;
  const previewPreset = FONT_SCALE_PRESETS[activeIdx] ?? FONT_SCALE_PRESETS[2];
  const lastIdx = FONT_SCALE_PRESETS.length - 1;
  const pct = (activeIdx / lastIdx) * 100;

  const resolveIndexFromClientX = (clientX: number): number => {
    const el = trackRef.current;
    if (!el) return committedIdx;
    const rect = el.getBoundingClientRect();
    if (rect.width <= 0) return committedIdx;
    const ratio = Math.max(0, Math.min(1, (clientX - rect.left) / rect.width));
    return Math.round(ratio * lastIdx);
  };

  return (
    <div className="w-full select-none">
      <div className="flex items-center justify-between">
        <span className="text-[12px]" style={{ color: "var(--ink-secondary)" }}>
          最小
        </span>
        <span className="text-[13px] font-medium" style={{ color: "var(--active-chip-text)" }}>
          {previewPreset.label}
        </span>
        <span className="text-[12px]" style={{ color: "var(--ink-secondary)" }}>
          最大
        </span>
      </div>

      <div
        ref={trackRef}
        role="slider"
        tabIndex={0}
        aria-label="阅读字号滑块"
        aria-valuemin={0}
        aria-valuemax={lastIdx}
        aria-valuenow={activeIdx}
        aria-valuetext={previewPreset.label}
        onKeyDown={(e) => {
          if (e.key === "ArrowLeft" || e.key === "ArrowDown") {
            e.preventDefault();
            const next = Math.max(0, committedIdx - 1);
            if (next !== committedIdx) onSelectScale(FONT_SCALE_PRESETS[next].scale);
          } else if (e.key === "ArrowRight" || e.key === "ArrowUp") {
            e.preventDefault();
            const next = Math.min(lastIdx, committedIdx + 1);
            if (next !== committedIdx) onSelectScale(FONT_SCALE_PRESETS[next].scale);
          }
        }}
        onPointerDown={(e) => {
          if (e.button !== 0) return;
          e.preventDefault();
          const target = e.currentTarget;
          target.setPointerCapture(e.pointerId);
          let latest = resolveIndexFromClientX(e.clientX);
          setDragIdx(latest);

          const onMove = (ev: PointerEvent) => {
            latest = resolveIndexFromClientX(ev.clientX);
            setDragIdx(latest);
          };
          const onEnd = (ev: PointerEvent) => {
            if (target.hasPointerCapture(ev.pointerId)) {
              target.releasePointerCapture(ev.pointerId);
            }
            target.removeEventListener("pointermove", onMove);
            target.removeEventListener("pointerup", onEnd);
            target.removeEventListener("pointercancel", onEnd);
            setDragIdx(null);
            const chosen = FONT_SCALE_PRESETS[latest];
            if (chosen && Math.abs(chosen.scale - currentScale) > 0.001) {
              onSelectScale(chosen.scale);
            }
          };
          target.addEventListener("pointermove", onMove);
          target.addEventListener("pointerup", onEnd);
          target.addEventListener("pointercancel", onEnd);
        }}
        className="relative my-1 flex h-8 w-full items-center cursor-pointer outline-none"
      >
        <div
          className="relative h-[4px] w-full rounded-full"
          style={{ backgroundColor: "var(--hairline)" }}
        >
          <div
            className="absolute inset-y-0 left-0 rounded-full"
            style={{
              width: `${pct}%`,
              backgroundColor: "var(--brand-gold)",
            }}
          />
          {FONT_SCALE_PRESETS.map((p, idx) => {
            const stopPct = (idx / lastIdx) * 100;
            const passed = idx <= activeIdx;
            return (
              <span
                key={p.label}
                className="pointer-events-none absolute top-1/2 h-[6px] w-[6px] -translate-x-1/2 -translate-y-1/2 rounded-full"
                style={{
                  left: `${stopPct}%`,
                  backgroundColor: passed ? "var(--brand-gold)" : "var(--hairline)",
                }}
              />
            );
          })}
        </div>

        <span
          className="pointer-events-none absolute top-1/2 h-[18px] w-[18px] -translate-x-1/2 -translate-y-1/2 rounded-full transition-transform duration-75"
          style={{
            left: `${pct}%`,
            backgroundColor: "var(--brand-gold)",
            boxShadow: "0 1px 4px rgba(0, 0, 0, 0.28)",
          }}
        />
      </div>

      <div
        data-fixed-scale="1"
        className="pt-0.5 transition-[font-size] duration-100"
        style={{
          fontSize: `${Math.round(15.5 * previewPreset.scale * 10) / 10}px`,
          lineHeight: `${Math.round(23.5 * previewPreset.scale * 10) / 10}px`,
          color: "var(--ink-secondary)",
        }}
      >
        恰好的字号，让阅读更舒服。
      </div>
    </div>
  );
};

export const SettingRow: React.FC<{
  icon: React.ReactNode;
  title: string;
  value?: string;
  badgeText?: string;
  dot?: boolean;
  highlightValue?: boolean;
  valueColor?: string;
  hideDivider?: boolean;
  disabled?: boolean;
  onClick: () => void;
}> = ({
  icon,
  title,
  value,
  badgeText,
  dot,
  highlightValue,
  valueColor,
  hideDivider,
  disabled,
  onClick,
}) => (
  <div>
    <button
      type="button"
      disabled={disabled}
      onClick={onClick}
      className="lindo-interactive flex min-h-[46px] w-full items-center justify-between py-2.5 px-5 text-left"
    >
      <span
        className="flex items-center gap-3.5 text-[14.5px]"
        style={{ color: "var(--ink-primary)" }}
      >
        <span className="inline-flex shrink-0" style={{ color: "var(--ink-secondary)" }}>
          {icon}
        </span>
        <span>{title}</span>
      </span>
      <span
        className="flex items-center gap-1.5 text-[13px]"
        style={{ color: "var(--ink-tertiary)" }}
      >
        {dot && (
          <span
            className="h-1.5 w-1.5 shrink-0 rounded-full"
            style={{ backgroundColor: "var(--brand-gold)" }}
          />
        )}
        {badgeText && (
          <span
            className="rounded-full px-2.5 py-0.5 text-[11.5px] font-semibold"
            style={{
              backgroundColor: "var(--active-chip-bg)",
              color: "var(--active-chip-text)",
            }}
          >
            {badgeText}
          </span>
        )}
        {value && (
          <span
            className={highlightValue ? "font-medium" : undefined}
            style={
              valueColor
                ? { color: valueColor }
                : highlightValue
                  ? { color: "var(--ink-primary)" }
                  : undefined
            }
          >
            {value}
          </span>
        )}
        <LinDoIcons.ChevronRight size={14} />
      </span>
    </button>
    {!hideDivider && (
      <div className="ml-[52px] mr-5 h-[0.5px]" style={{ backgroundColor: "var(--hairline)" }} />
    )}
  </div>
);

export const ToggleSettingRow: React.FC<{
  icon?: React.ReactNode;
  title: string;
  info?: string;
  statusNote?: string;
  hint?: string;
  checked: boolean;
  disabled?: boolean;
  hideDivider?: boolean;
  onChange: (next: boolean) => void;
}> = ({ icon, title, info, statusNote, hint, checked, disabled = false, hideDivider, onChange }) => {
  const [infoOpen, setInfoOpen] = useState(false);
  const explanation = info || hint;
  const indentDivider = Boolean(icon);

  return (
    <div>
      <div
        onClick={() => {
          if (!disabled) onChange(!checked);
        }}
        className={`lindo-interactive flex min-h-[48px] w-full items-center justify-between px-5 ${
          disabled ? "opacity-75 cursor-default" : "cursor-pointer"
        }`}
      >
        <div className="flex min-w-0 flex-1 items-center gap-1.5 pr-3">
          <button
            type="button"
            role="switch"
            aria-label={title}
            aria-checked={checked}
            aria-disabled={disabled || undefined}
            disabled={disabled}
            onClick={(e) => {
              e.stopPropagation();
              if (!disabled) onChange(!checked);
            }}
            className={`flex min-w-0 items-center gap-3.5 py-2.5 text-left text-[14.5px] ${
              disabled ? "cursor-default" : "cursor-pointer"
            }`}
            style={{ color: "var(--ink-primary)" }}
          >
            {icon && (
              <span className="inline-flex shrink-0" style={{ color: "var(--ink-secondary)" }}>
                {icon}
              </span>
            )}
            <span className="truncate">{title}</span>
            {statusNote && (
              <span className="shrink-0 text-[11.5px] font-normal" style={{ color: "var(--ink-tertiary)" }}>
                {statusNote}
              </span>
            )}
          </button>

          {explanation && (
            <button
              type="button"
              data-setting-info-btn=""
              aria-label={`查看「${title}」说明`}
              aria-expanded={infoOpen}
              title="查看说明"
              onClick={(e) => {
                e.stopPropagation();
                setInfoOpen((v) => !v);
              }}
              className="lindo-interactive inline-flex h-6 w-6 shrink-0 items-center justify-center rounded-full cursor-pointer"
              style={{
                color: infoOpen ? "var(--active-chip-text)" : "var(--ink-tertiary)",
                backgroundColor: infoOpen ? "var(--active-chip-bg)" : "transparent",
              }}
            >
              <LinDoIcons.InfoCircle size={13.5} />
            </button>
          )}
        </div>

        <span
          aria-hidden="true"
          className="inline-flex h-6 w-11 shrink-0 items-center rounded-full p-0.5 transition-colors"
          style={{
            backgroundColor: checked ? "var(--brand-gold)" : "var(--tonal-pill)",
          }}
        >
          <span
            className="h-5 w-5 rounded-full transition-transform"
            style={{
              backgroundColor: checked ? "var(--publish-btn-fg)" : "#FFFFFF",
              transform: checked ? "translateX(20px)" : "translateX(0)",
            }}
          />
        </span>
      </div>

      {explanation && infoOpen && (
        <div
          data-setting-info-panel=""
          className={`${indentDivider ? "pl-[52px]" : "pl-5"} pr-5 pb-3 -mt-0.5 text-[12px] leading-[1.58]`}
          style={{ color: "var(--ink-secondary)" }}
        >
          {explanation}
        </div>
      )}

      {!hideDivider && (
        <div
          className={indentDivider ? "ml-[52px] mr-5 h-[0.5px]" : "mx-5 h-[0.5px]"}
          style={{ backgroundColor: "var(--hairline)" }}
        />
      )}
    </div>
  );
};

/* ==================== 4. 账号管理 / 切换账号 / 添加账号 ==================== */
