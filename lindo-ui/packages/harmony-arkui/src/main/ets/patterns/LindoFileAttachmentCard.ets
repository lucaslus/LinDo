// Lindo UI HarmonyOS NEXT — L5 Pattern: LindoFileAttachmentCard (LD-ATTACHMENT-CARD, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoDivider, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoButton, LindoIconButton } from '../primitives/LindoButton';
import { LindoSkeleton, LindoSpinner } from '../primitives/LindoFeedbackPrimitives';

@Builder
function emptyAttachmentSlot(): void {
}

export type LindoAttachmentKind = 'file' | 'image';
export type LindoAttachmentState = 'ready' | 'loading' | 'failed';

/**
 * LD-ATTACHMENT-CARD: Dual-variant attachment display (`file` compact capsule or `image` thumbnail card)
 * supporting `ready` / `loading` / `failed` states, retry overlay, and strict sibling action/remove buttons
 * (ZERO nested buttons; `>= 44×44vp` interactive targets).
 */
@Component
export struct LindoFileAttachmentCard {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop kind: LindoAttachmentKind = 'file';
  @Prop fileName: string = '';
  @Prop fileSizeLabel: string = '';
  @Prop thumbnailUrl: string = '';
  @Prop state: LindoAttachmentState = 'ready';
  @Prop errorText: string = '';
  @Prop hasImageSlot: boolean = false;
  @Prop testId: string = '';
  @BuilderParam imageSlot: () => void = emptyAttachmentSlot;
  onAction?: () => void = undefined;
  onRetry?: () => void = undefined;
  onRemove?: () => void = undefined;

  private resolvedError(): string {
    return this.errorText.trim().length > 0 ? this.errorText.trim() : '加载失败';
  }

  private canTapMain(): boolean {
    return this.state === 'ready' && this.onAction !== undefined;
  }

  private resolveBorderColor(): string {
    return this.state === 'failed'
      ? this.theme.palette.semantic.dangerBorder
      : this.theme.palette.surface.hairline;
  }

  build() {
    if (this.kind === 'image') {
      Column({ space: 0 }) {
        // Preview surface — strict sibling to bottom filename & remove bar
        Stack({ alignContent: Alignment.Center }) {
          if (this.state === 'loading') {
            LindoSkeleton({ heightVp: 112 })
            LindoSpinner({ sizeVp: 18, color: this.theme.palette.accent })
          } else if (this.state === 'failed') {
            Column({ space: 6 }) {
              LindoIcon({
                name: 'AlertTriangle',
                sizeVp: 18,
                color: this.theme.palette.semantic.danger
              })
              Text(this.resolvedError())
                .fontColor(this.theme.palette.semantic.danger)
                .fontSize(lindoMetaFp(11.5, this.theme))
                .maxLines(2)
                .textAlign(TextAlign.Center)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              if (this.onRetry !== undefined) {
                LindoButton({
                  text: '重试',
                  variant: 'tonal',
                  buttonSize: 'sm',
                  onAction: this.onRetry
                })
              }
            }
            .width('100%')
            .constraintSize({ minHeight: 112 })
            .padding(8)
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
            .backgroundColor(this.theme.palette.semantic.dangerBg)
          } else {
            Stack({ alignContent: Alignment.Center }) {
              if (this.hasImageSlot) {
                this.imageSlot();
              } else if (this.thumbnailUrl.length > 0) {
                Image(this.thumbnailUrl)
                  .width('100%')
                  .height(112)
                  .objectFit(ImageFit.Cover)
              } else {
                LindoIcon({
                  name: 'Image',
                  sizeVp: 26,
                  color: this.theme.palette.surface.inkTertiary
                })
              }
            }
            .width('100%')
            .height(112)
            .accessibilityRole(this.canTapMain() ? AccessibilityRoleType.BUTTON : AccessibilityRoleType.IMAGE)
            .accessibilityText(this.fileName.length > 0 ? `查看图片 ${this.fileName}` : '查看图片附件')
            .onClick(() => {
              if (this.canTapMain() && this.onAction !== undefined) {
                this.onAction();
              }
            })
          }
        }
        .width('100%')
        .constraintSize({ minHeight: 112 })
        .backgroundColor(this.theme.palette.surface.subtleSurface)

        LindoDivider({ soft: true })

        Row({ space: 4 }) {
          Column({ space: this.fileSizeLabel.length > 0 ? 1 : 0 }) {
            Text(this.fileName.length > 0 ? this.fileName : '图片附件')
              .fontColor(this.theme.palette.surface.inkPrimary)
              .fontSize(lindoMetaFp(12, this.theme))
              .fontWeight(FontWeight.Medium)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (this.fileSizeLabel.length > 0) {
              Text(this.fileSizeLabel)
                .fontColor(this.theme.palette.surface.inkTertiary)
                .fontSize(lindoMetaFp(11.5, this.theme))
                .maxLines(1)
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 10, right: this.onRemove !== undefined ? 0 : 10, top: 6, bottom: 6 })

          if (this.onRemove !== undefined) {
            LindoIconButton({
              iconName: 'Close',
              label: `移除附件 ${this.fileName}`,
              buttonSize: 'sm',
              onAction: this.onRemove
            })
          }
        }
        .width('100%')
        .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
        .alignItems(VerticalAlign.Center)
        .backgroundColor(this.theme.palette.surface.cardSurface)
      }
      .constraintSize({ minWidth: 140, maxWidth: 220 })
      .clip(true)
      .borderRadius(lindoRadiusVp('sm', this.theme))
      .border({ width: LindoMetrics.HAIRLINE, color: this.resolveBorderColor() })
      .id(this.testId.length > 0 ? this.testId : undefined)
    } else {
      // Compact file capsule: strict sibling main tap area, retry button & remove button
      Row({ space: 4 }) {
        Row({ space: 8 }) {
          if (this.state === 'loading') {
            LindoSpinner({ sizeVp: 15, color: this.theme.palette.accent })
          } else if (this.state === 'failed') {
            LindoIcon({
              name: 'AlertTriangle',
              sizeVp: 16,
              color: this.theme.palette.semantic.danger
            })
          } else {
            LindoIcon({
              name: 'Paperclip',
              sizeVp: 16,
              color: this.theme.palette.surface.inkSecondary
            })
          }

          Column({ space: (this.state === 'failed' || this.fileSizeLabel.length > 0) ? 1 : 0 }) {
            Text(this.fileName.length > 0 ? this.fileName : '文件附件')
              .fontColor(
                this.state === 'failed'
                  ? this.theme.palette.semantic.danger
                  : this.theme.palette.surface.inkPrimary
              )
              .fontSize(lindoReadingFp(13.5, this.theme))
              .fontWeight(FontWeight.Medium)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (this.state === 'failed') {
              Text(this.resolvedError())
                .fontColor(this.theme.palette.semantic.danger)
                .fontSize(lindoMetaFp(11.5, this.theme))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            } else if (this.fileSizeLabel.length > 0) {
              Text(this.fileSizeLabel)
                .fontColor(this.theme.palette.surface.inkTertiary)
                .fontSize(lindoMetaFp(11.5, this.theme))
                .maxLines(1)
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .layoutWeight(1)
        .constraintSize({
          minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
          minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
        })
        .alignItems(VerticalAlign.Center)
        .padding({ left: 10, right: 6, top: 6, bottom: 6 })
        .accessibilityRole(this.canTapMain() ? AccessibilityRoleType.BUTTON : AccessibilityRoleType.TEXT)
        .accessibilityText(
          this.fileSizeLabel.length > 0
            ? `${this.fileName}，${this.fileSizeLabel}`
            : this.fileName
        )
        .onClick(() => {
          if (this.canTapMain() && this.onAction !== undefined) {
            this.onAction();
          }
        })

        if (this.state === 'failed' && this.onRetry !== undefined) {
          LindoButton({
            text: '重试',
            variant: 'tonal',
            buttonSize: 'sm',
            onAction: this.onRetry
          })
        }

        if (this.onRemove !== undefined) {
          LindoIconButton({
            iconName: 'Close',
            label: `移除附件 ${this.fileName}`,
            buttonSize: 'sm',
            onAction: this.onRemove
          })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ right: this.onRemove !== undefined || (this.state === 'failed' && this.onRetry !== undefined) ? 4 : 6 })
      .borderRadius(lindoRadiusVp('sm', this.theme))
      .backgroundColor(
        this.state === 'failed'
          ? this.theme.palette.semantic.dangerBg
          : this.theme.palette.surface.subtleSurface
      )
      .border({ width: LindoMetrics.HAIRLINE, color: this.resolveBorderColor() })
      .id(this.testId.length > 0 ? this.testId : undefined)
    }
  }
}
