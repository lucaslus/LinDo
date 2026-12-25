import React, { useEffect, useRef } from "react";

function findScrollableAncestor(el: HTMLElement | null): HTMLElement | null {
  let node = el?.parentElement ?? null;
  while (node && node !== document.body && node !== document.documentElement) {
    if (node.classList.contains("lindo-scroll")) {
      return node;
    }
    const style = window.getComputedStyle(node);
    const overflowY = style.overflowY;
    if (overflowY === "auto" || overflowY === "scroll" || overflowY === "overlay") {
      return node;
    }
    node = node.parentElement;
  }
  return null;
}

export interface AutoLoadMoreSentinelProps {
  hasMore: boolean;
  loading: boolean;
  hasError?: boolean;
  itemCount: number;
  onLoadMore: () => void | Promise<void>;
  idleLabel: string;
  loadingLabel?: string;
  retryLabel?: string;
  errorNode?: React.ReactNode;
  scrollRootRef?: React.RefObject<HTMLElement | null>;
  rootMargin?: string;
  disableAuto?: boolean;
  className?: string;
  buttonClassName?: string;
}

/**
 * 触底自动分页哨兵：
 * - 滚动接近底部（默认提前 260px）时通过 IntersectionObserver 自动拉取下一页；
 * - 保留可点击按钮作为无滚动条短列表、错误重试与键盘/测试兜底入口；
 * - 同一 itemCount 下自动触发去重，避免接口返回重复页或短暂异常时陷入死循环。
 */
export const AutoLoadMoreSentinel: React.FC<AutoLoadMoreSentinelProps> = ({
  hasMore,
  loading,
  hasError = false,
  itemCount,
  onLoadMore,
  idleLabel,
  loadingLabel = "正在加载更多...",
  retryLabel,
  errorNode,
  scrollRootRef,
  rootMargin = "260px 0px",
  disableAuto = false,
  className = "py-3 text-center",
  buttonClassName = "lindo-interactive rounded-full px-4 py-1 text-[12px] font-medium cursor-pointer disabled:opacity-55",
}) => {
  const sentinelRef = useRef<HTMLDivElement | null>(null);
  const onLoadMoreRef = useRef(onLoadMore);
  onLoadMoreRef.current = onLoadMore;
  const lastAutoTriggeredCountRef = useRef<number>(-1);

  useEffect(() => {
    if (!hasMore || hasError) {
      lastAutoTriggeredCountRef.current = -1;
      return;
    }
    if (lastAutoTriggeredCountRef.current !== -1 && lastAutoTriggeredCountRef.current !== itemCount) {
      lastAutoTriggeredCountRef.current = -1;
    }
  }, [hasMore, hasError, itemCount]);

  useEffect(() => {
    if (
      disableAuto ||
      !hasMore ||
      loading ||
      hasError ||
      itemCount <= 0 ||
      typeof IntersectionObserver === "undefined"
    ) {
      return;
    }
    const sentinel = sentinelRef.current;
    if (!sentinel) return;
    const explicitRoot = scrollRootRef?.current ?? null;
    const root = explicitRoot ?? findScrollableAncestor(sentinel);
    const observer = new IntersectionObserver(
      (entries) => {
        if (!entries.some((entry) => entry.isIntersecting)) return;
        if (lastAutoTriggeredCountRef.current === itemCount) return;
        lastAutoTriggeredCountRef.current = itemCount;
        void onLoadMoreRef.current();
      },
      { root, rootMargin }
    );
    observer.observe(sentinel);
    return () => observer.disconnect();
  }, [disableAuto, hasMore, loading, hasError, itemCount, rootMargin, scrollRootRef]);

  if (!hasMore) return null;

  const label = loading
    ? loadingLabel
    : hasError && retryLabel
      ? retryLabel
      : idleLabel;

  return (
    <div ref={sentinelRef} className={className} data-auto-load-sentinel="1">
      {errorNode}
      <button
        type="button"
        disabled={loading}
        onClick={() => {
          lastAutoTriggeredCountRef.current = itemCount;
          void onLoadMore();
        }}
        className={buttonClassName}
        style={{ color: "var(--active-chip-text)" }}
      >
        {label}
      </button>
    </div>
  );
};
