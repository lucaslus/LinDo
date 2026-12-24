#!/usr/bin/env node
/**
 * Lindo UI — Automated Design System & 8-Redline Guard
 *
 * Enforces:
 *   1. Strict JSON Schema validation for all SSOT token, icon, theme-pack & manifest JSON files.
 *   2. Token SSOT invariants:
 *      - Unified RGBA/HSL Verify-Never-Red verification across literals (#RRGGBB, #AARRGGBB, rgba),
 *        $danger* refs, ALL 7 built-in brand themes × light/dark (including IDEAL_RED),
 *        all surface presets, AND all built-in ThemePacks.
 *      - WCAG AA >= 4.5:1 contrast validation across all standard/lightweight palettes AND all ThemePacks.
 *      - icons.source.json ↔ icons.catalog.json & community.tokens.json alignment.
 *   3. Component registry integrity:
 *      - Mandatory verified `sourcePath` on all 4 platforms.
 *      - Mandatory non-empty `props` (Web React prop-name index) on every non-allowlisted component.
 *   4. Symmetric cross-platform redline scans (Web React, Android Compose, Harmony ArkUI, iOS SwiftUI)
 *      enforcing Redlines #1–#7 statically on source files with exact `file:line`, quote/brace-aware
 *      JSX tag scanning, and `--json` output (Redline #8 — cross-platform SSOT & registry parity —
 *      is enforced above by Schema/Token/Registry checks).
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { contrastRatio, isRedColor, parseColor } from "./color-utils.mjs";
import { computeEnrichedRegistry, stripTsCommentsPreservingStringsAndLines } from "./enrich-registry.mjs";
import { validateJsonFileWithSchema } from "./validate-schema.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, "..");

/** Explicit zero-prop allowlist (empty — every current registered component exposes >= 1 prop). */
export const ZERO_PROP_COMPONENT_ALLOWLIST = new Set([]);

/** Strips block & line comments using the string-literal-aware scanner while preserving exact line count for `file:line` diagnostics. */
export function stripCommentsPreservingLines(source) {
  return stripTsCommentsPreservingStringsAndLines(source);
}

function lineNumberAt(text, index) {
  let line = 1;
  for (let i = 0; i < index; i++) {
    if (text.charCodeAt(i) === 10) line++;
  }
  return line;
}

function walkFiles(dir, exts) {
  const out = [];
  if (!fs.existsSync(dir)) return out;
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    if (
      entry.name === "node_modules" ||
      entry.name === "dist" ||
      entry.name === "build" ||
      entry.name === ".build" ||
      entry.name === ".swiftpm"
    ) {
      continue;
    }
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) out.push(...walkFiles(full, exts));
    else if (exts.some((ext) => entry.name.endsWith(ext))) out.push(full);
  }
  return out.sort();
}

/**
 * Extracts complete `<input ...>` JSX tags using quote & `{...}` brace awareness so
 * arrow functions like `onChange={(e) => ...}` inside multi-line JSX never prematurely
 * terminate tag scanning.
 */
function findJsxInputTags(text) {
  const results = [];
  const startRe = /<input(?=[\s/>])/gi;
  let m;
  while ((m = startRe.exec(text)) !== null) {
    let i = m.index + m[0].length;
    let braceDepth = 0;
    let quote = null;
    while (i < text.length) {
      const ch = text[i];
      if (quote) {
        if (ch === "\\") {
          i += 2;
          continue;
        }
        if (ch === quote) quote = null;
        i++;
        continue;
      }
      if (ch === '"' || ch === "'" || ch === "`") {
        quote = ch;
      } else if (ch === "{") {
        braceDepth++;
      } else if (ch === "}" && braceDepth > 0) {
        braceDepth--;
      } else if (ch === ">" && braceDepth === 0) {
        results.push({ index: m.index, tag: text.slice(m.index, i + 1) });
        break;
      }
      i++;
    }
  }
  return results;
}

/**
 * Resolves a semantic color expression (`$ref` or literal) into concrete RGBA color string(s)
 * against a surface palette + brand tone so Verify-Never-Red is checked on REAL resolved colors,
 * not unparsed strings.
 */
function resolveColorRefForCheck(expr, surface, brandTone, brandMeta) {
  if (typeof expr !== "string") return null;
  const s = expr.trim();
  if (!s.startsWith("$")) return s;
  const key = s.slice(1);
  if (key === "danger" || key === "dangerBg" || key === "dangerBorder") {
    return "#DC2626"; // Sentinel danger red
  }
  if (key === "accent" || key === "brand.accent") return brandTone.accent;
  if (key === "chipBg" || key === "activeChipBg" || key === "brand.chipBg") return brandTone.chipBg;
  if (key === "chipFg" || key === "activeChipFg" || key === "brand.chipFg") return brandTone.chipFg;
  if (key === "publishBg" || key === "brand.publishBg") return brandTone.publishBg;
  if (key === "publishFg" || key === "brand.publishFg") return brandTone.publishFg;
  if (key === "swatch" || key === "brand.swatch") return brandMeta.swatch;
  if (key === "logoDo" || key === "brand.logoDo") return brandMeta.logoDo;
  const surfKey = key.startsWith("surface.") ? key.slice("surface.".length) : key;
  if (surface && Object.hasOwn(surface, surfKey)) {
    return surface[surfKey];
  }
  throw new Error(`Unresolvable verify token reference: ${expr}`);
}

/**
 * Canonical RGBA/HSL Verify-Never-Red verification across:
 *   - Direct semantic literals (`#RRGGBB`, `#AARRGGBB`, `rgb(...)`, `rgba(...)`)
 *   - `$danger*` references
 *   - Resolved `$ref` against EVERY built-in brand theme (all 7 including `IDEAL_RED`) × light/dark
 *     × every standard & lightweight surface preset
 *   - Resolved `$ref` + overrides against EVERY ThemePack × EVERY built-in brand theme
 */
export function checkVerifyNeverRed(semantic, palette, packs = []) {
  const failures = [];
  const allBrands = Array.isArray(palette.brandThemes) ? palette.brandThemes : [];

  for (const mode of ["light", "dark"]) {
    const sem = semantic[mode];
    const presets = [
      ...Object.entries(palette.surfaces.standard[mode]),
      ["lightweight", palette.surfaces.lightweight[mode]],
    ];
    const defaultSurface = palette.surfaces.standard[mode].lindo_default || presets[0][1];

    for (const field of ["verifyTint", "verifyBg"]) {
      const expr = sem[field];
      // 1. Check across ALL 7 built-in brand themes × all surface presets
      for (const brand of allBrands) {
        for (const [presetKey, surf] of presets) {
          try {
            const resolved = resolveColorRefForCheck(expr, surf, brand[mode], brand);
            const rgba = parseColor(resolved, `semantic.${mode}.${field}@${brand.key}/${presetKey}`);
            if (isRedColor(rgba)) {
              failures.push(
                `semantic.${mode}.${field} (${expr} -> ${resolved}) resolves to red under brand ${brand.key} / preset ${presetKey}`
              );
            }
          } catch (err) {
            failures.push(`semantic.${mode}.${field}@${brand.key}: ${err.message}`);
          }
        }
      }

      // 2. Check resolved color under EVERY ThemePack × EVERY brand theme
      for (const pack of packs) {
        for (const brand of allBrands) {
          const mergedSurface = { ...defaultSurface, ...(pack.surface?.[mode] ?? {}) };
          const mergedBrandTone = { ...brand[mode], ...(pack.brand?.[mode] ?? {}) };
          const mergedBrandMeta = {
            swatch: pack.brand?.swatch ?? brand.swatch,
            logoDo: pack.brand?.logoDo ?? brand.logoDo,
          };
          const packExpr = pack.semantic?.[mode]?.[field] ?? expr;
          try {
            const resolved = resolveColorRefForCheck(packExpr, mergedSurface, mergedBrandTone, mergedBrandMeta);
            const rgba = parseColor(resolved, `pack.${pack.id}.${mode}.${field}@${brand.key}`);
            if (isRedColor(rgba)) {
              failures.push(
                `pack "${pack.id}" (${mode}.${field}@${brand.key}: ${packExpr} -> ${resolved}) resolves to red (Verify-Never-Red violation)`
              );
            }
          } catch (err) {
            failures.push(`pack "${pack.id}" (${mode}.${field}@${brand.key}): ${err.message}`);
          }
        }
      }
    }
  }
  return failures;
}

export function scanWebSource(rel, rawSource) {
  const violations = [];
  const text = stripCommentsPreservingLines(rawSource);
  const base = path.basename(rel);

  const add = (rule, code, idx, message) => {
    violations.push({
      rule,
      code,
      severity: "error",
      file: rel,
      line: lineNumberAt(text, idx),
      message,
    });
  };

  // Redline #1: Fixed full-screen overlays must portal via createPortal(..., document.body)
  if (
    rel.includes("overlays/") &&
    /\bfixed\s+inset-0\b/.test(text) &&
    !/\bcreatePortal\s*\(/.test(text)
  ) {
    const m = /\bfixed\s+inset-0\b/.exec(text);
    add("Redline #1", "WEB_MISSING_PORTAL", m.index, "Fixed overlay must portal to document.body via createPortal()");
  }

  // Redline #2: Modal footer must not use full-width pill (`rounded-full`) action buttons
  if (base === "LindoModalShell.tsx") {
    const footerMatch = /footer\s*&&[\s\S]{0,400}rounded-full/.exec(text);
    if (footerMatch) {
      add("Redline #2", "WEB_MODAL_PILL_FOOTER", footerMatch.index, "Modal footer must use xs/sm action buttons, not rounded-full pills");
    }
  }

  // Redline #3: Banned hardcoded hexes, Tailwind red/amber primitives, illegal CSS vars
  const bannedPatterns = [
    { re: /#1E222B/gi, code: "BANNED_HEX_1E222B", msg: "Banned hardcoded #1E222B detected; use var(--lindo-elevated-surface)" },
    { re: /#0EA5E9/gi, code: "BANNED_HEX_0EA5E9", msg: "Banned hardcoded #0EA5E9 detected; use var(--lindo-unread-badge-bg)" },
    { re: /#EF4444/gi, code: "BANNED_HEX_EF4444", msg: "Banned hardcoded #EF4444 detected; use var(--lindo-danger) / var(--lindo-unread-dot)" },
    { re: /\bbg-red-\d{2,3}\b/g, code: "BANNED_TW_RED_BG", msg: "Banned Tailwind primitive bg-red-* detected; use semantic --lindo-danger*" },
    { re: /\btext-red-\d{2,3}\b/g, code: "BANNED_TW_RED_TEXT", msg: "Banned Tailwind primitive text-red-* detected; use semantic --lindo-danger" },
    { re: /\baccent-amber-\d{2,3}\b/g, code: "BANNED_TW_AMBER_ACCENT", msg: "Banned Tailwind primitive accent-amber-* detected; use --lindo-accent" },
    { re: /var\(\s*--on-accent\s*\)/g, code: "ILLEGAL_CSS_VAR_ON_ACCENT", msg: "Illegal CSS variable var(--on-accent); use var(--lindo-publish-fg)" },
  ];
  for (const pat of bannedPatterns) {
    let m;
    while ((m = pat.re.exec(text)) !== null) {
      add("Redline #3", pat.code, m.index, pat.msg);
    }
  }

  // Redline #4: Verify banner must never reference danger tokens OR route verify CTA button to brand-accent `primary`
  if (base === "LindoStatusFeedback.tsx") {
    const verifyBlock = /verify\s*:\s*\{[\s\S]*?\}/m.exec(text);
    if (verifyBlock && /--lindo-danger/.test(verifyBlock[0])) {
      add("Redline #4", "VERIFY_RED_FORBIDDEN", verifyBlock.index, "Verify status banner must use --lindo-verify-tint / --lindo-verify-bg, never --lindo-danger");
    }
    const verifyPrimary = /kind\s*===\s*["']verify["']\s*\?\s*["']primary["']/.exec(text);
    if (verifyPrimary) {
      add("Redline #4", "WEB_VERIFY_CTA_PRIMARY_FORBIDDEN", verifyPrimary.index, "Verify banner CTA button must use neutral 'tonal' variant, never brand-accent 'primary' (turns red under IDEAL_RED)");
    }
  }

  // Redline #5: Banned fixed height black holes on inputs/modals
  const fixedHeightRe = /\b(?:h-\[34px\]|h-\[620px\])(?=$|[\s"'`}])/g;
  let fhm;
  while ((fhm = fixedHeightRe.exec(text)) !== null) {
    add("Redline #5", "FIXED_HEIGHT_BLACK_HOLE", fhm.index, `Banned fixed height ${fhm[0]} detected; use min-h-* / max-h-* for 5-tier font scale compatibility`);
  }

  // Redline #6: No animate-bounce anywhere; no backdrop-blur/backdrop-filter outside LindoFloatingGlassBar allowlist
  const bounceRe = /\banimate-bounce\b/g;
  let bm;
  while ((bm = bounceRe.exec(text)) !== null) {
    add("Redline #6", "BANNED_ANIMATE_BOUNCE", bm.index, "Banned animate-bounce detected; use linear LindoSpinner");
  }
  const glassAllowlisted = base === "LindoNavigation.tsx" || base === "lindo-ui.css";
  if (!glassAllowlisted) {
    const glassRe = /\bbackdrop-blur(?:-[a-z0-9[\]]+)?\b|backdrop-filter\s*:/gi;
    let gm;
    while ((gm = glassRe.exec(text)) !== null) {
      add("Redline #6", "GLASS_BLUR_OUTSIDE_ALLOWLIST", gm.index, "backdrop-blur / backdrop-filter is restricted strictly to LindoFloatingGlassBar");
    }
  }

  // Redline #7: Brace/quote-aware per-tag check for raw visible <input type="checkbox"> (NO file-level sr-only bypass!)
  for (const { index, tag } of findJsxInputTags(text)) {
    if (!/\btype\s*=\s*(?:["']checkbox["']|\{\s*["']checkbox["']\s*\})/i.test(tag)) continue;
    const hasSrOnlyOnSameTag = /\bsr-only\b/.test(tag);
    if (!hasSrOnlyOnSameTag || base !== "LindoToggle.tsx") {
      add(
        "Redline #7",
        "RAW_CHECKBOX_INPUT",
        index,
        base === "LindoToggle.tsx"
          ? '<input type="checkbox"> inside LindoToggle must carry sr-only on the exact <input> tag'
          : 'Raw <input type="checkbox"> detected outside LindoToggle; use LindoCheckbox or LindoSwitch'
      );
    }
  }

  return violations;
}

export function scanComposeSource(rel, rawSource) {
  const violations = [];
  const text = stripCommentsPreservingLines(rawSource);
  const base = path.basename(rel);
  const add = (rule, code, idx, message) => {
    violations.push({
      rule,
      code,
      severity: "error",
      file: rel,
      line: lineNumberAt(text, idx),
      message,
    });
  };

  // Redline #1: Raw Material AlertDialog / ModalBottomSheet
  for (const re of [/\bAlertDialog\s*\(/g, /\bModalBottomSheet\s*\(/g]) {
    let m;
    while ((m = re.exec(text)) !== null) {
      add("Redline #1", "COMPOSE_RAW_MATERIAL_OVERLAY", m.index, "Raw Material AlertDialog/ModalBottomSheet detected; wrap with LindoModalShell/LindoBottomSheet");
    }
  }

  // Redline #2: Modal footer must not force CircleShape pill actions
  if (base === "LindoModalShell.kt") {
    const pillFooter = /footer\s*!=[\s\S]{0,300}CircleShape/.exec(text);
    if (pillFooter) {
      add("Redline #2", "COMPOSE_MODAL_PILL_FOOTER", pillFooter.index, "Modal footer must use xs/sm action buttons, not CircleShape pills");
    }
  }

  // Redline #3: Banned hardcoded hexes
  for (const [re, code, hex] of [
    [/0xFF1E222B/gi, "BANNED_HEX_1E222B", "0xFF1E222B"],
    [/0xFF0EA5E9/gi, "BANNED_HEX_0EA5E9", "0xFF0EA5E9"],
    [/0xFFEF4444/gi, "BANNED_HEX_EF4444", "0xFFEF4444"],
  ]) {
    let m;
    while ((m = re.exec(text)) !== null) {
      add("Redline #3", code, m.index, `Banned hardcoded ${hex} detected; use semantic LindoTheme.palette tokens`);
    }
  }

  // Redline #4: Verify status banner must never reference danger tokens OR route verify CTA to PRIMARY
  if (base === "LindoStatusFeedback.kt") {
    const verifyLine = /LindoStatusKind\.VERIFY\s*->[^\n]+/.exec(text);
    if (verifyLine && /\.danger\b|\.dangerBg\b/.test(verifyLine[0])) {
      add("Redline #4", "COMPOSE_VERIFY_RED_FORBIDDEN", verifyLine.index, "Compose VERIFY banner must never use danger tokens");
    }
    const verifyPrimary = /kind\s*==\s*LindoStatusKind\.VERIFY[\s\S]{0,60}LindoButtonVariant\.PRIMARY/.exec(text);
    if (verifyPrimary) {
      add("Redline #4", "COMPOSE_VERIFY_CTA_PRIMARY_FORBIDDEN", verifyPrimary.index, "Compose VERIFY banner CTA button must use TONAL, never brand-accent PRIMARY (turns red under IDEAL_RED)");
    }
  }

  // Redline #5: Banned fixed height black holes on modals/inputs
  for (const re of [/\.height\(\s*620\.dp\s*\)/g, /\.height\(\s*34\.dp\s*\)/g]) {
    let m;
    while ((m = re.exec(text)) !== null) {
      add("Redline #5", "COMPOSE_FIXED_HEIGHT_BLACK_HOLE", m.index, `Banned fixed height ${m[0]}; use heightIn(min/max = ...)`);
    }
  }

  // Redline #6: Glass blur / RenderEffect restricted strictly to LindoNavigation.kt (LindoFloatingGlassBar)
  if (base !== "LindoNavigation.kt") {
    for (const re of [/\.blur\s*\(/g, /\bRenderEffect\b/g]) {
      let m;
      while ((m = re.exec(text)) !== null) {
        add("Redline #6", "COMPOSE_BLUR_OUTSIDE_ALLOWLIST", m.index, `Blur/RenderEffect (${m[0]}) is restricted to LindoFloatingGlassBar`);
      }
    }
  }

  // Redline #7: Raw Material Checkbox outside LindoToggle
  if (base !== "LindoToggle.kt") {
    const rawCb = /\bCheckbox\s*\(/g;
    let m;
    while ((m = rawCb.exec(text)) !== null) {
      add("Redline #7", "COMPOSE_RAW_CHECKBOX", m.index, "Use LindoCheckbox instead of raw Material Checkbox");
    }
  }

  // KMP purity guard: commonMain must not import or call JVM-only java.lang.Character or synchronized(...)
  const jvmOnlyRe = /\b(?:java\.lang\.Character|Character\.(?:codePointAt|charCount))\b/g;
  let jm;
  while ((jm = jvmOnlyRe.exec(text)) !== null) {
    add("KMP Purity", "COMPOSE_COMMONMAIN_JVM_ONLY", jm.index, "JVM-only java.lang.Character detected in commonMain; use pure Kotlin UTF-16 surrogate APIs");
  }
  const syncRe = /\bsynchronized\s*\(/g;
  let sm;
  while ((sm = syncRe.exec(text)) !== null) {
    add("KMP Purity", "COMPOSE_COMMONMAIN_SYNCHRONIZED", sm.index, "JVM-only synchronized(...) detected in commonMain; use KMP LindoPlatformLock");
  }

  return violations;
}

export function scanArkSource(rel, rawSource) {
  const violations = [];
  const text = stripCommentsPreservingLines(rawSource);
  const base = path.basename(rel);
  const add = (rule, code, idx, message) => {
    violations.push({
      rule,
      code,
      severity: "error",
      file: rel,
      line: lineNumberAt(text, idx),
      message,
    });
  };

  // ArkTS Strict Typing
  for (const [re, code, kw] of [
    [/:\s*any\b/g, "ARKTS_FORBIDDEN_ANY", "any"],
    [/:\s*unknown\b/g, "ARKTS_FORBIDDEN_UNKNOWN", "unknown"],
  ]) {
    let m;
    while ((m = re.exec(text)) !== null) {
      add("ArkTS Strict", code, m.index, `Forbidden '${kw}' type annotation detected in strict ArkTS`);
    }
  }

  // Redline #1: Raw ArkUI system dialogs (must use LindoModalShell / LindoBottomSheet)
  for (const re of [/\bAlertDialog\.show\s*\(/g, /\bpromptAction\.showDialog\s*\(/g]) {
    let m;
    while ((m = re.exec(text)) !== null) {
      add("Redline #1", "ARKUI_RAW_SYSTEM_DIALOG", m.index, `Raw ArkUI system dialog (${m[0]}) detected; use LindoModalShell/LindoBottomSheet`);
    }
  }

  // Redline #2: Modal footer must not use pill (`radius.pill` / `999`) action buttons
  if (base === "LindoModalShell.ets") {
    const pillFooter = /footer\s*\(\s*\)[\s\S]{0,300}(?:borderRadius\(\s*999\b|radius\.pill)/.exec(text);
    if (pillFooter) {
      add("Redline #2", "ARKUI_MODAL_PILL_FOOTER", pillFooter.index, "Modal footer must use xs/sm action buttons, not pill buttons");
    }
  }

  // Redline #3: Banned hardcoded hexes
  for (const [re, code, hex] of [
    [/#1E222B/gi, "BANNED_HEX_1E222B", "#1E222B"],
    [/#0EA5E9/gi, "BANNED_HEX_0EA5E9", "#0EA5E9"],
    [/#EF4444/gi, "BANNED_HEX_EF4444", "#EF4444"],
  ]) {
    let m;
    while ((m = re.exec(text)) !== null) {
      add("Redline #3", code, m.index, `Banned hardcoded ${hex} detected; use theme.palette tokens`);
    }
  }

  // Redline #4: Verify status banner must never reference danger tokens
  if (base === "LindoStatusFeedback.ets") {
    const verifyCase = /case\s+['"]verify['"]\s*:[\s\S]{0,220}return[\s\S]{0,160};/.exec(text);
    if (verifyCase && /\.danger\b|\.dangerBg\b/.test(verifyCase[0])) {
      add("Redline #4", "ARKUI_VERIFY_RED_FORBIDDEN", verifyCase.index, "ArkUI verify banner must never use danger tokens");
    }
    const verifyPrimary = /kind\s*===\s*['"]verify['"]\s*\?\s*['"]primary['"]/.exec(text);
    if (verifyPrimary) {
      add("Redline #4", "ARKUI_VERIFY_CTA_PRIMARY_FORBIDDEN", verifyPrimary.index, "ArkUI verify banner CTA button must use 'tonal', never brand-accent 'primary' (turns red under IDEAL_RED)");
    }
  }

  // Redline #5: Banned fixed height black holes
  for (const re of [/\.height\(\s*620\s*\)/g, /\.height\(\s*34\s*\)/g]) {
    let m;
    while ((m = re.exec(text)) !== null) {
      add("Redline #5", "ARKUI_FIXED_HEIGHT_BLACK_HOLE", m.index, `Banned fixed height ${m[0]}; use constraintSize({ minHeight/maxHeight })`);
    }
  }

  // Redline #6: Glass blur (`BlurStyle.*` / `.backdropBlur(`) outside LindoNavigation.ets allowlist
  if (base !== "LindoNavigation.ets") {
    for (const blurRe of [/\bBlurStyle\.(?!NONE\b)[A-Z0-9_]+/g, /\.backdropBlur\s*\(/g]) {
      let bm;
      while ((bm = blurRe.exec(text)) !== null) {
        add("Redline #6", "ARKUI_BLUR_OUTSIDE_ALLOWLIST", bm.index, `Glass blur (${bm[0]}) is restricted to LindoFloatingGlassBar`);
      }
    }
  }

  // Redline #7: Raw ArkUI Checkbox outside LindoToggle.ets
  if (base !== "LindoToggle.ets") {
    const rawCb = /\bCheckbox\s*\(/g;
    let m;
    while ((m = rawCb.exec(text)) !== null) {
      add("Redline #7", "ARKUI_RAW_CHECKBOX", m.index, "Use LindoCheckbox instead of raw ArkUI Checkbox");
    }
  }

  return violations;
}

export function scanSwiftSource(rel, rawSource) {
  const violations = [];
  const text = stripCommentsPreservingLines(rawSource);
  const base = path.basename(rel);
  const add = (rule, code, idx, message) => {
    violations.push({
      rule,
      code,
      severity: "error",
      file: rel,
      line: lineNumberAt(text, idx),
      message,
    });
  };

  // Redline #1: Raw SwiftUI system alert / confirmationDialog (must use LindoModalShell / LindoBottomSheet)
  for (const re of [/\.alert\s*\(/g, /\.confirmationDialog\s*\(/g]) {
    let m;
    while ((m = re.exec(text)) !== null) {
      add("Redline #1", "SWIFTUI_RAW_SYSTEM_DIALOG", m.index, `Raw SwiftUI system overlay (${m[0]}) detected; use LindoModalShell/LindoBottomSheet`);
    }
  }

  // Redline #2: Modal footer must not force Capsule() pill buttons
  if (base === "LindoModalShell.swift") {
    const pillFooter = /footer\b[\s\S]{0,300}\bCapsule\s*\(/.exec(text);
    if (pillFooter) {
      add("Redline #2", "SWIFTUI_MODAL_PILL_FOOTER", pillFooter.index, "Modal footer must use xs/sm action buttons, not Capsule() pills");
    }
  }

  // Redline #3: Banned hardcoded hexes
  for (const [re, code, hex] of [
    [/0x1E222B/gi, "BANNED_HEX_1E222B", "0x1E222B"],
    [/0x0EA5E9/gi, "BANNED_HEX_0EA5E9", "0x0EA5E9"],
    [/0xEF4444/gi, "BANNED_HEX_EF4444", "0xEF4444"],
  ]) {
    let m;
    while ((m = re.exec(text)) !== null) {
      add("Redline #3", code, m.index, `Banned hardcoded ${hex} detected; use theme.palette tokens`);
    }
  }

  // Redline #4: Verify banner must never reference danger tokens OR route verify CTA to .primary
  if (base === "LindoStatusFeedback.swift") {
    const verifyCase = /case\s+\.verify\s*:[^\n]+/.exec(text);
    if (verifyCase && /\.danger\b|\.dangerBg\b/.test(verifyCase[0])) {
      add("Redline #4", "SWIFTUI_VERIFY_RED_FORBIDDEN", verifyCase.index, "SwiftUI .verify banner must never use danger tokens");
    }
    const verifyPrimary = /kind\s*==\s*\.verify\s*\?\s*\.primary\b/.exec(text);
    if (verifyPrimary) {
      add("Redline #4", "SWIFTUI_VERIFY_CTA_PRIMARY_FORBIDDEN", verifyPrimary.index, "SwiftUI .verify banner CTA button must use .tonal, never brand-accent .primary (turns red under IDEAL_RED)");
    }
  }

  // Redline #5: Banned fixed height black holes
  for (const re of [/\.frame\([^)]*\bheight:\s*(?:620|34)\b/g]) {
    let m;
    while ((m = re.exec(text)) !== null) {
      add("Redline #5", "SWIFTUI_FIXED_HEIGHT_BLACK_HOLE", m.index, `Banned fixed height ${m[0]}; use minHeight/maxHeight`);
    }
  }

  // Redline #6: Glass materials restricted to LindoNavigation.swift (LindoFloatingGlassBar)
  if (base !== "LindoNavigation.swift") {
    const matRe = /\.(?:ultraThinMaterial|thinMaterial|regularMaterial|thickMaterial)\b/g;
    let mm;
    while ((mm = matRe.exec(text)) !== null) {
      add("Redline #6", "SWIFTUI_MATERIAL_OUTSIDE_ALLOWLIST", mm.index, `Glass material ${mm[0]} is restricted to LindoFloatingGlassBar`);
    }
  }

  // Redline #7: Raw SwiftUI Toggle outside LindoToggle.swift
  if (base !== "LindoToggle.swift") {
    const rawToggle = /\bToggle\s*\(/g;
    let tm;
    while ((tm = rawToggle.exec(text)) !== null) {
      add("Redline #7", "SWIFTUI_RAW_TOGGLE", tm.index, "Use LindoSwitch / LindoCheckbox instead of raw SwiftUI Toggle(");
    }
  }

  return violations;
}

export function runGuard(rootDir = ROOT) {
  const violations = [];
  const checks = [];

  function check(name, cond, detail, file = null) {
    checks.push({ name, ok: Boolean(cond), detail: cond ? "ok" : detail });
    if (!cond) {
      violations.push({
        rule: "SSOT Invariant",
        code: name.toUpperCase().replace(/[^A-Z0-9]+/g, "_"),
        severity: "error",
        file: file ?? "tokens/",
        line: 1,
        message: `${name}: ${detail}`,
      });
    }
  }

  // 1. Validate all JSON Token, Icon, ThemePack & Manifest files against strict $schemas
  let palette = null;
  let semantic = null;
  let foundation = null;
  let community = null;
  let iconsSource = null;
  let iconsCatalog = null;
  const loadedPacks = [];

  const schemaTargets = [
    { rel: "tokens/palette.tokens.json", schema: null, assign: (d) => (palette = d) },
    { rel: "tokens/semantic.tokens.json", schema: null, assign: (d) => (semantic = d) },
    { rel: "tokens/foundation.tokens.json", schema: null, assign: (d) => (foundation = d) },
    { rel: "tokens/community.tokens.json", schema: null, assign: (d) => (community = d) },
    { rel: "tokens/icons.source.json", schema: null, assign: (d) => (iconsSource = d) },
    {
      rel: "tokens/icons.catalog.json",
      schema: path.join(rootDir, "tokens/schemas/icons.catalog.schema.json"),
      assign: (d) => (iconsCatalog = d),
    },
    { rel: "specs/manifest.json", schema: null, assign: () => {} },
  ];

  for (const t of schemaTargets) {
    const full = path.join(rootDir, t.rel);
    try {
      const data = validateJsonFileWithSchema(full, t.schema);
      t.assign(data);
      check(`schema.${path.basename(t.rel)}`, true, "", t.rel);
    } catch (err) {
      check(`schema.${path.basename(t.rel)}`, false, err.message, t.rel);
    }
  }

  const packsDir = path.join(rootDir, "tokens/packs");
  const packSchemaPath = path.join(rootDir, "tokens/schemas/theme-pack.schema.json");
  if (fs.existsSync(packsDir)) {
    for (const f of fs.readdirSync(packsDir).filter((x) => x.endsWith(".pack.json")).sort()) {
      const rel = `tokens/packs/${f}`;
      try {
        const packData = validateJsonFileWithSchema(path.join(packsDir, f), packSchemaPath);
        loadedPacks.push(packData);
        check(`schema.pack.${f}`, true, "", rel);
      } catch (err) {
        check(`schema.pack.${f}`, false, err.message, rel);
      }
    }
  }

  // 2. Validate Token SSOT invariants (RGBA Verify-Never-Red, WCAG AA Contrast & Icon alignment)
  const catalogSet = new Set(Object.keys(iconsCatalog || {}));

  if (palette) {
    check("tokens.brandThemes.count", palette.brandThemes.length === 7, `expected 7 brand themes, got ${palette.brandThemes.length}`, "tokens/palette.tokens.json");
    check("tokens.presets.count", palette.colorSchemePresets.length === 3, `expected 3 presets, got ${palette.colorSchemePresets.length}`, "tokens/palette.tokens.json");

    // WCAG AA >= 4.5:1 contrast for inkPrimary/inkBody/inkSecondary/inkTertiary across palettes AND all ThemePacks
    const contrastFailures = [];
    const inkKeys = ["inkPrimary", "inkBody", "inkSecondary", "inkTertiary"];
    const checkSurfaceContrast = (label, s) => {
      for (const ik of inkKeys) {
        const rc = contrastRatio(s[ik], s.canvas);
        const re = contrastRatio(s[ik], s.elevatedSurface);
        if (rc < 4.5 || re < 4.5) {
          contrastFailures.push(`${label} ${ik} (${s[ik]}): canvas=${rc.toFixed(2)}, elevated=${re.toFixed(2)}`);
        }
      }
    };
    for (const mode of ["light", "dark"]) {
      for (const [presetKey, s] of Object.entries(palette.surfaces.standard[mode])) {
        checkSurfaceContrast(`standard.${mode}.${presetKey}`, s);
      }
      checkSurfaceContrast(`lightweight.${mode}`, palette.surfaces.lightweight[mode]);
      const baseDefault = palette.surfaces.standard[mode].lindo_default;
      for (const pack of loadedPacks) {
        const merged = { ...baseDefault, ...(pack.surface?.[mode] ?? {}) };
        checkSurfaceContrast(`pack.${pack.id}.${mode}`, merged);
      }
    }
    check("tokens.wcagAA.surfacesAndPacks", contrastFailures.length === 0, contrastFailures.join("; "), "tokens/palette.tokens.json");
  }

  if (semantic && palette) {
    const verifyFailures = checkVerifyNeverRed(semantic, palette, loadedPacks);
    check(
      "tokens.verifyNeverRed.rgba",
      verifyFailures.length === 0,
      verifyFailures.join("; "),
      "tokens/semantic.tokens.json"
    );

    // WCAG AA >= 4.5:1 contrast for verifyTint on verifyBg AND semantic status foregrounds on canvas/elevatedSurface across ALL presets & ThemePacks
    const semContrastFailures = [];
    const defaultBrand = palette.brandThemes[1] || palette.brandThemes[0];
    const checkSemanticModeSurface = (label, mode, s, packSem = null) => {
      const sem = { ...semantic[mode], ...(packSem ?? {}) };
      const vTint = resolveColorRefForCheck(sem.verifyTint, s, defaultBrand[mode], defaultBrand);
      const vBg = resolveColorRefForCheck(sem.verifyBg, s, defaultBrand[mode], defaultBrand);
      const vr = contrastRatio(vTint, vBg);
      if (vr < 4.5) {
        semContrastFailures.push(`${label} verifyTint (${vTint}) on verifyBg (${vBg}) = ${vr.toFixed(2)} < 4.50`);
      }
      for (const fk of ["danger", "warning", "success", "info"]) {
        const fg = resolveColorRefForCheck(sem[fk], s, defaultBrand[mode], defaultBrand);
        const rc = contrastRatio(fg, s.canvas);
        const re = contrastRatio(fg, s.elevatedSurface);
        const rs = contrastRatio(fg, s.subtleSurface);
        if (rc < 4.5 || re < 4.5 || rs < 4.5) {
          semContrastFailures.push(`${label} ${fk} (${fg}): canvas=${rc.toFixed(2)}, elevated=${re.toFixed(2)}, subtle=${rs.toFixed(2)}`);
        }
      }
    };
    for (const mode of ["light", "dark"]) {
      for (const [presetKey, s] of Object.entries(palette.surfaces.standard[mode])) {
        checkSemanticModeSurface(`standard.${mode}.${presetKey}`, mode, s);
      }
      checkSemanticModeSurface(`lightweight.${mode}`, mode, palette.surfaces.lightweight[mode]);
      const baseDefault = palette.surfaces.standard[mode].lindo_default;
      for (const pack of loadedPacks) {
        const merged = { ...baseDefault, ...(pack.surface?.[mode] ?? {}) };
        checkSemanticModeSurface(`pack.${pack.id}.${mode}`, mode, merged, pack.semantic?.[mode]);
      }
    }
    check(
      "tokens.wcagAA.semanticAndVerifyTint",
      semContrastFailures.length === 0,
      semContrastFailures.join("; "),
      "tokens/semantic.tokens.json"
    );
  }

  if (foundation) {
    check("tokens.captionMinSize", foundation.typography.roles.caption.size >= 11.5, "caption size must be >= 11.5", "tokens/foundation.tokens.json");
    check("tokens.mobileMinHitTarget", foundation.hitTarget.mobileMin >= 44, "mobile minimum hit target must be >= 44", "tokens/foundation.tokens.json");
    check("tokens.fontScalePresets.count", foundation.typography.fontScalePresets.length === 5, "expected 5 font scale presets", "tokens/foundation.tokens.json");
  }

  if (iconsSource) {
    check("tokens.icons.grid", iconsSource.grid === 24, "icon grid must be 24", "tokens/icons.source.json");
    const missingCoreIcons = [];
    for (const [group, names] of Object.entries(iconsSource.coreGroups || {})) {
      for (const name of names) {
        if (!catalogSet.has(name)) missingCoreIcons.push(`${group}.${name}`);
      }
    }
    check(
      "tokens.icons.coreGroupsAligned",
      missingCoreIcons.length === 0,
      `icons.source.json references names missing from icons.catalog.json: ${missingCoreIcons.join(", ")}`,
      "tokens/icons.source.json"
    );
  }

  if (community) {
    const missingCommunityIcons = [];
    for (const c of community.categories) {
      if (!catalogSet.has(c.iconName)) missingCommunityIcons.push(`category.${c.id}:${c.iconName}`);
    }
    for (const t of community.tags) {
      if (!catalogSet.has(t.iconName)) missingCommunityIcons.push(`tag.${t.id}:${t.iconName}`);
    }
    if (!catalogSet.has(community.defaultCategory.iconName)) {
      missingCommunityIcons.push(`defaultCategory:${community.defaultCategory.iconName}`);
    }
    if (!catalogSet.has(community.defaultTagIcon)) {
      missingCommunityIcons.push(`defaultTagIcon:${community.defaultTagIcon}`);
    }
    check(
      "tokens.community.iconsExist",
      missingCommunityIcons.length === 0,
      `community.tokens.json references missing icons: ${missingCommunityIcons.join(", ")}`,
      "tokens/community.tokens.json"
    );
  }

  // 3. Validate Component Registry completeness (MANDATORY sourcePath + non-empty props on every component)
  const registryPath = path.join(rootDir, "specs/component-registry.json");
  let registryErrors = 0;
  if (!fs.existsSync(registryPath)) {
    registryErrors++;
    violations.push({
      rule: "Registry",
      code: "REGISTRY_MISSING",
      severity: "error",
      file: "specs/component-registry.json",
      line: 1,
      message: "specs/component-registry.json missing",
    });
  } else {
    const registry = JSON.parse(fs.readFileSync(registryPath, "utf8"));
    const ids = new Set();
    check(
      "registry.nonEmpty",
      Array.isArray(registry.components) && registry.components.length >= 60,
      `expected >= 60 registered components, got ${registry.components?.length ?? 0}`,
      "specs/component-registry.json"
    );
    for (const c of registry.components || []) {
      if (ids.has(c.id)) {
        registryErrors++;
        violations.push({
          rule: "Registry",
          code: "REGISTRY_DUPLICATE_ID",
          severity: "error",
          file: "specs/component-registry.json",
          line: 1,
          message: `duplicate component id: ${c.id}`,
        });
      }
      ids.add(c.id);
      for (const p of ["webReact", "compose", "harmonyArkui", "iosSwiftui"]) {
        if (!c.platforms?.[p]?.symbol) {
          registryErrors++;
          violations.push({
            rule: "Registry",
            code: "REGISTRY_MISSING_SYMBOL",
            severity: "error",
            file: "specs/component-registry.json",
            line: 1,
            message: `component ${c.id} missing platform symbol for ${p}`,
          });
        }
        const spRel = c.platforms?.[p]?.sourcePath;
        if (!spRel || typeof spRel !== "string") {
          registryErrors++;
          violations.push({
            rule: "Registry",
            code: "REGISTRY_MISSING_SOURCE_PATH",
            severity: "error",
            file: "specs/component-registry.json",
            line: 1,
            message: `component ${c.id} missing mandatory sourcePath for ${p}`,
          });
        } else if (!fs.existsSync(path.join(rootDir, spRel))) {
          registryErrors++;
          violations.push({
            rule: "Registry",
            code: "REGISTRY_BROKEN_SOURCE_PATH",
            severity: "error",
            file: "specs/component-registry.json",
            line: 1,
            message: `component ${c.id} has non-existent sourcePath for ${p}: ${spRel}`,
          });
        }
      }
      if (!ZERO_PROP_COMPONENT_ALLOWLIST.has(c.id) && (!Array.isArray(c.props) || c.props.length === 0)) {
        registryErrors++;
        violations.push({
          rule: "Registry",
          code: "REGISTRY_EMPTY_PROPS",
          severity: "error",
          file: "specs/component-registry.json",
          line: 1,
          message: `component ${c.id} has empty props[]; run tooling/enrich-registry.mjs`,
        });
      }
      if (!Array.isArray(c.antiPatterns) || c.antiPatterns.length === 0) {
        registryErrors++;
        violations.push({
          rule: "Registry",
          code: "REGISTRY_MISSING_ANTIPATTERNS",
          severity: "error",
          file: "specs/component-registry.json",
          line: 1,
          message: `component ${c.id} missing antiPatterns`,
        });
      }
    }
    check(`registry.components(${ids.size})`, registryErrors === 0, `${registryErrors} registry error(s)`, "specs/component-registry.json");
    try {
      const liveRegistry = computeEnrichedRegistry(rootDir);
      check(
        "registry.inSyncWithSources",
        liveRegistry.inSync,
        "specs/component-registry.json drifted from live component sources/props; run `node tooling/enrich-registry.mjs`",
        "specs/component-registry.json"
      );
    } catch (err) {
      check("registry.inSyncWithSources", false, err.message, "specs/component-registry.json");
    }
  }

  // 4. Scan hand-written sources across all 4 platforms against all 8 Lindo design redlines
  const webFiles = walkFiles(path.join(rootDir, "packages/web-react/src"), [".ts", ".tsx", ".css"]).filter(
    (f) => !f.includes(`${path.sep}tokens${path.sep}`) && !f.includes(`${path.sep}__tests__${path.sep}`)
  );
  for (const file of webFiles) {
    violations.push(...scanWebSource(path.relative(rootDir, file), fs.readFileSync(file, "utf8")));
  }

  const composeFiles = walkFiles(path.join(rootDir, "packages/compose/src/commonMain"), [".kt"]).filter(
    (f) => !f.includes(`${path.sep}tokens${path.sep}`)
  );
  for (const file of composeFiles) {
    violations.push(...scanComposeSource(path.relative(rootDir, file), fs.readFileSync(file, "utf8")));
  }

  const arkFiles = walkFiles(path.join(rootDir, "packages/harmony-arkui/src"), [".ets"]).filter(
    (f) => !f.includes(`${path.sep}tokens${path.sep}`)
  );
  for (const file of arkFiles) {
    violations.push(...scanArkSource(path.relative(rootDir, file), fs.readFileSync(file, "utf8")));
  }

  const swiftFiles = walkFiles(path.join(rootDir, "packages/ios-swiftui/Sources/LindoUI"), [".swift"]).filter(
    (f) => !f.includes(`${path.sep}Tokens${path.sep}`)
  );
  for (const file of swiftFiles) {
    violations.push(...scanSwiftSource(path.relative(rootDir, file), fs.readFileSync(file, "utf8")));
  }

  const scannedCounts = {
    web: webFiles.length,
    compose: composeFiles.length,
    arkui: arkFiles.length,
    swiftui: swiftFiles.length,
  };
  checks.push({
    name: `redlineScan(web:${scannedCounts.web}, compose:${scannedCounts.compose}, arkui:${scannedCounts.arkui}, swiftui:${scannedCounts.swiftui})`,
    ok:
      violations.filter((v) => v.rule.startsWith("Redline") || v.rule === "ArkTS Strict" || v.rule === "KMP Purity")
        .length === 0,
    detail: "ok",
  });

  return {
    ok: violations.length === 0,
    violationCount: violations.length,
    scannedFiles: scannedCounts,
    checks,
    violations,
  };
}

function main() {
  const JSON_MODE = process.argv.includes("--json");
  const result = runGuard(ROOT);

  if (JSON_MODE) {
    console.log(JSON.stringify(result, null, 2));
    if (!result.ok) process.exit(1);
    return;
  }

  if (!result.ok) {
    console.error(`[lindo-ui guard] FAILED with ${result.violationCount} error(s):`);
    for (const v of result.violations) {
      console.error(`  - [${v.rule}] ${v.file}:${v.line} (${v.code}): ${v.message}`);
    }
    process.exit(1);
  }

  console.log(`[lindo-ui guard] PASS (${result.checks.map((c) => c.name).join(", ")})`);
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main();
}
