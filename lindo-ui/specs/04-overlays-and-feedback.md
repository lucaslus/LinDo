# L4 · 弹层与状态反馈契约（Overlays & Feedback Spec）

## 1. `ModalShell` (`LD-MODAL`)
- **唯一居中弹窗标准骨架**（导出、举报、外链确认、书签编辑、更新提示、登录、快捷指南等全部统一走此组件）：
  - 宽度档位：`compact (420)` / `standard (460)` / `search (640)`。
  - 圆角：`radius.md (14)`（轻量模式 `6`）；表面 `elevatedSurface` + `0.5 hairline` + `shadowModal`。
  - 高度：**一律弹性贴合内容** `max-h: min(640, 84vh)`，主体区内部可滚，杜绝写死高度留黑洞。
  - 顶栏：`min-h: 46` + 底部 `0.5 hairline` + 左标题 `title (17)` + 右置统一关闭按钮。
  - 底栏：右对齐 `Button` 组合（次操作 `tonal` + 主操作 `primary` / `danger`，统一 `xs` 圆角，大字号自动换行）。
- **平台硬约束**：
  - Web/React：强制 `createPortal(..., document.body)`、`role="dialog"`、`aria-modal="true"`、遮罩 `onMouseDown` 关闭、`Escape` 关闭。
  - Compose：强制包裹字体缩放与 `usePlatformDefaultWidth = false`，禁止裸 `AlertDialog`。
  - iOS：iPad/Mac 居中 `ModalShell`；iPhone 优先平滑映射为原生 `BottomSheet (.sheet)`。

## 2. `BottomSheet` (`LD-SHEET`)
- 顶圆角 `radius.md (14)`（轻量 `0`），顶部居中 `32 × 3.5` 轻拖柄，表面 `elevatedSurface`（**禁止毛玻璃**）。
- 高度自适应内容至 `max-h: 85vh`；内部选项必须使用 `ListRow` / `RadioGroup` 平铺，禁止内嵌独立边框卡片。

## 3. `PopoverMenu` (`LD-POPOVER`) & `Tooltip` (`LD-TOOLTIP`)
- `PopoverMenu`：`radius.sm (10)`（轻量 `6`），Portal 锚定自动防越界；菜单项使用紧凑行（桌面 `32–34`，移动 `44`），破坏性项着 `danger` 色。轻量 2–4 项操作优先用 `PopoverMenu`，不弹全屏大模态。
- `Tooltip`：仅桌面悬停/聚焦展示，纯短文 + 可选 `Kbd`，禁止塞交互按钮。

## 4. `ConfirmDialog` (`LD-CONFIRM`)
- 基于 `ModalShell (compact 420)`；破坏性操作确认钮使用 `danger`，常规确认使用 `primary`；文案写明明确对象与结果。

## 5. `StatusBanner` (`LD-STATUS-BANNER`)
- 支持 `info` / `verify` / `warning` / `error` / `success` 五种语义：
  - **`verify`（站点验证 / 安全确认 / 冷却等待）绝对铁律**：使用独立非红暖金/琥珀 `verifyTint`（浅色 `#92400E` / 深色 `#FCD34D`，全浅色预设与主题包均满足 WCAG AA `>= 4.5:1`，与品牌主色解绑，即便切换至 `IDEAL_RED` 也永不染红）+ `verifyBg (subtleSurface)` + 盾牌图标 + 中性 `tonal` 操作按钮，**永远不得渲染成红色报错框或红色按钮**，文案面向用户说人话（不出现 `429` / `Cookie` / `Token` 等内部词）。
  - `error`：仅真实失败使用 `dangerBg` + `danger` + 就地“重试”操作。
  - 禁止在任何状态横幅上叠 `backdrop-filter` 毛玻璃。

## 6. `ToastAndOverlayStack` (`LD-TOAST`) & `EmptyState` (`LD-EMPTY`)
- `Toast`：单行胶囊 `whitespace-nowrap`，通过 `BottomOverlayStack` 单一垂直优先级队列调度，与登录过期提醒、验证条、阅读器胶囊永不重叠。
- `EmptyState`：默认克制单行说明 + 可选轻按钮；仅宽敞主视图允许挂可选插画位。
