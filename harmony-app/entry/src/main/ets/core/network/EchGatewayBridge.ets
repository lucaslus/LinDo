import { common } from '@kit.AbilityKit';
import { webview } from '@kit.ArkWeb';
import { deviceInfo } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { connection } from '@kit.NetworkKit';
import echNative from 'liblindo_ech_napi.so';
import { DiagnosticLogger } from '../diagnostics/DiagnosticLogger';
import { asRecord, readBool, readNum, readStr } from '../model/LinuxDoModels';
import { SessionStore } from '../storage/SessionStore';
import { NetworkPolicyEngine } from './NetworkPolicyEngine';
import { HarmonyRustSync } from './LindoCoreSyncDispatcher';
import { LindoCoreBridge } from './LindoCoreBridge';
import {
  ActiveEchDirectKeepaliveDecision,
  evaluateActiveEchDirectKeepalive,
  resetActiveEchDirectKeepalive,
} from './WebBridgeContract';
import {
  FakeIpProbeHistory,
  ForumProxyMatcher,
  NetworkHistory,
  SystemDnsClassification,
  classifySystemDnsAddresses,
} from './NetworkHistory';

export const APP_STORAGE_ECH_READY: string = 'lindoEchReady';

export type EchRoutingMode = 'ech_force_direct' | 'smart_auto' | 'system_default';

export function normalizeEchRoutingMode(raw: string): EchRoutingMode {
  const parsed: string = HarmonyRustSync.callStr(
    'ug_ech_parse_mode',
    '{"rawMode":' + HarmonyRustSync.encodeStr(raw) + '}',
    ''
  );
  if (parsed === 'ech_force_direct' || parsed === 'smart_auto' || parsed === 'system_default') {
    return parsed;
  }
  const clean: string = raw.trim().toLowerCase();
  if (clean === 'ech_force_direct' || clean === 'force_direct') {
    return 'ech_force_direct';
  }
  if (clean === 'system_default') {
    return 'system_default';
  }
  return 'smart_auto';
}

export function parseChromiumMajorVersion(rawUaOrVersion: string): number {
  const major: number = Math.floor(HarmonyRustSync.callNum(
    'ug_parse_chromium_major_version',
    '{"raw":' + HarmonyRustSync.encodeStr(rawUaOrVersion) + '}',
    0
  ));
  return major > 0 ? major : 0;
}

export class EchStatusSnapshot {
  supported: boolean = false;
  active: boolean = false;
  tlsBridgeOnly: boolean = false;
  mode: EchRoutingMode = 'smart_auto';
  routeMode: string = 'stopped';
  listenPort: number = 0;
  bridgePort: number = 0;
  stickyIp: string = '';
  vpnActive: boolean = false;
  vpnLockdownYielded: boolean = false;
  upstreamFakeIpDetected: boolean = false;
  hasIpv4Route: boolean = true;
  echHandshakeCount: number = 0;
  lastEchAccepted: boolean = false;
  bypassVpnRequested: boolean = false;
  bypassVpnBound: boolean = false;
  apiLevel: number = 0;
  lastError: string = '';
}

class CaMaterial {
  certPem: string;
  keyPem: string;

  constructor(certPem: string, keyPem: string) {
    this.certPem = certPem;
    this.keyPem = keyPem;
  }
}

class ResolvedSystemProxy {
  present: boolean;
  host: string;
  port: number;
  supportedForBridge: boolean;

  constructor(present: boolean, host: string, port: number, supportedForBridge: boolean) {
    this.present = present;
    this.host = host;
    this.port = port;
    this.supportedForBridge = supportedForBridge;
  }
}

export class RouteDecision {
  wantEchDirect: boolean;
  wantTlsBridge: boolean;
  bypassVpn: boolean;
  yielded: boolean;

  constructor(
    wantEchDirect: boolean,
    wantTlsBridge: boolean,
    bypassVpn: boolean = false,
    yielded: boolean = false
  ) {
    this.wantEchDirect = wantEchDirect;
    this.wantTlsBridge = wantTlsBridge;
    this.bypassVpn = bypassVpn;
    this.yielded = yielded;
  }
}

export function decideHarmonyEchRoute(
  mode: EchRoutingMode,
  vpnNow: boolean,
  sysProxyPresent: boolean,
  sysProxySupportedForBridge: boolean,
  fakeIpNow: boolean,
  hasIpv4Route: boolean,
  canBindPhys: boolean = false
): RouteDecision {
  const res: Record<string, Object> | null = HarmonyRustSync.callObj(
    'ug_decide_ech_gateway_route',
    '{"mode":' + HarmonyRustSync.encodeStr(mode) +
      ',"vpnNow":' + (vpnNow ? 'true' : 'false') +
      ',"hasSysProxy":' + (sysProxyPresent ? 'true' : 'false') +
      ',"sysProxySupportedForBridge":' + (sysProxySupportedForBridge ? 'true' : 'false') +
      ',"upstreamFakeIpDetected":' + (fakeIpNow ? 'true' : 'false') +
      ',"hasIpv4Route":' + (hasIpv4Route ? 'true' : 'false') +
      ',"canBindPhys":' + (canBindPhys ? 'true' : 'false') + '}'
  );
  if (res === null) {
    return new RouteDecision(false, false, false, false);
  }
  return new RouteDecision(
    readBool(res, 'wantEchDirect', false),
    readBool(res, 'wantTlsBridge', false),
    readBool(res, 'bypassVpn', false),
    readBool(res, 'yielded', false)
  );
}

class ResolvedNetworkProps {
  handle: connection.NetHandle | null;
  netId: number;
  vpnActive: boolean;
  hasIpv4Route: boolean;
  interfaceName: string;
  gateways: string[];
  dnses: string[];
  domains: string;
  dnsNetworkKey: string;
  bearersStr: string;

  constructor(
    handle: connection.NetHandle | null,
    netId: number,
    vpnActive: boolean,
    hasIpv4Route: boolean,
    interfaceName: string,
    gateways: string[],
    dnses: string[],
    domains: string,
    dnsNetworkKey: string,
    bearersStr: string
  ) {
    this.handle = handle;
    this.netId = netId;
    this.vpnActive = vpnActive;
    this.hasIpv4Route = hasIpv4Route;
    this.interfaceName = interfaceName;
    this.gateways = gateways;
    this.dnses = dnses;
    this.domains = domains;
    this.dnsNetworkKey = dnsNetworkKey;
    this.bearersStr = bearersStr;
  }
}

/**
 * 鸿蒙原生 BoringSSL ECH 网关控制器（对齐 Android `v1.1.61` `EchGatewayManager.kt` + `EchRoutingPolicy.kt` + `NetworkHistory.kt`）：
 * - 严格仅将 RFC 2544 `198.18.0.0/15` 判定为 Fake-IP，配备 15s TTL 与连续 2 次 PUBLIC 滞回保护；
 * - 检测 IPv4 默认出站路由（无 IPv4 路由时自动让行系统网络）与系统代理 `exclusionList` 排除列表；
 * - 24h 加盐网络记忆（`NetworkHistory`）在冷启动提供 provisional 提示且冷启动 DNS 探测限时 250ms 异步收口；
 * - 前台在途请求或验证弹窗活跃时延迟切换路由，避免中途打断用户操作。
 */
export class EchGatewayBridge {
  private static readonly ROUTE_MODE_ECH_DIRECT: number = 0;
  private static readonly ROUTE_MODE_SYSTEM_TLS_BRIDGE: number = 1;
  private static readonly STICKY_ROTATE_COOLDOWN_MS: number = 4000;
  private static readonly RECONCILE_DEBOUNCE_MS: number = 1500;
  private static readonly NETWORK_DNS_WAIT_MS: number = 250;
  private static readonly NETWORK_DNS_TTL_MS: number = 15_000;
  private static readonly PENDING_ROUTE_DEFER_MS: number = 250;
  private static readonly TRANSIENT_KEEPALIVE_RETRY_MS: number = 700;
  private static readonly ROUTING_HISTORY_FILE: string = 'routing-history-v1.json';

  private static snapshot: EchStatusSnapshot = new EchStatusSnapshot();
  private static appContext: common.Context | null = null;
  private static cachedCa: CaMaterial | null = null;
  private static proxyActive: boolean = false;
  private static lastAppliedProxyPort: number = 0;
  private static systemProxyDetected: boolean = false;
  private static vpnDetected: boolean = false;
  private static fakeIpDetected: boolean = false;
  private static started: boolean = false;
  private static nativeListenPort: number = 0;
  private static nativeRouteMode: string = 'stopped';
  private static lastBridgeProxyKey: string = '';
  private static detectedSysProxyEndpoint: string = '';
  private static lastNetSignature: string = '';
  private static initialized: boolean = false;
  private static initPromise: Promise<boolean> | null = null;
  private static reconcileQueue: Promise<void> = Promise.resolve();
  private static reconcileDebounceTimerId: number = -1;
  private static dnsFollowUpTimerId: number = -1;
  private static pendingRouteDeferTimerId: number = -1;
  private static transientKeepaliveTimerId: number = -1;
  private static netCon: connection.NetConnection | null = null;
  private static caCertPath: string = '';
  private static lastStickyRotateAtMs: number = 0;
  private static routeChangedListener: ((reason: string) => void) | null = null;
  private static busyChecker: (() => boolean) | null = null;

  private static networkHistory: NetworkHistory | null = null;
  private static currentDnsNetworkKey: string = '';
  private static currentHistoryKey: string = '';
  private static dnsGeneration: number = 0;
  private static dnsProbeHistory: FakeIpProbeHistory = new FakeIpProbeHistory(false);
  private static lastDnsProbeAtMs: number = 0;
  private static dnsProbeInFlightGen: number = -1;
  private static routeTicketCounter: number = 0;
  private static activeRouteTicket: string = '';
  private static activeRouteTicketHistoryKey: string = '';
  private static activeRouteTicketUsedEch: boolean = false;

  static hasSystemHttpProxyDetected(): boolean {
    return EchGatewayBridge.systemProxyDetected;
  }

  static getActiveSystemProxyKey(): string {
    return EchGatewayBridge.detectedSysProxyEndpoint;
  }

  private static formatDetectedProxyEndpoint(sysProxy: ResolvedSystemProxy): string {
    if (!sysProxy.present || sysProxy.host.trim().length === 0 || sysProxy.port <= 0 || sysProxy.port > 65535) {
      return '';
    }
    const h: string = sysProxy.host.trim();
    const formattedHost: string = (h.indexOf(':') >= 0 && !h.startsWith('['))
      ? ('[' + h + ']')
      : h;
    return formattedHost + ':' + sysProxy.port.toString();
  }

  static hasVpnDetected(): boolean {
    return EchGatewayBridge.vpnDetected;
  }

  static isFakeIpDetected(): boolean {
    return EchGatewayBridge.fakeIpDetected;
  }

  static getCaCertPath(): string {
    return EchGatewayBridge.caCertPath;
  }

  static proxyOverrideDiagnosticTag(): string {
    const port: number = EchGatewayBridge.lastAppliedProxyPort;
    return (EchGatewayBridge.proxyActive && port > 0) ? ('active:' + port.toString()) : 'cleared';
  }

  /**
   * 返回当前可供 `EchImageCache` 等非 ArkWeb NetStack 请求使用的本地 BoringSSL 网关端口：
   * - `EchDirect` 模式返回全量 ECH 端口；
   * - `SystemTlsBridge` 模式返回仅限 NetStack 的 BoringSSL 桥接端口（对齐 Android `activeOkHttpGatewayPort`）。
   */
  static getListenPort(): number {
    if (EchGatewayBridge.snapshot.active && EchGatewayBridge.snapshot.listenPort > 0) {
      return EchGatewayBridge.snapshot.listenPort;
    }
    if (EchGatewayBridge.snapshot.tlsBridgeOnly && EchGatewayBridge.snapshot.bridgePort > 0) {
      return EchGatewayBridge.snapshot.bridgePort;
    }
    return 0;
  }

  static isGatewayActive(): boolean {
    return EchGatewayBridge.started && EchGatewayBridge.getListenPort() > 0;
  }

  static isEchDirectActive(): boolean {
    return EchGatewayBridge.started && EchGatewayBridge.snapshot.active && EchGatewayBridge.snapshot.listenPort > 0;
  }

  static isTlsBridgeOnlyActive(): boolean {
    return EchGatewayBridge.started && EchGatewayBridge.snapshot.tlsBridgeOnly && EchGatewayBridge.snapshot.bridgePort > 0;
  }

  static getRoutingMode(): string {
    return EchGatewayBridge.snapshot.mode;
  }

  static getStickyIp(): string {
    return EchGatewayBridge.snapshot.stickyIp;
  }

  static getActiveRouteMode(): string {
    if (EchGatewayBridge.snapshot.mode === 'system_default') {
      return 'system_default';
    }
    if (EchGatewayBridge.isEchDirectActive()) {
      return 'ech_direct';
    }
    if (EchGatewayBridge.isTlsBridgeOnlyActive()) {
      return 'system_tls_bridge';
    }
    return 'stopped';
  }

  private static lastReportedBrowserMajor: number = -1;
  private static lastAppliedPhysHandle: number = 0;
  private static lastAppliedBypassVpn: boolean = false;

  static syncBrowserUserAgent(userAgent: string): void {
    const major: number = parseChromiumMajorVersion(userAgent);
    if (major <= 0 || major === EchGatewayBridge.lastReportedBrowserMajor) {
      return;
    }
    EchGatewayBridge.lastReportedBrowserMajor = major;
    try {
      if (typeof echNative.setBrowserMajorVersion === 'function') {
        echNative.setBrowserMajorVersion(major);
        DiagnosticLogger.info('NETWORK', 'EchBridge', 'Synced ArkWeb Chromium major=' + major.toString() + ' to native ECH TLS profile');
      }
    } catch (_err) {
      // ignore on older mock shims
    }
  }

  static cloneSnapshot(): EchStatusSnapshot {
    const src: EchStatusSnapshot = EchGatewayBridge.snapshot;
    const copy: EchStatusSnapshot = new EchStatusSnapshot();
    copy.supported = src.supported;
    copy.active = src.active;
    copy.tlsBridgeOnly = src.tlsBridgeOnly;
    copy.mode = src.mode;
    copy.routeMode = src.routeMode;
    copy.listenPort = src.listenPort;
    copy.bridgePort = src.bridgePort;
    copy.stickyIp = src.stickyIp;
    copy.vpnActive = src.vpnActive;
    copy.vpnLockdownYielded = src.vpnLockdownYielded;
    copy.upstreamFakeIpDetected = src.upstreamFakeIpDetected;
    copy.hasIpv4Route = src.hasIpv4Route;
    copy.echHandshakeCount = src.echHandshakeCount;
    copy.lastEchAccepted = src.lastEchAccepted;
    copy.bypassVpnRequested = src.bypassVpnRequested;
    copy.bypassVpnBound = src.bypassVpnBound;
    copy.apiLevel = src.apiLevel;
    copy.lastError = src.lastError;
    return copy;
  }

  static async recheckVpnBypassRoute(timeoutMs: number = 1500): Promise<boolean> {
    const budget: number = Math.max(200, timeoutMs);
    const work: Promise<void> = EchGatewayBridge.enqueueReconcile('vpn_bypass_recheck', true);
    await Promise.race<void>([
      work.catch(() => {}),
      new Promise<void>((resolve: () => void) => {
        setTimeout(() => resolve(), budget);
      })
    ]);
    EchGatewayBridge.refreshNativeStatus();
    return EchGatewayBridge.isEchDirectActive();
  }

  static async awaitReconcileAndProxyReady(timeoutMs: number = 2500): Promise<boolean> {
    const budget: number = Math.max(200, timeoutMs);
    await Promise.race<void>([
      EchGatewayBridge.reconcileQueue.catch(() => {}),
      new Promise<void>((resolve: () => void) => {
        setTimeout(() => resolve(), budget);
      })
    ]);
    return EchGatewayBridge.isEchDirectActive();
  }

  static getStatusSubtitle(): string {
    const s: EchStatusSnapshot = EchGatewayBridge.snapshot;
    if (!s.supported) {
      return '当前系统版本不支持（需 API 20+）';
    }
    if (s.lastError.length > 0 && !s.active && !s.tlsBridgeOnly) {
      return '网关异常：' + s.lastError.slice(0, 48);
    }
    if (s.mode === 'system_default') {
      return '已关闭 · 跟随系统网络';
    }
    if (s.mode === 'ech_force_direct' && s.vpnLockdownYielded && !s.active) {
      return '当前 VPN 禁止绕过 · 已回退代理通道（可将代理切为全局模式或对 Lindo 分应用放行）';
    }
    if ((s.mode === 'smart_auto' || s.mode === 'ech_force_direct') && !s.hasIpv4Route && !s.active) {
      return '当前没有 IPv4 出站路由 · 跟随系统网络';
    }
    if (s.mode === 'smart_auto' && !s.active) {
      if (s.vpnActive || s.upstreamFakeIpDetected || s.vpnLockdownYielded) {
        if (s.upstreamFakeIpDetected) {
          return '检测到旁路由/Fake-IP · 已优先走代理通道';
        }
        return '检测到代理/VPN · 已优先走代理通道';
      }
      return '代理优先 · 使用系统代理或默认网络（不自动启用内置直连）';
    }
    if (!s.active) {
      return '正在初始化 ECH 通道…';
    }
    const ipPart: string = s.stickyIp.length > 0 ? (' · 固定边缘 ' + s.stickyIp) : '';
    return '已开启直连 (ECH' + ipPart + ')';
  }

  static getDiagnosticSummary(): string {
    const s: EchStatusSnapshot = EchGatewayBridge.getSnapshot();
    if (!s.supported) {
      return 'unsupported (api=' + s.apiLevel.toString() + ')';
    }
    let summary: string = 'mode=' + s.mode +
      ' route=' + s.routeMode +
      ' active=' + (s.active ? 'true' : 'false') +
      ' port=' + s.listenPort.toString() +
      ' stickyIp=' + (s.stickyIp.length > 0 ? s.stickyIp : 'pending') +
      ' vpn=' + (s.vpnActive ? 'true' : 'false') +
      ' echCount=' + s.echHandshakeCount.toString() +
      ' lastEch=' + (s.lastEchAccepted ? 'true' : 'false');
    if (s.upstreamFakeIpDetected) {
      summary += ' fakeIp=true';
    }
    if (!s.hasIpv4Route) {
      summary += ' ipv4=false';
    }
    if (s.tlsBridgeOnly && s.bridgePort > 0) {
      summary += ' tlsBridge=true bridgePort=' + s.bridgePort.toString();
    }
    if (s.lastError.length > 0) {
      summary += ' err=' + s.lastError.slice(0, 80);
    }
    return summary;
  }

  static setRouteChangedListener(listener: ((reason: string) => void) | null): void {
    EchGatewayBridge.routeChangedListener = listener;
  }

  static setBusyChecker(checker: (() => boolean) | null): void {
    EchGatewayBridge.busyChecker = checker;
  }

  static isVpnRoute(): boolean {
    return EchGatewayBridge.snapshot.vpnActive;
  }

  static getRouteTicket(): string {
    return EchGatewayBridge.activeRouteTicket;
  }

  static noteSuccessfulRead(ticket: string): void {
    if (ticket.length === 0 || ticket !== EchGatewayBridge.activeRouteTicket) {
      return;
    }
    const hist: NetworkHistory | null = EchGatewayBridge.networkHistory;
    const hKey: string = EchGatewayBridge.activeRouteTicketHistoryKey;
    if (hist !== null && hKey.length > 0) {
      hist.success(hKey, EchGatewayBridge.activeRouteTicketUsedEch, Date.now());
    }
  }

  static clearNetworkMemory(): boolean {
    const hist: NetworkHistory | null = EchGatewayBridge.ensureNetworkHistory(EchGatewayBridge.appContext);
    if (hist !== null) {
      hist.clear();
    }
    EchGatewayBridge.resetDnsProbeState();
    DiagnosticLogger.info('NETWORK', 'EchBridge', 'Cleared persisted network routing memory');
    if (EchGatewayBridge.snapshot.supported && EchGatewayBridge.appContext !== null) {
      EchGatewayBridge.scheduleReconcile('clear_network_memory', 120);
    }
    return true;
  }

  private static resetDnsProbeState(): void {
    EchGatewayBridge.dnsGeneration += 1;
    EchGatewayBridge.currentDnsNetworkKey = '';
    EchGatewayBridge.currentHistoryKey = '';
    EchGatewayBridge.dnsProbeHistory = new FakeIpProbeHistory(false);
    EchGatewayBridge.lastDnsProbeAtMs = 0;
    EchGatewayBridge.dnsProbeInFlightGen = -1;
    if (EchGatewayBridge.dnsFollowUpTimerId >= 0) {
      clearTimeout(EchGatewayBridge.dnsFollowUpTimerId);
      EchGatewayBridge.dnsFollowUpTimerId = -1;
    }
    if (EchGatewayBridge.pendingRouteDeferTimerId >= 0) {
      clearTimeout(EchGatewayBridge.pendingRouteDeferTimerId);
      EchGatewayBridge.pendingRouteDeferTimerId = -1;
    }
  }

  static async setRoutingMode(mode: string): Promise<void> {
    const normalized: EchRoutingMode = normalizeEchRoutingMode(mode);
    const changed: boolean = EchGatewayBridge.snapshot.mode !== normalized;
    EchGatewayBridge.snapshot.mode = normalized;
    SessionStore.saveEchRoutingMode(normalized);
    EchGatewayBridge.resetDnsProbeState();
    EchGatewayBridge.clearTransientKeepaliveTimer();
    DiagnosticLogger.info('NETWORK', 'EchBridge', 'User selected routing mode=' + normalized);
    if (!EchGatewayBridge.snapshot.supported) {
      resetActiveEchDirectKeepalive('harmony');
      return;
    }
    await EchGatewayBridge.enqueueReconcile(changed ? 'user_mode_change' : 'user_mode_refresh', true);
  }

  static shouldMitmHost(host: string): boolean {
    const clean: string = host.trim().replace(/\.$/, '').toLowerCase();
    if (clean.length === 0) {
      return false;
    }
    return clean === 'linux.do' || clean.endsWith('.linux.do') ||
      clean === 'ldstatic.com' || clean.endsWith('.ldstatic.com') ||
      clean === 'idcflare.com' || clean.endsWith('.idcflare.com');
  }

  static getSnapshot(): EchStatusSnapshot {
    if (EchGatewayBridge.started) {
      EchGatewayBridge.refreshNativeStatus();
    }
    return EchGatewayBridge.snapshot;
  }

  /**
   * ArkWeb `onSslErrorEvent` 的 `certChainData` 证书链校验在 API 20 起可用。
   * API 20 以下退回系统直连网络栈，避免在无法验签本地 CA 时触发 SSL 失败。
   */
  private static previewerMockSupported: boolean = false;

  static setPreviewerMockSupported(enabled: boolean): void {
    EchGatewayBridge.previewerMockSupported = enabled;
  }

  static isProxyOverrideSupported(): boolean {
    if (EchGatewayBridge.previewerMockSupported) {
      return true;
    }
    try {
      if (AppStorage.get<string>('__lindoPreviewerEchMock') === 'previewer_api20') {
        return true;
      }
    } catch (_err) {
      // ignore missing AppStorage in isolated unit tests
    }
    return deviceInfo.sdkApiVersion >= 20;
  }

  static initializeAndApply(context: common.Context): Promise<boolean> {
    EchGatewayBridge.appContext = context;
    EchGatewayBridge.snapshot.apiLevel = deviceInfo.sdkApiVersion;
    EchGatewayBridge.snapshot.supported = EchGatewayBridge.isProxyOverrideSupported();
    if (EchGatewayBridge.initialized) {
      return Promise.resolve(EchGatewayBridge.isEchDirectActive());
    }
    if (EchGatewayBridge.initPromise !== null) {
      return EchGatewayBridge.initPromise;
    }
    EchGatewayBridge.initPromise = EchGatewayBridge.initializeInternal(context);
    return EchGatewayBridge.initPromise;
  }

  private static async initializeInternal(context: common.Context): Promise<boolean> {
    EchGatewayBridge.appContext = context;
    EchGatewayBridge.snapshot.apiLevel = deviceInfo.sdkApiVersion;
    EchGatewayBridge.snapshot.supported = EchGatewayBridge.isProxyOverrideSupported();
    await SessionStore.init(context);
    EchGatewayBridge.snapshot.mode = normalizeEchRoutingMode(SessionStore.loadEchRoutingMode());

    if (!EchGatewayBridge.snapshot.supported) {
      DiagnosticLogger.warn('NETWORK', 'EchBridge', 'API < 20 (certChainData unavailable); yielding to system network');
      EchGatewayBridge.initialized = true;
      EchGatewayBridge.syncSnapshotToRustCore();
      AppStorage.setOrCreate<boolean>(APP_STORAGE_ECH_READY, true);
      return false;
    }

    // 无论冷启动是否处于 VPN/代理/Fake-IP/系统默认模式，都必须提前注册网络监听器，
    // 确保后续关闭 VPN/切换网络/调整模式时能够实时晋升或降级 ECH 网关。
    EchGatewayBridge.registerNetworkMonitor();

    try {
      await EchGatewayBridge.enqueueReconcile('cold_start', false);
      EchGatewayBridge.initialized = true;
      AppStorage.setOrCreate<boolean>(APP_STORAGE_ECH_READY, true);
      return EchGatewayBridge.isEchDirectActive();
    } catch (err) {
      EchGatewayBridge.snapshot.lastError = JSON.stringify(err);
      DiagnosticLogger.error('NETWORK', 'EchBridge', 'ECH init exception: ' + EchGatewayBridge.snapshot.lastError);
      EchGatewayBridge.initialized = true;
      AppStorage.setOrCreate<boolean>(APP_STORAGE_ECH_READY, true);
      return false;
    } finally {
      EchGatewayBridge.initPromise = null;
    }
  }

  private static enqueueReconcile(reason: string, notifyIfChanged: boolean): Promise<void> {
    const run = async (): Promise<void> => {
      await EchGatewayBridge.reconcileRoute(reason, notifyIfChanged);
    };
    const next: Promise<void> = EchGatewayBridge.reconcileQueue.then(run, run);
    EchGatewayBridge.reconcileQueue = next.catch(() => {
      // keep reconcile queue alive
    });
    return next;
  }

  private static clearTransientKeepaliveTimer(): void {
    if (EchGatewayBridge.transientKeepaliveTimerId >= 0) {
      clearTimeout(EchGatewayBridge.transientKeepaliveTimerId);
      EchGatewayBridge.transientKeepaliveTimerId = -1;
    }
  }

  private static scheduleTransientKeepaliveRetry(delayMs: number): void {
    EchGatewayBridge.clearTransientKeepaliveTimer();
    const clampedMs: number = Math.max(100, Math.floor(delayMs));
    EchGatewayBridge.transientKeepaliveTimerId = setTimeout(() => {
      EchGatewayBridge.transientKeepaliveTimerId = -1;
      EchGatewayBridge.enqueueReconcile('transient_phys_keepalive_retry', true);
    }, clampedMs);
  }

  private static readNativeLastBindErrno(): number {
    try {
      const raw: string = typeof echNative.getStatusJson === 'function' ? echNative.getStatusJson() : '';
      if (raw.trim().length === 0) {
        return 0;
      }
      const rec: Record<string, Object> | null = asRecord(JSON.parse(raw) as Object);
      if (rec === null) {
        return 0;
      }
      return Math.floor(readNum(rec, 'lastBindErrno', 0));
    } catch (_err) {
      return 0;
    }
  }

  private static scheduleReconcile(reason: string, delayMs: number = EchGatewayBridge.RECONCILE_DEBOUNCE_MS): void {
    if (EchGatewayBridge.reconcileDebounceTimerId >= 0) {
      clearTimeout(EchGatewayBridge.reconcileDebounceTimerId);
      EchGatewayBridge.reconcileDebounceTimerId = -1;
    }
    EchGatewayBridge.reconcileDebounceTimerId = setTimeout(() => {
      EchGatewayBridge.reconcileDebounceTimerId = -1;
      EchGatewayBridge.enqueueReconcile(reason, true);
    }, Math.max(100, delayMs));
  }

  private static decideRoute(
    mode: EchRoutingMode,
    vpnNow: boolean,
    sysProxy: ResolvedSystemProxy,
    fakeIpNow: boolean,
    hasIpv4Route: boolean,
    canBindPhys: boolean = false
  ): RouteDecision {
    return decideHarmonyEchRoute(
      mode,
      vpnNow,
      sysProxy.present,
      sysProxy.supportedForBridge,
      fakeIpNow,
      hasIpv4Route,
      canBindPhys
    );
  }

  private static async findBestPhysicalNonVpnNetId(): Promise<number> {
    try {
      const nets: Array<connection.NetHandle> = await connection.getAllNets();
      let bestNetId: number = 0;
      let bestScore: number = -1;
      for (let i = 0; i < nets.length; i++) {
        const h: connection.NetHandle = nets[i];
        if (!h || h.netId <= 0) {
          continue;
        }
        try {
          const caps: connection.NetCapabilities = await connection.getNetCapabilities(h);
          const bearers: connection.NetBearType[] = caps.bearerTypes ?? [];
          if (bearers.includes(connection.NetBearType.BEARER_VPN)) {
            continue;
          }
          const netCaps: connection.NetCap[] = caps.networkCap ?? [];
          if (netCaps.length > 0 && !netCaps.includes(connection.NetCap.NET_CAPABILITY_INTERNET)) {
            continue;
          }
          let score: number = 1;
          if (bearers.includes(connection.NetBearType.BEARER_WIFI)) {
            score = 3;
          } else if (bearers.includes(connection.NetBearType.BEARER_ETHERNET)) {
            score = 2;
          }
          if (score > bestScore) {
            bestScore = score;
            bestNetId = h.netId;
          }
        } catch (_capErr) {
          // ignore unqueryable handle
        }
      }
      return bestNetId;
    } catch (_err) {
      return 0;
    }
  }

  private static ensureNetworkHistory(ctx: common.Context | null): NetworkHistory | null {
    if (EchGatewayBridge.networkHistory !== null) {
      return EchGatewayBridge.networkHistory;
    }
    if (ctx === null) {
      return null;
    }
    const histPath: string = ctx.filesDir + '/' + EchGatewayBridge.ROUTING_HISTORY_FILE;
    let raw: string | null = null;
    try {
      if (fileIo.accessSync(histPath)) {
        raw = fileIo.readTextSync(histPath);
      }
    } catch (_err) {
      raw = null;
    }
    const persist = (content: string): void => {
      try {
        if (content.length === 0) {
          if (fileIo.accessSync(histPath)) {
            fileIo.unlinkSync(histPath);
          }
          return;
        }
        const tmpPath: string = histPath + '.tmp';
        const fd: fileIo.File = fileIo.openSync(
          tmpPath,
          fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC
        );
        try {
          fileIo.writeSync(fd.fd, content);
        } finally {
          fileIo.closeSync(fd.fd);
        }
        fileIo.renameSync(tmpPath, histPath);
      } catch (_err) {
        // ignore storage errors
      }
    };
    EchGatewayBridge.networkHistory = new NetworkHistory(raw, Date.now(), persist);
    return EchGatewayBridge.networkHistory;
  }

  private static async reconcileRoute(reason: string, notifyIfChanged: boolean): Promise<void> {
    if (!EchGatewayBridge.snapshot.supported) {
      return;
    }
    const ctx: common.Context | null = EchGatewayBridge.appContext;
    if (ctx === null) {
      return;
    }
    const history: NetworkHistory | null = EchGatewayBridge.ensureNetworkHistory(ctx);

    const mode: EchRoutingMode = EchGatewayBridge.snapshot.mode;
    const netProps: ResolvedNetworkProps = await EchGatewayBridge.inspectDefaultNetwork();
    const vpnNow: boolean = netProps.vpnActive;
    const hasIpv4Route: boolean = netProps.hasIpv4Route;
    const sysProxy: ResolvedSystemProxy = await EchGatewayBridge.resolveSystemHttpProxy(netProps.handle);

    // 切换底层网络标识时重置 DNS 探测代次，并从 24h 网络记忆读取 provisional Fake-IP 提示
    if (netProps.dnsNetworkKey !== EchGatewayBridge.currentDnsNetworkKey) {
      EchGatewayBridge.currentDnsNetworkKey = netProps.dnsNetworkKey;
      EchGatewayBridge.dnsGeneration += 1;
      EchGatewayBridge.lastDnsProbeAtMs = 0;
      EchGatewayBridge.dnsProbeInFlightGen = -1;
      const identity: string | null = NetworkHistory.buildIdentity(
        netProps.netId,
        netProps.interfaceName,
        netProps.gateways,
        netProps.dnses,
        netProps.domains
      );
      const hKey: string = (history !== null && identity !== null) ? history.key(identity) : '';
      EchGatewayBridge.currentHistoryKey = hKey;
      const provisionalFake: boolean = (history !== null && hKey.length > 0) ? history.hint(hKey, Date.now()) : false;
      EchGatewayBridge.dnsProbeHistory = new FakeIpProbeHistory(provisionalFake);
      if (provisionalFake) {
        DiagnosticLogger.info('NETWORK', 'EchBridge', 'Loaded provisional Fake-IP hint from 24h NetworkHistory');
      }
    }

    let fakeIpNow: boolean = mode === 'smart_auto' ? EchGatewayBridge.dnsProbeHistory.detected : false;
    if (mode === 'smart_auto' && hasIpv4Route && !vpnNow && !sysProxy.present) {
      fakeIpNow = await EchGatewayBridge.probeUpstreamFakeIpBounded(
        netProps.handle,
        reason === 'cold_start' ? EchGatewayBridge.NETWORK_DNS_WAIT_MS : 600,
        history,
        EchGatewayBridge.currentHistoryKey
      );
    }

    let physNetId: number = 0;
    let canBindPhys: boolean = false;
    let bindErrno: number = 0;
    if (mode === 'ech_force_direct' && vpnNow && hasIpv4Route) {
      physNetId = await EchGatewayBridge.findBestPhysicalNonVpnNetId();
      if (physNetId > 0) {
        try {
          canBindPhys = typeof echNative.canBindNetwork === 'function' && echNative.canBindNetwork(physNetId);
        } catch (_bindErr) {
          canBindPhys = false;
        }
        if (!canBindPhys) {
          bindErrno = EchGatewayBridge.readNativeLastBindErrno();
        }
      }
    }

    const prevRouteMode: string = EchGatewayBridge.getActiveRouteMode();
    const echDirectAlreadyActive: boolean =
      prevRouteMode === 'ech_direct' &&
      EchGatewayBridge.started &&
      EchGatewayBridge.nativeRouteMode === 'ech_direct' &&
      EchGatewayBridge.nativeListenPort > 0;
    const keepalive: ActiveEchDirectKeepaliveDecision = evaluateActiveEchDirectKeepalive(
      mode,
      vpnNow,
      hasIpv4Route,
      echDirectAlreadyActive,
      physNetId,
      canBindPhys,
      bindErrno,
      'harmony',
      Date.now()
    );
    if (keepalive.keepActive) {
      EchGatewayBridge.vpnDetected = vpnNow;
      EchGatewayBridge.systemProxyDetected = sysProxy.present;
      EchGatewayBridge.detectedSysProxyEndpoint = EchGatewayBridge.formatDetectedProxyEndpoint(sysProxy);
      EchGatewayBridge.snapshot.vpnActive = vpnNow || sysProxy.present || fakeIpNow;
      EchGatewayBridge.snapshot.vpnLockdownYielded = false;
      EchGatewayBridge.snapshot.hasIpv4Route = hasIpv4Route;
      const retryMs: number = keepalive.retryAfterMs > 0
        ? keepalive.retryAfterMs
        : EchGatewayBridge.TRANSIENT_KEEPALIVE_RETRY_MS;
      EchGatewayBridge.scheduleTransientKeepaliveRetry(retryMs);
      DiagnosticLogger.info(
        'NETWORK',
        'EchBridge',
        'Keeping active EchDirect gateway on 127.0.0.1:' +
          EchGatewayBridge.nativeListenPort.toString() +
          ' across transient VPN physical-net gap (hit=' +
          keepalive.consecutiveTransientHits.toString() +
          ', physNetId=' + physNetId.toString() +
          ', errno=' + bindErrno.toString() +
          ', reason=' + keepalive.reason +
          ', retryMs=' + retryMs.toString() + ')'
      );
      return;
    }
    EchGatewayBridge.clearTransientKeepaliveTimer();

    const decision: RouteDecision = EchGatewayBridge.decideRoute(mode, vpnNow, sysProxy, fakeIpNow, hasIpv4Route, canBindPhys);
    EchGatewayBridge.snapshot.vpnLockdownYielded = decision.yielded;
    const targetPhysHandle: number = decision.bypassVpn ? physNetId : 0;
    const targetBypassVpn: boolean = decision.bypassVpn && targetPhysHandle > 0;
    const desiredRouteMode: string = decision.wantEchDirect
      ? 'ech_direct'
      : (decision.wantTlsBridge ? 'system_tls_bridge' : 'stopped');

    // 在途前台请求或验证弹窗活跃时，延迟异步 DNS 引发的路由翻转，防止打断当前验证或请求
    if (
      (reason === 'dns_async_update' || reason === 'dns_followup_probe') &&
      desiredRouteMode !== prevRouteMode &&
      EchGatewayBridge.busyChecker !== null &&
      EchGatewayBridge.busyChecker()
    ) {
      if (EchGatewayBridge.pendingRouteDeferTimerId < 0) {
        EchGatewayBridge.pendingRouteDeferTimerId = setTimeout(() => {
          EchGatewayBridge.pendingRouteDeferTimerId = -1;
          EchGatewayBridge.enqueueReconcile(reason, true);
        }, EchGatewayBridge.PENDING_ROUTE_DEFER_MS);
      }
      return;
    }

    const proxyTag: string = sysProxy.present ? (sysProxy.host + ':' + sysProxy.port.toString()) : 'none';
    const netSig: string = 'id=' + netProps.netId.toString() + '|b=' + netProps.bearersStr +
      '|vpn=' + (vpnNow ? '1' : '0') + '|ipv4=' + (hasIpv4Route ? '1' : '0') +
      '|proxy=' + proxyTag + '|fake=' + (fakeIpNow ? '1' : '0');
    const prevNetSig: string = EchGatewayBridge.lastNetSignature;
    const prevProxyActive: boolean = EchGatewayBridge.proxyActive;

    EchGatewayBridge.vpnDetected = vpnNow;
    EchGatewayBridge.systemProxyDetected = sysProxy.present;
    EchGatewayBridge.detectedSysProxyEndpoint = EchGatewayBridge.formatDetectedProxyEndpoint(sysProxy);
    EchGatewayBridge.fakeIpDetected = fakeIpNow;
    EchGatewayBridge.lastNetSignature = netSig;

    EchGatewayBridge.snapshot.vpnActive = vpnNow || sysProxy.present || fakeIpNow;
    EchGatewayBridge.snapshot.upstreamFakeIpDetected = fakeIpNow;
    EchGatewayBridge.snapshot.hasIpv4Route = hasIpv4Route;

    let routeFlipped: boolean = false;

    if (decision.wantEchDirect) {
      if (!EchGatewayBridge.started || EchGatewayBridge.nativeListenPort <= 0) {
        const ca: CaMaterial = EchGatewayBridge.ensureCaMaterial(ctx);
        if (ca.certPem.length === 0 || ca.keyPem.length === 0) {
          EchGatewayBridge.snapshot.lastError = 'CA generation failed';
          DiagnosticLogger.error('NETWORK', 'EchBridge', 'Failed to generate/load ECH CA PEM');
          return;
        }
        let port: number = echNative.startGatewayWithMode(
          ca.certPem,
          ca.keyPem,
          EchGatewayBridge.ROUTE_MODE_ECH_DIRECT,
          '',
          0,
          targetPhysHandle,
          targetBypassVpn
        );
        if (port <= 0) {
          EchGatewayBridge.invalidateCachedCaFiles(ctx);
          const retryCa: CaMaterial = EchGatewayBridge.ensureCaMaterial(ctx);
          if (retryCa.certPem.length > 0 && retryCa.keyPem.length > 0) {
            port = echNative.startGatewayWithMode(
              retryCa.certPem,
              retryCa.keyPem,
              EchGatewayBridge.ROUTE_MODE_ECH_DIRECT,
              '',
              0,
              targetPhysHandle,
              targetBypassVpn
            );
          }
        }
        if (port <= 0) {
          EchGatewayBridge.refreshNativeStatus();
          DiagnosticLogger.error(
            'NETWORK',
            'EchBridge',
            'native startGatewayWithMode(EchDirect) failed: ' + EchGatewayBridge.snapshot.lastError
          );
          return;
        }
        EchGatewayBridge.started = true;
        EchGatewayBridge.nativeListenPort = port;
        EchGatewayBridge.nativeRouteMode = 'ech_direct';
        EchGatewayBridge.lastBridgeProxyKey = '';
        EchGatewayBridge.lastAppliedPhysHandle = targetPhysHandle;
        EchGatewayBridge.lastAppliedBypassVpn = targetBypassVpn;
        routeFlipped = true;
        DiagnosticLogger.info('NETWORK', 'EchBridge', 'Started BoringSSL ECH gateway on 127.0.0.1:' + port.toString() + ' (' + reason + ', bypassVpn=' + (targetBypassVpn ? 'true' : 'false') + ')');
      } else if (EchGatewayBridge.nativeRouteMode !== 'ech_direct') {
        const switched: boolean = echNative.setRouteMode(EchGatewayBridge.ROUTE_MODE_ECH_DIRECT, '', 0);
        if (switched) {
          echNative.updateNetwork(targetPhysHandle, targetBypassVpn);
          EchGatewayBridge.nativeRouteMode = 'ech_direct';
          EchGatewayBridge.lastBridgeProxyKey = '';
          EchGatewayBridge.lastAppliedPhysHandle = targetPhysHandle;
          EchGatewayBridge.lastAppliedBypassVpn = targetBypassVpn;
          if (EchGatewayBridge.caCertPath.length === 0) {
            EchGatewayBridge.caCertPath = ctx.filesDir + '/ech_ca/ca_cert.pem';
          }
          routeFlipped = true;
          DiagnosticLogger.info(
            'NETWORK',
            'EchBridge',
            'Promoted gateway SystemTlsBridge -> EchDirect on 127.0.0.1:' + EchGatewayBridge.nativeListenPort.toString() + ' (' + reason + ', bypassVpn=' + (targetBypassVpn ? 'true' : 'false') + ')'
          );
        } else {
          // 切换失败则重启到 EchDirect
          echNative.stopGateway();
          const ca: CaMaterial = EchGatewayBridge.ensureCaMaterial(ctx);
          if (ca.certPem.length === 0 || ca.keyPem.length === 0) {
            EchGatewayBridge.started = false;
            EchGatewayBridge.nativeListenPort = 0;
            EchGatewayBridge.nativeRouteMode = 'stopped';
            EchGatewayBridge.snapshot.lastError = 'CA generation failed';
            DiagnosticLogger.error('NETWORK', 'EchBridge', 'Failed to generate/load ECH CA PEM');
            return;
          }
          const port: number = echNative.startGatewayWithMode(
            ca.certPem,
            ca.keyPem,
            EchGatewayBridge.ROUTE_MODE_ECH_DIRECT,
            '',
            0,
            targetPhysHandle,
            targetBypassVpn
          );
          if (port <= 0) {
            EchGatewayBridge.started = false;
            EchGatewayBridge.nativeListenPort = 0;
            EchGatewayBridge.nativeRouteMode = 'stopped';
            EchGatewayBridge.refreshNativeStatus();
            return;
          }
          EchGatewayBridge.started = true;
          EchGatewayBridge.nativeListenPort = port;
          EchGatewayBridge.nativeRouteMode = 'ech_direct';
          EchGatewayBridge.lastBridgeProxyKey = '';
          EchGatewayBridge.lastAppliedPhysHandle = targetPhysHandle;
          EchGatewayBridge.lastAppliedBypassVpn = targetBypassVpn;
          routeFlipped = true;
        }
      } else if (
        (prevNetSig.length > 0 && prevNetSig !== netSig) ||
        EchGatewayBridge.lastAppliedPhysHandle !== targetPhysHandle ||
        EchGatewayBridge.lastAppliedBypassVpn !== targetBypassVpn
      ) {
        if (EchGatewayBridge.caCertPath.length === 0) {
          EchGatewayBridge.caCertPath = ctx.filesDir + '/ech_ca/ca_cert.pem';
        }
        if (
          EchGatewayBridge.lastAppliedPhysHandle !== targetPhysHandle ||
          EchGatewayBridge.lastAppliedBypassVpn !== targetBypassVpn
        ) {
          echNative.updateNetwork(targetPhysHandle, targetBypassVpn);
          EchGatewayBridge.lastAppliedPhysHandle = targetPhysHandle;
          EchGatewayBridge.lastAppliedBypassVpn = targetBypassVpn;
        } else {
          echNative.notifyNetworkChanged();
        }
        routeFlipped = true;
      }

      const applied: boolean = await EchGatewayBridge.applyArkWebProxyAsync(EchGatewayBridge.nativeListenPort);
      if (!applied) {
        try {
          echNative.stopGateway();
        } catch (_stopErr) {
          // ignore
        }
        EchGatewayBridge.started = false;
        EchGatewayBridge.nativeListenPort = 0;
        EchGatewayBridge.nativeRouteMode = 'stopped';
        EchGatewayBridge.proxyActive = false;
        EchGatewayBridge.lastAppliedProxyPort = 0;
        EchGatewayBridge.snapshot.active = false;
        EchGatewayBridge.snapshot.tlsBridgeOnly = false;
        EchGatewayBridge.snapshot.listenPort = 0;
        EchGatewayBridge.snapshot.bridgePort = 0;
        EchGatewayBridge.snapshot.routeMode = 'stopped';
        DiagnosticLogger.warn('NETWORK', 'EchBridge', 'ProxyOverride not applied; stopped local ECH gateway cleanly');
        return;
      }

      EchGatewayBridge.snapshot.active = true;
      EchGatewayBridge.snapshot.tlsBridgeOnly = false;
      EchGatewayBridge.snapshot.listenPort = EchGatewayBridge.nativeListenPort;
      EchGatewayBridge.snapshot.bridgePort = 0;
      EchGatewayBridge.snapshot.routeMode = 'ech_direct';
      EchGatewayBridge.refreshNativeStatus();
    } else if (decision.wantTlsBridge) {
      // ArkWeb 必须移除 ProxyOverride 以便直走系统 VPN / 代理 / Fake-IP TUN，避免双重代理或断流
      if (EchGatewayBridge.proxyActive) {
        await EchGatewayBridge.clearArkWebProxyAsync();
        routeFlipped = true;
      }
      const bridgeHost: string = sysProxy.present && sysProxy.supportedForBridge ? sysProxy.host : '';
      const bridgePortArg: number = sysProxy.present && sysProxy.supportedForBridge ? sysProxy.port : 0;
      const bridgeKey: string = bridgeHost + ':' + bridgePortArg.toString();

      if (!EchGatewayBridge.started || EchGatewayBridge.nativeListenPort <= 0) {
        const ca: CaMaterial = EchGatewayBridge.ensureCaMaterial(ctx);
        if (ca.certPem.length > 0 && ca.keyPem.length > 0) {
          const port: number = echNative.startGatewayWithMode(
            ca.certPem,
            ca.keyPem,
            EchGatewayBridge.ROUTE_MODE_SYSTEM_TLS_BRIDGE,
            bridgeHost,
            bridgePortArg
          );
          if (port > 0) {
            EchGatewayBridge.started = true;
            EchGatewayBridge.nativeListenPort = port;
            EchGatewayBridge.nativeRouteMode = 'system_tls_bridge';
            EchGatewayBridge.lastBridgeProxyKey = bridgeKey;
            DiagnosticLogger.info(
              'NETWORK',
              'EchBridge',
              'Started NetStack-only SystemTlsBridge on 127.0.0.1:' + port.toString() +
                ' (vpn=' + (vpnNow ? '1' : '0') + ', fakeIp=' + (fakeIpNow ? '1' : '0') +
                ', sysProxy=' + (bridgeHost.length > 0 ? bridgeKey : 'none') + ')'
            );
          }
        }
      } else if (EchGatewayBridge.nativeRouteMode !== 'system_tls_bridge' || EchGatewayBridge.lastBridgeProxyKey !== bridgeKey) {
        const switched: boolean = echNative.setRouteMode(
          EchGatewayBridge.ROUTE_MODE_SYSTEM_TLS_BRIDGE,
          bridgeHost,
          bridgePortArg
        );
        if (switched) {
          echNative.updateNetwork(0, false);
          EchGatewayBridge.nativeRouteMode = 'system_tls_bridge';
          EchGatewayBridge.lastBridgeProxyKey = bridgeKey;
          routeFlipped = true;
          DiagnosticLogger.info(
            'NETWORK',
            'EchBridge',
            'Switched gateway to SystemTlsBridge on 127.0.0.1:' + EchGatewayBridge.nativeListenPort.toString() +
              ' (vpn=' + (vpnNow ? '1' : '0') + ', fakeIp=' + (fakeIpNow ? '1' : '0') +
              ', sysProxy=' + (bridgeHost.length > 0 ? bridgeKey : 'none') + ')'
          );
        }
      } else if (prevNetSig.length > 0 && prevNetSig !== netSig) {
        echNative.updateNetwork(0, false);
      }

      EchGatewayBridge.snapshot.active = false;
      EchGatewayBridge.snapshot.tlsBridgeOnly = EchGatewayBridge.started && EchGatewayBridge.nativeListenPort > 0;
      EchGatewayBridge.snapshot.listenPort = 0;
      EchGatewayBridge.snapshot.bridgePort = EchGatewayBridge.snapshot.tlsBridgeOnly ? EchGatewayBridge.nativeListenPort : 0;
      EchGatewayBridge.snapshot.routeMode = EchGatewayBridge.snapshot.tlsBridgeOnly ? 'system_tls_bridge' : 'stopped';
      EchGatewayBridge.refreshNativeStatus();
    } else {
      // system_default 或无法构建 SystemTlsBridge（如未解析的主机名代理）：关闭代理覆写并停止本地网关
      if (EchGatewayBridge.proxyActive) {
        await EchGatewayBridge.clearArkWebProxyAsync();
        routeFlipped = true;
      }
      if (EchGatewayBridge.started) {
        try {
          echNative.stopGateway();
        } catch (_stopErr) {
          // ignore
        }
        EchGatewayBridge.started = false;
        EchGatewayBridge.nativeListenPort = 0;
        EchGatewayBridge.nativeRouteMode = 'stopped';
        EchGatewayBridge.lastBridgeProxyKey = '';
        routeFlipped = true;
        DiagnosticLogger.info('NETWORK', 'EchBridge', 'Stopped local ECH gateway (mode=' + mode + ', reason=' + reason + ')');
      }
      EchGatewayBridge.snapshot.active = false;
      EchGatewayBridge.snapshot.tlsBridgeOnly = false;
      EchGatewayBridge.snapshot.listenPort = 0;
      EchGatewayBridge.snapshot.bridgePort = 0;
      EchGatewayBridge.snapshot.stickyIp = '';
      EchGatewayBridge.snapshot.routeMode = 'stopped';
      EchGatewayBridge.snapshot.bypassVpnRequested = false;
      EchGatewayBridge.snapshot.bypassVpnBound = false;
      EchGatewayBridge.syncSnapshotToRustCore();
    }

    const nextRouteMode: string = EchGatewayBridge.getActiveRouteMode();
    const netChanged: boolean = prevNetSig.length > 0 && prevNetSig !== netSig;
    const modeOrProxyChanged: boolean =
      routeFlipped || prevRouteMode !== nextRouteMode || prevProxyActive !== EchGatewayBridge.proxyActive;

    if (modeOrProxyChanged || netChanged || EchGatewayBridge.activeRouteTicket.length === 0) {
      EchGatewayBridge.routeTicketCounter += 1;
      EchGatewayBridge.activeRouteTicket =
        EchGatewayBridge.routeTicketCounter.toString() + ':' + nextRouteMode + ':' + EchGatewayBridge.currentHistoryKey;
      EchGatewayBridge.activeRouteTicketHistoryKey = EchGatewayBridge.currentHistoryKey;
      EchGatewayBridge.activeRouteTicketUsedEch = nextRouteMode === 'ech_direct';
    }

    if (notifyIfChanged && (modeOrProxyChanged || netChanged)) {
      NetworkPolicyEngine.resetOnNetworkChange();
      // Major 5: Notify Rust BridgeEngine across ALL 5 route branches (ECH DoH, proxy_direct,
      // off, system_tls_bridge, VPN yield/stop) with real network signature and route mode.
      const netChangePayload: Record<string, Object> = {};
      netChangePayload['signature'] = netSig + '|mode=' + nextRouteMode + '|proxy=' + (EchGatewayBridge.proxyActive ? '1' : '0');
      netChangePayload['bypassVpn'] = EchGatewayBridge.lastAppliedBypassVpn;
      netChangePayload['physHandle'] = EchGatewayBridge.lastAppliedPhysHandle;
      netChangePayload['routeMode'] = nextRouteMode;
      LindoCoreBridge.notifyCoreNetworkChanged(JSON.stringify(netChangePayload));
      const cb: ((r: string) => void) | null = EchGatewayBridge.routeChangedListener;
      if (cb !== null) {
        try {
          cb(reason + ':' + prevRouteMode + '->' + nextRouteMode);
        } catch (_cbErr) {
          // ignore listener error
        }
      }
    }
  }

  private static async inspectDefaultNetwork(): Promise<ResolvedNetworkProps> {
    try {
      if (!connection.hasDefaultNetSync()) {
        // Offline / net_lost: MUST report hasIpv4Route=false so decideRoute stops EchDirect
        // cleanly instead of keeping `ech_direct->ech_direct` alive and churning os error 101.
        return new ResolvedNetworkProps(null, 0, false, false, '', [], [], '', 'none', '');
      }
      const handle: connection.NetHandle = await connection.getDefaultNet();
      const netId: number = handle.netId;
      let vpnActive: boolean = false;
      let bearersStr: string = '';
      try {
        const caps: connection.NetCapabilities = await connection.getNetCapabilities(handle);
        const bearers: connection.NetBearType[] = caps.bearerTypes ?? [];
        vpnActive = bearers.includes(connection.NetBearType.BEARER_VPN);
        const bParts: string[] = [];
        for (let i: number = 0; i < bearers.length; i++) {
          bParts.push(bearers[i].toString());
        }
        bParts.sort();
        bearersStr = bParts.join(',');
      } catch (_capErr) {
        // ignore
      }

      let interfaceName: string = '';
      let domains: string = '';
      const gateways: string[] = [];
      const dnses: string[] = [];
      let hasDefaultRouteReported: boolean = false;
      let hasIpv4DefaultRoute: boolean = false;
      try {
        const props: connection.ConnectionProperties = await connection.getConnectionProperties(handle);
        interfaceName = (props.interfaceName ?? '').trim();
        domains = (props.domains ?? '').trim();
        const rawDns: Array<connection.NetAddress> = props.dnses ?? [];
        for (let i: number = 0; i < rawDns.length; i++) {
          const addr: string = (rawDns[i].address ?? '').trim();
          if (addr.length > 0) {
            dnses.push(addr);
          }
        }
        const rawRoutes: Array<connection.RouteInfo> = props.routes ?? [];
        for (let i: number = 0; i < rawRoutes.length; i++) {
          const r: connection.RouteInfo = rawRoutes[i];
          const gw: string = (r.gateway?.address ?? '').trim();
          if (gw.length > 0 && !gateways.includes(gw)) {
            gateways.push(gw);
          }
          if (r.isDefaultRoute) {
            hasDefaultRouteReported = true;
            const destAddr: string = (r.destination?.address?.address ?? '').trim();
            const destFamily: number = r.destination?.address?.family ?? 0;
            if (destFamily === 1 || destAddr === '0.0.0.0' || (destAddr.length > 0 && destAddr.includes('.'))) {
              hasIpv4DefaultRoute = true;
            }
          }
        }
      } catch (_propErr) {
        // ignore
      }

      const hasIpv4Route: boolean = !hasDefaultRouteReported || hasIpv4DefaultRoute;
      const dnsNetworkKey: string = netId.toString() + '|' + interfaceName + '|' +
        gateways.slice().sort().join(',') + '|' + dnses.slice().sort().join(',') + '|' + domains;
      return new ResolvedNetworkProps(
        handle,
        netId,
        vpnActive,
        hasIpv4Route,
        interfaceName,
        gateways,
        dnses,
        domains,
        dnsNetworkKey,
        bearersStr
      );
    } catch (_err) {
      return new ResolvedNetworkProps(null, 0, false, true, '', [], [], '', 'none', '');
    }
  }

  private static isIpLiteralOrLocalhost(host: string): boolean {
    const clean: string = host.trim().toLowerCase();
    if (clean === 'localhost') {
      return true;
    }
    if (/^\d{1,3}(?:\.\d{1,3}){3}$/.test(clean)) {
      return true;
    }
    if (clean.startsWith('[') !== clean.endsWith(']')) {
      return false;
    }
    const bare: string = (clean.startsWith('[') && clean.endsWith(']'))
      ? clean.substring(1, clean.length - 1)
      : clean;
    return bare.includes(':') && /^[0-9a-f:]+$/i.test(bare);
  }

  private static resolveHostAddressesOnHandle(
    handle: connection.NetHandle | null,
    host: string,
    timeoutMs: number
  ): Promise<Array<connection.NetAddress>> {
    return new Promise<Array<connection.NetAddress>>((resolve: (addrs: Array<connection.NetAddress>) => void) => {
      let settled: boolean = false;
      const timerId: number = setTimeout(() => {
        if (!settled) {
          settled = true;
          resolve([]);
        }
      }, timeoutMs);
      const queryPromise: Promise<Array<connection.NetAddress>> = handle !== null
        ? handle.getAddressesByName(host)
        : connection.getAddressesByName(host);
      queryPromise
        .then((addrs: Array<connection.NetAddress>) => {
          if (!settled) {
            settled = true;
            clearTimeout(timerId);
            resolve(addrs ?? []);
          }
        })
        .catch(() => {
          if (!settled) {
            settled = true;
            clearTimeout(timerId);
            resolve([]);
          }
        });
    });
  }

  private static async probeUpstreamFakeIpBounded(
    handle: connection.NetHandle | null,
    waitBudgetMs: number,
    history: NetworkHistory | null,
    historyKey: string
  ): Promise<boolean> {
    const now: number = Date.now();
    if (
      EchGatewayBridge.lastDnsProbeAtMs > 0 &&
      (now - EchGatewayBridge.lastDnsProbeAtMs) < EchGatewayBridge.NETWORK_DNS_TTL_MS &&
      EchGatewayBridge.dnsProbeHistory.confirmed
    ) {
      return EchGatewayBridge.dnsProbeHistory.detected;
    }

    const genSnap: number = EchGatewayBridge.dnsGeneration;
    if (EchGatewayBridge.dnsProbeInFlightGen === genSnap) {
      return EchGatewayBridge.dnsProbeHistory.detected;
    }
    EchGatewayBridge.dnsProbeInFlightGen = genSnap;

    const fullProbe: Promise<SystemDnsClassification> = EchGatewayBridge.resolveHostAddressesOnHandle(handle, 'linux.do', 1800)
      .then((addrs: Array<connection.NetAddress>): SystemDnsClassification => {
        const ips: string[] = [];
        for (let i: number = 0; i < addrs.length; i++) {
          const ip: string = (addrs[i].address ?? '').trim();
          if (ip.length > 0) {
            ips.push(ip);
          }
        }
        return classifySystemDnsAddresses(ips);
      })
      .catch((): SystemDnsClassification => 'UNKNOWN');

    const applyProbeResult = (cls: SystemDnsClassification, isLateAsync: boolean): void => {
      if (EchGatewayBridge.dnsProbeInFlightGen === genSnap) {
        EchGatewayBridge.dnsProbeInFlightGen = -1;
      }
      if (genSnap !== EchGatewayBridge.dnsGeneration) {
        return;
      }
      const prevDetected: boolean = EchGatewayBridge.dnsProbeHistory.detected;
      EchGatewayBridge.dnsProbeHistory.observe(cls);
      EchGatewayBridge.lastDnsProbeAtMs = Date.now();
      const nextDetected: boolean = EchGatewayBridge.dnsProbeHistory.detected;
      if (cls !== 'UNKNOWN' && history !== null && historyKey.length > 0) {
        history.record(historyKey, nextDetected, Date.now());
      }
      if (nextDetected) {
        DiagnosticLogger.info('NETWORK', 'EchBridge', 'System DNS classified as ' + cls + ' (fakeIp=true)');
      }
      if (EchGatewayBridge.dnsProbeHistory.awaitingSecondPublic && EchGatewayBridge.dnsFollowUpTimerId < 0) {
        EchGatewayBridge.dnsFollowUpTimerId = setTimeout(() => {
          EchGatewayBridge.dnsFollowUpTimerId = -1;
          EchGatewayBridge.enqueueReconcile('dns_followup_probe', true);
        }, EchGatewayBridge.NETWORK_DNS_TTL_MS + 50);
      }
      if (isLateAsync && prevDetected !== nextDetected) {
        EchGatewayBridge.enqueueReconcile('dns_async_update', true);
      }
    };

    let timedOut: boolean = false;
    const boundedResult: SystemDnsClassification | null = await new Promise<SystemDnsClassification | null>((resolve) => {
      const tId: number = setTimeout(() => {
        timedOut = true;
        resolve(null);
      }, Math.max(50, waitBudgetMs));
      fullProbe.then((cls: SystemDnsClassification) => {
        clearTimeout(tId);
        if (timedOut) {
          applyProbeResult(cls, true);
        } else {
          resolve(cls);
        }
      });
    });

    if (boundedResult !== null) {
      applyProbeResult(boundedResult, false);
    }
    return EchGatewayBridge.dnsProbeHistory.detected;
  }

  private static async resolveSystemHttpProxy(handle: connection.NetHandle | null): Promise<ResolvedSystemProxy> {
    try {
      const proxy: connection.HttpProxy = await connection.getDefaultHttpProxy();
      const host: string = (proxy.host ?? '').trim();
      const port: number = proxy.port ?? 0;
      if (host.length === 0 || port <= 0 || port > 65535) {
        return new ResolvedSystemProxy(false, '', 0, false);
      }
      const exclusions: string[] = proxy.exclusionList ?? [];
      if (!ForumProxyMatcher.applies('linux.do', true, false, false, exclusions)) {
        return new ResolvedSystemProxy(false, '', 0, false);
      }
      const hasNonEmptyExclusion: boolean = exclusions.some((e: string) => (e ?? '').trim().length > 0);
      if (EchGatewayBridge.isIpLiteralOrLocalhost(host)) {
        return new ResolvedSystemProxy(true, host, port, !hasNonEmptyExclusion);
      }
      const resolved: Array<connection.NetAddress> = await EchGatewayBridge.resolveHostAddressesOnHandle(handle, host, 1200);
      for (let i = 0; i < resolved.length; i++) {
        const ip: string = (resolved[i].address ?? '').trim();
        if (ip.length > 0 && EchGatewayBridge.isIpLiteralOrLocalhost(ip)) {
          return new ResolvedSystemProxy(true, ip, port, !hasNonEmptyExclusion);
        }
      }
      return new ResolvedSystemProxy(true, host, port, false);
    } catch (_err) {
      return new ResolvedSystemProxy(false, '', 0, false);
    }
  }

  private static registerNetworkMonitor(): void {
    if (EchGatewayBridge.netCon !== null) {
      return;
    }
    try {
      const nc: connection.NetConnection = connection.createNetConnection();
      EchGatewayBridge.netCon = nc;
      nc.on('netAvailable', (_handle: connection.NetHandle) => {
        EchGatewayBridge.scheduleReconcile('net_available', EchGatewayBridge.RECONCILE_DEBOUNCE_MS);
      });
      nc.on('netCapabilitiesChange', (info: connection.NetCapabilityInfo) => {
        const bearers: connection.NetBearType[] = info.netCap.bearerTypes ?? [];
        EchGatewayBridge.vpnDetected = bearers.includes(connection.NetBearType.BEARER_VPN);
        EchGatewayBridge.scheduleReconcile('net_caps_changed', EchGatewayBridge.RECONCILE_DEBOUNCE_MS);
      });
      nc.on('netConnectionPropertiesChange', (_info: connection.NetConnectionPropertyInfo) => {
        EchGatewayBridge.scheduleReconcile('net_props_changed', EchGatewayBridge.RECONCILE_DEBOUNCE_MS);
      });
      nc.on('netLost', (_handle: connection.NetHandle) => {
        EchGatewayBridge.scheduleReconcile('net_lost', 450);
      });
      nc.register(() => {
        // registered
      });
      DiagnosticLogger.info('NETWORK', 'EchBridge', 'Registered persistent HarmonyOS NetConnection route monitor');
    } catch (err) {
      EchGatewayBridge.netCon = null;
      DiagnosticLogger.warn('NETWORK', 'EchBridge', 'registerNetworkMonitor failed: ' + JSON.stringify(err));
    }
  }

  private static isValidRealPemPair(certPem: string, keyPem: string): boolean {
    return certPem.length >= 256 &&
      keyPem.length >= 160 &&
      certPem.includes('BEGIN CERTIFICATE') &&
      keyPem.includes('PRIVATE KEY') &&
      !certPem.includes('MOCK') &&
      !keyPem.includes('MOCK');
  }

  private static invalidateCachedCaFiles(context: common.Context): void {
    EchGatewayBridge.cachedCa = null;
    const caDir: string = context.filesDir + '/ech_ca';
    for (const filePath of [caDir + '/ca_cert.pem', caDir + '/ca_key.pem']) {
      try {
        if (fileIo.accessSync(filePath)) {
          fileIo.unlinkSync(filePath);
        }
      } catch (_err) {
        // ignore unlink error
      }
    }
  }

  private static ensureCaMaterial(context: common.Context): CaMaterial {
    if (EchGatewayBridge.cachedCa !== null &&
      EchGatewayBridge.isValidRealPemPair(EchGatewayBridge.cachedCa.certPem, EchGatewayBridge.cachedCa.keyPem)) {
      return EchGatewayBridge.cachedCa;
    }
    EchGatewayBridge.cachedCa = null;
    const caDir: string = context.filesDir + '/ech_ca';
    const certPath: string = caDir + '/ca_cert.pem';
    const keyPath: string = caDir + '/ca_key.pem';

    try {
      if (!fileIo.accessSync(caDir)) {
        fileIo.mkdirSync(caDir);
      }
    } catch (_err) {
      try {
        fileIo.mkdirSync(caDir);
      } catch (_mkErr) {
        // ignore if already exists
      }
    }

    try {
      if (fileIo.accessSync(certPath) && fileIo.accessSync(keyPath)) {
        const existingCert: string = fileIo.readTextSync(certPath);
        const existingKey: string = fileIo.readTextSync(keyPath);
        if (EchGatewayBridge.isValidRealPemPair(existingCert, existingKey)) {
          EchGatewayBridge.caCertPath = certPath;
          EchGatewayBridge.cachedCa = new CaMaterial(existingCert, existingKey);
          return EchGatewayBridge.cachedCa;
        }
        DiagnosticLogger.warn('NETWORK', 'EchBridge', 'Discarding invalid or mocked cached CA material; regenerating');
      }
    } catch (_err) {
      // regenerate below
    }

    const rawJson: string = echNative.generateCaJson();
    if (rawJson.trim().length === 0) {
      return new CaMaterial('', '');
    }
    try {
      const parsed: Record<string, Object> | null = asRecord(JSON.parse(rawJson) as Object);
      const certPem: string = readStr(parsed, 'certPem', '');
      const keyPem: string = readStr(parsed, 'keyPem', '');
      if (certPem.length > 0 && keyPem.length > 0) {
        const certFile: fileIo.File = fileIo.openSync(certPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY);
        fileIo.writeSync(certFile.fd, certPem);
        fileIo.closeSync(certFile);

        const keyFile: fileIo.File = fileIo.openSync(keyPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY);
        fileIo.writeSync(keyFile.fd, keyPem);
        fileIo.closeSync(keyFile);
        EchGatewayBridge.caCertPath = certPath;
        EchGatewayBridge.cachedCa = new CaMaterial(certPem, keyPem);
      }
      return new CaMaterial(certPem, keyPem);
    } catch (err) {
      DiagnosticLogger.error('NETWORK', 'EchBridge', 'Failed to parse generated CA JSON: ' + JSON.stringify(err));
      return new CaMaterial('', '');
    }
  }

  private static applyArkWebProxyAsync(listenPort: number): Promise<boolean> {
    if (listenPort <= 0 || !EchGatewayBridge.isProxyOverrideSupported()) {
      return Promise.resolve(false);
    }
    if (EchGatewayBridge.proxyActive && EchGatewayBridge.lastAppliedProxyPort === listenPort) {
      return Promise.resolve(true);
    }
    return new Promise<boolean>((resolve: (ok: boolean) => void) => {
      let settled: boolean = false;
      const fallbackTimer: number = setTimeout(() => {
        if (!settled) {
          settled = true;
          DiagnosticLogger.warn('NETWORK', 'EchBridge', 'applyProxyOverride callback timed out; continuing');
          resolve(EchGatewayBridge.proxyActive);
        }
      }, 2500);

      try {
        const cfg: webview.ProxyConfig = new webview.ProxyConfig();
        cfg.insertProxyRule('http://127.0.0.1:' + listenPort.toString());
        cfg.insertDirectRule();
        webview.ProxyController.applyProxyOverride(cfg, () => {
          EchGatewayBridge.proxyActive = true;
          EchGatewayBridge.lastAppliedProxyPort = listenPort;
          EchGatewayBridge.snapshot.active = true;
          EchGatewayBridge.snapshot.listenPort = listenPort;
          DiagnosticLogger.info('NETWORK', 'EchBridge', 'ArkWeb ProxyController applied 127.0.0.1:' + listenPort.toString());
          if (!settled) {
            settled = true;
            clearTimeout(fallbackTimer);
            resolve(true);
          }
        });
      } catch (err) {
        EchGatewayBridge.snapshot.lastError = JSON.stringify(err);
        DiagnosticLogger.warn('NETWORK', 'EchBridge', 'applyProxyOverride failed: ' + EchGatewayBridge.snapshot.lastError);
        if (!settled) {
          settled = true;
          clearTimeout(fallbackTimer);
          resolve(false);
        }
      }
    });
  }

  private static clearArkWebProxyAsync(): Promise<void> {
    if (!EchGatewayBridge.proxyActive || !EchGatewayBridge.isProxyOverrideSupported()) {
      EchGatewayBridge.proxyActive = false;
      EchGatewayBridge.lastAppliedProxyPort = 0;
      return Promise.resolve();
    }
    return new Promise<void>((resolve: () => void) => {
      let settled: boolean = false;
      const fallbackTimer: number = setTimeout(() => {
        if (!settled) {
          settled = true;
          EchGatewayBridge.proxyActive = false;
          EchGatewayBridge.lastAppliedProxyPort = 0;
          resolve();
        }
      }, 2000);
      try {
        webview.ProxyController.removeProxyOverride(() => {
          EchGatewayBridge.proxyActive = false;
          EchGatewayBridge.lastAppliedProxyPort = 0;
          DiagnosticLogger.info('NETWORK', 'EchBridge', 'ArkWeb ProxyController cleared override (yielding to system network)');
          if (!settled) {
            settled = true;
            clearTimeout(fallbackTimer);
            resolve();
          }
        });
      } catch (_err) {
        EchGatewayBridge.proxyActive = false;
        EchGatewayBridge.lastAppliedProxyPort = 0;
        if (!settled) {
          settled = true;
          clearTimeout(fallbackTimer);
          resolve();
        }
      }
    });
  }

  static rotateStickyIp(reason: string = ''): void {
    EchGatewayBridge.rotateStickyIpInternal(false, reason);
  }

  static rotateStickyIpForChallenge(reason: string = 'challenge_429_30m'): void {
    EchGatewayBridge.rotateStickyIpInternal(true, reason);
  }

  private static rotateStickyIpInternal(forChallenge: boolean, reason: string): void {
    if (!EchGatewayBridge.started) {
      return;
    }
    const now: number = Date.now();
    if (EchGatewayBridge.lastStickyRotateAtMs > 0 && (now - EchGatewayBridge.lastStickyRotateAtMs) < EchGatewayBridge.STICKY_ROTATE_COOLDOWN_MS) {
      return;
    }
    EchGatewayBridge.lastStickyRotateAtMs = now;
    try {
      if (forChallenge) {
        echNative.rotateStickyIpForChallenge();
      } else {
        echNative.rotateStickyIp();
      }
      EchGatewayBridge.refreshNativeStatus();
      const suffix: string = reason.length > 0 ? (' (' + reason + ')') : '';
      DiagnosticLogger.info(
        'NETWORK',
        'EchBridge',
        (forChallenge ? 'Rotated sticky IP (30m challenge penalty) -> ' : 'Rotated sticky IP -> ') +
          EchGatewayBridge.snapshot.stickyIp + suffix
      );
    } catch (err) {
      DiagnosticLogger.warn('NETWORK', 'EchBridge', 'rotateStickyIp failed: ' + JSON.stringify(err));
    }
  }

  static refreshNativeStatus(): void {
    try {
      const raw: string = echNative.getStatusJson();
      const rec: Record<string, Object> | null = asRecord(JSON.parse(raw) as Object);
      if (rec !== null) {
        const nativeActive: boolean = readBool(rec, 'active', false);
        const port: number = readNum(rec, 'listenPort', 0);
        const routeMode: string = readStr(rec, 'routeMode', 'stopped');
        EchGatewayBridge.nativeRouteMode = routeMode;
        if (nativeActive && port > 0) {
          EchGatewayBridge.nativeListenPort = port;
        }
        const isDirect: boolean = nativeActive && routeMode === 'ech_direct' && EchGatewayBridge.proxyActive;
        const isBridge: boolean = nativeActive && routeMode === 'system_tls_bridge';
        EchGatewayBridge.snapshot.active = isDirect;
        EchGatewayBridge.snapshot.tlsBridgeOnly = isBridge;
        EchGatewayBridge.snapshot.listenPort = isDirect ? port : 0;
        EchGatewayBridge.snapshot.bridgePort = isBridge ? port : 0;
        EchGatewayBridge.snapshot.stickyIp = isDirect ? readStr(rec, 'stickyIp', '') : '';
        EchGatewayBridge.snapshot.routeMode = routeMode;
        EchGatewayBridge.snapshot.echHandshakeCount = readNum(rec, 'echHandshakeCount', 0);
        EchGatewayBridge.snapshot.lastEchAccepted = readBool(rec, 'lastEchAccepted', false);
        EchGatewayBridge.snapshot.bypassVpnRequested = readBool(rec, 'bypassVpnRequested', false);
        EchGatewayBridge.snapshot.bypassVpnBound = readBool(rec, 'bypassVpnBound', false);
        EchGatewayBridge.snapshot.lastError = readStr(rec, 'lastError', '');
        EchGatewayBridge.syncSnapshotToRustCore();
      }
    } catch (_err) {
      // ignore parse failure
    }
  }

  private static syncSnapshotToRustCore(): void {
    try {
      const syncPayload: Record<string, Object> = {};
      syncPayload['supported'] = EchGatewayBridge.snapshot.supported;
      syncPayload['active'] = EchGatewayBridge.snapshot.active;
      syncPayload['mode'] = EchGatewayBridge.snapshot.mode;
      syncPayload['routeMode'] = EchGatewayBridge.snapshot.routeMode;
      syncPayload['listenPort'] = EchGatewayBridge.snapshot.listenPort;
      syncPayload['stickyIp'] = EchGatewayBridge.snapshot.stickyIp;
      syncPayload['echHandshakeCount'] = EchGatewayBridge.snapshot.echHandshakeCount;
      syncPayload['lastEchAccepted'] = EchGatewayBridge.snapshot.lastEchAccepted;
      syncPayload['bypassVpnRequested'] = EchGatewayBridge.snapshot.bypassVpnRequested;
      syncPayload['bypassVpnBound'] = EchGatewayBridge.snapshot.bypassVpnBound;
      syncPayload['systemProxyDetected'] = EchGatewayBridge.hasSystemHttpProxyDetected();
      syncPayload['tunActive'] = EchGatewayBridge.hasVpnDetected();
      syncPayload['vpnActive'] = EchGatewayBridge.snapshot.vpnActive;
      syncPayload['vpnYielded'] = EchGatewayBridge.snapshot.vpnLockdownYielded;
      syncPayload['routeIface'] = '';
      syncPayload['upstreamFakeIpDetected'] = EchGatewayBridge.snapshot.upstreamFakeIpDetected;
      syncPayload['lastError'] = EchGatewayBridge.snapshot.lastError;
      const syncRaw: string = LindoCoreBridge.callSync(
        'ug_sync_host_ech_snapshot',
        JSON.stringify(syncPayload)
      );
      if (syncRaw.trim().length === 0) {
        return;
      }
      const syncRec: Record<string, Object> | null = asRecord(JSON.parse(syncRaw) as Object);
      if (syncRec === null || !readBool(syncRec, 'ok', false)) {
        DiagnosticLogger.warn('NETWORK', 'EchGateway', 'ug_sync_host_ech_snapshot failed: ' + syncRaw.slice(0, 120));
      }
    } catch (_syncErr) {
      // ignore sync error during teardown
    }
  }

  static extractHostFromUrl(rawUrl: string): string {
    const trimmed: string = rawUrl.trim();
    const match: RegExpExecArray | null = /^https?:\/\/([^/:?#]+)/i.exec(trimmed);
    if (match !== null && match.length > 1) {
      return (match[1] ?? '').toLowerCase();
    }
    return trimmed.toLowerCase();
  }

  /**
   * 仅对本机 ECH 网关 MITM 域名且叶子证书 DER 通过本地 Root CA 验签的 SSL 错误放行，
   * 绝不放行任何未知/异常证书。
   */
  static verifyGatewaySslCert(rawUrlOrHost: string, certChainData: Array<Uint8Array> | undefined): boolean {
    if (!EchGatewayBridge.started || !EchGatewayBridge.proxyActive || !EchGatewayBridge.snapshot.active) {
      return false;
    }
    if (certChainData === undefined || certChainData.length === 0) {
      DiagnosticLogger.warn('NETWORK', 'EchSsl', 'Rejected SSL error (empty certChainData) url=' + rawUrlOrHost);
      return false;
    }
    const host: string = EchGatewayBridge.extractHostFromUrl(rawUrlOrHost);
    if (host.length === 0 || !echNative.shouldMitmHost(host)) {
      DiagnosticLogger.warn('NETWORK', 'EchSsl', 'Rejected SSL error (non-MITM host) host=' + host);
      return false;
    }
    const leafDer: Uint8Array = certChainData[0];
    const verified: boolean = echNative.verifyLeafDer(leafDer, host);
    if (!verified) {
      DiagnosticLogger.warn('NETWORK', 'EchSsl', 'Rejected SSL error (leaf cert mismatch) host=' + host + ' derLen=' + leafDer.length.toString());
    }
    return verified;
  }

  static destroy(): void {
    EchGatewayBridge.clearTransientKeepaliveTimer();
    resetActiveEchDirectKeepalive('harmony');
    if (EchGatewayBridge.reconcileDebounceTimerId >= 0) {
      clearTimeout(EchGatewayBridge.reconcileDebounceTimerId);
      EchGatewayBridge.reconcileDebounceTimerId = -1;
    }
    if (EchGatewayBridge.dnsFollowUpTimerId >= 0) {
      clearTimeout(EchGatewayBridge.dnsFollowUpTimerId);
      EchGatewayBridge.dnsFollowUpTimerId = -1;
    }
    if (EchGatewayBridge.pendingRouteDeferTimerId >= 0) {
      clearTimeout(EchGatewayBridge.pendingRouteDeferTimerId);
      EchGatewayBridge.pendingRouteDeferTimerId = -1;
    }
    if (EchGatewayBridge.netCon !== null) {
      try {
        EchGatewayBridge.netCon.unregister(() => {
          // unregistered
        });
      } catch (_err) {
        // ignore
      }
      EchGatewayBridge.netCon = null;
    }
    if (EchGatewayBridge.proxyActive && EchGatewayBridge.isProxyOverrideSupported()) {
      try {
        webview.ProxyController.removeProxyOverride(() => {
          EchGatewayBridge.proxyActive = false;
          EchGatewayBridge.lastAppliedProxyPort = 0;
        });
      } catch (_err) {
        EchGatewayBridge.proxyActive = false;
        EchGatewayBridge.lastAppliedProxyPort = 0;
      }
    }
    if (EchGatewayBridge.started) {
      try {
        echNative.stopGateway();
      } catch (_err) {
        // ignore
      }
      EchGatewayBridge.started = false;
      EchGatewayBridge.nativeListenPort = 0;
      EchGatewayBridge.nativeRouteMode = 'stopped';
      EchGatewayBridge.lastBridgeProxyKey = '';
      EchGatewayBridge.snapshot.active = false;
      EchGatewayBridge.snapshot.tlsBridgeOnly = false;
      EchGatewayBridge.snapshot.listenPort = 0;
      EchGatewayBridge.snapshot.bridgePort = 0;
      EchGatewayBridge.snapshot.routeMode = 'stopped';
      EchGatewayBridge.snapshot.bypassVpnRequested = false;
      EchGatewayBridge.snapshot.bypassVpnBound = false;
    }
    EchGatewayBridge.syncSnapshotToRustCore();
    EchGatewayBridge.initialized = false;
    EchGatewayBridge.initPromise = null;
    EchGatewayBridge.routeChangedListener = null;
  }

  static shutdown(): void {
    EchGatewayBridge.destroy();
  }
}
