// Lindo UI HarmonyOS NEXT — L5 Patterns: LindoContentBlock & LindoSelectionQuoteBar (1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoDivider, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoButton } from '../primitives/LindoButton';
import { LindoCopyAction } from '../primitives/LindoCommunityPrimitives';

@Builder
function emptyBlockSlot(): void {
}

export type LindoContentBlockKind = 'quote' | 'callout' | 'code' | 'special' | 'spoiler' | 'onebox';
export type LindoCalloutTone = 'note' | 'tip' | 'success' | 'warning' | 'danger' | 'example';

interface CalloutToneStyle {
  readonly rail: string;
  readonly bg: string;
  readonly titleFg: string;
  readonly defaultIcon: string;
}

/**
 * LD-CONTENT-BLOCK: Unified reading content blocks (1:1 parity with Android Compose):
 * - `quote`: single `2.5vp` left rail + `subtleSurface`
 * - `callout`: 6 semantic tones (`note | tip | success | warning | danger | example`) + optional `trailing`
 * - `code`: monospace + `codeBg` + language header + `wrapToggle` + `LindoCopyAction`
 * - `spoiler`: click-to-reveal spoiler disclosure (controlled or internal)
 * - `onebox`: rich link preview card (`domain`, `thumbnailUrl`, `title`, `subtitle`, `onOpenOnebox`)
 * - `special`: restrained neutral card + optional controlled/uncontrolled `collapsible` `<details>` disclosure
 */
@Component
export struct LindoContentBlock {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop kind: LindoContentBlockKind = 'quote';
  @Prop calloutTone: LindoCalloutTone = 'note';
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop iconName: string = '';
  @Prop language: string = '';
  @Prop copyText: string = '';
  @Prop domain: string = '';
  @Prop thumbnailUrl: string = '';
  @Prop wrapToggle: boolean = false;
  @Prop defaultWrapped: boolean = false;
  @Prop collapsible: boolean = false;
  @Prop defaultCollapsed: boolean = false;
  @Prop isControlledExpanded: boolean = false;
  @Prop expanded: boolean = false;
  @Prop isControlledRevealed: boolean = false;
  @Prop revealed: boolean = false;
  @Prop hasTrailing: boolean = false;
  @Prop testId: string = '';
  @BuilderParam trailing: () => void = emptyBlockSlot;
  @BuilderParam content: () => void = emptyBlockSlot;
  onExpandedChange?: (next: boolean) => void = undefined;
  onRevealedChange?: (next: boolean) => void = undefined;
  onOpenOnebox?: () => void = undefined;

  @State private collapsed: boolean = false;
  @State private wrapped: boolean = false;
  @State private internalRevealed: boolean = false;

  aboutToAppear(): void {
    this.collapsed = this.defaultCollapsed;
    this.wrapped = this.defaultWrapped;
  }

  private isControlledCollapse(): boolean {
    return this.isControlledExpanded;
  }

  private effectiveExpanded(): boolean {
    return this.isControlledCollapse() ? this.expanded : !this.collapsed;
  }

  private toggleCollapse(): void {
    const nextExpanded: boolean = !this.effectiveExpanded();
    if (!this.isControlledCollapse()) {
      this.collapsed = !nextExpanded;
    }
    if (this.onExpandedChange !== undefined) {
      this.onExpandedChange(nextExpanded);
    }
  }

  private isControlledSpoiler(): boolean {
    return this.isControlledRevealed;
  }

  private effectiveRevealed(): boolean {
    return this.isControlledSpoiler() ? this.revealed : this.internalRevealed;
  }

  private toggleSpoiler(): void {
    const next: boolean = !this.effectiveRevealed();
    if (!this.isControlledSpoiler()) {
      this.internalRevealed = next;
    }
    if (this.onRevealedChange !== undefined) {
      this.onRevealedChange(next);
    }
  }

  private resolveCalloutStyle(): CalloutToneStyle {
    const p = this.theme.palette;
    switch (this.calloutTone) {
      case 'tip':
      case 'success':
        return {
          rail: p.semantic.success,
          bg: p.semantic.successBg,
          titleFg: p.semantic.success,
          defaultIcon: 'CheckCircle'
        };
      case 'warning':
        return {
          rail: p.semantic.warning,
          bg: p.semantic.warningBg,
          titleFg: p.semantic.warning,
          defaultIcon: 'AlertTriangle'
        };
      case 'danger':
        return {
          rail: p.semantic.danger,
          bg: p.semantic.dangerBg,
          titleFg: p.semantic.danger,
          defaultIcon: 'AlertTriangle'
        };
      case 'example':
        return {
          rail: p.accent,
          bg: p.activeChipBg,
          titleFg: p.activeChipFg,
          defaultIcon: 'Sparkles'
        };
      case 'note':
      default:
        return {
          rail: p.semantic.info,
          bg: p.semantic.infoBg,
          titleFg: p.semantic.info,
          defaultIcon: 'InfoCircle'
        };
    }
  }

  private showCodeHeader(): boolean {
    return this.language.length > 0 || this.copyText.length > 0 || this.title.length > 0 || this.wrapToggle || this.hasTrailing;
  }

  private codeHeaderLabel(): string {
    if (this.title.length > 0) {
      return this.title.toUpperCase();
    }
    if (this.language.length > 0) {
      return this.language.toUpperCase();
    }
    return 'CODE';
  }

  build() {
    if (this.kind === 'quote' || this.kind === 'callout') {
      Row() {
        Column({ space: 4 }) {
          if (this.title.length > 0 || this.hasTrailing) {
            Row({ space: 6 }) {
              Row({ space: 6 }) {
                if (this.iconName.length > 0 || this.kind === 'callout') {
                  LindoIcon({
                    name: this.iconName.length > 0 ? this.iconName : this.resolveCalloutStyle().defaultIcon,
                    sizeVp: 14,
                    color: this.kind === 'callout' ? this.resolveCalloutStyle().rail : this.theme.palette.accent
                  })
                }
                if (this.title.length > 0) {
                  Text(this.title)
                    .fontColor(this.kind === 'callout' ? this.resolveCalloutStyle().titleFg : this.theme.palette.surface.inkPrimary)
                    .fontSize(lindoMetaFp(12.5, this.theme))
                    .fontWeight(FontWeight.Medium)
                }
              }
              .layoutWeight(1)
              .alignItems(VerticalAlign.Center)

              if (this.hasTrailing) {
                this.trailing();
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
          this.content();
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
      }
      .width('100%')
      .borderRadius(
        this.theme.palette.isLightweight
          ? 0
          : { topRight: 10, bottomRight: 10, topLeft: 0, bottomLeft: 0 }
      )
      .backgroundColor(this.kind === 'callout' ? this.resolveCalloutStyle().bg : this.theme.palette.surface.subtleSurface)
      .border({
        width: { left: 2.5 },
        color: this.kind === 'callout' ? this.resolveCalloutStyle().rail : this.theme.palette.surface.inkTertiary
      })
      .id(this.testId.length > 0 ? this.testId : undefined)
    } else if (this.kind === 'code') {
      Column() {
        if (this.showCodeHeader()) {
          Row({ space: 6 }) {
            Text(this.codeHeaderLabel())
              .fontColor(this.theme.palette.surface.inkTertiary)
              .fontSize(lindoMetaFp(11.5, this.theme))
              .fontFamily('monospace')
              .layoutWeight(1)

            if (this.wrapToggle) {
              LindoButton({
                text: this.wrapped ? '不换行' : '自动换行',
                variant: 'ghost',
                buttonSize: 'sm',
                onAction: () => {
                  this.wrapped = !this.wrapped;
                }
              })
            }
            if (this.hasTrailing) {
              this.trailing();
            }
            if (this.copyText.length > 0) {
              LindoCopyAction({
                text: this.copyText,
                variant: 'button'
              })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .padding({ left: 12, right: 8, top: 4, bottom: 4 })

          LindoDivider({ soft: true })
        }

        if (this.wrapped) {
          Column() {
            this.content();
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(12)
        } else {
          Scroll() {
            Column() {
              this.content();
            }
            .alignItems(HorizontalAlign.Start)
            .padding(12)
          }
          .width('100%')
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Auto)
        }
      }
      .width('100%')
      .clip(true)
      .borderRadius(lindoRadiusVp('sm', this.theme))
      .backgroundColor(this.theme.palette.surface.codeBg)
      .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
      .id(this.testId.length > 0 ? this.testId : undefined)
    } else if (this.kind === 'spoiler') {
      Column({ space: 6 }) {
        Row({ space: 8 }) {
          Row({ space: 8 }) {
            LindoIcon({
              name: this.effectiveRevealed() ? 'Eye' : 'EyeOff',
              sizeVp: 15,
              color: this.theme.palette.surface.inkSecondary
            })
            Text(
              this.title.length > 0
                ? this.title
                : (this.effectiveRevealed() ? '点击隐藏剧透内容' : '剧透内容（点击展开）')
            )
              .fontColor(this.theme.palette.surface.inkSecondary)
              .fontSize(lindoMetaFp(12.5, this.theme))
              .fontWeight(FontWeight.Medium)
              .layoutWeight(1)
          }
          .layoutWeight(1)
          .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
          .alignItems(VerticalAlign.Center)
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText(this.effectiveRevealed() ? '隐藏剧透内容' : '显示剧透内容')
          .onClick(() => {
            this.toggleSpoiler();
          })

          if (this.hasTrailing) {
            this.trailing();
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ left: 12, right: 12, top: 2, bottom: 2 })

        if (this.effectiveRevealed()) {
          LindoDivider({ soft: true })
          Column() {
            this.content();
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 12, right: 12, top: 8, bottom: 10 })
        }
      }
      .width('100%')
      .clip(true)
      .borderRadius(lindoRadiusVp('sm', this.theme))
      .backgroundColor(this.theme.palette.surface.subtleSurface)
      .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
      .id(this.testId.length > 0 ? this.testId : undefined)
    } else if (this.kind === 'onebox') {
      Row({ space: 12 }) {
        if (this.thumbnailUrl.length > 0) {
          Image(this.thumbnailUrl)
            .width(56)
            .height(56)
            .objectFit(ImageFit.Cover)
            .borderRadius(lindoRadiusVp('xs', this.theme))
            .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
        }

        Column({ space: 3 }) {
          if (this.domain.length > 0) {
            Row({ space: 4 }) {
              LindoIcon({
                name: this.iconName.length > 0 ? this.iconName : 'Globe',
                sizeVp: 12,
                color: this.theme.palette.surface.inkTertiary
              })
              Text(this.domain)
                .fontColor(this.theme.palette.surface.inkTertiary)
                .fontSize(lindoMetaFp(11.5, this.theme))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .alignItems(VerticalAlign.Center)
          }
          if (this.title.length > 0) {
            Text(this.title)
              .fontColor(this.theme.palette.surface.inkPrimary)
              .fontSize(lindoReadingFp(14, this.theme))
              .fontWeight(FontWeight.Medium)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          if (this.subtitle.length > 0) {
            Text(this.subtitle)
              .fontColor(this.theme.palette.surface.inkSecondary)
              .fontSize(lindoMetaFp(12, this.theme))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          this.content();
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.hasTrailing) {
          this.trailing();
        } else if (this.onOpenOnebox !== undefined) {
          LindoIcon({
            name: 'ExternalLink',
            sizeVp: 14,
            color: this.theme.palette.surface.inkTertiary
          })
        }
      }
      .width('100%')
      .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
      .alignItems(VerticalAlign.Center)
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .borderRadius(lindoRadiusVp('sm', this.theme))
      .backgroundColor(this.theme.palette.surface.subtleSurface)
      .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
      .accessibilityRole(
        this.onOpenOnebox !== undefined && !this.hasTrailing
          ? AccessibilityRoleType.BUTTON
          : AccessibilityRoleType.LIST_ITEM
      )
      .accessibilityText(this.title.length > 0 ? this.title : this.domain)
      .id(this.testId.length > 0 ? this.testId : undefined)
      .onClick(() => {
        if (this.onOpenOnebox !== undefined) {
          this.onOpenOnebox();
        }
      })
    } else if (this.collapsible) {
      Column() {
        Row({ space: 8 }) {
          Row({ space: 8 }) {
            LindoIcon({
              name: this.effectiveExpanded() ? 'ChevronDown' : 'ChevronRight',
              sizeVp: 14,
              color: this.theme.palette.surface.inkTertiary
            })
            if (this.iconName.length > 0) {
              LindoIcon({
                name: this.iconName,
                sizeVp: 15,
                color: this.theme.palette.accent
              })
            }
            Text(this.title.length > 0 ? this.title : '展开详情')
              .fontColor(this.theme.palette.surface.inkPrimary)
              .fontSize(lindoReadingFp(14, this.theme))
              .fontWeight(FontWeight.Medium)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .layoutWeight(1)
          .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
          .alignItems(VerticalAlign.Center)
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText(this.title.length > 0 ? this.title : '展开详情')
          .onClick(() => {
            this.toggleCollapse();
          })

          if (this.hasTrailing) {
            this.trailing();
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ left: 14, right: 14, top: 2, bottom: 2 })

        if (this.effectiveExpanded()) {
          LindoDivider({ soft: true })
          Column() {
            this.content();
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
        }
      }
      .width('100%')
      .clip(true)
      .borderRadius(lindoRadiusVp('sm', this.theme))
      .backgroundColor(this.theme.palette.surface.subtleSurface)
      .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
      .id(this.testId.length > 0 ? this.testId : undefined)
    } else {
      Row({ space: 12 }) {
        if (this.iconName.length > 0) {
          Row() {
            LindoIcon({
              name: this.iconName,
              sizeVp: 15,
              color: this.theme.palette.accent
            })
          }
          .width(28)
          .height(28)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .borderRadius(lindoRadiusVp('xs', this.theme))
          .backgroundColor(this.theme.palette.activeChipBg)
        }

        Column({ space: 2 }) {
          if (this.title.length > 0) {
            Text(this.title)
              .fontColor(this.theme.palette.surface.inkPrimary)
              .fontSize(lindoReadingFp(14, this.theme))
              .fontWeight(FontWeight.Medium)
          }
          if (this.subtitle.length > 0) {
            Text(this.subtitle)
              .fontColor(this.theme.palette.surface.inkTertiary)
              .fontSize(lindoMetaFp(12, this.theme))
          }
          this.content();
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.hasTrailing) {
          this.trailing();
        }
      }
      .width('100%')
      .alignItems(this.title.length > 0 ? VerticalAlign.Top : VerticalAlign.Center)
      .padding({ left: 14, right: 14, top: 12, bottom: 12 })
      .borderRadius(lindoRadiusVp('sm', this.theme))
      .backgroundColor(this.theme.palette.surface.subtleSurface)
      .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
      .id(this.testId.length > 0 ? this.testId : undefined)
    }
  }
}

/**
 * LD-SELECTION-BAR: Theme-adaptive selection quote bar — uses semantic `elevatedSurface`, NEVER hardcoded dark hex.
 */
@Component
export struct LindoSelectionQuoteBar {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop quoteLabel: string = '引用回复';
  @Prop copyLabel: string = '复制';
  @Prop testId: string = '';
  onQuote?: () => void = undefined;
  onCopy?: () => void = undefined;

  build() {
    Row({ space: 4 }) {
      Row({ space: 5 }) {
        LindoIcon({
          name: 'Quote',
          sizeVp: 13,
          color: this.theme.palette.accent
        })
        Text(this.quoteLabel)
          .fontColor(this.theme.palette.surface.inkPrimary)
          .fontSize(lindoMetaFp(12, this.theme))
          .fontWeight(FontWeight.Medium)
      }
      .alignItems(VerticalAlign.Center)
      .padding({ left: 8, right: 8, top: 5, bottom: 5 })
      .borderRadius(lindoRadiusVp('xs', this.theme))
      .responseRegion({ x: 0, y: -8, width: '100%', height: LindoMetrics.MOBILE_MIN_HIT_TARGET })
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityText(this.quoteLabel)
      .onClick(() => {
        if (this.onQuote !== undefined) {
          this.onQuote();
        }
      })

      if (this.onCopy !== undefined) {
        Row({ space: 5 }) {
          LindoIcon({
            name: 'Copy',
            sizeVp: 13,
            color: this.theme.palette.surface.inkSecondary
          })
          Text(this.copyLabel)
            .fontColor(this.theme.palette.surface.inkSecondary)
            .fontSize(lindoMetaFp(12, this.theme))
        }
        .alignItems(VerticalAlign.Center)
        .padding({ left: 8, right: 8, top: 5, bottom: 5 })
        .borderRadius(lindoRadiusVp('xs', this.theme))
        .responseRegion({ x: 0, y: -8, width: '100%', height: LindoMetrics.MOBILE_MIN_HIT_TARGET })
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityText(this.copyLabel)
        .onClick(() => {
          if (this.onCopy !== undefined) {
            this.onCopy();
          }
        })
      }
    }
    .alignItems(VerticalAlign.Center)
    .padding({ left: 6, right: 6, top: 4, bottom: 4 })
    .borderRadius(lindoRadiusVp('sm', this.theme))
    .backgroundColor(this.theme.palette.surface.elevatedSurface)
    .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
