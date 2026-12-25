// @contract
// Owned state:    none (pure profile/settings UI primitives & luminance helper)
// Inputs/Events:  GroupHeader, hexLuminance, AppearancePreviewVisual, ExpandableSetting
// Forbidden:      Tauri IPC calls, global singletons
// Log tag:        [desktop.profile.primitives]
// Targeted test:  scripts/fast-verify.sh --desktop-ts-only

import React,{ useId } from "react";
import { LinDoIcons } from "../../components/LinDoIcons";

export const GroupHeader: React.FC<{ title: string }> = ({ title }) => (
  <div
    className="px-5 pt-4 pb-1.5 text-[12px] font-medium"
    style={{ color: "var(--ink-tertiary)" }}
  >
    {title}
  </div>
);

/**
 * LD-193: Top-level collapsible settings accordion group following lindo-ui `LD-ACCORDION` spec.
 * Default collapsed with trailing summary value, flat hairline boundary, zero nested bordered cards.
 */
export const SettingsAccordionGroup: React.FC<{
  groupKey: string;
  icon: React.ReactNode;
  title: string;
  summary: string;
  expanded: boolean;
  onToggle: () => void;
  children: React.ReactNode;
}> = ({ groupKey, icon, title, summary, expanded, onToggle, children }) => (
  <section className="lindo-hairline-b" data-settings-group={groupKey}>
    <button
      type="button"
      data-testid={`settings-group-toggle-${groupKey}`}
      aria-expanded={expanded}
      onClick={onToggle}
      className="lindo-interactive flex min-h-[52px] w-full items-center justify-between gap-3 px-5 py-3 text-left cursor-pointer"
    >
      <span
        className="flex min-w-0 items-center gap-3.5 text-[15px] font-semibold"
        style={{ color: "var(--ink-primary)" }}
      >
        <span className="inline-flex shrink-0" style={{ color: "var(--ink-secondary)" }}>
          {icon}
        </span>
        <span className="truncate">{title}</span>
      </span>

      <span className="flex shrink-0 items-center gap-2 text-[12.5px]" style={{ color: "var(--ink-tertiary)" }}>
        {!expanded && summary && (
          <span className="max-w-[180px] truncate">{summary}</span>
        )}
        {expanded ? <LinDoIcons.ChevronUp size={14.5} /> : <LinDoIcons.ChevronDown size={14.5} />}
      </span>
    </button>

    {expanded && (
      <div
        className="pb-1"
        style={{
          borderTop: "0.5px solid var(--hairline-soft)",
          backgroundColor: "color-mix(in srgb, var(--subtle-surface) 24%, transparent)",
        }}
      >
        {children}
      </div>
    )}
  </section>
);

export function hexLuminance(hexColor: string): number {
  const clean = hexColor.replace("#", "").trim();
  if (clean.length !== 6) return 0.5;
  const r = parseInt(clean.slice(0, 2), 16) / 255;
  const g = parseInt(clean.slice(2, 4), 16) / 255;
  const b = parseInt(clean.slice(4, 6), 16) / 255;
  const toLinear = (c: number) =>
    c <= 0.03928 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
  return 0.2126 * toLinear(r) + 0.7152 * toLinear(g) + 0.0722 * toLinear(b);
}

/** 1:1 对齐移动端 SettingsAppearanceVisual：浅色太阳、深色弯月、跟随系统左白右黑双拼圆环 */
export const AppearancePreviewVisual: React.FC<{ mode: "light" | "dark" | "system" }> = ({ mode }) => {
  const clipId = useId();
  if (mode === "light") return <LinDoIcons.Sun size={15.5} />;
  if (mode === "dark") return <LinDoIcons.Moon size={15.5} />;
  return (
    <svg
      width={15.5}
      height={15.5}
      viewBox="0 0 16 16"
      className="inline-block shrink-0"
      aria-hidden="true"
    >
      <defs>
        <clipPath id={clipId}>
          <circle cx="8" cy="8" r="6.7" />
        </clipPath>
      </defs>
      <g clipPath={`url(#${clipId})`}>
        <rect x="0" y="0" width="8" height="16" fill="#F5F5F5" />
        <rect x="8" y="0" width="8" height="16" fill="#17191E" />
      </g>
      <circle
        cx="8"
        cy="8"
        r="6.7"
        fill="none"
        stroke="currentColor"
        strokeOpacity="0.62"
        strokeWidth="1"
      />
    </svg>
  );
};

/** 1:1 对齐移动端 ExpandableSetting：展开时隐藏右侧折叠预览摘要，统一左对齐 52px 内缩细分割线 */
export const ExpandableSetting: React.FC<{
  icon: React.ReactNode;
  title: string;
  value: string;
  extra?: React.ReactNode;
  valueVisual?: React.ReactNode;
  expanded: boolean;
  hideDivider?: boolean;
  fullWidth?: boolean;
  onToggle: () => void;
  children: React.ReactNode;
}> = ({ icon, title, value, valueVisual, extra, expanded, hideDivider, fullWidth, onToggle, children }) => (
  <div className="relative">
    {extra && <div className="absolute right-11 top-0 z-10 flex h-12 items-center">{extra}</div>}
    <button
      type="button"
      aria-expanded={expanded}
      onClick={onToggle}
      className="lindo-interactive flex min-h-[48px] w-full items-center justify-between px-5 py-3 text-left"
    >
      <span
        className="flex items-center gap-3.5 text-[14.5px] font-medium"
        style={{ color: "var(--ink-primary)" }}
      >
        <span className="inline-flex shrink-0" style={{ color: "var(--ink-secondary)" }}>
          {icon}
        </span>
        <span>{title}</span>
      </span>

      <span className="flex items-center gap-2 text-[13px]" style={{ color: "var(--ink-tertiary)" }}>
        {!expanded && (
          <>
            {valueVisual ? (
              <span className="inline-flex items-center" style={{ color: "var(--ink-secondary)" }}>
                {valueVisual}
              </span>
            ) : null}
            <span className="max-w-[140px] truncate">{value}</span>
          </>
        )}
        {expanded ? <LinDoIcons.ChevronUp size={14} /> : <LinDoIcons.ChevronDown size={14} />}
      </span>
    </button>

    {expanded && <div className={`px-5 pt-1 pb-3.5 ${fullWidth ? "" : "max-w-[560px]"}`}>{children}</div>}

    {!hideDivider && (
      <div className="ml-[52px] mr-5 h-[0.5px]" style={{ backgroundColor: "var(--hairline)" }} />
    )}
  </div>
);

