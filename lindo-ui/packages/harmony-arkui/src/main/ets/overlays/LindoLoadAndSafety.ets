// Lindo UI HarmonyOS NEXT — L4 Overlays: LoadStateFooter, PageLoader, LoadFailure, ExternalLinkDialog (1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoCheckbox } from '../forms/LindoToggle';
import {
  LindoBrandVariant,
  LindoExternalLinkTier,
  LindoIconRegistry,
  LindoPageLoaderStyle,
  LindoPageLoaderVariant,
  LindoSharedMotionTicker,
  parseLindoPageLoaderStyle,
  resolveLindoExternalLinkTier
} from '../foundations/LindoExtensibility';
import { LindoBrandMark, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState,
  lindoWithAlpha
} from '../foundations/LindoTheme';
import { LindoButton } from '../primitives/LindoButton';
import { LindoCopyAction } from '../primitives/LindoCommunityPrimitives';
import { LindoSpinner } from '../primitives/LindoFeedbackPrimitives';
import { LindoModalShell } from './LindoModalShell';
import { LindoStatusBanner } from './LindoStatusFeedback';

export { LindoExternalLinkTier };

@Builder
function emptyLoadSlot(): void {
}

export type LindoLoadFooterState = 'idle' | 'loading' | 'end' | 'error';

/**
 * LD-LOAD-FOOTER: Calm linear pagination footer (loading / end / error with inline retry / idle).
 */
@Component
export struct LindoLoadStateFooter {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop state: LindoLoadFooterState = 'idle';
  @Prop loadingLabel: string = '正在加载更多…';
  @Prop endLabel: string = '已展示全部内容';
  @Prop errorLabel: string = '加载失败';
  @Prop retryLabel: string = '重试';
  @Prop animated: boolean = true;
  onRetry?: () => void = undefined;

  build() {
    if (this.state !== 'idle') {
      Row({ space: 8 }) {
        if (this.state === 'loading') {
          LindoSpinner({
            sizeVp: 14,
            color: this.theme.palette.surface.inkTertiary,
            animated: this.animated
          })
          Text(this.loadingLabel)
            .fontColor(this.theme.palette.surface.inkTertiary)
            .fontSize(lindoMetaFp(12, this.theme))
        } else if (this.state === 'end') {
          Text(`— ${this.endLabel} —`)
            .fontColor(this.theme.palette.surface.inkTertiary)
            .fontSize(lindoMetaFp(12, this.theme))
        } else if (this.state === 'error') {
          Text(this.errorLabel)
            .fontColor(this.theme.palette.semantic.danger)
            .fontSize(lindoMetaFp(12, this.theme))
          if (this.onRetry !== undefined) {
            LindoButton({
              text: this.retryLabel,
              buttonSize: 'sm',
              variant: 'tonal',
              onAction: this.onRetry
            })
          }
        }
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .padding({ left: 16, right: 16, top: 16, bottom: 16 })
    }
  }
}

/**
 * LD-PAGE-LOADER: Theme- & brand-linked full-page / section loader (Redline #6 calm linear orbit + breathing emblem).
 * Automatically honours `ThemePack.extensions["loadingVariant"]` & `extensions["loadingIcon"]`,
 * `theme.defaults.pageLoaderVariant` / `loadingAnimated`, `theme.reduceMotion`, and custom `@BuilderParam indicator`.
 */
@Component
export struct LindoPageLoader {
  @Consume('lindoTheme') @Watch('syncMotionSubscription') theme: LindoThemeState;
  @Prop label: string = '加载中…';
  @Prop description: string = '';
  @Prop @Watch('syncMotionSubscription') variant: LindoPageLoaderVariant = 'auto';
  @Prop @Watch('syncMotionSubscription') loadingStyle: LindoPageLoaderStyle = 'auto';
  @Prop brandVariant: LindoBrandVariant = 'auto';
  @Prop @Watch('syncMotionSubscription') animated: boolean = true;
  @Prop compact: boolean = false;
  @Prop @Watch('syncMotionSubscription') hasIndicator: boolean = false;
  @Prop testId: string = '';
  @BuilderParam indicator: () => void = emptyLoadSlot;

  @State private orbitAngle: number = 0;
  @State private brandPulseHigh: boolean = true;
  @State private iconRegistryRevision: number = 0;

  private spinSubscribed: boolean = false;
  private brandPulseSubscribed: boolean = false;
  private spinTick: () => void = () => {
    this.orbitAngle += 360;
  };
  private brandPulseTick: () => void = () => {
    this.brandPulseHigh = !this.brandPulseHigh;
  };
  private iconChangeListener: () => void = () => {
    this.iconRegistryRevision += 1;
  };

  private effectiveAnimated(): boolean {
    return !this.theme.reduceMotion && this.animated && this.theme.defaults.loadingAnimated;
  }

  private resolvedVariant(): LindoPageLoaderVariant {
    if (this.variant !== 'auto') {
      return this.variant;
    }
    const extRaw: string | undefined = this.theme.extension('loadingVariant');
    if (extRaw !== undefined) {
      const normalized: string = extRaw.trim().toLowerCase();
      if (normalized === 'spinner') {
        return 'spinner';
      }
      if (normalized === 'brand') {
        return 'brand';
      }
    }
    return this.theme.defaults.pageLoaderVariant === 'spinner' ? 'spinner' : 'brand';
  }

  private resolvedBrandVariant(): LindoBrandVariant {
    return this.brandVariant !== 'auto' ? this.brandVariant : this.theme.defaults.brandVariant;
  }

  private resolvedLoadingStyle(): LindoPageLoaderStyle {
    if (this.loadingStyle !== 'auto') {
      return this.loadingStyle;
    }
    const extStyle: LindoPageLoaderStyle | undefined = parseLindoPageLoaderStyle(this.theme.extension('loadingStyle'));
    if (extStyle !== undefined) {
      return extStyle;
    }
    return this.theme.defaults.pageLoaderStyle !== 'auto' ? this.theme.defaults.pageLoaderStyle : 'amber-comet';
  }

  private resolvedThemeIconName(): string | undefined {
    void this.iconRegistryRevision;
    const raw: string | undefined = this.theme.extension('loadingIcon');
    if (raw === undefined) {
      return undefined;
    }
    const trimmed: string = raw.trim();
    if (trimmed.length === 0) {
      return undefined;
    }
    return LindoIconRegistry.resolve(trimmed) !== undefined ? trimmed : undefined;
  }

  private unsubscribeMotion(): void {
    if (this.spinSubscribed) {
      LindoSharedMotionTicker.unsubscribeSpin(this.spinTick);
      this.spinSubscribed = false;
    }
    if (this.brandPulseSubscribed) {
      LindoSharedMotionTicker.unsubscribeBrandPulse(this.brandPulseTick);
      this.brandPulseSubscribed = false;
    }
  }

  private syncMotionSubscription(): void {
    const needsBrandMotion: boolean = !this.hasIndicator && this.resolvedVariant() === 'brand' && this.effectiveAnimated();
    if (needsBrandMotion) {
      if (!this.spinSubscribed) {
        this.orbitAngle += 360;
        LindoSharedMotionTicker.subscribeSpin(this.spinTick);
        this.spinSubscribed = true;
      }
      if (!this.brandPulseSubscribed) {
        LindoSharedMotionTicker.subscribeBrandPulse(this.brandPulseTick);
        this.brandPulseSubscribed = true;
      }
    } else {
      this.unsubscribeMotion();
      this.orbitAngle = 0;
      this.brandPulseHigh = true;
    }
  }

  aboutToAppear(): void {
    LindoIconRegistry.subscribe(this.iconChangeListener);
    this.syncMotionSubscription();
  }

  aboutToDisappear(): void {
    LindoIconRegistry.unsubscribe(this.iconChangeListener);
    this.unsubscribeMotion();
  }

  build() {
    Column({ space: 10 }) {
      if (this.hasIndicator) {
        this.indicator();
      } else if (this.resolvedVariant() === 'spinner') {
        LindoSpinner({
          sizeVp: this.compact ? 20 : 26,
          color: this.theme.palette.accent,
          label: this.label.length > 0 ? this.label : '加载中',
          animated: this.animated
        })
      } else {
        Stack({ alignContent: Alignment.Center }) {
          if (this.resolvedLoadingStyle() === 'ink-pulse') {
            Column()
              .width(this.compact ? 34 : 42)
              .height(this.compact ? 34 : 42)
              .borderRadius(this.compact ? 17 : 21)
              .border({
                width: 1,
                style: BorderStyle.Dashed,
                color: lindoWithAlpha(this.theme.palette.accent, 0.55)
              })
              .scale({
                x: this.effectiveAnimated() ? (this.brandPulseHigh ? 1.05 : 0.94) : 1.0,
                y: this.effectiveAnimated() ? (this.brandPulseHigh ? 1.05 : 0.94) : 1.0
              })
              .opacity(this.effectiveAnimated() ? (this.brandPulseHigh ? 0.85 : 0.38) : 0.55)
              .animation(
                !this.effectiveAnimated()
                  ? undefined
                  : { duration: LindoMetrics.MOTION_BRAND_PULSE_MS, curve: Curve.EaseInOut }
              )
          }

          Progress({
            value: this.resolvedLoadingStyle() === 'hairline-orbit' ? 20 : 28,
            total: 100,
            type: ProgressType.Ring
          })
            .width(this.compact ? 44 : 54)
            .height(this.compact ? 44 : 54)
            .color(this.theme.palette.accent)
            .backgroundColor(lindoWithAlpha(this.theme.palette.accent, this.resolvedLoadingStyle() === 'hairline-orbit' ? 0.12 : 0.16))
            .style({ strokeWidth: this.resolvedLoadingStyle() === 'hairline-orbit' ? 1.5 : 2.1 })
            .rotate({ angle: this.effectiveAnimated() ? this.orbitAngle : 0 })
            .animation(
              !this.effectiveAnimated()
                ? undefined
                : { duration: LindoMetrics.MOTION_REFRESH_SPIN_MS, curve: Curve.Linear }
            )

          if (this.resolvedLoadingStyle() === 'ember-snow' || this.resolvedLoadingStyle() === 'lantern-glow') {
            Stack({ alignContent: Alignment.Top }) {
              Column()
                .width(this.resolvedLoadingStyle() === 'lantern-glow' ? 4.5 : 4)
                .height(this.resolvedLoadingStyle() === 'lantern-glow' ? 4.5 : 4)
                .borderRadius(3)
                .backgroundColor(
                  this.resolvedLoadingStyle() === 'lantern-glow'
                    ? this.theme.palette.semantic.likeFg
                    : this.theme.palette.surface.inkPrimary
                )
            }
            .width(this.compact ? 44 : 54)
            .height(this.compact ? 44 : 54)
            .rotate({
              angle: this.effectiveAnimated()
                ? (this.resolvedLoadingStyle() === 'ember-snow' ? -this.orbitAngle * 0.5 : this.orbitAngle * 0.6)
                : 0
            })
            .animation(
              !this.effectiveAnimated()
                ? undefined
                : { duration: LindoMetrics.MOTION_COMET_SPIN_MS, curve: Curve.Linear }
            )
          }

          Row() {
            if (this.resolvedThemeIconName() !== undefined) {
              Row() {
                LindoIcon({
                  name: this.resolvedThemeIconName() ?? 'Sparkles',
                  sizeVp: this.compact ? 18 : 22,
                  color: this.theme.palette.accent
                })
              }
              .width(this.compact ? 26 : 32)
              .height(this.compact ? 26 : 32)
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .borderRadius(lindoRadiusVp('sm', this.theme))
              .backgroundColor(lindoWithAlpha(this.theme.palette.accent, 0.12))
              .border({
                width: LindoMetrics.HAIRLINE,
                color: lindoWithAlpha(this.theme.palette.accent, 0.28)
              })
            } else {
              LindoBrandMark({
                variant: this.resolvedBrandVariant(),
                sizeVp: this.compact ? 26 : 32
              })
            }
          }
          .opacity(this.effectiveAnimated() ? (this.brandPulseHigh ? 1.0 : 0.86) : 1.0)
          .scale({
            x: this.effectiveAnimated() ? (this.brandPulseHigh ? 1.02 : 0.97) : 1.0,
            y: this.effectiveAnimated() ? (this.brandPulseHigh ? 1.02 : 0.97) : 1.0
          })
          .animation(
            !this.effectiveAnimated()
              ? undefined
              : { duration: LindoMetrics.MOTION_BRAND_PULSE_MS - 100, curve: Curve.EaseInOut }
          )
        }
        .width(this.compact ? 44 : 54)
        .height(this.compact ? 44 : 54)
      }

      if (this.label.length > 0) {
        Text(this.label)
          .fontColor(this.theme.palette.surface.inkSecondary)
          .fontSize(lindoMetaFp(this.compact ? 12 : 13, this.theme))
          .fontWeight(FontWeight.Medium)
          .textAlign(TextAlign.Center)
      }
      if (this.description.length > 0) {
        Text(this.description)
          .fontColor(this.theme.palette.surface.inkTertiary)
          .fontSize(lindoMetaFp(12, this.theme))
          .textAlign(TextAlign.Center)
          .constraintSize({ maxWidth: 300 })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .padding({
      left: 24,
      right: 24,
      top: this.compact ? 20 : 44,
      bottom: this.compact ? 20 : 44
    })
    .accessibilityGroup(true)
    .accessibilityText(this.label.length > 0 ? this.label : '加载中')
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}

export type LindoLoadFailureVariant = 'panel' | 'inline';

/**
 * LD-LOAD-FAILURE: Unified load failure panel or horizontal `inline` row with primary retry + dual secondary escape action.
 */
@Component
export struct LindoLoadFailure {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop title: string = '暂时无法加载内容';
  @Prop description: string = '';
  @Prop retryLabel: string = '重新加载';
  @Prop secondaryActionLabel: string = '';
  @Prop variant: LindoLoadFailureVariant = 'panel';
  @Prop compact: boolean = false;
  @Prop hasSecondaryAction: boolean = false;
  @Prop testId: string = '';
  @BuilderParam secondaryAction: () => void = emptyLoadSlot;
  onRetry?: () => void = undefined;
  onSecondaryAction?: () => void = undefined;

  private hasInlineSecondaryButton(): boolean {
    return this.secondaryActionLabel.length > 0 && this.onSecondaryAction !== undefined;
  }

  build() {
    if (this.variant === 'inline') {
      Row({ space: 10 }) {
        LindoIcon({
          name: 'AlertTriangle',
          sizeVp: 16,
          color: this.theme.palette.surface.inkTertiary
        })
        Column({ space: this.description.length > 0 ? 2 : 0 }) {
          Text(this.title)
            .fontColor(this.theme.palette.surface.inkPrimary)
            .fontSize(lindoReadingFp(13.5, this.theme))
            .fontWeight(FontWeight.Medium)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.description.length > 0) {
            Text(this.description)
              .fontColor(this.theme.palette.surface.inkTertiary)
              .fontSize(lindoMetaFp(12, this.theme))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Row({ space: 6 }) {
          if (this.onRetry !== undefined) {
            LindoButton({
              text: this.retryLabel,
              buttonSize: 'sm',
              variant: 'tonal',
              leadingIcon: 'Refresh',
              onAction: this.onRetry
            })
          }
          if (this.hasSecondaryAction) {
            this.secondaryAction();
          } else if (this.hasInlineSecondaryButton()) {
            LindoButton({
              text: this.secondaryActionLabel,
              buttonSize: 'sm',
              variant: 'ghost',
              onAction: this.onSecondaryAction
            })
          }
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 12, right: 8, top: 8, bottom: 8 })
      .borderRadius(lindoRadiusVp('sm', this.theme))
      .backgroundColor(this.theme.palette.surface.subtleSurface)
      .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
      .id(this.testId.length > 0 ? this.testId : undefined)
    } else {
      Column({ space: 8 }) {
        LindoIcon({
          name: 'AlertTriangle',
          sizeVp: this.compact ? 20 : 24,
          color: this.theme.palette.surface.inkTertiary
        })
        Text(this.title)
          .fontColor(this.theme.palette.surface.inkPrimary)
          .fontSize(lindoReadingFp(14, this.theme))
          .fontWeight(FontWeight.Medium)
          .textAlign(TextAlign.Center)
        if (this.description.length > 0) {
          Text(this.description)
            .fontColor(this.theme.palette.surface.inkTertiary)
            .fontSize(lindoMetaFp(12, this.theme))
            .textAlign(TextAlign.Center)
            .constraintSize({ maxWidth: 340 })
        }
        if (this.onRetry !== undefined || this.hasSecondaryAction || this.hasInlineSecondaryButton()) {
          Row({ space: 8 }) {
            if (this.onRetry !== undefined) {
              LindoButton({
                text: this.retryLabel,
                buttonSize: 'sm',
                variant: 'primary',
                leadingIcon: 'Refresh',
                onAction: this.onRetry
              })
            }
            if (this.hasSecondaryAction) {
              this.secondaryAction();
            } else if (this.hasInlineSecondaryButton()) {
              LindoButton({
                text: this.secondaryActionLabel,
                buttonSize: 'sm',
                variant: 'tonal',
                onAction: this.onSecondaryAction
              })
            }
          }
          .margin({ top: 6 })
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
      .padding({
        left: 24,
        right: 24,
        top: this.compact ? 24 : 44,
        bottom: this.compact ? 24 : 44
      })
      .id(this.testId.length > 0 ? this.testId : undefined)
    }
  }
}

function parseExternalHostFallback(url: string): string {
  let clean: string = url.trim();
  if (clean.startsWith('https://')) {
    clean = clean.slice(8);
  } else if (clean.startsWith('http://')) {
    clean = clean.slice(7);
  }
  const slashIdx: number = clean.indexOf('/');
  if (slashIdx >= 0) {
    clean = clean.slice(0, slashIdx);
  }
  const qIdx: number = clean.indexOf('?');
  if (qIdx >= 0) {
    clean = clean.slice(0, qIdx);
  }
  const hIdx: number = clean.indexOf('#');
  if (hIdx >= 0) {
    clean = clean.slice(0, hIdx);
  }
  return clean.length > 0 ? clean : '外部站点';
}

/**
 * LD-EXTERNAL-LINK: 3-tier (`safe | external | risky`) external URL safety confirmation dialog
 * built on `LindoModalShell(compact)` with backwards-compatible deprecated `risky` fallback (Blocker #7).
 */
@Component
export struct LindoExternalLinkDialog {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop @Watch('resetChoice') open: boolean = false;
  @Prop @Watch('resetChoice') url: string = '';
  @Prop hostname: string = '';
  @Prop tier: LindoExternalLinkTier = 'external';
  /** Deprecated legacy boolean alias; prefer `tier = 'risky'`. */
  @Prop risky: boolean = false;
  @Prop riskReason: string = '';
  @Prop allowRememberHost: boolean = true;
  @Prop testId: string = '';
  onConfirm?: (rememberHost: boolean) => void = undefined;
  onCancel?: () => void = undefined;

  @State private rememberHost: boolean = false;

  private resetChoice(): void {
    this.rememberHost = false;
  }

  private resolvedTier(): LindoExternalLinkTier {
    return resolveLindoExternalLinkTier(this.tier, this.risky);
  }

  private isRiskyTier(): boolean {
    return this.resolvedTier() === 'risky';
  }

  private resolvedIconName(): string {
    const t: LindoExternalLinkTier = this.resolvedTier();
    if (t === 'safe') {
      return 'ShieldCheck';
    }
    if (t === 'risky') {
      return 'AlertTriangle';
    }
    return 'Globe';
  }

  private resolvedIconTint(): string {
    const t: LindoExternalLinkTier = this.resolvedTier();
    if (t === 'safe') {
      return this.theme.palette.semantic.success;
    }
    if (t === 'risky') {
      return this.theme.palette.semantic.danger;
    }
    return this.theme.palette.accent;
  }

  private resolvedTitle(): string {
    const t: LindoExternalLinkTier = this.resolvedTier();
    if (t === 'safe') {
      return '外部链接确认';
    }
    if (t === 'risky') {
      return '注意外部链接风险';
    }
    return '即将离开 LINUX DO';
  }

  private resolvedConfirmLabel(): string {
    return this.resolvedTier() === 'safe' ? '前往链接' : '继续访问';
  }

  private resolvedRiskMessage(): string {
    return this.riskReason.trim().length > 0
      ? this.riskReason.trim()
      : '该链接存在潜在安全风险，请谨慎访问';
  }

  private resolvedHost(): string {
    return this.hostname.trim().length > 0 ? this.hostname.trim() : parseExternalHostFallback(this.url);
  }

  @Builder
  private footerButtons(): void {
    LindoButton({
      text: '取消',
      variant: 'tonal',
      onAction: () => {
        if (this.onCancel !== undefined) {
          this.onCancel();
        }
      }
    })
    LindoButton({
      text: this.resolvedConfirmLabel(),
      variant: this.isRiskyTier() ? 'danger' : 'primary',
      trailingIcon: 'ExternalLink',
      onAction: () => {
        if (this.onConfirm !== undefined) {
          this.onConfirm(!this.isRiskyTier() && this.rememberHost);
        }
      }
    })
  }

  @Builder
  private dialogBody(): void {
    Column({ space: 12 }) {
      if (this.isRiskyTier()) {
        LindoStatusBanner({
          kind: 'warning',
          title: this.resolvedRiskMessage()
        })
      }

      Row({ space: 6 }) {
        Text(this.url)
          .fontColor(this.theme.palette.surface.inkSecondary)
          .fontSize(lindoMetaFp(12, this.theme))
          .fontFamily('monospace')
          .layoutWeight(1)
        LindoCopyAction({
          text: this.url,
          label: '复制链接'
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 12, right: 4, top: 8, bottom: 8 })
      .borderRadius(lindoRadiusVp('sm', this.theme))
      .backgroundColor(this.theme.palette.surface.subtleSurface)
      .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })

      if (this.allowRememberHost && !this.isRiskyTier()) {
        LindoCheckbox({
          checked: this.rememberHost,
          label: `信任 ${this.resolvedHost()}，以后不再提示`,
          onCheckedChange: (next: boolean) => {
            this.rememberHost = next;
          }
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    LindoModalShell({
      open: this.open,
      modalSize: 'compact',
      iconName: this.resolvedIconName(),
      iconTint: this.resolvedIconTint(),
      title: this.resolvedTitle(),
      subtitle: `目标域名：${this.resolvedHost()}`,
      hasFooter: true,
      testId: this.testId,
      footer: () => {
        this.footerButtons();
      },
      content: () => {
        this.dialogBody();
      },
      onDismiss: this.onCancel
    })
  }
}
