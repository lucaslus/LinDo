import React from "react";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { LindoButtonBase, LindoIconSvgButton } from "../primitives/LindoButtonCore";
import { LindoSkeleton, LindoSpinner } from "../primitives/LindoFeedbackPrimitives";
import {
  AlertTriangleIcon,
  CloseIcon,
  FileTextIcon,
  PaperclipIcon,
  RefreshIcon,
} from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export type LindoAttachmentKind = "file" | "image";
export type LindoAttachmentState = "ready" | "loading" | "failed";

export interface LindoFileAttachmentCardProps {
  kind?: LindoAttachmentKind;
  fileName: string;
  fileSizeLabel?: string;
  thumbnailUrl?: string;
  state?: LindoAttachmentState;
  errorText?: string;
  onClick?: () => void;
  /** Shown when `state === "failed"`. */
  onRetry?: () => void;
  /** Strict sibling remove button (never nested inside clickable body). */
  onRemove?: () => void;
  testId?: string;
  className?: string;
}

/**
 * File capsule & image thumbnail attachment card (`LD-ATTACHMENT-CARD`):
 * - Supports `"file"` capsule and `"image"` thumbnail card with loading/failed retry states
 * - Strict sibling open/retry/remove buttons (ZERO nested `<button>`, ZERO `<div>`-in-`<button>`)
 * - Zero `LINDO_ICONS` import (100% tree-shakeable)
 */
export function LindoFileAttachmentCard({
  kind = "file",
  fileName,
  fileSizeLabel,
  thumbnailUrl,
  state = "ready",
  errorText,
  onClick,
  onRetry,
  onRemove,
  testId,
  className,
}: LindoFileAttachmentCardProps): React.ReactElement {
  const { density } = useLindoTheme();
  const isLightweight = density === "lightweight";
  const radius = isLightweight ? "0px" : "var(--lindo-radius-sm)";
  const itemRadius = isLightweight ? "0px" : "var(--lindo-radius-xs)";
  const isFailed = state === "failed";
  const isLoading = state === "loading";

  if (kind === "image") {
    return (
      <div
        data-testid={testId}
        data-lindo-attachment-kind="image"
        data-lindo-attachment-state={state}
        className={cn("relative flex flex-col w-[160px] shrink-0 overflow-hidden", className)}
        style={{
          borderRadius: radius,
          backgroundColor: "var(--lindo-card-surface)",
          border: isFailed
            ? "var(--lindo-hairline-width) solid var(--lindo-danger-border)"
            : "var(--lindo-hairline-width) solid var(--lindo-hairline)",
        }}
      >
        <div
          className="relative flex items-center justify-center w-full h-[104px] overflow-hidden"
          style={{
            backgroundColor: isFailed ? "var(--lindo-danger-bg)" : "var(--lindo-subtle-surface)",
          }}
        >
          {isLoading ? (
            <div role="status" aria-label={`正在加载 ${fileName}`} className="relative flex items-center justify-center w-full h-full">
              <LindoSkeleton width="100%" height="100%" rounded="none" />
              <span className="absolute inset-0 flex items-center justify-center">
                <LindoSpinner size={18} label={`正在加载 ${fileName}`} />
              </span>
            </div>
          ) : isFailed ? (
            <div role="alert" className="flex flex-col items-center justify-center gap-1.5 px-2 text-center">
              <span
                className="inline-flex items-center gap-1 lindo-text-caption"
                style={{ color: "var(--lindo-danger)" }}
              >
                <LindoIconSvg spec={AlertTriangleIcon} size={14} />
                <span className="truncate max-w-[120px]">{errorText ?? "加载失败"}</span>
              </span>
              {onRetry && (
                <LindoButtonBase
                  size="sm"
                  variant="tonal"
                  leadingNode={<LindoIconSvg spec={RefreshIcon} size={12} />}
                  onClick={onRetry}
                >
                  重试
                </LindoButtonBase>
              )}
            </div>
          ) : onClick ? (
            <button
              type="button"
              aria-label={`预览 ${fileName}`}
              onClick={onClick}
              className="flex items-center justify-center w-full h-full p-0 border-0 bg-transparent cursor-pointer lindo-focus-ring lindo-touch-target"
            >
              {thumbnailUrl ? (
                <img
                  src={thumbnailUrl}
                  alt={fileName}
                  className="w-full h-full object-cover block"
                />
              ) : (
                <LindoIconSvg
                  spec={PaperclipIcon}
                  size={22}
                  style={{ color: "var(--lindo-ink-tertiary)" }}
                />
              )}
            </button>
          ) : thumbnailUrl ? (
            <img
              src={thumbnailUrl}
              alt={fileName}
              className="w-full h-full object-cover block"
            />
          ) : (
            <LindoIconSvg
              spec={PaperclipIcon}
              size={22}
              style={{ color: "var(--lindo-ink-tertiary)" }}
            />
          )}

          {onRemove && (
            <button
              type="button"
              aria-label={`移除 ${fileName}`}
              title={`移除 ${fileName}`}
              onClick={onRemove}
              className="absolute top-1 right-1 inline-flex items-center justify-center w-7 h-7 lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer"
              style={{
                borderRadius: isLightweight ? "0px" : "var(--lindo-radius-pill)",
                backgroundColor: "var(--lindo-elevated-surface)",
                color: "var(--lindo-ink-secondary)",
                border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
              }}
            >
              <LindoIconSvg spec={CloseIcon} size={12} />
            </button>
          )}
        </div>

        <div
          className="flex items-center justify-between gap-1.5 px-2 py-1.5 min-w-0"
          style={{ borderTop: "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)" }}
        >
          <span
            className="lindo-text-caption truncate flex-1 min-w-0"
            style={{ color: "var(--lindo-ink-primary)" }}
            title={fileName}
          >
            {fileName}
          </span>
          {fileSizeLabel && (
            <span
              className="lindo-text-caption tabular-nums whitespace-nowrap shrink-0"
              style={{ color: "var(--lindo-ink-tertiary)" }}
            >
              {fileSizeLabel}
            </span>
          )}
        </div>
      </div>
    );
  }

  // Non-image file capsule
  const leadingNode = isLoading ? (
    <LindoSpinner size={14} label={`正在加载 ${fileName}`} />
  ) : isFailed ? (
    <LindoIconSvg spec={AlertTriangleIcon} size={15} style={{ color: "var(--lindo-danger)" }} />
  ) : (
    <LindoIconSvg spec={FileTextIcon} size={15} style={{ color: "var(--lindo-ink-secondary)" }} />
  );

  const labelSpan = (
    <span className="flex flex-col items-start min-w-0 flex-1">
      <span
        className="lindo-text-meta font-medium truncate max-w-full"
        style={{ color: isFailed ? "var(--lindo-danger)" : "var(--lindo-ink-primary)" }}
      >
        {fileName}
      </span>
      {(fileSizeLabel || (isFailed && errorText)) && (
        <span
          className="lindo-text-caption tabular-nums truncate max-w-full"
          style={{ color: isFailed ? "var(--lindo-danger)" : "var(--lindo-ink-tertiary)" }}
        >
          {isFailed && errorText ? errorText : fileSizeLabel}
        </span>
      )}
    </span>
  );

  return (
    <div
      data-testid={testId}
      data-lindo-attachment-kind="file"
      data-lindo-attachment-state={state}
      className={cn("inline-flex items-center gap-1 max-w-full min-w-0 px-1.5 py-1", className)}
      style={{
        minHeight: "44px",
        borderRadius: radius,
        backgroundColor: isFailed ? "var(--lindo-danger-bg)" : "var(--lindo-subtle-surface)",
        border: isFailed
          ? "var(--lindo-hairline-width) solid var(--lindo-danger-border)"
          : "var(--lindo-hairline-width) solid var(--lindo-hairline)",
      }}
    >
      {onClick && state === "ready" ? (
        <button
          type="button"
          onClick={onClick}
          className="inline-flex items-center gap-2 min-w-0 flex-1 px-1.5 py-1 text-left lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer"
          style={{
            borderRadius: itemRadius,
            backgroundColor: "transparent",
            border: "none",
          }}
        >
          <span className="inline-flex shrink-0">{leadingNode}</span>
          {labelSpan}
        </button>
      ) : (
        <div className="inline-flex items-center gap-2 min-w-0 flex-1 px-1.5 py-1">
          <span className="inline-flex shrink-0">{leadingNode}</span>
          {labelSpan}
        </div>
      )}

      {isFailed && onRetry && (
        <LindoIconSvgButton
          iconSpec={RefreshIcon}
          label={`重试 ${fileName}`}
          size="sm"
          tone="danger"
          onClick={onRetry}
        />
      )}

      {onRemove && (
        <LindoIconSvgButton
          iconSpec={CloseIcon}
          label={`移除 ${fileName}`}
          size="sm"
          onClick={onRemove}
        />
      )}
    </div>
  );
}
