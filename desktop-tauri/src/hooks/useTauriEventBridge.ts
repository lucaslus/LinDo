// @contract
// Owned state:    none (registers and tears down Tauri lindo://* event listeners & ui-activity sync)
// Inputs/Events:  lindo://state-updated, verified, diag-event, auth-completing, cf-attention-needed, reading-sync-verify-needed, site-window-rescue, verify-pill, qr-login-deeplink, tray-command, update-progress, window-focus
// Forbidden:      registering listeners after bootstrap sync completes (causes cold-start deep-link races)
// Log tag:        [desktop.tauri_events]
// Targeted test:  node scripts/test-desktop-qr-login.mjs

import { useEffect, type Dispatch, type MutableRefObject, type SetStateAction } from "react";
import { invoke } from "@tauri-apps/api/core";
import { emit, listen } from "@tauri-apps/api/event";
import {
  currentRecoveryEpoch,
  getEchStatus,
  resumeTimingsAfterVerify,
  updateDesktopSessionContext,
} from "../lib/api";
import { diagLog, observeRuntimePerf } from "../lib/diagnostics";
import { guestBoot, readGuestChoice } from "../lib/guestAndLinks";
import { measureDisplayRefresh, observeScrollActivity } from "../lib/scrollActivity";
import type { VerifyPillEvent } from "../lib/verificationStatus";
import type {
  BootstrapPayload,
  ComposerLaunchRequest,
  SiteWindowRescueEvent,
  UpdateProgressPayload,
} from "../lib/types";

export interface UseTauriEventBridgeDeps {
  accountOwner: MutableRefObject<string | null | undefined>;
  syncFromRustStateRef: MutableRefObject<() => Promise<BootstrapPayload>>;
  browserAuthWatchdogRef: MutableRefObject<ReturnType<typeof setTimeout> | null>;
  authPending: MutableRefObject<boolean>;
  deferredGuest: MutableRefObject<boolean>;
  previousAuth: MutableRefObject<boolean | null | undefined>;
  manualVerifyInFlight: MutableRefObject<boolean>;
  recoveryStarted: MutableRefObject<number>;
  recoveryRead: MutableRefObject<Promise<void>>;
  recoverVerifiedView: MutableRefObject<() => Promise<void>>;
  loadFeedRef: MutableRefObject<() => void>;
  bootRanRef: MutableRefObject<boolean>;
  setLoginHint: Dispatch<SetStateAction<"none" | "visible" | "dismissed">>;
  setAuthCompleting: Dispatch<SetStateAction<boolean>>;
  setAuthStatusHint: Dispatch<SetStateAction<string | null>>;
  setAuthModalStartAdding: Dispatch<SetStateAction<boolean>>;
  setShowAuthModal: Dispatch<SetStateAction<boolean>>;
  setShowQrLoginModal: Dispatch<SetStateAction<boolean>>;
  setQrLoginInitialMode: Dispatch<SetStateAction<"generate" | "redeem" | undefined>>;
  setGuestPrompt: Dispatch<SetStateAction<any>>;
  setGlobalNotice: Dispatch<SetStateAction<string | null>>;
  setCfAttentionDismissed: Dispatch<SetStateAction<boolean>>;
  setReadingSyncVerifyNeeded: Dispatch<SetStateAction<boolean>>;
  setReadingSyncDismissed: Dispatch<SetStateAction<boolean>>;
  setLastVerifiedAtMs: Dispatch<SetStateAction<number | null>>;
  setIsGuestMode: Dispatch<SetStateAction<boolean>>;
  setSiteWindowRescue: Dispatch<SetStateAction<SiteWindowRescueEvent | null>>;
  setRescueSwitching: Dispatch<SetStateAction<boolean>>;
  setQrDeepLinkPrefill: Dispatch<SetStateAction<{ uri: string; username: string } | null>>;
  setUpdateProgress: Dispatch<SetStateAction<UpdateProgressPayload | null>>;
  setWindowFocusedState: (focused: boolean) => void;
  dispatchVerification: Dispatch<any>;
  launchOrAppendComposer: (req: ComposerLaunchRequest) => void;
}

export function useTauriEventBridge(deps: UseTauriEventBridgeDeps, composerReq: ComposerLaunchRequest | null) {
  useEffect(() => {
    const stopObservingScroll = observeScrollActivity();
    const stopMeasuringRefresh = measureDisplayRefresh();
    const stopObservingPerf = observeRuntimePerf();

    let cancelled = false;
    const unsubs: Array<() => void> = [];

    (async () => {
      // Refresh native routing at startup even when the profile page is never opened.
      void getEchStatus().catch(() => {});
      const registered = await Promise.all([
        listen<{ username: string; needed: boolean }>("lindo://session-login-hint", ({ payload }) => {
          if (payload.username !== deps.accountOwner.current) return;
          if (payload.needed) {
            deps.setLoginHint((previous) => (previous === "dismissed" ? previous : "visible"));
          } else {
            deps.setLoginHint("none");
          }
        }),
        listen<{
          rustSessionGeneration?: number;
          sessionGeneration?: number;
          isAuthorized?: boolean;
          username?: string | null;
        } | null>("lindo://state-updated", ({ payload }) => {
          const nextGen = payload?.rustSessionGeneration ?? payload?.sessionGeneration;
          if ((typeof nextGen === "number" && nextGen > 0) || payload?.isAuthorized === false) {
            updateDesktopSessionContext(
              payload?.isAuthorized === false ? "" : payload?.username,
              nextGen,
              payload?.isAuthorized
            );
          }
          deps.setLoginHint("none");
          deps.syncFromRustStateRef.current().then((b) => {
            if (b.isAuthorized) {
              if (deps.browserAuthWatchdogRef.current) {
                clearTimeout(deps.browserAuthWatchdogRef.current);
                deps.browserAuthWatchdogRef.current = null;
              }
              deps.authPending.current = false;
              deps.setAuthCompleting(false);
              deps.setAuthStatusHint(null);
              deps.setAuthModalStartAdding(false);
              deps.setShowAuthModal(false);
              deps.setShowQrLoginModal(false);
              deps.setQrLoginInitialMode(undefined);
              deps.setGuestPrompt(null);
              if (b.state.currentUser?.username) {
                deps.setGlobalNotice(`已登录 @${b.state.currentUser.username}`);
              }
            }
          });
        }),
        listen<{ refreshBlocked?: boolean } | null>("lindo://verified", ({ payload }) => {
          deps.dispatchVerification({ type: "verified" });
          deps.setCfAttentionDismissed(false);
          deps.setReadingSyncVerifyNeeded(false);
          deps.setReadingSyncDismissed(false);
          resumeTimingsAfterVerify();
          if (deps.manualVerifyInFlight.current) return;
          deps.recoveryStarted.current = currentRecoveryEpoch();
          deps.recoveryRead.current =
            payload?.refreshBlocked === false
              ? Promise.resolve()
              : deps.recoverVerifiedView.current();
          deps.setLastVerifiedAtMs((prev) => Math.max(Date.now(), (prev ?? 0) + 1));
        }),
        listen<{ level?: string; category?: string; tag?: string; summary?: string; detail?: string }>(
          "lindo://diag-event",
          (ev) => {
            const p = ev.payload;
            if (p?.summary) {
              if (
                deps.browserAuthWatchdogRef.current &&
                (p.summary.includes("收到默认浏览器授权回调") || p.tag === "AuthSuccess")
              ) {
                clearTimeout(deps.browserAuthWatchdogRef.current);
                deps.browserAuthWatchdogRef.current = null;
              }
              diagLog(
                (p.level as any) || "INFO",
                (p.category as any) || "AUTH",
                p.tag || "Native",
                p.summary,
                p.detail
              );
            }
          }
        ),
        listen<boolean>("lindo://auth-completing", (ev) => {
          deps.authPending.current = Boolean(ev.payload);
          deps.setAuthCompleting(deps.authPending.current);
          if (!deps.authPending.current && deps.deferredGuest.current) {
            deps.deferredGuest.current = false;
            if (deps.previousAuth.current === false) {
              deps.setIsGuestMode(guestBoot(readGuestChoice(), false, false));
            }
          }
        }),
        listen<boolean>("lindo://cf-attention-needed", (ev) => {
          const needed = Boolean(ev.payload);
          deps.dispatchVerification({ type: "attention", needed });
          if (needed) deps.setCfAttentionDismissed(false);
        }),
        listen<boolean>("lindo://reading-sync-verify-needed", (ev) => {
          const needed = Boolean(ev.payload);
          deps.setReadingSyncVerifyNeeded(needed);
          if (needed) deps.setReadingSyncDismissed(false);
        }),
        listen("lindo://cf-origin-without-challenge", () => {
          deps.setGlobalNotice("已连接到站点");
        }),
        listen<SiteWindowRescueEvent>("lindo://site-window-rescue", (ev) => {
          if (ev.payload?.visible) {
            deps.setSiteWindowRescue(ev.payload);
            deps.setRescueSwitching(false);
          } else {
            deps.setSiteWindowRescue(null);
            deps.setRescueSwitching(false);
          }
        }),
        listen<VerifyPillEvent>("lindo://verify-pill", ({ payload }) => {
          deps.dispatchVerification({ type: "progress", event: payload });
          if (payload.stage === "unavailable") {
            deps.setGlobalNotice("网页验证已通过，论坛连接尚未恢复");
          }
        }),
        listen<string>("lindo://auth-notice", (ev) => {
          const msg = String(ev.payload || "").trim();
          deps.setAuthStatusHint(msg || null);
          if (msg) deps.setGlobalNotice(msg);
        }),
        listen<{ uri?: string; username?: string }>("lindo://qr-login-deeplink", (ev) => {
          void invoke("clear_pending_qr_deeplink").catch(() => {});
          const uri = String(ev.payload?.uri || "").trim();
          if (!uri) return;
          const username = String(ev.payload?.username || "").trim();
          deps.setQrDeepLinkPrefill({ uri, username });
          deps.setQrLoginInitialMode("redeem");
          deps.setShowQrLoginModal(true);
        }),
        listen<{ error?: string }>("lindo://qr-login-deeplink-error", (ev) => {
          void invoke("clear_pending_qr_deeplink").catch(() => {});
          const msg = String(ev.payload?.error || "").trim();
          if (msg) deps.setGlobalNotice(msg);
        }),
        listen<string>("lindo://tray-command", (ev) => {
          if (ev.payload === "new_topic") {
            deps.launchOrAppendComposer({ action: "NEW_TOPIC" });
          } else if (ev.payload === "refresh") {
            deps.loadFeedRef.current();
          }
        }),
        listen<UpdateProgressPayload>("lindo://update-progress", (ev) => {
          if (ev.payload) {
            deps.setUpdateProgress(ev.payload);
          }
        }),
        listen<boolean>("lindo://window-focus", (ev) => {
          deps.setWindowFocusedState(Boolean(ev.payload));
        }),
      ]);

      if (cancelled) {
        registered.forEach((u) => u());
        return;
      }
      unsubs.push(...registered);

      if (!deps.bootRanRef.current) {
        deps.bootRanRef.current = true;
        const boot = await deps.syncFromRustStateRef.current();
        diagLog("INFO", "SYSTEM", "Bootstrap", `已读取本机会话 (authorized=${boot.isAuthorized})`);
      }
    })();

    return () => {
      cancelled = true;
      stopObservingScroll();
      stopMeasuringRefresh();
      stopObservingPerf();
      if (deps.browserAuthWatchdogRef.current) {
        clearTimeout(deps.browserAuthWatchdogRef.current);
        deps.browserAuthWatchdogRef.current = null;
      }
      unsubs.forEach((u) => u());
    };
  }, []);

  // Sync composer / typing / visibility activity to Rust bridge so proactive CF security confirmation
  // never steals focus while user is typing in ComposerModal or composing IME text.
  useEffect(() => {
    emit("lindo://ui-activity", {
      composerOpen: Boolean(composerReq),
      ...(composerReq ? {} : { imeComposing: false }),
      windowVisible: typeof document !== "undefined" ? !document.hidden : true,
    }).catch(() => {});
  }, [composerReq]);
}
