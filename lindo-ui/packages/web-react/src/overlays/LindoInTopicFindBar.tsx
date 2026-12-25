import React from "react";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { LindoIconSvgButton } from "../primitives/LindoButtonCore";
import {
  ChevronDownIcon,
  ChevronUpIcon,
  CloseIcon,
  SearchIcon,
  TypeAaIcon,
} from "../tokens/iconSpecs";
import { cn, isImeComposing } from "../utils/cn";

export interface LindoInTopicFindBarProps {
  open?: boolean;
  query: string;
  onQueryChange: (next: string) => void;
  /** 1-based active match index when `totalMatches > 0`, `0` otherwise. */
  activeMatch?: number;
  totalMatches?: number;
  onPrev: () => void;
  onNext: () => void;
  onClose: () => void;
  placeholder?: string;
  caseSensitive?: boolean;
  onToggleCaseSensitive?: () => void;
  testId?: string;
  className?: string;
}

/**
 * Floating in-topic find bar (`LD-FIND-BAR`):
 * - IME-safe Enter (next), Shift+Enter (prev), Escape (close)
 * - Solid `elevatedSurface` + hairline + popover shadow (zero blur), `tabular-nums` counter
 * - Zero `LINDO_ICONS` import (100% tree-shakeable)
 */
export function LindoInTopicFindBar({
  open = true,
  query,
  onQueryChange,
  activeMatch = 0,
  totalMatches = 0,
  onPrev,
  onNext,
  onClose,
  placeholder = "在帖内查找…",
  caseSensitive = false,
  onToggleCaseSensitive,
  testId,
  className,
}: LindoInTopicFindBarProps): React.ReactElement | null {
  const { density } = useLindoTheme();

  if (!open) return null;

  const safeTotal = Math.max(0, Math.floor(Number.isFinite(totalMatches) ? totalMatches : 0));
  const safeActive =
    safeTotal > 0
      ? Math.max(1, Math.min(safeTotal, Math.floor(Number.isFinite(activeMatch) ? activeMatch : 1)))
      : 0;
  const hasQuery = query.trim().length > 0;
  const isLightweight = density === "lightweight";
  const radius = isLightweight ? "0px" : "var(--lindo-radius-sm)";
  const itemRadius = isLightweight ? "0px" : "var(--lindo-radius-xs)";

  const countText = safeTotal > 0 ? `${safeActive}/${safeTotal}` : hasQuery ? "无匹配" : "";

  return (
    <div
      role="search"
      aria-label="帖内查找"
      data-testid={testId}
      onKeyDown={(e) => {
        if (e.key === "Escape" && !isImeComposing(e)) {
          e.preventDefault();
          e.stopPropagation();
          onClose();
        }
      }}
      className={cn(
        "flex items-center gap-1 px-2.5 py-1 w-full max-w-[440px] min-w-0 focus-within:ring-1",
        className
      )}
      style={{
        minHeight: "36px",
        borderRadius: radius,
        backgroundColor: "var(--lindo-card-surface)",
        border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
        boxShadow: "var(--lindo-shadow-popover)",
        ["--tw-ring-color" as string]: "var(--lindo-accent)",
      }}
    >
      <div className="flex items-center gap-1.5 flex-1 min-w-0 px-0.5 h-7">
        <LindoIconSvg
          spec={SearchIcon}
          size={14}
          className="shrink-0"
          style={{ color: "var(--lindo-ink-tertiary)" }}
        />
        <input
          type="search"
          aria-label={placeholder}
          placeholder={placeholder}
          value={query}
          onChange={(e) => onQueryChange(e.target.value)}
          onKeyDown={(e) => {
            if (isImeComposing(e)) return;
            if (e.key === "Enter") {
              e.preventDefault();
              if (safeTotal > 0) {
                if (e.shiftKey) onPrev();
                else onNext();
              }
            }
          }}
          className="flex-1 min-w-0 bg-transparent border-0 outline-none lindo-text-meta"
          style={{ color: "var(--lindo-ink-primary)" }}
        />
        {countText && (
          <span
            role="status"
            aria-live="polite"
            className="lindo-text-caption tabular-nums whitespace-nowrap shrink-0"
            style={{
              color: safeTotal === 0 && hasQuery ? "var(--lindo-danger)" : "var(--lindo-ink-tertiary)",
            }}
          >
            {countText}
          </span>
        )}
      </div>

      {onToggleCaseSensitive && (
        <button
          type="button"
          aria-label="区分大小写"
          title="区分大小写"
          aria-pressed={caseSensitive}
          onClick={onToggleCaseSensitive}
          className="inline-flex items-center justify-center shrink-0 w-7 h-7 lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer"
          style={{
            borderRadius: itemRadius,
            backgroundColor: caseSensitive ? "var(--lindo-active-chip-bg)" : "transparent",
            color: caseSensitive ? "var(--lindo-accent)" : "var(--lindo-ink-secondary)",
            border: "none",
          }}
        >
          <LindoIconSvg spec={TypeAaIcon} size={14} />
        </button>
      )}

      <LindoIconSvgButton
        iconSpec={ChevronUpIcon}
        label="上一个匹配"
        size="sm"
        disabled={safeTotal <= 0}
        onClick={onPrev}
        style={{ minWidth: "28px", minHeight: "28px" }}
      />
      <LindoIconSvgButton
        iconSpec={ChevronDownIcon}
        label="下一个匹配"
        size="sm"
        disabled={safeTotal <= 0}
        onClick={onNext}
        style={{ minWidth: "28px", minHeight: "28px" }}
      />
      <LindoIconSvgButton
        iconSpec={CloseIcon}
        label="关闭查找栏"
        size="sm"
        onClick={onClose}
        style={{ minWidth: "28px", minHeight: "28px" }}
      />
    </div>
  );
}
