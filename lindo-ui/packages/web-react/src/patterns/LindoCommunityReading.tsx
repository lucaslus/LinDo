import React, { useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { LindoListRow } from "../layout/LindoListRow";
import { useOverlayBehavior } from "../overlays/useOverlayBehavior";
import { LindoAvatar, type LindoAvatarFlair } from "../primitives/LindoAvatar";
import { LindoBadge } from "../primitives/LindoBadge";
import { LindoIconSvgButton } from "../primitives/LindoButtonCore";
import { LindoCategoryBadge, LindoTagChip } from "../primitives/LindoCommunityPrimitives";
import {
  BookmarkFilledIcon,
  BookmarkIcon,
  CheckCircleIcon,
  ChevronDownIcon,
  ChevronUpIcon,
  CloseIcon,
  CopyIcon,
  EyeIcon,
  HeartFilledIcon,
  HeartIcon,
  LockIcon,
  MessageCircleIcon,
  MoreHorizIcon,
  PinFilledIcon,
  ReplyIcon,
  ZoomInIcon,
  ZoomOutIcon,
} from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export interface LindoFloorReaction {
  readonly emoji: string;
  readonly count: number;
  readonly active?: boolean;
}

export interface LindoFloorActionBarProps {
  likeCount?: number;
  liked?: boolean;
  onToggleLike?: () => void;
  replyCount?: number;
  onReply?: () => void;
  /** Child replies toggle (matches real Lindo `PostFloorFooterBar.kt`'s `N 条回复 ⌄`). */
  childReplyCount?: number;
  childRepliesExpanded?: boolean;
  onToggleChildReplies?: () => void;
  bookmarked?: boolean;
  onToggleBookmark?: () => void;
  solved?: boolean;
  onCopy?: () => void;
  onMore?: () => void;
  reactions?: readonly LindoFloorReaction[];
  onToggleReaction?: (emoji: string) => void;
  extraActions?: React.ReactNode;
  className?: string;
}

/**
 * Floor footer action bar (`LD-FLOOR-BAR`) mirroring real Lindo `PostFloorFooterBar`:
 * Every individual button/reaction/toggle is optional and renders cleanly only when provided.
 */
export function LindoFloorActionBar({
  likeCount = 0,
  liked = false,
  onToggleLike,
  replyCount,
  onReply,
  childReplyCount,
  childRepliesExpanded = false,
  onToggleChildReplies,
  bookmarked = false,
  onToggleBookmark,
  solved = false,
  onCopy,
  onMore,
  reactions = [],
  onToggleReaction,
  extraActions,
  className,
}: LindoFloorActionBarProps): React.ReactElement {
  return (
    <div className={cn("flex flex-wrap items-center justify-between gap-2 pt-2", className)}>
      <div className="flex flex-wrap items-center gap-1.5 min-w-0">
        {solved && (
          <LindoBadge tone="success">
            <LindoIconSvg spec={CheckCircleIcon} size={12} />
            <span>已解答</span>
          </LindoBadge>
        )}
        {reactions.map((r) => {
          const baseStyle: React.CSSProperties = {
            borderRadius: "var(--lindo-radius-pill)",
            backgroundColor: r.active ? "var(--lindo-active-chip-bg)" : "var(--lindo-subtle-surface)",
            color: r.active ? "var(--lindo-active-chip-fg)" : "var(--lindo-ink-secondary)",
            border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
          };
          return onToggleReaction ? (
            <button
              key={r.emoji}
              type="button"
              aria-pressed={Boolean(r.active)}
              onClick={() => onToggleReaction(r.emoji)}
              className="inline-flex items-center gap-1 px-2 py-0.5 lindo-text-caption tabular-nums cursor-pointer lindo-interactive lindo-focus-ring"
              style={baseStyle}
            >
              <span>{r.emoji}</span>
              <span>{r.count}</span>
            </button>
          ) : (
            <span
              key={r.emoji}
              className="inline-flex items-center gap-1 px-2 py-0.5 lindo-text-caption tabular-nums"
              style={baseStyle}
            >
              <span>{r.emoji}</span>
              <span>{r.count}</span>
            </span>
          );
        })}
        {childReplyCount !== undefined && childReplyCount > 0 && onToggleChildReplies && (
          <button
            type="button"
            aria-expanded={childRepliesExpanded}
            onClick={onToggleChildReplies}
            className="inline-flex items-center gap-1 px-2 py-1 border-0 bg-transparent cursor-pointer whitespace-nowrap lindo-text-meta lindo-interactive lindo-focus-ring tabular-nums"
            style={{
              color: "var(--lindo-ink-secondary)",
              borderRadius: "var(--lindo-radius-xs)",
            }}
          >
            <span>{childReplyCount} 条回复</span>
            <LindoIconSvg spec={childRepliesExpanded ? ChevronUpIcon : ChevronDownIcon} size={13} />
          </button>
        )}
      </div>

      <div className="flex items-center gap-1 shrink-0">
        {onToggleLike && (
          <button
            type="button"
            aria-pressed={liked}
            aria-label={liked ? "取消点赞" : "点赞"}
            onClick={onToggleLike}
            className="inline-flex items-center gap-1 px-2 border-0 bg-transparent cursor-pointer lindo-interactive lindo-focus-ring lindo-touch-target lindo-text-meta tabular-nums"
            style={{
              minHeight: "32px",
              borderRadius: "var(--lindo-radius-xs)",
              color: liked ? "var(--lindo-like-fg)" : "var(--lindo-ink-secondary)",
            }}
          >
            <LindoIconSvg spec={liked ? HeartFilledIcon : HeartIcon} size={15} />
            {likeCount > 0 && <span>{likeCount}</span>}
          </button>
        )}

        {onToggleBookmark && (
          <LindoIconSvgButton
            iconSpec={bookmarked ? BookmarkFilledIcon : BookmarkIcon}
            label={bookmarked ? "取消书签" : "收藏书签"}
            size="sm"
            active={bookmarked}
            onClick={onToggleBookmark}
          />
        )}

        {onCopy && <LindoIconSvgButton iconSpec={CopyIcon} label="复制本楼" size="sm" onClick={onCopy} />}

        {onReply && (
          <button
            type="button"
            onClick={onReply}
            className="inline-flex items-center gap-1 px-2 border-0 bg-transparent cursor-pointer lindo-interactive lindo-focus-ring lindo-touch-target lindo-text-meta tabular-nums"
            style={{
              minHeight: "32px",
              borderRadius: "var(--lindo-radius-xs)",
              color: "var(--lindo-ink-secondary)",
            }}
          >
            <LindoIconSvg spec={ReplyIcon} size={15} />
            <span>{replyCount && replyCount > 0 ? replyCount : "回复"}</span>
          </button>
        )}

        {extraActions}
        {onMore && <LindoIconSvgButton iconSpec={MoreHorizIcon} label="更多操作" size="sm" onClick={onMore} />}
      </div>
    </div>
  );
}

export interface LindoTopicRowProps {
  title: string;
  authorName?: string;
  authorUsername?: string;
  authorAvatar?: string;
  authorPrimaryGroup?: string;
  authorFlair?: LindoAvatarFlair | React.ReactNode;
  /** Set `false` to hide the avatar column cleanly (e.g. compact pinned/history list). */
  showAvatar?: boolean;
  excerpt?: string;
  category?: string;
  categoryColor?: string;
  categoryIconKey?: string;
  categoryRestricted?: boolean;
  tags?: readonly string[];
  likes?: number;
  replies?: number;
  views?: string | number;
  timeAgo?: string;
  unread?: boolean;
  pinned?: boolean;
  solved?: boolean;
  closed?: boolean;
  selected?: boolean;
  compact?: boolean;
  showDivider?: boolean;
  onClick?: () => void;
  onSelectCategory?: () => void;
  onSelectTag?: (tag: string) => void;
}

/** Editorial TopicRow (`LD-TOPIC-ROW`) built on flat hairline LindoListRow + official CategoryBadge & TagChip. */
export function LindoTopicRow({
  title,
  authorName,
  authorUsername,
  authorAvatar,
  authorPrimaryGroup,
  authorFlair,
  showAvatar = true,
  excerpt,
  category,
  categoryColor,
  categoryIconKey,
  categoryRestricted,
  tags = [],
  likes,
  replies,
  views,
  timeAgo,
  unread = false,
  pinned = false,
  solved = false,
  closed = false,
  selected = false,
  compact = false,
  showDivider = true,
  onClick,
  onSelectCategory,
  onSelectTag,
}: LindoTopicRowProps): React.ReactElement {
  const hasMetaLeft = Boolean(authorName || timeAgo || category || tags.length > 0);
  const hasStats = likes !== undefined || replies !== undefined || views !== undefined;
  const hasFooter = hasMetaLeft || hasStats;

  return (
    <LindoListRow
      selected={selected}
      unread={unread}
      showDivider={showDivider}
      onClick={onClick}
      align={hasFooter || excerpt ? "start" : "center"}
      className={compact ? "py-2.5" : "py-3.5"}
      leading={
        showAvatar && authorName ? (
          <LindoAvatar
            name={authorName}
            username={authorUsername ?? authorName}
            src={authorAvatar}
            primaryGroupName={authorPrimaryGroup}
            flair={authorFlair}
            size={compact ? "sm" : "md"}
          />
        ) : undefined
      }
    >
      <div className={cn("flex flex-col min-w-0", (hasFooter || excerpt) && "gap-1")}>
        <div className="flex items-start gap-1.5 min-w-0">
          {pinned && (
            <LindoIconSvg
              spec={PinFilledIcon}
              size={13}
              className="mt-1 shrink-0"
              style={{ color: "var(--lindo-accent)" }}
            />
          )}
          {closed && (
            <LindoIconSvg
              spec={LockIcon}
              size={13}
              className="mt-1 shrink-0"
              style={{ color: "var(--lindo-ink-tertiary)" }}
            />
          )}
          {solved && (
            <LindoIconSvg
              spec={CheckCircleIcon}
              size={13}
              className="mt-1 shrink-0"
              style={{ color: "var(--lindo-success)" }}
            />
          )}
          <span
            className={cn(
              "flex-1 min-w-0",
              compact ? "lindo-text-body font-semibold" : "lindo-text-heading"
            )}
            style={{ color: "var(--lindo-ink-primary)" }}
          >
            {title}
          </span>
        </div>

        {excerpt && (
          <p className="m-0 lindo-text-meta line-clamp-2" style={{ color: "var(--lindo-ink-secondary)" }}>
            {excerpt}
          </p>
        )}

        {hasFooter && (
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div className="flex flex-wrap items-center gap-1.5 min-w-0">
              {category && (
                <LindoCategoryBadge
                  name={category}
                  color={categoryColor}
                  iconKey={categoryIconKey}
                  restricted={categoryRestricted}
                  size={compact ? "sm" : "md"}
                  onClick={
                    onSelectCategory
                      ? (e) => {
                          e.stopPropagation();
                          onSelectCategory();
                        }
                      : undefined
                  }
                />
              )}
              {tags.slice(0, 3).map((tag) => (
                <LindoTagChip
                  key={tag}
                  tag={tag}
                  compact={compact}
                  onClick={
                    onSelectTag
                      ? (e) => {
                          e.stopPropagation();
                          onSelectTag(tag);
                        }
                      : undefined
                  }
                />
              ))}
              {(authorName || timeAgo) && (
                <span className="lindo-text-meta truncate" style={{ color: "var(--lindo-ink-secondary)" }}>
                  {[authorName, timeAgo].filter(Boolean).join(" · ")}
                </span>
              )}
            </div>

            {hasStats && (
              <div
                className="inline-flex items-center gap-2.5 lindo-text-meta tabular-nums shrink-0"
                style={{ color: "var(--lindo-ink-tertiary)" }}
              >
                {likes !== undefined && (
                  <span className="inline-flex items-center gap-1">
                    <LindoIconSvg spec={HeartIcon} size={13} />
                    {likes}
                  </span>
                )}
                {replies !== undefined && (
                  <span className="inline-flex items-center gap-1">
                    <LindoIconSvg spec={MessageCircleIcon} size={13} />
                    {replies}
                  </span>
                )}
                {views !== undefined && (
                  <span className="inline-flex items-center gap-1">
                    <LindoIconSvg spec={EyeIcon} size={13} />
                    {views}
                  </span>
                )}
              </div>
            )}
          </div>
        )}
      </div>
    </LindoListRow>
  );
}

export interface LindoImageLightboxProps {
  open: boolean;
  src: string;
  alt?: string;
  onClose: () => void;
}

/** Clean dark-scrim ImageLightbox (`LD-LIGHTBOX`) with zoom controls, focus trap, scroll lock, and topmost Escape isolation. */
export function LindoImageLightbox({
  open,
  src,
  alt = "图片预览",
  onClose,
}: LindoImageLightboxProps): React.ReactElement | null {
  const [zoom, setZoom] = useState(1);
  const lightboxRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (open) setZoom(1);
  }, [open]);

  useOverlayBehavior({
    open,
    onClose,
    containerRef: lightboxRef,
    closeOnEscape: true,
  });

  if (!open || typeof document === "undefined") return null;

  return createPortal(
    <div
      ref={lightboxRef}
      tabIndex={-1}
      role="dialog"
      aria-modal="true"
      aria-label={alt}
      className="fixed inset-0 flex flex-col outline-none"
      style={{
        zIndex: "var(--lindo-z-lightbox)",
        backgroundColor: "var(--lindo-scrim-lightbox)",
      }}
      onMouseDown={(e) => {
        if (e.target === e.currentTarget) onClose();
      }}
    >
      <div className="flex items-center justify-end gap-1.5 p-3">
        <LindoIconSvgButton
          iconSpec={ZoomOutIcon}
          label="缩小"
          onClick={() => setZoom((z) => Math.max(0.5, Number((z - 0.25).toFixed(2))))}
          style={{ color: "#FFFFFF" }}
        />
        <span className="text-xs tabular-nums px-1.5" style={{ color: "rgba(255,255,255,0.78)" }}>
          {Math.round(zoom * 100)}%
        </span>
        <LindoIconSvgButton
          iconSpec={ZoomInIcon}
          label="放大"
          onClick={() => setZoom((z) => Math.min(3, Number((z + 0.25).toFixed(2))))}
          style={{ color: "#FFFFFF" }}
        />
        <LindoIconSvgButton iconSpec={CloseIcon} label="关闭预览" onClick={onClose} style={{ color: "#FFFFFF" }} />
      </div>
      <div
        className="flex-1 min-h-0 flex items-center justify-center p-6 overflow-auto"
        onMouseDown={(e) => {
          if (e.target === e.currentTarget) onClose();
        }}
      >
        <img
          src={src}
          alt={alt}
          className="max-w-full max-h-full object-contain select-none transition-transform duration-150"
          style={{ transform: `scale(${zoom})` }}
        />
      </div>
    </div>,
    document.body
  );
}
