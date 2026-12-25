# Android / KMP 使用指南（`lindo-ui-compose`）

- **目标端**：Android 7.0+（Kotlin Multiplatform + Jetpack Compose Multiplatform）
- **Gradle 模块 / Maven 坐标**：`:lindo-ui-compose` / `do.linux.lindo:lindo-ui-compose`
- **包路径**：[`packages/compose`](../../packages/compose)
- **Kotlin 命名空间**：`do_.linux.lindoui.*`
- **覆盖范围**：全量 **99 件规范组件**（L0–L5）+ **157 枚懒加载矢量图标**（`LindoIcons`）+ 4 维主题与可拓展 `LindoThemePack` + 220ms 丝滑色彩过渡。

---

## 1. 接入 `LindoThemeProvider`（含可拓展主题包与丝滑过渡）

```kotlin
import do_.linux.lindoui.foundations.LindoThemeProvider
import do_.linux.lindoui.tokens.LindoBrandTheme
import do_.linux.lindoui.tokens.LindoColorPreset

LindoThemeProvider(
    isDark = isSystemInDarkTheme(),
    preset = LindoColorPreset.LINDO_DEFAULT,
    brandTheme = LindoBrandTheme.OFFICIAL_GOLD,
    isLightweight = false,
    themePackId = "warm_paper", // 可选：内置 oled_midnight / warm_paper / winter_hearth 或运行时注册 ID
    fontScale = 1.0f,           // 0.88 / 0.94 / 1.0 / 1.12 / 1.28
    reduceMotion = false,       // true 时自动关闭过渡动效与循环微动
    animateThemeTransition = true,
) {
    // 任意子组件均可通过 LindoTheme.palette / LindoTheme.fontScales / LindoTheme.extensions 访问
}
```

## 2. 运行时扩展注册（零改库源码）

```kotlin
// 1. 注册节日/自定义主题包
LindoThemePackRegistry.register(mySpringPack)
// 2. 注册自定义矢量图标（LindoIcon(name = "CustomLantern") 即插即用）
LindoIconRegistry.register("CustomLantern", lanternVector)
// 3. 动态追加社区新版块/新标签视觉规则
LindoCommunityRegistry.registerCategories(listOf(...))
```

## 3. Compose 工程守则
1. **D8/ART 字节码红线**：单个 `@Composable` 函数务必保持精简（远离 `62,500 B` JVM 字节码与 `200` DEX 寄存器门禁阈值），复杂界面拆分子 Composable。
2. **触控热区**：所有按钮、芯片、图标、复选框必须确保 `.sizeIn(minWidth = 44.dp, minHeight = 44.dp)` 双向命中区域（外层可点盒优先，绝不嵌套交互控件）。
3. **无图库强耦合**：`LindoAvatar` 与 `LindoImageLightbox` 通过 `imageContent: (@Composable (Modifier) -> Unit)?` 槽位解耦，宿主按需接入 Coil 3。
4. **禁止裸弹层**：禁止直接使用未包装的 Material3 默认 28dp `AlertDialog` / `ModalBottomSheet` / `DropdownMenu`，统一经由 `LindoModalShell` / `LindoBottomSheet` / `LindoPopoverMenu`。
5. **缺省居中契约**：`LindoRadioGroup`、`LindoCheckbox`、`LindoSwitch`、`LindoSettingActionRow` 在未传 `description` 时自动采用 `Alignment.CenterVertically`。
