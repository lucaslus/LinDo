// @contract
// Owned state:    none (bridge DTOs, semaphore primitive, and loop-guide constants)
// Inputs/Events:  BinaryFetchResult, SvgWebRasterOutcome, ChallengeLoopNetworkEnv, VERIFY_LOOP_GUIDE_URL, AsyncSemaphore
// Forbidden:      owning ArkWeb controller or calling Rust core directly
// Log tag:        [harmony.bridge.types]
// Targeted test:  node scripts/test-harmony-parity-probes.cjs

import { BridgeHttpResponse } from '../WebBridgeContract';


export interface DispatchOptions {
  singleAttempt?: boolean;
  allowDispatch?: () => boolean;
  sessionCheck?: string;
}

export class BinaryFetchResult {
  ok: boolean;
  base64: string;
  status: number;
  transientFailure: boolean;
  cfChallenge: boolean;
  retryAfterMs: number;
  tooLarge: boolean;
  errorCode: string;

  constructor(
    ok: boolean,
    base64: string = '',
    status: number = 0,
    transientFailure: boolean = false,
    cfChallenge: boolean = false,
    retryAfterMs: number = 0,
    tooLarge: boolean = false,
    errorCode: string = ''
  ) {
    this.ok = ok;
    this.base64 = base64;
    this.status = status;
    this.transientFailure = transientFailure;
    this.cfChallenge = cfChallenge;
    this.retryAfterMs = retryAfterMs;
    this.tooLarge = tooLarge;
    this.errorCode = errorCode;
  }
}

export class SvgWebRasterOutcome {
  ok: boolean;
  base64: string;
  transientFailure: boolean;
  reason: string;

  constructor(
    ok: boolean,
    base64: string = '',
    transientFailure: boolean = false,
    reason: string = ''
  ) {
    this.ok = ok;
    this.base64 = base64;
    this.transientFailure = transientFailure;
    this.reason = reason;
  }
}

export type ChallengeLoopNetworkEnv = 'side_router_fake_ip' | 'local_vpn' | 'system_proxy' | 'direct';

export const VERIFY_LOOP_GUIDE_URL: string = 'https://lucaslus.github.io/LinDo/docs/verification/#proxy-verify-loop';

export interface PendingHttpCall {
  resolve: (resp: BridgeHttpResponse) => void;
  timerId: number;
  isBackground: boolean;
  isRead: boolean;
  url: string;
  createdAtMs: number;
}

export interface PendingBinaryCall {
  resolve: (b64: string) => void;
  timerId: number;
}

export class AsyncSemaphore {
  private readonly maxPermits: number;
  private active: number = 0;
  private waiters: Array<() => void> = [];

  constructor(maxPermits: number) {
    this.maxPermits = Math.max(1, maxPermits);
  }

  acquire(): Promise<void> {
    if (this.active < this.maxPermits) {
      this.active += 1;
      return Promise.resolve();
    }
    return new Promise<void>((resolve: () => void) => {
      this.waiters.push(resolve);
    });
  }

  release(): void {
    const next: (() => void) | undefined = this.waiters.shift();
    if (next !== undefined) {
      next();
    } else {
      this.active = Math.max(0, this.active - 1);
    }
  }
}

