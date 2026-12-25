// Lindo UI HarmonyOS NEXT — L4 Overlays: LindoPopoverMenu & LindoTooltip (1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoDivider, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoKbd } from '../primitives/LindoFeedbackPrimitives';

@Builder
function emptyPopoverAnchor(): void {
}

export interface LindoMenuItem {
  readonly id: string;
  readonly label: string;
  readonly description?: string;
  readonly iconName?: string;
  readonly shortcut?: string;
  readonly checked?: boolean;
  readonly destructive?: boolean;
  readonly enabled?: boolean;
  readonly dividerBefore?: boolean;
}

/**
 * LD-POPOVER: Lightweight anchored popover menu (`sm(10vp)` radius, `elevatedSurface`, `0.5vp` hairline).
 * Never opens a full-screen scrim for 2-5 lightweight actions; auto-centers rows when `description` is omitted.
 */
@Component
export struct LindoPopoverMenu {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop expanded: boolean = false;
  @Prop items: LindoMenuItem[] = [];
  @Prop placement: Placement = Placement.BottomRight;
  @Prop anchorX: number = -1;
  @Prop anchorY: number = -1;
  @Prop testId: string = '';
  @BuilderParam anchor: () => void = emptyPopoverAnchor;
  onSelect?: (id: string) => void = undefined;
  onDismiss?: () => void = undefined;

  private hasAnchorOffset(): boolean {
    return this.anchorX >= 0 || this.anchorY >= 0;
  }

  private resolveItemTint(item: LindoMenuItem): string {
    if (item.destructive === true) {
      return this.theme.palette.semantic.danger;
    }
    if (item.checked === true) {
      return this.theme.palette.accent;
    }
    return this.theme.palette.surface.inkPrimary;
  }

  private hasDesc(item: LindoMenuItem): boolean {
    return item.description !== undefined && item.description.length > 0;
  }

  @Builder
  private menuPopupBuilder(): void {
    Column() {
      ForEach(this.items, (item: LindoMenuItem) => {
        Column() {
          if (item.dividerBefore === true) {
            LindoDivider({ soft: true })
          }
          Row({ space: 10 }) {
            if (item.iconName !== undefined && item.iconName.length > 0) {
              LindoIcon({
                name: item.iconName,
                sizeVp: 16,
                color: this.resolveItemTint(item)
              })
            }

            Column({ space: this.hasDesc(item) ? 2 : 0 }) {
              Text(item.label)
                .fontColor(this.resolveItemTint(item))
                .fontSize(lindoReadingFp(14, this.theme))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              if (this.hasDesc(item)) {
                Text(item.description ?? '')
                  .fontColor(this.theme.palette.surface.inkTertiary)
                  .fontSize(lindoMetaFp(12, this.theme))
              }
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            if (item.shortcut !== undefined && item.shortcut.length > 0) {
              LindoKbd({ text: item.shortcut })
            }
            if (item.checked === true) {
              LindoIcon({
                name: 'Check',
                sizeVp: 14,
                color: this.theme.palette.accent
              })
            }
          }
          .width('100%')
          .constraintSize({ minWidth: 176, minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
          .alignItems(this.hasDesc(item) ? VerticalAlign.Top : VerticalAlign.Center)
          .padding({ left: 12, right: 12, top: 8, bottom: 8 })
          .opacity(item.enabled === false ? 0.45 : 1.0)
          .enabled(item.enabled !== false)
          .accessibilityRole(AccessibilityRoleType.MENU_ITEM)
          .accessibilityText(item.label)
          .onClick(() => {
            if (item.enabled === false) {
              return;
            }
            if (this.onDismiss !== undefined) {
              this.onDismiss();
            }
            if (this.onSelect !== undefined) {
              this.onSelect(item.id);
            }
          })
        }
        .width('100%')
      }, (item: LindoMenuItem) => item.id)
    }
    .constraintSize({ minWidth: 180, maxWidth: 280 })
    .padding({ top: 4, bottom: 4 })
    .borderRadius(lindoRadiusVp('sm', this.theme))
    .backgroundColor(this.theme.palette.surface.elevatedSurface)
    .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
  }

  build() {
    Row() {
      this.anchor();
    }
    .id(this.testId.length > 0 ? this.testId : undefined)
    .bindPopup(this.expanded, {
      builder: this.menuPopupBuilder,
      placement: this.placement,
      offset: this.hasAnchorOffset()
        ? { x: Math.max(0, this.anchorX), y: Math.max(0, this.anchorY) }
        : undefined,
      enableArrow: false,
      autoCancel: true,
      popupColor: this.theme.palette.surface.elevatedSurface,
      radius: lindoRadiusVp('sm', this.theme),
      onStateChange: (e) => {
        if (!e.isVisible && this.expanded && this.onDismiss !== undefined) {
          this.onDismiss();
        }
      }
    })
  }
}

/**
 * LD-TOOLTIP: Restrained bordered tooltip bubble (`xs(6vp)` radius, optional shortcut keycap).
 */
@Component
export struct LindoTooltip {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop text: string = '';
  @Prop shortcut: string = '';

  build() {
    Row({ space: 6 }) {
      Text(this.text)
        .fontColor(this.theme.palette.surface.inkPrimary)
        .fontSize(lindoMetaFp(12, this.theme))
      if (this.shortcut.length > 0) {
        LindoKbd({ text: this.shortcut })
      }
    }
    .alignItems(VerticalAlign.Center)
    .padding({ left: 8, right: 8, top: 4, bottom: 4 })
    .borderRadius(lindoRadiusVp('xs', this.theme))
    .backgroundColor(this.theme.palette.surface.elevatedSurface)
    .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
  }
}
