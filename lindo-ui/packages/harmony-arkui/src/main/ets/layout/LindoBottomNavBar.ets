// Lindo UI HarmonyOS NEXT — L3 Layout: LindoBottomNavBar (LD-BOTTOM-NAV, 1:1 parity with Android Compose & FloatingBottomNav)
import { LindoMetrics, LindoTokens } from '../tokens/LindoTokens';
import {
  formatLindoBadgeCount,
  sliceLindoBottomNavItems
} from '../foundations/LindoExtensibility';
import { LindoDivider, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoChromeFp,
  lindoRadiusVp,
  LindoThemeState,
  lindoWithAlpha
} from '../foundations/LindoTheme';
import { LindoFloatingGlassBar } from './LindoNavigation';

export interface LindoBottomNavItem {
  readonly key: string;
  readonly label: string;
  readonly icon: string;
  readonly selectedIcon?: string;
  readonly badgeCount?: number;
  readonly badgeDot?: boolean;
  readonly isDisabled?: boolean;
  readonly disabled?: boolean;
}

export interface LindoBottomNavCenterAction {
  readonly label: string;
  readonly icon?: string;
  readonly onAction: () => void;
}

/**
 * LD-BOTTOM-NAV: Authentic Lindo mobile bottom navigation bar (<= 5 destinations + optional center action).
 * - Floating glass capsule (`maxWidth: 432`, outer horizontal margin `24vp`) with shared spring sliding
 *   translucent selection pill and pure `去底色块` center `+` action (`22vp` accent + bold `10.5fp` label).
 * - Unified crimson unread badge (`semantic.unreadDot` + `LindoTokens.ON_DARK_INK`) + `7vp` accent dot.
 * - Lightweight / flat mode docks full-width on `surface.canvas` + `0.5vp` top hairline (`0vp` radius).
 */
@Component
export struct LindoBottomNavBar {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop items: LindoBottomNavItem[] = [];
  @Prop activeKey: string = '';
  @Prop lightweightFlat: boolean = false;
  @Prop ariaLabel: string = '主导航';
  @Prop testId: string = '';
  centerAction?: LindoBottomNavCenterAction = undefined;
  onSelect?: (key: string) => void = undefined;

  @State private trackWidthVp: number = 0;

  private useFlatMode(): boolean {
    return this.lightweightFlat || this.theme.palette.isLightweight;
  }

  private cappedItems(): LindoBottomNavItem[] {
    return sliceLindoBottomNavItems(this.items);
  }

  private splitIndex(): number {
    const visible: LindoBottomNavItem[] = this.cappedItems();
    return Math.floor(visible.length / 2);
  }

  private leadingItems(): LindoBottomNavItem[] {
    const visible: LindoBottomNavItem[] = this.cappedItems();
    if (this.centerAction === undefined) {
      return visible;
    }
    return visible.slice(0, this.splitIndex());
  }

  private trailingItems(): LindoBottomNavItem[] {
    const visible: LindoBottomNavItem[] = this.cappedItems();
    if (this.centerAction === undefined) {
      return [];
    }
    return visible.slice(this.splitIndex());
  }

  private totalSlotCount(): number {
    return this.cappedItems().length + (this.centerAction !== undefined ? 1 : 0);
  }

  private activeSlotIndex(): number {
    const leading: LindoBottomNavItem[] = this.leadingItems();
    for (let i: number = 0; i < leading.length; i++) {
      if (leading[i].key === this.activeKey) {
        return i;
      }
    }
    const trailing: LindoBottomNavItem[] = this.trailingItems();
    const offset: number = leading.length + (this.centerAction !== undefined ? 1 : 0);
    for (let i: number = 0; i < trailing.length; i++) {
      if (trailing[i].key === this.activeKey) {
        return offset + i;
      }
    }
    return -1;
  }

  private slotWidthVp(): number {
    const count: number = this.totalSlotCount();
    if (count <= 0 || this.trackWidthVp <= 0) {
      return 0;
    }
    return this.trackWidthVp / count;
  }

  private isItemDisabled(item: LindoBottomNavItem): boolean {
    return item.isDisabled === true || item.disabled === true;
  }

  private itemIconName(item: LindoBottomNavItem, selected: boolean): string {
    if (selected && item.selectedIcon !== undefined && item.selectedIcon.length > 0) {
      return item.selectedIcon;
    }
    return item.icon;
  }

  private itemA11yText(item: LindoBottomNavItem, selected: boolean): string {
    const count: number = item.badgeCount ?? 0;
    const status: string = selected ? '已选中' : '';
    if (count > 0) {
      return `${item.label}，${formatLindoBadgeCount(count)} 条未读${status.length > 0 ? `，${status}` : ''}`;
    }
    if (item.badgeDot === true) {
      return `${item.label}，有新动态${status.length > 0 ? `，${status}` : ''}`;
    }
    return status.length > 0 ? `${item.label}，${status}` : item.label;
  }

  @Builder
  private navTabButton(item: LindoBottomNavItem): void {
    Column({ space: 2 }) {
      Stack({ alignContent: Alignment.TopEnd }) {
        Stack({ alignContent: Alignment.Center }) {
          LindoIcon({
            name: this.itemIconName(item, item.key === this.activeKey),
            sizeVp: 20,
            color: item.key === this.activeKey
              ? this.theme.palette.accent
              : this.theme.palette.surface.inkSecondary
          })
        }
        .width(34)
        .height(26)

        if (item.badgeCount !== undefined && item.badgeCount > 0) {
          Row() {
            Text(formatLindoBadgeCount(item.badgeCount))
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
          .offset({ x: 6, y: -3 })
        } else if (item.badgeDot === true) {
          Row()
            .width(7)
            .height(7)
            .borderRadius(lindoRadiusVp('pill', this.theme))
            .backgroundColor(this.theme.palette.accent)
            .offset({ x: 2, y: -1 })
        }
      }
      .width(34)
      .height(26)

      Text(item.label)
        .fontColor(
          item.key === this.activeKey
            ? this.theme.palette.accent
            : this.theme.palette.surface.inkSecondary
        )
        .fontSize(lindoChromeFp(10.5, this.theme))
        .fontWeight(item.key === this.activeKey ? FontWeight.Bold : FontWeight.Medium)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .layoutWeight(1)
    .constraintSize({
      minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
      minHeight: 49
    })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .padding({ left: 2, right: 2, top: 4, bottom: 4 })
    .opacity(this.isItemDisabled(item) ? 0.4 : 1.0)
    .enabled(!this.isItemDisabled(item))
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(this.itemA11yText(item, item.key === this.activeKey))
    .onClick(() => {
      if (!this.isItemDisabled(item) && this.onSelect !== undefined) {
        this.onSelect(item.key);
      }
    })
  }

  @Builder
  private centerActionButton(): void {
    if (this.centerAction !== undefined) {
      // 去底色块: pure accent Plus (22vp) + bold 10.5fp accent label, ZERO solid background block
      Column({ space: 2 }) {
        Stack({ alignContent: Alignment.Center }) {
          LindoIcon({
            name: (this.centerAction.icon !== undefined && this.centerAction.icon.length > 0)
              ? this.centerAction.icon
              : 'Plus',
            sizeVp: 22,
            color: this.theme.palette.accent
          })
        }
        .width(34)
        .height(26)

        Text(this.centerAction.label)
          .fontColor(this.theme.palette.accent)
          .fontSize(lindoChromeFp(10.5, this.theme))
          .fontWeight(FontWeight.Bold)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .constraintSize({
        minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
        minHeight: 49
      })
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .padding({ left: 2, right: 2, top: 4, bottom: 4 })
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityText(this.centerAction.label)
      .onClick(() => {
        if (this.centerAction !== undefined) {
          this.centerAction.onAction();
        }
      })
    }
  }

  @Builder
  private navItemsTrack(): void {
    Stack({ alignContent: Alignment.Start }) {
      // Shared spring sliding selection pill behind tabs (floating glass mode only)
      if (!this.useFlatMode() && this.activeSlotIndex() >= 0 && this.slotWidthVp() > 0) {
        Row()
          .width(this.slotWidthVp())
          .height(49)
          .borderRadius(lindoRadiusVp('pill', this.theme))
          .linearGradient({
            direction: GradientDirection.Bottom,
            colors: this.theme.palette.isDark
              ? [
                  [lindoWithAlpha(this.theme.palette.accent, 0.10), 0],
                  [lindoWithAlpha(this.theme.palette.accent, 0.045), 1]
                ]
              : [
                  [lindoWithAlpha(this.theme.palette.activeChipBg, 0.85), 0],
                  [lindoWithAlpha(this.theme.palette.activeChipBg, 0.50), 1]
                ]
          })
          .border({
            width: 0.6,
            color: lindoWithAlpha(
              this.theme.palette.isDark ? LindoTokens.ON_DARK_INK : this.theme.palette.accent,
              this.theme.palette.isDark ? 0.14 : 0.22
            )
          })
          .translate({
            x: Math.round(this.activeSlotIndex() * this.slotWidthVp()),
            y: 0
          })
          .animation(
            this.theme.reduceMotion
              ? undefined
              : { duration: 240, curve: Curve.FastOutSlowIn }
          )
          .hitTestBehavior(HitTestMode.None)
      }

      Row({ space: 0 }) {
        ForEach(this.leadingItems(), (item: LindoBottomNavItem) => {
          this.navTabButton(item);
        }, (item: LindoBottomNavItem) => item.key)

        if (this.centerAction !== undefined) {
          this.centerActionButton();
        }

        ForEach(this.trailingItems(), (item: LindoBottomNavItem) => {
          this.navTabButton(item);
        }, (item: LindoBottomNavItem) => item.key)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .onAreaChange((_oldA: Area, newA: Area) => {
      const w: number = Number(newA.width);
      if (Number.isFinite(w) && w > 0 && Math.abs(w - this.trackWidthVp) > 0.5) {
        this.trackWidthVp = w;
      }
    })
  }

  @Builder
  private paddedNavTrack(): void {
    Row() {
      this.navItemsTrack();
    }
    .width('100%')
    .padding(4)
  }

  build() {
    if (this.useFlatMode()) {
      Column() {
        LindoDivider({ soft: true })
        Row() {
          this.navItemsTrack();
        }
        .width('100%')
        .padding({ left: 4, right: 4, top: 4, bottom: 4 })
      }
      .width('100%')
      .backgroundColor(this.theme.palette.surface.canvas)
      .accessibilityText(this.ariaLabel)
      .id(this.testId.length > 0 ? this.testId : undefined)
    } else {
      Row() {
        Column() {
          LindoFloatingGlassBar({
            compactPadding: true,
            content: () => {
              this.paddedNavTrack();
            }
          })
        }
        .width('100%')
        .constraintSize({ maxWidth: 432 })
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .padding({ left: 24, right: 24, top: 6, bottom: 6 })
      .accessibilityText(this.ariaLabel)
      .id(this.testId.length > 0 ? this.testId : undefined)
    }
  }
}
