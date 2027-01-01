import { EchGatewayBridge } from '../core/network/EchGatewayBridge';
import { ExpandableSettingRow, SettingsChoiceItem, SettingsChoices } from '../ui/SettingsControls';
import { LinDoCopy } from '../core/copy/LinDoCopy';
import { SavedAccountEntry } from '../core/storage/SessionStore';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import { HARMONY_LIST_FLING_SPEED_LIMIT, HARMONY_LIST_FRICTION } from '../ui/layout/LayoutMetrics';
import { LinDoIcon } from '../components/LinDoIcon';
import { SmartAvatar } from '../ui/components/SmartAvatarAndBadges';
import { AppIconArtworkKey, AppIconBgKey, isBrandV4Artwork, LinDoIconArtworkView, LinDoLauncherIconTile } from '../ui/LinDoAppIcon';
import { LinDoBrandWordmark } from '../ui/LinDoBrand';
import { VpnBypassAssistantCard } from '../ui/VpnBypassAssistantControls';
import { VerificationFaqCollapsibleCard } from '../ui/VerificationFaqControls';
import { ForceDirectInlineNotice, showForceDirectSwitchConfirm } from '../ui/ForceDirectConfirmPrompt';

// Keep the three sections of Android LinDoWelcomeScreen in a single scroll
// container. Only surplus viewport height is shared around the greeting.
@Component
export struct WelcomeView {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop topAvoidVp: number = 0;
  @Prop bottomAvoidVp: number = 0;
  @Prop showHeader: boolean = true;
  @Prop sessionRestoreDeferred: boolean = false;
  onRetrySessionRestore: () => void = () => {};
  @Prop savedAccountCount: number = 0;
  @Prop enableAnimations: boolean = true;
  @Prop echRoutingMode: string = 'smart_auto';
  @Prop networkTestRunning: boolean = false;
  onEchRoutingModeChange: (mode: string) => void = () => {};
  onTestConnection: () => void = () => {};
  onClearNetworkMemory: () => void = () => {};
  @Prop appIconArtwork: AppIconArtworkKey = 'emblem_auto';
  @Prop statusMessage: string = '';
  onToggleThemeMode: () => void = () => {};
  onOpenIconPicker: () => void = () => {};
  onWebLogin: () => void = () => {};
  onBrowserAuthLogin: () => void = () => {};
  onQrTokenLogin: () => void = () => {};
  onOpenSwitchAccount: () => void = () => {};
  onBrowseGuest: (remember: boolean) => void = () => {};

  @State private rememberGuest: boolean = false;

  @State private viewportHeightVp: number = 820;

  private isCompactHeight(): boolean {
    return this.viewportHeightVp - this.topAvoidVp - this.bottomAvoidVp < 680;
  }

  private mascotSize(): number {
    if (this.palette.isLightweight) {
      return this.isCompactHeight() ? 80 : 96;
    }
    if (isBrandV4Artwork(this.appIconArtwork)) {
      return this.isCompactHeight() ? 96 : 118;
    }
    if (this.appIconArtwork !== 'happy') {
      return this.isCompactHeight() ? 112 : 140;
    }
    return this.isCompactHeight() ? 128 : 160;
  }

  private brandSecondaryHex(): string {
    return this.palette.isDark ? '#9CA3AF' : '#4F5665';
  }

  @Builder
  private guestChoice() {
    Row() {
      Row({ space: 8 }) {
        Checkbox()
          .shape(CheckBoxShape.ROUNDED_SQUARE)
          .width(20)
          .height(20)
          .margin(0)
          .select(this.rememberGuest)
          .selectedColor(this.palette.activeChipText)
          .unselectedColor(this.palette.inkSecondary)
          .onChange((checked: boolean) => {
            this.rememberGuest = checked;
          })
        Text('下次打开直接看帖')
          .fontSize(13)
          .fontColor(this.palette.inkSecondary)
          .layoutWeight(1)
          .constraintSize({ minHeight: 48 })
          .onClick(() => {
            this.rememberGuest = !this.rememberGuest;
          })
      }
      .layoutWeight(1)
      .alignItems(VerticalAlign.Center)

      Button(LinDoCopy.BROWSE_AS_GUEST)
        .backgroundColor(Color.Transparent)
        .fontColor(this.palette.activeChipText)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .height(48)
        .padding({ left: 12, right: 12 })
        .onClick(() => this.onBrowseGuest(this.rememberGuest))
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private secondaryLogin(icon: string, label: string, action: () => void) {
    Button() {
      Row({ space: 6 }) {
        LinDoIcon({ name: icon, sizeVp: 16, color: this.brandSecondaryHex() })
        Text(label)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.isDark ? '#F3F4F6' : '#161A22')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(VerticalAlign.Center)
    }
    .type(ButtonType.Normal)
    .layoutWeight(1)
    .constraintSize({ minHeight: 50 })
    .padding({ left: 12, right: 12, top: 12, bottom: 12 })
    .backgroundColor(Color.Transparent)
    .border({ width: 1, radius: this.palette.isLightweight ? 0 : 16, color: this.palette.isDark ? '#262A33' : '#D9DCE2' })
    .onClick(action)
  }

  @Builder
  private renderNetworkSettingsContent() {
    WelcomeNetworkControls({
      palette: this.palette,
      enableAnimations: this.enableAnimations,
      mode: this.echRoutingMode,
      testing: this.networkTestRunning,
      onSelect: this.onEchRoutingModeChange,
      onTest: this.onTestConnection,
      onClear: this.onClearNetworkMemory
    })
  }

  @Builder
  private header() {
    // 顶栏（48vp）
    Row() {
      Row() {
        LinDoBrandWordmark({
          palette: this.palette,
          fontSizeVp: 24.5,
          showIcon: true,
          iconSizeVp: 36,
          showMotto: true,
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
      .id('welcome_open_icon_picker')
      .accessibilityText('应用图标')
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
      .id('welcome_toggle_appearance')
      .accessibilityText(this.palette.isDark ? '切换到浅色模式' : '切换到深色模式')
      .onClick(() => {
        this.onToggleThemeMode();
      })
    }
    .width('100%')
    .height(48)
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Scroll() {
      Column() {
        Column() {
          if (this.showHeader) {
            this.header()
          } else {
            // Keep the same space above and below the greeting.
            Blank().height(0).flexGrow(0)
          }

          Column() {
            LinDoIconArtworkView({
              artwork: this.palette.isLightweight ? 'official' : this.appIconArtwork,
              sizeVp: this.mascotSize(),
              isDark: this.palette.isDark
            })

            Text(LinDoCopy.WELCOME_GREETING)
              .fontSize(24)
              .fontWeight(600)
              .lineHeight(36)
              .fontColor(this.palette.isDark ? '#F3F4F6' : '#161A22')
              .margin({ top: 18 })
              .letterSpacing(-0.3)
              .textAlign(TextAlign.Center)

            if (this.statusMessage.trim().length > 0) {
              Text(this.statusMessage)
                .fontSize(13)
                .lineHeight(20)
                .fontColor(this.palette.inkSecondary)
                .textAlign(TextAlign.Center)
                .margin({ top: 12 })
            }
          }
          .width('100%')
          .padding({ top: 16, bottom: 16 })
          .alignItems(HorizontalAlign.Center)

          // 底部操作栈
          Column({ space: 10 }) {
            if (this.sessionRestoreDeferred) {
              Text('暂时无法读取已保存的登录状态。请解锁设备后重试。')
                .fontSize(13)
                .lineHeight(19)
                .fontColor(this.palette.inkSecondary)
                .width('100%')
                .textAlign(TextAlign.Center)
              Button('重试恢复登录')
                .width('100%')
                .height(48)
                .backgroundColor(this.palette.publishBtnBg)
                .fontColor(this.palette.publishBtnContent)
                .onClick(() => this.onRetrySessionRestore())
            } else {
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
              .constraintSize({ minHeight: 52 })
              .padding({ left: 20, right: 20, top: 14, bottom: 14 })
              .borderRadius(this.palette.isLightweight ? 0 : 16)
              .backgroundColor(this.palette.publishBtnBg)
              .onClick(() => {
                this.onWebLogin();
              })

              Row({ space: 10 }) {
                this.secondaryLogin('Globe', LinDoCopy.BROWSER_AUTH_LOGIN, () => this.onBrowserAuthLogin())
                this.secondaryLogin('QrCode', LinDoCopy.QR_SHORT_LOGIN, () => this.onQrTokenLogin())
              }
              .width('100%')

              Text('提示：出境易 / 卓易通等容器浏览器不支持授权后自动回跳，建议优先使用应用内登录或扫码 / 口令')
                .fontSize(11.5)
                .lineHeight(16)
                .fontColor(this.palette.inkTertiary)
                .textAlign(TextAlign.Center)
                .width('100%')
                .padding({ left: 6, right: 6 })

              if (this.savedAccountCount > 0) {
                Button(LinDoCopy.SWITCH_ACCOUNT)
                  .type(ButtonType.Normal)
                  .width('100%')
                  .backgroundColor(Color.Transparent)
                  .fontColor(this.palette.inkSecondary)
                  .fontSize(14)
                  .height(48)
                  .onClick(() => {
                    this.onOpenSwitchAccount();
                  })
              }

              if (this.showHeader) {
                this.guestChoice()
              }

              if (this.showHeader && EchGatewayBridge.isProxyOverrideSupported()) {
                ExpandableSettingRow({
                  iconName: 'Globe',
                  title: '网络设置',
                  valueText: this.echRoutingMode === 'ech_force_direct' ? '内置直连' : '代理优先',
                  palette: this.palette,
                  enableAnimations: this.enableAnimations,
                  contentBuilder: () => {
                    this.renderNetworkSettingsContent()
                  }
                })
              }
            }

            Text(LinDoCopy.THIRD_PARTY_CLIENT)
              .margin({ top: 2 })
              .fontSize(10)
              .letterSpacing(0.7)
              .fontColor(this.palette.isDark ? '#9CA3AF' : '#4F5665')
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
        }
        .width('100%')
        .constraintSize({ maxWidth: 440, minHeight: this.viewportHeightVp })
        .justifyContent(FlexAlign.SpaceBetween)
        .padding({
          left: 24,
          right: 24,
          top: this.topAvoidVp + 8,
          bottom: this.bottomAvoidVp + 16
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
    .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: false })
    .onAreaChange((_oldA: Area, newA: Area) => {
      const h: number = Number(newA.height);
      if (h > 0 && Math.abs(h - this.viewportHeightVp) > 1) {
        this.viewportHeightVp = h;
      }
    })
  }
}

@Component
struct WelcomeNetworkControls {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop enableAnimations: boolean = true;
  @Prop mode: string = 'smart_auto';
  @Prop testing: boolean = false;
  onSelect: (mode: string) => void = () => {};
  onTest: () => void = () => {};
  onClear: () => void = () => {};
  @State private confirming: boolean = false;
  private resetId: number = -1;

  private cancelClear(): void {
    if (this.resetId >= 0) {
      clearTimeout(this.resetId);
      this.resetId = -1;
    }
    this.confirming = false;
  }

  aboutToDisappear(): void {
    this.cancelClear();
  }

  build() {
    Column({ space: 4 }) {
      SettingsChoices({
        options: [
          new SettingsChoiceItem('smart_auto', '代理优先'),
          new SettingsChoiceItem('ech_force_direct', '内置直连')
        ],
        selectedKey: this.mode === 'ech_force_direct' ? 'ech_force_direct' : 'smart_auto',
        palette: this.palette,
        enableAnimations: this.enableAnimations,
        onSelect: (mode: string) => {
          this.cancelClear();
          const cur: string = this.mode === 'ech_force_direct' ? 'ech_force_direct' : 'smart_auto';
          if (mode !== cur || this.mode === 'system_default') {
            if (mode === 'ech_force_direct') {
              showForceDirectSwitchConfirm(this.getUIContext(), cur, () => {
                this.onSelect('ech_force_direct');
              });
            } else {
              this.onSelect(mode);
            }
          }
        }
      })
      .enabled(!this.testing)

      if (this.mode === 'ech_force_direct') {
        ForceDirectInlineNotice({ palette: this.palette })
      }

      Row({ space: 8 }) {
        Button() {
          Row({ space: 7 }) {
            if (this.testing && !this.confirming) {
              LoadingProgress().width(16).height(16).color(this.palette.accent)
            } else {
              LinDoIcon({ name: 'WifiSpeed', sizeVp: 16, color: this.palette.accent })
            }
            Text(this.confirming ? '取消' : (this.testing ? '测试中…' : '测试连接'))
              .fontSize(13)
              .fontColor(this.palette.accent)
          }
        }
        .type(ButtonType.Normal)
        .height(48)
        .layoutWeight(1)
        .borderRadius(this.palette.isLightweight ? 0 : 10)
        .backgroundColor(this.palette.subtleSurface)
        .onClick(() => {
          if (this.confirming) {
            this.cancelClear();
          } else {
            this.onTest();
          }
        })

        Button() {
          Row({ space: 6 }) {
            LinDoIcon({ name: 'Trash', sizeVp: 16, color: this.confirming ? this.palette.dangerText : this.palette.inkSecondary })
            if (this.confirming) {
              Text('清除记忆').fontSize(13).fontColor(this.palette.dangerText)
            }
          }
        }
        .type(ButtonType.Normal)
        .height(48)
        .padding({ left: 16, right: 16 })
        .backgroundColor(Color.Transparent)
        .border({ width: 1, radius: this.palette.isLightweight ? 0 : 10,
          color: this.confirming ? this.palette.dangerText : this.palette.hairline })
        .accessibilityText(this.confirming ? '确认清除网络记忆' : '清除网络记忆')
        .onClick(() => {
          if (this.confirming) {
            this.cancelClear();
            this.onClear();
          } else {
            this.confirming = true;
            this.resetId = setTimeout(() => this.cancelClear(), 6000);
          }
        })
      }
      .width('100%')
      .enabled(!this.testing)

      VpnBypassAssistantCard({
        palette: this.palette,
        enableAnimations: this.enableAnimations
      })

      VerificationFaqCollapsibleCard({
        palette: this.palette,
        enableAnimations: this.enableAnimations
      })
    }
    .width('100%')
    .constraintSize({ maxWidth: 360 })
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
  @Prop appIconArtwork: AppIconArtworkKey = 'emblem_auto';
  @Prop appIconBg: AppIconBgKey = 'system';
  @Prop enableAnimations: boolean = true;
  @Prop savedAccounts: SavedAccountEntry[] = [];

  onWebLogin: () => void = () => {};
  onBrowserAuthLogin: (() => void) | null = null;
  onQrLogin: () => void = () => {};
  onSwitchSavedAccount: ((username: string) => void) | null = null;
  onOpenSavedAccounts: (() => void) | null = null;
  onContinueGuest: () => void = () => {};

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
    if (!this.enableAnimations) {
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

              Text('容器浏览器（如出境易 / 卓易通）无法自动回跳时，请改用应用内登录或扫码 / 口令')
                .fontSize(11)
                .lineHeight(15)
                .fontColor(this.palette.inkTertiary)
                .textAlign(TextAlign.Center)
                .width('100%')
                .margin({ top: 6 })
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
