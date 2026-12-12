import { DEFAULT_LIGHT_PALETTE, LinDoPalette } from '../core/theme/LinDoPalette';
import { LinDoIcon } from './components/LinDoIcons';
import { LinDoWaveDots } from './LinDoMascot';

/**
 * 安静型「加载更早楼层」控件（1:1 对齐 Android `EarlierRepliesControl.kt`）：
 * - 平时 idle 时不占任何高度 (`0vp`)；
 * - 仅在加载中、需要站点验证或加载失败时以居中轻量文本按钮显现。
 */
@Component
export struct EarlierRepliesControl {
  @Prop remainingCount: number = 0;
  @Prop loadingEarlier: boolean = false;
  @Prop errorMessage: string = '';
  @Prop needsVerification: boolean = false;
  @Prop enabledControl: boolean = true;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop enableAnimations: boolean = true;
  onRetry: () => void = () => {};
  onVerify: () => void = () => {};

  private shouldRender(): boolean {
    return this.loadingEarlier || this.errorMessage.trim().length > 0 || this.needsVerification;
  }

  private controlLabel(): string {
    if (this.loadingEarlier) {
      return '正在加载更早回复…';
    }
    if (this.needsVerification) {
      return '验证后继续';
    }
    return '加载未完成，重试';
  }

  build() {
    if (this.shouldRender()) {
      Row() {
        Row({ space: 6 }) {
          if (this.loadingEarlier) {
            LinDoWaveDots({
              colorHex: this.palette.inkSecondary,
              dotSizeVp: 3.5,
              enableAnimations: this.enableAnimations
            })
          } else {
            LinDoIcon({ name: 'ChevronUp', sizeVp: 16, color: this.palette.inkSecondary })
          }
          Text(this.controlLabel())
            .fontSize(13)
            .fontColor(this.palette.inkSecondary)
        }
        .constraintSize({ minHeight: 44 })
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .borderRadius(999)
        .alignItems(VerticalAlign.Center)
        .opacity(this.enabledControl ? 1.0 : 0.55)
        .onClick(() => {
          if (!this.enabledControl || this.loadingEarlier) {
            return;
          }
          if (this.needsVerification) {
            this.onVerify();
          } else {
            this.onRetry();
          }
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 4, bottom: 4 })
      .justifyContent(FlexAlign.Center)
    }
  }
}
