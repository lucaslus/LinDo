import { LinDoCopy } from '../core/copy/LinDoCopy';
import { SavedAccountEntry, SessionStore } from '../core/storage/SessionStore';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import { HARMONY_LIST_FLING_SPEED_LIMIT, HARMONY_LIST_FRICTION } from '../state/AppState';
import { LinDoIcon } from '../ui/components/LinDoIcons';
import { SmartAvatar } from '../ui/components/SmartAvatarAndBadges';
import { AppIconArtworkKey, AppIconBgKey, LinDoIconArtworkView, LinDoLauncherIconTile } from '../ui/LinDoAppIcon';
import { LinDoBrandWordmark } from '../ui/LinDoBrand';

/**
 * 1:1 复刻 Android `LinDoWelcomeScreen`：
 * - 支持小屏/分屏高度紧凑自适应（`< 680vp` 自动缩小吉祥物并滚动防裁剪）；
 * - 顶栏：品牌字标 + 可选标语 + `AppsGrid` 应用图标选择 + 明暗切换；
 * - 中央：`160vp` `lindo_mascot_greeting`（或自定义图标 `140vp`）+ `24fp` `"登录 Lindo"`；
 * - 底部：`52vp` `"使用 Linuxdo 登录"` + `50vp` 双列描边按钮 + `"切换账号"` + `48vp` `"先逛逛"` + `"LINUX DO 第三方客户端"`。
 */
@Component
export struct WelcomeView {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop topAvoidVp: number = 0;
  @Prop bottomAvoidVp: number = 0;
  @Prop savedAccountCount: number = 0;
  @Prop showHomeMotto: boolean = false;
  @Prop appIconArtwork: AppIconArtworkKey = 'happy';
  @Prop statusMessage: string = '';
  onToggleThemeMode: () => void = () => {};
  onOpenIconPicker: () => void = () => {};
  onWebLogin: () => void = () => {};
  onBrowserAuthLogin: () => void = () => {};
  onQrTokenLogin: () => void = () => {};
  onOpenSwitchAccount: () => void = () => {};
  onBrowseGuest: () => void = () => {};

  @State private viewportHeightVp: number = 820;

  private isCompactHeight(): boolean {
    return this.viewportHeightVp > 0 && this.viewportHeightVp < 680;
  }

  private mascotSize(): number {
    if (this.appIconArtwork !== 'happy') {
      return this.isCompactHeight() ? 112 : 140;
    }
    return this.isCompactHeight() ? 128 : 160;
  }

  private brandSecondaryHex(): string {
    return this.palette.isDark ? '#9CA3AF' : '#4F5665';
  }

  build() {
    Scroll() {
      Column() {
        Column() {
          // 顶栏（48vp）
          Row() {
            Row() {
              LinDoBrandWordmark({
                palette: this.palette,
                fontSizeVp: 24.5,
                showIcon: true,
                iconSizeVp: 36,
                showMotto: this.showHomeMotto,
                appIconArtwork: this.appIconArtwork
              })
            }
            .layoutWeight(1)
            .clip(true)

            Button() {
              LinDoIcon({
                name: 'AppsGrid',
                sizeVp: 20,
                color: this.brandSecondaryHex()
              })
            }
            .type(ButtonType.Circle)
            .width(48)
            .height(48)
            .backgroundColor(Color.Transparent)
            .onClick(() => {
              this.onOpenIconPicker();
            })

            Button() {
              LinDoIcon({
                name: this.palette.isDark ? 'Sun' : 'Moon',
                sizeVp: 21,
                color: this.brandSecondaryHex()
              })
            }
            .type(ButtonType.Circle)
            .width(48)
            .height(48)
            .backgroundColor(Color.Transparent)
            .onClick(() => {
              this.onToggleThemeMode();
            })
          }
          .width('100%')
          .height(48)
          .alignItems(VerticalAlign.Center)

          if (!this.isCompactHeight()) {
            Blank()
          } else {
            Column().height(16)
          }

          // 中央英雄区
          Column({ space: this.isCompactHeight() ? 10 : 18 }) {
            if (this.appIconArtwork !== 'happy') {
              LinDoIconArtworkView({
                artwork: this.appIconArtwork,
                sizeVp: this.mascotSize()
              })
            } else {
              Image($r('app.media.lindo_mascot_greeting'))
                .width(this.mascotSize())
                .height(this.mascotSize())
                .objectFit(ImageFit.Contain)
            }

            Text(LinDoCopy.WELCOME_GREETING)
              .fontSize(this.isCompactHeight() ? 22 : 24)
              .fontWeight(600)
              .lineHeight(this.isCompactHeight() ? 30 : 36)
              .fontColor(this.palette.isDark ? '#F3F4F6' : '#161A22')
              .letterSpacing(-0.3)
              .textAlign(TextAlign.Center)

            if (this.statusMessage.trim().length > 0) {
              Text(this.statusMessage)
                .fontSize(13)
                .lineHeight(20)
                .fontColor(this.palette.inkSecondary)
                .textAlign(TextAlign.Center)
                .padding({ left: 12, right: 12 })
            }
          }
          .alignItems(HorizontalAlign.Center)

          if (!this.isCompactHeight()) {
            Blank()
          } else {
            Column().height(16)
          }

          // 底部操作栈
          Column({ space: 10 }) {
            Button() {
              Row({ space: 10 }) {
                Text(LinDoCopy.IN_APP_WEB_LOGIN)
                  .fontSize(15)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.palette.publishBtnContent)
                LinDoIcon({
                  name: 'ArrowRight',
                  sizeVp: 18,
                  color: this.palette.publishBtnContent
                })
              }
              .alignItems(VerticalAlign.Center)
            }
            .type(ButtonType.Normal)
            .width('100%')
            .height(52)
            .borderRadius(16)
            .backgroundColor(this.palette.publishBtnBg)
            .onClick(() => {
              this.onWebLogin();
            })

            Row({ space: 10 }) {
              Button() {
                Row({ space: 6 }) {
                  LinDoIcon({ name: 'Globe', sizeVp: 16, color: this.palette.isDark ? '#9CA3AF' : '#4F5665' })
                  Text(LinDoCopy.BROWSER_AUTH_LOGIN)
                    .fontSize(14)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.inkPrimary)
                    .maxLines(1)
                }
                .alignItems(VerticalAlign.Center)
              }
              .type(ButtonType.Normal)
              .layoutWeight(1)
              .height(50)
              .borderRadius(16)
              .backgroundColor(Color.Transparent)
              .border({ width: 1, color: this.palette.isDark ? '#262A33' : '#D9DCE2' })
              .onClick(() => {
                this.onBrowserAuthLogin();
              })

              Button() {
                Row({ space: 6 }) {
                  LinDoIcon({ name: 'QrCode', sizeVp: 16, color: this.palette.isDark ? '#9CA3AF' : '#4F5665' })
                  Text(LinDoCopy.QR_SHORT_LOGIN)
                    .fontSize(14)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.inkPrimary)
                    .maxLines(1)
                }
                .alignItems(VerticalAlign.Center)
              }
              .type(ButtonType.Normal)
              .layoutWeight(1)
              .height(50)
              .borderRadius(16)
              .backgroundColor(Color.Transparent)
              .border({ width: 1, color: this.palette.isDark ? '#262A33' : '#D9DCE2' })
              .onClick(() => {
                this.onQrTokenLogin();
              })
            }
            .width('100%')

            if (this.savedAccountCount > 0) {
              Button(LinDoCopy.SWITCH_ACCOUNT)
                .type(ButtonType.Normal)
                .width('100%')
                .backgroundColor(Color.Transparent)
                .fontColor(this.palette.inkSecondary)
                .fontSize(14)
                .height(42)
                .onClick(() => {
                  this.onOpenSwitchAccount();
                })
            }

            Button(LinDoCopy.BROWSE_AS_GUEST)
              .type(ButtonType.Normal)
              .width('100%')
              .backgroundColor(Color.Transparent)
              .fontColor(this.palette.inkSecondary)
              .fontSize(14)
              .height(48)
              .onClick(() => {
                this.onBrowseGuest();
              })

            Column().height(2)

            Text(LinDoCopy.THIRD_PARTY_CLIENT)
              .fontSize(10)
              .letterSpacing(0.7)
              .fontColor(this.palette.isDark ? '#9CA3AF' : '#4F5665')
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
        }
        .width('100%')
        .constraintSize({ maxWidth: 440, minHeight: Math.max(0, this.viewportHeightVp) })
        .padding({
          left: 24,
          right: 24,
          top: this.topAvoidVp + 8,
          bottom: Math.max(20, this.bottomAvoidVp + 16)
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.canvas)
    .scrollBar(BarState.Off)
    .friction(HARMONY_LIST_FRICTION)
    .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
    .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    .onAreaChange((_oldA: Area, newA: Area) => {
      const h: number = Number(newA.height);
      if (h > 0 && Math.abs(h - this.viewportHeightVp) > 1) {
        this.viewportHeightVp = h;
      }
    })
  }
}

/**
 * 1:1 复刻 Android `GuestLoginGuideSheet`（游客触发写/受限操作时的居中品牌图标友好登录引导底抽屉）。
 */
@Component
export struct GuestLoginGuideSheet {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop title: string = '登录后参与社区互动';
  @Prop subtitle: string = '点赞、回复、发帖及查看私有版块需要先登录你的 LINUX DO 账号。';
  @Prop bottomAvoidVp: number = 0;
  @Prop appIconArtwork: AppIconArtworkKey = 'happy';
  @Prop appIconBg: AppIconBgKey = 'system';
  @Prop enableAnimations: boolean = true;
  @Prop savedAccounts: SavedAccountEntry[] = [];

  onWebLogin: () => void = () => {};
  onBrowserAuthLogin: (() => void) | null = null;
  onQrLogin: () => void = () => {};
  onSwitchSavedAccount: ((username: string) => void) | null = null;
  onOpenSavedAccounts: (() => void) | null = null;
  onContinueGuest: () => void = () => {};

  @State private storedAnimationsEnabled: boolean = true;

  aboutToAppear(): void {
    this.storedAnimationsEnabled = SessionStore.loadPreferences().enableAnimations;
  }

  private hasSavedAccountSwitcher(): boolean {
    return this.savedAccounts.length > 0 &&
      (this.onSwitchSavedAccount !== null || this.onOpenSavedAccounts !== null);
  }

  private accountNeedsLogin(acc: SavedAccountEntry): boolean {
    return acc.needsLogin === true;
  }

  private savedDisplayName(acc: SavedAccountEntry): string {
    return acc.displayName.trim().length > 0 ? acc.displayName.trim() : acc.username;
  }

  private sheetTransition(): TransitionEffect {
    if (!this.enableAnimations || !this.storedAnimationsEnabled) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.move(TransitionEdge.BOTTOM).combine(TransitionEffect.OPACITY)
        .animation({ duration: 220, curve: Curve.FastOutSlowIn }),
      TransitionEffect.move(TransitionEdge.BOTTOM).combine(TransitionEffect.OPACITY)
        .animation({ duration: 170, curve: Curve.EaseIn })
    ).combine(TransitionEffect.IDENTITY);
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#73000000')
        .onClick(() => {
          this.onContinueGuest();
        })

      Column({ space: 0 }) {
        // 顶部拖拽指示条
        Row()
          .width(36)
          .height(4)
          .borderRadius(2)
          .backgroundColor(this.palette.hairline)
          .margin({ top: 10, bottom: 14 })

        Scroll() {
          Column({ space: 0 }) {
            LinDoLauncherIconTile({
              artwork: this.appIconArtwork,
              bgKey: this.appIconBg,
              sizeVp: 52,
              systemDark: this.palette.isDark
            })

            Text(this.title)
              .fontSize(18.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
              .textAlign(TextAlign.Center)
              .margin({ top: 14 })

            Text(this.subtitle)
              .fontSize(13.2)
              .lineHeight(19)
              .fontColor(this.palette.inkSecondary)
              .textAlign(TextAlign.Center)
              .margin({ top: 6, bottom: 20 })

            Button(LinDoCopy.IN_APP_WEB_LOGIN)
              .type(ButtonType.Normal)
              .width('100%')
              .height(48)
              .borderRadius(12)
              .backgroundColor(this.palette.publishBtnBg)
              .fontColor(this.palette.publishBtnContent)
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .onClick(() => {
                this.onWebLogin();
              })

            if (this.onBrowserAuthLogin !== null) {
              Button() {
                Row({ space: 7 }) {
                  LinDoIcon({ name: 'Globe', sizeVp: 15, color: this.palette.inkPrimary })
                  Text('系统浏览器一键授权')
                    .fontSize(14)
                    .fontWeight(600)
                    .fontColor(this.palette.inkPrimary)
                    .maxLines(1)
                }
                .alignItems(VerticalAlign.Center)
              }
              .type(ButtonType.Normal)
              .width('100%')
              .height(46)
              .borderRadius(12)
              .margin({ top: 10 })
              .backgroundColor(this.palette.subtleSurface)
              .onClick(() => {
                if (this.onBrowserAuthLogin !== null) {
                  this.onBrowserAuthLogin();
                }
              })
            }

            Button() {
              Row({ space: 7 }) {
                LinDoIcon({ name: 'QrCode', sizeVp: 15, color: this.palette.inkPrimary })
                Text('扫码 / 口令登录')
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.inkPrimary)
                  .maxLines(1)
              }
              .alignItems(VerticalAlign.Center)
            }
            .type(ButtonType.Normal)
            .width('100%')
            .height(44)
            .borderRadius(12)
            .margin({ top: 10 })
            .backgroundColor(this.palette.subtleSurface)
            .onClick(() => {
              this.onQrLogin();
            })

            if (this.hasSavedAccountSwitcher()) {
              Column({ space: 8 }) {
                Row() {
                  Text('已保存账号 (' + this.savedAccounts.length.toString() + ')')
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.inkTertiary)
                  Blank()
                  if (this.onOpenSavedAccounts !== null) {
                    Text('管理')
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.activeChipText)
                      .padding({ left: 6, right: 2, top: 2, bottom: 2 })
                      .onClick(() => {
                        if (this.onOpenSavedAccounts !== null) {
                          this.onOpenSavedAccounts();
                        }
                      })
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Scroll() {
                  Row({ space: 8 }) {
                    ForEach(this.savedAccounts, (acc: SavedAccountEntry) => {
                      Row({ space: 8 }) {
                        SmartAvatar({
                          avatarTemplate: acc.avatarTemplate,
                          username: acc.username,
                          sizeVp: 26,
                          palette: this.palette
                        })
                        Column({ space: 1 }) {
                          Text(this.savedDisplayName(acc))
                            .fontSize(12.5)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.palette.inkPrimary)
                            .maxLines(1)
                            .constraintSize({ maxWidth: 112 })
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                          if (this.accountNeedsLogin(acc)) {
                            Text('需重新登录')
                              .fontSize(10.5)
                              .fontWeight(FontWeight.Medium)
                              .fontColor('#D97706')
                              .maxLines(1)
                          } else {
                            Text('@' + acc.username)
                              .fontSize(10.5)
                              .fontColor(this.palette.inkTertiary)
                              .maxLines(1)
                              .constraintSize({ maxWidth: 112 })
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                          }
                        }
                        .alignItems(HorizontalAlign.Start)
                      }
                      .padding({ left: 8, right: 12, top: 6, bottom: 6 })
                      .borderRadius(12)
                      .backgroundColor(this.palette.subtleSurface)
                      .border({
                        width: 0.6,
                        color: this.accountNeedsLogin(acc)
                          ? withHexAlpha('#F59E0B', '66')
                          : this.palette.hairline
                      })
                      .alignItems(VerticalAlign.Center)
                      .onClick(() => {
                        if (this.onSwitchSavedAccount !== null) {
                          this.onSwitchSavedAccount(acc.username);
                        } else if (this.onOpenSavedAccounts !== null) {
                          this.onOpenSavedAccounts();
                        }
                      })
                    }, (acc: SavedAccountEntry) => 'guest_acc_' + acc.username + '_' + (this.accountNeedsLogin(acc) ? 'exp' : 'ok'))
                  }
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .width('100%')
              }
              .width('100%')
              .margin({ top: 14 })
              .alignItems(HorizontalAlign.Start)
            } else if (this.onOpenSavedAccounts !== null) {
              Text('已保存账号')
                .fontSize(13.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.activeChipText)
                .padding({ left: 16, right: 16, top: 8, bottom: 6 })
                .margin({ top: 10 })
                .onClick(() => {
                  if (this.onOpenSavedAccounts !== null) {
                    this.onOpenSavedAccounts();
                  }
                })
            }

            Text('继续游客浏览')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.inkTertiary)
              .padding({ left: 16, right: 16, top: 10, bottom: 8 })
              .margin({ top: 10 })
              .onClick(() => {
                this.onContinueGuest();
              })
          }
          .width('100%')
          .padding({ top: 4, bottom: Math.max(20, this.bottomAvoidVp + 16) })
          .alignItems(HorizontalAlign.Center)
        }
        .width('100%')
        .scrollBar(BarState.Off)
        .friction(HARMONY_LIST_FRICTION)
        .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      }
      .width('100%')
      .constraintSize({ maxWidth: 480, maxHeight: '88%' })
      .padding({ left: 24, right: 24, top: 0, bottom: 0 })
      .borderRadius({ topLeft: 24, topRight: 24 })
      .backgroundColor(this.palette.cardSurface)
      .border({ width: { top: 0.6 }, color: this.palette.hairline })
      .alignItems(HorizontalAlign.Center)
      .transition(this.sheetTransition())
      .onClick(() => {
        // absorb sheet taps so scrim does not dismiss
      })
    }
    .width('100%')
    .height('100%')
  }
}
