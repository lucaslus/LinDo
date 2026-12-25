import { useEffect, useRef, useState } from "react";
import { isImeComposingEvent, matchesShortcutKey } from "../../lib/imeGuard";
import { openUrl } from "@tauri-apps/plugin-opener";
import { copyTextSafely } from "../../lib/clipboard";
import { fetchTopicAiSummary } from "../../lib/topics/api";
import { SmoothRefreshIcon } from "../../screens/sharedUi";
import { LinDoIcons } from "../LinDoIcons";

const iconButton = "lindo-interactive flex h-8 w-8 min-w-0 shrink-0 items-center justify-center overflow-hidden rounded-full disabled:opacity-50";

interface ReaderTopActionsProps {
  topicId: number;
  collapsed?: boolean;
  modKey: string;
  tocOpen: boolean;
  onToggleToc?: () => void;
  immersive: boolean;
  onToggleImmersive: () => void;
  typographyOpen: boolean;
  onTypography: (button: HTMLButtonElement) => void;
  findOpen: boolean;
  onToggleFind: () => void;
  summaryOpen: boolean;
  onToggleSummary?: () => void;
  refreshing: boolean;
  refreshFailed: boolean;
  refreshBlocked?: boolean;
  onRefresh: () => void;
  pinned?: boolean;
  onTogglePin?: () => void;
  bookmarked: boolean;
  quickBookmark?: boolean;
  bookmarkBusy?: boolean;
  onBookmark: () => void;
  moreOpen: boolean;
  onToggleMore: () => void;
}

/** 原帖和增强阅读共用同一组按钮，具体操作由当前阅读器处理。 */
export function ReaderTopActions({
  topicId, collapsed, modKey, tocOpen, onToggleToc,
  immersive, onToggleImmersive, typographyOpen,
  onTypography, findOpen, onToggleFind, summaryOpen, onToggleSummary,
  refreshing, refreshFailed, refreshBlocked, onRefresh, pinned, onTogglePin,
  bookmarked, quickBookmark, bookmarkBusy, onBookmark,
  moreOpen, onToggleMore,
}: ReaderTopActionsProps) {
  const bookmarkLabel = bookmarked
    ? quickBookmark ? "取消收藏主帖" : "编辑主帖书签"
    : "收藏主帖";
  return (
    <div
      role="toolbar"
      aria-label="阅读操作"
      data-testid="reader-top-actions-capsule"
      aria-hidden={collapsed || undefined}
      className={`lindo-glass-pill lindo-no-drag flex h-9 shrink-0 items-center gap-0.5 transition-[max-width,opacity,transform,padding,margin] duration-200 ease-out ${
        collapsed
          ? "pointer-events-none max-w-0 overflow-hidden px-0 -ml-2 opacity-0 translate-x-6 border-transparent"
          : "px-1 opacity-100 translate-x-0"
      }`}
      data-ai-summary-popover="1"
    >
      {onToggleToc && (
        <button
          type="button"
          onClick={onToggleToc}
          title="正文目录"
          aria-label="正文目录"
          aria-expanded={tocOpen}
          className={iconButton}
          style={{
            color: tocOpen ? "var(--brand-gold)" : "var(--ink-secondary)",
          }}
        >
          <LinDoIcons.ListBullet className="shrink-0" size={16} />
        </button>
      )}
      <button
        type="button"
        data-testid="reader-immersive-toggle"
        aria-label="沉浸阅读"
        aria-pressed={immersive}
        title={immersive ? "退出沉浸阅读 (Ctrl+Alt+R)" : "沉浸阅读 (Ctrl+Alt+R)"}
        onClick={onToggleImmersive}
        className={iconButton}
        style={{
          color: immersive ? "var(--brand-gold)" : "var(--ink-secondary)",
        }}
      >
        <LinDoIcons.BookOpen className="shrink-0" size={15.5} />
      </button>
      {immersive && (
        <button
          type="button"
          data-testid="reader-immersive-typography-btn"
          aria-label="沉浸阅读排版设置"
          aria-expanded={typographyOpen}
          title="排版与护眼纸色设置"
          onClick={(e) => onTypography(e.currentTarget)}
          className="lindo-interactive flex h-7 min-w-0 shrink-0 overflow-hidden items-center justify-center rounded-full px-2 text-[11.5px] font-semibold whitespace-nowrap w-max"
          style={{
            backgroundColor: typographyOpen ? "var(--active-chip-bg)" : "var(--subtle-surface)",
            color: typographyOpen ? "var(--active-chip-text)" : "var(--ink-primary)",
          }}
        >
          <span className="truncate">Aa</span>
        </button>
      )}
      <button
        type="button"
        onClick={onToggleFind}
        title={`帖内查找 (${modKey}F)`}
        aria-label="帖内查找"
        aria-pressed={findOpen}
        className={iconButton}
        style={{
          color: findOpen ? "var(--brand-gold)" : "var(--ink-secondary)",
        }}
      >
        <LinDoIcons.Search className="shrink-0" size={15.5} />
      </button>
      {onToggleSummary && (
        <button
          type="button"
          onClick={onToggleSummary}
          title="AI 话题总结"
          aria-label="AI 话题总结"
          aria-expanded={summaryOpen}
          className={iconButton}
          style={{
            color: summaryOpen ? "var(--brand-gold)" : "var(--ink-secondary)",
          }}
        >
          <LinDoIcons.Sparkles
            className="shrink-0"
            size={16}
            style={{ color: "var(--brand-gold)", opacity: summaryOpen ? 1 : 0.85 }}
          />
        </button>
      )}

      <button
        type="button"
        disabled={refreshing || refreshBlocked}
        onClick={onRefresh}
        title="刷新当前话题"
        aria-label="刷新当前话题"
        className={iconButton}
        style={{
          color: refreshing ? "var(--brand-gold)" : "var(--ink-secondary)",
        }}
      >
        <SmoothRefreshIcon
          spinning={refreshing}
          failed={refreshFailed}
          resetKey={topicId}
          size={16.5}
        />
      </button>

      {onTogglePin && (
        <button
          type="button"
          onClick={onTogglePin}
          title={pinned ? "取消固定" : "固定到侧边栏"}
          aria-label={pinned ? "取消固定帖子" : "固定帖子到侧边栏"}
          aria-pressed={Boolean(pinned)}
          className={iconButton}
          style={{
            color: pinned ? "var(--brand-gold)" : "var(--ink-secondary)",
          }}
        >
          {pinned ? (
            <LinDoIcons.PinFilled className="shrink-0" size={16.5} />
          ) : (
            <LinDoIcons.Pin className="shrink-0" size={16.5} />
          )}
        </button>
      )}

      <button
        type="button"
        onClick={onBookmark}
        title={bookmarkLabel}
        aria-label={bookmarkLabel}
        aria-pressed={bookmarked}
        disabled={bookmarkBusy}
        className={iconButton}
        style={{
          color: bookmarked ? "var(--brand-gold)" : "var(--ink-secondary)",
        }}
      >
        {bookmarked ? (
          <LinDoIcons.BookmarkFilled className="shrink-0" size={17.5} />
        ) : (
          <LinDoIcons.Bookmark className="shrink-0" size={17.5} />
        )}
      </button>

      <button
        type="button"
        onClick={onToggleMore}
        title="更多操作"
        aria-label="更多操作"
        aria-expanded={moreOpen}
        className={iconButton}
        style={{
          color: moreOpen ? "var(--brand-gold)" : "var(--ink-secondary)",
        }}
      >
        <LinDoIcons.MoreHoriz className="shrink-0" size={18.5} />
      </button>
    </div>
  );
}

export function ReaderLinkActions({ topicId, onClose, onError }: {
  topicId: number;
  onClose: () => void;
  onError: (message: string) => void;
}) {
  const [copied, setCopied] = useState(false);
  const url = "https://linux.do/t/topic/" + topicId;
  useEffect(() => {
    if (!copied) return;
    const timer = window.setTimeout(() => setCopied(false), 1800);
    return () => window.clearTimeout(timer);
  }, [copied]);
  const actionClass = "lindo-interactive flex min-w-0 shrink-0 items-center gap-1.5 overflow-hidden rounded-md px-2 py-1";
  return (
    <>
      <button type="button" className={actionClass}
        style={{ color: copied ? "var(--brand-gold)" : "var(--ink-primary)" }}
        onClick={async () => {
          const ok = await copyTextSafely(url);
          setCopied(ok);
          if (!ok) onError("复制链接失败");
        }}>
        {copied ? <LinDoIcons.Check size={14} className="shrink-0" /> : <LinDoIcons.Link size={14} className="shrink-0" />}
        <span className="truncate">{copied ? "已复制链接" : "复制链接"}</span>
      </button>
      <button type="button" className={actionClass} style={{ color: "var(--ink-primary)" }}
        onClick={() => {
          onClose();
          void openUrl(url).catch(() => onError("无法在浏览器中打开"));
        }}>
        <LinDoIcons.ExternalLink size={14} className="shrink-0" />
        <span className="truncate">浏览器打开</span>
      </button>
    </>
  );
}

export function useReaderSummary(topicId?: number) {
  const [text, setText] = useState<string | null>(null);
  const [loading, setLoading] = useState(false);
  const generation = useRef(0);
  useEffect(() => {
    setText(null);
    setLoading(false);
    return () => { generation.current++; };
  }, [topicId]);
  const load = async () => {
    if (!topicId || loading) return;
    const request = generation.current;
    setLoading(true);
    try {
      const value = await fetchTopicAiSummary(topicId);
      if (generation.current === request) setText(value);
    } catch (err) {
      if (generation.current === request) setText(err instanceof Error ? err.message : "总结暂时不可用");
    } finally {
      if (generation.current === request) setLoading(false);
    }
  };
  return { text, loading, load };
}

export function ReaderSummaryPopover({ loading, text, onRefresh, onClose }: {
  loading: boolean;
  text: string | null;
  onRefresh: () => void;
  onClose: () => void;
}) {
  return (
    <div
      data-ai-summary-popover="1"
      className="lindo-no-drag lindo-selectable absolute right-5 top-[52px] z-30 flex w-[388px] max-w-[calc(100%-32px)] flex-col rounded-2xl p-4 shadow-2xl select-text"
      style={{
        backgroundColor: "var(--card-surface)",
        border: "0.5px solid var(--hairline)",
      }}
    >
      <div className="mb-2 flex items-center justify-between">
        <div
          className="flex items-center gap-1.5 text-[13px] font-semibold"
          style={{ color: "var(--ink-primary)" }}
        >
          <LinDoIcons.Sparkles size={14} style={{ color: "var(--brand-gold)" }} />
          <span>AI 话题总结</span>
        </div>
        <div className="flex items-center gap-1">
          <button
            type="button"
            title="重新获取总结"
            disabled={loading}
            onClick={onRefresh}
            className="lindo-interactive flex h-6 w-6 items-center justify-center rounded-full"
            style={{ color: "var(--ink-tertiary)" }}
          >
            <SmoothRefreshIcon spinning={loading} size={13} />
          </button>
          <button
            type="button"
            onClick={onClose}
            className="lindo-interactive flex h-6 w-6 items-center justify-center rounded-full"
            style={{ color: "var(--ink-tertiary)" }}
          >
            <LinDoIcons.Close size={13.5} />
          </button>
        </div>
      </div>
      <div
        className="lindo-scroll max-h-[min(360px,62vh)] overflow-y-auto text-[13.2px] leading-[1.68] whitespace-pre-wrap"
        style={{ color: loading ? "var(--ink-secondary)" : "var(--ink-body)" }}
      >
        {loading ? "正在生成话题摘要…" : text || "暂无可用总结"}
      </div>
    </div>
  );
}

export function readerModifierKey() {
  const platform = typeof document !== "undefined" ? document.documentElement.dataset.platform : undefined;
  if (platform === "windows" || platform === "linux") return "Ctrl+";
  if (platform === "macos") return "⌘";
  if (typeof navigator !== "undefined" && /win|linux/i.test(navigator.platform + " " + navigator.userAgent)) return "Ctrl+";
  return "⌘";
}

export function handleReaderShortcut(event: KeyboardEvent, toggleImmersive: () => void, openFind: () => void) {
  if (event.defaultPrevented || event.shiftKey || isImeComposingEvent(event)) return;
  const immersive = event.ctrlKey && event.altKey && !event.metaKey && matchesShortcutKey(event, "r", "KeyR");
  const find = (event.metaKey || event.ctrlKey) && !event.altKey && matchesShortcutKey(event, "f", "KeyF");
  if ((!immersive && !find) || document.querySelector("dialog[open]")) return;
  const active = document.activeElement as HTMLElement | null;
  if (active?.tagName === "TEXTAREA" || active?.isContentEditable) return;
  if (active instanceof HTMLInputElement && (!find || !active.closest("[data-in-topic-find]"))) return;
  event.preventDefault();
  if (immersive) toggleImmersive();
  else {
    openFind();
    if (active instanceof HTMLInputElement) active.select();
  }
}
