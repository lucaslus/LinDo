import React, { useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { LindoDivider } from "../foundations/LindoDivider";
import { LindoIcon } from "../foundations/LindoIcon";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { LindoKbd } from "../primitives/LindoFeedbackPrimitives";
import type { LindoIconName } from "../tokens/icons";
import { CheckIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";
import { useOverlayBehavior } from "./useOverlayBehavior";

export interface LindoMenuItem {
  readonly id: string;
  readonly label: string;
  readonly description?: string;
  readonly icon?: LindoIconName;
  readonly shortcut?: string;
  readonly badge?: React.ReactNode;
  readonly checked?: boolean;
  readonly destructive?: boolean;
  readonly disabled?: boolean;
  readonly dividerBefore?: boolean;
  readonly onSelect: () => void;
}

export interface LindoPopoverMenuProps {
  trigger: (props: {
    ref: React.RefObject<HTMLButtonElement | null>;
    onClick: () => void;
    "aria-expanded": boolean;
    "aria-haspopup": "menu";
  }) => React.ReactNode;
  items: readonly LindoMenuItem[];
  align?: "start" | "end";
  minWidth?: number;
  testId?: string;
}

/** Portal-anchored lightweight popover menu (sm 10px radius) participating in the shared LIFO Escape stack. */
export function LindoPopoverMenu({
  trigger,
  items,
  align = "start",
  minWidth = 176,
  testId,
}: LindoPopoverMenuProps): React.ReactElement {
  const [open, setOpen] = useState(false);
  const triggerRef = useRef<HTMLButtonElement | null>(null);
  const menuRef = useRef<HTMLDivElement | null>(null);
  const [pos, setPos] = useState({ top: 0, left: 0 });

  const closeMenu = (restoreFocus: boolean) => {
    setOpen(false);
    if (restoreFocus) {
      requestAnimationFrame(() => triggerRef.current?.focus({ preventScroll: true }));
    }
  };

  useOverlayBehavior({
    open,
    onClose: () => closeMenu(true),
    containerRef: menuRef,
    trapFocus: false,
    lockScroll: false,
  });

  useEffect(() => {
    if (!open) return;
    const rect = triggerRef.current?.getBoundingClientRect();
    if (rect) {
      const left = align === "end" ? rect.right - minWidth : rect.left;
      setPos({
        top: Math.min(window.innerHeight - 200, rect.bottom + 6),
        left: Math.max(8, Math.min(window.innerWidth - minWidth - 8, left)),
      });
    }
    const onDown = (e: MouseEvent) => {
      const t = e.target as Node;
      if (triggerRef.current?.contains(t) || menuRef.current?.contains(t)) return;
      closeMenu(false);
    };
    document.addEventListener("mousedown", onDown);
    const raf = requestAnimationFrame(() => {
      const first = menuRef.current?.querySelector<HTMLButtonElement>('[role="menuitem"]:not([disabled])');
      first?.focus({ preventScroll: true });
    });
    return () => {
      cancelAnimationFrame(raf);
      document.removeEventListener("mousedown", onDown);
    };
  }, [open, align, minWidth]);

  const handleMenuKeyDown = (e: React.KeyboardEvent<HTMLDivElement>) => {
    const nodes = Array.from(
      menuRef.current?.querySelectorAll<HTMLButtonElement>('[role="menuitem"]:not([disabled])') ?? []
    );
    if (nodes.length === 0) return;
    const currentIndex = nodes.findIndex((el) => el === document.activeElement);
    if (e.key === "ArrowDown") {
      e.preventDefault();
      const next = currentIndex < 0 ? 0 : (currentIndex + 1) % nodes.length;
      nodes[next]?.focus();
    } else if (e.key === "ArrowUp") {
      e.preventDefault();
      const prev = currentIndex < 0 ? nodes.length - 1 : (currentIndex - 1 + nodes.length) % nodes.length;
      nodes[prev]?.focus();
    } else if (e.key === "Home") {
      e.preventDefault();
      nodes[0]?.focus();
    } else if (e.key === "End") {
      e.preventDefault();
      nodes[nodes.length - 1]?.focus();
    }
  };

  return (
    <>
      {trigger({
        ref: triggerRef,
        onClick: () => setOpen((v) => !v),
        "aria-expanded": open,
        "aria-haspopup": "menu",
      })}

      {open &&
        typeof document !== "undefined" &&
        createPortal(
          <div
            ref={menuRef}
            role="menu"
            data-testid={testId}
            onKeyDown={handleMenuKeyDown}
            className="fixed py-1"
            style={{
              top: `${pos.top}px`,
              left: `${pos.left}px`,
              minWidth: `${minWidth}px`,
              zIndex: "var(--lindo-z-popover)",
              backgroundColor: "var(--lindo-elevated-surface)",
              border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
              borderRadius: "var(--lindo-radius-sm)",
              boxShadow: "var(--lindo-shadow-popover)",
            }}
          >
            {items.map((item) => {
              const hasDesc = Boolean(item.description);
              return (
                <React.Fragment key={item.id}>
                  {item.dividerBefore && <LindoDivider soft className="my-1" />}
                  <button
                    type="button"
                    role="menuitem"
                    disabled={item.disabled}
                    onClick={() => {
                      if (item.disabled) return;
                      closeMenu(true);
                      item.onSelect();
                    }}
                    className={cn(
                      "flex justify-between gap-3 w-full px-3 py-1.5 text-left border-0 bg-transparent lindo-interactive lindo-focus-ring lindo-touch-target",
                      hasDesc ? "items-start" : "items-center",
                      item.disabled ? "opacity-45 cursor-default" : "cursor-pointer"
                    )}
                    style={{
                      minHeight: "36px",
                      color: item.destructive
                        ? "var(--lindo-danger)"
                        : item.checked
                          ? "var(--lindo-accent)"
                          : "var(--lindo-ink-primary)",
                    }}
                  >
                    <span className={cn("inline-flex gap-2 min-w-0", hasDesc ? "items-start" : "items-center")}>
                      {item.icon && (
                        <LindoIcon
                          name={item.icon}
                          size={15}
                          className={cn("shrink-0", hasDesc && "mt-0.5")}
                        />
                      )}
                      <span className="flex flex-col min-w-0">
                        <span className="lindo-text-sub truncate">{item.label}</span>
                        {hasDesc && (
                          <span className="lindo-text-caption truncate" style={{ color: "var(--lindo-ink-tertiary)" }}>
                            {item.description}
                          </span>
                        )}
                      </span>
                    </span>
                    <span className="inline-flex items-center gap-1.5 shrink-0">
                      {item.badge}
                      {item.shortcut && <LindoKbd>{item.shortcut}</LindoKbd>}
                      {item.checked && <LindoIconSvg spec={CheckIcon} size={14} />}
                    </span>
                  </button>
                </React.Fragment>
              );
            })}
          </div>,
          document.body
        )}
    </>
  );
}

export interface LindoTooltipProps {
  content: string;
  shortcut?: string;
  children: React.ReactElement;
}

export function LindoTooltip({ content, shortcut, children }: LindoTooltipProps): React.ReactElement {
  const [visible, setVisible] = useState(false);
  const hostRef = useRef<HTMLSpanElement | null>(null);
  const [pos, setPos] = useState({ top: 0, left: 0 });

  const show = () => {
    const rect = hostRef.current?.getBoundingClientRect();
    if (rect) {
      setPos({ top: rect.top - 8, left: rect.left + rect.width / 2 });
    }
    setVisible(true);
  };

  return (
    <span
      ref={hostRef}
      className="inline-flex"
      onMouseEnter={show}
      onMouseLeave={() => setVisible(false)}
      onFocus={show}
      onBlur={() => setVisible(false)}
    >
      {children}
      {visible &&
        typeof document !== "undefined" &&
        createPortal(
          <span
            role="tooltip"
            className="fixed inline-flex items-center gap-1.5 px-2 py-1 lindo-text-caption whitespace-nowrap pointer-events-none"
            style={{
              top: `${pos.top}px`,
              left: `${pos.left}px`,
              transform: "translate(-50%, -100%)",
              zIndex: "var(--lindo-z-popover)",
              backgroundColor: "var(--lindo-elevated-surface)",
              color: "var(--lindo-ink-primary)",
              border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
              borderRadius: "var(--lindo-radius-xs)",
              boxShadow: "var(--lindo-shadow-popover)",
            }}
          >
            <span>{content}</span>
            {shortcut && <LindoKbd>{shortcut}</LindoKbd>}
          </span>,
          document.body
        )}
    </span>
  );
}
