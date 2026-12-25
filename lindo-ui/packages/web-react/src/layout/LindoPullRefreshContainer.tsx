import React, { useEffect, useRef, useState } from "react";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { LindoSpinner } from "../primitives/LindoFeedbackPrimitives";
import { ChevronDownIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export interface LindoPullRefreshContainerProps {
  refreshing: boolean;
  onRefresh: () => void;
  enabled?: boolean;
  /** Minimum downward drag distance before pull engages (default `16`). */
  deadZonePx?: number;
  /** Effective pull distance past dead-zone required to trigger refresh (default `64`). */
  thresholdPx?: number;
  pullLabel?: string;
  releaseLabel?: string;
  refreshingLabel?: string;
  /** Optional top-center slot directly compatible with `LindoNewItemsPill`. */
  newItemsPillSlot?: React.ReactNode;
  children: React.ReactNode;
  testId?: string;
  className?: string;
}

function isScrolledFromTop(target: EventTarget | null, rootEl: HTMLElement | null): boolean {
  if (typeof window !== "undefined" && window.scrollY > 0) return true;
  if (rootEl && rootEl.scrollTop > 0) return true;
  let cur: HTMLElement | null = target instanceof HTMLElement ? target : null;
  while (cur) {
    if (cur.scrollTop > 0) return true;
    cur = cur.parentElement;
  }
  return false;
}

/**
 * Pull-to-refresh container (`LD-PULL-REFRESH`):
 * - Synchronous drag ref + dead-zone + release threshold + non-firing `onTouchCancel`
 * - Zero permanent `transform` when idle (never breaks nested `position: fixed` overlays!)
 * - Optional `newItemsPillSlot` directly compatible with `LindoNewItemsPill`; zero `LINDO_ICONS` import
 */
export function LindoPullRefreshContainer({
  refreshing,
  onRefresh,
  enabled = true,
  deadZonePx = 16,
  thresholdPx = 64,
  pullLabel = "下拉刷新",
  releaseLabel = "松开刷新",
  refreshingLabel = "正在刷新…",
  newItemsPillSlot,
  children,
  testId,
  className,
}: LindoPullRefreshContainerProps): React.ReactElement {
  const { density, reduceMotion } = useLindoTheme();
  const containerRef = useRef<HTMLDivElement | null>(null);
  const dragRef = useRef<{ startX: number; startY: number; engaged: boolean; pullPx: number } | null>(null);
  const [pullPx, setPullPx] = useState(0);

  const safeDeadZone = Math.max(0, deadZonePx);
  const safeThreshold = Math.max(24, thresholdPx);

  useEffect(() => {
    if (refreshing || !enabled) {
      dragRef.current = null;
      setPullPx(0);
    }
  }, [refreshing, enabled]);
  const isLightweight = density === "lightweight";
  const pillRadius = isLightweight ? "0px" : "var(--lindo-radius-pill)";

  const handleTouchStart = (e: React.TouchEvent<HTMLDivElement>) => {
    if (!enabled || refreshing || e.touches.length !== 1) return;
    if (isScrolledFromTop(e.target, containerRef.current)) return;
    const touch = e.touches[0];
    if (!touch) return;
    dragRef.current = { startX: touch.clientX, startY: touch.clientY, engaged: false, pullPx: 0 };
  };

  const handleTouchMove = (e: React.TouchEvent<HTMLDivElement>) => {
    if (!enabled || refreshing || !dragRef.current) return;
    if (e.touches.length !== 1) {
      dragRef.current = null;
      setPullPx(0);
      return;
    }
    const touch = e.touches[0];
    if (!touch) return;
    const dy = touch.clientY - dragRef.current.startY;
    const dx = Math.abs(touch.clientX - dragRef.current.startX);

    if (!dragRef.current.engaged) {
      if (dx > 14 && dx > Math.abs(dy)) {
        dragRef.current = null;
        setPullPx(0);
        return;
      }
      if (dy > safeDeadZone && dy > dx * 1.2) {
        dragRef.current.engaged = true;
      }
    }

    if (dragRef.current?.engaged) {
      const effective = Math.max(0, Math.min(safeThreshold * 1.6, dy - safeDeadZone));
      dragRef.current.pullPx = effective;
      setPullPx(effective);
    }
  };

  const handleTouchEnd = () => {
    const shouldRefresh = Boolean(
      enabled && !refreshing && dragRef.current?.engaged && dragRef.current.pullPx >= safeThreshold
    );
    dragRef.current = null;
    setPullPx(0);
    if (shouldRefresh) {
      onRefresh();
    }
  };

  const handleTouchCancel = () => {
    dragRef.current = null;
    setPullPx(0);
  };

  const readyToRelease = pullPx >= safeThreshold;
  const showIndicator = refreshing || pullPx > 0;
  const indicatorText = refreshing ? refreshingLabel : readyToRelease ? releaseLabel : pullLabel;

  return (
    <div
      ref={containerRef}
      data-testid={testId}
      data-lindo-pull-state={refreshing ? "refreshing" : readyToRelease ? "ready" : pullPx > 0 ? "pulling" : "idle"}
      onTouchStart={handleTouchStart}
      onTouchMove={handleTouchMove}
      onTouchEnd={handleTouchEnd}
      onTouchCancel={handleTouchCancel}
      className={cn("relative flex flex-col w-full min-w-0", className)}
    >
      {showIndicator && (
        <div
          role="status"
          aria-live="polite"
          data-lindo-pull-indicator="true"
          className="flex justify-center py-2 w-full"
        >
          <span
            className="inline-flex items-center gap-1.5 px-3 py-1 lindo-text-caption font-medium whitespace-nowrap w-max"
            style={{
              borderRadius: pillRadius,
              backgroundColor: "var(--lindo-elevated-surface)",
              color: readyToRelease || refreshing ? "var(--lindo-accent)" : "var(--lindo-ink-secondary)",
              border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
              boxShadow: "var(--lindo-shadow-popover)",
            }}
          >
            {refreshing ? (
              <LindoSpinner size={13} label={refreshingLabel} />
            ) : (
              <span
                aria-hidden="true"
                className={cn("inline-flex", !reduceMotion && "transition-transform duration-150")}
                style={{ transform: readyToRelease ? "rotate(180deg)" : "rotate(0deg)" }}
              >
                <LindoIconSvg spec={ChevronDownIcon} size={13} />
              </span>
            )}
            <span>{indicatorText}</span>
          </span>
        </div>
      )}

      {newItemsPillSlot && (
        <div
          data-lindo-pull-new-items-slot="true"
          className="flex justify-center py-1.5 w-full"
        >
          {newItemsPillSlot}
        </div>
      )}

      <div
        className="w-full min-w-0"
        style={{
          transform: !reduceMotion && pullPx > 0 ? `translateY(${Math.round(Math.min(40, pullPx * 0.45))}px)` : undefined,
        }}
      >
        {children}
      </div>
    </div>
  );
}
