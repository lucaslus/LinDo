// Lindo UI HarmonyOS NEXT — L1 Primitive: LindoProgressBar (LD-PROGRESS, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import {
  clampLindoProgress,
  formatLindoProgressPercent,
  LindoSharedMotionTicker
} from '../foundations/LindoExtensibility';
import {
  lindoMetaFp,
  lindoRadiusVp,
  LindoThemeState
} from '../foundations/LindoTheme';

export type LindoProgressTone = 'accent' | 'success' | 'warning' | 'danger' | 'neutral';

/**
 * LD-PROGRESS: Unified determinate (`[0, 1]`) & indeterminate (`< 0`) linear progress bar.
 * Uses `LindoSharedMotionTicker` for indeterminate sweeps (zero per-instance `setInterval`)
 * and respects `theme.reduceMotion` and `animated`.
 */
@Component
export struct LindoProgressBar {
  @Consume('lindoTheme') @Watch('syncIndeterminateMotion') theme: LindoThemeState;
  /** Progress in [0, 1] for determinate mode; < 0 renders indeterminate mode. */
  @Prop @Watch('syncIndeterminateMotion') progress: number = -1;
  @Prop barHeight: number = 4;
  @Prop tone: LindoProgressTone = 'accent';
  @Prop label: string = '';
  @Prop showPercent: boolean = false;
  @Prop @Watch('syncIndeterminateMotion') animated: boolean = true;
  @Prop testId: string = '';

  @State private sweepEnd: boolean = false;
  private pulseSubscribed: boolean = false;
  private pulseTick: () => void = () => {
    this.sweepEnd = !this.sweepEnd;
  };

  private clamped(): number {
    return clampLindoProgress(this.progress);
  }

  private isIndeterminate(): boolean {
    return this.clamped() < 0;
  }

  private effectiveAnimated(): boolean {
    return !this.theme.reduceMotion && this.animated && this.theme.defaults.loadingAnimated;
  }

  private resolveFillColor(): string {
    const p = this.theme.palette;
    switch (this.tone) {
      case 'success':
        return p.semantic.success;
      case 'warning':
        return p.semantic.warning;
      case 'danger':
        return p.semantic.danger;
      case 'neutral':
        return p.surface.inkSecondary;
      case 'accent':
      default:
        return p.accent;
    }
  }

  private resolveRadius(): number {
    return this.theme.palette.isLightweight
      ? lindoRadiusVp('none', this.theme)
      : lindoRadiusVp('pill', this.theme);
  }

  private safeBarHeight(): number {
    return this.barHeight > 0 ? this.barHeight : 4;
  }

  private unsubscribeMotion(): void {
    if (this.pulseSubscribed) {
      LindoSharedMotionTicker.unsubscribePulse(this.pulseTick);
      this.pulseSubscribed = false;
    }
  }

  private syncIndeterminateMotion(): void {
    if (this.isIndeterminate() && this.effectiveAnimated()) {
      if (!this.pulseSubscribed) {
        LindoSharedMotionTicker.subscribePulse(this.pulseTick);
        this.pulseSubscribed = true;
      }
    } else {
      this.unsubscribeMotion();
      this.sweepEnd = false;
    }
  }

  aboutToAppear(): void {
    this.syncIndeterminateMotion();
  }

  aboutToDisappear(): void {
    this.unsubscribeMotion();
  }

  private percentText(): string {
    return formatLindoProgressPercent(this.progress);
  }

  private resolvedAccessibilityText(): string {
    const base: string = this.label.length > 0 ? this.label : '进度';
    if (this.isIndeterminate()) {
      return `${base} 进行中`;
    }
    return `${base} ${this.percentText()}`;
  }

  build() {
    Column({ space: 6 }) {
      if (this.label.length > 0 || (this.showPercent && !this.isIndeterminate())) {
        Row({ space: 8 }) {
          if (this.label.length > 0) {
            Text(this.label)
              .fontColor(this.theme.palette.surface.inkSecondary)
              .fontSize(lindoMetaFp(12, this.theme))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          } else {
            Blank()
          }
          if (this.showPercent && !this.isIndeterminate()) {
            Text(this.percentText())
              .fontColor(this.theme.palette.surface.inkSecondary)
              .fontSize(lindoMetaFp(12, this.theme))
              .fontWeight(FontWeight.Medium)
              .maxLines(1)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }

      Stack({
        alignContent: this.isIndeterminate()
          ? (this.effectiveAnimated() ? (this.sweepEnd ? Alignment.End : Alignment.Start) : Alignment.Center)
          : Alignment.Start
      }) {
        if (this.isIndeterminate()) {
          Row()
            .width('34%')
            .height('100%')
            .borderRadius(this.resolveRadius())
            .backgroundColor(this.resolveFillColor())
            .animation(
              this.effectiveAnimated()
                ? { duration: LindoMetrics.MOTION_SKELETON_PULSE_MS - 60, curve: Curve.EaseInOut }
                : undefined
            )
        } else {
          Row()
            .width(`${Math.round(this.clamped() * 1000) / 10}%`)
            .height('100%')
            .borderRadius(this.resolveRadius())
            .backgroundColor(this.resolveFillColor())
            .animation(
              this.effectiveAnimated()
                ? { duration: LindoMetrics.MOTION_FAST_MS, curve: Curve.EaseOut }
                : undefined
            )
        }
      }
      .width('100%')
      .height(this.safeBarHeight())
      .clip(true)
      .borderRadius(this.resolveRadius())
      .backgroundColor(this.theme.palette.surface.subtleSurface)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .accessibilityGroup(true)
    .accessibilityText(this.resolvedAccessibilityText())
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
