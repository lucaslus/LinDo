// Lindo UI HarmonyOS NEXT — L3 Layout & Lists: LindoListRow & LindoSectionHeader (1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoDivider, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoReadingFp,
  LindoThemeState,
  lindoWithAlpha
} from '../foundations/LindoTheme';

@Builder
function emptyRowSlot(): void {
}

/**
 * LD-ROW: Editorial flat hairline list row — zero boxed cards, optional selected accent rail & unread tint,
 * shorthand `title` + optional `description` OR custom `content` slot. Auto-centers when single-line.
 */
@Component
export struct LindoListRow {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop title: string = '';
  @Prop description: string = '';
  @Prop alignTop: boolean = false;
  @Prop dense: boolean = false;
  @Prop selected: boolean = false;
  @Prop unread: boolean = false;
  @Prop showDivider: boolean = true;
  @Prop dividerInsetStartVp: number = 0;
  @Prop isEnabled: boolean = true;
  @Prop hasLeading: boolean = false;
  @Prop hasTrailing: boolean = false;
  @Prop hasCustomContent: boolean = false;
  @Prop hasInteractiveChildren: boolean = false;
  @Prop testId: string = '';
  @BuilderParam leading: () => void = emptyRowSlot;
  @BuilderParam trailing: () => void = emptyRowSlot;
  @BuilderParam content: () => void = emptyRowSlot;
  onAction?: () => void = undefined;

  private resolveRowBg(): ResourceColor {
    const p = this.theme.palette;
    if (this.selected) {
      return p.surface.selectedRowBg;
    }
    if (this.unread) {
      return lindoWithAlpha(p.accent, p.semantic.unreadRowTintAlpha);
    }
    return Color.Transparent;
  }

  private hasDesc(): boolean {
    return this.description.length > 0;
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.Start }) {
        if (this.selected) {
          Row()
            .width(2.5)
            .height('70%')
            .borderRadius({ topRight: 2, bottomRight: 2 })
            .backgroundColor(this.theme.palette.accent)
        }

        Row({ space: 12 }) {
          if (this.hasLeading) {
            this.leading();
          }

          Column() {
            if (this.hasCustomContent) {
              this.content();
            } else {
              Column({ space: this.hasDesc() ? 2 : 0 }) {
                if (this.title.length > 0) {
                  Text(this.title)
                    .fontColor(this.theme.palette.surface.inkPrimary)
                    .fontSize(lindoReadingFp(15, this.theme))
                    .fontWeight(FontWeight.Medium)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                if (this.hasDesc()) {
                  Text(this.description)
                    .fontColor(this.theme.palette.surface.inkTertiary)
                    .fontSize(lindoMetaFp(12, this.theme))
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          if (this.hasTrailing) {
            this.trailing();
          }
        }
        .width('100%')
        .constraintSize({ minHeight: this.dense ? LindoMetrics.MOBILE_MIN_HIT_TARGET : LindoMetrics.SETTING_ROW_MIN_HEIGHT })
        .alignItems(this.alignTop ? VerticalAlign.Top : VerticalAlign.Center)
        .padding({
          left: LindoMetrics.PAGE_HORIZONTAL,
          right: LindoMetrics.PAGE_HORIZONTAL,
          top: this.dense ? 8 : 12,
          bottom: this.dense ? 8 : 12
        })
      }
      .width('100%')
      .backgroundColor(this.resolveRowBg())
      .opacity(this.isEnabled ? 1.0 : 0.45)
      .enabled(this.isEnabled)
      .accessibilityRole(
        this.onAction !== undefined && !this.hasInteractiveChildren
          ? AccessibilityRoleType.BUTTON
          : AccessibilityRoleType.LIST_ITEM
      )
      .onClick(() => {
        if (this.isEnabled && this.onAction !== undefined) {
          this.onAction();
        }
      })

      if (this.showDivider) {
        LindoDivider({ soft: true, insetStartVp: this.dividerInsetStartVp })
      }
    }
    .width('100%')
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}

export type LindoSectionHeaderSize = 'compact' | 'title';
export type LindoSectionDensity = 'default' | 'compact';

/**
 * LD-SECTION: Restrained list/settings section header with optional icon, count, subtitle & trailing action.
 * Supports `density: 'default' | 'compact'` (compact absorbs AccountSection / LinDoGroupHeader).
 */
@Component
export struct LindoSectionHeader {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop iconName: string = '';
  @Prop count: string = '';
  @Prop headerSize: LindoSectionHeaderSize = 'compact';
  @Prop density: LindoSectionDensity = 'default';
  @Prop showDivider: boolean = false;
  @Prop hasAction: boolean = false;
  @Prop testId: string = '';
  @BuilderParam action: () => void = emptyRowSlot;

  private hasSub(): boolean {
    return this.subtitle.length > 0;
  }

  private isCompactDensity(): boolean {
    return this.density === 'compact';
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        Column({ space: this.hasSub() ? 2 : 0 }) {
          Row({ space: 6 }) {
            if (this.iconName.length > 0) {
              LindoIcon({
                name: this.iconName,
                sizeVp: this.headerSize === 'title' && !this.isCompactDensity() ? 16 : 14,
                color: this.isCompactDensity() ? this.theme.palette.surface.inkTertiary : this.theme.palette.accent
              })
            }
            Text(this.title)
              .fontColor(
                this.isCompactDensity()
                  ? this.theme.palette.surface.inkTertiary
                  : (this.headerSize === 'title' ? this.theme.palette.surface.inkPrimary : this.theme.palette.surface.inkSecondary)
              )
              .fontSize(
                this.isCompactDensity()
                  ? lindoMetaFp(12, this.theme)
                  : (this.headerSize === 'title' ? lindoReadingFp(17, this.theme) : lindoMetaFp(12.5, this.theme))
              )
              .fontWeight(FontWeight.Medium)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (this.count.length > 0) {
              Text(this.count)
                .fontColor(this.theme.palette.surface.inkTertiary)
                .fontSize(lindoMetaFp(12, this.theme))
            }
          }
          .alignItems(VerticalAlign.Center)

          if (this.hasSub()) {
            Text(this.subtitle)
              .fontColor(this.theme.palette.surface.inkTertiary)
              .fontSize(lindoMetaFp(12, this.theme))
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.hasAction) {
          this.action();
        }
      }
      .width('100%')
      .alignItems(this.hasSub() ? VerticalAlign.Top : VerticalAlign.Center)
      .padding({
        left: LindoMetrics.PAGE_HORIZONTAL,
        right: LindoMetrics.PAGE_HORIZONTAL,
        top: 10,
        bottom: this.isCompactDensity() ? 4 : 10
      })

      if (this.showDivider) {
        LindoDivider({ soft: true })
      }
    }
    .width('100%')
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
