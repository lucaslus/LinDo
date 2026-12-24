import React from "react";
import type { LindoIconSpec } from "../tokens/icons";
import { cn } from "../utils/cn";

export interface LindoIconSvgProps extends Omit<React.SVGProps<SVGSVGElement>, "name"> {
  /** Tree-shakeable vector icon spec imported from `@lindo/ui-react/icons` (e.g. `HomeIcon`). */
  spec: LindoIconSpec;
  size?: number;
  label?: string;
}

/**
 * Tree-shakeable zero-table SVG icon renderer (`@lindo/ui-react/icons` / `@lindo/ui-react/icon-svg`).
 * Never imports the full 157-icon `LINDO_ICONS` lookup map, so bundlers emit only the icons you import.
 */
export const LindoIconSvg = React.memo(function LindoIconSvg({
  spec,
  size = 16,
  label,
  className,
  ...rest
}: LindoIconSvgProps): React.ReactElement {
  return (
    <svg
      xmlns="http://www.w3.org/2000/svg"
      width={size}
      height={size}
      viewBox={spec.viewBox}
      fill="none"
      aria-hidden={label ? undefined : true}
      aria-label={label}
      role={label ? "img" : undefined}
      className={cn("shrink-0 inline-block", className)}
      {...rest}
    >
      {spec.paths.map((p, idx) => (
        <path
          key={idx}
          d={p.d}
          fill={p.fill ?? "none"}
          fillOpacity={p.fillOpacity}
          fillRule={p.fillRule}
          clipRule={p.clipRule}
          stroke={p.stroke}
          strokeWidth={p.strokeWidth}
          strokeLinecap={p.strokeLinecap}
          strokeLinejoin={p.strokeLinejoin}
          transform={p.transform}
        />
      ))}
    </svg>
  );
});
