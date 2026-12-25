import React, { useCallback, useRef, useState } from "react";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { LindoFloatingGlassBar } from "../layout/LindoNavigation";
import { ChevronDownIcon, ChevronUpIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export type LindoFloorScrubberVariant = "rail" | "pill" | "both";

export interface LindoFloorScrubberRailProps {
  /** 1-based current floor index (clamped to `1..max(1, totalFloors)`). */
  currentFloor: number;
  /** Total floor count (clamped to `>= 1`). */
  totalFloors: number;
  onJumpToFloor: (floor: number) => void;
  onScrubPreview?: (floor: number) => void;
  variant?: LindoFloorScrubberVariant;
  /** Optional date label shown inside the floating scrub bubble / capsule. */
  currentDateLabel?: string;
  startDateLabel?: string;
  endDateLabel?: string;
  floorUnitLabel?: string;
  /** Called when tapping the center `X / Y 楼` segment of the jump capsule. */
  onPillClick?: () => void;
  /** Render unified 3-segment jump capsule `[↑ | cur/total 楼 | ↓]` (default `true`). */
  showJumpEnds?: boolean;
  /** Use flat hairline surface instead of `LindoFloatingGlassBar` for the jump capsule (default `false`). */
  lightweightFlat?: boolean;
  testId?: string;
  className?: string;
}

function clampFloor(floor: number, total: number): number {
  const safeTotal = Math.max(1, Math.floor(Number.isFinite(total) ? total : 1));
  const safeFloor = Math.floor(Number.isFinite(floor) ? floor : 1);
  return Math.max(1, Math.min(safeTotal, safeFloor));
}

/**
 * Discourse-style vertical timeline scrubber rail & unified 3-segment jump capsule (`LD-FLOOR-SCRUBBER`):
 * - Sleek `170px` track with `85%` accent progress fill & `9×22px` pill thumb (zero vertical chevron clutter)
 * - Composes `LindoFloatingGlassBar(compactPadding)` for the unified `[↑ | cur/total 楼 | ↓]` capsule
 * - Full `role="slider"` keyboard navigation + ratio-based pointer scrubbing; zero `LINDO_ICONS` import
 */
export function LindoFloorScrubberRail({
  currentFloor,
  totalFloors,
  onJumpToFloor,
  onScrubPreview,
  variant = "both",
  currentDateLabel,
  startDateLabel,
  endDateLabel,
  floorUnitLabel = "楼",
  onPillClick,
  showJumpEnds = true,
  lightweightFlat = false,
  testId,
  className,
}: LindoFloorScrubberRailProps): React.ReactElement {
  const { density, reduceMotion } = useLindoTheme();
  const safeTotal = Math.max(1, Math.floor(Number.isFinite(totalFloors) ? totalFloors : 1));
  const safeCurrent = clampFloor(currentFloor, safeTotal);

  const trackRef = useRef<HTMLDivElement | null>(null);
  const draggingRef = useRef(false);
  const lastPreviewRef = useRef<number | null>(null);
  const [scrubFloor, setScrubFloor] = useState<number | null>(null);

  const displayFloor = scrubFloor ?? safeCurrent;
  const ratio = safeTotal <= 1 ? 0 : (displayFloor - 1) / (safeTotal - 1);
  const isLightweight = lightweightFlat || density === "lightweight";
  const pillRadius = density === "lightweight" ? "0px" : "var(--lindo-radius-pill)";
  const showRail = variant === "rail" || variant === "both";
  const showPill = variant === "pill" || variant === "both";

  const computeFloorFromClientY = useCallback(
    (clientY: number): number => {
      const el = trackRef.current;
      if (!el) return safeCurrent;
      const rect = el.getBoundingClientRect();
      const height = rect.height > 0 ? rect.height : 1;
      const clampedRatio = Math.max(0, Math.min(1, (clientY - rect.top) / height));
      return clampFloor(1 + Math.round(clampedRatio * (safeTotal - 1)), safeTotal);
    },
    [safeCurrent, safeTotal]
  );

  const updatePreview = useCallback(
    (nextFloor: number) => {
      lastPreviewRef.current = nextFloor;
      setScrubFloor(nextFloor);
      onScrubPreview?.(nextFloor);
    },
    [onScrubPreview]
  );

  const handleTrackPointerDown = (e: React.PointerEvent<HTMLDivElement>) => {
    if (e.button !== 0 && e.pointerType === "mouse") return;
    draggingRef.current = true;
    try {
      e.currentTarget.setPointerCapture?.(e.pointerId);
    } catch {
      // jsdom / unsupported pointer capture fallback
    }
    const nextFloor = computeFloorFromClientY(e.clientY);
    updatePreview(nextFloor);
  };

  const handleTrackPointerMove = (e: React.PointerEvent<HTMLDivElement>) => {
    if (!draggingRef.current) return;
    const nextFloor = computeFloorFromClientY(e.clientY);
    if (nextFloor !== lastPreviewRef.current) {
      updatePreview(nextFloor);
    }
  };

  const finishScrub = (commit: boolean, pointerId?: number, target?: HTMLDivElement) => {
    if (!draggingRef.current) return;
    draggingRef.current = false;
    if (pointerId !== undefined && target) {
      try {
        if (target.hasPointerCapture?.(pointerId)) {
          target.releasePointerCapture?.(pointerId);
        }
      } catch {
        // ignore capture release error
      }
    }
    const finalFloor = lastPreviewRef.current;
    lastPreviewRef.current = null;
    setScrubFloor(null);
    if (commit && finalFloor !== null) {
      onJumpToFloor(finalFloor);
    }
  };

  const handleSliderKeyDown = (e: React.KeyboardEvent<HTMLDivElement>) => {
    let target: number | null = null;
    if (e.key === "ArrowUp" || e.key === "ArrowLeft") target = Math.max(1, safeCurrent - 1);
    else if (e.key === "ArrowDown" || e.key === "ArrowRight")
      target = Math.min(safeTotal, safeCurrent + 1);
    else if (e.key === "PageUp") target = Math.max(1, safeCurrent - 10);
    else if (e.key === "PageDown") target = Math.min(safeTotal, safeCurrent + 10);
    else if (e.key === "Home") target = 1;
    else if (e.key === "End") target = safeTotal;

    if (target !== null) {
      e.preventDefault();
      onJumpToFloor(target);
    }
  };

  const pillSegments = (
    <div className="inline-flex items-center min-h-[36px] px-0.5">
      {showJumpEnds && (
        <>
          <button
            type="button"
            aria-label={`跳至第 1 ${floorUnitLabel}`}
            title={`跳至第 1 ${floorUnitLabel}`}
            disabled={safeCurrent <= 1}
            onClick={() => onJumpToFloor(1)}
            className={cn(
              "inline-flex items-center justify-center w-8 h-8 lindo-interactive lindo-focus-ring lindo-touch-target",
              safeCurrent <= 1 ? "opacity-35 cursor-default" : "cursor-pointer"
            )}
            style={{
              borderRadius: pillRadius,
              color: "var(--lindo-ink-secondary)",
              backgroundColor: "transparent",
              border: "none",
            }}
          >
            <LindoIconSvg spec={ChevronUpIcon} size={14} />
          </button>
          <span
            aria-hidden="true"
            className="shrink-0"
            style={{
              width: "var(--lindo-hairline-width)",
              height: "18px",
              backgroundColor: "var(--lindo-hairline-soft)",
            }}
          />
        </>
      )}

      <button
        type="button"
        data-lindo-scrubber-center="true"
        onClick={onPillClick}
        disabled={!onPillClick}
        aria-label={`当前第 ${displayFloor} ${floorUnitLabel}，共 ${safeTotal} ${floorUnitLabel}`}
        className={cn(
          "inline-flex items-center gap-1.5 px-3 h-8 font-medium whitespace-nowrap w-max tabular-nums lindo-focus-ring lindo-touch-target",
          onPillClick ? "lindo-interactive cursor-pointer" : "cursor-default"
        )}
        style={{
          borderRadius: pillRadius,
          color: "var(--lindo-ink-primary)",
          backgroundColor: "transparent",
          border: "none",
          fontSize: "calc(12.5px * var(--lindo-font-scale-chrome))",
        }}
      >
        <span style={{ color: "var(--lindo-accent)" }}>{displayFloor}</span>
        <span style={{ color: "var(--lindo-ink-tertiary)" }}>/</span>
        <span>
          {safeTotal} {floorUnitLabel}
        </span>
        {currentDateLabel && (
          <span
            className="lindo-text-caption pl-1.5"
            style={{
              color: "var(--lindo-ink-tertiary)",
              borderLeft: "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)",
            }}
          >
            {currentDateLabel}
          </span>
        )}
      </button>

      {showJumpEnds && (
        <>
          <span
            aria-hidden="true"
            className="shrink-0"
            style={{
              width: "var(--lindo-hairline-width)",
              height: "18px",
              backgroundColor: "var(--lindo-hairline-soft)",
            }}
          />
          <button
            type="button"
            aria-label={`跳至第 ${safeTotal} ${floorUnitLabel}`}
            title={`跳至第 ${safeTotal} ${floorUnitLabel}`}
            disabled={safeCurrent >= safeTotal}
            onClick={() => onJumpToFloor(safeTotal)}
            className={cn(
              "inline-flex items-center justify-center w-8 h-8 lindo-interactive lindo-focus-ring lindo-touch-target",
              safeCurrent >= safeTotal ? "opacity-35 cursor-default" : "cursor-pointer"
            )}
            style={{
              borderRadius: pillRadius,
              color: "var(--lindo-ink-secondary)",
              backgroundColor: "transparent",
              border: "none",
            }}
          >
            <LindoIconSvg spec={ChevronDownIcon} size={14} />
          </button>
        </>
      )}
    </div>
  );

  return (
    <div
      data-testid={testId}
      data-lindo-scrubber-variant={variant}
      className={cn("inline-flex flex-col items-center gap-3 select-none", className)}
    >
      {showRail && (
        <div className="relative flex flex-col items-center gap-1.5">
          {startDateLabel && (
            <span
              className="lindo-text-caption whitespace-nowrap"
              style={{ color: "var(--lindo-ink-tertiary)" }}
            >
              {startDateLabel}
            </span>
          )}

          <div
            ref={trackRef}
            role="slider"
            tabIndex={0}
            aria-label="楼层进度条"
            aria-orientation="vertical"
            aria-valuemin={1}
            aria-valuemax={safeTotal}
            aria-valuenow={displayFloor}
            aria-valuetext={`第 ${displayFloor} / ${safeTotal} ${floorUnitLabel}`}
            onPointerDown={handleTrackPointerDown}
            onPointerMove={handleTrackPointerMove}
            onPointerUp={(e) => finishScrub(true, e.pointerId, e.currentTarget)}
            onPointerCancel={(e) => finishScrub(false, e.pointerId, e.currentTarget)}
            onKeyDown={handleSliderKeyDown}
            className="relative flex justify-center w-7 py-1 cursor-pointer touch-none lindo-focus-ring lindo-touch-target"
            style={{ height: "170px", borderRadius: "var(--lindo-radius-xs)" }}
          >
            {/* Background track rail */}
            <div
              aria-hidden="true"
              className="relative w-[3.5px] h-full overflow-hidden"
              style={{
                backgroundColor: "var(--lindo-hairline)",
                borderRadius: pillRadius,
              }}
            >
              <div
                className={cn(
                  "w-full",
                  !reduceMotion && scrubFloor === null && "transition-[height] duration-150"
                )}
                style={{
                  height: `${Math.round(ratio * 100)}%`,
                  backgroundColor: "color-mix(in srgb, var(--lindo-accent) 85%, transparent)",
                }}
              />
            </div>

            {/* Slim capsule thumb indicator */}
            <span
              aria-hidden="true"
              className={cn(
                "pointer-events-none absolute left-1/2 -translate-x-1/2 -translate-y-1/2",
                !reduceMotion && scrubFloor === null && "transition-[top] duration-150"
              )}
              style={{
                top: `calc(4px + ${ratio} * (100% - 8px))`,
                width: "9px",
                height: "22px",
                borderRadius: pillRadius,
                backgroundColor:
                  scrubFloor !== null ? "var(--lindo-accent)" : "var(--lindo-accent)",
                border: "0.5px solid var(--lindo-card-surface)",
                boxShadow: "var(--lindo-shadow-popover)",
              }}
            />

            {/* Floating scrub preview bubble */}
            {scrubFloor !== null && (
              <div
                data-lindo-scrub-bubble="true"
                role="status"
                aria-live="polite"
                className="pointer-events-none absolute right-full mr-2.5 -translate-y-1/2 px-3 py-1 whitespace-nowrap w-max tabular-nums flex items-center gap-1.5"
                style={{
                  top: `calc(4px + ${ratio} * (100% - 8px))`,
                  borderRadius: pillRadius,
                  backgroundColor: "var(--lindo-elevated-surface)",
                  color: "var(--lindo-ink-primary)",
                  border:
                    "var(--lindo-hairline-width) solid color-mix(in srgb, var(--lindo-accent) 55%, var(--lindo-hairline))",
                  boxShadow: "var(--lindo-shadow-popover)",
                  fontSize: "calc(12.5px * var(--lindo-font-scale-chrome))",
                }}
              >
                <span className="font-semibold" style={{ color: "var(--lindo-accent)" }}>
                  #{scrubFloor}
                </span>
                <span style={{ color: "var(--lindo-ink-tertiary)" }}>/ {safeTotal}</span>
                {currentDateLabel && (
                  <span
                    className="lindo-text-caption"
                    style={{ color: "var(--lindo-ink-secondary)" }}
                  >
                    {currentDateLabel}
                  </span>
                )}
              </div>
            )}
          </div>

          {endDateLabel && (
            <span
              className="lindo-text-caption whitespace-nowrap"
              style={{ color: "var(--lindo-ink-tertiary)" }}
            >
              {endDateLabel}
            </span>
          )}
        </div>
      )}

      {showPill &&
        (isLightweight ? (
          <div
            data-lindo-scrubber-pill="flat"
            className="inline-flex items-center whitespace-nowrap w-max"
            style={{
              borderRadius: pillRadius,
              backgroundColor: "var(--lindo-elevated-surface)",
              border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
            }}
          >
            {pillSegments}
          </div>
        ) : (
          <LindoFloatingGlassBar ariaLabel="楼层跳转胶囊" compactPadding>
            {pillSegments}
          </LindoFloatingGlassBar>
        ))}
    </div>
  );
}
