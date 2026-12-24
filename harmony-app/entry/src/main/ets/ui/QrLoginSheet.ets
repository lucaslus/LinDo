import { pasteboard } from '@kit.BasicServicesKit';
import { inputMethod } from '@kit.IMEKit';
import { image } from '@kit.ImageKit';
import { generateBarcode, scanCore } from '@kit.ScanKit';
import { SessionStore } from '../core/storage/SessionStore';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import {
  APP_STORAGE_KEYBOARD_HEIGHT_VP,
  HARMONY_LIST_FLING_SPEED_LIMIT,
  HARMONY_LIST_FRICTION
} from './layout/LayoutMetrics';
import { LinDoIcon } from '../components/LinDoIcon';
import { SmartAvatar } from './components/SmartAvatarAndBadges';
import { LinDoWaveDots } from './LinDoMascot';

export type QrOverlayMode = 'generate' | 'scan';
export type QrScanSubTab = 'token' | 'album' | 'camera';

/**
 * 1:1 复刻 Android `QrLoginSheet`（全屏模态容器 + 生成端头像与有效期提示 + 固定 348vp 三栏切换卡片 + 粘贴剪贴板校验 + 内联安全验证恢复按钮）。
 */
@Component
export struct QrLoginSheet {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop topAvoidVp: number = 0;
  @Prop bottomAvoidVp: number = 0;
  @Prop isLoggedIn: boolean = false;
  @Prop currentUsername: string = '';
  @Prop currentAvatarTemplate: string = '';
  @Prop overlayMode: QrOverlayMode = 'scan';
  @Prop qrGenerating: boolean = false;
  @Prop @Watch('onGeneratedUriChanged') qrGeneratedUri: string = '';
  @Prop qrBusy: boolean = false;
  @Prop qrStatusMsg: string = '';
  @Prop qrInputText: string = '';
  @Prop needsVerify: boolean = false;
  @Prop enableAnimations: boolean = true;

  onChangeOverlayMode: (mode: QrOverlayMode) => void = () => {};
  onRegenerateQr: () => void = () => {};
  onCopyGeneratedUri: () => void = () => {};
  onChangeInputText: (val: string) => void = () => {};
  onRedeemInput: () => void = () => {};
  onScanCamera: () => void = () => {};
  onPickFromAlbum: () => void = () => {};
  onTriggerVerify: () => void = () => {};
  onClose: () => void = () => {};

  @State private scanSubTab: QrScanSubTab = 'token';
  @State private qrPixelMap: image.PixelMap | null = null;
  @State private renderErrorMsg: string = '';
  @State private localHintMsg: string = '';
  @State private copiedHint: boolean = false;
  @State private storedAnimationsEnabled: boolean = true;
  @StorageProp(APP_STORAGE_KEYBOARD_HEIGHT_VP) private keyboardHeightVp: number = 0;
  private copiedTimerId: number = -1;
  private renderSeq: number = 0;
  private disposed: boolean = false;

  private dismissKeyboard(): void {
    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch (_err) {
      // ignore
    }
    try {
      inputMethod.getController().stopInputSession().catch(() => {
        // ignore
      });
    } catch (_err) {
      // ignore
    }
  }

  aboutToAppear(): void {
    this.disposed = false;
    this.storedAnimationsEnabled = SessionStore.loadPreferences().enableAnimations;
    this.renderQrPixelMap();
  }

  private animEnabled(): boolean {
    return this.enableAnimations && this.storedAnimationsEnabled;
  }

  private noticeTransition(): TransitionEffect {
    if (!this.animEnabled()) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -4 }))
        .animation({ duration: 160, curve: Curve.EaseOut }),
      TransitionEffect.OPACITY.animation({ duration: 120, curve: Curve.EaseIn })
    ).combine(TransitionEffect.IDENTITY);
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.renderSeq += 1;
    this.releasePixelMap();
    this.dismissKeyboard();
    if (this.copiedTimerId >= 0) {
      clearTimeout(this.copiedTimerId);
      this.copiedTimerId = -1;
    }
  }

  private releasePixelMap(): void {
    const pm: image.PixelMap | null = this.qrPixelMap;
    this.qrPixelMap = null;
    if (pm !== null) {
      try {
        pm.release().catch(() => {
          // ignore
        });
      } catch (_err) {
        // ignore
      }
    }
  }

  private onGeneratedUriChanged(): void {
    this.copiedHint = false;
    this.renderQrPixelMap();
  }

  private async renderQrPixelMap(): Promise<void> {
    const seq: number = ++this.renderSeq;
    const uri: string = this.qrGeneratedUri.trim();
    if (uri.length === 0) {
      this.releasePixelMap();
      this.renderErrorMsg = '';
      return;
    }
    try {
      const opts: generateBarcode.CreateOptions = {
        scanType: scanCore.ScanType.QR_CODE,
        width: 480,
        height: 480,
        backgroundColor: 0xFFFFFF,
        pixelMapColor: 0x111827,
        margin: 2,
        level: generateBarcode.ErrorCorrectionLevel.LEVEL_M
      };
      const nextPm: image.PixelMap = await generateBarcode.createBarcode(uri, opts);
      if (this.disposed || seq !== this.renderSeq) {
        try {
          nextPm.release().catch(() => {
            // ignore
          });
        } catch (_releaseErr) {
          // ignore
        }
        return;
      }
      this.releasePixelMap();
      this.qrPixelMap = nextPm;
      this.renderErrorMsg = '';
    } catch (_err) {
      if (this.disposed || seq !== this.renderSeq) {
        return;
      }
      this.releasePixelMap();
      this.renderErrorMsg = '二维码图形生成失败，可使用下方口令直接登录';
    }
  }

  private effectiveStatusMsg(): string {
    if (this.localHintMsg.trim().length > 0) {
      return this.localHintMsg;
    }
    if (this.qrStatusMsg.trim().length > 0) {
      return this.qrStatusMsg;
    }
    return this.renderErrorMsg;
  }

  private isErrorStatus(): boolean {
    const msg: string = this.effectiveStatusMsg();
    if (msg.length === 0) {
      return false;
    }
    return msg.includes('失败') || msg.includes('无效') || msg.includes('不是有效') ||
      msg.includes('暂无') || msg.includes('过期') || msg.includes('错误') || msg.includes('验证');
  }

  private showInlineVerifyButton(): boolean {
    if (this.needsVerify) {
      return true;
    }
    const lower: string = this.qrStatusMsg.toLowerCase();
    return lower.includes('验证') || lower.includes('cloudflare') || lower.includes('challenge');
  }

  private handleCopyUri(): void {
    this.onCopyGeneratedUri();
    this.copiedHint = true;
    if (this.copiedTimerId >= 0) {
      clearTimeout(this.copiedTimerId);
    }
    this.copiedTimerId = setTimeout(() => {
      this.copiedHint = false;
      this.copiedTimerId = -1;
    }, 2200);
  }

  private async pasteFromClipboard(): Promise<void> {
    this.localHintMsg = '';
    try {
      const data: pasteboard.PasteData = await pasteboard.getSystemPasteboard().getData();
      const text: string = data.getPrimaryText().trim();
      if (text.length === 0) {
        this.localHintMsg = '剪贴板暂无登录口令，请手动粘贴';
        return;
      }
      this.onChangeInputText(text);
      if (!text.toLowerCase().startsWith('lindo://qr-login')) {
        this.localHintMsg = '已粘贴剪贴板内容，请确认是否为有效登录口令';
      }
    } catch (_err) {
      this.localHintMsg = '剪贴板暂无登录口令，请手动粘贴';
    }
  }

  build() {
    Column() {
      Row({ space: 6 }) {
        Stack({ alignContent: Alignment.Center }) {
          LinDoIcon({ name: 'ArrowLeft', sizeVp: 20, color: this.palette.inkPrimary })
        }
        .width(42)
        .height(42)
        .onClick(() => {
          this.dismissKeyboard();
          this.onClose();
        })

        Text(this.isLoggedIn ? '登录二维码' : '扫码 / 口令登录')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.inkPrimary)
          .layoutWeight(1)
      }
      .width('100%')
      .height(52 + this.topAvoidVp)
      .padding({ left: 8, right: 16, top: this.topAvoidVp })
      .backgroundColor(this.palette.cardSurface)
      .border({ width: { bottom: 0.5 }, color: this.palette.hairline })
      .alignItems(VerticalAlign.Center)

      Scroll() {
        Column({ space: 0 }) {
          if (this.isLoggedIn) {
            Row({ space: 3 }) {
              Row() {
                Text('生成登录码')
                  .fontSize(13.5)
                  .fontWeight(this.overlayMode === 'generate' ? 600 : FontWeight.Medium)
                  .fontColor(this.overlayMode === 'generate' ? this.palette.inkPrimary : this.palette.inkTertiary)
                  .maxLines(1)
              }
              .layoutWeight(1)
              .height(36)
              .borderRadius(9)
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .backgroundColor(this.overlayMode === 'generate' ? this.palette.cardSurface : Color.Transparent)
              .animation(this.animEnabled() ? { duration: 160, curve: Curve.EaseOut } : { duration: 0 })
              .onClick(() => {
                this.localHintMsg = '';
                this.onChangeOverlayMode('generate');
              })

              Row() {
                Text('扫码 / 口令')
                  .fontSize(13.5)
                  .fontWeight(this.overlayMode === 'scan' ? 600 : FontWeight.Medium)
                  .fontColor(this.overlayMode === 'scan' ? this.palette.inkPrimary : this.palette.inkTertiary)
                  .maxLines(1)
              }
              .layoutWeight(1)
              .height(36)
              .borderRadius(9)
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .backgroundColor(this.overlayMode === 'scan' ? this.palette.cardSurface : Color.Transparent)
              .animation(this.animEnabled() ? { duration: 160, curve: Curve.EaseOut } : { duration: 0 })
              .onClick(() => {
                this.localHintMsg = '';
                this.scanSubTab = 'token';
                this.onChangeOverlayMode('scan');
              })
            }
            .width('100%')
            .constraintSize({ maxWidth: 360 })
            .padding(3)
            .borderRadius(12)
            .backgroundColor(this.palette.subtleSurface)
            .border({ width: 0.5, color: this.palette.hairline })
            .margin({ bottom: 18 })
          }

          if (this.overlayMode === 'generate' && this.isLoggedIn) {
            Column({ space: 0 }) {
              if (this.currentUsername.trim().length > 0) {
                Row({ space: 8 }) {
                  SmartAvatar({
                    avatarTemplate: this.currentAvatarTemplate,
                    username: this.currentUsername,
                    sizeVp: 26,
                    palette: this.palette
                  })
                  Text('@' + this.currentUsername)
                    .fontSize(15)
                    .fontWeight(600)
                    .fontColor(this.palette.inkPrimary)
                }
                .alignItems(VerticalAlign.Center)
                .margin({ bottom: 8 })
              }

              Text('用另一台设备扫码，或复制口令登录。使用后自动失效，请勿分享给他人。')
                .fontSize(13)
                .lineHeight(19)
                .fontColor(this.palette.inkSecondary)
                .textAlign(TextAlign.Center)
                .constraintSize({ maxWidth: 360 })
                .margin({ bottom: 20 })

              Column() {
                if (this.qrGenerating) {
                  Column({ space: 10 }) {
                    LoadingProgress().width(28).height(28).color(this.palette.brandGold)
                    Row({ space: 4 }) {
                      Text('生成中')
                        .fontSize(12.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor('#4B5563')
                      LinDoWaveDots({
                        colorHex: '#4B5563',
                        dotSizeVp: 3.5,
                        enableAnimations: this.animEnabled()
                      })
                    }
                    .alignItems(VerticalAlign.Center)
                  }
                  .alignItems(HorizontalAlign.Center)
                } else if (this.qrPixelMap !== null) {
                  Image(this.qrPixelMap)
                    .width(208)
                    .height(208)
                    .objectFit(ImageFit.Contain)
                } else {
                  Column({ space: 8 }) {
                    LinDoIcon({ name: 'QrCode', sizeVp: 42, color: '#6B7280' })
                    if (!this.showInlineVerifyButton()) {
                      Text('点击下方按钮生成登录码')
                        .fontSize(12)
                        .fontColor('#6B7280')
                        .textAlign(TextAlign.Center)
                    }
                  }
                  .alignItems(HorizontalAlign.Center)
                }
              }
              .width(236)
              .height(236)
              .padding(14)
              .borderRadius(20)
              .backgroundColor('#FFFFFF')
              .border({ width: 1, color: this.palette.hairline })
              .justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Center)

              if (this.qrPixelMap !== null && !this.qrGenerating && !this.isErrorStatus()) {
                Text('约 10 分钟内有效')
                  .fontSize(12)
                  .fontColor(this.palette.inkTertiary)
                  .margin({ top: 10 })
              }

              if (this.effectiveStatusMsg().length > 0) {
                Text(this.effectiveStatusMsg())
                  .fontSize(13)
                  .lineHeight(19)
                  .fontColor(this.isErrorStatus() ? '#EF4444' : this.palette.inkSecondary)
                  .textAlign(TextAlign.Center)
                  .constraintSize({ maxWidth: 360 })
                  .margin({ top: 12 })
                  .transition(this.noticeTransition())
              }

              Column({ space: 10 }) {
                if (this.qrGeneratedUri.length > 0) {
                  Button() {
                    Row({ space: 7 }) {
                      LinDoIcon({
                        name: this.copiedHint ? 'Check' : 'Link',
                        sizeVp: 16,
                        color: this.copiedHint ? this.palette.brandGold : this.palette.inkPrimary
                      })
                      Text(this.copiedHint ? '已复制口令' : '复制登录口令')
                        .fontSize(14)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.copiedHint ? this.palette.brandGold : this.palette.inkPrimary)
                    }
                    .alignItems(VerticalAlign.Center)
                  }
                  .type(ButtonType.Normal)
                  .width('100%')
                  .height(48)
                  .borderRadius(12)
                  .backgroundColor(Color.Transparent)
                  .border({ width: 1, color: this.palette.hairline })
                  .enabled(!this.qrGenerating)
                  .onClick(() => {
                    this.handleCopyUri();
                  })
                }

                Button() {
                  Row({ space: 7 }) {
                    if (this.qrGenerating) {
                      LoadingProgress().width(16).height(16).color(this.palette.publishBtnContent)
                    } else {
                      LinDoIcon({
                        name: this.showInlineVerifyButton() ? 'ShieldCheck' : 'QrCode',
                        sizeVp: 16,
                        color: this.palette.publishBtnContent
                      })
                    }
                    Text(
                      this.qrGenerating
                        ? '生成中…'
                        : (this.showInlineVerifyButton()
                          ? '去验证'
                          : (this.qrGeneratedUri.length === 0 ? '生成登录码' : '重新生成'))
                    )
                      .fontSize(14.5)
                      .fontWeight(600)
                      .fontColor(this.palette.publishBtnContent)
                  }
                  .alignItems(VerticalAlign.Center)
                }
                .type(ButtonType.Normal)
                .width('100%')
                .height(48)
                .borderRadius(12)
                .backgroundColor(this.palette.publishBtnBg)
                .enabled(!this.qrGenerating)
                .onClick(() => {
                  if (this.showInlineVerifyButton()) {
                    this.onTriggerVerify();
                  } else {
                    this.onRegenerateQr();
                  }
                })
              }
              .width('100%')
              .constraintSize({ maxWidth: 360 })
              .margin({ top: 18 })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
          } else {
            Column({ space: 0 }) {
              // 3 路子标签：口令登录 | 从相册识图 | 扫码登录
              Row({ space: 3 }) {
                Row() {
                  Text('口令登录')
                    .fontSize(13)
                    .fontWeight(this.scanSubTab === 'token' ? 600 : FontWeight.Medium)
                    .fontColor(this.scanSubTab === 'token' ? this.palette.inkPrimary : this.palette.inkTertiary)
                    .maxLines(1)
                }
                .layoutWeight(1)
                .height(38)
                .borderRadius(9)
                .justifyContent(FlexAlign.Center)
                .alignItems(VerticalAlign.Center)
                .backgroundColor(this.scanSubTab === 'token' ? this.palette.cardSurface : Color.Transparent)
                .border({
                  width: this.scanSubTab === 'token' ? 0.5 : 0,
                  color: this.scanSubTab === 'token' ? this.palette.hairline : Color.Transparent
                })
                .animation(this.animEnabled() ? { duration: 160, curve: Curve.EaseOut } : { duration: 0 })
                .onClick(() => {
                  this.scanSubTab = 'token';
                  this.localHintMsg = '';
                })

                Row() {
                  Text('从相册识图')
                    .fontSize(13)
                    .fontWeight(this.scanSubTab === 'album' ? 600 : FontWeight.Medium)
                    .fontColor(this.scanSubTab === 'album' ? this.palette.inkPrimary : this.palette.inkTertiary)
                    .maxLines(1)
                }
                .layoutWeight(1)
                .height(38)
                .borderRadius(9)
                .justifyContent(FlexAlign.Center)
                .alignItems(VerticalAlign.Center)
                .backgroundColor(this.scanSubTab === 'album' ? this.palette.cardSurface : Color.Transparent)
                .border({
                  width: this.scanSubTab === 'album' ? 0.5 : 0,
                  color: this.scanSubTab === 'album' ? this.palette.hairline : Color.Transparent
                })
                .animation(this.animEnabled() ? { duration: 160, curve: Curve.EaseOut } : { duration: 0 })
                .onClick(() => {
                  this.scanSubTab = 'album';
                  this.localHintMsg = '';
                })

                Row() {
                  Text('扫码登录')
                    .fontSize(13)
                    .fontWeight(this.scanSubTab === 'camera' ? 600 : FontWeight.Medium)
                    .fontColor(this.scanSubTab === 'camera' ? this.palette.inkPrimary : this.palette.inkTertiary)
                    .maxLines(1)
                }
                .layoutWeight(1)
                .height(38)
                .borderRadius(9)
                .justifyContent(FlexAlign.Center)
                .alignItems(VerticalAlign.Center)
                .backgroundColor(this.scanSubTab === 'camera' ? this.palette.cardSurface : Color.Transparent)
                .border({
                  width: this.scanSubTab === 'camera' ? 0.5 : 0,
                  color: this.scanSubTab === 'camera' ? this.palette.hairline : Color.Transparent
                })
                .animation(this.animEnabled() ? { duration: 160, curve: Curve.EaseOut } : { duration: 0 })
                .onClick(() => {
                  this.scanSubTab = 'camera';
                  this.localHintMsg = '';
                })
              }
              .width('100%')
              .constraintSize({ maxWidth: 380 })
              .padding(3)
              .borderRadius(12)
              .backgroundColor(this.palette.subtleSurface)
              .border({ width: 0.5, color: this.palette.hairline })
              .margin({ bottom: 16 })

              // 固定 348vp 共享内容卡片（对齐 Android qr_redeem_content_card，切换 3 个子标签 0vp 高度跳变）
              Column() {
                if (this.scanSubTab === 'token') {
                  Column({ space: 0 }) {
                    Text('在已登录设备的「我的 → 登录二维码」复制口令，粘贴后即可登录。')
                      .fontSize(13)
                      .lineHeight(19)
                      .fontColor(this.palette.inkSecondary)
                      .textAlign(TextAlign.Center)
                      .width('100%')
                      .margin({ bottom: 12 })

                    TextArea({ text: this.qrInputText, placeholder: '粘贴 lindo://qr-login?... 登录口令' })
                      .width('100%')
                      .layoutWeight(1)
                      .fontSize(13)
                      .fontColor(this.palette.inkPrimary)
                      .placeholderColor(this.palette.inkTertiary)
                      .backgroundColor(this.palette.cardSurface)
                      .border({ width: 1, color: this.palette.hairline })
                      .borderRadius(12)
                      .onChange((val: string) => {
                        this.localHintMsg = '';
                        this.onChangeInputText(val);
                      })

                    Column({ space: 10 }) {
                      if (!this.qrBusy) {
                        PasteButton({
                          icon: PasteIconStyle.LINES,
                          text: PasteDescription.PASTE,
                          buttonType: ButtonType.Normal
                        })
                          .width('100%')
                          .height(46)
                          .borderRadius(12)
                          .backgroundColor(this.palette.cardSurface)
                          .borderStyle(BorderStyle.Solid)
                          .borderWidth(1)
                          .borderColor(this.palette.hairline)
                          .fontSize(14)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.palette.inkPrimary)
                          .iconSize(16)
                          .iconColor(this.palette.inkPrimary)
                          .textIconSpace(7)
                          .onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
                            if (result === PasteButtonOnClickResult.SUCCESS) {
                              this.pasteFromClipboard();
                            } else {
                              this.localHintMsg = '未获得剪贴板授权，请在输入框长按粘贴';
                            }
                          })
                      }

                      Button(this.qrBusy ? '正在登录...' : '确认登录')
                        .type(ButtonType.Normal)
                        .width('100%')
                        .height(46)
                        .borderRadius(12)
                        .backgroundColor(this.palette.publishBtnBg)
                        .fontColor(this.palette.publishBtnContent)
                        .fontSize(14.5)
                        .fontWeight(600)
                        .enabled(!this.qrBusy && this.qrInputText.trim().length > 0)
                        .onClick(() => {
                          this.dismissKeyboard();
                          this.localHintMsg = '';
                          this.onRedeemInput();
                        })
                    }
                    .width('100%')
                    .margin({ top: 12 })
                  }
                  .width('100%')
                  .height('100%')
                } else if (this.scanSubTab === 'album') {
                  Column({ space: 14 }) {
                    Column({ space: 8 }) {
                      if (this.qrBusy) {
                        LoadingProgress().width(28).height(28).color(this.palette.brandGold)
                        Row({ space: 4 }) {
                          Text('正在验证登录')
                            .fontSize(13)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.palette.inkSecondary)
                          LinDoWaveDots({
                            colorHex: this.palette.inkSecondary,
                            dotSizeVp: 3.5,
                            enableAnimations: this.animEnabled()
                          })
                        }
                        .alignItems(VerticalAlign.Center)
                      } else {
                        LinDoIcon({ name: 'Image', sizeVp: 40, color: this.palette.brandGold })
                        Text('从相册选择二维码截图')
                          .fontSize(15)
                          .fontWeight(600)
                          .fontColor(this.palette.inkPrimary)
                          .textAlign(TextAlign.Center)
                        Text('自动识别图片中的登录二维码并完成登录')
                          .fontSize(12.5)
                          .lineHeight(18)
                          .fontColor(this.palette.inkSecondary)
                          .textAlign(TextAlign.Center)
                      }
                    }
                    .width('100%')
                    .layoutWeight(1)
                    .padding({ left: 20, right: 20 })
                    .borderRadius(14)
                    .backgroundColor(this.palette.cardSurface)
                    .border({ width: 1, color: this.palette.hairline })
                    .justifyContent(FlexAlign.Center)
                    .alignItems(HorizontalAlign.Center)
                    .onClick(() => {
                      if (!this.qrBusy) {
                        this.localHintMsg = '';
                        this.onPickFromAlbum();
                      }
                    })

                    Button() {
                      Row({ space: 7 }) {
                        LinDoIcon({ name: 'Image', sizeVp: 16, color: this.palette.publishBtnContent })
                        Text(this.qrBusy ? '正在登录...' : '选择二维码图片')
                          .fontSize(14.5)
                          .fontWeight(600)
                          .fontColor(this.palette.publishBtnContent)
                      }
                      .alignItems(VerticalAlign.Center)
                    }
                    .type(ButtonType.Normal)
                    .width('100%')
                    .height(46)
                    .borderRadius(12)
                    .backgroundColor(this.palette.publishBtnBg)
                    .enabled(!this.qrBusy)
                    .onClick(() => {
                      this.localHintMsg = '';
                      this.onPickFromAlbum();
                    })
                  }
                  .width('100%')
                  .height('100%')
                } else {
                  Column({ space: 14 }) {
                    Column({ space: 10 }) {
                      if (this.qrBusy) {
                        LoadingProgress().width(28).height(28).color(this.palette.brandGold)
                        Row({ space: 4 }) {
                          Text('已识别，正在登录')
                            .fontSize(13)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.palette.inkSecondary)
                          LinDoWaveDots({
                            colorHex: this.palette.inkSecondary,
                            dotSizeVp: 3.5,
                            enableAnimations: this.animEnabled()
                          })
                        }
                        .alignItems(VerticalAlign.Center)
                      } else {
                        Stack({ alignContent: Alignment.Center }) {
                          LinDoIcon({ name: 'QrCode', sizeVp: 44, color: this.palette.brandGold })
                        }
                        .width(120)
                        .height(120)
                        .borderRadius(16)
                        .backgroundColor(withHexAlpha(this.palette.brandGold, '12'))
                        .border({ width: 1, color: withHexAlpha(this.palette.brandGold, '45') })

                        Text('将镜头对准已登录设备的登录二维码')
                          .fontSize(13)
                          .lineHeight(19)
                          .fontColor(this.palette.inkSecondary)
                          .textAlign(TextAlign.Center)
                          .padding({ left: 16, right: 16 })
                      }
                    }
                    .width('100%')
                    .layoutWeight(1)
                    .borderRadius(14)
                    .backgroundColor(this.palette.cardSurface)
                    .border({ width: 1, color: this.palette.hairline })
                    .justifyContent(FlexAlign.Center)
                    .alignItems(HorizontalAlign.Center)
                    .onClick(() => {
                      if (!this.qrBusy) {
                        this.localHintMsg = '';
                        this.onScanCamera();
                      }
                    })

                    Button() {
                      Row({ space: 7 }) {
                        LinDoIcon({ name: 'QrCode', sizeVp: 16, color: this.palette.publishBtnContent })
                        Text(this.qrBusy ? '正在登录...' : '启动相机扫码')
                          .fontSize(14.5)
                          .fontWeight(600)
                          .fontColor(this.palette.publishBtnContent)
                      }
                      .alignItems(VerticalAlign.Center)
                    }
                    .type(ButtonType.Normal)
                    .width('100%')
                    .height(46)
                    .borderRadius(12)
                    .backgroundColor(this.palette.publishBtnBg)
                    .enabled(!this.qrBusy)
                    .onClick(() => {
                      this.localHintMsg = '';
                      this.onScanCamera();
                    })
                  }
                  .width('100%')
                  .height('100%')
                }
              }
              .width('100%')
              .constraintSize({ maxWidth: 380 })
              .height(348)
              .padding(18)
              .borderRadius(18)
              .backgroundColor(withHexAlpha(this.palette.subtleSurface, this.palette.isDark ? '85' : 'B8'))
              .border({ width: 0.5, color: this.palette.hairline })

              if (this.effectiveStatusMsg().length > 0) {
                Text(this.effectiveStatusMsg())
                  .fontSize(13)
                  .lineHeight(19)
                  .fontColor(this.isErrorStatus() ? '#EF4444' : this.palette.accent)
                  .textAlign(TextAlign.Center)
                  .width('100%')
                  .constraintSize({ maxWidth: 380 })
                  .margin({ top: 10 })
                  .transition(this.noticeTransition())
              }

              if (this.showInlineVerifyButton()) {
                Button('去验证（保留当前口令页）')
                  .type(ButtonType.Normal)
                  .width('100%')
                  .constraintSize({ maxWidth: 380 })
                  .height(42)
                  .borderRadius(12)
                  .margin({ top: 10 })
                  .backgroundColor(withHexAlpha(this.palette.brandGold, '1E'))
                  .fontColor(this.palette.brandGold)
                  .fontSize(13.5)
                  .fontWeight(600)
                  .transition(this.noticeTransition())
                  .onClick(() => {
                    this.onTriggerVerify();
                  })
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
          }
        }
        .width('100%')
        .padding({
          left: 24,
          right: 24,
          top: 18,
          bottom: this.keyboardHeightVp > 0 ? 16 : Math.max(24, this.bottomAvoidVp + 16)
        })
        .alignItems(HorizontalAlign.Center)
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
    .backgroundColor(this.palette.cardSurface)
  }
}
