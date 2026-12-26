import { LengthMetricsUnit } from '@kit.ArkUI';
import { LinDoCopy } from '../core/copy/LinDoCopy';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette } from '../core/theme/LinDoPalette';
import { AppIconArtworkKey, LinDoIconArtworkView } from './LinDoAppIcon';

/**
 * 阅读区未选帖空态背景与统一 App Logo 组合（1:1 对齐 Android `ReaderEmptyState.kt`）：
 * - 限宽 560×400vp Canvas：径向 brandGold 柔光 (0.07 -> 0) + 圆形衰减 18vp 点阵；
 * - 居中两张倾斜 (-17° / +13°) 纸页（fill=lerp(canvas, brandGold, 0.08)，3 条淡入行线，brandGold V-notch 书签）；
 * - 92×92vp 统一 App Logo（`LinDoIconArtworkView`）+ `"选一篇帖子，开始阅读"`。
 */
@Component
export struct ReaderEmptyState {
  @Prop @Watch('onPaletteChange') palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop appIconArtwork: AppIconArtworkKey = 'lin_auto';

  private bgSettings: RenderingContextSettings = new RenderingContextSettings(true);
  private bgCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.bgSettings, LengthMetricsUnit.PX);
  private bgW: number = 0;
  private bgH: number = 0;
  private bgReady: boolean = false;

  private paperSettings: RenderingContextSettings = new RenderingContextSettings(true);
  private paperCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.paperSettings, LengthMetricsUnit.PX);
  private paperReady: boolean = false;

  private onPaletteChange(): void {
    if (this.bgReady) {
      this.drawBackdrop();
    }
    if (this.paperReady) {
      this.drawTiltedPapers();
    }
  }

  private parseRgb(hex: string): number[] {
    const clean: string = hex.replace('#', '');
    const hex6: string = clean.length === 8 ? clean.slice(2) : clean;
    if (hex6.length !== 6) {
      return [150, 156, 168];
    }
    const r: number = parseInt(hex6.slice(0, 2), 16);
    const g: number = parseInt(hex6.slice(2, 4), 16);
    const b: number = parseInt(hex6.slice(4, 6), 16);
    return [Number.isFinite(r) ? r : 150, Number.isFinite(g) ? g : 156, Number.isFinite(b) ? b : 168];
  }

  private lerpRgbCss(hexA: string, hexB: string, t: number): string {
    const a: number[] = this.parseRgb(hexA);
    const b: number[] = this.parseRgb(hexB);
    const r: number = Math.round(a[0] + (b[0] - a[0]) * t);
    const g: number = Math.round(a[1] + (b[1] - a[1]) * t);
    const bl: number = Math.round(a[2] + (b[2] - a[2]) * t);
    return `rgb(${r}, ${g}, ${bl})`;
  }

  private toPx(vp: number): number {
    try {
      return this.getUIContext().vp2px(vp);
    } catch (_err) {
      return vp * 3;
    }
  }

  private drawBackdrop(): void {
    const w: number = this.bgW;
    const h: number = this.bgH;
    if (w <= 0 || h <= 0) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.bgCtx;
    ctx.clearRect(0, 0, w, h);

    const radius: number = Math.min(w, h) * 0.5;
    if (radius <= 0) {
      return;
    }
    const cx: number = w / 2;
    const cy: number = h / 2;
    const goldRgb: number[] = this.parseRgb(this.palette.brandGold);
    const grad = ctx.createRadialGradient(cx, cy, 0, cx, cy, radius);
    grad.addColorStop(0, `rgba(${goldRgb[0]}, ${goldRgb[1]}, ${goldRgb[2]}, 0.07)`);
    grad.addColorStop(1, `rgba(${goldRgb[0]}, ${goldRgb[1]}, ${goldRgb[2]}, 0.0)`);
    ctx.fillStyle = grad;
    ctx.beginPath();
    ctx.arc(cx, cy, radius, 0, Math.PI * 2);
    ctx.fill();

    const step: number = this.toPx(18);
    const dotR: number = Math.max(1, this.toPx(1.0));
    const secRgb: number[] = this.parseRgb(this.palette.inkSecondary);
    const n: number = Math.floor(radius / Math.max(1, step));
    for (let x = -n; x <= n; x++) {
      for (let y = -n; y <= n; y++) {
        const dx: number = x * step;
        const dy: number = y * step;
        const dist: number = Math.sqrt(dx * dx + dy * dy);
        const strength: number = 1.0 - dist / radius;
        if (strength > 0) {
          const alpha: number = 0.20 * strength;
          ctx.fillStyle = `rgba(${secRgb[0]}, ${secRgb[1]}, ${secRgb[2]}, ${alpha.toFixed(3)})`;
          ctx.beginPath();
          ctx.arc(cx + dx, cy + dy, dotR, 0, Math.PI * 2);
          ctx.fill();
        }
      }
    }
  }

  private fillRoundRect(ctx: CanvasRenderingContext2D, x: number, y: number, w: number, h: number, r: number): void {
    ctx.beginPath();
    ctx.moveTo(x + r, y);
    ctx.lineTo(x + w - r, y);
    ctx.arcTo(x + w, y, x + w, y + r, r);
    ctx.lineTo(x + w, y + h - r);
    ctx.arcTo(x + w, y + h, x + w - r, y + h, r);
    ctx.lineTo(x + r, y + h);
    ctx.arcTo(x, y + h, x, y + h - r, r);
    ctx.lineTo(x, y + r);
    ctx.arcTo(x, y, x + r, y, r);
    ctx.closePath();
  }

  private drawSheet(
    ctx: CanvasRenderingContext2D,
    canvasMidX: number,
    offsetXVp: number,
    topYVp: number,
    tiltDeg: number,
    withBookmark: boolean
  ): void {
    const sw: number = this.toPx(76);
    const sh: number = this.toPx(94);
    const sr: number = this.toPx(7);
    const topX: number = canvasMidX + this.toPx(offsetXVp);
    const topY: number = this.toPx(topYVp);
    const pivotX: number = topX + sw / 2;
    const pivotY: number = topY + sh / 2;
    const paperFill: string = this.lerpRgbCss(this.palette.canvas, this.palette.brandGold, 0.08);
    const secRgb: number[] = this.parseRgb(this.palette.inkSecondary);
    const paperBorder: string = `rgba(${secRgb[0]}, ${secRgb[1]}, ${secRgb[2]}, 0.25)`;

    ctx.save();
    ctx.translate(pivotX, pivotY);
    ctx.rotate((tiltDeg * Math.PI) / 180);

    const left: number = -sw / 2;
    const top: number = -sh / 2;
    this.fillRoundRect(ctx, left, top, sw, sh, sr);
    ctx.fillStyle = paperFill;
    ctx.fill();
    ctx.lineWidth = Math.max(1, this.toPx(1));
    ctx.strokeStyle = paperBorder;
    ctx.stroke();

    // 3 条纸页横线，透明度依次 0.25 / 0.20 / 0.15
    ctx.lineWidth = Math.max(1, this.toPx(2));
    for (let line = 0; line < 3; line++) {
      const ly: number = top + this.toPx(19 + 9 * line);
      const alpha: number = 0.25 - 0.05 * line;
      ctx.strokeStyle = `rgba(${secRgb[0]}, ${secRgb[1]}, ${secRgb[2]}, ${alpha.toFixed(2)})`;
      ctx.beginPath();
      ctx.moveTo(left + this.toPx(12), ly);
      ctx.lineTo(left + this.toPx(54), ly);
      ctx.stroke();
    }

    if (withBookmark) {
      const rx: number = left + this.toPx(54);
      const ry: number = top;
      const rw: number = this.toPx(10);
      const rh: number = this.toPx(20);
      ctx.beginPath();
      ctx.moveTo(rx, ry);
      ctx.lineTo(rx + rw, ry);
      ctx.lineTo(rx + rw, ry + rh);
      ctx.lineTo(rx + rw / 2, ry + rh - this.toPx(4));
      ctx.lineTo(rx, ry + rh);
      ctx.closePath();
      ctx.fillStyle = this.lerpRgbCss(this.palette.canvas, this.palette.brandGold, 0.64);
      ctx.fill();
    }
    ctx.restore();
  }

  private drawTiltedPapers(): void {
    const w: number = this.toPx(220);
    const h: number = this.toPx(133);
    const ctx: CanvasRenderingContext2D = this.paperCtx;
    ctx.clearRect(0, 0, w, h);
    const midX: number = w / 2;
    this.drawSheet(ctx, midX, -84, 16, -17, false);
    this.drawSheet(ctx, midX, 5, 12, 13, true);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Canvas(this.bgCtx)
        .width('100%')
        .height('100%')
        .constraintSize({ maxWidth: 560, maxHeight: 400 })
        .onReady(() => {
          this.bgReady = true;
          this.drawBackdrop();
        })
        .onAreaChange((_oldArea: Area, newArea: Area) => {
          this.bgW = this.toPx(Number(newArea.width));
          this.bgH = this.toPx(Number(newArea.height));
          if (this.bgReady) {
            this.drawBackdrop();
          }
          if (this.paperReady) {
            this.drawTiltedPapers();
          }
        })

      Column({ space: 12 }) {
        Stack({ alignContent: Alignment.Center }) {
          Canvas(this.paperCtx)
            .width(220)
            .height(133)
            .onReady(() => {
              this.paperReady = true;
              this.drawTiltedPapers();
            })

          LinDoIconArtworkView({
            artwork: this.palette.isLightweight ? 'official' : this.appIconArtwork,
            sizeVp: 92,
            isDark: this.palette.isDark
          })
        }
        .width(220)
        .height(133)

        Text(LinDoCopy.EMPTY_READER_PLACEHOLDER)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.inkSecondary)
      }
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .clip(true)
    .backgroundColor(this.palette.canvas)
  }
}
