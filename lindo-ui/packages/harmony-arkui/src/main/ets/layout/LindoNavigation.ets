// Lindo UI HarmonyOS NEXT — L3 Navigation: LindoTabs, LindoSplitPane, LindoFloatingGlassBar (1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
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

export interface LindoTabItem {
  readonly value: string;
  readonly label: string;
  readonly iconName?: string;
  readonly badge?: string;
  readonly enabled?: boolean;
}

/**
 * LD-TABS: Editorial underline channel tabs with smooth horizontal scroll & hairline bottom divider.
 */
@Component
export struct LindoTabs {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop items: LindoTabItem[] = [];
  @Prop selected: string = '';
  @Prop showDivider: boolean = true;
  @Prop hasTrailing: boolean = false;
  @BuilderParam trailing: () => void = emptyNavSlot;
  onSelect?: (value: string) => void = undefined;

  build() {
    Column() {
      Row({ space: 4 }) {
        Scroll() {
          Row({ space: 4 }) {
            ForEach(this.items, (item: LindoTabItem) => {
              Column() {
                Row({ space: 5 }) {
                  if (item.iconName !== undefined && item.iconName.length > 0) {
                    LindoIcon({
                      name: item.iconName,
                      sizeVp: 14,
                      color: item.value === this.selected
                        ? this.theme.palette.surface.inkPrimary
                        : this.theme.palette.surface.inkSecondary
                    })
                  }
                  Text(item.label)
                    .fontColor(
                      item.value === this.selected
                        ? this.theme.palette.surface.inkPrimary
                        : this.theme.palette.surface.inkSecondary
                    )
                    .fontSize(lindoChromeFp(14, this.theme))
                    .fontWeight(item.value === this.selected ? FontWeight.Medium : FontWeight.Normal)
                    .maxLines(1)
                  if (item.badge !== undefined && item.badge.length > 0) {
                    Text(item.badge)
                      .fontColor(item.value === this.selected ? this.theme.palette.accent : this.theme.palette.surface.inkTertiary)
                      .fontSize(lindoMetaFp(11.5, this.theme))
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
              .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
              .justifyContent(FlexAlign.SpaceBetween)
              .alignItems(HorizontalAlign.Center)
              .padding({ left: 10, right: 10 })
              .opacity(item.enabled === false ? 0.45 : 1.0)
              .enabled(item.enabled !== false)
              .accessibilityRole(AccessibilityRoleType.BUTTON)
              .accessibilityText(item.label)
              .onClick(() => {
                if (item.enabled !== false && this.onSelect !== undefined) {
                  this.onSelect(item.value);
                }
              })
            }, (item: LindoTabItem) => item.value)
          }
          .alignItems(VerticalAlign.Center)
        }
        .layoutWeight(1)
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)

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
  }
}

/**
 * LD-SPLIT: Responsive master-detail split pane for HarmonyOS foldables / tablets / 2in1 devices.
 * Never leaves idle `transform` on pane roots.
 */
@Component
export struct LindoSplitPane {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop listWidthVp: number = 340;
  @Prop hasRail: boolean = false;
  @Prop hasDetail: boolean = false;
  @BuilderParam rail: () => void = emptyNavSlot;
  @BuilderParam list: () => void = emptyNavSlot;
  @BuilderParam detail: () => void = emptyNavSlot;

  build() {
    Row() {
      if (this.hasRail) {
        Column() {
          this.rail();
        }
        .height('100%')
        .backgroundColor(this.theme.palette.surface.navBarSurface)

        LindoDivider({ orientation: 'vertical' })
      }

      Column() {
        this.list();
      }
      .width(this.hasDetail ? this.listWidthVp : undefined)
      .layoutWeight(this.hasDetail ? 0 : 1)
      .height('100%')
      .backgroundColor(this.theme.palette.surface.feedSurface)

      if (this.hasDetail) {
        LindoDivider({ orientation: 'vertical' })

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
  @BuilderParam content: () => void = emptyNavSlot;

  private useSolidSurface(): boolean {
    return this.theme.palette.isLightweight || this.theme.reduceMotion;
  }

  build() {
    Row({ space: 4 }) {
      this.content();
    }
    .alignItems(VerticalAlign.Center)
    .padding({ left: 8, right: 8, top: 4, bottom: 4 })
    .borderRadius(lindoRadiusVp('pill', this.theme))
    .backgroundColor(
      this.useSolidSurface()
        ? this.theme.palette.surface.elevatedSurface
        : lindoWithAlpha(this.theme.palette.surface.elevatedSurface, 0.88)
    )
    .backgroundBlurStyle(this.useSolidSurface() ? BlurStyle.NONE : BlurStyle.Thin)
    .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
  }
}
