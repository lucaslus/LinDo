// @contract
// Owned state:    none (sync N-API command dispatcher to Rust lindo-core)
// Inputs/Events:  dispatchSync
// Forbidden:      blocking network I/O on sync UI thread
// Log tag:        [harmony.core_sync]
// Targeted test:  node scripts/test-harmony-static-gates.mjs

import { asArray, asRecord, readBool, readNum, readStr } from '../model/LinuxDoModels';

export type CoreSyncInvoker = (cmd: string, argsJson: string) => string;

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
    return (v === null || v === undefined) ? 'null' : JSON.stringify(v);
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
