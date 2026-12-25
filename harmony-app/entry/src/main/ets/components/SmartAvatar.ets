import { DiscourseClient } from '../core/network/DiscourseClient';
import { APP_STORAGE_APP_IN_FOREGROUND } from '../entryability/EntryAbility';
import { APP_STORAGE_FEED_SCROLLING, APP_STORAGE_READER_SCROLLING } from '../ui/layout/LayoutMetrics';
import { EchImage } from './EchImage';
import {
  DEFAULT_LIGHT_PALETTE,
  HEAVY_EFFECTS_ENABLED_KEY,
  isSquareAvatarUser,
  LinDoPalette,
  normalizeAbsoluteLinuxDoUrl,
  resolveAvatarRingColor,
  resolveAvatarUrl
} from '../core/theme/LinDoPalette';

@Component
struct SmartAnimatedAvatarLayer {
  @Prop @Watch('resetMotion') animatedUrl: string = '';
  @Prop sizeVp: number = 38;
  @Prop radiusVp: number = 19;
  @Prop @Watch('syncMotionVisibility') visible: boolean = false;
  @Prop @Watch('syncMotionVisibility') scrollScope: 'none' | 'feed' | 'reader' = 'none';
  onMotionDecoded: (url: string) => void = () => {};
  onMotionCleared: () => void = () => {};

  @StorageProp(APP_STORAGE_APP_IN_FOREGROUND) @Watch('syncMotionVisibility') private foreground: boolean = true;
  @StorageProp(APP_STORAGE_FEED_SCROLLING) @Watch('syncMotionVisibility') private feedScrolling: boolean = false;
  @StorageProp(APP_STORAGE_READER_SCROLLING) @Watch('syncMotionVisibility') private readerScrolling: boolean = false;
  @State private decodedUrl: string = '';

  private isScrollPaused(): boolean {
    return (this.scrollScope === 'feed' && this.feedScrolling) ||
      (this.scrollScope === 'reader' && this.readerScrolling);
  }

  private activeUrl(): string {
    if (this.animatedUrl.length === 0 || !this.foreground || !this.visible || this.isScrollPaused()) {
      return '';
    }
    return this.animatedUrl;
  }

  private resetMotion(): void {
    this.decodedUrl = '';
    this.onMotionCleared();
  }

  private syncMotionVisibility(): void {
    if (this.activeUrl().length === 0 && this.decodedUrl.length > 0) {
      this.decodedUrl = '';
      this.onMotionCleared();
    }
  }

  build() {
    if (this.activeUrl().length > 0) {
      EchImage({
        url: this.activeUrl(),
        imgWidth: this.sizeVp,
        imgHeight: this.sizeVp,
        radiusVp: this.radiusVp,
        placeholderBg: '#00000000',
        allowRecoveryAutoResume: true,
        onLoadSuccess: () => {
          const cur: string = this.activeUrl();
          if (cur.length > 0) {
            this.decodedUrl = cur;
            this.onMotionDecoded(cur);
          }
        },
        onLoadFailed: () => {
          this.resetMotion();
        }
      })
        .opacity(this.decodedUrl.length > 0 && this.decodedUrl === this.activeUrl() ? 1 : 0)
    }
  }
}

/**
 * 1:1 对齐 Android `SmartAvatarAndBadges.kt`：
 * - 通过 `EchImageCache` 走本地 ECH 代理异步加载头像，避免无 VPN 时超时空白；
 * - 仅开启动态头像且处于展示状态时挂载 `SmartAnimatedAvatarLayer` 监听滚动暂停，静态头像 0 滚动订阅开销；
 * - 精准复刻 LINUX DO 站点视觉规则：`neo` 10% 圆角方头像、官方蓝光晕（#00AEFF）、商家金光晕（#F5BF03）、Flair 角标与首字母兜底。
 */
@Component
export struct SmartAvatar {
  @Prop @Watch('resetThumbnail') avatarTemplate: string = '';
  @Prop @Watch('resetMotion') animatedAvatar: string = '';
  @Prop @Watch('resetMotion') motionEnabled: boolean = true;
  @StorageProp(HEAVY_EFFECTS_ENABLED_KEY) @Watch('resetMotion') private heavyEffectsEnabled: boolean = false;
  @Prop scrollScope: 'none' | 'feed' | 'reader' = 'none';
  @StorageProp(APP_STORAGE_APP_IN_FOREGROUND) private foreground: boolean = true;
  @State private visible: boolean = false;
  @State private decodedStatic: string = '';
  @State private failedStatic: string = '';
  @State private decodedMotion: string = '';
  @State private resolvedTemplate: string = '';
  @Prop @Watch('resetThumbnail') username: string = '';
  @Prop primaryGroupName: string = '';
  @Prop flairUrl: string = '';
  @Prop @Watch('resetThumbnail') sizeVp: number = 38;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  onTap: () => void = () => {};

  aboutToAppear(): void {
    this.disposed = false;
    this.syncResolvedAvatar();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.lookupSeq += 1;
    if (this.lookupTimerId >= 0) {
      clearTimeout(this.lookupTimerId);
      this.lookupTimerId = -1;
    }
  }

  private avatarUrl(): string {
    const resolved: string = this.resolvedTemplate ? this.resolvedTemplate.trim() : '';
    const template: string = this.avatarTemplate.trim() || resolved || DiscourseClient.getCachedUserAvatar(this.username);
    return resolveAvatarUrl(template, this.sizeVp <= 60 ? 144 : 288);
  }

  private lookupSeq: number = 0;
  private lookupTimerId: number = -1;
  private disposed: boolean = false;

  private syncResolvedAvatar(): void {
    if (this.lookupTimerId >= 0) {
      clearTimeout(this.lookupTimerId);
      this.lookupTimerId = -1;
    }
    if (this.avatarTemplate.trim().length > 0) {
      if (this.resolvedTemplate) {
        this.resolvedTemplate = '';
      }
      return;
    }
    const cached: string = DiscourseClient.getCachedUserAvatar(this.username);
    if (cached.length > 0) {
      if (this.resolvedTemplate !== cached) {
        this.resolvedTemplate = cached;
      }
      return;
    }
    if (this.resolvedTemplate) {
      this.resolvedTemplate = '';
    }
    const clean: string = this.username.trim().replace(/^@+/, '').trim();
    const lower: string = clean.toLowerCase();
    if (clean.length === 0 || lower === 'system' || lower === 'linuxdo' || lower === 'linux_do' ||
      lower === 'discobot' || lower === 'l' || lower === '楼层' || lower.startsWith('user_')) {
      return;
    }
    // 延迟 220ms 再补拉缺失头像模板，避免首屏挂载或快速划过卡片时并发抢占前台开帖请求配额（LD-158）
    const seq: number = ++this.lookupSeq;
    this.lookupTimerId = setTimeout(() => {
      this.lookupTimerId = -1;
      if (this.disposed || seq !== this.lookupSeq) {
        return;
      }
      DiscourseClient.resolveUserAvatarTemplate(clean).then((tpl: string) => {
        if (!this.disposed && seq === this.lookupSeq && tpl.trim().length > 0) {
          this.resolvedTemplate = tpl.trim();
        }
      }).catch(() => {});
    }, 220);
  }

  private resetThumbnail(): void {
    this.failedStatic = '';
    this.resetMotion();
    this.syncResolvedAvatar();
    if (this.decodedStatic !== this.avatarUrl()) {
      this.decodedStatic = '';
    }
  }

  private resetMotion(): void {
    this.decodedMotion = '';
  }

  private motionUrl(): string {
    if (this.animatedAvatar.length === 0 || !this.motionEnabled || !this.heavyEffectsEnabled || !this.foreground || !this.visible || this.palette.isLightweight) {
      return '';
    }
    const thumbnail = this.avatarUrl();
    // A static failure must not strand users whose only usable image is animated.
    if (thumbnail && thumbnail !== this.decodedStatic && thumbnail !== this.failedStatic) {
      return '';
    }
    const url: string = normalizeAbsoluteLinuxDoUrl(this.animatedAvatar);
    return url !== thumbnail ? url : '';
  }

  private showingMotion(): boolean {
    return this.decodedMotion.length > 0 && this.decodedMotion === this.motionUrl();
  }

  private isSystemBotAccount(): boolean {
    const lower: string = this.username.trim().replace(/^@+/, '').trim().toLowerCase();
    return lower.length === 0 || lower === 'system' || lower === 'linuxdo' || lower === 'linux_do' || lower === 'discobot';
  }

  private fallbackInitial(): string {
    const clean: string = this.username.trim().replace(/^@+/, '').trim();
    if (clean.length === 0) {
      return 'L';
    }
    return clean.charAt(0).toUpperCase();
  }

  private isSquareAvatar(): boolean {
    return isSquareAvatarUser(this.username, this.avatarTemplate);
  }

  private resolveRingColor(): string {
    return resolveAvatarRingColor(this.username, this.primaryGroupName, this.avatarTemplate);
  }

  private resolveAvatarRadius(): number {
    return this.isSquareAvatar() ? Math.max(3, this.sizeVp * 0.10) : this.sizeVp / 2;
  }

  private resolveFlairSize(): number {
    if (this.sizeVp >= 68) {
      return 26;
    }
    if (this.sizeVp >= 50) {
      return 21;
    }
    if (this.sizeVp >= 38) {
      return 18;
    }
    return 15;
  }

  @Builder
  private fallbackAvatar() {
    if (this.isSystemBotAccount()) {
      Image($r('app.media.linuxdo_mark'))
        .width(this.sizeVp)
        .height(this.sizeVp)
        .borderRadius(this.resolveAvatarRadius())
        .objectFit(ImageFit.Cover)
    } else {
      Stack({ alignContent: Alignment.Center }) {
        Text(this.fallbackInitial())
          .fontSize(Math.max(11, Math.round(this.sizeVp * 0.42)))
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.inkSecondary)
          .maxLines(1)
      }
      .width(this.sizeVp)
      .height(this.sizeVp)
      .borderRadius(this.resolveAvatarRadius())
      .backgroundColor(this.palette.isDark ? '#242A36' : '#E7ECF2')
    }
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Stack() {
        if (!this.showingMotion() && (this.decodedStatic.length === 0 || this.decodedStatic !== this.avatarUrl())) {
          this.fallbackAvatar()
        }
        if (this.avatarUrl().length > 0) {
          EchImage({
            url: this.avatarUrl(),
            staticAvatar: true,
            imgWidth: this.sizeVp,
            imgHeight: this.sizeVp,
            radiusVp: this.resolveAvatarRadius(),
            placeholderBg: '#00000000',
            allowRecoveryAutoResume: true,
            onLoadSuccess: () => { this.decodedStatic = this.avatarUrl(); this.failedStatic = ''; },
            onLoadFailed: () => { this.decodedStatic = ''; this.failedStatic = this.avatarUrl(); }
          })
            .opacity(this.showingMotion() ? 0 : 1)
        }
        // The static layer stays mounted while motion is paused or decoding.
        if (this.motionUrl().length > 0) {
          SmartAnimatedAvatarLayer({
            animatedUrl: this.motionUrl(),
            sizeVp: this.sizeVp,
            radiusVp: this.resolveAvatarRadius(),
            visible: this.visible,
            scrollScope: this.scrollScope,
            onMotionDecoded: (url: string) => {
              this.decodedMotion = url;
            },
            onMotionCleared: () => {
              this.resetMotion();
            }
          })
        }
      }
      .onVisibleAreaChange([0], (visible: boolean) => {
        this.visible = visible;
        if (!visible) {
          this.resetMotion();
        }
      })
      .width(this.sizeVp)
      .height(this.sizeVp)
      .borderRadius(this.resolveAvatarRadius())
      .borderWidth(this.resolveRingColor().length > 0 ? 1 : 0.5)
      .borderColor(this.resolveRingColor().length > 0
        ? this.resolveRingColor()
        : (this.palette.isDark ? '#1AFFFFFF' : '#12000000'))
      .shadow(this.resolveRingColor().length > 0 ? {
        radius: 7,
        color: this.resolveRingColor() === '#00AEFF' ? '#5500AEFF' : '#55F5BF03',
        offsetX: 0,
        offsetY: 0
      } : { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 })

      if (this.flairUrl.trim().length > 0 && this.sizeVp >= 28) {
        EchImage({
          url: normalizeAbsoluteLinuxDoUrl(this.flairUrl),
          imgWidth: this.resolveFlairSize(),
          imgHeight: this.resolveFlairSize(),
          placeholderBg: '#00000000',
          allowRecoveryAutoResume: true,
          fit: ImageFit.Contain
        })
          .translate({ x: this.sizeVp >= 50 ? 3 : 4, y: 2 })
      }
    }
    .width(this.sizeVp)
    .height(this.sizeVp)
    .onClick(() => {
      this.onTap();
    })
  }
}
