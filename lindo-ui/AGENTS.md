# AGENTS.md — Lindo UI 开发与 AI Agent 协作铁律

> 本文件面向所有参与 `lindo-ui` 组件研发、文档维护，以及未来在 Lindo 各端业务中使用 `lindo-ui` 的 AI Coding Agent（Claude / Codex / Gemini / Antigravity 等）。**在写任何 UI 代码前必须先读本文件。**

---

## 1. 先查注册表，再写代码（禁止自由发挥）

1. **查 Token**：所有颜色、圆角、字阶、间距、热区、动效均源自 [`tokens/`](./tokens/)（全部附带 `tokens/schemas/*.schema.json` 严格结构校验）。**严禁手动修改任何 `packages/*/tokens/*` 生成文件**；如需调整视觉数值，必须先改 `tokens/*.json` 或 `tokens/packs/*.pack.json`，再运行全量同步命令：
   ```bash
   cd lindo-ui
   npm run tokens:build   # 编译 tokens + community + theme-packs 到四端
   npm run icons:build    # 同步 157 矢量图标到四端
   ```
2. **查组件**：动手前先读 [`specs/component-registry.json`](./specs/component-registry.json)（含四端 `symbol`、`sourcePath`、核心 `props` 与 `antiPatterns`）与对应 `specs/0*.md` 契约文件；**凡涉及 Logo 或加载态（Loading）改动，必读 [`docs/guides/logo-and-loading-unification.md`](./docs/guides/logo-and-loading-unification.md)**（全端唯一入口，禁止再散落自造或引用旧全身立绘 PNG）。
3. **统一自动化定位契约**：四端核心交互组件支持统一测试定位 ID——Web `data-testid`（`testId`）、Compose `Modifier.testTag(...)`（`testTag`）、Harmony `.id(...)`（`testId`）、iOS `.accessibilityIdentifier(...)`（`accessibilityIdentifier`），命名统一为 `lindo.<component>.<slot>`。
4. **查完必跑全量自证门禁**：每次改动 `lindo-ui/` 后，按受影响端执行对应最小验证命令：
   ```bash
   # SSOT 严格 Schema、注册表与红线机器可读门禁（必跑）
   node tooling/validate-schema.mjs && npm run verify:ssot && node tooling/check-design-guard.mjs --json

   # SSOT 工具链回归单测（semantic $ref 穿透 + 原型链拒绝 + RGBA Verify-Never-Red + B-4 树摇验证）
   npm run test:ssot

   # Web React + Playground
   npm run typecheck:react && npm run test:react && npm run build:playground

   # Android / KMP Compose（自动定位本机 JDK 21，禁止硬编码个人路径）
   JAVA_HOME="$(/usr/libexec/java_home -v 21)" \
     ../gradlew -p packages/compose compileReleaseKotlinAndroid desktopTest --console=plain

   # HarmonyOS NEXT ArkUI（Node 单测 + DevEco hvigorw HAR 实编）
   npm run test:harmony && npm run build:harmony-har

   # iOS / macOS SwiftUI
   npm run test:swift
   ```

---

## 2. 组件选型决策树（杜绝过度包装与 AI 味）

```text
用户需要做什么？
├─ 浏览/选择一条内容（帖子、通知、榜单、账号、固定帖）
│   └─ 用 LindoListRow 平铺 + 0.5 细分隔（严禁每行套独立圆角浮卡）
├─ 修改开关或低频设置项
│   ├─ 即时布尔开关 → LindoSwitchSettingRow（整行可点，立即生效）
│   └─ 2–5 项单选/外观设置 → LindoExpandableSettingRow 就地展开（不单开新页，不重复标题）
├─ 在 2–4 个互斥模式间切换（综合/用户、今日/本周、标准/轻量）
│   └─ 用 LindoSegmentedControl（严禁外胶囊套内胶囊）
├─ 在弹窗/抽屉内选 2–6 个互斥项（导出范围、举报原因、通知级别）
│   └─ 用 LindoRadioGroup 平铺单选行（严禁堆叠 3–4 张带框圆角大卡片）
├─ 需要临时浮层交互
│   ├─ 2–5 个轻量菜单/复制/排序动作 → LindoPopoverMenu（绝不弹全屏黑幕）
│   ├─ 移动端选择/日期/列表抽屉 → LindoBottomSheet（iOS 用原生 .sheet）
│   └─ 桌面居中交互/跨端关键确认 → LindoModalShell / LindoConfirmDialog
└─ 展示状态或异常
    ├─ 站点验证 / 过盾 / 冷却等待 → LindoStatusBanner(kind="verify")（中性底色 + 盾牌，永不标红）
    ├─ 真实失败可重试 → LindoStatusBanner(kind="error") + 就地重试按钮
    └─ 短暂操作回执 → LindoToast（接入 BottomOverlayStack，禁写死坐标）
```

---

## 3. 九条不可逾越的设计红线（Hard Redlines）

| # | 红线 | 违规示例 ❌ | 正确做法 ✅ |
| --- | --- | --- | --- |
| **1** | **禁止裸用未封装系统弹层** | Compose 裸 `AlertDialog`/`ModalBottomSheet`（默认 28dp）；React 弹窗不经 `createPortal(..., document.body)` | 一律走 `LindoModalShell` / `LindoBottomSheet` / `LindoPopoverMenu` |
| **2** | **禁止卡片套娃与胶囊底栏** | 居中弹窗内再叠 3 张圆角边框单选卡 + 底部全宽胶囊按钮 | 弹窗内部用 `LindoRadioGroup` 轻分隔；底栏右对齐 `LindoButton` (`xs 6px`) |
| **3** | **禁止硬编码色值与非法变量** | `#1E222B`、`#0EA5E9`、`#EF4444`、`bg-red-500`、`accent-amber-400`、`var(--on-accent)` | 一律读生成好的语义 Token（`--lindo-*` / `palette.semantic.*`） |
| **4** | **站点验证/冷却永不标红** | 把 Cloudflare 安全确认或等待冷却渲染成红色报错框 | `LindoStatusBanner(kind="verify")`：`verifyBg` + `verifyTint` + 盾牌图标 |
| **5** | **禁止死高度与死空白黑洞** | 输入框写死 `h-[34px]`；弹窗写死 `h-[620px]` 留大片空黑 | `min-height` 兼容 5 档字号；弹层用 `max-height` 弹性贴合内容 |
| **6** | **禁止毛玻璃与零度娘越界** | 弹窗/抽屉/状态条加 `backdrop-filter`；按钮加载和分页放弹跳零度娘 | 毛玻璃仅限 `LindoFloatingGlassBar` 白名单；加载统一用纯线性 `LindoSpinner` |
| **7** | **禁止裸原生 Checkbox 与伪图标** | 直接写可见 `<input type="checkbox">`；用 `›` `✓` `▶` `×` 字符代替图标 | 统一用 `LindoCheckbox` / `LindoSwitch` 与 `LindoIcon` 矢量图标 |
| **8** | **所有辅助槽位默认选填，缺省自动居中** | 强制传 `description` / `subtitle` / `icon`，或省略描述后单选圈/图标仍顶对齐偏歪 | 副文案、图标、操作栏一律选填；缺失副文案时自动垂直居中收敛留白 |
| **9** | **禁止给图标与 IconButton 套多余背景框** | 菜单前导图标套圆角灰底方块（`32×32 subtleSurface`）；顶栏/工具栏 `IconButton` 或 `(i)` 图标常驻圆底框 | 几乎所有图标与 `IconButton` 裸露呈现（仅透明热区 + 轻悬停/按压态）；菜单图标适度放大至与标题字体视觉等大（`18–20`），仅主 CTA、毛玻璃浮栏、徽章芯片与头像占位允许底色容器 |

---

## 4. 四端专属工程守则

- **Web / React (`@lindo/ui-react`)**：
  - 零重第三方 UI 依赖，纯 React 19 + TypeScript + Tailwind CSS v4 + `--lindo-*` CSS 变量。
  - 所有 `position: fixed` 弹层/菜单/Toast/划词条必须 Portal 到 `document.body`；静止布局容器禁止挂 `transform` 或 `contain: layout|paint`。
  - 所有输入框键盘提交必须拦截 IME 组字态（`e.nativeEvent.isComposing`）。
- **Android / KMP (`lindo-ui-compose`)**：
  - 单个 `@Composable` 必须保持精简（严格低于 `62,500 B` JVM 字节码门禁红线与 `200` DEX 寄存器上限），复杂组件按槽位拆分私有子 Composable。
  - 所有移动端可点控件必须保证 `heightIn(min = 44.dp)` / `48.dp` 点击热区（视觉可紧凑）。
  - 弹层自动接管五档字号缩放，避免系统字体与自定义字体二次叠乘。
- **移动端三端统一契约（Android / HarmonyOS NEXT / iOS）**：
  - `packages/compose`、`packages/harmony-arkui`、`packages/ios-swiftui` 共享同一套移动端组件能力、可选槽位缺省居中与交互流转；新增或修改移动端组件时须三端保持 1:1 对齐，禁止按旧页面分叉写法各自演进。
- **HarmonyOS NEXT (`@lindo/ui-arkui`)**：
  - 严守 ArkTS 强类型：**禁止 `any`/`unknown`、禁止无类型对象字面量、禁止动态属性增删**，并避开 `CustomComponent` 保留属性名（统一用 `isEnabled` / `buttonSize` / `headerSize` / `modalSize`）。
  - 视觉尺寸用 `vp`、字体用 `fp`，触控热区 `≥ 44vp`，矢量图标用 `LengthMetricsUnit.PX` + `Path2D`，底部抽屉封装原生 `bindSheet`（`BlurStyle.NONE`）。
- **iOS / macOS (`LindoUI`)**：
  - 纯 Swift 5.9+ `Sendable` + SwiftUI 原生修饰符风格（`EnvironmentValues`、`Layout`、`Canvas`）。
  - 顺应 Apple HIG：iPhone 优先 `.sheet(.presentationDetents)` 与原生 `DatePicker(.graphical)`，触控热区 `≥ 44pt`。

---

## 5. 反 AI 味自检清单（交付前必问）

- 这块区域如果去掉外层圆角卡片边框，只用间距和 `0.5` 细线，是不是更干净？
- 文案里有没有出现空洞宣传口号或 `429 / Cookie / Token / 内存中` 等内部实现词？
- 是否测试了 **深色 / 浅色 / 轻量极简模式 / 1.28x 最大字号** 四个极端状态？
