# 03 · 架构设计指南（Architecture）

## 1. 为什么选择「四端各自一套原生库」，而不是跨端共享一套 UI？

| 方案 | 常见痛点 | `lindo-ui` 的解法 |
| --- | --- | --- |
| 强行 WebView / 跨端画布统一四端 UI | 桌面端缺键鼠密度、iOS 丢原生手势与 `.sheet` 物理阻尼、鸿蒙难适配原生 ArkUI 渲染与折屏规范 | **每一端用各自最地道的原生技术栈编写独立组件库** |
| 四端各自自由发挥写样式 | 颜色漂移、圆角分裂、同类弹窗长出 6 种样子、AI 每次生成一套新风格 | **单一 JSON Token 真相源 + 自动编译到四端 + 统一组件契约 + Agent 门禁** |

结论：**视觉语言、语义 Token、组件契约与红线 100% 统一；组件代码与系统交互 100% 原生解耦。**

---

## 2. 分层依赖图

```text
           tokens/*.json  (L0: Single Source of Truth)
                 │
                 ▼  tooling/build-tokens.mjs (Zero-dep compiler)
   ┌─────────────┼──────────────┬──────────────┐
   ▼             ▼              ▼              ▼
web-react     compose     harmony-arkui   ios-swiftui
(@lindo/     (:lindo-ui-   (@lindo/       (LindoUI
 ui-react)    compose)      ui-arkui)      SwiftPM)
   │             │              │              │
   └─────────────┴──────────────┴──────────────┘
       All governed by:
       • specs/component-registry.json & specs/*.md
       • AGENTS.md & docs/04-agent-playbook.md
       • tooling/check-design-guard.mjs
```

---

## 3. 各端包边界与零耦合约定

1. **当前阶段独立演进**：`lindo-ui/` 暂放在主仓库根目录，**不写入主工程的 `settings.gradle.kts`、`desktop-tauri/package.json` 或 `harmony-app/oh-package.json5`**，与主线业务发版完全隔离、零干扰。
2. **随时可一键拆出独立仓库**：`lindo-ui/` 内部只使用相对路径（仅 `tokens/icons.source.json` 记录了上游图标库位置），未来只需 `git subtree split --prefix=lindo-ui` 即可无痛独立为 `lucaslus/lindo-ui` 开源仓，再按各生态包管理器发布：
   - Desktop / Web：`@lindo/ui-react`（npm / pnpm workspace）
   - Android / KMP：`do.linux.lindo:lindo-ui-compose`（Gradle / Maven Local / Maven Central）
   - HarmonyOS NEXT：`@lindo/ui-arkui`（ohpm HAR）
   - iOS / macOS：`LindoUI`（Swift Package Manager Git Tag）

---

## 4. 平台技术红线对齐

- **Web/React**：零重 UI 依赖，Tailwind v4 + CSS Variables + 自研无障碍原语，Portal 挂 `document.body`，Vitest + Chrome CDP 布局校验。
- **Compose (KMP)**：每个公共 `@Composable` 严格控制体积（远低于 `62,500 B` JVM 字节码与 `200` DEX 寄存器门禁上限），避免 AGP D8 寄存器截断崩溃；提供 JVM headless UI 单测。
- **HarmonyOS (ArkUI)**：严格符合 ArkTS 类型规范（零 `any`、显式类与接口），采用标准 HAR 目录结构 `src/main/ets/` + `Index.ets` 统一导出。
- **iOS (SwiftUI)**：Swift 5.9+ `Sendable`，支持 iOS 16+ / macOS 13+，使用 `EnvironmentValues` 注入 `LindoTheme`，不依赖任何第三方 CocoaPods/SPM 库。
