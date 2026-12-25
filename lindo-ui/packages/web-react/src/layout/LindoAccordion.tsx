import React, { useId, useState } from "react";
import { LindoDivider } from "../foundations/LindoDivider";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { ChevronDownIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export interface LindoAccordionItem {
  readonly key: string;
  readonly title: string;
  readonly subtitle?: string;
  /** Plain-text body fallback (e.g. Verification FAQ panels). */
  readonly summaryText?: string;
  readonly badgeText?: string;
  readonly disabled?: boolean;
}

export interface LindoAccordionProps {
  items: readonly LindoAccordionItem[];
  /** Controlled expanded keys. Omit for uncontrolled state seeded by `defaultExpandedKeys`. */
  expandedKeys?: readonly string[];
  defaultExpandedKeys?: readonly string[];
  onExpandedKeysChange?: (nextKeys: string[]) => void;
  allowMultiple?: boolean;
  showDividers?: boolean;
  /** Custom expanded content slot (e.g. `LD-193` nested setting rows). */
  itemContent?: (item: LindoAccordionItem) => React.ReactNode;
  testId?: string;
  className?: string;
}

/**
 * Flat hairline-separated accordion list (`LD-ACCORDION` / `LD-193`):
 * - Zero stacked card-in-card borders; >= 48px row height with centered single-line titles
 * - `aria-expanded` + `aria-controls` + `role="region"` pairing; respects `reduceMotion`
 * - Zero `<div>`-in-`<button>` and zero `LINDO_ICONS` import (100% tree-shakeable)
 */
export function LindoAccordion({
  items,
  expandedKeys,
  defaultExpandedKeys = [],
  onExpandedKeysChange,
  allowMultiple = true,
  showDividers = true,
  itemContent,
  testId,
  className,
}: LindoAccordionProps): React.ReactElement {
  const { reduceMotion } = useLindoTheme();
  const baseId = useId();
  const [innerKeys, setInnerKeys] = useState<string[]>(() => [...defaultExpandedKeys]);

  const activeKeys = expandedKeys ?? innerKeys;
  const activeSet = new Set(activeKeys);

  const toggleKey = (key: string) => {
    const isOpen = activeSet.has(key);
    let next: string[];
    if (isOpen) {
      next = activeKeys.filter((k) => k !== key);
    } else if (allowMultiple) {
      next = [...activeKeys, key];
    } else {
      next = [key];
    }

    if (expandedKeys === undefined) {
      setInnerKeys(next);
    }
    onExpandedKeysChange?.(next);
  };

  return (
    <div
      data-testid={testId}
      className={cn("flex flex-col w-full min-w-0", className)}
      style={{ backgroundColor: "var(--lindo-card-surface)" }}
    >
      {items.map((item, idx) => {
        const expanded = activeSet.has(item.key);
        const triggerId = `${baseId}-trigger-${idx}`;
        const panelId = `${baseId}-panel-${idx}`;
        const bodyNode = itemContent ? (
          itemContent(item)
        ) : item.summaryText ? (
          <p className="lindo-text-sub leading-relaxed m-0" style={{ color: "var(--lindo-ink-secondary)" }}>
            {item.summaryText}
          </p>
        ) : null;

        return (
          <div key={item.key} data-lindo-accordion-item={item.key} className="w-full min-w-0">
            <button
              id={triggerId}
              type="button"
              disabled={item.disabled}
              aria-expanded={expanded}
              aria-controls={panelId}
              onClick={() => {
                if (!item.disabled) toggleKey(item.key);
              }}
              className={cn(
                "w-full flex items-center justify-between gap-3 px-4 py-2.5 text-left lindo-interactive lindo-focus-ring lindo-touch-target",
                item.disabled ? "opacity-45 cursor-default" : "cursor-pointer"
              )}
              style={{
                minHeight: "48px",
                backgroundColor: "transparent",
                border: "none",
              }}
            >
              <span className="flex flex-col justify-center min-w-0 flex-1 gap-0.5">
                <span className="flex items-center gap-2 min-w-0">
                  <span
                    className="lindo-text-sub font-medium truncate"
                    style={{ color: "var(--lindo-ink-primary)" }}
                  >
                    {item.title}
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
                </span>
                {item.subtitle && (
                  <span
                    className="lindo-text-meta truncate"
                    style={{ color: "var(--lindo-ink-secondary)" }}
                  >
                    {item.subtitle}
                  </span>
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
                  transform: expanded ? "rotate(180deg)" : "rotate(0deg)",
                }}
              >
                <LindoIconSvg spec={ChevronDownIcon} size={16} />
              </span>
            </button>

            {expanded && (
              <div
                id={panelId}
                role="region"
                aria-labelledby={triggerId}
                className="px-4 pb-3.5 pt-0.5"
              >
                {bodyNode}
              </div>
            )}

            {showDividers && idx < items.length - 1 && <LindoDivider soft insetStart={16} />}
          </div>
        );
      })}
    </div>
  );
}
