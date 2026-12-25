// Lindo UI HarmonyOS NEXT — L1 Community & Behavioral Primitives (1:1 parity with Android Compose)
import { pasteboard } from '@kit.BasicServicesKit';
import {
  LINDO_DEFAULT_TAG_ICON_NAME,
  LINDO_GOLD_GLOW_COLOR,
  LINDO_HOLOGRAPHIC_GRADIENT_DARK,
  LINDO_HOLOGRAPHIC_GRADIENT_LIGHT
} from '../tokens/LindoCommunityTokens';
import { LindoMetrics } from '../tokens/LindoTokens';
import {
  isLindoHolographicTitle,
  LindoBadgeTier,
  LindoCategoryVisual,
  LindoSharedMotionTicker,
  LindoTagVisual,
  resolveLindoBadgeTierColor,
  resolveLindoBadgeTierLabel,
  resolveLindoCategoryVisual,
  resolveLindoRefreshShouldAnimate,
  resolveLindoTagVisual
} from '../foundations/LindoExtensibility';
import { LindoDivider, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState,
  lindoWithAlpha
} from '../foundations/LindoTheme';
import { LindoButton, LindoButtonSize, LindoIconButton } from './LindoButton';

/**
 * LD-CATEGORY-BADGE: Official LINUX DO 22-category badge with automatic `FaLock` for restricted categories.
 */
@Component
export struct LindoCategoryBadge {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop name: string = '';
  @Prop iconKey: string = '';
  @Prop colorOverride: string = '';
  @Prop restrictedOverride: boolean = false;
  @Prop compact: boolean = false;
  onAction?: () => void = undefined;

  private visual(): LindoCategoryVisual {
    return resolveLindoCategoryVisual(this.name, this.colorOverride, this.iconKey, this.restrictedOverride);
  }

  @Builder
  private badgeBody(): void {
    LindoIcon({
      name: this.visual().iconName,
      sizeVp: this.compact ? 11.5 : 13,
      color: this.visual().color
    })
    if (this.visual().restricted) {
      LindoIcon({
        name: 'FaLock',
        sizeVp: this.compact ? 10 : 11,
        color: this.theme.palette.surface.inkTertiary
      })
    }
    Text(this.visual().displayLabel)
      .fontColor(this.theme.palette.surface.inkSecondary)
      .fontSize(lindoMetaFp(this.compact ? 11.5 : 12.5, this.theme))
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
  }

  build() {
    if (this.name.trim().length > 0) {
      if (this.onAction !== undefined) {
        Row({ space: 4 }) {
          this.badgeBody();
        }
        .alignItems(VerticalAlign.Center)
        .borderRadius(lindoRadiusVp('xs', this.theme))
        .responseRegion({ x: 0, y: -12, width: '100%', height: LindoMetrics.MOBILE_MIN_HIT_TARGET })
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityText(this.visual().displayLabel)
        .onClick(() => {
          if (this.onAction !== undefined) {
            this.onAction();
          }
        })
      } else {
        Row({ space: 4 }) {
          this.badgeBody();
        }
        .alignItems(VerticalAlign.Center)
        .borderRadius(lindoRadiusVp('xs', this.theme))
      }
    }
  }
}

/**
 * LD-TAG-CHIP: Official LINUX DO icon topic tag chip with 18 icon groups + `FaTag` fallback.
 */
@Component
export struct LindoTagChip {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop tag: string = '';
  @Prop compact: boolean = false;
  @Prop selected: boolean = false;
  @Prop showIcon: boolean = true;
  @Prop iconNameOverride: string = '';
  @Prop iconColorOverride: string = '';
  @Prop maxWidthVp: number = 128;
  onAction?: () => void = undefined;
  onRemove?: () => void = undefined;

  private cleanTag(): string {
    let clean: string = this.tag.trim();
    while (clean.startsWith('#')) {
      clean = clean.slice(1).trim();
    }
    return clean;
  }

  private resolveIconName(): string {
    if (this.iconNameOverride.length > 0) {
      return this.iconNameOverride;
    }
    const vis: LindoTagVisual | undefined = resolveLindoTagVisual(this.cleanTag());
    return vis !== undefined ? vis.iconName : LINDO_DEFAULT_TAG_ICON_NAME;
  }

  private resolveIconColor(): string {
    if (this.selected) {
      return this.theme.palette.activeChipFg;
    }
    if (this.iconColorOverride.length > 0) {
      return this.iconColorOverride;
    }
    const vis: LindoTagVisual | undefined = resolveLindoTagVisual(this.cleanTag());
    return vis !== undefined ? vis.color : this.theme.palette.surface.inkTertiary;
  }

  @Builder
  private tagLabelBody(): void {
    if (this.showIcon) {
      LindoIcon({
        name: this.resolveIconName(),
        sizeVp: this.compact ? 10 : 11,
        color: this.resolveIconColor()
      })
    }
    Text(this.cleanTag())
      .fontColor(this.selected ? this.theme.palette.activeChipFg : this.theme.palette.surface.inkSecondary)
      .fontSize(lindoMetaFp(this.compact ? 11.5 : 12, this.theme))
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .constraintSize({ maxWidth: this.maxWidthVp })
  }

  build() {
    if (this.cleanTag().length > 0) {
      if (this.onRemove !== undefined) {
        // Sibling targets + >= 44vp responseRegion: zero nested BUTTON, zero stretched pill
        Row({ space: 4 }) {
          if (this.onAction !== undefined) {
            Row({ space: 4 }) {
              this.tagLabelBody();
            }
            .alignItems(VerticalAlign.Center)
            .responseRegion({ x: 0, y: -11, width: '100%', height: LindoMetrics.MOBILE_MIN_HIT_TARGET })
            .accessibilityRole(AccessibilityRoleType.BUTTON)
            .accessibilityText(this.cleanTag())
            .onClick(() => {
              if (this.onAction !== undefined) {
                this.onAction();
              }
            })
          } else {
            Row({ space: 4 }) {
              this.tagLabelBody();
            }
            .alignItems(VerticalAlign.Center)
          }

          Row() {
            LindoIcon({
              name: 'Close',
              sizeVp: 10,
              color: this.selected ? this.theme.palette.activeChipFg : this.theme.palette.surface.inkSecondary
            })
          }
          .constraintSize({ minWidth: 32, minHeight: 24 })
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .borderRadius(lindoRadiusVp('xs', this.theme))
          .responseRegion({ x: 0, y: -10, width: 36, height: LindoMetrics.MOBILE_MIN_HIT_TARGET })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText(`移除标签 ${this.cleanTag()}`)
          .onClick(() => {
            if (this.onRemove !== undefined) {
              this.onRemove();
            }
          })
        }
        .constraintSize({ minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET, minHeight: this.compact ? 22 : 24 })
        .alignItems(VerticalAlign.Center)
        .padding({ left: this.compact ? 6 : 7, right: 3, top: 2, bottom: 2 })
        .borderRadius(lindoRadiusVp('xs', this.theme))
        .backgroundColor(this.selected ? this.theme.palette.activeChipBg : this.theme.palette.surface.tonalPill)
        .border(
          this.selected
            ? { width: LindoMetrics.HAIRLINE, color: lindoWithAlpha(this.theme.palette.accent, 0.34) }
            : { width: 0 }
        )
      } else if (this.onAction !== undefined) {
        Row({ space: 4 }) {
          this.tagLabelBody();
        }
        .constraintSize({ minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET, minHeight: this.compact ? 22 : 24 })
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .padding({ left: this.compact ? 6 : 7, right: this.compact ? 6 : 7, top: 2, bottom: 2 })
        .borderRadius(lindoRadiusVp('xs', this.theme))
        .backgroundColor(this.selected ? this.theme.palette.activeChipBg : this.theme.palette.surface.tonalPill)
        .border(
          this.selected
            ? { width: LindoMetrics.HAIRLINE, color: lindoWithAlpha(this.theme.palette.accent, 0.34) }
            : { width: 0 }
        )
        .responseRegion({ x: 0, y: -10, width: '100%', height: LindoMetrics.MOBILE_MIN_HIT_TARGET })
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityText(this.cleanTag())
        .onClick(() => {
          if (this.onAction !== undefined) {
            this.onAction();
          }
        })
      } else {
        Row({ space: 4 }) {
          this.tagLabelBody();
        }
        .constraintSize({ minHeight: this.compact ? 20 : 22 })
        .alignItems(VerticalAlign.Center)
        .padding({ left: this.compact ? 6 : 7, right: this.compact ? 6 : 7, top: 2, bottom: 2 })
        .borderRadius(lindoRadiusVp('xs', this.theme))
        .backgroundColor(this.selected ? this.theme.palette.activeChipBg : this.theme.palette.surface.tonalPill)
        .border(
          this.selected
            ? { width: LindoMetrics.HAIRLINE, color: lindoWithAlpha(this.theme.palette.accent, 0.34) }
            : { width: 0 }
        )
      }
    }
  }
}

/**
 * LD-USER-TITLE: Community user title tag with holographic/merchant styling; auto-neutral in lightweight mode.
 */
@Component
export struct LindoUserTitleTag {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop title: string = '';
  @Prop merchantGroupTitle: boolean = false;
  @Prop forceHolographic: boolean = false;
  @Prop disableHolographic: boolean = false;

  private isHolo(): boolean {
    if (this.theme.palette.isLightweight || this.disableHolographic) {
      return false;
    }
    return this.forceHolographic || isLindoHolographicTitle(this.title);
  }

  private resolveColor(): string {
    const p = this.theme.palette;
    if (this.isHolo()) {
      return p.isDark ? LINDO_HOLOGRAPHIC_GRADIENT_DARK[1] : LINDO_HOLOGRAPHIC_GRADIENT_LIGHT[1];
    }
    if (!p.isLightweight && this.merchantGroupTitle) {
      return LINDO_GOLD_GLOW_COLOR;
    }
    return p.isLightweight ? p.surface.inkTertiary : p.surface.inkSecondary;
  }

  build() {
    if (this.title.trim().length > 0) {
      Text(this.title.trim())
        .fontColor(this.resolveColor())
        .fontSize(lindoMetaFp(12, this.theme))
        .fontWeight(this.isHolo() ? FontWeight.Medium : FontWeight.Normal)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ maxWidth: 160 })
    }
  }
}

export type LindoGrantedBadgeVariant = 'icon' | 'chip';

/**
 * LD-GRANTED-BADGE: Community granted badge (inline icon or bordered chip with gold/silver/bronze + `×N`).
 */
@Component
export struct LindoGrantedBadge {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop name: string = '';
  @Prop tier: LindoBadgeTier = 'bronze';
  @Prop variant: LindoGrantedBadgeVariant = 'chip';
  @Prop iconName: string = 'AwardBadge';
  @Prop count: number = 1;
  @Prop compact: boolean = true;
  onAction?: () => void = undefined;

  @Builder
  private grantedChipBody(): void {
    LindoIcon({
      name: this.iconName,
      sizeVp: this.compact ? 13 : 15,
      color: resolveLindoBadgeTierColor(this.tier)
    })
    Text(this.name)
      .fontColor(this.theme.palette.surface.inkPrimary)
      .fontSize(lindoMetaFp(this.compact ? 11.5 : 12, this.theme))
      .fontWeight(FontWeight.Medium)
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
    if (this.count > 1) {
      Text(`×${this.count}`)
        .fontColor(resolveLindoBadgeTierColor(this.tier))
        .fontSize(lindoMetaFp(11.5, this.theme))
        .fontWeight(FontWeight.Bold)
        .maxLines(1)
    }
  }

  build() {
    if (this.variant === 'icon') {
      if (this.onAction !== undefined) {
        Row() {
          LindoIcon({
            name: this.iconName,
            sizeVp: 15,
            color: resolveLindoBadgeTierColor(this.tier)
          })
        }
        .constraintSize({
          minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
          minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
        })
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityText(`${this.name}（${resolveLindoBadgeTierLabel(this.tier)}）`)
        .onClick(() => {
          if (this.onAction !== undefined) {
            this.onAction();
          }
        })
      } else {
        Row() {
          LindoIcon({
            name: this.iconName,
            sizeVp: 15,
            color: resolveLindoBadgeTierColor(this.tier)
          })
        }
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .accessibilityText(`${this.name}（${resolveLindoBadgeTierLabel(this.tier)}）`)
      }
    } else if (this.onAction !== undefined) {
      Row({ space: 4 }) {
        this.grantedChipBody();
      }
      .alignItems(VerticalAlign.Center)
      .padding({
        left: this.compact ? 7 : 9,
        right: this.compact ? 7 : 9,
        top: this.compact ? 3.5 : 4.5,
        bottom: this.compact ? 3.5 : 4.5
      })
      .borderRadius(lindoRadiusVp('xs', this.theme))
      .backgroundColor(this.theme.palette.surface.cardSurface)
      .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
      .responseRegion({ x: 0, y: -10, width: '100%', height: LindoMetrics.MOBILE_MIN_HIT_TARGET })
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityText(`${this.name}（${resolveLindoBadgeTierLabel(this.tier)}）`)
      .onClick(() => {
        if (this.onAction !== undefined) {
          this.onAction();
        }
      })
    } else {
      Row({ space: 4 }) {
        this.grantedChipBody();
      }
      .alignItems(VerticalAlign.Center)
      .padding({
        left: this.compact ? 7 : 9,
        right: this.compact ? 7 : 9,
        top: this.compact ? 3.5 : 4.5,
        bottom: this.compact ? 3.5 : 4.5
      })
      .borderRadius(lindoRadiusVp('xs', this.theme))
      .backgroundColor(this.theme.palette.surface.cardSurface)
      .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
    }
  }
}

/**
 * LD-REFRESH-BTN: Smooth spinning refresh button with transient success `Check` receipt (1:1 parity with Android Compose).
 * Blocker #5 (LD-211): Functional refresh spin keeps rotating under OS `reduceMotion` by default (`keepSpinOnReduceMotion = true`),
 * while explicit `animated = false` or `keepSpinOnReduceMotion = false` stays static; `resetKey` clears transient `Check` state.
 */
@Component
export struct LindoRefreshButton {
  @Consume('lindoTheme') @Watch('syncSpinSubscription') theme: LindoThemeState;
  @Prop @Watch('onRefreshingChanged') refreshing: boolean = false;
  @Prop failed: boolean = false;
  @Prop showSuccessCheck: boolean = true;
  @Prop doneDurationMs: number = 1150;
  @Prop label: string = '刷新';
  @Prop isEnabled: boolean = true;
  @Prop @Watch('syncSpinSubscription') animated: boolean = true;
  @Prop @Watch('syncSpinSubscription') keepSpinOnReduceMotion: boolean = true;
  @Prop @Watch('onResetKeyChanged') resetKey: number = 0;
  @Prop buttonSize: LindoButtonSize = 'md';
  @Prop iconName: string = 'Refresh';
  @Prop testId: string = '';
  onRefresh?: () => void = undefined;

  @State private spinAngle: number = 0;
  @State private showDone: boolean = false;
  private wasSpinning: boolean = false;
  private spinSubscribed: boolean = false;
  private doneTimerId: number = -1;
  private spinTick: () => void = () => {
    this.spinAngle += 360;
  };

  private effectiveAnimated(): boolean {
    return resolveLindoRefreshShouldAnimate(
      this.animated,
      this.theme.defaults.loadingAnimated,
      this.keepSpinOnReduceMotion,
      this.theme.reduceMotion
    );
  }

  private resolvedIconSizeVp(): number {
    return this.buttonSize === 'sm' ? 15 : 16;
  }

  private onResetKeyChanged(): void {
    if (this.doneTimerId >= 0) {
      clearTimeout(this.doneTimerId);
      this.doneTimerId = -1;
    }
    this.showDone = false;
  }

  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    if (this.refreshing) {
      this.startSpin();
    }
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.clearTimers();
  }

  private unsubscribeSpin(): void {
    if (this.spinSubscribed) {
      LindoSharedMotionTicker.unsubscribeSpin(this.spinTick);
      this.spinSubscribed = false;
    }
  }

  private clearTimers(): void {
    this.unsubscribeSpin();
    if (this.doneTimerId >= 0) {
      clearTimeout(this.doneTimerId);
      this.doneTimerId = -1;
    }
  }

  private syncSpinSubscription(): void {
    if (this.refreshing && this.effectiveAnimated()) {
      if (!this.spinSubscribed) {
        this.spinAngle += 360;
        LindoSharedMotionTicker.subscribeSpin(this.spinTick);
        this.spinSubscribed = true;
      }
    } else {
      this.unsubscribeSpin();
      this.spinAngle = 0;
    }
  }

  private startSpin(): void {
    this.wasSpinning = true;
    this.showDone = false;
    if (this.doneTimerId >= 0) {
      clearTimeout(this.doneTimerId);
      this.doneTimerId = -1;
    }
    this.syncSpinSubscription();
  }

  private onRefreshingChanged(): void {
    if (this.refreshing) {
      this.startSpin();
      return;
    }
    this.unsubscribeSpin();
    this.spinAngle = 0;
    if (this.wasSpinning) {
      this.wasSpinning = false;
      if (!this.failed && this.showSuccessCheck) {
        if (this.doneTimerId >= 0) {
          clearTimeout(this.doneTimerId);
          this.doneTimerId = -1;
        }
        this.showDone = true;
        this.doneTimerId = setTimeout(() => {
          this.doneTimerId = -1;
          if (!this.disposed) {
            this.showDone = false;
          }
        }, this.doneDurationMs);
      }
    }
  }

  build() {
    Row() {
      if (this.showDone) {
        LindoIcon({ name: 'Check', sizeVp: this.resolvedIconSizeVp(), color: this.theme.palette.semantic.success })
      } else {
        Row() {
          LindoIcon({
            name: this.iconName.length > 0 ? this.iconName : 'Refresh',
            sizeVp: this.resolvedIconSizeVp(),
            color: this.theme.palette.surface.inkSecondary
          })
        }
        .rotate({ angle: this.effectiveAnimated() ? this.spinAngle : 0 })
        .animation(
          !this.effectiveAnimated()
            ? undefined
            : { duration: LindoMetrics.MOTION_REFRESH_SPIN_MS, curve: Curve.Linear }
        )
      }
    }
    .constraintSize({
      minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
      minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
    })
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .borderRadius(lindoRadiusVp('xs', this.theme))
    .opacity(this.isEnabled ? 1.0 : 0.45)
    .enabled(this.isEnabled && !this.refreshing)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(this.showDone ? '已刷新' : (this.refreshing ? '正在刷新' : this.label))
    .id(this.testId.length > 0 ? this.testId : undefined)
    .onClick(() => {
      if (this.isEnabled && !this.refreshing && this.onRefresh !== undefined) {
        this.onRefresh();
      }
    })
  }
}

export type LindoCopyActionVariant = 'icon' | 'button';

/**
 * LD-COPY-ACTION: Behavioral copy trigger writing to HarmonyOS system pasteboard and morphing to `Check` for 1.6s.
 * Supports optional dual-format copy (`secondaryText` / `secondaryLabel`) via a lightweight anchored format menu.
 */
@Component
export struct LindoCopyAction {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop text: string = '';
  @Prop label: string = '复制';
  @Prop copiedLabel: string = '已复制';
  @Prop secondaryText: string = '';
  @Prop secondaryLabel: string = '复制备用格式';
  @Prop variant: LindoCopyActionVariant = 'icon';
  @Prop iconName: string = 'Copy';
  @Prop doneDurationMs: number = 1600;
  @Prop testId: string = '';
  onCopied?: (copiedText: string) => void = undefined;

  @State private copied: boolean = false;
  @State private menuOpen: boolean = false;
  private timerId: number = -1;
  private disposed: boolean = false;

  aboutToDisappear(): void {
    this.disposed = true;
    if (this.timerId >= 0) {
      clearTimeout(this.timerId);
      this.timerId = -1;
    }
  }

  private async triggerCopyText(payload: string): Promise<void> {
    let writeSucceeded: boolean = false;
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, payload);
      const sysBoard: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();
      await sysBoard.setData(data);
      writeSucceeded = true;
    } catch (_err) {
      writeSucceeded = false;
    }
    if (this.disposed || !writeSucceeded) {
      return;
    }
    this.copied = true;
    if (this.timerId >= 0) {
      clearTimeout(this.timerId);
    }
    this.timerId = setTimeout(() => {
      if (!this.disposed) {
        this.copied = false;
      }
      this.timerId = -1;
    }, this.doneDurationMs);
    if (this.onCopied !== undefined) {
      this.onCopied(payload);
    }
  }

  @Builder
  private copyFormatMenuBuilder(): void {
    Column() {
      Row({ space: 8 }) {
        LindoIcon({ name: 'Copy', sizeVp: 15, color: this.theme.palette.surface.inkPrimary })
        Text(this.label)
          .fontColor(this.theme.palette.surface.inkPrimary)
          .fontSize(lindoReadingFp(14, this.theme))
          .maxLines(1)
      }
      .width('100%')
      .constraintSize({ minWidth: 168, minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
      .alignItems(VerticalAlign.Center)
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
      .accessibilityRole(AccessibilityRoleType.MENU_ITEM)
      .accessibilityText(this.label)
      .onClick(() => {
        this.menuOpen = false;
        this.triggerCopyText(this.text);
      })

      LindoDivider({ soft: true })

      Row({ space: 8 }) {
        LindoIcon({ name: 'FileText', sizeVp: 15, color: this.theme.palette.surface.inkPrimary })
        Text(this.secondaryLabel)
          .fontColor(this.theme.palette.surface.inkPrimary)
          .fontSize(lindoReadingFp(14, this.theme))
          .maxLines(1)
      }
      .width('100%')
      .constraintSize({ minWidth: 168, minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
      .alignItems(VerticalAlign.Center)
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
      .accessibilityRole(AccessibilityRoleType.MENU_ITEM)
      .accessibilityText(this.secondaryLabel)
      .onClick(() => {
        this.menuOpen = false;
        this.triggerCopyText(this.secondaryText);
      })
    }
    .constraintSize({ minWidth: 176, maxWidth: 260 })
    .padding({ top: 4, bottom: 4 })
    .borderRadius(lindoRadiusVp('sm', this.theme))
    .backgroundColor(this.theme.palette.surface.elevatedSurface)
    .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
  }

  build() {
    Row({ space: 0 }) {
      if (this.variant === 'button') {
        LindoButton({
          text: this.copied ? this.copiedLabel : this.label,
          variant: 'ghost',
          buttonSize: 'sm',
          leadingIcon: this.copied ? 'Check' : this.iconName,
          onAction: () => {
            this.triggerCopyText(this.text);
          }
        })
      } else {
        LindoIconButton({
          iconName: this.copied ? 'Check' : this.iconName,
          label: this.copied ? this.copiedLabel : this.label,
          tone: this.copied ? 'accent' : 'default',
          buttonSize: 'sm',
          onAction: () => {
            this.triggerCopyText(this.text);
          }
        })
      }

      if (this.secondaryText.length > 0) {
        Row() {
          LindoIconButton({
            iconName: 'ChevronDown',
            label: '更多复制格式',
            buttonSize: 'sm',
            onAction: () => {
              this.menuOpen = !this.menuOpen;
            }
          })
        }
        .bindPopup(this.menuOpen, {
          builder: this.copyFormatMenuBuilder,
          placement: Placement.BottomRight,
          enableArrow: false,
          autoCancel: true,
          popupColor: this.theme.palette.surface.elevatedSurface,
          radius: lindoRadiusVp('sm', this.theme),
          onStateChange: (e) => {
            if (!e.isVisible && this.menuOpen) {
              this.menuOpen = false;
            }
          }
        })
      }
    }
    .alignItems(VerticalAlign.Center)
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
