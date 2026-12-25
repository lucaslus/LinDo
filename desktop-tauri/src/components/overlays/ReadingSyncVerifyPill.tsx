// @contract
// Owned state:    none (presentational floating verification pills, rescue portal, and toast)
// Inputs/Events:  verification pill state, reading-sync challenge hint, site-window rescue event
// Forbidden:      wrapping fixed overlays inside transformed/contained split panes (portal rescue to document.body)
// Log tag:        [desktop.verify_pill]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/composerMessagesAndScreenTrack.test.ts

import React, { useEffect, useRef } from "react";
import { createPortal } from "react-dom";
import { invoke } from "@tauri-apps/api/core";
import { LinDoIcons } from "../LinDoIcons";
import { extractTauriErrorMessage, markManualRetryIntent } from "../../lib/session/desktopSessionContext";
import { switchNetworkModeAndRetrySiteWindow, switchToForceDirectAndRetrySiteWindow } from "../../lib/bootstrap";
import type { SiteWindowRescueEvent, UserPreferences } from "../../lib/types";

export interface ReadingSyncVerifyPillProps {
  inMainApp: boolean;
  isWideLayout: boolean;
  isMacos?: boolean;
  isAuthorized: boolean;
  pillVisible: boolean;
  cfAttentionNeeded: boolean;
  cfAttentionDismissed: boolean;
  readingSyncVerifyNeeded: boolean;
  readingSyncDismissed: boolean;
  composerOpen: boolean;
  narrowShowingReader: boolean;
  hasActiveSummary: boolean;
  authCompleting: boolean;
  switchingBusy: boolean;
  siteWindowRescue: SiteWindowRescueEvent | null;
  rescueSwitching: boolean;
  globalNotice: string | null;
  onHidePill: () => void;
  onTriggerVerify: (opts: { source: "pill"; forceRefresh?: boolean }) => void;
  onClearAttention: () => void;
  onDirectRetry: () => void;
  onSetReadingSyncVerifyNeeded: (needed: boolean) => void;
  onSetReadingSyncDismissed: (dismissed: boolean) => void;
  onSetRescueSwitching: (switching: boolean) => void;
  onSetSiteWindowRescue: React.Dispatch<React.SetStateAction<SiteWindowRescueEvent | null>>;
  onSetPreferences: React.Dispatch<React.SetStateAction<UserPreferences>>;
  onSetGlobalNotice: (msg: string | null) => void;
}

export const ReadingSyncVerifyPill: React.FC<ReadingSyncVerifyPillProps> = React.memo(({
  inMainApp,
  isWideLayout,
  isMacos = false,
  isAuthorized,
  pillVisible,
  cfAttentionNeeded,
  cfAttentionDismissed,
  readingSyncVerifyNeeded,
  readingSyncDismissed,
  composerOpen,
  narrowShowingReader,
  hasActiveSummary,
  authCompleting,
  switchingBusy,
  siteWindowRescue,
  rescueSwitching,
  globalNotice,
  onHidePill,
  onTriggerVerify,
  onClearAttention,
  onDirectRetry,
  onSetReadingSyncVerifyNeeded,
  onSetReadingSyncDismissed,
  onSetRescueSwitching,
  onSetSiteWindowRescue,
  onSetPreferences,
  onSetGlobalNotice,
}) => {
  const mountedRef = useRef(true);
  useEffect(() => {
    mountedRef.current = true;
    return () => {
      mountedRef.current = false;
    };
  }, []);

  return (
    <>
      {/* 4 档渐进式安全校验轻胶囊 / 窄屏或欢迎页安全确认入口（宽屏主界面已整合至 SideRail 盾牌指示器，避免双重提示） */}
      {(!inMainApp || !isWideLayout) &&
        (pillVisible ||
          (inMainApp &&
            cfAttentionNeeded &&
            !cfAttentionDismissed &&
            (composerOpen || !narrowShowingReader || !hasActiveSummary))) &&
        !authCompleting &&
        !switchingBusy && (
          <div className="fixed bottom-5 right-5 z-[45] flex items-center gap-1.5">
            <button
              type="button"
              onMouseDown={(e) => e.preventDefault()}
              onClick={() => {
                if (pillVisible) onHidePill();
                onTriggerVerify({ source: "pill" });
              }}
              title="点击展开安全确认面板"
              className="lindo-interactive group flex w-max whitespace-nowrap items-center gap-2 rounded-full px-3.5 py-1.5 shadow-lg transition-[background-color,color,border-color,opacity] duration-150 cursor-pointer"
              style={{
                backgroundColor: "color-mix(in srgb, var(--card-surface) 92%, transparent)",
                backdropFilter: "blur(12px)",
                WebkitBackdropFilter: "blur(12px)",
                border: "0.5px solid var(--hairline)",
                color: "var(--ink-primary)",
              }}
            >
              {pillVisible ? (
                <span
                  className="h-2 w-2 rounded-full animate-pulse shrink-0"
                  style={{ backgroundColor: "var(--brand-gold)" }}
                />
              ) : (
                <LinDoIcons.ShieldCheck
                  size={13.5}
                  className="shrink-0"
                  style={{ color: "var(--brand-gold)" }}
                />
              )}
              <span className="text-[12px] font-medium" style={{ color: "var(--ink-primary)" }}>
                {pillVisible ? "安全校验中…" : "连接需安全确认 · 去验证"}
              </span>
              <LinDoIcons.ChevronRight
                size={12.5}
                className="opacity-65 group-hover:opacity-100 transition-opacity"
                style={{ color: "var(--ink-tertiary)" }}
              />
            </button>
            {!pillVisible && inMainApp && (
              <button
                type="button"
                data-testid="verify-pill-refresh-btn"
                onMouseDown={(e) => e.preventDefault()}
                onClick={() => {
                  markManualRetryIntent();
                  onClearAttention();
                  onDirectRetry();
                }}
                aria-label="直接刷新重试"
                title="直接刷新重试（误判时可跳过验证）"
                className="lindo-interactive flex h-[31px] w-[31px] items-center justify-center rounded-full shadow-lg transition-[background-color,color,border-color,opacity] duration-150 cursor-pointer hover:opacity-90"
                style={{
                  backgroundColor: "color-mix(in srgb, var(--card-surface) 92%, transparent)",
                  backdropFilter: "blur(12px)",
                  WebkitBackdropFilter: "blur(12px)",
                  border: "0.5px solid var(--hairline)",
                  color: "var(--ink-secondary)",
                }}
              >
                <LinDoIcons.Refresh size={13.5} />
              </button>
            )}
          </div>
        )}

      {/* 仅阅读计数连续硬挑战时的非打断轻胶囊（不触发全局后台暂停） */}
      {inMainApp &&
        !isWideLayout &&
        isAuthorized &&
        readingSyncVerifyNeeded &&
        !readingSyncDismissed &&
        !cfAttentionNeeded &&
        !pillVisible &&
        !authCompleting &&
        !switchingBusy && (
          <div className="fixed bottom-5 right-5 z-[45] flex items-center gap-1.5">
            <button
              type="button"
              data-testid="reading-sync-verify-pill"
              onMouseDown={(e) => e.preventDefault()}
              onClick={() => {
                onSetReadingSyncVerifyNeeded(false);
                onTriggerVerify({ source: "pill", forceRefresh: true });
              }}
              title="阅读计数同步受阻，点击刷新安全确认"
              className="lindo-interactive group flex w-max whitespace-nowrap items-center gap-2 rounded-full px-3.5 py-1.5 shadow-lg transition-[background-color,color,border-color,opacity] duration-150 cursor-pointer"
              style={{
                backgroundColor: "color-mix(in srgb, var(--card-surface) 92%, transparent)",
                backdropFilter: "blur(12px)",
                WebkitBackdropFilter: "blur(12px)",
                border: "0.5px solid var(--hairline)",
                color: "var(--ink-primary)",
              }}
            >
              <span
                className="h-2 w-2 rounded-full shrink-0"
                style={{ backgroundColor: "var(--brand-gold)" }}
              />
              <span className="text-[12px] font-medium" style={{ color: "var(--ink-primary)" }}>
                阅读计数受阻 · 去验证
              </span>
              <LinDoIcons.ChevronRight
                size={12.5}
                className="opacity-65 group-hover:opacity-100 transition-opacity"
                style={{ color: "var(--ink-tertiary)" }}
              />
            </button>
            <button
              type="button"
              data-testid="reading-sync-verify-dismiss"
              onMouseDown={(e) => e.preventDefault()}
              onClick={() => {
                onSetReadingSyncDismissed(true);
                void invoke("dismiss_reading_sync_verify_hint").catch(() => {});
              }}
              aria-label="忽略阅读计数提示"
              className="lindo-interactive flex h-[31px] w-[31px] items-center justify-center rounded-full shadow-lg transition-[background-color,color,border-color,opacity] duration-150 cursor-pointer hover:opacity-90"
              style={{
                backgroundColor: "color-mix(in srgb, var(--card-surface) 92%, transparent)",
                backdropFilter: "blur(12px)",
                WebkitBackdropFilter: "blur(12px)",
                border: "0.5px solid var(--hairline)",
                color: "var(--ink-secondary)",
              }}
            >
              <LinDoIcons.Close size={13.5} />
            </button>
          </div>
        )}

      {/* 验证/登录/OTP 窗口检测到验证码受阻/循环时的双向救援条 */}
      {siteWindowRescue?.visible &&
        typeof document !== "undefined" &&
        (() => {
          const targetMode =
            siteWindowRescue.recommendedMode ??
            (siteWindowRescue.canForceDirect ? "ech_force_direct" : null);
          // macOS native sheet already displays `_forceDirectBtn` in its header bar for
          // verify/login/otp windows; suppress duplicate background clickable card on macOS
          // while preserving `browser_callback` and text-only VPN guidance (`targetMode == null`).
          if (isMacos && siteWindowRescue.mode !== "browser_callback" && Boolean(targetMode)) {
            return null;
          }
          const targetLabel =
            targetMode === "ech_force_direct"
              ? "切换内置直连"
              : targetMode === "smart_auto"
                ? "切换代理优先"
                : targetMode === "system_default"
                  ? "跟随系统网络"
                  : null;
          const summaryText =
            siteWindowRescue.reason === "challenge_loop"
              ? siteWindowRescue.vpnYielded
                ? "验证反复跳转，可切换代理为全局模式重试"
                : targetMode === "ech_force_direct"
                  ? "验证反复跳转，可切换内置直连重试"
                  : targetMode === "smart_auto"
                    ? "验证反复跳转，可切换代理优先重试"
                    : targetMode === "system_default"
                      ? "验证反复跳转，可切换跟随系统网络重试"
                      : "验证反复跳转"
              : siteWindowRescue.vpnYielded
                ? "验证码加载受阻，可切换代理为全局模式重试"
                : targetMode === "smart_auto"
                  ? "直连验证码受阻，可切换代理优先重试"
                  : targetMode === "system_default"
                    ? "直连验证码受阻，可切换跟随系统网络重试"
                    : "验证码加载受阻";
          return createPortal(
            <div
              role="status"
              aria-live="polite"
              data-testid="site-window-rescue-card"
              className="fixed bottom-16 right-5 z-[60] flex max-w-[calc(100vw-2.5rem)] items-center gap-2.5 rounded-2xl py-2 pl-3.5 pr-2 shadow-2xl"
            style={{
              backgroundColor: "color-mix(in srgb, var(--card-surface) 97%, transparent)",
              backdropFilter: "blur(16px)",
              WebkitBackdropFilter: "blur(16px)",
              border: "0.5px solid var(--hairline)",
              color: "var(--ink-primary)",
            }}
          >
            <LinDoIcons.ShieldCheck
              size={15}
              className="shrink-0"
              style={{ color: "var(--brand-gold)" }}
            />
            <span className="min-w-0 text-[12.2px] font-medium leading-snug">
              {summaryText}
            </span>
            {targetMode && targetLabel && (
              <button
                type="button"
                data-testid="site-window-rescue-force-direct-btn"
                disabled={rescueSwitching}
                onClick={() => {
                  onSetRescueSwitching(true);
                  const invokeSwitch =
                    targetMode === "ech_force_direct"
                      ? switchToForceDirectAndRetrySiteWindow()
                      : switchNetworkModeAndRetrySiteWindow(targetMode);
                  void invokeSwitch
                    .then((snap) => {
                      if (!mountedRef.current) return;
                      onSetPreferences((prev) => ({ ...prev, echRoutingMode: targetMode }));
                      if (targetMode !== "ech_force_direct" || !snap?.vpnYielded) {
                        onSetSiteWindowRescue(null);
                        onSetGlobalNotice(`已${targetLabel}`);
                      } else {
                        onSetSiteWindowRescue((prev) =>
                          prev
                            ? {
                                ...prev,
                                canForceDirect: false,
                                recommendedMode: "smart_auto",
                                vpnYielded: true,
                              }
                            : prev
                        );
                      }
                    })
                    .catch((err) => {
                      if (!mountedRef.current) return;
                      onSetGlobalNotice(extractTauriErrorMessage(err, `${targetLabel}失败，请重试`));
                    })
                    .finally(() => {
                      // Always clear parent rescueSwitching even if this overlay unmounted mid-flight
                      // so App.tsx can never stay stuck in switching state.
                      onSetRescueSwitching(false);
                    });
                }}
                className="lindo-interactive shrink-0 whitespace-nowrap w-max rounded-full px-2.5 py-1 text-[11.6px] font-medium cursor-pointer disabled:opacity-60"
                style={{
                  backgroundColor: "color-mix(in srgb, var(--brand-gold) 14%, transparent)",
                  border: "0.5px solid color-mix(in srgb, var(--brand-gold) 36%, transparent)",
                  color: "var(--brand-gold)",
                }}
              >
                {rescueSwitching ? "切换中…" : targetLabel}
              </button>
            )}
            <button
              type="button"
              aria-label="关闭提示"
              onClick={() => onSetSiteWindowRescue(null)}
              className="lindo-interactive flex h-6 w-6 shrink-0 items-center justify-center rounded-full cursor-pointer"
              style={{ color: "var(--ink-tertiary)" }}
            >
              <LinDoIcons.Close size={13} />
            </button>
          </div>,
            document.body
          );
        })()}

      {/* 全局通知 Toast */}
      {globalNotice && (
        <div
          className="pointer-events-none fixed bottom-7 left-1/2 z-50 -translate-x-1/2 rounded-full px-4 py-1.5 text-[12.8px] font-medium shadow-xl"
          style={{
            backgroundColor: "var(--subtle-surface)",
            border: "0.5px solid var(--hairline)",
            color: "var(--ink-primary)",
          }}
        >
          {globalNotice}
        </div>
      )}
    </>
  );
});
ReadingSyncVerifyPill.displayName = "ReadingSyncVerifyPill";
