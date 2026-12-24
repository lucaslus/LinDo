// Lindo UI HarmonyOS NEXT — L5 Patterns: LindoRankingList (1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import {
  LindoSegmentOption,
  LindoSegmentedControl
} from '../forms/LindoChoiceControls';
import {
  lindoMetaFp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoListRow, LindoSectionHeader } from '../layout/LindoListRow';

export interface LindoRankingItem {
  readonly id: string;
  readonly rank: number;
  readonly title: string;
  readonly stats?: string;
  readonly category?: string;
}

/**
 * LD-RANK-LIST: Editorial flat RankingList (1:1 parity with Android Compose):
 * - Max width `840vp` so title & stats never separate across a 600vp void
 * - Top ranks (`<= highlightTopCount`, default 1) use brand accent (NEVER danger red); others neutral
 * - Optional title header & optional category line (auto-centered single-line when category omitted)
 */
@Component
export struct LindoRankingList {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop items: LindoRankingItem[] = [];
  @Prop title: string = '';
  @Prop iconName: string = '';
  @Prop period: string = '';
  @Prop periodOptions: LindoSegmentOption[] = [];
  @Prop selectedId: string = '';
  @Prop highlightTopCount: number = 1;
  @Prop dense: boolean = false;
  onPeriodChange?: (period: string) => void = undefined;
  onSelectItem?: (item: LindoRankingItem) => void = undefined;

  private hasPeriodBar(): boolean {
    return this.period.length > 0 && this.periodOptions.length > 0 && this.onPeriodChange !== undefined;
  }

  @Builder
  private periodSegmentSlot(): void {
    LindoSegmentedControl({
      options: this.periodOptions,
      selected: this.period,
      onSelect: this.onPeriodChange
    })
  }

  @Builder
  private rankNumberSlot(rank: number): void {
    Text(`${rank}`)
      .width(24)
      .textAlign(TextAlign.Center)
      .fontColor(rank <= this.highlightTopCount ? this.theme.palette.accent : this.theme.palette.surface.inkSecondary)
      .fontSize(lindoReadingFp(14, this.theme))
      .fontWeight(FontWeight.Medium)
  }

  @Builder
  private statsSlot(stats: string): void {
    Text(stats)
      .fontColor(this.theme.palette.surface.inkTertiary)
      .fontSize(lindoMetaFp(12.5, this.theme))
      .maxLines(1)
  }

  build() {
    Column() {
      if (this.title.length > 0 || this.hasPeriodBar()) {
        LindoSectionHeader({
          title: this.title,
          iconName: this.iconName,
          headerSize: 'title',
          hasAction: this.hasPeriodBar(),
          action: () => {
            if (this.hasPeriodBar()) {
              this.periodSegmentSlot();
            }
          }
        })
      }

      ForEach(this.items, (item: LindoRankingItem, idx: number) => {
        LindoListRow({
          title: item.title,
          description: item.category ?? '',
          dense: this.dense,
          selected: this.selectedId === item.id,
          showDivider: idx < this.items.length - 1,
          hasLeading: true,
          hasTrailing: item.stats !== undefined && item.stats.length > 0,
          leading: () => {
            this.rankNumberSlot(item.rank);
          },
          trailing: () => {
            if (item.stats !== undefined && item.stats.length > 0) {
              this.statsSlot(item.stats);
            }
          },
          onAction: this.onSelectItem !== undefined
            ? () => {
              if (this.onSelectItem !== undefined) {
                this.onSelectItem(item);
              }
            }
            : undefined
        })
      }, (item: LindoRankingItem) => item.id)
    }
    .width('100%')
    .constraintSize({ maxWidth: LindoMetrics.DISCOVER_MAX_WIDTH })
  }
}
