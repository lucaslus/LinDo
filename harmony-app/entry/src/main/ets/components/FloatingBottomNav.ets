import { deviceInfo } from '@kit.BasicServicesKit';
import { immersiveMaterial, useImmersiveGlass } from '../core/theme/ImmersiveGlass';
import { curves } from '@kit.ArkUI';
import { LinDoCopy } from '../core/copy/LinDoCopy';
import { MainTabKey } from '../core/model/LinuxDoModels';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import { DEFAULT_NAV_ORDER, NavigationItemKey } from '../ui/CommunityCustomization';
import { LinDoIcon } from './LinDoIcon';
import { AppIconArtworkKey, LinDoIconArtworkView } from '../ui/LinDoAppIcon';
import { DOCK_BOTTOM_GAP_VP, FLAT_DOCK_HEIGHT_VP, FLOATING_DOCK_HEIGHT_VP, FLOATING_DOCK_TOP_GAP_VP } from '../ui/layout/LayoutMetrics';

@Component
struct BottomNavSlot {
  @Prop item: NavigationItemKey = 'HOME';
  @Prop selected: boolean = false;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop unreadCount: number = 0;
  @Prop hasUpdate: boolean = false;
  @Prop appIconArtwork: AppIconArtworkKey = 'lin_auto';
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
      .id('bottom_nav_' + this.item)
      .width('100%')
      .height(49)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .borderRadius(this.palette.isLightweight ? 0 : 25)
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
            if (this.item === 'HOME' && !this.palette.isLightweight) {
              LinDoIconArtworkView({
                artwork: this.appIconArtwork,
                sizeVp: 26,
                isDark: this.palette.isDark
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
          .opacity(this.item === 'HOME' && !this.palette.isLightweight ? (this.selected ? 1.0 : 0.84) : 1.0)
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
                .fontColor('#FFFFFF')
                .maxLines(1)
            }
            .height(15)
            .constraintSize({ minWidth: this.isSingleDigitBadge() ? 15 : 19 })
            .padding({
              left: this.isSingleDigitBadge() ? 0 : 4,
              right: this.isSingleDigitBadge() ? 0 : 4
            })
            .borderRadius(7.5)
            .backgroundColor('#D92D3F')
            .accessibilityText('消息未读 ' + this.unreadCount.toString() + ' 条')
            .translate({ x: this.isSingleDigitBadge() ? -1 : 2, y: -2 })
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
      .id('bottom_nav_' + this.item)
      .width('100%')
      .height(49)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .borderRadius(this.palette.isLightweight ? 0 : 25)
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
 * 1:1 复刻 Android `GoogleM3NavigationBar`（5 槽位自适应排序、滑动选中胶囊、消息角标、`hasUpdate` 金点、宽屏右避让与当前 Tab 重按回顶）。
 */
@Component
export struct FloatingBottomNav {
  @Prop @Watch('syncIndicator') activeTab: MainTabKey = 'home';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop unreadCount: number = 0;
  @Prop hasUpdate: boolean = false;
  @Prop @Watch('syncIndicator') navOrder: NavigationItemKey[] = DEFAULT_NAV_ORDER;
  @Prop appIconArtwork: AppIconArtworkKey = 'lin_auto';
  @Prop isWideSplit: boolean = false;
  @Prop trailingActionsWidthVp: number = 0;
  @Prop availableWidthVp: number = 0;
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
    return this.dockedFlat() ? 0 : 24;
  }

  private dockedFlat(): boolean {
    return this.palette.isLightweight && this.trailingActionsWidthVp === 0;
  }

  private computedDockMaxWidth(): number {
    const hostWidth: number = this.containerWidthVp > 0 ? this.containerWidthVp : (this.availableWidthVp > 0 ? this.availableWidthVp : 0);
    if (this.dockedFlat() && hostWidth > 0) {
      return hostWidth;
    }
    const hPad: number = this.dockHorizontalPaddingVp();
    if (hostWidth <= 0) {
      return 432;
    }
    const innerMax: number = Math.max(0, hostWidth - hPad * 2);
    const trailing: number = this.isWideSplit ? Math.max(0, this.trailingActionsWidthVp) : 0;
    const available: number = Math.max(0, innerMax - trailing);
    return Math.min(432, available);
  }

  private wideCollisionOffsetVp(): number {
    const hostWidth: number = this.containerWidthVp > 0 ? this.containerWidthVp : (this.availableWidthVp > 0 ? this.availableWidthVp : 0);
    if (!this.isWideSplit || this.trailingActionsWidthVp <= 0 || hostWidth <= 0) {
      return 0;
    }
    const hPad: number = this.dockHorizontalPaddingVp();
    const innerMax: number = Math.max(0, hostWidth - hPad * 2);
    const available: number = Math.max(0, innerMax - this.trailingActionsWidthVp);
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

  // Only the background is platform-specific. Keep gestures, selection and
  // accessibility on the same five buttons in every mode, including Publish.
  @Builder
  private nativeBackground() {
    if (deviceInfo.apiAvailable('26.0.0')) {
      Stack() {
        Tabs({ barPosition: BarPosition.End }) {
          TabContent() {}.tabBar('')
        }
        .vertical(false)
        .scrollable(false)
        .barOverlap(true)
        .barHeight(FLOATING_DOCK_HEIGHT_VP)
        .divider(null)
        .barFloatingStyle({
          barSideMargin: 0,
          barBottomMargin: 0,
          barWidth: { smallBarWidth: '100%', mediumBarWidth: '100%', largeBarWidth: '100%' },
          maskColor: Color.Transparent,
          systemMaterial: immersiveMaterial(this.palette, 'navigation')
        })
        .width('100%')
        .height(FLOATING_DOCK_HEIGHT_VP)
        .hitTestBehavior(HitTestMode.None)
        .accessibilityLevel('no-hide-descendants')
      }
      .width('100%')
      .height(FLOATING_DOCK_HEIGHT_VP)
      .borderRadius(this.dockedFlat() ? 0 : 29)
      .border(this.dockedFlat() ? { width: 0 } : {
        width: 0.65,
        color: this.palette.isDark ? '#42969CA8' : '#264F5665'
      })
      .shadow(this.dockedFlat() ? undefined : {
        radius: 14,
        color: this.palette.isDark ? '#4D000000' : '#140F172A',
        offsetX: 0,
        offsetY: 4
      })
      .focusable(false)
      .hitTestBehavior(HitTestMode.BLOCK_DESCENDANTS)
      .accessibilityLevel('no-hide-descendants')
    }
  }

  @Builder
  private classicBackground() {
    Row()
      .width('100%')
      .height('100%')
      .borderRadius(this.palette.isLightweight ? 0 : 29)
      .backgroundColor(this.palette.isLightweight ? this.palette.canvas : (this.palette.isDark ? '#8C14171F' : '#94FFFFFF'))
      .backgroundBlurStyle(this.palette.isLightweight ? BlurStyle.NONE : BlurStyle.Thin, { colorMode: this.palette.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT })
      .border({ width: this.palette.isLightweight ? 0 : 0.65, color: this.palette.isDark ? '#38FFFFFF' : '#260F172A' })
      .shadow({
        radius: this.palette.isLightweight ? 0 : 14,
        color: this.palette.isDark ? '#4D000000' : '#140F172A',
        offsetX: 0,
        offsetY: 4
      })
      .hitTestBehavior(HitTestMode.None)
  }

  @Builder
  private dockControls() {
    Stack({ alignContent: Alignment.Start }) {
      // 滑动玻璃选中胶囊
      if (!this.palette.isLightweight && this.slotWidthVp() > 0) {
        Row()
          .width(this.slotWidthVp())
          .height(49)
          .borderRadius(this.palette.isLightweight ? 0 : 25)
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
          .hitTestBehavior(HitTestMode.None)
      }

      Row({ space: 0 }) {
        ForEach(this.navOrder, (item: NavigationItemKey) => {
          BottomNavSlot({
            item: item,
            selected: this.isSlotSelected(item),
            palette: this.palette,
            unreadCount: this.unreadCount,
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
      .height(49)
      .onSizeChange((_oldS: SizeOptions, newS: SizeOptions) => {
        const w: number = Number(newS.width);
        if (Number.isFinite(w) && w > 0 && Math.abs(w - this.dockInnerWidthVp) > 0.5) {
          this.dockInnerWidthVp = w;
          this.animatedSlotIndex = this.activeSlotIndex();
        }
      })
    }
    .width('100%')
    .height(this.dockedFlat() ? FLAT_DOCK_HEIGHT_VP : FLOATING_DOCK_HEIGHT_VP)
    .padding({ left: this.dockedFlat() ? 4 : 5, right: this.dockedFlat() ? 4 : 5,
      top: this.dockedFlat() ? 5 : 4, bottom: this.dockedFlat() ? 5 : 4 })
  }

  build() {
    Row() {
      Stack() {
        if (useImmersiveGlass(this.palette.isLightweight)) {
          WithTheme({ colorMode: this.palette.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT }) {
            this.nativeBackground()
          }
        } else {
          this.classicBackground()
        }
        this.dockControls()
      }
      .width('100%')
      .constraintSize({ maxWidth: this.computedDockMaxWidth() })
      .height(this.dockedFlat() ? FLAT_DOCK_HEIGHT_VP : FLOATING_DOCK_HEIGHT_VP)
      .margin({ right: -2 * this.wideCollisionOffsetVp() })
      .id('main_navigation_dock')
      .animation({
        duration: this.enableAnimations ? 220 : 0,
        curve: Curve.FastOutSlowIn
      })
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(this.dockedFlat() ? this.palette.canvas : Color.Transparent)
    .border({ width: { top: this.dockedFlat() ? 0.5 : 0 }, color: this.palette.hairline })
    .padding({
      left: this.dockHorizontalPaddingVp(),
      right: this.dockHorizontalPaddingVp(),
      top: this.dockedFlat() ? 0 : FLOATING_DOCK_TOP_GAP_VP,
      bottom: this.bottomAvoidVp + (this.dockedFlat() ? 0 : DOCK_BOTTOM_GAP_VP)
    })
    .onSizeChange((_oldS: SizeOptions, newS: SizeOptions) => {
      const w: number = Number(newS.width);
      if (Number.isFinite(w) && w > 0 && Math.abs(w - this.containerWidthVp) > 0.5) {
        this.containerWidthVp = w;
      }
    })
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
