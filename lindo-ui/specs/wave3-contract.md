# Lindo UI — Wave 3 Frozen API Contract (`v0.4` · 15 P2 Components, Registry `84 → 99`)

> **Status**: **FROZEN** for Wave 3 (Final Wave) implementation across `@web-react`, `@compose`, `@harmony`, and `@ios`.  
> **Source Report**: `lindo-ui-missing-components-review-20261225.md` (§2.3)  
> **SSOT Rule**: Every component ID, tier, 4-platform `sourcePath`, symbol name, enum, prop name, default, a11y invariant, and zero-business-coupling boundary below is binding 1:1 across all 4 packages.

---

## 0. Wave 3 Carry-Forward Guardrails (Lessons Baked In From Wave 1 + Wave 2 Audits #19, #20, #34, #36)

1. **Zero Business Coupling**: Zero Discourse API calls, MessageBus streams, Tauri IPC, or browser-specific URL routing inside `lindo-ui`. All 15 components are pure data + callback + slot driven.
2. **Canonical Composition & Token Purity**:
   - `LindoFloatingEdgeFab` composes `LindoFloatingGlassBar` when `!lightweightFlat && !palette.isLightweight` (**NEVER direct blur**!).
   - `LindoActionSheet` is built on **`LindoBottomSheet`** (inherits `BlurStyle.NONE`, LIFO Escape stack, `scrimSheet`, zero raw Material `ModalBottomSheet`!).
   - `LindoDateRangeBar` reuses `LindoDatePicker` / `LindoChip` / `LindoButton` with **429-safe explicit Apply** (editing draft dates / stepping `±1d` NEVER fires `onApply` until Apply is clicked!).
   - `LindoTopicMapStrip` reuses `LindoMetricStrip` + `LindoAvatar`.
   - `LindoActivityRow` reuses flat hairline `LindoListRow`.
   - `LindoShortcutGuide` reuses `LindoKbd` + `LindoDivider`.
   - `LindoPullRefreshContainer` provides a `newItemsPillSlot` directly compatible with `LindoNewItemsPill`.
3. **Automation Test-ID Contract**:
   - Web: `testId?: string` → `data-testid={testId}`
   - Compose: `testTag: String? = null` → `Modifier.testTag(testTag)` (non-null/non-blank only)
   - Harmony: `@Prop testId: string = ''` → `.id(this.testId)` (non-empty only)
   - iOS SwiftUI: `accessibilityId: String? = nil` → `.lindoAccessibilityId(accessibilityId)` (NEVER `.accessibilityIdentifier("")`!)
4. **Platform-Specific Anti-Regression Iron Laws**:
   - **Web React**:
     - ZERO `<button>`-in-`<button>` and ZERO `<div>`-in-`<button>` (strict siblings everywhere!).
     - **12 of the 15 Wave 3 components are fixed-icon** and MUST use `LindoIconSvg` + per-icon specs from `tokens/iconSpecs.ts` (**NEVER import `LindoIcon` or `LINDO_ICONS`**) so B-4 Vite tree-shake passes cleanly: `LindoInTopicFindBar`, `LindoFloatingEdgeFab`, `LindoPinnedTopicsBar`, `LindoEarlierRepliesDivider`, `LindoPullRefreshContainer`, `LindoDateRangeBar`, `LindoTopicMapStrip`, `LindoReactionPicker`, `LindoFileAttachmentCard`, `LindoInlineConfirmBar`, `LindoActivityRow`, `LindoShortcutGuide`. (Only `LindoSideRail`, `LindoActionSheet`, and `LindoQuickEntryTile` accept dynamic `LindoIconName`.)
     - Synchronously track drag state in refs + non-firing `onTouchCancel`; cancel all timers (`140ms` anti-flash delay) on state change & unmount; `lindo-touch-target` on every small interactive control; guard global shortcuts against editable/outside focus; lazy-load `Wave3PatternsSection` in `playground/` via `React.lazy`.
   - **Android / KMP Compose**:
     - Finite `BoxWithConstraints` widths inside any `horizontalScroll`; `.pointerInput(...)` BEFORE `.offset(...)`; gate callbacks on `enabled && !loading/busy`; `Modifier.weight(1f, fill = false)` protecting sibling badges; `.sizeIn(minWidth = 44.dp, minHeight = 44.dp)` on EVERY clickable; 0 JVM APIs & 0 `!!` in `commonMain`; `@Immutable` on every model; `max_code < 62,500` & `max_locals < 200`.
   - **HarmonyOS NEXT ArkUI**:
     - Collision-free `ForEach` keys; stationary outer container for drag gestures + cancel/drag-back reset; honor `open: false` / `disabled` directly without hidden override traps; `minWidth >= 44vp` & `minHeight >= 44vp` on EVERY clickable (0 negative-x `responseRegion`); explicit `blurStyle: BlurStyle.NONE` on every `bindSheet`; 0 `setInterval` outside `LindoSharedMotionTicker`; clean up `140ms` `setTimeout` with `disposed` check in `aboutToDisappear()`; 0 `any`/`unknown`/`@Prop x?:`; export all **99** canonical symbols in `Index.ets`.
   - **iOS / macOS SwiftUI**:
     - Synchronized layout; stationary outer `DragGesture(coordinateSpace: .global)` + `@GestureState` cancel-safe offset; gate keyboard shortcuts on `LindoOverlayEscapeStack.shared.topToken == nil`; guard `.isFinite` before `Int(...)`; cancel `Task.sleep` (`140ms` anti-flash) on state change & `.onDisappear`; `minWidth: 44, minHeight: 44` on EVERY clickable; 0 `AnyView`, 0 `accessibilityIdentifier("")`, 0 hardcoded hex/`.white` outside `Tokens/`, 0 `.onTapGesture`, 0 `!`; `Sendable & Equatable` models; instantiate all **99** symbols + Wave 3 tests in `LindoUITests.swift`.

---

## 1. The 15 P2 Components — Complete 4-Platform Contract

### P2-1. `LD-FIND-BAR` — `LindoInTopicFindBar` (`L4-Overlays`)
- **Source Paths**:
  - Web: `packages/web-react/src/overlays/LindoInTopicFindBar.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/overlays/LindoInTopicFindBar.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/overlays/LindoInTopicFindBar.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Overlays/LindoInTopicFindBar.swift`
- **Props**:
  - `open?: boolean` (default `true`)
  - `query: string`
  - `onQueryChange: (next: string) => void`
  - `activeMatch?: number` (1-based when `totalMatches > 0`, `0` otherwise)
  - `totalMatches?: number` (default `0`; displays `activeMatch/totalMatches` with `tabular-nums`, or `"无匹配"` when `query.trim().length > 0 && totalMatches === 0`)
  - `onPrev: () => void` (disabled when `totalMatches <= 0`)
  - `onNext: () => void` (disabled when `totalMatches <= 0`)
  - `onClose: () => void`
  - `placeholder?: string` (default `"在帖内查找…"`)
  - `caseSensitive?: boolean` + `onToggleCaseSensitive?: () => void`
  - `testId` / `testTag` / `accessibilityId`
- **Behavior**: IME-safe `Enter` → `onNext()`, `Shift+Enter` → `onPrev()`, `Escape` → `onClose()`; solid `elevatedSurface` + `hairline` + popover shadow (0 blur); `>= 44×44` mobile targets; `LindoIconSvg` only on Web.

### P2-2. `LD-SIDE-RAIL` — `LindoSideRail` (`L3-Layout`)
- **Source Paths**:
  - Web: `packages/web-react/src/layout/LindoSideRail.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/layout/LindoSideRail.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/layout/LindoSideRail.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Layout/LindoSideRail.swift`
- **Data Model (`LindoSideRailItem`)**:
  - `key: string`, `label: string`, `icon: LindoIconName`, `selectedIcon?: LindoIconName`, `badgeCount?: number` (`99+` cap), `badgeDot?: boolean`, `disabled?: boolean` (`isDisabled` on Harmony).
- **Props**:
  - `items: readonly LindoSideRailItem[]`
  - `activeKey: string`
  - `onSelect: (key: string) => void`
  - `collapsed?: boolean` (default `false`)
  - `onToggleCollapse?: () => void`
  - `header?: slot` (`header` / `hasHeader` + `@BuilderParam headerSlot`)
  - `footer?: slot` (`footer` / `hasFooter` + `@BuilderParam footerSlot`)
  - `flyoutOpen?: boolean` (default `false`), `flyoutContent?: slot`, `onCloseFlyout?: () => void` (Web applies `inert` / hides flyout when `!flyoutOpen`!)
  - `ariaLabel?: string` (default `"主侧栏"`)
  - `testId` / `testTag` / `accessibilityId`
- **Behavior**: Vertical icon rail (`navBarSurface` + trailing `hairline`), ZERO permanent `transform`/`contain` on outer container, merged unread count in VoiceOver/ARIA label, `>= 44×44` targets.

### P2-3. `LD-EDGE-FAB` — `LindoFloatingEdgeFab` (`L4-Overlays`)
- **Source Paths**:
  - Web: `packages/web-react/src/overlays/LindoFloatingEdgeFab.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/overlays/LindoFloatingEdgeFab.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/overlays/LindoFloatingEdgeFab.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Overlays/LindoFloatingEdgeFab.swift`
- **Enum (`LindoFabEdge`)**: `"left" | "right"` (`LEFT, RIGHT` / `.left, .right`). Default `"right"`.
- **Props**:
  - `edge?: LindoFabEdge` (default `"right"`)
  - `yRatio?: number` (clamped `[minYRatio, maxYRatio]`, default `0.78`)
  - `minYRatio?: number` (default `0.15`), `maxYRatio?: number` (default `0.85`)
  - `onEdgeChange?: (edge: LindoFabEdge, yRatio: number) => void`
  - `onClick` (`onAction` on Harmony): `() => void`
  - `label?: string` (default `"悬浮快捷操作"`)
  - `loading?: boolean` (default `false`)
  - `draggable?: boolean` (default `true` — drag distance `>= 8` suppresses accidental click on release!; Harmony ArkUI uses `isDraggable` because `CommonAttribute.draggable` is reserved)
  - `iconSpec?: LindoIconSpec` (Web default `RefreshIcon` — **fixed-icon `LindoIconSvg` only**, plus optional `children` slot; Compose `icon: ImageVector = LindoIcons.Refresh`; Harmony `iconName: string = 'Refresh'`; iOS `iconName: String = "Refresh"`)
  - `lightweightFlat?: boolean` (default `false` — composes `LindoFloatingGlassBar` when false & not lightweight; ZERO direct blur!)
  - `testId` / `testTag` / `accessibilityId`
- **Behavior**: Stationary drag coordinate tracking, magnetic snap to left/right edge on release with clamped `yRatio`, drag-cancel safe (zero accidental `onClick`), `>= 44×44` hit target.

### P2-4. `LD-PINNED-BAR` — `LindoPinnedTopicsBar` (`L5-Patterns`)
- **Source Paths**:
  - Web: `packages/web-react/src/patterns/LindoPinnedTopicsBar.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/patterns/LindoPinnedTopicsBar.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/patterns/LindoPinnedTopicsBar.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Patterns/LindoPinnedTopicsBar.swift`
- **Data Model (`LindoPinnedTopicItem`)**: `{ id: string; title: string; unread?: boolean; category?: string; timeAgo?: string }`
- **Props**:
  - `items: readonly LindoPinnedTopicItem[]` (renders nothing when empty)
  - `onSelect: (item: LindoPinnedTopicItem) => void`
  - `expanded?: boolean` (controlled; Harmony `@Prop isControlledExpanded: boolean = false`, `@Prop expanded: boolean = false`)
  - `defaultExpanded?: boolean` (default `false`)
  - `onExpandedChange?: (next: boolean) => void`
  - `pinnedLabel?: string` (default `"置顶"`)
  - `showDivider?: boolean` (default `true`)
  - `testId` / `testTag` / `accessibilityId`
- **Behavior**: Collapsed shows `PinFilled` + `${items.length} ${pinnedLabel}` + first title + unread dot + chevron; expanded reveals flat hairline list of all items (`>= 44` tall rows, respects `reduceMotion`). `LindoIconSvg` only on Web.

### P2-5. `LD-EARLIER-DIVIDER` — `LindoEarlierRepliesDivider` (`L4-Overlays`)
- **Source Paths**:
  - Web: `packages/web-react/src/overlays/LindoEarlierRepliesDivider.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/overlays/LindoEarlierRepliesDivider.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/overlays/LindoEarlierRepliesDivider.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Overlays/LindoEarlierRepliesDivider.swift`
- **Enum (`LindoEarlierRepliesState`)**: `"idle" | "loading" | "error"` (`IDLE, LOADING, ERROR` / `.idle, .loading, .error`).
- **Props**:
  - `state?: LindoEarlierRepliesState` (default `"idle"`)
  - `label?: string` (default `"加载更早回复"`)
  - `loadingLabel?: string` (default `"正在加载更早回复…"`)
  - `errorText?: string` (default `"加载更早回复失败"`)
  - `retryLabel?: string` (default `"重试"`)
  - `remainingCount?: number` (`> 0` displays count with `tabular-nums`)
  - `delayMs?: number` (default `140` — anti-flash delay when entering `"loading"`; MUST cancel timer cleanly on state change & unmount/disappear!)
  - `onLoadEarlier?: () => void`
  - `onRetry?: () => void`
  - `testId` / `testTag` / `accessibilityId`
- **Behavior**: Centered hairline divider + pill trigger; delays showing loading spinner by `delayMs` to avoid quick-load flicker; `error` renders semantic `danger` text + retry CTA (`>= 44×44` mobile). `LindoIconSvg` only on Web.

### P2-6. `LD-PULL-REFRESH` — `LindoPullRefreshContainer` (`L3-Layout`)
- **Source Paths**:
  - Web: `packages/web-react/src/layout/LindoPullRefreshContainer.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/layout/LindoPullRefreshContainer.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/layout/LindoPullRefreshContainer.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Layout/LindoPullRefreshContainer.swift`
- **Props**:
  - `refreshing: boolean`
  - `onRefresh: () => void`
  - `enabled?: boolean` (`isEnabled` on Harmony; default `true`)
  - `deadZonePx?: number` (default `16`)
  - `thresholdPx?: number` (default `64`)
  - `pullLabel?: string` (default `"下拉刷新"`)
  - `releaseLabel?: string` (default `"松开刷新"`)
  - `refreshingLabel?: string` (default `"正在刷新…"`)
  - `newItemsPillSlot?: slot` (optional top-center slot hosting `LindoNewItemsPill`; Harmony `hasNewItemsPill` + `@BuilderParam newItemsPillSlot`)
  - `children` / `content`
  - `testId` / `testTag` / `accessibilityId`
- **Behavior**: Engages only past `deadZonePx`, triggers `onRefresh()` on release past `thresholdPx` when `enabled && !refreshing`, resets cleanly without firing on `touchcancel`, zero permanent `transform` when idle, `LindoIconSvg` only on Web.

### P2-7. `LD-DATE-RANGE-BAR` — `LindoDateRangeBar` (`L2-Forms`)
- **Source Paths**:
  - Web: `packages/web-react/src/forms/LindoDateRangeBar.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/forms/LindoDateRangeBar.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/forms/LindoDateRangeBar.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Forms/LindoDateRangeBar.swift`
- **Data Model (`LindoDateRangePreset`)**: `{ id: string; label: string; afterIso: string; beforeIso: string }`
- **Props**:
  - `afterIso: string`
  - `beforeIso: string`
  - `onApply: (afterIso: string, beforeIso: string) => void` (**429-safe**: draft changes & `±1d` steps do NOT call `onApply` until explicit Apply button click!)
  - `presets?: readonly LindoDateRangePreset[]` (e.g. `7天` / `30天` / `90天`)
  - `applyOnPreset?: boolean` (default `false`)
  - `showDayStepper?: boolean` (default `true` — separate `±1天` steppers for `after` and `before`, each `>= 44×44` mobile)
  - `applyLabel?: string` (default `"应用"`)
  - `resetLabel?: string` (default `"重置"`), `onReset?: () => void`
  - `errorText?: string` (plus automatic inverted-range validation `afterIso > beforeIso` disabling Apply!)
  - `disabled?: boolean` (`enabled` on Compose/iOS, `isEnabled` on Harmony)
  - `testId` / `testTag` / `accessibilityId`
- **Behavior**: Syncs local draft when prop `afterIso`/`beforeIso` change; explicit Apply emits `(draftAfter, draftBefore)`; `LindoIconSvg` only on Web.

### P2-8. `LD-TOPIC-MAP` — `LindoTopicMapStrip` (`L5-Patterns`)
- **Source Paths**:
  - Web: `packages/web-react/src/patterns/LindoTopicMapStrip.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/patterns/LindoTopicMapStrip.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/patterns/LindoTopicMapStrip.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Patterns/LindoTopicMapStrip.swift`
- **Data Models**:
  - `LindoTopicParticipant`: `{ username: string; displayName?: string; avatarSrc?: string; postCount?: number }`
  - `LindoTopicPopularLink`: `{ url: string; title: string; domain?: string; clicks?: number }`
- **Props**:
  - `metrics: readonly LindoMetricItem[]` (reuses `LindoMetricStrip`)
  - `participants?: readonly LindoTopicParticipant[]`
  - `onSelectParticipant?: (username: string) => void`
  - `links?: readonly LindoTopicPopularLink[]`
  - `onOpenLink?: (url: string) => void`
  - `linksExpanded?: boolean` (controlled; Harmony `isControlledLinksExpanded: boolean = false` + `linksExpanded: boolean = false`)
  - `defaultLinksExpanded?: boolean` (default `false`)
  - `onLinksExpandedChange?: (next: boolean) => void`
  - `testId` / `testTag` / `accessibilityId`
- **Behavior**: Pure data-driven overview strip (`subtleSurface` + `hairline` + `radius.sm`, lightweight `0`); active participant avatars show `postCount` (`tabular-nums`); collapsible popular links row (`>= 44×44` targets); `LindoIconSvg` only on Web.

### P2-9. `LD-ACTION-SHEET` — `LindoActionSheet` (`L4-Overlays`)
- **Source Paths**:
  - Web: `packages/web-react/src/overlays/LindoActionSheet.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/overlays/LindoActionSheet.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/overlays/LindoActionSheet.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Overlays/LindoActionSheet.swift`
- **Data Model (`LindoActionSheetItem`)**:
  - `id: string`, `title: string`, `subtitle?: string`, `icon?: LindoIconName`, `kind?: "action" | "toggle"` (default `"action"`), `checked?: boolean`, `destructive?: boolean`, `disabled?: boolean` (`isDisabled` on Harmony), `dividerBefore?: boolean`, `onSelect?: () => void`, `onToggle?: (next: boolean) => void`.
- **Props**:
  - `open: boolean`
  - `onClose` (`onDismiss` on Compose/Harmony/iOS): `() => void`
  - `title?: string`
  - `subtitle?: string`
  - `items: readonly LindoActionSheetItem[]`
  - `cancelLabel?: string`
  - `closeOnAction?: boolean` (default `true` — auto-closes on `"action"` items; keeps open on `"toggle"` rows!)
  - `testId` / `testTag` / `accessibilityId`
- **Behavior**: Built strictly on `LindoBottomSheet` (zero raw Material `ModalBottomSheet`, zero direct blur); flat hairline rows (`>= 48` tall, centered when `subtitle` omitted per Redline #8), inline `LindoSwitch` for `kind === "toggle"` without nested buttons.

### P2-10. `LD-REACTION-PICKER` — `LindoReactionPicker` (`L5-Patterns`)
- **Source Paths**:
  - Web: `packages/web-react/src/patterns/LindoReactionPicker.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/patterns/LindoReactionPicker.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/patterns/LindoReactionPicker.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Patterns/LindoReactionPicker.swift`
- **Data Model (`LindoReactionOption`)**: `{ id: string; emoji: string; label?: string; imageUrl?: string; count?: number }`
- **Props**:
  - `options: readonly LindoReactionOption[]`
  - `selectedId?: string`
  - `onSelect: (option: LindoReactionOption) => void`
  - `onClose?: () => void`
  - `renderGlyph?: (option: LindoReactionOption) => slot` (Compose `glyphContent`, Harmony `hasGlyphContent` + `@BuilderParam glyphContent`, iOS `glyphContent` ViewBuilder)
  - `ariaLabel?: string` (default `"快捷表态"`)
  - `testId` / `testTag` / `accessibilityId`
- **Behavior**: Horizontal scrollable pill tray (`elevatedSurface` + `hairline` + `radius.pill` / lightweight `0`), selected option highlighted with `activeChipBg` + `accent` border + `aria-pressed`, `>= 44×44` targets, `LindoIconSvg` only on Web.

### P2-11. `LD-ATTACHMENT-CARD` — `LindoFileAttachmentCard` (`L5-Patterns`)
- **Source Paths**:
  - Web: `packages/web-react/src/patterns/LindoFileAttachmentCard.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/patterns/LindoFileAttachmentCard.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/patterns/LindoFileAttachmentCard.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Patterns/LindoFileAttachmentCard.swift`
- **Enums**:
  - `LindoAttachmentKind`: `"file" | "image"` (default `"file"`)
  - `LindoAttachmentState`: `"ready" | "loading" | "failed"` (default `"ready"`)
- **Props**:
  - `kind?: LindoAttachmentKind` (default `"file"`)
  - `fileName: string`
  - `fileSizeLabel?: string` (`tabular-nums`)
  - `thumbnailUrl?: string` (plus `imageContent` / `imageSlot` on native)
  - `state?: LindoAttachmentState` (default `"ready"`)
  - `errorText?: string`
  - `onClick` (`onAction` on Harmony): `(() => void)?`
  - `onRetry?: () => void` (shown in `"failed"` state)
  - `onRemove?: () => void` (strict sibling button — NEVER nested inside click button!)
  - `testId` / `testTag` / `accessibilityId`
- **Behavior**: `"file"` renders compact capsule (`Paperclip`/`FileText` + truncated filename + size + sibling remove/retry); `"image"` renders thumbnail card with loading placeholder (`LindoSkeleton`/`LindoSpinner`), failed retry overlay, and bottom filename bar; `>= 44×44` mobile targets; `LindoIconSvg` only on Web.

### P2-12. `LD-INLINE-CONFIRM` — `LindoInlineConfirmBar` (`L4-Overlays`)
- **Source Paths**:
  - Web: `packages/web-react/src/overlays/LindoInlineConfirmBar.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/overlays/LindoInlineConfirmBar.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/overlays/LindoInlineConfirmBar.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Overlays/LindoInlineConfirmBar.swift`
- **Props**:
  - `open?: boolean` (default `true`)
  - `message: string`
  - `description?: string`
  - `confirmLabel?: string` (default `"确认"`)
  - `cancelLabel?: string` (default `"取消"`)
  - `destructive?: boolean` (default `true`)
  - `busy?: boolean` (default `false` — shows linear spinner on confirm button & disables cancel)
  - `onConfirm: () => void`
  - `onCancel: () => void`
  - `testId` / `testTag` / `accessibilityId`
- **Behavior**: Inline confirmation bar (`dangerBg`/`dangerBorder` when `destructive`, `subtleSurface`/`hairline` otherwise; `radius.sm` / lightweight `0`) preventing modal-over-modal stacking; wraps cleanly at 1.28× max font scale; `LindoIconSvg` only on Web.

### P2-13. `LD-ACTIVITY-ROW` — `LindoActivityRow` (`L5-Patterns`)
- **Source Paths**:
  - Web: `packages/web-react/src/patterns/LindoActivityRow.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/patterns/LindoActivityRow.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/patterns/LindoActivityRow.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Patterns/LindoActivityRow.swift`
- **Props**:
  - `metaText?: string`
  - `title: string` (2-line clamped)
  - `excerpt?: string` (2-line clamped)
  - `badgesSlot?: slot` (`hasBadgesSlot` + `@BuilderParam badgesSlot` on Harmony)
  - `leading?: slot`
  - `trailing?: slot` (strict sibling outside clickable body when interactive!)
  - `unread?: boolean` (default `false`)
  - `selected?: boolean` (default `false`)
  - `showDivider?: boolean` (default `true`)
  - `onClick` (`onAction` on Harmony): `(() => void)?`
  - `testId` / `testTag` / `accessibilityId`
- **Behavior**: Flat hairline activity row reusing `LindoListRow` styling (zero boxed card); omits `metaText`/`excerpt` without empty gaps (Redline #8); zero nested buttons; `LindoIconSvg` only on Web.

### P2-14. `LD-QUICK-TILE` — `LindoQuickEntryTile` (`L3-Layout`)
- **Source Paths**:
  - Web: `packages/web-react/src/layout/LindoQuickEntryTile.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/layout/LindoQuickEntryTile.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/layout/LindoQuickEntryTile.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Layout/LindoQuickEntryTile.swift`
- **Props**:
  - `title: string`
  - `subtitle?: string`
  - `icon: LindoIconName` (`ImageVector` or icon name on Compose; `string` on Harmony/iOS)
  - `badgeText?: string`
  - `badgeCount?: number` (`99+` cap, merged into VoiceOver/ARIA label!)
  - `locked?: boolean` (default `false` — shows subtle `Lock` corner icon)
  - `accented?: boolean` (default `false` — subtle `activeChipBg` + `accent` icon tint)
  - `showChevron?: boolean` (default `true` when `!locked && onClick != null`)
  - `disabled?: boolean` (`enabled` on Compose/iOS, `isEnabled` on Harmony)
  - `onClick` (`onAction` on Harmony): `(() => void)?`
  - `testId` / `testTag` / `accessibilityId`
- **Behavior**: Compact grid/Bento tile (`subtleSurface` + `hairline` + `radius.sm` / lightweight `0`, `minHeight >= 64`, `minWidth >= 44`); clean single-line truncation + optional subtitle; merged a11y label.

### P2-15. `LD-SHORTCUT-GUIDE` — `LindoShortcutGuide` (`L5-Patterns`)
- **Source Paths**:
  - Web: `packages/web-react/src/patterns/LindoShortcutGuide.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/patterns/LindoShortcutGuide.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/patterns/LindoShortcutGuide.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Patterns/LindoShortcutGuide.swift`
- **Data Models**:
  - `LindoShortcutEntry`: `{ id: string; label: string; keys: readonly string[]; description?: string }`
  - `LindoShortcutGroup`: `{ id: string; title: string; items: readonly LindoShortcutEntry[] }`
- **Props**:
  - `groups: readonly LindoShortcutGroup[]`
  - `columns?: 1 | 2 | 3` (`Int` clamped `1..3`, default `2` on wide viewports, auto-collapses to `1` on narrow screens)
  - `title?: string`
  - `emptyLabel?: string` (default `"暂无快捷键"`)
  - `testId` / `testTag` / `accessibilityId`
- **Behavior**: Responsive multi-column grouped shortcut reference (semantic `<dl>/<dt>/<dd>` on Web) reusing `LindoKbd` + `LindoDivider`; flat hairline group layout (zero stacked bordered cards); `LindoIconSvg` only on Web.

---

## 2. Final Wave 3 Registry & Guard Sequencing

1. `specs/component-registry.json` remains at **84** until all 4 authors finish Wave 3 so mid-flight `test:harmony` / `verify:ssot` runs stay green.
2. `@harmony`: in `packages/harmony-arkui/tests/harmony-arkui.test.mjs`, assert `registry.components.length >= 84` AND explicitly assert all 15 new Wave 3 symbols are exported in `Index.ets` (99 total).
3. Once `@web-react`, `@compose`, `@harmony`, and `@ios` finish Wave 3, `@ssot-spec` appends the 15 entries (`84 → 99`), runs `node tooling/enrich-registry.mjs`, extends `CROSS_PLATFORM_PROP_CONTRACTS` (`36 → 51`) & B-4 Vite tree-shake tests (`33 → 45` fixed-icon components), updates `specs/0*.md` + `docs/guides/*.md` + `README.md` + `specs/manifest.json` (`0.4.0`, `components: 99`), verifies all SSOT gates pass with 0 violations, and hands off to `@verifier-web-ssot`.
