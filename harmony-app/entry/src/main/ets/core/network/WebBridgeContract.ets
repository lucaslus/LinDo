// @contract
// Owned state:    none (thin single-track ArkTS adapter delegating bridge classification to Rust lindo-core)
// Inputs/Events:  BridgeHttpResponse, WebBridgeContract, challenge/recovery helpers
// Forbidden:      duplicating Rust challenge classifiers or legacy JS HTTP bridge scripts
// Log tag:        [harmony.web_bridge_contract]
// Targeted test:  node scripts/test-harmony-regressions.cjs

import { HarmonyRustSync } from './LindoCoreSyncDispatcher';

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
