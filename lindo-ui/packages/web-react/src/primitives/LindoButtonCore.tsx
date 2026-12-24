import React from "react";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import type { LindoIconSpec } from "../tokens/icons";
import { cn } from "../utils/cn";
import { LindoSpinner } from "./LindoFeedbackPrimitives";

export type LindoButtonVariant = "primary" | "tonal" | "ghost" | "danger" | "dangerSolid";
export type LindoButtonSize = "sm" | "md";

export interface LindoButtonBaseProps extends React.ButtonHTMLAttributes<HTMLButtonElement> {
  ref?: React.Ref<HTMLButtonElement>;
  variant?: LindoButtonVariant;
  size?: LindoButtonSize;
  leadingNode?: React.ReactNode;
  trailingNode?: React.ReactNode;
  loading?: boolean;
  fullWidth?: boolean;
  testId?: string;
}

/**
 * Zero-icon-table button core (does NOT import `LINDO_ICONS`) so fixed-icon components
 * like `LindoLoadStateFooter`, `LindoLoadFailure`, `LindoExternalLinkDialog`, etc. tree-shake cleanly.
 */
export function LindoButtonBase({
  ref,
  variant = "tonal",
  size = "md",
  leadingNode,
  trailingNode,
  loading = false,
  fullWidth = false,
  testId,
  disabled,
  type = "button",
  className,
  style,
  children,
  ...rest
}: LindoButtonBaseProps): React.ReactElement {
  const isDisabled = Boolean(disabled || loading);

  const variantStyle: React.CSSProperties =
    variant === "primary"
      ? {
          backgroundColor: "var(--lindo-publish-bg)",
          color: "var(--lindo-publish-fg)",
          border: "var(--lindo-hairline-width) solid transparent",
        }
      : variant === "danger"
        ? {
            backgroundColor: "var(--lindo-danger-bg)",
            color: "var(--lindo-danger)",
            border: "var(--lindo-hairline-width) solid var(--lindo-danger-border)",
          }
        : variant === "dangerSolid"
          ? {
              backgroundColor: "var(--lindo-danger)",
              color: "var(--lindo-on-danger)",
              border: "var(--lindo-hairline-width) solid transparent",
            }
          : variant === "ghost"
            ? {
                backgroundColor: "transparent",
                color: "var(--lindo-ink-primary)",
                border: "var(--lindo-hairline-width) solid transparent",
              }
            : {
                backgroundColor: "var(--lindo-subtle-surface)",
                color: "var(--lindo-ink-primary)",
                border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
              };

  return (
    <button
      ref={ref}
      type={type}
      disabled={isDisabled}
      aria-busy={loading || undefined}
      data-testid={testId}
      className={cn(
        "inline-flex items-center justify-center gap-1.5 font-medium whitespace-nowrap select-none lindo-focus-ring lindo-touch-target",
        variant === "ghost" || variant === "tonal" ? "lindo-interactive" : "transition-opacity duration-150",
        fullWidth && "w-full",
        isDisabled ? "opacity-45 cursor-default" : "cursor-pointer hover:opacity-92",
        className
      )}
      style={{
        minHeight: size === "sm" ? "32px" : "36px",
        padding: size === "sm" ? "0 11px" : "0 14px",
        borderRadius: "var(--lindo-radius-xs)",
        fontSize: "calc(13.5px * var(--lindo-font-scale-chrome))",
        lineHeight: "18px",
        ...variantStyle,
        ...style,
      }}
      {...rest}
    >
      {loading ? <LindoSpinner size={14} /> : leadingNode ?? null}
      <span className="truncate">{children}</span>
      {!loading ? trailingNode ?? null : null}
    </button>
  );
}

export interface LindoIconSvgButtonProps extends React.ButtonHTMLAttributes<HTMLButtonElement> {
  ref?: React.Ref<HTMLButtonElement>;
  iconSpec: LindoIconSpec;
  label: string;
  size?: "sm" | "md";
  tone?: "default" | "accent" | "danger";
  active?: boolean;
  testId?: string;
}

/** Zero-icon-table icon button rendering a single tree-shakeable `LindoIconSpec`. */
export function LindoIconSvgButton({
  ref,
  iconSpec,
  label,
  size = "md",
  tone = "default",
  active = false,
  testId,
  disabled,
  type = "button",
  className,
  style,
  ...rest
}: LindoIconSvgButtonProps): React.ReactElement {
  const dim = size === "sm" ? 32 : 36;
  const color =
    tone === "danger"
      ? "var(--lindo-danger)"
      : active || tone === "accent"
        ? "var(--lindo-accent)"
        : "var(--lindo-ink-secondary)";

  return (
    <button
      ref={ref}
      type={type}
      disabled={disabled}
      aria-label={label}
      title={label}
      data-testid={testId}
      className={cn(
        "inline-flex items-center justify-center shrink-0 lindo-interactive lindo-focus-ring lindo-touch-target select-none",
        disabled ? "opacity-45 cursor-default" : "cursor-pointer",
        className
      )}
      style={{
        minWidth: `${dim}px`,
        minHeight: `${dim}px`,
        borderRadius: "var(--lindo-radius-xs)",
        color,
        backgroundColor: active ? "var(--lindo-active-chip-bg)" : "transparent",
        border: "none",
        ...style,
      }}
      {...rest}
    >
      <LindoIconSvg spec={iconSpec} size={size === "sm" ? 15 : 16} />
    </button>
  );
}
