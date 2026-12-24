import React from "react";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { CheckIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export interface LindoSwitchProps {
  checked: boolean;
  onChange: (next: boolean) => void;
  /** Accessible label; when `showLabel` is true (or `description` is provided), also rendered visually. */
  label?: React.ReactNode;
  ariaLabel?: string;
  description?: React.ReactNode;
  /** Set true to display `label` alongside the switch; defaults to false when only `label` is a string used as aria-label. */
  showLabel?: boolean;
  labelPosition?: "start" | "end";
  size?: "sm" | "md";
  disabled?: boolean;
  testId?: string;
  className?: string;
}

export function LindoSwitch({
  checked,
  onChange,
  label,
  ariaLabel,
  description,
  showLabel,
  labelPosition = "end",
  size = "md",
  disabled = false,
  testId,
  className,
}: LindoSwitchProps): React.ReactElement {
  const hasDescription = description !== undefined && description !== null && description !== "";
  const renderText = Boolean(showLabel || hasDescription);
  const accessibleName = ariaLabel ?? (typeof label === "string" ? label : undefined);
  const trackW = size === "sm" ? 32 : 38;
  const trackH = size === "sm" ? 18 : 22;
  const thumbSize = size === "sm" ? 14 : 18;
  const travel = trackW - thumbSize - 4;

  const track = (
    <span
      aria-hidden="true"
      className={cn(
        "relative inline-flex items-center shrink-0 p-0.5 transition-colors duration-150",
        renderText && hasDescription && "mt-0.5"
      )}
      style={{
        width: `${trackW}px`,
        height: `${trackH}px`,
        borderRadius: "var(--lindo-radius-pill)",
        backgroundColor: checked ? "var(--lindo-accent)" : "var(--lindo-tonal-pill)",
      }}
    >
      <span
        className="block transition-transform duration-150"
        style={{
          width: `${thumbSize}px`,
          height: `${thumbSize}px`,
          borderRadius: "var(--lindo-radius-pill)",
          backgroundColor: checked ? "var(--lindo-publish-fg)" : "var(--lindo-elevated-surface)",
          transform: checked ? `translateX(${travel}px)` : "translateX(0px)",
        }}
      />
    </span>
  );

  if (!renderText) {
    return (
      <button
        type="button"
        role="switch"
        aria-checked={checked}
        aria-label={accessibleName}
        data-testid={testId}
        disabled={disabled}
        onClick={() => !disabled && onChange(!checked)}
        className={cn(
          "inline-flex items-center justify-center shrink-0 p-1 bg-transparent border-0 lindo-focus-ring lindo-touch-target",
          disabled ? "opacity-45 cursor-default" : "cursor-pointer",
          className
        )}
        style={{ minHeight: "32px", borderRadius: "var(--lindo-radius-pill)" }}
      >
        {track}
      </button>
    );
  }

  return (
    <button
      type="button"
      role="switch"
      aria-checked={checked}
      aria-label={accessibleName}
      data-testid={testId}
      disabled={disabled}
      onClick={() => !disabled && onChange(!checked)}
      className={cn(
        "inline-flex gap-2.5 text-left bg-transparent border-0 p-1 lindo-focus-ring lindo-touch-target select-none",
        hasDescription ? "items-start" : "items-center",
        labelPosition === "start" && "flex-row-reverse justify-between",
        disabled ? "opacity-45 cursor-default" : "cursor-pointer",
        className
      )}
      style={{ minHeight: "32px", borderRadius: "var(--lindo-radius-xs)" }}
    >
      {track}
      <span className={cn("flex flex-col min-w-0", hasDescription && "gap-0.5")}>
        {label && (
          <span className="lindo-text-sub" style={{ color: "var(--lindo-ink-primary)" }}>
            {label}
          </span>
        )}
        {hasDescription && (
          <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
            {description}
          </span>
        )}
      </span>
    </button>
  );
}

export interface LindoCheckboxProps {
  checked: boolean;
  onChange: (next: boolean) => void;
  /** Optional visible label; omit for standalone table/row checkboxes (provide `ariaLabel`). */
  label?: React.ReactNode;
  ariaLabel?: string;
  /** Optional secondary description. When omitted, indicator & label center vertically. */
  description?: React.ReactNode;
  indeterminate?: boolean;
  disabled?: boolean;
  testId?: string;
  className?: string;
}

/** Custom accessible checkbox — never exposes raw unstyled browser <input type="checkbox">. */
export function LindoCheckbox({
  checked,
  onChange,
  label,
  ariaLabel,
  description,
  indeterminate = false,
  disabled = false,
  testId,
  className,
}: LindoCheckboxProps): React.ReactElement {
  const hasDescription = description !== undefined && description !== null && description !== "";
  const filled = checked || indeterminate;

  return (
    <button
      type="button"
      role="checkbox"
      aria-checked={indeterminate ? "mixed" : checked}
      aria-label={ariaLabel ?? (typeof label === "string" ? label : undefined)}
      data-testid={testId}
      disabled={disabled}
      onClick={() => !disabled && onChange(!checked)}
      className={cn(
        "inline-flex gap-2.5 text-left bg-transparent border-0 p-1 lindo-focus-ring lindo-touch-target select-none",
        hasDescription ? "items-start" : "items-center",
        disabled ? "opacity-45 cursor-default" : "cursor-pointer",
        className
      )}
      style={{ minHeight: "32px", borderRadius: "var(--lindo-radius-xs)" }}
    >
      <span
        aria-hidden="true"
        className={cn(
          "inline-flex items-center justify-center shrink-0 transition-colors duration-150",
          hasDescription && "mt-0.5"
        )}
        style={{
          width: "17px",
          height: "17px",
          borderRadius: "var(--lindo-radius-xs)",
          backgroundColor: filled ? "var(--lindo-accent)" : "var(--lindo-subtle-surface)",
          color: "var(--lindo-publish-fg)",
          border: filled
            ? "1.25px solid var(--lindo-accent)"
            : "1.25px solid var(--lindo-ink-tertiary)",
        }}
      >
        {indeterminate ? (
          <span style={{ width: "9px", height: "1.8px", backgroundColor: "currentColor", borderRadius: "1px" }} />
        ) : checked ? (
          <LindoIconSvg spec={CheckIcon} size={12} />
        ) : null}
      </span>
      {(label || hasDescription) && (
        <span className={cn("flex flex-col min-w-0", hasDescription && "gap-0.5")}>
          {label && (
            <span className="lindo-text-sub" style={{ color: "var(--lindo-ink-primary)" }}>
              {label}
            </span>
          )}
          {hasDescription && (
            <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
              {description}
            </span>
          )}
        </span>
      )}
    </button>
  );
}
