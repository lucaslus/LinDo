import React, { useEffect, useMemo, useRef, useState } from "react";
import { LindoIcon } from "../foundations/LindoIcon";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { LindoEmptyState } from "../overlays/LindoStatusFeedback";
import type { LindoIconName } from "../tokens/icons";
import { CloseIcon, HistoryClockIcon, SearchIcon, SmileIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export interface LindoEmojiItem {
  readonly id: string;
  readonly code: string;
  readonly label?: string;
  readonly unicode?: string;
  readonly imageUrl?: string;
  readonly keywords?: readonly string[];
}

export interface LindoEmojiGroup {
  readonly id: string;
  readonly label: string;
  readonly icon?: LindoIconName;
  readonly items: readonly LindoEmojiItem[];
}

export interface LindoEmojiPickerProps {
  groups: readonly LindoEmojiGroup[];
  onSelect: (item: LindoEmojiItem) => void;
  recentItems?: readonly LindoEmojiItem[];
  searchPlaceholder?: string;
  showSearch?: boolean;
  searchDebounceMs?: number;
  columns?: number;
  renderEmoji?: (item: LindoEmojiItem) => React.ReactNode;
  emptyLabel?: string;
  testId?: string;
  className?: string;
}

const RECENT_GROUP_ID = "__lindo_recent__";
const ALL_GROUP_ID = "__lindo_all__";

function matchesEmojiQuery(item: LindoEmojiItem, needle: string): boolean {
  if (!needle) return true;
  if (item.code.toLowerCase().includes(needle)) return true;
  if (item.label && item.label.toLowerCase().includes(needle)) return true;
  if (item.unicode && item.unicode.includes(needle)) return true;
  if (item.keywords && item.keywords.some((kw) => kw.toLowerCase().includes(needle))) return true;
  return false;
}

/**
 * IME-safe searchable emoji picker (`LD-EMOJI-PICKER`):
 * - Debounced search guarded against active IME composition
 * - Group tabs with ArrowLeft/ArrowRight/Home/End keyboard navigation
 * - Adaptive emoji grid supporting Unicode, custom image URLs, or `renderEmoji` slot
 */
export function LindoEmojiPicker({
  groups,
  onSelect,
  recentItems = [],
  searchPlaceholder = "搜索表情…",
  showSearch = true,
  searchDebounceMs = 120,
  columns = 8,
  renderEmoji,
  emptyLabel = "未找到匹配的表情",
  testId,
  className,
}: LindoEmojiPickerProps): React.ReactElement {
  const hasRecent = recentItems.length > 0;
  const initialGroup = hasRecent ? RECENT_GROUP_ID : (groups[0]?.id ?? ALL_GROUP_ID);
  const [activeGroupId, setActiveGroupId] = useState<string>(initialGroup);
  const [rawQuery, setRawQuery] = useState("");
  const [debouncedQuery, setDebouncedQuery] = useState("");
  const composingRef = useRef(false);
  const debounceTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const tabListRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    return () => {
      if (debounceTimerRef.current !== null) {
        clearTimeout(debounceTimerRef.current);
        debounceTimerRef.current = null;
      }
    };
  }, []);

  const scheduleCommitQuery = (next: string) => {
    if (debounceTimerRef.current !== null) {
      clearTimeout(debounceTimerRef.current);
      debounceTimerRef.current = null;
    }
    if (searchDebounceMs <= 0) {
      setDebouncedQuery(next);
      return;
    }
    debounceTimerRef.current = setTimeout(() => {
      debounceTimerRef.current = null;
      setDebouncedQuery(next);
    }, searchDebounceMs);
  };

  const allItems = useMemo<readonly LindoEmojiItem[]>(() => {
    const seen = new Set<string>();
    const out: LindoEmojiItem[] = [];
    for (const g of groups) {
      for (const item of g.items) {
        if (!seen.has(item.id)) {
          seen.add(item.id);
          out.push(item);
        }
      }
    }
    return out;
  }, [groups]);

  const effectiveGroupId = useMemo(() => {
    if (activeGroupId === RECENT_GROUP_ID && !hasRecent) {
      return groups[0]?.id ?? ALL_GROUP_ID;
    }
    if (
      activeGroupId !== RECENT_GROUP_ID &&
      activeGroupId !== ALL_GROUP_ID &&
      !groups.some((g) => g.id === activeGroupId)
    ) {
      return hasRecent ? RECENT_GROUP_ID : (groups[0]?.id ?? ALL_GROUP_ID);
    }
    return activeGroupId;
  }, [activeGroupId, groups, hasRecent]);

  const needle = debouncedQuery.trim().toLowerCase().replace(/^:|:$/g, "");
  const visibleItems = useMemo<readonly LindoEmojiItem[]>(() => {
    if (needle) {
      return allItems.filter((item) => matchesEmojiQuery(item, needle));
    }
    if (effectiveGroupId === RECENT_GROUP_ID) return recentItems;
    if (effectiveGroupId === ALL_GROUP_ID) return allItems;
    return groups.find((g) => g.id === effectiveGroupId)?.items ?? [];
  }, [needle, allItems, effectiveGroupId, recentItems, groups]);

  const handleTabKeyDown = (e: React.KeyboardEvent<HTMLDivElement>) => {
    if (e.key !== "ArrowLeft" && e.key !== "ArrowRight" && e.key !== "Home" && e.key !== "End") {
      return;
    }
    const tabs = Array.from(
      tabListRef.current?.querySelectorAll<HTMLButtonElement>('[role="tab"]:not([disabled])') ?? []
    );
    if (tabs.length === 0) return;
    const idx = tabs.findIndex((el) => el === document.activeElement);
    e.preventDefault();
    const targetIdx =
      e.key === "ArrowRight"
        ? idx < 0
          ? 0
          : (idx + 1) % tabs.length
        : e.key === "ArrowLeft"
          ? idx < 0
            ? tabs.length - 1
            : (idx - 1 + tabs.length) % tabs.length
          : e.key === "Home"
            ? 0
            : tabs.length - 1;
    tabs[targetIdx]?.focus();
    tabs[targetIdx]?.click();
  };

  const renderTabButton = (id: string, label: string, iconNode?: React.ReactNode) => {
    const active = !needle && effectiveGroupId === id;
    return (
      <button
        key={id}
        type="button"
        role="tab"
        aria-selected={active}
        onClick={() => {
          if (debounceTimerRef.current !== null) {
            clearTimeout(debounceTimerRef.current);
            debounceTimerRef.current = null;
          }
          setActiveGroupId(id);
          if (rawQuery || debouncedQuery) {
            setRawQuery("");
            setDebouncedQuery("");
          }
        }}
        className="inline-flex items-center gap-1 px-2.5 py-1 border-0 shrink-0 whitespace-nowrap cursor-pointer lindo-interactive lindo-focus-ring lindo-touch-target lindo-text-caption"
        style={{
          minHeight: "28px",
          borderRadius: "var(--lindo-radius-pill)",
          backgroundColor: active ? "var(--lindo-active-chip-bg)" : "transparent",
          color: active ? "var(--lindo-active-chip-fg)" : "var(--lindo-ink-secondary)",
          fontWeight: active ? 600 : 400,
        }}
      >
        {iconNode}
        <span>{label}</span>
      </button>
    );
  };

  return (
    <div
      data-testid={testId}
      className={cn("flex flex-col gap-2 p-2.5 w-full min-w-0", className)}
      style={{
        backgroundColor: "var(--lindo-elevated-surface)",
        border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
        borderRadius: "var(--lindo-radius-sm)",
      }}
    >
      {showSearch && (
        <div
          className="flex items-center gap-1.5 px-2.5"
          style={{
            minHeight: "36px",
            backgroundColor: "var(--lindo-subtle-surface)",
            border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
            borderRadius: "var(--lindo-radius-xs)",
          }}
        >
          <LindoIconSvg spec={SearchIcon} size={14} style={{ color: "var(--lindo-ink-tertiary)" }} />
          <input
            type="search"
            aria-label={searchPlaceholder}
            placeholder={searchPlaceholder}
            value={rawQuery}
            onCompositionStart={() => {
              composingRef.current = true;
            }}
            onCompositionEnd={(e) => {
              composingRef.current = false;
              const v = e.currentTarget.value;
              setRawQuery(v);
              scheduleCommitQuery(v);
            }}
            onChange={(e) => {
              const v = e.target.value;
              setRawQuery(v);
              if (!composingRef.current) {
                scheduleCommitQuery(v);
              }
            }}
            className="flex-1 min-w-0 bg-transparent border-0 outline-none lindo-text-meta py-1"
            style={{ color: "var(--lindo-ink-primary)" }}
          />
          {rawQuery && (
            <button
              type="button"
              aria-label="清空表情搜索"
              onClick={() => {
                if (debounceTimerRef.current !== null) {
                  clearTimeout(debounceTimerRef.current);
                  debounceTimerRef.current = null;
                }
                setRawQuery("");
                setDebouncedQuery("");
              }}
              className="inline-flex items-center justify-center w-6 h-6 border-0 bg-transparent cursor-pointer lindo-interactive lindo-focus-ring lindo-touch-target"
              style={{ color: "var(--lindo-ink-tertiary)", borderRadius: "var(--lindo-radius-xs)" }}
            >
              <LindoIconSvg spec={CloseIcon} size={12} />
            </button>
          )}
        </div>
      )}

      <div
        ref={tabListRef}
        role="tablist"
        aria-label="表情分组"
        onKeyDown={handleTabKeyDown}
        className="flex items-center gap-1 overflow-x-auto lindo-no-scrollbar pb-0.5"
      >
        {hasRecent &&
          renderTabButton(RECENT_GROUP_ID, "常用", <LindoIconSvg spec={HistoryClockIcon} size={13} />)}
        {groups.length > 1 &&
          renderTabButton(ALL_GROUP_ID, "全部", <LindoIconSvg spec={SmileIcon} size={13} />)}
        {groups.map((g) =>
          renderTabButton(
            g.id,
            g.label,
            g.icon ? <LindoIcon name={g.icon} size={13} /> : undefined
          )
        )}
      </div>

      {visibleItems.length > 0 ? (
        <div
          role="group"
          aria-label="表情列表"
          className="grid gap-1 max-h-[200px] overflow-y-auto lindo-scroll"
          style={{
            gridTemplateColumns: `repeat(${Math.max(4, columns)}, minmax(0, 1fr))`,
          }}
        >
          {visibleItems.map((item) => {
            const label = item.label ?? `:${item.code}:`;
            return (
              <button
                key={item.id}
                type="button"
                aria-label={label}
                title={label}
                onMouseDown={(e) => e.preventDefault()}
                onClick={() => onSelect(item)}
                className="inline-flex items-center justify-center border-0 bg-transparent cursor-pointer lindo-interactive lindo-focus-ring lindo-touch-target"
                style={{
                  minWidth: "34px",
                  minHeight: "34px",
                  borderRadius: "var(--lindo-radius-xs)",
                  color: "var(--lindo-ink-primary)",
                }}
              >
                {renderEmoji ? (
                  renderEmoji(item)
                ) : item.imageUrl ? (
                  <img
                    src={item.imageUrl}
                    alt={label}
                    loading="lazy"
                    className="w-5 h-5 object-contain"
                  />
                ) : (
                  <span className="text-[18px] leading-none">{item.unicode ?? `:${item.code}:`}</span>
                )}
              </button>
            );
          })}
        </div>
      ) : (
        <LindoEmptyState compact icon={SmileIcon} title={emptyLabel} />
      )}
    </div>
  );
}
