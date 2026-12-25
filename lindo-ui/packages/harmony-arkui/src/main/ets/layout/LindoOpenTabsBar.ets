// Lindo UI HarmonyOS NEXT — L3 Layout: LindoOpenTabsBar (LD-OPEN-TABS, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoDivider, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoChromeFp,
  lindoMetaFp,
  lindoRadiusVp,
  LindoThemeState,
  lindoWithAlpha
} from '../foundations/LindoTheme';
import { LindoBadge } from '../primitives/LindoBadge';
import { LindoIconButton } from '../primitives/LindoButton';

@Builder
function emptyOpenTabsSlot(): void {
}

export interface LindoOpenTabItem {
  readonly id: string;
  readonly title: string;
  readonly subtitle?: string;
  readonly icon?: string;
  readonly unread?: boolean;
  readonly pinned?: boolean;
  readonly closable?: boolean;
}

/**
 * LD-OPEN-TABS: Multi-topic open tabs strip with horizontal scroll, strict sibling select & close buttons
 * (zero nested buttons), unread dot, pinned icon, close-all CTA & optional trailing slot.
 */
@Component
export struct LindoOpenTabsBar {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop items: LindoOpenTabItem[] = [];
  @Prop activeId: string = '';
  @Prop closeAllLabel: string = '全部关闭';
  @Prop enableShortcutClose: boolean = true;
  @Prop draggableRegion: boolean = false;
  @Prop ariaLabel: string = '已打开标签页';
  @Prop hasTrailing: boolean = false;
  @Prop testId: string = '';
  @BuilderParam trailingSlot: () => void = emptyOpenTabsSlot;
  onSelect?: (id: string) => void = undefined;
  onClose?: (id: string) => void = undefined;
  onCloseAll?: () => void = undefined;

  private isClosable(item: LindoOpenTabItem): boolean {
    if (this.onClose === undefined) {
      return false;
    }
    if (item.closable !== undefined) {
      return item.closable;
    }
    return item.pinned !== true;
  }

  private hasClosableTab(): boolean {
    for (let i: number = 0; i < this.items.length; i++) {
      if (this.isClosable(this.items[i])) {
        return true;
      }
    }
    return false;
  }

  build() {
    if (this.items.length > 0) {
      Column() {
        Row({ space: 4 }) {
          Scroll() {
            Row({ space: 6 }) {
              ForEach(this.items, (item: LindoOpenTabItem) => {
                Row({ space: 0 }) {
                  // Sibling select target (>= 44vp) — NEVER wraps the close button
                  Row({ space: 6 }) {
                    if (item.pinned === true) {
                      LindoIcon({
                        name: 'PinFilled',
                        sizeVp: 12,
                        color: item.id === this.activeId ? this.theme.palette.accent : this.theme.palette.surface.inkTertiary
                      })
                    } else if (item.icon !== undefined && item.icon.length > 0) {
                      LindoIcon({
                        name: item.icon,
                        sizeVp: 13,
                        color: item.id === this.activeId ? this.theme.palette.accent : this.theme.palette.surface.inkSecondary
                      })
                    }
                    if (item.unread === true) {
                      LindoBadge({ kind: 'dot', tone: 'accent' })
                    }
                    Column({ space: item.subtitle !== undefined && item.subtitle.length > 0 ? 1 : 0 }) {
                      Text(item.title)
                        .fontColor(
                          item.id === this.activeId
                            ? this.theme.palette.accent
                            : this.theme.palette.surface.inkSecondary
                        )
                        .fontSize(lindoChromeFp(12.5, this.theme))
                        .fontWeight(item.id === this.activeId ? FontWeight.Medium : FontWeight.Normal)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .constraintSize({ maxWidth: 168 })
                      if (item.subtitle !== undefined && item.subtitle.length > 0) {
                        Text(item.subtitle)
                          .fontColor(this.theme.palette.surface.inkTertiary)
                          .fontSize(lindoMetaFp(11.5, this.theme))
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .constraintSize({ maxWidth: 168 })
                      }
                    }
                    .alignItems(HorizontalAlign.Start)
                  }
                  .constraintSize({
                    minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
                    minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
                  })
                  .alignItems(VerticalAlign.Center)
                  .padding({ left: 10, right: this.isClosable(item) ? 4 : 10 })
                  .accessibilityRole(AccessibilityRoleType.BUTTON)
                  .accessibilityText(item.id === this.activeId ? `${item.title}，当前标签页` : item.title)
                  .onClick(() => {
                    if (this.onSelect !== undefined) {
                      this.onSelect(item.id);
                    }
                  })

                  if (this.isClosable(item)) {
                    LindoIconButton({
                      iconName: 'Close',
                      label: `关闭标签页 ${item.title}`,
                      buttonSize: 'sm',
                      onAction: () => {
                        if (this.onClose !== undefined) {
                          this.onClose(item.id);
                        }
                      }
                    })
                  }
                }
                .alignItems(VerticalAlign.Center)
                .borderRadius(this.theme.palette.isLightweight ? 0 : lindoRadiusVp('pill', this.theme))
                .backgroundColor(
                  item.id === this.activeId
                    ? lindoWithAlpha(this.theme.palette.accent, 0.12)
                    : this.theme.palette.surface.subtleSurface
                )
                .border({
                  width: item.id === this.activeId ? 0.8 : LindoMetrics.HAIRLINE,
                  color: item.id === this.activeId
                    ? lindoWithAlpha(this.theme.palette.accent, 0.55)
                    : this.theme.palette.surface.hairline
                })
              }, (item: LindoOpenTabItem) => item.id)
            }
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .alignItems(VerticalAlign.Center)
          }
          .layoutWeight(1)
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)

          if (this.onCloseAll !== undefined && this.items.length > 1 && this.hasClosableTab()) {
            Row() {
              Row() {
                Text(this.closeAllLabel)
                  .fontColor(this.theme.palette.surface.inkSecondary)
                  .fontSize(lindoMetaFp(12, this.theme))
                  .fontWeight(FontWeight.Medium)
                  .maxLines(1)
              }
              .constraintSize({ minHeight: 30 })
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .padding({ left: 10, right: 10 })
              .borderRadius(this.theme.palette.isLightweight ? 0 : lindoRadiusVp('pill', this.theme))
              .backgroundColor(this.theme.palette.surface.subtleSurface)
              .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
            }
            .constraintSize({
              minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
              minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
            })
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .padding({ left: 4, right: 6 })
            .accessibilityRole(AccessibilityRoleType.BUTTON)
            .accessibilityText(this.closeAllLabel)
            .onClick(() => {
              if (this.onCloseAll !== undefined) {
                this.onCloseAll();
              }
            })
          }

          if (this.hasTrailing) {
            Row({ space: 4 }) {
              this.trailingSlot();
            }
            .padding({ right: 6 })
            .alignItems(VerticalAlign.Center)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .backgroundColor(this.theme.palette.surface.navBarSurface)

        LindoDivider({ soft: true })
      }
      .width('100%')
      .accessibilityText(this.ariaLabel)
      .id(this.testId.length > 0 ? this.testId : undefined)
    }
  }
}
