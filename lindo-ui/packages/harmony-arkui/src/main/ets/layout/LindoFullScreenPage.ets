// Lindo UI HarmonyOS NEXT — L3 Layout: LindoFullScreenPage (LD-FULLSCREEN-PAGE, 1:1 parity with Android Compose)
import { LindoDivider } from '../foundations/LindoFoundations';
import { LindoThemeState } from '../foundations/LindoTheme';
import { LindoPageTopBar } from './LindoPageChrome';

@Builder
function emptyFullScreenSlot(): void {
}

/**
 * LD-FULLSCREEN-PAGE: Canonical full-screen sub-page shell unifying safe-area insets,
 * top bar / back navigation, keyboard/IME bottom avoidance, and optional sticky footer.
 */
@Component
export struct LindoFullScreenPage {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop backLabel: string = '返回';
  @Prop containerColor: string = '';
  @Prop imePadding: boolean = true;
  @Prop showTopBarDivider: boolean = true;
  @Prop topInsetVp: number = 0;
  @Prop bottomInsetVp: number = 0;
  @Prop keyboardHeightVp: number = 0;
  @Prop hasTopBar: boolean = false;
  @Prop hasTopBarTrailing: boolean = false;
  @Prop hasFooter: boolean = false;
  @Prop testId: string = '';
  @BuilderParam topBar: () => void = emptyFullScreenSlot;
  @BuilderParam topBarTrailing: () => void = emptyFullScreenSlot;
  @BuilderParam footer: () => void = emptyFullScreenSlot;
  @BuilderParam content: () => void = emptyFullScreenSlot;
  onBack?: () => void = undefined;

  private resolvedBg(): string {
    return this.containerColor.length > 0
      ? this.containerColor
      : this.theme.palette.surface.canvas;
  }

  private shouldShowDefaultTopBar(): boolean {
    return !this.hasTopBar && (this.title.length > 0 || this.onBack !== undefined || this.hasTopBarTrailing);
  }

  private resolvedBottomAvoidVp(): number {
    if (this.imePadding && this.keyboardHeightVp > 0) {
      return this.keyboardHeightVp;
    }
    return Math.max(0, this.bottomInsetVp);
  }

  build() {
    Column() {
      if (this.topInsetVp > 0) {
        Row()
          .width('100%')
          .height(this.topInsetVp)
      }

      if (this.hasTopBar) {
        this.topBar();
      } else if (this.shouldShowDefaultTopBar()) {
        LindoPageTopBar({
          title: this.title,
          subtitle: this.subtitle,
          backLabel: this.backLabel,
          showDivider: this.showTopBarDivider,
          hasTrailing: this.hasTopBarTrailing,
          trailing: () => {
            if (this.hasTopBarTrailing) {
              this.topBarTrailing();
            }
          },
          onBack: this.onBack
        })
      }

      Column() {
        this.content();
      }
      .width('100%')
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.hasFooter) {
        LindoDivider({ soft: true })
        Column() {
          this.footer();
        }
        .width('100%')
        .padding({ bottom: this.resolvedBottomAvoidVp() })
      } else if (this.resolvedBottomAvoidVp() > 0) {
        Row()
          .width('100%')
          .height(this.resolvedBottomAvoidVp())
      }
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(this.resolvedBg())
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
