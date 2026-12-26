// @contract
// Owned state:    none (persists UI/layout/reading/ECH preferences via PreferenceBackend)
// Inputs/Events:  loadPreferences, save*, browserAgentChanged, load/save MiniApps/BookmarkTags/Floors/Reactions/Categories/EchRouting/DismissMap
// Forbidden:      UI imports, ArkWeb, AccountVault secrets
// Log tag:        [harmony.storage.prefs]
// Targeted test:  node scripts/test-harmony-regressions.cjs

import { preferences } from '@kit.ArkData';
import { AppearanceMode, BrandThemeKey, ColorSchemePreset, findBrandTheme, normalizeColorSchemePreset } from '../theme/LinDoPalette';
import { asRecord, readNum } from '../model/LinuxDoModels';
import { GuestChoice, StoredPreferencesSnapshot } from './SessionModels';
import { PreferenceBackend } from './PreferenceBackend';

export class PreferencesStore {
  private static readonly KEY_APPEARANCE: string = 'appearance';
  private static readonly KEY_LIGHTWEIGHT: string = 'lightweight_style';
  private static readonly KEY_THEME: string = 'brand_theme';
  private static readonly KEY_COLOR_SCHEME: string = 'color_scheme_preset';
  private static readonly KEY_FONT_SCALE_INDEX: string = 'font_scale_index';
  private static readonly KEY_GUEST_ENTERED: string = 'guest_entered';
  private static readonly KEY_GUEST_CHOICE: string = 'guest_choice_v1';
  private static readonly KEY_LAST_USERNAME: string = 'last_username';
  private static readonly KEY_COMPACT_FEED: string = 'compact_feed_v2';
  private static readonly KEY_WIDE_SPLIT: string = 'wide_split_enabled';
  private static readonly KEY_SPLIT_FRACTION: string = 'ui_split_fraction';
  private static readonly KEY_ENABLE_ANIMATIONS: string = 'enable_animations';
  private static readonly KEY_SHOW_HOME_MOTTO: string = 'show_home_motto_v1';
  private static readonly KEY_AUTO_OPEN_FIRST_TOPIC: string = 'auto_open_first_topic_v1';
  private static readonly KEY_KEEP_OPEN_TOPICS: string = 'keep_open_topics_v1';
  private static readonly KEY_REMEMBER_READING_FLOOR: string = 'ui_remember_reading_floor';
  private static readonly KEY_EXPAND_FLOOR_REPLIES_BY_DEFAULT: string = 'ui_expand_floor_replies_by_default';
  private static readonly KEY_FLAT_POST_STREAM_LAYOUT: string = 'ui_flat_post_stream_layout';
  private static readonly KEY_QUICK_SILENT_BOOKMARK: string = 'ui_quick_silent_bookmark';
  private static readonly KEY_SHOW_POST_SIGNATURES: string = 'ui_show_post_signatures';
  private static readonly KEY_PLAY_ANIMATED_SIGNATURES: string = 'ui_play_animated_signatures';
  private static readonly KEY_READER_FONT_FAMILY: string = 'ui_reader_font_family';
  private static readonly KEY_READER_FONT_STEP: string = 'ui_reader_font_step';
  private static readonly KEY_READER_WIDTH_MODE: string = 'ui_reader_width_mode';
  private static readonly KEY_READER_PAPER_MODE: string = 'ui_reader_paper_mode';
  private static readonly KEY_LOCK_PHONE_PORTRAIT: string = 'ui_lock_phone_portrait';
  private static readonly KEY_PENDING_FEED_NEW_TOPICS_ONLY: string = 'ui_pending_feed_new_topics_only';
  private static readonly KEY_MINI_APPS_PREFIX: string = 'lindo_mini_apps_v1_';
  private static readonly KEY_BOOKMARK_TAGS_PREFIX: string = 'lindo_bookmark_tags_';
  private static readonly KEY_LAST_VIEWED_FLOORS: string = 'topic_last_viewed_floors';
  private static readonly KEY_CHAT_READ_LEDGER: string = 'chat_read_ledger_v1';
  private static readonly KEY_NOTIF_READ_LEDGER: string = 'notif_read_ledger_v1';
  private static readonly KEY_NAV_ORDER: string = 'nav_order_v1';
  private static readonly KEY_DISCOVER_SECTION_ORDER: string = 'discover_section_order_v1';
  private static readonly KEY_ENABLED_REACTIONS: string = 'enabled_reactions_v1';
  private static readonly KEY_ECH_ROUTING_MODE_V3: string = 'ech_routing_mode_v3';
  private static readonly KEY_ECH_ROUTING_MODE: string = 'ech_routing_mode_v2';
  private static readonly KEY_APP_ICON_ARTWORK: string = 'app_icon_artwork_v1';
  private static readonly KEY_APP_ICON_BG: string = 'app_icon_bg_v1';
  private static readonly KEY_APP_ICON_V4_MIGRATED: string = 'app_icon_v4_migrated_v1';
  private static readonly KEY_LAST_PROMPTED_RELEASE: string = 'last_prompted_release_v1';
  private static readonly KEY_CHALLENGE_LOOP_DISMISS: string = 'challenge_loop_dismiss_v1';
  private static readonly KEY_CACHED_CATEGORIES: string = 'cached_categories_v1';

  static browserAgentChanged(digest: string): boolean {
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    if (p === null || digest.length === 0) {
      return false;
    }
    const key: string = 'arkweb_ua_sha256';
    const prev: string = PreferenceBackend.readPart<string>(key, () => p.getSync(key, '') as string, '');
    if (prev !== digest) {
      PreferenceBackend.putSyncAndFlush(key, digest);
    }
    return prev.length > 0 && prev !== digest;
  }

  static loadPreferences(): StoredPreferencesSnapshot {
    const snap: StoredPreferencesSnapshot = new StoredPreferencesSnapshot();
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    if (p === null) {
      return snap;
    }
    const rawAppearance: string = PreferenceBackend.readPart<string>('appearance', () => p.getSync(PreferencesStore.KEY_APPEARANCE, 'system') as string, 'system');
    if (rawAppearance === 'light' || rawAppearance === 'dark' || rawAppearance === 'system') {
      snap.appearance = rawAppearance;
    }
    const rawTheme: string = PreferenceBackend.readPart<string>('theme', () => p.getSync(PreferencesStore.KEY_THEME, 'WARM_ORANGE') as string, 'WARM_ORANGE');
    snap.themeKey = findBrandTheme(rawTheme).key;
    snap.colorSchemePreset = normalizeColorSchemePreset(PreferenceBackend.readPart<string>('colorSchemePreset',
      () => p.getSync(PreferencesStore.KEY_COLOR_SCHEME, 'lindo_default') as string, 'lindo_default'));
    snap.lightweight = PreferenceBackend.readPart<boolean>('lightweight',
      () => p.getSync(PreferencesStore.KEY_LIGHTWEIGHT, false) as boolean, false);
    const rawScaleIdx: number = PreferenceBackend.readPart<number>('fontScaleIndex', () => p.getSync(PreferencesStore.KEY_FONT_SCALE_INDEX, 2) as number, 2);
    snap.fontScaleIndex = Math.max(0, Math.min(4, Math.floor(rawScaleIdx)));
    const legacyGuestEntered: boolean = PreferenceBackend.readPart<boolean>('guestEntered', () => p.getSync(PreferencesStore.KEY_GUEST_ENTERED, false) as boolean, false);
    const rawGuestChoice: string = PreferenceBackend.readPart<string>('guestChoice', () => p.getSync(PreferencesStore.KEY_GUEST_CHOICE, '') as string, '');
    if (rawGuestChoice === 'welcome' || rawGuestChoice === 'browse' || rawGuestChoice === 'expired') {
      snap.guestChoice = rawGuestChoice;
      snap.guestEntered = rawGuestChoice !== 'welcome';
    } else {
      snap.guestEntered = legacyGuestEntered;
      snap.guestChoice = legacyGuestEntered ? 'browse' : 'welcome';
    }
    snap.lastUsername = PreferenceBackend.readPart<string>('lastUsername', () => p.getSync(PreferencesStore.KEY_LAST_USERNAME, '') as string, '');
    snap.isCompactFeed = PreferenceBackend.readPart<boolean>('compactFeed', () => p.getSync(PreferencesStore.KEY_COMPACT_FEED, true) as boolean, true);
    snap.wideSplitEnabled = PreferenceBackend.readPart<boolean>('wideSplit', () => p.getSync(PreferencesStore.KEY_WIDE_SPLIT, true) as boolean, true);
    const rawSplit: number = PreferenceBackend.readPart<number>('splitFraction', () => p.getSync(PreferencesStore.KEY_SPLIT_FRACTION, 0.5) as number, 0.5);
    snap.splitFraction = (Number.isFinite(rawSplit) && rawSplit >= 0.28 && rawSplit <= 0.62) ? rawSplit : 0.5;
    snap.enableAnimations = PreferenceBackend.readPart<boolean>('enableAnimations', () => p.getSync(PreferencesStore.KEY_ENABLE_ANIMATIONS, false) as boolean, false);
    snap.showHomeMotto = PreferenceBackend.readPart<boolean>('showHomeMotto', () => p.getSync(PreferencesStore.KEY_SHOW_HOME_MOTTO, false) as boolean, false);
    snap.autoOpenFirstTopic = PreferenceBackend.readPart<boolean>('autoOpenFirstTopic', () => p.getSync(PreferencesStore.KEY_AUTO_OPEN_FIRST_TOPIC, false) as boolean, false);
    snap.keepOpenTopics = false;
    snap.rememberReadingFloor = PreferenceBackend.readPart<boolean>('rememberReadingFloor', () => p.getSync(PreferencesStore.KEY_REMEMBER_READING_FLOOR, true) as boolean, true);
    snap.expandFloorRepliesByDefault = PreferenceBackend.readPart<boolean>('expandFloorRepliesByDefault', () => p.getSync(PreferencesStore.KEY_EXPAND_FLOOR_REPLIES_BY_DEFAULT, false) as boolean, false);
    snap.flatPostStreamLayout = PreferenceBackend.readPart<boolean>('flatPostStreamLayout', () => p.getSync(PreferencesStore.KEY_FLAT_POST_STREAM_LAYOUT, false) as boolean, false);
    snap.quickSilentBookmark = PreferenceBackend.readPart<boolean>('quickSilentBookmark', () => p.getSync(PreferencesStore.KEY_QUICK_SILENT_BOOKMARK, false) as boolean, false);
    snap.showPostSignatures = PreferenceBackend.readPart<boolean>('showPostSignatures', () => p.getSync(PreferencesStore.KEY_SHOW_POST_SIGNATURES, true) as boolean, true);
    snap.playAnimatedSignatures = PreferenceBackend.readPart<boolean>('playAnimatedSignatures', () => p.getSync(PreferencesStore.KEY_PLAY_ANIMATED_SIGNATURES, true) as boolean, true);
    const rawFontFam: string = PreferenceBackend.readPart<string>('readerFontFamily', () => p.getSync(PreferencesStore.KEY_READER_FONT_FAMILY, 'sans') as string, 'sans').trim().toLowerCase();
    snap.readerFontFamily = (rawFontFam === 'serif' || rawFontFam === 'mono') ? rawFontFam : 'sans';
    const rawFontStep: number = PreferenceBackend.readPart<number>('readerFontStep', () => p.getSync(PreferencesStore.KEY_READER_FONT_STEP, 0) as number, 0);
    snap.readerFontStep = Number.isFinite(rawFontStep) ? Math.max(-2, Math.min(6, Math.round(rawFontStep))) : 0;
    const rawWidthMode: string = PreferenceBackend.readPart<string>('readerWidthMode', () => p.getSync(PreferencesStore.KEY_READER_WIDTH_MODE, 'standard') as string, 'standard').trim().toLowerCase();
    snap.readerWidthMode = (rawWidthMode === 'narrow' || rawWidthMode === 'wide' || rawWidthMode === 'full') ? rawWidthMode : 'standard';
    const rawPaperMode: string = PreferenceBackend.readPart<string>('readerPaperMode', () => p.getSync(PreferencesStore.KEY_READER_PAPER_MODE, 'theme') as string, 'theme').trim().toLowerCase();
    snap.readerPaperMode = (rawPaperMode === 'light' || rawPaperMode === 'sepia' || rawPaperMode === 'dark') ? rawPaperMode : 'theme';
    snap.lockPhonePortrait = PreferenceBackend.readPart<boolean>('lockPhonePortrait', () => p.getSync(PreferencesStore.KEY_LOCK_PHONE_PORTRAIT, false) as boolean, false);
    snap.pendingFeedNewTopicsOnly = PreferenceBackend.readPart<boolean>('pendingFeedNewTopicsOnly', () => p.getSync(PreferencesStore.KEY_PENDING_FEED_NEW_TOPICS_ONLY, false) as boolean, false);
    snap.navOrder = PreferenceBackend.readPart<string>('navOrder', () => p.getSync(PreferencesStore.KEY_NAV_ORDER, 'HOME,DISCOVER,PUBLISH,MESSAGES,PROFILE') as string, 'HOME,DISCOVER,PUBLISH,MESSAGES,PROFILE');
    snap.discoverSectionOrder = PreferenceBackend.readPart<string>('discoverSectionOrder', () => p.getSync(PreferencesStore.KEY_DISCOVER_SECTION_ORDER, 'HOT_TOPICS,CATEGORIES,TAGS,ECOSYSTEM') as string, 'HOT_TOPICS,CATEGORIES,TAGS,ECOSYSTEM');
    snap.echRoutingMode = PreferencesStore.loadEchRoutingMode();
    const rawIconArtwork: string = PreferenceBackend.readPart<string>('appIconArtwork', () => p.getSync(PreferencesStore.KEY_APP_ICON_ARTWORK, '') as string, '');
    const rawIconBg: string = PreferenceBackend.readPart<string>('appIconBg', () => p.getSync(PreferencesStore.KEY_APP_ICON_BG, 'system') as string, 'system');
    const iconV4Migrated: boolean = PreferenceBackend.readPart<boolean>('appIconV4Migrated', () => p.getSync(PreferencesStore.KEY_APP_ICON_V4_MIGRATED, false) as boolean, false);
    if (!iconV4Migrated) {
      const wasUntouchedLegacyDefault: boolean = rawIconArtwork.length === 0 || (rawIconArtwork === 'happy' && rawIconBg === 'system');
      snap.appIconArtwork = wasUntouchedLegacyDefault ? 'lin_auto' : rawIconArtwork;
      snap.appIconBg = wasUntouchedLegacyDefault ? 'system' : rawIconBg;
      PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_APP_ICON_ARTWORK, snap.appIconArtwork);
      PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_APP_ICON_BG, snap.appIconBg);
      PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_APP_ICON_V4_MIGRATED, true);
    } else {
      snap.appIconArtwork = rawIconArtwork.length > 0 ? rawIconArtwork : 'lin_auto';
      snap.appIconBg = rawIconBg;
    }
    return snap;
  }

  static saveAppearance(mode: AppearanceMode): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_APPEARANCE, mode);
  }

  static saveLightweight(enabled: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_LIGHTWEIGHT, enabled);
  }

  static saveTheme(themeKey: BrandThemeKey): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_THEME, themeKey);
  }

  static saveColorSchemePreset(preset: ColorSchemePreset): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_COLOR_SCHEME, preset);
  }

  static saveFontScaleIndex(index: number): void {
    const clamped: number = Math.max(0, Math.min(4, Math.floor(index)));
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_FONT_SCALE_INDEX, clamped);
  }

  static saveGuestEntered(entered: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_GUEST_ENTERED, entered);
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_GUEST_CHOICE, entered ? 'browse' : 'welcome');
  }

  static saveGuestChoice(choice: GuestChoice): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_GUEST_CHOICE, choice);
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_GUEST_ENTERED, choice !== 'welcome');
  }

  static saveLastUsername(username: string): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_LAST_USERNAME, username);
  }

  static loadLastUsername(): string {
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    if (p === null) {
      return '';
    }
    return PreferenceBackend.readPart<string>('lastUsername', () => p.getSync(PreferencesStore.KEY_LAST_USERNAME, '') as string, '').trim();
  }

  static saveCompactFeed(isCompact: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_COMPACT_FEED, isCompact);
  }

  static saveWideSplitEnabled(enabled: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_WIDE_SPLIT, enabled);
  }

  static saveSplitFraction(fraction: number): void {
    const safe: number = Number.isFinite(fraction) ? Math.max(0.28, Math.min(0.62, fraction)) : 0.5;
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_SPLIT_FRACTION, safe);
  }

  static saveEnableAnimations(enabled: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_ENABLE_ANIMATIONS, enabled);
  }

  static saveShowHomeMotto(show: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_SHOW_HOME_MOTTO, show);
  }

  static saveAutoOpenFirstTopic(autoOpen: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_AUTO_OPEN_FIRST_TOPIC, autoOpen);
  }

  static saveKeepOpenTopics(_keep: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_KEEP_OPEN_TOPICS, false);
  }

  static saveRememberReadingFloor(remember: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_REMEMBER_READING_FLOOR, remember);
  }

  static saveExpandFloorRepliesByDefault(expand: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_EXPAND_FLOOR_REPLIES_BY_DEFAULT, expand);
  }

  static saveFlatPostStreamLayout(flat: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_FLAT_POST_STREAM_LAYOUT, flat);
  }

  static saveQuickSilentBookmark(silent: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_QUICK_SILENT_BOOKMARK, silent);
  }

  static saveShowPostSignatures(show: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_SHOW_POST_SIGNATURES, show);
  }

  static savePlayAnimatedSignatures(play: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_PLAY_ANIMATED_SIGNATURES, play);
  }

  static saveReaderFontFamily(fontFamily: string): void {
    const clean: string = fontFamily.trim().toLowerCase();
    const norm: string = (clean === 'serif' || clean === 'mono') ? clean : 'sans';
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_READER_FONT_FAMILY, norm);
  }

  static saveReaderFontStep(step: number): void {
    const safe: number = Number.isFinite(step) ? Math.max(-2, Math.min(6, Math.round(step))) : 0;
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_READER_FONT_STEP, safe);
  }

  static saveReaderWidthMode(mode: string): void {
    const clean: string = mode.trim().toLowerCase();
    const norm: string = (clean === 'narrow' || clean === 'wide' || clean === 'full') ? clean : 'standard';
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_READER_WIDTH_MODE, norm);
  }

  static saveReaderPaperMode(mode: string): void {
    const clean: string = mode.trim().toLowerCase();
    const norm: string = (clean === 'light' || clean === 'sepia' || clean === 'dark') ? clean : 'theme';
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_READER_PAPER_MODE, norm);
  }

  static saveLockPhonePortrait(locked: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_LOCK_PHONE_PORTRAIT, locked);
  }

  static savePendingFeedNewTopicsOnly(onlyNew: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_PENDING_FEED_NEW_TOPICS_ONLY, onlyNew);
  }

  static loadMiniAppsRaw(ownerKey: string): string {
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    if (p === null) {
      return '';
    }
    const cleanOwner: string = ownerKey.trim().toLowerCase().replace(/[^a-z0-9._-]/g, '_');
    const key: string = PreferencesStore.KEY_MINI_APPS_PREFIX + (cleanOwner.length > 0 ? cleanOwner : '__guest__');
    try {
      return (p.getSync(key, '') as string).trim();
    } catch (_err) {
      return '';
    }
  }

  static saveMiniAppsRaw(ownerKey: string, jsonStr: string): void {
    const cleanOwner: string = ownerKey.trim().toLowerCase().replace(/[^a-z0-9._-]/g, '_');
    const key: string = PreferencesStore.KEY_MINI_APPS_PREFIX + (cleanOwner.length > 0 ? cleanOwner : '__guest__');
    const cleanJson: string = jsonStr.trim();
    if (cleanJson.length === 0) {
      PreferenceBackend.deleteSyncAndFlush(key);
    } else {
      PreferenceBackend.putSyncAndFlush(key, cleanJson);
    }
  }

  static loadBookmarkTagsRaw(ownerKey: string): string {
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    if (p === null) {
      return '';
    }
    const cleanOwner: string = ownerKey.trim().toLowerCase().replace(/[^a-z0-9._-]/g, '_');
    const key: string = PreferencesStore.KEY_BOOKMARK_TAGS_PREFIX + (cleanOwner.length > 0 ? cleanOwner : 'default');
    try {
      return (p.getSync(key, '') as string).trim();
    } catch (_err) {
      return '';
    }
  }

  static saveBookmarkTagsRaw(ownerKey: string, jsonStr: string): void {
    const cleanOwner: string = ownerKey.trim().toLowerCase().replace(/[^a-z0-9._-]/g, '_');
    const key: string = PreferencesStore.KEY_BOOKMARK_TAGS_PREFIX + (cleanOwner.length > 0 ? cleanOwner : 'default');
    const cleanJson: string = jsonStr.trim();
    if (cleanJson.length === 0) {
      PreferenceBackend.deleteSyncAndFlush(key);
    } else {
      PreferenceBackend.putSyncAndFlush(key, cleanJson);
    }
  }

  static loadLastViewedFloors(): string {
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    if (p === null) {
      return '';
    }
    try {
      return (p.getSync(PreferencesStore.KEY_LAST_VIEWED_FLOORS, '') as string).trim();
    } catch (_err) {
      return '';
    }
  }

  static saveLastViewedFloors(encoded: string): void {
    const clean: string = encoded.trim();
    if (clean.length === 0) {
      PreferenceBackend.deleteSyncAndFlush(PreferencesStore.KEY_LAST_VIEWED_FLOORS);
    } else {
      PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_LAST_VIEWED_FLOORS, clean);
    }
  }

  static loadChatReadLedger(): string {
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    if (p === null) {
      return '';
    }
    try {
      return (p.getSync(PreferencesStore.KEY_CHAT_READ_LEDGER, '') as string).trim();
    } catch (_err) {
      return '';
    }
  }

  static saveChatReadLedger(encoded: string): void {
    const clean: string = encoded.trim();
    if (clean.length === 0) {
      PreferenceBackend.deleteSyncAndFlush(PreferencesStore.KEY_CHAT_READ_LEDGER);
    } else {
      PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_CHAT_READ_LEDGER, clean);
    }
  }

  static loadNotificationReadLedger(): string {
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    if (p === null) {
      return '';
    }
    try {
      return (p.getSync(PreferencesStore.KEY_NOTIF_READ_LEDGER, '') as string).trim();
    } catch (_err) {
      return '';
    }
  }

  static saveNotificationReadLedger(encoded: string): void {
    const clean: string = encoded.trim();
    if (clean.length === 0) {
      PreferenceBackend.deleteSyncAndFlush(PreferencesStore.KEY_NOTIF_READ_LEDGER);
    } else {
      PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_NOTIF_READ_LEDGER, clean);
    }
  }

  static saveNavOrder(orderCsv: string): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_NAV_ORDER, orderCsv);
  }

  static saveDiscoverSectionOrder(orderCsv: string): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_DISCOVER_SECTION_ORDER, orderCsv);
  }

  static loadEnabledReactions(): string {
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    if (p === null) {
      return '';
    }
    try {
      return (p.getSync(PreferencesStore.KEY_ENABLED_REACTIONS, '') as string).trim();
    } catch (_err) {
      return '';
    }
  }

  static saveEnabledReactions(rawPipeJoined: string): void {
    const clean: string = rawPipeJoined.trim();
    if (clean.length > 0) {
      PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_ENABLED_REACTIONS, clean);
    }
  }

  private static normalizeStoredEchMode(raw: string): string {
    const clean: string = raw.trim().toLowerCase();
    if (clean === 'ech_force_direct' || clean === 'force_direct') {
      return 'ech_force_direct';
    }
    if (clean === 'system_default') {
      return 'system_default';
    }
    if (clean === 'smart_auto' || clean === 'ech_priority' || clean === 'direct_only' || clean === 'smart_bypass') {
      return 'smart_auto';
    }
    return 'ech_force_direct';
  }

  static loadEchRoutingMode(): string {
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    if (p === null) {
      return 'ech_force_direct';
    }
    const v3: string = PreferenceBackend.readPart<string>('echRoutingModeV3', () => p.getSync(PreferencesStore.KEY_ECH_ROUTING_MODE_V3, '') as string, '');
    if (v3.trim().length > 0) {
      return PreferencesStore.normalizeStoredEchMode(v3);
    }
    // v1.1.71 一次性自动迁移至默认内置直连（ech_force_direct），后续尊重用户在 v3 键中的显式选择
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_ECH_ROUTING_MODE_V3, 'ech_force_direct');
    return 'ech_force_direct';
  }

  static saveEchRoutingMode(mode: string): void {
    const normalized: string = PreferencesStore.normalizeStoredEchMode(mode);
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_ECH_ROUTING_MODE_V3, normalized);
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_ECH_ROUTING_MODE, normalized);
  }

  static saveAppIconArtwork(artwork: string): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_APP_ICON_ARTWORK, artwork);
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_APP_ICON_V4_MIGRATED, true);
  }

  static saveAppIconBg(bg: string): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_APP_ICON_BG, bg);
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_APP_ICON_V4_MIGRATED, true);
  }

  static saveCategoriesSnapshot(json: string): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_CACHED_CATEGORIES, json);
  }

  static loadCategoriesSnapshot(): string {
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    if (p === null) {
      return '';
    }
    try {
      return (p.getSync(PreferencesStore.KEY_CACHED_CATEGORIES, '') as string).trim();
    } catch (_err) {
      return '';
    }
  }

  static async clearCachedCategories(): Promise<void> {
    PreferenceBackend.deleteSyncAndFlush(PreferencesStore.KEY_CACHED_CATEGORIES);
    PreferenceBackend.flushNowSync();
  }

  static loadLastPromptedRelease(): string {
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    if (p === null) {
      return '';
    }
    try {
      return (p.getSync(PreferencesStore.KEY_LAST_PROMPTED_RELEASE, '') as string).trim();
    } catch (_err) {
      return '';
    }
  }

  static saveLastPromptedRelease(tag: string): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_LAST_PROMPTED_RELEASE, tag.trim());
  }

  static loadChallengeLoopDismissMap(): Record<string, number> {
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    if (p === null) {
      return {};
    }
    try {
      const raw: string = p.getSync(PreferencesStore.KEY_CHALLENGE_LOOP_DISMISS, '{}') as string;
      const rec: Record<string, Object> | null = asRecord(JSON.parse(raw) as Object);
      const out: Record<string, number> = {};
      if (rec !== null) {
        const keys: string[] = Object.keys(rec);
        for (let i = 0; i < keys.length; i++) {
          const v: number = readNum(rec, keys[i], 0);
          if (v > 0) {
            out[keys[i]] = v;
          }
        }
      }
      return out;
    } catch (_err) {
      return {};
    }
  }

  static saveChallengeLoopDismissMap(map: Record<string, number>): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_CHALLENGE_LOOP_DISMISS, JSON.stringify(map));
  }
}
