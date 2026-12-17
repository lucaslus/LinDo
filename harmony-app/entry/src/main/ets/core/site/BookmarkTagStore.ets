/**
 * 书签 `#标签` + 备注解析序列化与按账号隔离的最近标签历史池。
 * 对齐 Android `BookmarkEditorDialog.kt`（v1.1.64-beta.2）。
 */

export const MAX_BOOKMARK_NAME_LENGTH: number = 100;
export const MAX_BOOKMARK_TAGS: number = 8;
export const MAX_SINGLE_TAG_LENGTH: number = 24;
export const MAX_TAG_HISTORY_PER_OWNER: number = 40;

const LEADING_BOOKMARK_TAG_RE: RegExp = /^#([^\s#,，]{1,24})(?:\s+|$)/;

export class ParsedBookmarkName {
  tags: string[];
  note: string;

  constructor(tags: string[] = [], note: string = '') {
    this.tags = tags;
    this.note = note;
  }
}

export function normalizeBookmarkTag(raw: string): string {
  return raw
    .trim()
    .replace(/^[#＃]+/, '')
    .replace(/[\s#,，]+/g, '')
    .slice(0, MAX_SINGLE_TAG_LENGTH);
}

export function splitBookmarkTagTokens(raw: string): string[] {
  if (raw.trim().length === 0) {
    return [];
  }
  const parts: string[] = raw.split(/[\s,，]+/);
  const out: string[] = [];
  for (let i = 0; i < parts.length; i++) {
    const clean: string = normalizeBookmarkTag(parts[i]);
    if (clean.length > 0) {
      out.push(clean);
    }
  }
  return out;
}

export function parseBookmarkName(raw: string): ParsedBookmarkName {
  let rest: string = raw.trim();
  if (rest.length === 0) {
    return new ParsedBookmarkName([], '');
  }
  const tags: string[] = [];
  const seenLower: Set<string> = new Set<string>();
  while (rest.startsWith('#') && tags.length < MAX_BOOKMARK_TAGS) {
    const match: RegExpExecArray | null = LEADING_BOOKMARK_TAG_RE.exec(rest);
    if (match === null) {
      break;
    }
    const tag: string = normalizeBookmarkTag(match[1] ?? '');
    const lower: string = tag.toLowerCase();
    if (tag.length > 0 && !seenLower.has(lower)) {
      seenLower.add(lower);
      tags.push(tag);
    }
    rest = rest.slice(match[0].length).trimStart();
  }
  if (rest.startsWith('· #')) {
    rest = rest.slice('· '.length);
  }
  return new ParsedBookmarkName(tags, rest.trim());
}

export function serializeBookmarkName(tags: string[], note: string): string {
  const uniqueTags: string[] = [];
  const seenLower: Set<string> = new Set<string>();
  for (let i = 0; i < tags.length; i++) {
    const tag: string = normalizeBookmarkTag(tags[i]);
    const lower: string = tag.toLowerCase();
    if (tag.length > 0 && !seenLower.has(lower)) {
      seenLower.add(lower);
      uniqueTags.push(tag);
      if (uniqueTags.length >= MAX_BOOKMARK_TAGS) {
        break;
      }
    }
  }
  let cleanNote: string = note.trim().replace(/\s+/g, ' ');
  if (cleanNote.startsWith('#')) {
    cleanNote = '· ' + cleanNote;
  }
  const prefixedTags: string[] = [];
  for (let i = 0; i < uniqueTags.length; i++) {
    prefixedTags.push('#' + uniqueTags[i]);
  }
  const prefix: string = prefixedTags.join(' ');
  let combined: string = '';
  if (prefix.length > 0 && cleanNote.length > 0) {
    combined = prefix + ' ' + cleanNote;
  } else if (prefix.length > 0) {
    combined = prefix;
  } else {
    combined = cleanNote;
  }
  if (combined.length <= MAX_BOOKMARK_NAME_LENGTH) {
    return combined;
  }
  return combined.slice(0, MAX_BOOKMARK_NAME_LENGTH).trimEnd();
}

export class BookmarkTagHistoryStore {
  private static cacheByOwner: Map<string, string[]> = new Map<string, string[]>();
  static read: ((ownerKey: string) => string) | null = null;
  static write: ((ownerKey: string, jsonStr: string) => void) | null = null;

  private static resolveOwnerKey(owner: string): string {
    const clean: string = owner.trim().toLowerCase();
    return clean.length > 0 ? clean : 'default';
  }

  private static mergeDistinct(items: string[]): string[] {
    const out: string[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < items.length; i++) {
      const tag: string = normalizeBookmarkTag(items[i]);
      const lower: string = tag.toLowerCase();
      if (tag.length > 0 && !seen.has(lower)) {
        seen.add(lower);
        out.push(tag);
        if (out.length >= MAX_TAG_HISTORY_PER_OWNER) {
          break;
        }
      }
    }
    return out;
  }

  static load(owner: string): string[] {
    const key: string = BookmarkTagHistoryStore.resolveOwnerKey(owner);
    const cached: string[] | undefined = BookmarkTagHistoryStore.cacheByOwner.get(key);
    if (cached !== undefined) {
      return cached.slice();
    }
    const persisted: string[] = [];
    const reader: ((ownerKey: string) => string) | null = BookmarkTagHistoryStore.read;
    if (reader !== null) {
      try {
        const raw: string = reader(key).trim();
        if (raw.length > 0) {
          const parsed: Object = JSON.parse(raw) as Object;
          if (Array.isArray(parsed)) {
            const arr: Object[] = parsed as Object[];
            for (let i = 0; i < arr.length; i++) {
              if (typeof arr[i] === 'string') {
                persisted.push(arr[i] as string);
              }
            }
          }
        }
      } catch (_err) {
        // ignore malformed cache
      }
    }
    const cleaned: string[] = BookmarkTagHistoryStore.mergeDistinct(persisted);
    BookmarkTagHistoryStore.cacheByOwner.set(key, cleaned);
    return cleaned.slice();
  }

  private static saveList(owner: string, next: string[]): string[] {
    const key: string = BookmarkTagHistoryStore.resolveOwnerKey(owner);
    const cleaned: string[] = BookmarkTagHistoryStore.mergeDistinct(next);
    BookmarkTagHistoryStore.cacheByOwner.set(key, cleaned);
    const writer: ((ownerKey: string, jsonStr: string) => void) | null = BookmarkTagHistoryStore.write;
    if (writer !== null) {
      try {
        writer(key, JSON.stringify(cleaned));
      } catch (_err) {
        // ignore persistence error
      }
    }
    return cleaned.slice();
  }

  static recordTags(owner: string, tags: string[]): string[] {
    if (tags.length === 0) {
      return BookmarkTagHistoryStore.load(owner);
    }
    const existing: string[] = BookmarkTagHistoryStore.load(owner);
    const merged: string[] = tags.concat(existing);
    return BookmarkTagHistoryStore.saveList(owner, merged);
  }

  static ingestBookmarkNames(owner: string, names: string[]): string[] {
    const extracted: string[] = [];
    for (let i = 0; i < names.length; i++) {
      const rawName: string = names[i].trim();
      if (rawName.length === 0) {
        continue;
      }
      const parsed: ParsedBookmarkName = parseBookmarkName(rawName);
      for (let j = 0; j < parsed.tags.length; j++) {
        extracted.push(parsed.tags[j]);
      }
    }
    if (extracted.length === 0) {
      return BookmarkTagHistoryStore.load(owner);
    }
    const existing: string[] = BookmarkTagHistoryStore.load(owner);
    return BookmarkTagHistoryStore.saveList(owner, existing.concat(extracted));
  }

  static suggestTags(
    owner: string,
    extractedNames: string[] = [],
    selectedTags: string[] = [],
    query: string = '',
    limit: number = 10
  ): string[] {
    const selectedLower: Set<string> = new Set<string>();
    for (let i = 0; i < selectedTags.length; i++) {
      const cleanSel: string = normalizeBookmarkTag(selectedTags[i]).toLowerCase();
      if (cleanSel.length > 0) {
        selectedLower.add(cleanSel);
      }
    }
    const q: string = normalizeBookmarkTag(query).toLowerCase();
    const maxOut: number = Math.max(1, Math.floor(limit));
    const out: string[] = [];
    const seen: Set<string> = new Set<string>();

    const offer = (raw: string): void => {
      if (out.length >= maxOut) {
        return;
      }
      const tag: string = normalizeBookmarkTag(raw);
      if (tag.length === 0) {
        return;
      }
      const lower: string = tag.toLowerCase();
      if (selectedLower.has(lower) || seen.has(lower)) {
        return;
      }
      if (q.length > 0 && !lower.includes(q)) {
        return;
      }
      seen.add(lower);
      out.push(tag);
    };

    const history: string[] = BookmarkTagHistoryStore.load(owner);
    for (let i = 0; i < history.length; i++) {
      offer(history[i]);
    }
    for (let i = 0; i < extractedNames.length; i++) {
      const rawName: string = extractedNames[i].trim();
      if (rawName.length === 0) {
        continue;
      }
      const parsed: ParsedBookmarkName = parseBookmarkName(rawName);
      for (let j = 0; j < parsed.tags.length; j++) {
        offer(parsed.tags[j]);
      }
    }
    return out;
  }

  static clearMemoryForTest(): void {
    BookmarkTagHistoryStore.cacheByOwner.clear();
  }
}
