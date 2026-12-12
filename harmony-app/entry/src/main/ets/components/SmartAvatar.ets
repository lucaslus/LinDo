import { fileUri } from '@kit.CoreFileKit';
import { EchImageCache } from '../core/network/EchImageCache';
import {
  DEFAULT_LIGHT_PALETTE,
  isSquareAvatarUser,
  LinDoPalette,
  normalizeAbsoluteLinuxDoUrl,
  resolveAvatarRingColor,
  resolveAvatarUrl
} from '../core/theme/LinDoPalette';

/**
 * 1:1 对齐 Android `SmartAvatarAndBadges.kt`：
 * - 通过 `EchImageCache` 走本地 ECH 代理异步加载头像，避免无 VPN 时超时空白；
 * - 精准复刻 LINUX DO 站点视觉规则：`neo` 10% 圆角方头像、官方蓝光晕（#00AEFF）、商家金光晕（#F5BF03）、Flair 角标与首字母兜底。
 */
@Component
export struct SmartAvatar {
  @Prop @Watch('reloadAssets') avatarTemplate: string = '';
  @Prop username: string = '';
  @Prop primaryGroupName: string = '';
  @Prop @Watch('reloadAssets') flairUrl: string = '';
  @Prop sizeVp: number = 38;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  onTap: () => void = () => {};

  @State private avatarLocalUri: string = '';
  @State private flairLocalUri: string = '';
  private avatarSeq: number = 0;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.reloadAssets();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.avatarSeq += 1;
  }

  private trySyncCachedUri(url: string): string {
    const cachedPath: string = EchImageCache.getCachedFilePath(url);
    if (cachedPath.length === 0) {
      return '';
    }
    try {
      return fileUri.getUriFromPath(cachedPath);
    } catch (_err) {
      return '';
    }
  }

  private isSystemBotAccount(): boolean {
    const lower: string = this.username.trim().toLowerCase();
    return lower.length === 0 || lower === 'system' || lower === 'linuxdo' || lower === 'linux_do' || lower === 'discobot';
  }

  private fallbackInitial(): string {
    const clean: string = this.username.trim();
    if (clean.length === 0) {
      return 'L';
    }
    return clean.charAt(0).toUpperCase();
  }

  private reloadAssets(): void {
    const seq: number = ++this.avatarSeq;
    const pixelTier: number = this.sizeVp <= 60 ? 144 : 288;
    const remoteAvatar: string = resolveAvatarUrl(this.avatarTemplate, pixelTier);
    const syncAvatar: string = remoteAvatar.length > 0 ? this.trySyncCachedUri(remoteAvatar) : '';
    this.avatarLocalUri = syncAvatar;
    if (remoteAvatar.length > 0 && syncAvatar.length === 0) {
      EchImageCache.resolveLocalUri(remoteAvatar).then((uri: string) => {
        if (!this.disposed && seq === this.avatarSeq && uri.length > 0) {
          this.avatarLocalUri = uri;
        }
      });
    }

    const rawFlair: string = this.flairUrl.trim();
    if (rawFlair.length > 0) {
      const absFlair: string = normalizeAbsoluteLinuxDoUrl(rawFlair);
      const syncFlair: string = (absFlair.startsWith('https://') || absFlair.startsWith('http://'))
        ? this.trySyncCachedUri(absFlair)
        : '';
      this.flairLocalUri = syncFlair;
      if (syncFlair.length === 0 && (absFlair.startsWith('https://') || absFlair.startsWith('http://'))) {
        EchImageCache.resolveLocalUri(absFlair).then((uri: string) => {
          if (!this.disposed && seq === this.avatarSeq && uri.length > 0) {
            this.flairLocalUri = uri;
          }
        });
      }
    } else {
      this.flairLocalUri = '';
    }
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

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Stack() {
        if (this.avatarLocalUri.length > 0) {
          Image(this.avatarLocalUri)
            .width(this.sizeVp)
            .height(this.sizeVp)
            .borderRadius(this.resolveAvatarRadius())
            .objectFit(ImageFit.Cover)
        } else if (this.isSystemBotAccount()) {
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

      if (this.flairLocalUri.length > 0 && this.sizeVp >= 28) {
        Image(this.flairLocalUri)
          .width(this.resolveFlairSize())
          .height(this.resolveFlairSize())
          .objectFit(ImageFit.Contain)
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
