# L1 · 基础原子件契约（Primitives Spec）

## 1. `Button` (`LD-BTN`)
- **Variants**：
  - `primary`：`publishBg` 底色 + `publishFg` 文字，全页/全弹窗最多 1 个主提交按钮。
  - `tonal`：`subtleSurface` 底色 + `0.5 hairline` 描边 + `inkPrimary` 文字（次操作、取消、次级导出）。
  - `ghost`：透明底色 + `hoverOverlay` / `pressOverlay`（工具栏轻操作）。
  - `danger`：`dangerBg` + `danger` 文字（破坏性操作）；高危二次确认主钮允许 `danger` 填底 + `onDanger`。
- **Sizes**：
  - `sm`：桌面 `min-h: 30px` / 移动视觉 `34dp` + `44dp` 热区。
  - `md`（默认）：桌面 `min-h: 34px` / 移动 `min-h: 44dp`。
- **Shape**：统一 `radius.xs (6)`（轻量模式 `0`）。**严禁弹窗底栏使用 `pill` 胶囊按钮**。
- **States**：`loading` 态以 `14px` 纯线性 `Spinner` 替换前置图标且锁宽度防抖动；`disabled` 态 `opacity: 0.45`；单行 `white-space: nowrap` 禁止拆行。

## 2. `IconButton` (`LD-ICON-BTN`)
- 图标视觉尺寸默认 `16–18`，移动端必须具备 `≥ 44` 透明命中区域，桌面端 `≥ 30–32`。
- 强制要求无障碍标签（Web `aria-label` / Compose `contentDescription` / SwiftUI `accessibilityLabel`）。

## 3. `Badge` (`LD-BADGE`)
- **Kinds**：`dot`（`7–8px` 纯点）、`count`（`pill` 数字角标，超过 99 显示 `99+`）、`trustLevel`（强制格式化 `Lv.{n}`）、`semantic`（`success` / `warning` / `danger` / `info`）。
- 颜色严格来自语义 Token，禁用硬编码天青 `#0EA5E9` 或杂红；状态点禁用无条件 `animate-pulse`。

## 4. `Chip` (`LD-CHIP`)
- 统一 `radius.xs (6)`（轻量 `0`），字阶 `caption (12)`。
- 支持 `selected`（`activeChipBg` + `activeChipFg` + 可选勾选图标）与 `onRemove`（带清晰关闭图标，热区不小于 24px 桌面 / 36dp 移动）。
- 同行所有芯片必须同一圆角体系，禁用 `6px` 与 `pill` 混排。

## 5. `Avatar` (`LD-AVATAR`)
- 尺寸档位：`xs (20)` / `sm (28)` / `md (36)` / `lg (48)` / `xl (64)`。
- 形态支持 `circle`（默认）与 `rounded`（适配站点特定规则）；图片失败时平滑降级为中性底色 + 用户名首字母。

## 6. `Spinner` (`LD-SPINNER`)、`Skeleton` (`LD-SKELETON`)、`Kbd` (`LD-KBD`)
- `Spinner`：纯细线旋转弧（`14 / 18 / 24`），`reduceMotion` 下改为低频稳态指示；**绝不放零度娘**。
- `Skeleton`：`subtleSurface` 低对比占位条，禁止高对比刺眼扫光。
- `Kbd`：仅桌面/外接键盘场景显示，等宽字体 `11.5–12` + `subtleSurface` + `0.5 hairline` + `radius.xs`。

## 7. `ProgressBar` (`LD-PROGRESS`)
- 确定性（`progress ∈ [0, 1]`）与不确定性（`null / < 0`）线性进度条；轨道 `subtleSurface` / `tonalPill`，填充按语义 `tone`（`accent` / `success` / `warning` / `danger` / `neutral`）着色，默认高 `4`，轻量模式收敛为直角。
- 可选顶部 `label` 与右侧 `showPercent`（强制 `tabular-nums`）；不确定性扫光遵守 `reduceMotion`，鸿蒙端复用 `LindoSharedMotionTicker`。

## 8. `RefreshButton` (`LD-REFRESH-BTN` · `LD-211` 功能性转圈契约)
- 区分「功能性加载反馈转圈（刷新按钮 `keepSpinOnReduceMotion = true` 默认常转）」与「装饰性循环动画（随 `reduceMotion` 关闭）」：`shouldAnimate = (animated ?? defaults.loadingAnimated) && (keepSpinOnReduceMotion || !reduceMotion)`。
- 支持 `resetKey` 变更时立即清空短暂 `Check` 回执，并四端统一 `size`/`buttonSize`（移动端外层热区恒 `≥ 44`）。
