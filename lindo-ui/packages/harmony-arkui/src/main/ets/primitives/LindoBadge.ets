// Lindo UI HarmonyOS NEXT — L1 Primitives: LindoBadge & LindoChip (1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { formatLindoBadgeCount } from '../foundations/LindoExtensibility';
import { LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  LindoThemeState,
  lindoWithAlpha
} from '../foundations/LindoTheme';

export type LindoBadgeKind = 'dot' | 'count' | 'trust_level' | 'semantic';
export type LindoBadgeTone = 'neutral' | 'accent' | 'success' | 'warning' | 'danger' | 'info';

/**
 * LD-BADGE: Unread dot, 99+ count, unified `Lv.N` trust level, and semantic pill (1:1 parity with Android Compose).
 */
@Component
export struct LindoBadge {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop kind: LindoBadgeKind = 'semantic';
  @Prop tone: LindoBadgeTone = 'neutral';
  @Prop count: number = 0;
  @Prop maxCount: number = 99;
  @Prop level: number = 0;
  @Prop text: string = '';
  @Prop iconName: string = '';
  @Prop testId: string = '';

  private resolveSemanticBg(): string {
    const p = this.theme.palette;
    switch (this.tone) {
      case 'accent':
        return p.activeChipBg;
      case 'success':
        return p.semantic.successBg;
      case 'warning':
        return p.semantic.warningBg;
      case 'danger':
        return p.semantic.dangerBg;
      case 'info':
        return p.semantic.infoBg;
      case 'neutral':
      default:
        return p.surface.subtleSurface;
    }
  }

  private resolveSemanticFg(): string {
    const p = this.theme.palette;
    switch (this.tone) {
      case 'accent':
        return p.activeChipFg;
      case 'success':
        return p.semantic.success;
      case 'warning':
        return p.semantic.warning;
      case 'danger':
        return p.semantic.danger;
      case 'info':
        return p.semantic.info;
      case 'neutral':
      default:
        return p.surface.inkSecondary;
    }
  }

  build() {
    if (this.kind === 'dot') {
      Row()
        .width(7)
        .height(7)
        .borderRadius(lindoRadiusVp('pill', this.theme))
        .backgroundColor(this.tone === 'accent' ? this.theme.palette.accent : this.theme.palette.semantic.unreadDot)
        .accessibilityText('未读')
        .id(this.testId.length > 0 ? this.testId : undefined)
    } else if (this.kind === 'count') {
      Row() {
        Text(formatLindoBadgeCount(this.count, this.maxCount))
          .fontColor(this.theme.palette.semantic.unreadBadgeFg)
          .fontSize(lindoMetaFp(11.5, this.theme))
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
      }
      .constraintSize({ minWidth: 18, minHeight: 18 })
      .padding({ left: 5, right: 5 })
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .borderRadius(lindoRadiusVp('pill', this.theme))
      .backgroundColor(this.theme.palette.unreadBadgeBg)
      .accessibilityGroup(true)
      .accessibilityText(`${Math.max(0, this.count)} 条未读`)
      .id(this.testId.length > 0 ? this.testId : undefined)
    } else if (this.kind === 'trust_level') {
      Row() {
        Text(`Lv.${Math.max(0, this.level)}`)
          .fontColor(this.theme.palette.surface.inkSecondary)
          .fontSize(lindoMetaFp(11.5, this.theme))
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
      }
      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
      .borderRadius(lindoRadiusVp('xs', this.theme))
      .backgroundColor(this.theme.palette.surface.subtleSurface)
      .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
      .accessibilityGroup(true)
      .accessibilityText(`信任等级 Lv.${Math.max(0, this.level)}`)
      .id(this.testId.length > 0 ? this.testId : undefined)
    } else {
      Row({ space: 4 }) {
        if (this.iconName.length > 0) {
          LindoIcon({ name: this.iconName, sizeVp: 12, color: this.resolveSemanticFg() })
        }
        if (this.text.length > 0) {
          Text(this.text)
            .fontColor(this.resolveSemanticFg())
            .fontSize(lindoMetaFp(11.5, this.theme))
            .fontWeight(FontWeight.Medium)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(VerticalAlign.Center)
      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
      .borderRadius(lindoRadiusVp('xs', this.theme))
      .backgroundColor(this.resolveSemanticBg())
      .accessibilityGroup(true)
      .accessibilityText(this.text)
      .id(this.testId.length > 0 ? this.testId : undefined)
    }
  }
}

/**
 * LD-CHIP: Uniform `xs(6vp)` / lightweight `0vp` radius interactive chip (1:1 parity with Android Compose).
 * Uses sibling interactive targets + `.responseRegion(...)` (`>= 44vp`) so there is ZERO nested BUTTON
 * violation, ZERO static-state BUTTON mislabeling, and ZERO stretched visual capsule height.
 */
@Component
export struct LindoChip {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop label: string = '';
  @Prop iconName: string = '';
  @Prop dotColor: string = '';
  @Prop selected: boolean = false;
  @Prop showCheckWhenSelected: boolean = false;
  @Prop isEnabled: boolean = true;
  @Prop testId: string = '';
  onAction?: () => void = undefined;
  onRemove?: () => void = undefined;

  private resolveFg(): string {
    return this.selected ? this.theme.palette.activeChipFg : this.theme.palette.surface.inkSecondary;
  }

  private resolveBorder(): string {
    return this.selected
      ? lindoWithAlpha(this.theme.palette.accent, 0.34)
      : this.theme.palette.surface.hairline;
  }

  @Builder
  private chipLabelContent(): void {
    if (this.dotColor.length > 0) {
      Row()
        .width(6)
        .height(6)
        .borderRadius(lindoRadiusVp('pill', this.theme))
        .backgroundColor(this.dotColor)
    }
    if (this.selected && this.showCheckWhenSelected) {
      LindoIcon({ name: 'Check', sizeVp: 12, color: this.resolveFg() })
    } else if (this.iconName.length > 0) {
      LindoIcon({ name: this.iconName, sizeVp: 12, color: this.resolveFg() })
    }
    Text(this.label)
      .fontColor(this.resolveFg())
      .fontSize(lindoMetaFp(12, this.theme))
      .fontWeight(FontWeight.Medium)
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
  }

  build() {
    if (this.onRemove !== undefined) {
      // Non-interactive visual capsule container holding sibling label target + sibling remove button
      Row({ space: 4 }) {
        if (this.onAction !== undefined) {
          Row({ space: 4 }) {
            this.chipLabelContent();
          }
          .alignItems(VerticalAlign.Center)
          .responseRegion({ x: 0, y: -8, width: '100%', height: LindoMetrics.MOBILE_MIN_HIT_TARGET })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText(this.label)
          .onClick(() => {
            if (this.isEnabled && this.onAction !== undefined) {
              this.onAction();
            }
          })
        } else {
          Row({ space: 4 }) {
            this.chipLabelContent();
          }
          .alignItems(VerticalAlign.Center)
        }

        Row() {
          LindoIcon({ name: 'Close', sizeVp: 11, color: this.resolveFg() })
        }
        .constraintSize({ minWidth: 32, minHeight: 26 })
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(lindoRadiusVp('xs', this.theme))
        .responseRegion({ x: 0, y: -9, width: 36, height: LindoMetrics.MOBILE_MIN_HIT_TARGET })
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityText(`移除 ${this.label}`)
        .onClick(() => {
          if (this.isEnabled && this.onRemove !== undefined) {
            this.onRemove();
          }
        })
      }
      .constraintSize({ minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET, minHeight: 28 })
      .alignItems(VerticalAlign.Center)
      .padding({ left: 8, right: 3, top: 2, bottom: 2 })
      .borderRadius(lindoRadiusVp('xs', this.theme))
      .backgroundColor(this.selected ? this.theme.palette.activeChipBg : this.theme.palette.surface.subtleSurface)
      .border({ width: LindoMetrics.HAIRLINE, color: this.resolveBorder() })
      .opacity(this.isEnabled ? 1.0 : 0.45)
      .enabled(this.isEnabled)
      .id(this.testId.length > 0 ? this.testId : undefined)
    } else if (this.onAction !== undefined) {
      Row({ space: 4 }) {
        this.chipLabelContent();
      }
      .constraintSize({ minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET, minHeight: 28 })
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .padding({ left: 8, right: 8, top: 2, bottom: 2 })
      .borderRadius(lindoRadiusVp('xs', this.theme))
      .backgroundColor(this.selected ? this.theme.palette.activeChipBg : this.theme.palette.surface.subtleSurface)
      .border({ width: LindoMetrics.HAIRLINE, color: this.resolveBorder() })
      .responseRegion({ x: 0, y: -8, width: '100%', height: LindoMetrics.MOBILE_MIN_HIT_TARGET })
      .opacity(this.isEnabled ? 1.0 : 0.45)
      .enabled(this.isEnabled)
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityText(this.label)
      .onClick(() => {
        if (this.isEnabled && this.onAction !== undefined) {
          this.onAction();
        }
      })
      .id(this.testId.length > 0 ? this.testId : undefined)
    } else {
      // Pure static chip: zero interactive BUTTON role or click handler
      Row({ space: 4 }) {
        this.chipLabelContent();
      }
      .constraintSize({ minHeight: 28 })
      .alignItems(VerticalAlign.Center)
      .padding({ left: 8, right: 8, top: 2, bottom: 2 })
      .borderRadius(lindoRadiusVp('xs', this.theme))
      .backgroundColor(this.selected ? this.theme.palette.activeChipBg : this.theme.palette.surface.subtleSurface)
      .border({ width: LindoMetrics.HAIRLINE, color: this.resolveBorder() })
      .opacity(this.isEnabled ? 1.0 : 0.45)
      .id(this.testId.length > 0 ? this.testId : undefined)
    }
  }
}
