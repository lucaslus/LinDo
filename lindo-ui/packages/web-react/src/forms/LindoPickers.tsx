import React, { useEffect, useId, useMemo, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { useOverlayBehavior } from "../overlays/useOverlayBehavior";
import { LindoChip } from "../primitives/LindoBadge";
import {
  CalendarIcon,
  CheckIcon,
  ChevronDownIcon,
  ChevronLeftIcon,
  ChevronRightIcon,
  ChevronUpIcon,
} from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export interface LindoSelectOption<T extends string> {
  readonly value: T;
  readonly label: string;
  readonly description?: string;
}

export interface LindoSelectProps<T extends string> {
  options: readonly LindoSelectOption<T>[];
  value: T;
  onChange: (next: T) => void;
  label?: string;
  placeholder?: string;
  disabled?: boolean;
  testId?: string;
  className?: string;
}

/** Themed custom select anchored via document.body Portal (participates in shared LIFO Escape stack). */
export function LindoSelect<T extends string>({
  options,
  value,
  onChange,
  label,
  placeholder = "请选择",
  disabled = false,
  testId,
  className,
}: LindoSelectProps<T>): React.ReactElement {
  const [open, setOpen] = useState(false);
  const triggerRef = useRef<HTMLButtonElement | null>(null);
  const menuRef = useRef<HTMLDivElement | null>(null);
  const [pos, setPos] = useState({ top: 0, left: 0, width: 180 });
  const labelId = useId();
  const selected = options.find((o) => o.value === value);

  const closeSelect = (restoreFocus: boolean) => {
    setOpen(false);
    if (restoreFocus) {
      requestAnimationFrame(() => triggerRef.current?.focus({ preventScroll: true }));
    }
  };

  useOverlayBehavior({
    open,
    onClose: () => closeSelect(true),
    containerRef: menuRef,
    trapFocus: false,
    lockScroll: false,
  });

  useEffect(() => {
    if (!open) return;
    const rect = triggerRef.current?.getBoundingClientRect();
    if (rect) {
      setPos({
        top: Math.min(window.innerHeight - 220, rect.bottom + 6),
        left: Math.max(8, Math.min(window.innerWidth - rect.width - 8, rect.left)),
        width: Math.max(160, rect.width),
      });
    }
    const onDocDown = (e: MouseEvent) => {
      const target = e.target as Node;
      if (triggerRef.current?.contains(target) || menuRef.current?.contains(target)) return;
      closeSelect(false);
    };
    document.addEventListener("mousedown", onDocDown);
    const raf = requestAnimationFrame(() => {
      const target =
        menuRef.current?.querySelector<HTMLButtonElement>('[role="option"][aria-selected="true"]') ??
        menuRef.current?.querySelector<HTMLButtonElement>('[role="option"]');
      target?.focus({ preventScroll: true });
    });
    return () => {
      cancelAnimationFrame(raf);
      document.removeEventListener("mousedown", onDocDown);
    };
  }, [open]);

  const handleListKeyDown = (e: React.KeyboardEvent<HTMLDivElement>) => {
    const nodes = Array.from(menuRef.current?.querySelectorAll<HTMLButtonElement>('[role="option"]') ?? []);
    if (nodes.length === 0) return;
    const idx = nodes.findIndex((el) => el === document.activeElement);
    if (e.key === "ArrowDown") {
      e.preventDefault();
      const next = idx < 0 ? 0 : (idx + 1) % nodes.length;
      nodes[next]?.focus();
    } else if (e.key === "ArrowUp") {
      e.preventDefault();
      const prev = idx < 0 ? nodes.length - 1 : (idx - 1 + nodes.length) % nodes.length;
      nodes[prev]?.focus();
    } else if (e.key === "Home") {
      e.preventDefault();
      nodes[0]?.focus();
    } else if (e.key === "End") {
      e.preventDefault();
      nodes[nodes.length - 1]?.focus();
    }
  };

  return (
    <div className={cn("flex flex-col gap-1.5", className)}>
      {label && (
        <span id={labelId} className="lindo-text-meta font-medium" style={{ color: "var(--lindo-ink-secondary)" }}>
          {label}
        </span>
      )}
        <button
        ref={triggerRef}
        type="button"
        disabled={disabled}
        data-testid={testId}
        aria-haspopup="listbox"
        aria-expanded={open}
        aria-labelledby={label ? labelId : undefined}
        onClick={() => !disabled && setOpen((v) => !v)}
        onKeyDown={(e) => {
          if (!disabled && !open && (e.key === "ArrowDown" || e.key === "ArrowUp")) {
            e.preventDefault();
            setOpen(true);
          }
        }}
        className={cn(
          "inline-flex items-center justify-between gap-2 px-3 lindo-text-sub lindo-interactive lindo-focus-ring lindo-touch-target",
          disabled ? "opacity-45 cursor-default" : "cursor-pointer"
        )}
        style={{
          minHeight: "38px",
          minWidth: "140px",
          borderRadius: "var(--lindo-radius-sm)",
          backgroundColor: "var(--lindo-subtle-surface)",
          border: `var(--lindo-hairline-width) solid ${open ? "var(--lindo-accent)" : "var(--lindo-hairline)"}`,
          color: selected ? "var(--lindo-ink-primary)" : "var(--lindo-ink-tertiary)",
        }}
      >
        <span className="truncate">{selected?.label ?? placeholder}</span>
        <LindoIconSvg
          spec={open ? ChevronUpIcon : ChevronDownIcon}
          size={14}
          style={{ color: "var(--lindo-ink-tertiary)" }}
        />
      </button>

      {open &&
        typeof document !== "undefined" &&
        createPortal(
          <div
            ref={menuRef}
            role="listbox"
            onKeyDown={handleListKeyDown}
            className="fixed py-1 overflow-y-auto"
            style={{
              top: `${pos.top}px`,
              left: `${pos.left}px`,
              width: `${pos.width}px`,
              maxHeight: "240px",
              zIndex: "var(--lindo-z-popover)",
              backgroundColor: "var(--lindo-elevated-surface)",
              border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
              borderRadius: "var(--lindo-radius-sm)",
              boxShadow: "var(--lindo-shadow-popover)",
            }}
          >
            {options.map((opt) => {
              const active = opt.value === value;
              return (
                <button
                  key={opt.value}
                  type="button"
                  role="option"
                  aria-selected={active}
                  onClick={() => {
                    onChange(opt.value);
                    closeSelect(true);
                  }}
                  className="flex items-center justify-between gap-2 w-full px-3 py-2 text-left border-0 cursor-pointer lindo-interactive lindo-focus-ring lindo-touch-target"
                  style={{
                    minHeight: "36px",
                    backgroundColor: active ? "var(--lindo-selected-row-bg)" : "transparent",
                    color: active ? "var(--lindo-accent)" : "var(--lindo-ink-primary)",
                  }}
                >
                  <span className="flex flex-col min-w-0">
                    <span className="lindo-text-sub truncate">{opt.label}</span>
                    {opt.description && (
                      <span className="lindo-text-caption truncate" style={{ color: "var(--lindo-ink-tertiary)" }}>
                        {opt.description}
                      </span>
                    )}
                  </span>
                  {active && <LindoIconSvg spec={CheckIcon} size={14} />}
                </button>
              );
            })}
          </div>,
          document.body
        )}
    </div>
  );
}

export interface LindoDatePreset {
  readonly label: string;
  readonly value: string; // YYYY-MM-DD
}

export interface LindoDatePickerProps {
  /** ISO YYYY-MM-DD */
  value: string;
  onChange: (nextIso: string) => void;
  label?: string;
  presets?: readonly LindoDatePreset[];
  errorText?: string;
  disabled?: boolean;
  testId?: string;
  className?: string;
}

function formatIso(year: number, monthIndex: number, day: number): string {
  const m = String(monthIndex + 1).padStart(2, "0");
  const d = String(day).padStart(2, "0");
  return `${year}-${m}-${d}`;
}

function parseIso(iso: string): { year: number; month: number; day: number } {
  const m = iso.match(/^(\d{4})-(\d{2})-(\d{2})$/);
  if (m) {
    return { year: Number(m[1]), month: Number(m[2]) - 1, day: Number(m[3]) };
  }
  const now = new Date();
  return { year: now.getFullYear(), month: now.getMonth(), day: now.getDate() };
}

const WEEKDAYS = ["一", "二", "三", "四", "五", "六", "日"] as const;

/** Fluid themed DatePicker with Portal calendar popover & <=6 quick preset chips (zero 18px ± or 82px fixed-width anti-patterns). */
export function LindoDatePicker({
  value,
  onChange,
  label,
  presets,
  errorText,
  disabled = false,
  testId,
  className,
}: LindoDatePickerProps): React.ReactElement {
  const parsed = useMemo(() => parseIso(value), [value]);
  const [open, setOpen] = useState(false);
  const [viewYear, setViewYear] = useState(parsed.year);
  const [viewMonth, setViewMonth] = useState(parsed.month);
  const triggerRef = useRef<HTMLButtonElement | null>(null);
  const popRef = useRef<HTMLDivElement | null>(null);
  const [pos, setPos] = useState({ top: 0, left: 0 });

  useOverlayBehavior({
    open,
    onClose: () => {
      setOpen(false);
      requestAnimationFrame(() => triggerRef.current?.focus({ preventScroll: true }));
    },
    containerRef: popRef,
    trapFocus: false,
    lockScroll: false,
  });

  useEffect(() => {
    setViewYear(parsed.year);
    setViewMonth(parsed.month);
  }, [parsed.year, parsed.month]);

  useEffect(() => {
    if (!open) return;
    const rect = triggerRef.current?.getBoundingClientRect();
    if (rect) {
      setPos({
        top: Math.min(window.innerHeight - 290, rect.bottom + 6),
        left: Math.max(8, Math.min(window.innerWidth - 280, rect.left)),
      });
    }
    const onDown = (e: MouseEvent) => {
      const target = e.target as Node;
      if (triggerRef.current?.contains(target) || popRef.current?.contains(target)) return;
      setOpen(false);
    };
    document.addEventListener("mousedown", onDown);
    return () => {
      document.removeEventListener("mousedown", onDown);
    };
  }, [open]);

  const calendarCells = useMemo(() => {
    const firstDow = (new Date(viewYear, viewMonth, 1).getDay() + 6) % 7; // Monday = 0
    const daysInMonth = new Date(viewYear, viewMonth + 1, 0).getDate();
    const cells: Array<number | null> = [];
    for (let i = 0; i < firstDow; i++) cells.push(null);
    for (let d = 1; d <= daysInMonth; d++) cells.push(d);
    return cells;
  }, [viewYear, viewMonth]);

  const shiftMonth = (delta: number) => {
    const d = new Date(viewYear, viewMonth + delta, 1);
    setViewYear(d.getFullYear());
    setViewMonth(d.getMonth());
  };

  return (
    <div className={cn("flex flex-col gap-2", className)}>
      {label && (
        <span className="lindo-text-meta font-medium" style={{ color: "var(--lindo-ink-secondary)" }}>
          {label}
        </span>
      )}
      <div className="flex flex-wrap items-center gap-2">
        <button
          ref={triggerRef}
          type="button"
          disabled={disabled}
          data-testid={testId}
          aria-expanded={open}
          onClick={() => !disabled && setOpen((v) => !v)}
          className={cn(
            "inline-flex items-center gap-2 px-3 lindo-text-sub tabular-nums lindo-interactive lindo-focus-ring lindo-touch-target",
            disabled ? "opacity-45 cursor-default" : "cursor-pointer"
          )}
          style={{
            minHeight: "38px",
            minWidth: "148px",
            borderRadius: "var(--lindo-radius-sm)",
            backgroundColor: "var(--lindo-subtle-surface)",
            border: `var(--lindo-hairline-width) solid ${
              errorText ? "var(--lindo-danger-border)" : open ? "var(--lindo-accent)" : "var(--lindo-hairline)"
            }`,
            color: "var(--lindo-ink-primary)",
          }}
        >
          <LindoIconSvg spec={CalendarIcon} size={15} style={{ color: "var(--lindo-ink-secondary)" }} />
          <span>{value || "选择日期"}</span>
        </button>

        {presets && presets.length > 0 && (
          <div className="flex flex-wrap items-center gap-1.5">
            {presets.slice(0, 6).map((p) => (
              <LindoChip
                key={p.label}
                selected={p.value === value}
                onClick={() => onChange(p.value)}
                disabled={disabled}
              >
                {p.label}
              </LindoChip>
            ))}
          </div>
        )}
      </div>

      {errorText && (
        <span role="alert" className="lindo-text-caption" style={{ color: "var(--lindo-danger)" }}>
          {errorText}
        </span>
      )}

      {open &&
        typeof document !== "undefined" &&
        createPortal(
          <div
            ref={popRef}
            role="dialog"
            aria-label="选择日期"
            className="fixed p-3 w-[268px]"
            style={{
              top: `${pos.top}px`,
              left: `${pos.left}px`,
              zIndex: "var(--lindo-z-popover)",
              backgroundColor: "var(--lindo-elevated-surface)",
              border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
              borderRadius: "var(--lindo-radius-sm)",
              boxShadow: "var(--lindo-shadow-popover)",
            }}
          >
            <div className="flex items-center justify-between mb-2">
              <button
                type="button"
                aria-label="上个月"
                onClick={() => shiftMonth(-1)}
                className="inline-flex items-center justify-center w-8 h-8 border-0 bg-transparent cursor-pointer lindo-interactive lindo-focus-ring lindo-touch-target"
                style={{ color: "var(--lindo-ink-secondary)", borderRadius: "var(--lindo-radius-xs)" }}
              >
                <LindoIconSvg spec={ChevronLeftIcon} size={14} />
              </button>
              <span className="lindo-text-sub font-semibold tabular-nums" style={{ color: "var(--lindo-ink-primary)" }}>
                {viewYear} 年 {viewMonth + 1} 月
              </span>
              <button
                type="button"
                aria-label="下个月"
                onClick={() => shiftMonth(1)}
                className="inline-flex items-center justify-center w-8 h-8 border-0 bg-transparent cursor-pointer lindo-interactive lindo-focus-ring lindo-touch-target"
                style={{ color: "var(--lindo-ink-secondary)", borderRadius: "var(--lindo-radius-xs)" }}
              >
                <LindoIconSvg spec={ChevronRightIcon} size={14} />
              </button>
            </div>
            <div className="grid grid-cols-7 gap-0.5 mb-1 text-center">
              {WEEKDAYS.map((w) => (
                <span key={w} className="lindo-text-caption py-1" style={{ color: "var(--lindo-ink-tertiary)" }}>
                  {w}
                </span>
              ))}
            </div>
            <div className="grid grid-cols-7 gap-0.5">
              {calendarCells.map((day, idx) => {
                if (day === null) return <span key={`e_${idx}`} />;
                const iso = formatIso(viewYear, viewMonth, day);
                const selected = iso === value;
                return (
                  <button
                    key={iso}
                    type="button"
                    aria-pressed={selected}
                    onClick={() => {
                      onChange(iso);
                      setOpen(false);
                      requestAnimationFrame(() => triggerRef.current?.focus({ preventScroll: true }));
                    }}
                    className="h-8 border-0 cursor-pointer tabular-nums lindo-text-meta lindo-interactive lindo-focus-ring lindo-touch-target"
                    style={{
                      borderRadius: "var(--lindo-radius-xs)",
                      backgroundColor: selected ? "var(--lindo-publish-bg)" : "transparent",
                      color: selected ? "var(--lindo-publish-fg)" : "var(--lindo-ink-primary)",
                      fontWeight: selected ? 600 : 400,
                    }}
                  >
                    {day}
                  </button>
                );
              })}
            </div>
          </div>,
          document.body
        )}
    </div>
  );
}
