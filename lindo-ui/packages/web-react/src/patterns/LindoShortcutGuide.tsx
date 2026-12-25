import React from "react";
import { LindoDivider } from "../foundations/LindoDivider";
import { LindoKbd } from "../primitives/LindoFeedbackPrimitives";
import { cn } from "../utils/cn";

export interface LindoShortcutEntry {
  readonly id: string;
  readonly label: string;
  readonly keys: readonly string[];
  readonly description?: string;
}

export interface LindoShortcutGroup {
  readonly id: string;
  readonly title: string;
  readonly items: readonly LindoShortcutEntry[];
}

export interface LindoShortcutGuideProps {
  groups: readonly LindoShortcutGroup[];
  /** Multi-column desktop layout (clamped `1..3`, auto-collapses to 1 column on narrow screens; default `2`). */
  columns?: 1 | 2 | 3;
  title?: string;
  emptyLabel?: string;
  testId?: string;
  className?: string;
}

const SEPARATOR_KEYS = new Set(["或", "/", "+"]);

/**
 * Responsive grouped keyboard shortcut reference (`LD-SHORTCUT-GUIDE`):
 * - Semantic `<dl>/<dt>/<dd>` lists reusing `LindoKbd` + `LindoDivider` (flat hairline, zero boxed cards)
 * - Zero `LINDO_ICONS` import (100% tree-shakeable)
 */
export function LindoShortcutGuide({
  groups,
  columns = 2,
  title,
  emptyLabel = "暂无快捷键",
  testId,
  className,
}: LindoShortcutGuideProps): React.ReactElement {
  const nonEmptyGroups = groups.filter((g) => g.items.length > 0);
  const gridColsClass =
    columns <= 1
      ? "grid-cols-1"
      : columns >= 3
        ? "grid-cols-1 md:grid-cols-2 lg:grid-cols-3"
        : "grid-cols-1 md:grid-cols-2";

  return (
    <section
      aria-label={title ?? "操作快捷键"}
      data-testid={testId}
      className={cn("flex flex-col gap-3 w-full min-w-0", className)}
    >
      {title && (
        <h2
          className="lindo-text-title m-0"
          style={{ color: "var(--lindo-ink-primary)" }}
        >
          {title}
        </h2>
      )}

      {nonEmptyGroups.length === 0 ? (
        <div
          role="status"
          className="py-6 text-center lindo-text-meta"
          style={{ color: "var(--lindo-ink-tertiary)" }}
        >
          {emptyLabel}
        </div>
      ) : (
        <div className={cn("grid gap-x-8 gap-y-5 w-full min-w-0", gridColsClass)}>
          {nonEmptyGroups.map((group) => (
            <div key={group.id} data-lindo-shortcut-group={group.id} className="flex flex-col min-w-0">
              <h3
                className="lindo-text-caption font-semibold pb-1.5 m-0"
                style={{ color: "var(--lindo-active-chip-fg)" }}
              >
                {group.title}
              </h3>
              <LindoDivider soft className="mb-1.5" />

              <dl className="flex flex-col m-0">
                {group.items.map((entry) => (
                  <div
                    key={entry.id}
                    className="flex items-center justify-between gap-3 py-1.5 min-h-[34px]"
                  >
                    <dt className="flex flex-col min-w-0 flex-1">
                      <span
                        className="lindo-text-meta break-words"
                        style={{ color: "var(--lindo-ink-primary)" }}
                      >
                        {entry.label}
                      </span>
                      {entry.description && (
                        <small
                          className="lindo-text-caption mt-0.5 break-words"
                          style={{ color: "var(--lindo-ink-tertiary)" }}
                        >
                          {entry.description}
                        </small>
                      )}
                    </dt>
                    <dd className="flex items-center gap-1 shrink-0 m-0 flex-wrap justify-end">
                      {entry.keys.map((key, keyIdx) => {
                        const isInteriorSeparator =
                          keyIdx > 0 &&
                          keyIdx < entry.keys.length - 1 &&
                          SEPARATOR_KEYS.has(key);
                        return isInteriorSeparator ? (
                          <span
                            key={`${entry.id}-sep-${keyIdx}`}
                            className="lindo-text-caption px-0.5"
                            style={{ color: "var(--lindo-ink-tertiary)" }}
                          >
                            {key}
                          </span>
                        ) : (
                          <LindoKbd key={`${entry.id}-k-${keyIdx}`}>{key}</LindoKbd>
                        );
                      })}
                    </dd>
                  </div>
                ))}
              </dl>
            </div>
          ))}
        </div>
      )}
    </section>
  );
}
