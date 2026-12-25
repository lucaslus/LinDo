import React, { useEffect, useState } from "react";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { LindoButtonBase } from "../primitives/LindoButtonCore";
import {
  AlertTriangleIcon,
  ChevronLeftIcon,
  ChevronRightIcon,
  UndoIcon,
} from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export interface LindoDateRangePreset {
  readonly id: string;
  readonly label: string;
  readonly afterIso: string;
  readonly beforeIso: string;
}

export interface LindoDateRangeBarProps {
  afterIso: string;
  beforeIso: string;
  /** 429-safe callback: fired ONLY on explicit Apply (or preset click when `applyOnPreset=true`). */
  onApply: (afterIso: string, beforeIso: string) => void;
  presets?: readonly LindoDateRangePreset[];
  /** When `true`, clicking a preset immediately invokes `onApply` (default `false` — populates draft only). */
  applyOnPreset?: boolean;
  /** Shows `±1天` day steppers for both `after` and `before` dates (default `true`). */
  showDayStepper?: boolean;
  applyLabel?: string;
  resetLabel?: string;
  onReset?: () => void;
  errorText?: string;
  disabled?: boolean;
  testId?: string;
  className?: string;
}

const ISO_DATE_RE = /^(\d{4})-(\d{2})-(\d{2})$/;

function stepIsoDate(iso: string, deltaDays: number): string {
  const m = ISO_DATE_RE.exec(iso.trim());
  if (!m) return iso;
  const year = Number(m[1]);
  const month = Number(m[2]);
  const day = Number(m[3]);
  const dt = new Date(Date.UTC(year, month - 1, day + deltaDays));
  if (Number.isNaN(dt.getTime())) return iso;
  const y = String(dt.getUTCFullYear()).padStart(4, "0");
  const mo = String(dt.getUTCMonth() + 1).padStart(2, "0");
  const d = String(dt.getUTCDate()).padStart(2, "0");
  return `${y}-${mo}-${d}`;
}

/**
 * 429-safe custom date-range bar (`LD-DATE-RANGE-BAR`):
 * - Local draft editing + `±1天` steppers + quick presets (`7天`/`30天`/`90天`) NEVER trigger network fetches until explicit Apply
 * - Automatic inverted-range guard (`afterIso > beforeIso`) disables Apply with semantic alert
 * - Zero `LINDO_ICONS` import (100% tree-shakeable)
 */
export function LindoDateRangeBar({
  afterIso,
  beforeIso,
  onApply,
  presets = [],
  applyOnPreset = false,
  showDayStepper = true,
  applyLabel = "应用",
  resetLabel = "重置",
  onReset,
  errorText,
  disabled = false,
  testId,
  className,
}: LindoDateRangeBarProps): React.ReactElement {
  const { density } = useLindoTheme();
  const [draftAfter, setDraftAfter] = useState(afterIso);
  const [draftBefore, setDraftBefore] = useState(beforeIso);

  useEffect(() => {
    setDraftAfter(afterIso);
  }, [afterIso]);

  useEffect(() => {
    setDraftBefore(beforeIso);
  }, [beforeIso]);

  const isLightweight = density === "lightweight";
  const radius = isLightweight ? "0px" : "var(--lindo-radius-sm)";
  const itemRadius = isLightweight ? "0px" : "var(--lindo-radius-xs)";
  const pillRadius = isLightweight ? "0px" : "var(--lindo-radius-pill)";

  const hasInvertedRange =
    draftAfter.trim().length > 0 &&
    draftBefore.trim().length > 0 &&
    draftAfter.trim() > draftBefore.trim();
  const effectiveError = errorText ?? (hasInvertedRange ? "开始日期不能晚于结束日期" : undefined);
  const canApply = !disabled && !hasInvertedRange && draftAfter.trim().length > 0 && draftBefore.trim().length > 0;

  const handleStep = (which: "after" | "before", delta: number) => {
    if (disabled) return;
    if (which === "after") {
      setDraftAfter((cur) => stepIsoDate(cur, delta));
    } else {
      setDraftBefore((cur) => stepIsoDate(cur, delta));
    }
  };

  const handlePresetClick = (preset: LindoDateRangePreset) => {
    if (disabled) return;
    setDraftAfter(preset.afterIso);
    setDraftBefore(preset.beforeIso);
    if (applyOnPreset && preset.afterIso <= preset.beforeIso) {
      onApply(preset.afterIso, preset.beforeIso);
    }
  };

  const renderDateField = (
    which: "after" | "before",
    label: string,
    value: string,
    onChange: (next: string) => void
  ) => (
    <div className="inline-flex items-center gap-1 min-w-0 flex-1 basis-[170px]">
      {showDayStepper && (
        <button
          type="button"
          disabled={disabled || !ISO_DATE_RE.test(value.trim())}
          aria-label={`${label}减 1 天`}
          title={`${label}减 1 天`}
          onClick={() => handleStep(which, -1)}
          className={cn(
            "inline-flex items-center justify-center shrink-0 w-7 h-8 lindo-interactive lindo-focus-ring lindo-touch-target",
            disabled ? "opacity-40 cursor-default" : "cursor-pointer"
          )}
          style={{
            borderRadius: itemRadius,
            backgroundColor: "var(--lindo-card-surface)",
            color: "var(--lindo-ink-secondary)",
            border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
          }}
        >
          <LindoIconSvg spec={ChevronLeftIcon} size={13} />
        </button>
      )}

      <div
        className="flex items-center flex-1 min-w-[118px] px-2 h-8 focus-within:ring-1"
        style={{
          borderRadius: itemRadius,
          backgroundColor: "var(--lindo-card-surface)",
          border: `var(--lindo-hairline-width) solid ${
            hasInvertedRange ? "var(--lindo-danger-border)" : "var(--lindo-hairline)"
          }`,
          ["--tw-ring-color" as string]: hasInvertedRange ? "var(--lindo-danger)" : "var(--lindo-accent)",
        }}
      >
        <input
          type="date"
          aria-label={label}
          value={value}
          disabled={disabled}
          aria-invalid={hasInvertedRange || undefined}
          onChange={(e) => onChange(e.target.value)}
          className="w-full min-w-0 bg-transparent border-0 outline-none lindo-text-caption tabular-nums"
          style={{ color: "var(--lindo-ink-primary)" }}
        />
      </div>

      {showDayStepper && (
        <button
          type="button"
          disabled={disabled || !ISO_DATE_RE.test(value.trim())}
          aria-label={`${label}加 1 天`}
          title={`${label}加 1 天`}
          onClick={() => handleStep(which, 1)}
          className={cn(
            "inline-flex items-center justify-center shrink-0 w-7 h-8 lindo-interactive lindo-focus-ring lindo-touch-target",
            disabled ? "opacity-40 cursor-default" : "cursor-pointer"
          )}
          style={{
            borderRadius: itemRadius,
            backgroundColor: "var(--lindo-card-surface)",
            color: "var(--lindo-ink-secondary)",
            border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
          }}
        >
          <LindoIconSvg spec={ChevronRightIcon} size={13} />
        </button>
      )}
    </div>
  );

  return (
    <div
      data-testid={testId}
      data-lindo-date-range-invalid={hasInvertedRange ? "true" : "false"}
      className={cn("flex flex-col gap-2 p-2.5 w-full min-w-0", className)}
      style={{
        borderRadius: radius,
        backgroundColor: "var(--lindo-subtle-surface)",
        border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
      }}
    >
      {/* Date inputs + steppers */}
      <div className="flex flex-wrap items-center gap-2 w-full min-w-0">
        {renderDateField("after", "开始日期", draftAfter, setDraftAfter)}
        <span
          className="lindo-text-caption shrink-0 px-0.5"
          style={{ color: "var(--lindo-ink-tertiary)" }}
        >
          至
        </span>
        {renderDateField("before", "结束日期", draftBefore, setDraftBefore)}
      </div>

      {/* Presets + explicit Apply / Reset */}
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="flex flex-wrap items-center gap-1.5 min-w-0">
          {presets.map((preset) => {
            const active =
              draftAfter === preset.afterIso && draftBefore === preset.beforeIso;
            return (
              <button
                key={preset.id}
                type="button"
                disabled={disabled}
                aria-pressed={active}
                data-lindo-date-preset={preset.id}
                onClick={() => handlePresetClick(preset)}
                className={cn(
                  "inline-flex items-center justify-center px-2.5 py-1 lindo-text-caption font-medium whitespace-nowrap lindo-interactive lindo-focus-ring lindo-touch-target",
                  disabled ? "opacity-40 cursor-default" : "cursor-pointer"
                )}
                style={{
                  minHeight: "28px",
                  borderRadius: pillRadius,
                  backgroundColor: active
                    ? "var(--lindo-active-chip-bg)"
                    : "var(--lindo-card-surface)",
                  color: active
                    ? "var(--lindo-active-chip-fg)"
                    : "var(--lindo-ink-secondary)",
                  border: active
                    ? "var(--lindo-hairline-width) solid color-mix(in srgb, var(--lindo-accent) 42%, var(--lindo-hairline))"
                    : "var(--lindo-hairline-width) solid var(--lindo-hairline)",
                }}
              >
                {preset.label}
              </button>
            );
          })}
        </div>

        <div className="flex items-center gap-1.5 shrink-0 ml-auto">
          {onReset && (
            <LindoButtonBase
              size="sm"
              variant="ghost"
              disabled={disabled}
              leadingNode={<LindoIconSvg spec={UndoIcon} size={13} />}
              onClick={() => {
                setDraftAfter(afterIso);
                setDraftBefore(beforeIso);
                onReset();
              }}
            >
              {resetLabel}
            </LindoButtonBase>
          )}
          <LindoButtonBase
            size="sm"
            variant="primary"
            disabled={!canApply}
            onClick={() => {
              if (canApply) onApply(draftAfter.trim(), draftBefore.trim());
            }}
          >
            {applyLabel}
          </LindoButtonBase>
        </div>
      </div>

      {effectiveError && (
        <div
          role="alert"
          className="flex items-center gap-1.5 px-2.5 py-1.5 lindo-text-caption"
          style={{
            borderRadius: itemRadius,
            backgroundColor: "var(--lindo-danger-bg)",
            color: "var(--lindo-danger)",
            border: "var(--lindo-hairline-width) solid var(--lindo-danger-border)",
          }}
        >
          <LindoIconSvg spec={AlertTriangleIcon} size={13} className="shrink-0" />
          <span>{effectiveError}</span>
        </div>
      )}
    </div>
  );
}
