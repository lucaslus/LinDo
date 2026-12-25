// Lindo UI HarmonyOS NEXT — L2 Form: LindoEmojiPicker (LD-EMOJI-PICKER, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoDivider, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoEmptyState } from '../overlays/LindoStatusFeedback';
import { LindoSearchInput } from './LindoInput';

@Builder
function emptyEmojiContentSlot(_item: LindoEmojiItem): void {
}

export interface LindoEmojiItem {
  readonly id: string;
  readonly code: string;
  readonly label?: string;
  readonly unicode?: string;
  readonly imageUrl?: string;
  readonly keywords?: string[];
}

export interface LindoEmojiGroup {
  readonly id: string;
  readonly label: string;
  readonly icon?: string;
  readonly items: LindoEmojiItem[];
}

interface EmojiGridRow {
  readonly rowKey: string;
  readonly items: LindoEmojiItem[];
  readonly fillerKeys: string[];
}

/**
 * LD-EMOJI-PICKER: Debounced searchable emoji picker with group icon tabs,
 * adaptive grid (`>= 44×44vp` cells), optional custom `emojiContent` renderer & compact empty state.
 */
@Component
export struct LindoEmojiPicker {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop groups: LindoEmojiGroup[] = [];
  @Prop recentItems: LindoEmojiItem[] = [];
  @Prop searchPlaceholder: string = '搜索表情…';
  @Prop showSearch: boolean = true;
  @Prop searchDebounceMs: number = 120;
  @Prop columns: number = 7;
  @Prop emptyLabel: string = '未找到匹配的表情';
  @Prop hasEmojiContent: boolean = false;
  @Prop testId: string = '';
  @BuilderParam emojiContent: (item: LindoEmojiItem) => void = emptyEmojiContentSlot;
  onSelect?: (item: LindoEmojiItem) => void = undefined;

  @State private queryText: string = '';
  @State private debouncedQuery: string = '';
  @State private activeGroupId: string = '';
  private debounceTimerId: number = -1;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.ensureValidGroup();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    if (this.debounceTimerId >= 0) {
      clearTimeout(this.debounceTimerId);
      this.debounceTimerId = -1;
    }
  }

  private allGroups(): LindoEmojiGroup[] {
    const out: LindoEmojiGroup[] = [];
    if (this.recentItems.length > 0) {
      out.push({
        id: '__recent__',
        label: '最近使用',
        icon: 'HistoryClock',
        items: this.recentItems
      });
    }
    for (let i: number = 0; i < this.groups.length; i++) {
      out.push(this.groups[i]);
    }
    return out;
  }

  private ensureValidGroup(): void {
    const list: LindoEmojiGroup[] = this.allGroups();
    if (list.length === 0) {
      this.activeGroupId = '';
      return;
    }
    for (let i: number = 0; i < list.length; i++) {
      if (list[i].id === this.activeGroupId) {
        return;
      }
    }
    this.activeGroupId = list[0].id;
  }

  private resolvedGroupId(): string {
    const list: LindoEmojiGroup[] = this.allGroups();
    if (list.length === 0) {
      return '';
    }
    for (let i: number = 0; i < list.length; i++) {
      if (list[i].id === this.activeGroupId) {
        return this.activeGroupId;
      }
    }
    return list[0].id;
  }

  private onSearchInputChanged(next: string): void {
    this.queryText = next;
    if (this.debounceTimerId >= 0) {
      clearTimeout(this.debounceTimerId);
      this.debounceTimerId = -1;
    }
    const delay: number = Math.max(0, this.searchDebounceMs);
    if (delay === 0) {
      this.debouncedQuery = next.trim().toLowerCase();
      return;
    }
    const captured: string = next;
    this.debounceTimerId = setTimeout(() => {
      this.debounceTimerId = -1;
      if (!this.disposed) {
        this.debouncedQuery = captured.trim().toLowerCase();
      }
    }, delay);
  }

  private matchesQuery(item: LindoEmojiItem, q: string): boolean {
    if (item.code.toLowerCase().indexOf(q) >= 0) {
      return true;
    }
    if (item.label !== undefined && item.label.toLowerCase().indexOf(q) >= 0) {
      return true;
    }
    if (item.keywords !== undefined) {
      for (let i: number = 0; i < item.keywords.length; i++) {
        if (item.keywords[i].toLowerCase().indexOf(q) >= 0) {
          return true;
        }
      }
    }
    return false;
  }

  private visibleItems(): LindoEmojiItem[] {
    const q: string = this.debouncedQuery;
    if (q.length > 0) {
      const seen: Set<string> = new Set<string>();
      const out: LindoEmojiItem[] = [];
      const groups: LindoEmojiGroup[] = this.allGroups();
      for (let g: number = 0; g < groups.length; g++) {
        const list: LindoEmojiItem[] = groups[g].items;
        for (let i: number = 0; i < list.length; i++) {
          const item: LindoEmojiItem = list[i];
          if (!seen.has(item.id) && this.matchesQuery(item, q)) {
            seen.add(item.id);
            out.push(item);
          }
        }
      }
      return out;
    }
    const activeId: string = this.resolvedGroupId();
    const groups: LindoEmojiGroup[] = this.allGroups();
    for (let i: number = 0; i < groups.length; i++) {
      if (groups[i].id === activeId) {
        return groups[i].items;
      }
    }
    return [];
  }

  private gridRows(): EmojiGridRow[] {
    const items: LindoEmojiItem[] = this.visibleItems();
    const cols: number = Math.max(4, Math.floor(this.columns));
    const rows: EmojiGridRow[] = [];
    for (let i: number = 0; i < items.length; i += cols) {
      const slice: LindoEmojiItem[] = items.slice(i, i + cols);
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
        rowKey: `row_${i}_${cols}_${idsPart}`,
        items: slice,
        fillerKeys: fillerKeys
      });
    }
    return rows;
  }

  @Builder
  private emojiCell(item: LindoEmojiItem): void {
    Row() {
      if (this.hasEmojiContent) {
        this.emojiContent(item);
      } else if (item.imageUrl !== undefined && item.imageUrl.length > 0) {
        Image(item.imageUrl)
          .width(24)
          .height(24)
          .objectFit(ImageFit.Contain)
      } else if (item.unicode !== undefined && item.unicode.length > 0) {
        Text(item.unicode)
          .fontSize(lindoReadingFp(20, this.theme))
          .maxLines(1)
      } else {
        Text(`:${item.code}:`)
          .fontColor(this.theme.palette.surface.inkSecondary)
          .fontSize(lindoMetaFp(11.5, this.theme))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .layoutWeight(1)
    .constraintSize({
      minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
      minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
    })
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .borderRadius(lindoRadiusVp('xs', this.theme))
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(item.label !== undefined && item.label.length > 0 ? item.label : item.code)
    .onClick(() => {
      if (this.onSelect !== undefined) {
        this.onSelect(item);
      }
    })
  }

  build() {
    Column({ space: 8 }) {
      if (this.showSearch) {
        LindoSearchInput({
          value: this.queryText,
          placeholder: this.searchPlaceholder,
          clearable: true,
          onValueChange: (next: string) => {
            this.onSearchInputChanged(next);
          },
          onClear: () => {
            this.onSearchInputChanged('');
          }
        })
      }

      if (this.debouncedQuery.length === 0 && this.allGroups().length > 1) {
        Scroll() {
          Row({ space: 4 }) {
            ForEach(this.allGroups(), (grp: LindoEmojiGroup) => {
              Row({ space: 4 }) {
                if (grp.icon !== undefined && grp.icon.length > 0) {
                  LindoIcon({
                    name: grp.icon,
                    sizeVp: 16,
                    color: grp.id === this.resolvedGroupId()
                      ? this.theme.palette.activeChipFg
                      : this.theme.palette.surface.inkSecondary
                  })
                } else {
                  Text(grp.label)
                    .fontColor(
                      grp.id === this.resolvedGroupId()
                        ? this.theme.palette.activeChipFg
                        : this.theme.palette.surface.inkSecondary
                    )
                    .fontSize(lindoMetaFp(12, this.theme))
                    .fontWeight(grp.id === this.resolvedGroupId() ? FontWeight.Medium : FontWeight.Normal)
                    .maxLines(1)
                }
              }
              .constraintSize({
                minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
                minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
              })
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .padding({ left: 8, right: 8 })
              .borderRadius(lindoRadiusVp('xs', this.theme))
              .backgroundColor(
                grp.id === this.resolvedGroupId()
                  ? this.theme.palette.activeChipBg
                  : Color.Transparent
              )
              .accessibilityRole(AccessibilityRoleType.BUTTON)
              .accessibilityText(grp.id === this.resolvedGroupId() ? `${grp.label}，已选中` : grp.label)
              .onClick(() => {
                this.activeGroupId = grp.id;
              })
            }, (grp: LindoEmojiGroup) => grp.id)
          }
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)

        LindoDivider({ soft: true })
      }

      if (this.visibleItems().length === 0) {
        LindoEmptyState({
          title: this.emptyLabel,
          iconName: 'Smile',
          compact: true
        })
      } else {
        Scroll() {
          Column({ space: 2 }) {
            ForEach(this.gridRows(), (row: EmojiGridRow) => {
              Row({ space: 2 }) {
                ForEach(row.items, (item: LindoEmojiItem) => {
                  this.emojiCell(item);
                }, (item: LindoEmojiItem) => item.id)
                ForEach(row.fillerKeys, (_padKey: string) => {
                  Row()
                    .layoutWeight(1)
                    .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
                }, (padKey: string) => padKey)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }, (row: EmojiGridRow) => row.rowKey)
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxHeight: 260 })
        .scrollBar(BarState.Auto)
      }
    }
    .width('100%')
    .padding(10)
    .borderRadius(lindoRadiusVp('sm', this.theme))
    .backgroundColor(this.theme.palette.surface.elevatedSurface)
    .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
