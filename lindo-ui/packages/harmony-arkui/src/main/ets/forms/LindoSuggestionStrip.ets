// Lindo UI HarmonyOS NEXT — L2 Form: LindoSuggestionStrip (LD-SUGGESTION-STRIP, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoDivider } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoAvatar, LindoAvatarSizes } from '../primitives/LindoAvatar';
import { LindoBadge } from '../primitives/LindoBadge';
import { LindoIconButton } from '../primitives/LindoButton';
import { LindoSpinner } from '../primitives/LindoFeedbackPrimitives';

export type LindoSuggestionKind = 'mention' | 'emoji' | 'command' | 'custom';
export type LindoSuggestionPresentation = 'popover' | 'strip';

export interface LindoSuggestionItem {
  readonly id: string;
  readonly label: string;
  readonly secondary?: string;
  readonly avatarSrc?: string;
  readonly badgeText?: string;
  readonly kind?: LindoSuggestionKind;
}

/**
 * LD-SUGGESTION-STRIP: Unified `@mention` / `:emoji:` / `/` command suggestion strip (`strip` horizontal
 * chips above keyboard or `popover` vertical listbox). Enforces >= 44×44vp targets & stable `ForEach` keys.
 */
@Component
export struct LindoSuggestionStrip {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop hasOpenOverride: boolean = false;
  @Prop open: boolean = true;
  @Prop items: LindoSuggestionItem[] = [];
  @Prop activeIndex: number = 0;
  @Prop presentation: LindoSuggestionPresentation = 'strip';
  @Prop anchorX: number = -1;
  @Prop anchorY: number = -1;
  @Prop loading: boolean = false;
  @Prop ariaLabel: string = '输入建议';
  @Prop testId: string = '';
  onSelect?: (item: LindoSuggestionItem) => void = undefined;
  onActiveIndexChange?: (index: number) => void = undefined;
  onDismiss?: () => void = undefined;

  private isVisible(): boolean {
    if (!this.open) {
      return false;
    }
    return this.loading || this.items.length > 0;
  }

  private selectItem(item: LindoSuggestionItem, idx: number): void {
    if (this.onActiveIndexChange !== undefined) {
      this.onActiveIndexChange(idx);
    }
    if (this.onSelect !== undefined) {
      this.onSelect(item);
    }
  }

  @Builder
  private itemLeading(item: LindoSuggestionItem): void {
    if (item.avatarSrc !== undefined && item.avatarSrc.length > 0) {
      LindoAvatar({
        name: item.label,
        imageSrc: item.avatarSrc,
        sizeVp: LindoAvatarSizes.XS,
        useDefaultsAutoRules: false,
        autoSiteRules: false
      })
    } else if (item.badgeText !== undefined && item.badgeText.length > 0) {
      LindoBadge({ kind: 'semantic', tone: 'neutral', text: item.badgeText })
    }
  }

  build() {
    if (this.isVisible()) {
      if (this.presentation === 'popover') {
        Column() {
          if (this.loading && this.items.length === 0) {
            Row({ space: 8 }) {
              LindoSpinner({ sizeVp: 14, color: this.theme.palette.surface.inkSecondary })
              Text('加载建议中…')
                .fontColor(this.theme.palette.surface.inkSecondary)
                .fontSize(lindoMetaFp(12, this.theme))
            }
            .width('100%')
            .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
            .padding({ left: 12, right: 12 })
            .alignItems(VerticalAlign.Center)
          } else {
            Scroll() {
              Column() {
                ForEach(this.items, (item: LindoSuggestionItem, idx: number) => {
                  Column() {
                    if (idx > 0) {
                      LindoDivider({ soft: true })
                    }
                    Row({ space: 8 }) {
                      this.itemLeading(item);
                      Column({ space: item.secondary !== undefined && item.secondary.length > 0 ? 1 : 0 }) {
                        Text(item.label)
                          .fontColor(
                            idx === this.activeIndex
                              ? this.theme.palette.activeChipFg
                              : this.theme.palette.surface.inkPrimary
                          )
                          .fontSize(lindoReadingFp(14, this.theme))
                          .fontWeight(FontWeight.Medium)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        if (item.secondary !== undefined && item.secondary.length > 0) {
                          Text(item.secondary)
                            .fontColor(this.theme.palette.surface.inkTertiary)
                            .fontSize(lindoMetaFp(12, this.theme))
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                        }
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)
                    }
                    .width('100%')
                    .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
                    .alignItems(VerticalAlign.Center)
                    .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                    .backgroundColor(
                      idx === this.activeIndex
                        ? this.theme.palette.activeChipBg
                        : Color.Transparent
                    )
                    .accessibilityRole(AccessibilityRoleType.OPTION)
                    .accessibilityText(item.label)
                    .onClick(() => {
                      this.selectItem(item, idx);
                    })
                  }
                  .width('100%')
                }, (item: LindoSuggestionItem) => item.id)
              }
              .width('100%')
            }
            .width('100%')
            .constraintSize({ maxHeight: 240 })
            .scrollBar(BarState.Auto)
          }
        }
        .width('100%')
        .constraintSize({ maxWidth: 320 })
        .clip(true)
        .borderRadius(lindoRadiusVp('sm', this.theme))
        .backgroundColor(this.theme.palette.surface.elevatedSurface)
        .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
        .accessibilityText(this.ariaLabel)
        .id(this.testId.length > 0 ? this.testId : undefined)
      } else {
        Row({ space: 4 }) {
          if (this.loading && this.items.length === 0) {
            Row({ space: 8 }) {
              LindoSpinner({ sizeVp: 14, color: this.theme.palette.surface.inkSecondary })
              Text('加载建议中…')
                .fontColor(this.theme.palette.surface.inkSecondary)
                .fontSize(lindoMetaFp(12, this.theme))
            }
            .layoutWeight(1)
            .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
            .padding({ left: 12, right: 12 })
            .alignItems(VerticalAlign.Center)
          } else {
            Scroll() {
              Row({ space: 6 }) {
                ForEach(this.items, (item: LindoSuggestionItem, idx: number) => {
                  Row({ space: 6 }) {
                    this.itemLeading(item);
                    Text(item.label)
                      .fontColor(
                        idx === this.activeIndex
                          ? this.theme.palette.activeChipFg
                          : this.theme.palette.surface.inkPrimary
                      )
                      .fontSize(lindoMetaFp(12.5, this.theme))
                      .fontWeight(FontWeight.Medium)
                      .maxLines(1)
                    if (item.secondary !== undefined && item.secondary.length > 0) {
                      Text(item.secondary)
                        .fontColor(this.theme.palette.surface.inkTertiary)
                        .fontSize(lindoMetaFp(11.5, this.theme))
                        .maxLines(1)
                    }
                  }
                  .constraintSize({
                    minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
                    minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
                  })
                  .justifyContent(FlexAlign.Center)
                  .alignItems(VerticalAlign.Center)
                  .padding({ left: 10, right: 10 })
                  .borderRadius(lindoRadiusVp('xs', this.theme))
                  .backgroundColor(
                    idx === this.activeIndex
                      ? this.theme.palette.activeChipBg
                      : this.theme.palette.surface.subtleSurface
                  )
                  .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
                  .accessibilityRole(AccessibilityRoleType.OPTION)
                  .accessibilityText(item.label)
                  .onClick(() => {
                    this.selectItem(item, idx);
                  })
                }, (item: LindoSuggestionItem) => item.id)
              }
              .padding({ left: 8, right: 8 })
              .alignItems(VerticalAlign.Center)
            }
            .layoutWeight(1)
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
          }

          if (this.onDismiss !== undefined) {
            LindoIconButton({
              iconName: 'Close',
              label: '关闭建议',
              buttonSize: 'sm',
              onAction: this.onDismiss
            })
          }
        }
        .width('100%')
        .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
        .alignItems(VerticalAlign.Center)
        .padding({ top: 4, bottom: 4 })
        .backgroundColor(this.theme.palette.surface.elevatedSurface)
        .border({ width: { top: LindoMetrics.HAIRLINE, bottom: LindoMetrics.HAIRLINE }, color: this.theme.palette.surface.hairline })
        .accessibilityText(this.ariaLabel)
        .id(this.testId.length > 0 ? this.testId : undefined)
      }
    }
  }
}
