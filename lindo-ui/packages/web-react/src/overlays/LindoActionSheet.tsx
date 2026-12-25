import React from "react";
import { LindoSwitch } from "../forms/LindoToggle";
import { LindoDivider } from "../foundations/LindoDivider";
import { LindoIcon } from "../foundations/LindoIcon";
import { LindoButtonBase } from "../primitives/LindoButtonCore";
import type { LindoIconName } from "../tokens/icons";
import { cn } from "../utils/cn";
import { LindoBottomSheet } from "./LindoBottomSheet";

export interface LindoActionSheetItem {
  readonly id: string;
  readonly title: string;
  readonly subtitle?: string;
  readonly icon?: LindoIconName;
  readonly kind?: "action" | "toggle";
  readonly checked?: boolean;
  readonly destructive?: boolean;
  readonly disabled?: boolean;
  readonly dividerBefore?: boolean;
  readonly onSelect?: () => void;
  readonly onToggle?: (next: boolean) => void;
}

export interface LindoActionSheetProps {
  open: boolean;
  onClose: () => void;
  title?: string;
  subtitle?: string;
  items: readonly LindoActionSheetItem[];
  cancelLabel?: string;
  /** Automatically close sheet on `"action"` item selection (`"toggle"` rows stay open; default `true`). */
  closeOnAction?: boolean;
  testId?: string;
  className?: string;
}

/**
 * Vertical action & inline-toggle bottom sheet (`LD-ACTION-SHEET`):
 * - Built strictly on `LindoBottomSheet` (inherits LIFO Escape stack, focus trap, solid surface / zero blur)
 * - Flat hairline rows (>= 48px tall, centered when subtitle omitted), strict sibling `LindoSwitch` for toggles
 */
export function LindoActionSheet({
  open,
  onClose,
  title,
  subtitle,
  items,
  cancelLabel,
  closeOnAction = true,
  testId,
  className,
}: LindoActionSheetProps): React.ReactElement | null {
  return (
    <LindoBottomSheet
      open={open}
      onClose={onClose}
      title={title}
      subtitle={subtitle}
      ariaLabel={title ?? "操作菜单"}
      testId={testId}
      className={className}
      footer={
        cancelLabel ? (
          <LindoButtonBase variant="tonal" fullWidth onClick={onClose}>
            {cancelLabel}
          </LindoButtonBase>
        ) : undefined
      }
    >
      <div className="flex flex-col w-full py-1">
        {items.map((item, idx) => {
          const isToggle = item.kind === "toggle";
          const hasSubtitle = Boolean(item.subtitle);

          return (
            <React.Fragment key={item.id}>
              {item.dividerBefore && <LindoDivider className="my-1" />}
              {isToggle ? (
                <div
                  data-lindo-action-sheet-item={item.id}
                  className={cn(
                    "flex items-center justify-between gap-3 px-4 py-2.5 w-full",
                    item.disabled && "opacity-45"
                  )}
                  style={{ minHeight: "48px" }}
                >
                  <div className="flex items-center gap-3 min-w-0 flex-1">
                    {item.icon && (
                      <LindoIcon
                        name={item.icon}
                        size={18}
                        className="shrink-0"
                        style={{ color: "var(--lindo-ink-secondary)" }}
                      />
                    )}
                    <div className="flex flex-col justify-center min-w-0 flex-1 gap-0.5">
                      <span
                        className="lindo-text-sub font-medium truncate"
                        style={{ color: "var(--lindo-ink-primary)" }}
                      >
                        {item.title}
                      </span>
                      {hasSubtitle && (
                        <span
                          className="lindo-text-caption truncate"
                          style={{ color: "var(--lindo-ink-secondary)" }}
                        >
                          {item.subtitle}
                        </span>
                      )}
                    </div>
                  </div>
                  <LindoSwitch
                    checked={Boolean(item.checked)}
                    disabled={item.disabled}
                    label={item.title}
                    onChange={(next) => item.onToggle?.(next)}
                  />
                </div>
              ) : (
                <button
                  type="button"
                  disabled={item.disabled}
                  data-lindo-action-sheet-item={item.id}
                  onClick={() => {
                    if (item.disabled) return;
                    item.onSelect?.();
                    if (closeOnAction) onClose();
                  }}
                  className={cn(
                    "flex items-center gap-3 w-full px-4 py-2.5 text-left lindo-interactive lindo-focus-ring lindo-touch-target",
                    item.disabled ? "opacity-45 cursor-default" : "cursor-pointer"
                  )}
                  style={{
                    minHeight: "48px",
                    backgroundColor: "transparent",
                    border: "none",
                    color: item.destructive ? "var(--lindo-danger)" : "var(--lindo-ink-primary)",
                  }}
                >
                  {item.icon && (
                    <LindoIcon
                      name={item.icon}
                      size={18}
                      className="shrink-0"
                      style={{
                        color: item.destructive ? "var(--lindo-danger)" : "var(--lindo-ink-secondary)",
                      }}
                    />
                  )}
                  <span className="flex flex-col justify-center min-w-0 flex-1 gap-0.5">
                    <span className="lindo-text-sub font-medium truncate">{item.title}</span>
                    {hasSubtitle && (
                      <span
                        className="lindo-text-caption truncate"
                        style={{ color: "var(--lindo-ink-secondary)" }}
                      >
                        {item.subtitle}
                      </span>
                    )}
                  </span>
                </button>
              )}
              {idx < items.length - 1 && !items[idx + 1]?.dividerBefore && (
                <LindoDivider soft insetStart={item.icon ? 46 : 16} />
              )}
            </React.Fragment>
          );
        })}
      </div>
    </LindoBottomSheet>
  );
}
