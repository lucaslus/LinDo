// Lindo UI HarmonyOS NEXT — L4 Overlay: LindoActionSheet (LD-ACTION-SHEET, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoDivider, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoSwitch } from '../forms/LindoToggle';
import { LindoButton } from '../primitives/LindoButton';
import { LindoBottomSheet } from './LindoBottomSheet';

export type LindoActionSheetItemKind = 'action' | 'toggle';

export interface LindoActionSheetItem {
  readonly id: string;
  readonly title: string;
  readonly subtitle?: string;
  readonly icon?: string;
  readonly kind?: LindoActionSheetItemKind;
  readonly checked?: boolean;
  readonly destructive?: boolean;
  readonly isDisabled?: boolean;
  readonly dividerBefore?: boolean;
  readonly onSelect?: () => void;
  readonly onToggle?: (next: boolean) => void;
}

/**
 * LD-ACTION-SHEET: Vertical icon/title/subtitle action & inline toggle drawer built strictly on
 * `LindoBottomSheet` (inherits `BlurStyle.NONE`, ZERO raw sheets or blur).
 * Action rows auto-close when `closeOnAction = true`; toggle rows keep the sheet open with zero nested buttons.
 */
@Component
export struct LindoActionSheet {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop open: boolean = false;
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop items: LindoActionSheetItem[] = [];
  @Prop cancelLabel: string = '';
  @Prop closeOnAction: boolean = true;
  @Prop testId: string = '';
  onDismiss?: () => void = undefined;

  private hasSubtitle(item: LindoActionSheetItem): boolean {
    return item.subtitle !== undefined && item.subtitle.length > 0;
  }

  private iconColor(item: LindoActionSheetItem): string {
    if (item.isDisabled === true) {
      return this.theme.palette.surface.inkTertiary;
    }
    if (item.destructive === true) {
      return this.theme.palette.semantic.danger;
    }
    return this.theme.palette.surface.inkSecondary;
  }

  private titleColor(item: LindoActionSheetItem): string {
    if (item.isDisabled === true) {
      return this.theme.palette.surface.inkTertiary;
    }
    if (item.destructive === true) {
      return this.theme.palette.semantic.danger;
    }
    return this.theme.palette.surface.inkPrimary;
  }

  @Builder
  private sheetRowsBuilder(): void {
    Column({ space: 0 }) {
      ForEach(this.items, (item: LindoActionSheetItem, idx: number) => {
        Column({ space: 0 }) {
          if (idx > 0 && item.dividerBefore === true) {
            LindoDivider({ soft: false })
          } else if (idx > 0) {
            LindoDivider({
              soft: true,
              insetStartVp: item.icon !== undefined && item.icon.length > 0 ? 50 : LindoMetrics.PAGE_HORIZONTAL
            })
          }

          if (item.kind === 'toggle') {
            // Toggle row: non-button wrapper so LindoSwitch is never nested inside a BUTTON
            Row({ space: 14 }) {
              if (item.icon !== undefined && item.icon.length > 0) {
                Column() {
                  LindoIcon({
                    name: item.icon,
                    sizeVp: 19,
                    color: this.iconColor(item)
                  })
                }
                .margin({ top: this.hasSubtitle(item) ? 2 : 0 })
              }

              Column({ space: this.hasSubtitle(item) ? 2 : 0 }) {
                Text(item.title)
                  .fontColor(this.titleColor(item))
                  .fontSize(lindoReadingFp(15, this.theme))
                  .fontWeight(FontWeight.Medium)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                if (this.hasSubtitle(item)) {
                  Text(item.subtitle ?? '')
                    .fontColor(this.theme.palette.surface.inkTertiary)
                    .fontSize(lindoMetaFp(12, this.theme))
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              LindoSwitch({
                checked: item.checked === true,
                isEnabled: item.isDisabled !== true,
                label: item.title,
                showLabel: false,
                onCheckedChange: (next: boolean) => {
                  if (item.isDisabled !== true && item.onToggle !== undefined) {
                    item.onToggle(next);
                  }
                }
              })
            }
            .width('100%')
            .constraintSize({ minHeight: 48 })
            .alignItems(this.hasSubtitle(item) ? VerticalAlign.Top : VerticalAlign.Center)
            .padding({
              left: LindoMetrics.PAGE_HORIZONTAL,
              right: LindoMetrics.PAGE_HORIZONTAL,
              top: 10,
              bottom: 10
            })
            .opacity(item.isDisabled === true ? 0.45 : 1.0)
          } else {
            // Action row: full-width clickable button (>= 48vp)
            Row({ space: 14 }) {
              if (item.icon !== undefined && item.icon.length > 0) {
                Column() {
                  LindoIcon({
                    name: item.icon,
                    sizeVp: 19,
                    color: this.iconColor(item)
                  })
                }
                .margin({ top: this.hasSubtitle(item) ? 2 : 0 })
              }

              Column({ space: this.hasSubtitle(item) ? 2 : 0 }) {
                Text(item.title)
                  .fontColor(this.titleColor(item))
                  .fontSize(lindoReadingFp(15, this.theme))
                  .fontWeight(FontWeight.Medium)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                if (this.hasSubtitle(item)) {
                  Text(item.subtitle ?? '')
                    .fontColor(this.theme.palette.surface.inkTertiary)
                    .fontSize(lindoMetaFp(12, this.theme))
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .constraintSize({ minHeight: 48 })
            .alignItems(this.hasSubtitle(item) ? VerticalAlign.Top : VerticalAlign.Center)
            .padding({
              left: LindoMetrics.PAGE_HORIZONTAL,
              right: LindoMetrics.PAGE_HORIZONTAL,
              top: 10,
              bottom: 10
            })
            .opacity(item.isDisabled === true ? 0.45 : 1.0)
            .enabled(item.isDisabled !== true)
            .accessibilityRole(AccessibilityRoleType.BUTTON)
            .accessibilityText(this.hasSubtitle(item) ? `${item.title}，${item.subtitle}` : item.title)
            .onClick(() => {
              if (item.isDisabled === true) {
                return;
              }
              if (item.onSelect !== undefined) {
                item.onSelect();
              }
              if (this.closeOnAction && this.onDismiss !== undefined) {
                this.onDismiss();
              }
            })
          }
        }
        .width('100%')
      }, (item: LindoActionSheetItem) => item.id)

      if (this.cancelLabel.length > 0) {
        LindoDivider({ soft: true })
        Column() {
          LindoButton({
            text: this.cancelLabel,
            variant: 'tonal',
            fullWidth: true,
            onAction: () => {
              if (this.onDismiss !== undefined) {
                this.onDismiss();
              }
            }
          })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 10, bottom: 16 })
      } else {
        Row().height(12)
      }
    }
    .width('100%')
  }

  build() {
    LindoBottomSheet({
      open: this.open,
      title: this.title,
      subtitle: this.subtitle,
      testId: this.testId,
      onDismiss: this.onDismiss,
      content: () => {
        this.sheetRowsBuilder();
      }
    })
  }
}
