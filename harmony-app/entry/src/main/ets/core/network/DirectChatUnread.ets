import { asArray, asRecord, readBool, readNum, readStr } from '../model/LinuxDoModels';
import { HarmonyRustSync } from './LindoCoreSyncDispatcher';

const CHAT_IMAGE_EXTENSIONS: Set<string> = new Set<string>([
  'png', 'jpg', 'jpeg', 'webp', 'gif', 'avif'
]);

// Only load files from the forum upload namespace. Message text is never an image source.
const CHAT_UPLOAD_URL_RE: RegExp =
  /^https:\/\/(?:linux\.do|(?:[a-z0-9-]+\.)*ldstatic\.com)\/(?:uploads|original|optimized|secure-uploads)\/[^\s\\#]+$/;

// Don't turn an untrusted message field into an arbitrary image request.
const CHAT_AVATAR_PATH_RE: RegExp =
  /^(?:(?:https:)?\/\/(?:linux\.do|(?:[a-z0-9-]+\.)*ldstatic\.com))?\/(?:user_avatar\/linux\.do|letter_avatar|letter_avatar_proxy)\/[^\\\s]+$|^https:\/\/avatars\.discourse-cdn\.com\/[^\\\s]+$/;

const CHAT_DATE_TAG_RE: RegExp =
  /\[date=(\d{4}-\d{2}-\d{2})(?:\s+time=(\d{2}:\d{2})(?::\d{2})?)?(?:\s+timezone="([^"]{1,80})")?\]/g;

function readFlexibleString(rec: Record<string, Object> | null, key: string): string {
  if (rec === null) {
    return '';
  }
  const val: Object | undefined = rec[key];
  if (val === undefined || val === null) {
    return '';
  }
  if (typeof val === 'string') {
    return val;
  }
  if (typeof val === 'number' || typeof val === 'boolean') {
    return val.toString();
  }
  return '';
}

function readPositiveInt(rec: Record<string, Object> | null, key: string): number {
  if (rec === null) {
    return 0;
  }
  const n: number = readNum(rec, key, 0);
  if (n > 0 && Number.isFinite(n)) {
    return Math.floor(n);
  }
  const s: string = readFlexibleString(rec, key).trim();
  if (/^\d+$/.test(s)) {
    const parsed: number = Number(s);
    if (parsed > 0 && Number.isFinite(parsed)) {
      return Math.floor(parsed);
    }
  }
  return 0;
}

function readNonNegativeInt(rec: Record<string, Object> | null, key: string, fallback: number = -1): number {
  if (rec === null) {
    return fallback;
  }
  const raw: Object | undefined = rec[key];
  if (typeof raw === 'number' && Number.isFinite(raw) && raw >= 0) {
    return Math.floor(raw);
  }
  if (typeof raw === 'string' && /^\d+$/.test(raw.trim())) {
    const parsed: number = Number(raw.trim());
    if (Number.isFinite(parsed) && parsed >= 0) {
      return Math.floor(parsed);
    }
  }
  return fallback;
}

function extractSafeAvatarTemplate(rec: Record<string, Object> | null): string {
  if (rec === null) {
    return '';
  }
  const tpl: string = readStr(rec, 'avatar_template', '').trim();
  if (tpl.length === 0) {
    return '';
  }
  return CHAT_AVATAR_PATH_RE.test(tpl) ? tpl : '';
}

function extractFileExtensionLower(input: string): string {
  const clean: string = input.split('?')[0].split('#')[0];
  const dotIdx: number = clean.lastIndexOf('.');
  if (dotIdx < 0 || dotIdx >= clean.length - 1) {
    return '';
  }
  return clean.slice(dotIdx + 1).trim().toLowerCase();
}

/**
 * 校验并归一化 Discourse Chat 附件 URL（严格白名单，拦截目录穿越与非上传命名空间）。
 */
export function normalizeChatUploadUrl(rawUrl: string): string {
  const trimmed: string = rawUrl.trim();
  if (trimmed.length === 0) {
    return '';
  }
  let url: string = trimmed;
  if (trimmed.toLowerCase().startsWith('upload://')) {
    let token: string = trimmed.slice('upload://'.length);
    while (token.startsWith('/')) {
      token = token.slice(1);
    }
    if (token.length === 0) {
      return '';
    }
    url = 'https://linux.do/uploads/short-url/' + token;
  } else if (trimmed.startsWith('//')) {
    url = 'https:' + trimmed;
  } else if (trimmed.startsWith('/')) {
    url = 'https://linux.do' + trimmed;
  }
  if (!CHAT_UPLOAD_URL_RE.test(url)) {
    return '';
  }
  const schemeIdx: number = url.indexOf('://');
  if (schemeIdx < 0) {
    return '';
  }
  const afterScheme: string = url.slice(schemeIdx + 3);
  const slashIdx: number = afterScheme.indexOf('/');
  if (slashIdx < 0) {
    return '';
  }
  const pathPart: string = afterScheme.slice(slashIdx).split('?')[0].split('#')[0];
  if (pathPart.includes('\\')) {
    return '';
  }
  const segments: string[] = pathPart.split('/');
  for (let i = 0; i < segments.length; i++) {
    const seg: string = segments[i];
    if (seg === '.' || seg === '..' || seg.toLowerCase() === '%2e' || seg.toLowerCase() === '%2e%2e') {
      return '';
    }
  }
  return url;
}

export class ChatChannel {
  id: number;
  title: string;
  direct: boolean;
  unread: number;
  preview: string;
  date: string;
  muted: boolean;
  lastId: number;
  peer: string;
  avatar: string;
  threadUnread: number;
  cursor: number;
  memberRead: number;

  constructor(
    id: number,
    title: string,
    direct: boolean,
    unread: number,
    preview: string = '',
    date: string = '',
    muted: boolean = false,
    lastId: number = 0,
    peer: string = '',
    avatar: string = '',
    threadUnread: number = 0,
    cursor: number = -1,
    memberRead: number = 0
  ) {
    this.id = id;
    this.title = title;
    this.direct = direct;
    this.unread = unread;
    this.preview = preview;
    this.date = date;
    this.muted = muted;
    this.lastId = lastId;
    this.peer = peer;
    this.avatar = avatar;
    this.threadUnread = threadUnread;
    this.cursor = cursor;
    this.memberRead = memberRead;
  }

  copyWithLatest(nextLastId: number, nextUnread: number, nextPreview: string, nextDate: string): ChatChannel {
    return new ChatChannel(
      this.id,
      this.title,
      this.direct,
      nextUnread,
      nextPreview,
      nextDate,
      this.muted,
      nextLastId,
      this.peer,
      this.avatar,
      this.threadUnread,
      this.cursor,
      this.memberRead
    );
  }
}

export class ChatQuote {
  id: number;
  author: string;
  text: string;

  constructor(id: number, author: string, text: string) {
    this.id = id;
    this.author = author;
    this.text = text;
  }
}

export class ChatAttachment {
  id: number;
  name: string;
  url: string;
  thumbnailUrl: string;
  isImageHint: boolean;

  constructor(
    id: number,
    name: string,
    url: string,
    thumbnailUrl: string = '',
    isImageHint: boolean = false
  ) {
    this.id = id;
    this.name = name;
    this.url = url;
    this.thumbnailUrl = thumbnailUrl;
    this.isImageHint = isImageHint;
  }

  isImage(): boolean {
    if (this.isImageHint) {
      return true;
    }
    const urlExt: string = extractFileExtensionLower(this.url);
    if (urlExt.length > 0 && CHAT_IMAGE_EXTENSIONS.has(urlExt)) {
      return true;
    }
    const nameExt: string = extractFileExtensionLower(this.name);
    return nameExt.length > 0 && CHAT_IMAGE_EXTENSIONS.has(nameExt);
  }

  previewUrl(): string {
    return this.thumbnailUrl.length > 0 ? this.thumbnailUrl : this.url;
  }
}

export function buildChatAttachment(
  id: number,
  filename: string,
  rawUrl: string,
  rawThumbnailUrl: string = '',
  extension: string = '',
  width: number = 0,
  height: number = 0,
  isImageHint: boolean = false
): ChatAttachment | null {
  if (id <= 0) {
    return null;
  }
  const normalizedUrl: string = normalizeChatUploadUrl(rawUrl);
  if (normalizedUrl.length === 0) {
    return null;
  }
  const normalizedThumb: string = rawThumbnailUrl.trim().length > 0
    ? normalizeChatUploadUrl(rawThumbnailUrl)
    : '';
  let cleanExt: string = extension.trim().toLowerCase();
  while (cleanExt.startsWith('.')) {
    cleanExt = cleanExt.slice(1);
  }
  const extIsImage: boolean = cleanExt.length > 0 && CHAT_IMAGE_EXTENSIONS.has(cleanExt);
  const finalImageHint: boolean = isImageHint || extIsImage || (width > 0 && height > 0);
  const cleanName: string = filename.trim().slice(0, 160);
  return new ChatAttachment(
    id,
    cleanName.length > 0 ? cleanName : '附件',
    normalizedUrl,
    normalizedThumb,
    finalImageHint
  );
}

export class ChatMessage {
  id: number;
  author: string;
  text: string;
  date: string;
  avatar: string;
  quote: ChatQuote | null;
  attachments: ChatAttachment[];

  constructor(
    id: number,
    author: string,
    text: string,
    date: string,
    avatar: string = '',
    quote: ChatQuote | null = null,
    attachments: ChatAttachment[] = []
  ) {
    this.id = id;
    this.author = author;
    this.text = text;
    this.date = date;
    this.avatar = avatar;
    this.quote = quote;
    this.attachments = attachments;
  }

  asQuote(): ChatQuote {
    const trimmed: string = this.text.trim().slice(0, 180);
    if (trimmed.length > 0) {
      return new ChatQuote(this.id, this.author, trimmed);
    }
    const firstFile: string = this.attachments.length > 0 ? this.attachments[0].name : '附件';
    return new ChatQuote(this.id, this.author, firstFile);
  }
}

export class ForumChatTemplate {
  id: number;
  title: string;
  content: string;
  tags: string[];
  usages: number;

  constructor(id: number, title: string, content: string, tags: string[] = [], usages: number = 0) {
    this.id = id;
    this.title = title;
    this.content = content;
    this.tags = tags;
    this.usages = usages;
  }
}

export function expandChatTemplate(content: string, vars: Map<string, string>): string {
  if (content.length === 0 || vars.size === 0) {
    return content;
  }
  let out: string = content;
  vars.forEach((val: string, key: string) => {
    const braceToken: string = '{{' + key + '}}';
    const pctToken: string = '%{' + key + '}';
    if (out.includes(braceToken)) {
      out = out.split(braceToken).join(val);
    }
    if (out.includes(pctToken)) {
      out = out.split(pctToken).join(val);
    }
  });
  return out;
}

export class DirectChatSnapshot {
  unread: boolean;
  cursors: Map<string, number>;
  channels: ChatChannel[];

  constructor(unread: boolean, cursors: Map<string, number>, channels: ChatChannel[]) {
    this.unread = unread;
    this.cursors = cursors;
    this.channels = channels;
  }
}

function parseRowAttachments(row: Record<string, Object>): ChatAttachment[] {
  const uploads: Object[] = asArray(row['uploads']);
  if (uploads.length === 0) {
    return [];
  }
  const out: ChatAttachment[] = [];
  const seenIds: Set<number> = new Set<number>();
  for (let i = 0; i < uploads.length; i++) {
    const file: Record<string, Object> | null = asRecord(uploads[i]);
    if (file === null) {
      continue;
    }
    const id: number = readPositiveInt(file, 'id');
    if (id <= 0 || seenIds.has(id)) {
      continue;
    }
    let rawUrl: string = readFlexibleString(file, 'url').trim();
    if (rawUrl.length === 0) {
      rawUrl = readFlexibleString(file, 'short_path').trim();
    }
    if (rawUrl.length === 0) {
      rawUrl = readFlexibleString(file, 'short_url').trim();
    }
    const thumbObj: Record<string, Object> | null = asRecord(file['thumbnail']);
    const thumbUrl: string = readFlexibleString(thumbObj, 'url').trim();
    const ext: string = readFlexibleString(file, 'extension').trim();
    const width: number = readNum(file, 'width', 0);
    const height: number = readNum(file, 'height', 0);
    const filename: string = readFlexibleString(file, 'original_filename');
    const built: ChatAttachment | null = buildChatAttachment(
      id,
      filename,
      rawUrl,
      thumbUrl,
      ext,
      width,
      height,
      false
    );
    if (built !== null) {
      seenIds.add(id);
      out.push(built);
    }
  }
  return out;
}

export function parseSingleChatMessage(row: Record<string, Object> | null, expectedChannelId: number): ChatMessage | null {
  if (row === null) {
    return null;
  }
  const id: number = readPositiveInt(row, 'id');
  if (id <= 0) {
    return null;
  }
  if (readFlexibleString(row, 'deleted_at').trim().length > 0) {
    return null;
  }
  if (row['chat_channel_id'] !== undefined && row['chat_channel_id'] !== null) {
    const rowChannelId: number = readPositiveInt(row, 'chat_channel_id');
    if (rowChannelId !== expectedChannelId) {
      return null;
    }
  }
  const userObj: Record<string, Object> | null = asRecord(row['user']);
  let quote: ChatQuote | null = null;
  const replyObj: Record<string, Object> | null = asRecord(row['in_reply_to']);
  if (replyObj !== null) {
    const targetId: number = readPositiveInt(replyObj, 'id');
    const replyDeleted: boolean = readFlexibleString(replyObj, 'deleted_at').trim().length > 0;
    const replyChannelMismatch: boolean =
      replyObj['chat_channel_id'] !== undefined &&
      replyObj['chat_channel_id'] !== null &&
      readPositiveInt(replyObj, 'chat_channel_id') !== expectedChannelId;
    if (targetId >= 1 && targetId < id && !replyDeleted && !replyChannelMismatch) {
      const origUser: Record<string, Object> | null = asRecord(replyObj['user']);
      const origAuthor: string = readFlexibleString(origUser, 'username').trim();
      const origExcerpt: string = readFlexibleString(replyObj, 'excerpt').trim().slice(0, 180);
      quote = new ChatQuote(
        targetId,
        origAuthor.length > 0 ? origAuthor : '原消息',
        origExcerpt.length > 0 ? origExcerpt : '查看原消息'
      );
    }
  }
  const files: ChatAttachment[] = parseRowAttachments(row);
  const authorRaw: string = readFlexibleString(userObj, 'username').trim();
  const msgRaw: string = readFlexibleString(row, 'message');
  const finalText: string = msgRaw.trim().length > 0
    ? msgRaw
    : (files.length === 0 ? '请在网页版查看附件或卡片' : '');
  const createdAt: string = readFlexibleString(row, 'created_at').trim();
  const avatarTpl: string = extractSafeAvatarTemplate(userObj);
  return new ChatMessage(
    id,
    authorRaw.length > 0 ? authorRaw : '系统',
    finalText,
    createdAt,
    avatarTpl,
    quote,
    files
  );
}

/**
 * 解析 `/chat/api/channels/{id}/messages` 消息列表（去重 + 按 ID 升序排列）。
 */
export function parseChatMessages(root: Record<string, Object> | null, channelId: number): ChatMessage[] | null {
  if (root === null || !Array.isArray(root['messages'])) {
    return null;
  }
  const arr: Object[] = asArray(root['messages']);
  const byId: Map<number, ChatMessage> = new Map<number, ChatMessage>();
  for (let i = 0; i < arr.length; i++) {
    const row: Record<string, Object> | null = asRecord(arr[i]);
    const parsed: ChatMessage | null = parseSingleChatMessage(row, channelId);
    if (parsed !== null && !byId.has(parsed.id)) {
      byId.set(parsed.id, parsed);
    }
  }
  const out: ChatMessage[] = Array.from(byId.values());
  out.sort((a: ChatMessage, b: ChatMessage): number => a.id - b.id);
  return out;
}

/**
 * 解析 Rust `fetch_chat_history` 规范化输出（`messages` 数组已由 `lindo-core` 过滤、去重、升序排序并校验 URL）。
 */
export function parseChatMessagesFromCoreDto(dataRec: Record<string, Object> | null): ChatMessage[] | null {
  if (dataRec === null || !Array.isArray(dataRec['messages'])) {
    return null;
  }
  const rawArr: Object[] = asArray(dataRec['messages']);
  const out: ChatMessage[] = [];
  for (let i = 0; i < rawArr.length; i++) {
    const row: Record<string, Object> | null = asRecord(rawArr[i]);
    if (row === null) {
      continue;
    }
    const id: number = readPositiveInt(row, 'id');
    if (id <= 0) {
      continue;
    }
    const author: string = readFlexibleString(row, 'author').trim();
    const date: string = readFlexibleString(row, 'date').trim();
    const text: string = readFlexibleString(row, 'text');
    const avatar: string = readFlexibleString(row, 'avatar').trim();
    let quote: ChatQuote | null = null;
    const qRec: Record<string, Object> | null = asRecord(row['quote']);
    if (qRec !== null) {
      const qId: number = readPositiveInt(qRec, 'id');
      if (qId > 0) {
        const qAuthor: string = readFlexibleString(qRec, 'author').trim();
        const qText: string = readFlexibleString(qRec, 'text').trim();
        quote = new ChatQuote(
          qId,
          qAuthor.length > 0 ? qAuthor : '原消息',
          qText.length > 0 ? qText : '查看原消息'
        );
      }
    }
    const attachments: ChatAttachment[] = [];
    const rawAtts: Object[] = asArray(row['attachments']);
    for (let j = 0; j < rawAtts.length; j++) {
      const aRec: Record<string, Object> | null = asRecord(rawAtts[j]);
      if (aRec === null) {
        continue;
      }
      const aId: number = readPositiveInt(aRec, 'id');
      const aUrl: string = readFlexibleString(aRec, 'url').trim();
      if (aId <= 0 || aUrl.length === 0) {
        continue;
      }
      const aName: string = readFlexibleString(aRec, 'name').trim();
      const aThumb: string = readFlexibleString(aRec, 'thumbnailUrl').trim();
      const aIsImg: boolean = readBool(aRec, 'isImage', false);
      attachments.push(new ChatAttachment(
        aId,
        aName.length > 0 ? aName : '附件',
        aUrl,
        aThumb,
        aIsImg
      ));
    }
    out.push(new ChatMessage(
      id,
      author.length > 0 ? author : '系统',
      text,
      date,
      avatar,
      quote,
      attachments
    ));
  }
  return out;
}

/**
 * 合并单条实时到达消息（若早于当前已加载窗口起点则返回 `null`，交由上层提示“有新消息”）。
 */
export function mergeChatArrival(existing: ChatMessage[], incoming: ChatMessage): ChatMessage[] | null {
  for (let i = 0; i < existing.length; i++) {
    if (existing[i].id === incoming.id) {
      const replaced: ChatMessage[] = existing.slice();
      replaced[i] = incoming;
      return replaced;
    }
  }
  if (existing.length > 0 && incoming.id < existing[0].id) {
    return null;
  }
  const combined: ChatMessage[] = existing.concat([incoming]);
  combined.sort((a: ChatMessage, b: ChatMessage): number => a.id - b.id);
  return combined;
}

/**
 * Discourse Chat 私聊与公开频道快照解析器（1:1 对齐 Android `DirectChatUnread.kt`）。
 */
export class DirectChatUnread {
  static parseDirectChatUnread(root: Record<string, Object> | null, currentUserId: number): boolean {
    if (root === null) {
      return false;
    }
    const channels: Object[] = asArray(root['direct_message_channels']);
    if (channels.length === 0) {
      return false;
    }

    const trackingObj: Record<string, Object> | null = asRecord(root['tracking']);
    const channelTracking: Record<string, Object> | null =
      trackingObj !== null ? asRecord(trackingObj['channel_tracking']) : null;

    for (let i = 0; i < channels.length; i++) {
      const ch: Record<string, Object> | null = asRecord(channels[i]);
      if (ch === null) {
        continue;
      }
      const chId: number = readPositiveInt(ch, 'id');
      if (chId <= 0) {
        continue;
      }
      const meta: Record<string, Object> | null = asRecord(ch['meta']);
      const chatable: Record<string, Object> | null = asRecord(ch['chatable']);
      if (DirectChatUnread.isMuted(ch, meta, chatable, currentUserId)) {
        continue;
      }
      const trackEntry: Record<string, Object> | null =
        channelTracking !== null ? asRecord(channelTracking[chId.toString()]) : null;
      const trackTarget: Record<string, Object> | null =
        trackEntry !== null ? trackEntry : asRecord(ch['tracking']);
      if (trackTarget !== null) {
        const unread: number = readNum(trackTarget, 'unread_count', 0);
        const threadUnread: number = readNum(trackTarget, 'watched_threads_unread_count', 0);
        if (unread > 0 || threadUnread > 0) {
          return true;
        }
      }
    }
    return false;
  }

  static parseDirectChatSnapshot(root: Record<string, Object> | null, currentUserId: number): DirectChatSnapshot | null {
    if (root === null || !Array.isArray(root['direct_message_channels'])) {
      return null;
    }
    const trackingRoot: Record<string, Object> | null = asRecord(root['tracking']);
    const channelTracking: Record<string, Object> | null =
      trackingRoot !== null ? asRecord(trackingRoot['channel_tracking']) : null;
    if (channelTracking === null) {
      return null;
    }

    const dmChannels: Object[] = asArray(root['direct_message_channels']);
    const pubChannels: Object[] = asArray(root['public_channels']);

    const readBusIds = (obj: Record<string, Object> | null): Record<string, Object> | null => {
      const metaObj: Record<string, Object> | null = obj !== null ? asRecord(obj['meta']) : null;
      return metaObj !== null ? asRecord(metaObj['message_bus_last_ids']) : null;
    };
    const readCursor = (busObj: Record<string, Object> | null, key: string): number => {
      return readNonNegativeInt(busObj, key, -1);
    };

    const globalBus: Record<string, Object> | null = readBusIds(root);
    const cursors: Map<string, number> = new Map<string, number>();
    cursors.set('/chat/new-channel', readCursor(globalBus, 'new_channel'));
    cursors.set('/chat/user-tracking-state/' + currentUserId.toString(), readCursor(globalBus, 'user_tracking_state'));
    cursors.set('/chat/bulk-user-tracking-state/' + currentUserId.toString(), readCursor(globalBus, 'bulk_user_tracking_state'));
    cursors.set('/chat/user-channel-mute/' + currentUserId.toString(), readCursor(globalBus, 'user_channel_mute'));

    let hasUnreadDm: boolean = false;
    for (let i = 0; i < dmChannels.length; i++) {
      const ch: Record<string, Object> | null = asRecord(dmChannels[i]);
      if (ch === null) {
        return null;
      }
      const id: number = readPositiveInt(ch, 'id');
      if (id <= 0) {
        return null;
      }
      const meta: Record<string, Object> | null = asRecord(ch['meta']);
      const chatable: Record<string, Object> | null = asRecord(ch['chatable']);
      if (DirectChatUnread.isMuted(ch, meta, chatable, currentUserId)) {
        continue;
      }
      const state: Record<string, Object> | null = asRecord(channelTracking[id.toString()]);
      if (state === null) {
        return null;
      }
      const count: number = readNonNegativeInt(state, 'unread_count', -1);
      if (count < 0) {
        return null;
      }
      const watched: number = Math.max(0, readNonNegativeInt(state, 'watched_threads_unread_count', 0));
      if (count > 0 || watched > 0) {
        hasUnreadDm = true;
      }
      cursors.set('/chat/' + id.toString() + '/new-messages', readCursor(readBusIds(ch), 'new_messages'));
    }

    const rows: ChatChannel[] = [];
    const seenChannelIds: Set<number> = new Set<number>();

    const appendChannel = (rawItem: Object, direct: boolean): void => {
      const ch: Record<string, Object> | null = asRecord(rawItem);
      if (ch === null) {
        return;
      }
      const id: number = readPositiveInt(ch, 'id');
      if (id <= 0 || seenChannelIds.has(id)) {
        return;
      }
      const meta: Record<string, Object> | null = asRecord(ch['meta']);
      const chatable: Record<string, Object> | null = asRecord(ch['chatable']);
      const membership: Record<string, Object> | null = asRecord(ch['current_user_membership']);
      const muted: boolean = DirectChatUnread.isMuted(ch, meta, chatable, currentUserId);
      const state: Record<string, Object> | null = asRecord(channelTracking[id.toString()]);
      const threads: number = Math.max(0, readNonNegativeInt(state, 'watched_threads_unread_count', 0));
      const baseUnread: number = Math.max(0, readNonNegativeInt(state, 'unread_count', 0));
      const totalUnread: number = muted ? 0 : Math.max(0, baseUnread + threads);

      const rawUsers: Object[] = asArray(chatable !== null ? chatable['users'] : null);
      const peers: Record<string, Object>[] = [];
      for (let uIdx = 0; uIdx < rawUsers.length; uIdx++) {
        const uObj: Record<string, Object> | null = asRecord(rawUsers[uIdx]);
        if (uObj !== null && readPositiveInt(uObj, 'id') !== currentUserId) {
          peers.push(uObj);
        }
      }
      const singlePeer: Record<string, Object> | null = (direct && peers.length === 1) ? peers[0] : null;
      let title: string = readFlexibleString(ch, 'title').trim();
      if (title.length === 0) {
        const peerNames: string[] = [];
        for (let pIdx = 0; pIdx < peers.length; pIdx++) {
          const uname: string = readFlexibleString(peers[pIdx], 'username').trim();
          if (uname.length > 0) {
            peerNames.push(uname);
          }
        }
        title = peerNames.length > 0 ? peerNames.join('、') : ('会话 ' + id.toString());
      }

      const rawLast: Record<string, Object> | null = asRecord(ch['last_message']);
      let validLast: Record<string, Object> | null = null;
      if (rawLast !== null && readFlexibleString(rawLast, 'deleted_at').trim().length === 0) {
        const hasChKey: boolean = rawLast['chat_channel_id'] !== undefined && rawLast['chat_channel_id'] !== null;
        if (!hasChKey || readPositiveInt(rawLast, 'chat_channel_id') === id) {
          validLast = rawLast;
        }
      }
      let preview: string = '';
      if (validLast !== null) {
        const excerpt: string = readFlexibleString(validLast, 'excerpt').trim();
        const rawMsg: string = excerpt.length > 0 ? excerpt : readFlexibleString(validLast, 'message');
        preview = rawMsg.slice(0, 160).replace(/\r?\n/g, ' ').trim();
      }
      const lastDate: string = validLast !== null ? readFlexibleString(validLast, 'created_at').trim() : '';
      const lastId: number = validLast !== null ? readPositiveInt(validLast, 'id') : 0;
      const peerUsername: string = singlePeer !== null ? readFlexibleString(singlePeer, 'username').trim() : '';
      const peerAvatar: string = extractSafeAvatarTemplate(singlePeer);
      const msgCursor: number = readCursor(readBusIds(ch), 'new_messages');
      const memberRead: number = readPositiveInt(membership, 'last_read_message_id');

      seenChannelIds.add(id);
      rows.push(new ChatChannel(
        id,
        title,
        direct,
        totalUnread,
        preview,
        lastDate,
        muted,
        lastId,
        peerUsername,
        peerAvatar,
        muted ? 0 : threads,
        msgCursor,
        memberRead
      ));
    };

    for (let i = 0; i < dmChannels.length; i++) {
      appendChannel(dmChannels[i], true);
    }
    for (let i = 0; i < pubChannels.length; i++) {
      appendChannel(pubChannels[i], false);
    }

    return new DirectChatSnapshot(hasUnreadDm, cursors, rows);
  }

  /**
   * 解析 Rust `fetch_chat_channels` 规范化输出（直接消费强类型字段，不再依赖 `rawRoot`）。
   */
  static parseDirectChatSnapshotFromCoreDto(
    dataRec: Record<string, Object> | null,
    currentUserId: number
  ): DirectChatSnapshot | null {
    if (dataRec === null) {
      return null;
    }
    if (dataRec['hasDirectMessageChannels'] === false || dataRec['hasChannelTracking'] === false) {
      return null;
    }
    if (!Array.isArray(dataRec['directMessageChannels'])) {
      return null;
    }
    const channelTracking: Record<string, Object> | null = asRecord(dataRec['channelTracking']);
    if (channelTracking === null) {
      return null;
    }
    const dmChannels: Object[] = asArray(dataRec['directMessageChannels']);
    const pubChannels: Object[] = asArray(dataRec['publicChannels']);
    const globalBus: Record<string, Object> | null = asRecord(dataRec['messageBusLastIds']);
    const cursors: Map<string, number> = new Map<string, number>();
    cursors.set('/chat/new-channel', readNonNegativeInt(globalBus, 'newChannel', -1));
    cursors.set('/chat/user-tracking-state/' + currentUserId.toString(), readNonNegativeInt(globalBus, 'userTrackingState', -1));
    cursors.set('/chat/bulk-user-tracking-state/' + currentUserId.toString(), readNonNegativeInt(globalBus, 'bulkUserTrackingState', -1));
    cursors.set('/chat/user-channel-mute/' + currentUserId.toString(), readNonNegativeInt(globalBus, 'userChannelMute', -1));

    let hasUnreadDm: boolean = false;
    for (let i = 0; i < dmChannels.length; i++) {
      const ch: Record<string, Object> | null = asRecord(dmChannels[i]);
      if (ch === null) {
        return null;
      }
      const id: number = readPositiveInt(ch, 'id');
      if (id <= 0) {
        return null;
      }
      if (readBool(ch, 'muted', false)) {
        continue;
      }
      const state: Record<string, Object> | null = asRecord(channelTracking[id.toString()]);
      if (state === null) {
        return null;
      }
      const count: number = readNonNegativeInt(state, 'unreadCount', -1);
      if (count < 0) {
        return null;
      }
      const watched: number = Math.max(0, readNonNegativeInt(state, 'watchedThreadsUnreadCount', 0));
      if (count > 0 || watched > 0) {
        hasUnreadDm = true;
      }
      cursors.set('/chat/' + id.toString() + '/new-messages', readNonNegativeInt(ch, 'cursor', -1));
    }

    const rows: ChatChannel[] = [];
    const seenChannelIds: Set<number> = new Set<number>();

    const appendCoreChannel = (rawItem: Object, direct: boolean): void => {
      const ch: Record<string, Object> | null = asRecord(rawItem);
      if (ch === null) {
        return;
      }
      const id: number = readPositiveInt(ch, 'id');
      if (id <= 0 || seenChannelIds.has(id)) {
        return;
      }
      const muted: boolean = readBool(ch, 'muted', false);
      const state: Record<string, Object> | null = asRecord(channelTracking[id.toString()]);
      const threads: number = Math.max(0, readNonNegativeInt(state, 'watchedThreadsUnreadCount', 0));
      const baseUnread: number = Math.max(0, readNonNegativeInt(state, 'unreadCount', 0));
      const totalUnread: number = muted ? 0 : Math.max(0, baseUnread + threads);

      const rawMembers: Object[] = asArray(ch['members']);
      const peers: Record<string, Object>[] = [];
      for (let uIdx = 0; uIdx < rawMembers.length; uIdx++) {
        const uObj: Record<string, Object> | null = asRecord(rawMembers[uIdx]);
        if (uObj !== null && readPositiveInt(uObj, 'id') !== currentUserId) {
          peers.push(uObj);
        }
      }
      const singlePeer: Record<string, Object> | null = (direct && peers.length === 1) ? peers[0] : null;
      let title: string = readFlexibleString(ch, 'title').trim();
      if (title.length === 0) {
        const peerNames: string[] = [];
        for (let pIdx = 0; pIdx < peers.length; pIdx++) {
          const uname: string = readFlexibleString(peers[pIdx], 'username').trim();
          if (uname.length > 0) {
            peerNames.push(uname);
          }
        }
        title = peerNames.length > 0 ? peerNames.join('、') : ('会话 ' + id.toString());
      }

      const lastMsg: Record<string, Object> | null = asRecord(ch['lastMessage']);
      const preview: string = lastMsg !== null
        ? readFlexibleString(lastMsg, 'preview').slice(0, 160).replace(/\r?\n/g, ' ').trim()
        : '';
      const lastDate: string = lastMsg !== null ? readFlexibleString(lastMsg, 'createdAt').trim() : '';
      const lastId: number = lastMsg !== null ? readPositiveInt(lastMsg, 'id') : 0;
      const peerUsername: string = singlePeer !== null ? readFlexibleString(singlePeer, 'username').trim() : '';
      const peerAvatar: string = singlePeer !== null ? readFlexibleString(singlePeer, 'avatarTemplate').trim() : '';
      const msgCursor: number = readNonNegativeInt(ch, 'cursor', -1);
      const memberRead: number = readPositiveInt(ch, 'memberRead');

      seenChannelIds.add(id);
      rows.push(new ChatChannel(
        id,
        title,
        direct,
        totalUnread,
        preview,
        lastDate,
        muted,
        lastId,
        peerUsername,
        peerAvatar,
        muted ? 0 : threads,
        msgCursor,
        memberRead
      ));
    };

    for (let i = 0; i < dmChannels.length; i++) {
      appendCoreChannel(dmChannels[i], true);
    }
    for (let i = 0; i < pubChannels.length; i++) {
      appendCoreChannel(pubChannels[i], false);
    }

    return new DirectChatSnapshot(hasUnreadDm, cursors, rows);
  }

  static isMuted(
    ch: Record<string, Object>,
    meta: Record<string, Object> | null,
    chatable: Record<string, Object> | null,
    currentUserId: number
  ): boolean {
    const mem: Record<string, Object> | null = asRecord(ch['current_user_membership']);
    if (mem !== null && (readBool(mem, 'muted', false) || readFlexibleString(mem, 'muted') === 'true')) {
      return true;
    }
    if (meta !== null && readBool(meta, 'muted', false)) {
      return true;
    }
    const memberships: Object[] = asArray(chatable !== null ? chatable['users'] : null);
    for (let i = 0; i < memberships.length; i++) {
      const u: Record<string, Object> | null = asRecord(memberships[i]);
      if (u !== null && readNum(u, 'id', 0) === currentUserId) {
        if (readBool(u, 'muted', false)) {
          return true;
        }
      }
    }
    const chMuted: string = readStr(ch, 'notification_level', '');
    return chMuted === 'never';
  }
}

/**
 * 账号隔离的原生聊天会话状态仓（1:1 对齐 Android `CommunityPanelState`）：
 * - 统一管理频道列表缓存、草稿、待发附件、引用消息、已读游标（`readThrough`）与 `noteRoomLatest` 实时推进；
 * - 切换账号或登出时调用 `clear()` 立即清空，杜绝跨账号会话/草稿泄漏。
 */
export class ChatRuntimeStore {
  private static activeOwner: string = '';
  static channels: ChatChannel[] | null = null;
  static listFailed: boolean = false;
  static lastSnapshotAtMs: number = 0;
  static search: string = '';
  static filter: string = '全部';
  static chatRich: boolean = false;
  static chatBar: boolean = false;
  static chatTemplates: ForumChatTemplate[] | null = null;

  static drafts: Map<number, string> = new Map<number, string>();
  static attachments: Map<number, ChatAttachment> = new Map<number, ChatAttachment>();
  static replies: Map<number, ChatQuote> = new Map<number, ChatQuote>();
  static readThrough: Map<number, number> = new Map<number, number>();
  private static confirmedRows: Map<number, ChatChannel> = new Map<number, ChatChannel>();
  // channelId -> session generation. Old receipts must not block a new login.
  static pendingReads: Map<number, number> = new Map<number, number>();
  static onPersist: ((encoded: string) => void) | null = null;

  private static persistIfChanged(res: Record<string, Object> | null, allowEmptyClear: boolean = false): void {
    if (res === null || !readBool(res, 'changed', false)) {
      return;
    }
    const exported: string | null = HarmonyRustSync.readOptStr(res, 'exported');
    if (exported === null) {
      return;
    }
    if (!allowEmptyClear && exported.length === 0) {
      return;
    }
    const cb: ((encoded: string) => void) | null = ChatRuntimeStore.onPersist;
    if (cb === null) {
      return;
    }
    try {
      cb(exported);
    } catch (_err) {
      // isolate persistence errors
    }
  }

  private static decodePairs(rawPairs: Object[]): Map<number, number> {
    const out: Map<number, number> = new Map<number, number>();
    for (let i = 0; i < rawPairs.length; i++) {
      const pair: Object[] = asArray(rawPairs[i]);
      if (pair.length < 2) {
        continue;
      }
      const chId: number = typeof pair[0] === 'number' && Number.isFinite(pair[0]) ? Math.floor(pair[0] as number) : 0;
      const msgId: number = typeof pair[1] === 'number' && Number.isFinite(pair[1]) ? Math.floor(pair[1] as number) : 0;
      if (chId > 0 && msgId > 0) {
        out.set(chId, msgId);
      }
    }
    return out;
  }

  private static syncReadThroughFromRust(): void {
    const owner: string = ChatRuntimeStore.activeOwner;
    if (owner.length === 0) {
      return;
    }
    const snap: Record<string, Object> | null = HarmonyRustSync.callObj(
      'chat_read_snapshot',
      '{"username":' + HarmonyRustSync.encodeStr(owner) + '}'
    );
    if (snap === null) {
      return;
    }
    const nextMap: Map<number, number> = ChatRuntimeStore.decodePairs(asArray(snap['localReadThrough']));
    ChatRuntimeStore.readThrough.clear();
    nextMap.forEach((msgId: number, chId: number) => {
      ChatRuntimeStore.readThrough.set(chId, msgId);
    });
  }

  static ensureOwner(username: string): void {
    const clean: string = username.trim().toLowerCase();
    if (clean.length === 0) {
      ChatRuntimeStore.clear(false);
      return;
    }
    const ownerChanged: boolean = clean !== ChatRuntimeStore.activeOwner;
    if (ownerChanged) {
      ChatRuntimeStore.resetLocalUiState();
      ChatRuntimeStore.activeOwner = clean;
    }
    const res: Record<string, Object> | null = HarmonyRustSync.callObj(
      'chat_read_ensure_owner',
      '{"username":' + HarmonyRustSync.encodeStr(clean) + '}'
    );
    ChatRuntimeStore.persistIfChanged(res, ownerChanged);
    ChatRuntimeStore.syncReadThroughFromRust();
  }

  static getOwner(): string {
    return ChatRuntimeStore.activeOwner;
  }

  private static resetLocalUiState(): void {
    ChatRuntimeStore.channels = null;
    ChatRuntimeStore.listFailed = false;
    ChatRuntimeStore.lastSnapshotAtMs = 0;
    ChatRuntimeStore.search = '';
    ChatRuntimeStore.filter = '全部';
    ChatRuntimeStore.chatTemplates = null;
    ChatRuntimeStore.drafts.clear();
    ChatRuntimeStore.attachments.clear();
    ChatRuntimeStore.replies.clear();
    ChatRuntimeStore.readThrough.clear();
    ChatRuntimeStore.confirmedRows.clear();
    ChatRuntimeStore.pendingReads.clear();
  }

  static clear(persist: boolean = false): void {
    ChatRuntimeStore.activeOwner = '';
    ChatRuntimeStore.resetLocalUiState();
    const res: Record<string, Object> | null = HarmonyRustSync.callObj(
      'chat_read_clear',
      '{"persist":' + (persist ? 'true' : 'false') + '}'
    );
    if (persist && res !== null && ChatRuntimeStore.onPersist !== null) {
      const exported: string | null = HarmonyRustSync.readOptStr(res, 'exported');
      if (exported !== null) {
        try {
          ChatRuntimeStore.onPersist(exported);
        } catch (_err) {
          // isolate persistence errors
        }
      }
    }
  }

  static applySnapshot(username: string, snapshot: DirectChatSnapshot, nowMs: number = Date.now()): void {
    ChatRuntimeStore.ensureOwner(username);
    ChatRuntimeStore.channels = snapshot.channels;
    ChatRuntimeStore.listFailed = false;
    ChatRuntimeStore.lastSnapshotAtMs = nowMs;
    if (snapshot.channels.length > 0) {
      const itemsJson: string[] = [];
      for (let i = 0; i < snapshot.channels.length; i++) {
        const ch: ChatChannel = snapshot.channels[i];
        itemsJson.push(
          '{"id":' + HarmonyRustSync.encodeInt(ch.id) +
            ',"unread":' + HarmonyRustSync.encodeInt(ch.unread) +
            ',"threadUnread":' + HarmonyRustSync.encodeInt(ch.threadUnread) +
            ',"lastId":' + (ch.lastId > 0 ? HarmonyRustSync.encodeInt(ch.lastId) : 'null') +
            ',"memberRead":' + (ch.memberRead > 0 ? HarmonyRustSync.encodeInt(ch.memberRead) : 'null') + '}'
        );
      }
      const res: Record<string, Object> | null = HarmonyRustSync.callObj(
        'chat_read_reconcile_channels',
        '{"username":' + HarmonyRustSync.encodeNullableStr(ChatRuntimeStore.activeOwner.length > 0 ? ChatRuntimeStore.activeOwner : null) +
          ',"channels":[' + itemsJson.join(',') + ']}'
      );
      ChatRuntimeStore.persistIfChanged(res);
      ChatRuntimeStore.syncReadThroughFromRust();
    }
  }

  static findChannel(channelId: number): ChatChannel | null {
    const list: ChatChannel[] | null = ChatRuntimeStore.channels;
    if (list === null || channelId <= 0) {
      return null;
    }
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === channelId) {
        return list[i];
      }
    }
    return null;
  }

  static upsertDirectChannel(username: string, channelId: number, peerUsername: string, peerAvatar: string = ''): ChatChannel {
    ChatRuntimeStore.ensureOwner(username);
    const cleanPeer: string = peerUsername.trim().replace(/^[@＠]+/, '').trim();
    const existing: ChatChannel | null = ChatRuntimeStore.findChannel(channelId);
    if (existing !== null) {
      return existing;
    }
    const created: ChatChannel = new ChatChannel(
      channelId,
      cleanPeer.length > 0 ? cleanPeer : ('会话 ' + channelId.toString()),
      true,
      0,
      '',
      '',
      false,
      0,
      cleanPeer,
      peerAvatar,
      0,
      -1,
      0
    );
    const prev: ChatChannel[] = ChatRuntimeStore.channels !== null ? ChatRuntimeStore.channels : [];
    const next: ChatChannel[] = [created];
    for (let i = 0; i < prev.length; i++) {
      if (prev[i].id !== channelId) {
        next.push(prev[i]);
      }
    }
    ChatRuntimeStore.channels = next;
    return created;
  }

  static acknowledgeLocalRead(channelId: number, throughMessageId: number, username: string = ChatRuntimeStore.activeOwner): boolean {
    if (channelId <= 0 || throughMessageId <= 0) {
      return false;
    }
    const cleanOwner: string = username.trim().toLowerCase();
    const res: Record<string, Object> | null = HarmonyRustSync.callObj(
      'chat_read_ack_local',
      '{"username":' + HarmonyRustSync.encodeNullableStr(cleanOwner.length > 0 ? cleanOwner : null) +
        ',"channelId":' + HarmonyRustSync.encodeInt(channelId) +
        ',"throughMessageId":' + HarmonyRustSync.encodeInt(throughMessageId) + '}'
    );
    ChatRuntimeStore.persistIfChanged(res);
    ChatRuntimeStore.syncReadThroughFromRust();
    return readBool(res, 'ackChanged', false);
  }

  static discardPendingRead(channelId: number, username: string = ChatRuntimeStore.activeOwner): void {
    if (channelId <= 0) {
      return;
    }
    const cleanOwner: string = username.trim().toLowerCase();
    const res: Record<string, Object> | null = HarmonyRustSync.callObj(
      'chat_read_discard_pending',
      '{"username":' + HarmonyRustSync.encodeNullableStr(cleanOwner.length > 0 ? cleanOwner : null) +
        ',"channelId":' + HarmonyRustSync.encodeInt(channelId) + '}'
    );
    ChatRuntimeStore.persistIfChanged(res);
    ChatRuntimeStore.syncReadThroughFromRust();
  }

  static confirmRead(row: ChatChannel | null, channelId: number, throughMessageId: number): void {
    if (channelId <= 0 || throughMessageId <= 0) {
      return;
    }
    const res: Record<string, Object> | null = HarmonyRustSync.callObj(
      'chat_read_confirm_server',
      '{"username":' + HarmonyRustSync.encodeNullableStr(ChatRuntimeStore.activeOwner.length > 0 ? ChatRuntimeStore.activeOwner : null) +
        ',"channelId":' + HarmonyRustSync.encodeInt(channelId) +
        ',"throughMessageId":' + HarmonyRustSync.encodeInt(throughMessageId) + '}'
    );
    ChatRuntimeStore.persistIfChanged(res);
    if (ChatRuntimeStore.activeOwner.length > 0) {
      ChatRuntimeStore.syncReadThroughFromRust();
    } else {
      const prev: number = ChatRuntimeStore.readThrough.get(channelId) ?? 0;
      if (throughMessageId > prev) {
        ChatRuntimeStore.readThrough.set(channelId, throughMessageId);
      }
    }
    if (row !== null) {
      ChatRuntimeStore.confirmedRows.set(channelId, row);
    }
  }

  static snapshotLocalReadThrough(username: string = ChatRuntimeStore.activeOwner): Map<number, number> {
    const cleanOwner: string = username.trim().toLowerCase();
    const snap: Record<string, Object> | null = HarmonyRustSync.callObj(
      'chat_read_snapshot',
      '{"username":' + HarmonyRustSync.encodeNullableStr(cleanOwner.length > 0 ? cleanOwner : null) + '}'
    );
    return snap !== null ? ChatRuntimeStore.decodePairs(asArray(snap['localReadThrough'])) : new Map<number, number>();
  }

  static snapshotServerConfirmedThrough(username: string = ChatRuntimeStore.activeOwner): Map<number, number> {
    const cleanOwner: string = username.trim().toLowerCase();
    const snap: Record<string, Object> | null = HarmonyRustSync.callObj(
      'chat_read_snapshot',
      '{"username":' + HarmonyRustSync.encodeNullableStr(cleanOwner.length > 0 ? cleanOwner : null) + '}'
    );
    return snap !== null ? ChatRuntimeStore.decodePairs(asArray(snap['serverConfirmedThrough'])) : new Map<number, number>();
  }

  static snapshotPendingReadIds(username: string = ChatRuntimeStore.activeOwner): Map<number, number> {
    const cleanOwner: string = username.trim().toLowerCase();
    const snap: Record<string, Object> | null = HarmonyRustSync.callObj(
      'chat_read_snapshot',
      '{"username":' + HarmonyRustSync.encodeNullableStr(cleanOwner.length > 0 ? cleanOwner : null) + '}'
    );
    return snap !== null ? ChatRuntimeStore.decodePairs(asArray(snap['pendingReads'])) : new Map<number, number>();
  }

  static exportReadLedger(): string {
    return HarmonyRustSync.callStr('chat_read_export', '{}', '');
  }

  static restoreReadLedger(encoded: string, username: string = ''): boolean {
    const restored: boolean = HarmonyRustSync.callBool(
      'chat_read_restore',
      '{"encoded":' + HarmonyRustSync.encodeStr(encoded) + '}'
    );
    if (!restored) {
      return false;
    }
    const cleanOwner: string = username.trim().toLowerCase();
    if (cleanOwner.length > 0) {
      ChatRuntimeStore.activeOwner = cleanOwner;
    } else if (encoded.startsWith('v1|')) {
      const parts: string[] = encoded.split('|');
      if (parts.length >= 2 && parts[1].trim().length > 0) {
        ChatRuntimeStore.activeOwner = parts[1].trim().toLowerCase();
      }
    }
    ChatRuntimeStore.syncReadThroughFromRust();
    return true;
  }

  static remaining(row: ChatChannel): number {
    if (row.muted || row.unread <= 0) {
      return 0;
    }
    const localRead: number = ChatRuntimeStore.readThrough.get(row.id) ?? 0;
    const through: number = Math.max(localRead, row.memberRead);
    const covered: boolean = row.lastId > 0
      ? (row.lastId <= through)
      : (ChatRuntimeStore.confirmedRows.get(row.id) === row);
    return covered ? row.threadUnread : row.unread;
  }

  static hasFreshSnapshot(username: string, maxAgeMs: number, nowMs: number = Date.now()): boolean {
    const age: number = nowMs - ChatRuntimeStore.lastSnapshotAtMs;
    return !ChatRuntimeStore.listFailed && ChatRuntimeStore.channels !== null &&
      ChatRuntimeStore.activeOwner.length > 0 && ChatRuntimeStore.activeOwner === username.trim().toLowerCase() &&
      age >= 0 && age < maxAgeMs;
  }

  static directUnreadCount(): number {
    const list: ChatChannel[] | null = ChatRuntimeStore.channels;
    let count: number = 0;
    if (list !== null) {
      for (let i = 0; i < list.length; i++) {
        if (list[i].direct) {
          count = messageBadgeTotal(count, ChatRuntimeStore.remaining(list[i]));
        }
      }
    }
    return count;
  }

  static hasUnreadDirect(): boolean {
    return ChatRuntimeStore.directUnreadCount() > 0;
  }

  /**
   * 推进房间最新消息（对齐 v1.1.64-beta.4 `noteRoomLatest`：已读覆盖态推进 `lastId` 时同步收敛 `unread` 为 `threadUnread`，
   * 避免自己刚发送消息或前台已读后因旧 `row.unread > 0` 重新误亮未读红点）。
   */
  static noteRoomLatest(channelId: number, message: ChatMessage): boolean {
    const list: ChatChannel[] | null = ChatRuntimeStore.channels;
    if (list === null || channelId <= 0 || message.id <= 0) {
      return false;
    }
    let targetIdx: number = -1;
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === channelId) {
        targetIdx = i;
        break;
      }
    }
    if (targetIdx < 0) {
      return false;
    }
    const cur: ChatChannel = list[targetIdx];
    if (cur.lastId >= message.id) {
      return false;
    }
    const wasCovered: boolean = ChatRuntimeStore.remaining(cur) <= cur.threadUnread;
    let rawPreview: string = message.text.trim();
    if (rawPreview.length === 0 && message.attachments.length > 0) {
      rawPreview = message.attachments[0].name;
    }
    if (rawPreview.length === 0) {
      rawPreview = cur.preview;
    }
    const previewText: string = rawPreview.slice(0, 160).replace(/\r?\n/g, ' ').trim();
    const updated: ChatChannel = cur.copyWithLatest(
      message.id,
      wasCovered ? cur.threadUnread : cur.unread,
      previewText,
      message.date.trim().length > 0 ? message.date.trim() : cur.date
    );
    const nextList: ChatChannel[] = list.slice();
    nextList[targetIdx] = updated;
    ChatRuntimeStore.channels = nextList;
    return true;
  }
}

function padTwoDigits(n: number): string {
  return n < 10 ? ('0' + n.toString()) : n.toString();
}

/**
 * 格式化聊天时间戳（1:1 对齐 Android `chatTime(iso, day, summary)`）。
 */
export function formatChatTime(iso: string, day: boolean = false, summary: boolean = false, nowMs: number = Date.now()): string {
  const trimmed: string = iso.trim();
  if (trimmed.length === 0) {
    return '';
  }
  const parsedMs: number = Date.parse(trimmed);
  if (!Number.isFinite(parsedMs)) {
    return '';
  }
  const target: Date = new Date(parsedMs);
  const now: Date = new Date(nowMs);
  const sameDay: boolean =
    target.getFullYear() === now.getFullYear() &&
    target.getMonth() === now.getMonth() &&
    target.getDate() === now.getDate();

  if (!day && (!summary || sameDay)) {
    return padTwoDigits(target.getHours()) + ':' + padTwoDigits(target.getMinutes());
  }
  if (sameDay) {
    return '今天';
  }
  const yesterday: Date = new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1);
  const isYesterday: boolean =
    target.getFullYear() === yesterday.getFullYear() &&
    target.getMonth() === yesterday.getMonth() &&
    target.getDate() === yesterday.getDate();
  if (isYesterday) {
    return '昨天';
  }
  const yearPrefix: string = target.getFullYear() === now.getFullYear()
    ? ''
    : (target.getFullYear().toString() + '年');
  return yearPrefix + (target.getMonth() + 1).toString() + '月' + target.getDate().toString() + '日';
}

/**
 * 判断连续两条同作者消息是否处于 5 分钟（`0..300s`）合并窗口内。
 */
export function areChatMessagesGrouped(priorIso: string, currentIso: string): boolean {
  const t1: number = Date.parse(priorIso.trim());
  const t2: number = Date.parse(currentIso.trim());
  if (!Number.isFinite(t1) || !Number.isFinite(t2)) {
    return false;
  }
  const diffSec: number = Math.floor((t2 - t1) / 1000);
  return diffSec >= 0 && diffSec <= 300;
}

/**
 * 将聊天文本中的 `[date=YYYY-MM-DD time=HH:mm:00 timezone="..."]` 展开为可读日期时间。
 */
export function expandChatDateTags(raw: string): string {
  if (!raw.includes('[date=')) {
    return raw;
  }
  return raw.replace(CHAT_DATE_TAG_RE, (_full: string, datePart: string, timePart?: string): string => {
    const cleanDate: string = (datePart ?? '').replace(/-/g, '/');
    const cleanTime: string = (timePart ?? '').trim();
    return cleanTime.length > 0 ? (cleanDate + ' ' + cleanTime) : cleanDate;
  });
}

export function messageBadgeTotal(forum: number, chat: number): number {
  return Math.min(2147483647, Math.max(0, forum) + Math.max(0, chat));
}
