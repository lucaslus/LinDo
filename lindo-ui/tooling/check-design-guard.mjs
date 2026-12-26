#!/usr/bin/env node
/**
 * Lindo UI — Automated Design System & 9-Redline Guard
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
 *      is enforced above by Schema/Token/Registry checks; Redline #9 — borderless icons &
 *      icon buttons — is documented in AGENTS.md / README.md / 04-agent-playbook.md).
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

/**
 * String-aware balanced delimiter scanner (`(...)`, `{...}`, `[...]`).
 * Returns `{ start, end, inner }` for the block beginning at `openIndex`, or `null`.
 */
export function extractBalancedBlock(text, openIndex, openChar = "(", closeChar = ")") {
  if (openIndex < 0 || text[openIndex] !== openChar) return null;
  let depth = 0;
  let quote = null;
  for (let i = openIndex; i < text.length; i++) {
    const ch = text[i];
    if (quote) {
      if (ch === "\\") {
        i++;
        continue;
      }
      if (ch === quote) quote = null;
      continue;
    }
    if (ch === '"' || ch === "'" || ch === "`") {
      quote = ch;
    } else if (ch === openChar) {
      depth++;
    } else if (ch === closeChar) {
      depth--;
      if (depth === 0) {
        return { start: openIndex, end: i, inner: text.slice(openIndex + 1, i) };
      }
    }
  }
  return null;
}

function splitTopLevelParams(paramList) {
  const parts = [];
  let cur = "";
  let paren = 0;
  let brace = 0;
  let bracket = 0;
  let angle = 0;
  let quote = null;
  for (let i = 0; i < paramList.length; i++) {
    const ch = paramList[i];
    if (quote) {
      cur += ch;
      if (ch === "\\" && i + 1 < paramList.length) {
        cur += paramList[i + 1];
        i++;
        continue;
      }
      if (ch === quote) quote = null;
      continue;
    }
    if (ch === '"' || ch === "'" || ch === "`") {
      quote = ch;
      cur += ch;
    } else if (ch === "(") {
      paren++;
      cur += ch;
    } else if (ch === ")" && paren > 0) {
      paren--;
      cur += ch;
    } else if (ch === "{") {
      brace++;
      cur += ch;
    } else if (ch === "}" && brace > 0) {
      brace--;
      cur += ch;
    } else if (ch === "[") {
      bracket++;
      cur += ch;
    } else if (ch === "]" && bracket > 0) {
      bracket--;
      cur += ch;
    } else if (ch === "<") {
      angle++;
      cur += ch;
    } else if (ch === ">" && angle > 0) {
      angle--;
      cur += ch;
    } else if (ch === "," && paren === 0 && brace === 0 && bracket === 0 && angle === 0) {
      if (cur.trim()) parts.push(cur.trim());
      cur = "";
    } else {
      cur += ch;
    }
  }
  if (cur.trim()) parts.push(cur.trim());
  return parts;
}

/**
 * Extracts the union of top-level parameter names across all Kotlin `fun <Symbol>(...)`
 * declarations in a source file (supporting overloaded composables like `String` + `TextFieldValue`).
 */
export function extractKotlinParamsFromSource(rawSource, symbol) {
  const text = stripCommentsPreservingLines(rawSource);
  const params = new Set();
  const re = new RegExp(`\\bfun\\s+(?:<[^>]+>\\s+)?${symbol}\\s*\\(`, "g");
  let m;
  while ((m = re.exec(text)) !== null) {
    const openIdx = text.indexOf("(", m.index + m[0].length - 1);
    const block = extractBalancedBlock(text, openIdx, "(", ")");
    if (!block) continue;
    for (const part of splitTopLevelParams(block.inner)) {
      const cleaned = part.replace(/@[A-Za-z0-9_]+(?:\([^)]*\))?\s*/g, "").trim();
      const pm = /^(?:vararg\s+|noinline\s+|crossinline\s+)?([a-zA-Z_][a-zA-Z0-9_]*)\s*:/.exec(cleaned);
      if (pm) params.add(pm[1]);
    }
  }
  return params;
}

/**
 * Extracts public `@Prop`, `@Link`, `@BuilderParam`, `@ObjectLink`, and callback member names
 * from an ArkTS `export struct <Symbol> { ... }` declaration.
 */
export function extractArkStructPropsFromSource(rawSource, symbol) {
  const text = stripCommentsPreservingLines(rawSource);
  const props = new Set();
  const re = new RegExp(`\\bexport\\s+struct\\s+${symbol}\\b`, "g");
  let m;
  while ((m = re.exec(text)) !== null) {
    const openIdx = text.indexOf("{", m.index + m[0].length);
    const block = extractBalancedBlock(text, openIdx, "{", "}");
    if (!block) continue;
    let depth = 0;
    let paren = 0;
    let quote = null;
    for (const rawLine of block.inner.split("\n")) {
      if (depth === 0 && paren === 0 && !quote) {
        const line = rawLine.trim();
        if (
          line.length > 0 &&
          !line.startsWith("private ") &&
          !line.startsWith("@State") &&
          !line.startsWith("@Consume") &&
          !line.startsWith("@Provide") &&
          !line.startsWith("@Builder ") &&
          line !== "@Builder" &&
          !line.startsWith("build(") &&
          !line.startsWith("aboutTo")
        ) {
          const stripped = line.replace(/(?:@[A-Za-z0-9_]+(?:\([^)]*\))?\s*)+/g, "").trim();
          const pm = /^(?:readonly\s+)?([a-zA-Z_][a-zA-Z0-9_]*)\s*\??\s*:/.exec(stripped);
          if (pm) props.add(pm[1]);
        }
      }
      for (let i = 0; i < rawLine.length; i++) {
        const ch = rawLine[i];
        if (quote) {
          if (ch === "\\") {
            i++;
            continue;
          }
          if (ch === quote) quote = null;
          continue;
        }
        if (ch === '"' || ch === "'" || ch === "`") quote = ch;
        else if (ch === "{") depth++;
        else if (ch === "}" && depth > 0) depth--;
        else if (ch === "(") paren++;
        else if (ch === ")" && paren > 0) paren--;
      }
    }
  }
  return props;
}

/**
 * Extracts public stored property names and the union of `public init(...)` parameter labels
 * from a Swift `public struct|class|extension <Symbol>` declaration.
 */
export function extractSwiftInitParamsFromSource(rawSource, symbol) {
  const text = stripCommentsPreservingLines(rawSource);
  const params = new Set();
  const declRe = new RegExp(`\\bpublic\\s+(?:struct|class|extension)\\s+${symbol}\\b`, "g");
  let m;
  while ((m = declRe.exec(text)) !== null) {
    const openIdx = text.indexOf("{", m.index + m[0].length);
    const block = extractBalancedBlock(text, openIdx, "{", "}");
    if (!block) continue;
    const body = block.inner;

    // 1. Public stored properties (`public let/var name:`)
    const propRe = /\bpublic\s+(?:let|var)\s+([a-zA-Z_][a-zA-Z0-9_]*)\s*:/g;
    let pm;
    while ((pm = propRe.exec(body)) !== null) {
      params.add(pm[1]);
    }

    // 2. All `public init(...)` parameter labels + internal names
    const initRe = /\bpublic\s+init\s*\(/g;
    let im;
    while ((im = initRe.exec(body)) !== null) {
      const pOpen = body.indexOf("(", im.index + im[0].length - 1);
      const pBlock = extractBalancedBlock(body, pOpen, "(", ")");
      if (!pBlock) continue;
      for (const part of splitTopLevelParams(pBlock.inner)) {
        const cleaned = part.replace(/@[A-Za-z0-9_]+(?:\([^)]*\))?\s*/g, "").trim();
        const sig = /^([a-zA-Z_][a-zA-Z0-9_]*)(?:\s+([a-zA-Z_][a-zA-Z0-9_]*))?\s*:/.exec(cleaned);
        if (sig) {
          if (sig[1] && sig[1] !== "_") params.add(sig[1]);
          if (sig[2] && sig[2] !== "_") params.add(sig[2]);
        }
      }
    }
  }
  return params;
}

/**
 * Canonical cross-platform prop parity contracts protecting previously drifted & Wave 1 P0 props.
 * Each entry maps a semantic prop capability to the accepted idiomatic name(s) on each platform.
 */
export const CROSS_PLATFORM_PROP_CONTRACTS = [
  {
    id: "LD-EXTERNAL-LINK",
    props: [{ name: "tier", webReact: ["tier"], compose: ["tier"], harmonyArkui: ["tier"], iosSwiftui: ["tier"] }],
  },
  {
    id: "LD-REFRESH-BTN",
    props: [
      { name: "keepSpinOnReduceMotion", webReact: ["keepSpinOnReduceMotion"], compose: ["keepSpinOnReduceMotion"], harmonyArkui: ["keepSpinOnReduceMotion"], iosSwiftui: ["keepSpinOnReduceMotion"] },
      { name: "resetKey", webReact: ["resetKey"], compose: ["resetKey"], harmonyArkui: ["resetKey"], iosSwiftui: ["resetKey"] },
      { name: "size", webReact: ["size"], compose: ["size"], harmonyArkui: ["buttonSize", "size"], iosSwiftui: ["size"] },
    ],
  },
  {
    id: "LD-COMMAND-SEARCH",
    props: [
      { name: "hideCloseButton", webReact: ["hideCloseButton"], compose: ["hideCloseButton"], harmonyArkui: ["hideCloseButton"], iosSwiftui: ["hideCloseButton"] },
      { name: "ariaLabel", webReact: ["ariaLabel"], compose: ["ariaLabel"], harmonyArkui: ["ariaLabel"], iosSwiftui: ["ariaLabel"] },
    ],
  },
  {
    id: "LD-CONTENT-BLOCK",
    props: [
      { name: "trailing", webReact: ["trailing"], compose: ["trailing"], harmonyArkui: ["trailing", "hasTrailing", "trailingSlot"], iosSwiftui: ["trailing"] },
      { name: "expanded", webReact: ["expanded"], compose: ["expanded"], harmonyArkui: ["expanded"], iosSwiftui: ["expanded"] },
    ],
  },
  {
    id: "LD-MODAL",
    props: [
      { name: "padding", webReact: ["padding"], compose: ["padding"], harmonyArkui: ["padding", "contentPadding"], iosSwiftui: ["padding"] },
      { name: "busy", webReact: ["busy"], compose: ["busy"], harmonyArkui: ["busy"], iosSwiftui: ["busy"] },
    ],
  },
  {
    id: "LD-SEGMENT",
    props: [
      { name: "wrap", webReact: ["wrap"], compose: ["wrap"], harmonyArkui: ["wrap"], iosSwiftui: ["wrap"] },
      { name: "layout", webReact: ["layout"], compose: ["layout"], harmonyArkui: ["layout"], iosSwiftui: ["layout"] },
    ],
  },
  {
    id: "LD-SETTING-EXPAND",
    props: [
      { name: "expanded", webReact: ["expanded"], compose: ["expanded"], harmonyArkui: ["expanded"], iosSwiftui: ["expanded"] },
      { name: "onExpandedChange", webReact: ["onExpandedChange"], compose: ["onExpandedChange"], harmonyArkui: ["onExpandedChange"], iosSwiftui: ["onExpandedChange"] },
    ],
  },
  {
    id: "LD-TABS",
    props: [
      { name: "leading", webReact: ["leading"], compose: ["leading"], harmonyArkui: ["leading", "hasLeading", "leadingSlot"], iosSwiftui: ["leading"] },
      { name: "ariaLabel", webReact: ["ariaLabel"], compose: ["ariaLabel"], harmonyArkui: ["ariaLabel"], iosSwiftui: ["ariaLabel"] },
    ],
  },
  {
    id: "LD-FLOOR-BAR",
    props: [
      { name: "extraActions", webReact: ["extraActions"], compose: ["extraActions"], harmonyArkui: ["extraActions", "hasExtraActions", "extraActionsSlot"], iosSwiftui: ["extraActions"] },
    ],
  },
  {
    id: "LD-TOPIC-ROW",
    props: [
      { name: "onSelectCategory", webReact: ["onSelectCategory"], compose: ["onSelectCategory"], harmonyArkui: ["onSelectCategory"], iosSwiftui: ["onSelectCategory"] },
      { name: "onSelectTag", webReact: ["onSelectTag"], compose: ["onSelectTag"], harmonyArkui: ["onSelectTag"], iosSwiftui: ["onSelectTag"] },
      { name: "readDimmed", webReact: ["readDimmed"], compose: ["readDimmed"], harmonyArkui: ["readDimmed"], iosSwiftui: ["readDimmed"] },
    ],
  },
  {
    id: "LD-TEXTAREA",
    props: [
      { name: "onQuickSubmit", webReact: ["onQuickSubmit"], compose: ["onQuickSubmit"], harmonyArkui: ["onQuickSubmit"], iosSwiftui: ["onQuickSubmit"] },
    ],
  },
  {
    id: "LD-STATUS-BANNER",
    props: [
      { name: "action", webReact: ["action"], compose: ["action"], harmonyArkui: ["action", "hasActionSlot", "actionSlot"], iosSwiftui: ["action"] },
    ],
  },
  {
    id: "LD-EMPTY",
    props: [
      { name: "illustration", webReact: ["illustration"], compose: ["illustration"], harmonyArkui: ["illustration", "hasIllustration", "illustrationSlot"], iosSwiftui: ["illustration"] },
    ],
  },
  {
    id: "LD-BOOST-PILL",
    props: [
      { name: "avatarSlot", webReact: ["avatarSlot", "avatarContent"], compose: ["avatarContent", "avatarSlot"], harmonyArkui: ["avatarSlot", "hasAvatarSlot", "avatarContent"], iosSwiftui: ["avatarContent", "avatarSlot"] },
    ],
  },
  {
    id: "LD-PROGRESS",
    props: [
      { name: "progress", webReact: ["progress"], compose: ["progress"], harmonyArkui: ["progress"], iosSwiftui: ["progress"] },
      { name: "tone", webReact: ["tone"], compose: ["tone"], harmonyArkui: ["tone"], iosSwiftui: ["tone"] },
      { name: "showPercent", webReact: ["showPercent"], compose: ["showPercent"], harmonyArkui: ["showPercent"], iosSwiftui: ["showPercent"] },
    ],
  },
  {
    id: "LD-FORMAT-TOOLBAR",
    props: [
      { name: "items", webReact: ["items"], compose: ["items"], harmonyArkui: ["items"], iosSwiftui: ["items"] },
      { name: "layout", webReact: ["layout"], compose: ["layout"], harmonyArkui: ["layout"], iosSwiftui: ["layout"] },
      { name: "activeIds", webReact: ["activeIds"], compose: ["activeIds"], harmonyArkui: ["activeIds"], iosSwiftui: ["activeIds"] },
      { name: "onAction", webReact: ["onAction"], compose: ["onAction"], harmonyArkui: ["onAction"], iosSwiftui: ["onAction"] },
    ],
  },
  {
    id: "LD-UPLOAD-STATUS",
    props: [
      { name: "status", webReact: ["status"], compose: ["status"], harmonyArkui: ["status"], iosSwiftui: ["status"] },
      { name: "fileName", webReact: ["fileName"], compose: ["fileName"], harmonyArkui: ["fileName"], iosSwiftui: ["fileName"] },
      { name: "progress", webReact: ["progress"], compose: ["progress"], harmonyArkui: ["progress"], iosSwiftui: ["progress"] },
      { name: "onRetry", webReact: ["onRetry"], compose: ["onRetry"], harmonyArkui: ["onRetry"], iosSwiftui: ["onRetry"] },
    ],
  },
  {
    id: "LD-FULLSCREEN-PAGE",
    props: [
      { name: "onBack", webReact: ["onBack"], compose: ["onBack"], harmonyArkui: ["onBack"], iosSwiftui: ["onBack"] },
      { name: "imePadding", webReact: ["imePadding"], compose: ["imePadding"], harmonyArkui: ["imePadding"], iosSwiftui: ["imePadding"] },
    ],
  },
  {
    id: "LD-BOTTOM-NAV",
    props: [
      { name: "items", webReact: ["items"], compose: ["items"], harmonyArkui: ["items"], iosSwiftui: ["items"] },
      { name: "activeKey", webReact: ["activeKey"], compose: ["activeKey"], harmonyArkui: ["activeKey"], iosSwiftui: ["activeKey"] },
      { name: "lightweightFlat", webReact: ["lightweightFlat"], compose: ["lightweightFlat"], harmonyArkui: ["lightweightFlat"], iosSwiftui: ["lightweightFlat"] },
    ],
  },
  {
    id: "LD-USER-LOCKUP",
    props: [
      { name: "displayName", webReact: ["displayName"], compose: ["displayName"], harmonyArkui: ["displayName"], iosSwiftui: ["displayName"] },
      { name: "username", webReact: ["username"], compose: ["username"], harmonyArkui: ["username"], iosSwiftui: ["username"] },
      { name: "variant", webReact: ["variant"], compose: ["variant"], harmonyArkui: ["variant"], iosSwiftui: ["variant"] },
      { name: "copyableHandle", webReact: ["copyableHandle"], compose: ["copyableHandle"], harmonyArkui: ["copyableHandle"], iosSwiftui: ["copyableHandle"] },
    ],
  },
  // Wave 2 (v0.3) 16 P1 Cross-Platform Parity Contracts
  {
    id: "LD-FLOOR-SCRUBBER",
    props: [
      { name: "currentFloor", webReact: ["currentFloor"], compose: ["currentFloor"], harmonyArkui: ["currentFloor"], iosSwiftui: ["currentFloor"] },
      { name: "totalFloors", webReact: ["totalFloors"], compose: ["totalFloors"], harmonyArkui: ["totalFloors"], iosSwiftui: ["totalFloors"] },
      { name: "onJumpToFloor", webReact: ["onJumpToFloor"], compose: ["onJumpToFloor"], harmonyArkui: ["onJumpToFloor"], iosSwiftui: ["onJumpToFloor"] },
      { name: "variant", webReact: ["variant"], compose: ["variant"], harmonyArkui: ["variant"], iosSwiftui: ["variant"] },
    ],
  },
  {
    id: "LD-OPEN-TABS",
    props: [
      { name: "items", webReact: ["items"], compose: ["items"], harmonyArkui: ["items"], iosSwiftui: ["items"] },
      { name: "activeId", webReact: ["activeId"], compose: ["activeId"], harmonyArkui: ["activeId"], iosSwiftui: ["activeId"] },
      { name: "onSelect", webReact: ["onSelect"], compose: ["onSelect"], harmonyArkui: ["onSelect"], iosSwiftui: ["onSelect"] },
      { name: "onClose", webReact: ["onClose"], compose: ["onClose"], harmonyArkui: ["onClose"], iosSwiftui: ["onClose"] },
    ],
  },
  {
    id: "LD-POLL-CARD",
    props: [
      { name: "options", webReact: ["options"], compose: ["options"], harmonyArkui: ["options"], iosSwiftui: ["options"] },
      { name: "selectedIds", webReact: ["selectedIds"], compose: ["selectedIds"], harmonyArkui: ["selectedIds"], iosSwiftui: ["selectedIds"] },
      { name: "onToggleOption", webReact: ["onToggleOption"], compose: ["onToggleOption"], harmonyArkui: ["onToggleOption"], iosSwiftui: ["onToggleOption"] },
      { name: "multiple", webReact: ["multiple"], compose: ["multiple"], harmonyArkui: ["multiple"], iosSwiftui: ["multiple"] },
    ],
  },
  {
    id: "LD-EMOJI-PICKER",
    props: [
      { name: "groups", webReact: ["groups"], compose: ["groups"], harmonyArkui: ["groups"], iosSwiftui: ["groups"] },
      { name: "onSelect", webReact: ["onSelect"], compose: ["onSelect"], harmonyArkui: ["onSelect"], iosSwiftui: ["onSelect"] },
      { name: "showSearch", webReact: ["showSearch"], compose: ["showSearch"], harmonyArkui: ["showSearch"], iosSwiftui: ["showSearch"] },
    ],
  },
  {
    id: "LD-INLINE-QUOTE",
    props: [
      { name: "authorName", webReact: ["authorName"], compose: ["authorName"], harmonyArkui: ["authorName"], iosSwiftui: ["authorName"] },
      { name: "excerpt", webReact: ["excerpt"], compose: ["excerpt"], harmonyArkui: ["excerpt"], iosSwiftui: ["excerpt"] },
      { name: "expanded", webReact: ["expanded"], compose: ["expanded"], harmonyArkui: ["expanded"], iosSwiftui: ["expanded"] },
      { name: "onJumpToSource", webReact: ["onJumpToSource"], compose: ["onJumpToSource"], harmonyArkui: ["onJumpToSource"], iosSwiftui: ["onJumpToSource"] },
    ],
  },
  {
    id: "LD-CHAT-BUBBLE",
    props: [
      { name: "isOwn", webReact: ["isOwn"], compose: ["isOwn"], harmonyArkui: ["isOwn"], iosSwiftui: ["isOwn"] },
      { name: "groupedWithPrevious", webReact: ["groupedWithPrevious"], compose: ["groupedWithPrevious"], harmonyArkui: ["groupedWithPrevious"], iosSwiftui: ["groupedWithPrevious"] },
      { name: "dateSeparator", webReact: ["dateSeparator"], compose: ["dateSeparator"], harmonyArkui: ["dateSeparator"], iosSwiftui: ["dateSeparator"] },
      { name: "onReply", webReact: ["onReply"], compose: ["onReply"], harmonyArkui: ["onReply"], iosSwiftui: ["onReply"] },
    ],
  },
  {
    id: "LD-CHAT-COMPOSER",
    props: [
      { name: "value", webReact: ["value"], compose: ["value"], harmonyArkui: ["value"], iosSwiftui: ["value"] },
      { name: "onChange", webReact: ["onChange"], compose: ["onChange", "onValueChange"], harmonyArkui: ["onChange"], iosSwiftui: ["onChange", "value"] },
      { name: "onSend", webReact: ["onSend"], compose: ["onSend"], harmonyArkui: ["onSend"], iosSwiftui: ["onSend"] },
      { name: "sending", webReact: ["sending"], compose: ["sending"], harmonyArkui: ["sending"], iosSwiftui: ["sending"] },
    ],
  },
  {
    id: "LD-NEW-ITEMS-PILL",
    props: [
      { name: "label", webReact: ["label"], compose: ["label"], harmonyArkui: ["label"], iosSwiftui: ["label"] },
      { name: "direction", webReact: ["direction"], compose: ["direction"], harmonyArkui: ["arrowDirection", "direction"], iosSwiftui: ["direction"] },
      { name: "bottomClearance", webReact: ["bottomClearance"], compose: ["bottomClearance"], harmonyArkui: ["bottomClearance"], iosSwiftui: ["bottomClearance"] },
      { name: "onClick", webReact: ["onClick"], compose: ["onClick"], harmonyArkui: ["onAction", "onClick"], iosSwiftui: ["onClick", "action"] },
    ],
  },
  {
    id: "LD-TAG-MULTI-INPUT",
    props: [
      { name: "tags", webReact: ["tags"], compose: ["tags"], harmonyArkui: ["tags"], iosSwiftui: ["tags"] },
      { name: "onChange", webReact: ["onChange"], compose: ["onChange", "onTagsChange"], harmonyArkui: ["onChange"], iosSwiftui: ["onChange", "tags"] },
      { name: "suggestions", webReact: ["suggestions"], compose: ["suggestions"], harmonyArkui: ["suggestions"], iosSwiftui: ["suggestions"] },
      { name: "maxTags", webReact: ["maxTags"], compose: ["maxTags"], harmonyArkui: ["maxTags"], iosSwiftui: ["maxTags"] },
    ],
  },
  {
    id: "LD-TYPOGRAPHY-PANEL",
    props: [
      { name: "fontFamily", webReact: ["fontFamily"], compose: ["fontFamily"], harmonyArkui: ["fontFamily"], iosSwiftui: ["fontFamily"] },
      { name: "fontStep", webReact: ["fontStep"], compose: ["fontStep"], harmonyArkui: ["fontStep"], iosSwiftui: ["fontStep"] },
      { name: "readingWidth", webReact: ["readingWidth"], compose: ["readingWidth"], harmonyArkui: ["readingWidth"], iosSwiftui: ["readingWidth"] },
      { name: "paperTheme", webReact: ["paperTheme"], compose: ["paperTheme"], harmonyArkui: ["paperTheme"], iosSwiftui: ["paperTheme"] },
    ],
  },
  {
    id: "LD-TOC-PANEL",
    props: [
      { name: "headings", webReact: ["headings"], compose: ["headings"], harmonyArkui: ["headings"], iosSwiftui: ["headings"] },
      { name: "activeId", webReact: ["activeId"], compose: ["activeId"], harmonyArkui: ["activeId"], iosSwiftui: ["activeId"] },
      { name: "onSelect", webReact: ["onSelect"], compose: ["onSelect"], harmonyArkui: ["onSelect"], iosSwiftui: ["onSelect"] },
    ],
  },
  {
    id: "LD-REVISION-DIFF",
    props: [
      { name: "currentVersion", webReact: ["currentVersion"], compose: ["currentVersion"], harmonyArkui: ["currentVersion"], iosSwiftui: ["currentVersion"] },
      { name: "totalVersions", webReact: ["totalVersions"], compose: ["totalVersions"], harmonyArkui: ["totalVersions"], iosSwiftui: ["totalVersions"] },
      { name: "onVersionChange", webReact: ["onVersionChange"], compose: ["onVersionChange"], harmonyArkui: ["onVersionChange"], iosSwiftui: ["onVersionChange"] },
      { name: "bodyDiff", webReact: ["bodyDiff"], compose: ["bodyDiff"], harmonyArkui: ["bodyDiff"], iosSwiftui: ["bodyDiff"] },
    ],
  },
  {
    id: "LD-SUGGESTION-STRIP",
    props: [
      { name: "items", webReact: ["items"], compose: ["items"], harmonyArkui: ["items"], iosSwiftui: ["items"] },
      { name: "activeIndex", webReact: ["activeIndex"], compose: ["activeIndex"], harmonyArkui: ["activeIndex"], iosSwiftui: ["activeIndex"] },
      { name: "onSelect", webReact: ["onSelect"], compose: ["onSelect"], harmonyArkui: ["onSelect"], iosSwiftui: ["onSelect"] },
      { name: "presentation", webReact: ["presentation"], compose: ["presentation"], harmonyArkui: ["presentation"], iosSwiftui: ["presentation"] },
    ],
  },
  {
    id: "LD-DATA-TABLE",
    props: [
      { name: "columns", webReact: ["columns"], compose: ["columns"], harmonyArkui: ["columns"], iosSwiftui: ["columns"] },
      { name: "rows", webReact: ["rows"], compose: ["rows"], harmonyArkui: ["rows"], iosSwiftui: ["rows"] },
      { name: "dense", webReact: ["dense"], compose: ["dense"], harmonyArkui: ["dense"], iosSwiftui: ["dense"] },
    ],
  },
  {
    id: "LD-ACCORDION",
    props: [
      { name: "items", webReact: ["items"], compose: ["items"], harmonyArkui: ["items"], iosSwiftui: ["items"] },
      { name: "expandedKeys", webReact: ["expandedKeys"], compose: ["expandedKeys"], harmonyArkui: ["expandedKeys"], iosSwiftui: ["expandedKeys"] },
      { name: "allowMultiple", webReact: ["allowMultiple"], compose: ["allowMultiple"], harmonyArkui: ["allowMultiple"], iosSwiftui: ["allowMultiple"] },
    ],
  },
  {
    id: "LD-POST-HEADER",
    props: [
      { name: "authorName", webReact: ["authorName"], compose: ["authorName"], harmonyArkui: ["authorName"], iosSwiftui: ["authorName"] },
      { name: "floorNumber", webReact: ["floorNumber"], compose: ["floorNumber"], harmonyArkui: ["floorNumber"], iosSwiftui: ["floorNumber"] },
      { name: "timestamp", webReact: ["timestamp"], compose: ["timestamp"], harmonyArkui: ["timestamp"], iosSwiftui: ["timestamp"] },
      { name: "isOp", webReact: ["isOp"], compose: ["isOp"], harmonyArkui: ["isOp"], iosSwiftui: ["isOp"] },
    ],
  },
  // Wave 3 (v0.4) 15 P2 Cross-Platform Parity Contracts (total 51 contracts)
  {
    id: "LD-FIND-BAR",
    props: [
      { name: "query", webReact: ["query"], compose: ["query"], harmonyArkui: ["query"], iosSwiftui: ["query"] },
      { name: "onQueryChange", webReact: ["onQueryChange"], compose: ["onQueryChange"], harmonyArkui: ["onQueryChange"], iosSwiftui: ["onQueryChange", "query"] },
      { name: "onPrev", webReact: ["onPrev"], compose: ["onPrev"], harmonyArkui: ["onPrev"], iosSwiftui: ["onPrev"] },
      { name: "onNext", webReact: ["onNext"], compose: ["onNext"], harmonyArkui: ["onNext"], iosSwiftui: ["onNext"] },
      { name: "onClose", webReact: ["onClose"], compose: ["onClose"], harmonyArkui: ["onClose"], iosSwiftui: ["onClose"] },
    ],
  },
  {
    id: "LD-GLASS-BAR",
    props: [
      { name: "compactPadding", webReact: ["compactPadding"], compose: ["compactPadding"], harmonyArkui: ["compactPadding"], iosSwiftui: ["compactPadding"] },
    ],
  },
  {
    id: "LD-SIDE-RAIL",
    props: [
      { name: "items", webReact: ["items"], compose: ["items"], harmonyArkui: ["items"], iosSwiftui: ["items"] },
      { name: "activeKey", webReact: ["activeKey"], compose: ["activeKey"], harmonyArkui: ["activeKey"], iosSwiftui: ["activeKey"] },
      { name: "onSelect", webReact: ["onSelect"], compose: ["onSelect"], harmonyArkui: ["onSelect"], iosSwiftui: ["onSelect"] },
      { name: "collapsed", webReact: ["collapsed"], compose: ["collapsed"], harmonyArkui: ["collapsed"], iosSwiftui: ["collapsed"] },
      { name: "layout", webReact: ["layout"], compose: ["layout"], harmonyArkui: ["layout"], iosSwiftui: ["layout"] },
      { name: "primaryAction", webReact: ["primaryAction"], compose: ["primaryAction"], harmonyArkui: ["hasPrimaryAction"], iosSwiftui: ["primaryAction"] },
    ],
  },
  {
    id: "LD-EDGE-FAB",
    props: [
      { name: "edge", webReact: ["edge"], compose: ["edge"], harmonyArkui: ["edge"], iosSwiftui: ["edge"] },
      { name: "yRatio", webReact: ["yRatio"], compose: ["yRatio"], harmonyArkui: ["yRatio"], iosSwiftui: ["yRatio"] },
      { name: "onClick", webReact: ["onClick"], compose: ["onClick"], harmonyArkui: ["onAction", "onClick"], iosSwiftui: ["onClick", "action"] },
      { name: "lightweightFlat", webReact: ["lightweightFlat"], compose: ["lightweightFlat"], harmonyArkui: ["lightweightFlat"], iosSwiftui: ["lightweightFlat"] },
    ],
  },
  {
    id: "LD-PINNED-BAR",
    props: [
      { name: "items", webReact: ["items"], compose: ["items"], harmonyArkui: ["items"], iosSwiftui: ["items"] },
      { name: "onSelect", webReact: ["onSelect"], compose: ["onSelect"], harmonyArkui: ["onSelect"], iosSwiftui: ["onSelect"] },
      { name: "expanded", webReact: ["expanded"], compose: ["expanded"], harmonyArkui: ["expanded"], iosSwiftui: ["expanded"] },
    ],
  },
  {
    id: "LD-EARLIER-DIVIDER",
    props: [
      { name: "state", webReact: ["state"], compose: ["state"], harmonyArkui: ["state", "loadState"], iosSwiftui: ["state"] },
      { name: "delayMs", webReact: ["delayMs"], compose: ["delayMs"], harmonyArkui: ["delayMs"], iosSwiftui: ["delayMs"] },
      { name: "onLoadEarlier", webReact: ["onLoadEarlier"], compose: ["onLoadEarlier"], harmonyArkui: ["onLoadEarlier"], iosSwiftui: ["onLoadEarlier"] },
      { name: "onRetry", webReact: ["onRetry"], compose: ["onRetry"], harmonyArkui: ["onRetry"], iosSwiftui: ["onRetry"] },
    ],
  },
  {
    id: "LD-PULL-REFRESH",
    props: [
      { name: "refreshing", webReact: ["refreshing"], compose: ["refreshing"], harmonyArkui: ["refreshing"], iosSwiftui: ["refreshing"] },
      { name: "onRefresh", webReact: ["onRefresh"], compose: ["onRefresh"], harmonyArkui: ["onRefresh"], iosSwiftui: ["onRefresh"] },
      { name: "deadZonePx", webReact: ["deadZonePx"], compose: ["deadZonePx", "deadZoneDp"], harmonyArkui: ["deadZonePx", "deadZoneVp"], iosSwiftui: ["deadZonePx", "deadZonePt"] },
      { name: "thresholdPx", webReact: ["thresholdPx"], compose: ["thresholdPx", "thresholdDp"], harmonyArkui: ["thresholdPx", "thresholdVp"], iosSwiftui: ["thresholdPx", "thresholdPt"] },
    ],
  },
  {
    id: "LD-DATE-RANGE-BAR",
    props: [
      { name: "afterIso", webReact: ["afterIso"], compose: ["afterIso"], harmonyArkui: ["afterIso"], iosSwiftui: ["afterIso"] },
      { name: "beforeIso", webReact: ["beforeIso"], compose: ["beforeIso"], harmonyArkui: ["beforeIso"], iosSwiftui: ["beforeIso"] },
      { name: "onApply", webReact: ["onApply"], compose: ["onApply"], harmonyArkui: ["onApply"], iosSwiftui: ["onApply"] },
      { name: "presets", webReact: ["presets"], compose: ["presets"], harmonyArkui: ["presets"], iosSwiftui: ["presets"] },
    ],
  },
  {
    id: "LD-TOPIC-MAP",
    props: [
      { name: "metrics", webReact: ["metrics"], compose: ["metrics"], harmonyArkui: ["metrics"], iosSwiftui: ["metrics"] },
      { name: "participants", webReact: ["participants"], compose: ["participants"], harmonyArkui: ["participants"], iosSwiftui: ["participants"] },
      { name: "links", webReact: ["links"], compose: ["links"], harmonyArkui: ["links"], iosSwiftui: ["links"] },
    ],
  },
  {
    id: "LD-ACTION-SHEET",
    props: [
      { name: "open", webReact: ["open"], compose: ["open"], harmonyArkui: ["open"], iosSwiftui: ["open"] },
      { name: "onClose", webReact: ["onClose"], compose: ["onDismiss", "onClose"], harmonyArkui: ["onDismiss", "onClose"], iosSwiftui: ["onDismiss", "onClose"] },
      { name: "items", webReact: ["items"], compose: ["items"], harmonyArkui: ["items"], iosSwiftui: ["items"] },
      { name: "closeOnAction", webReact: ["closeOnAction"], compose: ["closeOnAction"], harmonyArkui: ["closeOnAction"], iosSwiftui: ["closeOnAction"] },
    ],
  },
  {
    id: "LD-REACTION-PICKER",
    props: [
      { name: "options", webReact: ["options"], compose: ["options"], harmonyArkui: ["options"], iosSwiftui: ["options"] },
      { name: "selectedId", webReact: ["selectedId"], compose: ["selectedId"], harmonyArkui: ["selectedId"], iosSwiftui: ["selectedId"] },
      { name: "onSelect", webReact: ["onSelect"], compose: ["onSelect"], harmonyArkui: ["onSelect"], iosSwiftui: ["onSelect"] },
    ],
  },
  {
    id: "LD-ATTACHMENT-CARD",
    props: [
      { name: "kind", webReact: ["kind"], compose: ["kind"], harmonyArkui: ["kind"], iosSwiftui: ["kind"] },
      { name: "fileName", webReact: ["fileName"], compose: ["fileName"], harmonyArkui: ["fileName"], iosSwiftui: ["fileName"] },
      { name: "state", webReact: ["state"], compose: ["state"], harmonyArkui: ["state", "attachmentState"], iosSwiftui: ["state"] },
      { name: "onRetry", webReact: ["onRetry"], compose: ["onRetry"], harmonyArkui: ["onRetry"], iosSwiftui: ["onRetry"] },
    ],
  },
  {
    id: "LD-INLINE-CONFIRM",
    props: [
      { name: "message", webReact: ["message"], compose: ["message"], harmonyArkui: ["message"], iosSwiftui: ["message"] },
      { name: "destructive", webReact: ["destructive"], compose: ["destructive"], harmonyArkui: ["destructive"], iosSwiftui: ["destructive"] },
      { name: "onConfirm", webReact: ["onConfirm"], compose: ["onConfirm"], harmonyArkui: ["onConfirm"], iosSwiftui: ["onConfirm"] },
      { name: "onCancel", webReact: ["onCancel"], compose: ["onCancel"], harmonyArkui: ["onCancel"], iosSwiftui: ["onCancel"] },
    ],
  },
  {
    id: "LD-ACTIVITY-ROW",
    props: [
      { name: "title", webReact: ["title"], compose: ["title"], harmonyArkui: ["title"], iosSwiftui: ["title"] },
      { name: "metaText", webReact: ["metaText"], compose: ["metaText"], harmonyArkui: ["metaText"], iosSwiftui: ["metaText"] },
      { name: "excerpt", webReact: ["excerpt"], compose: ["excerpt"], harmonyArkui: ["excerpt"], iosSwiftui: ["excerpt"] },
      { name: "unread", webReact: ["unread"], compose: ["unread"], harmonyArkui: ["unread"], iosSwiftui: ["unread"] },
    ],
  },
  {
    id: "LD-QUICK-TILE",
    props: [
      { name: "title", webReact: ["title"], compose: ["title"], harmonyArkui: ["title"], iosSwiftui: ["title"] },
      { name: "icon", webReact: ["icon"], compose: ["icon", "iconName"], harmonyArkui: ["icon", "iconName"], iosSwiftui: ["icon", "iconName"] },
      { name: "locked", webReact: ["locked"], compose: ["locked"], harmonyArkui: ["locked"], iosSwiftui: ["locked"] },
      { name: "accented", webReact: ["accented"], compose: ["accented"], harmonyArkui: ["accented"], iosSwiftui: ["accented"] },
    ],
  },
  {
    id: "LD-SHORTCUT-GUIDE",
    props: [
      { name: "groups", webReact: ["groups"], compose: ["groups"], harmonyArkui: ["groups"], iosSwiftui: ["groups"] },
      { name: "columns", webReact: ["columns"], compose: ["columns"], harmonyArkui: ["columns"], iosSwiftui: ["columns"] },
    ],
  },
];

/**
 * Verifies cross-platform prop parity for registered components against `contracts`.
 * Only evaluates components present in `registry.components` with existing source files.
 */
export function checkCrossPlatformPropParity(rootDir, registry, contracts = CROSS_PLATFORM_PROP_CONTRACTS) {
  const violations = [];
  const byId = new Map((registry.components || []).map((c) => [c.id, c]));
  const fileCache = new Map();
  const readCached = (abs) => {
    if (!fileCache.has(abs)) fileCache.set(abs, fs.readFileSync(abs, "utf8"));
    return fileCache.get(abs);
  };

  for (const spec of contracts) {
    const comp = byId.get(spec.id);
    if (!comp) continue;

    const extracted = {};
    for (const platform of ["webReact", "compose", "harmonyArkui", "iosSwiftui"]) {
      const pInfo = comp.platforms?.[platform];
      if (!pInfo?.sourcePath || !pInfo?.symbol) continue;
      const abs = path.join(rootDir, pInfo.sourcePath);
      if (!fs.existsSync(abs)) continue;
      const src = readCached(abs);
      if (platform === "webReact") {
        extracted.webReact = new Set(
          (comp.props || []).map((p) => p.replace(/\?$/, ""))
        );
      } else if (platform === "compose") {
        extracted.compose = extractKotlinParamsFromSource(src, pInfo.symbol);
      } else if (platform === "harmonyArkui") {
        extracted.harmonyArkui = extractArkStructPropsFromSource(src, pInfo.symbol);
      } else if (platform === "iosSwiftui") {
        extracted.iosSwiftui = extractSwiftInitParamsFromSource(src, pInfo.symbol);
      }
    }

    for (const propContract of spec.props) {
      for (const platform of ["webReact", "compose", "harmonyArkui", "iosSwiftui"]) {
        const accepted = propContract[platform];
        const actualSet = extracted[platform];
        if (!accepted || !actualSet) continue;
        if (!accepted.some((name) => actualSet.has(name))) {
          violations.push({
            rule: "Cross-Platform Parity",
            code: "CROSS_PLATFORM_PROP_DRIFT",
            severity: "error",
            file: comp.platforms[platform].sourcePath,
            line: 1,
            message: `${spec.id} (${platform} ${comp.platforms[platform].symbol}) missing contracted prop "${propContract.name}" (expected one of: ${accepted.join(" | ")})`,
          });
        }
      }
    }
  }
  return violations;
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

  // Redline #4: Verify banner & UploadStatusBar needsVerify must never reference danger tokens OR route CTA to primary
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
  if (base === "LindoUploadStatusBar.tsx") {
    const nvBlock = /["']needsVerify["'][\s\S]{0,260}/m.exec(text);
    if (nvBlock && /--lindo-danger/.test(nvBlock[0])) {
      add("Redline #4", "WEB_UPLOAD_VERIFY_RED_FORBIDDEN", nvBlock.index, "UploadStatusBar needsVerify must use --lindo-verify-tint / --lindo-verify-bg, never --lindo-danger");
    }
    const nvPrimary = /status\s*===\s*["']needsVerify["']\s*\?\s*["']primary["']/.exec(text);
    if (nvPrimary) {
      add("Redline #4", "WEB_UPLOAD_VERIFY_CTA_PRIMARY_FORBIDDEN", nvPrimary.index, "UploadStatusBar needsVerify CTA must use 'tonal', never brand-accent 'primary'");
    }
  }

  // Tree-shaking guardrail (anti-R2): LINDO_ICONS lookup map may ONLY be referenced in LindoIcon.tsx
  if (base !== "LindoIcon.tsx" && !rel.endsWith(".css")) {
    const iconsMapRe = /\bLINDO_ICONS\b/g;
    let im;
    while ((im = iconsMapRe.exec(text)) !== null) {
      add(
        "Tree-Shake",
        "WEB_LINDO_ICONS_OUTSIDE_ALLOWLIST",
        im.index,
        "Direct LINDO_ICONS import/reference outside LindoIcon.tsx defeats tree-shaking (68 KB); use LindoIconSvg + per-icon spec from tokens/iconSpecs.ts"
      );
    }
  }

  // Redline #5: Banned fixed height black holes on inputs/modals (do NOT false-positive on `min-h-[34px]` / `max-h-[620px]`)
  const fixedHeightRe = /(?<![a-zA-Z0-9_-])(?:h-\[34px\]|h-\[620px\])(?=$|[\s"'`}])/g;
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

  // Redline #1: Raw Material AlertDialog / ModalBottomSheet & unstyled DropdownMenu
  for (const re of [/\bAlertDialog\s*\(/g, /\bModalBottomSheet\s*\(/g]) {
    let m;
    while ((m = re.exec(text)) !== null) {
      add("Redline #1", "COMPOSE_RAW_MATERIAL_OVERLAY", m.index, "Raw Material AlertDialog/ModalBottomSheet detected; wrap with LindoModalShell/LindoBottomSheet");
    }
  }
  {
    const ddRe = /\bDropdownMenu\s*\(/g;
    let dm;
    while ((dm = ddRe.exec(text)) !== null) {
      const openIdx = text.indexOf("(", dm.index + dm[0].length - 1);
      const block = extractBalancedBlock(text, openIdx, "(", ")");
      if (block && (!/\bshape\s*=/.test(block.inner) || !/\bcontainerColor\s*=/.test(block.inner))) {
        add(
          "Redline #1",
          "COMPOSE_DROPDOWN_MISSING_STYLE",
          dm.index,
          "Compose DropdownMenu must explicitly pass `shape =` and `containerColor =` tokens (never Material default surface/radius)"
        );
      }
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

  // Redline #4: Verify status banner & UploadStatusBar NEEDS_VERIFY must never use danger tokens or PRIMARY CTA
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
  if (base === "LindoUploadStatusBar.kt") {
    const nvLine = /LindoUploadStatus\.NEEDS_VERIFY\s*->[^\n]+/.exec(text);
    if (nvLine && /\.danger\b|\.dangerBg\b/.test(nvLine[0])) {
      add("Redline #4", "COMPOSE_UPLOAD_VERIFY_RED_FORBIDDEN", nvLine.index, "Compose UploadStatusBar NEEDS_VERIFY must never use danger tokens");
    }
    const nvPrimary = /status\s*==\s*LindoUploadStatus\.NEEDS_VERIFY[\s\S]{0,80}LindoButtonVariant\.PRIMARY/.exec(text);
    if (nvPrimary) {
      add("Redline #4", "COMPOSE_UPLOAD_VERIFY_CTA_PRIMARY_FORBIDDEN", nvPrimary.index, "Compose UploadStatusBar NEEDS_VERIFY CTA must use TONAL, never PRIMARY");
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

  // ArkTS Strict Typing & anti-R4 rules
  for (const [re, code, kw] of [
    [/:\s*any\b/g, "ARKTS_FORBIDDEN_ANY", "any"],
    [/:\s*unknown\b/g, "ARKTS_FORBIDDEN_UNKNOWN", "unknown"],
  ]) {
    let m;
    while ((m = re.exec(text)) !== null) {
      add("ArkTS Strict", code, m.index, `Forbidden '${kw}' type annotation detected in strict ArkTS`);
    }
  }
  {
    const optPropRe = /@Prop\b[^\n;]*?\b[a-zA-Z_][a-zA-Z0-9_]*\s*\?:/g;
    let opm;
    while ((opm = optPropRe.exec(text)) !== null) {
      add("ArkTS Strict", "ARKUI_OPTIONAL_PROP_SYNTAX", opm.index, "Strict ArkTS forbids optional `@Prop x?: T` syntax; provide explicit non-optional default value");
    }
  }
  if (base !== "LindoExtensibility.ets") {
    const siRe = /\bsetInterval\s*\(/g;
    let sim;
    while ((sim = siRe.exec(text)) !== null) {
      add("ArkTS Strict", "ARKUI_SET_INTERVAL_FORBIDDEN", sim.index, "Per-instance setInterval() is forbidden in ArkUI components; subscribe to LindoSharedMotionTicker");
    }
  }
  {
    const bsRe = /\.bindSheet\s*\(/g;
    let bsm;
    while ((bsm = bsRe.exec(text)) !== null) {
      const openIdx = text.indexOf("(", bsm.index + bsm[0].length - 1);
      const block = extractBalancedBlock(text, openIdx, "(", ")");
      if (block && !/\bblurStyle\s*:\s*BlurStyle\.NONE\b/.test(block.inner)) {
        add(
          "Redline #6",
          "ARKUI_BINDSHEET_MISSING_BLUR_NONE",
          bsm.index,
          "Every HarmonyOS .bindSheet(...) must explicitly specify `blurStyle: BlurStyle.NONE` (Redline #6)"
        );
      }
    }
  }
  {
    const rrRe = /\.responseRegion\s*\(/g;
    let rrm;
    while ((rrm = rrRe.exec(text)) !== null) {
      const openIdx = text.indexOf("(", rrm.index + rrm[0].length - 1);
      const block = extractBalancedBlock(text, openIdx, "(", ")");
      if (block && /\bx\s*:\s*-\d/.test(block.inner)) {
        add(
          "ArkUI HitTarget",
          "ARKUI_NEGATIVE_X_RESPONSE_REGION",
          rrm.index,
          "Negative horizontal `.responseRegion({ x: -N })` bleeds into adjacent sibling hit targets; use minWidth >= 44vp container instead"
        );
      }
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

  // Redline #4: Verify status banner & UploadStatusBar needsVerify must never reference danger tokens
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
  if (base === "LindoUploadStatusBar.ets") {
    const nvCase = /['"]needsVerify['"][\s\S]{0,240}/.exec(text);
    if (nvCase && /\.danger\b|\.dangerBg\b/.test(nvCase[0])) {
      add("Redline #4", "ARKUI_UPLOAD_VERIFY_RED_FORBIDDEN", nvCase.index, "ArkUI UploadStatusBar needsVerify must never use danger tokens");
    }
    const nvPrimary = /status\s*===\s*['"]needsVerify['"]\s*\?\s*['"]primary['"]/.exec(text);
    if (nvPrimary) {
      add("Redline #4", "ARKUI_UPLOAD_VERIFY_CTA_PRIMARY_FORBIDDEN", nvPrimary.index, "ArkUI UploadStatusBar needsVerify CTA must use 'tonal', never 'primary'");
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

  // Anti-R5 SwiftUI strict guards: 0 AnyView, 0 empty accessibilityIdentifier, 0 Color(lindoHex:) outside Tokens/
  {
    const anyViewRe = /\bAnyView\b/g;
    let avm;
    while ((avm = anyViewRe.exec(text)) !== null) {
      add("SwiftUI Strict", "SWIFTUI_FORBIDDEN_ANYVIEW", avm.index, "AnyView type erasure is forbidden in LindoUI; use @ViewBuilder generics instead");
    }
    const emptyA11yRe = /\.accessibilityIdentifier\s*\(\s*(?:""|[^)]*\?\?\s*"")\s*\)/g;
    let eam;
    while ((eam = emptyA11yRe.exec(text)) !== null) {
      add("SwiftUI Strict", "SWIFTUI_EMPTY_ACCESSIBILITY_ID", eam.index, "Empty `.accessibilityIdentifier(\"\")` or `?? \"\"` fallback breaks XCTest; attach identifier only when non-empty");
    }
    const hexOutsideTokensRe = /\bColor\s*\(\s*lindoHex\s*:/g;
    let htm;
    while ((htm = hexOutsideTokensRe.exec(text)) !== null) {
      add("Redline #3", "SWIFTUI_HARDCODED_HEX_OUTSIDE_TOKENS", htm.index, "Hardcoded `Color(lindoHex:)` is forbidden outside Tokens/; use semantic theme.palette tokens");
    }
  }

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

  // Redline #4: Verify banner & UploadStatusBar .needsVerify must never reference danger tokens OR route CTA to .primary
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
  if (base === "LindoUploadStatusBar.swift") {
    const nvCase = /case\s+\.needsVerify\s*:[^\n]+/.exec(text);
    if (nvCase && /\.danger\b|\.dangerBg\b/.test(nvCase[0])) {
      add("Redline #4", "SWIFTUI_UPLOAD_VERIFY_RED_FORBIDDEN", nvCase.index, "SwiftUI UploadStatusBar .needsVerify must never use danger tokens");
    }
    const nvPrimary = /status\s*==\s*\.needsVerify\s*\?\s*\.primary\b/.exec(text);
    if (nvPrimary) {
      add("Redline #4", "SWIFTUI_UPLOAD_VERIFY_CTA_PRIMARY_FORBIDDEN", nvPrimary.index, "SwiftUI UploadStatusBar .needsVerify CTA must use .tonal, never .primary");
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

const WEB_INTERNAL_COMPANION_EXPORTS = new Set([
  "LindoErrorBoundary",
  "LindoIconSvg",
  "LindoButtonBase",
  "LindoIconSvgButton",
  "LindoBottomOverlayStack",
  "LindoBoostStrip",
]);

/** Reverse-discovery guard: flags any exported `Lindo*` component in web-react/src/index.ts missing from component-registry.json. */
export function findUnregisteredWebExports(webBarrelSrc, registry) {
  const registeredWebSymbols = new Set(
    (registry?.components || []).map((c) => c.platforms?.webReact?.symbol).filter(Boolean)
  );
  const unregistered = [];
  const seen = new Set();
  const cleanSrc = stripTsCommentsPreservingStringsAndLines(webBarrelSrc);
  for (const m of cleanSrc.matchAll(/export\s*\{([^}]+)\}\s*from\s*["'][^"']+["']/g)) {
    const startLine = cleanSrc.slice(0, m.index).split("\n").length;
    for (const part of m[1].split(",")) {
      const trimmed = part.trim();
      if (!trimmed || /^type\s+/.test(trimmed) || /\s+as\s+/.test(trimmed)) continue;
      if (!/^Lindo[A-Z][A-Za-z0-9]*$/.test(trimmed)) continue;
      if (seen.has(trimmed)) continue;
      seen.add(trimmed);
      if (!registeredWebSymbols.has(trimmed) && !WEB_INTERNAL_COMPANION_EXPORTS.has(trimmed)) {
        unregistered.push({ symbol: trimmed, line: startLine });
      }
    }
  }
  return unregistered;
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
    const z = foundation.zIndex;
    check(
      "tokens.zIndex.layering",
      z.base < z.sticky &&
        z.sticky < z.floatingBar &&
        z.floatingBar < z.popover &&
        z.popover < z.sheet &&
        z.sheet < z.modal &&
        z.modal < z.windowControls &&
        z.windowControls < z.lightbox &&
        z.lightbox < z.toast,
      `expected monotonic zIndex ladder modal(${z.modal}) < windowControls(${z.windowControls}) < lightbox(${z.lightbox}) < toast(${z.toast})`,
      "tokens/foundation.tokens.json"
    );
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
      Array.isArray(registry.components) && registry.components.length >= 99,
      `expected >= 99 registered components, got ${registry.components?.length ?? 0}`,
      "specs/component-registry.json"
    );
    const webBarrelPath = path.join(rootDir, "packages/web-react/src/index.ts");
    const arkBarrelPath = path.join(rootDir, "packages/harmony-arkui/Index.ets");
    const webBarrelSrc = fs.existsSync(webBarrelPath) ? fs.readFileSync(webBarrelPath, "utf8") : "";
    const arkBarrelSrc = fs.existsSync(arkBarrelPath) ? fs.readFileSync(arkBarrelPath, "utf8") : "";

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
      const webSym = c.platforms?.webReact?.symbol;
      if (webSym && webBarrelSrc && !new RegExp(`\\b${webSym}\\b`).test(webBarrelSrc)) {
        registryErrors++;
        violations.push({
          rule: "Registry",
          code: "REGISTRY_BARREL_MISSING_EXPORT",
          severity: "error",
          file: "packages/web-react/src/index.ts",
          line: 1,
          message: `component ${c.id} symbol ${webSym} missing from packages/web-react/src/index.ts`,
        });
      }
      const arkSym = c.platforms?.harmonyArkui?.symbol;
      if (arkSym && arkBarrelSrc && !new RegExp(`\\b${arkSym}\\b`).test(arkBarrelSrc)) {
        registryErrors++;
        violations.push({
          rule: "Registry",
          code: "REGISTRY_BARREL_MISSING_EXPORT",
          severity: "error",
          file: "packages/harmony-arkui/Index.ets",
          line: 1,
          message: `component ${c.id} symbol ${arkSym} missing from packages/harmony-arkui/Index.ets`,
        });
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
    const unregisteredWeb = webBarrelSrc ? findUnregisteredWebExports(webBarrelSrc, registry) : [];
    for (const item of unregisteredWeb) {
      registryErrors++;
      violations.push({
        rule: "Registry",
        code: "REGISTRY_UNREGISTERED_WEB_EXPORT",
        severity: "error",
        file: "packages/web-react/src/index.ts",
        line: item.line,
        message: `exported Web component "${item.symbol}" is not registered in specs/component-registry.json`,
      });
    }
    check(
      "registry.reverseDiscoveryWebExports",
      unregisteredWeb.length === 0,
      unregisteredWeb.length === 0
        ? "ok"
        : `${unregisteredWeb.length} unregistered Web export(s): ${unregisteredWeb.map((u) => u.symbol).join(", ")}`,
      "packages/web-react/src/index.ts"
    );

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

    if ((registry.components || []).length >= 68) {
      const parityViolations = checkCrossPlatformPropParity(rootDir, registry);
      violations.push(...parityViolations);
      check(
        "registry.crossPlatformPropParity",
        parityViolations.length === 0,
        `${parityViolations.length} cross-platform prop drift error(s)`,
        "specs/component-registry.json"
      );
    }
  }

  // 4. Scan hand-written sources across all 4 platforms against the Lindo design redlines (9 redlines total)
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
  const staticScanRules = new Set([
    "ArkTS Strict",
    "ArkUI HitTarget",
    "KMP Purity",
    "SwiftUI Strict",
    "Tree-Shake",
  ]);
  checks.push({
    name: `redlineScan(web:${scannedCounts.web}, compose:${scannedCounts.compose}, arkui:${scannedCounts.arkui}, swiftui:${scannedCounts.swiftui})`,
    ok:
      violations.filter((v) => v.rule.startsWith("Redline") || staticScanRules.has(v.rule))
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
