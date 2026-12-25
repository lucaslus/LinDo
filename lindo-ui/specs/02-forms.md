# L2 · 表单与选择器契约（Forms & Pickers Spec）

## 1. `Input` (`LD-INPUT`)、`SearchInput` (`LD-SEARCH-INPUT`)、`TextArea` (`LD-TEXTAREA`)
- **外观**：`subtleSurface` 底色 + `0.5 hairline` 描边 + `radius.sm (10)`（轻量 `0`）。
- **高度**：使用 `min-height`（桌面 `36px`，移动 `44dp/pt/vp`），绝不写死固定高度以兼容 5 档字号。
- **聚焦与校验**：聚焦态单层 `1.5px accent` 聚焦环；校验错使用 `danger` 描边 + 下方 `caption (12)` `danger` 提示文（禁止用品牌金提示错误）。
- **IME 铁律**：所有响应 `Enter` 提交的输入框必须检测输入法组字态（Web `e.nativeEvent.isComposing` / `keyCode === 229`），杜绝中文选词误提交。

## 2. `Switch` (`LD-SWITCH`) 与 `Checkbox` (`LD-CHECKBOX`)
- `Switch`：用于**立即生效**的布尔开关；`pill` 轨道，开态 `accent`，关态 `tonalPill`，必须带 `role="switch"`。
- `Checkbox`：用于表单提交前多选；**禁止任何端暴露未样式化的原生浏览器 `<input type="checkbox">`**，统一自绘 `radius.xs` 框 + `LindoIcon.Check` + 完整无障碍语义。

## 3. `SegmentedControl` (`LD-SEGMENT`)
- 专用于 **2–4 个互斥模式**（如 `综合 / 用户`、`今日 / 本周`、`浅色 / 深色 / 跟随系统`）。
- 单一外轨 `subtleSurface` + `0.5 hairline` + `radius.xs (6)`；选中项使用 `elevatedSurface`（浅色）或 `activeChipBg`（深色）+ `accent` 文字 + `Medium/SemiBold` 字重。
- 严禁「外胶囊套内胶囊」；超过 4 项时改用 `Tabs` 或 `RadioGroup`。

## 4. `RadioGroup` (`LD-RADIO-GROUP`)
- 专用于弹窗/抽屉内 **2–6 个互斥选项**（导出范围、举报原因、通知级别等）。
- **平铺轻分隔铁律**：外层无多余边框卡片，项间仅以 `0.5 hairline` 分隔；每行 `min-h: 40px`（移动 `48dp`），左单选环/实心点 + 主标题 `sub (14)` Medium + 最多 1 行精简副文 `caption (12)` `inkTertiary`。
- 选中态用 `selectedRowBg` + `accent` 单选环，**彻底终结弹窗内叠放 3–4 张圆角边框大卡片的反模式**。

## 5. `DiscreteSlider` (`LD-SLIDER`)
- 专为有序离散挡位设计（如 5 档阅读字号 `最小 / 小 / 标准 / 大 / 最大`）。
- 拖动过程回调 `onPreviewChange` 仅做局部示例区实时预览，松手回调 `onCommit` 再应用全局，避免整个设置页边拖边跳。

## 6. `Select` (`LD-SELECT`)、`DatePicker` (`LD-DATE`)、`ThemeSwatchPicker` (`LD-SWATCH`)
- `Select`：触发器视觉同 `Input`；桌面弹出锚定 `PopoverMenu`，移动端降级为 `BottomSheet`（Compose `DropdownMenu` 必须显式指定 `shape`/`containerColor`，Harmony `bindSheet` 必须显式指定 `blurStyle: BlurStyle.NONE`）。
- `DatePicker`：触发器 `min-w: 112`（随字号伸展，**严禁 `82dp` 固宽与 `18dp` 微小 `±` 钮**）；支持可选 `includeTime`、`mode: 'single' | 'range'` 与合规热区（桌面 `≥ 32px` / 移动 `≥ 44`）的 `±1 天` 步进；上方或下方快捷预设使用 `Chip (xs 6)` 且默认 ≤ 6 枚；桌面弹日历 `Popover`，Android / HarmonyOS / iOS 弹主题化原生 `BottomSheet` 日期选择器。
- `ThemeSwatchPicker`：7 枚紧凑色点（视觉 `22–24`，热区 `36` 桌面 / `48` 移动），选中态同时展示外环 + 中央高对比对勾图标，绝不做成 7 张大卡片。

## 7. `FormatToolbar` (`LD-FORMAT-TOOLBAR`)
- 纯配置式文本格式工具条：接收 `items: LindoFormatAction[]`、`layout: 'scroll-row' | 'two-row'`、`activeIds`、可选 `Undo`/`Redo` 与 `trailing` 插槽，零 Discourse / BBCode 业务逻辑耦合。
- 激活态使用 `activeChipBg` + `activeChipFg`，移动端每个工具按钮命中热区 `≥ 44 × 44`（禁止负 `x` 方向 `responseRegion` 侵占相邻按钮）。

## 8. `EmojiPicker` (`LD-EMOJI-PICKER`)、`ChatComposerBar` (`LD-CHAT-COMPOSER`)、`TagMultiInput` (`LD-TAG-MULTI-INPUT`)、`SuggestionStrip` (`LD-SUGGESTION-STRIP`)
- `EmojiPicker`：IME 安全防抖搜索 + 分组图标 Tab + 自适应网格 + 自定义表情图素插槽（`renderEmoji` / `emojiContent`），移动端单元格热区 `≥ 44 × 44`。
- `ChatComposerBar`：自适应多行输入（零固定高度）+ IME 安全回车发送 + `+` 工具槽 + 引用回复头 + `uploadStatusSlot`（直接承接 `LindoUploadStatusBar`）+ 圆形发送/线性 Spinner 钮。
- `TagMultiInput`：复用 `LindoTagChip`，支持 IME 安全 Enter/逗号/Tab 建芯、空输入 Backspace 删末项、`maxTags` 限制与去重快捷建议行。
- `SuggestionStrip`：桌面端为光标锚定 `listbox` 浮层（自动上下翻 + `onMouseDown` 阻止失焦），移动端为键盘上方横滑芯片条，统一承接 `@mention` / `:emoji:` / `/` 斜杠命令。

## 9. `DateRangeBar` (`LD-DATE-RANGE-BAR`)
- 429 安全双日期区间选择条：`afterIso` / `beforeIso` 独立 `±1 天` 步进（移动端热区 `≥ 44×44`）+ 快捷预设芯片（`7天`/`30天`/`90天`）+ 本地倒置校验 + 显式「应用」按钮提交，绝不在输入/步进时实时触发网络请求。
