// DO NOT ADD LOGIC: pure re-export / forwarding facade during refactor transition.
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { AppearanceMode, BrandThemeKey, ColorSchemePreset } from '../theme/LinDoPalette';
import { DiagnosticLogger } from '../diagnostics/DiagnosticLogger';
import { LinuxDoSiteRules } from '../site/LinuxDoSiteRules';
import { BookmarkTagHistoryStore } from '../site/BookmarkTagStore';
import { MiniAppLibrary } from '../links/DeepLinkPolicy';
import {
  accountCookieSnapshot,
  AssetReadOutcome,
  GuestChoice,
  LocalDraftEntry,
  PendingBrowserOAuth,
  ReadHistoryEntry,
  SavedAccountEntry,
  StoredPreferencesSnapshot
} from './SessionModels';
import { PreferenceBackend } from './PreferenceBackend';
import { PreferencesStore } from './PreferencesStore';
import { ReadingHistoryStore } from './ReadingHistoryStore';
import { LocalDraftStore } from './LocalDraftStore';
import { AccountVault } from './AccountVault';

export {
  accountCookieSnapshot,
  AssetReadOutcome,
  GuestChoice,
  LocalDraftEntry,
  PendingBrowserOAuth,
  ReadHistoryEntry,
  SavedAccountEntry,
  StoredPreferencesSnapshot
} from './SessionModels';

/**
 * 鸿蒙原生持久化门面，按职责委托给：
 * - PreferenceBackend（Preferences 句柄、AES-GCM 加密封装、AssetStore I/O）
 * - PreferencesStore（主题/阅读/路由偏好与元数据快照）
 * - ReadingHistoryStore（阅读历史、固定帖子、信任域名、搜索历史）
 * - LocalDraftStore（加密本地草稿箱）
 * - AccountVault（多账号保险库、主会话 Cookie、待完成 OAuth/添加账号备份）
 */
export class SessionStore {
  static readonly KEY_DRAFTS: string = PreferenceBackend.KEY_DRAFTS;
  static readonly KEY_FALLBACK_COOKIES: string = PreferenceBackend.KEY_FALLBACK_COOKIES;
  static readonly ASSET_ALIAS_COOKIES: string = AccountVault.ASSET_ALIAS_COOKIES;
  static readonly ENVELOPE: string = PreferenceBackend.ENVELOPE;

  private static initialized: boolean = false;
  private static initPromise: Promise<void> | null = null;

  static get pref(): preferences.Preferences | null {
    return PreferenceBackend.pref;
  }

  static set pref(value: preferences.Preferences | null) {
    PreferenceBackend.pref = value;
  }

  static get vaultKey(): cryptoFramework.SymKey | null {
    return PreferenceBackend.vaultKey;
  }

  static set vaultKey(value: cryptoFramework.SymKey | null) {
    PreferenceBackend.vaultKey = value;
  }

  static isSessionRestoreIncomplete(): boolean {
    return AccountVault.isSessionRestoreIncomplete();
  }

  static init(context: common.Context): Promise<void> {
    if (SessionStore.initialized && PreferenceBackend.pref !== null) {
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
      const options: preferences.Options = { name: PreferenceBackend.PREF_NAME };
      PreferenceBackend.pref = await preferences.getPreferences(context, options);
      await PreferenceBackend.initializeVault(PreferenceBackend.pref);
      SessionStore.initialized = true;
      LinuxDoSiteRules.hydrateTrustedExternalHosts(ReadingHistoryStore.loadTrustedExternalHosts());
      BookmarkTagHistoryStore.read = (ownerKey: string): string => PreferencesStore.loadBookmarkTagsRaw(ownerKey);
      BookmarkTagHistoryStore.write = (ownerKey: string, jsonStr: string): void => PreferencesStore.saveBookmarkTagsRaw(ownerKey, jsonStr);
      MiniAppLibrary.read = (ownerKey: string): string => PreferencesStore.loadMiniAppsRaw(ownerKey);
      MiniAppLibrary.write = (ownerKey: string, jsonStr: string): void => PreferencesStore.saveMiniAppsRaw(ownerKey, jsonStr);
      DiagnosticLogger.info('SYSTEM', 'SessionStore', 'Initialized HarmonyOS Preferences store');
    } catch (err) {
      SessionStore.initPromise = null;
      DiagnosticLogger.error('SYSTEM', 'SessionStore', 'Preferences init failed: ' + JSON.stringify(err));
    }
  }

  static initializeVault(p: preferences.Preferences): Promise<void> { return PreferenceBackend.initializeVault(p); }
  static readProtected(p: preferences.Preferences, name: string): string { return PreferenceBackend.readProtected(p, name); }
  static open(name: string, value: string): string { return PreferenceBackend.open(name, value); }
  static writeAssetSecret(alias: string, text: string, prefKey: string): Promise<boolean> { return PreferenceBackend.writeAssetSecret(alias, text, prefKey); }
  static flushNowSync(): void { PreferenceBackend.flushNowSync(); }

  static browserAgentChanged(digest: string): boolean { return PreferencesStore.browserAgentChanged(digest); }
  static loadPreferences(): StoredPreferencesSnapshot { return PreferencesStore.loadPreferences(); }
  static saveAppearance(mode: AppearanceMode): void { PreferencesStore.saveAppearance(mode); }
  static saveLightweight(enabled: boolean): void { PreferencesStore.saveLightweight(enabled); }
  static saveTheme(themeKey: BrandThemeKey): void { PreferencesStore.saveTheme(themeKey); }
  static saveColorSchemePreset(preset: ColorSchemePreset): void { PreferencesStore.saveColorSchemePreset(preset); }
  static saveFontScaleIndex(index: number): void { PreferencesStore.saveFontScaleIndex(index); }
  static saveGuestEntered(entered: boolean): void { PreferencesStore.saveGuestEntered(entered); }
  static saveGuestChoice(choice: GuestChoice): void { PreferencesStore.saveGuestChoice(choice); }
  static saveLastUsername(username: string): void { PreferencesStore.saveLastUsername(username); }
  static loadLastUsername(): string { return PreferencesStore.loadLastUsername(); }
  static saveCompactFeed(isCompact: boolean): void { PreferencesStore.saveCompactFeed(isCompact); }
  static saveWideSplitEnabled(enabled: boolean): void { PreferencesStore.saveWideSplitEnabled(enabled); }
  static saveSplitFraction(fraction: number): void { PreferencesStore.saveSplitFraction(fraction); }
  static saveEnableAnimations(enabled: boolean): void { PreferencesStore.saveEnableAnimations(enabled); }
  static saveShowHomeMotto(show: boolean): void { PreferencesStore.saveShowHomeMotto(show); }
  static saveAutoOpenFirstTopic(autoOpen: boolean): void { PreferencesStore.saveAutoOpenFirstTopic(autoOpen); }
  static saveKeepOpenTopics(keep: boolean): void { PreferencesStore.saveKeepOpenTopics(keep); }
  static saveRememberReadingFloor(remember: boolean): void { PreferencesStore.saveRememberReadingFloor(remember); }
  static saveExpandFloorRepliesByDefault(expand: boolean): void { PreferencesStore.saveExpandFloorRepliesByDefault(expand); }
  static saveFlatPostStreamLayout(flat: boolean): void { PreferencesStore.saveFlatPostStreamLayout(flat); }
  static saveQuickSilentBookmark(silent: boolean): void { PreferencesStore.saveQuickSilentBookmark(silent); }
  static saveShowPostSignatures(show: boolean): void { PreferencesStore.saveShowPostSignatures(show); }
  static savePlayAnimatedSignatures(play: boolean): void { PreferencesStore.savePlayAnimatedSignatures(play); }
  static saveReaderFontFamily(fontFamily: string): void { PreferencesStore.saveReaderFontFamily(fontFamily); }
  static saveReaderFontStep(step: number): void { PreferencesStore.saveReaderFontStep(step); }
  static saveReaderWidthMode(mode: string): void { PreferencesStore.saveReaderWidthMode(mode); }
  static saveReaderPaperMode(mode: string): void { PreferencesStore.saveReaderPaperMode(mode); }
  static saveLockPhonePortrait(locked: boolean): void { PreferencesStore.saveLockPhonePortrait(locked); }
  static saveHideMascot(hide: boolean): void { PreferencesStore.saveHideMascot(hide); }
  static saveDefaultFeedSort(sort: string): void { PreferencesStore.saveDefaultFeedSort(sort); }
  static saveShowExactPostTime(show: boolean): void { PreferencesStore.saveShowExactPostTime(show); }
  static saveCompactAdjacentReplyQuote(compact: boolean): void { PreferencesStore.saveCompactAdjacentReplyQuote(compact); }
  static saveQuickImmersiveReader(enabled: boolean): void { PreferencesStore.saveQuickImmersiveReader(enabled); }
  static saveDefaultImmersiveReader(enabled: boolean): void { PreferencesStore.saveDefaultImmersiveReader(enabled); }
  static saveFloatingRefreshButton(enabled: boolean): void { PreferencesStore.saveFloatingRefreshButton(enabled); }
  static saveFloatingRefreshPosition(onRight: boolean, yRatio: number): void { PreferencesStore.saveFloatingRefreshPosition(onRight, yRatio); }
  static saveVerticalFloorScrubber(enabled: boolean): void { PreferencesStore.saveVerticalFloorScrubber(enabled); }
  static saveOpenExternalLinksInAppTab(enabled: boolean): void { PreferencesStore.saveOpenExternalLinksInAppTab(enabled); }
  static saveChatRich(enabled: boolean): void { PreferencesStore.saveChatRich(enabled); }
  static savePendingFeedNewTopicsOnly(onlyNew: boolean): void { PreferencesStore.savePendingFeedNewTopicsOnly(onlyNew); }
  static saveShowFeedCreatedTime(show: boolean): void { PreferencesStore.saveShowFeedCreatedTime(show); }
  static saveShowFeedBookmarkBadge(show: boolean): void { PreferencesStore.saveShowFeedBookmarkBadge(show); }
  static saveShowFeedTopicExcerpt(show: boolean): void { PreferencesStore.saveShowFeedTopicExcerpt(show); }
  static saveHideAvatars(hide: boolean): void { PreferencesStore.saveHideAvatars(hide); }
  static saveFocusScrollAutoHide(enabled: boolean): void { PreferencesStore.saveFocusScrollAutoHide(enabled); }
  static saveEnableMessageNotifications(enabled: boolean): void { PreferencesStore.saveEnableMessageNotifications(enabled); }
  static loadMiniAppsRaw(ownerKey: string): string { return PreferencesStore.loadMiniAppsRaw(ownerKey); }
  static saveMiniAppsRaw(ownerKey: string, jsonStr: string): void { PreferencesStore.saveMiniAppsRaw(ownerKey, jsonStr); }
  static clearLegacyPendingTimings(ownerKey: string): void { PreferencesStore.clearLegacyPendingTimings(ownerKey); }
  static loadBookmarkTagsRaw(ownerKey: string): string { return PreferencesStore.loadBookmarkTagsRaw(ownerKey); }
  static saveBookmarkTagsRaw(ownerKey: string, jsonStr: string): void { PreferencesStore.saveBookmarkTagsRaw(ownerKey, jsonStr); }
  static loadUserBadgesRaw(ownerKey: string): string { return PreferencesStore.loadUserBadgesRaw(ownerKey); }
  static saveUserBadgesRaw(ownerKey: string, jsonStr: string): void { PreferencesStore.saveUserBadgesRaw(ownerKey, jsonStr); }
  static loadLastViewedFloors(): string { return PreferencesStore.loadLastViewedFloors(); }
  static saveLastViewedFloors(encoded: string): void { PreferencesStore.saveLastViewedFloors(encoded); }
  static loadChatReadLedger(): string { return PreferencesStore.loadChatReadLedger(); }
  static saveChatReadLedger(encoded: string): void { PreferencesStore.saveChatReadLedger(encoded); }
  static loadNotificationReadLedger(): string { return PreferencesStore.loadNotificationReadLedger(); }
  static saveNotificationReadLedger(encoded: string): void { PreferencesStore.saveNotificationReadLedger(encoded); }
  static saveNavOrder(orderCsv: string): void { PreferencesStore.saveNavOrder(orderCsv); }
  static saveDiscoverSectionOrder(orderCsv: string): void { PreferencesStore.saveDiscoverSectionOrder(orderCsv); }
  static loadEnabledReactions(): string { return PreferencesStore.loadEnabledReactions(); }
  static saveEnabledReactions(rawPipeJoined: string): void { PreferencesStore.saveEnabledReactions(rawPipeJoined); }
  static loadEchRoutingMode(): string { return PreferencesStore.loadEchRoutingMode(); }
  static saveEchRoutingMode(mode: string): void { PreferencesStore.saveEchRoutingMode(mode); }
  static saveAppIconArtwork(artwork: string): void { PreferencesStore.saveAppIconArtwork(artwork); }
  static saveAppIconBg(bg: string): void { PreferencesStore.saveAppIconBg(bg); }
  static hasPendingDesktopIconReset(): boolean { return PreferencesStore.hasPendingDesktopIconReset(); }
  static clearPendingDesktopIconReset(): void { PreferencesStore.clearPendingDesktopIconReset(); }
  static saveCategoriesSnapshot(json: string): void { PreferencesStore.saveCategoriesSnapshot(json); }
  static loadCategoriesSnapshot(): string { return PreferencesStore.loadCategoriesSnapshot(); }
  static clearCachedCategories(): Promise<void> { return PreferencesStore.clearCachedCategories(); }
  static loadLastPromptedRelease(): string { return PreferencesStore.loadLastPromptedRelease(); }
  static saveLastPromptedRelease(tag: string): void { PreferencesStore.saveLastPromptedRelease(tag); }
  static loadDismissedAnnouncementIds(): string[] { return PreferencesStore.loadDismissedAnnouncementIds(); }
  static recordDismissedAnnouncementId(id: string): string[] { return PreferencesStore.recordDismissedAnnouncementId(id); }
  static loadChallengeLoopDismissMap(): Record<string, number> { return PreferencesStore.loadChallengeLoopDismissMap(); }
  static saveChallengeLoopDismissMap(map: Record<string, number>): void { PreferencesStore.saveChallengeLoopDismissMap(map); }

  static setActiveReadHistoryOwner(owner: string): void { ReadingHistoryStore.setActiveReadHistoryOwner(owner); }
  static getActiveAccountScopeKey(owner: string = ''): string { return ReadingHistoryStore.getActiveAccountScopeKey(owner); }
  static loadPinnedTopicsRaw(owner: string = ''): string { return ReadingHistoryStore.loadPinnedTopicsRaw(owner); }
  static savePinnedTopicsRaw(encoded: string, owner: string = ''): void { ReadingHistoryStore.savePinnedTopicsRaw(encoded, owner); }
  static loadReadHistory(owner: string = ''): ReadHistoryEntry[] { return ReadingHistoryStore.loadReadHistory(owner); }
  static recordVisitedTopic(topicId: number, title: string, categoryName: string, lastFloor: number, owner: string = ''): void { ReadingHistoryStore.recordVisitedTopic(topicId, title, categoryName, lastFloor, owner); }
  static clearReadHistory(owner: string = ''): void { ReadingHistoryStore.clearReadHistory(owner); }
  static loadTrustedExternalHosts(): string[] { return ReadingHistoryStore.loadTrustedExternalHosts(); }
  static addTrustedExternalHost(host: string): void { ReadingHistoryStore.addTrustedExternalHost(host); }
  static loadSearchHistory(owner: string): string[] { return ReadingHistoryStore.loadSearchHistory(owner); }
  static recordSearchQuery(owner: string, query: string): string[] { return ReadingHistoryStore.recordSearchQuery(owner, query); }
  static removeSearchQuery(owner: string, query: string): string[] { return ReadingHistoryStore.removeSearchQuery(owner, query); }
  static clearSearchHistory(owner: string): void { ReadingHistoryStore.clearSearchHistory(owner); }

  static loadDrafts(owner: string): LocalDraftEntry[] { return LocalDraftStore.loadDrafts(owner); }
  static getDraft(owner: string, draftKey: string): LocalDraftEntry | null { return LocalDraftStore.getDraft(owner, draftKey); }
  static saveDraft(draft: LocalDraftEntry): boolean { return LocalDraftStore.saveDraft(draft); }
  static deleteDraft(owner: string, draftKey: string): void { LocalDraftStore.deleteDraft(owner, draftKey); }
  static clearDraftsForOwner(owner: string): void { LocalDraftStore.clearDraftsForOwner(owner); }
  static markCloudDraftDiscarded(owner: string, draftKey: string, knownSeq: number = -1, replyToPostNumber: number = 0): number {
    return LocalDraftStore.markCloudDraftDiscarded(owner, draftKey, knownSeq, replyToPostNumber);
  }
  static clearCloudDraftDiscarded(owner: string, draftKey: string, expectedToken: number = 0): void {
    LocalDraftStore.clearCloudDraftDiscarded(owner, draftKey, expectedToken);
  }
  static clearAllCloudDraftTombstones(): void {
    LocalDraftStore.clearAllCloudDraftTombstones();
  }
  static isCloudDraftSuppressedByDiscard(owner: string, draftKey: string, remoteSeq: number, remoteFloor: number = 0): boolean {
    return LocalDraftStore.isCloudDraftSuppressedByDiscard(owner, draftKey, remoteSeq, remoteFloor);
  }

  static loadSavedAccounts(): Promise<SavedAccountEntry[]> { return AccountVault.loadSavedAccounts(); }
  static upsertSavedAccount(entry: SavedAccountEntry): Promise<void> { return AccountVault.upsertSavedAccount(entry); }
  static removeSavedAccount(username: string): Promise<void> { return AccountVault.removeSavedAccount(username); }
  static markSavedAccountNeedsLogin(username: string, needsLogin: boolean): Promise<void> { return AccountVault.markSavedAccountNeedsLogin(username, needsLogin); }
  static refreshSavedAccountCookiesIfPresent(username: string, cookies: string): Promise<void> { return AccountVault.refreshSavedAccountCookiesIfPresent(username, cookies); }
  static refreshSavedAccountCookiesMatchingOldT(oldToken: string, newCookies: string, preferredUsername: string = ''): Promise<void> { return AccountVault.refreshSavedAccountCookiesMatchingOldT(oldToken, newCookies, preferredUsername); }
  static savePendingAddAccountBackupCookies(cookies: string): Promise<boolean> { return AccountVault.savePendingAddAccountBackupCookies(cookies); }
  static loadPendingAddAccountBackupCookies(): Promise<string> { return AccountVault.loadPendingAddAccountBackupCookies(); }
  static clearPendingAddAccountBackupCookies(): Promise<void> { return AccountVault.clearPendingAddAccountBackupCookies(); }
  static savePendingBrowserOAuth(pending: PendingBrowserOAuth): Promise<void> { return AccountVault.savePendingBrowserOAuth(pending); }
  static loadPendingBrowserOAuth(): Promise<PendingBrowserOAuth | null> { return AccountVault.loadPendingBrowserOAuth(); }
  static clearPendingBrowserOAuth(): Promise<void> { return AccountVault.clearPendingBrowserOAuth(); }
  static saveSessionCookies(cookieHeader: string): Promise<void> { return AccountVault.saveSessionCookies(cookieHeader); }
  static loadSessionCookies(): Promise<string> { return AccountVault.loadSessionCookies(); }
  static clearSessionCookies(): Promise<void> { return AccountVault.clearSessionCookies(); }
}
