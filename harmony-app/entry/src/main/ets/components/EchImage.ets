import { image } from '@kit.ImageKit';
import { AvatarTiming, DiagnosticLogger } from '../core/diagnostics/DiagnosticLogger';
import { ArkWebApiBridge } from '../core/network/ArkWebApiBridge';
import { EchImageCache, ImageLoadOutcome, ImageRequest } from '../core/network/EchImageCache';
import { APP_STORAGE_APP_IN_FOREGROUND } from '../entryability/EntryAbility';
import { HEAVY_EFFECTS_ENABLED_KEY } from '../core/theme/LinDoPalette';
import { APP_STORAGE_FEED_SCROLLING, APP_STORAGE_MEDIA_RECOVERY_EPOCH, APP_STORAGE_READER_SCROLLING } from '../ui/layout/LayoutMetrics';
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
  @Prop staticAvatar: boolean = false;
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
  @Prop @Watch('onReloadNonceChange') reloadNonce: number = 0;
  @Prop allowRecoveryAutoResume: boolean = false;
  @Prop allowDownsample: boolean = true;
  @Prop freezeAnimationWhileScrolling: boolean = false;
  onLoadedDimensions: (widthVp: number, heightVp: number) => void = () => {};
  onLoadSuccess: () => void = () => {};
  onLoadFailed: () => void = () => {};
  onLoadFailureDetailed: (transientFailure: boolean) => void = () => {};

  @State private avatarPixels: image.PixelMap | undefined = undefined;
  private request: ImageRequest | undefined = undefined;
  private reloadWhenVisible: boolean = false;
  private startedAt: number = 0;
  private boundAt: number = 0;
  private timing: AvatarTiming | undefined = undefined;
  private retriedBadCache: boolean = false;
  private boundImage?: ImageLoadOutcome;
  private visible: boolean = true;
  private loadGeneration: number = -1;
  private recoveryTimerId: number = -1;
  @State private localUri: string = '';
  @State private loaded: boolean = false;
  @State private decoded: boolean = false;
  @State private failed: boolean = false;
  @State private imageOpacity: number = 1.0;
  @State private hidePlaceholder: boolean = false;
  @State private shimmerOffsetPct: number = -100;
  @StorageProp(APP_STORAGE_APP_IN_FOREGROUND) @Watch('onForegroundChanged') private appInForeground: boolean = true;
  @StorageProp(HEAVY_EFFECTS_ENABLED_KEY) private heavyEffectsEnabled: boolean = false;
  @StorageProp(APP_STORAGE_MEDIA_RECOVERY_EPOCH) @Watch('onMediaRecoveryEpochChanged') private mediaRecoveryEpoch: number = 0;
  private loadSeq: number = 0;
  private boundSeq: number = 0;
  private triedFallback: boolean = false;
  private activeTargetUrl: string = '';
  private activeFallbackUrl: string = '';
  private lastFailureTransient: boolean = false;
  private autoResumeCountForUrl: number = 0;
  private shimmerMounted: boolean = false;
  private shimmerTimerId: number = -1;
  private fadeTimerId: number = -1;

  aboutToAppear(): void {
    this.visible = true;
    this.startLoad(true);
  }

  aboutToDisappear(): void {
    this.visible = false;
    this.shimmerMounted = false;
    this.loadSeq += 1;
    this.cancelRequest();
    this.stopShimmerMotion(true);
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

  private stopShimmerMotion(fromTeardown: boolean = false): void {
    this.clearShimmerTimer();
    if (this.shimmerOffsetPct === -100 || fromTeardown) {
      return;
    }
    this.shimmerOffsetPct = -100;
  }

  private warmAnimatedPosterIfNeeded(_uri: string, _seq: number): void {
    // 滚动冻结仅在 ScrollFrozenImageView（GIF/WebP 动图）按需订阅 APP_STORAGE_READER_SCROLLING
  }

  private isScrollFrozenAnimatedCandidate(): boolean {
    return this.freezeAnimationWhileScrolling &&
      !this.staticAvatar &&
      this.avatarPixels === undefined &&
      /\.(gif|webp)(?:$|[?#])/i.test(this.activeTargetUrl);
  }

  private resolveImageSource(): image.PixelMap | string {
    if (this.avatarPixels !== undefined) {
      return this.avatarPixels;
    }
    return this.localUri;
  }

  private onForegroundChanged(): void {
    if (!this.appInForeground) {
      this.clearRecoveryTimer();
      this.stopShimmerMotion();
    } else if (this.failed && this.allowRecoveryAutoResume) {
      this.onMediaRecoveryEpochChanged();
    } else if (this.shimmerMounted && !this.decoded && !this.failed) {
      this.scheduleShimmerMotion();
    }
  }

  private isAnyListScrolling(): boolean {
    if (this.staticAvatar) {
      return false;
    }
    try {
      return AppStorage.get<boolean>(APP_STORAGE_READER_SCROLLING) === true ||
        AppStorage.get<boolean>(APP_STORAGE_FEED_SCROLLING) === true;
    } catch (_err) {
      return false;
    }
  }

  private scheduleShimmerMotion(): void {
    this.clearShimmerTimer();
    if (!this.shimmerMounted || !this.appInForeground || !this.enableAnimations || !this.heavyEffectsEnabled || !this.showLoadingIcon ||
      this.decoded || this.failed || this.isAnyListScrolling()) {
      return;
    }
    this.shimmerOffsetPct = -100;
    this.shimmerTimerId = setTimeout(() => {
      this.shimmerTimerId = -1;
      if (!this.shimmerMounted || !this.appInForeground || !this.enableAnimations || !this.heavyEffectsEnabled || this.decoded || this.failed) {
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
    this.autoResumeCountForUrl = 0;
    this.lastFailureTransient = false;
    this.startLoad(false);
  }

  private onReloadNonceChange(): void {
    this.autoResumeCountForUrl = 0;
    this.lastFailureTransient = false;
    this.startLoad(true);
  }

  private onMediaRecoveryEpochChanged(): void {
    const maxRetries: number = this.maxAutoRecoveryRetries();
    if (this.visible === false || this.loadGeneration !== ArkWebApiBridge.shared().getSessionGen() ||
      !this.appInForeground || !this.allowRecoveryAutoResume || !this.failed || !this.lastFailureTransient ||
      this.autoResumeCountForUrl >= maxRetries) {
      return;
    }
    if (!ArkWebApiBridge.shared().canResumePostImage()) {
      this.scheduleRecovery();
      return;
    }
    this.autoResumeCountForUrl += 1;
    this.startLoad(true);
  }

  private clearRecoveryTimer(): void {
    if (this.recoveryTimerId >= 0) {
      clearTimeout(this.recoveryTimerId);
      this.recoveryTimerId = -1;
    }
  }

  private maxAutoRecoveryRetries(): number {
    return this.staticAvatar ? 3 : 2;
  }

  private scheduleRecovery(): boolean {
    this.clearRecoveryTimer();
    const maxRetries: number = this.maxAutoRecoveryRetries();
    if (this.visible === false || !this.appInForeground || !this.allowRecoveryAutoResume ||
      !this.lastFailureTransient || this.autoResumeCountForUrl >= maxRetries) {
      return false;
    }
    const waitMs: number = ArkWebApiBridge.shared().mediaRecoveryDelayMs();
    const baseDelayMs: number = this.staticAvatar ? 900 : 1100;
    const delayMs: number = waitMs > 0 ? (waitMs + 50) : (baseDelayMs * (this.autoResumeCountForUrl + 1));
    const seq: number = this.loadSeq;
    this.recoveryTimerId = setTimeout(() => {
      this.recoveryTimerId = -1;
      if (seq === this.loadSeq) {
        this.onMediaRecoveryEpochChanged();
      }
    }, delayMs);
    return true;
  }

  private cancelRequest(): void {
    this.clearRecoveryTimer();
    this.request?.cancel();
    this.request = undefined;
    this.timing = undefined;
  }

  private changeVisibility(visible: boolean): void {
    this.visible = visible;
    if (!visible) {
      this.clearRecoveryTimer();
    }
    if (!visible && this.request) {
      this.loadSeq++;
      this.cancelRequest();
      this.reloadWhenVisible = true;
      this.clearShimmerTimer();
    } else if (visible && this.reloadWhenVisible && this.loadGeneration === ArkWebApiBridge.shared().getSessionGen()) {
      this.startLoad(true);
    } else if (visible && this.failed) {
      this.onMediaRecoveryEpochChanged();
    }
  }

  private reportAvatar(success: boolean): void {
    if (this.staticAvatar && this.timing) {
      const now = Date.now();
      DiagnosticLogger.recordAvatar(this.timing, now - this.startedAt, this.boundAt > 0 ? now - this.boundAt : 0, success);
      this.timing = undefined;
    }
  }

  private startLoad(force: boolean): void {
    const target: string = this.url.trim();
    const fb: string = this.fallbackUrl.trim();
    if (!force && target === this.activeTargetUrl && fb === this.activeFallbackUrl && (this.localUri.length > 0 || this.loaded)) {
      return;
    }
    this.cancelRequest();
    this.reloadWhenVisible = false;
    this.retriedBadCache = false;
    this.loadGeneration = ArkWebApiBridge.shared().getSessionGen();
    this.boundImage = undefined;
    this.startedAt = this.staticAvatar ? Date.now() : 0;
    this.boundAt = 0;
    this.avatarPixels = undefined;
    this.activeTargetUrl = target;
    this.activeFallbackUrl = fb;
    const seq: number = ++this.loadSeq;
    this.triedFallback = false;
    if (target.length === 0) {
      this.localUri = '';
      this.loaded = false;
      this.decoded = false;
      this.failed = true;
      this.lastFailureTransient = false;
      this.stopShimmerMotion();
      this.onLoadFailed();
      this.onLoadFailureDetailed(false);
      return;
    }
    const hot = this.staticAvatar ? EchImageCache.peekAvatar(target) : undefined;
    this.boundImage = hot;
    const fastUri: string = hot ? hot.uri : (target.startsWith('file://') || target.startsWith('data:') ? target : '');
    if (fastUri.length > 0) {
      this.clearFadeTimer();
      this.decoded = false;
      this.hidePlaceholder = false;
      if (this.staticAvatar) {
        this.timing = new AvatarTiming();
        this.timing.source = hot ? 'memory' : 'local';
        this.boundAt = Date.now();
        this.avatarPixels = hot?.pixels;
      } else {
        this.warmAnimatedPosterIfNeeded(fastUri, seq);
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

  private resolveTarget(target: string, seq: number, failed?: ImageLoadOutcome): void {
    const ticket = EchImageCache.request(target, this.staticAvatar, failed);
    this.request = ticket;
    this.timing = this.staticAvatar ? ticket.timing : undefined;
    ticket.result.then((outcome: ImageLoadOutcome) => {
      if (seq !== this.loadSeq || this.request !== ticket) {
        return;
      }
      this.request = undefined;
      this.boundImage = outcome;
      if (outcome.uri.length > 0) {
        if (this.staticAvatar) {
          this.boundAt = Date.now();
          this.avatarPixels = outcome.pixels;
        } else {
          this.warmAnimatedPosterIfNeeded(outcome.uri, seq);
        }
        this.boundSeq = seq;
        this.localUri = outcome.uri;
        this.loaded = true;
        this.lastFailureTransient = false;
      } else {
        this.handleLoadFailure(seq, outcome.transientFailure);
      }
    }).catch(() => {
      if (seq === this.loadSeq && this.request === ticket) {
        this.request = undefined;
        this.handleLoadFailure(seq, true);
      }
    });
  }

  private handleDecodeError(failedUri: string, capturedSeq: number): void {
    if (capturedSeq !== this.loadSeq || failedUri !== this.localUri) {
      return;
    }
    const failedUrl: string = this.triedFallback ? this.activeFallbackUrl : this.activeTargetUrl;
    const failed = this.boundImage;
    this.avatarPixels = undefined;
    if (this.staticAvatar && !this.retriedBadCache && failed?.fromCache && this.visible !== false &&
      this.loadGeneration === ArkWebApiBridge.shared().getSessionGen()) {
      this.retriedBadCache = true;
      this.localUri = '';
      this.loaded = false;
      this.boundAt = 0;
      this.resolveTarget(failedUrl, ++this.loadSeq, failed);
      return;
    }
    if (failed && failedUrl.length > 0) {
      EchImageCache.evictCachedUrl(failedUrl, failed);
    }
    this.handleLoadFailure(capturedSeq, false);
  }

  private handleLoadFailure(seq: number, transientFailure: boolean): void {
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
    this.stopShimmerMotion();
    this.reportAvatar(false);
    this.lastFailureTransient = transientFailure;
    const recoveryScheduled: boolean = this.scheduleRecovery();
    if (this.staticAvatar || !recoveryScheduled) {
      this.onLoadFailed();
      this.onLoadFailureDetailed(transientFailure);
    }
  }

  private revealDecodedImage(): void {
    this.reportAvatar(true);
    this.decoded = true;
    this.failed = false;
    this.stopShimmerMotion();
    this.clearFadeTimer();
    if (this.imageOpacity < 1.0) {
      if (this.enableAnimations && !this.isAnyListScrolling()) {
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
            this.stopShimmerMotion(true);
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
            this.stopShimmerMotion(true);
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
          if (this.isScrollFrozenAnimatedCandidate()) {
            ScrollFrozenImageView({
              uri: this.localUri,
              imgWidth: this.imgWidth,
              imgHeight: this.imgHeight,
              maxImgHeight: this.maxImgHeight,
              radiusVp: this.radiusVp,
              fit: this.fit,
              aspectRatioValue: this.aspectRatioValue,
              allowDownsample: this.allowDownsample,
              enableAnimations: this.enableAnimations,
              imageOpacity: this.imageOpacity,
              keyStr: _keyStr,
              onDecoded: (wPx: number, hPx: number) => {
                if (_keyStr === this.loadSeq.toString() + '|' + this.localUri && !this.decoded) {
                  this.handleDecoded(wPx, hPx);
                }
              },
              onFallbackReveal: () => {
                if (_keyStr === this.loadSeq.toString() + '|' + this.localUri && !this.decoded) {
                  this.revealDecodedImage();
                  this.onLoadSuccess();
                }
              },
              onImgError: () => {
                const sepIdx: number = _keyStr.indexOf('|');
                const capSeq: number = sepIdx > 0 ? Number(_keyStr.slice(0, sepIdx)) : this.boundSeq;
                const capUri: string = sepIdx >= 0 ? _keyStr.slice(sepIdx + 1) : this.localUri;
                this.handleDecodeError(capUri, capSeq);
              }
            })
          } else if (this.aspectRatioValue > 0 && this.imgHeight === 'auto') {
            Image(this.resolveImageSource())
              .width(this.imgWidth)
              .aspectRatio(this.aspectRatioValue)
              .constraintSize(this.maxImgHeight > 0 ? { maxHeight: this.maxImgHeight } : {})
              .borderRadius(this.radiusVp)
              .objectFit(this.fit)
              .syncLoad(this.staticAvatar && this.avatarPixels !== undefined)
              .autoResize(this.allowDownsample)
              .interpolation(this.allowDownsample ? ImageInterpolation.Medium : ImageInterpolation.High)
              .opacity(this.imageOpacity)
              .onComplete((ev) => {
                if (_keyStr !== this.loadSeq.toString() + '|' + this.localUri || this.decoded ||
                  (ev !== undefined && ev.loadingStatus === 0)) {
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
            Image(this.resolveImageSource())
              .width(this.imgWidth)
              .height(this.imgHeight)
              .constraintSize(this.maxImgHeight > 0 ? { maxHeight: this.maxImgHeight } : {})
              .borderRadius(this.radiusVp)
              .objectFit(this.fit)
              .syncLoad(this.staticAvatar && this.avatarPixels !== undefined)
              .autoResize(this.allowDownsample)
              .interpolation(this.allowDownsample ? ImageInterpolation.Medium : ImageInterpolation.High)
              .opacity(this.imageOpacity)
              .onComplete((ev) => {
                if (_keyStr !== this.loadSeq.toString() + '|' + this.localUri || this.decoded ||
                  (ev !== undefined && ev.loadingStatus === 0)) {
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
    .onVisibleAreaChange([0], (visible: boolean) => this.changeVisibility(visible))
  }
}

/**
 * 仅对 GIF / WebP 动图启用滚动期首帧冻结，静态图与头像零 APP_STORAGE_READER_SCROLLING 订阅。
 */
@Component
struct ScrollFrozenImageView {
  @Prop uri: string = '';
  @Prop imgWidth: Length = '100%';
  @Prop imgHeight: Length = 'auto';
  @Prop maxImgHeight: number = 0;
  @Prop radiusVp: number = 0;
  @Prop fit: ImageFit = ImageFit.Cover;
  @Prop aspectRatioValue: number = 0;
  @Prop allowDownsample: boolean = true;
  @Prop enableAnimations: boolean = true;
  @Prop imageOpacity: number = 1.0;
  @Prop keyStr: string = '';
  onDecoded: (widthPx: number, heightPx: number) => void = () => {};
  onFallbackReveal: () => void = () => {};
  onImgError: () => void = () => {};

  @StorageProp(APP_STORAGE_READER_SCROLLING) @Watch('onScrollStateChanged') private readerScrolling: boolean = false;
  @State private animatedPoster: image.PixelMap | null = null;
  private warmedForUri: string = '';
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    if (this.readerScrolling || !this.enableAnimations) {
      this.warmPoster();
    }
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.animatedPoster = null;
  }

  private onScrollStateChanged(): void {
    if ((this.readerScrolling || !this.enableAnimations) && this.animatedPoster === null) {
      this.warmPoster();
    }
  }

  private warmPoster(): void {
    const target: string = this.uri;
    if (target.length === 0 || this.warmedForUri === target) {
      return;
    }
    this.warmedForUri = target;
    EchImageCache.resolveAnimatedPosterIfMultiFrame(target, 720).then((poster: image.PixelMap | null) => {
      if (!this.disposed && poster !== null && this.uri === target) {
        this.animatedPoster = poster;
      }
    }).catch(() => {
      // ignore poster warm error
    });
  }

  private currentSource(): image.PixelMap | string {
    if ((this.readerScrolling || !this.enableAnimations) && this.animatedPoster !== null) {
      return this.animatedPoster;
    }
    return this.uri;
  }

  build() {
    if (this.aspectRatioValue > 0 && this.imgHeight === 'auto') {
      Image(this.currentSource())
        .width(this.imgWidth)
        .aspectRatio(this.aspectRatioValue)
        .constraintSize(this.maxImgHeight > 0 ? { maxHeight: this.maxImgHeight } : {})
        .borderRadius(this.radiusVp)
        .objectFit(this.fit)
        .syncLoad(false)
        .autoResize(this.allowDownsample)
        .interpolation(this.allowDownsample ? ImageInterpolation.Medium : ImageInterpolation.High)
        .opacity(this.imageOpacity)
        .onComplete((ev) => {
          if (ev !== undefined && ev.loadingStatus === 0) {
            return;
          }
          if (ev !== undefined && ev.width > 0 && ev.height > 0) {
            this.onDecoded(ev.width, ev.height);
          } else {
            this.onFallbackReveal();
          }
        })
        .onError(() => {
          this.onImgError();
        })
    } else {
      Image(this.currentSource())
        .width(this.imgWidth)
        .height(this.imgHeight)
        .constraintSize(this.maxImgHeight > 0 ? { maxHeight: this.maxImgHeight } : {})
        .borderRadius(this.radiusVp)
        .objectFit(this.fit)
        .syncLoad(false)
        .autoResize(this.allowDownsample)
        .interpolation(this.allowDownsample ? ImageInterpolation.Medium : ImageInterpolation.High)
        .opacity(this.imageOpacity)
        .onComplete((ev) => {
          if (ev !== undefined && ev.loadingStatus === 0) {
            return;
          }
          if (ev !== undefined && ev.width > 0 && ev.height > 0) {
            this.onDecoded(ev.width, ev.height);
          } else {
            this.onFallbackReveal();
          }
        })
        .onError(() => {
          this.onImgError();
        })
    }
  }
}
