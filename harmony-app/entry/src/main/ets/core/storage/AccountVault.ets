// @contract
// Owned state:    savedAccountsQueue, sessionWriteQueue, sessionRestoreIncompleteFlag
// Inputs/Events:  saved accounts CRUD, session cookies save/load/clear, add-account backup, pending browser OAuth
// Forbidden:      UI imports, ArkWeb, DiscourseClient
// Log tag:        [harmony.storage.vault]
// Targeted test:  node scripts/test-harmony-regressions.cjs

import { preferences } from '@kit.ArkData';
import { DiagnosticLogger } from '../diagnostics/DiagnosticLogger';
import { asArray, asRecord, readBool, readNum, readStr } from '../model/LinuxDoModels';
import { accountCookieSnapshot, AssetReadOutcome, PendingBrowserOAuth, SavedAccountEntry } from './SessionModels';
import { PreferenceBackend } from './PreferenceBackend';
import { PreferencesStore } from './PreferencesStore';

export class AccountVault {
  static readonly KEY_SAVED_ACCOUNTS_META: string = 'saved_accounts_meta_v2';
  static readonly ASSET_ALIAS_COOKIES: string = 'lindo.harmony.session.cookies.v1';
  static readonly ASSET_ALIAS_ACCOUNTS_LEGACY: string = 'lindo.harmony.saved.accounts.v1';
  static readonly ASSET_ALIAS_ACCOUNT_COOKIE_PREFIX: string = 'lindo.harmony.acct.cookie.v2.';
  static readonly ASSET_ALIAS_ADD_ACCOUNT_BACKUP: string = 'lindo.harmony.add.account.backup.v1';
  static readonly ASSET_ALIAS_PENDING_BROWSER_OAUTH: string = 'lindo.harmony.pending.browser.oauth.v1';

  private static savedAccountsQueue: Promise<void> = Promise.resolve();
  private static sessionWriteQueue: Promise<void> = Promise.resolve();
  private static sessionRestoreIncompleteFlag: boolean = false;

  static isSessionRestoreIncomplete(): boolean {
    return AccountVault.sessionRestoreIncompleteFlag;
  }

  private static accountCookieAlias(username: string): string {
    const clean: string = username.trim().toLowerCase().replace(/[^a-z0-9._-]/g, '_');
    return AccountVault.ASSET_ALIAS_ACCOUNT_COOKIE_PREFIX + clean;
  }

  private static accountFallbackCookieKey(username: string): string {
    const clean: string = username.trim().toLowerCase().replace(/[^a-z0-9._-]/g, '_');
    return PreferenceBackend.KEY_ACCOUNT_FALLBACK_COOKIE_PREFIX + clean;
  }

  private static async readAccountCookieSecret(username: string): Promise<string> {
    const alias: string = AccountVault.accountCookieAlias(username);
    const fromAsset = await PreferenceBackend.readAssetSecretDetailed(alias);
    if (fromAsset.value.length > 0 || fromAsset.transientFailure) {
      return fromAsset.value;
    }
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    if (p === null) {
      return '';
    }
    try {
      return PreferenceBackend.readProtected(p, AccountVault.accountFallbackCookieKey(username)).trim();
    } catch (_err) {
      return '';
    }
  }

  private static async writeAccountCookieSecret(username: string, cookies: string): Promise<void> {
    const alias: string = AccountVault.accountCookieAlias(username);
    const fbKey: string = AccountVault.accountFallbackCookieKey(username);
    if (!await PreferenceBackend.writeAssetSecret(alias, accountCookieSnapshot(cookies), fbKey)) {
      throw new Error('account_secret_unavailable');
    }
  }

  private static async removeAccountCookieSecret(username: string): Promise<void> {
    await PreferenceBackend.removeAssetSecret(AccountVault.accountCookieAlias(username));
    PreferenceBackend.deleteSyncAndFlush(AccountVault.accountFallbackCookieKey(username));
  }

  static async loadSavedAccounts(): Promise<SavedAccountEntry[]> {
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    let metaRaw: string = '';
    if (p !== null) {
      try {
        metaRaw = (p.getSync(AccountVault.KEY_SAVED_ACCOUNTS_META, '') as string).trim();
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
            a.cookies = accountCookieSnapshot(await AccountVault.readAccountCookieSecret(a.username));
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
    let legacyRaw: string = await PreferenceBackend.readAssetSecret(AccountVault.ASSET_ALIAS_ACCOUNTS_LEGACY);
    if (legacyRaw.length === 0 && p !== null) {
      try {
        legacyRaw = PreferenceBackend.readProtected(p, PreferenceBackend.KEY_SAVED_ACCOUNTS_LEGACY_META).trim();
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
        await AccountVault.persistSavedAccounts(migrated);
        await PreferenceBackend.removeAssetSecret(AccountVault.ASSET_ALIAS_ACCOUNTS_LEGACY);
        PreferenceBackend.deleteSyncAndFlush(PreferenceBackend.KEY_SAVED_ACCOUNTS_LEGACY_META);
      }
      return migrated;
    } catch (_err) {
      return [];
    }
  }

  private static enqueueSavedAccountsOp(op: () => Promise<void>): Promise<void> {
    const next: Promise<void> = AccountVault.savedAccountsQueue.then(op, op);
    AccountVault.savedAccountsQueue = next.catch(() => {
      // keep queue alive
    });
    return next;
  }

  static upsertSavedAccount(entry: SavedAccountEntry): Promise<void> {
    if (entry.username.length === 0 || entry.username === 'linuxdo_user' || accountCookieSnapshot(entry.cookies).length === 0) {
      return Promise.resolve();
    }
    return AccountVault.enqueueSavedAccountsOp(async () => {
      const list: SavedAccountEntry[] = await AccountVault.loadSavedAccounts();
      const next: SavedAccountEntry[] = [entry];
      for (let i = 0; i < list.length; i++) {
        if (list[i].username.toLowerCase() !== entry.username.toLowerCase()) {
          next.push(list[i]);
        }
      }
      const trimmed: SavedAccountEntry[] = next.slice(0, 10);
      await AccountVault.writeAccountCookieSecret(entry.username, entry.cookies);
      await AccountVault.persistSavedAccounts(trimmed, false);
      if (next.length > 10) {
        for (let i = 10; i < next.length; i++) {
          await AccountVault.removeAccountCookieSecret(next[i].username);
        }
      }
    });
  }

  static removeSavedAccount(username: string): Promise<void> {
    const cleanTarget: string = username.trim();
    if (cleanTarget.length === 0) {
      return Promise.resolve();
    }
    return AccountVault.enqueueSavedAccountsOp(async () => {
      const list: SavedAccountEntry[] = await AccountVault.loadSavedAccounts();
      const next: SavedAccountEntry[] = [];
      for (let i = 0; i < list.length; i++) {
        if (list[i].username.toLowerCase() !== cleanTarget.toLowerCase()) {
          next.push(list[i]);
        }
      }
      await AccountVault.persistSavedAccounts(next, false);
      await AccountVault.removeAccountCookieSecret(cleanTarget);
    });
  }

  static markSavedAccountNeedsLogin(username: string, needsLogin: boolean): Promise<void> {
    const cleanTarget: string = username.trim().toLowerCase();
    if (cleanTarget.length === 0) {
      return Promise.resolve();
    }
    return AccountVault.enqueueSavedAccountsOp(async () => {
      const list: SavedAccountEntry[] = await AccountVault.loadSavedAccounts();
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
        await AccountVault.persistSavedAccounts(list, false);
      }
    });
  }

  static refreshSavedAccountCookiesIfPresent(username: string, cookies: string): Promise<void> {
    const cleanTarget: string = username.trim().toLowerCase();
    const cleanCookies: string = accountCookieSnapshot(cookies);
    if (cleanTarget.length === 0 || cleanTarget === 'guest' || cleanTarget === 'linuxdo_user' || cleanCookies.length === 0) {
      return Promise.resolve();
    }
    return AccountVault.enqueueSavedAccountsOp(async () => {
      const list: SavedAccountEntry[] = await AccountVault.loadSavedAccounts();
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
        await AccountVault.writeAccountCookieSecret(cleanTarget, cleanCookies);
        await AccountVault.persistSavedAccounts(list, false);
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
    return AccountVault.enqueueSavedAccountsOp(async () => {
      const list: SavedAccountEntry[] = await AccountVault.loadSavedAccounts();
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
        await AccountVault.writeAccountCookieSecret(matchedUser, cleanCookies);
        await AccountVault.persistSavedAccounts(list, false);
      }
    });
  }

  static async savePendingAddAccountBackupCookies(cookies: string): Promise<boolean> {
    const trimmed: string = accountCookieSnapshot(cookies);
    if (trimmed.length === 0) {
      await AccountVault.clearPendingAddAccountBackupCookies();
      return false;
    }
    return PreferenceBackend.writeAssetSecret(
      AccountVault.ASSET_ALIAS_ADD_ACCOUNT_BACKUP,
      trimmed,
      PreferenceBackend.KEY_FALLBACK_ADD_ACCOUNT_BACKUP
    );
  }

  static async loadPendingAddAccountBackupCookies(): Promise<string> {
    const fromAsset: string = await PreferenceBackend.readAssetSecret(AccountVault.ASSET_ALIAS_ADD_ACCOUNT_BACKUP);
    if (fromAsset.length > 0) {
      return accountCookieSnapshot(fromAsset);
    }
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    if (p === null) {
      return '';
    }
    try {
      return accountCookieSnapshot(PreferenceBackend.readProtected(p, PreferenceBackend.KEY_FALLBACK_ADD_ACCOUNT_BACKUP));
    } catch (_err) {
      return '';
    }
  }

  static async clearPendingAddAccountBackupCookies(): Promise<void> {
    await PreferenceBackend.removeAssetSecret(AccountVault.ASSET_ALIAS_ADD_ACCOUNT_BACKUP);
    PreferenceBackend.deleteSyncAndFlush(PreferenceBackend.KEY_FALLBACK_ADD_ACCOUNT_BACKUP);
    PreferenceBackend.flushNowSync();
  }

  static async savePendingBrowserOAuth(pending: PendingBrowserOAuth): Promise<void> {
    if (pending.privateKeyPem.trim().length === 0 || pending.nonce.trim().length === 0) {
      await AccountVault.clearPendingBrowserOAuth();
      return;
    }
    const payload: Record<string, Object> = {
      'privateKeyPem': pending.privateKeyPem,
      'nonce': pending.nonce,
      'createdAtMs': pending.createdAtMs > 0 ? pending.createdAtMs : Date.now()
    };
    const serialized: string = JSON.stringify(payload);
    if (!await PreferenceBackend.writeAssetSecret(
      AccountVault.ASSET_ALIAS_PENDING_BROWSER_OAUTH,
      serialized,
      PreferenceBackend.KEY_FALLBACK_PENDING_BROWSER_OAUTH
    )) {
      throw new Error('oauth_secret_unavailable');
    }
  }

  static async loadPendingBrowserOAuth(): Promise<PendingBrowserOAuth | null> {
    let raw: string = await PreferenceBackend.readAssetSecret(AccountVault.ASSET_ALIAS_PENDING_BROWSER_OAUTH);
    if (raw.length === 0) {
      const p: preferences.Preferences | null = PreferenceBackend.pref;
      if (p !== null) {
        try {
          raw = PreferenceBackend.readProtected(p, PreferenceBackend.KEY_FALLBACK_PENDING_BROWSER_OAUTH).trim();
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
    await PreferenceBackend.removeAssetSecret(AccountVault.ASSET_ALIAS_PENDING_BROWSER_OAUTH);
    PreferenceBackend.deleteSyncAndFlush(PreferenceBackend.KEY_FALLBACK_PENDING_BROWSER_OAUTH);
    PreferenceBackend.flushNowSync();
  }

  private static async persistSavedAccounts(list: SavedAccountEntry[], migrateSecrets: boolean = true): Promise<void> {
    const metaArr: Array<Record<string, Object>> = [];
    for (let i = 0; i < list.length; i++) {
      const a: SavedAccountEntry = list[i];
      if (migrateSecrets && a.cookies.length > 0) {
        await AccountVault.writeAccountCookieSecret(a.username, a.cookies);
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
    const p = PreferenceBackend.pref;
    if (p === null) {
      throw new Error('account_metadata_unavailable');
    }
    p.putSync(AccountVault.KEY_SAVED_ACCOUNTS_META, JSON.stringify(metaArr));
    await p.flush();
  }

  static saveSessionCookies(cookieHeader: string): Promise<void> {
    const operation = AccountVault.sessionWriteQueue.then(() => AccountVault.persistSessionCookies(cookieHeader));
    AccountVault.sessionWriteQueue = operation.catch(() => {
      AccountVault.sessionRestoreIncompleteFlag = true;
    });
    return operation;
  }

  private static async persistSessionCookies(cookieHeader: string): Promise<void> {
    const trimmed: string = accountCookieSnapshot(cookieHeader);
    if (cookieHeader.trim().length > 0 && trimmed.length === 0) {
      return;
    }
    if (trimmed.length === 0) {
      if (AccountVault.sessionRestoreIncompleteFlag) {
        DiagnosticLogger.warn('AUTH', 'AccountVault', '[harmony.storage.vault][clear_blocked] session_gen=- req_id=- tab_id=- attempt=- reason=session_restore_incomplete');
        return;
      }
      await AccountVault.clearSessionSecrets();
      return;
    }
    AccountVault.sessionRestoreIncompleteFlag = false;
    AccountVault.sessionRestoreIncompleteFlag = !await PreferenceBackend.writeAssetSecret(
      AccountVault.ASSET_ALIAS_COOKIES, trimmed, PreferenceBackend.KEY_FALLBACK_COOKIES);
  }

  static async loadSessionCookies(): Promise<string> {
    const res: AssetReadOutcome = await PreferenceBackend.readAssetSecretDetailed(AccountVault.ASSET_ALIAS_COOKIES);
    if (res.transientFailure) {
      AccountVault.sessionRestoreIncompleteFlag = true;
      return '';
    }
    if (res.value.length > 0) {
      AccountVault.sessionRestoreIncompleteFlag = false;
      return accountCookieSnapshot(res.value);
    }
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    if (p !== null) {
      const fallback: string = PreferenceBackend.readPart<string>(
        'fallbackCookies',
        () => PreferenceBackend.readProtected(p, PreferenceBackend.KEY_FALLBACK_COOKIES).trim(),
        ''
      );
      if (fallback.length > 0) {
        AccountVault.sessionRestoreIncompleteFlag = false;
        return accountCookieSnapshot(fallback);
      }
    }
    AccountVault.sessionRestoreIncompleteFlag = res.transientFailure;
    return '';
  }

  static clearSessionCookies(): Promise<void> {
    const operation = AccountVault.sessionWriteQueue.then(() => AccountVault.clearSessionSecrets());
    AccountVault.sessionWriteQueue = operation.catch(() => {
      AccountVault.sessionRestoreIncompleteFlag = true;
    });
    return operation;
  }

  private static async clearSessionSecrets(): Promise<void> {
    AccountVault.sessionRestoreIncompleteFlag = false;
    await PreferenceBackend.removeAssetSecret(AccountVault.ASSET_ALIAS_COOKIES);
    PreferenceBackend.deleteSyncAndFlush(PreferenceBackend.KEY_FALLBACK_COOKIES);
    PreferencesStore.saveLastUsername('');
  }
}
