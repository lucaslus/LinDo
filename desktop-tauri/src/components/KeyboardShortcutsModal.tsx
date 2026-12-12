import React, { useEffect } from "react";
import { createPortal } from "react-dom";
import { isImeComposingEvent } from "../lib/imeGuard";
import { LinDoIcons } from "./LinDoIcons";

export interface KeyboardShortcutsModalProps {
  isMacos: boolean;
  onClose: () => void;
}

interface ShortcutRow {
  keys: string[];
  description: string;
}

interface ShortcutSection {
  title: string;
  items: ShortcutRow[];
}

export function buildDesktopShortcutSections(isMacos: boolean): ShortcutSection[] {
  const mod = isMacos ? "⌘" : "Ctrl";
  return [
    {
      title: "多标签页管理（需开启「保留多个打开的帖子」）",
      items: [
        { keys: [mod, "W"], description: "关闭当前正在阅读的帖子标签页" },
        { keys: ["Ctrl", "Tab"], description: "切换到下一个已打开的帖子标签页" },
        { keys: ["Ctrl", "Shift", "Tab"], description: "切换到上一个已打开的帖子标签页" },
        { keys: [mod, "1 – 8"], description: "快速跳转到第 1 至第 8 个标签页" },
        { keys: [mod, "9"], description: "快速跳转到最后一个标签页" },
      ],
    },
    {
      title: "分栏与阅读导航",
      items: [
        { keys: [mod, "← / →"], description: "按方向折叠或恢复左 / 右分栏" },
        { keys: [mod, "\\"], description: "折叠或展开左侧列表栏" },
        { keys: [mod, "Shift", "\\"], description: "折叠或展开右侧阅读栏" },
        { keys: [mod, "["], description: "返回阅读历史上一篇帖子" },
        { keys: [mod, "F"], description: "在当前帖子内搜索楼层正文" },
      ],
    },
    {
      title: "全局与社区操作",
      items: [
        { keys: [mod, "K"], description: "打开或关闭全站搜索" },
        { keys: [mod, "N"], description: "发布新话题" },
        { keys: [mod, "R"], description: "刷新当前话题流与正在阅读的帖子" },
        { keys: ["Esc"], description: "关闭当前弹窗、图片预览或浮层" },
        ...(isMacos ? [] : [{ keys: ["Ctrl", "Q"], description: "退出应用（Linux）" }]),
      ],
    },
    {
      title: "发帖与回复编辑器",
      items: [
        { keys: [mod, "Enter"], description: "提交发布话题或发送回复" },
        { keys: [mod, "B"], description: "加粗选中文本" },
        { keys: [mod, "I"], description: "斜体选中文本" },
      ],
    },
  ];
}

export const KeyboardShortcutsModal: React.FC<KeyboardShortcutsModalProps> = ({
  isMacos,
  onClose,
}) => {
  const sections = buildDesktopShortcutSections(isMacos);

  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (isImeComposingEvent(e)) return;
      if (e.key === "Escape") {
        e.preventDefault();
        e.stopPropagation();
        onClose();
      }
    };
    window.addEventListener("keydown", onKeyDown, true);
    return () => window.removeEventListener("keydown", onKeyDown, true);
  }, [onClose]);

  const modal = (
    <div
      data-testid="keyboard-shortcuts-modal"
      role="dialog"
      aria-modal="true"
      aria-labelledby="lindo-shortcuts-dialog-title"
      className="fixed inset-0 z-50 flex items-center justify-center bg-black/62 p-4"
      onClick={onClose}
    >
      <div
        className="flex max-h-[82vh] w-[540px] max-w-full flex-col overflow-hidden rounded-2xl shadow-2xl"
        style={{
          backgroundColor: "var(--card-surface)",
          border: "0.5px solid var(--hairline)",
        }}
        onClick={(e) => e.stopPropagation()}
      >
        <div className="lindo-hairline-b flex h-[52px] shrink-0 items-center justify-between px-5">
          <div className="flex items-center gap-2">
            <span style={{ color: "var(--brand-gold)" }}>
              <LinDoIcons.Terminal size={17} />
            </span>
            <h2
              id="lindo-shortcuts-dialog-title"
              className="text-[15.5px] font-semibold"
              style={{ color: "var(--ink-primary)" }}
            >
              桌面端快捷键说明
            </h2>
          </div>
          <button
            type="button"
            aria-label="关闭快捷键说明"
            onClick={onClose}
            className="lindo-interactive flex h-7 w-7 items-center justify-center rounded-full cursor-pointer"
            style={{ color: "var(--ink-secondary)" }}
          >
            <LinDoIcons.Close size={16} />
          </button>
        </div>

        <div className="lindo-scroll flex-1 min-h-0 space-y-5 px-5 py-4">
          {sections.map((section) => (
            <div key={section.title} className="space-y-2">
              <div
                className="text-[12px] font-semibold tracking-wide"
                style={{ color: "var(--ink-tertiary)" }}
              >
                {section.title}
              </div>
              <div
                className="overflow-hidden rounded-xl"
                style={{
                  backgroundColor: "var(--subtle-surface)",
                  border: "0.5px solid var(--hairline)",
                }}
              >
                {section.items.map((item, idx) => (
                  <div
                    key={item.description}
                    className="flex items-center justify-between gap-3 px-3.5 py-2.5"
                    style={
                      idx > 0
                        ? { borderTop: "0.5px solid var(--hairline)" }
                        : undefined
                    }
                  >
                    <span
                      className="text-[13px] leading-snug"
                      style={{ color: "var(--ink-primary)" }}
                    >
                      {item.description}
                    </span>
                    <span className="flex shrink-0 items-center gap-1">
                      {item.keys.map((k, kIdx) => (
                        <React.Fragment key={`${k}-${kIdx}`}>
                          {kIdx > 0 && (
                            <span
                              className="text-[10.5px]"
                              style={{ color: "var(--ink-tertiary)" }}
                            >
                              +
                            </span>
                          )}
                          <kbd
                            className="inline-flex min-w-[24px] items-center justify-center rounded-md px-1.5 py-0.5 font-mono text-[11px] font-semibold"
                            style={{
                              backgroundColor: "var(--card-surface)",
                              color: "var(--ink-primary)",
                              border: "0.5px solid var(--hairline)",
                            }}
                          >
                            {k}
                          </kbd>
                        </React.Fragment>
                      ))}
                    </span>
                  </div>
                ))}
              </div>
            </div>
          ))}
        </div>

        <div
          className="lindo-hairline-t flex items-center justify-between px-5 py-2.5 text-[11.5px]"
          style={{ color: "var(--ink-tertiary)" }}
        >
          <span>提示：在输入框内打字时，单键与导航快捷键会自动让行</span>
          <button
            type="button"
            onClick={onClose}
            className="lindo-interactive rounded-lg px-3 py-1 text-[12.5px] font-medium cursor-pointer"
            style={{ color: "var(--active-chip-text)" }}
          >
            知道了
          </button>
        </div>
      </div>
    </div>
  );

  return typeof document !== "undefined" ? createPortal(modal, document.body) : modal;
};
