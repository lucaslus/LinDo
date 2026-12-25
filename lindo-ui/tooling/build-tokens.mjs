#!/usr/bin/env node
/**
 * Lindo UI — Single Source of Truth Token Compiler
 *
 * Compiles `lindo-ui/tokens/*.json` into native, strongly-typed token modules for all 4 platforms:
 *   1. Web / Desktop (React + Tailwind v4): packages/web-react/src/tokens/{tokens.css,tokens.ts}
 *   2. Android / KMP (Jetpack Compose):     packages/compose/src/commonMain/kotlin/do_/linux/lindoui/tokens/LindoTokens.kt
 *   3. HarmonyOS NEXT (ArkUI / ArkTS):      packages/harmony-arkui/src/main/ets/tokens/LindoTokens.ets
 *   4. iOS / macOS (SwiftUI):               packages/ios-swiftui/Sources/LindoUI/Tokens/LindoTokens.swift
 *
 * Validates all token JSON inputs against their `$schema` files and genuinely resolves
 * semantic `$ref` tokens (`$accent`, `$subtleSurface`, `$surface.<key>`, `$brand.<key>`, or literals)
 * across every platform output. Zero external dependencies.
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { parseColor, toArkColor, toKotlinColor, toSwiftColor } from "./color-utils.mjs";
import { validateJsonFileWithSchema } from "./validate-schema.mjs";

export { parseColor };

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, "..");

export const BANNER =
  "GENERATED FILE — DO NOT EDIT DIRECTLY. Edit lindo-ui/tokens/*.json and run `npm run tokens:build`.";

export const SURFACE_KEYS = [
  "canvas",
  "groupedCanvas",
  "cardSurface",
  "elevatedSurface",
  "feedSurface",
  "selectedRowBg",
  "subtleSurface",
  "navBarSurface",
  "tonalPill",
  "onTonalPill",
  "inkPrimary",
  "inkBody",
  "inkSecondary",
  "inkTertiary",
  "hairline",
  "hairlineSoft",
  "codeBg",
  "hoverOverlay",
  "pressOverlay",
];

const SURFACE_KEY_SET = new Set(SURFACE_KEYS);

const BRAND_REF_MAP = Object.assign(Object.create(null), {
  accent: { css: "var(--lindo-accent)", ts: "brandTone.accent", kt: "accent", ark: "accent", swift: "accent" },
  "brand.accent": { css: "var(--lindo-accent)", ts: "brandTone.accent", kt: "accent", ark: "accent", swift: "accent" },
  chipBg: { css: "var(--lindo-active-chip-bg)", ts: "brandTone.chipBg", kt: "activeChipBg", ark: "activeChipBg", swift: "activeChipBg" },
  activeChipBg: { css: "var(--lindo-active-chip-bg)", ts: "brandTone.chipBg", kt: "activeChipBg", ark: "activeChipBg", swift: "activeChipBg" },
  "brand.chipBg": { css: "var(--lindo-active-chip-bg)", ts: "brandTone.chipBg", kt: "activeChipBg", ark: "activeChipBg", swift: "activeChipBg" },
  chipFg: { css: "var(--lindo-active-chip-fg)", ts: "brandTone.chipFg", kt: "activeChipFg", ark: "activeChipFg", swift: "activeChipFg" },
  activeChipFg: { css: "var(--lindo-active-chip-fg)", ts: "brandTone.chipFg", kt: "activeChipFg", ark: "activeChipFg", swift: "activeChipFg" },
  "brand.chipFg": { css: "var(--lindo-active-chip-fg)", ts: "brandTone.chipFg", kt: "activeChipFg", ark: "activeChipFg", swift: "activeChipFg" },
  publishBg: { css: "var(--lindo-publish-bg)", ts: "brandTone.publishBg", kt: "publishBg", ark: "publishBg", swift: "publishBg" },
  "brand.publishBg": { css: "var(--lindo-publish-bg)", ts: "brandTone.publishBg", kt: "publishBg", ark: "publishBg", swift: "publishBg" },
  publishFg: { css: "var(--lindo-publish-fg)", ts: "brandTone.publishFg", kt: "publishFg", ark: "publishFg", swift: "publishFg" },
  "brand.publishFg": { css: "var(--lindo-publish-fg)", ts: "brandTone.publishFg", kt: "publishFg", ark: "publishFg", swift: "publishFg" },
  swatch: { css: "var(--lindo-swatch)", ts: "brand.swatch", kt: "swatch", ark: "swatch", swift: "swatch" },
  "brand.swatch": { css: "var(--lindo-swatch)", ts: "brand.swatch", kt: "swatch", ark: "swatch", swift: "swatch" },
  logoDo: { css: "var(--lindo-logo-do)", ts: "brand.logoDo", kt: "logoDo", ark: "logoDo", swift: "logoDo" },
  "brand.logoDo": { css: "var(--lindo-logo-do)", ts: "brand.logoDo", kt: "logoDo", ark: "logoDo", swift: "logoDo" },
});

const SEMANTIC_COLOR_KEYS = [
  "danger",
  "dangerBg",
  "dangerBorder",
  "onDanger",
  "warning",
  "warningBg",
  "warningBorder",
  "success",
  "successBg",
  "successRail",
  "info",
  "infoBg",
  "verifyTint",
  "verifyBg",
  "unreadBadgeBg",
  "unreadBadgeFg",
  "unreadDot",
  "likeFg",
  "scrimModal",
  "scrimSheet",
  "scrimLightbox",
];

function camelToKebab(str) {
  return str.replace(/[A-Z]/g, (m) => `-${m.toLowerCase()}`);
}

/**
 * Resolves a semantic token value (either a `$ref` like `$accent`, `$subtleSurface`, `$surface.cardSurface`,
 * `$brand.publishBg`, or a literal color `#RRGGBB`/`rgba(...)`) into a target-platform expression.
 * Uses `Object.hasOwn` to eliminate prototype-chain lookup bypasses (e.g. `$constructor`, `$toString`),
 * and fails closed on unknown `$ref` identifiers or malformed color literals.
 */
export function resolveSemanticExpr(raw, target, context = "semantic") {
  if (typeof raw !== "string" || raw.trim().length === 0) {
    throw new Error(`Invalid semantic token value for ${context}: ${JSON.stringify(raw)}`);
  }
  const s = raw.trim();
  if (s.startsWith("$")) {
    const refName = s.slice(1);
    if (Object.hasOwn(BRAND_REF_MAP, refName)) {
      return BRAND_REF_MAP[refName][target];
    }
    const surfaceKey = refName.startsWith("surface.") ? refName.slice("surface.".length) : refName;
    if (SURFACE_KEY_SET.has(surfaceKey)) {
      switch (target) {
        case "css":
          return `var(--lindo-${camelToKebab(surfaceKey)})`;
        case "ts":
          return `surface.${surfaceKey}`;
        case "kt":
          return `surface.${surfaceKey}`;
        case "ark":
          return `surface.${surfaceKey}`;
        case "swift":
          return `surface.${surfaceKey}`;
        default:
          throw new Error(`Unknown target: ${target}`);
      }
    }
    throw new Error(`Unresolvable semantic $ref "${raw}" in ${context}. Valid refs: $accent, $brand.*, $<surfaceKey>, $surface.<surfaceKey>.`);
  }

  // Literal color — validate fail-closed
  parseColor(s, context);
  switch (target) {
    case "css":
      return s;
    case "ts":
      return JSON.stringify(s);
    case "kt":
      return toKotlinColor(s, context);
    case "ark":
      return toArkColor(s, context);
    case "swift":
      return toSwiftColor(s, context);
    default:
      throw new Error(`Unknown target: ${target}`);
  }
}

/* =========================================================================
 * 1. WEB / REACT + TAILWIND V4 (CSS + TypeScript)
 * ========================================================================= */
function generateWebCss(paletteTokens, semanticTokens, foundationTokens) {
  const lines = [
    `/* ${BANNER} */`,
    "",
    ":root {",
    `  --lindo-font-sans: ${foundationTokens.typography.fontFamily.desktop};`,
    `  --lindo-font-mono: ${foundationTokens.typography.fontFamily.mono};`,
    "  --lindo-font-scale: 1;",
    "  --lindo-font-scale-reading: 1;",
    "  --lindo-font-scale-meta: 1;",
    "  --lindo-font-scale-chrome: 1;",
    `  --lindo-hairline-width: ${foundationTokens.spacing.hairline}px;`,
    `  --lindo-motion-fast: ${foundationTokens.motion.fastMs}ms;`,
    `  --lindo-motion-normal: ${foundationTokens.motion.normalMs}ms;`,
    `  --lindo-motion-sheet: ${foundationTokens.motion.sheetMs}ms;`,
    `  --lindo-motion-spinner: ${foundationTokens.motion.spinnerMs}ms;`,
    `  --lindo-motion-refresh: ${foundationTokens.motion.refreshSpinMs}ms;`,
    `  --lindo-motion-skeleton: ${foundationTokens.motion.skeletonPulseMs}ms;`,
    `  --lindo-motion-brand-pulse: ${foundationTokens.motion.brandPulseMs}ms;`,
    `  --lindo-motion-comet: ${foundationTokens.motion.cometSpinMs}ms;`,
    `  --lindo-motion-wave-dot: ${foundationTokens.motion.waveDotMs}ms;`,
    `  --lindo-ease: ${foundationTokens.motion.easing};`,
    `  --lindo-hit-desktop: ${foundationTokens.hitTarget.desktopMin}px;`,
    `  --lindo-hit-mobile: ${foundationTokens.hitTarget.mobileMin}px;`,
    `  --lindo-radius-none: ${foundationTokens.radius.standard.none}px;`,
    `  --lindo-radius-xs: ${foundationTokens.radius.standard.xs}px;`,
    `  --lindo-radius-sm: ${foundationTokens.radius.standard.sm}px;`,
    `  --lindo-radius-md: ${foundationTokens.radius.standard.md}px;`,
    `  --lindo-radius-pill: ${foundationTokens.radius.standard.pill}px;`,
    `  --lindo-z-sticky: ${foundationTokens.zIndex.sticky};`,
    `  --lindo-z-floating: ${foundationTokens.zIndex.floatingBar};`,
    `  --lindo-z-popover: ${foundationTokens.zIndex.popover};`,
    `  --lindo-z-sheet: ${foundationTokens.zIndex.sheet};`,
    `  --lindo-z-modal: ${foundationTokens.zIndex.modal};`,
    `  --lindo-z-window-controls: ${foundationTokens.zIndex.windowControls};`,
    `  --lindo-z-lightbox: ${foundationTokens.zIndex.lightbox};`,
    `  --lindo-z-toast: ${foundationTokens.zIndex.toast};`,
    "  --lindo-on-dark-ink: #F8FAFC;",
    "  --lindo-on-light-ink: #111827;",
    "}",
    "",
    '[data-lindo-density="lightweight"] {',
    `  --lindo-radius-xs: ${foundationTokens.radius.lightweight.xs}px;`,
    `  --lindo-radius-sm: ${foundationTokens.radius.lightweight.sm}px;`,
    `  --lindo-radius-md: ${foundationTokens.radius.lightweight.md}px;`,
    "}",
    "",
  ];

  for (const mode of ["dark", "light"]) {
    const sem = semanticTokens[mode];
    const shadowPop =
      mode === "dark" ? foundationTokens.elevation.shadowPopoverDark : foundationTokens.elevation.shadowPopoverLight;
    const shadowMod =
      mode === "dark" ? foundationTokens.elevation.shadowModalDark : foundationTokens.elevation.shadowModalLight;

    for (const [presetKey, surf] of Object.entries(paletteTokens.surfaces.standard[mode])) {
      const sel =
        mode === "dark" && presetKey === "lindo_default"
          ? `:root, [data-lindo-mode="dark"][data-lindo-preset="lindo_default"]`
          : `[data-lindo-mode="${mode}"][data-lindo-preset="${presetKey}"]`;
      lines.push(`${sel} {`);
      lines.push(`  color-scheme: ${mode};`);
      for (const [k, v] of Object.entries(surf)) {
        parseColor(v, `palette.surfaces.standard.${mode}.${presetKey}.${k}`);
        lines.push(`  --lindo-${camelToKebab(k)}: ${v};`);
      }
      for (const semKey of SEMANTIC_COLOR_KEYS) {
        const cssVal = resolveSemanticExpr(sem[semKey], "css", `semantic.${mode}.${semKey}`);
        lines.push(`  --lindo-${camelToKebab(semKey)}: ${cssVal};`);
        if (semKey === "verifyBg") {
          lines.push(
            `  --lindo-unread-row-bg: color-mix(in srgb, var(--lindo-accent) ${Math.round(sem.unreadRowTintAlpha * 100)}%, var(--lindo-feed-surface));`
          );
        }
      }
      lines.push(`  --lindo-shadow-popover: ${shadowPop};`);
      lines.push(`  --lindo-shadow-modal: ${shadowMod};`);
      lines.push("}", "");
    }

    const lw = paletteTokens.surfaces.lightweight[mode];
    lines.push(`[data-lindo-mode="${mode}"][data-lindo-density="lightweight"] {`);
    for (const [k, v] of Object.entries(lw)) {
      parseColor(v, `palette.surfaces.lightweight.${mode}.${k}`);
      lines.push(`  --lindo-${camelToKebab(k)}: ${v};`);
    }
    lines.push("}", "");
  }

  for (const theme of paletteTokens.brandThemes) {
    parseColor(theme.swatch, `brandThemes.${theme.key}.swatch`);
    parseColor(theme.logoDo, `brandThemes.${theme.key}.logoDo`);
    for (const mode of ["dark", "light"]) {
      const t = theme[mode];
      for (const field of ["accent", "chipBg", "chipFg", "publishBg", "publishFg"]) {
        parseColor(t[field], `brandThemes.${theme.key}.${mode}.${field}`);
      }
      const isDefault = mode === "dark" && theme.key === "OFFICIAL_GOLD";
      const sel = isDefault
        ? `:root, [data-lindo-mode="dark"][data-lindo-accent="OFFICIAL_GOLD"]`
        : `[data-lindo-mode="${mode}"][data-lindo-accent="${theme.key}"]`;
      lines.push(`${sel} {`);
      lines.push(`  --lindo-accent: ${t.accent};`);
      lines.push(`  --lindo-swatch: ${theme.swatch};`);
      lines.push(`  --lindo-logo-do: ${theme.logoDo};`);
      lines.push(`  --lindo-active-chip-bg: ${t.chipBg};`);
      lines.push(`  --lindo-active-chip-fg: ${t.chipFg};`);
      lines.push(`  --lindo-publish-bg: ${t.publishBg};`);
      lines.push(`  --lindo-publish-fg: ${t.publishFg};`);
      // Note: Redline #4 (Verify-Never-Red) is guaranteed at SSOT source by binding
      // semantic.*.verifyTint to fixed non-red amber/gold tokens instead of $accent.
      lines.push("}", "");
    }
  }

  return lines.join("\n");
}

function generateWebTs(paletteTokens, semanticTokens, foundationTokens) {
  function emitSemanticAssignments(mode) {
    const sem = semanticTokens[mode];
    const parts = SEMANTIC_COLOR_KEYS.map(
      (k) => `    ${k}: ${resolveSemanticExpr(sem[k], "ts", `semantic.${mode}.${k}`)},`
    );
    parts.push(`    unreadRowTintAlpha: ${sem.unreadRowTintAlpha},`);
    return parts.join("\n");
  }

  return `// ${BANNER}

export type LindoColorMode = "light" | "dark";
export type LindoDensityMode = "standard" | "lightweight";
export type LindoColorPresetKey = ${paletteTokens.colorSchemePresets.map((p) => `"${p.key}"`).join(" | ")};
export type LindoBrandThemeKey = ${paletteTokens.brandThemes.map((b) => `"${b.key}"`).join(" | ")};
export type LindoFontScaleKey = ${foundationTokens.typography.fontScalePresets.map((f) => `"${f.key}"`).join(" | ")};

export interface LindoBrandThemeSpec {
  readonly key: LindoBrandThemeKey;
  readonly label: string;
  readonly swatch: string;
  readonly logoDo: string;
  readonly tabIndicator: string;
  readonly light: {
    readonly accent: string;
    readonly chipBg: string;
    readonly chipFg: string;
    readonly publishBg: string;
    readonly publishFg: string;
  };
  readonly dark: {
    readonly accent: string;
    readonly chipBg: string;
    readonly chipFg: string;
    readonly publishBg: string;
    readonly publishFg: string;
  };
}

export interface LindoSurfaceTokens {
  readonly canvas: string;
  readonly groupedCanvas: string;
  readonly cardSurface: string;
  readonly elevatedSurface: string;
  readonly feedSurface: string;
  readonly selectedRowBg: string;
  readonly subtleSurface: string;
  readonly navBarSurface: string;
  readonly tonalPill: string;
  readonly onTonalPill: string;
  readonly inkPrimary: string;
  readonly inkBody: string;
  readonly inkSecondary: string;
  readonly inkTertiary: string;
  readonly hairline: string;
  readonly hairlineSoft: string;
  readonly codeBg: string;
  readonly hoverOverlay: string;
  readonly pressOverlay: string;
}

export interface LindoSemanticTokens {
  readonly danger: string;
  readonly dangerBg: string;
  readonly dangerBorder: string;
  readonly onDanger: string;
  readonly warning: string;
  readonly warningBg: string;
  readonly warningBorder: string;
  readonly success: string;
  readonly successBg: string;
  readonly successRail: string;
  readonly info: string;
  readonly infoBg: string;
  readonly verifyTint: string;
  readonly verifyBg: string;
  readonly unreadRowTintAlpha: number;
  readonly unreadBadgeBg: string;
  readonly unreadBadgeFg: string;
  readonly unreadDot: string;
  readonly likeFg: string;
  readonly scrimModal: string;
  readonly scrimSheet: string;
  readonly scrimLightbox: string;
}

export interface LindoRadiusTokens {
  readonly none: number;
  readonly xs: number;
  readonly sm: number;
  readonly md: number;
  readonly pill: number;
}

export interface LindoTieredFontScales {
  readonly reading: number;
  readonly meta: number;
  readonly chrome: number;
}

export interface LindoResolvedPalette extends LindoSurfaceTokens, LindoSemanticTokens {
  readonly mode: LindoColorMode;
  readonly preset: LindoColorPresetKey;
  readonly density: LindoDensityMode;
  readonly brandTheme: LindoBrandThemeKey;
  readonly swatch: string;
  readonly logoDo: string;
  readonly accent: string;
  readonly activeChipBg: string;
  readonly activeChipFg: string;
  readonly publishBg: string;
  readonly publishFg: string;
  readonly radius: LindoRadiusTokens;
}

export const LINDO_BRAND_THEMES: readonly LindoBrandThemeSpec[] = ${JSON.stringify(paletteTokens.brandThemes, null, 2)} as const;

export const LINDO_COLOR_PRESETS = ${JSON.stringify(paletteTokens.colorSchemePresets, null, 2)} as const;

export const LINDO_SURFACES = ${JSON.stringify(paletteTokens.surfaces, null, 2)} as const;

export const LINDO_SEMANTIC = ${JSON.stringify({ light: semanticTokens.light, dark: semanticTokens.dark }, null, 2)} as const;

export const LINDO_RADIUS = ${JSON.stringify(foundationTokens.radius, null, 2)} as const;

export const LINDO_TYPOGRAPHY = ${JSON.stringify(foundationTokens.typography, null, 2)} as const;

export const LINDO_SPACING = ${JSON.stringify(foundationTokens.spacing, null, 2)} as const;

export const LINDO_HIT_TARGET = ${JSON.stringify(foundationTokens.hitTarget, null, 2)} as const;

export const LINDO_LAYOUT_WIDTH = ${JSON.stringify(foundationTokens.layoutWidth, null, 2)} as const;

export const LINDO_MOTION = ${JSON.stringify(foundationTokens.motion, null, 2)} as const;

export const LINDO_Z_INDEX = ${JSON.stringify(foundationTokens.zIndex, null, 2)} as const;

/** Dedicated high-contrast foreground tokens for fixed dark/light media scrims & bright swatches (decoupled from semantic.onDanger). */
export const LINDO_ON_DARK_INK = "#F8FAFC" as const;
export const LINDO_ON_LIGHT_INK = "#111827" as const;

export function computeLindoTieredFontScales(rawScale: number): LindoTieredFontScales {
  const clamp = (v: number, min: number, max: number) => Math.min(max, Math.max(min, v));
  const round3 = (v: number) => Math.round(v * 1000) / 1000;
  const reading = clamp(Number.isFinite(rawScale) && rawScale > 0 ? rawScale : 1.0, ${foundationTokens.typography.tieredScaling.readingClamp[0]}, ${foundationTokens.typography.tieredScaling.readingClamp[1]});
  const delta = reading - 1.0;
  return {
    reading: round3(reading),
    meta: round3(clamp(1.0 + delta * ${foundationTokens.typography.tieredScaling.metaFactor}, ${foundationTokens.typography.tieredScaling.metaClamp[0]}, ${foundationTokens.typography.tieredScaling.metaClamp[1]})),
    chrome: round3(clamp(1.0 + delta * ${foundationTokens.typography.tieredScaling.chromeFactor}, ${foundationTokens.typography.tieredScaling.chromeClamp[0]}, ${foundationTokens.typography.tieredScaling.chromeClamp[1]})),
  };
}

/** Resolves any semantic token value (including \`$accent\`, \`$subtleSurface\`, \`$surface.*\`, \`$brand.*\`) against runtime surfaces & brand tones. */
export function resolveLindoSemanticTokens(
  mode: LindoColorMode,
  surface: LindoSurfaceTokens,
  brand: {
    readonly swatch: string;
    readonly logoDo: string;
    readonly accent: string;
    readonly chipBg: string;
    readonly chipFg: string;
    readonly publishBg: string;
    readonly publishFg: string;
  }
): LindoSemanticTokens {
  void surface;
  const brandTone = brand;
  if (mode === "dark") {
    return {
${emitSemanticAssignments("dark")}
    };
  }
  return {
${emitSemanticAssignments("light")}
  };
}

export function resolveLindoPalette(options: {
  mode?: LindoColorMode;
  preset?: LindoColorPresetKey;
  density?: LindoDensityMode;
  brandTheme?: LindoBrandThemeKey;
} = {}): LindoResolvedPalette {
  const mode: LindoColorMode = options.mode ?? "dark";
  const preset: LindoColorPresetKey = options.preset ?? "lindo_default";
  const density: LindoDensityMode = options.density ?? "standard";
  const brandTheme: LindoBrandThemeKey = options.brandTheme ?? "OFFICIAL_GOLD";

  const surface: LindoSurfaceTokens =
    density === "lightweight"
      ? LINDO_SURFACES.lightweight[mode]
      : LINDO_SURFACES.standard[mode][preset];
  const brand = LINDO_BRAND_THEMES.find((b) => b.key === brandTheme) ?? LINDO_BRAND_THEMES[1];
  const brandTone = brand[mode];
  const resolvedSem = resolveLindoSemanticTokens(mode, surface, {
    swatch: brand.swatch,
    logoDo: brand.logoDo,
    accent: brandTone.accent,
    chipBg: brandTone.chipBg,
    chipFg: brandTone.chipFg,
    publishBg: brandTone.publishBg,
    publishFg: brandTone.publishFg,
  });

  return {
    ...surface,
    ...resolvedSem,
    mode,
    preset,
    density,
    brandTheme: brand.key,
    swatch: brand.swatch,
    logoDo: brand.logoDo,
    accent: brandTone.accent,
    activeChipBg: brandTone.chipBg,
    activeChipFg: brandTone.chipFg,
    publishBg: brandTone.publishBg,
    publishFg: brandTone.publishFg,
    radius: LINDO_RADIUS[density],
  };
}
`;
}

/* =========================================================================
 * 2. ANDROID / KMP (JETPACK COMPOSE — Kotlin)
 * ========================================================================= */
function generateKotlinTokens(paletteTokens, semanticTokens, foundationTokens) {
  const brandEntries = paletteTokens.brandThemes
    .map(
      (b) => `    ${b.key}(
        label = "${b.label}",
        swatch = ${toKotlinColor(b.swatch, `brandThemes.${b.key}.swatch`)},
        logoDo = ${toKotlinColor(b.logoDo, `brandThemes.${b.key}.logoDo`)},
        lightAccent = ${toKotlinColor(b.light.accent, `brandThemes.${b.key}.light.accent`)},
        lightChipBg = ${toKotlinColor(b.light.chipBg, `brandThemes.${b.key}.light.chipBg`)},
        lightChipFg = ${toKotlinColor(b.light.chipFg, `brandThemes.${b.key}.light.chipFg`)},
        lightPublishBg = ${toKotlinColor(b.light.publishBg, `brandThemes.${b.key}.light.publishBg`)},
        lightPublishFg = ${toKotlinColor(b.light.publishFg, `brandThemes.${b.key}.light.publishFg`)},
        darkAccent = ${toKotlinColor(b.dark.accent, `brandThemes.${b.key}.dark.accent`)},
        darkChipBg = ${toKotlinColor(b.dark.chipBg, `brandThemes.${b.key}.dark.chipBg`)},
        darkChipFg = ${toKotlinColor(b.dark.chipFg, `brandThemes.${b.key}.dark.chipFg`)},
        darkPublishBg = ${toKotlinColor(b.dark.publishBg, `brandThemes.${b.key}.dark.publishBg`)},
        darkPublishFg = ${toKotlinColor(b.dark.publishFg, `brandThemes.${b.key}.dark.publishFg`)},
    )`
    )
    .join(",\n");

  const presetEntries = paletteTokens.colorSchemePresets
    .map((p) => `    ${p.key.toUpperCase()}(key = "${p.key}", label = "${p.label}")`)
    .join(",\n");

  const fontPresetEntries = foundationTokens.typography.fontScalePresets
    .map((f) => `    ${f.key}(label = "${f.label}", scale = ${f.scale}f)`)
    .join(",\n");

  function emitSurfaceBlock(surf, ctx) {
    return SURFACE_KEYS.map((k) => `        ${k} = ${toKotlinColor(surf[k], `${ctx}.${k}`)},`).join("\n");
  }

  function emitSemanticArgs(mode) {
    const sem = semanticTokens[mode];
    const lines = SEMANTIC_COLOR_KEYS.map(
      (k) => `            ${k} = ${resolveSemanticExpr(sem[k], "kt", `semantic.${mode}.${k}`)},`
    );
    lines.push(`            unreadRowTintAlpha = ${sem.unreadRowTintAlpha}f,`);
    return lines.join("\n");
  }

  const rStd = foundationTokens.radius.standard;
  const rLw = foundationTokens.radius.lightweight;
  const sp = foundationTokens.spacing;
  const ht = foundationTokens.hitTarget;
  const lw = foundationTokens.layoutWidth;
  const mo = foundationTokens.motion;
  const ts = foundationTokens.typography.tieredScaling;

  return `// ${BANNER}
package do_.linux.lindoui.tokens

import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Immutable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

enum class LindoBrandTheme(
    val label: String,
    val swatch: Color,
    val logoDo: Color,
    val lightAccent: Color,
    val lightChipBg: Color,
    val lightChipFg: Color,
    val lightPublishBg: Color,
    val lightPublishFg: Color,
    val darkAccent: Color,
    val darkChipBg: Color,
    val darkChipFg: Color,
    val darkPublishBg: Color,
    val darkPublishFg: Color,
) {
${brandEntries};
}

enum class LindoColorPreset(val key: String, val label: String) {
${presetEntries};
}

enum class LindoFontScalePreset(val label: String, val scale: Float) {
${fontPresetEntries};
}

@Immutable
data class LindoTieredFontScales(
    val reading: Float,
    val meta: Float,
    val chrome: Float,
)

fun computeLindoTieredFontScales(rawScale: Float): LindoTieredFontScales {
    val safe = if (rawScale.isFinite() && rawScale > 0f) rawScale else 1.0f
    val reading = safe.coerceIn(${ts.readingClamp[0]}f, ${ts.readingClamp[1]}f)
    val delta = reading - 1.0f
    return LindoTieredFontScales(
        reading = reading,
        meta = (1.0f + delta * ${ts.metaFactor}f).coerceIn(${ts.metaClamp[0]}f, ${ts.metaClamp[1]}f),
        chrome = (1.0f + delta * ${ts.chromeFactor}f).coerceIn(${ts.chromeClamp[0]}f, ${ts.chromeClamp[1]}f),
    )
}

enum class LindoRadiusToken { NONE, XS, SM, MD, PILL }

@Immutable
data class LindoRadiusValues(
    val none: Dp,
    val xs: Dp,
    val sm: Dp,
    val md: Dp,
    val pill: Dp,
)

@Immutable
data class LindoSurfacePalette(
    val canvas: Color,
    val groupedCanvas: Color,
    val cardSurface: Color,
    val elevatedSurface: Color,
    val feedSurface: Color,
    val selectedRowBg: Color,
    val subtleSurface: Color,
    val navBarSurface: Color,
    val tonalPill: Color,
    val onTonalPill: Color,
    val inkPrimary: Color,
    val inkBody: Color,
    val inkSecondary: Color,
    val inkTertiary: Color,
    val hairline: Color,
    val hairlineSoft: Color,
    val codeBg: Color,
    val hoverOverlay: Color,
    val pressOverlay: Color,
)

@Immutable
data class LindoSemanticPalette(
    val danger: Color,
    val dangerBg: Color,
    val dangerBorder: Color,
    val onDanger: Color,
    val warning: Color,
    val warningBg: Color,
    val warningBorder: Color,
    val success: Color,
    val successBg: Color,
    val successRail: Color,
    val info: Color,
    val infoBg: Color,
    val verifyTint: Color,
    val verifyBg: Color,
    val unreadRowTintAlpha: Float,
    val unreadBadgeBg: Color,
    val unreadBadgeFg: Color,
    val unreadDot: Color,
    val likeFg: Color,
    val scrimModal: Color,
    val scrimSheet: Color,
    val scrimLightbox: Color,
)

@Immutable
data class LindoPalette(
    val isDark: Boolean,
    val isLightweight: Boolean,
    val preset: LindoColorPreset,
    val brandTheme: LindoBrandTheme,
    val surface: LindoSurfacePalette,
    val semantic: LindoSemanticPalette,
    val accent: Color,
    val activeChipBg: Color,
    val activeChipFg: Color,
    val publishBg: Color,
    val publishFg: Color,
    val radius: LindoRadiusValues,
    val swatch: Color = brandTheme.swatch,
    val logoDo: Color = brandTheme.logoDo,
) {
    /** Resolved from semantic.tokens.json ($ref-aware; verifyTint is fixed non-red amber/gold). */
    val verifyTint: Color get() = semantic.verifyTint
    val verifyBg: Color get() = semantic.verifyBg
    val unreadBadgeBg: Color get() = semantic.unreadBadgeBg

    fun shape(token: LindoRadiusToken): Shape = when (token) {
        LindoRadiusToken.NONE -> RectangleShape
        LindoRadiusToken.XS -> if (radius.xs == 0.dp) RectangleShape else RoundedCornerShape(radius.xs)
        LindoRadiusToken.SM -> if (radius.sm == 0.dp) RectangleShape else RoundedCornerShape(radius.sm)
        LindoRadiusToken.MD -> if (radius.md == 0.dp) RectangleShape else RoundedCornerShape(radius.md)
        LindoRadiusToken.PILL -> RoundedCornerShape(percent = 50)
    }
}

object LindoTokens {
    val StandardRadius = LindoRadiusValues(${rStd.none}.dp, ${rStd.xs}.dp, ${rStd.sm}.dp, ${rStd.md}.dp, ${rStd.pill}.dp)
    val LightweightRadius = LindoRadiusValues(${rLw.none}.dp, ${rLw.xs}.dp, ${rLw.sm}.dp, ${rLw.md}.dp, ${rLw.pill}.dp)

    val SpacingXs = ${sp.xs}.dp
    val SpacingSm = ${sp.sm}.dp
    val SpacingMd = ${sp.md}.dp
    val SpacingLg = ${sp.lg}.dp
    val SpacingXl = ${sp.xl}.dp
    val SpacingXxl = ${sp.xxl}.dp
    val HairlineWidth = ${sp.hairline}.dp
    val PageHorizontalPadding = ${sp.pageHorizontal}.dp
    val SettingRowMinHeight = ${sp.settingRowMinHeight}.dp

    val MobileMinHitTarget = ${ht.mobileMin}.dp
    val MobilePreferredHitTarget = ${ht.mobilePreferred}.dp

    val ModalCompactMaxWidth = ${lw.modalCompact}.dp
    val ModalStandardMaxWidth = ${lw.modalStandard}.dp
    val ModalSearchMaxWidth = ${lw.modalSearch}.dp
    val SettingsMaxWidth = ${lw.settingsAndForm}.dp
    val DiscoverMaxWidth = ${lw.discoverAndMessages}.dp
    val TopicReaderMaxWidth = ${lw.topicReader}.dp

    const val MotionFastMs = ${mo.fastMs}
    const val MotionNormalMs = ${mo.normalMs}
    const val MotionSheetMs = ${mo.sheetMs}
    const val MotionSpinnerMs = ${mo.spinnerMs}
    const val MotionRefreshSpinMs = ${mo.refreshSpinMs}
    const val MotionSkeletonPulseMs = ${mo.skeletonPulseMs}
    const val MotionBrandPulseMs = ${mo.brandPulseMs}
    const val MotionCometSpinMs = ${mo.cometSpinMs}
    const val MotionWaveDotMs = ${mo.waveDotMs}

    val DisplaySize = ${foundationTokens.typography.roles.display.size}.sp
    val TitleSize = ${foundationTokens.typography.roles.title.size}.sp
    val HeadingSize = ${foundationTokens.typography.roles.heading.size}.sp
    val BodySize = ${foundationTokens.typography.roles.body.size}.sp
    val SubSize = ${foundationTokens.typography.roles.sub.size}.sp
    val MetaSize = ${foundationTokens.typography.roles.meta.size}.sp
    val CaptionSize = ${foundationTokens.typography.roles.caption.size}.sp

    /** Dedicated high-contrast foreground tokens for fixed dark/light media scrims & bright swatches (decoupled from semantic.onDanger). */
    val OnDarkInk = Color(0xFFF8FAFC)
    val OnLightInk = Color(0xFF111827)

    private val StandardLightDefault = LindoSurfacePalette(
${emitSurfaceBlock(paletteTokens.surfaces.standard.light.lindo_default, "surfaces.standard.light.lindo_default")}
    )
    private val StandardLightWeb = LindoSurfacePalette(
${emitSurfaceBlock(paletteTokens.surfaces.standard.light.linuxdo_web, "surfaces.standard.light.linuxdo_web")}
    )
    private val StandardLightCharcoal = LindoSurfacePalette(
${emitSurfaceBlock(paletteTokens.surfaces.standard.light.soft_charcoal, "surfaces.standard.light.soft_charcoal")}
    )
    private val StandardDarkDefault = LindoSurfacePalette(
${emitSurfaceBlock(paletteTokens.surfaces.standard.dark.lindo_default, "surfaces.standard.dark.lindo_default")}
    )
    private val StandardDarkWeb = LindoSurfacePalette(
${emitSurfaceBlock(paletteTokens.surfaces.standard.dark.linuxdo_web, "surfaces.standard.dark.linuxdo_web")}
    )
    private val StandardDarkCharcoal = LindoSurfacePalette(
${emitSurfaceBlock(paletteTokens.surfaces.standard.dark.soft_charcoal, "surfaces.standard.dark.soft_charcoal")}
    )
    private val LightweightLight = LindoSurfacePalette(
${emitSurfaceBlock(paletteTokens.surfaces.lightweight.light, "surfaces.lightweight.light")}
    )
    private val LightweightDark = LindoSurfacePalette(
${emitSurfaceBlock(paletteTokens.surfaces.lightweight.dark, "surfaces.lightweight.dark")}
    )

    @Suppress("UNUSED_PARAMETER")
    fun resolveSemantic(
        isDark: Boolean,
        surface: LindoSurfacePalette,
        accent: Color,
        activeChipBg: Color,
        activeChipFg: Color,
        publishBg: Color,
        publishFg: Color,
        swatch: Color,
        logoDo: Color,
    ): LindoSemanticPalette = if (isDark) {
        LindoSemanticPalette(
${emitSemanticArgs("dark")}
        )
    } else {
        LindoSemanticPalette(
${emitSemanticArgs("light")}
        )
    }

    fun resolvePalette(
        isDark: Boolean,
        preset: LindoColorPreset = LindoColorPreset.LINDO_DEFAULT,
        brandTheme: LindoBrandTheme = LindoBrandTheme.OFFICIAL_GOLD,
        isLightweight: Boolean = false,
    ): LindoPalette {
        val surface = when {
            isLightweight && isDark -> LightweightDark
            isLightweight -> LightweightLight
            isDark -> when (preset) {
                LindoColorPreset.LINDO_DEFAULT -> StandardDarkDefault
                LindoColorPreset.LINUXDO_WEB -> StandardDarkWeb
                LindoColorPreset.SOFT_CHARCOAL -> StandardDarkCharcoal
            }
            else -> when (preset) {
                LindoColorPreset.LINDO_DEFAULT -> StandardLightDefault
                LindoColorPreset.LINUXDO_WEB -> StandardLightWeb
                LindoColorPreset.SOFT_CHARCOAL -> StandardLightCharcoal
            }
        }
        val accent = if (isDark) brandTheme.darkAccent else brandTheme.lightAccent
        val activeChipBg = if (isDark) brandTheme.darkChipBg else brandTheme.lightChipBg
        val activeChipFg = if (isDark) brandTheme.darkChipFg else brandTheme.lightChipFg
        val publishBg = if (isDark) brandTheme.darkPublishBg else brandTheme.lightPublishBg
        val publishFg = if (isDark) brandTheme.darkPublishFg else brandTheme.lightPublishFg
        val semantic = resolveSemantic(
            isDark = isDark,
            surface = surface,
            accent = accent,
            activeChipBg = activeChipBg,
            activeChipFg = activeChipFg,
            publishBg = publishBg,
            publishFg = publishFg,
            swatch = brandTheme.swatch,
            logoDo = brandTheme.logoDo,
        )
        return LindoPalette(
            isDark = isDark,
            isLightweight = isLightweight,
            preset = preset,
            brandTheme = brandTheme,
            surface = surface,
            semantic = semantic,
            accent = accent,
            activeChipBg = activeChipBg,
            activeChipFg = activeChipFg,
            publishBg = publishBg,
            publishFg = publishFg,
            radius = if (isLightweight) LightweightRadius else StandardRadius,
            swatch = brandTheme.swatch,
            logoDo = brandTheme.logoDo,
        )
    }
}
`;
}

/* =========================================================================
 * 3. HARMONYOS NEXT (ARKUI / ARKTS — Strict Typing)
 * ========================================================================= */
function generateArkTsTokens(paletteTokens, semanticTokens, foundationTokens) {
  const brandSpecs = paletteTokens.brandThemes
    .map(
      (b) =>
        `  new LindoBrandThemeSpec('${b.key}', '${b.label}', ${toArkColor(b.swatch, `brandThemes.${b.key}.swatch`)}, ${toArkColor(b.logoDo, `brandThemes.${b.key}.logoDo`)}, ${toArkColor(b.light.accent, `brandThemes.${b.key}.light.accent`)}, ${toArkColor(b.light.chipBg, `brandThemes.${b.key}.light.chipBg`)}, ${toArkColor(b.light.chipFg, `brandThemes.${b.key}.light.chipFg`)}, ${toArkColor(b.light.publishBg, `brandThemes.${b.key}.light.publishBg`)}, ${toArkColor(b.light.publishFg, `brandThemes.${b.key}.light.publishFg`)}, ${toArkColor(b.dark.accent, `brandThemes.${b.key}.dark.accent`)}, ${toArkColor(b.dark.chipBg, `brandThemes.${b.key}.dark.chipBg`)}, ${toArkColor(b.dark.chipFg, `brandThemes.${b.key}.dark.chipFg`)}, ${toArkColor(b.dark.publishBg, `brandThemes.${b.key}.dark.publishBg`)}, ${toArkColor(b.dark.publishFg, `brandThemes.${b.key}.dark.publishFg`)})`
    )
    .join(",\n");

  function emitArkSurface(name, surf, ctx) {
    const args = SURFACE_KEYS.map((k) => toArkColor(surf[k], `${ctx}.${k}`)).join(", ");
    return `const ${name}: LindoSurfacePalette = new LindoSurfacePalette(${args});`;
  }

  function emitArkSemanticNew(mode) {
    const sem = semanticTokens[mode];
    const args = [
      resolveSemanticExpr(sem.danger, "ark", `semantic.${mode}.danger`),
      resolveSemanticExpr(sem.dangerBg, "ark", `semantic.${mode}.dangerBg`),
      resolveSemanticExpr(sem.dangerBorder, "ark", `semantic.${mode}.dangerBorder`),
      resolveSemanticExpr(sem.onDanger, "ark", `semantic.${mode}.onDanger`),
      resolveSemanticExpr(sem.warning, "ark", `semantic.${mode}.warning`),
      resolveSemanticExpr(sem.warningBg, "ark", `semantic.${mode}.warningBg`),
      resolveSemanticExpr(sem.warningBorder, "ark", `semantic.${mode}.warningBorder`),
      resolveSemanticExpr(sem.success, "ark", `semantic.${mode}.success`),
      resolveSemanticExpr(sem.successBg, "ark", `semantic.${mode}.successBg`),
      resolveSemanticExpr(sem.successRail, "ark", `semantic.${mode}.successRail`),
      resolveSemanticExpr(sem.info, "ark", `semantic.${mode}.info`),
      resolveSemanticExpr(sem.infoBg, "ark", `semantic.${mode}.infoBg`),
      resolveSemanticExpr(sem.verifyTint, "ark", `semantic.${mode}.verifyTint`),
      resolveSemanticExpr(sem.verifyBg, "ark", `semantic.${mode}.verifyBg`),
      `${sem.unreadRowTintAlpha}`,
      resolveSemanticExpr(sem.unreadBadgeBg, "ark", `semantic.${mode}.unreadBadgeBg`),
      resolveSemanticExpr(sem.unreadBadgeFg, "ark", `semantic.${mode}.unreadBadgeFg`),
      resolveSemanticExpr(sem.unreadDot, "ark", `semantic.${mode}.unreadDot`),
      resolveSemanticExpr(sem.likeFg, "ark", `semantic.${mode}.likeFg`),
      resolveSemanticExpr(sem.scrimModal, "ark", `semantic.${mode}.scrimModal`),
      resolveSemanticExpr(sem.scrimSheet, "ark", `semantic.${mode}.scrimSheet`),
      resolveSemanticExpr(sem.scrimLightbox, "ark", `semantic.${mode}.scrimLightbox`),
    ].join(", ");
    return `new LindoSemanticPalette(${args})`;
  }

  const rStd = foundationTokens.radius.standard;
  const rLw = foundationTokens.radius.lightweight;
  const sp = foundationTokens.spacing;
  const ht = foundationTokens.hitTarget;
  const lw = foundationTokens.layoutWidth;
  const mo = foundationTokens.motion;
  const ts = foundationTokens.typography.tieredScaling;

  return `// ${BANNER}

export type LindoBrandThemeKey = ${paletteTokens.brandThemes.map((b) => `'${b.key}'`).join(" | ")};
export type LindoColorPresetKey = ${paletteTokens.colorSchemePresets.map((p) => `'${p.key}'`).join(" | ")};

export class LindoBrandThemeSpec {
  readonly key: LindoBrandThemeKey;
  readonly label: string;
  readonly swatch: string;
  readonly logoDo: string;
  readonly lightAccent: string;
  readonly lightChipBg: string;
  readonly lightChipFg: string;
  readonly lightPublishBg: string;
  readonly lightPublishFg: string;
  readonly darkAccent: string;
  readonly darkChipBg: string;
  readonly darkChipFg: string;
  readonly darkPublishBg: string;
  readonly darkPublishFg: string;

  constructor(
    key: LindoBrandThemeKey, label: string, swatch: string, logoDo: string,
    lightAccent: string, lightChipBg: string, lightChipFg: string, lightPublishBg: string, lightPublishFg: string,
    darkAccent: string, darkChipBg: string, darkChipFg: string, darkPublishBg: string, darkPublishFg: string
  ) {
    this.key = key;
    this.label = label;
    this.swatch = swatch;
    this.logoDo = logoDo;
    this.lightAccent = lightAccent;
    this.lightChipBg = lightChipBg;
    this.lightChipFg = lightChipFg;
    this.lightPublishBg = lightPublishBg;
    this.lightPublishFg = lightPublishFg;
    this.darkAccent = darkAccent;
    this.darkChipBg = darkChipBg;
    this.darkChipFg = darkChipFg;
    this.darkPublishBg = darkPublishBg;
    this.darkPublishFg = darkPublishFg;
  }
}

export const LINDO_BRAND_THEMES: LindoBrandThemeSpec[] = [
${brandSpecs}
];

export const LINDO_FONT_SCALE_PRESETS: number[] = [${foundationTokens.typography.fontScalePresets.map((f) => f.scale).join(", ")}];
export const LINDO_FONT_SCALE_LABELS: string[] = [${foundationTokens.typography.fontScalePresets.map((f) => `'${f.label}'`).join(", ")}];

export class LindoTieredFontScales {
  readonly reading: number;
  readonly meta: number;
  readonly chrome: number;

  constructor(reading: number, meta: number, chrome: number) {
    this.reading = reading;
    this.meta = meta;
    this.chrome = chrome;
  }
}

export function computeLindoTieredFontScales(rawScale: number): LindoTieredFontScales {
  const safe: number = Number.isFinite(rawScale) && rawScale > 0 ? rawScale : 1.0;
  const reading: number = Math.min(${ts.readingClamp[1]}, Math.max(${ts.readingClamp[0]}, safe));
  const delta: number = reading - 1.0;
  const meta: number = Math.min(${ts.metaClamp[1]}, Math.max(${ts.metaClamp[0]}, 1.0 + delta * ${ts.metaFactor}));
  const chrome: number = Math.min(${ts.chromeClamp[1]}, Math.max(${ts.chromeClamp[0]}, 1.0 + delta * ${ts.chromeFactor}));
  return new LindoTieredFontScales(reading, meta, chrome);
}

export class LindoRadiusTokens {
  readonly none: number;
  readonly xs: number;
  readonly sm: number;
  readonly md: number;
  readonly pill: number;

  constructor(none: number, xs: number, sm: number, md: number, pill: number) {
    this.none = none;
    this.xs = xs;
    this.sm = sm;
    this.md = md;
    this.pill = pill;
  }
}

export const LINDO_RADIUS_STANDARD: LindoRadiusTokens = new LindoRadiusTokens(${rStd.none}, ${rStd.xs}, ${rStd.sm}, ${rStd.md}, ${rStd.pill});
export const LINDO_RADIUS_LIGHTWEIGHT: LindoRadiusTokens = new LindoRadiusTokens(${rLw.none}, ${rLw.xs}, ${rLw.sm}, ${rLw.md}, ${rLw.pill});

export class LindoSurfacePalette {
  readonly canvas: string;
  readonly groupedCanvas: string;
  readonly cardSurface: string;
  readonly elevatedSurface: string;
  readonly feedSurface: string;
  readonly selectedRowBg: string;
  readonly subtleSurface: string;
  readonly navBarSurface: string;
  readonly tonalPill: string;
  readonly onTonalPill: string;
  readonly inkPrimary: string;
  readonly inkBody: string;
  readonly inkSecondary: string;
  readonly inkTertiary: string;
  readonly hairline: string;
  readonly hairlineSoft: string;
  readonly codeBg: string;
  readonly hoverOverlay: string;
  readonly pressOverlay: string;

  constructor(
    canvas: string, groupedCanvas: string, cardSurface: string, elevatedSurface: string,
    feedSurface: string, selectedRowBg: string, subtleSurface: string, navBarSurface: string,
    tonalPill: string, onTonalPill: string, inkPrimary: string, inkBody: string,
    inkSecondary: string, inkTertiary: string, hairline: string, hairlineSoft: string,
    codeBg: string, hoverOverlay: string, pressOverlay: string
  ) {
    this.canvas = canvas;
    this.groupedCanvas = groupedCanvas;
    this.cardSurface = cardSurface;
    this.elevatedSurface = elevatedSurface;
    this.feedSurface = feedSurface;
    this.selectedRowBg = selectedRowBg;
    this.subtleSurface = subtleSurface;
    this.navBarSurface = navBarSurface;
    this.tonalPill = tonalPill;
    this.onTonalPill = onTonalPill;
    this.inkPrimary = inkPrimary;
    this.inkBody = inkBody;
    this.inkSecondary = inkSecondary;
    this.inkTertiary = inkTertiary;
    this.hairline = hairline;
    this.hairlineSoft = hairlineSoft;
    this.codeBg = codeBg;
    this.hoverOverlay = hoverOverlay;
    this.pressOverlay = pressOverlay;
  }
}

export class LindoSemanticPalette {
  readonly danger: string;
  readonly dangerBg: string;
  readonly dangerBorder: string;
  readonly onDanger: string;
  readonly warning: string;
  readonly warningBg: string;
  readonly warningBorder: string;
  readonly success: string;
  readonly successBg: string;
  readonly successRail: string;
  readonly info: string;
  readonly infoBg: string;
  readonly verifyTint: string;
  readonly verifyBg: string;
  readonly unreadRowTintAlpha: number;
  readonly unreadBadgeBg: string;
  readonly unreadBadgeFg: string;
  readonly unreadDot: string;
  readonly likeFg: string;
  readonly scrimModal: string;
  readonly scrimSheet: string;
  readonly scrimLightbox: string;

  constructor(
    danger: string, dangerBg: string, dangerBorder: string, onDanger: string,
    warning: string, warningBg: string, warningBorder: string,
    success: string, successBg: string, successRail: string,
    info: string, infoBg: string, verifyTint: string, verifyBg: string,
    unreadRowTintAlpha: number, unreadBadgeBg: string,
    unreadBadgeFg: string, unreadDot: string, likeFg: string,
    scrimModal: string, scrimSheet: string, scrimLightbox: string
  ) {
    this.danger = danger;
    this.dangerBg = dangerBg;
    this.dangerBorder = dangerBorder;
    this.onDanger = onDanger;
    this.warning = warning;
    this.warningBg = warningBg;
    this.warningBorder = warningBorder;
    this.success = success;
    this.successBg = successBg;
    this.successRail = successRail;
    this.info = info;
    this.infoBg = infoBg;
    this.verifyTint = verifyTint;
    this.verifyBg = verifyBg;
    this.unreadRowTintAlpha = unreadRowTintAlpha;
    this.unreadBadgeBg = unreadBadgeBg;
    this.unreadBadgeFg = unreadBadgeFg;
    this.unreadDot = unreadDot;
    this.likeFg = likeFg;
    this.scrimModal = scrimModal;
    this.scrimSheet = scrimSheet;
    this.scrimLightbox = scrimLightbox;
  }
}

export class LindoPalette {
  readonly isDark: boolean;
  readonly isLightweight: boolean;
  readonly preset: LindoColorPresetKey;
  readonly brandTheme: LindoBrandThemeKey;
  readonly surface: LindoSurfacePalette;
  readonly semantic: LindoSemanticPalette;
  readonly accent: string;
  readonly activeChipBg: string;
  readonly activeChipFg: string;
  readonly publishBg: string;
  readonly publishFg: string;
  readonly verifyTint: string;
  readonly verifyBg: string;
  readonly unreadBadgeBg: string;
  readonly radius: LindoRadiusTokens;
  readonly swatch: string;
  readonly logoDo: string;

  constructor(
    isDark: boolean, isLightweight: boolean, preset: LindoColorPresetKey,
    brandTheme: LindoBrandThemeKey, surface: LindoSurfacePalette, semantic: LindoSemanticPalette,
    accent: string, activeChipBg: string, activeChipFg: string, publishBg: string, publishFg: string,
    radius: LindoRadiusTokens, swatch: string = '', logoDo: string = ''
  ) {
    this.isDark = isDark;
    this.isLightweight = isLightweight;
    this.preset = preset;
    this.brandTheme = brandTheme;
    this.surface = surface;
    this.semantic = semantic;
    this.accent = accent;
    this.activeChipBg = activeChipBg;
    this.activeChipFg = activeChipFg;
    this.publishBg = publishBg;
    this.publishFg = publishFg;
    this.verifyTint = semantic.verifyTint;
    this.verifyBg = semantic.verifyBg;
    this.unreadBadgeBg = semantic.unreadBadgeBg;
    this.radius = radius;
    this.swatch = swatch.length > 0 ? swatch : accent;
    this.logoDo = logoDo.length > 0 ? logoDo : accent;
  }
}

${emitArkSurface("STD_LIGHT_DEFAULT", paletteTokens.surfaces.standard.light.lindo_default, "surfaces.standard.light.lindo_default")}
${emitArkSurface("STD_LIGHT_WEB", paletteTokens.surfaces.standard.light.linuxdo_web, "surfaces.standard.light.linuxdo_web")}
${emitArkSurface("STD_LIGHT_CHARCOAL", paletteTokens.surfaces.standard.light.soft_charcoal, "surfaces.standard.light.soft_charcoal")}
${emitArkSurface("STD_DARK_DEFAULT", paletteTokens.surfaces.standard.dark.lindo_default, "surfaces.standard.dark.lindo_default")}
${emitArkSurface("STD_DARK_WEB", paletteTokens.surfaces.standard.dark.linuxdo_web, "surfaces.standard.dark.linuxdo_web")}
${emitArkSurface("STD_DARK_CHARCOAL", paletteTokens.surfaces.standard.dark.soft_charcoal, "surfaces.standard.dark.soft_charcoal")}
${emitArkSurface("LW_LIGHT", paletteTokens.surfaces.lightweight.light, "surfaces.lightweight.light")}
${emitArkSurface("LW_DARK", paletteTokens.surfaces.lightweight.dark, "surfaces.lightweight.dark")}

export function findLindoBrandTheme(key: LindoBrandThemeKey): LindoBrandThemeSpec {
  for (let i: number = 0; i < LINDO_BRAND_THEMES.length; i++) {
    if (LINDO_BRAND_THEMES[i].key === key) {
      return LINDO_BRAND_THEMES[i];
    }
  }
  return LINDO_BRAND_THEMES[1];
}

export function resolveLindoSemanticPalette(
  isDark: boolean,
  surface: LindoSurfacePalette,
  accent: string,
  activeChipBg: string,
  activeChipFg: string,
  publishBg: string,
  publishFg: string,
  swatch: string,
  logoDo: string
): LindoSemanticPalette {
  void surface;
  void activeChipBg;
  void activeChipFg;
  void publishBg;
  void publishFg;
  void swatch;
  void logoDo;
  if (isDark) {
    return ${emitArkSemanticNew("dark")};
  }
  return ${emitArkSemanticNew("light")};
}

export function resolveLindoPalette(
  isDark: boolean,
  preset: LindoColorPresetKey = 'lindo_default',
  brandTheme: LindoBrandThemeKey = 'OFFICIAL_GOLD',
  isLightweight: boolean = false
): LindoPalette {
  let surface: LindoSurfacePalette = STD_DARK_DEFAULT;
  if (isLightweight) {
    surface = isDark ? LW_DARK : LW_LIGHT;
  } else if (isDark) {
    surface = preset === 'linuxdo_web' ? STD_DARK_WEB : (preset === 'soft_charcoal' ? STD_DARK_CHARCOAL : STD_DARK_DEFAULT);
  } else {
    surface = preset === 'linuxdo_web' ? STD_LIGHT_WEB : (preset === 'soft_charcoal' ? STD_LIGHT_CHARCOAL : STD_LIGHT_DEFAULT);
  }
  const brand: LindoBrandThemeSpec = findLindoBrandTheme(brandTheme);
  const accent: string = isDark ? brand.darkAccent : brand.lightAccent;
  const activeChipBg: string = isDark ? brand.darkChipBg : brand.lightChipBg;
  const activeChipFg: string = isDark ? brand.darkChipFg : brand.lightChipFg;
  const publishBg: string = isDark ? brand.darkPublishBg : brand.lightPublishBg;
  const publishFg: string = isDark ? brand.darkPublishFg : brand.lightPublishFg;
  const semantic: LindoSemanticPalette = resolveLindoSemanticPalette(
    isDark,
    surface,
    accent,
    activeChipBg,
    activeChipFg,
    publishBg,
    publishFg,
    brand.swatch,
    brand.logoDo
  );
  return new LindoPalette(
    isDark,
    isLightweight,
    preset,
    brand.key,
    surface,
    semantic,
    accent,
    activeChipBg,
    activeChipFg,
    publishBg,
    publishFg,
    isLightweight ? LINDO_RADIUS_LIGHTWEIGHT : LINDO_RADIUS_STANDARD,
    brand.swatch,
    brand.logoDo
  );
}

export class LindoTokens {
  /** Dedicated high-contrast foreground tokens for fixed dark/light media scrims & bright swatches (decoupled from semantic.onDanger). */
  static readonly ON_DARK_INK: string = '#F8FAFC';
  static readonly ON_LIGHT_INK: string = '#111827';
}

export class LindoMetrics {
  static readonly SPACING_XS: number = ${sp.xs};
  static readonly SPACING_SM: number = ${sp.sm};
  static readonly SPACING_MD: number = ${sp.md};
  static readonly SPACING_LG: number = ${sp.lg};
  static readonly SPACING_XL: number = ${sp.xl};
  static readonly SPACING_XXL: number = ${sp.xxl};
  static readonly HAIRLINE: number = ${sp.hairline};
  static readonly PAGE_HORIZONTAL: number = ${sp.pageHorizontal};
  static readonly SETTING_ROW_MIN_HEIGHT: number = ${sp.settingRowMinHeight};
  static readonly MOBILE_MIN_HIT_TARGET: number = ${ht.mobileMin};
  static readonly MOBILE_PREFERRED_HIT_TARGET: number = ${ht.mobilePreferred};
  static readonly MODAL_COMPACT_MAX_WIDTH: number = ${lw.modalCompact};
  static readonly MODAL_STANDARD_MAX_WIDTH: number = ${lw.modalStandard};
  static readonly MODAL_SEARCH_MAX_WIDTH: number = ${lw.modalSearch};
  static readonly SETTINGS_MAX_WIDTH: number = ${lw.settingsAndForm};
  static readonly DISCOVER_MAX_WIDTH: number = ${lw.discoverAndMessages};
  static readonly TOPIC_READER_MAX_WIDTH: number = ${lw.topicReader};
  static readonly MOTION_FAST_MS: number = ${mo.fastMs};
  static readonly MOTION_NORMAL_MS: number = ${mo.normalMs};
  static readonly MOTION_SHEET_MS: number = ${mo.sheetMs};
  static readonly MOTION_SPINNER_MS: number = ${mo.spinnerMs};
  static readonly MOTION_REFRESH_SPIN_MS: number = ${mo.refreshSpinMs};
  static readonly MOTION_SKELETON_PULSE_MS: number = ${mo.skeletonPulseMs};
  static readonly MOTION_BRAND_PULSE_MS: number = ${mo.brandPulseMs};
  static readonly MOTION_COMET_SPIN_MS: number = ${mo.cometSpinMs};
  static readonly MOTION_WAVE_DOT_MS: number = ${mo.waveDotMs};
}
`;
}

/* =========================================================================
 * 4. iOS / macOS (SWIFTUI — Swift 5.9+ Sendable + Equatable)
 * ========================================================================= */
function generateSwiftTokens(paletteTokens, semanticTokens, foundationTokens) {
  function swiftCaseName(key) {
    return key.toLowerCase().replace(/_([a-z])/g, (_, c) => c.toUpperCase());
  }

  const brandCases = paletteTokens.brandThemes
    .map((b) => `    case ${swiftCaseName(b.key)} = "${b.key}"`)
    .join("\n");

  function emitSwiftBrandSwitch(getter) {
    return paletteTokens.brandThemes
      .map((b) => `        case .${swiftCaseName(b.key)}: return ${getter(b)}`)
      .join("\n");
  }

  function emitSwiftSurface(name, surf, ctx) {
    const props = SURFACE_KEYS.map((k) => `        ${k}: ${toSwiftColor(surf[k], `${ctx}.${k}`)}`).join(",\n");
    return `    static let ${name} = LindoSurfacePalette(\n${props}\n    )`;
  }

  function emitSwiftSemanticArgs(mode) {
    const sem = semanticTokens[mode];
    const props = [
      `            danger: ${resolveSemanticExpr(sem.danger, "swift", `semantic.${mode}.danger`)}`,
      `            dangerBg: ${resolveSemanticExpr(sem.dangerBg, "swift", `semantic.${mode}.dangerBg`)}`,
      `            dangerBorder: ${resolveSemanticExpr(sem.dangerBorder, "swift", `semantic.${mode}.dangerBorder`)}`,
      `            onDanger: ${resolveSemanticExpr(sem.onDanger, "swift", `semantic.${mode}.onDanger`)}`,
      `            warning: ${resolveSemanticExpr(sem.warning, "swift", `semantic.${mode}.warning`)}`,
      `            warningBg: ${resolveSemanticExpr(sem.warningBg, "swift", `semantic.${mode}.warningBg`)}`,
      `            warningBorder: ${resolveSemanticExpr(sem.warningBorder, "swift", `semantic.${mode}.warningBorder`)}`,
      `            success: ${resolveSemanticExpr(sem.success, "swift", `semantic.${mode}.success`)}`,
      `            successBg: ${resolveSemanticExpr(sem.successBg, "swift", `semantic.${mode}.successBg`)}`,
      `            successRail: ${resolveSemanticExpr(sem.successRail, "swift", `semantic.${mode}.successRail`)}`,
      `            info: ${resolveSemanticExpr(sem.info, "swift", `semantic.${mode}.info`)}`,
      `            infoBg: ${resolveSemanticExpr(sem.infoBg, "swift", `semantic.${mode}.infoBg`)}`,
      `            verifyTint: ${resolveSemanticExpr(sem.verifyTint, "swift", `semantic.${mode}.verifyTint`)}`,
      `            verifyBg: ${resolveSemanticExpr(sem.verifyBg, "swift", `semantic.${mode}.verifyBg`)}`,
      `            unreadRowTintAlpha: ${sem.unreadRowTintAlpha}`,
      `            unreadBadgeBg: ${resolveSemanticExpr(sem.unreadBadgeBg, "swift", `semantic.${mode}.unreadBadgeBg`)}`,
      `            unreadBadgeFg: ${resolveSemanticExpr(sem.unreadBadgeFg, "swift", `semantic.${mode}.unreadBadgeFg`)}`,
      `            unreadDot: ${resolveSemanticExpr(sem.unreadDot, "swift", `semantic.${mode}.unreadDot`)}`,
      `            likeFg: ${resolveSemanticExpr(sem.likeFg, "swift", `semantic.${mode}.likeFg`)}`,
      `            scrimModal: ${resolveSemanticExpr(sem.scrimModal, "swift", `semantic.${mode}.scrimModal`)}`,
      `            scrimSheet: ${resolveSemanticExpr(sem.scrimSheet, "swift", `semantic.${mode}.scrimSheet`)}`,
      `            scrimLightbox: ${resolveSemanticExpr(sem.scrimLightbox, "swift", `semantic.${mode}.scrimLightbox`)}`,
    ].join(",\n");
    return props;
  }

  const rStd = foundationTokens.radius.standard;
  const rLw = foundationTokens.radius.lightweight;
  const sp = foundationTokens.spacing;
  const ht = foundationTokens.hitTarget;
  const lw = foundationTokens.layoutWidth;
  const mo = foundationTokens.motion;
  const ts = foundationTokens.typography.tieredScaling;

  return `// ${BANNER}
import SwiftUI

public extension Color {
    init(lindoHex hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

public enum LindoBrandTheme: String, CaseIterable, Sendable, Equatable, Identifiable {
${brandCases}

    public var id: String { rawValue }

    public var label: String {
        switch self {
${emitSwiftBrandSwitch((b) => `"${b.label}"`)}
        }
    }

    public var swatch: Color {
        switch self {
${emitSwiftBrandSwitch((b) => toSwiftColor(b.swatch, `brandThemes.${b.key}.swatch`))}
        }
    }

    public var logoDo: Color {
        switch self {
${emitSwiftBrandSwitch((b) => toSwiftColor(b.logoDo, `brandThemes.${b.key}.logoDo`))}
        }
    }

    public func accent(isDark: Bool) -> Color {
        switch self {
${emitSwiftBrandSwitch((b) => `isDark ? ${toSwiftColor(b.dark.accent, `brandThemes.${b.key}.dark.accent`)} : ${toSwiftColor(b.light.accent, `brandThemes.${b.key}.light.accent`)}`)}
        }
    }

    public func chipBg(isDark: Bool) -> Color {
        switch self {
${emitSwiftBrandSwitch((b) => `isDark ? ${toSwiftColor(b.dark.chipBg, `brandThemes.${b.key}.dark.chipBg`)} : ${toSwiftColor(b.light.chipBg, `brandThemes.${b.key}.light.chipBg`)}`)}
        }
    }

    public func chipFg(isDark: Bool) -> Color {
        switch self {
${emitSwiftBrandSwitch((b) => `isDark ? ${toSwiftColor(b.dark.chipFg, `brandThemes.${b.key}.dark.chipFg`)} : ${toSwiftColor(b.light.chipFg, `brandThemes.${b.key}.light.chipFg`)}`)}
        }
    }

    public func publishBg(isDark: Bool) -> Color {
        switch self {
${emitSwiftBrandSwitch((b) => `isDark ? ${toSwiftColor(b.dark.publishBg, `brandThemes.${b.key}.dark.publishBg`)} : ${toSwiftColor(b.light.publishBg, `brandThemes.${b.key}.light.publishBg`)}`)}
        }
    }

    public func publishFg(isDark: Bool) -> Color {
        switch self {
${emitSwiftBrandSwitch((b) => `isDark ? ${toSwiftColor(b.dark.publishFg, `brandThemes.${b.key}.dark.publishFg`)} : ${toSwiftColor(b.light.publishFg, `brandThemes.${b.key}.light.publishFg`)}`)}
        }
    }
}

public enum LindoColorPreset: String, CaseIterable, Sendable, Equatable, Identifiable {
    case lindoDefault = "lindo_default"
    case linuxdoWeb = "linuxdo_web"
    case softCharcoal = "soft_charcoal"
    public var id: String { rawValue }
}

public enum LindoFontScalePreset: String, CaseIterable, Sendable, Equatable {
${foundationTokens.typography.fontScalePresets.map((f) => `    case ${swiftCaseName(f.key)} = "${f.label}"`).join("\n")}

    public var scale: CGFloat {
        switch self {
${foundationTokens.typography.fontScalePresets.map((f) => `        case .${swiftCaseName(f.key)}: return ${f.scale}`).join("\n")}
        }
    }
}

public struct LindoTieredFontScales: Sendable, Equatable {
    public let reading: CGFloat
    public let meta: CGFloat
    public let chrome: CGFloat
}

public func computeLindoTieredFontScales(_ rawScale: CGFloat) -> LindoTieredFontScales {
    let safe = rawScale.isFinite && rawScale > 0 ? rawScale : 1.0
    let reading = min(${ts.readingClamp[1]}, max(${ts.readingClamp[0]}, safe))
    let delta = reading - 1.0
    let meta = min(${ts.metaClamp[1]}, max(${ts.metaClamp[0]}, 1.0 + delta * ${ts.metaFactor}))
    let chrome = min(${ts.chromeClamp[1]}, max(${ts.chromeClamp[0]}, 1.0 + delta * ${ts.chromeFactor}))
    return LindoTieredFontScales(reading: reading, meta: meta, chrome: chrome)
}

public struct LindoRadiusValues: Sendable, Equatable {
    public let none: CGFloat
    public let xs: CGFloat
    public let sm: CGFloat
    public let md: CGFloat
    public let pill: CGFloat
}

public struct LindoSurfacePalette: Sendable, Equatable {
    public let canvas: Color
    public let groupedCanvas: Color
    public let cardSurface: Color
    public let elevatedSurface: Color
    public let feedSurface: Color
    public let selectedRowBg: Color
    public let subtleSurface: Color
    public let navBarSurface: Color
    public let tonalPill: Color
    public let onTonalPill: Color
    public let inkPrimary: Color
    public let inkBody: Color
    public let inkSecondary: Color
    public let inkTertiary: Color
    public let hairline: Color
    public let hairlineSoft: Color
    public let codeBg: Color
    public let hoverOverlay: Color
    public let pressOverlay: Color
}

public struct LindoSemanticPalette: Sendable, Equatable {
    public let danger: Color
    public let dangerBg: Color
    public let dangerBorder: Color
    public let onDanger: Color
    public let warning: Color
    public let warningBg: Color
    public let warningBorder: Color
    public let success: Color
    public let successBg: Color
    public let successRail: Color
    public let info: Color
    public let infoBg: Color
    public let verifyTint: Color
    public let verifyBg: Color
    public let unreadRowTintAlpha: Double
    public let unreadBadgeBg: Color
    public let unreadBadgeFg: Color
    public let unreadDot: Color
    public let likeFg: Color
    public let scrimModal: Color
    public let scrimSheet: Color
    public let scrimLightbox: Color
}

public struct LindoPalette: Sendable, Equatable {
    public let isDark: Bool
    public let isLightweight: Bool
    public let preset: LindoColorPreset
    public let brandTheme: LindoBrandTheme
    public let surface: LindoSurfacePalette
    public let semantic: LindoSemanticPalette
    public let accent: Color
    public let activeChipBg: Color
    public let activeChipFg: Color
    public let publishBg: Color
    public let publishFg: Color
    public let radius: LindoRadiusValues
    public let swatch: Color
    public let logoDo: Color

    /// Resolved from semantic.tokens.json (fixed non-red verifyTint & fixed neutral verifyBg — Verify-Never-Red redline).
    public var verifyTint: Color { semantic.verifyTint }
    public var verifyBg: Color { semantic.verifyBg }
    public var unreadBadgeBg: Color { semantic.unreadBadgeBg }
}

public enum LindoTokens {
    /// Dedicated high-contrast foreground tokens for fixed dark/light media scrims & bright color swatches (decoupled from semantic.onDanger).
    public static let onDarkInk = Color(lindoHex: 0xF8FAFC)
    public static let onLightInk = Color(lindoHex: 0x111827)

    public static let standardRadius = LindoRadiusValues(none: ${rStd.none}, xs: ${rStd.xs}, sm: ${rStd.sm}, md: ${rStd.md}, pill: ${rStd.pill})
    public static let lightweightRadius = LindoRadiusValues(none: ${rLw.none}, xs: ${rLw.xs}, sm: ${rLw.sm}, md: ${rLw.md}, pill: ${rLw.pill})

    public static let spacingXs: CGFloat = ${sp.xs}
    public static let spacingSm: CGFloat = ${sp.sm}
    public static let spacingMd: CGFloat = ${sp.md}
    public static let spacingLg: CGFloat = ${sp.lg}
    public static let spacingXl: CGFloat = ${sp.xl}
    public static let spacingXxl: CGFloat = ${sp.xxl}
    public static let hairlineWidth: CGFloat = ${sp.hairline}
    public static let pageHorizontalPadding: CGFloat = ${sp.pageHorizontal}
    public static let settingRowMinHeight: CGFloat = ${sp.settingRowMinHeight}
    public static let mobileMinHitTarget: CGFloat = ${ht.mobileMin}

    public static let modalCompactMaxWidth: CGFloat = ${lw.modalCompact}
    public static let modalStandardMaxWidth: CGFloat = ${lw.modalStandard}
    public static let modalSearchMaxWidth: CGFloat = ${lw.modalSearch}
    public static let settingsMaxWidth: CGFloat = ${lw.settingsAndForm}
    public static let discoverMaxWidth: CGFloat = ${lw.discoverAndMessages}
    public static let topicReaderMaxWidth: CGFloat = ${lw.topicReader}

    public static let motionFastSeconds: Double = ${(mo.fastMs / 1000).toFixed(2)}
    public static let motionNormalSeconds: Double = ${(mo.normalMs / 1000).toFixed(2)}
    public static let motionSheetSeconds: Double = ${(mo.sheetMs / 1000).toFixed(2)}
    public static let motionSpinnerSeconds: Double = ${(mo.spinnerMs / 1000).toFixed(2)}
    public static let motionRefreshSpinSeconds: Double = ${(mo.refreshSpinMs / 1000).toFixed(2)}
    public static let motionSkeletonPulseSeconds: Double = ${(mo.skeletonPulseMs / 1000).toFixed(2)}
    public static let motionBrandPulseSeconds: Double = ${(mo.brandPulseMs / 1000).toFixed(2)}
    public static let motionCometSpinSeconds: Double = ${(mo.cometSpinMs / 1000).toFixed(2)}
    public static let motionWaveDotSeconds: Double = ${(mo.waveDotMs / 1000).toFixed(2)}

${emitSwiftSurface("standardLightDefault", paletteTokens.surfaces.standard.light.lindo_default, "surfaces.standard.light.lindo_default")}
${emitSwiftSurface("standardLightWeb", paletteTokens.surfaces.standard.light.linuxdo_web, "surfaces.standard.light.linuxdo_web")}
${emitSwiftSurface("standardLightCharcoal", paletteTokens.surfaces.standard.light.soft_charcoal, "surfaces.standard.light.soft_charcoal")}
${emitSwiftSurface("standardDarkDefault", paletteTokens.surfaces.standard.dark.lindo_default, "surfaces.standard.dark.lindo_default")}
${emitSwiftSurface("standardDarkWeb", paletteTokens.surfaces.standard.dark.linuxdo_web, "surfaces.standard.dark.linuxdo_web")}
${emitSwiftSurface("standardDarkCharcoal", paletteTokens.surfaces.standard.dark.soft_charcoal, "surfaces.standard.dark.soft_charcoal")}
${emitSwiftSurface("lightweightLight", paletteTokens.surfaces.lightweight.light, "surfaces.lightweight.light")}
${emitSwiftSurface("lightweightDark", paletteTokens.surfaces.lightweight.dark, "surfaces.lightweight.dark")}

    public static func resolveSemantic(
        isDark: Bool,
        surface: LindoSurfacePalette,
        accent: Color,
        activeChipBg: Color,
        activeChipFg: Color,
        publishBg: Color,
        publishFg: Color,
        swatch: Color,
        logoDo: Color
    ) -> LindoSemanticPalette {
        _ = (activeChipBg, activeChipFg, publishBg, publishFg, swatch, logoDo)
        if isDark {
            return LindoSemanticPalette(
${emitSwiftSemanticArgs("dark")}
            )
        }
        return LindoSemanticPalette(
${emitSwiftSemanticArgs("light")}
        )
    }

    public static func resolvePalette(
        isDark: Bool,
        preset: LindoColorPreset = .lindoDefault,
        brandTheme: LindoBrandTheme = .officialGold,
        isLightweight: Bool = false
    ) -> LindoPalette {
        let surface: LindoSurfacePalette
        if isLightweight {
            surface = isDark ? lightweightDark : lightweightLight
        } else if isDark {
            switch preset {
            case .lindoDefault: surface = standardDarkDefault
            case .linuxdoWeb: surface = standardDarkWeb
            case .softCharcoal: surface = standardDarkCharcoal
            }
        } else {
            switch preset {
            case .lindoDefault: surface = standardLightDefault
            case .linuxdoWeb: surface = standardLightWeb
            case .softCharcoal: surface = standardLightCharcoal
            }
        }

        let accent = brandTheme.accent(isDark: isDark)
        let activeChipBg = brandTheme.chipBg(isDark: isDark)
        let activeChipFg = brandTheme.chipFg(isDark: isDark)
        let publishBg = brandTheme.publishBg(isDark: isDark)
        let publishFg = brandTheme.publishFg(isDark: isDark)
        let semantic = resolveSemantic(
            isDark: isDark,
            surface: surface,
            accent: accent,
            activeChipBg: activeChipBg,
            activeChipFg: activeChipFg,
            publishBg: publishBg,
            publishFg: publishFg,
            swatch: brandTheme.swatch,
            logoDo: brandTheme.logoDo
        )

        return LindoPalette(
            isDark: isDark,
            isLightweight: isLightweight,
            preset: preset,
            brandTheme: brandTheme,
            surface: surface,
            semantic: semantic,
            accent: accent,
            activeChipBg: activeChipBg,
            activeChipFg: activeChipFg,
            publishBg: publishBg,
            publishFg: publishFg,
            radius: isLightweight ? lightweightRadius : standardRadius,
            swatch: brandTheme.swatch,
            logoDo: brandTheme.logoDo
        )
    }
}
`;
}

export function compileAllTokenOutputs(paletteTokens, semanticTokens, foundationTokens) {
  return [
    { rel: "packages/web-react/src/tokens/tokens.css", content: generateWebCss(paletteTokens, semanticTokens, foundationTokens) },
    { rel: "packages/web-react/src/tokens/tokens.ts", content: generateWebTs(paletteTokens, semanticTokens, foundationTokens) },
    { rel: "packages/compose/src/commonMain/kotlin/do_/linux/lindoui/tokens/LindoTokens.kt", content: generateKotlinTokens(paletteTokens, semanticTokens, foundationTokens) },
    { rel: "packages/harmony-arkui/src/main/ets/tokens/LindoTokens.ets", content: generateArkTsTokens(paletteTokens, semanticTokens, foundationTokens) },
    { rel: "packages/ios-swiftui/Sources/LindoUI/Tokens/LindoTokens.swift", content: generateSwiftTokens(paletteTokens, semanticTokens, foundationTokens) },
  ];
}

function main() {
  const CHECK_MODE = process.argv.includes("--check");
  const paletteTokens = validateJsonFileWithSchema(path.join(ROOT, "tokens/palette.tokens.json"));
  const semanticTokens = validateJsonFileWithSchema(path.join(ROOT, "tokens/semantic.tokens.json"));
  const foundationTokens = validateJsonFileWithSchema(path.join(ROOT, "tokens/foundation.tokens.json"));

  const TARGETS = compileAllTokenOutputs(paletteTokens, semanticTokens, foundationTokens);

  const drifted = [];
  for (const t of TARGETS) {
    const abs = path.join(ROOT, t.rel);
    if (CHECK_MODE) {
      const existing = fs.existsSync(abs) ? fs.readFileSync(abs, "utf8") : null;
      if (existing !== t.content) {
        drifted.push(t.rel);
      }
    } else {
      fs.mkdirSync(path.dirname(abs), { recursive: true });
      fs.writeFileSync(abs, t.content, "utf8");
      console.log(`[tokens] wrote ${t.rel} (${t.content.length} bytes)`);
    }
  }

  if (CHECK_MODE) {
    if (drifted.length > 0) {
      console.error(`[tokens] DRIFT DETECTED in ${drifted.length} file(s):`);
      for (const d of drifted) console.error(`  - ${d}`);
      console.error("Run `npm run tokens:build` to synchronize all 4 platform token outputs.");
      process.exit(1);
    }
    console.log(`[tokens] OK — all ${TARGETS.length} generated platform token files match SSOT (schemas validated, semantic $ref resolved).`);
  }
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main();
}
