import React, { useRef } from "react";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { LindoIconSvgButton } from "../primitives/LindoButtonCore";
import { BookOpenIcon, CloseIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export interface LindoTocHeading {
  readonly id: string;
  readonly text: string;
  readonly level: 1 | 2 | 3 | 4;
  readonly floorNumber?: number;
}

export interface LindoTocPanelProps {
  headings: readonly LindoTocHeading[];
  activeId?: string;
  onSelect: (heading: LindoTocHeading) => void;
  title?: string;
  emptyTitle?: string;
  onClose?: () => void;
  testId?: string;
  className?: string;
}

function clampLevel(level: number): 1 | 2 | 3 | 4 {
  if (level <= 1) return 1;
  if (level >= 4) return 4;
  return Math.round(level) as 1 | 2 | 3 | 4;
}

/**
 * Long-topic table-of-contents outline panel (`LD-TOC-PANEL`):
 * - Indents H1–H4 headings by `(level - 1) * 12px` with active 2.5px accent bar & `aria-current="location"`
 * - ArrowUp/ArrowDown/Home/End keyboard navigation + compact zero-`LindoIcon` empty state
 * - Zero `<div>`-in-`<button>` and zero `LINDO_ICONS` import (100% tree-shakeable)
 */
export function LindoTocPanel({
  headings,
  activeId,
  onSelect,
  title = "目录大纲",
  emptyTitle = "当前帖子暂无标题目录",
  onClose,
  testId,
  className,
}: LindoTocPanelProps): React.ReactElement {
  const { density } = useLindoTheme();
  const itemRefs = useRef<(HTMLButtonElement | null)[]>([]);
  const radius = density === "lightweight" ? "0px" : "var(--lindo-radius-sm)";
  const itemRadius = density === "lightweight" ? "0px" : "var(--lindo-radius-xs)";

  const handleKeyDown = (e: React.KeyboardEvent<HTMLButtonElement>, idx: number) => {
    if (headings.length === 0) return;
    let nextIdx: number | null = null;
    if (e.key === "ArrowDown") nextIdx = (idx + 1) % headings.length;
    else if (e.key === "ArrowUp") nextIdx = (idx - 1 + headings.length) % headings.length;
    else if (e.key === "Home") nextIdx = 0;
    else if (e.key === "End") nextIdx = headings.length - 1;

    if (nextIdx !== null) {
      e.preventDefault();
      itemRefs.current[nextIdx]?.focus();
    }
  };

  return (
    <section
      aria-label={title}
      data-testid={testId}
      className={cn("flex flex-col w-full min-w-0", className)}
      style={{
        borderRadius: radius,
        backgroundColor: "var(--lindo-card-surface)",
        border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
      }}
    >
      {/* Header */}
      <div
        className="flex items-center justify-between gap-2 px-3.5 py-2.5"
        style={{ borderBottom: "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)" }}
      >
        <div className="flex items-center gap-1.5 min-w-0">
          <LindoIconSvg
            spec={BookOpenIcon}
            size={15}
            className="shrink-0"
            style={{ color: "var(--lindo-accent)" }}
          />
          <h3
            className="lindo-text-sub font-semibold truncate m-0"
            style={{ color: "var(--lindo-ink-primary)" }}
          >
            {title}
          </h3>
          {headings.length > 0 && (
            <span
              className="lindo-text-caption tabular-nums shrink-0"
              style={{ color: "var(--lindo-ink-tertiary)" }}
            >
              ({headings.length})
            </span>
          )}
        </div>

        {onClose && (
          <LindoIconSvgButton
            iconSpec={CloseIcon}
            label="关闭目录"
            size="sm"
            onClick={onClose}
          />
        )}
      </div>

      {/* Body */}
      {headings.length === 0 ? (
        <div
          role="status"
          className="flex flex-col items-center justify-center text-center gap-1.5 px-4 py-6"
        >
          <span
            aria-hidden="true"
            className="inline-flex items-center justify-center"
            style={{ color: "var(--lindo-ink-tertiary)" }}
          >
            <LindoIconSvg spec={BookOpenIcon} size={22} />
          </span>
          <span className="lindo-text-meta" style={{ color: "var(--lindo-ink-tertiary)" }}>
            {emptyTitle}
          </span>
        </div>
      ) : (
        <nav aria-label={title} className="flex flex-col gap-0.5 p-2 max-h-[360px] overflow-y-auto lindo-scroll">
          {headings.map((heading, idx) => {
            const active = heading.id === activeId;
            const level = clampLevel(heading.level);
            const indentPx = (level - 1) * 12;

            return (
              <button
                key={heading.id}
                ref={(el) => {
                  itemRefs.current[idx] = el;
                }}
                type="button"
                aria-current={active ? "location" : undefined}
                data-lindo-toc-id={heading.id}
                data-lindo-toc-level={level}
                onClick={() => onSelect(heading)}
                onKeyDown={(e) => handleKeyDown(e, idx)}
                className="relative flex items-center justify-between gap-2 w-full text-left pr-2.5 py-1.5 lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer"
                style={{
                  minHeight: "36px",
                  paddingLeft: `${12 + indentPx}px`,
                  borderRadius: itemRadius,
                  backgroundColor: active ? "var(--lindo-selected-row-bg)" : "transparent",
                  color: active
                    ? "var(--lindo-accent)"
                    : level >= 2
                      ? "var(--lindo-ink-secondary)"
                      : "var(--lindo-ink-primary)",
                  border: "none",
                }}
              >
                {active && (
                  <span
                    aria-hidden="true"
                    className="absolute left-0 top-1.5 bottom-1.5"
                    style={{
                      width: "2.5px",
                      borderRadius: density === "lightweight" ? "0px" : "2px",
                      backgroundColor: "var(--lindo-accent)",
                    }}
                  />
                )}

                <span
                  className={cn(
                    "truncate min-w-0 flex-1",
                    level === 1 ? "lindo-text-sub font-medium" : "lindo-text-meta",
                    active && "font-semibold"
                  )}
                >
                  {heading.text}
                </span>

                {typeof heading.floorNumber === "number" && Number.isFinite(heading.floorNumber) && (
                  <span
                    className="lindo-text-caption tabular-nums whitespace-nowrap shrink-0"
                    style={{ color: "var(--lindo-ink-tertiary)" }}
                  >
                    #{Math.max(1, Math.floor(heading.floorNumber))}
                  </span>
                )}
              </button>
            );
          })}
        </nav>
      )}
    </section>
  );
}
