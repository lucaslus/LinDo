// @contract
// Owned state:    none (welcome / guest / login entry screen)
// Inputs/Events:  WelcomeLoginScreen props
// Forbidden:      bypassing Rust session auth state machine
// Log tag:        [desktop.screens.welcome]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/loginUnification.test.ts

import React from "react";
import { GuestWelcome } from "../components/FeatureControls";
import {
LinDoIcons
} from "../components/LinDoIcons";
import { BrandMarkIcon, MascotIllustration } from "../components/MascotIllustration";
import { handleTitlebarMouseDown } from "../lib/bootstrap";


export const WelcomeLoginScreen: React.FC<{
  isDark: boolean;
  isMacos?: boolean;
  showHeader?: boolean;
  statusMessage?: string | null;
  hasSavedAccounts?: boolean;
  onPrimaryWebLogin: () => void;
  onBrowserOneClickAuth: () => void;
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
  onPrimaryWebLogin,
  onBrowserOneClickAuth,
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

