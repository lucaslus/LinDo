# Lindo UI

> **克制、内容优先的多端原生设计系统与组件库**  
> 一份设计真相源（Tokens + 视觉语言 + 组件契约 + Agent 规范）→ 四套完全独立、100% 顺应各自平台生态的原生组件库。

---

## 核心理念：同语异构（「三统一，一原生」）

`lindo-ui` **不做**妥协手感的跨端 UI 渲染层套壳，而是将 **设计真相源** 与 **平台原生实现** 清晰分层：

| 层次 | 跨端策略 | 承载目录 |
| --- | --- | --- |
| **设计 Token 字典** | 100% 单一真相源，脚本自动编译到四端 | [`tokens/`](./tokens/) + [`tooling/build-tokens.mjs`](./tooling/build-tokens.mjs) |
| **视觉语言与组件契约** | 100% 统一命名心智、结构与 8 条红线 | [`docs/`](./docs/) + [`specs/`](./specs/) + [`AGENTS.md`](./AGENTS.md) |
| **组件库代码实现** | **每端一套独立原生包**，遵循各生态最佳实践 | [`packages/`](./packages/) |
| **导航与系统交互** | 100% 尊重原生平台习惯（桌面居中窗 / iOS 原生 `.sheet` / Android & 鸿蒙抽屉与手势） | 各端独立 Package 内部 |

---

## 四端原生包矩阵

| 平台 | 技术栈 | 包名 / 坐标 | 路径 | 当前状态 |
| --- | --- | --- | --- | --- |
| **Desktop / Web** | React 19 + TypeScript + Tailwind CSS v4 | `@lindo/ui-react` | [`packages/web-react`](./packages/web-react) | ✅ 已实现（99 组件 + 157 图标 + 富文本 CSS 契约 + 社区真源 + Vitest + Playground） |
| **Android / KMP** | Kotlin Multiplatform + Jetpack Compose | `:lindo-ui-compose`<br>`do.linux.lindo:lindo-ui-compose` | [`packages/compose`](./packages/compose) | ✅ 已实现（99 组件 + 157 图标 + 3 主题包 + Headless UI 测试） |
| **HarmonyOS NEXT** | ArkUI / ArkTS HAR 静态共享包 | `@lindo/ui-arkui` | [`packages/harmony-arkui`](./packages/harmony-arkui) | ✅ 已实现（99 组件 + 157 图标 + 3 主题包 + 严格 ArkTS HAR 实编通过） |
| **iOS / macOS** | Swift 5.9+ / SwiftUI (Swift Package) | `LindoUI` (`import LindoUI`) | [`packages/ios-swiftui`](./packages/ios-swiftui) | ✅ 已实现（99 组件 + 157 图标 + 3 主题包 + SwiftPM 实编与 XCTest 通过） |

---

## 目录结构

```text
lindo-ui/
├── README.md                     # 项目总览与演进路线
├── AGENTS.md                     # AI Agent 专用规范入口（红线、决策树、四端写法）
├── package.json                  # 根校验脚本（零外部依赖）
├── tokens/                       # L0 设计 Token 单一真相源（JSON）
├── tooling/                      # L1 四端 Token 编译器 & 静态设计红线门禁
├── specs/                        # L2 99 个平台无关组件契约 + 机器可读注册表
├── docs/                         # L3 官方视觉语言、主题、架构、Agent 手册与四端指南
├── packages/                     # L4 四端独立原生组件库
└── playground/                   # L5 交互式组件文档与主题调试站（Step 2 启用）
```

---

## 常用命令（零依赖，直接运行）

在 `lindo-ui/` 目录下执行：

```bash
# 从 tokens/*.json 重新编译生成四端原生 Token 源码（CSS/TS, Kotlin, ArkTS, Swift）
npm run tokens:build

# 校验四端生成的 Token 与 SSOT 是否零漂移
npm run tokens:check

# 执行设计系统完整性与 8 条红线静态门禁扫描
npm run guard:check

# 一次跑完全部 SSOT + 门禁校验
npm run verify:ssot
```

---

## 文档导航

- **视觉语言圣经**：[`docs/01-visual-language.md`](./docs/01-visual-language.md)
- **Token 与多维主题体系**：[`docs/02-theming-and-tokens.md`](./docs/02-theming-and-tokens.md)
- **多端同语异构架构与独立拆仓指南**：[`docs/03-architecture.md`](./docs/03-architecture.md)
- **AI Agent 协作与评审手册**：[`AGENTS.md`](./AGENTS.md) · [`docs/04-agent-playbook.md`](./docs/04-agent-playbook.md)
- **全量组件契约（L0–L5，99 件）**：[`specs/component-registry.json`](./specs/component-registry.json) · [`specs/`](./specs/)
- **全端 Logo & Loading 统一接入说明（必读）**：[`docs/guides/logo-and-loading-unification.md`](./docs/guides/logo-and-loading-unification.md)
- **四端接入指南**：[`docs/guides/web-react.md`](./docs/guides/web-react.md) · [`docs/guides/compose.md`](./docs/guides/compose.md) · [`docs/guides/harmony-arkui.md`](./docs/guides/harmony-arkui.md) · [`docs/guides/ios-swiftui.md`](./docs/guides/ios-swiftui.md)
