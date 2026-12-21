import { util } from '@kit.ArkTS';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { asRecord, readBool, readNum, readStr } from '../model/LinuxDoModels';
import { LindoCoreSyncDispatcher } from '../network/LindoCoreSyncDispatcher';

/**
 * 1:1 对齐 Android `QrLoginManager.kt` + `UserApiKeyAuthManager` (LinDoNetworkStack.kt:1756-1885)：
 * 1. 跨设备扫码/口令登录 v2 协议：`lindo://qr-login?v=2&k=<api_key>&o=<otp>&u=<username>&exp=<unix_ms|0>`；
 * 2. 系统浏览器一键授权协议：`https://linux.do/user-api-key/new?scopes=one_time_password&otp=true&auth_redirect=discourse://auth_redirect`
 *    与 `discourse://auth_redirect` / `lindo://auth_redirect` RSA-2048 PKCS#1 回调解密。
 */

export class QrLoginPayload {
  version: number;
  apiKey: string;
  otp: string;
  username: string;
  expiresAtEpochMs: number;

  constructor(version: number, apiKey: string, otp: string, username: string, expiresAtEpochMs: number) {
    this.version = version;
    this.apiKey = apiKey;
    this.otp = otp;
    this.username = username;
    this.expiresAtEpochMs = expiresAtEpochMs;
  }

  isExpired(nowMs: number = Date.now()): boolean {
    return this.expiresAtEpochMs > 0 && nowMs > this.expiresAtEpochMs;
  }
}

export class QrParseResult {
  valid: boolean;
  payload: QrLoginPayload | null;
  errorMessage: string;

  constructor(valid: boolean, payload: QrLoginPayload | null, errorMessage: string) {
    this.valid = valid;
    this.payload = payload;
    this.errorMessage = errorMessage;
  }
}

export class BrowserOAuthRequest {
  authUrl: string;
  privateKeyPem: string;
  nonce: string;
  clientId: string;
  createdAtMs: number;

  constructor(
    authUrl: string,
    privateKeyPem: string,
    nonce: string,
    clientId: string,
    createdAtMs: number
  ) {
    this.authUrl = authUrl;
    this.privateKeyPem = privateKeyPem;
    this.nonce = nonce;
    this.clientId = clientId;
    this.createdAtMs = createdAtMs;
  }
}

export class BrowserOAuthPayload {
  apiKey: string;
  otp: string;
  nonce: string;

  constructor(apiKey: string, otp: string, nonce: string) {
    this.apiKey = apiKey;
    this.otp = otp;
    this.nonce = nonce;
  }
}

export class QrLoginCodec {
  static readonly CURRENT_VERSION: number = 2;
  static readonly BROWSER_OAUTH_MAX_AGE_MS: number = 15 * 60_000;
  private static readonly base64Helper: util.Base64Helper = new util.Base64Helper();

  static isQrLoginUri(raw: string): boolean {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
        'is_qr_login_uri',
        '{"uri":' + JSON.stringify(raw) + '}'
      );
      if (rec !== null && readBool(rec, 'ok', false)) {
        return readBool(rec, 'value', false);
      }
    }
    const trimmed: string = raw.trim().toLowerCase();
    return trimmed.startsWith('lindo://qr-login');
  }

  static isBrowserOAuthRedirectUri(raw: string): boolean {
    const trimmed: string = raw.trim().toLowerCase();
    return trimmed.startsWith('discourse://auth_redirect') || trimmed.startsWith('lindo://auth_redirect');
  }

  static encodePayload(apiKey: string, otp: string, username: string, expiresAtEpochMs: number = 0): string {
    const exp: number = Math.max(0, Math.floor(expiresAtEpochMs));
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const argsJson: string = '{"apiKey":' + JSON.stringify(apiKey) +
        ',"otp":' + JSON.stringify(otp) +
        ',"username":' + JSON.stringify(username) +
        ',"expiresAtEpochMs":' + exp.toString() + '}';
      const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
        'encode_qr_login_uri',
        argsJson
      );
      if (rec !== null && readBool(rec, 'ok', false)) {
        const encoded: string = readStr(rec, 'value', '');
        if (encoded.length > 0) {
          return encoded;
        }
      }
    }
    return 'lindo://qr-login?v=' + QrLoginCodec.CURRENT_VERSION.toString() +
      '&k=' + encodeURIComponent(apiKey) +
      '&o=' + encodeURIComponent(otp) +
      '&u=' + encodeURIComponent(username) +
      '&exp=' + exp.toString();
  }

  static parsePayload(raw: string, nowMs: number = Date.now()): QrParseResult {
    const trimmed: string = raw.trim();
    if (trimmed.length === 0) {
      return new QrParseResult(false, null, '请输入或扫描有效的登录口令');
    }
    if (!QrLoginCodec.isQrLoginUri(trimmed)) {
      return new QrParseResult(false, null, '不是 Lindo 登录二维码或口令');
    }
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const safeNowMs: number = Math.max(0, Math.floor(nowMs));
      const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
        'parse_qr_login_uri',
        '{"uri":' + JSON.stringify(trimmed) + ',"nowMs":' + safeNowMs.toString() + '}'
      );
      if (rec !== null) {
        if (readBool(rec, 'ok', false)) {
          const valRec: Record<string, Object> | null = asRecord(rec['value']);
          if (valRec !== null) {
            const payload: QrLoginPayload = new QrLoginPayload(
              Math.floor(readNum(valRec, 'version', QrLoginCodec.CURRENT_VERSION)),
              readStr(valRec, 'apiKey', ''),
              readStr(valRec, 'otp', ''),
              readStr(valRec, 'username', ''),
              Math.floor(readNum(valRec, 'expiresAtEpochMs', 0))
            );
            return new QrParseResult(true, payload, '');
          }
        } else {
          const coreErr: string = readStr(rec, 'error', '').trim();
          if (coreErr.length > 0) {
            const mappedErr: string = coreErr === '不是 Lindo 登录二维码'
              ? '不是 Lindo 登录二维码或口令'
              : coreErr;
            return new QrParseResult(false, null, mappedErr);
          }
        }
      }
    }
    const qIdx: number = trimmed.indexOf('?');
    if (qIdx < 0) {
      return new QrParseResult(false, null, '无效的登录二维码');
    }
    const query: string = trimmed.slice(qIdx + 1);
    const params: Map<string, string> = new Map<string, string>();
    const pairs: string[] = query.split('&');
    for (let i = 0; i < pairs.length; i++) {
      const part: string = pairs[i];
      const eq: number = part.indexOf('=');
      if (eq <= 0) {
        continue;
      }
      try {
        const k: string = decodeURIComponent(part.slice(0, eq).split('+').join(' '));
        const v: string = decodeURIComponent(part.slice(eq + 1).split('+').join(' '));
        params.set(k, v);
      } catch (_err) {
        // ignore malformed param
      }
    }

    const versionRaw: string = (params.get('v') ?? '').trim();
    const version: number = Number(versionRaw);
    if (!Number.isInteger(version)) {
      return new QrParseResult(false, null, '无效的登录二维码');
    }
    if (version !== QrLoginCodec.CURRENT_VERSION) {
      return new QrParseResult(false, null, '二维码版本不受支持，请升级客户端');
    }

    const apiKey: string = (params.get('k') ?? '').trim();
    const otp: string = (params.get('o') ?? '').trim();
    const username: string = (params.get('u') ?? '').trim();
    const expRaw: string = (params.get('exp') ?? '0').trim();
    const expMs: number = expRaw.length === 0 ? 0 : Number(expRaw);
    if (apiKey.length === 0 || otp.length === 0 || !Number.isFinite(expMs) || expMs < 0) {
      return new QrParseResult(false, null, '无效的登录二维码');
    }

    const payload: QrLoginPayload = new QrLoginPayload(version, apiKey, otp, username, expMs);
    if (payload.isExpired(nowMs)) {
      return new QrParseResult(false, null, '登录二维码已过期，请重新生成');
    }
    return new QrParseResult(true, payload, '');
  }

  /**
   * 生成系统浏览器一键授权请求（1:1 对齐 Android `UserApiKeyAuthManager.generateAuthorizationUrl`）：
   * - 使用 RSA-2048 临时密钥对与 16 字节硬件随机 nonce；
   * - `scopes=one_time_password` + `otp=true` + `auth_redirect=discourse://auth_redirect`（Linux.do 白名单回跳协议）。
   */
  static async generateBrowserOAuthRequest(
    applicationName: string = 'Lindo',
    clientId: string = ''
  ): Promise<BrowserOAuthRequest> {
    const gen: cryptoFramework.AsyKeyGenerator = cryptoFramework.createAsyKeyGenerator('RSA2048');
    const kp: cryptoFramework.KeyPair = await gen.generateKeyPair();
    const pubDer: Uint8Array = kp.pubKey.getEncoded().data;
    const priDer: Uint8Array = kp.priKey.getEncoded().data;
    const publicPem: string = QrLoginCodec.derToPem(pubDer, 'PUBLIC KEY');
    const privateKeyPem: string = QrLoginCodec.derToPem(priDer, 'PRIVATE KEY');
    const nonce: string = QrLoginCodec.randomHex(16);
    const resolvedClientId: string = clientId.trim().length > 0
      ? clientId.trim()
      : ('lindo_hm_' + QrLoginCodec.randomHex(12));
    const createdAtMs: number = Date.now();
    const authUrl: string = 'https://linux.do/user-api-key/new' +
      '?application_name=' + encodeURIComponent(applicationName) +
      '&client_id=' + encodeURIComponent(resolvedClientId) +
      '&scopes=' + encodeURIComponent('one_time_password') +
      '&public_key=' + encodeURIComponent(publicPem) +
      '&nonce=' + encodeURIComponent(nonce) +
      '&auth_redirect=' + encodeURIComponent('discourse://auth_redirect') +
      '&otp=true';
    return new BrowserOAuthRequest(authUrl, privateKeyPem, nonce, resolvedClientId, createdAtMs);
  }

  /**
   * 解密并校验 `discourse://auth_redirect?payload=...&oneTimePassword=...` 或 `lindo://auth_redirect?...` 回调
   * （1:1 对齐 Android `UserApiKeyAuthManager.handleAuthRedirectUri`）：
   * - 严格校验协议、主机、路径与参数唯一性；
   * - RSA-2048 PKCS#1 解密 `payload` 与可选 `oneTimePassword`/`one_time_password`；
   * - 常量时间校验 `nonce === expectedNonce` 并要求返回有效一次性登录令牌 `otp`。
   */
  static async decryptBrowserOAuthRedirect(
    redirectUri: string,
    privateKeyPem: string,
    expectedNonce: string
  ): Promise<BrowserOAuthPayload | null> {
    const trimmedUri: string = redirectUri.trim();
    const cleanPem: string = privateKeyPem.trim();
    const cleanExpectedNonce: string = expectedNonce.trim();
    if (trimmedUri.length === 0 || cleanPem.length === 0 || cleanExpectedNonce.length === 0) {
      return null;
    }

    const uriMatch: RegExpExecArray | null = /^(discourse|lindo):\/\/([^/?#]+)([^?#]*)(?:\?([^#]*))?(?:#.*)?$/i.exec(trimmedUri);
    if (uriMatch === null) {
      return null;
    }
    const authority: string = (uriMatch[2] ?? '').trim();
    const pathPart: string = uriMatch[3] ?? '';
    const rawQuery: string = uriMatch[4] ?? '';
    if (authority.toLowerCase() !== 'auth_redirect' || authority.includes('@')) {
      return null;
    }
    if (pathPart.length > 0 && pathPart !== '/') {
      return null;
    }
    if (rawQuery.length === 0) {
      return null;
    }

    const params: Map<string, string> = new Map<string, string>();
    const pairs: string[] = rawQuery.split('&');
    for (let i = 0; i < pairs.length; i++) {
      const part: string = pairs[i];
      const eq: number = part.indexOf('=');
      if (eq <= 0) {
        continue;
      }
      const key: string = part.slice(0, eq);
      if (params.has(key)) {
        // 拒绝重复查询参数（防参数污染）
        return null;
      }
      try {
        const val: string = decodeURIComponent(part.slice(eq + 1).split('+').join(' '));
        params.set(key, val);
      } catch (_err) {
        return null;
      }
    }

    const rawPayload: string = (params.get('payload') ?? '').trim();
    if (rawPayload.length === 0) {
      return null;
    }

    try {
      const priDer: Uint8Array = QrLoginCodec.pemToDer(cleanPem);
      if (priDer.byteLength === 0) {
        return null;
      }
      const gen: cryptoFramework.AsyKeyGenerator = cryptoFramework.createAsyKeyGenerator('RSA2048');
      const priBlob: cryptoFramework.DataBlob = { data: priDer };
      const kp: cryptoFramework.KeyPair = await gen.convertKey(null, priBlob);
      const payloadJson: string = await QrLoginCodec.decryptRsaBase64(rawPayload, kp.priKey);
      if (payloadJson.length === 0) {
        return null;
      }
      const obj: Record<string, Object> | null = asRecord(JSON.parse(payloadJson) as Object);
      if (obj === null) {
        return null;
      }
      const nonce: string = readStr(obj, 'nonce', '').trim();
      if (!QrLoginCodec.constantTimeEquals(nonce, cleanExpectedNonce)) {
        return null;
      }
      const apiKey: string = readStr(obj, 'key', '').trim();
      const rawOtpParam: string = (params.get('oneTimePassword') ?? params.get('one_time_password') ?? '').trim();
      let otp: string = '';
      if (rawOtpParam.length > 0) {
        otp = (await QrLoginCodec.decryptRsaBase64(rawOtpParam, kp.priKey)).trim();
      } else {
        otp = readStr(obj, 'one_time_password', '').trim();
      }
      if (otp.length === 0) {
        return null;
      }
      return new BrowserOAuthPayload(apiKey, otp, nonce);
    } catch (_err) {
      return null;
    }
  }

  private static derToPem(der: Uint8Array, label: string): string {
    const rawB64: string = QrLoginCodec.base64Helper.encodeToStringSync(der);
    const lines: string[] = [];
    lines.push('-----BEGIN ' + label + '-----');
    for (let i = 0; i < rawB64.length; i += 64) {
      lines.push(rawB64.slice(i, i + 64));
    }
    lines.push('-----END ' + label + '-----');
    return lines.join('\n');
  }

  private static pemToDer(pemOrB64: string): Uint8Array {
    const stripped: string = pemOrB64
      .replace(/-----BEGIN [^-]+-----/g, '')
      .replace(/-----END [^-]+-----/g, '')
      .replace(/\s+/g, '');
    if (stripped.length === 0) {
      return new Uint8Array(0);
    }
    return QrLoginCodec.base64Helper.decodeSync(stripped);
  }

  private static normalizeBase64(rawB64: string): string {
    let normalized: string = rawB64
      .trim()
      .replace(/\s+/g, '')
      .replace(/-/g, '+')
      .replace(/_/g, '/');
    const rem: number = normalized.length % 4;
    if (rem === 2) {
      normalized += '==';
    } else if (rem === 3) {
      normalized += '=';
    }
    return normalized;
  }

  private static async decryptRsaBase64(rawB64: string, priKey: cryptoFramework.PriKey): Promise<string> {
    const normalized: string = QrLoginCodec.normalizeBase64(rawB64);
    if (normalized.length === 0) {
      return '';
    }
    const cipherBytes: Uint8Array = QrLoginCodec.base64Helper.decodeSync(normalized);
    const transforms: string[] = ['RSA2048|PKCS1', 'RSA|PKCS1'];
    for (let i = 0; i < transforms.length; i++) {
      try {
        const cipher: cryptoFramework.Cipher = cryptoFramework.createCipher(transforms[i]);
        await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, priKey, null);
        const cipherBlob: cryptoFramework.DataBlob = { data: cipherBytes };
        const plainBlob: cryptoFramework.DataBlob = await cipher.doFinal(cipherBlob);
        const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
        return decoder.decodeToString(plainBlob.data);
      } catch (_err) {
        // try next transform
      }
    }
    return '';
  }

  private static constantTimeEquals(a: string, b: string): boolean {
    if (a.length !== b.length || a.length === 0) {
      return false;
    }
    let diff: number = 0;
    for (let i = 0; i < a.length; i++) {
      diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
    }
    return diff === 0;
  }

  private static randomHex(byteCount: number): string {
    const chars: string = '0123456789abcdef';
    try {
      const rand: cryptoFramework.Random = cryptoFramework.createRandom();
      const blob: cryptoFramework.DataBlob = rand.generateRandomSync(byteCount);
      const bytes: Uint8Array = blob.data;
      let hex: string = '';
      for (let i = 0; i < bytes.length; i++) {
        const b: number = bytes[i];
        hex += chars.charAt((b >>> 4) & 0x0f) + chars.charAt(b & 0x0f);
      }
      if (hex.length === byteCount * 2) {
        return hex;
      }
    } catch (_err) {
      // fall through only if hardware RNG unavailable
    }
    let out: string = '';
    for (let i = 0; i < byteCount * 2; i++) {
      out += chars.charAt(Math.floor(Math.random() * 16));
    }
    return out;
  }
}
