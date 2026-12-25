import React, { useEffect, useRef } from "react";
import { LindoDivider } from "../foundations/LindoDivider";
import { LindoIcon } from "../foundations/LindoIcon";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { useOverlayBehavior } from "../overlays/useOverlayBehavior";
import type { LindoIconName } from "../tokens/icons";
import { PanelLeftCloseIcon, PanelLeftOpenIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export type LindoSideRailLayout = "rail" | "sidebar";

export interface LindoSideRailItem {
  readonly key: string;
  readonly label: string;
  readonly icon: LindoIconName;
  readonly selectedIcon?: LindoIconName;
  readonly badgeCount?: number;
  readonly badgeDot?: boolean;
  readonly disabled?: boolean;
}

export interface LindoSideRailPrimaryAction {
  readonly label: string;
  readonly icon?: LindoIconName;
  readonly onClick: () => void;
  readonly testId?: string;
}

export interface LindoSideRailProps {
  items: readonly LindoSideRailItem[];
  activeKey: string;
  onSelect: (key: string) => void;
  /** `"rail"` (default — authentic Lindo 72px vertical stacked icon rail) or `"sidebar"` (opt-in 200px horizontal sidebar). */
  layout?: LindoSideRailLayout;
  /** Optional circular primary action slot (e.g. Lindo's circular `+` publish button). */
  primaryAction?: LindoSideRailPrimaryAction;
  collapsed?: boolean;
  onToggleCollapse?: () => void;
  header?: React.ReactNode;
  footer?: React.ReactNode;
  flyoutOpen?: boolean;
  flyoutContent?: React.ReactNode;
  onCloseFlyout?: () => void;
  ariaLabel?: string;
  testId?: string;
  className?: string;
}

function buildRailAriaLabel(item: LindoSideRailItem): string {
  const hasCount =
    typeof item.badgeCount === "number" &&
    Number.isFinite(item.badgeCount) &&
    item.badgeCount > 0;
  if (hasCount) {
    const countText =
      Math.floor(item.badgeCount!) > 99 ? "99+" : String(Math.floor(item.badgeCount!));
    return `${item.label}，${countText} 条未读`;
  }
  if (item.badgeDot) {
    return `${item.label}，有未读`;
  }
  return item.label;
}

/**
 * Desktop/tablet primary navigation rail (`LD-SIDE-RAIL`):
 * - Default `"rail"` matches real Lindo Desktop `SideRail.tsx`: `72px` stacked `54×46` icon+label tiles,
 *   flush left `3×22px` glowing accent bar, `9%` accent tile wash, crimson unread pill badge,
 *   optional circular `36×36` `+` primary action, and `.lindo-no-scrollbar`
 * - Opt-in `"sidebar"` mode preserves horizontal 200px collapsible sidebar
 * - Zero permanent `transform`/`contain: layout|paint` on outer wrappers; roving keyboard nav + inert/Escape flyout
 */
export function LindoSideRail({
  items,
  activeKey,
  onSelect,
  layout = "rail",
  primaryAction,
  collapsed = false,
  onToggleCollapse,
  header,
  footer,
  flyoutOpen = false,
  flyoutContent,
  onCloseFlyout,
  ariaLabel = "主侧栏",
  testId,
  className,
}: LindoSideRailProps): React.ReactElement {
  const { density } = useLindoTheme();
  const itemRefs = useRef<(HTMLButtonElement | null)[]>([]);
  const flyoutRef = useRef<HTMLDivElement | null>(null);
  const onCloseFlyoutRef = useRef(onCloseFlyout);
  onCloseFlyoutRef.current = onCloseFlyout;

  const isLightweight = density === "lightweight";
  const isStackedRail = layout === "rail";
  const isSidebarCollapsed = layout === "sidebar" && collapsed;
  const itemRadius = isLightweight ? "0px" : "var(--lindo-radius-sm)";
  const railTileRadius = isLightweight ? "8px" : "11px";

  const enabledIndices = items
    .map((item, idx) => (!item.disabled ? idx : -1))
    .filter((idx) => idx >= 0);
  const hasActiveEnabled = items.some((item) => item.key === activeKey && !item.disabled);
  const firstEnabledIdx = enabledIndices[0] ?? 0;

  useOverlayBehavior({
    open: Boolean(flyoutOpen && flyoutContent && onCloseFlyout),
    onClose: () => onCloseFlyoutRef.current?.(),
    containerRef: flyoutRef,
    trapFocus: false,
    lockScroll: false,
  });

  useEffect(() => {
    const el = flyoutRef.current as (HTMLDivElement & { inert?: boolean }) | null;
    if (!el) return;
    if (!flyoutOpen) {
      el.setAttribute("inert", "");
      el.inert = true;
    } else {
      el.removeAttribute("inert");
      el.inert = false;
    }
  }, [flyoutOpen, flyoutContent]);

  const handleItemKeyDown = (e: React.KeyboardEvent<HTMLButtonElement>, currentIdx: number) => {
    if (enabledIndices.length === 0) return;
    const pos = enabledIndices.indexOf(currentIdx);
    let nextPos: number | null = null;
    if (e.key === "ArrowDown") nextPos = pos < 0 ? 0 : (pos + 1) % enabledIndices.length;
    else if (e.key === "ArrowUp")
      nextPos =
        pos < 0
          ? enabledIndices.length - 1
          : (pos - 1 + enabledIndices.length) % enabledIndices.length;
    else if (e.key === "Home") nextPos = 0;
    else if (e.key === "End") nextPos = enabledIndices.length - 1;

    if (nextPos !== null) {
      e.preventDefault();
      const targetIdx = enabledIndices[nextPos];
      if (targetIdx !== undefined) {
        const targetItem = items[targetIdx];
        if (targetItem) {
          onSelect(targetItem.key);
          itemRefs.current[targetIdx]?.focus();
        }
      }
    }
  };

  const navWidth = isStackedRail ? "72px" : isSidebarCollapsed ? "64px" : "200px";

  return (
    <div
      data-testid={testId}
      data-lindo-rail-layout={layout}
      data-lindo-rail-collapsed={collapsed ? "true" : "false"}
      className={cn("relative flex h-full shrink-0", className)}
    >
      <nav
        aria-label={ariaLabel}
        className={cn(
          "flex flex-col justify-between h-full select-none",
          isStackedRail ? "items-center py-2.5 px-0" : "py-2.5 px-2"
        )}
        style={{
          width: navWidth,
          minWidth: navWidth,
          backgroundColor: "var(--lindo-nav-bar-surface)",
          borderRight: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
        }}
      >
        <div
          className={cn(
            "flex flex-col min-h-0 w-full",
            isStackedRail ? "items-center gap-1" : "gap-2"
          )}
        >
          {header && (
            <div className={cn("shrink-0", isStackedRail ? "pb-1" : "px-1 pb-1")}>
              {header}
            </div>
          )}

          <div
            className={cn(
              "flex flex-col overflow-y-auto lindo-no-scrollbar w-full",
              isStackedRail ? "items-center gap-0.5" : "gap-1"
            )}
          >
            {items.map((item, idx) => {
              const active = item.key === activeKey;
              const hasCount =
                typeof item.badgeCount === "number" &&
                Number.isFinite(item.badgeCount) &&
                item.badgeCount > 0;
              const formattedCount = hasCount
                ? Math.floor(item.badgeCount!) > 99
                  ? "99+"
                  : String(Math.floor(item.badgeCount!))
                : null;
              const iconName = active && item.selectedIcon ? item.selectedIcon : item.icon;
              const tabIdx = item.disabled
                ? -1
                : active || (!hasActiveEnabled && idx === firstEnabledIdx)
                  ? 0
                  : -1;

              if (isStackedRail) {
                return (
                  <button
                    key={item.key}
                    ref={(el) => {
                      itemRefs.current[idx] = el;
                    }}
                    type="button"
                    disabled={item.disabled}
                    tabIndex={tabIdx}
                    aria-current={active ? "page" : undefined}
                    aria-label={buildRailAriaLabel(item)}
                    title={item.label}
                    data-lindo-rail-key={item.key}
                    onClick={() => {
                      if (!item.disabled) onSelect(item.key);
                    }}
                    onKeyDown={(e) => handleItemKeyDown(e, idx)}
                    className={cn(
                      "relative flex h-[52px] w-full items-center justify-center border-0 bg-transparent p-0 lindo-focus-ring lindo-touch-target",
                      item.disabled ? "opacity-40 cursor-default" : "cursor-pointer"
                    )}
                  >
                    {active && (
                      <span
                        aria-hidden="true"
                        className="pointer-events-none absolute left-0 top-1/2 -translate-y-1/2 rounded-r-full"
                        style={{
                          width: "3px",
                          height: "22px",
                          backgroundColor: "var(--lindo-accent)",
                          boxShadow: isLightweight
                            ? undefined
                            : "0 0 8px color-mix(in srgb, var(--lindo-accent) 42%, transparent)",
                        }}
                      />
                    )}

                    <span
                      className={cn(
                        "flex h-[46px] w-[54px] flex-col items-center justify-center gap-[3px]",
                        !item.disabled && "lindo-interactive"
                      )}
                      style={{
                        borderRadius: railTileRadius,
                        backgroundColor: active
                          ? isLightweight
                            ? "var(--lindo-selected-row-bg)"
                            : "color-mix(in srgb, var(--lindo-accent) 9%, transparent)"
                          : undefined,
                      }}
                    >
                      <span
                        className="relative inline-flex h-[22px] w-[26px] items-center justify-center"
                        style={{
                          color: active ? "var(--lindo-accent)" : "var(--lindo-ink-secondary)",
                          opacity: active ? 1 : 0.84,
                        }}
                      >
                        <LindoIcon name={iconName} size={19.5} />
                        {formattedCount && (
                          <span
                            aria-hidden="true"
                            className="absolute -top-[4px] -right-[8px] flex h-[15px] min-w-[15px] items-center justify-center rounded-full px-1 text-[9px] font-bold leading-none tabular-nums whitespace-nowrap"
                            style={{
                              backgroundColor: "var(--lindo-unread-dot)",
                              color: "var(--lindo-on-dark-ink)",
                            }}
                          >
                            {formattedCount}
                          </span>
                        )}
                        {!formattedCount && item.badgeDot && (
                          <span
                            aria-hidden="true"
                            className="absolute -top-[1px] -right-[2px] h-[7px] w-[7px] rounded-full"
                            style={{ backgroundColor: "var(--lindo-accent)" }}
                          />
                        )}
                      </span>

                      <span
                        className="max-w-[50px] truncate text-[10.5px] font-medium leading-tight"
                        style={{
                          color: active ? "var(--lindo-accent)" : "var(--lindo-ink-secondary)",
                          opacity: active ? 1 : 0.86,
                        }}
                      >
                        {item.label}
                      </span>
                    </span>
                  </button>
                );
              }

              return (
                <button
                  key={item.key}
                  ref={(el) => {
                    itemRefs.current[idx] = el;
                  }}
                  type="button"
                  disabled={item.disabled}
                  tabIndex={tabIdx}
                  aria-current={active ? "page" : undefined}
                  aria-label={buildRailAriaLabel(item)}
                  title={isSidebarCollapsed ? item.label : undefined}
                  data-lindo-rail-key={item.key}
                  onClick={() => {
                    if (!item.disabled) onSelect(item.key);
                  }}
                  onKeyDown={(e) => handleItemKeyDown(e, idx)}
                  className={cn(
                    "relative flex items-center gap-2.5 w-full lindo-interactive lindo-focus-ring lindo-touch-target",
                    isSidebarCollapsed ? "justify-center px-1.5" : "justify-start px-2.5",
                    item.disabled ? "opacity-40 cursor-default" : "cursor-pointer"
                  )}
                  style={{
                    minWidth: "44px",
                    minHeight: "44px",
                    borderRadius: itemRadius,
                    backgroundColor: active
                      ? isLightweight
                        ? "var(--lindo-selected-row-bg)"
                        : "color-mix(in srgb, var(--lindo-accent) 9%, transparent)"
                      : "transparent",
                    color: active ? "var(--lindo-accent)" : "var(--lindo-ink-secondary)",
                    border: "none",
                  }}
                >
                  {active && (
                    <span
                      aria-hidden="true"
                      className="absolute left-0 top-1/2 -translate-y-1/2 rounded-r-full"
                      style={{
                        width: "3px",
                        height: "22px",
                        backgroundColor: "var(--lindo-accent)",
                        boxShadow: isLightweight
                          ? undefined
                          : "0 0 8px color-mix(in srgb, var(--lindo-accent) 42%, transparent)",
                      }}
                    />
                  )}

                  <span className="relative inline-flex items-center justify-center shrink-0">
                    <LindoIcon name={iconName} size={18} />
                    {isSidebarCollapsed && formattedCount && (
                      <span
                        aria-hidden="true"
                        className="absolute -top-1.5 -right-2 inline-flex items-center justify-center px-1 font-bold tabular-nums whitespace-nowrap"
                        style={{
                          minWidth: "15px",
                          height: "15px",
                          fontSize: "9px",
                          lineHeight: "12px",
                          borderRadius: isLightweight ? "0px" : "var(--lindo-radius-pill)",
                          backgroundColor: "var(--lindo-unread-dot)",
                          color: "var(--lindo-on-dark-ink)",
                        }}
                      >
                        {formattedCount}
                      </span>
                    )}
                    {isSidebarCollapsed && !formattedCount && item.badgeDot && (
                      <span
                        aria-hidden="true"
                        className="absolute -top-0.5 -right-0.5 inline-block"
                        style={{
                          width: "7px",
                          height: "7px",
                          borderRadius: "var(--lindo-radius-pill)",
                          backgroundColor: "var(--lindo-accent)",
                        }}
                      />
                    )}
                  </span>

                  {!isSidebarCollapsed && (
                    <span
                      className={cn(
                        "lindo-text-sub truncate flex-1 text-left",
                        active ? "font-semibold" : "font-normal"
                      )}
                      style={{
                        color: active ? "var(--lindo-accent)" : "var(--lindo-ink-secondary)",
                      }}
                    >
                      {item.label}
                    </span>
                  )}

                  {!isSidebarCollapsed && formattedCount && (
                    <span
                      aria-hidden="true"
                      className="inline-flex items-center justify-center px-1.5 font-bold tabular-nums whitespace-nowrap shrink-0"
                      style={{
                        minWidth: "15px",
                        height: "15px",
                        fontSize: "9.5px",
                        lineHeight: "12px",
                        borderRadius: isLightweight ? "0px" : "var(--lindo-radius-pill)",
                        backgroundColor: "var(--lindo-unread-dot)",
                        color: "var(--lindo-on-dark-ink)",
                      }}
                    >
                      {formattedCount}
                    </span>
                  )}

                  {!isSidebarCollapsed && !formattedCount && item.badgeDot && (
                    <span
                      aria-hidden="true"
                      className="inline-block shrink-0"
                      style={{
                        width: "7px",
                        height: "7px",
                        borderRadius: "var(--lindo-radius-pill)",
                        backgroundColor: "var(--lindo-accent)",
                      }}
                    />
                  )}
                </button>
              );
            })}

            {primaryAction &&
              (isStackedRail ? (
                <button
                  type="button"
                  data-testid={primaryAction.testId}
                  data-lindo-rail-primary-action="true"
                  aria-label={primaryAction.label}
                  title={primaryAction.label}
                  onClick={primaryAction.onClick}
                  className="flex w-full items-center justify-center py-[3px] border-0 bg-transparent cursor-pointer lindo-focus-ring lindo-touch-target"
                >
                  <span
                    className="lindo-interactive flex w-[54px] flex-col items-center py-[4px]"
                    style={{ borderRadius: railTileRadius }}
                  >
                    <span
                      className="flex h-[36px] w-[36px] items-center justify-center rounded-full"
                      style={{
                        backgroundColor: "var(--lindo-tonal-pill)",
                        color: "var(--lindo-accent)",
                        border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
                      }}
                    >
                      <LindoIcon name={primaryAction.icon ?? "Plus"} size={18} />
                    </span>
                    <span
                      className="mt-[4px] max-w-[50px] truncate text-[10.5px] font-medium leading-tight"
                      style={{ color: "var(--lindo-ink-secondary)" }}
                    >
                      {primaryAction.label}
                    </span>
                  </span>
                </button>
              ) : (
                <button
                  type="button"
                  data-testid={primaryAction.testId}
                  data-lindo-rail-primary-action="true"
                  aria-label={primaryAction.label}
                  title={primaryAction.label}
                  onClick={primaryAction.onClick}
                  className={cn(
                    "mt-1 flex items-center gap-2.5 w-full lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer",
                    isSidebarCollapsed ? "justify-center px-1.5" : "justify-start px-2.5"
                  )}
                  style={{
                    minHeight: "42px",
                    borderRadius: itemRadius,
                    backgroundColor: "var(--lindo-tonal-pill)",
                    color: "var(--lindo-accent)",
                    border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
                  }}
                >
                  <LindoIcon name={primaryAction.icon ?? "Plus"} size={17} />
                  {!isSidebarCollapsed && (
                    <span className="lindo-text-sub font-medium truncate">
                      {primaryAction.label}
                    </span>
                  )}
                </button>
              ))}
          </div>
        </div>

        {(footer || onToggleCollapse) && (
          <div
            className={cn(
              "flex flex-col gap-2 pt-2 shrink-0 w-full",
              isStackedRail && "items-center"
            )}
          >
            {isStackedRail ? (
              <span
                aria-hidden="true"
                style={{
                  width: "20px",
                  height: "var(--lindo-hairline-width)",
                  backgroundColor: "var(--lindo-hairline)",
                }}
              />
            ) : (
              <LindoDivider soft />
            )}
            {footer}
            {onToggleCollapse && (
              <button
                type="button"
                aria-label={collapsed ? "展开侧栏" : "收起侧栏"}
                title={collapsed ? "展开侧栏" : "收起侧栏"}
                aria-expanded={!collapsed}
                onClick={onToggleCollapse}
                className={cn(
                  "flex items-center gap-2 lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer",
                  isStackedRail
                    ? "h-[36px] w-[36px] justify-center rounded-full"
                    : isSidebarCollapsed
                      ? "w-full justify-center px-1.5"
                      : "w-full justify-start px-2.5"
                )}
                style={{
                  minWidth: isStackedRail ? "36px" : "44px",
                  minHeight: isStackedRail ? "36px" : "40px",
                  borderRadius: isStackedRail ? "var(--lindo-radius-pill)" : itemRadius,
                  color: "var(--lindo-ink-tertiary)",
                  backgroundColor: "transparent",
                  border: "none",
                }}
              >
                <LindoIconSvg
                  spec={collapsed ? PanelLeftOpenIcon : PanelLeftCloseIcon}
                  size={16}
                />
                {!isStackedRail && !isSidebarCollapsed && (
                  <span className="lindo-text-caption">收起侧栏</span>
                )}
              </button>
            )}
          </div>
        )}
      </nav>

      {flyoutContent && (
        <div
          ref={flyoutRef}
          data-lindo-rail-flyout="true"
          hidden={!flyoutOpen}
          aria-hidden={!flyoutOpen}
          className="h-full overflow-y-auto lindo-scroll p-3 shrink-0"
          style={{
            display: flyoutOpen ? "block" : "none",
            width: "260px",
            backgroundColor: "var(--lindo-elevated-surface)",
            borderRight: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
            boxShadow: "var(--lindo-shadow-popover)",
          }}
        >
          {flyoutContent}
        </div>
      )}
    </div>
  );
}
