// Lindo UI HarmonyOS NEXT — L5 Pattern: LindoPollCard (LD-POLL-CARD, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import {
  canSubmitLindoPoll,
  computeLindoPollPercent
} from '../foundations/LindoExtensibility';
import { LindoDivider, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState,
  lindoWithAlpha
} from '../foundations/LindoTheme';
import { LindoBadge } from '../primitives/LindoBadge';
import { LindoButton } from '../primitives/LindoButton';
import { LindoProgressBar } from '../primitives/LindoProgressBar';

export interface LindoPollOption {
  readonly id: string;
  readonly label: string;
  readonly votes?: number;
  readonly percent?: number;
}

/**
 * LD-POLL-CARD: Calm single-border community poll card (`subtleSurface` container, `cardSurface` rows),
 * hollow `18vp` radio ring + `8.5vp` solid `accent` inner dot for single-choice, in-row translucent
 * result wash + slim bottom `LindoProgressBar` accent strip, and inline top-right results toggle.
 */
@Component
export struct LindoPollCard {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop title: string = '投票';
  @Prop options: LindoPollOption[] = [];
  @Prop multiple: boolean = false;
  @Prop minSelections: number = 1;
  /** Maximum selections when `multiple = true`; <= 0 defaults to `options.length`. */
  @Prop maxSelections: number = 0;
  @Prop selectedIds: string[] = [];
  @Prop totalVotes: number = 0;
  @Prop hasVoted: boolean = false;
  @Prop showResults: boolean = false;
  @Prop closed: boolean = false;
  @Prop submitting: boolean = false;
  @Prop errorText: string = '';
  @Prop testId: string = '';
  onToggleOption?: (optionId: string) => void = undefined;
  onSubmitVote?: () => void = undefined;
  onRevokeVote?: () => void = undefined;
  onToggleResults?: () => void = undefined;

  private resolvedMaxSelections(): number {
    if (!this.multiple) {
      return 1;
    }
    const maxAllowed: number = Math.max(1, this.options.length);
    if (this.maxSelections > 0) {
      return Math.max(this.resolvedMinSelections(), Math.min(maxAllowed, this.maxSelections));
    }
    return maxAllowed;
  }

  private resolvedMinSelections(): number {
    return this.multiple ? Math.max(1, Math.floor(this.minSelections)) : 1;
  }

  private shouldDisplayResults(): boolean {
    return this.showResults || this.hasVoted || this.closed;
  }

  private isSelected(id: string): boolean {
    return this.selectedIds.indexOf(id) >= 0;
  }

  private effectiveTotalVotes(): number {
    if (this.totalVotes > 0) {
      return this.totalVotes;
    }
    let sum: number = 0;
    for (let i: number = 0; i < this.options.length; i++) {
      sum += Math.max(0, this.options[i].votes ?? 0);
    }
    return sum;
  }

  private canSubmit(): boolean {
    return canSubmitLindoPoll(
      this.selectedIds.length,
      this.resolvedMinSelections(),
      this.resolvedMaxSelections(),
      this.closed,
      this.submitting
    );
  }

  private ruleSubtitle(): string {
    if (!this.multiple) {
      return '单选';
    }
    const minS: number = this.resolvedMinSelections();
    const maxS: number = this.resolvedMaxSelections();
    return minS === maxS ? `多选（需选 ${minS} 项）` : `多选（可选 ${minS}–${maxS} 项）`;
  }

  private optionPercent(opt: LindoPollOption): number {
    return computeLindoPollPercent(opt.votes ?? 0, this.effectiveTotalVotes(), opt.percent);
  }

  @Builder
  private optionWashBackground(opt: LindoPollOption): void {
    Row() {
      if (this.shouldDisplayResults() && this.optionPercent(opt) > 0) {
        Row()
          .width(`${this.optionPercent(opt)}%`)
          .height('100%')
          .backgroundColor(
            this.isSelected(opt.id)
              ? lindoWithAlpha(this.theme.palette.accent, 0.16)
              : lindoWithAlpha(this.theme.palette.surface.inkTertiary, 0.12)
          )
      }
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Start)
    .hitTestBehavior(HitTestMode.None)
  }

  build() {
    Column({ space: 10 }) {
      // Header with inline top-right results toggle
      Row({ space: 8 }) {
        LindoIcon({ name: 'BarChartPoll', sizeVp: 16, color: this.theme.palette.accent })
        Column({ space: 2 }) {
          Text(this.title.length > 0 ? this.title : '投票')
            .fontColor(this.theme.palette.surface.inkPrimary)
            .fontSize(lindoReadingFp(15, this.theme))
            .fontWeight(FontWeight.Medium)
          Text(`${this.ruleSubtitle()} · ${this.effectiveTotalVotes()} 票`)
            .fontColor(this.theme.palette.surface.inkTertiary)
            .fontSize(lindoMetaFp(12, this.theme))
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (!this.closed && !this.hasVoted && this.onToggleResults !== undefined) {
          Row() {
            Text(this.showResults ? '返回投票' : '查看结果')
              .fontColor(this.theme.palette.activeChipFg)
              .fontSize(lindoMetaFp(12, this.theme))
              .fontWeight(FontWeight.Medium)
              .maxLines(1)
          }
          .constraintSize({
            minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
            minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
          })
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .padding({ left: 8, right: 8 })
          .borderRadius(this.theme.palette.isLightweight ? 0 : lindoRadiusVp('pill', this.theme))
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText(this.showResults ? '返回投票' : '查看结果')
          .onClick(() => {
            if (this.onToggleResults !== undefined) {
              this.onToggleResults();
            }
          })
        } else if (this.closed) {
          LindoBadge({ kind: 'semantic', tone: 'neutral', text: '已结束' })
        } else if (this.hasVoted) {
          LindoBadge({ kind: 'semantic', tone: 'success', text: '已投票', iconName: 'Check' })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      LindoDivider({ soft: true })

      // Options with intrinsic-height in-row translucent wash & slim bottom LindoProgressBar strip
      Column({ space: 8 }) {
        ForEach(this.options, (opt: LindoPollOption) => {
          Column({ space: 0 }) {
            Row({ space: 10 }) {
              // Single-choice: 18vp hollow ring + 8.5vp solid accent inner dot; Multi-choice: checkbox
              Row() {
                if (this.isSelected(opt.id)) {
                  if (this.multiple) {
                    LindoIcon({ name: 'Check', sizeVp: 11, color: this.theme.palette.publishFg })
                  } else {
                    Row()
                      .width(8.5)
                      .height(8.5)
                      .borderRadius(lindoRadiusVp('pill', this.theme))
                      .backgroundColor(this.theme.palette.accent)
                  }
                }
              }
              .width(18)
              .height(18)
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .borderRadius(
                this.multiple
                  ? lindoRadiusVp('xs', this.theme)
                  : lindoRadiusVp('pill', this.theme)
              )
              .backgroundColor(
                this.multiple && this.isSelected(opt.id)
                  ? this.theme.palette.accent
                  : Color.Transparent
              )
              .border({
                width: 1.5,
                color: this.isSelected(opt.id)
                  ? this.theme.palette.accent
                  : this.theme.palette.surface.inkTertiary
              })

              Text(opt.label)
                .fontColor(this.theme.palette.surface.inkPrimary)
                .fontSize(lindoReadingFp(14, this.theme))
                .fontWeight(this.isSelected(opt.id) ? FontWeight.Medium : FontWeight.Normal)
                .layoutWeight(1)

              if (this.shouldDisplayResults()) {
                Text(`${this.optionPercent(opt)}%`)
                  .fontColor(
                    this.isSelected(opt.id)
                      ? this.theme.palette.accent
                      : this.theme.palette.surface.inkSecondary
                  )
                  .fontSize(lindoMetaFp(12, this.theme))
                  .fontWeight(FontWeight.Medium)
              }
            }
            .width('100%')
            .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
            .alignItems(VerticalAlign.Center)
            .padding({ left: 10, right: 10, top: 8, bottom: this.shouldDisplayResults() ? 6 : 8 })

            if (this.shouldDisplayResults()) {
              LindoProgressBar({
                progress: this.optionPercent(opt) / 100,
                barHeight: 2.5,
                tone: this.isSelected(opt.id) ? 'accent' : 'neutral'
              })
            }
          }
          .width('100%')
          .clip(true)
          .borderRadius(lindoRadiusVp('sm', this.theme))
          .backgroundColor(this.theme.palette.surface.cardSurface)
          .background(this.optionWashBackground(opt), { align: Alignment.Start })
          .border({
            width: LindoMetrics.HAIRLINE,
            color: this.isSelected(opt.id)
              ? lindoWithAlpha(this.theme.palette.accent, 0.45)
              : this.theme.palette.surface.hairlineSoft
          })
          .opacity(this.closed || this.submitting ? 0.72 : 1.0)
          .enabled(!this.closed && !this.submitting)
          .accessibilityRole(this.multiple ? AccessibilityRoleType.CHECKBOX : AccessibilityRoleType.RADIO)
          .accessibilityText(
            this.shouldDisplayResults()
              ? `${opt.label}，${this.optionPercent(opt)}%`
              : opt.label
          )
          .onClick(() => {
            if (!this.closed && !this.submitting && this.onToggleOption !== undefined) {
              this.onToggleOption(opt.id);
            }
          })
        }, (opt: LindoPollOption) => opt.id)
      }
      .width('100%')

      if (this.errorText.length > 0) {
        Text(this.errorText)
          .fontColor(this.theme.palette.semantic.danger)
          .fontSize(lindoMetaFp(12, this.theme))
      }

      // Footer Vote / Revoke Actions
      if (!this.closed && (this.onSubmitVote !== undefined || (this.hasVoted && this.onRevokeVote !== undefined))) {
        Row({ space: 8 }) {
          if (this.onSubmitVote !== undefined) {
            LindoButton({
              text: this.hasVoted ? '更新投票' : '提交投票',
              variant: 'primary',
              buttonSize: 'sm',
              loading: this.submitting,
              isEnabled: this.canSubmit(),
              onAction: this.onSubmitVote
            })
          }
          if (this.hasVoted && this.onRevokeVote !== undefined) {
            LindoButton({
              text: '撤销投票',
              variant: 'tonal',
              buttonSize: 'sm',
              isEnabled: !this.submitting,
              onAction: this.onRevokeVote
            })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
    }
    .width('100%')
    .padding(14)
    .borderRadius(lindoRadiusVp('md', this.theme))
    .backgroundColor(this.theme.palette.surface.subtleSurface)
    .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
