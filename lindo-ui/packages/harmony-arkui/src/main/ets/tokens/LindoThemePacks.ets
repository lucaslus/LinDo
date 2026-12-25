// GENERATED FILE — DO NOT EDIT DIRECTLY. Add/edit lindo-ui/tokens/packs/*.pack.json and run `npm run tokens:build`.
import {
  LindoPalette,
  LindoRadiusTokens,
  LindoSemanticPalette,
  LindoSurfacePalette,
  resolveLindoSemanticPalette
} from './LindoTokens';

export interface LindoSurfaceOverrides {
  readonly canvas?: string;
  readonly groupedCanvas?: string;
  readonly cardSurface?: string;
  readonly elevatedSurface?: string;
  readonly feedSurface?: string;
  readonly selectedRowBg?: string;
  readonly subtleSurface?: string;
  readonly navBarSurface?: string;
  readonly tonalPill?: string;
  readonly onTonalPill?: string;
  readonly inkPrimary?: string;
  readonly inkBody?: string;
  readonly inkSecondary?: string;
  readonly inkTertiary?: string;
  readonly hairline?: string;
  readonly hairlineSoft?: string;
  readonly codeBg?: string;
  readonly hoverOverlay?: string;
  readonly pressOverlay?: string;
}

export interface LindoBrandAccentOverrides {
  readonly accent?: string;
  readonly chipBg?: string;
  readonly chipFg?: string;
  readonly publishBg?: string;
  readonly publishFg?: string;
}

export interface LindoSemanticOverrides {
  readonly danger?: string;
  readonly dangerBg?: string;
  readonly dangerBorder?: string;
  readonly warning?: string;
  readonly warningBg?: string;
  readonly warningBorder?: string;
  readonly success?: string;
  readonly successBg?: string;
  readonly successRail?: string;
  readonly info?: string;
  readonly infoBg?: string;
  readonly likeFg?: string;
}

export interface LindoRadiusOverrides {
  readonly none?: number;
  readonly xs?: number;
  readonly sm?: number;
  readonly md?: number;
  readonly pill?: number;
}

export interface LindoThemeExtensionEntry {
  readonly key: string;
  readonly value: string;
}

export interface LindoThemePack {
  readonly id: string;
  readonly label: string;
  readonly description: string;
  readonly kind: string;
  readonly brandSwatch?: string;
  readonly brandLogoDo?: string;
  readonly lightSurface?: LindoSurfaceOverrides;
  readonly darkSurface?: LindoSurfaceOverrides;
  readonly lightBrand?: LindoBrandAccentOverrides;
  readonly darkBrand?: LindoBrandAccentOverrides;
  readonly lightSemantic?: LindoSemanticOverrides;
  readonly darkSemantic?: LindoSemanticOverrides;
  readonly radius?: LindoRadiusOverrides;
  readonly extensions: LindoThemeExtensionEntry[];
}

export const LINDO_BUILTIN_THEME_PACKS: LindoThemePack[] = [
  {
    id: "oled_midnight",
    label: "纯黑 OLED",
    description: "面向 OLED 屏幕的零发光纯黑阅读主题，极低眩光且保留清晰 0.5px 细分隔层级。",
    kind: "preset",
    brandSwatch: undefined,
    brandLogoDo: undefined,
    lightSurface: undefined,
    darkSurface: { canvas: "#000000", groupedCanvas: "#000000", cardSurface: "#06070A", elevatedSurface: "#0D1016", feedSurface: "#000000", selectedRowBg: "#121620", subtleSurface: "#0D1016", navBarSurface: "#000000", tonalPill: "#161B24", onTonalPill: "#E2E4E9", inkPrimary: "#E4E6EB", inkBody: "#CECFD4", inkSecondary: "#949BA8", inkTertiary: "#7C8492", hairline: "#16FFFFFF", hairlineSoft: "#0EFFFFFF", codeBg: "#0A0D12" },
    lightBrand: undefined,
    darkBrand: undefined,
    lightSemantic: undefined,
    darkSemantic: undefined,
    radius: undefined,
    extensions: [{ key: "atmosphereTint", value: "transparent" }, { key: "loadingStyle", value: "hairline-orbit" }, { key: "surfaceTag", value: "OLED" }]
  },
  {
    id: "warm_paper",
    label: "护眼暖纸",
    description: "柔和书页暖纸浅色与低蓝光深焙暗色，专为长文深度阅读打造。",
    kind: "preset",
    brandSwatch: undefined,
    brandLogoDo: undefined,
    lightSurface: { canvas: "#F7F3EA", groupedCanvas: "#F2ECE0", cardSurface: "#FAF7F0", elevatedSurface: "#FFFDF8", feedSurface: "#EFE9DC", selectedRowBg: "#FFFDF8", subtleSurface: "#E9E1D1", navBarSurface: "#ECE5D6", tonalPill: "#E3DAC8", onTonalPill: "#231E18", inkPrimary: "#231E18", inkBody: "#332C24", inkSecondary: "#63594D", inkTertiary: "#6B6053", hairline: "#1C382C1C", hairlineSoft: "#12382C1C", codeBg: "#ECE5D6", hoverOverlay: "#0B382C1C", pressOverlay: "#14382C1C" },
    darkSurface: { canvas: "#1B1815", groupedCanvas: "#181512", cardSurface: "#201C18", elevatedSurface: "#27221D", feedSurface: "#161310", selectedRowBg: "#2A241E", subtleSurface: "#241F1A", navBarSurface: "#13100E", tonalPill: "#2F2821", onTonalPill: "#E5DDD2", inkPrimary: "#E5DDD2", inkBody: "#D4CBBF", inkSecondary: "#A89E90", inkTertiary: "#94897B", hairline: "#14F5E8D4", hairlineSoft: "#0DF5E8D4", codeBg: "#161310", hoverOverlay: "#0DF5E8D4", pressOverlay: "#17F5E8D4" },
    lightBrand: undefined,
    darkBrand: undefined,
    lightSemantic: undefined,
    darkSemantic: undefined,
    radius: undefined,
    extensions: [{ key: "atmosphereTint", value: "rgba(217, 148, 48, 0.04)" }, { key: "loadingStyle", value: "ink-pulse" }, { key: "surfaceTag", value: "PAPER" }]
  },
  {
    id: "winter_hearth",
    label: "冬夜暖炉",
    description: "克制节日拓展主题示例：以松烟墨与暖炉琥珀做极淡氛围层，保持正文阅读零干扰。",
    kind: "seasonal",
    brandSwatch: "#D97757",
    brandLogoDo: "#D97757",
    lightSurface: { canvas: "#F7F6F3", groupedCanvas: "#F2F0EC", cardSurface: "#FBFAF8", elevatedSurface: "#FFFFFF", feedSurface: "#EFEDE8", selectedRowBg: "#FFFFFF", subtleSurface: "#EAE6DF", navBarSurface: "#ECE9E2", tonalPill: "#E3DED5", onTonalPill: "#1D2228", inkPrimary: "#1D2228", inkBody: "#2B3139", inkSecondary: "#5A626D", inkTertiary: "#616873", hairline: "#171E293B", hairlineSoft: "#0F1E293B", codeBg: "#ECE9E2" },
    darkSurface: { canvas: "#14181C", groupedCanvas: "#121619", cardSurface: "#181D22", elevatedSurface: "#1E252B", feedSurface: "#101417", selectedRowBg: "#212830", subtleSurface: "#1B2127", navBarSurface: "#0C1013", tonalPill: "#232B33", onTonalPill: "#E2E6EA", inkPrimary: "#E4E8EC", inkBody: "#CFD5DC", inkSecondary: "#9BA5B0", inkTertiary: "#86919E", hairline: "#13FFF0DA", hairlineSoft: "#0CFFF0DA", codeBg: "#111519" },
    lightBrand: { accent: "#9E472A", chipBg: "#FAEAE3", chipFg: "#9E472A", publishBg: "#9E472A", publishFg: "#FFFFFF" },
    darkBrand: { accent: "#F3B67A", chipBg: "#3B281B", chipFg: "#F3B67A", publishBg: "#F3B67A", publishFg: "#161310" },
    lightSemantic: undefined,
    darkSemantic: undefined,
    radius: undefined,
    extensions: [{ key: "atmosphereTint", value: "rgba(243, 182, 122, 0.05)" }, { key: "snowAccent", value: "rgba(255, 255, 255, 0.52)" }, { key: "loadingStyle", value: "ember-snow" }, { key: "surfaceTag", value: "SEASONAL" }]
  },
];

export function applyLindoThemePack(base: LindoPalette, pack?: LindoThemePack): LindoPalette {
  if (!pack) {
    return base;
  }
  const s: LindoSurfaceOverrides | undefined = base.isDark ? pack.darkSurface : pack.lightSurface;
  const b: LindoBrandAccentOverrides | undefined = base.isDark ? pack.darkBrand : pack.lightBrand;
  const semOv: LindoSemanticOverrides | undefined = base.isDark ? pack.darkSemantic : pack.lightSemantic;
  const rOv: LindoRadiusOverrides | undefined = pack.radius;

  const nextSurface: LindoSurfacePalette = s ? new LindoSurfacePalette(
    s.canvas ?? base.surface.canvas,
    s.groupedCanvas ?? base.surface.groupedCanvas,
    s.cardSurface ?? base.surface.cardSurface,
    s.elevatedSurface ?? base.surface.elevatedSurface,
    s.feedSurface ?? base.surface.feedSurface,
    s.selectedRowBg ?? base.surface.selectedRowBg,
    s.subtleSurface ?? base.surface.subtleSurface,
    s.navBarSurface ?? base.surface.navBarSurface,
    s.tonalPill ?? base.surface.tonalPill,
    s.onTonalPill ?? base.surface.onTonalPill,
    s.inkPrimary ?? base.surface.inkPrimary,
    s.inkBody ?? base.surface.inkBody,
    s.inkSecondary ?? base.surface.inkSecondary,
    s.inkTertiary ?? base.surface.inkTertiary,
    s.hairline ?? base.surface.hairline,
    s.hairlineSoft ?? base.surface.hairlineSoft,
    s.codeBg ?? base.surface.codeBg,
    s.hoverOverlay ?? base.surface.hoverOverlay,
    s.pressOverlay ?? base.surface.pressOverlay
  ) : base.surface;

  const nextAccent: string = b?.accent ?? base.accent;
  const nextChipBg: string = b?.chipBg ?? base.activeChipBg;
  const nextChipFg: string = b?.chipFg ?? base.activeChipFg;
  const nextPublishBg: string = b?.publishBg ?? base.publishBg;
  const nextPublishFg: string = b?.publishFg ?? base.publishFg;
  const nextSwatch: string = pack.brandSwatch ?? base.swatch;
  const nextLogoDo: string = pack.brandLogoDo ?? base.logoDo;

  const resolvedSem: LindoSemanticPalette = resolveLindoSemanticPalette(
    base.isDark,
    nextSurface,
    nextAccent,
    nextChipBg,
    nextChipFg,
    nextPublishBg,
    nextPublishFg,
    nextSwatch,
    nextLogoDo
  );
  const nextSemantic: LindoSemanticPalette = semOv ? new LindoSemanticPalette(
    semOv.danger ?? resolvedSem.danger,
    semOv.dangerBg ?? resolvedSem.dangerBg,
    semOv.dangerBorder ?? resolvedSem.dangerBorder,
    resolvedSem.onDanger,
    semOv.warning ?? resolvedSem.warning,
    semOv.warningBg ?? resolvedSem.warningBg,
    semOv.warningBorder ?? resolvedSem.warningBorder,
    semOv.success ?? resolvedSem.success,
    semOv.successBg ?? resolvedSem.successBg,
    semOv.successRail ?? resolvedSem.successRail,
    semOv.info ?? resolvedSem.info,
    semOv.infoBg ?? resolvedSem.infoBg,
    resolvedSem.verifyTint,
    resolvedSem.verifyBg,
    resolvedSem.unreadRowTintAlpha,
    resolvedSem.unreadBadgeBg,
    resolvedSem.unreadBadgeFg,
    resolvedSem.unreadDot,
    semOv.likeFg ?? resolvedSem.likeFg,
    resolvedSem.scrimModal,
    resolvedSem.scrimSheet,
    resolvedSem.scrimLightbox
  ) : resolvedSem;

  const nextRadius: LindoRadiusTokens = rOv ? new LindoRadiusTokens(
    rOv.none ?? base.radius.none,
    rOv.xs ?? base.radius.xs,
    rOv.sm ?? base.radius.sm,
    rOv.md ?? base.radius.md,
    rOv.pill ?? base.radius.pill
  ) : base.radius;

  return new LindoPalette(
    base.isDark,
    base.isLightweight,
    base.preset,
    base.brandTheme,
    nextSurface,
    nextSemantic,
    nextAccent,
    nextChipBg,
    nextChipFg,
    nextPublishBg,
    nextPublishFg,
    nextRadius,
    nextSwatch,
    nextLogoDo
  );
}
