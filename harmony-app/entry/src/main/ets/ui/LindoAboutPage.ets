import { LinDoCopy } from '../core/copy/LinDoCopy';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import {
  BackNavigationBridge,
  HARMONY_LIST_CACHED_COUNT,
  HARMONY_LIST_FLING_SPEED_LIMIT,
  HARMONY_LIST_FRICTION
} from './layout/LayoutMetrics';
import { LinDoIcon } from '../components/LinDoIcon';

class OpenSourceLibSpec {
  name: string;
  desc: string;
  license: string;
  url: string;

  constructor(name: string, desc: string, license: string, url: string = '') {
    this.name = name;
    this.desc = desc;
    this.license = license;
    this.url = url;
  }
}

const OPEN_SOURCE_LIBS: OpenSourceLibSpec[] = [
  new OpenSourceLibSpec('Lindo Cross-Platform Design System', 'LinDo Brand, Icons & Tokens', 'MIT License', 'https://github.com/lucaslus/LinDo'),
  new OpenSourceLibSpec('HarmonyOS ArkUI / ArkTS', 'Declarative Native UI Framework', 'Apache 2.0', 'https://developer.huawei.com/consumer/cn/doc/'),
  new OpenSourceLibSpec('ArkWeb Chromium Bridge', 'Same-Origin Discourse & Cloudflare Runtime', 'Apache 2.0', 'https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/web-component-overview'),
  new OpenSourceLibSpec('ECH Native TLS Gateway', 'Encrypted ClientHello / BoringSSL Tunnel', 'BSD-3-Clause', 'https://boringssl.googlesource.com/boringssl/'),
  new OpenSourceLibSpec('Discourse Open API', 'LINUX DO Community Protocol', 'GPL-2.0 / MIT', 'https://github.com/discourse/discourse'),
  new OpenSourceLibSpec('Font Awesome Free', 'Community Category & Badge Icons', 'CC BY 4.0', 'https://fontawesome.com/license/free'),
  new OpenSourceLibSpec('Lucide Icons', 'Clean Stroke Interface Iconography', 'ISC License', 'https://lucide.dev/license'),
  new OpenSourceLibSpec('Twemoji', 'Standard Emoji & Reaction Graphics', 'CC BY 4.0', 'https://github.com/jdecked/twemoji'),
  new OpenSourceLibSpec('One Dark & GitHub Light Palettes', '120Hz Code Syntax Highlighting Themes', 'MIT License', 'https://github.com/primer/primitives'),
  new OpenSourceLibSpec('Pangu Text Spacing', 'CJK-Latin Readability Rules', 'MIT License', 'https://github.com/vinta/pangu.js')
];

/**
 * 1:1 复刻 Android `LindoAboutPage`（76vp lindo_mark + `"Lindo"` + `"v1.1.57 (157)"` + 2.4s 7 次连击解锁彩蛋 + @jedilus + 可点击开源许可 URL）。
 */
@Component
export struct LindoAboutPage {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop topAvoidVp: number = 0;
  @Prop bottomAvoidVp: number = 0;
  @Prop hasUpdate: boolean = false;
  @Prop latestVersion: string = '';
  @Prop enableAnimations: boolean = true;

  onCheckUpdate: () => void = () => {};
  onOpenWebUrl: (url: string, title: string) => void = () => {};
  onInspectUser: (username: string) => void = () => {};
  onDebugUnlocked: () => void = () => {};
  onClose: () => void = () => {};
  onToast: (msg: string) => void = () => {};

  @State private showLicenses: boolean = false;
  @State private debugCountdownHint: string = '';
  private versionTapCount: number = 0;
  private lastVersionTapMs: number = 0;
  private hintResetTimerId: number = -1;
  private backInterceptorId: number = 0;

  aboutToAppear(): void {
    this.backInterceptorId = BackNavigationBridge.register((): boolean => {
      if (this.showLicenses) {
        this.showLicenses = false;
        return true;
      }
      return false;
    }, 10);
  }

  aboutToDisappear(): void {
    if (this.backInterceptorId > 0) {
      BackNavigationBridge.unregister(this.backInterceptorId);
      this.backInterceptorId = 0;
    }
    if (this.hintResetTimerId >= 0) {
      clearTimeout(this.hintResetTimerId);
      this.hintResetTimerId = -1;
    }
  }

  private hintTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -4 }))
      .animation({ duration: 160, curve: Curve.EaseOut });
  }

  private subViewTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut });
  }

  private handleVersionTap(): void {
    const now: number = Date.now();
    if (now - this.lastVersionTapMs > 2400) {
      this.versionTapCount = 0;
    }
    this.lastVersionTapMs = now;
    this.versionTapCount += 1;
    if (this.hintResetTimerId >= 0) {
      clearTimeout(this.hintResetTimerId);
      this.hintResetTimerId = -1;
    }
    if (this.versionTapCount >= 7) {
      this.versionTapCount = 0;
      this.debugCountdownHint = '';
      this.onDebugUnlocked();
      this.onToast('已激活高级诊断日志与开发者信息');
    } else if (this.versionTapCount >= 4) {
      const rem: number = 7 - this.versionTapCount;
      this.debugCountdownHint = '再点击 ' + rem.toString() + ' 次开启诊断日志';
      this.hintResetTimerId = setTimeout(() => {
        this.debugCountdownHint = '';
        this.versionTapCount = 0;
        this.hintResetTimerId = -1;
      }, 2400);
    }
  }

  build() {
    Column() {
      Row() {
        Stack({ alignContent: Alignment.Center }) {
          LinDoIcon({ name: 'ArrowLeft', sizeVp: 20, color: this.palette.inkPrimary })
        }
        .width(42)
        .height(42)
        .onClick(() => {
          if (this.showLicenses) {
            this.showLicenses = false;
          } else {
            this.onClose();
          }
        })

        Text(this.showLicenses ? '开源许可' : '关于 Lindo')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.inkPrimary)
          .layoutWeight(1)
          .margin({ left: 4 })
      }
      .width('100%')
      .height(52)
      .padding({ left: 8, right: 16 })
      .backgroundColor(this.palette.cardSurface)
      .border({ width: { bottom: 0.5 }, color: this.palette.hairline })

      if (this.showLicenses) {
        Column() {
          List() {
            ListItem() {
              Text('感谢这些开源项目。以下列出主要组件及其许可原文。')
                .fontSize(13)
                .lineHeight(20)
                .fontColor(this.palette.inkSecondary)
                .width('100%')
                .padding({ left: 16, right: 16, top: 16, bottom: 10 })
            }

            ForEach(OPEN_SOURCE_LIBS, (lib: OpenSourceLibSpec, idx: number) => {
              ListItem() {
                Column() {
                  Row({ space: 8 }) {
                    LinDoIcon({ name: 'Code', sizeVp: 18, color: this.palette.inkSecondary })
                    Column({ space: 2 }) {
                      Text(lib.name)
                        .fontSize(14.5)
                        .fontWeight(600)
                        .fontColor(this.palette.inkPrimary)
                      Text(lib.desc)
                        .fontSize(12.5)
                        .fontColor(this.palette.inkSecondary)
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    Text(lib.license)
                      .fontSize(11.5)
                      .fontColor(this.palette.activeChipText)
                      .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                      .borderRadius(8)
                      .backgroundColor(this.palette.activeChipBg)

                    if (lib.url.length > 0) {
                      LinDoIcon({ name: 'ChevronRight', sizeVp: 14, color: this.palette.inkTertiary })
                    }
                  }
                  .width('100%')
                  .padding({ left: 16, right: 16, top: 12, bottom: 12 })
                  .alignItems(VerticalAlign.Center)
                  .onClick(() => {
                    if (lib.url.length > 0) {
                      this.onOpenWebUrl(lib.url, lib.name);
                    }
                  })

                  if (idx < OPEN_SOURCE_LIBS.length - 1) {
                    Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 46, right: 16 })
                  }
                }
              }
            }, (lib: OpenSourceLibSpec) => lib.name)

            ListItem() {
              Text('Font Awesome 图标 © Fonticons, Inc.；社区徽章矢量由原始图标转换。')
                .fontSize(12)
                .lineHeight(18)
                .fontColor(this.palette.inkTertiary)
                .width('100%')
                .padding({ left: 16, right: 16, top: 14, bottom: 24 + this.bottomAvoidVp })
            }
          }
          .width('100%')
          .constraintSize({ maxWidth: 600 })
          .layoutWeight(1)
          .friction(HARMONY_LIST_FRICTION)
          .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
          .cachedCount(HARMONY_LIST_CACHED_COUNT)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        }
        .layoutWeight(1)
        .width('100%')
        .alignItems(HorizontalAlign.Center)
        .transition(this.subViewTransition())
      } else {
        Scroll() {
          Column({ space: 0 }) {
            Column({ space: 10 }) {
              Image($r('app.media.lindo_mark'))
                .width(76)
                .height(76)
                .objectFit(ImageFit.Contain)
                .onClick(() => {
                  this.handleVersionTap();
                })

              Text(LinDoCopy.APP_NAME)
                .fontSize(24)
                .fontWeight(600)
                .fontColor(this.palette.inkPrimary)
                .onClick(() => {
                  this.handleVersionTap();
                })

              Text(LinDoCopy.VERSION_LABEL + ' (' + LinDoCopy.BUILD_NUMBER.toString() + ')')
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.inkTertiary)
                .padding({ left: 12, right: 12, top: 4, bottom: 4 })
                .borderRadius(12)
                .backgroundColor(this.palette.subtleSurface)
                .onClick(() => {
                  this.handleVersionTap();
                })

              if (this.debugCountdownHint.length > 0) {
                Text(this.debugCountdownHint)
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.activeChipText)
                  .transition(this.hintTransition())
              }

              Text(LinDoCopy.ABOUT_MOTTO_FULL)
                .fontSize(13)
                .lineHeight(19)
                .fontColor(this.palette.inkSecondary)
                .textAlign(TextAlign.Center)
                .padding({ left: 24, right: 24 })

              Text('问题与建议反馈：请站内搜索 @jedilus 进行私信，或在 GitHub 提交 Issue')
                .fontSize(12.5)
                .lineHeight(19)
                .fontColor(this.palette.inkSecondary)
                .textAlign(TextAlign.Center)
                .constraintSize({ maxWidth: 360 })
                .padding({ left: 24, right: 24 })

              Row({ space: 4 }) {
                Text('Maintained by')
                  .fontSize(12.5)
                  .fontColor(this.palette.inkTertiary)
                Text('@jedilus')
                  .fontSize(12.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.accent)
                  .onClick(() => {
                    this.onInspectUser('jedilus');
                  })
              }
              .padding({ top: 2 })
              .alignItems(VerticalAlign.Center)
            }
            .width('100%')
            .padding({ top: 34, bottom: 28 })
            .alignItems(HorizontalAlign.Center)

            Divider().color(this.palette.hairline).strokeWidth(0.5)

            Row({ space: 12 }) {
              LinDoIcon({ name: 'Download', sizeVp: 20, color: this.hasUpdate ? this.palette.brandGold : this.palette.inkSecondary })
              Text('检查更新')
                .fontSize(15.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.inkPrimary)
                .layoutWeight(1)
              if (this.hasUpdate && this.latestVersion.length > 0) {
                Text('发现 v' + this.latestVersion)
                  .fontSize(12.5)
                  .fontWeight(600)
                  .fontColor(this.palette.brandGold)
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(8)
                  .backgroundColor(withHexAlpha(this.palette.brandGold, '18'))
              }
              LinDoIcon({ name: 'ChevronRight', sizeVp: 16, color: this.palette.inkTertiary })
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 14, bottom: 14 })
            .onClick(() => {
              this.onCheckUpdate();
            })

            Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 50, right: 16 })

            Row({ space: 12 }) {
              LinDoIcon({ name: 'Globe', sizeVp: 20, color: this.palette.inkSecondary })
              Text('项目主页')
                .fontSize(15.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.inkPrimary)
                .layoutWeight(1)
              Text('GitHub')
                .fontSize(13.5)
                .fontColor(this.palette.inkTertiary)
              LinDoIcon({ name: 'ChevronRight', sizeVp: 16, color: this.palette.inkTertiary })
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 14, bottom: 14 })
            .onClick(() => {
              this.onOpenWebUrl('https://github.com/lucaslus/LinDo', 'Lindo 项目主页');
            })

            Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 50, right: 16 })

            Row({ space: 12 }) {
              LinDoIcon({ name: 'MessageCircle', sizeVp: 20, color: this.palette.inkSecondary })
              Text('GitHub Issues')
                .fontSize(15.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.inkPrimary)
                .layoutWeight(1)
              Text('问题反馈')
                .fontSize(13.5)
                .fontColor(this.palette.inkTertiary)
              LinDoIcon({ name: 'ChevronRight', sizeVp: 16, color: this.palette.inkTertiary })
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 14, bottom: 14 })
            .onClick(() => {
              this.onOpenWebUrl('https://github.com/lucaslus/LinDo/issues', '问题与建议反馈');
            })

            Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 50, right: 16 })

            Row({ space: 12 }) {
              LinDoIcon({ name: 'Code', sizeVp: 20, color: this.palette.inkSecondary })
              Text('开源许可')
                .fontSize(15.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.inkPrimary)
                .layoutWeight(1)
              Text(OPEN_SOURCE_LIBS.length.toString() + ' 项组件')
                .fontSize(13.5)
                .fontColor(this.palette.inkTertiary)
              LinDoIcon({ name: 'ChevronRight', sizeVp: 16, color: this.palette.inkTertiary })
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 14, bottom: 14 })
            .onClick(() => {
              this.showLicenses = true;
            })

            Divider().color(this.palette.hairline).strokeWidth(0.5)
          }
          .width('100%')
          .constraintSize({ maxWidth: 600 })
          .padding({ bottom: 24 + this.bottomAvoidVp })
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
        .friction(HARMONY_LIST_FRICTION)
        .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      }
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.topAvoidVp })
    .backgroundColor(this.palette.cardSurface)
  }
}
