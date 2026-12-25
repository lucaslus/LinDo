# Lindo Brand v4 ·「Lin · 双叶 Pro」全端图标设计规范与开发交接文档

> **状态**：设计定稿 & 全端静态资产已就绪（**暂未改动业务代码**，交由开发组按本规范排期接入）
> **设计资产目录**：[`design/brand-v4/`](../design/brand-v4/)
> **单一数据源 Tokens**：[`design/brand-v4/design-tokens.json`](../design/brand-v4/design-tokens.json)
> **总览预览图**：[`design/brand-v4/preview/sheet-overview.png`](../design/brand-v4/preview/sheet-overview.png)
> **关联路线图**：[`docs/next-major-ux-and-brand-roadmap.md`](./next-major-ux-and-brand-roadmap.md)

---

## 1. 决策摘要

1. **全新默认品牌标志**：选用 **`Lin · 双叶 Pro`**（基于 `100×100` 光学网格，微圆角 `1.1u`，笔画减重至 `8.4u`，胶囊光柱 `i` + 光感圆点 + 错落双层 `n` 书拱，**均衡光感**）。
   - 去二次元化、现代 2026 旗舰审美（告别发黄米白、暗褐铜金、僵硬 `90°` 粗笔画与厚重金框）。
   - 突出核心字标 **`Lin`**（而非 `Ld`），与 Lindo / LINUX DO 品牌语义强绑定。
2. **4 款新图标全部收录并置顶排序**：
   1. **`lin-amber`** — **朝阳琥珀**（**深色系统默认图标**）
   2. **`lin-ceramic`** — **曦白琉璃**（**浅色系统默认图标**）
   3. **`lin-sunset`** — **霞光暮金**
   4. **`lin-champagne`** — **清朗香槟**
3. **黑底 / 白底自动切换规则（关键）**：
   - **默认入口 `lin_auto`（跟随系统）**：
     - 系统为 **深色模式（Dark）** → 自动呈现 **`朝阳琥珀 (lin-amber)`**；
     - 系统为 **浅色模式（Light）** → 自动呈现 **`曦白琉璃 (lin-ceramic)`**。
   - 同时允许用户在设置页**手动钉死**上述 4 款任意一款（不受系统深浅色切换影响）。
   - 若兜底/未知值回落，默认采用 `lin-amber`（或按当前系统外观解析 `systemDark ? lin-amber : lin-ceramic`）。
4. **既有图标完整保留、顺序后移**：
   - 零度娘 5 款（`happy`、`classic`、`wink`、`surprised`、`sleepy`）、`official`（LINUX DO）、以及 4 款办公伪装（`code`、`feather`、`bolt`、`chat`）**全部保留**，统一排在这 4 款新图标**之后**。
   - 4 款新图标标记 `isMascot = false`：用户开启「隐藏看板娘」时**不会被替换为 `official`**，继续正常展示。
5. **可选节日扩展**：[`design/brand-v4/svg/seasonal/`](../design/brand-v4/svg/seasonal/) 已同步附带同代去老气节日配色 SVG（`翡翠绯光` 圣诞 / `绯红暖阳` 春节 / `群青月芒` 中秋），仅作后续节日版参考，本期不强制接入设置页。

---

## 2. 图标排序、ID 与文案契约

| 排序 | 建议图标 Key（跨端统一） | 中文名称 | 英文建议名 | 定位 / 角色 | 随系统切换行为 | `isMascot` |
| --- | --- | --- | --- | --- | --- | --- |
| 0 (默认项) | `lin_auto`（或 `lin_system`） | 跟随系统（默认） | Default (Auto) | **新安装默认** | Dark → `lin-amber` / Light → `lin-ceramic` | `false` |
| 1 | `lin_amber` | 朝阳琥珀 | Dawn Amber | **深色默认** / 可固定 | 固定深石墨底 + 琥珀暖光 | `false` |
| 2 | `lin_ceramic` | 曦白琉璃 | Ceramic Sun | **浅色默认** / 可固定 | 固定纯白瓷底 + 暖阳琥珀 | `false` |
| 3 | `lin_sunset` | 霞光暮金 | Sunset Gold | 新增可选 | 固定午夜微紫底 + 暮金珊瑚光 | `false` |
| 4 | `lin_champagne` | 清朗香槟 | Clear Champagne | 新增可选 | 固定钛黑底 + 明亮香槟金 | `false` |
| 5+ | 既有 `happy_*` … `chat_*` | 保持原文案 | 保持原命名 | 完整保留 | 保持原有 `system / white / black / amber / blue / green` 逻辑 | 按现有定义 |

> **升级兼容原则**：老用户如已显式持久化 `classic_amber` / `happy_system` / `code_white` 等旧 Key，**升级后不要强行覆盖用户的个人选择**；仅新安装、重置默认或读取到无效 Key 时落到新默认 `lin_auto`。Android 端务必保留全部既有 `.LauncherIcon_*` `<activity-alias>` 声明，避免老用户桌面快捷方式丢失。

> **关于「黑底 / 白底切换」的 UI 交互建议**：
> - 为避免出现 `lin_amber_white`（把琥珀黑底款再塞进白底）这种违和组合，建议 **4 款 `Lin · 双叶 Pro` 各自绑定专属光学底釉**，仅在卡片组上方或首位提供 **「跟随系统（深色朝阳琥珀 / 浅色曦白琉璃）」** 自动切换项；
> - 如果产品侧希望沿用现有 `artwork + background` 双维数据模型，可将 `lin_auto` 映射为 `artwork = lin_default, background = system`（`dark → lin_amber`, `light → lin_ceramic`），4 款独立图标各自仅开放自身专属底釉选项。

---

## 3. 色彩与光学规范（与 `design-tokens.json` 一致）

### 3.1 四款核心色板

| 资产名 | 底釉线性渐变 (`0% → 55% → 100%`) | `L / n` 主字标 | `i` 光柱渐变 | 双叶 `n` 背页渐变 | 光晕主色 | 强调色 |
| --- | --- | --- | --- | --- | --- | --- |
| `lin-amber` | `#1A1E28 → #0E1016 → #090A0E` | `#FFFFFF → #E8EDF5` | `#FFFBEB → #FFE07D → #FFB340 → #F58220` | `#FFE58F → #FFB340 → #F07B24` | `#FFE48A / #FFA938` | `#FFB340` |
| `lin-ceramic` | `#FFFFFF → #F8F9FC → #EEF1F6` | `#111318 → #20242E` | `#FFD85C → #FFBE42 → #FF9F2A → #EB7618` | `#FFDC6B → #FFA834 → #EB7A1E` | `#FFD25C / #FFA634` | `#FF9D2A` |
| `lin-sunset` | `#1D172B → #110F1B → #0A0A12` | `#FFFFFF → #EDF0F7` | `#FFF6E8 → #FFD166 → #FF8C5A → #E65A75` | `#FFD878 → #FF8C5A → #D95374` | `#FFD980 / #FF8C5A` | `#FF9662` |
| `lin-champagne` | `#191B21 → #0D0F13 → #08090C` | `#FFFFFF → #EAEEF4` | `#FFFFFF → #FFF0B8 → #F7CF66 → #E5A935` | `#FFF0BA → #F2C85B → #DDA230` | `#FFF5CF / #F5CA5C` | `#F5CE62` |

### 3.2 各端光学安全区与留白

| 平台 / 场景 | 前景缩放 / 留白 | 圆角策略 |
| --- | --- | --- |
| macOS `.icns` | `1024×1024` 透明画布内 `9.7%` 留白（主方板约 `826×826`），内部字标 `0.86` | `22.5%` 连续方圆，对齐 Notion / Linear / 飞书 Dock 视觉体量 |
| Android Adaptive Icon | `108×108dp` 画布，前景居中 `62dp` 安全区 | 由系统 Launcher 遮罩（圆 / 方圆 / 水滴）决定 |
| Android Legacy / 圆形 | `0.76`（圆）/ `0.86`（方圆） | 5 套密度 PNG 均已预渲染（`48–192px`） |
| iOS / iPadOS AppIcon | `1024×1024` **满铺无透明圆角**，内部字标 `0.72` | 必须无预裁圆角、无 Alpha（符合 App Store 规范） |
| HarmonyOS NEXT 分层图标 | `1024×1024` 满铺 `background.png` + 前景居中 `0.66` `foreground.png` | 配合 `layered_image.json` |
| Windows `.ico` / Linux hicolor | 主板满幅，`0.86` 字标 | `.ico` 内嵌 `16 / 24 / 32 / 48 / 64 / 128 / 256` 多帧 PNG |
| 侧栏 / 工具栏小图标（`≤ 22px`） | 内部字标放大至 `0.94` | 提升极小像素下的 `L / i / n` 缝隙清晰度 |

---

## 4. 已就绪的全端静态资源清单（`design/brand-v4/`）

```text
design/brand-v4/
├── design-tokens.json                       # 色彩、路径、缩放、排序单一数据源
├── preview/
│   └── sheet-overview.png                   # 4 款光学版 + 纯 Path 扁平版 + 字标 + 单色总览
├── svg/
│   ├── lin-amber.svg                        # 朝阳琥珀 母版（含光晕/渐变/Mask）
│   ├── lin-ceramic.svg                      # 曦白琉璃 母版
│   ├── lin-sunset.svg                       # 霞光暮金 母版
│   ├── lin-champagne.svg                    # 清朗香槟 母版
│   ├── lin-auto.svg                         # CSS prefers-color-scheme 自动切换 SVG
│   ├── lin-monochrome.svg                   # 单色模板（纯 Path）
│   ├── lin-wordmark-dark.svg                # 深色横版字标（Lin 标 + Lindo LINUX.DO EDITION）
│   ├── lin-wordmark-light.svg               # 浅色横版字标
│   ├── foregrounds/                         # 严格纯 <path> 无 <mask>/<rect>/<circle>，直接兼容 generate-brand-vectors.py
│   │   ├── lin-amber-fg.svg
│   │   ├── lin-ceramic-fg.svg
│   │   ├── lin-sunset-fg.svg
│   │   └── lin-champagne-fg.svg
│   └── seasonal/                            # 可选节日延伸（不强求本期接入）
│       ├── lin-christmas.svg
│       ├── lin-spring.svg
│       └── lin-midautumn.svg
├── android/res/
│   ├── mipmap-anydpi-v26/                   # ic_lindo_lin_{auto,amber,ceramic,sunset,champagne}.xml（均含 <monochrome>）
│   ├── drawable/                            # *_bg.xml / *_fg.xml（API 24+ aapt 渐变矢量，无 Mask！）+ ic_lindo_lin_mono.xml
│   ├── drawable-night/                      # ic_lindo_lin_auto_{bg,fg}.xml（深色自动切换朝阳琥珀）
│   └── mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/
│       └── ic_launcher_lin_{amber,ceramic,sunset,champagne}[_round].png
├── harmonyos/
│   └── lin-{amber,ceramic,sunset,champagne}/
│       ├── background.png                   # 1024×1024 满铺光学底釉
│       ├── foreground.png                   # 1024×1024 透明前景（含柔晕）
│       ├── layered_image.json               # 分层图标引用模板
│       └── preview-256.png
├── ios/
│   ├── AppIcon-lin-amber-1024.png           # Dark 默认（满铺无圆角）
│   ├── AppIcon-lin-ceramic-1024.png         # Any/Light 默认（满铺无圆角）
│   ├── AppIcon-lin-sunset-1024.png
│   ├── AppIcon-lin-champagne-1024.png
│   └── AppIcon-lin-tinted-1024.png          # iOS 18+ Tinted 单色版
├── desktop/
│   ├── macos/
│   │   ├── lin-{amber,ceramic,sunset,champagne}.icns
│   │   ├── lin-{amber,ceramic,sunset,champagne}-1024.png
│   │   ├── tray.png                         # 66×66 菜单栏模板（对齐现有 desktop-tauri/src-tauri/icons/tray.png）
│   │   ├── trayTemplate.png                 # 22×22 @1x
│   │   └── trayTemplate@2x.png              # 44×44 @2x
│   ├── windows/
│   │   ├── lin-{amber,ceramic,sunset,champagne}.ico  # 多尺寸 16/24/32/48/64/128/256
│   │   └── tray-light.png                   # 32×32 深色任务栏白色托盘图标
│   ├── linux/
│   │   ├── lin-{amber,ceramic,sunset,champagne}/{512,256,128,64,48,32,16}x*.png
│   │   └── tray-light.png
│   └── tauri-icons-dropin/                  # 与 desktop-tauri/src-tauri/icons/ 同名镜像（默认 lin-amber）
└── web/
    ├── favicon.svg                          # 自动跟随 prefers-color-scheme
    ├── favicon.png                          # 48×48（浅色默认曦白琉璃）
    ├── apple-touch-icon.png                 # 180×180（浅色默认）
    └── lin-{amber,ceramic,sunset,champagne}/{favicon-32,favicon-48,apple-touch-icon,icon-192,icon-512,maskable-512}.png
```

---

## 5. 开发组逐端接入清单（基于当前仓库真实路径）

### 5.1 Android（`composeApp/src/androidMain` + `commonMain`）

1. **拷贝资源**：将 `design/brand-v4/android/res/` 合并至 `composeApp/src/androidMain/res/`（`drawable/`、`drawable-night/`、`mipmap-anydpi-v26/`、`mipmap-*/`）。
   - 若同时需要 Compose `painterResource` 使用扁平矢量，把 `design/brand-v4/svg/foregrounds/*-fg.svg` 接入 `scripts/generate-brand-vectors.py`（所有路径均严格为扁平 `<path>`，单条远低于 30 KB AAPT 限制）。
   - `values/colors.xml` 与 `values-night/lindo_icon_colors.xml` 保持不变，供旧版零度娘 / 办公图标继续使用。
2. **数据与枚举**：修改 [`LinDoAppIcon.kt`](../composeApp/src/commonMain/kotlin/do_/linux/lindo/ui/LinDoAppIcon.kt)：
   - 将 `lin_auto` / `lin_amber` / `lin_ceramic` / `lin_sunset` / `lin_champagne` 加到 `LinDoIconArtwork` **最前面**，统一 `isMascot = false`；
   - 更新 `LinDoAppIcon.Default` 为新的默认项（`lin_auto`），`Choices` 顺序自动置顶；
   - **重要**：应用内图标预览瓷砖（`LinDoLauncherIconTile`）建议直接渲染对应高保真 PNG 或渐变 `Brush`，以完整呈现「朝阳琥珀 / 曦白琉璃」的光感。
3. **系统自动黑/白底切换**：
   - `ic_lindo_lin_auto.xml` 已通过 `drawable/`（浅色 `曦白琉璃`）+ `drawable-night/`（深色 `朝阳琥珀`）实现**零运行时代码自动切换**（系统深浅色切换后 Launcher 会刷新 Adaptive Icon）。
4. **Manifest 与别名管理**：
   - 在 [`composeApp/src/androidMain/AndroidManifest.xml`](../composeApp/src/androidMain/AndroidManifest.xml) 新增 5 个 `<activity-alias>`（`.LauncherIcon_lin_auto` 等），默认仅新安装启用 `lin_auto`；**保留全部既有 `.LauncherIcon_*` 别名**，避免老用户升级后图标消失。
   - 核对 [`AndroidAppIconManager.kt`](../composeApp/src/androidMain/kotlin/do_/linux/lindo/AndroidAppIconManager.kt) 继续沿用「前台暂存、`onStop()` 原子切换」策略（零杀进程）。
5. **字节码与 APK 门禁**：
   - 遵守 `AGENTS.md`：每个 `@Composable` JVM 字节码 `< 62,500 B`、DEX 寄存器 `< 256`；合入后必须执行 `scripts/fast-verify.sh --compose-only --apk <release.apk>`。

### 5.2 Desktop Compose（`composeApp/src/desktopMain`）

- 修改 [`DesktopAppIconManager.kt`](../composeApp/src/desktopMain/kotlin/do_/linux/lindo/DesktopAppIconManager.kt)：
  - 当前 `render()` 只支持纯色圆角底 + 扁平 `<path>`；对新 4 款（及 `lin_auto`）改为直接加载打包的光学 PNG（或 Skia 渐变绘制），并监听 `AppAppearance.onSystemAppearanceChanged` 在 `lin_auto` 模式下于 `lin-amber` ↔ `lin-ceramic` 间即时刷新 Dock / 任务栏图标。

### 5.3 Desktop Tauri — macOS / Windows / Linux（`desktop-tauri/`）

1. **打包默认图标**：用 `design/brand-v4/desktop/tauri-icons-dropin/` 替换 `desktop-tauri/src-tauri/icons/`（默认打包 `lin-amber`；如需浅色打包可替换 `lin-ceramic`）。
2. **Rust 校验白名单**：修改 [`desktop-tauri/src-tauri/src/legacy.rs`](../desktop-tauri/src-tauri/src/legacy.rs)：
   - 在 `VALID_APP_ICONS` 顶部加入 `"lin_auto", "lin_amber", "lin_ceramic", "lin_sunset", "lin_champagne"`（更新数组长度 `33 → 38`）；
   - 将 `default_app_icon()` 改为 `"lin_auto"`（旧配置值仍在白名单内，升级无损）。
3. **前端图标库与动态切换**：修改 [`desktop-tauri/src/lib/appIcons.ts`](../desktop-tauri/src/lib/appIcons.ts)：
   - 将 4 款新 SVG 拷入 `desktop-tauri/public/brand/icons/`（或复用 `svg/lin-*.svg`），在 `DESKTOP_ICON_ARTWORKS` **最前面**插入 4 项及 `lin_auto`；
   - 更新 `DEFAULT_DESKTOP_APP_ICON = "lin_auto"`；
   - 在 `resolveDesktopIconBackgroundHex` / 图标运行时切换逻辑中监听 `prefers-color-scheme: dark` 与应用内外观变化：`lin_auto` 深色渲染 `lin-amber` PNG、浅色渲染 `lin-ceramic` PNG，写入缓存并更新窗口/Dock/任务栏图标；
   - **macOS 菜单栏托盘**：使用 `trayTemplate.png` + `trayTemplate@2x.png` 配合 `icon_as_template(true)` 自动适配深浅菜单栏；Windows / Linux 深色任务栏使用 `tray-light.png`。
4. **侧栏 / Loading / 首页品牌位**：同步检查 `SideRail.tsx`、`HomeFeedPane.tsx`、`MascotIllustration.tsx` 与 `LinDoMascot.kt` 中的 `LinDoLoadingIndicator`，当选用 `lin_*` 时渲染对应光感图标与光色呼吸环（`#FFB340` / `#FF9D2A` / `#FF9662` / `#F5CE62`）。

### 5.4 HarmonyOS NEXT（独立仓接入）

1. 将 `design/brand-v4/harmonyos/lin-*/{background,foreground}.png` 拷贝至 `AppScope/resources/base/media/`，搭配 `layered_image.json` 配置 `app.json5` 的 `icon`；
2. 深浅自动切换：在 `AppScope/resources/base/media/` 放置 `lin-ceramic`（浅色默认），在 **`AppScope/resources/dark/media/`** 放置同名 `lin-amber`（深色默认），由系统自动切换；
3. 若支持应用内切换图标（动态桌面图标能力），按 `lin_auto → lin_amber → lin_ceramic → lin_sunset → lin_champagne → 既有图标` 顺序暴露。

### 5.5 iOS / iPadOS（后续统一架构端接入）

1. `Assets.xcassets/AppIcon.appiconset` 配置 iOS 18+ 三槽位：
   - **Any (Light)** → `design/brand-v4/ios/AppIcon-lin-ceramic-1024.png`
   - **Dark** → `design/brand-v4/ios/AppIcon-lin-amber-1024.png`
   - **Tinted** → `design/brand-v4/ios/AppIcon-lin-tinted-1024.png`
2. 4 款独立图标同步注册至 `CFBundleAlternateIcons`，按 `[lin-amber, lin-ceramic, lin-sunset, lin-champagne]` 置顶排序。

### 5.6 Web / 官网 / PWA（`website/public/`）

- 替换 `favicon.svg` ← `design/brand-v4/web/favicon.svg`（内置 `prefers-color-scheme` 自动切换浅色曦白 / 深色朝阳琥珀）；
- 替换 `favicon.png` / `apple-icon.png` / `icon-192.png` / `icon.png` ← 对应 `design/brand-v4/web/` 文件（注意按官网浅/深主题选定 `lin-ceramic` 或 `lin-amber`）。

---

## 6. 回归与验收清单

- [ ] **Android**：
  - 全新安装默认图标：浅色系统显示 `曦白琉璃`，切换系统深色模式后变为 `朝阳琥珀`；
  - 开启 Android 13+「Themed Icons」正常显示单色 `Lin` 标志（无黑块、无裁切）；
  - 通过 Debug 入口 `lindo.preview=icon` 校验全部新/旧 VectorDrawable 均可被原生 inflater 正常绘制；
  - 覆盖安装旧版本（已选 `classic_amber` / `code_white`）后保留原选择、桌面快捷方式不丢失；
  - 更新并运行 `SharedNativeIconTest.kt`、`ThemeControlsRegressionTest`，并通过 `scripts/verify_android_bytecode.py --apk`。
- [ ] **Desktop (Tauri + Compose Desktop)**：
  - `legacy.rs` 单元测试与 `appIconSwitching.test.ts` 更新通过，新默认 `lin_auto` 与 4 款图标排序靠前；
  - macOS Dock 中与 Notion / Linear / Raycast 同排尺寸、圆角与光学体量一致（`9.7%` 外留白正确）；
  - 切换 macOS / Windows 系统深浅色时，`lin_auto` 图标在 `朝阳琥珀` ↔ `曦白琉璃` 之间实时切换；
  - macOS 菜单栏托盘模板图标在浅/深壁纸下反色清晰；
  - Windows 任务栏 `16 / 24 / 32px` 与 Linux hicolor 各尺寸清晰无发虚。
- [ ] **隐私与看板娘联动**：
  - 开启「隐藏看板娘」后，4 款 `Lin` 图标保持展示不被替换为 `official`。
