import React from "react";
import { LINDO_ICONS, type LindoIconName, type LindoIconSpec } from "../tokens/icons";
import { getRegisteredLindoIcon, type LindoAnyIconName } from "./LindoExtensibility";
import { LindoIconSvg } from "./LindoIconSvg";
import { useLindoCustomIcons } from "./LindoThemeProvider";

const warnedUnknownIcons = new Set<string>();

export interface LindoIconProps extends Omit<React.SVGProps<SVGSVGElement>, "name"> {
  /** Any of the 157 canonical Lindo icons, or a runtime-registered custom icon name. */
  name?: LindoAnyIconName;
  /**
   * Optional icon spec. Note: for strict tree-shaking without bundling `LINDO_ICONS`,
   * import `{ LindoIconSvg, HomeIcon } from "@lindo/ui-react/icons"`.
   */
  spec?: LindoIconSpec;
  size?: number;
  label?: string;
}

/**
 * Dynamic name-based icon renderer resolving Provider custom icons -> runtime registry -> 157 built-ins.
 * For zero-table tree-shaking, prefer `LindoIconSvg` imported from `@lindo/ui-react/icons`.
 */
export const LindoIcon = React.memo(function LindoIcon({
  name,
  spec: explicitSpec,
  size = 16,
  label,
  className,
  ...rest
}: LindoIconProps): React.ReactElement {
  const customIcons = useLindoCustomIcons();
  let spec: LindoIconSpec | undefined = explicitSpec;

  if (!spec && name) {
    spec =
      (Object.hasOwn(customIcons, name) ? customIcons[name] : undefined) ??
      getRegisteredLindoIcon(name) ??
      (Object.hasOwn(LINDO_ICONS, name) ? LINDO_ICONS[name as LindoIconName] : undefined);
    if (!spec) {
      const nodeEnv = (globalThis as { process?: { env?: { NODE_ENV?: string } } }).process?.env?.NODE_ENV;
      if (nodeEnv !== "production" && !warnedUnknownIcons.has(name)) {
        warnedUnknownIcons.add(name);
        console.warn(`[lindo-ui] Unknown LindoIcon name "${name}"; falling back to InfoCircle.`);
      }
      spec = LINDO_ICONS.InfoCircle;
    }
  }
  const resolved = spec ?? LINDO_ICONS.InfoCircle;

  return <LindoIconSvg spec={resolved} size={size} label={label} className={className} {...rest} />;
});
