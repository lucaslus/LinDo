# Lindo UI — Wave 2 Frozen API Contract (`v0.3` · 16 P1 Components, Registry `68 → 84`)

> **Status**: **FROZEN** for Wave 2 implementation across `@web-react`, `@compose`, `@harmony`, and `@ios`.  
> **Source Report**: `lindo-ui-missing-components-review-20261225.md` (§2.2)  
> **SSOT Rule**: Every component ID, tier, 4-platform `sourcePath`, symbol name, enum, prop name, default, a11y invariant, and zero-business-coupling boundary below is binding 1:1 across all 4 packages.

---

## 0. Wave 2 Carry-Forward Guardrails (Lessons Baked In From Wave 1 Audits #19 & #20)

1. **Zero Business Coupling**: Zero Discourse API calls, MessageBus subscriptions, AST HTML parsers, or BBCode generators inside `lindo-ui`. All 16 components are 100% pure data + callback + slot driven.
2. **Reuse Wave 1 Primitives & Tokens**:
   - `LindoPollCard` reuses `LindoProgressBar`.
   - `LindoChatComposerBar` hosts `LindoUploadStatusBar` via slot.
   - `LindoTagMultiInput` reuses `LindoTagChip`.
   - `LindoNewItemsPill` integrates cleanly inside `LindoBottomOverlayStack` / `LindoOverlayStack` and supports `bottomClearance` (**fixes `LD-224`**).
   - `LindoFloorScrubberRail` composes `LindoFloatingGlassBar` for its glass capsule (**NEVER direct blur**!).
   - `LindoTypographyPanel` reuses SSOT `LindoThemePacks.warmPaper` (Sepia) & `resolveLindoPalette` (Light/Dark) — **ZERO hardcoded hexes (`Color(lindoHex:)`) outside `Tokens/`**!
3. **Automation Test-ID Contract**:
   - Web: `testId?: string` → `data-testid={testId}`
   - Compose: `testTag: String? = null` → `Modifier.testTag(testTag)` (only when non-null/non-blank)
   - Harmony: `@Prop testId: string = ''` → `.id(this.testId)` (only when `length > 0`)
   - iOS SwiftUI: `accessibilityId: String? = nil` → `.lindoAccessibilityId(accessibilityId)` (NEVER `.accessibilityIdentifier("")`!)
4. **Platform-Specific Anti-Regression Iron Laws**:
   - **Web React**:
     - ZERO nested `<button>` and ZERO `<div>` inside `<button>`! Use sibling buttons for compound rows/tabs/pills.
     - **13 of the 16 Wave 2 components are fixed-icon** and MUST use `LindoIconSvg` + per-icon specs from `tokens/iconSpecs.ts` (**NEVER import `LindoIcon` or `LINDO_ICONS`**) so B-4 Vite tree-shake passes cleanly: `LindoFloorScrubberRail`, `LindoPollCard`, `LindoInlineQuoteCard`, `LindoChatBubble`, `LindoChatComposerBar`, `LindoNewItemsPill`, `LindoTypographyPanel`, `LindoTocPanel`, `LindoRevisionDiffView`, `LindoSuggestionStrip`, `LindoDataTable`, `LindoAccordion`, `LindoPostHeaderLine`. (Only `LindoOpenTabsBar`, `LindoEmojiPicker`, and `LindoTagMultiInput` need dynamic `LindoIcon` / `LindoTagChip`.)
     - Stabilize effect dependencies with primitives/refs so parent re-renders NEVER hijack focus.
     - Guard every global/window `keydown` listener against editable targets (`INPUT`/`TEXTAREA`/`SELECT`/`contentEditable`) and focus outside container.
     - Every small interactive control carries `lindo-touch-target` (`>= 44px` on coarse pointer).
     - Lazy-load the new Wave 2 Playground showcase section via `React.lazy` so initial Playground chunk stays well under budget (`<= 600 KB`).
   - **Android / KMP Compose**:
     - NEVER mutate `MutableState` synchronously inside `@Composable` bodies (use `remember(key)` or `LaunchedEffect`).
     - NEVER nest clickable/trailing slots inside a clickable `Row` (make them siblings!).
     - EVERY clickable target MUST use `.sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)` (44×44.dp on BOTH axes!).
     - `@Immutable` on every public `data class`; 0 JVM-only APIs and 0 `!!` in `commonMain`; keep every composable well under `62,500 B` / `200` locals by decomposing private sub-composables.
   - **HarmonyOS NEXT ArkUI**:
     - Strict ArkTS: 0 `any`, 0 `unknown`, 0 `@Prop x?: T`, 0 circular imports, 0 per-instance `setInterval` (use `LindoSharedMotionTicker`), 0 mutable state in `ForEach` keys.
     - Gate controlled mode strictly on explicit `@Prop isControlled*: boolean = false` (NEVER infer controlled mode from `onChange !== undefined`!).
     - Track `lastStepOffset` or absolute track ratio on drag gestures (NEVER raw cumulative `offsetY` swaps!).
     - EVERY clickable control MUST have `minWidth >= 44vp` AND `minHeight >= 44vp` (ZERO negative-x `.responseRegion`!).
     - Explicit `blurStyle: BlurStyle.NONE` on every `.bindSheet(...)`; ZERO direct `BlurStyle.*` / `.backdropBlur(` outside `LindoNavigation.ets`.
     - Export all 16 new symbols and public data models in `packages/harmony-arkui/Index.ets`.
   - **iOS / macOS SwiftUI**:
     - 0 `AnyView`, 0 empty `.accessibilityIdentifier("")`, 0 `Color(lindoHex:)` / `.white` outside `Tokens/`, 0 `.onTapGesture` on interactive buttons, 0 `!` force-unwraps, 0 glass materials outside `LindoNavigation.swift`.
     - `Sendable & Equatable` on all public models; DocC `///` comments on all public symbols; `minWidth: 44, minHeight: 44` on EVERY interactive control; merge badge counts into VoiceOver labels; use `.highPriorityGesture(TapGesture(count: 2)...)` over `DragGesture`.

---

## 1. The 16 P1 Components — Complete 4-Platform Contract

### P1-1. `LD-FLOOR-SCRUBBER` — `LindoFloorScrubberRail` (`L5-Patterns`)
- **Source Paths**:
  - Web: `packages/web-react/src/patterns/LindoFloorScrubberRail.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/patterns/LindoFloorScrubberRail.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/patterns/LindoFloorScrubberRail.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Patterns/LindoFloorScrubberRail.swift`
- **Enum (`LindoFloorScrubberVariant`)**: `"rail" | "pill" | "both"` (`RAIL, PILL, BOTH` / `.rail, .pill, .both`). Default `"both"`.
- **Props**:
  - `currentFloor: number` (`Int`, clamped `1..max(1, totalFloors)`)
  - `totalFloors: number` (`Int`, clamped `>= 1`)
  - `onJumpToFloor: (floor: number) => void`
  - `onScrubPreview?: (floor: number) => void`
  - `variant?: LindoFloorScrubberVariant` (default `"both"`)
  - `currentDateLabel?: string` (shown inside floating scrub bubble)
  - `startDateLabel?: string` (optional top timeline label)
  - `endDateLabel?: string` (optional bottom timeline label)
  - `floorUnitLabel?: string` (default `"楼"`)
  - `onPillClick?: () => void` (tapping the `X / Y 楼` jump capsule)
  - `showJumpEnds?: boolean` (default `true` — quick jump to `1` / `totalFloors`)
  - `lightweightFlat?: boolean` (default `false` — composes `LindoFloatingGlassBar` when false & not lightweight; flat hairline `elevatedSurface` when true)
  - `testId` / `testTag` / `accessibilityId`
- **Behavior & A11y**: Compute dragged floor from track height ratio (`clamp(y / trackHeight, 0, 1)`); display `#previewFloor / totalFloors` bubble (`whitespace-nowrap w-max`, `tabular-nums`) while scrubbing and commit `onJumpToFloor` on release. Web uses `role="slider"`, `aria-valuemin={1}`, `aria-valuemax={totalFloors}`, `aria-valuenow={currentFloor}`, ArrowUp/ArrowDown/Home/End keyboard navigation, and `LindoIconSvg` only.

### P1-2. `LD-OPEN-TABS` — `LindoOpenTabsBar` (`L3-Layout`)
- **Source Paths**:
  - Web: `packages/web-react/src/layout/LindoOpenTabsBar.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/layout/LindoOpenTabsBar.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/layout/LindoOpenTabsBar.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Layout/LindoOpenTabsBar.swift`
- **Data Model (`LindoOpenTabItem`)**:
  - `id: string`
  - `title: string`
  - `subtitle?: string`
  - `icon?: LindoIconName` (`ImageVector?` or icon name on Compose, `string` on Harmony/iOS)
  - `unread?: boolean`
  - `pinned?: boolean`
  - `closable?: boolean` (default `!pinned`)
- **Props**:
  - `items: readonly LindoOpenTabItem[]`
  - `activeId: string`
  - `onSelect: (id: string) => void`
  - `onClose?: (id: string) => void`
  - `onCloseAll?: () => void`
  - `closeAllLabel?: string` (default `"全部关闭"`)
  - `enableShortcutClose?: boolean` (default `true` — `Cmd/Ctrl+W` closes active closable tab on Web/macOS ONLY when focus is not in editable input/dialog!)
  - `draggableRegion?: boolean` (default `false` — attaches `data-tauri-drag-region` on trailing spacer in Web)
  - `trailing?: slot` (`trailing` / `hasTrailing` + `@BuilderParam trailingSlot`)
  - `ariaLabel?: string` (default `"已打开标签页"`)
  - `testId` / `testTag` / `accessibilityId`
- **Behavior & A11y**: Horizontal scroll with overflow prev/next scroll controls + wheel horizontal scroll on Web; strict sibling select & close buttons (ZERO nested `<button>`); `>= 44×44` mobile hit targets; active tab accent indicator + `aria-selected`.

### P1-3. `LD-POLL-CARD` — `LindoPollCard` (`L5-Patterns`)
- **Source Paths**:
  - Web: `packages/web-react/src/patterns/LindoPollCard.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/patterns/LindoPollCard.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/patterns/LindoPollCard.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Patterns/LindoPollCard.swift`
- **Data Model (`LindoPollOption`)**:
  - `id: string`
  - `label: string`
  - `votes?: number` (default `0`)
  - `percent?: number` (`0..100` optional override; auto-derived from `votes / totalVotes` when omitted)
- **Props**:
  - `title?: string` (default `"投票"`)
  - `options: readonly LindoPollOption[]`
  - `multiple?: boolean` (default `false`)
  - `minSelections?: number` (default `1`)
  - `maxSelections?: number` (default `multiple ? options.length : 1`)
  - `selectedIds: readonly string[]` (`Set<String>` on Compose/iOS)
  - `onToggleOption: (optionId: string) => void`
  - `totalVotes?: number` (default `0`)
  - `hasVoted?: boolean` (default `false`)
  - `showResults?: boolean` (default `false` — shows results when `showResults || hasVoted || closed`)
  - `closed?: boolean` (default `false`)
  - `submitting?: boolean` (default `false`)
  - `errorText?: string`
  - `onSubmitVote?: () => void`
  - `onRevokeVote?: () => void`
  - `onToggleResults?: () => void`
  - `testId` / `testTag` / `accessibilityId`
- **Behavior & A11y**: Reuses `LindoProgressBar` for result percentage tracks; enforces `minSelections..maxSelections` before enabling Submit; displays `已投票` / `已结束` status badge & `tabular-nums` vote counts; `LindoIconSvg` only on Web.

### P1-4. `LD-EMOJI-PICKER` — `LindoEmojiPicker` (`L2-Forms`)
- **Source Paths**:
  - Web: `packages/web-react/src/forms/LindoEmojiPicker.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/forms/LindoEmojiPicker.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/forms/LindoEmojiPicker.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Forms/LindoEmojiPicker.swift`
- **Data Models**:
  - `LindoEmojiItem`: `{ id: string; code: string; label?: string; unicode?: string; imageUrl?: string; keywords?: readonly string[] }`
  - `LindoEmojiGroup`: `{ id: string; label: string; icon?: LindoIconName; items: readonly LindoEmojiItem[] }`
- **Props**:
  - `groups: readonly LindoEmojiGroup[]`
  - `onSelect: (item: LindoEmojiItem) => void`
  - `recentItems?: readonly LindoEmojiItem[]`
  - `searchPlaceholder?: string` (default `"搜索表情…"`)
  - `showSearch?: boolean` (default `true`)
  - `searchDebounceMs?: number` (default `120`)
  - `columns?: number` (default `7` mobile / `8` desktop)
  - `renderEmoji?: (item: LindoEmojiItem) => slot` (Compose `emojiContent`, Harmony `hasEmojiContent` + `@BuilderParam emojiContent`, iOS `emojiContent` ViewBuilder)
  - `emptyLabel?: string` (default `"未找到匹配的表情"`)
  - `testId` / `testTag` / `accessibilityId`
- **Behavior & A11y**: IME-safe debounced search across `code`, `label`, `keywords` (tracks `compositionstart`/`compositionend` on Web); group icon tabs; adaptive grid with `>= 44×44` mobile hit targets (`lindo-touch-target` on Web); `LindoEmptyState(compact=true)` when zero matches.

### P1-5. `LD-INLINE-QUOTE` — `LindoInlineQuoteCard` (`L5-Patterns`)
- **Source Paths**:
  - Web: `packages/web-react/src/patterns/LindoInlineQuoteCard.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/patterns/LindoInlineQuoteCard.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/patterns/LindoInlineQuoteCard.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Patterns/LindoInlineQuoteCard.swift`
- **Props**:
  - `authorName: string`
  - `authorUsername?: string`
  - `authorAvatar?: string` (`avatarContent` / `avatarSlot` on native)
  - `isOp?: boolean` (default `false` — compact `"楼主"` accent badge)
  - `floorNumber?: number` (`#N` `tabular-nums`)
  - `excerpt: string`
  - `fullContent?: string`
  - `expandedContent?: slot` (optional rich expanded body slot)
  - `expandable?: boolean` (default `Boolean(fullContent || expandedContent)`)
  - `expanded?: boolean` (controlled; Harmony `@Prop isControlledExpanded: boolean = false`, `@Prop expanded: boolean = false`)
  - `defaultExpanded?: boolean` (default `false`)
  - `onExpandedChange?: (next: boolean) => void`
  - `onJumpToSource?: () => void`
  - `jumpLabel?: string` (default `"跳转原楼"`)
  - `testId` / `testTag` / `accessibilityId`
- **Behavior & A11y**: Left `2.5px` rail + `subtleSurface` + `radius.sm` (lightweight `0`). Expand toggle button and jump-to-source button are strict siblings (`>= 44×44` mobile targets, ZERO nested buttons). Web uses `LindoIconSvg` only.

### P1-6. `LD-CHAT-BUBBLE` — `LindoChatBubble` (`L5-Patterns`)
- **Source Paths**:
  - Web: `packages/web-react/src/patterns/LindoChatBubble.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/patterns/LindoChatBubble.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/patterns/LindoChatBubble.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Patterns/LindoChatBubble.swift`
- **Shared Data Model (`LindoChatReplyPreview`)**:
  - `authorName: string`
  - `excerpt: string`
  - `onJump?: () => void` (optional click callback to jump to quoted message)
- **Status Enum (`LindoChatMessageStatus`)**: `"sending" | "sent" | "failed"` (`SENDING, SENT, FAILED` / `.sending, .sent, .failed`).
- **Props**:
  - `isOwn?: boolean` (default `false`)
  - `senderName?: string`
  - `senderAvatar?: string` (`avatarContent` / `avatarSlot`)
  - `timestamp?: string`
  - `groupedWithPrevious?: boolean` (default `false` — suppresses repeated avatar & sender header while preserving alignment)
  - `dateSeparator?: string` (optional centered hairline date divider above bubble)
  - `replyPreview?: LindoChatReplyPreview`
  - `status?: LindoChatMessageStatus` (default `"sent"`)
  - `onRetry?: () => void` (shown with `danger` indicator when `status === "failed"`)
  - `onReply?: () => void` (Desktop hover/focus reply button + mobile left-swipe reply gesture at `>= 48` horizontal drag threshold without hijacking vertical scroll)
  - `actions?: slot` (optional hover/trailing actions slot)
  - `children` / `content`
  - `testId` / `testTag` / `accessibilityId`
- **Behavior & A11y**: Subtle tail corner (`radius.xs` on sender's leading top corner, `radius.md` elsewhere; all `0` in lightweight mode). All action buttons are strict siblings (`>= 44×44` mobile). Web uses `LindoIconSvg` only.

### P1-7. `LD-CHAT-COMPOSER` — `LindoChatComposerBar` (`L2-Forms`)
- **Source Paths**:
  - Web: `packages/web-react/src/forms/LindoChatComposerBar.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/forms/LindoChatComposerBar.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/forms/LindoChatComposerBar.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Forms/LindoChatComposerBar.swift`
- **Props**:
  - `value: string`
  - `onChange: (next: string) => void`
  - `onSend: () => void`
  - `placeholder?: string` (default `"输入消息…"`)
  - `sending?: boolean` (default `false` — shows linear `LindoSpinner(14)` inside round send button)
  - `disabled?: boolean` (`enabled` on Compose/iOS, `isEnabled` on Harmony)
  - `canSend?: boolean` (defaults to `value.trim().length > 0 && !sending && !disabled`)
  - `submitOnEnter?: boolean` (default `true` on Web/Desktop; IME-safe Enter sends, Shift+Enter inserts newline)
  - `replyPreview?: LindoChatReplyPreview`
  - `onCancelReply?: () => void`
  - `uploadStatusSlot?: slot` (hosts `LindoUploadStatusBar`)
  - `toolsSlot?: slot` (optional expanded tools drawer/panel below/above bar)
  - `onToggleTools?: () => void`
  - `toolsOpen?: boolean` (default `false`)
  - `leadingSlot?: slot`
  - `maxLines?: number` (default `5`)
  - `sendLabel?: string` (default `"发送"`)
  - `testId` / `testTag` / `accessibilityId`
- **Behavior & A11y**: Adaptive height (`minHeight`, zero fixed `h-[34px]`), IME-safe Enter submit, round `publishBg`/`publishFg` send button (`>= 44×44` mobile), `LindoIconSvg` only on Web.

### P1-8. `LD-NEW-ITEMS-PILL` — `LindoNewItemsPill` (`L4-Overlays`) — Direct Fix for `LD-224`
- **Source Paths**:
  - Web: `packages/web-react/src/overlays/LindoNewItemsPill.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/overlays/LindoNewItemsPill.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/overlays/LindoNewItemsPill.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Overlays/LindoNewItemsPill.swift`
- **Enums**:
  - `LindoNewItemsDirection`: `"up" | "down"` (`UP, DOWN` / `.up, .down`). Default `"up"`.
  - `LindoNewItemsTone`: `"accent" | "neutral"` (`ACCENT, NEUTRAL` / `.accent, .neutral`). Default `"accent"`.
- **Props**:
  - `visible?: boolean` (default `true`)
  - `label: string`
  - `count?: number` (optional `> 0` badge capped at `99+`, `tabular-nums`)
  - `direction?: LindoNewItemsDirection` (default `"up"`; Harmony ArkUI uses `arrowDirection` because `CommonAttribute.direction` is reserved)
  - `tone?: LindoNewItemsTone` (default `"accent"`)
  - `bottomClearance?: number` (default `0` — explicit bottom clearance margin in px/dp/vp/pt for safe separation above composers/toolbars per `LD-224`, and fits seamlessly inside `LindoBottomOverlayStack` / `LindoOverlayStack`!)
  - `onClick` (`onAction` on Harmony): `() => void`
  - `onDismiss?: () => void` (sibling close button when provided — NEVER nested inside main button!)
  - `testId` / `testTag` / `accessibilityId`
- **Behavior & A11y**: Mandatory `whitespace-nowrap w-max` (Web) / single-line native; solid `elevatedSurface` + `hairline` + popover shadow (NO glass blur — Redline #6!); `>= 44` mobile hit targets; `LindoIconSvg` only on Web.

### P1-9. `LD-TAG-MULTI-INPUT` — `LindoTagMultiInput` (`L2-Forms`)
- **Source Paths**:
  - Web: `packages/web-react/src/forms/LindoTagMultiInput.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/forms/LindoTagMultiInput.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/forms/LindoTagMultiInput.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Forms/LindoTagMultiInput.swift`
- **Props**:
  - `tags: readonly string[]`
  - `onChange: (nextTags: string[]) => void`
  - `suggestions?: readonly string[]` (filtered to exclude already-selected tags)
  - `maxTags?: number` (default `5`)
  - `label?: string`
  - `placeholder?: string` (default `"输入标签后回车添加…"`)
  - `helperText?: string`
  - `errorText?: string`
  - `allowCustom?: boolean` (default `true`)
  - `disabled?: boolean` (`enabled` on Compose/iOS, `isEnabled` on Harmony)
  - `testId` / `testTag` / `accessibilityId`
- **Behavior & A11y**: IME-safe Enter / Comma (`,` / `，`) / Tab adds trimmed tag (strips `#`, case-insensitive dedupe, respects `maxTags`); Backspace on empty draft removes last tag; renders selected tags via `LindoTagChip(onRemove=...)` and suggestions via `LindoTagChip(onClick=...)`.

### P1-10. `LD-TYPOGRAPHY-PANEL` — `LindoTypographyPanel` (`L5-Patterns`)
- **Source Paths**:
  - Web: `packages/web-react/src/patterns/LindoTypographyPanel.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/patterns/LindoTypographyPanel.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/patterns/LindoTypographyPanel.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Patterns/LindoTypographyPanel.swift`
- **Enums**:
  - `LindoReaderFontFamily`: `"system" | "serif" | "mono"`
  - `LindoReaderWidth`: `"narrow" | "standard" | "wide"`
  - `LindoReaderPaperTheme`: `"theme" | "light" | "sepia" | "dark"`
- **Props**:
  - `fontFamily: LindoReaderFontFamily`, `onFontFamilyChange: (next: LindoReaderFontFamily) => void`
  - `fontStep: number` (0-based index into `fontSteps`, default `2`)
  - `fontSteps?: readonly LindoDiscreteStep[]` (defaults to the 5 canonical SSOT font scale presets)
  - `onFontStepChange: (nextStep: number) => void`
  - `readingWidth: LindoReaderWidth`, `onReadingWidthChange: (next: LindoReaderWidth) => void`
  - `paperTheme: LindoReaderPaperTheme`, `onPaperThemeChange: (next: LindoReaderPaperTheme) => void`
  - `showWidthControl?: boolean` (default `true`)
  - `onReset?: () => void`
  - `resetLabel?: string` (default `"恢复默认"`)
  - `testId` / `testTag` / `accessibilityId`
- **Behavior & A11y**: Font family uses `LindoSegmentedControl`; font step provides `A-` / current label (`tabular-nums`) / `A+` (`>= 44×44` mobile targets); paper theme renders 4 selectable swatch buttons (`跟随主题` / `浅色` / `护眼` / `深色`) deriving colors purely from SSOT `resolveLindoPalette` + `LindoThemePacks.warmPaper` (ZERO hardcoded hexes!). Web uses `LindoIconSvg` only.

### P1-11. `LD-TOC-PANEL` — `LindoTocPanel` (`L5-Patterns`)
- **Source Paths**:
  - Web: `packages/web-react/src/patterns/LindoTocPanel.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/patterns/LindoTocPanel.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/patterns/LindoTocPanel.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Patterns/LindoTocPanel.swift`
- **Data Model (`LindoTocHeading`)**:
  - `id: string`
  - `text: string`
  - `level: 1 | 2 | 3 | 4` (`Int`, clamped `1..4`)
  - `floorNumber?: number`
- **Props**:
  - `headings: readonly LindoTocHeading[]`
  - `activeId?: string`
  - `onSelect: (heading: LindoTocHeading) => void`
  - `title?: string` (default `"目录大纲"`)
  - `emptyTitle?: string` (default `"当前帖子暂无标题目录"`)
  - `onClose?: () => void`
  - `testId` / `testTag` / `accessibilityId`
- **Behavior & A11y**: Indents H1–H4 by `(level - 1) * 12`; active heading has `2.5px accent` left bar + `selectedRowBg` + `aria-current="location"`; empty state reuses `LindoEmptyState(compact=true)`; `>= 44` tall rows on mobile; `LindoIconSvg` only on Web.

### P1-12. `LD-REVISION-DIFF` — `LindoRevisionDiffView` (`L5-Patterns`)
- **Source Paths**:
  - Web: `packages/web-react/src/patterns/LindoRevisionDiffView.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/patterns/LindoRevisionDiffView.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/patterns/LindoRevisionDiffView.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Patterns/LindoRevisionDiffView.swift`
- **Data Model (`LindoDiffSegment`)**:
  - `kind: "unchanged" | "added" | "removed"` (`LindoDiffSegmentKind`)
  - `text: string`
- **Props**:
  - `currentVersion: number` (1-based)
  - `totalVersions: number` (`>= 1`)
  - `onVersionChange: (nextVersion: number) => void`
  - `authorName?: string`
  - `authorAvatar?: string` (`avatarContent` / `avatarSlot`)
  - `timestamp?: string`
  - `editReason?: string`
  - `titleDiff?: readonly LindoDiffSegment[]`
  - `bodyDiff: readonly LindoDiffSegment[]`
  - `loading?: boolean` (default `false`)
  - `errorText?: string`
  - `onRetry?: () => void`
  - `testId` / `testTag` / `accessibilityId`
- **Behavior & A11y**: Version pager `第 X / Y 版` (`tabular-nums`) with `>= 44×44` Prev/Next buttons disabled at `1` and `totalVersions`; structured `added` (`successBg` + `success`) and `removed` (`dangerBg` + `danger` + strikethrough) segments (NEVER raw unsafe HTML injection); `LindoIconSvg` only on Web.

### P1-13. `LD-SUGGESTION-STRIP` — `LindoSuggestionStrip` (`L2-Forms`)
- **Source Paths**:
  - Web: `packages/web-react/src/forms/LindoSuggestionStrip.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/forms/LindoSuggestionStrip.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/forms/LindoSuggestionStrip.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Forms/LindoSuggestionStrip.swift`
- **Enums & Data Model**:
  - `LindoSuggestionKind`: `"mention" | "emoji" | "command" | "custom"`
  - `LindoSuggestionPresentation`: `"popover" | "strip"` (default `"popover"` on Web, `"strip"` on mobile)
  - `LindoSuggestionItem`: `{ id: string; label: string; secondary?: string; avatarSrc?: string; badgeText?: string; kind?: LindoSuggestionKind }`
- **Props**:
  - `open?: boolean` (default `items.length > 0`)
  - `items: readonly LindoSuggestionItem[]`
  - `activeIndex?: number` (default `0`)
  - `onSelect: (item: LindoSuggestionItem) => void`
  - `onActiveIndexChange?: (index: number) => void`
  - `onDismiss?: () => void`
  - `presentation?: LindoSuggestionPresentation`
  - `anchorPoint?: { readonly x: number; readonly y: number } | null` (optional cursor-mirror anchor for Web `"popover"` with automatic flip-up when near viewport bottom)
  - `loading?: boolean` (default `false`)
  - `ariaLabel?: string` (default `"输入建议"`)
  - `testId` / `testTag` / `accessibilityId`
- **Behavior & A11y**: Web `"popover"` renders `role="listbox"` / `role="option"` / `aria-selected`, portals to `document.body` when `anchorPoint` is provided, and calls `e.preventDefault()` on `onMouseDown` so picking an item preserves editor focus. Mobile `"strip"` renders horizontal scrollable chips (`>= 44` targets) above the keyboard. Web uses `LindoIconSvg` only.

### P1-14. `LD-DATA-TABLE` — `LindoDataTable` (`L3-Layout`)
- **Source Paths**:
  - Web: `packages/web-react/src/layout/LindoDataTable.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/layout/LindoDataTable.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/layout/LindoDataTable.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Layout/LindoDataTable.swift`
- **Data Models**:
  - `LindoTableAlign`: `"start" | "center" | "end"`
  - `LindoTableColumn`: `{ key: string; header: string; align?: LindoTableAlign; minWidth?: number }` (default `minWidth: 88`)
  - `LindoTableRow`: `{ id: string; cells: readonly string[] }`
- **Props**:
  - `columns: readonly LindoTableColumn[]`
  - `rows: readonly LindoTableRow[]`
  - `caption?: string`
  - `dense?: boolean` (default `false`)
  - `striped?: boolean` (default `false`)
  - `emptyLabel?: string` (default `"暂无数据"`)
  - `testId` / `testTag` / `accessibilityId`
- **Behavior & A11y**: Horizontal scroll container with `radius.sm` (lightweight `0`), `0.5` hairline outer & inner grid borders, `subtleSurface` header row, guaranteed column `minWidth` preventing cell collapse on narrow screens, `tabular-nums` on `"end"`-aligned columns, semantic `<table>` on Web (zero `LINDO_ICONS`).

### P1-15. `LD-ACCORDION` — `LindoAccordion` (`L3-Layout`) — Supports `LD-193`
- **Source Paths**:
  - Web: `packages/web-react/src/layout/LindoAccordion.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/layout/LindoAccordion.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/layout/LindoAccordion.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Layout/LindoAccordion.swift`
- **Data Model (`LindoAccordionItem`)**:
  - `key: string`
  - `title: string`
  - `subtitle?: string`
  - `summaryText?: string` (plain-text body fallback for FAQ panels)
  - `badgeText?: string`
  - `disabled?: boolean` (`isDisabled` on Harmony)
- **Props**:
  - `items: readonly LindoAccordionItem[]`
  - `expandedKeys?: readonly string[]` (controlled; Compose/iOS `Set<String>? = null`; Harmony `@Prop isControlled: boolean = false` + `@Prop expandedKeys: string[] = []`)
  - `defaultExpandedKeys?: readonly string[]` (default `[]`)
  - `onExpandedKeysChange?: (nextKeys: string[]) => void` (`Set<String>` on Compose/iOS)
  - `allowMultiple?: boolean` (default `true`)
  - `showDividers?: boolean` (default `true`)
  - `itemContent?: (item: LindoAccordionItem) => slot` (custom expanded body slot for `LD-193` nested setting rows; Harmony `hasItemContent` + `@BuilderParam itemContent`)
  - `testId` / `testTag` / `accessibilityId`
- **Behavior & A11y**: Flat hairline-separated list (NEVER stacked bordered cards!), `>= 48` row height, omits subtitle cleanly with vertical centering (Redline #8), respects `reduceMotion`, `aria-expanded` + `aria-controls` on Web, `stateDescription` on Compose, `LindoIconSvg` only on Web.

### P1-16. `LD-POST-HEADER` — `LindoPostHeaderLine` (`L5-Patterns`)
- **Source Paths**:
  - Web: `packages/web-react/src/patterns/LindoPostHeaderLine.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/patterns/LindoPostHeaderLine.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/patterns/LindoPostHeaderLine.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Patterns/LindoPostHeaderLine.swift`
- **Props**:
  - `authorName: string`
  - `authorUsername?: string`
  - `isOp?: boolean` (default `false` — compact `"楼主"` accent badge)
  - `titleTag?: string`
  - `merchantGroupTitle?: boolean` (default `false`)
  - `floorNumber?: number` (`#N` `tabular-nums`)
  - `timestamp?: string`
  - `edited?: boolean` (default `false`)
  - `onAuthorClick?: () => void`
  - `onInspectRevisions?: () => void`
  - `trailing?: slot` (`hasTrailing` + `@BuilderParam trailingSlot` on Harmony)
  - `testId` / `testTag` / `accessibilityId`
- **Adaptive 1-Line / 2-Line Layout Invariant**:
  - Primary baseline row displays `authorName` (+ optional `isOp`) alongside trailing `#floorNumber · timestamp` (+ optional `edited` button).
  - When remaining width for metadata drops below `~108px/dp/vp/pt` (approx. 7 CJK chars) or when secondary identity (`@username`, `titleTag`) would squeeze `#floorNumber · timestamp`, secondary metadata wraps cleanly onto a 2nd line (`flex-wrap` / `FlowRow` / `Flex({ wrap: FlexWrap.Wrap })` / `LindoFlowLayout`) so neither author name nor timestamp collapses!
  - All interactive parts (`onAuthorClick`, `onInspectRevisions`, `trailing`) are strict siblings with `>= 44×44` mobile hit targets (`lindo-touch-target` on Web). Web uses `LindoIconSvg` only.

---

## 2. Registry & Guard Sequencing

1. `specs/component-registry.json` remains at **68** until all 4 authors finish Wave 2 so mid-flight `test:harmony` / `verify:ssot` runs stay green.
2. `@harmony`: in `packages/harmony-arkui/tests/harmony-arkui.test.mjs`, assert `registry.components.length >= 68` AND explicitly assert all 16 new Wave 2 symbols are exported in `Index.ets`.
3. Once `@web-react`, `@compose`, `@harmony`, and `@ios` finish Wave 2, `@ssot-spec` appends the 16 entries (`68 → 84`), runs `node tooling/enrich-registry.mjs`, extends `CROSS_PLATFORM_PROP_CONTRACTS` & B-4 tree-shake tests in `tooling/tests/ssot.test.mjs`, updates `specs/0*.md` + `specs/manifest.json` (`0.3.0`) + `README.md`, verifies all SSOT gates pass with 0 violations, and hands off to `@verifier-web-ssot`.
