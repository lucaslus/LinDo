// Lindo UI HarmonyOS NEXT — L5 Pattern: LindoShortcutGuide (LD-SHORTCUT-GUIDE, 1:1 parity with Android Compose)
import { clampLindoShortcutColumns } from '../foundations/LindoExtensibility';
import { LindoDivider } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoEmptyState } from '../overlays/LindoStatusFeedback';
import { LindoKbd } from '../primitives/LindoFeedbackPrimitives';

export interface LindoShortcutEntry {
  readonly id: string;
  readonly label: string;
  readonly keys: string[];
  readonly description?: string;
}

export interface LindoShortcutGroup {
  readonly id: string;
  readonly title: string;
  readonly items: LindoShortcutEntry[];
}

interface ShortcutGridRow {
  readonly rowKey: string;
  readonly groups: LindoShortcutGroup[];
  readonly fillerKeys: string[];
}

/**
 * LD-SHORTCUT-GUIDE: Responsive multi-column grouped keyboard shortcut reference reusing `LindoKbd`
 * and `LindoDivider` (flat hairline layout — zero stacked bordered cards).
 * Auto-collapses to 1 column on narrow screens (< 520vp).
 */
@Component
export struct LindoShortcutGuide {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop groups: LindoShortcutGroup[] = [];
  @Prop columns: number = 2;
  @Prop title: string = '';
  @Prop emptyLabel: string = '暂无快捷键';
  @Prop testId: string = '';

  @State private measuredWidthVp: number = 0;

  private effectiveColumns(): number {
    const requested: number = clampLindoShortcutColumns(this.columns);
    if (this.measuredWidthVp > 0 && this.measuredWidthVp < 520) {
      return 1;
    }
    if (this.measuredWidthVp > 0 && this.measuredWidthVp < 780 && requested > 2) {
      return 2;
    }
    return requested;
  }

  private gridRows(): ShortcutGridRow[] {
    const cols: number = this.effectiveColumns();
    const rows: ShortcutGridRow[] = [];
    for (let i: number = 0; i < this.groups.length; i += cols) {
      const slice: LindoShortcutGroup[] = this.groups.slice(i, i + cols);
      let idsPart: string = '';
      for (let j: number = 0; j < slice.length; j++) {
        if (j > 0) {
          idsPart += ',';
        }
        idsPart += slice[j].id;
      }
      const fillerKeys: string[] = [];
      const padCount: number = cols - slice.length;
      for (let p: number = 0; p < padCount; p++) {
        fillerKeys.push(`pad_${i}_${p}`);
      }
      rows.push({
        rowKey: `sg_${i}_${cols}_${idsPart}`,
        groups: slice,
        fillerKeys: fillerKeys
      });
    }
    return rows;
  }

  private isInteriorSeparatorKey(keyText: string, idx: number, total: number): boolean {
    if (idx <= 0 || idx >= total - 1) {
      return false;
    }
    return keyText === '或' || keyText === '/' || keyText === '+';
  }

  @Builder
  private groupColumn(group: LindoShortcutGroup): void {
    Column({ space: 0 }) {
      Text(group.title)
        .fontColor(this.theme.palette.activeChipFg)
        .fontSize(lindoMetaFp(12.5, this.theme))
        .fontWeight(FontWeight.Medium)
        .padding({ bottom: 6 })
        .width('100%')

      LindoDivider({ soft: true })

      ForEach(group.items, (entry: LindoShortcutEntry) => {
        Row({ space: 10 }) {
          Column({ space: entry.description !== undefined && entry.description.length > 0 ? 2 : 0 }) {
            Text(entry.label)
              .fontColor(this.theme.palette.surface.inkPrimary)
              .fontSize(lindoReadingFp(13.5, this.theme))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (entry.description !== undefined && entry.description.length > 0) {
              Text(entry.description)
                .fontColor(this.theme.palette.surface.inkTertiary)
                .fontSize(lindoMetaFp(11.5, this.theme))
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Row({ space: 4 }) {
            ForEach(entry.keys, (keyText: string, kIdx: number) => {
              if (this.isInteriorSeparatorKey(keyText, kIdx, entry.keys.length)) {
                Text(keyText)
                  .fontColor(this.theme.palette.surface.inkTertiary)
                  .fontSize(lindoMetaFp(11.5, this.theme))
                  .maxLines(1)
              } else {
                LindoKbd({ text: keyText })
              }
            }, (keyText: string, kIdx: number) => `${entry.id}_${kIdx}_${keyText}`)
          }
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ top: 7, bottom: 7 })
      }, (entry: LindoShortcutEntry) => entry.id)
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column({ space: 14 }) {
      if (this.title.length > 0) {
        Text(this.title)
          .fontColor(this.theme.palette.surface.inkPrimary)
          .fontSize(lindoReadingFp(16, this.theme))
          .fontWeight(FontWeight.Medium)
          .width('100%')
      }

      if (this.groups.length === 0) {
        LindoEmptyState({
          title: this.emptyLabel,
          iconName: 'Sliders',
          compact: true
        })
      } else {
        Column({ space: 18 }) {
          ForEach(this.gridRows(), (row: ShortcutGridRow) => {
            Row({ space: 20 }) {
              ForEach(row.groups, (group: LindoShortcutGroup) => {
                this.groupColumn(group);
              }, (group: LindoShortcutGroup) => group.id)
              ForEach(row.fillerKeys, (_padKey: string) => {
                Column().layoutWeight(1)
              }, (padKey: string) => padKey)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
          }, (row: ShortcutGridRow) => row.rowKey)
        }
        .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const w: number = Number(newArea.width);
      if (Number.isFinite(w) && w > 0 && Math.abs(w - this.measuredWidthVp) > 4) {
        this.measuredWidthVp = w;
      }
    })
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
