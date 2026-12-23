import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { asset } from '@kit.AssetStoreKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { AppearanceMode, BrandThemeKey, ColorSchemePreset, findBrandTheme, normalizeColorSchemePreset } from '../theme/LinDoPalette';
import { DiagnosticLogger } from '../diagnostics/DiagnosticLogger';
import { asArray, asRecord, readBool, readNum, readStr } from '../model/LinuxDoModels';
import { LinuxDoSiteRules } from '../site/LinuxDoSiteRules';
import { BookmarkTagHistoryStore } from '../site/BookmarkTagStore';
import { MiniAppLibrary } from '../links/DeepLinkPolicy';

// Only the forum session can be restored from disk. Browser-scoped cookies stay in ArkWeb.
export function accountCookieSnapshot(raw: string): string {
  const entries: string[] = raw.split(';');
  const saved: string[] = [];
  for (let i = 0; i < entries.length; i++) {
    const part: string = entries[i].trim();
    if ((part.startsWith('_t=') || part.startsWith('_forum_session=')) &&
      part.slice(part.indexOf('=') + 1).trim().length > 0 && !/[\r\n]/.test(part)) {
      saved.push(part);
    }
  }
  return saved.join('; ');
}

export class ReadHistoryEntry {
  topicId: number = 0;
  title: string = '';
  categoryName: string = '';
  lastFloor: number = 1;
  visitedAtMs: number = 0;
}

export class LocalDraftEntry {
  draftKey: string = '';
  owner: string = '';
  action: string = 'reply';
  title: string = '';
  raw: string = '';
  categoryId: number = 0;
  tags: string[] = [];
  topicId: number = 0;
  replyToPostNumber: number = 0;
  editPostId: number = 0;
  recipients: string = '';
  updatedAtMs: number = 0;
}

export class SavedAccountEntry {
  username: string = '';
  displayName: string = '';
  avatarTemplate: string = '';
  trustLevel: number = 0;
  primaryGroupName: string = '';
  cookies: string = '';
  lastViewedFloors: string = '';
  savedAtMs: number = 0;
  needsLogin: boolean = false;
}

export class PendingBrowserOAuth {
  privateKeyPem: string = '';
  nonce: string = '';
  createdAtMs: number = 0;

  constructor(privateKeyPem: string = '', nonce: string = '', createdAtMs: number = 0) {
    this.privateKeyPem = privateKeyPem;
    this.nonce = nonce;
    this.createdAtMs = createdAtMs;
  }
}

export type GuestChoice = 'welcome' | 'browse' | 'expired';

export class StoredPreferencesSnapshot {
  appearance: AppearanceMode = 'system';
  themeKey: BrandThemeKey = 'WARM_ORANGE';
  colorSchemePreset: ColorSchemePreset = 'lindo_default';
  lightweight: boolean = false;
  fontScaleIndex: number = 2;
  guestEntered: boolean = false;
  guestChoice: GuestChoice = 'welcome';
  lastUsername: string = '';
  isCompactFeed: boolean = true;
  wideSplitEnabled: boolean = true;
  splitFraction: number = 0.5;
  enableAnimations: boolean = false;
  showHomeMotto: boolean = false;
  autoOpenFirstTopic: boolean = false;
  keepOpenTopics: boolean = false;
  rememberReadingFloor: boolean = true;
  expandFloorRepliesByDefault: boolean = false;
  flatPostStreamLayout: boolean = false;
  quickSilentBookmark: boolean = false;
  showPostSignatures: boolean = true;
  playAnimatedSignatures: boolean = true;
  readerFontFamily: string = 'sans';
  readerFontStep: number = 0;
  readerWidthMode: string = 'standard';
  readerPaperMode: string = 'theme';
  lockPhonePortrait: boolean = false;
  pendingFeedNewTopicsOnly: boolean = false;
  navOrder: string = 'HOME,DISCOVER,PUBLISH,MESSAGES,PROFILE';
  discoverSectionOrder: string = 'HOT_TOPICS,CATEGORIES,TAGS,ECOSYSTEM';
  echRoutingMode: string = 'ech_force_direct';
  appIconArtwork: string = 'happy';
  appIconBg: string = 'system';
}

class AssetReadOutcome {
  value: string;
  transientFailure: boolean;

  constructor(value: string, transientFailure: boolean) {
    this.value = value;
    this.transientFailure = transientFailure;
  }
}

/**
 * 鸿蒙原生持久化层（对齐 Android `KeystorePreferences.kt` / `ComposerDrafts.kt` / `SavedAccounts.kt`）：
 * - 普通 UI 偏好、阅读历史、加密草稿写入 `@kit.ArkData` Preferences；
 * - 敏感登录凭证与多账号密钥存入硬件隔离的 `@kit.AssetStoreKit`，大对象采用由 AssetStore 保护的 AES-GCM 密钥加密。
 */
export class SessionStore {
  private static readonly PREF_NAME: string = 'lindo_harmony_prefs';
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
  private static readonly KEY_NAV_ORDER: string = 'nav_order_v1';
  private static readonly KEY_DISCOVER_SECTION_ORDER: string = 'discover_section_order_v1';
  private static readonly KEY_ENABLED_REACTIONS: string = 'enabled_reactions_v1';
  private static readonly KEY_ECH_ROUTING_MODE_V3: string = 'ech_routing_mode_v3';
  private static readonly KEY_ECH_ROUTING_MODE: string = 'ech_routing_mode_v2';
  private static readonly KEY_ECH_ROUTING_MODE_LEGACY: string = 'ech_routing_mode_v1';
  private static readonly KEY_APP_ICON_ARTWORK: string = 'app_icon_artwork_v1';
  private static readonly KEY_APP_ICON_BG: string = 'app_icon_bg_v1';
  private static readonly KEY_READ_HISTORY_LEGACY: string = 'read_history_v1';
  private static readonly KEY_READ_HISTORY_PREFIX: string = 'read_history_v2_';
  private static readonly KEY_PINNED_TOPICS_PREFIX: string = 'pinned_topics_v1_';
  private static readonly KEY_DRAFTS: string = 'local_drafts_v1';
  private static readonly KEY_TRUSTED_EXT_HOSTS: string = 'trusted_ext_hosts_v1';
  private static readonly KEY_SEARCH_HISTORY_PREFIX: string = 'search_history_v1_';
  private static readonly KEY_LAST_PROMPTED_RELEASE: string = 'last_prompted_release_v1';
  private static readonly KEY_CHALLENGE_LOOP_DISMISS: string = 'challenge_loop_dismiss_v1';
  private static readonly KEY_CACHED_CATEGORIES: string = 'cached_categories_v1';
  private static readonly KEY_SAVED_ACCOUNTS_META: string = 'saved_accounts_meta_v2';
  private static readonly KEY_SAVED_ACCOUNTS_LEGACY_META: string = 'saved_accounts_meta_v1';
  private static readonly KEY_FALLBACK_COOKIES: string = 'fallback_session_cookies';
  private static readonly KEY_ACCOUNT_FALLBACK_COOKIE_PREFIX: string = 'fallback_acct_cookie_';
  private static readonly KEY_FALLBACK_ADD_ACCOUNT_BACKUP: string = 'fallback_add_account_backup_v1';
  private static readonly KEY_FALLBACK_PENDING_BROWSER_OAUTH: string = 'fallback_pending_browser_oauth_v1';
  private static readonly ASSET_ALIAS_COOKIES: string = 'lindo.harmony.session.cookies.v1';
  private static readonly ASSET_ALIAS_ACCOUNTS_LEGACY: string = 'lindo.harmony.saved.accounts.v1';
  private static readonly ASSET_ALIAS_ACCOUNT_COOKIE_PREFIX: string = 'lindo.harmony.acct.cookie.v2.';
  private static readonly ASSET_ALIAS_ADD_ACCOUNT_BACKUP: string = 'lindo.harmony.add.account.backup.v1';
  private static readonly ASSET_ALIAS_PENDING_BROWSER_OAUTH: string = 'lindo.harmony.pending.browser.oauth.v1';

  private static readonly VAULT_KEY_ALIAS: string = 'lindo.harmony.preference.key.v1';
  private static readonly ENVELOPE: string = 'lindo:gcm:v1:';
  private static vaultKey: cryptoFramework.SymKey | null = null;
  private static draftReadFailed: boolean = false;
  private static pref: preferences.Preferences | null = null;
  private static initialized: boolean = false;
  private static initPromise: Promise<void> | null = null;
  private static activeReadHistoryOwner: string = '';
  private static savedAccountsQueue: Promise<void> = Promise.resolve();
  private static sessionWriteQueue: Promise<void> = Promise.resolve();
  private static sessionRestoreIncompleteFlag: boolean = false;
  private static readonly ASSET_ERR_NOT_FOUND: number = 24000002;

  static isSessionRestoreIncomplete(): boolean {
    return SessionStore.sessionRestoreIncompleteFlag;
  }

  private static readPart<T>(part: string, reader: () => T, fallback: T): T {
    try {
      return reader();
    } catch (err) {
      const bErr: BusinessError = err as BusinessError;
      const errCode: number = bErr !== undefined && typeof bErr.code === 'number' ? bErr.code : -1;
      DiagnosticLogger.warn('SYSTEM', 'SessionStore', 'Pref read failed part=' + part + ' code=' + errCode.toString());
      return fallback;
    }
  }

  static init(context: common.Context): Promise<void> {
    if (SessionStore.initialized && SessionStore.pref !== null) {
      return Promise.resolve();
    }
    if (SessionStore.initPromise !== null) {
      return SessionStore.initPromise;
    }
    SessionStore.initPromise = SessionStore.initInternal(context);
    return SessionStore.initPromise;
  }

  static async whenReady(): Promise<void> {
    if (SessionStore.initPromise !== null) {
      const pending: Promise<void> = SessionStore.initPromise;
      await pending;
    }
  }

  private static async initInternal(context: common.Context): Promise<void> {
    try {
      const options: preferences.Options = { name: SessionStore.PREF_NAME };
      SessionStore.pref = await preferences.getPreferences(context, options);
      await SessionStore.initializeVault(SessionStore.pref);
      SessionStore.initialized = true;
      LinuxDoSiteRules.hydrateTrustedExternalHosts(SessionStore.loadTrustedExternalHosts());
      BookmarkTagHistoryStore.read = (ownerKey: string): string => SessionStore.loadBookmarkTagsRaw(ownerKey);
      BookmarkTagHistoryStore.write = (ownerKey: string, jsonStr: string): void => SessionStore.saveBookmarkTagsRaw(ownerKey, jsonStr);
      MiniAppLibrary.read = (ownerKey: string): string => SessionStore.loadMiniAppsRaw(ownerKey);
      MiniAppLibrary.write = (ownerKey: string, jsonStr: string): void => SessionStore.saveMiniAppsRaw(ownerKey, jsonStr);
      DiagnosticLogger.info('SYSTEM', 'SessionStore', 'Initialized HarmonyOS Preferences store');
    } catch (err) {
      SessionStore.initPromise = null;
      DiagnosticLogger.error('SYSTEM', 'SessionStore', 'Preferences init failed: ' + JSON.stringify(err));
    }
  }

  static browserAgentChanged(digest: string): boolean {
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p === null || digest.length === 0) {
      return false;
    }
    const key: string = 'arkweb_ua_sha256';
    const prev: string = SessionStore.readPart<string>(key, () => p.getSync(key, '') as string, '');
    if (prev !== digest) {
      SessionStore.putSyncAndFlush(key, digest);
    }
    return prev.length > 0 && prev !== digest;
  }

  static loadPreferences(): StoredPreferencesSnapshot {
    const snap: StoredPreferencesSnapshot = new StoredPreferencesSnapshot();
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p === null) {
      return snap;
    }
    const rawAppearance: string = SessionStore.readPart<string>('appearance', () => p.getSync(SessionStore.KEY_APPEARANCE, 'system') as string, 'system');
    if (rawAppearance === 'light' || rawAppearance === 'dark' || rawAppearance === 'system') {
      snap.appearance = rawAppearance;
    }
    const rawTheme: string = SessionStore.readPart<string>('theme', () => p.getSync(SessionStore.KEY_THEME, 'WARM_ORANGE') as string, 'WARM_ORANGE');
    snap.themeKey = findBrandTheme(rawTheme).key;
    snap.colorSchemePreset = normalizeColorSchemePreset(SessionStore.readPart<string>('colorSchemePreset',
      () => p.getSync(SessionStore.KEY_COLOR_SCHEME, 'lindo_default') as string, 'lindo_default'));
    snap.lightweight = SessionStore.readPart<boolean>('lightweight',
      () => p.getSync(SessionStore.KEY_LIGHTWEIGHT, false) as boolean, false);
    const rawScaleIdx: number = SessionStore.readPart<number>('fontScaleIndex', () => p.getSync(SessionStore.KEY_FONT_SCALE_INDEX, 2) as number, 2);
    snap.fontScaleIndex = Math.max(0, Math.min(4, Math.floor(rawScaleIdx)));
    const legacyGuestEntered: boolean = SessionStore.readPart<boolean>('guestEntered', () => p.getSync(SessionStore.KEY_GUEST_ENTERED, false) as boolean, false);
    const rawGuestChoice: string = SessionStore.readPart<string>('guestChoice', () => p.getSync(SessionStore.KEY_GUEST_CHOICE, '') as string, '');
    if (rawGuestChoice === 'welcome' || rawGuestChoice === 'browse' || rawGuestChoice === 'expired') {
      snap.guestChoice = rawGuestChoice;
      snap.guestEntered = rawGuestChoice !== 'welcome';
    } else {
      snap.guestEntered = legacyGuestEntered;
      snap.guestChoice = legacyGuestEntered ? 'browse' : 'welcome';
    }
    snap.lastUsername = SessionStore.readPart<string>('lastUsername', () => p.getSync(SessionStore.KEY_LAST_USERNAME, '') as string, '');
    snap.isCompactFeed = SessionStore.readPart<boolean>('compactFeed', () => p.getSync(SessionStore.KEY_COMPACT_FEED, true) as boolean, true);
    snap.wideSplitEnabled = SessionStore.readPart<boolean>('wideSplit', () => p.getSync(SessionStore.KEY_WIDE_SPLIT, true) as boolean, true);
    const rawSplit: number = SessionStore.readPart<number>('splitFraction', () => p.getSync(SessionStore.KEY_SPLIT_FRACTION, 0.5) as number, 0.5);
    snap.splitFraction = (Number.isFinite(rawSplit) && rawSplit >= 0.28 && rawSplit <= 0.62) ? rawSplit : 0.5;
    snap.enableAnimations = SessionStore.readPart<boolean>('enableAnimations', () => p.getSync(SessionStore.KEY_ENABLE_ANIMATIONS, false) as boolean, false);
    snap.showHomeMotto = SessionStore.readPart<boolean>('showHomeMotto', () => p.getSync(SessionStore.KEY_SHOW_HOME_MOTTO, false) as boolean, false);
    snap.autoOpenFirstTopic = SessionStore.readPart<boolean>('autoOpenFirstTopic', () => p.getSync(SessionStore.KEY_AUTO_OPEN_FIRST_TOPIC, false) as boolean, false);
    // v1.1.64-beta.3: 移动端/折叠屏统一采用标品固定帖子（Pin）半屏抽屉，彻底下线顶部占地拥挤的多标签帖子条模式
    snap.keepOpenTopics = false;
    snap.rememberReadingFloor = SessionStore.readPart<boolean>('rememberReadingFloor', () => p.getSync(SessionStore.KEY_REMEMBER_READING_FLOOR, true) as boolean, true);
    snap.expandFloorRepliesByDefault = SessionStore.readPart<boolean>('expandFloorRepliesByDefault', () => p.getSync(SessionStore.KEY_EXPAND_FLOOR_REPLIES_BY_DEFAULT, false) as boolean, false);
    snap.flatPostStreamLayout = SessionStore.readPart<boolean>('flatPostStreamLayout', () => p.getSync(SessionStore.KEY_FLAT_POST_STREAM_LAYOUT, false) as boolean, false);
    snap.quickSilentBookmark = SessionStore.readPart<boolean>('quickSilentBookmark', () => p.getSync(SessionStore.KEY_QUICK_SILENT_BOOKMARK, false) as boolean, false);
    snap.showPostSignatures = SessionStore.readPart<boolean>('showPostSignatures', () => p.getSync(SessionStore.KEY_SHOW_POST_SIGNATURES, true) as boolean, true);
    snap.playAnimatedSignatures = SessionStore.readPart<boolean>('playAnimatedSignatures', () => p.getSync(SessionStore.KEY_PLAY_ANIMATED_SIGNATURES, true) as boolean, true);
    const rawFontFam: string = SessionStore.readPart<string>('readerFontFamily', () => p.getSync(SessionStore.KEY_READER_FONT_FAMILY, 'sans') as string, 'sans').trim().toLowerCase();
    snap.readerFontFamily = (rawFontFam === 'serif' || rawFontFam === 'mono') ? rawFontFam : 'sans';
    const rawFontStep: number = SessionStore.readPart<number>('readerFontStep', () => p.getSync(SessionStore.KEY_READER_FONT_STEP, 0) as number, 0);
    snap.readerFontStep = Number.isFinite(rawFontStep) ? Math.max(-2, Math.min(6, Math.round(rawFontStep))) : 0;
    const rawWidthMode: string = SessionStore.readPart<string>('readerWidthMode', () => p.getSync(SessionStore.KEY_READER_WIDTH_MODE, 'standard') as string, 'standard').trim().toLowerCase();
    snap.readerWidthMode = (rawWidthMode === 'narrow' || rawWidthMode === 'wide' || rawWidthMode === 'full') ? rawWidthMode : 'standard';
    const rawPaperMode: string = SessionStore.readPart<string>('readerPaperMode', () => p.getSync(SessionStore.KEY_READER_PAPER_MODE, 'theme') as string, 'theme').trim().toLowerCase();
    snap.readerPaperMode = (rawPaperMode === 'light' || rawPaperMode === 'sepia' || rawPaperMode === 'dark') ? rawPaperMode : 'theme';
    snap.lockPhonePortrait = SessionStore.readPart<boolean>('lockPhonePortrait', () => p.getSync(SessionStore.KEY_LOCK_PHONE_PORTRAIT, false) as boolean, false);
    snap.pendingFeedNewTopicsOnly = SessionStore.readPart<boolean>('pendingFeedNewTopicsOnly', () => p.getSync(SessionStore.KEY_PENDING_FEED_NEW_TOPICS_ONLY, false) as boolean, false);
    snap.navOrder = SessionStore.readPart<string>('navOrder', () => p.getSync(SessionStore.KEY_NAV_ORDER, 'HOME,DISCOVER,PUBLISH,MESSAGES,PROFILE') as string, 'HOME,DISCOVER,PUBLISH,MESSAGES,PROFILE');
    snap.discoverSectionOrder = SessionStore.readPart<string>('discoverSectionOrder', () => p.getSync(SessionStore.KEY_DISCOVER_SECTION_ORDER, 'HOT_TOPICS,CATEGORIES,TAGS,ECOSYSTEM') as string, 'HOT_TOPICS,CATEGORIES,TAGS,ECOSYSTEM');
    snap.echRoutingMode = SessionStore.loadEchRoutingMode();
    snap.appIconArtwork = SessionStore.readPart<string>('appIconArtwork', () => p.getSync(SessionStore.KEY_APP_ICON_ARTWORK, 'happy') as string, 'happy');
    snap.appIconBg = SessionStore.readPart<string>('appIconBg', () => p.getSync(SessionStore.KEY_APP_ICON_BG, 'system') as string, 'system');
    return snap;
  }

  static saveAppearance(mode: AppearanceMode): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_APPEARANCE, mode);
  }

  static saveLightweight(enabled: boolean): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_LIGHTWEIGHT, enabled);
  }

  static saveTheme(themeKey: BrandThemeKey): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_THEME, themeKey);
  }

  static saveColorSchemePreset(preset: ColorSchemePreset): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_COLOR_SCHEME, preset);
  }

  static saveFontScaleIndex(index: number): void {
    const clamped: number = Math.max(0, Math.min(4, Math.floor(index)));
    SessionStore.putSyncAndFlush(SessionStore.KEY_FONT_SCALE_INDEX, clamped);
  }

  static saveGuestEntered(entered: boolean): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_GUEST_ENTERED, entered);
    SessionStore.putSyncAndFlush(SessionStore.KEY_GUEST_CHOICE, entered ? 'browse' : 'welcome');
  }

  static saveGuestChoice(choice: GuestChoice): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_GUEST_CHOICE, choice);
    SessionStore.putSyncAndFlush(SessionStore.KEY_GUEST_ENTERED, choice !== 'welcome');
  }

  static saveLastUsername(username: string): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_LAST_USERNAME, username);
  }

  static loadLastUsername(): string {
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p === null) {
      return '';
    }
    return SessionStore.readPart<string>('lastUsername', () => p.getSync(SessionStore.KEY_LAST_USERNAME, '') as string, '').trim();
  }

  static saveCompactFeed(isCompact: boolean): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_COMPACT_FEED, isCompact);
  }

  static saveWideSplitEnabled(enabled: boolean): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_WIDE_SPLIT, enabled);
  }

  static saveSplitFraction(fraction: number): void {
    const safe: number = Number.isFinite(fraction) ? Math.max(0.28, Math.min(0.62, fraction)) : 0.5;
    SessionStore.putSyncAndFlush(SessionStore.KEY_SPLIT_FRACTION, safe);
  }

  static saveEnableAnimations(enabled: boolean): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_ENABLE_ANIMATIONS, enabled);
  }

  static saveShowHomeMotto(show: boolean): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_SHOW_HOME_MOTTO, show);
  }

  static saveAutoOpenFirstTopic(autoOpen: boolean): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_AUTO_OPEN_FIRST_TOPIC, autoOpen);
  }

  static saveKeepOpenTopics(_keep: boolean): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_KEEP_OPEN_TOPICS, false);
  }

  static saveRememberReadingFloor(remember: boolean): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_REMEMBER_READING_FLOOR, remember);
  }

  static saveExpandFloorRepliesByDefault(expand: boolean): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_EXPAND_FLOOR_REPLIES_BY_DEFAULT, expand);
  }

  static saveFlatPostStreamLayout(flat: boolean): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_FLAT_POST_STREAM_LAYOUT, flat);
  }

  static saveQuickSilentBookmark(silent: boolean): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_QUICK_SILENT_BOOKMARK, silent);
  }

  static saveShowPostSignatures(show: boolean): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_SHOW_POST_SIGNATURES, show);
  }

  static savePlayAnimatedSignatures(play: boolean): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_PLAY_ANIMATED_SIGNATURES, play);
  }

  static saveReaderFontFamily(fontFamily: string): void {
    const clean: string = fontFamily.trim().toLowerCase();
    const norm: string = (clean === 'serif' || clean === 'mono') ? clean : 'sans';
    SessionStore.putSyncAndFlush(SessionStore.KEY_READER_FONT_FAMILY, norm);
  }

  static saveReaderFontStep(step: number): void {
    const safe: number = Number.isFinite(step) ? Math.max(-2, Math.min(6, Math.round(step))) : 0;
    SessionStore.putSyncAndFlush(SessionStore.KEY_READER_FONT_STEP, safe);
  }

  static saveReaderWidthMode(mode: string): void {
    const clean: string = mode.trim().toLowerCase();
    const norm: string = (clean === 'narrow' || clean === 'wide' || clean === 'full') ? clean : 'standard';
    SessionStore.putSyncAndFlush(SessionStore.KEY_READER_WIDTH_MODE, norm);
  }

  static saveReaderPaperMode(mode: string): void {
    const clean: string = mode.trim().toLowerCase();
    const norm: string = (clean === 'light' || clean === 'sepia' || clean === 'dark') ? clean : 'theme';
    SessionStore.putSyncAndFlush(SessionStore.KEY_READER_PAPER_MODE, norm);
  }

  static saveLockPhonePortrait(locked: boolean): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_LOCK_PHONE_PORTRAIT, locked);
  }

  static savePendingFeedNewTopicsOnly(onlyNew: boolean): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_PENDING_FEED_NEW_TOPICS_ONLY, onlyNew);
  }

  static loadMiniAppsRaw(ownerKey: string): string {
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p === null) {
      return '';
    }
    const cleanOwner: string = ownerKey.trim().toLowerCase().replace(/[^a-z0-9._-]/g, '_');
    const key: string = SessionStore.KEY_MINI_APPS_PREFIX + (cleanOwner.length > 0 ? cleanOwner : '__guest__');
    try {
      return (p.getSync(key, '') as string).trim();
    } catch (_err) {
      return '';
    }
  }

  static saveMiniAppsRaw(ownerKey: string, jsonStr: string): void {
    const cleanOwner: string = ownerKey.trim().toLowerCase().replace(/[^a-z0-9._-]/g, '_');
    const key: string = SessionStore.KEY_MINI_APPS_PREFIX + (cleanOwner.length > 0 ? cleanOwner : '__guest__');
    const cleanJson: string = jsonStr.trim();
    if (cleanJson.length === 0) {
      SessionStore.deleteSyncAndFlush(key);
    } else {
      SessionStore.putSyncAndFlush(key, cleanJson);
    }
  }

  static loadBookmarkTagsRaw(ownerKey: string): string {
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p === null) {
      return '';
    }
    const cleanOwner: string = ownerKey.trim().toLowerCase().replace(/[^a-z0-9._-]/g, '_');
    const key: string = SessionStore.KEY_BOOKMARK_TAGS_PREFIX + (cleanOwner.length > 0 ? cleanOwner : 'default');
    try {
      return (p.getSync(key, '') as string).trim();
    } catch (_err) {
      return '';
    }
  }

  static saveBookmarkTagsRaw(ownerKey: string, jsonStr: string): void {
    const cleanOwner: string = ownerKey.trim().toLowerCase().replace(/[^a-z0-9._-]/g, '_');
    const key: string = SessionStore.KEY_BOOKMARK_TAGS_PREFIX + (cleanOwner.length > 0 ? cleanOwner : 'default');
    const cleanJson: string = jsonStr.trim();
    if (cleanJson.length === 0) {
      SessionStore.deleteSyncAndFlush(key);
    } else {
      SessionStore.putSyncAndFlush(key, cleanJson);
    }
  }

  static loadLastViewedFloors(): string {
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p === null) {
      return '';
    }
    try {
      return (p.getSync(SessionStore.KEY_LAST_VIEWED_FLOORS, '') as string).trim();
    } catch (_err) {
      return '';
    }
  }

  static saveLastViewedFloors(encoded: string): void {
    const clean: string = encoded.trim();
    if (clean.length === 0) {
      SessionStore.deleteSyncAndFlush(SessionStore.KEY_LAST_VIEWED_FLOORS);
    } else {
      SessionStore.putSyncAndFlush(SessionStore.KEY_LAST_VIEWED_FLOORS, clean);
    }
  }

  static saveNavOrder(orderCsv: string): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_NAV_ORDER, orderCsv);
  }

  static saveDiscoverSectionOrder(orderCsv: string): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_DISCOVER_SECTION_ORDER, orderCsv);
  }

  static loadEnabledReactions(): string {
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p === null) {
      return '';
    }
    try {
      return (p.getSync(SessionStore.KEY_ENABLED_REACTIONS, '') as string).trim();
    } catch (_err) {
      return '';
    }
  }

  static saveEnabledReactions(rawPipeJoined: string): void {
    const clean: string = rawPipeJoined.trim();
    if (clean.length > 0) {
      SessionStore.putSyncAndFlush(SessionStore.KEY_ENABLED_REACTIONS, clean);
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
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p === null) {
      return 'ech_force_direct';
    }
    const v3: string = SessionStore.readPart<string>('echRoutingModeV3', () => p.getSync(SessionStore.KEY_ECH_ROUTING_MODE_V3, '') as string, '');
    if (v3.trim().length > 0) {
      return SessionStore.normalizeStoredEchMode(v3);
    }
    // v1.1.71 一次性自动迁移至默认内置直连（ech_force_direct），后续尊重用户在 v3 键中的显式选择
    SessionStore.putSyncAndFlush(SessionStore.KEY_ECH_ROUTING_MODE_V3, 'ech_force_direct');
    return 'ech_force_direct';
  }

  static saveEchRoutingMode(mode: string): void {
    const normalized: string = SessionStore.normalizeStoredEchMode(mode);
    SessionStore.putSyncAndFlush(SessionStore.KEY_ECH_ROUTING_MODE_V3, normalized);
    SessionStore.putSyncAndFlush(SessionStore.KEY_ECH_ROUTING_MODE, normalized);
  }

  static saveAppIconArtwork(artwork: string): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_APP_ICON_ARTWORK, artwork);
  }

  static saveAppIconBg(bg: string): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_APP_ICON_BG, bg);
  }

  static saveCategoriesSnapshot(json: string): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_CACHED_CATEGORIES, json);
  }

  static loadCategoriesSnapshot(): string {
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p === null) {
      return '';
    }
    try {
      return (p.getSync(SessionStore.KEY_CACHED_CATEGORIES, '') as string).trim();
    } catch (_err) {
      return '';
    }
  }

  static async clearCachedCategories(): Promise<void> {
    SessionStore.deleteSyncAndFlush(SessionStore.KEY_CACHED_CATEGORIES);
    SessionStore.flushNowSync();
  }

  // ---- 阅读历史 & 固定帖子（按账号隔离，退出/切号绝不泄露另一账号记录） ----
  static setActiveReadHistoryOwner(owner: string): void {
    SessionStore.activeReadHistoryOwner = owner.trim().toLowerCase();
  }

  static getActiveAccountScopeKey(owner: string = ''): string {
    const chosen: string = (owner.trim().length > 0 ? owner : SessionStore.activeReadHistoryOwner).trim().toLowerCase();
    return chosen.length > 0 ? chosen : '__guest__';
  }

  private static pinnedTopicsKey(owner: string = ''): string {
    return SessionStore.KEY_PINNED_TOPICS_PREFIX + SessionStore.getActiveAccountScopeKey(owner);
  }

  static loadPinnedTopicsRaw(owner: string = ''): string {
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p === null) {
      return '';
    }
    try {
      return (p.getSync(SessionStore.pinnedTopicsKey(owner), '') as string).trim();
    } catch (_err) {
      return '';
    }
  }

  static savePinnedTopicsRaw(encoded: string, owner: string = ''): void {
    const key: string = SessionStore.pinnedTopicsKey(owner);
    const clean: string = encoded.trim();
    if (clean.length === 0) {
      SessionStore.deleteSyncAndFlush(key);
    } else {
      SessionStore.putSyncAndFlush(key, clean);
    }
  }

  private static readHistoryKey(owner: string = ''): string {
    const chosen: string = (owner.trim().length > 0 ? owner : SessionStore.activeReadHistoryOwner).trim().toLowerCase();
    return SessionStore.KEY_READ_HISTORY_PREFIX + (chosen.length > 0 ? chosen : '__guest__');
  }

  static loadReadHistory(owner: string = ''): ReadHistoryEntry[] {
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p === null) {
      return [];
    }
    try {
      const resolvedOwner: string = (owner.trim().length > 0 ? owner : SessionStore.activeReadHistoryOwner).trim().toLowerCase();
      const scopedKey: string = SessionStore.readHistoryKey(owner);
      let raw: string = p.getSync(scopedKey, '') as string;
      if (raw.length === 0) {
        // 仅在确认具体登录账号时一次性迁移旧全局阅读历史，避免冷启动尚未拉取 currentUser 时把旧历史迁给 __guest__ 导致登录用户丢失历史
        if (resolvedOwner.length > 0) {
          const legacy: string = (p.getSync(SessionStore.KEY_READ_HISTORY_LEGACY, '') as string).trim();
          if (legacy.length > 2) {
            raw = legacy;
            SessionStore.putSyncAndFlush(scopedKey, legacy);
            SessionStore.deleteSyncAndFlush(SessionStore.KEY_READ_HISTORY_LEGACY);
          } else {
            return [];
          }
        } else {
          return [];
        }
      }
      const arr: Object[] = asArray(JSON.parse(raw) as Object);
      const out: ReadHistoryEntry[] = [];
      for (let i = 0; i < arr.length; i++) {
        const rec: Record<string, Object> | null = asRecord(arr[i]);
        if (rec === null) {
          continue;
        }
        const e: ReadHistoryEntry = new ReadHistoryEntry();
        e.topicId = readNum(rec, 'topicId', 0);
        e.title = readStr(rec, 'title', '');
        e.categoryName = readStr(rec, 'categoryName', '');
        e.lastFloor = readNum(rec, 'lastFloor', 1);
        e.visitedAtMs = readNum(rec, 'visitedAtMs', 0);
        if (e.topicId > 0) {
          out.push(e);
        }
      }
      return out;
    } catch (_err) {
      return [];
    }
  }

  static recordVisitedTopic(topicId: number, title: string, categoryName: string, lastFloor: number, owner: string = ''): void {
    if (topicId <= 0) {
      return;
    }
    const list: ReadHistoryEntry[] = SessionStore.loadReadHistory(owner);
    const filtered: ReadHistoryEntry[] = [];
    for (let i = 0; i < list.length; i++) {
      if (list[i].topicId !== topicId) {
        filtered.push(list[i]);
      }
    }
    const item: ReadHistoryEntry = new ReadHistoryEntry();
    item.topicId = topicId;
    item.title = title;
    item.categoryName = categoryName;
    item.lastFloor = Math.max(1, lastFloor);
    item.visitedAtMs = Date.now();
    filtered.unshift(item);
    const trimmed: ReadHistoryEntry[] = filtered.slice(0, 100);
    const serialized: Array<Record<string, Object>> = [];
    for (let i = 0; i < trimmed.length; i++) {
      const e: ReadHistoryEntry = trimmed[i];
      serialized.push({
        'topicId': e.topicId,
        'title': e.title,
        'categoryName': e.categoryName,
        'lastFloor': e.lastFloor,
        'visitedAtMs': e.visitedAtMs
      });
    }
    SessionStore.putSyncAndFlush(SessionStore.readHistoryKey(owner), JSON.stringify(serialized));
  }

  static clearReadHistory(owner: string = ''): void {
    SessionStore.deleteSyncAndFlush(SessionStore.readHistoryKey(owner));
    SessionStore.deleteSyncAndFlush(SessionStore.KEY_READ_HISTORY_LEGACY);
  }

  // ---- 本地草稿箱（严格按登录账号大小写不敏感隔离，访客模式绝不泄露任何已登录账号草稿） ----
  private static loadAllDraftsInternal(): LocalDraftEntry[] {
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p === null) {
      return [];
    }
    try {
      const raw: string = SessionStore.readProtected(p, SessionStore.KEY_DRAFTS);
      const parsed: Object = JSON.parse(raw.length > 0 ? raw : '[]') as Object;
      if (!Array.isArray(parsed)) {
        SessionStore.draftReadFailed = true;
        return [];
      }
      const arr: Object[] = asArray(parsed);
      SessionStore.draftReadFailed = false;
      const out: LocalDraftEntry[] = [];
      for (let i = 0; i < arr.length; i++) {
        const rec: Record<string, Object> | null = asRecord(arr[i]);
        if (rec === null) {
          continue;
        }
        const entryOwner: string = readStr(rec, 'owner', '').trim();
        const d: LocalDraftEntry = new LocalDraftEntry();
        d.draftKey = readStr(rec, 'draftKey', '');
        d.owner = entryOwner;
        d.action = readStr(rec, 'action', 'reply');
        d.title = readStr(rec, 'title', '');
        d.raw = readStr(rec, 'raw', '');
        d.categoryId = readNum(rec, 'categoryId', 0);
        d.topicId = readNum(rec, 'topicId', 0);
        d.replyToPostNumber = readNum(rec, 'replyToPostNumber', 0);
        d.editPostId = readNum(rec, 'editPostId', 0);
        d.recipients = readStr(rec, 'recipients', '');
        d.updatedAtMs = readNum(rec, 'updatedAtMs', 0);
        const rawTags: Object[] = asArray(rec['tags']);
        for (let j = 0; j < rawTags.length; j++) {
          if (typeof rawTags[j] === 'string') {
            d.tags.push(rawTags[j] as string);
          }
        }
        if (
          d.draftKey.length > 0 &&
          (d.raw.trim().length > 0 || d.title.trim().length > 0 || (d.action === 'new_pm' && d.recipients.trim().length > 0))
        ) {
          out.push(d);
        }
      }
      return out;
    } catch (_err) {
      SessionStore.draftReadFailed = true;
      return [];
    }
  }

  static loadDrafts(owner: string): LocalDraftEntry[] {
    const ownerNorm: string = owner.trim().toLowerCase();
    if (ownerNorm.length === 0) {
      return [];
    }
    const all: LocalDraftEntry[] = SessionStore.loadAllDraftsInternal();
    const out: LocalDraftEntry[] = [];
    for (let i = 0; i < all.length; i++) {
      if (all[i].owner.trim().toLowerCase() === ownerNorm) {
        out.push(all[i]);
      }
    }
    return out;
  }

  static getDraft(owner: string, draftKey: string): LocalDraftEntry | null {
    const all: LocalDraftEntry[] = SessionStore.loadDrafts(owner);
    for (let i = 0; i < all.length; i++) {
      if (all[i].draftKey === draftKey) {
        return all[i];
      }
    }
    return null;
  }

  static saveDraft(draft: LocalDraftEntry): boolean {
    const ownerNorm: string = draft.owner.trim().toLowerCase();
    if (ownerNorm.length === 0) {
      return false;
    }
    const all: LocalDraftEntry[] = SessionStore.loadAllDraftsInternal();
    const next: LocalDraftEntry[] = [draft];
    for (let i = 0; i < all.length; i++) {
      if (!(all[i].owner.trim().toLowerCase() === ownerNorm && all[i].draftKey === draft.draftKey)) {
        next.push(all[i]);
      }
    }
    return SessionStore.writeDraftList(next.slice(0, 30));
  }

  static deleteDraft(owner: string, draftKey: string): void {
    const ownerNorm: string = owner.trim().toLowerCase();
    if (ownerNorm.length === 0) {
      return;
    }
    const all: LocalDraftEntry[] = SessionStore.loadAllDraftsInternal();
    const next: LocalDraftEntry[] = [];
    for (let i = 0; i < all.length; i++) {
      if (!(all[i].owner.trim().toLowerCase() === ownerNorm && all[i].draftKey === draftKey)) {
        next.push(all[i]);
      }
    }
    SessionStore.writeDraftList(next);
  }

  static clearDraftsForOwner(owner: string): void {
    const ownerNorm: string = owner.trim().toLowerCase();
    if (ownerNorm.length === 0) {
      return;
    }
    const all: LocalDraftEntry[] = SessionStore.loadAllDraftsInternal();
    const next: LocalDraftEntry[] = [];
    for (let i = 0; i < all.length; i++) {
      if (all[i].owner.trim().toLowerCase() !== ownerNorm) {
        next.push(all[i]);
      }
    }
    SessionStore.writeDraftList(next);
  }

  private static writeDraftList(list: LocalDraftEntry[]): boolean {
    if (SessionStore.draftReadFailed || SessionStore.pref === null || SessionStore.vaultKey === null) {
      return false;
    }
    const arr: Array<Record<string, Object>> = [];
    for (let i = 0; i < list.length; i++) {
      const d: LocalDraftEntry = list[i];
      arr.push({
        'draftKey': d.draftKey,
        'owner': d.owner,
        'action': d.action,
        'title': d.title,
        'raw': d.raw,
        'categoryId': d.categoryId,
        'tags': d.tags,
        'topicId': d.topicId,
        'replyToPostNumber': d.replyToPostNumber,
        'editPostId': d.editPostId,
        'recipients': d.recipients,
        'updatedAtMs': d.updatedAtMs
      });
    }
    try {
      const protectedValue: string = SessionStore.seal(SessionStore.KEY_DRAFTS, JSON.stringify(arr));
      SessionStore.pref.putSync(SessionStore.KEY_DRAFTS, protectedValue);
      SessionStore.pref.flushSync();
      return true;
    } catch (_err) {
      DiagnosticLogger.warn('SYSTEM', 'SessionStore', 'Could not protect draft, preserving previous state');
      return false;
    }
  }

  // ---- 多账号保险库（每个账号 Cookie 独立写入硬件隔离 AssetStore，Preferences 仅存非敏感元数据） ----
  private static accountCookieAlias(username: string): string {
    const clean: string = username.trim().toLowerCase().replace(/[^a-z0-9._-]/g, '_');
    return SessionStore.ASSET_ALIAS_ACCOUNT_COOKIE_PREFIX + clean;
  }

  private static accountFallbackCookieKey(username: string): string {
    const clean: string = username.trim().toLowerCase().replace(/[^a-z0-9._-]/g, '_');
    return SessionStore.KEY_ACCOUNT_FALLBACK_COOKIE_PREFIX + clean;
  }

  private static async readAccountCookieSecret(username: string): Promise<string> {
    const alias: string = SessionStore.accountCookieAlias(username);
    const fromAsset = await SessionStore.readAssetSecretDetailed(alias);
    if (fromAsset.value.length > 0 || fromAsset.transientFailure) {
      return fromAsset.value;
    }
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p === null) {
      return '';
    }
    try {
      return SessionStore.readProtected(p, SessionStore.accountFallbackCookieKey(username)).trim();
    } catch (_err) {
      return '';
    }
  }

  private static async writeAccountCookieSecret(username: string, cookies: string): Promise<void> {
    const alias: string = SessionStore.accountCookieAlias(username);
    const fbKey: string = SessionStore.accountFallbackCookieKey(username);
    if (!await SessionStore.writeAssetSecret(alias, accountCookieSnapshot(cookies), fbKey)) {
      throw new Error('account_secret_unavailable');
    }
  }

  private static async removeAccountCookieSecret(username: string): Promise<void> {
    await SessionStore.removeAssetSecret(SessionStore.accountCookieAlias(username));
    SessionStore.deleteSyncAndFlush(SessionStore.accountFallbackCookieKey(username));
  }

  static async loadSavedAccounts(): Promise<SavedAccountEntry[]> {
    const p: preferences.Preferences | null = SessionStore.pref;
    let metaRaw: string = '';
    if (p !== null) {
      try {
        metaRaw = (p.getSync(SessionStore.KEY_SAVED_ACCOUNTS_META, '') as string).trim();
      } catch (_err) {
        metaRaw = '';
      }
    }
    if (metaRaw.length > 0) {
      try {
        const arr: Object[] = asArray(JSON.parse(metaRaw) as Object);
        const out: SavedAccountEntry[] = [];
        for (let i = 0; i < arr.length; i++) {
          const rec: Record<string, Object> | null = asRecord(arr[i]);
          if (rec === null) {
            continue;
          }
          const a: SavedAccountEntry = new SavedAccountEntry();
          a.username = readStr(rec, 'username', '');
          a.displayName = readStr(rec, 'displayName', a.username);
          a.avatarTemplate = readStr(rec, 'avatarTemplate', '');
          a.trustLevel = readNum(rec, 'trustLevel', 0);
          a.primaryGroupName = readStr(rec, 'primaryGroupName', '');
          a.lastViewedFloors = readStr(rec, 'lastViewedFloors', '');
          a.savedAtMs = readNum(rec, 'savedAtMs', 0);
          a.needsLogin = readBool(rec, 'needsLogin', false);
          if (a.username.length > 0 && a.username !== 'linuxdo_user') {
            a.cookies = accountCookieSnapshot(await SessionStore.readAccountCookieSecret(a.username));
            // Keep account metadata even when the key store is temporarily locked.
            out.push(a);
          }
        }
        return out;
      } catch (_err) {
        return [];
      }
    }

    // 兼容迁移旧版单块多账号存储 -> 按账号独立 AssetStore 槽位
    let legacyRaw: string = await SessionStore.readAssetSecret(SessionStore.ASSET_ALIAS_ACCOUNTS_LEGACY);
    if (legacyRaw.length === 0 && p !== null) {
      try {
        legacyRaw = SessionStore.readProtected(p, SessionStore.KEY_SAVED_ACCOUNTS_LEGACY_META).trim();
      } catch (_err) {
        legacyRaw = '';
      }
    }
    if (legacyRaw.length === 0) {
      return [];
    }
    try {
      const arr: Object[] = asArray(JSON.parse(legacyRaw) as Object);
      const migrated: SavedAccountEntry[] = [];
      for (let i = 0; i < arr.length; i++) {
        const rec: Record<string, Object> | null = asRecord(arr[i]);
        if (rec === null) {
          continue;
        }
        const a: SavedAccountEntry = new SavedAccountEntry();
        a.username = readStr(rec, 'username', '');
        a.displayName = readStr(rec, 'displayName', a.username);
        a.avatarTemplate = readStr(rec, 'avatarTemplate', '');
        a.trustLevel = readNum(rec, 'trustLevel', 0);
        a.primaryGroupName = readStr(rec, 'primaryGroupName', '');
        a.cookies = accountCookieSnapshot(readStr(rec, 'cookies', ''));
        a.lastViewedFloors = readStr(rec, 'lastViewedFloors', '');
        a.savedAtMs = readNum(rec, 'savedAtMs', 0);
        if (a.username.length > 0 && a.username !== 'linuxdo_user') {
          a.needsLogin = a.cookies.length === 0;
          migrated.push(a);
        }
      }
      if (migrated.length > 0) {
        await SessionStore.persistSavedAccounts(migrated);
        await SessionStore.removeAssetSecret(SessionStore.ASSET_ALIAS_ACCOUNTS_LEGACY);
        SessionStore.deleteSyncAndFlush(SessionStore.KEY_SAVED_ACCOUNTS_LEGACY_META);
      }
      return migrated;
    } catch (_err) {
      return [];
    }
  }

  private static enqueueSavedAccountsOp(op: () => Promise<void>): Promise<void> {
    const next: Promise<void> = SessionStore.savedAccountsQueue.then(op, op);
    SessionStore.savedAccountsQueue = next.catch(() => {
      // keep queue alive
    });
    return next;
  }

  static upsertSavedAccount(entry: SavedAccountEntry): Promise<void> {
    if (entry.username.length === 0 || entry.username === 'linuxdo_user' || accountCookieSnapshot(entry.cookies).length === 0) {
      return Promise.resolve();
    }
    return SessionStore.enqueueSavedAccountsOp(async () => {
      const list: SavedAccountEntry[] = await SessionStore.loadSavedAccounts();
      const next: SavedAccountEntry[] = [entry];
      for (let i = 0; i < list.length; i++) {
        if (list[i].username.toLowerCase() !== entry.username.toLowerCase()) {
          next.push(list[i]);
        }
      }
      const trimmed: SavedAccountEntry[] = next.slice(0, 10);
      await SessionStore.writeAccountCookieSecret(entry.username, entry.cookies);
      await SessionStore.persistSavedAccounts(trimmed, false);
      if (next.length > 10) {
        for (let i = 10; i < next.length; i++) {
          await SessionStore.removeAccountCookieSecret(next[i].username);
        }
      }
    });
  }

  static removeSavedAccount(username: string): Promise<void> {
    const cleanTarget: string = username.trim();
    if (cleanTarget.length === 0) {
      return Promise.resolve();
    }
    return SessionStore.enqueueSavedAccountsOp(async () => {
      const list: SavedAccountEntry[] = await SessionStore.loadSavedAccounts();
      const next: SavedAccountEntry[] = [];
      for (let i = 0; i < list.length; i++) {
        if (list[i].username.toLowerCase() !== cleanTarget.toLowerCase()) {
          next.push(list[i]);
        }
      }
      await SessionStore.persistSavedAccounts(next, false);
      await SessionStore.removeAccountCookieSecret(cleanTarget);
    });
  }

  static markSavedAccountNeedsLogin(username: string, needsLogin: boolean): Promise<void> {
    const cleanTarget: string = username.trim().toLowerCase();
    if (cleanTarget.length === 0) {
      return Promise.resolve();
    }
    return SessionStore.enqueueSavedAccountsOp(async () => {
      const list: SavedAccountEntry[] = await SessionStore.loadSavedAccounts();
      let changed: boolean = false;
      for (let i = 0; i < list.length; i++) {
        if (list[i].username.toLowerCase() === cleanTarget) {
          if (list[i].needsLogin !== needsLogin) {
            list[i].needsLogin = needsLogin;
            changed = true;
          }
          break;
        }
      }
      if (changed) {
        await SessionStore.persistSavedAccounts(list, false);
      }
    });
  }

  static refreshSavedAccountCookiesIfPresent(username: string, cookies: string): Promise<void> {
    const cleanTarget: string = username.trim().toLowerCase();
    const cleanCookies: string = accountCookieSnapshot(cookies);
    if (cleanTarget.length === 0 || cleanTarget === 'guest' || cleanTarget === 'linuxdo_user' || cleanCookies.length === 0) {
      return Promise.resolve();
    }
    return SessionStore.enqueueSavedAccountsOp(async () => {
      const list: SavedAccountEntry[] = await SessionStore.loadSavedAccounts();
      let changed: boolean = false;
      for (let i = 0; i < list.length; i++) {
        if (list[i].username.toLowerCase() === cleanTarget && !list[i].needsLogin) {
          if (list[i].cookies !== cleanCookies) {
            list[i].cookies = cleanCookies;
            list[i].savedAtMs = Date.now();
            changed = true;
          }
          break;
        }
      }
      if (changed) {
        await SessionStore.writeAccountCookieSecret(cleanTarget, cleanCookies);
        await SessionStore.persistSavedAccounts(list, false);
      }
    });
  }

  /**
   * 冷启首拍（`csrfOwnerTag === 'guest'`）发生 `_t` 轮换时，按轮换前旧 `_t` 精确匹配并同步更新对应已保存账号槽位，
   * 杜绝未调 `/session/current.json` 前被杀进程导致 `SavedAccounts` 仍持有已淘汰旧 `_t`。
   */
  static refreshSavedAccountCookiesMatchingOldT(
    oldToken: string,
    newCookies: string,
    preferredUsername: string = ''
  ): Promise<void> {
    const cleanOldT: string = oldToken.trim();
    const cleanCookies: string = accountCookieSnapshot(newCookies);
    if (cleanOldT.length === 0 || cleanOldT === 'demo_session_token' || cleanCookies.length === 0) {
      return Promise.resolve();
    }
    const cleanPref: string = preferredUsername.trim().toLowerCase();
    return SessionStore.enqueueSavedAccountsOp(async () => {
      const list: SavedAccountEntry[] = await SessionStore.loadSavedAccounts();
      let matchedUser: string = '';
      for (let i = 0; i < list.length; i++) {
        if (list[i].needsLogin || list[i].cookies.length === 0) {
          continue;
        }
        const entryTMatch: RegExpExecArray | null = /(?:^|;\s*)_t=([^;]+)/.exec(list[i].cookies);
        const entryT: string = entryTMatch !== null ? (entryTMatch[1] ?? '').trim() : '';
        if (entryT === cleanOldT && (cleanPref.length === 0 || list[i].username.toLowerCase() === cleanPref)) {
          if (list[i].cookies !== cleanCookies) {
            list[i].cookies = cleanCookies;
            list[i].savedAtMs = Date.now();
            matchedUser = list[i].username;
          }
          break;
        }
      }
      if (matchedUser.length === 0 && cleanPref.length > 0) {
        for (let i = 0; i < list.length; i++) {
          if (list[i].needsLogin || list[i].cookies.length === 0) {
            continue;
          }
          const entryTMatch: RegExpExecArray | null = /(?:^|;\s*)_t=([^;]+)/.exec(list[i].cookies);
          const entryT: string = entryTMatch !== null ? (entryTMatch[1] ?? '').trim() : '';
          if (entryT === cleanOldT) {
            if (list[i].cookies !== cleanCookies) {
              list[i].cookies = cleanCookies;
              list[i].savedAtMs = Date.now();
              matchedUser = list[i].username;
            }
            break;
          }
        }
      }
      if (matchedUser.length > 0) {
        await SessionStore.writeAccountCookieSecret(matchedUser, cleanCookies);
        await SessionStore.persistSavedAccounts(list, false);
      }
    });
  }

  static async savePendingAddAccountBackupCookies(cookies: string): Promise<boolean> {
    const trimmed: string = accountCookieSnapshot(cookies);
    if (trimmed.length === 0) {
      await SessionStore.clearPendingAddAccountBackupCookies();
      return false;
    }
    return SessionStore.writeAssetSecret(SessionStore.ASSET_ALIAS_ADD_ACCOUNT_BACKUP, trimmed,
      SessionStore.KEY_FALLBACK_ADD_ACCOUNT_BACKUP);
  }

  static async loadPendingAddAccountBackupCookies(): Promise<string> {
    const fromAsset: string = await SessionStore.readAssetSecret(SessionStore.ASSET_ALIAS_ADD_ACCOUNT_BACKUP);
    if (fromAsset.length > 0) {
      return accountCookieSnapshot(fromAsset);
    }
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p === null) {
      return '';
    }
    try {
      return accountCookieSnapshot(SessionStore.readProtected(p, SessionStore.KEY_FALLBACK_ADD_ACCOUNT_BACKUP));
    } catch (_err) {
      return '';
    }
  }

  static async clearPendingAddAccountBackupCookies(): Promise<void> {
    await SessionStore.removeAssetSecret(SessionStore.ASSET_ALIAS_ADD_ACCOUNT_BACKUP);
    SessionStore.deleteSyncAndFlush(SessionStore.KEY_FALLBACK_ADD_ACCOUNT_BACKUP);
    SessionStore.flushNowSync();
  }

  static async savePendingBrowserOAuth(pending: PendingBrowserOAuth): Promise<void> {
    if (pending.privateKeyPem.trim().length === 0 || pending.nonce.trim().length === 0) {
      await SessionStore.clearPendingBrowserOAuth();
      return;
    }
    const payload: Record<string, Object> = {
      'privateKeyPem': pending.privateKeyPem,
      'nonce': pending.nonce,
      'createdAtMs': pending.createdAtMs > 0 ? pending.createdAtMs : Date.now()
    };
    const serialized: string = JSON.stringify(payload);
    if (!await SessionStore.writeAssetSecret(SessionStore.ASSET_ALIAS_PENDING_BROWSER_OAUTH, serialized,
      SessionStore.KEY_FALLBACK_PENDING_BROWSER_OAUTH)) {
      throw new Error('oauth_secret_unavailable');
    }
  }

  static async loadPendingBrowserOAuth(): Promise<PendingBrowserOAuth | null> {
    let raw: string = await SessionStore.readAssetSecret(SessionStore.ASSET_ALIAS_PENDING_BROWSER_OAUTH);
    if (raw.length === 0) {
      const p: preferences.Preferences | null = SessionStore.pref;
      if (p !== null) {
        try {
          raw = SessionStore.readProtected(p, SessionStore.KEY_FALLBACK_PENDING_BROWSER_OAUTH).trim();
        } catch (_err) {
          raw = '';
        }
      }
    }
    if (raw.length === 0) {
      return null;
    }
    try {
      const rec: Record<string, Object> | null = asRecord(JSON.parse(raw) as Object);
      if (rec === null) {
        return null;
      }
      const pem: string = readStr(rec, 'privateKeyPem', '').trim();
      const nonce: string = readStr(rec, 'nonce', '').trim();
      const createdAtMs: number = readNum(rec, 'createdAtMs', 0);
      if (pem.length === 0 || nonce.length === 0) {
        return null;
      }
      return new PendingBrowserOAuth(pem, nonce, createdAtMs);
    } catch (_err) {
      return null;
    }
  }

  static async clearPendingBrowserOAuth(): Promise<void> {
    await SessionStore.removeAssetSecret(SessionStore.ASSET_ALIAS_PENDING_BROWSER_OAUTH);
    SessionStore.deleteSyncAndFlush(SessionStore.KEY_FALLBACK_PENDING_BROWSER_OAUTH);
    SessionStore.flushNowSync();
  }

  // ---- 信任外部域名 / 搜索历史 / 更新提示 / 验证循环免打扰 ----
  static loadTrustedExternalHosts(): string[] {
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p === null) {
      return [];
    }
    try {
      const raw: string = p.getSync(SessionStore.KEY_TRUSTED_EXT_HOSTS, '[]') as string;
      const arr: Object[] = asArray(JSON.parse(raw) as Object);
      const out: string[] = [];
      for (let i = 0; i < arr.length; i++) {
        if (typeof arr[i] === 'string' && (arr[i] as string).trim().length > 0) {
          out.push((arr[i] as string).trim().toLowerCase());
        }
      }
      return out;
    } catch (_err) {
      return [];
    }
  }

  static addTrustedExternalHost(host: string): void {
    const clean: string = host.trim().toLowerCase();
    if (clean.length === 0) {
      return;
    }
    LinuxDoSiteRules.rememberTrustedExternalHost(clean);
    const list: string[] = SessionStore.loadTrustedExternalHosts();
    if (!list.includes(clean)) {
      list.push(clean);
      SessionStore.putSyncAndFlush(SessionStore.KEY_TRUSTED_EXT_HOSTS, JSON.stringify(list));
    }
  }

  private static searchHistoryKey(owner: string): string {
    const cleanOwner: string = owner.trim().toLowerCase();
    return SessionStore.KEY_SEARCH_HISTORY_PREFIX + (cleanOwner.length > 0 ? cleanOwner : '__guest__');
  }

  static loadSearchHistory(owner: string): string[] {
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p === null) {
      return [];
    }
    try {
      const raw: string = p.getSync(SessionStore.searchHistoryKey(owner), '[]') as string;
      const arr: Object[] = asArray(JSON.parse(raw) as Object);
      const out: string[] = [];
      for (let i = 0; i < arr.length; i++) {
        if (typeof arr[i] === 'string' && (arr[i] as string).trim().length > 0) {
          out.push((arr[i] as string).trim());
        }
      }
      return out;
    } catch (_err) {
      return [];
    }
  }

  static recordSearchQuery(owner: string, query: string): string[] {
    const trimmed: string = query.trim();
    const list: string[] = SessionStore.loadSearchHistory(owner);
    if (trimmed.length === 0) {
      return list;
    }
    const lower: string = trimmed.toLowerCase();
    const next: string[] = [trimmed];
    for (let i = 0; i < list.length; i++) {
      if (list[i].toLowerCase() !== lower) {
        next.push(list[i]);
      }
      if (next.length >= 20) {
        break;
      }
    }
    SessionStore.putSyncAndFlush(SessionStore.searchHistoryKey(owner), JSON.stringify(next));
    return next;
  }

  static removeSearchQuery(owner: string, query: string): string[] {
    const lower: string = query.trim().toLowerCase();
    const list: string[] = SessionStore.loadSearchHistory(owner);
    const next: string[] = [];
    for (let i = 0; i < list.length; i++) {
      if (list[i].toLowerCase() !== lower) {
        next.push(list[i]);
      }
    }
    SessionStore.putSyncAndFlush(SessionStore.searchHistoryKey(owner), JSON.stringify(next));
    return next;
  }

  static clearSearchHistory(owner: string): void {
    SessionStore.deleteSyncAndFlush(SessionStore.searchHistoryKey(owner));
  }

  static loadLastPromptedRelease(): string {
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p === null) {
      return '';
    }
    try {
      return (p.getSync(SessionStore.KEY_LAST_PROMPTED_RELEASE, '') as string).trim();
    } catch (_err) {
      return '';
    }
  }

  static saveLastPromptedRelease(tag: string): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_LAST_PROMPTED_RELEASE, tag.trim());
  }

  static loadChallengeLoopDismissMap(): Record<string, number> {
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p === null) {
      return {};
    }
    try {
      const raw: string = p.getSync(SessionStore.KEY_CHALLENGE_LOOP_DISMISS, '{}') as string;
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
    SessionStore.putSyncAndFlush(SessionStore.KEY_CHALLENGE_LOOP_DISMISS, JSON.stringify(map));
  }

  private static async persistSavedAccounts(list: SavedAccountEntry[], migrateSecrets: boolean = true): Promise<void> {
    const metaArr: Array<Record<string, Object>> = [];
    for (let i = 0; i < list.length; i++) {
      const a: SavedAccountEntry = list[i];
      if (migrateSecrets && a.cookies.length > 0) {
        await SessionStore.writeAccountCookieSecret(a.username, a.cookies);
      }
      metaArr.push({
        'username': a.username,
        'displayName': a.displayName,
        'avatarTemplate': a.avatarTemplate,
        'trustLevel': a.trustLevel,
        'primaryGroupName': a.primaryGroupName,
        'lastViewedFloors': a.lastViewedFloors,
        'savedAtMs': a.savedAtMs,
        'needsLogin': a.needsLogin
      });
    }
    const p = SessionStore.pref;
    if (p === null) {
      throw new Error('account_metadata_unavailable');
    }
    p.putSync(SessionStore.KEY_SAVED_ACCOUNTS_META, JSON.stringify(metaArr));
    await p.flush();
  }

  static saveSessionCookies(cookieHeader: string): Promise<void> {
    const operation = SessionStore.sessionWriteQueue.then(() => SessionStore.persistSessionCookies(cookieHeader));
    SessionStore.sessionWriteQueue = operation.catch(() => {
      SessionStore.sessionRestoreIncompleteFlag = true;
    });
    return operation;
  }

  private static async persistSessionCookies(cookieHeader: string): Promise<void> {
    const trimmed: string = accountCookieSnapshot(cookieHeader);
    if (cookieHeader.trim().length > 0 && trimmed.length === 0) {
      return;
    }
    if (trimmed.length === 0) {
      if (SessionStore.sessionRestoreIncompleteFlag) {
        DiagnosticLogger.warn('AUTH', 'SessionStore', 'Blocked clearing stored cookies while sessionRestoreIncomplete=true');
        return;
      }
      await SessionStore.clearSessionSecrets();
      return;
    }
    SessionStore.sessionRestoreIncompleteFlag = false;
    SessionStore.sessionRestoreIncompleteFlag = !await SessionStore.writeAssetSecret(
      SessionStore.ASSET_ALIAS_COOKIES, trimmed, SessionStore.KEY_FALLBACK_COOKIES);
  }

  static async loadSessionCookies(): Promise<string> {
    const res: AssetReadOutcome = await SessionStore.readAssetSecretDetailed(SessionStore.ASSET_ALIAS_COOKIES);
    if (res.transientFailure) {
      SessionStore.sessionRestoreIncompleteFlag = true;
      return '';
    }
    if (res.value.length > 0) {
      SessionStore.sessionRestoreIncompleteFlag = false;
      return accountCookieSnapshot(res.value);
    }
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p !== null) {
      const fallback: string = SessionStore.readPart<string>(
        'fallbackCookies',
        () => SessionStore.readProtected(p, SessionStore.KEY_FALLBACK_COOKIES).trim(),
        ''
      );
      if (fallback.length > 0) {
        SessionStore.sessionRestoreIncompleteFlag = false;
        return accountCookieSnapshot(fallback);
      }
    }
    SessionStore.sessionRestoreIncompleteFlag = res.transientFailure;
    return '';
  }

  static clearSessionCookies(): Promise<void> {
    const operation = SessionStore.sessionWriteQueue.then(() => SessionStore.clearSessionSecrets());
    SessionStore.sessionWriteQueue = operation.catch(() => {
      SessionStore.sessionRestoreIncompleteFlag = true;
    });
    return operation;
  }

  private static async clearSessionSecrets(): Promise<void> {
    SessionStore.sessionRestoreIncompleteFlag = false;
    await SessionStore.removeAssetSecret(SessionStore.ASSET_ALIAS_COOKIES);
    SessionStore.deleteSyncAndFlush(SessionStore.KEY_FALLBACK_COOKIES);
    SessionStore.saveLastUsername('');
  }

  static flushNowSync(): void {
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p === null) {
      return;
    }
    try {
      p.flushSync();
    } catch (_syncErr) {
      try {
        p.flush().catch((_err: BusinessError) => {
          // ignore
        });
      } catch (_err) {
        // ignore
      }
    }
  }

  private static putSyncAndFlush(key: string, value: preferences.ValueType): void {
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p === null) {
      return;
    }
    try {
      p.putSync(key, value);
      p.flush().catch((err: BusinessError) => {
        DiagnosticLogger.warn('SYSTEM', 'SessionStore', 'Flush pref failed for ' + key + ': ' + JSON.stringify(err));
      });
    } catch (err) {
      DiagnosticLogger.warn('SYSTEM', 'SessionStore', 'Write pref failed for ' + key + ': ' + JSON.stringify(err));
    }
  }

  private static deleteSyncAndFlush(key: string): void {
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p === null) {
      return;
    }
    try {
      p.deleteSync(key);
      p.flush().catch((_err: BusinessError) => {
        // ignore
      });
    } catch (_err) {
      // ignore missing key
    }
  }

  private static stringToBytes(str: string): Uint8Array {
    if (str.length === 0) {
      return new Uint8Array(0);
    }
    const encoder: util.TextEncoder = new util.TextEncoder();
    return encoder.encodeInto(str) ?? new Uint8Array(0);
  }

  private static bytesToString(bytes: Uint8Array): string {
    const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
    return decoder.decodeToString(bytes);
  }

  // Never recreate a key on a transient query error, or replace a key created concurrently.
  private static async initializeVault(p: preferences.Preferences): Promise<void> {
    try {
      const helper: util.Base64Helper = new util.Base64Helper();
      const alias: string = SessionStore.VAULT_KEY_ALIAS;
      let stored: AssetReadOutcome = await SessionStore.readAssetSecretDetailed(alias);
      const values: Record<string, Object> = p.getAllSync() as Record<string, Object>;
      const keys: string[] = Object.keys(values).filter((key: string) => key === SessionStore.KEY_DRAFTS ||
        key === SessionStore.KEY_SAVED_ACCOUNTS_LEGACY_META || key === SessionStore.KEY_FALLBACK_COOKIES || key === SessionStore.KEY_FALLBACK_PENDING_BROWSER_OAUTH ||
        key === SessionStore.KEY_FALLBACK_ADD_ACCOUNT_BACKUP || key.startsWith(SessionStore.KEY_ACCOUNT_FALLBACK_COOKIE_PREFIX));
      if (!stored.transientFailure && stored.value.length === 0) {
        if (keys.some((k: string) => String(values[k]).startsWith(SessionStore.ENVELOPE))) {
          return;
        }
        const random: Uint8Array = cryptoFramework.createRandom().generateRandomSync(32).data;
        const attrs: asset.AssetMap = new Map<asset.Tag, asset.Value>();
        attrs.set(asset.Tag.SECRET, SessionStore.stringToBytes(helper.encodeToStringSync(random)));
        attrs.set(asset.Tag.ALIAS, SessionStore.stringToBytes(alias));
        attrs.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
        attrs.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.THROW_ERROR);
        try {
          await asset.add(attrs);
        } catch (_conflict) {
          // Only a subsequent successful read is authoritative.
        }
        stored = await SessionStore.readAssetSecretDetailed(alias);
      }
      if (stored.transientFailure || stored.value.length === 0) {
        return;
      }
      const material: cryptoFramework.DataBlob = { data: helper.decodeSync(stored.value) };
      SessionStore.vaultKey = cryptoFramework.createSymKeyGenerator('AES256').convertKeySync(material);
      for (let i = 0; i < keys.length; i++) {
        const name: string = keys[i];
        const raw: string = p.getSync(name, '') as string;
        if (raw.length > 0 && !raw.startsWith(SessionStore.ENVELOPE)) {
          const sealed: string = SessionStore.seal(name, raw);
          if (SessionStore.open(name, sealed) === raw) {
            p.putSync(name, sealed);
          }
        }
      }
      await p.flush();
    } catch (_err) {
      DiagnosticLogger.warn('AUTH', 'SessionStore', 'Protected storage unavailable, keeping existing values');
    }
  }

  private static crypt(name: string, data: Uint8Array, iv: Uint8Array, tag?: Uint8Array): Uint8Array {
    const key: cryptoFramework.SymKey | null = SessionStore.vaultKey;
    if (key === null) {
      throw new Error('vault_not_ready');
    }
    const params: cryptoFramework.GcmParamsSpec = {
      algName: 'GcmParamsSpec',
      iv: { data: iv },
      aad: { data: SessionStore.stringToBytes(name) },
      authTag: { data: tag ?? new Uint8Array(16) }
    };
    const cipher: cryptoFramework.Cipher = cryptoFramework.createCipher('AES256|GCM|NoPadding');
    cipher.initSync(tag === undefined ? cryptoFramework.CryptoMode.ENCRYPT_MODE :
      cryptoFramework.CryptoMode.DECRYPT_MODE, key, params);
    return cipher.doFinalSync({ data: data }).data;
  }

  private static seal(name: string, value: string): string {
    const iv: Uint8Array = cryptoFramework.createRandom().generateRandomSync(12).data;
    const encrypted: Uint8Array = SessionStore.crypt(name, SessionStore.stringToBytes(value), iv);
    const bytes: Uint8Array = new Uint8Array(iv.length + encrypted.length);
    bytes.set(iv);
    bytes.set(encrypted, iv.length);
    return SessionStore.ENVELOPE + new util.Base64Helper().encodeToStringSync(bytes);
  }

  private static open(name: string, value: string): string {
    const data: Uint8Array = new util.Base64Helper().decodeSync(value.slice(SessionStore.ENVELOPE.length));
    if (data.length < 28) {
      throw new Error('invalid_envelope');
    }
    return SessionStore.bytesToString(SessionStore.crypt(name, data.slice(12, data.length - 16),
      data.slice(0, 12), data.slice(data.length - 16)));
  }

  private static readProtected(p: preferences.Preferences, name: string): string {
    const value: string = p.getSync(name, '') as string;
    return value.startsWith(SessionStore.ENVELOPE) ? SessionStore.open(name, value) : value;
  }

  private static async writeAssetSecret(alias: string, text: string, prefKey: string): Promise<boolean> {
    try {
      const bytes: Uint8Array = SessionStore.stringToBytes(text);
      if (bytes.length > 960) {
        const p: preferences.Preferences | null = SessionStore.pref;
        if (p === null) {
          return false;
        }
        const sealed: string = SessionStore.seal(prefKey, text);
        if (SessionStore.open(prefKey, sealed) !== text) {
          return false;
        }
        p.putSync(prefKey, sealed);
        await p.flush();
        if (SessionStore.readProtected(p, prefKey) !== text) {
          return false;
        }
        await SessionStore.removeAssetSecret(alias);
        const previous: AssetReadOutcome = await SessionStore.readAssetSecretDetailed(alias);
        return !previous.transientFailure && previous.value.length === 0;
      }
      const attr: asset.AssetMap = new Map<asset.Tag, asset.Value>();
      attr.set(asset.Tag.SECRET, bytes);
      attr.set(asset.Tag.ALIAS, SessionStore.stringToBytes(alias));
      attr.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
      attr.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
      await asset.add(attr);
      SessionStore.deleteSyncAndFlush(prefKey);
      return true;
    } catch (_err) {
      DiagnosticLogger.warn('AUTH', 'AssetStore', 'Secret write failed, preserving prior credentials');
      return false;
    }
  }

  private static async readAssetSecretDetailed(alias: string): Promise<AssetReadOutcome> {
    try {
      const query: asset.AssetMap = new Map<asset.Tag, asset.Value>();
      query.set(asset.Tag.ALIAS, SessionStore.stringToBytes(alias));
      query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
      const list: Array<asset.AssetMap> = await asset.query(query);
      if (list.length > 0) {
        const rawSecret: asset.Value | undefined = list[0].get(asset.Tag.SECRET);
        if (rawSecret instanceof Uint8Array) {
          return new AssetReadOutcome(SessionStore.bytesToString(rawSecret).trim(), false);
        }
      }
      return new AssetReadOutcome('', false);
    } catch (err) {
      const bErr: BusinessError = err as BusinessError;
      const errCode: number = bErr !== undefined && typeof bErr.code === 'number' ? bErr.code : -1;
      if (errCode === SessionStore.ASSET_ERR_NOT_FOUND) {
        return new AssetReadOutcome('', false);
      }
      DiagnosticLogger.warn('AUTH', 'AssetStore', 'Transient AssetStore query error alias=' + alias + ' code=' + errCode.toString());
      return new AssetReadOutcome('', true);
    }
  }

  private static async readAssetSecret(alias: string): Promise<string> {
    const res: AssetReadOutcome = await SessionStore.readAssetSecretDetailed(alias);
    return res.value;
  }

  private static async removeAssetSecret(alias: string): Promise<void> {
    try {
      const query: asset.AssetMap = new Map<asset.Tag, asset.Value>();
      query.set(asset.Tag.ALIAS, SessionStore.stringToBytes(alias));
      await asset.remove(query);
    } catch (_err) {
      // ignore if absent
    }
  }
}
