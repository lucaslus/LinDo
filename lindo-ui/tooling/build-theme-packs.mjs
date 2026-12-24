#!/usr/bin/env node
/**
 * Lindo UI — Extensible Theme Pack Compiler
 *
 * Automatically discovers every `lindo-ui/tokens/packs/*.pack.json`, validates each pack
 * against `tokens/schemas/theme-pack.schema.json` (fail-closed on invalid colors or schema
 * errors), and compiles ALL fields (`surface`, `brand.swatch`, `brand.logoDo`, `brand.light/dark`,
 * `semantic.light/dark`, `radius`, `extensions`) with zero field loss across all 4 platforms:
 *   1. Web / React:     packages/web-react/src/tokens/themePacks.ts
 *   2. Android / KMP:   packages/compose/src/commonMain/kotlin/do_/linux/lindoui/tokens/LindoThemePacks.kt
 *   3. HarmonyOS NEXT:  packages/harmony-arkui/src/main/ets/tokens/LindoThemePacks.ets
 *   4. iOS / macOS:     packages/ios-swiftui/Sources/LindoUI/Tokens/LindoThemePacks.swift
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { parseColor, toArkColor, toKotlinColor, toSwiftColor } from "./color-utils.mjs";
import { validateJsonFileWithSchema } from "./validate-schema.mjs";

export { parseColor };

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, "..");
const PACKS_DIR = path.join(ROOT, "tokens/packs");
const PACK_SCHEMA_PATH = path.join(ROOT, "tokens/schemas/theme-pack.schema.json");

const BANNER =
  "GENERATED FILE — DO NOT EDIT DIRECTLY. Add/edit lindo-ui/tokens/packs/*.pack.json and run `npm run tokens:build`.";

export const SURFACE_FIELDS = [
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

export const BRAND_FIELDS = ["accent", "chipBg", "chipFg", "publishBg", "publishFg"];

export const SEMANTIC_OVERRIDE_FIELDS = [
  "danger",
  "dangerBg",
  "dangerBorder",
  "warning",
  "warningBg",
  "warningBorder",
  "success",
  "successBg",
  "successRail",
  "info",
  "infoBg",
  "likeFg",
];

export const RADIUS_FIELDS = ["none", "xs", "sm", "md", "pill"];

function ktColor(raw, ctx) {
  return toKotlinColor(raw, `[theme-packs] ${ctx}`);
}

function arkColor(raw, ctx) {
  const expr = toArkColor(raw, `[theme-packs] ${ctx}`);
  return JSON.stringify(expr.slice(1, -1));
}

function swiftColor(raw, ctx) {
  return toSwiftColor(raw, `[theme-packs] ${ctx}`);
}

function validatePackColors(pack) {
  const pid = pack.id || "<unknown>";
  for (const mode of ["light", "dark"]) {
    if (pack.surface?.[mode]) {
      for (const [k, v] of Object.entries(pack.surface[mode])) {
        if (v !== undefined) parseColor(v, `${pid}.surface.${mode}.${k}`);
      }
    }
    if (pack.brand?.[mode]) {
      for (const [k, v] of Object.entries(pack.brand[mode])) {
        if (v !== undefined) parseColor(v, `${pid}.brand.${mode}.${k}`);
      }
    }
    if (pack.semantic?.[mode]) {
      for (const [k, v] of Object.entries(pack.semantic[mode])) {
        if (v !== undefined) parseColor(v, `${pid}.semantic.${mode}.${k}`);
      }
    }
  }
  if (pack.brand?.swatch !== undefined) parseColor(pack.brand.swatch, `${pid}.brand.swatch`);
  if (pack.brand?.logoDo !== undefined) parseColor(pack.brand.logoDo, `${pid}.brand.logoDo`);
}

function loadPacks() {
  if (!fs.existsSync(PACKS_DIR)) return [];
  return fs
    .readdirSync(PACKS_DIR)
    .filter((f) => f.endsWith(".pack.json"))
    .sort()
    .map((f) => {
      const fullPath = path.join(PACKS_DIR, f);
      const pack = validateJsonFileWithSchema(fullPath, PACK_SCHEMA_PATH);
      validatePackColors(pack);
      // Strip `$schema` metadata from runtime compiled packs
      const { $schema: _ignored, ...clean } = pack;
      return clean;
    });
}

function generateWebTs(packs) {
  return `/* ${BANNER} */
import type { LindoRadiusTokens, LindoSemanticTokens, LindoSurfaceTokens } from "./tokens";

export type LindoThemePackKind = "preset" | "seasonal" | "custom";

export interface LindoBrandAccentOverrides {
  readonly accent?: string;
  readonly chipBg?: string;
  readonly chipFg?: string;
  readonly publishBg?: string;
  readonly publishFg?: string;
}

export interface LindoThemeTokenOverrides {
  readonly surface?: Partial<LindoSurfaceTokens>;
  readonly brand?: LindoBrandAccentOverrides & {
    readonly swatch?: string;
    readonly logoDo?: string;
  };
  readonly semantic?: Partial<Pick<
    LindoSemanticTokens,
    "danger" | "dangerBg" | "dangerBorder" | "warning" | "warningBg" | "warningBorder" | "success" | "successBg" | "successRail" | "info" | "infoBg" | "likeFg"
  >>;
  readonly radius?: Partial<LindoRadiusTokens>;
  /** Arbitrary custom theme tokens exposed as \`--lindo-ext-<kebab-key>\` (e.g. seasonal atmosphere tints). */
  readonly extensions?: Readonly<Record<string, string>>;
}

export interface LindoThemePack {
  readonly id: string;
  readonly label: string;
  readonly description?: string;
  readonly kind?: LindoThemePackKind;
  readonly surface?: {
    readonly light?: Partial<LindoSurfaceTokens>;
    readonly dark?: Partial<LindoSurfaceTokens>;
  };
  readonly brand?: {
    readonly swatch?: string;
    readonly logoDo?: string;
    readonly light?: LindoBrandAccentOverrides;
    readonly dark?: LindoBrandAccentOverrides;
  };
  readonly semantic?: {
    readonly light?: LindoThemeTokenOverrides["semantic"];
    readonly dark?: LindoThemeTokenOverrides["semantic"];
  };
  readonly radius?: Partial<LindoRadiusTokens>;
  readonly extensions?: Readonly<Record<string, string>>;
}

export const LINDO_BUILTIN_THEME_PACKS: readonly LindoThemePack[] = ${JSON.stringify(packs, null, 2)} as const;
`;
}

function generateComposeKt(packs) {
  const surfaceBlock = (pid, mode, obj) => {
    if (!obj) return "null";
    const entries = SURFACE_FIELDS.filter((k) => obj[k] !== undefined).map(
      (k) => `${k} = ${ktColor(obj[k], `${pid}.surface.${mode}.${k}`)}`
    );
    return `LindoSurfaceOverrides(${entries.join(", ")})`;
  };
  const brandBlock = (pid, mode, obj) => {
    if (!obj) return "null";
    const entries = BRAND_FIELDS.filter((k) => obj[k] !== undefined).map(
      (k) => `${k} = ${ktColor(obj[k], `${pid}.brand.${mode}.${k}`)}`
    );
    return `LindoBrandAccentOverrides(${entries.join(", ")})`;
  };
  const semanticBlock = (pid, mode, obj) => {
    if (!obj) return "null";
    const entries = SEMANTIC_OVERRIDE_FIELDS.filter((k) => obj[k] !== undefined).map(
      (k) => `${k} = ${ktColor(obj[k], `${pid}.semantic.${mode}.${k}`)}`
    );
    return entries.length > 0 ? `LindoSemanticOverrides(${entries.join(", ")})` : "null";
  };
  const radiusBlock = (obj) => {
    if (!obj) return "null";
    const entries = RADIUS_FIELDS.filter((k) => obj[k] !== undefined).map((k) => `${k} = ${obj[k]}.dp`);
    return entries.length > 0 ? `LindoRadiusOverrides(${entries.join(", ")})` : "null";
  };

  const packItems = packs
    .map((p) => {
      const ext = p.extensions
        ? `mapOf(${Object.entries(p.extensions).map(([k, v]) => `${JSON.stringify(k)} to ${JSON.stringify(v)}`).join(", ")})`
        : "emptyMap()";
      const swatch = p.brand?.swatch ? ktColor(p.brand.swatch, `${p.id}.brand.swatch`) : "null";
      const logoDo = p.brand?.logoDo ? ktColor(p.brand.logoDo, `${p.id}.brand.logoDo`) : "null";
      return `        LindoThemePack(
            id = ${JSON.stringify(p.id)},
            label = ${JSON.stringify(p.label)},
            description = ${JSON.stringify(p.description ?? "")},
            kind = ${JSON.stringify(p.kind ?? "custom")},
            brandSwatch = ${swatch},
            brandLogoDo = ${logoDo},
            lightSurface = ${surfaceBlock(p.id, "light", p.surface?.light)},
            darkSurface = ${surfaceBlock(p.id, "dark", p.surface?.dark)},
            lightBrand = ${brandBlock(p.id, "light", p.brand?.light)},
            darkBrand = ${brandBlock(p.id, "dark", p.brand?.dark)},
            lightSemantic = ${semanticBlock(p.id, "light", p.semantic?.light)},
            darkSemantic = ${semanticBlock(p.id, "dark", p.semantic?.dark)},
            radius = ${radiusBlock(p.radius)},
            extensions = ${ext},
        ),`;
    })
    .join("\n");

  return `// ${BANNER}
package do_.linux.lindoui.tokens

import androidx.compose.runtime.Immutable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

@Immutable
data class LindoSurfaceOverrides(
${SURFACE_FIELDS.map((k) => `    val ${k}: Color? = null,`).join("\n")}
)

@Immutable
data class LindoBrandAccentOverrides(
${BRAND_FIELDS.map((k) => `    val ${k}: Color? = null,`).join("\n")}
)

@Immutable
data class LindoSemanticOverrides(
${SEMANTIC_OVERRIDE_FIELDS.map((k) => `    val ${k}: Color? = null,`).join("\n")}
)

@Immutable
data class LindoRadiusOverrides(
${RADIUS_FIELDS.map((k) => `    val ${k}: Dp? = null,`).join("\n")}
)

@Immutable
data class LindoThemePack(
    val id: String,
    val label: String,
    val description: String = "",
    val kind: String = "custom",
    val brandSwatch: Color? = null,
    val brandLogoDo: Color? = null,
    val lightSurface: LindoSurfaceOverrides? = null,
    val darkSurface: LindoSurfaceOverrides? = null,
    val lightBrand: LindoBrandAccentOverrides? = null,
    val darkBrand: LindoBrandAccentOverrides? = null,
    val lightSemantic: LindoSemanticOverrides? = null,
    val darkSemantic: LindoSemanticOverrides? = null,
    val radius: LindoRadiusOverrides? = null,
    val extensions: Map<String, String> = emptyMap(),
)

object LindoThemePacks {
    val builtIn: List<LindoThemePack> = listOf(
${packItems}
    )

    fun findById(id: String): LindoThemePack? = builtIn.firstOrNull { it.id == id }
}

/** Applies any built-in or runtime-registered \`LindoThemePack\` (surface, brand, semantic, radius) on top of a resolved \`LindoPalette\`. */
fun LindoPalette.applying(pack: LindoThemePack?): LindoPalette {
    if (pack == null) return this
    val s = if (isDark) pack.darkSurface else pack.lightSurface
    val b = if (isDark) pack.darkBrand else pack.lightBrand
    val semOv = if (isDark) pack.darkSemantic else pack.lightSemantic
    val rOv = pack.radius

    val nextSurface = if (s == null) surface else surface.copy(
${SURFACE_FIELDS.map((k) => `        ${k} = s.${k} ?: surface.${k},`).join("\n")}
    )
    val nextAccent = b?.accent ?: accent
    val nextChipBg = b?.chipBg ?: activeChipBg
    val nextChipFg = b?.chipFg ?: activeChipFg
    val nextPublishBg = b?.publishBg ?: publishBg
    val nextPublishFg = b?.publishFg ?: publishFg
    val nextSwatch = pack.brandSwatch ?: swatch
    val nextLogoDo = pack.brandLogoDo ?: logoDo

    val resolvedSem = LindoTokens.resolveSemantic(
        isDark = isDark,
        surface = nextSurface,
        accent = nextAccent,
        activeChipBg = nextChipBg,
        activeChipFg = nextChipFg,
        publishBg = nextPublishBg,
        publishFg = nextPublishFg,
        swatch = nextSwatch,
        logoDo = nextLogoDo,
    )
    val nextSemantic = if (semOv == null) resolvedSem else resolvedSem.copy(
${SEMANTIC_OVERRIDE_FIELDS.map((k) => `        ${k} = semOv.${k} ?: resolvedSem.${k},`).join("\n")}
    )
    val nextRadius = if (rOv == null) radius else radius.copy(
${RADIUS_FIELDS.map((k) => `        ${k} = rOv.${k} ?: radius.${k},`).join("\n")}
    )

    return copy(
        surface = nextSurface,
        semantic = nextSemantic,
        accent = nextAccent,
        activeChipBg = nextChipBg,
        activeChipFg = nextChipFg,
        publishBg = nextPublishBg,
        publishFg = nextPublishFg,
        radius = nextRadius,
        swatch = nextSwatch,
        logoDo = nextLogoDo,
    )
}
`;
}

function generateArkTs(packs) {
  const surfaceObj = (pid, mode, obj) => {
    if (!obj) return "undefined";
    const entries = SURFACE_FIELDS.filter((k) => obj[k] !== undefined).map(
      (k) => `${k}: ${arkColor(obj[k], `${pid}.surface.${mode}.${k}`)}`
    );
    return `{ ${entries.join(", ")} }`;
  };
  const brandObj = (pid, mode, obj) => {
    if (!obj) return "undefined";
    const entries = BRAND_FIELDS.filter((k) => obj[k] !== undefined).map(
      (k) => `${k}: ${arkColor(obj[k], `${pid}.brand.${mode}.${k}`)}`
    );
    return `{ ${entries.join(", ")} }`;
  };
  const semanticObj = (pid, mode, obj) => {
    if (!obj) return "undefined";
    const entries = SEMANTIC_OVERRIDE_FIELDS.filter((k) => obj[k] !== undefined).map(
      (k) => `${k}: ${arkColor(obj[k], `${pid}.semantic.${mode}.${k}`)}`
    );
    return entries.length > 0 ? `{ ${entries.join(", ")} }` : "undefined";
  };
  const radiusObj = (obj) => {
    if (!obj) return "undefined";
    const entries = RADIUS_FIELDS.filter((k) => obj[k] !== undefined).map((k) => `${k}: ${obj[k]}`);
    return entries.length > 0 ? `{ ${entries.join(", ")} }` : "undefined";
  };

  const packItems = packs
    .map((p) => {
      const extEntries = p.extensions
        ? Object.entries(p.extensions).map(([k, v]) => `{ key: ${JSON.stringify(k)}, value: ${JSON.stringify(v)} }`).join(", ")
        : "";
      const swatch = p.brand?.swatch ? arkColor(p.brand.swatch, `${p.id}.brand.swatch`) : "undefined";
      const logoDo = p.brand?.logoDo ? arkColor(p.brand.logoDo, `${p.id}.brand.logoDo`) : "undefined";
      return `  {
    id: ${JSON.stringify(p.id)},
    label: ${JSON.stringify(p.label)},
    description: ${JSON.stringify(p.description ?? "")},
    kind: ${JSON.stringify(p.kind ?? "custom")},
    brandSwatch: ${swatch},
    brandLogoDo: ${logoDo},
    lightSurface: ${surfaceObj(p.id, "light", p.surface?.light)},
    darkSurface: ${surfaceObj(p.id, "dark", p.surface?.dark)},
    lightBrand: ${brandObj(p.id, "light", p.brand?.light)},
    darkBrand: ${brandObj(p.id, "dark", p.brand?.dark)},
    lightSemantic: ${semanticObj(p.id, "light", p.semantic?.light)},
    darkSemantic: ${semanticObj(p.id, "dark", p.semantic?.dark)},
    radius: ${radiusObj(p.radius)},
    extensions: [${extEntries}]
  },`;
    })
    .join("\n");

  return `// ${BANNER}
import {
  LindoPalette,
  LindoRadiusTokens,
  LindoSemanticPalette,
  LindoSurfacePalette,
  resolveLindoSemanticPalette
} from './LindoTokens';

export interface LindoSurfaceOverrides {
${SURFACE_FIELDS.map((k) => `  readonly ${k}?: string;`).join("\n")}
}

export interface LindoBrandAccentOverrides {
${BRAND_FIELDS.map((k) => `  readonly ${k}?: string;`).join("\n")}
}

export interface LindoSemanticOverrides {
${SEMANTIC_OVERRIDE_FIELDS.map((k) => `  readonly ${k}?: string;`).join("\n")}
}

export interface LindoRadiusOverrides {
${RADIUS_FIELDS.map((k) => `  readonly ${k}?: number;`).join("\n")}
}

export interface LindoThemeExtensionEntry {
  readonly key: string;
  readonly value: string;
}

export interface LindoThemePack {
  readonly id: string;
  readonly label: string;
  readonly description: string;
  readonly kind: string;
  readonly brandSwatch?: string;
  readonly brandLogoDo?: string;
  readonly lightSurface?: LindoSurfaceOverrides;
  readonly darkSurface?: LindoSurfaceOverrides;
  readonly lightBrand?: LindoBrandAccentOverrides;
  readonly darkBrand?: LindoBrandAccentOverrides;
  readonly lightSemantic?: LindoSemanticOverrides;
  readonly darkSemantic?: LindoSemanticOverrides;
  readonly radius?: LindoRadiusOverrides;
  readonly extensions: LindoThemeExtensionEntry[];
}

export const LINDO_BUILTIN_THEME_PACKS: LindoThemePack[] = [
${packItems}
];

export function applyLindoThemePack(base: LindoPalette, pack?: LindoThemePack): LindoPalette {
  if (!pack) {
    return base;
  }
  const s: LindoSurfaceOverrides | undefined = base.isDark ? pack.darkSurface : pack.lightSurface;
  const b: LindoBrandAccentOverrides | undefined = base.isDark ? pack.darkBrand : pack.lightBrand;
  const semOv: LindoSemanticOverrides | undefined = base.isDark ? pack.darkSemantic : pack.lightSemantic;
  const rOv: LindoRadiusOverrides | undefined = pack.radius;

  const nextSurface: LindoSurfacePalette = s ? new LindoSurfacePalette(
${SURFACE_FIELDS.map((k, idx) => `    s.${k} ?? base.surface.${k}${idx < SURFACE_FIELDS.length - 1 ? "," : ""}`).join("\n")}
  ) : base.surface;

  const nextAccent: string = b?.accent ?? base.accent;
  const nextChipBg: string = b?.chipBg ?? base.activeChipBg;
  const nextChipFg: string = b?.chipFg ?? base.activeChipFg;
  const nextPublishBg: string = b?.publishBg ?? base.publishBg;
  const nextPublishFg: string = b?.publishFg ?? base.publishFg;
  const nextSwatch: string = pack.brandSwatch ?? base.swatch;
  const nextLogoDo: string = pack.brandLogoDo ?? base.logoDo;

  const resolvedSem: LindoSemanticPalette = resolveLindoSemanticPalette(
    base.isDark,
    nextSurface,
    nextAccent,
    nextChipBg,
    nextChipFg,
    nextPublishBg,
    nextPublishFg,
    nextSwatch,
    nextLogoDo
  );
  const nextSemantic: LindoSemanticPalette = semOv ? new LindoSemanticPalette(
    semOv.danger ?? resolvedSem.danger,
    semOv.dangerBg ?? resolvedSem.dangerBg,
    semOv.dangerBorder ?? resolvedSem.dangerBorder,
    resolvedSem.onDanger,
    semOv.warning ?? resolvedSem.warning,
    semOv.warningBg ?? resolvedSem.warningBg,
    semOv.warningBorder ?? resolvedSem.warningBorder,
    semOv.success ?? resolvedSem.success,
    semOv.successBg ?? resolvedSem.successBg,
    semOv.successRail ?? resolvedSem.successRail,
    semOv.info ?? resolvedSem.info,
    semOv.infoBg ?? resolvedSem.infoBg,
    resolvedSem.verifyTint,
    resolvedSem.verifyBg,
    resolvedSem.unreadRowTintAlpha,
    resolvedSem.unreadBadgeBg,
    resolvedSem.unreadBadgeFg,
    resolvedSem.unreadDot,
    semOv.likeFg ?? resolvedSem.likeFg,
    resolvedSem.scrimModal,
    resolvedSem.scrimSheet,
    resolvedSem.scrimLightbox
  ) : resolvedSem;

  const nextRadius: LindoRadiusTokens = rOv ? new LindoRadiusTokens(
    rOv.none ?? base.radius.none,
    rOv.xs ?? base.radius.xs,
    rOv.sm ?? base.radius.sm,
    rOv.md ?? base.radius.md,
    rOv.pill ?? base.radius.pill
  ) : base.radius;

  return new LindoPalette(
    base.isDark,
    base.isLightweight,
    base.preset,
    base.brandTheme,
    nextSurface,
    nextSemantic,
    nextAccent,
    nextChipBg,
    nextChipFg,
    nextPublishBg,
    nextPublishFg,
    nextRadius,
    nextSwatch,
    nextLogoDo
  );
}
`;
}

function generateSwift(packs) {
  const surfaceBlock = (pid, mode, obj) => {
    if (!obj) return "nil";
    const entries = SURFACE_FIELDS.filter((k) => obj[k] !== undefined).map(
      (k) => `${k}: ${swiftColor(obj[k], `${pid}.surface.${mode}.${k}`)}`
    );
    return `LindoSurfaceOverrides(${entries.join(", ")})`;
  };
  const brandBlock = (pid, mode, obj) => {
    if (!obj) return "nil";
    const entries = BRAND_FIELDS.filter((k) => obj[k] !== undefined).map(
      (k) => `${k}: ${swiftColor(obj[k], `${pid}.brand.${mode}.${k}`)}`
    );
    return `LindoBrandAccentOverrides(${entries.join(", ")})`;
  };
  const semanticBlock = (pid, mode, obj) => {
    if (!obj) return "nil";
    const entries = SEMANTIC_OVERRIDE_FIELDS.filter((k) => obj[k] !== undefined).map(
      (k) => `${k}: ${swiftColor(obj[k], `${pid}.semantic.${mode}.${k}`)}`
    );
    return entries.length > 0 ? `LindoSemanticOverrides(${entries.join(", ")})` : "nil";
  };
  const radiusBlock = (obj) => {
    if (!obj) return "nil";
    const entries = RADIUS_FIELDS.filter((k) => obj[k] !== undefined).map((k) => `${k}: ${obj[k]}`);
    return entries.length > 0 ? `LindoRadiusOverrides(${entries.join(", ")})` : "nil";
  };

  const packItems = packs
    .map((p) => {
      const ext =
        p.extensions && Object.keys(p.extensions).length > 0
          ? `[${Object.entries(p.extensions).map(([k, v]) => `${JSON.stringify(k)}: ${JSON.stringify(v)}`).join(", ")}]`
          : "[:]";
      const swatch = p.brand?.swatch ? swiftColor(p.brand.swatch, `${p.id}.brand.swatch`) : "nil";
      const logoDo = p.brand?.logoDo ? swiftColor(p.brand.logoDo, `${p.id}.brand.logoDo`) : "nil";
      return `        LindoThemePack(
            id: ${JSON.stringify(p.id)},
            label: ${JSON.stringify(p.label)},
            description: ${JSON.stringify(p.description ?? "")},
            kind: ${JSON.stringify(p.kind ?? "custom")},
            brandSwatch: ${swatch},
            brandLogoDo: ${logoDo},
            lightSurface: ${surfaceBlock(p.id, "light", p.surface?.light)},
            darkSurface: ${surfaceBlock(p.id, "dark", p.surface?.dark)},
            lightBrand: ${brandBlock(p.id, "light", p.brand?.light)},
            darkBrand: ${brandBlock(p.id, "dark", p.brand?.dark)},
            lightSemantic: ${semanticBlock(p.id, "light", p.semantic?.light)},
            darkSemantic: ${semanticBlock(p.id, "dark", p.semantic?.dark)},
            radius: ${radiusBlock(p.radius)},
            extensions: ${ext}
        ),`;
    })
    .join("\n");

  return `// ${BANNER}
import SwiftUI

public struct LindoSurfaceOverrides: Sendable, Equatable {
${SURFACE_FIELDS.map((k) => `    public let ${k}: Color?`).join("\n")}

    public init(
${SURFACE_FIELDS.map((k, i) => `        ${k}: Color? = nil${i < SURFACE_FIELDS.length - 1 ? "," : ""}`).join("\n")}
    ) {
${SURFACE_FIELDS.map((k) => `        self.${k} = ${k}`).join("\n")}
    }
}

public struct LindoBrandAccentOverrides: Sendable, Equatable {
${BRAND_FIELDS.map((k) => `    public let ${k}: Color?`).join("\n")}

    public init(
${BRAND_FIELDS.map((k, i) => `        ${k}: Color? = nil${i < BRAND_FIELDS.length - 1 ? "," : ""}`).join("\n")}
    ) {
${BRAND_FIELDS.map((k) => `        self.${k} = ${k}`).join("\n")}
    }
}

public struct LindoSemanticOverrides: Sendable, Equatable {
${SEMANTIC_OVERRIDE_FIELDS.map((k) => `    public let ${k}: Color?`).join("\n")}

    public init(
${SEMANTIC_OVERRIDE_FIELDS.map((k, i) => `        ${k}: Color? = nil${i < SEMANTIC_OVERRIDE_FIELDS.length - 1 ? "," : ""}`).join("\n")}
    ) {
${SEMANTIC_OVERRIDE_FIELDS.map((k) => `        self.${k} = ${k}`).join("\n")}
    }
}

public struct LindoRadiusOverrides: Sendable, Equatable {
${RADIUS_FIELDS.map((k) => `    public let ${k}: CGFloat?`).join("\n")}

    public init(
${RADIUS_FIELDS.map((k, i) => `        ${k}: CGFloat? = nil${i < RADIUS_FIELDS.length - 1 ? "," : ""}`).join("\n")}
    ) {
${RADIUS_FIELDS.map((k) => `        self.${k} = ${k}`).join("\n")}
    }
}

public struct LindoThemePack: Sendable, Equatable, Identifiable {
    public let id: String
    public let label: String
    public let description: String
    public let kind: String
    public let brandSwatch: Color?
    public let brandLogoDo: Color?
    public let lightSurface: LindoSurfaceOverrides?
    public let darkSurface: LindoSurfaceOverrides?
    public let lightBrand: LindoBrandAccentOverrides?
    public let darkBrand: LindoBrandAccentOverrides?
    public let lightSemantic: LindoSemanticOverrides?
    public let darkSemantic: LindoSemanticOverrides?
    public let radius: LindoRadiusOverrides?
    public let extensions: [String: String]

    public init(
        id: String,
        label: String,
        description: String = "",
        kind: String = "custom",
        brandSwatch: Color? = nil,
        brandLogoDo: Color? = nil,
        lightSurface: LindoSurfaceOverrides? = nil,
        darkSurface: LindoSurfaceOverrides? = nil,
        lightBrand: LindoBrandAccentOverrides? = nil,
        darkBrand: LindoBrandAccentOverrides? = nil,
        lightSemantic: LindoSemanticOverrides? = nil,
        darkSemantic: LindoSemanticOverrides? = nil,
        radius: LindoRadiusOverrides? = nil,
        extensions: [String: String] = [:]
    ) {
        self.id = id
        self.label = label
        self.description = description
        self.kind = kind
        self.brandSwatch = brandSwatch
        self.brandLogoDo = brandLogoDo
        self.lightSurface = lightSurface
        self.darkSurface = darkSurface
        self.lightBrand = lightBrand
        self.darkBrand = darkBrand
        self.lightSemantic = lightSemantic
        self.darkSemantic = darkSemantic
        self.radius = radius
        self.extensions = extensions
    }
}

public enum LindoThemePacks {
    public static let builtIn: [LindoThemePack] = [
${packItems}
    ]

    public static func find(id: String) -> LindoThemePack? {
        builtIn.first { $0.id == id }
    }
}

public extension LindoPalette {
    /// Applies any built-in or runtime-registered \`LindoThemePack\` (surface, brand, semantic, radius)
    /// on top of a resolved \`LindoPalette\` while keeping semantic \`$ref\` tokens in sync.
    func applying(_ pack: LindoThemePack?) -> LindoPalette {
        guard let pack = pack else { return self }
        let s = isDark ? pack.darkSurface : pack.lightSurface
        let b = isDark ? pack.darkBrand : pack.lightBrand
        let semOv = isDark ? pack.darkSemantic : pack.lightSemantic
        let rOv = pack.radius

        let nextSurface: LindoSurfacePalette
        if let s = s {
            nextSurface = LindoSurfacePalette(
${SURFACE_FIELDS.map((k, idx) => `                ${k}: s.${k} ?? surface.${k}${idx < SURFACE_FIELDS.length - 1 ? "," : ""}`).join("\n")}
            )
        } else {
            nextSurface = surface
        }

        let nextAccent = b?.accent ?? accent
        let nextChipBg = b?.chipBg ?? activeChipBg
        let nextChipFg = b?.chipFg ?? activeChipFg
        let nextPublishBg = b?.publishBg ?? publishBg
        let nextPublishFg = b?.publishFg ?? publishFg
        let nextSwatch = pack.brandSwatch ?? swatch
        let nextLogoDo = pack.brandLogoDo ?? logoDo

        let resolvedSem = LindoTokens.resolveSemantic(
            isDark: isDark,
            surface: nextSurface,
            accent: nextAccent,
            activeChipBg: nextChipBg,
            activeChipFg: nextChipFg,
            publishBg: nextPublishBg,
            publishFg: nextPublishFg,
            swatch: nextSwatch,
            logoDo: nextLogoDo
        )
        let nextSemantic: LindoSemanticPalette
        if let semOv = semOv {
            nextSemantic = LindoSemanticPalette(
                danger: semOv.danger ?? resolvedSem.danger,
                dangerBg: semOv.dangerBg ?? resolvedSem.dangerBg,
                dangerBorder: semOv.dangerBorder ?? resolvedSem.dangerBorder,
                onDanger: resolvedSem.onDanger,
                warning: semOv.warning ?? resolvedSem.warning,
                warningBg: semOv.warningBg ?? resolvedSem.warningBg,
                warningBorder: semOv.warningBorder ?? resolvedSem.warningBorder,
                success: semOv.success ?? resolvedSem.success,
                successBg: semOv.successBg ?? resolvedSem.successBg,
                successRail: semOv.successRail ?? resolvedSem.successRail,
                info: semOv.info ?? resolvedSem.info,
                infoBg: semOv.infoBg ?? resolvedSem.infoBg,
                verifyTint: resolvedSem.verifyTint,
                verifyBg: resolvedSem.verifyBg,
                unreadRowTintAlpha: resolvedSem.unreadRowTintAlpha,
                unreadBadgeBg: resolvedSem.unreadBadgeBg,
                unreadBadgeFg: resolvedSem.unreadBadgeFg,
                unreadDot: resolvedSem.unreadDot,
                likeFg: semOv.likeFg ?? resolvedSem.likeFg,
                scrimModal: resolvedSem.scrimModal,
                scrimSheet: resolvedSem.scrimSheet,
                scrimLightbox: resolvedSem.scrimLightbox
            )
        } else {
            nextSemantic = resolvedSem
        }

        let nextRadius: LindoRadiusValues
        if let rOv = rOv {
            nextRadius = LindoRadiusValues(
                none: rOv.none ?? radius.none,
                xs: rOv.xs ?? radius.xs,
                sm: rOv.sm ?? radius.sm,
                md: rOv.md ?? radius.md,
                pill: rOv.pill ?? radius.pill
            )
        } else {
            nextRadius = radius
        }

        return LindoPalette(
            isDark: isDark,
            isLightweight: isLightweight,
            preset: preset,
            brandTheme: brandTheme,
            surface: nextSurface,
            semantic: nextSemantic,
            accent: nextAccent,
            activeChipBg: nextChipBg,
            activeChipFg: nextChipFg,
            publishBg: nextPublishBg,
            publishFg: nextPublishFg,
            radius: nextRadius,
            swatch: nextSwatch,
            logoDo: nextLogoDo
        )
    }
}
`;
}

export function compileThemePacks(packs) {
  for (const p of packs) validatePackColors(p);
  return [
    { rel: "packages/web-react/src/tokens/themePacks.ts", content: generateWebTs(packs) },
    { rel: "packages/compose/src/commonMain/kotlin/do_/linux/lindoui/tokens/LindoThemePacks.kt", content: generateComposeKt(packs) },
    { rel: "packages/harmony-arkui/src/main/ets/tokens/LindoThemePacks.ets", content: generateArkTs(packs) },
    { rel: "packages/ios-swiftui/Sources/LindoUI/Tokens/LindoThemePacks.swift", content: generateSwift(packs) },
  ];
}

function main() {
  const CHECK_MODE = process.argv.includes("--check");
  const packs = loadPacks();
  const outputs = compileThemePacks(packs);

  let drifted = false;
  for (const out of outputs) {
    const full = path.join(ROOT, out.rel);
    if (CHECK_MODE) {
      const cur = fs.existsSync(full) ? fs.readFileSync(full, "utf8") : null;
      if (cur !== out.content) {
        console.error(`[theme-packs] DRIFT detected in ${out.rel} — run \`npm run tokens:build\``);
        drifted = true;
      }
    } else {
      fs.mkdirSync(path.dirname(full), { recursive: true });
      fs.writeFileSync(full, out.content, "utf8");
      console.log(`[theme-packs] wrote ${out.rel} (${out.content.length} bytes, ${packs.length} packs)`);
    }
  }

  if (CHECK_MODE) {
    if (drifted) process.exit(1);
    console.log(`[theme-packs] OK — ${packs.length} theme packs synced across ${outputs.length} platforms (schemas validated, fail-closed colors, full field parity).`);
  }
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main();
}
