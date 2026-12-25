import React from "react";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { isLindoHolographicTitle, LINDO_SITE_IDENTITY } from "../tokens/community";
import { EditIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export interface LindoPostHeaderLineProps {
  authorName: string;
  authorUsername?: string;
  /** Shows compact `"楼主"` accent badge (default `false`). */
  isOp?: boolean;
  /** Optional user title tag (supports official holographic & merchant gold styling). */
  titleTag?: string;
  merchantGroupTitle?: boolean;
  floorNumber?: number;
  timestamp?: string;
  edited?: boolean;
  onAuthorClick?: () => void;
  onInspectRevisions?: () => void;
  trailing?: React.ReactNode;
  testId?: string;
  className?: string;
}

/**
 * Adaptive 1-line / 2-line post floor header (`LD-POST-HEADER`):
 * - Keeps author identity and `#floor · timestamp` crisp on 1 baseline when room allows,
 *   and wraps cleanly to 2 lines when width drops below metadata minimum (~108px) so nothing crushes
 * - Strict sibling interactive buttons (`onAuthorClick`, `onInspectRevisions`, `trailing`)
 * - Zero `<div>`-in-`<button>` and zero `LINDO_ICONS` import (100% tree-shakeable)
 */
export function LindoPostHeaderLine({
  authorName,
  authorUsername,
  isOp = false,
  titleTag,
  merchantGroupTitle = false,
  floorNumber,
  timestamp,
  edited = false,
  onAuthorClick,
  onInspectRevisions,
  trailing,
  testId,
  className,
}: LindoPostHeaderLineProps): React.ReactElement {
  const { mode, density } = useLindoTheme();
  const isLightweight = density === "lightweight";
  const badgeRadius = isLightweight ? "0px" : "var(--lindo-radius-xs)";
  const cleanTitle = titleTag?.trim() ?? "";
  const cleanUsername = authorUsername?.trim().replace(/^@+/, "") ?? "";
  const useHolo = !isLightweight && cleanTitle.length > 0 && isLindoHolographicTitle(cleanTitle);
  const hasMeta =
    (typeof floorNumber === "number" && Number.isFinite(floorNumber)) ||
    Boolean(timestamp) ||
    edited ||
    Boolean(trailing);

  const authorNode = (
    <span className="inline-flex items-baseline gap-1 min-w-0 max-w-full">
      <span
        className="lindo-text-sub font-semibold truncate"
        style={{ color: "var(--lindo-ink-primary)" }}
      >
        {authorName}
      </span>
      {cleanUsername && (
        <span
          className="lindo-text-caption truncate"
          style={{ color: "var(--lindo-ink-tertiary)" }}
        >
          @{cleanUsername}
        </span>
      )}
    </span>
  );

  return (
    <div
      data-testid={testId}
      className={cn(
        "flex flex-wrap items-center justify-between gap-x-2 gap-y-1 w-full min-w-0",
        className
      )}
    >
      {/* Primary identity cluster */}
      <div className="flex flex-wrap items-center gap-x-1.5 gap-y-0.5 min-w-0 flex-1 basis-[140px]">
        {onAuthorClick ? (
          <button
            type="button"
            onClick={onAuthorClick}
            className="inline-flex items-center min-w-0 max-w-full text-left px-0.5 py-0.5 -mx-0.5 lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer"
            style={{
              borderRadius: badgeRadius,
              backgroundColor: "transparent",
              border: "none",
            }}
          >
            {authorNode}
          </button>
        ) : (
          <span className="inline-flex items-center min-w-0 max-w-full">{authorNode}</span>
        )}

        {isOp && (
          <span
            className="inline-flex items-center px-1.5 py-0.5 lindo-text-caption font-medium whitespace-nowrap shrink-0"
            style={{
              borderRadius: badgeRadius,
              backgroundColor: "var(--lindo-active-chip-bg)",
              color: "var(--lindo-active-chip-fg)",
            }}
          >
            楼主
          </span>
        )}

        {cleanTitle.length > 0 &&
          (useHolo ? (
            <span
              data-lindo-title-style="holographic"
              className="inline-block lindo-text-caption font-medium truncate max-w-[160px]"
              style={{
                backgroundImage: `linear-gradient(90deg, ${(mode === "dark"
                  ? LINDO_SITE_IDENTITY.holographicGradientDark
                  : LINDO_SITE_IDENTITY.holographicGradientLight
                ).join(", ")})`,
                WebkitBackgroundClip: "text",
                backgroundClip: "text",
                color: "transparent",
              }}
            >
              {cleanTitle}
            </span>
          ) : (
            <span
              data-lindo-title-style={merchantGroupTitle && !isLightweight ? "merchant" : "neutral"}
              className="inline-block lindo-text-caption truncate max-w-[160px]"
              style={{
                color:
                  !isLightweight && merchantGroupTitle
                    ? LINDO_SITE_IDENTITY.glowColors.gold
                    : isLightweight
                      ? "var(--lindo-ink-tertiary)"
                      : "var(--lindo-ink-secondary)",
              }}
            >
              {cleanTitle}
            </span>
          ))}
      </div>

      {/* Trailing floor / timestamp / edited / slot cluster */}
      {hasMeta && (
        <div className="flex items-center justify-end gap-1.5 shrink-0 ml-auto min-w-[108px]">
          {typeof floorNumber === "number" && Number.isFinite(floorNumber) && (
            <span
              className="lindo-text-caption tabular-nums whitespace-nowrap"
              style={{ color: "var(--lindo-ink-tertiary)" }}
            >
              #{Math.max(1, Math.floor(floorNumber))}
            </span>
          )}

          {typeof floorNumber === "number" && Number.isFinite(floorNumber) && timestamp && (
            <span aria-hidden="true" className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
              ·
            </span>
          )}

          {timestamp && (
            <span
              className="lindo-text-caption tabular-nums whitespace-nowrap"
              style={{ color: "var(--lindo-ink-tertiary)" }}
            >
              {timestamp}
            </span>
          )}

          {edited &&
            (onInspectRevisions ? (
              <button
                type="button"
                aria-label="查看编辑记录"
                title="查看编辑记录"
                onClick={onInspectRevisions}
                className="inline-flex items-center gap-0.5 px-1.5 py-0.5 lindo-text-caption whitespace-nowrap lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer"
                style={{
                  minHeight: "24px",
                  borderRadius: badgeRadius,
                  color: "var(--lindo-ink-secondary)",
                  backgroundColor: "transparent",
                  border: "none",
                }}
              >
                <LindoIconSvg spec={EditIcon} size={12} />
                <span>已编辑</span>
              </button>
            ) : (
              <span
                className="inline-flex items-center gap-0.5 lindo-text-caption whitespace-nowrap"
                style={{ color: "var(--lindo-ink-tertiary)" }}
              >
                <LindoIconSvg spec={EditIcon} size={12} />
                <span>已编辑</span>
              </span>
            ))}

          {trailing && <div className="inline-flex items-center gap-1 shrink-0">{trailing}</div>}
        </div>
      )}
    </div>
  );
}
