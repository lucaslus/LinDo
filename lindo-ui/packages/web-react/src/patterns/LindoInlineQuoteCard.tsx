import React, { useState } from "react";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { ArrowRightIcon, ChevronDownIcon, ChevronUpIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export interface LindoInlineQuoteCardProps {
  authorName: string;
  authorUsername?: string;
  authorAvatar?: string;
  /** Displays compact `"楼主"` accent badge (default `false`). */
  isOp?: boolean;
  /** Optional source floor number rendered as `#N` (`tabular-nums`). */
  floorNumber?: number;
  excerpt: string;
  fullContent?: string;
  /** Optional rich expanded body slot overriding `fullContent`. */
  expandedContent?: React.ReactNode;
  /** Defaults to `Boolean(fullContent || expandedContent)`. */
  expandable?: boolean;
  /** Controlled expanded state. Omit for uncontrolled mode seeded by `defaultExpanded`. */
  expanded?: boolean;
  defaultExpanded?: boolean;
  onExpandedChange?: (next: boolean) => void;
  onJumpToSource?: () => void;
  jumpLabel?: string;
  testId?: string;
  className?: string;
}

/**
 * In-post collapsible Discourse quote block (`LD-INLINE-QUOTE`):
 * - Left 2.5px accent rail + `subtleSurface` + `radius.sm` (0px in lightweight mode)
 * - Strict sibling expand & jump-to-source buttons (ZERO nested `<button>`, ZERO `<div>`-in-`<button>`)
 * - Zero `LINDO_ICONS` import (100% tree-shakeable)
 */
export function LindoInlineQuoteCard({
  authorName,
  authorUsername,
  authorAvatar,
  isOp = false,
  floorNumber,
  excerpt,
  fullContent,
  expandedContent,
  expandable,
  expanded,
  defaultExpanded = false,
  onExpandedChange,
  onJumpToSource,
  jumpLabel = "跳转原楼",
  testId,
  className,
}: LindoInlineQuoteCardProps): React.ReactElement {
  const { density } = useLindoTheme();
  const [innerExpanded, setInnerExpanded] = useState(defaultExpanded);

  const canExpand = expandable ?? Boolean(fullContent || expandedContent);
  const isExpanded = expanded ?? innerExpanded;
  const radius = density === "lightweight" ? "0px" : "var(--lindo-radius-sm)";
  const avatarRadius = density === "lightweight" ? "0px" : "var(--lindo-radius-pill)";
  const cleanUsername = authorUsername?.trim().replace(/^@+/, "") ?? "";
  const initial = (authorName || cleanUsername || "?").trim().slice(0, 1).toUpperCase();

  const toggleExpanded = () => {
    if (!canExpand) return;
    const next = !isExpanded;
    if (expanded === undefined) {
      setInnerExpanded(next);
    }
    onExpandedChange?.(next);
  };

  return (
    <aside
      aria-label={`引用 ${authorName}`}
      data-testid={testId}
      data-lindo-quote-expanded={isExpanded ? "true" : "false"}
      className={cn("flex flex-col gap-1.5 px-3 py-2.5 w-full min-w-0", className)}
      style={{
        borderRadius: radius,
        backgroundColor: "var(--lindo-subtle-surface)",
        border: "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)",
        borderLeft: "2.5px solid var(--lindo-accent)",
      }}
    >
      {/* Header row with strict sibling action buttons */}
      <div className="flex items-center justify-between gap-2 min-w-0">
        <div className="flex items-center gap-1.5 min-w-0 flex-1">
          {authorAvatar ? (
            <img
              src={authorAvatar}
              alt={authorName}
              className="shrink-0 object-cover"
              style={{
                width: "20px",
                height: "20px",
                borderRadius: avatarRadius,
                backgroundColor: "var(--lindo-card-surface)",
              }}
            />
          ) : (
            <span
              aria-hidden="true"
              className="inline-flex items-center justify-center shrink-0 font-semibold"
              style={{
                width: "20px",
                height: "20px",
                fontSize: "10.5px",
                borderRadius: avatarRadius,
                backgroundColor: "var(--lindo-card-surface)",
                color: "var(--lindo-ink-secondary)",
                border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
              }}
            >
              {initial}
            </span>
          )}

          <span
            className="lindo-text-caption font-semibold truncate"
            style={{ color: "var(--lindo-ink-primary)" }}
          >
            {authorName}
          </span>

          {cleanUsername && (
            <span
              className="lindo-text-caption truncate hidden sm:inline"
              style={{ color: "var(--lindo-ink-tertiary)" }}
            >
              @{cleanUsername}
            </span>
          )}

          {isOp && (
            <span
              className="inline-flex items-center px-1.5 py-0.5 lindo-text-caption font-medium whitespace-nowrap shrink-0"
              style={{
                borderRadius: density === "lightweight" ? "0px" : "var(--lindo-radius-xs)",
                backgroundColor: "var(--lindo-active-chip-bg)",
                color: "var(--lindo-active-chip-fg)",
              }}
            >
              楼主
            </span>
          )}

          {typeof floorNumber === "number" && Number.isFinite(floorNumber) && (
            <span
              className="lindo-text-caption tabular-nums whitespace-nowrap shrink-0"
              style={{ color: "var(--lindo-ink-tertiary)" }}
            >
              #{Math.max(1, Math.floor(floorNumber))}
            </span>
          )}
        </div>

        {(canExpand || onJumpToSource) && (
          <div className="flex items-center gap-1 shrink-0">
            {canExpand && (
              <button
                type="button"
                aria-expanded={isExpanded}
                aria-label={isExpanded ? "收起引用" : "展开引用"}
                title={isExpanded ? "收起引用" : "展开引用"}
                onClick={toggleExpanded}
                className="inline-flex items-center gap-0.5 px-1.5 py-0.5 lindo-text-caption whitespace-nowrap lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer"
                style={{
                  minHeight: "26px",
                  borderRadius: density === "lightweight" ? "0px" : "var(--lindo-radius-xs)",
                  color: "var(--lindo-ink-secondary)",
                  backgroundColor: "transparent",
                  border: "none",
                }}
              >
                <LindoIconSvg spec={isExpanded ? ChevronUpIcon : ChevronDownIcon} size={13} />
                <span>{isExpanded ? "收起" : "展开"}</span>
              </button>
            )}

            {onJumpToSource && (
              <button
                type="button"
                aria-label={jumpLabel}
                title={jumpLabel}
                onClick={onJumpToSource}
                className="inline-flex items-center gap-0.5 px-2 py-0.5 lindo-text-caption whitespace-nowrap lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer"
                style={{
                  minHeight: "26px",
                  borderRadius: density === "lightweight" ? "0px" : "var(--lindo-radius-pill)",
                  color: "var(--lindo-accent)",
                  backgroundColor: "var(--lindo-card-surface)",
                  border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
                }}
              >
                <span>{jumpLabel}</span>
                <LindoIconSvg spec={ArrowRightIcon} size={12} />
              </button>
            )}
          </div>
        )}
      </div>

      {/* Quote body */}
      <div
        className="lindo-text-sub leading-relaxed break-words"
        style={{ color: "var(--lindo-ink-secondary)" }}
      >
        {isExpanded ? (
          expandedContent ?? (
            <p className="m-0 whitespace-pre-wrap">{fullContent ?? excerpt}</p>
          )
        ) : (
          <p className="m-0 line-clamp-3 whitespace-pre-wrap">{excerpt}</p>
        )}
      </div>
    </aside>
  );
}
