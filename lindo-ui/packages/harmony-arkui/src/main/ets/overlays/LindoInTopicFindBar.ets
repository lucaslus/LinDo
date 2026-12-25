// Lindo UI HarmonyOS NEXT — L4 Overlay: LindoInTopicFindBar (LD-FIND-BAR, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { formatLindoFindMatchCounter } from '../foundations/LindoExtensibility';
import { LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState,
  lindoWithAlpha
} from '../foundations/LindoTheme';
import { LindoIconButton } from '../primitives/LindoButton';

/**
 * LD-FIND-BAR: Floating in-topic find bar (`activeMatch/totalMatches` or `"无匹配"`,
 * Enter -> next, Shift+Enter -> prev, Escape -> close, optional case-sensitive toggle).
 * Solid `elevatedSurface` + hairline + subtle shadow (ZERO blur); `>= 44×44vp` touch targets.
 */
@Component
export struct LindoInTopicFindBar {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop open: boolean = true;
  @Prop query: string = '';
  @Prop activeMatch: number = 0;
  @Prop totalMatches: number = 0;
  @Prop placeholder: string = '在帖内查找…';
  @Prop caseSensitive: boolean = false;
  @Prop testId: string = '';
  onQueryChange?: (next: string) => void = undefined;
  onPrev?: () => void = undefined;
  onNext?: () => void = undefined;
  onClose?: () => void = undefined;
  onToggleCaseSensitive?: () => void = undefined;

  private lastShiftEnterMs: number = 0;

  private isShiftDown(event: KeyEvent): boolean {
    try {
      if (event.getModifierKeyState !== undefined) {
        return event.getModifierKeyState(['Shift']);
      }
    } catch (_err) {
      return false;
    }
    return false;
  }

  private counterLabel(): string {
    return formatLindoFindMatchCounter(this.query, this.activeMatch, this.totalMatches);
  }

  private hasNoMatches(): boolean {
    return this.query.trim().length > 0 && this.totalMatches <= 0;
  }

  build() {
    if (this.open) {
      Row({ space: 4 }) {
        Row({ space: 6 }) {
          LindoIcon({
            name: 'Search',
            sizeVp: 15,
            color: this.theme.palette.surface.inkTertiary
          })

          TextInput({ text: this.query, placeholder: this.placeholder })
            .layoutWeight(1)
            .constraintSize({ minHeight: 36 })
            .fontColor(this.theme.palette.surface.inkPrimary)
            .placeholderColor(this.theme.palette.surface.inkTertiary)
            .fontSize(lindoReadingFp(14, this.theme))
            .placeholderFont({ size: lindoReadingFp(14, this.theme) })
            .caretColor(this.theme.palette.accent)
            .backgroundColor(Color.Transparent)
            .padding({ left: 0, right: 0, top: 4, bottom: 4 })
            .enterKeyType(EnterKeyType.Search)
            .onChange((next: string) => {
              if (this.onQueryChange !== undefined) {
                this.onQueryChange(next);
              }
            })
            .onSubmit((_enterKey: EnterKeyType) => {
              if (Date.now() - this.lastShiftEnterMs < 120) {
                return;
              }
              if (this.totalMatches > 0 && this.onNext !== undefined) {
                this.onNext();
              }
            })
            .onKeyEvent((event: KeyEvent) => {
              if (event.type !== KeyType.Down) {
                return;
              }
              if (event.keyCode === 2070) {
                if (this.onClose !== undefined) {
                  event.stopPropagation();
                  this.onClose();
                }
                return;
              }
              if (event.keyCode === 2054 && this.isShiftDown(event) && this.totalMatches > 0) {
                this.lastShiftEnterMs = Date.now();
                event.stopPropagation();
                if (this.onPrev !== undefined) {
                  this.onPrev();
                }
              }
            })

          if (this.counterLabel().length > 0) {
            Text(this.counterLabel())
              .fontColor(
                this.hasNoMatches()
                  ? this.theme.palette.semantic.danger
                  : this.theme.palette.surface.inkTertiary
              )
              .fontSize(lindoMetaFp(12, this.theme))
              .fontWeight(FontWeight.Medium)
              .maxLines(1)
          }
        }
        .layoutWeight(1)
        .alignItems(VerticalAlign.Center)
        .padding({ left: 10, right: 8 })
        .borderRadius(lindoRadiusVp('xs', this.theme))
        .backgroundColor(this.theme.palette.surface.subtleSurface)
        .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })

        if (this.onToggleCaseSensitive !== undefined) {
          Row() {
            Text('Aa')
              .fontColor(
                this.caseSensitive
                  ? this.theme.palette.activeChipFg
                  : this.theme.palette.surface.inkSecondary
              )
              .fontSize(lindoMetaFp(12.5, this.theme))
              .fontWeight(FontWeight.Medium)
              .maxLines(1)
          }
          .constraintSize({
            minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
            minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
          })
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .borderRadius(lindoRadiusVp('xs', this.theme))
          .backgroundColor(
            this.caseSensitive ? this.theme.palette.activeChipBg : Color.Transparent
          )
          .border({
            width: this.caseSensitive ? LindoMetrics.HAIRLINE : 0,
            color: this.caseSensitive
              ? lindoWithAlpha(this.theme.palette.accent, 0.5)
              : Color.Transparent
          })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText(this.caseSensitive ? '区分大小写，已开启' : '区分大小写，未开启')
          .onClick(() => {
            if (this.onToggleCaseSensitive !== undefined) {
              this.onToggleCaseSensitive();
            }
          })
        }

        LindoIconButton({
          iconName: 'ChevronUp',
          label: '上一个匹配',
          buttonSize: 'sm',
          isEnabled: this.totalMatches > 0,
          onAction: () => {
            if (this.totalMatches > 0 && this.onPrev !== undefined) {
              this.onPrev();
            }
          }
        })

        LindoIconButton({
          iconName: 'ChevronDown',
          label: '下一个匹配',
          buttonSize: 'sm',
          isEnabled: this.totalMatches > 0,
          onAction: () => {
            if (this.totalMatches > 0 && this.onNext !== undefined) {
              this.onNext();
            }
          }
        })

        LindoIconButton({
          iconName: 'Close',
          label: '关闭帖内查找',
          buttonSize: 'sm',
          onAction: () => {
            if (this.onClose !== undefined) {
              this.onClose();
            }
          }
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 8, right: 4, top: 6, bottom: 6 })
      .borderRadius(lindoRadiusVp('sm', this.theme))
      .backgroundColor(this.theme.palette.surface.elevatedSurface)
      .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
      .shadow(
        this.theme.palette.isLightweight
          ? { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 }
          : { radius: 12, color: this.theme.palette.semantic.scrimSheet, offsetX: 0, offsetY: 4 }
      )
      .id(this.testId.length > 0 ? this.testId : undefined)
    }
  }
}
