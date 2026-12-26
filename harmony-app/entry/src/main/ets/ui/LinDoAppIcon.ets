import { bundleManager } from '@kit.AbilityKit';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { DiagnosticLogger } from '../core/diagnostics/DiagnosticLogger';
import { SessionStore } from '../core/storage/SessionStore';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import { HARMONY_LIST_FLING_SPEED_LIMIT, HARMONY_LIST_FRICTION } from './layout/LayoutMetrics';
import { LinDoIcon } from '../components/LinDoIcon';

export type AppIconArtworkKey =
  | 'lin_auto'
  | 'lin_amber'
  | 'lin_ceramic'
  | 'lin_sunset'
  | 'lin_champagne'
  | 'happy'
  | 'classic'
  | 'wink'
  | 'surprised'
  | 'sleepy'
  | 'official';
export type AppIconBgKey = 'system' | 'white' | 'black' | 'amber';

export function isBrandV4Artwork(key: AppIconArtworkKey): boolean {
  return key === 'lin_auto' ||
    key === 'lin_amber' ||
    key === 'lin_ceramic' ||
    key === 'lin_sunset' ||
    key === 'lin_champagne';
}

export class AppIconArtworkSpec {
  key: AppIconArtworkKey;
  label: string;
  allowAmberBg: boolean;

  constructor(key: AppIconArtworkKey, label: string, allowAmberBg: boolean = false) {
    this.key = key;
    this.label = label;
    this.allowAmberBg = allowAmberBg;
  }
}

export class AppIconBgSpec {
  key: AppIconBgKey;
  label: string;

  constructor(key: AppIconBgKey, label: string) {
    this.key = key;
    this.label = label;
  }
}

export const APP_ICON_ARTWORKS: AppIconArtworkSpec[] = [
  new AppIconArtworkSpec('lin_auto', 'Lin 自动', false),
  new AppIconArtworkSpec('lin_amber', '朝阳琥珀', false),
  new AppIconArtworkSpec('lin_ceramic', '曦白琉璃', false),
  new AppIconArtworkSpec('lin_sunset', '霞光暮金', false),
  new AppIconArtworkSpec('lin_champagne', '清朗香槟', false),
  new AppIconArtworkSpec('happy', '开心', false),
  new AppIconArtworkSpec('classic', '经典', true),
  new AppIconArtworkSpec('wink', '眨眼', false),
  new AppIconArtworkSpec('surprised', '惊讶', false),
  new AppIconArtworkSpec('sleepy', '困困', false),
  new AppIconArtworkSpec('official', 'LINUX DO', false)
];

export const APP_ICON_BGS: AppIconBgSpec[] = [
  new AppIconBgSpec('system', '跟随系统'),
  new AppIconBgSpec('white', '白底'),
  new AppIconBgSpec('black', '黑底'),
  new AppIconBgSpec('amber', '经典金底')
];

export function normalizeAppIconArtwork(raw: string): AppIconArtworkKey {
  if (
    raw === 'lin_auto' || raw === 'lin_amber' || raw === 'lin_ceramic' ||
    raw === 'lin_sunset' || raw === 'lin_champagne' ||
    raw === 'happy' || raw === 'classic' || raw === 'wink' ||
    raw === 'surprised' || raw === 'sleepy' || raw === 'official'
  ) {
    return raw;
  }
  return 'lin_auto';
}

export function normalizeAppIconBg(raw: string, artwork: AppIconArtworkKey): AppIconBgKey {
  if (isBrandV4Artwork(artwork)) {
    return 'system';
  }
  if (raw === 'white' || raw === 'black' || raw === 'system') {
    return raw;
  }
  if (raw === 'amber' && artwork === 'classic') {
    return 'amber';
  }
  return 'system';
}

export function resolveIconTileBgHex(bg: AppIconBgKey, systemDark: boolean): string {
  if (bg === 'white') {
    return '#FFFFFF';
  }
  if (bg === 'black') {
    return '#121212';
  }
  if (bg === 'amber') {
    return '#F6B73C';
  }
  return systemDark ? '#121212' : '#FFFFFF';
}

export function resolveIconDisplayLabel(artwork: AppIconArtworkKey, bg: AppIconBgKey): string {
  let artLabel: string = 'Lin 自动';
  for (let i = 0; i < APP_ICON_ARTWORKS.length; i++) {
    if (APP_ICON_ARTWORKS[i].key === artwork) {
      artLabel = APP_ICON_ARTWORKS[i].label;
      break;
    }
  }
  if (isBrandV4Artwork(artwork)) {
    return artLabel;
  }
  let bgLabel: string = '跟随系统';
  for (let i = 0; i < APP_ICON_BGS.length; i++) {
    if (APP_ICON_BGS[i].key === bg) {
      bgLabel = APP_ICON_BGS[i].label;
      break;
    }
  }
  return artLabel + ' · ' + bgLabel;
}

/**
 * 纯图案层渲染器（5 款 Brand v4 Lin + 6 款既有 Lindo 图案）。
 */
@Component
export struct LinDoIconArtworkView {
  @Prop artwork: AppIconArtworkKey = 'lin_auto';
  @Prop sizeVp: number = 36;
  @Prop isDark: boolean = false;

  private exprResource(): Resource | null {
    if (this.artwork === 'happy') {
      return $r('app.media.mascot_expr_happy');
    }
    if (this.artwork === 'wink') {
      return $r('app.media.mascot_expr_wink');
    }
    if (this.artwork === 'surprised') {
      return $r('app.media.mascot_expr_surprised');
    }
    if (this.artwork === 'sleepy') {
      return $r('app.media.mascot_expr_sleepy');
    }
    return null;
  }

  private brandV4Resource(): Resource {
    if (this.artwork === 'lin_amber') {
      return $r('app.media.lindo_lin_amber');
    }
    if (this.artwork === 'lin_ceramic') {
      return $r('app.media.lindo_lin_ceramic');
    }
    if (this.artwork === 'lin_sunset') {
      return $r('app.media.lindo_lin_sunset');
    }
    if (this.artwork === 'lin_champagne') {
      return $r('app.media.lindo_lin_champagne');
    }
    return this.isDark ? $r('app.media.lindo_lin_amber') : $r('app.media.lindo_lin_ceramic');
  }

  build() {
    if (isBrandV4Artwork(this.artwork)) {
      Image(this.brandV4Resource())
        .width(this.sizeVp)
        .height(this.sizeVp)
        .borderRadius(this.sizeVp * 0.225)
        .objectFit(ImageFit.Contain)
    } else if (this.artwork === 'official') {
      Image($r('app.media.linuxdo_mark'))
        .width(this.sizeVp)
        .height(this.sizeVp)
        .objectFit(ImageFit.Contain)
    } else if (this.artwork === 'classic') {
      Image($r('app.media.lindo_mark'))
        .width(this.sizeVp)
        .height(this.sizeVp)
        .objectFit(ImageFit.Contain)
    } else {
      Stack({ alignContent: Alignment.Center }) {
        Image($r('app.media.lindo_mark'))
          .width(this.sizeVp)
          .height(this.sizeVp)
          .objectFit(ImageFit.Contain)
        if (this.exprResource() !== null) {
          Image(this.exprResource() as Resource)
            .width(this.sizeVp)
            .height(this.sizeVp)
            .objectFit(ImageFit.Contain)
        }
      }
      .width(this.sizeVp)
      .height(this.sizeVp)
    }
  }
}

/**
 * 25% 圆角桌面图标瓷砖（1:1 对齐 Android `LinDoLauncherIconTile`）。
 */
@Component
export struct LinDoLauncherIconTile {
  @Prop artwork: AppIconArtworkKey = 'lin_auto';
  @Prop bgKey: AppIconBgKey = 'system';
  @Prop sizeVp: number = 28;
  @Prop systemDark: boolean = false;

  private radiusVp(): number {
    return this.sizeVp * 0.25;
  }

  private padVp(): number {
    return this.sizeVp * 0.14;
  }

  build() {
    if (isBrandV4Artwork(this.artwork)) {
      Stack({ alignContent: Alignment.Center }) {
        LinDoIconArtworkView({
          artwork: this.artwork,
          sizeVp: this.sizeVp,
          isDark: this.systemDark
        })
      }
      .width(this.sizeVp)
      .height(this.sizeVp)
      .borderRadius(this.radiusVp())
      .clip(true)
    } else {
      Stack({ alignContent: Alignment.Center }) {
        LinDoIconArtworkView({
          artwork: this.artwork,
          sizeVp: Math.max(12, this.sizeVp - this.padVp() * 2),
          isDark: this.systemDark
        })
      }
      .width(this.sizeVp)
      .height(this.sizeVp)
      .borderRadius(this.radiusVp())
      .backgroundColor(resolveIconTileBgHex(normalizeAppIconBg(this.bgKey, this.artwork), this.systemDark))
      .border({ width: 0.5, color: '#1F000000' })
    }
  }
}

/**
 * 应用图标选择页（1:1 对齐 Android `LinDoAppIconPage`）。
 */
@Component
export struct LinDoAppIconPage {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop topAvoidVp: number = 0;
  @Prop bottomAvoidVp: number = 0;
  @Prop @Watch('onCurrentIconPropChanged') currentArtwork: AppIconArtworkKey = 'lin_auto';
  @Prop @Watch('onCurrentIconPropChanged') currentBg: AppIconBgKey = 'system';
  @Prop enableAnimations: boolean = true;
  onApplyIcon: (artwork: AppIconArtworkKey, bg: AppIconBgKey) => void = () => {};
  onClose: () => void = () => {};
  onToast: (msg: string) => void = () => {};

  @State private draftArtwork: AppIconArtworkKey = 'lin_auto';
  @State private draftBg: AppIconBgKey = 'system';
  @State private appliedBanner: string = '';
  @State private desktopIconName: string | undefined = undefined;
  @State private applying: boolean = false;
  private supportsDesktopIcons: boolean = deviceInfo.apiAvailable('26.0.0');
  @State private storedAnimationsEnabled: boolean = true;

  aboutToAppear(): void {
    this.storedAnimationsEnabled = SessionStore.loadPreferences().enableAnimations;
    this.syncDraftFromCurrent();
    if (this.supportsDesktopIcons) {
      this.applying = true;
      this.loadDesktopIcon().finally(() => {
        this.applying = false;
      });
    }
  }

  private async loadDesktopIcon(): Promise<void> {
    try {
      if (deviceInfo.apiAvailable('26.0.0')) {
        const icons = await bundleManager.getAlternateIcons();
        this.desktopIconName = icons.find((icon: bundleManager.AlternateIconInfo) => icon.enabled)?.iconName ?? '';
      }
    } catch (error) {
      DiagnosticLogger.warn('SYSTEM', 'DesktopIcon', 'Cannot read alternate icons: ' + (error as BusinessError).code);
    }
  }

  private desiredDesktopIcon(artwork: AppIconArtworkKey, bg: AppIconBgKey): string {
    if (artwork === 'lin_auto') {
      return '';
    }
    if (isBrandV4Artwork(artwork)) {
      return artwork;
    }
    return artwork + '_' + bg;
  }

  private animEnabled(): boolean {
    return this.enableAnimations;
  }

  private bannerTransition(): TransitionEffect {
    if (!this.animEnabled()) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -6 }))
        .animation({ duration: 170, curve: Curve.EaseOut }),
      TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -4 }))
        .animation({ duration: 120, curve: Curve.EaseIn })
    ).combine(TransitionEffect.IDENTITY);
  }

  private onCurrentIconPropChanged(): void {
    this.syncDraftFromCurrent();
  }

  private syncDraftFromCurrent(): void {
    this.draftArtwork = normalizeAppIconArtwork(this.currentArtwork);
    this.draftBg = normalizeAppIconBg(this.currentBg, this.draftArtwork);
  }

  private hasPendingChanges(): boolean {
    const curArt: AppIconArtworkKey = normalizeAppIconArtwork(this.currentArtwork);
    const curBg: AppIconBgKey = normalizeAppIconBg(this.currentBg, curArt);
    const nextBg: AppIconBgKey = normalizeAppIconBg(this.draftBg, this.draftArtwork);
    return this.draftArtwork !== curArt || nextBg !== curBg ||
      (this.supportsDesktopIcons && this.desktopIconName !== this.desiredDesktopIcon(this.draftArtwork, nextBg));
  }

  private rowArtworks(rowIndex: number): AppIconArtworkSpec[] {
    return APP_ICON_ARTWORKS.slice(rowIndex * 3, rowIndex * 3 + 3);
  }

  private isBgAllowed(bgKey: AppIconBgKey): boolean {
    return bgKey !== 'amber' || this.draftArtwork === 'classic';
  }

  private circleBgPreviewHex(bgKey: AppIconBgKey): string {
    return resolveIconTileBgHex(bgKey, this.palette.isDark);
  }

  private async handleApply(): Promise<void> {
    if (this.applying || !this.hasPendingChanges()) {
      return;
    }
    const art: AppIconArtworkKey = this.draftArtwork;
    const bg: AppIconBgKey = normalizeAppIconBg(this.draftBg, art);
    this.applying = true;
    if (deviceInfo.apiAvailable('26.0.0')) {
      const desired: string = this.desiredDesktopIcon(art, bg);
      try {
        if (this.desktopIconName !== desired) {
          try {
            await bundleManager.setAlternateIcon(desired);
          } catch (error) {
            // Clearing an already-default launcher icon is idempotent.
            const code: number = (error as BusinessError).code;
            if (desired !== '' || code !== 17700309) {
              DiagnosticLogger.warn('SYSTEM', 'DesktopIcon', 'Cannot set alternate icon: ' + code);
              this.onToast('桌面图标切换失败，请重试');
              return;
            }
          }
          await this.loadDesktopIcon();
          if (this.desktopIconName !== desired) {
            this.onToast('系统暂未确认桌面图标切换，请重试');
            return;
          }
        }
        this.onApplyIcon(art, bg);
        this.appliedBanner = '已更新桌面和应用内图标。';
        this.onToast('已更新桌面图标');
      } finally {
        this.applying = false;
      }
      return;
    }
    this.onApplyIcon(art, bg);
    this.appliedBanner = '已更新应用内图标。';
    this.onToast('已更新应用内图标');
    this.applying = false;
  }

  build() {
    Column() {
      // 顶栏
      Row() {
        Button() {
          LinDoIcon({ name: 'ArrowLeft', sizeVp: 20, color: this.palette.inkPrimary })
        }
        .width(42)
        .height(42)
        .borderRadius(21)
        .backgroundColor(Color.Transparent)
        .onClick(() => {
          this.onClose();
        })

        Text('应用图标')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.inkPrimary)
          .layoutWeight(1)
          .margin({ left: 6 })

        Button('应用')
          .height(34)
          .fontSize(13.5)
          .fontWeight(600)
          .fontColor(this.hasPendingChanges() ? this.palette.onAccent : this.palette.inkTertiary)
          .backgroundColor(this.hasPendingChanges() ? this.palette.accent : this.palette.subtleSurface)
          .borderRadius(17)
          .padding({ left: 14, right: 14 })
          .enabled(this.hasPendingChanges() && !this.applying)
          .onClick(() => {
            this.handleApply();
          })
      }
      .width('100%')
      .height(52)
      .padding({ left: 8, right: 14 })
      .backgroundColor(this.palette.cardSurface)
      .border({ width: { bottom: 0.5 }, color: this.palette.hairline })

      Scroll() {
        Column({ space: 18 }) {
          if (!this.supportsDesktopIcons) {
            Text('此系统版本仅支持更换应用内图标。')
              .fontSize(13)
              .fontColor(this.palette.inkSecondary)
              .width('100%')
          }

          if (this.appliedBanner.length > 0) {
            Row({ space: 8 }) {
              LinDoIcon({ name: 'Check', sizeVp: 14, color: this.palette.brandGold })
              Text(this.appliedBanner)
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .lineHeight(18)
                .fontColor(this.palette.brandGold)
                .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(10)
            .backgroundColor(this.palette.activeChipBg)
            .border({ width: 0.5, color: withHexAlpha(this.palette.brandGold, '47') })
            .alignItems(VerticalAlign.Top)
            .transition(this.bannerTransition())
          }

          // 大号实时预览区
          Column({ space: 10 }) {
            LinDoLauncherIconTile({
              artwork: this.draftArtwork,
              bgKey: this.draftBg,
              sizeVp: 96,
              systemDark: this.palette.isDark
            })
            Text(resolveIconDisplayLabel(this.draftArtwork, this.draftBg))
              .fontSize(13.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.inkSecondary)
          }
          .width('100%')
          .padding({ top: 22, bottom: 18 })
          .alignItems(HorizontalAlign.Center)
          .backgroundColor(this.palette.subtleSurface)
          .borderRadius(16)

          // 3x2 表情 / 图案网格
          Column({ space: 10 }) {
            Text('图案')
              .fontSize(15)
              .fontWeight(600)
              .fontColor(this.palette.inkPrimary)
              .width('100%')

            ForEach([0, 1, 2, 3], (rowIdx: number) => {
              Row({ space: 8 }) {
                ForEach(this.rowArtworks(rowIdx), (spec: AppIconArtworkSpec) => {
                  Column({ space: 7 }) {
                    Stack({ alignContent: Alignment.Center }) {
                      LinDoLauncherIconTile({
                        artwork: spec.key,
                        bgKey: this.draftBg,
                        sizeVp: 58,
                        systemDark: this.palette.isDark
                      })
                    }
                    .width(66)
                    .height(66)
                    .borderRadius(16)
                    .border({
                      width: this.draftArtwork === spec.key ? 1.5 : 0,
                      color: this.draftArtwork === spec.key ? this.palette.accent : Color.Transparent
                    })
                    .backgroundColor(
                      this.draftArtwork === spec.key
                        ? withHexAlpha(this.palette.accent, '12')
                        : Color.Transparent
                    )
                    .animation(this.animEnabled() ? { duration: 160, curve: Curve.EaseOut } : { duration: 0 })

                    Text(spec.label)
                      .fontSize(13)
                      .fontWeight(this.draftArtwork === spec.key ? 600 : FontWeight.Normal)
                      .fontColor(this.draftArtwork === spec.key ? this.palette.inkPrimary : this.palette.inkSecondary)
                  }
                  .layoutWeight(1)
                  .padding({ top: 8, bottom: 8 })
                  .borderRadius(12)
                  .alignItems(HorizontalAlign.Center)
                  .onClick(() => {
                    if (this.applying) {
                      return;
                    }
                    this.draftArtwork = spec.key;
                    this.draftBg = normalizeAppIconBg(this.draftBg, spec.key);
                    this.appliedBanner = '';
                  })
                }, (spec: AppIconArtworkSpec) => spec.key)
                if (this.rowArtworks(rowIdx).length === 2) {
                  Column().layoutWeight(1)
                } else if (this.rowArtworks(rowIdx).length === 1) {
                  Column().layoutWeight(1)
                  Column().layoutWeight(1)
                }
              }
              .width('100%')
            }, (rowIdx: number) => rowIdx.toString())
          }

          // 底色选项（仅经典/零度娘/LINUX DO 图标展示底色；Brand v4 Lin 已内置完整渐变底板）
          if (!isBrandV4Artwork(this.draftArtwork)) {
          Column({ space: 10 }) {
            Text('底色')
              .fontSize(15)
              .fontWeight(600)
              .fontColor(this.palette.inkPrimary)
              .width('100%')

            Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
              ForEach(APP_ICON_BGS, (bgSpec: AppIconBgSpec) => {
                if (this.isBgAllowed(bgSpec.key)) {
                  Row({ space: 8 }) {
                    Stack({ alignContent: Alignment.Center }) {
                      if (bgSpec.key === 'system') {
                        Row() {
                          Column().width(11).height(22).backgroundColor('#FFFFFF')
                          Column().width(11).height(22).backgroundColor('#121212')
                        }
                        .width(22)
                        .height(22)
                        .borderRadius(11)
                        .clip(true)
                        .border({ width: 1, color: withHexAlpha(this.palette.inkSecondary, '66') })
                      } else {
                        Row()
                          .width(22)
                          .height(22)
                          .borderRadius(11)
                          .backgroundColor(this.circleBgPreviewHex(bgSpec.key))
                          .border({ width: 1, color: withHexAlpha(this.palette.inkSecondary, '66') })
                      }
                    }
                    .width(32)
                    .height(32)
                    .borderRadius(16)
                    .border({
                      width: this.draftBg === bgSpec.key ? 2 : 0,
                      color: this.draftBg === bgSpec.key ? this.palette.accent : Color.Transparent
                    })

                    Text(bgSpec.label)
                      .fontSize(13)
                      .fontWeight(this.draftBg === bgSpec.key ? 600 : FontWeight.Normal)
                      .fontColor(this.draftBg === bgSpec.key ? this.palette.inkPrimary : this.palette.inkSecondary)
                  }
                  .height(48)
                  .padding({ left: 4, right: 12 })
                  .borderRadius(10)
                  .alignItems(VerticalAlign.Center)
                  .onClick(() => {
                    if (this.applying) {
                      return;
                    }
                    this.draftBg = bgSpec.key;
                    this.appliedBanner = '';
                  })
                }
              }, (bgSpec: AppIconBgSpec) => bgSpec.key)
            }
            .width('100%')
          }
          }

          if (this.appliedBanner.length === 0) {
            Text(this.supportsDesktopIcons ? '应用后同步更新手机桌面和 Lindo 内的图标。' : '应用后更新欢迎页和首页图标。')
              .fontSize(12)
              .lineHeight(17)
              .fontColor(this.palette.inkTertiary)
              .width('100%')
          }
        }
        .width('100%')
        .constraintSize({ maxWidth: 600 })
        .padding({ left: 20, right: 20, top: 18, bottom: 24 + this.bottomAvoidVp })
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.Top)
      .friction(HARMONY_LIST_FRICTION)
      .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.topAvoidVp })
    .backgroundColor(this.palette.cardSurface)
  }
}
