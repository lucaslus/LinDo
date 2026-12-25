import React, { useCallback, useEffect, useLayoutEffect, useRef, useState } from "react";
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

export interface LindoAnchorPoint {
  readonly x: number;
  readonly y: number;
}

export interface LindoPopoverMenuProps {
  trigger?: (props: {
    ref: React.RefObject<HTMLButtonElement | null>;
    onClick: () => void;
    "aria-expanded": boolean;
    "aria-haspopup": "menu";
  }) => React.ReactNode;
  items: readonly LindoMenuItem[];
  /** Optional controlled open state (e.g. for right-click context menus anchored at `anchorPoint`). */
  open?: boolean;
  onOpenChange?: (nextOpen: boolean) => void;
  /** Optional explicit viewport coordinates (e.g. right-click `clientX` / `clientY`). */
  anchorPoint?: LindoAnchorPoint | null;
  align?: "start" | "end";
  minWidth?: number;
  testId?: string;
}

const VIEWPORT_MARGIN = 8;
const ANCHOR_GAP = 6;

/** Portal-anchored lightweight popover menu (sm 10px radius) with auto-flip, scroll/resize tracking, anchorPoint, and LIFO Escape stack. */
export function LindoPopoverMenu({
  trigger,
  items,
  open: controlledOpen,
  onOpenChange,
  anchorPoint,
  align = "start",
  minWidth = 176,
  testId,
}: LindoPopoverMenuProps): React.ReactElement {
  const [innerOpen, setInnerOpen] = useState(false);
  const isControlled = controlledOpen !== undefined;
  const open = isControlled ? controlledOpen : innerOpen;
  const triggerRef = useRef<HTMLButtonElement | null>(null);
  const menuRef = useRef<HTMLDivElement | null>(null);
  const focusRestoreRafRef = useRef<number | null>(null);
  const onOpenChangeRef = useRef(onOpenChange);
  onOpenChangeRef.current = onOpenChange;
  const anchorX = anchorPoint ? anchorPoint.x : null;
  const anchorY = anchorPoint ? anchorPoint.y : null;
  const [pos, setPos] = useState<{ top: number; left: number; placement: "bottom" | "top" }>({
    top: 0,
    left: 0,
    placement: "bottom",
  });

  const setOpenState = useCallback(
    (next: boolean) => {
      if (!isControlled) setInnerOpen(next);
      onOpenChangeRef.current?.(next);
    },
    [isControlled]
  );

  const cancelFocusRestoreRaf = useCallback(() => {
    if (focusRestoreRafRef.current !== null && typeof cancelAnimationFrame === "function") {
      cancelAnimationFrame(focusRestoreRafRef.current);
      focusRestoreRafRef.current = null;
    }
  }, []);

  useEffect(() => {
    if (open) cancelFocusRestoreRaf();
  }, [open, cancelFocusRestoreRaf]);

  useEffect(() => {
    return () => {
      cancelFocusRestoreRaf();
    };
  }, [cancelFocusRestoreRaf]);

  const closeMenu = useCallback(
    (restoreFocus: boolean) => {
      cancelFocusRestoreRaf();
      setOpenState(false);
      if (restoreFocus && triggerRef.current) {
        focusRestoreRafRef.current = requestAnimationFrame(() => {
          focusRestoreRafRef.current = null;
          triggerRef.current?.focus({ preventScroll: true });
        });
      }
    },
    [cancelFocusRestoreRaf, setOpenState]
  );

  const computePosition = useCallback(() => {
    if (typeof window === "undefined") return;
    const vw = window.innerWidth;
    const vh = window.innerHeight;
    const menuRect = menuRef.current?.getBoundingClientRect();
    const measuredW = menuRect && menuRect.width > 0 ? menuRect.width : minWidth;
    const measuredH = menuRect && menuRect.height > 0 ? menuRect.height : Math.max(80, items.length * 38 + 12);

    let anchorTop: number;
    let anchorBottom: number;
    let anchorLeft: number;
    let anchorRight: number;

    if (anchorX !== null && anchorY !== null) {
      anchorTop = anchorY;
      anchorBottom = anchorY;
      anchorLeft = anchorX;
      anchorRight = anchorX;
    } else {
      const rect = triggerRef.current?.getBoundingClientRect();
      if (!rect) return;
      anchorTop = rect.top;
      anchorBottom = rect.bottom;
      anchorLeft = rect.left;
      anchorRight = rect.right;
    }

    const gap = anchorX !== null && anchorY !== null ? 2 : ANCHOR_GAP;
    const spaceBelow = vh - anchorBottom - gap - VIEWPORT_MARGIN;
    const spaceAbove = anchorTop - gap - VIEWPORT_MARGIN;
    const shouldFlipTop = spaceBelow < measuredH && spaceAbove > spaceBelow;

    const rawTop = shouldFlipTop ? anchorTop - gap - measuredH : anchorBottom + gap;
    const clampedTop = Math.max(VIEWPORT_MARGIN, Math.min(vh - measuredH - VIEWPORT_MARGIN, rawTop));

    const rawLeft = align === "end" ? anchorRight - measuredW : anchorLeft;
    const clampedLeft = Math.max(VIEWPORT_MARGIN, Math.min(vw - measuredW - VIEWPORT_MARGIN, rawLeft));

    setPos({
      top: Math.round(clampedTop),
      left: Math.round(clampedLeft),
      placement: shouldFlipTop ? "top" : "bottom",
    });
  }, [anchorX, anchorY, align, minWidth, items.length]);

  useOverlayBehavior({
    open,
    onClose: () => closeMenu(true),
    containerRef: menuRef,
    trapFocus: false,
    lockScroll: false,
  });

  // Initial focus only runs on open transition — never steals focus back on parent re-renders or anchor moves.
  useEffect(() => {
    if (!open) return;
    const raf = requestAnimationFrame(() => {
      const first = menuRef.current?.querySelector<HTMLButtonElement>('[role="menuitem"]:not([disabled])');
      first?.focus({ preventScroll: true });
    });
    return () => cancelAnimationFrame(raf);
  }, [open]);

  useLayoutEffect(() => {
    if (!open) return;
    computePosition();
  }, [open, computePosition]);

  useEffect(() => {
    if (!open) return;
    computePosition();

    const onDown = (e: MouseEvent) => {
      const t = e.target as Node;
      if (triggerRef.current?.contains(t) || menuRef.current?.contains(t)) return;
      closeMenu(false);
    };
    const onReposition = () => computePosition();

    document.addEventListener("mousedown", onDown);
    window.addEventListener("resize", onReposition);
    window.addEventListener("scroll", onReposition, true);
    const raf = requestAnimationFrame(computePosition);
    return () => {
      cancelAnimationFrame(raf);
      document.removeEventListener("mousedown", onDown);
      window.removeEventListener("resize", onReposition);
      window.removeEventListener("scroll", onReposition, true);
    };
  }, [open, computePosition, closeMenu]);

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
      {trigger?.({
        ref: triggerRef,
        onClick: () => setOpenState(!open),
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
            data-lindo-placement={pos.placement}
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
