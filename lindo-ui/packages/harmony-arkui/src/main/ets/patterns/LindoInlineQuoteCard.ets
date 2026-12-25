// Lindo UI HarmonyOS NEXT — L5 Pattern: LindoInlineQuoteCard (LD-INLINE-QUOTE, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoAvatar, LindoAvatarSizes } from '../primitives/LindoAvatar';
import { LindoBadge } from '../primitives/LindoBadge';

@Builder
function emptyQuoteSlot(): void {
}

/**
 * LD-INLINE-QUOTE: Expandable parent-floor / reply inline quote card with author avatar, OP badge,
 * floor number, strict sibling expand toggle & jump-to-source button (zero nested buttons).
 */
@Component
export struct LindoInlineQuoteCard {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop authorName: string = '';
  @Prop authorUsername: string = '';
  @Prop authorAvatar: string = '';
  @Prop isOp: boolean = false;
  @Prop floorNumber: number = 0;
  @Prop excerpt: string = '';
  @Prop fullContent: string = '';
  @Prop hasExpandableOverride: boolean = false;
  @Prop expandable: boolean = false;
  @Prop isControlledExpanded: boolean = false;
  @Prop expanded: boolean = false;
  @Prop defaultExpanded: boolean = false;
  @Prop jumpLabel: string = '跳转原楼';
  @Prop hasAvatarSlot: boolean = false;
  @Prop hasExpandedContent: boolean = false;
  @Prop testId: string = '';
  @BuilderParam avatarSlot: () => void = emptyQuoteSlot;
  @BuilderParam expandedContent: () => void = emptyQuoteSlot;
  onExpandedChange?: (next: boolean) => void = undefined;
  onJumpToSource?: () => void = undefined;

  @State private internalExpanded: boolean = false;

  aboutToAppear(): void {
    this.internalExpanded = this.defaultExpanded;
  }

  private canExpand(): boolean {
    if (this.hasExpandableOverride) {
      return this.expandable;
    }
    return this.expandable || this.fullContent.length > 0 || this.hasExpandedContent;
  }

  private isExpanded(): boolean {
    return this.isControlledExpanded ? this.expanded : this.internalExpanded;
  }

  private toggleExpand(): void {
    const next: boolean = !this.isExpanded();
    if (!this.isControlledExpanded) {
      if (this.theme.reduceMotion) {
        this.internalExpanded = next;
      } else {
        try {
          this.getUIContext().animateTo({ duration: LindoMetrics.MOTION_FAST_MS, curve: Curve.EaseOut }, () => {
            this.internalExpanded = next;
          });
        } catch (_err) {
          this.internalExpanded = next;
        }
      }
    }
    if (this.onExpandedChange !== undefined) {
      this.onExpandedChange(next);
    }
  }

  @Builder
  private authorIdentityRow(): void {
    Row({ space: 6 }) {
      if (this.hasAvatarSlot) {
        this.avatarSlot();
      } else {
        LindoAvatar({
          name: this.authorName,
          username: this.authorUsername,
          imageSrc: this.authorAvatar,
          sizeVp: LindoAvatarSizes.XS,
          useDefaultsAutoRules: false,
          autoSiteRules: false
        })
      }
      Text(this.authorName)
        .fontColor(this.theme.palette.surface.inkPrimary)
        .fontSize(lindoMetaFp(12.5, this.theme))
        .fontWeight(FontWeight.Medium)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .flexShrink(1)
      if (this.isOp) {
        LindoBadge({ kind: 'semantic', tone: 'accent', text: '楼主' })
      }
      if (this.floorNumber > 0) {
        Text(`#${this.floorNumber}`)
          .fontColor(this.theme.palette.surface.inkTertiary)
          .fontSize(lindoMetaFp(11.5, this.theme))
          .maxLines(1)
      }
    }
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Column({ space: 6 }) {
      // Header bar: strict sibling expand toggle + jump button (zero nested BUTTONs)
      Row({ space: 4 }) {
        if (this.canExpand()) {
          Row({ space: 6 }) {
            this.authorIdentityRow();
            LindoIcon({
              name: this.isExpanded() ? 'ChevronUp' : 'ChevronDown',
              sizeVp: 14,
              color: this.theme.palette.surface.inkTertiary
            })
          }
          .layoutWeight(1)
          .constraintSize({
            minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
            minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
          })
          .alignItems(VerticalAlign.Center)
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText(`${this.authorName} 的引用，${this.isExpanded() ? '收起原文' : '展开原文'}`)
          .onClick(() => {
            this.toggleExpand();
          })
        } else {
          Row() {
            this.authorIdentityRow();
          }
          .layoutWeight(1)
          .alignItems(VerticalAlign.Center)
        }

        if (this.onJumpToSource !== undefined) {
          Row({ space: 3 }) {
            Text(this.jumpLabel)
              .fontColor(this.theme.palette.accent)
              .fontSize(lindoMetaFp(12, this.theme))
              .fontWeight(FontWeight.Medium)
              .maxLines(1)
            LindoIcon({ name: 'ArrowRight', sizeVp: 12, color: this.theme.palette.accent })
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
          .accessibilityText(this.jumpLabel)
          .onClick(() => {
            if (this.onJumpToSource !== undefined) {
              this.onJumpToSource();
            }
          })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.isExpanded()) {
        if (this.hasExpandedContent) {
          this.expandedContent();
        } else if (this.fullContent.length > 0) {
          Text(this.fullContent)
            .fontColor(this.theme.palette.surface.inkBody)
            .fontSize(lindoReadingFp(13.5, this.theme))
            .lineHeight(lindoReadingFp(20, this.theme))
        } else if (this.excerpt.length > 0) {
          Text(this.excerpt)
            .fontColor(this.theme.palette.surface.inkSecondary)
            .fontSize(lindoReadingFp(13.5, this.theme))
        }
      } else if (this.excerpt.length > 0) {
        Text(this.excerpt)
          .fontColor(this.theme.palette.surface.inkSecondary)
          .fontSize(lindoReadingFp(13.5, this.theme))
          .lineHeight(lindoReadingFp(19.5, this.theme))
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 12, right: 10, top: 6, bottom: 10 })
    .borderRadius(
      this.theme.palette.isLightweight
        ? 0
        : { topRight: lindoRadiusVp('sm', this.theme), bottomRight: lindoRadiusVp('sm', this.theme), topLeft: 0, bottomLeft: 0 }
    )
    .backgroundColor(this.theme.palette.surface.subtleSurface)
    .border({
      width: { left: 2.5 },
      color: this.theme.palette.accent
    })
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
