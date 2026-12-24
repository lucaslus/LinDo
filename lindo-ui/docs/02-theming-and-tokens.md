# 02 · Design Tokens 与多维主题体系

`lindo-ui` 的全部视觉变量以 [`tokens/`](../tokens/) 目录下的 4 份 JSON 为唯一真相源，经 [`tooling/build-tokens.mjs`](../tooling/build-tokens.mjs) 零误差编译到四端原生代码。

---

## 1. 四维正交主题模型

Lindo 的外观由四个相互正交的维度组合而成，任何组件都必须天然兼容所有组合：

1. **明暗模式 (`mode`)**：`light` / `dark`（应用层解析 `system` 后传入）。
2. **表面预设 (`preset`)**：
   - `lindo_default`（默认）：温润白瓷浅色 `#F4F6F8` / 沉静深蓝黑 `#161A23`
   - `linuxdo_web`：对标社区官网亮白 `#FFFFFF` / 柔和炭灰 `#222222`
   - `soft_charcoal`：低眩光蓝灰 `#F2F4F7` / `#1C2128`（长时间护眼阅读）
3. **密度风格 (`density`)**：
   - `standard`：标准圆角（`0 / 6 / 10 / 14 / 9999`）与丰富表面层次。
   - `lightweight`（极简轻量）：收敛圆角（`0 / 0 / 0 / 6 / 9999`）、纯白/纯炭极简表面、关闭毛玻璃。
4. **品牌主题色 (`brandTheme`)**：7 套经过浅/深对比度校验的主题色：
   - `WARM_ORANGE`（橙） · `OFFICIAL_GOLD`（金，默认） · `GEEK_BLUE`（蓝） · `BAMBOO_GREEN`（绿） · `IDEAL_RED`（红） · `SOFT_PURPLE`（紫） · `CLEAR_TEAL`（青）

---

## 2. 字阶与三层非线性缩放

### 7 个标准字阶角色（`1.0x` 基准）
| 角色 | 大小 | 行高 | 字重 | 缩放层级 | 用途 |
| --- | --- | --- | --- | --- | --- |
| `display` | `22` | `28` | `700` | Reading (100%) | 品牌页/独立大页主标题 |
| `title` | `17` | `24` | `600` | Reading (100%) | 页面/弹层标题、分区标题 |
| `heading` | `16` | `23` | `600` | Reading (100%) | 帖子详情标题、宽松首页列表标题 |
| `body` | `15` | `24` | `400` | Reading (100%) | 帖子正文、评论正文、设置行主标题 |
| `sub` | `14` | `20` | `400` | Reading (100%) | 按钮文字、输入框文字、列表副内容 |
| `meta` | `12.5` | `18` | `400` | Meta (50%) | 作者、时间、楼层、统计、设置右侧当前值 |
| `caption` | `12` | `16` | `500` | Meta (50%) | 标签、徽章、校验提示（**全端底线 ≥ 11.5**） |

### 5 档用户字号预设与三层非线性公式
统一 5 档：`最小 (0.88)` · `小 (0.94)` · `标准 (1.00)` · `大 (1.12)` · `最大 (1.28)`。
- **Reading**：`clamp(raw, 0.85, 1.35)`（全额缩放阅读核心）
- **Meta**：`clamp(1.0 + (reading - 1.0) * 0.5, 0.94, 1.14)`（温和缩放防撑爆标签）
- **Chrome**：`clamp(1.0 + (reading - 1.0) * 0.25, 0.96, 1.08)`（微调防裁切固定导航）

四端编译器均自动生成 `computeLindoTieredFontScales(...)` 同名纯函数，保证四端缩放曲线完全一致。

---

## 3. 毛玻璃白名单（Glass Allowlist）

- **允许**：仅 `LindoFloatingGlassBar`（移动悬浮底栏、悬浮阅读快导胶囊、悬浮刷新/回顶球）。
- **禁止**：`ModalShell`、`BottomSheet`、`StatusBanner`、`ListRow`、`Button` 与任何正文块。

---

## 4. 修改 Token 的唯一正确流程

1. 修改 `lindo-ui/tokens/*.json` 中的对应字段。
2. 运行 `npm run tokens:build`（自动编译主题 Token、社区规则与全部拓展主题包）。
3. 运行 `npm run verify:ssot` 确认四端生成文件与设计门禁全绿。
4. **绝不直接手改任何生成后的 `tokens.css` / `tokens.ts` / `themePacks.ts` / `LindoTokens.kt` / `LindoThemePacks.*` / `LindoTokens.ets` / `LindoTokens.swift`**。

---

## 5. 可拓展主题包（Theme Packs）与组件库扩展体系

为了支持未来持续推出新主题（如圣诞、春节、纯黑 OLED、护眼暖纸、自定义社区皮肤）以及业务侧灵活扩展，而不修改组件库内核：

1. **声明式四端主题包（零代码发布新主题）**：
   - 在 [`tokens/packs/`](../tokens/packs/) 新增一个 `<id>.pack.json`（仅覆写需要变更的 `surface` / `brand` / `semantic` / `radius` / 任意自定义 `extensions` 扩展键，例如节日氛围 `atmosphereTint`、`snowAccent`）。
   - 运行 `npm run tokens:build`，[`tooling/build-theme-packs.mjs`](../tooling/build-theme-packs.mjs) 自动生成四端强类型 `LindoThemePack`（`themePacks.ts` / `LindoThemePacks.kt` / `LindoThemePacks.ets` / `LindoThemePacks.swift`）。
   - 内置示例包：`oled_midnight`（纯黑 OLED）、`warm_paper`（护眼暖纸）、`winter_hearth`（冬夜暖炉 · 节日示例）。
2. **运行时动态扩展（插件/下发皮肤/业务定制）**：
   - **主题包注册与细粒度覆写**：`registerLindoThemePack(pack)` + `<LindoThemeProvider themePack="spring_vermilion" tokenOverrides={{ ... }} />`，所有自定义 `extensions` 自动暴露为 `--lindo-ext-<kebab-key>` 并同步到 `documentElement`（Portal 弹层自动继承）。
   - **图标扩展注册**：`registerLindoIcons({ Snowflake: ... })` 或 `<LindoThemeProvider icons={...} />`，`<LindoIcon name="Snowflake" />` 即插即用。
   - **社区版块/标签规则扩展**：`registerLindoCategoryRules(...)` / `registerLindoTagRules(...)`，社区上线新版块或新标签无需等组件库发版。
   - **全局组件默认行为**：`<LindoThemeProvider components={{ avatar: { autoSiteRules: false }, modal: { closeOnScrim: false } }} />`。

---

## 6. 丝滑主题过渡切换（四端统一动效契约）

主题切换必须**无闪烁、无局部掉队、零常态滚动开销**，并严格尊重 `reduceMotion`：

- **Web / Desktop (`@lindo/ui-react`)**：
  - 提供 `runLindoThemeTransition(update, { mode })` 与 `useLindoTheme().transitionTheme`。
  - **`ripple`（点击波纹扩散）** / **`crossfade`（原子淡入淡出）**：基于原生 View Transitions API + `flushSync`，一帧快照整屏原子过渡（背景、细线、文字、SVG、Portal 同步融合），常态下零 `* { transition }` 性能损耗。
  - **无 View Transitions 环境自动降级**：仅在切换瞬间挂载 240ms 的 `data-lindo-theme-transitioning="true"` 局部过渡，结束后自动卸载。
  - `reduceMotion = true` 或系统 `prefers-reduced-motion: reduce` 自动切为 `instant`（0ms）。
- **Android / KMP (`lindo-ui-compose`)**：`LindoTheme` 内使用 `animateColorAsState`（`220ms` `FastOutSlowInEasing`）对语义调色板平滑插值，尊重减少动效。
- **HarmonyOS NEXT (`@lindo/ui-arkui`)**：切换主题状态包裹 `animateTo({ duration: 220, curve: Curve.EaseOut })`。
- **iOS / macOS (`LindoUI`)**：基于 `themeSignature` 触发 `.animation(.easeInOut(duration: 0.22), value: themeSignature)`，尊重 `accessibilityReduceMotion`。
