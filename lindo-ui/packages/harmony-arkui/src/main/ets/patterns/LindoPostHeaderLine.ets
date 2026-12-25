// Lindo UI HarmonyOS NEXT — L5 Pattern: LindoPostHeaderLine (LD-POST-HEADER, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { normalizeLindoUserHandle } from '../foundations/LindoExtensibility';
import { LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoBadge } from '../primitives/LindoBadge';
import { LindoUserTitleTag } from '../primitives/LindoCommunityPrimitives';

@Builder
function emptyPostHeaderSlot(): void {
}

/**
 * LD-POST-HEADER: Adaptive 1-line / 2-line post floor header preventing author identity and
 * floor/timestamp metadata from crushing each other on narrow viewports.
 * All interactive triggers are strict siblings with >= 44×44vp touch targets.
 */
@Component
export struct LindoPostHeaderLine {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop authorName: string = '';
  @Prop authorUsername: string = '';
  @Prop isOp: boolean = false;
  @Prop titleTag: string = '';
  @Prop merchantGroupTitle: boolean = false;
  @Prop floorNumber: number = 0;
  @Prop timestamp: string = '';
  @Prop edited: boolean = false;
  @Prop hasTrailing: boolean = false;
  @Prop testId: string = '';
  @BuilderParam trailingSlot: () => void = emptyPostHeaderSlot;
  onAuthorClick?: () => void = undefined;
  onInspectRevisions?: () => void = undefined;

  private resolvedHandle(): string {
    const h: string = normalizeLindoUserHandle(this.authorUsername);
    if (h.length <= 1) {
      return '';
    }
    if (h.slice(1).toLowerCase() === this.authorName.trim().toLowerCase()) {
      return '';
    }
    return h;
  }

  private metaSummaryText(): string {
    const parts: string[] = [];
    if (this.floorNumber > 0) {
      parts.push(`#${this.floorNumber}`);
    }
    if (this.timestamp.length > 0) {
      parts.push(this.timestamp);
    }
    return parts.join(' · ');
  }

  private hasSecondaryIdentity(): boolean {
    return this.resolvedHandle().length > 0 || this.titleTag.trim().length > 0;
  }

  @Builder
  private primaryAuthorContent(): void {
    Row({ space: 6 }) {
      Text(this.authorName)
        .fontColor(this.theme.palette.surface.inkPrimary)
        .fontSize(lindoReadingFp(14.5, this.theme))
        .fontWeight(FontWeight.Medium)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .flexShrink(1)
      if (this.isOp) {
        LindoBadge({ kind: 'semantic', tone: 'accent', text: '楼主' })
      }
    }
    .alignItems(VerticalAlign.Center)
    .constraintSize({ maxWidth: '100%' })
  }

  build() {
    Column({ space: 2 }) {
      // Adaptive primary + metadata flex: wraps cleanly onto 2 lines when remaining width is tight
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween, alignItems: ItemAlign.Center }) {
        if (this.onAuthorClick !== undefined) {
          Row() {
            this.primaryAuthorContent();
          }
          .constraintSize({
            minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
            minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET,
            maxWidth: '100%'
          })
          .alignItems(VerticalAlign.Center)
          .margin({ right: 8 })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText(`查看作者 ${this.authorName}`)
          .onClick(() => {
            if (this.onAuthorClick !== undefined) {
              this.onAuthorClick();
            }
          })
        } else {
          Row() {
            this.primaryAuthorContent();
          }
          .constraintSize({ maxWidth: '100%' })
          .alignItems(VerticalAlign.Center)
          .margin({ right: 8 })
        }

        // Trailing floor metadata + edited trigger + trailing slot (strict siblings)
        Row({ space: 6 }) {
          if (this.metaSummaryText().length > 0) {
            Text(this.metaSummaryText())
              .fontColor(this.theme.palette.surface.inkTertiary)
              .fontSize(lindoMetaFp(12, this.theme))
              .maxLines(1)
          }

          if (this.edited) {
            if (this.onInspectRevisions !== undefined) {
              Row({ space: 3 }) {
                LindoIcon({ name: 'Edit', sizeVp: 12, color: this.theme.palette.surface.inkTertiary })
                Text('已编辑')
                  .fontColor(this.theme.palette.surface.inkTertiary)
                  .fontSize(lindoMetaFp(11.5, this.theme))
                  .maxLines(1)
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
              .accessibilityText('查看编辑历史')
              .onClick(() => {
                if (this.onInspectRevisions !== undefined) {
                  this.onInspectRevisions();
                }
              })
            } else {
              Row({ space: 3 }) {
                LindoIcon({ name: 'Edit', sizeVp: 12, color: this.theme.palette.surface.inkTertiary })
                Text('已编辑')
                  .fontColor(this.theme.palette.surface.inkTertiary)
                  .fontSize(lindoMetaFp(11.5, this.theme))
                  .maxLines(1)
              }
              .alignItems(VerticalAlign.Center)
            }
          }

          if (this.hasTrailing) {
            this.trailingSlot();
          }
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')

      if (this.hasSecondaryIdentity()) {
        Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
          if (this.resolvedHandle().length > 0) {
            Text(this.resolvedHandle())
              .fontColor(this.theme.palette.surface.inkTertiary)
              .fontSize(lindoMetaFp(12, this.theme))
              .margin({ right: 6 })
          }
          if (this.titleTag.trim().length > 0) {
            LindoUserTitleTag({
              title: this.titleTag,
              merchantGroupTitle: this.merchantGroupTitle
            })
          }
        }
        .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
