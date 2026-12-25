import React, { useMemo, useRef } from "react";
import { LindoDivider } from "../foundations/LindoDivider";
import { LindoIcon } from "../foundations/LindoIcon";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import type { LindoIconName, LindoIconSpec } from "../tokens/icons";
import { RedoIcon, UndoIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export type LindoFormatToolbarLayout = "scroll-row" | "two-row";

export interface LindoFormatAction {
  readonly id: string;
  readonly label: string;
  readonly icon: LindoIconName | LindoIconSpec;
  readonly shortcut?: string;
  readonly disabled?: boolean;
  readonly dividerAfter?: boolean;
  /** Optional row hint when `layout="two-row"`. */
  readonly row?: 1 | 2;
}

export interface LindoFormatToolbarProps {
  items: readonly LindoFormatAction[];
  onAction: (id: string) => void;
  layout?: LindoFormatToolbarLayout;
  activeIds?: readonly string[];
  canUndo?: boolean;
  onUndo?: () => void;
  canRedo?: boolean;
  onRedo?: () => void;
  trailing?: React.ReactNode;
  ariaLabel?: string;
  testId?: string;
  className?: string;
}

function renderActionIcon(icon: LindoIconName | LindoIconSpec): React.ReactElement {
  if (typeof icon === "string") {
    return <LindoIcon name={icon} size={16} />;
  }
  return <LindoIconSvg spec={icon} size={16} />;
}

/**
 * Pure data-driven formatting toolbar (`LD-FORMAT-TOOLBAR`):
 * Consolidates Composer & Chat editor toolbars with zero Markdown/BBCode coupling.
 * Uses `onMouseDown={(e) => e.preventDefault()}` so clicking formatting actions preserves editor text selection.
 */
export function LindoFormatToolbar({
  items,
  onAction,
  layout = "scroll-row",
  activeIds = [],
  canUndo = false,
  onUndo,
  canRedo = false,
  onRedo,
  trailing,
  ariaLabel = "格式工具栏",
  testId,
  className,
}: LindoFormatToolbarProps): React.ReactElement {
  const toolbarRef = useRef<HTMLDivElement | null>(null);
  const activeSet = useMemo(() => new Set(activeIds), [activeIds]);
  const hasUndoRedo = Boolean(onUndo || onRedo);

  const handleKeyDown = (e: React.KeyboardEvent<HTMLDivElement>) => {
    if (e.key !== "ArrowRight" && e.key !== "ArrowLeft" && e.key !== "Home" && e.key !== "End") {
      return;
    }
    const buttons = Array.from(
      toolbarRef.current?.querySelectorAll<HTMLButtonElement>("button:not([disabled])") ?? []
    );
    if (buttons.length === 0) return;
    const idx = buttons.findIndex((b) => b === document.activeElement);
    e.preventDefault();
    if (e.key === "ArrowRight") {
      buttons[idx < 0 ? 0 : (idx + 1) % buttons.length]?.focus();
    } else if (e.key === "ArrowLeft") {
      buttons[idx < 0 ? buttons.length - 1 : (idx - 1 + buttons.length) % buttons.length]?.focus();
    } else if (e.key === "Home") {
      buttons[0]?.focus();
    } else if (e.key === "End") {
      buttons[buttons.length - 1]?.focus();
    }
  };

  const renderActionButton = (item: LindoFormatAction) => {
    const active = activeSet.has(item.id);
    const disabled = Boolean(item.disabled);
    const titleText = item.shortcut ? `${item.label} (${item.shortcut})` : item.label;
    return (
      <React.Fragment key={item.id}>
        <button
          type="button"
          disabled={disabled}
          aria-label={item.label}
          aria-pressed={active}
          title={titleText}
          data-lindo-format-action={item.id}
          onMouseDown={(e) => e.preventDefault()}
          onClick={() => !disabled && onAction(item.id)}
          className={cn(
            "inline-flex items-center justify-center shrink-0 border-0 lindo-interactive lindo-focus-ring lindo-touch-target",
            disabled ? "opacity-40 cursor-default" : "cursor-pointer"
          )}
          style={{
            minWidth: "32px",
            minHeight: "32px",
            borderRadius: "var(--lindo-radius-xs)",
            backgroundColor: active ? "var(--lindo-active-chip-bg)" : "transparent",
            color: active ? "var(--lindo-active-chip-fg)" : "var(--lindo-ink-secondary)",
          }}
        >
          {renderActionIcon(item.icon)}
        </button>
        {item.dividerAfter && <LindoDivider orientation="vertical" soft className="mx-0.5 h-4 self-center" />}
      </React.Fragment>
    );
  };

  const undoRedoControls = hasUndoRedo ? (
    <>
      {onUndo && (
        <button
          type="button"
          disabled={!canUndo}
          aria-label="撤销"
          title="撤销"
          data-lindo-format-action="undo"
          onMouseDown={(e) => e.preventDefault()}
          onClick={() => canUndo && onUndo()}
          className={cn(
            "inline-flex items-center justify-center shrink-0 border-0 bg-transparent lindo-interactive lindo-focus-ring lindo-touch-target",
            !canUndo ? "opacity-40 cursor-default" : "cursor-pointer"
          )}
          style={{
            minWidth: "32px",
            minHeight: "32px",
            borderRadius: "var(--lindo-radius-xs)",
            color: "var(--lindo-ink-secondary)",
          }}
        >
          <LindoIconSvg spec={UndoIcon} size={15} />
        </button>
      )}
      {onRedo && (
        <button
          type="button"
          disabled={!canRedo}
          aria-label="重做"
          title="重做"
          data-lindo-format-action="redo"
          onMouseDown={(e) => e.preventDefault()}
          onClick={() => canRedo && onRedo()}
          className={cn(
            "inline-flex items-center justify-center shrink-0 border-0 bg-transparent lindo-interactive lindo-focus-ring lindo-touch-target",
            !canRedo ? "opacity-40 cursor-default" : "cursor-pointer"
          )}
          style={{
            minWidth: "32px",
            minHeight: "32px",
            borderRadius: "var(--lindo-radius-xs)",
            color: "var(--lindo-ink-secondary)",
          }}
        >
          <LindoIconSvg spec={RedoIcon} size={15} />
        </button>
      )}
      {items.length > 0 && <LindoDivider orientation="vertical" soft className="mx-0.5 h-4 self-center" />}
    </>
  ) : null;

  if (layout === "two-row") {
    const hasExplicitRow2 = items.some((i) => i.row === 2);
    const splitAt = Math.ceil(items.length / 2);
    const row1 = hasExplicitRow2 ? items.filter((i) => i.row !== 2) : items.slice(0, splitAt);
    const row2 = hasExplicitRow2 ? items.filter((i) => i.row === 2) : items.slice(splitAt);

    return (
      <div
        ref={toolbarRef}
        role="toolbar"
        aria-label={ariaLabel}
        data-testid={testId}
        data-lindo-toolbar-layout="two-row"
        onKeyDown={handleKeyDown}
        className={cn("flex flex-col gap-1 w-full min-w-0 px-2 py-1", className)}
        style={{
          backgroundColor: "var(--lindo-canvas)",
          borderBottom: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
        }}
      >
        <div className="flex items-center justify-between gap-2 min-w-0">
          <div className="flex flex-wrap items-center gap-0.5 min-w-0 flex-1">
            {undoRedoControls}
            {row1.map(renderActionButton)}
          </div>
          {trailing && <div className="shrink-0 flex items-center gap-1">{trailing}</div>}
        </div>
        {row2.length > 0 && (
          <div className="flex flex-wrap items-center gap-0.5 min-w-0">{row2.map(renderActionButton)}</div>
        )}
      </div>
    );
  }

  return (
    <div
      ref={toolbarRef}
      role="toolbar"
      aria-label={ariaLabel}
      data-testid={testId}
      data-lindo-toolbar-layout="scroll-row"
      onKeyDown={handleKeyDown}
      className={cn("flex items-center justify-between gap-2 w-full min-w-0 px-2 py-1", className)}
      style={{
        backgroundColor: "var(--lindo-canvas)",
        borderBottom: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
      }}
    >
      <div className="flex items-center gap-0.5 overflow-x-auto lindo-no-scrollbar min-w-0 flex-1">
        {undoRedoControls}
        {items.map(renderActionButton)}
      </div>
      {trailing && <div className="shrink-0 flex items-center gap-1">{trailing}</div>}
    </div>
  );
}
