import { LengthMetricsUnit } from '@kit.ArkUI';
import { getLinDoIconSpec, IconPathSpec, IconVectorSpec } from '../core/icons/LinDoIconCatalog';

/**
 * 1:1 复刻 Android `LinDoIcons`（Canvas + Path2D 精确绘制 156 枚 Lucide/Fa 矢量图标）：
 * - 统一使用 `LengthMetricsUnit.PX` 构造 `CanvasRenderingContext2D` 与 `Path2D(d, PX)`，
 *   按 `vp2px(sizeVp) / viewBox` 在物理像素坐标系下缩放描边与填充，彻底消除默认 px/vp 混用导致的图标 1/3.25 缩微问题。
 */
@Component
export struct LinDoIcon {
  @Prop @Watch('redraw') name: string = 'Home';
  @Prop @Watch('redraw') sizeVp: number = 20;
  @Prop @Watch('redraw') color: string = '#161A22';

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings, LengthMetricsUnit.PX);
  private canvasReady: boolean = false;
  private static pathCache: Map<string, Path2D> = new Map<string, Path2D>();

  private static getOrCreatePath(d: string): Path2D {
    const cached: Path2D | undefined = LinDoIcon.pathCache.get(d);
    if (cached !== undefined) {
      return cached;
    }
    const created: Path2D = new Path2D(d, LengthMetricsUnit.PX);
    if (LinDoIcon.pathCache.size < 600) {
      LinDoIcon.pathCache.set(d, created);
    }
    return created;
  }

  private fallbackToPx(vp: number): number {
    try {
      return this.getUIContext().vp2px(vp);
    } catch (_err) {
      return vp * 3;
    }
  }

  private redraw(): void {
    if (!this.canvasReady) {
      return;
    }
    const size: number = this.sizeVp > 0 ? this.sizeVp : 20;
    const wPx: number = this.ctx.width > 0 ? this.ctx.width : this.fallbackToPx(size);
    const hPx: number = this.ctx.height > 0 ? this.ctx.height : this.fallbackToPx(size);
    this.ctx.clearRect(0, 0, wPx, hPx);

    const spec: IconVectorSpec | undefined = getLinDoIconSpec(this.name);
    if (spec === undefined || spec.viewBoxW <= 0 || spec.viewBoxH <= 0) {
      return;
    }
    const scaleX: number = wPx / spec.viewBoxW;
    const scaleY: number = hPx / spec.viewBoxH;

    for (let i = 0; i < spec.paths.length; i++) {
      const p: IconPathSpec = spec.paths[i];
      const path2d: Path2D = LinDoIcon.getOrCreatePath(p.d);
      this.ctx.save();
      this.ctx.scale(scaleX, scaleY);
      if (p.tx !== 0 || p.ty !== 0) {
        this.ctx.translate(p.tx, p.ty);
      }
      if (p.hasFill) {
        this.ctx.globalAlpha = p.fillOpacity;
        this.ctx.fillStyle = p.fillHex === 'currentColor' || p.fillHex.length === 0 ? this.color : p.fillHex;
        this.ctx.fill(path2d, p.evenOdd ? 'evenodd' : 'nonzero');
      }
      if (p.hasStroke) {
        this.ctx.globalAlpha = 1.0;
        this.ctx.strokeStyle = p.strokeHex === 'currentColor' || p.strokeHex.length === 0 ? this.color : p.strokeHex;
        this.ctx.lineWidth = p.strokeWidth > 0 ? p.strokeWidth : 1.85;
        this.ctx.lineCap = 'round';
        this.ctx.lineJoin = 'round';
        this.ctx.stroke(path2d);
      }
      this.ctx.restore();
    }
  }

  build() {
    Canvas(this.ctx)
      .width(this.sizeVp)
      .height(this.sizeVp)
      .hitTestBehavior(HitTestMode.None)
      .onReady(() => {
        this.canvasReady = true;
        this.redraw();
      })
  }
}
