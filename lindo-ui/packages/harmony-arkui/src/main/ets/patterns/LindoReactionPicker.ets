// Lindo UI HarmonyOS NEXT — L5 Pattern: LindoReactionPicker (LD-REACTION-PICKER, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState,
  lindoWithAlpha
} from '../foundations/LindoTheme';
import { LindoIconButton } from '../primitives/LindoButton';

@Builder
function emptyReactionGlyphSlot(_option: LindoReactionOption): void {
}

export interface LindoReactionOption {
  readonly id: string;
  readonly emoji: string;
  readonly label?: string;
  readonly imageUrl?: string;
  readonly count?: number;
}

/**
 * LD-REACTION-PICKER: Horizontal scrollable quick-reaction pill tray with active highlight,
 * optional custom `glyphContent` slot, strict sibling close trigger, and >= 44×44vp targets.
 * Solid `elevatedSurface` + hairline (ZERO glass blur).
 */
@Component
export struct LindoReactionPicker {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop options: LindoReactionOption[] = [];
  @Prop selectedId: string = '';
  @Prop ariaLabel: string = '快捷表态';
  @Prop hasGlyphContent: boolean = false;
  @Prop testId: string = '';
  @BuilderParam glyphContent: (option: LindoReactionOption) => void = emptyReactionGlyphSlot;
  onSelect?: (option: LindoReactionOption) => void = undefined;
  onClose?: () => void = undefined;

  private optionA11yText(opt: LindoReactionOption, active: boolean): string {
    let text: string = opt.label !== undefined && opt.label.length > 0 ? opt.label : opt.emoji;
    if (opt.count !== undefined && opt.count > 0) {
      text += `，${Math.floor(opt.count)}`;
    }
    if (active) {
      text += '，已选中';
    }
    return text;
  }

  build() {
    if (this.options.length > 0) {
      Row({ space: 4 }) {
        Scroll() {
          Row({ space: 4 }) {
            ForEach(this.options, (opt: LindoReactionOption) => {
              Row({ space: 4 }) {
                if (this.hasGlyphContent) {
                  this.glyphContent(opt);
                } else if (opt.imageUrl !== undefined && opt.imageUrl.length > 0) {
                  Image(opt.imageUrl)
                    .width(20)
                    .height(20)
                    .objectFit(ImageFit.Contain)
                } else {
                  Text(opt.emoji)
                    .fontSize(lindoReadingFp(18, this.theme))
                    .maxLines(1)
                }

                if (opt.count !== undefined && opt.count > 0) {
                  Text(`${Math.floor(opt.count)}`)
                    .fontColor(
                      opt.id === this.selectedId
                        ? this.theme.palette.activeChipFg
                        : this.theme.palette.surface.inkSecondary
                    )
                    .fontSize(lindoMetaFp(11.5, this.theme))
                    .fontWeight(FontWeight.Medium)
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
              .borderRadius(lindoRadiusVp('pill', this.theme))
              .backgroundColor(
                opt.id === this.selectedId
                  ? this.theme.palette.activeChipBg
                  : Color.Transparent
              )
              .border({
                width: opt.id === this.selectedId ? 0.6 : 0,
                color: opt.id === this.selectedId
                  ? lindoWithAlpha(this.theme.palette.accent, 0.45)
                  : Color.Transparent
              })
              .accessibilityRole(AccessibilityRoleType.BUTTON)
              .accessibilityText(this.optionA11yText(opt, opt.id === this.selectedId))
              .onClick(() => {
                if (this.onSelect !== undefined) {
                  this.onSelect(opt);
                }
              })
            }, (opt: LindoReactionOption) => opt.id)
          }
          .padding({ left: 4, right: 4 })
          .alignItems(VerticalAlign.Center)
        }
        .layoutWeight(1)
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)

        if (this.onClose !== undefined) {
          LindoIconButton({
            iconName: 'Close',
            label: '收起表态栏',
            buttonSize: 'sm',
            onAction: this.onClose
          })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 4, right: 4, top: 4, bottom: 4 })
      .borderRadius(this.theme.palette.isLightweight ? 0 : lindoRadiusVp('pill', this.theme))
      .backgroundColor(this.theme.palette.surface.subtleSurface)
      .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
      .shadow(
        this.theme.palette.isLightweight
          ? { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 }
          : { radius: 10, color: this.theme.palette.semantic.scrimSheet, offsetX: 0, offsetY: 3 }
      )
      .accessibilityText(this.ariaLabel)
      .id(this.testId.length > 0 ? this.testId : undefined)
    }
  }
}
