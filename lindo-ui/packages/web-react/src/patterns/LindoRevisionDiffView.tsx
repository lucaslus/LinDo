import React from "react";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { LindoButtonBase, LindoIconSvgButton } from "../primitives/LindoButtonCore";
import { LindoSpinner } from "../primitives/LindoFeedbackPrimitives";
import {
  AlertTriangleIcon,
  ChevronLeftIcon,
  ChevronRightIcon,
  HistoryClockIcon,
  RefreshIcon,
} from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export type LindoDiffSegmentKind = "unchanged" | "added" | "removed";

export interface LindoDiffSegment {
  readonly kind: LindoDiffSegmentKind;
  readonly text: string;
}

export interface LindoRevisionDiffViewProps {
  /** 1-based current revision number. */
  currentVersion: number;
  /** Total revision count (`>= 1`). */
  totalVersions: number;
  onVersionChange: (nextVersion: number) => void;
  authorName?: string;
  authorAvatar?: string;
  timestamp?: string;
  editReason?: string;
  titleDiff?: readonly LindoDiffSegment[];
  bodyDiff: readonly LindoDiffSegment[];
  loading?: boolean;
  errorText?: string;
  onRetry?: () => void;
  testId?: string;
  className?: string;
}

function renderDiffSegments(
  segments: readonly LindoDiffSegment[],
  segmentRadius: string
): React.ReactNode {
  return segments.map((seg, idx) => {
    if (seg.kind === "added") {
      return (
        <ins
          key={idx}
          data-lindo-diff-kind="added"
          className="no-underline px-0.5"
          style={{
            backgroundColor: "var(--lindo-success-bg)",
            color: "var(--lindo-success)",
            borderRadius: segmentRadius,
          }}
        >
          {seg.text}
        </ins>
      );
    }
    if (seg.kind === "removed") {
      return (
        <del
          key={idx}
          data-lindo-diff-kind="removed"
          className="line-through px-0.5"
          style={{
            backgroundColor: "var(--lindo-danger-bg)",
            color: "var(--lindo-danger)",
            borderRadius: segmentRadius,
          }}
        >
          {seg.text}
        </del>
      );
    }
    return (
      <span key={idx} data-lindo-diff-kind="unchanged">
        {seg.text}
      </span>
    );
  });
}

/**
 * Post edit-history revision diff viewer (`LD-REVISION-DIFF`):
 * - Version pager (`第 X / Y 版` with `tabular-nums`) and Prev/Next controls disabled at bounds
 * - Structured safe `<ins>` / `<del>` segment rendering (ZERO raw HTML injection!)
 * - Zero `LINDO_ICONS` import (100% tree-shakeable)
 */
export function LindoRevisionDiffView({
  currentVersion,
  totalVersions,
  onVersionChange,
  authorName,
  authorAvatar,
  timestamp,
  editReason,
  titleDiff,
  bodyDiff,
  loading = false,
  errorText,
  onRetry,
  testId,
  className,
}: LindoRevisionDiffViewProps): React.ReactElement {
  const { density } = useLindoTheme();
  const safeTotal = Math.max(1, Math.floor(Number.isFinite(totalVersions) ? totalVersions : 1));
  const safeCurrent = Math.max(
    1,
    Math.min(safeTotal, Math.floor(Number.isFinite(currentVersion) ? currentVersion : 1))
  );
  const canPrev = safeCurrent > 1 && !loading;
  const canNext = safeCurrent < safeTotal && !loading;

  const isLightweight = density === "lightweight";
  const radius = isLightweight ? "0px" : "var(--lindo-radius-sm)";
  const segmentRadius = isLightweight ? "0px" : "3px";
  const avatarRadius = isLightweight ? "0px" : "var(--lindo-radius-pill)";
  const initial = (authorName || "?").trim().slice(0, 1).toUpperCase();

  return (
    <section
      aria-label={`编辑记录 第 ${safeCurrent} / ${safeTotal} 版`}
      data-testid={testId}
      className={cn("flex flex-col w-full min-w-0", className)}
      style={{
        borderRadius: radius,
        backgroundColor: "var(--lindo-card-surface)",
        border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
      }}
    >
      {/* Version pager header */}
      <div
        className="flex flex-wrap items-center justify-between gap-2 px-3.5 py-2.5"
        style={{ borderBottom: "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)" }}
      >
        <div className="flex items-center gap-1.5 min-w-0">
          <LindoIconSvg
            spec={HistoryClockIcon}
            size={15}
            className="shrink-0"
            style={{ color: "var(--lindo-accent)" }}
          />
          <span
            className="lindo-text-sub font-semibold tabular-nums whitespace-nowrap"
            style={{ color: "var(--lindo-ink-primary)" }}
          >
            第 {safeCurrent} / {safeTotal} 版
          </span>
        </div>

        <div className="flex items-center gap-1 shrink-0">
          <LindoIconSvgButton
            iconSpec={ChevronLeftIcon}
            label="上一版本"
            size="sm"
            disabled={!canPrev}
            onClick={() => onVersionChange(Math.max(1, safeCurrent - 1))}
          />
          <LindoIconSvgButton
            iconSpec={ChevronRightIcon}
            label="下一版本"
            size="sm"
            disabled={!canNext}
            onClick={() => onVersionChange(Math.min(safeTotal, safeCurrent + 1))}
          />
        </div>
      </div>

      {/* Author & edit reason meta */}
      {(authorName || timestamp || editReason) && (
        <div
          className="flex flex-wrap items-center gap-2 px-3.5 py-2"
          style={{
            backgroundColor: "var(--lindo-subtle-surface)",
            borderBottom: "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)",
          }}
        >
          {authorName && (
            <div className="inline-flex items-center gap-1.5 min-w-0">
              {authorAvatar ? (
                <img
                  src={authorAvatar}
                  alt={authorName}
                  className="shrink-0 object-cover"
                  style={{
                    width: "22px",
                    height: "22px",
                    borderRadius: avatarRadius,
                  }}
                />
              ) : (
                <span
                  aria-hidden="true"
                  className="inline-flex items-center justify-center shrink-0 font-semibold"
                  style={{
                    width: "22px",
                    height: "22px",
                    fontSize: "11px",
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
                className="lindo-text-caption font-medium truncate"
                style={{ color: "var(--lindo-ink-primary)" }}
              >
                {authorName}
              </span>
            </div>
          )}

          {timestamp && (
            <span
              className="lindo-text-caption tabular-nums whitespace-nowrap"
              style={{ color: "var(--lindo-ink-tertiary)" }}
            >
              {timestamp}
            </span>
          )}

          {editReason && (
            <span
              className="lindo-text-caption truncate"
              style={{ color: "var(--lindo-ink-secondary)" }}
            >
              · {editReason}
            </span>
          )}
        </div>
      )}

      {/* Diff body */}
      <div className="flex flex-col gap-3 p-3.5 min-w-0 overflow-y-auto lindo-scroll">
        {loading ? (
          <div role="status" className="flex items-center justify-center gap-2 py-6">
            <LindoSpinner size={16} />
            <span className="lindo-text-meta" style={{ color: "var(--lindo-ink-secondary)" }}>
              正在加载修订记录…
            </span>
          </div>
        ) : errorText ? (
          <div
            role="alert"
            className="flex flex-col items-center justify-center gap-2.5 py-5 text-center"
          >
            <div
              className="inline-flex items-center gap-1.5 lindo-text-meta"
              style={{ color: "var(--lindo-danger)" }}
            >
              <LindoIconSvg spec={AlertTriangleIcon} size={15} />
              <span>{errorText}</span>
            </div>
            {onRetry && (
              <LindoButtonBase
                size="sm"
                variant="tonal"
                leadingNode={<LindoIconSvg spec={RefreshIcon} size={13} />}
                onClick={onRetry}
              >
                重试
              </LindoButtonBase>
            )}
          </div>
        ) : (
          <>
            {titleDiff && titleDiff.length > 0 && (
              <div className="flex flex-col gap-1">
                <span
                  className="lindo-text-caption font-medium"
                  style={{ color: "var(--lindo-ink-tertiary)" }}
                >
                  标题变更
                </span>
                <div
                  className="lindo-text-sub font-semibold leading-snug break-words px-2.5 py-2"
                  style={{
                    borderRadius: isLightweight ? "0px" : "var(--lindo-radius-xs)",
                    backgroundColor: "var(--lindo-subtle-surface)",
                    color: "var(--lindo-ink-primary)",
                  }}
                >
                  {renderDiffSegments(titleDiff, segmentRadius)}
                </div>
              </div>
            )}

            <div
              className="lindo-text-body leading-relaxed whitespace-pre-wrap break-words"
              style={{ color: "var(--lindo-ink-body)" }}
            >
              {bodyDiff.length > 0 ? (
                renderDiffSegments(bodyDiff, segmentRadius)
              ) : (
                <span className="lindo-text-meta" style={{ color: "var(--lindo-ink-tertiary)" }}>
                  本版本无正文差异
                </span>
              )}
            </div>
          </>
        )}
      </div>
    </section>
  );
}
