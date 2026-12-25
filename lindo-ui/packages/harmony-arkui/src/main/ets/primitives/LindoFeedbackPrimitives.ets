// Lindo UI HarmonyOS NEXT — L1 Primitives: LindoSpinner, LindoSkeleton, LindoKbd (1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoSharedMotionTicker } from '../foundations/LindoExtensibility';
import {
  lindoMetaFp,
  lindoRadiusVp,
  LindoThemeState,
  lindoWithAlpha
} from '../foundations/LindoTheme';

/**
 * LD-SPINNER: Pure restrained linear progress spinner — zero bouncing mascot.
 */
@Component
export struct LindoSpinner {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop sizeVp: number = 16;
  @Prop color: string = '';
  @Prop label: string = '加载中';
  @Prop animated: boolean = true;

  private effectiveAnimated(): boolean {
    return !this.theme.reduceMotion && this.animated && this.theme.defaults.loadingAnimated;
  }

  build() {
    LoadingProgress()
      .width(this.sizeVp)
      .height(this.sizeVp)
      .color(this.color.length > 0 ? this.color : this.theme.palette.surface.inkSecondary)
      .enableLoading(this.effectiveAnimated())
      .accessibilityText(this.label)
  }
}

/**
 * LD-SKELETON: Calm low-contrast skeleton placeholder using the process-wide `LindoSharedMotionTicker`
 * (zero per-instance `setInterval`) and reacting live to runtime `reduceMotion` and `animated` toggles.
 */
@Component
export struct LindoSkeleton {
  @Consume('lindoTheme') @Watch('syncPulseSubscription') theme: LindoThemeState;
  @Prop heightVp: number = 12;
  @Prop widthVp: number = 0;
  @Prop @Watch('syncPulseSubscription') animated: boolean = true;

  @State private pulseHigh: boolean = false;
  private subscribed: boolean = false;
  private pulseTick: () => void = () => {
    this.pulseHigh = !this.pulseHigh;
  };

  private effectiveAnimated(): boolean {
    return !this.theme.reduceMotion && this.animated && this.theme.defaults.loadingAnimated;
  }

  aboutToAppear(): void {
    this.syncPulseSubscription();
  }

  aboutToDisappear(): void {
    this.unsubscribePulse();
  }

  private unsubscribePulse(): void {
    if (this.subscribed) {
      LindoSharedMotionTicker.unsubscribePulse(this.pulseTick);
      this.subscribed = false;
    }
  }

  private syncPulseSubscription(): void {
    if (!this.effectiveAnimated()) {
      this.unsubscribePulse();
      this.pulseHigh = false;
    } else if (!this.subscribed) {
      LindoSharedMotionTicker.subscribePulse(this.pulseTick);
      this.subscribed = true;
    }
  }

  build() {
    Row()
      .width(this.widthVp > 0 ? this.widthVp : '100%')
      .height(this.heightVp)
      .borderRadius(lindoRadiusVp('xs', this.theme))
      .backgroundColor(
        lindoWithAlpha(
          this.theme.palette.surface.tonalPill,
          !this.effectiveAnimated() ? 0.72 : (this.pulseHigh ? 0.92 : 0.48)
        )
      )
      .animation(
        !this.effectiveAnimated()
          ? undefined
          : { duration: LindoMetrics.MOTION_SKELETON_PULSE_MS - 50, curve: Curve.EaseInOut }
      )
      .accessibilityLevel('no')
  }
}

/**
 * LD-KBD: Monospace keycap badge with 0.5vp hairline & xs radius.
 */
@Component
export struct LindoKbd {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop text: string = '';

  build() {
    Row() {
      Text(this.text)
        .fontColor(this.theme.palette.surface.inkSecondary)
        .fontSize(lindoMetaFp(11.5, this.theme))
        .fontFamily('monospace')
        .fontWeight(FontWeight.Medium)
        .maxLines(1)
    }
    .padding({ left: 5, right: 5, top: 1, bottom: 1 })
    .borderRadius(lindoRadiusVp('xs', this.theme))
    .backgroundColor(this.theme.palette.surface.subtleSurface)
    .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
  }
}
