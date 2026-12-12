import { ArkWebApiBridge, ChallengeLoopNetworkEnv, VERIFY_LOOP_GUIDE_URL } from '../core/network/ArkWebApiBridge';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import { LinDoIcon } from './components/LinDoIcons';

/**
 * 1:1 复刻 Android `ChallengeLoopGuidanceNotice`（v1.1.57 验证循环提示与排查指引）。
 */
@Component
export struct ChallengeLoopGuidanceNotice {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop compact: boolean = false;
  @State private envKind: ChallengeLoopNetworkEnv = 'direct';

  onOpenGuideUrl: (url: string) => void = () => {};
  onDismiss: () => void = () => {};

  aboutToAppear(): void {
    ArkWebApiBridge.shared().resolveChallengeLoopNetworkEnv().then((env: ChallengeLoopNetworkEnv) => {
      this.envKind = env;
    });
  }

  private hintText(): string {
    if (this.envKind === 'side_router_fake_ip') {
      return '检测到路由器/旁路由代理，当前节点多人共用导致站点频繁要求验证（并非 LinDo 故障）。建议换一个固定的冷门节点，或在路由器规则中为 linux.do 与 challenges.cloudflare.com 指定固定单节点。';
    }
    if (this.envKind === 'local_vpn') {
      return '检测到当前代理/VPN 节点可能多人共用，导致站点频繁要求验证（并非 LinDo 故障）。建议换一个固定的冷门节点，或在分应用代理中排除 LinDo。';
    }
    if (this.envKind === 'system_proxy') {
      return '检测到当前系统代理节点可能多人共用，导致站点频繁要求验证（并非 LinDo 故障）。建议换一个固定的冷门节点，或在系统 Wi-Fi 设置中关闭代理后使用内置直连。';
    }
    return '当前网络出口近期频繁触发站点安全检查，建议稍后再试或切换网络环境。';
  }

  build() {
    Column() {
      Column({ space: 6 }) {
        Text(this.hintText())
          .fontSize(12)
          .lineHeight(17)
          .fontColor(this.palette.inkSecondary)
          .width('100%')

        Row({ space: 6 }) {
          Text('查看排查方法')
            .fontSize(12)
            .fontWeight(600)
            .fontColor(this.palette.activeChipText)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .onClick(() => {
              this.onOpenGuideUrl(VERIFY_LOOP_GUIDE_URL);
            })

          Text('不再提示')
            .fontSize(12)
            .fontColor(this.palette.inkTertiary)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .onClick(() => {
              ArkWebApiBridge.shared().dismissChallengeLoopHint();
              this.onDismiss();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .borderRadius(12)
      .backgroundColor(this.palette.subtleSurface)
      .border({ width: 0.6, color: this.palette.hairline })
    }
    .width('100%')
    .padding({
      left: this.compact ? 12 : 16,
      right: this.compact ? 12 : 16,
      top: this.compact ? 6 : 0,
      bottom: this.compact ? 6 : 0
    })
  }
}

/**
 * 1:1 复刻 Android `VerificationInlineStatus`（不破坏已加载列表上下文的内嵌验证提示条）。
 */
@Component
export struct VerificationInlineStatus {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop message: string = '需要完成站点安全确认后继续加载';
  @Prop verifying: boolean = false;
  @Prop showRetry: boolean = true;
  @Prop showLoopHint: boolean = false;
  @Prop enableAnimations: boolean = true;

  onVerify: () => void = () => {};
  onRetry: () => void = () => {};
  onOpenGuideUrl: (url: string) => void = () => {};
  onDismissLoopHint: () => void = () => {};

  private hintTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -6 }))
        .animation({ duration: 170, curve: Curve.EaseOut }),
      TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -4 }))
        .animation({ duration: 120, curve: Curve.EaseIn })
    ).combine(TransitionEffect.IDENTITY);
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 10 }) {
        if (this.verifying) {
          LoadingProgress().width(16).height(16).color(this.palette.brandGold)
        } else {
          LinDoIcon({ name: 'ShieldCheck', sizeVp: 16, color: this.palette.brandGold })
        }

        Text(this.message.length > 0 ? this.message : '需要完成站点安全确认')
          .fontSize(12.5)
          .lineHeight(17)
          .fontColor(this.palette.inkPrimary)
          .layoutWeight(1)
          .maxLines(2)

        if (this.showRetry) {
          Text('重试')
            .fontSize(12)
            .fontColor(this.palette.inkSecondary)
            .padding({ left: 8, right: 8, top: 5, bottom: 5 })
            .borderRadius(12)
            .backgroundColor(this.palette.subtleSurface)
            .onClick(() => {
              this.onRetry();
            })
        }

        Row({ space: 2 }) {
          Text(this.verifying ? '验证中' : '去验证')
            .fontSize(12)
            .fontWeight(600)
            .fontColor(this.palette.onAccent)
          if (!this.verifying) {
            Text('›')
              .fontSize(13.5)
              .fontColor(this.palette.onAccent)
          }
        }
        .padding({ left: 10, right: 9, top: 5, bottom: 5 })
        .borderRadius(12)
        .backgroundColor(this.palette.brandGold)
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.onVerify();
        })
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .borderRadius(12)
      .backgroundColor(withHexAlpha(this.palette.brandGold, this.palette.isDark ? '1C' : '12'))
      .border({ width: 0.6, color: withHexAlpha(this.palette.brandGold, '4D') })
      .alignItems(VerticalAlign.Center)

      if (this.showLoopHint) {
        Column() {
          ChallengeLoopGuidanceNotice({
            palette: this.palette,
            compact: true,
            onOpenGuideUrl: (url: string) => {
              this.onOpenGuideUrl(url);
            },
            onDismiss: () => {
              this.onDismissLoopHint();
            }
          })
        }
        .width('100%')
        .transition(this.hintTransition())
      }
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 8, bottom: 6 })
  }
}
