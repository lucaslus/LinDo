// Lindo UI HarmonyOS NEXT — L3 Layout Chrome: PageTopBar, SettingActionRow, MetricStrip, ReorderableList, AppIconTile (1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import {
  LindoBrandMark,
  LindoBrandVariant,
  LindoDivider,
  LindoIcon
} from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState,
  lindoWithAlpha
} from '../foundations/LindoTheme';
import { LindoBadge } from '../primitives/LindoBadge';
import { LindoButton, LindoIconButton } from '../primitives/LindoButton';

@Builder
function emptyChromeSlot(): void {
}

/**
 * LD-TOP-BAR: Canonical page/pane top bar (`minHeight >= 52vp`, optional back button, subtitle, leading & trailing slots).
 */
@Component
export struct LindoPageTopBar {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop backLabel: string = '返回';
  @Prop showDivider: boolean = true;
  @Prop hasLeading: boolean = false;
  @Prop hasTrailing: boolean = false;
  @BuilderParam leading: () => void = emptyChromeSlot;
  @BuilderParam trailing: () => void = emptyChromeSlot;
  onBack?: () => void = undefined;

  private hasSub(): boolean {
    return this.subtitle.length > 0;
  }

  build() {
    Column() {
      Row({ space: 4 }) {
        if (this.onBack !== undefined) {
          LindoIconButton({
            iconName: 'ArrowLeft',
            label: this.backLabel,
            onAction: this.onBack
          })
        }
        if (this.hasLeading) {
          this.leading();
        }
        Column({ space: this.hasSub() ? 2 : 0 }) {
          if (this.title.length > 0) {
            Text(this.title)
              .fontColor(this.theme.palette.surface.inkPrimary)
              .fontSize(lindoReadingFp(17, this.theme))
              .fontWeight(FontWeight.Medium)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          if (this.hasSub()) {
            Text(this.subtitle)
              .fontColor(this.theme.palette.surface.inkTertiary)
              .fontSize(lindoMetaFp(12, this.theme))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .layoutWeight(1)
        .padding({ left: 4, right: 4 })
        .alignItems(HorizontalAlign.Start)

        if (this.hasTrailing) {
          Row({ space: 2 }) {
            this.trailing();
          }
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 52 })
      .alignItems(VerticalAlign.Center)
      .padding({ left: 8, right: 8, top: 4, bottom: 4 })

      if (this.showDivider) {
        LindoDivider({ soft: true })
      }
    }
    .width('100%')
    .backgroundColor(this.theme.palette.surface.canvas)
  }
}

/**
 * LD-SETTING-ACTION: Flat setting/detail/navigation row.
 * Icon, description, value, trailing, chevron are ALL optional; auto-centers vertically when `description` is omitted.
 */
@Component
export struct LindoSettingActionRow {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop title: string = '';
  @Prop iconName: string = '';
  @Prop description: string = '';
  @Prop value: string = '';
  @Prop badgeText: string = '';
  @Prop dot: boolean = false;
  @Prop highlightValue: boolean = false;
  @Prop valueColor: string = '';
  @Prop showChevron: boolean = true;
  @Prop hideChevron: boolean = false;
  @Prop destructive: boolean = false;
  @Prop isEnabled: boolean = true;
  @Prop showDivider: boolean = true;
  @Prop hasTrailing: boolean = false;
  @Prop testId: string = '';
  @BuilderParam trailing: () => void = emptyChromeSlot;
  onAction?: () => void = undefined;

  private resolveValueColor(): string {
    if (this.valueColor.length > 0) {
      return this.valueColor;
    }
    return this.highlightValue ? this.theme.palette.accent : this.theme.palette.surface.inkTertiary;
  }

  private hasDesc(): boolean {
    return this.description.length > 0;
  }

  private effectiveChevron(): boolean {
    if (this.hideChevron) {
      return false;
    }
    return this.showChevron && this.onAction !== undefined && !this.hasTrailing;
  }

  private insetVp(): number {
    return this.iconName.length > 0 ? 50 : LindoMetrics.PAGE_HORIZONTAL;
  }

  build() {
    Column() {
      Row({ space: 14 }) {
        if (this.iconName.length > 0) {
          Column() {
            LindoIcon({
              name: this.iconName,
              sizeVp: 19,
              color: this.destructive ? this.theme.palette.semantic.danger : this.theme.palette.surface.inkSecondary
            })
          }
          .margin({ top: this.hasDesc() ? 2 : 0 })
        }

        Column({ space: this.hasDesc() ? 2 : 0 }) {
          Row({ space: 6 }) {
            Text(this.title)
              .fontColor(this.destructive ? this.theme.palette.semantic.danger : this.theme.palette.surface.inkPrimary)
              .fontSize(lindoReadingFp(15, this.theme))
              .fontWeight(FontWeight.Medium)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .flexShrink(1)
            if (this.badgeText.length > 0) {
              LindoBadge({ kind: 'semantic', tone: 'accent', text: this.badgeText })
            }
          }
          .alignItems(VerticalAlign.Center)
          if (this.hasDesc()) {
            Text(this.description)
              .fontColor(this.theme.palette.surface.inkTertiary)
              .fontSize(lindoMetaFp(12, this.theme))
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.dot) {
          LindoBadge({ kind: 'dot', tone: 'accent' })
        }

        if (this.value.length > 0) {
          Text(this.value)
            .fontColor(this.resolveValueColor())
            .fontSize(lindoMetaFp(12.5, this.theme))
            .fontWeight(this.highlightValue ? FontWeight.Medium : FontWeight.Normal)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 160 })
        }

        if (this.hasTrailing) {
          this.trailing();
        }

        if (this.effectiveChevron()) {
          LindoIcon({
            name: 'ChevronRight',
            sizeVp: 14,
            color: this.theme.palette.surface.inkTertiary
          })
        }
      }
      .width('100%')
      .constraintSize({ minHeight: LindoMetrics.SETTING_ROW_MIN_HEIGHT })
      .alignItems(this.hasDesc() ? VerticalAlign.Top : VerticalAlign.Center)
      .padding({
        left: LindoMetrics.PAGE_HORIZONTAL,
        right: LindoMetrics.PAGE_HORIZONTAL,
        top: 12,
        bottom: 12
      })
      .opacity(this.isEnabled ? 1.0 : 0.45)
      .enabled(this.isEnabled)
      .accessibilityRole(this.onAction !== undefined ? AccessibilityRoleType.BUTTON : AccessibilityRoleType.LIST_ITEM)
      .onClick(() => {
        if (this.isEnabled && this.onAction !== undefined) {
          this.onAction();
        }
      })

      if (this.showDivider) {
        LindoDivider({ soft: true, insetStartVp: this.insetVp() })
      }
    }
    .width('100%')
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}

export type LindoMetricLayout = 'inline' | 'cells' | 'wrap-grid' | 'scroll';

export interface LindoMetricItem {
  readonly id: string;
  readonly label: string;
  readonly value: string;
  readonly iconName?: string;
}

interface MetricGridRow {
  readonly rowIndex: number;
  readonly items: LindoMetricItem[];
}

/**
 * LD-METRIC-STRIP: Tabular stat strip supporting `inline`, `cells`, `wrap-grid` (multi-row), and `scroll`.
 */
@Component
export struct LindoMetricStrip {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop items: LindoMetricItem[] = [];
  @Prop layout: LindoMetricLayout = 'cells';
  @Prop columns: number = 3;
  @Prop testId: string = '';
  onSelectItem?: (item: LindoMetricItem) => void = undefined;

  private gridRows(): MetricGridRow[] {
    const cols: number = Math.max(1, Math.floor(this.columns));
    const rows: MetricGridRow[] = [];
    for (let i: number = 0; i < this.items.length; i += cols) {
      rows.push({ rowIndex: rows.length, items: this.items.slice(i, i + cols) });
    }
    return rows;
  }

  @Builder
  private metricCell(item: LindoMetricItem, equalWeight: boolean, minW: number): void {
    Column({ space: 2 }) {
      Text(item.value)
        .fontColor(this.theme.palette.surface.inkPrimary)
        .fontSize(lindoReadingFp(17, this.theme))
        .fontWeight(FontWeight.Medium)
        .maxLines(1)
      Row({ space: 4 }) {
        if (item.iconName !== undefined && item.iconName.length > 0) {
          LindoIcon({
            name: item.iconName,
            sizeVp: 12,
            color: this.theme.palette.surface.inkTertiary
          })
        }
        Text(item.label)
          .fontColor(this.theme.palette.surface.inkTertiary)
          .fontSize(lindoMetaFp(12, this.theme))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(VerticalAlign.Center)
    }
    .layoutWeight(equalWeight ? 1 : 0)
    .constraintSize({ minWidth: minW, minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
    .alignItems(HorizontalAlign.Start)
    .justifyContent(FlexAlign.Center)
    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
    .borderRadius(lindoRadiusVp('sm', this.theme))
    .backgroundColor(this.theme.palette.surface.subtleSurface)
    .accessibilityRole(this.onSelectItem !== undefined ? AccessibilityRoleType.BUTTON : AccessibilityRoleType.LIST_ITEM)
    .accessibilityText(`${item.label} ${item.value}`)
    .onClick(() => {
      if (this.onSelectItem !== undefined) {
        this.onSelectItem(item);
      }
    })
  }

  build() {
    if (this.layout === 'inline') {
      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
        ForEach(this.items, (item: LindoMetricItem, idx: number) => {
          Row({ space: 6 }) {
            if (idx > 0) {
              Text('·')
                .fontColor(this.theme.palette.surface.inkTertiary)
                .fontSize(lindoMetaFp(12, this.theme))
            }
            Row({ space: 4 }) {
              if (item.iconName !== undefined && item.iconName.length > 0) {
                LindoIcon({
                  name: item.iconName,
                  sizeVp: 13,
                  color: this.theme.palette.surface.inkTertiary
                })
              }
              Text(item.value)
                .fontColor(this.theme.palette.surface.inkPrimary)
                .fontSize(lindoMetaFp(12.5, this.theme))
                .fontWeight(FontWeight.Medium)
              Text(item.label)
                .fontColor(this.theme.palette.surface.inkTertiary)
                .fontSize(lindoMetaFp(12, this.theme))
            }
            .constraintSize(
              this.onSelectItem !== undefined
                ? { minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET, minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET }
                : undefined
            )
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .accessibilityRole(this.onSelectItem !== undefined ? AccessibilityRoleType.BUTTON : AccessibilityRoleType.TEXT)
            .onClick(() => {
              if (this.onSelectItem !== undefined) {
                this.onSelectItem(item);
              }
            })
          }
          .margin({ right: 8, bottom: 4 })
          .alignItems(VerticalAlign.Center)
        }, (item: LindoMetricItem) => item.id)
      }
      .width('100%')
      .id(this.testId.length > 0 ? this.testId : undefined)
    } else if (this.layout === 'wrap-grid') {
      Column({ space: 8 }) {
        ForEach(this.gridRows(), (row: MetricGridRow) => {
          Row({ space: 8 }) {
            ForEach(row.items, (item: LindoMetricItem) => {
              this.metricCell(item, true, 0);
            }, (item: LindoMetricItem) => item.id)
          }
          .width('100%')
        }, (row: MetricGridRow) => `metric_row_${row.rowIndex}`)
      }
      .width('100%')
      .id(this.testId.length > 0 ? this.testId : undefined)
    } else if (this.layout === 'scroll') {
      Scroll() {
        Row({ space: 8 }) {
          ForEach(this.items, (item: LindoMetricItem) => {
            this.metricCell(item, false, 84);
          }, (item: LindoMetricItem) => item.id)
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .id(this.testId.length > 0 ? this.testId : undefined)
    } else {
      Row({ space: 8 }) {
        ForEach(this.items, (item: LindoMetricItem) => {
          this.metricCell(item, true, 0);
        }, (item: LindoMetricItem) => item.id)
      }
      .width('100%')
      .id(this.testId.length > 0 ? this.testId : undefined)
    }
  }
}

export interface LindoReorderableItem {
  readonly id: string;
  readonly label: string;
  readonly description?: string;
  readonly iconName?: string;
  readonly hidden?: boolean;
  readonly locked?: boolean;
}

/**
 * LD-REORDER-LIST: Accessible drag-handle + Up/Down + optional visibility toggle + dirty-aware reset reorderable list.
 */
@Component
export struct LindoReorderableList {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop items: LindoReorderableItem[] = [];
  @Prop resetLabel: string = '恢复默认顺序';
  @Prop showDragHandle: boolean = true;
  @Prop showResetOnlyWhenDirty: boolean = false;
  @Prop isDirty: boolean = false;
  @Prop testId: string = '';
  onReorder?: (orderedIds: string[]) => void = undefined;
  onToggleVisibility?: (id: string) => void = undefined;
  onReset?: () => void = undefined;

  @State private draggingId: string = '';
  private lastStepOffsetY: number = 0;

  private shouldShowReset(): boolean {
    if (this.onReset === undefined) {
      return false;
    }
    return this.showResetOnlyWhenDirty ? this.isDirty : true;
  }

  private findIndexById(id: string): number {
    for (let i: number = 0; i < this.items.length; i++) {
      if (this.items[i].id === id) {
        return i;
      }
    }
    return -1;
  }

  @Builder
  private sixDotHandle(locked: boolean): void {
    Column({ space: 3 }) {
      Row({ space: 3 }) {
        Row().width(3).height(3).borderRadius(lindoRadiusVp('pill', this.theme)).backgroundColor(this.theme.palette.surface.inkTertiary)
        Row().width(3).height(3).borderRadius(lindoRadiusVp('pill', this.theme)).backgroundColor(this.theme.palette.surface.inkTertiary)
      }
      Row({ space: 3 }) {
        Row().width(3).height(3).borderRadius(lindoRadiusVp('pill', this.theme)).backgroundColor(this.theme.palette.surface.inkTertiary)
        Row().width(3).height(3).borderRadius(lindoRadiusVp('pill', this.theme)).backgroundColor(this.theme.palette.surface.inkTertiary)
      }
      Row({ space: 3 }) {
        Row().width(3).height(3).borderRadius(lindoRadiusVp('pill', this.theme)).backgroundColor(this.theme.palette.surface.inkTertiary)
        Row().width(3).height(3).borderRadius(lindoRadiusVp('pill', this.theme)).backgroundColor(this.theme.palette.surface.inkTertiary)
      }
    }
    .opacity(locked ? 0.25 : 0.75)
  }

  private hasDesc(item: LindoReorderableItem): boolean {
    return item.description !== undefined && item.description.length > 0;
  }

  private canMoveUp(idx: number): boolean {
    if (idx <= 0 || idx >= this.items.length) {
      return false;
    }
    return this.items[idx].locked !== true && this.items[idx - 1].locked !== true;
  }

  private canMoveDown(idx: number): boolean {
    if (idx < 0 || idx >= this.items.length - 1) {
      return false;
    }
    return this.items[idx].locked !== true && this.items[idx + 1].locked !== true;
  }

  private moveItem(fromIdx: number, toIdx: number): void {
    if (this.onReorder === undefined || toIdx < 0 || toIdx >= this.items.length) {
      return;
    }
    if (this.items[fromIdx].locked === true || this.items[toIdx].locked === true) {
      return;
    }
    const ids: string[] = [];
    for (let i: number = 0; i < this.items.length; i++) {
      ids.push(this.items[i].id);
    }
    const tmp: string = ids[toIdx];
    ids[toIdx] = ids[fromIdx];
    ids[fromIdx] = tmp;
    this.onReorder(ids);
  }

  build() {
    Column({ space: 8 }) {
      Column() {
        ForEach(this.items, (item: LindoReorderableItem, idx: number) => {
          Column() {
            if (idx > 0) {
              LindoDivider({ soft: true })
            }
            Row({ space: 8 }) {
              if (this.showDragHandle) {
                Row() {
                  this.sixDotHandle(item.locked === true);
                }
                .constraintSize({
                  minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
                  minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
                })
                .justifyContent(FlexAlign.Center)
                .alignItems(VerticalAlign.Center)
                .accessibilityText(`拖动排序 ${item.label}`)
                .gesture(
                  PanGesture({ direction: PanDirection.Vertical })
                    .onActionStart(() => {
                      if (item.locked !== true) {
                        this.draggingId = item.id;
                        this.lastStepOffsetY = 0;
                      }
                    })
                    .onActionUpdate((event: GestureEvent) => {
                      if (item.locked === true || this.draggingId !== item.id) {
                        return;
                      }
                      const delta: number = event.offsetY - this.lastStepOffsetY;
                      const currentIdx: number = this.findIndexById(item.id);
                      if (delta <= -32 && this.canMoveUp(currentIdx)) {
                        this.moveItem(currentIdx, currentIdx - 1);
                        this.lastStepOffsetY -= 32;
                      } else if (delta >= 32 && this.canMoveDown(currentIdx)) {
                        this.moveItem(currentIdx, currentIdx + 1);
                        this.lastStepOffsetY += 32;
                      }
                    })
                    .onActionEnd(() => {
                      this.draggingId = '';
                      this.lastStepOffsetY = 0;
                    })
                    .onActionCancel(() => {
                      this.draggingId = '';
                      this.lastStepOffsetY = 0;
                    })
                )
              }

              if (item.iconName !== undefined && item.iconName.length > 0) {
                Column() {
                  LindoIcon({
                    name: item.iconName,
                    sizeVp: 16,
                    color: this.theme.palette.surface.inkSecondary
                  })
                }
                .margin({ top: this.hasDesc(item) ? 4 : 0 })
              }

              Column({ space: this.hasDesc(item) ? 2 : 0 }) {
                Text(item.label)
                  .fontColor(this.theme.palette.surface.inkPrimary)
                  .fontSize(lindoReadingFp(14, this.theme))
                  .fontWeight(FontWeight.Medium)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                if (this.hasDesc(item)) {
                  Text(item.description ?? '')
                    .fontColor(this.theme.palette.surface.inkTertiary)
                    .fontSize(lindoMetaFp(12, this.theme))
                }
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              if (this.onToggleVisibility !== undefined && item.locked !== true) {
                LindoIconButton({
                  iconName: item.hidden === true ? 'EyeOff' : 'Eye',
                  label: item.hidden === true ? `显示 ${item.label}` : `隐藏 ${item.label}`,
                  buttonSize: 'sm',
                  onAction: () => {
                    if (this.onToggleVisibility !== undefined) {
                      this.onToggleVisibility(item.id);
                    }
                  }
                })
              }

              LindoIconButton({
                iconName: 'ChevronUp',
                label: `上移 ${item.label}`,
                buttonSize: 'sm',
                isEnabled: this.canMoveUp(idx),
                onAction: () => {
                  this.moveItem(idx, idx - 1);
                }
              })

              LindoIconButton({
                iconName: 'ChevronDown',
                label: `下移 ${item.label}`,
                buttonSize: 'sm',
                isEnabled: this.canMoveDown(idx),
                onAction: () => {
                  this.moveItem(idx, idx + 1);
                }
              })
            }
            .width('100%')
            .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
            .alignItems(this.hasDesc(item) ? VerticalAlign.Top : VerticalAlign.Center)
            .padding({ left: this.showDragHandle ? 4 : 12, right: 4, top: 4, bottom: 4 })
            .backgroundColor(this.draggingId === item.id ? this.theme.palette.surface.selectedRowBg : Color.Transparent)
            .opacity(item.hidden === true ? 0.55 : 1.0)
          }
          .width('100%')
        }, (item: LindoReorderableItem) => item.id)
      }
      .width('100%')
      .clip(true)
      .borderRadius(lindoRadiusVp('sm', this.theme))
      .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })

      if (this.shouldShowReset()) {
        Row() {
          LindoButton({
            text: this.resetLabel,
            variant: 'ghost',
            buttonSize: 'sm',
            leadingIcon: 'Undo',
            onAction: this.onReset
          })
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
      }
    }
    .width('100%')
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}

/**
 * LD-APP-ICON-TILE: Selectable app-icon tile supporting Brand v4 variants, dual-layer artwork
 * (`baseImageUrl` + `expressionImageUrl`), `respectHideMascot`, `systemDark` preview & custom artwork.
 */
@Component
export struct LindoAppIconTile {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop label: string = '';
  @Prop subtitle: string = '';
  @Prop badge: string = '';
  @Prop brandVariant: LindoBrandVariant = 'auto';
  @Prop iconSizeVp: number = 44;
  @Prop selected: boolean = false;
  @Prop baseImageUrl: string = '';
  @Prop expressionImageUrl: string = '';
  @Prop respectHideMascot: boolean = false;
  @Prop hasSystemDarkOverride: boolean = false;
  @Prop systemDark: boolean = false;
  @Prop hasCustomArtwork: boolean = false;
  @Prop testId: string = '';
  @BuilderParam artwork: () => void = emptyChromeSlot;
  onAction?: () => void = undefined;

  private tileRadius(): number {
    return this.theme.palette.isLightweight ? 0 : Math.round(this.iconSizeVp * 0.25);
  }

  private resolvedBrandVariant(): LindoBrandVariant {
    if (this.brandVariant !== 'auto') {
      return this.brandVariant;
    }
    if (this.hasSystemDarkOverride) {
      return this.systemDark ? 'amber_dawn' : 'ivory_glass';
    }
    return 'auto';
  }

  build() {
    Column({ space: 6 }) {
      Stack({ alignContent: Alignment.BottomEnd }) {
        Stack({ alignContent: Alignment.Center }) {
          if (this.hasCustomArtwork) {
            this.artwork();
          } else if (this.baseImageUrl.length > 0) {
            Stack({ alignContent: Alignment.Center }) {
              Image(this.baseImageUrl)
                .width(this.iconSizeVp)
                .height(this.iconSizeVp)
                .objectFit(ImageFit.Cover)
              if (!this.respectHideMascot && this.expressionImageUrl.length > 0) {
                Image(this.expressionImageUrl)
                  .width(this.iconSizeVp)
                  .height(this.iconSizeVp)
                  .objectFit(ImageFit.Contain)
              }
            }
            .width(this.iconSizeVp)
            .height(this.iconSizeVp)
          } else {
            LindoBrandMark({ sizeVp: this.iconSizeVp, variant: this.resolvedBrandVariant() })
          }
        }
        .width(this.iconSizeVp)
        .height(this.iconSizeVp)
        .clip(true)
        .borderRadius(this.tileRadius())
        .backgroundColor(this.theme.palette.surface.subtleSurface)
        .border({
          width: this.selected ? 1.5 : LindoMetrics.HAIRLINE,
          color: this.selected ? this.theme.palette.accent : this.theme.palette.surface.hairline
        })

        if (this.selected) {
          Row() {
            LindoIcon({
              name: 'Check',
              sizeVp: 10,
              color: this.theme.palette.publishFg
            })
          }
          .width(15)
          .height(15)
          .margin(2)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .borderRadius(lindoRadiusVp('pill', this.theme))
          .backgroundColor(this.theme.palette.accent)
        }
      }
      .width(this.iconSizeVp)
      .height(this.iconSizeVp)

      if (this.label.length > 0 || this.badge.length > 0) {
        Row({ space: 4 }) {
          if (this.label.length > 0) {
            Text(this.label)
              .fontColor(this.selected ? this.theme.palette.surface.inkPrimary : this.theme.palette.surface.inkSecondary)
              .fontSize(lindoMetaFp(12, this.theme))
              .fontWeight(FontWeight.Medium)
              .maxLines(1)
          }
          if (this.badge.length > 0) {
            LindoBadge({ tone: 'accent', text: this.badge })
          }
        }
        .alignItems(VerticalAlign.Center)
      }

      if (this.subtitle.length > 0) {
        Text(this.subtitle)
          .fontColor(this.theme.palette.surface.inkTertiary)
          .fontSize(lindoMetaFp(11.5, this.theme))
          .maxLines(1)
      }
    }
    .alignItems(HorizontalAlign.Center)
    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
    .borderRadius(lindoRadiusVp('sm', this.theme))
    .backgroundColor(this.selected ? this.theme.palette.surface.selectedRowBg : Color.Transparent)
    .border({
      width: LindoMetrics.HAIRLINE,
      color: this.selected ? lindoWithAlpha(this.theme.palette.accent, 0.45) : Color.Transparent
    })
    .accessibilityRole(this.onAction !== undefined ? AccessibilityRoleType.BUTTON : AccessibilityRoleType.IMAGE)
    .accessibilityText(this.label)
    .id(this.testId.length > 0 ? this.testId : undefined)
    .onClick(() => {
      if (this.onAction !== undefined) {
        this.onAction();
      }
    })
  }
}
