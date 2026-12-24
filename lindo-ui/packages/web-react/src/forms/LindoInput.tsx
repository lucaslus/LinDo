import React, { useId } from "react";
import { LindoIcon } from "../foundations/LindoIcon";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { LindoKbd } from "../primitives/LindoFeedbackPrimitives";
import type { LindoIconName, LindoIconSpec } from "../tokens/icons";
import { CloseIcon, SearchIcon } from "../tokens/iconSpecs";
import { cn, isImeComposing } from "../utils/cn";

export interface LindoInputProps extends Omit<React.InputHTMLAttributes<HTMLInputElement>, "onSubmit"> {
  label?: string;
  helperText?: string;
  errorText?: string;
  leadingIcon?: LindoIconName | LindoIconSpec;
  trailingSlot?: React.ReactNode;
  clearable?: boolean;
  onClear?: () => void;
  /** Fired on Enter ONLY when IME is not composing. */
  onSubmitEnter?: (value: string) => void;
  testId?: string;
}

export function LindoInput({
  label,
  helperText,
  errorText,
  leadingIcon,
  trailingSlot,
  clearable = false,
  onClear,
  onSubmitEnter,
  testId,
  value,
  onKeyDown,
  disabled,
  className,
  id,
  ...rest
}: LindoInputProps): React.ReactElement {
  const autoId = useId();
  const inputId = id ?? autoId;
  const hasValue = typeof value === "string" && value.length > 0;
  const hasError = Boolean(errorText);

  return (
    <div className={cn("flex flex-col gap-1.5 w-full", className)}>
      {label && (
        <label
          htmlFor={inputId}
          className="lindo-text-meta font-medium"
          style={{ color: "var(--lindo-ink-secondary)" }}
        >
          {label}
        </label>
      )}
      <div
        className={cn(
          "flex items-center gap-2 px-3 transition-colors duration-150 focus-within:ring-1",
          disabled && "opacity-50"
        )}
        style={{
          minHeight: "38px",
          borderRadius: "var(--lindo-radius-sm)",
          backgroundColor: "var(--lindo-subtle-surface)",
          border: `var(--lindo-hairline-width) solid ${hasError ? "var(--lindo-danger-border)" : "var(--lindo-hairline)"}`,
          ["--tw-ring-color" as string]: hasError ? "var(--lindo-danger)" : "var(--lindo-accent)",
        }}
      >
        {leadingIcon &&
          (typeof leadingIcon === "string" ? (
            <LindoIcon
              name={leadingIcon}
              size={15}
              style={{ color: "var(--lindo-ink-tertiary)" }}
            />
          ) : (
            <LindoIconSvg
              spec={leadingIcon}
              size={15}
              style={{ color: "var(--lindo-ink-tertiary)" }}
            />
          ))}
        <input
          id={inputId}
          data-testid={testId}
          value={value}
          disabled={disabled}
          aria-invalid={hasError || undefined}
          onKeyDown={(e) => {
            onKeyDown?.(e);
            if (!e.defaultPrevented && e.key === "Enter" && !isImeComposing(e)) {
              onSubmitEnter?.(e.currentTarget.value);
            }
          }}
          className="flex-1 min-w-0 bg-transparent border-0 outline-none lindo-text-sub py-1.5"
          style={{ color: "var(--lindo-ink-primary)" }}
          {...rest}
        />
        {clearable && hasValue && !disabled && (
          <button
            type="button"
            aria-label="清空输入"
            onClick={onClear}
            className="inline-flex items-center justify-center w-7 h-7 border-0 bg-transparent cursor-pointer lindo-interactive lindo-focus-ring lindo-touch-target"
            style={{
              color: "var(--lindo-ink-tertiary)",
              borderRadius: "var(--lindo-radius-xs)",
            }}
          >
            <LindoIconSvg spec={CloseIcon} size={13} />
          </button>
        )}
        {trailingSlot}
      </div>
      {hasError ? (
        <span role="alert" className="lindo-text-caption" style={{ color: "var(--lindo-danger)" }}>
          {errorText}
        </span>
      ) : helperText ? (
        <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
          {helperText}
        </span>
      ) : null}
    </div>
  );
}

export interface LindoSearchInputProps extends Omit<LindoInputProps, "leadingIcon"> {
  shortcutHint?: string;
}

export function LindoSearchInput({
  shortcutHint,
  trailingSlot,
  clearable = true,
  placeholder = "搜索话题、#标签、@用户 或粘贴帖子链接…",
  ...rest
}: LindoSearchInputProps): React.ReactElement {
  return (
    <LindoInput
      leadingIcon={SearchIcon}
      clearable={clearable}
      placeholder={placeholder}
      trailingSlot={
        <>
          {trailingSlot}
          {shortcutHint && <LindoKbd>{shortcutHint}</LindoKbd>}
        </>
      }
      {...rest}
    />
  );
}

export interface LindoTextAreaProps extends React.TextareaHTMLAttributes<HTMLTextAreaElement> {
  label?: string;
  helperText?: string;
  errorText?: string;
  maxLength?: number;
  showCount?: boolean;
  /** Ctrl/Cmd+Enter quick submit, guarded against IME composition. */
  onQuickSubmit?: (value: string) => void;
  testId?: string;
}

export function LindoTextArea({
  label,
  helperText,
  errorText,
  maxLength,
  showCount = false,
  onQuickSubmit,
  testId,
  value,
  onKeyDown,
  disabled,
  rows = 4,
  className,
  id,
  ...rest
}: LindoTextAreaProps): React.ReactElement {
  const autoId = useId();
  const areaId = id ?? autoId;
  const hasError = Boolean(errorText);
  const length = typeof value === "string" ? value.length : 0;

  return (
    <div className={cn("flex flex-col gap-1.5 w-full", className)}>
      {label && (
        <label
          htmlFor={areaId}
          className="lindo-text-meta font-medium"
          style={{ color: "var(--lindo-ink-secondary)" }}
        >
          {label}
        </label>
      )}
      <div
        className={cn("px-3 py-2 focus-within:ring-1", disabled && "opacity-50")}
        style={{
          borderRadius: "var(--lindo-radius-sm)",
          backgroundColor: "var(--lindo-subtle-surface)",
          border: `var(--lindo-hairline-width) solid ${hasError ? "var(--lindo-danger-border)" : "var(--lindo-hairline)"}`,
          ["--tw-ring-color" as string]: hasError ? "var(--lindo-danger)" : "var(--lindo-accent)",
        }}
      >
        <textarea
          id={areaId}
          data-testid={testId}
          rows={rows}
          value={value}
          maxLength={maxLength}
          disabled={disabled}
          aria-invalid={hasError || undefined}
          onKeyDown={(e) => {
            onKeyDown?.(e);
            if (!e.defaultPrevented && (e.metaKey || e.ctrlKey) && e.key === "Enter" && !isImeComposing(e)) {
              onQuickSubmit?.(e.currentTarget.value);
            }
          }}
          className="w-full bg-transparent border-0 outline-none resize-y lindo-text-body"
          style={{ color: "var(--lindo-ink-primary)" }}
          {...rest}
        />
      </div>
      <div className="flex items-center justify-between gap-2">
        {hasError ? (
          <span role="alert" className="lindo-text-caption" style={{ color: "var(--lindo-danger)" }}>
            {errorText}
          </span>
        ) : helperText ? (
          <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
            {helperText}
          </span>
        ) : (
          <span />
        )}
        {showCount && (
          <span className="lindo-text-caption tabular-nums" style={{ color: "var(--lindo-ink-tertiary)" }}>
            {maxLength ? `${length} / ${maxLength}` : length}
          </span>
        )}
      </div>
    </div>
  );
}
