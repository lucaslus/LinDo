import { LinDoCopy } from '../core/copy/LinDoCopy';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette } from '../core/theme/LinDoPalette';
import { AppIconArtworkKey, LinDoIconArtworkView } from './LinDoAppIcon';

/**
 * 1:1 对齐 Android `LinDoBrand.kt` 中的 `LinDoBrandWordmark`：
 * `[Lindo 图标(35/36vp)] · 9vp · Lin(inkPrimary)do(#F59E0B) (24.5fp, 800, ls=0.4) · 7vp · 标语(10.8fp Medium)`
 */
@Component
export struct LinDoBrandWordmark {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop fontSizeVp: number = 24.5;
  @Prop showIcon: boolean = true;
  @Prop iconSizeVp: number = 35;
  @Prop showMotto: boolean = true;
  @Prop appIconArtwork: AppIconArtworkKey = 'lin_auto';

  private mottoColorHex(): string {
    return this.palette.isDark ? '#9CA3AF' : '#4F5665';
  }

  build() {
    Row({ space: 0 }) {
      if (this.showIcon) {
        LinDoIconArtworkView({
          artwork: this.palette.isLightweight ? 'official' : this.appIconArtwork,
          sizeVp: this.iconSizeVp,
          isDark: this.palette.isDark
        })
        Column().width(9)
      }

      Text() {
        Span(LinDoCopy.BRAND_WORD_LIN)
          .fontColor(this.palette.inkPrimary)
        Span(LinDoCopy.BRAND_WORD_DO)
          .fontColor('#F59E0B')
      }
      .fontSize(this.fontSizeVp)
      .fontWeight(800)
      .letterSpacing(0.4)
      .maxLines(1)

      if (this.showMotto) {
        Column().width(7)
        Text(LinDoCopy.SLOGAN_DOT)
          .fontSize(10.8)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.mottoColorHex())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }
    }
    .alignItems(VerticalAlign.Center)
  }
}
