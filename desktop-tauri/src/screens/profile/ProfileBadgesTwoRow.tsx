// @contract
// Owned state:    measured container width & DOM row-clamp cap for strict <=2-row badge wrap
// Inputs/Events:  ProfileBadgesTwoRow (badges, onInspectBadge, onOpenAll)
// Forbidden:      Tauri IPC calls, global singletons
// Log tag:        [desktop.profile.badges_two_row]
// Targeted test:  scripts/fast-verify.sh --desktop-ts-only

import React, { useLayoutEffect, useMemo, useRef, useState } from "react";
import { LinDoIcons } from "../../components/LinDoIcons";
import type { GrantedBadge } from "../../lib/types";
import { OfficialBadgeIcon } from "../sharedUi";

function estimateBadgeChipWidthPx(name: string, fontScale = 1): number {
  let textPx = 0;
  for (let i = 0; i < name.length; i++) {
    const code = name.charCodeAt(i);
    if (code > 255) textPx += 12.2;
    else if (code >= 65 && code <= 90) textPx += 8.2;
    else textPx += 7.0;
  }
  return Math.ceil(textPx * Math.max(1, fontScale) + 40);
}

export function pickTwoRowBadges(
  badges: GrantedBadge[],
  containerWidthPx: number,
  totalCount: number,
  fontScale = 1
): GrantedBadge[] {
  if (badges.length === 0) return [];
  const scale = Math.max(1, fontScale);
  const maxWidth = Math.max(220, containerWidthPx);
  const gap = 6;
  const totalLabel = `全部 ${totalCount} 枚`;
  const totalPillW = Math.ceil(totalLabel.length * 10.5 * scale + 36);
  const picked: GrantedBadge[] = [];
  let row = 0;
  let rowW = 0;

  for (let i = 0; i < badges.length; i++) {
    const badge = badges[i];
    const chipW = Math.min(maxWidth, estimateBadgeChipWidthPx(badge.name || "", scale));
    if (row === 0) {
      const nextW = rowW === 0 ? chipW : rowW + gap + chipW;
      if (rowW === 0 || nextW <= maxWidth) {
        picked.push(badge);
        rowW = nextW;
      } else {
        row = 1;
        rowW = 0;
        if (chipW + gap + totalPillW <= maxWidth) {
          picked.push(badge);
          rowW = chipW;
        } else {
          break;
        }
      }
    } else {
      const nextW = rowW === 0 ? chipW : rowW + gap + chipW;
      if (nextW + gap + totalPillW <= maxWidth) {
        picked.push(badge);
        rowW = nextW;
      } else {
        break;
      }
    }
  }
  return picked;
}

function readMetaFontScale(): number {
  if (typeof document === "undefined" || typeof getComputedStyle === "undefined") return 1;
  const raw = getComputedStyle(document.documentElement).getPropertyValue("--font-scale-meta").trim();
  const parsed = Number.parseFloat(raw);
  return Number.isFinite(parsed) && parsed > 0 ? parsed : 1;
}

export const ProfileBadgesTwoRow: React.FC<{
  badges: GrantedBadge[];
  onInspectBadge?: (badge: GrantedBadge) => void;
  onOpenAll: () => void;
}> = ({ badges, onInspectBadge, onOpenAll }) => {
  const hostRef = useRef<HTMLDivElement | null>(null);
  const [containerWidth, setContainerWidth] = useState<number>(560);
  const [fontScale, setFontScale] = useState<number>(() => readMetaFontScale());
  const [domCap, setDomCap] = useState<number | null>(null);

  useLayoutEffect(() => {
    const el = hostRef.current;
    if (!el) return;
    const syncMetrics = () => {
      const w = el.clientWidth;
      if (w > 0) setContainerWidth(w);
      setFontScale(readMetaFontScale());
      setDomCap(null);
    };
    syncMetrics();
    if (typeof ResizeObserver === "undefined") return;
    const observer = new ResizeObserver(syncMetrics);
    observer.observe(el);
    return () => observer.disconnect();
  }, [badges]);

  const totalCount = badges.length;
  const estimatedBadges = useMemo(
    () => pickTwoRowBadges(badges, containerWidth, totalCount, fontScale),
    [badges, containerWidth, totalCount, fontScale]
  );
  const visibleBadges = useMemo(
    () => (domCap === null ? estimatedBadges : estimatedBadges.slice(0, domCap)),
    [estimatedBadges, domCap]
  );

  // Real-DOM invariant clamp: if actual glyph widths or font zoom ever push items past 2 rows,
  // trim visible badge count synchronously before paint so Row 3 can never appear.
  useLayoutEffect(() => {
    const el = hostRef.current;
    if (!el || visibleBadges.length === 0) return;
    const children = Array.from(el.children) as HTMLElement[];
    if (children.length <= 1) return;
    const rowTops: number[] = [];
    for (const child of children) {
      const rect = child.getBoundingClientRect();
      if (rect.height <= 0) return;
      const top = Math.round(rect.top);
      if (!rowTops.some((t) => Math.abs(t - top) <= 4)) {
        rowTops.push(top);
      }
    }
    if (rowTops.length > 2) {
      setDomCap(visibleBadges.length - 1);
    }
  }, [visibleBadges.length, containerWidth, fontScale]);

  return (
    <div
      ref={hostRef}
      data-testid="profile-badges-two-row"
      className="mt-3 flex flex-wrap items-center gap-1.5"
    >
      {visibleBadges.map((badge) => (
        <button
          key={badge.id}
          type="button"
          onClick={() => (onInspectBadge ? onInspectBadge(badge) : onOpenAll())}
          className="lindo-interactive inline-flex max-w-full min-w-0 items-center gap-1.5 overflow-hidden rounded-[6px] px-2 py-1 text-[11.5px] font-medium cursor-pointer"
          style={{
            backgroundColor: "var(--subtle-surface)",
            border: "0.5px solid var(--hairline)",
            color: "var(--ink-primary)",
          }}
        >
          <span className="inline-flex shrink-0 items-center">
            <OfficialBadgeIcon badge={badge} size={13} />
          </span>
          <span className="min-w-0 truncate">{badge.name}</span>
        </button>
      ))}
      <button
        type="button"
        data-testid="profile-badges-all-btn"
        onClick={onOpenAll}
        className="lindo-interactive inline-flex shrink-0 items-center gap-0.5 whitespace-nowrap rounded-[6px] px-2 py-1 text-[11.5px] font-semibold cursor-pointer"
        style={{
          backgroundColor: "var(--subtle-surface)",
          border: "0.5px solid var(--hairline)",
          color: "var(--ink-secondary)",
        }}
      >
        <span>{totalCount > 0 ? `全部 ${totalCount} 枚` : "徽章"}</span>
        <LinDoIcons.ChevronRight size={12} />
      </button>
    </div>
  );
};
