// Lindo UI HarmonyOS NEXT — L5 Pattern: LindoActivityRow (LD-ACTIVITY-ROW, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoDivider } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoReadingFp,
  LindoThemeState,
  lindoWithAlpha
} from '../foundations/LindoTheme';

@Builder
function emptyActivitySlot(): void {
}

/**
 * LD-ACTIVITY-ROW: Flat hairline activity list row matching `LindoListRow` editorial visuals
 * (selected left accent rail, unread tint, zero boxed card).
 * Uses strict sibling main body & trailing slot so trailing interactive actions NEVER nest inside a button.
 */
@Component
export struct LindoActivityRow {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop metaText: string = '';
  @Prop title: string = '';
  @Prop excerpt: string = '';
  @Prop unread: boolean = false;
  @Prop selected: boolean = false;
  @Prop showDivider: boolean = true;
  @Prop hasBadgesSlot: boolean = false;
  @Prop hasLeading: boolean = false;
  @Prop hasTrailing: boolean = false;
  @Prop testId: string = '';
  @BuilderParam badgesSlot: () => void = emptyActivitySlot;
  @BuilderParam leading: () => void = emptyActivitySlot;
  @BuilderParam trailing: () => void = emptyActivitySlot;
  onAction?: () => void = undefined;

  private resolveRowBg(): ResourceColor {
    const p = this.theme.palette;
    if (this.selected) {
      return p.surface.selectedRowBg;
    }
    if (this.unread) {
      return lindoWithAlpha(p.accent, p.semantic.unreadRowTintAlpha);
    }
    return Color.Transparent;
  }

  private hasBodyExtras(): boolean {
    return this.metaText.length > 0 || this.excerpt.length > 0 || this.hasBadgesSlot;
  }

  build() {
    Column({ space: 0 }) {
      Stack({ alignContent: Alignment.Start }) {
        if (this.selected) {
          Row()
            .width(2.5)
            .height('70%')
            .borderRadius({ topRight: 2, bottomRight: 2 })
            .backgroundColor(this.theme.palette.accent)
        }

        Row({ space: 8 }) {
          // Strict sibling clickable body (>= 44vp) — NEVER wraps trailing actions
          Row({ space: 12 }) {
            if (this.hasLeading) {
              this.leading();
            }

            Column({ space: this.hasBodyExtras() ? 4 : 0 }) {
              if (this.metaText.length > 0) {
                Text(this.metaText)
                  .fontColor(this.theme.palette.surface.inkTertiary)
                  .fontSize(lindoMetaFp(12, this.theme))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
              }

              if (this.title.length > 0) {
                Text(this.title)
                  .fontColor(this.theme.palette.surface.inkPrimary)
                  .fontSize(lindoReadingFp(15, this.theme))
                  .fontWeight(this.unread ? FontWeight.Medium : FontWeight.Normal)
                  .lineHeight(lindoReadingFp(21, this.theme))
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
              }

              if (this.excerpt.length > 0) {
                Text(this.excerpt)
                  .fontColor(this.theme.palette.surface.inkSecondary)
                  .fontSize(lindoMetaFp(12.5, this.theme))
                  .lineHeight(lindoMetaFp(18, this.theme))
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
              }

              if (this.hasBadgesSlot) {
                Row({ space: 6 }) {
                  this.badgesSlot();
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
              }
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .layoutWeight(1)
          .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
          .alignItems(this.hasBodyExtras() ? VerticalAlign.Top : VerticalAlign.Center)
          .padding({
            left: LindoMetrics.PAGE_HORIZONTAL,
            right: this.hasTrailing ? 4 : LindoMetrics.PAGE_HORIZONTAL,
            top: 10,
            bottom: 10
          })
          .accessibilityRole(this.onAction !== undefined ? AccessibilityRoleType.BUTTON : AccessibilityRoleType.LIST_ITEM)
          .accessibilityText(this.metaText.length > 0 ? `${this.title}，${this.metaText}` : this.title)
          .onClick(() => {
            if (this.onAction !== undefined) {
              this.onAction();
            }
          })

          if (this.hasTrailing) {
            Row() {
              this.trailing();
            }
            .alignItems(VerticalAlign.Center)
            .padding({ right: LindoMetrics.PAGE_HORIZONTAL })
          }
        }
        .width('100%')
        .alignItems(this.hasBodyExtras() ? VerticalAlign.Top : VerticalAlign.Center)
      }
      .width('100%')
      .backgroundColor(this.resolveRowBg())

      if (this.showDivider) {
        LindoDivider({ soft: true })
      }
    }
    .width('100%')
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
