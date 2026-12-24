// @contract
// Owned state:    activeReadHistoryOwner (account scope key for reading history & pinned topics)
// Inputs/Events:  read/record/clear history, pinned topics, trusted external hosts, search history
// Forbidden:      UI imports, ArkWeb, AssetStore secrets
// Log tag:        [harmony.storage.history]
// Targeted test:  node scripts/test-harmony-parity-probes.cjs

import { preferences } from '@kit.ArkData';
import { asArray, asRecord, readNum, readStr } from '../model/LinuxDoModels';
import { LinuxDoSiteRules } from '../site/LinuxDoSiteRules';
import { ReadHistoryEntry } from './SessionModels';
import { PreferenceBackend } from './PreferenceBackend';

export class ReadingHistoryStore {
  private static readonly KEY_READ_HISTORY_LEGACY: string = 'read_history_v1';
  private static readonly KEY_READ_HISTORY_PREFIX: string = 'read_history_v2_';
  private static readonly KEY_PINNED_TOPICS_PREFIX: string = 'pinned_topics_v1_';
  private static readonly KEY_TRUSTED_EXT_HOSTS: string = 'trusted_ext_hosts_v1';
  private static readonly KEY_SEARCH_HISTORY_PREFIX: string = 'search_history_v1_';

  private static activeReadHistoryOwner: string = '';

  static setActiveReadHistoryOwner(owner: string): void {
    ReadingHistoryStore.activeReadHistoryOwner = owner.trim().toLowerCase();
  }

  static getActiveAccountScopeKey(owner: string = ''): string {
    const chosen: string = (owner.trim().length > 0 ? owner : ReadingHistoryStore.activeReadHistoryOwner).trim().toLowerCase();
    return chosen.length > 0 ? chosen : '__guest__';
  }

  private static pinnedTopicsKey(owner: string = ''): string {
    return ReadingHistoryStore.KEY_PINNED_TOPICS_PREFIX + ReadingHistoryStore.getActiveAccountScopeKey(owner);
  }

  static loadPinnedTopicsRaw(owner: string = ''): string {
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    if (p === null) {
      return '';
    }
    try {
      return (p.getSync(ReadingHistoryStore.pinnedTopicsKey(owner), '') as string).trim();
    } catch (_err) {
      return '';
    }
  }

  static savePinnedTopicsRaw(encoded: string, owner: string = ''): void {
    const key: string = ReadingHistoryStore.pinnedTopicsKey(owner);
    const clean: string = encoded.trim();
    if (clean.length === 0) {
      PreferenceBackend.deleteSyncAndFlush(key);
    } else {
      PreferenceBackend.putSyncAndFlush(key, clean);
    }
  }

  private static readHistoryKey(owner: string = ''): string {
    const chosen: string = (owner.trim().length > 0 ? owner : ReadingHistoryStore.activeReadHistoryOwner).trim().toLowerCase();
    return ReadingHistoryStore.KEY_READ_HISTORY_PREFIX + (chosen.length > 0 ? chosen : '__guest__');
  }

  static loadReadHistory(owner: string = ''): ReadHistoryEntry[] {
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    if (p === null) {
      return [];
    }
    try {
      const resolvedOwner: string = (owner.trim().length > 0 ? owner : ReadingHistoryStore.activeReadHistoryOwner).trim().toLowerCase();
      const scopedKey: string = ReadingHistoryStore.readHistoryKey(owner);
      let raw: string = p.getSync(scopedKey, '') as string;
      if (raw.length === 0) {
        // 仅在确认具体登录账号时一次性迁移旧全局阅读历史，避免冷启动尚未拉取 currentUser 时把旧历史迁给 __guest__ 导致登录用户丢失历史
        if (resolvedOwner.length > 0) {
          const legacy: string = (p.getSync(ReadingHistoryStore.KEY_READ_HISTORY_LEGACY, '') as string).trim();
          if (legacy.length > 2) {
            raw = legacy;
            PreferenceBackend.putSyncAndFlush(scopedKey, legacy);
            PreferenceBackend.deleteSyncAndFlush(ReadingHistoryStore.KEY_READ_HISTORY_LEGACY);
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
    const list: ReadHistoryEntry[] = ReadingHistoryStore.loadReadHistory(owner);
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
    PreferenceBackend.putSyncAndFlush(ReadingHistoryStore.readHistoryKey(owner), JSON.stringify(serialized));
  }

  static clearReadHistory(owner: string = ''): void {
    PreferenceBackend.deleteSyncAndFlush(ReadingHistoryStore.readHistoryKey(owner));
    PreferenceBackend.deleteSyncAndFlush(ReadingHistoryStore.KEY_READ_HISTORY_LEGACY);
  }

  static loadTrustedExternalHosts(): string[] {
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    if (p === null) {
      return [];
    }
    try {
      const raw: string = p.getSync(ReadingHistoryStore.KEY_TRUSTED_EXT_HOSTS, '[]') as string;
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
    const list: string[] = ReadingHistoryStore.loadTrustedExternalHosts();
    if (!list.includes(clean)) {
      list.push(clean);
      PreferenceBackend.putSyncAndFlush(ReadingHistoryStore.KEY_TRUSTED_EXT_HOSTS, JSON.stringify(list));
    }
  }

  private static searchHistoryKey(owner: string): string {
    const cleanOwner: string = owner.trim().toLowerCase();
    return ReadingHistoryStore.KEY_SEARCH_HISTORY_PREFIX + (cleanOwner.length > 0 ? cleanOwner : '__guest__');
  }

  static loadSearchHistory(owner: string): string[] {
    const p: preferences.Preferences | null = PreferenceBackend.pref;
    if (p === null) {
      return [];
    }
    try {
      const raw: string = p.getSync(ReadingHistoryStore.searchHistoryKey(owner), '[]') as string;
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
    const list: string[] = ReadingHistoryStore.loadSearchHistory(owner);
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
    PreferenceBackend.putSyncAndFlush(ReadingHistoryStore.searchHistoryKey(owner), JSON.stringify(next));
    return next;
  }

  static removeSearchQuery(owner: string, query: string): string[] {
    const lower: string = query.trim().toLowerCase();
    const list: string[] = ReadingHistoryStore.loadSearchHistory(owner);
    const next: string[] = [];
    for (let i = 0; i < list.length; i++) {
      if (list[i].toLowerCase() !== lower) {
        next.push(list[i]);
      }
    }
    PreferenceBackend.putSyncAndFlush(ReadingHistoryStore.searchHistoryKey(owner), JSON.stringify(next));
    return next;
  }

  static clearSearchHistory(owner: string): void {
    PreferenceBackend.deleteSyncAndFlush(ReadingHistoryStore.searchHistoryKey(owner));
  }
}
