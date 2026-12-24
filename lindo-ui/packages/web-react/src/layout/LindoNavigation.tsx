import React from "react";
import { LindoDivider } from "../foundations/LindoDivider";
import { LindoIcon } from "../foundations/LindoIcon";
import type { LindoIconName } from "../tokens/icons";
import { cn } from "../utils/cn";

export interface LindoTabItem<T extends string> {
  readonly value: T;
  readonly label: string;
  readonly icon?: LindoIconName;
  readonly badge?: number | string;
  readonly disabled?: boolean;
}

export interface LindoTabsProps<T extends string> {
  items: readonly LindoTabItem<T>[];
  value: T;
  onChange: (next: T) => void;
  ariaLabel?: string;
  leading?: React.ReactNode;
  trailing?: React.ReactNode;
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
  showDivider = true,
  testId,
  className,
}: LindoTabsProps<T>): React.ReactElement {
  return (
    <div className={cn("w-full", className)} data-testid={testId}>
      <div className="flex items-center justify-between gap-2 px-4">
        <div className="flex items-center gap-2 min-w-0 flex-1">
          {leading && <div className="shrink-0 flex items-center">{leading}</div>}
          <div role="tablist" aria-label={ariaLabel} className="flex items-center gap-1 overflow-x-auto">
            {items.map((item) => {
              const active = item.value === value;
              const disabled = Boolean(item.disabled);
              return (
                <button
                  key={item.value}
                  type="button"
                  role="tab"
                  aria-selected={active}
                  disabled={disabled}
                  onClick={() => !disabled && onChange(item.value)}
                  className={cn(
                    "relative inline-flex items-center gap-1.5 px-2.5 py-2.5 border-0 bg-transparent whitespace-nowrap lindo-focus-ring lindo-touch-target transition-colors duration-150",
                    disabled ? "opacity-45 cursor-default" : "cursor-pointer"
                  )}
                  style={{
                    fontSize: "calc(14px * var(--lindo-font-scale-chrome))",
                    fontWeight: active ? 600 : 400,
                    color: active ? "var(--lindo-ink-primary)" : "var(--lindo-ink-secondary)",
                  }}
                >
                  {item.icon && <LindoIcon name={item.icon} size={14} />}
                  <span>{item.label}</span>
                  {item.badge !== undefined && item.badge !== 0 && item.badge !== "" && (
                    <span
                      className="lindo-text-caption tabular-nums"
                      style={{ color: active ? "var(--lindo-accent)" : "var(--lindo-ink-tertiary)" }}
                    >
                      {item.badge}
                    </span>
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
  listWidth = 340,
  className,
}: LindoSplitPaneProps): React.ReactElement {
  return (
    <div
      className={cn("flex w-full min-h-0 overflow-hidden", className)}
      style={{ backgroundColor: "var(--lindo-canvas)" }}
    >
      {rail && (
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
      <section
        className={cn("min-h-0 overflow-y-auto", detail ? "shrink-0" : "flex-1 min-w-0")}
        style={
          detail
            ? {
                width: `${listWidth}px`,
                maxWidth: "46%",
                backgroundColor: "var(--lindo-feed-surface)",
                borderRight: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
              }
            : { backgroundColor: "var(--lindo-feed-surface)" }
        }
      >
        {list}
      </section>
      {detail && (
        <main
          className="flex-1 min-w-0 min-h-0 overflow-y-auto"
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
  className,
}: LindoFloatingGlassBarProps): React.ReactElement {
  return (
    <div
      role="toolbar"
      aria-label={ariaLabel}
      className={cn(
        "lindo-glass-bar inline-flex items-center gap-1 px-2 py-1.5 whitespace-nowrap w-max",
        className
      )}
      style={{
        borderRadius: "var(--lindo-radius-pill)",
      }}
    >
      {children}
    </div>
  );
}
