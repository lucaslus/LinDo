import React, { useMemo, useRef } from "react";
import type { LindoDiscreteStep } from "../forms/LindoChoiceControls";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { LindoButtonBase } from "../primitives/LindoButtonCore";
import { CheckIcon, TypeAaIcon, UndoIcon } from "../tokens/iconSpecs";
import { LINDO_BUILTIN_THEME_PACKS } from "../tokens/themePacks";
import { LINDO_TYPOGRAPHY, resolveLindoPalette } from "../tokens/tokens";
import { cn } from "../utils/cn";

export type LindoReaderFontFamily = "system" | "serif" | "mono";
export type LindoReaderWidth = "narrow" | "standard" | "wide";
export type LindoReaderPaperTheme = "theme" | "light" | "sepia" | "dark";

export interface LindoTypographyPanelProps {
  fontFamily: LindoReaderFontFamily;
  onFontFamilyChange: (next: LindoReaderFontFamily) => void;
  /** 0-based index into `fontSteps` (default `2` — standard). */
  fontStep: number;
  /** Defaults to the 5 canonical SSOT font scale presets. */
  fontSteps?: readonly LindoDiscreteStep[];
  onFontStepChange: (nextStep: number) => void;
  readingWidth: LindoReaderWidth;
  onReadingWidthChange: (next: LindoReaderWidth) => void;
  paperTheme: LindoReaderPaperTheme;
  onPaperThemeChange: (next: LindoReaderPaperTheme) => void;
  showWidthControl?: boolean;
  onReset?: () => void;
  resetLabel?: string;
  testId?: string;
  className?: string;
}

const DEFAULT_FONT_STEPS: readonly LindoDiscreteStep[] = LINDO_TYPOGRAPHY.fontScalePresets.map(
  (preset) => ({
    value: preset.scale,
    label: preset.label,
  })
);

const FONT_FAMILY_OPTIONS: readonly { value: LindoReaderFontFamily; label: string }[] = [
  { value: "system", label: "系统" },
  { value: "serif", label: "衬线" },
  { value: "mono", label: "等宽" },
];

const READING_WIDTH_OPTIONS: readonly { value: LindoReaderWidth; label: string }[] = [
  { value: "narrow", label: "窄幅" },
  { value: "standard", label: "标准" },
  { value: "wide", label: "宽幅" },
];

function SegmentedRow<T extends string>({
  label,
  options,
  value,
  onChange,
  itemRadius,
}: {
  label: string;
  options: readonly { value: T; label: string }[];
  value: T;
  onChange: (next: T) => void;
  itemRadius: string;
}): React.ReactElement {
  const btnRefs = useRef<(HTMLButtonElement | null)[]>([]);
  const hasActive = options.some((opt) => opt.value === value);

  const handleKeyDown = (e: React.KeyboardEvent<HTMLButtonElement>, idx: number) => {
    let nextIdx: number | null = null;
    if (e.key === "ArrowRight" || e.key === "ArrowDown") nextIdx = (idx + 1) % options.length;
    else if (e.key === "ArrowLeft" || e.key === "ArrowUp") nextIdx = (idx - 1 + options.length) % options.length;
    else if (e.key === "Home") nextIdx = 0;
    else if (e.key === "End") nextIdx = options.length - 1;

    if (nextIdx !== null) {
      e.preventDefault();
      const target = options[nextIdx];
      if (target) {
        onChange(target.value);
        btnRefs.current[nextIdx]?.focus();
      }
    }
  };

  return (
    <div
      role="radiogroup"
      aria-label={label}
      className="grid gap-1 p-1 w-full"
      style={{
        gridTemplateColumns: `repeat(${options.length}, minmax(0, 1fr))`,
        borderRadius: itemRadius,
        backgroundColor: "var(--lindo-subtle-surface)",
        border: "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)",
      }}
    >
      {options.map((opt, idx) => {
        const active = opt.value === value;
        return (
          <button
            key={opt.value}
            ref={(el) => {
              btnRefs.current[idx] = el;
            }}
            type="button"
            role="radio"
            aria-checked={active}
            tabIndex={active || (!hasActive && idx === 0) ? 0 : -1}
            onClick={() => onChange(opt.value)}
            onKeyDown={(e) => handleKeyDown(e, idx)}
            className="inline-flex items-center justify-center px-2 py-1.5 lindo-text-caption font-medium whitespace-nowrap lindo-focus-ring lindo-touch-target cursor-pointer"
            style={{
              minHeight: "32px",
              borderRadius: itemRadius,
              backgroundColor: active ? "var(--lindo-active-chip-bg)" : "transparent",
              color: active ? "var(--lindo-active-chip-fg)" : "var(--lindo-ink-secondary)",
              border: active
                ? "var(--lindo-hairline-width) solid color-mix(in srgb, var(--lindo-accent) 65%, transparent)"
                : "var(--lindo-hairline-width) solid transparent",
            }}
          >
            {opt.label}
          </button>
        );
      })}
    </div>
  );
}

/**
 * Reading typography & paper preference panel (`LD-TYPOGRAPHY-PANEL`):
 * - Font family, stepped font scale (`A-` / label / `A+`), reading width, and 4 SSOT paper swatches
 * - Paper colors derived strictly from `resolveLindoPalette` & `LINDO_BUILTIN_THEME_PACKS` (ZERO hardcoded hexes!)
 * - Zero `LINDO_ICONS` import (100% tree-shakeable)
 */
export function LindoTypographyPanel({
  fontFamily,
  onFontFamilyChange,
  fontStep = 2,
  fontSteps = DEFAULT_FONT_STEPS,
  onFontStepChange,
  readingWidth,
  onReadingWidthChange,
  paperTheme,
  onPaperThemeChange,
  showWidthControl = true,
  onReset,
  resetLabel = "恢复默认",
  testId,
  className,
}: LindoTypographyPanelProps): React.ReactElement {
  const { density, palette } = useLindoTheme();
  const radius = density === "lightweight" ? "0px" : "var(--lindo-radius-sm)";
  const itemRadius = density === "lightweight" ? "0px" : "var(--lindo-radius-xs)";

  const steps = fontSteps.length > 0 ? fontSteps : DEFAULT_FONT_STEPS;
  const clampedStep = Math.max(0, Math.min(steps.length - 1, Math.floor(fontStep)));
  const currentStep = steps[clampedStep] ?? steps[0];
  const scalePercent = currentStep ? Math.round(currentStep.value * 100) : 100;

  const paperOptions = useMemo(() => {
    const lightPal = resolveLindoPalette({ mode: "light" });
    const darkPal = resolveLindoPalette({ mode: "dark" });
    const warmPack = LINDO_BUILTIN_THEME_PACKS.find((p) => p.id === "warm_paper")?.surface?.light;

    return [
      {
        key: "theme" as const,
        label: "跟随主题",
        bg: palette.cardSurface,
        fg: palette.inkPrimary,
        border: palette.hairline,
      },
      {
        key: "light" as const,
        label: "浅色",
        bg: lightPal.cardSurface,
        fg: lightPal.inkPrimary,
        border: lightPal.hairline,
      },
      {
        key: "sepia" as const,
        label: "护眼",
        bg: warmPack?.cardSurface ?? lightPal.cardSurface,
        fg: warmPack?.inkPrimary ?? lightPal.inkPrimary,
        border: warmPack?.hairline ?? lightPal.hairline,
      },
      {
        key: "dark" as const,
        label: "深色",
        bg: darkPal.cardSurface,
        fg: darkPal.inkPrimary,
        border: darkPal.hairline,
      },
    ];
  }, [palette.cardSurface, palette.hairline, palette.inkPrimary]);

  const paperBtnRefs = useRef<(HTMLButtonElement | null)[]>([]);
  const hasActivePaper = paperOptions.some((opt) => opt.key === paperTheme);

  const handlePaperKeyDown = (e: React.KeyboardEvent<HTMLButtonElement>, idx: number) => {
    let nextIdx: number | null = null;
    if (e.key === "ArrowRight" || e.key === "ArrowDown") nextIdx = (idx + 1) % paperOptions.length;
    else if (e.key === "ArrowLeft" || e.key === "ArrowUp")
      nextIdx = (idx - 1 + paperOptions.length) % paperOptions.length;
    else if (e.key === "Home") nextIdx = 0;
    else if (e.key === "End") nextIdx = paperOptions.length - 1;

    if (nextIdx !== null) {
      e.preventDefault();
      const target = paperOptions[nextIdx];
      if (target) {
        onPaperThemeChange(target.key);
        paperBtnRefs.current[nextIdx]?.focus();
      }
    }
  };

  return (
    <section
      aria-label="阅读排版设置"
      data-testid={testId}
      className={cn("flex flex-col gap-3.5 p-3.5 w-full min-w-0", className)}
      style={{
        borderRadius: radius,
        backgroundColor: "var(--lindo-card-surface)",
        border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
      }}
    >
      {/* Header */}
      <div className="flex items-center justify-between gap-2">
        <div className="flex items-center gap-1.5 min-w-0">
          <LindoIconSvg
            spec={TypeAaIcon}
            size={15}
            className="shrink-0"
            style={{ color: "var(--lindo-accent)" }}
          />
          <h3
            className="lindo-text-sub font-semibold truncate m-0"
            style={{ color: "var(--lindo-ink-primary)" }}
          >
            排版与阅读
          </h3>
        </div>

        {onReset && (
          <LindoButtonBase
            size="sm"
            variant="ghost"
            leadingNode={<LindoIconSvg spec={UndoIcon} size={13} />}
            onClick={onReset}
          >
            {resetLabel}
          </LindoButtonBase>
        )}
      </div>

      {/* Font Family */}
      <div className="flex flex-col gap-1.5">
        <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-secondary)" }}>
          字体
        </span>
        <SegmentedRow
          label="字体选择"
          options={FONT_FAMILY_OPTIONS}
          value={fontFamily}
          onChange={onFontFamilyChange}
          itemRadius={itemRadius}
        />
      </div>

      {/* Font Size Stepper */}
      <div className="flex flex-col gap-1.5">
        <div className="flex items-center justify-between gap-2">
          <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-secondary)" }}>
            字号
          </span>
          <span
            className="lindo-text-caption tabular-nums"
            style={{ color: "var(--lindo-ink-tertiary)" }}
          >
            {currentStep?.label ?? "标准"} · {scalePercent}%
          </span>
        </div>

        <div
          className="flex items-center justify-between gap-2 p-1"
          style={{
            borderRadius: itemRadius,
            backgroundColor: "var(--lindo-subtle-surface)",
            border: "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)",
          }}
        >
          <button
            type="button"
            aria-label="减小字号"
            disabled={clampedStep <= 0}
            onClick={() => onFontStepChange(Math.max(0, clampedStep - 1))}
            className={cn(
              "inline-flex items-center justify-center px-3.5 py-1.5 lindo-text-caption font-semibold whitespace-nowrap lindo-interactive lindo-focus-ring lindo-touch-target",
              clampedStep <= 0 ? "opacity-40 cursor-default" : "cursor-pointer"
            )}
            style={{
              minHeight: "32px",
              borderRadius: itemRadius,
              backgroundColor: "var(--lindo-card-surface)",
              color: "var(--lindo-ink-primary)",
              border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
            }}
          >
            <span>A-</span>
          </button>

          <span
            className="lindo-text-caption font-medium tabular-nums px-2"
            style={{ color: "var(--lindo-ink-primary)" }}
          >
            {currentStep?.label ?? "标准"}
          </span>

          <button
            type="button"
            aria-label="增大字号"
            disabled={clampedStep >= steps.length - 1}
            onClick={() => onFontStepChange(Math.min(steps.length - 1, clampedStep + 1))}
            className={cn(
              "inline-flex items-center justify-center px-3.5 py-1.5 lindo-text-caption font-semibold whitespace-nowrap lindo-interactive lindo-focus-ring lindo-touch-target",
              clampedStep >= steps.length - 1 ? "opacity-40 cursor-default" : "cursor-pointer"
            )}
            style={{
              minHeight: "32px",
              borderRadius: itemRadius,
              backgroundColor: "var(--lindo-card-surface)",
              color: "var(--lindo-ink-primary)",
              border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
            }}
          >
            <span>A+</span>
          </button>
        </div>
      </div>

      {/* Reading Width */}
      {showWidthControl && (
        <div className="flex flex-col gap-1.5">
          <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-secondary)" }}>
            版心宽度
          </span>
          <SegmentedRow
            label="版心宽度"
            options={READING_WIDTH_OPTIONS}
            value={readingWidth}
            onChange={onReadingWidthChange}
            itemRadius={itemRadius}
          />
        </div>
      )}

      {/* Paper Theme Swatches */}
      <div className="flex flex-col gap-1.5">
        <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-secondary)" }}>
          纸张风格
        </span>
        <div
          role="radiogroup"
          aria-label="纸张风格"
          className="grid grid-cols-2 sm:grid-cols-4 gap-2"
        >
          {paperOptions.map((opt, idx) => {
            const active = opt.key === paperTheme;
            return (
              <button
                key={opt.key}
                ref={(el) => {
                  paperBtnRefs.current[idx] = el;
                }}
                type="button"
                role="radio"
                aria-checked={active}
                tabIndex={active || (!hasActivePaper && idx === 0) ? 0 : -1}
                data-lindo-paper-swatch={opt.key}
                onClick={() => onPaperThemeChange(opt.key)}
                onKeyDown={(e) => handlePaperKeyDown(e, idx)}
                className="inline-flex items-center justify-center gap-1.5 px-2.5 py-2 lindo-text-caption font-medium whitespace-nowrap lindo-focus-ring lindo-touch-target cursor-pointer"
                style={{
                  minHeight: "36px",
                  borderRadius: itemRadius,
                  backgroundColor: active
                    ? "var(--lindo-active-chip-bg)"
                    : "var(--lindo-subtle-surface)",
                  color: active ? "var(--lindo-active-chip-fg)" : "var(--lindo-ink-secondary)",
                  border: active
                    ? "var(--lindo-hairline-width) solid color-mix(in srgb, var(--lindo-accent) 65%, transparent)"
                    : "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)",
                }}
              >
                <span
                  aria-hidden="true"
                  className="inline-flex h-4 w-4 shrink-0 items-center justify-center rounded-full text-[9.5px] font-semibold leading-none"
                  style={{
                    backgroundColor: opt.bg,
                    color: opt.fg,
                    border: `0.5px solid ${opt.border}`,
                  }}
                >
                  文
                </span>
                <span>{opt.label}</span>
                {active && (
                  <LindoIconSvg
                    spec={CheckIcon}
                    size={11}
                    className="shrink-0"
                    style={{ color: "var(--lindo-accent)" }}
                  />
                )}
              </button>
            );
          })}
        </div>
      </div>
    </section>
  );
}
