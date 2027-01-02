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
  private static readonly KEY_HIDE_MASCOT: string = 'ui_hide_mascot_v1';
  private static readonly KEY_SHOW_HOME_MOTTO: string = 'show_home_motto_v1';
  private static readonly KEY_DEFAULT_FEED_SORT: string = 'ui_default_feed_sort_v1';
  private static readonly KEY_AUTO_OPEN_FIRST_TOPIC: string = 'auto_open_first_topic_v1';
  private static readonly KEY_KEEP_OPEN_TOPICS: string = 'keep_open_topics_v1';
  private static readonly KEY_REMEMBER_READING_FLOOR: string = 'ui_remember_reading_floor';
  private static readonly KEY_EXPAND_FLOOR_REPLIES_BY_DEFAULT: string = 'ui_expand_floor_replies_by_default';
  private static readonly KEY_FLAT_POST_STREAM_LAYOUT: string = 'ui_flat_post_stream_layout';
  private static readonly KEY_SHOW_EXACT_POST_TIME: string = 'ui_show_exact_post_time_v1';
  private static readonly KEY_COMPACT_ADJACENT_REPLY_QUOTE: string = 'ui_compact_adjacent_reply_quote_v1';
  private static readonly KEY_QUICK_IMMERSIVE_READER: string = 'ui_quick_immersive_reader_v1';
  private static readonly KEY_DEFAULT_IMMERSIVE_READER: string = 'ui_default_immersive_reader_v1';
  private static readonly KEY_QUICK_SILENT_BOOKMARK: string = 'ui_quick_silent_bookmark';
  private static readonly KEY_SHOW_POST_SIGNATURES: string = 'ui_show_post_signatures';
  private static readonly KEY_PLAY_ANIMATED_SIGNATURES: string = 'ui_play_animated_signatures';
  private static readonly KEY_READER_FONT_FAMILY: string = 'ui_reader_font_family';
  private static readonly KEY_READER_FONT_STEP: string = 'ui_reader_font_step';
  private static readonly KEY_READER_WIDTH_MODE: string = 'ui_reader_width_mode';
  private static readonly KEY_READER_PAPER_MODE: string = 'ui_reader_paper_mode';
  private static readonly KEY_LOCK_PHONE_PORTRAIT: string = 'ui_lock_phone_portrait';
  private static readonly KEY_FLOATING_REFRESH_BUTTON: string = 'ui_floating_refresh_button_v1';
  private static readonly KEY_FLOATING_REFRESH_ON_RIGHT: string = 'ui_floating_refresh_on_right_v1';
  private static readonly KEY_FLOATING_REFRESH_Y_RATIO: string = 'ui_floating_refresh_y_ratio_v1';
  private static readonly KEY_VERTICAL_FLOOR_SCRUBBER: string = 'ui_vertical_floor_scrubber_v1';
  private static readonly KEY_OPEN_EXTERNAL_LINKS_IN_APP_TAB: string = 'ui_open_external_links_in_app_tab_v1';
  private static readonly KEY_PENDING_FEED_NEW_TOPICS_ONLY: string = 'ui_pending_feed_new_topics_only';
  private static readonly KEY_SHOW_FEED_CREATED_TIME: string = 'ui_show_feed_created_time_v1';
  private static readonly KEY_SHOW_FEED_BOOKMARK_BADGE: string = 'ui_show_feed_bookmark_badge_v1';
  private static readonly KEY_SHOW_FEED_TOPIC_EXCERPT: string = 'ui_show_feed_topic_excerpt_v1';
  private static readonly KEY_HIDE_AVATARS: string = 'ui_hide_avatars_v1';
  private static readonly KEY_FOCUS_SCROLL_AUTO_HIDE: string = 'ui_focus_scroll_auto_hide_v1';
  private static readonly KEY_ENABLE_MESSAGE_NOTIFICATIONS: string = 'ui_enable_message_notifications_v1';
  private static readonly KEY_CHAT_RICH: string = 'ui_chat_rich_v1';
  private static readonly KEY_MINI_APPS_PREFIX: string = 'lindo_mini_apps_v1_';
  private static readonly KEY_PENDING_TIMINGS_PREFIX: string = 'lindo_pending_timings_v1_';
  private static readonly KEY_BOOKMARK_TAGS_PREFIX: string = 'lindo_bookmark_tags_';
  private static readonly KEY_USER_BADGES_PREFIX: string = 'lindo_user_badges_v1_';
  private static readonly KEY_LAST_VIEWED_FLOORS: string = 'topic_last_viewed_floors';
  private static readonly KEY_CHAT_READ_LEDGER: string = 'chat_read_ledger_v1';
  private static readonly KEY_NOTIF_READ_LEDGER: string = 'notif_read_ledger_v1';
  private static readonly KEY_NAV_ORDER: string = 'nav_order_v1';
  private static readonly KEY_DISCOVER_SECTION_ORDER: string = 'discover_section_order_v1';
  private static readonly KEY_ENABLED_REACTIONS: string = 'enabled_reactions_v1';
  private static readonly KEY_ECH_ROUTING_MODE_V4: string = 'ech_routing_mode_v4';
  private static readonly KEY_ECH_ROUTING_MODE_V3: string = 'ech_routing_mode_v3';
  private static readonly KEY_ECH_ROUTING_MODE: string = 'ech_routing_mode_v2';
  private static readonly KEY_APP_ICON_ARTWORK: string = 'app_icon_artwork_v1';
  private static readonly KEY_APP_ICON_BG: string = 'app_icon_bg_v1';
  private static readonly KEY_APP_ICON_V4_MIGRATED: string = 'app_icon_v4_migrated_v1';
  private static readonly KEY_APP_ICON_V5_MIGRATED: string = 'app_icon_v5_migrated_v1';
  private static readonly KEY_APP_ICON_V5_FULL_RESET_MIGRATED: string = 'app_icon_v5_full_reset_v1';
  private static readonly KEY_APP_ICON_V5_PENDING_DESKTOP_RESET: string = 'app_icon_v5_pending_desktop_reset_v1';
  private static readonly KEY_LAST_PROMPTED_RELEASE: string = 'last_prompted_release_v1';
  private static readonly KEY_DISMISSED_ANNOUNCEMENTS: string = 'dismissed_announcements_v1';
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
    snap.hideMascot = PreferenceBackend.readPart<boolean>('hideMascot', () => p.getSync(PreferencesStore.KEY_HIDE_MASCOT, false) as boolean, false);
    snap.showHomeMotto = PreferenceBackend.readPart<boolean>('showHomeMotto', () => p.getSync(PreferencesStore.KEY_SHOW_HOME_MOTTO, false) as boolean, false);
    const rawDefaultSort: string = PreferenceBackend.readPart<string>('defaultFeedSort', () => p.getSync(PreferencesStore.KEY_DEFAULT_FEED_SORT, 'latest') as string, 'latest').trim().toLowerCase();
    snap.defaultFeedSort = (rawDefaultSort === 'hot' || rawDefaultSort === 'top' || rawDefaultSort === 'new' || rawDefaultSort === 'unread' || rawDefaultSort === 'follow') ? rawDefaultSort : 'latest';
    snap.autoOpenFirstTopic = PreferenceBackend.readPart<boolean>('autoOpenFirstTopic', () => p.getSync(PreferencesStore.KEY_AUTO_OPEN_FIRST_TOPIC, false) as boolean, false);
    snap.keepOpenTopics = false;
    snap.rememberReadingFloor = PreferenceBackend.readPart<boolean>('rememberReadingFloor', () => p.getSync(PreferencesStore.KEY_REMEMBER_READING_FLOOR, true) as boolean, true);
    snap.expandFloorRepliesByDefault = PreferenceBackend.readPart<boolean>('expandFloorRepliesByDefault', () => p.getSync(PreferencesStore.KEY_EXPAND_FLOOR_REPLIES_BY_DEFAULT, false) as boolean, false);
    snap.flatPostStreamLayout = PreferenceBackend.readPart<boolean>('flatPostStreamLayout', () => p.getSync(PreferencesStore.KEY_FLAT_POST_STREAM_LAYOUT, false) as boolean, false);
    snap.showExactPostTime = PreferenceBackend.readPart<boolean>('showExactPostTime', () => p.getSync(PreferencesStore.KEY_SHOW_EXACT_POST_TIME, false) as boolean, false);
    snap.compactAdjacentReplyQuote = PreferenceBackend.readPart<boolean>('compactAdjacentReplyQuote', () => p.getSync(PreferencesStore.KEY_COMPACT_ADJACENT_REPLY_QUOTE, true) as boolean, true);
    snap.quickImmersiveReader = PreferenceBackend.readPart<boolean>('quickImmersiveReader', () => p.getSync(PreferencesStore.KEY_QUICK_IMMERSIVE_READER, false) as boolean, false);
    snap.defaultImmersiveReader = PreferenceBackend.readPart<boolean>('defaultImmersiveReader', () => p.getSync(PreferencesStore.KEY_DEFAULT_IMMERSIVE_READER, false) as boolean, false);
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
    snap.floatingRefreshButton = PreferenceBackend.readPart<boolean>('floatingRefreshButton', () => p.getSync(PreferencesStore.KEY_FLOATING_REFRESH_BUTTON, false) as boolean, false);
    snap.floatingRefreshOnRight = PreferenceBackend.readPart<boolean>('floatingRefreshOnRight', () => p.getSync(PreferencesStore.KEY_FLOATING_REFRESH_ON_RIGHT, true) as boolean, true);
    const rawFloatY: number = PreferenceBackend.readPart<number>('floatingRefreshYRatio', () => p.getSync(PreferencesStore.KEY_FLOATING_REFRESH_Y_RATIO, 0.82) as number, 0.82);
    snap.floatingRefreshYRatio = Number.isFinite(rawFloatY) ? Math.max(0.08, Math.min(0.92, rawFloatY)) : 0.82;
    snap.verticalFloorScrubber = PreferenceBackend.readPart<boolean>('verticalFloorScrubber', () => p.getSync(PreferencesStore.KEY_VERTICAL_FLOOR_SCRUBBER, true) as boolean, true);
    snap.openExternalLinksInAppTab = PreferenceBackend.readPart<boolean>('openExternalLinksInAppTab', () => p.getSync(PreferencesStore.KEY_OPEN_EXTERNAL_LINKS_IN_APP_TAB, true) as boolean, true);
    snap.pendingFeedNewTopicsOnly = PreferenceBackend.readPart<boolean>('pendingFeedNewTopicsOnly', () => p.getSync(PreferencesStore.KEY_PENDING_FEED_NEW_TOPICS_ONLY, false) as boolean, false);
    snap.showFeedCreatedTime = PreferenceBackend.readPart<boolean>('showFeedCreatedTime', () => p.getSync(PreferencesStore.KEY_SHOW_FEED_CREATED_TIME, false) as boolean, false);
    snap.showFeedBookmarkBadge = PreferenceBackend.readPart<boolean>('showFeedBookmarkBadge', () => p.getSync(PreferencesStore.KEY_SHOW_FEED_BOOKMARK_BADGE, false) as boolean, false);
    snap.showFeedTopicExcerpt = PreferenceBackend.readPart<boolean>('showFeedTopicExcerpt', () => p.getSync(PreferencesStore.KEY_SHOW_FEED_TOPIC_EXCERPT, false) as boolean, false);
    snap.hideAvatars = PreferenceBackend.readPart<boolean>('hideAvatars', () => p.getSync(PreferencesStore.KEY_HIDE_AVATARS, false) as boolean, false);
    snap.focusScrollAutoHide = PreferenceBackend.readPart<boolean>('focusScrollAutoHide', () => p.getSync(PreferencesStore.KEY_FOCUS_SCROLL_AUTO_HIDE, false) as boolean, false);
    snap.enableMessageNotifications = PreferenceBackend.readPart<boolean>('enableMessageNotifications', () => p.getSync(PreferencesStore.KEY_ENABLE_MESSAGE_NOTIFICATIONS, true) as boolean, true);
    snap.chatRich = PreferenceBackend.readPart<boolean>('chatRich', () => p.getSync(PreferencesStore.KEY_CHAT_RICH, true) as boolean, true);
    snap.navOrder = PreferenceBackend.readPart<string>('navOrder', () => p.getSync(PreferencesStore.KEY_NAV_ORDER, 'HOME,DISCOVER,PUBLISH,MESSAGES,PROFILE') as string, 'HOME,DISCOVER,PUBLISH,MESSAGES,PROFILE');
    snap.discoverSectionOrder = PreferenceBackend.readPart<string>('discoverSectionOrder', () => p.getSync(PreferencesStore.KEY_DISCOVER_SECTION_ORDER, 'HOT_TOPICS,CATEGORIES,TAGS,ECOSYSTEM') as string, 'HOT_TOPICS,CATEGORIES,TAGS,ECOSYSTEM');
    snap.echRoutingMode = PreferencesStore.loadEchRoutingMode();
    const rawIconArtwork: string = PreferenceBackend.readPart<string>('appIconArtwork', () => p.getSync(PreferencesStore.KEY_APP_ICON_ARTWORK, '') as string, '');
    const rawIconBg: string = PreferenceBackend.readPart<string>('appIconBg', () => p.getSync(PreferencesStore.KEY_APP_ICON_BG, 'system') as string, 'system');
    const iconV5FullResetMigrated: boolean = PreferenceBackend.readPart<boolean>('appIconV5FullResetMigrated', () => p.getSync(PreferencesStore.KEY_APP_ICON_V5_FULL_RESET_MIGRATED, false) as boolean, false);
    let resolvedArtwork: string = rawIconArtwork;
    let resolvedBg: string = rawIconBg;
    if (!iconV5FullResetMigrated) {
      // One-time Brand v5 full reset: switch every upgrading user (including custom icons and earlier v5 betas)
      // to `emblem_auto` once and stage a one-time OS alternate-icon reset; later user picks persist normally.
      resolvedArtwork = 'emblem_auto';
      resolvedBg = 'system';
      PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_APP_ICON_ARTWORK, resolvedArtwork);
      PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_APP_ICON_BG, resolvedBg);
      PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_APP_ICON_V4_MIGRATED, true);
      PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_APP_ICON_V5_MIGRATED, true);
      PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_APP_ICON_V5_FULL_RESET_MIGRATED, true);
      PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_APP_ICON_V5_PENDING_DESKTOP_RESET, true);
    }
    snap.appIconArtwork = resolvedArtwork.length > 0 ? resolvedArtwork : 'emblem_auto';
    snap.appIconBg = resolvedBg;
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

  static saveHideMascot(hide: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_HIDE_MASCOT, hide);
  }

  static saveDefaultFeedSort(sort: string): void {
    const clean: string = sort.trim().toLowerCase();
    const norm: string = (clean === 'hot' || clean === 'top' || clean === 'new' || clean === 'unread' || clean === 'follow') ? clean : 'latest';
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_DEFAULT_FEED_SORT, norm);
  }

  static saveShowExactPostTime(show: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_SHOW_EXACT_POST_TIME, show);
  }

  static saveCompactAdjacentReplyQuote(compact: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_COMPACT_ADJACENT_REPLY_QUOTE, compact);
  }

  static saveQuickImmersiveReader(enabled: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_QUICK_IMMERSIVE_READER, enabled);
  }

  static saveDefaultImmersiveReader(enabled: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_DEFAULT_IMMERSIVE_READER, enabled);
  }

  static saveFloatingRefreshButton(enabled: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_FLOATING_REFRESH_BUTTON, enabled);
  }

  static saveFloatingRefreshPosition(onRight: boolean, yRatio: number): void {
    const safeY: number = Number.isFinite(yRatio) ? Math.max(0.08, Math.min(0.92, yRatio)) : 0.82;
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_FLOATING_REFRESH_ON_RIGHT, onRight);
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_FLOATING_REFRESH_Y_RATIO, safeY);
  }

  static saveVerticalFloorScrubber(enabled: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_VERTICAL_FLOOR_SCRUBBER, enabled);
  }

  static saveOpenExternalLinksInAppTab(enabled: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_OPEN_EXTERNAL_LINKS_IN_APP_TAB, enabled);
  }

  static saveChatRich(enabled: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_CHAT_RICH, enabled);
  }

  static savePendingFeedNewTopicsOnly(onlyNew: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_PENDING_FEED_NEW_TOPICS_ONLY, onlyNew);
  }

  static saveShowFeedCreatedTime(show: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_SHOW_FEED_CREATED_TIME, show);
  }

  static saveShowFeedBookmarkBadge(show: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_SHOW_FEED_BOOKMARK_BADGE, show);
  }

  static saveShowFeedTopicExcerpt(show: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_SHOW_FEED_TOPIC_EXCERPT, show);
  }

  static saveHideAvatars(hide: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_HIDE_AVATARS, hide);
  }

  static saveFocusScrollAutoHide(enabled: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_FOCUS_SCROLL_AUTO_HIDE, enabled);
  }

  static saveEnableMessageNotifications(enabled: boolean): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_ENABLE_MESSAGE_NOTIFICATIONS, enabled);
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

  static clearLegacyPendingTimings(ownerKey: string): void {
    const cleanOwner: string = ownerKey.trim().toLowerCase().replace(/^@/, '').replace(/[^a-z0-9._-]/g, '_');
    if (cleanOwner.length === 0) {
      return;
    }
    const key: string = PreferencesStore.KEY_PENDING_TIMINGS_PREFIX + cleanOwner;
    PreferenceBackend.deleteSyncAndFlush(key);
  }

  static loadUserBadgesRaw(ownerKey: string): string {
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    if (p === null) {
      return '';
    }
    const cleanOwner: string = ownerKey.trim().toLowerCase().replace(/^@/, '').replace(/[^a-z0-9._-]/g, '_');
    if (cleanOwner.length === 0) {
      return '';
    }
    const key: string = PreferencesStore.KEY_USER_BADGES_PREFIX + cleanOwner;
    try {
      return (p.getSync(key, '') as string).trim();
    } catch (_err) {
      return '';
    }
  }

  static saveUserBadgesRaw(ownerKey: string, jsonStr: string): void {
    const cleanOwner: string = ownerKey.trim().toLowerCase().replace(/^@/, '').replace(/[^a-z0-9._-]/g, '_');
    if (cleanOwner.length === 0) {
      return;
    }
    const key: string = PreferencesStore.KEY_USER_BADGES_PREFIX + cleanOwner;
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
    return 'smart_auto';
  }

  static loadEchRoutingMode(): string {
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    if (p === null) {
      return 'smart_auto';
    }
    const v4: string = PreferenceBackend.readPart<string>('echRoutingModeV4', () => p.getSync(PreferencesStore.KEY_ECH_ROUTING_MODE_V4, '') as string, '');
    if (v4.trim().length > 0) {
      return PreferencesStore.normalizeStoredEchMode(v4);
    }
    // v1.2.6 一次性覆盖历史选择并统一迁移至默认「代理优先」（smart_auto），后续尊重用户在 v4 键中的显式选择
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_ECH_ROUTING_MODE_V4, 'smart_auto');
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_ECH_ROUTING_MODE_V3, 'smart_auto');
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_ECH_ROUTING_MODE, 'smart_auto');
    return 'smart_auto';
  }

  static saveEchRoutingMode(mode: string): void {
    const normalized: string = PreferencesStore.normalizeStoredEchMode(mode);
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_ECH_ROUTING_MODE_V4, normalized);
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_ECH_ROUTING_MODE_V3, normalized);
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_ECH_ROUTING_MODE, normalized);
  }

  static saveAppIconArtwork(artwork: string): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_APP_ICON_ARTWORK, artwork);
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_APP_ICON_V4_MIGRATED, true);
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_APP_ICON_V5_MIGRATED, true);
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_APP_ICON_V5_FULL_RESET_MIGRATED, true);
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_APP_ICON_V5_PENDING_DESKTOP_RESET, false);
  }

  static saveAppIconBg(bg: string): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_APP_ICON_BG, bg);
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_APP_ICON_V4_MIGRATED, true);
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_APP_ICON_V5_MIGRATED, true);
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_APP_ICON_V5_FULL_RESET_MIGRATED, true);
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_APP_ICON_V5_PENDING_DESKTOP_RESET, false);
  }

  static hasPendingDesktopIconReset(): boolean {
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    if (p === null) {
      return false;
    }
    return PreferenceBackend.readPart<boolean>(
      'appIconV5PendingDesktopReset',
      () => p.getSync(PreferencesStore.KEY_APP_ICON_V5_PENDING_DESKTOP_RESET, false) as boolean,
      false
    );
  }

  static clearPendingDesktopIconReset(): void {
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_APP_ICON_V5_PENDING_DESKTOP_RESET, false);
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

  static loadDismissedAnnouncementIds(): string[] {
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    if (p === null) {
      return [];
    }
    try {
      const raw: string = (p.getSync(PreferencesStore.KEY_DISMISSED_ANNOUNCEMENTS, '') as string).trim();
      if (raw.length === 0) {
        return [];
      }
      const parts: string[] = raw.split(',');
      const out: string[] = [];
      for (let i = 0; i < parts.length; i++) {
        const clean: string = parts[i].trim();
        if (clean.length > 0 && !out.includes(clean)) {
          out.push(clean);
        }
      }
      return out.length > 32 ? out.slice(out.length - 32) : out;
    } catch (_err) {
      return [];
    }
  }

  static recordDismissedAnnouncementId(id: string): string[] {
    const clean: string = id.trim();
    const existing: string[] = PreferencesStore.loadDismissedAnnouncementIds();
    if (clean.length === 0) {
      return existing;
    }
    const next: string[] = [];
    for (let i = 0; i < existing.length; i++) {
      if (existing[i] !== clean) {
        next.push(existing[i]);
      }
    }
    next.push(clean);
    const bounded: string[] = next.length > 32 ? next.slice(next.length - 32) : next;
    PreferenceBackend.putSyncAndFlush(PreferencesStore.KEY_DISMISSED_ANNOUNCEMENTS, bounded.join(','));
    return bounded;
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
