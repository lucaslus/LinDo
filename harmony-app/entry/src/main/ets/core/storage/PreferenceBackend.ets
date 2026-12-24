// @contract
// Owned state:    pref (Preferences handle), vaultKey (AES-256-GCM SymKey)
// Inputs/Events:  init/readPart/putSyncAndFlush/deleteSyncAndFlush/flushNowSync/initializeVault/seal/open/writeAssetSecret/readAssetSecret*
// Forbidden:      UI imports, ArkWeb, DiscourseClient, SessionStore
// Log tag:        [harmony.storage.backend]
// Targeted test:  node scripts/test-harmony-regressions.cjs && node scripts/test-harmony-parity-probes.cjs

import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { preferences } from '@kit.ArkData';
import { asset } from '@kit.AssetStoreKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { DiagnosticLogger } from '../diagnostics/DiagnosticLogger';
import { AssetReadOutcome } from './SessionModels';

export class PreferenceBackend {
  static readonly PREF_NAME: string = 'lindo_harmony_prefs';
  static readonly KEY_DRAFTS: string = 'local_drafts_v1';
  static readonly KEY_SAVED_ACCOUNTS_LEGACY_META: string = 'saved_accounts_meta_v1';
  static readonly KEY_FALLBACK_COOKIES: string = 'fallback_session_cookies';
  static readonly KEY_ACCOUNT_FALLBACK_COOKIE_PREFIX: string = 'fallback_acct_cookie_';
  static readonly KEY_FALLBACK_ADD_ACCOUNT_BACKUP: string = 'fallback_add_account_backup_v1';
  static readonly KEY_FALLBACK_PENDING_BROWSER_OAUTH: string = 'fallback_pending_browser_oauth_v1';
  static readonly VAULT_KEY_ALIAS: string = 'lindo.harmony.preference.key.v1';
  static readonly ENVELOPE: string = 'lindo:gcm:v1:';
  static readonly ASSET_ERR_NOT_FOUND: number = 24000002;

  static pref: preferences.Preferences | null = null;
  static vaultKey: cryptoFramework.SymKey | null = null;

  static readPart<T>(part: string, reader: () => T, fallback: T): T {
    try {
      return reader();
    } catch (err) {
      const bErr: BusinessError = err as BusinessError;
      const errCode: number = bErr !== undefined && typeof bErr.code === 'number' ? bErr.code : -1;
      DiagnosticLogger.warn('SYSTEM', 'PreferenceBackend', 'Pref read failed part=' + part + ' code=' + errCode.toString());
      return fallback;
    }
  }

  static flushNowSync(): void {
    const p: preferences.Preferences | null = PreferenceBackend.pref;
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

  static putSyncAndFlush(key: string, value: preferences.ValueType): void {
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    if (p === null) {
      return;
    }
    try {
      p.putSync(key, value);
      p.flush().catch((err: BusinessError) => {
        DiagnosticLogger.warn('SYSTEM', 'PreferenceBackend', 'Flush pref failed for ' + key + ': ' + JSON.stringify(err));
      });
    } catch (err) {
      DiagnosticLogger.warn('SYSTEM', 'PreferenceBackend', 'Write pref failed for ' + key + ': ' + JSON.stringify(err));
    }
  }

  static deleteSyncAndFlush(key: string): void {
    const p: preferences.Preferences | null = PreferenceBackend.pref;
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

  static stringToBytes(str: string): Uint8Array {
    if (str.length === 0) {
      return new Uint8Array(0);
    }
    const encoder: util.TextEncoder = new util.TextEncoder();
    return encoder.encodeInto(str) ?? new Uint8Array(0);
  }

  static bytesToString(bytes: Uint8Array): string {
    const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
    return decoder.decodeToString(bytes);
  }

  // Never recreate a key on a transient query error, or replace a key created concurrently.
  static async initializeVault(p: preferences.Preferences): Promise<void> {
    try {
      const helper: util.Base64Helper = new util.Base64Helper();
      const alias: string = PreferenceBackend.VAULT_KEY_ALIAS;
      let stored: AssetReadOutcome = await PreferenceBackend.readAssetSecretDetailed(alias);
      const values: Record<string, Object> = p.getAllSync() as Record<string, Object>;
      const keys: string[] = Object.keys(values).filter((key: string) => key === PreferenceBackend.KEY_DRAFTS ||
        key === PreferenceBackend.KEY_SAVED_ACCOUNTS_LEGACY_META ||
        key === PreferenceBackend.KEY_FALLBACK_COOKIES ||
        key === PreferenceBackend.KEY_FALLBACK_PENDING_BROWSER_OAUTH ||
        key === PreferenceBackend.KEY_FALLBACK_ADD_ACCOUNT_BACKUP ||
        key.startsWith(PreferenceBackend.KEY_ACCOUNT_FALLBACK_COOKIE_PREFIX));
      if (!stored.transientFailure && stored.value.length === 0) {
        if (keys.some((k: string) => String(values[k]).startsWith(PreferenceBackend.ENVELOPE))) {
          return;
        }
        const random: Uint8Array = cryptoFramework.createRandom().generateRandomSync(32).data;
        const attrs: asset.AssetMap = new Map<asset.Tag, asset.Value>();
        attrs.set(asset.Tag.SECRET, PreferenceBackend.stringToBytes(helper.encodeToStringSync(random)));
        attrs.set(asset.Tag.ALIAS, PreferenceBackend.stringToBytes(alias));
        attrs.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
        attrs.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.THROW_ERROR);
        try {
          await asset.add(attrs);
        } catch (_conflict) {
          // Only a subsequent successful read is authoritative.
        }
        stored = await PreferenceBackend.readAssetSecretDetailed(alias);
      }
      if (stored.transientFailure || stored.value.length === 0) {
        return;
      }
      const material: cryptoFramework.DataBlob = { data: helper.decodeSync(stored.value) };
      PreferenceBackend.vaultKey = cryptoFramework.createSymKeyGenerator('AES256').convertKeySync(material);
      for (let i = 0; i < keys.length; i++) {
        const name: string = keys[i];
        const raw: string = p.getSync(name, '') as string;
        if (raw.length > 0 && !raw.startsWith(PreferenceBackend.ENVELOPE)) {
          const sealed: string = PreferenceBackend.seal(name, raw);
          if (PreferenceBackend.open(name, sealed) === raw) {
            p.putSync(name, sealed);
          }
        }
      }
      await p.flush();
    } catch (_err) {
      DiagnosticLogger.warn('AUTH', 'PreferenceBackend', 'Protected storage unavailable, keeping existing values');
    }
  }

  private static crypt(name: string, data: Uint8Array, iv: Uint8Array, tag?: Uint8Array): Uint8Array {
    const key: cryptoFramework.SymKey | null = PreferenceBackend.vaultKey;
    if (key === null) {
      throw new Error('vault_not_ready');
    }
    const params: cryptoFramework.GcmParamsSpec = {
      algName: 'GcmParamsSpec',
      iv: { data: iv },
      aad: { data: PreferenceBackend.stringToBytes(name) },
      authTag: { data: tag ?? new Uint8Array(16) }
    };
    const cipher: cryptoFramework.Cipher = cryptoFramework.createCipher('AES256|GCM|NoPadding');
    cipher.initSync(tag === undefined ? cryptoFramework.CryptoMode.ENCRYPT_MODE :
      cryptoFramework.CryptoMode.DECRYPT_MODE, key, params);
    return cipher.doFinalSync({ data: data }).data;
  }

  static seal(name: string, value: string): string {
    const iv: Uint8Array = cryptoFramework.createRandom().generateRandomSync(12).data;
    const encrypted: Uint8Array = PreferenceBackend.crypt(name, PreferenceBackend.stringToBytes(value), iv);
    const bytes: Uint8Array = new Uint8Array(iv.length + encrypted.length);
    bytes.set(iv);
    bytes.set(encrypted, iv.length);
    return PreferenceBackend.ENVELOPE + new util.Base64Helper().encodeToStringSync(bytes);
  }

  static open(name: string, value: string): string {
    const data: Uint8Array = new util.Base64Helper().decodeSync(value.slice(PreferenceBackend.ENVELOPE.length));
    if (data.length < 28) {
      throw new Error('invalid_envelope');
    }
    return PreferenceBackend.bytesToString(PreferenceBackend.crypt(name, data.slice(12, data.length - 16),
      data.slice(0, 12), data.slice(data.length - 16)));
  }

  static readProtected(p: preferences.Preferences, name: string): string {
    const value: string = p.getSync(name, '') as string;
    return value.startsWith(PreferenceBackend.ENVELOPE) ? PreferenceBackend.open(name, value) : value;
  }

  static async writeAssetSecret(alias: string, text: string, prefKey: string): Promise<boolean> {
    try {
      const bytes: Uint8Array = PreferenceBackend.stringToBytes(text);
      if (bytes.length > 960) {
        const p: preferences.Preferences | null = PreferenceBackend.pref;
        if (p === null) {
          return false;
        }
        const sealed: string = PreferenceBackend.seal(prefKey, text);
        if (PreferenceBackend.open(prefKey, sealed) !== text) {
          return false;
        }
        p.putSync(prefKey, sealed);
        await p.flush();
        if (PreferenceBackend.readProtected(p, prefKey) !== text) {
          return false;
        }
        await PreferenceBackend.removeAssetSecret(alias);
        const previous: AssetReadOutcome = await PreferenceBackend.readAssetSecretDetailed(alias);
        return !previous.transientFailure && previous.value.length === 0;
      }
      const attr: asset.AssetMap = new Map<asset.Tag, asset.Value>();
      attr.set(asset.Tag.SECRET, bytes);
      attr.set(asset.Tag.ALIAS, PreferenceBackend.stringToBytes(alias));
      attr.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
      attr.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
      await asset.add(attr);
      PreferenceBackend.deleteSyncAndFlush(prefKey);
      return true;
    } catch (_err) {
      DiagnosticLogger.warn('AUTH', 'AssetStore', 'Secret write failed, preserving prior credentials');
      return false;
    }
  }

  static async readAssetSecretDetailed(alias: string): Promise<AssetReadOutcome> {
    try {
      const query: asset.AssetMap = new Map<asset.Tag, asset.Value>();
      query.set(asset.Tag.ALIAS, PreferenceBackend.stringToBytes(alias));
      query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
      const list: Array<asset.AssetMap> = await asset.query(query);
      if (list.length > 0) {
        const rawSecret: asset.Value | undefined = list[0].get(asset.Tag.SECRET);
        if (rawSecret instanceof Uint8Array) {
          return new AssetReadOutcome(PreferenceBackend.bytesToString(rawSecret).trim(), false);
        }
      }
      return new AssetReadOutcome('', false);
    } catch (err) {
      const bErr: BusinessError = err as BusinessError;
      const errCode: number = bErr !== undefined && typeof bErr.code === 'number' ? bErr.code : -1;
      if (errCode === PreferenceBackend.ASSET_ERR_NOT_FOUND) {
        return new AssetReadOutcome('', false);
      }
      DiagnosticLogger.warn('AUTH', 'AssetStore', 'Transient AssetStore query error alias=' + alias + ' code=' + errCode.toString());
      return new AssetReadOutcome('', true);
    }
  }

  static async readAssetSecret(alias: string): Promise<string> {
    const res: AssetReadOutcome = await PreferenceBackend.readAssetSecretDetailed(alias);
    return res.value;
  }

  static async removeAssetSecret(alias: string): Promise<void> {
    try {
      const query: asset.AssetMap = new Map<asset.Tag, asset.Value>();
      query.set(asset.Tag.ALIAS, PreferenceBackend.stringToBytes(alias));
      await asset.remove(query);
    } catch (_err) {
      // ignore if absent
    }
  }
}
