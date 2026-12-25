import React from "react";
import { LindoDivider } from "../foundations/LindoDivider";
import { cn } from "../utils/cn";

export interface LindoActivityRowProps {
  metaText?: string;
  title: string;
  excerpt?: string;
  /** Optional badges/tags slot rendered as a strict sibling so interactive chips never nest inside buttons. */
  badgesSlot?: React.ReactNode;
  leading?: React.ReactNode;
  /** Strict sibling trailing slot outside the clickable body. */
  trailing?: React.ReactNode;
  unread?: boolean;
  selected?: boolean;
  showDivider?: boolean;
  onClick?: () => void;
  testId?: string;
  className?: string;
}

/**
 * Flat hairline user activity row (`LD-ACTIVITY-ROW`):
 * - Zero boxed cards, 2-line clamped title & excerpt, omits optional metadata without empty gaps
 * - Strict sibling `leading` / `badgesSlot` / `trailing` outside clickable body (ZERO nested buttons!)
 * - Zero `LINDO_ICONS` import (100% tree-shakeable)
 */
export function LindoActivityRow({
  metaText,
  title,
  excerpt,
  badgesSlot,
  leading,
  trailing,
  unread = false,
  selected = false,
  showDivider = true,
  onClick,
  testId,
  className,
}: LindoActivityRowProps): React.ReactElement {
  const rowBg = selected
    ? "var(--lindo-selected-row-bg)"
    : unread
      ? "color-mix(in srgb, var(--lindo-accent) calc(var(--lindo-unread-row-tint-alpha) * 100%), transparent)"
      : "transparent";

  const bodySpans = (
    <>
      {metaText && (
        <span
          className="lindo-text-caption truncate w-full"
          style={{ color: "var(--lindo-ink-tertiary)" }}
        >
          {metaText}
        </span>
      )}
      <span
        className={cn(
          "lindo-text-sub line-clamp-2 w-full",
          unread ? "font-semibold" : "font-medium"
        )}
        style={{ color: "var(--lindo-ink-primary)" }}
      >
        {title}
      </span>
      {excerpt && (
        <span
          className="lindo-text-meta line-clamp-2 w-full"
          style={{ color: "var(--lindo-ink-secondary)" }}
        >
          {excerpt}
        </span>
      )}
    </>
  );

  return (
    <div
      data-testid={testId}
      data-lindo-activity-unread={unread ? "true" : "false"}
      data-lindo-activity-selected={selected ? "true" : "false"}
      className={cn("relative flex flex-col w-full min-w-0", className)}
      style={{ backgroundColor: rowBg }}
    >
      {selected && (
        <span
          aria-hidden="true"
          className="absolute left-0 top-2 bottom-2"
          style={{
            width: "2.5px",
            backgroundColor: "var(--lindo-accent)",
          }}
        />
      )}

      <div
        className={cn(
          "flex gap-3 px-4 py-3 w-full min-w-0",
          metaText || excerpt || badgesSlot ? "items-start" : "items-center"
        )}
      >
        {leading && <div className="shrink-0">{leading}</div>}

        <div className="flex flex-col gap-1.5 min-w-0 flex-1">
          {onClick ? (
            <button
              type="button"
              onClick={onClick}
              className="flex flex-col items-start gap-1 w-full text-left p-0 bg-transparent border-0 lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer"
              style={{ borderRadius: "var(--lindo-radius-xs)" }}
            >
              {bodySpans}
            </button>
          ) : (
            <div className="flex flex-col gap-1 w-full min-w-0">{bodySpans}</div>
          )}

          {badgesSlot && (
            <div className="flex flex-wrap items-center gap-1.5 min-w-0">{badgesSlot}</div>
          )}
        </div>

        {trailing && <div className="shrink-0 flex items-center gap-1">{trailing}</div>}
      </div>

      {showDivider && <LindoDivider soft insetStart={16} />}
    </div>
  );
}
