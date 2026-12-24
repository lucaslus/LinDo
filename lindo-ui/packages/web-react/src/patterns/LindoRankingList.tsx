import React from "react";
import { LindoSegmentedControl } from "../forms/LindoChoiceControls";
import { LindoListRow, LindoSectionHeader } from "../layout/LindoListRow";
import type { LindoIconName } from "../tokens/icons";
import { cn } from "../utils/cn";

export interface LindoRankingItem {
  readonly id: string;
  readonly rank: number;
  readonly title: string;
  /** Optional right-aligned stats (e.g. "155 回复 · 6k 浏览"). */
  readonly stats?: string;
  /** Optional secondary category/tag line; when omitted, row stays single-line vertically centered. */
  readonly category?: string;
  readonly trailing?: React.ReactNode;
}

export interface LindoRankingListProps<P extends string = string> {
  /** Optional section header title; omit when parent page already renders its own header. */
  title?: string;
  icon?: LindoIconName;
  items: readonly LindoRankingItem[];
  period?: P;
  periodOptions?: readonly { readonly value: P; readonly label: string }[];
  onPeriodChange?: (next: P) => void;
  /** Optional right-side header action (e.g. refresh icon button seen in Lindo 热门话题). */
  headerAction?: React.ReactNode;
  onSelectItem?: (item: LindoRankingItem) => void;
  selectedId?: string;
  /** Highlight top N ranks with accent (default 1; pass 3 to match Lindo top-3 highlight). */
  highlightTopCount?: number;
  dense?: boolean;
  className?: string;
}

/**
 * Editorial flat RankingList (`LD-RANK-LIST`):
 * - Zero outer rounded grey card wrapper; flat hairline-separated rows
 * - Constrained max-width (840px) so title and stats never stretch across a 600px gap
 * - Top ranks use brand accent (NEVER danger red); remaining stay neutral inkSecondary
 */
export function LindoRankingList<P extends string = string>({
  title,
  icon,
  items,
  period,
  periodOptions,
  onPeriodChange,
  headerAction,
  onSelectItem,
  selectedId,
  highlightTopCount = 1,
  dense = false,
  className,
}: LindoRankingListProps<P>): React.ReactElement {
  const showHeader = Boolean(title || headerAction || (period && periodOptions && onPeriodChange));

  return (
    <section
      className={cn("w-full", className)}
      style={{ maxWidth: "840px" }}
    >
      {showHeader && (
        <LindoSectionHeader
          title={title ?? ""}
          icon={icon}
          size="title"
          action={
            <div className="flex items-center gap-2">
              {period && periodOptions && onPeriodChange && (
                <LindoSegmentedControl
                  ariaLabel={`${title ?? "榜单"}周期`}
                  value={period}
                  onChange={onPeriodChange}
                  options={periodOptions}
                />
              )}
              {headerAction}
            </div>
          }
        />
      )}
      <div className="flex flex-col w-full">
        {items.map((item, idx) => {
          const isHighlighted = item.rank <= highlightTopCount;
          const hasCategory = Boolean(item.category);
          return (
            <LindoListRow
              key={item.id}
              dense={dense}
              selected={selectedId === item.id}
              showDivider={idx < items.length - 1}
              onClick={onSelectItem ? () => onSelectItem(item) : undefined}
              leading={
                <span
                  className="w-6 text-center tabular-nums font-semibold lindo-text-sub"
                  style={{
                    color: isHighlighted ? "var(--lindo-accent)" : "var(--lindo-ink-secondary)",
                  }}
                >
                  {item.rank}
                </span>
              }
              trailing={
                item.trailing ??
                (item.stats ? (
                  <span
                    className="lindo-text-meta tabular-nums whitespace-nowrap"
                    style={{ color: "var(--lindo-ink-tertiary)" }}
                  >
                    {item.stats}
                  </span>
                ) : undefined)
              }
            >
              <div className={cn("flex flex-col min-w-0", hasCategory && "gap-0.5")}>
                <span
                  className="lindo-text-body font-medium truncate"
                  style={{ color: "var(--lindo-ink-primary)" }}
                >
                  {item.title}
                </span>
                {hasCategory && (
                  <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
                    {item.category}
                  </span>
                )}
              </div>
            </LindoListRow>
          );
        })}
      </div>
    </section>
  );
}
