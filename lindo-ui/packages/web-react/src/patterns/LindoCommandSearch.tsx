import React, { useMemo, useState } from "react";
import { LindoSegmentedControl, type LindoSegmentOption } from "../forms/LindoChoiceControls";
import { LindoSearchInput } from "../forms/LindoInput";
import { LindoDivider } from "../foundations/LindoDivider";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { LindoListRow } from "../layout/LindoListRow";
import { LindoModalShell } from "../overlays/LindoModalShell";
import { LindoEmptyState } from "../overlays/LindoStatusFeedback";
import { LindoChip } from "../primitives/LindoBadge";
import { LindoButtonBase } from "../primitives/LindoButtonCore";
import { ArrowRightIcon, LinkIcon, SearchIcon } from "../tokens/iconSpecs";

export type LindoSearchScope = "all" | "users";
export type LindoSearchSort = "relevance" | "latest" | "likes" | "views";

export interface LindoSearchResultItem {
  readonly id: string;
  readonly title: string;
  readonly meta?: string;
  readonly category?: string;
}

export interface LindoCommandSearchProps {
  open: boolean;
  onClose: () => void;
  query: string;
  onQueryChange: (q: string) => void;
  onSubmitSearch: (q: string, scope: LindoSearchScope, sort: LindoSearchSort) => void;
  placeholder?: string;
  showScopeBar?: boolean;
  showSortBar?: boolean;
  scopeOptions?: readonly LindoSegmentOption<LindoSearchScope>[];
  sortOptions?: readonly { readonly value: LindoSearchSort; readonly label: string }[];
  /** Optional extra control on the filter row (e.g. "高级筛选 ⌄" from real Lindo search modal). */
  filterExtra?: React.ReactNode;
  recentSearches?: readonly string[];
  onRemoveRecent?: (item: string) => void;
  onClearRecent?: () => void;
  hotKeywords?: readonly string[];
  results?: readonly LindoSearchResultItem[];
  onSelectResult?: (item: LindoSearchResultItem) => void;
  onOpenDirectUrl?: (url: string) => void;
  maxCollapsedRecent?: number;
  hideCloseButton?: boolean;
  ariaLabel?: string;
  testId?: string;
}

const TOPIC_URL_RE = /^https?:\/\/linux\.do\/t\/[^\s]+/i;

const DEFAULT_SCOPES: readonly LindoSegmentOption<LindoSearchScope>[] = [
  { value: "all", label: "综合" },
  { value: "users", label: "用户" },
];

const DEFAULT_SORTS: readonly { readonly value: LindoSearchSort; readonly label: string }[] = [
  { value: "relevance", label: "相关性" },
  { value: "latest", label: "最新发帖" },
  { value: "likes", label: "最多获赞" },
  { value: "views", label: "最多浏览" },
];

/**
 * Global Command Search Panel (`LD-COMMAND-SEARCH`):
 * - Built on ModalShell(search 640) with elastic height (zero 620px empty void)
 * - Collapses recent history to <= 6 chips by default
 * - Instant topic URL detection with direct jump row
 * - Scope bar, sort bar, recent searches, hot keywords, and extra filters are all optional
 */
export function LindoCommandSearch({
  open,
  onClose,
  query,
  onQueryChange,
  onSubmitSearch,
  placeholder,
  showScopeBar = true,
  showSortBar = true,
  scopeOptions = DEFAULT_SCOPES,
  sortOptions = DEFAULT_SORTS,
  filterExtra,
  recentSearches = [],
  onRemoveRecent,
  onClearRecent,
  hotKeywords = [],
  results,
  onSelectResult,
  onOpenDirectUrl,
  maxCollapsedRecent = 6,
  hideCloseButton = true,
  ariaLabel = "全站搜索",
  testId,
}: LindoCommandSearchProps): React.ReactElement | null {
  const [scope, setScope] = useState<LindoSearchScope>(scopeOptions[0]?.value ?? "all");
  const [sort, setSort] = useState<LindoSearchSort>(sortOptions[0]?.value ?? "relevance");
  const [showAllRecent, setShowAllRecent] = useState(false);

  const trimmed = query.trim();
  const isDirectTopicUrl = useMemo(() => TOPIC_URL_RE.test(trimmed), [trimmed]);
  const visibleRecent = showAllRecent
    ? recentSearches
    : recentSearches.slice(0, maxCollapsedRecent);
  const hiddenCount = Math.max(0, recentSearches.length - visibleRecent.length);
  const showFilterRow = showScopeBar || showSortBar || Boolean(filterExtra);

  return (
    <LindoModalShell
      open={open}
      onClose={onClose}
      size="search"
      hideCloseButton={hideCloseButton}
      ariaLabel={ariaLabel}
      testId={testId}
      className="p-0"
    >
      <div className="flex flex-col gap-3">
        <div className="flex items-center gap-2">
          <div className="flex-1 min-w-0">
            <LindoSearchInput
              value={query}
              placeholder={placeholder}
              onChange={(e) => onQueryChange(e.target.value)}
              onClear={() => onQueryChange("")}
              onSubmitEnter={(v) => {
                if (TOPIC_URL_RE.test(v.trim()) && onOpenDirectUrl) {
                  onOpenDirectUrl(v.trim());
                } else {
                  onSubmitSearch(v.trim(), scope, sort);
                }
              }}
              autoFocus
            />
          </div>
          <LindoButtonBase
            variant="primary"
            onClick={() => onSubmitSearch(trimmed, scope, sort)}
          >
            搜索
          </LindoButtonBase>
          <LindoButtonBase variant="ghost" onClick={onClose}>
            关闭
          </LindoButtonBase>
        </div>

        {showFilterRow && (
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div className="flex flex-wrap items-center gap-2">
              {showScopeBar && (
                <LindoSegmentedControl
                  ariaLabel="搜索范围"
                  value={scope}
                  onChange={setScope}
                  options={scopeOptions}
                />
              )}
              {showSortBar && (
                <div className="flex flex-wrap items-center gap-1.5">
                  {sortOptions.map((opt) => (
                    <LindoChip key={opt.value} selected={sort === opt.value} onClick={() => setSort(opt.value)}>
                      {opt.label}
                    </LindoChip>
                  ))}
                </div>
              )}
            </div>
            {filterExtra}
          </div>
        )}

        <LindoDivider soft />

        {isDirectTopicUrl && onOpenDirectUrl && (
          <LindoListRow
            leading={<LindoIconSvg spec={LinkIcon} size={16} style={{ color: "var(--lindo-accent)" }} />}
            trailing={<LindoIconSvg spec={ArrowRightIcon} size={14} style={{ color: "var(--lindo-ink-tertiary)" }} />}
            onClick={() => onOpenDirectUrl(trimmed)}
          >
            <div className="flex flex-col">
              <span className="lindo-text-sub font-medium" style={{ color: "var(--lindo-ink-primary)" }}>
                直达帖子链接
              </span>
              <span className="lindo-text-caption truncate" style={{ color: "var(--lindo-ink-tertiary)" }}>
                {trimmed}
              </span>
            </div>
          </LindoListRow>
        )}

        {results && trimmed.length > 0 ? (
          results.length > 0 ? (
            <div className="flex flex-col -mx-4">
              {results.map((item) => (
                <LindoListRow
                  key={item.id}
                  title={item.title}
                  description={item.meta}
                  onClick={() => onSelectResult?.(item)}
                  trailing={
                    item.category ? <LindoChip>{item.category}</LindoChip> : undefined
                  }
                />
              ))}
            </div>
          ) : (
            <LindoEmptyState
              icon={SearchIcon}
              title="没有找到匹配内容"
              description="换个关键词，或直接粘贴 LINUX DO 帖子链接直达。"
            />
          )
        ) : (
          <div className="flex flex-col gap-3.5 py-1">
            {recentSearches.length > 0 && (
              <div className="flex flex-col gap-2">
                <div className="flex items-center justify-between">
                  <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
                    最近搜索
                  </span>
                  {onClearRecent && (
                    <button
                      type="button"
                      onClick={onClearRecent}
                      className="border-0 bg-transparent p-0 lindo-text-caption cursor-pointer lindo-focus-ring"
                      style={{ color: "var(--lindo-ink-secondary)" }}
                    >
                      清空记录
                    </button>
                  )}
                </div>
                <div className="flex flex-wrap items-center gap-1.5">
                  {visibleRecent.map((item) => (
                    <LindoChip
                      key={item}
                      onClick={() => {
                        onQueryChange(item);
                        onSubmitSearch(item, scope, sort);
                      }}
                      onRemove={onRemoveRecent ? () => onRemoveRecent(item) : undefined}
                      removeLabel={`删除搜索记录 ${item}`}
                    >
                      {item}
                    </LindoChip>
                  ))}
                  {hiddenCount > 0 && (
                    <LindoChip onClick={() => setShowAllRecent(true)}>
                      展开其余 {hiddenCount} 条
                    </LindoChip>
                  )}
                </div>
              </div>
            )}

            {hotKeywords.length > 0 && (
              <div className="flex flex-col gap-2">
                <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
                  热门关键词
                </span>
                <div className="flex flex-wrap items-center gap-1.5">
                  {hotKeywords.map((kw) => (
                    <LindoChip
                      key={kw}
                      onClick={() => {
                        onQueryChange(kw);
                        onSubmitSearch(kw, scope, sort);
                      }}
                    >
                      {kw}
                    </LindoChip>
                  ))}
                </div>
              </div>
            )}
          </div>
        )}
      </div>
    </LindoModalShell>
  );
}
