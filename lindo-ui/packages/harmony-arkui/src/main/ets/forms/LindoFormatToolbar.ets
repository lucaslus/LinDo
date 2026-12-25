// Lindo UI HarmonyOS NEXT — L2 Form: LindoFormatToolbar (LD-FORMAT-TOOLBAR, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoDivider, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoRadiusVp,
  LindoThemeState
} from '../foundations/LindoTheme';

@Builder
function emptyFormatToolbarSlot(): void {
}

export type LindoFormatToolbarLayout = 'scroll-row' | 'two-row';

export interface LindoFormatAction {
  readonly id: string;
  readonly label: string;
  readonly icon: string;
  readonly shortcut?: string;
  readonly isDisabled?: boolean;
  readonly disabled?: boolean;
  readonly dividerAfter?: boolean;
  readonly row?: 1 | 2;
}

/**
 * LD-FORMAT-TOOLBAR: Pure data-driven formatting toolbar (scroll-row or two-row layout).
 * Zero BBCode/Markdown/Discourse logic inside; enforces >= 44×44vp non-overlapping touch targets.
 */
@Component
export struct LindoFormatToolbar {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop items: LindoFormatAction[] = [];
  @Prop layout: LindoFormatToolbarLayout = 'scroll-row';
  @Prop activeIds: string[] = [];
  @Prop canUndo: boolean = false;
  @Prop canRedo: boolean = false;
  @Prop hasTrailing: boolean = false;
  @Prop ariaLabel: string = '格式工具栏';
  @Prop testId: string = '';
  @BuilderParam trailing: () => void = emptyFormatToolbarSlot;
  onAction?: (id: string) => void = undefined;
  onUndo?: () => void = undefined;
  onRedo?: () => void = undefined;

  private isActionActive(id: string): boolean {
    return this.activeIds.indexOf(id) >= 0;
  }

  private isActionDisabled(item: LindoFormatAction): boolean {
    return item.isDisabled === true || item.disabled === true;
  }

  private hasHistoryControls(): boolean {
    return this.onUndo !== undefined || this.onRedo !== undefined;
  }

  private hasExplicitRows(): boolean {
    for (let i: number = 0; i < this.items.length; i++) {
      if (this.items[i].row === 1 || this.items[i].row === 2) {
        return true;
      }
    }
    return false;
  }

  private firstRowItems(): LindoFormatAction[] {
    if (this.hasExplicitRows()) {
      const out: LindoFormatAction[] = [];
      for (let i: number = 0; i < this.items.length; i++) {
        if (this.items[i].row !== 2) {
          out.push(this.items[i]);
        }
      }
      return out;
    }
    const split: number = Math.ceil(this.items.length / 2);
    return this.items.slice(0, split);
  }

  private secondRowItems(): LindoFormatAction[] {
    if (this.hasExplicitRows()) {
      const out: LindoFormatAction[] = [];
      for (let i: number = 0; i < this.items.length; i++) {
        if (this.items[i].row === 2) {
          out.push(this.items[i]);
        }
      }
      return out;
    }
    const split: number = Math.ceil(this.items.length / 2);
    return this.items.slice(split);
  }

  @Builder
  private historyButtons(): void {
    if (this.onUndo !== undefined) {
      Row() {
        LindoIcon({
          name: 'Undo',
          sizeVp: 18,
          color: this.canUndo ? this.theme.palette.surface.inkSecondary : this.theme.palette.surface.inkTertiary
        })
      }
      .constraintSize({
        minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
        minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
      })
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .borderRadius(lindoRadiusVp('xs', this.theme))
      .opacity(this.canUndo ? 1.0 : 0.4)
      .enabled(this.canUndo)
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityText('撤销')
      .onClick(() => {
        if (this.canUndo && this.onUndo !== undefined) {
          this.onUndo();
        }
      })
    }
    if (this.onRedo !== undefined) {
      Row() {
        LindoIcon({
          name: 'Redo',
          sizeVp: 18,
          color: this.canRedo ? this.theme.palette.surface.inkSecondary : this.theme.palette.surface.inkTertiary
        })
      }
      .constraintSize({
        minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
        minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
      })
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .borderRadius(lindoRadiusVp('xs', this.theme))
      .opacity(this.canRedo ? 1.0 : 0.4)
      .enabled(this.canRedo)
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityText('重做')
      .onClick(() => {
        if (this.canRedo && this.onRedo !== undefined) {
          this.onRedo();
        }
      })
    }
    if (this.hasHistoryControls() && this.items.length > 0) {
      LindoDivider({ orientation: 'vertical', soft: true, lengthVp: 18 })
    }
  }

  @Builder
  private actionButton(item: LindoFormatAction, equalWeight: boolean): void {
    Row({ space: 2 }) {
      Row() {
        Row() {
          LindoIcon({
            name: item.icon,
            sizeVp: 18,
            color: this.isActionActive(item.id)
              ? this.theme.palette.activeChipFg
              : (this.isActionDisabled(item)
                ? this.theme.palette.surface.inkTertiary
                : this.theme.palette.surface.inkSecondary)
          })
        }
        .constraintSize({ minWidth: 34, minHeight: 34 })
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(lindoRadiusVp('xs', this.theme))
        .backgroundColor(this.isActionActive(item.id) ? this.theme.palette.activeChipBg : Color.Transparent)
      }
      .layoutWeight(equalWeight ? 1 : 0)
      .constraintSize({
        minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
        minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
      })
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .opacity(this.isActionDisabled(item) ? 0.4 : 1.0)
      .enabled(!this.isActionDisabled(item))
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityText(this.isActionActive(item.id) ? `${item.label}，已启用` : item.label)
      .onClick(() => {
        if (!this.isActionDisabled(item) && this.onAction !== undefined) {
          this.onAction(item.id);
        }
      })

      if (item.dividerAfter === true) {
        LindoDivider({ orientation: 'vertical', soft: true, lengthVp: 18 })
      }
    }
    .layoutWeight(equalWeight ? 1 : 0)
    .alignItems(VerticalAlign.Center)
  }

  build() {
    if (this.layout === 'two-row') {
      Row() {
        Column({ space: 2 }) {
          Row({ space: 2 }) {
            if (this.hasHistoryControls()) {
              this.historyButtons();
            }
            ForEach(this.firstRowItems(), (item: LindoFormatAction) => {
              this.actionButton(item, true);
            }, (item: LindoFormatAction) => item.id)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (this.secondRowItems().length > 0 || this.hasTrailing) {
            Row({ space: 2 }) {
              if (this.secondRowItems().length > 0) {
                Row({ space: 2 }) {
                  ForEach(this.secondRowItems(), (item: LindoFormatAction) => {
                    this.actionButton(item, true);
                  }, (item: LindoFormatAction) => item.id)
                }
                .layoutWeight(1)
                .alignItems(VerticalAlign.Center)
              } else {
                Blank()
              }

              if (this.hasTrailing) {
                if (this.secondRowItems().length > 0) {
                  LindoDivider({ orientation: 'vertical', soft: true, lengthVp: 18 })
                }
                Row({ space: 2 }) {
                  this.trailing();
                }
                .alignItems(VerticalAlign.Center)
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
        }
        .width('100%')
        .constraintSize({ maxWidth: 504 })
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
      .backgroundColor(this.theme.palette.surface.cardSurface)
      .accessibilityText(this.ariaLabel)
      .id(this.testId.length > 0 ? this.testId : undefined)
    } else {
      Row({ space: 4 }) {
        Scroll() {
          Row({ space: 2 }) {
            if (this.hasHistoryControls()) {
              this.historyButtons();
            }
            ForEach(this.items, (item: LindoFormatAction) => {
              this.actionButton(item, false);
            }, (item: LindoFormatAction) => item.id)
          }
          .alignItems(VerticalAlign.Center)
          .padding({ left: 6, right: 6 })
        }
        .layoutWeight(1)
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)

        if (this.hasTrailing) {
          LindoDivider({ orientation: 'vertical', soft: true, lengthVp: 18 })
          Row({ space: 2 }) {
            this.trailing();
          }
          .padding({ right: 6 })
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
      .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
      .alignItems(VerticalAlign.Center)
      .backgroundColor(this.theme.palette.surface.cardSurface)
      .accessibilityText(this.ariaLabel)
      .id(this.testId.length > 0 ? this.testId : undefined)
    }
  }
}
