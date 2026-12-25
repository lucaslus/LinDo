# Lindo 跨端组件物料中心规范（Design System v1）

> **状态**：设计规范与可视化画廊已定稿（**未改业务代码**，供 Desktop Tauri / Android Compose / HarmonyOS NEXT / 未来 iOS 全端统一落地）  
> **配套 Token 字典**：[`design/system/tokens.json`](../design/system/tokens.json)  
> **交互式可视化画廊**：[`design/system/gallery.html`](../design/system/gallery.html)（支持实时切换深浅色、3 套预设、极简模式、7 套主题色、五档字号、桌面/移动端视口）  
> **设计哲学上游**：[`docs/lindo-design-language.md`](./lindo-design-language.md) · **品牌图标上游**：[`docs/brand-v4-lin-icon-spec.md`](./brand-v4-lin-icon-spec.md)

---

## 0. 跨端设计铁律（「三统一，一原生」）

为了让 **macOS / Windows / Linux (Tauri)**、**Android (Compose)**、**HarmonyOS NEXT (ArkUI)** 以及即将落地的 **iOS (SwiftUI)** 既一眼认出是 Lindo，又绝不显得像“跨端套壳”：

| 层次 | 跨端策略 | 说明 |
| --- | --- | --- |
| **Token 字典** | **100% 统一** | 全部颜色语义、3 档圆角（`6 / 10 / 14`）、7 档字阶（`22 / 17 / 16 / 15 / 14 / 12.5 / 12`）、`0.5` 细分隔线、毛玻璃白名单全部以 `tokens.json` 为唯一来源。 |
| **信息结构与控件选型** | **100% 统一** | 平铺轻分隔、去卡片套娃、互斥项用单选行/分段、验证态永不标红、未导出不写“已导出”、零度娘克制使用。 |
| **导航与系统交互** | **100% 原生顺应** | 桌面端左侧栏 + 双栏 + 居中 `ModalShell` + 键盘快捷键；iOS 走原生 `TabView` / `NavigationStack` 侧滑返回 / `.sheet(.presentationDetents)` / 系统 `DatePicker`；Android / 鸿蒙走各自系统导航、手势与底部抽屉。 |
| **触控与密度** | **按端分档** | 移动端（iOS / Android / 鸿蒙）硬守 `≥44pt/dp` 点击热区（视觉可紧凑，透明点击盒必须够大）；桌面端紧凑 `30–36px` + 悬停反馈 + 统一 `:focus-visible`。 |

---

## 1. 全端禁止红线（PR / Code Review / AI 硬门禁）

1. **禁止裸用未封装系统弹层**：Compose 禁止裸写无 `shape`、无 `LinDoScaledPopupContent` 的 `AlertDialog` / `ModalBottomSheet` / `DropdownMenu`；桌面端禁止不经 `createPortal(..., document.body)` 的 `fixed` 弹窗/Toast、禁止缺 `role="dialog"`/`aria-modal`/`Escape` 关闭。
2. **禁止「大圆角外壳 + 边框内卡片 + 胶囊底栏按钮」套娃**：弹窗内部互斥选项必须用 `LD-RADIO-GROUP` 或 `LD-SEGMENT`，绝不堆叠带框圆角卡片。
3. **禁止硬编码色值与未定义变量**：禁止直接写 `#EF4444`、`#0EA5E9`、`#122B35`、`#1E222B`、`accent-amber-400`、`var(--danger)`、`var(--on-accent)`；必须全部从语义 Token 取值。
4. **禁止将站点验证 / 冷却等待渲染成红色警报**：必须使用 `verifyTint` + 中性底色 + 盾牌图标。
5. **禁止固定死高度与死空白**：带文字控件必须用 `min-height` / `heightIn(min=...)` 兼容五档大字号；弹窗/抽屉必须用 `max-height` 自适应内容，空态不留数百像素黑洞。
6. **禁止毛玻璃与零度娘越界**：毛玻璃仅限悬浮导航与悬浮阅读胶囊（白名单见 `tokens.json`）；零度娘仅限品牌位、登录、关于与少量空态，绝不放进按钮加载、分页底条、报错提示。
7. **禁止原生未样式化 `<input type="checkbox">`、禁止用 Unicode 字符（`›` `✓` `▶` `×`）冒充图标**。

---

## 2. 二十个核心组件物料清单（Component Catalog）

### A. 基础交互件（6 件）

| 编号 | 组件名称 | 视觉与 Token 规格 | 状态与交互契约 | ✅ 正例 vs ❌ 走查反例 | 四端原生映射 |
| --- | --- | --- | --- | --- | --- |
| **LD-BTN** | **按钮家族**<br>Primary / Tonal / Ghost / Danger | • 圆角：`xs (6px/dp)`（轻量 `0`），**禁用 `pill` 做弹窗底栏按钮**<br>• 高度：桌面 `min-h: 32–36px`；移动 `min-h: 44dp/pt`<br>• 字阶：`sub (14)` Medium，单行禁止折行<br>• 变体：`Primary` (`publishBtnBg/Fg`，仅主提交/登录)、`Tonal` (`subtleSurface + 0.5 hairline`)、`Ghost` (透明 + hover)、`Danger` (`danger` 文字或 `dangerBg`) | 加载态用 `14px` 纯线性 Spinner 替代图标（**不塞零度娘**），禁用态 `opacity: 0.45` + `cursor: default`（禁 `cursor: progress`）。 | ✅ 弹窗底栏右对齐 `Tonal(取消)` + `Primary(导出)`<br>❌ `TopicExportModal` 全宽亮黄大块 + `FlagPostModal` 胶囊按钮 | • Desktop: `<LinDoButton variant>`<br>• Compose: `LinDoButton` / `SettingsAction`<br>• Harmony: `LinDoButton` (`Button`)<br>• iOS: `ButtonStyle` (`.lindoPrimary / .lindoTonal / .lindoGhost / .lindoDanger`) |
| **LD-INPUT** | **输入框 & 搜索框** | • 圆角：`sm (10px/dp)`（轻量 `0`）<br>• 底色：`subtleSurface` + `0.5 hairline`，聚焦态单层 `1.5px accent` 环<br>• 高度：桌面 `min-h: 36px`；移动 `min-h: 44dp/pt`<br>• 字阶：`sub (14)`，占位文字 `inkTertiary` | 支持前缀搜索图标、有值时尾部清除按钮（移动 `44dp` 热区）、IME 组字态不误触发回车提交；校验错在下方显示 `caption (12)` `danger` 文案。 | ✅ 全端统一 `LinDoCompactField` 单框<br>❌ `CommunityPanel` 裸 M3 `OutlinedTextField`、搜索高级筛选 3 列挤爆、`HomeTagFilterPanel` 固高 `34dp` | • Desktop: `<LinDoInput />`<br>• Compose: `LinDoCompactField`<br>• Harmony: `TextInput` 封装<br>• iOS: `LinDoTextField` (`TextField` + overlay) |
| **LD-DATE** | **日期 & 时间选择器** | • 触发器：同 `LD-INPUT`（`sm 10px/dp`、`min-w: 112px` 随字号伸缩、带日历图标，**严禁 `18dp` 微小 `±` 钮与 `82dp` 固宽**）<br>• 快捷预设：使用 `LD-CHIP` (`xs 6px`)，默认 ≤ 6 枚<br>• 日期展开：桌面弹 `LD-POPOVER`（`10px` 轻日历）；移动端唤起原生 `LD-SHEET` 包裹系统日期/时间选择器 | 校验错误统一用 `danger` 色（禁用 `brandGold`）；取消/确定遵循 `LD-BTN`。 | ✅ 点击日期块弹出干净主题化日历，预设用 `6px` 轻芯片<br>❌ `CustomIsoDateInputChip` `18dp` 按钮 + `82dp` 固宽、`BookmarkEditorDialog` 裸 28dp 无配色 `DatePickerDialog` | • Desktop: `<LinDoDatePicker />` (Popover)<br>• Compose: `LinDoDateSheet` (`DatePickerDefaults.colors` 接入 Palette)<br>• Harmony: `CalendarPickerDialog` / `DatePickerDialog`<br>• iOS: 原生 `DatePicker(.graphical)` 置于 `.sheet` |
| **LD-SWITCH** | **开关 Switch & 复选框 Checkbox** | • `Switch`：轨道 `pill`（`38×22` 桌面 / `46×26` 移动），开态 `accent`、关态 `tonalPill`，整行可点且立即生效<br>• `Checkbox`：`xs (4–6px)` 圆角、`16–18px` 视觉框 + `44dp` 移动热区，选态 `accent` 填底 + `LinDoIcons.Check` | **严禁使用浏览器原生 `<input type="checkbox">`！** 必须带 `role="switch"` / `Role.Checkbox` 语义。 | ✅ 统一自定义 Switch 行<br>❌ `GuestPreference` / `CommunityPanel` / `ChatEditor` 原生 checkbox；`ExternalLinkSafety` 手绘无语义框 | • Desktop: `<LinDoSwitch />` / `<LinDoCheckbox />`<br>• Compose: `LinDoSwitch` / `LinDoCheckbox`<br>• Harmony: `Toggle({ type: ToggleType.Switch / Checkbox })`<br>• iOS: `Toggle` (`.tint(theme.accent)`) |
| **LD-SEGMENT** | **分段控制器** (`SegmentedControl`) | • 适用于 2–4 个互斥模式（如 综合/用户、今日/本周、标准/轻量）<br>• 外轨：`subtleSurface` + `0.5 hairline` + `xs (6px/dp)`（`padding: 2–3px`）<br>• 激活项：`elevatedSurface`（浅色）或 `activeChipBg`（深色）+ `accent` 文字 + `font-weight: 600` + `xs (4–6px)`，**禁止外胶囊套内胶囊** | 必须提供非颜色选中反馈（底色差 + 字重 + `aria-selected` / `Role.Tab`）；全仓唯一一套分段实现。 | ✅ 单一清晰分段轨<br>❌ 全仓 3 套分裂分段 + `GlobalSearchModal` 胶囊套胶囊混排 4 种芯片 | • Desktop: `<LinDoSegmented />`<br>• Compose: `SettingsChoices`（删重复私版）<br>• Harmony: `SegmentButton` 封装<br>• iOS: 自定义 Lindo 分段或 `Picker(.segmented)` |
| **LD-CHIP** | **标签 / 徽章 / 未读角标** | • 圆角：统一 `xs (6px/dp)`（轻量 `0`）；仅纯数字未读圆点用 `pill`<br>• 字阶：`caption (12)`（最低不少于 `11.5`）<br>• 规范化格式：信任等级统一 `Lv.{n}`（带点）；未读角标用 `unreadBadgeBg / unreadBadgeFg`（随主题色或统一 `unreadDot`，**禁用硬编码天青/三套杂红**） | 筛选芯片激活态同时有底色 + 强调色文字 + 可选对勾；列表内 Tag 去实心厚底改轻底或 `#标签` 轻线。 | ✅ `6px` 轻量 Tag + 统一 `Lv.3` + 语义未读点<br>❌ 同行混用 `rounded` + `rounded-full`、`Lv3` / `Lv.3` 混写、天青 `#0EA5E9` 未读角标 | • Desktop: `<LinDoChip />` / `<LinDoBadge />`<br>• Compose: `LinDoChip` / `LinDoUnreadBadge`<br>• Harmony: `LinDoChip`<br>• iOS: `LinDoChip` (`Capsule` 仅限未读数) |

---

### B. 列表与表单容器（4 件）

| 编号 | 组件名称 | 视觉与 Token 规格 | 状态与交互契约 | ✅ 正例 vs ❌ 走查反例 | 四端原生映射 |
| --- | --- | --- | --- | --- | --- |
| **LD-ROW** | **平铺交互列表行** (`ListRow`) | • 无圆角外卡片、无阴影；行间以 `0.5 hairline` 轻分隔<br>• 水平对齐：`outerInset 4 + innerHorizontal 16 = 20px/dp` 统一对齐线<br>• 悬停/按压：平直低对比 `hoverOverlay` / `pressOverlay`；选中态 `selectedRowBg` + 可选左侧 `2.5px accent` 细竖条；未读态 `unreadRowBg` | **所有可点列表行强制接入统一交互态**（桌面 `.lindo-interactive`、Compose `rowClickable`），禁止裸 `.clickable` 和悬停变悬浮卡片。 | ✅ 全宽平铺 + 细分隔 + 平直低对比 hover<br>❌ `DiscoverView`/`MessagesView`/`ProfileWorkbench` 无 hover；`FeedTopicRow` 缩进 `rounded-xl` 浮卡；`PinnedTopicsDrawer` 每行套 `12dp` 边框卡 | • Desktop: `<LinDoListRow />` + `.lindo-interactive`<br>• Compose: `rowClickable` + `HorizontalDivider(0.5.dp)`<br>• Harmony: `ListItem` + `stateStyles`<br>• iOS: `List` (`.listStyle(.plain)`) + 自定义 rowBackground |
| **LD-SETTING** | **设置折叠行** (`ExpandableSettingRow`) | • 标题 `body (15)` Medium + 右侧当前值 `meta (12.5)` `inkSecondary`（`ellipsis` 防撑爆）+ 旋转 Chevron；`min-h: 48dp/px`<br>• 展开区统一缩进对齐标题文字轴（有图标 `52px`，无图标 `20px`），选项直接就地展开、**不重复标题与大段解释** | 低频设置收进展开区或二级面板，设置首页不连续堆砌 16+ 常驻开关；`(i)` 说明仅在有非显性副作用时出现，且热区 ≥`36–44`。 | ✅ 标题+当前值+就地展开，缩进对齐一致<br>❌ `NavigationOrderSettings`/`CommunityCustomization` 另造折叠行、`ToggleSettingRow` 18+ 个 `24px` `(i)` 噪点、设置页标题 `15sp`/`16sp` 撕裂 | • Desktop: `<ExpandableSetting />`<br>• Compose: `ExpandableSetting`（对齐 `LinDoSettingRow`）<br>• Harmony: 自定义折叠行<br>• iOS: `DisclosureGroup` / 自定义设置行 |
| **LD-RADIO-GROUP** | **平铺单选列表组** (`RadioRowGroup`) | • 专用于弹窗/抽屉内 2–6 个互斥选项（导出范围、举报原因、通知级别等）<br>• 外层零边框零套卡，内部项用 `0.5 hairline` 分隔，每行 `min-h: 44dp`（桌面 `40px`）：左单选圆环/勾选 + 标题 `sub (14)` Medium + 最多 1 行精简副文 `caption (12)` `inkTertiary` | 必须带 `radiogroup` / `selectableGroup` + `Role.RadioButton` 语义；选中态用 `selectedRowBg` + `accent` 单选点，**绝不给每个选项套边框圆角大卡片**。 | ✅ 导出/举报/通知级别改平铺单选行，一眼清爽<br>❌ `TopicExportModal` 3 张大边框卡、`FlagPostModal` 4 张大边框卡、`TopicNotificationLevelDialog` 4 张大边框卡 | • Desktop: `<LinDoRadioGroup />`<br>• Compose: `LinDoRadioGroup`<br>• Harmony: `Radio` + `Divider`<br>• iOS: 平铺 `ForEach` 行 + `checkmark` / `circle` |
| **LD-FEEDBACK** | **状态反馈家族**<br>加载 / 验证 / 错误 / 空态 | • **加载**：行内/按钮/分页统一细线 Spinner（`14–18px`），**无零度娘、无 `animate-bounce` / `sway`**<br>• **站点验证 / 等待冷却**：`role="status"` + 中性 `subtleSurface` + `accent` 盾牌图标 + 准确措辞（“安全确认”），**严禁红色警报**<br>• **真实错误**：`dangerBg` + `danger` 文字 + 就地“重试”<br>• **空态**：默认克制单行文字，仅首屏/未选帖/登录/关于允许出现零度娘 | 文案用「对象/结果 + 必要动作」，绝不出现 `429`、`Cookie`、`Token`、`内存中`、`零后台抓取` 等实现术语。 | ✅ 中性安全确认横幅 + 轻重试<br>❌ 首页缓存态/搜索/资料卡验证全报红；分页加载和报错全塞迷你零度娘 | • Desktop: `<LinDoStatusBanner kind="verify|error|info" />`<br>• Compose: `LinDoStatusBanner` + `VerificationInlineStatus`<br>• Harmony: `LinDoStatusBanner`<br>• iOS: `LinDoStatusBanner` / `ContentUnavailableView` |

---

### C. 弹层与导航体系（5 件）

| 编号 | 组件名称 | 视觉与 Token 规格 | 状态与交互契约 | ✅ 正例 vs ❌ 走查反例 | 四端原生映射 |
| --- | --- | --- | --- | --- | --- |
| **LD-MODAL** | **标准居中弹窗** (`ModalShell`) | • **唯一外壳规格**：圆角 `md (14px/dp)`（轻量 `6px/dp`）、底色 `elevatedSurface`、`0.5 hairline` 描边、遮罩 `scrimModal`、宽度按 `modalCompact (420)` / `modalStandard (460)` / `modalSearch (640)` 约束<br>• **高度**：一律 `max-h: min(640px, 84vh)` 弹性贴合内容，内部可滚<br>• **顶栏**：`min-h: 46px` + `0.5 hairline-b` + 左标题 `title (17)` + 右置统一关闭按钮（桌面 `30×30 rounded-[6px]` / 移动 `44dp` 热区）<br>• **底栏**：右对齐 `LD-BTN`（次操作 `Tonal` + 主操作 `Primary`，`xs 6px` 矩形，可自动折行） | 桌面端强制 `createPortal(..., document.body)`、`role="dialog"`、`aria-modal="true"`、`onMouseDown` 遮罩关闭、`Escape` 关闭；Compose 强制包裹 `LinDoScaledPopupContent` + `LocalIsWebModalActive` + `usePlatformDefaultWidth = false`。 | ✅ 导出/举报/外链/书签/更新/登录全用同一副 `ModalShell` 骨架<br>❌ 6 套圆角 + 10 种遮罩 + 5 种关闭按钮 + 28dp 裸 `AlertDialog` + 620px 死黑洞 | • Desktop: `<ModalShell />`<br>• Compose: 增强版 `SettingsPanel`<br>• Harmony: `LinDoDialog` (`CustomDialogController`)<br>• iOS: iPad/Mac 用居中 `ModalShell`；iPhone 优先降级为 `LD-SHEET` (`.sheet`) |
| **LD-SHEET** | **底部抽屉** (`BottomSheet`) | • 顶圆角 `md (14dp/pt)`（轻量 `0`），顶部细拖动条（`32×3.5` `hairline` 居中），**不用毛玻璃**<br>• 高度：自适应内容至 `max-h: 85vh`（不强锁 `55vh` / `min=340dp` 留半屏空白）<br>• 内部列表一律使用 `LD-ROW` 平铺，绝不套独立卡片 | 移动优先承接版块/标签选择、楼层跳转、固定帖、游客引导、编辑工具；必须包含五档字号缩放与 `44dp` 关闭热区。 | ✅ 14dp 顶圆角 + 自适应内容高 + 平铺列表<br>❌ 6 处裸 28dp M3 `ModalBottomSheet`、`PinnedTopicsDrawer` 套 `12dp` 卡片 + `blur(20px)` | • Desktop: 仅固定帖等抽屉场景复用（无模糊）<br>• Compose: `LinDoModalBottomSheet`<br>• Harmony: `.bindSheet(..., { detents: [SheetSize.FIT_CONTENT, SheetSize.LARGE] })`<br>• iOS: `.sheet` + `.presentationDetents([.medium, .large])` + `.presentationCornerRadius(14)` |
| **LD-POPOVER** | **轻量锚定菜单 & 下拉** (`PopoverMenu`) | • 圆角 `sm (10px/dp)`（轻量 `6px`）、底色 `elevatedSurface`、`0.5 hairline` + `popoverShadow`<br>• 菜单项：`LD-ROW` 紧凑行（桌面 `32–34px`、移动 `44dp`），图标 `15px` + 文字 `sub (14)`，破坏性项用 `danger` | 强制 Portal 锚定防父容器裁剪，支持 `role="menu"`、`Escape` 与点击外部关闭；右键 2 项复制等轻动作一律用 `LD-POPOVER` 而非全屏大模态。 | ✅ 参考 `HomeFeedPane` `subFilterMenuState` 标杆<br>❌ 11 处未设 `shape`/漏缩放 `DropdownMenu`、`CopyFeature` 弹全屏黑幕、`aiSummary`/`TOC` 写死 `top-[52px]` 盖顶栏 | • Desktop: `<PopoverMenu />` (Portal)<br>• Compose: `LinDoDropdownMenu`<br>• Harmony: `.bindMenu` / `.bindPopup`<br>• iOS: 原生 `Menu` / `.popover` |
| **LD-TOAST** | **全局 Toast & 底部浮层槽位队列** | • Toast：`pill` 单行胶囊、`whitespace-nowrap w-max`、`elevatedSurface` + `0.5 hairline` + `popoverShadow`，统一 Portal 于底栏上方安全槽位<br>• 底部多浮条（过期提醒、安全确认、新帖提示、阅读器操作组、悬浮刷新球）接入**单一垂直优先级队列**，严禁同坐标叠压 | **禁止在验证/过期浮条上写内联 `backdropFilter`**；新帖提示在列表顶部时走文档流轻条，仅下滚后转为悬浮胶囊，杜绝遮挡置顶栏。 | ✅ 单一底槽队列 + 永不重叠 + 统一层级<br>❌ 图 3 背景「27 条新动态」压住置顶条；6 处 Toast 坐标乱飞；Compose 过期条与验证反馈同坐标互盖 | • Desktop: `<LinDoToastHost />` + `<BottomOverlayStack />`<br>• Compose: `LinDoOverlayStack`<br>• Harmony: `promptAction` / 自定义层<br>• iOS: 顶层 `OverlayStack` (`ZStack`) |
| **LD-SEARCH** | **全局命令搜索面板** (`CommandSearch`) | • 桌面端：基于 `LD-MODAL` (`modalSearch = 640px`)，弹性高度 `max-h: min(620px, 82vh)`，顶部大搜索框 + `LD-SEGMENT`（综合/用户）+ `6px` 排序与筛选触发；搜索历史默认折叠至 **6 条**（可展开/清空），去掉夹在中间的冗余引导文<br>• 移动端：全屏搜索页 + 宽屏 `max=840dp` 居中，高级筛选窄屏纵向/2 列排布 | 支持粘贴帖子链接即时直达预览；校验态错误走中性 `LD-FEEDBACK`；「清空筛选」用 `inkSecondary` 不用危险红。 | ✅ 弹性高度紧凑清爽、历史节制、工具栏同一语言<br>❌ 图 1 巨大空洞 + 28 枚胶囊墙 + 4 套控件语言 + 空态文错位 | • Desktop: `<GlobalSearchModal />`<br>• Compose: `GlobalSearchModalSheet`<br>• Harmony: 搜索半模态/全屏页<br>• iOS: `.searchable` + 搜索结果栈（iPad 支持 `⌘K` 居中窗） |

---

### D. 社区阅读专属与品牌（5 件）

| 编号 | 组件名称 | 视觉与 Token 规格 | 状态与交互契约 | ✅ 正例 vs ❌ 走查反例 | 四端原生映射 |
| --- | --- | --- | --- | --- | --- |
| **LD-RANK-LIST** | **榜单 & 发现列表** (`RankingList`) | • **去外层圆角大卡片**：与首页一致平铺 `0.5 hairline` 分隔，宽屏收敛至 `discoverAndMessages (840px)`（或双列分栏）避免标题与指标撕裂 600px<br>• 排名序号：仅第 1 名用 `accent`（品牌金/橙），2–10 名用 `inkSecondary`（**禁用危险红做第一名**）<br>• 区块标题统一 `title (17)` Bold，周期切换用 `LD-SEGMENT` | 每行必须有 `LD-ROW` 平直 hover 与选中态；统计指标紧邻次行或限宽右齐，扫视距离舒适。 | ✅ 平面连续榜单 + 限宽紧凑 + 第一名单色强调<br>❌ 图 2 `rounded-2xl` 灰卡 + 600px 空白鸿沟 + 无 hover + Compose 彩虹红排名 | • Desktop: `DiscoverView` 重构<br>• Compose: `CommunityDiscoverScreen` 重构<br>• Harmony / iOS: 同结构平铺 `List` |
| **LD-CONTENT-BLOCK** | **正文内容块家族**<br>引用 / Callout / 代码 / 图片 / Onebox / 特型卡 | • 全部响应 `radius.sm (10)` / 轻量 `0`<br>• **引用 / 父楼层回复**：统一左侧 `2.5px` 竖线 + 轻底色（无四周边框大卡），全站仅一套样式<br>• **图片**：干净呈现，去高饱和彩色描边与促销大角标<br>• **TopicMap & 红包/CDK 特型卡**：中性 `subtleSurface` + `0.5 hairline` + 左侧单色微图标，**去掉整卡彩色渐变、彩影和 hover 弹跳** | 保证长图限高、按需灯箱看原图、代码块等宽 `mono` 字体 + 轻复制钮。 | ✅ 中性克制内容边界，不抢正文视觉权重<br>❌ 3 套不同引用样式、`ForumSpecialEmbedCard` 渐变大广告卡、`TopicMapCard` 3 层套娃 | • Desktop: `app.css` + `ReaderModeFeatures.tsx`<br>• Compose: `PostRichContent.kt` + `contentContainerShape(palette)`<br>• Harmony / iOS: 统一富文本块样式 |
| **LD-FLOOR-BAR** | **楼层底栏与表态条** (`FloorActionBar`) | • 线性图标（`15–16px`）+ `meta (12.5)` 数字，统一 `likeFg` 点赞色、`success` 已解答色、`danger` 删除色<br>• 窄屏自动收拢表情表态为聚合簇胶囊；触控热区移动 `≥44dp`、桌面 `≥30–32px` | 高度必须 `min-height` 兼容大字号；禁止用 Unicode 字符替代播放/更多图标；Boost 取消 `×` 保持中性 `inkTertiary`（禁标红）。 | ✅ 热区充足、语义色统一、不截断<br>❌ `20–26dp` 极小按钮、点赞红两套硬编码、`EnhancedReadingModal` Boost 取消染红 | • Desktop: `TopicReaderPane.tsx`<br>• Compose: `PostFloorFooterBar.kt`<br>• Harmony / iOS: 对应楼层操作条 |
| **LD-SELECTION-BAR** | **划词引用浮条** (`SelectionQuoteBar`) | • 表面：`elevatedSurface` + `0.5 hairline` + `popoverShadow` + `sm (10px)`（或 `pill`），文字 `inkPrimary`、高亮图标 `accent`，**严禁硬编码 `#1E222B` 纯黑底** | 全端抽离单一组件（消除 Compose 90 行复制粘贴）；浅色/深色/轻量模式下均自然融于阅读画布。 | ✅ 浅色亮白浮条 / 深色深灰浮条<br>❌ 双端硬编码 `#1E222B` 纯黑黄条 | • Desktop: `<SelectionQuoteBar />` (Portal)<br>• Compose: 公共 `SelectionQuotePill`<br>• Harmony / iOS: 原生选择菜单扩展或自适应浮条 |
| **LD-BRAND-ICON** | **品牌位、导航图标与图标库** | • **主品牌标**：落地 Brand v4 **`Lin · 双叶 Pro`**（深色默认 `lin-amber` 朝阳琥珀 / 浅色默认 `lin-ceramic` 曦白琉璃 / 置顶 4 款，完整资产见 `design/brand-v4/`）<br>• **首屏去重**：底部/侧边「首页」Tab 统一使用纯净线性图标 `LinDoIcons.Home`，仅在首页顶栏保留唯一品牌标识<br>• **系统托盘**：使用单色模板轮廓（`trayTemplate.png`） | 4 款 `Lin` 图标标记 `isMascot = false`（开“隐藏看板娘”保持显示）；`LinDoIcons` 线性图标全端同一风格，消灭 `› / ✓ / ▶ / S` 字符。 | ✅ 首页单一品牌位 + 线性 Tab 图标 + 深浅自动切图标<br>❌ 首页 Tab 与顶栏双零度娘同屏 | • 全部资产已预置于 [`design/brand-v4/`](../design/brand-v4/) |

---

## 3. 新功能研发与 AI 协作标准流程

以后任何端（含未来 **iOS** 与 **鸿蒙**）新增界面时，按 4 步执行：

1. **查 Token**：先在 [`design/system/tokens.json`](../design/system/tokens.json) 取语义色、圆角与字阶，**绝不手造 hex 或小数点字号**。
2. **挑物料**：从上表 20 个标准原语中拼装——弹窗必走 `LD-MODAL`，底部选择必走 `LD-SHEET`，互斥单选必走 `LD-RADIO-GROUP` 或 `LD-SEGMENT`，列表必走 `LD-ROW`，验证态必走中性 `LD-FEEDBACK`。
3. **对画廊**：打开 [`design/system/gallery.html`](../design/system/gallery.html)，切一遍 **深色 / 浅色 / 极简轻量 / 120% 大字号 / 桌面与移动视口**，确认结构与比例一致。
4. **过红线**：对照本文第 1 节 7 条红线自检后提测（后续开发组落地底座时，可顺手把第 1 节编进轻量静态校验脚本与 `AGENTS.md`）。
