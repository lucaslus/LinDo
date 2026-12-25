import React from "react";
import { LindoDivider } from "../foundations/LindoDivider";
import { cn } from "../utils/cn";
import { LindoPageTopBar } from "./LindoPageChrome";

export interface LindoFullScreenPageProps {
  title?: React.ReactNode;
  subtitle?: React.ReactNode;
  onBack?: () => void;
  backLabel?: string;
  /** Optional custom top bar overriding the built-in `LindoPageTopBar`. */
  topBar?: React.ReactNode;
  /** Trailing actions forwarded to the built-in `LindoPageTopBar` when `topBar` is not overridden. */
  topBarTrailing?: React.ReactNode;
  /** Optional sticky bottom footer bar. */
  footer?: React.ReactNode;
  /** Surface background override (defaults to `var(--lindo-canvas)`). */
  containerColor?: string;
  /** Applies safe-area / keyboard bottom inset padding (default `true`). */
  imePadding?: boolean;
  showTopBarDivider?: boolean;
  testId?: string;
  className?: string;
  children: React.ReactNode;
}

/**
 * Canonical full-screen sub-page shell (`LD-FULLSCREEN-PAGE`):
 * Unifies top bar, safe-area inset padding, scrollable body, and optional sticky footer.
 * GUARDRAIL: Never applies permanent `transform` or `contain: layout|paint` so fixed portals stay intact.
 * Zero `LINDO_ICONS` import (100% tree-shakeable).
 */
export function LindoFullScreenPage({
  title,
  subtitle,
  onBack,
  backLabel = "返回",
  topBar,
  topBarTrailing,
  footer,
  containerColor = "var(--lindo-canvas)",
  imePadding = true,
  showTopBarDivider = true,
  testId,
  className,
  children,
}: LindoFullScreenPageProps): React.ReactElement {
  const shouldRenderDefaultTopBar =
    topBar === undefined && Boolean(title || subtitle || onBack || topBarTrailing);

  return (
    <div
      data-testid={testId}
      data-lindo-ime-padding={imePadding ? "true" : "false"}
      className={cn("flex flex-col w-full min-h-0 flex-1", className)}
      style={{
        backgroundColor: containerColor,
        color: "var(--lindo-ink-primary)",
        paddingTop: "env(safe-area-inset-top, 0px)",
      }}
    >
      {topBar !== undefined ? (
        topBar
      ) : shouldRenderDefaultTopBar ? (
        <LindoPageTopBar
          title={title}
          subtitle={subtitle}
          onBack={onBack}
          backLabel={backLabel}
          trailing={topBarTrailing}
          showDivider={showTopBarDivider}
        />
      ) : null}

      <div
        className="flex-1 min-h-0 overflow-y-auto lindo-scroll"
        style={
          !footer && imePadding
            ? { paddingBottom: "env(safe-area-inset-bottom, 0px)" }
            : undefined
        }
      >
        {children}
      </div>

      {footer && (
        <footer
          className="shrink-0 w-full"
          style={{
            backgroundColor: containerColor,
            paddingBottom: imePadding ? "env(safe-area-inset-bottom, 0px)" : undefined,
          }}
        >
          <LindoDivider soft />
          <div className="px-4 py-2.5">{footer}</div>
        </footer>
      )}
    </div>
  );
}
