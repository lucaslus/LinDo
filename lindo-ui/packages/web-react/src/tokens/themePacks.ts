/* GENERATED FILE — DO NOT EDIT DIRECTLY. Add/edit lindo-ui/tokens/packs/*.pack.json and run `npm run tokens:build`. */
import type { LindoRadiusTokens, LindoSemanticTokens, LindoSurfaceTokens } from "./tokens";

export type LindoThemePackKind = "preset" | "seasonal" | "custom";

export interface LindoBrandAccentOverrides {
  readonly accent?: string;
  readonly chipBg?: string;
  readonly chipFg?: string;
  readonly publishBg?: string;
  readonly publishFg?: string;
}

export interface LindoThemeTokenOverrides {
  readonly surface?: Partial<LindoSurfaceTokens>;
  readonly brand?: LindoBrandAccentOverrides & {
    readonly swatch?: string;
    readonly logoDo?: string;
  };
  readonly semantic?: Partial<Pick<
    LindoSemanticTokens,
    "danger" | "dangerBg" | "dangerBorder" | "warning" | "warningBg" | "warningBorder" | "success" | "successBg" | "successRail" | "info" | "infoBg" | "likeFg"
  >>;
  readonly radius?: Partial<LindoRadiusTokens>;
  /** Arbitrary custom theme tokens exposed as `--lindo-ext-<kebab-key>` (e.g. seasonal atmosphere tints). */
  readonly extensions?: Readonly<Record<string, string>>;
}

export interface LindoThemePack {
  readonly id: string;
  readonly label: string;
  readonly description?: string;
  readonly kind?: LindoThemePackKind;
  readonly surface?: {
    readonly light?: Partial<LindoSurfaceTokens>;
    readonly dark?: Partial<LindoSurfaceTokens>;
  };
  readonly brand?: {
    readonly swatch?: string;
    readonly logoDo?: string;
    readonly light?: LindoBrandAccentOverrides;
    readonly dark?: LindoBrandAccentOverrides;
  };
  readonly semantic?: {
    readonly light?: LindoThemeTokenOverrides["semantic"];
    readonly dark?: LindoThemeTokenOverrides["semantic"];
  };
  readonly radius?: Partial<LindoRadiusTokens>;
  readonly extensions?: Readonly<Record<string, string>>;
}

export const LINDO_BUILTIN_THEME_PACKS: readonly LindoThemePack[] = [
  {
    "id": "oled_midnight",
    "label": "纯黑 OLED",
    "description": "面向 OLED 屏幕的零发光纯黑阅读主题，极低眩光且保留清晰 0.5px 细分隔层级。",
    "kind": "preset",
    "surface": {
      "dark": {
        "canvas": "#000000",
        "groupedCanvas": "#000000",
        "cardSurface": "#06070A",
        "elevatedSurface": "#0D1016",
        "feedSurface": "#000000",
        "selectedRowBg": "#121620",
        "subtleSurface": "#0D1016",
        "navBarSurface": "#000000",
        "tonalPill": "#161B24",
        "onTonalPill": "#E2E4E9",
        "inkPrimary": "#E4E6EB",
        "inkBody": "#CECFD4",
        "inkSecondary": "#949BA8",
        "inkTertiary": "#7C8492",
        "hairline": "rgba(255, 255, 255, 0.085)",
        "hairlineSoft": "rgba(255, 255, 255, 0.055)",
        "codeBg": "#0A0D12"
      }
    },
    "extensions": {
      "atmosphereTint": "transparent",
      "loadingStyle": "hairline-orbit",
      "surfaceTag": "OLED"
    }
  },
  {
    "id": "warm_paper",
    "label": "护眼暖纸",
    "description": "柔和书页暖纸浅色与低蓝光深焙暗色，专为长文深度阅读打造。",
    "kind": "preset",
    "surface": {
      "light": {
        "canvas": "#F7F3EA",
        "groupedCanvas": "#F2ECE0",
        "cardSurface": "#FAF7F0",
        "elevatedSurface": "#FFFDF8",
        "feedSurface": "#EFE9DC",
        "selectedRowBg": "#FFFDF8",
        "subtleSurface": "#E9E1D1",
        "navBarSurface": "#ECE5D6",
        "tonalPill": "#E3DAC8",
        "onTonalPill": "#231E18",
        "inkPrimary": "#231E18",
        "inkBody": "#332C24",
        "inkSecondary": "#63594D",
        "inkTertiary": "#6B6053",
        "hairline": "rgba(56, 44, 28, 0.11)",
        "hairlineSoft": "rgba(56, 44, 28, 0.07)",
        "codeBg": "#ECE5D6",
        "hoverOverlay": "rgba(56, 44, 28, 0.045)",
        "pressOverlay": "rgba(56, 44, 28, 0.08)"
      },
      "dark": {
        "canvas": "#1B1815",
        "groupedCanvas": "#181512",
        "cardSurface": "#201C18",
        "elevatedSurface": "#27221D",
        "feedSurface": "#161310",
        "selectedRowBg": "#2A241E",
        "subtleSurface": "#241F1A",
        "navBarSurface": "#13100E",
        "tonalPill": "#2F2821",
        "onTonalPill": "#E5DDD2",
        "inkPrimary": "#E5DDD2",
        "inkBody": "#D4CBBF",
        "inkSecondary": "#A89E90",
        "inkTertiary": "#94897B",
        "hairline": "rgba(245, 232, 212, 0.08)",
        "hairlineSoft": "rgba(245, 232, 212, 0.05)",
        "codeBg": "#161310",
        "hoverOverlay": "rgba(245, 232, 212, 0.05)",
        "pressOverlay": "rgba(245, 232, 212, 0.09)"
      }
    },
    "extensions": {
      "atmosphereTint": "rgba(217, 148, 48, 0.04)",
      "loadingStyle": "ink-pulse",
      "surfaceTag": "PAPER"
    }
  },
  {
    "id": "winter_hearth",
    "label": "冬夜暖炉",
    "description": "克制节日拓展主题示例：以松烟墨与暖炉琥珀做极淡氛围层，保持正文阅读零干扰。",
    "kind": "seasonal",
    "surface": {
      "dark": {
        "canvas": "#14181C",
        "groupedCanvas": "#121619",
        "cardSurface": "#181D22",
        "elevatedSurface": "#1E252B",
        "feedSurface": "#101417",
        "selectedRowBg": "#212830",
        "subtleSurface": "#1B2127",
        "navBarSurface": "#0C1013",
        "tonalPill": "#232B33",
        "onTonalPill": "#E2E6EA",
        "inkPrimary": "#E4E8EC",
        "inkBody": "#CFD5DC",
        "inkSecondary": "#9BA5B0",
        "inkTertiary": "#86919E",
        "hairline": "rgba(255, 240, 218, 0.075)",
        "hairlineSoft": "rgba(255, 240, 218, 0.048)",
        "codeBg": "#111519"
      },
      "light": {
        "canvas": "#F7F6F3",
        "groupedCanvas": "#F2F0EC",
        "cardSurface": "#FBFAF8",
        "elevatedSurface": "#FFFFFF",
        "feedSurface": "#EFEDE8",
        "selectedRowBg": "#FFFFFF",
        "subtleSurface": "#EAE6DF",
        "navBarSurface": "#ECE9E2",
        "tonalPill": "#E3DED5",
        "onTonalPill": "#1D2228",
        "inkPrimary": "#1D2228",
        "inkBody": "#2B3139",
        "inkSecondary": "#5A626D",
        "inkTertiary": "#616873",
        "hairline": "rgba(30, 41, 59, 0.09)",
        "hairlineSoft": "rgba(30, 41, 59, 0.058)",
        "codeBg": "#ECE9E2"
      }
    },
    "brand": {
      "swatch": "#D97757",
      "logoDo": "#D97757",
      "dark": {
        "accent": "#F3B67A",
        "chipBg": "#3B281B",
        "chipFg": "#F3B67A",
        "publishBg": "#F3B67A",
        "publishFg": "#161310"
      },
      "light": {
        "accent": "#9E472A",
        "chipBg": "#FAEAE3",
        "chipFg": "#9E472A",
        "publishBg": "#9E472A",
        "publishFg": "#FFFFFF"
      }
    },
    "extensions": {
      "atmosphereTint": "rgba(243, 182, 122, 0.05)",
      "snowAccent": "rgba(255, 255, 255, 0.52)",
      "loadingStyle": "ember-snow",
      "surfaceTag": "SEASONAL"
    }
  }
] as const;
