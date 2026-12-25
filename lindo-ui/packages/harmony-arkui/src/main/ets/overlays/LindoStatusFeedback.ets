// Lindo UI HarmonyOS NEXT — L4 Feedback: StatusBanner, EmptyState, ToastHost & OverlayStack (1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState,
  lindoWithAlpha
} from '../foundations/LindoTheme';
import { LindoButton, LindoIconButton } from '../primitives/LindoButton';
import { LindoSpinner } from '../primitives/LindoFeedbackPrimitives';

@Builder
function emptyFeedbackSlot(): void {
}

export type LindoStatusKind = 'info' | 'verify' | 'warning' | 'error' | 'success';
export type LindoStatusVariant = 'banner' | 'inline';

interface StatusVisualColors {
  readonly bg: string;
  readonly border: string;
  readonly fg: string;
  readonly iconTint: string;
}

function defaultStatusIconName(kind: LindoStatusKind): string {
  switch (kind) {
    case 'verify':
      return 'ShieldCheck';
    case 'warning':
    case 'error':
      return 'AlertTriangle';
    case 'success':
      return 'CheckCircle';
    case 'info':
    default:
      return 'InfoCircle';
  }
}

/**
 * LD-STATUS-BANNER: Unified status banner (`info | verify | warning | error | success`, `banner | inline`).
 * HARD REDLINE #4: `verify` ALWAYS renders neutral `verifyBg` + accent `verifyTint` shield — NEVER red danger.
 * Automatically centers vertically when `description` is omitted.
 */
@Component
export struct LindoStatusBanner {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop kind: LindoStatusKind = 'info';
  @Prop title: string = '';
  @Prop variant: LindoStatusVariant = 'banner';
  @Prop description: string = '';
  @Prop iconName: string = '';
  @Prop hideIcon: boolean = false;
  @Prop busy: boolean = false;
  @Prop actionLabel: string = '';
  @Prop hasActionSlot: boolean = false;
  @Prop testId: string = '';
  @BuilderParam actionSlot: () => void = emptyFeedbackSlot;
  onAction?: () => void = undefined;
  onDismiss?: () => void = undefined;

  private colors(): StatusVisualColors {
    const p = this.theme.palette;
    switch (this.kind) {
      case 'verify':
        return {
          bg: p.verifyBg,
          border: p.surface.hairline,
          fg: p.surface.inkPrimary,
          iconTint: p.verifyTint
        };
      case 'error':
        return {
          bg: p.semantic.dangerBg,
          border: p.semantic.dangerBorder,
          fg: p.semantic.danger,
          iconTint: p.semantic.danger
        };
      case 'warning':
        return {
          bg: p.semantic.warningBg,
          border: p.semantic.warningBorder,
          fg: p.semantic.warning,
          iconTint: p.semantic.warning
        };
      case 'success':
        return {
          bg: p.semantic.successBg,
          border: p.semantic.successRail,
          fg: p.semantic.success,
          iconTint: p.semantic.success
        };
      case 'info':
      default:
        return {
          bg: p.semantic.infoBg,
          border: p.surface.hairline,
          fg: p.semantic.info,
          iconTint: p.semantic.info
        };
    }
  }

  private hasDesc(): boolean {
    return this.description.length > 0;
  }

  private isInline(): boolean {
    return this.variant === 'inline';
  }

  private resolvedIcon(): string {
    return this.iconName.length > 0 ? this.iconName : defaultStatusIconName(this.kind);
  }

  build() {
    Row({ space: 10 }) {
      if (this.busy) {
        Column() {
          LindoSpinner({ sizeVp: 14, color: this.colors().iconTint })
        }
        .margin({ top: this.hasDesc() ? 2 : 0 })
      } else if (!this.hideIcon) {
        Column() {
          LindoIcon({
            name: this.resolvedIcon(),
            sizeVp: this.isInline() ? 15 : 16,
            color: this.colors().iconTint
          })
        }
        .margin({ top: this.hasDesc() ? 2 : 0 })
      }

      Column({ space: this.hasDesc() ? 2 : 0 }) {
        Text(this.title)
          .fontColor(
            this.isInline() && this.kind === 'verify'
              ? this.theme.palette.surface.inkSecondary
              : this.colors().fg
          )
          .fontSize(this.isInline() ? lindoMetaFp(12.5, this.theme) : lindoReadingFp(14, this.theme))
          .fontWeight(this.isInline() ? FontWeight.Normal : FontWeight.Medium)
        if (this.hasDesc()) {
          Text(this.description)
            .fontColor(this.theme.palette.surface.inkSecondary)
            .fontSize(lindoMetaFp(12, this.theme))
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.hasActionSlot) {
        this.actionSlot();
      } else if (this.actionLabel.length > 0 && this.onAction !== undefined) {
        if (this.isInline()) {
          Row({ space: 2 }) {
            Text(this.actionLabel)
              .fontColor(this.busy ? this.theme.palette.surface.inkSecondary : this.colors().iconTint)
              .fontSize(lindoMetaFp(12.5, this.theme))
              .fontWeight(FontWeight.Medium)
            if (!this.busy) {
              LindoIcon({
                name: 'ChevronRight',
                sizeVp: 13,
                color: this.colors().iconTint
              })
            }
          }
          .constraintSize({
            minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
            minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
          })
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .padding({ left: 6, right: 6 })
          .borderRadius(lindoRadiusVp('xs', this.theme))
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText(this.actionLabel)
          .onClick(() => {
            if (this.onAction !== undefined) {
              this.onAction();
            }
          })
        } else {
          LindoButton({
            text: this.actionLabel,
            buttonSize: 'sm',
            variant: 'tonal',
            onAction: this.onAction
          })
        }
      }

      if (this.onDismiss !== undefined) {
        LindoIconButton({
          iconName: 'Close',
          label: '关闭提示',
          buttonSize: 'sm',
          onAction: this.onDismiss
        })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: this.isInline() ? 38 : 0 })
    .alignItems(this.hasDesc() ? VerticalAlign.Top : VerticalAlign.Center)
    .padding(
      this.isInline()
        ? { left: 4, right: 4, top: 4, bottom: 4 }
        : { left: 12, right: 12, top: 10, bottom: 10 }
    )
    .borderRadius(this.isInline() ? 0 : lindoRadiusVp('sm', this.theme))
    .backgroundColor(this.isInline() ? Color.Transparent : this.colors().bg)
    .border(
      this.isInline()
        ? { width: 0 }
        : { width: LindoMetrics.HAIRLINE, color: this.colors().border }
    )
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}

/**
 * LD-EMPTY: Calm restrained empty state — clear message + optional illustration/icon + description + actions.
 */
@Component
export struct LindoEmptyState {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop title: string = '';
  @Prop description: string = '';
  @Prop iconName: string = '';
  @Prop compact: boolean = false;
  @Prop hasIllustration: boolean = false;
  @Prop hasAction: boolean = false;
  @Prop hasSecondaryAction: boolean = false;
  @Prop testId: string = '';
  @BuilderParam illustrationSlot: () => void = emptyFeedbackSlot;
  @BuilderParam action: () => void = emptyFeedbackSlot;
  @BuilderParam secondaryAction: () => void = emptyFeedbackSlot;

  build() {
    Column({ space: 8 }) {
      if (this.hasIllustration) {
        this.illustrationSlot();
      } else if (this.iconName.length > 0) {
        LindoIcon({
          name: this.iconName,
          sizeVp: this.compact ? 20 : 24,
          color: this.theme.palette.surface.inkTertiary
        })
      }
      Text(this.title)
        .fontColor(this.theme.palette.surface.inkSecondary)
        .fontSize(lindoReadingFp(14, this.theme))
        .fontWeight(FontWeight.Medium)
        .textAlign(TextAlign.Center)
      if (this.description.length > 0) {
        Text(this.description)
          .fontColor(this.theme.palette.surface.inkTertiary)
          .fontSize(lindoMetaFp(12, this.theme))
          .textAlign(TextAlign.Center)
          .constraintSize({ maxWidth: 320 })
      }
      if (this.hasAction || this.hasSecondaryAction) {
        Row({ space: 8 }) {
          if (this.hasAction) {
            this.action();
          }
          if (this.hasSecondaryAction) {
            this.secondaryAction();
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
      top: this.compact ? 24 : 40,
      bottom: this.compact ? 24 : 40
    })
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}

export type LindoToastTone = 'neutral' | 'success' | 'danger';
export type LindoToastPosition = 'bottom-center' | 'bottom-left';

export interface LindoToastItem {
  readonly id: string;
  readonly message: string;
  readonly tone?: LindoToastTone;
  readonly actionLabel?: string;
  readonly onAction?: () => void;
  readonly secondaryActionLabel?: string;
  readonly onSecondaryAction?: () => void;
  readonly durationMs?: number;
}

/**
 * Single-line pill toast / snackbar host paired with `LindoOverlayStack`.
 */
@Component
export struct LindoToastHost {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop toasts: LindoToastItem[] = [];
  @Prop toastPosition: LindoToastPosition = 'bottom-center';
  @Prop testId: string = '';
  onDismiss?: (id: string) => void = undefined;

  private resolveFg(tone?: LindoToastTone): string {
    const p = this.theme.palette;
    if (tone === 'success') {
      return p.semantic.success;
    }
    if (tone === 'danger') {
      return p.semantic.danger;
    }
    return p.surface.inkPrimary;
  }

  build() {
    if (this.toasts.length > 0) {
      Column({ space: 8 }) {
        ForEach(this.toasts, (t: LindoToastItem) => {
          Row({ space: 8 }) {
            if (t.tone === 'success') {
              LindoIcon({ name: 'CheckCircle', sizeVp: 14, color: this.resolveFg(t.tone) })
            } else if (t.tone === 'danger') {
              LindoIcon({ name: 'AlertTriangle', sizeVp: 14, color: this.resolveFg(t.tone) })
            }
            Text(t.message)
              .fontColor(this.resolveFg(t.tone))
              .fontSize(lindoMetaFp(12.5, this.theme))
              .fontWeight(FontWeight.Medium)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .flexShrink(1)
            if (t.actionLabel !== undefined && t.actionLabel.length > 0 && t.onAction !== undefined) {
              Row() {
                Text(t.actionLabel)
                  .fontColor(this.theme.palette.accent)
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
              .padding({ left: 6, right: 6 })
              .accessibilityRole(AccessibilityRoleType.BUTTON)
              .accessibilityText(t.actionLabel)
              .onClick(() => {
                if (t.onAction !== undefined) {
                  t.onAction();
                }
              })
            }
            if (
              t.secondaryActionLabel !== undefined &&
              t.secondaryActionLabel.length > 0 &&
              t.onSecondaryAction !== undefined
            ) {
              Row() {
                Text(t.secondaryActionLabel)
                  .fontColor(this.theme.palette.surface.inkSecondary)
                  .fontSize(lindoMetaFp(12.5, this.theme))
                  .maxLines(1)
              }
              .constraintSize({
                minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
                minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
              })
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .padding({ left: 6, right: 6 })
              .accessibilityRole(AccessibilityRoleType.BUTTON)
              .accessibilityText(t.secondaryActionLabel)
              .onClick(() => {
                if (t.onSecondaryAction !== undefined) {
                  t.onSecondaryAction();
                }
              })
            }
            if (this.onDismiss !== undefined) {
              Row() {
                LindoIcon({
                  name: 'Close',
                  sizeVp: 12,
                  color: lindoWithAlpha(this.resolveFg(t.tone), 0.7)
                })
              }
              .constraintSize({
                minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
                minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
              })
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .accessibilityRole(AccessibilityRoleType.BUTTON)
              .accessibilityText('关闭通知')
              .onClick(() => {
                if (this.onDismiss !== undefined) {
                  this.onDismiss(t.id);
                }
              })
            }
          }
          .alignItems(VerticalAlign.Center)
          .padding({ left: 14, right: 8, top: 2, bottom: 2 })
          .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
          .borderRadius(lindoRadiusVp('pill', this.theme))
          .backgroundColor(this.theme.palette.surface.elevatedSurface)
          .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
        }, (t: LindoToastItem) => t.id)
      }
      .width('100%')
      .padding({ left: 16, right: 16 })
      .alignItems(this.toastPosition === 'bottom-left' ? HorizontalAlign.Start : HorizontalAlign.Center)
      .id(this.testId.length > 0 ? this.testId : undefined)
    }
  }
}

/**
 * LD-TOAST (`LindoOverlayStack`): Single vertical priority-ordered bottom overlay queue
 * preventing session banners, verify bars, new-topic pills, toasts & reader nav bars from colliding.
 */
@Component
export struct LindoOverlayStack {
  @Prop toasts: LindoToastItem[] = [];
  @Prop toastPosition: LindoToastPosition = 'bottom-center';
  @Prop hasTopBanner: boolean = false;
  @Prop hasFloatingPill: boolean = false;
  @Prop hasReaderNav: boolean = false;
  @Prop testId: string = '';
  @BuilderParam topBanner: () => void = emptyFeedbackSlot;
  @BuilderParam floatingPill: () => void = emptyFeedbackSlot;
  @BuilderParam readerNav: () => void = emptyFeedbackSlot;
  onDismissToast?: (id: string) => void = undefined;

  build() {
    Column({ space: 8 }) {
      if (this.toasts.length > 0) {
        LindoToastHost({
          toasts: this.toasts,
          toastPosition: this.toastPosition,
          onDismiss: this.onDismissToast
        })
      }
      if (this.hasTopBanner) {
        Row() {
          this.topBanner();
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
      }
      if (this.hasFloatingPill) {
        Row() {
          this.floatingPill();
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
      }
      if (this.hasReaderNav) {
        Row() {
          this.readerNav();
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16 })
    .alignItems(HorizontalAlign.Center)
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
