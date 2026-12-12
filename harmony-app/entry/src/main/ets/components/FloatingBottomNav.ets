import { curves } from '@kit.ArkUI';
import { LinDoCopy } from '../core/copy/LinDoCopy';
import { MainTabKey } from '../core/model/LinuxDoModels';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import { DEFAULT_NAV_ORDER, NavigationItemKey } from '../ui/CommunityCustomization';
import { LinDoIcon } from '../ui/components/LinDoIcons';
import { AppIconArtworkKey, LinDoIconArtworkView } from '../ui/LinDoAppIcon';

@Component
struct BottomNavSlot {
  @Prop item: NavigationItemKey = 'HOME';
  @Prop selected: boolean = false;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop unreadCount: number = 0;
  @Prop chatUnread: boolean = false;
  @Prop hasUpdate: boolean = false;
  @Prop appIconArtwork: AppIconArtworkKey = 'happy';
  @Prop enableAnimations: boolean = true;
  onTap: () => void = () => {};

  private labelText(): string {
    switch (this.item) {
      case 'HOME':
        return LinDoCopy.TAB_HOME;
      case 'DISCOVER':
        return LinDoCopy.TAB_DISCOVER;
      case 'PUBLISH':
        return LinDoCopy.TAB_PUBLISH;
      case 'MESSAGES':
        return LinDoCopy.TAB_MESSAGES;
      case 'PROFILE':
        return LinDoCopy.TAB_PROFILE;
    }
  }

  private iconName(): string {
    if (this.item === 'DISCOVER') {
      return this.selected ? 'CompassSelected' : 'Compass';
    }
    if (this.item === 'MESSAGES') {
      return this.selected ? 'BellSelected' : 'Bell';
    }
    if (this.item === 'PROFILE') {
      return this.selected ? 'UserSelected' : 'User';
    }
    return this.selected ? 'HomeSelected' : 'Home';
  }

  private unreadBadgeText(): string {
    return this.unreadCount > 99 ? '99+' : this.unreadCount.toString();
  }

  private isSingleDigitBadge(): boolean {
    return this.unreadBadgeText().length === 1;
  }

  build() {
    if (this.item === 'PUBLISH') {
      Column({ space: 3 }) {
        Stack({ alignContent: Alignment.Center }) {
          LinDoIcon({
            name: 'Plus',
            sizeVp: 22,
            color: this.palette.tabIndicatorColor
          })
        }
        .width(34)
        .height(26)

        Text(LinDoCopy.TAB_PUBLISH)
          .fontSize(10.5)
          .lineHeight(12)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.tabIndicatorColor)
          .maxLines(1)
      }
      .width('100%')
      .height(50)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .borderRadius(25)
      .stateStyles({
        normal: {
          .opacity(1.0)
        },
        pressed: {
          .opacity(0.72)
        }
      })
      .onClick(() => {
        this.onTap();
      })
    } else {
      Column({ space: 3 }) {
        Stack({ alignContent: Alignment.TopEnd }) {
          Stack({ alignContent: Alignment.Center }) {
            if (this.item === 'HOME') {
              LinDoIconArtworkView({
                artwork: this.appIconArtwork,
                sizeVp: 26
              })
            } else {
              LinDoIcon({
                name: this.iconName(),
                sizeVp: 20,
                color: this.selected ? this.palette.brandGold : this.palette.inkSecondary
              })
            }
          }
          .width('100%')
          .height('100%')
          .opacity(this.item === 'HOME' ? (this.selected ? 1.0 : 0.84) : 1.0)
          .animation({
            duration: this.enableAnimations ? 180 : 0,
            curve: Curve.FastOutSlowIn
          })

          if (this.item === 'MESSAGES' && this.unreadCount > 0) {
            Stack({ alignContent: Alignment.Center }) {
              Text(this.unreadBadgeText())
                .fontSize(9)
                .lineHeight(9)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.onAccent)
                .maxLines(1)
            }
            .height(15)
            .constraintSize({ minWidth: this.isSingleDigitBadge() ? 15 : 19 })
            .padding({
              left: this.isSingleDigitBadge() ? 0 : 4,
              right: this.isSingleDigitBadge() ? 0 : 4
            })
            .borderRadius(7.5)
            .backgroundColor(this.palette.brandGold)
            .translate({ x: this.isSingleDigitBadge() ? -1 : 2, y: -2 })
          }

          if (this.item === 'MESSAGES' && this.chatUnread) {
            Row()
              .width(8)
              .height(8)
              .borderRadius(4)
              .backgroundColor('#EF4444')
              .position({ x: this.unreadCount > 0 ? 0 : 26, y: 0 })
          }

          if (this.item === 'PROFILE' && this.hasUpdate) {
            Row()
              .width(7)
              .height(7)
              .borderRadius(3.5)
              .backgroundColor(this.palette.brandGold)
              .translate({ x: -2, y: 0 })
          }
        }
        .width(34)
        .height(26)

        Text(this.labelText())
          .fontSize(10.5)
          .lineHeight(12)
          .fontWeight(this.selected ? 600 : FontWeight.Medium)
          .fontColor(this.selected ? this.palette.brandGold : this.palette.inkSecondary)
          .maxLines(1)
      }
      .width('100%')
      .height(50)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .borderRadius(25)
      .stateStyles({
        normal: {
          .opacity(1.0)
        },
        pressed: {
          .opacity(0.72)
        }
      })
      .onClick(() => {
        this.onTap();
      })
    }
  }
}

/**
 * 1:1 复刻 Android `GoogleM3NavigationBar`（5 槽位自适应排序、滑动选中胶囊、`chatUnread` 红点、`hasUpdate` 金点、宽屏右避让与当前 Tab 重按回顶）。
 */
@Component
export struct FloatingBottomNav {
  @Prop @Watch('syncIndicator') activeTab: MainTabKey = 'home';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop unreadCount: number = 0;
  @Prop chatUnread: boolean = false;
  @Prop hasUpdate: boolean = false;
  @Prop @Watch('syncIndicator') navOrder: NavigationItemKey[] = DEFAULT_NAV_ORDER;
  @Prop appIconArtwork: AppIconArtworkKey = 'happy';
  @Prop isWideSplit: boolean = false;
  @Prop trailingActionsWidthVp: number = 0;
  @Prop bottomAvoidVp: number = 0;
  @Prop enableAnimations: boolean = true;
  onSelectTab: (tab: MainTabKey) => void = () => {};
  onRetapActiveTab: (tab: MainTabKey) => void = () => {};
  onTapPublish: () => void = () => {};

  @State private dockInnerWidthVp: number = 0;
  @State private containerWidthVp: number = 0;
  @State private animatedSlotIndex: number = 0;

  aboutToAppear(): void {
    this.animatedSlotIndex = this.activeSlotIndex();
  }

  private navToTab(item: NavigationItemKey): MainTabKey {
    if (item === 'DISCOVER') {
      return 'discover';
    }
    if (item === 'MESSAGES') {
      return 'messages';
    }
    if (item === 'PROFILE') {
      return 'profile';
    }
    return 'home';
  }

  private tabToNav(tab: MainTabKey): NavigationItemKey {
    if (tab === 'discover') {
      return 'DISCOVER';
    }
    if (tab === 'messages') {
      return 'MESSAGES';
    }
    if (tab === 'profile') {
      return 'PROFILE';
    }
    return 'HOME';
  }

  private activeSlotIndex(): number {
    const target: NavigationItemKey = this.tabToNav(this.activeTab);
    for (let i = 0; i < this.navOrder.length; i++) {
      if (this.navOrder[i] === target) {
        return i;
      }
    }
    return 0;
  }

  private syncIndicator(): void {
    const nextIdx: number = this.activeSlotIndex();
    if (!this.enableAnimations || this.dockInnerWidthVp <= 0) {
      this.animatedSlotIndex = nextIdx;
      return;
    }
    try {
      this.getUIContext().animateTo({ curve: curves.springMotion(0.32, 0.9) }, () => {
        this.animatedSlotIndex = nextIdx;
      });
    } catch (_err) {
      this.animatedSlotIndex = nextIdx;
    }
  }

  private slotWidthVp(): number {
    if (this.dockInnerWidthVp <= 0 || this.navOrder.length === 0) {
      return 0;
    }
    return this.dockInnerWidthVp / this.navOrder.length;
  }

  private slidingPillOffsetX(): number {
    return this.animatedSlotIndex * this.slotWidthVp();
  }

  private isSlotSelected(item: NavigationItemKey): boolean {
    return item !== 'PUBLISH' && this.activeTab === this.navToTab(item);
  }

  private slidingGradientColors(): Array<[ResourceColor, number]> {
    if (this.palette.isDark) {
      return [
        [withHexAlpha(this.palette.brandGold, '1A'), 0],
        [withHexAlpha(this.palette.brandGold, '0C'), 1]
      ];
    }
    return [
      [withHexAlpha(this.palette.activeChipBg, 'D9'), 0],
      [withHexAlpha(this.palette.activeChipBg, '80'), 1]
    ];
  }

  private dockHorizontalPaddingVp(): number {
    return this.containerWidthVp > 0 && this.containerWidthVp < 360 ? 12 : 24;
  }

  private computedDockMaxWidth(): number {
    const hPad: number = this.dockHorizontalPaddingVp();
    if (this.containerWidthVp <= 0) {
      return 432;
    }
    const innerMax: number = Math.max(0, this.containerWidthVp - hPad * 2);
    const trailing: number = this.isWideSplit ? Math.max(0, this.trailingActionsWidthVp) : 0;
    const available: number = Math.max(240, innerMax - trailing);
    return Math.min(432, available);
  }

  private wideCollisionOffsetVp(): number {
    if (!this.isWideSplit || this.trailingActionsWidthVp <= 0 || this.containerWidthVp <= 0) {
      return 0;
    }
    const hPad: number = this.dockHorizontalPaddingVp();
    const innerMax: number = Math.max(0, this.containerWidthVp - hPad * 2);
    const available: number = Math.max(240, innerMax - this.trailingActionsWidthVp);
    const dockWidth: number = Math.min(432, available);
    const centeredStart: number = (innerMax - dockWidth) / 2;
    const targetStart: number = Math.max(0, Math.min(centeredStart, available - dockWidth));
    return targetStart - centeredStart;
  }

  private handleSlotTap(item: NavigationItemKey): void {
    if (item === 'PUBLISH') {
      this.onTapPublish();
      return;
    }
    const tab: MainTabKey = this.navToTab(item);
    if (tab === this.activeTab) {
      this.onRetapActiveTab(tab);
    }
    this.onSelectTab(tab);
  }

  build() {
    Row() {
      Stack({ alignContent: Alignment.Start }) {
        // 滑动玻璃选中胶囊
        if (this.slotWidthVp() > 0) {
          Row()
            .width(this.slotWidthVp())
            .height(50)
            .borderRadius(25)
            .linearGradient({
              direction: GradientDirection.Bottom,
              colors: this.slidingGradientColors()
            })
            .border({
              width: 0.6,
              color: this.palette.isDark ? '#28FFFFFF' : '#CCFFFFFF'
            })
            .shadow({
              radius: 4,
              color: this.palette.isDark ? '#33000000' : '#14000000',
              offsetX: 0,
              offsetY: 1
            })
            .translate({ x: this.slidingPillOffsetX(), y: 0 })
        }

        Row({ space: 0 }) {
          ForEach(this.navOrder, (item: NavigationItemKey) => {
            BottomNavSlot({
              item: item,
              selected: this.isSlotSelected(item),
              palette: this.palette,
              unreadCount: this.unreadCount,
              chatUnread: this.chatUnread,
              hasUpdate: this.hasUpdate,
              appIconArtwork: this.appIconArtwork,
              enableAnimations: this.enableAnimations,
              onTap: () => {
                this.handleSlotTap(item);
              }
            })
            .layoutWeight(1)
          }, (item: NavigationItemKey) => item)
        }
        .width('100%')
        .height(50)
        .onAreaChange((_oldA: Area, newA: Area) => {
          const w: number = Number(newA.width);
          if (w > 0 && Math.abs(w - this.dockInnerWidthVp) > 0.5) {
            this.dockInnerWidthVp = w;
            this.animatedSlotIndex = this.activeSlotIndex();
          }
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: this.computedDockMaxWidth() })
      .height(58)
      .padding({ left: 5, right: 5, top: 4, bottom: 4 })
      .borderRadius(29)
      .backgroundColor(this.palette.isDark ? '#C7101217' : '#CCFAFBFD')
      .backgroundBlurStyle(BlurStyle.Thin, { colorMode: this.palette.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT })
      .border({ width: 0.65, color: this.palette.isDark ? '#42969CA8' : '#294F5665' })
      .shadow({
        radius: 18,
        color: this.palette.isDark ? '#66000000' : '#1A0F172A',
        offsetX: 0,
        offsetY: 6
      })
      .translate({ x: this.wideCollisionOffsetVp(), y: 0 })
      .animation({
        duration: this.enableAnimations ? 220 : 0,
        curve: Curve.FastOutSlowIn
      })
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .padding({
      left: this.dockHorizontalPaddingVp(),
      right: this.dockHorizontalPaddingVp(),
      top: 6,
      bottom: this.bottomAvoidVp + 10
    })
    .onAreaChange((_oldA: Area, newA: Area) => {
      const w: number = Number(newA.width);
      if (w > 0 && Math.abs(w - this.containerWidthVp) > 0.5) {
        this.containerWidthVp = w;
      }
    })
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
