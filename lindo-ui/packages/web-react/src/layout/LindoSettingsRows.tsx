import React, { useId, useState } from "react";
import { LindoDivider } from "../foundations/LindoDivider";
import { LindoIcon } from "../foundations/LindoIcon";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { LindoSwitch } from "../forms/LindoToggle";
import type { LindoIconName } from "../tokens/icons";
import { ChevronDownIcon, ChevronUpIcon, InfoCircleIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export interface LindoExpandableSettingRowProps {
  icon?: LindoIconName;
  title: string;
  subtitle?: string;
  value?: string;
  valueVisual?: React.ReactNode;
  /** Optional header action shown when expanded (e.g. Lindo's real CopyFeature link button). */
  headerAction?: React.ReactNode;
  defaultExpanded?: boolean;
  expanded?: boolean;
  onExpandedChange?: (next: boolean) => void;
  fullWidth?: boolean;
  showDivider?: boolean;
  testId?: string;
  children: React.ReactNode;
  className?: string;
}

/**
 * Canonical Lindo expandable setting row (mirrors real `ExpandableSetting` in `SettingsControls.kt`):
 * - Collapsed: [Icon?] [Title + optional Subtitle] [Trailing value/visual] [Chevron]
 * - Expanded: reveals inline indented options without repeating title/paragraphs.
 */
export function LindoExpandableSettingRow({
  icon,
  title,
  subtitle,
  value,
  valueVisual,
  headerAction,
  defaultExpanded = false,
  expanded: controlledExpanded,
  onExpandedChange,
  fullWidth = false,
  showDivider = true,
  testId,
  children,
  className,
}: LindoExpandableSettingRowProps): React.ReactElement {
  const [innerExpanded, setInnerExpanded] = useState(defaultExpanded);
  const isExpanded = controlledExpanded ?? innerExpanded;
  const hasSubtitle = Boolean(subtitle);

  const toggle = () => {
    const next = !isExpanded;
    if (controlledExpanded === undefined) setInnerExpanded(next);
    onExpandedChange?.(next);
  };

  return (
    <div className={cn("w-full", className)} data-testid={testId}>
      <div className="flex items-center w-full" style={{ minHeight: "48px" }}>
        <button
          type="button"
          aria-expanded={isExpanded}
          onClick={toggle}
          className={cn(
            "flex items-center gap-3.5 flex-1 min-w-0 py-3 text-left border-0 bg-transparent cursor-pointer lindo-interactive lindo-focus-ring",
            isExpanded && headerAction ? "pl-4 pr-2" : "px-4"
          )}
          style={{ minHeight: "48px" }}
        >
          {icon && (
            <LindoIcon
              name={icon}
              size={18}
              style={{ color: "var(--lindo-ink-secondary)" }}
            />
          )}
          <span className={cn("flex-1 min-w-0 flex flex-col", hasSubtitle && "gap-0.5")}>
            <span className="lindo-text-body font-medium truncate" style={{ color: "var(--lindo-ink-primary)" }}>
              {title}
            </span>
            {hasSubtitle && (
              <span className="lindo-text-caption truncate" style={{ color: "var(--lindo-ink-tertiary)" }}>
                {subtitle}
              </span>
            )}
          </span>
          {!isExpanded && (value || valueVisual) && (
            <span className="inline-flex items-center gap-1.5 min-w-0 max-w-[160px]">
              {valueVisual}
              {value && (
                <span className="lindo-text-meta truncate" style={{ color: "var(--lindo-ink-tertiary)" }}>
                  {value}
                </span>
              )}
            </span>
          )}
          <LindoIconSvg
            spec={isExpanded ? ChevronUpIcon : ChevronDownIcon}
            size={14}
            style={{ color: "var(--lindo-ink-tertiary)" }}
          />
        </button>
        {isExpanded && headerAction && (
          <div className="inline-flex items-center pr-4 shrink-0">
            {headerAction}
          </div>
        )}
      </div>

      {isExpanded && (
        <div
          className="pb-3.5 pr-4"
          style={{
            paddingLeft: icon ? "48px" : "16px",
            maxWidth: fullWidth ? undefined : "600px",
          }}
        >
          {children}
        </div>
      )}

      {showDivider && <LindoDivider soft insetStart={icon ? 48 : 16} />}
    </div>
  );
}

export interface LindoSwitchSettingRowProps {
  icon?: LindoIconName;
  title: string;
  description?: string;
  /** Optional expandable inline info tip (mirrors `SettingsToggleRow`'s `info` in `SettingsControls.kt`). */
  info?: string;
  /** Optional muted/accent status note displayed below description. */
  statusNote?: string;
  /** Single-line inline status badge/note displayed beside the title. */
  inlineStatusNote?: string;
  checked: boolean;
  onChange: (next: boolean) => void;
  disabled?: boolean;
  showDivider?: boolean;
  testId?: string;
  className?: string;
}

/** Whole-row tappable instant switch setting row. */
export function LindoSwitchSettingRow({
  icon,
  title,
  description,
  info,
  statusNote,
  inlineStatusNote,
  checked,
  onChange,
  disabled = false,
  showDivider = true,
  testId,
  className,
}: LindoSwitchSettingRowProps): React.ReactElement {
  const { reduceMotion } = useLindoTheme();
  const [infoOpen, setInfoOpen] = useState(false);
  const titleId = useId();
  const hasSecondary = Boolean(description || statusNote);

  const handleRowClick = (e: React.MouseEvent<HTMLDivElement>) => {
    if (disabled) return;
    const target = e.target as HTMLElement | null;
    if (target?.closest('button, a, input, [role="switch"]')) return;
    onChange(!checked);
  };

  return (
    <div className={cn("w-full", className)} data-testid={testId}>
      <div
        onClick={handleRowClick}
        className={cn(
          "flex items-center gap-3.5 w-full px-4 py-3 lindo-interactive select-none",
          disabled ? "opacity-45 cursor-default" : "cursor-pointer"
        )}
        style={{ minHeight: "48px" }}
      >
        {icon && (
          <LindoIcon
            name={icon}
            size={18}
            style={{ color: "var(--lindo-ink-secondary)" }}
          />
        )}
        <div className={cn("flex-1 min-w-0 flex flex-col", hasSecondary && "gap-0.5")}>
          <div className="flex flex-wrap items-center gap-1.5 min-w-0">
            <span id={titleId} className="lindo-text-body font-medium truncate" style={{ color: "var(--lindo-ink-primary)" }}>
              {title}
            </span>
            {inlineStatusNote && (
              <span
                className="lindo-text-caption px-1.5 py-0.5 whitespace-nowrap shrink-0"
                style={{
                  borderRadius: "var(--lindo-radius-xs)",
                  backgroundColor: "var(--lindo-subtle-surface)",
                  color: "var(--lindo-accent)",
                }}
              >
                {inlineStatusNote}
              </span>
            )}
            {info && (
              <button
                type="button"
                aria-label="查看说明"
                aria-expanded={infoOpen}
                onClick={(e) => {
                  e.stopPropagation();
                  setInfoOpen((v) => !v);
                }}
                className="inline-flex items-center justify-center w-7 h-7 border-0 bg-transparent cursor-pointer lindo-focus-ring lindo-touch-target"
                style={{ color: "var(--lindo-ink-tertiary)", borderRadius: "var(--lindo-radius-pill)" }}
              >
                <LindoIconSvg spec={InfoCircleIcon} size={14} />
              </button>
            )}
          </div>
          {description && (
            <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
              {description}
            </span>
          )}
          {statusNote && (
            <span className="lindo-text-caption" style={{ color: "var(--lindo-accent)" }}>
              {statusNote}
            </span>
          )}
        </div>
        <div className="shrink-0">
          <LindoSwitch checked={checked} onChange={onChange} ariaLabel={title} disabled={disabled} />
        </div>
      </div>
      {info && infoOpen && (
        <div
          className={cn(
            "pb-3 pr-4 lindo-text-caption",
            !reduceMotion && "transition-opacity duration-150"
          )}
          style={{
            paddingLeft: icon ? "48px" : "16px",
            color: "var(--lindo-ink-secondary)",
          }}
        >
          {info}
        </div>
      )}
      {showDivider && <LindoDivider soft insetStart={icon ? 48 : 16} />}
    </div>
  );
}
