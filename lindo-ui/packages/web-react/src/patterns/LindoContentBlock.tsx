import React, { useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { LindoIcon } from "../foundations/LindoIcon";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { LindoButtonBase } from "../primitives/LindoButtonCore";
import type { LindoIconName } from "../tokens/icons";
import {
  CheckIcon,
  ChevronDownIcon,
  ChevronRightIcon,
  CopyIcon,
  EyeIcon,
  EyeOffIcon,
  GlobeIcon,
  QuoteIcon,
} from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export type LindoContentBlockKind = "quote" | "callout" | "code" | "special" | "spoiler" | "onebox";
export type LindoCalloutTone = "note" | "tip" | "success" | "warning" | "danger" | "example";

export interface LindoContentBlockProps {
  kind: LindoContentBlockKind;
  title?: string;
  subtitle?: string;
  icon?: LindoIconName;
  language?: string;
  copyText?: string;
  trailing?: React.ReactNode;
  /** Semantic tone for `kind="callout"` (note / tip / success / warning / danger / example). */
  calloutTone?: LindoCalloutTone;
  /** Shows line-wrap toggle button in `kind="code"` header. */
  wrapToggle?: boolean;
  defaultWrapped?: boolean;
  /** Turns the block into a collapsible disclosure (matches Discourse `<details>` blocks in real Lindo). */
  collapsible?: boolean;
  defaultCollapsed?: boolean;
  /** Controlled expanded state for collapsible blocks (takes precedence over `defaultCollapsed`). */
  expanded?: boolean;
  onExpandedChange?: (next: boolean) => void;
  /** Controlled reveal state for `kind="spoiler"`. */
  revealed?: boolean;
  onRevealedChange?: (next: boolean) => void;
  spoilerLabel?: string;
  /** Source domain shown in `kind="onebox"`. */
  domain?: string;
  /** Optional thumbnail preview image for `kind="onebox"`. */
  thumbnailUrl?: string;
  /** Optional click handler for `kind="onebox"`. */
  onClick?: () => void;
  testId?: string;
  children: React.ReactNode;
  className?: string;
}

function calloutToneStyle(tone: LindoCalloutTone): {
  accent: string;
  bg: string;
  border: string;
} {
  switch (tone) {
    case "tip":
    case "success":
      return {
        accent: "var(--lindo-success)",
        bg: "var(--lindo-success-bg)",
        border: "color-mix(in srgb, var(--lindo-success) 28%, transparent)",
      };
    case "warning":
      return {
        accent: "var(--lindo-warning)",
        bg: "var(--lindo-warning-bg)",
        border: "var(--lindo-warning-border)",
      };
    case "danger":
      return {
        accent: "var(--lindo-danger)",
        bg: "var(--lindo-danger-bg)",
        border: "var(--lindo-danger-border)",
      };
    case "example":
      return {
        accent: "var(--lindo-accent)",
        bg: "color-mix(in srgb, var(--lindo-accent) 9%, var(--lindo-subtle-surface))",
        border: "color-mix(in srgb, var(--lindo-accent) 28%, transparent)",
      };
    case "note":
    default:
      return {
        accent: "var(--lindo-info)",
        bg: "var(--lindo-info-bg)",
        border: "color-mix(in srgb, var(--lindo-info) 28%, transparent)",
      };
  }
}

/**
 * Unified reading content blocks (`LD-CONTENT-BLOCK`):
 * - quote / callout (6 semantic tones, optional collapsible disclosure)
 * - code: mono font + codeBg + copy action + optional line-wrap toggle
 * - spoiler: click-to-reveal masked block
 * - onebox: restrained link preview card (domain + thumbnail + title + subtitle/body)
 * - special (red envelope / lottery / CDK / TopicMap / Discourse details): calm neutral surface + hairline + single icon
 */
export function LindoContentBlock({
  kind,
  title,
  subtitle,
  icon,
  language,
  copyText,
  trailing,
  calloutTone = "note",
  wrapToggle = false,
  defaultWrapped = false,
  collapsible = false,
  defaultCollapsed = false,
  expanded: controlledExpanded,
  onExpandedChange,
  revealed: controlledRevealed,
  onRevealedChange,
  spoilerLabel = "剧透内容，点击查看",
  domain,
  thumbnailUrl,
  onClick,
  testId,
  children,
  className,
}: LindoContentBlockProps): React.ReactElement {
  const { reduceMotion } = useLindoTheme();
  const [copied, setCopied] = useState(false);
  const [innerExpanded, setInnerExpanded] = useState(!defaultCollapsed);
  const [innerRevealed, setInnerRevealed] = useState(false);
  const [wrapped, setWrapped] = useState(defaultWrapped);
  const copyTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  const isExpanded = controlledExpanded ?? innerExpanded;
  const isRevealed = controlledRevealed ?? innerRevealed;

  const toggleExpanded = () => {
    const next = !isExpanded;
    if (controlledExpanded === undefined) setInnerExpanded(next);
    onExpandedChange?.(next);
  };

  const toggleRevealed = () => {
    const next = !isRevealed;
    if (controlledRevealed === undefined) setInnerRevealed(next);
    onRevealedChange?.(next);
  };

  useEffect(() => {
    return () => {
      if (copyTimerRef.current !== null) {
        clearTimeout(copyTimerRef.current);
        copyTimerRef.current = null;
      }
    };
  }, []);

  const handleCopy = () => {
    if (!copyText) return;
    if (typeof navigator !== "undefined" && navigator.clipboard) {
      void navigator.clipboard.writeText(copyText).catch(() => {});
    }
    setCopied(true);
    if (copyTimerRef.current !== null) clearTimeout(copyTimerRef.current);
    copyTimerRef.current = setTimeout(() => {
      copyTimerRef.current = null;
      setCopied(false);
    }, 1400);
  };

  if (kind === "spoiler") {
    return (
      <div
        data-testid={testId}
        data-lindo-content-kind="spoiler"
        data-lindo-spoiler-revealed={isRevealed ? "true" : "false"}
        className={cn("flex flex-col overflow-hidden", className)}
        style={{
          backgroundColor: "var(--lindo-subtle-surface)",
          border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
          borderRadius: "var(--lindo-radius-sm)",
        }}
      >
        <div className="flex items-center justify-between gap-2 px-3 py-1.5">
          <button
            type="button"
            aria-expanded={isRevealed}
            onClick={toggleRevealed}
            className="inline-flex items-center gap-1.5 border-0 bg-transparent p-0 text-left cursor-pointer lindo-focus-ring lindo-text-caption font-medium"
            style={{ color: "var(--lindo-ink-secondary)" }}
          >
            <LindoIconSvg spec={isRevealed ? EyeOffIcon : EyeIcon} size={13} />
            <span>{title ?? (isRevealed ? "隐藏剧透内容" : spoilerLabel)}</span>
          </button>
          {trailing}
        </div>
        <div
          className={cn(
            "px-3.5 pb-2.5 lindo-text-sub",
            !reduceMotion && "transition-[filter,opacity] duration-150"
          )}
          style={{
            color: "var(--lindo-ink-body)",
            filter: isRevealed ? "none" : "blur(6px)",
            opacity: isRevealed ? 1 : 0.48,
            userSelect: isRevealed ? "auto" : "none",
          }}
        >
          {children}
        </div>
      </div>
    );
  }

  if (kind === "onebox") {
    const body = (
      <>
        <div className="flex-1 min-w-0 flex flex-col gap-1">
          {domain && (
            <div
              className="inline-flex items-center gap-1.5 lindo-text-caption"
              style={{ color: "var(--lindo-ink-tertiary)" }}
            >
              <LindoIconSvg spec={GlobeIcon} size={12} />
              <span className="truncate">{domain}</span>
            </div>
          )}
          {title && (
            <div className="lindo-text-sub font-semibold line-clamp-2" style={{ color: "var(--lindo-ink-primary)" }}>
              {title}
            </div>
          )}
          {subtitle && (
            <div className="lindo-text-caption line-clamp-2" style={{ color: "var(--lindo-ink-secondary)" }}>
              {subtitle}
            </div>
          )}
          {children && (
            <div className="lindo-text-meta" style={{ color: "var(--lindo-ink-secondary)" }}>
              {children}
            </div>
          )}
        </div>
        {thumbnailUrl && (
          <img
            src={thumbnailUrl}
            alt={title ?? domain ?? "链接预览图"}
            className="w-16 h-16 object-cover shrink-0"
            style={{
              borderRadius: "var(--lindo-radius-xs)",
              border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
            }}
          />
        )}
      </>
    );

    const frameStyle: React.CSSProperties = {
      backgroundColor: "var(--lindo-subtle-surface)",
      border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
      borderRadius: "var(--lindo-radius-sm)",
    };

    if (onClick && !trailing) {
      return (
        <button
          type="button"
          data-testid={testId}
          data-lindo-content-kind="onebox"
          onClick={onClick}
          className={cn(
            "flex items-start justify-between gap-3 w-full px-3.5 py-3 text-left cursor-pointer lindo-interactive lindo-focus-ring",
            className
          )}
          style={frameStyle}
        >
          {body}
        </button>
      );
    }

    return (
      <div
        data-testid={testId}
        data-lindo-content-kind="onebox"
        className={cn("flex items-start justify-between gap-3 px-3.5 py-3", className)}
        style={frameStyle}
      >
        {onClick ? (
          <button
            type="button"
            onClick={onClick}
            className="flex items-start justify-between gap-3 flex-1 min-w-0 border-0 bg-transparent p-0 text-left cursor-pointer lindo-focus-ring"
          >
            {body}
          </button>
        ) : (
          body
        )}
        {trailing && <div className="shrink-0 flex items-center">{trailing}</div>}
      </div>
    );
  }

  if (kind === "quote" || kind === "callout") {
    const tone = kind === "callout" ? calloutToneStyle(calloutTone) : null;
    if (collapsible) {
      return (
        <div
          data-testid={testId}
          data-lindo-content-kind={kind}
          data-lindo-callout-tone={kind === "callout" ? calloutTone : undefined}
          className={cn("flex flex-col overflow-hidden", className)}
          style={{
            backgroundColor: tone ? tone.bg : "var(--lindo-subtle-surface)",
            border: tone ? `var(--lindo-hairline-width) solid ${tone.border}` : undefined,
            borderLeft: `2.5px solid ${tone ? tone.accent : "var(--lindo-ink-tertiary)"}`,
            borderRadius: "0 var(--lindo-radius-sm) var(--lindo-radius-sm) 0",
            color: "var(--lindo-ink-body)",
          }}
        >
          <div className="flex items-center justify-between gap-2 px-3 py-2">
            <button
              type="button"
              aria-expanded={isExpanded}
              onClick={toggleExpanded}
              className="flex items-center gap-1.5 flex-1 min-w-0 text-left border-0 bg-transparent p-0 cursor-pointer lindo-focus-ring lindo-text-meta font-semibold"
              style={{ color: tone ? tone.accent : "var(--lindo-ink-primary)" }}
            >
              <LindoIconSvg spec={isExpanded ? ChevronDownIcon : ChevronRightIcon} size={14} className="shrink-0" />
              {icon && <LindoIcon name={icon} size={14} style={{ color: tone ? tone.accent : "var(--lindo-accent)" }} />}
              <span className="truncate">{title ?? "展开说明"}</span>
            </button>
            {trailing}
          </div>
          {isExpanded && <div className="px-3.5 pb-2.5 lindo-text-sub">{children}</div>}
        </div>
      );
    }

    return (
      <blockquote
        data-testid={testId}
        data-lindo-content-kind={kind}
        data-lindo-callout-tone={kind === "callout" ? calloutTone : undefined}
        className={cn("m-0 pl-3.5 pr-3 py-2.5 flex flex-col gap-1", className)}
        style={{
          backgroundColor: tone ? tone.bg : "var(--lindo-subtle-surface)",
          border: tone ? `var(--lindo-hairline-width) solid ${tone.border}` : undefined,
          borderLeft: `2.5px solid ${tone ? tone.accent : "var(--lindo-ink-tertiary)"}`,
          borderRadius: "0 var(--lindo-radius-sm) var(--lindo-radius-sm) 0",
          color: "var(--lindo-ink-body)",
        }}
      >
        {(title || trailing) && (
          <div className="flex items-center justify-between gap-2">
            <div
              className="flex items-center gap-1.5 lindo-text-meta font-semibold"
              style={{ color: tone ? tone.accent : "var(--lindo-ink-primary)" }}
            >
              {icon && <LindoIcon name={icon} size={14} style={{ color: tone ? tone.accent : "var(--lindo-accent)" }} />}
              {title && <span>{title}</span>}
            </div>
            {trailing}
          </div>
        )}
        <div className="lindo-text-sub">{children}</div>
      </blockquote>
    );
  }

  if (kind === "code") {
    const showHeader = Boolean(language || copyText || title || trailing || wrapToggle);
    return (
      <div
        data-testid={testId}
        data-lindo-content-kind="code"
        data-lindo-code-wrapped={wrapped ? "true" : "false"}
        className={cn("flex flex-col overflow-hidden", className)}
        style={{
          backgroundColor: "var(--lindo-code-bg)",
          border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
          borderRadius: "var(--lindo-radius-sm)",
        }}
      >
        {showHeader && (
          <div
            className="flex items-center justify-between gap-2 px-3 py-1.5"
            style={{ borderBottom: "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)" }}
          >
            <span
              className="lindo-text-caption uppercase"
              style={{ color: "var(--lindo-ink-tertiary)", fontFamily: "var(--lindo-font-mono)" }}
            >
              {title ?? language ?? "code"}
            </span>
            <div className="flex items-center gap-1.5">
              {trailing}
              {wrapToggle && (
                <LindoButtonBase
                  size="sm"
                  variant="ghost"
                  aria-pressed={wrapped}
                  onClick={() => setWrapped((w) => !w)}
                >
                  {wrapped ? "取消换行" : "自动换行"}
                </LindoButtonBase>
              )}
              {copyText && (
                <LindoButtonBase
                  size="sm"
                  variant="ghost"
                  leadingNode={<LindoIconSvg spec={copied ? CheckIcon : CopyIcon} size={15} />}
                  onClick={handleCopy}
                >
                  {copied ? "已复制" : "复制"}
                </LindoButtonBase>
              )}
            </div>
          </div>
        )}
        <pre
          className={cn(
            "m-0 p-3 text-[13px] leading-relaxed",
            wrapped ? "whitespace-pre-wrap break-words" : "overflow-x-auto lindo-scroll whitespace-pre"
          )}
          style={{ fontFamily: "var(--lindo-font-mono)", color: "var(--lindo-ink-primary)" }}
        >
          <code>{children}</code>
        </pre>
      </div>
    );
  }

  if (collapsible) {
    return (
      <div
        data-testid={testId}
        data-lindo-content-kind={kind}
        className={cn("flex flex-col overflow-hidden", className)}
        style={{
          backgroundColor: "var(--lindo-subtle-surface)",
          border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
          borderRadius: "var(--lindo-radius-sm)",
        }}
      >
        <div className="flex items-center justify-between gap-2 w-full">
          <button
            type="button"
            aria-expanded={isExpanded}
            onClick={toggleExpanded}
            className="flex items-center gap-2 flex-1 min-w-0 px-3.5 py-2.5 text-left border-0 bg-transparent cursor-pointer lindo-interactive lindo-focus-ring"
          >
            <LindoIconSvg
              spec={isExpanded ? ChevronDownIcon : ChevronRightIcon}
              size={14}
              style={{ color: "var(--lindo-ink-tertiary)" }}
            />
            {icon && <LindoIcon name={icon} size={15} style={{ color: "var(--lindo-accent)" }} />}
            <span className="lindo-text-sub font-medium truncate" style={{ color: "var(--lindo-ink-primary)" }}>
              {title ?? "展开详情"}
            </span>
          </button>
          {trailing && <div className="pr-3 shrink-0 flex items-center">{trailing}</div>}
        </div>
        {isExpanded && (
          <div
            className="px-3.5 py-2.5 lindo-text-meta"
            style={{
              borderTop: "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)",
              color: "var(--lindo-ink-secondary)",
            }}
          >
            {children}
          </div>
        )}
      </div>
    );
  }

  const hasSecondary = Boolean(subtitle || children);
  // Neutral restrained special embed card (no rainbow gradient or hover bounce)
  return (
    <div
      data-testid={testId}
      data-lindo-content-kind={kind}
      className={cn(
        "flex gap-3 px-3.5 py-3",
        title && hasSecondary ? "items-start" : "items-center",
        className
      )}
      style={{
        backgroundColor: "var(--lindo-subtle-surface)",
        border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
        borderRadius: "var(--lindo-radius-sm)",
      }}
    >
      {icon && (
        <span
          className={cn(
            "inline-flex items-center justify-center shrink-0",
            title && hasSecondary && "mt-0.5"
          )}
          style={{
            width: "28px",
            height: "28px",
            borderRadius: "var(--lindo-radius-xs)",
            backgroundColor: "var(--lindo-active-chip-bg)",
            color: "var(--lindo-accent)",
          }}
        >
          <LindoIcon name={icon} size={15} />
        </span>
      )}
      <div className="flex-1 min-w-0 flex flex-col gap-0.5">
        {title && (
          <span className="lindo-text-sub font-semibold" style={{ color: "var(--lindo-ink-primary)" }}>
            {title}
          </span>
        )}
        {subtitle && (
          <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
            {subtitle}
          </span>
        )}
        {children && (
          <div className="lindo-text-meta" style={{ color: "var(--lindo-ink-secondary)" }}>
            {children}
          </div>
        )}
      </div>
      {trailing && <div className="shrink-0 flex items-center">{trailing}</div>}
    </div>
  );
}

export interface LindoSelectionQuoteBarProps {
  open: boolean;
  top: number;
  left: number;
  onQuote: () => void;
  onCopy?: () => void;
  quoteLabel?: string;
  copyLabel?: string;
  /** When true (default), triggers actions on mousedown + preventDefault so `window.getSelection()` does not collapse before quoting. */
  preserveSelectionOnPress?: boolean;
  inlinePreview?: boolean;
  testId?: string;
}

/**
 * Theme-adaptive selection quote bar (`LD-SELECTION-BAR`):
 * - Uses elevatedSurface + hairline + accent icon (NEVER hardcoded dark hex)
 * - Marks `data-selection-quote-popover="true"` and invokes actions on `onMouseDown` + `preventDefault()` so text selection stays intact
 * - Portals to document.body by default so split panes never clip it
 */
export function LindoSelectionQuoteBar({
  open,
  top,
  left,
  onQuote,
  onCopy,
  quoteLabel = "引用回复",
  copyLabel = "复制",
  preserveSelectionOnPress = true,
  inlinePreview = false,
  testId,
}: LindoSelectionQuoteBarProps): React.ReactElement | null {
  const mouseDownHandledRef = useRef<"quote" | "copy" | null>(null);
  const resetTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const pendingMouseUpRef = useRef<(() => void) | null>(null);

  useEffect(() => {
    return () => {
      if (pendingMouseUpRef.current && typeof window !== "undefined") {
        window.removeEventListener("mouseup", pendingMouseUpRef.current);
        pendingMouseUpRef.current = null;
      }
      if (resetTimerRef.current !== null) {
        clearTimeout(resetTimerRef.current);
        resetTimerRef.current = null;
      }
    };
  }, []);

  if (!open) return null;

  const scheduleReset = () => {
    if (typeof window === "undefined") return;
    if (pendingMouseUpRef.current) {
      window.removeEventListener("mouseup", pendingMouseUpRef.current);
    }
    const onMouseUp = () => {
      pendingMouseUpRef.current = null;
      if (resetTimerRef.current !== null) clearTimeout(resetTimerRef.current);
      resetTimerRef.current = setTimeout(() => {
        resetTimerRef.current = null;
        mouseDownHandledRef.current = null;
      }, 0);
    };
    pendingMouseUpRef.current = onMouseUp;
    window.addEventListener("mouseup", onMouseUp, { once: true });
  };

  const makeActionProps = (kind: "quote" | "copy", handler: () => void) => ({
    onMouseDown: (e: React.MouseEvent<HTMLButtonElement>) => {
      if (!preserveSelectionOnPress) return;
      e.preventDefault();
      e.stopPropagation();
      mouseDownHandledRef.current = kind;
      scheduleReset();
      handler();
    },
    onClick: () => {
      if (preserveSelectionOnPress && mouseDownHandledRef.current === kind) {
        mouseDownHandledRef.current = null;
        return;
      }
      handler();
    },
  });

  const pill = (
    <div
      role="toolbar"
      aria-label="划词操作"
      data-selection-quote-popover="true"
      data-testid={testId}
      className={cn(
        "inline-flex items-center gap-1 px-1.5 py-1 whitespace-nowrap w-max",
        !inlinePreview && "fixed"
      )}
      style={{
        ...(inlinePreview
          ? {}
          : {
              top: `${top}px`,
              left: `${left}px`,
              transform: "translate(-50%, -100%)",
              zIndex: "var(--lindo-z-popover)",
            }),
        backgroundColor: "var(--lindo-elevated-surface)",
        color: "var(--lindo-ink-primary)",
        border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
        borderRadius: "var(--lindo-radius-sm)",
        boxShadow: "var(--lindo-shadow-popover)",
      }}
    >
      <button
        type="button"
        {...makeActionProps("quote", onQuote)}
        className="inline-flex items-center gap-1.5 px-2 py-1 border-0 bg-transparent cursor-pointer lindo-interactive lindo-focus-ring lindo-text-caption font-semibold"
        style={{ color: "var(--lindo-ink-primary)", borderRadius: "var(--lindo-radius-xs)" }}
      >
        <LindoIconSvg spec={QuoteIcon} size={13} style={{ color: "var(--lindo-accent)" }} />
        <span>{quoteLabel}</span>
      </button>
      {onCopy && (
        <button
          type="button"
          {...makeActionProps("copy", onCopy)}
          className="inline-flex items-center gap-1 px-2 py-1 border-0 bg-transparent cursor-pointer lindo-interactive lindo-focus-ring lindo-text-caption"
          style={{ color: "var(--lindo-ink-secondary)", borderRadius: "var(--lindo-radius-xs)" }}
        >
          <LindoIconSvg spec={CopyIcon} size={13} />
          <span>{copyLabel}</span>
        </button>
      )}
    </div>
  );

  if (inlinePreview || typeof document === "undefined") return pill;
  return createPortal(pill, document.body);
}
