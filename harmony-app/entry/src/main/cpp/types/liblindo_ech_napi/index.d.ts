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
