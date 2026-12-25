# Lindo UI — Wave 1 Frozen API Contract (`v0.1.x` Blockers + `v0.2` P0 + 25 Existing Upgrades)

> **Status**: **FROZEN** for Wave 1 implementation across `@web-react`, `@compose`, `@harmony`, and `@ios`.  
> **Source Report**: `lindo-ui-missing-components-review-20261225.md`  
> **SSOT Rule**: Every symbol, file path, enum case, prop name, default, and a11y invariant below is binding 1:1 across all 4 packages. Never invent ad-hoc aliases or skip optional parameters on any platform.

---

## 0. Global Engineering & SSOT Invariants (Anti-R1–R5 Guardrails)

1. **Foundation Z-Index Ladder (UPDATED in `tokens/foundation.tokens.json`, already compiled via `tokens:build`)**:
   - `base: 0` < `sticky: 20` < `floatingBar: 100` < `popover: 1000` < `sheet: 1100` < `modal: 1200` < **`windowControls: 1300` (`--lindo-z-window-controls`)** < `lightbox: 1400` < **`toast: 1500` (`--lindo-z-toast`)**.
   - `toast` (`1500`) sits above both `windowControls` (`1300`) and `lightbox` (`1400`) with `pointer-events-none` on the container and `data-lindo-inert-exempt="true"`, eliminating the `1300 === 1300` collision with Desktop `WindowsWindowControls` while keeping toast actions (Undo/Retry/Dismiss) clickable over open modals/lightboxes.
2. **Unified Automation Test-ID Contract**:
   - Pattern: `lindo.<component>.<slot>` (e.g. `lindo.progress.bar`, `lindo.upload.retry`, `lindo.bottomNav.tab.home`).
   - Web: `testId?: string` → `data-testid={testId}`
   - Compose: `testTag: String? = null` → `Modifier.testTag(testTag)` (only when non-null/non-blank)
   - Harmony: `testId: string = ''` → `.id(this.testId)` (only when `this.testId.length > 0`)
   - iOS SwiftUI: `accessibilityId: String? = nil` (matching existing `LindoButton`/`LindoModalShell`) → apply `.accessibilityIdentifier(id)` **ONLY when non-nil and non-empty** (NEVER `.accessibilityIdentifier("")`!).
3. **Platform Redlines (Statically Enforced by `check-design-guard.mjs`)**:
   - **Web React**: Zero `LINDO_ICONS` static imports in main-entry fixed-icon components (use `LindoIconSvg` + per-icon specs from `tokens/iconSpecs.ts` unless icon is caller-chosen `LindoIconName`); zero `backdrop-blur`/`backdrop-filter` outside `LindoFloatingGlassBar`; all fixed overlays Portal to `document.body`; IME guard (`isImeComposing(e)`) on every Enter/Cmd+Enter handler; zero permanent `transform`/`contain` on layout panes.
   - **Android Compose**: Every clickable target MUST carry `>= 44.dp × 44.dp` (`LindoTokens.MobileMinHitTarget`) on the **outer** clickable `Box`/`Row` (NEVER `.size(smaller)` before `.sizeIn(min = 44.dp)`!); every new `data class` MUST be `@Immutable`; 0 JVM-only APIs (`java.lang.*`, `synchronized`) in `commonMain`; `rememberUpdatedState` for callbacks captured in `LaunchedEffect`/`pointerInput`; every `DropdownMenu` MUST specify explicit `shape` & `containerColor`; 0 raw Material `AlertDialog`/`ModalBottomSheet`; keep every `@Composable` well under `62,500 B` / `200` locals (split helper composables).
   - **HarmonyOS NEXT ArkUI**: Strict ArkTS — 0 `any`, 0 `unknown`, 0 `@Prop x?: boolean` optional-prop syntax, 0 circular imports, 0 per-instance `setInterval` (MUST use `LindoSharedMotionTicker`), 0 mutable state in `ForEach` `keyGenerator`; explicit `blurStyle: BlurStyle.NONE` on **every** `.bindSheet(...)`; NEVER use negative-x `.responseRegion` that overlaps sibling controls; avoid reserved `CustomComponent` prop names (`isEnabled`, `buttonSize`, `modalSize`, `headerSize`, `barHeight` etc.); export every new symbol & data model in `packages/harmony-arkui/Index.ets`.
   - **iOS / macOS SwiftUI**: 0 `AnyView`, 0 empty `.accessibilityIdentifier("")`, 0 `Color(lindoHex:)` / `.white` outside `Tokens/`, 0 `.onTapGesture` on interactive buttons (use `Button` + `.buttonStyle(.plain)`), `>= 44×44pt` hit targets, cancellation-safe `Task.sleep`, 0 force-unwraps (`!`), `Sendable & Equatable` on all public data models, LIFO Escape topmost guard, monotonic AX1–AX5 Dynamic Type, DocC `///` comments on all public symbols.
   - **Verify-Never-Red (Redline #4)**: `status="needsVerify"` / `kind="verify"` ALWAYS uses `verifyBg` + `verifyTint` + `ShieldCheck` + `tonal` CTA — NEVER `danger`/`dangerBg` or brand-accent `primary`.
   - **Zero Business Coupling**: `lindo-ui` components contain ZERO Discourse API calls, BBCode generators, ECH/VPN/CF state, or mascot animations.

---

## 1. Upstream Blockers (§3.1 — All 7 Must Be Cleared)

### B1. Portal Inert Exemption & Z-Index Layering (`LD-MODAL`, `LD-CONFIRM`, `LD-SHEET`, `LD-TOAST`)
- **Tokens**: Already updated (`--lindo-z-window-controls: 1300`, `--lindo-z-lightbox: 1400`, `--lindo-z-toast: 1500`).
- **Web (`useOverlayBehavior.ts`)**:
  - Add helper `isInertExempt(el: HTMLElement): boolean`: returns `true` when `(el.hasAttribute("data-lindo-inert-exempt") && el.getAttribute("data-lindo-inert-exempt") !== "false") || el.querySelector('[data-lindo-inert-exempt]:not([data-lindo-inert-exempt="false"])') !== null`.
  - In `acquireBackgroundInert`, skip any sibling where `isInertExempt(sibling)` is `true`.
- **Web (`LindoToastHost` in `LindoStatusFeedback.tsx`)**:
  - Set `data-lindo-inert-exempt="true"` on the fixed toast host portal container so toast buttons remain clickable above open modals/lightboxes.
- **Native (`compose`, `harmony`, `ios`)**: Ensure `LindoBottomOverlayStack` / `LindoOverlayStack` stays above modal content when co-hosted without blocking modal dismissal.

### B2. Linux WebKitGTK View Transition Guard (`LD-THEME`)
- **Web (`LindoExtensibility.ts`)**:
  - Export `export function supportsLindoViewTransition(): boolean`:
    - Returns `false` if `typeof document === "undefined"` or `typeof (document as ...).startViewTransition !== "function"`.
    - Detects Linux WebKitGTK (WebKit #324730): if `typeof navigator !== "undefined"` and `/Linux/i.test(navigator.userAgent)` and `/AppleWebKit/i.test(navigator.userAgent)` and `!/Chrome|Chromium|Edg|Firefox/i.test(navigator.userAgent)` → returns `false`.
    - Also returns `false` if `document.documentElement.dataset.platform === "linux"` and `/AppleWebKit/i.test(navigator?.userAgent ?? "")` and `!/Chrome|Chromium/i.test(navigator?.userAgent ?? "")`.
  - In `runLindoThemeTransition`: if `!supportsLindoViewTransition()`, execute `update()` immediately (instant fallback, zero white flash / freeze). Export `supportsLindoViewTransition` from `packages/web-react/src/index.ts`.

### B3. Selection Quote Bar Preservation & Marker Attribute (`LD-SELECTION-BAR`)
- **Web (`LindoSelectionQuoteBar` in `LindoContentBlock.tsx`)**:
  - Root toolbar `<div>` MUST carry `data-selection-quote-popover="true"`.
  - Add prop `preserveSelectionOnPress?: boolean` (default `true`).
  - When `preserveSelectionOnPress` is `true`, each action button (`onQuote`, `onCopy`) uses:
    - `onMouseDown={(e) => { e.preventDefault(); e.stopPropagation(); handledRef.current = true; handler(); }}`
    - `onClick={() => { if (handledRef.current) { handledRef.current = false; return; } handler(); }}`
    - Guarantees zero selection collapse on pointer down, zero double-invocation on mouse click, and full keyboard `Enter`/`Space` + `button.click()` accessibility.
- **Native (`compose`, `harmony`, `ios`)**: Keep existing `LindoSelectionQuoteBar` API intact; add optional `testTag`/`testId`/`accessibilityId` for 4-platform parity.

### B4. Popover Menu Positioning & CommandSearch Accessibility (`LD-POPOVER`, `LD-COMMAND-SEARCH`)
- **`LD-POPOVER` (`LindoPopoverMenu`)**:
  - **Web (`LindoPopoverMenu.tsx`)**:
    - Make `trigger` optional (`trigger?: (...) => React.ReactNode`) when `anchorPoint` is used.
    - Add controlled props:
      - `open?: boolean`
      - `onOpenChange?: (next: boolean) => void`
      - `anchorPoint?: { readonly x: number; readonly y: number } | null`
    - Viewport auto-flip + live reposition: measure actual `menuRef.current.getBoundingClientRect()` (with safe fallback height `Math.min(320, items.length * 40 + 12)`), flip upward above anchor when `bottom + menuHeight + 8 > window.innerHeight && top - menuHeight - 8 >= 8`, clamp horizontally within `[8, window.innerWidth - menuWidth - 8]`, and attach `window` `"resize"` + capture-phase `"scroll"` listeners while open to recompute position live.
  - **Compose (`LindoPopoverMenu.kt`)**: Add optional `offset: DpOffset = DpOffset.Zero`, `testTag: String? = null` (already controlled via `expanded`/`onDismiss`).
  - **Harmony (`LindoPopoverMenu.ets`)**: Add optional `@Prop anchorX: number = -1`, `@Prop anchorY: number = -1`, `@Prop testId: string = ''`.
  - **iOS (`LindoPopoverMenu.swift`)**: Add optional `anchorPoint: CGPoint? = nil`, `accessibilityId: String? = nil`.
- **`LD-COMMAND-SEARCH` (`LindoCommandSearch`)**:
  - **All 4 platforms**: Add:
    - Web: `hideCloseButton?: boolean` (default `true`, passed to `LindoModalShell`), `ariaLabel?: string` (default `"全站搜索"`, passed to `LindoModalShell`), `testId?: string`.
    - Compose: `hideCloseButton: Boolean = true`, `ariaLabel: String = "全站搜索"`, `testTag: String? = null`.
    - Harmony: `@Prop hideCloseButton: boolean = true`, `@Prop ariaLabel: string = '全站搜索'`, `@Prop testId: string = ''`.
    - iOS: `hideCloseButton: Bool = true`, `ariaLabel: String = "全站搜索"`, `accessibilityId: String? = nil`.

### B5. `LD-211` Functional Refresh Spin Under ReduceMotion (`LD-REFRESH-BTN`)
- **Behavioral Contract (ALL 4 platforms)**:
  - Functional refresh rotation MUST continue spinning while `refreshing === true` even when `reduceMotion === true` (matching `harmony-app/entry/src/main/ets/ui/RefreshActionIcon.ets:54-68`), UNLESS explicitly opted out via `animated={false}` or `keepSpinOnReduceMotion={false}`!
  - Exact precedence formula:
    - Web / Compose / iOS: `baseAnimated = animated ?? defaults.loadingAnimated` (`true` by default); `shouldAnimate = baseAnimated && (keepSpinOnReduceMotion || !reduceMotion)`.
    - Harmony (ArkTS non-optional `@Prop animated: boolean = true`): `shouldAnimate = this.animated && this.theme.defaults.loadingAnimated && (this.keepSpinOnReduceMotion || !this.theme.reduceMotion)`.
  - `resetKey` reset contract: whenever `resetKey` changes, immediately clear the transient `showDone` (`Check`) state and cancel any pending done-timer!
- **Per-Platform Signature Additions on `LindoRefreshButton`**:
  - **Web (`LindoCommunityPrimitives.tsx` + `lindo-ui.css`)**:
    - Add `keepSpinOnReduceMotion?: boolean` (default `true`), `resetKey?: string | number`, `testId?: string`.
    - Set `data-lindo-functional-spin={keepSpinOnReduceMotion ? "true" : "false"}` on the `<button>`.
    - In `lindo-ui.css`: exclude `[data-lindo-functional-spin="true"][data-lindo-animated="true"] .lindo-refresh-spin` from `[data-lindo-reduce-motion="true"]` and `@media (prefers-reduced-motion: reduce)` `animation: none !important` suppression! (When `animated={false}`, `data-lindo-animated="false"` and class `.lindo-refresh-spin` is not applied, so static mode still works 100%.)
  - **Compose (`LindoCommunityPrimitives.kt`)**:
    - Add `keepSpinOnReduceMotion: Boolean = true`, `resetKey: Any? = null`, `size: LindoButtonSize = LindoButtonSize.MD` (`SM` -> `15.dp` icon, `MD` -> `16.dp` icon; outer hit target stays `>= 44.dp`), `testTag: String? = null`.
  - **Harmony (`LindoCommunityPrimitives.ets`)**:
    - Add `@Prop keepSpinOnReduceMotion: boolean = true`, `@Prop @Watch('onResetKeyChanged') resetKey: number = 0`, `@Prop buttonSize: LindoButtonSize = 'md'` (`sm` -> `15vp` icon, `md` -> `16vp` icon), `@Prop testId: string = ''`.
    - Must continue using `LindoSharedMotionTicker.subscribeSpin` (zero per-instance `setInterval`!).
  - **iOS (`LindoCommunityPrimitives.swift`)**:
    - Add `keepSpinOnReduceMotion: Bool = true`, `resetKey: Int = 0`, `size: LindoButtonSize = .md`, `accessibilityId: String? = nil`.
    - Observe `.onChange(of: resetKey)` to cancel `doneResetTask` and set `showDone = false`.

### B6. Platform Guardrail Parity (`LD-SELECT`, `LD-DATE`, `LD-POPOVER`, `LD-BOOST-PILL`)
- **Harmony (`LindoPickers.ets`, `LindoBottomSheet.ets`)**: Verify and preserve explicit `blurStyle: BlurStyle.NONE` on EVERY `.bindSheet(...)` option object (already present in `LindoPickers.ets`, now statically enforced by `check-design-guard.mjs`).
- **Compose (`LindoPopoverMenu.kt`, `LindoPickers.kt`)**: Verify and preserve explicit `shape = shape` & `containerColor = palette.surface.elevatedSurface` on EVERY `DropdownMenu` (already present, now statically enforced).
- **All 4 platforms (`LD-BOOST-PILL` `LindoBoostPill`)**: Ensure custom avatar slot parity:
  - Compose: `avatarContent: (@Composable (Modifier) -> Unit)? = null` (already present).
  - Web: add `avatarSlot?: React.ReactNode` (overrides default `LindoAvatar` when passed).
  - Harmony: add `@Prop hasAvatarSlot: boolean = false` + `@BuilderParam avatarSlot: () => void = emptyBuilder`.
  - iOS: add optional `avatarContent` generic or overload (`LindoBoostPill(..., avatarContent: { ... })`, zero `AnyView`!).

### B7. 3-Tier External Link Safety Enum (`LD-EXTERNAL-LINK`)
- **Canonical 3-Tier Values**: `safe` | `external` (default) | `risky`.
  - `safe`: Trusted/verified host — icon `ShieldCheck` (`success` tint), title `"外部链接确认"`, primary CTA `"前往链接"` (`primary`), shows `allowRememberHost` checkbox when `allowRememberHost` is `true`, no warning banner.
  - `external` (default): Standard external host — icon `Globe` (`accent` tint), title `"即将离开 LINUX DO"`, primary CTA `"继续访问"` (`primary`), shows `allowRememberHost` checkbox when `allowRememberHost` is `true`, no warning banner.
  - `risky`: High-risk host — icon `AlertTriangle` (`warning`/`danger` tint), title `"注意外部链接风险"`, shows `LindoStatusBanner(kind="warning", title=riskReason || "该链接存在潜在安全风险，请谨慎访问")`, CTA variant `danger` (`"继续访问"`), NEVER shows `allowRememberHost` checkbox.
- **Backwards-Compatible Per-Platform Signatures**:
  - **Web (`LindoLoadAndSafety.tsx`)**:
    - `export type LindoExternalLinkTier = "safe" | "external" | "risky";`
    - Prop: `tier?: LindoExternalLinkTier | "normal"` (`"normal"` deprecated alias → `"external"`), plus deprecated `risky?: boolean`.
    - Resolution: `resolvedTier = tier ? (tier === "normal" ? "external" : tier) : (risky ? "risky" : "external")`. Add `data-lindo-link-tier={resolvedTier}` and `testId?: string`.
  - **Compose (`LindoLoadAndSafety.kt`)**:
    - `enum class LindoExternalLinkTier { SAFE, EXTERNAL, RISKY }`
    - Params: `tier: LindoExternalLinkTier? = null`, `risky: Boolean = false` (deprecated fallback), `testTag: String? = null`.
    - Resolution: `val resolvedTier = tier ?: if (risky) LindoExternalLinkTier.RISKY else LindoExternalLinkTier.EXTERNAL`.
  - **Harmony (`LindoLoadAndSafety.ets`)**:
    - `export type LindoExternalLinkTier = 'safe' | 'external' | 'risky';` (export in `Index.ets`!)
    - Props: `@Prop tier: LindoExternalLinkTier = 'external'`, `@Prop risky: boolean = false`, `@Prop testId: string = ''`.
    - Resolution: `resolvedTier = (this.tier === 'external' && this.risky) ? 'risky' : this.tier`.
  - **iOS (`LindoLoadAndSafety.swift`)**:
    - `public enum LindoExternalLinkTier: String, Sendable, Equatable, Hashable { case safe, external, risky }`
    - Init params: `tier: LindoExternalLinkTier? = nil`, `risky: Bool = false`, `accessibilityId: String? = nil`.
    - Resolution: `let resolvedTier = tier ?? (risky ? .risky : .external)`.

---

## 2. Existing Component Upgrades & Contract-Drift Fixes (§3.2 — All 25 Rows / 27 IDs)

> Every prop below is optional with backwards-compatible defaults so existing callers keep working cleanly. Platform idioms: Web `camelCase`, Compose `Kotlin camelCase` + `@Immutable`, Harmony `ArkTS strict` (no `@Prop x?: T`, use explicit defaults / `hasX: boolean` + `@BuilderParam`), iOS `SwiftUI Sendable & Equatable`.

| # | Registry ID | Canonical Upgrade & 4-Platform Prop Contract |
| ---: | --- | --- |
| 1 | `LD-LIGHTBOX` | **Multi-image gallery + pan/zoom + actions + retry**: Add `images?: readonly LindoLightboxImage[]` (`{ src: string; alt?: string; caption?: string }`), `initialIndex?: number` (default `0`), `onIndexChange?: (index: number) => void`, `actions?: slot` (copy/save/external actions in top bar), `onRetry?: () => void`, `failed?: boolean`, `testId`/`testTag`/`accessibilityIdentifier`. Keep single-image `src`/`alt` working (when `images` omitted/empty, wrap `[src]`). Support prev/next buttons + `1 / N` counter when `count > 1`, keyboard `ArrowLeft`/`ArrowRight`/`0` (reset)/`+`/`-` (Web + macOS/iPadOS), double-click/double-tap zoom toggle (`1x <-> 2x`), drag-to-pan when `zoom > 1`, and failed state with retry CTA. |
| 2 | `LD-CONTENT-BLOCK` | **Extended kinds + Callout 6 tones + Code wrap + Controlled collapse + Compose `trailing`**: Extend `kind` enum with `"spoiler"` (`SPOILER` / `.spoiler`: click-to-reveal blurred/masked content with `revealed`/`onRevealedChange` or internal toggle) and `"onebox"` (`ONEBOX` / `.onebox`: `domain?`, `thumbnailUrl?`, `title?`, `subtitle?`, `onClick?`). Add `calloutTone?: "note" \| "tip" \| "success" \| "warning" \| "danger" \| "example"` (default `"note"`, semantic non-hardcoded tokens). On `kind="code"`, add `wrapToggle?: boolean` (default `false`, toggles line wrap) and `defaultWrapped?: boolean`. Add controlled `expanded?: boolean`, `onExpandedChange?: (next: boolean) => void` (takes precedence over `defaultCollapsed` when provided). **Drift fix**: add missing `trailing: (@Composable () -> Unit)? = null` on Compose (and verify Harmony/iOS parity). |
| 3 | `LD-REORDER-LIST` | **Pointer/drag reorder + keyboard/a11y + dirty-only reset**: Add `showDragHandle?: boolean` (default `true`, 6-dot handle / drag affordance supporting pointer/touch drag reorder alongside existing ↑/↓ buttons), `showResetOnlyWhenDirty?: boolean` (default `false`), `isDirty?: boolean` (when `showResetOnlyWhenDirty` is `true`, show reset button only when `isDirty === true`). Keyboard `ArrowUp`/`ArrowDown` with `Alt` or focused handle on Web; Compose TalkBack `customActions` (`上移`/`下移`); Harmony/iOS accessible move actions. |
| 4 | `LD-TOAST` | **Actionable Snackbar + pause-on-hover/focus + position**: Extend `LindoToastItem` with `actionLabel?: string`, `onAction?: () => void`, `secondaryActionLabel?: string`, `onSecondaryAction?: () => void`, `durationMs?: number` (0 = sticky until dismissed). On `LindoToastHost` / `LindoBottomOverlayStack` / `LindoOverlayStack`: add `position?: "bottom-center" \| "bottom-left"` (default `"bottom-center"`), `pauseOnHover?: boolean` (default `true`, pauses auto-dismiss countdown on hover/focus on Web). Web portal root carries `data-lindo-inert-exempt="true"`. |
| 5 | `LD-COPY-ACTION` | **Dual-format copy + Clipboard fallback**: Add `secondaryText?: string`, `secondaryLabel?: string` (default `"复制备用格式"`). When `secondaryText` is set: right-click / long-press (or trailing menu trigger on touch) opens a compact `LindoPopoverMenu` with primary & secondary copy options. On Web: if `navigator.clipboard.writeText` rejects (e.g. insecure context / permission denied), gracefully open a compact inline/popover read-only selectable `<input readOnly>` fallback with auto-select so users can still copy manually. |
| 6 | `LD-MODAL` | **Busy guard + Dirty guard banner + Expandable width + Compose `padding` fix**: Add `busy?: boolean` (default `false` — blocks scrim click, Escape, and close button while `true`), `dirtyGuardBanner?: slot` (optional inline bar rendered at top of body or above footer when closing with unsaved changes), `expandable?: boolean` (default `false` — toggles between `size` and wide/expanded width via `Maximize`/`Minimize` header icon button; `expanded?`/`onExpandedChange?`), Web optional `useNativeDialog?: boolean` (default `false`, uses native `<dialog>` top-layer when `true` while preserving `useOverlayBehavior` + `data-lindo-inert-exempt`). **Drift fix**: wire `padding: LindoModalPadding = LindoModalPadding.DEFAULT` (`DEFAULT` vs `NONE`) in Compose `LindoModalShell.kt` (stop hardcoding `16/12.dp` when `NONE`!). |
| 7 | `LD-CONFIRM` | **3-button alternate + Inline error + Title action**: Add `alternateLabel?: string`, `onAlternate?: () => void` (rendered between Cancel and Confirm as `ghost`/`tonal`, e.g. 放弃/保存/取消), `errorText?: string` (inline `danger` caption/banner inside dialog body), `titleAction?: slot` (placed in modal header trailing area before close button). Sync across all 4 platforms. |
| 8 | `LD-SEGMENT` | **Grid layout + Option visual slot + Compose `wrap` fix**: Add `layout?: "inline" \| "grid"` (default `"inline"`; `"grid"` arranges options in responsive equal-width grid cells, `columns?: number` default `2`). Ensure `visual` / `optionVisual` slot works across all 4 platforms (Web already has `opt.visual`; add `visual: (@Composable () -> Unit)? = null` on Compose `LindoSegmentOption`, `visualIcon`/`badge` + optional builder on Harmony, `visual` ViewBuilder/enum on iOS). **Drift fix**: implement `wrap: Boolean = false` on Compose using `FlowRow` (and verify Harmony `Flex({ wrap: FlexWrap.Wrap })` / iOS wrapping layout). |
| 9 | `LD-DATE` | **Time selection + Date range mode + `±1 day` stepper**: Add `includeTime?: boolean` (default `false` — adds `HH:mm` time selector / `timeValue?` & `onTimeChange?`), `mode?: "single" \| "range"` (default `"single"`; when `"range"`, supports `endValue?: string`, `onRangeChange?: (startIso: string, endIso: string) => void`), and `showDayStepper?: boolean` (default `false` — renders `>= 32px` desktop / `>= 44dp/vp/pt` mobile `-1天` / `+1天` step buttons flanking the date trigger; NEVER 18px tiny buttons!). |
| 10 | `LD-SLIDER` | **Discrete tick marks + Edge labels + Live preview slot**: Add `showTicks?: boolean` (default `true`, subtle dot markers along track for each step), `startLabel?: string`, `endLabel?: string` (e.g. `"小"` / `"大"` or `"A-"` / `"A+"` flanking the track), and `previewContent?: (previewValue: number) => slot` (renders live preview sentence/card above or below the slider reacting immediately to `dragValue` before commit!). |
| 11 | `LD-SETTING-EXPAND` | **Compose controlled expanded drift fix**: Add `expanded: Boolean? = null` and `onExpandedChange: ((Boolean) -> Unit)? = null` on Compose `LindoExpandableSettingRow` (keeping `initialExpanded: Boolean = false` for uncontrolled mode). Verify controlled `expanded`/`onExpandedChange` works cleanly across all 4 platforms (Web already has it; verify Harmony `@Prop expanded` / `onExpandedChange` + iOS `expanded: Binding<Bool>?` or `expanded: Bool?` + `onExpandedChange`). |
| 12 | `LD-SETTING-SWITCH` | **Inline status note + Animated info disclosure + 44dp InfoCircle**: Add `inlineStatusNote?: string` (single-line muted/accent badge rendered inline beside title or subtitle — keeps `statusNote` working), animate `info` disclosure (`AnimatedVisibility` on Compose respecting `reduceMotion`, smooth transition respecting `reduceMotion` on Web/Harmony/iOS). Verify Android Compose `InfoCircle` hit target stays `>= 44.dp × 44.dp` (already fixed in `LindoSettingsRows.kt`, preserve!). |
| 13 | `LD-SETTING-ACTION` | **Badge + Update dot + Highlighted value**: Add `badgeText?: string` (e.g. `"BETA"`, rendered via `LindoBadge(tone="accent")`), `dot?: boolean` (default `false` — shows subtle gold/accent 7px update dot before trailing chevron/value), `highlightValue?: boolean` (default `false` — tints `value` with `accent` instead of `inkTertiary`), `valueColor?: string/Color` (optional semantic color override). |
| 14 | `LD-TABS` | **Fixed badge slot width + Pill count + Icon-only / Custom tab slot + Edge fade + Compose `leading`/`ariaLabel`**: Add `badgeStyle?: "text" \| "pill"` (default `"text"`), `reserveBadgeWidth?: boolean` (default `false` — reserves stable min-width for badge slot so clearing unread counts never jitters tab labels horizontally), `showOverflowFade?: boolean` (default `true` — subtle edge gradient mask when scrollable tabs overflow), `iconOnly?: boolean` (on item or tabs, requiring accessible label for emoji-category icon tabs), optional `tabContent` custom renderer. **Drift fix**: add `leading: (@Composable () -> Unit)? = null` and `ariaLabel: String = "频道切换"` on Compose `LindoTabs` (and verify Harmony/iOS parity). |
| 15 | `LD-SPLIT` | **Draggable resize sash + Collapsible panes**: Add `resizable?: boolean` (default `false`), `minListWidth?: number` (default `260`), `maxListWidth?: number` (default `520`), `defaultListWidth?: number` (default `340`), `onListWidthChange?: (nextWidth: number) => void` (draggable divider with `28px/dp` hit-target sash + double-click resets to `defaultListWidth`; zero permanent `transform`/`contain` on panes!). Add `railCollapsed?: boolean`, `onRailCollapsedChange?: (collapsed: boolean) => void`, `listCollapsed?: boolean`, `onListCollapsedChange?: (collapsed: boolean) => void`. |
| 16 | `LD-LOAD-FAILURE` | **True horizontal `inline` row variant + Dual actions**: Add `variant?: "panel" \| "inline"` (default `"panel"`; `"inline"` renders a compact single-row horizontal strip `[AlertTriangle] [title + optional description] [actions]` instead of a centered vertical column!) and `secondaryActionLabel?: string` + `onSecondaryAction?: () => void` (alongside existing `secondaryAction` slot). |
| 17 | `LD-FLOOR-BAR` | **Compose `extraActions` drift fix + Reaction picker trigger + Custom reaction glyph + Copy menu slot + Compact size**: Add `size?: "default" \| "compact"` (default `"default"`; `"compact"` = `26px` desktop / compact visual row for nested child replies while keeping `>= 44` mobile touch targets), `onOpenReactionPicker?: () => void` (renders subtle `+` / `Smile` trigger button beside reactions), `reactionGlyphContent?: (reaction) => slot` (for custom Discourse emoji images), `copyMenuSlot?: slot` (optional copy format popover trigger replacing plain `onCopy` icon when passed). **Drift fix**: add missing `extraActions: (@Composable RowScope.() -> Unit)? = null` on Compose `LindoFloorActionBar` (and verify Harmony/iOS parity). |
| 18 | `LD-TOPIC-ROW` | **Compose category/tag click drift fix + `readDimmed` + Bookmark/Watch slot**: Add `readDimmed?: boolean` (default `false` — subtly lowers title ink from `inkPrimary` to `inkSecondary` for already-read topics, distinct from `unread` background tint!), `bookmarked?: boolean` (shows subtle bookmark indicator), `watchingLevel?: "normal" \| "tracking" \| "watching" \| "muted"` or `statusSlot?: slot` (compact bookmark/watch indicator). **Drift fix**: add `onSelectCategory: (() -> Unit)? = null` and `onSelectTag: ((String) -> Unit)? = null` on Compose `LindoTopicRow` (and verify Harmony/iOS parity). |
| 19 | `LD-INPUT` / `LD-TEXTAREA` | **CJK baseline alignment + Cursor insertion + Compose `onQuickSubmit` drift fix**: On `LindoInput` & `LindoTextArea`, ensure CJK placeholder and text align cleanly on `FirstBaseline` / vertical center (`includeFontPadding = false` / `lineHeight` alignment on Compose). On Compose `LindoInput` & `LindoTextArea`, add `TextFieldValue` overload (or `value: TextFieldValue, onValueChange: (TextFieldValue) -> Unit`) so editors can insert markdown/emoji at cursor selection cleanly. **Drift fix**: add `onQuickSubmit: ((String) -> Unit)? = null` (triggered on `Ctrl+Enter` / `Cmd+Enter` via `onPreviewKeyEvent`, IME-safe) on Compose `LindoTextArea` (and verify Harmony/iOS parity). |
| 20 | `LD-METRIC-STRIP` | **Multi-item wrap / horizontal scroll mode**: Add `layout?: "inline" \| "cells" \| "wrap-grid" \| "scroll"` (default `"cells"`). `"wrap-grid"` uses `columns` (default auto-fit `min 88px/dp`, max `3` or `4` per row) so `6–8` metrics wrap cleanly into 2 neat rows on narrow viewports without squashing labels; `"scroll"` renders a horizontal scroll strip with `minWidth >= 76px/dp` per cell. |
| 21 | `LD-BADGE` / `LD-CHIP` | **Chip leading dot + Badge `99+` & merged a11y**: On `LindoChip`, add `dotColor?: string` (`Color?` on Compose/iOS) to render a crisp 6px leading color dot (e.g. category/status dot) before label. On `LindoBadge`, guarantee `count > 99` formats as `"99+"` consistently on all 4 platforms (`maxCount?: number` default `99`), and apply merged accessibility label (`"${count} 条未读"` / `"信任等级 Lv.${level}"` / `"未读"`) so screen readers never read raw digits without context. |
| 22 | `LD-SECTION` | **Compact density variant**: Add `density?: "default" \| "compact"` (default `"default"`; `"compact"` reduces top/bottom padding to `pt-2.5 pb-1` / `10/4dp` with `caption`/`meta` uppercase/muted styling, absorbing `AccountSection` / `LinDoGroupHeader`). Keep existing `size?: "compact" \| "title"` backwards-compatible. |
| 23 | `LD-STATUS-BANNER` | **Compose `action` slot drift fix**: Add `action: (@Composable () -> Unit)? = null` on Compose `LindoStatusBanner` (overrides string `actionLabel`/`onAction` when provided, matching Web `action?: React.ReactNode`). Verify Harmony (`hasActionSlot` + `@BuilderParam actionSlot`) and iOS (`action` ViewBuilder overload) parity. |
| 24 | `LD-EMPTY` | **Compose `illustration` slot drift fix**: Add `illustration: (@Composable () -> Unit)? = null` on Compose `LindoEmptyState` (takes precedence over `icon` when provided, allowing app layer to inject static mascot illustrations without coupling `lindo-ui`). Verify Harmony (`hasIllustration` + `@BuilderParam illustrationSlot`) and iOS (`illustration` ViewBuilder overload) parity. |
| 25 | `LD-APP-ICON-TILE` | **Dual-layer artwork + Hide-mascot + System-dark preview**: Add `baseImageUrl?: string`, `expressionImageUrl?: string` (renders dual-layer stacked artwork when provided, with `artwork` slot still taking highest priority), `respectHideMascot?: boolean` (default `false` — when `true`, suppresses `expressionImageUrl` overlay and shows clean base/brand mark), `systemDark?: boolean` (optional override for previewing dark/light variant independent of current theme). |

---

## 3. Six New P0 Components (`v0.2` — Registry 62 → 68)

> Every P0 component below MUST be implemented in all 4 packages at the exact `sourcePath`, exported from the package root (`index.ts`, `Index.ets`, public Kotlin/Swift module), and covered by unit/UI tests.

### P0-1. `LD-PROGRESS` — `LindoProgressBar` (`L1-Primitives`)
- **Paths**:
  - Web: `packages/web-react/src/primitives/LindoProgressBar.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/primitives/LindoProgressBar.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/primitives/LindoProgressBar.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Primitives/LindoProgressBar.swift`
- **Purpose**: Unified determinate (`0..1`) & indeterminate (`null`/`undefined`) linear progress bar for updates, uploads, poll bars, and webview/sync progress.
- **Tone Enum**: `"accent" | "success" | "warning" | "danger" | "neutral"` (Compose `LindoProgressTone`, Harmony union, iOS `LindoProgressTone: String, Sendable, Equatable`). Default `"accent"`.
- **Props**:
  - `progress?: number | null` (clamped `[0, 1]` when finite number; `null`/`undefined` = indeterminate mode; Harmony: `@Prop progress: number = -1` where `< 0` means indeterminate, `[0, 1]` clamped determinate!)
  - `height?: number` (default `4` px/dp/vp/pt; Harmony `barHeight: number = 4`)
  - `tone?: LindoProgressTone` (default `"accent"`)
  - `label?: string` (optional leading text above bar; also serves as accessible label)
  - `showPercent?: boolean` (default `false`; when `true` and determinate, displays `Math.round(clamped * 100)%` with `tabular-nums` right-aligned)
  - `animated?: boolean` (indeterminate sweep & smooth width transition; respects `reduceMotion`!)
  - `testId` / `testTag` / `accessibilityId`
- **Visual & A11y**:
  - Track: `subtleSurface` (or `tonalPill`), radius `pill` (or `none` in lightweight mode). Fill: `accent` / `success` / `warning` / `danger` / `inkSecondary`.
  - A11y: Web `role="progressbar"`, `aria-valuemin={0}`, `aria-valuemax={100}`, `aria-valuenow` (omitted when indeterminate), `aria-label={label ?? "进度"}`; Compose `progressBarRangeInfo`; Harmony `.accessibilityText(...)`; iOS `.accessibilityValue("\(pct)%")` or `"进行中"`.
  - Web MUST NOT import `LINDO_ICONS`. Harmony indeterminate animation MUST use `LindoSharedMotionTicker` (or static accent segment when `reduceMotion` is true — ZERO per-instance `setInterval`).

### P0-2. `LD-FORMAT-TOOLBAR` — `LindoFormatToolbar` (`L2-Forms`)
- **Paths**:
  - Web: `packages/web-react/src/forms/LindoFormatToolbar.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/forms/LindoFormatToolbar.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/forms/LindoFormatToolbar.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Forms/LindoFormatToolbar.swift`
- **Purpose**: Pure data-driven formatting toolbar consolidating 5 duplicate composer/chat toolbars across Android, Desktop, and Harmony. Zero BBCode/Markdown/Discourse logic inside.
- **Data Model (`LindoFormatAction`)**:
  - `id: string`
  - `label: string` (accessible label + tooltip)
  - `icon: LindoIconName` (`ImageVector` or icon name on Compose, `string` on Harmony/iOS)
  - `shortcut?: string` (optional desktop tooltip hint, e.g. `"⌘B"`)
  - `disabled?: boolean` (Harmony `isDisabled?: boolean`)
  - `dividerAfter?: boolean` (renders subtle vertical hairline divider after this action)
  - `row?: 1 | 2` (optional row hint when `layout === "two-row"`)
- **Props**:
  - `items: readonly LindoFormatAction[]`
  - `onAction: (id: string) => void`
  - `layout?: "scroll-row" | "two-row"` (default `"scroll-row"`; `"two-row"` splits by `item.row === 2` or balanced wrap)
  - `activeIds?: readonly string[]` (`Set<String>` on Compose/iOS, `string[]` on Web/Harmony; active items highlight with `activeChipBg` + `activeChipFg`)
  - `canUndo?: boolean`, `onUndo?: () => void`, `canRedo?: boolean`, `onRedo?: () => void` (renders optional Undo/Redo pair at start when `onUndo` or `onRedo` is provided)
  - `trailing?: slot` (optional trailing slot, e.g. preview toggle or send/collapse action)
  - `ariaLabel?: string` (default `"格式工具栏"`)
  - `testId` / `testTag` / `accessibilityId`
- **Visual & A11y**:
  - Web `role="toolbar"`, roving/tab focusable buttons with `aria-pressed={active}` and `aria-label={item.label}`, `min-w-[32px] min-h-[32px]` desktop + `.lindo-touch-target` (`>= 44px` on coarse pointer).
  - Mobile (`compose`, `harmony`, `ios`): EVERY action button MUST have `>= 44×44` hit target! Zero negative-x `responseRegion` on Harmony (use clean `minWidth: 44, minHeight: 44` containers!).

### P0-3. `LD-UPLOAD-STATUS` — `LindoUploadStatusBar` (`L4-Overlays`) — Direct Fix for `LD-212`
- **Paths**:
  - Web: `packages/web-react/src/overlays/LindoUploadStatusBar.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/overlays/LindoUploadStatusBar.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/overlays/LindoUploadStatusBar.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Overlays/LindoUploadStatusBar.swift`
- **Purpose**: Unified inline upload status strip giving explicit visual feedback for pending, uploading, failed (with one-tap retry & dismiss — fixes `LD-212`), and needs-verification uploads across Composer and Chat.
- **Status Enum (`LindoUploadStatus`)**: `"pending" | "uploading" | "failed" | "needsVerify"` (`PENDING`, `UPLOADING`, `FAILED`, `NEEDS_VERIFY` on Compose; `.pending`, `.uploading`, `.failed`, `.needsVerify` on iOS).
- **Props**:
  - `status: LindoUploadStatus`
  - `fileName: string`
  - `progress?: number | null` (`0..1` when uploading; `null`/`undefined` or `< 0` on Harmony = indeterminate `LindoProgressBar`)
  - `errorText?: string` (shown when `status === "failed"` or `"needsVerify"`)
  - `thumbnailUrl?: string` (optional 32×32 rounded-xs preview thumbnail; plus optional `thumbnailSlot` on Web/Compose/iOS)
  - `count?: number` (optional batch count badge when `> 1`, e.g. `"共 3 项"`, `tabular-nums`)
  - `retryLabel?: string` (default `"重试"`, or `"去验证"` when `status === "needsVerify"`)
  - `onRetry?: () => void` (shown in `failed` and `needsVerify` states)
  - `onCancel?: () => void` (shown in `pending` and `uploading` states)
  - `onDismiss?: () => void` (shown in `failed` and `needsVerify` states to clear strip without manual markdown editing)
  - `testId` / `testTag` / `accessibilityId`
- **HARD REDLINE #4 Invariant (`needsVerify`)**:
  - `status === "needsVerify"` MUST render neutral `verifyBg` + `hairline` border + `ShieldCheck` icon tinted `verifyTint` + `tonal` CTA button — **NEVER `danger`/`dangerBg` and NEVER brand-accent `primary`**!
  - `status === "failed"` renders `dangerBg` + `dangerBorder` + `AlertTriangle` (`danger`) + `errorText` + `onRetry` (`tonal`) + `onDismiss` (`Close` icon button).
  - `status === "uploading"` renders `subtleSurface` + `hairline` + `fileName` + `LindoProgressBar(progress)` + `onCancel`.
  - `status === "pending"` renders `subtleSurface` + `hairline` + `LindoSpinner(size=14)` + `fileName` + `onCancel`.
  - Web MUST use `LindoIconSvg` + per-icon specs (zero `LINDO_ICONS` import!). Mobile buttons MUST be `>= 44×44`.

### P0-4. `LD-FULLSCREEN-PAGE` — `LindoFullScreenPage` (`L3-Layout`)
- **Paths**:
  - Web: `packages/web-react/src/layout/LindoFullScreenPage.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/layout/LindoFullScreenPage.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/layout/LindoFullScreenPage.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Layout/LindoFullScreenPage.swift`
- **Purpose**: Canonical full-screen sub-page shell unifying safe-area insets, back navigation, top bar, IME/keyboard avoidance, and scrollable/fixed body layout across mobile (23x Android + Harmony overlays + iOS `NavigationStack`) and responsive Web drawers/views.
- **Props**:
  - `title?: string` (renders built-in `LindoPageTopBar` when `topBar` slot is not overridden and `title`/`onBack`/`topBarTrailing` is set)
  - `subtitle?: string`
  - `onBack?: () => void`
  - `backLabel?: string` (default `"返回"`)
  - `topBar?: slot` (optional custom top bar replacing built-in `LindoPageTopBar`)
  - `topBarTrailing?: slot` (passed to built-in `LindoPageTopBar` when `topBar` is not overridden)
  - `footer?: slot` (optional sticky bottom bar with bottom safe-area + IME padding)
  - `containerColor?: string / Color` (defaults to `canvas`; supports `groupedCanvas`)
  - `imePadding?: boolean` (default `true` — Compose `Modifier.imePadding()`, Harmony keyboard/safe-area inset handling, iOS `.ignoresSafeArea(.keyboard, edges: [])` / standard safe area, Web `env(safe-area-inset-bottom)`)
  - `showTopBarDivider?: boolean` (default `true`)
  - `testId` / `testTag` / `accessibilityId`
  - `children` / `content`
- **Behavioral Invariants**:
  - Compose: handles system bars (`statusBarsPadding()`, `navigationBarsPadding()`), optional `imePadding()`, and exposes `onBack` to `LindoPageTopBar` (note: keep `commonMain` 100% KMP-pure — do NOT import Android-only `BackHandler` in `commonMain`; callers may attach platform back interception outside or via an optional hook).
  - Web: NEVER leaves `transform` or `contain: layout|paint` on the page container (protects fixed portals!).

### P0-5. `LD-BOTTOM-NAV` — `LindoBottomNavBar` (`L3-Layout`)
- **Paths**:
  - Web: `packages/web-react/src/layout/LindoBottomNavBar.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/layout/LindoBottomNavBar.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/layout/LindoBottomNavBar.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Layout/LindoBottomNavBar.swift`
- **Purpose**: Unified mobile bottom navigation bar (`<= 5` primary destinations + optional center action button + dot/count badges + automatic lightweight flat fallback).
- **Data Model (`LindoBottomNavItem`)**:
  - `key: string`
  - `label: string`
  - `icon: LindoIconName` (`ImageVector`/name on Compose, `string` on Harmony/iOS)
  - `selectedIcon?: LindoIconName` (optional filled variant when active, e.g. `Home` / `HomeSelected`)
  - `badgeCount?: number` (`> 0` renders `LindoBadge(kind="count")` with `99+` cap)
  - `badgeDot?: boolean` (when `true` and no `badgeCount > 0`, renders `LindoBadge(kind="dot")`)
  - `disabled?: boolean` (Harmony `isDisabled?: boolean`)
- **Center Action Model (`LindoBottomNavCenterAction`)**:
  - `label: string`
  - `icon: LindoIconName` (default `"Plus"`)
  - `onAction: () => void`
- **Props**:
  - `items: readonly LindoBottomNavItem[]` (enforces max 5 destinations: `.slice(0, 5)` / `.take(5)`)
  - `activeKey: string`
  - `onSelect: (key: string) => void`
  - `centerAction?: LindoBottomNavCenterAction` (optional prominent center action slot, e.g. compose button)
  - `lightweightFlat?: boolean` (default `false` — when `true` OR `palette.isLightweight === true`, renders full-width flat `navBarSurface` + top hairline bar with zero blur; otherwise composes `LindoFloatingGlassBar` with active capsule indicator respecting `reduceMotion`)
  - `ariaLabel?: string` (default `"主导航"`)
  - `testId` / `testTag` / `accessibilityId`
- **HARD REDLINE #6 Invariant**:
  - `LindoBottomNavBar` MUST compose `LindoFloatingGlassBar` for its floating glass mode and **NEVER** call raw `backdrop-blur` / `.blur()` / `BlurStyle.*` / `.ultraThinMaterial` directly in `LindoBottomNavBar.*`!
  - Every tab item MUST have `>= 44×44` hit target, `aria-current="page"` / `Role.Tab` / `AccessibilityRoleType.TAB` semantics, and single-line truncated label.

### P0-6. `LD-USER-LOCKUP` — `LindoUserIdentityLockup` (`L5-Patterns`) — Direct Fix for `LD-222`
- **Paths**:
  - Web: `packages/web-react/src/patterns/LindoUserIdentityLockup.tsx`
  - Compose: `packages/compose/src/commonMain/kotlin/do_/linux/lindoui/patterns/LindoUserIdentityLockup.kt`
  - Harmony: `packages/harmony-arkui/src/main/ets/patterns/LindoUserIdentityLockup.ets`
  - iOS: `packages/ios-swiftui/Sources/LindoUI/Patterns/LindoUserIdentityLockup.swift`
- **Purpose**: Unified user identity header lockup (Account settings, Composer header, Profile hero, PublicUserCard) that eliminates `@handle` truncation on narrow viewports (**fixes `LD-222`**).
- **Variant Enum (`LindoUserLockupVariant`)**: `"hero" | "compact" | "inline"` (default `"compact"`).
  - `"hero"`: `xl` (`56px`) avatar + title-weight `displayName` + full-priority wrapped `@username` handle row + `trustLevel` + `titleTag` + optional `actions` row.
  - `"compact"`: `lg` (`44px`) avatar + heading/body `displayName` + wrapped `@username` + `trustLevel` + `titleTag` + trailing `actions`.
  - `"inline"`: `sm` (`28px`) avatar + concise horizontal/wrapping identity strip for headers and mention rows.
- **Props**:
  - `displayName: string`
  - `username: string` (normalized to render `@username` without double `@@`)
  - `avatarSrc?: string` (`avatarContent` slot on Compose/Harmony/iOS where image loading is host-injected, plus `LindoAvatar` fallback)
  - `avatarFlair?: LindoAvatarFlair`
  - `primaryGroupName?: string`
  - `trustLevel?: number` (renders `LindoBadge(kind="trustLevel")` when `>= 0`)
  - `titleTag?: string` (renders `LindoUserTitleTag`)
  - `merchantGroupTitle?: boolean` (default `false`, forwarded to `LindoUserTitleTag`)
  - `variant?: LindoUserLockupVariant` (default `"compact"`)
  - `copyableHandle?: boolean` (default `false` — tapping `@username` copies handle with transient `Check` feedback & triggers `onCopyHandle?(handle)`)
  - `onCopyHandle?: (handle: string) => void`
  - `onClick?: () => void` (whole-lockup tap when not conflicting with `copyableHandle` / `actions` — NEVER nested interactive buttons!)
  - `actions?: slot` (optional trailing/bottom action buttons)
  - `testId` / `testTag` / `accessibilityId`
- **Anti-Truncation Invariant (`LD-222`)**:
  - The handle + trust level + title tag line MUST use wrapping flow layout (`flex-wrap` on Web, `FlowRow` on Compose, `Flex({ wrap: FlexWrap.Wrap })` on Harmony, wrapping `Layout` / `VStack` fallback on iOS) where `@username` is given full priority (`shrink-0` / untruncated up to full container width with `break-all` only if exceeding container width) so `Lv.N` and `titleTag` wrap cleanly onto the next line instead of crushing `@Cornfield6...`!

---

## 4. Shared Web Rich-Content CSS Contract (`packages/web-react/src/styles/lindo-rich-content.css`)

- **File**: `packages/web-react/src/styles/lindo-rich-content.css`
- **Exports**:
  - Expose `"./rich-content.css": "./src/styles/lindo-rich-content.css"` in `packages/web-react/package.json` `exports` (keep `./styles.css` untouched & small; consumers import `@lindo/ui-react/rich-content.css` when rendering rich HTML posts).
- **Root Scoping**: Scope all rules under `.lindo-rich-content` (and support `.lindo-cooked` alias selector so Desktop `app.css` can migrate cleanly without breaking existing markup).
- **Redline #3 Token Purity**: MUST use ONLY `--lindo-*` tokens (`--lindo-canvas`, `--lindo-subtle-surface`, `--lindo-card-surface`, `--lindo-tonal-pill`, `--lindo-ink-primary`, `--lindo-ink-body`, `--lindo-ink-secondary`, `--lindo-ink-tertiary`, `--lindo-hairline`, `--lindo-hairline-soft`, `--lindo-accent`, `--lindo-active-chip-fg`, `--lindo-publish-fg`, `--lindo-info`, `--lindo-info-bg`, `--lindo-success`, `--lindo-success-bg`, `--lindo-warning`, `--lindo-warning-bg`, `--lindo-danger`, `--lindo-danger-bg`, `--lindo-radius-xs/sm`, `--lindo-hairline-width`, `--lindo-font-mono`, `--lindo-hover-overlay`) and `color-mix(in srgb, ...)` — **ZERO banned hardcoded hexes (`#1E222B`, `#0EA5E9`, `#EF4444`) and ZERO `var(--on-accent)`**!
- **Required Class Families (ported & token-normalized from `desktop-tauri/src/styles/app.css:1538-2311`)**:
  1. Quote expand control: `.lindo-quote-expand-btn`, `.lindo-quote-expand-icon` (with `[aria-expanded="true"]` rotation + `[data-lindo-reduce-motion="true"]` disable).
  2. Callout cards (6 tones): `.lindo-callout`, `.lindo-callout-note` (default/info), `.lindo-callout-tip` (success), `.lindo-callout-success`, `.lindo-callout-warning`, `.lindo-callout-danger`, `.lindo-callout-example` (accent/violet semantic), `.lindo-callout-title`, `.lindo-callout-title-text`, `.lindo-callout-icon`, `.lindo-callout-chevron`, `.lindo-callout-body`.
  3. Horizontal scrollable tables: `.lindo-table-wrap` (and `.md-table` alias), `table`, `th`, `td` with `0.5px` (`var(--lindo-hairline-width)`) grid, `min-width: max-content`, `var(--lindo-subtle-surface)` header fill.
  4. In-topic find highlights: `mark.lindo-find-hit`, `mark.lindo-find-hit.is-active`.
  5. Revision HTML diff: `.lindo-diff-body ins`, `.lindo-diff-body del` (light & dark semantic success/danger tinting).
  6. Task lists: `ul.lindo-task-list`, `li.lindo-task-item`, `.lindo-task-box`, `.lindo-task-box.is-checked`.
  7. Preview poll cards: `.lindo-preview-poll`, `.lindo-preview-poll-head`, `.lindo-preview-poll-badge`, `.lindo-preview-poll-list`, `.lindo-preview-poll-opt`, `.lindo-preview-poll-mark`, `.lindo-preview-poll-mark.is-multi`, `.lindo-preview-poll-empty`.
  8. Lightweight density overrides: `[data-lindo-density="lightweight"]` converges radii cleanly via `--lindo-radius-sm` / `--lindo-radius-xs`.

---

## 5. Registry Update & Verification Sequencing

1. **Exact 6 New Registry Entries (to be appended to `specs/component-registry.json` by `ssot-spec` as soon as all 4 authors finish Wave 1, bringing count `62 → 68`)**:
   - `LD-PROGRESS` (`ProgressBar`, `L1-Primitives`, `LindoProgressBar`)
   - `LD-FORMAT-TOOLBAR` (`FormatToolbar`, `L2-Forms`, `LindoFormatToolbar`)
   - `LD-UPLOAD-STATUS` (`UploadStatusBar`, `L4-Overlays`, `LindoUploadStatusBar`)
   - `LD-FULLSCREEN-PAGE` (`FullScreenPage`, `L3-Layout`, `LindoFullScreenPage`)
   - `LD-BOTTOM-NAV` (`BottomNavBar`, `L3-Layout`, `LindoBottomNavBar`)
   - `LD-USER-LOCKUP` (`UserIdentityLockup`, `L5-Patterns`, `LindoUserIdentityLockup`)
2. **Test Sequencing Note for `@harmony`**:
   - In `packages/harmony-arkui/tests/harmony-arkui.test.mjs`, update the `Index.ets` export test so it asserts `registry.components.length >= 62` AND explicitly verifies all 6 new Wave 1 symbols (`LindoProgressBar`, `LindoFormatToolbar`, `LindoUploadStatusBar`, `LindoFullScreenPage`, `LindoBottomNavBar`, `LindoUserIdentityLockup`) plus `LindoExternalLinkTier` are exported in `Index.ets`. That way `npm run test:harmony` passes cleanly BOTH before and after `ssot-spec` updates `component-registry.json` from `62` to `68`!
3. **Final Wave 1 SSOT Sign-off** (by `ssot-spec` once `@web-react`, `@compose`, `@harmony`, `@ios` finish):
   - Add 6 P0 entries to `specs/component-registry.json` → run `node tooling/enrich-registry.mjs`
   - Run full `check-design-guard.mjs` (with new cross-platform symbol/prop-drift + anti-R1–R5 rules) + `npm run test:ssot` + `node tooling/validate-schema.mjs && npm run verify:ssot`
   - Hand off to `@verifier-web-ssot`.
