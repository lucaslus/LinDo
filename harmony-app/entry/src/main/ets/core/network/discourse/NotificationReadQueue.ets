// @contract
// Owned state:    locallyReadNotifIds, pendingMarkReadQueue, pendingMarkReadSet, markReadDraining, markReadNotBefore, markReadTimer, markReadEpoch
// Inputs/Events:  acknowledgeLocal, acknowledgeAll, enqueueAutoMark, resume, overlayReadStates, resolveAuthoritativeUnreadCount, clear
// Forbidden:      UI imports, DiscourseClient direct import
// Log tag:        [harmony.cache.notif_read]
// Targeted test:  node scripts/test-harmony-regressions.cjs

import { NotificationItem } from '../../model/LinuxDoModels';
import { ArkWebApiBridge } from '../ArkWebApiBridge';
import { NetworkPolicyEngine } from '../NetworkPolicyEngine';
import { ApiResult } from './DiscourseClientModels';

export class NotificationReadQueue {
  private static readonly MAX_LOCAL_READ_NOTIF_IDS: number = 1000;
  private static readonly POST_FLOOR_READABLE_NOTIF_TYPES: Set<number> = new Set<number>([
    1, 2, 3, 6, 9, 15, 17, 36, 37, 38, 801, 802
  ]);

  static locallyReadNotifIds: Set<number> = new Set<number>();
  static pendingMarkReadQueue: number[] = [];
  private static pendingMarkReadSet: Set<number> = new Set<number>();
  private static markReadDraining: boolean = false;
  private static markReadNotBefore: number = 0;
  private static markReadTimer: number = -1;
  private static markReadEpoch: number = 0;

  static clear(): void {
    NotificationReadQueue.locallyReadNotifIds.clear();
    NotificationReadQueue.pendingMarkReadQueue = [];
    NotificationReadQueue.pendingMarkReadSet.clear();
    NotificationReadQueue.markReadEpoch += 1;
    NotificationReadQueue.markReadNotBefore = 0;
    if (NotificationReadQueue.markReadTimer >= 0) {
      clearTimeout(NotificationReadQueue.markReadTimer);
      NotificationReadQueue.markReadTimer = -1;
    }
  }

  private static addBoundedLocalReadNotifId(id: number): boolean {
    if (id <= 0) {
      return false;
    }
    if (NotificationReadQueue.locallyReadNotifIds.has(id)) {
      return false;
    }
    NotificationReadQueue.locallyReadNotifIds.add(id);
    while (NotificationReadQueue.locallyReadNotifIds.size > NotificationReadQueue.MAX_LOCAL_READ_NOTIF_IDS) {
      const oldest: number | undefined = NotificationReadQueue.locallyReadNotifIds.values().next().value;
      if (oldest === undefined) {
        break;
      }
      NotificationReadQueue.locallyReadNotifIds.delete(oldest);
    }
    return true;
  }

  static acknowledgeLocal(notificationId: number): void {
    NotificationReadQueue.addBoundedLocalReadNotifId(notificationId);
  }

  static acknowledgeAll(knownIds: number[]): void {
    for (let i = 0; i < knownIds.length; i++) {
      NotificationReadQueue.addBoundedLocalReadNotifId(knownIds[i]);
    }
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
    if (notificationId <= 0 || NotificationReadQueue.pendingMarkReadSet.has(notificationId)) {
      return;
    }
    if (NotificationReadQueue.pendingMarkReadQueue.length >= 60) {
      return;
    }
    NotificationReadQueue.pendingMarkReadSet.add(notificationId);
    NotificationReadQueue.pendingMarkReadQueue.push(notificationId);
    if (!NotificationReadQueue.markReadDraining) {
      NotificationReadQueue.drain(markNotificationRead);
    }
  }

  static resume(
    markNotificationRead: (id: number, isBackground: boolean) => Promise<ApiResult<boolean>>
  ): void {
    if (NotificationReadQueue.pendingMarkReadQueue.length > 0 && ArkWebApiBridge.shared().isAppInForeground()) {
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
    if (NotificationReadQueue.markReadDraining || NotificationReadQueue.pendingMarkReadQueue.length === 0 ||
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
      const id: number = NotificationReadQueue.pendingMarkReadQueue[0];
      const res: ApiResult<boolean> = await markNotificationRead(id, true);
      if (epoch !== NotificationReadQueue.markReadEpoch) {
        return;
      }
      if (!res.ok && (res.challengeRequired || res.status === 429 || res.status === 0 || res.status >= 500)) {
        retryDelay = 15000;
        NotificationReadQueue.markReadNotBefore = Date.now() + retryDelay;
        return;
      }
      NotificationReadQueue.pendingMarkReadQueue.shift();
      NotificationReadQueue.pendingMarkReadSet.delete(id);
      if (!res.ok) {
        NotificationReadQueue.locallyReadNotifIds.delete(id);
      }
    } finally {
      NotificationReadQueue.markReadDraining = false;
      if (NotificationReadQueue.pendingMarkReadQueue.length > 0 && ArkWebApiBridge.shared().isAppInForeground()) {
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
    markNotificationRead: (id: number, isBackground: boolean) => Promise<ApiResult<boolean>>
  ): NotificationItem[] {
    if (items.length === 0) {
      return items;
    }
    if (NotificationReadQueue.pendingMarkReadQueue.length > 0 && NotificationReadQueue.pendingReadDelay() === 0) {
      NotificationReadQueue.drain(markNotificationRead);
    }
    const out: NotificationItem[] = [];
    for (let i = 0; i < items.length; i++) {
      const item: NotificationItem = items[i];
      if (item.read) {
        out.push(item);
        continue;
      }
      const readLocally: boolean = NotificationReadQueue.locallyReadNotifIds.has(item.id);
      const confirmedFloor: number = confirmedFloorMap.get(item.topicId) ?? 0;
      const readByFloor: boolean = NotificationReadQueue.isAutoReadableByFloor(item) &&
        confirmedFloor >= item.postNumber;
      if (readLocally || readByFloor) {
        const newlyAdded: boolean = NotificationReadQueue.addBoundedLocalReadNotifId(item.id);
        if (readByFloor && newlyAdded) {
          NotificationReadQueue.enqueue(item.id, markNotificationRead);
        }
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
    return out;
  }

  static resolveAuthoritativeUnreadCount(
    pageZeroItems: NotificationItem[],
    previousCachedCount: number,
    pageSizeLimit: number = 60
  ): number {
    let pageUnread: number = 0;
    for (let i = 0; i < pageZeroItems.length; i++) {
      if (!pageZeroItems[i].read) {
        pageUnread += 1;
      }
    }
    if (pageZeroItems.length < pageSizeLimit || pageUnread < pageZeroItems.length) {
      return pageUnread;
    }
    return Math.max(Math.max(0, previousCachedCount), pageUnread);
  }
}
