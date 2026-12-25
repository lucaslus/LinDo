// Lindo UI HarmonyOS NEXT — L3 Navigation: LindoTabs, LindoSplitPane, LindoFloatingGlassBar (1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { clampLindoSplitWidth } from '../foundations/LindoExtensibility';
import { LindoDivider, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoChromeFp,
  lindoMetaFp,
  lindoRadiusVp,
  LindoThemeState,
  lindoWithAlpha
} from '../foundations/LindoTheme';

@Builder
function emptyNavSlot(): void {
}

@Builder
function emptyTabContentSlot(_item: LindoTabItem, _selected: boolean): void {
}

export type LindoTabBadgeStyle = 'text' | 'pill';

export interface LindoTabItem {
  readonly value: string;
  readonly label: string;
  readonly iconName?: string;
  readonly badge?: string;
  readonly iconOnly?: boolean;
  readonly enabled?: boolean;
}

/**
 * LD-TABS: Editorial underline channel tabs with smooth horizontal scroll, optional pill/fixed-width badges,
 * icon-only mode, leading/trailing slots, overflow fade mask, and hairline bottom divider.
 */
@Component
export struct LindoTabs {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop items: LindoTabItem[] = [];
  @Prop selected: string = '';
  @Prop showDivider: boolean = true;
  @Prop badgeStyle: LindoTabBadgeStyle = 'text';
  @Prop reserveBadgeWidth: boolean = false;
  @Prop showOverflowFade: boolean = true;
  @Prop iconOnly: boolean = false;
  @Prop ariaLabel: string = '频道切换';
  @Prop hasLeading: boolean = false;
  @Prop hasTrailing: boolean = false;
  @Prop hasTabContent: boolean = false;
  @Prop testId: string = '';
  @BuilderParam leading: () => void = emptyNavSlot;
  @BuilderParam trailing: () => void = emptyNavSlot;
  @BuilderParam tabContent: (item: LindoTabItem, selected: boolean) => void = emptyTabContentSlot;
  onSelect?: (value: string) => void = undefined;

  private isIconOnlyTab(item: LindoTabItem): boolean {
    return (this.iconOnly || item.iconOnly === true) && item.iconName !== undefined && item.iconName.length > 0;
  }

  private hasBadge(item: LindoTabItem): boolean {
    return item.badge !== undefined && item.badge.length > 0;
  }

  @Builder
  private tabBadge(item: LindoTabItem): void {
    if (this.hasBadge(item)) {
      if (this.badgeStyle === 'pill') {
        Row() {
          Text(item.badge ?? '')
            .fontColor(
              item.value === this.selected
                ? this.theme.palette.activeChipFg
                : this.theme.palette.surface.inkSecondary
            )
            .fontSize(lindoMetaFp(11.5, this.theme))
            .fontWeight(FontWeight.Medium)
            .maxLines(1)
        }
        .constraintSize({ minWidth: this.reserveBadgeWidth ? 22 : 18, minHeight: 18 })
        .padding({ left: 5, right: 5 })
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(lindoRadiusVp('pill', this.theme))
        .backgroundColor(
          item.value === this.selected
            ? this.theme.palette.activeChipBg
            : this.theme.palette.surface.subtleSurface
        )
      } else {
        Text(item.badge ?? '')
          .fontColor(item.value === this.selected ? this.theme.palette.accent : this.theme.palette.surface.inkTertiary)
          .fontSize(lindoMetaFp(11.5, this.theme))
          .constraintSize({ minWidth: this.reserveBadgeWidth ? 22 : 0 })
          .textAlign(TextAlign.Center)
      }
    } else if (this.reserveBadgeWidth) {
      Row()
        .width(22)
        .height(14)
    }
  }

  build() {
    Column() {
      Row({ space: 4 }) {
        if (this.hasLeading) {
          this.leading();
        }

        Stack({ alignContent: Alignment.End }) {
          Scroll() {
            Row({ space: 4 }) {
              ForEach(this.items, (item: LindoTabItem) => {
                Column() {
                  Row({ space: 5 }) {
                    if (this.hasTabContent) {
                      this.tabContent(item, item.value === this.selected);
                    } else {
                      if (item.iconName !== undefined && item.iconName.length > 0) {
                        LindoIcon({
                          name: item.iconName,
                          sizeVp: this.isIconOnlyTab(item) ? 16 : 14,
                          color: item.value === this.selected
                            ? this.theme.palette.surface.inkPrimary
                            : this.theme.palette.surface.inkSecondary
                        })
                      }
                      if (!this.isIconOnlyTab(item)) {
                        Text(item.label)
                          .fontColor(
                            item.value === this.selected
                              ? this.theme.palette.surface.inkPrimary
                              : this.theme.palette.surface.inkSecondary
                          )
                          .fontSize(lindoChromeFp(14, this.theme))
                          .fontWeight(item.value === this.selected ? FontWeight.Medium : FontWeight.Normal)
                          .maxLines(1)
                      }
                      this.tabBadge(item);
                    }
                  }
                  .padding({ top: 10, bottom: 8 })
                  .alignItems(VerticalAlign.Center)

                  Row()
                    .width(20)
                    .height(2)
                    .borderRadius({ topLeft: 2, topRight: 2 })
                    .backgroundColor(item.value === this.selected ? this.theme.palette.accent : Color.Transparent)
                }
                .constraintSize({
                  minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
                  minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
                })
                .justifyContent(FlexAlign.SpaceBetween)
                .alignItems(HorizontalAlign.Center)
                .padding({ left: 10, right: 10 })
                .opacity(item.enabled === false ? 0.45 : 1.0)
                .enabled(item.enabled !== false)
                .accessibilityRole(AccessibilityRoleType.BUTTON)
                .accessibilityText(item.value === this.selected ? `${item.label}，已选中` : item.label)
                .onClick(() => {
                  if (item.enabled !== false && this.onSelect !== undefined) {
                    this.onSelect(item.value);
                  }
                })
              }, (item: LindoTabItem) => item.value)
            }
            .alignItems(VerticalAlign.Center)
          }
          .width('100%')
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)

          if (this.showOverflowFade && this.items.length > 3) {
            Row()
              .width(18)
              .height('100%')
              .linearGradient({
                direction: GradientDirection.Right,
                colors: [
                  [lindoWithAlpha(this.theme.palette.surface.canvas, 0), 0],
                  [this.theme.palette.surface.canvas, 1]
                ]
              })
              .hitTestBehavior(HitTestMode.None)
          }
        }
        .layoutWeight(1)

        if (this.hasTrailing) {
          this.trailing();
        }
      }
      .width('100%')
      .padding({ left: 12, right: 12 })
      .alignItems(VerticalAlign.Center)

      if (this.showDivider) {
        LindoDivider({ soft: true })
      }
    }
    .width('100%')
    .accessibilityText(this.ariaLabel)
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}

/**
 * LD-SPLIT: Responsive master-detail split pane for HarmonyOS foldables / tablets / 2in1 devices.
 * Supports optional draggable resize sash (`28vp` hit zone + double-tap reset) and collapsible rail/list panes.
 * Never leaves idle `transform` on pane roots.
 */
@Component
export struct LindoSplitPane {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop @Watch('syncListWidth') listWidthVp: number = 340;
  @Prop resizable: boolean = false;
  @Prop minListWidthVp: number = 260;
  @Prop maxListWidthVp: number = 520;
  @Prop defaultListWidthVp: number = 340;
  @Prop railCollapsed: boolean = false;
  @Prop listCollapsed: boolean = false;
  @Prop hasRail: boolean = false;
  @Prop hasDetail: boolean = false;
  @Prop testId: string = '';
  @BuilderParam rail: () => void = emptyNavSlot;
  @BuilderParam list: () => void = emptyNavSlot;
  @BuilderParam detail: () => void = emptyNavSlot;
  onListWidthChange?: (nextWidth: number) => void = undefined;
  onRailCollapsedChange?: (collapsed: boolean) => void = undefined;
  onListCollapsedChange?: (collapsed: boolean) => void = undefined;

  @State private activeListWidthVp: number = 340;
  private dragStartWidthVp: number = 340;

  aboutToAppear(): void {
    this.syncListWidth();
  }

  private syncListWidth(): void {
    this.activeListWidthVp = clampLindoSplitWidth(this.listWidthVp, this.minListWidthVp, this.maxListWidthVp);
  }

  private commitListWidth(next: number): void {
    const clamped: number = clampLindoSplitWidth(next, this.minListWidthVp, this.maxListWidthVp);
    this.activeListWidthVp = clamped;
    if (this.onListWidthChange !== undefined) {
      this.onListWidthChange(clamped);
    }
  }

  build() {
    Row() {
      if (this.hasRail && !this.railCollapsed) {
        Column() {
          this.rail();
        }
        .height('100%')
        .backgroundColor(this.theme.palette.surface.navBarSurface)

        LindoDivider({ orientation: 'vertical' })
      }

      if (!this.listCollapsed) {
        Column() {
          this.list();
        }
        .width(this.hasDetail ? this.activeListWidthVp : undefined)
        .layoutWeight(this.hasDetail ? 0 : 1)
        .height('100%')
        .backgroundColor(this.theme.palette.surface.feedSurface)
      }

      if (this.hasDetail) {
        if (!this.listCollapsed) {
          if (this.resizable) {
            Stack({ alignContent: Alignment.Center }) {
              LindoDivider({ orientation: 'vertical' })
              Row()
                .width(3)
                .height(32)
                .borderRadius(lindoRadiusVp('pill', this.theme))
                .backgroundColor(this.theme.palette.surface.hairline)
            }
            .width(28)
            .margin({ left: -14, right: -14 })
            .height('100%')
            .zIndex(2)
            .accessibilityText('拖动调整分栏宽度，双击重置')
            .gesture(
              GestureGroup(GestureMode.Parallel,
                PanGesture({ direction: PanDirection.Horizontal })
                  .onActionStart(() => {
                    this.dragStartWidthVp = this.activeListWidthVp;
                  })
                  .onActionUpdate((event: GestureEvent) => {
                    this.commitListWidth(this.dragStartWidthVp + event.offsetX);
                  }),
                TapGesture({ count: 2 })
                  .onAction(() => {
                    this.commitListWidth(this.defaultListWidthVp);
                  })
              )
            )
          } else {
            LindoDivider({ orientation: 'vertical' })
          }
        }

        Column() {
          this.detail();
        }
        .layoutWeight(1)
        .height('100%')
        .backgroundColor(this.theme.palette.surface.canvas)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.theme.palette.surface.canvas)
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}

/**
 * LD-GLASS-BAR: STRICT GLASS ALLOWLIST SOLE CARRIER.
 * Only for floating mobile bottom navigation, floating reader quick-nav pill, or floating refresh/scroll-top ball.
 * Automatically renders solid `elevatedSurface` in lightweight mode or when `reduceMotion = true`.
 */
@Component
export struct LindoFloatingGlassBar {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop compactPadding: boolean = false;
  @BuilderParam content: () => void = emptyNavSlot;

  private useSolidSurface(): boolean {
    return this.theme.palette.isLightweight || this.theme.reduceMotion;
  }

  build() {
    Row({ space: this.compactPadding ? 0 : 4 }) {
      this.content();
    }
    .alignItems(VerticalAlign.Center)
    .padding(this.compactPadding ? 0 : { left: 8, right: 8, top: 4, bottom: 4 })
    .borderRadius(this.theme.palette.isLightweight ? 0 : lindoRadiusVp('pill', this.theme))
    .backgroundColor(
      this.useSolidSurface()
        ? this.theme.palette.surface.elevatedSurface
        : lindoWithAlpha(this.theme.palette.surface.elevatedSurface, 0.88)
    )
    .backgroundBlurStyle(this.useSolidSurface() ? BlurStyle.NONE : BlurStyle.Thin)
    .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
  }
}
