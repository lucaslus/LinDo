// @contract
// Owned state:    none (stateless RSA QR / OTP login exchange service)
// Inputs/Events:  generateCrossDeviceQrUri, exchangeUserApiKeyOtp, redeemQrLogin
// Forbidden:      UI imports, DiscourseClient direct import, persisting raw OTP secrets
// Log tag:        [harmony.discourse.auth_exchange]
// Targeted test:  node scripts/test-harmony-regressions.cjs

import { util } from '@kit.ArkTS';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { QrLoginCodec, QrLoginPayload } from '../../auth/QrLoginCodec';
import { DiagnosticLogger } from '../../diagnostics/DiagnosticLogger';
import { CurrentUserProfile, readStr } from '../../model/LinuxDoModels';
import { ArkWebApiBridge } from '../ArkWebApiBridge';
import { BridgeHttpResponse } from '../WebBridgeContract';
import { ApiResult } from './DiscourseClientModels';
import { DiscourseMappers } from './DiscourseMappers';

export class AuthExchangeService {
  private static base64Helper: util.Base64Helper = new util.Base64Helper();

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

  private static async decryptRsaBase64(b64: string, priKey: cryptoFramework.PriKey): Promise<string> {
    const cleaned: string = b64.replace(/\s+/g, '');
    const cipherBytes: Uint8Array = AuthExchangeService.base64Helper.decodeSync(cleaned);
    const transforms: string[] = ['RSA2048|PKCS1', 'RSA|PKCS1'];
    for (let i = 0; i < transforms.length; i++) {
      try {
        const cipher: cryptoFramework.Cipher = cryptoFramework.createCipher(transforms[i]);
        await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, priKey, null);
        const plainBlob: cryptoFramework.DataBlob = await cipher.doFinal({ data: cipherBytes });
        const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
        return decoder.decodeToString(plainBlob.data);
      } catch (_err) {
        // try next transform
      }
    }
    return '';
  }

  static async generateCrossDeviceQrUri(username: string): Promise<ApiResult<string>> {
    try {
      const gen: cryptoFramework.AsyKeyGenerator = cryptoFramework.createAsyKeyGenerator('RSA2048');
      const kp: cryptoFramework.KeyPair = await gen.generateKeyPair();
      const publicPem: string = kp.pubKey.getEncodedPem('X509');
      const nonce: string = AuthExchangeService.randomHex(16);
      const clientId: string = 'lindo_hm_qr_' + AuthExchangeService.randomHex(8);
      const body: string = [
        'application_name=' + encodeURIComponent('Lindo QR Login'),
        'client_id=' + encodeURIComponent(clientId),
        'scopes=' + encodeURIComponent('one_time_password'),
        'public_key=' + encodeURIComponent(publicPem),
        'nonce=' + encodeURIComponent(nonce),
        'auth_redirect=' + encodeURIComponent('discourse://auth_redirect')
      ].join('&');
      const headers: Map<string, string> = new Map<string, string>();
      headers.set('Content-Type', 'application/x-www-form-urlencoded; charset=UTF-8');
      const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
        DiscourseMappers.BASE_URL + '/user-api-key.json',
        'POST',
        headers,
        body
      );
      if (resp.isCloudflareChallenge()) {
        return new ApiResult<string>(false, null, resp.status, '生成前需要完成安全验证', true, false);
      }
      if (resp.status < 200 || resp.status >= 300) {
        return new ApiResult<string>(false, null, resp.status, DiscourseMappers.extractErrorMessage(resp));
      }
      const root: Record<string, Object> | null = DiscourseMappers.parseJsonObject(resp.body);
      const redirectUrl: string = readStr(root, 'redirect_url', '').trim();
      if (redirectUrl.length === 0) {
        return new ApiResult<string>(false, null, resp.status, '服务端未返回授权结果，请先确认登录状态');
      }
      const rawPayload: string = DiscourseMappers.extractQueryParam(redirectUrl, 'payload');
      const rawOtp: string = DiscourseMappers.extractQueryParam(redirectUrl, 'oneTimePassword').length > 0
        ? DiscourseMappers.extractQueryParam(redirectUrl, 'oneTimePassword')
        : DiscourseMappers.extractQueryParam(redirectUrl, 'one_time_password');
      if (rawPayload.length === 0) {
        return new ApiResult<string>(false, null, resp.status, '授权响应缺少加密载荷');
      }
      const payloadJson: string = await AuthExchangeService.decryptRsaBase64(rawPayload, kp.priKey);
      const payloadObj: Record<string, Object> | null = DiscourseMappers.parseJsonObject(payloadJson);
      if (payloadObj === null) {
        return new ApiResult<string>(false, null, resp.status, '授权载荷解密失败');
      }
      if (readStr(payloadObj, 'nonce', '') !== nonce) {
        return new ApiResult<string>(false, null, resp.status, '授权校验随机数不匹配');
      }
      const apiKey: string = readStr(payloadObj, 'key', '').trim();
      let otp: string = '';
      if (rawOtp.length > 0) {
        otp = (await AuthExchangeService.decryptRsaBase64(rawOtp, kp.priKey)).trim();
      } else {
        otp = readStr(payloadObj, 'one_time_password', '').trim();
      }
      if (apiKey.length === 0 || otp.length === 0) {
        return new ApiResult<string>(false, null, resp.status, '一次性登录令牌解密失败');
      }
      const cleanUser: string = username.trim() === 'linuxdo_user' ? '' : username.trim();
      const expiresAtMs: number = Date.now() + 5 * 60 * 1000;
      return new ApiResult<string>(true, QrLoginCodec.encodePayload(apiKey, otp, cleanUser, expiresAtMs), 200);
    } catch (_err) {
      return new ApiResult<string>(false, null, 0, '生成跨设备登录二维码失败');
    }
  }

  static async exchangeUserApiKeyOtp(
    otp: string,
    apiKey: string = '',
    expectedUsername: string = ''
  ): Promise<ApiResult<CurrentUserProfile>> {
    const cleanOtp: string = otp.trim();
    if (cleanOtp.length === 0) {
      return new ApiResult<CurrentUserProfile>(false, null, 400, '登录口令为空或无效');
    }
    try {
      const result = await ArkWebApiBridge.shared().runOtpHandoff<ApiResult<CurrentUserProfile>>(
        (previous: string) => AuthExchangeService.verifyOtp(cleanOtp, expectedUsername.trim().toLowerCase(), previous),
        (res: ApiResult<CurrentUserProfile>): string => res.ok && res.data !== null ? res.data.username : ''
      );
      if (result.ok && apiKey.trim().length > 0) {
        const headers = new Map<string, string>();
        headers.set('User-Api-Key', apiKey.trim());
        ArkWebApiBridge.shared().executeHttp(DiscourseMappers.BASE_URL + '/user-api-key/revoke.json',
          'POST', headers, '', true);
      }
      return result;
    } catch (_err) {
      return new ApiResult<CurrentUserProfile>(false, null, 0, '登录交接未完成，请重试');
    }
  }

  private static async verifyOtp(cleanOtp: string, expectedUser: string,
    prevAuthCookie: string): Promise<ApiResult<CurrentUserProfile>> {
    const otpHeaders: Map<string, string> = new Map<string, string>();
    otpHeaders.set('Accept', 'text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8');
    const otpResp = await ArkWebApiBridge.shared().executeOtpRequest(cleanOtp, otpHeaders);
    if (otpResp.isCloudflareChallenge()) {
      return new ApiResult<CurrentUserProfile>(false, null, otpResp.status, '兑换前需要完成安全验证', true, false);
    }
    if (otpResp.status === 0) {
      return new ApiResult<CurrentUserProfile>(
        false,
        null,
        0,
        '无法连接到 linux.do，请检查网络后重试'
      );
    }
    if (otpResp.status === 429) {
      return new ApiResult<CurrentUserProfile>(
        false,
        null,
        429,
        '请求较频繁，请稍后再试'
      );
    }
    if (!otpResp.targetDispatched || otpResp.responseSource !== 'target' ||
      otpResp.status < 200 || otpResp.status >= 400 || DiscourseMappers.isOtpRejectedByServerBody(otpResp.body)) {
      return new ApiResult<CurrentUserProfile>(
        false,
        null,
        otpResp.status,
        '登录口令已失效或被拒绝，请重新授权'
      );
    }

    const userRes = DiscourseMappers.parseCurrentUser(await ArkWebApiBridge.shared().executeOtpRequest());
    if (userRes.ok && userRes.data !== null) {
      const actualUser: string = userRes.data.username.trim().toLowerCase();
      if (expectedUser.length > 0 && actualUser !== expectedUser) {
        DiagnosticLogger.warn('AUTH', 'OtpExchange', 'OTP session user mismatch: expected=' + expectedUser + ' actual=' + actualUser);
        return new ApiResult<CurrentUserProfile>(
          false,
          null,
          409,
          '口令对应的账号未生效（当前仍为 @' + userRes.data.username + '），请重新授权后再试'
        );
      }
      const nextAuthCookie: string = ArkWebApiBridge.shared().getAuthCookiePair();
      if (!ArkWebApiBridge.shared().hasAuthCookie() || (expectedUser.length === 0 &&
        ArkWebApiBridge.extractCookieValue(nextAuthCookie, '_t') === ArkWebApiBridge.extractCookieValue(prevAuthCookie, '_t'))) {
        return new ApiResult<CurrentUserProfile>(false, null, 409, '登录口令未更新会话，请重新授权后再试');
      }
      DiagnosticLogger.info('AUTH', 'OtpExchange', 'Redeemed OTP session for @' + userRes.data.username);
      return userRes;
    }
    if (userRes.challengeRequired) {
      return new ApiResult<CurrentUserProfile>(false, null, userRes.status, '验证登录态前需要完成安全验证', true, false);
    }
    return new ApiResult<CurrentUserProfile>(
      false,
      null,
      userRes.status,
      userRes.errorMessage.length > 0 ? userRes.errorMessage : '口令兑换后未读取到登录态，请重试'
    );
  }

  static redeemQrLogin(payload: QrLoginPayload): Promise<ApiResult<CurrentUserProfile>> {
    return AuthExchangeService.exchangeUserApiKeyOtp(payload.otp, payload.apiKey, payload.username);
  }
}
