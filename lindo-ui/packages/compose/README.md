# `lindo-ui-compose` (Android / KMP)

- **Gradle Module**: `:lindo-ui-compose`
- **Maven Coordinate**: `do.linux.lindo:lindo-ui-compose`
- **Kotlin Namespace**: `do_.linux.lindoui`
- **Targets**: Android (`minSdk = 24`, `compileSdk = 36`) + JVM (`desktop` headless Compose UI test harness)
- **Coverage**: All **99** canonical Lindo UI components (`L0`–`L5`) + **157** lazily built `ImageVector` icons + 3 built-in extensible `LindoThemePack`s + flicker-free single-`Animatable` `220ms` full-palette theme transition + OS accessibility font-scale integration (`respectSystemFontScale = true` with zero double-scaling) + `Modifier.testTag(...)` automation contract + runtime extensibility registries (`LindoThemePackRegistry`, `LindoIconRegistry`, `LindoCommunityRegistry`).

## Structure

- `tokens/` (100% SSOT generated — do not hand-edit): `LindoTokens.kt`, `LindoCommunityTokens.kt`, `LindoThemePacks.kt`, `LindoIcons.kt`
- `foundations/`: `LindoTheme.kt`, `LindoExtensibility.kt`, `LindoFoundations.kt`
- `primitives/`: `LindoButton.kt`, `LindoBadge.kt`, `LindoAvatar.kt`, `LindoProgressBar.kt`, `LindoFeedbackPrimitives.kt`, `LindoCommunityPrimitives.kt`
- `forms/`: `LindoInput.kt`, `LindoToggle.kt`, `LindoChoiceControls.kt`, `LindoPickers.kt`, `LindoFormatToolbar.kt`, `LindoEmojiPicker.kt`, `LindoChatComposerBar.kt`, `LindoTagMultiInput.kt`, `LindoSuggestionStrip.kt`, `LindoDateRangeBar.kt`
- `layout/`: `LindoListRow.kt`, `LindoSettingsRows.kt`, `LindoNavigation.kt`, `LindoPageChrome.kt`, `LindoFullScreenPage.kt`, `LindoBottomNavBar.kt`, `LindoOpenTabsBar.kt`, `LindoDataTable.kt`, `LindoAccordion.kt`, `LindoSideRail.kt`, `LindoPullRefreshContainer.kt`, `LindoQuickEntryTile.kt`
- `overlays/`: `LindoModalShell.kt`, `LindoBottomSheet.kt`, `LindoPopoverMenu.kt`, `LindoStatusFeedback.kt`, `LindoLoadAndSafety.kt`, `LindoUploadStatusBar.kt`, `LindoNewItemsPill.kt`, `LindoInTopicFindBar.kt`, `LindoFloatingEdgeFab.kt`, `LindoEarlierRepliesDivider.kt`, `LindoActionSheet.kt`, `LindoInlineConfirmBar.kt`
- `patterns/`: `LindoCommandSearch.kt`, `LindoRankingList.kt`, `LindoContentBlock.kt`, `LindoCommunityReading.kt`, `LindoBoost.kt`, `LindoUserIdentityLockup.kt`, `LindoFloorScrubberRail.kt`, `LindoPollCard.kt`, `LindoInlineQuoteCard.kt`, `LindoChatBubble.kt`, `LindoTypographyPanel.kt`, `LindoTocPanel.kt`, `LindoRevisionDiffView.kt`, `LindoPostHeaderLine.kt`, `LindoPinnedTopicsBar.kt`, `LindoTopicMapStrip.kt`, `LindoReactionPicker.kt`, `LindoFileAttachmentCard.kt`, `LindoActivityRow.kt`, `LindoShortcutGuide.kt`

## Usage Notes

- **Lazy lists inside `LindoBottomSheet`**: pass `scrollableContent = false` whenever placing a `LazyColumn` or `LazyVerticalGrid` inside `LindoBottomSheet` so the sheet's `NestedScrollConnection` coordinates swipe-to-dismiss without nested infinite-height scroll crashes.
- **Bytecode ceiling**: every `@Composable` stays well below the `62,500 B` JVM bytecode and `200` DEX local-register ceiling enforced by `verify_android_bytecode.py`.

## Standalone Verification (Isolated from Main Repo)

```bash
# Requires JDK 17 or JDK 21 (Gradle 8.13)
../../../gradlew -p . compileReleaseKotlinAndroid desktopTest
```
