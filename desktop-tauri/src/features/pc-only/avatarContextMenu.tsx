// @contract
// Owned state:    PC-only right-click avatar context menu position & target user
// Inputs/Events:  openAvatarContextMenu, AvatarContextMenuProvider
// Forbidden:      mounting non-portaled fixed popovers inside split panes; leaking to mobile
// Log tag:        [desktop.pc_only.avatar_menu]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/base64AndUxEnhancements.test.ts

import React, { useCallback, useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { LinDoIcons } from "../../components/LinDoIcons";
import { copyTextSafely } from "../../lib/clipboard";

export interface AvatarContextMenuTarget {
  username: string;
  displayName?: string | null;
  x: number;
  y: number;
}

type OpenMenuListener = (target: AvatarContextMenuTarget) => void;

let activeMenuListener: OpenMenuListener | null = null;

export function openAvatarContextMenu(
  e: React.MouseEvent,
  meta: { username: string; displayName?: string | null }
): boolean {
  const cleanUsername = (meta.username || "").trim().replace(/^@+/, "").trim();
  if (!cleanUsername || !activeMenuListener) return false;
  e.preventDefault();
  e.stopPropagation();
  activeMenuListener({
    username: cleanUsername,
    displayName: meta.displayName?.trim() || null,
    x: e.clientX,
    y: e.clientY,
  });
  return true;
}

export const AvatarContextMenuProvider: React.FC<{
  onNotify?: (message: string) => void;
  children?: React.ReactNode;
}> = ({ onNotify, children }) => {
  const [menu, setMenu] = useState<AvatarContextMenuTarget | null>(null);
  const [fallbackToast, setFallbackToast] = useState<string | null>(null);
  const menuRef = useRef<HTMLDivElement | null>(null);
  const toastTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(() => {
    activeMenuListener = (target) => setMenu(target);
    return () => {
      activeMenuListener = null;
      if (toastTimerRef.current) clearTimeout(toastTimerRef.current);
    };
  }, []);

  useEffect(() => {
    if (!menu) return;
    const handlePointerDown = (ev: MouseEvent) => {
      if (menuRef.current && menuRef.current.contains(ev.target as Node)) return;
      setMenu(null);
    };
    const handleKeyDown = (ev: KeyboardEvent) => {
      if (ev.key === "Escape") setMenu(null);
    };
    const handleDismiss = () => setMenu(null);
    window.addEventListener("mousedown", handlePointerDown, true);
    window.addEventListener("keydown", handleKeyDown, true);
    window.addEventListener("scroll", handleDismiss, true);
    window.addEventListener("blur", handleDismiss);
    return () => {
      window.removeEventListener("mousedown", handlePointerDown, true);
      window.removeEventListener("keydown", handleKeyDown, true);
      window.removeEventListener("scroll", handleDismiss, true);
      window.removeEventListener("blur", handleDismiss);
    };
  }, [menu]);

  const notifyCopied = useCallback(
    (msg: string) => {
      if (onNotify) {
        onNotify(msg);
        return;
      }
      setFallbackToast(msg);
      if (toastTimerRef.current) clearTimeout(toastTimerRef.current);
      toastTimerRef.current = setTimeout(() => {
        setFallbackToast(null);
        toastTimerRef.current = null;
      }, 2000);
    },
    [onNotify]
  );

  const handleCopy = useCallback(
    async (text: string, label: string) => {
      setMenu(null);
      const ok = await copyTextSafely(text);
      if (ok) {
        notifyCopied(label);
      }
    },
    [notifyCopied]
  );

  const cleanDisplayName =
    menu?.displayName && menu.displayName.toLowerCase() !== menu.username.toLowerCase()
      ? menu.displayName
      : null;

  const vw = typeof window !== "undefined" ? window.innerWidth : 1280;
  const vh = typeof window !== "undefined" ? window.innerHeight : 800;
  const estWidth = 216;
  const estHeight = cleanDisplayName ? 116 : 82;
  const left = menu ? Math.max(8, Math.min(menu.x, vw - estWidth - 8)) : 0;
  const top = menu ? Math.max(8, Math.min(menu.y, vh - estHeight - 8)) : 0;

  return (
    <>
      {children}
      {typeof document !== "undefined" &&
        menu &&
        createPortal(
          <div
            ref={menuRef}
            role="menu"
            aria-label={`@${menu.username} 快捷操作`}
            data-testid="pc-avatar-context-menu"
            onContextMenu={(e) => {
              e.preventDefault();
              e.stopPropagation();
            }}
            className="fixed z-[120] min-w-[196px] max-w-[260px] rounded-xl p-1 shadow-2xl select-none"
            style={{
              left,
              top,
              backgroundColor: "var(--card-surface)",
              border: "0.5px solid var(--hairline)",
            }}
          >
            <button
              type="button"
              role="menuitem"
              onClick={() => void handleCopy(menu.username, `已复制用户 ID：${menu.username}`)}
              className="lindo-interactive flex w-full min-w-0 items-center gap-2 overflow-hidden rounded-lg px-2.5 py-1.5 text-left text-[12.5px] cursor-pointer"
              style={{ color: "var(--ink-primary)" }}
            >
              <LinDoIcons.Copy size={13.5} className="shrink-0" style={{ color: "var(--ink-secondary)" }} />
              <span className="truncate">复制用户 ID ({menu.username})</span>
            </button>
            <button
              type="button"
              role="menuitem"
              onClick={() => void handleCopy(`@${menu.username}`, `已复制 @${menu.username}`)}
              className="lindo-interactive flex w-full min-w-0 items-center gap-2 overflow-hidden rounded-lg px-2.5 py-1.5 text-left text-[12.5px] cursor-pointer"
              style={{ color: "var(--ink-primary)" }}
            >
              <LinDoIcons.User size={13.5} className="shrink-0" style={{ color: "var(--ink-secondary)" }} />
              <span className="truncate">复制 @提及 (@{menu.username})</span>
            </button>
            {cleanDisplayName && (
              <button
                type="button"
                role="menuitem"
                onClick={() => void handleCopy(cleanDisplayName, `已复制名称：${cleanDisplayName}`)}
                className="lindo-interactive flex w-full min-w-0 items-center gap-2 overflow-hidden rounded-lg px-2.5 py-1.5 text-left text-[12.5px] cursor-pointer"
                style={{ color: "var(--ink-primary)" }}
              >
                <LinDoIcons.Edit size={13.5} className="shrink-0" style={{ color: "var(--ink-secondary)" }} />
                <span className="truncate">复制名称 ({cleanDisplayName})</span>
              </button>
            )}
          </div>,
          document.body
        )}
      {typeof document !== "undefined" &&
        fallbackToast &&
        createPortal(
          <div
            role="status"
            className="pointer-events-none fixed bottom-6 left-1/2 z-[130] -translate-x-1/2 rounded-full px-3.5 py-1.5 text-[12.5px] font-medium shadow-xl whitespace-nowrap w-max"
            style={{
              backgroundColor: "var(--elevated-card-surface, var(--card-surface))",
              border: "0.5px solid var(--hairline)",
              color: "var(--ink-primary)",
            }}
          >
            {fallbackToast}
          </div>,
          document.body
        )}
    </>
  );
};
