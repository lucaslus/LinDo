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
- **绝对禁止硬编码 `#1E222B` 纯黑底**，确保浅色模式洁净通透。

## 5. `FloorActionBar` (`LD-FLOOR-BAR`) & `TopicRow` (`LD-TOPIC-ROW`) & `ImageLightbox` (`LD-LIGHTBOX`)
- `FloorActionBar`：点赞统一 `likeFg`、已解答统一 `success`、删除统一 `danger`、非危险的取消操作保持中性 `inkTertiary`；移动端每个交互点热区 `≥ 44`，窄屏自动将多表情表态聚合成单胶囊簇。
- `TopicRow`：基于 `ListRow`，支持宽松/紧凑两档密度；标题基准层级不倒挂（详情标题 > 宽松 Feed 标题 > 正文 ≥ 紧凑 Feed 标题 > 元信息 `≥ 12`）。
- `ImageLightbox`：纯 `scrimLightbox` 暗幕 + 双指/滚轮缩放 + 极简顶栏操作，不加装饰画框。
