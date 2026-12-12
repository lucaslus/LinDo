import { fileUri } from '@kit.CoreFileKit';
import { EchImageCache } from '../core/network/EchImageCache';
import { APP_STORAGE_APP_IN_FOREGROUND } from '../entryability/EntryAbility';
import { LinDoIcon } from './LinDoIcon';

/**
 * ECH 感知异步图片组件：
 * - 自动走本地 ECH 缓存通道加载图片，列表复用时通过请求代际防串图；
 * - 支持高分原图失败自动回退 `fallbackUrl`、`aspectRatioValue` 精确占位、
 *   解码逻辑宽高回调 `onLoadedDimensions` 与加载占位图标。
 */
@Component
export struct EchImage {
  @Prop @Watch('onUrlChange') url: string = '';
  @Prop @Watch('onUrlChange') fallbackUrl: string = '';
  @Prop imgWidth: Length = '100%';
  @Prop imgHeight: Length = 'auto';
  @Prop maxImgHeight: number = 0;
  @Prop radiusVp: number = 0;
  @Prop fit: ImageFit = ImageFit.Cover;
  @Prop placeholderBg: string = '#E7E9ED';
  @Prop aspectRatioValue: number = 0;
  @Prop showLoadingIcon: boolean = false;
  @Prop loadingIconColor: string = '#9CA3AF';
  @Prop enableAnimations: boolean = true;
  @Prop isDarkSurface: boolean = false;
  onLoadedDimensions: (widthVp: number, heightVp: number) => void = () => {};
  onLoadSuccess: () => void = () => {};
  onLoadFailed: () => void = () => {};

  @State private localUri: string = '';
  @State private loaded: boolean = false;
  @State private decoded: boolean = false;
  @State private failed: boolean = false;
  @State private imageOpacity: number = 1.0;
  @State private hidePlaceholder: boolean = false;
  @State private shimmerOffsetPct: number = -100;
  @StorageProp(APP_STORAGE_APP_IN_FOREGROUND) @Watch('onForegroundChanged') private appInForeground: boolean = true;
  private loadSeq: number = 0;
  private boundSeq: number = 0;
  private triedFallback: boolean = false;
  private activeTargetUrl: string = '';
  private activeFallbackUrl: string = '';
  private shimmerMounted: boolean = false;
  private shimmerTimerId: number = -1;
  private fadeTimerId: number = -1;

  aboutToAppear(): void {
    this.startLoad(true);
  }

  aboutToDisappear(): void {
    this.shimmerMounted = false;
    this.loadSeq += 1;
    this.clearShimmerTimer();
    this.clearFadeTimer();
  }

  private clearFadeTimer(): void {
    if (this.fadeTimerId >= 0) {
      clearTimeout(this.fadeTimerId);
      this.fadeTimerId = -1;
    }
  }

  private clearShimmerTimer(): void {
    if (this.shimmerTimerId >= 0) {
      clearTimeout(this.shimmerTimerId);
      this.shimmerTimerId = -1;
    }
  }

  private onForegroundChanged(): void {
    if (!this.appInForeground) {
      this.clearShimmerTimer();
      this.shimmerOffsetPct = -100;
    } else if (this.shimmerMounted && !this.decoded && !this.failed) {
      this.scheduleShimmerMotion();
    }
  }

  private scheduleShimmerMotion(): void {
    this.clearShimmerTimer();
    if (!this.shimmerMounted || !this.appInForeground || !this.enableAnimations || !this.showLoadingIcon || this.decoded || this.failed) {
      return;
    }
    this.shimmerOffsetPct = -100;
    this.shimmerTimerId = setTimeout(() => {
      this.shimmerTimerId = -1;
      if (!this.shimmerMounted || !this.appInForeground || !this.enableAnimations || this.decoded || this.failed) {
        return;
      }
      try {
        this.getUIContext().animateTo(
          {
            duration: 1500,
            delay: 300,
            curve: Curve.Linear,
            iterations: -1
          },
          () => {
            this.shimmerOffsetPct = 200;
          }
        );
      } catch (_err) {
        this.shimmerOffsetPct = -100;
      }
    }, 32);
  }

  private onUrlChange(): void {
    this.startLoad(false);
  }

  private trySyncCachedUri(rawUrl: string): string {
    const trimmed: string = rawUrl.trim();
    if (trimmed.length === 0) {
      return '';
    }
    if (trimmed.startsWith('file://') || trimmed.startsWith('data:')) {
      return trimmed;
    }
    const cachedPath: string = EchImageCache.getCachedFilePath(trimmed);
    if (cachedPath.length > 0) {
      try {
        return fileUri.getUriFromPath(cachedPath);
      } catch (_err) {
        return '';
      }
    }
    return '';
  }

  private startLoad(force: boolean): void {
    const target: string = this.url.trim();
    const fb: string = this.fallbackUrl.trim();
    if (!force && target === this.activeTargetUrl && fb === this.activeFallbackUrl && (this.localUri.length > 0 || this.loaded)) {
      return;
    }
    this.activeTargetUrl = target;
    this.activeFallbackUrl = fb;
    const seq: number = ++this.loadSeq;
    this.triedFallback = false;
    if (target.length === 0) {
      this.localUri = '';
      this.loaded = false;
      this.decoded = false;
      this.failed = true;
      this.onLoadFailed();
      return;
    }
    const fastUri: string = this.trySyncCachedUri(target);
    if (fastUri.length > 0) {
      this.clearFadeTimer();
      if (this.localUri !== fastUri) {
        this.decoded = false;
        this.hidePlaceholder = false;
      }
      this.imageOpacity = 1.0;
      this.boundSeq = seq;
      this.localUri = fastUri;
      this.loaded = true;
      this.failed = false;
      return;
    }
    this.clearFadeTimer();
    this.boundSeq = seq;
    this.localUri = '';
    this.loaded = false;
    this.decoded = false;
    this.hidePlaceholder = false;
    this.failed = false;
    this.imageOpacity = this.enableAnimations && this.showLoadingIcon ? 0.0 : 1.0;
    if (this.shimmerMounted) {
      this.scheduleShimmerMotion();
    }
    this.resolveTarget(target, seq);
  }

  private resolveTarget(target: string, seq: number): void {
    EchImageCache.resolveLocalUri(target).then((uri: string) => {
      if (seq !== this.loadSeq) {
        return;
      }
      if (uri.length > 0) {
        this.boundSeq = seq;
        this.localUri = uri;
        this.loaded = true;
      } else {
        this.handleLoadFailure(seq);
      }
    }).catch(() => {
      if (seq === this.loadSeq) {
        this.handleLoadFailure(seq);
      }
    });
  }

  private handleDecodeError(failedUri: string, capturedSeq: number): void {
    if (capturedSeq !== this.loadSeq || failedUri !== this.localUri) {
      return;
    }
    const failedUrl: string = this.triedFallback ? this.activeFallbackUrl : this.activeTargetUrl;
    if (failedUrl.length > 0) {
      EchImageCache.evictCachedUrl(failedUrl);
    }
    this.handleLoadFailure(capturedSeq);
  }

  private handleLoadFailure(seq: number): void {
    if (seq !== this.loadSeq) {
      return;
    }
    const fb: string = this.fallbackUrl.trim();
    if (!this.triedFallback && fb.length > 0 && fb !== this.url.trim()) {
      this.triedFallback = true;
      this.localUri = '';
      this.loaded = false;
      this.decoded = false;
      this.failed = false;
      this.resolveTarget(fb, seq);
      return;
    }
    this.localUri = '';
    this.loaded = false;
    this.decoded = false;
    this.failed = true;
    this.onLoadFailed();
  }

  private revealDecodedImage(): void {
    this.decoded = true;
    this.failed = false;
    this.clearShimmerTimer();
    this.clearFadeTimer();
    if (this.imageOpacity < 1.0) {
      if (this.enableAnimations) {
        const seqSnap: number = this.loadSeq;
        try {
          this.getUIContext().animateTo({ duration: 180, curve: Curve.EaseOut }, () => {
            this.imageOpacity = 1.0;
          });
        } catch (_err) {
          this.imageOpacity = 1.0;
          this.hidePlaceholder = true;
          return;
        }
        this.fadeTimerId = setTimeout(() => {
          this.fadeTimerId = -1;
          if (seqSnap === this.loadSeq && this.decoded) {
            this.hidePlaceholder = true;
          }
        }, 195);
      } else {
        this.imageOpacity = 1.0;
        this.hidePlaceholder = true;
      }
    } else {
      this.hidePlaceholder = true;
    }
  }

  private handleDecoded(widthPx: number, heightPx: number): void {
    this.revealDecodedImage();
    this.onLoadSuccess();
    if (widthPx > 0 && heightPx > 0) {
      let wVp: number = Math.max(1, Math.round(widthPx / 3));
      let hVp: number = Math.max(1, Math.round(heightPx / 3));
      try {
        wVp = Math.max(1, Math.round(this.getUIContext().px2vp(widthPx)));
        hVp = Math.max(1, Math.round(this.getUIContext().px2vp(heightPx)));
      } catch (_err) {
        // fallback density
      }
      this.onLoadedDimensions(wVp, hVp);
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.localUri.length === 0 || !this.hidePlaceholder) {
        if (this.aspectRatioValue > 0 && this.imgHeight === 'auto') {
          Stack({ alignContent: Alignment.Start }) {
            if (this.showLoadingIcon && !this.decoded && !this.failed && this.enableAnimations && this.appInForeground) {
              Column()
                .width('50%')
                .height('100%')
                .linearGradient({
                  direction: GradientDirection.Right,
                  colors: [
                    ['#00FFFFFF', 0.0],
                    [this.isDarkSurface ? '#14FFFFFF' : '#99FFFFFF', 0.5],
                    ['#00FFFFFF', 1.0]
                  ]
                })
                .translate({ x: this.shimmerOffsetPct.toString() + '%' })
            }
          }
          .width(this.imgWidth)
          .aspectRatio(this.aspectRatioValue)
          .constraintSize(this.maxImgHeight > 0 ? { maxHeight: this.maxImgHeight } : {})
          .borderRadius(this.radiusVp)
          .backgroundColor(this.placeholderBg)
          .clip(true)
          .onAppear(() => {
            this.shimmerMounted = true;
            this.scheduleShimmerMotion();
          })
          .onDisAppear(() => {
            this.shimmerMounted = false;
            this.clearShimmerTimer();
          })
        } else {
          Stack({ alignContent: Alignment.Start }) {
            if (this.showLoadingIcon && !this.decoded && !this.failed && this.enableAnimations && this.appInForeground) {
              Column()
                .width('50%')
                .height('100%')
                .linearGradient({
                  direction: GradientDirection.Right,
                  colors: [
                    ['#00FFFFFF', 0.0],
                    [this.isDarkSurface ? '#14FFFFFF' : '#99FFFFFF', 0.5],
                    ['#00FFFFFF', 1.0]
                  ]
                })
                .translate({ x: this.shimmerOffsetPct.toString() + '%' })
            }
          }
          .width(this.imgWidth)
          .height(this.imgHeight === 'auto' ? 140 : this.imgHeight)
          .constraintSize(this.maxImgHeight > 0 ? { maxHeight: this.maxImgHeight } : {})
          .borderRadius(this.radiusVp)
          .backgroundColor(this.placeholderBg)
          .clip(true)
          .onAppear(() => {
            this.shimmerMounted = true;
            this.scheduleShimmerMotion();
          })
          .onDisAppear(() => {
            this.shimmerMounted = false;
            this.clearShimmerTimer();
          })
        }
      }

      if (this.showLoadingIcon && !this.decoded && !this.failed) {
        Stack() {
          LinDoIcon({ name: 'Image', sizeVp: 26, color: this.loadingIconColor })
        }
        .opacity(0.45)
      }

      if (this.localUri.length > 0) {
        ForEach([this.boundSeq.toString() + '|' + this.localUri], (_keyStr: string) => {
          if (this.aspectRatioValue > 0 && this.imgHeight === 'auto') {
            Image(this.localUri)
              .width(this.imgWidth)
              .aspectRatio(this.aspectRatioValue)
              .constraintSize(this.maxImgHeight > 0 ? { maxHeight: this.maxImgHeight } : {})
              .borderRadius(this.radiusVp)
              .objectFit(this.fit)
              .opacity(this.imageOpacity)
              .onComplete((ev) => {
                if (ev !== undefined && ev.loadingStatus === 0) {
                  return;
                }
                if (ev !== undefined && ev.width > 0 && ev.height > 0) {
                  this.handleDecoded(ev.width, ev.height);
                } else {
                  this.revealDecodedImage();
                  this.onLoadSuccess();
                }
              })
              .onError(() => {
                const sepIdx: number = _keyStr.indexOf('|');
                const capSeq: number = sepIdx > 0 ? Number(_keyStr.slice(0, sepIdx)) : this.boundSeq;
                const capUri: string = sepIdx >= 0 ? _keyStr.slice(sepIdx + 1) : this.localUri;
                this.handleDecodeError(capUri, capSeq);
              })
          } else {
            Image(this.localUri)
              .width(this.imgWidth)
              .height(this.imgHeight)
              .constraintSize(this.maxImgHeight > 0 ? { maxHeight: this.maxImgHeight } : {})
              .borderRadius(this.radiusVp)
              .objectFit(this.fit)
              .opacity(this.imageOpacity)
              .onComplete((ev) => {
                if (ev !== undefined && ev.loadingStatus === 0) {
                  return;
                }
                if (ev !== undefined && ev.width > 0 && ev.height > 0) {
                  this.handleDecoded(ev.width, ev.height);
                } else {
                  this.revealDecodedImage();
                  this.onLoadSuccess();
                }
              })
              .onError(() => {
                const sepIdx: number = _keyStr.indexOf('|');
                const capSeq: number = sepIdx > 0 ? Number(_keyStr.slice(0, sepIdx)) : this.boundSeq;
                const capUri: string = sepIdx >= 0 ? _keyStr.slice(sepIdx + 1) : this.localUri;
                this.handleDecodeError(capUri, capSeq);
              })
          }
        }, (keyStr: string) => keyStr)
      }
    }
    .borderRadius(this.radiusVp)
    .clip(this.radiusVp > 0)
  }
}
