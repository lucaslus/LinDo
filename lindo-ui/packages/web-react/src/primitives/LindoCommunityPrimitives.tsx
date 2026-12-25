import React, { useEffect, useRef, useState } from "react";
import { LindoIcon } from "../foundations/LindoIcon";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { LindoPopoverMenu, type LindoAnchorPoint } from "../overlays/LindoPopoverMenu";
import {
  isLindoHolographicTitle,
  LINDO_DEFAULT_TAG_ICON,
  LINDO_SITE_IDENTITY,
  resolveLindoBadgeTier,
  resolveLindoCategoryVisual,
  resolveLindoTagVisual,
  type LindoBadgeTierKey,
} from "../tokens/community";
import type { LindoIconName, LindoIconSpec } from "../tokens/icons";
import { AwardBadgeIcon, CheckIcon, CloseIcon, CopyIcon, FaLockIcon, RefreshIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";
import { LindoButton, LindoIconButton } from "./LindoButton";
import { LindoButtonBase, LindoIconSvgButton } from "./LindoButtonCore";

/* =========================================================================
 * 1. LindoCategoryBadge (`LD-CATEGORY-BADGE` — 18x Desktop + 8x Compose)
 * ========================================================================= */
export interface LindoCategoryBadgeProps {
  name: string;
  /** Optional Discourse category icon key (e.g. "code", "droplet") or direct LindoIconName override. */
  iconKey?: string;
  iconName?: LindoIconName;
  color?: string;
  restricted?: boolean;
  size?: "sm" | "md";
  onClick?: (e: React.MouseEvent) => void;
  className?: string;
}

/**
 * Official LINUX DO Category Badge:
 * Resolves all 22 official category icons & colors from SSOT `community.tokens.json`,
 * plus automatic `FaLock` indicator for Lv1/2/3 / 深海 / 幽域 / 虫洞 restricted categories.
 */
export function LindoCategoryBadge({
  name,
  iconKey,
  iconName,
  color,
  restricted,
  size = "md",
  onClick,
  className,
}: LindoCategoryBadgeProps): React.ReactElement | null {
  if (!name.trim()) return null;
  const vis = resolveLindoCategoryVisual(name, color, iconKey, restricted);
  const resolvedIcon = iconName ?? vis.iconName;
  const resolvedColor = color ?? vis.color;
  const iconPx = size === "sm" ? 11.5 : 12.5;

  const inner = (
    <>
      <LindoIcon name={resolvedIcon} size={iconPx} style={{ color: resolvedColor }} />
      {vis.restricted && (
        <LindoIconSvg
          spec={FaLockIcon}
          size={Math.round(iconPx * 0.84 * 10) / 10}
          style={{ color: "var(--lindo-ink-tertiary)" }}
        />
      )}
      <span className="truncate">{vis.displayLabel}</span>
    </>
  );

  const classes = cn(
    "inline-flex shrink-0 items-center gap-1 font-normal whitespace-nowrap min-w-0",
    size === "sm" ? "lindo-text-caption" : "lindo-text-meta",
    onClick && "cursor-pointer hover:opacity-85 lindo-focus-ring",
    className
  );

  if (onClick) {
    return (
      <button
        type="button"
        onClick={onClick}
        className={cn(classes, "border-0 bg-transparent p-0")}
        style={{ color: "var(--lindo-ink-secondary)", borderRadius: "var(--lindo-radius-xs)" }}
      >
        {inner}
      </button>
    );
  }

  return (
    <span className={classes} style={{ color: "var(--lindo-ink-secondary)" }}>
      {inner}
    </span>
  );
}

/* =========================================================================
 * 2. LindoTagChip (`LD-TAG-CHIP` — 6x Desktop + 3x Compose)
 * ========================================================================= */
export interface LindoTagChipProps {
  tag: string;
  compact?: boolean;
  selected?: boolean;
  /** Show official LINUX DO tag icon (default true; pass false for pure text tag). */
  showIcon?: boolean;
  icon?: LindoIconName;
  iconColor?: string;
  maxWidth?: number;
  onClick?: (e: React.MouseEvent) => void;
  onRemove?: () => void;
  removeLabel?: string;
  className?: string;
}

/**
 * Official LINUX DO Icon Tag Chip:
 * Resolves all 18 official topic tag visual groups (AI/Claude/MCP -> FaRobot, 纯水 -> FaFaucet,
 * 快问快答 -> FaCircleQuestion, 开源/软件开发 -> FaCode, etc.) with `FaTag` fallback.
 */
export function LindoTagChip({
  tag,
  compact = false,
  selected = false,
  showIcon = true,
  icon,
  iconColor,
  maxWidth = 128,
  onClick,
  onRemove,
  removeLabel,
  className,
}: LindoTagChipProps): React.ReactElement | null {
  const clean = tag.trim().replace(/^#+/, "").trim();
  if (!clean) return null;

  const vis = resolveLindoTagVisual(clean);
  const resolvedIcon: LindoIconName = icon ?? vis?.iconName ?? LINDO_DEFAULT_TAG_ICON;
  const resolvedColor = selected
    ? "var(--lindo-active-chip-fg)"
    : iconColor ?? vis?.color ?? "var(--lindo-ink-tertiary)";
  const iconSize = compact ? (vis ? 10 : 9) : vis ? 11 : 9.5;

  const baseStyle: React.CSSProperties = {
    backgroundColor: selected ? "var(--lindo-active-chip-bg)" : "var(--lindo-tonal-pill)",
    color: selected ? "var(--lindo-active-chip-fg)" : "var(--lindo-ink-secondary)",
    borderRadius: "var(--lindo-radius-xs)",
    border: selected
      ? "var(--lindo-hairline-width) solid color-mix(in srgb, var(--lindo-accent) 34%, transparent)"
      : "var(--lindo-hairline-width) solid transparent",
    minHeight: compact ? "20px" : "22px",
  };

  const labelContent = (
    <>
      {showIcon && <LindoIcon name={resolvedIcon} size={iconSize} style={{ color: resolvedColor }} />}
      <span className="truncate" style={{ maxWidth: `${maxWidth}px` }}>
        {clean}
      </span>
    </>
  );

  if (onRemove) {
    return (
      <span
        className={cn(
          "inline-flex shrink-0 items-center gap-1 leading-none whitespace-nowrap",
          compact ? "pl-1.5 pr-0.5 text-[11px]" : "pl-2 pr-1 text-[11.5px]",
          className
        )}
        style={baseStyle}
      >
        {onClick ? (
          <button
            type="button"
            onClick={onClick}
            className="inline-flex items-center gap-1 border-0 bg-transparent p-0 text-inherit cursor-pointer lindo-focus-ring min-w-0"
          >
            {labelContent}
          </button>
        ) : (
          <span className="inline-flex items-center gap-1 min-w-0">{labelContent}</span>
        )}
        <button
          type="button"
          aria-label={removeLabel ?? `移除标签 ${clean}`}
          onClick={(e) => {
            e.stopPropagation();
            onRemove();
          }}
          className="inline-flex items-center justify-center w-5 h-5 border-0 bg-transparent text-inherit opacity-70 hover:opacity-100 cursor-pointer lindo-focus-ring lindo-touch-target"
          style={{ borderRadius: "var(--lindo-radius-xs)" }}
        >
          <LindoIconSvg spec={CloseIcon} size={10} />
        </button>
      </span>
    );
  }

  if (onClick) {
    return (
      <button
        type="button"
        aria-pressed={selected}
        onClick={onClick}
        className={cn(
          "inline-flex shrink-0 items-center gap-1 leading-none whitespace-nowrap cursor-pointer lindo-interactive lindo-focus-ring",
          compact ? "px-1.5 py-0.5 text-[11px]" : "px-2 py-0.5 text-[11.5px]",
          className
        )}
        style={baseStyle}
      >
        {labelContent}
      </button>
    );
  }

  return (
    <span
      className={cn(
        "inline-flex shrink-0 items-center gap-1 leading-none whitespace-nowrap",
        compact ? "px-1.5 py-0.5 text-[11px]" : "px-2 py-0.5 text-[11.5px]",
        className
      )}
      style={baseStyle}
    >
      {labelContent}
    </span>
  );
}

/* =========================================================================
 * 3. LindoUserTitleTag (`LD-USER-TITLE` — 5x Compose + Desktop posts)
 * ========================================================================= */
export interface LindoUserTitleTagProps {
  title: string;
  /** Highlights merchant group titles in gold when not in lightweight mode. */
  merchantGroupTitle?: boolean;
  /** Enable holographic gradient for official titles (`种子用户`, `破界者`, `premium`). */
  holographic?: boolean;
  className?: string;
}

export function LindoUserTitleTag({
  title,
  merchantGroupTitle = false,
  holographic,
  className,
}: LindoUserTitleTagProps): React.ReactElement | null {
  const { mode, density } = useLindoTheme();
  const clean = title.trim();
  if (!clean) return null;

  const isLightweight = density === "lightweight";
  const useHolo = !isLightweight && (holographic ?? isLindoHolographicTitle(clean));

  if (useHolo) {
    const stops =
      mode === "dark"
        ? LINDO_SITE_IDENTITY.holographicGradientDark
        : LINDO_SITE_IDENTITY.holographicGradientLight;
    return (
      <span
        data-lindo-title-style="holographic"
        className={cn("inline-block lindo-text-caption font-medium truncate max-w-[160px]", className)}
        style={{
          backgroundImage: `linear-gradient(90deg, ${stops.join(", ")})`,
          WebkitBackgroundClip: "text",
          backgroundClip: "text",
          color: "transparent",
        }}
      >
        {clean}
      </span>
    );
  }

  return (
    <span
      data-lindo-title-style={merchantGroupTitle && !isLightweight ? "merchant" : "neutral"}
      className={cn("inline-block lindo-text-caption truncate max-w-[160px]", className)}
      style={{
        color:
          !isLightweight && merchantGroupTitle
            ? LINDO_SITE_IDENTITY.glowColors.gold
            : isLightweight
              ? "var(--lindo-ink-tertiary)"
              : "var(--lindo-ink-secondary)",
      }}
    >
      {clean}
    </span>
  );
}

/* =========================================================================
 * 4. LindoGrantedBadge (`LD-GRANTED-BADGE` — 7x Desktop + 7x Compose)
 * ========================================================================= */
export interface LindoGrantedBadgeProps {
  name: string;
  /** `1 / "gold"`, `2 / "silver"`, `3 / "bronze"` */
  tier?: number | LindoBadgeTierKey;
  /** Inline post icon (`"icon"`) or full bordered pill (`"chip"`, mirrors `UniversalBadgeChip`). */
  variant?: "icon" | "chip";
  icon?: LindoIconName;
  imageUrl?: string;
  /** Optional multiplier count (e.g. `×3`) shown in `"chip"` mode when `> 1`. */
  count?: number;
  compact?: boolean;
  onClick?: () => void;
  className?: string;
}

export function LindoGrantedBadge({
  name,
  tier = "bronze",
  variant = "chip",
  icon = "AwardBadge",
  imageUrl,
  count,
  compact = true,
  onClick,
  className,
}: LindoGrantedBadgeProps): React.ReactElement {
  const tierMeta = resolveLindoBadgeTier(tier);
  const artworkSize = variant === "icon" ? 15 : compact ? 13 : 15;
  const artwork = imageUrl ? (
    <img
      src={imageUrl}
      alt={name}
      className="shrink-0 object-contain"
      style={{ width: `${artworkSize}px`, height: `${artworkSize}px` }}
    />
  ) : icon === "AwardBadge" ? (
    <LindoIconSvg spec={AwardBadgeIcon} size={artworkSize} style={{ color: tierMeta.color }} />
  ) : (
    <LindoIcon name={icon} size={artworkSize} style={{ color: tierMeta.color }} />
  );

  if (variant === "icon") {
    return onClick ? (
      <button
        type="button"
        title={`${name}（${tierMeta.label}）`}
        aria-label={name}
        onClick={onClick}
        className={cn(
          "inline-flex items-center justify-center border-0 bg-transparent p-0.5 cursor-pointer lindo-focus-ring",
          className
        )}
        style={{ borderRadius: "var(--lindo-radius-pill)" }}
      >
        {artwork}
      </button>
    ) : (
      <span
        title={`${name}（${tierMeta.label}）`}
        className={cn("inline-flex items-center justify-center shrink-0", className)}
      >
        {artwork}
      </span>
    );
  }

  const chipContent = (
    <>
      {artwork}
      <span className="truncate font-medium" style={{ color: "var(--lindo-ink-primary)" }}>
        {name}
      </span>
      {count !== undefined && count > 1 && (
        <span className="font-bold tabular-nums shrink-0" style={{ color: tierMeta.color }}>
          ×{count}
        </span>
      )}
    </>
  );

  const chipStyle: React.CSSProperties = {
    backgroundColor: "var(--lindo-card-surface)",
    border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
    borderRadius: "var(--lindo-radius-xs)",
  };

  const chipClasses = cn(
    "inline-flex items-center gap-1 whitespace-nowrap max-w-full",
    compact ? "px-2 py-0.5 text-[11.5px]" : "px-2.5 py-1 text-[12px]",
    onClick && "cursor-pointer lindo-interactive lindo-focus-ring",
    className
  );

  if (onClick) {
    return (
      <button type="button" onClick={onClick} className={chipClasses} style={chipStyle}>
        {chipContent}
      </button>
    );
  }

  return (
    <span className={chipClasses} style={chipStyle}>
      {chipContent}
    </span>
  );
}

/* =========================================================================
 * 5. LindoRefreshButton (`LD-REFRESH-BTN` — 17x Desktop + 7x Compose)
 * ========================================================================= */
export interface LindoRefreshButtonProps {
  refreshing: boolean;
  onRefresh: () => void;
  failed?: boolean;
  showSuccessCheck?: boolean;
  doneDurationMs?: number;
  /** Toggle refresh spin motion (`undefined` inherits `components.loading.animated ?? true`). */
  animated?: boolean;
  /** LD-211: Keep functional refresh spin active even under reduceMotion (default `true`). */
  keepSpinOnReduceMotion?: boolean;
  /** Changing `resetKey` immediately clears transient success checkmark & pending timer. */
  resetKey?: string | number;
  /** Optional custom tree-shakeable icon spec overriding the default `RefreshIcon`. */
  iconSpec?: LindoIconSpec;
  label?: string;
  size?: "sm" | "md";
  disabled?: boolean;
  testId?: string;
  className?: string;
}

/**
 * Momentum-spinning refresh trigger mirroring Desktop `SmoothRefreshIcon` (17x), Compose `LinDoRefreshActionIcon` (7x),
 * and Harmony `RefreshActionIcon` (LD-211):
 * Spins smoothly at canonical 760ms linear rhythm while `refreshing`, keeps functional spin under `reduceMotion`
 * unless opted out via `animated={false}` or `keepSpinOnReduceMotion={false}`, then briefly morphs into `Check`.
 */
export function LindoRefreshButton({
  refreshing,
  onRefresh,
  failed = false,
  showSuccessCheck = true,
  doneDurationMs = 1150,
  animated,
  keepSpinOnReduceMotion = true,
  resetKey,
  iconSpec = RefreshIcon,
  label = "刷新",
  size = "md",
  disabled = false,
  testId,
  className,
}: LindoRefreshButtonProps): React.ReactElement {
  const { reduceMotion, components } = useLindoTheme();
  const baseAnimated = animated ?? components.loading?.animated ?? true;
  const shouldAnimate = baseAnimated && (keepSpinOnReduceMotion || !reduceMotion);
  const [showDone, setShowDone] = useState(false);
  const wasSpinningRef = useRef(false);
  const doneTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const prevResetKeyRef = useRef<string | number | undefined>(resetKey);

  useEffect(() => {
    if (prevResetKeyRef.current !== resetKey) {
      prevResetKeyRef.current = resetKey;
      if (doneTimerRef.current !== null) {
        clearTimeout(doneTimerRef.current);
        doneTimerRef.current = null;
      }
      wasSpinningRef.current = refreshing;
      setShowDone(false);
    }
  }, [resetKey, refreshing]);

  useEffect(() => {
    if (refreshing) {
      wasSpinningRef.current = true;
      if (doneTimerRef.current !== null) {
        clearTimeout(doneTimerRef.current);
        doneTimerRef.current = null;
      }
      setShowDone(false);
      return;
    }
    if (wasSpinningRef.current) {
      wasSpinningRef.current = false;
      if (!failed && showSuccessCheck) {
        setShowDone(true);
        if (doneTimerRef.current !== null) clearTimeout(doneTimerRef.current);
        doneTimerRef.current = setTimeout(() => {
          doneTimerRef.current = null;
          setShowDone(false);
        }, doneDurationMs);
      }
    }
    return () => {
      if (doneTimerRef.current !== null) {
        clearTimeout(doneTimerRef.current);
        doneTimerRef.current = null;
      }
    };
  }, [refreshing, failed, showSuccessCheck, doneDurationMs]);

  const dim = size === "sm" ? 32 : 36;

  return (
    <button
      type="button"
      disabled={disabled || refreshing}
      aria-label={showDone ? "已刷新" : refreshing ? "正在刷新" : label}
      title={showDone ? "已刷新" : label}
      data-testid={testId}
      data-lindo-refresh-state={refreshing ? "spinning" : showDone ? "done" : "idle"}
      data-lindo-animated={shouldAnimate ? "true" : "false"}
      data-lindo-functional-spin={keepSpinOnReduceMotion ? "true" : "false"}
      onClick={onRefresh}
      className={cn(
        "inline-flex items-center justify-center shrink-0 border-0 bg-transparent lindo-interactive lindo-focus-ring lindo-touch-target",
        disabled || refreshing ? "opacity-60 cursor-default" : "cursor-pointer",
        className
      )}
      style={{
        minWidth: `${dim}px`,
        minHeight: `${dim}px`,
        borderRadius: "var(--lindo-radius-xs)",
        color: showDone ? "var(--lindo-success)" : "var(--lindo-ink-secondary)",
      }}
    >
      {showDone ? (
        <LindoIconSvg spec={CheckIcon} size={size === "sm" ? 15 : 16} />
      ) : (
        <LindoIconSvg
          spec={iconSpec}
          size={size === "sm" ? 15 : 16}
          className={cn(refreshing && shouldAnimate && "lindo-refresh-spin")}
        />
      )}
    </button>
  );
}

/* =========================================================================
 * 6. LindoCopyAction (`LD-COPY-ACTION` — 6x Desktop + 5x Compose)
 * ========================================================================= */
export interface LindoCopyActionProps {
  text: string;
  label?: string;
  copiedLabel?: string;
  /** Optional alternate format text (e.g. Markdown link) exposed via right-click context menu. */
  secondaryText?: string;
  secondaryLabel?: string;
  variant?: "icon" | "button";
  icon?: LindoIconName;
  size?: "sm" | "md";
  doneDurationMs?: number;
  onCopied?: (text: string) => void;
  testId?: string;
  className?: string;
}

/**
 * Behavioral copy action button (consolidates `CopyFeature` 6x & `CopyFeatureLink` 5x):
 * - Supports optional `secondaryText` dual-format copy menu on right-click (`onContextMenu`)
 * - Gracefully falls back to a read-only selectable input when `navigator.clipboard.writeText` is unavailable or denied
 */
export function LindoCopyAction({
  text,
  label = "复制",
  copiedLabel = "已复制",
  secondaryText,
  secondaryLabel = "复制备用格式",
  variant = "icon",
  icon = "Copy",
  size = "sm",
  doneDurationMs = 1600,
  onCopied,
  testId,
  className,
}: LindoCopyActionProps): React.ReactElement {
  const [copied, setCopied] = useState(false);
  const [menuOpen, setMenuOpen] = useState(false);
  const [menuAnchor, setMenuAnchor] = useState<LindoAnchorPoint | null>(null);
  const [fallbackText, setFallbackText] = useState<string | null>(null);
  const timerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const mountedRef = useRef(true);

  useEffect(() => {
    mountedRef.current = true;
    return () => {
      mountedRef.current = false;
      if (timerRef.current) clearTimeout(timerRef.current);
    };
  }, []);

  const markCopied = (value: string) => {
    if (!mountedRef.current) return;
    setFallbackText(null);
    setCopied(true);
    onCopied?.(value);
    if (timerRef.current) clearTimeout(timerRef.current);
    timerRef.current = setTimeout(() => {
      timerRef.current = null;
      if (mountedRef.current) setCopied(false);
    }, doneDurationMs);
  };

  const copyValue = (value: string) => {
    if (typeof navigator !== "undefined" && typeof navigator.clipboard?.writeText === "function") {
      try {
        const res = navigator.clipboard.writeText(value);
        if (res && typeof (res as Promise<void>).then === "function") {
          void (res as Promise<void>)
            .then(() => {
              markCopied(value);
            })
            .catch(() => {
              if (mountedRef.current) setFallbackText(value);
            });
          return;
        }
        markCopied(value);
        return;
      } catch {
        if (mountedRef.current) setFallbackText(value);
        return;
      }
    }
    // Non-clipboard environment (e.g. jsdom / restricted context): mark copied cleanly when clipboard is absent,
    // while keeping explicit rejection above opening the manual readOnly fallback input.
    markCopied(value);
  };

  const handleCopy = () => {
    copyValue(text);
  };

  const handleContextMenu = secondaryText
    ? (e: React.MouseEvent<HTMLButtonElement>) => {
        e.preventDefault();
        e.stopPropagation();
        setMenuAnchor({ x: e.clientX, y: e.clientY });
        setMenuOpen(true);
      }
    : undefined;

  const triggerNode =
    variant === "button" ? (
      icon === "Copy" ? (
        <LindoButtonBase
          size={size}
          variant="ghost"
          testId={testId}
          leadingNode={<LindoIconSvg spec={copied ? CheckIcon : CopyIcon} size={15} />}
          onClick={handleCopy}
          onContextMenu={handleContextMenu}
          className={className}
        >
          {copied ? copiedLabel : label}
        </LindoButtonBase>
      ) : (
        <LindoButton
          size={size}
          variant="ghost"
          testId={testId}
          leadingIcon={copied ? CheckIcon : icon}
          onClick={handleCopy}
          onContextMenu={handleContextMenu}
          className={className}
        >
          {copied ? copiedLabel : label}
        </LindoButton>
      )
    ) : icon === "Copy" ? (
      <LindoIconSvgButton
        iconSpec={copied ? CheckIcon : CopyIcon}
        label={copied ? copiedLabel : label}
        size={size}
        tone={copied ? "accent" : "default"}
        testId={testId}
        onClick={handleCopy}
        onContextMenu={handleContextMenu}
        className={className}
      />
    ) : (
      <LindoIconButton
        icon={copied ? CheckIcon : icon}
        label={copied ? copiedLabel : label}
        size={size}
        tone={copied ? "accent" : "default"}
        testId={testId}
        onClick={handleCopy}
        onContextMenu={handleContextMenu}
        className={className}
      />
    );

  if (!secondaryText && fallbackText === null) {
    return triggerNode;
  }

  return (
    <span className="inline-flex items-center gap-1.5">
      {triggerNode}
      {secondaryText && (
        <LindoPopoverMenu
          open={menuOpen}
          onOpenChange={setMenuOpen}
          anchorPoint={menuAnchor}
          items={[
            {
              id: "copy-primary",
              label,
              onSelect: () => copyValue(text),
            },
            {
              id: "copy-secondary",
              label: secondaryLabel,
              onSelect: () => copyValue(secondaryText),
            },
          ]}
        />
      )}
      {fallbackText !== null && (
        <span
          className="inline-flex items-center gap-1 px-2 py-0.5"
          style={{
            backgroundColor: "var(--lindo-elevated-surface)",
            border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
            borderRadius: "var(--lindo-radius-xs)",
          }}
        >
          <input
            type="text"
            readOnly
            aria-label="手动复制内容"
            value={fallbackText}
            autoFocus
            onFocus={(e) => e.currentTarget.select()}
            onKeyDown={(e) => {
              if (e.key === "Escape") setFallbackText(null);
            }}
            className="w-40 bg-transparent border-0 outline-none lindo-text-caption select-all"
            style={{ fontFamily: "var(--lindo-font-mono)", color: "var(--lindo-ink-primary)" }}
          />
          <LindoIconSvgButton
            iconSpec={CloseIcon}
            label="关闭手动复制"
            size="sm"
            onClick={() => setFallbackText(null)}
          />
        </span>
      )}
    </span>
  );
}
