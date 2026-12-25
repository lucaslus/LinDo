// Lindo UI HarmonyOS NEXT — L5 Pattern: LindoFloorScrubberRail (LD-FLOOR-SCRUBBER, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import {
  clampLindoFloor,
  computeLindoScrubFloor
} from '../foundations/LindoExtensibility';
import { LindoDivider, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  LindoThemeState,
  lindoWithAlpha
} from '../foundations/LindoTheme';
import { LindoFloatingGlassBar } from '../layout/LindoNavigation';
import { LindoIconButton } from '../primitives/LindoButton';

export type LindoFloorScrubberVariant = 'rail' | 'pill' | 'both';

/**
 * LD-FLOOR-SCRUBBER: Unified vertical floor scrubber rail + floating `#X / Y` preview bubble +
 * `X / Y 楼` jump capsule (1:1 parity with Android Compose).
 * HARD REDLINE #6: Composes `LindoFloatingGlassBar` for glass pill mode — ZERO direct blur modifiers!
 */
@Component
export struct LindoFloorScrubberRail {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop currentFloor: number = 1;
  @Prop totalFloors: number = 1;
  @Prop variant: LindoFloorScrubberVariant = 'both';
  @Prop currentDateLabel: string = '';
  @Prop startDateLabel: string = '';
  @Prop endDateLabel: string = '';
  @Prop floorUnitLabel: string = '楼';
  @Prop showJumpEnds: boolean = true;
  @Prop lightweightFlat: boolean = false;
  @Prop testId: string = '';
  onJumpToFloor?: (floor: number) => void = undefined;
  onScrubPreview?: (floor: number) => void = undefined;
  onPillClick?: () => void = undefined;

  @State private scrubbing: boolean = false;
  @State private previewFloor: number = 1;
  @State private trackHeightVp: number = 170;
  private dragStartOffsetY: number = 0;

  private safeTotal(): number {
    return Math.max(1, Math.floor(this.totalFloors));
  }

  private safeCurrent(): number {
    return clampLindoFloor(this.currentFloor, this.safeTotal());
  }

  private displayedFloor(): number {
    return this.scrubbing ? clampLindoFloor(this.previewFloor, this.safeTotal()) : this.safeCurrent();
  }

  private thumbRatio(): number {
    const total: number = this.safeTotal();
    if (total <= 1) {
      return 0;
    }
    return Math.max(0, Math.min(1, (this.displayedFloor() - 1) / (total - 1)));
  }

  private useFlatPill(): boolean {
    return this.lightweightFlat || this.theme.palette.isLightweight;
  }

  private jumpTo(target: number): void {
    const clamped: number = clampLindoFloor(target, this.safeTotal());
    if (this.onJumpToFloor !== undefined) {
      this.onJumpToFloor(clamped);
    }
  }

  private usableTrackSpan(): number {
    return Math.max(1, this.trackHeightVp - 22);
  }

  private thumbTopVp(): number {
    return Math.round(this.thumbRatio() * Math.max(0, this.trackHeightVp - 22));
  }

  private updateScrubFromOffset(offsetY: number): void {
    const next: number = computeLindoScrubFloor(offsetY, this.usableTrackSpan(), this.safeTotal());
    if (next !== this.previewFloor) {
      this.previewFloor = next;
      if (this.onScrubPreview !== undefined) {
        this.onScrubPreview(next);
      }
    }
  }

  @Builder
  private pillInnerContent(): void {
    Row({ space: 2 }) {
      if (this.showJumpEnds && this.safeTotal() > 1) {
        LindoIconButton({
          iconName: 'ChevronUp',
          label: '跳转到首楼',
          buttonSize: 'sm',
          isEnabled: this.safeCurrent() > 1,
          onAction: () => {
            this.jumpTo(1);
          }
        })
        LindoDivider({ orientation: 'vertical', soft: true, lengthVp: 18 })
      }

      Row({ space: 4 }) {
        Text(`${this.displayedFloor()} / ${this.safeTotal()} ${this.floorUnitLabel}`)
          .fontColor(this.scrubbing ? this.theme.palette.accent : this.theme.palette.surface.inkPrimary)
          .fontSize(lindoMetaFp(12.5, this.theme))
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
      }
      .constraintSize({
        minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
        minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
      })
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .padding({ left: 10, right: 10 })
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityText(`当前第 ${this.displayedFloor()} ${this.floorUnitLabel}，共 ${this.safeTotal()} ${this.floorUnitLabel}`)
      .onClick(() => {
        if (this.onPillClick !== undefined) {
          this.onPillClick();
        }
      })

      if (this.showJumpEnds && this.safeTotal() > 1) {
        LindoDivider({ orientation: 'vertical', soft: true, lengthVp: 18 })
        LindoIconButton({
          iconName: 'ChevronDown',
          label: '跳转到末楼',
          buttonSize: 'sm',
          isEnabled: this.safeCurrent() < this.safeTotal(),
          onAction: () => {
            this.jumpTo(this.safeTotal());
          }
        })
      }
    }
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private scrubRailView(): void {
    Row({ space: 8 }) {
      if (this.scrubbing) {
        Column({ space: 2 }) {
          Text(`#${this.displayedFloor()} / ${this.safeTotal()}`)
            .fontColor(this.theme.palette.surface.inkPrimary)
            .fontSize(lindoMetaFp(12.5, this.theme))
            .fontWeight(FontWeight.Medium)
            .maxLines(1)
          if (this.currentDateLabel.length > 0) {
            Text(this.currentDateLabel)
              .fontColor(this.theme.palette.surface.inkTertiary)
              .fontSize(lindoMetaFp(11.5, this.theme))
              .maxLines(1)
          }
        }
        .alignItems(HorizontalAlign.End)
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .borderRadius(this.theme.palette.isLightweight ? 0 : lindoRadiusVp('pill', this.theme))
        .backgroundColor(this.theme.palette.surface.elevatedSurface)
        .border({ width: 0.8, color: this.theme.palette.accent })
      }

      Column({ space: 4 }) {
        if (this.startDateLabel.length > 0) {
          Text(this.startDateLabel)
            .fontColor(this.theme.palette.surface.inkTertiary)
            .fontSize(lindoMetaFp(11.5, this.theme))
            .maxLines(1)
        }

        // Interactive vertical track (170vp × 4vp, filled accent @ 85% progress segment, slim 9×22vp thumb)
        Stack({ alignContent: Alignment.Top }) {
          Row()
            .width(4)
            .height('100%')
            .borderRadius(lindoRadiusVp('pill', this.theme))
            .backgroundColor(this.theme.palette.surface.tonalPill)

          Row()
            .width(4)
            .height(Math.max(4, this.thumbTopVp() + 11))
            .borderRadius(lindoRadiusVp('pill', this.theme))
            .backgroundColor(lindoWithAlpha(this.theme.palette.accent, 0.85))

          Row()
            .width(9)
            .height(22)
            .borderRadius(lindoRadiusVp('pill', this.theme))
            .backgroundColor(this.scrubbing ? this.theme.palette.accent : this.theme.palette.surface.inkSecondary)
            .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.cardSurface })
            .translate({
              x: 0,
              y: this.thumbTopVp()
            })
        }
        .width(LindoMetrics.MOBILE_MIN_HIT_TARGET)
        .height(170)
        .onSizeChange((_oldS: SizeOptions, newS: SizeOptions) => {
          const h: number = Number(newS.height);
          if (Number.isFinite(h) && h > 0) {
            this.trackHeightVp = h;
          }
        })
        .accessibilityText(`楼层滑动轨道，当前第 ${this.displayedFloor()} ${this.floorUnitLabel}，共 ${this.safeTotal()} ${this.floorUnitLabel}`)
        .gesture(
          PanGesture({ direction: PanDirection.Vertical, distance: 2 })
            .onActionStart(() => {
              this.scrubbing = true;
              this.previewFloor = this.safeCurrent();
              this.dragStartOffsetY = this.thumbRatio() * this.usableTrackSpan();
            })
            .onActionUpdate((event: GestureEvent) => {
              if (this.scrubbing) {
                this.updateScrubFromOffset(this.dragStartOffsetY + event.offsetY);
              }
            })
            .onActionEnd(() => {
              if (this.scrubbing) {
                const target: number = this.previewFloor;
                this.scrubbing = false;
                this.jumpTo(target);
              }
            })
            .onActionCancel(() => {
              this.scrubbing = false;
            })
        )

        if (this.endDateLabel.length > 0) {
          Text(this.endDateLabel)
            .fontColor(this.theme.palette.surface.inkTertiary)
            .fontSize(lindoMetaFp(11.5, this.theme))
            .maxLines(1)
        }
      }
      .alignItems(HorizontalAlign.Center)
    }
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private paddedPillContent(): void {
    Row() {
      this.pillInnerContent();
    }
    .padding({ left: 2, right: 2 })
  }

  build() {
    Column({ space: 10 }) {
      if (this.variant === 'rail' || this.variant === 'both') {
        this.scrubRailView();
      }
      if (this.variant === 'pill' || this.variant === 'both') {
        if (this.useFlatPill()) {
          Row() {
            this.pillInnerContent();
          }
          .padding({ left: 4, right: 4 })
          .borderRadius(lindoRadiusVp('sm', this.theme))
          .backgroundColor(this.theme.palette.surface.elevatedSurface)
          .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
        } else {
          LindoFloatingGlassBar({
            compactPadding: true,
            content: () => {
              this.paddedPillContent();
            }
          })
        }
      }
    }
    .alignItems(HorizontalAlign.End)
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
