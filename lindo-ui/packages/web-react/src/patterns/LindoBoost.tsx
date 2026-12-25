import React, { useState } from "react";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { LindoAvatar } from "../primitives/LindoAvatar";
import { LindoChip } from "../primitives/LindoBadge";
import { LindoIconSvgButton } from "../primitives/LindoButtonCore";
import { computeLindoBoostStats, LINDO_BOOST_CONFIG } from "../tokens/community";
import { BoostRocketIcon, CloseIcon, SendIcon, SmileIcon, TrashIcon } from "../tokens/iconSpecs";
import { cn, isImeComposing } from "../utils/cn";

/* =========================================================================
 * 1. LindoBoostPill & LindoBoostStrip (`LD-BOOST-PILL` — Desktop/Compose/Harmony)
 * ========================================================================= */
export interface LindoBoostItem {
  readonly id: string | number;
  readonly username: string;
  readonly avatarSrc?: string;
  readonly content: React.ReactNode;
  readonly canDelete?: boolean;
}

export interface LindoBoostPillProps {
  item: LindoBoostItem;
  /** Optional custom avatar slot overriding the default `LindoAvatar`. */
  avatarSlot?: React.ReactNode;
  expanded?: boolean;
  onToggleExpand?: () => void;
  onInspectUser?: (username: string) => void;
  onDelete?: (id: string | number) => void;
  testId?: string;
  className?: string;
}

/**
 * Single LINUX DO floor Boost capsule (短评胶囊):
 * Compact 16px avatar + short message/emoji; click to reveal `@username` profile action & delete text.
 * Uses sibling native `<button>` elements inside a non-interactive container (zero nested interactive ARIA violation).
 */
export function LindoBoostPill({
  item,
  avatarSlot,
  expanded: controlledExpanded,
  onToggleExpand,
  onInspectUser,
  onDelete,
  testId,
  className,
}: LindoBoostPillProps): React.ReactElement {
  const [innerExpanded, setInnerExpanded] = useState(false);
  const expanded = controlledExpanded ?? innerExpanded;

  const toggle = () => {
    if (onToggleExpand) onToggleExpand();
    else setInnerExpanded((v) => !v);
  };

  return (
    <div
      data-testid={testId}
      className={cn(
        "inline-flex items-center gap-1 px-2 py-0.5 text-[12px] leading-none select-none",
        className
      )}
      style={{
        minHeight: "28px",
        backgroundColor: "var(--lindo-subtle-surface)",
        border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
        borderRadius: "var(--lindo-radius-pill)",
        color: "var(--lindo-ink-primary)",
      }}
    >
      <button
        type="button"
        aria-expanded={expanded}
        onClick={toggle}
        className="inline-flex items-center gap-1.5 border-0 bg-transparent px-0.5 py-0.5 text-inherit leading-snug cursor-pointer lindo-interactive lindo-focus-ring lindo-touch-target"
        style={{ borderRadius: "var(--lindo-radius-pill)" }}
      >
        {avatarSlot ?? (
          <LindoAvatar
            name={item.username}
            username={item.username}
            src={item.avatarSrc}
            size={16}
            autoSiteRules={false}
          />
        )}
        <span className="leading-snug">{item.content}</span>
      </button>

      {expanded && onInspectUser && (
        <button
          type="button"
          onClick={() => onInspectUser(item.username)}
          className="ml-0.5 border-0 bg-transparent px-1 py-0.5 text-[11px] font-medium hover:underline cursor-pointer lindo-focus-ring lindo-touch-target"
          style={{ color: "var(--lindo-ink-secondary)", borderRadius: "var(--lindo-radius-xs)" }}
        >
          @{item.username}
        </button>
      )}

      {item.canDelete && onDelete && (
        <button
          type="button"
          title="删除短评"
          aria-label="删除短评"
          onClick={() => onDelete(item.id)}
          className="ml-0.5 inline-flex items-center gap-0.5 border-0 bg-transparent px-1 py-0.5 text-[11px] opacity-80 hover:opacity-100 cursor-pointer lindo-focus-ring lindo-touch-target"
          style={{ color: "var(--lindo-danger)", borderRadius: "var(--lindo-radius-pill)" }}
        >
          <LindoIconSvg spec={TrashIcon} size={11.5} />
          {expanded && <span>删除</span>}
        </button>
      )}
    </div>
  );
}

export interface LindoBoostStripProps {
  items: readonly LindoBoostItem[];
  onInspectUser?: (username: string) => void;
  onDelete?: (id: string | number) => void;
  /** Optional trigger button to open `LindoBoostComposer`. */
  onAddBoost?: () => void;
  addLabel?: string;
  className?: string;
}

/** Wrapping strip of Boost capsules with shared single-expanded coordination. */
export function LindoBoostStrip({
  items,
  onInspectUser,
  onDelete,
  onAddBoost,
  addLabel = "发短评",
  className,
}: LindoBoostStripProps): React.ReactElement | null {
  const [expandedId, setExpandedId] = useState<string | number | null>(null);
  if (items.length === 0 && !onAddBoost) return null;

  return (
    <div className={cn("flex flex-wrap items-center gap-1.5", className)}>
      {items.map((item) => (
        <LindoBoostPill
          key={item.id}
          item={item}
          expanded={expandedId === item.id}
          onToggleExpand={() => setExpandedId((prev) => (prev === item.id ? null : item.id))}
          onInspectUser={onInspectUser}
          onDelete={onDelete}
        />
      ))}
      {onAddBoost && (
        <button
          type="button"
          aria-label={addLabel}
          title={addLabel}
          onClick={onAddBoost}
          className="inline-flex items-center gap-1 px-2.5 py-1 text-[11.5px] cursor-pointer lindo-interactive lindo-focus-ring lindo-touch-target"
          style={{
            minHeight: "28px",
            backgroundColor: "transparent",
            color: "var(--lindo-ink-tertiary)",
            border: "var(--lindo-hairline-width) dashed var(--lindo-hairline)",
            borderRadius: "var(--lindo-radius-pill)",
          }}
        >
          <LindoIconSvg spec={BoostRocketIcon} size={12.5} />
          <span>{addLabel}</span>
        </button>
      )}
    </div>
  );
}

/* =========================================================================
 * 2. LindoBoostComposer (`LD-BOOST-COMPOSER` — Desktop/Compose/Harmony)
 * ========================================================================= */
export interface LindoBoostComposerProps {
  value?: string;
  onChange?: (next: string) => void;
  onSubmit: (text: string) => void;
  onClose?: () => void;
  submitting?: boolean;
  placeholder?: string;
  quickEmojis?: readonly string[];
  quickPhrases?: readonly string[];
  className?: string;
}

/**
 * Single-line "小火箭 Boost" inline composer bar:
 * - Enforces LINUX DO 16-grapheme / 5-emoji limits from SSOT `community.tokens.json`
 * - IME-composition-safe Enter submission
 * - Expandable quick-phrase & emoji tray
 */
export function LindoBoostComposer({
  value: controlledValue,
  onChange,
  onSubmit,
  onClose,
  submitting = false,
  placeholder = "发一条短评（最多 16 字）…",
  quickEmojis = LINDO_BOOST_CONFIG.quickEmojis,
  quickPhrases = LINDO_BOOST_CONFIG.quickPhrases,
  className,
}: LindoBoostComposerProps): React.ReactElement {
  const [innerValue, setInnerValue] = useState("");
  const [trayOpen, setTrayOpen] = useState(false);

  const text = controlledValue ?? innerValue;
  const setText = (next: string) => {
    if (controlledValue === undefined) setInnerValue(next);
    onChange?.(next);
  };

  const stats = computeLindoBoostStats(text);
  const overLimit = stats.exceedsLength || stats.exceedsEmojiLimit;
  const canSend = stats.canSubmit && !submitting;

  const submitNow = (raw: string) => {
    const s = computeLindoBoostStats(raw);
    if (!s.canSubmit || submitting) return;
    onSubmit(raw.trim());
    if (controlledValue === undefined) setInnerValue("");
    setTrayOpen(false);
  };

  return (
    <div className={cn("flex flex-col gap-1.5 w-full", className)}>
      {overLimit && (
        <span role="alert" className="px-1 lindo-text-caption font-medium" style={{ color: "var(--lindo-danger)" }}>
          {stats.exceedsEmojiLimit
            ? `最多添加 ${stats.maxEmojiCount} 个表情`
            : `最多输入 ${stats.maxVisibleLength} 个字符`}
        </span>
      )}

      <div
        className="flex items-center gap-1.5 px-1.5"
        style={{
          minHeight: "38px",
          backgroundColor: "var(--lindo-subtle-surface)",
          border: `var(--lindo-hairline-width) solid ${overLimit ? "var(--lindo-danger-border)" : "var(--lindo-hairline)"}`,
          borderRadius: "var(--lindo-radius-sm)",
        }}
      >
        <LindoIconSvgButton
          iconSpec={SmileIcon}
          label={trayOpen ? "收起快捷短语与表情" : "展开快捷短语与表情"}
          size="sm"
          active={trayOpen}
          onClick={() => setTrayOpen((v) => !v)}
        />
        <input
          type="text"
          value={text}
          disabled={submitting}
          placeholder={placeholder}
          aria-label="短评内容"
          onChange={(e) => setText(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === "Enter" && !isImeComposing(e)) {
              e.preventDefault();
              submitNow(text);
            } else if (e.key === "Escape" && onClose) {
              e.preventDefault();
              onClose();
            }
          }}
          className="flex-1 min-w-0 bg-transparent border-0 outline-none lindo-text-sub py-1"
          style={{ color: "var(--lindo-ink-primary)" }}
        />
        <span
          className="lindo-text-caption tabular-nums shrink-0 px-1"
          style={{ color: overLimit ? "var(--lindo-danger)" : "var(--lindo-ink-tertiary)" }}
        >
          {stats.visibleLength}/{stats.maxVisibleLength}
        </span>
        <LindoIconSvgButton
          iconSpec={SendIcon}
          label="发送短评"
          size="sm"
          tone={canSend ? "accent" : "default"}
          disabled={!canSend}
          onClick={() => submitNow(text)}
        />
        {onClose && <LindoIconSvgButton iconSpec={CloseIcon} label="关闭短评输入" size="sm" onClick={onClose} />}
      </div>

      {trayOpen && (
        <div
          className="flex flex-col gap-2 p-2.5"
          style={{
            backgroundColor: "var(--lindo-elevated-surface)",
            border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
            borderRadius: "var(--lindo-radius-sm)",
          }}
        >
          {quickPhrases.length > 0 && (
            <div className="flex flex-wrap items-center gap-1.5">
              {quickPhrases.map((phrase) => (
                <LindoChip key={phrase} onClick={() => submitNow(phrase)}>
                  {phrase}
                </LindoChip>
              ))}
            </div>
          )}
          {quickEmojis.length > 0 && (
            <div className="flex flex-wrap items-center gap-1">
              {quickEmojis.map((em) => (
                <button
                  key={em}
                  type="button"
                  disabled={!stats.canAddEmoji}
                  onClick={() => setText(text + em)}
                  className={cn(
                    "inline-flex items-center justify-center w-7 h-7 border-0 bg-transparent text-[15px] lindo-interactive lindo-focus-ring lindo-touch-target",
                    !stats.canAddEmoji ? "opacity-35 cursor-default" : "cursor-pointer"
                  )}
                  style={{ borderRadius: "var(--lindo-radius-xs)" }}
                >
                  {em}
                </button>
              ))}
            </div>
          )}
        </div>
      )}
    </div>
  );
}
