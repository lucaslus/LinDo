// Lindo UI HarmonyOS NEXT — L3 Layout: LindoDataTable (LD-DATA-TABLE, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoDivider } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState,
  lindoWithAlpha
} from '../foundations/LindoTheme';
import { LindoEmptyState } from '../overlays/LindoStatusFeedback';

export type LindoTableAlign = 'start' | 'center' | 'end';

export interface LindoTableColumn {
  readonly key: string;
  readonly header: string;
  readonly align?: LindoTableAlign;
  readonly minWidth?: number;
}

export interface LindoTableRow {
  readonly id: string;
  readonly cells: string[];
}

/**
 * LD-DATA-TABLE: Horizontally scrollable data table with guaranteed column widths (preventing narrow-screen
 * cell collapse), `0.5vp` hairline grid lines, `subtleSurface` header row, and compact empty state.
 */
@Component
export struct LindoDataTable {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop columns: LindoTableColumn[] = [];
  @Prop rows: LindoTableRow[] = [];
  @Prop caption: string = '';
  @Prop dense: boolean = false;
  @Prop striped: boolean = false;
  @Prop emptyLabel: string = '暂无数据';
  @Prop testId: string = '';

  private colWidthVp(col: LindoTableColumn): number {
    if (col.minWidth !== undefined && col.minWidth > 0) {
      return Math.max(56, col.minWidth);
    }
    return 88;
  }

  private resolveTextAlign(align?: LindoTableAlign): TextAlign {
    if (align === 'center') {
      return TextAlign.Center;
    }
    if (align === 'end') {
      return TextAlign.End;
    }
    return TextAlign.Start;
  }

  private cellValue(row: LindoTableRow, colIdx: number): string {
    if (colIdx < 0 || colIdx >= row.cells.length) {
      return '';
    }
    return row.cells[colIdx];
  }

  private verticalPad(): number {
    return this.dense ? 7 : 10;
  }

  build() {
    Column({ space: 6 }) {
      if (this.caption.length > 0) {
        Text(this.caption)
          .fontColor(this.theme.palette.surface.inkSecondary)
          .fontSize(lindoMetaFp(12, this.theme))
          .fontWeight(FontWeight.Medium)
      }

      if (this.columns.length === 0 || this.rows.length === 0) {
        Column() {
          LindoEmptyState({
            title: this.emptyLabel,
            iconName: 'Table',
            compact: true
          })
        }
        .width('100%')
        .borderRadius(lindoRadiusVp('sm', this.theme))
        .backgroundColor(this.theme.palette.surface.cardSurface)
        .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
      } else {
        Scroll() {
          Column() {
            // Header row
            Row() {
              ForEach(this.columns, (col: LindoTableColumn, cIdx: number) => {
                Row() {
                  Text(col.header)
                    .width('100%')
                    .textAlign(this.resolveTextAlign(col.align))
                    .fontColor(this.theme.palette.surface.inkPrimary)
                    .fontSize(lindoMetaFp(12.5, this.theme))
                    .fontWeight(FontWeight.Medium)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .width(this.colWidthVp(col))
                .padding({ left: 10, right: 10, top: this.verticalPad(), bottom: this.verticalPad() })
                .border({
                  width: { left: cIdx > 0 ? LindoMetrics.HAIRLINE : 0 },
                  color: this.theme.palette.surface.hairlineSoft
                })
              }, (col: LindoTableColumn) => col.key)
            }
            .backgroundColor(this.theme.palette.surface.subtleSurface)

            LindoDivider({ soft: false })

            // Body rows
            ForEach(this.rows, (row: LindoTableRow, rIdx: number) => {
              Column() {
                if (rIdx > 0) {
                  LindoDivider({ soft: true })
                }
                Row() {
                  ForEach(this.columns, (col: LindoTableColumn, cIdx: number) => {
                    Row() {
                      Text(this.cellValue(row, cIdx))
                        .width('100%')
                        .textAlign(this.resolveTextAlign(col.align))
                        .fontColor(this.theme.palette.surface.inkBody)
                        .fontSize(lindoReadingFp(13, this.theme))
                    }
                    .width(this.colWidthVp(col))
                    .padding({ left: 10, right: 10, top: this.verticalPad(), bottom: this.verticalPad() })
                    .border({
                      width: { left: cIdx > 0 ? LindoMetrics.HAIRLINE : 0 },
                      color: this.theme.palette.surface.hairlineSoft
                    })
                  }, (col: LindoTableColumn) => col.key)
                }
                .backgroundColor(
                  this.striped && rIdx % 2 === 1
                    ? lindoWithAlpha(this.theme.palette.surface.subtleSurface, 0.55)
                    : Color.Transparent
                )
              }
            }, (row: LindoTableRow) => row.id)
          }
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Auto)
        .clip(true)
        .borderRadius(lindoRadiusVp('sm', this.theme))
        .backgroundColor(this.theme.palette.surface.cardSurface)
        .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
