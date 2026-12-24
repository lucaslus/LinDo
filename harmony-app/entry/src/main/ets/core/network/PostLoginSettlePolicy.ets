// @contract
// Owned state:    none (thin single-track ArkTS adapter delegating post-login & verify settlement to Rust lindo-core)
// Inputs/Events:  evaluatePostLoginSettleTick, getVerifyCoordinatorSnapshot, resetVerifyCoordinatorOnSessionChange, resetVerifyCoordinatorOnHealthy
// Forbidden:      duplicating Rust post-login settle timing constants or verify-coordinator state
// Log tag:        [harmony.post_login_settle]
// Targeted test:  node scripts/test-harmony-regressions.cjs

import { readBool, readNum, readStr } from '../model/LinuxDoModels';
import { HarmonyRustSync } from './LindoCoreSyncDispatcher';

export type PostLoginSettleKind = 'continue' | 'abort_session_changed' | 'complete';

export class PostLoginSettleResult {
  readonly decision: PostLoginSettleKind;
  readonly reason: string;

  constructor(decision: PostLoginSettleKind, reason: string = '') {
    this.decision = decision;
    this.reason = reason;
  }
}

export class VerifyCoordinatorSnapshot {
  readonly active: boolean;
  readonly lastPassedRound: number;
  readonly inCooldown: boolean;

  constructor(active: boolean, lastPassedRound: number, inCooldown: boolean) {
    this.active = active;
    this.lastPassedRound = lastPassedRound;
    this.inCooldown = inCooldown;
  }
}

/**
 * 登录后 ArkWeb 静置收敛与验证协调薄适配层（100% 委托 Rust `lindo-core` 的
 * `ug_post_login_settle_evaluate` 与 `ug_verify_*` 命令，与 Android `AndroidPostLoginSettlePolicy.kt` 保持 1:1）。
 */
export class PostLoginSettlePolicy {
  static readonly POLL_INTERVAL_MS: number = 750;
  /** Post-pageFinished fallback grace window aligned with Rust `POST_LOGIN_UNROTATED_POST_FINISH_SETTLE_MS`. */
  static readonly UNROTATED_POST_FINISH_SETTLE_MS: number = 6_500;
  /** Local defensive ceiling aligned with Rust `POST_LOGIN_HARD_MAX_PARK_MS` so unknown/empty FFI verdicts never wedge the modal. */
  static readonly HARD_MAX_PARK_MS: number = 18_000;

  static evaluateSettleTick(
    parkedElapsedMs: number,
    pageFinishedElapsedMs: number | null,
    rtRotatedWhileParked: boolean,
    sessionStillMatches: boolean
  ): PostLoginSettleResult {
    const res: Record<string, Object> | null = HarmonyRustSync.callObj(
      'ug_post_login_settle_evaluate',
      '{"parkedElapsedMs":' + HarmonyRustSync.encodeInt(parkedElapsedMs) +
        ',"pageFinishedElapsedMs":' + HarmonyRustSync.encodeNullableNum(pageFinishedElapsedMs) +
        ',"rtRotatedWhileParked":' + (rtRotatedWhileParked ? 'true' : 'false') +
        ',"sessionStillMatches":' + (sessionStillMatches ? 'true' : 'false') + '}'
    );
    if (res === null) {
      if (!sessionStillMatches) {
        return new PostLoginSettleResult('abort_session_changed', 'session_changed');
      }
      if (parkedElapsedMs >= PostLoginSettlePolicy.HARD_MAX_PARK_MS) {
        return new PostLoginSettleResult('complete', 'hard_cap_fallback');
      }
      if (pageFinishedElapsedMs !== null && pageFinishedElapsedMs >= PostLoginSettlePolicy.UNROTATED_POST_FINISH_SETTLE_MS) {
        return new PostLoginSettleResult('complete', 'post_finish_fallback');
      }
      return new PostLoginSettleResult('continue', 'native_unavailable_wait');
    }
    const rawDecision: string = readStr(res, 'decision', '');
    const reason: string = readStr(res, 'reason', '');
    if (rawDecision === 'abort_session_changed' || !sessionStillMatches) {
      return new PostLoginSettleResult('abort_session_changed', reason.length > 0 ? reason : 'session_changed');
    }
    if (rawDecision === 'complete') {
      return new PostLoginSettleResult('complete', reason);
    }
    if (parkedElapsedMs >= PostLoginSettlePolicy.HARD_MAX_PARK_MS) {
      return new PostLoginSettleResult('complete', 'hard_cap_fallback');
    }
    return new PostLoginSettleResult('continue', reason);
  }

  static getVerifyCoordinatorSnapshot(nowMs: number = Date.now()): VerifyCoordinatorSnapshot {
    const snap: Record<string, Object> | null = HarmonyRustSync.callObj(
      'ug_verify_snapshot',
      HarmonyRustSync.scopedPrefix() + ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}'
    );
    const inCooldown: boolean = HarmonyRustSync.callBool(
      'ug_verify_is_in_cooldown',
      HarmonyRustSync.scopedPrefix() + ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}'
    );
    if (snap === null) {
      return new VerifyCoordinatorSnapshot(false, 0, inCooldown);
    }
    return new VerifyCoordinatorSnapshot(
      readBool(snap, 'active', false),
      Math.max(0, Math.floor(readNum(snap, 'lastPassedRound', 0))),
      inCooldown
    );
  }

  static resetVerifyCoordinatorOnSessionChange(nowMs: number = Date.now()): void {
    HarmonyRustSync.callBool(
      'ug_verify_reset_session',
      HarmonyRustSync.scopedPrefix() + ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}'
    );
  }

  static resetVerifyCoordinatorOnHealthy(nowMs: number = Date.now()): void {
    HarmonyRustSync.callBool(
      'ug_verify_reset_healthy',
      HarmonyRustSync.scopedPrefix() + ',"nowMs":' + HarmonyRustSync.encodeInt(nowMs) + '}'
    );
  }
}
