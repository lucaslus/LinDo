// Lindo UI HarmonyOS NEXT — L4 Overlays: LoadStateFooter, LoadFailure, ExternalLinkDialog (1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoCheckbox } from '../forms/LindoToggle';
import { LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoButton } from '../primitives/LindoButton';
import { LindoCopyAction } from '../primitives/LindoCommunityPrimitives';
import { LindoSpinner } from '../primitives/LindoFeedbackPrimitives';
import { LindoModalShell } from './LindoModalShell';
import { LindoStatusBanner } from './LindoStatusFeedback';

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
  onRetry?: () => void = undefined;

  build() {
    if (this.state !== 'idle') {
      Row({ space: 8 }) {
        if (this.state === 'loading') {
          LindoSpinner({ sizeVp: 14, color: this.theme.palette.surface.inkTertiary })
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
 * LD-LOAD-FAILURE: Unified load failure panel with primary retry + optional secondary escape action.
 */
@Component
export struct LindoLoadFailure {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop title: string = '暂时无法加载内容';
  @Prop description: string = '';
  @Prop retryLabel: string = '重新加载';
  @Prop compact: boolean = false;
  @Prop hasSecondaryAction: boolean = false;
  @BuilderParam secondaryAction: () => void = emptyLoadSlot;
  onRetry?: () => void = undefined;

  build() {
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
      if (this.onRetry !== undefined || this.hasSecondaryAction) {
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
 * LD-EXTERNAL-LINK: External URL safety confirmation dialog built on `LindoModalShell(compact)`.
 */
@Component
export struct LindoExternalLinkDialog {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop @Watch('resetChoice') open: boolean = false;
  @Prop @Watch('resetChoice') url: string = '';
  @Prop hostname: string = '';
  @Prop risky: boolean = false;
  @Prop riskReason: string = '';
  @Prop allowRememberHost: boolean = true;
  onConfirm?: (rememberHost: boolean) => void = undefined;
  onCancel?: () => void = undefined;

  @State private rememberHost: boolean = false;

  private resetChoice(): void {
    this.rememberHost = false;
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
      text: '继续访问',
      variant: this.risky ? 'danger' : 'primary',
      trailingIcon: 'ExternalLink',
      onAction: () => {
        if (this.onConfirm !== undefined) {
          this.onConfirm(this.rememberHost);
        }
      }
    })
  }

  @Builder
  private dialogBody(): void {
    Column({ space: 12 }) {
      if (this.risky && this.riskReason.length > 0) {
        LindoStatusBanner({
          kind: 'warning',
          title: this.riskReason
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

      if (this.allowRememberHost && !this.risky) {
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
      iconName: this.risky ? 'AlertTriangle' : 'Globe',
      title: this.risky ? '注意外部链接风险' : '即将离开 LINUX DO',
      subtitle: `目标域名：${this.resolvedHost()}`,
      hasFooter: true,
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
