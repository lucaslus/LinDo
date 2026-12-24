import React, { useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { LindoIcon } from "../foundations/LindoIcon";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { LindoButtonBase } from "../primitives/LindoButtonCore";
import type { LindoIconName } from "../tokens/icons";
import { CheckIcon, ChevronDownIcon, ChevronRightIcon, CopyIcon, QuoteIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export type LindoContentBlockKind = "quote" | "callout" | "code" | "special";

export interface LindoContentBlockProps {
  kind: LindoContentBlockKind;
  title?: string;
  subtitle?: string;
  icon?: LindoIconName;
  language?: string;
  copyText?: string;
  trailing?: React.ReactNode;
  /** Turns the block into a collapsible disclosure (matches Discourse `<details>` blocks in real Lindo). */
  collapsible?: boolean;
  defaultCollapsed?: boolean;
  children: React.ReactNode;
  className?: string;
}

/**
 * Unified reading content blocks (`LD-CONTENT-BLOCK`):
 * - quote / callout: single 2.5px left rail + subtle surface (no heavy 4-side cards)
 * - code: mono font + codeBg + subtle copy action (header collapses cleanly when both language and copyText are omitted)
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
  collapsible = false,
  defaultCollapsed = false,
  children,
  className,
}: LindoContentBlockProps): React.ReactElement {
  const [copied, setCopied] = useState(false);
  const [collapsed, setCollapsed] = useState(defaultCollapsed);
  const copyTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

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

  if (kind === "quote" || kind === "callout") {
    return (
      <blockquote
        className={cn("m-0 pl-3.5 pr-3 py-2.5 flex flex-col gap-1", className)}
        style={{
          backgroundColor: "var(--lindo-subtle-surface)",
          borderLeft: `2.5px solid ${kind === "callout" ? "var(--lindo-accent)" : "var(--lindo-ink-tertiary)"}`,
          borderRadius: "0 var(--lindo-radius-sm) var(--lindo-radius-sm) 0",
          color: "var(--lindo-ink-body)",
        }}
      >
        {(title || trailing) && (
          <div className="flex items-center justify-between gap-2">
            <div className="flex items-center gap-1.5 lindo-text-meta font-semibold" style={{ color: "var(--lindo-ink-primary)" }}>
              {icon && <LindoIcon name={icon} size={14} style={{ color: "var(--lindo-accent)" }} />}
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
    const showHeader = Boolean(language || copyText || title || trailing);
    return (
      <div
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
          className="m-0 p-3 overflow-x-auto text-[13px] leading-relaxed"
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
        className={cn("flex flex-col overflow-hidden", className)}
        style={{
          backgroundColor: "var(--lindo-subtle-surface)",
          border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
          borderRadius: "var(--lindo-radius-sm)",
        }}
      >
        <button
          type="button"
          aria-expanded={!collapsed}
          onClick={() => setCollapsed((c) => !c)}
          className="flex items-center justify-between gap-2 w-full px-3.5 py-2.5 text-left border-0 bg-transparent cursor-pointer lindo-interactive lindo-focus-ring"
        >
          <span className="inline-flex items-center gap-2 min-w-0">
            <LindoIconSvg
              spec={collapsed ? ChevronRightIcon : ChevronDownIcon}
              size={14}
              style={{ color: "var(--lindo-ink-tertiary)" }}
            />
            {icon && <LindoIcon name={icon} size={15} style={{ color: "var(--lindo-accent)" }} />}
            <span className="lindo-text-sub font-medium truncate" style={{ color: "var(--lindo-ink-primary)" }}>
              {title ?? "展开详情"}
            </span>
          </span>
          {trailing}
        </button>
        {!collapsed && (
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
  inlinePreview?: boolean;
}

/**
 * Theme-adaptive selection quote bar (`LD-SELECTION-BAR`):
 * - Uses elevatedSurface + hairline + accent icon (NEVER hardcoded dark hex)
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
  inlinePreview = false,
}: LindoSelectionQuoteBarProps): React.ReactElement | null {
  if (!open) return null;

  const pill = (
    <div
      role="toolbar"
      aria-label="划词操作"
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
        onClick={onQuote}
        className="inline-flex items-center gap-1.5 px-2 py-1 border-0 bg-transparent cursor-pointer lindo-interactive lindo-focus-ring lindo-text-caption font-semibold"
        style={{ color: "var(--lindo-ink-primary)", borderRadius: "var(--lindo-radius-xs)" }}
      >
        <LindoIconSvg spec={QuoteIcon} size={13} style={{ color: "var(--lindo-accent)" }} />
        <span>{quoteLabel}</span>
      </button>
      {onCopy && (
        <button
          type="button"
          onClick={onCopy}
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
