// Lindo UI HarmonyOS NEXT — L1 Primitives: LindoButton & LindoIconButton (1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoChromeFp,
  lindoRadiusVp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoSpinner } from './LindoFeedbackPrimitives';

export type LindoButtonVariant = 'primary' | 'tonal' | 'ghost' | 'danger' | 'danger_solid';
export type LindoButtonSize = 'sm' | 'md';

/**
 * LD-BTN: Canonical Lindo Button (1:1 parity with Android Compose `LindoButton`):
 * - `xs(6vp)` / lightweight `0vp` radius (never pill-shaped dialog footers)
 * - Minimum `44vp` mobile accessible hit height wrapping compact `32vp`/`36vp` visual pill
 * - Single-line `maxLines(1)` + `TextOverflow.Ellipsis` protection
 * - Linear `LindoSpinner` when `loading = true`
 */
@Component
export struct LindoButton {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop text: string = '';
  @Prop variant: LindoButtonVariant = 'tonal';
  @Prop buttonSize: LindoButtonSize = 'md';
  @Prop leadingIcon: string = '';
  @Prop trailingIcon: string = '';
  @Prop loading: boolean = false;
  @Prop isEnabled: boolean = true;
  @Prop fullWidth: boolean = false;
  @Prop testId: string = '';
  onAction?: () => void = undefined;

  private isInteractive(): boolean {
    return this.isEnabled && !this.loading;
  }

  private resolveBg(): ResourceColor {
    const p = this.theme.palette;
    switch (this.variant) {
      case 'primary':
        return p.publishBg;
      case 'tonal':
        return p.surface.subtleSurface;
      case 'ghost':
        return Color.Transparent;
      case 'danger':
        return p.semantic.dangerBg;
      case 'danger_solid':
        return p.semantic.danger;
    }
  }

  private resolveFg(): string {
    const p = this.theme.palette;
    switch (this.variant) {
      case 'primary':
        return p.publishFg;
      case 'tonal':
      case 'ghost':
        return p.surface.inkPrimary;
      case 'danger':
        return p.semantic.danger;
      case 'danger_solid':
        return p.semantic.onDanger;
    }
  }

  private resolveBorderColor(): string {
    const p = this.theme.palette;
    if (this.variant === 'tonal') {
      return p.surface.hairline;
    }
    if (this.variant === 'danger') {
      return p.semantic.dangerBorder;
    }
    return '';
  }

  build() {
    Row() {
      Row({ space: 6 }) {
        if (this.loading) {
          LindoSpinner({ sizeVp: 14, color: this.resolveFg() })
        } else if (this.leadingIcon.length > 0) {
          LindoIcon({ name: this.leadingIcon, sizeVp: 15, color: this.resolveFg() })
        }
        Text(this.text)
          .fontColor(this.resolveFg())
          .fontSize(lindoChromeFp(13.5, this.theme))
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (!this.loading && this.trailingIcon.length > 0) {
          LindoIcon({ name: this.trailingIcon, sizeVp: 15, color: this.resolveFg() })
        }
      }
      .width(this.fullWidth ? '100%' : undefined)
      .constraintSize({ minHeight: this.buttonSize === 'sm' ? 32 : 36 })
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .padding({
        left: this.buttonSize === 'sm' ? 10 : 14,
        right: this.buttonSize === 'sm' ? 10 : 14,
        top: this.buttonSize === 'sm' ? 6 : 8,
        bottom: this.buttonSize === 'sm' ? 6 : 8
      })
      .backgroundColor(this.resolveBg())
      .borderRadius(lindoRadiusVp('xs', this.theme))
      .border(
        this.resolveBorderColor().length > 0
          ? { width: LindoMetrics.HAIRLINE, color: this.resolveBorderColor() }
          : { width: 0 }
      )
    }
    .width(this.fullWidth ? '100%' : undefined)
    .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .opacity(this.isInteractive() ? 1.0 : 0.45)
    .enabled(this.isInteractive())
    .id(this.testId.length > 0 ? this.testId : undefined)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(this.text)
    .onClick(() => {
      if (this.isInteractive() && this.onAction !== undefined) {
        this.onAction();
      }
    })
  }
}

export type LindoIconButtonTone = 'default' | 'accent' | 'danger' | 'on_dark';

/**
 * LD-ICON-BTN: Canonical IconButton enforcing `>= 44vp` mobile tap target (1:1 parity with Android Compose).
 */
@Component
export struct LindoIconButton {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop iconName: string = 'MoreHoriz';
  @Prop label: string = '';
  @Prop buttonSize: LindoButtonSize = 'md';
  @Prop tone: LindoIconButtonTone = 'default';
  @Prop iconColorOverride: string = '';
  @Prop active: boolean = false;
  @Prop isEnabled: boolean = true;
  @Prop testId: string = '';
  onAction?: () => void = undefined;

  private resolveTint(): string {
    if (this.iconColorOverride.length > 0) {
      return this.iconColorOverride;
    }
    const p = this.theme.palette;
    if (this.tone === 'on_dark') {
      return p.isDark ? p.surface.inkPrimary : p.semantic.onDanger;
    }
    if (this.tone === 'danger') {
      return p.semantic.danger;
    }
    if (this.active || this.tone === 'accent') {
      return p.accent;
    }
    return p.surface.inkSecondary;
  }

  build() {
    Row() {
      LindoIcon({
        name: this.iconName,
        sizeVp: this.buttonSize === 'sm' ? 16 : 18,
        color: this.resolveTint()
      })
    }
    .constraintSize({
      minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
      minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
    })
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .borderRadius(lindoRadiusVp('xs', this.theme))
    .backgroundColor(this.active ? this.theme.palette.activeChipBg : Color.Transparent)
    .opacity(this.isEnabled ? 1.0 : 0.45)
    .enabled(this.isEnabled)
    .id(this.testId.length > 0 ? this.testId : undefined)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(this.label.length > 0 ? this.label : this.iconName)
    .onClick(() => {
      if (this.isEnabled && this.onAction !== undefined) {
        this.onAction();
      }
    })
  }
}
