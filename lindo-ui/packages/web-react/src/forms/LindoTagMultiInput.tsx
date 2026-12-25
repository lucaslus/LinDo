import React, { useId, useMemo, useRef, useState } from "react";
import { LindoTagChip } from "../primitives/LindoCommunityPrimitives";
import { cn, isImeComposing } from "../utils/cn";

export interface LindoTagMultiInputProps {
  tags: readonly string[];
  onChange: (nextTags: string[]) => void;
  /** Optional quick suggestions (automatically excludes already-selected tags). */
  suggestions?: readonly string[];
  maxTags?: number;
  label?: string;
  placeholder?: string;
  helperText?: string;
  errorText?: string;
  /** When `false`, only tags present in `suggestions` can be committed (default `true`). */
  allowCustom?: boolean;
  disabled?: boolean;
  testId?: string;
  className?: string;
}

function normalizeTag(raw: string): string {
  return raw
    .trim()
    .replace(/^#+/, "")
    .replace(/[,，]+$/g, "")
    .trim();
}

/**
 * Multi-tag token input (`LD-TAG-MULTI-INPUT`):
 * - IME-safe Enter / Comma / Tab creates tags; Backspace on empty input removes last tag
 * - Strips leading `#`, deduplicates case-insensitively, enforces `maxTags`, and reuses `LindoTagChip`
 */
export function LindoTagMultiInput({
  tags,
  onChange,
  suggestions = [],
  maxTags = 5,
  label,
  placeholder = "输入标签后回车添加…",
  helperText,
  errorText,
  allowCustom = true,
  disabled = false,
  testId,
  className,
}: LindoTagMultiInputProps): React.ReactElement {
  const inputId = useId();
  const [draft, setDraft] = useState("");
  const composingRef = useRef(false);
  const atLimit = tags.length >= maxTags;
  const hasError = Boolean(errorText);

  const lowerSelected = useMemo(() => new Set(tags.map((t) => t.toLowerCase())), [tags]);

  const filteredSuggestions = useMemo(
    () =>
      suggestions.filter((s) => {
        const clean = normalizeTag(s);
        return clean.length > 0 && !lowerSelected.has(clean.toLowerCase());
      }),
    [suggestions, lowerSelected]
  );

  const commitTag = (raw: string): boolean => {
    if (disabled || atLimit) return false;
    const clean = normalizeTag(raw);
    if (!clean) return false;
    if (lowerSelected.has(clean.toLowerCase())) {
      setDraft("");
      return false;
    }
    if (!allowCustom) {
      const matched = filteredSuggestions.find(
        (s) => normalizeTag(s).toLowerCase() === clean.toLowerCase()
      );
      if (!matched) return false;
      onChange([...tags, normalizeTag(matched)]);
      setDraft("");
      return true;
    }
    onChange([...tags, clean]);
    setDraft("");
    return true;
  };

  const removeTag = (target: string) => {
    if (disabled) return;
    onChange(tags.filter((t) => t !== target));
  };

  return (
    <div data-testid={testId} className={cn("flex flex-col gap-1.5 w-full min-w-0", className)}>
      {label && (
        <div className="flex items-center justify-between gap-2">
          <label
            htmlFor={inputId}
            className="lindo-text-meta font-medium"
            style={{ color: "var(--lindo-ink-secondary)" }}
          >
            {label}
          </label>
          <span className="lindo-text-caption tabular-nums" style={{ color: "var(--lindo-ink-tertiary)" }}>
            {tags.length} / {maxTags}
          </span>
        </div>
      )}

      <div
        className={cn(
          "flex flex-wrap items-center gap-1.5 px-2.5 py-1.5 focus-within:ring-1",
          disabled && "opacity-50"
        )}
        style={{
          minHeight: "38px",
          backgroundColor: "var(--lindo-subtle-surface)",
          border: `var(--lindo-hairline-width) solid ${
            hasError ? "var(--lindo-danger-border)" : "var(--lindo-hairline)"
          }`,
          borderRadius: "var(--lindo-radius-sm)",
          ["--tw-ring-color" as string]: hasError ? "var(--lindo-danger)" : "var(--lindo-accent)",
        }}
      >
        {tags.map((tag) => (
          <LindoTagChip
            key={tag}
            tag={tag}
            compact
            onRemove={disabled ? undefined : () => removeTag(tag)}
            removeLabel={`移除标签 ${tag}`}
          />
        ))}
        <input
          id={inputId}
          type="text"
          value={draft}
          disabled={disabled || atLimit}
          aria-invalid={hasError || undefined}
          placeholder={atLimit ? `最多添加 ${maxTags} 个标签` : placeholder}
          onCompositionStart={() => {
            composingRef.current = true;
          }}
          onCompositionEnd={(e) => {
            composingRef.current = false;
            const val = e.currentTarget.value;
            if (/[,，]$/.test(val)) {
              commitTag(val);
            } else {
              setDraft(val);
            }
          }}
          onChange={(e) => {
            const val = e.target.value;
            if (!composingRef.current && /[,，]$/.test(val)) {
              commitTag(val);
            } else {
              setDraft(val);
            }
          }}
          onKeyDown={(e) => {
            if (isImeComposing(e)) return;
            if (e.key === "Enter" || e.key === "Tab") {
              if (draft.trim()) {
                e.preventDefault();
                commitTag(draft);
              }
            } else if (e.key === "Backspace" && draft === "" && tags.length > 0) {
              e.preventDefault();
              onChange(tags.slice(0, -1));
            }
          }}
          className="flex-1 min-w-[110px] bg-transparent border-0 outline-none lindo-text-sub py-0.5"
          style={{ color: "var(--lindo-ink-primary)" }}
        />
      </div>

      {filteredSuggestions.length > 0 && !atLimit && !disabled && (
        <div className="flex flex-wrap items-center gap-1.5 pt-0.5" data-lindo-tag-suggestions="true">
          <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
            推荐：
          </span>
          {filteredSuggestions.map((sug) => (
            <LindoTagChip
              key={sug}
              tag={sug}
              compact
              onClick={() => commitTag(sug)}
            />
          ))}
        </div>
      )}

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
