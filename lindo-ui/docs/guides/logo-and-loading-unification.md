# Lindo 全端 Logo 与 Loading 统一使用说明（单一规范 · 禁止散落自造）

> **适用范围**：Desktop (`desktop-tauri` / `@lindo/ui-react`) · Android (`composeApp` / `:lindo-ui-compose`) · HarmonyOS NEXT (`harmony-app` / `@lindo/ui-arkui`) · iOS / macOS (`LindoUI` SwiftPM)。  
> **核心铁律**：全端所有 **品牌 Logo 展示** 与 **加载态（Loading）** 一律走统一入口，**禁止**各业务页面私自拼接图片、手写转圈 SVG/Canvas 或重复发明动画。

---

## 一、核心原则（先看这 4 条）

1. **Logo 是唯一视觉主体，不再单独维护全身立绘 PNG**
   - 无论当前用户选择的是 **零度娘 App Logo 头像（5 款表情）**、**新 Brand v4 光感 `Lin` 图标（4 款）** 还是 **办公图标（`LINUX DO` / 代码 / 飞羽 / 闪讯 / 气泡）**，所有品牌标识、欢迎页主视觉、空态占位、整页加载中心全部直接复用 **同一套 App Logo 组件**。
   - **严禁**任何业务页面再直接导入或渲染旧版 `lindo_mascot_{greeting,reading,waiting,rest,retry,success}.png`。
2. **Loading 采用「主体跟 Logo 走 × 光轨跟主题包走」正交架构**
   - **中心主体**：自动读取当前选中的 App Logo（或 `LindoBrandMark` / `ThemePack.extensions.loadingIcon`）。
   - **外圈光轨**：自动读取当前主题包的 `extensions.loadingStyle`（默认 `amber-comet` 彗星光弧；`warm_paper` → `ink-pulse` 暖纸双细环；`oled_midnight` → `hairline-orbit` OLED 零溢光极细单弧；`winter_hearth` → `ember-snow` 暖炉微雪绕轨；节日拓展 → `lantern-glow` 双灯晕绕轨）。
3. **Loading 三层级选型（禁止混用）**

| 层级 | 使用场景 | `lindo-ui` 唯一组件 | 视觉规范 |
| --- | --- | --- | --- |
| **L1 · 整页 / 区块居中加载** | 冷启动、登录/切号遮罩、页面首屏拉取、空态切换 | `LindoPageLoader` (`LD-PAGE-LOADER`) | App Logo / BrandMark + 主题联动外圈光轨 + 极简文案（可选 3 点波浪） |
| **L2 · 内容区骨架屏** | 帖子列表、阅读器楼层、个人页数据加载 | `LindoSkeleton` (`LD-SKELETON`) | 丝滑 105° 柔光扫过，深浅色均清晰可见（禁用顿挫 `steps()`） |
| **L3 · 行内 / 按钮 / 分页底栏** | 列表“加载更多”、局部刷新按钮、输入框内加载 | `LindoSpinner` / `LindoLoadStateFooter` / `LindoRefreshButton` | 纯线性克制转圈（14–20px），**严禁塞入 Logo 或弹跳动画** |

4. **防误冻与无障碍铁律**
   - **轻量主题 / 隐藏吉祥物（`lightweight` / `hideMascot`）**：自动降级为克制线性转圈（Desktop `.lindo-std-spinner`、Android `CircularProgressIndicator`、Harmony 原生 `LoadingProgress()`、iOS `LindoSpinner`），**禁止**变成静止图标。
   - **弹窗 / 编辑器 / 分屏失焦**：只允许暂停背景装饰动画（如头像动态光晕），**严禁**冻结当前前景或弹窗内的 Loading 动效；仅窗口真正不可见（`lindo-page-hidden`）或用户显式开启降动效（`reduceMotion`）时挂起装饰动效。
   - **功能性刷新保活（`LD-211`）**：`LindoRefreshButton` 在用户主动点击刷新时，即使开启 `reduceMotion` 也保持线性旋转回执（除非显式传 `animated={false}`）。

---

## 二、全端统一符号对照表（查表即用）

| 能力 | Web / Desktop (`@lindo/ui-react`) | Android / KMP (`:lindo-ui-compose`) | HarmonyOS NEXT (`@lindo/ui-arkui`) | iOS / macOS (`LindoUI`) |
| --- | --- | --- | --- | --- |
| **品牌 Logo 标志** | `LindoBrandMark` | `LindoBrandMark` | `LindoBrandMark` | `LindoBrandMark` |
| **App Icon 卡片（设置选择器）** | `LindoAppIconTile` | `LindoAppIconTile` | `LindoAppIconTile` | `LindoAppIconTile` |
| **L1 整页/区块加载** | `LindoPageLoader` | `LindoPageLoader` | `LindoPageLoader` | `LindoPageLoader` |
| **L2 骨架屏占位** | `LindoSkeleton` | `LindoSkeleton` | `LindoSkeleton` | `LindoSkeleton` |
| **L3 线性转圈** | `LindoSpinner` | `LindoSpinner` | `LindoSpinner` | `LindoSpinner` |
| **L3 分页底栏** | `LindoLoadStateFooter` | `LindoLoadStateFooter` | `LindoLoadStateFooter` | `LindoLoadStateFooter` |
| **L3 刷新按钮** | `LindoRefreshButton` | `LindoRefreshButton` | `LindoRefreshButton` | `LindoRefreshButton` |
| **光轨风格枚举** | `LindoPageLoaderStyle` | `LindoPageLoaderStyle` | `LindoPageLoaderStyle` | `LindoPageLoaderStyle` |

> **说明（现网主端兼容桥接）**：在 `desktop-tauri`、`composeApp`、`harmony-app` 尚未整体切入 `@lindo/ui-*` 包依赖的过渡期内，三端现有公共组件已完成 **1:1 视觉与行为对齐**（全部停用旧全身 PNG，统一复用当前选中的 App Logo + 彗星光环）：
> - Desktop：`BrandMarkIcon` / `MascotIllustration`（`desktop-tauri/src/components/MascotIllustration.tsx`）
> - Android：`LinDoIconArtworkImage` / `LinDoMascot` / `LinDoLoadingIndicator`（`composeApp/.../ui/LinDoMascot.kt`）
> - Harmony：`LinDoIconArtworkView` / `LinDoMascot` / `LinDoLoadingIndicator`（`harmony-app/.../ui/LinDoMascot.ets`）
>
> **新页面、新弹窗与未来全面迁移一律按下方 §三 直接引用 `lindo-ui` 组件，不再在业务侧新增第二套包装。**

---

## 三、四端标准接入代码（Copy-Paste 即用）

### 1. Web / Desktop（React 19 + Tailwind v4：`@lindo/ui-react`）

```tsx
import "@lindo/ui-react/styles/tokens.css";
import "@lindo/ui-react/styles/lindo-ui.css";
import {
  LindoThemeProvider,
  LindoBrandMark,
  LindoPageLoader,
  LindoLoadStateFooter,
  LindoSkeleton,
  LindoSpinner,
  LindoRefreshButton,
} from "@lindo/ui-react";

// 1) 应用根节点：统一注入主题包、App Logo 变体与全局 Loading 默认值
export function AppRoot({ children }: { children: React.ReactNode }) {
  return (
    <LindoThemeProvider
      mode="dark"
      themePack="winter_hearth" // 自动激活 ember-snow 光轨
      components={{
        loading: {
          animated: true,
          brandVariant: "auto",         // 自动跟随深浅色（深色朝阳琥珀 / 浅色曦白琉璃）
          pageLoaderVariant: "brand",   // 轻量模式下可切 "spinner"
          // 可选：如果宿主需要把当前用户选中的自定义 App Logo 头像注入 LindoPageLoader：
          // renderPageIndicator: ({ animated, compact, loadingStyle }) => <YourHostAppLogoRing ... />
        },
      }}
    >
      {children}
    </LindoThemeProvider>
  );
}

// 2) 顶栏 / 侧栏 / 欢迎页 Logo
<LindoBrandMark size={32} variant="auto" />

// 3) L1 整页 / 区块居中加载（自动跟随当前 ThemePack 的 loadingStyle）
<LindoPageLoader label="正在加载话题" description="首次同步可能稍候片刻" />

// 4) 轻量模式或强覆盖某种光轨
<LindoPageLoader compact variant="spinner" label="刷新中" />
<LindoPageLoader compact loadingStyle="lantern-glow" label="春节活动加载中" />

// 5) L2 首屏骨架屏 + L3 分页底栏 + 行内刷新
<LindoSkeleton height={16} width="72%" rounded="sm" />
<LindoLoadStateFooter state="loading" loadingLabel="正在加载更多回复…" />
<LindoRefreshButton refreshing={isRefreshing} onRefresh={handleRefresh} />
```

---

### 2. Android / KMP（Jetpack Compose：`:lindo-ui-compose`）

```kotlin
import do_.linux.lindoui.foundations.*
import do_.linux.lindoui.overlays.*
import do_.linux.lindoui.primitives.*

// 1) 根节点统一配置主题包与 Loading 默认行为
LindoThemeProvider(
    isDark = isDark,
    themePackId = "warm_paper", // 自动激活 INK_PULSE 双细环光轨
    componentDefaults = LindoComponentDefaults(
        loadingAnimated = true,
        pageLoaderVariant = if (isLightweight) LindoPageLoaderVariant.SPINNER else LindoPageLoaderVariant.BRAND,
        brandVariant = LindoBrandVariant.AUTO,
    ),
    // 可选：接入宿主当前选中的自定义 App Icon 头像
    // pageLoaderIndicator = { animated, compact -> HostAppLogoLoader(animated, compact) }
) {
    // 2) 统一品牌 Logo
    LindoBrandMark(size = 32.dp)

    // 3) L1 整页 / 区块加载（默认 loadingStyle = AUTO，自动读 ThemePack）
    LindoPageLoader(label = "正在加载话题", description = "随主题包自动切换光轨")

    // 4) L2 骨架屏 & L3 分页底栏 / 行内转圈
    LindoSkeleton(height = 16.dp, modifier = Modifier.fillMaxWidth(0.72f))
    LindoLoadStateFooter(state = LindoLoadFooterState.LOADING)
    LindoSpinner(size = 16.dp)
}
```

---

### 3. HarmonyOS NEXT（ArkUI HAR：`@lindo/ui-arkui`）

```ets
import {
  LindoBrandMark,
  LindoLoadStateFooter,
  LindoPageLoader,
  LindoSkeleton,
  LindoSpinner,
  LindoThemeState,
  createLindoThemeState
} from '@lindo/ui-arkui';

// 1) 页面根组件提供主题上下文（自动加载 ThemePack.extensions['loadingStyle']）
@Provide('lindoTheme') theme: LindoThemeState = createLindoThemeState({
  isDark: true,
  themePackId: 'winter_hearth', // 自动激活 'ember-snow' 光轨
  defaultsPatch: {
    loadingAnimated: true,
    pageLoaderVariant: 'brand',
    brandVariant: 'auto'
  }
});

// 2) 统一 Logo
LindoBrandMark({ sizeVp: 32, variant: 'auto' })

// 3) L1 整页 / 区块加载（复用全局 LindoSharedMotionTicker，零独立定时器）
LindoPageLoader({ label: '正在加载话题', description: '随主题自动联动' })

// 4) 如需宿主传入自定义 App Logo 头像槽位：
LindoPageLoader({ label: '加载中…', hasIndicator: true }) {
  // 放入宿主当前选中的 App Logo 组件
}

// 5) L2 骨架屏 & L3 行内/分页加载
LindoSkeleton({ heightVp: 16, widthPercent: '72%' })
LindoLoadStateFooter({ state: 'loading' })
LindoSpinner({ sizeVp: 16 })
```

---

### 4. iOS / macOS（SwiftUI SPM：`import LindoUI`）

```swift
import SwiftUI
import LindoUI

// 1) 应用根节点必须包 LindoThemeRoot（注入主题包、字阶与动效开关）
LindoThemeRoot(
    isDark: true,
    themePackId: "oled_midnight", // 自动激活 .hairlineOrbit 极细零溢光单弧
    defaults: LindoComponentDefaults(
        loadingAnimated: true,
        pageLoaderVariant: .brand,
        brandVariant: .auto
    )
) {
    VStack(spacing: 16) {
        // 2) 统一品牌 Logo
        LindoBrandMark(variant: .auto, size: 32)

        // 3) L1 整页 / 区块加载
        LindoPageLoader(label: "正在加载话题", description: "随主题包自动联动")

        // 4) 宿主自定义 Logo 指示器（零 AnyView 泛型槽位）
        LindoPageLoader(label: "加载中…") {
            LindoBrandMark(variant: .amberDawn, size: 36)
        }

        // 5) L2 骨架屏 & L3 分页底栏 / 线性转圈
        LindoSkeleton(height: 16, width: 200)
        LindoLoadStateFooter(state: .loading)
        LindoSpinner(size: 16)
    }
}
```

---

## 四、主题包联动与节日皮肤扩展指南

所有内置及未来新增主题包，只需在 `lindo-ui/tokens/packs/<pack_id>.pack.json` 的 `extensions` 中声明 `loadingStyle`（可选加 `loadingVariant` / `loadingIcon`），运行 `npm run tokens:build` 后四端即刻零代码生效：

| `loadingStyle` 取值 | 视觉效果 | 内置归属主题包 |
| --- | --- | --- |
| `amber-comet`（默认） | 暖金变速彗星光弧 + Logo 轻呼吸 | 默认主题（`lindo_default`） |
| `ink-pulse` | 外弧 + 内层虚线墨金双环呼吸 | `warm_paper`（护眼暖纸） |
| `hairline-orbit` | 1.5px 极细零溢光精密单弧 | `oled_midnight`（纯黑 OLED） |
| `ember-snow` | 琥珀暖弧 + 逆向微雪星点绕轨 | `winter_hearth`（冬夜暖炉 / 圣诞） |
| `lantern-glow` | 暖金弧 + 双色灯晕绕轨 | 春节 / 喜庆节日主题包 |

**示例（新增春节皮肤只需加两行 JSON）**：
```json
{
  "id": "spring_lantern",
  "label": "新春灯火",
  "kind": "seasonal",
  "extensions": {
    "loadingStyle": "lantern-glow",
    "surfaceTag": "SPRING"
  }
}
```

---

## 五、全端存量迁移清单 & AI Agent 严禁清单

### 存量代码对照替换表（从主端私有组件迁至 `lindo-ui`）

| 端 | 历史散落写法（逐步淘汰） | 目标统一入口（`lindo-ui`） |
| --- | --- | --- |
| **Desktop** | `BrandMarkIcon` / `MascotIllustration(pose="waiting")` / `<div className="lindo-shimmer">` | `LindoBrandMark` / `LindoPageLoader` / `LindoLoadStateFooter` / `LindoSkeleton` |
| **Android** | `LinDoIconArtworkImage` / `LinDoMascot` / `LinDoLoadingIndicator` | `LindoBrandMark` / `LindoPageLoader` / `LindoLoadStateFooter` / `LindoSkeleton` |
| **Harmony** | `LinDoIconArtworkView` / `LinDoMascot` / `LinDoLoadingIndicator` | `LindoBrandMark` / `LindoPageLoader` / `LindoLoadStateFooter` / `LindoSkeleton` |
| **iOS** | 无历史包袱，自第一天起直接全量使用 | `LindoBrandMark` / `LindoPageLoader` / `LindoLoadStateFooter` / `LindoSkeleton` |

### AI Agent / 开发者 Review 自查清单（违反直接打回）

- [ ] **禁止**在任何 UI 代码里新增对 `lindo_mascot_*.png` 全身旧图的引用。
- [ ] **禁止**在按钮、输入框、列表“加载更多”里放 `LindoPageLoader` 或 `animate-bounce`；行内一律用 `LindoSpinner` / `LindoLoadStateFooter`。
- [ ] **禁止**手写独立 `setInterval` 或硬编码十六进制色值来实现加载圈（Harmony 复用 `LindoSharedMotionTicker`，颜色一律走语义 Token）。
- [ ] **禁止**在打开弹窗/抽屉或窗口轻度失焦时对前景 Loading 施加 `animation: none !important`。
- [ ] **必须**在修改 `tokens/foundation.tokens.json` 或 `tokens/packs/*.pack.json` 后执行 `cd lindo-ui && npm run tokens:build && npm run verify:ssot`。
