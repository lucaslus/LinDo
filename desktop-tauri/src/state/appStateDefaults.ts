// @contract
// Owned state:    none (pure defaults, preference normalizers, and post/detail merge helpers)
// Inputs/Events:  imported by App.tsx and desktop tests
// Forbidden:      network I/O, Tauri invoke, mutable singletons
// Log tag:        [desktop.app_helpers]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/feedResume.test.ts

import {
  DEFAULT_DESKTOP_APP_ICON,
  normalizeDesktopAppIcon,
} from "../lib/appIcons";
import {
  FLOATING_REFRESH_DEFAULT_EDGE,
  FLOATING_REFRESH_DEFAULT_Y_RATIO,
} from "../components/FloatingRefreshButton";
import { normalizeColorSchemePreset } from "../lib/palette";
import {
  clampReaderFontStep,
  normalizeReaderFontFamily,
  normalizeReaderPaperMode,
  normalizeReaderWidthMode,
} from "../components/ReaderModeFeatures";
import { putCachedTopicDetail } from "../lib/cache/topicDetailCache";
import type {
  ComposerLaunchRequest,
  DefaultFeedSortPref,
  FeedSort,
  LocalDraftRecord,
  PostItemModel,
  TopicDetailModel,
  UserPreferences,
} from "../lib/types";

export const DEFAULT_PREFS: UserPreferences = {
  appearance: "dark",
  themeOption: "WARM_ORANGE",
  themeStyle: "standard",
  colorSchemePreset: "lindo_default",
  fontScale: 1.0,
  splitFraction: 0.42,
  compactFeed: true,
  defaultSearchExpanded: true,
  enableAnimations: false,
  showHomeMotto: false,
  autoOpenFirstTopic: false,
  rememberReadingFloor: true,
  hideMascot: false,
  hideAvatars: false,
  focusScrollAutoHide: false,
  expandFloorRepliesByDefault: false,
  flatPostStreamLayout: false,
  showExactPostTime: false,
  compactAdjacentReplyQuote: true,
  floatingRefreshButton: false,
  verticalFloorScrubber: false,
  quickImmersiveReader: true,
  defaultImmersiveReader: false,
  showSidebarToggleButton: false,
  showTopHeaderToggleButton: false,
  floatingRefreshEdge: FLOATING_REFRESH_DEFAULT_EDGE,
  floatingRefreshYRatio: FLOATING_REFRESH_DEFAULT_Y_RATIO,
  multiTabBrowserClickMode: false,
  pendingFeedNewTopicsOnly: false,
  defaultFeedSort: "latest",
  enhanceReading: false,
  readerFontFamily: "sans",
  readerFontStep: 0,
  readerWidthMode: "standard",
  readerPaperMode: "theme",
  echRoutingMode: "smart_auto",
  echDefaultDirectV71Migrated: true,
  echProxyFirstV126Migrated: true,
  appIcon: DEFAULT_DESKTOP_APP_ICON,
};

export const DESKTOP_UNREAD_POLL_INTERVAL_MS = 30_000;
export const DESKTOP_UNREAD_POLL_LIVE_FALLBACK_INTERVAL_MS = 90_000;
export const DESKTOP_UNREAD_BACKGROUND_POLL_INTERVAL_MS = 60_000;
export const DESKTOP_UNREAD_FOCUS_MIN_INTERVAL_MS = 10_000;
export const DESKTOP_UNREAD_FOCUS_DELAY_MS = 1_500;
export const DESKTOP_UNREAD_BACKOFF_BASE_MS = 60_000;
export const DESKTOP_UNREAD_BACKOFF_MAX_MS = 180_000;

export function sanitizeSplitFraction(value: unknown): number {
  const numeric = typeof value === "number" ? value : Number(value);
  if (!Number.isFinite(numeric)) return DEFAULT_PREFS.splitFraction;
  return Math.min(0.75, Math.max(0.24, numeric));
}

export function normalizeDefaultFeedSort(raw: unknown): DefaultFeedSortPref {
  const clean = typeof raw === "string" ? raw.trim().toLowerCase() : "";
  if (clean === "hot" || clean === "new" || clean === "unread" || clean === "follow") {
    return clean;
  }
  return "latest";
}

export function resolveInitialFeedSort(pref: unknown, isAuthorized: boolean): FeedSort {
  const norm = normalizeDefaultFeedSort(pref);
  if (!isAuthorized && (norm === "new" || norm === "unread" || norm === "follow")) {
    return "latest";
  }
  return norm;
}

export function normalizeUserPreferences(raw?: Partial<UserPreferences> | null): UserPreferences {
  const merged: UserPreferences = { ...DEFAULT_PREFS };
  if (raw && typeof raw === "object") {
    for (const [key, val] of Object.entries(raw)) {
      if (val !== undefined && val !== null) {
        (merged as unknown as Record<string, unknown>)[key] = val;
      }
    }
  }
  merged.splitFraction = sanitizeSplitFraction(merged.splitFraction);
  if (!Number.isFinite(merged.fontScale) || merged.fontScale <= 0) {
    merged.fontScale = DEFAULT_PREFS.fontScale;
  }
  merged.rememberReadingFloor = merged.rememberReadingFloor !== false;
  merged.hideAvatars = Boolean(merged.hideAvatars);
  merged.focusScrollAutoHide = Boolean(merged.focusScrollAutoHide);
  merged.flatPostStreamLayout = Boolean(merged.flatPostStreamLayout);
  merged.compactAdjacentReplyQuote = true;
  merged.verticalFloorScrubber = Boolean(merged.verticalFloorScrubber);
  merged.quickImmersiveReader = merged.quickImmersiveReader !== false;
  merged.defaultImmersiveReader = Boolean(merged.defaultImmersiveReader);
  merged.multiTabBrowserClickMode = Boolean(merged.multiTabBrowserClickMode);
  merged.pendingFeedNewTopicsOnly = Boolean(merged.pendingFeedNewTopicsOnly);
  merged.defaultFeedSort = normalizeDefaultFeedSort(merged.defaultFeedSort);
  merged.enhanceReading = Boolean(merged.enhanceReading);
  merged.colorSchemePreset = normalizeColorSchemePreset(merged.colorSchemePreset);
  merged.readerFontFamily = normalizeReaderFontFamily(merged.readerFontFamily);
  merged.readerFontStep = clampReaderFontStep(merged.readerFontStep);
  merged.appIcon = normalizeDesktopAppIcon(merged.appIcon);
  merged.readerWidthMode = normalizeReaderWidthMode(merged.readerWidthMode);
  merged.readerPaperMode = normalizeReaderPaperMode(merged.readerPaperMode);
  return merged;
}

export function localReplySlot(
  req: ComposerLaunchRequest,
  drafts: Record<string, LocalDraftRecord>
): string {
  const floor = req.replyToPostNumber ?? 0;
  const existing = Object.values(drafts)
    .filter(
      (draft) =>
        draft.action === "REPLY" &&
        draft.topicId === req.topicId &&
        (draft.replyToPostNumber ?? 0) === floor
    )
    .sort((a, b) => b.updatedAt - a.updatedAt)[0];
  if (existing) return existing.key;
  const legacy = `reply_${req.topicId}`;
  if (drafts[legacy] && (drafts[legacy].replyToPostNumber ?? 0) === floor) return legacy;
  const key = `${legacy}_${floor}`;
  // The old slot may now hold an unfinished reply retargeted to a different floor.
  return drafts[key] ? `${key}_${crypto.randomUUID()}` : key;
}

export function mergePostPreservingBadges(
  existing: PostItemModel | undefined,
  next: PostItemModel
): PostItemModel {
  if (!existing) return next;
  const preserveBoosts = next.hasBoostsField === false;
  const preserveCanBoost = next.hasCanBoostField === false;
  return {
    ...next,
    boosts: preserveBoosts ? existing.boosts : next.boosts,
    canBoost: preserveCanBoost ? existing.canBoost : next.canBoost,
    hasBoostsField: preserveBoosts ? existing.hasBoostsField : next.hasBoostsField,
    hasCanBoostField: preserveCanBoost ? existing.hasCanBoostField : next.hasCanBoostField,
    authorBadges:
      next.authorBadges && next.authorBadges.length > 0
        ? next.authorBadges
        : existing.authorBadges,
    badgesGranted:
      next.badgesGranted && next.badgesGranted.length > 0
        ? next.badgesGranted
        : existing.badgesGranted,
  };
}

export function mergeTopicDetailInPlace(
  prev: TopicDetailModel | null,
  fresh: TopicDetailModel,
  onlyOp: boolean
): TopicDetailModel {
  if (!prev || prev.id !== fresh.id || onlyOp) return fresh;
  const validStreamSet = fresh.streamIds.length > 0 ? new Set(fresh.streamIds) : null;
  const map = new Map<number, PostItemModel>();
  for (const existing of prev.posts) {
    if (!validStreamSet || validStreamSet.has(existing.id)) {
      map.set(existing.id, existing);
    }
  }
  for (const incoming of fresh.posts) {
    map.set(incoming.id, mergePostPreservingBadges(map.get(incoming.id), incoming));
  }
  const merged: TopicDetailModel = {
    ...fresh,
    posts: Array.from(map.values()).sort((a, b) => a.postNumber - b.postNumber),
  };
  if (merged.posts[0]?.postNumber === 1) {
    putCachedTopicDetail(merged);
  }
  return merged;
}
