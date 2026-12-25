import React, { useCallback, useEffect, useLayoutEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useOverlayBehavior } from "../overlays/useOverlayBehavior";
import { LindoSpinner } from "../primitives/LindoFeedbackPrimitives";
import type { LindoIconSpec } from "../tokens/icons";
import { AtSignIcon, SmileIcon, SparklesIcon, TerminalIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export type LindoSuggestionKind = "mention" | "emoji" | "command" | "custom";
export type LindoSuggestionPresentation = "popover" | "strip";

export interface LindoSuggestionItem {
  readonly id: string;
  readonly label: string;
  readonly secondary?: string;
  readonly avatarSrc?: string;
  readonly badgeText?: string;
  readonly kind?: LindoSuggestionKind;
}

export interface LindoSuggestionStripProps {
  open?: boolean;
  items: readonly LindoSuggestionItem[];
  activeIndex?: number;
  onSelect: (item: LindoSuggestionItem) => void;
  onActiveIndexChange?: (index: number) => void;
  onDismiss?: () => void;
  presentation?: LindoSuggestionPresentation;
  /** Optional cursor-mirror anchor coordinates for `"popover"` presentation (auto-flips near viewport bottom). */
  anchorPoint?: { readonly x: number; readonly y: number } | null;
  loading?: boolean;
  ariaLabel?: string;
  testId?: string;
  className?: string;
}

const POPOVER_MARGIN = 8;
const POPOVER_WIDTH = 256;

function kindIconSpec(kind?: LindoSuggestionKind): LindoIconSpec {
  switch (kind) {
    case "emoji":
      return SmileIcon;
    case "command":
      return TerminalIcon;
    case "custom":
      return SparklesIcon;
    case "mention":
    default:
      return AtSignIcon;
  }
}

function SuggestionLeadingVisual({ item }: { item: LindoSuggestionItem }): React.ReactElement {
  const [imgErr, setImgErr] = useState(false);
  if (item.avatarSrc && !imgErr) {
    return (
      <img
        src={item.avatarSrc}
        alt=""
        aria-hidden="true"
        onError={() => setImgErr(true)}
        className="w-5 h-5 object-cover shrink-0"
        style={{
          borderRadius: "var(--lindo-radius-pill)",
          border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
        }}
      />
    );
  }
  return (
    <LindoIconSvg
      spec={kindIconSpec(item.kind)}
      size={14}
      className="shrink-0"
      style={{ color: "var(--lindo-ink-tertiary)" }}
    />
  );
}

/**
 * Unified autocomplete suggestion surface (`LD-SUGGESTION-STRIP`):
 * - Supports `@mention`, `:emoji:`, and future `/` slash commands
 * - `"popover"` (anchored `listbox` with automatic flip-up) & `"strip"` (horizontal touch chips)
 * - Calls `e.preventDefault()` on `onMouseDown` so picking a suggestion preserves editor cursor/focus
 * - Zero `LINDO_ICONS` import (100% tree-shakeable)
 */
export function LindoSuggestionStrip({
  open,
  items,
  activeIndex = 0,
  onSelect,
  onActiveIndexChange,
  onDismiss,
  presentation = "popover",
  anchorPoint = null,
  loading = false,
  ariaLabel = "输入建议",
  testId,
  className,
}: LindoSuggestionStripProps): React.ReactElement | null {
  const isOpen = open ?? (items.length > 0 || loading);
  const listRef = useRef<HTMLDivElement | null>(null);
  const onDismissRef = useRef(onDismiss);
  onDismissRef.current = onDismiss;
  const anchorX = anchorPoint ? anchorPoint.x : null;
  const anchorY = anchorPoint ? anchorPoint.y : null;

  const [pos, setPos] = useState<{ top: number; left: number; placement: "bottom" | "top" }>({
    top: 0,
    left: 0,
    placement: "bottom",
  });

  const safeActive = items.length > 0 ? Math.max(0, Math.min(items.length - 1, activeIndex)) : -1;

  const computePos = useCallback(() => {
    if (typeof window === "undefined" || anchorX === null || anchorY === null) return;
    const vw = window.innerWidth;
    const vh = window.innerHeight;
    const rect = listRef.current?.getBoundingClientRect();
    const measuredW = rect && rect.width > 0 ? rect.width : POPOVER_WIDTH;
    const measuredH = rect && rect.height > 0 ? rect.height : Math.min(240, Math.max(44, items.length * 38 + 12));
    const spaceBelow = vh - anchorY - POPOVER_MARGIN - 6;
    const spaceAbove = anchorY - POPOVER_MARGIN - 6;
    const flipTop = spaceBelow < measuredH && spaceAbove > spaceBelow;
    const rawTop = flipTop ? anchorY - 6 - measuredH : anchorY + 6;
    const clampedTop = Math.max(POPOVER_MARGIN, Math.min(vh - measuredH - POPOVER_MARGIN, rawTop));
    const clampedLeft = Math.max(POPOVER_MARGIN, Math.min(vw - measuredW - POPOVER_MARGIN, anchorX));
    setPos({
      top: Math.round(clampedTop),
      left: Math.round(clampedLeft),
      placement: flipTop ? "top" : "bottom",
    });
  }, [anchorX, anchorY, items.length]);

  useOverlayBehavior({
    open: isOpen && presentation === "popover" && Boolean(onDismiss),
    onClose: () => onDismissRef.current?.(),
    containerRef: listRef,
    trapFocus: false,
    lockScroll: false,
  });

  useLayoutEffect(() => {
    if (!isOpen || presentation !== "popover" || anchorX === null || anchorY === null) return;
    computePos();
  }, [isOpen, presentation, anchorX, anchorY, computePos]);

  useEffect(() => {
    if (!isOpen || presentation !== "popover" || anchorX === null || anchorY === null) return;
    computePos();
    const onReposition = () => computePos();
    window.addEventListener("resize", onReposition);
    window.addEventListener("scroll", onReposition, true);
    return () => {
      window.removeEventListener("resize", onReposition);
      window.removeEventListener("scroll", onReposition, true);
    };
  }, [isOpen, presentation, anchorX, anchorY, computePos]);

  if (!isOpen) return null;

  if (presentation === "strip") {
    return (
      <div
        ref={listRef}
        role="listbox"
        aria-orientation="horizontal"
        aria-label={ariaLabel}
        data-testid={testId}
        data-lindo-suggestion-presentation="strip"
        className={cn("flex items-center gap-1.5 overflow-x-auto lindo-no-scrollbar px-2 py-1.5 w-full min-w-0", className)}
        style={{
          backgroundColor: "var(--lindo-elevated-surface)",
          borderTop: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
        }}
      >
        {loading && items.length === 0 ? (
          <span className="inline-flex items-center gap-1.5 px-2 py-1 lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
            <LindoSpinner size={12} label="正在加载建议" />
            <span>正在查找…</span>
          </span>
        ) : (
          items.map((item, idx) => {
            const active = idx === safeActive;
            return (
              <button
                key={item.id}
                type="button"
                role="option"
                aria-selected={active}
                onMouseDown={(e) => e.preventDefault()}
                onMouseEnter={() => onActiveIndexChange?.(idx)}
                onClick={() => onSelect(item)}
                className="inline-flex items-center gap-1.5 px-2.5 py-1 shrink-0 whitespace-nowrap border-0 cursor-pointer lindo-interactive lindo-focus-ring lindo-touch-target lindo-text-meta"
                style={{
                  minHeight: "32px",
                  borderRadius: "var(--lindo-radius-pill)",
                  backgroundColor: active ? "var(--lindo-active-chip-bg)" : "var(--lindo-subtle-surface)",
                  color: active ? "var(--lindo-active-chip-fg)" : "var(--lindo-ink-primary)",
                  border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
                }}
              >
                <SuggestionLeadingVisual item={item} />
                <span className="font-medium">{item.label}</span>
                {item.secondary && (
                  <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
                    {item.secondary}
                  </span>
                )}
              </button>
            );
          })
        )}
      </div>
    );
  }

  const isPortaled = anchorX !== null && anchorY !== null && typeof document !== "undefined";
  const popoverNode = (
    <div
      ref={listRef}
      role="listbox"
      aria-label={ariaLabel}
      data-testid={testId}
      data-lindo-suggestion-presentation="popover"
      data-lindo-placement={isPortaled ? pos.placement : undefined}
      className={cn(
        "flex flex-col gap-0.5 p-1 max-h-[240px] overflow-y-auto lindo-scroll",
        isPortaled ? "fixed" : "w-full",
        className
      )}
      style={{
        ...(isPortaled
          ? {
              top: `${pos.top}px`,
              left: `${pos.left}px`,
              width: `${POPOVER_WIDTH}px`,
              zIndex: "var(--lindo-z-popover)",
            }
          : { maxWidth: "320px" }),
        backgroundColor: "var(--lindo-elevated-surface)",
        border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
        borderRadius: "var(--lindo-radius-sm)",
        boxShadow: "var(--lindo-shadow-popover)",
      }}
    >
      {loading && items.length === 0 ? (
        <div className="flex items-center gap-2 px-3 py-2 lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
          <LindoSpinner size={12} label="正在加载建议" />
          <span>正在查找建议…</span>
        </div>
      ) : (
        items.map((item, idx) => {
          const active = idx === safeActive;
          return (
            <button
              key={item.id}
              type="button"
              role="option"
              aria-selected={active}
              onMouseDown={(e) => e.preventDefault()}
              onMouseEnter={() => onActiveIndexChange?.(idx)}
              onClick={() => onSelect(item)}
              className="flex items-center justify-between gap-2 w-full px-2.5 py-1.5 text-left border-0 cursor-pointer lindo-interactive lindo-focus-ring lindo-touch-target"
              style={{
                minHeight: "34px",
                borderRadius: "var(--lindo-radius-sm)",
                backgroundColor: active ? "var(--lindo-selected-row-bg)" : "transparent",
                color: active ? "var(--lindo-accent)" : "var(--lindo-ink-primary)",
              }}
            >
              <span className="inline-flex items-center gap-2 min-w-0 flex-1">
                <SuggestionLeadingVisual item={item} />
                <span className="lindo-text-sub font-medium truncate">{item.label}</span>
                {item.secondary && (
                  <span className="lindo-text-caption truncate" style={{ color: "var(--lindo-ink-tertiary)" }}>
                    {item.secondary}
                  </span>
                )}
              </span>
              {item.badgeText && (
                <span
                  className="inline-flex items-center px-1.5 py-0.5 lindo-text-caption whitespace-nowrap shrink-0"
                  style={{
                    borderRadius: "var(--lindo-radius-xs)",
                    backgroundColor: "var(--lindo-subtle-surface)",
                    color: "var(--lindo-ink-secondary)",
                  }}
                >
                  {item.badgeText}
                </span>
              )}
            </button>
          );
        })
      )}
    </div>
  );

  return isPortaled ? createPortal(popoverNode, document.body) : popoverNode;
}
