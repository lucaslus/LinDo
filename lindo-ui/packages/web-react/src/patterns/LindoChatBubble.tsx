import React, { useRef, useState } from "react";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { LindoSpinner } from "../primitives/LindoFeedbackPrimitives";
import { AlertTriangleIcon, ReplyIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export interface LindoChatReplyPreview {
  readonly authorName: string;
  readonly excerpt: string;
  /** Optional callback to jump to the quoted message. */
  readonly onJump?: () => void;
}

export type LindoChatMessageStatus = "sending" | "sent" | "failed";

export interface LindoChatBubbleProps {
  isOwn?: boolean;
  senderName?: string;
  senderAvatar?: string;
  timestamp?: string;
  /** Suppresses repeated avatar & sender name while preserving horizontal alignment (default `false`). */
  groupedWithPrevious?: boolean;
  /** Optional centered hairline date separator rendered above the bubble. */
  dateSeparator?: string;
  replyPreview?: LindoChatReplyPreview;
  status?: LindoChatMessageStatus;
  /** Shown with danger indicator when `status === "failed"`. */
  onRetry?: () => void;
  /** Desktop hover/focus reply button + touch left-swipe reply gesture (`>= 48px` horizontal delta). */
  onReply?: () => void;
  /** Optional sibling trailing/hover actions slot. */
  actions?: React.ReactNode;
  children: React.ReactNode;
  testId?: string;
  className?: string;
}

/**
 * Discourse chat & DM message bubble (`LD-CHAT-BUBBLE`):
 * - Subtle directional tail corner (`radius.xs` on leading top corner, `radius.md` elsewhere; `0px` lightweight)
 * - Grouped message alignment, hairline date separator, quoted reply jump, sending/failed status
 * - Strict sibling reply/retry/action buttons; zero `<div>`-in-`<button>` and zero `LINDO_ICONS` import
 */
export function LindoChatBubble({
  isOwn = false,
  senderName,
  senderAvatar,
  timestamp,
  groupedWithPrevious = false,
  dateSeparator,
  replyPreview,
  status = "sent",
  onRetry,
  onReply,
  actions,
  children,
  testId,
  className,
}: LindoChatBubbleProps): React.ReactElement {
  const { density, reduceMotion } = useLindoTheme();
  const [swipeOffset, setSwipeOffset] = useState(0);
  const swipeRef = useRef<{ startX: number; startY: number; locked: boolean; offset: number } | null>(null);

  const isLightweight = density === "lightweight";
  const avatarRadius = isLightweight ? "0px" : "var(--lindo-radius-pill)";
  const bubbleRadius = isLightweight
    ? "0px"
    : isOwn
      ? "13px 4px 13px 13px"
      : "4px 13px 13px 13px";

  const initial = (senderName || "?").trim().slice(0, 1).toUpperCase();

  const handleTouchStart = (e: React.TouchEvent<HTMLDivElement>) => {
    if (!onReply || e.touches.length !== 1) return;
    const touch = e.touches[0];
    if (!touch) return;
    swipeRef.current = { startX: touch.clientX, startY: touch.clientY, locked: false, offset: 0 };
  };

  const handleTouchMove = (e: React.TouchEvent<HTMLDivElement>) => {
    if (!onReply || !swipeRef.current || e.touches.length !== 1) return;
    const touch = e.touches[0];
    if (!touch) return;
    const dx = swipeRef.current.startX - touch.clientX;
    const dy = Math.abs(touch.clientY - swipeRef.current.startY);
    if (!swipeRef.current.locked) {
      if (dy > 14 && dy > Math.abs(dx)) {
        swipeRef.current = null;
        setSwipeOffset(0);
        return;
      }
      if (dx > 12 && dx > dy * 1.3) {
        swipeRef.current.locked = true;
      }
    }
    if (swipeRef.current?.locked) {
      const clamped = Math.max(0, Math.min(64, dx));
      swipeRef.current.offset = clamped;
      setSwipeOffset(clamped);
    }
  };

  const handleTouchEnd = () => {
    const shouldReply = Boolean(swipeRef.current?.locked && swipeRef.current.offset >= 48);
    swipeRef.current = null;
    setSwipeOffset(0);
    if (shouldReply) {
      onReply?.();
    }
  };

  const handleTouchCancel = () => {
    swipeRef.current = null;
    setSwipeOffset(0);
  };

  return (
    <div
      data-testid={testId}
      data-lindo-chat-own={isOwn ? "true" : "false"}
      data-lindo-chat-status={status}
      className={cn("flex flex-col w-full min-w-0", groupedWithPrevious ? "mt-1" : "mt-2.5", className)}
    >
      {dateSeparator && (
        <div className="flex items-center gap-3 my-2.5 px-2" role="separator" aria-label={dateSeparator}>
          <span
            aria-hidden="true"
            className="flex-1"
            style={{
              height: "var(--lindo-hairline-width)",
              backgroundColor: "var(--lindo-hairline-soft)",
            }}
          />
          <span
            className="lindo-text-caption whitespace-nowrap"
            style={{ color: "var(--lindo-ink-tertiary)" }}
          >
            {dateSeparator}
          </span>
          <span
            aria-hidden="true"
            className="flex-1"
            style={{
              height: "var(--lindo-hairline-width)",
              backgroundColor: "var(--lindo-hairline-soft)",
            }}
          />
        </div>
      )}

      <div
        onTouchStart={handleTouchStart}
        onTouchMove={handleTouchMove}
        onTouchEnd={handleTouchEnd}
        onTouchCancel={handleTouchCancel}
        className={cn(
          "group flex items-end gap-2 w-full min-w-0",
          isOwn ? "flex-row-reverse" : "flex-row"
        )}
        style={{
          transform: !reduceMotion && swipeOffset > 0 ? `translateX(-${swipeOffset}px)` : undefined,
          transition: !reduceMotion && swipeOffset === 0 ? "transform 150ms ease-out" : undefined,
        }}
      >
        {/* Leading avatar column for received messages */}
        {!isOwn && (
          <div className="shrink-0 self-start" style={{ width: "28px" }}>
            {!groupedWithPrevious &&
              (senderAvatar ? (
                <img
                  src={senderAvatar}
                  alt={senderName ?? "用户头像"}
                  className="object-cover block"
                  style={{
                    width: "28px",
                    height: "28px",
                    borderRadius: avatarRadius,
                    backgroundColor: "var(--lindo-subtle-surface)",
                  }}
                />
              ) : (
                <span
                  aria-hidden="true"
                  className="inline-flex items-center justify-center font-semibold"
                  style={{
                    width: "28px",
                    height: "28px",
                    fontSize: "12px",
                    borderRadius: avatarRadius,
                    backgroundColor: "var(--lindo-subtle-surface)",
                    color: "var(--lindo-ink-secondary)",
                    border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
                  }}
                >
                  {initial}
                </span>
              ))}
          </div>
        )}

        {/* Message column */}
        <div
          className={cn(
            "flex flex-col gap-1 min-w-0 max-w-[82%]",
            isOwn ? "items-end" : "items-start"
          )}
        >
          {!groupedWithPrevious && !isOwn && senderName && (
            <div className="flex items-baseline gap-2 px-0.5">
              <span
                className="lindo-text-caption font-medium truncate"
                style={{ color: "var(--lindo-ink-secondary)" }}
              >
                {senderName}
              </span>
            </div>
          )}

          <div
            className={cn(
              "flex items-center gap-1.5 min-w-0 max-w-full",
              isOwn ? "flex-row-reverse" : "flex-row"
            )}
          >
            {/* Borderless subtle-tinted bubble surface with Telegram-style inline bottom-right timestamp */}
            <div
              className="flex flex-col gap-1.5 px-3 py-2 min-w-0 break-words"
              style={{
                borderRadius: bubbleRadius,
                backgroundColor: isOwn
                  ? isLightweight
                    ? "var(--lindo-selected-row-bg)"
                    : "color-mix(in srgb, var(--lindo-accent) 15%, var(--lindo-subtle-surface))"
                  : "var(--lindo-subtle-surface)",
                color: isOwn ? "var(--lindo-ink-primary)" : "var(--lindo-ink-body)",
                border: isLightweight
                  ? "var(--lindo-hairline-width) solid var(--lindo-hairline)"
                  : "none",
              }}
            >
              {replyPreview &&
                (replyPreview.onJump ? (
                  <button
                    type="button"
                    onClick={replyPreview.onJump}
                    className="flex flex-col items-start gap-0.5 px-2 py-1 text-left w-full lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer"
                    style={{
                      backgroundColor: "var(--lindo-card-surface)",
                      border: "none",
                      borderLeft: "2.5px solid var(--lindo-accent)",
                      borderRadius: isLightweight
                        ? "0px"
                        : "0 var(--lindo-radius-xs) var(--lindo-radius-xs) 0",
                    }}
                  >
                    <span
                      className="lindo-text-caption font-medium truncate max-w-full"
                      style={{ color: "var(--lindo-accent)" }}
                    >
                      {replyPreview.authorName}
                    </span>
                    <span
                      className="lindo-text-caption truncate max-w-full"
                      style={{ color: "var(--lindo-ink-secondary)" }}
                    >
                      {replyPreview.excerpt}
                    </span>
                  </button>
                ) : (
                  <div
                    className="flex flex-col gap-0.5 px-2 py-1"
                    style={{
                      backgroundColor: "var(--lindo-card-surface)",
                      borderLeft: "2.5px solid var(--lindo-accent)",
                      borderRadius: isLightweight
                        ? "0px"
                        : "0 var(--lindo-radius-xs) var(--lindo-radius-xs) 0",
                    }}
                  >
                    <span
                      className="lindo-text-caption font-medium truncate"
                      style={{ color: "var(--lindo-accent)" }}
                    >
                      {replyPreview.authorName}
                    </span>
                    <span
                      className="lindo-text-caption truncate"
                      style={{ color: "var(--lindo-ink-secondary)" }}
                    >
                      {replyPreview.excerpt}
                    </span>
                  </div>
                ))}

              <div className="flex flex-wrap items-end justify-between gap-x-2 gap-y-0.5">
                <div className="lindo-text-sub leading-relaxed min-w-0">{children}</div>
                {timestamp && (
                  <span
                    className="ml-auto text-[10.5px] leading-none tabular-nums whitespace-nowrap shrink-0 pb-0.5"
                    style={{ color: "var(--lindo-ink-tertiary)" }}
                  >
                    {timestamp}
                  </span>
                )}
              </div>
            </div>

            {/* Sibling status & reply actions */}
            <div className="flex items-center gap-1 shrink-0">
              {status === "sending" && (
                <span aria-label="发送中" className="inline-flex items-center">
                  <LindoSpinner size={12} />
                </span>
              )}

              {status === "failed" &&
                (onRetry ? (
                  <button
                    type="button"
                    aria-label="发送失败，点击重试"
                    title="发送失败，点击重试"
                    onClick={onRetry}
                    className="inline-flex items-center gap-1 px-1.5 py-0.5 lindo-text-caption whitespace-nowrap lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer"
                    style={{
                      minHeight: "26px",
                      borderRadius: isLightweight ? "0px" : "var(--lindo-radius-xs)",
                      color: "var(--lindo-danger)",
                      backgroundColor: "var(--lindo-danger-bg)",
                      border: "var(--lindo-hairline-width) solid var(--lindo-danger-border)",
                    }}
                  >
                    <LindoIconSvg spec={AlertTriangleIcon} size={13} />
                    <span>重试</span>
                  </button>
                ) : (
                  <span
                    aria-label="发送失败"
                    className="inline-flex items-center"
                    style={{ color: "var(--lindo-danger)" }}
                  >
                    <LindoIconSvg spec={AlertTriangleIcon} size={14} />
                  </span>
                ))}

              {onReply && (
                <button
                  type="button"
                  aria-label="回复消息"
                  title="回复消息"
                  onClick={onReply}
                  className="inline-flex items-center justify-center w-7 h-7 opacity-80 sm:opacity-0 sm:group-hover:opacity-100 focus-visible:opacity-100 transition-opacity lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer"
                  style={{
                    borderRadius: isLightweight ? "0px" : "var(--lindo-radius-xs)",
                    color: "var(--lindo-ink-tertiary)",
                    backgroundColor: "transparent",
                    border: "none",
                  }}
                >
                  <LindoIconSvg spec={ReplyIcon} size={14} />
                </button>
              )}

              {actions}
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}
