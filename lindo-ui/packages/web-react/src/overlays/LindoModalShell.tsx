import React, { useEffect, useId, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { LindoDivider } from "../foundations/LindoDivider";
import { LindoIcon } from "../foundations/LindoIcon";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { LindoButtonBase, LindoIconSvgButton } from "../primitives/LindoButtonCore";
import type { LindoIconName, LindoIconSpec } from "../tokens/icons";
import { CloseIcon, MaximizeIcon, MinimizeIcon } from "../tokens/iconSpecs";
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
  /** Semantic color override for header `icon` (defaults to `var(--lindo-accent)`). */
  iconColor?: string;
  /** Optional header trailing actions placed before the close button (mirrors real Lindo `FeatureFrame.headerActions`). */
  headerActions?: React.ReactNode;
  size?: LindoModalSize;
  closeOnScrim?: boolean;
  closeOnEscape?: boolean;
  hideCloseButton?: boolean;
  /** Blocks scrim click, Escape, and close button while an async operation is in flight. */
  busy?: boolean;
  /** Optional inline unsaved-changes confirmation strip rendered at the top of modal body. */
  dirtyGuardBanner?: React.ReactNode;
  /** Enables a header maximize/restore toggle expanding width for long editors/previews. */
  expandable?: boolean;
  expanded?: boolean;
  onExpandedChange?: (next: boolean) => void;
  /** Opt-in native `<dialog>` top-layer hosting while preserving shared LIFO overlay behavior. */
  useNativeDialog?: boolean;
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
 * - Busy guard, dirtyGuardBanner, expandable width toggle, optional native `<dialog>`, and LIFO Escape stack
 */
export function LindoModalShell({
  open,
  onClose,
  title,
  subtitle,
  icon,
  iconColor = "var(--lindo-accent)",
  headerActions,
  size = "standard",
  closeOnScrim,
  closeOnEscape,
  hideCloseButton = false,
  busy = false,
  dirtyGuardBanner,
  expandable = false,
  expanded: controlledExpanded,
  onExpandedChange,
  useNativeDialog = false,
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
  const effectiveCloseOnScrim = (closeOnScrim ?? components.modal?.closeOnScrim ?? true) && !busy;
  const effectiveCloseOnEscape = (closeOnEscape ?? components.modal?.closeOnEscape ?? true) && !busy;
  const titleId = useId();
  const dialogRef = useRef<HTMLDivElement>(null);
  const nativeDialogRef = useRef<HTMLDialogElement>(null);
  const [innerExpanded, setInnerExpanded] = useState(false);

  const isExpanded = controlledExpanded ?? innerExpanded;
  const toggleExpanded = () => {
    const next = !isExpanded;
    if (controlledExpanded === undefined) setInnerExpanded(next);
    onExpandedChange?.(next);
  };

  useEffect(() => {
    if (!open || !useNativeDialog) return;
    const node = nativeDialogRef.current;
    if (!node) return;
    try {
      if (!node.open && typeof node.showModal === "function") {
        node.showModal();
      } else if (!node.open) {
        node.setAttribute("open", "");
      }
    } catch {
      node.setAttribute("open", "");
    }
    return () => {
      try {
        if (typeof node.close === "function" && node.open) {
          node.close();
        } else {
          node.removeAttribute("open");
        }
      } catch {
        node.removeAttribute("open");
      }
    };
  }, [open, useNativeDialog]);

  const safeClose = () => {
    if (!busy) onClose();
  };

  useOverlayBehavior({
    open,
    onClose: safeClose,
    containerRef: dialogRef,
    closeOnEscape: effectiveCloseOnEscape,
  });

  if (!open || typeof document === "undefined") return null;

  const hasHeader = Boolean(title || subtitle || headerActions || expandable || !hideCloseButton);
  const hasFooter = Boolean(footer || footerLeading);

  const dialogCard = (
    <div
      ref={dialogRef}
      tabIndex={-1}
      role={useNativeDialog ? undefined : "dialog"}
      aria-modal={useNativeDialog ? undefined : "true"}
      aria-busy={useNativeDialog ? undefined : busy || undefined}
      aria-labelledby={useNativeDialog ? undefined : title ? titleId : undefined}
      aria-label={useNativeDialog ? undefined : !title ? (ariaLabel ?? "对话框") : undefined}
      data-testid={useNativeDialog ? undefined : testId}
      data-lindo-modal-expanded={isExpanded ? "true" : "false"}
      className={cn("flex flex-col w-full overflow-hidden outline-none", className)}
      style={{
        maxWidth: isExpanded ? "min(960px, 94vw)" : `${WIDTH_BY_SIZE[size]}px`,
        maxHeight: isExpanded ? "92vh" : "min(640px, 84vh)",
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
                  <LindoIcon name={icon} size={16} style={{ color: iconColor }} />
                ) : (
                  <LindoIconSvg spec={icon} size={16} style={{ color: iconColor }} />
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
              {expandable && (
                <LindoIconSvgButton
                  iconSpec={isExpanded ? MinimizeIcon : MaximizeIcon}
                  label={isExpanded ? "还原窗口宽度" : "展开窗口宽度"}
                  size="sm"
                  onClick={toggleExpanded}
                />
              )}
              {!hideCloseButton && (
                <LindoIconSvgButton
                  iconSpec={CloseIcon}
                  label="关闭弹窗"
                  size="sm"
                  disabled={busy}
                  onClick={safeClose}
                />
              )}
            </div>
          </header>
          {showHeaderDivider && <LindoDivider soft />}
        </>
      )}

      {dirtyGuardBanner && (
        <div
          className="px-4 py-2 shrink-0"
          style={{
            borderBottom: "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)",
            backgroundColor: "var(--lindo-subtle-surface)",
          }}
        >
          {dirtyGuardBanner}
        </div>
      )}

      <div className={cn("flex-1 min-h-0 overflow-y-auto lindo-scroll", padding === "default" && "px-4 py-3")}>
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
  );

  if (useNativeDialog) {
    return createPortal(
      <dialog
        ref={nativeDialogRef}
        aria-modal="true"
        aria-busy={busy || undefined}
        aria-labelledby={title ? titleId : undefined}
        aria-label={!title ? (ariaLabel ?? "对话框") : undefined}
        data-testid={testId}
        data-lindo-modal-expanded={isExpanded ? "true" : "false"}
        onCancel={(e) => {
          e.preventDefault();
          if (effectiveCloseOnEscape) safeClose();
        }}
        onMouseDown={(e) => {
          if (effectiveCloseOnScrim && e.target === e.currentTarget) {
            safeClose();
          }
        }}
        className="fixed inset-0 m-0 flex items-center justify-center p-4 w-screen h-screen max-w-none max-h-none border-0 bg-transparent"
        style={{
          zIndex: "var(--lindo-z-modal)",
          backgroundColor: "var(--lindo-scrim-modal)",
        }}
      >
        {dialogCard}
      </dialog>,
      document.body
    );
  }

  return createPortal(
    <div
      className="fixed inset-0 flex items-center justify-center p-4"
      style={{
        zIndex: "var(--lindo-z-modal)",
        backgroundColor: "var(--lindo-scrim-modal)",
      }}
      onMouseDown={(e) => {
        if (effectiveCloseOnScrim && e.target === e.currentTarget) {
          safeClose();
        }
      }}
    >
      {dialogCard}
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
  /** Optional header trailing slot placed before the close button. */
  titleAction?: React.ReactNode;
  /** Optional inline danger error text displayed inside the dialog body. */
  errorText?: string;
  /** Optional extra control (e.g. a "不再提示" LindoCheckbox matching real `.lindo-settings-check`). */
  extraContent?: React.ReactNode;
  confirmLabel?: string;
  cancelLabel?: string;
  /** Optional third middle action (e.g. "放弃更改" alongside "取消" and "保存"). */
  alternateLabel?: string;
  onAlternate?: () => void;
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
  titleAction,
  errorText,
  extraContent,
  confirmLabel = "确认",
  cancelLabel = "取消",
  alternateLabel,
  onAlternate,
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
      headerActions={titleAction}
      busy={loading}
      size="compact"
      testId={testId}
      footer={
        <>
          {!hideCancel && (
            <LindoButtonBase variant="tonal" onClick={onClose} disabled={loading}>
              {cancelLabel}
            </LindoButtonBase>
          )}
          {alternateLabel && onAlternate && (
            <LindoButtonBase variant="ghost" onClick={onAlternate} disabled={loading}>
              {alternateLabel}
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
        {errorText && (
          <div
            role="alert"
            className="px-3 py-2 lindo-text-caption"
            style={{
              backgroundColor: "var(--lindo-danger-bg)",
              border: "var(--lindo-hairline-width) solid var(--lindo-danger-border)",
              borderRadius: "var(--lindo-radius-xs)",
              color: "var(--lindo-danger)",
            }}
          >
            {errorText}
          </div>
        )}
      </div>
    </LindoModalShell>
  );
}
