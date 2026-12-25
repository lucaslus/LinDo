import React, { useEffect, useState } from "react";
import { LindoCheckbox } from "../forms/LindoToggle";
import { LindoBrandMark, type LindoBrandVariant } from "../foundations/LindoBrandMark";
import {
  getRegisteredLindoIcon,
  parseLindoPageLoaderStyle,
  type LindoPageLoaderStyle,
  type LindoPageLoaderVariant,
  type LindoResolvedPageLoaderStyle,
} from "../foundations/LindoExtensibility";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoCustomIcons, useLindoTheme } from "../foundations/LindoThemeProvider";
import { LindoButtonBase } from "../primitives/LindoButtonCore";
import { LindoCopyAction } from "../primitives/LindoCommunityPrimitives";
import { LindoSpinner } from "../primitives/LindoFeedbackPrimitives";
import { AlertTriangleIcon, ExternalLinkIcon, GlobeIcon, RefreshIcon, ShieldCheckIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";
import { LindoModalShell } from "./LindoModalShell";
import { LindoStatusBanner } from "./LindoStatusFeedback";

/* =========================================================================
 * 1. LindoLoadStateFooter (`LD-LOAD-FOOTER` — 13x Compose LinearPulseLoadingFooter)
 * ========================================================================= */
export type LindoLoadFooterState = "idle" | "loading" | "end" | "error";

export interface LindoLoadStateFooterProps {
  state: LindoLoadFooterState;
  loadingLabel?: string;
  endLabel?: string;
  errorLabel?: string;
  retryLabel?: string;
  animated?: boolean;
  onRetry?: () => void;
  className?: string;
}

/** Calm linear pagination footer — zero bouncing mascot. */
export function LindoLoadStateFooter({
  state,
  loadingLabel = "正在加载更多…",
  endLabel = "已展示全部内容",
  errorLabel = "加载失败",
  retryLabel = "重试",
  animated,
  onRetry,
  className,
}: LindoLoadStateFooterProps): React.ReactElement | null {
  if (state === "idle") return null;

  return (
    <div
      role="status"
      aria-live="polite"
      className={cn("flex items-center justify-center gap-2 px-4 py-4 w-full", className)}
    >
      {state === "loading" && (
        <>
          <LindoSpinner size={14} animated={animated} />
          <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
            {loadingLabel}
          </span>
        </>
      )}
      {state === "end" && (
        <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
          — {endLabel} —
        </span>
      )}
      {state === "error" && (
        <>
          <span className="lindo-text-caption" style={{ color: "var(--lindo-danger)" }}>
            {errorLabel}
          </span>
          {onRetry && (
            <LindoButtonBase size="sm" variant="tonal" onClick={onRetry}>
              {retryLabel}
            </LindoButtonBase>
          )}
        </>
      )}
    </div>
  );
}

/* =========================================================================
 * 2. LindoLoadFailure (`LD-LOAD-FAILURE` — 21x Compose LinDoLoadFailure)
 * ========================================================================= */
export type LindoLoadFailureVariant = "panel" | "inline";

export interface LindoLoadFailureProps {
  title?: string;
  description?: React.ReactNode;
  variant?: LindoLoadFailureVariant;
  retryLabel?: string;
  onRetry?: () => void;
  secondaryActionLabel?: string;
  onSecondaryAction?: () => void;
  secondaryAction?: React.ReactNode;
  compact?: boolean;
  testId?: string;
  className?: string;
}

export function LindoLoadFailure({
  title = "暂时无法加载内容",
  description,
  variant = "panel",
  retryLabel = "重新加载",
  onRetry,
  secondaryActionLabel,
  onSecondaryAction,
  secondaryAction,
  compact = false,
  testId,
  className,
}: LindoLoadFailureProps): React.ReactElement {
  const renderedSecondary =
    secondaryAction ??
    (secondaryActionLabel && onSecondaryAction ? (
      <LindoButtonBase size="sm" variant="tonal" onClick={onSecondaryAction}>
        {secondaryActionLabel}
      </LindoButtonBase>
    ) : null);

  if (variant === "inline") {
    return (
      <div
        role="alert"
        data-testid={testId}
        data-lindo-load-failure-variant="inline"
        className={cn("flex flex-wrap items-center justify-between gap-2.5 px-3 py-2 w-full", className)}
        style={{
          backgroundColor: "var(--lindo-subtle-surface)",
          border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
          borderRadius: "var(--lindo-radius-sm)",
        }}
      >
        <div className="flex items-center gap-2 min-w-0 flex-1">
          <LindoIconSvg
            spec={AlertTriangleIcon}
            size={16}
            className="shrink-0"
            style={{ color: "var(--lindo-ink-tertiary)" }}
          />
          <div className="flex flex-col min-w-0">
            <span className="lindo-text-sub font-medium truncate" style={{ color: "var(--lindo-ink-primary)" }}>
              {title}
            </span>
            {description && (
              <span className="lindo-text-caption truncate" style={{ color: "var(--lindo-ink-tertiary)" }}>
                {description}
              </span>
            )}
          </div>
        </div>
        {(onRetry || renderedSecondary) && (
          <div className="flex items-center gap-1.5 shrink-0">
            {renderedSecondary}
            {onRetry && (
              <LindoButtonBase
                size="sm"
                variant="tonal"
                leadingNode={<LindoIconSvg spec={RefreshIcon} size={14} />}
                onClick={onRetry}
              >
                {retryLabel}
              </LindoButtonBase>
            )}
          </div>
        )}
      </div>
    );
  }

  return (
    <div
      role="alert"
      data-testid={testId}
      data-lindo-load-failure-variant="panel"
      className={cn(
        "flex flex-col items-center justify-center text-center gap-2 px-6",
        compact ? "py-6" : "py-12",
        className
      )}
    >
      <LindoIconSvg
        spec={AlertTriangleIcon}
        size={compact ? 20 : 24}
        style={{ color: "var(--lindo-ink-tertiary)" }}
      />
      <p className="m-0 lindo-text-sub font-medium" style={{ color: "var(--lindo-ink-primary)" }}>
        {title}
      </p>
      {description && (
        <p className="m-0 lindo-text-caption max-w-[340px]" style={{ color: "var(--lindo-ink-tertiary)" }}>
          {description}
        </p>
      )}
      {(onRetry || renderedSecondary) && (
        <div className="mt-1.5 flex flex-wrap items-center justify-center gap-2">
          {onRetry && (
            <LindoButtonBase
              size="sm"
              variant="primary"
              leadingNode={<LindoIconSvg spec={RefreshIcon} size={15} />}
              onClick={onRetry}
            >
              {retryLabel}
            </LindoButtonBase>
          )}
          {renderedSecondary}
        </div>
      )}
    </div>
  );
}

/* =========================================================================
 * 3. LindoExternalLinkDialog (`LD-EXTERNAL-LINK` — Desktop/Mobile/Harmony)
 * ========================================================================= */
export type LindoExternalLinkTier = "safe" | "external" | "risky";

export interface LindoExternalLinkDialogProps {
  open: boolean;
  url: string;
  hostname?: string;
  /** Canonical 3-tier safety level (`"normal"` kept as deprecated alias for `"external"`). */
  tier?: LindoExternalLinkTier | "normal";
  /** @deprecated Prefer `tier="risky"`. Retained for backwards compatibility. */
  risky?: boolean;
  riskReason?: string;
  allowRememberHost?: boolean;
  onConfirm: (rememberHost: boolean) => void;
  onCancel: () => void;
  testId?: string;
}

function safeParseHostname(url: string): string {
  try {
    return new URL(url).hostname || "外部站点";
  } catch {
    return "外部站点";
  }
}

/** External URL 3-tier safety gate built on canonical `LindoModalShell`. */
export function LindoExternalLinkDialog({
  open,
  url,
  hostname,
  tier,
  risky = false,
  riskReason,
  allowRememberHost = true,
  onConfirm,
  onCancel,
  testId,
}: LindoExternalLinkDialogProps): React.ReactElement | null {
  const [rememberHost, setRememberHost] = useState(false);

  useEffect(() => {
    if (open) setRememberHost(false);
  }, [open, url]);

  const resolvedTier: LindoExternalLinkTier = tier
    ? tier === "normal"
      ? "external"
      : tier
    : risky
      ? "risky"
      : "external";
  const isRisky = resolvedTier === "risky";
  const isSafe = resolvedTier === "safe";
  const resolvedHost = hostname?.trim() || safeParseHostname(url);

  const modalTitle = isRisky
    ? "注意外部链接风险"
    : isSafe
      ? "外部链接确认"
      : "即将离开 LINUX DO";
  const modalIcon = isRisky ? AlertTriangleIcon : isSafe ? ShieldCheckIcon : GlobeIcon;
  const modalIconColor = isRisky
    ? "var(--lindo-danger)"
    : isSafe
      ? "var(--lindo-success)"
      : "var(--lindo-accent)";
  const confirmLabel = isSafe ? "前往链接" : "继续访问";

  return (
    <LindoModalShell
      open={open}
      onClose={onCancel}
      size="compact"
      icon={modalIcon}
      iconColor={modalIconColor}
      title={modalTitle}
      subtitle={`目标域名：${resolvedHost}`}
      testId={testId}
      footer={
        <>
          <LindoButtonBase variant="tonal" onClick={onCancel}>
            取消
          </LindoButtonBase>
          <LindoButtonBase
            variant={isRisky ? "danger" : "primary"}
            trailingNode={<LindoIconSvg spec={ExternalLinkIcon} size={15} />}
            onClick={() => onConfirm(isRisky ? false : rememberHost)}
          >
            {confirmLabel}
          </LindoButtonBase>
        </>
      }
    >
      <div className="flex flex-col gap-3" data-lindo-link-tier={resolvedTier}>
        {isRisky && (
          <LindoStatusBanner
            kind="warning"
            title={riskReason || "该链接存在潜在安全风险，请谨慎访问"}
          />
        )}

        <div
          className="flex items-start justify-between gap-2 px-3 py-2.5"
          style={{
            backgroundColor: "var(--lindo-subtle-surface)",
            border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
            borderRadius: "var(--lindo-radius-sm)",
          }}
        >
          <div
            className="flex-1 min-w-0 max-h-[76px] overflow-y-auto lindo-scroll break-all text-[12px] leading-relaxed select-text"
            style={{
              fontFamily: "var(--lindo-font-mono)",
              color: "var(--lindo-ink-secondary)",
            }}
          >
            {url}
          </div>
          <LindoCopyAction text={url} label="复制链接" />
        </div>

        {allowRememberHost && !isRisky && (
          <LindoCheckbox
            checked={rememberHost}
            onChange={setRememberHost}
            label={`信任 ${resolvedHost}，以后不再提示`}
          />
        )}
      </div>
    </LindoModalShell>
  );
}

/* =========================================================================
 * 4. LindoPageLoader (`LD-PAGE-LOADER` — Theme & Brand-Linked Page Loader)
 * ========================================================================= */
export interface LindoPageLoaderProps {
  /** Primary status text displayed below the loader indicator. */
  label?: string;
  /** Optional muted secondary explanation (e.g. "正在建立安全连接"). */
  description?: string;
  /** `"auto"` (default) follows host `renderPageIndicator` -> `ThemePack.extensions.loadingVariant` -> `components.loading.pageLoaderVariant` -> `"brand"`. */
  variant?: LindoPageLoaderVariant;
  /** Theme-linked orbital atmosphere style (`"auto"` resolves `ThemePack.extensions.loadingStyle` -> `components.loading.pageLoaderStyle` -> `"amber-comet"`). */
  loadingStyle?: LindoPageLoaderStyle;
  /** Optional Brand v4 emblem variant override when in `"brand"` mode. */
  brandVariant?: LindoBrandVariant;
  /** Toggle loader motion (`undefined` inherits `components.loading.animated ?? true`; always disabled when `reduceMotion` is true). */
  animated?: boolean;
  /** Compact vertical padding for embedded sections or side panes. */
  compact?: boolean;
  /** Per-instance custom indicator node overriding default brand/spinner artwork. */
  indicator?: React.ReactNode;
  testId?: string;
  className?: string;
}

/**
 * Theme- & Brand-linked full-page / section loading state (`LD-PAGE-LOADER`):
 * - Inline buttons & footers keep restrained linear `LindoSpinner` (Redline #6).
 * - Page/section loading pairs App Icon / Brand v4 emblem with ThemePack orbital atmospheres
 *   (`amber-comet` / `ink-pulse` / `hairline-orbit` / `ember-snow` / `lantern-glow`) via
 *   `ThemePack.extensions["loadingStyle" | "loadingVariant" | "loadingIcon"]`,
 *   plus host-level `components.loading.renderPageIndicator` or local `indicator` override.
 */
export function LindoPageLoader({
  label = "正在加载…",
  description,
  variant = "auto",
  loadingStyle = "auto",
  brandVariant,
  animated,
  compact = false,
  indicator,
  testId,
  className,
}: LindoPageLoaderProps): React.ReactElement {
  const { reduceMotion, components, themePack, extensions } = useLindoTheme();
  const customIcons = useLindoCustomIcons();
  const shouldAnimate = (animated ?? components.loading?.animated ?? true) && !reduceMotion;

  const packVariant =
    extensions.loadingVariant === "spinner" || extensions.loadingVariant === "brand"
      ? extensions.loadingVariant
      : undefined;
  const resolvedVariant: "brand" | "spinner" =
    variant !== "auto"
      ? variant
      : (packVariant ?? components.loading?.pageLoaderVariant ?? "brand");
  const resolvedStyle: LindoResolvedPageLoaderStyle =
    loadingStyle !== "auto"
      ? loadingStyle
      : (parseLindoPageLoaderStyle(extensions.loadingStyle) ??
        components.loading?.pageLoaderStyle ??
        "amber-comet");
  const resolvedBrandVariant: LindoBrandVariant =
    brandVariant ?? components.loading?.brandVariant ?? "auto";

  const packIconName = extensions.loadingIcon?.trim();
  const packIconSpec = packIconName
    ? (customIcons[packIconName] ?? getRegisteredLindoIcon(packIconName))
    : undefined;

  const globalCustomNode =
    indicator === undefined && variant === "auto" && components.loading?.renderPageIndicator
      ? components.loading.renderPageIndicator({
          animated: shouldAnimate,
          compact,
          themePackId: themePack?.id ?? null,
          loadingStyle: resolvedStyle,
          extensions,
        })
      : null;

  const markSize = compact ? 30 : 38;
  const ringSize = markSize + 20;
  const modeTag =
    indicator !== undefined
      ? "custom"
      : globalCustomNode !== null
        ? "theme-custom"
        : resolvedVariant;
  const isHairline = resolvedStyle === "hairline-orbit";

  return (
    <div
      role="status"
      aria-live="polite"
      aria-label={label}
      data-testid={testId}
      data-lindo-loader-variant={modeTag}
      data-lindo-loader-style={resolvedStyle}
      data-lindo-animated={shouldAnimate ? "true" : "false"}
      className={cn(
        "flex flex-col items-center justify-center text-center gap-2.5 px-6 w-full",
        compact ? "py-6" : "py-12",
        className
      )}
    >
      {indicator !== undefined ? (
        indicator
      ) : globalCustomNode !== null ? (
        globalCustomNode
      ) : resolvedVariant === "spinner" ? (
        <LindoSpinner size={compact ? 20 : 24} animated={shouldAnimate} label={label} />
      ) : (
        <span
          className="relative inline-flex items-center justify-center shrink-0"
          style={{ width: `${ringSize}px`, height: `${ringSize}px` }}
          aria-hidden="true"
        >
          <svg
            width={ringSize}
            height={ringSize}
            viewBox="0 0 60 60"
            fill="none"
            className="absolute inset-0"
            style={{ color: "var(--lindo-accent)" }}
          >
            <circle
              cx="30"
              cy="30"
              r="26"
              stroke="var(--lindo-hairline)"
              strokeWidth={isHairline ? "1.3" : "1.7"}
            />
            {resolvedStyle === "ink-pulse" && (
              <circle
                cx="30"
                cy="30"
                r="21.5"
                stroke="currentColor"
                strokeWidth="1.1"
                strokeDasharray="3 5"
                opacity="0.65"
                className={cn(shouldAnimate && "lindo-ink-ring")}
              />
            )}
            <g className={cn(shouldAnimate && (isHairline ? "lindo-spin" : "lindo-comet-rot"))}>
              <circle
                cx="30"
                cy="30"
                r="26"
                stroke="currentColor"
                strokeWidth={isHairline ? "1.5" : "2.1"}
                strokeLinecap="round"
                strokeDasharray={isHairline ? "38 140" : "46 140"}
                className={cn(shouldAnimate && !isHairline && "lindo-comet-arc")}
              />
            </g>
            {resolvedStyle === "ember-snow" && (
              <g className={cn(shouldAnimate && "lindo-orbit-reverse")}>
                <circle cx="30" cy="4" r="2.0" fill="var(--lindo-ink-primary)" opacity="0.88" />
                <circle cx="52.5" cy="43" r="1.6" fill="currentColor" opacity="0.9" />
                <circle cx="8" cy="41" r="1.3" fill="var(--lindo-ink-secondary)" opacity="0.72" />
              </g>
            )}
            {resolvedStyle === "lantern-glow" && (
              <g className={cn(shouldAnimate && "lindo-orbit-slow")}>
                <circle cx="30" cy="4" r="2.3" fill="var(--lindo-like-fg)" />
                <circle cx="30" cy="56" r="1.9" fill="currentColor" />
              </g>
            )}
          </svg>
          <span className={cn("inline-flex items-center justify-center", shouldAnimate && "lindo-brand-pulse")}>
            {packIconSpec ? (
              <LindoIconSvg
                spec={packIconSpec}
                size={Math.round(markSize * 0.62)}
                style={{ color: "var(--lindo-accent)" }}
              />
            ) : (
              <LindoBrandMark size={markSize} variant={resolvedBrandVariant} />
            )}
          </span>
        </span>
      )}

      {label && (
        <p className="m-0 lindo-text-sub font-medium inline-flex items-center gap-1.5" style={{ color: "var(--lindo-ink-secondary)" }}>
          <span>{label}</span>
          {shouldAnimate && (
            <span className="inline-flex items-center gap-[3px]" aria-hidden="true">
              <span className="w-[3.5px] h-[3.5px] rounded-full lindo-wave-dot" style={{ backgroundColor: "var(--lindo-accent)" }} />
              <span className="w-[3.5px] h-[3.5px] rounded-full lindo-wave-dot" style={{ backgroundColor: "var(--lindo-accent)", animationDelay: "160ms" }} />
              <span className="w-[3.5px] h-[3.5px] rounded-full lindo-wave-dot" style={{ backgroundColor: "var(--lindo-accent)", animationDelay: "320ms" }} />
            </span>
          )}
        </p>
      )}
      {description && (
        <p className="m-0 lindo-text-caption max-w-[320px]" style={{ color: "var(--lindo-ink-tertiary)" }}>
          {description}
        </p>
      )}
    </div>
  );
}
