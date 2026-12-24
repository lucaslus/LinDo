import { common } from '@kit.AbilityKit';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { EchImageCache } from '../core/network/EchImageCache';
import { RichImageItem } from '../core/render/DiscourseRichParser';
import {
  APP_STORAGE_LEFT_AVOID_VP,
  APP_STORAGE_RIGHT_AVOID_VP,
  BackNavigationBridge
} from '../ui/layout/LayoutMetrics';
import { EchImage } from './EchImage';
import { LinDoIcon } from './LinDoIcon';
import { LinDoWaveDots } from '../ui/LinDoMascot';

/**
 * 1:1 对齐 Android `PostImageLightboxDialog`：
 * - 全屏黑底原图灯箱，支持双指捏合缩放（1.0~6.0x）、拖拽平移、双击 1.0x/2.5x 缩放切换、
 *   未缩放时左右滑动切图与下拉关闭，手势使用 Exclusive Tap 防止双击误触单击关闭；
 * - 优先展示高分原图 `resolvedFullUrl()`，加载期间底部垫预览图无缝过渡，失败自动回退预览图；
 * - 顶部栏展示页码、图片说明、缩放重置胶囊与关闭按钮；底部居中 22vp 玻璃工具条提供复制链接、保存相册与原图打开。
 */
@Component
export struct ImageLightboxOverlay {
  @Prop @Watch('onSourceChanged') images: RichImageItem[] = [];
  @Prop @Watch('onSourceChanged') initialIndex: number = 0;
  @Prop topAvoidVp: number = 0;
  @Prop bottomAvoidVp: number = 0;
  @Prop enableAnimations: boolean = true;
  @Prop lightweight: boolean = false;
  @StorageProp(APP_STORAGE_LEFT_AVOID_VP) private leftAvoidVp: number = 0;
  @StorageProp(APP_STORAGE_RIGHT_AVOID_VP) private rightAvoidVp: number = 0;
  onClose: () => void = () => {};
  onOpenExternal: (url: string) => void = () => {};
  onToast: (msg: string) => void = () => {};

  @State private currentIndex: number = 0;
  @State private scaleValue: number = 1.0;
  @State private pinchBaseScale: number = 1.0;
  @State private offsetX: number = 0;
  @State private offsetY: number = 0;
  @State private panBaseX: number = 0;
  @State private panBaseY: number = 0;
  @State private swipeDragX: number = 0;
  @State private dismissDragY: number = 0;
  @State private containerWidthVp: number = 360;
  @State private containerHeightVp: number = 640;
  @State private copiedLink: boolean = false;
  @State private fullLoaded: boolean = false;
  @State private fullFailed: boolean = false;
  @State private previewFailed: boolean = false;
  @State private reloadNonce: number = 0;
  @State private savingImage: boolean = false;
  @State private saveToast: string = '';
  @State private showChrome: boolean = true;

  private panAxisMode: number = 0;
  private saveToastSeq: number = 0;
  private saveToastTimerId: number = -1;
  private copiedLinkTimerId: number = -1;
  private disposed: boolean = false;
  private backInterceptorId: number = -1;

  aboutToAppear(): void {
    this.disposed = false;
    this.syncInitialIndex();
    this.backInterceptorId = BackNavigationBridge.register((): boolean => {
      this.onClose();
      return true;
    }, 80);
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.saveToastSeq += 1;
    if (this.saveToastTimerId >= 0) {
      clearTimeout(this.saveToastTimerId);
      this.saveToastTimerId = -1;
    }
    if (this.copiedLinkTimerId >= 0) {
      clearTimeout(this.copiedLinkTimerId);
      this.copiedLinkTimerId = -1;
    }
    if (this.backInterceptorId > 0) {
      BackNavigationBridge.unregister(this.backInterceptorId);
      this.backInterceptorId = -1;
    }
  }

  private onSourceChanged(): void {
    this.syncInitialIndex();
  }

  private syncInitialIndex(): void {
    if (this.images.length === 0) {
      this.currentIndex = 0;
      this.resetTransform();
      return;
    }
    const safeIdx: number = Math.max(0, Math.min(this.images.length - 1, this.initialIndex));
    this.currentIndex = safeIdx;
    this.resetForNewSlide();
  }

  private clampOffsetX(raw: number): number {
    const maxX: number = Math.max(0, (this.containerWidthVp * (this.scaleValue - 1.0)) / 2);
    return Math.max(-maxX, Math.min(maxX, raw));
  }

  private clampOffsetY(raw: number): number {
    const maxY: number = Math.max(0, (this.containerHeightVp * (this.scaleValue - 1.0)) / 2);
    return Math.max(-maxY, Math.min(maxY, raw));
  }

  private resetTransform(): void {
    this.scaleValue = 1.0;
    this.pinchBaseScale = 1.0;
    this.offsetX = 0;
    this.offsetY = 0;
    this.panBaseX = 0;
    this.panBaseY = 0;
    this.swipeDragX = 0;
    this.dismissDragY = 0;
    this.panAxisMode = 0;
    this.showChrome = true;
  }

  private resetForNewSlide(): void {
    this.resetTransform();
    this.fullLoaded = false;
    this.fullFailed = false;
    this.previewFailed = false;
    this.reloadNonce = 0;
    this.copiedLink = false;
    this.saveToast = '';
  }

  private retryCurrentImage(): void {
    const fullUrl: string = this.currentFullUrl();
    const previewUrl: string = this.currentPreviewUrl();
    if (fullUrl.length > 0) {
      EchImageCache.evictCachedUrl(fullUrl);
    }
    if (previewUrl.length > 0 && previewUrl !== fullUrl) {
      EchImageCache.evictCachedUrl(previewUrl);
    }
    this.fullLoaded = false;
    this.fullFailed = false;
    this.previewFailed = false;
    this.reloadNonce += 1;
  }

  private isCurrentImageUnavailable(): boolean {
    if (!this.fullFailed) {
      return false;
    }
    const previewUrl: string = this.currentPreviewUrl();
    return previewUrl.length === 0 || previewUrl === this.currentFullUrl() || this.previewFailed;
  }

  private stepSlide(delta: number): void {
    const next: number = this.currentIndex + delta;
    if (next < 0 || next >= this.images.length) {
      return;
    }
    this.currentIndex = next;
    this.resetForNewSlide();
  }

  private currentImage(): RichImageItem | null {
    if (this.images.length === 0 || this.currentIndex < 0 || this.currentIndex >= this.images.length) {
      return null;
    }
    return this.images[this.currentIndex];
  }

  private currentFullUrl(): string {
    const cur: RichImageItem | null = this.currentImage();
    if (cur === null) {
      return '';
    }
    return cur.resolvedFullUrl();
  }

  private currentPreviewUrl(): string {
    const cur: RichImageItem | null = this.currentImage();
    if (cur === null) {
      return '';
    }
    return cur.url.trim();
  }

  private currentCaption(): string {
    const cur: RichImageItem | null = this.currentImage();
    if (cur === null) {
      return '';
    }
    const caption: string = cur.alt.trim();
    return caption.toLowerCase() === 'image' ? '' : caption;
  }

  private showInlineSaveToast(msg: string): void {
    if (this.disposed) {
      return;
    }
    const seq: number = ++this.saveToastSeq;
    this.saveToast = msg;
    this.onToast(msg);
    if (this.saveToastTimerId >= 0) {
      clearTimeout(this.saveToastTimerId);
      this.saveToastTimerId = -1;
    }
    this.saveToastTimerId = setTimeout(() => {
      this.saveToastTimerId = -1;
      if (!this.disposed && seq === this.saveToastSeq) {
        this.saveToast = '';
      }
    }, 2200);
  }

  private copyCurrentUrl(): void {
    const url: string = this.currentFullUrl();
    if (url.length === 0) {
      return;
    }
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, url);
      pasteboard.getSystemPasteboard().setData(data).then(() => {
        if (this.disposed) {
          return;
        }
        this.copiedLink = true;
        this.showInlineSaveToast('已复制图片链接');
        if (this.copiedLinkTimerId >= 0) {
          clearTimeout(this.copiedLinkTimerId);
          this.copiedLinkTimerId = -1;
        }
        this.copiedLinkTimerId = setTimeout(() => {
          this.copiedLinkTimerId = -1;
          if (!this.disposed) {
            this.copiedLink = false;
          }
        }, 1800);
      });
    } catch (_err) {
      this.showInlineSaveToast('复制失败');
    }
  }

  private async saveCurrentImageToGallery(): Promise<void> {
    if (this.savingImage) {
      return;
    }
    const cur: RichImageItem | null = this.currentImage();
    if (cur === null) {
      return;
    }
    this.savingImage = true;
    const primaryUrl: string = cur.resolvedFullUrl();
    const previewUrl: string = cur.url.trim();
    let resolvedUrl: string = primaryUrl;
    await EchImageCache.resolveLocalUri(primaryUrl);
    if (this.disposed) {
      return;
    }
    let localPath: string = EchImageCache.getCachedDisplayFilePath(primaryUrl);
    if (localPath.length === 0 && previewUrl.length > 0 && previewUrl !== primaryUrl) {
      await EchImageCache.resolveLocalUri(previewUrl);
      if (this.disposed) {
        return;
      }
      localPath = EchImageCache.getCachedDisplayFilePath(previewUrl);
      resolvedUrl = previewUrl;
    }
    if (localPath.length === 0) {
      this.savingImage = false;
      this.showInlineSaveToast('图片尚未下载完成，请稍后重试');
      return;
    }
    let ext: string = EchImageCache.inferExtension(resolvedUrl);
    if (localPath.toLowerCase().endsWith('.png') && (ext === 'svg' || ext === 'img' || ext.length === 0)) {
      ext = 'png';
    } else if (ext === 'img' || ext.length === 0) {
      ext = 'jpg';
    }
    let srcFile: fileIo.File | null = null;
    let destFile: fileIo.File | null = null;
    try {
      const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const helper: photoAccessHelper.PhotoAccessHelper = photoAccessHelper.getPhotoAccessHelper(ctx);
      const destUri: string = await helper.createAsset(photoAccessHelper.PhotoType.IMAGE, ext);
      srcFile = fileIo.openSync(localPath, fileIo.OpenMode.READ_ONLY);
      destFile = fileIo.openSync(destUri, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE);
      fileIo.copyFileSync(srcFile.fd, destFile.fd);
      this.savingImage = false;
      this.showInlineSaveToast('已保存到相册');
    } catch (err) {
      this.savingImage = false;
      const bErr: BusinessError = err as BusinessError;
      this.showInlineSaveToast('保存图片失败 (' + (bErr.code ?? -1).toString() + ')');
    } finally {
      if (srcFile !== null) {
        try {
          fileIo.closeSync(srcFile);
        } catch (_closeErr) {
          // ignore
        }
      }
      if (destFile !== null) {
        try {
          fileIo.closeSync(destFile);
        } catch (_closeErr) {
          // ignore
        }
      }
    }
  }

  private openCurrentExternal(): void {
    const url: string = this.currentFullUrl();
    if (url.length > 0) {
      this.onOpenExternal(url);
    }
  }

  private backdropColorHex(): string {
    const dragFrac: number = Math.max(0, Math.min(1, this.dismissDragY / 360));
    const alpha: number = Math.max(0.28, 0.92 * (1 - dragFrac));
    const alphaByte: number = Math.max(0, Math.min(255, Math.round(alpha * 255)));
    const hex: string = alphaByte.toString(16).toUpperCase().padStart(2, '0');
    return '#' + hex + '000000';
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // 图片展示与手势画布
      Stack({ alignContent: Alignment.Center }) {
        if (this.currentImage() !== null) {
          if (!this.fullLoaded && this.currentPreviewUrl().length > 0 && this.currentPreviewUrl() !== this.currentFullUrl()) {
            EchImage({
              url: this.currentPreviewUrl(),
              imgWidth: '100%',
              imgHeight: '100%',
              fit: ImageFit.Contain,
              placeholderBg: '#00000000',
              reloadNonce: this.reloadNonce,
              onLoadSuccess: () => {
                this.previewFailed = false;
              },
              onLoadFailed: () => {
                this.previewFailed = true;
              }
            })
              .padding({
                left: 8 + this.leftAvoidVp,
                right: 8 + this.rightAvoidVp,
                top: this.topAvoidVp + 56,
                bottom: this.bottomAvoidVp + 68
              })
              .scale({ x: this.scaleValue, y: this.scaleValue })
              .translate({
                x: this.scaleValue > 1.05 ? this.offsetX : this.swipeDragX,
                y: this.scaleValue > 1.05 ? this.offsetY : this.dismissDragY
              })
          }

          EchImage({
            url: this.currentFullUrl(),
            fallbackUrl: this.currentPreviewUrl(),
            imgWidth: '100%',
            imgHeight: '100%',
            fit: ImageFit.Contain,
            placeholderBg: '#00000000',
            showLoadingIcon: !this.fullLoaded && !this.fullFailed && this.currentPreviewUrl() === this.currentFullUrl(),
            loadingIconColor: '#99FFFFFF',
            reloadNonce: this.reloadNonce,
            allowDownsample: false,
            onLoadSuccess: () => {
              this.fullLoaded = true;
              this.fullFailed = false;
            },
            onLoadFailed: () => {
              this.fullFailed = true;
            }
          })
            .padding({
              left: 8 + this.leftAvoidVp,
              right: 8 + this.rightAvoidVp,
              top: this.topAvoidVp + 56,
              bottom: this.bottomAvoidVp + 68
            })
            .scale({ x: this.scaleValue, y: this.scaleValue })
            .translate({
              x: this.scaleValue > 1.05 ? this.offsetX : this.swipeDragX,
              y: this.scaleValue > 1.05 ? this.offsetY : this.dismissDragY
            })

          if (this.isCurrentImageUnavailable()) {
            Column({ space: 12 }) {
              LinDoIcon({ name: 'Image', sizeVp: 30, color: '#99FFFFFF' })
              Text('图片加载失败')
                .fontSize(13.5)
                .fontColor('#D9FFFFFF')
              Button('重试图片')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .backgroundColor('#38FFFFFF')
                .border({ width: 0.5, color: '#4DFFFFFF' })
                .borderRadius(999)
                .padding({ left: 16, right: 16, top: 7, bottom: 7 })
                .onClick(() => {
                  this.retryCurrentImage();
                })
            }
            .padding({ left: 22, right: 22, top: 18, bottom: 18 })
            .borderRadius(16)
            .backgroundColor('#B8111827')
            .border({ width: 0.5, color: '#2EFFFFFF' })
            .alignItems(HorizontalAlign.Center)
          }
        }
      }
      .width('100%')
      .height('100%')
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const w: number = Number(newArea.width);
        const h: number = Number(newArea.height);
        if (Number.isFinite(w) && w > 0) {
          this.containerWidthVp = w;
        }
        if (Number.isFinite(h) && h > 0) {
          this.containerHeightVp = h;
        }
        if (this.scaleValue > 1.02) {
          this.offsetX = this.clampOffsetX(this.offsetX);
          this.offsetY = this.clampOffsetY(this.offsetY);
        }
      })
      .gesture(
        GestureGroup(
          GestureMode.Parallel,
          PinchGesture({ fingers: 2 })
            .onActionStart(() => {
              this.pinchBaseScale = this.scaleValue;
            })
            .onActionUpdate((ev: GestureEvent) => {
              this.scaleValue = Math.max(1.0, Math.min(6.0, this.pinchBaseScale * ev.scale));
              if (this.scaleValue <= 1.02) {
                this.offsetX = 0;
                this.offsetY = 0;
              } else {
                this.offsetX = this.clampOffsetX(this.offsetX);
                this.offsetY = this.clampOffsetY(this.offsetY);
              }
            }),
          PanGesture({ fingers: 1, distance: 6 })
            .onActionStart(() => {
              this.panBaseX = this.offsetX;
              this.panBaseY = this.offsetY;
              this.panAxisMode = 0;
            })
            .onActionUpdate((ev: GestureEvent) => {
              if (this.scaleValue > 1.05) {
                this.offsetX = this.clampOffsetX(this.panBaseX + ev.offsetX);
                this.offsetY = this.clampOffsetY(this.panBaseY + ev.offsetY);
                return;
              }
              if (this.panAxisMode === 0) {
                if (Math.abs(ev.offsetX) > 12 || Math.abs(ev.offsetY) > 12) {
                  if (Math.abs(ev.offsetX) >= Math.abs(ev.offsetY) && this.images.length > 1) {
                    this.panAxisMode = 1;
                  } else if (ev.offsetY > 0) {
                    this.panAxisMode = 2;
                  }
                }
              }
              if (this.panAxisMode === 1) {
                const atStartEdge: boolean = this.currentIndex === 0 && ev.offsetX > 0;
                const atEndEdge: boolean = this.currentIndex >= this.images.length - 1 && ev.offsetX < 0;
                this.swipeDragX = (atStartEdge || atEndEdge) ? ev.offsetX * 0.28 : ev.offsetX;
              } else if (this.panAxisMode === 2) {
                this.dismissDragY = Math.max(0, ev.offsetY);
              }
            })
            .onActionEnd(() => {
              if (this.scaleValue > 1.05) {
                return;
              }
              if (this.panAxisMode === 1) {
                if (this.swipeDragX < -65 && this.currentIndex < this.images.length - 1) {
                  this.stepSlide(1);
                } else if (this.swipeDragX > 65 && this.currentIndex > 0) {
                  this.stepSlide(-1);
                } else {
                  if (this.enableAnimations) {
                    try {
                      this.getUIContext().animateTo({ duration: 180, curve: Curve.EaseOut }, () => {
                        this.swipeDragX = 0;
                      });
                    } catch (_err) {
                      this.swipeDragX = 0;
                    }
                  } else {
                    this.swipeDragX = 0;
                  }
                }
              } else if (this.panAxisMode === 2) {
                if (this.dismissDragY > 100) {
                  this.onClose();
                } else {
                  if (this.enableAnimations) {
                    try {
                      this.getUIContext().animateTo({ duration: 180, curve: Curve.EaseOut }, () => {
                        this.dismissDragY = 0;
                      });
                    } catch (_err) {
                      this.dismissDragY = 0;
                    }
                  } else {
                    this.dismissDragY = 0;
                  }
                }
              }
              this.panAxisMode = 0;
            }),
          GestureGroup(
            GestureMode.Exclusive,
            TapGesture({ count: 2 })
              .onAction(() => {
                if (this.enableAnimations) {
                  try {
                    this.getUIContext().animateTo({ duration: 200, curve: Curve.EaseOut }, () => {
                      if (this.scaleValue > 1.05) {
                        this.resetTransform();
                        this.showChrome = true;
                      } else {
                        this.scaleValue = 2.5;
                        this.offsetX = 0;
                        this.offsetY = 0;
                      }
                    });
                  } catch (_err) {
                    if (this.scaleValue > 1.05) {
                      this.resetTransform();
                      this.showChrome = true;
                    } else {
                      this.scaleValue = 2.5;
                      this.offsetX = 0;
                      this.offsetY = 0;
                    }
                  }
                } else if (this.scaleValue > 1.05) {
                  this.resetTransform();
                  this.showChrome = true;
                } else {
                  this.scaleValue = 2.5;
                  this.offsetX = 0;
                  this.offsetY = 0;
                }
              }),
            TapGesture({ count: 1 })
              .onAction(() => {
                if (this.scaleValue <= 1.05) {
                  this.onClose();
                } else {
                  this.showChrome = !this.showChrome;
                }
              })
          )
        )
      )

      // 顶部栏：多图页码 / 图片说明 / 缩放重置胶囊 / 关闭按钮
      Row({ space: 10 }) {
        if (this.images.length > 1) {
          Text((this.currentIndex + 1).toString() + ' / ' + this.images.length.toString())
            .fontSize(12.5)
            .fontWeight(600)
            .fontColor('#EBFFFFFF')
            .backgroundColor('#24FFFFFF')
            .borderRadius(14)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
        }

        if (this.currentCaption().length > 0) {
          Text(this.currentCaption())
            .fontSize(13)
            .fontColor('#D9FFFFFF')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        } else {
          Blank()
        }

        if (this.scaleValue > 1.02) {
          Text(Math.round(this.scaleValue * 100).toString() + '% · 重置 100%')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .backgroundColor('#2EFFFFFF')
            .borderRadius(14)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .onClick(() => {
              if (this.enableAnimations) {
                try {
                  this.getUIContext().animateTo({ duration: 180, curve: Curve.EaseOut }, () => {
                    this.resetTransform();
                    this.showChrome = true;
                  });
                } catch (_err) {
                  this.resetTransform();
                  this.showChrome = true;
                }
              } else {
                this.resetTransform();
                this.showChrome = true;
              }
            })
        }

        Button() {
          LinDoIcon({ name: 'Close', sizeVp: 18, color: '#FFFFFF' })
        }
        .type(ButtonType.Circle)
        .width(38)
        .height(38)
        .backgroundColor('#29FFFFFF')
        .onClick(() => {
          this.onClose();
        })
      }
      .width('100%')
      .padding({ left: 16 + this.leftAvoidVp, right: 16 + this.rightAvoidVp, top: this.topAvoidVp + 12, bottom: 12 })
      .alignItems(VerticalAlign.Center)
      .position({ x: 0, y: 0 })
      .opacity(this.showChrome ? 1.0 : 0.0)
      .hitTestBehavior(this.showChrome ? HitTestMode.Default : HitTestMode.None)
      .animation({ duration: this.enableAnimations ? 180 : 0, curve: Curve.EaseOut })

      // 多图左右切换箭头（独立定位避免 HitTestMode.Transparent 穿透误触关闭）
      if (this.images.length > 1 && this.currentIndex > 0) {
        Button() {
          LinDoIcon({ name: 'ArrowLeft', sizeVp: 20, color: '#FFFFFF' })
        }
        .type(ButtonType.Circle)
        .width(42)
        .height(42)
        .backgroundColor('#29FFFFFF')
        .position({ x: 14 + this.leftAvoidVp, y: '50%' })
        .markAnchor({ x: 0, y: 21 })
        .opacity(this.showChrome ? 1.0 : 0.0)
        .hitTestBehavior(this.showChrome ? HitTestMode.Default : HitTestMode.None)
        .animation({ duration: this.enableAnimations ? 180 : 0, curve: Curve.EaseOut })
        .onClick(() => {
          this.stepSlide(-1);
        })
      }

      if (this.images.length > 1 && this.currentIndex < this.images.length - 1) {
        Button() {
          LinDoIcon({ name: 'ArrowRight', sizeVp: 20, color: '#FFFFFF' })
        }
        .type(ButtonType.Circle)
        .width(42)
        .height(42)
        .backgroundColor('#29FFFFFF')
        .position({ x: '100%', y: '50%' })
        .markAnchor({ x: 56 + this.rightAvoidVp, y: 21 })
        .opacity(this.showChrome ? 1.0 : 0.0)
        .hitTestBehavior(this.showChrome ? HitTestMode.Default : HitTestMode.None)
        .animation({ duration: this.enableAnimations ? 180 : 0, curve: Curve.EaseOut })
        .onClick(() => {
          this.stepSlide(1);
        })
      }

      // 底部居中 22vp 玻璃工具条（复制链接 | 保存到相册 | 原图打开）
      Column({ space: 8 }) {
        if (this.saveToast.length > 0) {
          Text(this.saveToast)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .backgroundColor('#B8000000')
            .borderRadius(14)
            .padding({ left: 12, right: 12, top: 5, bottom: 5 })
            .transition(
              this.enableAnimations
                ? TransitionEffect.OPACITY
                  .combine(TransitionEffect.translate({ y: 6 }))
                  .animation({ duration: 160, curve: Curve.EaseOut })
                : TransitionEffect.IDENTITY.animation({ duration: 0 })
            )
        }

        Row({ space: 4 }) {
          Button() {
            LinDoIcon({
              name: this.copiedLink ? 'Check' : 'Link',
              sizeVp: 17,
              color: this.copiedLink ? '#F5C451' : '#FFFFFF'
            })
          }
          .type(ButtonType.Circle)
          .width(36)
          .height(36)
          .backgroundColor(Color.Transparent)
          .onClick(() => {
            this.copyCurrentUrl();
          })

          Column()
            .width(0.5)
            .height(16)
            .backgroundColor('#40FFFFFF')

          Stack({ alignContent: Alignment.Center }) {
            if (this.savingImage) {
              LinDoWaveDots({
                colorHex: '#FFFFFF',
                dotSizeVp: 3,
                enableAnimations: this.enableAnimations
              })
            } else {
              SaveButton({
                icon: SaveIconStyle.LINES,
                buttonType: ButtonType.Circle
              })
                .width(36)
                .height(36)
                .backgroundColor(Color.Transparent)
                .iconColor('#FFFFFF')
                .iconSize(17)
                .onClick((_event: ClickEvent, result: SaveButtonOnClickResult) => {
                  if (result === SaveButtonOnClickResult.SUCCESS) {
                    this.saveCurrentImageToGallery();
                  } else {
                    this.showInlineSaveToast('保存未授权');
                  }
                })
            }
          }
          .width(36)
          .height(36)
          .borderRadius(18)

          Column()
            .width(0.5)
            .height(16)
            .backgroundColor('#40FFFFFF')

          Button() {
            LinDoIcon({ name: 'ExternalLink', sizeVp: 16, color: '#FFFFFF' })
          }
          .type(ButtonType.Circle)
          .width(36)
          .height(36)
          .backgroundColor(Color.Transparent)
          .onClick(() => {
            this.openCurrentExternal();
          })
        }
        .padding({ left: 8, right: 8, top: 4, bottom: 4 })
        .borderRadius(22)
        .backgroundColor(this.lightweight ? '#222222' : '#24FFFFFF')
        .backgroundBlurStyle(this.lightweight ? BlurStyle.NONE : BlurStyle.Thin, { colorMode: ThemeColorMode.DARK })
        .border({ width: 0.5, color: '#2EFFFFFF' })
        .alignItems(VerticalAlign.Center)
      }
      .alignItems(HorizontalAlign.Center)
      .padding({ left: 16, right: 16, bottom: Math.max(16, this.bottomAvoidVp + 14) })
      .position({ x: '50%', y: '100%' })
      .markAnchor({ x: '50%', y: '100%' })
      .opacity(this.showChrome ? 1.0 : 0.0)
      .hitTestBehavior(this.showChrome ? HitTestMode.Default : HitTestMode.None)
      .animation({ duration: this.enableAnimations ? 180 : 0, curve: Curve.EaseOut })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.backdropColorHex())
    .transition(
      this.enableAnimations
        ? TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut })
        : TransitionEffect.IDENTITY.animation({ duration: 0 })
    )
  }
}
