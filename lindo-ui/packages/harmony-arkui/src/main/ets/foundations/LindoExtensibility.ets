// Lindo UI HarmonyOS NEXT — Runtime Extensibility & Community Visual Resolvers (1:1 parity with Android Compose)
import {
  LINDO_BADGE_BRONZE_COLOR,
  LINDO_BADGE_GOLD_COLOR,
  LINDO_BADGE_SILVER_COLOR,
  LINDO_BOOST_MAX_EMOJIS,
  LINDO_BOOST_MAX_LENGTH,
  LINDO_BLUE_GLOW_COLOR,
  LINDO_BLUE_GLOW_USERS,
  LINDO_CATEGORY_RULES,
  LINDO_DEFAULT_CATEGORY_COLOR,
  LINDO_DEFAULT_CATEGORY_ICON_NAME,
  LINDO_GOLD_GLOW_COLOR,
  LINDO_GOLD_GLOW_GROUPS,
  LINDO_HOLOGRAPHIC_TITLES,
  LINDO_RESTRICTED_CATEGORY_KEYWORDS,
  LINDO_SQUARE_AVATAR_USERS,
  LINDO_TAG_RULES,
  LindoCategoryVisualRule,
  LindoTagVisualRule
} from '../tokens/LindoCommunityTokens';
import {
  LINDO_BUILTIN_THEME_PACKS,
  LindoThemeExtensionEntry,
  LindoThemePack
} from '../tokens/LindoThemePacks';
import {
  getLindoBuiltinIconSpec,
  LINDO_ICON_NAMES,
  LindoIconVectorSpec
} from '../tokens/LindoIcons';
import { LindoMetrics } from '../tokens/LindoTokens';

export type LindoBrandVariant = 'auto' | 'amber_dawn' | 'ivory_glass' | 'obsidian_gold' | 'midnight_cobalt';
export type LindoPageLoaderVariant = 'auto' | 'brand' | 'spinner';
export type LindoPageLoaderStyle = 'auto' | 'amber-comet' | 'ink-pulse' | 'hairline-orbit' | 'ember-snow' | 'lantern-glow';

export function parseLindoPageLoaderStyle(raw?: string): LindoPageLoaderStyle | undefined {
  if (raw === undefined) {
    return undefined;
  }
  const clean: string = raw.trim().toLowerCase();
  if (clean === 'amber-comet') {
    return 'amber-comet';
  }
  if (clean === 'ink-pulse') {
    return 'ink-pulse';
  }
  if (clean === 'hairline-orbit') {
    return 'hairline-orbit';
  }
  if (clean === 'ember-snow') {
    return 'ember-snow';
  }
  if (clean === 'lantern-glow') {
    return 'lantern-glow';
  }
  return undefined;
}

export interface LindoComponentDefaults {
  readonly avatarAutoSiteRules: boolean;
  readonly topicRowCompact: boolean;
  readonly topicRowShowAvatar: boolean;
  readonly modalCloseOnScrim: boolean;
  readonly modalCloseOnEscape: boolean;
  readonly enableThemeTransitions: boolean;
  readonly loadingAnimated: boolean;
  readonly pageLoaderVariant: LindoPageLoaderVariant;
  readonly pageLoaderStyle: LindoPageLoaderStyle;
  readonly brandVariant: LindoBrandVariant;
}

export const DEFAULT_LINDO_COMPONENT_DEFAULTS: LindoComponentDefaults = {
  avatarAutoSiteRules: true,
  topicRowCompact: false,
  topicRowShowAvatar: true,
  modalCloseOnScrim: true,
  modalCloseOnEscape: true,
  enableThemeTransitions: true,
  loadingAnimated: true,
  pageLoaderVariant: 'brand',
  pageLoaderStyle: 'amber-comet',
  brandVariant: 'auto'
};

export interface LindoComponentDefaultsPatch {
  readonly avatarAutoSiteRules?: boolean;
  readonly topicRowCompact?: boolean;
  readonly topicRowShowAvatar?: boolean;
  readonly modalCloseOnScrim?: boolean;
  readonly modalCloseOnEscape?: boolean;
  readonly enableThemeTransitions?: boolean;
  readonly loadingAnimated?: boolean;
  readonly pageLoaderVariant?: LindoPageLoaderVariant;
  readonly pageLoaderStyle?: LindoPageLoaderStyle;
  readonly brandVariant?: LindoBrandVariant;
}

export function mergeLindoComponentDefaults(
  base: LindoComponentDefaults,
  patch?: LindoComponentDefaultsPatch
): LindoComponentDefaults {
  if (patch === undefined) {
    return base;
  }
  return {
    avatarAutoSiteRules: patch.avatarAutoSiteRules ?? base.avatarAutoSiteRules,
    topicRowCompact: patch.topicRowCompact ?? base.topicRowCompact,
    topicRowShowAvatar: patch.topicRowShowAvatar ?? base.topicRowShowAvatar,
    modalCloseOnScrim: patch.modalCloseOnScrim ?? base.modalCloseOnScrim,
    modalCloseOnEscape: patch.modalCloseOnEscape ?? base.modalCloseOnEscape,
    enableThemeTransitions: patch.enableThemeTransitions ?? base.enableThemeTransitions,
    loadingAnimated: patch.loadingAnimated ?? base.loadingAnimated,
    pageLoaderVariant: patch.pageLoaderVariant ?? base.pageLoaderVariant,
    pageLoaderStyle: patch.pageLoaderStyle ?? base.pageLoaderStyle,
    brandVariant: patch.brandVariant ?? base.brandVariant
  };
}

/** Runtime-extensible ThemePack registry (merges compiled SSOT packs + host app custom/seasonal packs). */
export class LindoThemePackRegistry {
  private static customPacks: Map<string, LindoThemePack> = new Map<string, LindoThemePack>();

  static register(pack: LindoThemePack): void {
    LindoThemePackRegistry.customPacks.set(pack.id, pack);
  }

  static unregister(id: string): void {
    LindoThemePackRegistry.customPacks.delete(id);
  }

  static clearCustom(): void {
    LindoThemePackRegistry.customPacks.clear();
  }

  static findById(id: string): LindoThemePack | undefined {
    if (id.length === 0) {
      return undefined;
    }
    const custom: LindoThemePack | undefined = LindoThemePackRegistry.customPacks.get(id);
    if (custom !== undefined) {
      return custom;
    }
    for (let i: number = 0; i < LINDO_BUILTIN_THEME_PACKS.length; i++) {
      if (LINDO_BUILTIN_THEME_PACKS[i].id === id) {
        return LINDO_BUILTIN_THEME_PACKS[i];
      }
    }
    return undefined;
  }

  static all(): LindoThemePack[] {
    const result: LindoThemePack[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i: number = 0; i < LINDO_BUILTIN_THEME_PACKS.length; i++) {
      const pack: LindoThemePack = LINDO_BUILTIN_THEME_PACKS[i];
      const override: LindoThemePack | undefined = LindoThemePackRegistry.customPacks.get(pack.id);
      result.push(override !== undefined ? override : pack);
      seen.add(pack.id);
    }
    LindoThemePackRegistry.customPacks.forEach((pack: LindoThemePack, id: string) => {
      if (!seen.has(id)) {
        result.push(pack);
      }
    });
    return result;
  }

  static extensionValue(pack: LindoThemePack | undefined, key: string): string | undefined {
    if (pack === undefined) {
      return undefined;
    }
    for (let i: number = 0; i < pack.extensions.length; i++) {
      const entry: LindoThemeExtensionEntry = pack.extensions[i];
      if (entry.key === key) {
        return entry.value;
      }
    }
    return undefined;
  }
}

/**
 * Process-wide shared animation ticker eliminating per-instance `setInterval` proliferation
 * across `LindoSkeleton` (900ms pulse), `LindoRefreshButton` / `LindoPageLoader` orbit (760ms spin),
 * and `LindoPageLoader` brand breathing (1400ms pulse).
 * Starts at most one interval per cadence when subscribers > 0 and clears immediately at 0.
 */
export class LindoSharedMotionTicker {
  private static pulseListeners: Set<() => void> = new Set<() => void>();
  private static pulseTimerId: number = -1;
  private static spinListeners: Set<() => void> = new Set<() => void>();
  private static spinTimerId: number = -1;
  private static brandPulseListeners: Set<() => void> = new Set<() => void>();
  private static brandPulseTimerId: number = -1;

  static subscribePulse(listener: () => void): void {
    LindoSharedMotionTicker.pulseListeners.add(listener);
    if (LindoSharedMotionTicker.pulseTimerId < 0) {
      LindoSharedMotionTicker.pulseTimerId = setInterval(() => {
        const snapshot: Array<() => void> = Array.from(LindoSharedMotionTicker.pulseListeners);
        for (let i: number = 0; i < snapshot.length; i++) {
          try {
            snapshot[i]();
          } catch (_err) {
            // Isolate individual subscriber exceptions so one failing widget never stalls the shared ticker
          }
        }
      }, LindoMetrics.MOTION_SKELETON_PULSE_MS);
    }
  }

  static unsubscribePulse(listener: () => void): void {
    LindoSharedMotionTicker.pulseListeners.delete(listener);
    if (LindoSharedMotionTicker.pulseListeners.size === 0 && LindoSharedMotionTicker.pulseTimerId >= 0) {
      clearInterval(LindoSharedMotionTicker.pulseTimerId);
      LindoSharedMotionTicker.pulseTimerId = -1;
    }
  }

  static subscribeSpin(listener: () => void): void {
    LindoSharedMotionTicker.spinListeners.add(listener);
    if (LindoSharedMotionTicker.spinTimerId < 0) {
      LindoSharedMotionTicker.spinTimerId = setInterval(() => {
        const snapshot: Array<() => void> = Array.from(LindoSharedMotionTicker.spinListeners);
        for (let i: number = 0; i < snapshot.length; i++) {
          try {
            snapshot[i]();
          } catch (_err) {
            // Isolate individual subscriber exceptions so one failing widget never stalls the shared ticker
          }
        }
      }, LindoMetrics.MOTION_REFRESH_SPIN_MS);
    }
  }

  static unsubscribeSpin(listener: () => void): void {
    LindoSharedMotionTicker.spinListeners.delete(listener);
    if (LindoSharedMotionTicker.spinListeners.size === 0 && LindoSharedMotionTicker.spinTimerId >= 0) {
      clearInterval(LindoSharedMotionTicker.spinTimerId);
      LindoSharedMotionTicker.spinTimerId = -1;
    }
  }

  static subscribeBrandPulse(listener: () => void): void {
    LindoSharedMotionTicker.brandPulseListeners.add(listener);
    if (LindoSharedMotionTicker.brandPulseTimerId < 0) {
      LindoSharedMotionTicker.brandPulseTimerId = setInterval(() => {
        const snapshot: Array<() => void> = Array.from(LindoSharedMotionTicker.brandPulseListeners);
        for (let i: number = 0; i < snapshot.length; i++) {
          try {
            snapshot[i]();
          } catch (_err) {
            // Isolate individual subscriber exceptions so one failing widget never stalls the shared ticker
          }
        }
      }, LindoMetrics.MOTION_BRAND_PULSE_MS);
    }
  }

  static unsubscribeBrandPulse(listener: () => void): void {
    LindoSharedMotionTicker.brandPulseListeners.delete(listener);
    if (LindoSharedMotionTicker.brandPulseListeners.size === 0 && LindoSharedMotionTicker.brandPulseTimerId >= 0) {
      clearInterval(LindoSharedMotionTicker.brandPulseTimerId);
      LindoSharedMotionTicker.brandPulseTimerId = -1;
    }
  }

  static pulseSubscriberCount(): number {
    return LindoSharedMotionTicker.pulseListeners.size;
  }

  static spinSubscriberCount(): number {
    return LindoSharedMotionTicker.spinListeners.size;
  }

  static brandPulseSubscriberCount(): number {
    return LindoSharedMotionTicker.brandPulseListeners.size;
  }

  static hasActivePulseTimer(): boolean {
    return LindoSharedMotionTicker.pulseTimerId >= 0;
  }

  static hasActiveSpinTimer(): boolean {
    return LindoSharedMotionTicker.spinTimerId >= 0;
  }

  static hasActiveBrandPulseTimer(): boolean {
    return LindoSharedMotionTicker.brandPulseTimerId >= 0;
  }

  static reset(): void {
    if (LindoSharedMotionTicker.pulseTimerId >= 0) {
      clearInterval(LindoSharedMotionTicker.pulseTimerId);
      LindoSharedMotionTicker.pulseTimerId = -1;
    }
    if (LindoSharedMotionTicker.spinTimerId >= 0) {
      clearInterval(LindoSharedMotionTicker.spinTimerId);
      LindoSharedMotionTicker.spinTimerId = -1;
    }
    if (LindoSharedMotionTicker.brandPulseTimerId >= 0) {
      clearInterval(LindoSharedMotionTicker.brandPulseTimerId);
      LindoSharedMotionTicker.brandPulseTimerId = -1;
    }
    LindoSharedMotionTicker.pulseListeners.clear();
    LindoSharedMotionTicker.spinListeners.clear();
    LindoSharedMotionTicker.brandPulseListeners.clear();
  }
}

/** Runtime-extensible vector icon registry supplementing the 157 built-in Lindo icons with change notifications. */
export class LindoIconRegistry {
  private static customIcons: Map<string, LindoIconVectorSpec> = new Map<string, LindoIconVectorSpec>();
  private static changeListeners: Set<() => void> = new Set<() => void>();

  private static notifyChanged(): void {
    const snapshot: Array<() => void> = Array.from(LindoIconRegistry.changeListeners);
    for (let i: number = 0; i < snapshot.length; i++) {
      try {
        snapshot[i]();
      } catch (_err) {
        // Isolate subscriber exceptions during broadcast
      }
    }
  }

  static subscribe(listener: () => void): void {
    LindoIconRegistry.changeListeners.add(listener);
  }

  static unsubscribe(listener: () => void): void {
    LindoIconRegistry.changeListeners.delete(listener);
  }

  static register(spec: LindoIconVectorSpec): void {
    LindoIconRegistry.customIcons.set(spec.name, spec);
    LindoIconRegistry.notifyChanged();
  }

  static unregister(name: string): void {
    LindoIconRegistry.customIcons.delete(name);
    LindoIconRegistry.notifyChanged();
  }

  static clearCustom(): void {
    LindoIconRegistry.customIcons.clear();
    LindoIconRegistry.notifyChanged();
  }

  static resolve(name: string): LindoIconVectorSpec | undefined {
    const custom: LindoIconVectorSpec | undefined = LindoIconRegistry.customIcons.get(name);
    if (custom !== undefined) {
      return custom;
    }
    return getLindoBuiltinIconSpec(name);
  }

  static listNames(): string[] {
    const names: string[] = LINDO_ICON_NAMES.slice();
    LindoIconRegistry.customIcons.forEach((_spec: LindoIconVectorSpec, key: string) => {
      if (names.indexOf(key) < 0) {
        names.push(key);
      }
    });
    return names;
  }
}

/** Runtime-extensible LINUX DO community category & tag visual rules. */
export class LindoCommunityRegistry {
  private static customCategories: LindoCategoryVisualRule[] = [];
  private static customTags: LindoTagVisualRule[] = [];

  static registerCategoryRule(rule: LindoCategoryVisualRule): void {
    const filtered: LindoCategoryVisualRule[] = [];
    for (let i: number = 0; i < LindoCommunityRegistry.customCategories.length; i++) {
      if (LindoCommunityRegistry.customCategories[i].id !== rule.id) {
        filtered.push(LindoCommunityRegistry.customCategories[i]);
      }
    }
    filtered.unshift(rule);
    LindoCommunityRegistry.customCategories = filtered;
  }

  static registerTagRule(rule: LindoTagVisualRule): void {
    const filtered: LindoTagVisualRule[] = [];
    for (let i: number = 0; i < LindoCommunityRegistry.customTags.length; i++) {
      if (LindoCommunityRegistry.customTags[i].id !== rule.id) {
        filtered.push(LindoCommunityRegistry.customTags[i]);
      }
    }
    filtered.unshift(rule);
    LindoCommunityRegistry.customTags = filtered;
  }

  static clearCustomRules(): void {
    LindoCommunityRegistry.customCategories = [];
    LindoCommunityRegistry.customTags = [];
  }

  static allCategoryRules(): LindoCategoryVisualRule[] {
    const merged: LindoCategoryVisualRule[] = [];
    for (let i: number = 0; i < LindoCommunityRegistry.customCategories.length; i++) {
      merged.push(LindoCommunityRegistry.customCategories[i]);
    }
    for (let i: number = 0; i < LINDO_CATEGORY_RULES.length; i++) {
      merged.push(LINDO_CATEGORY_RULES[i]);
    }
    return merged;
  }

  static allTagRules(): LindoTagVisualRule[] {
    const merged: LindoTagVisualRule[] = [];
    for (let i: number = 0; i < LindoCommunityRegistry.customTags.length; i++) {
      merged.push(LindoCommunityRegistry.customTags[i]);
    }
    for (let i: number = 0; i < LINDO_TAG_RULES.length; i++) {
      merged.push(LINDO_TAG_RULES[i]);
    }
    return merged;
  }
}

export interface LindoCategoryVisual {
  readonly iconName: string;
  readonly color: string;
  readonly restricted: boolean;
  readonly displayLabel: string;
}

function hasRestrictedLevelHint(raw: string): boolean {
  const lower: string = raw.toLowerCase();
  const idx: number = lower.indexOf('lv');
  if (idx < 0) {
    return false;
  }
  const rest: string = lower.slice(idx + 2).trim();
  return rest.startsWith('1') || rest.startsWith('2') || rest.startsWith('3');
}

export function resolveLindoCategoryVisual(
  categoryName: string,
  colorOverride: string = '',
  iconKeyOverride: string = '',
  restrictedOverride: boolean = false
): LindoCategoryVisual {
  const raw: string = categoryName.trim();
  const parts: string[] = raw.split(',').map((s: string) => s.trim()).filter((s: string) => s.length > 0);
  const displayLabel: string = parts.length > 0 ? parts.join(' · ') : raw;
  const base: string = parts.length > 0 ? parts[0] : raw;
  const key: string = iconKeyOverride.trim().toLowerCase();
  const rules: LindoCategoryVisualRule[] = LindoCommunityRegistry.allCategoryRules();

  let matched: LindoCategoryVisualRule | undefined = undefined;
  if (key.length > 0) {
    for (let i: number = 0; i < rules.length; i++) {
      if (rules[i].iconKey.toLowerCase() === key || rules[i].id.toLowerCase() === key) {
        matched = rules[i];
        break;
      }
    }
  }
  if (matched === undefined && base.length > 0) {
    for (let i: number = 0; i < rules.length; i++) {
      const rule: LindoCategoryVisualRule = rules[i];
      for (let j: number = 0; j < rule.keywords.length; j++) {
        if (base.indexOf(rule.keywords[j]) >= 0) {
          matched = rule;
          break;
        }
      }
      if (matched !== undefined) {
        break;
      }
    }
  }

  let hasRestrictedKw: boolean = false;
  for (let i: number = 0; i < LINDO_RESTRICTED_CATEGORY_KEYWORDS.length; i++) {
    if (base.indexOf(LINDO_RESTRICTED_CATEGORY_KEYWORDS[i]) >= 0) {
      hasRestrictedKw = true;
      break;
    }
  }

  const restricted: boolean = restrictedOverride ||
    (matched !== undefined && matched.restricted) ||
    hasRestrictedLevelHint(raw) ||
    hasRestrictedKw;

  const trimmedOverride: string = colorOverride.trim();
  const resolvedColor: string = trimmedOverride.length > 0
    ? (trimmedOverride.startsWith('#') ? trimmedOverride : `#${trimmedOverride}`)
    : (matched !== undefined ? matched.color : LINDO_DEFAULT_CATEGORY_COLOR);

  return {
    iconName: matched !== undefined ? matched.iconName : LINDO_DEFAULT_CATEGORY_ICON_NAME,
    color: resolvedColor,
    restricted: restricted,
    displayLabel: displayLabel
  };
}

export interface LindoTagVisual {
  readonly iconName: string;
  readonly color: string;
}

export function resolveLindoTagVisual(tagName: string): LindoTagVisual | undefined {
  let clean: string = tagName.trim();
  while (clean.startsWith('#')) {
    clean = clean.slice(1).trim();
  }
  if (clean.length === 0) {
    return undefined;
  }
  const lower: string = clean.toLowerCase();
  const rules: LindoTagVisualRule[] = LindoCommunityRegistry.allTagRules();

  for (let i: number = 0; i < rules.length; i++) {
    const rule: LindoTagVisualRule = rules[i];
    if (rule.exact.indexOf(clean) >= 0 || rule.exactLower.indexOf(lower) >= 0) {
      return { iconName: rule.iconName, color: rule.color };
    }
  }
  for (let i: number = 0; i < rules.length; i++) {
    const rule: LindoTagVisualRule = rules[i];
    for (let j: number = 0; j < rule.contains.length; j++) {
      if (clean.indexOf(rule.contains[j]) >= 0) {
        return { iconName: rule.iconName, color: rule.color };
      }
    }
  }
  return undefined;
}

export type LindoAvatarGlowKind = 'none' | 'blue' | 'gold';

function normalizeUsername(username: string): string {
  let clean: string = username.trim();
  if (clean.startsWith('@')) {
    clean = clean.slice(1);
  }
  return clean.trim().toLowerCase();
}

export function isLindoSquareAvatarUser(username: string): boolean {
  const lower: string = normalizeUsername(username);
  return lower.length > 0 && LINDO_SQUARE_AVATAR_USERS.indexOf(lower) >= 0;
}

export function resolveLindoAvatarGlow(username: string, primaryGroupName: string = ''): LindoAvatarGlowKind {
  const lowerUser: string = normalizeUsername(username);
  if (lowerUser.length > 0 && LINDO_BLUE_GLOW_USERS.indexOf(lowerUser) >= 0) {
    return 'blue';
  }
  const lowerGroup: string = primaryGroupName.trim().toLowerCase();
  if (lowerGroup.length > 0 && LINDO_GOLD_GLOW_GROUPS.indexOf(lowerGroup) >= 0) {
    return 'gold';
  }
  return 'none';
}

export function resolveLindoAvatarGlowColor(kind: LindoAvatarGlowKind): string {
  if (kind === 'blue') {
    return LINDO_BLUE_GLOW_COLOR;
  }
  if (kind === 'gold') {
    return LINDO_GOLD_GLOW_COLOR;
  }
  return 'transparent';
}

export function isLindoHolographicTitle(title: string): boolean {
  const lower: string = title.trim().toLowerCase();
  if (lower.length === 0) {
    return false;
  }
  for (let i: number = 0; i < LINDO_HOLOGRAPHIC_TITLES.length; i++) {
    if (lower === LINDO_HOLOGRAPHIC_TITLES[i].toLowerCase()) {
      return true;
    }
  }
  return false;
}

export type LindoBadgeTier = 'gold' | 'silver' | 'bronze';

export function resolveLindoBadgeTierFromId(id: number): LindoBadgeTier {
  if (id === 1) {
    return 'gold';
  }
  if (id === 2) {
    return 'silver';
  }
  return 'bronze';
}

export function resolveLindoBadgeTierLabel(tier: LindoBadgeTier): string {
  if (tier === 'gold') {
    return '金徽章';
  }
  if (tier === 'silver') {
    return '银徽章';
  }
  return '铜徽章';
}

export function resolveLindoBadgeTierColor(tier: LindoBadgeTier): string {
  if (tier === 'gold') {
    return LINDO_BADGE_GOLD_COLOR;
  }
  if (tier === 'silver') {
    return LINDO_BADGE_SILVER_COLOR;
  }
  return LINDO_BADGE_BRONZE_COLOR;
}

/** Computes relative luminance [0, 1] of a #RRGGBB hex string to pick dark/light checkmark contrast. */
export function lindoHexLuminance(hexColor: string): number {
  const raw: string = hexColor.trim();
  if (!raw.startsWith('#')) {
    return 0;
  }
  const body: string = raw.length === 9 ? raw.slice(3) : raw.slice(1);
  if (body.length !== 6) {
    return 0;
  }
  const r: number = parseInt(body.slice(0, 2), 16) / 255;
  const g: number = parseInt(body.slice(2, 4), 16) / 255;
  const b: number = parseInt(body.slice(4, 6), 16) / 255;
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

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

const BOOST_SHORTCODE_REGEX: RegExp = /:[a-z0-9_+-]+(?::t[2-6])?:/gi;

function isEmojiCodePoint(cp: number): boolean {
  return (cp >= 0x1F300 && cp <= 0x1FAFF) ||
    (cp >= 0x2600 && cp <= 0x27BF) ||
    (cp >= 0x1F1E6 && cp <= 0x1F1FF) ||
    cp === 0x2764 || cp === 0x270B || cp === 0x2728;
}

/**
 * Counts visible grapheme-like units & emojis (including `:shortcode:` Discourse emojis)
 * for LINUX DO floor Boost validation (max 16 chars / max 5 emojis). 1:1 parity with Android Compose.
 */
export function computeLindoBoostStats(
  raw: string,
  maxVisibleLength: number = LINDO_BOOST_MAX_LENGTH,
  maxEmojiCount: number = LINDO_BOOST_MAX_EMOJIS
): LindoBoostStats {
  const trimmed: string = raw.trim();
  if (trimmed.length === 0) {
    return {
      visibleLength: 0,
      emojiCount: 0,
      maxVisibleLength: maxVisibleLength,
      maxEmojiCount: maxEmojiCount,
      canAddEmoji: maxEmojiCount > 0,
      exceedsLength: false,
      exceedsEmojiLimit: false,
      canSubmit: false
    };
  }
  let shortcodes: number = 0;
  const replaced: string = trimmed.replace(BOOST_SHORTCODE_REGEX, () => {
    shortcodes += 1;
    return '\uFFFC';
  });
  let visible: number = 0;
  let unicodeEmojis: number = 0;
  let i: number = 0;
  while (i < replaced.length) {
    const cp: number | undefined = replaced.codePointAt(i);
    if (cp === undefined) {
      break;
    }
    const step: number = cp > 0xFFFF ? 2 : 1;
    if (cp === 0xFE0F || cp === 0xFE0E || cp === 0x200D) {
      i += step;
      if (cp === 0x200D && i < replaced.length) {
        const nextCp: number | undefined = replaced.codePointAt(i);
        i += (nextCp !== undefined && nextCp > 0xFFFF) ? 2 : 1;
      }
      continue;
    }
    visible += 1;
    if (cp !== 0xFFFC && isEmojiCodePoint(cp)) {
      unicodeEmojis += 1;
    }
    i += step;
  }
  const emojiCount: number = Math.min(999, shortcodes + unicodeEmojis);
  const exceedsLength: boolean = visible > maxVisibleLength;
  const exceedsEmojiLimit: boolean = emojiCount > maxEmojiCount;
  return {
    visibleLength: visible,
    emojiCount: emojiCount,
    maxVisibleLength: maxVisibleLength,
    maxEmojiCount: maxEmojiCount,
    canAddEmoji: emojiCount < maxEmojiCount,
    exceedsLength: exceedsLength,
    exceedsEmojiLimit: exceedsEmojiLimit,
    canSubmit: visible > 0 && !exceedsLength && !exceedsEmojiLimit
  };
}

export interface LindoTopicLinkMatch {
  readonly topicId: number;
  readonly postNumber: number;
  readonly url: string;
}

/** Detects a pasted `https://linux.do/t/...` direct topic URL for CommandSearch instant jump. */
export function detectLindoTopicLink(query: string): LindoTopicLinkMatch | undefined {
  const trimmed: string = query.trim();
  const lower: string = trimmed.toLowerCase();
  if (!lower.startsWith('https://linux.do/t/') && !lower.startsWith('http://linux.do/t/')) {
    return undefined;
  }
  if (trimmed.indexOf(' ') >= 0) {
    return undefined;
  }
  const idx: number = lower.indexOf('linux.do/t/');
  const after: string = trimmed.slice(idx + 'linux.do/t/'.length);
  const clean: string = after.split('?')[0].split('#')[0];
  const segments: string[] = clean.split('/').filter((s: string) => s.length > 0);
  let topicId: number = -1;
  let postNumber: number = 0;
  for (let i: number = 0; i < segments.length; i++) {
    const n: number = Number(segments[i]);
    if (Number.isInteger(n) && n > 0) {
      if (topicId < 0) {
        topicId = n;
      } else {
        postNumber = n;
        break;
      }
    }
  }
  if (topicId < 0) {
    return undefined;
  }
  return {
    topicId: topicId,
    postNumber: postNumber,
    url: trimmed
  };
}

/** Canonical 3-tier external link safety classification (Blocker #7). */
export type LindoExternalLinkTier = 'safe' | 'external' | 'risky';

/**
 * Resolves effective 3-tier external link safety tier with backwards-compatible legacy `risky` fallback.
 */
export function resolveLindoExternalLinkTier(
  tier: LindoExternalLinkTier,
  legacyRisky: boolean = false
): LindoExternalLinkTier {
  if (tier === 'external' && legacyRisky) {
    return 'risky';
  }
  return tier;
}

/**
 * Resolves LD-211 functional refresh rotation eligibility:
 * `(animated && defaultsLoadingAnimated) && (keepSpinOnReduceMotion || !reduceMotion)`.
 */
export function resolveLindoRefreshShouldAnimate(
  animated: boolean,
  defaultsLoadingAnimated: boolean,
  keepSpinOnReduceMotion: boolean,
  reduceMotion: boolean
): boolean {
  return animated && defaultsLoadingAnimated && (keepSpinOnReduceMotion || !reduceMotion);
}

/**
 * Clamps progress to [0, 1] for determinate mode, or returns -1 for indeterminate mode (`< 0` or non-finite).
 */
export function clampLindoProgress(progress: number): number {
  if (!Number.isFinite(progress) || progress < 0) {
    return -1;
  }
  if (progress > 1) {
    return 1;
  }
  return progress;
}

/** Formats determinate [0, 1] progress into a rounded percentage string (empty string if indeterminate). */
export function formatLindoProgressPercent(progress: number): string {
  const clamped: number = clampLindoProgress(progress);
  if (clamped < 0) {
    return '';
  }
  return `${Math.round(clamped * 100)}%`;
}

/** Normalizes a community username to `@handle` without double `@@` (LD-222). */
export function normalizeLindoUserHandle(username: string): string {
  let clean: string = username.trim();
  while (clean.startsWith('@')) {
    clean = clean.slice(1).trim();
  }
  return clean.length > 0 ? `@${clean}` : '';
}

/** Formats badge count with unified max cap (default 99 -> "99+"). */
export function formatLindoBadgeCount(count: number, maxCount: number = 99): string {
  const safeMax: number = Math.max(1, Math.floor(maxCount));
  const safeCount: number = Math.max(0, Math.floor(count));
  return safeCount > safeMax ? `${safeMax}+` : `${safeCount}`;
}

/** Shifts a YYYY-MM-DD ISO date string by `deltaDays`, falling back to today if invalid. */
export function shiftLindoIsoDate(iso: string, deltaDays: number): string {
  const parts: string[] = iso.trim().split('-');
  let base: Date = new Date();
  if (parts.length === 3) {
    const y: number = Number(parts[0]);
    const m: number = Number(parts[1]);
    const d: number = Number(parts[2]);
    if (Number.isInteger(y) && Number.isInteger(m) && Number.isInteger(d) && y >= 1970 && m >= 1 && m <= 12 && d >= 1 && d <= 31) {
      base = new Date(y, m - 1, d);
    }
  }
  const shifted: Date = new Date(base.getFullYear(), base.getMonth(), base.getDate() + deltaDays);
  const sy: string = `${shifted.getFullYear()}`;
  const sm: string = `${shifted.getMonth() + 1}`.padStart(2, '0');
  const sd: string = `${shifted.getDate()}`.padStart(2, '0');
  return `${sy}-${sm}-${sd}`;
}

/** Clamps split-pane list width within [minVp, maxVp]. */
export function clampLindoSplitWidth(widthVp: number, minVp: number, maxVp: number): number {
  const safeMin: number = Math.max(160, Math.min(minVp, maxVp));
  const safeMax: number = Math.max(safeMin, maxVp);
  return Math.max(safeMin, Math.min(safeMax, Math.round(widthVp)));
}

/** Clamps lightbox gallery index within [0, total - 1]. */
export function clampLindoLightboxIndex(index: number, total: number): number {
  if (total <= 0) {
    return 0;
  }
  return Math.max(0, Math.min(total - 1, Math.floor(index)));
}

/** Enforces the maximum 5-destination contract on bottom navigation bars. */
export function sliceLindoBottomNavItems<T>(items: T[]): T[] {
  return items.slice(0, 5);
}

/** Shared reply quote preview model for `LindoChatBubble` & `LindoChatComposerBar`. */
export interface LindoChatReplyPreview {
  readonly authorName: string;
  readonly excerpt: string;
  readonly onJump?: () => void;
}

/** Chat message delivery status enum (`LD-CHAT-BUBBLE`). */
export type LindoChatMessageStatus = 'sending' | 'sent' | 'failed';

/** Clamps a 1-based floor number within [1, max(1, totalFloors)]. */
export function clampLindoFloor(floor: number, totalFloors: number): number {
  const safeTotal: number = Math.max(1, Math.floor(totalFloors));
  const safeFloor: number = Number.isFinite(floor) ? Math.floor(floor) : 1;
  return Math.max(1, Math.min(safeTotal, safeFloor));
}

/** Computes target floor from vertical track offset & track height (zero runaway cumulative steps). */
export function computeLindoScrubFloor(offsetY: number, trackHeight: number, totalFloors: number): number {
  const safeTotal: number = Math.max(1, Math.floor(totalFloors));
  if (safeTotal <= 1 || trackHeight <= 0 || !Number.isFinite(offsetY)) {
    return 1;
  }
  const ratio: number = Math.max(0, Math.min(1, offsetY / trackHeight));
  return Math.max(1, Math.min(safeTotal, 1 + Math.round(ratio * (safeTotal - 1))));
}

/** Computes 0..100 poll option percentage with optional explicit override. */
export function computeLindoPollPercent(
  votes: number,
  totalVotes: number,
  percentOverride?: number
): number {
  if (percentOverride !== undefined && Number.isFinite(percentOverride)) {
    return Math.max(0, Math.min(100, Math.round(percentOverride)));
  }
  const safeTotal: number = Math.max(0, totalVotes);
  if (safeTotal <= 0) {
    return 0;
  }
  return Math.max(0, Math.min(100, Math.round((Math.max(0, votes) * 100) / safeTotal)));
}

/** Validates whether a poll submission satisfies min..max bounds and open/idle state. */
export function canSubmitLindoPoll(
  selectedCount: number,
  minSelections: number,
  maxSelections: number,
  closed: boolean,
  submitting: boolean
): boolean {
  if (closed || submitting) {
    return false;
  }
  const safeMin: number = Math.max(1, Math.floor(minSelections));
  const safeMax: number = Math.max(safeMin, Math.floor(maxSelections));
  return selectedCount >= safeMin && selectedCount <= safeMax;
}

/** Strips whitespace and leading `#` markers from a raw tag candidate. */
export function normalizeLindoTagCandidate(raw: string): string {
  let clean: string = raw.trim();
  while (clean.startsWith('#')) {
    clean = clean.slice(1).trim();
  }
  return clean;
}

/** Adds a normalized tag with case-insensitive deduplication and `maxTags` limit. */
export function addLindoTag(tags: string[], candidate: string, maxTags: number = 5): string[] {
  const clean: string = normalizeLindoTagCandidate(candidate);
  const safeMax: number = Math.max(1, Math.floor(maxTags));
  if (clean.length === 0 || tags.length >= safeMax) {
    return tags.slice();
  }
  const lower: string = clean.toLowerCase();
  for (let i: number = 0; i < tags.length; i++) {
    if (normalizeLindoTagCandidate(tags[i]).toLowerCase() === lower) {
      return tags.slice();
    }
  }
  const next: string[] = tags.slice();
  next.push(clean);
  return next;
}

/** Removes the trailing tag from a tag array (Backspace on empty input). */
export function removeLastLindoTag(tags: string[]): string[] {
  if (tags.length === 0) {
    return [];
  }
  return tags.slice(0, tags.length - 1);
}

/** Filters tag suggestions excluding already-selected tags and matching optional query substring. */
export function filterLindoTagSuggestions(
  suggestions: string[],
  existingTags: string[],
  query: string = ''
): string[] {
  const existingSet: Set<string> = new Set<string>();
  for (let i: number = 0; i < existingTags.length; i++) {
    existingSet.add(normalizeLindoTagCandidate(existingTags[i]).toLowerCase());
  }
  const q: string = normalizeLindoTagCandidate(query).toLowerCase();
  const seen: Set<string> = new Set<string>();
  const out: string[] = [];
  for (let i: number = 0; i < suggestions.length; i++) {
    const clean: string = normalizeLindoTagCandidate(suggestions[i]);
    if (clean.length === 0) {
      continue;
    }
    const lower: string = clean.toLowerCase();
    if (existingSet.has(lower) || seen.has(lower)) {
      continue;
    }
    if (q.length > 0 && lower.indexOf(q) < 0) {
      continue;
    }
    seen.add(lower);
    out.push(clean);
  }
  return out;
}

/** Toggles an accordion section key respecting `allowMultiple`. */
export function toggleLindoAccordionKeys(
  currentKeys: string[],
  key: string,
  allowMultiple: boolean = true
): string[] {
  const idx: number = currentKeys.indexOf(key);
  if (idx >= 0) {
    const removed: string[] = [];
    for (let i: number = 0; i < currentKeys.length; i++) {
      if (currentKeys[i] !== key) {
        removed.push(currentKeys[i]);
      }
    }
    return removed;
  }
  if (!allowMultiple) {
    return [key];
  }
  const next: string[] = currentKeys.slice();
  next.push(key);
  return next;
}

/** Clamps a 1-based revision number within [1, max(1, totalVersions)]. */
export function clampLindoRevisionVersion(version: number, totalVersions: number): number {
  const safeTotal: number = Math.max(1, Math.floor(totalVersions));
  const safeVer: number = Number.isFinite(version) ? Math.floor(version) : 1;
  return Math.max(1, Math.min(safeTotal, safeVer));
}

/** Clamps a TOC heading level within [1, 4]. */
export function clampLindoTocLevel(level: number): number {
  if (!Number.isFinite(level)) {
    return 1;
  }
  return Math.max(1, Math.min(4, Math.floor(level)));
}

/** Magnetic horizontal edge for `LindoFloatingEdgeFab` (`LD-EDGE-FAB`). */
export type LindoFabEdge = 'left' | 'right';

/** Clamps a floating FAB vertical ratio within [minRatio, maxRatio] (normalized 0..1). */
export function clampLindoFabYRatio(
  ratio: number,
  minRatio: number = 0.15,
  maxRatio: number = 0.85
): number {
  const safeMin: number = Number.isFinite(minRatio) ? Math.max(0, Math.min(1, minRatio)) : 0.15;
  const safeMax: number = Number.isFinite(maxRatio) ? Math.max(safeMin, Math.min(1, maxRatio)) : Math.max(safeMin, 0.85);
  if (!Number.isFinite(ratio)) {
    return Math.max(safeMin, Math.min(safeMax, 0.78));
  }
  return Math.max(safeMin, Math.min(safeMax, ratio));
}

/** Resolves magnetic left/right edge snap from horizontal center position within container width. */
export function resolveLindoFabEdgeSnap(
  centerX: number,
  containerWidth: number,
  fallback: LindoFabEdge = 'right'
): LindoFabEdge {
  if (!Number.isFinite(centerX) || !Number.isFinite(containerWidth) || containerWidth <= 0) {
    return fallback;
  }
  return centerX < containerWidth / 2 ? 'left' : 'right';
}

/** Computes damped pull-to-refresh indicator offset after subtracting dead zone. */
export function computeLindoPullRefreshOffset(
  deltaY: number,
  deadZonePx: number = 16,
  thresholdPx: number = 64
): number {
  if (!Number.isFinite(deltaY)) {
    return 0;
  }
  const safeDead: number = Math.max(0, Number.isFinite(deadZonePx) ? deadZonePx : 16);
  const safeThreshold: number = Math.max(24, Number.isFinite(thresholdPx) ? thresholdPx : 64);
  if (deltaY <= safeDead) {
    return 0;
  }
  const raw: number = deltaY - safeDead;
  const maxPull: number = Math.round(safeThreshold * 1.6);
  if (raw <= safeThreshold) {
    return Math.round(raw);
  }
  const extra: number = (raw - safeThreshold) * 0.35;
  return Math.min(maxPull, Math.round(safeThreshold + extra));
}

/** Returns true when a pull-to-refresh gesture has crossed the release threshold. */
export function isLindoPullRefreshArmed(
  pullOffset: number,
  thresholdPx: number = 64
): boolean {
  const safeThreshold: number = Math.max(24, Number.isFinite(thresholdPx) ? thresholdPx : 64);
  return Number.isFinite(pullOffset) && pullOffset >= safeThreshold;
}

const ISO_DATE_STRICT_RE: RegExp = /^(\d{4})-(\d{2})-(\d{2})$/;

/** Strictly validates a `YYYY-MM-DD` calendar ISO date string (rejects invalid dates like `2026-02-30`). */
export function isLindoIsoDateValid(iso: string): boolean {
  const clean: string = iso.trim();
  const m: RegExpExecArray | null = ISO_DATE_STRICT_RE.exec(clean);
  if (m === null) {
    return false;
  }
  const y: number = Number(m[1]);
  const mo: number = Number(m[2]);
  const d: number = Number(m[3]);
  if (!Number.isInteger(y) || !Number.isInteger(mo) || !Number.isInteger(d)) {
    return false;
  }
  if (y < 1970 || y > 2100 || mo < 1 || mo > 12 || d < 1 || d > 31) {
    return false;
  }
  const check: Date = new Date(Date.UTC(y, mo - 1, d));
  return check.getUTCFullYear() === y && check.getUTCMonth() === mo - 1 && check.getUTCDate() === d;
}

/** Returns true when both ISO dates are valid and `afterIso > beforeIso`. */
export function isLindoDateRangeInverted(afterIso: string, beforeIso: string): boolean {
  if (!isLindoIsoDateValid(afterIso) || !isLindoIsoDateValid(beforeIso)) {
    return false;
  }
  return afterIso.trim() > beforeIso.trim();
}

/**
 * Validates whether a 429-safe date range bar can emit `onApply`.
 * Gates strictly on `isEnabled`, valid ISO dates, and non-inverted range — host transient
 * errors in `errorText` must NOT permanently disable Apply or block retries.
 */
export function canApplyLindoDateRange(
  afterIso: string,
  beforeIso: string,
  _externalError: string = '',
  isEnabled: boolean = true
): boolean {
  if (!isEnabled) {
    return false;
  }
  if (!isLindoIsoDateValid(afterIso) || !isLindoIsoDateValid(beforeIso)) {
    return false;
  }
  return !isLindoDateRangeInverted(afterIso, beforeIso);
}

/** Clamps shortcut guide column count to [1, 3]. */
export function clampLindoShortcutColumns(columns: number): number {
  if (!Number.isFinite(columns)) {
    return 2;
  }
  return Math.max(1, Math.min(3, Math.floor(columns)));
}

/** Formats in-topic find counter text (`active/total`, `'无匹配'`, or `''`). */
export function formatLindoFindMatchCounter(
  query: string,
  activeMatch: number,
  totalMatches: number
): string {
  const safeTotal: number = Number.isFinite(totalMatches) ? Math.max(0, Math.floor(totalMatches)) : 0;
  if (safeTotal <= 0) {
    return query.trim().length > 0 ? '无匹配' : '';
  }
  const safeActive: number = Number.isFinite(activeMatch)
    ? Math.max(0, Math.min(safeTotal, Math.floor(activeMatch)))
    : 0;
  return `${safeActive}/${safeTotal}`;
}
