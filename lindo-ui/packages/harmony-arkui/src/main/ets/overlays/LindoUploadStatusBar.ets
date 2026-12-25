// Lindo UI HarmonyOS NEXT — L4 Overlay: LindoUploadStatusBar (LD-UPLOAD-STATUS / LD-212, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoBadge } from '../primitives/LindoBadge';
import { LindoButton, LindoIconButton } from '../primitives/LindoButton';
import { LindoSpinner } from '../primitives/LindoFeedbackPrimitives';
import { LindoProgressBar } from '../primitives/LindoProgressBar';

@Builder
function emptyUploadThumbSlot(): void {
}

export type LindoUploadStatus = 'pending' | 'uploading' | 'failed' | 'needsVerify';

/**
 * LD-UPLOAD-STATUS: Unified inline upload status bar (pending / uploading / failed / needsVerify).
 * Direct fix for LD-212: explicit error visibility + one-tap retry & dismiss.
 * HARD REDLINE #4: `needsVerify` ALWAYS uses neutral `verifyBg` + `verifyTint` ShieldCheck + `tonal` CTA (NEVER red).
 */
@Component
export struct LindoUploadStatusBar {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop status: LindoUploadStatus = 'uploading';
  @Prop fileName: string = '';
  /** Determinate [0, 1] upload progress; < 0 renders indeterminate bar. */
  @Prop progress: number = -1;
  @Prop errorText: string = '';
  @Prop thumbnailUrl: string = '';
  @Prop count: number = 0;
  @Prop retryLabel: string = '';
  @Prop hasThumbnailSlot: boolean = false;
  @Prop testId: string = '';
  @BuilderParam thumbnailSlot: () => void = emptyUploadThumbSlot;
  onRetry?: () => void = undefined;
  onCancel?: () => void = undefined;
  onDismiss?: () => void = undefined;

  private resolveBg(): string {
    const p = this.theme.palette;
    if (this.status === 'needsVerify') {
      return p.verifyBg;
    }
    if (this.status === 'failed') {
      return p.semantic.dangerBg;
    }
    return p.surface.subtleSurface;
  }

  private resolveBorder(): string {
    const p = this.theme.palette;
    if (this.status === 'failed') {
      return p.semantic.dangerBorder;
    }
    return p.surface.hairline;
  }

  private resolveTitleColor(): string {
    const p = this.theme.palette;
    if (this.status === 'failed') {
      return p.semantic.danger;
    }
    return p.surface.inkPrimary;
  }

  private resolvedRetryLabel(): string {
    if (this.retryLabel.length > 0) {
      return this.retryLabel;
    }
    return this.status === 'needsVerify' ? '去验证' : '重试';
  }

  private resolvedTitle(): string {
    if (this.fileName.trim().length > 0) {
      return this.fileName.trim();
    }
    if (this.status === 'pending') {
      return '等待上传…';
    }
    if (this.status === 'uploading') {
      return '正在上传…';
    }
    if (this.status === 'needsVerify') {
      return '需要完成站点验证后继续上传';
    }
    return '上传失败';
  }

  private showErrorDetail(): boolean {
    return (this.status === 'failed' || this.status === 'needsVerify') && this.errorText.trim().length > 0;
  }

  private isInFlight(): boolean {
    return this.status === 'pending' || this.status === 'uploading';
  }

  @Builder
  private leadingVisual(): void {
    if (this.hasThumbnailSlot) {
      this.thumbnailSlot();
    } else if (this.thumbnailUrl.length > 0) {
      Image(this.thumbnailUrl)
        .width(32)
        .height(32)
        .objectFit(ImageFit.Cover)
        .borderRadius(lindoRadiusVp('xs', this.theme))
        .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
    } else if (this.status === 'pending') {
      LindoSpinner({ sizeVp: 14, color: this.theme.palette.surface.inkSecondary })
    } else if (this.status === 'needsVerify') {
      LindoIcon({ name: 'ShieldCheck', sizeVp: 16, color: this.theme.palette.verifyTint })
    } else if (this.status === 'failed') {
      LindoIcon({ name: 'AlertTriangle', sizeVp: 16, color: this.theme.palette.semantic.danger })
    } else {
      LindoIcon({ name: 'Paperclip', sizeVp: 16, color: this.theme.palette.accent })
    }
  }

  build() {
    Row({ space: 10 }) {
      this.leadingVisual();

      Column({ space: 4 }) {
        Row({ space: 6 }) {
          Text(this.resolvedTitle())
            .fontColor(this.resolveTitleColor())
            .fontSize(lindoReadingFp(13.5, this.theme))
            .fontWeight(FontWeight.Medium)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          if (this.count > 1) {
            LindoBadge({
              kind: 'semantic',
              tone: 'neutral',
              text: `共 ${this.count} 项`
            })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.status === 'uploading') {
          LindoProgressBar({
            progress: this.progress,
            barHeight: 3,
            tone: 'accent',
            showPercent: this.progress >= 0
          })
        } else if (this.showErrorDetail()) {
          Text(this.errorText)
            .fontColor(
              this.status === 'failed'
                ? this.theme.palette.semantic.danger
                : this.theme.palette.surface.inkSecondary
            )
            .fontSize(lindoMetaFp(12, this.theme))
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Row({ space: 4 }) {
        if ((this.status === 'failed' || this.status === 'needsVerify') && this.onRetry !== undefined) {
          LindoButton({
            text: this.resolvedRetryLabel(),
            buttonSize: 'sm',
            variant: 'tonal',
            onAction: this.onRetry
          })
        }

        if (this.isInFlight() && this.onCancel !== undefined) {
          LindoIconButton({
            iconName: 'Close',
            label: '取消上传',
            buttonSize: 'sm',
            onAction: this.onCancel
          })
        } else if (!this.isInFlight() && this.onDismiss !== undefined) {
          LindoIconButton({
            iconName: 'Close',
            label: '关闭上传提示',
            buttonSize: 'sm',
            onAction: this.onDismiss
          })
        }
      }
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ left: 12, right: 6, top: 8, bottom: 8 })
    .borderRadius(lindoRadiusVp('sm', this.theme))
    .backgroundColor(this.resolveBg())
    .border({ width: LindoMetrics.HAIRLINE, color: this.resolveBorder() })
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
