import React, { useRef } from "react";
import { LindoDivider } from "../foundations/LindoDivider";
import { LindoIcon } from "../foundations/LindoIcon";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import type { LindoIconName, LindoIconSpec } from "../tokens/icons";
import { PlusIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";
import { LindoFloatingGlassBar } from "./LindoNavigation";

export interface LindoBottomNavItem {
  readonly key: string;
  readonly label: string;
  readonly icon: LindoIconName | LindoIconSpec;
  readonly selectedIcon?: LindoIconName | LindoIconSpec;
  readonly badgeCount?: number;
  readonly badgeDot?: boolean;
  readonly disabled?: boolean;
}

export interface LindoBottomNavCenterAction {
  readonly label: string;
  readonly icon?: LindoIconName | LindoIconSpec;
  readonly onAction: () => void;
}

export interface LindoBottomNavBarProps {
  /** Up to 5 primary destinations (items beyond 5 are automatically capped). */
  items: readonly LindoBottomNavItem[];
  activeKey: string;
  onSelect: (key: string) => void;
  /** Optional prominent center action button (e.g. Compose — pure accent icon + label, no solid block). */
  centerAction?: LindoBottomNavCenterAction;
  /** Forces flat full-width solid bottom bar on `canvas` with zero blur (also auto-enabled in lightweight density). */
  lightweightFlat?: boolean;
  ariaLabel?: string;
  testId?: string;
  className?: string;
}

function renderNavIcon(icon: LindoIconName | LindoIconSpec, size: number): React.ReactElement {
  if (typeof icon === "string") {
    return <LindoIcon name={icon} size={size} />;
  }
  return <LindoIconSvg spec={icon} size={size} />;
}

/**
 * Unified mobile bottom navigation bar (`LD-BOTTOM-NAV`):
 * - Floating mode composes `LindoFloatingGlassBar` (`maxWidth: 432px`, `24px` outer horizontal margin)
 *   with a smooth sliding translucent selection pill, pure accent center action (`去底色块`),
 *   and unified crimson (`--lindo-unread-dot` + `--lindo-on-dark-ink`) unread badge
 * - Lightweight / flat mode docks cleanly on `--lindo-canvas` with `0.5px` top hairline & `0px` radius
 * - Every tab carries `>= 44px` hit target and ArrowLeft/ArrowRight/Home/End keyboard navigation
 */
export function LindoBottomNavBar({
  items,
  activeKey,
  onSelect,
  centerAction,
  lightweightFlat = false,
  ariaLabel = "主导航",
  testId,
  className,
}: LindoBottomNavBarProps): React.ReactElement {
  const { mode, density, reduceMotion } = useLindoTheme();
  const navRef = useRef<HTMLElement | null>(null);
  const isFlat = lightweightFlat || density === "lightweight";
  const visibleItems = items.slice(0, 5);
  const centerIndex = centerAction ? Math.floor(visibleItems.length / 2) : -1;

  const handleKeyDown = (e: React.KeyboardEvent<HTMLElement>) => {
    if (e.key !== "ArrowRight" && e.key !== "ArrowLeft" && e.key !== "Home" && e.key !== "End") {
      return;
    }
    const buttons = Array.from(
      navRef.current?.querySelectorAll<HTMLButtonElement>("button:not([disabled])") ?? []
    );
    if (buttons.length === 0) return;
    const idx = buttons.findIndex((b) => b === document.activeElement);
    e.preventDefault();
    if (e.key === "ArrowRight") {
      buttons[idx < 0 ? 0 : (idx + 1) % buttons.length]?.focus();
    } else if (e.key === "ArrowLeft") {
      buttons[idx < 0 ? buttons.length - 1 : (idx - 1 + buttons.length) % buttons.length]?.focus();
    } else if (e.key === "Home") {
      buttons[0]?.focus();
    } else if (e.key === "End") {
      buttons[buttons.length - 1]?.focus();
    }
  };

  type SlotEntry =
    | { kind: "tab"; item: LindoBottomNavItem }
    | { kind: "center"; action: LindoBottomNavCenterAction };

  const slotEntries: SlotEntry[] = [];
  visibleItems.forEach((item, index) => {
    if (centerAction && index === centerIndex) {
      slotEntries.push({ kind: "center", action: centerAction });
    }
    slotEntries.push({ kind: "tab", item });
  });
  if (centerAction && visibleItems.length === 0) {
    slotEntries.push({ kind: "center", action: centerAction });
  }

  const activeSlotIndex = slotEntries.findIndex(
    (entry) => entry.kind === "tab" && entry.item.key === activeKey
  );
  const slotCount = Math.max(1, slotEntries.length);

  const renderTab = (item: LindoBottomNavItem) => {
    const active = item.key === activeKey;
    const disabled = Boolean(item.disabled);
    const resolvedIcon = active && item.selectedIcon ? item.selectedIcon : item.icon;
    const hasCount =
      typeof item.badgeCount === "number" &&
      Number.isFinite(item.badgeCount) &&
      item.badgeCount > 0;
    const formattedCount = hasCount
      ? Math.floor(item.badgeCount!) > 99
        ? "99+"
        : String(Math.floor(item.badgeCount!))
      : null;
    const hasDot = !hasCount && Boolean(item.badgeDot);
    const ariaLabelText = formattedCount
      ? `${item.label}，${formattedCount} 条未读`
      : hasDot
        ? `${item.label}，有未读`
        : item.label;

    return (
      <button
        key={item.key}
        type="button"
        disabled={disabled}
        aria-current={active ? "page" : undefined}
        aria-label={ariaLabelText}
        data-testid={testId ? `${testId}.tab.${item.key}` : undefined}
        data-lindo-nav-active={active ? "true" : "false"}
        onClick={() => !disabled && onSelect(item.key)}
        className={cn(
          "relative z-10 inline-flex flex-1 flex-col items-center justify-center gap-0.5 px-2 py-1.5 border-0 min-w-0 overflow-hidden bg-transparent lindo-focus-ring lindo-touch-target",
          !reduceMotion && "transition-colors duration-150",
          disabled ? "opacity-40 cursor-default" : "cursor-pointer"
        )}
        style={{
          minWidth: "44px",
          minHeight: "48px",
          borderRadius: isFlat ? "var(--lindo-radius-none)" : "var(--lindo-radius-pill)",
          color: active ? "var(--lindo-accent)" : "var(--lindo-ink-secondary)",
        }}
      >
        <span className="relative inline-flex h-[26px] w-[34px] items-center justify-center shrink-0">
          {renderNavIcon(resolvedIcon, 20)}
          {formattedCount && (
            <span
              aria-hidden="true"
              className="pointer-events-none absolute -top-[2px] -right-[6px] inline-flex h-[15px] min-w-[15px] items-center justify-center rounded-full px-1 text-[9px] font-bold leading-none tabular-nums whitespace-nowrap"
              style={{
                backgroundColor: "var(--lindo-unread-dot)",
                color: "var(--lindo-on-dark-ink)",
              }}
            >
              {formattedCount}
            </span>
          )}
          {hasDot && (
            <span
              aria-hidden="true"
              className="pointer-events-none absolute top-0 right-1 inline-block h-[7px] w-[7px] rounded-full"
              style={{ backgroundColor: "var(--lindo-accent)" }}
            />
          )}
        </span>
        <span
          className="truncate max-w-[64px] text-[10.5px] leading-tight"
          style={{ fontWeight: active ? 600 : 500 }}
        >
          {item.label}
        </span>
      </button>
    );
  };

  const renderCenterAction = (action: LindoBottomNavCenterAction) => {
    const icon = action.icon ?? PlusIcon;
    return (
      <button
        key="__lindo_center_action__"
        type="button"
        aria-label={action.label}
        title={action.label}
        data-testid={testId ? `${testId}.center` : undefined}
        onClick={action.onAction}
        className="relative z-10 inline-flex flex-1 flex-col items-center justify-center gap-0.5 px-2 py-1.5 border-0 bg-transparent cursor-pointer lindo-interactive lindo-focus-ring lindo-touch-target"
        style={{
          minWidth: "44px",
          minHeight: "48px",
          borderRadius: isFlat ? "var(--lindo-radius-none)" : "var(--lindo-radius-pill)",
          color: "var(--lindo-accent)",
        }}
      >
        <span className="inline-flex h-[26px] w-[34px] items-center justify-center shrink-0">
          {renderNavIcon(icon, 22)}
        </span>
        <span className="truncate max-w-[64px] text-[10.5px] font-bold leading-tight">
          {action.label}
        </span>
      </button>
    );
  };

  const renderedSlots = slotEntries.map((entry) =>
    entry.kind === "center" ? renderCenterAction(entry.action) : renderTab(entry.item)
  );

  if (isFlat) {
    return (
      <nav
        ref={navRef}
        aria-label={ariaLabel}
        data-testid={testId}
        data-lindo-bottom-nav-mode="flat"
        onKeyDown={handleKeyDown}
        className={cn("w-full shrink-0", className)}
        style={{
          backgroundColor: "var(--lindo-canvas)",
          paddingBottom: "env(safe-area-inset-bottom, 0px)",
        }}
      >
        <LindoDivider soft />
        <div className="flex items-center justify-around gap-0.5 px-2 py-1">{renderedSlots}</div>
      </nav>
    );
  }

  const selectionGradient =
    mode === "dark"
      ? "linear-gradient(180deg, color-mix(in srgb, var(--lindo-accent) 11%, transparent), color-mix(in srgb, var(--lindo-accent) 4.5%, transparent))"
      : "linear-gradient(180deg, color-mix(in srgb, var(--lindo-active-chip-bg) 85%, transparent), color-mix(in srgb, var(--lindo-active-chip-bg) 50%, transparent))";

  return (
    <nav
      ref={navRef}
      aria-label={ariaLabel}
      data-testid={testId}
      data-lindo-bottom-nav-mode="floating"
      onKeyDown={handleKeyDown}
      className={cn("flex w-full justify-center px-6", className)}
      style={{ paddingBottom: "env(safe-area-inset-bottom, 0px)" }}
    >
      <LindoFloatingGlassBar
        ariaLabel={ariaLabel}
        compactPadding
        className="w-full max-w-[432px] p-1"
      >
        <div className="relative flex w-full items-center">
          {activeSlotIndex >= 0 && (
            <span
              aria-hidden="true"
              data-lindo-bottom-nav-pill="true"
              className={cn(
                "pointer-events-none absolute top-0 bottom-0 left-0",
                !reduceMotion && "transition-transform duration-200 ease-out"
              )}
              style={{
                width: `${100 / slotCount}%`,
                transform: `translateX(${activeSlotIndex * 100}%)`,
                borderRadius: "var(--lindo-radius-pill)",
                backgroundImage: selectionGradient,
                border: "0.6px solid color-mix(in srgb, var(--lindo-hairline) 80%, transparent)",
              }}
            />
          )}
          {renderedSlots}
        </div>
      </LindoFloatingGlassBar>
    </nav>
  );
}
