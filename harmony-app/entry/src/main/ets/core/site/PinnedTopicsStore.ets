// @contract
// Owned state:    entriesList (UI projection synchronized from Rust lindo-core pinned-topic store)
// Inputs/Events:  toggle, pin, updateMetadataIfPinned, unpin, move, restore, clear
// Forbidden:      duplicating Rust pinned-topic sanitization/dedup/LRU logic in ArkTS
// Log tag:        [harmony.pinned_topics]
// Targeted test:  node scripts/test-harmony-regressions.cjs

import { asArray, asRecord, readBool, readNum, readStr } from '../model/LinuxDoModels';
import { HarmonyRustSync } from '../network/LindoCoreSyncDispatcher';

export class PinnedTopicEntry {
  topicId: number;
  title: string;
  categoryName: string;
  pinnedAtMs: number;
  categoryColorHex: string;
  categoryRestricted: boolean;
  tags: string[];
  authorUsername: string;
  authorAvatarTemplate: string;

  constructor(
    topicId: number,
    title: string,
    categoryName: string = '',
    pinnedAtMs: number = 0,
    categoryColorHex: string = '',
    categoryRestricted: boolean = false,
    tags: string[] = [],
    authorUsername: string = '',
    authorAvatarTemplate: string = ''
  ) {
    this.topicId = topicId;
    this.title = title;
    this.categoryName = categoryName;
    this.pinnedAtMs = pinnedAtMs;
    this.categoryColorHex = categoryColorHex;
    this.categoryRestricted = categoryRestricted;
    this.tags = tags.slice();
    this.authorUsername = authorUsername;
    this.authorAvatarTemplate = authorAvatarTemplate;
  }

  static fromJsonRecord(rec: Record<string, Object> | null): PinnedTopicEntry | null {
    if (rec === null) {
      return null;
    }
    const topicId: number = Math.floor(readNum(rec, 'topicId', 0));
    if (topicId <= 0) {
      return null;
    }
    const rawTagsArr: Object[] = asArray(rec['tags']);
    const tags: string[] = [];
    for (let i = 0; i < rawTagsArr.length; i++) {
      if (typeof rawTagsArr[i] === 'string') {
        tags.push(rawTagsArr[i] as string);
      }
    }
    return new PinnedTopicEntry(
      topicId,
      readStr(rec, 'title', ''),
      readStr(rec, 'categoryName', ''),
      Math.max(0, Math.floor(readNum(rec, 'pinnedAtMs', 0))),
      readStr(rec, 'categoryColorHex', ''),
      readBool(rec, 'categoryRestricted', false),
      tags,
      readStr(rec, 'authorUsername', ''),
      readStr(rec, 'authorAvatarTemplate', '')
    );
  }
}

export class PinnedTopicsStore {
  static readonly MAX_ITEMS: number = 20;

  private static entriesList: PinnedTopicEntry[] = [];
  static onPersist: ((encoded: string) => void) | null = null;
  static onChanged: ((entries: PinnedTopicEntry[]) => void) | null = null;

  static getEntries(): PinnedTopicEntry[] {
    return PinnedTopicsStore.entriesList.slice();
  }

  private static notifyChanged(): void {
    const cb: ((entries: PinnedTopicEntry[]) => void) | null = PinnedTopicsStore.onChanged;
    if (cb !== null) {
      try {
        cb(PinnedTopicsStore.entriesList.slice());
      } catch (_err) {
        // isolate subscriber errors
      }
    }
  }

  private static persistSafe(encoded: string): void {
    const cb: ((encoded: string) => void) | null = PinnedTopicsStore.onPersist;
    if (cb !== null) {
      try {
        cb(encoded);
      } catch (_err) {
        // isolate persistence errors
      }
    }
  }

  private static applySyncedEntries(res: Record<string, Object> | null): void {
    if (res === null) {
      return;
    }
    const rawArr: Object[] = asArray(res['entries']);
    const parsed: PinnedTopicEntry[] = [];
    for (let i = 0; i < rawArr.length; i++) {
      const entry: PinnedTopicEntry | null = PinnedTopicEntry.fromJsonRecord(asRecord(rawArr[i]));
      if (entry !== null) {
        parsed.push(entry);
      }
    }
    PinnedTopicsStore.entriesList = parsed;
    PinnedTopicsStore.notifyChanged();
  }

  static parseTopicIdFromInput(raw: string): number {
    const parsed: number | null = HarmonyRustSync.callNullableNum(
      'ug_pinned_parse_topic_id',
      HarmonyRustSync.scopedPrefix() + ',"raw":' + HarmonyRustSync.encodeStr(raw) + '}'
    );
    return parsed !== null && parsed > 0 ? Math.floor(parsed) : 0;
  }

  static isPinned(topicId: number): boolean {
    if (topicId <= 0) {
      return false;
    }
    return HarmonyRustSync.callBool(
      'ug_pinned_is_pinned',
      HarmonyRustSync.scopedPrefix() + ',"topicId":' + HarmonyRustSync.encodeInt(topicId) + '}'
    );
  }

  static toggle(
    topicId: number,
    title: string,
    categoryName: string = '',
    nowMs: number = Date.now(),
    categoryColorHex: string = '',
    categoryRestricted: boolean = false,
    tags: string[] = [],
    authorUsername: string = '',
    authorAvatarTemplate: string = ''
  ): boolean {
    const tidInt: number = Math.floor(topicId);
    if (tidInt <= 0) {
      return false;
    }
    const res: Record<string, Object> | null = HarmonyRustSync.callObj(
      'ug_pinned_toggle',
      HarmonyRustSync.scopedPrefix() +
        ',"topicId":' + tidInt.toString() +
        ',"title":' + HarmonyRustSync.encodeStr(title) +
        ',"categoryName":' + HarmonyRustSync.encodeStr(categoryName) +
        ',"nowMs":' + HarmonyRustSync.encodeInt(Math.max(0, nowMs)) +
        ',"categoryColorHex":' + HarmonyRustSync.encodeStr(categoryColorHex) +
        ',"categoryRestricted":' + (categoryRestricted ? 'true' : 'false') +
        ',"tags":' + HarmonyRustSync.encodeStrArr(tags) +
        ',"authorUsername":' + HarmonyRustSync.encodeStr(authorUsername) +
        ',"authorAvatarTemplate":' + HarmonyRustSync.encodeStr(authorAvatarTemplate) +
        ',"opVerified":false}'
    );
    if (res === null) {
      return false;
    }
    PinnedTopicsStore.applySyncedEntries(res);
    PinnedTopicsStore.persistSafe(readStr(res, 'encoded', ''));
    return readBool(res, 'nowPinned', false);
  }

  static pin(
    topicId: number,
    title: string,
    categoryName: string = '',
    nowMs: number = Date.now(),
    categoryColorHex: string = '',
    categoryRestricted: boolean = false,
    tags: string[] = [],
    authorUsername: string = '',
    authorAvatarTemplate: string = ''
  ): boolean {
    const tidInt: number = Math.floor(topicId);
    if (tidInt <= 0) {
      return false;
    }
    const res: Record<string, Object> | null = HarmonyRustSync.callObj(
      'ug_pinned_pin',
      HarmonyRustSync.scopedPrefix() +
        ',"topicId":' + tidInt.toString() +
        ',"title":' + HarmonyRustSync.encodeStr(title) +
        ',"categoryName":' + HarmonyRustSync.encodeStr(categoryName) +
        ',"nowMs":' + HarmonyRustSync.encodeInt(Math.max(0, nowMs)) +
        ',"categoryColorHex":' + HarmonyRustSync.encodeStr(categoryColorHex) +
        ',"categoryRestricted":' + (categoryRestricted ? 'true' : 'false') +
        ',"tags":' + HarmonyRustSync.encodeStrArr(tags) +
        ',"authorUsername":' + HarmonyRustSync.encodeStr(authorUsername) +
        ',"authorAvatarTemplate":' + HarmonyRustSync.encodeStr(authorAvatarTemplate) +
        ',"opVerified":false}'
    );
    if (res === null) {
      return false;
    }
    PinnedTopicsStore.applySyncedEntries(res);
    const encoded: string | null = HarmonyRustSync.readOptStr(res, 'encoded');
    if (encoded === null) {
      return false;
    }
    PinnedTopicsStore.persistSafe(encoded);
    return true;
  }

  static updateMetadataIfPinned(
    topicId: number,
    title: string,
    categoryName: string = '',
    categoryColorHex: string = '',
    categoryRestricted: boolean = false,
    tags: string[] = [],
    authorUsername: string = '',
    authorAvatarTemplate: string = ''
  ): boolean {
    const tidInt: number = Math.floor(topicId);
    if (tidInt <= 0) {
      return false;
    }
    const res: Record<string, Object> | null = HarmonyRustSync.callObj(
      'ug_pinned_update_meta',
      HarmonyRustSync.scopedPrefix() +
        ',"topicId":' + tidInt.toString() +
        ',"title":' + HarmonyRustSync.encodeStr(title) +
        ',"categoryName":' + HarmonyRustSync.encodeStr(categoryName) +
        ',"categoryColorHex":' + HarmonyRustSync.encodeStr(categoryColorHex) +
        ',"categoryRestricted":' + (categoryRestricted ? 'true' : 'false') +
        ',"tags":' + HarmonyRustSync.encodeStrArr(tags) +
        ',"authorUsername":' + HarmonyRustSync.encodeStr(authorUsername) +
        ',"authorAvatarTemplate":' + HarmonyRustSync.encodeStr(authorAvatarTemplate) +
        ',"opVerified":false}'
    );
    if (!readBool(res, 'updated', false)) {
      return false;
    }
    PinnedTopicsStore.applySyncedEntries(res);
    PinnedTopicsStore.persistSafe(readStr(res, 'encoded', ''));
    return true;
  }

  static unpin(topicId: number): boolean {
    const tidInt: number = Math.floor(topicId);
    if (tidInt <= 0) {
      return false;
    }
    const res: Record<string, Object> | null = HarmonyRustSync.callObj(
      'ug_pinned_unpin',
      HarmonyRustSync.scopedPrefix() + ',"topicId":' + tidInt.toString() + '}'
    );
    if (!readBool(res, 'removed', false)) {
      return false;
    }
    PinnedTopicsStore.applySyncedEntries(res);
    PinnedTopicsStore.persistSafe(readStr(res, 'encoded', ''));
    return true;
  }

  static move(topicId: number, moveUp: boolean): boolean {
    const tidInt: number = Math.floor(topicId);
    if (tidInt <= 0) {
      return false;
    }
    const res: Record<string, Object> | null = HarmonyRustSync.callObj(
      'ug_pinned_move',
      HarmonyRustSync.scopedPrefix() +
        ',"topicId":' + tidInt.toString() +
        ',"moveUp":' + (moveUp ? 'true' : 'false') + '}'
    );
    if (!readBool(res, 'moved', false)) {
      return false;
    }
    PinnedTopicsStore.applySyncedEntries(res);
    PinnedTopicsStore.persistSafe(readStr(res, 'encoded', ''));
    return true;
  }

  static exportEncoded(): string {
    return HarmonyRustSync.callStr(
      'ug_pinned_export',
      HarmonyRustSync.scopedPrefix() + '}'
    );
  }

  static restore(encoded: string): void {
    const res: Record<string, Object> | null = HarmonyRustSync.callObj(
      'ug_pinned_restore',
      HarmonyRustSync.scopedPrefix() + ',"encoded":' + HarmonyRustSync.encodeStr(encoded) + '}'
    );
    if (res === null) {
      PinnedTopicsStore.entriesList = [];
      PinnedTopicsStore.notifyChanged();
      return;
    }
    PinnedTopicsStore.applySyncedEntries(res);
  }

  static clear(persist: boolean = true): void {
    const res: Record<string, Object> | null = HarmonyRustSync.callObj(
      'ug_pinned_clear',
      HarmonyRustSync.scopedPrefix() + ',"persist":' + (persist ? 'true' : 'false') + '}'
    );
    PinnedTopicsStore.entriesList = [];
    PinnedTopicsStore.notifyChanged();
    if (readBool(res, 'shouldPersist', false)) {
      PinnedTopicsStore.persistSafe('');
    }
  }

  static resetForTest(): void {
    HarmonyRustSync.callObj(
      'ug_pinned_clear',
      HarmonyRustSync.scopedPrefix() + ',"persist":false}'
    );
    PinnedTopicsStore.entriesList = [];
    PinnedTopicsStore.onPersist = null;
    PinnedTopicsStore.onChanged = null;
  }
}
