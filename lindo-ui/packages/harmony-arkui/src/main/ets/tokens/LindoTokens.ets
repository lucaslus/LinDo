// GENERATED FILE — DO NOT EDIT DIRECTLY. Edit lindo-ui/tokens/*.json and run `npm run tokens:build`.

export type LindoBrandThemeKey = 'WARM_ORANGE' | 'OFFICIAL_GOLD' | 'GEEK_BLUE' | 'BAMBOO_GREEN' | 'IDEAL_RED' | 'SOFT_PURPLE' | 'CLEAR_TEAL';
export type LindoColorPresetKey = 'lindo_default' | 'linuxdo_web' | 'soft_charcoal';

export class LindoBrandThemeSpec {
  readonly key: LindoBrandThemeKey;
  readonly label: string;
  readonly swatch: string;
  readonly logoDo: string;
  readonly lightAccent: string;
  readonly lightChipBg: string;
  readonly lightChipFg: string;
  readonly lightPublishBg: string;
  readonly lightPublishFg: string;
  readonly darkAccent: string;
  readonly darkChipBg: string;
  readonly darkChipFg: string;
  readonly darkPublishBg: string;
  readonly darkPublishFg: string;

  constructor(
    key: LindoBrandThemeKey, label: string, swatch: string, logoDo: string,
    lightAccent: string, lightChipBg: string, lightChipFg: string, lightPublishBg: string, lightPublishFg: string,
    darkAccent: string, darkChipBg: string, darkChipFg: string, darkPublishBg: string, darkPublishFg: string
  ) {
    this.key = key;
    this.label = label;
    this.swatch = swatch;
    this.logoDo = logoDo;
    this.lightAccent = lightAccent;
    this.lightChipBg = lightChipBg;
    this.lightChipFg = lightChipFg;
    this.lightPublishBg = lightPublishBg;
    this.lightPublishFg = lightPublishFg;
    this.darkAccent = darkAccent;
    this.darkChipBg = darkChipBg;
    this.darkChipFg = darkChipFg;
    this.darkPublishBg = darkPublishBg;
    this.darkPublishFg = darkPublishFg;
  }
}

export const LINDO_BRAND_THEMES: LindoBrandThemeSpec[] = [
  new LindoBrandThemeSpec('WARM_ORANGE', '橙', '#F97316', '#F97316', '#9A3412', '#FFEDD5', '#9A3412', '#9A3412', '#FFFFFF', '#FDBA74', '#482913', '#FDBA74', '#FDBA74', '#111827'),
  new LindoBrandThemeSpec('OFFICIAL_GOLD', '金', '#F59E0B', '#F59E0B', '#B45309', '#FEF3C7', '#B45309', '#F59E0B', '#111827', '#FCD34D', '#3F2E05', '#FCD34D', '#FCD34D', '#111827'),
  new LindoBrandThemeSpec('GEEK_BLUE', '蓝', '#2563EB', '#2563EB', '#1D4ED8', '#EFF6FF', '#1D4ED8', '#1D4ED8', '#FFFFFF', '#60A5FA', '#172554', '#60A5FA', '#60A5FA', '#111827'),
  new LindoBrandThemeSpec('BAMBOO_GREEN', '绿', '#059669', '#059669', '#047857', '#ECFDF5', '#047857', '#047857', '#FFFFFF', '#34D399', '#064E3B', '#34D399', '#34D399', '#111827'),
  new LindoBrandThemeSpec('IDEAL_RED', '红', '#E03E3E', '#E03E3E', '#B91C1C', '#FDF2F2', '#B91C1C', '#B91C1C', '#FFFFFF', '#F87171', '#3F1515', '#F87171', '#F87171', '#111827'),
  new LindoBrandThemeSpec('SOFT_PURPLE', '紫', '#8B5CF6', '#8B5CF6', '#6D28D9', '#F3E8FF', '#6D28D9', '#6D28D9', '#FFFFFF', '#C4B5FD', '#30204B', '#C4B5FD', '#C4B5FD', '#111827'),
  new LindoBrandThemeSpec('CLEAR_TEAL', '青', '#0891B2', '#0891B2', '#0E7490', '#CFFAFE', '#0E7490', '#0E7490', '#FFFFFF', '#67E8F9', '#153C46', '#67E8F9', '#67E8F9', '#111827')
];

export const LINDO_FONT_SCALE_PRESETS: number[] = [0.88, 0.94, 1, 1.12, 1.28];
export const LINDO_FONT_SCALE_LABELS: string[] = ['最小', '小', '标准', '大', '最大'];

export class LindoTieredFontScales {
  readonly reading: number;
  readonly meta: number;
  readonly chrome: number;

  constructor(reading: number, meta: number, chrome: number) {
    this.reading = reading;
    this.meta = meta;
    this.chrome = chrome;
  }
}

export function computeLindoTieredFontScales(rawScale: number): LindoTieredFontScales {
  const safe: number = Number.isFinite(rawScale) && rawScale > 0 ? rawScale : 1.0;
  const reading: number = Math.min(1.35, Math.max(0.85, safe));
  const delta: number = reading - 1.0;
  const meta: number = Math.min(1.14, Math.max(0.94, 1.0 + delta * 0.5));
  const chrome: number = Math.min(1.08, Math.max(0.96, 1.0 + delta * 0.25));
  return new LindoTieredFontScales(reading, meta, chrome);
}

export class LindoRadiusTokens {
  readonly none: number;
  readonly xs: number;
  readonly sm: number;
  readonly md: number;
  readonly pill: number;

  constructor(none: number, xs: number, sm: number, md: number, pill: number) {
    this.none = none;
    this.xs = xs;
    this.sm = sm;
    this.md = md;
    this.pill = pill;
  }
}

export const LINDO_RADIUS_STANDARD: LindoRadiusTokens = new LindoRadiusTokens(0, 6, 10, 14, 9999);
export const LINDO_RADIUS_LIGHTWEIGHT: LindoRadiusTokens = new LindoRadiusTokens(0, 0, 0, 6, 9999);

export class LindoSurfacePalette {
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

  constructor(
    canvas: string, groupedCanvas: string, cardSurface: string, elevatedSurface: string,
    feedSurface: string, selectedRowBg: string, subtleSurface: string, navBarSurface: string,
    tonalPill: string, onTonalPill: string, inkPrimary: string, inkBody: string,
    inkSecondary: string, inkTertiary: string, hairline: string, hairlineSoft: string,
    codeBg: string, hoverOverlay: string, pressOverlay: string
  ) {
    this.canvas = canvas;
    this.groupedCanvas = groupedCanvas;
    this.cardSurface = cardSurface;
    this.elevatedSurface = elevatedSurface;
    this.feedSurface = feedSurface;
    this.selectedRowBg = selectedRowBg;
    this.subtleSurface = subtleSurface;
    this.navBarSurface = navBarSurface;
    this.tonalPill = tonalPill;
    this.onTonalPill = onTonalPill;
    this.inkPrimary = inkPrimary;
    this.inkBody = inkBody;
    this.inkSecondary = inkSecondary;
    this.inkTertiary = inkTertiary;
    this.hairline = hairline;
    this.hairlineSoft = hairlineSoft;
    this.codeBg = codeBg;
    this.hoverOverlay = hoverOverlay;
    this.pressOverlay = pressOverlay;
  }
}

export class LindoSemanticPalette {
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

  constructor(
    danger: string, dangerBg: string, dangerBorder: string, onDanger: string,
    warning: string, warningBg: string, warningBorder: string,
    success: string, successBg: string, successRail: string,
    info: string, infoBg: string, verifyTint: string, verifyBg: string,
    unreadRowTintAlpha: number, unreadBadgeBg: string,
    unreadBadgeFg: string, unreadDot: string, likeFg: string,
    scrimModal: string, scrimSheet: string, scrimLightbox: string
  ) {
    this.danger = danger;
    this.dangerBg = dangerBg;
    this.dangerBorder = dangerBorder;
    this.onDanger = onDanger;
    this.warning = warning;
    this.warningBg = warningBg;
    this.warningBorder = warningBorder;
    this.success = success;
    this.successBg = successBg;
    this.successRail = successRail;
    this.info = info;
    this.infoBg = infoBg;
    this.verifyTint = verifyTint;
    this.verifyBg = verifyBg;
    this.unreadRowTintAlpha = unreadRowTintAlpha;
    this.unreadBadgeBg = unreadBadgeBg;
    this.unreadBadgeFg = unreadBadgeFg;
    this.unreadDot = unreadDot;
    this.likeFg = likeFg;
    this.scrimModal = scrimModal;
    this.scrimSheet = scrimSheet;
    this.scrimLightbox = scrimLightbox;
  }
}

export class LindoPalette {
  readonly isDark: boolean;
  readonly isLightweight: boolean;
  readonly preset: LindoColorPresetKey;
  readonly brandTheme: LindoBrandThemeKey;
  readonly surface: LindoSurfacePalette;
  readonly semantic: LindoSemanticPalette;
  readonly accent: string;
  readonly activeChipBg: string;
  readonly activeChipFg: string;
  readonly publishBg: string;
  readonly publishFg: string;
  readonly verifyTint: string;
  readonly verifyBg: string;
  readonly unreadBadgeBg: string;
  readonly radius: LindoRadiusTokens;
  readonly swatch: string;
  readonly logoDo: string;

  constructor(
    isDark: boolean, isLightweight: boolean, preset: LindoColorPresetKey,
    brandTheme: LindoBrandThemeKey, surface: LindoSurfacePalette, semantic: LindoSemanticPalette,
    accent: string, activeChipBg: string, activeChipFg: string, publishBg: string, publishFg: string,
    radius: LindoRadiusTokens, swatch: string = '', logoDo: string = ''
  ) {
    this.isDark = isDark;
    this.isLightweight = isLightweight;
    this.preset = preset;
    this.brandTheme = brandTheme;
    this.surface = surface;
    this.semantic = semantic;
    this.accent = accent;
    this.activeChipBg = activeChipBg;
    this.activeChipFg = activeChipFg;
    this.publishBg = publishBg;
    this.publishFg = publishFg;
    this.verifyTint = semantic.verifyTint;
    this.verifyBg = semantic.verifyBg;
    this.unreadBadgeBg = semantic.unreadBadgeBg;
    this.radius = radius;
    this.swatch = swatch.length > 0 ? swatch : accent;
    this.logoDo = logoDo.length > 0 ? logoDo : accent;
  }
}

const STD_LIGHT_DEFAULT: LindoSurfacePalette = new LindoSurfacePalette('#F4F6F8', '#F4F6F8', '#F8F9FB', '#FFFFFF', '#ECEEF2', '#FAFBFD', '#E5E7EB', '#E5E7EB', '#DFE1E5', '#161A22', '#161A22', '#242933', '#4F5665', '#5F6776', '#160F172A', '#100F172A', '#E5E7EB', '#0B0F172A', '#140F172A');
const STD_LIGHT_WEB: LindoSurfacePalette = new LindoSurfacePalette('#FFFFFF', '#F5F6F7', '#FFFFFF', '#FFFFFF', '#F5F6F7', '#F0F4F8', '#F5F6F7', '#FFFFFF', '#EAECEF', '#222222', '#222222', '#222222', '#646464', '#6B6B6B', '#E5E7EB', '#EEF0F3', '#F5F6F7', '#0A0F172A', '#120F172A');
const STD_LIGHT_CHARCOAL: LindoSurfacePalette = new LindoSurfacePalette('#F2F4F7', '#EAECEF', '#F7F8FA', '#FFFFFF', '#EAECEF', '#FFFFFF', '#E4E7EC', '#E9ECF1', '#DCE0E6', '#1D242E', '#1D242E', '#2A323F', '#545E6D', '#5E6776', '#D5DAE2', '#E1E5EC', '#EAECEF', '#0A0F172A', '#130F172A');
const STD_DARK_DEFAULT: LindoSurfacePalette = new LindoSurfacePalette('#161A23', '#161A23', '#161A23', '#1B202B', '#11141B', '#1C212E', '#1B202B', '#0C0E13', '#212735', '#DADBDF', '#DADBDF', '#C9CBCF', '#9297A3', '#838A98', '#0FFFFFFF', '#0BFFFFFF', '#1B202B', '#0DDADBDF', '#16DADBDF');
const STD_DARK_WEB: LindoSurfacePalette = new LindoSurfacePalette('#222222', '#1E1E1E', '#2A2A2A', '#2F2F2F', '#222222', '#313131', '#1C1C1C', '#1C1C1C', '#363636', '#DDDDDD', '#DDDDDD', '#D2D2D2', '#ADADAD', '#969696', '#383838', '#2F2F2F', '#1B1B1B', '#0DFFFFFF', '#16FFFFFF');
const STD_DARK_CHARCOAL: LindoSurfacePalette = new LindoSurfacePalette('#1C2128', '#191E24', '#22272E', '#272D36', '#1C2128', '#292F38', '#272D36', '#171B21', '#2D333B', '#DCE3EA', '#DCE3EA', '#CDD5DF', '#9CAAB8', '#8B98A6', '#373E47', '#2D333B', '#191E24', '#0DDCE3EA', '#16DCE3EA');
const LW_LIGHT: LindoSurfacePalette = new LindoSurfacePalette('#FFFFFF', '#FAFAFB', '#FFFFFF', '#FFFFFF', '#FAFAFB', '#F2F4F7', '#F3F4F6', '#F7F8FA', '#EEF0F4', '#111827', '#111827', '#1F2937', '#525866', '#687080', '#E9ECF0', '#F0F2F5', '#F3F4F6', '#090F172A', '#110F172A');
const LW_DARK: LindoSurfacePalette = new LindoSurfacePalette('#111214', '#111214', '#111214', '#17191E', '#141619', '#1C1F24', '#1A1D22', '#141619', '#22252C', '#ECEEF2', '#ECEEF2', '#D4D7DD', '#949BA8', '#7E8593', '#23262E', '#1C1F26', '#1A1D22', '#0BECEEF2', '#14ECEEF2');

export function findLindoBrandTheme(key: LindoBrandThemeKey): LindoBrandThemeSpec {
  for (let i: number = 0; i < LINDO_BRAND_THEMES.length; i++) {
    if (LINDO_BRAND_THEMES[i].key === key) {
      return LINDO_BRAND_THEMES[i];
    }
  }
  return LINDO_BRAND_THEMES[1];
}

export function resolveLindoSemanticPalette(
  isDark: boolean,
  surface: LindoSurfacePalette,
  accent: string,
  activeChipBg: string,
  activeChipFg: string,
  publishBg: string,
  publishFg: string,
  swatch: string,
  logoDo: string
): LindoSemanticPalette {
  void surface;
  void activeChipBg;
  void activeChipFg;
  void publishBg;
  void publishFg;
  void swatch;
  void logoDo;
  if (isDark) {
    return new LindoSemanticPalette('#F87171', '#1CF87171', '#6BF87171', '#111214', '#FBBF24', '#1CFBBF24', '#5CFBBF24', '#34D399', '#2134D399', '#9E34D399', '#60A5FA', '#1F60A5FA', '#FCD34D', '#1B202B', 0.08, accent, '#111827', '#EF4444', '#FB7185', '#8F000000', '#85000000', '#E0000000');
  }
  return new LindoSemanticPalette('#B91C1C', '#17DC2626', '#5CDC2626', '#FFFFFF', '#92400E', '#17D97706', '#57D97706', '#065F46', '#1A059669', '#8C059669', '#1D4ED8', '#172563EB', '#92400E', '#E5E7EB', 0.06, accent, '#FFFFFF', '#D92D3F', '#E11D48', '#6B0F172A', '#5C0F172A', '#E0000000');
}

export function resolveLindoPalette(
  isDark: boolean,
  preset: LindoColorPresetKey = 'lindo_default',
  brandTheme: LindoBrandThemeKey = 'OFFICIAL_GOLD',
  isLightweight: boolean = false
): LindoPalette {
  let surface: LindoSurfacePalette = STD_DARK_DEFAULT;
  if (isLightweight) {
    surface = isDark ? LW_DARK : LW_LIGHT;
  } else if (isDark) {
    surface = preset === 'linuxdo_web' ? STD_DARK_WEB : (preset === 'soft_charcoal' ? STD_DARK_CHARCOAL : STD_DARK_DEFAULT);
  } else {
    surface = preset === 'linuxdo_web' ? STD_LIGHT_WEB : (preset === 'soft_charcoal' ? STD_LIGHT_CHARCOAL : STD_LIGHT_DEFAULT);
  }
  const brand: LindoBrandThemeSpec = findLindoBrandTheme(brandTheme);
  const accent: string = isDark ? brand.darkAccent : brand.lightAccent;
  const activeChipBg: string = isDark ? brand.darkChipBg : brand.lightChipBg;
  const activeChipFg: string = isDark ? brand.darkChipFg : brand.lightChipFg;
  const publishBg: string = isDark ? brand.darkPublishBg : brand.lightPublishBg;
  const publishFg: string = isDark ? brand.darkPublishFg : brand.lightPublishFg;
  const semantic: LindoSemanticPalette = resolveLindoSemanticPalette(
    isDark,
    surface,
    accent,
    activeChipBg,
    activeChipFg,
    publishBg,
    publishFg,
    brand.swatch,
    brand.logoDo
  );
  return new LindoPalette(
    isDark,
    isLightweight,
    preset,
    brand.key,
    surface,
    semantic,
    accent,
    activeChipBg,
    activeChipFg,
    publishBg,
    publishFg,
    isLightweight ? LINDO_RADIUS_LIGHTWEIGHT : LINDO_RADIUS_STANDARD,
    brand.swatch,
    brand.logoDo
  );
}

export class LindoTokens {
  /** Dedicated high-contrast foreground tokens for fixed dark/light media scrims & bright swatches (decoupled from semantic.onDanger). */
  static readonly ON_DARK_INK: string = '#F8FAFC';
  static readonly ON_LIGHT_INK: string = '#111827';
}

export class LindoMetrics {
  static readonly SPACING_XS: number = 4;
  static readonly SPACING_SM: number = 8;
  static readonly SPACING_MD: number = 12;
  static readonly SPACING_LG: number = 16;
  static readonly SPACING_XL: number = 20;
  static readonly SPACING_XXL: number = 24;
  static readonly HAIRLINE: number = 0.5;
  static readonly PAGE_HORIZONTAL: number = 16;
  static readonly SETTING_ROW_MIN_HEIGHT: number = 48;
  static readonly MOBILE_MIN_HIT_TARGET: number = 44;
  static readonly MOBILE_PREFERRED_HIT_TARGET: number = 48;
  static readonly MODAL_COMPACT_MAX_WIDTH: number = 420;
  static readonly MODAL_STANDARD_MAX_WIDTH: number = 460;
  static readonly MODAL_SEARCH_MAX_WIDTH: number = 640;
  static readonly SETTINGS_MAX_WIDTH: number = 600;
  static readonly DISCOVER_MAX_WIDTH: number = 840;
  static readonly TOPIC_READER_MAX_WIDTH: number = 900;
  static readonly MOTION_FAST_MS: number = 120;
  static readonly MOTION_NORMAL_MS: number = 200;
  static readonly MOTION_SHEET_MS: number = 260;
  static readonly MOTION_SPINNER_MS: number = 720;
  static readonly MOTION_REFRESH_SPIN_MS: number = 760;
  static readonly MOTION_SKELETON_PULSE_MS: number = 900;
  static readonly MOTION_BRAND_PULSE_MS: number = 1400;
  static readonly MOTION_COMET_SPIN_MS: number = 1350;
  static readonly MOTION_WAVE_DOT_MS: number = 960;
}
