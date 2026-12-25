// GENERATED FILE — DO NOT EDIT DIRECTLY. Edit lindo-ui/tokens/*.json and run `npm run tokens:build`.

export type LindoColorMode = "light" | "dark";
export type LindoDensityMode = "standard" | "lightweight";
export type LindoColorPresetKey = "lindo_default" | "linuxdo_web" | "soft_charcoal";
export type LindoBrandThemeKey = "WARM_ORANGE" | "OFFICIAL_GOLD" | "GEEK_BLUE" | "BAMBOO_GREEN" | "IDEAL_RED" | "SOFT_PURPLE" | "CLEAR_TEAL";
export type LindoFontScaleKey = "MINIMUM" | "SMALL" | "STANDARD" | "LARGE" | "MAXIMUM";

export interface LindoBrandThemeSpec {
  readonly key: LindoBrandThemeKey;
  readonly label: string;
  readonly swatch: string;
  readonly logoDo: string;
  readonly tabIndicator: string;
  readonly light: {
    readonly accent: string;
    readonly chipBg: string;
    readonly chipFg: string;
    readonly publishBg: string;
    readonly publishFg: string;
  };
  readonly dark: {
    readonly accent: string;
    readonly chipBg: string;
    readonly chipFg: string;
    readonly publishBg: string;
    readonly publishFg: string;
  };
}

export interface LindoSurfaceTokens {
  readonly canvas: string;
  readonly groupedCanvas: string;
  readonly cardSurface: string;
  readonly elevatedSurface: string;
  readonly feedSurface: string;
  readonly selectedRowBg: string;
  readonly subtleSurface: string;
  readonly navBarSurface: string;
  readonly tonalPill: string;
  readonly onTonalPill: string;
  readonly inkPrimary: string;
  readonly inkBody: string;
  readonly inkSecondary: string;
  readonly inkTertiary: string;
  readonly hairline: string;
  readonly hairlineSoft: string;
  readonly codeBg: string;
  readonly hoverOverlay: string;
  readonly pressOverlay: string;
}

export interface LindoSemanticTokens {
  readonly danger: string;
  readonly dangerBg: string;
  readonly dangerBorder: string;
  readonly onDanger: string;
  readonly warning: string;
  readonly warningBg: string;
  readonly warningBorder: string;
  readonly success: string;
  readonly successBg: string;
  readonly successRail: string;
  readonly info: string;
  readonly infoBg: string;
  readonly verifyTint: string;
  readonly verifyBg: string;
  readonly unreadRowTintAlpha: number;
  readonly unreadBadgeBg: string;
  readonly unreadBadgeFg: string;
  readonly unreadDot: string;
  readonly likeFg: string;
  readonly scrimModal: string;
  readonly scrimSheet: string;
  readonly scrimLightbox: string;
}

export interface LindoRadiusTokens {
  readonly none: number;
  readonly xs: number;
  readonly sm: number;
  readonly md: number;
  readonly pill: number;
}

export interface LindoTieredFontScales {
  readonly reading: number;
  readonly meta: number;
  readonly chrome: number;
}

export interface LindoResolvedPalette extends LindoSurfaceTokens, LindoSemanticTokens {
  readonly mode: LindoColorMode;
  readonly preset: LindoColorPresetKey;
  readonly density: LindoDensityMode;
  readonly brandTheme: LindoBrandThemeKey;
  readonly swatch: string;
  readonly logoDo: string;
  readonly accent: string;
  readonly activeChipBg: string;
  readonly activeChipFg: string;
  readonly publishBg: string;
  readonly publishFg: string;
  readonly radius: LindoRadiusTokens;
}

export const LINDO_BRAND_THEMES: readonly LindoBrandThemeSpec[] = [
  {
    "key": "WARM_ORANGE",
    "label": "橙",
    "swatch": "#F97316",
    "logoDo": "#F97316",
    "tabIndicator": "#F97316",
    "light": {
      "accent": "#9A3412",
      "chipBg": "#FFEDD5",
      "chipFg": "#9A3412",
      "publishBg": "#9A3412",
      "publishFg": "#FFFFFF"
    },
    "dark": {
      "accent": "#FDBA74",
      "chipBg": "#482913",
      "chipFg": "#FDBA74",
      "publishBg": "#FDBA74",
      "publishFg": "#111827"
    }
  },
  {
    "key": "OFFICIAL_GOLD",
    "label": "金",
    "swatch": "#F59E0B",
    "logoDo": "#F59E0B",
    "tabIndicator": "#F59E0B",
    "light": {
      "accent": "#B45309",
      "chipBg": "#FEF3C7",
      "chipFg": "#B45309",
      "publishBg": "#F59E0B",
      "publishFg": "#111827"
    },
    "dark": {
      "accent": "#FCD34D",
      "chipBg": "#3F2E05",
      "chipFg": "#FCD34D",
      "publishBg": "#FCD34D",
      "publishFg": "#111827"
    }
  },
  {
    "key": "GEEK_BLUE",
    "label": "蓝",
    "swatch": "#2563EB",
    "logoDo": "#2563EB",
    "tabIndicator": "#2563EB",
    "light": {
      "accent": "#1D4ED8",
      "chipBg": "#EFF6FF",
      "chipFg": "#1D4ED8",
      "publishBg": "#1D4ED8",
      "publishFg": "#FFFFFF"
    },
    "dark": {
      "accent": "#60A5FA",
      "chipBg": "#172554",
      "chipFg": "#60A5FA",
      "publishBg": "#60A5FA",
      "publishFg": "#111827"
    }
  },
  {
    "key": "BAMBOO_GREEN",
    "label": "绿",
    "swatch": "#059669",
    "logoDo": "#059669",
    "tabIndicator": "#059669",
    "light": {
      "accent": "#047857",
      "chipBg": "#ECFDF5",
      "chipFg": "#047857",
      "publishBg": "#047857",
      "publishFg": "#FFFFFF"
    },
    "dark": {
      "accent": "#34D399",
      "chipBg": "#064E3B",
      "chipFg": "#34D399",
      "publishBg": "#34D399",
      "publishFg": "#111827"
    }
  },
  {
    "key": "IDEAL_RED",
    "label": "红",
    "swatch": "#E03E3E",
    "logoDo": "#E03E3E",
    "tabIndicator": "#E03E3E",
    "light": {
      "accent": "#B91C1C",
      "chipBg": "#FDF2F2",
      "chipFg": "#B91C1C",
      "publishBg": "#B91C1C",
      "publishFg": "#FFFFFF"
    },
    "dark": {
      "accent": "#F87171",
      "chipBg": "#3F1515",
      "chipFg": "#F87171",
      "publishBg": "#F87171",
      "publishFg": "#111827"
    }
  },
  {
    "key": "SOFT_PURPLE",
    "label": "紫",
    "swatch": "#8B5CF6",
    "logoDo": "#8B5CF6",
    "tabIndicator": "#8B5CF6",
    "light": {
      "accent": "#6D28D9",
      "chipBg": "#F3E8FF",
      "chipFg": "#6D28D9",
      "publishBg": "#6D28D9",
      "publishFg": "#FFFFFF"
    },
    "dark": {
      "accent": "#C4B5FD",
      "chipBg": "#30204B",
      "chipFg": "#C4B5FD",
      "publishBg": "#C4B5FD",
      "publishFg": "#111827"
    }
  },
  {
    "key": "CLEAR_TEAL",
    "label": "青",
    "swatch": "#0891B2",
    "logoDo": "#0891B2",
    "tabIndicator": "#0891B2",
    "light": {
      "accent": "#0E7490",
      "chipBg": "#CFFAFE",
      "chipFg": "#0E7490",
      "publishBg": "#0E7490",
      "publishFg": "#FFFFFF"
    },
    "dark": {
      "accent": "#67E8F9",
      "chipBg": "#153C46",
      "chipFg": "#67E8F9",
      "publishBg": "#67E8F9",
      "publishFg": "#111827"
    }
  }
] as const;

export const LINDO_COLOR_PRESETS = [
  {
    "key": "lindo_default",
    "label": "Lindo 默认",
    "description": "温润白瓷浅色与沉静深蓝黑夜色"
  },
  {
    "key": "linuxdo_web",
    "label": "官方网页版",
    "description": "对标 Linux.do 官网亮白与柔和炭灰阶"
  },
  {
    "key": "soft_charcoal",
    "label": "柔和深灰",
    "description": "低眩光温和蓝灰层级，适合长文护眼阅读"
  }
] as const;

export const LINDO_SURFACES = {
  "standard": {
    "light": {
      "lindo_default": {
        "canvas": "#F4F6F8",
        "groupedCanvas": "#F4F6F8",
        "cardSurface": "#F8F9FB",
        "elevatedSurface": "#FFFFFF",
        "feedSurface": "#ECEEF2",
        "selectedRowBg": "#FAFBFD",
        "subtleSurface": "#E5E7EB",
        "navBarSurface": "#E5E7EB",
        "tonalPill": "#DFE1E5",
        "onTonalPill": "#161A22",
        "inkPrimary": "#161A22",
        "inkBody": "#242933",
        "inkSecondary": "#4F5665",
        "inkTertiary": "#5F6776",
        "hairline": "rgba(15, 23, 42, 0.088)",
        "hairlineSoft": "rgba(15, 23, 42, 0.062)",
        "codeBg": "#E5E7EB",
        "hoverOverlay": "rgba(15, 23, 42, 0.044)",
        "pressOverlay": "rgba(15, 23, 42, 0.078)"
      },
      "linuxdo_web": {
        "canvas": "#FFFFFF",
        "groupedCanvas": "#F5F6F7",
        "cardSurface": "#FFFFFF",
        "elevatedSurface": "#FFFFFF",
        "feedSurface": "#F5F6F7",
        "selectedRowBg": "#F0F4F8",
        "subtleSurface": "#F5F6F7",
        "navBarSurface": "#FFFFFF",
        "tonalPill": "#EAECEF",
        "onTonalPill": "#222222",
        "inkPrimary": "#222222",
        "inkBody": "#222222",
        "inkSecondary": "#646464",
        "inkTertiary": "#6B6B6B",
        "hairline": "#E5E7EB",
        "hairlineSoft": "#EEF0F3",
        "codeBg": "#F5F6F7",
        "hoverOverlay": "rgba(15, 23, 42, 0.04)",
        "pressOverlay": "rgba(15, 23, 42, 0.07)"
      },
      "soft_charcoal": {
        "canvas": "#F2F4F7",
        "groupedCanvas": "#EAECEF",
        "cardSurface": "#F7F8FA",
        "elevatedSurface": "#FFFFFF",
        "feedSurface": "#EAECEF",
        "selectedRowBg": "#FFFFFF",
        "subtleSurface": "#E4E7EC",
        "navBarSurface": "#E9ECF1",
        "tonalPill": "#DCE0E6",
        "onTonalPill": "#1D242E",
        "inkPrimary": "#1D242E",
        "inkBody": "#2A323F",
        "inkSecondary": "#545E6D",
        "inkTertiary": "#5E6776",
        "hairline": "#D5DAE2",
        "hairlineSoft": "#E1E5EC",
        "codeBg": "#EAECEF",
        "hoverOverlay": "rgba(15, 23, 42, 0.04)",
        "pressOverlay": "rgba(15, 23, 42, 0.075)"
      }
    },
    "dark": {
      "lindo_default": {
        "canvas": "#161A23",
        "groupedCanvas": "#161A23",
        "cardSurface": "#161A23",
        "elevatedSurface": "#1B202B",
        "feedSurface": "#11141B",
        "selectedRowBg": "#1C212E",
        "subtleSurface": "#1B202B",
        "navBarSurface": "#0C0E13",
        "tonalPill": "#212735",
        "onTonalPill": "#DADBDF",
        "inkPrimary": "#DADBDF",
        "inkBody": "#C9CBCF",
        "inkSecondary": "#9297A3",
        "inkTertiary": "#838A98",
        "hairline": "rgba(255, 255, 255, 0.058)",
        "hairlineSoft": "rgba(255, 255, 255, 0.042)",
        "codeBg": "#1B202B",
        "hoverOverlay": "rgba(218, 219, 223, 0.05)",
        "pressOverlay": "rgba(218, 219, 223, 0.088)"
      },
      "linuxdo_web": {
        "canvas": "#222222",
        "groupedCanvas": "#1E1E1E",
        "cardSurface": "#2A2A2A",
        "elevatedSurface": "#2F2F2F",
        "feedSurface": "#222222",
        "selectedRowBg": "#313131",
        "subtleSurface": "#1C1C1C",
        "navBarSurface": "#1C1C1C",
        "tonalPill": "#363636",
        "onTonalPill": "#DDDDDD",
        "inkPrimary": "#DDDDDD",
        "inkBody": "#D2D2D2",
        "inkSecondary": "#ADADAD",
        "inkTertiary": "#969696",
        "hairline": "#383838",
        "hairlineSoft": "#2F2F2F",
        "codeBg": "#1B1B1B",
        "hoverOverlay": "rgba(255, 255, 255, 0.05)",
        "pressOverlay": "rgba(255, 255, 255, 0.085)"
      },
      "soft_charcoal": {
        "canvas": "#1C2128",
        "groupedCanvas": "#191E24",
        "cardSurface": "#22272E",
        "elevatedSurface": "#272D36",
        "feedSurface": "#1C2128",
        "selectedRowBg": "#292F38",
        "subtleSurface": "#272D36",
        "navBarSurface": "#171B21",
        "tonalPill": "#2D333B",
        "onTonalPill": "#DCE3EA",
        "inkPrimary": "#DCE3EA",
        "inkBody": "#CDD5DF",
        "inkSecondary": "#9CAAB8",
        "inkTertiary": "#8B98A6",
        "hairline": "#373E47",
        "hairlineSoft": "#2D333B",
        "codeBg": "#191E24",
        "hoverOverlay": "rgba(220, 227, 234, 0.05)",
        "pressOverlay": "rgba(220, 227, 234, 0.085)"
      }
    }
  },
  "lightweight": {
    "light": {
      "canvas": "#FFFFFF",
      "groupedCanvas": "#FAFAFB",
      "cardSurface": "#FFFFFF",
      "elevatedSurface": "#FFFFFF",
      "feedSurface": "#FAFAFB",
      "selectedRowBg": "#F2F4F7",
      "subtleSurface": "#F3F4F6",
      "navBarSurface": "#F7F8FA",
      "tonalPill": "#EEF0F4",
      "onTonalPill": "#111827",
      "inkPrimary": "#111827",
      "inkBody": "#1F2937",
      "inkSecondary": "#525866",
      "inkTertiary": "#687080",
      "hairline": "#E9ECF0",
      "hairlineSoft": "#F0F2F5",
      "codeBg": "#F3F4F6",
      "hoverOverlay": "rgba(15, 23, 42, 0.036)",
      "pressOverlay": "rgba(15, 23, 42, 0.068)"
    },
    "dark": {
      "canvas": "#111214",
      "groupedCanvas": "#111214",
      "cardSurface": "#111214",
      "elevatedSurface": "#17191E",
      "feedSurface": "#141619",
      "selectedRowBg": "#1C1F24",
      "subtleSurface": "#1A1D22",
      "navBarSurface": "#141619",
      "tonalPill": "#22252C",
      "onTonalPill": "#ECEEF2",
      "inkPrimary": "#ECEEF2",
      "inkBody": "#D4D7DD",
      "inkSecondary": "#949BA8",
      "inkTertiary": "#7E8593",
      "hairline": "#23262E",
      "hairlineSoft": "#1C1F26",
      "codeBg": "#1A1D22",
      "hoverOverlay": "rgba(236, 238, 242, 0.045)",
      "pressOverlay": "rgba(236, 238, 242, 0.08)"
    }
  }
} as const;

export const LINDO_SEMANTIC = {
  "light": {
    "danger": "#B91C1C",
    "dangerBg": "rgba(220, 38, 38, 0.09)",
    "dangerBorder": "rgba(220, 38, 38, 0.36)",
    "onDanger": "#FFFFFF",
    "warning": "#92400E",
    "warningBg": "rgba(217, 119, 6, 0.09)",
    "warningBorder": "rgba(217, 119, 6, 0.34)",
    "success": "#065F46",
    "successBg": "rgba(5, 150, 105, 0.10)",
    "successRail": "rgba(5, 150, 105, 0.55)",
    "info": "#1D4ED8",
    "infoBg": "rgba(37, 99, 235, 0.09)",
    "verifyTint": "#92400E",
    "verifyBg": "#E5E7EB",
    "unreadRowTintAlpha": 0.06,
    "unreadBadgeBg": "$accent",
    "unreadBadgeFg": "#FFFFFF",
    "unreadDot": "#D92D3F",
    "likeFg": "#E11D48",
    "scrimModal": "rgba(15, 23, 42, 0.42)",
    "scrimSheet": "rgba(15, 23, 42, 0.36)",
    "scrimLightbox": "rgba(0, 0, 0, 0.88)"
  },
  "dark": {
    "danger": "#F87171",
    "dangerBg": "rgba(248, 113, 113, 0.11)",
    "dangerBorder": "rgba(248, 113, 113, 0.42)",
    "onDanger": "#111214",
    "warning": "#FBBF24",
    "warningBg": "rgba(251, 191, 36, 0.11)",
    "warningBorder": "rgba(251, 191, 36, 0.36)",
    "success": "#34D399",
    "successBg": "rgba(52, 211, 153, 0.13)",
    "successRail": "rgba(52, 211, 153, 0.62)",
    "info": "#60A5FA",
    "infoBg": "rgba(96, 165, 250, 0.12)",
    "verifyTint": "#FCD34D",
    "verifyBg": "#1B202B",
    "unreadRowTintAlpha": 0.08,
    "unreadBadgeBg": "$accent",
    "unreadBadgeFg": "#111827",
    "unreadDot": "#EF4444",
    "likeFg": "#FB7185",
    "scrimModal": "rgba(0, 0, 0, 0.56)",
    "scrimSheet": "rgba(0, 0, 0, 0.52)",
    "scrimLightbox": "rgba(0, 0, 0, 0.88)"
  }
} as const;

export const LINDO_RADIUS = {
  "standard": {
    "none": 0,
    "xs": 6,
    "sm": 10,
    "md": 14,
    "pill": 9999
  },
  "lightweight": {
    "none": 0,
    "xs": 0,
    "sm": 0,
    "md": 6,
    "pill": 9999
  }
} as const;

export const LINDO_TYPOGRAPHY = {
  "fontFamily": {
    "desktop": "-apple-system, BlinkMacSystemFont, 'SF Pro Text', 'PingFang SC', 'Hiragino Sans GB', 'Segoe UI Variable Text', 'Microsoft YaHei UI', 'Microsoft YaHei', system-ui, sans-serif",
    "desktopLinux": "'Inter', 'Noto Sans CJK SC', 'Source Han Sans SC', 'PingFang SC', system-ui, sans-serif",
    "android": "Roboto, Noto Sans CJK SC, sans-serif",
    "harmonyos": "HarmonyOS Sans SC, sans-serif",
    "ios": "SF Pro Text, PingFang SC, sans-serif",
    "mono": "'SF Mono', 'Cascadia Mono', 'JetBrains Mono', ui-monospace, Menlo, Consolas, monospace"
  },
  "fontScalePresets": [
    {
      "key": "MINIMUM",
      "label": "最小",
      "scale": 0.88
    },
    {
      "key": "SMALL",
      "label": "小",
      "scale": 0.94
    },
    {
      "key": "STANDARD",
      "label": "标准",
      "scale": 1
    },
    {
      "key": "LARGE",
      "label": "大",
      "scale": 1.12
    },
    {
      "key": "MAXIMUM",
      "label": "最大",
      "scale": 1.28
    }
  ],
  "tieredScaling": {
    "readingClamp": [
      0.85,
      1.35
    ],
    "metaFactor": 0.5,
    "metaClamp": [
      0.94,
      1.14
    ],
    "chromeFactor": 0.25,
    "chromeClamp": [
      0.96,
      1.08
    ]
  },
  "roles": {
    "display": {
      "size": 22,
      "lineHeight": 28,
      "weight": 700,
      "tier": "reading"
    },
    "title": {
      "size": 17,
      "lineHeight": 24,
      "weight": 600,
      "tier": "reading"
    },
    "heading": {
      "size": 16,
      "lineHeight": 23,
      "weight": 600,
      "tier": "reading"
    },
    "body": {
      "size": 15,
      "lineHeight": 24,
      "weight": 400,
      "tier": "reading"
    },
    "sub": {
      "size": 14,
      "lineHeight": 20,
      "weight": 400,
      "tier": "reading"
    },
    "meta": {
      "size": 12.5,
      "lineHeight": 18,
      "weight": 400,
      "tier": "meta"
    },
    "caption": {
      "size": 12,
      "lineHeight": 16,
      "weight": 500,
      "tier": "meta"
    }
  }
} as const;

export const LINDO_SPACING = {
  "unit": 4,
  "xs": 4,
  "sm": 8,
  "md": 12,
  "lg": 16,
  "xl": 20,
  "xxl": 24,
  "xxxl": 32,
  "hairline": 0.5,
  "pageHorizontal": 16,
  "rowOuterInset": 4,
  "rowEffectiveAxis": 20,
  "settingIconAxis": 52,
  "settingRowMinHeight": 48
} as const;

export const LINDO_HIT_TARGET = {
  "desktopMin": 32,
  "mobileMin": 44,
  "mobilePreferred": 48
} as const;

export const LINDO_LAYOUT_WIDTH = {
  "modalCompact": 420,
  "modalStandard": 460,
  "modalSearch": 640,
  "settingsAndForm": 600,
  "discoverAndMessages": 840,
  "topicReader": 900
} as const;

export const LINDO_MOTION = {
  "fastMs": 120,
  "normalMs": 200,
  "sheetMs": 260,
  "spinnerMs": 720,
  "refreshSpinMs": 760,
  "skeletonPulseMs": 900,
  "brandPulseMs": 1400,
  "cometSpinMs": 1350,
  "waveDotMs": 960,
  "easing": "cubic-bezier(0.2, 0, 0, 1)",
  "easingPoints": [
    0.2,
    0,
    0,
    1
  ]
} as const;

export const LINDO_Z_INDEX = {
  "base": 0,
  "sticky": 20,
  "floatingBar": 100,
  "popover": 1000,
  "sheet": 1100,
  "modal": 1200,
  "windowControls": 1300,
  "lightbox": 1400,
  "toast": 1500
} as const;

/** Dedicated high-contrast foreground tokens for fixed dark/light media scrims & bright swatches (decoupled from semantic.onDanger). */
export const LINDO_ON_DARK_INK = "#F8FAFC" as const;
export const LINDO_ON_LIGHT_INK = "#111827" as const;

export function computeLindoTieredFontScales(rawScale: number): LindoTieredFontScales {
  const clamp = (v: number, min: number, max: number) => Math.min(max, Math.max(min, v));
  const round3 = (v: number) => Math.round(v * 1000) / 1000;
  const reading = clamp(Number.isFinite(rawScale) && rawScale > 0 ? rawScale : 1.0, 0.85, 1.35);
  const delta = reading - 1.0;
  return {
    reading: round3(reading),
    meta: round3(clamp(1.0 + delta * 0.5, 0.94, 1.14)),
    chrome: round3(clamp(1.0 + delta * 0.25, 0.96, 1.08)),
  };
}

/** Resolves any semantic token value (including `$accent`, `$subtleSurface`, `$surface.*`, `$brand.*`) against runtime surfaces & brand tones. */
export function resolveLindoSemanticTokens(
  mode: LindoColorMode,
  surface: LindoSurfaceTokens,
  brand: {
    readonly swatch: string;
    readonly logoDo: string;
    readonly accent: string;
    readonly chipBg: string;
    readonly chipFg: string;
    readonly publishBg: string;
    readonly publishFg: string;
  }
): LindoSemanticTokens {
  void surface;
  const brandTone = brand;
  if (mode === "dark") {
    return {
    danger: "#F87171",
    dangerBg: "rgba(248, 113, 113, 0.11)",
    dangerBorder: "rgba(248, 113, 113, 0.42)",
    onDanger: "#111214",
    warning: "#FBBF24",
    warningBg: "rgba(251, 191, 36, 0.11)",
    warningBorder: "rgba(251, 191, 36, 0.36)",
    success: "#34D399",
    successBg: "rgba(52, 211, 153, 0.13)",
    successRail: "rgba(52, 211, 153, 0.62)",
    info: "#60A5FA",
    infoBg: "rgba(96, 165, 250, 0.12)",
    verifyTint: "#FCD34D",
    verifyBg: "#1B202B",
    unreadBadgeBg: brandTone.accent,
    unreadBadgeFg: "#111827",
    unreadDot: "#EF4444",
    likeFg: "#FB7185",
    scrimModal: "rgba(0, 0, 0, 0.56)",
    scrimSheet: "rgba(0, 0, 0, 0.52)",
    scrimLightbox: "rgba(0, 0, 0, 0.88)",
    unreadRowTintAlpha: 0.08,
    };
  }
  return {
    danger: "#B91C1C",
    dangerBg: "rgba(220, 38, 38, 0.09)",
    dangerBorder: "rgba(220, 38, 38, 0.36)",
    onDanger: "#FFFFFF",
    warning: "#92400E",
    warningBg: "rgba(217, 119, 6, 0.09)",
    warningBorder: "rgba(217, 119, 6, 0.34)",
    success: "#065F46",
    successBg: "rgba(5, 150, 105, 0.10)",
    successRail: "rgba(5, 150, 105, 0.55)",
    info: "#1D4ED8",
    infoBg: "rgba(37, 99, 235, 0.09)",
    verifyTint: "#92400E",
    verifyBg: "#E5E7EB",
    unreadBadgeBg: brandTone.accent,
    unreadBadgeFg: "#FFFFFF",
    unreadDot: "#D92D3F",
    likeFg: "#E11D48",
    scrimModal: "rgba(15, 23, 42, 0.42)",
    scrimSheet: "rgba(15, 23, 42, 0.36)",
    scrimLightbox: "rgba(0, 0, 0, 0.88)",
    unreadRowTintAlpha: 0.06,
  };
}

export function resolveLindoPalette(options: {
  mode?: LindoColorMode;
  preset?: LindoColorPresetKey;
  density?: LindoDensityMode;
  brandTheme?: LindoBrandThemeKey;
} = {}): LindoResolvedPalette {
  const mode: LindoColorMode = options.mode ?? "dark";
  const preset: LindoColorPresetKey = options.preset ?? "lindo_default";
  const density: LindoDensityMode = options.density ?? "standard";
  const brandTheme: LindoBrandThemeKey = options.brandTheme ?? "OFFICIAL_GOLD";

  const surface: LindoSurfaceTokens =
    density === "lightweight"
      ? LINDO_SURFACES.lightweight[mode]
      : LINDO_SURFACES.standard[mode][preset];
  const brand = LINDO_BRAND_THEMES.find((b) => b.key === brandTheme) ?? LINDO_BRAND_THEMES[1];
  const brandTone = brand[mode];
  const resolvedSem = resolveLindoSemanticTokens(mode, surface, {
    swatch: brand.swatch,
    logoDo: brand.logoDo,
    accent: brandTone.accent,
    chipBg: brandTone.chipBg,
    chipFg: brandTone.chipFg,
    publishBg: brandTone.publishBg,
    publishFg: brandTone.publishFg,
  });

  return {
    ...surface,
    ...resolvedSem,
    mode,
    preset,
    density,
    brandTheme: brand.key,
    swatch: brand.swatch,
    logoDo: brand.logoDo,
    accent: brandTone.accent,
    activeChipBg: brandTone.chipBg,
    activeChipFg: brandTone.chipFg,
    publishBg: brandTone.publishBg,
    publishFg: brandTone.publishFg,
    radius: LINDO_RADIUS[density],
  };
}
