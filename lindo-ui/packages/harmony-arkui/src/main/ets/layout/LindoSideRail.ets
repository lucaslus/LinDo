// Lindo UI HarmonyOS NEXT — L3 Layout: LindoSideRail (LD-SIDE-RAIL, 1:1 parity with Android Compose & Desktop SideRail)
import { LindoMetrics, LindoTokens } from '../tokens/LindoTokens';
import { formatLindoBadgeCount } from '../foundations/LindoExtensibility';
import { LindoDivider, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoChromeFp,
  lindoRadiusVp,
  LindoThemeState,
  lindoWithAlpha
} from '../foundations/LindoTheme';
import { LindoIconButton } from '../primitives/LindoButton';

@Builder
function emptySideRailSlot(): void {
}

export type LindoSideRailLayout = 'rail' | 'sidebar';

export interface LindoSideRailItem {
  readonly key: string;
  readonly label: string;
  readonly icon: string;
  readonly selectedIcon?: string;
  readonly badgeCount?: number;
  readonly badgeDot?: boolean;
  readonly isDisabled?: boolean;
}

/**
 * LD-SIDE-RAIL: Authentic Lindo `72vp` vertical stacked icon+label navigation rail (default `layout = 'rail'`)
 * with flush left-edge `3×22vp` glowing accent bar, `54×46vp` warm `9%` accent tile, crimson unread pill
 * (`semantic.unreadDot` + `LindoTokens.ON_DARK_INK`), optional circular `36×36vp` primary action,
 * and opt-in `layout = 'sidebar'` wide mode.
 */
@Component
export struct LindoSideRail {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop items: LindoSideRailItem[] = [];
  @Prop activeKey: string = '';
  @Prop layout: LindoSideRailLayout = 'rail';
  @Prop collapsed: boolean = false;
  @Prop flyoutOpen: boolean = false;
  @Prop ariaLabel: string = '主侧栏';
  @Prop hasHeader: boolean = false;
  @Prop hasFooter: boolean = false;
  @Prop hasFlyoutContent: boolean = false;
  @Prop hasPrimaryAction: boolean = false;
  @Prop primaryActionLabel: string = '发布';
  @Prop primaryActionIcon: string = 'Plus';
  @Prop testId: string = '';
  @BuilderParam headerSlot: () => void = emptySideRailSlot;
  @BuilderParam footerSlot: () => void = emptySideRailSlot;
  @BuilderParam flyoutContent: () => void = emptySideRailSlot;
  onSelect?: (key: string) => void = undefined;
  onToggleCollapse?: () => void = undefined;
  onCloseFlyout?: () => void = undefined;
  onPrimaryAction?: () => void = undefined;

  private isRailMode(): boolean {
    return this.layout !== 'sidebar';
  }

  private resolvedIconName(item: LindoSideRailItem, active: boolean): string {
    if (active && item.selectedIcon !== undefined && item.selectedIcon.length > 0) {
      return item.selectedIcon;
    }
    return item.icon;
  }

  private itemA11yLabel(item: LindoSideRailItem, active: boolean): string {
    let text: string = item.label;
    if (item.badgeCount !== undefined && item.badgeCount > 0) {
      text += `，${formatLindoBadgeCount(item.badgeCount)} 条未读`;
    } else if (item.badgeDot === true) {
      text += '，有未读';
    }
    if (active) {
      text += '，已选中';
    }
    return text;
  }

  private showPrimaryAction(): boolean {
    return this.hasPrimaryAction || this.onPrimaryAction !== undefined;
  }

  @Builder
  private unreadCountPill(count: number): void {
    Row() {
      Text(formatLindoBadgeCount(count))
        .fontColor(LindoTokens.ON_DARK_INK)
        .fontSize(9)
        .fontWeight(FontWeight.Bold)
        .maxLines(1)
    }
    .constraintSize({ minWidth: 15, minHeight: 15 })
    .height(15)
    .padding({ left: 4, right: 4 })
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .borderRadius(lindoRadiusVp('pill', this.theme))
    .backgroundColor(this.theme.palette.semantic.unreadDot)
  }

  @Builder
  private unreadAccentDot(): void {
    Row()
      .width(7)
      .height(7)
      .borderRadius(lindoRadiusVp('pill', this.theme))
      .backgroundColor(this.theme.palette.accent)
  }

  @Builder
  private railItemTile(item: LindoSideRailItem): void {
    Stack({ alignContent: Alignment.Start }) {
      // Flush left-edge 3×22vp glowing accent bar
      if (item.key === this.activeKey) {
        Row()
          .width(3)
          .height(22)
          .borderRadius({ topRight: 99, bottomRight: 99 })
          .backgroundColor(this.theme.palette.accent)
          .shadow(
            this.theme.palette.isLightweight
              ? { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 }
              : { radius: 8, color: lindoWithAlpha(this.theme.palette.accent, 0.42), offsetX: 0, offsetY: 0 }
          )
      }

      Row() {
        Column({ space: 2 }) {
          Stack({ alignContent: Alignment.TopEnd }) {
            Stack({ alignContent: Alignment.Center }) {
              LindoIcon({
                name: this.resolvedIconName(item, item.key === this.activeKey),
                sizeVp: 20,
                color: item.key === this.activeKey
                  ? this.theme.palette.accent
                  : lindoWithAlpha(this.theme.palette.surface.inkSecondary, 0.85)
              })
            }
            .width(26)
            .height(22)

            if (item.badgeCount !== undefined && item.badgeCount > 0) {
              Row() {
                this.unreadCountPill(item.badgeCount);
              }
              .offset({ x: 8, y: -4 })
            } else if (item.badgeDot === true) {
              Row() {
                this.unreadAccentDot();
              }
              .offset({ x: 3, y: -2 })
            }
          }
          .width(26)
          .height(22)

          Text(item.label)
            .fontColor(
              item.key === this.activeKey
                ? this.theme.palette.accent
                : lindoWithAlpha(this.theme.palette.surface.inkSecondary, 0.85)
            )
            .fontSize(lindoChromeFp(10.5, this.theme))
            .fontWeight(FontWeight.Medium)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width(54)
        .height(46)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .borderRadius(this.theme.palette.isLightweight ? 8 : 11)
        .backgroundColor(
          item.key === this.activeKey
            ? (this.theme.palette.isLightweight
              ? this.theme.palette.surface.selectedRowBg
              : lindoWithAlpha(this.theme.palette.accent, 0.09))
            : Color.Transparent
        )
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .constraintSize({ minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET, minHeight: 52 })
    .opacity(item.isDisabled === true ? 0.42 : 1.0)
    .enabled(item.isDisabled !== true)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(this.itemA11yLabel(item, item.key === this.activeKey))
    .onClick(() => {
      if (item.isDisabled !== true && this.onSelect !== undefined) {
        this.onSelect(item.key);
      }
    })
  }

  @Builder
  private sidebarItemRow(item: LindoSideRailItem): void {
    Stack({ alignContent: Alignment.Start }) {
      if (item.key === this.activeKey) {
        Row()
          .width(3)
          .height(22)
          .borderRadius({ topRight: 99, bottomRight: 99 })
          .backgroundColor(this.theme.palette.accent)
      }

      Row({ space: 10 }) {
        Stack({ alignContent: Alignment.TopEnd }) {
          LindoIcon({
            name: this.resolvedIconName(item, item.key === this.activeKey),
            sizeVp: 19,
            color: item.key === this.activeKey
              ? this.theme.palette.accent
              : this.theme.palette.surface.inkSecondary
          })
          if (this.collapsed && item.badgeCount !== undefined && item.badgeCount > 0) {
            Row() {
              this.unreadCountPill(item.badgeCount);
            }
            .offset({ x: 8, y: -4 })
          } else if (this.collapsed && item.badgeDot === true) {
            Row() {
              this.unreadAccentDot();
            }
            .offset({ x: 3, y: -2 })
          }
        }
        .width(24)
        .height(24)

        if (!this.collapsed) {
          Text(item.label)
            .fontColor(
              item.key === this.activeKey
                ? this.theme.palette.accent
                : this.theme.palette.surface.inkPrimary
            )
            .fontSize(lindoChromeFp(13.5, this.theme))
            .fontWeight(item.key === this.activeKey ? FontWeight.Medium : FontWeight.Normal)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          if (item.badgeCount !== undefined && item.badgeCount > 0) {
            this.unreadCountPill(item.badgeCount);
          } else if (item.badgeDot === true) {
            this.unreadAccentDot();
          }
        }
      }
      .width('100%')
      .constraintSize({
        minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
        minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
      })
      .justifyContent(this.collapsed ? FlexAlign.Center : FlexAlign.Start)
      .alignItems(VerticalAlign.Center)
      .padding({ left: this.collapsed ? 4 : 12, right: this.collapsed ? 4 : 10 })
    }
    .width('100%')
    .borderRadius(lindoRadiusVp('sm', this.theme))
    .backgroundColor(
      item.key === this.activeKey
        ? (this.theme.palette.isLightweight
          ? this.theme.palette.surface.selectedRowBg
          : lindoWithAlpha(this.theme.palette.accent, 0.09))
        : Color.Transparent
    )
    .opacity(item.isDisabled === true ? 0.42 : 1.0)
    .enabled(item.isDisabled !== true)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(this.itemA11yLabel(item, item.key === this.activeKey))
    .onClick(() => {
      if (item.isDisabled !== true && this.onSelect !== undefined) {
        this.onSelect(item.key);
      }
    })
  }

  @Builder
  private primaryActionButton(): void {
    if (this.isRailMode()) {
      Column({ space: 4 }) {
        Stack({ alignContent: Alignment.Center }) {
          LindoIcon({
            name: this.primaryActionIcon.length > 0 ? this.primaryActionIcon : 'Plus',
            sizeVp: 18,
            color: this.theme.palette.accent
          })
        }
        .width(36)
        .height(36)
        .borderRadius(this.theme.palette.isLightweight ? 8 : lindoRadiusVp('pill', this.theme))
        .backgroundColor(this.theme.palette.surface.tonalPill)
        .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })

        if (this.primaryActionLabel.length > 0) {
          Text(this.primaryActionLabel)
            .fontColor(this.theme.palette.surface.inkSecondary)
            .fontSize(lindoChromeFp(10.5, this.theme))
            .fontWeight(FontWeight.Medium)
            .maxLines(1)
        }
      }
      .width(54)
      .constraintSize({ minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET, minHeight: 54 })
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .padding({ top: 4, bottom: 4 })
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityText(this.primaryActionLabel.length > 0 ? this.primaryActionLabel : '发布')
      .onClick(() => {
        if (this.onPrimaryAction !== undefined) {
          this.onPrimaryAction();
        }
      })
    } else {
      Row({ space: 8 }) {
        Stack({ alignContent: Alignment.Center }) {
          LindoIcon({
            name: this.primaryActionIcon.length > 0 ? this.primaryActionIcon : 'Plus',
            sizeVp: 18,
            color: this.theme.palette.accent
          })
        }
        .width(32)
        .height(32)
        .borderRadius(this.theme.palette.isLightweight ? 8 : lindoRadiusVp('pill', this.theme))
        .backgroundColor(this.theme.palette.surface.tonalPill)
        .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })

        if (!this.collapsed && this.primaryActionLabel.length > 0) {
          Text(this.primaryActionLabel)
            .fontColor(this.theme.palette.surface.inkPrimary)
            .fontSize(lindoChromeFp(13, this.theme))
            .fontWeight(FontWeight.Medium)
            .maxLines(1)
        }
      }
      .width('100%')
      .constraintSize({ minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET, minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
      .justifyContent(this.collapsed ? FlexAlign.Center : FlexAlign.Start)
      .alignItems(VerticalAlign.Center)
      .padding({ left: this.collapsed ? 4 : 10, right: this.collapsed ? 4 : 10 })
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityText(this.primaryActionLabel.length > 0 ? this.primaryActionLabel : '发布')
      .onClick(() => {
        if (this.onPrimaryAction !== undefined) {
          this.onPrimaryAction();
        }
      })
    }
  }

  build() {
    Row({ space: 0 }) {
      Column({ space: this.isRailMode() ? 4 : 4 }) {
        if (this.isRailMode()) {
          if (this.hasHeader) {
            Column() {
              this.headerSlot();
            }
            .width('100%')
            .padding({ top: 10, bottom: 4 })
            .alignItems(HorizontalAlign.Center)
          }
        } else if ((this.hasHeader && !this.collapsed) || this.onToggleCollapse !== undefined) {
          Row({ space: 4 }) {
            if (this.hasHeader && !this.collapsed) {
              Row() {
                this.headerSlot();
              }
              .layoutWeight(1)
              .alignItems(VerticalAlign.Center)
            }
            if (this.onToggleCollapse !== undefined) {
              LindoIconButton({
                iconName: this.collapsed ? 'ChevronRight' : 'ChevronLeft',
                label: this.collapsed ? '展开侧栏' : '收起侧栏',
                buttonSize: 'sm',
                onAction: this.onToggleCollapse
              })
            }
          }
          .width('100%')
          .justifyContent(this.collapsed ? FlexAlign.Center : FlexAlign.SpaceBetween)
          .alignItems(VerticalAlign.Center)
          .padding({ left: 6, right: 6, top: 6, bottom: 4 })

          LindoDivider({ soft: true })
        }

        Scroll() {
          Column({ space: this.isRailMode() ? 2 : 4 }) {
            ForEach(this.items, (item: LindoSideRailItem) => {
              if (this.isRailMode()) {
                this.railItemTile(item);
              } else {
                this.sidebarItemRow(item);
              }
            }, (item: LindoSideRailItem) => item.key)

            if (this.showPrimaryAction()) {
              Row() {
                this.primaryActionButton();
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: 6, bottom: 4 })
            }
          }
          .width('100%')
          .padding(
            this.isRailMode()
              ? { top: 6, bottom: 6 }
              : { left: 6, right: 6, top: 6, bottom: 6 }
          )
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)

        if (this.hasFooter) {
          if (this.isRailMode()) {
            Row()
              .width(20)
              .height(LindoMetrics.HAIRLINE)
              .backgroundColor(this.theme.palette.surface.hairline)
              .margin({ top: 2, bottom: 2 })
          } else {
            LindoDivider({ soft: true })
          }
          Column() {
            this.footerSlot();
          }
          .width('100%')
          .padding({ left: 6, right: 6, top: 6, bottom: 10 })
          .alignItems(HorizontalAlign.Center)
        }
      }
      .width(this.isRailMode() ? 72 : (this.collapsed ? 60 : 188))
      .height('100%')
      .backgroundColor(this.theme.palette.surface.navBarSurface)

      LindoDivider({ orientation: 'vertical' })

      if (this.flyoutOpen && this.hasFlyoutContent) {
        Column({ space: 0 }) {
          if (this.onCloseFlyout !== undefined) {
            Row() {
              Row().layoutWeight(1)
              LindoIconButton({
                iconName: 'Close',
                label: '关闭飞出抽屉',
                buttonSize: 'sm',
                onAction: this.onCloseFlyout
              })
            }
            .width('100%')
            .padding({ left: 10, right: 6, top: 4, bottom: 4 })
            LindoDivider({ soft: true })
          }

          Column() {
            this.flyoutContent();
          }
          .width('100%')
          .layoutWeight(1)
        }
        .width(260)
        .height('100%')
        .backgroundColor(this.theme.palette.surface.elevatedSurface)

        LindoDivider({ orientation: 'vertical' })
      }
    }
    .height('100%')
    .accessibilityText(this.ariaLabel)
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
