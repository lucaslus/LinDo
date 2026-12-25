# Web / Desktop 使用指南（`@lindo/ui-react`）

- **目标端**：macOS / Windows / Linux（Tauri 2 + React 19 + TypeScript + Tailwind CSS v4）
- **包路径**：[`packages/web-react`](../../packages/web-react)（全量 **99 件规范组件** + **157 枚树摇矢量图标** + `lindo-rich-content.css` 富文本样式契约）
- **依赖策略**：零重第三方 UI 库依赖，仅依赖 `react` / `react-dom` + Tailwind CSS v4 + 自动生成的 `tokens.css` / `tokens.ts`。

---

## 1. 必配前置条件：Tailwind CSS v4 `@source` 扫描

> **重要**：`@lindo/ui-react` 源码与产物使用 Tailwind v4 原子类，**必须在宿主应用的 CSS 入口显式声明 `@source`**，否则 Tailwind v4 不会扫描组件库中的类名，所有样式会静默失效。

```css
/* 宿主应用主样式文件（例如 src/index.css） */
@import "tailwindcss";
@import "@lindo/ui-react/styles.css";
/* 若需渲染帖子富文本（Callout / 表格 / Diff / 任务列表 / 投票预览），可选引入： */
/* @import "@lindo/ui-react/rich-content.css"; */

/* 按实际接入方式二选一： */
/* 1) Monorepo / Workspace 源码直连 */
@source "../../lindo-ui/packages/web-react/src";
/* 2) npm / pnpm 安装产物 */
/* @source "../node_modules/@lindo/ui-react/dist"; */
```

---

## 2. 引入主题容器、Token 与拓展主题包

```tsx
import {
  LindoThemeProvider,
  LindoButton,
  LindoModalShell,
  registerLindoThemePack,
} from "@lindo/ui-react";

// 可选：运行时注册自定义/节日主题包
registerLindoThemePack({
  id: "spring_lantern",
  label: "新春灯影",
  kind: "seasonal",
  brand: {
    dark: { accent: "#F59E0B", chipBg: "#3F2E05", chipFg: "#FCD34D" },
  },
  extensions: { surfaceTag: "SPRING" },
});

export function AppRoot({ children }: { children: React.ReactNode }) {
  return (
    <LindoThemeProvider
      mode="dark"
      preset="lindo_default"
      density="standard"
      brandTheme="OFFICIAL_GOLD"
      themePack="winter_hearth"
      transition="crossfade"
      fontScale={1.0}
      syncDocumentRoot
    >
      {children}
    </LindoThemeProvider>
  );
}
```

### 四维主题 + 丝滑切换
- 根容器自动在 `document.documentElement` 与 `.lindo-root` 上同步 `data-lindo-mode` / `data-lindo-preset` / `data-lindo-density` / `data-lindo-accent` / `data-lindo-theme-pack`，所有 `createPortal(..., document.body)` 浮层无缝继承主题变量。
- 调用 `useLindoTheme().transitionTheme(() => setMode(...), { mode: "ripple" | "crossfade" | "instant" })` 即可触发基于 View Transitions API 的 0 常驻开销丝滑切换（`reduceMotion=true` 时自动瞬切）。

---

## 3. 按需图标与自定义图标拓展

- **按需/轻量渲染**：通过 `LindoIcon` 使用内置 157 个矢量图标，或从 `@lindo/ui-react/icons` 单独按名引入单个图标规范，避免全量打包无用路径。
- **自定义图标**：通过 `registerLindoIcons({ MyIcon: { viewBox: "0 0 24 24", category: "custom", paths: [...] } })` 或 `LindoThemeProvider` 的 `icons` prop 局部注入。

---

## 4. 桌面端工程守则与无障碍契约

1. **Portal 与 Z-Index 豁免规则**：所有 `position: fixed` 浮层（`LindoModalShell`、`LindoBottomSheet`、`LindoPopoverMenu`、`LindoToastHost`、`LindoSelectionQuoteBar`、`LindoImageLightbox`、`LindoActionSheet`、`LindoSuggestionStrip`）均通过 `createPortal(..., document.body)` 挂载；桌面端无边框窗口按钮与 `LindoToastHost` 标记 `data-lindo-inert-exempt="true"` 且严格分层（`modal: 1200 < windowControls: 1300 < lightbox: 1400 < toast: 1500`）；静止状态分栏容器绝不保留 `transform` 或 `contain: layout | paint`。
2. **焦点陷阱、WebKitGTK 守卫与嵌套 Escape 隔离**：`LindoModalShell`、`LindoBottomSheet`、`LindoImageLightbox` 内置顶层浮层栈，按 `Escape` 只关闭最顶层弹层，自动锁定页面滚动并在关闭后恢复触发焦点；`supportsLindoViewTransition()` 在 Linux WebKitGTK 下自动回退瞬时切换（规避 WebKit #324730）。
3. **IME 组字拦截与树摇纯度**：所有输入框（`LindoInput` / `LindoSearchInput` / `LindoTextArea` / `LindoCommandSearch` / `LindoBoostComposer` / `LindoChatComposerBar` / `LindoTagMultiInput` / `LindoInTopicFindBar`）均通过 `isImeComposing(e)` 拦截中文输入法选词回车；固定图标组件严格使用 `LindoIconSvg` + 单图标 Spec（零 `LINDO_ICONS` 全表导入）。
4. **错误边界与测试定位**：使用 `LindoErrorBoundary` 包裹复杂业务区域；核心交互组件支持 `data-testid` / `testId` 透传以便 Playwright 与 Agent 自动化自证。

---

## 5. 本地验证命令

```bash
cd lindo-ui
npm run verify:ssot
npm run typecheck:react
npm run test:react
npm run build:playground
```
