# iOS / macOS 使用指南（`LindoUI`）

- **目标端**：iOS 16.0+ / iPadOS 16.0+ / macOS 13.0+（Swift 5.9+ · SwiftUI · Swift Package Manager）
- **模块名**：`LindoUI`（`import LindoUI`）
- **包路径**：[`packages/ios-swiftui`](../../packages/ios-swiftui)
- **移动端统一原则**：API 能力、可选槽位缺省居中、交互反馈与视觉密度 **1:1 对齐 Android Compose（`:lindo-ui-compose`）与 HarmonyOS NEXT（`@lindo/ui-arkui`）**。
- **覆盖范围**：全量 **61 件规范组件**（L0–L5）+ **157 枚矢量图标**（内置线程安全 `LindoSVGPathParser` + `Canvas`）+ 4 维主题与可拓展 `LindoThemePack` + 220ms 丝滑切换。

---

## 1. 接入 `LindoThemeRoot`（含可拓展主题包与丝滑过渡）

```swift
import SwiftUI
import LindoUI

struct DemoScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var themePackId: String? = "warm_paper"

    var body: some View {
        LindoThemeRoot(
            isDark: colorScheme == .dark,
            preset: .lindoDefault,
            brandTheme: .officialGold,
            isLightweight: false,
            fontScale: 1.0,            // 0.88 / 0.94 / 1.0 / 1.12 / 1.28
            themePackId: themePackId,  // 内置 oled_midnight / warm_paper / winter_hearth 或运行时注册 ID
            animateThemeTransition: true
        ) {
            VStack(spacing: 0) {
                LindoPageTopBar(title: "LINUX DO")
                LindoTopicRow(
                    title: "Lindo UI 四端原生设计系统全量就绪",
                    authorName: "lucas",
                    category: "开发调优",
                    tags: ["开源", "SwiftUI"],
                    likes: 42,
                    replies: 18,
                    views: "1.2k",
                    timeAgo: "刚刚"
                )
            }
        }
    }
}
```

## 2. 运行时扩展注册（零改库源码）

```swift
// 1. 注册节日/自定义主题包
LindoThemePackRegistry.register(
    LindoThemePack(
        id: "spring_lantern",
        label: "新春暖灯",
        kind: "seasonal",
        darkSurface: LindoSurfaceOverrides(canvas: Color(lindoHex: 0x191314)),
        darkBrand: LindoBrandAccentOverrides(accent: Color(lindoHex: 0xF59E0B)),
        extensions: ["surfaceTag": "SPRING"]
    )
)

// 2. 注册自定义 24x24 矢量图标（LindoIcon("CustomLantern") 即插即用）
LindoIconRegistry.register(
    LindoIconVectorSpec(name: "CustomLantern", paths: [LindoIconPathSpec(d: "M12 2 L12 22", hasStroke: true)])
)

// 3. 动态追加新版块/新标签视觉规则
LindoCommunityRegistry.registerTags([
    LindoTagVisualRule(id: "ios-native", iconName: "AppleLogo", color: Color(lindoHex: 0x60A5FA), exact: ["iOS原生"], contains: [], exactLower: ["swiftui"])
])
```

## 3. SwiftUI 工程守则
1. **原生优先**：底部抽屉 `LindoBottomSheet` 与日期选择器 `LindoDatePicker` 使用系统原生 `.sheet` + `.presentationDetents([.medium, .large])` 与 `.datePickerStyle(.graphical)`；锚定菜单 `LindoPopoverMenu` 与 `LindoSelect` 使用 `.popover`；毛玻璃严格限定在 `LindoFloatingGlassBar` 白名单内并在轻量模式或 `reduceMotion` 下自动退化为实底表面。
2. **并发与热区**：全部 Token、Theme、Registry 与数据模型均标注 `Sendable`；所有可点击控件热区严守 Apple HIG `≥ 44pt`。
3. **缺省居中契约**：`LindoRadioGroup`、`LindoCheckbox`、`LindoSwitch`、`LindoSettingActionRow`、`LindoStatusBanner`、`LindoPopoverMenu` 在未传 `description` 时自动垂直居中（`.center`）。
4. **零外部依赖**：纯 SwiftUI 实现，可直接通过本地 Swift Package 路径或独立 Git Tag 接入未来的 Lindo iOS 客户端。
