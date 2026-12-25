// Lindo UI HarmonyOS NEXT — L4 Overlay: LindoEarlierRepliesDivider (LD-EARLIER-DIVIDER, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoDivider, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoSpinner } from '../primitives/LindoFeedbackPrimitives';

export type LindoEarlierRepliesState = 'idle' | 'loading' | 'error';

/**
 * LD-EARLIER-DIVIDER: Centered hairline divider + pill control for loading earlier replies.
 * Implements cancellable `140ms` anti-flash delay on entering `loading` state (cleaned up on state
 * change & `aboutToDisappear` with `disposed` check), solid hairline pill (ZERO blur), and retry CTA.
 */
@Component
export struct LindoEarlierRepliesDivider {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop @Watch('onStateChanged') state: LindoEarlierRepliesState = 'idle';
  @Prop label: string = '加载更早回复';
  @Prop loadingLabel: string = '正在加载更早回复…';
  @Prop errorText: string = '加载更早回复失败';
  @Prop retryLabel: string = '重试';
  @Prop remainingCount: number = 0;
  @Prop @Watch('onStateChanged') delayMs: number = 140;
  @Prop testId: string = '';
  onLoadEarlier?: () => void = undefined;
  onRetry?: () => void = undefined;

  @State private showLoadingPill: boolean = false;
  private delayTimerId: number = -1;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.syncLoadingDelay();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.clearDelayTimer();
  }

  private clearDelayTimer(): void {
    if (this.delayTimerId >= 0) {
      clearTimeout(this.delayTimerId);
      this.delayTimerId = -1;
    }
  }

  private onStateChanged(): void {
    this.syncLoadingDelay();
  }

  private syncLoadingDelay(): void {
    this.clearDelayTimer();
    if (this.state !== 'loading') {
      this.showLoadingPill = false;
      return;
    }
    const waitMs: number = Math.max(0, Math.floor(this.delayMs));
    if (waitMs === 0) {
      this.showLoadingPill = true;
      return;
    }
    this.showLoadingPill = false;
    this.delayTimerId = setTimeout(() => {
      this.delayTimerId = -1;
      if (!this.disposed && this.state === 'loading') {
        this.showLoadingPill = true;
      }
    }, waitMs);
  }

  private idleButtonLabel(): string {
    if (this.remainingCount > 0) {
      return `${this.label} (${Math.floor(this.remainingCount)})`;
    }
    return this.label;
  }

  build() {
    if (this.state === 'loading') {
      if (this.showLoadingPill) {
        Row({ space: 10 }) {
          Row() {
            LindoDivider({ soft: true })
          }
          .layoutWeight(1)

          Row({ space: 6 }) {
            LindoSpinner({ sizeVp: 14, color: this.theme.palette.surface.inkSecondary })
            Text(this.loadingLabel)
              .fontColor(this.theme.palette.surface.inkSecondary)
              .fontSize(lindoMetaFp(12, this.theme))
              .fontWeight(FontWeight.Medium)
              .maxLines(1)
          }
          .alignItems(VerticalAlign.Center)
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .borderRadius(lindoRadiusVp('pill', this.theme))
          .backgroundColor(this.theme.palette.surface.elevatedSurface)
          .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
          .accessibilityText(this.loadingLabel)

          Row() {
            LindoDivider({ soft: true })
          }
          .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .id(this.testId.length > 0 ? this.testId : undefined)
      }
    } else if (this.state === 'error') {
      Row({ space: 8 }) {
        Row() {
          LindoDivider({ soft: true })
        }
        .layoutWeight(1)

        Row({ space: 8 }) {
          Text(this.errorText)
            .fontColor(this.theme.palette.semantic.danger)
            .fontSize(lindoMetaFp(12, this.theme))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .flexShrink(1)
          if (this.onRetry !== undefined) {
            Row() {
              Row() {
                Text(this.retryLabel)
                  .fontColor(this.theme.palette.surface.inkPrimary)
                  .fontSize(lindoMetaFp(12, this.theme))
                  .fontWeight(FontWeight.Medium)
                  .maxLines(1)
              }
              .constraintSize({ minHeight: 30 })
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .padding({ left: 10, right: 10 })
              .borderRadius(this.theme.palette.isLightweight ? 0 : lindoRadiusVp('pill', this.theme))
              .backgroundColor(this.theme.palette.surface.subtleSurface)
              .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
            }
            .constraintSize({
              minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
              minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
            })
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .accessibilityRole(AccessibilityRoleType.BUTTON)
            .accessibilityText(this.retryLabel)
            .onClick(() => {
              if (this.onRetry !== undefined) {
                this.onRetry();
              }
            })
          }
        }
        .constraintSize({ maxWidth: '88%' })
        .flexShrink(1)
        .alignItems(VerticalAlign.Center)

        Row() {
          LindoDivider({ soft: true })
        }
        .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 12, right: 12, top: 4, bottom: 4 })
      .id(this.testId.length > 0 ? this.testId : undefined)
    } else {
      Row({ space: 10 }) {
        Row() {
          LindoDivider({ soft: true })
        }
        .layoutWeight(1)

        Row({ space: 6 }) {
          LindoIcon({
            name: 'ChevronUp',
            sizeVp: 14,
            color: this.theme.palette.surface.inkSecondary
          })
          Text(this.idleButtonLabel())
            .fontColor(this.theme.palette.surface.inkSecondary)
            .fontSize(lindoMetaFp(12.5, this.theme))
            .fontWeight(FontWeight.Medium)
            .maxLines(1)
        }
        .constraintSize({
          minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
          minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
        })
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .padding({ left: 14, right: 14 })
        .borderRadius(lindoRadiusVp('pill', this.theme))
        .backgroundColor(this.theme.palette.surface.subtleSurface)
        .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
        .accessibilityRole(this.onLoadEarlier !== undefined ? AccessibilityRoleType.BUTTON : AccessibilityRoleType.TEXT)
        .accessibilityText(this.idleButtonLabel())
        .onClick(() => {
          if (this.onLoadEarlier !== undefined) {
            this.onLoadEarlier();
          }
        })

        Row() {
          LindoDivider({ soft: true })
        }
        .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 12, right: 12, top: 4, bottom: 4 })
      .id(this.testId.length > 0 ? this.testId : undefined)
    }
  }
}
