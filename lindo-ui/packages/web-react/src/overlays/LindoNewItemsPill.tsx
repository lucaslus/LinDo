import React from "react";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { ChevronDownIcon, ChevronUpIcon, CloseIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export type LindoNewItemsDirection = "up" | "down";
export type LindoNewItemsTone = "accent" | "neutral";

export interface LindoNewItemsPillProps {
  visible?: boolean;
  label: string;
  /** Optional unread/new count > 0 formatted with `99+` cap and `tabular-nums`. */
  count?: number;
  direction?: LindoNewItemsDirection;
  tone?: LindoNewItemsTone;
  /** Explicit bottom clearance in pixels to separate cleanly above composers/toolbars (`LD-224`). */
  bottomClearance?: number;
  onClick: () => void;
  /** Optional sibling dismiss button (never nested inside the primary button). */
  onDismiss?: () => void;
  testId?: string;
  className?: string;
}

/**
 * Floating single-line new-items / new-replies pill (`LD-NEW-ITEMS-PILL` / `LD-224`):
 * - Solid `elevatedSurface` + hairline + popover shadow (zero glass blur per Redline #6)
 * - Strict `whitespace-nowrap w-max` single-line pill + explicit `bottomClearance`
 * - Strict sibling primary & dismiss buttons; zero `LINDO_ICONS` import (100% tree-shakeable)
 */
export function LindoNewItemsPill({
  visible = true,
  label,
  count,
  direction = "up",
  tone = "accent",
  bottomClearance = 0,
  onClick,
  onDismiss,
  testId,
  className,
}: LindoNewItemsPillProps): React.ReactElement | null {
  const { density } = useLindoTheme();

  if (!visible) return null;

  const radius = density === "lightweight" ? "0px" : "var(--lindo-radius-pill)";
  const hasCount = typeof count === "number" && Number.isFinite(count) && count > 0;
  const formattedCount = hasCount ? (Math.floor(count) > 99 ? "99+" : String(Math.floor(count))) : null;
  const isAccent = tone === "accent";
  const arrowSpec = direction === "down" ? ChevronDownIcon : ChevronUpIcon;

  return (
    <div
      role="status"
      aria-live="polite"
      data-testid={testId}
      data-lindo-new-items-tone={tone}
      data-lindo-new-items-direction={direction}
      className={cn("inline-flex items-center whitespace-nowrap w-max select-none", className)}
      style={{
        borderRadius: radius,
        backgroundColor: "var(--lindo-elevated-surface)",
        border: isAccent
          ? "var(--lindo-hairline-width) solid color-mix(in srgb, var(--lindo-accent) 42%, var(--lindo-hairline))"
          : "var(--lindo-hairline-width) solid var(--lindo-hairline)",
        boxShadow: "var(--lindo-shadow-popover)",
        marginBottom: bottomClearance > 0 ? `${bottomClearance}px` : undefined,
      }}
    >
      <button
        type="button"
        onClick={onClick}
        className={cn(
          "inline-flex items-center gap-1.5 font-medium whitespace-nowrap w-max lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer",
          onDismiss ? "pl-3 pr-2 py-1" : "px-3.5 py-1"
        )}
        style={{
          minHeight: "30px",
          borderRadius: radius,
          color: isAccent ? "var(--lindo-accent)" : "var(--lindo-ink-primary)",
          backgroundColor: "transparent",
          border: "none",
          fontSize: "calc(12.5px * var(--lindo-font-scale-chrome))",
          lineHeight: "18px",
        }}
      >
        <LindoIconSvg spec={arrowSpec} size={13.5} className="shrink-0" />
        <span className="whitespace-nowrap">{label}</span>
        {formattedCount && (
          <span
            className="font-semibold tabular-nums whitespace-nowrap"
            style={{
              color: isAccent ? "var(--lindo-accent)" : "var(--lindo-ink-secondary)",
            }}
          >
            {formattedCount}
          </span>
        )}
      </button>

      {onDismiss && (
        <>
          <span
            aria-hidden="true"
            className="self-stretch my-2 shrink-0"
            style={{
              width: "var(--lindo-hairline-width)",
              backgroundColor: "var(--lindo-hairline-soft)",
            }}
          />
          <button
            type="button"
            aria-label="关闭提示"
            title="关闭提示"
            onClick={onDismiss}
            className="inline-flex items-center justify-center shrink-0 w-7 h-7 mr-1 lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer"
            style={{
              borderRadius: radius,
              color: "var(--lindo-ink-tertiary)",
              backgroundColor: "transparent",
              border: "none",
            }}
          >
            <LindoIconSvg spec={CloseIcon} size={13} />
          </button>
        </>
      )}
    </div>
  );
}
