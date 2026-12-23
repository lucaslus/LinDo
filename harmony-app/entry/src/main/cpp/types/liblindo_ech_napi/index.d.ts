export const generateCaJson: () => string;
export const startGateway: (certPem: string, keyPem: string) => number;
export const startGatewayWithMode: (
  certPem: string,
  keyPem: string,
  routeMode: number,
  proxyHost: string,
  proxyPort: number,
  netHandle?: number,
  bypassVpn?: boolean
) => number;
export const setRouteMode: (routeMode: number, proxyHost: string, proxyPort: number) => boolean;
export const updateNetwork: (netHandle: number, bypassVpn: boolean) => void;
export const canBindNetwork: (netHandle: number) => boolean;
export const setBrowserMajorVersion: (major: number) => void;
export const notifyNetworkChanged: () => void;
export const getRouteMode: () => string;
export const stopGateway: () => void;
export const verifyLeafDer: (leafDer: Uint8Array, host: string) => boolean;
export const shouldMitmHost: (host: string) => boolean;
export const rotateStickyIp: () => void;
export const rotateStickyIpForChallenge: () => void;
export const getStatusJson: () => string;

export const callCoreSync: (cmd: string, argsJson: string) => string;
export const startCore: (
  appDataDir: string,
  appVersion: string,
  onEvent: (callId: number, eventOrError: string | null, payloadJson: string) => void,
  onOpenUrl?: (url: string) => void
) => number;
export const invokeCore: (callId: number, cmd: string, argsJson: string) => number;
export const cancelCore: (callId: number) => number;
export const setCoreForeground: (active: boolean) => void;
export const notifyCoreUiActivity: (activityJson: string) => void;
export const notifyCoreNetworkChanged: (networkSnapshotJson: string) => void;
export const registerCoreWebViewExecutor: (
  executor: ((reqId: number, method: string, paramsJson: string, timeoutMs: number) => void) | null
) => number;
export const completeCoreWebViewCommand: (
  reqId: number,
  ok: boolean,
  resultOrErrJson: string
) => void;
