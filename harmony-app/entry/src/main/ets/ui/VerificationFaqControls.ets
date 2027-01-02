// @contract
// Owned state:    none (stateless collapsible 5-item login/verification FAQ card & modal sheet)
// Inputs/Events:  VERIFICATION_FAQ_ITEMS, VerificationFaqCollapsibleCard, VerificationFaqSheetDialog
// Forbidden:      network calls or storage writes
// Log tag:        [harmony.ui.verify_faq]
// Targeted test:  node scripts/test-harmony-typecheck.cjs

import { LinDoCopy } from '../core/copy/LinDoCopy';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import { HARMONY_LIST_FLING_SPEED_LIMIT, HARMONY_LIST_FRICTION } from './layout/LayoutMetrics';
import { LinDoIcon } from '../components/LinDoIcon';

export class VerificationFaqItem {
  question: string;
  answer: string;

  constructor(question: string, answer: string) {
    this.question = question;
    this.answer = answer;
  }
}

export const VERIFICATION_FAQ_ITEMS: VerificationFaqItem[] = [
  new VerificationFaqItem(
    '用 Lindo 需要开梯子/代理吗？',
    '默认「代理优先」优先走系统代理或 VPN（确保代理软件里 linux.do 与 challenges.cloudflare.com 走同一固定节点，不要开自动测速频繁跳 IP，体验和阅读数据同步最稳），未开代理时不会静默回退内置直连。如无代理确需浏览，可手动切换「内置直连」并配合代理自行切换使用。'
  ),
  new VerificationFaqItem(
    '验证框一直转圈刷不出来，或浏览器点完“允许”回 Lindo 还是登不上？',
    '当前代理的“分流规则”把 L 站和验证码拆到了不同线路。建议把代理软件从“规则模式”切到「全局模式（Global）」，或将 linux.do 与 challenges.cloudflare.com 放入同一策略组后完成验证。'
  ),
  new VerificationFaqItem(
    '刚过完验证，刷几下又弹验证或提示请求频繁（429）？',
    '说明当前代理节点共用人数太多、开启了“自动测速换节点”（中途变 IP 会让刚过的验证失效），或同一节点下论坛走 IPv4、验证码走 IPv6 触发了双栈校验不一致（此时切全局模式无效）。建议在代理软件中关闭 IPv6（如 ipv6: false / ipv4_only）、固定干净单节点，并保持「代理优先」。'
  ),
  new VerificationFaqItem(
    '验证界面字体异常或勾选框显示小圆点怎么办？',
    '部分系统自定义字体或深色反色会影响验证码渲染：建议暂时恢复系统默认字体后重试。'
  ),
  new VerificationFaqItem(
    '校园网 / 公司内网直连也连不上怎么办？',
    '部分内网屏蔽了公共加密 DNS（223.5.5.5 / 1.12.12.12），可先切换手机热点完成登录。'
  )
];

/**
 * 1:1 复刻 Android `VerificationFaqCollapsibleCard`（可折叠 5 条登录与验证常见问题）。
 */
@Component
export struct VerificationFaqCollapsibleCard {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop enableAnimations: boolean = true;
  @Prop initialExpanded: boolean = false;

  @State private expanded: boolean = false;

  aboutToAppear(): void {
    this.expanded = this.initialExpanded;
  }

  private expandTransition(): TransitionEffect {
    if (!this.enableAnimations || this.palette.isLightweight) {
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
    Column({ space: 0 }) {
      Row({ space: 6 }) {
        LinDoIcon({ name: 'InfoCircle', sizeVp: 14, color: this.palette.inkSecondary })
        Text('登录与验证常见问题')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.inkPrimary)
          .layoutWeight(1)
        Text(this.expanded ? '收起' : '展开')
          .fontSize(11.5)
          .fontColor(this.palette.inkTertiary)
      }
      .width('100%')
      .constraintSize({ minHeight: 38 })
      .padding({ left: 10, right: 10, top: 8, bottom: 8 })
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        this.expanded = !this.expanded;
      })

      if (this.expanded) {
        Column({ space: 10 }) {
          Divider().strokeWidth(0.5).color(this.palette.hairline)
          ForEach(VERIFICATION_FAQ_ITEMS, (item: VerificationFaqItem, idx: number) => {
            Column({ space: 3 }) {
              Text((idx + 1).toString() + '. ' + item.question)
                .fontSize(12.2)
                .lineHeight(17)
                .fontWeight(600)
                .fontColor(this.palette.inkPrimary)
                .width('100%')
              Text(item.answer)
                .fontSize(11.8)
                .lineHeight(17)
                .fontColor(this.palette.inkSecondary)
                .width('100%')
              if (idx < VERIFICATION_FAQ_ITEMS.length - 1) {
                Divider()
                  .strokeWidth(0.5)
                  .color(withHexAlpha(this.palette.hairline, 'B2'))
                  .margin({ top: 7 })
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }, (item: VerificationFaqItem) => item.question)
        }
        .width('100%')
        .padding({ left: 10, right: 10, bottom: 10 })
        .transition(this.expandTransition())
      }
    }
    .width('100%')
    .margin({ top: 4 })
    .borderRadius(this.palette.isLightweight ? 0 : 10)
    .backgroundColor(this.palette.subtleSurface)
    .border({ width: 0.5, color: this.palette.hairline })
  }
}

/**
 * 1:1 复刻 Android `VerificationFaqSheetDialog`（登录/验证弹窗顶栏 `(i)` 触发的常见问题弹窗）。
 */
@Component
export struct VerificationFaqSheetDialog {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop enableAnimations: boolean = true;
  onDismiss: () => void = () => {};

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .onClick(() => {
          this.onDismiss();
        })

      Column({ space: 0 }) {
        Row({ space: 8 }) {
          LinDoIcon({ name: 'InfoCircle', sizeVp: 16, color: this.palette.brandGold })
          Text('登录与验证常见问题')
            .fontSize(14)
            .fontWeight(600)
            .fontColor(this.palette.inkPrimary)
            .layoutWeight(1)
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'Close', sizeVp: 17, color: this.palette.inkSecondary })
          }
          .width(44)
          .height(44)
          .accessibilityText(LinDoCopy.CLOSE)
          .onClick(() => {
            this.onDismiss();
          })
        }
        .width('100%')
        .constraintSize({ minHeight: 46 })
        .padding({ left: 16, right: 4 })
        .alignItems(VerticalAlign.Center)

        Divider().strokeWidth(0.5).color(this.palette.hairline)

        Scroll() {
          Column({ space: 10 }) {
            ForEach(VERIFICATION_FAQ_ITEMS, (item: VerificationFaqItem, idx: number) => {
              Column({ space: 3 }) {
                Text((idx + 1).toString() + '. ' + item.question)
                  .fontSize(12.2)
                  .lineHeight(17)
                  .fontWeight(600)
                  .fontColor(this.palette.inkPrimary)
                  .width('100%')
                Text(item.answer)
                  .fontSize(11.8)
                  .lineHeight(17)
                  .fontColor(this.palette.inkSecondary)
                  .width('100%')
                if (idx < VERIFICATION_FAQ_ITEMS.length - 1) {
                  Divider()
                    .strokeWidth(0.5)
                    .color(withHexAlpha(this.palette.hairline, 'B2'))
                    .margin({ top: 7 })
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }, (item: VerificationFaqItem) => item.question)
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 12, bottom: 14 })
        }
        .constraintSize({ maxHeight: 440 })
        .friction(HARMONY_LIST_FRICTION)
        .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
        .edgeEffect(EdgeEffect.Spring)
      }
      .width('92%')
      .constraintSize({ maxWidth: 420 })
      .borderRadius(this.palette.isLightweight ? 0 : 16)
      .backgroundColor(this.palette.elevatedCardSurface)
      .border({ width: 0.5, color: this.palette.hairline })
      .shadow({ radius: 18, color: '#33000000', offsetX: 0, offsetY: 6 })
    }
    .width('100%')
    .height('100%')
  }
}
