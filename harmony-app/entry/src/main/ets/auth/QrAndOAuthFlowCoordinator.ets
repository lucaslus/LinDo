// @contract
// Owned state:    none (thin coordinator for pending browser OAuth cleanup & lifecycle)
// Inputs/Events:  clearPendingBrowserOAuth
// Forbidden:      ArkUI components, logging raw OAuth keys/nonces
// Log tag:        [harmony.verify]
// Targeted test:  bash scripts/run_harmony_tests.sh --local

import { SessionStore } from '../core/storage/SessionStore';

export class QrAndOAuthFlowCoordinator {
  static clearPendingBrowserOAuth(): Promise<void> {
    return SessionStore.clearPendingBrowserOAuth();
  }
}
