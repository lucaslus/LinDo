import React, { useRef, useState } from "react";
import { LindoDivider } from "../foundations/LindoDivider";
import { LindoIcon } from "../foundations/LindoIcon";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import type { LindoIconName } from "../tokens/icons";
import { CheckIcon } from "../tokens/iconSpecs";
import { LINDO_BRAND_THEMES, type LindoBrandThemeKey } from "../tokens/tokens";
import { cn } from "../utils/cn";

export type LindoBrandThemeEntry = (typeof LINDO_BRAND_THEMES)[number];

export interface LindoSegmentOption<T extends string> {
  readonly value: T;
  readonly label: string;
  readonly icon?: LindoIconName;
  /** Custom leading visual (e.g. Sun/Moon/System split circle or scaled "Aa" preview from real Lindo settings). */
  readonly visual?: React.ReactNode;
  readonly badge?: React.ReactNode;
  readonly disabled?: boolean;
}

export interface LindoSegmentedControlProps<T extends string> {
  options: readonly LindoSegmentOption<T>[];
  value: T;
  onChange: (next: T) => void;
  ariaLabel?: string;
  size?: "sm" | "md";
  fullWidth?: boolean;
  /** Allows wrapping into multi-row grids for 4-5 choice selectors (e.g. font scale / diagnostic ranges). */
  wrap?: boolean;
  /** `"inline"` (default horizontal track) or `"grid"` (equal-width grid cells, e.g. `DiagnosticTimeRange`). */
  layout?: "inline" | "grid";
  /** Column count when `layout="grid"` (default `2`). */
  columns?: number;
  testId?: string;
  className?: string;
}

/** Single canonical segmented track (2-5 exclusive modes) — mirrors real Lindo `SettingsChoices`. */
export function LindoSegmentedControl<T extends string>({
  options,
  value,
  onChange,
  ariaLabel = "模式选择",
  size = "md",
  fullWidth = false,
  wrap = false,
  layout = "inline",
  columns = 2,
  testId,
  className,
}: LindoSegmentedControlProps<T>): React.ReactElement {
  const groupRef = useRef<HTMLDivElement | null>(null);
  const isGrid = layout === "grid";

  const handleKeyDown = (e: React.KeyboardEvent<HTMLDivElement>) => {
    if (e.key !== "ArrowRight" && e.key !== "ArrowLeft" && e.key !== "Home" && e.key !== "End") {
      return;
    }
    const radios = Array.from(
      groupRef.current?.querySelectorAll<HTMLButtonElement>('[role="radio"]:not([disabled])') ?? []
    );
    if (radios.length === 0) return;
    const idx = radios.findIndex((el) => el === document.activeElement);
    e.preventDefault();
    const targetIdx =
      e.key === "ArrowRight"
        ? idx < 0
          ? 0
          : (idx + 1) % radios.length
        : e.key === "ArrowLeft"
          ? idx < 0
            ? radios.length - 1
            : (idx - 1 + radios.length) % radios.length
          : e.key === "Home"
            ? 0
            : radios.length - 1;
    const nextBtn = radios[targetIdx];
    nextBtn?.focus();
    nextBtn?.click();
  };

  return (
    <div
      ref={groupRef}
      role="radiogroup"
      aria-label={ariaLabel}
      data-testid={testId}
      data-lindo-segment-layout={layout}
      onKeyDown={handleKeyDown}
      className={cn(
        isGrid ? "grid gap-1 p-1 w-full" : "inline-flex items-center gap-0.5 p-0.5",
        !isGrid && wrap && "flex-wrap",
        !isGrid && fullWidth && "w-full",
        className
      )}
      style={{
        ...(isGrid
          ? { gridTemplateColumns: `repeat(${Math.max(1, columns)}, minmax(0, 1fr))` }
          : undefined),
        backgroundColor: "var(--lindo-subtle-surface)",
        border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
        borderRadius: "var(--lindo-radius-xs)",
      }}
    >
      {options.map((opt) => {
        const active = opt.value === value;
        const disabled = Boolean(opt.disabled);
        return (
          <button
            key={opt.value}
            type="button"
            role="radio"
            aria-checked={active}
            disabled={disabled}
            onClick={() => !disabled && onChange(opt.value)}
            className={cn(
              "inline-flex items-center justify-center gap-1.5 border-0 whitespace-nowrap min-w-0 overflow-hidden lindo-focus-ring lindo-touch-target transition-colors duration-150",
              size === "sm" ? "px-2.5 py-0.5" : "px-3 py-1",
              disabled ? "opacity-45 cursor-default" : "cursor-pointer",
              !isGrid && fullWidth && !wrap && "flex-1"
            )}
            style={{
              minHeight: size === "sm" ? "30px" : "32px",
              borderRadius: "var(--lindo-radius-xs)",
              fontSize: `calc(${size === "sm" ? "12.5px" : "13px"} * var(--lindo-font-scale-chrome))`,
              fontWeight: active ? 600 : 400,
              backgroundColor: active ? "var(--lindo-active-chip-bg)" : "transparent",
              color: active ? "var(--lindo-active-chip-fg)" : "var(--lindo-ink-secondary)",
            }}
          >
            {opt.visual}
            {!opt.visual && opt.icon && <LindoIcon name={opt.icon} size={14} />}
            <span className="truncate">{opt.label}</span>
            {opt.badge}
          </button>
        );
      })}
    </div>
  );
}

export interface LindoRadioOption<T extends string> {
  readonly value: T;
  readonly label: React.ReactNode;
  /** Optional subtitle/description. When omitted, the row automatically centers vertically for a cleaner single-line look. */
  readonly description?: React.ReactNode;
  readonly leading?: React.ReactNode;
  readonly trailing?: React.ReactNode;
  readonly disabled?: boolean;
}

export interface LindoRadioGroupProps<T extends string> {
  options: readonly LindoRadioOption<T>[];
  value: T;
  onChange: (next: T) => void;
  ariaLabel?: string;
  /** Leading radio ring (default) or trailing checkmark (matches real Lindo TopicExportSheet). */
  indicator?: "radio" | "check";
  showDividers?: boolean;
  dense?: boolean;
  testId?: string;
  className?: string;
}

/**
 * Flat hairline-separated exclusive radio rows — replaces bordered card stacking inside modals.
 * Automatically centers indicator & label vertically when `description` is omitted.
 */
export function LindoRadioGroup<T extends string>({
  options,
  value,
  onChange,
  ariaLabel = "单选选项",
  indicator = "radio",
  showDividers = true,
  dense = false,
  testId,
  className,
}: LindoRadioGroupProps<T>): React.ReactElement {
  return (
    <div role="radiogroup" aria-label={ariaLabel} data-testid={testId} className={cn("flex flex-col w-full", className)}>
      {options.map((opt, idx) => {
        const active = opt.value === value;
        const hasDescription = opt.description !== undefined && opt.description !== null && opt.description !== "";
        return (
          <React.Fragment key={opt.value}>
            {showDividers && idx > 0 && <LindoDivider soft />}
            <button
              type="button"
              role="radio"
              aria-checked={active}
              disabled={opt.disabled}
              onClick={() => !opt.disabled && onChange(opt.value)}
              className={cn(
                "flex gap-3 w-full px-3 text-left border-0 lindo-interactive lindo-focus-ring",
                hasDescription ? "items-start" : "items-center",
                dense ? "py-2" : hasDescription ? "py-2.5" : "py-2",
                opt.disabled ? "opacity-45 cursor-default" : "cursor-pointer"
              )}
              style={{
                minHeight: dense ? "36px" : hasDescription ? "44px" : "40px",
                backgroundColor: active ? "var(--lindo-selected-row-bg)" : "transparent",
              }}
            >
              {indicator === "radio" && (
                <span
                  aria-hidden="true"
                  className={cn(
                    "inline-flex items-center justify-center shrink-0",
                    hasDescription && "mt-0.5"
                  )}
                  style={{
                    width: "16px",
                    height: "16px",
                    borderRadius: "var(--lindo-radius-pill)",
                    border: active
                      ? "1.5px solid var(--lindo-accent)"
                      : "1.5px solid var(--lindo-ink-tertiary)",
                  }}
                >
                  {active && (
                    <span
                      style={{
                        width: "8px",
                        height: "8px",
                        borderRadius: "var(--lindo-radius-pill)",
                        backgroundColor: "var(--lindo-accent)",
                      }}
                    />
                  )}
                </span>
              )}
              {opt.leading && (
                <span className={cn("shrink-0 inline-flex items-center", hasDescription && "mt-0.5")}>
                  {opt.leading}
                </span>
              )}
              <span className={cn("flex flex-col min-w-0 flex-1", hasDescription && "gap-0.5")}>
                <span
                  className="lindo-text-sub font-medium"
                  style={{
                    color:
                      indicator === "check" && active
                        ? "var(--lindo-active-chip-fg)"
                        : active
                          ? "var(--lindo-ink-primary)"
                          : "var(--lindo-ink-body)",
                  }}
                >
                  {opt.label}
                </span>
                {hasDescription && (
                  <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
                    {opt.description}
                  </span>
                )}
              </span>
              {opt.trailing && <span className="shrink-0 inline-flex items-center">{opt.trailing}</span>}
              {indicator === "check" && active && (
                <LindoIconSvg
                  spec={CheckIcon}
                  size={15}
                  className="shrink-0"
                  style={{ color: "var(--lindo-accent)" }}
                />
              )}
            </button>
          </React.Fragment>
        );
      })}
    </div>
  );
}

export interface LindoDiscreteStep {
  readonly value: number;
  readonly label: string;
}

export interface LindoDiscreteSliderProps {
  steps: readonly LindoDiscreteStep[];
  value: number;
  onPreviewChange?: (previewValue: number) => void;
  onCommit: (committedValue: number) => void;
  label?: string;
  showLabels?: boolean;
  showValueBadge?: boolean;
  /** Renders subtle discrete tick markers along the slider track (default `true`). */
  showTicks?: boolean;
  /** Optional leading edge label flanking the track (e.g. `"A-"` or `"小"`). */
  startLabel?: string;
  /** Optional trailing edge label flanking the track (e.g. `"A+"` or `"大"`). */
  endLabel?: string;
  /** Optional live preview slot reacting immediately to the active drag value before commit. */
  previewContent?: (previewValue: number) => React.ReactNode;
  disabled?: boolean;
  ariaLabel?: string;
  testId?: string;
  className?: string;
}

/** Discrete step slider: live local preview while dragging, global commit on release. */
export function LindoDiscreteSlider({
  steps,
  value,
  onPreviewChange,
  onCommit,
  label,
  showLabels = true,
  showValueBadge = false,
  showTicks = true,
  startLabel,
  endLabel,
  previewContent,
  disabled = false,
  ariaLabel,
  testId,
  className,
}: LindoDiscreteSliderProps): React.ReactElement {
  const activeIdx = Math.max(
    0,
    steps.reduce(
      (best, cur, i) =>
        Math.abs(cur.value - value) < Math.abs(steps[best].value - value) ? i : best,
      0
    )
  );
  const [dragIdx, setDragIdx] = useState<number | null>(null);
  const displayIdx = dragIdx ?? activeIdx;
  const max = Math.max(0, steps.length - 1);
  const activeStep = steps[displayIdx];
  const previewValue = activeStep?.value ?? value;

  return (
    <div
      data-testid={testId}
      className={cn("flex flex-col gap-2 w-full", disabled && "opacity-45", className)}
    >
      {(label || showValueBadge) && (
        <div className="flex items-center justify-between gap-2">
          {label ? (
            <span className="lindo-text-meta font-medium" style={{ color: "var(--lindo-ink-secondary)" }}>
              {label}
            </span>
          ) : (
            <span />
          )}
          {showValueBadge && activeStep && (
            <span className="lindo-text-caption tabular-nums" style={{ color: "var(--lindo-accent)" }}>
              {activeStep.label}
            </span>
          )}
        </div>
      )}

      {previewContent && (
        <div data-lindo-slider-preview="true">{previewContent(previewValue)}</div>
      )}

      <div className="flex items-center gap-2.5 w-full">
        {startLabel && (
          <span className="lindo-text-caption shrink-0" style={{ color: "var(--lindo-ink-tertiary)" }}>
            {startLabel}
          </span>
        )}
        <div className="flex-1 min-w-0 flex flex-col gap-1">
          <input
            type="range"
            min={0}
            max={max}
            step={1}
            disabled={disabled}
            value={displayIdx}
            aria-label={ariaLabel ?? label ?? "档位调节"}
            aria-valuetext={activeStep?.label}
            onChange={(e) => {
              if (disabled) return;
              const idx = Number(e.target.value);
              setDragIdx(idx);
              const next = steps[idx]?.value;
              if (next !== undefined) onPreviewChange?.(next);
            }}
            onPointerUp={() => {
              if (dragIdx !== null) {
                const committed = steps[dragIdx]?.value;
                setDragIdx(null);
                if (committed !== undefined) onCommit(committed);
              }
            }}
            onKeyUp={() => {
              if (dragIdx !== null) {
                const committed = steps[dragIdx]?.value;
                setDragIdx(null);
                if (committed !== undefined) onCommit(committed);
              }
            }}
            className={cn("w-full", disabled ? "cursor-default" : "cursor-pointer")}
            style={{ accentColor: "var(--lindo-accent)" }}
          />
          {showTicks && steps.length > 1 && (
            <div className="flex items-center justify-between px-1.5" aria-hidden="true">
              {steps.map((step, idx) => (
                <span
                  key={step.label}
                  data-lindo-slider-tick={idx === displayIdx ? "active" : "idle"}
                  style={{
                    width: "4px",
                    height: "4px",
                    borderRadius: "var(--lindo-radius-pill)",
                    backgroundColor:
                      idx <= displayIdx ? "var(--lindo-accent)" : "var(--lindo-hairline)",
                  }}
                />
              ))}
            </div>
          )}
        </div>
        {endLabel && (
          <span className="lindo-text-caption shrink-0" style={{ color: "var(--lindo-ink-tertiary)" }}>
            {endLabel}
          </span>
        )}
      </div>

      {showLabels && (
        <div className="flex items-center justify-between gap-1">
          {steps.map((step, idx) => {
            const isCurrent = idx === displayIdx;
            return (
              <button
                key={step.label}
                type="button"
                disabled={disabled}
                onClick={() => {
                  if (disabled) return;
                  setDragIdx(null);
                  onPreviewChange?.(step.value);
                  onCommit(step.value);
                }}
                className={cn(
                  "border-0 bg-transparent px-1 py-0.5 lindo-text-caption lindo-focus-ring",
                  disabled ? "cursor-default" : "cursor-pointer"
                )}
                style={{
                  color: isCurrent ? "var(--lindo-accent)" : "var(--lindo-ink-tertiary)",
                  fontWeight: isCurrent ? 600 : 400,
                  borderRadius: "var(--lindo-radius-xs)",
                }}
              >
                {step.label}
              </button>
            );
          })}
        </div>
      )}
    </div>
  );
}

export interface LindoThemeSwatchPickerProps {
  value: LindoBrandThemeKey;
  onChange: (next: LindoBrandThemeKey) => void;
  themes?: readonly LindoBrandThemeEntry[];
  showLabels?: boolean;
  ariaLabel?: string;
  className?: string;
}

/**
 * Compact 7-color swatch selector with ring + check icon — mirrors real Lindo `SettingsThemeChoices`
 * (automatically converges to crisp square swatches in lightweight mode).
 */
export function LindoThemeSwatchPicker({
  value,
  onChange,
  themes = LINDO_BRAND_THEMES,
  showLabels = false,
  ariaLabel = "主题色",
  className,
}: LindoThemeSwatchPickerProps): React.ReactElement {
  const { density } = useLindoTheme();
  const isLightweight = density === "lightweight";
  const shapeRadius = isLightweight ? "0px" : "var(--lindo-radius-pill)";

  return (
    <div role="radiogroup" aria-label={ariaLabel} className={cn("inline-flex flex-wrap items-center gap-1.5", className)}>
      {themes.map((theme) => {
        const active = theme.key === value;
        return (
          <button
            key={theme.key}
            type="button"
            role="radio"
            aria-checked={active}
            aria-label={theme.label}
            title={theme.label}
            onClick={() => onChange(theme.key)}
            className={cn(
              "inline-flex items-center justify-center bg-transparent border-0 cursor-pointer lindo-focus-ring lindo-touch-target",
              showLabels ? "gap-1.5 px-2 py-1" : "p-0"
            )}
            style={{
              minWidth: "36px",
              minHeight: "36px",
              borderRadius: shapeRadius,
            }}
          >
            <span
              className="inline-flex items-center justify-center shrink-0"
              style={{
                width: "28px",
                height: "28px",
                borderRadius: shapeRadius,
                border: active ? "1.5px solid var(--lindo-accent)" : "1.5px solid transparent",
              }}
            >
              <span
                className="inline-flex items-center justify-center"
                style={{
                  width: "20px",
                  height: "20px",
                  borderRadius: shapeRadius,
                  backgroundColor: theme.swatch,
                  color:
                    theme.key === "OFFICIAL_GOLD" ||
                    theme.key === "WARM_ORANGE" ||
                    theme.key === "BAMBOO_GREEN" ||
                    theme.key === "CLEAR_TEAL"
                      ? "#111827"
                      : "#FFFFFF",
                }}
              >
                {active && <LindoIconSvg spec={CheckIcon} size={12} />}
              </span>
            </span>
            {showLabels && (
              <span
                className="lindo-text-caption"
                style={{ color: active ? "var(--lindo-ink-primary)" : "var(--lindo-ink-secondary)" }}
              >
                {theme.label}
              </span>
            )}
          </button>
        );
      })}
    </div>
  );
}
