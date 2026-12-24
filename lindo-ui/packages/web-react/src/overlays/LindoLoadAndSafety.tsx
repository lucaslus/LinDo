import React, { useEffect, useState } from "react";
import { LindoCheckbox } from "../forms/LindoToggle";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { LindoButtonBase } from "../primitives/LindoButtonCore";
import { LindoCopyAction } from "../primitives/LindoCommunityPrimitives";
import { LindoSpinner } from "../primitives/LindoFeedbackPrimitives";
import { AlertTriangleIcon, ExternalLinkIcon, GlobeIcon, RefreshIcon } from "../tokens/iconSpecs";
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
          <LindoSpinner size={14} />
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
export interface LindoLoadFailureProps {
  title?: string;
  description?: React.ReactNode;
  retryLabel?: string;
  onRetry?: () => void;
  secondaryAction?: React.ReactNode;
  compact?: boolean;
  className?: string;
}

export function LindoLoadFailure({
  title = "暂时无法加载内容",
  description,
  retryLabel = "重新加载",
  onRetry,
  secondaryAction,
  compact = false,
  className,
}: LindoLoadFailureProps): React.ReactElement {
  return (
    <div
      role="alert"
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
      {(onRetry || secondaryAction) && (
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
          {secondaryAction}
        </div>
      )}
    </div>
  );
}

/* =========================================================================
 * 3. LindoExternalLinkDialog (`LD-EXTERNAL-LINK` — Desktop/Mobile/Harmony)
 * ========================================================================= */
export interface LindoExternalLinkDialogProps {
  open: boolean;
  url: string;
  hostname?: string;
  tier?: "normal" | "risky";
  riskReason?: string;
  allowRememberHost?: boolean;
  onConfirm: (rememberHost: boolean) => void;
  onCancel: () => void;
}

function safeParseHostname(url: string): string {
  try {
    return new URL(url).hostname || "外部站点";
  } catch {
    return "外部站点";
  }
}

/** External URL safety gate built on canonical `LindoModalShell`. */
export function LindoExternalLinkDialog({
  open,
  url,
  hostname,
  tier = "normal",
  riskReason,
  allowRememberHost = true,
  onConfirm,
  onCancel,
}: LindoExternalLinkDialogProps): React.ReactElement | null {
  const [rememberHost, setRememberHost] = useState(false);

  useEffect(() => {
    if (open) setRememberHost(false);
  }, [open, url]);

  const isRisky = tier === "risky";
  const resolvedHost = hostname?.trim() || safeParseHostname(url);

  return (
    <LindoModalShell
      open={open}
      onClose={onCancel}
      size="compact"
      icon={isRisky ? AlertTriangleIcon : GlobeIcon}
      title={isRisky ? "注意外部链接风险" : "即将离开 LINUX DO"}
      subtitle={`目标域名：${resolvedHost}`}
      footer={
        <>
          <LindoButtonBase variant="tonal" onClick={onCancel}>
            取消
          </LindoButtonBase>
          <LindoButtonBase
            variant={isRisky ? "danger" : "primary"}
            trailingNode={<LindoIconSvg spec={ExternalLinkIcon} size={15} />}
            onClick={() => onConfirm(rememberHost)}
          >
            继续访问
          </LindoButtonBase>
        </>
      }
    >
      <div className="flex flex-col gap-3">
        {isRisky && riskReason && (
          <LindoStatusBanner kind="warning" title={riskReason} />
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
            className="flex-1 min-w-0 max-h-[76px] overflow-y-auto break-all text-[12px] leading-relaxed select-text"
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
