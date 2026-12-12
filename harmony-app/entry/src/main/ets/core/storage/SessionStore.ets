import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { asset } from '@kit.AssetStoreKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { AppearanceMode, BrandThemeKey, findBrandTheme } from '../theme/LinDoPalette';
import { DiagnosticLogger } from '../diagnostics/DiagnosticLogger';
import { asArray, asRecord, readBool, readNum, readStr } from '../model/LinuxDoModels';
import { LinuxDoSiteRules } from '../site/LinuxDoSiteRules';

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

export class StoredPreferencesSnapshot {
  appearance: AppearanceMode = 'system';
  themeKey: BrandThemeKey = 'WARM_ORANGE';
  fontScaleIndex: number = 2;
  guestEntered: boolean = false;
  lastUsername: string = '';
  isCompactFeed: boolean = true;
  wideSplitEnabled: boolean = true;
  splitFraction: number = 0.5;
  enableAnimations: boolean = true;
  showHomeMotto: boolean = false;
  autoOpenFirstTopic: boolean = false;
  keepOpenTopics: boolean = false;
  rememberReadingFloor: boolean = true;
  navOrder: string = 'HOME,DISCOVER,PUBLISH,MESSAGES,PROFILE';
  discoverSectionOrder: string = 'HOT_TOPICS,CATEGORIES,TAGS,ECOSYSTEM';
  echRoutingMode: string = 'smart_auto';
  appIconArtwork: string = 'happy';
  appIconBg: string = 'system';
}

class AssetWriteOutcome {
  ok: boolean;
  allowPrefFallback: boolean;

  constructor(ok: boolean, allowPrefFallback: boolean) {
    this.ok = ok;
    this.allowPrefFallback = allowPrefFallback;
  }
}

/**
 * 鸿蒙原生持久化层（对齐 Android `KeystorePreferences.kt` / `ComposerDrafts.kt` / `SavedAccounts.kt`）：
 * - 普通 UI 偏好、阅读历史、本地草稿写入 `@kit.ArkData` Preferences；
 * - 敏感登录凭证与多账号密钥存入硬件隔离的 `@kit.AssetStoreKit`（失败降级沙箱 Preferences）。
 */
export class SessionStore {
  private static readonly PREF_NAME: string = 'lindo_harmony_prefs';
  private static readonly KEY_APPEARANCE: string = 'appearance';
  private static readonly KEY_THEME: string = 'brand_theme';
  private static readonly KEY_FONT_SCALE_INDEX: string = 'font_scale_index';
  private static readonly KEY_GUEST_ENTERED: string = 'guest_entered';
  private static readonly KEY_LAST_USERNAME: string = 'last_username';
  private static readonly KEY_COMPACT_FEED: string = 'compact_feed_v2';
  private static readonly KEY_WIDE_SPLIT: string = 'wide_split_enabled';
  private static readonly KEY_SPLIT_FRACTION: string = 'ui_split_fraction';
  private static readonly KEY_ENABLE_ANIMATIONS: string = 'enable_animations';
  private static readonly KEY_SHOW_HOME_MOTTO: string = 'show_home_motto_v1';
  private static readonly KEY_AUTO_OPEN_FIRST_TOPIC: string = 'auto_open_first_topic_v1';
  private static readonly KEY_KEEP_OPEN_TOPICS: string = 'keep_open_topics_v1';
  private static readonly KEY_REMEMBER_READING_FLOOR: string = 'ui_remember_reading_floor';
  private static readonly KEY_LAST_VIEWED_FLOORS: string = 'topic_last_viewed_floors';
  private static readonly KEY_NAV_ORDER: string = 'nav_order_v1';
  private static readonly KEY_DISCOVER_SECTION_ORDER: string = 'discover_section_order_v1';
  private static readonly KEY_ENABLED_REACTIONS: string = 'enabled_reactions_v1';
  private static readonly KEY_ECH_ROUTING_MODE: string = 'ech_routing_mode_v1';
  private static readonly KEY_APP_ICON_ARTWORK: string = 'app_icon_artwork_v1';
  private static readonly KEY_APP_ICON_BG: string = 'app_icon_bg_v1';
  private static readonly KEY_READ_HISTORY_LEGACY: string = 'read_history_v1';
  private static readonly KEY_READ_HISTORY_PREFIX: string = 'read_history_v2_';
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

  private static pref: preferences.Preferences | null = null;
  private static initialized: boolean = false;
  private static initPromise: Promise<void> | null = null;
  private static activeReadHistoryOwner: string = '';
  private static savedAccountsQueue: Promise<void> = Promise.resolve();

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
      await SessionStore.initPromise;
    }
  }

  private static async initInternal(context: common.Context): Promise<void> {
    try {
      const options: preferences.Options = { name: SessionStore.PREF_NAME };
      SessionStore.pref = await preferences.getPreferences(context, options);
      SessionStore.initialized = true;
      LinuxDoSiteRules.hydrateTrustedExternalHosts(SessionStore.loadTrustedExternalHosts());
      DiagnosticLogger.info('SYSTEM', 'SessionStore', 'Initialized HarmonyOS Preferences store');
    } catch (err) {
      SessionStore.initPromise = null;
      DiagnosticLogger.error('SYSTEM', 'SessionStore', 'Preferences init failed: ' + JSON.stringify(err));
    }
  }

  static loadPreferences(): StoredPreferencesSnapshot {
    const snap: StoredPreferencesSnapshot = new StoredPreferencesSnapshot();
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p === null) {
      return snap;
    }
    try {
      const rawAppearance: string = p.getSync(SessionStore.KEY_APPEARANCE, 'system') as string;
      if (rawAppearance === 'light' || rawAppearance === 'dark' || rawAppearance === 'system') {
        snap.appearance = rawAppearance;
      }
      const rawTheme: string = p.getSync(SessionStore.KEY_THEME, 'WARM_ORANGE') as string;
      snap.themeKey = findBrandTheme(rawTheme).key;
      const rawScaleIdx: number = p.getSync(SessionStore.KEY_FONT_SCALE_INDEX, 2) as number;
      snap.fontScaleIndex = Math.max(0, Math.min(4, Math.floor(rawScaleIdx)));
      snap.guestEntered = p.getSync(SessionStore.KEY_GUEST_ENTERED, false) as boolean;
      snap.lastUsername = p.getSync(SessionStore.KEY_LAST_USERNAME, '') as string;
      snap.isCompactFeed = p.getSync(SessionStore.KEY_COMPACT_FEED, true) as boolean;
      snap.wideSplitEnabled = p.getSync(SessionStore.KEY_WIDE_SPLIT, true) as boolean;
      const rawSplit: number = p.getSync(SessionStore.KEY_SPLIT_FRACTION, 0.5) as number;
      snap.splitFraction = (Number.isFinite(rawSplit) && rawSplit >= 0.28 && rawSplit <= 0.62) ? rawSplit : 0.5;
      snap.enableAnimations = p.getSync(SessionStore.KEY_ENABLE_ANIMATIONS, true) as boolean;
      snap.showHomeMotto = p.getSync(SessionStore.KEY_SHOW_HOME_MOTTO, false) as boolean;
      snap.autoOpenFirstTopic = p.getSync(SessionStore.KEY_AUTO_OPEN_FIRST_TOPIC, false) as boolean;
      snap.keepOpenTopics = p.getSync(SessionStore.KEY_KEEP_OPEN_TOPICS, false) as boolean;
      snap.rememberReadingFloor = p.getSync(SessionStore.KEY_REMEMBER_READING_FLOOR, true) as boolean;
      snap.navOrder = p.getSync(SessionStore.KEY_NAV_ORDER, 'HOME,DISCOVER,PUBLISH,MESSAGES,PROFILE') as string;
      snap.discoverSectionOrder = p.getSync(SessionStore.KEY_DISCOVER_SECTION_ORDER, 'HOT_TOPICS,CATEGORIES,TAGS,ECOSYSTEM') as string;
      snap.echRoutingMode = SessionStore.normalizeStoredEchMode(p.getSync(SessionStore.KEY_ECH_ROUTING_MODE, 'smart_auto') as string);
      snap.appIconArtwork = p.getSync(SessionStore.KEY_APP_ICON_ARTWORK, 'happy') as string;
      snap.appIconBg = p.getSync(SessionStore.KEY_APP_ICON_BG, 'system') as string;
    } catch (err) {
      DiagnosticLogger.warn('SYSTEM', 'SessionStore', 'Read preferences failed: ' + JSON.stringify(err));
    }
    return snap;
  }

  static saveAppearance(mode: AppearanceMode): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_APPEARANCE, mode);
  }

  static saveTheme(themeKey: BrandThemeKey): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_THEME, themeKey);
  }

  static saveFontScaleIndex(index: number): void {
    const clamped: number = Math.max(0, Math.min(4, Math.floor(index)));
    SessionStore.putSyncAndFlush(SessionStore.KEY_FONT_SCALE_INDEX, clamped);
  }

  static saveGuestEntered(entered: boolean): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_GUEST_ENTERED, entered);
  }

  static saveLastUsername(username: string): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_LAST_USERNAME, username);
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

  static saveKeepOpenTopics(keep: boolean): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_KEEP_OPEN_TOPICS, keep);
  }

  static saveRememberReadingFloor(remember: boolean): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_REMEMBER_READING_FLOOR, remember);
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
    if (clean === 'system_default') {
      return 'system_default';
    }
    if (clean === 'ech_priority' || clean === 'direct_only') {
      return 'ech_priority';
    }
    return 'smart_auto';
  }

  static loadEchRoutingMode(): string {
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p === null) {
      return 'smart_auto';
    }
    try {
      const v: string = p.getSync(SessionStore.KEY_ECH_ROUTING_MODE, 'smart_auto') as string;
      return SessionStore.normalizeStoredEchMode(v);
    } catch (_err) {
      return 'smart_auto';
    }
  }

  static saveEchRoutingMode(mode: string): void {
    SessionStore.putSyncAndFlush(SessionStore.KEY_ECH_ROUTING_MODE, SessionStore.normalizeStoredEchMode(mode));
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

  // ---- 阅读历史（按账号隔离，退出/切号绝不泄露另一账号浏览记录） ----
  static setActiveReadHistoryOwner(owner: string): void {
    SessionStore.activeReadHistoryOwner = owner.trim().toLowerCase();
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
      const raw: string = p.getSync(SessionStore.KEY_DRAFTS, '[]') as string;
      const arr: Object[] = asArray(JSON.parse(raw) as Object);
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

  static saveDraft(draft: LocalDraftEntry): void {
    const ownerNorm: string = draft.owner.trim().toLowerCase();
    if (ownerNorm.length === 0) {
      return;
    }
    const all: LocalDraftEntry[] = SessionStore.loadAllDraftsInternal();
    const next: LocalDraftEntry[] = [draft];
    for (let i = 0; i < all.length; i++) {
      if (!(all[i].owner.trim().toLowerCase() === ownerNorm && all[i].draftKey === draft.draftKey)) {
        next.push(all[i]);
      }
    }
    SessionStore.writeDraftList(next.slice(0, 30));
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

  private static writeDraftList(list: LocalDraftEntry[]): void {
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
    SessionStore.putSyncAndFlush(SessionStore.KEY_DRAFTS, JSON.stringify(arr));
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
    const fromAsset: string = await SessionStore.readAssetSecret(alias);
    if (fromAsset.length > 0) {
      return fromAsset;
    }
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p === null) {
      return '';
    }
    try {
      return (p.getSync(SessionStore.accountFallbackCookieKey(username), '') as string).trim();
    } catch (_err) {
      return '';
    }
  }

  private static async writeAccountCookieSecret(username: string, cookies: string): Promise<void> {
    const alias: string = SessionStore.accountCookieAlias(username);
    const fbKey: string = SessionStore.accountFallbackCookieKey(username);
    const outcome: AssetWriteOutcome = await SessionStore.writeAssetSecret(alias, cookies);
    if (outcome.ok) {
      SessionStore.deleteSyncAndFlush(fbKey);
    } else if (outcome.allowPrefFallback) {
      SessionStore.putSyncAndFlush(fbKey, cookies);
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
          if (a.username.length > 0) {
            a.cookies = await SessionStore.readAccountCookieSecret(a.username);
            if (a.cookies.length > 0 || a.needsLogin) {
              out.push(a);
            }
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
        legacyRaw = (p.getSync(SessionStore.KEY_SAVED_ACCOUNTS_LEGACY_META, '') as string).trim();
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
        a.cookies = readStr(rec, 'cookies', '');
        a.lastViewedFloors = readStr(rec, 'lastViewedFloors', '');
        a.savedAtMs = readNum(rec, 'savedAtMs', 0);
        if (a.username.length > 0 && a.cookies.length > 0) {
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
    if (entry.username.length === 0 || entry.cookies.length === 0) {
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
      if (next.length > 10) {
        for (let i = 10; i < next.length; i++) {
          await SessionStore.removeAccountCookieSecret(next[i].username);
        }
      }
      await SessionStore.persistSavedAccounts(trimmed);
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
      await SessionStore.removeAccountCookieSecret(cleanTarget);
      await SessionStore.persistSavedAccounts(next);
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
        await SessionStore.persistSavedAccounts(list);
      }
    });
  }

  static async savePendingAddAccountBackupCookies(cookies: string): Promise<void> {
    const trimmed: string = cookies.trim();
    if (trimmed.length === 0) {
      await SessionStore.clearPendingAddAccountBackupCookies();
      return;
    }
    const outcome: AssetWriteOutcome = await SessionStore.writeAssetSecret(
      SessionStore.ASSET_ALIAS_ADD_ACCOUNT_BACKUP,
      trimmed
    );
    if (outcome.ok) {
      SessionStore.deleteSyncAndFlush(SessionStore.KEY_FALLBACK_ADD_ACCOUNT_BACKUP);
    } else if (outcome.allowPrefFallback) {
      SessionStore.putSyncAndFlush(SessionStore.KEY_FALLBACK_ADD_ACCOUNT_BACKUP, trimmed);
    }
    SessionStore.flushNowSync();
  }

  static async loadPendingAddAccountBackupCookies(): Promise<string> {
    const fromAsset: string = await SessionStore.readAssetSecret(SessionStore.ASSET_ALIAS_ADD_ACCOUNT_BACKUP);
    if (fromAsset.length > 0) {
      return fromAsset;
    }
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p === null) {
      return '';
    }
    try {
      return (p.getSync(SessionStore.KEY_FALLBACK_ADD_ACCOUNT_BACKUP, '') as string).trim();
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
    const outcome: AssetWriteOutcome = await SessionStore.writeAssetSecret(
      SessionStore.ASSET_ALIAS_PENDING_BROWSER_OAUTH,
      serialized
    );
    if (outcome.ok) {
      SessionStore.deleteSyncAndFlush(SessionStore.KEY_FALLBACK_PENDING_BROWSER_OAUTH);
    } else if (outcome.allowPrefFallback) {
      SessionStore.putSyncAndFlush(SessionStore.KEY_FALLBACK_PENDING_BROWSER_OAUTH, serialized);
    }
    SessionStore.flushNowSync();
  }

  static async loadPendingBrowserOAuth(): Promise<PendingBrowserOAuth | null> {
    let raw: string = await SessionStore.readAssetSecret(SessionStore.ASSET_ALIAS_PENDING_BROWSER_OAUTH);
    if (raw.length === 0) {
      const p: preferences.Preferences | null = SessionStore.pref;
      if (p !== null) {
        try {
          raw = (p.getSync(SessionStore.KEY_FALLBACK_PENDING_BROWSER_OAUTH, '') as string).trim();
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

  private static async persistSavedAccounts(list: SavedAccountEntry[]): Promise<void> {
    const metaArr: Array<Record<string, Object>> = [];
    for (let i = 0; i < list.length; i++) {
      const a: SavedAccountEntry = list[i];
      if (a.cookies.length > 0) {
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
    SessionStore.putSyncAndFlush(SessionStore.KEY_SAVED_ACCOUNTS_META, JSON.stringify(metaArr));
  }

  static async saveSessionCookies(cookieHeader: string): Promise<void> {
    const trimmed: string = cookieHeader.trim();
    if (trimmed.length === 0) {
      await SessionStore.clearSessionCookies();
      return;
    }
    const outcome: AssetWriteOutcome = await SessionStore.writeAssetSecret(SessionStore.ASSET_ALIAS_COOKIES, trimmed);
    if (outcome.ok) {
      SessionStore.deleteSyncAndFlush(SessionStore.KEY_FALLBACK_COOKIES);
    } else if (outcome.allowPrefFallback) {
      SessionStore.putSyncAndFlush(SessionStore.KEY_FALLBACK_COOKIES, trimmed);
    }
  }

  static async loadSessionCookies(): Promise<string> {
    const fromAsset: string = await SessionStore.readAssetSecret(SessionStore.ASSET_ALIAS_COOKIES);
    if (fromAsset.length > 0) {
      return fromAsset;
    }
    const p: preferences.Preferences | null = SessionStore.pref;
    if (p === null) {
      return '';
    }
    try {
      return (p.getSync(SessionStore.KEY_FALLBACK_COOKIES, '') as string).trim();
    } catch (_err) {
      return '';
    }
  }

  static async clearSessionCookies(): Promise<void> {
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

  private static async writeAssetSecret(alias: string, secretText: string): Promise<AssetWriteOutcome> {
    const secretBytes: Uint8Array = SessionStore.stringToBytes(secretText);
    if (secretBytes.byteLength > 960) {
      DiagnosticLogger.info(
        'AUTH',
        'AssetStore',
        'Secret size ' + secretBytes.byteLength.toString() + 'B > 960B for ' + alias + '; storing in app-sandbox Preferences'
      );
      await SessionStore.removeAssetSecret(alias);
      return new AssetWriteOutcome(false, true);
    }
    try {
      const attr: asset.AssetMap = new Map<asset.Tag, asset.Value>();
      attr.set(asset.Tag.SECRET, secretBytes);
      attr.set(asset.Tag.ALIAS, SessionStore.stringToBytes(alias));
      attr.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
      attr.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
      await asset.add(attr);
      return new AssetWriteOutcome(true, false);
    } catch (err) {
      const bErr: BusinessError = err as BusinessError;
      const errCode: number = bErr !== undefined && typeof bErr.code === 'number' ? bErr.code : -1;
      DiagnosticLogger.warn(
        'AUTH',
        'AssetStore',
        'AssetStore add code=' + errCode.toString() + '; falling back to app-sandbox Preferences'
      );
      // 必须先清除旧 AssetStore 槽位，避免读取优先 AssetStore 时被陈旧值覆盖新写入的 Preferences 降级值
      await SessionStore.removeAssetSecret(alias);
      return new AssetWriteOutcome(false, true);
    }
  }

  private static async readAssetSecret(alias: string): Promise<string> {
    try {
      const query: asset.AssetMap = new Map<asset.Tag, asset.Value>();
      query.set(asset.Tag.ALIAS, SessionStore.stringToBytes(alias));
      query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
      const list: Array<asset.AssetMap> = await asset.query(query);
      if (list.length > 0) {
        const rawSecret: asset.Value | undefined = list[0].get(asset.Tag.SECRET);
        if (rawSecret instanceof Uint8Array) {
          return SessionStore.bytesToString(rawSecret).trim();
        }
      }
      return '';
    } catch (_err) {
      return '';
    }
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
