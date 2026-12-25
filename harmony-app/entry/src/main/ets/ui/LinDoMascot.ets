import { LinDoCopy } from '../core/copy/LinDoCopy';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, LIGHTWEIGHT_STYLE_KEY, withHexAlpha } from '../core/theme/LinDoPalette';
import { LinDoIcon } from '../components/LinDoIcon';
import { AppIconArtworkKey, LinDoIconArtworkView } from './LinDoAppIcon';
import { EchGatewayBridge, EchStatusSnapshot } from '../core/network/EchGatewayBridge';
import { decideInPlaceNetworkSwitch, InPlaceNetworkSwitchDecision } from '../core/network/WebBridgeContract';

export type LinDoMascotState = 'loading' | 'refreshing' | 'empty' | 'error' | 'end' | 'success';

/**
 * 零度娘（小橘 Lindo）品牌吉祥物全场景视图（1:1 对齐 Android `LinDoMascot.kt`）。
 */
@Component
export struct LinDoMascot {
  @StorageProp(LIGHTWEIGHT_STYLE_KEY) @Watch('onMotionPropsChanged') lightweight: boolean = false;
  @Prop @Watch('onMotionPropsChanged') state: LinDoMascotState = 'loading';
  @Prop sizeVp: number = 56;
  @Prop @Watch('onMotionPropsChanged') compact: boolean = false;
  @Prop @Watch('onMotionPropsChanged') animate: boolean = true;
  @Prop @Watch('onMotionPropsChanged') enableAnimations: boolean = true;
  @Prop useIconArtwork: boolean = false;
  @Prop appIconArtwork: AppIconArtworkKey = 'happy';
  @Prop spinnerColorHex: string = '';

  @State private swayAngle: number = 0;
  @State private bobX: number = 0;
  @State private bobY: number = 0;
  private isMounted: boolean = false;
  private hasLaunchedMotion: boolean = false;
  private motionTimerId: number = -1;

  aboutToAppear(): void {
    this.applyInitialPose();
  }

  aboutToDisappear(): void {
    this.isMounted = false;
    this.clearMotionTimer();
  }

  private clearMotionTimer(): void {
    if (this.motionTimerId >= 0) {
      clearTimeout(this.motionTimerId);
      this.motionTimerId = -1;
    }
  }

  private shouldUseCustomArtwork(): boolean {
    return this.useIconArtwork && this.appIconArtwork !== 'happy';
  }

  private isActivelyLoading(): boolean {
    return this.state === 'loading' || this.state === 'refreshing';
  }

  private shouldAnimate(): boolean {
    return !this.lightweight && this.enableAnimations && this.animate && (this.isActivelyLoading() || this.state === 'empty');
  }

  private stateImageResource(): Resource {
    if (this.state === 'error') {
      return $r('app.media.lindo_mascot_retry');
    }
    if (this.state === 'empty' || this.state === 'end') {
      return $r('app.media.lindo_mascot_rest');
    }
    if (this.state === 'success') {
      return $r('app.media.lindo_mascot_success');
    }
    return $r('app.media.lindo_mascot_waiting');
  }

  private applyInitialPose(): void {
    if (!this.shouldAnimate()) {
      this.swayAngle = 0;
      this.bobX = 0;
      this.bobY = 0;
      return;
    }
    if (this.state === 'empty') {
      this.swayAngle = -3.5;
      this.bobX = 0;
      this.bobY = 0;
      return;
    }
    this.swayAngle = -11;
    this.bobX = this.compact ? 0 : -3.2;
    this.bobY = this.compact ? 0 : -1.8;
  }

  private runSafeAnimateTo(param: AnimateParam, updater: () => void): void {
    try {
      this.getUIContext().animateTo(param, updater);
    } catch (_err) {
      updater();
    }
  }

  private onMotionPropsChanged(): void {
    this.clearMotionTimer();
    this.hasLaunchedMotion = false;
    if (!this.isMounted) {
      this.applyInitialPose();
      return;
    }
    this.runSafeAnimateTo({ duration: 0, iterations: 1 }, () => {
      this.applyInitialPose();
    });
    if (this.shouldAnimate()) {
      this.scheduleMotionStart();
    }
  }

  private scheduleMotionStart(): void {
    this.clearMotionTimer();
    if (!this.isMounted || !this.shouldAnimate()) {
      return;
    }
    this.motionTimerId = setTimeout(() => {
      this.motionTimerId = -1;
      if (!this.isMounted || !this.shouldAnimate()) {
        return;
      }
      this.launchInfiniteMotion();
    }, 32);
  }

  private launchInfiniteMotion(): void {
    this.hasLaunchedMotion = true;
    if (this.state === 'empty') {
      this.runSafeAnimateTo(
        { duration: 1400, curve: Curve.FastOutSlowIn, iterations: -1, playMode: PlayMode.Alternate },
        () => {
          this.swayAngle = 3.5;
        }
      );
      return;
    }
    this.runSafeAnimateTo(
      { duration: 480, curve: Curve.FastOutSlowIn, iterations: -1, playMode: PlayMode.Alternate },
      () => {
        this.swayAngle = 11;
        this.bobX = this.compact ? 0 : 3.2;
      }
    );
    if (!this.compact) {
      this.runSafeAnimateTo(
        { duration: 240, curve: Curve.FastOutSlowIn, iterations: -1, playMode: PlayMode.Alternate },
        () => {
          this.bobY = 1.2;
        }
      );
    }
  }

  private lightweightSpinnerSize(): number {
    const scaled: number = Math.round(this.sizeVp * 0.68);
    if (scaled < 18) {
      return 18;
    }
    if (scaled > 34) {
      return 34;
    }
    return scaled;
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.lightweight && this.isActivelyLoading()) {
        LoadingProgress()
          .width(this.lightweightSpinnerSize())
          .height(this.lightweightSpinnerSize())
          .color(this.spinnerColorHex.length > 0 ? this.spinnerColorHex : DEFAULT_LIGHT_PALETTE.brandGold)
      } else {
        Stack({ alignContent: Alignment.Center }) {
          if (this.lightweight) {
            LinDoIconArtworkView({ artwork: 'official', sizeVp: this.sizeVp })
          } else if (this.shouldUseCustomArtwork()) {
            LinDoIconArtworkView({
              artwork: this.appIconArtwork,
              sizeVp: this.sizeVp
            })
          } else {
            Image(this.stateImageResource())
              .width(this.sizeVp)
              .height(this.sizeVp)
              .objectFit(ImageFit.Contain)
              .interpolation(ImageInterpolation.High)
          }
        }
        .width(this.sizeVp)
        .height(this.sizeVp)
        .translate({ x: this.bobX, y: 0 })
        .rotate({ angle: this.swayAngle, centerX: '50%', centerY: '85%' })
      }
    }
    .width(this.sizeVp)
    .height(this.sizeVp)
    .translate({ x: 0, y: this.bobY })
    .onAppear(() => {
      this.isMounted = true;
      if (this.hasLaunchedMotion) {
        this.hasLaunchedMotion = false;
        this.runSafeAnimateTo({ duration: 0, iterations: 1 }, () => {
          this.applyInitialPose();
        });
      }
      this.scheduleMotionStart();
    })
    .onDisAppear(() => {
      this.isMounted = false;
      this.clearMotionTimer();
    })
  }
}

/**
 * 三颗错位脉动波浪圆点（1:1 对齐 Android `LinDoWaveDots`：480ms 周期、150ms 错位、±0.825vp 垂直对称跳动）。
 */
@Component
export struct LinDoWaveDots {
  @Prop colorHex: string = '#9CA3AF';
  @Prop dotSizeVp: number = 4;
  @Prop @Watch('onEnableAnimationsChanged') enableAnimations: boolean = true;

  @State private phase0: number = 0.5;
  @State private phase1: number = 0.5;
  @State private phase2: number = 0.5;
  private isMounted: boolean = false;
  private hasLaunchedMotion: boolean = false;
  private motionTimerId: number = -1;

  aboutToAppear(): void {
    this.applyInitialPhase();
  }

  aboutToDisappear(): void {
    this.isMounted = false;
    this.clearMotionTimer();
  }

  private clearMotionTimer(): void {
    if (this.motionTimerId >= 0) {
      clearTimeout(this.motionTimerId);
      this.motionTimerId = -1;
    }
  }

  private applyInitialPhase(): void {
    const startVal: number = this.enableAnimations ? 0 : 0.5;
    this.phase0 = startVal;
    this.phase1 = startVal;
    this.phase2 = startVal;
  }

  private runSafeAnimateTo(param: AnimateParam, updater: () => void): void {
    try {
      this.getUIContext().animateTo(param, updater);
    } catch (_err) {
      updater();
    }
  }

  private onEnableAnimationsChanged(): void {
    this.clearMotionTimer();
    this.hasLaunchedMotion = false;
    if (!this.isMounted) {
      this.applyInitialPhase();
      return;
    }
    this.runSafeAnimateTo({ duration: 0, iterations: 1 }, () => {
      this.applyInitialPhase();
    });
    if (this.enableAnimations) {
      this.scheduleMotionStart();
    }
  }

  private scheduleMotionStart(): void {
    this.clearMotionTimer();
    if (!this.isMounted || !this.enableAnimations) {
      return;
    }
    this.motionTimerId = setTimeout(() => {
      this.motionTimerId = -1;
      if (!this.isMounted || !this.enableAnimations) {
        return;
      }
      this.launchWaveMotion();
    }, 32);
  }

  private launchWaveMotion(): void {
    this.hasLaunchedMotion = true;
    this.runSafeAnimateTo(
      { duration: 480, delay: 0, curve: Curve.FastOutSlowIn, iterations: -1, playMode: PlayMode.Alternate },
      () => {
        this.phase0 = 1;
      }
    );
    this.runSafeAnimateTo(
      { duration: 480, delay: 150, curve: Curve.FastOutSlowIn, iterations: -1, playMode: PlayMode.Alternate },
      () => {
        this.phase1 = 1;
      }
    );
    this.runSafeAnimateTo(
      { duration: 480, delay: 300, curve: Curve.FastOutSlowIn, iterations: -1, playMode: PlayMode.Alternate },
      () => {
        this.phase2 = 1;
      }
    );
  }

  private dotOpacity(phase: number): number {
    return 0.25 + 0.75 * phase;
  }

  private dotY(phase: number): number {
    const p: number = 0.25 + 0.75 * phase;
    return (0.625 - p) * 2.2;
  }

  build() {
    Row({ space: 3.5 }) {
      Row()
        .width(this.dotSizeVp)
        .height(this.dotSizeVp)
        .borderRadius(this.dotSizeVp / 2)
        .backgroundColor(this.colorHex)
        .opacity(this.dotOpacity(this.phase0))
        .translate({ x: 0, y: this.dotY(this.phase0) })
      Row()
        .width(this.dotSizeVp)
        .height(this.dotSizeVp)
        .borderRadius(this.dotSizeVp / 2)
        .backgroundColor(this.colorHex)
        .opacity(this.dotOpacity(this.phase1))
        .translate({ x: 0, y: this.dotY(this.phase1) })
      Row()
        .width(this.dotSizeVp)
        .height(this.dotSizeVp)
        .borderRadius(this.dotSizeVp / 2)
        .backgroundColor(this.colorHex)
        .opacity(this.dotOpacity(this.phase2))
        .translate({ x: 0, y: this.dotY(this.phase2) })
    }
    .height(Math.max(8, this.dotSizeVp + 4))
    .alignItems(VerticalAlign.Center)
    .onAppear(() => {
      this.isMounted = true;
      if (this.hasLaunchedMotion) {
        this.hasLaunchedMotion = false;
        this.runSafeAnimateTo({ duration: 0, iterations: 1 }, () => {
          this.applyInitialPhase();
        });
      }
      this.scheduleMotionStart();
    })
    .onDisAppear(() => {
      this.isMounted = false;
      this.clearMotionTimer();
    })
  }
}

/**
 * 1:1 对齐 Android `LinDoLoadingIndicator`：
 * - 标准态：`56vp` 摇晃等待吉祥物 + `12.5fp` 文案 + 错位波浪三点（`inkSecondary`）；
 * - 紧凑行内态（`compact = true`）：横向 `44vp` 行内 `24vp` 吉祥物 + `12fp` 文案 + `3.5vp` 三点。
 */
@Component
export struct LinDoLoadingIndicator {
  @Prop label: string = LinDoCopy.LOADING;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop enableAnimations: boolean = true;
  @Prop compact: boolean = false;
  @Prop state: LinDoMascotState = 'loading';
  @Prop useIconArtwork: boolean = false;
  @Prop appIconArtwork: AppIconArtworkKey = 'happy';
  @Prop spinnerColorHex: string = '';

  private cleanLabel(): string {
    let s: string = this.label.split('零度娘').join('').split('小橘').join('').trim();
    if (s.endsWith('...')) {
      s = s.slice(0, s.length - 3).trim();
    } else if (s.endsWith('…')) {
      s = s.slice(0, s.length - 1).trim();
    }
    if (s.length === 0) {
      return LinDoCopy.LOADING;
    }
    if (s.length > 16) {
      return s.slice(0, 16) + '…';
    }
    return s;
  }

  build() {
    if (this.compact) {
      Row({ space: 0 }) {
        LinDoMascot({
          state: this.state,
          sizeVp: 24,
          compact: true,
          animate: true,
          enableAnimations: this.enableAnimations,
          useIconArtwork: this.useIconArtwork,
          appIconArtwork: this.appIconArtwork,
          spinnerColorHex: this.palette.brandGold
        })
        Column().width(7)
        Text(this.cleanLabel())
          .fontSize(12)
          .lineHeight(16)
          .fontColor(this.palette.inkSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Column().width(4)
        LinDoWaveDots({
          colorHex: this.palette.inkSecondary,
          dotSizeVp: 3.5,
          enableAnimations: this.enableAnimations
        })
      }
      .width('100%')
      .constraintSize({ minHeight: 44 })
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
    } else {
      Column({ space: 10 }) {
        LinDoMascot({
          state: this.state,
          sizeVp: 56,
          compact: false,
          animate: true,
          enableAnimations: this.enableAnimations,
          useIconArtwork: this.useIconArtwork,
          appIconArtwork: this.appIconArtwork,
          spinnerColorHex: this.palette.brandGold
        })
        Row({ space: 5 }) {
          Text(this.cleanLabel())
            .fontSize(12.5)
            .lineHeight(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.inkSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          LinDoWaveDots({
            colorHex: this.palette.inkSecondary,
            dotSizeVp: 4,
            enableAnimations: this.enableAnimations
          })
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .constraintSize({ minHeight: 180 })
      .padding({ left: 20, right: 20, top: 24, bottom: 24 })
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
    }
  }
}

/**
 * 极简无底色状态提示组件（1:1 对齐 Android `LinDoStatusNotice`）：
 * 单个无背景矢量图标 + 一行灰色小字 + 可选无背景简洁文字动作（支持双动作）。
 */
@Component
export struct LinDoStatusNotice {
  @Prop message: string = '';
  @Prop iconName: string = 'Inbox';
  @Prop actionLabel: string = LinDoCopy.RETRY;
  @Prop actionIconName: string = '';
  @Prop emphasizeAction: boolean = true;
  @Prop showAction: boolean = true;
  @Prop secondaryActionLabel: string = '';
  @Prop secondaryActionIconName: string = '';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop compact: boolean = false;
  onAction: () => void = () => {};
  onSecondaryAction: () => void = () => {};

  private resolvedIconSize(): number {
    if (this.iconName === 'FaLock') {
      return 19;
    }
    return this.compact ? 19 : 21;
  }

  private primaryTint(): string {
    return this.emphasizeAction ? this.palette.activeChipText : this.palette.inkSecondary;
  }

  build() {
    Column({ space: 8 }) {
      LinDoIcon({
        name: this.iconName,
        sizeVp: this.resolvedIconSize(),
        color: this.palette.inkTertiary
      })
      Text(this.message)
        .fontSize(12.5)
        .lineHeight(18)
        .fontColor(this.palette.inkSecondary)
        .textAlign(TextAlign.Center)
      if ((this.showAction && this.actionLabel.trim().length > 0) || this.secondaryActionLabel.trim().length > 0) {
        Row({ space: 8 }) {
          if (this.showAction && this.actionLabel.trim().length > 0) {
            Row({ space: 4 }) {
              if (this.actionIconName.length > 0) {
                LinDoIcon({
                  name: this.actionIconName,
                  sizeVp: 13,
                  color: this.primaryTint()
                })
              }
              Text(this.actionLabel)
                .fontSize(12.5)
                .fontWeight(this.emphasizeAction ? 600 : FontWeight.Medium)
                .fontColor(this.primaryTint())
            }
            .constraintSize({ minHeight: 34 })
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .borderRadius(8)
            .alignItems(VerticalAlign.Center)
            .stateStyles({
              normal: {
                .opacity(1.0)
              },
              pressed: {
                .opacity(0.68)
              }
            })
            .onClick(() => {
              this.onAction();
            })
          }

          if (this.secondaryActionLabel.trim().length > 0) {
            Row({ space: 4 }) {
              if (this.secondaryActionIconName.length > 0) {
                LinDoIcon({
                  name: this.secondaryActionIconName,
                  sizeVp: 13,
                  color: this.palette.inkSecondary
                })
              }
              Text(this.secondaryActionLabel)
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.inkSecondary)
            }
            .constraintSize({ minHeight: 34 })
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .borderRadius(8)
            .alignItems(VerticalAlign.Center)
            .stateStyles({
              normal: {
                .opacity(1.0)
              },
              pressed: {
                .opacity(0.68)
              }
            })
            .onClick(() => {
              this.onSecondaryAction();
            })
          }
        }
        .alignItems(VerticalAlign.Center)
      }
    }
    .width('100%')
    .padding({
      left: 24,
      right: 24,
      top: this.compact ? 14 : 20,
      bottom: this.compact ? 14 : 20
    })
    .alignItems(HorizontalAlign.Center)
  }
}

/**
 * 1:1 对齐 Android `LinDoEmptyState`（默认极简 `Inbox`/`FaLock` 图标提示，显式 `showMascot=true` 时展示静态吉祥物）。
 */
@Component
export struct LinDoEmptyState {
  @Prop message: string = LinDoCopy.EMPTY_CONTENT;
  @Prop actionLabel: string = '';
  @Prop iconName: string = 'Inbox';
  @Prop showMascot: boolean = false;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop enableAnimations: boolean = true;
  onAction: () => void = () => {};

  private isRestrictedMessage(): boolean {
    const m: string = this.message;
    return m.includes('登录') || m.includes('权限') || m.includes('受限') || m.includes('等级');
  }

  private resolvedIcon(): string {
    if (this.isRestrictedMessage() && this.iconName === 'Inbox') {
      return 'FaLock';
    }
    return this.iconName;
  }

  build() {
    if (this.showMascot && !this.isRestrictedMessage()) {
      Column({ space: 12 }) {
        LinDoMascot({
          state: 'empty',
          sizeVp: 48,
          compact: false,
          animate: false,
          enableAnimations: false
        })
        Text(this.message)
          .fontSize(14)
          .fontColor(this.palette.inkSecondary)
          .textAlign(TextAlign.Center)
        if (this.actionLabel.trim().length > 0) {
          Text(this.actionLabel)
            .fontSize(13)
            .fontWeight(600)
            .fontColor(this.palette.activeChipText)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .borderRadius(8)
            .onClick(() => {
              this.onAction();
            })
        }
      }
      .width('100%')
      .padding({ left: 24, right: 24, top: 24, bottom: 24 })
      .alignItems(HorizontalAlign.Center)
    } else {
      LinDoStatusNotice({
        message: this.message,
        iconName: this.resolvedIcon(),
        actionLabel: this.actionLabel,
        emphasizeAction: true,
        showAction: this.actionLabel.trim().length > 0,
        palette: this.palette,
        compact: false,
        onAction: () => {
          this.onAction();
        }
      })
    }
  }
}

/**
 * LD-186: Reusable in-place quick network mode switcher (lindo-ui StatusBanner neutral amber spec)
 * backed 100% by Rust Core `ug_decide_in_place_network_switch`.
 */
@Component
export struct InPlaceNetworkSwitchStrip {
  @Prop errorMessage: string = '';
  @Prop rateLimitRemainSecs: number = 0;
  @Prop challengeRequired: boolean = false;
  @Prop echRoutingMode: string = 'ech_force_direct';
  @Prop compact: boolean = false;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  onSwitchModeAndRetry: (nextMode: string) => void = () => {};

  @State private switchingMode: string = '';

  private computeDecision(): InPlaceNetworkSwitchDecision {
    const snap: EchStatusSnapshot = EchGatewayBridge.getSnapshot();
    const normMode: string = this.echRoutingMode.trim().length > 0 ? this.echRoutingMode.trim() : 'ech_force_direct';
    return decideInPlaceNetworkSwitch(
      false,
      false,
      this.rateLimitRemainSecs > 0 ? 429 : 0,
      Math.max(0, this.rateLimitRemainSecs),
      this.challengeRequired,
      this.errorMessage,
      snap.supported,
      normMode,
      snap.vpnActive || snap.upstreamFakeIpDetected,
      snap.vpnLockdownYielded
    );
  }

  private shortLabel(mode: string): string {
    if (mode === 'smart_auto') {
      return '代理优先';
    }
    if (mode === 'system_default') {
      return '跟随系统';
    }
    return '内置直连';
  }

  private triggerSwitch(target: string): void {
    if (this.switchingMode.length > 0) {
      return;
    }
    this.switchingMode = target;
    try {
      this.onSwitchModeAndRetry(target);
    } finally {
      setTimeout(() => {
        this.switchingMode = '';
      }, 650);
    }
  }

  build() {
    if (this.computeDecision().show) {
      Column({ space: 8 }) {
        Row({ space: 7 }) {
          LinDoIcon({ name: 'WifiSpeed', sizeVp: 15, color: '#D97706' })
          Column({ space: 2 }) {
            Text(this.computeDecision().title)
              .fontSize(12.5)
              .fontWeight(600)
              .fontColor(this.palette.inkPrimary)
            if (this.computeDecision().subtitle.length > 0) {
              Text(this.computeDecision().subtitle)
                .fontSize(11.5)
                .lineHeight(16)
                .fontColor(this.palette.inkSecondary)
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)

        if (
          this.computeDecision().recommendedMode.length > 0 &&
          this.computeDecision().recommendedMode !== this.computeDecision().currentMode
        ) {
          Row({ space: 5 }) {
            LinDoIcon({ name: 'Refresh', sizeVp: 12, color: this.palette.inkPrimary })
            Text(this.switchingMode === this.computeDecision().recommendedMode
              ? '正在切换并重试…'
              : this.computeDecision().primaryActionLabel)
              .fontSize(12)
              .fontWeight(600)
              .fontColor(this.palette.inkPrimary)
          }
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .borderRadius(6)
          .backgroundColor(withHexAlpha('#F59E0B', '24'))
          .border({ width: 0.5, color: withHexAlpha('#F59E0B', '66') })
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            this.triggerSwitch(this.computeDecision().recommendedMode);
          })
        }

        Row({ space: 2 }) {
          ForEach(this.computeDecision().availableModes, (modeKey: string) => {
            Text(this.switchingMode === modeKey ? '切换中…' : this.shortLabel(modeKey))
              .fontSize(11.5)
              .fontWeight(this.computeDecision().currentMode === modeKey ? 600 : FontWeight.Normal)
              .fontColor(this.computeDecision().currentMode === modeKey ? this.palette.inkPrimary : this.palette.inkSecondary)
              .textAlign(TextAlign.Center)
              .layoutWeight(1)
              .padding({ top: 5, bottom: 5, left: 4, right: 4 })
              .borderRadius(5)
              .backgroundColor(this.computeDecision().currentMode === modeKey ? this.palette.cardSurface : Color.Transparent)
              .onClick(() => {
                this.triggerSwitch(modeKey);
              })
          }, (modeKey: string) => modeKey)
        }
        .width('100%')
        .padding(2)
        .borderRadius(6)
        .backgroundColor(withHexAlpha(this.palette.cardSurface, 'A6'))
        .border({ width: 0.5, color: this.palette.hairline })
      }
      .width('100%')
      .constraintSize({ maxWidth: 400 })
      .padding({
        left: this.compact ? 10 : 12,
        right: this.compact ? 10 : 12,
        top: this.compact ? 8 : 10,
        bottom: this.compact ? 8 : 10
      })
      .borderRadius(10)
      .backgroundColor(this.palette.subtleSurface)
      .border({ width: 0.5, color: withHexAlpha('#F59E0B', '5C') })
      .alignItems(HorizontalAlign.Start)
    }
  }
}

/**
 * 列表内联错误条（1:1 对齐 Android `LinDoLoadFailure` 横向轻提示行）。
 */
@Component
export struct LinDoLoadFailure {
  @Prop message: string = '加载失败，请稍后重试';
  @Prop actionLabel: string = LinDoCopy.RETRY;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop compact: boolean = false;
  @Prop challengeRequired: boolean = false;
  @Prop isGuestLogin: boolean = false;
  @Prop echRoutingMode: string = 'ech_force_direct';
  @Prop rateLimitRemainSecs: number = 0;
  @Prop enableNetworkSwitch: boolean = false;
  onRetry: () => void = () => {};
  onVerify: () => void = () => {};
  onRequireLogin: () => void = () => {};
  onSwitchModeAndRetry: (nextMode: string) => void = () => {};

  build() {
    Column({ space: 4 }) {
    Row({ space: 6 }) {
      if (this.isGuestLogin) {
        LinDoIcon({ name: 'FaLock', sizeVp: 15, color: this.palette.inkSecondary })
      } else {
        LinDoMascot({
          state: 'error',
          sizeVp: 20,
          compact: true,
          animate: false,
          enableAnimations: false
        })
      }
      Text(this.message)
        .fontSize(12)
        .lineHeight(18)
        .fontColor(this.palette.inkSecondary)
        .layoutWeight(1)

      if (this.isGuestLogin) {
        Text(LinDoCopy.GO_LOGIN)
          .fontSize(11.8)
          .fontWeight(600)
          .fontColor(this.palette.activeChipText)
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(6)
          .stateStyles({
            normal: {
              .opacity(1.0)
            },
            pressed: {
              .opacity(0.65)
            }
          })
          .onClick(() => {
            this.onRequireLogin();
          })
      } else {
        if (this.challengeRequired) {
          Text(LinDoCopy.GO_VERIFY)
            .fontSize(11.8)
            .fontWeight(600)
            .fontColor(this.palette.activeChipText)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(6)
            .stateStyles({
              normal: {
                .opacity(1.0)
              },
              pressed: {
                .opacity(0.65)
              }
            })
            .onClick(() => {
              this.onVerify();
            })
        }

        Row({ space: 4 }) {
          LinDoIcon({ name: 'Refresh', sizeVp: 13, color: this.palette.inkSecondary })
          Text(this.actionLabel)
            .fontSize(11.8)
            .fontWeight(FontWeight.Normal)
            .fontColor(this.palette.inkSecondary)
        }
        .padding({ left: 8, right: 8, top: 4, bottom: 4 })
        .borderRadius(6)
        .alignItems(VerticalAlign.Center)
        .stateStyles({
          normal: {
            .opacity(1.0)
          },
          pressed: {
            .opacity(0.65)
          }
        })
        .onClick(() => {
          this.onRetry();
        })
      }
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 6, bottom: 6 })
    .alignItems(VerticalAlign.Center)

    if (this.enableNetworkSwitch && !this.isGuestLogin && !this.challengeRequired) {
      Row() {
        InPlaceNetworkSwitchStrip({
          errorMessage: this.message,
          rateLimitRemainSecs: this.rateLimitRemainSecs,
          challengeRequired: this.challengeRequired,
          echRoutingMode: this.echRoutingMode,
          compact: true,
          palette: this.palette,
          onSwitchModeAndRetry: (nextMode: string) => {
            this.onSwitchModeAndRetry(nextMode);
          }
        })
      }
      .width('100%')
      .padding({ left: 12, right: 12, bottom: 4 })
    }
    }
    .width('100%')
  }
}

/**
 * 列表底部加载状态（1:1 对齐 Android `LinearPulseLoadingFooter` 四态：加载中 / 异常重试 / 点击加载更多 / 没有更多了与尾部旋转刷新）。
 */
@Component
export struct LinearPulseLoadingFooter {
  @Prop loading: boolean = false;
  @Prop atEnd: boolean = false;
  @Prop hasMore: boolean = false;
  @Prop isError: boolean = false;
  @Prop errorText: string = '网络异常，点击重试';
  @Prop challengeRequired: boolean = false;
  @Prop loadingText: string = LinDoCopy.LOADING;
  @Prop moreText: string = '加载更多';
  @Prop doneText: string = LinDoCopy.NO_MORE;
  @Prop showRefreshAtEnd: boolean = false;
  @Prop @Watch('onTailRefreshChanged') isRefreshingAtEnd: boolean = false;
  @Prop endStatusText: string = '';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop @Watch('onTailRefreshChanged') enableAnimations: boolean = true;
  @Prop useIconArtwork: boolean = false;
  @Prop appIconArtwork: AppIconArtworkKey = 'happy';
  @Prop spinnerColorHex: string = '';
  onLoadMore: () => void = () => {};
  onVerify: () => void = () => {};
  onRefreshAtEnd: () => void = () => {};

  @State private tailSpinAngle: number = 0;
  private isSpinMounted: boolean = false;
  private tailSpinTimerId: number = -1;

  aboutToDisappear(): void {
    this.isSpinMounted = false;
    this.clearTailSpinTimer();
  }

  private clearTailSpinTimer(): void {
    if (this.tailSpinTimerId >= 0) {
      clearTimeout(this.tailSpinTimerId);
      this.tailSpinTimerId = -1;
    }
  }

  private runSafeSpinAnimateTo(param: AnimateParam, updater: () => void): void {
    try {
      this.getUIContext().animateTo(param, updater);
    } catch (_err) {
      updater();
    }
  }

  private onTailRefreshChanged(): void {
    this.clearTailSpinTimer();
    if (!this.isSpinMounted) {
      this.tailSpinAngle = 0;
      return;
    }
    this.runSafeSpinAnimateTo({ duration: 0, iterations: 1 }, () => {
      this.tailSpinAngle = 0;
    });
    if (this.isRefreshingAtEnd && this.enableAnimations) {
      this.scheduleTailSpin();
    }
  }

  private scheduleTailSpin(): void {
    this.clearTailSpinTimer();
    if (!this.isSpinMounted || !this.isRefreshingAtEnd || !this.enableAnimations) {
      return;
    }
    this.tailSpinTimerId = setTimeout(() => {
      this.tailSpinTimerId = -1;
      if (!this.isSpinMounted || !this.isRefreshingAtEnd || !this.enableAnimations) {
        return;
      }
      this.runSafeSpinAnimateTo(
        { duration: 850, curve: Curve.Linear, iterations: -1, playMode: PlayMode.Normal },
        () => {
          this.tailSpinAngle = 360;
        }
      );
    }, 32);
  }

  private resolvedDoneText(): string {
    if (this.isRefreshingAtEnd) {
      return '正在检查新回复…';
    }
    if (this.endStatusText.trim().length > 0) {
      return this.endStatusText.trim();
    }
    return this.doneText.trim().length > 0 ? this.doneText : LinDoCopy.NO_MORE;
  }

  private resolvedErrorText(): string {
    return this.errorText.trim().length > 0 ? this.errorText : '网络异常，点击重试';
  }

  build() {
    if (this.loading) {
      Row({ space: 0 }) {
        LinDoMascot({
          state: 'loading',
          sizeVp: 22,
          compact: true,
          animate: true,
          enableAnimations: this.enableAnimations,
          useIconArtwork: this.useIconArtwork,
          appIconArtwork: this.appIconArtwork
        })
        Column().width(6)
        Text(this.loadingText)
          .fontSize(12)
          .lineHeight(18)
          .fontColor(this.palette.inkSecondary)
        Column().width(4)
        LinDoWaveDots({
          colorHex: this.palette.inkSecondary,
          dotSizeVp: 3.5,
          enableAnimations: this.enableAnimations
        })
      }
      .width('100%')
      .constraintSize({ minHeight: 52 })
      .padding({ left: 16, right: 16, top: 8, bottom: 8 })
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
    } else if (this.isError) {
      Row({ space: 6 }) {
        LinDoMascot({
          state: 'error',
          sizeVp: 22,
          compact: true,
          animate: false,
          enableAnimations: false,
          useIconArtwork: this.useIconArtwork,
          appIconArtwork: this.appIconArtwork
        })
        Text(this.resolvedErrorText())
          .fontSize(12)
          .lineHeight(18)
          .fontColor(this.palette.inkSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .flexShrink(1)
        if (this.challengeRequired) {
          Text(LinDoCopy.GO_VERIFY)
            .fontSize(11.8)
            .fontWeight(600)
            .fontColor(this.palette.activeChipText)
            .padding({ left: 4, right: 4, top: 2, bottom: 2 })
            .onClick(() => {
              this.onVerify();
            })
        }
        Row({ space: 3 }) {
          LinDoIcon({ name: 'Refresh', sizeVp: 13, color: this.palette.inkSecondary })
          Text(LinDoCopy.RETRY)
            .fontSize(11.8)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.inkSecondary)
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .constraintSize({ minHeight: 52 })
      .padding({ left: 16, right: 16, top: 8, bottom: 8 })
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .stateStyles({
        normal: {
          .opacity(1.0)
        },
        pressed: {
          .opacity(0.68)
        }
      })
      .onClick(() => {
        this.onLoadMore();
      })
    } else if (this.atEnd) {
      Row({ space: 10 }) {
        Divider().width(24).strokeWidth(0.5).color(this.palette.hairline)
        Row({ space: 6 }) {
          LinDoMascot({
            state: this.isRefreshingAtEnd ? 'loading' : 'end',
            sizeVp: 22,
            compact: true,
            animate: this.isRefreshingAtEnd,
            enableAnimations: this.enableAnimations,
            useIconArtwork: this.useIconArtwork,
            appIconArtwork: this.appIconArtwork
          })
          Text(this.resolvedDoneText())
            .fontSize(12)
            .lineHeight(18)
            .fontColor(this.palette.inkSecondary)
          if (this.showRefreshAtEnd) {
            Stack({ alignContent: Alignment.Center }) {
              LinDoIcon({ name: 'Refresh', sizeVp: 13, color: this.palette.inkSecondary })
                .rotate({ angle: this.tailSpinAngle })
            }
            .width(26)
            .height(26)
            .borderRadius(13)
            .backgroundColor(this.palette.subtleSurface)
            .border({ width: 0.5, color: this.palette.hairline })
            .stateStyles({
              normal: {
                .opacity(1.0)
              },
              pressed: {
                .opacity(0.65)
              }
            })
            .onAppear(() => {
              this.isSpinMounted = true;
              if (this.tailSpinAngle !== 0) {
                this.runSafeSpinAnimateTo({ duration: 0, iterations: 1 }, () => {
                  this.tailSpinAngle = 0;
                });
              }
              if (this.isRefreshingAtEnd && this.enableAnimations) {
                this.scheduleTailSpin();
              }
            })
            .onDisAppear(() => {
              this.isSpinMounted = false;
              this.clearTailSpinTimer();
            })
            .onClick(() => {
              if (!this.isRefreshingAtEnd) {
                this.onRefreshAtEnd();
              }
            })
          }
        }
        .alignItems(VerticalAlign.Center)
        Divider().width(24).strokeWidth(0.5).color(this.palette.hairline)
      }
      .width('100%')
      .constraintSize({ minHeight: 52 })
      .padding({ left: 16, right: 16, top: 8, bottom: 8 })
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
    } else if (this.hasMore) {
      Row({ space: 6 }) {
        LinDoMascot({
          state: 'refreshing',
          sizeVp: 22,
          compact: true,
          animate: false,
          enableAnimations: false,
          useIconArtwork: this.useIconArtwork,
          appIconArtwork: this.appIconArtwork
        })
        Text(this.moreText)
          .fontSize(12)
          .lineHeight(18)
          .fontColor(this.palette.inkSecondary)
      }
      .width('100%')
      .constraintSize({ minHeight: 52 })
      .padding({ left: 16, right: 16, top: 8, bottom: 8 })
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .stateStyles({
        normal: {
          .opacity(1.0)
        },
        pressed: {
          .opacity(0.68)
        }
      })
      .onClick(() => {
        this.onLoadMore();
      })
    } else {
      Row()
        .width('100%')
        .height(16)
    }
  }
}
