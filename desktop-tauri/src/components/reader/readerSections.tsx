// @contract
// Owned state:    local inline reply draft / emoji / lazy loader UI state
// Inputs/Events:  middleGapsByNextPost, createReplyFetchQueue, LazyReaderLoad, ExactFloorTime, ToolbarTopicTitle
// Forbidden:      owning topic session state or permanent transform on parent split wrapper
// Log tag:        [desktop.reader.sections]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/liveTopicReplies.test.ts

import React,{ useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { TopicTitleText, resolvePlainTopicTitle } from "../TopicTitleText";
import { detectBase64SnippetsFromHtml, type DetectedBase64Snippet } from "../../lib/base64Text";
import { copyTextSafely } from "../../lib/clipboard";
import { classifyBoostSubmitFailure, sendPostBoost } from "../../lib/posts/api";
import { SiteError } from "../../lib/session/desktopSessionContext";
import {
prepareCookedHtml
} from "../../lib/cooked";
import { detachQuoteImages, observeCookedForumImages, useForumImageSrc } from "../../lib/forumMedia";
import type { GuestTarget } from "../../lib/guestAndLinks";
import { isImeComposingEvent } from "../../lib/imeGuard";
import {
computeBoostStats,
formatPostTime
} from "../../lib/palette";
import { observeCookedRichContent } from "../../lib/richDecorators";
import type {
ComposerLaunchRequest,
CustomEmojiItem,
EchRoutingModePref,
GrantedBadge,
PostItemModel,
ReaderFontFamily,
ReaderPaperMode,
ReaderWidthMode,
TopicDetailModel,
TopicSummary,
UserPreferences,
UserProfile
} from "../../lib/types";
import {
LinDoIcons
} from "../LinDoIcons";
import { MascotIllustration } from "../MascotIllustration";

import {
type InlineReplyJumpTarget
} from "../../lib/postReplyJump";
import { SiteEmojiPicker } from "../SiteEmojiPicker";


export interface TopicReaderPaneProps {
  expandFloorRepliesByDefault?: boolean;
  flatPostStreamLayout?: boolean;
  verticalFloorScrubber?: boolean;
  quickImmersiveReader?: boolean;
  defaultImmersiveReader?: boolean;
  quickSilentBookmark?: boolean;
  showPostSignatures?: boolean;
  playAnimatedSignatures?: boolean;
  showExactPostTime?: boolean;
  compactAdjacentReplyQuote?: boolean;
  onViewportScroll?: (topicId: number, scrollTop: number) => void;
  resumeScrollTop?: number;
  onViewportFloor?: (topicId: number, floor: number, regular: boolean, explicit?: boolean) => void;
  pauseLiveUpdates?: boolean;
  pauseReaderTracking?: boolean;
  summary: TopicSummary | null;
  detail: TopicDetailModel | null;
  isLoading: boolean;
  isFilterSwitching?: boolean;
  filterSettledNonce?: number;
  errorMessage: string | null;
  errorIsChallenge429?: boolean;
  retryAt?: number;
  targetFloor: number | null;
  highlightTargetFloor?: boolean;
  focusTargetFooter?: boolean;
  targetJumpNonce: number;
  targetInlineReply?: InlineReplyJumpTarget | null;
  onlyOpFilter: boolean;
  onlyMeFilter?: boolean;
  summaryFilter?: boolean;
  isAuthorized: boolean;
  currentUser: UserProfile | null;
  confirmedReadFloor?: number;
  showBackButton: boolean;
  canGoBackHistory?: boolean;
  previousTopicTitle?: string | null;
  onGoBackHistory?: () => void;
  feedCollapsed?: boolean;
  onToggleFeedCollapse?: () => void;
  hideQuickReplyBar?: boolean;
  emptyPlaceholderText?: string;
  onBack: () => void;
  onCloseTopic?: () => void;
  onRefresh: (opts?: {
    currentFloor?: number;
    inPlace?: boolean;
  }) => Promise<{ addedReplies?: number; error?: string } | void> | void;
  onToggleOnlyOp: () => void;
  onToggleOnlyMe?: () => void;
  onToggleSummaryFilter?: () => void;
  onAppendPosts: (posts: PostItemModel[], position: "before" | "after" | "replace") => void;
  onUpdateDetail?: (updater: (prev: TopicDetailModel) => TopicDetailModel) => void;
  onRemovePost?: (postId: number, parentFloor?: number) => void;
  onOpenComposer: (req: ComposerLaunchRequest) => void;
  onInspectUser: (username: string) => void;
  onInspectBadge?: (badge: GrantedBadge) => void;
  onOpenImageLightbox: (src: string, gallery?: { images: string[]; index: number }) => void;
  onNavigateTopicLink: (topicId: number, postNumber?: number, title?: string, fromFloor?: number) => void;
  onSelectCategory?: (categoryId?: number, slug?: string) => void;
  onSelectTag?: (tag: string) => void;
  onOpenInAppUrl?: (url: string, opts?: { compact?: boolean; appTitle?: string; forceInApp?: boolean }) => void;
  openExternalLinksInAppWindow?: boolean;
  onPmArchiveChanged?: () => void;
  onRequestGuestLogin: (title: string, subtitle: string, target?: GuestTarget) => void;
  onTriggerVerify: () => void;
  echRoutingMode?: UserPreferences["echRoutingMode"];
  onSwitchNetworkMode?: (nextMode: EchRoutingModePref) => Promise<void> | void;
  isPinned?: boolean;
  onTogglePin?: () => void;
  cfAttentionNeeded?: boolean;
  onDismissCfAttention?: () => void;
  onFloorSeen: (topicId: number, floor: number) => void;
  winCaptionInset?: boolean;
  allowFindShortcut?: boolean;
  isWideReader?: boolean;
  readerFontFamily?: ReaderFontFamily;
  readerFontStep?: number;
  readerWidthMode?: ReaderWidthMode;
  readerPaperMode?: ReaderPaperMode;
  onUpdateReaderTypography?: (patch: {
    readerFontFamily?: ReaderFontFamily;
    readerFontStep?: number;
    readerWidthMode?: ReaderWidthMode;
    readerPaperMode?: ReaderPaperMode;
  }) => void;
}

export const REACTION_LABEL_MAP: Record<string, string> = {
  heart: "赞",
  "+1": "支持",
  laughing: "欢乐",
  open_mouth: "惊讶",
  clap: "鼓掌",
  confetti_ball: "庆祝",
  hugs: "抱抱",
  distorted_face: "融化",
};

export const REACTION_EMOJI_MAP: Record<string, string> = {
  heart: "❤️",
  "+1": "👍",
  thumbsup: "👍",
  "-1": "👎",
  laughing: "😆",
  joy: "😂",
  rofl: "🤣",
  open_mouth: "😮",
  clap: "👏",
  confetti_ball: "🎉",
  tada: "🎉",
  hugs: "🤗",
  distorted_face: "🫠",
  saluting_face: "🫡",
  rocket: "🚀",
  fire: "🔥",
  sparkles: "✨",
  "100": "💯",
  pray: "🙏",
  eyes: "👀",
  thinking: "🤔",
  sob: "😭",
};

export const BOOST_QUICK_EMOJIS = [
  "🚀",
  "🎉",
  "👍",
  "❤️",
  "🔥",
  "👏",
  "😂",
  "🤣",
  "😮",
  "🤗",
  "🫠",
  "🫡",
  "✨",
  "💯",
  "🙏",
  "💡",
];

export const BOOST_QUICK_PHRASES = [
  "✋ 俺也一样",
  "🚀 前排支持",
  "🎉 感谢分享",
  "🔥 太强了",
  "❤️ 学到了",
  "🫡 瑞思拜",
];

/** Missing IDs between loaded floors. Leading and trailing pages have their own loaders. */
export function middleGapsByNextPost(stream: number[], posts: PostItemModel[], omitted: Set<number>) {
  const positions = new Map(stream.map((id, index) => [id, index]));
  const gaps = new Map<number, number[]>();
  for (let i = 1; i < posts.length; i++) {
    const before = positions.get(posts[i - 1].id);
    const after = positions.get(posts[i].id);
    if (before === undefined || after === undefined || after <= before + 1) continue;
    const ids = stream.slice(before + 1, after).filter(id => !omitted.has(id));
    if (ids.length) gaps.set(posts[i].id, ids);
  }
  return gaps;
}

export function mergeInlineReplies(local: PostItemModel[], fetched?: PostItemModel[]): PostItemModel[] {
  if (!fetched?.length) return local;
  const byId = new Map(fetched.map(reply => [reply.id, reply]));
  for (const reply of local) {
    const prev = byId.get(reply.id);
    byId.set(
      reply.id,
      prev
        ? {
            ...prev,
            ...reply,
            canEdit: Boolean(reply.canEdit || prev.canEdit),
            canDelete: Boolean(reply.canDelete || prev.canDelete),
          }
        : reply
    );
  }
  return [...byId.values()].sort((a, b) => a.postNumber - b.postNumber);
}

/** Load when this part of the reader reaches the viewport. A failed read waits for a user retry. */
export interface QueuedReplyTask {
  isActive: () => boolean;
  run: () => Promise<void>;
  resolve: () => void;
  reject: (err: unknown) => void;
}

export function createReplyFetchQueue() {
  let running = false;
  const queue: QueuedReplyTask[] = [];

  const pump = () => {
    if (running) return;
    while (queue.length > 0) {
      const next = queue.shift()!;
      if (!next.isActive()) {
        next.resolve();
        continue;
      }
      running = true;
      void next
        .run()
        .then(next.resolve, next.reject)
        .finally(() => {
          running = false;
          pump();
        });
      return;
    }
  };

  return {
    enqueue(isActive: () => boolean, run: () => Promise<void>): Promise<void> {
      if (!isActive()) return Promise.resolve();
      return new Promise<void>((resolve, reject) => {
        queue.push({ isActive, run, resolve, reject });
        pump();
      });
    },
    cancelPending(): void {
      while (queue.length > 0) {
        const dropped = queue.shift()!;
        dropped.resolve();
      }
    },
  };
}

// Mount the indicator only for a visible wait. Fetches and intersection checks run immediately.
export function ReaderLoadingHint({ children }: { children: React.ReactNode }) {
  const [visible, setVisible] = useState(false);
  useEffect(() => {
    const timer = window.setTimeout(() => setVisible(true), 140);
    return () => window.clearTimeout(timer);
  }, []);
  return visible ? <>{children}</> : null;
}

export function LazyReaderLoad({ label, load, onScrollUp = false }: {
  label: string;
  load: (element: HTMLElement, isCurrent: () => boolean) => Promise<boolean | void>;
  onScrollUp?: boolean;
}) {
  const ref = useRef<HTMLDivElement>(null);
  const latestLoad = useRef(load);
  latestLoad.current = load;
  const [state, setState] = useState<"waiting" | "loading" | "done" | "failed">("waiting");
  const [error, setError] = useState("");
  const [attempt, setAttempt] = useState(0);
  const [rearm, setRearm] = useState(0);
  useLayoutEffect(() => {
    const element = ref.current;
    if (!element) return;
    const root = element.closest<HTMLElement>(".lindo-reader-scroll");
    let current = true;
    let started = false;
    const start = () => {
      if (!current || started) return;
      started = true;
      setState("loading");
      void latestLoad.current(element, () => current).then(
        (result) => {
          if (!current) return;
          if (result === false) {
            setState("waiting");
            setRearm((n) => n + 1);
          } else {
            setState("done");
          }
        },
        reason => {
          if (!current) return;
          setError(reason instanceof Error && reason.message ? reason.message : label + "加载失败");
          setState("failed");
        }
      );
    };
    const check = () => {
      if (started || !root || !root.clientHeight) return;
      const bounds = root.getBoundingClientRect();
      const row = element.getBoundingClientRect();
      const margin = onScrollUp ? 520 : 160;
      if (row.top < bounds.bottom + margin && row.bottom > bounds.top - margin) start();
    };
    if (attempt > 0) {
      start();
      return () => { current = false; };
    }
    if (onScrollUp && root) {
      let previousTop = root.scrollTop;
      let touchY = 0;
      let lastCheckAt = -Infinity;
      const scheduleCheck = () => {
        if (started) return;
        // Cheap scrollTop pre-gate avoids 240Hz synchronous getBoundingClientRect() when far down a long topic.
        if (root.scrollTop > 900) return;
        const now = typeof performance !== "undefined" ? performance.now() : Date.now();
        if (now - lastCheckAt < 60 && root.scrollTop > 2) return;
        lastCheckAt = now;
        check();
      };
      const scroll = () => {
        if (root.scrollTop < previousTop) scheduleCheck();
        previousTop = root.scrollTop;
      };
      // At the very top a wheel or touch gesture can arrive without a scroll event.
      const wheel = (e: WheelEvent) => { if (!e.ctrlKey && e.deltaY < 0) scheduleCheck(); };
      const touchStart = (e: TouchEvent) => { touchY = e.touches[0]?.clientY ?? 0; };
      const touchMove = (e: TouchEvent) => {
        const y = e.touches[0]?.clientY ?? touchY;
        if (e.touches.length === 1 && y > touchY) scheduleCheck();
        touchY = y;
      };
      root.addEventListener("scroll", scroll, { passive: true });
      root.addEventListener("wheel", wheel, { passive: true });
      root.addEventListener("touchstart", touchStart, { passive: true });
      root.addEventListener("touchmove", touchMove, { passive: true });
      return () => {
        current = false;
        root.removeEventListener("scroll", scroll);
        root.removeEventListener("wheel", wheel);
        root.removeEventListener("touchstart", touchStart);
        root.removeEventListener("touchmove", touchMove);
      };
    }
    if (typeof IntersectionObserver !== "undefined") {
      const observer = new IntersectionObserver(entries => {
        if (entries.some(entry => entry.isIntersecting)) {
          observer.disconnect();
          start();
        }
      }, { root, rootMargin: "160px 0px" });
      observer.observe(element);
      return () => { current = false; observer.disconnect(); };
    }
    check();
    root?.addEventListener("scroll", check, { passive: true });
    window.addEventListener("resize", check);
    return () => {
      current = false;
      root?.removeEventListener("scroll", check);
      window.removeEventListener("resize", check);
    };
  }, [attempt, rearm, label, onScrollUp]);
  return (
    <div ref={ref} className={`relative text-center text-[12px] ${onScrollUp ? "min-h-px" : "min-h-11"}`} style={{ color: "var(--ink-secondary)" }}>
      {onScrollUp && state === "waiting" && <button type="button" className="sr-only focus:not-sr-only" onClick={() => setAttempt(n => n + 1)}>加载{label}</button>}
      {state === "loading" && (
        <ReaderLoadingHint>
          <span
            role="status"
            aria-label={`正在加载${label}`}
            data-lazy-reader-loading={label}
            className={`pointer-events-none absolute inset-x-0 flex items-center justify-center gap-1.5 whitespace-nowrap ${onScrollUp ? "bottom-0 py-1.5" : "inset-y-0"}`}
          >
            <MascotIllustration pose="waiting" sizePx={20} />
            <span>加载中</span>
          </span>
        </ReaderLoadingHint>
      )}
      {state === "failed" && <button type="button" onClick={() => { setState("waiting"); setAttempt(n => n + 1); }}>{error} · 点击重试</button>}
    </div>
  );
}

export function resolveReactionFallbackImg(
  reactionId: string,
  customMap?: Record<string, string>
): string {
  const clean = reactionId.trim().replace(/^:|:$/g, "").toLowerCase();
  if (customMap && customMap[clean]) {
    return customMap[clean];
  }
  const normalized = ["+1", "thumbsup", "thumb_up"].includes(clean)
    ? "+1"
    : ["-1", "thumbsdown"].includes(clean)
      ? "-1"
      : clean;
  return `https://cdn.ldstatic.com/images/emoji/twemoji/${normalized}.png?v=12`;
}

export const NOTIFICATION_LEVELS: Array<{ level: number; label: string; desc: string }> = [
  { level: 3, label: "关注", desc: "每条新回复均通知" },
  { level: 2, label: "跟踪", desc: "显示新回复数量" },
  { level: 1, label: "常规", desc: "仅被 @ 或回复时通知" },
  { level: 0, label: "免扰", desc: "屏蔽此话题通知" },
];

export const BoostInlineComposer = React.memo<{
  post: PostItemModel;
  topicId?: number;
  siteCustomEmojis: CustomEmojiItem[];
  onEnsureSiteEmojis: () => void;
  onAppendPosts: (posts: PostItemModel[], position: "before" | "after") => void;
  onRefresh: () => void;
  onShowToast: (msg: string) => void;
  onClose: () => void;
}>(function BoostInlineComposer({
  post,
  topicId,
  siteCustomEmojis,
  onEnsureSiteEmojis,
  onAppendPosts,
  onRefresh,
  onShowToast,
  onClose,
}) {
  const [draftText, setDraftText] = useState("");
  const [emojiOpen, setEmojiOpen] = useState(false);
  const [submitting, setSubmitting] = useState(false);

  const boostStats = computeBoostStats(draftText);
  const counterOverLimit = boostStats.exceedsLength || boostStats.exceedsEmojiLimit;
  const canSendNow = boostStats.canSubmit && !submitting;

  const submitBoostNow = async (rawText: string) => {
    const stats = computeBoostStats(rawText);
    if (!stats.canSubmit || submitting) return;
    setSubmitting(true);
    try {
      const created = await sendPostBoost(
        post.id,
        rawText.trim(),
        topicId && topicId > 0 ? { topicId } : undefined
      );
      if (created) {
        onAppendPosts(
          [
            {
              ...post,
              boosts: [...post.boosts, created],
              canBoost: false,
              hasBoostsField: true,
              hasCanBoostField: true,
            },
          ],
          "after"
        );
      } else {
        onRefresh();
      }
      setDraftText("");
      setEmojiOpen(false);
      onClose();
    } catch (err: any) {
      if (err instanceof SiteError && err.isVerification) {
        // User dismissed the already-presented compact security card
      } else {
        const classified = classifyBoostSubmitFailure(err);
        if (classified.disableCanBoost) {
          onAppendPosts(
            [
              {
                ...post,
                canBoost: false,
                hasCanBoostField: true,
              },
            ],
            "after"
          );
          setEmojiOpen(false);
          onClose();
        }
        onShowToast(classified.message);
      }
    } finally {
      setSubmitting(false);
    }
  };

  return (
    <div className="mt-2 space-y-1.5">
      {counterOverLimit && (
        <div className="px-1 text-[11.8px] font-medium" style={{ color: "#EF4444" }}>
          {boostStats.exceedsEmojiLimit
            ? `最多添加 ${boostStats.maxEmojiCount} 个表情`
            : `最多输入 ${boostStats.maxVisibleLength} 个字符`}
        </div>
      )}

      <div
        className="flex h-[38px] items-center gap-1.5 rounded-[10px] px-1.5"
        style={{
          backgroundColor: "var(--subtle-surface)",
          border: counterOverLimit
            ? "0.5px solid var(--error-border)"
            : "0.5px solid var(--hairline)",
        }}
      >
        <button
          type="button"
          title={emojiOpen ? "收起表情与快捷短语" : "选择表情或快捷短语"}
          onClick={() => {
            setEmojiOpen((v) => {
              const next = !v;
              if (next) onEnsureSiteEmojis();
              return next;
            });
          }}
          className="lindo-interactive flex h-[30px] w-[30px] shrink-0 items-center justify-center rounded-lg"
          style={{
            backgroundColor: emojiOpen ? "var(--active-chip-bg)" : "transparent",
            color: emojiOpen ? "var(--brand-gold)" : "var(--ink-secondary)",
          }}
        >
          <LinDoIcons.Smile size={17} />
        </button>

        <input
          type="text"
          autoFocus
          value={draftText}
          onChange={(e) => setDraftText(e.target.value.replace(/\n/g, " "))}
          placeholder="说点什么…"
          className="flex-1 bg-transparent px-1 text-[13px] outline-none"
          style={{ color: "var(--ink-primary)" }}
          onKeyDown={(e) => {
            if (isImeComposingEvent(e)) return;
            if (e.key === "Enter") {
              e.preventDefault();
              void submitBoostNow(draftText);
            } else if (e.key === "Escape") {
              setEmojiOpen(false);
              onClose();
            }
          }}
        />

        <span
          className="shrink-0 text-[11.8px] font-medium tabular-nums"
          style={{
            color: counterOverLimit ? "#EF4444" : "var(--ink-tertiary)",
          }}
        >
          {boostStats.visibleLength}/{boostStats.maxVisibleLength}
        </span>

        <button
          type="button"
          disabled={!canSendNow}
          onClick={() => void submitBoostNow(draftText)}
          title="发送短评"
          className="flex h-[30px] w-[30px] shrink-0 items-center justify-center rounded-lg transition-colors cursor-pointer disabled:cursor-default"
          style={{
            backgroundColor: canSendNow ? "var(--active-chip-bg)" : "transparent",
            color: canSendNow
              ? "var(--brand-gold)"
              : "color-mix(in srgb, var(--ink-tertiary) 45%, transparent)",
          }}
        >
          <LinDoIcons.Send size={15.5} />
        </button>

        <button
          type="button"
          title="收起短评"
          onClick={() => {
            setEmojiOpen(false);
            onClose();
          }}
          className="lindo-interactive flex h-7 w-7 shrink-0 items-center justify-center rounded-full"
          style={{ color: "var(--ink-tertiary)" }}
        >
          <LinDoIcons.Close size={13.5} />
        </button>
      </div>

      {emojiOpen && (
        <div
          className="rounded-xl p-2.5 space-y-2"
          style={{
            backgroundColor: "var(--subtle-surface)",
            border: "0.5px solid var(--hairline-soft)",
          }}
        >
          <div className="flex flex-wrap items-center gap-1">
            {BOOST_QUICK_PHRASES.map((phrase) => (
              <button
                key={phrase}
                type="button"
                onClick={() => setDraftText(phrase)}
                className="lindo-interactive rounded-full px-2.5 py-0.5 text-[11.2px] font-medium"
                style={{
                  backgroundColor: "var(--canvas)",
                  border: "0.5px solid var(--hairline)",
                  color: "var(--ink-secondary)",
                }}
              >
                {phrase}
              </button>
            ))}
          </div>
          <SiteEmojiPicker
            items={siteCustomEmojis}
            disabled={!boostStats.canAddEmoji}
            onSelect={(item) => setDraftText((prev) => `${prev}:${item.name}: `)}
            quick={
              <div className="flex flex-wrap items-center gap-0.5">
                {BOOST_QUICK_EMOJIS.map((em) => (
                  <button
                    key={em}
                    type="button"
                    disabled={!boostStats.canAddEmoji}
                    onClick={() => setDraftText((prev) => `${prev}${em}`)}
                    className="lindo-interactive flex h-7 w-7 items-center justify-center rounded-lg text-[15px] disabled:opacity-35 cursor-pointer"
                  >
                    {em}
                  </button>
                ))}
              </div>
            }
          />
        </div>
      )}
    </div>
  );
});

export const ReplyThumbPreview = React.memo<{
  url: string;
  fullUrl: string;
  onOpenLightbox: (src: string) => void;
}>(({ url, fullUrl, onOpenLightbox }) => {
  const src = useForumImageSrc(url);
  if (!src) return null;
  return (
    <span
      role="button"
      tabIndex={0}
      title="点击预览原楼配图"
      onClick={(e) => {
        e.stopPropagation();
        onOpenLightbox(fullUrl);
      }}
      onKeyDown={(e) => {
        if (e.key === "Enter" || e.key === " ") {
          e.preventDefault();
          e.stopPropagation();
          onOpenLightbox(fullUrl);
        }
      }}
      className="ml-2 h-9 w-9 shrink-0 overflow-hidden rounded-lg transition-opacity hover:opacity-85 cursor-pointer"
      style={{
        backgroundColor: "var(--subtle-surface)",
        border: "0.5px solid var(--hairline)",
      }}
    >
      <img
        src={src}
        alt=""
        loading="lazy"
        decoding="async"
        className="h-full w-full object-cover"
      />
    </span>
  );
});

export const expandedQuoteCleanup = new WeakMap<HTMLElement, () => void>();

export function releaseQuote(quote: HTMLElement) {
  expandedQuoteCleanup.get(quote)?.();
  expandedQuoteCleanup.delete(quote);
  detachQuoteImages(quote);
}

export function replaceQuote(quote: HTMLElement, html: string) {
  quote.querySelectorAll<HTMLElement>("blockquote").forEach(releaseQuote);
  releaseQuote(quote);
  quote.innerHTML = html;
  const images = observeCookedForumImages(quote);
  const rich = observeCookedRichContent(quote);
  expandedQuoteCleanup.set(quote, () => { images(); rich(); });
}

/**
 * Memoized post HTML body so scrolling, visible-floor updates, or quote popovers NEVER re-run
 * `prepareCookedHtml` or `dangerouslySetInnerHTML`, keeping native text selection 100% intact & 120fps smooth.
 */
export function handleBoostEmojiErrorCapture(e: React.SyntheticEvent<HTMLElement>): void {
  const target = e.target;
  if (target instanceof HTMLImageElement && target.classList.contains("emoji")) {
    target.setAttribute("data-lindo-icon-error", "1");
    if (!target.dataset.lindoEmojiFallbackDone) {
      target.dataset.lindoEmojiFallbackDone = "1";
      const alt = (target.getAttribute("alt") || "").trim();
      if (alt && !/^:[a-z0-9_+-]+:$/i.test(alt)) {
        const span = document.createElement("span");
        span.className = "lindo-boost-emoji-fallback";
        span.textContent = alt;
        target.insertAdjacentElement("afterend", span);
      }
    }
  }
}

export const PostBase64DecodeStrip: React.FC<{
  items: DetectedBase64Snippet[];
  onLinkClick?: (e: React.MouseEvent<HTMLDivElement>) => void;
}> = ({ items, onLinkClick }) => {
  const [expanded, setExpanded] = useState(false);
  const [copiedIdx, setCopiedIdx] = useState<number | null>(null);
  const copyTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(() => {
    return () => {
      if (copyTimerRef.current) clearTimeout(copyTimerRef.current);
    };
  }, []);

  const handleCopy = async (text: string, idx: number) => {
    const ok = await copyTextSafely(text);
    if (!ok) return;
    setCopiedIdx(idx);
    if (copyTimerRef.current) clearTimeout(copyTimerRef.current);
    copyTimerRef.current = setTimeout(() => {
      setCopiedIdx((prev) => (prev === idx ? null : prev));
      copyTimerRef.current = null;
    }, 1800);
  };

  if (items.length === 0) return null;

  return (
    <div className="mt-2 select-none" data-testid="post-base64-decode-strip" onClick={onLinkClick}>
      {!expanded ? (
        <button
          type="button"
          onClick={() => setExpanded(true)}
          className="lindo-interactive inline-flex items-center gap-1.5 rounded-full px-2.5 py-0.5 text-[11.5px] font-medium cursor-pointer"
          style={{
            backgroundColor: "color-mix(in srgb, var(--subtle-surface) 75%, transparent)",
            border: "0.5px solid var(--hairline)",
            color: "var(--ink-secondary)",
          }}
        >
          <LinDoIcons.Code size={12} className="shrink-0" style={{ color: "var(--brand-gold)" }} />
          <span>
            识别到 Base64{items.length > 1 ? ` (${items.length})` : ""} · 一键解码
          </span>
        </button>
      ) : (
        <div
          className="space-y-1.5 rounded-xl px-3 py-2 text-[12px]"
          style={{
            backgroundColor: "color-mix(in srgb, var(--subtle-surface) 68%, transparent)",
            border: "0.5px solid var(--hairline)",
          }}
        >
          <div className="flex items-center justify-between gap-2">
            <span className="inline-flex items-center gap-1.5 text-[11.5px] font-semibold" style={{ color: "var(--ink-secondary)" }}>
              <LinDoIcons.Code size={12} style={{ color: "var(--brand-gold)" }} />
              <span>Base64 解码结果</span>
            </span>
            <button
              type="button"
              onClick={() => setExpanded(false)}
              className="lindo-interactive rounded px-1.5 py-0.5 text-[11px] cursor-pointer"
              style={{ color: "var(--ink-tertiary)" }}
            >
              收起
            </button>
          </div>
          {items.map((item, idx) => (
            <div
              key={item.encoded}
              className="flex items-start justify-between gap-2 rounded-lg px-2.5 py-1.5"
              style={{
                backgroundColor: "var(--card-surface)",
                border: "0.5px solid var(--hairline)",
              }}
            >
              <div className="min-w-0 flex-1 select-text">
                <div
                  className="truncate font-mono text-[10.8px]"
                  style={{ color: "var(--ink-tertiary)" }}
                  title={item.encoded}
                >
                  {item.encoded}
                </div>
                {item.isUrl ? (
                  <a
                    href={item.decoded}
                    target="_blank"
                    rel="noopener noreferrer"
                    className="mt-0.5 block break-all text-[12.5px] leading-snug underline cursor-pointer"
                    style={{ color: "var(--brand-gold)" }}
                  >
                    {item.decoded}
                  </a>
                ) : (
                  <div
                    className="mt-0.5 break-all text-[12.5px] leading-snug"
                    style={{ color: "var(--ink-primary)" }}
                  >
                    {item.decoded}
                  </div>
                )}
              </div>
              <button
                type="button"
                onClick={() => void handleCopy(item.decoded, idx)}
                className="lindo-interactive shrink-0 inline-flex items-center gap-1 rounded-md px-2 py-1 text-[11.5px] font-medium cursor-pointer"
                style={{
                  backgroundColor: "var(--subtle-surface)",
                  color: copiedIdx === idx ? "var(--brand-gold)" : "var(--ink-secondary)",
                }}
              >
                <LinDoIcons.Copy size={11.5} className="shrink-0" />
                <span>{copiedIdx === idx ? "已复制" : "复制"}</span>
              </button>
            </div>
          ))}
        </div>
      )}
    </div>
  );
};

export const MemoizedCookedBody = React.memo<{
  rawHtml: string;
  inlineReply?: boolean;
  stripPolls: boolean;
  currentTopicId?: number;
  onCookedClick: (e: React.MouseEvent<HTMLDivElement>) => void;
  className?: string;
  quotePostId?: number;
  quoteFloor?: number;
}>(
  ({
    rawHtml,
    inlineReply,
    stripPolls,
    currentTopicId,
    onCookedClick,
    className = "lindo-cooked mt-3",
    quotePostId,
    quoteFloor,
  }) => {
    const bodyRef = useRef<HTMLDivElement | null>(null);
    const sanitized = useMemo(
      () => prepareCookedHtml(rawHtml, { stripPolls, currentTopicId, inlineReply }),
      [rawHtml, stripPolls, currentTopicId, inlineReply]
    );
    const base64Items = useMemo(
      () => detectBase64SnippetsFromHtml(rawHtml),
      [rawHtml]
    );
    useEffect(() => {
      const body = bodyRef.current;
      const cleanupImgs = observeCookedForumImages(body);
      const cleanupRich = observeCookedRichContent(body);
      return () => {
        body?.querySelectorAll<HTMLElement>("blockquote").forEach(releaseQuote);
        cleanupImgs();
        cleanupRich();
      };
    }, [sanitized]);
    return (
      <>
        <div
          ref={bodyRef}
          className={className}
          data-quote-post-id={quotePostId}
          data-quote-floor={quoteFloor}
          onClick={onCookedClick}
          dangerouslySetInnerHTML={{ __html: sanitized }}
        />
        {base64Items.length > 0 && (
          <PostBase64DecodeStrip items={base64Items} onLinkClick={onCookedClick} />
        )}
      </>
    );
  },
  (prev, next) =>
    prev.rawHtml === next.rawHtml &&
    prev.inlineReply === next.inlineReply &&
    prev.stripPolls === next.stripPolls &&
    prev.currentTopicId === next.currentTopicId &&
    prev.onCookedClick === next.onCookedClick &&
    prev.className === next.className &&
    prev.quotePostId === next.quotePostId &&
    prev.quoteFloor === next.quoteFloor
);

export function ExactFloorTime({ floor, iso }: { floor: number; iso: string }) {
  return (
    <span className="min-w-0 text-right">
      #{floor} · <time dateTime={iso}>{formatPostTime(iso, true)}</time>
    </span>
  );
}

export const BARE_SIGNATURE_URL_RE = /^(https?:\/\/\S+|\/\/\S+|\/uploads\/\S+)$/i;
export const MD_SIGNATURE_IMG_RE = /^!\[[^\]]*\]\((https?:\/\/[^\s)]+|\/\/[^\s)]+|\/uploads\/[^\s)]+)\)$/i;

export function escapeSignatureAttr(raw: string): string {
  return raw
    .replace(/&/g, "&amp;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;");
}

export function resolveSignatureUrl(raw: string): string {
  const trimmed = raw.trim();
  if (/^https?:\/\//i.test(trimmed)) return trimmed;
  if (trimmed.startsWith("//")) return `https:${trimmed}`;
  if (trimmed.startsWith("/")) return `https://linux.do${trimmed}`;
  return trimmed;
}

export function normalizeUserSignatureHtml(rawSignature?: string | null): string {
  const trimmed = String(rawSignature || "").trim();
  if (!trimmed) return "";
  if (!trimmed.includes("<") && BARE_SIGNATURE_URL_RE.test(trimmed)) {
    const resolved = resolveSignatureUrl(trimmed);
    return `<img class="lindo-signature-img" src="${escapeSignatureAttr(resolved)}" alt="signature" loading="lazy" decoding="async" />`;
  }
  const mdMatch = MD_SIGNATURE_IMG_RE.exec(trimmed);
  if (mdMatch?.[1]) {
    const resolved = resolveSignatureUrl(mdMatch[1]);
    return `<img class="lindo-signature-img" src="${escapeSignatureAttr(resolved)}" alt="signature" loading="lazy" decoding="async" />`;
  }
  return trimmed;
}

// Shared module-level observer for all mounted PostSignature elements:
// avoids N IntersectionObservers, N visibilitychange listeners, and mid-scroll React setState re-renders.
const signatureRegistry = new Map<HTMLDivElement, { playAnimated: boolean; inViewport: boolean }>();
let sharedSignatureObserver: IntersectionObserver | null = null;
let sharedSignatureVisibilityHooked = false;

function syncSingleSignaturePlayback(el: HTMLDivElement, playAnimated: boolean, inViewport: boolean): void {
  const docVisible = typeof document === "undefined" || !document.hidden;
  const shouldRun = playAnimated && inViewport && docVisible;
  if (inViewport) {
    el.removeAttribute("data-sig-offscreen");
  } else {
    el.setAttribute("data-sig-offscreen", "1");
  }
  el.classList.toggle("lindo-post-signature--static", !shouldRun);
  const svgs = el.querySelectorAll("svg");
  if (svgs.length > 0) {
    svgs.forEach((svg) => {
      try {
        const animSvg = svg as SVGSVGElement & {
          pauseAnimations?: () => void;
          unpauseAnimations?: () => void;
        };
        if (!shouldRun) {
          animSvg.pauseAnimations?.();
        } else {
          animSvg.unpauseAnimations?.();
        }
      } catch {
        // ignore SVG SMIL API absence in jsdom
      }
    });
  }
}

function handleSharedSignatureVisibilityChange(): void {
  for (const [el, state] of signatureRegistry.entries()) {
    syncSingleSignaturePlayback(el, state.playAnimated, state.inViewport);
  }
}

function registerSignatureElement(el: HTMLDivElement, playAnimated: boolean): () => void {
  const entry = { playAnimated, inViewport: true };
  signatureRegistry.set(el, entry);
  syncSingleSignaturePlayback(el, playAnimated, true);
  if (typeof IntersectionObserver !== "undefined") {
    if (!sharedSignatureObserver) {
      sharedSignatureObserver = new IntersectionObserver(
        (entries) => {
          for (const ioEntry of entries) {
            const target = ioEntry.target as HTMLDivElement;
            const rec = signatureRegistry.get(target);
            if (!rec) continue;
            if (rec.inViewport !== ioEntry.isIntersecting) {
              rec.inViewport = ioEntry.isIntersecting;
              syncSingleSignaturePlayback(target, rec.playAnimated, rec.inViewport);
            }
          }
        },
        { rootMargin: "96px 0px" }
      );
    }
    sharedSignatureObserver.observe(el);
  }
  if (!sharedSignatureVisibilityHooked && typeof document !== "undefined") {
    sharedSignatureVisibilityHooked = true;
    document.addEventListener("visibilitychange", handleSharedSignatureVisibilityChange);
  }
  return () => {
    signatureRegistry.delete(el);
    sharedSignatureObserver?.unobserve(el);
    if (signatureRegistry.size === 0) {
      sharedSignatureObserver?.disconnect();
      sharedSignatureObserver = null;
      if (sharedSignatureVisibilityHooked && typeof document !== "undefined") {
        sharedSignatureVisibilityHooked = false;
        document.removeEventListener("visibilitychange", handleSharedSignatureVisibilityChange);
      }
    }
  };
}

export const MemoizedPostSignature = React.memo<{
  rawSignature: string;
  playAnimated: boolean;
  currentTopicId?: number;
  onCookedClick: (e: React.MouseEvent<HTMLDivElement>) => void;
}>(
  ({ rawSignature, playAnimated, currentTopicId, onCookedClick }) => {
    const sigRef = useRef<HTMLDivElement | null>(null);
    const markup = useMemo(() => {
      const normalized = normalizeUserSignatureHtml(rawSignature);
      const html = normalized && prepareCookedHtml(normalized, { currentTopicId }).trim();
      return html ? { __html: html } : null;
    }, [rawSignature, currentTopicId]);

    // Changing playback/visibility must not recreate the image or retry a dead host.
    useEffect(() => {
      const el = sigRef.current;
      if (!el || !markup) return;
      return observeCookedForumImages(el);
    }, [markup]);

    useEffect(() => {
      const el = sigRef.current;
      if (!el || !markup) return;
      return registerSignatureElement(el, playAnimated);
    }, [markup, playAnimated]);

    if (!markup) return null;
    return (
      <div
        ref={sigRef}
        data-post-signature="1"
        onClick={onCookedClick}
        className={`lindo-post-signature${playAnimated ? "" : " lindo-post-signature--static"}`}
        dangerouslySetInnerHTML={markup}
      />
    );
  },
  (prev, next) =>
    prev.rawSignature === next.rawSignature &&
    prev.playAnimated === next.playAnimated &&
    prev.currentTopicId === next.currentTopicId &&
    prev.onCookedClick === next.onCookedClick
);

export function ToolbarTopicTitle({
  title,
  fancyTitle,
  expanded,
  onToggle,
}: {
  title: string;
  fancyTitle?: string | null;
  expanded: boolean;
  onToggle: () => void;
}) {
  const plainTitle = resolvePlainTopicTitle(title, fancyTitle);
  return (
    <button
      type="button"
      data-testid="reader-top-title-expand-btn"
      aria-expanded={expanded}
      title={expanded ? "点击收起完整标题 (Esc)" : `${plainTitle}\n（点击展开完整标题）`}
      onClick={onToggle}
      className="lindo-no-drag min-w-0 max-w-full shrink text-left text-[13px] font-semibold leading-5 text-[var(--ink-primary)] cursor-pointer"
    >
      <span className={expanded ? "line-clamp-6 whitespace-normal [overflow-wrap:anywhere] py-1" : "block truncate"}>
        <TopicTitleText title={title} fancyTitle={fancyTitle} />
      </span>
    </button>
  );
}

