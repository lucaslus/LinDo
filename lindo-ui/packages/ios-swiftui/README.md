# `LindoUI` — Lindo UI iOS / macOS 原生 SwiftUI 组件库（Swift Package）

面向 iOS 16.0+ / iPadOS 16.0+ / macOS 13.0+ 的零外部依赖纯血 SwiftUI Swift Package。  
**移动端统一契约**：组件结构、可选槽位缺省居中规则、状态流转与交互行为 **1:1 严格对齐 Android Compose（`:lindo-ui-compose`）与 HarmonyOS NEXT（`@lindo/ui-arkui`）**，确保未来 iOS 客户端开箱即具备完全统一的移动端体验。

---

## 核心交付

- **99 件规范组件（L0–L5）**：零外部依赖纯 SwiftUI 实现，涵盖主题根（`LindoThemeRoot`）、157 枚矢量图标、Brand v4 双叶 Pro 标、原语（含 `LindoProgressBar`）、表单（含 `LindoFormatToolbar`、`LindoEmojiPicker`、`LindoChatComposerBar`、`LindoTagMultiInput`、`LindoSuggestionStrip`、`LindoDateRangeBar`）、布局与列表（含 `LindoFullScreenPage`、`LindoBottomNavBar`、`LindoOpenTabsBar`、`LindoDataTable`、`LindoAccordion`、`LindoSideRail`、`LindoPullRefreshContainer`、`LindoQuickEntryTile`）、弹层与状态反馈（含 `LindoUploadStatusBar`、`LindoNewItemsPill`、`LindoInTopicFindBar`、`LindoFloatingEdgeFab`、`LindoEarlierRepliesDivider`、`LindoActionSheet`、`LindoInlineConfirmBar`、三档外链安全）、以及社区阅读/聊天/编辑器模式（含 `LindoUserIdentityLockup`、`LindoFloorScrubberRail`、`LindoPollCard`、`LindoInlineQuoteCard`、`LindoChatBubble`、`LindoTypographyPanel`、`LindoTocPanel`、`LindoRevisionDiffView`、`LindoPostHeaderLine`、`LindoPinnedTopicsBar`、`LindoTopicMapStrip`、`LindoReactionPicker`、`LindoFileAttachmentCard`、`LindoActivityRow`、`LindoShortcutGuide` 等）。
- **157 枚矢量图标 + 原生 SVG Path 解析器**：`Tokens/LindoIcons.swift` 同步主仓 157 枚图标，由内置线程安全 `LindoSVGPathParser` 解析全部 SVG 1.1 路径命令（含 W3C 椭圆弧 `A/a` → 三次贝塞尔转换）并经 SwiftUI `Canvas` Retina 清晰渲染。
- **可拓展主题包与 220ms 丝滑过渡**：内置 `oled_midnight` / `warm_paper` / `winter_hearth`，支持运行时 `LindoThemePackRegistry.register(...)`、`LindoIconRegistry.register(...)`、`LindoCommunityRegistry.registerCategories/Tags(...)`，通过 `.animation(.easeInOut(duration: 0.22))` 丝滑过渡并在 `reduceMotion` 下零动画瞬切。
- **Swift 并发安全与场景隔离**：全量 Token、Theme、Registry 与数据模型均支持 `Sendable`；请在应用根视图包裹 `LindoThemeRoot`（或每个多窗口场景各自包裹一个 `LindoThemeRoot`），以实时传播系统 Dynamic Type、Reduce Motion 与窗口级隔离的 `EnvironmentValues.lindoEscapeStack`（弹层/快捷键顶层仲裁栈）。
- **平台最低要求**：iOS 16.0+ / iPadOS 16.0+ / macOS 13.0+（与 `Package.swift` 完全一致）。提示：SwiftUI 业务页推荐优先使用 `.lindoBottomSheet(...)` 修饰器挂载底部抽屉，`LindoBottomSheet` 结构体保留用于 99 件规范符号的跨端 1:1 映射。

---

## 本地构建与测试

```bash
# 在 lindo-ui/ 根目录运行
npm run test:swift

# 或在包目录直接执行
cd packages/ios-swiftui && swift test
```

详细接入示例见 [`docs/guides/ios-swiftui.md`](../../docs/guides/ios-swiftui.md)。
