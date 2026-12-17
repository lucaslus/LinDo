import { DEFAULT_LIGHT_PALETTE, LinDoPalette } from '../core/theme/LinDoPalette';
import { LinDoIcon } from './components/LinDoIcons';

@Component
export struct RefreshActionIcon {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop sizeVp: number = 18;
  @Prop @Watch('syncRefresh') loading: boolean = false;
  @Prop @Watch('checkFailure') failed: boolean = false;
  @Prop @Watch('syncMotion') animate: boolean = true;
  @Prop @Watch('resetDone') resetKey: number = 0;
  @State private done: boolean = false;
  @State private angle: number = 0;
  private doneTimer: number = -1;

  aboutToDisappear(): void {
    this.resetDone();
  }

  private resetDone(): void {
    if (this.doneTimer >= 0) {
      clearTimeout(this.doneTimer);
      this.doneTimer = -1;
    }
    this.done = false;
  }

  private checkFailure(): void {
    if (this.failed) {
      this.resetDone();
    }
  }

  private syncMotion(): void {
    if (!this.loading || !this.animate) {
      this.angle = 0;
    } else if (this.angle === 0) {
      this.getUIContext().animateTo({ duration: 850, iterations: -1, curve: Curve.Linear }, () => {
        this.angle = 360;
      });
    }
  }

  private syncRefresh(): void {
    this.resetDone();
    this.syncMotion();
    if (!this.loading && !this.failed) {
      this.done = true;
      this.doneTimer = setTimeout(() => {
        this.done = false;
        this.doneTimer = -1;
      }, 1150);
    }
  }

  build() {
    Stack() {
      LinDoIcon({
        name: this.done ? 'Check' : 'Refresh', sizeVp: this.sizeVp,
        color: this.loading ? this.palette.brandGold :
          (this.done ? this.palette.onSuccessContainer : this.palette.inkSecondary)
      })
    }
    .rotate({ angle: this.angle })
    .onAppear(() => this.syncMotion())
    .accessibilityText(this.loading ? '刷新中' : (this.done ? '刷新完成' : '刷新'))
  }
}
