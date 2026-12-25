import React, { useEffect, useRef, useState } from "react";
import { LindoDivider } from "../foundations/LindoDivider";
import { LindoIcon } from "../foundations/LindoIcon";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { LindoBadge } from "../primitives/LindoBadge";
import type { LindoIconName } from "../tokens/icons";
import { cn } from "../utils/cn";

export interface LindoTabItem<T extends string> {
  readonly value: T;
  readonly label: string;
  readonly icon?: LindoIconName;
  readonly badge?: number | string;
  readonly iconOnly?: boolean;
  readonly ariaLabel?: string;
  readonly disabled?: boolean;
}

export interface LindoTabsProps<T extends string> {
  items: readonly LindoTabItem<T>[];
  value: T;
  onChange: (next: T) => void;
  ariaLabel?: string;
  leading?: React.ReactNode;
  trailing?: React.ReactNode;
  /** Render tab badge as muted inline text (default) or numeric pill badge. */
  badgeStyle?: "text" | "pill";
  /** Reserves stable min-width for badge slot so clearing unread counts never jitters tab labels horizontally. */
  reserveBadgeWidth?: boolean;
  /** Applies subtle horizontal edge fade mask when scrollable tabs overflow (default `true`). */
  showOverflowFade?: boolean;
  /** Renders icon-only tabs across the strip (accessible labels preserved via `aria-label`). */
  iconOnly?: boolean;
  /** Optional custom tab inner renderer. */
  tabContent?: (
    item: LindoTabItem<T>,
    state: { readonly active: boolean; readonly disabled: boolean }
  ) => React.ReactNode;
  showDivider?: boolean;
  testId?: string;
  className?: string;
}

export function LindoTabs<T extends string>({
  items,
  value,
  onChange,
  ariaLabel = "频道切换",
  leading,
  trailing,
  badgeStyle = "text",
  reserveBadgeWidth = false,
  showOverflowFade = true,
  iconOnly = false,
  tabContent,
  showDivider = true,
  testId,
  className,
}: LindoTabsProps<T>): React.ReactElement {
  const listRef = useRef<HTMLDivElement | null>(null);
  const [fadeEdges, setFadeEdges] = useState<{ left: boolean; right: boolean }>({ left: false, right: false });

  useEffect(() => {
    if (!showOverflowFade) {
      setFadeEdges({ left: false, right: false });
      return;
    }
    const el = listRef.current;
    if (!el) return;
    const syncFade = () => {
      const hasOverflow = el.scrollWidth > el.clientWidth + 2;
      if (!hasOverflow) {
        setFadeEdges({ left: false, right: false });
        return;
      }
      setFadeEdges({
        left: el.scrollLeft > 4,
        right: el.scrollLeft + el.clientWidth < el.scrollWidth - 4,
      });
    };
    syncFade();
    el.addEventListener("scroll", syncFade, { passive: true });
    window.addEventListener("resize", syncFade);
    return () => {
      el.removeEventListener("scroll", syncFade);
      window.removeEventListener("resize", syncFade);
    };
  }, [showOverflowFade, items.length]);

  const handleTabKeyDown = (e: React.KeyboardEvent<HTMLDivElement>) => {
    if (e.key !== "ArrowRight" && e.key !== "ArrowLeft" && e.key !== "Home" && e.key !== "End") {
      return;
    }
    const tabs = Array.from(
      listRef.current?.querySelectorAll<HTMLButtonElement>('[role="tab"]:not([disabled])') ?? []
    );
    if (tabs.length === 0) return;
    const idx = tabs.findIndex((t) => t === document.activeElement);
    e.preventDefault();
    if (e.key === "ArrowRight") {
      tabs[idx < 0 ? 0 : (idx + 1) % tabs.length]?.focus();
    } else if (e.key === "ArrowLeft") {
      tabs[idx < 0 ? tabs.length - 1 : (idx - 1 + tabs.length) % tabs.length]?.focus();
    } else if (e.key === "Home") {
      tabs[0]?.focus();
    } else if (e.key === "End") {
      tabs[tabs.length - 1]?.focus();
    }
  };

  const maskImage =
    showOverflowFade && (fadeEdges.left || fadeEdges.right)
      ? `linear-gradient(to right, ${fadeEdges.left ? "transparent, black 16px" : "black 0px"}, ${
          fadeEdges.right ? "black calc(100% - 16px), transparent" : "black 100%"
        })`
      : undefined;

  return (
    <div className={cn("w-full", className)} data-testid={testId}>
      <div className="flex items-center justify-between gap-2 px-4">
        <div className="flex items-center gap-2 min-w-0 flex-1">
          {leading && <div className="shrink-0 flex items-center">{leading}</div>}
          <div
            ref={listRef}
            role="tablist"
            aria-label={ariaLabel}
            onKeyDown={handleTabKeyDown}
            className="flex items-center gap-1 overflow-x-auto lindo-no-scrollbar min-w-0 flex-1"
            style={
              maskImage
                ? { WebkitMaskImage: maskImage, maskImage }
                : undefined
            }
          >
            {items.map((item) => {
              const active = item.value === value;
              const disabled = Boolean(item.disabled);
              const isIconOnly = Boolean(item.iconOnly ?? iconOnly);
              const hasBadge = item.badge !== undefined && item.badge !== 0 && item.badge !== "";
              return (
                <button
                  key={item.value}
                  type="button"
                  role="tab"
                  aria-selected={active}
                  aria-label={isIconOnly ? (item.ariaLabel ?? item.label) : item.ariaLabel}
                  title={isIconOnly ? item.label : undefined}
                  disabled={disabled}
                  onClick={() => !disabled && onChange(item.value)}
                  className={cn(
                    "relative inline-flex items-center justify-center gap-1.5 px-2.5 py-2.5 border-0 bg-transparent whitespace-nowrap shrink-0 lindo-focus-ring lindo-touch-target transition-colors duration-150",
                    disabled ? "opacity-45 cursor-default" : "cursor-pointer"
                  )}
                  style={{
                    fontSize: "calc(14px * var(--lindo-font-scale-chrome))",
                    fontWeight: active ? 600 : 400,
                    color: active ? "var(--lindo-ink-primary)" : "var(--lindo-ink-secondary)",
                  }}
                >
                  {tabContent ? (
                    tabContent(item, { active, disabled })
                  ) : (
                    <>
                      {item.icon && <LindoIcon name={item.icon} size={isIconOnly ? 16 : 14} />}
                      {!isIconOnly && <span>{item.label}</span>}
                      {(hasBadge || reserveBadgeWidth) && (
                        <span
                          data-lindo-tab-badge-slot="true"
                          className="inline-flex items-center justify-center tabular-nums"
                          style={reserveBadgeWidth ? { minWidth: "24px" } : undefined}
                        >
                          {hasBadge ? (
                            badgeStyle === "pill" && typeof item.badge === "number" ? (
                              <LindoBadge kind="count" count={item.badge} />
                            ) : badgeStyle === "pill" ? (
                              <LindoBadge tone={active ? "accent" : "neutral"}>{item.badge}</LindoBadge>
                            ) : (
                              <span
                                className="lindo-text-caption tabular-nums"
                                style={{ color: active ? "var(--lindo-accent)" : "var(--lindo-ink-tertiary)" }}
                              >
                                {typeof item.badge === "number" && item.badge > 99 ? "99+" : item.badge}
                              </span>
                            )
                          ) : null}
                        </span>
                      )}
                    </>
                  )}
                  {active && (
                    <span
                      aria-hidden="true"
                      className="absolute left-2.5 right-2.5 bottom-0"
                      style={{
                        height: "2px",
                        borderRadius: "2px 2px 0 0",
                        backgroundColor: "var(--lindo-accent)",
                      }}
                    />
                  )}
                </button>
              );
            })}
          </div>
        </div>
        {trailing && <div className="shrink-0 flex items-center gap-1">{trailing}</div>}
      </div>
      {showDivider && <LindoDivider soft />}
    </div>
  );
}

export interface LindoSplitPaneProps {
  rail?: React.ReactNode;
  list: React.ReactNode;
  detail?: React.ReactNode;
  listWidth?: number;
  /** Enables a draggable 28px-hit-target resize sash between list and detail panes (double-click resets to `defaultListWidth`). */
  resizable?: boolean;
  minListWidth?: number;
  maxListWidth?: number;
  defaultListWidth?: number;
  onListWidthChange?: (nextWidth: number) => void;
  railCollapsed?: boolean;
  onRailCollapsedChange?: (collapsed: boolean) => void;
  listCollapsed?: boolean;
  onListCollapsedChange?: (collapsed: boolean) => void;
  testId?: string;
  className?: string;
}

/**
 * Responsive master-detail split pane.
 * CRITICAL GUARDRAIL: Never apply permanent `transform` or `contain: layout|paint` to panes,
 * otherwise `position: fixed` portals/overlays get clipped or squashed.
 */
export function LindoSplitPane({
  rail,
  list,
  detail,
  listWidth,
  resizable = false,
  minListWidth = 260,
  maxListWidth = 520,
  defaultListWidth = 340,
  onListWidthChange,
  railCollapsed = false,
  onRailCollapsedChange,
  listCollapsed = false,
  onListCollapsedChange,
  testId,
  className,
}: LindoSplitPaneProps): React.ReactElement {
  const [innerWidth, setInnerWidth] = useState(listWidth ?? defaultListWidth);
  const dragRef = useRef<{ active: boolean; startX: number; startWidth: number }>({
    active: false,
    startX: 0,
    startWidth: defaultListWidth,
  });

  const clampWidth = (w: number) => Math.max(minListWidth, Math.min(maxListWidth, Math.round(w)));
  const effectiveWidth = clampWidth(listWidth ?? innerWidth);

  const commitWidthRef = useRef<(next: number) => void>(() => {});
  commitWidthRef.current = (next: number) => {
    const clamped = clampWidth(next);
    if (listWidth === undefined) setInnerWidth(clamped);
    onListWidthChange?.(clamped);
  };

  const commitWidth = (next: number) => commitWidthRef.current(next);

  useEffect(() => {
    if (!resizable || typeof window === "undefined") return;
    const onMove = (e: MouseEvent) => {
      if (!dragRef.current.active) return;
      commitWidthRef.current(dragRef.current.startWidth + (e.clientX - dragRef.current.startX));
    };
    const onUp = () => {
      dragRef.current.active = false;
    };
    window.addEventListener("mousemove", onMove);
    window.addEventListener("mouseup", onUp);
    return () => {
      dragRef.current.active = false;
      window.removeEventListener("mousemove", onMove);
      window.removeEventListener("mouseup", onUp);
    };
  }, [resizable]);

  const showRail = Boolean(rail) && !railCollapsed;
  const showList = !listCollapsed;
  // Optional controlled collapse callbacks are exposed on the public contract for host toggle controls.
  void onRailCollapsedChange;
  void onListCollapsedChange;

  return (
    <div
      data-testid={testId}
      data-lindo-rail-collapsed={railCollapsed ? "true" : "false"}
      data-lindo-list-collapsed={listCollapsed ? "true" : "false"}
      className={cn("flex w-full min-h-0 overflow-hidden", className)}
      style={{ backgroundColor: "var(--lindo-canvas)" }}
    >
      {showRail && (
        <aside
          className="shrink-0 flex flex-col"
          style={{
            backgroundColor: "var(--lindo-nav-bar-surface)",
            borderRight: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
          }}
        >
          {rail}
        </aside>
      )}
      {showList && (
        <section
          className={cn("min-h-0 overflow-y-auto lindo-scroll", detail ? "shrink-0" : "flex-1 min-w-0")}
          style={
            detail
              ? {
                  width: `${effectiveWidth}px`,
                  maxWidth: "46%",
                  backgroundColor: "var(--lindo-feed-surface)",
                  borderRight: resizable ? undefined : "var(--lindo-hairline-width) solid var(--lindo-hairline)",
                }
              : { backgroundColor: "var(--lindo-feed-surface)" }
          }
        >
          {list}
        </section>
      )}
      {resizable && detail && showList && (
        <div
          role="separator"
          tabIndex={0}
          aria-orientation="vertical"
          aria-label="调整列表栏宽度"
          aria-valuemin={minListWidth}
          aria-valuemax={maxListWidth}
          aria-valuenow={effectiveWidth}
          onMouseDown={(e) => {
            e.preventDefault();
            dragRef.current = { active: true, startX: e.clientX, startWidth: effectiveWidth };
          }}
          onDoubleClick={() => commitWidth(defaultListWidth)}
          onKeyDown={(e) => {
            if (e.key === "ArrowLeft") {
              e.preventDefault();
              commitWidth(effectiveWidth - 16);
            } else if (e.key === "ArrowRight") {
              e.preventDefault();
              commitWidth(effectiveWidth + 16);
            } else if (e.key === "Home") {
              e.preventDefault();
              commitWidth(minListWidth);
            } else if (e.key === "End") {
              e.preventDefault();
              commitWidth(maxListWidth);
            } else if (e.key === "Enter" || e.key === " ") {
              e.preventDefault();
              commitWidth(defaultListWidth);
            }
          }}
          className="relative shrink-0 w-0 cursor-col-resize select-none lindo-focus-ring z-10"
          style={{
            borderRight: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
          }}
        >
          <span
            aria-hidden="true"
            className="absolute inset-y-0 -left-[14px] w-[28px]"
          />
        </div>
      )}
      {detail && (
        <main
          className="flex-1 min-w-0 min-h-0 overflow-y-auto lindo-scroll"
          style={{ backgroundColor: "var(--lindo-canvas)" }}
        >
          {detail}
        </main>
      )}
    </div>
  );
}

export interface LindoFloatingGlassBarProps {
  children: React.ReactNode;
  ariaLabel?: string;
  /** Removes default outer `px-2 py-1.5` padding for crisp circular orbs (`LindoFloatingEdgeFab`) or custom pill trays (default `false`). */
  compactPadding?: boolean;
  testId?: string;
  className?: string;
}

/**
 * STRICT GLASS ALLOWLIST CARRIER:
 * Only for floating mobile bottom navigation, floating reader quick-nav / scrubber pill,
 * and floating scroll-to-top / refresh ball. Automatically falls back to solid surface in lightweight mode.
 */
export function LindoFloatingGlassBar({
  children,
  ariaLabel = "悬浮快捷栏",
  compactPadding = false,
  testId,
  className,
}: LindoFloatingGlassBarProps): React.ReactElement {
  const { density } = useLindoTheme();
  return (
    <div
      role="toolbar"
      aria-label={ariaLabel}
      data-testid={testId}
      className={cn(
        "lindo-glass-bar inline-flex items-center whitespace-nowrap w-max",
        compactPadding ? "p-0" : "gap-1 px-2 py-1.5",
        className
      )}
      style={{
        borderRadius: density === "lightweight" ? "0px" : "var(--lindo-radius-pill)",
      }}
    >
      {children}
    </div>
  );
}
