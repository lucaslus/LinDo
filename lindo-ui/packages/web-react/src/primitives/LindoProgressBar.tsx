import React from "react";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { cn } from "../utils/cn";

export type LindoProgressTone = "accent" | "success" | "warning" | "danger" | "neutral";

export interface LindoProgressBarProps {
  /** Determinate fraction in `[0, 1]`; `null` or `undefined` renders indeterminate linear motion. */
  progress?: number | null;
  /** Bar track height in pixels (default `4`). */
  height?: number;
  tone?: LindoProgressTone;
  /** Optional leading label displayed above the track and used as `aria-label`. */
  label?: string;
  /** Shows `tabular-nums` percentage when determinate. */
  showPercent?: boolean;
  /** Toggle smooth transition / indeterminate sweep (inherits `components.loading.animated`, overridden by `reduceMotion`). */
  animated?: boolean;
  testId?: string;
  className?: string;
}

function toneFillVar(tone: LindoProgressTone): string {
  switch (tone) {
    case "success":
      return "var(--lindo-success)";
    case "warning":
      return "var(--lindo-warning)";
    case "danger":
      return "var(--lindo-danger)";
    case "neutral":
      return "var(--lindo-ink-secondary)";
    case "accent":
    default:
      return "var(--lindo-accent)";
  }
}

/**
 * Unified determinate & indeterminate linear progress bar (`LD-PROGRESS`):
 * Replaces ad-hoc update download, upload, poll, and sync progress indicators across Lindo.
 * Zero `LINDO_ICONS` import (pure CSS/DOM, 100% tree-shakeable).
 */
export function LindoProgressBar({
  progress,
  height = 4,
  tone = "accent",
  label,
  showPercent = false,
  animated,
  testId,
  className,
}: LindoProgressBarProps): React.ReactElement {
  const { density, reduceMotion, components } = useLindoTheme();
  const shouldAnimate = (animated ?? components.loading?.animated ?? true) && !reduceMotion;
  const isDeterminate = typeof progress === "number" && Number.isFinite(progress);
  const clamped = isDeterminate ? Math.max(0, Math.min(1, progress)) : 0;
  const pct = Math.round(clamped * 100);
  const radius = density === "lightweight" ? "0px" : "var(--lindo-radius-pill)";
  const fillColor = toneFillVar(tone);
  const showHeader = Boolean(label || (showPercent && isDeterminate));

  return (
    <div
      data-testid={testId}
      data-lindo-progress-mode={isDeterminate ? "determinate" : "indeterminate"}
      data-lindo-tone={tone}
      data-lindo-animated={shouldAnimate ? "true" : "false"}
      className={cn("flex flex-col gap-1.5 w-full min-w-0", className)}
    >
      {showHeader && (
        <div className="flex items-center justify-between gap-2 min-w-0">
          {label ? (
            <span className="lindo-text-caption truncate" style={{ color: "var(--lindo-ink-secondary)" }}>
              {label}
            </span>
          ) : (
            <span />
          )}
          {showPercent && isDeterminate && (
            <span
              className="lindo-text-caption font-medium tabular-nums shrink-0"
              style={{ color: "var(--lindo-ink-primary)" }}
            >
              {pct}%
            </span>
          )}
        </div>
      )}

      <div
        role="progressbar"
        aria-label={label ?? "进度"}
        aria-valuemin={0}
        aria-valuemax={100}
        aria-valuenow={isDeterminate ? pct : undefined}
        className="w-full overflow-hidden"
        style={{
          height: `${Math.max(2, height)}px`,
          borderRadius: radius,
          backgroundColor: "var(--lindo-subtle-surface)",
        }}
      >
        {isDeterminate ? (
          <div
            className={cn("h-full", shouldAnimate && "transition-[width] duration-150 ease-out")}
            style={{
              width: `${pct}%`,
              borderRadius: radius,
              backgroundColor: fillColor,
            }}
          />
        ) : (
          <div
            className={cn(
              "h-full",
              shouldAnimate ? "w-[36%] lindo-progress-indeterminate" : "w-[36%] mx-auto opacity-75"
            )}
            style={{
              borderRadius: radius,
              backgroundColor: fillColor,
            }}
          />
        )}
      </div>
    </div>
  );
}
