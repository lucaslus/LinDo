import React, { useId, useState } from "react";
import { LindoDivider } from "../foundations/LindoDivider";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import type { LindoMetricItem } from "../layout/LindoPageChrome";
import { ChevronDownIcon, ExternalLinkIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export interface LindoTopicParticipant {
  readonly username: string;
  readonly displayName?: string;
  readonly avatarSrc?: string;
  readonly postCount?: number;
}

export interface LindoTopicPopularLink {
  readonly url: string;
  readonly title: string;
  readonly domain?: string;
  readonly clicks?: number;
}

export interface LindoTopicMapStripProps {
  /** Metric summary items (value + label, optional onClick). */
  metrics: readonly LindoMetricItem[];
  participants?: readonly LindoTopicParticipant[];
  onSelectParticipant?: (username: string) => void;
  links?: readonly LindoTopicPopularLink[];
  onOpenLink?: (url: string) => void;
  /** Controlled expanded state for popular links. Omit for uncontrolled mode. */
  linksExpanded?: boolean;
  defaultLinksExpanded?: boolean;
  onLinksExpandedChange?: (next: boolean) => void;
  testId?: string;
  className?: string;
}

function isSafeLinkHref(raw: string): boolean {
  const trimmed = raw.trim();
  if (!trimmed) return false;
  if (trimmed.startsWith("/") && !trimmed.startsWith("//")) return true;
  try {
    const parsed = new URL(trimmed);
    return parsed.protocol === "http:" || parsed.protocol === "https:";
  } catch {
    return false;
  }
}

/**
 * Pure data-driven topic map overview strip (`LD-TOPIC-MAP`):
 * - Matches real Lindo `ReaderModeFeatures.tsx`: compact `radius.md` strip (`px-3.5 py-2.5`),
 *   top inline tabular metrics + right-aligned `热门链接 (N)` pill toggle,
 *   2nd row compact `flex-wrap` `22px` circular avatar+count pills, and hairline-separated links
 * - Strict sibling buttons, safe URL protocol gating, zero `LINDO_ICONS` import (100% tree-shakeable)
 */
export function LindoTopicMapStrip({
  metrics,
  participants = [],
  onSelectParticipant,
  links = [],
  onOpenLink,
  linksExpanded,
  defaultLinksExpanded = false,
  onLinksExpandedChange,
  testId,
  className,
}: LindoTopicMapStripProps): React.ReactElement {
  const { density, reduceMotion } = useLindoTheme();
  const linksPanelId = useId();
  const [innerExpanded, setInnerExpanded] = useState(defaultLinksExpanded);

  const isExpanded = linksExpanded ?? innerExpanded;
  const isLightweight = density === "lightweight";
  const cardRadius = isLightweight ? "0px" : "var(--lindo-radius-md)";
  const itemRadius = isLightweight ? "0px" : "var(--lindo-radius-xs)";
  const pillRadius = isLightweight ? "0px" : "var(--lindo-radius-pill)";

  const toggleLinks = () => {
    const next = !isExpanded;
    if (linksExpanded === undefined) setInnerExpanded(next);
    onLinksExpandedChange?.(next);
  };

  return (
    <section
      aria-label="帖子概览"
      data-testid={testId}
      className={cn("flex flex-col gap-2 px-3.5 py-2.5 w-full min-w-0", className)}
      style={{
        borderRadius: cardRadius,
        backgroundColor: "var(--lindo-subtle-surface)",
        border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
      }}
    >
      {/* Row 1: inline tabular metrics + right-aligned popular links pill toggle */}
      {(metrics.length > 0 || links.length > 0) && (
        <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-1.5 min-w-0">
          <div className="flex flex-wrap items-center gap-x-4 gap-y-1 min-w-0">
            {metrics.map((m) => {
              const content = (
                <span className="inline-flex items-baseline gap-1 tabular-nums whitespace-nowrap">
                  <span
                    className="lindo-text-meta font-semibold"
                    style={{ color: "var(--lindo-ink-primary)" }}
                  >
                    {m.value}
                  </span>
                  <span
                    className="lindo-text-caption"
                    style={{ color: "var(--lindo-ink-tertiary)" }}
                  >
                    {m.label}
                  </span>
                </span>
              );

              return m.onClick ? (
                <button
                  key={m.id}
                  type="button"
                  onClick={m.onClick}
                  className="inline-flex items-center border-0 bg-transparent px-1 py-0.5 lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer"
                  style={{ borderRadius: itemRadius }}
                >
                  {content}
                </button>
              ) : (
                <span key={m.id} className="inline-flex items-center">
                  {content}
                </span>
              );
            })}
          </div>

          {links.length > 0 && (
            <button
              type="button"
              aria-expanded={isExpanded}
              aria-controls={linksPanelId}
              onClick={toggleLinks}
              className="inline-flex items-center gap-1 px-2.5 py-1 lindo-text-caption font-medium whitespace-nowrap shrink-0 ml-auto lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer"
              style={{
                minHeight: "26px",
                borderRadius: pillRadius,
                backgroundColor: isExpanded
                  ? "var(--lindo-active-chip-bg)"
                  : "var(--lindo-card-surface)",
                color: isExpanded
                  ? "var(--lindo-active-chip-fg)"
                  : "var(--lindo-ink-secondary)",
                border: isExpanded
                  ? "var(--lindo-hairline-width) solid color-mix(in srgb, var(--lindo-accent) 45%, var(--lindo-hairline))"
                  : "var(--lindo-hairline-width) solid var(--lindo-hairline)",
              }}
            >
              <LindoIconSvg
                spec={ExternalLinkIcon}
                size={12}
                style={{ color: "var(--lindo-accent)" }}
              />
              <span>热门链接</span>
              <span className="tabular-nums">({links.length})</span>
              <span
                aria-hidden="true"
                className={cn("inline-flex", !reduceMotion && "transition-transform duration-150")}
                style={{
                  transform: isExpanded ? "rotate(180deg)" : "rotate(0deg)",
                }}
              >
                <LindoIconSvg spec={ChevronDownIcon} size={12} />
              </span>
            </button>
          )}
        </div>
      )}

      {/* Row 2: compact flex-wrap circular avatar + tabular count pills */}
      {participants.length > 0 && (
        <div className="flex flex-wrap items-center gap-1.5 min-w-0">
          {participants.map((p, idx) => {
            const name = p.displayName || p.username;
            const initial = name.trim().slice(0, 1).toUpperCase() || "?";
            const hasPosts =
              typeof p.postCount === "number" &&
              Number.isFinite(p.postCount) &&
              p.postCount > 0;
            const participantKey = `${p.username}-${idx}`;
            const label = hasPosts ? `${name}，${Math.floor(p.postCount!)} 条回复` : name;

            const content = (
              <>
                {p.avatarSrc ? (
                  <img
                    src={p.avatarSrc}
                    alt={name}
                    className="shrink-0 object-cover"
                    style={{
                      width: "22px",
                      height: "22px",
                      borderRadius: pillRadius,
                    }}
                  />
                ) : (
                  <span
                    aria-hidden="true"
                    className="inline-flex items-center justify-center shrink-0 font-semibold"
                    style={{
                      width: "22px",
                      height: "22px",
                      fontSize: "10.5px",
                      borderRadius: pillRadius,
                      backgroundColor: "var(--lindo-subtle-surface)",
                      color: "var(--lindo-ink-secondary)",
                      border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
                    }}
                  >
                    {initial}
                  </span>
                )}
                {hasPosts && (
                  <span
                    className="lindo-text-caption tabular-nums font-medium pr-0.5"
                    style={{ color: "var(--lindo-ink-secondary)" }}
                  >
                    {Math.floor(p.postCount!)}
                  </span>
                )}
              </>
            );

            const pillStyle: React.CSSProperties = {
              minHeight: "26px",
              borderRadius: pillRadius,
              backgroundColor: "var(--lindo-card-surface)",
              border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
            };

            return onSelectParticipant ? (
              <button
                key={participantKey}
                type="button"
                aria-label={label}
                title={label}
                data-lindo-participant={p.username}
                onClick={() => onSelectParticipant(p.username)}
                className={cn(
                  "inline-flex items-center gap-1 p-0.5 shrink-0 whitespace-nowrap lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer",
                  hasPosts ? "pr-2" : "pr-0.5"
                )}
                style={pillStyle}
              >
                {content}
              </button>
            ) : (
              <span
                key={participantKey}
                title={label}
                aria-label={label}
                data-lindo-participant={p.username}
                className={cn(
                  "inline-flex items-center gap-1 p-0.5 shrink-0 whitespace-nowrap",
                  hasPosts ? "pr-2" : "pr-0.5"
                )}
                style={pillStyle}
              >
                {content}
              </span>
            );
          })}
        </div>
      )}

      {/* Expanded popular links */}
      {links.length > 0 && isExpanded && (
        <div id={linksPanelId} className="flex flex-col w-full min-w-0">
          <LindoDivider soft className="mb-1.5" />
          <div className="flex flex-col gap-1">
            {links.map((link, idx) => {
              const linkKey = `${link.url}-${idx}`;
              const hasClicks =
                typeof link.clicks === "number" &&
                Number.isFinite(link.clicks) &&
                link.clicks > 0;
              const rowContent = (
                <>
                  <span className="flex flex-col min-w-0 flex-1">
                    <span
                      className="lindo-text-caption font-medium truncate"
                      style={{ color: "var(--lindo-ink-primary)" }}
                    >
                      {link.title}
                    </span>
                    {link.domain && (
                      <span
                        className="lindo-text-caption truncate"
                        style={{ color: "var(--lindo-ink-tertiary)" }}
                      >
                        {link.domain}
                      </span>
                    )}
                  </span>
                  {hasClicks && (
                    <span
                      className="lindo-text-caption tabular-nums whitespace-nowrap shrink-0 px-1.5 py-0.5"
                      style={{
                        borderRadius: itemRadius,
                        backgroundColor: "var(--lindo-subtle-surface)",
                        color: "var(--lindo-ink-secondary)",
                      }}
                    >
                      {Math.floor(link.clicks!)}
                    </span>
                  )}
                </>
              );

              if (onOpenLink) {
                return (
                  <button
                    key={linkKey}
                    type="button"
                    data-lindo-topic-link={link.url}
                    onClick={() => onOpenLink(link.url)}
                    className="flex items-center justify-between gap-2 w-full px-2.5 py-1.5 text-left lindo-interactive lindo-focus-ring lindo-touch-target cursor-pointer"
                    style={{
                      minHeight: "36px",
                      borderRadius: itemRadius,
                      backgroundColor: "var(--lindo-card-surface)",
                      border: "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)",
                    }}
                  >
                    {rowContent}
                  </button>
                );
              }

              if (isSafeLinkHref(link.url)) {
                return (
                  <a
                    key={linkKey}
                    href={link.url.trim()}
                    target="_blank"
                    rel="noopener noreferrer"
                    data-lindo-topic-link={link.url}
                    className="flex items-center justify-between gap-2 w-full px-2.5 py-1.5 no-underline lindo-interactive lindo-focus-ring lindo-touch-target"
                    style={{
                      minHeight: "36px",
                      borderRadius: itemRadius,
                      backgroundColor: "var(--lindo-card-surface)",
                      border: "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)",
                    }}
                  >
                    {rowContent}
                  </a>
                );
              }

              return (
                <span
                  key={linkKey}
                  data-lindo-topic-link-unsafe="true"
                  className="flex items-center justify-between gap-2 w-full px-2.5 py-1.5 opacity-70"
                  style={{
                    minHeight: "36px",
                    borderRadius: itemRadius,
                    backgroundColor: "var(--lindo-card-surface)",
                    border: "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)",
                  }}
                >
                  {rowContent}
                </span>
              );
            })}
          </div>
        </div>
      )}
    </section>
  );
}
