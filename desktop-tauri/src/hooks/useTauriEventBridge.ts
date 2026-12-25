// @contract
// Owned state:    none (registers and tears down Tauri lindo://* event listeners & ui-activity sync)
// Inputs/Events:  lindo://state-updated, verified, diag-event, auth-completing, cf-attention-needed, reading-sync-verify-needed, site-window-rescue, verify-pill, qr-login-deeplink, tray-command, update-progress, window-focus
// Forbidden:      registering listeners after bootstrap sync completes (causes cold-start deep-link races)
// Log tag:        [desktop.tauri_events]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/verificationRecovery.test.ts

import { useEffect, useLayoutEffect, useRef, type Dispatch, type MutableRefObject, type SetStateAction } from "react";
import { invoke } from "@tauri-apps/api/core";
import { emit, listen } from "@tauri-apps/api/event";
import { currentRecoveryEpoch, updateDesktopSessionContext } from "../lib/session/desktopSessionContext";
import { getEchStatus } from "../lib/bootstrap";
import { resumeTimingsAfterVerify } from "../lib/timings/api";
import { diagLog, observeRuntimePerf } from "../lib/diagnostics";
import { guestBoot, readGuestChoice } from "../lib/guestAndLinks";
import { measureDisplayRefresh, observeScrollActivity } from "../lib/scrollActivity";
import type { VerifyPillEvent } from "../lib/verificationStatus";
import type {
  BootstrapPayload,
  ComposerLaunchRequest,
  EchDesktopSnapshot,
  SiteWindowRescueEvent,
  UpdateProgressPayload,
  UserPreferences,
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
  setPreferences: Dispatch<SetStateAction<UserPreferences>>;
  setQrDeepLinkPrefill: Dispatch<SetStateAction<{ uri: string; username: string } | null>>;
  setUpdateProgress: Dispatch<SetStateAction<UpdateProgressPayload | null>>;
  setWindowFocusedState: (focused: boolean) => void;
  dispatchVerification: Dispatch<any>;
  launchOrAppendComposer: (req: ComposerLaunchRequest) => void;
}

export function useTauriEventBridge(deps: UseTauriEventBridgeDeps, composerReq: ComposerLaunchRequest | null) {
  // Always dispatch Tauri listeners through a live ref synchronized in layout phase so non-setter
  // callbacks (e.g. launchOrAppendComposer, setWindowFocusedState, dispatchVerification) never
  // capture stale closures and never mutate refs during render.
  const depsRef = useRef(deps);
  useLayoutEffect(() => {
    depsRef.current = deps;
  });

  useEffect(() => {
    const stopObservingScroll = observeScrollActivity();
    const stopMeasuringRefresh = measureDisplayRefresh();
    const stopObservingPerf = observeRuntimePerf();

    let cancelled = false;
    const unsubs: Array<() => void> = [];

    (async () => {
      try {
        // Refresh native routing at startup even when the profile page is never opened.
        void getEchStatus().catch(() => {});
        const settled = await Promise.allSettled([
          listen<{ username: string; needed: boolean }>("lindo://session-login-hint", ({ payload }) => {
            const d = depsRef.current;
            if (payload.username !== d.accountOwner.current) return;
            if (payload.needed) {
              d.setLoginHint((previous) => (previous === "dismissed" ? previous : "visible"));
            } else {
              d.setLoginHint("none");
            }
          }),
          listen<{
            rustSessionGeneration?: number;
            sessionGeneration?: number;
            isAuthorized?: boolean;
            username?: string | null;
          } | null>("lindo://state-updated", ({ payload }) => {
            const d = depsRef.current;
            const nextGen = payload?.rustSessionGeneration ?? payload?.sessionGeneration;
            if ((typeof nextGen === "number" && nextGen > 0) || payload?.isAuthorized === false) {
              updateDesktopSessionContext(
                payload?.isAuthorized === false ? "" : payload?.username,
                nextGen,
                payload?.isAuthorized
              );
            }
            d.setLoginHint("none");
            d.syncFromRustStateRef
              .current()
              .then((b) => {
                if (cancelled) return;
                const cur = depsRef.current;
                if (b.isAuthorized) {
                  if (cur.browserAuthWatchdogRef.current) {
                    clearTimeout(cur.browserAuthWatchdogRef.current);
                    cur.browserAuthWatchdogRef.current = null;
                  }
                  cur.authPending.current = false;
                  cur.setAuthCompleting(false);
                  cur.setAuthStatusHint(null);
                  cur.setAuthModalStartAdding(false);
                  cur.setShowAuthModal(false);
                  cur.setShowQrLoginModal(false);
                  cur.setQrLoginInitialMode(undefined);
                  cur.setGuestPrompt(null);
                  if (b.state.currentUser?.username) {
                    cur.setGlobalNotice(`已登录 @${b.state.currentUser.username}`);
                  }
                }
              })
              .catch((err) => {
                if (cancelled) return;
                diagLog(
                  "WARN",
                  "AUTH",
                  "StateSync",
                  `状态同步事件处理失败: ${err instanceof Error ? err.message : String(err)}`
                );
              });
          }),
          listen<{ refreshBlocked?: boolean } | null>("lindo://verified", ({ payload }) => {
            const d = depsRef.current;
            d.dispatchVerification({ type: "verified" });
            d.setCfAttentionDismissed(false);
            d.setReadingSyncVerifyNeeded(false);
            d.setReadingSyncDismissed(false);
            resumeTimingsAfterVerify();
            if (d.manualVerifyInFlight.current) return;
            d.recoveryStarted.current = currentRecoveryEpoch();
            d.recoveryRead.current =
              payload?.refreshBlocked === false
                ? Promise.resolve()
                : d.recoverVerifiedView.current();
            d.setLastVerifiedAtMs((prev) => Math.max(Date.now(), (prev ?? 0) + 1));
          }),
          listen<{ level?: string; category?: string; tag?: string; summary?: string; detail?: string }>(
            "lindo://diag-event",
            (ev) => {
              const d = depsRef.current;
              const p = ev.payload;
              if (p?.summary) {
                if (
                  d.browserAuthWatchdogRef.current &&
                  (p.summary.includes("收到默认浏览器授权回调") || p.tag === "AuthSuccess")
                ) {
                  clearTimeout(d.browserAuthWatchdogRef.current);
                  d.browserAuthWatchdogRef.current = null;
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
            const d = depsRef.current;
            d.authPending.current = Boolean(ev.payload);
            d.setAuthCompleting(d.authPending.current);
            if (!d.authPending.current && d.deferredGuest.current) {
              d.deferredGuest.current = false;
              if (d.previousAuth.current === false) {
                d.setIsGuestMode(guestBoot(readGuestChoice(), false, false));
              }
            }
          }),
          listen<boolean>("lindo://cf-attention-needed", (ev) => {
            const d = depsRef.current;
            const needed = Boolean(ev.payload);
            d.dispatchVerification({ type: "attention", needed });
            if (needed) d.setCfAttentionDismissed(false);
          }),
          listen<boolean>("lindo://reading-sync-verify-needed", (ev) => {
            const d = depsRef.current;
            const needed = Boolean(ev.payload);
            d.setReadingSyncVerifyNeeded(needed);
            if (needed) d.setReadingSyncDismissed(false);
          }),
          listen("lindo://cf-origin-without-challenge", () => {
            depsRef.current.setGlobalNotice("已连接到站点");
          }),
          listen<SiteWindowRescueEvent>("lindo://site-window-rescue", (ev) => {
            const d = depsRef.current;
            if (ev.payload?.visible) {
              d.setSiteWindowRescue(ev.payload);
              d.setRescueSwitching(false);
            } else {
              d.setSiteWindowRescue(null);
              d.setRescueSwitching(false);
            }
          }),
          listen<VerifyPillEvent>("lindo://verify-pill", ({ payload }) => {
            const d = depsRef.current;
            d.dispatchVerification({ type: "progress", event: payload });
            if (payload.stage === "unavailable") {
              d.setGlobalNotice("网页验证已通过，论坛连接尚未恢复");
            }
          }),
          listen<string>("lindo://auth-notice", (ev) => {
            const d = depsRef.current;
            const msg = String(ev.payload || "").trim();
            d.setAuthStatusHint(msg || null);
            if (msg) d.setGlobalNotice(msg);
          }),
          listen<{ uri?: string; username?: string }>("lindo://qr-login-deeplink", (ev) => {
            const d = depsRef.current;
            void invoke("clear_pending_qr_deeplink").catch(() => {});
            const uri = String(ev.payload?.uri || "").trim();
            if (!uri) return;
            const username = String(ev.payload?.username || "").trim();
            d.setQrDeepLinkPrefill({ uri, username });
            d.setQrLoginInitialMode("redeem");
            d.setShowQrLoginModal(true);
          }),
          listen<{ error?: string }>("lindo://qr-login-deeplink-error", (ev) => {
            void invoke("clear_pending_qr_deeplink").catch(() => {});
            const msg = String(ev.payload?.error || "").trim();
            if (msg) depsRef.current.setGlobalNotice(msg);
          }),
          listen<string>("lindo://tray-command", (ev) => {
            const d = depsRef.current;
            if (ev.payload === "new_topic") {
              d.launchOrAppendComposer({ action: "NEW_TOPIC" });
            } else if (ev.payload === "refresh") {
              d.loadFeedRef.current();
            }
          }),
          listen<UpdateProgressPayload>("lindo://update-progress", (ev) => {
            if (ev.payload) {
              depsRef.current.setUpdateProgress(ev.payload);
            }
          }),
          listen<EchDesktopSnapshot>("lindo://ech-updated", ({ payload }) => {
            const nextMode = payload?.mode;
            if (
              nextMode === "ech_force_direct" ||
              nextMode === "smart_auto" ||
              nextMode === "system_default"
            ) {
              depsRef.current.setPreferences((prev) =>
                prev.echRoutingMode === nextMode ? prev : { ...prev, echRoutingMode: nextMode }
              );
            }
          }),
          listen<boolean>("lindo://window-focus", (ev) => {
            depsRef.current.setWindowFocusedState(Boolean(ev.payload));
          }),
        ]);

        const registered: Array<() => void> = [];
        const errors: unknown[] = [];
        for (const item of settled) {
          if (item.status === "fulfilled") {
            registered.push(item.value);
          } else {
            errors.push(item.reason);
          }
        }

        if (cancelled) {
          registered.forEach((u) => {
            try {
              u();
            } catch {
              // ignore unlisten errors during teardown
            }
          });
          return;
        }
        unsubs.push(...registered);
        if (errors.length > 0) {
          diagLog(
            "WARN",
            "SYSTEM",
            "EventBridge",
            `部分 Tauri 事件监听注册失败 (${errors.length}/${settled.length} 项，已保留其余监听并继续引导): ${errors
              .map((e) => (e instanceof Error ? e.message : String(e)))
              .join("; ")}`
          );
        }

        if (!depsRef.current.bootRanRef.current) {
          const boot = await depsRef.current.syncFromRustStateRef.current();
          if (!cancelled) {
            depsRef.current.bootRanRef.current = true;
            diagLog("INFO", "SYSTEM", "Bootstrap", `已读取本机会话 (authorized=${boot.isAuthorized})`);
          }
        }
      } catch (err) {
        if (!cancelled) {
          diagLog(
            "WARN",
            "SYSTEM",
            "EventBridge",
            `启动引导同步失败: ${err instanceof Error ? err.message : String(err)}`
          );
        }
      }
    })();

    return () => {
      cancelled = true;
      stopObservingScroll();
      stopMeasuringRefresh();
      stopObservingPerf();
      if (depsRef.current.browserAuthWatchdogRef.current) {
        clearTimeout(depsRef.current.browserAuthWatchdogRef.current);
        depsRef.current.browserAuthWatchdogRef.current = null;
      }
      unsubs.forEach((u) => {
        try {
          u();
        } catch {
          // ignore unlisten errors during teardown
        }
      });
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
