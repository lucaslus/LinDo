// Lindo UI HarmonyOS NEXT — L3 Layout: LindoExpandableSettingRow & LindoSwitchSettingRow (1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoSwitch } from '../forms/LindoToggle';
import { LindoDivider, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';

@Builder
function emptySettingSlot(): void {
}

/**
 * LD-SETTING-EXPAND: Signature Lindo inline expandable setting row (1:1 parity with Android Compose):
 * - Collapsed: `[Icon?] [Title + Subtitle?] [valueVisual? value?] [Chevron]`
 * - Expanded: inline indented controls without repeating the title
 */
@Component
export struct LindoExpandableSettingRow {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop title: string = '';
  @Prop iconName: string = '';
  @Prop subtitle: string = '';
  @Prop value: string = '';
  @Prop initialExpanded: boolean = false;
  @Prop isControlledExpanded: boolean = false;
  @Prop expanded: boolean = false;
  @Prop fullWidth: boolean = false;
  @Prop showDivider: boolean = true;
  @Prop hasValueVisual: boolean = false;
  @Prop hasHeaderAction: boolean = false;
  @Prop testId: string = '';
  @BuilderParam valueVisual: () => void = emptySettingSlot;
  @BuilderParam headerAction: () => void = emptySettingSlot;
  @BuilderParam content: () => void = emptySettingSlot;
  onExpandedChange?: (next: boolean) => void = undefined;

  @State private internalExpanded: boolean = false;

  aboutToAppear(): void {
    this.internalExpanded = this.initialExpanded;
  }

  private isControlled(): boolean {
    return this.isControlledExpanded;
  }

  private effectiveExpanded(): boolean {
    return this.isControlled() ? this.expanded : this.internalExpanded;
  }

  private toggleExpanded(): void {
    const next: boolean = !this.effectiveExpanded();
    if (this.isControlled()) {
      if (this.onExpandedChange !== undefined) {
        this.onExpandedChange(next);
      }
      return;
    }
    if (this.theme.reduceMotion) {
      this.internalExpanded = next;
    } else {
      try {
        this.getUIContext().animateTo({ duration: 180, curve: Curve.EaseOut }, () => {
          this.internalExpanded = next;
        });
      } catch (_err) {
        this.internalExpanded = next;
      }
    }
    if (this.onExpandedChange !== undefined) {
      this.onExpandedChange(next);
    }
  }

  private hasSub(): boolean {
    return this.subtitle.length > 0;
  }

  private contentInsetVp(): number {
    return this.iconName.length > 0 ? 50 : LindoMetrics.PAGE_HORIZONTAL;
  }

  build() {
    Column() {
      Row({ space: 14 }) {
        if (this.iconName.length > 0) {
          LindoIcon({
            name: this.iconName,
            sizeVp: 19,
            color: this.theme.palette.surface.inkSecondary
          })
        }

        Column({ space: this.hasSub() ? 2 : 0 }) {
          Text(this.title)
            .fontColor(this.theme.palette.surface.inkPrimary)
            .fontSize(lindoReadingFp(15, this.theme))
            .fontWeight(FontWeight.Medium)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.hasSub()) {
            Text(this.subtitle)
              .fontColor(this.theme.palette.surface.inkTertiary)
              .fontSize(lindoMetaFp(12, this.theme))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (!this.effectiveExpanded() && (this.value.length > 0 || this.hasValueVisual)) {
          Row({ space: 6 }) {
            if (this.hasValueVisual) {
              this.valueVisual();
            }
            if (this.value.length > 0) {
              Text(this.value)
                .fontColor(this.theme.palette.surface.inkTertiary)
                .fontSize(lindoMetaFp(12.5, this.theme))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: 120 })
            }
          }
          .alignItems(VerticalAlign.Center)
        }

        if (this.effectiveExpanded() && this.hasHeaderAction) {
          this.headerAction();
        }

        LindoIcon({
          name: this.effectiveExpanded() ? 'ChevronUp' : 'ChevronDown',
          sizeVp: 14,
          color: this.theme.palette.surface.inkTertiary
        })
      }
      .width('100%')
      .constraintSize({ minHeight: LindoMetrics.SETTING_ROW_MIN_HEIGHT })
      .alignItems(VerticalAlign.Center)
      .padding({
        left: LindoMetrics.PAGE_HORIZONTAL,
        right: LindoMetrics.PAGE_HORIZONTAL,
        top: 12,
        bottom: 12
      })
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityText(this.title)
      .onClick(() => {
        this.toggleExpanded();
      })

      if (this.effectiveExpanded()) {
        Column() {
          this.content();
        }
        .width('100%')
        .constraintSize(this.fullWidth ? undefined : { maxWidth: LindoMetrics.SETTINGS_MAX_WIDTH })
        .alignItems(HorizontalAlign.Start)
        .padding({
          left: this.contentInsetVp(),
          right: LindoMetrics.PAGE_HORIZONTAL,
          bottom: 14
        })
      }

      if (this.showDivider) {
        LindoDivider({ soft: true, insetStartVp: this.contentInsetVp() })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}

/**
 * LD-SETTING-SWITCH: Whole-row tappable instant switch setting row (`minHeight >= 48vp`, 1:1 parity with Android Compose).
 */
@Component
export struct LindoSwitchSettingRow {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop title: string = '';
  @Prop checked: boolean = false;
  @Prop iconName: string = '';
  @Prop description: string = '';
  @Prop info: string = '';
  @Prop statusNote: string = '';
  @Prop inlineStatusNote: string = '';
  @Prop isEnabled: boolean = true;
  @Prop showDivider: boolean = true;
  @Prop testId: string = '';
  onCheckedChange?: (next: boolean) => void = undefined;

  @State private infoOpen: boolean = false;

  private toggleInfo(): void {
    const next: boolean = !this.infoOpen;
    if (this.theme.reduceMotion) {
      this.infoOpen = next;
    } else {
      try {
        this.getUIContext().animateTo({ duration: 160, curve: Curve.EaseOut }, () => {
          this.infoOpen = next;
        });
      } catch (_err) {
        this.infoOpen = next;
      }
    }
  }

  private hasSecondary(): boolean {
    return this.description.length > 0 || this.statusNote.length > 0;
  }

  private insetVp(): number {
    return this.iconName.length > 0 ? 50 : LindoMetrics.PAGE_HORIZONTAL;
  }

  build() {
    Column() {
      Row({ space: 14 }) {
        if (this.iconName.length > 0) {
          LindoIcon({
            name: this.iconName,
            sizeVp: 19,
            color: this.theme.palette.surface.inkSecondary
          })
        }

        Column({ space: this.hasSecondary() ? 2 : 0 }) {
          Row({ space: 6 }) {
            Text(this.title)
              .fontColor(this.theme.palette.surface.inkPrimary)
              .fontSize(lindoReadingFp(15, this.theme))
              .fontWeight(FontWeight.Medium)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (this.inlineStatusNote.length > 0) {
              Text(this.inlineStatusNote)
                .fontColor(this.theme.palette.accent)
                .fontSize(lindoMetaFp(11.5, this.theme))
                .fontWeight(FontWeight.Medium)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            if (this.info.length > 0) {
              Row() {
                LindoIcon({
                  name: 'InfoCircle',
                  sizeVp: 14,
                  color: this.theme.palette.surface.inkTertiary
                })
              }
              .constraintSize({
                minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
                minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
              })
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .accessibilityRole(AccessibilityRoleType.BUTTON)
              .accessibilityText('查看说明')
              .onClick(() => {
                this.toggleInfo();
              })
            }
          }
          .alignItems(VerticalAlign.Center)

          if (this.description.length > 0) {
            Text(this.description)
              .fontColor(this.theme.palette.surface.inkTertiary)
              .fontSize(lindoMetaFp(12, this.theme))
          }
          if (this.statusNote.length > 0) {
            Text(this.statusNote)
              .fontColor(this.theme.palette.accent)
              .fontSize(lindoMetaFp(12, this.theme))
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        LindoSwitch({
          checked: this.checked,
          isEnabled: this.isEnabled,
          onCheckedChange: this.onCheckedChange
        })
      }
      .width('100%')
      .constraintSize({ minHeight: LindoMetrics.SETTING_ROW_MIN_HEIGHT })
      .alignItems(VerticalAlign.Center)
      .padding({
        left: LindoMetrics.PAGE_HORIZONTAL,
        right: LindoMetrics.PAGE_HORIZONTAL,
        top: 10,
        bottom: 10
      })
      .opacity(this.isEnabled ? 1.0 : 0.45)
      .enabled(this.isEnabled)
      .onClick(() => {
        if (this.isEnabled && this.onCheckedChange !== undefined) {
          this.onCheckedChange(!this.checked);
        }
      })

      if (this.info.length > 0 && this.infoOpen) {
        Text(this.info)
          .fontColor(this.theme.palette.surface.inkSecondary)
          .fontSize(lindoMetaFp(12, this.theme))
          .padding({
            left: this.insetVp(),
            right: LindoMetrics.PAGE_HORIZONTAL,
            bottom: 12
          })
      }

      if (this.showDivider) {
        LindoDivider({ soft: true, insetStartVp: this.insetVp() })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
