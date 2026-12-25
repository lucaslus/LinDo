import React, { useCallback, useEffect, useId, useRef, useState } from "react";
import { LindoIcon } from "../foundations/LindoIcon";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import type { LindoIconName } from "../tokens/icons";
import { ChevronLeftIcon, ChevronRightIcon, CloseIcon } from "../tokens/iconSpecs";
import { cn, isImeComposing } from "../utils/cn";

export interface LindoOpenTabItem {
  readonly id: string;
  readonly title: string;
  readonly subtitle?: string;
  readonly icon?: LindoIconName;
  readonly unread?: boolean;
  readonly pinned?: boolean;
  /** Defaults to `!pinned`. */
  readonly closable?: boolean;
}

export interface LindoOpenTabsBarProps {
  items: readonly LindoOpenTabItem[];
  activeId: string;
  onSelect: (id: string) => void;
  onClose?: (id: string) => void;
  onCloseAll?: () => void;
  closeAllLabel?: string;
  /** `Cmd/Ctrl+W` closes active closable tab when focus is outside editable inputs and open dialogs (default `true`). */
  enableShortcutClose?: boolean;
  /** Attaches `data-tauri-drag-region=""` on trailing spacer for desktop titlebar integration (default `false`). */
  draggableRegion?: boolean;
  trailing?: React.ReactNode;
  ariaLabel?: string;
  testId?: string;
  className?: string;
}

function isEditableElement(el: EventTarget | null): boolean {
  if (!(el instanceof HTMLElement)) return false;
  if (el.isContentEditable) return true;
  return Boolean(
    el.closest(
      'input, textarea, select, [contenteditable="true"], [contenteditable=""], [role="textbox"]'
    )
  );
}

function hasOpenModalDialog(): boolean {
  if (typeof document === "undefined") return false;
  return document.querySelector('dialog[open], [aria-modal="true"]') !== null;
}

/**
 * Multi-tab document/topic pill strip (`LD-OPEN-TABS`):
 * - Matches real Lindo `OpenTopicBar.tsx`: `radius.pill` tabs (`0px` lightweight), active `55%` accent border
 *   & soft accent wash (zero bottom underline!), right-grouped overflow arrows, hairline pill Close All,
 *   and `.lindo-no-scrollbar`
 * - Strict sibling select & close buttons (ZERO nested `<button>`, ZERO `<div>`-in-`<button>`)
 * - Keyboard ArrowLeft/Right/Home/End navigation + guarded `Cmd/Ctrl+W` active tab close
 */
export function LindoOpenTabsBar({
  items,
  activeId,
  onSelect,
  onClose,
  onCloseAll,
  closeAllLabel = "全部关闭",
  enableShortcutClose = true,
  draggableRegion = false,
  trailing,
  ariaLabel = "已打开标签页",
  testId,
  className,
}: LindoOpenTabsBarProps): React.ReactElement {
  const { density, reduceMotion } = useLindoTheme();
  const baseId = useId();
  const scrollerRef = useRef<HTMLDivElement | null>(null);
  const tabButtonRefs = useRef<Record<string, HTMLButtonElement | null>>({});
  const [canScrollLeft, setCanScrollLeft] = useState(false);
  const [canScrollRight, setCanScrollRight] = useState(false);

  const stateRef = useRef({ items, activeId, onClose });
  stateRef.current = { items, activeId, onClose };

  const updateScrollEdges = useCallback(() => {
    const el = scrollerRef.current;
    if (!el) return;
    const maxScroll = el.scrollWidth - el.clientWidth;
    setCanScrollLeft(el.scrollLeft > 2);
    setCanScrollRight(maxScroll - el.scrollLeft > 2);
  }, []);

  useEffect(() => {
    updateScrollEdges();
    const el = scrollerRef.current;
    if (!el || typeof window === "undefined") return;

    const onScroll = () => updateScrollEdges();
    el.addEventListener("scroll", onScroll, { passive: true });
    window.addEventListener("resize", updateScrollEdges);

    let ro: ResizeObserver | undefined;
    if (typeof ResizeObserver !== "undefined") {
      ro = new ResizeObserver(() => updateScrollEdges());
      ro.observe(el);
    }

    return () => {
      el.removeEventListener("scroll", onScroll);
      window.removeEventListener("resize", updateScrollEdges);
      ro?.disconnect();
    };
  }, [items.length, updateScrollEdges]);

  useEffect(() => {
    if (!enableShortcutClose || typeof window === "undefined") return;

    const onKeyDown = (e: KeyboardEvent) => {
      if (isImeComposing(e)) return;
      if (!(e.metaKey || e.ctrlKey) || e.altKey || e.shiftKey) return;
      if (e.key.toLowerCase() !== "w") return;
      if (isEditableElement(e.target) || isEditableElement(document.activeElement)) return;
      if (hasOpenModalDialog()) return;

      const { items: curItems, activeId: curActiveId, onClose: curOnClose } = stateRef.current;
      if (!curOnClose) return;
      const activeItem = curItems.find((item) => item.id === curActiveId);
      if (!activeItem) return;
      const isClosable = activeItem.closable ?? !activeItem.pinned;
      if (!isClosable) return;

      e.preventDefault();
      curOnClose(activeItem.id);
    };

    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [enableShortcutClose]);

  const scrollByDelta = (delta: number) => {
    const el = scrollerRef.current;
    if (!el) return;
    if (typeof el.scrollBy === "function") {
      el.scrollBy({ left: delta, behavior: reduceMotion ? "auto" : "smooth" });
    } else {
      el.scrollLeft += delta;
    }
    updateScrollEdges();
  };

  const handleTabKeyDown = (e: React.KeyboardEvent<HTMLButtonElement>, idx: number) => {
    if (items.length === 0) return;
    let nextIdx: number | null = null;
    if (e.key === "ArrowRight") nextIdx = (idx + 1) % items.length;
    else if (e.key === "ArrowLeft") nextIdx = (idx - 1 + items.length) % items.length;
    else if (e.key === "Home") nextIdx = 0;
    else if (e.key === "End") nextIdx = items.length - 1;

    if (nextIdx !== null) {
      e.preventDefault();
      const target = items[nextIdx];
      if (target) {
        onSelect(target.id);
        tabButtonRefs.current[target.id]?.focus();
      }
    }
  };

  const hasClosable = items.some((item) => item.closable ?? !item.pinned);
  const hasMatchingActive = items.some((item) => item.id === activeId);
  const isLightweight = density === "lightweight";
  const pillRadius = isLightweight ? "0px" : "var(--lindo-radius-pill)";
  const hasOverflow = canScrollLeft || canScrollRight;

  return (
    <div
      data-testid={testId}
      className={cn("flex items-center gap-1.5 w-full min-w-0 px-2 py-1 select-none", className)}
      style={{
        minHeight: "40px",
        backgroundColor: "var(--lindo-nav-bar-surface)",
        borderBottom: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
      }}
    >
      <div
        ref={scrollerRef}
        role="tablist"
        aria-label={ariaLabel}
        onWheel={(e) => {
          const el = scrollerRef.current;
          if (!el || el.scrollWidth <= el.clientWidth) return;
          if (Math.abs(e.deltaY) > Math.abs(e.deltaX)) {
            el.scrollLeft += e.deltaY;
            updateScrollEdges();
          }
        }}
        className="flex items-center gap-1.5 overflow-x-auto lindo-no-scrollbar min-w-0 py-0.5"
      >
        {items.map((item, idx) => {
          const active = item.id === activeId;
          const isClosable = Boolean(onClose && (item.closable ?? !item.pinned));
          return (
            <div
              key={item.id}
              data-lindo-open-tab={item.id}
              data-active={active ? "true" : "false"}
              className="inline-flex items-center shrink-0 max-w-[224px]"
              style={{
                minHeight: "32px",
                borderRadius: pillRadius,
                backgroundColor: active
                  ? isLightweight
                    ? "var(--lindo-selected-row-bg)"
                    : "color-mix(in srgb, var(--lindo-accent) 11%, var(--lindo-card-surface))"
                  : "var(--lindo-card-surface)",
                border: active
                  ? "var(--lindo-hairline-width) solid color-mix(in srgb, var(--lindo-accent) 55%, var(--lindo-hairline))"
                  : "var(--lindo-hairline-width) solid var(--lindo-hairline)",
              }}
            >
              <button
                ref={(el) => {
                  tabButtonRefs.current[item.id] = el;
                }}
                id={`${baseId}-tab-${idx}`}
                type="button"
                role="tab"
                aria-selected={active}
                aria-current={active ? "page" : undefined}
                tabIndex={active || (!hasMatchingActive && idx === 0) ? 0 : -1}
                onClick={() => onSelect(item.id)}
                onKeyDown={(e) => handleTabKeyDown(e, idx)}
                className={cn(
                  "inline-flex items-center gap-1.5 min-w-0 max-w-full text-left lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer",
                  isClosable ? "pl-3 pr-1 py-1" : "px-3 py-1"
                )}
                style={{
                  minHeight: "30px",
                  borderRadius: pillRadius,
                  color: active ? "var(--lindo-accent)" : "var(--lindo-ink-secondary)",
                  backgroundColor: "transparent",
                  border: "none",
                }}
              >
                {item.icon && (
                  <LindoIcon
                    name={item.icon}
                    size={13}
                    className="shrink-0"
                    style={{ color: active ? "var(--lindo-accent)" : "var(--lindo-ink-tertiary)" }}
                  />
                )}
                {item.unread && (
                  <>
                    <span
                      aria-hidden="true"
                      className="inline-block shrink-0"
                      style={{
                        width: "5.5px",
                        height: "5.5px",
                        borderRadius: "var(--lindo-radius-pill)",
                        backgroundColor: "var(--lindo-accent)",
                      }}
                    />
                    <span className="sr-only">未读</span>
                  </>
                )}
                <span className="flex flex-col min-w-0">
                  <span
                    className={cn(
                      "truncate leading-tight",
                      active ? "font-medium" : "font-normal"
                    )}
                    style={{ fontSize: "calc(12.5px * var(--lindo-font-scale-chrome))" }}
                  >
                    {item.title}
                  </span>
                  {item.subtitle && (
                    <span
                      className="truncate leading-tight"
                      style={{
                        fontSize: "calc(10.5px * var(--lindo-font-scale-chrome))",
                        color: "var(--lindo-ink-tertiary)",
                      }}
                    >
                      {item.subtitle}
                    </span>
                  )}
                </span>
              </button>

              {isClosable && (
                <button
                  type="button"
                  aria-label={`关闭 ${item.title}`}
                  title={`关闭 ${item.title}`}
                  onClick={() => onClose?.(item.id)}
                  className="inline-flex items-center justify-center shrink-0 w-6 h-6 mr-1 lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer"
                  style={{
                    borderRadius: pillRadius,
                    color: active ? "var(--lindo-accent)" : "var(--lindo-ink-tertiary)",
                    backgroundColor: "transparent",
                    border: "none",
                  }}
                >
                  <LindoIconSvg spec={CloseIcon} size={12} />
                </button>
              )}
            </div>
          );
        })}
      </div>

      {draggableRegion ? (
        <div
          data-tauri-drag-region=""
          className="flex-1 min-w-[20px] self-stretch"
          aria-hidden="true"
        />
      ) : (
        <div className="flex-1 min-w-0" aria-hidden="true" />
      )}

      {hasOverflow && (
        <div
          className="inline-flex items-center gap-0.5 pl-1.5 shrink-0"
          style={{
            borderLeft: "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)",
          }}
        >
          <button
            type="button"
            disabled={!canScrollLeft}
            aria-label="向左滚动标签页"
            onClick={() => scrollByDelta(-180)}
            className={cn(
              "inline-flex items-center justify-center shrink-0 w-7 h-7 lindo-interactive lindo-focus-ring lindo-touch-target",
              canScrollLeft ? "cursor-pointer" : "opacity-35 cursor-default"
            )}
            style={{
              borderRadius: pillRadius,
              color: "var(--lindo-ink-secondary)",
              backgroundColor: "transparent",
              border: "none",
            }}
          >
            <LindoIconSvg spec={ChevronLeftIcon} size={14} />
          </button>
          <button
            type="button"
            disabled={!canScrollRight}
            aria-label="向右滚动标签页"
            onClick={() => scrollByDelta(180)}
            className={cn(
              "inline-flex items-center justify-center shrink-0 w-7 h-7 lindo-interactive lindo-focus-ring lindo-touch-target",
              canScrollRight ? "cursor-pointer" : "opacity-35 cursor-default"
            )}
            style={{
              borderRadius: pillRadius,
              color: "var(--lindo-ink-secondary)",
              backgroundColor: "transparent",
              border: "none",
            }}
          >
            <LindoIconSvg spec={ChevronRightIcon} size={14} />
          </button>
        </div>
      )}

      {onCloseAll && hasClosable && (
        <button
          type="button"
          onClick={onCloseAll}
          className="inline-flex items-center justify-center shrink-0 h-7 px-2.5 text-[11.5px] font-medium whitespace-nowrap w-max lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer"
          style={{
            borderRadius: pillRadius,
            backgroundColor: "var(--lindo-subtle-surface)",
            border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
            color: "var(--lindo-ink-secondary)",
          }}
        >
          {closeAllLabel}
        </button>
      )}

      {trailing && <div className="shrink-0 flex items-center gap-1">{trailing}</div>}
    </div>
  );
}
