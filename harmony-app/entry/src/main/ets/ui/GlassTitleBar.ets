import { LinDoPalette } from '../core/theme/LinDoPalette';
import { useImmersiveGlass } from '../core/theme/ImmersiveGlass';

// Navigation requires a numeric title height. Measure at the available width
// without pinning wrapped text, expanding filters or search to the last height.
@Component
struct TitleBody {
  @Prop dark: boolean;
  @BuilderParam content: () => void;
  onHeightChange: (height: number) => void = () => {};

  onMeasureSize(_self: GeometryInfo, children: Measurable[], constraint: ConstraintSizeOptions): SizeResult {
    return children[0].measure({ minWidth: constraint.maxWidth, maxWidth: constraint.maxWidth, minHeight: 0 });
  }

  onPlaceChildren(_self: GeometryInfo, children: Layoutable[], _constraint: ConstraintSizeOptions): void {
    children[0].layout({ x: 0, y: 0 });
  }

  build() {
    Column() {
      // Navigation evaluates its title builder in a separate theme scope.
      WithTheme({ colorMode: this.dark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT }) {
        this.content()
      }
    }
    .width('100%')
    .onAreaChange((_previous: Area, area: Area) => this.onHeightChange(Number(area.height)))
    .hitTestBehavior(HitTestMode.Transparent)
  }
}

@Component
export struct GlassTitleBar {
  @Prop palette: LinDoPalette;
  @Prop initialHeight: number;
  @Prop topInset: number = 0;
  @BuilderParam content: () => void;
  @State private measuredHeight: number = 0;

  @Builder
  private titleContent() {
    TitleBody({
      dark: this.palette.isDark,
      content: this.content,
      onHeightChange: (height: number) => {
        if (height > 0 && Math.abs(height - this.measuredHeight) > 0.5) {
          this.measuredHeight = height;
        }
      }
    })
  }

  build() {
    Column() {
      if (useImmersiveGlass(this.palette.isLightweight)) {
        WithTheme({ colorMode: this.palette.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT }) {
          Navigation() {}
            .mode(NavigationMode.Stack)
            .hideBackButton(true)
            .hideToolBar(true)
            .title({ builder: this.titleContent, height: this.measuredHeight || this.initialHeight },
              { barStyle: BarStyle.STACK, backgroundColor: Color.Transparent, backgroundBlurStyle: BlurStyle.NONE })
            .width('100%')
            .height(this.measuredHeight || this.initialHeight)
            .backgroundColor(Color.Transparent)
            .hitTestBehavior(HitTestMode.Transparent)
        }
      } else {
        this.content()
      }
    }
    .width('100%')
    .padding({ top: this.topInset })
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
