import { asRecord, readBool, readStr } from '../model/LinuxDoModels';
import { LinDoCopy } from '../copy/LinDoCopy';
import { HarmonyRustSync, LindoCoreSyncDispatcher } from './LindoCoreSyncDispatcher';

/**
 * 1:1 复刻 Android v1.1.61 `NetworkHistory.kt` + `ForumProxy` + `SystemDnsClassification` + `FakeIpProbeHistory`。
 * 纯 ArkTS 实现（含纯逻辑 SHA-256 以便宿主 Local Test 直接单测，无外部原生依赖）。
 */

export type SystemDnsClassification = 'FAKE_IP' | 'PUBLIC' | 'UNKNOWN';

const HASH64_RE: RegExp = /^[0-9a-f]{64}$/;

// Pure ArkTS SHA-256 (RFC 6234) so NetworkHistory works deterministically in both runtime and host Local Test.
const SHA256_K: number[] = [
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
  0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

function rotr32(x: number, n: number): number {
  return ((x >>> n) | (x << (32 - n))) >>> 0;
}

function utf8ToBytes(str: string): number[] {
  const out: number[] = [];
  for (let i: number = 0; i < str.length; i++) {
    let code: number = str.charCodeAt(i);
    if (code >= 0xd800 && code <= 0xdbff && i + 1 < str.length) {
      const next: number = str.charCodeAt(i + 1);
      if (next >= 0xdc00 && next <= 0xdfff) {
        code = ((code - 0xd800) << 10) + (next - 0xdc00) + 0x10000;
        i += 1;
      }
    }
    if (code < 0x80) {
      out.push(code);
    } else if (code < 0x800) {
      out.push(0xc0 | (code >> 6), 0x80 | (code & 0x3f));
    } else if (code < 0x10000) {
      out.push(0xe0 | (code >> 12), 0x80 | ((code >> 6) & 0x3f), 0x80 | (code & 0x3f));
    } else {
      out.push(
        0xf0 | (code >> 18),
        0x80 | ((code >> 12) & 0x3f),
        0x80 | ((code >> 6) & 0x3f),
        0x80 | (code & 0x3f)
      );
    }
  }
  return out;
}

export function sha256Hex(input: string): string {
  const msg: number[] = utf8ToBytes(input);
  const bitLenHi: number = Math.floor((msg.length * 8) / 0x100000000) >>> 0;
  const bitLenLo: number = (msg.length * 8) >>> 0;
  msg.push(0x80);
  while ((msg.length % 64) !== 56) {
    msg.push(0);
  }
  msg.push(
    (bitLenHi >>> 24) & 0xff, (bitLenHi >>> 16) & 0xff, (bitLenHi >>> 8) & 0xff, bitLenHi & 0xff,
    (bitLenLo >>> 24) & 0xff, (bitLenLo >>> 16) & 0xff, (bitLenLo >>> 8) & 0xff, bitLenLo & 0xff
  );

  let h0: number = 0x6a09e667;
  let h1: number = 0xbb67ae85;
  let h2: number = 0x3c6ef372;
  let h3: number = 0xa54ff53a;
  let h4: number = 0x510e527f;
  let h5: number = 0x9b05688c;
  let h6: number = 0x1f83d9ab;
  let h7: number = 0x5be0cd19;

  const w: number[] = new Array<number>(64);
  for (let offset: number = 0; offset < msg.length; offset += 64) {
    for (let i: number = 0; i < 16; i++) {
      const idx: number = offset + i * 4;
      w[i] = ((msg[idx] << 24) | (msg[idx + 1] << 16) | (msg[idx + 2] << 8) | msg[idx + 3]) >>> 0;
    }
    for (let i: number = 16; i < 64; i++) {
      const s0: number = (rotr32(w[i - 15], 7) ^ rotr32(w[i - 15], 18) ^ (w[i - 15] >>> 3)) >>> 0;
      const s1: number = (rotr32(w[i - 2], 17) ^ rotr32(w[i - 2], 19) ^ (w[i - 2] >>> 10)) >>> 0;
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) >>> 0;
    }

    let a: number = h0;
    let b: number = h1;
    let c: number = h2;
    let d: number = h3;
    let e: number = h4;
    let f: number = h5;
    let g: number = h6;
    let h: number = h7;

    for (let i: number = 0; i < 64; i++) {
      const S1: number = (rotr32(e, 6) ^ rotr32(e, 11) ^ rotr32(e, 25)) >>> 0;
      const ch: number = ((e & f) ^ ((~e) & g)) >>> 0;
      const temp1: number = (h + S1 + ch + SHA256_K[i] + w[i]) >>> 0;
      const S0: number = (rotr32(a, 2) ^ rotr32(a, 13) ^ rotr32(a, 22)) >>> 0;
      const maj: number = ((a & b) ^ (a & c) ^ (b & c)) >>> 0;
      const temp2: number = (S0 + maj) >>> 0;

      h = g;
      g = f;
      f = e;
      e = (d + temp1) >>> 0;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) >>> 0;
    }

    h0 = (h0 + a) >>> 0;
    h1 = (h1 + b) >>> 0;
    h2 = (h2 + c) >>> 0;
    h3 = (h3 + d) >>> 0;
    h4 = (h4 + e) >>> 0;
    h5 = (h5 + f) >>> 0;
    h6 = (h6 + g) >>> 0;
    h7 = (h7 + h) >>> 0;
  }

  const words: number[] = [h0, h1, h2, h3, h4, h5, h6, h7];
  let hex: string = '';
  for (let i: number = 0; i < words.length; i++) {
    hex += words[i].toString(16).padStart(8, '0');
  }
  return hex;
}

function generateSaltHex(): string {
  const seed: string = `${Date.now()}:${Math.random()}:${Math.random()}:${Math.random()}`;
  return sha256Hex(seed);
}

function parseIpv4Octets(raw: string): number[] | null {
  const clean: string = raw.trim().replace(/^\[/, '').replace(/\]$/, '');
  const parts: string[] = clean.split('.');
  if (parts.length !== 4) {
    return null;
  }
  const out: number[] = [];
  for (let i: number = 0; i < 4; i++) {
    if (!/^\d{1,3}$/.test(parts[i])) {
      return null;
    }
    const n: number = Number(parts[i]);
    if (!Number.isInteger(n) || n < 0 || n > 255) {
      return null;
    }
    out.push(n);
  }
  return out;
}

function parseIpv6FirstHextets(raw: string): number[] | null {
  const clean: string = raw.trim().replace(/^\[/, '').replace(/\]$/, '').split('%')[0];
  if (!clean.includes(':')) {
    return null;
  }
  const halves: string[] = clean.split('::');
  if (halves.length > 2) {
    return null;
  }
  const left: string[] = halves[0].length > 0 ? halves[0].split(':') : [];
  const right: string[] = halves.length === 2 && halves[1].length > 0 ? halves[1].split(':') : [];
  const missing: number = 8 - (left.length + right.length);
  if (halves.length === 1 && left.length !== 8) {
    return null;
  }
  if (halves.length === 2 && missing < 1) {
    return null;
  }
  const full: string[] = [];
  for (let i: number = 0; i < left.length; i++) {
    full.push(left[i]);
  }
  if (halves.length === 2) {
    for (let i: number = 0; i < missing; i++) {
      full.push('0');
    }
    for (let i: number = 0; i < right.length; i++) {
      full.push(right[i]);
    }
  }
  if (full.length !== 8) {
    return null;
  }
  const hextets: number[] = [];
  for (let i: number = 0; i < 8; i++) {
    if (!/^[0-9a-fA-F]{1,4}$/.test(full[i])) {
      return null;
    }
    hextets.push(parseInt(full[i], 16));
  }
  return hextets;
}

/**
 * 1:1 复刻 Android v1.1.61 `SystemDnsClassification.classify`：
 * - 严格仅将 RFC 2544 `198.18.0.0/15` 判定为 `FAKE_IP`（避免误判企业/校园/Docker `172.19.0.0/16`）；
 * - 全部解析结果均为严格公网单播 IPv4/IPv6 才判定为 `PUBLIC`；
 * - 其余情况（空结果、内网地址、非公网保留段、无法解析）均返回 `UNKNOWN`。
 */
export function classifySystemDnsAddresses(addresses: string[]): SystemDnsClassification {
  if (LindoCoreSyncDispatcher.hasInvoker()) {
    const res: string = HarmonyRustSync.callStr(
      'ug_classify_system_dns',
      '{"addresses":' + HarmonyRustSync.encodeStrArr(addresses) + '}',
      'UNKNOWN'
    );
    if (res === 'FAKE_IP' || res === 'PUBLIC' || res === 'UNKNOWN') {
      return res;
    }
  }
  if (!addresses || addresses.length === 0) {
    return 'UNKNOWN';
  }
  let allPublic: boolean = true;
  for (let i: number = 0; i < addresses.length; i++) {
    const raw: string = (addresses[i] ?? '').trim();
    if (raw.length === 0) {
      allPublic = false;
      continue;
    }
    const v4: number[] | null = parseIpv4Octets(raw);
    if (v4 !== null) {
      const a: number = v4[0];
      const b: number = v4[1];
      const c: number = v4[2];
      if (a === 198 && (b === 18 || b === 19)) {
        return 'FAKE_IP';
      }
      const isPublicV4: boolean =
        a >= 1 && a <= 223 &&
        a !== 10 && a !== 127 &&
        !(a === 100 && b >= 64 && b <= 127) &&
        !(a === 169 && b === 254) &&
        !(a === 172 && b >= 16 && b <= 31) &&
        !(a === 192 && (b === 168 || (b === 0 && (c === 0 || c === 2)) || (b === 88 && c === 99))) &&
        !(a === 198 && ((b === 18 || b === 19) || (b === 51 && c === 100))) &&
        !(a === 203 && b === 0 && c === 113);
      if (!isPublicV4) {
        allPublic = false;
      }
      continue;
    }
    const v6: number[] | null = parseIpv6FirstHextets(raw);
    if (v6 !== null) {
      const firstByte: number = (v6[0] >>> 8) & 0xff;
      const secondByte: number = v6[0] & 0xff;
      const thirdByte: number = (v6[1] >>> 8) & 0xff;
      const fourthByte: number = v6[1] & 0xff;
      const isGlobalUnicast: boolean =
        firstByte >= 0x20 && firstByte <= 0x3f &&
        !(firstByte === 0x20 && secondByte === 0x01 && thirdByte === 0x0d && fourthByte === 0xb8);
      if (!isGlobalUnicast) {
        allPublic = false;
      }
      continue;
    }
    allPublic = false;
  }
  return allPublic ? 'PUBLIC' : 'UNKNOWN';
}

/**
 * 1:1 复刻 Android v1.1.61 `FakeIpProbeHistory`：
 * - 持久化假想提示（`provisional`）仅用于桥接冷启动 UNKNOWN，单次 PUBLIC 即覆盖清除；
 * - 实时命中的 `FAKE_IP` 需连续 2 次 `PUBLIC` 才清除，防止软路由单次超时/陈旧缓存抖动。
 */
export class FakeIpProbeHistory {
  private provisional: boolean;
  private detectedState: boolean;
  private consecutivePublic: number = 0;
  private readonly initialProvisional: boolean;
  private rustHandle: number = -1;

  constructor(provisional: boolean = false) {
    this.initialProvisional = provisional;
    this.provisional = provisional;
    this.detectedState = provisional;
    this.ensureRustHandle();
  }

  private ensureRustHandle(): number {
    if (!LindoCoreSyncDispatcher.hasInvoker()) {
      return -1;
    }
    if (this.rustHandle <= 0) {
      this.rustHandle = Math.floor(HarmonyRustSync.callNum(
        'ug_fakeip_create',
        HarmonyRustSync.scopedPrefix() + ',"provisional":' + (this.initialProvisional ? 'true' : 'false') + '}',
        0
      ));
    }
    return this.rustHandle;
  }

  private applyRustSnapshot(snap: Record<string, Object> | null): void {
    if (snap === null) {
      return;
    }
    this.detectedState = readBool(snap, 'detected', this.detectedState);
    const confirmed: boolean = readBool(snap, 'confirmed', !this.provisional);
    this.provisional = !confirmed;
    const awaiting: boolean = readBool(snap, 'awaitingSecondPublic', false);
    this.consecutivePublic = awaiting ? 1 : 0;
  }

  get detected(): boolean {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const handle: number = this.ensureRustHandle();
      if (handle > 0) {
        const snap: Record<string, Object> | null = HarmonyRustSync.callObj(
          'ug_fakeip_snapshot',
          HarmonyRustSync.scopedPrefix() + ',"handle":' + handle.toString() + '}'
        );
        this.applyRustSnapshot(snap);
      }
    }
    return this.detectedState;
  }

  get confirmed(): boolean {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const handle: number = this.ensureRustHandle();
      if (handle > 0) {
        const snap: Record<string, Object> | null = HarmonyRustSync.callObj(
          'ug_fakeip_snapshot',
          HarmonyRustSync.scopedPrefix() + ',"handle":' + handle.toString() + '}'
        );
        this.applyRustSnapshot(snap);
      }
    }
    return !this.provisional;
  }

  get awaitingSecondPublic(): boolean {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const handle: number = this.ensureRustHandle();
      if (handle > 0) {
        const snap: Record<string, Object> | null = HarmonyRustSync.callObj(
          'ug_fakeip_snapshot',
          HarmonyRustSync.scopedPrefix() + ',"handle":' + handle.toString() + '}'
        );
        this.applyRustSnapshot(snap);
      }
    }
    return this.consecutivePublic > 0;
  }

  discardHint(): void {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const handle: number = this.ensureRustHandle();
      if (handle > 0) {
        this.applyRustSnapshot(HarmonyRustSync.callObj(
          'ug_fakeip_discard',
          HarmonyRustSync.scopedPrefix() + ',"handle":' + handle.toString() + '}'
        ));
        return;
      }
    }
    if (this.provisional) {
      this.detectedState = false;
    }
    this.provisional = false;
  }

  observe(result: SystemDnsClassification): void {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const handle: number = this.ensureRustHandle();
      if (handle > 0) {
        this.applyRustSnapshot(HarmonyRustSync.callObj(
          'ug_fakeip_observe',
          HarmonyRustSync.scopedPrefix() +
            ',"handle":' + handle.toString() +
            ',"result":' + HarmonyRustSync.encodeStr(result) + '}'
        ));
        return;
      }
    }
    if (result !== 'UNKNOWN') {
      this.discardHint();
    }
    if (result === 'FAKE_IP') {
      this.detectedState = true;
      this.consecutivePublic = 0;
    } else if (result === 'UNKNOWN') {
      this.consecutivePublic = 0;
    } else {
      if (this.detectedState) {
        this.consecutivePublic += 1;
        if (this.consecutivePublic >= 2) {
          this.detectedState = false;
          this.consecutivePublic = 0;
        }
      }
    }
  }
}

/**
 * 1:1 复刻 Android v1.1.61 `ForumProxy.applies`：
 * 检查系统代理排除列表（`exclusionList`）是否绕过指定主机。
 */
export class ForumProxyMatcher {
  static applies(
    host: string,
    hasHttpProxy: boolean,
    hasSocksProxy: boolean,
    hasPac: boolean,
    exclusions: string[]
  ): boolean {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      return HarmonyRustSync.callBool(
        'ug_forum_proxy_applies',
        '{"host":' + HarmonyRustSync.encodeStr(host) +
          ',"http":' + (hasHttpProxy ? 'true' : 'false') +
          ',"socks":' + (hasSocksProxy ? 'true' : 'false') +
          ',"pac":' + (hasPac ? 'true' : 'false') +
          ',"bypassEntries":' + HarmonyRustSync.encodeStrArr(exclusions) + '}'
      );
    }
    if (!hasHttpProxy && !hasSocksProxy && !hasPac) {
      return false;
    }
    const target: string = host.trim().toLowerCase().replace(/\.+$/, '');
    for (let i: number = 0; i < exclusions.length; i++) {
      const raw: string = (exclusions[i] ?? '').trim();
      if (raw.length === 0) {
        continue;
      }
      const parts: string[] = raw.split(/[|,]/);
      for (let j: number = 0; j < parts.length; j++) {
        const pattern: string = parts[j].trim().toLowerCase();
        if (pattern.length === 0) {
          continue;
        }
        if (pattern === '*') {
          return false;
        }
        if (pattern.startsWith('*.')) {
          const dotSuffix: string = pattern.slice(1);
          const bareDomain: string = pattern.slice(2);
          if (target.endsWith(dotSuffix) || target === bareDomain) {
            return false;
          }
        } else if (pattern.startsWith('*')) {
          if (target.endsWith(pattern.slice(1))) {
            return false;
          }
        } else if (pattern.endsWith('*')) {
          if (target.startsWith(pattern.slice(0, pattern.length - 1))) {
            return false;
          }
        } else if (target === pattern) {
          return false;
        }
      }
    }
    return true;
  }
}

export class NetworkHistoryRecord {
  key: string;
  fake: boolean;
  observed: number;
  echSuccess: boolean | null;

  constructor(key: string, fake: boolean, observed: number, echSuccess: boolean | null = null) {
    this.key = key;
    this.fake = fake;
    this.observed = observed;
    this.echSuccess = echSuccess;
  }

  fresh(atMs: number): boolean {
    return this.observed > 0 && atMs >= this.observed && (atMs - this.observed) < NetworkHistory.TTL_MS;
  }
}

class NetworkHistoryStoreData {
  salt: string;
  entries: NetworkHistoryRecord[];

  constructor(salt: string, entries: NetworkHistoryRecord[]) {
    this.salt = salt;
    this.entries = entries;
  }
}

export class NetworkHistory {
  static readonly TTL_MS: number = 86_400_000;
  static readonly MAX_ENTRIES: number = 16;
  static readonly WRITE_DEBOUNCE_MS: number = 60_000;
  static readonly MAX_RAW_CHARS: number = 16_384;

  private store: NetworkHistoryStoreData;
  private persistFn: (raw: string) => void;
  private readonly initialRaw: string | null;
  private readonly initialNowMs: number;
  private rustHandle: number = -1;

  constructor(raw: string | null, nowMs: number, persist: (raw: string) => void) {
    this.persistFn = persist;
    this.initialRaw = raw;
    this.initialNowMs = nowMs;
    this.store = LindoCoreSyncDispatcher.hasInvoker()
      ? this.emptyStore()
      : this.parseInitialStore(raw, nowMs);
    this.ensureRustHandle();
  }

  private ensureRustHandle(): number {
    if (!LindoCoreSyncDispatcher.hasInvoker()) {
      return -1;
    }
    if (this.rustHandle <= 0) {
      this.rustHandle = Math.floor(HarmonyRustSync.callNum(
        'ug_nethist_create',
        HarmonyRustSync.scopedPrefix() +
          ',"raw":' + HarmonyRustSync.encodeNullableStr(this.initialRaw) +
          ',"nowMs":' + HarmonyRustSync.encodeInt(this.initialNowMs) +
          ',"appBuild":' + HarmonyRustSync.encodeInt(LinDoCopy.BUILD_NUMBER) + '}',
        0
      ));
    }
    return this.rustHandle;
  }

  static buildIdentity(
    netId: number,
    iface: string,
    gateways: string[],
    dnses: string[],
    domains: string
  ): string | null {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      return HarmonyRustSync.callNullableStr(
        'ug_nethist_identity_harmony',
        '{"netId":' + HarmonyRustSync.encodeInt(netId) +
          ',"iface":' + HarmonyRustSync.encodeStr(iface) +
          ',"gateways":' + HarmonyRustSync.encodeStrArr(gateways) +
          ',"dnses":' + HarmonyRustSync.encodeStrArr(dnses) +
          ',"domains":' + HarmonyRustSync.encodeStr(domains) + '}'
      );
    }
    const cleanIface: string = iface.trim();
    if (cleanIface.length === 0 || dnses.length === 0) {
      return null;
    }
    const sortedGw: string = gateways.slice().sort().join(',');
    const sortedDns: string = dnses.slice().sort().join(',');
    return `net:${netId}|${cleanIface}|${sortedGw}|${sortedDns}|${domains.trim()}`;
  }

  private emptyStore(): NetworkHistoryStoreData {
    return new NetworkHistoryStoreData(generateSaltHex(), []);
  }

  private parseInitialStore(raw: string | null, nowMs: number): NetworkHistoryStoreData {
    if (!raw || raw.length === 0 || raw.length >= NetworkHistory.MAX_RAW_CHARS) {
      return this.emptyStore();
    }
    try {
      const parsed: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
      if (parsed['appBuild'] !== LinDoCopy.BUILD_NUMBER) {
        return this.emptyStore();
      }
      const salt: string = typeof parsed['salt'] === 'string' ? (parsed['salt'] as string) : '';
      const rawEntries: Object | undefined = parsed['entries'];
      if (!HASH64_RE.test(salt) || !Array.isArray(rawEntries) || rawEntries.length > NetworkHistory.MAX_ENTRIES) {
        return this.emptyStore();
      }
      const list: Object[] = rawEntries as Object[];
      const valid: NetworkHistoryRecord[] = [];
      for (let i: number = 0; i < list.length; i++) {
        const row: Record<string, Object> = list[i] as Record<string, Object>;
        if (!row) {
          continue;
        }
        const key: string = typeof row['key'] === 'string' ? (row['key'] as string) : '';
        const fake: boolean = row['fake'] === true;
        const observed: number = typeof row['observed'] === 'number' ? (row['observed'] as number) : 0;
        const echSuccess: boolean | null = typeof row['echSuccess'] === 'boolean' ? (row['echSuccess'] as boolean) : null;
        if (HASH64_RE.test(key)) {
          const rec: NetworkHistoryRecord = new NetworkHistoryRecord(key, fake, observed, echSuccess);
          if (rec.fresh(nowMs)) {
            valid.push(rec);
          }
        }
      }
      return new NetworkHistoryStoreData(salt, valid);
    } catch (_err) {
      return this.emptyStore();
    }
  }

  key(identity: string): string {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const handle: number = this.ensureRustHandle();
      if (handle > 0) {
        return HarmonyRustSync.callStr(
          'ug_nethist_key',
          HarmonyRustSync.scopedPrefix() +
            ',"handle":' + handle.toString() +
            ',"identity":' + HarmonyRustSync.encodeStr(identity) + '}'
        );
      }
    }
    return sha256Hex(this.store.salt + identity);
  }

  hint(key: string, atMs: number): boolean {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const handle: number = this.ensureRustHandle();
      if (handle > 0) {
        return HarmonyRustSync.callBool(
          'ug_nethist_hint',
          HarmonyRustSync.scopedPrefix() +
            ',"handle":' + handle.toString() +
            ',"key":' + HarmonyRustSync.encodeStr(key) +
            ',"nowMs":' + HarmonyRustSync.encodeInt(atMs) + '}'
        );
      }
    }
    for (let i: number = 0; i < this.store.entries.length; i++) {
      const e: NetworkHistoryRecord = this.store.entries[i];
      if (e.key === key && e.fake && e.fresh(atMs)) {
        return true;
      }
    }
    return false;
  }

  lastSuccess(key: string): boolean | null {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const handle: number = this.ensureRustHandle();
      if (handle > 0) {
        const rec: Record<string, Object> | null = HarmonyRustSync.callRawOk(
          'ug_nethist_last_success',
          HarmonyRustSync.scopedPrefix() +
            ',"handle":' + handle.toString() +
            ',"key":' + HarmonyRustSync.encodeStr(key) + '}'
        );
        if (rec !== null) {
          const val: Object | undefined = rec['value'];
          return typeof val === 'boolean' ? (val as boolean) : null;
        }
      }
    }
    for (let i: number = 0; i < this.store.entries.length; i++) {
      if (this.store.entries[i].key === key) {
        return this.store.entries[i].echSuccess;
      }
    }
    return null;
  }

  record(key: string, fake: boolean, atMs: number): void {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const handle: number = this.ensureRustHandle();
      if (handle > 0) {
        const res: Record<string, Object> | null = HarmonyRustSync.callObj(
          'ug_nethist_record',
          HarmonyRustSync.scopedPrefix() +
            ',"handle":' + handle.toString() +
            ',"key":' + HarmonyRustSync.encodeStr(key) +
            ',"fake":' + (fake ? 'true' : 'false') +
            ',"nowMs":' + HarmonyRustSync.encodeInt(atMs) + '}'
        );
        const persisted: string | null = HarmonyRustSync.readOptStr(res, 'persisted');
        if (persisted !== null) {
          try {
            this.persistFn(persisted);
          } catch (_err) {
            // ignore
          }
        }
        return;
      }
    }
    let previous: NetworkHistoryRecord | null = null;
    for (let i: number = 0; i < this.store.entries.length; i++) {
      const e: NetworkHistoryRecord = this.store.entries[i];
      if (e.key === key && e.fake === fake && e.fresh(atMs)) {
        previous = e;
        break;
      }
    }
    if (previous !== null && (atMs - previous.observed) < NetworkHistory.WRITE_DEBOUNCE_MS) {
      return;
    }
    const nextEntries: NetworkHistoryRecord[] = [
      new NetworkHistoryRecord(key, fake, atMs, previous !== null ? previous.echSuccess : null),
    ];
    for (let i: number = 0; i < this.store.entries.length && nextEntries.length < NetworkHistory.MAX_ENTRIES; i++) {
      const e: NetworkHistoryRecord = this.store.entries[i];
      if (e.key !== key && e.fresh(atMs)) {
        nextEntries.push(e);
      }
    }
    this.save(new NetworkHistoryStoreData(this.store.salt, nextEntries));
  }

  success(key: string, ech: boolean, atMs: number): void {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const handle: number = this.ensureRustHandle();
      if (handle > 0) {
        const res: Record<string, Object> | null = HarmonyRustSync.callObj(
          'ug_nethist_success',
          HarmonyRustSync.scopedPrefix() +
            ',"handle":' + handle.toString() +
            ',"key":' + HarmonyRustSync.encodeStr(key) +
            ',"ech":' + (ech ? 'true' : 'false') +
            ',"nowMs":' + HarmonyRustSync.encodeInt(atMs) + '}'
        );
        const persisted: string | null = HarmonyRustSync.readOptStr(res, 'persisted');
        if (persisted !== null) {
          try {
            this.persistFn(persisted);
          } catch (_err) {
            // ignore
          }
        }
        return;
      }
    }
    let matchedIdx: number = -1;
    for (let i: number = 0; i < this.store.entries.length; i++) {
      const e: NetworkHistoryRecord = this.store.entries[i];
      if (e.key === key && e.fresh(atMs)) {
        matchedIdx = i;
        break;
      }
    }
    if (matchedIdx < 0) {
      return;
    }
    if (this.store.entries[matchedIdx].echSuccess === ech) {
      return;
    }
    const nextEntries: NetworkHistoryRecord[] = [];
    for (let i: number = 0; i < this.store.entries.length; i++) {
      const e: NetworkHistoryRecord = this.store.entries[i];
      if (i === matchedIdx) {
        nextEntries.push(new NetworkHistoryRecord(e.key, e.fake, e.observed, ech));
      } else {
        nextEntries.push(e);
      }
    }
    this.save(new NetworkHistoryStoreData(this.store.salt, nextEntries));
  }

  clear(): void {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const handle: number = this.ensureRustHandle();
      if (handle > 0) {
        const res: Record<string, Object> | null = HarmonyRustSync.callObj(
          'ug_nethist_clear',
          HarmonyRustSync.scopedPrefix() + ',"handle":' + handle.toString() + '}'
        );
        try {
          this.persistFn(readStr(res, 'persisted', ''));
        } catch (_err) {
          // ignore
        }
        return;
      }
    }
    this.store = this.emptyStore();
    try {
      this.persistFn('');
    } catch (_err) {
      // ignore
    }
  }

  private save(next: NetworkHistoryStoreData): void {
    this.store = next;
    try {
      this.persistFn(this.serialize(next));
    } catch (_err) {
      // ignore
    }
  }

  private serialize(data: NetworkHistoryStoreData): string {
    const items: string[] = [];
    for (let i: number = 0; i < data.entries.length; i++) {
      const e: NetworkHistoryRecord = data.entries[i];
      const echPart: string = e.echSuccess === null ? 'null' : (e.echSuccess ? 'true' : 'false');
      items.push(`{"key":"${e.key}","fake":${e.fake ? 'true' : 'false'},"observed":${e.observed},"echSuccess":${echPart}}`);
    }
    return `{"appBuild":${LinDoCopy.BUILD_NUMBER},"salt":"${data.salt}","entries":[${items.join(',')}]}`;
  }
}
