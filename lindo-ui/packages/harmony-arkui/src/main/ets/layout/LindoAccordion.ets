// Lindo UI HarmonyOS NEXT — L3 Layout: LindoAccordion (LD-ACCORDION / LD-193, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { toggleLindoAccordionKeys } from '../foundations/LindoExtensibility';
import { LindoDivider, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoBadge } from '../primitives/LindoBadge';

@Builder
function emptyAccordionItemSlot(_item: LindoAccordionItem): void {
}

export interface LindoAccordionItem {
  readonly key: string;
  readonly title: string;
  readonly subtitle?: string;
  readonly summaryText?: string;
  readonly badgeText?: string;
  readonly isDisabled?: boolean;
  readonly disabled?: boolean;
}

/**
 * LD-ACCORDION: Flat hairline-separated accordion group (supports FAQ panels & LD-193 nested settings).
 * Strictly gates controlled mode on `isControlled` while still notifying `onExpandedKeysChange` in uncontrolled mode.
 * Redline #8: auto-centers vertically when `subtitle` is omitted.
 */
@Component
export struct LindoAccordion {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop items: LindoAccordionItem[] = [];
  @Prop isControlled: boolean = false;
  @Prop expandedKeys: string[] = [];
  @Prop defaultExpandedKeys: string[] = [];
  @Prop allowMultiple: boolean = true;
  @Prop showDividers: boolean = true;
  @Prop hasItemContent: boolean = false;
  @Prop testId: string = '';
  @BuilderParam itemContent: (item: LindoAccordionItem) => void = emptyAccordionItemSlot;
  onExpandedKeysChange?: (nextKeys: string[]) => void = undefined;

  @State private internalExpandedKeys: string[] = [];

  aboutToAppear(): void {
    this.internalExpandedKeys = this.defaultExpandedKeys.slice();
  }

  private activeKeys(): string[] {
    return this.isControlled ? this.expandedKeys : this.internalExpandedKeys;
  }

  private isItemExpanded(key: string): boolean {
    return this.activeKeys().indexOf(key) >= 0;
  }

  private isItemDisabled(item: LindoAccordionItem): boolean {
    return item.isDisabled === true || item.disabled === true;
  }

  private hasSubtitle(item: LindoAccordionItem): boolean {
    return item.subtitle !== undefined && item.subtitle.length > 0;
  }

  private toggleKey(item: LindoAccordionItem): void {
    if (this.isItemDisabled(item)) {
      return;
    }
    const next: string[] = toggleLindoAccordionKeys(this.activeKeys(), item.key, this.allowMultiple);
    if (!this.isControlled) {
      if (this.theme.reduceMotion) {
        this.internalExpandedKeys = next;
      } else {
        try {
          this.getUIContext().animateTo({ duration: LindoMetrics.MOTION_NORMAL_MS, curve: Curve.EaseOut }, () => {
            this.internalExpandedKeys = next;
          });
        } catch (_err) {
          this.internalExpandedKeys = next;
        }
      }
    }
    if (this.onExpandedKeysChange !== undefined) {
      this.onExpandedKeysChange(next);
    }
  }

  build() {
    Column() {
      ForEach(this.items, (item: LindoAccordionItem, idx: number) => {
        Column() {
          if (this.showDividers && idx > 0) {
            LindoDivider({ soft: true })
          }

          Row({ space: 10 }) {
            Column({ space: this.hasSubtitle(item) ? 2 : 0 }) {
              Row({ space: 6 }) {
                Text(item.title)
                  .fontColor(this.theme.palette.surface.inkPrimary)
                  .fontSize(lindoReadingFp(15, this.theme))
                  .fontWeight(FontWeight.Medium)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .flexShrink(1)
                if (item.badgeText !== undefined && item.badgeText.length > 0) {
                  LindoBadge({ kind: 'semantic', tone: 'neutral', text: item.badgeText })
                }
              }
              .alignItems(VerticalAlign.Center)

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

            LindoIcon({
              name: this.isItemExpanded(item.key) ? 'ChevronUp' : 'ChevronDown',
              sizeVp: 15,
              color: this.theme.palette.surface.inkTertiary
            })
          }
          .width('100%')
          .constraintSize({ minHeight: LindoMetrics.SETTING_ROW_MIN_HEIGHT })
          .alignItems(this.hasSubtitle(item) ? VerticalAlign.Top : VerticalAlign.Center)
          .padding({
            left: LindoMetrics.PAGE_HORIZONTAL,
            right: LindoMetrics.PAGE_HORIZONTAL,
            top: 12,
            bottom: 12
          })
          .opacity(this.isItemDisabled(item) ? 0.45 : 1.0)
          .enabled(!this.isItemDisabled(item))
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText(`${item.title}，${this.isItemExpanded(item.key) ? '已展开' : '已收起'}`)
          .onClick(() => {
            this.toggleKey(item);
          })

          if (this.isItemExpanded(item.key)) {
            Column() {
              if (this.hasItemContent) {
                this.itemContent(item);
              } else if (item.summaryText !== undefined && item.summaryText.length > 0) {
                Text(item.summaryText)
                  .fontColor(this.theme.palette.surface.inkSecondary)
                  .fontSize(lindoReadingFp(13.5, this.theme))
                  .lineHeight(lindoReadingFp(20, this.theme))
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding({
              left: LindoMetrics.PAGE_HORIZONTAL,
              right: LindoMetrics.PAGE_HORIZONTAL,
              bottom: 14
            })
          }
        }
        .width('100%')
      }, (item: LindoAccordionItem) => item.key)
    }
    .width('100%')
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
