import { pasteboard } from '@kit.BasicServicesKit';
import { LinDoCopy } from '../core/copy/LinDoCopy';
import { SessionStore } from '../core/storage/SessionStore';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import { UpdateCheckInfo } from '../core/update/AppUpdateManager';
import { HARMONY_LIST_FLING_SPEED_LIMIT, HARMONY_LIST_FRICTION } from './layout/LayoutMetrics';
import { LinDoIcon } from '../components/LinDoIcon';
import { LinDoWaveDots } from './LinDoMascot';

/**
 * 1:1 复刻 Android `LindoAppUpdateDialog`（340vp 紧凑版本对比 + `"暂不"` 记住提醒 + `"前往下载"`）。
 */
@Component
export struct LindoAppUpdateDialog {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop checking: boolean = false;
  @Prop info: UpdateCheckInfo | null = null;
  @Prop enableAnimations: boolean = true;

  onRecheck: () => void = () => {};
  onOpenPreview: () => void = () => {};
  onDownload: (url: string) => void = () => {};
  onSkipRelease: (tagName: string) => void = () => {};
  onClose: () => void = () => {};

  @State private storedAnimationsEnabled: boolean = true;
  @State private linkCopied: boolean = false;

  aboutToAppear(): void {
    this.storedAnimationsEnabled = SessionStore.loadPreferences().enableAnimations;
    this.linkCopied = false;
  }

  private copyFallbackDownloadLink(): void {
    const url: string = this.targetDownloadUrl();
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, url);
      pasteboard.getSystemPasteboard().setData(data).then(() => {
        this.linkCopied = true;
      }).catch(() => {
        this.linkCopied = false;
      });
    } catch (_err) {
      this.linkCopied = false;
    }
  }

  private animEnabled(): boolean {
    return this.enableAnimations && this.storedAnimationsEnabled;
  }

  private dialogCardTransition(): TransitionEffect {
    if (!this.animEnabled()) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.94, y: 0.94 }))
        .animation({ duration: 190, curve: Curve.FastOutSlowIn }),
      TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.96, y: 0.96 }))
        .animation({ duration: 145, curve: Curve.EaseIn })
    ).combine(TransitionEffect.IDENTITY);
  }

  private hasUpdate(): boolean {
    return this.info !== null && this.info.hasUpdate && this.info.errorMessage.trim().length === 0;
  }

  private hasError(): boolean {
    return this.info !== null && this.info.errorMessage.trim().length > 0;
  }

  private isPreview(): boolean {
    return this.info !== null && this.info.preview !== null;
  }

  private isBetaChannel(): boolean {
    return this.info !== null && this.info.isPrerelease;
  }

  private dialogTitle(): string {
    if (this.isPreview()) {
      if (this.hasError()) {
        return '测试版本检查失败';
      }
      return this.hasUpdate() ? '发现新测试版 ' + this.latestVersionLabel() : '鸿蒙邀请测试';
    }
    if (this.hasError()) {
      return this.isBetaChannel() ? 'Beta 版本检查失败' : '版本检查失败';
    }
    if (this.hasUpdate()) {
      return (this.isBetaChannel() ? '发现 Beta 测试版 ' : '发现新版本 ') + this.latestVersionLabel();
    }
    return this.isBetaChannel() ? 'Beta 测试通道' : '应用版本检查';
  }

  private latestVersionLabel(): string {
    if (this.info !== null && this.info.latestVersion.trim().length > 0) {
      return 'v' + this.info.latestVersion.trim().replace(/^v/i, '');
    }
    return LinDoCopy.VERSION_LABEL;
  }

  private notesList(): string[] {
    if (this.info !== null && this.info.notes.length > 0) {
      return this.info.notes;
    }
    return [];
  }

  private targetDownloadUrl(): string {
    if (this.info !== null && this.info.releaseUrl.trim().length > 0) {
      return this.info.releaseUrl.trim();
    }
    return 'https://github.com/lucaslus/LinDo/releases';
  }

  private subtitleText(): string {
    if (this.isPreview() && this.info !== null) {
      return '当前 v' + this.info.currentVersion.trim().replace(/^v/i, '') + ' · 华为应用尝鲜';
    }
    let base: string = '当前 ' + LinDoCopy.VERSION_LABEL;
    if (this.hasUpdate()) {
      base = base + ' · 最新 ' + this.latestVersionLabel();
    }
    if (this.info !== null && this.info.updatedAt.trim().length >= 10) {
      base = base + ' · ' + this.info.updatedAt.trim().slice(0, 10);
    }
    return base;
  }

  private hasHapDownload(): boolean {
    return this.info !== null && this.info.hasHapAsset;
  }

  private tagToSkip(): string {
    if (this.info !== null && this.info.tagName.trim().length > 0) {
      return this.info.tagName.trim();
    }
    return this.latestVersionLabel();
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .onClick(() => {
          this.onClose();
        })

      Column({ space: 14 }) {
        Row({ space: 10 }) {
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({
              name: this.hasUpdate() ? 'Download' : 'ShieldCheck',
              sizeVp: 19,
              color: this.hasUpdate() ? this.palette.brandGold : this.palette.accent
            })
          }
          .width(36)
          .height(36)
          .borderRadius(10)
          .backgroundColor(withHexAlpha(
            this.hasUpdate() ? this.palette.brandGold : this.palette.accent,
            this.palette.isDark ? '24' : '16'
          ))

          Column({ space: 3 }) {
            Text(this.dialogTitle())
              .fontSize(15)
              .fontWeight(600)
              .fontColor(this.palette.inkPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.subtitleText())
              .fontSize(12)
              .fontColor(this.palette.inkTertiary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'Close', sizeVp: 17, color: this.palette.inkSecondary })
          }
          .width(32)
          .height(32)
          .onClick(() => {
            this.onClose();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.checking) {
          Row({ space: 8 }) {
            LoadingProgress().width(18).height(18).color(this.palette.brandGold)
            Text('正在查询最新版本')
              .fontSize(13)
              .fontColor(this.palette.inkSecondary)
            LinDoWaveDots({
              colorHex: this.palette.inkSecondary,
              dotSizeVp: 3.5,
              enableAnimations: this.animEnabled()
            })
          }
          .width('100%')
          .padding({ top: 10, bottom: 10 })
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
        } else if (this.hasUpdate()) {
          Column({ space: 8 }) {
            Divider().color(this.palette.hairline).strokeWidth(0.5)
            if (this.notesList().length > 0) {
              Scroll() {
                Column({ space: 6 }) {
                  ForEach(this.notesList(), (note: string, idx: number) => {
                    Row({ space: 8 }) {
                      Row()
                        .width(4)
                        .height(4)
                        .borderRadius(2)
                        .backgroundColor(this.palette.inkTertiary)
                        .margin({ top: 7 })
                      Text(note)
                        .fontSize(13)
                        .lineHeight(19)
                        .fontColor(this.palette.inkSecondary)
                        .layoutWeight(1)
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Top)
                  }, (note: string, idx: number) => idx.toString() + '_' + note)
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
              }
              .constraintSize({ maxHeight: 156 })
              .flexShrink(1)
              .width('100%')
              .friction(HARMONY_LIST_FRICTION)
              .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
              .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
            } else if (this.isPreview()) {
              Text('已发布新的测试版本，可前往华为应用市场「应用尝鲜」查看并安装更新。')
                .fontSize(13)
                .lineHeight(19)
                .fontColor(this.palette.inkSecondary)
                .width('100%')
            } else {
              Text('已检测到新版本发布，建议前往 GitHub Releases 获取最新安装包。')
                .fontSize(13)
                .lineHeight(19)
                .fontColor(this.palette.inkSecondary)
                .width('100%')
            }
            Text(
              this.isPreview()
                ? '请使用加入测试的华为账号。若无法跳转，请在华为应用市场「应用尝鲜」中查找 Lindo。'
                : this.hasHapDownload()
                ? '前往 GitHub Release 下载新版未签名 .hap，保留原包名自签覆盖安装即可保留全部本地数据。'
                : '当前 Release 尚未附带鸿蒙 .hap 安装包，可先前往 GitHub 查看更新说明。'
            )
              .fontSize(11.5)
              .lineHeight(16.5)
              .fontColor(this.palette.inkTertiary)
              .width('100%')
          }
          .width('100%')
          .flexShrink(1)
        } else if (this.hasError()) {
          Column({ space: 8 }) {
            Row({ space: 8 }) {
              LinDoIcon({ name: 'AlertTriangle', sizeVp: 16, color: this.palette.dangerText })
              Text(this.info !== null ? this.info.errorMessage : '检查更新失败，请稍后重试')
                .fontSize(13)
                .lineHeight(18.5)
                .fontColor(this.palette.inkPrimary)
                .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (!this.isPreview()) {
              Row({ space: 14 }) {
                Text('使用浏览器下载安装包')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.brandGold)
                  .onClick(() => {
                    this.onDownload(this.targetDownloadUrl());
                  })

                Text(this.linkCopied ? '已复制下载链接' : '复制下载链接')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.inkSecondary)
                  .onClick(() => {
                    this.copyFallbackDownloadLink();
                  })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }
          }
          .width('100%')
          .padding(12)
          .borderRadius(12)
          .backgroundColor(this.palette.dangerBg)
          .alignItems(HorizontalAlign.Start)
        } else {
          Row({ space: 8 }) {
            LinDoIcon({ name: 'CheckCircleFilled', sizeVp: 16, color: '#10B981' })
            Text(
              this.isPreview()
                ? '暂时没有可用的测试版更新'
                : this.isBetaChannel()
                ? '暂无比当前更新的 Beta 测试版（' + LinDoCopy.VERSION_LABEL + '）'
                : '当前已经是最新版本（' + LinDoCopy.VERSION_LABEL + '）'
            )
              .fontSize(13.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.inkPrimary)
              .layoutWeight(1)
          }
          .width('100%')
          .padding(12)
          .borderRadius(12)
          .backgroundColor(this.palette.subtleSurface)
          .alignItems(VerticalAlign.Center)
        }

        Row({ space: 10 }) {
          if (this.hasUpdate() && !this.checking) {
            Button(this.isPreview() ? '跳过此版本' : this.isBetaChannel() ? '暂不体验' : '暂不')
              .type(ButtonType.Normal)
              .layoutWeight(1)
              .height(40)
              .padding({ left: 4, right: 4 })
              .borderRadius(10)
              .backgroundColor(this.palette.subtleSurface)
              .fontColor(this.palette.inkSecondary)
              .fontSize(13.5)
              .fontWeight(FontWeight.Medium)
              .onClick(() => {
                if (this.isBetaChannel()) {
                  this.onClose();
                } else {
                  this.onSkipRelease(this.tagToSkip());
                }
              })

            Button(this.isPreview() ? '前往应用尝鲜' : this.hasHapDownload() ? '下载更新' : '前往查看')
              .type(ButtonType.Normal)
              .layoutWeight(1)
              .height(40)
              .padding({ left: 4, right: 4 })
              .borderRadius(10)
              .backgroundColor(this.palette.publishBtnBg)
              .fontColor(this.palette.publishBtnContent)
              .fontSize(13.5)
              .fontWeight(600)
              .onClick(() => {
                if (this.isPreview()) {
                  this.onOpenPreview();
                } else {
                  this.onDownload(this.targetDownloadUrl());
                }
              })
          } else {
            Button('重新检查')
              .type(ButtonType.Normal)
              .layoutWeight(1)
              .height(40)
              .padding({ left: 4, right: 4 })
              .borderRadius(10)
              .backgroundColor(this.palette.subtleSurface)
              .fontColor(this.palette.inkSecondary)
              .fontSize(13.5)
              .fontWeight(FontWeight.Medium)
              .enabled(!this.checking)
              .onClick(() => {
                this.linkCopied = false;
                this.onRecheck();
              })

            Button('关闭')
              .type(ButtonType.Normal)
              .layoutWeight(1)
              .height(40)
              .padding({ left: 4, right: 4 })
              .borderRadius(10)
              .backgroundColor(this.palette.publishBtnBg)
              .fontColor(this.palette.publishBtnContent)
              .fontSize(13.5)
              .fontWeight(600)
              .onClick(() => {
                this.onClose();
              })
          }
        }
        .width('100%')
      }
      .width('calc(100% - 40vp)')
      .constraintSize({ maxWidth: 364, maxHeight: '88%' })
      .padding({ left: 16, right: 16, top: 14, bottom: 14 })
      .borderRadius(this.palette.isLightweight ? 4 : 16)
      .backgroundColor(this.palette.cardSurface)
      .border({ width: 0.5, color: this.palette.hairline })
      .shadow({ radius: 22, color: '#33000000', offsetX: 0, offsetY: 8 })
      .transition(this.dialogCardTransition())
    }
    .width('100%')
    .height('100%')
  }
}

/**
 * 1:1 复刻 Android 非阻塞底部新版本轻提示条（15 秒自动隐藏）。
 */
@Component
export struct LindoAppUpdateNotice {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop latestVersion: string = '';
  @Prop bottomOffsetVp: number = 96;
  onOpenDialog: () => void = () => {};
  onDismiss: () => void = () => {};

  build() {
    Row({ space: 8 }) {
      LinDoIcon({ name: 'Download', sizeVp: 17, color: this.palette.activeChipText })
      Text('发现新版本 v' + this.latestVersion.replace(/^v/i, ''))
        .fontSize(13)
        .fontWeight(600)
        .fontColor(this.palette.inkPrimary)
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text('查看')
        .fontSize(13)
        .fontWeight(600)
        .fontColor(this.palette.activeChipText)
        .padding({ left: 8, right: 8, top: 6, bottom: 6 })
        .onClick(() => {
          this.onOpenDialog();
        })
      Text('稍后')
        .fontSize(13)
        .fontColor(this.palette.inkSecondary)
        .padding({ left: 8, right: 8, top: 6, bottom: 6 })
        .onClick(() => {
          this.onDismiss();
        })
    }
    .constraintSize({ maxWidth: 380 })
    .margin({ left: 16, right: 16, bottom: this.bottomOffsetVp })
    .padding({ left: 14, right: 6, top: 8, bottom: 8 })
    .borderRadius(16)
    .backgroundColor(this.palette.cardSurface)
    .border({ width: 0.5, color: this.palette.hairline })
    .shadow({ radius: 14, color: '#24000000', offsetX: 0, offsetY: 4 })
    .alignItems(VerticalAlign.Center)
  }
}
