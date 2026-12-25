// Lindo UI HarmonyOS NEXT — L3 Layout: LindoPullRefreshContainer (LD-PULL-REFRESH, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import {
  computeLindoPullRefreshOffset,
  isLindoPullRefreshArmed
} from '../foundations/LindoExtensibility';
import { LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoSpinner } from '../primitives/LindoFeedbackPrimitives';

@Builder
function emptyPullRefreshSlot(): void {
}

/**
 * LD-PULL-REFRESH: Pull-to-refresh container with configurable dead-zone & release threshold,
 * solid hairline indicator pill (ZERO blur), stationary outer gesture tracking (zero cancel misfires),
 * zero idle `transform`, and an optional top-center `newItemsPillSlot` compatible with `LindoNewItemsPill`.
 */
@Component
export struct LindoPullRefreshContainer {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop @Watch('onRefreshingChanged') refreshing: boolean = false;
  @Prop isEnabled: boolean = true;
  @Prop deadZonePx: number = 16;
  @Prop thresholdPx: number = 64;
  @Prop pullLabel: string = '下拉刷新';
  @Prop releaseLabel: string = '松开刷新';
  @Prop refreshingLabel: string = '正在刷新…';
  @Prop hasNewItemsPill: boolean = false;
  @Prop testId: string = '';
  @BuilderParam newItemsPillSlot: () => void = emptyPullRefreshSlot;
  @BuilderParam content: () => void = emptyPullRefreshSlot;
  onRefresh?: () => void = undefined;

  @State private pullOffsetVp: number = 0;

  private onRefreshingChanged(): void {
    if (!this.refreshing) {
      this.pullOffsetVp = 0;
    }
  }

  private isArmed(): boolean {
    return isLindoPullRefreshArmed(this.pullOffsetVp, this.thresholdPx);
  }

  private indicatorLabel(): string {
    if (this.refreshing) {
      return this.refreshingLabel;
    }
    return this.isArmed() ? this.releaseLabel : this.pullLabel;
  }

  private showIndicator(): boolean {
    return this.refreshing || this.pullOffsetVp > 0;
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      // Main content container — zero permanent transform when idle
      Column() {
        this.content();
      }
      .width('100%')
      .height('100%')
      .padding({ top: this.refreshing ? 42 : Math.round(this.pullOffsetVp * 0.55) })

      Column({ space: 6 }) {
        if (this.showIndicator()) {
          Row({ space: 6 }) {
            if (this.refreshing) {
              LindoSpinner({ sizeVp: 14, color: this.theme.palette.accent })
            } else {
              LindoIcon({
                name: this.isArmed() ? 'Refresh' : 'ChevronDown',
                sizeVp: 14,
                color: this.isArmed() ? this.theme.palette.accent : this.theme.palette.surface.inkSecondary
              })
            }
            Text(this.indicatorLabel())
              .fontColor(
                this.refreshing || this.isArmed()
                  ? this.theme.palette.surface.inkPrimary
                  : this.theme.palette.surface.inkSecondary
              )
              .fontSize(lindoMetaFp(12, this.theme))
              .fontWeight(FontWeight.Medium)
              .maxLines(1)
          }
          .alignItems(VerticalAlign.Center)
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .borderRadius(lindoRadiusVp('pill', this.theme))
          .backgroundColor(this.theme.palette.surface.elevatedSurface)
          .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
          .shadow(
            this.theme.palette.isLightweight
              ? { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 }
              : { radius: 8, color: this.theme.palette.semantic.scrimSheet, offsetX: 0, offsetY: 2 }
          )
          .accessibilityText(this.indicatorLabel())
        }

        if (this.hasNewItemsPill) {
          this.newItemsPillSlot();
        }
      }
      .padding({ top: 8 })
      .alignItems(HorizontalAlign.Center)
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .height('100%')
    .parallelGesture(
      PanGesture({ direction: PanDirection.Down, distance: 4 })
        .onActionUpdate((event: GestureEvent) => {
          if (!this.isEnabled || this.refreshing) {
            this.pullOffsetVp = 0;
            return;
          }
          this.pullOffsetVp = computeLindoPullRefreshOffset(
            event.offsetY,
            this.deadZonePx,
            this.thresholdPx
          );
        })
        .onActionEnd(() => {
          const armed: boolean = this.isEnabled && !this.refreshing && this.isArmed();
          this.pullOffsetVp = 0;
          if (armed && this.onRefresh !== undefined) {
            this.onRefresh();
          }
        })
        .onActionCancel(() => {
          this.pullOffsetVp = 0;
        })
    )
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
