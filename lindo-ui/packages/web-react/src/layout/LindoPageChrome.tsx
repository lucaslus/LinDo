import React from "react";
import { LindoBrandMark, type LindoBrandVariant } from "../foundations/LindoBrandMark";
import { LindoDivider } from "../foundations/LindoDivider";
import { LindoIcon } from "../foundations/LindoIcon";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { LindoBadge } from "../primitives/LindoBadge";
import { LindoButtonBase, LindoIconSvgButton } from "../primitives/LindoButtonCore";
import type { LindoIconName } from "../tokens/icons";
import {
  ArrowLeftIcon,
  CheckIcon,
  ChevronDownIcon,
  ChevronRightIcon,
  ChevronUpIcon,
  EyeIcon,
  EyeOffIcon,
  UndoIcon,
} from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

/* =========================================================================
 * 1. LindoPageTopBar (`LD-TOP-BAR` — 22x Compose + Desktop/Harmony headers)
 * ========================================================================= */
export interface LindoPageTopBarProps {
  title?: React.ReactNode;
  subtitle?: React.ReactNode;
  onBack?: () => void;
  backLabel?: string;
  leading?: React.ReactNode;
  trailing?: React.ReactNode;
  compact?: boolean;
  showDivider?: boolean;
  className?: string;
}

export function LindoPageTopBar({
  title,
  subtitle,
  onBack,
  backLabel = "返回",
  leading,
  trailing,
  compact = false,
  showDivider = true,
  className,
}: LindoPageTopBarProps): React.ReactElement {
  const hasSubtitle = subtitle !== undefined && subtitle !== null && subtitle !== "";
  return (
    <div className={cn("w-full shrink-0", className)} style={{ backgroundColor: "var(--lindo-canvas)" }}>
      <header
        className={cn(
          "flex items-center justify-between gap-2 px-3",
          compact ? "min-h-[42px] py-1.5" : "min-h-[48px] py-2"
        )}
      >
        <div className="flex items-center gap-1.5 min-w-0 flex-1">
          {onBack && <LindoIconSvgButton iconSpec={ArrowLeftIcon} label={backLabel} size="sm" onClick={onBack} />}
          {leading && <div className="shrink-0 flex items-center">{leading}</div>}
          {(title || hasSubtitle) && (
            <div className={cn("flex flex-col min-w-0", hasSubtitle && "gap-0.5")}>
              {title && (
                <div className="lindo-text-title truncate" style={{ color: "var(--lindo-ink-primary)" }}>
                  {title}
                </div>
              )}
              {hasSubtitle && (
                <div className="lindo-text-caption truncate" style={{ color: "var(--lindo-ink-tertiary)" }}>
                  {subtitle}
                </div>
              )}
            </div>
          )}
        </div>
        {trailing && <div className="shrink-0 flex items-center gap-1">{trailing}</div>}
      </header>
      {showDivider && <LindoDivider soft />}
    </div>
  );
}

/* =========================================================================
 * 2. LindoSettingActionRow (`LD-SETTING-ACTION` — 40x across Settings/Account)
 * ========================================================================= */
export interface LindoSettingActionRowProps {
  icon?: LindoIconName;
  title: React.ReactNode;
  /** Optional subtitle; when omitted, icon/title/value center vertically cleanly. */
  description?: React.ReactNode;
  value?: React.ReactNode;
  trailing?: React.ReactNode;
  showChevron?: boolean;
  destructive?: boolean;
  disabled?: boolean;
  showDivider?: boolean;
  onClick?: () => void;
  className?: string;
}

/**
 * Canonical flat setting / account detail / navigation row
 * (consolidates Compose `LinDoSettingRow` 17x + `AccountDetailRow` 17x + `SettingsAction` 6x).
 */
export function LindoSettingActionRow({
  icon,
  title,
  description,
  value,
  trailing,
  showChevron,
  destructive = false,
  disabled = false,
  showDivider = true,
  onClick,
  className,
}: LindoSettingActionRowProps): React.ReactElement {
  const hasDesc = description !== undefined && description !== null && description !== "";
  const chevron = showChevron ?? Boolean(onClick && !trailing);

  const inner = (
    <>
      {icon && (
        <LindoIcon
          name={icon}
          size={18}
          className={cn("shrink-0", hasDesc && "mt-0.5")}
          style={{ color: destructive ? "var(--lindo-danger)" : "var(--lindo-ink-secondary)" }}
        />
      )}
      <span className={cn("flex-1 min-w-0 flex flex-col", hasDesc && "gap-0.5")}>
        <span
          className="lindo-text-body font-medium truncate"
          style={{ color: destructive ? "var(--lindo-danger)" : "var(--lindo-ink-primary)" }}
        >
          {title}
        </span>
        {hasDesc && (
          <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
            {description}
          </span>
        )}
      </span>
      {value !== undefined && value !== null && (
        <span className="lindo-text-meta truncate max-w-[180px] shrink-0" style={{ color: "var(--lindo-ink-tertiary)" }}>
          {value}
        </span>
      )}
      {trailing && <span className="shrink-0 inline-flex items-center">{trailing}</span>}
      {chevron && (
        <LindoIconSvg spec={ChevronRightIcon} size={14} className="shrink-0" style={{ color: "var(--lindo-ink-tertiary)" }} />
      )}
    </>
  );

  const rowClass = cn(
    "flex gap-3.5 w-full px-4 py-3 text-left",
    hasDesc ? "items-start" : "items-center"
  );

  return (
    <div className={cn("w-full", className)}>
      {onClick ? (
        <button
          type="button"
          disabled={disabled}
          onClick={onClick}
          className={cn(
            rowClass,
            "border-0 bg-transparent lindo-interactive lindo-focus-ring",
            disabled ? "opacity-45 cursor-default" : "cursor-pointer"
          )}
          style={{ minHeight: "48px" }}
        >
          {inner}
        </button>
      ) : (
        <div className={rowClass} style={{ minHeight: "46px" }}>
          {inner}
        </div>
      )}
      {showDivider && <LindoDivider soft insetStart={icon ? 48 : 16} />}
    </div>
  );
}

/* =========================================================================
 * 3. LindoMetricStrip (`LD-METRIC-STRIP` — 18x across TopicMap/Profile/MyTopics)
 * ========================================================================= */
export interface LindoMetricItem {
  readonly id: string;
  readonly label: string;
  readonly value: string | number;
  readonly icon?: LindoIconName;
  readonly onClick?: () => void;
}

export interface LindoMetricStripProps {
  items: readonly LindoMetricItem[];
  /** `"inline"` (`128 回复 · 4.2k 浏览`) or `"cells"` (2-line stacked TopicMap / Profile stat cells). */
  layout?: "inline" | "cells";
  className?: string;
}

export function LindoMetricStrip({
  items,
  layout = "cells",
  className,
}: LindoMetricStripProps): React.ReactElement {
  if (layout === "inline") {
    return (
      <div className={cn("inline-flex flex-wrap items-center gap-x-3 gap-y-1", className)}>
        {items.map((item, idx) => {
          const content = (
            <span className="inline-flex items-center gap-1 tabular-nums">
              {item.icon && <LindoIcon name={item.icon} size={13} style={{ color: "var(--lindo-ink-tertiary)" }} />}
              <span className="lindo-text-meta font-semibold" style={{ color: "var(--lindo-ink-primary)" }}>
                {item.value}
              </span>
              <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
                {item.label}
              </span>
            </span>
          );
          return (
            <React.Fragment key={item.id}>
              {idx > 0 && (
                <span aria-hidden="true" className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
                  ·
                </span>
              )}
              {item.onClick ? (
                <button
                  type="button"
                  onClick={item.onClick}
                  className="border-0 bg-transparent p-0 cursor-pointer hover:opacity-80 lindo-focus-ring"
                  style={{ borderRadius: "var(--lindo-radius-xs)" }}
                >
                  {content}
                </button>
              ) : (
                content
              )}
            </React.Fragment>
          );
        })}
      </div>
    );
  }

  return (
    <div
      className={cn("grid gap-2 w-full", className)}
      style={{ gridTemplateColumns: `repeat(${Math.min(Math.max(items.length, 1), 5)}, minmax(0, 1fr))` }}
    >
      {items.map((item) => {
        const inner = (
          <>
            <span className="lindo-text-title tabular-nums" style={{ color: "var(--lindo-ink-primary)" }}>
              {item.value}
            </span>
            <span className="inline-flex items-center gap-1 lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
              {item.icon && <LindoIcon name={item.icon} size={12} />}
              <span className="truncate">{item.label}</span>
            </span>
          </>
        );
        return item.onClick ? (
          <button
            key={item.id}
            type="button"
            onClick={item.onClick}
            className="flex flex-col items-start gap-0.5 px-3 py-2 border-0 text-left cursor-pointer lindo-interactive lindo-focus-ring"
            style={{
              backgroundColor: "var(--lindo-subtle-surface)",
              borderRadius: "var(--lindo-radius-sm)",
            }}
          >
            {inner}
          </button>
        ) : (
          <div
            key={item.id}
            className="flex flex-col items-start gap-0.5 px-3 py-2"
            style={{
              backgroundColor: "var(--lindo-subtle-surface)",
              borderRadius: "var(--lindo-radius-sm)",
            }}
          >
            {inner}
          </div>
        );
      })}
    </div>
  );
}

/* =========================================================================
 * 4. LindoReorderableList (`LD-REORDER-LIST` — 3x Compose + Desktop Nav/Discover order)
 * ========================================================================= */
export interface LindoReorderableItem {
  readonly id: string;
  readonly label: string;
  readonly description?: string;
  readonly icon?: LindoIconName;
  readonly hidden?: boolean;
  readonly locked?: boolean;
}

export interface LindoReorderableListProps {
  items: readonly LindoReorderableItem[];
  onReorder: (nextIds: string[]) => void;
  onToggleVisibility?: (id: string) => void;
  onReset?: () => void;
  resetLabel?: string;
  className?: string;
}

export function LindoReorderableList({
  items,
  onReorder,
  onToggleVisibility,
  onReset,
  resetLabel = "恢复默认顺序",
  className,
}: LindoReorderableListProps): React.ReactElement {
  const move = (index: number, delta: -1 | 1) => {
    const target = index + delta;
    if (target < 0 || target >= items.length) return;
    if (items[index]?.locked || items[target]?.locked) return;
    const ids = items.map((i) => i.id);
    [ids[index], ids[target]] = [ids[target], ids[index]];
    onReorder(ids);
  };

  return (
    <div className={cn("flex flex-col w-full", className)}>
      <div
        className="overflow-hidden"
        style={{
          border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
          borderRadius: "var(--lindo-radius-sm)",
        }}
      >
        {items.map((item, idx) => {
          const hasDesc = Boolean(item.description);
          return (
            <React.Fragment key={item.id}>
              {idx > 0 && <LindoDivider soft />}
              <div
                className={cn(
                  "flex gap-2.5 px-3 py-2",
                  hasDesc ? "items-start" : "items-center",
                  item.hidden && "opacity-55"
                )}
                style={{ minHeight: "42px" }}
              >
                {item.icon && (
                  <LindoIcon
                    name={item.icon}
                    size={16}
                    className={cn("shrink-0", hasDesc && "mt-0.5")}
                    style={{ color: "var(--lindo-ink-secondary)" }}
                  />
                )}
                <div className="flex-1 min-w-0 flex flex-col">
                  <span className="lindo-text-sub font-medium truncate" style={{ color: "var(--lindo-ink-primary)" }}>
                    {item.label}
                  </span>
                  {hasDesc && (
                    <span className="lindo-text-caption truncate" style={{ color: "var(--lindo-ink-tertiary)" }}>
                      {item.description}
                    </span>
                  )}
                </div>
                <div className="flex items-center gap-0.5 shrink-0">
                  {onToggleVisibility && !item.locked && (
                    <LindoIconSvgButton
                      iconSpec={item.hidden ? EyeOffIcon : EyeIcon}
                      label={item.hidden ? `显示 ${item.label}` : `隐藏 ${item.label}`}
                      size="sm"
                      onClick={() => onToggleVisibility(item.id)}
                    />
                  )}
                  <LindoIconSvgButton
                    iconSpec={ChevronUpIcon}
                    label={`上移 ${item.label}`}
                    size="sm"
                    disabled={idx === 0 || Boolean(item.locked) || Boolean(items[idx - 1]?.locked)}
                    onClick={() => move(idx, -1)}
                  />
                  <LindoIconSvgButton
                    iconSpec={ChevronDownIcon}
                    label={`下移 ${item.label}`}
                    size="sm"
                    disabled={idx === items.length - 1 || Boolean(item.locked) || Boolean(items[idx + 1]?.locked)}
                    onClick={() => move(idx, 1)}
                  />
                </div>
              </div>
            </React.Fragment>
          );
        })}
      </div>
      {onReset && (
        <div className="mt-2 flex justify-end">
          <LindoButtonBase
            size="sm"
            variant="ghost"
            leadingNode={<LindoIconSvg spec={UndoIcon} size={15} />}
            onClick={onReset}
          >
            {resetLabel}
          </LindoButtonBase>
        </div>
      )}
    </div>
  );
}

/* =========================================================================
 * 5. LindoAppIconTile (`LD-APP-ICON-TILE` — 2x Desktop + 2x Compose + Brand v4)
 * ========================================================================= */
export interface LindoAppIconTileProps {
  label?: string;
  subtitle?: string;
  badge?: string;
  brandVariant?: LindoBrandVariant;
  artwork?: React.ReactNode;
  sizePx?: number;
  selected?: boolean;
  onClick?: () => void;
  className?: string;
}

/** Selectable app-icon tile mirroring Desktop `AppIconTile` & Compose `LinDoLauncherIconTile`. */
export function LindoAppIconTile({
  label,
  subtitle,
  badge,
  brandVariant = "auto",
  artwork,
  sizePx = 44,
  selected = false,
  onClick,
  className,
}: LindoAppIconTileProps): React.ReactElement {
  const { density } = useLindoTheme();
  const isLightweight = density === "lightweight";

  const tile = (
    <span
      className="relative inline-flex items-center justify-center shrink-0 overflow-hidden"
      style={{
        width: `${sizePx}px`,
        height: `${sizePx}px`,
        borderRadius: isLightweight ? "0px" : `${Math.round(sizePx * 0.25)}px`,
        backgroundColor: "var(--lindo-subtle-surface)",
        border: selected
          ? "1.5px solid var(--lindo-accent)"
          : "var(--lindo-hairline-width) solid var(--lindo-hairline)",
      }}
    >
      {artwork ?? <LindoBrandMark size={sizePx} variant={brandVariant} />}
      {selected && (
        <span
          aria-hidden="true"
          className="absolute right-0.5 bottom-0.5 inline-flex items-center justify-center"
          style={{
            width: "15px",
            height: "15px",
            borderRadius: "var(--lindo-radius-pill)",
            backgroundColor: "var(--lindo-accent)",
            color: "var(--lindo-publish-fg)",
          }}
        >
          <LindoIconSvg spec={CheckIcon} size={10} />
        </span>
      )}
    </span>
  );

  if (!label && !subtitle && !badge) {
    return onClick ? (
      <button
        type="button"
        role="radio"
        aria-checked={selected}
        onClick={onClick}
        className={cn("inline-flex border-0 bg-transparent p-0 cursor-pointer lindo-focus-ring", className)}
        style={{ borderRadius: isLightweight ? "0px" : `${Math.round(sizePx * 0.25)}px` }}
      >
        {tile}
      </button>
    ) : (
      <span className={cn("inline-flex", className)}>{tile}</span>
    );
  }

  const content = (
    <>
      {tile}
      <span className="flex flex-col items-center gap-0.5 min-w-0 max-w-[96px]">
        <span className="inline-flex items-center gap-1 max-w-full">
          {label && (
            <span
              className="lindo-text-caption font-medium truncate"
              style={{ color: selected ? "var(--lindo-ink-primary)" : "var(--lindo-ink-secondary)" }}
            >
              {label}
            </span>
          )}
          {badge && <LindoBadge tone="accent">{badge}</LindoBadge>}
        </span>
        {subtitle && (
          <span className="lindo-text-caption truncate max-w-full" style={{ color: "var(--lindo-ink-tertiary)" }}>
            {subtitle}
          </span>
        )}
      </span>
    </>
  );

  const classes = cn(
    "inline-flex flex-col items-center gap-1.5 px-2.5 py-2 text-center lindo-focus-ring",
    onClick && "cursor-pointer lindo-interactive",
    className
  );
  const frameStyle: React.CSSProperties = {
    borderRadius: "var(--lindo-radius-sm)",
    backgroundColor: selected ? "var(--lindo-selected-row-bg)" : "transparent",
    border: selected
      ? "var(--lindo-hairline-width) solid color-mix(in srgb, var(--lindo-accent) 45%, transparent)"
      : "var(--lindo-hairline-width) solid transparent",
  };

  return onClick ? (
    <button type="button" role="radio" aria-checked={selected} onClick={onClick} className={classes} style={frameStyle}>
      {content}
    </button>
  ) : (
    <div className={classes} style={frameStyle}>
      {content}
    </div>
  );
}
