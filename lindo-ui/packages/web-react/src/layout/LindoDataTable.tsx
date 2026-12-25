import React from "react";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import { cn } from "../utils/cn";

export type LindoTableAlign = "start" | "center" | "end";

export interface LindoTableColumn {
  readonly key: string;
  readonly header: string;
  readonly align?: LindoTableAlign;
  /** Minimum column width in pixels (default `88`). */
  readonly minWidth?: number;
}

export interface LindoTableRow {
  readonly id: string;
  readonly cells: readonly string[];
}

export interface LindoDataTableProps {
  columns: readonly LindoTableColumn[];
  rows: readonly LindoTableRow[];
  caption?: string;
  dense?: boolean;
  striped?: boolean;
  emptyLabel?: string;
  testId?: string;
  className?: string;
}

function resolveTextAlign(align: LindoTableAlign | undefined): "left" | "center" | "right" {
  if (align === "center") return "center";
  if (align === "end") return "right";
  return "left";
}

/**
 * Structured responsive data table (`LD-DATA-TABLE`):
 * - Horizontal scroll container with 0.5px hairline borders & guaranteed column `minWidth`
 * - Semantic `<table>` with `tabular-nums` on `"end"`-aligned numeric columns
 * - Zero `LINDO_ICONS` import (100% tree-shakeable)
 */
export function LindoDataTable({
  columns,
  rows,
  caption,
  dense = false,
  striped = false,
  emptyLabel = "暂无数据",
  testId,
  className,
}: LindoDataTableProps): React.ReactElement {
  const { density } = useLindoTheme();
  const radius = density === "lightweight" ? "0px" : "var(--lindo-radius-sm)";
  const cellPadding = dense ? "6px 10px" : "9px 12px";

  return (
    <div
      data-testid={testId}
      className={cn("w-full overflow-x-auto lindo-scroll", className)}
      style={{
        borderRadius: radius,
        border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
        backgroundColor: "var(--lindo-card-surface)",
      }}
    >
      <table
        className="w-full border-collapse"
        style={{
          fontSize: "calc(13.5px * var(--lindo-font-scale-reading))",
          lineHeight: "20px",
          color: "var(--lindo-ink-body)",
        }}
      >
        {caption && (
          <caption
            className="text-left px-3 py-2 lindo-text-caption"
            style={{
              captionSide: "top",
              color: "var(--lindo-ink-secondary)",
              borderBottom: "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)",
            }}
          >
            {caption}
          </caption>
        )}

        {columns.length > 0 && (
          <thead>
            <tr style={{ backgroundColor: "var(--lindo-subtle-surface)" }}>
              {columns.map((col, colIdx) => {
                const minWidth = Math.max(40, col.minWidth ?? 88);
                return (
                  <th
                    key={col.key}
                    scope="col"
                    className={cn(
                      "font-semibold align-middle",
                      col.align === "end" && "tabular-nums"
                    )}
                    style={{
                      minWidth: `${minWidth}px`,
                      padding: cellPadding,
                      textAlign: resolveTextAlign(col.align),
                      color: "var(--lindo-ink-primary)",
                      fontSize: "calc(12.5px * var(--lindo-font-scale-meta))",
                      borderBottom: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
                      borderLeft:
                        colIdx > 0
                          ? "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)"
                          : undefined,
                    }}
                  >
                    {col.header}
                  </th>
                );
              })}
            </tr>
          </thead>
        )}

        <tbody>
          {rows.length === 0 ? (
            <tr>
              <td
                colSpan={Math.max(1, columns.length)}
                className="text-center lindo-text-meta py-6 px-3"
                style={{ color: "var(--lindo-ink-tertiary)" }}
              >
                {emptyLabel}
              </td>
            </tr>
          ) : (
            rows.map((row, rowIdx) => (
              <tr
                key={row.id}
                style={{
                  backgroundColor:
                    striped && rowIdx % 2 === 1 ? "var(--lindo-subtle-surface)" : "transparent",
                  borderTop:
                    rowIdx > 0
                      ? "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)"
                      : undefined,
                }}
              >
                {columns.map((col, colIdx) => {
                  const minWidth = Math.max(40, col.minWidth ?? 88);
                  const value = row.cells[colIdx] ?? "";
                  return (
                    <td
                      key={`${row.id}-${col.key}`}
                      className={cn("align-top break-words", col.align === "end" && "tabular-nums")}
                      style={{
                        minWidth: `${minWidth}px`,
                        padding: cellPadding,
                        textAlign: resolveTextAlign(col.align),
                        color: "var(--lindo-ink-body)",
                        borderLeft:
                          colIdx > 0
                            ? "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)"
                            : undefined,
                      }}
                    >
                      {value}
                    </td>
                  );
                })}
              </tr>
            ))
          )}
        </tbody>
      </table>
    </div>
  );
}
