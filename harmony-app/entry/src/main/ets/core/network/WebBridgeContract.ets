// @contract
// Owned state:    none (thin single-track ArkTS adapter delegating bridge classification to Rust lindo-core)
// Inputs/Events:  BridgeHttpResponse, WebBridgeContract, challenge/recovery helpers
// Forbidden:      duplicating Rust challenge classifiers or legacy JS HTTP bridge scripts
// Log tag:        [harmony.web_bridge_contract]
// Targeted test:  node scripts/test-harmony-regressions.cjs

import { HarmonyRustSync } from './LindoCoreSyncDispatcher';
import { asArray, readBool, readStr } from '../model/LinuxDoModels';

export class BridgeHttpResponse {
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

  isCloudflareChallenge(): boolean {
    return HarmonyRustSync.callBool(
      'ug_is_bridge_cf_challenge',
      '{"status":' + HarmonyRustSync.encodeInt(this.status) +
        ',"body":' + HarmonyRustSync.encodeStr(this.body) +
        ',"cfMitigated":' + HarmonyRustSync.encodeStr(this.cfMitigated) + '}'
    );
  }
}

export function isCriticalChallengeWidgetSubresourceFailure(
  host: string,
  description: string = '',
  errorCode: number = 0,
  path: string = ''
): boolean {
  return HarmonyRustSync.callBool(
    'ug_is_critical_challenge_widget_failure',
    '{"host":' + HarmonyRustSync.encodeStr(host) +
      ',"description":' + HarmonyRustSync.encodeStr(description) +
      ',"path":' + HarmonyRustSync.encodeStr(path) +
      ',"errorCode":' + HarmonyRustSync.encodeInt(errorCode) +
      ',"isChromiumNetError":true}'
  );
}

export function isChallengeFramePageLoopingConsoleMessage(message: string): boolean {
  return HarmonyRustSync.callBool(
    'ug_is_challenge_frame_looping_console',
    '{"message":' + HarmonyRustSync.encodeStr(message) + '}'
  );
}

export const CHALLENGE_LOOP_MIN_RESPONSES: number = 3;
export const CHALLENGE_LOOP_IMMEDIATE_RESPONSES: number = 4;
export const CHALLENGE_LOOP_MIN_ELAPSED_MS: number = 8_000;

export function isVerificationChallengeLooping(
  challengeResponses: number,
  elapsedSinceFirstChallengeMs: number
): boolean {
  return HarmonyRustSync.callBool(
    'ug_is_verification_challenge_looping',
    '{"challengeResponses":' + HarmonyRustSync.encodeInt(challengeResponses) +
      ',"elapsedSinceFirstChallengeMs":' + HarmonyRustSync.encodeInt(elapsedSinceFirstChallengeMs) + '}'
  );
}

export function canOfferForceDirectRecovery(
  currentMode: string,
  echSupported: boolean,
  echActive: boolean,
  vpnLockdownYielded: boolean = false,
  hasIpv4Route: boolean = true,
  lastError: string = ''
): boolean {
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

export function canOfferSmartAutoRecovery(
  currentMode: string,
  echSupported: boolean,
  echActive: boolean,
  vpnOrProxyActive: boolean,
  hasIpv4Route: boolean = true,
  lastError: string = ''
): boolean {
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

export class ColdStartSessionRescueDecision {
  readonly shouldAttempt: boolean;
  readonly preferredOwner: string;
  readonly failedTokenForRescue: string;
  readonly reason: string;

  constructor(
    shouldAttempt: boolean,
    preferredOwner: string,
    failedTokenForRescue: string,
    reason: string
  ) {
    this.shouldAttempt = shouldAttempt;
    this.preferredOwner = preferredOwner;
    this.failedTokenForRescue = failedTokenForRescue;
    this.reason = reason;
  }
}

export function evaluateColdStartSessionRescue(
  authRequired: boolean,
  signingIn: boolean,
  generationMatches: boolean,
  initialToken: string,
  lastPersistedRuntimeToken: string,
  activeOwner: string,
  lastUsername: string,
  hasFallbackCandidate: boolean
): ColdStartSessionRescueDecision {
  const args: string =
    '{"authRequired":' + (authRequired ? 'true' : 'false') +
    ',"signingIn":' + (signingIn ? 'true' : 'false') +
    ',"generationMatches":' + (generationMatches ? 'true' : 'false') +
    ',"initialToken":' + HarmonyRustSync.encodeStr(initialToken) +
    ',"lastPersistedRuntimeToken":' + HarmonyRustSync.encodeStr(lastPersistedRuntimeToken) +
    ',"activeOwner":' + HarmonyRustSync.encodeStr(activeOwner) +
    ',"lastUsername":' + HarmonyRustSync.encodeStr(lastUsername) +
    ',"hasFallbackCandidate":' + (hasFallbackCandidate ? 'true' : 'false') + '}';
  const res: Record<string, Object> | null = HarmonyRustSync.callObj('ug_evaluate_cold_start_session_rescue', args);
  if (res === null) {
    return new ColdStartSessionRescueDecision(false, '', '', 'core_unavailable');
  }
  return new ColdStartSessionRescueDecision(
    readBool(res, 'shouldAttempt', false),
    readStr(res, 'preferredOwner', ''),
    readStr(res, 'failedTokenForRescue', ''),
    readStr(res, 'reason', '')
  );
}

export class InPlaceNetworkSwitchDecision {
  show: boolean = false;
  reason: string = 'none';
  currentMode: string = 'ech_force_direct';
  recommendedMode: string = '';
  title: string = '';
  subtitle: string = '';
  primaryActionLabel: string = '';
  availableModes: string[] = [];
  suppressReason: string = '';
}

export function decideInPlaceNetworkSwitch(
  isBackground: boolean,
  isOffline: boolean,
  httpStatus: number,
  retryAfterSecs: number,
  isCfChallenge: boolean,
  errorText: string,
  echSupported: boolean,
  echMode: string,
  proxyOrVpnActive: boolean,
  vpnYielded: boolean
): InPlaceNetworkSwitchDecision {
  const out: InPlaceNetworkSwitchDecision = new InPlaceNetworkSwitchDecision();
  const args: string =
    '{"isBackground":' + (isBackground ? 'true' : 'false') +
    ',"isOffline":' + (isOffline ? 'true' : 'false') +
    ',"httpStatus":' + HarmonyRustSync.encodeInt(httpStatus) +
    ',"retryAfterSecs":' + HarmonyRustSync.encodeInt(retryAfterSecs) +
    ',"isCfChallenge":' + (isCfChallenge ? 'true' : 'false') +
    ',"errorText":' + HarmonyRustSync.encodeStr(errorText) +
    ',"echSupported":' + (echSupported ? 'true' : 'false') +
    ',"echMode":' + HarmonyRustSync.encodeStr(echMode) +
    ',"proxyOrVpnActive":' + (proxyOrVpnActive ? 'true' : 'false') +
    ',"vpnYielded":' + (vpnYielded ? 'true' : 'false') + '}';
  const res: Record<string, Object> | null = HarmonyRustSync.callObj('ug_decide_in_place_network_switch', args);
  if (res === null) {
    return out;
  }
  out.show = readBool(res, 'show', false);
  out.reason = readStr(res, 'reason', 'none');
  out.currentMode = readStr(res, 'currentMode', echMode);
  out.recommendedMode = readStr(res, 'recommendedMode', '');
  out.title = readStr(res, 'title', '');
  out.subtitle = readStr(res, 'subtitle', '');
  out.primaryActionLabel = readStr(res, 'primaryActionLabel', '');
  out.suppressReason = readStr(res, 'suppressReason', '');
  const rawModes: Object[] = asArray(res['availableModes']);
  const parsedModes: string[] = [];
  for (let i = 0; i < rawModes.length; i++) {
    if (typeof rawModes[i] === 'string') {
      parsedModes.push(rawModes[i] as string);
    }
  }
  out.availableModes = parsedModes.length > 0 ? parsedModes : ['ech_force_direct', 'smart_auto', 'system_default'];
  return out;
}

export class SessionExpiryAttribution {
  attribution: string = 'server_revoked_or_expired';
  echMode: string = 'ech_force_direct';
  proxyOrVpnActive: boolean = false;
  vpnYielded: boolean = false;
  recommendedMode: string = '';
  summary: string = '';
}

export function classifySessionExpiryAttribution(
  echMode: string,
  proxyOrVpnActive: boolean,
  vpnYielded: boolean,
  recent429Count: number = 0,
  recentConnectFailures: number = 0,
  recentPopHops: number = 0
): SessionExpiryAttribution {
  const out: SessionExpiryAttribution = new SessionExpiryAttribution();
  const args: string =
    '{"echMode":' + HarmonyRustSync.encodeStr(echMode) +
    ',"proxyOrVpnActive":' + (proxyOrVpnActive ? 'true' : 'false') +
    ',"vpnYielded":' + (vpnYielded ? 'true' : 'false') +
    ',"recent429Count":' + HarmonyRustSync.encodeInt(recent429Count) +
    ',"recentConnectFailures":' + HarmonyRustSync.encodeInt(recentConnectFailures) +
    ',"recentPopHops":' + HarmonyRustSync.encodeInt(recentPopHops) + '}';
  const res: Record<string, Object> | null = HarmonyRustSync.callObj('ug_classify_session_expiry_attribution', args);
  if (res === null) {
    return out;
  }
  out.attribution = readStr(res, 'attribution', 'server_revoked_or_expired');
  out.echMode = readStr(res, 'echMode', echMode);
  out.proxyOrVpnActive = readBool(res, 'proxyOrVpnActive', proxyOrVpnActive);
  out.vpnYielded = readBool(res, 'vpnYielded', vpnYielded);
  out.recommendedMode = readStr(res, 'recommendedMode', '');
  out.summary = readStr(res, 'summary', '');
  return out;
}

export function noteSessionLoginCommitted(nowMs: number = Date.now(), scope: string = 'harmony'): void {
  HarmonyRustSync.callBool(
    'ug_session_auth_note_login',
    '{"scope":' + HarmonyRustSync.encodeStr(scope) + ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}'
  );
}

export function noteSessionAuthenticatedEvidence(scope: string = 'harmony'): void {
  HarmonyRustSync.callBool(
    'ug_session_auth_note_authenticated',
    '{"scope":' + HarmonyRustSync.encodeStr(scope) + '}'
  );
}

export function evaluateSessionExpiryWithCore(
  hasCurrentUser: boolean,
  accountChangePending: boolean,
  tokenVerifiedSeeded: boolean,
  httpStatus: number,
  isCfChallenge: boolean,
  confirmedGuestPayload: boolean,
  nowMs: number = Date.now(),
  scope: string = 'harmony'
): boolean {
  const args: string =
    '{"scope":' + HarmonyRustSync.encodeStr(scope) +
    ',"hasCurrentUser":' + (hasCurrentUser ? 'true' : 'false') +
    ',"accountChangePending":' + (accountChangePending ? 'true' : 'false') +
    ',"tokenVerifiedSeeded":' + (tokenVerifiedSeeded ? 'true' : 'false') +
    ',"httpStatus":' + HarmonyRustSync.encodeInt(httpStatus) +
    ',"isCfChallenge":' + (isCfChallenge ? 'true' : 'false') +
    ',"confirmedGuestPayload":' + (confirmedGuestPayload ? 'true' : 'false') +
    ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}';
  const res: Record<string, Object> | null = HarmonyRustSync.callObj('ug_session_auth_evaluate_expiry', args);
  if (res === null) {
    return confirmedGuestPayload && httpStatus === 200 && !isCfChallenge && hasCurrentUser && !accountChangePending;
  }
  return readBool(res, 'confirmExpired', false);
}

export class WebBridgeContract {
  static readonly LINUX_DO_ORIGIN: string = 'https://linux.do';
  static readonly BRIDGE_BOOTSTRAP_URL: string = 'https://linux.do/__lindo_bridge__';
  static readonly LOCAL_SVG_RASTER_PREFIX: string = 'https://linux.do/__lindo_svg_raster__/';
  static readonly BRIDGE_BOOTSTRAP_HTML: string =
    '<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="lindo-bridge-document" content="1"><meta name="referrer" content="origin"><title>LinDo Bridge</title></head><body></body></html>';

  static isLocalGatewayTransportFailure502(status: number, rawBody: string): boolean {
    return HarmonyRustSync.callBool(
      'ug_is_local_gateway_502',
      '{"status":' + HarmonyRustSync.encodeInt(status) +
        ',"rawBody":' + HarmonyRustSync.encodeStr(rawBody) + '}'
    );
  }

  static requiresExternalStickyRotateForLocal502(status: number, rawBody: string): boolean {
    return HarmonyRustSync.callBool(
      'ug_requires_external_sticky_rotate_502',
      '{"status":' + HarmonyRustSync.encodeInt(status) +
        ',"rawBody":' + HarmonyRustSync.encodeStr(rawBody) + '}'
    );
  }

  static isValidLinuxDoDocumentUrl(url: string): boolean {
    return HarmonyRustSync.callBool(
      'ug_is_valid_linux_do_doc_url',
      '{"url":' + HarmonyRustSync.encodeStr(url) + '}'
    );
  }
}
