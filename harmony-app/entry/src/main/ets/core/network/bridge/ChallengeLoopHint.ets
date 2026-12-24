// @contract
// Owned state:    none (resolves loop-hint network environment & dismiss persistence)
// Inputs/Events:  currentNetworkSignature, resolveChallengeLoopNetworkEnv, shouldShowLoopHint, dismissLoopHint
// Forbidden:      UI imports, ArkWebApiBridge direct import
// Log tag:        [harmony.bridge.loop_hint]
// Targeted test:  node scripts/test-harmony-regressions.cjs

import { connection } from '@kit.NetworkKit';
import { SessionStore } from '../../storage/SessionStore';
import { EchGatewayBridge } from '../EchGatewayBridge';
import { ChallengeLoopNetworkEnv } from './BridgeTypes';

export class ChallengeLoopHint {
  private static readonly LOOP_DISMISS_TTL_MS: number = 24 * 3600_000;

  static async currentNetworkSignature(): Promise<string> {
    try {
      const hasDefault: boolean = connection.hasDefaultNetSync();
      if (!hasDefault) {
        return 'offline';
      }
      const handle: connection.NetHandle = await connection.getDefaultNet();
      const caps: connection.NetCapabilities = await connection.getNetCapabilities(handle);
      const bearer: string = (caps.bearerTypes ?? []).join(',');
      return bearer.length > 0 ? ('net|' + bearer) : 'default';
    } catch (_err) {
      return 'default';
    }
  }

  static async resolveEnv(): Promise<ChallengeLoopNetworkEnv> {
    if (EchGatewayBridge.isFakeIpDetected()) {
      return 'side_router_fake_ip';
    }
    if (EchGatewayBridge.hasSystemHttpProxyDetected()) {
      return 'system_proxy';
    }
    try {
      const handle: connection.NetHandle = await connection.getDefaultNet();
      const caps: connection.NetCapabilities = await connection.getNetCapabilities(handle);
      const bearers: connection.NetBearType[] = caps.bearerTypes ?? [];
      if (bearers.includes(connection.NetBearType.BEARER_VPN)) {
        return 'local_vpn';
      }
    } catch (_err) {
      // ignore
    }
    return 'direct';
  }

  static async dismiss(): Promise<void> {
    const sig: string = await ChallengeLoopHint.currentNetworkSignature();
    const map: Record<string, number> = SessionStore.loadChallengeLoopDismissMap();
    map[sig] = Date.now() + ChallengeLoopHint.LOOP_DISMISS_TTL_MS;
    SessionStore.saveChallengeLoopDismissMap(map);
  }

  static async isDismissed(nowMs: number = Date.now()): Promise<boolean> {
    const sig: string = await ChallengeLoopHint.currentNetworkSignature();
    const map: Record<string, number> = SessionStore.loadChallengeLoopDismissMap();
    const until: number = map[sig] ?? 0;
    return until > nowMs;
  }
}
