import React from "react";
import { cn } from "../utils/cn";

export interface LindoDividerProps {
  orientation?: "horizontal" | "vertical";
  soft?: boolean;
  insetStart?: number;
  className?: string;
}

export function LindoDivider({
  orientation = "horizontal",
  soft = false,
  insetStart = 0,
  className,
}: LindoDividerProps): React.ReactElement {
  const color = soft ? "var(--lindo-hairline-soft)" : "var(--lindo-hairline)";
  if (orientation === "vertical") {
    return (
      <span
        role="separator"
        aria-orientation="vertical"
        className={cn("inline-block self-stretch shrink-0", className)}
        style={{ width: "var(--lindo-hairline-width)", backgroundColor: color }}
      />
    );
  }
  return (
    <hr
      role="separator"
      aria-orientation="horizontal"
      className={cn("border-0 m-0 shrink-0", className)}
      style={{
        height: "var(--lindo-hairline-width)",
        backgroundColor: color,
        marginLeft: insetStart > 0 ? `${insetStart}px` : undefined,
      }}
    />
  );
}
