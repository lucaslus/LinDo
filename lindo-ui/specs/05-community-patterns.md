# L5 · Lindo 社区阅读复合模式契约（Community Patterns Spec）

沉淀自 Lindo 真实高频社区阅读场景，避免各端各自发明不同视觉语言。

## 1. `CommandSearchPanel` (`LD-COMMAND-SEARCH`)
- 桌面端基于 `ModalShell (search 640)`，弹性高度 `max-h: min(620, 82vh)`；移动端为全屏搜索页（宽屏 `max-w: 840` 居中）。
- 结构自上而下：`SearchInput` → 紧凑工具行（`SegmentedControl` 综合/用户 + `Chip` 排序与高级筛选）→ 粘贴帖子链接直达预览条 → 搜索历史（**默认最多展示 6 条**，可展开/清空）→ 热门标签 / 搜索结果平铺 `ListRow`。
- 禁止夹在中间的冗余空态引导语；「清空筛选」使用中性 `inkSecondary`，不标红。

## 2. `RankingList` (`LD-RANK-LIST`)
- 去外层圆角灰卡，直接采用全宽平铺 `ListRow` + `0.5 hairline`；宽屏约束 `max-w: discoverAndMessages (840)`，避免标题与统计数隔着 600px 空白。
- 序号层级：仅第 1 名使用 `accent`（品牌金/橙），第 2–10 名统一中性 `inkSecondary`（**禁止用危险红做第 1 名或彩虹色排布**）。

## 3. `ContentBlock` (`LD-CONTENT-BLOCK`)
- 正文内部引用块、父楼层回复摘要、Callout、代码块、Onebox 与红包/CDK 特型卡全部响应 `radius.sm (10)`（轻量 `0`）：
  - **引用与回复摘要**：统一左侧 `2.5px` 竖线 + 轻底色，无四周边框大卡，全端唯一一套引用风格。
  - **代码块**：`codeBg` + `fontMono` + 右上角轻复制按钮。
  - **特型卡（红包/抽奖/CDK/TopicMap）**：中性 `subtleSurface` + `0.5 hairline` + 左侧单色微图标，严禁高饱和渐变广告卡与悬停弹跳。

## 4. `SelectionQuoteBar` (`LD-SELECTION-BAR`)
- 划词引用浮条：Portal 挂于顶层，使用 `elevatedSurface + 0.5 hairline + shadowPopover`，图标 `accent`，文字 `inkPrimary`。
- Web 端根节点必须携带 `data-selection-quote-popover="true"`，按钮默认启用 `preserveSelectionOnPress`（`onMouseDown` 阻止默认并防双重触发），防止点击瞬间塌缩浏览器选区。
- **绝对禁止硬编码 `#1E222B` 纯黑底**，确保浅色模式洁净通透。

## 5. `FloorActionBar` (`LD-FLOOR-BAR`) & `TopicRow` (`LD-TOPIC-ROW`) & `ImageLightbox` (`LD-LIGHTBOX`)
- `FloorActionBar`：点赞统一 `likeFg`、已解答统一 `success`、删除统一 `danger`、非危险的取消操作保持中性 `inkTertiary`；移动端每个交互点热区 `≥ 44`，窄屏自动将多表情表态聚合成单胶囊簇。
- `TopicRow`：基于 `ListRow`，支持宽松/紧凑两档密度与 `readDimmed`（已读标题弱化，区别于 `unread` 轻底色）；标题基准层级不倒挂（详情标题 > 宽松 Feed 标题 > 正文 ≥ 紧凑 Feed 标题 > 元信息 `≥ 12`）。
- `ImageLightbox`：纯 `scrimLightbox` 暗幕 + 多图画廊（`images[]`、`1/N`、键盘 `←/→/0/+/-`）+ 拖拽平移/双击缩放 + 极简顶栏操作槽与失败重试，不加装饰画框。

## 6. `UserIdentityLockup` (`LD-USER-LOCKUP` · `LD-222`)
- 统一用户抬头锁（个人主页 Hero / 紧凑名片 / 行内抬头三种 `variant: hero | compact | inline`），集成 `LindoAvatar`、`displayName`、`@username`（支持 `copyableHandle` 一键复制）、`trustLevel`（`Lv.N`）、`titleTag`（`LindoUserTitleTag`）与可选 `actions` 插槽。
- **防裁切硬契约（`LD-222`）**：`@username` 与 `Lv.N` / 头衔胶囊置于自动换行流式布局，`@username` 优先完整展示，等级与头衔在窄屏下自动折至下一行，杜绝被挤断成 `@Cornfield6...`。

## 7. 阅读器与社区协作高频模式（Wave 2 · `v0.3`）
- **`FloorScrubberRail` (`LD-FLOOR-SCRUBBER`)**：统一垂直拖拽滑轨 + 浮动 `#X/Y` 气泡 + `X/Y 楼` 跳转胶囊 + 起止时间轴（胶囊复用 `LindoFloatingGlassBar`，严禁直接加 blur）。
- **`PollCard` (`LD-POLL-CARD`)**：单/多选投票卡，复用 `LindoProgressBar` 渲染结果条，纯数据与回调驱动，支持 `minSelections`/`maxSelections` 校验与撤销投票。
- **`InlineQuoteCard` (`LD-INLINE-QUOTE`)**：可展开父楼层/回复引用卡（头像/OP 标/`#N`/跳原楼/展开收起，跳转与展开严格为兄弟按钮）。
- **`ChatBubble` (`LD-CHAT-BUBBLE`)**：连续消息分组、日期分割条、轻量尾角、引用预览、失败重试与移动左滑/桌面悬停回复。
- **`TypographyPanel` (`LD-TYPOGRAPHY-PANEL`)**：字体族分段、`A-/step/A+` 步进、阅读宽度与 4 套纸色主题（全部复用 SSOT `resolveLindoPalette` + `LindoThemePacks.warmPaper`，零硬编码色值）。
- **`TocPanel` (`LD-TOC-PANEL`)**：H1–H4 缩进目录大纲 + 激活指示条 + 复用 `LindoEmptyState` 空态。
- **`RevisionDiffView` (`LD-REVISION-DIFF`)**：`第 X / Y 版` 分页切换 + 作者/原因条 + 结构化 `added/removed/unchanged` 语义 Diff（零不安全原始 HTML 注入）。
- **`PostHeaderLine` (`LD-POST-HEADER`)**：自适应 1 行/2 行楼层抬头，窄屏或剩余宽度 `< ~108` 时元数据自动折至第 2 行防挤压。

## 8. 场景扩展模式（Wave 3 · `v0.4`）
- **`PinnedTopicsBar` (`LD-PINNED-BAR`)**：可折叠置顶话题条（收起态 `N 置顶` + 首条标题 + 未读点 → 展开态平铺细线列表）。
- **`TopicMapStrip` (`LD-TOPIC-MAP`)**：纯数据帖子概览条（复用 `LindoMetricStrip` + 活跃头像计数 + 可折叠热链列表）。
- **`ReactionPicker` (`LD-REACTION-PICKER`)**：横滑快捷表态胶囊条（当前选中态 + 自定义图素插槽 + 收起键），配合 `LD-FLOOR-BAR`。
- **`FileAttachmentCard` (`LD-ATTACHMENT-CARD`)**：非图片文件胶囊 + 图片缩略卡（加载占位 / 失败重试浮层 / 底部文件名 / 兄弟删除按钮）。
- **`ActivityRow` (`LD-ACTIVITY-ROW`)**：基于 `LindoListRow` 的平铺细线动态行（元信息行 + 2 行标题 + 2 行摘要 + 徽标插槽 + 尾操作）。
- **`ShortcutGuide` (`LD-SHORTCUT-GUIDE`)**：响应式多列分组 `<dl>` 快捷键指南（复用 `LindoKbd` + `LindoDivider`）。
