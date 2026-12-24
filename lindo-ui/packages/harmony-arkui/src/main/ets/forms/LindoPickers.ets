// Lindo UI HarmonyOS NEXT — L2 Forms: LindoSelect & LindoDatePicker (1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoDivider, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoButton } from '../primitives/LindoButton';
import { LindoChip } from '../primitives/LindoBadge';

export interface LindoSelectOption {
  readonly value: string;
  readonly label: string;
  readonly description?: string;
}

/**
 * LD-SELECT: Themed selector using `sm(10vp)` trigger + adaptive HarmonyOS `bindSheet` option picker.
 * Options auto-center vertically when `description` is omitted.
 */
@Component
export struct LindoSelect {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop options: LindoSelectOption[] = [];
  @Prop selected: string = '';
  @Prop label: string = '';
  @Prop placeholder: string = '请选择';
  @Prop isEnabled: boolean = true;
  onSelect?: (value: string) => void = undefined;

  @State private sheetOpen: boolean = false;

  private findCurrent(): LindoSelectOption | undefined {
    for (let i: number = 0; i < this.options.length; i++) {
      if (this.options[i].value === this.selected) {
        return this.options[i];
      }
    }
    return undefined;
  }

  private hasDesc(opt: LindoSelectOption): boolean {
    return opt.description !== undefined && opt.description.length > 0;
  }

  @Builder
  private optionSheetBuilder(): void {
    Column() {
      Row() {
        Row()
          .width(32)
          .height(3.5)
          .borderRadius(lindoRadiusVp('pill', this.theme))
          .backgroundColor(this.theme.palette.surface.hairline)
      }
      .width('100%')
      .padding({ top: 10, bottom: 6 })
      .justifyContent(FlexAlign.Center)

      if (this.label.length > 0) {
        Row() {
          Text(this.label)
            .fontColor(this.theme.palette.surface.inkPrimary)
            .fontSize(lindoReadingFp(16, this.theme))
            .fontWeight(FontWeight.Medium)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 4, bottom: 10 })
        LindoDivider({ soft: true })
      }

      Column() {
        ForEach(this.options, (opt: LindoSelectOption, idx: number) => {
          Column() {
            if (idx > 0) {
              LindoDivider({ soft: true })
            }
            Row({ space: 10 }) {
              Column({ space: this.hasDesc(opt) ? 2 : 0 }) {
                Text(opt.label)
                  .fontColor(opt.value === this.selected ? this.theme.palette.accent : this.theme.palette.surface.inkPrimary)
                  .fontSize(lindoReadingFp(14, this.theme))
                  .fontWeight(opt.value === this.selected ? FontWeight.Medium : FontWeight.Normal)
                if (this.hasDesc(opt)) {
                  Text(opt.description ?? '')
                    .fontColor(this.theme.palette.surface.inkTertiary)
                    .fontSize(lindoMetaFp(12, this.theme))
                }
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              if (opt.value === this.selected) {
                LindoIcon({ name: 'Check', sizeVp: 15, color: this.theme.palette.accent })
              }
            }
            .width('100%')
            .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
            .alignItems(this.hasDesc(opt) ? VerticalAlign.Top : VerticalAlign.Center)
            .padding({ left: 16, right: 16, top: 10, bottom: 10 })
            .backgroundColor(opt.value === this.selected ? this.theme.palette.surface.selectedRowBg : Color.Transparent)
            .accessibilityRole(AccessibilityRoleType.OPTION)
            .accessibilityText(opt.label)
            .onClick(() => {
              this.sheetOpen = false;
              if (this.onSelect !== undefined) {
                this.onSelect(opt.value);
              }
            })
          }
          .width('100%')
        }, (opt: LindoSelectOption) => opt.value)
      }
      .width('100%')
      .padding({ bottom: 20 })
    }
    .width('100%')
    .backgroundColor(this.theme.palette.surface.elevatedSurface)
  }

  build() {
    Column({ space: 6 }) {
      if (this.label.length > 0) {
        Text(this.label)
          .fontColor(this.theme.palette.surface.inkSecondary)
          .fontSize(lindoMetaFp(12.5, this.theme))
          .fontWeight(FontWeight.Medium)
      }

      Row({ space: 8 }) {
        Text(this.findCurrent()?.label ?? this.placeholder)
          .fontColor(this.findCurrent() !== undefined ? this.theme.palette.surface.inkPrimary : this.theme.palette.surface.inkTertiary)
          .fontSize(lindoReadingFp(14, this.theme))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        LindoIcon({
          name: this.sheetOpen ? 'ChevronUp' : 'ChevronDown',
          sizeVp: 14,
          color: this.theme.palette.surface.inkTertiary
        })
      }
      .constraintSize({ minWidth: 148, minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
      .alignItems(VerticalAlign.Center)
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
      .borderRadius(lindoRadiusVp('sm', this.theme))
      .backgroundColor(this.theme.palette.surface.subtleSurface)
      .border({
        width: this.sheetOpen ? 1 : LindoMetrics.HAIRLINE,
        color: this.sheetOpen ? this.theme.palette.accent : this.theme.palette.surface.hairline
      })
      .opacity(this.isEnabled ? 1.0 : 0.45)
      .enabled(this.isEnabled)
      .accessibilityRole(AccessibilityRoleType.SELECT)
      .accessibilityText(this.label.length > 0 ? this.label : this.placeholder)
      .onClick(() => {
        if (this.isEnabled) {
          this.sheetOpen = true;
        }
      })
      .bindSheet($$this.sheetOpen, this.optionSheetBuilder(), {
        detents: [SheetSize.FIT_CONTENT, SheetSize.MEDIUM],
        dragBar: false,
        showClose: false,
        backgroundColor: this.theme.palette.surface.elevatedSurface
      })
    }
    .alignItems(HorizontalAlign.Start)
  }
}

export interface LindoDatePreset {
  readonly label: string;
  readonly isoDate: string;
}

function parseIsoDateOrToday(iso: string): Date {
  const parts: string[] = iso.trim().split('-');
  if (parts.length === 3) {
    const y: number = Number(parts[0]);
    const m: number = Number(parts[1]);
    const d: number = Number(parts[2]);
    if (Number.isInteger(y) && Number.isInteger(m) && Number.isInteger(d) && y >= 1970 && m >= 1 && m <= 12 && d >= 1 && d <= 31) {
      return new Date(y, m - 1, d);
    }
  }
  return new Date();
}

function formatDateIso(date: Date): string {
  const y: string = `${date.getFullYear()}`;
  const m: string = `${date.getMonth() + 1}`.padStart(2, '0');
  const d: string = `${date.getDate()}`.padStart(2, '0');
  return `${y}-${m}-${d}`;
}

/**
 * LD-DATE: Fluid themed DatePicker with ISO trigger button + `<= 6` quick preset chips + themed native HarmonyOS DatePicker sheet.
 */
@Component
export struct LindoDatePicker {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop valueIso: string = '';
  @Prop label: string = '';
  @Prop presets: LindoDatePreset[] = [];
  @Prop errorText: string = '';
  @Prop isEnabled: boolean = true;
  onChangeIso?: (nextIso: string) => void = undefined;
  onOpenPicker?: () => void = undefined;

  @State private sheetOpen: boolean = false;
  @State private draftDate: Date = new Date();

  private hasError(): boolean {
    return this.errorText.length > 0;
  }

  private visiblePresets(): LindoDatePreset[] {
    return this.presets.slice(0, 6);
  }

  @Builder
  private pickerSheetBuilder(): void {
    Column({ space: 12 }) {
      Row() {
        Row()
          .width(32)
          .height(3.5)
          .borderRadius(lindoRadiusVp('pill', this.theme))
          .backgroundColor(this.theme.palette.surface.hairline)
      }
      .width('100%')
      .padding({ top: 10 })
      .justifyContent(FlexAlign.Center)

      Row() {
        Text(this.label.length > 0 ? this.label : '选择日期')
          .fontColor(this.theme.palette.surface.inkPrimary)
          .fontSize(lindoReadingFp(16, this.theme))
          .fontWeight(FontWeight.Medium)
      }
      .width('100%')
      .padding({ left: 16, right: 16 })

      DatePicker({
        start: new Date('2020-01-01'),
        end: new Date('2035-12-31'),
        selected: this.draftDate
      })
        .width('100%')
        .disappearTextStyle({ color: this.theme.palette.surface.inkTertiary, font: { size: 13 } })
        .textStyle({ color: this.theme.palette.surface.inkSecondary, font: { size: 15 } })
        .selectedTextStyle({ color: this.theme.palette.accent, font: { size: 17, weight: FontWeight.Medium } })
        .onDateChange((next: Date) => {
          this.draftDate = next;
        })

      LindoDivider({ soft: true })

      Row({ space: 8 }) {
        LindoButton({
          text: '取消',
          variant: 'tonal',
          onAction: () => {
            this.sheetOpen = false;
          }
        })
        LindoButton({
          text: '确认日期',
          variant: 'primary',
          onAction: () => {
            this.sheetOpen = false;
            if (this.onChangeIso !== undefined) {
              this.onChangeIso(formatDateIso(this.draftDate));
            }
          }
        })
      }
      .width('100%')
      .justifyContent(FlexAlign.End)
      .padding({ left: 16, right: 16, bottom: 16 })
    }
    .width('100%')
    .backgroundColor(this.theme.palette.surface.elevatedSurface)
  }

  build() {
    Column({ space: 8 }) {
      if (this.label.length > 0) {
        Text(this.label)
          .fontColor(this.theme.palette.surface.inkSecondary)
          .fontSize(lindoMetaFp(12.5, this.theme))
          .fontWeight(FontWeight.Medium)
      }

      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
        Row({ space: 8 }) {
          LindoIcon({
            name: 'Calendar',
            sizeVp: 15,
            color: this.theme.palette.surface.inkSecondary
          })
          Text(this.valueIso.trim().length > 0 ? this.valueIso : '选择日期')
            .fontColor(this.valueIso.trim().length > 0 ? this.theme.palette.surface.inkPrimary : this.theme.palette.surface.inkTertiary)
            .fontSize(lindoReadingFp(14, this.theme))
        }
        .constraintSize({ minWidth: 148, minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
        .alignItems(VerticalAlign.Center)
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .margin({ right: 8, bottom: 8 })
        .borderRadius(lindoRadiusVp('sm', this.theme))
        .backgroundColor(this.theme.palette.surface.subtleSurface)
        .border({
          width: LindoMetrics.HAIRLINE,
          color: this.hasError() ? this.theme.palette.semantic.dangerBorder : this.theme.palette.surface.hairline
        })
        .opacity(this.isEnabled ? 1.0 : 0.45)
        .enabled(this.isEnabled)
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityText(this.label.length > 0 ? this.label : '选择日期')
        .onClick(() => {
          if (!this.isEnabled) {
            return;
          }
          if (this.onOpenPicker !== undefined) {
            this.onOpenPicker();
          } else {
            this.draftDate = parseIsoDateOrToday(this.valueIso);
            this.sheetOpen = true;
          }
        })
        .bindSheet($$this.sheetOpen, this.pickerSheetBuilder(), {
          detents: [SheetSize.FIT_CONTENT],
          dragBar: false,
          showClose: false,
          backgroundColor: this.theme.palette.surface.elevatedSurface
        })

        ForEach(this.visiblePresets(), (p: LindoDatePreset) => {
          Row() {
            LindoChip({
              label: p.label,
              selected: p.isoDate === this.valueIso,
              isEnabled: this.isEnabled,
              onAction: () => {
                if (this.onChangeIso !== undefined) {
                  this.onChangeIso(p.isoDate);
                }
              }
            })
          }
          .margin({ right: 8, bottom: 8 })
        }, (p: LindoDatePreset) => `${p.label}_${p.isoDate}`)
      }
      .width('100%')

      if (this.hasError()) {
        Text(this.errorText)
          .fontColor(this.theme.palette.semantic.danger)
          .fontSize(lindoMetaFp(12, this.theme))
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
