// Mock implementation of liblindo_ech_napi.so for device-free ArkUI Previewer & LocalTest runs.
import { ensureAsyncPreviewerShimsInstalled, installPreviewerRuntimeIfNeeded } from './PreviewerRuntimeFixtures';

installPreviewerRuntimeIfNeeded();

class NativeMockState {
  port: number = 19080;
  routeMode: number = 0;
  proxyHost: string = '';
  proxyPort: number = 0;
  netHandle: number = 0;
  bypassVpn: boolean = false;
  browserMajor: number = 0;
  stickyRotations: number = 0;
  running: boolean = false;
}

const mockState: NativeMockState = new NativeMockState();

export function generateCaJson(): string {
  ensureAsyncPreviewerShimsInstalled();
  return JSON.stringify({
    certPem: '-----BEGIN CERTIFICATE-----\nMOCK\n-----END CERTIFICATE-----',
    keyPem: '-----BEGIN PRIVATE KEY-----\nMOCK\n-----END PRIVATE KEY-----'
  });
}

export function startGateway(_certPem: string, _keyPem: string): number {
  ensureAsyncPreviewerShimsInstalled();
  mockState.running = true;
  return mockState.port;
}

export function startGatewayWithMode(
  _certPem: string,
  _keyPem: string,
  routeMode: number,
  proxyHost: string,
  proxyPort: number,
  netHandle: number = 0,
  bypassVpn: boolean = false
): number {
  ensureAsyncPreviewerShimsInstalled();
  mockState.routeMode = routeMode;
  mockState.proxyHost = proxyHost;
  mockState.proxyPort = proxyPort;
  mockState.netHandle = netHandle;
  mockState.bypassVpn = bypassVpn;
  mockState.running = true;
  return mockState.port;
}

export function setRouteMode(routeMode: number, proxyHost: string, proxyPort: number): boolean {
  mockState.routeMode = routeMode;
  mockState.proxyHost = proxyHost;
  mockState.proxyPort = proxyPort;
  return true;
}

export function updateNetwork(netHandle: number, bypassVpn: boolean): void {
  mockState.netHandle = netHandle;
  mockState.bypassVpn = bypassVpn;
}

export function canBindNetwork(netHandle: number): boolean {
  return netHandle > 0;
}

export function setBrowserMajorVersion(major: number): void {
  mockState.browserMajor = major > 0 ? major : 0;
}

export function notifyNetworkChanged(): void {
  // No-op in device-free mock.
}

export function getRouteMode(): string {
  return mockState.routeMode === 1 ? 'system_default' : 'smart_auto';
}

export function stopGateway(): void {
  mockState.running = false;
}

export function verifyLeafDer(_leafDer: Uint8Array, _host: string): boolean {
  return true;
}

export function shouldMitmHost(host: string): boolean {
  const lower: string = host.trim().toLowerCase();
  return lower === 'linux.do' || lower.endsWith('.linux.do') || lower.endsWith('.ldstatic.com');
}

export function rotateStickyIp(): void {
  mockState.stickyRotations += 1;
}

export function rotateStickyIpForChallenge(): void {
  mockState.stickyRotations += 1;
}

export function getStatusJson(): string {
  ensureAsyncPreviewerShimsInstalled();
  return JSON.stringify({
    active: mockState.running,
    port: mockState.port,
    routeMode: getRouteMode(),
    proxyHost: mockState.proxyHost,
    proxyPort: mockState.proxyPort,
    stickyRotations: mockState.stickyRotations,
    echAccepted: true
  });
}

export function callCoreSync(_cmd: string, _argsJson: string): string {
  return '';
}

export function startCore(
  _appDataDir: string,
  _appVersion: string,
  _onEvent: (callId: number, eventOrError: string | null, payloadJson: string) => void,
  _onOpenUrl?: (url: string) => void
): number {
  return -1;
}

export function invokeCore(_callId: number, _cmd: string, _argsJson: string): number {
  return -1;
}

export function cancelCore(_callId: number): number {
  return 0;
}

export function setCoreForeground(_active: boolean): void {
  // No-op in device-free mock.
}

export function notifyCoreUiActivity(_activityJson: string): void {
  // No-op in device-free mock.
}

export function notifyCoreNetworkChanged(_networkSnapshotJson: string): void {
  // No-op in device-free mock.
}

export function registerCoreWebViewExecutor(
  _executor: ((reqId: number, method: string, paramsJson: string, timeoutMs: number) => void) | null
): number {
  return -1;
}

export function completeCoreWebViewCommand(_reqId: number, _ok: boolean, _resultOrErrJson: string): void {
  // No-op in device-free mock.
}

class LibLindoEchMockApi {
  generateCaJson(): string {
    return generateCaJson();
  }

  startGateway(certPem: string, keyPem: string): number {
    return startGateway(certPem, keyPem);
  }

  startGatewayWithMode(
    certPem: string,
    keyPem: string,
    routeMode: number,
    proxyHost: string,
    proxyPort: number,
    netHandle: number = 0,
    bypassVpn: boolean = false
  ): number {
    return startGatewayWithMode(certPem, keyPem, routeMode, proxyHost, proxyPort, netHandle, bypassVpn);
  }

  setRouteMode(routeMode: number, proxyHost: string, proxyPort: number): boolean {
    return setRouteMode(routeMode, proxyHost, proxyPort);
  }

  updateNetwork(netHandle: number, bypassVpn: boolean): void {
    updateNetwork(netHandle, bypassVpn);
  }

  canBindNetwork(netHandle: number): boolean {
    return canBindNetwork(netHandle);
  }

  setBrowserMajorVersion(major: number): void {
    setBrowserMajorVersion(major);
  }

  notifyNetworkChanged(): void {
    notifyNetworkChanged();
  }

  getRouteMode(): string {
    return getRouteMode();
  }

  stopGateway(): void {
    stopGateway();
  }

  verifyLeafDer(leafDer: Uint8Array, host: string): boolean {
    return verifyLeafDer(leafDer, host);
  }

  shouldMitmHost(host: string): boolean {
    return shouldMitmHost(host);
  }

  rotateStickyIp(): void {
    rotateStickyIp();
  }

  rotateStickyIpForChallenge(): void {
    rotateStickyIpForChallenge();
  }

  getStatusJson(): string {
    return getStatusJson();
  }

  callCoreSync(cmd: string, argsJson: string): string {
    return callCoreSync(cmd, argsJson);
  }

  startCore(
    appDataDir: string,
    appVersion: string,
    onEvent: (callId: number, eventOrError: string | null, payloadJson: string) => void,
    onOpenUrl?: (url: string) => void
  ): number {
    return startCore(appDataDir, appVersion, onEvent, onOpenUrl);
  }

  invokeCore(callId: number, cmd: string, argsJson: string): number {
    return invokeCore(callId, cmd, argsJson);
  }

  cancelCore(callId: number): number {
    return cancelCore(callId);
  }

  setCoreForeground(active: boolean): void {
    setCoreForeground(active);
  }

  notifyCoreUiActivity(activityJson: string): void {
    notifyCoreUiActivity(activityJson);
  }

  notifyCoreNetworkChanged(networkSnapshotJson: string): void {
    notifyCoreNetworkChanged(networkSnapshotJson);
  }

  registerCoreWebViewExecutor(
    executor: ((reqId: number, method: string, paramsJson: string, timeoutMs: number) => void) | null
  ): number {
    return registerCoreWebViewExecutor(executor);
  }

  completeCoreWebViewCommand(reqId: number, ok: boolean, resultOrErrJson: string): void {
    completeCoreWebViewCommand(reqId, ok, resultOrErrJson);
  }
}

const defaultExport: LibLindoEchMockApi = new LibLindoEchMockApi();
export default defaultExport;
