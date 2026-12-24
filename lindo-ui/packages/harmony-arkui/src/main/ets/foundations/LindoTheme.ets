// Lindo UI HarmonyOS NEXT — Theme Root Provider, Tiered Typography & Silky Theme Transitions
import {
  computeLindoTieredFontScales,
  LindoBrandThemeKey,
  LindoColorPresetKey,
  LindoPalette,
  LindoTieredFontScales,
  resolveLindoPalette
} from '../tokens/LindoTokens';
import {
  applyLindoThemePack,
  LindoThemePack
} from '../tokens/LindoThemePacks';
import {
  DEFAULT_LINDO_COMPONENT_DEFAULTS,
  LindoComponentDefaults,
  LindoComponentDefaultsPatch,
  LindoThemePackRegistry,
  mergeLindoComponentDefaults
} from './LindoExtensibility';

export const LINDO_THEME_PROVIDE_KEY: string = 'lindoTheme';
export const LINDO_THEME_TRANSITION_MS: number = 220;

export type LindoRadiusSlot = 'none' | 'xs' | 'sm' | 'md' | 'pill';

export class LindoThemeState {
  readonly palette: LindoPalette;
  readonly fontScale: number;
  readonly fontScales: LindoTieredFontScales;
  readonly themePackId: string;
  readonly themePack?: LindoThemePack;
  readonly reduceMotion: boolean;
  readonly defaults: LindoComponentDefaults;

  constructor(
    palette: LindoPalette,
    fontScale: number,
    fontScales: LindoTieredFontScales,
    themePackId: string,
    themePack: LindoThemePack | undefined,
    reduceMotion: boolean,
    defaults: LindoComponentDefaults
  ) {
    this.palette = palette;
    this.fontScale = fontScale;
    this.fontScales = fontScales;
    this.themePackId = themePackId;
    this.themePack = themePack;
    this.reduceMotion = reduceMotion;
    this.defaults = defaults;
  }

  extension(key: string): string | undefined {
    return LindoThemePackRegistry.extensionValue(this.themePack, key);
  }
}

export function createLindoThemeState(
  isDark: boolean = true,
  preset: LindoColorPresetKey = 'lindo_default',
  brandTheme: LindoBrandThemeKey = 'OFFICIAL_GOLD',
  isLightweight: boolean = false,
  fontScale: number = 1.0,
  themePackId: string = '',
  reduceMotion: boolean = false,
  defaultsPatch?: LindoComponentDefaultsPatch
): LindoThemeState {
  const basePalette: LindoPalette = resolveLindoPalette(isDark, preset, brandTheme, isLightweight);
  const pack: LindoThemePack | undefined = LindoThemePackRegistry.findById(themePackId);
  const resolvedPalette: LindoPalette = applyLindoThemePack(basePalette, pack);
  const fontScales: LindoTieredFontScales = computeLindoTieredFontScales(fontScale);
  const defaults: LindoComponentDefaults = mergeLindoComponentDefaults(DEFAULT_LINDO_COMPONENT_DEFAULTS, defaultsPatch);
  return new LindoThemeState(
    resolvedPalette,
    fontScale,
    fontScales,
    themePackId,
    pack,
    reduceMotion,
    defaults
  );
}

/**
 * Nonlinear tiered typography helpers (Reading 1.0x / Meta 0.5x / Chrome 0.25x).
 */
export function lindoReadingFp(baseFp: number, state: LindoThemeState): number {
  return Math.round(baseFp * state.fontScales.reading * 10) / 10;
}

export function lindoMetaFp(baseFp: number, state: LindoThemeState): number {
  return Math.round(baseFp * state.fontScales.meta * 10) / 10;
}

export function lindoChromeFp(baseFp: number, state: LindoThemeState): number {
  return Math.round(baseFp * state.fontScales.chrome * 10) / 10;
}

export function lindoRadiusVp(slot: LindoRadiusSlot, state: LindoThemeState): number {
  const r = state.palette.radius;
  switch (slot) {
    case 'none':
      return r.none;
    case 'xs':
      return r.xs;
    case 'sm':
      return r.sm;
    case 'md':
      return r.md;
    case 'pill':
      return r.pill;
  }
}

/**
 * Applies an alpha [0, 1] to a #RRGGBB or #AARRGGBB color string, returning ArkUI #AARRGGBB.
 */
export function lindoWithAlpha(hexColor: string, alpha: number): string {
  const safeAlpha: number = Math.max(0, Math.min(1, alpha));
  const raw: string = hexColor.trim();
  if (!raw.startsWith('#')) {
    return raw;
  }
  const body: string = raw.slice(1);
  let rgb: string = body;
  if (body.length === 8) {
    rgb = body.slice(2);
  } else if (body.length !== 6) {
    return raw;
  }
  const aa: string = Math.round(safeAlpha * 255).toString(16).toUpperCase().padStart(2, '0');
  return `#${aa}${rgb}`;
}

/**
 * Runs a silky 220ms EaseOut ArkUI theme transition (instant when reduceMotion is true).
 */
export function runLindoThemeTransition(
  uiContext: UIContext | undefined,
  reduceMotion: boolean,
  applyChange: () => void
): void {
  if (reduceMotion || uiContext === undefined) {
    applyChange();
    return;
  }
  uiContext.animateTo({
    duration: LINDO_THEME_TRANSITION_MS,
    curve: Curve.EaseOut
  }, () => {
    applyChange();
  });
}

@Builder
function lindoDefaultThemeSlot(): void {
}

/**
 * LD-THEME: Root theme provider broadcasting palette, theme packs, nonlinear font scales,
 * and component defaults via `@Provide('lindoTheme')` with silky 220ms animated theme switches.
 */
@Component
export struct LindoThemeProvider {
  @Prop @Watch('onThemeInputsChanged') isDark: boolean = true;
  @Prop @Watch('onThemeInputsChanged') preset: LindoColorPresetKey = 'lindo_default';
  @Prop @Watch('onThemeInputsChanged') brandTheme: LindoBrandThemeKey = 'OFFICIAL_GOLD';
  @Prop @Watch('onThemeInputsChanged') isLightweight: boolean = false;
  @Prop @Watch('onThemeInputsChanged') fontScale: number = 1.0;
  @Prop @Watch('onThemeInputsChanged') themePackId: string = '';
  @Prop @Watch('onThemeInputsChanged') reduceMotion: boolean = false;
  @Prop @Watch('onThemeInputsChanged') animateThemeSwitch: boolean = true;
  defaultsPatch?: LindoComponentDefaultsPatch = undefined;
  @BuilderParam content: () => void = lindoDefaultThemeSlot;

  @Provide('lindoTheme') theme: LindoThemeState = createLindoThemeState();

  aboutToAppear(): void {
    this.theme = this.buildState();
  }

  private buildState(): LindoThemeState {
    return createLindoThemeState(
      this.isDark,
      this.preset,
      this.brandTheme,
      this.isLightweight,
      this.fontScale,
      this.themePackId,
      this.reduceMotion,
      this.defaultsPatch
    );
  }

  private onThemeInputsChanged(): void {
    const nextState: LindoThemeState = this.buildState();
    const shouldAnimate: boolean = this.animateThemeSwitch &&
      !this.reduceMotion &&
      nextState.defaults.enableThemeTransitions;
    if (!shouldAnimate) {
      this.theme = nextState;
      return;
    }
    try {
      runLindoThemeTransition(this.getUIContext(), false, () => {
        this.theme = nextState;
      });
    } catch (_err) {
      this.theme = nextState;
    }
  }

  build() {
    Column() {
      this.content();
    }
    .width('100%')
    .backgroundColor(this.theme.palette.surface.canvas)
  }
}
