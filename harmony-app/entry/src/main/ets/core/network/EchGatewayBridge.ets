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

export const APP_STORAGE_ECH_READY: string = 'lindoEchReady';

export type EchRoutingMode = 'smart_auto' | 'ech_priority' | 'system_default';

export function normalizeEchRoutingMode(raw: string): EchRoutingMode {
  const clean: string = raw.trim().toLowerCase();
  if (clean === 'system_default') {
    return 'system_default';
  }
  if (clean === 'ech_priority' || clean === 'direct_only') {
    return 'ech_priority';
  }
  return 'smart_auto';
}

export function isFakeOrTunIpv4String(ip: string): boolean {
  const parts: string[] = ip.trim().split('.');
  if (parts.length !== 4) {
    return false;
  }
  const o0: number = Number(parts[0]);
  const o1: number = Number(parts[1]);
  const o2: number = Number(parts[2]);
  const o3: number = Number(parts[3]);
  if (!Number.isInteger(o0) || !Number.isInteger(o1) || !Number.isInteger(o2) || !Number.isInteger(o3)) {
    return false;
  }
  if (o0 < 0 || o0 > 255 || o1 < 0 || o1 > 255 || o2 < 0 || o2 > 255 || o3 < 0 || o3 > 255) {
    return false;
  }
  return (o0 === 198 && (o1 === 18 || o1 === 19)) || (o0 === 172 && o1 === 19);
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
  upstreamFakeIpDetected: boolean = false;
  vpnLockdownYielded: boolean = false;
  echHandshakeCount: number = 0;
  lastEchAccepted: boolean = false;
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

class RouteDecision {
  wantEchDirect: boolean;
  wantTlsBridge: boolean;
  vpnYielded: boolean;

  constructor(wantEchDirect: boolean, wantTlsBridge: boolean, vpnYielded: boolean) {
    this.wantEchDirect = wantEchDirect;
    this.wantTlsBridge = wantTlsBridge;
    this.vpnYielded = vpnYielded;
  }
}

/**
 * 鸿蒙原生 BoringSSL ECH 网关控制器（对齐 Android `v1.1.59` `EchGatewayManager.kt` + `EchRoutingPolicy.kt`）：
 * - 动态监听网络/VPN/代理/软路由 Fake-IP (`198.18.0.0/15`, `172.19.0.0/16`) 变化并实时切换路由；
 * - 无代理/VPN 时启用 `EchDirect` + ArkWeb `ProxyController` 代理覆写；
 * - 检测到 VPN / 系统代理 / 旁路由 Fake-IP 时自动让行 ArkWeb，同时切换本地网关至 `SystemTlsBridge`
 *   保障 `EchImageCache` 等非 WebView CDN 请求延续 Chromium BoringSSL TLS 指纹；
 * - 即使冷启动处于 VPN/代理态也始终注册 `NetConnection` 监听，关闭 VPN 后立即自动晋升 ECH 直连。
 */
export class EchGatewayBridge {
  private static readonly ROUTE_MODE_ECH_DIRECT: number = 0;
  private static readonly ROUTE_MODE_SYSTEM_TLS_BRIDGE: number = 1;
  private static readonly STICKY_ROTATE_COOLDOWN_MS: number = 4000;
  private static readonly RECONCILE_DEBOUNCE_MS: number = 350;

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
  private static lastNetSignature: string = '';
  private static initialized: boolean = false;
  private static initPromise: Promise<boolean> | null = null;
  private static reconcileQueue: Promise<void> = Promise.resolve();
  private static reconcileDebounceTimerId: number = -1;
  private static netCon: connection.NetConnection | null = null;
  private static caCertPath: string = '';
  private static lastStickyRotateAtMs: number = 0;
  private static routeChangedListener: ((reason: string) => void) | null = null;

  static hasSystemHttpProxyDetected(): boolean {
    return EchGatewayBridge.systemProxyDetected;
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

  static getStatusSubtitle(): string {
    const s: EchStatusSnapshot = EchGatewayBridge.snapshot;
    if (!s.supported) {
      return '当前系统版本不支持（需 API 20+）';
    }
    if (s.lastError.length > 0 && !s.active && !s.tlsBridgeOnly) {
      return '网关异常：' + s.lastError.slice(0, 48);
    }
    if (s.mode === 'system_default') {
      return '已关闭 · 使用系统默认网络';
    }
    if (s.mode === 'smart_auto' && (s.vpnActive || s.upstreamFakeIpDetected || s.vpnLockdownYielded) && !s.active) {
      if (s.upstreamFakeIpDetected) {
        return '检测到旁路由/Fake-IP · 已自动使用代理通道（关闭代理后自动启用直连）';
      }
      return '检测到代理/VPN · 已自动使用代理通道（关闭代理后自动启用直连）';
    }
    if (s.mode === 'ech_priority' && s.vpnActive && s.vpnLockdownYielded && !s.active) {
      return '当前 VPN 禁止绕过 · 已自动回退代理通道（关闭 VPN 后自动启用直连）';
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
    if (s.tlsBridgeOnly && s.bridgePort > 0) {
      summary += ' tlsBridge=true bridgePort=' + s.bridgePort.toString();
    }
    if (s.vpnLockdownYielded) {
      summary += ' vpnYield=true';
    }
    if (s.lastError.length > 0) {
      summary += ' err=' + s.lastError.slice(0, 80);
    }
    return summary;
  }

  static setRouteChangedListener(listener: ((reason: string) => void) | null): void {
    EchGatewayBridge.routeChangedListener = listener;
  }

  static async setRoutingMode(mode: string): Promise<void> {
    const normalized: EchRoutingMode = normalizeEchRoutingMode(mode);
    const changed: boolean = EchGatewayBridge.snapshot.mode !== normalized;
    EchGatewayBridge.snapshot.mode = normalized;
    SessionStore.saveEchRoutingMode(normalized);
    DiagnosticLogger.info('NETWORK', 'EchBridge', 'User selected routing mode=' + normalized);
    if (!EchGatewayBridge.snapshot.supported) {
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
  static isProxyOverrideSupported(): boolean {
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
    fakeIpNow: boolean
  ): RouteDecision {
    if (mode === 'system_default') {
      return new RouteDecision(false, false, false);
    }
    if (mode === 'smart_auto') {
      const hasProxyOrVpn: boolean = vpnNow || sysProxy.present || fakeIpNow;
      if (!hasProxyOrVpn) {
        return new RouteDecision(true, false, false);
      }
      const wantBridge: boolean = !sysProxy.present || sysProxy.supportedForBridge;
      return new RouteDecision(false, wantBridge, false);
    }
    // ech_priority: 鸿蒙无物理 NIC 绕过 VPN 的底层能力，无 VPN 时固定直连，有 VPN 时安全回退 SystemTlsBridge
    if (!vpnNow) {
      return new RouteDecision(true, false, false);
    }
    const wantBridgeUnderVpn: boolean = !sysProxy.present || sysProxy.supportedForBridge;
    return new RouteDecision(false, wantBridgeUnderVpn, true);
  }

  private static async reconcileRoute(reason: string, notifyIfChanged: boolean): Promise<void> {
    if (!EchGatewayBridge.snapshot.supported) {
      return;
    }
    const ctx: common.Context | null = EchGatewayBridge.appContext;
    if (ctx === null) {
      return;
    }

    const mode: EchRoutingMode = EchGatewayBridge.snapshot.mode;
    const vpnNow: boolean = await EchGatewayBridge.hasActiveVpn();
    const sysProxy: ResolvedSystemProxy = await EchGatewayBridge.resolveSystemHttpProxy();
    let fakeIpNow: boolean = false;
    if (mode !== 'system_default' && !vpnNow && !sysProxy.present) {
      fakeIpNow = await EchGatewayBridge.probeUpstreamFakeIp();
    } else if (vpnNow) {
      // VPN 激活时顺带采样 Fake-IP 标志供诊断和 UI 提示使用
      fakeIpNow = await EchGatewayBridge.probeUpstreamFakeIp();
    }

    const netSig: string = await EchGatewayBridge.computeNetworkSignature(vpnNow, sysProxy, fakeIpNow);
    const prevNetSig: string = EchGatewayBridge.lastNetSignature;
    const prevRouteMode: string = EchGatewayBridge.getActiveRouteMode();
    const prevProxyActive: boolean = EchGatewayBridge.proxyActive;

    EchGatewayBridge.vpnDetected = vpnNow;
    EchGatewayBridge.systemProxyDetected = sysProxy.present;
    EchGatewayBridge.fakeIpDetected = fakeIpNow;
    EchGatewayBridge.lastNetSignature = netSig;

    const decision: RouteDecision = EchGatewayBridge.decideRoute(mode, vpnNow, sysProxy, fakeIpNow);
    EchGatewayBridge.snapshot.vpnActive = vpnNow || sysProxy.present || fakeIpNow;
    EchGatewayBridge.snapshot.upstreamFakeIpDetected = fakeIpNow;
    EchGatewayBridge.snapshot.vpnLockdownYielded = decision.vpnYielded;

    let routeFlipped: boolean = false;

    if (decision.wantEchDirect) {
      const ca: CaMaterial = EchGatewayBridge.ensureCaMaterial(ctx);
      if (ca.certPem.length === 0 || ca.keyPem.length === 0) {
        EchGatewayBridge.snapshot.lastError = 'CA generation failed';
        DiagnosticLogger.error('NETWORK', 'EchBridge', 'Failed to generate/load ECH CA PEM');
        return;
      }

      if (!EchGatewayBridge.started || EchGatewayBridge.nativeListenPort <= 0) {
        const port: number = echNative.startGatewayWithMode(
          ca.certPem,
          ca.keyPem,
          EchGatewayBridge.ROUTE_MODE_ECH_DIRECT,
          '',
          0
        );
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
        routeFlipped = true;
        DiagnosticLogger.info('NETWORK', 'EchBridge', 'Started BoringSSL ECH gateway on 127.0.0.1:' + port.toString() + ' (' + reason + ')');
      } else if (EchGatewayBridge.nativeRouteMode !== 'ech_direct') {
        const switched: boolean = echNative.setRouteMode(EchGatewayBridge.ROUTE_MODE_ECH_DIRECT, '', 0);
        if (switched) {
          echNative.updateNetwork(0, false);
          EchGatewayBridge.nativeRouteMode = 'ech_direct';
          EchGatewayBridge.lastBridgeProxyKey = '';
          routeFlipped = true;
          DiagnosticLogger.info(
            'NETWORK',
            'EchBridge',
            'Promoted gateway SystemTlsBridge -> EchDirect on 127.0.0.1:' + EchGatewayBridge.nativeListenPort.toString() + ' (' + reason + ')'
          );
        } else {
          // 切换失败则重启到 EchDirect
          echNative.stopGateway();
          const port: number = echNative.startGatewayWithMode(
            ca.certPem,
            ca.keyPem,
            EchGatewayBridge.ROUTE_MODE_ECH_DIRECT,
            '',
            0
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
          routeFlipped = true;
        }
      } else if (prevNetSig.length > 0 && prevNetSig !== netSig) {
        echNative.notifyNetworkChanged();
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
    }

    const nextRouteMode: string = EchGatewayBridge.getActiveRouteMode();
    const netChanged: boolean = prevNetSig.length > 0 && prevNetSig !== netSig;
    const modeOrProxyChanged: boolean =
      routeFlipped || prevRouteMode !== nextRouteMode || prevProxyActive !== EchGatewayBridge.proxyActive;

    if (notifyIfChanged && (modeOrProxyChanged || netChanged)) {
      NetworkPolicyEngine.resetOnNetworkChange();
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

  private static async hasActiveVpn(): Promise<boolean> {
    try {
      if (!connection.hasDefaultNetSync()) {
        return false;
      }
      const handle: connection.NetHandle = await connection.getDefaultNet();
      const caps: connection.NetCapabilities = await connection.getNetCapabilities(handle);
      const bearers: connection.NetBearType[] = caps.bearerTypes ?? [];
      return bearers.includes(connection.NetBearType.BEARER_VPN);
    } catch (_err) {
      return false;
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
    const bare: string = clean.replace(/^\[/, '').replace(/\]$/, '');
    return bare.includes(':') && /^[0-9a-f:]+$/i.test(bare);
  }

  private static resolveHostAddressesWithTimeout(host: string, timeoutMs: number): Promise<Array<connection.NetAddress>> {
    return new Promise<Array<connection.NetAddress>>((resolve: (addrs: Array<connection.NetAddress>) => void) => {
      let settled: boolean = false;
      const timerId: number = setTimeout(() => {
        if (!settled) {
          settled = true;
          resolve([]);
        }
      }, timeoutMs);
      connection.getAddressesByName(host)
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

  private static async probeUpstreamFakeIp(): Promise<boolean> {
    const hosts: string[] = ['linux.do', 'cdn.ldstatic.com'];
    for (let h = 0; h < hosts.length; h++) {
      const addrs: Array<connection.NetAddress> = await EchGatewayBridge.resolveHostAddressesWithTimeout(hosts[h], 1400);
      for (let i = 0; i < addrs.length; i++) {
        const ip: string = (addrs[i].address ?? '').trim();
        if (ip.length > 0 && isFakeOrTunIpv4String(ip)) {
          DiagnosticLogger.info('NETWORK', 'EchBridge', 'Detected upstream Fake-IP DNS (' + hosts[h] + ' -> ' + ip + ')');
          return true;
        }
      }
      if (addrs.length > 0) {
        // 已解析出真实公网/非 Fake-IP 地址，无需继续探测备用域名
        return false;
      }
    }
    return false;
  }

  private static async resolveSystemHttpProxy(): Promise<ResolvedSystemProxy> {
    try {
      const proxy: connection.HttpProxy = await connection.getDefaultHttpProxy();
      const host: string = (proxy.host ?? '').trim();
      const port: number = proxy.port ?? 0;
      if (host.length === 0 || port <= 0 || port > 65535) {
        return new ResolvedSystemProxy(false, '', 0, false);
      }
      if (EchGatewayBridge.isIpLiteralOrLocalhost(host)) {
        return new ResolvedSystemProxy(true, host, port, true);
      }
      const resolved: Array<connection.NetAddress> = await EchGatewayBridge.resolveHostAddressesWithTimeout(host, 1200);
      for (let i = 0; i < resolved.length; i++) {
        const ip: string = (resolved[i].address ?? '').trim();
        if (ip.length > 0 && EchGatewayBridge.isIpLiteralOrLocalhost(ip)) {
          return new ResolvedSystemProxy(true, ip, port, true);
        }
      }
      return new ResolvedSystemProxy(true, host, port, false);
    } catch (_err) {
      return new ResolvedSystemProxy(false, '', 0, false);
    }
  }

  private static async computeNetworkSignature(
    vpnNow: boolean,
    sysProxy: ResolvedSystemProxy,
    fakeIpNow: boolean
  ): Promise<string> {
    let netId: string = 'none';
    let bearersStr: string = '';
    try {
      if (connection.hasDefaultNetSync()) {
        const handle: connection.NetHandle = await connection.getDefaultNet();
        netId = handle.netId.toString();
        const caps: connection.NetCapabilities = await connection.getNetCapabilities(handle);
        const bearers: connection.NetBearType[] = caps.bearerTypes ?? [];
        const parts: string[] = [];
        for (let i = 0; i < bearers.length; i++) {
          parts.push(bearers[i].toString());
        }
        parts.sort();
        bearersStr = parts.join(',');
      }
    } catch (_err) {
      // ignore
    }
    const proxyTag: string = sysProxy.present ? (sysProxy.host + ':' + sysProxy.port.toString()) : 'none';
    return 'id=' + netId + '|b=' + bearersStr + '|vpn=' + (vpnNow ? '1' : '0') +
      '|proxy=' + proxyTag + '|fake=' + (fakeIpNow ? '1' : '0');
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

  private static ensureCaMaterial(context: common.Context): CaMaterial {
    if (EchGatewayBridge.cachedCa !== null &&
      EchGatewayBridge.cachedCa.certPem.length > 0 &&
      EchGatewayBridge.cachedCa.keyPem.length > 0) {
      return EchGatewayBridge.cachedCa;
    }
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
        if (existingCert.includes('BEGIN CERTIFICATE') && existingKey.includes('PRIVATE KEY')) {
          EchGatewayBridge.caCertPath = certPath;
          EchGatewayBridge.cachedCa = new CaMaterial(existingCert, existingKey);
          return EchGatewayBridge.cachedCa;
        }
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
    if (!EchGatewayBridge.started) {
      return;
    }
    const now: number = Date.now();
    if (EchGatewayBridge.lastStickyRotateAtMs > 0 && (now - EchGatewayBridge.lastStickyRotateAtMs) < EchGatewayBridge.STICKY_ROTATE_COOLDOWN_MS) {
      return;
    }
    EchGatewayBridge.lastStickyRotateAtMs = now;
    try {
      echNative.rotateStickyIp();
      EchGatewayBridge.refreshNativeStatus();
      const suffix: string = reason.length > 0 ? (' (' + reason + ')') : '';
      DiagnosticLogger.info('NETWORK', 'EchBridge', 'Rotated sticky IP -> ' + EchGatewayBridge.snapshot.stickyIp + suffix);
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
        EchGatewayBridge.snapshot.lastError = readStr(rec, 'lastError', '');
      }
    } catch (_err) {
      // ignore parse failure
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
    if (EchGatewayBridge.reconcileDebounceTimerId >= 0) {
      clearTimeout(EchGatewayBridge.reconcileDebounceTimerId);
      EchGatewayBridge.reconcileDebounceTimerId = -1;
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
    }
    EchGatewayBridge.initialized = false;
    EchGatewayBridge.initPromise = null;
    EchGatewayBridge.routeChangedListener = null;
  }

  static shutdown(): void {
    EchGatewayBridge.destroy();
  }
}
