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
  - **`verify`（站点验证 / 安全确认 / 冷却等待）绝对铁律**：使用独立非红暖金/琥珀 `verifyTint`（浅色 `#92400E` / 深色 `#FCD34D`，全浅色预设与主题包均满足 WCAG AA `>= 4.5:1`，与品牌主色解绑，即便切换至 `IDEAL_RED` 也永不染红）+ 固定中性 `verifyBg`（浅色 `#E5E7EB` / 深色 `#1B202B`，与表面 `subtleSurface` 解绑）+ 盾牌图标 + 中性 `tonal` 操作按钮，**永远不得渲染成红色报错框或红色按钮**，文案面向用户说人话（不出现 `429` / `Cookie` / `Token` 等内部词）。
  - `error`：仅真实失败使用 `dangerBg` + `danger` + 就地“重试”操作。
  - 禁止在任何状态横幅上叠 `backdrop-filter` 毛玻璃。

## 6. `ToastAndOverlayStack` (`LD-TOAST`) & `EmptyState` (`LD-EMPTY`)
- `Toast`：单行胶囊 `whitespace-nowrap`，通过 `BottomOverlayStack` 单一垂直优先级队列调度，与登录过期提醒、验证条、阅读器胶囊永不重叠。
- `EmptyState`：默认克制单行说明 + 可选轻按钮；仅宽敞主视图允许挂可选插画位。

## 7. 加载动效控制与 `PageLoader` (`LD-PAGE-LOADER`) / `LoadStateFooter` (`LD-LOAD-FOOTER`)
- **SSOT 节奏字典**（`tokens/foundation.tokens.json → motion`）：
  - `spinnerMs: 720`（`LindoSpinner` 线性旋转）
  - `refreshSpinMs: 760`（`LindoRefreshButton` 与 `LindoPageLoader` 外环线性光弧）
  - `skeletonPulseMs: 900`（`LindoSkeleton` 低对比轻呼吸）
  - `brandPulseMs: 1400`（`LindoPageLoader` 中心品牌标 `0.84 ↔ 1.0` 轻呼吸）
- **三层动效优先级（四端严格一致）**：
  1. **系统 / 主题 `reduceMotion = true`**（`LindoSpinner` / `LindoSkeleton` / `LindoLoadStateFooter` / `LindoPageLoader` 等装饰性/环境性加载动效永远关闭；`LindoRefreshButton` 按 `LD-211` 保留默认功能性转圈，显式传 `animated = false` 或 `keepSpinOnReduceMotion = false` 时关闭）。
  2. **单组件 `animated`**（`LindoSpinner` / `LindoSkeleton` / `LindoRefreshButton` / `LindoLoadStateFooter` / `LindoPageLoader` 均支持显式控制）。
  3. **主题根全局默认 `defaults.loadingAnimated`**（默认 `true`；允许整站一键静默）。
- **`PageLoader` (`LD-PAGE-LOADER`)**：
  - 面向首屏 / 区块整页加载，默认呈现克制的线性环绕光弧 + `LindoBrandMark`（或 `variant = "spinner"` 纯线性指示器），严格遵守红线 #6（零弹跳吉祥物）。
  - 主题联动优先级：`indicator` 单实例插槽 → 主题根自定义渲染器（Web `components.loading.renderPageIndicator` / Compose `LindoThemeProvider(pageLoaderIndicator = ...)`）→ `ThemePack.extensions["loadingVariant"]` / `extensions["loadingIcon"]` → `defaults.pageLoaderVariant`（默认 `brand`）。
  - `LindoRefreshButton` 额外开放可选自定义图标（Web `iconSpec` / Compose `icon` / Harmony & SwiftUI `iconName`），便于节日/专题主题平滑定制。

## 8. `UploadStatusBar` (`LD-UPLOAD-STATUS` · `LD-212`) & `ExternalLinkDialog` (`LD-EXTERNAL-LINK`)
- **`UploadStatusBar`**：统一发帖/聊天上传反馈条，支持 `pending` / `uploading`（复用 `LindoProgressBar`）/ `failed`（显式 `errorText` + 原地重试 + 关闭，无需手删 Markdown）/ `needsVerify` 四态。**红线 #4 铁律**：`needsVerify` 必须走中性 `verifyBg` + `verifyTint` + `ShieldCheck` + `tonal` 按钮，绝不标红或用 `primary`。
- **`ExternalLinkDialog`**：四端统一 3 档安全枚举 `tier: safe | external | risky`（保留 deprecated `risky` / Web `"normal"` 兼容映射）；`risky` 隐藏「信任该域名」复选框并强制 `warning` 横幅与 `danger` 确认按钮。

## 9. `NewItemsPill` (`LD-NEW-ITEMS-PILL` · `LD-224`)
- 悬浮单行胶囊（「N 条新话题 / 回到最新 / 回到顶部」），强制 `whitespace-nowrap w-max` 与实色 `elevatedSurface + hairline`（禁止毛玻璃）；支持 `bottomClearance` 并直接接入 `LindoBottomOverlayStack` / `LindoOverlayStack` 避让队列，根治 `LD-224` 遮挡消息文字问题。

## 10. `InTopicFindBar` (`LD-FIND-BAR`)、`FloatingEdgeFab` (`LD-EDGE-FAB`)、`EarlierRepliesDivider` (`LD-EARLIER-DIVIDER`)、`ActionSheet` (`LD-ACTION-SHEET`)、`InlineConfirmBar` (`LD-INLINE-CONFIRM`)
- `InTopicFindBar`：贴内查找浮条（`activeMatch/totalMatches` `tabular-nums` + 上下跳 + IME 安全 Enter/Shift+Enter/Esc + 实色无毛玻璃）。
- `FloatingEdgeFab`：指针/触控拖拽 + 左右贴边磁吸 + `yRatio` 限位 + 拖拽防误触点击；复用 `LindoFloatingGlassBar` 并支持 `lightweightFlat` 退化。
- `EarlierRepliesDivider`：列表顶部「加载更早回复」居中细线胶囊，内置可取消 `140ms` 防快加载闪烁延迟与失败重试 CTA。
- `ActionSheet`：基于 `LindoBottomSheet` 封装的垂直操作抽屉（图标 + 标题/副标 + 内嵌开关行，严守零毛玻璃与零嵌套按钮）。
- `InlineConfirmBar`：防「弹窗套弹窗」的行内轻确认条（破坏性/中性双态 + `busy` 防重入）。
