import React, { useRef, useState } from "react";
import { LinDoIcons } from "./LinDoIcons";

interface OfficialTimelineRailProps {
  currentFloor: number;
  lastFloor: number;
  createdAtLabel?: string;
  lastPostedLabel?: string;
  onJumpToFloor: (floor: number) => void;
  onReplyTopic?: () => void;
}

/**
 * Discourse official-web-style vertical timeline scrubber displayed alongside
 * the post stream when `topicLayout === "official"` is active on wide viewports.
 */
export const OfficialTimelineRail: React.FC<OfficialTimelineRailProps> = ({
  currentFloor,
  lastFloor,
  createdAtLabel,
  lastPostedLabel,
  onJumpToFloor,
  onReplyTopic,
}) => {
  const trackRef = useRef<HTMLDivElement>(null);
  const [draggingFloor, setDraggingFloor] = useState<number | null>(null);
  const safeLast = Math.max(1, lastFloor);
  const activeFloor = Math.min(safeLast, Math.max(1, draggingFloor ?? currentFloor));
  const ratio = safeLast <= 1 ? 0 : (activeFloor - 1) / (safeLast - 1);

  const floorFromClientY = (clientY: number): number => {
    const rect = trackRef.current?.getBoundingClientRect();
    if (!rect || rect.height <= 0) return activeFloor;
    const clamped = Math.min(1, Math.max(0, (clientY - rect.top) / rect.height));
    return Math.min(safeLast, Math.max(1, Math.round(1 + clamped * (safeLast - 1))));
  };

  const handlePointerDown = (e: React.PointerEvent<HTMLDivElement>) => {
    e.preventDefault();
    const el = e.currentTarget;
    el.setPointerCapture?.(e.pointerId);
    const next = floorFromClientY(e.clientY);
    setDraggingFloor(next);

    const onMove = (ev: PointerEvent) => {
      setDraggingFloor(floorFromClientY(ev.clientY));
    };
    const onUp = (ev: PointerEvent) => {
      window.removeEventListener("pointermove", onMove);
      window.removeEventListener("pointerup", onUp);
      const finalFloor = floorFromClientY(ev.clientY);
      setDraggingFloor(null);
      onJumpToFloor(finalFloor);
    };
    window.addEventListener("pointermove", onMove);
    window.addEventListener("pointerup", onUp);
  };

  return (
    <aside
      aria-label="话题时间轴导航"
      data-testid="official-timeline-rail"
      className="hidden xl:flex sticky top-[76px] ml-6 w-[132px] shrink-0 flex-col items-start self-start select-none"
    >
      <button
        type="button"
        onClick={() => onJumpToFloor(1)}
        className="text-[11.5px] font-medium hover:underline cursor-pointer"
        style={{ color: "var(--ink-tertiary)" }}
        title="回到主楼 (#1)"
      >
        {createdAtLabel || "#1 主楼"}
      </button>

      <div
        ref={trackRef}
        onPointerDown={handlePointerDown}
        className="relative my-2.5 flex h-[220px] w-full cursor-pointer items-stretch pl-2"
      >
        {/* Rail line */}
        <div
          className="h-full w-[2px] rounded-full"
          style={{ backgroundColor: "var(--hairline)" }}
        />

        {/* Scrubber handle + floor indicator */}
        <div
          className="pointer-events-none absolute left-0 flex items-center gap-2.5"
          style={{
            top: `calc(${Math.round(ratio * 1000) / 10}% - 18px)`,
          }}
        >
          <span
            className="h-9 w-[6px] rounded-full"
            style={{ backgroundColor: "var(--brand-gold)" }}
          />
          <div className="flex flex-col leading-tight">
            <span
              className="text-[13.5px] font-bold tabular-nums"
              style={{ color: "var(--ink-primary)" }}
            >
              {activeFloor} / {safeLast}
            </span>
            <span className="text-[11px]" style={{ color: "var(--ink-tertiary)" }}>
              {draggingFloor !== null ? "松手跳转" : "官方时间轴"}
            </span>
          </div>
        </div>
      </div>

      <button
        type="button"
        onClick={() => onJumpToFloor(safeLast)}
        className="text-[11.5px] font-medium hover:underline cursor-pointer"
        style={{ color: "var(--ink-tertiary)" }}
        title="跳到最新楼层"
      >
        {lastPostedLabel || `#${safeLast} 最新`}
      </button>

      {onReplyTopic && (
        <button
          type="button"
          onClick={onReplyTopic}
          className="lindo-interactive mt-4 flex items-center gap-1.5 rounded-lg px-2.5 py-1.5 text-[12px] font-medium"
          style={{
            backgroundColor: "var(--subtle-surface)",
            border: "0.5px solid var(--hairline)",
            color: "var(--ink-primary)",
          }}
        >
          <LinDoIcons.Reply size={13.5} />
          <span>回复话题</span>
        </button>
      )}
    </aside>
  );
};
