import { LinDoCopy } from '../core/copy/LinDoCopy';
import { CurrentUserProfile } from '../core/model/LinuxDoModels';
import { SavedAccountEntry, SessionStore } from '../core/storage/SessionStore';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import { BackNavigationBridge, HARMONY_LIST_FLING_SPEED_LIMIT, HARMONY_LIST_FRICTION } from '../state/AppState';
import { LinDoIcon } from './components/LinDoIcons';
import { SmartAvatar } from './components/SmartAvatarAndBadges';

/**
 * 1:1 复刻 Android `AccountSettingsContent`（多账号切换、保存列表管理与新增登录入口）。
 */
@Component
export struct AccountSettingsContent {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop topAvoidVp: number = 0;
  @Prop bottomAvoidVp: number = 0;
  @Prop currentUser: CurrentUserProfile | null = null;
  @Prop savedAccounts: SavedAccountEntry[] = [];
  @Prop enableAnimations: boolean = true;
  @Prop backLayer: number = 10;

  onSwitchAccount: (acc: SavedAccountEntry) => void = () => {};
  onReloginAccount: ((account: SavedAccountEntry) => void) | null = null;
  onRemoveAccount: (username: string) => void = () => {};
  onWebLogin: () => void = () => {};
  onBrowserAuthAddAccount: (() => void) | null = null;
  onOpenQrLogin: () => void = () => {};
  onLogout: () => void = () => {};
  onClose: () => void = () => {};

  @State private pendingRemoveUsername: string = '';
  @State private confirmLogoutVisible: boolean = false;
  @State private manageMode: boolean = false;
  @State private storedAnimationsEnabled: boolean = true;
  private backInterceptorId: number = 0;

  aboutToAppear(): void {
    this.storedAnimationsEnabled = SessionStore.loadPreferences().enableAnimations;
    this.backInterceptorId = BackNavigationBridge.register((): boolean => {
      if (this.confirmLogoutVisible) {
        this.confirmLogoutVisible = false;
        return true;
      }
      if (this.pendingRemoveUsername.length > 0) {
        this.pendingRemoveUsername = '';
        return true;
      }
      return false;
    }, this.backLayer);
  }

  aboutToDisappear(): void {
    if (this.backInterceptorId > 0) {
      BackNavigationBridge.unregister(this.backInterceptorId);
      this.backInterceptorId = 0;
    }
  }

  private animEnabled(): boolean {
    return this.enableAnimations && this.storedAnimationsEnabled;
  }

  private scrimTransition(): TransitionEffect {
    if (!this.animEnabled()) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut });
  }

  private dialogCardTransition(): TransitionEffect {
    if (!this.animEnabled()) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.94, y: 0.94 }))
        .animation({ duration: 180, curve: Curve.FastOutSlowIn }),
      TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.96, y: 0.96 }))
        .animation({ duration: 140, curve: Curve.EaseIn })
    ).combine(TransitionEffect.IDENTITY);
  }

  private isCurrentAccount(acc: SavedAccountEntry): boolean {
    if (this.currentUser === null) {
      return false;
    }
    return acc.username.trim().toLowerCase() === this.currentUser.username.trim().toLowerCase();
  }

  private displayNameFor(acc: SavedAccountEntry): string {
    return acc.displayName.trim().length > 0 ? acc.displayName.trim() : acc.username;
  }

  private currentTitle(): string {
    if (this.currentUser === null) {
      return '未登录';
    }
    return this.currentUser.name.trim().length > 0 ? this.currentUser.name.trim() : this.currentUser.username;
  }

  private isLastSaved(idx: number): boolean {
    return idx >= this.savedAccounts.length - 1;
  }

  private accountNeedsLogin(acc: SavedAccountEntry): boolean {
    return acc.needsLogin === true;
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column() {
        Row() {
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'ArrowLeft', sizeVp: 20, color: this.palette.inkPrimary })
          }
          .width(42)
          .height(42)
          .onClick(() => {
            this.onClose();
          })

          Row({ space: 6 }) {
            LinDoIcon({ name: 'Globe', sizeVp: 18, color: this.palette.accent })
            Text('账号与登录')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
          }
          .layoutWeight(1)
          .margin({ left: 4 })
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .height(52)
        .padding({ left: 8, right: 16 })
        .backgroundColor(this.palette.cardSurface)
        .border({ width: { bottom: 0.5 }, color: this.palette.hairline })

        Scroll() {
          Column() {
            Text('当前登录会话')
              .fontSize(12.5)
              .fontWeight(600)
              .fontColor(this.palette.inkTertiary)
              .width('100%')
              .padding({ left: 16, right: 16, top: 16, bottom: 8 })

            if (this.currentUser !== null) {
              Row({ space: 12 }) {
                SmartAvatar({
                  avatarTemplate: this.currentUser.avatarTemplate,
                  username: this.currentUser.username,
                  sizeVp: 44,
                  palette: this.palette
                })
                Column({ space: 3 }) {
                  Row({ space: 6 }) {
                    Text(this.currentTitle())
                      .fontSize(16)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.palette.inkPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text('Lv.' + this.currentUser.trustLevel.toString())
                      .fontSize(10.5)
                      .fontWeight(600)
                      .fontColor(this.palette.brandGold)
                      .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                      .borderRadius(4)
                      .backgroundColor(withHexAlpha(this.palette.brandGold, this.palette.isDark ? '24' : '1A'))
                  }
                  .alignItems(VerticalAlign.Center)

                  Text('@' + this.currentUser.username)
                    .fontSize(12.5)
                    .fontColor(this.palette.inkTertiary)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Text('退出登录')
                  .fontSize(12.5)
                  .fontWeight(600)
                  .fontColor('#EF4444')
                  .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                  .borderRadius(14)
                  .backgroundColor(withHexAlpha('#EF4444', this.palette.isDark ? '22' : '14'))
                  .onClick(() => {
                    this.confirmLogoutVisible = true;
                  })
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 12, bottom: 12 })
              .alignItems(VerticalAlign.Center)
            } else {
              Row({ space: 10 }) {
                LinDoIcon({ name: 'User', sizeVp: 20, color: this.palette.inkTertiary })
                Text('当前以游客模式浏览，尚未登录 Linux.do 账号')
                  .fontSize(13.5)
                  .fontColor(this.palette.inkSecondary)
                  .layoutWeight(1)
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 14, bottom: 14 })
              .alignItems(VerticalAlign.Center)
            }

            Divider().color(this.palette.hairline).strokeWidth(0.5)

            Row() {
              Text('已保存账号 (' + this.savedAccounts.length.toString() + ')')
                .fontSize(12.5)
                .fontWeight(600)
                .fontColor(this.palette.inkTertiary)
                .layoutWeight(1)
              if (this.savedAccounts.length > 0) {
                Text(this.manageMode ? '完成' : '管理')
                  .fontSize(12.5)
                  .fontWeight(600)
                  .fontColor(this.manageMode ? this.palette.brandGold : this.palette.accent)
                  .padding({ left: 8, right: 4, top: 4, bottom: 4 })
                  .onClick(() => {
                    this.manageMode = !this.manageMode;
                  })
              }
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 16, bottom: 8 })
            .alignItems(VerticalAlign.Center)

            if (this.savedAccounts.length === 0) {
              Text('登录后会自动在此保存账号会话，方便多号一键切换。')
                .fontSize(13)
                .fontColor(this.palette.inkTertiary)
                .width('100%')
                .padding({ left: 16, right: 16, top: 10, bottom: 14 })
            } else {
              ForEach(this.savedAccounts, (acc: SavedAccountEntry, idx: number) => {
                Column() {
                  Row({ space: 12 }) {
                    SmartAvatar({
                      avatarTemplate: acc.avatarTemplate,
                      username: acc.username,
                      sizeVp: 40,
                      palette: this.palette
                    })
                    Column({ space: 2 }) {
                      Row({ space: 6 }) {
                        Text(this.displayNameFor(acc))
                          .fontSize(15.5)
                          .fontWeight(this.isCurrentAccount(acc) ? 600 : FontWeight.Medium)
                          .fontColor(this.isCurrentAccount(acc) ? this.palette.brandGold : this.palette.inkPrimary)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        Text('Lv.' + acc.trustLevel.toString())
                          .fontSize(10.5)
                          .fontColor(this.palette.inkTertiary)
                      }
                      .alignItems(VerticalAlign.Center)

                      Text('@' + acc.username)
                        .fontSize(12)
                        .fontColor(this.palette.inkSecondary)

                      if (this.accountNeedsLogin(acc)) {
                        Row({ space: 4 }) {
                          LinDoIcon({ name: 'AlertTriangle', sizeVp: 11.5, color: '#D97706' })
                          Text('需重新登录')
                            .fontSize(11.5)
                            .fontWeight(FontWeight.Medium)
                            .fontColor('#D97706')
                        }
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .borderRadius(6)
                        .backgroundColor(withHexAlpha('#F59E0B', this.palette.isDark ? '24' : '1A'))
                        .margin({ top: 3 })
                        .alignItems(VerticalAlign.Center)
                      }
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    if (this.isCurrentAccount(acc)) {
                      if (this.accountNeedsLogin(acc)) {
                        Text('重新登录')
                          .fontSize(12.5)
                          .fontWeight(600)
                          .fontColor('#D97706')
                          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                          .borderRadius(14)
                          .backgroundColor(withHexAlpha('#F59E0B', this.palette.isDark ? '24' : '1A'))
                      } else {
                        LinDoIcon({ name: 'Check', sizeVp: 20, color: this.palette.brandGold })
                      }
                    } else {
                      if (!this.manageMode) {
                        if (this.accountNeedsLogin(acc)) {
                          Text('重新登录')
                            .fontSize(12.5)
                            .fontWeight(600)
                            .fontColor('#D97706')
                            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                            .borderRadius(14)
                            .backgroundColor(withHexAlpha('#F59E0B', this.palette.isDark ? '24' : '1A'))
                        } else {
                          Text('切换')
                            .fontSize(12.5)
                            .fontWeight(600)
                            .fontColor(this.palette.onTonalPill)
                            .padding({ left: 12, right: 12, top: 5, bottom: 5 })
                            .borderRadius(14)
                            .backgroundColor(this.palette.tonalPill)
                        }
                      } else {
                        Stack({ alignContent: Alignment.Center }) {
                          LinDoIcon({ name: 'Trash', sizeVp: 16, color: '#EF4444' })
                        }
                        .width(34)
                        .height(34)
                        .onClick(() => {
                          this.pendingRemoveUsername = acc.username;
                        })
                      }
                    }
                  }
                  .width('100%')
                  .constraintSize({ minHeight: 68 })
                  .padding({ left: 16, right: 16, top: 12, bottom: 12 })
                  .alignItems(VerticalAlign.Center)
                  .onClick(() => {
                    if (!this.manageMode) {
                      if (this.accountNeedsLogin(acc)) {
                        if (this.onReloginAccount !== null) {
                          this.onReloginAccount(acc);
                        } else {
                          this.onWebLogin();
                        }
                      } else if (!this.isCurrentAccount(acc)) {
                        this.onSwitchAccount(acc);
                      }
                    }
                  })

                  if (!this.isLastSaved(idx)) {
                    Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 16, right: 16 })
                  }
                }
              }, (acc: SavedAccountEntry, idx: number) => acc.username + '_' + acc.savedAtMs.toString() + '_' + (this.accountNeedsLogin(acc) ? 'exp' : 'ok') + '_' + (this.isLastSaved(idx) ? 'l' : 'm'))
            }

            Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ top: 6 })

            Column({ space: 10 }) {
              Button() {
                Row({ space: 8 }) {
                  LinDoIcon({ name: 'Globe', sizeVp: 17, color: this.palette.publishBtnContent })
                  Text('添加 / 网页登录账号')
                    .fontSize(15)
                    .fontWeight(600)
                    .fontColor(this.palette.publishBtnContent)
                }
                .justifyContent(FlexAlign.Center)
                .alignItems(VerticalAlign.Center)
              }
              .type(ButtonType.Capsule)
              .width('100%')
              .height(46)
              .backgroundColor(this.palette.publishBtnBg)
              .onClick(() => {
                this.onWebLogin();
              })

              if (this.onBrowserAuthAddAccount !== null) {
                Button() {
                  Row({ space: 8 }) {
                    LinDoIcon({ name: 'ExternalLink', sizeVp: 16, color: this.palette.inkPrimary })
                    Text('系统浏览器一键授权')
                      .fontSize(14.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.inkPrimary)
                  }
                  .justifyContent(FlexAlign.Center)
                  .alignItems(VerticalAlign.Center)
                }
                .type(ButtonType.Capsule)
                .width('100%')
                .height(44)
                .backgroundColor(this.palette.subtleSurface)
                .onClick(() => {
                  if (this.onBrowserAuthAddAccount !== null) {
                    this.onBrowserAuthAddAccount();
                  }
                })
              }

              Button() {
                Row({ space: 8 }) {
                  LinDoIcon({ name: 'QrCode', sizeVp: 17, color: this.palette.inkPrimary })
                  Text(this.currentUser !== null ? '登录二维码（扫码或口令）' : '通过扫码 / 口令登录')
                    .fontSize(14.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.inkPrimary)
                }
                .justifyContent(FlexAlign.Center)
                .alignItems(VerticalAlign.Center)
              }
              .type(ButtonType.Capsule)
              .width('100%')
              .height(44)
              .backgroundColor(this.palette.subtleSurface)
              .onClick(() => {
                this.onOpenQrLogin();
              })
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 18, bottom: Math.max(24, this.bottomAvoidVp + 16) })
          }
          .width('100%')
          .constraintSize({ maxWidth: 600 })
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

      if (this.pendingRemoveUsername.length > 0) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#66000000')
            .transition(this.scrimTransition())
            .onClick(() => {
              this.pendingRemoveUsername = '';
            })

          Column({ space: 12 }) {
            Text('移除 @' + this.pendingRemoveUsername + '？')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
            Text('仅移除此设备保存的账号，不会删除社区账号。')
              .fontSize(13.5)
              .lineHeight(19)
              .fontColor(this.palette.inkSecondary)
              .width('100%')

            Row({ space: 10 }) {
              Button(LinDoCopy.CANCEL)
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .backgroundColor(this.palette.subtleSurface)
                .fontColor(this.palette.inkPrimary)
                .onClick(() => {
                  this.pendingRemoveUsername = '';
                })
              Button('移除')
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .backgroundColor(this.palette.dangerBg)
                .fontColor(this.palette.dangerText)
                .fontWeight(600)
                .onClick(() => {
                  this.onRemoveAccount(this.pendingRemoveUsername);
                  this.pendingRemoveUsername = '';
                })
            }
            .width('100%')
          }
          .width('86%')
          .constraintSize({ maxWidth: 360 })
          .padding(18)
          .borderRadius(18)
          .backgroundColor(this.palette.elevatedCardSurface)
          .transition(this.dialogCardTransition())
        }
        .width('100%')
        .height('100%')
        .transition(this.scrimTransition())
      }

      if (this.confirmLogoutVisible) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#66000000')
            .transition(this.scrimTransition())
            .onClick(() => {
              this.confirmLogoutVisible = false;
            })

          Column({ space: 12 }) {
            Text('退出登录？')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
            Text('退出后将清空当前登录会话并切回游客浏览模式，本地草稿与外观偏好会保留。')
              .fontSize(13.5)
              .lineHeight(19)
              .fontColor(this.palette.inkSecondary)
              .width('100%')

            Row({ space: 10 }) {
              Button(LinDoCopy.CANCEL)
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .backgroundColor(this.palette.subtleSurface)
                .fontColor(this.palette.inkPrimary)
                .onClick(() => {
                  this.confirmLogoutVisible = false;
                })
              Button('退出登录')
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .backgroundColor(this.palette.dangerBg)
                .fontColor(this.palette.dangerText)
                .fontWeight(600)
                .onClick(() => {
                  this.confirmLogoutVisible = false;
                  this.onLogout();
                })
            }
            .width('100%')
          }
          .width('86%')
          .constraintSize({ maxWidth: 360 })
          .padding(18)
          .borderRadius(18)
          .backgroundColor(this.palette.elevatedCardSurface)
          .transition(this.dialogCardTransition())
        }
        .width('100%')
        .height('100%')
        .transition(this.scrimTransition())
      }
    }
    .width('100%')
    .height('100%')
  }
}
