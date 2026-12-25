import React from "react";
import { LindoIcon } from "../foundations/LindoIcon";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import type { LindoIconName } from "../tokens/icons";
import { ChevronRightIcon, LockIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export interface LindoQuickEntryTileProps {
  title: string;
  subtitle?: string;
  icon: LindoIconName;
  badgeText?: string;
  badgeCount?: number;
  locked?: boolean;
  accented?: boolean;
  /** Defaults to `!locked && Boolean(onClick)`. */
  showChevron?: boolean;
  disabled?: boolean;
  onClick?: () => void;
  testId?: string;
  className?: string;
}

/**
 * Compact grid entry tile / Bento card (`LD-QUICK-TILE`):
 * - Clean single-line truncation + optional subtitle, lock/chevron indicator, and badge/count
 * - Merged ARIA label for screen readers; zero `<div>`-in-`<button>`
 */
export function LindoQuickEntryTile({
  title,
  subtitle,
  icon,
  badgeText,
  badgeCount,
  locked = false,
  accented = false,
  showChevron,
  disabled = false,
  onClick,
  testId,
  className,
}: LindoQuickEntryTileProps): React.ReactElement {
  const { density } = useLindoTheme();
  const isLightweight = density === "lightweight";
  const radius = isLightweight ? "0px" : "var(--lindo-radius-sm)";
  const badgeRadius = isLightweight ? "0px" : "var(--lindo-radius-pill)";

  const hasCount = typeof badgeCount === "number" && Number.isFinite(badgeCount) && badgeCount > 0;
  const formattedCount = hasCount
    ? Math.floor(badgeCount!) > 99
      ? "99+"
      : String(Math.floor(badgeCount!))
    : null;
  const resolvedChevron = showChevron ?? (!locked && Boolean(onClick));

  const ariaParts = [title];
  if (subtitle) ariaParts.push(subtitle);
  if (badgeText) ariaParts.push(badgeText);
  if (formattedCount) ariaParts.push(`${formattedCount} 项`);
  if (locked) ariaParts.push("已锁定");
  const mergedAriaLabel = ariaParts.join("，");

  const surfaceStyle: React.CSSProperties = {
    minWidth: "44px",
    minHeight: subtitle ? "62px" : "48px",
    borderRadius: radius,
    backgroundColor: accented ? "var(--lindo-active-chip-bg)" : "var(--lindo-subtle-surface)",
    border: accented
      ? "var(--lindo-hairline-width) solid color-mix(in srgb, var(--lindo-accent) 36%, var(--lindo-hairline))"
      : "var(--lindo-hairline-width) solid var(--lindo-hairline)",
    color: "var(--lindo-ink-primary)",
  };

  const innerContent = (
    <>
      <span className="flex items-center justify-between gap-2 w-full min-w-0">
        <span
          className="inline-flex items-center justify-center shrink-0"
          style={{
            color: accented ? "var(--lindo-accent)" : "var(--lindo-ink-secondary)",
          }}
        >
          <LindoIcon name={icon} size={18} />
        </span>

        <span className="inline-flex items-center gap-1 shrink-0">
          {badgeText && (
            <span
              className="inline-flex items-center px-1.5 py-0.5 lindo-text-caption font-medium whitespace-nowrap"
              style={{
                borderRadius: isLightweight ? "0px" : "var(--lindo-radius-xs)",
                backgroundColor: "var(--lindo-card-surface)",
                color: accented ? "var(--lindo-accent)" : "var(--lindo-ink-secondary)",
              }}
            >
              {badgeText}
            </span>
          )}
          {formattedCount && (
            <span
              aria-hidden={onClick ? "true" : undefined}
              className="inline-flex items-center justify-center px-1.5 font-semibold tabular-nums whitespace-nowrap"
              style={{
                minWidth: "18px",
                height: "18px",
                fontSize: "11px",
                lineHeight: "14px",
                borderRadius: badgeRadius,
                backgroundColor: "var(--lindo-unread-badge-bg)",
                color: "var(--lindo-unread-badge-fg)",
              }}
            >
              {formattedCount}
              {!onClick && <span className="sr-only"> 项</span>}
            </span>
          )}
          {locked ? (
            <>
              <LindoIconSvg
                spec={LockIcon}
                size={13}
                style={{ color: "var(--lindo-ink-tertiary)" }}
              />
              {!onClick && <span className="sr-only">已锁定</span>}
            </>
          ) : resolvedChevron ? (
            <LindoIconSvg
              spec={ChevronRightIcon}
              size={14}
              style={{ color: "var(--lindo-ink-tertiary)" }}
            />
          ) : null}
        </span>
      </span>

      <span className="flex flex-col items-start gap-0.5 w-full min-w-0">
        <span
          className="lindo-text-sub font-semibold truncate w-full text-left"
          style={{ color: accented ? "var(--lindo-active-chip-fg)" : "var(--lindo-ink-primary)" }}
        >
          {title}
        </span>
        {subtitle && (
          <span
            className="lindo-text-caption truncate w-full text-left"
            style={{ color: "var(--lindo-ink-secondary)" }}
          >
            {subtitle}
          </span>
        )}
      </span>
    </>
  );

  if (onClick) {
    return (
      <button
        type="button"
        disabled={disabled}
        aria-label={mergedAriaLabel}
        data-testid={testId}
        data-lindo-quick-tile-accented={accented ? "true" : "false"}
        data-lindo-quick-tile-locked={locked ? "true" : "false"}
        onClick={() => {
          if (!disabled) onClick();
        }}
        className={cn(
          "flex flex-col justify-between gap-2 p-3 w-full text-left lindo-interactive lindo-focus-ring lindo-touch-target",
          disabled ? "opacity-45 cursor-default" : "cursor-pointer",
          className
        )}
        style={surfaceStyle}
      >
        {innerContent}
      </button>
    );
  }

  return (
    <div
      data-testid={testId}
      data-lindo-quick-tile-accented={accented ? "true" : "false"}
      data-lindo-quick-tile-locked={locked ? "true" : "false"}
      className={cn("flex flex-col justify-between gap-2 p-3 w-full", className)}
      style={surfaceStyle}
    >
      {innerContent}
    </div>
  );
}
