// @contract
// Owned state:    none (thin single-track ArkTS adapter delegating floor LRU & resolution to Rust lindo-core)
// Inputs/Events:  record, get, remove, clear, exportEncoded, restore, flushPendingPersist, resolveTopicOpenFloor
// Forbidden:      duplicating Rust floor LRU or 7-step open floor resolution in ArkTS
// Log tag:        [harmony.floor_store]
// Targeted test:  node scripts/test-harmony-regressions.cjs

import { HarmonyRustSync } from '../network/LindoCoreSyncDispatcher';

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
  static onPersist: ((encoded: string) => void) | null = null;

  static record(topicId: number, floor: number, explicit: boolean = true): boolean {
    return HarmonyRustSync.callBool(
      'ug_floor_record',
      HarmonyRustSync.scopedPrefix() +
        ',"topicId":' + HarmonyRustSync.encodeInt(topicId) +
        ',"floor":' + HarmonyRustSync.encodeInt(floor) +
        ',"touchOnSame":true' +
        ',"explicit":' + (explicit ? 'true' : 'false') + '}'
    );
  }

  static get(topicId: number): number {
    const val: number | null = HarmonyRustSync.callNullableNum(
      'ug_floor_get',
      HarmonyRustSync.scopedPrefix() + ',"topicId":' + HarmonyRustSync.encodeInt(topicId) + '}'
    );
    return val !== null ? Math.floor(val) : 0;
  }

  static remove(topicId: number, persistNow: boolean = false): void {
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
  }

  static clear(persist: boolean = true): void {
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
  }

  static exportEncoded(): string {
    return HarmonyRustSync.callStr(
      'ug_floor_export',
      HarmonyRustSync.scopedPrefix() + '}'
    );
  }

  static restore(encoded: string): void {
    HarmonyRustSync.callBool(
      'ug_floor_restore',
      HarmonyRustSync.scopedPrefix() + ',"encoded":' + HarmonyRustSync.encodeStr(encoded) + '}'
    );
  }

  static flushPendingPersist(): void {
    const res: Record<string, Object> | null = HarmonyRustSync.callObj(
      'ug_floor_flush_persist',
      HarmonyRustSync.scopedPrefix() + '}'
    );
    const persisted: string | null = HarmonyRustSync.readOptStr(res, 'persisted');
    if (persisted !== null && TopicLastViewedFloorStore.onPersist !== null) {
      TopicLastViewedFloorStore.onPersist(persisted);
    }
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
    if (res === null) {
      return new TopicOpenFloorResolution(explicitTargetFloor > 0 ? Math.floor(explicitTargetFloor) : 0, false);
    }
    const targetRaw: number | null = HarmonyRustSync.readOptNum(res, 'targetFloor');
    const targetFloor: number = targetRaw !== null ? Math.floor(targetRaw) : 0;
    const resumed: boolean = res['resumedFromHistory'] === true;
    return new TopicOpenFloorResolution(targetFloor, resumed);
  }
}
