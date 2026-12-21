import { asArray, asRecord, readBool, readNum, readStr } from '../model/LinuxDoModels';
import { HarmonyRustSync, LindoCoreSyncDispatcher } from '../network/LindoCoreSyncDispatcher';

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

  equals(other: PinnedTopicEntry): boolean {
    if (
      this.topicId !== other.topicId ||
      this.title !== other.title ||
      this.categoryName !== other.categoryName ||
      this.pinnedAtMs !== other.pinnedAtMs ||
      this.categoryColorHex !== other.categoryColorHex ||
      this.categoryRestricted !== other.categoryRestricted ||
      this.authorUsername !== other.authorUsername ||
      this.authorAvatarTemplate !== other.authorAvatarTemplate ||
      this.tags.length !== other.tags.length
    ) {
      return false;
    }
    for (let i = 0; i < this.tags.length; i++) {
      if (this.tags[i] !== other.tags[i]) {
        return false;
      }
    }
    return true;
  }

  toJsonObject(): Record<string, Object> {
    const rec: Record<string, Object> = {
      'topicId': this.topicId,
      'title': this.title,
      'categoryName': this.categoryName,
      'pinnedAtMs': this.pinnedAtMs,
      'categoryColorHex': this.categoryColorHex,
      'categoryRestricted': this.categoryRestricted,
      'tags': this.tags.slice(),
      'authorUsername': this.authorUsername,
      'authorAvatarTemplate': this.authorAvatarTemplate
    };
    return rec;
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

/**
 * 账号隔离的本地固定帖子存储（1:1 对齐 Android `PinnedTopicsStore.kt`，零网络请求）：
 * - 最多保存 20 条（`MAX_ITEMS = 20`），按 `topicId` 去重；
 * - 支持 `toggle` / `pin` / `updateMetadataIfPinned` / `unpin` / `move` / `restore` / `clear`；
 * - 通过 `onPersist` 与 `onChanged` 驱动持久化与 ArkUI 实时响应式更新。
 */
export class PinnedTopicsStore {
  static readonly MAX_ITEMS: number = 20;
  private static readonly MAX_TITLE_LENGTH: number = 160;
  private static readonly MAX_CATEGORY_LENGTH: number = 48;
  private static readonly MAX_COLOR_HEX_LENGTH: number = 16;
  private static readonly MAX_TAG_LENGTH: number = 36;
  private static readonly MAX_TAGS_PER_TOPIC: number = 5;
  private static readonly MAX_USERNAME_LENGTH: number = 64;
  private static readonly MAX_AVATAR_TEMPLATE_LENGTH: number = 300;
  private static readonly LINUX_DO_TOPIC_URL_RE: RegExp =
    /^(?:https?:\/\/(?:www\.)?linux\.do)?\/t\/(?:[^/?#]+\/)?(\d+)(?:[/?#].*)?$/i;
  private static readonly DIGITS_ONLY_RE: RegExp = /^\d+$/;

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

  private static sanitizeField(raw: string, maxLen: number): string {
    let out: string = '';
    let prevSpace: boolean = true;
    for (let i = 0; i < raw.length; i++) {
      const code: number = raw.charCodeAt(i);
      const ch: string = raw.charAt(i);
      if (code < 0x20 || code === 0x7f) {
        if (!prevSpace && out.length < maxLen) {
          out += ' ';
          prevSpace = true;
        }
        continue;
      }
      if (/\s/.test(ch)) {
        if (!prevSpace && out.length < maxLen) {
          out += ' ';
          prevSpace = true;
        }
      } else {
        if (out.length >= maxLen) {
          break;
        }
        out += ch;
        prevSpace = false;
      }
    }
    return out.trim();
  }

  private static sanitizeTags(raw: string[]): string[] {
    if (raw.length === 0) {
      return [];
    }
    const seen: Set<string> = new Set<string>();
    const out: string[] = [];
    for (let i = 0; i < raw.length; i++) {
      const clean: string = PinnedTopicsStore.sanitizeField(raw[i], PinnedTopicsStore.MAX_TAG_LENGTH);
      if (clean.length === 0) {
        continue;
      }
      const lower: string = clean.toLowerCase();
      if (!seen.has(lower)) {
        seen.add(lower);
        out.push(clean);
        if (out.length >= PinnedTopicsStore.MAX_TAGS_PER_TOPIC) {
          break;
        }
      }
    }
    return out;
  }

  private static normalizeList(raw: PinnedTopicEntry[]): PinnedTopicEntry[] {
    const seen: Set<number> = new Set<number>();
    const result: PinnedTopicEntry[] = [];
    for (let i = 0; i < raw.length; i++) {
      const item: PinnedTopicEntry = raw[i];
      const tid: number = Math.floor(item.topicId);
      if (tid <= 0 || seen.has(tid)) {
        continue;
      }
      seen.add(tid);
      const cleanTitleRaw: string = PinnedTopicsStore.sanitizeField(item.title, PinnedTopicsStore.MAX_TITLE_LENGTH);
      const cleanTitle: string = cleanTitleRaw.length > 0 ? cleanTitleRaw : ('话题 #' + tid.toString());
      const cleanCat: string = PinnedTopicsStore.sanitizeField(item.categoryName, PinnedTopicsStore.MAX_CATEGORY_LENGTH);
      result.push(
        new PinnedTopicEntry(
          tid,
          cleanTitle,
          cleanCat,
          Math.max(0, Math.floor(item.pinnedAtMs)),
          PinnedTopicsStore.sanitizeField(item.categoryColorHex, PinnedTopicsStore.MAX_COLOR_HEX_LENGTH),
          item.categoryRestricted,
          PinnedTopicsStore.sanitizeTags(item.tags),
          PinnedTopicsStore.sanitizeField(item.authorUsername, PinnedTopicsStore.MAX_USERNAME_LENGTH),
          PinnedTopicsStore.sanitizeField(item.authorAvatarTemplate, PinnedTopicsStore.MAX_AVATAR_TEMPLATE_LENGTH)
        )
      );
      if (result.length >= PinnedTopicsStore.MAX_ITEMS) {
        break;
      }
    }
    return result;
  }

  private static encodeList(list: PinnedTopicEntry[]): string {
    if (list.length === 0) {
      return '';
    }
    try {
      const objs: Array<Record<string, Object>> = [];
      for (let i = 0; i < list.length; i++) {
        objs.push(list[i].toJsonObject());
      }
      return JSON.stringify(objs);
    } catch (_err) {
      return '';
    }
  }

  private static applySyncedEntries(res: Record<string, Object> | null): void {
    const rawArr: Object[] = res !== null ? asArray(res['entries']) : [];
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
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const parsed: number | null = HarmonyRustSync.callNullableNum(
        'ug_pinned_parse_topic_id',
        HarmonyRustSync.scopedPrefix() + ',"raw":' + HarmonyRustSync.encodeStr(raw) + '}'
      );
      return parsed !== null && parsed > 0 ? Math.floor(parsed) : 0;
    }
    const trimmed: string = raw.trim();
    if (trimmed.length === 0) {
      return 0;
    }
    if (PinnedTopicsStore.DIGITS_ONLY_RE.test(trimmed)) {
      const parsed: number = Number(trimmed);
      return Number.isSafeInteger(parsed) && parsed > 0 ? parsed : 0;
    }
    const m: RegExpExecArray | null = PinnedTopicsStore.LINUX_DO_TOPIC_URL_RE.exec(trimmed);
    if (m === null) {
      return 0;
    }
    const parsedUrlId: number = Number(m[1] ?? '0');
    return Number.isSafeInteger(parsedUrlId) && parsedUrlId > 0 ? parsedUrlId : 0;
  }

  static isPinned(topicId: number): boolean {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      return HarmonyRustSync.callBool(
        'ug_pinned_is_pinned',
        HarmonyRustSync.scopedPrefix() + ',"topicId":' + HarmonyRustSync.encodeInt(topicId) + '}'
      );
    }
    if (topicId <= 0) {
      return false;
    }
    for (let i = 0; i < PinnedTopicsStore.entriesList.length; i++) {
      if (PinnedTopicsStore.entriesList[i].topicId === topicId) {
        return true;
      }
    }
    return false;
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
    if (LindoCoreSyncDispatcher.hasInvoker()) {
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
      PinnedTopicsStore.applySyncedEntries(res);
      PinnedTopicsStore.persistSafe(readStr(res, 'encoded', ''));
      return readBool(res, 'nowPinned', false);
    }
    const tid: number = Math.floor(topicId);
    if (tid <= 0) {
      return false;
    }
    if (PinnedTopicsStore.isPinned(tid)) {
      const remaining: PinnedTopicEntry[] = [];
      for (let i = 0; i < PinnedTopicsStore.entriesList.length; i++) {
        if (PinnedTopicsStore.entriesList[i].topicId !== tid) {
          remaining.push(PinnedTopicsStore.entriesList[i]);
        }
      }
      PinnedTopicsStore.entriesList = remaining;
      const encoded: string = PinnedTopicsStore.encodeList(remaining);
      PinnedTopicsStore.notifyChanged();
      PinnedTopicsStore.persistSafe(encoded);
      return false;
    }
    const cleanTitleRaw: string = PinnedTopicsStore.sanitizeField(title, PinnedTopicsStore.MAX_TITLE_LENGTH);
    const entry: PinnedTopicEntry = new PinnedTopicEntry(
      tid,
      cleanTitleRaw.length > 0 ? cleanTitleRaw : ('话题 #' + tid.toString()),
      PinnedTopicsStore.sanitizeField(categoryName, PinnedTopicsStore.MAX_CATEGORY_LENGTH),
      Math.max(0, Math.floor(nowMs)),
      PinnedTopicsStore.sanitizeField(categoryColorHex, PinnedTopicsStore.MAX_COLOR_HEX_LENGTH),
      categoryRestricted,
      PinnedTopicsStore.sanitizeTags(tags),
      PinnedTopicsStore.sanitizeField(authorUsername, PinnedTopicsStore.MAX_USERNAME_LENGTH),
      PinnedTopicsStore.sanitizeField(authorAvatarTemplate, PinnedTopicsStore.MAX_AVATAR_TEMPLATE_LENGTH)
    );
    const combined: PinnedTopicEntry[] = [entry].concat(PinnedTopicsStore.entriesList);
    const normalized: PinnedTopicEntry[] = PinnedTopicsStore.normalizeList(combined);
    PinnedTopicsStore.entriesList = normalized;
    const encoded: string = PinnedTopicsStore.encodeList(normalized);
    PinnedTopicsStore.notifyChanged();
    PinnedTopicsStore.persistSafe(encoded);
    return true;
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
    if (LindoCoreSyncDispatcher.hasInvoker()) {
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
      PinnedTopicsStore.applySyncedEntries(res);
      const encoded: string | null = HarmonyRustSync.readOptStr(res, 'encoded');
      if (encoded === null) {
        return false;
      }
      PinnedTopicsStore.persistSafe(encoded);
      return true;
    }
    const tid: number = Math.floor(topicId);
    if (tid <= 0) {
      return false;
    }
    let existing: PinnedTopicEntry | null = null;
    const others: PinnedTopicEntry[] = [];
    for (let i = 0; i < PinnedTopicsStore.entriesList.length; i++) {
      if (PinnedTopicsStore.entriesList[i].topicId === tid) {
        if (existing === null) {
          existing = PinnedTopicsStore.entriesList[i];
        }
      } else {
        others.push(PinnedTopicsStore.entriesList[i]);
      }
    }
    const sTitle: string = PinnedTopicsStore.sanitizeField(title, PinnedTopicsStore.MAX_TITLE_LENGTH);
    const resolvedTitle: string = sTitle.length > 0
      ? sTitle
      : (existing !== null && existing.title.length > 0 ? existing.title : ('话题 #' + tid.toString()));
    const sCat: string = PinnedTopicsStore.sanitizeField(categoryName, PinnedTopicsStore.MAX_CATEGORY_LENGTH);
    const resolvedCat: string = sCat.length > 0 ? sCat : (existing !== null ? existing.categoryName : '');
    const sColor: string = PinnedTopicsStore.sanitizeField(categoryColorHex, PinnedTopicsStore.MAX_COLOR_HEX_LENGTH);
    const resolvedColor: string = sColor.length > 0 ? sColor : (existing !== null ? existing.categoryColorHex : '');
    const sTags: string[] = PinnedTopicsStore.sanitizeTags(tags);
    const resolvedTags: string[] = sTags.length > 0 ? sTags : (existing !== null ? existing.tags : []);
    const sAuthor: string = PinnedTopicsStore.sanitizeField(authorUsername, PinnedTopicsStore.MAX_USERNAME_LENGTH);
    const resolvedAuthor: string = sAuthor.length > 0 ? sAuthor : (existing !== null ? existing.authorUsername : '');
    const sAvatar: string = PinnedTopicsStore.sanitizeField(authorAvatarTemplate, PinnedTopicsStore.MAX_AVATAR_TEMPLATE_LENGTH);
    const sameAuthor: boolean = existing !== null &&
      existing.authorUsername.toLowerCase() === resolvedAuthor.toLowerCase();
    const resolvedAvatar: string = sAuthor.length > 0 && sAvatar.length > 0 ? sAvatar :
      (existing !== null && sameAuthor ? existing.authorAvatarTemplate : '');
    const resolvedPinnedAt: number = existing !== null && existing.pinnedAtMs > 0
      ? existing.pinnedAtMs
      : Math.max(0, Math.floor(nowMs));

    const entry: PinnedTopicEntry = new PinnedTopicEntry(
      tid,
      resolvedTitle,
      resolvedCat,
      resolvedPinnedAt,
      resolvedColor,
      categoryRestricted || (existing !== null && existing.categoryRestricted),
      resolvedTags,
      resolvedAuthor,
      resolvedAvatar
    );
    const normalized: PinnedTopicEntry[] = PinnedTopicsStore.normalizeList([entry].concat(others));
    PinnedTopicsStore.entriesList = normalized;
    const encoded: string = PinnedTopicsStore.encodeList(normalized);
    PinnedTopicsStore.notifyChanged();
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
    if (LindoCoreSyncDispatcher.hasInvoker()) {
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
    const tid: number = Math.floor(topicId);
    if (tid <= 0) {
      return false;
    }
    const cleanTitle: string = PinnedTopicsStore.sanitizeField(title, PinnedTopicsStore.MAX_TITLE_LENGTH);
    const cleanCategory: string = PinnedTopicsStore.sanitizeField(categoryName, PinnedTopicsStore.MAX_CATEGORY_LENGTH);
    const cleanColor: string = PinnedTopicsStore.sanitizeField(categoryColorHex, PinnedTopicsStore.MAX_COLOR_HEX_LENGTH);
    const cleanTags: string[] = PinnedTopicsStore.sanitizeTags(tags);
    const cleanAuthor: string = PinnedTopicsStore.sanitizeField(authorUsername, PinnedTopicsStore.MAX_USERNAME_LENGTH);
    const cleanAvatar: string = PinnedTopicsStore.sanitizeField(authorAvatarTemplate, PinnedTopicsStore.MAX_AVATAR_TEMPLATE_LENGTH);
    if (
      cleanTitle.length === 0 &&
      cleanCategory.length === 0 &&
      cleanColor.length === 0 &&
      !categoryRestricted &&
      cleanTags.length === 0 &&
      cleanAuthor.length === 0 &&
      cleanAvatar.length === 0
    ) {
      return false;
    }
    let idx: number = -1;
    for (let i = 0; i < PinnedTopicsStore.entriesList.length; i++) {
      if (PinnedTopicsStore.entriesList[i].topicId === tid) {
        idx = i;
        break;
      }
    }
    if (idx < 0) {
      return false;
    }
    const existing: PinnedTopicEntry = PinnedTopicsStore.entriesList[idx];
    const nextAuthor: string = cleanAuthor.length > 0 ? cleanAuthor : existing.authorUsername;
    const sameAuthor: boolean = nextAuthor.toLowerCase() === existing.authorUsername.toLowerCase();
    const nextAvatar: string = cleanAuthor.length > 0 && cleanAvatar.length > 0 ? cleanAvatar :
      (sameAuthor ? existing.authorAvatarTemplate : '');
    const nextEntry: PinnedTopicEntry = new PinnedTopicEntry(
      tid,
      cleanTitle.length > 0 ? cleanTitle : existing.title,
      cleanCategory.length > 0 ? cleanCategory : existing.categoryName,
      existing.pinnedAtMs,
      cleanColor.length > 0 ? cleanColor : existing.categoryColorHex,
      categoryRestricted || existing.categoryRestricted,
      cleanTags.length > 0 ? cleanTags : existing.tags,
      nextAuthor,
      nextAvatar
    );
    if (nextEntry.equals(existing)) {
      return false;
    }
    const nextList: PinnedTopicEntry[] = PinnedTopicsStore.entriesList.slice();
    nextList[idx] = nextEntry;
    PinnedTopicsStore.entriesList = nextList;
    const encoded: string = PinnedTopicsStore.encodeList(nextList);
    PinnedTopicsStore.notifyChanged();
    PinnedTopicsStore.persistSafe(encoded);
    return true;
  }

  static unpin(topicId: number): boolean {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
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
    const tid: number = Math.floor(topicId);
    if (tid <= 0 || !PinnedTopicsStore.isPinned(tid)) {
      return false;
    }
    const updated: PinnedTopicEntry[] = [];
    for (let i = 0; i < PinnedTopicsStore.entriesList.length; i++) {
      if (PinnedTopicsStore.entriesList[i].topicId !== tid) {
        updated.push(PinnedTopicsStore.entriesList[i]);
      }
    }
    PinnedTopicsStore.entriesList = updated;
    const encoded: string = PinnedTopicsStore.encodeList(updated);
    PinnedTopicsStore.notifyChanged();
    PinnedTopicsStore.persistSafe(encoded);
    return true;
  }

  static move(topicId: number, moveUp: boolean): boolean {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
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
    const tid: number = Math.floor(topicId);
    if (tid <= 0) {
      return false;
    }
    let index: number = -1;
    for (let i = 0; i < PinnedTopicsStore.entriesList.length; i++) {
      if (PinnedTopicsStore.entriesList[i].topicId === tid) {
        index = i;
        break;
      }
    }
    if (index < 0) {
      return false;
    }
    const targetIndex: number = moveUp ? (index - 1) : (index + 1);
    if (targetIndex < 0 || targetIndex >= PinnedTopicsStore.entriesList.length) {
      return false;
    }
    const mutable: PinnedTopicEntry[] = PinnedTopicsStore.entriesList.slice();
    const moved: PinnedTopicEntry = mutable.splice(index, 1)[0];
    mutable.splice(targetIndex, 0, moved);
    PinnedTopicsStore.entriesList = mutable;
    const encoded: string = PinnedTopicsStore.encodeList(mutable);
    PinnedTopicsStore.notifyChanged();
    PinnedTopicsStore.persistSafe(encoded);
    return true;
  }

  static exportEncoded(): string {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      return HarmonyRustSync.callStr(
        'ug_pinned_export',
        HarmonyRustSync.scopedPrefix() + '}'
      );
    }
    return PinnedTopicsStore.encodeList(PinnedTopicsStore.entriesList);
  }

  static restore(encoded: string): void {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const res: Record<string, Object> | null = HarmonyRustSync.callObj(
        'ug_pinned_restore',
        HarmonyRustSync.scopedPrefix() + ',"encoded":' + HarmonyRustSync.encodeStr(encoded) + '}'
      );
      PinnedTopicsStore.applySyncedEntries(res);
      return;
    }
    const raw: string = encoded.trim();
    if (raw.length === 0) {
      PinnedTopicsStore.entriesList = [];
      PinnedTopicsStore.notifyChanged();
      return;
    }
    try {
      const arr: Object[] = asArray(JSON.parse(raw) as Object);
      const parsed: PinnedTopicEntry[] = [];
      for (let i = 0; i < arr.length; i++) {
        const entry: PinnedTopicEntry | null = PinnedTopicEntry.fromJsonRecord(asRecord(arr[i]));
        if (entry !== null) {
          parsed.push(entry);
        }
      }
      PinnedTopicsStore.entriesList = PinnedTopicsStore.normalizeList(parsed);
    } catch (_err) {
      PinnedTopicsStore.entriesList = [];
    }
    PinnedTopicsStore.notifyChanged();
  }

  static clear(persist: boolean = true): void {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const res: Record<string, Object> | null = HarmonyRustSync.callObj(
        'ug_pinned_clear',
        HarmonyRustSync.scopedPrefix() + ',"persist":' + (persist ? 'true' : 'false') + '}'
      );
      PinnedTopicsStore.entriesList = [];
      PinnedTopicsStore.notifyChanged();
      if (readBool(res, 'shouldPersist', false)) {
        PinnedTopicsStore.persistSafe('');
      }
      return;
    }
    const hadData: boolean = PinnedTopicsStore.entriesList.length > 0;
    PinnedTopicsStore.entriesList = [];
    PinnedTopicsStore.notifyChanged();
    if (persist && hadData) {
      PinnedTopicsStore.persistSafe('');
    }
  }

  static resetForTest(): void {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      HarmonyRustSync.callObj(
        'ug_pinned_clear',
        HarmonyRustSync.scopedPrefix() + ',"persist":false}'
      );
    }
    PinnedTopicsStore.entriesList = [];
    PinnedTopicsStore.onPersist = null;
    PinnedTopicsStore.onChanged = null;
  }
}
