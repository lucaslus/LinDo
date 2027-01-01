import { inputMethod } from '@kit.IMEKit';
import { ArkWebApiBridge, ChallengeLoopNetworkEnv, VERIFY_LOOP_GUIDE_URL } from '../core/network/ArkWebApiBridge';
import { EchGatewayBridge } from '../core/network/EchGatewayBridge';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette } from '../core/theme/LinDoPalette';
import { LinDoIcon } from '../components/LinDoIcon';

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
    if (EchGatewayBridge.isEchDirectActive()) {
      return '近期多次验证。当前为直连/ECH 通道（已自动为您切换边缘节点），建议稍缓连续刷新；若已开启代理或路由器透明代理（Redir-Host），请在网络设置切换为「代理优先」。若仍反复出现，请导出全部诊断日志。';
    }
    return '近期多次验证。运营商共享出口高频请求可能触发限流验证，建议暂停刷新 30 秒或切换网络；若验证后仍反复出现，请导出全部诊断日志以便排查。';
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
  onCancelVerify: (() => void) | null = null;
  onRetry: () => void = () => {};
  onOpenGuideUrl: (url: string) => void = () => {};
  onDismissLoopHint: () => void = () => {};

  private hideKeyboard(): void {
    try {
      inputMethod.getController().stopInputSession();
    } catch (_err) {
      // ignore
    }
  }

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
          .fontColor(this.palette.inkSecondary)
          .layoutWeight(1)
          .maxLines(2)

        if (this.verifying && this.onCancelVerify !== null) {
          Text('取消')
            .fontSize(12.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.inkSecondary)
            .padding({ left: 8, right: 8, top: 6, bottom: 6 })
            .onClick(() => {
              this.hideKeyboard();
              if (this.onCancelVerify !== null) {
                this.onCancelVerify();
              }
            })
        } else {
          if (this.showRetry) {
            Text('重试')
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.inkSecondary)
              .padding({ left: 8, right: 8, top: 6, bottom: 6 })
              .onClick(() => {
                this.hideKeyboard();
                this.onRetry();
              })
          }

          Row({ space: 2 }) {
            Text(this.verifying ? '验证中' : '去验证')
              .fontSize(12.5)
              .fontWeight(600)
              .fontColor(this.palette.brandGold)
            if (!this.verifying) {
              LinDoIcon({ name: 'ChevronRight', sizeVp: 13, color: this.palette.brandGold })
            }
          }
          .padding({ left: 8, right: 4, top: 6, bottom: 6 })
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            this.hideKeyboard();
            this.onVerify();
          })
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 40 })
      .padding({ left: 16, right: 12, top: 6, bottom: 6 })
      .backgroundColor(this.palette.canvas)
      .border({ width: { bottom: 0.5 }, color: this.palette.hairline })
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
