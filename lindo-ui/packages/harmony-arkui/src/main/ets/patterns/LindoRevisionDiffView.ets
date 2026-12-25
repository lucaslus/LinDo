// Lindo UI HarmonyOS NEXT — L5 Pattern: LindoRevisionDiffView (LD-REVISION-DIFF, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { clampLindoRevisionVersion } from '../foundations/LindoExtensibility';
import { LindoDivider } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoLoadFailure } from '../overlays/LindoLoadAndSafety';
import { LindoAvatar, LindoAvatarSizes } from '../primitives/LindoAvatar';
import { LindoIconButton } from '../primitives/LindoButton';
import { LindoSpinner } from '../primitives/LindoFeedbackPrimitives';

@Builder
function emptyRevisionSlot(): void {
}

export type LindoDiffSegmentKind = 'unchanged' | 'added' | 'removed';

export interface LindoDiffSegment {
  readonly kind: LindoDiffSegmentKind;
  readonly text: string;
}

/**
 * LD-REVISION-DIFF: Structured post revision diff viewer with version pager (`第 X / Y 版`),
 * author & edit reason bar, and semantic light/dark added/removed segment rendering.
 */
@Component
export struct LindoRevisionDiffView {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop currentVersion: number = 1;
  @Prop totalVersions: number = 1;
  @Prop authorName: string = '';
  @Prop authorAvatar: string = '';
  @Prop timestamp: string = '';
  @Prop editReason: string = '';
  @Prop titleDiff: LindoDiffSegment[] = [];
  @Prop bodyDiff: LindoDiffSegment[] = [];
  @Prop loading: boolean = false;
  @Prop errorText: string = '';
  @Prop hasAvatarSlot: boolean = false;
  @Prop testId: string = '';
  @BuilderParam avatarSlot: () => void = emptyRevisionSlot;
  onVersionChange?: (nextVersion: number) => void = undefined;
  onRetry?: () => void = undefined;

  private safeTotal(): number {
    return Math.max(1, Math.floor(this.totalVersions));
  }

  private safeVersion(): number {
    return clampLindoRevisionVersion(this.currentVersion, this.safeTotal());
  }

  private segmentFg(kind: LindoDiffSegmentKind): string {
    const p = this.theme.palette;
    if (kind === 'added') {
      return p.semantic.success;
    }
    if (kind === 'removed') {
      return p.semantic.danger;
    }
    return p.surface.inkBody;
  }

  private segmentBg(kind: LindoDiffSegmentKind): ResourceColor {
    const p = this.theme.palette;
    if (kind === 'added') {
      return p.semantic.successBg;
    }
    if (kind === 'removed') {
      return p.semantic.dangerBg;
    }
    return Color.Transparent;
  }

  @Builder
  private diffParagraph(segments: LindoDiffSegment[], fontSizeFp: number): void {
    Text() {
      ForEach(segments, (seg: LindoDiffSegment) => {
        Span(seg.text)
          .fontColor(this.segmentFg(seg.kind))
          .fontSize(fontSizeFp)
          .textBackgroundStyle({
            color: this.segmentBg(seg.kind),
            radius: seg.kind === 'unchanged' ? 0 : 3
          })
          .decoration(
            seg.kind === 'removed'
              ? { type: TextDecorationType.LineThrough, color: this.theme.palette.semantic.danger }
              : { type: TextDecorationType.None }
          )
      }, (seg: LindoDiffSegment, idx: number) => `${idx}_${seg.kind}_${seg.text}`)
    }
    .width('100%')
    .lineHeight(Math.round(fontSizeFp * 1.55))
  }

  build() {
    Column({ space: 10 }) {
      // Version Pager Bar
      Row({ space: 6 }) {
        LindoIconButton({
          iconName: 'ChevronLeft',
          label: '上一版本',
          buttonSize: 'sm',
          isEnabled: !this.loading && this.safeVersion() > 1,
          onAction: () => {
            if (this.onVersionChange !== undefined && this.safeVersion() > 1) {
              this.onVersionChange(this.safeVersion() - 1);
            }
          }
        })

        Text(`第 ${this.safeVersion()} / ${this.safeTotal()} 版`)
          .fontColor(this.theme.palette.surface.inkPrimary)
          .fontSize(lindoMetaFp(13, this.theme))
          .fontWeight(FontWeight.Medium)
          .layoutWeight(1)
          .textAlign(TextAlign.Center)

        LindoIconButton({
          iconName: 'ChevronRight',
          label: '下一版本',
          buttonSize: 'sm',
          isEnabled: !this.loading && this.safeVersion() < this.safeTotal(),
          onAction: () => {
            if (this.onVersionChange !== undefined && this.safeVersion() < this.safeTotal()) {
              this.onVersionChange(this.safeVersion() + 1);
            }
          }
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.authorName.length > 0 || this.timestamp.length > 0 || this.editReason.length > 0) {
        Column({ space: 4 }) {
          Row({ space: 8 }) {
            if (this.hasAvatarSlot) {
              this.avatarSlot();
            } else if (this.authorName.length > 0) {
              LindoAvatar({
                name: this.authorName,
                imageSrc: this.authorAvatar,
                sizeVp: LindoAvatarSizes.XS,
                useDefaultsAutoRules: false,
                autoSiteRules: false
              })
            }
            if (this.authorName.length > 0) {
              Text(this.authorName)
                .fontColor(this.theme.palette.surface.inkPrimary)
                .fontSize(lindoMetaFp(12.5, this.theme))
                .fontWeight(FontWeight.Medium)
            }
            if (this.timestamp.length > 0) {
              Text(this.timestamp)
                .fontColor(this.theme.palette.surface.inkTertiary)
                .fontSize(lindoMetaFp(12, this.theme))
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (this.editReason.length > 0) {
            Text(`修改原因：${this.editReason}`)
              .fontColor(this.theme.palette.surface.inkSecondary)
              .fontSize(lindoMetaFp(12, this.theme))
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 10, right: 10, top: 8, bottom: 8 })
        .borderRadius(lindoRadiusVp('xs', this.theme))
        .backgroundColor(this.theme.palette.surface.subtleSurface)
      }

      LindoDivider({ soft: true })

      if (this.loading) {
        Row({ space: 8 }) {
          LindoSpinner({ sizeVp: 16, color: this.theme.palette.accent })
          Text('正在加载修订历史…')
            .fontColor(this.theme.palette.surface.inkSecondary)
            .fontSize(lindoMetaFp(12.5, this.theme))
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ top: 20, bottom: 20 })
      } else if (this.errorText.length > 0) {
        LindoLoadFailure({
          variant: 'inline',
          title: this.errorText,
          onRetry: this.onRetry
        })
      } else {
        Column({ space: 10 }) {
          if (this.titleDiff.length > 0) {
            Column({ space: 4 }) {
              Text('标题变更')
                .fontColor(this.theme.palette.surface.inkTertiary)
                .fontSize(lindoMetaFp(11.5, this.theme))
                .fontWeight(FontWeight.Medium)
              this.diffParagraph(this.titleDiff, lindoReadingFp(15, this.theme));
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }

          if (this.bodyDiff.length > 0) {
            Column({ space: 4 }) {
              if (this.titleDiff.length > 0) {
                Text('正文变更')
                  .fontColor(this.theme.palette.surface.inkTertiary)
                  .fontSize(lindoMetaFp(11.5, this.theme))
                  .fontWeight(FontWeight.Medium)
              }
              this.diffParagraph(this.bodyDiff, lindoReadingFp(13.5, this.theme));
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          } else if (this.titleDiff.length === 0) {
            Text('无变更详情')
              .fontColor(this.theme.palette.surface.inkTertiary)
              .fontSize(lindoMetaFp(12.5, this.theme))
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
    }
    .width('100%')
    .padding(12)
    .borderRadius(lindoRadiusVp('sm', this.theme))
    .backgroundColor(this.theme.palette.surface.cardSurface)
    .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
