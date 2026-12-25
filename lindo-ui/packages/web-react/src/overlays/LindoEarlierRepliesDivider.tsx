import React, { useEffect, useState } from "react";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { LindoButtonBase } from "../primitives/LindoButtonCore";
import { LindoSpinner } from "../primitives/LindoFeedbackPrimitives";
import { AlertTriangleIcon, ChevronUpIcon, RefreshIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export type LindoEarlierRepliesState = "idle" | "loading" | "error";

export interface LindoEarlierRepliesDividerProps {
  state?: LindoEarlierRepliesState;
  label?: string;
  loadingLabel?: string;
  errorText?: string;
  retryLabel?: string;
  /** Optional count of unloaded earlier replies (`> 0`, formatted with `tabular-nums`). */
  remainingCount?: number;
  /** Anti-flash delay in ms before showing the loading spinner (default `140`). */
  delayMs?: number;
  onLoadEarlier?: () => void;
  onRetry?: () => void;
  testId?: string;
  className?: string;
}

/**
 * Stream-top earlier replies divider (`LD-EARLIER-DIVIDER`):
 * - Cancellable `140ms` anti-flash delay when entering `"loading"` (prevents fast-load flicker)
 * - Semantic error state with strict sibling retry button; zero `LINDO_ICONS` import
 */
export function LindoEarlierRepliesDivider({
  state = "idle",
  label = "加载更早回复",
  loadingLabel = "正在加载更早回复…",
  errorText = "加载更早回复失败",
  retryLabel = "重试",
  remainingCount,
  delayMs = 140,
  onLoadEarlier,
  onRetry,
  testId,
  className,
}: LindoEarlierRepliesDividerProps): React.ReactElement {
  const { density } = useLindoTheme();
  const [showSpinner, setShowSpinner] = useState(state === "loading" && delayMs <= 0);

  useEffect(() => {
    if (state !== "loading") {
      setShowSpinner(false);
      return;
    }
    if (delayMs <= 0) {
      setShowSpinner(true);
      return;
    }
    setShowSpinner(false);
    const timer = setTimeout(() => {
      setShowSpinner(true);
    }, delayMs);
    return () => {
      clearTimeout(timer);
    };
  }, [state, delayMs]);

  const isLightweight = density === "lightweight";
  const pillRadius = isLightweight ? "0px" : "var(--lindo-radius-pill)";
  const hasCount =
    typeof remainingCount === "number" &&
    Number.isFinite(remainingCount) &&
    remainingCount > 0;

  return (
    <div
      data-testid={testId}
      data-lindo-earlier-state={state}
      data-lindo-earlier-spinner={showSpinner ? "true" : "false"}
      className={cn("flex items-center gap-3 w-full py-2 px-3", className)}
    >
      <span
        aria-hidden="true"
        className="flex-1"
        style={{
          height: "var(--lindo-hairline-width)",
          backgroundColor: "var(--lindo-hairline-soft)",
        }}
      />

      {state === "error" ? (
        <div
          role="alert"
          className="inline-flex flex-wrap items-center justify-center gap-2 px-3 py-1"
          style={{
            borderRadius: pillRadius,
            backgroundColor: "var(--lindo-subtle-surface)",
            border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
          }}
        >
          <span
            className="inline-flex items-center gap-1 lindo-text-caption whitespace-nowrap"
            style={{ color: "var(--lindo-danger)" }}
          >
            <LindoIconSvg spec={AlertTriangleIcon} size={13} />
            <span>{errorText}</span>
          </span>
          {onRetry && (
            <LindoButtonBase
              size="sm"
              variant="ghost"
              leadingNode={<LindoIconSvg spec={RefreshIcon} size={12} />}
              onClick={onRetry}
            >
              {retryLabel}
            </LindoButtonBase>
          )}
        </div>
      ) : state === "loading" && showSpinner ? (
        <div
          role="status"
          aria-live="polite"
          className="inline-flex items-center gap-1.5 px-3 py-1.5 lindo-text-caption whitespace-nowrap w-max"
          style={{
            minHeight: "32px",
            borderRadius: pillRadius,
            backgroundColor: "var(--lindo-subtle-surface)",
            color: "var(--lindo-ink-secondary)",
            border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
          }}
        >
          <LindoSpinner size={13} label={loadingLabel} />
          <span>{loadingLabel}</span>
        </div>
      ) : (
        <button
          type="button"
          disabled={state === "loading" || !onLoadEarlier}
          aria-busy={state === "loading" || undefined}
          onClick={() => {
            if (state === "idle") onLoadEarlier?.();
          }}
          className={cn(
            "inline-flex items-center gap-1.5 px-3 py-1.5 lindo-text-caption font-medium whitespace-nowrap w-max lindo-interactive lindo-focus-ring lindo-touch-target",
            state === "loading" || !onLoadEarlier ? "opacity-60 cursor-default" : "cursor-pointer"
          )}
          style={{
            minHeight: "32px",
            borderRadius: pillRadius,
            backgroundColor: "var(--lindo-subtle-surface)",
            color: "var(--lindo-ink-secondary)",
            border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
          }}
        >
          <LindoIconSvg spec={ChevronUpIcon} size={13} />
          <span>{label}</span>
          {hasCount && (
            <span className="tabular-nums" style={{ color: "var(--lindo-ink-tertiary)" }}>
              ({Math.floor(remainingCount!)})
            </span>
          )}
        </button>
      )}

      <span
        aria-hidden="true"
        className="flex-1"
        style={{
          height: "var(--lindo-hairline-width)",
          backgroundColor: "var(--lindo-hairline-soft)",
        }}
      />
    </div>
  );
}
