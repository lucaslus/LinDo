import React, { useEffect, useRef, useState } from "react";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { LindoFloatingGlassBar } from "../layout/LindoNavigation";
import { LindoSpinner } from "../primitives/LindoFeedbackPrimitives";
import type { LindoIconSpec } from "../tokens/icons";
import { RefreshIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export type LindoFabEdge = "left" | "right";

export interface LindoFloatingEdgeFabProps {
  edge?: LindoFabEdge;
  /** Vertical position ratio clamped to `[minYRatio, maxYRatio]` (default `0.78`). */
  yRatio?: number;
  minYRatio?: number;
  maxYRatio?: number;
  onEdgeChange?: (edge: LindoFabEdge, yRatio: number) => void;
  onClick: () => void;
  label?: string;
  loading?: boolean;
  /** Enables dragging with >= 8px movement threshold suppressing accidental click (default `true`). */
  draggable?: boolean;
  /** Tree-shakeable fixed icon spec (default `RefreshIcon`). */
  iconSpec?: LindoIconSpec;
  /** Use flat hairline surface instead of `LindoFloatingGlassBar` (default `false`). */
  lightweightFlat?: boolean;
  children?: React.ReactNode;
  testId?: string;
  className?: string;
}

function clamp(v: number, min: number, max: number): number {
  if (!Number.isFinite(v)) return min;
  return Math.max(min, Math.min(max, v));
}

/**
 * Edge-snapping floating action button (`LD-EDGE-FAB`):
 * - Composes `LindoFloatingGlassBar` when glass mode is enabled (ZERO direct blur!)
 * - Stationary drag coordinate tracking with 8px drag threshold suppressing accidental clicks & cancel-safe reset
 * - Zero `LINDO_ICONS` import (100% tree-shakeable)
 */
export function LindoFloatingEdgeFab({
  edge = "right",
  yRatio = 0.78,
  minYRatio = 0.15,
  maxYRatio = 0.85,
  onEdgeChange,
  onClick,
  label = "悬浮快捷操作",
  loading = false,
  draggable = true,
  iconSpec = RefreshIcon,
  lightweightFlat = false,
  children,
  testId,
  className,
}: LindoFloatingEdgeFabProps): React.ReactElement {
  const { density, reduceMotion } = useLindoTheme();
  const safeMin = clamp(minYRatio, 0, 1);
  const safeMax = Math.max(safeMin, clamp(maxYRatio, 0, 1));
  const safeY = clamp(yRatio, safeMin, safeMax);

  const dragRef = useRef<{
    active: boolean;
    startX: number;
    startY: number;
    moved: boolean;
    lastX: number;
    lastY: number;
  } | null>(null);
  const suppressClickRef = useRef(false);
  const suppressTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const [dragDelta, setDragDelta] = useState<{ x: number; y: number } | null>(null);

  const clearSuppressTimer = () => {
    if (suppressTimerRef.current !== null) {
      clearTimeout(suppressTimerRef.current);
      suppressTimerRef.current = null;
    }
  };

  useEffect(() => {
    if (!draggable) {
      dragRef.current = null;
      setDragDelta(null);
    }
  }, [draggable]);

  useEffect(() => {
    return () => {
      clearSuppressTimer();
    };
  }, []);

  const isLightweight = lightweightFlat || density === "lightweight";
  const pillRadius = density === "lightweight" ? "0px" : "var(--lindo-radius-pill)";

  const handlePointerDown = (e: React.PointerEvent<HTMLDivElement>) => {
    clearSuppressTimer();
    suppressClickRef.current = false;
    if (!draggable) return;
    if (e.button !== 0 && e.pointerType === "mouse") return;
    dragRef.current = {
      active: true,
      startX: e.clientX,
      startY: e.clientY,
      moved: false,
      lastX: e.clientX,
      lastY: e.clientY,
    };
    try {
      e.currentTarget.setPointerCapture?.(e.pointerId);
    } catch {
      // jsdom / unsupported pointer capture fallback
    }
  };

  const handlePointerMove = (e: React.PointerEvent<HTMLDivElement>) => {
    const st = dragRef.current;
    if (!draggable || !st || !st.active) return;
    const dx = e.clientX - st.startX;
    const dy = e.clientY - st.startY;
    st.lastX = e.clientX;
    st.lastY = e.clientY;
    if (!st.moved && Math.hypot(dx, dy) >= 8) {
      st.moved = true;
    }
    if (st.moved) {
      setDragDelta({ x: dx, y: dy });
    }
  };

  const releaseCapture = (e: React.PointerEvent<HTMLDivElement>) => {
    try {
      if (e.currentTarget.hasPointerCapture?.(e.pointerId)) {
        e.currentTarget.releasePointerCapture?.(e.pointerId);
      }
    } catch {
      // ignore
    }
  };

  const handlePointerUp = (e: React.PointerEvent<HTMLDivElement>) => {
    const st = dragRef.current;
    dragRef.current = null;
    setDragDelta(null);
    releaseCapture(e);
    if (!st || !st.active) return;

    if (st.moved) {
      suppressClickRef.current = true;
      clearSuppressTimer();
      suppressTimerRef.current = setTimeout(() => {
        suppressTimerRef.current = null;
        suppressClickRef.current = false;
      }, 0);
      const vw = typeof window !== "undefined" && window.innerWidth > 0 ? window.innerWidth : 1000;
      const vh = typeof window !== "undefined" && window.innerHeight > 0 ? window.innerHeight : 800;
      const nextEdge: LindoFabEdge = st.lastX < vw / 2 ? "left" : "right";
      const nextY = Math.round(clamp(st.lastY / vh, safeMin, safeMax) * 1000) / 1000;
      onEdgeChange?.(nextEdge, nextY);
    }
  };

  const handlePointerCancel = (e: React.PointerEvent<HTMLDivElement>) => {
    dragRef.current = null;
    setDragDelta(null);
    releaseCapture(e);
  };

  const buttonNode = (
    <button
      type="button"
      disabled={loading}
      aria-label={label}
      aria-busy={loading || undefined}
      title={label}
      onKeyDown={(e) => {
        if (e.key === "Enter" || e.key === " ") {
          clearSuppressTimer();
          suppressClickRef.current = false;
        }
      }}
      onClick={() => {
        if (suppressClickRef.current) {
          clearSuppressTimer();
          suppressClickRef.current = false;
          return;
        }
        if (!loading) onClick();
      }}
      className={cn(
        "inline-flex items-center justify-center shrink-0 lindo-interactive lindo-focus-ring lindo-touch-target",
        loading ? "cursor-default" : draggable ? "cursor-grab active:cursor-grabbing" : "cursor-pointer",
        !reduceMotion && "transition-transform duration-150 active:scale-[0.96]"
      )}
      style={{
        width: "44px",
        height: "44px",
        minWidth: "44px",
        minHeight: "44px",
        borderRadius: pillRadius,
        color: loading ? "var(--lindo-accent)" : "var(--lindo-ink-primary)",
        backgroundColor: "transparent",
        border: "none",
      }}
    >
      {loading ? (
        <LindoSpinner size={17} label={label} />
      ) : children ? (
        children
      ) : (
        <LindoIconSvg spec={iconSpec} size={19} />
      )}
    </button>
  );

  return (
    <div
      data-testid={testId}
      data-lindo-fab-edge={edge}
      data-lindo-fab-y={String(safeY)}
      onPointerDown={handlePointerDown}
      onPointerMove={handlePointerMove}
      onPointerUp={handlePointerUp}
      onPointerCancel={handlePointerCancel}
      className={cn("inline-flex items-center select-none", draggable && "touch-none", className)}
      style={{
        transform:
          !reduceMotion && dragDelta
            ? `translate3d(${Math.round(dragDelta.x)}px, ${Math.round(dragDelta.y)}px, 0) scale(0.96)`
            : undefined,
      }}
    >
      {isLightweight ? (
        <div
          data-lindo-fab-surface="flat"
          className="inline-flex items-center justify-center p-0"
          style={{
            borderRadius: pillRadius,
            backgroundColor: "var(--lindo-elevated-surface)",
            border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
            boxShadow: "var(--lindo-shadow-popover)",
          }}
        >
          {buttonNode}
        </div>
      ) : (
        <LindoFloatingGlassBar ariaLabel={label} compactPadding>
          {buttonNode}
        </LindoFloatingGlassBar>
      )}
    </div>
  );
}
