# L3 · 列表、设置与布局契约（Layout & Lists Spec）

## 1. `ListRow` (`LD-ROW`)
- **Lindo 核心排版单元**：全宽平铺、无外层圆角卡片、无投影，行间仅以 `0.5 hairline` 轻分隔。
- **对齐基准**：`pageHorizontal (16)` 或 `outerInset (4) + innerHorizontal (16) = 20`，同类列表保持同一文字左轴。
- **交互态契约**：
  - 悬停：`hoverOverlay`（平直变底，**禁止 hover 弹跳或升起阴影**）。
  - 按压：`pressOverlay`。
  - 选中：`selectedRowBg` + 可选左侧 `2.5px accent` 竖条。
  - 未读：`unreadRowTintAlpha` 混合主题色轻底色（极克制，不刺眼）。

## 2. `SectionHeader` (`LD-SECTION`)
- 左置 `meta (12.5)` 或 `title (17)` 清晰标题 + 右置可选轻操作（`ghost` 链接），无彩色装饰粗条与厚重底框。

## 3. `ExpandableSettingRow` (`LD-SETTING-EXPAND`) & `SwitchSettingRow` (`LD-SETTING-SWITCH`)
- `ExpandableSettingRow`：
  - 行高 `min-h: 48`；结构为 `[Icon 20] [Title 15 Medium] [Trailing Value 12.5 inkTertiary, ellipsis] [Chevron 14]`。
  - 展开内容就地向下展开并对齐文字轴（带图标 `52` / 无图标 `16–20`），**禁止在展开区把标题与长篇说明再写一遍**。
  - 表单宽屏约束 `max-w: settingsAndForm (600)`。
- `SwitchSettingRow`：
  - 整行可点击触发切换（不仅限开关本体），状态即刻生效；`(i)` 说明按钮仅在存在非显性副作用时出现，且热区 `≥ 36–44`。

## 4. `Tabs` (`LD-TABS`)
- 用于一级或二级频道切换（最新 / 热门 / 新帖 / 未读 / 关注）。
- 激活态文字 `inkPrimary` SemiBold + 底部 `2px accent` 短指示条；窄屏支持平滑横向滚动，不强压缩字号。

## 5. `SplitPaneLayout` (`LD-SPLIT`)
- 桌面与折叠屏/平板宽屏共享的「侧栏 + 列表 + 详情阅读器」三栏骨架。
- **Web/Tauri 铁律**：静止状态下的分栏容器（如 `.lindo-split-pane-inner`）**绝不能残留 `transform` 或 `contain: layout | paint`**，否则会成为 `position: fixed` 子孙的包含块，压扁或裁切弹层与划词浮条。

## 6. `FloatingGlassBar` (`LD-GLASS-BAR`)
- **毛玻璃严格白名单唯一载体**：仅用于移动端悬浮底栏导航、悬浮阅读快导/楼层进度胶囊、悬浮刷新/回顶球。
- 轻量模式或系统“降低透明度”开启时自动退化为实色 `elevatedSurface + 0.5 hairline`。
