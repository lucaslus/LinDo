import React, { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { LindoListRow } from "../layout/LindoListRow";
import { useOverlayBehavior } from "../overlays/useOverlayBehavior";
import { LindoAvatar, type LindoAvatarFlair } from "../primitives/LindoAvatar";
import { LindoBadge } from "../primitives/LindoBadge";
import { LindoButtonBase, LindoIconSvgButton } from "../primitives/LindoButtonCore";
import { LindoCategoryBadge, LindoTagChip } from "../primitives/LindoCommunityPrimitives";
import {
  AlertTriangleIcon,
  BellIcon,
  BookmarkFilledIcon,
  BookmarkIcon,
  CheckCircleIcon,
  ChevronDownIcon,
  ChevronLeftIcon,
  ChevronRightIcon,
  ChevronUpIcon,
  CloseIcon,
  CopyIcon,
  EyeIcon,
  EyeOffIcon,
  HeartFilledIcon,
  HeartIcon,
  LockIcon,
  MessageCircleIcon,
  MoreHorizIcon,
  PinFilledIcon,
  RefreshIcon,
  ReplyIcon,
  SmileIcon,
  ZoomInIcon,
  ZoomOutIcon,
} from "../tokens/iconSpecs";
import { cn, isImeComposing } from "../utils/cn";

export interface LindoFloorReaction {
  readonly emoji: string;
  readonly count: number;
  readonly active?: boolean;
}

export type LindoFloorActionBarSize = "default" | "compact";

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
  /** Optional copy format popover trigger replacing the plain `onCopy` icon button when provided. */
  copyMenuSlot?: React.ReactNode;
  onMore?: () => void;
  reactions?: readonly LindoFloorReaction[];
  onToggleReaction?: (emoji: string) => void;
  /** Optional custom glyph renderer for Discourse custom emoji reactions. */
  reactionGlyphContent?: (reaction: LindoFloorReaction) => React.ReactNode;
  /** Optional trigger button to open a reaction picker beside existing reactions. */
  onOpenReactionPicker?: () => void;
  extraActions?: React.ReactNode;
  /** `"compact"` uses a tighter 26px visual row for nested child replies while preserving 44px mobile touch targets. */
  size?: LindoFloorActionBarSize;
  testId?: string;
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
  copyMenuSlot,
  onMore,
  reactions = [],
  onToggleReaction,
  reactionGlyphContent,
  onOpenReactionPicker,
  extraActions,
  size = "default",
  testId,
  className,
}: LindoFloorActionBarProps): React.ReactElement {
  const isCompact = size === "compact";
  const actionMinHeight = isCompact ? "26px" : "32px";
  const iconSize = isCompact ? 13.5 : 15;

  return (
    <div
      data-testid={testId}
      data-lindo-floor-bar-size={size}
      className={cn(
        "flex flex-wrap items-center justify-between gap-2",
        isCompact ? "pt-1" : "pt-2",
        className
      )}
    >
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
          const glyph = reactionGlyphContent ? reactionGlyphContent(r) : <span>{r.emoji}</span>;
          return onToggleReaction ? (
            <button
              key={r.emoji}
              type="button"
              aria-pressed={Boolean(r.active)}
              onClick={() => onToggleReaction(r.emoji)}
              className="inline-flex items-center gap-1 px-2 py-0.5 lindo-text-caption tabular-nums cursor-pointer lindo-interactive lindo-focus-ring"
              style={baseStyle}
            >
              {glyph}
              <span>{r.count}</span>
            </button>
          ) : (
            <span
              key={r.emoji}
              className="inline-flex items-center gap-1 px-2 py-0.5 lindo-text-caption tabular-nums"
              style={baseStyle}
            >
              {glyph}
              <span>{r.count}</span>
            </span>
          );
        })}
        {onOpenReactionPicker && (
          <LindoIconSvgButton
            iconSpec={SmileIcon}
            label="添加表情回应"
            size="sm"
            onClick={onOpenReactionPicker}
            style={isCompact ? { minWidth: "26px", minHeight: "26px" } : undefined}
          />
        )}
        {childReplyCount !== undefined && childReplyCount > 0 && onToggleChildReplies && (
          <button
            type="button"
            aria-expanded={childRepliesExpanded}
            onClick={onToggleChildReplies}
            className="inline-flex items-center gap-1 px-2 py-1 border-0 bg-transparent cursor-pointer whitespace-nowrap lindo-text-meta lindo-interactive lindo-focus-ring tabular-nums"
            style={{
              minHeight: actionMinHeight,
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
              minHeight: actionMinHeight,
              borderRadius: "var(--lindo-radius-xs)",
              color: liked ? "var(--lindo-like-fg)" : "var(--lindo-ink-secondary)",
            }}
          >
            <LindoIconSvg spec={liked ? HeartFilledIcon : HeartIcon} size={iconSize} />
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
            style={isCompact ? { minWidth: "26px", minHeight: "26px" } : undefined}
          />
        )}

        {copyMenuSlot ? (
          copyMenuSlot
        ) : onCopy ? (
          <LindoIconSvgButton
            iconSpec={CopyIcon}
            label="复制本楼"
            size="sm"
            onClick={onCopy}
            style={isCompact ? { minWidth: "26px", minHeight: "26px" } : undefined}
          />
        ) : null}

        {onReply && (
          <button
            type="button"
            onClick={onReply}
            className="inline-flex items-center gap-1 px-2 border-0 bg-transparent cursor-pointer lindo-interactive lindo-focus-ring lindo-touch-target lindo-text-meta tabular-nums"
            style={{
              minHeight: actionMinHeight,
              borderRadius: "var(--lindo-radius-xs)",
              color: "var(--lindo-ink-secondary)",
            }}
          >
            <LindoIconSvg spec={ReplyIcon} size={iconSize} />
            <span>{replyCount && replyCount > 0 ? replyCount : "回复"}</span>
          </button>
        )}

        {extraActions}
        {onMore && (
          <LindoIconSvgButton
            iconSpec={MoreHorizIcon}
            label="更多操作"
            size="sm"
            onClick={onMore}
            style={isCompact ? { minWidth: "26px", minHeight: "26px" } : undefined}
          />
        )}
      </div>
    </div>
  );
}

export type LindoTopicWatchingLevel = "normal" | "tracking" | "watching" | "muted";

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
  /** Subtly lowers title ink to `inkSecondary` for already-read topics (distinct from `unread` background tint). */
  readDimmed?: boolean;
  bookmarked?: boolean;
  watchingLevel?: LindoTopicWatchingLevel;
  statusSlot?: React.ReactNode;
  pinned?: boolean;
  solved?: boolean;
  closed?: boolean;
  selected?: boolean;
  compact?: boolean;
  showDivider?: boolean;
  onClick?: () => void;
  onSelectCategory?: () => void;
  onSelectTag?: (tag: string) => void;
  testId?: string;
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
  readDimmed = false,
  bookmarked = false,
  watchingLevel,
  statusSlot,
  pinned = false,
  solved = false,
  closed = false,
  selected = false,
  compact = false,
  showDivider = true,
  onClick,
  onSelectCategory,
  onSelectTag,
  testId,
}: LindoTopicRowProps): React.ReactElement {
  const hasMetaLeft = Boolean(authorName || timeAgo || category || tags.length > 0);
  const hasStats = likes !== undefined || replies !== undefined || views !== undefined;
  const hasFooter = hasMetaLeft || hasStats;
  const hasNestedInteractive = Boolean(onSelectCategory || onSelectTag || statusSlot);
  const useNonButtonRow = Boolean(onClick && hasNestedInteractive);

  const handleContainerClick = useNonButtonRow
    ? (e: React.MouseEvent<HTMLDivElement>) => {
        const target = e.target as HTMLElement | null;
        if (target?.closest('button, a, input, [role="button"]')) return;
        onClick?.();
      }
    : undefined;

  const rowNode = (
    <LindoListRow
      selected={selected}
      unread={unread}
      showDivider={showDivider}
      onClick={useNonButtonRow ? undefined : onClick}
      testId={testId}
      align={hasFooter || excerpt ? "start" : "center"}
      className={cn(
        compact ? "py-2.5" : "py-3.5",
        useNonButtonRow && "cursor-pointer lindo-interactive"
      )}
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
      <div
        data-lindo-read-dimmed={readDimmed ? "true" : undefined}
        className={cn("flex flex-col min-w-0", (hasFooter || excerpt) && "gap-1")}
      >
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
          {bookmarked && (
            <LindoIconSvg
              spec={BookmarkFilledIcon}
              size={13}
              label="已收藏"
              className="mt-1 shrink-0"
              style={{ color: "var(--lindo-accent)" }}
            />
          )}
          {watchingLevel === "watching" && (
            <LindoIconSvg
              spec={BellIcon}
              size={13}
              label="关注中"
              className="mt-1 shrink-0"
              style={{ color: "var(--lindo-accent)" }}
            />
          )}
          {watchingLevel === "tracking" && (
            <LindoIconSvg
              spec={BellIcon}
              size={13}
              label="追踪中"
              className="mt-1 shrink-0"
              style={{ color: "var(--lindo-ink-tertiary)" }}
            />
          )}
          {watchingLevel === "muted" && (
            <LindoIconSvg
              spec={EyeOffIcon}
              size={13}
              label="已免打扰"
              className="mt-1 shrink-0"
              style={{ color: "var(--lindo-ink-tertiary)" }}
            />
          )}
          {statusSlot && <span className="mt-0.5 shrink-0 inline-flex items-center">{statusSlot}</span>}
          {useNonButtonRow ? (
            <button
              type="button"
              aria-current={selected ? "true" : undefined}
              onClick={onClick}
              className={cn(
                "flex-1 min-w-0 text-left border-0 bg-transparent p-0 cursor-pointer lindo-focus-ring",
                compact ? "lindo-text-body font-semibold" : "lindo-text-heading"
              )}
              style={{
                color: readDimmed ? "var(--lindo-ink-secondary)" : "var(--lindo-ink-primary)",
                borderRadius: "var(--lindo-radius-xs)",
              }}
            >
              {title}
            </button>
          ) : (
            <span
              className={cn(
                "flex-1 min-w-0",
                compact ? "lindo-text-body font-semibold" : "lindo-text-heading"
              )}
              style={{ color: readDimmed ? "var(--lindo-ink-secondary)" : "var(--lindo-ink-primary)" }}
            >
              {title}
            </span>
          )}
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

  if (useNonButtonRow) {
    return <div onClick={handleContainerClick}>{rowNode}</div>;
  }

  return rowNode;
}

export interface LindoLightboxImage {
  readonly src: string;
  readonly alt?: string;
  readonly caption?: string;
}

export interface LindoImageLightboxProps {
  open: boolean;
  /** Single image source (used when `images` is omitted or empty). */
  src?: string;
  alt?: string;
  /** Optional multi-image gallery array. */
  images?: readonly LindoLightboxImage[];
  initialIndex?: number;
  onIndexChange?: (index: number) => void;
  /** Optional custom top-bar actions (copy / save / open externally). */
  actions?: React.ReactNode;
  failed?: boolean;
  onRetry?: () => void;
  onClose: () => void;
  testId?: string;
}

/**
 * Multi-image dark-scrim ImageLightbox (`LD-LIGHTBOX`):
 * - Supports single `src` or multi-image `images[]` with prev/next navigation & `1 / N` counter
 * - Keyboard `ArrowLeft`/`ArrowRight`/`+`/`-`/`0` (reset) + double-click zoom toggle + drag-to-pan when zoomed
 * - Failed load state with retry CTA, custom `actions` slot, LIFO Escape stack, focus trap & scroll lock
 */
export function LindoImageLightbox({
  open,
  src,
  alt = "图片预览",
  images,
  initialIndex = 0,
  onIndexChange,
  actions,
  failed = false,
  onRetry,
  onClose,
  testId,
}: LindoImageLightboxProps): React.ReactElement | null {
  const gallery = useMemo<readonly LindoLightboxImage[]>(() => {
    if (images && images.length > 0) return images;
    if (src) return [{ src, alt }];
    return [];
  }, [images, src, alt]);

  const clampIdx = useCallback(
    (i: number) => (gallery.length === 0 ? 0 : Math.max(0, Math.min(gallery.length - 1, i))),
    [gallery.length]
  );

  const { reduceMotion } = useLindoTheme();
  const [index, setIndex] = useState(() => clampIdx(initialIndex));
  const [zoom, setZoom] = useState(1);
  const [pan, setPan] = useState({ x: 0, y: 0 });
  const [isDragging, setIsDragging] = useState(false);
  const [imgLoadError, setImgLoadError] = useState(false);
  const [retryToken, setRetryToken] = useState(0);
  const dragRef = useRef<{ active: boolean; startX: number; startY: number; baseX: number; baseY: number }>({
    active: false,
    startX: 0,
    startY: 0,
    baseX: 0,
    baseY: 0,
  });
  const lightboxRef = useRef<HTMLDivElement>(null);

  const current = gallery[clampIdx(index)];
  const currentSrc = current?.src ?? "";
  const currentAlt = current?.alt ?? alt;

  useEffect(() => {
    if (open) {
      setIndex(clampIdx(initialIndex));
      setZoom(1);
      setPan({ x: 0, y: 0 });
      setIsDragging(false);
      setImgLoadError(false);
    }
  }, [open, initialIndex, clampIdx]);

  useEffect(() => {
    setZoom(1);
    setPan({ x: 0, y: 0 });
    setIsDragging(false);
    setImgLoadError(false);
  }, [currentSrc]);

  const stepIndex = useCallback(
    (delta: -1 | 1) => {
      if (gallery.length <= 1) return;
      setIndex((prev) => {
        const next = (prev + delta + gallery.length) % gallery.length;
        onIndexChange?.(next);
        return next;
      });
    },
    [gallery.length, onIndexChange]
  );

  const zoomIn = useCallback(() => {
    setZoom((z) => Math.min(4, Number((z + 0.25).toFixed(2))));
  }, []);

  const zoomOut = useCallback(() => {
    setZoom((z) => {
      const next = Math.max(0.5, Number((z - 0.25).toFixed(2)));
      if (next <= 1) setPan({ x: 0, y: 0 });
      return next;
    });
  }, []);

  const resetZoom = useCallback(() => {
    setZoom(1);
    setPan({ x: 0, y: 0 });
  }, []);

  useEffect(() => {
    if (!open || typeof window === "undefined") return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (isImeComposing(e) || e.metaKey || e.ctrlKey || e.altKey) return;
      const target = e.target as HTMLElement | null;
      if (
        target &&
        (target.tagName === "INPUT" ||
          target.tagName === "TEXTAREA" ||
          target.tagName === "SELECT" ||
          target.isContentEditable)
      ) {
        return;
      }
      const lb = lightboxRef.current;
      const active = document.activeElement;
      if (
        lb &&
        active &&
        active !== document.body &&
        active !== document.documentElement &&
        !lb.contains(active)
      ) {
        return;
      }
      if (e.key === "ArrowLeft" && gallery.length > 1) {
        e.preventDefault();
        stepIndex(-1);
      } else if (e.key === "ArrowRight" && gallery.length > 1) {
        e.preventDefault();
        stepIndex(1);
      } else if (e.key === "+" || e.key === "=") {
        e.preventDefault();
        zoomIn();
      } else if (e.key === "-") {
        e.preventDefault();
        zoomOut();
      } else if (e.key === "0") {
        e.preventDefault();
        resetZoom();
      }
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [open, gallery.length, stepIndex, zoomIn, zoomOut, resetZoom]);

  useEffect(() => {
    if (!open || typeof window === "undefined") return;
    const stopDrag = () => {
      if (dragRef.current.active) {
        dragRef.current.active = false;
        setIsDragging(false);
      }
    };
    window.addEventListener("mouseup", stopDrag);
    return () => {
      window.removeEventListener("mouseup", stopDrag);
      dragRef.current.active = false;
      setIsDragging(false);
    };
  }, [open]);

  useOverlayBehavior({
    open,
    onClose,
    containerRef: lightboxRef,
    closeOnEscape: true,
  });

  if (!open || typeof document === "undefined") return null;

  const isFailed = failed || imgLoadError;

  return createPortal(
    <div
      ref={lightboxRef}
      tabIndex={-1}
      role="dialog"
      aria-modal="true"
      aria-label={currentAlt}
      data-testid={testId}
      data-lindo-lightbox="true"
      className="fixed inset-0 flex flex-col outline-none select-none"
      style={{
        zIndex: "var(--lindo-z-lightbox)",
        backgroundColor: "var(--lindo-scrim-lightbox)",
      }}
      onMouseDown={(e) => {
        if (e.target === e.currentTarget) onClose();
      }}
      onMouseMove={(e) => {
        if (!dragRef.current.active) return;
        setPan({
          x: dragRef.current.baseX + (e.clientX - dragRef.current.startX),
          y: dragRef.current.baseY + (e.clientY - dragRef.current.startY),
        });
      }}
    >
      <div className="flex items-center justify-between gap-2 p-3 shrink-0">
        <div className="flex items-center gap-2 min-w-0">
          {gallery.length > 1 && (
            <span
              data-lindo-lightbox-counter="true"
              className="text-xs font-medium tabular-nums px-2 py-0.5"
              style={{
                color: "rgba(255,255,255,0.86)",
                backgroundColor: "rgba(255,255,255,0.1)",
                borderRadius: "var(--lindo-radius-pill)",
              }}
            >
              {clampIdx(index) + 1} / {gallery.length}
            </span>
          )}
        </div>

        <div className="flex items-center gap-1.5 shrink-0">
          {actions}
          <LindoIconSvgButton
            iconSpec={ZoomOutIcon}
            label="缩小"
            onClick={zoomOut}
            style={{ color: "#FFFFFF" }}
          />
          <button
            type="button"
            aria-label="重置缩放"
            title="重置为 100%"
            onClick={resetZoom}
            className="text-xs tabular-nums px-1.5 py-1 border-0 bg-transparent cursor-pointer lindo-focus-ring"
            style={{ color: "rgba(255,255,255,0.82)", borderRadius: "var(--lindo-radius-xs)" }}
          >
            {Math.round(zoom * 100)}%
          </button>
          <LindoIconSvgButton
            iconSpec={ZoomInIcon}
            label="放大"
            onClick={zoomIn}
            style={{ color: "#FFFFFF" }}
          />
          <LindoIconSvgButton iconSpec={CloseIcon} label="关闭预览" onClick={onClose} style={{ color: "#FFFFFF" }} />
        </div>
      </div>

      <div
        className="relative flex-1 min-h-0 flex items-center justify-center p-6 overflow-hidden"
        onMouseDown={(e) => {
          if (e.target === e.currentTarget) onClose();
        }}
      >
        {gallery.length > 1 && (
          <LindoIconSvgButton
            iconSpec={ChevronLeftIcon}
            label="上一张"
            onClick={() => stepIndex(-1)}
            className="absolute left-3 z-10"
            style={{
              color: "#FFFFFF",
              backgroundColor: "rgba(0,0,0,0.45)",
              borderRadius: "var(--lindo-radius-pill)",
            }}
          />
        )}

        {isFailed ? (
          <div
            role="alert"
            className="flex flex-col items-center gap-3 px-6 py-5 text-center"
            style={{
              backgroundColor: "var(--lindo-elevated-surface)",
              border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
              borderRadius: "var(--lindo-radius-md)",
            }}
          >
            <LindoIconSvg spec={AlertTriangleIcon} size={22} style={{ color: "var(--lindo-ink-tertiary)" }} />
            <span className="lindo-text-sub font-medium" style={{ color: "var(--lindo-ink-primary)" }}>
              图片加载失败
            </span>
            <LindoButtonBase
              size="sm"
              variant="tonal"
              leadingNode={<LindoIconSvg spec={RefreshIcon} size={14} />}
              onClick={() => {
                setImgLoadError(false);
                setRetryToken((n) => n + 1);
                onRetry?.();
              }}
            >
              重新加载
            </LindoButtonBase>
          </div>
        ) : currentSrc ? (
          <img
            key={`${currentSrc}_${retryToken}`}
            src={currentSrc}
            alt={currentAlt}
            draggable={false}
            onError={() => setImgLoadError(true)}
            onDoubleClick={() => {
              if (zoom > 1) {
                resetZoom();
              } else {
                setZoom(2);
                setPan({ x: 0, y: 0 });
              }
            }}
            onMouseDown={(e) => {
              if (zoom <= 1) return;
              e.preventDefault();
              e.stopPropagation();
              dragRef.current = {
                active: true,
                startX: e.clientX,
                startY: e.clientY,
                baseX: pan.x,
                baseY: pan.y,
              };
              setIsDragging(true);
            }}
            data-lindo-lightbox-dragging={isDragging ? "true" : "false"}
            className={cn(
              "max-w-full max-h-full object-contain select-none",
              !isDragging && !reduceMotion && "transition-transform duration-150",
              zoom > 1 ? "cursor-grab active:cursor-grabbing" : "cursor-zoom-in"
            )}
            style={{ transform: `translate(${pan.x}px, ${pan.y}px) scale(${zoom})` }}
          />
        ) : null}

        {gallery.length > 1 && (
          <LindoIconSvgButton
            iconSpec={ChevronRightIcon}
            label="下一张"
            onClick={() => stepIndex(1)}
            className="absolute right-3 z-10"
            style={{
              color: "#FFFFFF",
              backgroundColor: "rgba(0,0,0,0.45)",
              borderRadius: "var(--lindo-radius-pill)",
            }}
          />
        )}
      </div>

      {current?.caption && (
        <div
          className="px-4 py-2.5 text-center lindo-text-caption shrink-0"
          style={{ color: "rgba(255,255,255,0.82)" }}
        >
          {current.caption}
        </div>
      )}
    </div>,
    document.body
  );
}
