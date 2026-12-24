// @contract
// Owned state:    none (thin single-track ArkTS adapter delegating DNS/FakeIP/Proxy/NetworkHistory to Rust lindo-core; independent RFC 6234 sha256Hex retained for offline/upgrade hash compatibility)
// Inputs/Events:  sha256Hex, classifySystemDnsAddresses, FakeIpProbeHistory, ForumProxyMatcher, NetworkHistory
// Forbidden:      duplicating FakeIP/CIDR parsing or NetworkHistory persistence in ArkTS
// Log tag:        [harmony.net_history]
// Targeted test:  node scripts/test-harmony-regressions.cjs

import { readBool, readStr } from '../model/LinuxDoModels';
import { LinDoCopy } from '../copy/LinDoCopy';
import { HarmonyRustSync } from './LindoCoreSyncDispatcher';

export type SystemDnsClassification = 'FAKE_IP' | 'PUBLIC' | 'UNKNOWN';

// Pure ArkTS SHA-256 (RFC 6234) kept independent of FFI so SessionStore browser-agent hashes and
// auth-check keys remain 100% compatible across upgrades and never collapse on empty FFI returns.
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

export function classifySystemDnsAddresses(addresses: string[]): SystemDnsClassification {
  const res: string = HarmonyRustSync.callStr(
    'ug_classify_system_dns',
    '{"addresses":' + HarmonyRustSync.encodeStrArr(addresses) + '}',
    'UNKNOWN'
  );
  if (res === 'FAKE_IP' || res === 'PUBLIC' || res === 'UNKNOWN') {
    return res;
  }
  return 'UNKNOWN';
}

export class FakeIpProbeHistory {
  private readonly initialProvisional: boolean;
  private rustHandle: number = 0;

  constructor(provisional: boolean = false) {
    this.initialProvisional = provisional;
    this.ensureRustHandle();
  }

  private ensureRustHandle(): number {
    if (this.rustHandle <= 0) {
      this.rustHandle = Math.floor(HarmonyRustSync.callNum(
        'ug_fakeip_create',
        HarmonyRustSync.scopedPrefix() + ',"provisional":' + (this.initialProvisional ? 'true' : 'false') + '}',
        0
      ));
    }
    return this.rustHandle;
  }

  private snapshot(): Record<string, Object> | null {
    const handle: number = this.ensureRustHandle();
    if (handle <= 0) {
      return null;
    }
    return HarmonyRustSync.callObj(
      'ug_fakeip_snapshot',
      HarmonyRustSync.scopedPrefix() + ',"handle":' + handle.toString() + '}'
    );
  }

  get detected(): boolean {
    const snap: Record<string, Object> | null = this.snapshot();
    return snap !== null && readBool(snap, 'detected', false);
  }

  get confirmed(): boolean {
    const snap: Record<string, Object> | null = this.snapshot();
    return snap !== null && readBool(snap, 'confirmed', true);
  }

  get awaitingSecondPublic(): boolean {
    const snap: Record<string, Object> | null = this.snapshot();
    return snap !== null && readBool(snap, 'awaitingSecondPublic', false);
  }

  discardHint(): void {
    const handle: number = this.ensureRustHandle();
    if (handle <= 0) {
      return;
    }
    HarmonyRustSync.callObj(
      'ug_fakeip_discard',
      HarmonyRustSync.scopedPrefix() + ',"handle":' + handle.toString() + '}'
    );
  }

  observe(result: SystemDnsClassification): void {
    const handle: number = this.ensureRustHandle();
    if (handle <= 0) {
      return;
    }
    HarmonyRustSync.callObj(
      'ug_fakeip_observe',
      HarmonyRustSync.scopedPrefix() +
        ',"handle":' + handle.toString() +
        ',"result":' + HarmonyRustSync.encodeStr(result) + '}'
    );
  }
}

export class ForumProxyMatcher {
  static applies(
    host: string,
    hasHttpProxy: boolean,
    hasSocksProxy: boolean,
    hasPac: boolean,
    exclusions: string[]
  ): boolean {
    return HarmonyRustSync.callBool(
      'ug_forum_proxy_applies',
      '{"host":' + HarmonyRustSync.encodeStr(host) +
        ',"http":' + (hasHttpProxy ? 'true' : 'false') +
        ',"socks":' + (hasSocksProxy ? 'true' : 'false') +
        ',"pac":' + (hasPac ? 'true' : 'false') +
        ',"bypassEntries":' + HarmonyRustSync.encodeStrArr(exclusions) + '}'
    );
  }
}

export class NetworkHistory {
  static readonly TTL_MS: number = 86_400_000;
  static readonly MAX_ENTRIES: number = 16;

  private readonly persistFn: (raw: string) => void;
  private readonly initialRaw: string | null;
  private readonly initialNowMs: number;
  private rustHandle: number = 0;

  constructor(raw: string | null, nowMs: number, persist: (raw: string) => void) {
    this.persistFn = persist;
    this.initialRaw = raw;
    this.initialNowMs = nowMs;
    this.ensureRustHandle();
  }

  private ensureRustHandle(): number {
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
    return HarmonyRustSync.callNullableStr(
      'ug_nethist_identity_harmony',
      '{"netId":' + HarmonyRustSync.encodeInt(netId) +
        ',"iface":' + HarmonyRustSync.encodeStr(iface) +
        ',"gateways":' + HarmonyRustSync.encodeStrArr(gateways) +
        ',"dnses":' + HarmonyRustSync.encodeStrArr(dnses) +
        ',"domains":' + HarmonyRustSync.encodeStr(domains) + '}'
    );
  }

  key(identity: string): string {
    const handle: number = this.ensureRustHandle();
    if (handle <= 0) {
      return '';
    }
    return HarmonyRustSync.callStr(
      'ug_nethist_key',
      HarmonyRustSync.scopedPrefix() +
        ',"handle":' + handle.toString() +
        ',"identity":' + HarmonyRustSync.encodeStr(identity) + '}'
    );
  }

  hint(key: string, atMs: number): boolean {
    const handle: number = this.ensureRustHandle();
    if (handle <= 0) {
      return false;
    }
    return HarmonyRustSync.callBool(
      'ug_nethist_hint',
      HarmonyRustSync.scopedPrefix() +
        ',"handle":' + handle.toString() +
        ',"key":' + HarmonyRustSync.encodeStr(key) +
        ',"nowMs":' + HarmonyRustSync.encodeInt(atMs) + '}'
    );
  }

  lastSuccess(key: string): boolean | null {
    const handle: number = this.ensureRustHandle();
    if (handle <= 0) {
      return null;
    }
    const rec: Record<string, Object> | null = HarmonyRustSync.callRawOk(
      'ug_nethist_last_success',
      HarmonyRustSync.scopedPrefix() +
        ',"handle":' + handle.toString() +
        ',"key":' + HarmonyRustSync.encodeStr(key) + '}'
    );
    if (rec === null) {
      return null;
    }
    const val: Object | undefined = rec['value'];
    return typeof val === 'boolean' ? (val as boolean) : null;
  }

  record(key: string, fake: boolean, atMs: number): void {
    const handle: number = this.ensureRustHandle();
    if (handle <= 0) {
      return;
    }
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
  }

  success(key: string, ech: boolean, atMs: number): void {
    const handle: number = this.ensureRustHandle();
    if (handle <= 0) {
      return;
    }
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
  }

  clear(): void {
    const handle: number = this.ensureRustHandle();
    if (handle <= 0) {
      return;
    }
    const res: Record<string, Object> | null = HarmonyRustSync.callObj(
      'ug_nethist_clear',
      HarmonyRustSync.scopedPrefix() + ',"handle":' + handle.toString() + '}'
    );
    try {
      this.persistFn(readStr(res, 'persisted', ''));
    } catch (_err) {
      // ignore
    }
  }
}
