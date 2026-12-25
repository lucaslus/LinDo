// Lindo UI HarmonyOS NEXT — L5 Pattern: LindoPinnedTopicsBar (LD-PINNED-BAR, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoDivider, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoBadge } from '../primitives/LindoBadge';

export interface LindoPinnedTopicItem {
  readonly id: string;
  readonly title: string;
  readonly unread?: boolean;
  readonly category?: string;
  readonly timeAgo?: string;
}

/**
 * LD-PINNED-BAR: Collapsible pinned topics strip (collapsed shows count + first title + unread dot,
 * expanded reveals flat hairline rows with >= 44vp touch targets). Renders nothing when `items` is empty.
 */
@Component
export struct LindoPinnedTopicsBar {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop items: LindoPinnedTopicItem[] = [];
  @Prop isControlledExpanded: boolean = false;
  @Prop expanded: boolean = false;
  @Prop defaultExpanded: boolean = false;
  @Prop pinnedLabel: string = '置顶';
  @Prop showDivider: boolean = true;
  @Prop testId: string = '';
  onSelect?: (item: LindoPinnedTopicItem) => void = undefined;
  onExpandedChange?: (next: boolean) => void = undefined;

  @State private internalExpanded: boolean = false;

  aboutToAppear(): void {
    this.internalExpanded = this.defaultExpanded;
  }

  private isExpanded(): boolean {
    return this.isControlledExpanded ? this.expanded : this.internalExpanded;
  }

  private hasAnyUnread(): boolean {
    for (let i: number = 0; i < this.items.length; i++) {
      if (this.items[i].unread === true) {
        return true;
      }
    }
    return false;
  }

  private toggleExpanded(): void {
    const next: boolean = !this.isExpanded();
    if (!this.isControlledExpanded) {
      if (this.theme.reduceMotion) {
        this.internalExpanded = next;
      } else {
        try {
          this.getUIContext().animateTo({ duration: LindoMetrics.MOTION_FAST_MS, curve: Curve.EaseOut }, () => {
            this.internalExpanded = next;
          });
        } catch (_err) {
          this.internalExpanded = next;
        }
      }
    }
    if (this.onExpandedChange !== undefined) {
      this.onExpandedChange(next);
    }
  }

  private metaLine(item: LindoPinnedTopicItem): string {
    const parts: string[] = [];
    if (item.category !== undefined && item.category.trim().length > 0) {
      parts.push(item.category.trim());
    }
    if (item.timeAgo !== undefined && item.timeAgo.trim().length > 0) {
      parts.push(item.timeAgo.trim());
    }
    return parts.join(' · ');
  }

  build() {
    if (this.items.length > 0) {
      Column({ space: 0 }) {
        // Calm neutral pinned summary header (avoids loud gold pill stealing feed focus)
        Row({ space: 8 }) {
          Row({ space: 4 }) {
            LindoIcon({
              name: 'Pin',
              sizeVp: 12.5,
              color: this.theme.palette.surface.inkTertiary
            })
            Text(`${this.items.length} ${this.pinnedLabel}`)
              .fontColor(this.theme.palette.surface.inkSecondary)
              .fontSize(lindoMetaFp(11.5, this.theme))
              .fontWeight(FontWeight.Medium)
              .maxLines(1)
          }
          .alignItems(VerticalAlign.Center)
          .padding({ left: 6, right: 6, top: 2.5, bottom: 2.5 })
          .borderRadius(this.theme.palette.isLightweight ? 0 : 5)
          .backgroundColor(this.theme.palette.surface.tonalPill)
          .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })

          if (!this.isExpanded()) {
            Text(this.items[0].title)
              .fontColor(this.theme.palette.surface.inkPrimary)
              .fontSize(lindoReadingFp(13.5, this.theme))
              .fontWeight(FontWeight.Medium)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          } else {
            Row().layoutWeight(1)
          }

          if (this.hasAnyUnread()) {
            LindoBadge({ kind: 'dot', tone: 'accent' })
          }

          LindoIcon({
            name: this.isExpanded() ? 'ChevronUp' : 'ChevronDown',
            sizeVp: 14,
            color: this.theme.palette.surface.inkTertiary
          })
        }
        .width('100%')
        .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
        .alignItems(VerticalAlign.Center)
        .padding({ left: LindoMetrics.PAGE_HORIZONTAL, right: LindoMetrics.PAGE_HORIZONTAL, top: 6, bottom: 6 })
        .backgroundColor(this.theme.palette.surface.subtleSurface)
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityText(
          `${this.items.length} 条${this.pinnedLabel}话题，${this.isExpanded() ? '点击收起' : '点击展开'}`
        )
        .onClick(() => {
          this.toggleExpanded();
        })

        if (this.isExpanded()) {
          Column({ space: 0 }) {
            ForEach(this.items, (item: LindoPinnedTopicItem) => {
              Column({ space: 0 }) {
                LindoDivider({ soft: true })
                Row({ space: 8 }) {
                  if (item.unread === true) {
                    LindoBadge({ kind: 'dot', tone: 'accent' })
                  }

                  Column({ space: this.metaLine(item).length > 0 ? 2 : 0 }) {
                    Text(item.title)
                      .fontColor(this.theme.palette.surface.inkPrimary)
                      .fontSize(lindoReadingFp(14, this.theme))
                      .fontWeight(item.unread === true ? FontWeight.Medium : FontWeight.Normal)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    if (this.metaLine(item).length > 0) {
                      Text(this.metaLine(item))
                        .fontColor(this.theme.palette.surface.inkTertiary)
                        .fontSize(lindoMetaFp(11.5, this.theme))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  LindoIcon({
                    name: 'ChevronRight',
                    sizeVp: 13,
                    color: this.theme.palette.surface.inkTertiary
                  })
                }
                .width('100%')
                .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
                .alignItems(VerticalAlign.Center)
                .padding({
                  left: LindoMetrics.PAGE_HORIZONTAL,
                  right: LindoMetrics.PAGE_HORIZONTAL,
                  top: 8,
                  bottom: 8
                })
                .backgroundColor(this.theme.palette.surface.cardSurface)
                .accessibilityRole(AccessibilityRoleType.BUTTON)
                .accessibilityText(item.unread === true ? `${item.title}，未读` : item.title)
                .onClick(() => {
                  if (this.onSelect !== undefined) {
                    this.onSelect(item);
                  }
                })
              }
              .width('100%')
            }, (item: LindoPinnedTopicItem) => item.id)
          }
          .width('100%')
        }

        if (this.showDivider) {
          LindoDivider({ soft: true })
        }
      }
      .width('100%')
      .id(this.testId.length > 0 ? this.testId : undefined)
    }
  }
}
