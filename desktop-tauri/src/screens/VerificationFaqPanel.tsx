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
      "不用，国内网络推荐直接裸连。Lindo 内置了免代理直连通道（DoH + ECH），使用自己的宽带/5G 独享 IP，比共用代理节点更稳、更少弹验证。",
  },
  {
    question: "验证框一直转圈刷不出来，或浏览器点完“允许”回 Lindo 还是登不上？",
    answer:
      "当前代理的“分流规则”把 L 站和验证码拆到了不同线路。任选一种即可解决：① 点弹窗里的「切换内置直连」，让 Lindo 自动绕开代理直连；② 若仍想走代理，把代理软件从“规则模式”临时切到「全局模式（Global）」，过完验证即可。",
  },
  {
    question: "刚过完验证，刷几下又弹验证或提示请求频繁（429）？",
    answer:
      "说明当前代理节点共用人数太多，或开启了“自动测速换节点”（中途变 IP 会让刚过的验证失效）。建议切到「内部默认」，或固定一个干净单节点。",
  },
  {
    question: "安卓端验证界面文字全变成小圆圈 ○○○○ 怎么办？",
    answer:
      "部分手机自定义字体与测试版系统 WebView 的兼容问题：① 先切到「内部默认」（干净 IP 大多免弹验证直接进站）；② 若仍需验证，恢复手机默认系统字体，或卸载 Android System WebView Beta 更新。",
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

