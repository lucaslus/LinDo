# L0 · 底座契约（Foundations Spec）

本文件定义四端共享的底层运行契约，确保 `@lindo/ui-react`、`lindo-ui-compose`、`@lindo/ui-arkui` 与 `LindoUI` 具备完全一致的视觉基底。

## 1. `ThemeProvider` (`LD-THEME`)

### 必须暴露的状态维度
| 维度 | 取值范围 | 默认值 | 说明 |
| --- | --- | --- | --- |
| `mode` | `light` / `dark`（应用层解析 `system` 后传入） | `dark` | 深浅双语义调色板，禁止简单反相 |
| `preset` | `lindo_default` / `linuxdo_web` / `soft_charcoal` | `lindo_default` | 标准模式下的三套表面背景阶梯 |
| `density` | `standard` / `lightweight` | `standard` | 轻量模式自动收敛圆角（`xs/sm -> 0`, `md -> 6`）与表面色 |
| `brandTheme` | 7 套品牌主题色（`WARM_ORANGE` 等） | `OFFICIAL_GOLD` | 仅点亮关键强调位，不整页染色 |
| `fontScale` | 5 档：`0.88 / 0.94 / 1.0 / 1.12 / 1.28` | `1.0` | 通过 `computeLindoTieredFontScales` 输出三层缩放 |
| `reduceMotion` | `boolean` | 跟随系统 | 为 `true` 时关闭非必要过渡与循环动效 |

### 三层非线性字体缩放法则（硬契约）
- **Reading 层（100% 响应）**：帖子正文、标题、回复、设置主标题，限幅 `[0.85, 1.35]`。
- **Meta 层（50% 响应）**：作者名、时间、标签、统计计数，限幅 `[0.94, 1.14]`，防止最大字号把徽标撑爆。
- **Chrome 层（25% 响应）**：顶栏、侧栏、底部导航、角标，限幅 `[0.96, 1.08]`，防止固定导航被裁切。

## 2. `Icon` (`LD-ICON`)
- 基准画布：`24 × 24`，线性描边 `1.8`，圆端头 `round`。
- 唯一图标目录：上游 `shared/icons/lindo-icons.json`（157 枚矢量图标）。
- **硬禁止**：绝不用 Unicode 字符（`›`、`✓`、`▶`、`×`）冒充矢量图标；首页导航 Tab 一律使用线性 `Home` / `HomeSelected`。

## 3. `BrandMark` (`LD-BRAND`)
- 视觉资产以 Brand v4 **`Lin · 双叶 Pro`** 为准（深色默认 `lin-amber` 朝阳琥珀；浅色默认 `lin-ceramic` 曦白琉璃）。
- 首页只允许在顶部品牌区出现一次，禁止导航 Tab 与顶栏双品牌标同屏。

## 4. `Divider` (`LD-DIVIDER`)
- 厚度：`0.5px / 0.5dp / 0.5vp / 0.5pt`（高分屏物理细线），颜色取 `hairline` / `hairlineSoft`。
- 列表行与设置行支持 `insetStart`（如 `52` 对齐带图标设置行的文字轴）。

## 5. 灵活选填槽位与缺省居中契约（全端硬规则）
所有源自 Lindo 现网积累的组件必须同时满足「真源对齐」与「灵活配置」：
1. **所有辅助槽位默认选填**：`description` / `subtitle` / `icon` / `leading` / `trailing` / `footer` / `action` / `badge` / `stats` / `title`（容器允许无头）均不得强制必填；省略时不留空节点、不留多余间距。
2. **无副文案自动垂直居中**：凡是包含主标题 + 可选描述的复合行/控件（`RadioGroup`、`Checkbox`、`Switch`、`ListRow`、`SwitchSettingRow`、`ExpandableSettingRow`、`StatusBanner`、`PopoverMenu`、`RankingList`、`Select` 选项），**未传入描述时自动切换垂直居中对齐（`items-center` / `Alignment.CenterVertically` / `VerticalAlign.Center` / `.center`），取消单选圈/复选框的顶部补偿偏移（如 `mt-0.5`）并收紧纵向节奏**；仅在存在副文案时按首行顶对齐。
3. **按钮与操作栏按需开关**：如 `FloorActionBar`、`ModalShell`、`CommandSearch`、`TopicRow` 的各项操作与元信息均可独立省略，同一组件可自然适配精简态与完整态。
4. **严格继承 Lindo 现网积累形态**：例如轻量模式下色板收敛为直角色块（对齐 `SettingsThemeChoices`）、`StatusBanner` 同时支持 `inline` 零底色安全确认条（对齐 `VerificationInlineStatus`）与 `banner` 模式、`ContentBlock` 支持可折叠详情块（对齐帖子 `<details>`）。

## 6. 主题可拓展性与丝滑切换契约（全端必选）
1. **声明式 ThemePack 拓展**：任意新主题（节日/护眼/OLED/自定义）均以 `tokens/packs/<id>.pack.json` 声明，编译生成四端 `LindoThemePack`；同时支持运行时注入/覆写任意语义 Token 与 `extensions` 扩展键。
2. **组件库开放扩展点**：四端均预留自定义图标注册、社区版块/标签规则动态扩展、插槽扩展与 Provider 级全局默认配置。
3. **丝滑无损主题过渡**：切换深浅/预设/主题色/主题包默认启用平滑过渡（Web：View Transitions `ripple`/`crossfade` + 240ms 降级，并在 Linux WebKitGTK 环境下自动回退瞬时切换以规避 WebKit #324730；Compose：`animateColorAsState`；ArkUI：`animateTo`；SwiftUI：`.animation`），常态滚动零开销，`reduceMotion` 下立即切为即时模式。

## 7. 全局 Z-Index 分层与 Portal 豁免契约（Blocker #1）
- 规范分层：`base (0)` < `sticky (20)` < `floatingBar (100)` < `popover (1000)` < `sheet (1100)` < `modal (1200)` < `windowControls (1300)` < `lightbox (1400)` < `toast (1500)`。
- 桌面端无边框系统窗口控制条（如 Windows 最小化/最大化/关闭按钮）使用 `--lindo-z-window-controls (1300)` 并标记 `data-lindo-inert-exempt="true"`，永不被 Modal/Sheet 的背景 `inert` 阻断；`LindoToastHost` 同样标记 `data-lindo-inert-exempt="true"` 且位于 `1500`，确保弹窗与灯箱之上触发的 Toast 操作（撤销/重试/关闭）始终可交互。
