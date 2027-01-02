// @contract
// Owned state:    expanded FAQ item index
// Inputs/Events:  VerificationFaqPanel, VERIFICATION_FAQ_ITEMS
// Forbidden:      network calls inside FAQ panel
// Log tag:        [desktop.screens.verify_faq]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/verificationRecovery.test.ts

import { useState } from "react";
import {
LinDoIcons
} from "../components/LinDoIcons";


export const VERIFICATION_FAQ_ITEMS: ReadonlyArray<{ question: string; answer: string }> = [
  {
    question: "用 Lindo 需要开梯子/代理吗？",
    answer:
      "默认「代理优先」优先走系统代理或 VPN（确保代理软件里 linux.do 与 challenges.cloudflare.com 走同一固定节点，不要开自动测速频繁跳 IP，体验和阅读数据同步最稳），未开代理时不会静默回退内置直连。如无代理确需浏览，可手动切换「内置直连」并配合代理自行切换使用。",
  },
  {
    question: "验证框一直转圈刷不出来，或浏览器点完“允许”回 Lindo 还是登不上？",
    answer:
      "当前代理的“分流规则”把 L 站和验证码拆到了不同线路。建议将代理软件从“规则模式”切到「全局模式（Global）」，或把 linux.do 与 challenges.cloudflare.com 放入同一策略组后过验证。",
  },
  {
    question: "刚过完验证，刷几下又弹验证或提示请求频繁（429）？",
    answer:
      "说明当前代理节点共用人数太多、开启了“自动测速换节点”（中途变 IP 会让刚过的验证失效），或同一节点下论坛走 IPv4、验证码走 IPv6 触发了双栈校验不一致（此时切全局模式无效）。建议在代理软件中关闭 IPv6（如 ipv6: false / ipv4_only）、固定干净单节点，并保持「代理优先」。",
  },
  {
    question: "安卓端验证界面文字全变成小圆圈 ○○○○ 怎么办？",
    answer:
      "部分手机自定义字体与测试版系统 WebView 的兼容问题：建议恢复手机默认系统字体，或卸载 Android System WebView Beta 更新后重试。",
  },
  {
    question: "校园网 / 公司内网直连也连不上怎么办？",
    answer:
      "部分内网屏蔽了公共加密 DNS（223.5.5.5 / 1.12.12.12），可先切换手机热点完成登录。",
  },
];

export function VerificationFaqPanel({
  initiallyOpen = false,
  compact = false,
}: {
  initiallyOpen?: boolean;
  compact?: boolean;
}) {
  const [open, setOpen] = useState(initiallyOpen);
  return (
    <div
      data-testid="verification-faq-panel"
      className={compact ? "mt-2 rounded-xl overflow-hidden" : "mt-2.5 rounded-xl overflow-hidden"}
      style={{
        backgroundColor: "var(--subtle-surface)",
        border: "0.5px solid var(--hairline)",
      }}
    >
      <button
        type="button"
        data-testid="verification-faq-toggle"
        onClick={() => setOpen((v) => !v)}
        className="lindo-interactive flex w-full items-center justify-between gap-2 px-3 py-2 text-left text-[12px] font-medium cursor-pointer"
        style={{ color: "var(--ink-primary)" }}
      >
        <span className="inline-flex items-center gap-1.5">
          <LinDoIcons.InfoCircle size={13.5} style={{ color: "var(--ink-secondary)" }} />
          <span>登录与验证常见问题</span>
        </span>
        <span className="text-[11px]" style={{ color: "var(--ink-tertiary)" }}>
          {open ? "收起" : "展开"}
        </span>
      </button>
      {open && (
        <div
          data-testid="verification-faq-content"
          className="space-y-2.5 px-3 pb-3 pt-1.5 text-[11.5px] leading-relaxed"
          style={{ borderTop: "0.5px solid var(--hairline)" }}
        >
          {VERIFICATION_FAQ_ITEMS.map((item, idx) => (
            <div key={idx} className="space-y-0.5">
              <div className="font-semibold" style={{ color: "var(--ink-primary)" }}>
                {idx + 1}. {item.question}
              </div>
              <div style={{ color: "var(--ink-secondary)" }}>{item.answer}</div>
            </div>
          ))}
        </div>
      )}
    </div>
  );
}

