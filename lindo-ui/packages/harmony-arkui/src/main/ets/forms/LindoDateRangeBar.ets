// Lindo UI HarmonyOS NEXT — L2 Form: LindoDateRangeBar (LD-DATE-RANGE-BAR, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import {
  canApplyLindoDateRange,
  isLindoDateRangeInverted
} from '../foundations/LindoExtensibility';
import {
  lindoMetaFp,
  lindoRadiusVp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoChip } from '../primitives/LindoBadge';
import { LindoButton } from '../primitives/LindoButton';
import { LindoDatePicker } from './LindoPickers';

export interface LindoDateRangePreset {
  readonly id: string;
  readonly label: string;
  readonly afterIso: string;
  readonly beforeIso: string;
}

/**
 * LD-DATE-RANGE-BAR: 429-safe date-range filter bar with local draft state, `±1d` steppers
 * (via `LindoDatePicker` range mode), quick presets, automatic inverted-range validation,
 * and explicit Apply CTA (`onApply` NEVER fires while editing drafts or stepping days).
 */
@Component
export struct LindoDateRangeBar {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop @Watch('syncDraftFromProps') afterIso: string = '';
  @Prop @Watch('syncDraftFromProps') beforeIso: string = '';
  @Prop presets: LindoDateRangePreset[] = [];
  @Prop applyOnPreset: boolean = false;
  @Prop showDayStepper: boolean = true;
  @Prop applyLabel: string = '应用';
  @Prop resetLabel: string = '重置';
  @Prop errorText: string = '';
  @Prop isEnabled: boolean = true;
  @Prop testId: string = '';
  onApply?: (afterIso: string, beforeIso: string) => void = undefined;
  onReset?: () => void = undefined;

  @State private draftAfter: string = '';
  @State private draftBefore: string = '';

  aboutToAppear(): void {
    this.syncDraftFromProps();
  }

  private syncDraftFromProps(): void {
    this.draftAfter = this.afterIso;
    this.draftBefore = this.beforeIso;
  }

  private resolvedErrorText(): string {
    if (this.errorText.trim().length > 0) {
      return this.errorText.trim();
    }
    if (isLindoDateRangeInverted(this.draftAfter, this.draftBefore)) {
      return '开始日期不能晚于结束日期';
    }
    return '';
  }

  private isApplyAllowed(): boolean {
    return canApplyLindoDateRange(
      this.draftAfter,
      this.draftBefore,
      this.errorText,
      this.isEnabled
    );
  }

  private handleApply(): void {
    if (!this.isApplyAllowed()) {
      return;
    }
    if (this.onApply !== undefined) {
      this.onApply(this.draftAfter.trim(), this.draftBefore.trim());
    }
  }

  private handlePresetClick(preset: LindoDateRangePreset): void {
    if (!this.isEnabled) {
      return;
    }
    this.draftAfter = preset.afterIso;
    this.draftBefore = preset.beforeIso;
    if (
      this.applyOnPreset &&
      canApplyLindoDateRange(preset.afterIso, preset.beforeIso, this.errorText, this.isEnabled) &&
      this.onApply !== undefined
    ) {
      this.onApply(preset.afterIso.trim(), preset.beforeIso.trim());
    }
  }

  build() {
    Column({ space: 8 }) {
      LindoDatePicker({
        mode: 'range',
        valueIso: this.draftAfter,
        endValueIso: this.draftBefore,
        showDayStepper: this.showDayStepper,
        isEnabled: this.isEnabled,
        onRangeChange: (startIso: string, endIso: string) => {
          this.draftAfter = startIso;
          this.draftBefore = endIso;
        }
      })

      if (this.presets.length > 0) {
        Scroll() {
          Row({ space: 6 }) {
            ForEach(this.presets, (preset: LindoDateRangePreset) => {
              LindoChip({
                label: preset.label,
                selected: this.draftAfter === preset.afterIso && this.draftBefore === preset.beforeIso,
                isEnabled: this.isEnabled,
                onAction: () => {
                  this.handlePresetClick(preset);
                }
              })
            }, (preset: LindoDateRangePreset) => preset.id)
          }
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
      }

      Row({ space: 8 }) {
        if (this.resolvedErrorText().length > 0) {
          Text(this.resolvedErrorText())
            .fontColor(this.theme.palette.semantic.danger)
            .fontSize(lindoMetaFp(12, this.theme))
            .layoutWeight(1)
        } else {
          Row().layoutWeight(1)
        }

        if (this.onReset !== undefined) {
          LindoButton({
            text: this.resetLabel,
            variant: 'ghost',
            buttonSize: 'sm',
            isEnabled: this.isEnabled,
            onAction: () => {
              this.syncDraftFromProps();
              if (this.onReset !== undefined) {
                this.onReset();
              }
            }
          })
        }

        LindoButton({
          text: this.applyLabel,
          variant: 'primary',
          buttonSize: 'sm',
          isEnabled: this.isApplyAllowed(),
          onAction: () => {
            this.handleApply();
          }
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(12)
    .borderRadius(lindoRadiusVp('sm', this.theme))
    .backgroundColor(this.theme.palette.surface.subtleSurface)
    .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
