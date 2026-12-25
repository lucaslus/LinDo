// Lindo UI HarmonyOS NEXT — L2 Forms: SegmentedControl, RadioGroup, DiscreteSlider, ThemeSwatchPicker (1:1 parity with Android Compose)
import {
  LINDO_BRAND_THEMES,
  LindoBrandThemeKey,
  LindoBrandThemeSpec,
  LindoMetrics
} from '../tokens/LindoTokens';
import { lindoHexLuminance } from '../foundations/LindoExtensibility';
import { LindoDivider, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoChromeFp,
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';

export type LindoSegmentLayout = 'inline' | 'grid';

export interface LindoSegmentOption {
  readonly value: string;
  readonly label: string;
  readonly iconName?: string;
  readonly badge?: string;
  readonly enabled?: boolean;
}

interface SegmentGridRow {
  readonly rowIndex: number;
  readonly items: LindoSegmentOption[];
}

/**
 * LD-SEGMENT: Single canonical segmented track (2-5 exclusive modes, 1:1 parity with Android Compose).
 * Supports `inline` (with optional `wrap`), `grid` (multi-column cells), and optional option `badge` / `iconName`.
 */
@Component
export struct LindoSegmentedControl {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop options: LindoSegmentOption[] = [];
  @Prop selected: string = '';
  @Prop fullWidth: boolean = false;
  @Prop layout: LindoSegmentLayout = 'inline';
  @Prop columns: number = 2;
  @Prop wrap: boolean = false;
  @Prop testId: string = '';
  onSelect?: (value: string) => void = undefined;

  private gridRows(): SegmentGridRow[] {
    const cols: number = Math.max(1, Math.floor(this.columns));
    const rows: SegmentGridRow[] = [];
    for (let i: number = 0; i < this.options.length; i += cols) {
      rows.push({ rowIndex: rows.length, items: this.options.slice(i, i + cols) });
    }
    return rows;
  }

  @Builder
  private segmentButton(opt: LindoSegmentOption, useWeight: boolean): void {
    Row({ space: 5 }) {
      if (opt.iconName !== undefined && opt.iconName.length > 0) {
        LindoIcon({
          name: opt.iconName,
          sizeVp: 14,
          color: opt.value === this.selected ? this.theme.palette.activeChipFg : this.theme.palette.surface.inkSecondary
        })
      }
      if (opt.badge !== undefined && opt.badge.length > 0) {
        Text(opt.badge)
          .fontColor(opt.value === this.selected ? this.theme.palette.activeChipFg : this.theme.palette.surface.inkPrimary)
          .fontSize(lindoChromeFp(13, this.theme))
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
      }
      Text(opt.label)
        .fontColor(opt.value === this.selected ? this.theme.palette.activeChipFg : this.theme.palette.surface.inkSecondary)
        .fontSize(lindoChromeFp(13, this.theme))
        .fontWeight(opt.value === this.selected ? FontWeight.Medium : FontWeight.Normal)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .layoutWeight(useWeight ? 1 : 0)
    .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
    .borderRadius(lindoRadiusVp('xs', this.theme))
    .backgroundColor(opt.value === this.selected ? this.theme.palette.activeChipBg : Color.Transparent)
    .opacity(opt.enabled === false ? 0.45 : 1.0)
    .enabled(opt.enabled !== false)
    .accessibilityRole(AccessibilityRoleType.RADIO)
    .accessibilityText(opt.label)
    .onClick(() => {
      if (opt.enabled !== false && this.onSelect !== undefined) {
        this.onSelect(opt.value);
      }
    })
  }

  build() {
    if (this.layout === 'grid') {
      Column({ space: 2 }) {
        ForEach(this.gridRows(), (row: SegmentGridRow) => {
          Row({ space: 2 }) {
            ForEach(row.items, (opt: LindoSegmentOption) => {
              this.segmentButton(opt, true);
            }, (opt: LindoSegmentOption) => opt.value)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }, (row: SegmentGridRow) => `seg_row_${row.rowIndex}`)
      }
      .width('100%')
      .padding(2)
      .borderRadius(lindoRadiusVp('xs', this.theme))
      .backgroundColor(this.theme.palette.surface.subtleSurface)
      .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
      .id(this.testId.length > 0 ? this.testId : undefined)
    } else if (this.wrap) {
      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
        ForEach(this.options, (opt: LindoSegmentOption) => {
          Row() {
            this.segmentButton(opt, false);
          }
          .margin({ right: 2, bottom: 2 })
        }, (opt: LindoSegmentOption) => opt.value)
      }
      .width(this.fullWidth ? '100%' : undefined)
      .padding(2)
      .borderRadius(lindoRadiusVp('xs', this.theme))
      .backgroundColor(this.theme.palette.surface.subtleSurface)
      .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
      .id(this.testId.length > 0 ? this.testId : undefined)
    } else {
      Row({ space: 2 }) {
        ForEach(this.options, (opt: LindoSegmentOption) => {
          this.segmentButton(opt, this.fullWidth);
        }, (opt: LindoSegmentOption) => opt.value)
      }
      .width(this.fullWidth ? '100%' : undefined)
      .padding(2)
      .alignItems(VerticalAlign.Center)
      .borderRadius(lindoRadiusVp('xs', this.theme))
      .backgroundColor(this.theme.palette.surface.subtleSurface)
      .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
      .id(this.testId.length > 0 ? this.testId : undefined)
    }
  }
}

export type LindoRadioIndicator = 'radio' | 'check';

export interface LindoRadioOption {
  readonly value: string;
  readonly label: string;
  /** Optional description; when omitted, the row auto-centers vertically for a crisp single-line look. */
  readonly description?: string;
  readonly enabled?: boolean;
}

/**
 * LD-RADIO-GROUP: Flat hairline-separated exclusive radio rows (replaces nested bordered cards inside modals).
 * Automatically uses `VerticalAlign.Center` when `description` is omitted, and `VerticalAlign.Top` when present.
 */
@Component
export struct LindoRadioGroup {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop options: LindoRadioOption[] = [];
  @Prop selected: string = '';
  @Prop indicator: LindoRadioIndicator = 'radio';
  @Prop showDividers: boolean = true;
  @Prop dense: boolean = false;
  onSelect?: (value: string) => void = undefined;

  private hasDesc(opt: LindoRadioOption): boolean {
    return opt.description !== undefined && opt.description.length > 0;
  }

  private resolveLabelColor(opt: LindoRadioOption): string {
    const active: boolean = opt.value === this.selected;
    if (this.indicator === 'check' && active) {
      return this.theme.palette.activeChipFg;
    }
    return active ? this.theme.palette.surface.inkPrimary : this.theme.palette.surface.inkBody;
  }

  build() {
    Column() {
      ForEach(this.options, (opt: LindoRadioOption, idx: number) => {
        Column() {
          if (this.showDividers && idx > 0) {
            LindoDivider({ soft: true })
          }
          Row({ space: 12 }) {
            if (this.indicator === 'radio') {
              Row() {
                if (opt.value === this.selected) {
                  Row()
                    .width(8)
                    .height(8)
                    .borderRadius(lindoRadiusVp('pill', this.theme))
                    .backgroundColor(this.theme.palette.accent)
                }
              }
              .width(16)
              .height(16)
              .margin({ top: this.hasDesc(opt) ? 2 : 0 })
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .borderRadius(lindoRadiusVp('pill', this.theme))
              .border({
                width: 1.5,
                color: opt.value === this.selected ? this.theme.palette.accent : this.theme.palette.surface.inkTertiary
              })
            }

            Column({ space: this.hasDesc(opt) ? 2 : 0 }) {
              Text(opt.label)
                .fontColor(this.resolveLabelColor(opt))
                .fontSize(lindoReadingFp(14, this.theme))
                .fontWeight(FontWeight.Medium)
              if (this.hasDesc(opt)) {
                Text(opt.description ?? '')
                  .fontColor(this.theme.palette.surface.inkTertiary)
                  .fontSize(lindoMetaFp(12, this.theme))
              }
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            if (this.indicator === 'check' && opt.value === this.selected) {
              LindoIcon({
                name: 'Check',
                sizeVp: 15,
                color: this.theme.palette.accent
              })
            }
          }
          .width('100%')
          .constraintSize({
            minHeight: this.dense
              ? 42
              : (this.hasDesc(opt) ? 52 : LindoMetrics.MOBILE_MIN_HIT_TARGET)
          })
          .alignItems(this.hasDesc(opt) ? VerticalAlign.Top : VerticalAlign.Center)
          .padding({ left: 12, right: 12, top: this.dense ? 8 : 10, bottom: this.dense ? 8 : 10 })
          .backgroundColor(opt.value === this.selected ? this.theme.palette.surface.selectedRowBg : Color.Transparent)
          .opacity(opt.enabled === false ? 0.45 : 1.0)
          .enabled(opt.enabled !== false)
          .accessibilityRole(AccessibilityRoleType.RADIO)
          .accessibilityText(opt.label)
          .onClick(() => {
            if (opt.enabled !== false && this.onSelect !== undefined) {
              this.onSelect(opt.value);
            }
          })
        }
        .width('100%')
      }, (opt: LindoRadioOption) => opt.value)
    }
    .width('100%')
  }
}

@Builder
function emptySliderPreviewSlot(_previewValue: number): void {
}

export interface LindoDiscreteStep {
  readonly value: number;
  readonly label: string;
}

/**
 * LD-SLIDER: Ordered discrete step slider (live local preview during drag, global commit on release).
 * Supports optional discrete ticks, flanking `startLabel`/`endLabel`, and live `previewContent(value)` slot.
 */
@Component
export struct LindoDiscreteSlider {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop steps: LindoDiscreteStep[] = [];
  @Prop @Watch('syncCommitted') value: number = 1.0;
  @Prop label: string = '';
  @Prop showLabels: boolean = true;
  @Prop showTicks: boolean = true;
  @Prop startLabel: string = '';
  @Prop endLabel: string = '';
  @Prop hasPreviewContent: boolean = false;
  @Prop isEnabled: boolean = true;
  @Prop testId: string = '';
  @BuilderParam previewContent: (previewValue: number) => void = emptySliderPreviewSlot;
  onPreviewChange?: (value: number) => void = undefined;
  onCommit?: (value: number) => void = undefined;

  @State private displayIndex: number = 0;

  aboutToAppear(): void {
    this.syncCommitted();
  }

  private findClosestIndex(): number {
    if (this.steps.length === 0) {
      return 0;
    }
    let bestIdx: number = 0;
    let bestDiff: number = Math.abs(this.steps[0].value - this.value);
    for (let i: number = 1; i < this.steps.length; i++) {
      const diff: number = Math.abs(this.steps[i].value - this.value);
      if (diff < bestDiff) {
        bestDiff = diff;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  private syncCommitted(): void {
    this.displayIndex = this.findClosestIndex();
  }

  private currentPreviewValue(): number {
    if (this.steps.length === 0) {
      return this.value;
    }
    const safeIdx: number = Math.max(0, Math.min(this.steps.length - 1, this.displayIndex));
    return this.steps[safeIdx].value;
  }

  build() {
    if (this.steps.length > 0) {
      Column({ space: 6 }) {
        if (this.label.length > 0) {
          Text(this.label)
            .fontColor(this.theme.palette.surface.inkSecondary)
            .fontSize(lindoMetaFp(12.5, this.theme))
            .fontWeight(FontWeight.Medium)
        }

        if (this.hasPreviewContent) {
          Column() {
            this.previewContent(this.currentPreviewValue());
          }
          .width('100%')
        }

        Row({ space: 8 }) {
          if (this.startLabel.length > 0) {
            Text(this.startLabel)
              .fontColor(this.theme.palette.surface.inkTertiary)
              .fontSize(lindoMetaFp(12, this.theme))
              .maxLines(1)
          }

          Slider({
            value: this.displayIndex,
            min: 0,
            max: Math.max(1, this.steps.length - 1),
            step: 1,
            style: SliderStyle.OutSet
          })
            .layoutWeight(1)
            .blockColor(this.theme.palette.accent)
            .selectedColor(this.theme.palette.accent)
            .trackColor(this.theme.palette.surface.tonalPill)
            .showSteps(this.showTicks)
            .enabled(this.isEnabled)
            .onChange((raw: number, mode: SliderChangeMode) => {
              const idx: number = Math.max(0, Math.min(this.steps.length - 1, Math.round(raw)));
              this.displayIndex = idx;
              const stepValue: number = this.steps[idx].value;
              if (this.onPreviewChange !== undefined) {
                this.onPreviewChange(stepValue);
              }
              if ((mode === SliderChangeMode.End || mode === SliderChangeMode.Click) && this.onCommit !== undefined) {
                this.onCommit(stepValue);
              }
            })

          if (this.endLabel.length > 0) {
            Text(this.endLabel)
              .fontColor(this.theme.palette.surface.inkTertiary)
              .fontSize(lindoMetaFp(12, this.theme))
              .maxLines(1)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.showLabels) {
          Row() {
            ForEach(this.steps, (step: LindoDiscreteStep, idx: number) => {
              Row() {
                Text(step.label)
                  .fontColor(idx === this.displayIndex ? this.theme.palette.accent : this.theme.palette.surface.inkTertiary)
                  .fontSize(lindoMetaFp(12, this.theme))
                  .fontWeight(idx === this.displayIndex ? FontWeight.Medium : FontWeight.Normal)
              }
              .constraintSize({
                minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
                minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
              })
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .padding({ left: 4, right: 4 })
              .borderRadius(lindoRadiusVp('xs', this.theme))
              .accessibilityRole(AccessibilityRoleType.BUTTON)
              .accessibilityText(step.label)
              .onClick(() => {
                if (!this.isEnabled) {
                  return;
                }
                this.displayIndex = idx;
                if (this.onPreviewChange !== undefined) {
                  this.onPreviewChange(step.value);
                }
                if (this.onCommit !== undefined) {
                  this.onCommit(step.value);
                }
              })
            }, (step: LindoDiscreteStep) => `${step.value}_${step.label}`)
          }
          .width('100%')
          .justifyContent(FlexAlign.SpaceBetween)
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .opacity(this.isEnabled ? 1.0 : 0.45)
      .id(this.testId.length > 0 ? this.testId : undefined)
    }
  }
}

/**
 * LD-SWATCH: Compact 7-color brand theme swatch picker (`48vp` tap target, square in lightweight mode, check contrast).
 */
@Component
export struct LindoThemeSwatchPicker {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop selected: LindoBrandThemeKey = 'OFFICIAL_GOLD';
  @Prop themes: LindoBrandThemeSpec[] = LINDO_BRAND_THEMES;
  @Prop testId: string = '';
  onSelect?: (themeKey: LindoBrandThemeKey) => void = undefined;

  private swatchRadius(): number {
    return this.theme.palette.isLightweight
      ? this.theme.palette.radius.none
      : this.theme.palette.radius.pill;
  }

  private swatchCheckInk(swatchHex: string): string {
    const p = this.theme.palette;
    const darkInk: string = p.isDark ? p.semantic.onDanger : p.surface.inkPrimary;
    const lightInk: string = p.isDark ? p.surface.inkPrimary : p.semantic.onDanger;
    return lindoHexLuminance(swatchHex) > 0.42 ? darkInk : lightInk;
  }

  build() {
    Scroll() {
      Row({ space: 2 }) {
        ForEach(this.themes, (item: LindoBrandThemeSpec) => {
          Row() {
            Row() {
              Row() {
                if (item.key === this.selected) {
                  LindoIcon({
                    name: 'Check',
                    sizeVp: 13,
                    color: this.swatchCheckInk(item.swatch)
                  })
                }
              }
              .width(22)
              .height(22)
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .borderRadius(this.swatchRadius())
              .backgroundColor(item.swatch)
            }
            .width(30)
            .height(30)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .borderRadius(this.swatchRadius())
            .border(
              item.key === this.selected
                ? { width: 1.5, color: this.theme.palette.accent }
                : { width: 0 }
            )
          }
          .width(LindoMetrics.MOBILE_PREFERRED_HIT_TARGET)
          .height(LindoMetrics.MOBILE_PREFERRED_HIT_TARGET)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText(item.label)
          .onClick(() => {
            if (this.onSelect !== undefined) {
              this.onSelect(item.key);
            }
          })
        }, (item: LindoBrandThemeSpec) => item.key)
      }
      .alignItems(VerticalAlign.Center)
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
