/**
 * 1:1 复刻 Android `TypographyScalePolicy.kt` 三级分级缩放策略：
 * - `reading`：文章正文、帖子标题与编辑器正文完全跟随设置档位；
 * - `meta`：时间、计数、作者副信息按 50% 阻尼缩放；
 * - `chrome`：导航标签、按钮、设置项仅 25% 阻尼，防止“较大”字号撑破控件栏。
 */
export class TieredFontScale {
  reading: number;
  meta: number;
  chrome: number;

  constructor(reading: number, meta: number, chrome: number) {
    this.reading = reading;
    this.meta = meta;
    this.chrome = chrome;
  }
}

export class TypographyScalePolicy {
  private static round3(value: number): number {
    return Math.round(value * 1000) / 1000;
  }

  private static clamp(value: number, minVal: number, maxVal: number): number {
    return Math.max(minVal, Math.min(maxVal, value));
  }

  static tiered(rawScale: number): TieredFontScale {
    const safe: number = Number.isFinite(rawScale) && rawScale > 0 ? rawScale : 1.0;
    const reading: number = TypographyScalePolicy.clamp(safe, 0.85, 1.35);
    const delta: number = reading - 1.0;
    const meta: number = TypographyScalePolicy.clamp(1.0 + delta * 0.5, 0.94, 1.14);
    const chrome: number = TypographyScalePolicy.clamp(1.0 + delta * 0.25, 0.96, 1.08);
    return new TieredFontScale(
      TypographyScalePolicy.round3(reading),
      TypographyScalePolicy.round3(meta),
      TypographyScalePolicy.round3(chrome)
    );
  }
}
