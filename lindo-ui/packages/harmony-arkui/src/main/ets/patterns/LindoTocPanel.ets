// Lindo UI HarmonyOS NEXT — L5 Pattern: LindoTocPanel (LD-TOC-PANEL, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { clampLindoTocLevel } from '../foundations/LindoExtensibility';
import { LindoDivider } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoEmptyState } from '../overlays/LindoStatusFeedback';
import { LindoIconButton } from '../primitives/LindoButton';

export interface LindoTocHeading {
  readonly id: string;
  readonly text: string;
  readonly level: number;
  readonly floorNumber?: number;
}

/**
 * LD-TOC-PANEL: Hierarchical H1–H4 table of contents panel with active accent rail,
 * `>= 44vp` jump rows, and compact `LindoEmptyState` fallback.
 */
@Component
export struct LindoTocPanel {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop headings: LindoTocHeading[] = [];
  @Prop activeId: string = '';
  @Prop title: string = '目录大纲';
  @Prop emptyTitle: string = '当前帖子暂无标题目录';
  @Prop testId: string = '';
  onSelect?: (heading: LindoTocHeading) => void = undefined;
  onClose?: () => void = undefined;

  private indentVp(level: number): number {
    return (clampLindoTocLevel(level) - 1) * 12;
  }

  build() {
    Column({ space: 0 }) {
      Row({ space: 8 }) {
        Text(this.title)
          .fontColor(this.theme.palette.surface.inkPrimary)
          .fontSize(lindoReadingFp(15.5, this.theme))
          .fontWeight(FontWeight.Medium)
          .layoutWeight(1)
        if (this.onClose !== undefined) {
          LindoIconButton({
            iconName: 'Close',
            label: '关闭目录',
            buttonSize: 'sm',
            onAction: this.onClose
          })
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .alignItems(VerticalAlign.Center)
      .padding({ left: 14, right: 6, top: 4, bottom: 4 })

      LindoDivider({ soft: true })

      if (this.headings.length === 0) {
        LindoEmptyState({
          title: this.emptyTitle,
          iconName: 'ListBullet',
          compact: true
        })
      } else {
        Scroll() {
          Column({ space: 2 }) {
            ForEach(this.headings, (item: LindoTocHeading) => {
              Stack({ alignContent: Alignment.Start }) {
                if (item.id === this.activeId) {
                  Row()
                    .width(2.5)
                    .height('68%')
                    .borderRadius({ topRight: 2, bottomRight: 2 })
                    .backgroundColor(this.theme.palette.accent)
                }

                Row({ space: 8 }) {
                  Text(item.text)
                    .fontColor(
                      item.id === this.activeId
                        ? this.theme.palette.accent
                        : this.theme.palette.surface.inkPrimary
                    )
                    .fontSize(
                      clampLindoTocLevel(item.level) <= 2
                        ? lindoReadingFp(14, this.theme)
                        : lindoMetaFp(12.5, this.theme)
                    )
                    .fontWeight(
                      item.id === this.activeId || clampLindoTocLevel(item.level) <= 2
                        ? FontWeight.Medium
                        : FontWeight.Normal
                    )
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)

                  if (item.floorNumber !== undefined && item.floorNumber > 0) {
                    Text(`#${item.floorNumber}`)
                      .fontColor(this.theme.palette.surface.inkTertiary)
                      .fontSize(lindoMetaFp(11.5, this.theme))
                      .maxLines(1)
                  }
                }
                .width('100%')
                .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
                .alignItems(VerticalAlign.Center)
                .padding({
                  left: 14 + this.indentVp(item.level),
                  right: 14,
                  top: 8,
                  bottom: 8
                })
              }
              .width('100%')
              .backgroundColor(
                item.id === this.activeId
                  ? this.theme.palette.surface.selectedRowBg
                  : Color.Transparent
              )
              .accessibilityRole(AccessibilityRoleType.BUTTON)
              .accessibilityText(item.id === this.activeId ? `${item.text}，当前章节` : item.text)
              .onClick(() => {
                if (this.onSelect !== undefined) {
                  this.onSelect(item);
                }
              })
            }, (item: LindoTocHeading) => item.id)
          }
          .width('100%')
          .padding({ top: 4, bottom: 8 })
        }
        .width('100%')
        .constraintSize({ maxHeight: 360 })
        .scrollBar(BarState.Auto)
      }
    }
    .width('100%')
    .clip(true)
    .borderRadius(lindoRadiusVp('sm', this.theme))
    .backgroundColor(this.theme.palette.surface.elevatedSurface)
    .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
