# `@lindo/ui-react` (Desktop / Web — React 19 + TypeScript + Tailwind CSS v4)

Lindo UI native React component library sharing the single-source-of-truth design tokens (`lindo-ui/tokens/*.json`), 99 canonical components (`L0`–`L5`), shared rich-content CSS (`@lindo/ui-react/rich-content.css`), 157 vector icons, and extensible `LindoThemePack`s.

## Prerequisites & Tailwind CSS v4 `@source` Setup

Because `@lindo/ui-react` ships TypeScript/TSX source files using Tailwind utility classes, your host app's CSS entrypoint **MUST** import the generated token CSS, base styles, and declare `@source` pointing to `@lindo/ui-react/src` (otherwise Tailwind v4 will purge component utilities silently):

```css
@import "tailwindcss";
@import "@lindo/ui-react/tokens.css";
@import "@lindo/ui-react/styles.css";
@import "@lindo/ui-react/rich-content.css";

/* Required: let Tailwind CSS v4 scan @lindo/ui-react component sources */
@source "../node_modules/@lindo/ui-react/src";
```

## Quick Start

```tsx
import {
  LindoThemeProvider,
  LindoModalShell,
  LindoButton,
  LindoStatusBanner,
} from "@lindo/ui-react";

export function App() {
  return (
    <LindoThemeProvider mode="dark" preset="lindo_default" brandTheme="OFFICIAL_GOLD">
      <LindoStatusBanner kind="verify" title="安全校验中" description="请完成验证后自动继续" />
      <LindoButton variant="primary" testId="lindo.demo.submit">
        提交
      </LindoButton>
    </LindoThemeProvider>
  );
}
```

## Tree-Shakeable Icons & Exact Bundle Boundary

The package declares `"sideEffects": false`:

1. **Zero-table icon specs (`@lindo/ui-react/icons`)**: Import `LindoIconSvg` and individual icon specs (`HomeIcon`, `SearchIcon`, etc.) directly (< 2 KB minified per icon).
2. **Main-entry fixed-icon components (45 tree-shaken components)**: Internal fixed icons across library components (Waves 0–3, including `LindoProgressBar`, `LindoUploadStatusBar`, `LindoFullScreenPage`, `LindoFloorScrubberRail`, `LindoPollCard`, `LindoInlineQuoteCard`, `LindoChatBubble`, `LindoChatComposerBar`, `LindoNewItemsPill`, `LindoTypographyPanel`, `LindoTocPanel`, `LindoRevisionDiffView`, `LindoSuggestionStrip`, `LindoDataTable`, `LindoAccordion`, `LindoPostHeaderLine`, `LindoInTopicFindBar`, `LindoFloatingEdgeFab`, `LindoPinnedTopicsBar`, `LindoEarlierRepliesDivider`, `LindoPullRefreshContainer`, `LindoDateRangeBar`, `LindoTopicMapStrip`, `LindoReactionPicker`, `LindoFileAttachmentCard`, `LindoInlineConfirmBar`, `LindoActivityRow`, `LindoShortcutGuide`, plus `LindoButtonBase` / `LindoIconSvgButton`) render via `LindoIconSvg` + per-icon specs and tree-shake `LINDO_ICONS` (68.6 KB) completely even when imported from the main `@lindo/ui-react` entry.
3. **Dynamic string-name lookup (`LindoIcon` / string `icon="Name"` props)**: Importing `LindoIcon` or components that resolve arbitrary runtime string icon names (`LindoButton`, `LindoIconButton`, `LindoCategoryBadge`, `LindoTagChip`, etc.) intentionally links `LINDO_ICONS` for synchronous zero-flash SSR/client resolution.

```tsx
import { LindoIconSvg, HomeIcon, SearchIcon } from "@lindo/ui-react/icons";

export function NavIcons() {
  return (
    <>
      <LindoIconSvg spec={HomeIcon} size={18} label="首页" />
      <LindoIconSvg spec={SearchIcon} size={18} label="搜索" />
    </>
  );
}
```

## Verification

```bash
cd lindo-ui
npm run typecheck:react && npm run test:react && npm run build:playground
```
