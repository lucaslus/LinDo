// Single-track reading position store backed by Rust Core `floor_store` (500-entry LRU),
// with one-time lossless migration from legacy localStorage `lindo.reader.positions.v1.*`.
import {
  clearViewedFloorsInRust,
  migrateViewedFloorsInRust,
  recordViewedFloorInRust,
} from "./bootstrap";

const LEGACY_PREFIX = "lindo.reader.positions.v1.";
const MAX_ENTRIES = 500;
const valid = (n: number) => Number.isSafeInteger(n) && n > 0 && n <= 0x7fffffff;
let revision = 0;

function normalizeOwner(owner: string | number | null | undefined): string {
  if (typeof owner === "number") {
    return valid(owner) ? String(owner) : "";
  }
  return String(owner ?? "").trim().toLowerCase();
}

export function clearTopicPositions(owner?: string) {
  revision++;
  try {
    for (const key of Object.keys(localStorage)) {
      if (key.startsWith(LEGACY_PREFIX)) localStorage.removeItem(key);
    }
  } catch {
    /* Private browsing. */
  }
  void clearViewedFloorsInRust(owner);
}

function parseEncodedFloors(encoded?: string): Array<[number, number]> {
  const out: Array<[number, number]> = [];
  const raw = (encoded || "").trim();
  if (!raw) return out;
  for (const token of raw.split(",")) {
    const idx = token.indexOf(":");
    if (idx <= 0) continue;
    const tid = Number(token.slice(0, idx).trim());
    const floor = Number(token.slice(idx + 1).trim());
    if (valid(tid) && valid(floor)) {
      out.push([tid, floor]);
    }
  }
  return out.slice(-MAX_ENTRIES);
}

function encodeFloors(entries: Map<number, number>): string {
  const parts: string[] = [];
  entries.forEach((floor, tid) => {
    if (valid(tid) && valid(floor)) parts.push(`${tid}:${floor}`);
  });
  return parts.join(",");
}

export function createTopicPositions(
  owner: string | number | null | undefined,
  initialEncodedFromRust?: string,
  legacyNumericUserId?: number | null
) {
  const ownerKey = normalizeOwner(owner);
  const enabled = ownerKey.length > 0;
  const entries = new Map<number, number>();
  const pendingWrites = new Map<number, { floor: number; explicit: boolean }>();
  let version = revision;
  let timer: ReturnType<typeof setTimeout> | undefined;

  function checkReset() {
    if (version === revision) return;
    entries.clear();
    pendingWrites.clear();
    version = revision;
  }

  if (enabled) {
    // 1) One-time migration from legacy localStorage (older baseline; Rust Core entries override it).
    const legacyKeys: string[] = [];
    if (legacyNumericUserId != null && valid(legacyNumericUserId)) {
      legacyKeys.push(LEGACY_PREFIX + legacyNumericUserId);
    }
    if (typeof owner === "number" && valid(owner)) {
      const k = LEGACY_PREFIX + owner;
      if (!legacyKeys.includes(k)) legacyKeys.push(k);
    }
    const migratedPairs: Array<[number, number]> = [];
    try {
      for (const lkey of legacyKeys) {
        const raw = localStorage.getItem(lkey);
        if (!raw) continue;
        const saved = JSON.parse(raw);
        if (Array.isArray(saved)) {
          for (const row of saved.slice(-MAX_ENTRIES)) {
            if (Array.isArray(row) && valid(row[0]) && valid(row[1]) && row[1] > 1) {
              entries.set(row[0], row[1]);
              migratedPairs.push([row[0], row[1]]);
            }
          }
        }
        if (initialEncodedFromRust !== undefined) {
          localStorage.removeItem(lkey);
        }
      }
    } catch {
      /* Corrupt or unavailable legacy storage is non-fatal. */
    }

    // 2) Hydrate authoritative Rust Core entries (always newer than legacy localStorage).
    for (const [tid, floor] of parseEncodedFloors(initialEncodedFromRust)) {
      entries.delete(tid);
      entries.set(tid, floor);
    }
    while (entries.size > MAX_ENTRIES) {
      entries.delete(entries.keys().next().value!);
    }

    // 3) Push migrated legacy pairs into Rust Core once.
    if (migratedPairs.length > 0 && initialEncodedFromRust !== undefined) {
      const encoded = migratedPairs.map(([t, f]) => `${t}:${f}`).join(",");
      void migrateViewedFloorsInRust(ownerKey, encoded);
    }
  }

  function flush() {
    clearTimeout(timer);
    timer = undefined;
    checkReset();
    if (!enabled || pendingWrites.size === 0) return;
    const batch = Array.from(pendingWrites.entries());
    pendingWrites.clear();
    for (const [id, { floor, explicit }] of batch) {
      void recordViewedFloorInRust(ownerKey, id, floor, explicit);
    }
    // Keep legacy localStorage in sync ONLY when instantiated in standalone unit tests without Rust bootstrap.
    if (initialEncodedFromRust === undefined && typeof owner === "number" && valid(owner)) {
      try {
        const pairs: Array<[number, number]> = [];
        entries.forEach((f, tid) => {
          if (f > 1) pairs.push([tid, f]);
        });
        localStorage.setItem(LEGACY_PREFIX + owner, JSON.stringify(pairs));
      } catch {
        /* Ignore storage errors. */
      }
    }
  }

  return {
    get(id: number): number | undefined {
      checkReset();
      if (!enabled || !valid(id)) return undefined;
      const value = entries.get(id);
      if (value !== undefined) {
        entries.delete(id);
        entries.set(id, value);
      }
      return value;
    },
    /**
     * Records a viewed floor into the 500-entry LRU.
     * LD-225 invariant: passive `#1` (`floor <= 1 && !explicit`) is a strict NO-OP so opening a
     * topic never wipes an existing `>1` floor or poisons `serverLastRead` fallback.
     * Only explicit user navigation/scrolling back to `#1` (`explicit === true`) records `1`.
     */
    record(id: number, floor: number, explicit = false) {
      checkReset();
      if (!enabled || !valid(id) || !valid(floor)) return;
      if (floor <= 1 && !explicit) return;
      const prev = entries.get(id);
      if (prev === floor) {
        entries.delete(id);
        entries.set(id, floor);
        return;
      }
      entries.delete(id);
      entries.set(id, floor);
      while (entries.size > MAX_ENTRIES) {
        entries.delete(entries.keys().next().value!);
      }
      pendingWrites.set(id, { floor, explicit });
      timer ??= setTimeout(flush, 450);
    },
    exportEncoded(): string {
      checkReset();
      return encodeFloors(entries);
    },
    flush,
  };
}

interface Navigation {
  floor?: number | null;
  focusFooter?: boolean;
  resumeTab?: boolean;
  rememberReadingFloor?: boolean;
  inPlace?: boolean;
  onlyOp?: boolean;
  summary?: boolean;
  filterSwitch?: boolean;
  forceRefresh?: boolean;
}

function clampResumeFloor(floor: number, highestPostNumber?: number | null): number | null {
  const clamped =
    highestPostNumber && highestPostNumber > 1
      ? Math.max(1, Math.min(highestPostNumber, floor))
      : Math.max(1, floor);
  return clamped > 1 ? clamped : null;
}

/**
 * Mirrors Rust Core `resolve_topic_open_floor`:
 * explicit floor > focusFooter > openTabFloor > localLastViewedFloor (1 = explicit top) > serverLastReadFloor.
 */
export function chooseResumeFloor(
  options: Navigation | undefined,
  tab?: number,
  saved?: number,
  serverLastRead?: number | null,
  highestPostNumber?: number | null
): number | null {
  if (options?.floor != null) return options.floor;
  if (options?.focusFooter) return 1;
  if (
    options?.inPlace ||
    options?.forceRefresh ||
    options?.filterSwitch ||
    options?.onlyOp ||
    options?.summary
  ) {
    return null;
  }
  if (tab && tab > 1) {
    return clampResumeFloor(tab, highestPostNumber);
  }
  if (options?.rememberReadingFloor === false) {
    return null;
  }
  if (saved != null) {
    if (saved <= 1) return null;
    return clampResumeFloor(saved, highestPostNumber);
  }
  if (serverLastRead != null && serverLastRead > 1) {
    return clampResumeFloor(serverLastRead, highestPostNumber);
  }
  return null;
}
