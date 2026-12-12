import React, { useEffect, useState } from "react";
import { createPortal } from "react-dom";
import type { TopicDetailModel, TopicSummary } from "../lib/types";
import {
  exportTopicMarkdownInRust,
  fetchPostRawMarkdown,
  fetchTopicRawMarkdown,
} from "../lib/api";
import {
  buildTopicMarkdownDocument,
  type TopicMarkdownExportScope,
} from "../lib/topicMarkdownExport";
import { isImeComposingEvent } from "../lib/imeGuard";
import { LinDoIcons } from "./LinDoIcons";

interface TopicMarkdownExportModalProps {
  open: boolean;
  summary: TopicSummary;
  detail: TopicDetailModel | null;
  onClose: () => void;
  onExportSuccess?: (msg: string) => void;
}

export const TopicMarkdownExportModal: React.FC<TopicMarkdownExportModalProps> = ({
  open,
  summary,
  detail,
  onClose,
  onExportSuccess,
}) => {
  const [scope, setScope] = useState<TopicMarkdownExportScope>("loaded");
  const [busyAction, setBusyAction] = useState<"save" | "copy" | null>(null);
  const [statusMsg, setStatusMsg] = useState<{ ok: boolean; text: string } | null>(null);

  useEffect(() => {
    if (!open) {
      setStatusMsg(null);
      setBusyAction(null);
      return;
    }
    const onKeyDown = (ev: KeyboardEvent) => {
      if (isImeComposingEvent(ev)) return;
      if (ev.key === "Escape") {
        ev.preventDefault();
        onClose();
      }
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [open, onClose]);

  if (!open) return null;

  const loadedPostsCount = (detail?.posts ?? []).filter(
    (p) => !p.isDeletedTombstone && !p.isSmallAction
  ).length;
  const totalPostsCount = Math.max(loadedPostsCount, detail?.postsCount ?? summary.postsCount ?? 1);

  const prepareMarkdown = async (): Promise<{ fileName: string; markdown: string }> => {
    const rawByPostId: Record<number, string> = {};
    let fullRawText: string | null = null;

    if (scope === "full_raw") {
      fullRawText = await fetchTopicRawMarkdown(summary.id).catch(() => null);
    } else if (scope === "op") {
      const opPost = detail?.posts.find((p) => p.postNumber === 1);
      if (opPost) {
        const raw = await fetchPostRawMarkdown(opPost.id).catch(() => null);
        if (raw) rawByPostId[opPost.id] = raw;
      }
    } else {
      const opPost = detail?.posts.find((p) => p.postNumber === 1);
      if (opPost) {
        const raw = await fetchPostRawMarkdown(opPost.id).catch(() => null);
        if (raw) rawByPostId[opPost.id] = raw;
      }
    }

    return buildTopicMarkdownDocument({
      summary,
      detail,
      scope,
      rawByPostId,
      fullRawText,
    });
  };

  const handleSaveFile = async () => {
    if (busyAction) return;
    setBusyAction("save");
    setStatusMsg(null);
    try {
      const { fileName, markdown } = await prepareMarkdown();
      const savedPath = await exportTopicMarkdownInRust(fileName, markdown);
      setStatusMsg({ ok: true, text: `已导出至：${savedPath}` });
      onExportSuccess?.(`已导出 Markdown：${fileName}`);
    } catch (err: unknown) {
      const msg = err instanceof Error ? err.message : String(err || "导出失败");
      setStatusMsg({ ok: false, text: msg });
    } finally {
      setBusyAction(null);
    }
  };

  const handleCopyMarkdown = async () => {
    if (busyAction) return;
    setBusyAction("copy");
    setStatusMsg(null);
    try {
      const { markdown } = await prepareMarkdown();
      await navigator.clipboard.writeText(markdown);
      setStatusMsg({ ok: true, text: "已复制 Markdown 到剪贴板，可直接粘贴给 AI 讨论" });
      onExportSuccess?.("已复制帖子 Markdown");
    } catch (err: unknown) {
      const msg = err instanceof Error ? err.message : String(err || "复制失败");
      setStatusMsg({ ok: false, text: msg });
    } finally {
      setBusyAction(null);
    }
  };

  const options: Array<{
    key: TopicMarkdownExportScope;
    title: string;
    desc: string;
  }> = [
    {
      key: "op",
      title: "仅导出主楼 (#1)",
      desc: "获取主贴原始 Markdown，适合长文收藏或发给 AI 总结",
    },
    {
      key: "loaded",
      title: `导出已加载楼层 (${loadedPostsCount} 层)`,
      desc: "包含当前已加载的讨论楼层，主楼优先使用原始 Markdown",
    },
    {
      key: "full_raw",
      title: `导出整帖原始 Markdown (约 ${totalPostsCount} 层)`,
      desc: "向论坛拉取完整 /raw 原文（若触发限流自动降级为已加载楼层）",
    },
  ];

  const modal = (
    <div
      className="fixed inset-0 z-[70] flex items-center justify-center bg-black/45 p-4 backdrop-blur-[2px]"
      onMouseDown={(e) => {
        if (e.target === e.currentTarget) onClose();
      }}
    >
      <div
        role="dialog"
        aria-modal="true"
        aria-label="导出帖子为 Markdown"
        data-testid="topic-markdown-export-modal"
        className="w-full max-w-[440px] rounded-2xl p-5 shadow-2xl"
        style={{
          backgroundColor: "var(--card-surface)",
          border: "0.5px solid var(--hairline)",
          color: "var(--ink-primary)",
        }}
      >
        <div className="flex items-center justify-between gap-2">
          <div className="flex items-center gap-2 text-[15px] font-semibold">
            <LinDoIcons.Download size={17} style={{ color: "var(--brand-gold)" }} />
            <span>导出为 Markdown (.md)</span>
          </div>
          <button
            type="button"
            onClick={onClose}
            aria-label="关闭导出弹窗"
            className="lindo-interactive flex h-7 w-7 items-center justify-center rounded-full"
            style={{ color: "var(--ink-tertiary)" }}
          >
            <LinDoIcons.Close size={15} />
          </button>
        </div>

        <p
          className="mt-1.5 line-clamp-2 text-[12.2px] leading-relaxed"
          style={{ color: "var(--ink-secondary)" }}
        >
          {detail?.title || summary.title}
        </p>

        <div className="mt-3.5 space-y-2">
          {options.map((opt) => {
            const selected = scope === opt.key;
            return (
              <button
                key={opt.key}
                type="button"
                data-testid={`md-export-scope-${opt.key}`}
                onClick={() => setScope(opt.key)}
                className="flex w-full items-start gap-2.5 rounded-xl px-3.5 py-2.5 text-left cursor-pointer"
                style={{
                  backgroundColor: selected
                    ? "var(--active-chip-bg)"
                    : "var(--subtle-surface)",
                  border: selected
                    ? "1px solid var(--active-chip-text)"
                    : "0.5px solid var(--hairline)",
                }}
              >
                <span
                  className="mt-0.5 flex h-4 w-4 shrink-0 items-center justify-center rounded-full"
                  style={{
                    border: `1.5px solid ${selected ? "var(--active-chip-text)" : "var(--ink-tertiary)"}`,
                  }}
                >
                  {selected && (
                    <span
                      className="h-2 w-2 rounded-full"
                      style={{ backgroundColor: "var(--active-chip-text)" }}
                    />
                  )}
                </span>
                <span className="min-w-0 flex-1">
                  <span
                    className="block text-[13px] font-semibold"
                    style={{
                      color: selected ? "var(--active-chip-text)" : "var(--ink-primary)",
                    }}
                  >
                    {opt.title}
                  </span>
                  <span
                    className="mt-0.5 block text-[11.5px] leading-relaxed"
                    style={{ color: "var(--ink-secondary)" }}
                  >
                    {opt.desc}
                  </span>
                </span>
              </button>
            );
          })}
        </div>

        {statusMsg && (
          <div
            data-testid="md-export-status"
            className="mt-3 rounded-lg px-3 py-2 text-[12px] leading-relaxed break-all"
            style={{
              backgroundColor: "var(--subtle-surface)",
              color: statusMsg.ok ? "var(--active-chip-text)" : "#EF4444",
            }}
          >
            {statusMsg.text}
          </div>
        )}

        <div className="mt-4 flex items-center justify-end gap-2">
          <button
            type="button"
            disabled={busyAction !== null}
            onClick={() => void handleCopyMarkdown()}
            data-testid="md-export-copy-btn"
            className="lindo-interactive flex items-center gap-1.5 rounded-xl px-3.5 py-2 text-[12.8px] font-medium disabled:opacity-60"
            style={{
              backgroundColor: "var(--subtle-surface)",
              border: "0.5px solid var(--hairline)",
              color: "var(--ink-primary)",
            }}
          >
            <LinDoIcons.FileText size={14} />
            <span>{busyAction === "copy" ? "整理中…" : "复制 Markdown"}</span>
          </button>
          <button
            type="button"
            disabled={busyAction !== null}
            onClick={() => void handleSaveFile()}
            data-testid="md-export-save-btn"
            className="flex items-center gap-1.5 rounded-xl px-4 py-2 text-[12.8px] font-semibold cursor-pointer disabled:opacity-60"
            style={{
              backgroundColor: "var(--active-chip-bg)",
              color: "var(--active-chip-text)",
            }}
          >
            <LinDoIcons.Download size={14} />
            <span>{busyAction === "save" ? "导出中…" : "导出 .md 文件"}</span>
          </button>
        </div>
      </div>
    </div>
  );

  return typeof document !== "undefined" ? createPortal(modal, document.body) : modal;
};
