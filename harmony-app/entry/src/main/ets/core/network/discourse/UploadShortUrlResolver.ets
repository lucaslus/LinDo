// @contract
// Owned state:    uploadShortUrlCache (bounded LRU), inFlightShortUrlLookups
// Inputs/Events:  normalizeShortUploadKey, resolve(rawUrl, callDiscourse)
// Forbidden:      UI imports, DiscourseClient direct import
// Log tag:        [harmony.cache.short_url]
// Targeted test:  node scripts/test-harmony-regressions.cjs

import { asRecord, readStr } from '../../model/LinuxDoModels';
import { LindoCoreSyncDispatcher } from '../LindoCoreBridge';
import { DiscourseCallResult, LindoDiscourseClient } from '../LindoDiscourseClient';
import { ArkWebApiBridge } from '../ArkWebApiBridge';
import { NetworkPolicyEngine } from '../NetworkPolicyEngine';

export class UploadShortUrlResolver {
  private static readonly MAX_SHORT_URL_CACHE: number = 400;
  private static readonly SHORT_UPLOAD_PATH_RE: RegExp =
    /^https?:\/\/(?:www\.)?linux\.do\/uploads\/short-url\/([A-Za-z0-9_.-]+)(?:[?#].*)?$/i;
  private static readonly SHORT_UPLOAD_TOKEN_RE: RegExp = /^[A-Za-z0-9_.-]+$/;

  private static uploadShortUrlCache: Map<string, string> = new Map<string, string>();
  private static inFlightShortUrlLookups: Map<string, Promise<string>> = new Map<string, Promise<string>>();

  static normalizeShortUploadKey(rawUrl: string): string {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      return LindoDiscourseClient.normalizeShortUploadKey(rawUrl);
    }
    const trimmed: string = rawUrl.trim();
    if (trimmed.length === 0) {
      return '';
    }
    if (trimmed.toLowerCase().startsWith('upload://')) {
      const cleanToken: string = trimmed.slice('upload://'.length).replace(/^\/+/, '').split('?')[0].split('#')[0];
      return UploadShortUrlResolver.SHORT_UPLOAD_TOKEN_RE.test(cleanToken) ? ('upload://' + cleanToken) : '';
    }
    const m: RegExpExecArray | null = UploadShortUrlResolver.SHORT_UPLOAD_PATH_RE.exec(trimmed);
    if (m === null) {
      return '';
    }
    return 'upload://' + (m[1] ?? '');
  }

  private static putBounded(shortKey: string, fullUrl: string): void {
    if (shortKey.length === 0 || fullUrl.length === 0) {
      return;
    }
    if (UploadShortUrlResolver.uploadShortUrlCache.has(shortKey)) {
      UploadShortUrlResolver.uploadShortUrlCache.delete(shortKey);
    } else if (UploadShortUrlResolver.uploadShortUrlCache.size >= UploadShortUrlResolver.MAX_SHORT_URL_CACHE) {
      const oldest: string | undefined = UploadShortUrlResolver.uploadShortUrlCache.keys().next().value;
      if (oldest !== undefined) {
        UploadShortUrlResolver.uploadShortUrlCache.delete(oldest);
      }
    }
    UploadShortUrlResolver.uploadShortUrlCache.set(shortKey, fullUrl);
  }

  static async resolve(
    rawUrl: string,
    callDiscourse: (op: string, params: Record<string, Object>) => Promise<DiscourseCallResult>
  ): Promise<string> {
    const shortKey: string = UploadShortUrlResolver.normalizeShortUploadKey(rawUrl);
    if (shortKey.length === 0) {
      return '';
    }
    const cached: string | undefined = UploadShortUrlResolver.uploadShortUrlCache.get(shortKey);
    if (cached !== undefined && cached.length > 0) {
      return cached;
    }
    const nowMs: number = Date.now();
    if (
      !ArkWebApiBridge.shared().hasAuthCookie() ||
      NetworkPolicyEngine.getServerRateLimitRemainingMs(nowMs) > 0 ||
      NetworkPolicyEngine.shouldBlockBackgroundForRateLimit(nowMs) ||
      NetworkPolicyEngine.getCfBlockUntilMs(nowMs) > nowMs ||
      ArkWebApiBridge.shared().isBackgroundChallengeCooldownActive() ||
      ArkWebApiBridge.shared().isVerifyingOrHasInFlightForeground()
    ) {
      return '';
    }
    const existing: Promise<string> | undefined = UploadShortUrlResolver.inFlightShortUrlLookups.get(shortKey);
    if (existing !== undefined) {
      return existing;
    }
    const expectedGen: number = ArkWebApiBridge.shared().getSessionGen();
    const job: Promise<string> = (async (): Promise<string> => {
      try {
        const params: Record<string, Object> = {};
        params['shortUrls'] = [shortKey];
        params['singleAttempt'] = true;
        params['background'] = true;
        const res: DiscourseCallResult = await callDiscourse('fetch_upload_short_urls', params);
        if (!res.ok) {
          return '';
        }
        const root: Record<string, Object> | null = asRecord(res.data);
        const resolvedRec: Record<string, Object> | null = asRecord(root !== null ? root['resolved'] : null);
        if (resolvedRec === null) {
          return '';
        }
        let resolvedForCaller: string = '';
        const keys: string[] = Object.keys(resolvedRec);
        for (let i = 0; i < keys.length; i++) {
          const sUrl: string = keys[i];
          const fullUrl: string = readStr(resolvedRec, sUrl, '').trim();
          if (fullUrl.length > 0 && ArkWebApiBridge.shared().getSessionGen() === expectedGen) {
            UploadShortUrlResolver.putBounded(sUrl, fullUrl);
            if (sUrl === shortKey) {
              resolvedForCaller = fullUrl;
            }
          }
        }
        return resolvedForCaller;
      } catch (_err) {
        return '';
      }
    })().finally(() => {
      if (UploadShortUrlResolver.inFlightShortUrlLookups.get(shortKey) === job) {
        UploadShortUrlResolver.inFlightShortUrlLookups.delete(shortKey);
      }
    });
    UploadShortUrlResolver.inFlightShortUrlLookups.set(shortKey, job);
    return job;
  }
}
