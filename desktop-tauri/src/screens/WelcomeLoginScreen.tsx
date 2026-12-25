// @contract
// Owned state:    none (welcome / guest / login entry screen)
// Inputs/Events:  WelcomeLoginScreen props
// Forbidden:      bypassing Rust session auth state machine
// Log tag:        [desktop.screens.welcome]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/loginUnification.test.ts

import { listen } from "@tauri-apps/api/event";
import React, { useEffect, useState } from "react";
import { GuestWelcome } from "../components/FeatureControls";
import {
LinDoIcons
} from "../components/LinDoIcons";
import { BrandMarkIcon, MascotIllustration } from "../components/MascotIllustration";
import { getEchStatus, handleTitlebarMouseDown } from "../lib/bootstrap";
import type { EchDesktopSnapshot, UserPreferences } from "../lib/types";

/**
 * LD-187: Warn before external browser OAuth when the app is pinned to `ech_force_direct`
 * while a proxy or VPN is active on the host (dual-egress split causes immediate `_t=expire`).
 * Follows lindo-ui `StatusBanner` neutral amber spec (no red destructive styling, zero jargon).
 */
export const DualEgressOAuthBanner: React.FC<{
  echRoutingMode?: UserPreferences["echRoutingMode"];
  onSwitchToSmartAutoAndContinue?: () => void;
}> = ({ echRoutingMode, onSwitchToSmartAutoAndContinue }) => {
  const [proxyOrVpnActive, setProxyOrVpnActive] = useState(false);
  const isForceDirect = echRoutingMode !== "smart_auto" && echRoutingMode !== "system_default";

  useEffect(() => {
    if (!isForceDirect || !onSwitchToSmartAutoAndContinue) {
      setProxyOrVpnActive(false);
      return;
    }
    let active = true;
    const unlisten = listen<EchDesktopSnapshot>("lindo://ech-updated", ({ payload }) => {
      if (active) setProxyOrVpnActive(Boolean(payload?.proxyOrVpnActive));
    }).catch(() => undefined);
    void getEchStatus()
      .then((snap) => {
        if (active) setProxyOrVpnActive(Boolean(snap?.proxyOrVpnActive));
      })
      .catch(() => {});
    return () => {
      active = false;
      void unlisten.then((fn) => fn?.());
    };
  }, [isForceDirect, onSwitchToSmartAutoAndContinue]);

  if (!isForceDirect || !proxyOrVpnActive || !onSwitchToSmartAutoAndContinue) {
    return null;
  }

  return (
    <div
      data-testid="dual-egress-oauth-warning"
      role="status"
      className="flex flex-col gap-2 rounded-[10px] px-3 py-2.5 text-left"
      style={{
        backgroundColor: "color-mix(in srgb, var(--subtle-surface) 88%, #F59E0B 12%)",
        border: "0.5px solid color-mix(in srgb, #F59E0B 45%, var(--hairline))",
      }}
    >
      <div className="flex items-start gap-2 text-[12px] leading-relaxed" style={{ color: "var(--ink-primary)" }}>
        <LinDoIcons.AlertTriangle size={14} className="mt-0.5 shrink-0" style={{ color: "#D97706" }} />
        <span className="min-w-0 flex-1">
          检测到当前开启了代理或 VPN。使用「系统浏览器授权」时，系统浏览器与内置直连出口不同，可能导致登录状态很快失效。
        </span>
      </div>
      <div className="flex justify-end">
        <button
          type="button"
          onClick={onSwitchToSmartAutoAndContinue}
          className="lindo-interactive inline-flex items-center gap-1 rounded-[6px] px-2.5 py-1 text-[12px] font-semibold cursor-pointer"
          style={{
            backgroundColor: "color-mix(in srgb, #F59E0B 18%, var(--subtle-surface))",
            color: "var(--ink-primary)",
            border: "0.5px solid color-mix(in srgb, #F59E0B 40%, var(--hairline))",
          }}
        >
          <span>切至代理优先并继续</span>
          <LinDoIcons.ArrowRight size={12} />
        </button>
      </div>
    </div>
  );
};

export const WelcomeLoginScreen: React.FC<{
  isDark: boolean;
  isMacos?: boolean;
  showHeader?: boolean;
  statusMessage?: string | null;
  hasSavedAccounts?: boolean;
  echRoutingMode?: UserPreferences["echRoutingMode"];
  onPrimaryWebLogin: () => void;
  onBrowserOneClickAuth: () => void;
  onSwitchToSmartAutoAndBrowserAuth?: () => void;
  onOpenQrLogin?: () => void;
  onOpenSavedAccounts?: () => void;
  onGuestBrowse?: (saved: boolean) => void;
  networkSettings?: React.ReactNode;
  onToggleDark?: () => void;
}> = ({
  isDark,
  isMacos = false,
  showHeader = true,
  statusMessage,
  hasSavedAccounts = false,
  echRoutingMode,
  onPrimaryWebLogin,
  onBrowserOneClickAuth,
  onSwitchToSmartAutoAndBrowserAuth,
  onOpenQrLogin,
  onOpenSavedAccounts,
  onGuestBrowse,
  networkSettings,
  onToggleDark,
}) => {
  const isWaitingBrowserCallback = Boolean(
    statusMessage && statusMessage.includes("浏览器")
  );
  return (
    <div
      className="flex h-full w-full flex-col items-center justify-between select-none"
      style={{ backgroundColor: "var(--canvas)", color: "var(--ink-primary)" }}
    >
      {showHeader && (
        <header
          onMouseDown={handleTitlebarMouseDown}
          className={`flex h-12 w-full items-center justify-between ${
            isMacos ? "pl-[80px]" : "pl-5"
          }`}
          style={{ paddingRight: "calc(16px + var(--win-caption-width))" }}
        >
          <div className="flex items-center gap-2">
            <BrandMarkIcon sizePx={28} alt="Lindo" />
            <span className="text-[19px] font-extrabold tracking-tight">
              <span>Lin</span>
              <span style={{ color: "var(--logo-do)" }}>do</span>
            </span>
            <span className="ml-1 text-[11.5px]" style={{ color: "var(--ink-tertiary)" }}>
              真诚 · 友善 · 团结 · 专业
            </span>
          </div>
          {onToggleDark && (
            <button
              type="button"
              onClick={onToggleDark}
              title={isDark ? "切换至浅色模式" : "切换至深色模式"}
              className="lindo-no-drag lindo-interactive flex h-9 w-9 items-center justify-center rounded-full"
              style={{ color: "var(--ink-secondary)" }}
            >
              {isDark ? <LinDoIcons.Sun size={19} /> : <LinDoIcons.Moon size={19} />}
            </button>
          )}
        </header>
      )}

      <div className="flex w-full max-w-[440px] flex-1 flex-col justify-between px-6 py-5">
        <div className="flex flex-1 flex-col items-center justify-center py-4 text-center">
          <MascotIllustration pose="greeting" sizePx={144} alt="零度娘向你挥手" />
          <h1
            className="mt-4 text-[24px] font-semibold tracking-tight"
            style={{ color: "var(--ink-primary)" }}
          >
            登录 Lindo
          </h1>
          {statusMessage && (
            <p className="mt-3 text-[13px] leading-5" style={{ color: "var(--ink-secondary)" }}>
              {statusMessage}
            </p>
          )}
        </div>

        <div className="w-full space-y-2.5">
          <button
            type="button"
            onClick={onPrimaryWebLogin}
            className="flex min-h-[52px] w-full items-center justify-center gap-2.5 rounded-2xl px-5 py-3.5 text-[15px] font-bold transition-opacity hover:opacity-92 cursor-pointer"
            style={{
              backgroundColor: "var(--publish-btn-bg)",
              color: "var(--publish-btn-fg)",
            }}
          >
            <span>使用 Linuxdo 登录</span>
            <LinDoIcons.ArrowRight size={18} />
          </button>

          <DualEgressOAuthBanner
            echRoutingMode={echRoutingMode}
            onSwitchToSmartAutoAndContinue={onSwitchToSmartAutoAndBrowserAuth}
          />

          <button
            type="button"
            onClick={onBrowserOneClickAuth}
            className="lindo-interactive flex min-h-[50px] w-full items-center justify-center gap-2 rounded-2xl px-5 py-3 text-[14.5px] font-medium"
            style={{
              border: "0.5px solid var(--hairline)",
              color: "var(--ink-primary)",
            }}
          >
            <LinDoIcons.Globe size={17} style={{ color: "var(--ink-secondary)" }} />
            <span>
              {isWaitingBrowserCallback
                ? "重新打开浏览器授权"
                : "系统浏览器授权"}
            </span>
          </button>

          {onOpenQrLogin && (
            <button
              type="button"
              onClick={onOpenQrLogin}
              className="lindo-interactive flex min-h-[46px] w-full items-center justify-center gap-2 rounded-2xl px-5 py-2.5 text-[14px] font-medium"
              style={{
                border: "0.5px solid var(--hairline)",
                color: "var(--ink-primary)",
              }}
            >
              <LinDoIcons.QrCode size={16} style={{ color: "var(--ink-secondary)" }} />
              <span>二维码 / 口令登录</span>
            </button>
          )}

          {hasSavedAccounts && onOpenSavedAccounts && (
            <button
              type="button"
              onClick={onOpenSavedAccounts}
              className="lindo-interactive flex min-h-[42px] w-full items-center justify-center rounded-xl text-[14px] font-medium"
              style={{ color: "var(--ink-secondary)" }}
            >
              切换账号
            </button>
          )}

          {onGuestBrowse && <GuestWelcome browse={onGuestBrowse} />}
          {networkSettings}

          {showHeader && (
            <div
              className="pt-2 text-center text-[10.5px] tracking-wider"
              style={{ color: "var(--ink-tertiary)" }}
            >
              LINUX DO 第三方客户端
            </div>
          )}
        </div>
      </div>
    </div>
  );
};

