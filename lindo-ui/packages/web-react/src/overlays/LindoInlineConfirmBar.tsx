import React from "react";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { LindoButtonBase } from "../primitives/LindoButtonCore";
import { AlertTriangleIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export interface LindoInlineConfirmBarProps {
  open?: boolean;
  message: string;
  description?: string;
  confirmLabel?: string;
  cancelLabel?: string;
  destructive?: boolean;
  busy?: boolean;
  onConfirm: () => void;
  onCancel: () => void;
  testId?: string;
  className?: string;
}

/**
 * Lightweight inline confirmation bar (`LD-INLINE-CONFIRM`):
 * - Prevents modal-over-modal stacking inside settings/diagnostic drawers
 * - Wraps gracefully at 1.28× max font scale; zero `LINDO_ICONS` import
 */
export function LindoInlineConfirmBar({
  open = true,
  message,
  description,
  confirmLabel = "确认",
  cancelLabel = "取消",
  destructive = true,
  busy = false,
  onConfirm,
  onCancel,
  testId,
  className,
}: LindoInlineConfirmBarProps): React.ReactElement | null {
  const { density } = useLindoTheme();

  if (!open) return null;

  const isLightweight = density === "lightweight";
  const radius = isLightweight ? "0px" : "var(--lindo-radius-sm)";

  return (
    <div
      role="alertdialog"
      aria-label={message}
      data-testid={testId}
      data-lindo-confirm-destructive={destructive ? "true" : "false"}
      className={cn(
        "flex flex-wrap items-center justify-between gap-3 px-3.5 py-2.5 w-full min-w-0",
        className
      )}
      style={{
        borderRadius: radius,
        backgroundColor: destructive ? "var(--lindo-danger-bg)" : "var(--lindo-subtle-surface)",
        border: destructive
          ? "var(--lindo-hairline-width) solid var(--lindo-danger-border)"
          : "var(--lindo-hairline-width) solid var(--lindo-hairline)",
      }}
    >
      <div className="flex items-start gap-2 min-w-0 flex-1 basis-[200px]">
        {destructive && (
          <LindoIconSvg
            spec={AlertTriangleIcon}
            size={15}
            className="shrink-0 mt-0.5"
            style={{ color: "var(--lindo-danger)" }}
          />
        )}
        <div className="flex flex-col gap-0.5 min-w-0">
          <span
            className="lindo-text-meta font-medium break-words"
            style={{ color: destructive ? "var(--lindo-danger)" : "var(--lindo-ink-primary)" }}
          >
            {message}
          </span>
          {description && (
            <span
              className="lindo-text-caption break-words"
              style={{ color: "var(--lindo-ink-secondary)" }}
            >
              {description}
            </span>
          )}
        </div>
      </div>

      <div className="flex items-center gap-1.5 shrink-0 ml-auto">
        <LindoButtonBase
          size="sm"
          variant="ghost"
          disabled={busy}
          onClick={onCancel}
        >
          {cancelLabel}
        </LindoButtonBase>
        <LindoButtonBase
          size="sm"
          variant={destructive ? "dangerSolid" : "primary"}
          loading={busy}
          onClick={onConfirm}
        >
          {confirmLabel}
        </LindoButtonBase>
      </div>
    </div>
  );
}
