import React from "react";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { LindoButtonBase } from "../primitives/LindoButtonCore";
import { LindoProgressBar } from "../primitives/LindoProgressBar";
import { AlertTriangleIcon, BarChartPollIcon, CheckIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export interface LindoPollOption {
  readonly id: string;
  readonly label: string;
  readonly votes?: number;
  /** Optional percentage override in `[0, 100]`; derived from `votes / totalVotes` when omitted. */
  readonly percent?: number;
}

export interface LindoPollCardProps {
  title?: string;
  options: readonly LindoPollOption[];
  multiple?: boolean;
  minSelections?: number;
  maxSelections?: number;
  selectedIds: readonly string[];
  onToggleOption: (optionId: string) => void;
  totalVotes?: number;
  hasVoted?: boolean;
  /** Show results explicitly (results also show automatically when `hasVoted || closed`). */
  showResults?: boolean;
  closed?: boolean;
  submitting?: boolean;
  errorText?: string;
  onSubmitVote?: () => void;
  onRevokeVote?: () => void;
  onToggleResults?: () => void;
  testId?: string;
  className?: string;
}

function resolveOptionPercent(option: LindoPollOption, totalVotes: number): number {
  if (typeof option.percent === "number" && Number.isFinite(option.percent)) {
    return Math.max(0, Math.min(100, Math.round(option.percent)));
  }
  const votes = Math.max(0, option.votes ?? 0);
  if (totalVotes <= 0) return 0;
  return Math.max(0, Math.min(100, Math.round((votes / totalVotes) * 100)));
}

/**
 * Interactive community poll card (`LD-POLL-CARD`):
 * - Calm single-border hierarchy (`subtleSurface` card + `cardSurface` rows), hollow radio ring + `8.5px` inner dot
 * - In-row translucent result wash behind text + slim bottom-edge `LindoProgressBar` strip + header results toggle
 * - Zero `<div>`-in-`<button>` and zero `LINDO_ICONS` import (100% tree-shakeable)
 */
export function LindoPollCard({
  title = "投票",
  options,
  multiple = false,
  minSelections = 1,
  maxSelections,
  selectedIds,
  onToggleOption,
  totalVotes = 0,
  hasVoted = false,
  showResults = false,
  closed = false,
  submitting = false,
  errorText,
  onSubmitVote,
  onRevokeVote,
  onToggleResults,
  testId,
  className,
}: LindoPollCardProps): React.ReactElement {
  const { density, reduceMotion } = useLindoTheme();
  const isLightweight = density === "lightweight";
  const cardRadius = isLightweight ? "0px" : "var(--lindo-radius-md)";
  const rowRadius = isLightweight ? "0px" : "var(--lindo-radius-sm)";
  const badgeRadius = isLightweight ? "0px" : "var(--lindo-radius-xs)";

  const selectedSet = new Set(selectedIds);
  const safeMin = Math.max(1, Math.floor(minSelections));
  const safeMax = Math.max(
    safeMin,
    Math.floor(maxSelections ?? (multiple ? Math.max(1, options.length) : 1))
  );
  const displayingResults = showResults || hasVoted || closed;
  const canInteractOptions = !closed && !hasVoted && !submitting;
  const selectionValid = selectedIds.length >= safeMin && selectedIds.length <= safeMax;

  return (
    <section
      aria-label={title}
      data-testid={testId}
      data-lindo-poll-closed={closed ? "true" : "false"}
      data-lindo-poll-voted={hasVoted ? "true" : "false"}
      className={cn("flex flex-col gap-3 p-3.5 w-full min-w-0", className)}
      style={{
        borderRadius: cardRadius,
        backgroundColor: "var(--lindo-subtle-surface)",
        border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
      }}
    >
      {/* Header with inline results toggle */}
      <div className="flex items-center justify-between gap-2 min-w-0">
        <div className="flex items-center gap-2 min-w-0">
          <LindoIconSvg
            spec={BarChartPollIcon}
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
        </div>

        <div className="flex items-center gap-1.5 shrink-0">
          {multiple && !closed && (
            <span
              className="lindo-text-caption whitespace-nowrap"
              style={{ color: "var(--lindo-ink-tertiary)" }}
            >
              {safeMin === safeMax ? `选 ${safeMin} 项` : `可选 ${safeMin}–${safeMax} 项`}
            </span>
          )}
          {onToggleResults && !hasVoted && !closed && (
            <button
              type="button"
              disabled={submitting}
              onClick={onToggleResults}
              className="inline-flex items-center px-2 py-0.5 lindo-text-caption font-medium whitespace-nowrap lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer"
              style={{
                minHeight: "26px",
                borderRadius: isLightweight ? "0px" : "var(--lindo-radius-pill)",
                color: "var(--lindo-accent)",
                backgroundColor: "transparent",
                border: "none",
              }}
            >
              {showResults ? "返回投票" : "查看结果"}
            </button>
          )}
          {hasVoted && (
            <span
              className="inline-flex items-center px-2 py-0.5 lindo-text-caption font-medium whitespace-nowrap"
              style={{
                borderRadius: badgeRadius,
                backgroundColor: "var(--lindo-success-bg)",
                color: "var(--lindo-success)",
              }}
            >
              已投票
            </span>
          )}
          {closed && (
            <span
              className="inline-flex items-center px-2 py-0.5 lindo-text-caption font-medium whitespace-nowrap"
              style={{
                borderRadius: badgeRadius,
                backgroundColor: "var(--lindo-card-surface)",
                color: "var(--lindo-ink-secondary)",
              }}
            >
              已结束
            </span>
          )}
        </div>
      </div>

      {/* Options */}
      <div
        role={multiple ? "group" : "radiogroup"}
        aria-label={title}
        className="flex flex-col gap-2 w-full min-w-0"
      >
        {options.map((opt) => {
          const isSelected = selectedSet.has(opt.id);
          const pct = resolveOptionPercent(opt, totalVotes);
          const reachedMax = multiple && selectedIds.length >= safeMax && !isSelected;
          const optionDisabled = !canInteractOptions || reachedMax;
          const votes = Math.max(0, opt.votes ?? 0);

          const fillOverlay = displayingResults ? (
            <span
              aria-hidden="true"
              className={cn(
                "pointer-events-none absolute inset-y-0 left-0",
                !reduceMotion && "transition-[width] duration-200 ease-out"
              )}
              style={{
                width: `${pct}%`,
                backgroundColor: isSelected
                  ? "color-mix(in srgb, var(--lindo-accent) 16%, transparent)"
                  : "color-mix(in srgb, var(--lindo-ink-tertiary) 11%, transparent)",
              }}
            />
          ) : null;

          if (displayingResults && !canInteractOptions) {
            return (
              <div
                key={opt.id}
                data-lindo-poll-option={opt.id}
                data-selected={isSelected ? "true" : "false"}
                className="relative flex flex-col w-full min-w-0 overflow-hidden"
                style={{
                  borderRadius: rowRadius,
                  backgroundColor: "var(--lindo-card-surface)",
                  border: isSelected
                    ? "var(--lindo-hairline-width) solid color-mix(in srgb, var(--lindo-accent) 45%, var(--lindo-hairline-soft))"
                    : "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)",
                }}
              >
                {fillOverlay}
                <div className="relative z-10 flex items-center justify-between gap-2 px-3 py-2.5 min-w-0">
                  <span className="inline-flex items-center gap-1.5 min-w-0">
                    {isSelected && (
                      <LindoIconSvg
                        spec={CheckIcon}
                        size={13}
                        className="shrink-0"
                        style={{ color: "var(--lindo-accent)" }}
                      />
                    )}
                    <span
                      className={cn("lindo-text-sub truncate", isSelected && "font-medium")}
                      style={{ color: "var(--lindo-ink-primary)" }}
                    >
                      {opt.label}
                    </span>
                  </span>
                  <span
                    className="lindo-text-caption tabular-nums whitespace-nowrap shrink-0"
                    style={{
                      color: isSelected ? "var(--lindo-accent)" : "var(--lindo-ink-secondary)",
                    }}
                  >
                    {pct}% ({votes} 票)
                  </span>
                </div>
                <div className="relative z-10">
                  <LindoProgressBar
                    progress={pct / 100}
                    height={3}
                    tone={isSelected ? "accent" : "neutral"}
                  />
                </div>
              </div>
            );
          }

          return (
            <div
              key={opt.id}
              data-lindo-poll-option={opt.id}
              data-selected={isSelected ? "true" : "false"}
              className="relative flex flex-col w-full min-w-0 overflow-hidden"
              style={{
                borderRadius: rowRadius,
                backgroundColor: "var(--lindo-card-surface)",
                border: isSelected
                  ? "var(--lindo-hairline-width) solid color-mix(in srgb, var(--lindo-accent) 55%, var(--lindo-hairline-soft))"
                  : "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)",
              }}
            >
              {fillOverlay}
              <button
                type="button"
                role={multiple ? "checkbox" : "radio"}
                aria-checked={isSelected}
                disabled={optionDisabled}
                onClick={() => onToggleOption(opt.id)}
                className={cn(
                  "relative z-10 w-full flex items-center justify-between gap-2 px-3 py-2 text-left lindo-interactive lindo-focus-ring lindo-touch-target",
                  optionDisabled ? "opacity-55 cursor-default" : "cursor-pointer"
                )}
                style={{
                  minHeight: "42px",
                  borderRadius: rowRadius,
                  backgroundColor: "transparent",
                  border: "none",
                }}
              >
                <span className="inline-flex items-center gap-2.5 min-w-0">
                  {multiple ? (
                    <span
                      aria-hidden="true"
                      className="inline-flex items-center justify-center shrink-0"
                      style={{
                        width: "17px",
                        height: "17px",
                        borderRadius: isLightweight ? "0px" : "4px",
                        backgroundColor: isSelected ? "var(--lindo-accent)" : "transparent",
                        border: isSelected
                          ? "1.5px solid var(--lindo-accent)"
                          : "1.5px solid var(--lindo-ink-tertiary)",
                        color: "var(--lindo-publish-fg)",
                      }}
                    >
                      {isSelected && <LindoIconSvg spec={CheckIcon} size={11} />}
                    </span>
                  ) : (
                    <span
                      aria-hidden="true"
                      className="inline-flex items-center justify-center shrink-0 rounded-full"
                      style={{
                        width: "18px",
                        height: "18px",
                        border: isSelected
                          ? "1.5px solid var(--lindo-accent)"
                          : "1.5px solid var(--lindo-ink-tertiary)",
                      }}
                    >
                      {isSelected && (
                        <span
                          className="rounded-full"
                          style={{
                            width: "8.5px",
                            height: "8.5px",
                            backgroundColor: "var(--lindo-accent)",
                          }}
                        />
                      )}
                    </span>
                  )}

                  <span
                    className={cn("lindo-text-sub truncate", isSelected && "font-medium")}
                    style={{ color: "var(--lindo-ink-primary)" }}
                  >
                    {opt.label}
                  </span>
                </span>

                {displayingResults && (
                  <span
                    className="lindo-text-caption tabular-nums whitespace-nowrap shrink-0"
                    style={{
                      color: isSelected ? "var(--lindo-accent)" : "var(--lindo-ink-secondary)",
                    }}
                  >
                    {pct}% ({votes} 票)
                  </span>
                )}
              </button>

              {displayingResults && (
                <div className="relative z-10">
                  <LindoProgressBar
                    progress={pct / 100}
                    height={3}
                    tone={isSelected ? "accent" : "neutral"}
                  />
                </div>
              )}
            </div>
          );
        })}
      </div>

      {/* Error alert */}
      {errorText && (
        <div
          role="alert"
          className="flex items-center gap-1.5 px-2.5 py-1.5 lindo-text-caption"
          style={{
            borderRadius: badgeRadius,
            backgroundColor: "var(--lindo-danger-bg)",
            color: "var(--lindo-danger)",
            border: "var(--lindo-hairline-width) solid var(--lindo-danger-border)",
          }}
        >
          <LindoIconSvg spec={AlertTriangleIcon} size={13} className="shrink-0" />
          <span>{errorText}</span>
        </div>
      )}

      {/* Footer actions */}
      <div className="flex flex-wrap items-center justify-between gap-2 pt-0.5">
        <span
          className="lindo-text-caption tabular-nums"
          style={{ color: "var(--lindo-ink-tertiary)" }}
        >
          共 {Math.max(0, totalVotes)} 票
        </span>

        <div className="flex flex-wrap items-center gap-2">
          {hasVoted && !closed && onRevokeVote && (
            <LindoButtonBase
              size="sm"
              variant="tonal"
              loading={submitting}
              onClick={onRevokeVote}
            >
              撤销投票
            </LindoButtonBase>
          )}

          {!hasVoted && !closed && onSubmitVote && (
            <LindoButtonBase
              size="sm"
              variant="primary"
              loading={submitting}
              disabled={!selectionValid}
              onClick={onSubmitVote}
            >
              提交投票
            </LindoButtonBase>
          )}
        </div>
      </div>
    </section>
  );
}
