// Lindo UI HarmonyOS NEXT — L5 Patterns: LindoContentBlock & LindoSelectionQuoteBar (1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoDivider, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoCopyAction } from '../primitives/LindoCommunityPrimitives';

@Builder
function emptyBlockSlot(): void {
}

export type LindoContentBlockKind = 'quote' | 'callout' | 'code' | 'special';

/**
 * LD-CONTENT-BLOCK: Unified reading content blocks (1:1 parity with Android Compose):
 * - `quote` / `callout`: single `2.5vp` left rail + `subtleSurface`
 * - `code`: monospace + `codeBg` + language header + `LindoCopyAction`
 * - `special`: restrained neutral card + optional `collapsible` `<details>` disclosure
 */
@Component
export struct LindoContentBlock {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop kind: LindoContentBlockKind = 'quote';
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop iconName: string = '';
  @Prop language: string = '';
  @Prop copyText: string = '';
  @Prop collapsible: boolean = false;
  @Prop defaultCollapsed: boolean = false;
  @BuilderParam content: () => void = emptyBlockSlot;

  @State private collapsed: boolean = false;

  aboutToAppear(): void {
    this.collapsed = this.defaultCollapsed;
  }

  private showCodeHeader(): boolean {
    return this.language.length > 0 || this.copyText.length > 0 || this.title.length > 0;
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
          if (this.title.length > 0) {
            Row({ space: 6 }) {
              if (this.iconName.length > 0) {
                LindoIcon({
                  name: this.iconName,
                  sizeVp: 14,
                  color: this.theme.palette.accent
                })
              }
              Text(this.title)
                .fontColor(this.theme.palette.surface.inkPrimary)
                .fontSize(lindoMetaFp(12.5, this.theme))
                .fontWeight(FontWeight.Medium)
            }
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
      .backgroundColor(this.theme.palette.surface.subtleSurface)
      .border({
        width: { left: 2.5 },
        color: this.kind === 'callout' ? this.theme.palette.accent : this.theme.palette.surface.inkTertiary
      })
    } else if (this.kind === 'code') {
      Column() {
        if (this.showCodeHeader()) {
          Row() {
            Text(this.codeHeaderLabel())
              .fontColor(this.theme.palette.surface.inkTertiary)
              .fontSize(lindoMetaFp(11.5, this.theme))
              .fontFamily('monospace')
            if (this.copyText.length > 0) {
              LindoCopyAction({
                text: this.copyText,
                variant: 'button'
              })
            }
          }
          .width('100%')
          .justifyContent(FlexAlign.SpaceBetween)
          .alignItems(VerticalAlign.Center)
          .padding({ left: 12, right: 8, top: 4, bottom: 4 })

          LindoDivider({ soft: true })
        }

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
      .width('100%')
      .clip(true)
      .borderRadius(lindoRadiusVp('sm', this.theme))
      .backgroundColor(this.theme.palette.surface.codeBg)
      .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
    } else if (this.collapsible) {
      Column() {
        Row({ space: 8 }) {
          LindoIcon({
            name: this.collapsed ? 'ChevronRight' : 'ChevronDown',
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
        .width('100%')
        .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
        .alignItems(VerticalAlign.Center)
        .padding({ left: 14, right: 14, top: 10, bottom: 10 })
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityText(this.title.length > 0 ? this.title : '展开详情')
        .onClick(() => {
          this.collapsed = !this.collapsed;
        })

        if (!this.collapsed) {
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
      }
      .width('100%')
      .alignItems(this.title.length > 0 ? VerticalAlign.Top : VerticalAlign.Center)
      .padding({ left: 14, right: 14, top: 12, bottom: 12 })
      .borderRadius(lindoRadiusVp('sm', this.theme))
      .backgroundColor(this.theme.palette.surface.subtleSurface)
      .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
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
  }
}
