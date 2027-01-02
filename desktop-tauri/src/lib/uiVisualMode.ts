import React, { createContext, useContext } from "react";
import { DEFAULT_DESKTOP_APP_ICON } from "./appIcons";
import type { ThemeStylePref } from "./types";

export interface UiVisualMode {
  themeStyle: ThemeStylePref;
  lightweight: boolean;
  /** Reactive dark-mode flag propagated from App so brand icons never read stale DOM classes during render. */
  isDark?: boolean;
  /** User's explicit 佬友定制 toggle value (persisted independently). */
  hideMascotPref: boolean;
  /** Effective mascot suppression: true when user enabled hideMascot OR lightweight theme is active. */
  hideMascot: boolean;
  /** Effective UI & avatar animation allowance: false when disabled by user OR lightweight theme is active. */
  enableAnimations: boolean;
  /** Suppresses user avatar image loading & collapses reading/feed avatar slots (LD-131). */
  hideAvatars?: boolean;
  /** Auto-collapses top & bottom bars on downward scroll in feed & reader (LD-050). */
  focusScrollAutoHide?: boolean;
}

export function normalizeThemeStyle(raw?: string | null): ThemeStylePref {
  return raw?.trim().toLowerCase() === "lightweight" ? "lightweight" : "standard";
}

export function resolveUiVisualMode(
  themeStyleRaw?: string | null,
  hideMascotPref?: boolean,
  enableAnimationsPref = true,
  isDark?: boolean,
  extra?: {
    hideAvatars?: boolean;
    focusScrollAutoHide?: boolean;
  }
): UiVisualMode {
  const themeStyle = normalizeThemeStyle(themeStyleRaw);
  const lightweight = themeStyle === "lightweight";
  const pref = Boolean(hideMascotPref);
  return {
    themeStyle,
    lightweight,
    ...(typeof isDark === "boolean" ? { isDark } : {}),
    hideMascotPref: pref,
    hideMascot: pref || lightweight,
    enableAnimations: !lightweight && enableAnimationsPref !== false,
    ...(typeof extra?.hideAvatars === "boolean" ? { hideAvatars: extra.hideAvatars } : {}),
    ...(typeof extra?.focusScrollAutoHide === "boolean"
      ? { focusScrollAutoHide: extra.focusScrollAutoHide }
      : {}),
  };
}

const DEFAULT_UI_VISUAL_MODE: UiVisualMode = {
  themeStyle: "standard",
  lightweight: false,
  hideMascotPref: false,
  hideMascot: false,
  enableAnimations: true,
  hideAvatars: false,
  focusScrollAutoHide: false,
};

export const UiVisualModeContext = createContext<UiVisualMode>(DEFAULT_UI_VISUAL_MODE);

export function useUiVisualMode(): UiVisualMode {
  return useContext(UiVisualModeContext);
}

export const UiVisualModeProvider: React.FC<{
  value: UiVisualMode;
  children?: React.ReactNode;
}> = ({ value, children }) =>
  React.createElement(UiVisualModeContext.Provider, { value }, children);

export const DesktopAppIconContext = createContext<string>(DEFAULT_DESKTOP_APP_ICON);

export function useDesktopAppIcon(): string {
  return useContext(DesktopAppIconContext);
}

export const DesktopAppIconProvider: React.FC<{
  value: string;
  children?: React.ReactNode;
}> = ({ value, children }) =>
  React.createElement(DesktopAppIconContext.Provider, { value }, children);
