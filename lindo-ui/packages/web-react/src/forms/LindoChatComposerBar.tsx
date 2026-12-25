import React, { useEffect, useRef } from "react";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import type { LindoChatReplyPreview } from "../patterns/LindoChatBubble";
import { LindoIconSvgButton } from "../primitives/LindoButtonCore";
import { LindoSpinner } from "../primitives/LindoFeedbackPrimitives";
import { CloseIcon, PlusIcon, ReplyIcon, SendIcon } from "../tokens/iconSpecs";
import { cn, isImeComposing } from "../utils/cn";

export interface LindoChatComposerBarProps {
  value: string;
  onChange: (next: string) => void;
  onSend: () => void;
  placeholder?: string;
  sending?: boolean;
  disabled?: boolean;
  canSend?: boolean;
  /** Enter sends (IME-safe) while Shift+Enter inserts a newline (default `true`). */
  submitOnEnter?: boolean;
  replyPreview?: LindoChatReplyPreview;
  onCancelReply?: () => void;
  /** Slot hosting `LindoUploadStatusBar` above the input row. */
  uploadStatusSlot?: React.ReactNode;
  /** Optional expanded tools panel rendered above the composer input bar. */
  toolsSlot?: React.ReactNode;
  onToggleTools?: () => void;
  toolsOpen?: boolean;
  leadingSlot?: React.ReactNode;
  maxLines?: number;
  sendLabel?: string;
  testId?: string;
  className?: string;
}

/**
 * Adaptive chat composer bar (`LD-CHAT-COMPOSER`):
 * - Reply preview header, `LindoUploadStatusBar` slot, `+` tools toggle, adaptive textarea, round send button
 * - Strict IME composition guard on Enter submit; zero fixed black-hole heights; zero `LINDO_ICONS` import
 */
export function LindoChatComposerBar({
  value,
  onChange,
  onSend,
  placeholder = "输入消息…",
  sending = false,
  disabled = false,
  canSend,
  submitOnEnter = true,
  replyPreview,
  onCancelReply,
  uploadStatusSlot,
  toolsSlot,
  onToggleTools,
  toolsOpen = false,
  leadingSlot,
  maxLines = 5,
  sendLabel = "发送",
  testId,
  className,
}: LindoChatComposerBarProps): React.ReactElement {
  const { density } = useLindoTheme();
  const isLightweight = density === "lightweight";
  const areaRef = useRef<HTMLTextAreaElement | null>(null);
  const resolvedCanSend =
    canSend !== undefined ? canSend && !sending && !disabled : value.trim().length > 0 && !sending && !disabled;

  useEffect(() => {
    const el = areaRef.current;
    if (!el) return;
    el.style.height = "auto";
    const maxPx = Math.max(1, maxLines) * 22 + 12;
    el.style.height = `${Math.min(el.scrollHeight || 34, maxPx)}px`;
  }, [value, maxLines]);

  return (
    <div
      data-testid={testId}
      className={cn("flex flex-col gap-2 w-full min-w-0 px-3 py-2", className)}
      style={{
        backgroundColor: "var(--lindo-canvas)",
        borderTop: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
      }}
    >
      {toolsOpen && toolsSlot && (
        <div
          data-lindo-chat-tools="true"
          className="w-full"
        >
          {toolsSlot}
        </div>
      )}

      {uploadStatusSlot}

      {replyPreview && (
        <div
          data-lindo-chat-reply-preview="true"
          className="flex items-center justify-between gap-2 px-2.5 py-1.5"
          style={{
            backgroundColor: "var(--lindo-subtle-surface)",
            borderLeft: "2.5px solid var(--lindo-accent)",
            borderRadius: "0 var(--lindo-radius-xs) var(--lindo-radius-xs) 0",
          }}
        >
          <div className="flex items-center gap-1.5 min-w-0 flex-1">
            <LindoIconSvg spec={ReplyIcon} size={13} className="shrink-0" style={{ color: "var(--lindo-accent)" }} />
            <span className="lindo-text-caption font-semibold shrink-0" style={{ color: "var(--lindo-ink-primary)" }}>
              {replyPreview.authorName}
            </span>
            <span className="lindo-text-caption truncate" style={{ color: "var(--lindo-ink-secondary)" }}>
              {replyPreview.excerpt}
            </span>
          </div>
          {onCancelReply && (
            <LindoIconSvgButton
              iconSpec={CloseIcon}
              label="取消回复"
              size="sm"
              disabled={disabled || sending}
              onClick={onCancelReply}
            />
          )}
        </div>
      )}

      <div className="flex items-end gap-2 w-full min-w-0">
        {onToggleTools && (
          <LindoIconSvgButton
            iconSpec={toolsOpen ? CloseIcon : PlusIcon}
            label={toolsOpen ? "收起聊天工具" : "展开聊天工具"}
            aria-expanded={toolsOpen}
            disabled={disabled}
            active={toolsOpen}
            onClick={onToggleTools}
          />
        )}

        {leadingSlot && <div className="shrink-0 flex items-center">{leadingSlot}</div>}

        <div
          className={cn(
            "flex-1 min-w-0 flex items-center px-3.5 py-1.5 focus-within:ring-1",
            disabled && "opacity-50"
          )}
          style={{
            minHeight: "38px",
            backgroundColor: "var(--lindo-subtle-surface)",
            border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
            borderRadius: isLightweight ? "0px" : "22px",
            ["--tw-ring-color" as string]: "var(--lindo-accent)",
          }}
        >
          <textarea
            ref={areaRef}
            rows={1}
            value={value}
            disabled={disabled}
            placeholder={placeholder}
            aria-label={placeholder}
            onChange={(e) => onChange(e.target.value)}
            onKeyDown={(e) => {
              if (!submitOnEnter) return;
              if (e.key === "Enter" && !e.shiftKey && !e.repeat && !isImeComposing(e)) {
                e.preventDefault();
                if (resolvedCanSend) onSend();
              }
            }}
            className="w-full bg-transparent border-0 outline-none resize-none lindo-text-sub leading-[22px]"
            style={{
              color: "var(--lindo-ink-primary)",
              maxHeight: `${Math.max(1, maxLines) * 22 + 12}px`,
            }}
          />
        </div>

        <button
          type="button"
          disabled={!resolvedCanSend}
          aria-label={sending ? "正在发送" : sendLabel}
          title={sendLabel}
          data-lindo-chat-send="true"
          onClick={() => resolvedCanSend && onSend()}
          className={cn(
            "inline-flex items-center justify-center shrink-0 border-0 lindo-focus-ring lindo-touch-target transition-opacity duration-150",
            resolvedCanSend ? "cursor-pointer hover:opacity-90" : "opacity-40 cursor-default"
          )}
          style={{
            minWidth: "36px",
            minHeight: "36px",
            borderRadius: isLightweight ? "0px" : "var(--lindo-radius-pill)",
            backgroundColor: resolvedCanSend
              ? "var(--lindo-active-chip-bg)"
              : "var(--lindo-tonal-pill)",
            color: resolvedCanSend ? "var(--lindo-accent)" : "var(--lindo-ink-tertiary)",
            border: resolvedCanSend
              ? "var(--lindo-hairline-width) solid color-mix(in srgb, var(--lindo-accent) 42%, var(--lindo-hairline))"
              : "var(--lindo-hairline-width) solid var(--lindo-hairline)",
          }}
        >
          {sending ? <LindoSpinner size={14} label="正在发送" /> : <LindoIconSvg spec={SendIcon} size={16} />}
        </button>
      </div>
    </div>
  );
}
