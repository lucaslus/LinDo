import { deviceInfo } from '@kit.BasicServicesKit';
import { LinDoPalette } from '../core/theme/LinDoPalette';
import { TitleGlass, useImmersiveGlass } from '../core/theme/ImmersiveGlass';

// Layer this behind the controls in a Stack. The foreground sets its own size
// and layout. This surface never participates in their input or accessibility.
@Component
export struct GlassTitleBar {
  @Prop palette: LinDoPalette;
  @Prop heightVp: number;
  @Prop surfaceColor: ResourceColor;
  @Prop surfaceBorder: BorderOptions = {};
  @Prop surfaceShadow: ShadowOptions | undefined = undefined;
  @Prop radius: number = 0;

  @Builder
  private surface() {
    Row()
      .width('100%')
      .height(this.heightVp)
      .borderRadius(this.radius)
      .hitTestBehavior(HitTestMode.None)
      .attributeModifier(new TitleGlass(this.palette, this.surfaceColor, this.surfaceBorder, this.surfaceShadow, false, true))
  }

  build() {
    Column() {
      if (useImmersiveGlass(this.palette.isLightweight)) {
        if (deviceInfo.apiAvailable('26.0.0')) {
          Stack() {
            WithTheme({ colorMode: this.palette.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT }) {
              Navigation() {}
                .mode(NavigationMode.Stack)
                .hideBackButton(true)
                .hideToolBar(true)
                .title({ builder: this.surface, height: this.heightVp },
                  { barStyle: BarStyle.STACK, backgroundColor: Color.Transparent, backgroundBlurStyle: BlurStyle.NONE })
                .width('100%')
                .height(this.heightVp)
                .backgroundColor(Color.Transparent)
                .hitTestBehavior(HitTestMode.None)
            }
          }
          .width('100%')
          .height(this.heightVp)
          .focusable(false)
          .hitTestBehavior(HitTestMode.BLOCK_DESCENDANTS)
        } else {
          this.surface()
        }
      } else {
        this.surface()
      }
    }
    .width('100%')
    .height(this.heightVp)
    .borderRadius(this.radius)
    .clip(this.radius > 0)
    .position({ x: 0, y: 0 })
    .hitTestBehavior(HitTestMode.None)
    .accessibilityLevel('no-hide-descendants')
  }
}
