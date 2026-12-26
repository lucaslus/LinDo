# 04 · AI Agent 使用与评审手册（Agent Playbook）

本手册是 [`AGENTS.md`](../AGENTS.md) 的操作级补充，面向在日常开发中由 AI Agent 编写或审查 Lindo 界面的场景。

---

## 1. 给 AI Agent 的标准启动提示词模板

当你派发任务给任意 Coding Agent 开发某个新页面/新弹窗时，可直接附带以下片段：

```markdown
请严格基于 `lindo-ui/` 设计系统开发本次 UI：
1. 先读取 `lindo-ui/AGENTS.md` 与 `lindo-ui/specs/component-registry.json`。
2. 所有颜色、圆角、字阶、间距必须来自 `lindo-ui` 生成的平台 Token，禁止硬编码 hex。
3. 按 `AGENTS.md` 中的组件选型决策树选型，严格遵守 9 条设计红线（特别是：验证态永不标红、弹窗内互斥项用平铺 RadioGroup 禁止边框卡片套娃、图标与 IconButton 无多余背景框、移动端触控热区 >= 44）。
4. 提交前在 `lindo-ui/` 下运行 `npm run verify:ssot`。
```

---

## 2. 常见场景的四端正确写法对照

### 场景 A：站点验证 / 安全确认提示（红线 #4：永不标红）
- **React**：`<LindoStatusBanner kind="verify" title="需要完成站点安全确认" actionLabel="去验证" onAction={onVerify} />`
- **Compose**：`LindoStatusBanner(kind = LindoStatusKind.Verify, title = "需要完成站点安全确认", actionLabel = "去验证", onAction = onVerify)`
- **ArkUI**：`LindoStatusBanner({ kind: 'verify', title: '需要完成站点安全确认', actionLabel: '去验证', onAction: onVerify })`
- **SwiftUI**：`LindoStatusBanner(kind: .verify, title: "需要完成站点安全确认", actionLabel: "去验证", onAction: onVerify)`

### 场景 B：弹窗内 3–4 个互斥单选项（红线 #2：去卡片套娃）
- ❌ 错误：在弹窗里放 3 张带 `border` + `rounded-xl` 的大卡片，再配底部全宽亮黄色胶囊按钮。
- ✅ 正确：`LindoModalShell(size="standard")` + 内部平铺 `LindoRadioGroup`（0.5 细分隔）+ 底栏右对齐 `LindoButton(variant="tonal", "取消")` + `LindoButton(variant="primary", "确认")`。

### 场景 C：日期选择与范围筛选（红线 #5 & 原生顺应）
- ❌ 错误：写死 `82dp` 宽度 + `18dp` 加减小按钮，或弹出默认 28dp 蓝紫色无主题系统弹窗。
- ✅ 正确：使用 `LindoDatePicker`（桌面弹出主题化日历 `Popover`，Android/鸿蒙/iOS 弹出主题化原生 `BottomSheet` 日期选择器），快捷预设用 `LindoChip` 且 ≤ 6 枚。

---

## 3. Agent 自动化验收清单（Code Review Gate）

在交付任何组件 PR 前，Agent 必须逐条核验：
1. `node tooling/build-tokens.mjs --check` 通过（四端 Token 零漂移）。
2. `node tooling/check-design-guard.mjs` 通过（SSOT 完整、注册表完整、红线扫描零违规）。
3. 覆盖 4 组极端视觉组合：**深色标准 / 浅色标准 / 轻量极简 / `1.28x` 最大字号**。
4. 移动端全部交互件命中热区 `≥ 44dp/vp/pt`；桌面端全部弹层 Portal 到 `document.body` 且支持 `Escape` 关闭与 `:focus-visible`。
5. 未出现任何硬编码 hex、未出现未定义 CSS 变量、未将零度娘或毛玻璃越界使用。
