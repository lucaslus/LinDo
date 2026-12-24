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

export interface LindoComponentDefaults {
  readonly avatarAutoSiteRules: boolean;
  readonly topicRowCompact: boolean;
  readonly topicRowShowAvatar: boolean;
  readonly modalCloseOnScrim: boolean;
  readonly modalCloseOnEscape: boolean;
  readonly enableThemeTransitions: boolean;
}

export const DEFAULT_LINDO_COMPONENT_DEFAULTS: LindoComponentDefaults = {
  avatarAutoSiteRules: true,
  topicRowCompact: false,
  topicRowShowAvatar: true,
  modalCloseOnScrim: true,
  modalCloseOnEscape: true,
  enableThemeTransitions: true
};

export interface LindoComponentDefaultsPatch {
  readonly avatarAutoSiteRules?: boolean;
  readonly topicRowCompact?: boolean;
  readonly topicRowShowAvatar?: boolean;
  readonly modalCloseOnScrim?: boolean;
  readonly modalCloseOnEscape?: boolean;
  readonly enableThemeTransitions?: boolean;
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
    enableThemeTransitions: patch.enableThemeTransitions ?? base.enableThemeTransitions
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
 * across `LindoSkeleton` (900ms pulse) and `LindoRefreshButton` (760ms spin).
 * Starts at most one interval per cadence when subscribers > 0 and clears immediately at 0.
 */
export class LindoSharedMotionTicker {
  private static pulseListeners: Set<() => void> = new Set<() => void>();
  private static pulseTimerId: number = -1;
  private static spinListeners: Set<() => void> = new Set<() => void>();
  private static spinTimerId: number = -1;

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
      }, 900);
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
      }, 760);
    }
  }

  static unsubscribeSpin(listener: () => void): void {
    LindoSharedMotionTicker.spinListeners.delete(listener);
    if (LindoSharedMotionTicker.spinListeners.size === 0 && LindoSharedMotionTicker.spinTimerId >= 0) {
      clearInterval(LindoSharedMotionTicker.spinTimerId);
      LindoSharedMotionTicker.spinTimerId = -1;
    }
  }

  static pulseSubscriberCount(): number {
    return LindoSharedMotionTicker.pulseListeners.size;
  }

  static spinSubscriberCount(): number {
    return LindoSharedMotionTicker.spinListeners.size;
  }

  static hasActivePulseTimer(): boolean {
    return LindoSharedMotionTicker.pulseTimerId >= 0;
  }

  static hasActiveSpinTimer(): boolean {
    return LindoSharedMotionTicker.spinTimerId >= 0;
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
    LindoSharedMotionTicker.pulseListeners.clear();
    LindoSharedMotionTicker.spinListeners.clear();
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
