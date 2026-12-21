import { LinDoCopy } from '../core/copy/LinDoCopy';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette } from '../core/theme/LinDoPalette';
import { LinDoBrandWordmark } from '../ui/LinDoBrand';
import { LinDoEmptyState, LinDoLoadingIndicator } from '../ui/LinDoMascot';
import { AppIconArtworkKey } from '../ui/LinDoAppIcon';

@Component
export struct LinDoMascotMark {
  @Prop sizeVp: number = 34;
  @Prop useHappyExpr: boolean = true;

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Image($r('app.media.lindo_mark'))
        .width(this.sizeVp)
        .height(this.sizeVp)
        .objectFit(ImageFit.Contain)
      if (this.useHappyExpr) {
        Image($r('app.media.mascot_expr_happy'))
          .width(this.sizeVp)
          .height(this.sizeVp)
          .objectFit(ImageFit.Contain)
      }
    }
    .width(this.sizeVp)
    .height(this.sizeVp)
  }
}

@Component
export struct LinDoWordmark {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop fontSizeVp: number = 24.5;
  @Prop showIcon: boolean = true;
  @Prop iconSizeVp: number = 35;
  @Prop showMotto: boolean = true;
  @Prop useHappyExpr: boolean = true;
  @Prop appIconArtwork: AppIconArtworkKey = 'happy';

  build() {
    LinDoBrandWordmark({
      palette: this.palette,
      fontSizeVp: this.fontSizeVp,
      showIcon: this.showIcon,
      iconSizeVp: this.iconSizeVp,
      showMotto: this.showMotto,
      appIconArtwork: this.useHappyExpr ? this.appIconArtwork : 'classic'
    })
  }
}

@Component
export struct LinDoStatePlaceholder {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop title: string = LinDoCopy.EMPTY_CONTENT;
  @Prop subtitle: string = '';
  @Prop showMascot: boolean = false;
  @Prop isLoading: boolean = false;
  @Prop primaryActionLabel: string = '';
  @Prop secondaryActionLabel: string = '';
  onPrimaryAction: () => void = () => {};
  onSecondaryAction: () => void = () => {};

  build() {
    Column({ space: 10 }) {
      if (this.isLoading) {
        LinDoLoadingIndicator({
          label: this.title,
          palette: this.palette,
          enableAnimations: true,
          compact: false
        })
      } else if (this.showMascot) {
        LinDoEmptyState({
          message: this.title,
          actionLabel: this.primaryActionLabel,
          showMascot: true,
          palette: this.palette,
          enableAnimations: true,
          onAction: () => {
            this.onPrimaryAction();
          }
        })
      } else {
        Text(this.title)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.inkPrimary)
          .textAlign(TextAlign.Center)
      }

      if (this.subtitle.length > 0) {
        Text(this.subtitle)
          .fontSize(13.5)
          .fontColor(this.palette.inkSecondary)
          .textAlign(TextAlign.Center)
          .lineHeight(20)
          .constraintSize({ maxWidth: 300 })
      }

      if (!this.isLoading && (!this.showMascot || this.secondaryActionLabel.length > 0)) {
        Row({ space: 10 }) {
          if (!this.showMascot && this.primaryActionLabel.length > 0) {
            Button(this.primaryActionLabel)
              .type(ButtonType.Capsule)
              .backgroundColor(this.palette.publishBtnBg)
              .fontColor(this.palette.publishBtnContent)
              .fontSize(14)
              .height(40)
              .padding({ left: 20, right: 20 })
              .onClick(() => {
                this.onPrimaryAction();
              })
          }
          if (this.secondaryActionLabel.length > 0) {
            Button(this.secondaryActionLabel)
              .type(ButtonType.Capsule)
              .backgroundColor(this.palette.tonalPill)
              .fontColor(this.palette.onTonalPill)
              .fontSize(14)
              .height(40)
              .padding({ left: 20, right: 20 })
              .onClick(() => {
                this.onSecondaryAction();
              })
          }
        }
        .margin({ top: 4 })
      }
    }
    .width('100%')
    .padding({ left: 24, right: 24, top: 36, bottom: 36 })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }
}
