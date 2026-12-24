import React from "react";
import { cn } from "../utils/cn";

export interface LindoSpinnerProps {
  size?: number;
  label?: string;
  className?: string;
}

/** Pure linear spinner — never place mascots or bounce animations inside inline loaders. */
export function LindoSpinner({
  size = 16,
  label = "加载中",
  className,
}: LindoSpinnerProps): React.ReactElement {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      role="status"
      aria-label={label}
      className={cn("lindo-spin shrink-0 inline-block", className)}
    >
      <circle
        cx="12"
        cy="12"
        r="9"
        stroke="currentColor"
        strokeOpacity="0.22"
        strokeWidth="2.2"
      />
      <path
        d="M21 12a9 9 0 0 0-9-9"
        stroke="currentColor"
        strokeWidth="2.2"
        strokeLinecap="round"
      />
    </svg>
  );
}

export interface LindoSkeletonProps {
  width?: number | string;
  height?: number | string;
  rounded?: "none" | "xs" | "sm" | "pill";
  className?: string;
}

export function LindoSkeleton({
  width = "100%",
  height = 14,
  rounded = "xs",
  className,
}: LindoSkeletonProps): React.ReactElement {
  const radiusVar =
    rounded === "none"
      ? "var(--lindo-radius-none)"
      : rounded === "pill"
        ? "var(--lindo-radius-pill)"
        : rounded === "sm"
          ? "var(--lindo-radius-sm)"
          : "var(--lindo-radius-xs)";
  return (
    <span
      aria-hidden="true"
      className={cn("block shrink-0", className)}
      style={{
        width,
        height,
        borderRadius: radiusVar,
        backgroundColor: "var(--lindo-subtle-surface)",
      }}
    />
  );
}

export interface LindoKbdProps {
  children: React.ReactNode;
  className?: string;
}

export function LindoKbd({ children, className }: LindoKbdProps): React.ReactElement {
  return (
    <kbd
      className={cn("inline-flex items-center justify-center px-1.5 py-0.5 select-none whitespace-nowrap", className)}
      style={{
        fontFamily: "var(--lindo-font-mono)",
        fontSize: "11.5px",
        lineHeight: "14px",
        color: "var(--lindo-ink-secondary)",
        backgroundColor: "var(--lindo-subtle-surface)",
        border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
        borderRadius: "var(--lindo-radius-xs)",
      }}
    >
      {children}
    </kbd>
  );
}
