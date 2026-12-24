import React, { useId, useRef } from "react";
import { createPortal } from "react-dom";
import { LindoDivider } from "../foundations/LindoDivider";
import { LindoIcon } from "../foundations/LindoIcon";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { LindoButtonBase, LindoIconSvgButton } from "../primitives/LindoButtonCore";
import type { LindoIconName, LindoIconSpec } from "../tokens/icons";
import { CloseIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";
import { useOverlayBehavior } from "./useOverlayBehavior";

export type LindoModalSize = "compact" | "standard" | "wide" | "search";

const WIDTH_BY_SIZE: Record<LindoModalSize, number> = {
  compact: 420,
  standard: 460,
  wide: 720,
  search: 640,
};

export interface LindoModalShellProps {
  open: boolean;
  onClose: () => void;
  title?: React.ReactNode;
  subtitle?: React.ReactNode;
  icon?: LindoIconName | LindoIconSpec;
  /** Optional header trailing actions placed before the close button (mirrors real Lindo `FeatureFrame.headerActions`). */
  headerActions?: React.ReactNode;
  size?: LindoModalSize;
  closeOnScrim?: boolean;
  closeOnEscape?: boolean;
  hideCloseButton?: boolean;
  showHeaderDivider?: boolean;
  showFooterDivider?: boolean;
  padding?: "default" | "none";
  /** Optional left-aligned status slot in footer (e.g. save feedback in real `CommunityPanel`). */
  footerLeading?: React.ReactNode;
  footer?: React.ReactNode;
  ariaLabel?: string;
  testId?: string;
  className?: string;
  children: React.ReactNode;
}

/**
 * The ONE canonical centered modal shell across Lindo Desktop/Web (mirrors `FeatureFrame` + `PostRevisionsModal`):
 * - Always portals to document.body
 * - Radius md(14px) / lightweight 6px, elevatedSurface, hairline border
 * - Elastic height (max-h: min(640px, 84vh)) so short modals never leave dead black voids
 * - Escape + scrim mousedown dismissal + full dialog ARIA semantics
 */
export function LindoModalShell({
  open,
  onClose,
  title,
  subtitle,
  icon,
  headerActions,
  size = "standard",
  closeOnScrim,
  closeOnEscape,
  hideCloseButton = false,
  showHeaderDivider = true,
  showFooterDivider = true,
  padding = "default",
  footerLeading,
  footer,
  ariaLabel,
  testId,
  className,
  children,
}: LindoModalShellProps): React.ReactElement | null {
  const { components } = useLindoTheme();
  const effectiveCloseOnScrim = closeOnScrim ?? components.modal?.closeOnScrim ?? true;
  const effectiveCloseOnEscape = closeOnEscape ?? components.modal?.closeOnEscape ?? true;
  const titleId = useId();
  const dialogRef = useRef<HTMLDivElement>(null);

  useOverlayBehavior({
    open,
    onClose,
    containerRef: dialogRef,
    closeOnEscape: effectiveCloseOnEscape,
  });

  if (!open || typeof document === "undefined") return null;

  const hasHeader = Boolean(title || subtitle || headerActions || !hideCloseButton);
  const hasFooter = Boolean(footer || footerLeading);

  return createPortal(
    <div
      className="fixed inset-0 flex items-center justify-center p-4"
      style={{
        zIndex: "var(--lindo-z-modal)",
        backgroundColor: "var(--lindo-scrim-modal)",
      }}
      onMouseDown={(e) => {
        if (effectiveCloseOnScrim && e.target === e.currentTarget) {
          onClose();
        }
      }}
    >
      <div
        ref={dialogRef}
        tabIndex={-1}
        role="dialog"
        aria-modal="true"
        aria-labelledby={title ? titleId : undefined}
        aria-label={!title ? (ariaLabel ?? "对话框") : undefined}
        data-testid={testId}
        className={cn("flex flex-col w-full overflow-hidden outline-none", className)}
        style={{
          maxWidth: `${WIDTH_BY_SIZE[size]}px`,
          maxHeight: "min(640px, 84vh)",
          backgroundColor: "var(--lindo-elevated-surface)",
          border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
          borderRadius: "var(--lindo-radius-md)",
          boxShadow: "var(--lindo-shadow-modal)",
          color: "var(--lindo-ink-primary)",
        }}
      >
        {hasHeader && (
          <>
            <header
              className="flex items-center justify-between gap-3 px-4 py-2.5 shrink-0"
              style={{ minHeight: "46px" }}
            >
              <div className="flex items-center gap-2 min-w-0 flex-1">
                {icon &&
                  (typeof icon === "string" ? (
                    <LindoIcon name={icon} size={16} style={{ color: "var(--lindo-accent)" }} />
                  ) : (
                    <LindoIconSvg spec={icon} size={16} style={{ color: "var(--lindo-accent)" }} />
                  ))}
                <div className="flex flex-col min-w-0">
                  {title && (
                    <h2 id={titleId} className="m-0 lindo-text-title truncate" style={{ color: "var(--lindo-ink-primary)" }}>
                      {title}
                    </h2>
                  )}
                  {subtitle && (
                    <p className="m-0 lindo-text-caption truncate" style={{ color: "var(--lindo-ink-tertiary)" }}>
                      {subtitle}
                    </p>
                  )}
                </div>
              </div>
              <div className="flex items-center gap-1 shrink-0">
                {headerActions}
                {!hideCloseButton && (
                  <LindoIconSvgButton iconSpec={CloseIcon} label="关闭弹窗" size="sm" onClick={onClose} />
                )}
              </div>
            </header>
            {showHeaderDivider && <LindoDivider soft />}
          </>
        )}

        <div className={cn("flex-1 min-h-0 overflow-y-auto", padding === "default" && "px-4 py-3")}>
          {children}
        </div>

        {hasFooter && (
          <>
            {showFooterDivider && <LindoDivider soft />}
            <footer className="flex flex-wrap items-center justify-between gap-2 px-4 py-2.5 shrink-0">
              <div className="flex items-center gap-2 min-w-0">{footerLeading}</div>
              <div className="flex flex-wrap items-center justify-end gap-2">{footer}</div>
            </footer>
          </>
        )}
      </div>
    </div>,
    document.body
  );
}

export interface LindoConfirmDialogProps {
  open: boolean;
  onClose: () => void;
  onConfirm: () => void;
  title: string;
  /** Optional body description; omit for ultra-concise confirmations. */
  description?: React.ReactNode;
  icon?: LindoIconName | LindoIconSpec;
  /** Optional extra control (e.g. a "不再提示" LindoCheckbox matching real `.lindo-settings-check`). */
  extraContent?: React.ReactNode;
  confirmLabel?: string;
  cancelLabel?: string;
  hideCancel?: boolean;
  destructive?: boolean;
  loading?: boolean;
  testId?: string;
}

export function LindoConfirmDialog({
  open,
  onClose,
  onConfirm,
  title,
  description,
  icon,
  extraContent,
  confirmLabel = "确认",
  cancelLabel = "取消",
  hideCancel = false,
  destructive = false,
  loading = false,
  testId,
}: LindoConfirmDialogProps): React.ReactElement | null {
  return (
    <LindoModalShell
      open={open}
      onClose={onClose}
      title={title}
      icon={icon}
      size="compact"
      testId={testId}
      footer={
        <>
          {!hideCancel && (
            <LindoButtonBase variant="tonal" onClick={onClose} disabled={loading}>
              {cancelLabel}
            </LindoButtonBase>
          )}
          <LindoButtonBase
            variant={destructive ? "dangerSolid" : "primary"}
            loading={loading}
            onClick={onConfirm}
          >
            {confirmLabel}
          </LindoButtonBase>
        </>
      }
    >
      <div className="flex flex-col gap-3">
        {description && (
          <div className="lindo-text-sub" style={{ color: "var(--lindo-ink-secondary)" }}>
            {description}
          </div>
        )}
        {extraContent}
      </div>
    </LindoModalShell>
  );
}
