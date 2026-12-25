# HarmonyOS NEXT 使用指南（`@lindo/ui-arkui`）

- **目标端**：HarmonyOS NEXT（API 12+ Stage 模型，支持 Phone / Tablet / 2in1 折叠屏与平板分栏）
- **OHPM 包名 / 模块类型**：`@lindo/ui-arkui`（静态共享包 HAR，`lindo_ui_arkui`）
- **包路径**：[`packages/harmony-arkui`](../../packages/harmony-arkui)
- **移动端统一原则**：API 能力、可选槽位行为、交互反馈与视觉密度 **1:1 对齐 Android Compose（`:lindo-ui-compose`）**，从源头消除移动端多端交互分叉。
- **覆盖范围**：全量 **99 件规范组件**（L0–L5）+ **157 枚矢量图标**（`LindoIcons.ets`）+ 4 维主题与可拓展 `LindoThemePack` + 220ms `animateTo` 丝滑主题切换。

---

## 1. 接入 `LindoThemeProvider`（含可拓展主题包与丝滑过渡）

```ets
import {
  LindoThemeProvider,
  LindoBrandThemeKey,
  LindoColorPresetKey,
  LindoPageTopBar,
  LindoTopicRow
} from '@lindo/ui-arkui';

@Entry
@Component
struct DemoPage {
  @State isDark: boolean = true;
  @State preset: LindoColorPresetKey = 'lindo_default';
  @State brandTheme: LindoBrandThemeKey = 'OFFICIAL_GOLD';
  @State themePackId: string = 'warm_paper'; // 可选：oled_midnight / warm_paper / winter_hearth 或运行时注册 ID

  build() {
    LindoThemeProvider({
      isDark: this.isDark,
      preset: this.preset,
      brandTheme: this.brandTheme,
      isLightweight: false,
      themePackId: this.themePackId,
      fontScale: 1.0, // 0.88 / 0.94 / 1.0 / 1.12 / 1.28
      reduceMotion: false,
      animateThemeSwitch: true,
      content: () => {
        LindoPageTopBar({ title: 'LINUX DO' })
        LindoTopicRow({
          title: 'Lindo UI 多端设计系统正式落地',
          authorName: 'lucas',
          category: '开发调优',
          tags: ['开源', 'HarmonyOS'],
          likes: 42,
          replies: 18,
          views: '1.2k',
          timeAgo: '刚刚'
        })
      }
    })
  }
}
```

## 2. 运行时扩展注册（零改库源码）

```ets
import {
  LindoThemePackRegistry,
  LindoIconRegistry,
  LindoCommunityRegistry
} from '@lindo/ui-arkui';

// 1. 注册节日/自定义主题包
LindoThemePackRegistry.register({
  id: 'spring_lantern',
  label: '新春暖灯',
  description: '运行时动态注册的节日主题包',
  kind: 'seasonal',
  darkSurface: { canvas: '#191314' },
  darkBrand: { accent: '#F59E0B' },
  extensions: [{ key: 'surfaceTag', value: 'SPRING' }]
});

// 2. 注册自定义 24x24 矢量图标（LindoIcon({ name: 'CustomLantern' }) 即插即用）
LindoIconRegistry.register({
  name: 'CustomLantern',
  viewBoxW: 24,
  viewBoxH: 24,
  paths: [{ d: 'M12 2 L12 22', hasFill: false, fillOpacity: 1, evenOdd: false, hasStroke: true, strokeWidth: 2, tx: 0, ty: 0 }]
});

// 3. 动态追加新版块/标签视觉规则
LindoCommunityRegistry.registerTagRule({
  id: 'harmony-next',
  iconName: 'Rocket',
  color: '#38BDF8',
  exact: ['鸿蒙原生'],
  contains: [],
  exactLower: ['harmonyos']
});
```

## 3. HarmonyOS ArkTS 工程守则
1. **严格 ArkTS 零妥协**：禁止 `any`/`unknown`、`@Prop x?: T`、未类型化对象字面量、逐实例 `setInterval`（统一复用 `LindoSharedMotionTicker`）与负 `x` `responseRegion`；组件属性避开 `CustomComponent` 保留名（统一使用 `isEnabled`、`buttonSize`、`headerSize`、`modalSize`、`arrowDirection`）。
2. **矢量图标物理像素绘制**：`LindoIcon` 与 `LindoBrandMark` 强制使用 `CanvasRenderingContext2D(settings, LengthMetricsUnit.PX)` + `new Path2D(d, LengthMetricsUnit.PX)`，避免 vp/px 混用导致图标缩微。
3. **原生浮层与门户化**：`LindoModalShell` 与 `LindoImageLightbox` 通过 `bindContentCover` 挂窗体根层防分栏裁切；`LindoBottomSheet` / `LindoSelect` / `LindoDatePicker` 使用原生 `bindSheet`（`blurStyle: BlurStyle.NONE` 严守毛玻璃白名单）；`LindoPopoverMenu` 使用 `bindPopup` 锚定弹出。
4. **缺省居中契约**：`LindoRadioGroup`、`LindoCheckbox`、`LindoSwitch`、`LindoSettingActionRow`、`LindoStatusBanner`、`LindoPopoverMenu` 在未传 `description` 时自动 `VerticalAlign.Center` 垂直居中。
5. **真机编译验证**：在 `lindo-ui/` 根目录运行 `npm run test:harmony && npm run build:harmony-har` 即可通过 DevEco Studio `hvigorw` 实编产出 `.har` 包并验证全部 ArkTS 严格类型检查。
