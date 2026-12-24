// Lindo UI HarmonyOS NEXT — L2 Forms: LindoSwitch & LindoCheckbox (1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';

/**
 * LD-SWITCH: Instant-effect switch (pill track, accent on / tonalPill off, >= 44vp touch target).
 * Automatically centers vertically (`VerticalAlign.Center`) when `description` is empty.
 */
@Component
export struct LindoSwitch {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop checked: boolean = false;
  @Prop label: string = '';
  @Prop description: string = '';
  @Prop showLabel: boolean = false;
  @Prop isEnabled: boolean = true;
  onCheckedChange?: (next: boolean) => void = undefined;

  private hasDesc(): boolean {
    return this.description.length > 0;
  }

  private renderText(): boolean {
    return this.showLabel || this.hasDesc();
  }

  private toggle(): void {
    if (this.isEnabled && this.onCheckedChange !== undefined) {
      this.onCheckedChange(!this.checked);
    }
  }

  @Builder
  private switchTrack(): void {
    Row() {
      Row()
        .width(18)
        .height(18)
        .borderRadius(lindoRadiusVp('pill', this.theme))
        .backgroundColor(this.checked ? this.theme.palette.publishFg : this.theme.palette.surface.elevatedSurface)
        .translate({ x: this.checked ? 16 : 0 })
        .animation(this.theme.reduceMotion ? undefined : { duration: 140, curve: Curve.EaseOut })
    }
    .width(38)
    .height(22)
    .padding(2)
    .alignItems(VerticalAlign.Center)
    .borderRadius(lindoRadiusVp('pill', this.theme))
    .backgroundColor(this.checked ? this.theme.palette.accent : this.theme.palette.surface.tonalPill)
    .animation(this.theme.reduceMotion ? undefined : { duration: 140, curve: Curve.EaseOut })
  }

  build() {
    if (!this.renderText()) {
      Row() {
        this.switchTrack();
      }
      .constraintSize({ minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET, minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .opacity(this.isEnabled ? 1.0 : 0.45)
      .enabled(this.isEnabled)
      .accessibilityRole(AccessibilityRoleType.SWITCH)
      .accessibilityText(this.label.length > 0 ? this.label : (this.checked ? '已开启' : '已关闭'))
      .onClick(() => {
        this.toggle();
      })
    } else {
      Row({ space: 10 }) {
        Column() {
          this.switchTrack();
        }
        .margin({ top: this.hasDesc() ? 2 : 0 })

        Column({ space: this.hasDesc() ? 2 : 0 }) {
          if (this.label.length > 0) {
            Text(this.label)
              .fontColor(this.theme.palette.surface.inkPrimary)
              .fontSize(lindoReadingFp(14, this.theme))
          }
          if (this.hasDesc()) {
            Text(this.description)
              .fontColor(this.theme.palette.surface.inkTertiary)
              .fontSize(lindoMetaFp(12, this.theme))
          }
        }
        .alignItems(HorizontalAlign.Start)
      }
      .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
      .alignItems(this.hasDesc() ? VerticalAlign.Top : VerticalAlign.Center)
      .padding({ left: 4, right: 4, top: 4, bottom: 4 })
      .borderRadius(lindoRadiusVp('xs', this.theme))
      .opacity(this.isEnabled ? 1.0 : 0.45)
      .enabled(this.isEnabled)
      .accessibilityRole(AccessibilityRoleType.SWITCH)
      .accessibilityText(this.label.length > 0 ? this.label : (this.checked ? '已开启' : '已关闭'))
      .onClick(() => {
        this.toggle();
      })
    }
  }
}

/**
 * LD-CHECKBOX: Semantic custom checkbox (`1.25vp inkTertiary` unchecked border for crisp dark contrast).
 * Automatically centers vertically (`VerticalAlign.Center`) when `description` is empty.
 */
@Component
export struct LindoCheckbox {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop checked: boolean = false;
  @Prop label: string = '';
  @Prop description: string = '';
  @Prop indeterminate: boolean = false;
  @Prop isEnabled: boolean = true;
  onCheckedChange?: (next: boolean) => void = undefined;

  private hasDesc(): boolean {
    return this.description.length > 0;
  }

  private isFilled(): boolean {
    return this.checked || this.indeterminate;
  }

  build() {
    Row({ space: 10 }) {
      Row() {
        if (this.indeterminate) {
          Row()
            .width(9)
            .height(2)
            .backgroundColor(this.theme.palette.publishFg)
        } else if (this.checked) {
          LindoIcon({
            name: 'Check',
            sizeVp: 12,
            color: this.theme.palette.publishFg
          })
        }
      }
      .width(18)
      .height(18)
      .margin({ top: this.hasDesc() ? 2 : 0 })
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .borderRadius(lindoRadiusVp('xs', this.theme))
      .backgroundColor(this.isFilled() ? this.theme.palette.accent : this.theme.palette.surface.subtleSurface)
      .border({
        width: 1.25,
        color: this.isFilled() ? this.theme.palette.accent : this.theme.palette.surface.inkTertiary
      })

      if (this.label.length > 0 || this.hasDesc()) {
        Column({ space: this.hasDesc() ? 2 : 0 }) {
          if (this.label.length > 0) {
            Text(this.label)
              .fontColor(this.theme.palette.surface.inkPrimary)
              .fontSize(lindoReadingFp(14, this.theme))
          }
          if (this.hasDesc()) {
            Text(this.description)
              .fontColor(this.theme.palette.surface.inkTertiary)
              .fontSize(lindoMetaFp(12, this.theme))
          }
        }
        .alignItems(HorizontalAlign.Start)
      }
    }
    .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
    .alignItems(this.hasDesc() ? VerticalAlign.Top : VerticalAlign.Center)
    .padding({ left: 4, right: 4, top: 4, bottom: 4 })
    .borderRadius(lindoRadiusVp('xs', this.theme))
    .opacity(this.isEnabled ? 1.0 : 0.45)
    .enabled(this.isEnabled)
    .accessibilityRole(AccessibilityRoleType.CHECKBOX)
    .accessibilityText(this.label.length > 0 ? this.label : (this.checked ? '已选中' : '未选中'))
    .onClick(() => {
      if (this.isEnabled && this.onCheckedChange !== undefined) {
        this.onCheckedChange(!this.checked);
      }
    })
  }
}
