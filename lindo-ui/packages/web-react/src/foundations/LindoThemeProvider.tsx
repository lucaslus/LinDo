import React, { createContext, useCallback, useContext, useEffect, useMemo, useRef } from "react";
import type { LindoIconSpec } from "../tokens/icons";
import type { LindoThemePack, LindoThemeTokenOverrides } from "../tokens/themePacks";
import {
  computeLindoTieredFontScales,
  resolveLindoPalette,
  type LindoBrandThemeKey,
  type LindoColorMode,
  type LindoColorPresetKey,
  type LindoDensityMode,
  type LindoResolvedPalette,
  type LindoTieredFontScales,
} from "../tokens/tokens";
import { cn } from "../utils/cn";
import {
  applyLindoThemeOverrides,
  ensureLindoPointerOriginTracker,
  getLindoThemePack,
  isLindoViewTransitionRunning,
  runLindoThemeTransition,
  triggerLindoScopedFallbackTransition,
  type LindoComponentDefaults,
  type LindoThemeTransitionMode,
  type LindoThemeTransitionOptions,
} from "./LindoExtensibility";

export interface LindoThemeContextValue {
  readonly mode: LindoColorMode;
  readonly preset: LindoColorPresetKey;
  readonly density: LindoDensityMode;
  readonly brandTheme: LindoBrandThemeKey;
  readonly themePack: LindoThemePack | null;
  readonly extensions: Readonly<Record<string, string>>;
  readonly fontScale: number;
  readonly tieredFontScales: LindoTieredFontScales;
  readonly reduceMotion: boolean;
  readonly transitionMode: LindoThemeTransitionMode;
  readonly palette: LindoResolvedPalette;
  readonly components: LindoComponentDefaults;
  readonly customIcons: Readonly<Record<string, LindoIconSpec>>;
  /** Wrap any theme state setter to run an atomic silky crossfade or ripple transition. */
  readonly transitionTheme: (update: () => void, options?: Omit<LindoThemeTransitionOptions, "reduceMotion">) => void;
}

const EMPTY_RECORD: Readonly<Record<string, string>> = {};
const EMPTY_ICONS: Readonly<Record<string, LindoIconSpec>> = {};
const EMPTY_COMPONENTS: LindoComponentDefaults = {};

const DEFAULT_VALUE: LindoThemeContextValue = {
  mode: "dark",
  preset: "lindo_default",
  density: "standard",
  brandTheme: "OFFICIAL_GOLD",
  themePack: null,
  extensions: EMPTY_RECORD,
  fontScale: 1.0,
  tieredFontScales: computeLindoTieredFontScales(1.0),
  reduceMotion: false,
  transitionMode: "crossfade",
  palette: resolveLindoPalette({
    mode: "dark",
    preset: "lindo_default",
    density: "standard",
    brandTheme: "OFFICIAL_GOLD",
  }),
  components: EMPTY_COMPONENTS,
  customIcons: EMPTY_ICONS,
  transitionTheme: (update) => update(),
};

const LindoThemeContext = createContext<LindoThemeContextValue>(DEFAULT_VALUE);
const LindoCustomIconsContext = createContext<Readonly<Record<string, LindoIconSpec>>>(EMPTY_ICONS);
const LindoThemeTransitionContext = createContext<LindoThemeContextValue["transitionTheme"]>(
  (update) => update()
);

export function useLindoTheme(): LindoThemeContextValue {
  return useContext(LindoThemeContext);
}

/** Narrow context selector so icon nodes do not re-render on every theme/fontScale change. */
export function useLindoCustomIcons(): Readonly<Record<string, LindoIconSpec>> {
  return useContext(LindoCustomIconsContext);
}

/** Narrow context selector for triggering smooth View Transitions without subscribing to full palette state. */
export function useLindoThemeTransition(): LindoThemeContextValue["transitionTheme"] {
  return useContext(LindoThemeTransitionContext);
}

export interface LindoThemeProviderProps {
  mode?: LindoColorMode;
  preset?: LindoColorPresetKey;
  density?: LindoDensityMode;
  brandTheme?: LindoBrandThemeKey;
  /** Optional extensible theme pack (registered pack ID or inline `LindoThemePack` object). */
  themePack?: LindoThemePack | string | null;
  /** Fine-grained runtime token overrides layered cleanly on top of base palette & themePack. */
  tokenOverrides?: LindoThemeTokenOverrides | null;
  /** Provider-scoped custom vector icons extending the 157 built-in canonical icons. */
  icons?: Readonly<Record<string, LindoIconSpec>>;
  /** Library-wide default component behavior overrides. */
  components?: LindoComponentDefaults;
  /** Theme transition style (`"crossfade"` default, `"ripple"` circular reveal, or `"instant"`). */
  transition?: LindoThemeTransitionMode;
  fontScale?: number;
  reduceMotion?: boolean;
  /** When true, also mirrors data-lindo-* attributes & override vars onto document.documentElement so portals inherit exact theme variables. */
  syncDocumentRoot?: boolean;
  className?: string;
  children: React.ReactNode;
}

export function LindoThemeProvider({
  mode = "dark",
  preset = "lindo_default",
  density = "standard",
  brandTheme = "OFFICIAL_GOLD",
  themePack = null,
  tokenOverrides = null,
  icons,
  components,
  transition = "crossfade",
  fontScale = 1.0,
  reduceMotion = false,
  syncDocumentRoot = true,
  className,
  children,
}: LindoThemeProviderProps): React.ReactElement {
  const tieredFontScales = useMemo(() => computeLindoTieredFontScales(fontScale), [fontScale]);

  const resolvedPack = useMemo<LindoThemePack | null>(() => {
    if (!themePack) return null;
    if (typeof themePack === "string") return getLindoThemePack(themePack) ?? null;
    return themePack;
  }, [themePack]);

  const basePalette = useMemo(
    () => resolveLindoPalette({ mode, preset, density, brandTheme }),
    [mode, preset, density, brandTheme]
  );

  const overrideResult = useMemo(
    () => applyLindoThemeOverrides(basePalette, mode, resolvedPack, tokenOverrides),
    [basePalette, mode, resolvedPack, tokenOverrides]
  );

  const transitionTheme = useCallback(
    (update: () => void, opts?: Omit<LindoThemeTransitionOptions, "reduceMotion">) => {
      runLindoThemeTransition(update, {
        mode: opts?.mode ?? transition,
        origin: opts?.origin,
        durationMs: opts?.durationMs,
        reduceMotion,
      });
    },
    [transition, reduceMotion]
  );

  const value = useMemo<LindoThemeContextValue>(
    () => ({
      mode,
      preset,
      density,
      brandTheme,
      themePack: resolvedPack,
      extensions: overrideResult.extensions,
      fontScale,
      tieredFontScales,
      reduceMotion,
      transitionMode: transition,
      palette: overrideResult.palette,
      components: components ?? EMPTY_COMPONENTS,
      customIcons: icons ?? EMPTY_ICONS,
      transitionTheme,
    }),
    [
      mode,
      preset,
      density,
      brandTheme,
      resolvedPack,
      overrideResult.extensions,
      overrideResult.palette,
      fontScale,
      tieredFontScales,
      reduceMotion,
      transition,
      components,
      icons,
      transitionTheme,
    ]
  );

  // Track pointer origin once so `"ripple"` reveals naturally from any clicked toggle/swatch
  useEffect(() => {
    ensureLindoPointerOriginTracker();
  }, []);

  // Trigger scoped smooth fallback transition on direct theme prop changes when not inside a View Transition
  const prevSigRef = useRef<string | null>(null);
  const themeSignature = `${mode}|${preset}|${density}|${brandTheme}|${resolvedPack?.id ?? ""}|${JSON.stringify(overrideResult.cssVars)}`;

  useEffect(() => {
    if (prevSigRef.current !== null && prevSigRef.current !== themeSignature) {
      if (!reduceMotion && transition !== "instant" && !isLindoViewTransitionRunning()) {
        triggerLindoScopedFallbackTransition(240);
      }
    }
    prevSigRef.current = themeSignature;
  }, [themeSignature, reduceMotion, transition]);

  // Mirror attributes & dynamic pack/override CSS variables onto documentElement so Portals inherit custom themes seamlessly
  const appliedDocVarKeysRef = useRef<string[]>([]);

  useEffect(() => {
    if (!syncDocumentRoot || typeof document === "undefined") return;
    const root = document.documentElement;
    root.dataset.lindoMode = mode;
    root.dataset.lindoPreset = preset;
    root.dataset.lindoDensity = density;
    root.dataset.lindoAccent = brandTheme;
    root.dataset.lindoReduceMotion = reduceMotion ? "true" : "false";
    if (resolvedPack) {
      root.dataset.lindoThemePack = resolvedPack.id;
    } else {
      delete root.dataset.lindoThemePack;
    }
    root.style.setProperty("--lindo-font-scale", String(fontScale));
    root.style.setProperty("--lindo-font-scale-reading", String(tieredFontScales.reading));
    root.style.setProperty("--lindo-font-scale-meta", String(tieredFontScales.meta));
    root.style.setProperty("--lindo-font-scale-chrome", String(tieredFontScales.chrome));

    // Clean previously applied dynamic override keys that are no longer set
    for (const prevKey of appliedDocVarKeysRef.current) {
      if (!(prevKey in overrideResult.cssVars)) {
        root.style.removeProperty(prevKey);
      }
    }
    const nextKeys = Object.keys(overrideResult.cssVars);
    for (const k of nextKeys) {
      root.style.setProperty(k, overrideResult.cssVars[k]);
    }
    appliedDocVarKeysRef.current = nextKeys;
  }, [
    syncDocumentRoot,
    mode,
    preset,
    density,
    brandTheme,
    resolvedPack,
    reduceMotion,
    fontScale,
    tieredFontScales,
    overrideResult.cssVars,
  ]);

  const inlineVars = useMemo(
    () =>
      ({
        ...overrideResult.cssVars,
        "--lindo-font-scale": String(fontScale),
        "--lindo-font-scale-reading": String(tieredFontScales.reading),
        "--lindo-font-scale-meta": String(tieredFontScales.meta),
        "--lindo-font-scale-chrome": String(tieredFontScales.chrome),
      }) as React.CSSProperties,
    [overrideResult.cssVars, fontScale, tieredFontScales]
  );

  const resolvedCustomIcons = icons ?? EMPTY_ICONS;

  return (
    <LindoThemeContext.Provider value={value}>
      <LindoCustomIconsContext.Provider value={resolvedCustomIcons}>
        <LindoThemeTransitionContext.Provider value={transitionTheme}>
          <div
            className={cn("lindo-root", className)}
            data-lindo-mode={mode}
            data-lindo-preset={preset}
            data-lindo-density={density}
            data-lindo-accent={brandTheme}
            data-lindo-theme-pack={resolvedPack?.id}
            data-lindo-reduce-motion={reduceMotion ? "true" : "false"}
            style={inlineVars}
          >
            {children}
          </div>
        </LindoThemeTransitionContext.Provider>
      </LindoCustomIconsContext.Provider>
    </LindoThemeContext.Provider>
  );
}
