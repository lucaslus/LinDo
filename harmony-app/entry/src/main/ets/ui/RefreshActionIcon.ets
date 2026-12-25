import { DEFAULT_LIGHT_PALETTE, LinDoPalette } from '../core/theme/LinDoPalette';
import { LinDoIcon } from '../components/LinDoIcon';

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
  private wasLoading: boolean = false;
  private doneTimer: number = -1;

  aboutToAppear(): void {
    this.wasLoading = this.loading;
  }

  aboutToDisappear(): void {
    this.stopSpinMotion();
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

  private stopSpinMotion(): void {
    if (this.angle === 0) {
      return;
    }
    try {
      this.getUIContext().animateTo({ duration: 0, iterations: 1, curve: Curve.Linear }, () => {
        this.angle = 0;
      });
    } catch (_err) {
      this.angle = 0;
    }
    this.angle = 0;
  }

  private syncMotion(): void {
    // LD-211: Functional refresh spin must keep rotating while actively loading even when
    // lightweight/reduced-animation mode is enabled (matching Desktop parity).
    if (!this.loading) {
      this.stopSpinMotion();
    } else if (this.angle === 0) {
      try {
        this.getUIContext().animateTo({ duration: 850, iterations: -1, curve: Curve.Linear }, () => {
          this.angle = 360;
        });
      } catch (_err) {
        this.angle = 0;
      }
    }
  }

  private syncRefresh(): void {
    this.resetDone();
    const finished: boolean = this.wasLoading && !this.loading;
    this.wasLoading = this.loading;
    this.syncMotion();
    if (finished && !this.failed) {
      this.done = true;
      this.doneTimer = setTimeout(() => {
        this.done = false;
        this.doneTimer = -1;
      }, 1150);
    }
  }

  build() {
    if (this.loading) {
      Stack() {
        LinDoIcon({
          name: 'Refresh',
          sizeVp: this.sizeVp,
          color: this.palette.brandGold
        })
      }
      .key('refresh_spinning')
      .rotate({ angle: this.angle })
      .onAppear(() => this.syncMotion())
      .onDisAppear(() => this.stopSpinMotion())
      .accessibilityText('刷新中')
    } else {
      Stack() {
        LinDoIcon({
          name: this.done ? 'Check' : 'Refresh',
          sizeVp: this.sizeVp,
          color: this.done ? this.palette.onSuccessContainer : this.palette.inkSecondary
        })
      }
      .key('refresh_idle')
      .accessibilityText(this.done ? '刷新完成' : '刷新')
    }
  }
}
