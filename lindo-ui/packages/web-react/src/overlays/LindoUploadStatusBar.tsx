import React from "react";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { LindoButtonBase, LindoIconSvgButton } from "../primitives/LindoButtonCore";
import { LindoSpinner } from "../primitives/LindoFeedbackPrimitives";
import { LindoProgressBar } from "../primitives/LindoProgressBar";
import {
  AlertTriangleIcon,
  CloseIcon,
  PaperclipIcon,
  RefreshIcon,
  ShieldCheckIcon,
} from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export type LindoUploadStatus = "pending" | "uploading" | "failed" | "needsVerify";

export interface LindoUploadStatusBarProps {
  status: LindoUploadStatus;
  fileName: string;
  /** Determinate fraction `[0, 1]` when `status="uploading"`, or `null`/`undefined` for indeterminate bar. */
  progress?: number | null;
  errorText?: string;
  thumbnailUrl?: string;
  thumbnailSlot?: React.ReactNode;
  /** Optional batch item count (`> 1` shows a compact `共 N 项` pill). */
  count?: number;
  retryLabel?: string;
  onRetry?: () => void;
  onCancel?: () => void;
  onDismiss?: () => void;
  testId?: string;
  className?: string;
}

/**
 * Unified upload status feedback strip (`LD-UPLOAD-STATUS`, directly fixes `LD-212`):
 * - Explicit feedback for pending, uploading, failed (one-tap retry & dismiss), and needsVerify
 * - HARD REDLINE #4 (Verify-Never-Red): `status="needsVerify"` ALWAYS uses neutral `verifyBg` + `verifyTint`
 *   + `ShieldCheck` + `tonal` CTA — NEVER `danger` or brand-accent `primary`.
 * - Zero `LINDO_ICONS` import (100% tree-shakeable).
 */
export function LindoUploadStatusBar({
  status,
  fileName,
  progress,
  errorText,
  thumbnailUrl,
  thumbnailSlot,
  count,
  retryLabel,
  onRetry,
  onCancel,
  onDismiss,
  testId,
  className,
}: LindoUploadStatusBarProps): React.ReactElement {
  const isVerify = status === "needsVerify";
  const isFailed = status === "failed";
  const isUploading = status === "uploading";
  const isPending = status === "pending";

  const surfaceStyle: React.CSSProperties = isVerify
    ? {
        backgroundColor: "var(--lindo-verify-bg)",
        border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
        borderRadius: "var(--lindo-radius-sm)",
      }
    : isFailed
      ? {
          backgroundColor: "var(--lindo-danger-bg)",
          border: "var(--lindo-hairline-width) solid var(--lindo-danger-border)",
          borderRadius: "var(--lindo-radius-sm)",
        }
      : {
          backgroundColor: "var(--lindo-subtle-surface)",
          border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
          borderRadius: "var(--lindo-radius-sm)",
        };

  const resolvedRetryLabel = retryLabel ?? (isVerify ? "去验证" : "重试");
  const secondaryMessage = isFailed
    ? (errorText ?? "上传失败，请重试")
    : isVerify
      ? (errorText ?? "需要完成站点安全确认后继续上传")
      : isPending
        ? "等待上传…"
        : undefined;

  const leadingThumb = thumbnailSlot ? (
    <span className="shrink-0 inline-flex items-center justify-center">{thumbnailSlot}</span>
  ) : thumbnailUrl && !isFailed && !isVerify ? (
    <img
      src={thumbnailUrl}
      alt={fileName}
      className="w-8 h-8 object-cover shrink-0"
      style={{
        borderRadius: "var(--lindo-radius-xs)",
        border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
      }}
    />
  ) : isVerify ? (
    <LindoIconSvg spec={ShieldCheckIcon} size={16} className="shrink-0" style={{ color: "var(--lindo-verify-tint)" }} />
  ) : isFailed ? (
    <LindoIconSvg spec={AlertTriangleIcon} size={16} className="shrink-0" style={{ color: "var(--lindo-danger)" }} />
  ) : isPending ? (
    <LindoSpinner size={14} label="等待上传" />
  ) : (
    <LindoIconSvg spec={PaperclipIcon} size={15} className="shrink-0" style={{ color: "var(--lindo-ink-secondary)" }} />
  );

  return (
    <div
      role={isFailed ? "alert" : "status"}
      aria-live={isFailed ? "assertive" : "polite"}
      data-testid={testId}
      data-lindo-upload-status={status}
      className={cn("flex items-center justify-between gap-2.5 px-3 py-2 w-full min-w-0", className)}
      style={surfaceStyle}
    >
      <div className="flex items-center gap-2.5 min-w-0 flex-1">
        {leadingThumb}
        <div className="flex flex-col gap-1 min-w-0 flex-1">
          <div className="flex items-center gap-1.5 min-w-0">
            <span
              className="lindo-text-meta font-medium truncate"
              style={{
                color: isFailed ? "var(--lindo-danger)" : "var(--lindo-ink-primary)",
              }}
            >
              {fileName}
            </span>
            {count !== undefined && count > 1 && (
              <span
                className="shrink-0 px-1.5 py-0.5 lindo-text-caption tabular-nums whitespace-nowrap"
                style={{
                  borderRadius: "var(--lindo-radius-pill)",
                  backgroundColor: "var(--lindo-tonal-pill)",
                  color: "var(--lindo-on-tonal-pill)",
                }}
              >
                共 {count} 项
              </span>
            )}
          </div>

          {isUploading && (
            <LindoProgressBar
              progress={progress}
              height={3}
              showPercent={typeof progress === "number" && Number.isFinite(progress)}
              label="正在上传"
            />
          )}

          {secondaryMessage && (
            <span
              className="lindo-text-caption truncate"
              style={{
                color: isFailed ? "var(--lindo-danger)" : "var(--lindo-ink-secondary)",
              }}
            >
              {secondaryMessage}
            </span>
          )}
        </div>
      </div>

      <div className="flex items-center gap-1 shrink-0">
        {(isFailed || isVerify) && onRetry && (
          <LindoButtonBase
            size="sm"
            variant="tonal"
            leadingNode={
              isFailed ? <LindoIconSvg spec={RefreshIcon} size={13} /> : undefined
            }
            onClick={onRetry}
          >
            {resolvedRetryLabel}
          </LindoButtonBase>
        )}
        {(isPending || isUploading) && onCancel && (
          <LindoIconSvgButton
            iconSpec={CloseIcon}
            label="取消上传"
            size="sm"
            onClick={onCancel}
          />
        )}
        {(isFailed || isVerify) && onDismiss && (
          <LindoIconSvgButton
            iconSpec={CloseIcon}
            label="移除上传提示"
            size="sm"
            onClick={onDismiss}
          />
        )}
      </div>
    </div>
  );
}
