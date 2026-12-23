import { readBool, readNum, readStr } from '../model/LinuxDoModels';
import { HarmonyRustSync, LindoCoreSyncDispatcher } from './LindoCoreSyncDispatcher';

/**
 * 1:1 复刻 Android 端 `AndroidWebViewBridgeContract.kt`：
 * - 单一数学公式推导分阶段超时与原生兜底死线（保证 `nativeTimeoutMs >= jsHardCapMs + 5000`）；
 * - 严格过滤浏览器托管 Header；
 * - 统一 `window.LinDoJsBridge` 同源 fetch + 自动刷新 CSRF + 403/422 过期重置契约。
 */

export class BridgeTimeoutBudget {
  csrfHeaderTimeoutMs: number;
  csrfBodyTimeoutMs: number;
  csrfMaxAttempts: number;
  headerTimeoutMs: number;
  bodyTimeoutMs: number;
  jsHardCapMs: number;
  nativeTimeoutMs: number;

  constructor(
    csrfHeaderTimeoutMs: number,
    csrfBodyTimeoutMs: number,
    csrfMaxAttempts: number,
    headerTimeoutMs: number,
    bodyTimeoutMs: number,
    jsHardCapMs: number,
    nativeTimeoutMs: number
  ) {
    this.csrfHeaderTimeoutMs = csrfHeaderTimeoutMs;
    this.csrfBodyTimeoutMs = csrfBodyTimeoutMs;
    this.csrfMaxAttempts = csrfMaxAttempts;
    this.headerTimeoutMs = headerTimeoutMs;
    this.bodyTimeoutMs = bodyTimeoutMs;
    this.jsHardCapMs = jsHardCapMs;
    this.nativeTimeoutMs = nativeTimeoutMs;
  }
}

export class BridgeHttpRequestConfig {
  reqId: string;
  url: string;
  method: string;
  headers: Record<string, string>;
  formBody: string;
  referer: string;
  csrfOwner: string;
  cachedCsrf: string;
  csrfInCooldown: boolean;
  isBackground: boolean;
  timeouts: BridgeTimeoutBudget;

  constructor(
    reqId: string,
    url: string,
    method: string,
    headers: Record<string, string>,
    formBody: string,
    referer: string,
    csrfOwner: string,
    cachedCsrf: string,
    csrfInCooldown: boolean,
    isBackground: boolean,
    timeouts: BridgeTimeoutBudget
  ) {
    this.reqId = reqId;
    this.url = url;
    this.method = method;
    this.headers = headers;
    this.formBody = formBody;
    this.referer = referer;
    this.csrfOwner = csrfOwner;
    this.cachedCsrf = cachedCsrf;
    this.csrfInCooldown = csrfInCooldown;
    this.isBackground = isBackground;
    this.timeouts = timeouts;
  }
}

export class BridgeHttpResponse {
  supersededRead: boolean = false;
  status: number;
  body: string;
  cfMitigated: string;
  retryAfter: string;
  loggedOutHeader: string;
  cfRay: string;
  serverHeader: string;
  csrfSource: string;
  responseSource: string;
  targetDispatched: boolean;
  rateLimitReset: string;
  isPausedChallengeRead: boolean = false;

  constructor(
    status: number,
    body: string,
    cfMitigated: string = '',
    retryAfter: string = '',
    loggedOutHeader: string = '',
    cfRay: string = '',
    serverHeader: string = '',
    csrfSource: string = '',
    responseSource: string = 'local',
    targetDispatched: boolean = false,
    rateLimitReset: string = ''
  ) {
    this.status = status;
    this.body = body;
    this.cfMitigated = cfMitigated;
    this.retryAfter = retryAfter;
    this.loggedOutHeader = loggedOutHeader;
    this.cfRay = cfRay;
    this.serverHeader = serverHeader;
    this.csrfSource = csrfSource;
    this.responseSource = responseSource;
    this.targetDispatched = targetDispatched;
    this.rateLimitReset = rateLimitReset;
  }

  isStatusAwareCloudflareChallenge(): boolean {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      return HarmonyRustSync.callBool(
        'ug_looks_like_cf_challenge_response',
        '{"status":' + HarmonyRustSync.encodeInt(this.status) +
          ',"rawBody":' + HarmonyRustSync.encodeStr(this.body) +
          ',"cfMitigated":' + HarmonyRustSync.encodeStr(this.cfMitigated) + '}'
      );
    }
    if (this.cfMitigated.toLowerCase().includes('challenge')) {
      return true;
    }
    return (this.status === 403 || this.status === 429 || this.status === 503) && this.isCloudflareChallenge();
  }

  isCloudflareChallenge(): boolean {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      return HarmonyRustSync.callBool(
        'ug_is_bridge_cf_challenge',
        '{"status":' + HarmonyRustSync.encodeInt(this.status) +
          ',"body":' + HarmonyRustSync.encodeStr(this.body) +
          ',"cfMitigated":' + HarmonyRustSync.encodeStr(this.cfMitigated) + '}'
      );
    }
    const trimmedBody: string = this.body.trim();
    const startsWithJson: boolean = trimmedBody.startsWith('{') || trimmedBody.startsWith('[');
    if (startsWithJson && !this.cfMitigated.toLowerCase().includes('challenge')) {
      return false;
    }
    const challengeEligibleStatus: boolean =
      this.status === 200 || this.status === 403 || this.status === 429 || (this.status >= 500 && this.status <= 599);
    if (this.cfMitigated.toLowerCase().includes('challenge')) {
      // Explicit mitigation takes precedence over a JSON body from a proxy.
      return challengeEligibleStatus;
    }
    const sample: string = this.body.slice(0, 4096);
    const lowerSample: string = sample.toLowerCase();
    const hasExplicitChallengeMarker: boolean =
      lowerSample.includes('cf-turnstile') ||
      lowerSample.includes('challenges.cloudflare.com') ||
      lowerSample.includes('cdn-cgi/challenge-platform') ||
      lowerSample.includes('_cf_chl_opt') ||
      lowerSample.includes('id="challenge-running"') ||
      lowerSample.includes('id="challenge-stage"') ||
      lowerSample.includes('enable javascript and cookies to continue');
    // 5xx/502 网关错误页（含 cf-error-details / Something went wrong）若无明确挑战特征，必须按普通服务错误处理，绝不误判为安全盾。
    if (
      (lowerSample.includes('cf-error-details') || lowerSample.includes('something went wrong')) &&
      !hasExplicitChallengeMarker
    ) {
      return false;
    }
    if (challengeEligibleStatus && !startsWithJson) {
      if (hasExplicitChallengeMarker) {
        return true;
      }
      if (/<title>\s*(Just a moment|请稍候|Attention Required|Security Check)/i.test(sample)) {
        return true;
      }
    }
    return false;
  }
}

export const POST_CHALLENGE_SETTLE_WINDOW_MS: number = 1250;
export const POST_CHALLENGE_SETTLE_MAX_BUDGET_MS: number = 2500;
export const POST_CHALLENGE_SETTLE_404_BUDGET_MS: number = 8000;
export const POST_CHALLENGE_SETTLE_POLL_MS: number = 250;
export const FORUM_DOM_SETTLE_WITHOUT_PAGE_FINISH_MS: number = 2500;

/**
 * 验证通过后的 `cf_clearance` 稳定收敛跟踪器（对齐 Android `ClearanceSettleTracker`）：
 * 等待一个全新（不在验证前初始集合中）的 `cf_clearance` 稳定持续 1250ms（总预算上限 2500ms；/challenge 404 为 8000ms），
 * 避免在 Cloudflare 最终跳转轮转 Cookie 尚未落盘时过早关闭验证弹窗。预算超时仅停止轮询，不代表已观测到新票据稳定。
 */
export class ClearanceSettleTracker {
  private initialCleanSet: Set<string> = new Set<string>();
  private readonly initialClearancesArg: string[];
  private startedAtMs: number;
  private settleWindowMs: number;
  private maxBudgetMs: number;
  private lastObserved: string = '';
  private stableSinceMs: number;
  private rustHandle: number = -1;
  settledClearance: string = '';

  constructor(
    initialClearances: string[],
    startedAtMs: number,
    settleWindowMs: number = POST_CHALLENGE_SETTLE_WINDOW_MS,
    maxBudgetMs: number = POST_CHALLENGE_SETTLE_MAX_BUDGET_MS
  ) {
    this.initialClearancesArg = [];
    for (let i = 0; i < initialClearances.length; i++) {
      const cleaned: string = initialClearances[i].trim();
      if (cleaned.length > 0) {
        this.initialCleanSet.add(cleaned);
        this.initialClearancesArg.push(cleaned);
      }
    }
    this.startedAtMs = startedAtMs;
    this.settleWindowMs = settleWindowMs;
    this.maxBudgetMs = maxBudgetMs;
    this.stableSinceMs = startedAtMs;
    this.ensureRustHandle();
  }

  private ensureRustHandle(): number {
    if (!LindoCoreSyncDispatcher.hasInvoker()) {
      return -1;
    }
    if (this.rustHandle <= 0) {
      this.rustHandle = Math.floor(HarmonyRustSync.callNum(
        'ug_settle_create',
        HarmonyRustSync.scopedPrefix() +
          ',"initialClearances":' + HarmonyRustSync.encodeStrArr(this.initialClearancesArg) +
          ',"startedAtMs":' + HarmonyRustSync.encodeInt(this.startedAtMs) +
          ',"settleWindowMs":' + HarmonyRustSync.encodeInt(this.settleWindowMs) +
          ',"maxBudgetMs":' + HarmonyRustSync.encodeInt(this.maxBudgetMs) + '}',
        0
      ));
    }
    return this.rustHandle;
  }

  close(): void {
    if (this.rustHandle > 0 && LindoCoreSyncDispatcher.hasInvoker()) {
      const handle: number = this.rustHandle;
      this.rustHandle = -1;
      HarmonyRustSync.callBool(
        'ug_settle_destroy',
        HarmonyRustSync.scopedPrefix() + ',"handle":' + handle.toString() + '}'
      );
    } else {
      this.rustHandle = -1;
    }
  }

  evaluateAll(observedClearances: string[], nowMs: number): boolean {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const handle: number = this.ensureRustHandle();
      if (handle > 0) {
        const res: Record<string, Object> | null = HarmonyRustSync.callObj(
          'ug_settle_evaluate',
          HarmonyRustSync.scopedPrefix() +
            ',"handle":' + handle.toString() +
            ',"observedClearances":' + HarmonyRustSync.encodeStrArr(observedClearances) +
            ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}'
        );
        if (res !== null) {
          this.settledClearance = HarmonyRustSync.readOptStr(res, 'settledClearance') ?? '';
          const done: boolean = readBool(res, 'done', false);
          if (done) {
            this.close();
          }
          return done;
        }
        this.rustHandle = -1;
      }
    }
    this.settledClearance = '';
    const expired: boolean = (nowMs - this.startedAtMs) >= this.maxBudgetMs;
    const cleaned: string[] = [];
    for (let i = 0; i < observedClearances.length; i++) {
      const t: string = observedClearances[i].trim();
      if (t.length > 0) {
        cleaned.push(t);
      }
    }
    let fresh: string = '';
    for (let i = cleaned.length - 1; i >= 0; i--) {
      if (!this.initialCleanSet.has(cleaned[i])) {
        fresh = cleaned[i];
        break;
      }
    }
    if (fresh.length === 0 || fresh !== this.lastObserved) {
      this.lastObserved = fresh;
      this.stableSinceMs = nowMs;
    } else if ((nowMs - this.stableSinceMs) >= this.settleWindowMs) {
      this.settledClearance = fresh;
    }
    return expired || this.settledClearance.length > 0;
  }
}

export function describeCircuitBreakerRecovery(echActive: boolean, vpnOrProxyActive: boolean): string {
  if (echActive && vpnOrProxyActive) {
    return '站点连续拒收验证结果，当前内置直连通道可能与系统代理/VPN 出口不一致。建议切换为跟随系统网络后重试，或稍后再试。';
  }
  if (echActive) {
    return '站点连续拒收验证结果，请点击重新加载重试，或切换网络环境后再试。';
  }
  if (vpnOrProxyActive) {
    return '站点连续拒收验证结果。检测到当前开启了 VPN 或代理，请确认代理规则中 linux.do 与 challenges.cloudflare.com 走同一固定节点（避免直连分流或自动负载均衡），调整后点击重新加载。';
  }
  return '站点连续拒收验证结果，请切换网络环境后点击重新加载，或稍后再试。';
}

export function isCriticalChallengeWidgetSubresourceFailure(
  host: string,
  description: string = '',
  errorCode: number = 0,
  path: string = ''
): boolean {
  if (LindoCoreSyncDispatcher.hasInvoker()) {
    return HarmonyRustSync.callBool(
      'ug_is_critical_challenge_widget_failure',
      '{"host":' + HarmonyRustSync.encodeStr(host) +
        ',"description":' + HarmonyRustSync.encodeStr(description) +
        ',"path":' + HarmonyRustSync.encodeStr(path) +
        ',"errorCode":' + HarmonyRustSync.encodeInt(errorCode) +
        ',"isChromiumNetError":true}'
    );
  }
  const cleanHost: string = host.trim().toLowerCase().replace(/\.+$/, '');
  if (cleanHost.length === 0) {
    return false;
  }
  const isWidgetHost: boolean = cleanHost === 'challenges.cloudflare.com' ||
    cleanHost.endsWith('.challenges.cloudflare.com') ||
    cleanHost === 'hcaptcha.com' ||
    cleanHost.endsWith('.hcaptcha.com') ||
    cleanHost === 'recaptcha.net' ||
    cleanHost.endsWith('.recaptcha.net');
  if (!isWidgetHost) {
    return false;
  }
  const descTrimmed: string = description.trim();
  const descUpper: string = descTrimmed.toUpperCase();
  if (errorCode === -3 || descUpper.includes('ERR_ABORTED') || descUpper.includes('ERR_BLOCKED_BY_ORB')) {
    return false;
  }
  const cleanPath: string = path.trim().toLowerCase();
  if (cleanPath.includes('/cdn-cgi/challenge-platform/') && (cleanPath.includes('/fo/') || cleanPath.includes('/pat/'))) {
    return false;
  }
  if (errorCode === -1 && descTrimmed.toLowerCase() === 'net::err_failed' && !cleanPath.includes('/turnstile/')) {
    return false;
  }
  return true;
}

export function isChallengeFramePageLoopingConsoleMessage(message: string): boolean {
  if (LindoCoreSyncDispatcher.hasInvoker()) {
    return HarmonyRustSync.callBool(
      'ug_is_challenge_frame_looping_console',
      '{"message":' + HarmonyRustSync.encodeStr(message) + '}'
    );
  }
  const lower: string = message.trim().toLowerCase();
  if (lower.length === 0) {
    return false;
  }
  return lower.includes('/cdn-cgi/challenge-platform/') && lower.includes('page-looping');
}

export const CHALLENGE_LOOP_MIN_RESPONSES: number = 3;
export const CHALLENGE_LOOP_IMMEDIATE_RESPONSES: number = 4;
export const CHALLENGE_LOOP_MIN_ELAPSED_MS: number = 8_000;

export function isVerificationChallengeLooping(
  challengeResponses: number,
  elapsedSinceFirstChallengeMs: number
): boolean {
  if (LindoCoreSyncDispatcher.hasInvoker()) {
    return HarmonyRustSync.callBool(
      'ug_is_verification_challenge_looping',
      '{"challengeResponses":' + HarmonyRustSync.encodeInt(challengeResponses) +
        ',"elapsedSinceFirstChallengeMs":' + HarmonyRustSync.encodeInt(elapsedSinceFirstChallengeMs) + '}'
    );
  }
  return challengeResponses >= CHALLENGE_LOOP_IMMEDIATE_RESPONSES ||
    (challengeResponses >= CHALLENGE_LOOP_MIN_RESPONSES && elapsedSinceFirstChallengeMs >= CHALLENGE_LOOP_MIN_ELAPSED_MS);
}

export function canOfferForceDirectRecovery(
  currentMode: string,
  echSupported: boolean,
  echActive: boolean,
  vpnLockdownYielded: boolean = false,
  hasIpv4Route: boolean = true,
  lastError: string = ''
): boolean {
  if (LindoCoreSyncDispatcher.hasInvoker()) {
    return HarmonyRustSync.callBool(
      'ug_can_offer_force_direct_recovery',
      '{"currentMode":' + HarmonyRustSync.encodeStr(currentMode) +
        ',"echSupported":' + (echSupported ? 'true' : 'false') +
        ',"echActive":' + (echActive ? 'true' : 'false') +
        ',"vpnLockdownYielded":' + (vpnLockdownYielded ? 'true' : 'false') +
        ',"hasIpv4Route":' + (hasIpv4Route ? 'true' : 'false') +
        ',"lastError":' + HarmonyRustSync.encodeStr(lastError) + '}'
    );
  }
  const cleanMode: string = currentMode.trim().toLowerCase();
  return cleanMode !== 'ech_force_direct' &&
    cleanMode !== 'force_direct' &&
    echSupported &&
    !echActive &&
    !vpnLockdownYielded &&
    hasIpv4Route &&
    !lastError.toLowerCase().includes('native library');
}

export function canOfferSmartAutoRecovery(
  currentMode: string,
  echSupported: boolean,
  echActive: boolean,
  vpnOrProxyActive: boolean,
  hasIpv4Route: boolean = true,
  lastError: string = ''
): boolean {
  if (LindoCoreSyncDispatcher.hasInvoker()) {
    return HarmonyRustSync.callBool(
      'ug_can_offer_smart_auto_recovery',
      '{"currentMode":' + HarmonyRustSync.encodeStr(currentMode) +
        ',"echSupported":' + (echSupported ? 'true' : 'false') +
        ',"echActive":' + (echActive ? 'true' : 'false') +
        ',"vpnOrProxyActive":' + (vpnOrProxyActive ? 'true' : 'false') +
        ',"hasIpv4Route":' + (hasIpv4Route ? 'true' : 'false') +
        ',"lastError":' + HarmonyRustSync.encodeStr(lastError) + '}'
    );
  }
  return currentMode === 'system_default' &&
    echSupported &&
    !echActive &&
    !vpnOrProxyActive &&
    hasIpv4Route &&
    !lastError.toLowerCase().includes('native library');
}

export function describeChallengeWidgetSubresourceBlocked(
  vpnOrProxyActive: boolean,
  canEnableSmartEch: boolean
): string {
  if (vpnOrProxyActive) {
    return '安全验证组件（challenges.cloudflare.com）连接被中断。请确认代理规则中该域名与 linux.do 走同一节点（勿分流直连），或关闭 VPN 后开启「智能推荐」直连。';
  }
  if (canEnableSmartEch) {
    return '安全验证组件（challenges.cloudflare.com）连接被中断。当前内置智能直连已关闭，可一键开启「智能推荐」后重试。';
  }
  return '安全验证组件（challenges.cloudflare.com）连接中断，请检查网络或点击重新加载。';
}

export function describeDirectFailedWithEchDisabled(): string {
  return '无法连接到站点。当前未检测到 VPN/代理，且内置智能直连已关闭（跟随系统网络），可开启「智能推荐」直连后重试。';
}

const FORBIDDEN_JS_HEADERS: string[] = [
  'accept-charset', 'accept-encoding', 'access-control-request-headers',
  'access-control-request-method', 'connection', 'content-length',
  'cookie', 'cookie2', 'date', 'dnt', 'expect', 'host', 'keep-alive',
  'origin', 'referer', 'te', 'trailer', 'transfer-encoding', 'upgrade',
  'upgrade-insecure-requests', 'user-agent', 'via'
];

const LOCAL_GATEWAY_502_PREFIXES: string[] = [
  'DoH unavailable and OS DNS failed for ',
  'DoH unavailable under bypass_vpn for ',
  'OS DNS yielded no clean public addresses for ',
  'upstream boringssl connect ',
  'upstream boringssl ECH rejected for ',
  'upstream tcp connect ',
  'upstream tls handshake timeout for ',
  'upstream ECH connect exhausted retries for ',
  'pooled h2 send ',
  'h2 coalesced send ',
  'h2 handshake: ',
  'h2 sender ready: ',
  'h2 send',
  'http1 handshake: ',
  'http1 ready: ',
  'http1 send',
  'system bridge ',
  'system h2 ',
  'system http1 '
];

const LOCAL_GATEWAY_502_NEEDS_EXTERNAL_ROTATE_PREFIXES: string[] = [
  'DoH unavailable and OS DNS failed for ',
  'DoH unavailable under bypass_vpn for ',
  'OS DNS yielded no clean public addresses for ',
  'pooled h2 send ',
  'h2 coalesced send ',
  'h2 send timeout',
  'http1 send timeout'
];

export class WebBridgeContract {
  static readonly LINUX_DO_ORIGIN: string = 'https://linux.do';
  static readonly BRIDGE_BOOTSTRAP_URL: string = 'https://linux.do/__lindo_bridge__';
  static readonly LOCAL_SVG_RASTER_PREFIX: string = 'https://linux.do/__lindo_svg_raster__/';
  static readonly BRIDGE_BOOTSTRAP_HTML: string =
    '<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="lindo-bridge-document" content="1"><meta name="referrer" content="origin"><title>LinDo Bridge</title></head><body></body></html>';

  static isLocalGatewayTransportFailure502(status: number, rawBody: string): boolean {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      return HarmonyRustSync.callBool(
        'ug_is_local_gateway_502',
        '{"status":' + HarmonyRustSync.encodeInt(status) +
          ',"rawBody":' + HarmonyRustSync.encodeStr(rawBody) + '}'
      );
    }
    if (status !== 502) {
      return false;
    }
    const trimmed: string = rawBody.trimStart();
    if (trimmed.length === 0 || trimmed.startsWith('<') || trimmed.startsWith('{') || trimmed.startsWith('[')) {
      return false;
    }
    for (let i = 0; i < LOCAL_GATEWAY_502_PREFIXES.length; i++) {
      if (trimmed.startsWith(LOCAL_GATEWAY_502_PREFIXES[i])) {
        return true;
      }
    }
    return false;
  }

  static requiresExternalStickyRotateForLocal502(status: number, rawBody: string): boolean {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      return HarmonyRustSync.callBool(
        'ug_requires_external_sticky_rotate_502',
        '{"status":' + HarmonyRustSync.encodeInt(status) +
          ',"rawBody":' + HarmonyRustSync.encodeStr(rawBody) + '}'
      );
    }
    if (!WebBridgeContract.isLocalGatewayTransportFailure502(status, rawBody)) {
      return false;
    }
    const trimmed: string = rawBody.trimStart();
    for (let i = 0; i < LOCAL_GATEWAY_502_NEEDS_EXTERNAL_ROTATE_PREFIXES.length; i++) {
      if (trimmed.startsWith(LOCAL_GATEWAY_502_NEEDS_EXTERNAL_ROTATE_PREFIXES[i])) {
        return true;
      }
    }
    return false;
  }

  static isValidLinuxDoDocumentUrl(url: string): boolean {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      return HarmonyRustSync.callBool(
        'ug_is_valid_linux_do_doc_url',
        '{"url":' + HarmonyRustSync.encodeStr(url) + '}'
      );
    }
    const clean: string = url.trim().toLowerCase();
    return clean === 'https://linux.do' || clean.startsWith('https://linux.do/');
  }

  static computeTimeouts(isRead: boolean, isBackground: boolean): BridgeTimeoutBudget {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const res: Record<string, Object> | null = HarmonyRustSync.callObj(
        'ug_bridge_compute_timeouts',
        '{"isRead":' + (isRead ? 'true' : 'false') +
          ',"isBackground":' + (isBackground ? 'true' : 'false') + '}'
      );
      if (res !== null) {
        return new BridgeTimeoutBudget(
          Math.floor(readNum(res, 'csrfHeaderTimeoutMs', 0)),
          Math.floor(readNum(res, 'csrfBodyTimeoutMs', 0)),
          Math.floor(readNum(res, 'csrfMaxAttempts', 0)),
          Math.floor(readNum(res, 'headerTimeoutMs', 10000)),
          Math.floor(readNum(res, 'bodyTimeoutMs', 12000)),
          Math.floor(readNum(res, 'jsHardCapMs', 22500)),
          Math.floor(readNum(res, 'nativeTimeoutMs', 28500))
        );
      }
    }
    if (isBackground && isRead) {
      return new BridgeTimeoutBudget(0, 0, 0, 7500, 5000, 13000, 19000);
    }
    if (isBackground && !isRead) {
      return new BridgeTimeoutBudget(3500, 2500, 1, 6500, 4500, 16000, 22000);
    }
    if (!isBackground && isRead) {
      return new BridgeTimeoutBudget(0, 0, 0, 10000, 12000, 22500, 28500);
    }
    return new BridgeTimeoutBudget(4000, 3000, 2, 14000, 10000, 30000, 36000);
  }

  static sanitizeJsHeaders(rawHeaders: Map<string, string>, hasSessionCookie: boolean): Record<string, string> {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const pairs: string[] = [];
      rawHeaders.forEach((value: string, key: string) => {
        pairs.push(JSON.stringify(key) + ':' + JSON.stringify(value));
      });
      const res: Record<string, Object> | null = HarmonyRustSync.callObj(
        'ug_bridge_sanitize_headers',
        '{"headers":{' + pairs.join(',') + '}' +
          ',"hasSessionCookie":' + (hasSessionCookie ? 'true' : 'false') +
          ',"stripDiscoursePresent":true}'
      );
      if (res !== null) {
        const cleanSynced: Record<string, string> = {};
        const keys: string[] = Object.keys(res);
        for (let i = 0; i < keys.length; i++) {
          const k: string = keys[i];
          const v: Object | undefined = res[k];
          if (typeof v === 'string') {
            cleanSynced[k] = v as string;
          }
        }
        return cleanSynced;
      }
    }
    const clean: Record<string, string> = {};
    rawHeaders.forEach((value: string, key: string) => {
      const lower: string = key.trim().toLowerCase();
      if (lower.length === 0) {
        return;
      }
      if (FORBIDDEN_JS_HEADERS.includes(lower) || lower.startsWith('sec-') || lower.startsWith('proxy-')) {
        return;
      }
      // Presence is derived from current app activity immediately before dispatch.
      if (lower === 'discourse-present' || (lower === 'discourse-logged-in' && !hasSessionCookie)) {
        return;
      }
      clean[key] = value;
    });
    return clean;
  }

  // A foreground XHR only counts as a visit during the Android 60-second presence window.
  static applyPresenceHeaders(headers: Record<string, string>, authenticated: boolean, background: boolean,
    foreground: boolean, lastActivityMs: number, nowMs: number): void {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const existingKeys: string[] = Object.keys(headers);
      const pairs: string[] = [];
      for (let i = 0; i < existingKeys.length; i++) {
        const k: string = existingKeys[i];
        const v: string | undefined = headers[k];
        if (typeof v === 'string') {
          pairs.push(JSON.stringify(k) + ':' + JSON.stringify(v));
        }
      }
      const res: Record<string, Object> | null = HarmonyRustSync.callObj(
        'ug_bridge_apply_presence_headers',
        '{"headers":{' + pairs.join(',') + '}' +
          ',"authenticated":' + (authenticated ? 'true' : 'false') +
          ',"background":' + (background ? 'true' : 'false') +
          ',"foreground":' + (foreground ? 'true' : 'false') +
          ',"lastActivityMs":' + HarmonyRustSync.encodeInt(lastActivityMs) +
          ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}'
      );
      if (res !== null) {
        const nextKeys: string[] = Object.keys(res);
        for (let i = 0; i < nextKeys.length; i++) {
          const k: string = nextKeys[i];
          const v: Object | undefined = res[k];
          if (typeof v === 'string') {
            headers[k] = v as string;
          }
        }
        return;
      }
    }
    const silent: boolean = background || headers['Discourse-Background'] === 'true' ||
      headers['discourse-background'] === 'true';
    if (authenticated) {
      headers['Discourse-Logged-In'] = 'true';
    }
    if (silent) {
      headers['Discourse-Background'] = 'true';
    } else if (authenticated && foreground && lastActivityMs > 0 && nowMs >= lastActivityMs && nowMs - lastActivityMs < 60000) {
      headers['Discourse-Present'] = 'true';
    }
  }

  static buildHttpBridgeScript(config: BridgeHttpRequestConfig): string {
    const cfgPayload: Record<string, Object> = {
      'reqId': config.reqId,
      'url': config.url,
      'method': config.method.toUpperCase(),
      'headers': config.headers,
      'formBody': config.formBody,
      'referer': config.referer,
      'csrfOwner': config.csrfOwner,
      'nativeCsrf': config.cachedCsrf,
      'csrfInCooldown': config.csrfInCooldown,
      'isBackground': config.isBackground,
      'csrfHeaderTimeoutMs': config.timeouts.csrfHeaderTimeoutMs,
      'csrfBodyTimeoutMs': config.timeouts.csrfBodyTimeoutMs,
      'csrfMaxAttempts': config.timeouts.csrfMaxAttempts,
      'headerTimeoutMs': config.timeouts.headerTimeoutMs,
      'bodyTimeoutMs': config.timeouts.bodyTimeoutMs,
      'jsHardCapMs': config.timeouts.jsHardCapMs
    };
    const cfgJson: string = JSON.stringify(cfgPayload);
    return HARMONY_HTTP_BRIDGE_TEMPLATE_JS.replace('__LINDO_BRIDGE_CFG__', () => cfgJson);
  }
}

const HARMONY_HTTP_BRIDGE_TEMPLATE_JS: string = `
(async function() {
  const cfg = __LINDO_BRIDGE_CFG__;
  window.__lindoActiveHttp = window.__lindoActiveHttp || {};
  window.__lindoCancelHttp = window.__lindoCancelHttp || function(id) {
    const cancelFn = window.__lindoActiveHttp && window.__lindoActiveHttp[id];
    if (cancelFn) {
      delete window.__lindoActiveHttp[id];
      try { cancelFn(); } catch (_) {}
    }
  };
  const reqKey = cfg.reqId;
  const method = cfg.method;
  const isRead = method === 'GET' || method === 'HEAD';
  const jsStartMs = Date.now();
  let bridgePhase = 'init';
  let targetDispatched = false;
  let cancelledByNative = false;
  let reported = false;
  let currentAttemptCtrl = null;
  let timedOutByJs = false;
  let hardCapFired = false;

  function reportHttp(status, body, cfMitigated, retryAfter, loggedOutHeader, cfRay, serverHdr, csrfSrc, responseSource, headers) {
    if (cancelledByNative || reported) return;
    reported = true;
    if (window.LinDoJsBridge && window.LinDoJsBridge.onHttpResultDiag) {
      const reset = (headers && (headers.get('x-ratelimit-reset') || headers.get('ratelimit-reset') || headers.get('x-rate-limit-reset'))) || '';
      window.LinDoJsBridge.onHttpResultDiag(
        reqKey, status, body || '', cfMitigated || '', retryAfter || '',
        loggedOutHeader || '', cfRay || '', serverHdr || '', csrfSrc || '',
        responseSource || 'local', targetDispatched, reset
      );
    }
  }

  if (!window.location || window.location.origin !== 'https://linux.do' || window.location.protocol !== 'https:') {
    const badHref = (window.location && window.location.href) ? String(window.location.href).slice(0, 80) : 'no_location';
    reportHttp(0, '[BRIDGE_DIAG:origin_lost] phase=origin_check jsMs=0 err=OriginMismatch:' + badHref, '', '', '');
    return;
  }

  window.__lindoActiveHttp[reqKey] = function() {
    cancelledByNative = true;
    if (currentAttemptCtrl) {
      try { currentAttemptCtrl.abort(); } catch (_) {}
    }
  };

  const hardCapTimer = setTimeout(function() {
    if (reported || cancelledByNative) return;
    hardCapFired = true;
    timedOutByJs = true;
    if (currentAttemptCtrl) {
      try { currentAttemptCtrl.abort(); } catch (_) {}
    }
    const capTag = bridgePhase.indexOf('csrf') === 0 ? 'csrf_timeout' : 'js_timeout';
    reportHttp(0, '[BRIDGE_DIAG:' + capTag + '] phase=' + bridgePhase + ' jsMs=' + (Date.now() - jsStartMs) + ' err=HardCapTimeout:' + cfg.jsHardCapMs + 'ms', '', '', '');
  }, cfg.jsHardCapMs);

  function remainingHardCapMs() {
    return Math.max(250, cfg.jsHardCapMs - (Date.now() - jsStartMs));
  }

  async function fetchTextWithTimeout(inputUrl, baseOpts, headerTimeoutMs, bodyTimeoutMs, phaseTag) {
    if (cancelledByNative || hardCapFired) throw new Error('Cancelled');
    bridgePhase = phaseTag || 'http_fetch';
    timedOutByJs = false;
    const attemptCtrl = new AbortController();
    currentAttemptCtrl = attemptCtrl;
    const effHeaderMs = Math.min(headerTimeoutMs, remainingHardCapMs());
    let stageTimer = setTimeout(function() {
      timedOutByJs = true;
      try { attemptCtrl.abort(); } catch (_) {}
    }, effHeaderMs);
    try {
      if (phaseTag === 'http_fetch') targetDispatched = true;
      const r = await fetch(inputUrl, Object.assign({}, baseOpts, { signal: attemptCtrl.signal }));
      clearTimeout(stageTimer);
      bridgePhase = (phaseTag || 'http_fetch') + '_body';
      const effBodyMs = Math.min(bodyTimeoutMs || headerTimeoutMs, remainingHardCapMs());
      stageTimer = setTimeout(function() {
        timedOutByJs = true;
        try { attemptCtrl.abort(); } catch (_) {}
      }, effBodyMs);
      const bodyText = await r.text();
      return { resp: r, text: bodyText };
    } finally {
      clearTimeout(stageTimer);
      if (currentAttemptCtrl === attemptCtrl) currentAttemptCtrl = null;
    }
  }

  try {
    const targetUrl = cfg.url;
    const hdrs = Object.assign({}, cfg.headers || {});
    if (!hdrs['Accept'] && !hdrs['accept']) {
      hdrs['Accept'] = 'application/json, text/javascript, */*; q=0.01';
    }
    if (!hdrs['X-Requested-With'] && !hdrs['x-requested-with']) {
      hdrs['X-Requested-With'] = 'XMLHttpRequest';
    }
    if (cfg.isBackground) {
      if (!hdrs['Discourse-Background'] && !hdrs['discourse-background']) {
        hdrs['Discourse-Background'] = 'true';
      }
    }
    const currentOwner = cfg.csrfOwner || '';
    const hadPriorOwner = typeof window.__lindoCsrfCookieOwner === 'string';
    const ownerChanged = hadPriorOwner && window.__lindoCsrfCookieOwner !== currentOwner;
    if (window.__lindoCsrfCookieOwner !== currentOwner) {
      if (ownerChanged) {
        window.__lindoCsrf = null;
        window.__lindoCsrfPromise = null;
      }
      window.__lindoCsrfCookieOwner = currentOwner;
    }
    const nativeCsrf = cfg.nativeCsrf || '';
    if (nativeCsrf && !ownerChanged) {
      window.__lindoCsrf = nativeCsrf;
    }

    const isMessageBus = targetUrl.indexOf('/message-bus/') !== -1;
    const isOtpExchange = targetUrl.indexOf('/session/otp/') !== -1;
    const isApiKeyRevoke = targetUrl.indexOf('/user-api-key/revoke') !== -1 && Boolean(hdrs['User-Api-Key'] || hdrs['user-api-key']);
    let csrfLastStatus = 0;
    let csrfLastBody = '';
    let csrfLastMitigated = '';
    let csrfLastRetryAfter = '';
    let csrfLastHeaders = null;
    let csrfLastCfRay = '';
    let csrfLastServer = '';
    let csrfLastErr = '';
    let csrfTimedOut = false;
    let sharedCsrfFailure = false;
    let csrfSource = (window.__lindoCsrf && String(window.__lindoCsrf).length > 0) ? 'cached' : 'none';

    async function refreshCsrfToken(force) {
      if (!force && window.__lindoCsrf) return window.__lindoCsrf;
      if (cfg.isBackground && cfg.csrfInCooldown && !window.__lindoCsrf && !isOtpExchange) {
        return null;
      }
      if (window.__lindoCsrfPromise) {
        // 共享失败的预检结果，避免单次验证挑战或 429 后并发排队请求再次连发 /session/csrf.json 风暴
        bridgePhase = 'csrf_shared';
        const shared = await window.__lindoCsrfPromise;
        if (shared && shared.token) return shared.token;
        sharedCsrfFailure = true;
        if (shared) {
          csrfLastStatus = shared.csrfLastStatus || 0;
          csrfLastBody = shared.csrfLastBody || '';
          csrfLastMitigated = shared.csrfLastMitigated || '';
          csrfLastRetryAfter = shared.csrfLastRetryAfter || '';
          csrfLastHeaders = shared.csrfLastHeaders || null;
          csrfLastCfRay = shared.csrfLastCfRay || '';
          csrfLastServer = shared.csrfLastServer || '';
          csrfLastErr = shared.csrfLastErr || '';
          csrfTimedOut = Boolean(shared.csrfTimedOut);
        }
        return null;
      }
      const maxAttempts = Math.max(1, cfg.csrfMaxAttempts || 1);
      const pending = (async function() {
        for (let attempt = 0; attempt < maxAttempts; attempt++) {
          if (cancelledByNative || hardCapFired || remainingHardCapMs() < 600 ||
              window.__lindoCsrfCookieOwner !== currentOwner) break;
          if (attempt > 0) {
            await new Promise(function(r) { setTimeout(r, 200); });
            if (window.__lindoCsrfCookieOwner !== currentOwner) break;
          }
          try {
            const csrfHeaders = { 'Accept': 'application/json, text/javascript, */*; q=0.01', 'X-Requested-With': 'XMLHttpRequest' };
            if (cfg.isBackground) csrfHeaders['Discourse-Background'] = 'true';
            const csrfOut = await fetchTextWithTimeout(
              'https://linux.do/session/csrf.json',
              {
                headers: csrfHeaders,
                credentials: 'include',
                cache: 'no-store',
                referrer: 'https://linux.do/',
                referrerPolicy: 'strict-origin-when-cross-origin'
              },
              cfg.csrfHeaderTimeoutMs || 3500,
              cfg.csrfBodyTimeoutMs || 2500,
              'csrf_fetch'
            );
            if (window.__lindoCsrfCookieOwner !== currentOwner || window.__lindoCsrfPromise !== pending) break;
            const csrfResp = csrfOut.resp;
            csrfLastHeaders = csrfResp.headers || null;
            csrfLastStatus = csrfResp.status || 0;
            csrfLastMitigated = (csrfResp.headers && csrfResp.headers.get('cf-mitigated')) || '';
            csrfLastRetryAfter = (csrfResp.headers && csrfResp.headers.get('Retry-After')) || '';
            csrfLastCfRay = (csrfResp.headers && csrfResp.headers.get('cf-ray')) || '';
            csrfLastServer = (csrfResp.headers && csrfResp.headers.get('server')) || '';
            if (csrfResp.ok && !csrfLastMitigated) {
              const csrfData = JSON.parse(csrfOut.text || '{}');
              if (csrfData && csrfData.csrf) {
                window.__lindoCsrf = csrfData.csrf;
                if (window.LinDoJsBridge && window.LinDoJsBridge.onCsrfTokenUpdated) {
                  window.LinDoJsBridge.onCsrfTokenUpdated(csrfData.csrf);
                }
                return csrfData.csrf;
              }
            } else {
              csrfLastBody = csrfOut.text || '';
              if (csrfLastMitigated || csrfResp.status === 429 || csrfResp.status === 401 || csrfResp.status === 403 || csrfResp.status === 503) {
                break;
              }
            }
          } catch (csrfErr) {
            csrfTimedOut = timedOutByJs;
            csrfLastErr = String(csrfErr || '');
          }
        }
        return null;
      })().then(function(token) {
        return {
          token: token,
          csrfLastStatus: csrfLastStatus,
          csrfLastBody: csrfLastBody,
          csrfLastMitigated: csrfLastMitigated,
          csrfLastRetryAfter: csrfLastRetryAfter,
          csrfLastHeaders: csrfLastHeaders,
          csrfLastCfRay: csrfLastCfRay,
          csrfLastServer: csrfLastServer,
          csrfLastErr: csrfLastErr,
          csrfTimedOut: csrfTimedOut
        };
      });
      window.__lindoCsrfPromise = pending;
      try {
        const resObj = await pending;
        return resObj ? resObj.token : null;
      } finally {
        if (window.__lindoCsrfPromise === pending) {
          window.__lindoCsrfPromise = null;
        }
      }
    }

    if (!isRead && !isApiKeyRevoke) {
      const metaCsrf = document.querySelector && document.querySelector('meta[name="csrf-token"]');
      const cachedCsrf = isOtpExchange ? null : (window.__lindoCsrf || (!window.__lindoIgnoreDomCsrf && metaCsrf && metaCsrf.content));
      const token = cachedCsrf || (isMessageBus ? null : (await refreshCsrfToken(isOtpExchange)));
      if (window.__lindoCsrfCookieOwner !== currentOwner) {
        reportHttp(0, '[BRIDGE_DIAG:csrf_failed] phase=csrf_owner_changed', '', '', '');
        return;
      }
      csrfSource = sharedCsrfFailure ? 'shared' : (cachedCsrf ? 'cached' : (token ? 'fetched' : 'none'));
      if (!token && !isMessageBus) {
        if (csrfLastStatus > 0) {
          reportHttp(csrfLastStatus, csrfLastBody || '{"errors":["CSRF token unavailable"]}', csrfLastMitigated, csrfLastRetryAfter, '', csrfLastCfRay, csrfLastServer, csrfSource, 'csrf', csrfLastHeaders);
        } else {
          const csrfTag = csrfTimedOut ? 'csrf_timeout' : 'csrf_failed';
          reportHttp(0, '[BRIDGE_DIAG:' + csrfTag + '] phase=csrf_fetch err=' + csrfLastErr, csrfLastMitigated, csrfLastRetryAfter, '', csrfLastCfRay, csrfLastServer, csrfSource, 'csrf', csrfLastHeaders);
        }
        return;
      }
      if (token) {
        hdrs['X-CSRF-Token'] = token;
      }
    }

    const bodyStr = cfg.formBody || '';
    const hasBody = !isRead && (bodyStr.length > 0 || method === 'POST');
    if (hasBody) {
      hdrs['Content-Type'] = 'application/x-www-form-urlencoded; charset=UTF-8';
    }
    const reqOpts = {
      method: method,
      headers: Object.assign({}, hdrs),
      credentials: 'include',
      cache: isRead ? 'no-store' : 'default',
      referrer: cfg.referer || 'https://linux.do/',
      referrerPolicy: 'strict-origin-when-cross-origin'
    };
    if (hasBody) reqOpts.body = bodyStr;
    if (isOtpExchange) reqOpts.redirect = 'manual';

    const out = await fetchTextWithTimeout(targetUrl, reqOpts, cfg.headerTimeoutMs, cfg.bodyTimeoutMs, 'http_fetch');
    const resp = out.resp;
    const text = out.text;
    const cfMitigated = (resp && resp.headers && resp.headers.get('cf-mitigated')) || '';
    const cfRay = (resp && resp.headers && resp.headers.get('cf-ray')) || '';
    const serverHdr = (resp && resp.headers && resp.headers.get('server')) || '';
    if (!isRead && !isOtpExchange && !isMessageBus && !cfMitigated && (resp.status === 403 || resp.status === 422) && /csrf|invalid authenticity token|bad csrf/i.test(text)) {
      window.__lindoCsrf = null;
      window.__lindoIgnoreDomCsrf = true;
      if (window.LinDoJsBridge && window.LinDoJsBridge.onCsrfTokenUpdated) {
        window.LinDoJsBridge.onCsrfTokenUpdated('');
      }
    }
    const loggedOutHeader = (resp && resp.headers && resp.headers.get('discourse-logged-out')) || '';
    if (isOtpExchange && resp && resp.type === 'opaqueredirect') {
      reportHttp(302, '', '', '', '', cfRay, serverHdr, csrfSource, 'target', resp.headers);
      return;
    }
    reportHttp(resp.status, text, cfMitigated, resp.headers ? resp.headers.get('Retry-After') : '', loggedOutHeader, cfRay, serverHdr, csrfSource, 'target', resp.headers);
  } catch (err) {
    const diagTag = cancelledByNative ? 'native_cancelled' : ((timedOutByJs || hardCapFired) ? 'js_timeout' : 'js_fetch_err');
    reportHttp(0, '[BRIDGE_DIAG:' + diagTag + '] phase=' + bridgePhase + ' jsMs=' + (Date.now() - jsStartMs) + ' err=' + String(err || ''), '', '', '');
  } finally {
    clearTimeout(hardCapTimer);
    if (window.__lindoActiveHttp) delete window.__lindoActiveHttp[reqKey];
  }
})();
`;
