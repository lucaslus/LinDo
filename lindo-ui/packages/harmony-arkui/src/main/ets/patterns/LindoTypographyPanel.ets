// Lindo UI HarmonyOS NEXT — L5 Pattern: LindoTypographyPanel (LD-TYPOGRAPHY-PANEL, 1:1 parity with Android Compose)
import {
  LINDO_FONT_SCALE_LABELS,
  LINDO_FONT_SCALE_PRESETS,
  LindoMetrics,
  LindoPalette,
  resolveLindoPalette
} from '../tokens/LindoTokens';
import { applyLindoThemePack, LindoThemePack } from '../tokens/LindoThemePacks';
import {
  LindoDiscreteStep,
  LindoSegmentOption,
  LindoSegmentedControl
} from '../forms/LindoChoiceControls';
import { LindoThemePackRegistry } from '../foundations/LindoExtensibility';
import { LindoDivider } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState,
  lindoWithAlpha
} from '../foundations/LindoTheme';
import { LindoButton } from '../primitives/LindoButton';

export type LindoReaderFontFamily = 'system' | 'serif' | 'mono';
export type LindoReaderWidth = 'narrow' | 'standard' | 'wide';
export type LindoReaderPaperTheme = 'theme' | 'light' | 'sepia' | 'dark';

const FONT_FAMILY_OPTIONS: LindoSegmentOption[] = [
  { value: 'system', label: '系统', badge: 'Aa' },
  { value: 'serif', label: '衬线', badge: '宋' },
  { value: 'mono', label: '等宽', badge: '</>' }
];

const READING_WIDTH_OPTIONS: LindoSegmentOption[] = [
  { value: 'narrow', label: '窄栏' },
  { value: 'standard', label: '标准' },
  { value: 'wide', label: '宽栏' }
];

interface PaperOptionSpec {
  readonly key: LindoReaderPaperTheme;
  readonly label: string;
}

const PAPER_THEME_OPTIONS: PaperOptionSpec[] = [
  { key: 'theme', label: '跟随主题' },
  { key: 'light', label: '浅色' },
  { key: 'sepia', label: '护眼' },
  { key: 'dark', label: '深色' }
];

function buildDefaultFontSteps(): LindoDiscreteStep[] {
  const out: LindoDiscreteStep[] = [];
  for (let i: number = 0; i < LINDO_FONT_SCALE_PRESETS.length; i++) {
    out.push({
      value: LINDO_FONT_SCALE_PRESETS[i],
      label: i < LINDO_FONT_SCALE_LABELS.length ? LINDO_FONT_SCALE_LABELS[i] : `${LINDO_FONT_SCALE_PRESETS[i]}x`
    });
  }
  return out;
}

const DEFAULT_FONT_STEPS: LindoDiscreteStep[] = buildDefaultFontSteps();

interface PaperSwatchColors {
  readonly bg: string;
  readonly fg: string;
  readonly border: string;
}

/**
 * LD-TYPOGRAPHY-PANEL: Reader typography & paper-theme control panel.
 * Derives all 4 paper swatches (`theme | light | sepia | dark`) purely from SSOT `resolveLindoPalette` +
 * `LindoThemePackRegistry.findById('warm_paper')` (ZERO hardcoded hex literals!).
 */
@Component
export struct LindoTypographyPanel {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop fontFamily: LindoReaderFontFamily = 'system';
  @Prop fontStep: number = 2;
  @Prop fontSteps: LindoDiscreteStep[] = DEFAULT_FONT_STEPS;
  @Prop readingWidth: LindoReaderWidth = 'standard';
  @Prop paperTheme: LindoReaderPaperTheme = 'theme';
  @Prop showWidthControl: boolean = true;
  @Prop resetLabel: string = '恢复默认';
  @Prop testId: string = '';
  onFontFamilyChange?: (next: LindoReaderFontFamily) => void = undefined;
  onFontStepChange?: (nextStep: number) => void = undefined;
  onReadingWidthChange?: (next: LindoReaderWidth) => void = undefined;
  onPaperThemeChange?: (next: LindoReaderPaperTheme) => void = undefined;
  onReset?: () => void = undefined;

  private activeSteps(): LindoDiscreteStep[] {
    return this.fontSteps.length > 0 ? this.fontSteps : DEFAULT_FONT_STEPS;
  }

  private clampedStep(): number {
    const steps: LindoDiscreteStep[] = this.activeSteps();
    return Math.max(0, Math.min(steps.length - 1, Math.floor(this.fontStep)));
  }

  private currentStepLabel(): string {
    const steps: LindoDiscreteStep[] = this.activeSteps();
    const idx: number = this.clampedStep();
    return steps[idx].label;
  }

  private resolvePaperSwatch(key: LindoReaderPaperTheme): PaperSwatchColors {
    const brand = this.theme.palette.brandTheme;
    if (key === 'theme') {
      const p: LindoPalette = this.theme.palette;
      return { bg: p.surface.canvas, fg: p.surface.inkPrimary, border: p.surface.hairline };
    }
    if (key === 'dark') {
      const p: LindoPalette = resolveLindoPalette(true, 'lindo_default', brand, false);
      return { bg: p.surface.canvas, fg: p.surface.inkPrimary, border: p.surface.hairline };
    }
    const lightBase: LindoPalette = resolveLindoPalette(false, 'lindo_default', brand, false);
    if (key === 'sepia') {
      const warmPack: LindoThemePack | undefined = LindoThemePackRegistry.findById('warm_paper');
      const sepia: LindoPalette = applyLindoThemePack(lightBase, warmPack);
      return { bg: sepia.surface.canvas, fg: sepia.surface.inkPrimary, border: sepia.surface.hairline };
    }
    return { bg: lightBase.surface.canvas, fg: lightBase.surface.inkPrimary, border: lightBase.surface.hairline };
  }

  build() {
    Column({ space: 12 }) {
      // 1. Font Family
      Column({ space: 6 }) {
        Text('字体')
          .fontColor(this.theme.palette.surface.inkSecondary)
          .fontSize(lindoMetaFp(12, this.theme))
          .fontWeight(FontWeight.Medium)
        LindoSegmentedControl({
          options: FONT_FAMILY_OPTIONS,
          selected: this.fontFamily,
          fullWidth: true,
          onSelect: (val: string) => {
            if (this.onFontFamilyChange !== undefined) {
              const next: LindoReaderFontFamily = val === 'serif' ? 'serif' : (val === 'mono' ? 'mono' : 'system');
              this.onFontFamilyChange(next);
            }
          }
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      // 2. Font Step (A- / label / A+)
      Column({ space: 6 }) {
        Text('字号')
          .fontColor(this.theme.palette.surface.inkSecondary)
          .fontSize(lindoMetaFp(12, this.theme))
          .fontWeight(FontWeight.Medium)

        Row({ space: 8 }) {
          Row() {
            Text('A-')
              .fontColor(this.clampedStep() > 0 ? this.theme.palette.surface.inkPrimary : this.theme.palette.surface.inkTertiary)
              .fontSize(lindoReadingFp(14, this.theme))
              .fontWeight(FontWeight.Medium)
          }
          .layoutWeight(1)
          .constraintSize({
            minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
            minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
          })
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .borderRadius(lindoRadiusVp('xs', this.theme))
          .backgroundColor(this.theme.palette.surface.subtleSurface)
          .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
          .opacity(this.clampedStep() > 0 ? 1.0 : 0.45)
          .enabled(this.clampedStep() > 0)
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText('减小字号')
          .onClick(() => {
            if (this.clampedStep() > 0 && this.onFontStepChange !== undefined) {
              this.onFontStepChange(this.clampedStep() - 1);
            }
          })

          Row() {
            Text(this.currentStepLabel())
              .fontColor(this.theme.palette.surface.inkPrimary)
              .fontSize(lindoReadingFp(13.5, this.theme))
              .fontWeight(FontWeight.Medium)
              .maxLines(1)
          }
          .layoutWeight(1.2)
          .constraintSize({
            minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
            minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
          })
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .accessibilityText(`当前字号 ${this.currentStepLabel()}`)

          Row() {
            Text('A+')
              .fontColor(
                this.clampedStep() < this.activeSteps().length - 1
                  ? this.theme.palette.surface.inkPrimary
                  : this.theme.palette.surface.inkTertiary
              )
              .fontSize(lindoReadingFp(14, this.theme))
              .fontWeight(FontWeight.Medium)
          }
          .layoutWeight(1)
          .constraintSize({
            minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
            minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
          })
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .borderRadius(lindoRadiusVp('xs', this.theme))
          .backgroundColor(this.theme.palette.surface.subtleSurface)
          .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
          .opacity(this.clampedStep() < this.activeSteps().length - 1 ? 1.0 : 0.45)
          .enabled(this.clampedStep() < this.activeSteps().length - 1)
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText('增大字号')
          .onClick(() => {
            if (this.clampedStep() < this.activeSteps().length - 1 && this.onFontStepChange !== undefined) {
              this.onFontStepChange(this.clampedStep() + 1);
            }
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      // 3. Reading Width
      if (this.showWidthControl) {
        Column({ space: 6 }) {
          Text('版心宽度')
            .fontColor(this.theme.palette.surface.inkSecondary)
            .fontSize(lindoMetaFp(12, this.theme))
            .fontWeight(FontWeight.Medium)
          LindoSegmentedControl({
            options: READING_WIDTH_OPTIONS,
            selected: this.readingWidth,
            fullWidth: true,
            onSelect: (val: string) => {
              if (this.onReadingWidthChange !== undefined) {
                const next: LindoReaderWidth = val === 'narrow' ? 'narrow' : (val === 'wide' ? 'wide' : 'standard');
                this.onReadingWidthChange(next);
              }
            }
          })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }

      // 4. Paper Theme (4 SSOT swatches, zero hardcoded hex)
      Column({ space: 6 }) {
        Text('护眼纸色')
          .fontColor(this.theme.palette.surface.inkSecondary)
          .fontSize(lindoMetaFp(12, this.theme))
          .fontWeight(FontWeight.Medium)

        Row({ space: 6 }) {
          ForEach(PAPER_THEME_OPTIONS, (opt: PaperOptionSpec) => {
            Row({ space: 4 }) {
              // 16×16 circular "文" swatch derived from SSOT palette (zero dark-mode glare)
              Stack({ alignContent: Alignment.Center }) {
                Text('文')
                  .fontColor(this.resolvePaperSwatch(opt.key).fg)
                  .fontSize(9.5)
                  .fontWeight(FontWeight.Medium)
                  .maxLines(1)
              }
              .width(16)
              .height(16)
              .borderRadius(lindoRadiusVp('pill', this.theme))
              .backgroundColor(this.resolvePaperSwatch(opt.key).bg)
              .border({ width: LindoMetrics.HAIRLINE, color: this.resolvePaperSwatch(opt.key).border })

              Text(opt.label)
                .fontColor(
                  this.paperTheme === opt.key
                    ? this.theme.palette.activeChipFg
                    : this.theme.palette.surface.inkPrimary
                )
                .fontSize(lindoMetaFp(11.5, this.theme))
                .fontWeight(this.paperTheme === opt.key ? FontWeight.Medium : FontWeight.Normal)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .layoutWeight(1)
            .constraintSize({
              minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
              minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
            })
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .padding({ left: 4, right: 4 })
            .borderRadius(lindoRadiusVp('xs', this.theme))
            .backgroundColor(
              this.paperTheme === opt.key
                ? this.theme.palette.activeChipBg
                : this.theme.palette.surface.subtleSurface
            )
            .border({
              width: this.paperTheme === opt.key ? 1 : LindoMetrics.HAIRLINE,
              color: this.paperTheme === opt.key
                ? lindoWithAlpha(this.theme.palette.accent, 0.65)
                : this.theme.palette.surface.hairline
            })
            .accessibilityRole(AccessibilityRoleType.RADIO)
            .accessibilityText(this.paperTheme === opt.key ? `${opt.label}，已选中` : opt.label)
            .onClick(() => {
              if (this.onPaperThemeChange !== undefined) {
                this.onPaperThemeChange(opt.key);
              }
            })
          }, (opt: PaperOptionSpec) => opt.key)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      if (this.onReset !== undefined) {
        LindoDivider({ soft: true })
        Row() {
          LindoButton({
            text: this.resetLabel,
            variant: 'ghost',
            buttonSize: 'sm',
            leadingIcon: 'Undo',
            onAction: this.onReset
          })
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
      }
    }
    .width('100%')
    .padding(14)
    .borderRadius(lindoRadiusVp('sm', this.theme))
    .backgroundColor(this.theme.palette.surface.elevatedSurface)
    .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
