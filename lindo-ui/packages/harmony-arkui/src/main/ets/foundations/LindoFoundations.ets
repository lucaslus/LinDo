// Lindo UI HarmonyOS NEXT — L0 Foundations (LindoIcon, LindoBrandMark, LindoDivider)
import { LengthMetricsUnit } from '@kit.ArkUI';
import {
  LindoIconPathSpec,
  LindoIconVectorSpec
} from '../tokens/LindoIcons';
import {
  findLindoBrandTheme,
  LindoBrandThemeSpec,
  LindoMetrics
} from '../tokens/LindoTokens';
import { LindoIconRegistry } from './LindoExtensibility';
import { lindoChromeFp, LindoThemeState } from './LindoTheme';

/**
 * LD-ICON: 24x24 linear round-cap vector icon renderer (157 built-in + custom registered icons).
 * Strictly uses `LengthMetricsUnit.PX` + `Path2D(..., PX)` scaled by `wPx / viewBoxW`
 * to eliminate HarmonyOS px/vp mismatch shrinking.
 */
@Component
export struct LindoIcon {
  @Consume('lindoTheme') @Watch('redraw') theme: LindoThemeState;
  @Prop @Watch('redraw') name: string = 'Home';
  @Prop sizeVp: number = 20;
  @Prop @Watch('redraw') color: string = '';

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings, LengthMetricsUnit.PX);
  private canvasReady: boolean = false;
  private iconChangeListener: () => void = () => {
    this.redraw();
  };
  private static pathCache: Map<string, Path2D> = new Map<string, Path2D>();

  aboutToAppear(): void {
    LindoIconRegistry.subscribe(this.iconChangeListener);
  }

  aboutToDisappear(): void {
    LindoIconRegistry.unsubscribe(this.iconChangeListener);
  }

  private static getOrCreatePath(d: string): Path2D {
    const cached: Path2D | undefined = LindoIcon.pathCache.get(d);
    if (cached !== undefined) {
      return cached;
    }
    const created: Path2D = new Path2D(d, LengthMetricsUnit.PX);
    if (LindoIcon.pathCache.size < 640) {
      LindoIcon.pathCache.set(d, created);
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

  private resolveTint(): string {
    if (this.color.length > 0) {
      return this.color;
    }
    return this.theme.palette.surface.inkPrimary;
  }

  private redraw(): void {
    if (!this.canvasReady) {
      return;
    }
    const size: number = this.sizeVp > 0 ? this.sizeVp : 20;
    const wPx: number = this.ctx.width > 0 ? this.ctx.width : this.fallbackToPx(size);
    const hPx: number = this.ctx.height > 0 ? this.ctx.height : this.fallbackToPx(size);
    this.ctx.clearRect(0, 0, wPx, hPx);

    const spec: LindoIconVectorSpec | undefined = LindoIconRegistry.resolve(this.name);
    if (spec === undefined || spec.viewBoxW <= 0 || spec.viewBoxH <= 0) {
      return;
    }
    const scaleX: number = wPx / spec.viewBoxW;
    const scaleY: number = hPx / spec.viewBoxH;
    const tint: string = this.resolveTint();

    for (let i: number = 0; i < spec.paths.length; i++) {
      const p: LindoIconPathSpec = spec.paths[i];
      const path2d: Path2D = LindoIcon.getOrCreatePath(p.d);
      this.ctx.save();
      this.ctx.scale(scaleX, scaleY);
      if (p.tx !== 0 || p.ty !== 0) {
        this.ctx.translate(p.tx, p.ty);
      }
      if (p.hasFill) {
        this.ctx.globalAlpha = p.fillOpacity;
        this.ctx.fillStyle = tint;
        this.ctx.fill(path2d, p.evenOdd ? 'evenodd' : 'nonzero');
      }
      if (p.hasStroke) {
        this.ctx.globalAlpha = 1.0;
        this.ctx.strokeStyle = tint;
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
      .onAreaChange(() => {
        if (this.canvasReady) {
          this.redraw();
        }
      })
  }
}

export type LindoBrandVariant = 'auto' | 'amber_dawn' | 'ivory_glass' | 'obsidian_gold' | 'midnight_cobalt';

interface BrandMarkColors {
  readonly bgTop: string;
  readonly bgBottom: string;
  readonly border: string;
  readonly glyph: string;
  readonly glow: string;
  readonly dot: string;
}

function resolveBrandMarkColors(variant: LindoBrandVariant, isDark: boolean): BrandMarkColors {
  const resolved: LindoBrandVariant = variant === 'auto'
    ? (isDark ? 'amber_dawn' : 'ivory_glass')
    : variant;
  switch (resolved) {
    case 'ivory_glass':
      return {
        bgTop: '#FFFFFF',
        bgBottom: '#F1EFE9',
        border: '#1F161A22',
        glyph: '#1A1F29',
        glow: '#40F59E0B',
        dot: '#D97706'
      };
    case 'obsidian_gold':
      return {
        bgTop: '#16171C',
        bgBottom: '#0B0C10',
        border: '#2EF5C05C',
        glyph: '#F4F1E8',
        glow: '#4DF5C05C',
        dot: '#F5C05C'
      };
    case 'midnight_cobalt':
      return {
        bgTop: '#172136',
        bgBottom: '#0C1220',
        border: '#3360A5FA',
        glyph: '#EFF6FF',
        glow: '#4D60A5FA',
        dot: '#60A5FA'
      };
    case 'amber_dawn':
    default:
      return {
        bgTop: '#241B14',
        bgBottom: '#141114',
        border: '#38F5A623',
        glyph: '#FBF7F0',
        glow: '#5CF59E0B',
        dot: '#F59E0B'
      };
  }
}

/**
 * LD-BRAND: Brand v4 "Lin · 双叶 Pro" vector emblem + optional wordmark.
 * Defaults to Amber Dawn in Dark Mode and Ivory Glass in Light Mode.
 */
@Component
export struct LindoBrandMark {
  @Consume('lindoTheme') @Watch('redraw') theme: LindoThemeState;
  @Prop @Watch('redraw') variant: LindoBrandVariant = 'auto';
  @Prop sizeVp: number = 28;
  @Prop showWordmark: boolean = false;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings, LengthMetricsUnit.PX);
  private canvasReady: boolean = false;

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
    const size: number = this.sizeVp > 0 ? this.sizeVp : 28;
    const wPx: number = this.ctx.width > 0 ? this.ctx.width : this.fallbackToPx(size);
    const hPx: number = this.ctx.height > 0 ? this.ctx.height : this.fallbackToPx(size);
    this.ctx.clearRect(0, 0, wPx, hPx);

    const colors: BrandMarkColors = resolveBrandMarkColors(this.variant, this.theme.palette.isDark);
    const s: number = wPx / 100;

    this.ctx.save();
    // Rounded squircle tile background
    const r: number = 24 * s;
    this.ctx.beginPath();
    this.ctx.moveTo(r, 0);
    this.ctx.lineTo(wPx - r, 0);
    this.ctx.quadraticCurveTo(wPx, 0, wPx, r);
    this.ctx.lineTo(wPx, hPx - r);
    this.ctx.quadraticCurveTo(wPx, hPx, wPx - r, hPx);
    this.ctx.lineTo(r, hPx);
    this.ctx.quadraticCurveTo(0, hPx, 0, hPx - r);
    this.ctx.lineTo(0, r);
    this.ctx.quadraticCurveTo(0, 0, r, 0);
    this.ctx.closePath();

    const grad: CanvasGradient = this.ctx.createLinearGradient(0, 0, wPx, hPx);
    grad.addColorStop(0, colors.bgTop);
    grad.addColorStop(1, colors.bgBottom);
    this.ctx.fillStyle = grad;
    this.ctx.fill();

    // Subtle warm radial glow behind the "i" lumen dot
    const glowGrad: CanvasGradient = this.ctx.createRadialGradient(47 * s, 28 * s, 2 * s, 47 * s, 28 * s, 36 * s);
    glowGrad.addColorStop(0, colors.glow);
    glowGrad.addColorStop(1, 'rgba(0, 0, 0, 0)');
    this.ctx.fillStyle = glowGrad;
    this.ctx.fill();

    this.ctx.strokeStyle = colors.border;
    this.ctx.lineWidth = Math.max(1, 2 * s);
    this.ctx.stroke();

    // Stylized "Lin" geometry (L stem + luminous i dot + twin-leaf n arch)
    this.ctx.strokeStyle = colors.glyph;
    this.ctx.lineCap = 'round';
    this.ctx.lineJoin = 'round';
    this.ctx.lineWidth = 7.2 * s;

    // L
    this.ctx.beginPath();
    this.ctx.moveTo(22 * s, 28 * s);
    this.ctx.lineTo(22 * s, 72 * s);
    this.ctx.lineTo(39 * s, 72 * s);
    this.ctx.stroke();

    // i stem
    this.ctx.beginPath();
    this.ctx.moveTo(47 * s, 44 * s);
    this.ctx.lineTo(47 * s, 72 * s);
    this.ctx.stroke();

    // n arch
    this.ctx.beginPath();
    this.ctx.moveTo(58 * s, 72 * s);
    this.ctx.lineTo(58 * s, 50 * s);
    this.ctx.quadraticCurveTo(58 * s, 42 * s, 68 * s, 42 * s);
    this.ctx.quadraticCurveTo(78 * s, 42 * s, 78 * s, 52 * s);
    this.ctx.lineTo(78 * s, 72 * s);
    this.ctx.stroke();

    // Luminous "i" sun dot
    this.ctx.fillStyle = colors.dot;
    this.ctx.beginPath();
    this.ctx.arc(47 * s, 29 * s, 5.2 * s, 0, Math.PI * 2);
    this.ctx.fill();

    this.ctx.restore();
  }

  private getLogoDoColor(): string {
    if (this.theme.palette.logoDo.length > 0) {
      return this.theme.palette.logoDo;
    }
    const spec: LindoBrandThemeSpec = findLindoBrandTheme(this.theme.palette.brandTheme);
    return spec.logoDo;
  }

  build() {
    Row({ space: 8 }) {
      Canvas(this.ctx)
        .width(this.sizeVp)
        .height(this.sizeVp)
        .hitTestBehavior(HitTestMode.None)
        .onReady(() => {
          this.canvasReady = true;
          this.redraw();
        })
        .onAreaChange(() => {
          if (this.canvasReady) {
            this.redraw();
          }
        })

      if (this.showWordmark) {
        Row({ space: 0 }) {
          Text('Lin')
            .fontSize(lindoChromeFp(Math.max(15, this.sizeVp * 0.62), this.theme))
            .fontWeight(FontWeight.Bold)
            .fontColor(this.theme.palette.surface.inkPrimary)
            .maxLines(1)
          Text('do')
            .fontSize(lindoChromeFp(Math.max(15, this.sizeVp * 0.62), this.theme))
            .fontWeight(FontWeight.Bold)
            .fontColor(this.getLogoDoColor())
            .maxLines(1)
        }
      }
    }
    .alignItems(VerticalAlign.Center)
  }
}

export type LindoDividerOrientation = 'horizontal' | 'vertical';

/**
 * LD-DIVIDER: 0.5vp hairline separator replacing heavy borders and nested cards.
 */
@Component
export struct LindoDivider {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop orientation: LindoDividerOrientation = 'horizontal';
  @Prop soft: boolean = false;
  @Prop insetStartVp: number = 0;
  @Prop insetEndVp: number = 0;
  @Prop lengthVp: number = 0;

  build() {
    if (this.orientation === 'vertical') {
      Column()
        .width(LindoMetrics.HAIRLINE)
        .height(this.lengthVp > 0 ? this.lengthVp : '100%')
        .margin({ top: this.insetStartVp, bottom: this.insetEndVp })
        .backgroundColor(this.soft ? this.theme.palette.surface.hairlineSoft : this.theme.palette.surface.hairline)
    } else {
      Row() {
        Row()
          .width('100%')
          .height(LindoMetrics.HAIRLINE)
          .backgroundColor(this.soft ? this.theme.palette.surface.hairlineSoft : this.theme.palette.surface.hairline)
      }
      .width('100%')
      .padding({ left: this.insetStartVp, right: this.insetEndVp })
    }
  }
}
