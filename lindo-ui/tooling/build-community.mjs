#!/usr/bin/env node
/**
 * Lindo UI — Community Domain Tokens & Visual Rules Compiler
 *
 * Validates `lindo-ui/tokens/community.tokens.json` against its `$schema` with strict
 * fail-closed `#RRGGBB` color parsing and compiles native, strongly-typed modules with
 * full constant parity across all 4 platforms:
 *   1. Web / React:     packages/web-react/src/tokens/community.ts
 *   2. Android / KMP:   packages/compose/src/commonMain/kotlin/do_/linux/lindoui/tokens/LindoCommunityTokens.kt
 *   3. HarmonyOS NEXT:  packages/harmony-arkui/src/main/ets/tokens/LindoCommunityTokens.ets
 *   4. iOS / macOS:     packages/ios-swiftui/Sources/LindoUI/Tokens/LindoCommunityTokens.swift
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { assertHex6 } from "./color-utils.mjs";
import { validateJsonFileWithSchema } from "./validate-schema.mjs";

export { assertHex6 };

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, "..");

const BANNER =
  "GENERATED FILE — DO NOT EDIT DIRECTLY. Edit lindo-ui/tokens/community.tokens.json and run `npm run tokens:build`.";

function kotlinColor(hex, context) {
  const clean = assertHex6(hex, `[community] ${context}`);
  return `Color(0xFF${clean.slice(1)})`;
}

function swiftColor(hex, context) {
  const clean = assertHex6(hex, `[community] ${context}`);
  return `Color(lindoHex: 0x${clean.slice(1)})`;
}

function arkColor(hex, context) {
  return JSON.stringify(assertHex6(hex, `[community] ${context}`));
}

function validateAllCommunityColors(src) {
  assertHex6(src.defaultCategory.color, "defaultCategory.color");
  assertHex6(src.siteIdentity.glowColors.blue, "siteIdentity.glowColors.blue");
  assertHex6(src.siteIdentity.glowColors.gold, "siteIdentity.glowColors.gold");
  assertHex6(src.siteIdentity.badgeTiers.gold.color, "siteIdentity.badgeTiers.gold.color");
  assertHex6(src.siteIdentity.badgeTiers.silver.color, "siteIdentity.badgeTiers.silver.color");
  assertHex6(src.siteIdentity.badgeTiers.bronze.color, "siteIdentity.badgeTiers.bronze.color");
  src.siteIdentity.holographicGradientDark.forEach((c, i) => assertHex6(c, `holographicGradientDark[${i}]`));
  src.siteIdentity.holographicGradientLight.forEach((c, i) => assertHex6(c, `holographicGradientLight[${i}]`));
  src.categories.forEach((c) => assertHex6(c.color, `categories.${c.id}.color`));
  src.tags.forEach((t) => assertHex6(t.color, `tags.${t.id}.color`));
}

function generateWebTs(src) {
  return `/* ${BANNER} */
import type { LindoIconName } from "./icons";

export interface LindoCategoryVisualRule {
  readonly id: string;
  readonly iconKey: string;
  readonly iconName: LindoIconName;
  readonly color: string;
  readonly keywords: readonly string[];
  readonly restricted: boolean;
}

export interface LindoTagVisualRule {
  readonly id: string;
  readonly iconName: LindoIconName;
  readonly color: string;
  readonly exact: readonly string[];
  readonly contains: readonly string[];
  readonly exactLower: readonly string[];
}

export interface LindoCategoryVisual {
  readonly iconName: LindoIconName;
  readonly color: string;
  readonly restricted: boolean;
  readonly displayLabel: string;
}

export interface LindoTagVisual {
  readonly iconName: LindoIconName;
  readonly color: string;
}

export type LindoBadgeTierKey = "gold" | "silver" | "bronze";

export const LINDO_CATEGORY_RULES: readonly LindoCategoryVisualRule[] = ${JSON.stringify(src.categories, null, 2)} as const;

export const LINDO_DEFAULT_CATEGORY: { readonly iconName: LindoIconName; readonly color: string } = ${JSON.stringify(src.defaultCategory)} as const;

export const LINDO_RESTRICTED_CATEGORY_KEYWORDS: readonly string[] = ${JSON.stringify(src.restrictedCategoryKeywords)} as const;

export const LINDO_TAG_RULES: readonly LindoTagVisualRule[] = ${JSON.stringify(src.tags, null, 2)} as const;

export const LINDO_DEFAULT_TAG_ICON: LindoIconName = ${JSON.stringify(src.defaultTagIcon)};

export const LINDO_SITE_IDENTITY = ${JSON.stringify(src.siteIdentity, null, 2)} as const;

export const LINDO_BOOST_CONFIG = ${JSON.stringify(src.boost, null, 2)} as const;

const SQUARE_USERS = new Set<string>(LINDO_SITE_IDENTITY.squareAvatarUsers);
const BLUE_GLOW_USERS = new Set<string>(LINDO_SITE_IDENTITY.blueGlowUsers);
const GOLD_GLOW_GROUPS = new Set<string>(LINDO_SITE_IDENTITY.goldGlowGroups);
const HOLO_TITLES = new Set<string>(LINDO_SITE_IDENTITY.holographicTitles.map((t) => t.toLowerCase()));

const CUSTOM_CATEGORY_RULES: LindoCategoryVisualRule[] = [];
const CUSTOM_TAG_RULES: LindoTagVisualRule[] = [];

/** Register additional community category visual rules at runtime (checked ahead of built-ins). */
export function registerLindoCategoryRules(rules: readonly LindoCategoryVisualRule[]): void {
  for (const r of rules) {
    const idx = CUSTOM_CATEGORY_RULES.findIndex((x) => x.id === r.id);
    if (idx >= 0) CUSTOM_CATEGORY_RULES[idx] = r;
    else CUSTOM_CATEGORY_RULES.unshift(r);
  }
}

/** Register additional community tag visual rules at runtime (checked ahead of built-ins). */
export function registerLindoTagRules(rules: readonly LindoTagVisualRule[]): void {
  for (const r of rules) {
    const idx = CUSTOM_TAG_RULES.findIndex((x) => x.id === r.id);
    if (idx >= 0) CUSTOM_TAG_RULES[idx] = r;
    else CUSTOM_TAG_RULES.unshift(r);
  }
}

/** Clears all runtime-registered custom category and tag rules (matches mobile clearCustomRules). */
export function resetLindoCustomRules(): void {
  CUSTOM_CATEGORY_RULES.length = 0;
  CUSTOM_TAG_RULES.length = 0;
}

export function resolveLindoCategoryVisual(
  categoryName?: string | null,
  fallbackColor?: string | null,
  iconNameOverride?: string | null,
  restrictedOverride?: boolean | null
): LindoCategoryVisual {
  const raw = (categoryName || "").trim();
  const displayLabel = raw.replace(/,\\s*/g, " · ").trim();
  const base = raw.split(",")[0].trim();
  const iconKey = (iconNameOverride || "").trim().toLowerCase();

  const allRules = CUSTOM_CATEGORY_RULES.length > 0
    ? [...CUSTOM_CATEGORY_RULES, ...LINDO_CATEGORY_RULES]
    : LINDO_CATEGORY_RULES;

  const matched = allRules.find(
    (rule) =>
      (iconKey !== "" && rule.iconKey === iconKey) ||
      rule.keywords.some((kw) => base.includes(kw))
  );

  const restricted =
    restrictedOverride ??
    (Boolean(matched?.restricted) ||
      /lv\\s*[123]/i.test(raw) ||
      LINDO_RESTRICTED_CATEGORY_KEYWORDS.some((kw) => base.includes(kw)));

  return {
    iconName: matched ? matched.iconName : LINDO_DEFAULT_CATEGORY.iconName,
    color: matched ? matched.color : fallbackColor || LINDO_DEFAULT_CATEGORY.color,
    restricted,
    displayLabel,
  };
}

export function resolveLindoTagVisual(tagName: string): LindoTagVisual | null {
  const clean = tagName.trim().replace(/^#+/, "").trim();
  if (!clean) return null;
  const lower = clean.toLowerCase();

  const allRules = CUSTOM_TAG_RULES.length > 0
    ? [...CUSTOM_TAG_RULES, ...LINDO_TAG_RULES]
    : LINDO_TAG_RULES;

  for (const rule of allRules) {
    if (
      rule.exact.includes(clean) ||
      rule.exactLower.includes(lower) ||
      rule.contains.some((kw) => clean.includes(kw))
    ) {
      return { iconName: rule.iconName, color: rule.color };
    }
  }
  return null;
}

export function isLindoSquareAvatarUser(username?: string | null): boolean {
  const clean = (username || "").trim().replace(/^@/, "").toLowerCase();
  return clean.length > 0 && SQUARE_USERS.has(clean);
}

export function resolveLindoAvatarGlow(
  username?: string | null,
  primaryGroupName?: string | null
): "none" | "blue" | "gold" {
  const clean = (username || "").trim().replace(/^@/, "").toLowerCase();
  if (clean && BLUE_GLOW_USERS.has(clean)) return "blue";
  const grp = (primaryGroupName || "").trim().toLowerCase();
  if (grp && GOLD_GLOW_GROUPS.has(grp)) return "gold";
  return "none";
}

export function isLindoHolographicTitle(title?: string | null): boolean {
  const clean = (title || "").trim().toLowerCase();
  return clean.length > 0 && HOLO_TITLES.has(clean);
}

export function resolveLindoBadgeTier(tier?: number | LindoBadgeTierKey): {
  readonly id: number;
  readonly color: string;
  readonly label: string;
} {
  if (tier === 1 || tier === "gold") return LINDO_SITE_IDENTITY.badgeTiers.gold;
  if (tier === 2 || tier === "silver") return LINDO_SITE_IDENTITY.badgeTiers.silver;
  return LINDO_SITE_IDENTITY.badgeTiers.bronze;
}

const BOOST_SHORTCODE_RE = /:[a-z0-9_+-]+(?::t[2-6])?:/gi;
const BOOST_EMOJI_RE = /\\p{Extended_Pictographic}/u;

export interface LindoBoostStats {
  readonly visibleLength: number;
  readonly emojiCount: number;
  readonly maxVisibleLength: number;
  readonly maxEmojiCount: number;
  readonly canAddEmoji: boolean;
  readonly exceedsLength: boolean;
  readonly exceedsEmojiLimit: boolean;
  readonly canSubmit: boolean;
}

export function computeLindoBoostStats(raw: string): LindoBoostStats {
  const { maxVisibleLength, maxEmojiCount } = LINDO_BOOST_CONFIG;
  const trimmed = raw.trim();
  if (!trimmed) {
    return {
      visibleLength: 0,
      emojiCount: 0,
      maxVisibleLength,
      maxEmojiCount,
      canAddEmoji: true,
      exceedsLength: false,
      exceedsEmojiLimit: false,
      canSubmit: false,
    };
  }
  let shortcodeCount = 0;
  const replaced = trimmed.replace(BOOST_SHORTCODE_RE, () => {
    shortcodeCount++;
    return "\\uFFFC";
  });
  const segments =
    typeof Intl !== "undefined" && "Segmenter" in Intl
      ? Array.from(new Intl.Segmenter("zh", { granularity: "grapheme" }).segment(replaced)).map((s) => s.segment)
      : Array.from(replaced);

  let unicodeEmojiCount = 0;
  for (const seg of segments) {
    if (seg !== "\\uFFFC" && BOOST_EMOJI_RE.test(seg)) {
      unicodeEmojiCount++;
    }
  }
  const visibleLength = segments.length;
  const emojiCount = shortcodeCount + unicodeEmojiCount;
  const exceedsLength = visibleLength > maxVisibleLength;
  const exceedsEmojiLimit = emojiCount > maxEmojiCount;
  return {
    visibleLength,
    emojiCount,
    maxVisibleLength,
    maxEmojiCount,
    canAddEmoji: emojiCount < maxEmojiCount,
    exceedsLength,
    exceedsEmojiLimit,
    canSubmit: visibleLength > 0 && !exceedsLength && !exceedsEmojiLimit,
  };
}
`;
}

function generateComposeKt(src) {
  const cats = src.categories
    .map(
      (c) =>
        `        LindoCategoryVisualRule(${JSON.stringify(c.id)}, ${JSON.stringify(c.iconKey)}, ${JSON.stringify(c.iconName)}, ${kotlinColor(c.color, `categories.${c.id}`)}, listOf(${c.keywords.map((k) => JSON.stringify(k)).join(", ")}), ${c.restricted}),`
    )
    .join("\n");
  const tags = src.tags
    .map(
      (t) =>
        `        LindoTagVisualRule(${JSON.stringify(t.id)}, ${JSON.stringify(t.iconName)}, ${kotlinColor(t.color, `tags.${t.id}`)}, setOf(${t.exact.map((k) => JSON.stringify(k)).join(", ")}), listOf(${t.contains.map((k) => JSON.stringify(k)).join(", ")}), setOf(${t.exactLower.map((k) => JSON.stringify(k)).join(", ")})),`
    )
    .join("\n");

  return `// ${BANNER}
package do_.linux.lindoui.tokens

import androidx.compose.runtime.Immutable
import androidx.compose.ui.graphics.Color

@Immutable
data class LindoCategoryVisualRule(
    val id: String,
    val iconKey: String,
    val iconName: String,
    val color: Color,
    val keywords: List<String>,
    val restricted: Boolean,
)

@Immutable
data class LindoTagVisualRule(
    val id: String,
    val iconName: String,
    val color: Color,
    val exact: Set<String>,
    val contains: List<String>,
    val exactLower: Set<String>,
)

object LindoCommunityTokens {
    val defaultCategoryIconName: String = ${JSON.stringify(src.defaultCategory.iconName)}
    val defaultCategoryColor: Color = ${kotlinColor(src.defaultCategory.color, "defaultCategory.color")}
    val defaultTagIconName: String = ${JSON.stringify(src.defaultTagIcon)}
    val restrictedCategoryKeywords: List<String> = listOf(${src.restrictedCategoryKeywords.map((k) => JSON.stringify(k)).join(", ")})

    val squareAvatarUsers: Set<String> = setOf(${src.siteIdentity.squareAvatarUsers.map((u) => JSON.stringify(u)).join(", ")})
    val blueGlowUsers: Set<String> = setOf(${src.siteIdentity.blueGlowUsers.map((u) => JSON.stringify(u)).join(", ")})
    val goldGlowGroups: Set<String> = setOf(${src.siteIdentity.goldGlowGroups.map((g) => JSON.stringify(g)).join(", ")})
    val blueGlowColor: Color = ${kotlinColor(src.siteIdentity.glowColors.blue, "glowColors.blue")}
    val goldGlowColor: Color = ${kotlinColor(src.siteIdentity.glowColors.gold, "glowColors.gold")}

    val holographicTitles: Set<String> = setOf(${src.siteIdentity.holographicTitles.map((t) => JSON.stringify(t.toLowerCase())).join(", ")})
    val holographicGradientDark: List<Color> = listOf(${src.siteIdentity.holographicGradientDark.map((c, i) => kotlinColor(c, `holographicGradientDark[${i}]`)).join(", ")})
    val holographicGradientLight: List<Color> = listOf(${src.siteIdentity.holographicGradientLight.map((c, i) => kotlinColor(c, `holographicGradientLight[${i}]`)).join(", ")})

    val badgeGoldColor: Color = ${kotlinColor(src.siteIdentity.badgeTiers.gold.color, "badgeTiers.gold")}
    val badgeSilverColor: Color = ${kotlinColor(src.siteIdentity.badgeTiers.silver.color, "badgeTiers.silver")}
    val badgeBronzeColor: Color = ${kotlinColor(src.siteIdentity.badgeTiers.bronze.color, "badgeTiers.bronze")}

    const val boostMaxVisibleLength: Int = ${src.boost.maxVisibleLength}
    const val boostMaxEmojiCount: Int = ${src.boost.maxEmojiCount}
    val boostQuickEmojis: List<String> = listOf(${src.boost.quickEmojis.map((e) => JSON.stringify(e)).join(", ")})
    val boostQuickPhrases: List<String> = listOf(${src.boost.quickPhrases.map((p) => JSON.stringify(p)).join(", ")})

    val categories: List<LindoCategoryVisualRule> = listOf(
${cats}
    )

    val tags: List<LindoTagVisualRule> = listOf(
${tags}
    )
}
`;
}

function generateArkTs(src) {
  const cats = src.categories
    .map(
      (c) =>
        `  { id: ${JSON.stringify(c.id)}, iconKey: ${JSON.stringify(c.iconKey)}, iconName: ${JSON.stringify(c.iconName)}, color: ${arkColor(c.color, `categories.${c.id}`)}, keywords: ${JSON.stringify(c.keywords)}, restricted: ${c.restricted} },`
    )
    .join("\n");
  const tags = src.tags
    .map(
      (t) =>
        `  { id: ${JSON.stringify(t.id)}, iconName: ${JSON.stringify(t.iconName)}, color: ${arkColor(t.color, `tags.${t.id}`)}, exact: ${JSON.stringify(t.exact)}, contains: ${JSON.stringify(t.contains)}, exactLower: ${JSON.stringify(t.exactLower)} },`
    )
    .join("\n");

  return `// ${BANNER}

export interface LindoCategoryVisualRule {
  readonly id: string;
  readonly iconKey: string;
  readonly iconName: string;
  readonly color: string;
  readonly keywords: string[];
  readonly restricted: boolean;
}

export interface LindoTagVisualRule {
  readonly id: string;
  readonly iconName: string;
  readonly color: string;
  readonly exact: string[];
  readonly contains: string[];
  readonly exactLower: string[];
}

export const LINDO_DEFAULT_CATEGORY_ICON_NAME: string = ${JSON.stringify(src.defaultCategory.iconName)};
export const LINDO_DEFAULT_CATEGORY_COLOR: string = ${arkColor(src.defaultCategory.color, "defaultCategory.color")};
export const LINDO_DEFAULT_TAG_ICON_NAME: string = ${JSON.stringify(src.defaultTagIcon)};
export const LINDO_RESTRICTED_CATEGORY_KEYWORDS: string[] = ${JSON.stringify(src.restrictedCategoryKeywords)};

export const LINDO_CATEGORY_RULES: LindoCategoryVisualRule[] = [
${cats}
];

export const LINDO_TAG_RULES: LindoTagVisualRule[] = [
${tags}
];

export const LINDO_SQUARE_AVATAR_USERS: string[] = ${JSON.stringify(src.siteIdentity.squareAvatarUsers)};
export const LINDO_BLUE_GLOW_USERS: string[] = ${JSON.stringify(src.siteIdentity.blueGlowUsers)};
export const LINDO_GOLD_GLOW_GROUPS: string[] = ${JSON.stringify(src.siteIdentity.goldGlowGroups)};
export const LINDO_BLUE_GLOW_COLOR: string = ${arkColor(src.siteIdentity.glowColors.blue, "glowColors.blue")};
export const LINDO_GOLD_GLOW_COLOR: string = ${arkColor(src.siteIdentity.glowColors.gold, "glowColors.gold")};
export const LINDO_HOLOGRAPHIC_TITLES: string[] = ${JSON.stringify(src.siteIdentity.holographicTitles.map((t) => t.toLowerCase()))};
export const LINDO_HOLOGRAPHIC_GRADIENT_DARK: string[] = [${src.siteIdentity.holographicGradientDark.map((c, i) => arkColor(c, `holographicGradientDark[${i}]`)).join(", ")}];
export const LINDO_HOLOGRAPHIC_GRADIENT_LIGHT: string[] = [${src.siteIdentity.holographicGradientLight.map((c, i) => arkColor(c, `holographicGradientLight[${i}]`)).join(", ")}];
export const LINDO_BADGE_GOLD_COLOR: string = ${arkColor(src.siteIdentity.badgeTiers.gold.color, "badgeTiers.gold")};
export const LINDO_BADGE_SILVER_COLOR: string = ${arkColor(src.siteIdentity.badgeTiers.silver.color, "badgeTiers.silver")};
export const LINDO_BADGE_BRONZE_COLOR: string = ${arkColor(src.siteIdentity.badgeTiers.bronze.color, "badgeTiers.bronze")};
export const LINDO_BOOST_MAX_LENGTH: number = ${src.boost.maxVisibleLength};
export const LINDO_BOOST_MAX_EMOJIS: number = ${src.boost.maxEmojiCount};
export const LINDO_BOOST_QUICK_EMOJIS: string[] = ${JSON.stringify(src.boost.quickEmojis)};
export const LINDO_BOOST_QUICK_PHRASES: string[] = ${JSON.stringify(src.boost.quickPhrases)};
`;
}

function generateSwift(src) {
  const cats = src.categories
    .map(
      (c) =>
        `        LindoCategoryVisualRule(id: ${JSON.stringify(c.id)}, iconKey: ${JSON.stringify(c.iconKey)}, iconName: ${JSON.stringify(c.iconName)}, color: ${swiftColor(c.color, `categories.${c.id}`)}, keywords: [${c.keywords.map((k) => JSON.stringify(k)).join(", ")}], restricted: ${c.restricted}),`
    )
    .join("\n");
  const tags = src.tags
    .map(
      (t) =>
        `        LindoTagVisualRule(id: ${JSON.stringify(t.id)}, iconName: ${JSON.stringify(t.iconName)}, color: ${swiftColor(t.color, `tags.${t.id}`)}, exact: [${t.exact.map((k) => JSON.stringify(k)).join(", ")}], contains: [${t.contains.map((k) => JSON.stringify(k)).join(", ")}], exactLower: [${t.exactLower.map((k) => JSON.stringify(k)).join(", ")}]),`
    )
    .join("\n");

  return `// ${BANNER}
import SwiftUI

public struct LindoCategoryVisualRule: Sendable, Hashable {
    public let id: String
    public let iconKey: String
    public let iconName: String
    public let color: Color
    public let keywords: [String]
    public let restricted: Bool

    public init(id: String, iconKey: String, iconName: String, color: Color, keywords: [String], restricted: Bool) {
        self.id = id
        self.iconKey = iconKey
        self.iconName = iconName
        self.color = color
        self.keywords = keywords
        self.restricted = restricted
    }
}

public struct LindoTagVisualRule: Sendable, Hashable {
    public let id: String
    public let iconName: String
    public let color: Color
    public let exact: [String]
    public let contains: [String]
    public let exactLower: [String]

    public init(id: String, iconName: String, color: Color, exact: [String], contains: [String], exactLower: [String]) {
        self.id = id
        self.iconName = iconName
        self.color = color
        self.exact = exact
        self.contains = contains
        self.exactLower = exactLower
    }
}

public enum LindoCommunityTokens {
    public static let defaultCategoryIconName = ${JSON.stringify(src.defaultCategory.iconName)}
    public static let defaultCategoryColor = ${swiftColor(src.defaultCategory.color, "defaultCategory.color")}
    public static let defaultTagIconName = ${JSON.stringify(src.defaultTagIcon)}
    public static let restrictedCategoryKeywords = [${src.restrictedCategoryKeywords.map((k) => JSON.stringify(k)).join(", ")}]

    public static let squareAvatarUsers: Set<String> = [${src.siteIdentity.squareAvatarUsers.map((u) => JSON.stringify(u)).join(", ")}]
    public static let blueGlowUsers: Set<String> = [${src.siteIdentity.blueGlowUsers.map((u) => JSON.stringify(u)).join(", ")}]
    public static let goldGlowGroups: Set<String> = [${src.siteIdentity.goldGlowGroups.map((g) => JSON.stringify(g)).join(", ")}]
    public static let blueGlowColor = ${swiftColor(src.siteIdentity.glowColors.blue, "glowColors.blue")}
    public static let goldGlowColor = ${swiftColor(src.siteIdentity.glowColors.gold, "glowColors.gold")}

    public static let holographicTitles: Set<String> = [${src.siteIdentity.holographicTitles.map((t) => JSON.stringify(t.toLowerCase())).join(", ")}]
    public static let holographicGradientDark: [Color] = [${src.siteIdentity.holographicGradientDark.map((c, i) => swiftColor(c, `holographicGradientDark[${i}]`)).join(", ")}]
    public static let holographicGradientLight: [Color] = [${src.siteIdentity.holographicGradientLight.map((c, i) => swiftColor(c, `holographicGradientLight[${i}]`)).join(", ")}]

    public static let badgeGoldColor = ${swiftColor(src.siteIdentity.badgeTiers.gold.color, "badgeTiers.gold")}
    public static let badgeSilverColor = ${swiftColor(src.siteIdentity.badgeTiers.silver.color, "badgeTiers.silver")}
    public static let badgeBronzeColor = ${swiftColor(src.siteIdentity.badgeTiers.bronze.color, "badgeTiers.bronze")}

    public static let boostMaxVisibleLength = ${src.boost.maxVisibleLength}
    public static let boostMaxEmojiCount = ${src.boost.maxEmojiCount}
    public static let boostQuickEmojis = [${src.boost.quickEmojis.map((e) => JSON.stringify(e)).join(", ")}]
    public static let boostQuickPhrases = [${src.boost.quickPhrases.map((p) => JSON.stringify(p)).join(", ")}]

    public static let categories: [LindoCategoryVisualRule] = [
${cats}
    ]

    public static let tags: [LindoTagVisualRule] = [
${tags}
    ]
}
`;
}

export function compileCommunityTokens(src) {
  validateAllCommunityColors(src);
  return [
    { rel: "packages/web-react/src/tokens/community.ts", content: generateWebTs(src) },
    { rel: "packages/compose/src/commonMain/kotlin/do_/linux/lindoui/tokens/LindoCommunityTokens.kt", content: generateComposeKt(src) },
    { rel: "packages/harmony-arkui/src/main/ets/tokens/LindoCommunityTokens.ets", content: generateArkTs(src) },
    { rel: "packages/ios-swiftui/Sources/LindoUI/Tokens/LindoCommunityTokens.swift", content: generateSwift(src) },
  ];
}

function main() {
  const CHECK_MODE = process.argv.includes("--check");
  const src = validateJsonFileWithSchema(path.join(ROOT, "tokens/community.tokens.json"));
  const outputs = compileCommunityTokens(src);

  let drifted = false;
  for (const out of outputs) {
    const full = path.join(ROOT, out.rel);
    if (CHECK_MODE) {
      const cur = fs.existsSync(full) ? fs.readFileSync(full, "utf8") : null;
      if (cur !== out.content) {
        console.error(`[community] DRIFT detected in ${out.rel} — run \`npm run tokens:build\``);
        drifted = true;
      }
    } else {
      fs.mkdirSync(path.dirname(full), { recursive: true });
      fs.writeFileSync(full, out.content, "utf8");
      console.log(`[community] wrote ${out.rel} (${out.content.length} bytes)`);
    }
  }

  if (CHECK_MODE) {
    if (drifted) process.exit(1);
    console.log(`[community] OK — all ${outputs.length} platform community token files match SSOT (schema validated, fail-closed hex colors, full ArkTS parity).`);
  }
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main();
}
