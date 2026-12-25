import React, { useRef } from "react";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { LindoIconSvgButton } from "../primitives/LindoButtonCore";
import { CloseIcon } from "../tokens/iconSpecs";
import { cn, isImeComposing } from "../utils/cn";

export interface LindoReactionOption {
  readonly id: string;
  readonly emoji: string;
  readonly label?: string;
  readonly imageUrl?: string;
  readonly count?: number;
}

export interface LindoReactionPickerProps {
  options: readonly LindoReactionOption[];
  selectedId?: string;
  onSelect: (option: LindoReactionOption) => void;
  onClose?: () => void;
  renderGlyph?: (option: LindoReactionOption) => React.ReactNode;
  /** Wrap pills onto multiple rows (`max-w-[300px]`) instead of single-row scroll (default `false`). */
  wrap?: boolean;
  ariaLabel?: string;
  testId?: string;
  className?: string;
}

/**
 * Horizontal scrollable quick-reaction pill tray (`LD-REACTION-PICKER`):
 * - Solid `elevatedSurface` + hairline + popover shadow (zero blur), supports custom glyph slot
 * - Keyboard ArrowLeft/Right/Home/End roving focus + optional sibling close button
 * - Zero `LINDO_ICONS` import (100% tree-shakeable)
 */
export function LindoReactionPicker({
  options,
  selectedId,
  onSelect,
  onClose,
  renderGlyph,
  wrap = false,
  ariaLabel = "快捷表态",
  testId,
  className,
}: LindoReactionPickerProps): React.ReactElement {
  const { density } = useLindoTheme();
  const btnRefs = useRef<(HTMLButtonElement | null)[]>([]);
  const isLightweight = density === "lightweight";
  const pillRadius = isLightweight ? "0px" : "var(--lindo-radius-pill)";

  const hasSelected = options.some((opt) => opt.id === selectedId);

  const handleKeyDown = (e: React.KeyboardEvent<HTMLButtonElement>, idx: number) => {
    if (options.length === 0) return;
    let nextIdx: number | null = null;
    if (e.key === "ArrowRight") nextIdx = (idx + 1) % options.length;
    else if (e.key === "ArrowLeft") nextIdx = (idx - 1 + options.length) % options.length;
    else if (e.key === "Home") nextIdx = 0;
    else if (e.key === "End") nextIdx = options.length - 1;

    if (nextIdx !== null) {
      e.preventDefault();
      btnRefs.current[nextIdx]?.focus();
    }
  };

  return (
    <div
      role="toolbar"
      aria-label={ariaLabel}
      data-testid={testId}
      onKeyDown={(e) => {
        if (e.key === "Escape" && onClose && !isImeComposing(e)) {
          e.preventDefault();
          e.stopPropagation();
          onClose();
        }
      }}
      className={cn(
        "inline-flex items-center gap-1 max-w-full px-1.5 py-1",
        wrap ? "flex-wrap max-w-[300px]" : "overflow-x-auto lindo-no-scrollbar",
        className
      )}
      style={{
        borderRadius: wrap && !isLightweight ? "var(--lindo-radius-md)" : pillRadius,
        backgroundColor: "var(--lindo-subtle-surface)",
        border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
        boxShadow: "var(--lindo-shadow-popover)",
      }}
    >
      {options.map((opt, idx) => {
        const selected = opt.id === selectedId;
        const hasCount =
          typeof opt.count === "number" && Number.isFinite(opt.count) && opt.count > 0;
        const accessibleLabel = hasCount
          ? `${opt.label ?? opt.emoji}，${Math.floor(opt.count!)}`
          : (opt.label ?? opt.emoji);

        return (
          <button
            key={opt.id}
            ref={(el) => {
              btnRefs.current[idx] = el;
            }}
            type="button"
            aria-pressed={selected}
            aria-label={accessibleLabel}
            title={opt.label ?? opt.emoji}
            tabIndex={selected || (!hasSelected && idx === 0) ? 0 : -1}
            data-lindo-reaction-id={opt.id}
            onClick={() => onSelect(opt)}
            onKeyDown={(e) => handleKeyDown(e, idx)}
            className="inline-flex items-center justify-center gap-1 px-1.5 py-0.5 shrink-0 whitespace-nowrap lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer"
            style={{
              minWidth: "32px",
              minHeight: "32px",
              borderRadius: pillRadius,
              backgroundColor: selected ? "var(--lindo-active-chip-bg)" : "transparent",
              color: selected ? "var(--lindo-active-chip-fg)" : "var(--lindo-ink-primary)",
              border: selected
                ? "0.6px solid color-mix(in srgb, var(--lindo-accent) 45%, transparent)"
                : "0.6px solid transparent",
            }}
          >
            {renderGlyph ? (
              renderGlyph(opt)
            ) : opt.imageUrl ? (
              <img
                src={opt.imageUrl}
                alt={opt.label ?? opt.emoji}
                className="w-5 h-5 object-contain shrink-0"
              />
            ) : (
              <span className="text-[17px] leading-none">{opt.emoji}</span>
            )}
            {hasCount && (
              <span
                className="lindo-text-caption font-medium tabular-nums"
                style={{
                  color: selected ? "var(--lindo-active-chip-fg)" : "var(--lindo-ink-secondary)",
                }}
              >
                {Math.floor(opt.count!)}
              </span>
            )}
          </button>
        );
      })}

      {onClose && (
        <LindoIconSvgButton
          iconSpec={CloseIcon}
          label="收起表态"
          size="sm"
          onClick={onClose}
        />
      )}
    </div>
  );
}
