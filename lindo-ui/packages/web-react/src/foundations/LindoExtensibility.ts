import type { ReactNode } from "react";
import { flushSync } from "react-dom";
import type { LindoBrandVariant } from "./LindoBrandMark";
import type { LindoIconName, LindoIconSpec } from "../tokens/icons";
import {
  LINDO_BUILTIN_THEME_PACKS,
  type LindoThemePack,
  type LindoThemeTokenOverrides,
} from "../tokens/themePacks";
import {
  LINDO_SEMANTIC,
  resolveLindoSemanticTokens,
  type LindoColorMode,
  type LindoResolvedPalette,
  type LindoSurfaceTokens,
} from "../tokens/tokens";

export type LindoAnyIconName = LindoIconName | (string & {});
export type LindoThemeTransitionMode = "crossfade" | "ripple" | "instant";
export type LindoPageLoaderVariant = "auto" | "brand" | "spinner";
export type LindoPageLoaderStyle =
  | "auto"
  | "amber-comet"
  | "ink-pulse"
  | "hairline-orbit"
  | "ember-snow"
  | "lantern-glow";

export type LindoResolvedPageLoaderStyle = Exclude<LindoPageLoaderStyle, "auto">;

const VALID_LOADER_STYLES: ReadonlySet<string> = new Set<LindoResolvedPageLoaderStyle>([
  "amber-comet",
  "ink-pulse",
  "hairline-orbit",
  "ember-snow",
  "lantern-glow",
]);

export function parseLindoPageLoaderStyle(raw?: string | null): LindoResolvedPageLoaderStyle | undefined {
  const clean = raw?.trim().toLowerCase();
  if (!clean || !VALID_LOADER_STYLES.has(clean)) return undefined;
  return clean as LindoResolvedPageLoaderStyle;
}

export interface LindoPageLoaderRenderContext {
  readonly animated: boolean;
  readonly compact: boolean;
  readonly themePackId: string | null;
  readonly loadingStyle: LindoResolvedPageLoaderStyle;
  readonly extensions: Readonly<Record<string, string>>;
}

export interface LindoLoadingDefaults {
  /** Global default for loading animations (`LindoSpinner`, `LindoSkeleton`, `LindoRefreshButton`, `LindoPageLoader`). Still strictly overridden by `reduceMotion`. */
  readonly animated?: boolean;
  /** Default visual variant for `LindoPageLoader` when `variant="auto"` and active ThemePack does not declare `extensions.loadingVariant`. */
  readonly pageLoaderVariant?: "brand" | "spinner";
  /** Default orbital atmosphere style for `LindoPageLoader` when `loadingStyle="auto"` and active ThemePack does not declare `extensions.loadingStyle`. */
  readonly pageLoaderStyle?: LindoResolvedPageLoaderStyle;
  /** Default Brand v4 emblem variant synced with App Icon / Theme selection. */
  readonly brandVariant?: LindoBrandVariant;
  /** Optional host-wide custom indicator renderer for `LindoPageLoader` (e.g. seasonal/festival brand loader). */
  readonly renderPageIndicator?: (context: LindoPageLoaderRenderContext) => ReactNode;
}

export interface LindoComponentDefaults {
  readonly avatar?: {
    readonly autoSiteRules?: boolean;
  };
  readonly topicRow?: {
    readonly compact?: boolean;
    readonly showAvatar?: boolean;
  };
  readonly modal?: {
    readonly closeOnScrim?: boolean;
    readonly closeOnEscape?: boolean;
  };
  readonly button?: {
    readonly size?: "sm" | "md";
  };
  readonly loading?: LindoLoadingDefaults;
}

/* =========================================================================
 * 1. Extensible Theme Pack Registry (Built-in SSOT Packs + Runtime Packs)
 * ========================================================================= */
const runtimeThemePacks = new Map<string, LindoThemePack>();

export function registerLindoThemePack(pack: LindoThemePack): void {
  runtimeThemePacks.set(pack.id, pack);
}

export function unregisterLindoThemePack(id: string): void {
  runtimeThemePacks.delete(id);
}

export function getLindoThemePack(id: string): LindoThemePack | undefined {
  return runtimeThemePacks.get(id) ?? LINDO_BUILTIN_THEME_PACKS.find((p) => p.id === id);
}

export function listLindoThemePacks(): LindoThemePack[] {
  const byId = new Map<string, LindoThemePack>();
  for (const p of LINDO_BUILTIN_THEME_PACKS) byId.set(p.id, p);
  for (const [id, p] of runtimeThemePacks.entries()) byId.set(id, p);
  return Array.from(byId.values());
}

/* =========================================================================
 * 2. Extensible Vector Icon Registry
 * ========================================================================= */
const runtimeIcons = new Map<string, LindoIconSpec>();

export function registerLindoIcons(icons: Readonly<Record<string, LindoIconSpec>>): void {
  for (const [name, def] of Object.entries(icons)) {
    runtimeIcons.set(name, def);
  }
}

export function unregisterLindoIcon(name: string): void {
  runtimeIcons.delete(name);
}

export function getRegisteredLindoIcon(name: string): LindoIconSpec | undefined {
  return runtimeIcons.get(name);
}

/* =========================================================================
 * 3. Theme Pack + Token Overrides -> CSS Custom Properties & Resolved Palette
 * ========================================================================= */
function camelToKebab(str: string): string {
  return str.replace(/[A-Z]/g, (m) => `-${m.toLowerCase()}`);
}

export interface LindoThemeOverrideResult {
  readonly cssVars: Record<string, string>;
  readonly extensions: Record<string, string>;
  readonly palette: LindoResolvedPalette;
}

export function applyLindoThemeOverrides(
  basePalette: LindoResolvedPalette,
  mode: LindoColorMode,
  pack?: LindoThemePack | null,
  overrides?: LindoThemeTokenOverrides | null
): LindoThemeOverrideResult {
  const cssVars: Record<string, string> = {};
  const extensions: Record<string, string> = {};
  const PROTECTED_VERIFY_SEMANTIC_KEYS = new Set(["verify-tint", "verify-bg"]);

  const rawMergedSurface = {
    ...(pack?.surface?.[mode] ?? {}),
    ...(overrides?.surface ?? {}),
  };
  const mergedSurface: Record<string, string> = {};
  for (const [k, v] of Object.entries(rawMergedSurface)) {
    const kebabKey = camelToKebab(k).toLowerCase();
    // Redline #4 (Verify-Never-Red): block cast-injection into surface overrides as well
    if (v !== undefined && !PROTECTED_VERIFY_SEMANTIC_KEYS.has(kebabKey)) {
      mergedSurface[k] = v;
      cssVars[`--lindo-${kebabKey}`] = v;
    }
  }

  const mergedBrand = {
    ...(pack?.brand?.[mode] ?? {}),
    ...(overrides?.brand ?? {}),
  };
  const swatch = overrides?.brand?.swatch ?? pack?.brand?.swatch;
  const logoDo = overrides?.brand?.logoDo ?? pack?.brand?.logoDo;
  const nextAccent = mergedBrand.accent ?? basePalette.accent;
  const nextChipBg = mergedBrand.chipBg ?? basePalette.activeChipBg;
  const nextChipFg = mergedBrand.chipFg ?? basePalette.activeChipFg;
  const nextPublishBg = mergedBrand.publishBg ?? basePalette.publishBg;
  const nextPublishFg = mergedBrand.publishFg ?? basePalette.publishFg;
  const nextSwatch = swatch ?? basePalette.swatch;
  const nextLogoDo = logoDo ?? basePalette.logoDo;

  const nextSurface: LindoSurfaceTokens = {
    canvas: mergedSurface.canvas ?? basePalette.canvas,
    groupedCanvas: mergedSurface.groupedCanvas ?? basePalette.groupedCanvas,
    cardSurface: mergedSurface.cardSurface ?? basePalette.cardSurface,
    elevatedSurface: mergedSurface.elevatedSurface ?? basePalette.elevatedSurface,
    feedSurface: mergedSurface.feedSurface ?? basePalette.feedSurface,
    selectedRowBg: mergedSurface.selectedRowBg ?? basePalette.selectedRowBg,
    subtleSurface: mergedSurface.subtleSurface ?? basePalette.subtleSurface,
    navBarSurface: mergedSurface.navBarSurface ?? basePalette.navBarSurface,
    tonalPill: mergedSurface.tonalPill ?? basePalette.tonalPill,
    onTonalPill: mergedSurface.onTonalPill ?? basePalette.onTonalPill,
    inkPrimary: mergedSurface.inkPrimary ?? basePalette.inkPrimary,
    inkBody: mergedSurface.inkBody ?? basePalette.inkBody,
    inkSecondary: mergedSurface.inkSecondary ?? basePalette.inkSecondary,
    inkTertiary: mergedSurface.inkTertiary ?? basePalette.inkTertiary,
    hairline: mergedSurface.hairline ?? basePalette.hairline,
    hairlineSoft: mergedSurface.hairlineSoft ?? basePalette.hairlineSoft,
    codeBg: mergedSurface.codeBg ?? basePalette.codeBg,
    hoverOverlay: mergedSurface.hoverOverlay ?? basePalette.hoverOverlay,
    pressOverlay: mergedSurface.pressOverlay ?? basePalette.pressOverlay,
  };

  const reResolvedSemantic = resolveLindoSemanticTokens(mode, nextSurface, {
    swatch: nextSwatch,
    logoDo: nextLogoDo,
    accent: nextAccent,
    chipBg: nextChipBg,
    chipFg: nextChipFg,
    publishBg: nextPublishBg,
    publishFg: nextPublishFg,
  });

  if (mergedBrand.accent) {
    cssVars["--lindo-accent"] = mergedBrand.accent;
    // Redline #4 (Verify-Never-Red): verifyTint is intentionally fixed & never follows brand accent
    if ((LINDO_SEMANTIC[mode].unreadBadgeBg as string) === "$accent") {
      cssVars["--lindo-unread-badge-bg"] = mergedBrand.accent;
    }
  }
  if (mergedBrand.chipBg) cssVars["--lindo-active-chip-bg"] = mergedBrand.chipBg;
  if (mergedBrand.chipFg) cssVars["--lindo-active-chip-fg"] = mergedBrand.chipFg;
  if (mergedBrand.publishBg) cssVars["--lindo-publish-bg"] = mergedBrand.publishBg;
  if (mergedBrand.publishFg) cssVars["--lindo-publish-fg"] = mergedBrand.publishFg;
  if (swatch) cssVars["--lindo-swatch"] = swatch;
  if (logoDo) cssVars["--lindo-logo-do"] = logoDo;

  const rawMergedSemantic = {
    ...(pack?.semantic?.[mode] ?? {}),
    ...(overrides?.semantic ?? {}),
  };
  const mergedSemantic: Record<string, string> = {};
  for (const [k, v] of Object.entries(rawMergedSemantic)) {
    const kebabKey = camelToKebab(k).toLowerCase();
    // Redline #4 (Verify-Never-Red): block runtime ThemePack / cast injection of verifyTint or verifyBg (camel or kebab)
    if (v !== undefined && !PROTECTED_VERIFY_SEMANTIC_KEYS.has(kebabKey)) {
      mergedSemantic[k] = v;
      cssVars[`--lindo-${kebabKey}`] = v;
    }
  }

  const mergedRadius = {
    ...(pack?.radius ?? {}),
    ...(overrides?.radius ?? {}),
  };
  for (const [k, v] of Object.entries(mergedRadius)) {
    if (typeof v === "number") {
      cssVars[`--lindo-radius-${camelToKebab(k)}`] = `${v}px`;
    }
  }

  const rawExt = {
    ...(pack?.extensions ?? {}),
    ...(overrides?.extensions ?? {}),
  };
  for (const [k, v] of Object.entries(rawExt)) {
    extensions[k] = v;
    cssVars[`--lindo-ext-${camelToKebab(k)}`] = v;
  }

  const palette: LindoResolvedPalette = {
    ...basePalette,
    ...nextSurface,
    ...reResolvedSemantic,
    ...mergedSemantic,
    swatch: nextSwatch,
    logoDo: nextLogoDo,
    accent: nextAccent,
    activeChipBg: nextChipBg,
    activeChipFg: nextChipFg,
    publishBg: nextPublishBg,
    publishFg: nextPublishFg,
    radius: {
      ...basePalette.radius,
      ...mergedRadius,
    },
  };

  return { cssVars, extensions, palette };
}

/* =========================================================================
 * 4. Silky Theme Transition Engine (View Transitions API + Zero-Overhead Fallback)
 * ========================================================================= */
let lastPointerOrigin: { x: number; y: number } | null = null;
let pointerTrackerInstalled = false;
let activeViewTransitionCount = 0;
let fallbackCleanupTimer: ReturnType<typeof setTimeout> | null = null;

export function ensureLindoPointerOriginTracker(): void {
  if (pointerTrackerInstalled || typeof window === "undefined") return;
  pointerTrackerInstalled = true;
  window.addEventListener(
    "pointerdown",
    (e) => {
      lastPointerOrigin = { x: e.clientX, y: e.clientY };
    },
    { capture: true, passive: true }
  );
}

export function isLindoViewTransitionRunning(): boolean {
  return activeViewTransitionCount > 0;
}

export function triggerLindoScopedFallbackTransition(durationMs = 240): void {
  if (typeof document === "undefined") return;
  const root = document.documentElement;
  root.dataset.lindoThemeTransitioning = "true";
  if (fallbackCleanupTimer) clearTimeout(fallbackCleanupTimer);
  fallbackCleanupTimer = setTimeout(() => {
    delete root.dataset.lindoThemeTransitioning;
    fallbackCleanupTimer = null;
  }, durationMs + 30);
}

export interface LindoThemeTransitionOptions {
  mode?: LindoThemeTransitionMode;
  reduceMotion?: boolean;
  /** Optional explicit screen origin for `"ripple"` mode (defaults to last pointer coordinate or viewport center). */
  origin?: { x: number; y: number };
  durationMs?: number;
}

type StartViewTransitionFn = (cb: () => void) => {
  ready: Promise<void>;
  finished: Promise<void>;
};

function isLinuxWebKitGtk(): boolean {
  const ua = typeof navigator !== "undefined" ? navigator.userAgent || "" : "";
  const isWebKit = /AppleWebKit/i.test(ua);
  const isNonChromiumGecko = !/Chrome|Chromium|Edg|Firefox/i.test(ua);
  if (typeof document !== "undefined" && document.documentElement.dataset.platform?.toLowerCase() === "linux") {
    if (!ua || (isWebKit && !/Chrome|Chromium/i.test(ua))) {
      return true;
    }
  }
  if (ua && /\bLinux\b/i.test(ua) && !/\bAndroid\b/i.test(ua) && isWebKit && isNonChromiumGecko && !/jsdom/i.test(ua)) {
    return true;
  }
  return false;
}

/**
 * Returns whether the current browser/WebView safely supports `document.startViewTransition`.
 * Guards against Linux WebKitGTK root-snapshot crashes when DMA-BUF is unavailable (WebKit #324730).
 */
export function supportsLindoViewTransition(): boolean {
  if (typeof document === "undefined") return false;
  const startVt = (document as unknown as { startViewTransition?: StartViewTransitionFn }).startViewTransition;
  if (typeof startVt !== "function") return false;
  if (isLinuxWebKitGtk()) return false;
  return true;
}

/**
 * Executes a theme state update with an atomic silky transition:
 * - `"crossfade"` (default): GPU View Transition crossfade (260ms) with scoped CSS fallback
 * - `"ripple"`: Circular reveal from the clicked button/swatch (400ms)
 * - `"instant"` or `reduceMotion`: Immediate 0ms switch
 * - Automatically bypasses `document.startViewTransition` on Linux WebKitGTK (WebKit #324730) with instant update
 */
export function runLindoThemeTransition(
  update: () => void,
  options: LindoThemeTransitionOptions = {}
): void {
  const mode: LindoThemeTransitionMode = options.mode ?? "crossfade";
  const prefersReduced =
    typeof window !== "undefined" &&
    typeof window.matchMedia === "function" &&
    window.matchMedia("(prefers-reduced-motion: reduce)").matches;

  if (mode === "instant" || options.reduceMotion || prefersReduced || typeof document === "undefined") {
    update();
    return;
  }

  if (isLinuxWebKitGtk()) {
    update();
    return;
  }

  if (supportsLindoViewTransition()) {
    const startVt = (document as unknown as { startViewTransition: StartViewTransitionFn }).startViewTransition;
    const root = document.documentElement;
    const vw = typeof window !== "undefined" ? window.innerWidth : 1280;
    const vh = typeof window !== "undefined" ? window.innerHeight : 800;
    const origin = options.origin ?? lastPointerOrigin ?? { x: vw / 2, y: 24 };
    const maxRadius = Math.hypot(Math.max(origin.x, vw - origin.x), Math.max(origin.y, vh - origin.y));
    const duration = options.durationMs ?? (mode === "ripple" ? 400 : 260);

    root.dataset.lindoVtMode = mode;
    root.style.setProperty("--lindo-vt-x", `${Math.round(origin.x)}px`);
    root.style.setProperty("--lindo-vt-y", `${Math.round(origin.y)}px`);
    root.style.setProperty("--lindo-vt-r", `${Math.ceil(maxRadius)}px`);
    root.style.setProperty("--lindo-vt-duration", `${duration}ms`);

    activeViewTransitionCount += 1;
    try {
      const vt = startVt.call(document, () => {
        flushSync(() => {
          update();
        });
      });
      vt.ready?.catch?.(() => {});
      void vt.finished
        .catch(() => {})
        .finally(() => {
          activeViewTransitionCount = Math.max(0, activeViewTransitionCount - 1);
          if (activeViewTransitionCount === 0) {
            delete root.dataset.lindoVtMode;
          }
        });
    } catch {
      activeViewTransitionCount = Math.max(0, activeViewTransitionCount - 1);
      delete root.dataset.lindoVtMode;
      triggerLindoScopedFallbackTransition(options.durationMs ?? 240);
      update();
    }
    return;
  }

  triggerLindoScopedFallbackTransition(options.durationMs ?? 240);
  update();
}
