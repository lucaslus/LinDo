import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import { LinDoIcon } from '../components/LinDoIcon';
import { LinDoWaveDots } from './LinDoMascot';

/**
 * 安静型「加载更早楼层」行内控件（1:1 对齐 Android v1.1.61 `EarlierRepliesControl.kt`）：
 * - 平时 idle 和 loadingEarlier 时均不占任何行内高度 (`0vp`)，彻底消除加载态插入/消失引起的列表高度跳变；
 * - 仅在需要站点验证或加载失败时以居中轻量文本按钮显现；加载中由悬浮胶囊 `EarlierRepliesLoadingPill` 呈现。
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
    return !this.loadingEarlier && (this.errorMessage.trim().length > 0 || this.needsVerification);
  }

  private controlLabel(): string {
    if (this.needsVerification) {
      return '验证后继续';
    }
    return '加载未完成，重试';
  }

  build() {
    if (this.shouldRender()) {
      Row() {
        Row({ space: 6 }) {
          LinDoIcon({ name: 'ChevronUp', sizeVp: 16, color: this.palette.inkSecondary })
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

/**
 * 悬浮「加载中…」胶囊（140ms 防闪延迟，不占列表流高度，1:1 对齐 Android v1.1.61 `EarlierRepliesLoading`）。
 */
@Component
export struct EarlierRepliesLoadingPill {
  @Prop @Watch('onLoadingChanged') loadingEarlier: boolean = false;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop enableAnimations: boolean = true;

  @State private visiblePill: boolean = false;
  private showTimerId: number = -1;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.syncVisibility();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.clearShowTimer();
  }

  private clearShowTimer(): void {
    if (this.showTimerId >= 0) {
      clearTimeout(this.showTimerId);
      this.showTimerId = -1;
    }
  }

  private onLoadingChanged(): void {
    this.syncVisibility();
  }

  private syncVisibility(): void {
    this.clearShowTimer();
    if (!this.loadingEarlier) {
      this.visiblePill = false;
      return;
    }
    this.showTimerId = setTimeout(() => {
      this.showTimerId = -1;
      if (!this.disposed && this.loadingEarlier) {
        this.visiblePill = true;
      }
    }, 140);
  }

  build() {
    if (this.visiblePill) {
      Row({ space: 6 }) {
        LinDoWaveDots({
          colorHex: this.palette.inkSecondary,
          dotSizeVp: 3.5,
          enableAnimations: this.enableAnimations
        })
        Text('加载中…')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.inkSecondary)
      }
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .borderRadius(999)
      .backgroundColor(withHexAlpha(this.palette.elevatedCardSurface, 'EB'))
      .border({ width: 0.5, color: this.palette.hairline })
      .shadow({ radius: 10, color: this.palette.isDark ? '#33000000' : '#140F172A', offsetX: 0, offsetY: 2 })
      .alignItems(VerticalAlign.Center)
    }
  }
}
