import React, { useId, useState } from "react";
import { LindoDivider } from "../foundations/LindoDivider";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { ChevronDownIcon, PinIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export interface LindoPinnedTopicItem {
  readonly id: string;
  readonly title: string;
  readonly unread?: boolean;
  readonly category?: string;
  readonly timeAgo?: string;
}

export interface LindoPinnedTopicsBarProps {
  items: readonly LindoPinnedTopicItem[];
  onSelect: (item: LindoPinnedTopicItem) => void;
  /** Controlled expanded state. Omit for uncontrolled mode seeded by `defaultExpanded`. */
  expanded?: boolean;
  defaultExpanded?: boolean;
  onExpandedChange?: (next: boolean) => void;
  pinnedLabel?: string;
  showDivider?: boolean;
  testId?: string;
  className?: string;
}

/**
 * Collapsible feed-top pinned topics bar (`LD-PINNED-BAR`):
 * - Collapsed shows Pin icon + count + first title preview + unread dot; expanded shows flat hairline rows
 * - Zero `<div>`-in-`<button>`, respects `reduceMotion`, zero `LINDO_ICONS` import
 */
export function LindoPinnedTopicsBar({
  items,
  onSelect,
  expanded,
  defaultExpanded = false,
  onExpandedChange,
  pinnedLabel = "置顶",
  showDivider = true,
  testId,
  className,
}: LindoPinnedTopicsBarProps): React.ReactElement | null {
  const { density, reduceMotion } = useLindoTheme();
  const listId = useId();
  const [innerExpanded, setInnerExpanded] = useState(defaultExpanded);

  if (items.length === 0) return null;

  const isExpanded = expanded ?? innerExpanded;
  const hasUnread = items.some((item) => Boolean(item.unread));
  const firstItem = items[0];
  const isLightweight = density === "lightweight";

  const toggle = () => {
    const next = !isExpanded;
    if (expanded === undefined) setInnerExpanded(next);
    onExpandedChange?.(next);
  };

  return (
    <section
      aria-label={`${items.length} 条${pinnedLabel}话题`}
      data-testid={testId}
      data-lindo-pinned-expanded={isExpanded ? "true" : "false"}
      className={cn("flex flex-col w-full min-w-0", className)}
      style={{ backgroundColor: "var(--lindo-card-surface)" }}
    >
      <button
        type="button"
        aria-expanded={isExpanded}
        aria-controls={listId}
        onClick={toggle}
        className="flex items-center justify-between gap-2.5 w-full px-4 py-2 text-left lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer"
        style={{
          minHeight: "44px",
          backgroundColor: "transparent",
          border: "none",
        }}
      >
        <span className="inline-flex items-center gap-2 min-w-0 flex-1">
          <span
            className="inline-flex items-center gap-1 px-1.5 py-0.5 lindo-text-caption font-medium tabular-nums whitespace-nowrap shrink-0"
            style={{
              borderRadius: isLightweight ? "0px" : "5px",
              backgroundColor:
                "color-mix(in srgb, var(--lindo-subtle-surface) 55%, var(--lindo-card-surface))",
              color: "var(--lindo-ink-secondary)",
              border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
            }}
          >
            <LindoIconSvg
              spec={PinIcon}
              size={12}
              className="shrink-0"
              style={{ color: "var(--lindo-ink-tertiary)" }}
            />
            <span>
              {items.length} {pinnedLabel}
            </span>
          </span>
          {!isExpanded && firstItem && (
            <span
              className="lindo-text-meta truncate min-w-0 flex-1"
              style={{ color: "var(--lindo-ink-primary)" }}
            >
              {firstItem.title}
            </span>
          )}
          {!isExpanded && hasUnread && (
            <>
              <span
                aria-hidden="true"
                className="inline-block shrink-0"
                style={{
                  width: "5.5px",
                  height: "5.5px",
                  borderRadius: "var(--lindo-radius-pill)",
                  backgroundColor: "var(--lindo-accent)",
                }}
              />
              <span className="sr-only">包含未读置顶</span>
            </>
          )}
        </span>

        <span
          aria-hidden="true"
          className={cn(
            "inline-flex items-center justify-center shrink-0",
            !reduceMotion && "transition-transform duration-150"
          )}
          style={{
            color: "var(--lindo-ink-tertiary)",
            transform: isExpanded ? "rotate(180deg)" : "rotate(0deg)",
          }}
        >
          <LindoIconSvg spec={ChevronDownIcon} size={15} />
        </span>
      </button>

      {isExpanded && (
        <div id={listId} className="flex flex-col w-full">
          <LindoDivider soft />
          {items.map((item, idx) => (
            <React.Fragment key={item.id}>
              <button
                type="button"
                data-lindo-pinned-item={item.id}
                onClick={() => onSelect(item)}
                className="flex items-center justify-between gap-2.5 w-full px-4 py-2 text-left lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer"
                style={{
                  minHeight: "44px",
                  backgroundColor: "transparent",
                  border: "none",
                }}
              >
                <span className="inline-flex items-center gap-2 min-w-0 flex-1">
                  {item.unread && (
                    <>
                      <span
                        aria-hidden="true"
                        className="inline-block shrink-0"
                        style={{
                          width: "6px",
                          height: "6px",
                          borderRadius: "var(--lindo-radius-pill)",
                          backgroundColor: "var(--lindo-accent)",
                        }}
                      />
                      <span className="sr-only">未读</span>
                    </>
                  )}
                  <span
                    className={cn(
                      "lindo-text-sub truncate min-w-0 flex-1",
                      item.unread ? "font-medium" : "font-normal"
                    )}
                    style={{ color: "var(--lindo-ink-primary)" }}
                  >
                    {item.title}
                  </span>
                </span>

                {(item.category || item.timeAgo) && (
                  <span className="inline-flex items-center gap-2 shrink-0">
                    {item.category && (
                      <span
                        className="lindo-text-caption truncate max-w-[96px]"
                        style={{ color: "var(--lindo-ink-secondary)" }}
                      >
                        {item.category}
                      </span>
                    )}
                    {item.timeAgo && (
                      <span
                        className="lindo-text-caption tabular-nums whitespace-nowrap"
                        style={{ color: "var(--lindo-ink-tertiary)" }}
                      >
                        {item.timeAgo}
                      </span>
                    )}
                  </span>
                )}
              </button>
              {idx < items.length - 1 && <LindoDivider soft insetStart={16} />}
            </React.Fragment>
          ))}
        </div>
      )}

      {showDivider && <LindoDivider />}
    </section>
  );
}
