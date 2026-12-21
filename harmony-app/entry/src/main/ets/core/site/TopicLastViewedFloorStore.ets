import { asRecord, readStr } from '../model/LinuxDoModels';
import { HarmonyRustSync, LindoCoreSyncDispatcher } from '../network/LindoCoreSyncDispatcher';

/**
 * 1:1 复刻 Android v1.1.58 `TopicLastViewedFloorStore.kt`：
 * - 500 条访问顺序 LRU，按话题 ID 记录用户最后停留在的楼层号（`>= 1`）；
 * - 紧凑序列化格式 `"tid:floor,..."`（如 `"101:42,202:1"`），多账号各自独立快照并在登出时清理；
 * - 精确复刻 `resolveTopicOpenFloor` 7 级优先级与 `clampResumeFloor` 边界钳制规则。
 */

export class TopicOpenFloorResolution {
  targetFloor: number;
  resumedFromHistory: boolean;

  constructor(targetFloor: number, resumedFromHistory: boolean) {
    this.targetFloor = targetFloor;
    this.resumedFromHistory = resumedFromHistory;
  }
}

export class TopicLastViewedFloorStore {
  static readonly MAX_ENTRIES: number = 500;
  private static entries: Map<number, number> = new Map<number, number>();
  private static dirty: boolean = false;
  static onPersist: ((encoded: string) => void) | null = null;

  static record(topicId: number, floor: number): boolean {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      return HarmonyRustSync.callBool(
        'ug_floor_record',
        HarmonyRustSync.scopedPrefix() +
          ',"topicId":' + HarmonyRustSync.encodeInt(topicId) +
          ',"floor":' + HarmonyRustSync.encodeInt(floor) +
          ',"touchOnSame":true}'
      );
    }
    if (topicId <= 0 || floor < 1) {
      return false;
    }
    const normalizedFloor: number = Math.floor(floor);
    const existing: number | undefined = TopicLastViewedFloorStore.entries.get(topicId);
    if (existing === normalizedFloor) {
      // Refresh LRU order only when not already most-recent, avoiding needless dirty writes
      TopicLastViewedFloorStore.entries.delete(topicId);
      TopicLastViewedFloorStore.entries.set(topicId, normalizedFloor);
      return false;
    }
    if (existing !== undefined) {
      TopicLastViewedFloorStore.entries.delete(topicId);
    }
    TopicLastViewedFloorStore.entries.set(topicId, normalizedFloor);
    while (TopicLastViewedFloorStore.entries.size > TopicLastViewedFloorStore.MAX_ENTRIES) {
      const oldestIter = TopicLastViewedFloorStore.entries.keys().next();
      if (oldestIter.done) {
        break;
      }
      TopicLastViewedFloorStore.entries.delete(oldestIter.value);
    }
    TopicLastViewedFloorStore.dirty = true;
    return true;
  }

  static get(topicId: number): number {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const val: number | null = HarmonyRustSync.callNullableNum(
        'ug_floor_get',
        HarmonyRustSync.scopedPrefix() + ',"topicId":' + HarmonyRustSync.encodeInt(topicId) + '}'
      );
      return val !== null ? Math.floor(val) : 0;
    }
    if (topicId <= 0) {
      return 0;
    }
    const val: number | undefined = TopicLastViewedFloorStore.entries.get(topicId);
    if (val === undefined) {
      return 0;
    }
    // Access-ordered LRU touch
    TopicLastViewedFloorStore.entries.delete(topicId);
    TopicLastViewedFloorStore.entries.set(topicId, val);
    return val;
  }

  static remove(topicId: number, persistNow: boolean = false): void {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const res: Record<string, Object> | null = HarmonyRustSync.callObj(
        'ug_floor_remove',
        HarmonyRustSync.scopedPrefix() +
          ',"topicId":' + HarmonyRustSync.encodeInt(topicId) +
          ',"persistNow":' + (persistNow ? 'true' : 'false') + '}'
      );
      const persisted: string | null = HarmonyRustSync.readOptStr(res, 'persisted');
      if (persisted !== null && TopicLastViewedFloorStore.onPersist !== null) {
        TopicLastViewedFloorStore.onPersist(persisted);
      }
      return;
    }
    if (topicId <= 0) {
      return;
    }
    if (TopicLastViewedFloorStore.entries.delete(topicId)) {
      TopicLastViewedFloorStore.dirty = true;
      if (persistNow) {
        TopicLastViewedFloorStore.flushPendingPersist();
      }
    }
  }

  static clear(persist: boolean = true): void {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const res: Record<string, Object> | null = HarmonyRustSync.callObj(
        'ug_floor_clear',
        HarmonyRustSync.scopedPrefix() + ',"persist":' + (persist ? 'true' : 'false') + '}'
      );
      const persisted: string | null = HarmonyRustSync.readOptStr(res, 'persisted');
      if (TopicLastViewedFloorStore.onPersist !== null) {
        if (persisted !== null) {
          TopicLastViewedFloorStore.onPersist(persisted);
        } else if (persist) {
          TopicLastViewedFloorStore.onPersist('');
        }
      }
      return;
    }
    const hadEntries: boolean = TopicLastViewedFloorStore.entries.size > 0;
    TopicLastViewedFloorStore.entries.clear();
    if (hadEntries || TopicLastViewedFloorStore.dirty) {
      TopicLastViewedFloorStore.dirty = true;
      if (persist) {
        TopicLastViewedFloorStore.flushPendingPersist();
      }
    } else if (persist && TopicLastViewedFloorStore.onPersist !== null) {
      TopicLastViewedFloorStore.onPersist('');
    }
  }

  static exportEncoded(): string {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      return HarmonyRustSync.callStr(
        'ug_floor_export',
        HarmonyRustSync.scopedPrefix() + '}'
      );
    }
    if (TopicLastViewedFloorStore.entries.size === 0) {
      return '';
    }
    const parts: string[] = [];
    TopicLastViewedFloorStore.entries.forEach((floor: number, tid: number) => {
      if (tid > 0 && floor >= 1) {
        parts.push(tid.toString() + ':' + floor.toString());
      }
    });
    return parts.join(',');
  }

  static restore(encoded: string): void {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      HarmonyRustSync.callBool(
        'ug_floor_restore',
        HarmonyRustSync.scopedPrefix() + ',"encoded":' + HarmonyRustSync.encodeStr(encoded) + '}'
      );
      return;
    }
    TopicLastViewedFloorStore.entries.clear();
    TopicLastViewedFloorStore.dirty = false;
    const trimmed: string = encoded.trim();
    if (trimmed.length === 0) {
      return;
    }
    const items: string[] = trimmed.split(',');
    for (let i = 0; i < items.length; i++) {
      const seg: string = items[i].trim();
      if (seg.length === 0) {
        continue;
      }
      const colonIdx: number = seg.indexOf(':');
      if (colonIdx <= 0 || colonIdx >= seg.length - 1) {
        continue;
      }
      const tid: number = Number(seg.substring(0, colonIdx).trim());
      const floor: number = Number(seg.substring(colonIdx + 1).trim());
      if (Number.isFinite(tid) && Number.isFinite(floor) && tid > 0 && floor >= 1) {
        const intTid: number = Math.floor(tid);
        const intFloor: number = Math.floor(floor);
        if (TopicLastViewedFloorStore.entries.has(intTid)) {
          TopicLastViewedFloorStore.entries.delete(intTid);
        }
        TopicLastViewedFloorStore.entries.set(intTid, intFloor);
      }
    }
    while (TopicLastViewedFloorStore.entries.size > TopicLastViewedFloorStore.MAX_ENTRIES) {
      const oldestIter = TopicLastViewedFloorStore.entries.keys().next();
      if (oldestIter.done) {
        break;
      }
      TopicLastViewedFloorStore.entries.delete(oldestIter.value);
    }
  }

  static flushPendingPersist(): void {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const res: Record<string, Object> | null = HarmonyRustSync.callObj(
        'ug_floor_flush_persist',
        HarmonyRustSync.scopedPrefix() + '}'
      );
      const persisted: string | null = HarmonyRustSync.readOptStr(res, 'persisted');
      if (persisted !== null && TopicLastViewedFloorStore.onPersist !== null) {
        TopicLastViewedFloorStore.onPersist(persisted);
      }
      return;
    }
    if (!TopicLastViewedFloorStore.dirty) {
      return;
    }
    TopicLastViewedFloorStore.dirty = false;
    if (TopicLastViewedFloorStore.onPersist !== null) {
      TopicLastViewedFloorStore.onPersist(TopicLastViewedFloorStore.exportEncoded());
    }
  }

  static clampResumeFloor(floor: number, highestPostNumber: number): number {
    if (floor < 1) {
      return 0;
    }
    const intFloor: number = Math.floor(floor);
    const clamped: number = highestPostNumber > 1
      ? Math.max(1, Math.min(intFloor, Math.floor(highestPostNumber)))
      : Math.max(1, intFloor);
    return clamped > 1 ? clamped : 0;
  }

  static resolveTopicOpenFloor(
    explicitTargetFloor: number,
    isManualRetry: boolean,
    bypassCache: boolean,
    openTabFloor: number,
    rememberReadingFloor: boolean,
    localLastViewedFloor: number,
    serverLastReadFloor: number,
    highestPostNumber: number
  ): TopicOpenFloorResolution {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const res: Record<string, Object> | null = HarmonyRustSync.callObj(
        'ug_floor_resolve_open',
        HarmonyRustSync.scopedPrefix() +
          ',"explicitTargetFloor":' + HarmonyRustSync.encodeNullableNum(explicitTargetFloor > 0 ? explicitTargetFloor : null) +
          ',"isManualRetry":' + (isManualRetry ? 'true' : 'false') +
          ',"bypassCache":' + (bypassCache ? 'true' : 'false') +
          ',"openTabFloor":' + HarmonyRustSync.encodeNullableNum(openTabFloor > 1 ? openTabFloor : null) +
          ',"rememberReadingFloor":' + (rememberReadingFloor ? 'true' : 'false') +
          ',"localLastViewedFloor":' + HarmonyRustSync.encodeNullableNum(localLastViewedFloor > 0 ? localLastViewedFloor : null) +
          ',"serverLastReadFloor":' + HarmonyRustSync.encodeNullableNum(serverLastReadFloor > 1 ? serverLastReadFloor : null) +
          ',"topicHighestPostNumber":' + HarmonyRustSync.encodeInt(highestPostNumber) + '}'
      );
      if (res !== null) {
        const targetRaw: number | null = HarmonyRustSync.readOptNum(res, 'targetFloor');
        const targetFloor: number = targetRaw !== null ? Math.floor(targetRaw) : 0;
        const resumed: boolean = res['resumedFromHistory'] === true;
        return new TopicOpenFloorResolution(targetFloor, resumed);
      }
    }
    // 1. 显式楼层跳转（通知、站内链接、引用、回主楼）始终最高优先级
    if (explicitTargetFloor > 0) {
      return new TopicOpenFloorResolution(Math.floor(explicitTargetFloor), false);
    }
    // 2. 手动重试 / 强制无缓存刷新回到顶部
    if (isManualRetry || bypassCache) {
      return new TopicOpenFloorResolution(0, false);
    }
    // 3. 多标签页会话中已打开的楼层位置
    if (openTabFloor > 1) {
      const clampedTab: number = TopicLastViewedFloorStore.clampResumeFloor(openTabFloor, highestPostNumber);
      return new TopicOpenFloorResolution(clampedTab, false);
    }
    // 4. 用户关闭「记住上次查看楼层」时始终从主楼开始
    if (!rememberReadingFloor) {
      return new TopicOpenFloorResolution(0, false);
    }
    // 5. 本地最近停留楼层优先于服务端（显式回到 1 楼可覆盖服务端旧 lastReadPostNumber）
    if (localLastViewedFloor > 0) {
      if (localLastViewedFloor <= 1) {
        return new TopicOpenFloorResolution(0, false);
      }
      const clampedLocal: number = TopicLastViewedFloorStore.clampResumeFloor(localLastViewedFloor, highestPostNumber);
      return new TopicOpenFloorResolution(clampedLocal, clampedLocal > 1);
    }
    // 6. 服务端 last_read_post_number 兜底
    if (serverLastReadFloor > 1) {
      const clampedServer: number = TopicLastViewedFloorStore.clampResumeFloor(serverLastReadFloor, highestPostNumber);
      return new TopicOpenFloorResolution(clampedServer, clampedServer > 1);
    }
    // 7. 默认主楼
    return new TopicOpenFloorResolution(0, false);
  }
}
