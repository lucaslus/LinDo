// @contract
// Owned state:    none (stateless CookieStore hygiene & subdomain logout helper)
// Inputs/Events:  clearSubdomainCookies, sanitizeStaleClearanceCookiesBeforeVerify
// Forbidden:      UI imports, ArkWebApiBridge direct import
// Log tag:        [harmony.bridge.cookie_jar]
// Targeted test:  node scripts/test-harmony-regressions.cjs

import { webview } from '@kit.ArkWeb';
import { DiagnosticLogger } from '../../diagnostics/DiagnosticLogger';
import { HarmonyLindoWebViewHost } from '../HarmonyLindoWebViewHost';

export class CookieJarGateway {
  private static readonly SUBDOMAIN_COOKIE_HOSTS: string[] = [
    'connect.linux.do',
    'credit.linux.do',
    'cdk.linux.do',
    'hub.linux.do',
    'lottery.linux.do'
  ];
  private static readonly CF_PRESERVED_COOKIE_NAMES: string[] = [
    'cf_clearance',
    '__cf_bm',
    '_cfuvid',
    '__cfuvid',
    '__cflb'
  ];

  static async clearSubdomainCookies(saveCookieAsyncBounded: () => Promise<void>): Promise<void> {
    try {
      for (let h = 0; h < CookieJarGateway.SUBDOMAIN_COOKIE_HOSTS.length; h++) {
        const host: string = CookieJarGateway.SUBDOMAIN_COOKIE_HOSTS[h];
        const origin: string = 'https://' + host;
        const raw: string = webview.WebCookieManager.fetchCookieSync(origin) ?? '';
        const names: Set<string> = new Set<string>();
        names.add('_t');
        names.add('_forum_session');
        if (raw.length > 0) {
          const segs: string[] = raw.split(';');
          for (let i = 0; i < segs.length; i++) {
            const eq: number = segs[i].indexOf('=');
            if (eq > 0) {
              const nm: string = segs[i].slice(0, eq).trim();
              if (nm.length > 0) {
                names.add(nm);
              }
            }
          }
        }
        names.forEach((cookieName: string) => {
          if (CookieJarGateway.CF_PRESERVED_COOKIE_NAMES.includes(cookieName) || cookieName.startsWith('cf_chl_')) {
            return;
          }
          const specs: string[] = [
            cookieName + '=; Max-Age=0; Path=/; Secure; HttpOnly',
            cookieName + '=; Max-Age=0; Domain=' + host + '; Path=/; Secure; HttpOnly',
            cookieName + '=; Max-Age=0; Domain=.' + host + '; Path=/; Secure; HttpOnly'
          ];
          for (let s = 0; s < specs.length; s++) {
            try {
              HarmonyLindoWebViewHost.safeConfigCookieSync(origin, specs[s], false, true);
            } catch (_cfgErr) {
              // ignore individual spec failures
            }
          }
        });
      }
      await saveCookieAsyncBounded();
    } catch (_err) {
      // ignore subdomain cleanup errors
    }
  }

  static async sanitizeStaleClearanceCookiesBeforeVerify(
    maxDurationMs: number,
    purgeIfOnlyChallenged: boolean,
    extractAllCookieValues: (cookieHeader: string, name: string) => string[],
    isClearanceChallenged: (val: string) => boolean,
    saveCookieAsyncBounded: () => Promise<void>
  ): Promise<void> {
    let mainRaw: string = '';
    let wwwRaw: string = '';
    try {
      mainRaw = webview.WebCookieManager.fetchCookieSync('https://linux.do') ?? '';
      wwwRaw = webview.WebCookieManager.fetchCookieSync('https://www.linux.do') ?? '';
    } catch (_err) {
      return;
    }
    const mainVals: string[] = extractAllCookieValues(mainRaw, 'cf_clearance');
    const wwwVals: string[] = extractAllCookieValues(wwwRaw, 'cf_clearance');
    const combined: string[] = mainVals.concat(wwwVals);
    let hasChallenged: boolean = false;
    let allChallenged: boolean = combined.length > 0;
    for (let i = 0; i < combined.length; i++) {
      if (isClearanceChallenged(combined[i])) {
        hasChallenged = true;
      } else {
        allChallenged = false;
      }
    }
    const hasDuplicate: boolean = mainVals.length > 1 || wwwVals.length > 1 || (mainVals.length > 0 && wwwVals.length > 0);
    const shouldPurgeStale: boolean = hasDuplicate || (purgeIfOnlyChallenged && allChallenged);
    if (!shouldPurgeStale) {
      return;
    }
    const origins: string[] = ['https://linux.do', 'https://www.linux.do'];
    const expireSpecs: string[] = [
      'cf_clearance=; Path=/; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT',
      'cf_clearance=; Path=/; Secure; HttpOnly; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT',
      'cf_clearance=; Path=/; Domain=linux.do; Secure; HttpOnly; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT',
      'cf_clearance=; Path=/; Domain=.linux.do; Secure; HttpOnly; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT',
      'cf_clearance=; Path=/; Domain=.linux.do; Secure; HttpOnly; SameSite=None; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT',
      'cf_clearance=; Path=/; Domain=.linux.do; Secure; HttpOnly; SameSite=None; Partitioned; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT'
    ];
    const maxRounds: number = 5;
    const deadlineMs: number = Date.now() + Math.max(400, maxDurationMs);
    let prevRemainingCf: number = combined.length > 0 ? combined.length : 999;
    let remainingCf: number = combined.length;
    let roundsRun: number = 0;
    let timedOut: boolean = false;
    try {
      for (let round = 1; round <= maxRounds; round++) {
        if (Date.now() >= deadlineMs) {
          timedOut = true;
          break;
        }
        roundsRun = round;
        for (let oi = 0; oi < origins.length; oi++) {
          for (let si = 0; si < expireSpecs.length; si++) {
            HarmonyLindoWebViewHost.safeConfigCookieSync(origins[oi], expireSpecs[si], false, true);
          }
        }
        await saveCookieAsyncBounded();
        const afterMain: string = webview.WebCookieManager.fetchCookieSync('https://linux.do') ?? '';
        const afterWww: string = webview.WebCookieManager.fetchCookieSync('https://www.linux.do') ?? '';
        remainingCf =
          extractAllCookieValues(afterMain, 'cf_clearance').length +
          extractAllCookieValues(afterWww, 'cf_clearance').length;
        if (remainingCf === 0 || remainingCf >= prevRemainingCf) {
          break;
        }
        prevRemainingCf = remainingCf;
      }
      DiagnosticLogger.info(
        'NETWORK',
        'SiteVerify',
        '[harmony.bridge.cookie_jar][purge_clearance] session_gen=- req_id=- tab_id=- attempt=' + roundsRun.toString() +
          ' remaining_cf=' + remainingCf.toString() + ' timed_out=' + (timedOut ? 'true' : 'false') +
          ' duplicate=' + (hasDuplicate ? 'true' : 'false') + ' challenged=' + (hasChallenged ? 'true' : 'false')
      );
    } catch (err) {
      DiagnosticLogger.warn('NETWORK', 'SiteVerify', 'sanitizeStaleClearanceCookiesBeforeVerify failed: ' + JSON.stringify(err));
    }
  }
}
