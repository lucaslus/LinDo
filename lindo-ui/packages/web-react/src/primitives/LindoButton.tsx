import React from "react";
import { LindoIcon } from "../foundations/LindoIcon";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import type { LindoIconName, LindoIconSpec } from "../tokens/icons";
import { cn } from "../utils/cn";
import { LindoButtonBase, type LindoButtonSize, type LindoButtonVariant } from "./LindoButtonCore";

export type { LindoButtonSize, LindoButtonVariant };

export interface LindoButtonProps extends React.ButtonHTMLAttributes<HTMLButtonElement> {
  ref?: React.Ref<HTMLButtonElement>;
  variant?: LindoButtonVariant;
  size?: LindoButtonSize;
  leadingIcon?: LindoIconName | LindoIconSpec;
  trailingIcon?: LindoIconName | LindoIconSpec;
  loading?: boolean;
  fullWidth?: boolean;
  testId?: string;
}

function renderIconInput(icon: LindoIconName | LindoIconSpec | undefined, size: number): React.ReactNode {
  if (!icon) return null;
  if (typeof icon === "string") return <LindoIcon name={icon} size={size} />;
  return <LindoIconSvg spec={icon} size={size} />;
}

export function LindoButton({
  leadingIcon,
  trailingIcon,
  ...rest
}: LindoButtonProps): React.ReactElement {
  return (
    <LindoButtonBase
      leadingNode={renderIconInput(leadingIcon, 15)}
      trailingNode={renderIconInput(trailingIcon, 15)}
      {...rest}
    />
  );
}

export interface LindoIconButtonProps extends React.ButtonHTMLAttributes<HTMLButtonElement> {
  ref?: React.Ref<HTMLButtonElement>;
  icon: LindoIconName | LindoIconSpec;
  label: string;
  size?: "sm" | "md";
  tone?: "default" | "accent" | "danger";
  active?: boolean;
  testId?: string;
}

export function LindoIconButton({
  ref,
  icon,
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
}: LindoIconButtonProps): React.ReactElement {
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
      {renderIconInput(icon, size === "sm" ? 15 : 16)}
    </button>
  );
}
