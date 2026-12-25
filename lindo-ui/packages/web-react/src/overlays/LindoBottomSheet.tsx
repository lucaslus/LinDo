import React, { useId, useRef } from "react";
import { createPortal } from "react-dom";
import { LindoDivider } from "../foundations/LindoDivider";
import { LindoIconSvgButton } from "../primitives/LindoButtonCore";
import { CloseIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";
import { useOverlayBehavior } from "./useOverlayBehavior";

export interface LindoBottomSheetProps {
  open: boolean;
  onClose: () => void;
  title?: React.ReactNode;
  subtitle?: React.ReactNode;
  headerActions?: React.ReactNode;
  showHandle?: boolean;
  hideCloseButton?: boolean;
  closeOnEscape?: boolean;
  maxWidth?: number;
  footer?: React.ReactNode;
  ariaLabel?: string;
  testId?: string;
  className?: string;
  children: React.ReactNode;
}

/**
 * Adaptive-height bottom sheet:
 * - Top radius md(14px) / lightweight 0, crisp solid elevatedSurface (NO backdrop blur!)
 * - Optional subtle centered drag handle + content-adaptive height up to 85vh
 * - Topmost Escape isolation, focus trap/restoration, body scroll lock, and close button even when title is omitted
 */
export function LindoBottomSheet({
  open,
  onClose,
  title,
  subtitle,
  headerActions,
  showHandle = true,
  hideCloseButton = false,
  closeOnEscape = true,
  maxWidth = 560,
  footer,
  ariaLabel,
  testId,
  className,
  children,
}: LindoBottomSheetProps): React.ReactElement | null {
  const titleId = useId();
  const sheetRef = useRef<HTMLDivElement>(null);

  useOverlayBehavior({
    open,
    onClose,
    containerRef: sheetRef,
    closeOnEscape,
  });

  if (!open || typeof document === "undefined") return null;

  const hasHeaderMeta = Boolean(title || subtitle || headerActions);
  const hasHeader = hasHeaderMeta || !hideCloseButton;

  return createPortal(
    <div
      className="fixed inset-0 flex items-end justify-center"
      style={{
        zIndex: "var(--lindo-z-sheet)",
        backgroundColor: "var(--lindo-scrim-sheet)",
      }}
      onMouseDown={(e) => {
        if (e.target === e.currentTarget) onClose();
      }}
    >
      <div
        ref={sheetRef}
        tabIndex={-1}
        role="dialog"
        aria-modal="true"
        aria-labelledby={title ? titleId : undefined}
        aria-label={!title ? (ariaLabel ?? "底部抽屉") : undefined}
        data-testid={testId}
        className={cn("flex flex-col w-full overflow-hidden outline-none", className)}
        style={{
          maxWidth: `${maxWidth}px`,
          maxHeight: "85vh",
          backgroundColor: "var(--lindo-elevated-surface)",
          borderTop: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
          borderLeft: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
          borderRight: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
          borderTopLeftRadius: "var(--lindo-radius-md)",
          borderTopRightRadius: "var(--lindo-radius-md)",
          boxShadow: "var(--lindo-shadow-modal)",
          color: "var(--lindo-ink-primary)",
        }}
      >
        {showHandle && (
          <div className="flex justify-center pt-2 pb-1 shrink-0" aria-hidden="true">
            <span
              style={{
                width: "32px",
                height: "3.5px",
                borderRadius: "var(--lindo-radius-pill)",
                backgroundColor: "var(--lindo-hairline)",
              }}
            />
          </div>
        )}

        {hasHeader && (
          <>
            <header className="flex items-center justify-between gap-2 px-4 py-2 shrink-0">
              <div className="flex flex-col min-w-0">
                {title && (
                  <h2 id={titleId} className="m-0 lindo-text-title truncate">
                    {title}
                  </h2>
                )}
                {subtitle && (
                  <p className="m-0 lindo-text-caption truncate" style={{ color: "var(--lindo-ink-tertiary)" }}>
                    {subtitle}
                  </p>
                )}
              </div>
              <div className="flex items-center gap-1 shrink-0">
                {headerActions}
                {!hideCloseButton && (
                  <LindoIconSvgButton iconSpec={CloseIcon} label="关闭抽屉" size="sm" onClick={onClose} />
                )}
              </div>
            </header>
            {hasHeaderMeta && <LindoDivider soft />}
          </>
        )}

        <div className="flex-1 min-h-0 overflow-y-auto lindo-scroll">{children}</div>

        {footer && (
          <>
            <LindoDivider soft />
            <footer className="flex items-center justify-end gap-2 px-4 py-2.5 shrink-0">
              {footer}
            </footer>
          </>
        )}
      </div>
    </div>,
    document.body
  );
}
