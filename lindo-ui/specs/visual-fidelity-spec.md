# Lindo UI — Visual Fidelity Alignment & 6-Round RC Polish Spec (`v0.4.0`)

> **Status**: **FROZEN** for Phase 3 parallel implementation across `@web-react`, `@compose`, `@harmony`, and `@ios`.  
> **Audit Inputs**: Phase 1 Web Visual Fidelity Audit (`#70`, vs `desktop-tauri/src/`) + Phase 1 Native Visual Fidelity Audit (`#71`, vs `composeApp/` & `harmony-app/`).  
> **Token Updates Already Compiled (`npm run tokens:build`)**:
> - `tokens/palette.tokens.json`: `lightweight.dark.inkTertiary` bumped `#7D8492` → `#7E8593` (`4.557:1` WCAG AA on `#1A1D22`).
> - `onDarkInk` (`#F8FAFC`) & `onLightInk` (`#111827`) exported to **all 4 platforms**:
>   - Web CSS: `--lindo-on-dark-ink`, `--lindo-on-light-ink`
>   - Web TS: `LINDO_ON_DARK_INK`, `LINDO_ON_LIGHT_INK`
>   - Compose Kotlin: `LindoTokens.OnDarkInk`, `LindoTokens.OnLightInk`
>   - Harmony ArkTS: `LindoTokens.ON_DARK_INK`, `LindoTokens.ON_LIGHT_INK` (**`@harmony`: re-export `LindoTokens` in `packages/harmony-arkui/Index.ets`**)
>   - SwiftUI: `LindoTokens.onDarkInk`, `LindoTokens.onLightInk`

---

## 0. Global CSS Scrollbar Contract (Web React + Playground — Fixes 22 Containers)

Real Lindo (`desktop-tauri/src/styles/app.css:674-697`) never exposes raw browser scrollbars on rails, tab strips, or panels.

- **Add to `packages/web-react/src/styles/lindo-ui.css`**:
  - `.lindo-no-scrollbar, .no-scrollbar`: `scrollbar-width: none; -ms-overflow-style: none;` and `::-webkit-scrollbar { display: none !important; width: 0; height: 0; }`.
  - `.lindo-scroll`: `scrollbar-width: thin; scrollbar-color: color-mix(in srgb, var(--lindo-ink-tertiary) 22%, transparent) transparent;` + `::-webkit-scrollbar { width: 5px; height: 5px; }`, transparent track, `border-radius: 999px` thumb at `22%` `ink-tertiary` (`38%` on hover).
- **Apply consistently**:
  - `.lindo-no-scrollbar` on all horizontal strips & icon rails: `LindoSideRail`, `LindoOpenTabsBar`, `LindoNavigation` tabs, `LindoFormatToolbar`, `LindoEmojiPicker` group tabs, `LindoSuggestionStrip` horizontal strip, `LindoTopicMapStrip`, `LindoReactionPicker`.
  - `.lindo-scroll` on vertical scroll surfaces: `LindoModalShell`, `LindoBottomSheet`, `LindoFullScreenPage`, `LindoEmojiPicker` grid, `LindoSuggestionStrip` list, `LindoTocPanel`, `LindoDataTable`, `LindoRevisionDiffView`, `LindoPageChrome` reorderable list, and `playground/src/App.tsx` sidebar (`<aside>`).

---

## 1. Tier-1 Structural Visual Fidelity Alignments (MUST Implement 1:1 on All 4 Platforms)

### V1. `LindoSideRail` (`LD-SIDE-RAIL`) — Restore Real Lindo `72px` Vertical Stacked Icon Rail
- **Reference**: `desktop-tauri/src/components/SideRail.tsx:161-363`, `app.css:580-615`.
- **Cross-Platform New Optional Props (Backwards-Compatible)**:
  - **Layout Mode Enum (`LindoSideRailLayout`)**:
    - Web: `layout?: "rail" | "sidebar"` (default **`"rail"`**)
    - Compose: `enum class LindoSideRailLayout { RAIL, SIDEBAR }`, `layout: LindoSideRailLayout = LindoSideRailLayout.RAIL`
    - Harmony: `export type LindoSideRailLayout = 'rail' | 'sidebar'`, `@Prop layout: LindoSideRailLayout = 'rail'`
    - iOS: `public enum LindoSideRailLayout: String, Sendable, Equatable { case rail, sidebar }`, `layout: LindoSideRailLayout = .rail`
  - **Optional Circular Primary Action Slot** (mirrors `LindoBottomNavBar.centerAction`, renders Lindo's circular `+` publish button):
    - Web: `primaryAction?: { readonly label: string; readonly icon?: LindoIconName; readonly onClick: () => void; readonly testId?: string }` (default icon `"Plus"`)
    - Compose: `@Immutable data class LindoSideRailPrimaryAction(val label: String, val icon: ImageVector = LindoIcons.Plus, val onClick: () -> Unit, val testTag: String? = null)`, `primaryAction: LindoSideRailPrimaryAction? = null`
    - Harmony: `@Prop hasPrimaryAction: boolean = false`, `@Prop primaryActionLabel: string = '发布'`, `@Prop primaryActionIcon: string = 'Plus'`, `onPrimaryAction?: () => void = undefined`
    - iOS: `public struct LindoSideRailPrimaryAction: Sendable, Equatable` (`label`, `iconName = "Plus"`, `accessibilityId`) + `onPrimaryAction: (() -> Void)? = nil`
- **Default `"rail"` Visual Geometry (All 4 Platforms)**:
  - Rail width: **`72px / 72dp / 72vp`** (`76pt` on macOS SwiftUI); `navBarSurface` + trailing `0.5` `hairline`; zero native scrollbar (`.lindo-no-scrollbar` on Web).
  - Each tab row: full rail width × `52` height (`minHeight >= 44` hit target), centered vertically stacked tile **`54 × 46`**, radius **`11`** (`8` in lightweight mode).
  - **Active indicator**:
    - Flush left-edge vertical bar: **`3 × 22`**, right corners rounded pill, fill `accent`, subtle soft glow `0 0 8px color-mix(in srgb, accent 42%, transparent)` (disabled in lightweight mode).
    - Active tile fill: **`accent @ 9%`** over transparent (`selectedRowBg` in lightweight mode); **NOT** solid `activeChipBg` full-width bar.
  - Icon (`19.5–20` inside `26×22` box) + stacked label (`10.5`, `font-medium`, single-line): `accent` when active, `inkSecondary` (`0.84–0.86` opacity) when inactive.
  - **Unread count badge (UNIFIED across `LindoSideRail` & `LindoBottomNavBar`)**: top-right overlay pill (`minWidth: 15, height: 15`, `px: 4`, pill radius, `9` bold `tabular-nums`), fill **`semantic.unreadDot`** (`#D92D3F` light / `#EF4444` dark) + text **`onDarkInk`** (`#F8FAFC`). Unread dot (when `badgeDot && !badgeCount`): `7 × 7` circle in `accent`.
  - **Circular primary action** (when provided): `54`-wide stacked container with `36 × 36` circle (`tonalPill`, `0.5 hairline`, `accent` `18` `Plus` icon) + `4` gap + `10.5` `inkSecondary` label.
  - Short hairline divider (`w: 20, h: 0.5`, `hairline`) before footer utility icons (`36×36` circular buttons; `44×44` hit target on mobile).
- **Opt-In `"sidebar"` Mode**: Preserves existing `188–200` horizontal expanded sidebar + `collapsed` narrow rail behavior for hosts that explicitly want a wide sidebar.

### V2. `LindoBottomNavBar` (`LD-BOTTOM-NAV`) — Real Lindo Floating Glass Capsule & `去底色块` Center Action
- **Reference**: `composeApp/.../DesktopNavigationBars.kt:231-470`, `harmony-app/.../FloatingBottomNav.ets:57-495`.
- **Standard Floating Glass Capsule**:
  - `maxWidth: 432`, outer horizontal margin **`24`** (was `16`), inner padding `4–5`, `radius.pill` capsule hosted via `LindoFloatingGlassBar`.
  - **Shared Spring Sliding Selection Pill**: single animated active pill sliding smoothly between tabs (`animateDpAsState` spring on Compose, `springMotion` / animated offset on Harmony, `matchedGeometryEffect` on SwiftUI, smooth CSS transform/left transition on Web — instant when `reduceMotion`). Fill: subtle vertical translucent gradient (`accent @ 10% → 4.5%` dark; `activeChipBg @ 85% → 50%` light) + `0.6` top-lit hairline rim.
  - **Center Action (`去底色块` — CRITICAL)**: pure **`Plus` (`22`, `accent`) + bold `10.5` `accent` label** with **ZERO background pill/block**!
    - `@harmony`: REMOVE the heavy solid `publishBg` block behind center `+` in `LindoBottomNavBar.ets:187-196`!
    - `@compose`: RESTORE the center action's `10.5sp` bold `accent` label in `LindoBottomNavBar.kt:252-278`!
  - Tab typography & icon box: `34 × 26` icon container (`20` icon) + `10.5` label (`Medium` / `SemiBold` active).
  - **Unread badge**: unified crimson **`semantic.unreadDot`** (`#D92D3F` / `#EF4444`) + **`onDarkInk`** (`#F8FAFC`) `15` pill (`9` bold `tabular-nums`), plus `7` `accent` dot.
- **Lightweight Mode**: Full-width docked flat bar on **`canvas`** surface (not `navBarSurface`) + `0.5` top `hairline`, `0` radius (`RectangleShape`), no sliding pill.

### V3. `LindoOpenTabsBar` (`LD-OPEN-TABS`) — Real Lindo Pill Tabs & Hairline Close-All Pill
- **Reference**: `desktop-tauri/src/components/OpenTopicBar.tsx:114-155`, `app.css:2526-2585`.
- **Tab Geometry**:
  - Switch tabs from square `radius.xs` boxes to **`radius.pill`** (`0` in lightweight mode), `32` height desktop (`44` hit target on mobile with sleek `32–34` inner pill).
  - Active tab: `accent` text + **`accent @ 55%` border (`0.5–1`)** + soft **`accent @ 10–12%` background wash**.
  - **REMOVE bottom `2px / 2dp` underline bar** on Web (`LindoOpenTabsBar.tsx`) and Compose (`LindoOpenTabsBar.kt:237-241`).
- **Close-All Action**: Render `"关闭全部"` as a compact hairline pill (`subtleSurface` + `0.5 hairline` + `radius.pill`, `h-7` desktop / `44` mobile hit target, `inkSecondary` text) instead of bare ghost text.
- **Web Hygiene**: Use real `.lindo-no-scrollbar` on viewport track; render unread indicator text in `.sr-only` (never `aria-label` on a bare `<span>`).

### V4. `LindoFloatingEdgeFab` (`LD-EDGE-FAB`) + `LindoFloatingGlassBar` (`LD-GLASS-BAR`) — Crisp Circular Orb
- **Reference**: `desktop-tauri/src/components/FloatingRefreshButton.tsx:1-277`, `composeApp/.../FloatingRefreshButton.kt:132-329`.
- **`LindoFloatingGlassBar` Upgrade (All 4 Platforms)**:
  - Add optional **`compactPadding`** boolean (default `false`):
    - Web: `compactPadding?: boolean` (default `false`) → when `true`, removes default `px-2 py-1.5` padding (`p-0`).
    - Compose: `compactPadding: Boolean = false` → when `true`, `PaddingValues(0.dp)`; ALSO fix `LindoNavigation.kt:393` so `LindoFloatingGlassBar` uses `RectangleShape` when `palette.isLightweight` (was hardcoded `CircleShape`!).
    - Harmony: `@Prop compactPadding: boolean = false` → when `true`, `padding(0)`.
    - iOS: `compactPadding: Bool = false` → when `true`, `padding(0)`.
- **`LindoFloatingEdgeFab` Visual Geometry**:
  - Pass `compactPadding = true` to `LindoFloatingGlassBar` so the FAB renders as a **true crisp `44 × 44` circle** (`radius.pill`, `0` lightweight) — zero wide oval bloat!
  - `19` icon (`inkPrimary` idle / `accent` loading or hover), `0.65` hairline border (`accent @ 45%` on hover on Web), soft shadow, `scale(0.95–0.96)` while pressed/dragging, `cursor-grab` / `active:cursor-grabbing` on Web.

### V5. `LindoFloorScrubberRail` (`LD-FLOOR-SCRUBBER`) — Sleek Track + Unified 3-Segment Jump Pill
- **Reference**: `desktop-tauri/src/components/ReaderModeFeatures.tsx:1070-1230`, `composeApp/.../VerticalFloorScrubber.kt:46-151`, `TopicFloorNavigator.kt:207-445`, `harmony-app/.../TopicFloorNavigator.ets:58-246`.
- **Vertical Scrubber Rail**:
  - Keep vertical track compact (**`168–172`** height, `3–4` track width) — do **NOT** stack two `44`-tall chevron buttons directly above/below the vertical track!
  - Add **`accent @ 85%` filled progress segment** from top of track down to current thumb position.
  - Slim capsule thumb: **`8–10 × 22`**, `radius.pill`, `accent` fill while dragging (`inkSecondary`/`accent` idle) + subtle `0.5 cardSurface` rim.
  - Floating scrub bubble (`#preview / total`): `radius.pill`, `tabular-nums`, `accent` border while actively scrubbing.
- **Bottom Jump Capsule**:
  - When `showJumpEnds === true` (in `"pill"` or `"both"` variant), render Lindo's unified **3-segment floating glass pill**:
    `[ ↑ (jump to 1) | 0.5×18 hairline | cur / total 楼 | 0.5×18 hairline | ↓ (jump to total) ]`
    with `36–38` visual height on desktop (`44` touch target height on mobile, crisp single `LindoFloatingGlassBar` shell — zero double padding!).

### V6. `LindoPollCard` (`LD-POLL-CARD`) — Calm Single-Border Card, Proper Radio Dot & In-Row Fill
- **Reference**: `TopicReaderPane.tsx:8060-8320`, `PostRichContent.kt:1989-2088`, `PollCardView.ets:340-400`.
- **Surface Hierarchy**: Outer card uses **`subtleSurface`** (`radius.md`, `0.5 hairline`), option rows use **`cardSurface`** (`radius.sm`, softened hairline — eliminate heavy double-boxed border stack).
- **Compose Critical Fix (`LindoPollCard.kt:239`)**: Single-choice radio indicator MUST be **hollow `18dp` circle (`1.5dp accent` ring) + `8.5dp` solid `accent` inner dot** (1:1 with Harmony/iOS & real Lindo; checkmark reserved strictly for multi-choice checkboxes!).
- **In-Row Result Fill**: Render translucent progress fill **inside each option row behind text** (`accent @ 16–18%` for voted option, `inkTertiary @ 12%` for others), plus an optional slim `2.5–3` bottom-edge `LindoProgressBar` accent strip (keeping `LindoProgressBar` composition intact without doubling row height!).
- **Header Results Toggle**: Place compact `"查看结果"` / `"返回投票"` toggle inline at top-right of the poll header when results toggle is available.

### V7. `LindoPinnedTopicsBar` (`LD-PINNED-BAR`) — Calm Neutral Tag (Never Steals Focus)
- **Reference**: `HomeFeedPane.tsx:1954-2070`, `PinnedTopicsDrawer.kt:175-235`.
- Replace loud bright gold filled pin pill with Lindo's explicitly calm neutral tag: **`subtleSurface` / `tonalPill`** (`55%` mix on Web) + **`0.5 hairline`** + **`inkSecondary`** label + muted **`inkTertiary`** `Pin` outline icon (`rounded-[5px]`, `0` lightweight). Keep clickable title, subtle `5.5` unread dot, and sibling collapse chevron.

### V8. `LindoTopicMapStrip` (`LD-TOPIC-MAP`) — Compact Inline Metrics + Circular Avatar+Count Pills
- **Reference**: `ReaderModeFeatures.tsx:157-335`, `ReaderModeComponents.kt:671-860`.
- Compact `radius.md` (`0` lw) card (`px-3.5 py-2.5`):
  - **Row 1**: Single inline row of tabular metrics + right-aligned `radius.pill` `"热门链接 (N)"` toggle (`accent` `Link` icon + `activeChipFg` text). Remove bulky multi-box CSS metric grid & extra redundant heading.
  - **Row 2**: Compact `flex-wrap` **`radius.pill` / circular `22–24` avatar + tabular count pills** (`cardSurface` + `0.5 hairline`; expose username via tooltip / `accessibilityLabel` instead of cluttering wide capsules).
  - **Expanded Links**: Clean list separated by `0.5 hairline`.

---

## 2. Tier-2 Moderate Polish Alignments (High Visual Craft ROI)

1. **`LindoChatBubble` + `LindoChatComposerBar`**:
   - Drop harsh heavy borders on bubbles; soften own-bubble fill (`activeChipBg` / `accent @ 14–18%` soft wash on `subtleSurface`); asymmetrical chat corners (`4 / 13 / 13 / 13` peer, `13 / 4 / 13 / 13` own; `0` lw); support compact Telegram-style **inline bottom-right `10.5–11` timestamp** inside bubble.
   - Change `LindoChatComposerBar` input shell to **`20–22` capsule radius** (`0`/`4` lw) and circular send button to tonal/glass circle with `accent` `Send` icon (subtle active fill when text non-empty, not heavy solid block).
2. **`LindoTypographyPanel`**:
   - **Web**: Replace full-surface bright-white paper buttons (which glare in dark mode!) with calm `subtleSurface`/`activeChipBg` cards hosting a **`16 × 16` circular `"文"` preview swatch**; remove redundant `-`/`+` icons next to `A-`/`A+`.
   - **All 4 platforms**: Active options use `activeChipBg` + `activeChipFg` + `accent @ 65%` border.
3. **`LindoInTopicFindBar` (Web)**:
   - Flatten double-bordered inner `<input>` into a single clean floating bar (`cardSurface` + `0.5 hairline` + focus ring on bar, transparent input, `28×28` desktop controls with `lindo-touch-target` 44px mobile).
4. **`LindoDateRangeBar` (Web)**:
   - Remove redundant extra `CalendarIcon` next to `<input type="date">` (prevents double calendar icons); switch preset pills to `radius.pill`.
5. **`LindoReactionPicker`**:
   - Soften active selection from harsh full-strength `accent` border to **`activeChipBg` + subtle `0.6 accent @ 45%`** on `subtleSurface` tray; Web uses `32×32` (`lindo-touch-target` 44px), real `.lindo-no-scrollbar`, and optional `wrap?: boolean` (default `false`).
6. **`LindoEmojiPicker` (Web)**:
   - Group tabs use `radius.pill`; apply `.lindo-no-scrollbar` to tab bar and `.lindo-scroll` to emoji grid.
7. **`LindoNewItemsPill` + `LindoPullRefreshContainer`**:
   - Keep `LindoNewItemsPill` sleek (`30–34` visual height inside `44` mobile hit target, subtle floating shadow, no bulky nested pill inside pill); unify native pull-refresh icon cleanly (`Refresh` / smooth rotation) across Compose & iOS.
8. **`LindoSuggestionStrip` (Web)**:
   - `p-1` container inset + `rounded-lg` active row highlight + `.lindo-no-scrollbar` / `.lindo-scroll`.
9. **`LindoQuickEntryTile` (All 4 Platforms)**:
   - Tighten single-line tile (when `subtitle` is absent/empty) `minHeight` from `64` → **`48`** (strictly `>= 44` hit target, matching Discover 2-col sleek cells); retain `>= 60` when `subtitle` is present.
10. **`LindoFormatToolbar` (Native)**:
    - In `twoRow` layout, distribute items evenly across `weight(1f) × 44` (`maxWidth: 504`) instead of left-aligned horizontal scroll; align iOS toolbar surface (`cardSurface` / transparent matching Compose/Harmony).
11. **`LindoShortcutGuide` (All 4 Platforms)**:
    - Group headers use `activeChipFg` (WCAG-safe in light & dark); remove noisy dividers between every individual row (keep divider only under group header); render separator tokens (`"或"` / `"/"`) as plain `inkTertiary` text instead of boxed `LindoKbd` keycaps.
12. **`LindoEarlierRepliesDivider` (All 4 Platforms)**:
    - Soften error state from loud red-bordered danger box to calm editorial recovery (`danger` text + subtle hairline/tonal retry trigger).
13. **Minor Web Polish**:
    - `LindoTocPanel`: dim `level >= 2` headings to `inkSecondary` + `.lindo-scroll`.
    - `LindoInlineQuoteCard`: pill-shaped jump button.
14. **Playground Polish (`lindo-ui/playground/src/`)**:
    - `App.tsx:133`: add `.lindo-scroll` on sidebar `<aside>`.
    - `Wave3PatternsSection.tsx`: expand `LindoSideRail` demo stage to `h-[340px]` showcasing authentic `72px` stacked rail + circular `+` primary action + `rail` / `sidebar` live toggle; wrap `LindoFloatingEdgeFab` in a clean bounded mock viewport stage.
    - `Wave2PatternsSection.tsx`: dock `LindoFloorScrubberRail` on the right edge of a mini reader container.

---

## 3. Zero-Regression Guardrails (Binding on All Phase 3 Edits)

- **Preserve all 9 Redlines**: 0 `LINDO_ICONS` leakage in 45 Web fixed-icon components (`B-4` Vite test); 0 `<button>` nesting; 0 `BlurStyle` / `backdrop-blur` outside `LindoFloatingGlassBar` (Harmony explicit `blurStyle: BlurStyle.NONE` on every `bindSheet`); 0 negative-x `responseRegion`; Compose `max_code < 62,500 B`, `max_locals < 200`, 0 JVM APIs in `commonMain`, keep `LindoBottomSheet(scrollableContent = true)`; iOS 0 `AnyView`, 0 empty `accessibilityIdentifier("")`, 0 `Tokens/`-external hex/`.white`, 0 `.onTapGesture` on buttons; Verify-Never-Red on `LindoStatusBanner` & `LindoUploadStatusBar`; Redline #9 borderless icons & icon buttons (bare crisp vectors without resting box backgrounds).
- **Keep `specs/component-registry.json` & `CROSS_PLATFORM_PROP_CONTRACTS` synchronized**: once all 4 authors land Phase 3, `@ssot-spec` runs `node tooling/enrich-registry.mjs`, adds `LindoSideRail.layout` & `LindoFloatingGlassBar.compactPadding` to `check-design-guard.mjs`, and verifies `validate-schema.mjs && npm run verify:ssot && npm run test:ssot`.
