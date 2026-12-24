// @contract
// Owned state:    markReadDraining, markReadNotBefore, markReadTimer, markReadEpoch (read ledger delegated to Rust lindo-core)
// Inputs/Events:  ensureOwner, acknowledgeLocal, acknowledgeAll, enqueue, resume, overlayReadStates, resolveAuthoritativeUnreadCount, clear
// Forbidden:      UI imports, DiscourseClient direct import, duplicating Rust notif_read_* coordinator state
// Log tag:        [harmony.cache.notif_read]
// Targeted test:  node scripts/test-harmony-regressions.cjs

import { asArray, NotificationItem, readBool } from '../../model/LinuxDoModels';
import { ArkWebApiBridge } from '../ArkWebApiBridge';
import { HarmonyRustSync } from '../LindoCoreSyncDispatcher';
import { NetworkPolicyEngine } from '../NetworkPolicyEngine';
import { ApiResult } from './DiscourseClientModels';

/**
 * 通知本地已读队列薄适配层：
 * - 所有 `notif_read_*` 命令均作用于 Rust `lindo-core` 的单一进程全局协调器 `global_notification_read_coordinator()`；
 * - 统一透传 `HarmonyRustSync.scopedPrefix()`（`"scope":"harmony"`），其中 `ensureOwner` / `clear` / `restoreLedger`
 *   会在所有权或账本变更时同步重置 Harmony scope 下的 `forum_unread` 缓存，避免切号残留未读角标。
 */
export class NotificationReadQueue {
  private static readonly POST_FLOOR_READABLE_NOTIF_TYPES: Set<number> = new Set<number>([
    1, 2, 3, 6, 7, 9, 15, 17, 36, 37, 38, 801, 802
  ]);

  private static markReadDraining: boolean = false;
  private static markReadNotBefore: number = 0;
  private static markReadTimer: number = -1;
  private static markReadEpoch: number = 0;
  static onPersist: ((encoded: string) => void) | null = null;

  private static scopedPayload(extraFields: string = ''): string {
    return extraFields.length > 0
      ? (HarmonyRustSync.scopedPrefix() + ',' + extraFields + '}')
      : (HarmonyRustSync.scopedPrefix() + '}');
  }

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
    const cb: ((encoded: string) => void) | null = NotificationReadQueue.onPersist;
    if (cb === null) {
      return;
    }
    try {
      cb(exported);
    } catch (_err) {
      // isolate persistence errors
    }
  }

  static snapshotPendingIds(): number[] {
    const raw: Object[] = HarmonyRustSync.callArr(
      'notif_read_snapshot_pending',
      NotificationReadQueue.scopedPayload()
    );
    const out: number[] = [];
    for (let i = 0; i < raw.length; i++) {
      const val: Object = raw[i];
      if (typeof val === 'number' && Number.isFinite(val) && val > 0) {
        out.push(Math.floor(val));
      }
    }
    return out;
  }

  static get pendingMarkReadQueue(): number[] {
    return NotificationReadQueue.snapshotPendingIds();
  }

  static ensureOwner(username: string): void {
    const clean: string = username.trim().toLowerCase();
    const res: Record<string, Object> | null = HarmonyRustSync.callObj(
      'notif_read_ensure_owner',
      NotificationReadQueue.scopedPayload(
        '"username":' + HarmonyRustSync.encodeNullableStr(clean.length > 0 ? clean : null)
      )
    );
    NotificationReadQueue.persistIfChanged(res, true);
  }

  static clear(persist: boolean = false): void {
    NotificationReadQueue.markReadEpoch += 1;
    NotificationReadQueue.markReadNotBefore = 0;
    if (NotificationReadQueue.markReadTimer >= 0) {
      clearTimeout(NotificationReadQueue.markReadTimer);
      NotificationReadQueue.markReadTimer = -1;
    }
    const res: Record<string, Object> | null = HarmonyRustSync.callObj(
      'notif_read_clear',
      NotificationReadQueue.scopedPayload('"persist":' + (persist ? 'true' : 'false'))
    );
    if (persist && res !== null && NotificationReadQueue.onPersist !== null) {
      const exported: string | null = HarmonyRustSync.readOptStr(res, 'exported');
      if (exported !== null) {
        try {
          NotificationReadQueue.onPersist(exported);
        } catch (_err) {
          // isolate persistence errors
        }
      }
    }
  }

  static acknowledgeLocal(notificationId: number, wasUnreadOnServer: boolean = true): boolean {
    if (notificationId <= 0) {
      return false;
    }
    const res: Record<string, Object> | null = HarmonyRustSync.callObj(
      'notif_read_ack_single',
      NotificationReadQueue.scopedPayload(
        '"id":' + HarmonyRustSync.encodeInt(notificationId) +
          ',"wasUnreadOnServer":' + (wasUnreadOnServer ? 'true' : 'false')
      )
    );
    NotificationReadQueue.persistIfChanged(res);
    return readBool(res, 'added', false);
  }

  static acknowledgeAll(knownIds: number[]): void {
    const encodedIds: string[] = [];
    for (let i = 0; i < knownIds.length; i++) {
      if (knownIds[i] > 0 && Number.isFinite(knownIds[i])) {
        encodedIds.push(Math.floor(knownIds[i]).toString());
      }
    }
    const res: Record<string, Object> | null = HarmonyRustSync.callObj(
      'notif_read_ack_all',
      NotificationReadQueue.scopedPayload('"knownIds":[' + encodedIds.join(',') + ']')
    );
    NotificationReadQueue.persistIfChanged(res);
  }

  static isLocallyRead(notificationId: number): boolean {
    if (notificationId <= 0) {
      return false;
    }
    return HarmonyRustSync.callBool(
      'notif_read_is_locally_read',
      NotificationReadQueue.scopedPayload('"id":' + HarmonyRustSync.encodeInt(notificationId))
    );
  }

  static adjustExternalServerUnreadCount(serverReportedUnread: number): number {
    return Math.max(0, Math.floor(HarmonyRustSync.callNum(
      'notif_read_adjust_unread',
      NotificationReadQueue.scopedPayload('"serverReportedUnread":' + HarmonyRustSync.encodeInt(serverReportedUnread)),
      Math.max(0, Math.floor(serverReportedUnread))
    )));
  }

  static exportLedger(): string {
    return HarmonyRustSync.callStr('notif_read_export', NotificationReadQueue.scopedPayload(), '');
  }

  static restoreLedger(encoded: string): boolean {
    return HarmonyRustSync.callBool(
      'notif_read_restore',
      NotificationReadQueue.scopedPayload('"encoded":' + HarmonyRustSync.encodeStr(encoded))
    );
  }

  static isAutoReadableByFloor(item: NotificationItem): boolean {
    return item.topicId > 0 &&
      item.postNumber > 0 &&
      item.count <= 1 &&
      NotificationReadQueue.POST_FLOOR_READABLE_NOTIF_TYPES.has(item.notificationType);
  }

  static enqueue(
    notificationId: number,
    markNotificationRead: (id: number, isBackground: boolean) => Promise<ApiResult<boolean>>
  ): void {
    if (notificationId <= 0) {
      return;
    }
    NotificationReadQueue.acknowledgeLocal(notificationId, true);
    if (!NotificationReadQueue.markReadDraining) {
      NotificationReadQueue.drain(markNotificationRead);
    }
  }

  static resume(
    markNotificationRead: (id: number, isBackground: boolean) => Promise<ApiResult<boolean>>
  ): void {
    if (NotificationReadQueue.snapshotPendingIds().length > 0 && ArkWebApiBridge.shared().isAppInForeground()) {
      NotificationReadQueue.drain(markNotificationRead);
    }
  }

  private static pendingReadDelay(): number {
    const bridge: ArkWebApiBridge = ArkWebApiBridge.shared();
    return Math.max(0, NotificationReadQueue.markReadNotBefore - Date.now(),
      NetworkPolicyEngine.getServerRateLimitRemainingMs(),
      NetworkPolicyEngine.getBackgroundReadWaitRemainingMs(), bridge.getPostVerifyBackgroundQuietRemainingMs(),
      bridge.getBackgroundChallengeCooldownUntilMs() - Date.now());
  }

  private static async drain(
    markNotificationRead: (id: number, isBackground: boolean) => Promise<ApiResult<boolean>>
  ): Promise<void> {
    const pendingBefore: number[] = NotificationReadQueue.snapshotPendingIds();
    if (NotificationReadQueue.markReadDraining || pendingBefore.length === 0 ||
      !ArkWebApiBridge.shared().isAppInForeground()) {
      return;
    }
    if (NotificationReadQueue.markReadTimer >= 0) {
      clearTimeout(NotificationReadQueue.markReadTimer);
      NotificationReadQueue.markReadTimer = -1;
    }
    NotificationReadQueue.markReadDraining = true;
    const epoch: number = NotificationReadQueue.markReadEpoch;
    let retryDelay: number = 350;
    try {
      if (NotificationReadQueue.pendingReadDelay() > 0 || NetworkPolicyEngine.shouldBlockBackgroundForRateLimit() ||
        ArkWebApiBridge.shared().isBackgroundChallengeCooldownActive()) {
        retryDelay = 3000;
        return;
      }
      const id: number = pendingBefore[0];
      const res: ApiResult<boolean> = await markNotificationRead(id, true);
      if (epoch !== NotificationReadQueue.markReadEpoch) {
        return;
      }
      if (!res.ok && (res.challengeRequired || res.status === 429 || res.status === 0 || res.status >= 500)) {
        retryDelay = 15000;
        NotificationReadQueue.markReadNotBefore = Date.now() + retryDelay;
        return;
      }
      if (res.ok) {
        const confirmRes: Record<string, Object> | null = HarmonyRustSync.callObj(
          'notif_read_confirm_server',
          NotificationReadQueue.scopedPayload('"id":' + HarmonyRustSync.encodeInt(id))
        );
        NotificationReadQueue.persistIfChanged(confirmRes);
      } else {
        const discardRes: Record<string, Object> | null = HarmonyRustSync.callObj(
          'notif_read_discard_pending',
          NotificationReadQueue.scopedPayload('"id":' + HarmonyRustSync.encodeInt(id))
        );
        NotificationReadQueue.persistIfChanged(discardRes);
      }
    } finally {
      NotificationReadQueue.markReadDraining = false;
      if (NotificationReadQueue.snapshotPendingIds().length > 0 && ArkWebApiBridge.shared().isAppInForeground()) {
        NotificationReadQueue.markReadTimer = setTimeout(() => {
          NotificationReadQueue.markReadTimer = -1;
          NotificationReadQueue.drain(markNotificationRead);
        }, Math.max(retryDelay, NotificationReadQueue.pendingReadDelay() + 100));
      }
    }
  }

  static overlayReadStates(
    items: NotificationItem[],
    confirmedFloorMap: Map<number, number>,
    markNotificationRead: (id: number, isBackground: boolean) => Promise<ApiResult<boolean>>,
    fromAuthoritativeServerPayload: boolean = true,
    isAuthoritativePageZero: boolean = false,
    pageSizeLimit: number = 60
  ): NotificationItem[] {
    if (items.length === 0) {
      return items;
    }
    const itemsJson: string[] = [];
    for (let i = 0; i < items.length; i++) {
      const item: NotificationItem = items[i];
      const confirmedFloor: number = (!item.read && NotificationReadQueue.isAutoReadableByFloor(item))
        ? (confirmedFloorMap.get(item.topicId) ?? 0)
        : 0;
      itemsJson.push(
        '{"id":' + HarmonyRustSync.encodeInt(item.id) +
          ',"notificationType":' + HarmonyRustSync.encodeInt(item.notificationType) +
          ',"read":' + (item.read ? 'true' : 'false') +
          ',"topicId":' + HarmonyRustSync.encodeInt(item.topicId) +
          ',"postNumber":' + HarmonyRustSync.encodeInt(item.postNumber) +
          ',"count":' + HarmonyRustSync.encodeInt(item.count) +
          ',"confirmedTopicFloor":' + HarmonyRustSync.encodeInt(confirmedFloor) + '}'
      );
    }
    const res: Record<string, Object> | null = HarmonyRustSync.callObj(
      'notif_read_overlay',
      NotificationReadQueue.scopedPayload(
        '"fromAuthoritativeServerPayload":' + (fromAuthoritativeServerPayload ? 'true' : 'false') +
          ',"isAuthoritativePageZero":' + (isAuthoritativePageZero ? 'true' : 'false') +
          ',"pageSizeLimit":' + HarmonyRustSync.encodeInt(pageSizeLimit) +
          ',"items":[' + itemsJson.join(',') + ']'
      )
    );
    NotificationReadQueue.persistIfChanged(res);
    const flags: Object[] = res !== null ? asArray(res['readFlags']) : [];
    const out: NotificationItem[] = [];
    for (let i = 0; i < items.length; i++) {
      const item: NotificationItem = items[i];
      const nextRead: boolean = i < flags.length && typeof flags[i] === 'boolean'
        ? (flags[i] as boolean)
        : item.read;
      if (nextRead && !item.read) {
        const clone: NotificationItem = new NotificationItem();
        clone.id = item.id;
        clone.notificationType = item.notificationType;
        clone.read = true;
        clone.createdAtIso = item.createdAtIso;
        clone.topicId = item.topicId;
        clone.postNumber = item.postNumber;
        clone.slug = item.slug;
        clone.fancyTitle = item.fancyTitle;
        clone.actorUsername = item.actorUsername;
        clone.actingAvatarTemplate = item.actingAvatarTemplate;
        clone.displayExcerpt = item.displayExcerpt;
        clone.reactionIcon = item.reactionIcon;
        clone.count = item.count;
        clone.badgeId = item.badgeId;
        clone.badgeName = item.badgeName;
        clone.chatChannelId = item.chatChannelId;
        clone.chatMessageId = item.chatMessageId;
        clone.groupName = item.groupName;
        clone.customActionLabel = item.customActionLabel;
        out.push(clone);
      } else {
        out.push(item);
      }
    }
    if (NotificationReadQueue.snapshotPendingIds().length > 0 && NotificationReadQueue.pendingReadDelay() === 0) {
      NotificationReadQueue.drain(markNotificationRead);
    }
    return out;
  }

  static resolveAuthoritativeUnreadCount(
    pageZeroItems: NotificationItem[],
    previousCachedCount: number,
    pageSizeLimit: number = 60
  ): number {
    const flags: string[] = [];
    for (let i = 0; i < pageZeroItems.length; i++) {
      flags.push(pageZeroItems[i].read ? 'true' : 'false');
    }
    return Math.max(0, Math.floor(HarmonyRustSync.callNum(
      'notif_read_resolve_unread',
      NotificationReadQueue.scopedPayload(
        '"readFlags":[' + flags.join(',') + ']' +
          ',"previousCachedCount":' + HarmonyRustSync.encodeInt(previousCachedCount) +
          ',"pageSizeLimit":' + HarmonyRustSync.encodeInt(pageSizeLimit)
      ),
      Math.max(0, Math.floor(previousCachedCount))
    )));
  }
}
