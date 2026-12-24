import React from "react";
import { createPortal } from "react-dom";
import { LindoIcon } from "../foundations/LindoIcon";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { LindoButtonBase, LindoIconSvgButton } from "../primitives/LindoButtonCore";
import { LindoSpinner } from "../primitives/LindoFeedbackPrimitives";
import type { LindoIconName, LindoIconSpec } from "../tokens/icons";
import {
  AlertTriangleIcon,
  CheckCircleIcon,
  ChevronRightIcon,
  CloseIcon,
  InfoCircleIcon,
  ShieldCheckIcon,
} from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export type LindoStatusKind = "info" | "verify" | "warning" | "error" | "success";
export type LindoStatusVariant = "banner" | "inline";

export interface LindoStatusBannerProps {
  kind: LindoStatusKind;
  /** `"banner"` (subtle framed strip) or `"inline"` (pure surface bar mirroring real `VerificationInlineStatus.kt`). */
  variant?: LindoStatusVariant;
  title: string;
  description?: React.ReactNode;
  /** Pass `null` to omit icon, or provide a custom icon name or tree-shakeable icon spec. */
  icon?: LindoIconName | LindoIconSpec | null;
  /** Replaces icon with linear spinner during active verification/retry. */
  busy?: boolean;
  actionLabel?: string;
  onAction?: () => void;
  /** Custom trailing action slot (overrides `actionLabel` button when passed). */
  action?: React.ReactNode;
  onDismiss?: () => void;
  testId?: string;
  className?: string;
}

const ICON_SPEC_BY_KIND: Record<LindoStatusKind, LindoIconSpec> = {
  info: InfoCircleIcon,
  verify: ShieldCheckIcon,
  warning: AlertTriangleIcon,
  error: AlertTriangleIcon,
  success: CheckCircleIcon,
};

/**
 * Unified inline status banner.
 * HARD REDLINE #4: `kind="verify"` (site verification / Cloudflare / cooldown)
 * MUST ALWAYS render neutral `verifyBg` + fixed non-red `verifyTint` shield — NEVER red danger.
 */
export function LindoStatusBanner({
  kind,
  variant = "banner",
  title,
  description,
  icon,
  busy = false,
  actionLabel,
  onAction,
  action,
  onDismiss,
  testId,
  className,
}: LindoStatusBannerProps): React.ReactElement {
  const tone: { bg: string; border: string; fg: string; iconColor: string } =
    kind === "verify"
      ? {
          bg: "var(--lindo-verify-bg)",
          border: "var(--lindo-hairline)",
          fg: "var(--lindo-ink-primary)",
          iconColor: "var(--lindo-verify-tint)",
        }
      : kind === "error"
        ? {
            bg: "var(--lindo-danger-bg)",
            border: "var(--lindo-danger-border)",
            fg: "var(--lindo-danger)",
            iconColor: "var(--lindo-danger)",
          }
        : kind === "warning"
          ? {
              bg: "var(--lindo-warning-bg)",
              border: "var(--lindo-warning-border)",
              fg: "var(--lindo-warning)",
              iconColor: "var(--lindo-warning)",
            }
          : kind === "success"
            ? {
                bg: "var(--lindo-success-bg)",
                border: "var(--lindo-success-rail)",
                fg: "var(--lindo-success)",
                iconColor: "var(--lindo-success)",
              }
            : {
                bg: "var(--lindo-info-bg)",
                border: "var(--lindo-hairline)",
                fg: "var(--lindo-info)",
                iconColor: "var(--lindo-info)",
              };

  const resolvedIcon = icon === undefined ? ICON_SPEC_BY_KIND[kind] : icon;
  const hasDescription = description !== undefined && description !== null && description !== "";
  const isInline = variant === "inline";

  return (
    <div
      role={kind === "error" ? "alert" : "status"}
      data-testid={testId}
      data-lindo-status-kind={kind}
      data-lindo-status-variant={variant}
      className={cn(
        "flex gap-2.5 w-full",
        hasDescription ? "items-start" : "items-center",
        isInline ? "px-1 py-1.5" : "px-3 py-2.5",
        className
      )}
      style={
        isInline
          ? { minHeight: "36px" }
          : {
              backgroundColor: tone.bg,
              border: `var(--lindo-hairline-width) solid ${tone.border}`,
              borderRadius: "var(--lindo-radius-sm)",
            }
      }
    >
      {busy ? (
        <span className={cn("shrink-0 inline-flex", hasDescription && "mt-0.5")} style={{ color: tone.iconColor }}>
          <LindoSpinner size={14} />
        </span>
      ) : resolvedIcon ? (
        typeof resolvedIcon === "string" ? (
          <LindoIcon
            name={resolvedIcon}
            size={isInline ? 15 : 16}
            className={cn("shrink-0", hasDescription && "mt-0.5")}
            style={{ color: tone.iconColor }}
          />
        ) : (
          <LindoIconSvg
            spec={resolvedIcon}
            size={isInline ? 15 : 16}
            className={cn("shrink-0", hasDescription && "mt-0.5")}
            style={{ color: tone.iconColor }}
          />
        )
      ) : null}

      <div className={cn("flex-1 min-w-0 flex flex-col", hasDescription && "gap-0.5")}>
        <span
          className={cn(isInline ? "lindo-text-meta" : "lindo-text-sub font-medium")}
          style={{ color: isInline && kind === "verify" ? "var(--lindo-ink-secondary)" : tone.fg }}
        >
          {title}
        </span>
        {hasDescription && (
          <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-secondary)" }}>
            {description}
          </span>
        )}
      </div>

      {action ? (
        <div className="shrink-0">{action}</div>
      ) : actionLabel && onAction ? (
        isInline ? (
          <button
            type="button"
            onClick={onAction}
            className="inline-flex items-center gap-0.5 px-1.5 py-1 border-0 bg-transparent cursor-pointer lindo-text-meta font-medium lindo-focus-ring lindo-touch-target shrink-0"
            style={{
              minHeight: "32px",
              color: busy ? "var(--lindo-ink-secondary)" : tone.iconColor,
              borderRadius: "var(--lindo-radius-xs)",
            }}
          >
            <span>{actionLabel}</span>
            {!busy && <LindoIconSvg spec={ChevronRightIcon} size={13} />}
          </button>
        ) : (
          <LindoButtonBase
            size="sm"
            variant="tonal"
            onClick={onAction}
          >
            {actionLabel}
          </LindoButtonBase>
        )
      ) : null}
      {onDismiss && <LindoIconSvgButton iconSpec={CloseIcon} label="关闭提示" size="sm" onClick={onDismiss} />}
    </div>
  );
}

export interface LindoEmptyStateProps {
  title: string;
  description?: React.ReactNode;
  icon?: LindoIconName | LindoIconSpec;
  illustration?: React.ReactNode;
  action?: React.ReactNode;
  secondaryAction?: React.ReactNode;
  compact?: boolean;
  className?: string;
}

export function LindoEmptyState({
  title,
  description,
  icon,
  illustration,
  action,
  secondaryAction,
  compact = false,
  className,
}: LindoEmptyStateProps): React.ReactElement {
  return (
    <div
      className={cn(
        "flex flex-col items-center justify-center text-center gap-2 px-6",
        compact ? "py-6" : "py-10",
        className
      )}
    >
      {illustration ? (
        <div className="mb-1">{illustration}</div>
      ) : icon ? (
        typeof icon === "string" ? (
          <LindoIcon name={icon} size={compact ? 20 : 22} style={{ color: "var(--lindo-ink-tertiary)" }} />
        ) : (
          <LindoIconSvg spec={icon} size={compact ? 20 : 22} style={{ color: "var(--lindo-ink-tertiary)" }} />
        )
      ) : null}
      <p className="m-0 lindo-text-sub font-medium" style={{ color: "var(--lindo-ink-secondary)" }}>
        {title}
      </p>
      {description && (
        <p className="m-0 lindo-text-caption max-w-[320px]" style={{ color: "var(--lindo-ink-tertiary)" }}>
          {description}
        </p>
      )}
      {(action || secondaryAction) && (
        <div className="mt-1.5 flex flex-wrap items-center justify-center gap-2">
          {action}
          {secondaryAction}
        </div>
      )}
    </div>
  );
}

export interface LindoToastItem {
  readonly id: string;
  readonly message: string;
  readonly tone?: "neutral" | "success" | "danger";
}

export interface LindoToastHostProps {
  toasts: readonly LindoToastItem[];
  onDismiss?: (id: string) => void;
  testId?: string;
}

export function LindoToastHost({ toasts, onDismiss, testId }: LindoToastHostProps): React.ReactElement | null {
  if (toasts.length === 0 || typeof document === "undefined") return null;

  return createPortal(
    <div
      aria-live="polite"
      data-testid={testId}
      className="fixed bottom-5 left-1/2 -translate-x-1/2 flex flex-col items-center gap-2 pointer-events-none"
      style={{ zIndex: "var(--lindo-z-toast)" }}
    >
      {toasts.map((t) => (
        <div
          key={t.id}
          role="status"
          className="pointer-events-auto inline-flex items-center gap-2 px-3.5 py-2 whitespace-nowrap w-max lindo-text-meta font-medium"
          style={{
            borderRadius: "var(--lindo-radius-pill)",
            backgroundColor: "var(--lindo-elevated-surface)",
            color:
              t.tone === "danger"
                ? "var(--lindo-danger)"
                : t.tone === "success"
                  ? "var(--lindo-success)"
                  : "var(--lindo-ink-primary)",
            border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
            boxShadow: "var(--lindo-shadow-popover)",
          }}
        >
          {t.tone === "success" && <LindoIconSvg spec={CheckCircleIcon} size={14} />}
          {t.tone === "danger" && <LindoIconSvg spec={AlertTriangleIcon} size={14} />}
          <span>{t.message}</span>
          {onDismiss && (
            <button
              type="button"
              aria-label="关闭通知"
              onClick={() => onDismiss(t.id)}
              className="border-0 bg-transparent p-1 cursor-pointer inline-flex items-center justify-center text-inherit opacity-70 hover:opacity-100 lindo-focus-ring lindo-touch-target"
              style={{ minWidth: "28px", minHeight: "28px", borderRadius: "var(--lindo-radius-pill)" }}
            >
              <LindoIconSvg spec={CloseIcon} size={12} />
            </button>
          )}
        </div>
      ))}
    </div>,
    document.body
  );
}

export interface LindoBottomOverlaySlot {
  readonly id: string;
  readonly priority: number;
  readonly content: React.ReactNode;
}

export interface LindoBottomOverlayStackProps {
  slots: readonly LindoBottomOverlaySlot[];
  className?: string;
}

/** Single priority-sorted vertical bottom overlay queue so expired-session, verify, and new-topics bars never collide. */
export function LindoBottomOverlayStack({
  slots,
  className,
}: LindoBottomOverlayStackProps): React.ReactElement | null {
  if (slots.length === 0) return null;
  const ordered = [...slots].sort((a, b) => b.priority - a.priority);
  return (
    <div
      className={cn("flex flex-col items-center gap-2 pointer-events-none w-full px-4", className)}
      style={{ zIndex: "var(--lindo-z-floating)" }}
    >
      {ordered.map((slot) => (
        <div key={slot.id} className="pointer-events-auto max-w-full">
          {slot.content}
        </div>
      ))}
    </div>
  );
}
