// Lindo UI HarmonyOS NEXT — L3 Layout: LindoQuickEntryTile (LD-QUICK-TILE, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { formatLindoBadgeCount } from '../foundations/LindoExtensibility';
import { LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState,
  lindoWithAlpha
} from '../foundations/LindoTheme';
import { LindoBadge } from '../primitives/LindoBadge';

/**
 * LD-QUICK-TILE: Compact grid/Bento entry tile (`minHeight >= 64vp`, `minWidth >= 44vp`)
 * with leading icon, optional badge/count (99+ cap), lock/chevron corner indicator,
 * single-line truncation & merged accessibility label.
 */
@Component
export struct LindoQuickEntryTile {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop icon: string = '';
  @Prop badgeText: string = '';
  @Prop badgeCount: number = 0;
  @Prop locked: boolean = false;
  @Prop accented: boolean = false;
  @Prop showChevron: boolean = true;
  @Prop isEnabled: boolean = true;
  @Prop testId: string = '';
  onAction?: () => void = undefined;

  private shouldShowChevron(): boolean {
    return this.showChevron && !this.locked && this.onAction !== undefined;
  }

  private mergedA11yText(): string {
    const parts: string[] = [];
    if (this.title.length > 0) {
      parts.push(this.title);
    }
    if (this.subtitle.length > 0) {
      parts.push(this.subtitle);
    }
    if (this.badgeText.length > 0) {
      parts.push(this.badgeText);
    }
    if (this.badgeCount > 0) {
      parts.push(`${formatLindoBadgeCount(this.badgeCount)} 项`);
    }
    if (this.locked) {
      parts.push('需权限或登录');
    }
    return parts.join('，');
  }

  build() {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        if (this.icon.length > 0) {
          LindoIcon({
            name: this.icon,
            sizeVp: 18,
            color: this.accented ? this.theme.palette.accent : this.theme.palette.surface.inkSecondary
          })
        }

        Row().layoutWeight(1)

        if (this.badgeText.length > 0) {
          LindoBadge({ kind: 'semantic', tone: this.accented ? 'accent' : 'neutral', text: this.badgeText })
        }
        if (this.badgeCount > 0) {
          LindoBadge({ kind: 'count', count: this.badgeCount })
        }
        if (this.locked) {
          LindoIcon({ name: 'Lock', sizeVp: 13, color: this.theme.palette.surface.inkTertiary })
        } else if (this.shouldShowChevron()) {
          LindoIcon({ name: 'ChevronRight', sizeVp: 13, color: this.theme.palette.surface.inkTertiary })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Column({ space: this.subtitle.length > 0 ? 2 : 0 }) {
        Text(this.title)
          .fontColor(this.accented ? this.theme.palette.activeChipFg : this.theme.palette.surface.inkPrimary)
          .fontSize(lindoReadingFp(14, this.theme))
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        if (this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontColor(this.theme.palette.surface.inkTertiary)
            .fontSize(lindoMetaFp(12, this.theme))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .constraintSize({
      minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
      minHeight: this.subtitle.length > 0 ? 64 : 48
    })
    .justifyContent(FlexAlign.SpaceBetween)
    .alignItems(HorizontalAlign.Start)
    .padding({
      left: 12,
      right: 12,
      top: this.subtitle.length > 0 ? 10 : 8,
      bottom: this.subtitle.length > 0 ? 10 : 8
    })
    .borderRadius(lindoRadiusVp('sm', this.theme))
    .backgroundColor(
      this.accented
        ? this.theme.palette.activeChipBg
        : this.theme.palette.surface.subtleSurface
    )
    .border({
      width: LindoMetrics.HAIRLINE,
      color: this.accented
        ? lindoWithAlpha(this.theme.palette.accent, 0.45)
        : this.theme.palette.surface.hairline
    })
    .opacity(this.isEnabled ? 1.0 : 0.45)
    .enabled(this.isEnabled)
    .accessibilityRole(this.onAction !== undefined ? AccessibilityRoleType.BUTTON : AccessibilityRoleType.TEXT)
    .accessibilityText(this.mergedA11yText())
    .onClick(() => {
      if (this.isEnabled && this.onAction !== undefined) {
        this.onAction();
      }
    })
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
