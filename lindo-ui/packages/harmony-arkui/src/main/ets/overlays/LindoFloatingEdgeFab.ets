// Lindo UI HarmonyOS NEXT — L4 Overlay: LindoFloatingEdgeFab (LD-EDGE-FAB, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import {
  clampLindoFabYRatio,
  LindoFabEdge,
  resolveLindoFabEdgeSnap
} from '../foundations/LindoExtensibility';
import { LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoRadiusVp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoFloatingGlassBar } from '../layout/LindoNavigation';
import { LindoSpinner } from '../primitives/LindoFeedbackPrimitives';

export { LindoFabEdge };

@Builder
function emptyFabSlot(): void {
}

const FAB_SIZE_VP: number = 44;
const FAB_EDGE_INSET_VP: number = 12;

/**
 * LD-EDGE-FAB: Draggable edge-snapping floating action button with clamped `yRatio`,
 * stationary gesture wrapper (zero coordinate-space jitter & accidental click suppression past 8vp drag),
 * and canonical glass allowlist composition via `LindoFloatingGlassBar` (ZERO direct blur).
 */
@Component
export struct LindoFloatingEdgeFab {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop @Watch('syncPositionProps') edge: LindoFabEdge = 'right';
  @Prop @Watch('syncPositionProps') yRatio: number = 0.78;
  @Prop minYRatio: number = 0.15;
  @Prop maxYRatio: number = 0.85;
  @Prop label: string = '悬浮快捷操作';
  @Prop loading: boolean = false;
  @Prop isDraggable: boolean = true;
  @Prop iconName: string = 'Refresh';
  @Prop lightweightFlat: boolean = false;
  @Prop hasCustomContent: boolean = false;
  @Prop testId: string = '';
  @BuilderParam customContent: () => void = emptyFabSlot;
  onEdgeChange?: (edge: LindoFabEdge, yRatio: number) => void = undefined;
  onAction?: () => void = undefined;

  @State private activeEdge: LindoFabEdge = 'right';
  @State private activeYRatio: number = 0.78;
  @State private containerW: number = 0;
  @State private containerH: number = 0;
  @State private dragDx: number = 0;
  @State private dragDy: number = 0;
  @State private dragging: boolean = false;
  private suppressClickUntilMs: number = 0;

  aboutToAppear(): void {
    this.syncPositionProps();
  }

  private syncPositionProps(): void {
    this.activeEdge = this.edge;
    this.activeYRatio = clampLindoFabYRatio(this.yRatio, this.minYRatio, this.maxYRatio);
  }

  private useGlassBar(): boolean {
    return !this.lightweightFlat && !this.theme.palette.isLightweight;
  }

  private committedTopVp(): number {
    const travel: number = Math.max(0, this.containerH - FAB_SIZE_VP);
    if (travel <= 0) {
      return FAB_EDGE_INSET_VP;
    }
    return Math.round(
      clampLindoFabYRatio(this.activeYRatio, this.minYRatio, this.maxYRatio) * travel
    );
  }

  private committedCenterX(): number {
    if (this.activeEdge === 'left') {
      return FAB_EDGE_INSET_VP + FAB_SIZE_VP / 2;
    }
    return Math.max(FAB_SIZE_VP / 2, this.containerW - FAB_EDGE_INSET_VP - FAB_SIZE_VP / 2);
  }

  private finishDrag(commit: boolean): void {
    const dx: number = this.dragDx;
    const dy: number = this.dragDy;
    this.dragDx = 0;
    this.dragDy = 0;
    this.dragging = false;
    if (!commit) {
      return;
    }
    const distance: number = Math.hypot(dx, dy);
    if (distance < 8) {
      return;
    }
    this.suppressClickUntilMs = Date.now() + 140;
    const nextEdge: LindoFabEdge = resolveLindoFabEdgeSnap(
      this.committedCenterX() + dx,
      this.containerW,
      this.activeEdge
    );
    const travel: number = this.containerH - FAB_SIZE_VP;
    const nextRatio: number = travel > 0
      ? clampLindoFabYRatio((this.committedTopVp() + dy) / travel, this.minYRatio, this.maxYRatio)
      : this.activeYRatio;
    this.activeEdge = nextEdge;
    this.activeYRatio = nextRatio;
    if (this.onEdgeChange !== undefined) {
      this.onEdgeChange(nextEdge, nextRatio);
    }
  }

  @Builder
  private fabGlyph(): void {
    Row() {
      if (this.loading) {
        LindoSpinner({ sizeVp: 18, color: this.theme.palette.accent })
      } else if (this.hasCustomContent) {
        this.customContent();
      } else {
        LindoIcon({
          name: this.iconName,
          sizeVp: 19,
          color: this.theme.palette.surface.inkPrimary
        })
      }
    }
    .width(FAB_SIZE_VP)
    .height(FAB_SIZE_VP)
    .constraintSize({
      minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
      minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
    })
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Stack({ alignContent: this.activeEdge === 'left' ? Alignment.TopStart : Alignment.TopEnd }) {
      // Stationary gesture-owning anchor at committed edge + Y; inner visual translates only while dragging
      Stack({ alignContent: Alignment.Center }) {
        Row() {
          if (this.useGlassBar()) {
            LindoFloatingGlassBar({
              compactPadding: true,
              content: () => {
                this.fabGlyph();
              }
            })
          } else {
            Row() {
              this.fabGlyph();
            }
            .width(FAB_SIZE_VP)
            .height(FAB_SIZE_VP)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .borderRadius(this.theme.palette.isLightweight ? 0 : lindoRadiusVp('pill', this.theme))
            .backgroundColor(this.theme.palette.surface.elevatedSurface)
            .border({ width: 0.65, color: this.theme.palette.surface.hairline })
            .shadow(
              this.theme.palette.isLightweight
                ? { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 }
                : { radius: 10, color: this.theme.palette.semantic.scrimSheet, offsetX: 0, offsetY: 3 }
            )
          }
        }
        .scale(this.dragging ? { x: 0.95, y: 0.95 } : { x: 1.0, y: 1.0 })
        .translate(this.dragging ? { x: this.dragDx, y: this.dragDy } : { x: 0, y: 0 })
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityText(this.loading ? `${this.label}，加载中` : this.label)
        .onClick(() => {
          if (this.loading || Date.now() < this.suppressClickUntilMs) {
            return;
          }
          if (this.onAction !== undefined) {
            this.onAction();
          }
        })
      }
      .margin({
        top: this.committedTopVp(),
        left: this.activeEdge === 'left' ? FAB_EDGE_INSET_VP : 0,
        right: this.activeEdge === 'right' ? FAB_EDGE_INSET_VP : 0
      })
      .gesture(
        PanGesture({ distance: 4 })
          .onActionStart(() => {
            if (!this.isDraggable) {
              return;
            }
            this.dragging = true;
            this.dragDx = 0;
            this.dragDy = 0;
          })
          .onActionUpdate((event: GestureEvent) => {
            if (!this.isDraggable || !this.dragging) {
              return;
            }
            this.dragDx = Math.round(event.offsetX);
            this.dragDy = Math.round(event.offsetY);
          })
          .onActionEnd(() => {
            this.finishDrag(this.isDraggable && this.dragging);
          })
          .onActionCancel(() => {
            this.finishDrag(false);
          })
      )
      .id(this.testId.length > 0 ? this.testId : undefined)
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const w: number = Number(newArea.width);
      const h: number = Number(newArea.height);
      if (Number.isFinite(w) && w > 0) {
        this.containerW = w;
      }
      if (Number.isFinite(h) && h > 0) {
        this.containerH = h;
      }
    })
  }
}
