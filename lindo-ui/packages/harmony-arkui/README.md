# `@lindo/ui-arkui` — Lindo UI HarmonyOS NEXT 原生组件库（HAR）

面向 HarmonyOS NEXT（API 12+ Stage 模型）的纯血 ArkUI / 严格 ArkTS 静态共享包（HAR）。  
**移动端统一契约**：组件结构、可选槽位缺省居中规则、状态流转与交互行为 **1:1 严格对齐 Android Compose（`:lindo-ui-compose`）**，确保 Android、HarmonyOS 与后续 iOS 三端移动端体验完全一致。

---

## 核心交付

- **99 件规范组件（L0–L5）**：全量由 [`Index.ets`](./Index.ets) 导出，覆盖主题根、157 枚矢量图标、Brand v4 双叶 Pro 标、基础原语、表单与格式工具栏、表情/标签/日期区间选择、平铺设置/侧栏/下拉刷新/Bento 入口瓷砖、弹窗/底部抽屉/操作表/帖内查找/悬浮贴边钮/行内确认/状态与外链安全、以及命令搜索/榜单/正文块/楼层交互与快捷表态/话题行/概览条/置顶条/附件卡/灯箱/投票/聊天与修订 Diff/快捷键指南/短评 Boost。
- **157 枚矢量图标**：由 `tokens/icons.source.json` 自动生成至 `src/main/ets/tokens/LindoIcons.ets`，通过 `LengthMetricsUnit.PX` + `Path2D(..., PX)` 物理像素缩放绘制，彻底杜绝 HarmonyOS px/vp 缩微问题。
- **可拓展主题包与丝滑切换**：支持 `oled_midnight`、`warm_paper`、`winter_hearth` 以及运行时 `LindoThemePackRegistry.register(...)`，通过 `UIContext.animateTo(220ms, Curve.EaseOut)` 平滑切换，并在 `reduceMotion = true` 时零动画瞬切。
- **严格 ArkTS 零告警编译**：零 `any`/`unknown`、零未类型化对象字面量、零对象展开，直接通过 DevEco Studio `hvigorw assembleHar`（`typeCheck: true` + `strictMode`）。

---

## 本地校验、HAR 构建与 Hypium `ohosTest`

在 `lindo-ui/` 根目录运行：

```bash
# 1. 运行 HarmonyOS ArkTS 领域规则、注册表、异常隔离与 ohosTest 导入完整性测试
npm run test:harmony

# 2. 使用本机 DevEco Studio hvigorw 在隔离临时工程中真实打包 lindo_ui_arkui.har（含严格 ArkTS typeCheck）
npm run build:harmony-har

# 3. 校验四端 SSOT 与设计红线
npm run verify:ssot
```

### 在宿主 HarmonyOS 工程中挂载并运行 Hypium `ohosTest`

由于 `@lindo/ui-arkui` 是纯血 ArkUI 静态共享库（HAR），OpenHarmony 工具链不在独立 HAR 仓内提供运行态 `TestAbility` / `OpenHarmonyTestRunner`；本包已内置完整的 Stage 模型测试套件（`oh-package.json5` 声明 `@ohos/hypium: 1.0.19`、`build-profile.json5` 声明 `ohosTest` target、`src/ohosTest/module.json5`、`src/ohosTest/ets/test/List.test.ets` 与 `LindoUi.test.ets`，均直接解析 `../../../../Index`），真机/模拟器 Hypium 测试需挂载至宿主 HAP 工程（如 `harmony-app`）中执行：

1. 在宿主工程 `build-profile.json5` 的 `modules` 列表中注册本模块（`srcPath: "./lindo_ui_arkui"`，`targets: ["default", "ohosTest"]`）。
2. 在宿主工程根目录执行 `ohpm install` 拉取 `@ohos/hypium`。
3. 连接 HarmonyOS NEXT 真机或启动 DevEco Studio Emulator 后，在 DevEco Studio 右键运行 `src/ohosTest/ets/test/LindoUi.test.ets`，或执行 `hvigorw assembleHap --mode module -p module=lindo_ui_arkui@ohosTest`。

详细接入示例与 ArkTS 工程守则见 [`docs/guides/harmony-arkui.md`](../../docs/guides/harmony-arkui.md)。
