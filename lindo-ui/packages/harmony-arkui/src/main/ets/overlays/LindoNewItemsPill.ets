// Lindo UI HarmonyOS NEXT — L4 Overlay: LindoNewItemsPill (LD-NEW-ITEMS-PILL / LD-224, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  LindoThemeState,
  lindoWithAlpha
} from '../foundations/LindoTheme';

export type LindoNewItemsDirection = 'up' | 'down';
export type LindoNewItemsTone = 'accent' | 'neutral';

/**
 * LD-NEW-ITEMS-PILL: Single-line floating jump/new-items pill ("有新消息 / 回到最新 / 回顶").
 * Direct fix for LD-224: supports explicit `bottomClearance` and fits cleanly inside `LindoOverlayStack`.
 * HARD REDLINE #6: solid `elevatedSurface` + hairline (ZERO glass blur); strict sibling dismiss button.
 */
@Component
export struct LindoNewItemsPill {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop visible: boolean = true;
  @Prop label: string = '';
  @Prop count: number = 0;
  @Prop arrowDirection: LindoNewItemsDirection = 'up';
  @Prop tone: LindoNewItemsTone = 'accent';
  @Prop bottomClearance: number = 0;
  @Prop testId: string = '';
  onAction?: () => void = undefined;
  onDismiss?: () => void = undefined;

  private resolveFg(): string {
    return this.tone === 'accent'
      ? this.theme.palette.accent
      : this.theme.palette.surface.inkPrimary;
  }

  private resolveBorder(): string {
    return this.tone === 'accent'
      ? lindoWithAlpha(this.theme.palette.accent, 0.45)
      : this.theme.palette.surface.hairline;
  }

  build() {
    if (this.visible) {
      Row({ space: 0 }) {
        // Primary action target (>= 44×44vp touch target wrapping sleek 32vp pill visual)
        Row({ space: 6 }) {
          LindoIcon({
            name: this.arrowDirection === 'down' ? 'ChevronDown' : 'ChevronUp',
            sizeVp: 13.5,
            color: this.resolveFg()
          })
          Text(this.count > 0 ? `${this.label} · ${this.count}` : this.label)
            .fontColor(this.resolveFg())
            .fontSize(lindoMetaFp(12, this.theme))
            .fontWeight(FontWeight.Medium)
            .maxLines(1)
        }
        .constraintSize({
          minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
          minHeight: 34
        })
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .padding({ left: 12, right: this.onDismiss !== undefined ? 4 : 12 })
        .responseRegion({ x: 0, y: -5, width: '100%', height: LindoMetrics.MOBILE_MIN_HIT_TARGET })
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityText(this.count > 0 ? `${this.label} ${this.count} 条` : this.label)
        .onClick(() => {
          if (this.onAction !== undefined) {
            this.onAction();
          }
        })

        if (this.onDismiss !== undefined) {
          Row() {
            LindoIcon({ name: 'Close', sizeVp: 13, color: this.theme.palette.surface.inkSecondary })
          }
          .constraintSize({ minWidth: 34, minHeight: 34 })
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .responseRegion({ x: 0, y: -5, width: 38, height: LindoMetrics.MOBILE_MIN_HIT_TARGET })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText('关闭提示胶囊')
          .onClick(() => {
            if (this.onDismiss !== undefined) {
              this.onDismiss();
            }
          })
        }
      }
      .alignItems(VerticalAlign.Center)
      .borderRadius(this.theme.palette.isLightweight ? 0 : lindoRadiusVp('pill', this.theme))
      .backgroundColor(this.theme.palette.surface.elevatedSurface)
      .border({ width: LindoMetrics.HAIRLINE, color: this.resolveBorder() })
      .shadow(
        this.theme.palette.isLightweight
          ? { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 }
          : { radius: 10, color: this.theme.palette.semantic.scrimSheet, offsetX: 0, offsetY: 3 }
      )
      .margin({ bottom: Math.max(0, this.bottomClearance) })
      .id(this.testId.length > 0 ? this.testId : undefined)
    }
  }
}
