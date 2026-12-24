// @contract
// Owned state:    none (sync N-API command dispatcher to Rust lindo-core)
// Inputs/Events:  dispatchSync
// Forbidden:      blocking network I/O on sync UI thread
// Log tag:        [harmony.core_sync]
// Targeted test:  node scripts/test-harmony-static-gates.mjs

import { asArray, asRecord, readBool, readNum, readStr } from '../model/LinuxDoModels';

export type CoreSyncInvoker = (cmd: string, argsJson: string) => string;

export class HarmonyCoreMutationResult {
  changed: boolean;
  exported: string | null;

  constructor(changed: boolean = false, exported: string | null = null) {
    this.changed = changed;
    this.exported = exported;
  }
}

export class HarmonyChatChannelSnapshot {
  id: number;
  unread: number;
  threadUnread: number;
  lastId: number | null;
  memberRead: number | null;

  constructor(
    id: number,
    unread: number = 0,
    threadUnread: number = 0,
    lastId: number | null = null,
    memberRead: number | null = null
  ) {
    this.id = id;
    this.unread = unread;
    this.threadUnread = threadUnread;
    this.lastId = lastId;
    this.memberRead = memberRead;
  }

  toJson(): string {
    const lastIdJson: string = this.lastId !== null && Number.isFinite(this.lastId)
      ? Math.floor(this.lastId).toString()
      : 'null';
    const memberReadJson: string = this.memberRead !== null && Number.isFinite(this.memberRead)
      ? Math.floor(this.memberRead).toString()
      : 'null';
    return '{"id":' + Math.floor(this.id).toString() +
      ',"unread":' + Math.floor(this.unread).toString() +
      ',"threadUnread":' + Math.floor(this.threadUnread).toString() +
      ',"lastId":' + lastIdJson +
      ',"memberRead":' + memberReadJson + '}';
  }
}

export class HarmonyChatReadPair {
  channelId: number;
  messageId: number;

  constructor(channelId: number, messageId: number) {
    this.channelId = channelId;
    this.messageId = messageId;
  }
}

export class HarmonyChatReadAckResult {
  ackChanged: boolean;
  changed: boolean;
  exported: string | null;

  constructor(ackChanged: boolean = false, changed: boolean = false, exported: string | null = null) {
    this.ackChanged = ackChanged;
    this.changed = changed;
    this.exported = exported;
  }
}

export class HarmonyChatReadSnapshot {
  localReadThrough: HarmonyChatReadPair[];
  serverConfirmedThrough: HarmonyChatReadPair[];
  pendingReads: HarmonyChatReadPair[];

  constructor(
    localReadThrough: HarmonyChatReadPair[] = [],
    serverConfirmedThrough: HarmonyChatReadPair[] = [],
    pendingReads: HarmonyChatReadPair[] = []
  ) {
    this.localReadThrough = localReadThrough;
    this.serverConfirmedThrough = serverConfirmedThrough;
    this.pendingReads = pendingReads;
  }
}

export class HarmonyNotificationOverlayInput {
  id: number;
  notificationType: number;
  read: boolean;
  topicId: number;
  postNumber: number;
  count: number;
  confirmedTopicFloor: number;

  constructor(
    id: number,
    notificationType: number = 0,
    read: boolean = false,
    topicId: number = 0,
    postNumber: number = 1,
    count: number = 0,
    confirmedTopicFloor: number = 0
  ) {
    this.id = id;
    this.notificationType = notificationType;
    this.read = read;
    this.topicId = topicId;
    this.postNumber = postNumber;
    this.count = count;
    this.confirmedTopicFloor = confirmedTopicFloor;
  }

  toJson(): string {
    return '{"id":' + Math.floor(this.id).toString() +
      ',"notificationType":' + Math.floor(this.notificationType).toString() +
      ',"read":' + (this.read ? 'true' : 'false') +
      ',"topicId":' + Math.floor(this.topicId).toString() +
      ',"postNumber":' + Math.floor(this.postNumber).toString() +
      ',"count":' + Math.floor(this.count).toString() +
      ',"confirmedTopicFloor":' + Math.floor(this.confirmedTopicFloor).toString() + '}';
  }
}

export class HarmonyNotificationAckResult {
  added: boolean;
  changed: boolean;
  exported: string | null;

  constructor(added: boolean = false, changed: boolean = false, exported: string | null = null) {
    this.added = added;
    this.changed = changed;
    this.exported = exported;
  }
}

export class HarmonyNotificationOverlayResult {
  readFlags: boolean[];
  changed: boolean;
  exported: string | null;

  constructor(readFlags: boolean[] = [], changed: boolean = false, exported: string | null = null) {
    this.readFlags = readFlags;
    this.changed = changed;
    this.exported = exported;
  }
}

function readNullableStr(rec: Record<string, Object> | null, key: string): string | null {
  if (rec === null) {
    return null;
  }
  const v: Object | undefined = rec[key];
  if (typeof v === 'string') {
    return v;
  }
  return null;
}

function readIntValue(v: Object | undefined): number {
  if (typeof v === 'number' && Number.isFinite(v)) {
    return Math.floor(v);
  }
  if (typeof v === 'string') {
    const trimmed: string = v.trim();
    if (trimmed.length > 0) {
      const parsed: number = Number(trimmed);
      if (Number.isFinite(parsed)) {
        return Math.floor(parsed);
      }
    }
  }
  return 0;
}

function encodeNullableJsonString(val: string | null): string {
  return val === null ? 'null' : JSON.stringify(val);
}

function parseMutationResult(valRec: Record<string, Object> | null): HarmonyCoreMutationResult {
  if (valRec === null) {
    return new HarmonyCoreMutationResult(false, null);
  }
  const changed: boolean = readBool(valRec, 'changed', readBool(valRec, 'cleared', false));
  const exported: string | null = readNullableStr(valRec, 'exported');
  return new HarmonyCoreMutationResult(changed, exported);
}

function parsePairList(rawList: Object | undefined): HarmonyChatReadPair[] {
  const arr: Object[] = asArray(rawList);
  const out: HarmonyChatReadPair[] = [];
  for (let i = 0; i < arr.length; i++) {
    const tupleArr: Object[] = asArray(arr[i]);
    if (tupleArr.length >= 2) {
      const channelId: number = readIntValue(tupleArr[0]);
      const messageId: number = readIntValue(tupleArr[1]);
      out.push(new HarmonyChatReadPair(channelId, messageId));
      continue;
    }
    const pairRec: Record<string, Object> | null = asRecord(arr[i]);
    if (pairRec !== null) {
      const channelId: number = Math.floor(readNum(pairRec, 'channelId', 0));
      const messageId: number = Math.floor(readNum(pairRec, 'messageId', 0));
      out.push(new HarmonyChatReadPair(channelId, messageId));
    }
  }
  return out;
}

export class LindoCoreSyncDispatcher {
  private static invoker: CoreSyncInvoker | null = null;

  static registerInvoker(invoker: CoreSyncInvoker | null): void {
    LindoCoreSyncDispatcher.invoker = invoker;
  }

  static hasInvoker(): boolean {
    return LindoCoreSyncDispatcher.invoker !== null;
  }

  static callSyncRaw(cmd: string, argsJson: string): string {
    const fn: CoreSyncInvoker | null = LindoCoreSyncDispatcher.invoker;
    if (fn === null) {
      return '';
    }
    try {
      const res: string = fn(cmd, argsJson);
      return typeof res === 'string' ? res : '';
    } catch (_err) {
      return '';
    }
  }

  static callSyncRecord(cmd: string, argsJson: string): Record<string, Object> | null {
    const raw: string = LindoCoreSyncDispatcher.callSyncRaw(cmd, argsJson).trim();
    if (raw.length === 0) {
      return null;
    }
    try {
      return asRecord(JSON.parse(raw) as Object);
    } catch (_err) {
      return null;
    }
  }
}

export class HarmonyChatReadCoordinator {
  static ensureOwner(username: string | null): HarmonyCoreMutationResult {
    const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
      'chat_read_ensure_owner',
      '{"username":' + encodeNullableJsonString(username) + '}'
    );
    if (rec === null || !readBool(rec, 'ok', false)) {
      return new HarmonyCoreMutationResult(false, null);
    }
    return parseMutationResult(asRecord(rec['value']));
  }

  static acknowledgeLocalRead(
    username: string | null,
    channelId: number,
    throughMessageId: number
  ): HarmonyChatReadAckResult {
    const argsJson: string = '{"username":' + encodeNullableJsonString(username) +
      ',"channelId":' + Math.floor(channelId).toString() +
      ',"throughMessageId":' + Math.floor(throughMessageId).toString() + '}';
    const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
      'chat_read_ack_local',
      argsJson
    );
    if (rec === null || !readBool(rec, 'ok', false)) {
      return new HarmonyChatReadAckResult(false, false, null);
    }
    const valRec: Record<string, Object> | null = asRecord(rec['value']);
    return new HarmonyChatReadAckResult(
      readBool(valRec, 'ackChanged', false),
      readBool(valRec, 'changed', false),
      readNullableStr(valRec, 'exported')
    );
  }

  static confirmServerRead(
    username: string | null,
    channelId: number,
    throughMessageId: number
  ): HarmonyCoreMutationResult {
    const argsJson: string = '{"username":' + encodeNullableJsonString(username) +
      ',"channelId":' + Math.floor(channelId).toString() +
      ',"throughMessageId":' + Math.floor(throughMessageId).toString() + '}';
    const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
      'chat_read_confirm_server',
      argsJson
    );
    if (rec === null || !readBool(rec, 'ok', false)) {
      return new HarmonyCoreMutationResult(false, null);
    }
    return parseMutationResult(asRecord(rec['value']));
  }

  static discardPendingChannel(username: string | null, channelId: number): HarmonyCoreMutationResult {
    const argsJson: string = '{"username":' + encodeNullableJsonString(username) +
      ',"channelId":' + Math.floor(channelId).toString() + '}';
    const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
      'chat_read_discard_pending',
      argsJson
    );
    if (rec === null || !readBool(rec, 'ok', false)) {
      return new HarmonyCoreMutationResult(false, null);
    }
    return parseMutationResult(asRecord(rec['value']));
  }

  static reconcileChannels(
    username: string | null,
    channels: HarmonyChatChannelSnapshot[]
  ): HarmonyCoreMutationResult {
    const encodedChannels: string[] = [];
    for (let i = 0; i < channels.length; i++) {
      encodedChannels.push(channels[i].toJson());
    }
    const argsJson: string = '{"username":' + encodeNullableJsonString(username) +
      ',"channels":[' + encodedChannels.join(',') + ']}';
    const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
      'chat_read_reconcile_channels',
      argsJson
    );
    if (rec === null || !readBool(rec, 'ok', false)) {
      return new HarmonyCoreMutationResult(false, null);
    }
    return parseMutationResult(asRecord(rec['value']));
  }

  static snapshot(username: string | null): HarmonyChatReadSnapshot {
    const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
      'chat_read_snapshot',
      '{"username":' + encodeNullableJsonString(username) + '}'
    );
    if (rec === null || !readBool(rec, 'ok', false)) {
      return new HarmonyChatReadSnapshot();
    }
    const valRec: Record<string, Object> | null = asRecord(rec['value']);
    if (valRec === null) {
      return new HarmonyChatReadSnapshot();
    }
    return new HarmonyChatReadSnapshot(
      parsePairList(valRec['localReadThrough']),
      parsePairList(valRec['serverConfirmedThrough']),
      parsePairList(valRec['pendingReads'])
    );
  }

  static exportLedger(): string {
    const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
      'chat_read_export',
      '{}'
    );
    if (rec === null || !readBool(rec, 'ok', false)) {
      return '';
    }
    return readStr(rec, 'value', '');
  }

  static restoreLedger(encoded: string | null): boolean {
    const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
      'chat_read_restore',
      '{"encoded":' + encodeNullableJsonString(encoded) + '}'
    );
    return rec !== null && readBool(rec, 'ok', false) && readBool(rec, 'value', false);
  }

  static clear(persist: boolean = false): HarmonyCoreMutationResult {
    const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
      'chat_read_clear',
      '{"persist":' + (persist ? 'true' : 'false') + '}'
    );
    if (rec === null || !readBool(rec, 'ok', false)) {
      return new HarmonyCoreMutationResult(false, null);
    }
    return parseMutationResult(asRecord(rec['value']));
  }
}

export class HarmonyNotificationReadCoordinator {
  static ensureOwner(username: string | null): HarmonyCoreMutationResult {
    const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
      'notif_read_ensure_owner',
      '{"username":' + encodeNullableJsonString(username) + '}'
    );
    if (rec === null || !readBool(rec, 'ok', false)) {
      return new HarmonyCoreMutationResult(false, null);
    }
    return parseMutationResult(asRecord(rec['value']));
  }

  static acknowledgeSingleRead(id: number, wasUnreadOnServer: boolean = true): HarmonyNotificationAckResult {
    const argsJson: string = '{"id":' + Math.floor(id).toString() +
      ',"wasUnreadOnServer":' + (wasUnreadOnServer ? 'true' : 'false') + '}';
    const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
      'notif_read_ack_single',
      argsJson
    );
    if (rec === null || !readBool(rec, 'ok', false)) {
      return new HarmonyNotificationAckResult(false, false, null);
    }
    const valRec: Record<string, Object> | null = asRecord(rec['value']);
    return new HarmonyNotificationAckResult(
      readBool(valRec, 'added', false),
      readBool(valRec, 'changed', false),
      readNullableStr(valRec, 'exported')
    );
  }

  static acknowledgeAllRead(knownIds: number[]): HarmonyCoreMutationResult {
    const encodedIds: string[] = [];
    for (let i = 0; i < knownIds.length; i++) {
      encodedIds.push(Math.floor(knownIds[i]).toString());
    }
    const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
      'notif_read_ack_all',
      '{"knownIds":[' + encodedIds.join(',') + ']}'
    );
    if (rec === null || !readBool(rec, 'ok', false)) {
      return new HarmonyCoreMutationResult(false, null);
    }
    return parseMutationResult(asRecord(rec['value']));
  }

  static confirmServerRead(id: number): HarmonyCoreMutationResult {
    const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
      'notif_read_confirm_server',
      '{"id":' + Math.floor(id).toString() + '}'
    );
    if (rec === null || !readBool(rec, 'ok', false)) {
      return new HarmonyCoreMutationResult(false, null);
    }
    return parseMutationResult(asRecord(rec['value']));
  }

  static discardPendingId(id: number): HarmonyCoreMutationResult {
    const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
      'notif_read_discard_pending',
      '{"id":' + Math.floor(id).toString() + '}'
    );
    if (rec === null || !readBool(rec, 'ok', false)) {
      return new HarmonyCoreMutationResult(false, null);
    }
    return parseMutationResult(asRecord(rec['value']));
  }

  static overlayNotifications(
    items: HarmonyNotificationOverlayInput[],
    fromAuthoritativeServerPayload: boolean = true,
    isAuthoritativePageZero: boolean = false,
    pageSizeLimit: number = 60
  ): HarmonyNotificationOverlayResult {
    const encodedItems: string[] = [];
    for (let i = 0; i < items.length; i++) {
      encodedItems.push(items[i].toJson());
    }
    const argsJson: string = '{"items":[' + encodedItems.join(',') + ']' +
      ',"fromAuthoritativeServerPayload":' + (fromAuthoritativeServerPayload ? 'true' : 'false') +
      ',"isAuthoritativePageZero":' + (isAuthoritativePageZero ? 'true' : 'false') +
      ',"pageSizeLimit":' + Math.max(1, Math.floor(pageSizeLimit)).toString() + '}';
    const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
      'notif_read_overlay',
      argsJson
    );
    if (rec === null || !readBool(rec, 'ok', false)) {
      const fallbackFlags: boolean[] = [];
      for (let i = 0; i < items.length; i++) {
        fallbackFlags.push(items[i].read);
      }
      return new HarmonyNotificationOverlayResult(fallbackFlags, false, null);
    }
    const valRec: Record<string, Object> | null = asRecord(rec['value']);
    const rawFlags: Object[] = asArray(valRec !== null ? valRec['readFlags'] : undefined);
    const readFlags: boolean[] = [];
    for (let i = 0; i < rawFlags.length; i++) {
      readFlags.push(rawFlags[i] === true);
    }
    return new HarmonyNotificationOverlayResult(
      readFlags,
      readBool(valRec, 'changed', false),
      readNullableStr(valRec, 'exported')
    );
  }

  static adjustExternalUnreadCount(serverReportedUnread: number): number {
    const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
      'notif_read_adjust_unread',
      '{"serverReportedUnread":' + Math.floor(serverReportedUnread).toString() + '}'
    );
    if (rec === null || !readBool(rec, 'ok', false)) {
      return Math.max(0, Math.floor(serverReportedUnread));
    }
    return Math.max(0, Math.floor(readNum(rec, 'value', Math.max(0, serverReportedUnread))));
  }

  static resolveAuthoritativeUnreadCount(
    readFlags: boolean[],
    previousCachedCount: number,
    pageSizeLimit: number = 60
  ): number {
    const encodedFlags: string[] = [];
    for (let i = 0; i < readFlags.length; i++) {
      encodedFlags.push(readFlags[i] ? 'true' : 'false');
    }
    const safeLimit: number = Math.max(1, Math.floor(pageSizeLimit));
    const safePrev: number = Math.max(0, Math.floor(previousCachedCount));
    const argsJson: string = '{"readFlags":[' + encodedFlags.join(',') + ']' +
      ',"previousCachedCount":' + safePrev.toString() +
      ',"pageSizeLimit":' + safeLimit.toString() + '}';
    const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
      'notif_read_resolve_unread',
      argsJson
    );
    if (rec !== null && readBool(rec, 'ok', false)) {
      return Math.max(0, Math.floor(readNum(rec, 'value', 0)));
    }
    let pageUnread: number = 0;
    for (let i = 0; i < readFlags.length; i++) {
      if (!readFlags[i]) {
        pageUnread += 1;
      }
    }
    if (readFlags.length < safeLimit || pageUnread < readFlags.length) {
      return pageUnread;
    }
    return Math.max(safePrev, pageUnread);
  }

  static snapshotPendingIds(): number[] {
    const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
      'notif_read_snapshot_pending',
      '{}'
    );
    if (rec === null || !readBool(rec, 'ok', false)) {
      return [];
    }
    const rawIds: Object[] = asArray(rec['value']);
    const out: number[] = [];
    for (let i = 0; i < rawIds.length; i++) {
      const id: number = readIntValue(rawIds[i]);
      if (id > 0) {
        out.push(id);
      }
    }
    return out;
  }

  static isLocallyRead(id: number): boolean {
    if (id <= 0) {
      return false;
    }
    const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
      'notif_read_is_locally_read',
      '{"id":' + Math.floor(id).toString() + '}'
    );
    return rec !== null && readBool(rec, 'ok', false) && readBool(rec, 'value', false);
  }

  static exportLedger(): string {
    const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
      'notif_read_export',
      '{}'
    );
    if (rec === null || !readBool(rec, 'ok', false)) {
      return '';
    }
    return readStr(rec, 'value', '');
  }

  static restoreLedger(encoded: string | null): boolean {
    const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
      'notif_read_restore',
      '{"encoded":' + encodeNullableJsonString(encoded) + '}'
    );
    return rec !== null && readBool(rec, 'ok', false) && readBool(rec, 'value', false);
  }

  static clear(persist: boolean = false): HarmonyCoreMutationResult {
    const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
      'notif_read_clear',
      '{"persist":' + (persist ? 'true' : 'false') + '}'
    );
    if (rec === null || !readBool(rec, 'ok', false)) {
      return new HarmonyCoreMutationResult(false, null);
    }
    return parseMutationResult(asRecord(rec['value']));
  }
}

export class HarmonyRustSync {
  static callRawOk(cmd: string, argsJson: string): Record<string, Object> | null {
    const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(cmd, argsJson);
    if (rec === null || !readBool(rec, 'ok', false)) {
      return null;
    }
    return rec;
  }

  static callBool(cmd: string, argsJson: string, fallback: boolean = false): boolean {
    const rec: Record<string, Object> | null = HarmonyRustSync.callRawOk(cmd, argsJson);
    if (rec === null) {
      return fallback;
    }
    return readBool(rec, 'value', fallback);
  }

  static callNum(cmd: string, argsJson: string, fallback: number = 0): number {
    const rec: Record<string, Object> | null = HarmonyRustSync.callRawOk(cmd, argsJson);
    if (rec === null) {
      return fallback;
    }
    return readNum(rec, 'value', fallback);
  }

  static callNullableNum(cmd: string, argsJson: string): number | null {
    const rec: Record<string, Object> | null = HarmonyRustSync.callRawOk(cmd, argsJson);
    if (rec === null) {
      return null;
    }
    const val: Object | undefined = rec['value'];
    if (val === null || val === undefined || typeof val !== 'number' || !Number.isFinite(val)) {
      return null;
    }
    return val;
  }

  static callStr(cmd: string, argsJson: string, fallback: string = ''): string {
    const rec: Record<string, Object> | null = HarmonyRustSync.callRawOk(cmd, argsJson);
    if (rec === null) {
      return fallback;
    }
    return readStr(rec, 'value', fallback);
  }

  static callNullableStr(cmd: string, argsJson: string): string | null {
    const rec: Record<string, Object> | null = HarmonyRustSync.callRawOk(cmd, argsJson);
    if (rec === null) {
      return null;
    }
    return readNullableStr(rec, 'value');
  }

  static callObj(cmd: string, argsJson: string): Record<string, Object> | null {
    const rec: Record<string, Object> | null = HarmonyRustSync.callRawOk(cmd, argsJson);
    if (rec === null) {
      return null;
    }
    return asRecord(rec['value']);
  }

  static callArr(cmd: string, argsJson: string): Object[] {
    const rec: Record<string, Object> | null = HarmonyRustSync.callRawOk(cmd, argsJson);
    if (rec === null) {
      return [];
    }
    return asArray(rec['value']);
  }

  static callStrArr(cmd: string, argsJson: string): string[] {
    const raw: Object[] = HarmonyRustSync.callArr(cmd, argsJson);
    const out: string[] = [];
    for (let i = 0; i < raw.length; i++) {
      if (typeof raw[i] === 'string') {
        out.push(raw[i] as string);
      }
    }
    return out;
  }

  static encodeStr(v: string): string {
    return JSON.stringify(v);
  }

  static encodeNullableStr(v: string | null | undefined): string {
    return encodeNullableJsonString(v ?? null);
  }

  static encodeNullableNum(v: number | null | undefined): string {
    if (v === null || v === undefined || !Number.isFinite(v)) {
      return 'null';
    }
    return Math.floor(v).toString();
  }

  static encodeFloat(v: number): string {
    return Number.isFinite(v) ? v.toString() : '0';
  }

  static encodeInt(v: number): string {
    return Number.isFinite(v) ? Math.floor(v).toString() : '0';
  }

  static encodeStrArr(items: string[]): string {
    const parts: string[] = [];
    for (let i = 0; i < items.length; i++) {
      parts.push(JSON.stringify(items[i]));
    }
    return '[' + parts.join(',') + ']';
  }

  static scopedPrefix(): string {
    return '{"scope":"harmony"';
  }

  static readOptNum(rec: Record<string, Object> | null, key: string): number | null {
    if (rec === null) {
      return null;
    }
    const raw: Object | undefined = rec[key];
    if (raw === null || raw === undefined || typeof raw !== 'number' || !Number.isFinite(raw)) {
      return null;
    }
    return raw;
  }

  static readOptStr(rec: Record<string, Object> | null, key: string): string | null {
    return readNullableStr(rec, key);
  }
}
