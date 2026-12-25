import React, { useState } from "react";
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
  testId?: string;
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
  testId,
  className,
}: LindoPageTopBarProps): React.ReactElement {
  const hasSubtitle = subtitle !== undefined && subtitle !== null && subtitle !== "";
  return (
    <div
      data-testid={testId}
      className={cn("w-full shrink-0", className)}
      style={{ backgroundColor: "var(--lindo-canvas)" }}
    >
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
  /** Optional inline accent badge beside title (e.g. `"BETA"`). */
  badgeText?: string;
  /** Optional accent update indicator dot shown before trailing value/chevron. */
  dot?: boolean;
  /** Tints `value` with semantic accent color instead of tertiary ink. */
  highlightValue?: boolean;
  /** Explicit semantic color override for `value`. */
  valueColor?: string;
  trailing?: React.ReactNode;
  showChevron?: boolean;
  destructive?: boolean;
  disabled?: boolean;
  showDivider?: boolean;
  onClick?: () => void;
  testId?: string;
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
  badgeText,
  dot = false,
  highlightValue = false,
  valueColor,
  trailing,
  showChevron,
  destructive = false,
  disabled = false,
  showDivider = true,
  onClick,
  testId,
  className,
}: LindoSettingActionRowProps): React.ReactElement {
  const hasDesc = description !== undefined && description !== null && description !== "";
  const chevron = showChevron ?? Boolean(onClick && !trailing);
  const resolvedValueColor =
    valueColor ?? (highlightValue ? "var(--lindo-accent)" : "var(--lindo-ink-tertiary)");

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
        <span className="inline-flex items-center gap-1.5 min-w-0">
          <span
            className="lindo-text-body font-medium truncate"
            style={{ color: destructive ? "var(--lindo-danger)" : "var(--lindo-ink-primary)" }}
          >
            {title}
          </span>
          {badgeText && <LindoBadge tone="accent">{badgeText}</LindoBadge>}
        </span>
        {hasDesc && (
          <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
            {description}
          </span>
        )}
      </span>
      {dot && <LindoBadge kind="dot" tone="accent" />}
      {value !== undefined && value !== null && (
        <span
          className={cn("lindo-text-meta truncate max-w-[180px] shrink-0", highlightValue && "font-medium")}
          style={{ color: resolvedValueColor }}
        >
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
    <div className={cn("w-full", className)} data-testid={testId}>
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

export type LindoMetricStripLayout = "inline" | "cells" | "wrap-grid" | "scroll";

export interface LindoMetricStripProps {
  items: readonly LindoMetricItem[];
  /** `"inline"`, `"cells"` (single-row grid), `"wrap-grid"` (multi-row wrapping for 6-8 stats), or `"scroll"` (horizontal strip). */
  layout?: LindoMetricStripLayout;
  /** Optional explicit column count when `layout="wrap-grid"`. */
  columns?: number;
  testId?: string;
  className?: string;
}

export function LindoMetricStrip({
  items,
  layout = "cells",
  columns,
  testId,
  className,
}: LindoMetricStripProps): React.ReactElement {
  if (layout === "inline") {
    return (
      <div
        data-testid={testId}
        data-lindo-metric-layout="inline"
        className={cn("inline-flex flex-wrap items-center gap-x-3 gap-y-1", className)}
      >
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

  const renderCell = (item: LindoMetricItem, cellStyle?: React.CSSProperties) => {
    const inner = (
      <>
        <span className="lindo-text-title tabular-nums" style={{ color: "var(--lindo-ink-primary)" }}>
          {item.value}
        </span>
        <span className="inline-flex items-center gap-1 lindo-text-caption max-w-full" style={{ color: "var(--lindo-ink-tertiary)" }}>
          {item.icon && <LindoIcon name={item.icon} size={12} />}
          <span className="truncate">{item.label}</span>
        </span>
      </>
    );
    const baseStyle: React.CSSProperties = {
      backgroundColor: "var(--lindo-subtle-surface)",
      borderRadius: "var(--lindo-radius-sm)",
      ...cellStyle,
    };
    return item.onClick ? (
      <button
        key={item.id}
        type="button"
        onClick={item.onClick}
        className="flex flex-col items-start gap-0.5 px-3 py-2 border-0 text-left min-w-0 cursor-pointer lindo-interactive lindo-focus-ring"
        style={baseStyle}
      >
        {inner}
      </button>
    ) : (
      <div
        key={item.id}
        className="flex flex-col items-start gap-0.5 px-3 py-2 min-w-0"
        style={baseStyle}
      >
        {inner}
      </div>
    );
  };

  if (layout === "scroll") {
    return (
      <div
        data-testid={testId}
        data-lindo-metric-layout="scroll"
        className={cn("flex items-stretch gap-2 w-full overflow-x-auto lindo-no-scrollbar pb-0.5", className)}
      >
        {items.map((item) => renderCell(item, { minWidth: "80px", flexShrink: 0 }))}
      </div>
    );
  }

  if (layout === "wrap-grid") {
    return (
      <div
        data-testid={testId}
        data-lindo-metric-layout="wrap-grid"
        className={cn("grid gap-2 w-full", className)}
        style={{
          gridTemplateColumns: columns
            ? `repeat(${Math.max(1, columns)}, minmax(0, 1fr))`
            : "repeat(auto-fit, minmax(88px, 1fr))",
        }}
      >
        {items.map((item) => renderCell(item))}
      </div>
    );
  }

  return (
    <div
      data-testid={testId}
      data-lindo-metric-layout="cells"
      className={cn("grid gap-2 w-full", className)}
      style={{ gridTemplateColumns: `repeat(${Math.min(Math.max(items.length, 1), 5)}, minmax(0, 1fr))` }}
    >
      {items.map((item) => renderCell(item))}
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
  /** Renders a 6-dot drag handle supporting pointer drag & keyboard ArrowUp/ArrowDown reorder (default `true`). */
  showDragHandle?: boolean;
  /** When `true`, only shows the reset button if `isDirty` is `true`. */
  showResetOnlyWhenDirty?: boolean;
  isDirty?: boolean;
  testId?: string;
  className?: string;
}

function SixDotHandleGlyph(): React.ReactElement {
  return (
    <svg width="12" height="14" viewBox="0 0 12 14" fill="currentColor" aria-hidden="true">
      <circle cx="3.5" cy="3" r="1.15" />
      <circle cx="8.5" cy="3" r="1.15" />
      <circle cx="3.5" cy="7" r="1.15" />
      <circle cx="8.5" cy="7" r="1.15" />
      <circle cx="3.5" cy="11" r="1.15" />
      <circle cx="8.5" cy="11" r="1.15" />
    </svg>
  );
}

export function LindoReorderableList({
  items,
  onReorder,
  onToggleVisibility,
  onReset,
  resetLabel = "恢复默认顺序",
  showDragHandle = true,
  showResetOnlyWhenDirty = false,
  isDirty = false,
  testId,
  className,
}: LindoReorderableListProps): React.ReactElement {
  const [draggingId, setDraggingId] = useState<string | null>(null);
  const [dragOverId, setDragOverId] = useState<string | null>(null);

  const move = (index: number, delta: -1 | 1) => {
    const target = index + delta;
    if (target < 0 || target >= items.length) return;
    if (items[index]?.locked || items[target]?.locked) return;
    const ids = items.map((i) => i.id);
    [ids[index], ids[target]] = [ids[target], ids[index]];
    onReorder(ids);
  };

  const moveToIndex = (fromIndex: number, toIndex: number) => {
    if (fromIndex === toIndex || fromIndex < 0 || toIndex < 0 || fromIndex >= items.length || toIndex >= items.length) {
      return;
    }
    if (items[fromIndex]?.locked || items[toIndex]?.locked) return;
    const step = fromIndex < toIndex ? 1 : -1;
    for (let i = fromIndex; i !== toIndex + step; i += step) {
      if (items[i]?.locked) return;
    }
    const ids = items.map((i) => i.id);
    const [moved] = ids.splice(fromIndex, 1);
    ids.splice(toIndex, 0, moved);
    onReorder(ids);
  };

  const shouldShowReset = Boolean(onReset && (!showResetOnlyWhenDirty || isDirty));

  return (
    <div className={cn("flex flex-col w-full", className)} data-testid={testId}>
      <div
        className="overflow-hidden"
        style={{
          border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
          borderRadius: "var(--lindo-radius-sm)",
        }}
      >
        {items.map((item, idx) => {
          const hasDesc = Boolean(item.description);
          const isDropTarget = dragOverId === item.id && draggingId !== item.id && !item.locked;
          return (
            <React.Fragment key={item.id}>
              {idx > 0 && <LindoDivider soft />}
              <div
                draggable={showDragHandle && !item.locked}
                data-lindo-reorder-item={item.id}
                onDragStart={(e) => {
                  if (item.locked) {
                    e.preventDefault();
                    return;
                  }
                  setDraggingId(item.id);
                  e.dataTransfer?.setData("text/plain", item.id);
                }}
                onDragOver={(e) => {
                  if (item.locked || !draggingId) return;
                  e.preventDefault();
                  if (dragOverId !== item.id) setDragOverId(item.id);
                }}
                onDrop={(e) => {
                  e.preventDefault();
                  const fromId = draggingId ?? e.dataTransfer?.getData("text/plain");
                  setDraggingId(null);
                  setDragOverId(null);
                  if (!fromId || fromId === item.id || item.locked) return;
                  const fromIdx = items.findIndex((x) => x.id === fromId);
                  if (fromIdx >= 0) moveToIndex(fromIdx, idx);
                }}
                onDragEnd={() => {
                  setDraggingId(null);
                  setDragOverId(null);
                }}
                className={cn(
                  "flex gap-2.5 px-3 py-2",
                  hasDesc ? "items-start" : "items-center",
                  item.hidden && "opacity-55",
                  draggingId === item.id && "opacity-60"
                )}
                style={{
                  minHeight: "42px",
                  backgroundColor: isDropTarget ? "var(--lindo-selected-row-bg)" : "transparent",
                }}
              >
                {showDragHandle && (
                  <button
                    type="button"
                    disabled={Boolean(item.locked)}
                    aria-label={`拖动排序 ${item.label}`}
                    title={item.locked ? `${item.label} 已固定` : "拖动或按方向键 ↑/↓ 调整顺序"}
                    onKeyDown={(e) => {
                      if (item.locked) return;
                      if (e.key === "ArrowUp") {
                        e.preventDefault();
                        move(idx, -1);
                      } else if (e.key === "ArrowDown") {
                        e.preventDefault();
                        move(idx, 1);
                      }
                    }}
                    className={cn(
                      "inline-flex items-center justify-center shrink-0 w-6 h-7 border-0 bg-transparent lindo-focus-ring lindo-touch-target",
                      item.locked ? "opacity-30 cursor-default" : "cursor-grab active:cursor-grabbing"
                    )}
                    style={{ color: "var(--lindo-ink-tertiary)", borderRadius: "var(--lindo-radius-xs)" }}
                  >
                    <SixDotHandleGlyph />
                  </button>
                )}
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
      {shouldShowReset && onReset && (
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
  /** Optional base icon image URL for dual-layer launcher icon previews. */
  baseImageUrl?: string;
  /** Optional overlay expression image URL (suppressed when `respectHideMascot` is true). */
  expressionImageUrl?: string;
  /** Suppresses `expressionImageUrl` overlay to honor hide-mascot preferences. */
  respectHideMascot?: boolean;
  /** Optional system dark-mode override for previewing dark/light variants independent of active theme. */
  systemDark?: boolean;
  sizePx?: number;
  selected?: boolean;
  onClick?: () => void;
  testId?: string;
  className?: string;
}

/** Selectable app-icon tile mirroring Desktop `AppIconTile` & Compose `LinDoLauncherIconTile`. */
export function LindoAppIconTile({
  label,
  subtitle,
  badge,
  brandVariant = "auto",
  artwork,
  baseImageUrl,
  expressionImageUrl,
  respectHideMascot = false,
  systemDark,
  sizePx = 44,
  selected = false,
  onClick,
  testId,
  className,
}: LindoAppIconTileProps): React.ReactElement {
  const { density } = useLindoTheme();
  const isLightweight = density === "lightweight";

  const resolvedBrandVariant: LindoBrandVariant =
    brandVariant === "auto" && systemDark !== undefined
      ? systemDark
        ? "amber"
        : "ceramic"
      : brandVariant;

  const renderedArtwork = artwork ? (
    artwork
  ) : baseImageUrl ? (
    <span className="relative inline-block w-full h-full">
      <img src={baseImageUrl} alt={label ?? "应用图标"} className="w-full h-full object-cover" />
      {expressionImageUrl && !respectHideMascot && (
        <img
          src={expressionImageUrl}
          alt=""
          aria-hidden="true"
          data-lindo-icon-expression="true"
          className="absolute inset-0 w-full h-full object-cover pointer-events-none"
        />
      )}
    </span>
  ) : (
    <LindoBrandMark size={sizePx} variant={resolvedBrandVariant} />
  );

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
      {renderedArtwork}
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
        data-testid={testId}
        onClick={onClick}
        className={cn("inline-flex border-0 bg-transparent p-0 cursor-pointer lindo-focus-ring", className)}
        style={{ borderRadius: isLightweight ? "0px" : `${Math.round(sizePx * 0.25)}px` }}
      >
        {tile}
      </button>
    ) : (
      <span data-testid={testId} className={cn("inline-flex", className)}>
        {tile}
      </span>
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
    <button
      type="button"
      role="radio"
      aria-checked={selected}
      data-testid={testId}
      onClick={onClick}
      className={classes}
      style={frameStyle}
    >
      {content}
    </button>
  ) : (
    <div data-testid={testId} className={classes} style={frameStyle}>
      {content}
    </div>
  );
}
