import React from "react";
import { LindoIcon } from "../foundations/LindoIcon";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import type { LindoIconName } from "../tokens/icons";
import { CheckIcon, CloseIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export type LindoBadgeKind = "dot" | "count" | "trustLevel" | "semantic";
export type LindoBadgeTone = "neutral" | "accent" | "success" | "warning" | "danger" | "info";

export interface LindoBadgeProps {
  kind?: LindoBadgeKind;
  tone?: LindoBadgeTone;
  count?: number;
  /** Maximum count before formatting as `"{maxCount}+"` (default `99`). */
  maxCount?: number;
  level?: number;
  ariaLabel?: string;
  testId?: string;
  children?: React.ReactNode;
  className?: string;
}

export function LindoBadge({
  kind = "semantic",
  tone = "neutral",
  count,
  maxCount = 99,
  level,
  ariaLabel,
  testId,
  children,
  className,
}: LindoBadgeProps): React.ReactElement {
  if (kind === "dot") {
    return (
      <span
        aria-label={ariaLabel ?? "未读"}
        data-testid={testId}
        className={cn("inline-block shrink-0", className)}
        style={{
          width: "7px",
          height: "7px",
          borderRadius: "var(--lindo-radius-pill)",
          backgroundColor: tone === "accent" ? "var(--lindo-accent)" : "var(--lindo-unread-dot)",
        }}
      />
    );
  }

  if (kind === "count") {
    const n = Math.max(0, Math.floor(count ?? 0));
    const cap = Math.max(1, Math.floor(maxCount));
    const text = n > cap ? `${cap}+` : String(n);
    return (
      <span
        aria-label={ariaLabel ?? `${n} 条未读`}
        data-testid={testId}
        className={cn("inline-flex items-center justify-center font-semibold tabular-nums whitespace-nowrap", className)}
        style={{
          minWidth: "18px",
          height: "18px",
          padding: "0 5px",
          borderRadius: "var(--lindo-radius-pill)",
          fontSize: "11.5px",
          lineHeight: "14px",
          backgroundColor: "var(--lindo-unread-badge-bg)",
          color: "var(--lindo-unread-badge-fg)",
        }}
      >
        {text}
      </span>
    );
  }

  if (kind === "trustLevel") {
    const lvl = Math.max(0, Math.floor(level ?? 0));
    const formatted = `Lv.${lvl}`;
    return (
      <span
        aria-label={ariaLabel ?? `信任等级 ${formatted}`}
        data-testid={testId}
        className={cn("inline-flex items-center px-1.5 py-0.5 lindo-text-caption tabular-nums whitespace-nowrap", className)}
        style={{
          borderRadius: "var(--lindo-radius-xs)",
          backgroundColor: "var(--lindo-subtle-surface)",
          color: "var(--lindo-ink-secondary)",
          border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
        }}
      >
        {formatted}
      </span>
    );
  }

  const toneStyle: React.CSSProperties =
    tone === "accent"
      ? { backgroundColor: "var(--lindo-active-chip-bg)", color: "var(--lindo-active-chip-fg)" }
      : tone === "success"
        ? { backgroundColor: "var(--lindo-success-bg)", color: "var(--lindo-success)" }
        : tone === "warning"
          ? { backgroundColor: "var(--lindo-warning-bg)", color: "var(--lindo-warning)" }
          : tone === "danger"
            ? { backgroundColor: "var(--lindo-danger-bg)", color: "var(--lindo-danger)" }
            : tone === "info"
              ? { backgroundColor: "var(--lindo-info-bg)", color: "var(--lindo-info)" }
              : {
                  backgroundColor: "var(--lindo-subtle-surface)",
                  color: "var(--lindo-ink-secondary)",
                };

  return (
    <span
      aria-label={ariaLabel}
      data-testid={testId}
      className={cn("inline-flex items-center gap-1 px-1.5 py-0.5 lindo-text-caption whitespace-nowrap", className)}
      style={{
        borderRadius: "var(--lindo-radius-xs)",
        ...toneStyle,
      }}
    >
      {children}
    </span>
  );
}

export interface LindoChipProps {
  children: React.ReactNode;
  icon?: LindoIconName;
  /** Optional 6px leading semantic/category color dot rendered before the label. */
  dotColor?: string;
  selected?: boolean;
  showCheckWhenSelected?: boolean;
  onClick?: () => void;
  onRemove?: () => void;
  removeLabel?: string;
  disabled?: boolean;
  testId?: string;
  className?: string;
}

export function LindoChip({
  children,
  icon,
  dotColor,
  selected = false,
  showCheckWhenSelected = false,
  onClick,
  onRemove,
  removeLabel = "移除",
  disabled = false,
  testId,
  className,
}: LindoChipProps): React.ReactElement {
  const interactive = Boolean(onClick) && !disabled;
  const baseStyle: React.CSSProperties = {
    borderRadius: "var(--lindo-radius-xs)",
    backgroundColor: selected ? "var(--lindo-active-chip-bg)" : "var(--lindo-subtle-surface)",
    color: selected ? "var(--lindo-active-chip-fg)" : "var(--lindo-ink-secondary)",
    border: selected
      ? "var(--lindo-hairline-width) solid color-mix(in srgb, var(--lindo-accent) 34%, transparent)"
      : "var(--lindo-hairline-width) solid var(--lindo-hairline)",
    minHeight: "28px",
  };

  const dotNode = dotColor ? (
    <span
      aria-hidden="true"
      data-lindo-chip-dot="true"
      className="inline-block shrink-0"
      style={{
        width: "6px",
        height: "6px",
        borderRadius: "var(--lindo-radius-pill)",
        backgroundColor: dotColor,
      }}
    />
  ) : null;

  if (onRemove) {
    return (
      <span
        data-testid={testId}
        className={cn(
          "inline-flex items-center gap-1 pl-2 pr-1 lindo-text-caption whitespace-nowrap max-w-full",
          disabled && "opacity-45",
          className
        )}
        style={baseStyle}
      >
        {onClick ? (
          <button
            type="button"
            disabled={disabled}
            onClick={onClick}
            className="inline-flex items-center gap-1 bg-transparent border-0 p-0 text-inherit cursor-pointer lindo-focus-ring lindo-touch-target min-w-0"
          >
            {dotNode}
            {icon && <LindoIcon name={icon} size={12} />}
            <span className="truncate">{children}</span>
          </button>
        ) : (
          <span className="inline-flex items-center gap-1 min-w-0">
            {dotNode}
            {icon && <LindoIcon name={icon} size={12} />}
            <span className="truncate">{children}</span>
          </span>
        )}
        <button
          type="button"
          disabled={disabled}
          aria-label={removeLabel}
          onClick={(e) => {
            e.stopPropagation();
            onRemove();
          }}
          className="inline-flex items-center justify-center w-6 h-6 border-0 bg-transparent text-inherit opacity-75 hover:opacity-100 cursor-pointer lindo-focus-ring lindo-touch-target"
          style={{ borderRadius: "var(--lindo-radius-xs)" }}
        >
          <LindoIconSvg spec={CloseIcon} size={11} />
        </button>
      </span>
    );
  }

  if (onClick) {
    return (
      <button
        type="button"
        disabled={disabled}
        data-testid={testId}
        aria-pressed={selected}
        onClick={onClick}
        className={cn(
          "inline-flex items-center gap-1 px-2.5 py-0.5 lindo-text-caption whitespace-nowrap min-w-0 overflow-hidden lindo-focus-ring lindo-touch-target",
          interactive ? "cursor-pointer lindo-interactive" : "cursor-default",
          disabled && "opacity-45",
          className
        )}
        style={baseStyle}
      >
        {selected && showCheckWhenSelected ? (
          <LindoIconSvg spec={CheckIcon} size={12} />
        ) : dotNode ? (
          dotNode
        ) : icon ? (
          <LindoIcon name={icon} size={12} />
        ) : null}
        <span className="truncate">{children}</span>
      </button>
    );
  }

  return (
    <span
      data-testid={testId}
      className={cn("inline-flex items-center gap-1 px-2 py-0.5 lindo-text-caption whitespace-nowrap min-w-0", className)}
      style={baseStyle}
    >
      {dotNode}
      {icon && <LindoIcon name={icon} size={12} />}
      <span className="truncate">{children}</span>
    </span>
  );
}
