import React from "react";
import { LindoDivider } from "../foundations/LindoDivider";
import { LindoIcon } from "../foundations/LindoIcon";
import type { LindoIconName } from "../tokens/icons";
import { cn } from "../utils/cn";

export interface LindoListRowProps {
  leading?: React.ReactNode;
  trailing?: React.ReactNode;
  /** Optional shorthand primary title when `children` is omitted. */
  title?: React.ReactNode;
  /** Optional secondary description; when omitted, row centers vertically with tighter rhythm. */
  description?: React.ReactNode;
  align?: "center" | "start";
  dense?: boolean;
  selected?: boolean;
  unread?: boolean;
  showDivider?: boolean;
  dividerInsetStart?: number;
  onClick?: () => void;
  disabled?: boolean;
  testId?: string;
  className?: string;
  children?: React.ReactNode;
}

/**
 * Editorial flat hairline list row — zero boxed cards, zero hover bounce,
 * uniform hover/press layer, optional selected accent rail and subtle unread tint.
 */
export function LindoListRow({
  leading,
  trailing,
  title,
  description,
  align,
  dense = false,
  selected = false,
  unread = false,
  showDivider = true,
  dividerInsetStart = 0,
  onClick,
  disabled = false,
  testId,
  className,
  children,
}: LindoListRowProps): React.ReactElement {
  const bg = selected
    ? "var(--lindo-selected-row-bg)"
    : unread
      ? "var(--lindo-unread-row-bg)"
      : "transparent";
  const hasDescription = description !== undefined && description !== null && description !== "";
  const effectiveAlign = align ?? "center";

  const body =
    children !== undefined ? (
      children
    ) : (
      <div className={cn("flex flex-col min-w-0", hasDescription && "gap-0.5")}>
        {title && (
          <span className="lindo-text-body font-medium truncate" style={{ color: "var(--lindo-ink-primary)" }}>
            {title}
          </span>
        )}
        {hasDescription && (
          <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
            {description}
          </span>
        )}
      </div>
    );

  const content = (
    <>
      {selected && (
        <span
          aria-hidden="true"
          className="absolute left-0 top-2 bottom-2"
          style={{
            width: "2.5px",
            borderRadius: "0 2px 2px 0",
            backgroundColor: "var(--lindo-accent)",
          }}
        />
      )}
      {leading && (
        <div className={cn("shrink-0 flex items-center", effectiveAlign === "start" && "mt-0.5")}>
          {leading}
        </div>
      )}
      <div className="flex-1 min-w-0">{body}</div>
      {trailing && <div className="shrink-0 flex items-center gap-2">{trailing}</div>}
    </>
  );

  const rowClasses = cn(
    "relative flex gap-3 w-full px-4 text-left",
    effectiveAlign === "start" ? "items-start" : "items-center",
    dense ? "py-2" : "py-3"
  );

  return (
    <div className="w-full" data-testid={testId}>
      {onClick ? (
        <button
          type="button"
          disabled={disabled}
          aria-current={selected ? "true" : undefined}
          onClick={onClick}
          className={cn(
            rowClasses,
            "border-0 lindo-interactive lindo-focus-ring",
            disabled ? "opacity-45 cursor-default" : "cursor-pointer",
            className
          )}
          style={{ backgroundColor: bg }}
        >
          {content}
        </button>
      ) : (
        <div className={cn(rowClasses, className)} style={{ backgroundColor: bg }}>
          {content}
        </div>
      )}
      {showDivider && <LindoDivider soft insetStart={dividerInsetStart} />}
    </div>
  );
}

export interface LindoSectionHeaderProps {
  title: string;
  subtitle?: string;
  icon?: LindoIconName;
  count?: number | string;
  action?: React.ReactNode;
  size?: "compact" | "title";
  /** `"compact"` reduces vertical padding for dense settings/account group headers. */
  density?: "default" | "compact";
  showDivider?: boolean;
  testId?: string;
  className?: string;
}

export function LindoSectionHeader({
  title,
  subtitle,
  icon,
  count,
  action,
  size = "compact",
  density = "default",
  showDivider = false,
  testId,
  className,
}: LindoSectionHeaderProps): React.ReactElement {
  const isCompactDensity = density === "compact";
  return (
    <div className={cn("w-full", className)} data-testid={testId} data-lindo-section-density={density}>
      <div
        className={cn(
          "flex justify-between gap-3 px-4",
          isCompactDensity ? "pt-2.5 pb-1" : "pt-4 pb-2",
          subtitle ? "items-start" : "items-center"
        )}
      >
        <div className="flex flex-col gap-0.5 min-w-0">
          <div className="flex items-center gap-2 min-w-0">
            {icon && (
              <LindoIcon
                name={icon}
                size={size === "title" ? 16 : isCompactDensity ? 13 : 14}
                style={{ color: "var(--lindo-accent)" }}
              />
            )}
            <h3
              className={cn(
                "m-0 truncate",
                size === "title"
                  ? "lindo-text-title"
                  : isCompactDensity
                    ? "lindo-text-caption font-semibold uppercase tracking-wide"
                    : "lindo-text-meta font-semibold"
              )}
              style={{
                color:
                  size === "title"
                    ? "var(--lindo-ink-primary)"
                    : isCompactDensity
                      ? "var(--lindo-ink-tertiary)"
                      : "var(--lindo-ink-secondary)",
              }}
            >
              {title}
            </h3>
            {count !== undefined && (
              <span className="lindo-text-caption tabular-nums shrink-0" style={{ color: "var(--lindo-ink-tertiary)" }}>
                {count}
              </span>
            )}
          </div>
          {subtitle && (
            <p className="m-0 lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
              {subtitle}
            </p>
          )}
        </div>
        {action && <div className="shrink-0 flex items-center gap-1.5">{action}</div>}
      </div>
      {showDivider && <LindoDivider soft />}
    </div>
  );
}
