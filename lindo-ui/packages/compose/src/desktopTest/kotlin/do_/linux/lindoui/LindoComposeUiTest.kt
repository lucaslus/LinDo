package do_.linux.lindoui

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertHeightIsAtLeast
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertWidthIsAtLeast
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performImeAction
import androidx.compose.ui.test.performKeyInput
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.pressKey
import androidx.compose.ui.test.runComposeUiTest
import androidx.compose.ui.test.swipeLeft
import androidx.compose.ui.test.withKeyDown
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.forms.LindoCheckbox
import do_.linux.lindoui.forms.LindoChatComposerBar
import do_.linux.lindoui.forms.LindoDatePicker
import do_.linux.lindoui.forms.LindoDatePickerMode
import do_.linux.lindoui.forms.LindoDateRangeBar
import do_.linux.lindoui.forms.LindoDateRangePreset
import do_.linux.lindoui.forms.LindoDiscreteSlider
import do_.linux.lindoui.forms.LindoDiscreteStep
import do_.linux.lindoui.forms.LindoEmojiGroup
import do_.linux.lindoui.forms.LindoEmojiItem
import do_.linux.lindoui.forms.LindoEmojiPicker
import do_.linux.lindoui.forms.LindoFormatAction
import do_.linux.lindoui.forms.LindoFormatToolbar
import do_.linux.lindoui.forms.LindoFormatToolbarLayout
import do_.linux.lindoui.forms.LindoInput
import do_.linux.lindoui.forms.LindoRadioGroup
import do_.linux.lindoui.forms.LindoRadioOption
import do_.linux.lindoui.forms.LindoSegmentLayout
import do_.linux.lindoui.forms.LindoSegmentOption
import do_.linux.lindoui.forms.LindoSegmentedControl
import do_.linux.lindoui.forms.LindoSelect
import do_.linux.lindoui.forms.LindoSelectOption
import do_.linux.lindoui.forms.LindoSuggestionItem
import do_.linux.lindoui.forms.LindoSuggestionKind
import do_.linux.lindoui.forms.LindoSuggestionPresentation
import do_.linux.lindoui.forms.LindoSuggestionStrip
import do_.linux.lindoui.forms.LindoSwitch
import do_.linux.lindoui.forms.LindoTagMultiInput
import do_.linux.lindoui.forms.LindoTextArea
import do_.linux.lindoui.forms.shiftIsoDateByDaysKmp
import do_.linux.lindoui.foundations.LindoAvatarGlow
import do_.linux.lindoui.foundations.LindoBadgeTier
import do_.linux.lindoui.foundations.LindoCommunityRegistry
import do_.linux.lindoui.foundations.LindoComponentDefaults
import do_.linux.lindoui.foundations.LindoPageLoaderStyle
import do_.linux.lindoui.foundations.LindoPageLoaderVariant
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.LindoThemePackRegistry
import do_.linux.lindoui.foundations.LindoThemeProvider
import do_.linux.lindoui.foundations.computeLindoBoostStats
import do_.linux.lindoui.foundations.isLindoHolographicTitle
import do_.linux.lindoui.foundations.isLindoSquareAvatarUser
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.foundations.parseLindoPageLoaderStyle
import do_.linux.lindoui.foundations.resolveLindoAvatarGlow
import do_.linux.lindoui.layout.LindoAccordion
import do_.linux.lindoui.layout.LindoAccordionItem
import do_.linux.lindoui.layout.LindoAppIconTile
import do_.linux.lindoui.layout.LindoBottomNavBar
import do_.linux.lindoui.layout.LindoBottomNavCenterAction
import do_.linux.lindoui.layout.LindoBottomNavItem
import do_.linux.lindoui.layout.LindoDataTable
import do_.linux.lindoui.layout.LindoExpandableSettingRow
import do_.linux.lindoui.layout.LindoFullScreenPage
import do_.linux.lindoui.layout.LindoMetricItem
import do_.linux.lindoui.layout.LindoMetricLayout
import do_.linux.lindoui.layout.LindoMetricStrip
import do_.linux.lindoui.layout.LindoOpenTabItem
import do_.linux.lindoui.layout.LindoOpenTabsBar
import do_.linux.lindoui.layout.LindoPullRefreshContainer
import do_.linux.lindoui.layout.LindoQuickEntryTile
import do_.linux.lindoui.layout.LindoReorderableItem
import do_.linux.lindoui.layout.LindoReorderableList
import do_.linux.lindoui.layout.LindoSectionHeader
import do_.linux.lindoui.layout.LindoSectionHeaderDensity
import do_.linux.lindoui.layout.LindoSettingActionRow
import do_.linux.lindoui.layout.LindoSideRail
import do_.linux.lindoui.layout.LindoSideRailItem
import do_.linux.lindoui.layout.LindoSideRailLayout
import do_.linux.lindoui.layout.LindoSideRailPrimaryAction
import do_.linux.lindoui.layout.LindoSplitPane
import do_.linux.lindoui.layout.LindoSwitchSettingRow
import do_.linux.lindoui.layout.LindoTabBadgeStyle
import do_.linux.lindoui.layout.LindoTabItem
import do_.linux.lindoui.layout.LindoTableAlign
import do_.linux.lindoui.layout.LindoTableColumn
import do_.linux.lindoui.layout.LindoTableRow
import do_.linux.lindoui.layout.LindoTabs
import do_.linux.lindoui.overlays.LindoActionSheet
import do_.linux.lindoui.overlays.LindoActionSheetItem
import do_.linux.lindoui.overlays.LindoActionSheetItemKind
import do_.linux.lindoui.overlays.LindoBottomSheet
import do_.linux.lindoui.overlays.LindoConfirmDialog
import do_.linux.lindoui.overlays.LindoEarlierRepliesDivider
import do_.linux.lindoui.overlays.LindoEarlierRepliesState
import do_.linux.lindoui.overlays.LindoEmptyState
import do_.linux.lindoui.overlays.LindoExternalLinkDialog
import do_.linux.lindoui.overlays.LindoExternalLinkTier
import do_.linux.lindoui.overlays.LindoFabEdge
import do_.linux.lindoui.overlays.LindoFloatingEdgeFab
import do_.linux.lindoui.overlays.LindoInTopicFindBar
import do_.linux.lindoui.overlays.LindoInlineConfirmBar
import do_.linux.lindoui.overlays.LindoLoadFailure
import do_.linux.lindoui.overlays.LindoLoadFailureVariant
import do_.linux.lindoui.overlays.LindoModalPadding
import do_.linux.lindoui.overlays.LindoModalShell
import do_.linux.lindoui.overlays.LindoNewItemsDirection
import do_.linux.lindoui.overlays.LindoNewItemsPill
import do_.linux.lindoui.overlays.LindoPageLoader
import do_.linux.lindoui.overlays.LindoStatusBanner
import do_.linux.lindoui.overlays.LindoStatusKind
import do_.linux.lindoui.overlays.LindoStatusVariant
import do_.linux.lindoui.overlays.LindoToastHost
import do_.linux.lindoui.overlays.LindoToastItem
import do_.linux.lindoui.overlays.LindoToastPosition
import do_.linux.lindoui.overlays.LindoUploadStatus
import do_.linux.lindoui.overlays.LindoUploadStatusBar
import do_.linux.lindoui.overlays.parseHostFallback
import do_.linux.lindoui.patterns.LindoActivityRow
import do_.linux.lindoui.patterns.LindoAttachmentKind
import do_.linux.lindoui.patterns.LindoAttachmentState
import do_.linux.lindoui.patterns.LindoBoostComposer
import do_.linux.lindoui.patterns.LindoBoostItem
import do_.linux.lindoui.patterns.LindoBoostPill
import do_.linux.lindoui.patterns.LindoBoostStrip
import do_.linux.lindoui.patterns.LindoCalloutTone
import do_.linux.lindoui.patterns.LindoChatBubble
import do_.linux.lindoui.patterns.LindoChatMessageStatus
import do_.linux.lindoui.patterns.LindoChatReplyPreview
import do_.linux.lindoui.patterns.LindoCommandSearch
import do_.linux.lindoui.patterns.LindoContentBlock
import do_.linux.lindoui.patterns.LindoContentBlockKind
import do_.linux.lindoui.patterns.LindoDiffSegment
import do_.linux.lindoui.patterns.LindoDiffSegmentKind
import do_.linux.lindoui.patterns.LindoFileAttachmentCard
import do_.linux.lindoui.patterns.LindoFloorActionBar
import do_.linux.lindoui.patterns.LindoFloorActionBarSize
import do_.linux.lindoui.patterns.LindoFloorReaction
import do_.linux.lindoui.patterns.LindoFloorScrubberRail
import do_.linux.lindoui.patterns.LindoFloorScrubberVariant
import do_.linux.lindoui.patterns.LindoImageLightbox
import do_.linux.lindoui.patterns.LindoInlineQuoteCard
import do_.linux.lindoui.patterns.LindoLightboxImage
import do_.linux.lindoui.patterns.LindoPinnedTopicItem
import do_.linux.lindoui.patterns.LindoPinnedTopicsBar
import do_.linux.lindoui.patterns.LindoPollCard
import do_.linux.lindoui.patterns.LindoPollOption
import do_.linux.lindoui.patterns.LindoPostHeaderLine
import do_.linux.lindoui.patterns.LindoReactionOption
import do_.linux.lindoui.patterns.LindoReactionPicker
import do_.linux.lindoui.patterns.LindoReaderFontFamily
import do_.linux.lindoui.patterns.LindoReaderPaperTheme
import do_.linux.lindoui.patterns.LindoReaderWidth
import do_.linux.lindoui.patterns.LindoRevisionDiffView
import do_.linux.lindoui.patterns.LindoShortcutEntry
import do_.linux.lindoui.patterns.LindoShortcutGroup
import do_.linux.lindoui.patterns.LindoShortcutGuide
import do_.linux.lindoui.patterns.LindoTocHeading
import do_.linux.lindoui.patterns.LindoTocPanel
import do_.linux.lindoui.patterns.LindoTopicMapStrip
import do_.linux.lindoui.patterns.LindoTopicParticipant
import do_.linux.lindoui.patterns.LindoTopicPopularLink
import do_.linux.lindoui.patterns.LindoTopicRow
import do_.linux.lindoui.patterns.LindoTopicWatchingLevel
import do_.linux.lindoui.patterns.LindoTypographyPanel
import do_.linux.lindoui.patterns.LindoUserIdentityLockup
import do_.linux.lindoui.patterns.LindoUserLockupVariant
import do_.linux.lindoui.primitives.LindoAvatar
import do_.linux.lindoui.primitives.LindoBadge
import do_.linux.lindoui.primitives.LindoBadgeKind
import do_.linux.lindoui.primitives.LindoButton
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoCategoryBadge
import do_.linux.lindoui.primitives.LindoChip
import do_.linux.lindoui.primitives.LindoCopyAction
import do_.linux.lindoui.primitives.LindoGrantedBadge
import do_.linux.lindoui.primitives.LindoProgressBar
import do_.linux.lindoui.primitives.LindoProgressTone
import do_.linux.lindoui.primitives.LindoRefreshButton
import do_.linux.lindoui.primitives.LindoSkeleton
import do_.linux.lindoui.primitives.LindoSpinner
import do_.linux.lindoui.primitives.LindoTagChip
import do_.linux.lindoui.tokens.LindoBrandAccentOverrides
import do_.linux.lindoui.tokens.LindoBrandTheme
import do_.linux.lindoui.tokens.LindoCategoryVisualRule
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusOverrides
import do_.linux.lindoui.tokens.LindoSemanticOverrides
import do_.linux.lindoui.tokens.LindoSurfaceOverrides
import do_.linux.lindoui.tokens.LindoThemePack
import do_.linux.lindoui.tokens.LindoThemePacks
import do_.linux.lindoui.tokens.LindoTokens
import do_.linux.lindoui.tokens.applying
import do_.linux.lindoui.tokens.computeLindoTieredFontScales
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

@OptIn(ExperimentalTestApi::class)
class LindoComposeUiTest {

    @Test
    fun nonlinearThreeTierFontScalesMatchSsot() {
        val std = computeLindoTieredFontScales(1.0f)
        assertEquals(1.0f, std.reading)
        assertEquals(1.0f, std.meta)
        assertEquals(1.0f, std.chrome)

        val max = computeLindoTieredFontScales(1.28f)
        assertEquals(1.28f, max.reading, 0.001f)
        assertEquals(1.14f, max.meta, 0.001f)
        assertEquals(1.07f, max.chrome, 0.001f)

        val min = computeLindoTieredFontScales(0.88f)
        assertEquals(0.88f, min.reading, 0.001f)
        assertEquals(0.94f, min.meta, 0.001f)
        assertEquals(0.97f, min.chrome, 0.001f)
    }

    @Test
    fun tokensAndExtensibleThemePacksPreserveVerifyRedline() {
        val lw = LindoTokens.resolvePalette(
            isDark = false,
            brandTheme = LindoBrandTheme.GEEK_BLUE,
            isLightweight = true,
        )
        assertEquals(0.dp, lw.radius.xs)
        assertEquals(0.dp, lw.radius.sm)
        assertEquals(6.dp, lw.radius.md)
        assertEquals(Color(0xFF92400E), lw.verifyTint)
        assertEquals(Color(0xFFE5E7EB), lw.verifyBg)
        assertNotEquals(lw.semantic.danger, lw.verifyTint)

        // P0-1 Redline #4 (Verify-Never-Red): IDEAL_RED brand MUST NEVER turn verifyTint red!
        val idealRedDark = LindoTokens.resolvePalette(isDark = true, brandTheme = LindoBrandTheme.IDEAL_RED)
        assertEquals(Color(0xFFF87171), idealRedDark.accent)
        assertEquals(Color(0xFFFCD34D), idealRedDark.verifyTint)
        assertNotEquals(idealRedDark.semantic.danger, idealRedDark.verifyTint)
        val idealRedLight = LindoTokens.resolvePalette(isDark = false, brandTheme = LindoBrandTheme.IDEAL_RED)
        assertEquals(Color(0xFFB91C1C), idealRedLight.accent)
        assertEquals(Color(0xFF92400E), idealRedLight.verifyTint)
        assertNotEquals(idealRedLight.semantic.danger, idealRedLight.verifyTint)

        // Built-in 3 theme packs + runtime registration
        assertEquals(listOf("oled_midnight", "warm_paper", "winter_hearth"), LindoThemePacks.builtIn.map { it.id })
        val customPack = LindoThemePack(
            id = "spring_vermilion",
            label = "新春朱砂",
            darkSurface = LindoSurfaceOverrides(canvas = Color(0xFF1A1212)),
            extensions = mapOf("lanternGlow" to "0.16"),
        )
        LindoThemePackRegistry.register(customPack)
        try {
            val found = LindoThemePackRegistry.find("spring_vermilion")
            assertNotNull(found)
            val applied = LindoTokens.resolvePalette(isDark = true).applying(found)
            assertEquals(Color(0xFF1A1212), applied.surface.canvas)
            assertEquals(Color(0xFFFCD34D), applied.verifyTint)
        } finally {
            LindoThemePackRegistry.unregister("spring_vermilion")
        }
    }

    @Test
    fun canonical157IconsAndCommunityResolversWork() {
        assertEquals(157, LindoIcons.allNames.size)
        for (name in listOf("Home", "ShieldCheck", "BoostRocket", "FaCode", "FaRobot", "FaLock", "AwardBadge")) {
            assertNotNull(LindoIcons.byName(name), "Missing icon $name")
        }

        val restricted = LindoCommunityRegistry.resolveCategoryVisual("深海幽域, Lv3")
        assertTrue(restricted.restricted)
        assertEquals("FaWater", restricted.iconName)

        assertEquals("FaRobot", LindoCommunityRegistry.resolveTagVisual("Claude")?.iconName)
        assertEquals("FaFaucet", LindoCommunityRegistry.resolveTagVisual("纯水")?.iconName)

        assertTrue(isLindoSquareAvatarUser("neo"))
        assertEquals(LindoAvatarGlow.BLUE, resolveLindoAvatarGlow("neo"))
        assertEquals(LindoAvatarGlow.GOLD, resolveLindoAvatarGlow("shop", "g-merchant"))
        assertTrue(isLindoHolographicTitle("种子用户"))

        // Runtime category rule extension
        LindoCommunityRegistry.registerCategories(
            listOf(
                LindoCategoryVisualRule("fest", "lantern", "FaGift", Color(0xFFF59E0B), listOf("春节活动"), false),
            ),
        )
        try {
            assertEquals("FaGift", LindoCommunityRegistry.resolveCategoryVisual("春节活动").iconName)
        } finally {
            LindoCommunityRegistry.clearCustomRules()
        }

        // Boost stats limits
        assertTrue(computeLindoBoostStats("🚀 前排支持").canSubmit)
        assertTrue(computeLindoBoostStats("一二三四五六七八九十一二三四五六七").exceedsLength)
        assertTrue(computeLindoBoostStats("🚀🚀🚀🚀🚀🚀").exceedsEmojiLimit)
        assertFalse(computeLindoBoostStats("   ").canSubmit)
    }

    @Test
    fun radioGroupCheckboxSwitchAndBadgesInteractCleanly() = runComposeUiTest {
        var selected by mutableStateOf("op")
        var checked by mutableStateOf(false)
        var switched by mutableStateOf(false)

        setContent {
            LindoThemeProvider(reduceMotion = true) {
                Column {
                    LindoRadioGroup(
                        options = listOf(
                            LindoRadioOption("op", "仅主帖"),
                            LindoRadioOption("all", "全部已加载楼层", description = "导出完整讨论"),
                        ),
                        selected = selected,
                        onSelect = { selected = it },
                    )
                    LindoCheckbox(checked = checked, onCheckedChange = { checked = it }, label = "同意社区规则")
                    LindoSwitch(checked = switched, onCheckedChange = { switched = it }, label = "强制直连", showLabel = true)
                    LindoBadge(kind = LindoBadgeKind.TRUST_LEVEL, level = 3)
                    LindoBadge(kind = LindoBadgeKind.COUNT, count = 128)
                    LindoCategoryBadge(name = "开发调优")
                    LindoTagChip(tag = "Claude")
                    LindoGrantedBadge(name = "社区贡献者", tier = LindoBadgeTier.GOLD, count = 3)
                }
            }
        }

        onNodeWithText("全部已加载楼层").performClick()
        assertEquals("all", selected)

        onNodeWithText("同意社区规则").performClick()
        assertTrue(checked)

        onNodeWithText("强制直连").performClick()
        assertTrue(switched)

        onNodeWithText("Lv.3").assertIsDisplayed()
        onNodeWithText("99+").assertIsDisplayed()
        onNodeWithText("开发调优").assertIsDisplayed()
        onNodeWithText("Claude").assertIsDisplayed()
        onNodeWithText("×3").assertIsDisplayed()
    }

    @Test
    fun statusBannerCollapsibleContentAndBoostFlowWork() = runComposeUiTest {
        var deletedId by mutableStateOf<String?>(null)
        var submittedBoost by mutableStateOf<String?>(null)
        var verifyClicked by mutableStateOf(false)

        setContent {
            LindoThemeProvider(reduceMotion = true) {
                Column {
                    LindoStatusBanner(
                        kind = LindoStatusKind.VERIFY,
                        variant = LindoStatusVariant.INLINE,
                        title = "需安全确认后发送",
                        actionLabel = "去验证",
                        onAction = { verifyClicked = true },
                    )
                    LindoContentBlock(
                        kind = LindoContentBlockKind.SPECIAL,
                        title = "折叠详情",
                        collapsible = true,
                        defaultCollapsed = true,
                    ) {
                        androidx.compose.material3.Text("隐藏内容")
                    }
                    LindoTopicRow(title = "仅标题精简话题行")
                    LindoBoostStrip(
                        items = listOf(LindoBoostItem("b1", "jedilus", "🚀 前排支持", canDelete = true)),
                        onDelete = { deletedId = it },
                    )
                    LindoBoostComposer(onSubmit = { submittedBoost = it })
                }
            }
        }

        onNodeWithText("去验证").performClick()
        assertTrue(verifyClicked)

        onNodeWithText("折叠详情").performClick()
        onNodeWithText("隐藏内容").assertIsDisplayed()
        onNodeWithText("仅标题精简话题行").assertIsDisplayed()

        onNodeWithContentDescription("删除短评").performClick()
        assertEquals("b1", deletedId)

        onNodeWithContentDescription("展开快捷短语与表情").performClick()
        onNodeWithText("🎉 感谢分享").performClick()
        assertEquals("🎉 感谢分享", submittedBoost)
    }

    @Test
    fun reorderableListMovesItemsCleanly() = runComposeUiTest {
        var reordered by mutableStateOf<List<String>>(emptyList())

        setContent {
            LindoThemeProvider(reduceMotion = true) {
                LindoReorderableList(
                    items = listOf(
                        LindoReorderableItem("home", "首页"),
                        LindoReorderableItem("discover", "发现"),
                    ),
                    onReorder = { reordered = it },
                )
            }
        }

        onNodeWithContentDescription("下移 首页").performClick()
        assertEquals(listOf("discover", "home"), reordered)
    }

    @Test
    fun externalLinkDialogCapturesTrustHostChoice() = runComposeUiTest {
        var trustedHost by mutableStateOf<Boolean?>(null)

        setContent {
            LindoThemeProvider(reduceMotion = true) {
                LindoExternalLinkDialog(
                    open = true,
                    url = "https://github.com/lucaslus/LinDo",
                    onConfirm = { trustedHost = it },
                    onCancel = {},
                )
            }
        }

        onNodeWithText("信任 github.com，以后不再提示").performClick()
        onNodeWithText("继续访问").performClick()
        assertEquals(true, trustedHost)
    }

    @Test
    fun commandSearchDetectsDirectTopicUrlAndCollapsesRecent() = runComposeUiTest {
        var directUrl by mutableStateOf<String?>(null)
        var query by mutableStateOf("")

        setContent {
            LindoThemeProvider(reduceMotion = true) {
                LindoCommandSearch(
                    open = true,
                    onDismiss = {},
                    query = query,
                    onQueryChange = { query = it },
                    onSubmitSearch = { _, _, _ -> },
                    recentSearches = listOf("1", "2", "3", "4", "5", "6", "7", "8"),
                    onOpenDirectUrl = { directUrl = it },
                )
            }
        }

        onNodeWithText("展开其余 2 条").assertIsDisplayed()
        query = "https://linux.do/t/topic/3374964"
        onNodeWithText("直达帖子链接").performClick()
        assertEquals("https://linux.do/t/topic/3374964", directUrl)
    }

    @Test
    fun p1Regressions_noDoubleFontScale_lockedReorderGuard_untitledSheetClose_andFullThemePackFields() = runComposeUiTest {
        var observedDensityFontScale = -1f
        var observedReadingPx = -1f
        var reordered by mutableStateOf<List<String>>(emptyList())
        var sheetOpen by mutableStateOf(true)
        var sheetDismissed by mutableStateOf(false)
        var chipClicked by mutableStateOf(false)
        var tagClicked by mutableStateOf(false)

        setContent {
            CompositionLocalProvider(LocalDensity provides Density(density = 2f, fontScale = 1.5f)) {
                LindoThemeProvider(fontScale = 1.28f, reduceMotion = true) {
                    val density = LocalDensity.current
                    observedDensityFontScale = density.fontScale
                    observedReadingPx = with(density) { lindoReadingSp(15f).toPx() }
                    Column {
                        LindoChip(
                            label = "筛选胶囊",
                            testTag = "lindo.chip.clickable",
                            onClick = { chipClicked = true },
                        )
                        LindoTagChip(
                            tag = "Claude",
                            testTag = "lindo.tag.clickable",
                            onClick = { tagClicked = true },
                        )
                        LindoReorderableList(
                            items = listOf(
                                LindoReorderableItem("home", "首页", locked = true),
                                LindoReorderableItem("discover", "发现"),
                                LindoReorderableItem("me", "我的", locked = true),
                            ),
                            onReorder = { reordered = it },
                        )
                        LindoBottomSheet(
                            open = sheetOpen,
                            onDismiss = {
                                sheetDismissed = true
                                sheetOpen = false
                            },
                        ) {
                            androidx.compose.material3.Text("无标题抽屉正文")
                        }
                    }
                }
            }
        }

        // 1. Host LocalDensity.fontScale is PRESERVED (zero host pollution), while lindoReadingSp compensates locally
        //    so effective pixel size = 15 * 1.35 (SSOT readingClamp max) * density(2.0) = 40.5px (ZERO double-scaling!)
        assertEquals(1.5f, observedDensityFontScale)
        assertEquals(15f * 1.35f * 2f, observedReadingPx, 0.1f)

        // 2. Untitled BottomSheet still displays close button & dismisses cleanly
        onNodeWithText("无标题抽屉正文").assertIsDisplayed()
        onNodeWithContentDescription("关闭抽屉").performClick()
        assertTrue(sheetDismissed)

        // 3. Clickable LindoChip and LindoTagChip nodes themselves measure >= 44x44.dp (real hit targets)
        onNodeWithTag("lindo.chip.clickable")
            .assertHeightIsAtLeast(44.dp)
            .assertWidthIsAtLeast(44.dp)
            .performClick()
        onNodeWithTag("lindo.tag.clickable")
            .assertHeightIsAtLeast(44.dp)
            .assertWidthIsAtLeast(44.dp)
            .performClick()
        assertTrue(chipClicked)
        assertTrue(tagClicked)

        // 4. Non-locked item sandwiched between two locked items cannot move up or down across locked boundaries
        onNodeWithContentDescription("上移 发现").assertIsNotEnabled()
        onNodeWithContentDescription("下移 发现").assertIsNotEnabled()
        assertTrue(reordered.isEmpty())

        // 5. Full ThemePack fields (brandSwatch, brandLogoDo, darkSemantic, radius) apply cleanly without field drops
        val fullPack = LindoThemePack(
            id = "full_parity_pack",
            label = "全字段主题包",
            brandSwatch = Color(0xFF11AA22),
            brandLogoDo = Color(0xFF334455),
            darkBrand = LindoBrandAccentOverrides(accent = Color(0xFF66CCFF)),
            darkSemantic = LindoSemanticOverrides(danger = Color(0xFFFF5566)),
            radius = LindoRadiusOverrides(xs = 4.dp, md = 12.dp),
        )
        val applied = LindoTokens.resolvePalette(isDark = true).applying(fullPack)
        assertEquals(Color(0xFF11AA22), applied.swatch)
        assertEquals(Color(0xFF334455), applied.logoDo)
        assertEquals(Color(0xFF66CCFF), applied.accent)
        assertEquals(Color(0xFFFCD34D), applied.verifyTint)
        assertEquals(Color(0xFFFF5566), applied.semantic.danger)
        assertEquals(4.dp, applied.radius.xs)
        assertEquals(12.dp, applied.radius.md)
    }

    @Test
    fun batchBRegressions_bottomSheetLazyColumn_respectSystemFontScale_testTag_andThemeAnimationToggle() = runComposeUiTest {
        var isDark by mutableStateOf(true)
        var animate by mutableStateOf(true)
        var observedReadingScale = 0f
        var observedCanvas = Color.Transparent

        setContent {
            CompositionLocalProvider(LocalDensity provides Density(density = 2f, fontScale = 1.2f)) {
                LindoThemeProvider(
                    isDark = isDark,
                    fontScale = 1.0f,
                    animateThemeTransition = animate,
                ) {
                    observedReadingScale = LindoTheme.fontScales.reading
                    observedCanvas = LindoTheme.palette.surface.canvas
                    LindoBottomSheet(
                        open = true,
                        onDismiss = {},
                        title = "懒加载列表抽屉",
                        scrollableContent = false,
                        testTag = "lindo.sheet.lazy",
                    ) {
                        LazyColumn {
                            items(listOf("条目 1", "条目 2", "条目 3")) { label ->
                                androidx.compose.material3.Text(label)
                            }
                        }
                    }
                }
            }
        }

        // 1. BottomSheet with scrollableContent = false hosts LazyColumn cleanly with testTag
        onNodeWithTag("lindo.sheet.lazy").assertIsDisplayed()
        onNodeWithText("条目 1").assertIsDisplayed()
        onNodeWithText("条目 3").assertIsDisplayed()

        // 2. Default respectSystemFontScale = true honors OS 1.2x scale once (no swallowing, no double scaling)
        assertEquals(1.2f, observedReadingScale, 0.01f)

        // 3. Toggling theme & disabling animation snaps directly to final light canvas without getting stuck
        val expectedLightCanvas = LindoTokens.resolvePalette(isDark = false).surface.canvas
        isDark = false
        animate = false
        waitForIdle()
        assertEquals(expectedLightCanvas, observedCanvas)
    }

    @Test
    fun clickableSmallAvatarMaintains44dpOuterHitTarget() = runComposeUiTest {
        var avatarClicked = false
        setContent {
            LindoThemeProvider(reduceMotion = true) {
                LindoAvatar(
                    name = "neo",
                    size = 20.dp,
                    onClick = { avatarClicked = true },
                    modifier = Modifier.testTag("lindo.avatar.small_clickable"),
                )
            }
        }
        onNodeWithTag("lindo.avatar.small_clickable")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertTrue(avatarClicked)
    }

    @Test
    fun motionControlsAndThemeLinkedPageLoaderWorkSafely() = runComposeUiTest {
        var observedGlobalAnimated: Boolean? = null
        setContent {
            LindoThemeProvider(
                reduceMotion = true,
                componentDefaults = LindoComponentDefaults(
                    loadingAnimated = true,
                    pageLoaderVariant = LindoPageLoaderVariant.BRAND,
                ),
                pageLoaderIndicator = { anim, _ ->
                    observedGlobalAnimated = anim
                    androidx.compose.material3.Text("主题自定义加载")
                },
            ) {
                Column {
                    LindoSpinner(animated = false, label = "静态Spinner")
                    LindoSkeleton(animated = false)
                    LindoRefreshButton(refreshing = true, animated = false, onRefresh = {})
                    LindoPageLoader(
                        label = "整页主题加载",
                        description = "测试全局自定义指示器",
                        testTag = "lindo.page_loader.theme",
                    )
                    LindoPageLoader(
                        label = "本地自定义加载",
                        variant = LindoPageLoaderVariant.SPINNER,
                        indicator = { androidx.compose.material3.Text("局部插槽") },
                        testTag = "lindo.page_loader.local",
                    )
                }
            }
        }

        // Built-in ThemePack loadingStyle SSOT linkage
        assertEquals(LindoPageLoaderStyle.INK_PULSE, parseLindoPageLoaderStyle(LindoThemePackRegistry.find("warm_paper")?.extensions?.get("loadingStyle")))
        assertEquals(LindoPageLoaderStyle.HAIRLINE_ORBIT, parseLindoPageLoaderStyle(LindoThemePackRegistry.find("oled_midnight")?.extensions?.get("loadingStyle")))
        assertEquals(LindoPageLoaderStyle.EMBER_SNOW, parseLindoPageLoaderStyle(LindoThemePackRegistry.find("winter_hearth")?.extensions?.get("loadingStyle")))
        assertEquals(LindoPageLoaderStyle.LANTERN_GLOW, parseLindoPageLoaderStyle("lantern-glow"))
        assertEquals(null, parseLindoPageLoaderStyle("unknown"))

        // reduceMotion = true overrides loadingAnimated = true cleanly
        assertEquals(false, observedGlobalAnimated)
        onNodeWithTag("lindo.page_loader.theme").assertIsDisplayed()
        onNodeWithText("主题自定义加载").assertIsDisplayed()
        onNodeWithText("整页主题加载").assertIsDisplayed()
        onNodeWithTag("lindo.page_loader.local").assertIsDisplayed()
        onNodeWithText("局部插槽").assertIsDisplayed()
    }

    @Test
    fun wave1P0_progressBar_formatToolbar_and_uploadStatusBarBehaviorsAndHitTargets() = runComposeUiTest {
        var lastFormatAction by mutableStateOf<String?>(null)
        var undoCount by mutableIntStateOf(0)
        var retryCount by mutableIntStateOf(0)
        var dismissCount by mutableIntStateOf(0)

        setContent {
            LindoThemeProvider(reduceMotion = true) {
                Column {
                    LindoProgressBar(
                        progress = 0.72f,
                        label = "更新下载中",
                        showPercent = true,
                        tone = LindoProgressTone.SUCCESS,
                        testTag = "lindo.progress.bar",
                    )
                    LindoProgressBar(
                        progress = null,
                        label = "同步中",
                        testTag = "lindo.progress.indeterminate",
                    )
                    LindoFormatToolbar(
                        items = listOf(
                            LindoFormatAction("bold", "加粗", LindoIcons.Bold, shortcut = "⌘B"),
                            LindoFormatAction("quote", "引用", LindoIcons.Quote, row = 2),
                        ),
                        onAction = { lastFormatAction = it },
                        layout = LindoFormatToolbarLayout.TWO_ROW,
                        activeIds = setOf("bold"),
                        canUndo = true,
                        onUndo = { undoCount++ },
                        canRedo = false,
                        onRedo = {},
                        testTag = "lindo.format.toolbar",
                    )
                    LindoUploadStatusBar(
                        status = LindoUploadStatus.FAILED,
                        fileName = "broken-image.png",
                        errorText = "网络中断，请点击重试",
                        count = 3,
                        onRetry = { retryCount++ },
                        onDismiss = { dismissCount++ },
                        testTag = "lindo.upload.failed",
                    )
                    LindoUploadStatusBar(
                        status = LindoUploadStatus.NEEDS_VERIFY,
                        fileName = "verify-image.png",
                        onRetry = { retryCount++ },
                        testTag = "lindo.upload.verify",
                    )
                }
            }
        }

        onNodeWithTag("lindo.progress.bar").assertIsDisplayed()
        onNodeWithText("72%").assertIsDisplayed()
        onNodeWithTag("lindo.progress.indeterminate").assertIsDisplayed()

        onNodeWithContentDescription("加粗 (⌘B)")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals("bold", lastFormatAction)

        onNodeWithContentDescription("撤销")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals(1, undoCount)

        onNodeWithText("共 3 项").assertIsDisplayed()
        onNodeWithTag("lindo.upload.failed.retry").performClick()
        onNodeWithTag("lindo.upload.failed.dismiss").performClick()
        onNodeWithTag("lindo.upload.verify.retry").performClick()
        assertEquals(2, retryCount)
        assertEquals(1, dismissCount)
        onNodeWithText("去验证").assertIsDisplayed()
    }

    @Test
    fun wave1P0_fullScreenPage_bottomNavBar_and_userIdentityLockup() = runComposeUiTest {
        var backClicked by mutableStateOf(false)
        var selectedTab by mutableStateOf("home")
        var composeClicked by mutableStateOf(false)
        var copiedHandle by mutableStateOf<String?>(null)

        setContent {
            LindoThemeProvider(reduceMotion = true) {
                LindoFullScreenPage(
                    title = "个人主页",
                    subtitle = "完整身份展示",
                    onBack = { backClicked = true },
                    testTag = "lindo.fullscreen.page",
                    footer = {
                        LindoBottomNavBar(
                            items = listOf(
                                LindoBottomNavItem("home", "首页", LindoIcons.Home),
                                LindoBottomNavItem("discover", "发现", LindoIcons.Compass),
                                LindoBottomNavItem("msg", "消息", LindoIcons.Bell, badgeCount = 120),
                                LindoBottomNavItem("me", "我的", LindoIcons.User, badgeDot = true),
                                LindoBottomNavItem("extra", "拓展", LindoIcons.AppsGrid),
                                LindoBottomNavItem("capped", "超出应截断", LindoIcons.Star),
                            ),
                            activeKey = selectedTab,
                            onSelect = { selectedTab = it },
                            centerAction = LindoBottomNavCenterAction(
                                label = "发布新帖",
                                onAction = { composeClicked = true },
                            ),
                            testTag = "lindo.bottomNav.bar",
                        )
                    },
                ) {
                    LindoUserIdentityLockup(
                        displayName = "Cornfield Developer",
                        username = "@@Cornfield689201",
                        trustLevel = 3,
                        titleTag = "种子用户",
                        variant = LindoUserLockupVariant.HERO,
                        copyableHandle = true,
                        onCopyHandle = { copiedHandle = it },
                        testTag = "lindo.user.lockup",
                    )
                }
            }
        }

        onNodeWithTag("lindo.fullscreen.page").assertIsDisplayed()
        onNodeWithContentDescription("返回").performClick()
        assertTrue(backClicked)

        // LD-222: normalized single '@' handle (no double '@@'), copyable hit target >= 44x44.dp
        onNodeWithText("@Cornfield689201").assertIsDisplayed()
        onNodeWithText("Lv.3").assertIsDisplayed()
        onNodeWithTag("lindo.user.lockup.handle")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals("@Cornfield689201", copiedHandle)

        // BottomNavBar: 5-item cap, 99+ badge, center action, >= 44x44.dp targets
        onNodeWithText("99+").assertIsDisplayed()
        onNodeWithText("发现")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals("discover", selectedTab)
        onNodeWithContentDescription("发布新帖")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertTrue(composeClicked)
    }

    @Test
    fun wave1Blockers_externalLinkThreeTiers_refreshResetKey_boostAvatar_and_switchInfoHitTarget() = runComposeUiTest {
        var tier by mutableStateOf(LindoExternalLinkTier.SAFE)
        var showExternal by mutableStateOf(false)
        var confirmedRemember by mutableStateOf<Boolean?>(null)
        var switchChecked by mutableStateOf(false)
        var refreshResetKey by mutableIntStateOf(0)
        var refreshing by mutableStateOf(false)
        var tfv by mutableStateOf(TextFieldValue("光标输入"))

        setContent {
            LindoThemeProvider(reduceMotion = true) {
                Column {
                    LindoSwitchSettingRow(
                        title = "启用实验性阅读器",
                        checked = switchChecked,
                        onCheckedChange = { switchChecked = it },
                        info = "这是隐藏说明文本",
                        inlineStatusNote = "推荐",
                        testTag = "lindo.switch.row",
                    )
                    LindoBoostPill(
                        item = LindoBoostItem("b1", "neo", "支持"),
                        avatarContent = { Text("AV") },
                        testTag = "lindo.boost.pill",
                    )
                    LindoRefreshButton(
                        refreshing = refreshing,
                        onRefresh = { refreshing = true },
                        keepSpinOnReduceMotion = true,
                        resetKey = refreshResetKey,
                        size = LindoButtonSize.SM,
                        testTag = "lindo.refresh.btn",
                    )
                    LindoInput(
                        value = tfv,
                        onValueChange = { tfv = it },
                        placeholder = "输入内容",
                        testTag = "lindo.input.tfv",
                    )
                    LindoExternalLinkDialog(
                        open = showExternal,
                        url = "https://example.org/docs",
                        tier = tier,
                        onConfirm = { confirmedRemember = it },
                        onCancel = { showExternal = false },
                        testTag = "lindo.external.dialog",
                    )
                }
            }
        }

        // InfoCircle real >= 44x44.dp hit target + animated disclosure
        onNodeWithTag("lindo.switch.row.info")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        onNodeWithText("这是隐藏说明文本").assertIsDisplayed()
        onNodeWithText("推荐").assertIsDisplayed()

        // BoostPill custom avatarContent renders cleanly
        onNodeWithText("AV").assertIsDisplayed()

        // Refresh button >= 44x44.dp + resetKey safe
        onNodeWithTag("lindo.refresh.btn")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
        refreshResetKey = 1
        waitForIdle()

        // TextFieldValue LindoInput overload renders cleanly
        onNodeWithTag("lindo.input.tfv").assertIsDisplayed()

        // 3-tier ExternalLinkDialog: SAFE -> RISKY
        showExternal = true
        waitForIdle()
        onNodeWithText("外部链接确认").assertIsDisplayed()
        onNodeWithText("前往链接").assertIsDisplayed()

        tier = LindoExternalLinkTier.RISKY
        waitForIdle()
        onNodeWithText("注意外部链接风险").assertIsDisplayed()
        onNodeWithText("该链接存在潜在安全风险，请谨慎访问").assertIsDisplayed()
        onNodeWithText("继续访问").performClick()
        assertEquals(false, confirmedRemember)
    }

    @Test
    fun wave1Upgrades_settings_blocks_tabs_topicRow_floorBar_and_dateStepper() = runComposeUiTest {
        // Pure KMP calendar stepper sanity check across month/year/leap-year
        assertEquals("2024-02-29", shiftIsoDateByDaysKmp("2024-02-28", 1))
        assertEquals("2024-03-01", shiftIsoDateByDaysKmp("2024-02-29", 1))
        assertEquals("2025-12-31", shiftIsoDateByDaysKmp("2026-01-01", -1))

        var expandControlled by mutableStateOf(false)
        var pickedCategory by mutableStateOf(false)
        var pickedTag by mutableStateOf<String?>(null)
        var extraActionClicked by mutableStateOf(false)
        var reactionPickerOpened by mutableStateOf(false)
        var dateStart by mutableStateOf("2026-12-25")
        var dateEnd by mutableStateOf("2026-12-31")
        var tabSelected by mutableStateOf("latest")
        var segSelected by mutableStateOf("a")
        var quickSubmitted by mutableStateOf<String?>(null)

        setContent {
            LindoThemeProvider(reduceMotion = true) {
                Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
                    LindoExpandableSettingRow(
                        title = "受控展开项",
                        expanded = expandControlled,
                        onExpandedChange = { expandControlled = it },
                    ) {
                        Text("受控展开正文")
                    }
                    LindoSettingActionRow(
                        title = "版本通道",
                        badgeText = "BETA",
                        dot = true,
                        value = "v1.2.0",
                        highlightValue = true,
                    )
                    LindoEmptyState(
                        title = "暂无内容",
                        illustration = { Text("CUSTOM_ILLUST") },
                    )
                    LindoStatusBanner(
                        kind = LindoStatusKind.INFO,
                        title = "自定义槽位横幅",
                        action = { Text("CUSTOM_BANNER_ACTION") },
                    )
                    LindoContentBlock(
                        kind = LindoContentBlockKind.SPOILER,
                        title = "剧透剧透",
                        trailing = { Text("BLOCK_TRAIL") },
                    ) {
                        Text("剧透真相")
                    }
                    LindoContentBlock(
                        kind = LindoContentBlockKind.CALLOUT,
                        calloutTone = LindoCalloutTone.TIP,
                        title = "提示块",
                    ) {
                        Text("提示正文")
                    }
                    LindoContentBlock(
                        kind = LindoContentBlockKind.ONEBOX,
                        domain = "linux.do",
                        title = "社区主页",
                    ) {
                        Text("Onebox 摘要")
                    }
                    LindoSegmentedControl(
                        options = listOf(
                            LindoSegmentOption("a", "标准", visual = { Text("Aa") }),
                            LindoSegmentOption("b", "紧凑"),
                        ),
                        selected = segSelected,
                        onSelect = { segSelected = it },
                        layout = LindoSegmentLayout.GRID,
                        columns = 2,
                    )
                    LindoTabs(
                        items = listOf(
                            LindoTabItem("latest", "最新", badge = "5"),
                            LindoTabItem("top", "热门"),
                        ),
                        selected = tabSelected,
                        onSelect = { tabSelected = it },
                        leading = { Text("TAB_LEAD") },
                        badgeStyle = LindoTabBadgeStyle.PILL,
                        reserveBadgeWidth = true,
                    )
                    LindoTopicRow(
                        title = "测试点击分类与标签",
                        category = "开发调优",
                        tags = listOf("Claude"),
                        onSelectCategory = { pickedCategory = true },
                        onSelectTag = { pickedTag = it },
                        readDimmed = true,
                        bookmarked = true,
                        watchingLevel = LindoTopicWatchingLevel.WATCHING,
                    )
                    LindoFloorActionBar(
                        size = LindoFloorActionBarSize.COMPACT,
                        reactions = listOf(LindoFloorReaction("🔥", 3, active = true)),
                        onOpenReactionPicker = { reactionPickerOpened = true },
                        extraActions = {
                            LindoButton(text = "加精", onClick = { extraActionClicked = true }, size = LindoButtonSize.SM)
                        },
                    )
                    LindoDatePicker(
                        valueIso = dateStart,
                        onChangeIso = { dateStart = it },
                        mode = LindoDatePickerMode.RANGE,
                        endValueIso = dateEnd,
                        onRangeChange = { s, e -> dateStart = s; dateEnd = e },
                        includeTime = true,
                        timeValue = "09:30",
                        showDayStepper = true,
                        testTag = "lindo.date.range",
                    )
                    LindoTextArea(
                        value = TextFieldValue("CtrlEnterBody"),
                        onValueChange = {},
                        onQuickSubmit = { quickSubmitted = it },
                        testTag = "lindo.textarea.quick",
                    )
                    LindoLoadFailure(
                        title = "行内加载失败",
                        variant = LindoLoadFailureVariant.INLINE,
                        secondaryActionLabel = "切换线路",
                        onSecondaryAction = {},
                    )
                    LindoMetricStrip(
                        items = (1..6).map { LindoMetricItem("m$it", "指标$it", "${it * 10}") },
                        layout = LindoMetricLayout.WRAP_GRID,
                        columns = 3,
                    )
                    LindoSectionHeader(title = "紧凑分组", density = LindoSectionHeaderDensity.COMPACT)
                    LindoChip(label = "圆点胶囊", dotColor = Color.Green)
                    LindoBadge(kind = LindoBadgeKind.COUNT, count = 200, maxCount = 99)
                    LindoToastHost(
                        toasts = listOf(LindoToastItem("t1", "已归档", actionLabel = "撤销", onAction = {}, durationMs = 0L)),
                        position = LindoToastPosition.BOTTOM_LEFT,
                    )
                    LindoCopyAction(text = "primary", secondaryText = "markdown", secondaryLabel = "复制 Markdown")
                    LindoSelect(
                        options = listOf(LindoSelectOption("1", "选项一")),
                        selected = "1",
                        onSelect = {},
                    )
                    LindoDiscreteSlider(
                        steps = listOf(LindoDiscreteStep(1f, "小"), LindoDiscreteStep(2f, "大")),
                        value = 1f,
                        onCommit = {},
                        startLabel = "A-",
                        endLabel = "A+",
                        previewContent = { v -> Text("字号预览:$v") },
                    )
                    LindoAppIconTile(
                        label = "暗色预览",
                        systemDark = true,
                        respectHideMascot = true,
                    )
                }
            }
        }

        // Controlled expandable row
        onNodeWithText("受控展开项").performScrollTo().performClick()
        assertTrue(expandControlled)
        onNodeWithText("受控展开正文").performScrollTo().assertIsDisplayed()

        // Drift & upgrade assertions
        onNodeWithText("BETA").performScrollTo().assertIsDisplayed()
        onNodeWithText("CUSTOM_ILLUST").performScrollTo().assertIsDisplayed()
        onNodeWithText("CUSTOM_BANNER_ACTION").performScrollTo().assertIsDisplayed()
        onNodeWithText("TAB_LEAD").performScrollTo().assertIsDisplayed()
        onNodeWithText("Aa").performScrollTo().assertIsDisplayed()

        // Spoiler reveal
        onNodeWithText("剧透剧透").performScrollTo().performClick()
        onNodeWithText("剧透真相").performScrollTo().assertIsDisplayed()

        // TopicRow category & tag clicks
        onNodeWithText("开发调优").performScrollTo().performClick()
        onNodeWithText("Claude").performScrollTo().performClick()
        assertTrue(pickedCategory)
        assertEquals("Claude", pickedTag)

        // FloorActionBar extraActions + reaction picker
        onNodeWithText("加精").performScrollTo().performClick()
        onNodeWithContentDescription("添加表情回应").performScrollTo().performClick()
        assertTrue(extraActionClicked)
        assertTrue(reactionPickerOpened)

        // DatePicker ±1 day stepper hit target >= 44x44.dp and pure KMP day shift
        onNodeWithTag("lindo.date.range.nextDay")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals("2026-12-26", dateStart)

        // TextArea Ctrl+Enter quick submit
        onNodeWithText("CtrlEnterBody").performScrollTo().performClick()
        onNodeWithText("CtrlEnterBody").performKeyInput {
            withKeyDown(Key.CtrlLeft) {
                pressKey(Key.Enter)
            }
        }
        assertEquals("CtrlEnterBody", quickSubmitted)
    }

    @Test
    fun wave1Upgrades_modalBusy_confirmAlternate_splitPane_and_lightboxMultiImage() = runComposeUiTest {
        var stage by mutableIntStateOf(0)
        var modalDismissed by mutableStateOf(false)
        var alternateClicked by mutableStateOf(false)
        var lightboxIdx by mutableIntStateOf(0)
        var lightboxRetry by mutableIntStateOf(0)
        var resetShown by mutableStateOf(false)

        setContent {
            LindoThemeProvider(reduceMotion = true) {
                when (stage) {
                    0 -> LindoModalShell(
                        open = true,
                        onDismiss = { modalDismissed = true },
                        title = "忙碌防误关弹窗",
                        padding = LindoModalPadding.NONE,
                        busy = true,
                        dirtyGuardBanner = { Text("有未保存修改") },
                        expandable = true,
                        testTag = "lindo.modal.busy",
                    ) {
                        Text("无内边距正文")
                    }
                    1 -> LindoConfirmDialog(
                        open = true,
                        onDismiss = {},
                        onConfirm = {},
                        title = "保存草稿？",
                        alternateLabel = "不保存",
                        onAlternate = { alternateClicked = true },
                        errorText = "同步失败提示",
                    )
                    2 -> LindoImageLightbox(
                        open = true,
                        onDismiss = {},
                        images = listOf(
                            LindoLightboxImage("https://a.test/1.png", caption = "第一张"),
                            LindoLightboxImage("https://a.test/2.png", caption = "第二张"),
                        ),
                        initialIndex = 0,
                        onIndexChange = { lightboxIdx = it },
                        failed = true,
                        onRetry = { lightboxRetry++ },
                    )
                    else -> Column {
                        LindoReorderableList(
                            items = listOf(LindoReorderableItem("a", "A"), LindoReorderableItem("b", "B")),
                            onReorder = {},
                            onReset = {},
                            showResetOnlyWhenDirty = true,
                            isDirty = resetShown,
                        )
                        LindoSplitPane(
                            list = { Text("SPLIT_LIST") },
                            detail = { Text("SPLIT_DETAIL") },
                            resizable = true,
                        )
                    }
                }
            }
        }

        // Stage 0: Busy modal blocks close button & displays dirty guard banner
        onNodeWithText("有未保存修改").assertIsDisplayed()
        onNodeWithContentDescription("关闭弹窗").assertIsNotEnabled()
        assertFalse(modalDismissed)

        // Stage 1: ConfirmDialog 3-button alternate + inline errorText
        stage = 1
        waitForIdle()
        onNodeWithText("同步失败提示").assertIsDisplayed()
        onNodeWithText("不保存").performClick()
        assertTrue(alternateClicked)

        // Stage 2: Lightbox multi-image nav + failed retry
        stage = 2
        waitForIdle()
        onNodeWithText("1 / 2").assertIsDisplayed()
        onNodeWithContentDescription("下一张").performClick()
        assertEquals(1, lightboxIdx)
        onNodeWithText("2 / 2").assertIsDisplayed()
        onNodeWithText("重试加载").performClick()
        assertEquals(1, lightboxRetry)

        // Stage 3: Reorderable dirty-only reset + resizable SplitPane
        stage = 3
        waitForIdle()
        onNodeWithText("SPLIT_LIST").assertIsDisplayed()
        onNodeWithText("SPLIT_DETAIL").assertIsDisplayed()
        resetShown = true
        waitForIdle()
        onNodeWithText("恢复默认顺序").assertIsDisplayed()
    }

    @Test
    fun wave1P1Fixes_siblingTrailingClick_singleImageCaption_and_44dpHorizontalTargets() = runComposeUiTest {
        var spoilerRevealed by mutableStateOf(false)
        var trailingClicks by mutableIntStateOf(0)
        var showSingleLightbox by mutableStateOf(false)
        var badgeClicked by mutableStateOf(false)
        var metricClicked by mutableStateOf(false)

        setContent {
            LindoThemeProvider(reduceMotion = true) {
                Column {
                    LindoContentBlock(
                        kind = LindoContentBlockKind.SPOILER,
                        title = "独立尾部剧透",
                        revealed = spoilerRevealed,
                        onRevealedChange = { spoilerRevealed = it },
                        trailing = {
                            LindoButton(
                                text = "复制来源",
                                onClick = { trailingClicks++ },
                                size = LindoButtonSize.SM,
                                testTag = "lindo.spoiler.trailing",
                            )
                        },
                    ) {
                        Text("剧透隐藏正文")
                    }
                    LindoGrantedBadge(
                        name = "活跃贡献",
                        onClick = { badgeClicked = true },
                        modifier = Modifier.testTag("lindo.granted.clickable"),
                    )
                    LindoMetricStrip(
                        items = listOf(
                            LindoMetricItem("m1", "赞", "1", onClick = { metricClicked = true }),
                        ),
                        layout = LindoMetricLayout.INLINE,
                    )
                    LindoImageLightbox(
                        open = showSingleLightbox,
                        onDismiss = { showSingleLightbox = false },
                        caption = "单图模式说明文字",
                        imageContent = { Text("SINGLE_IMG") },
                    )
                }
            }
        }

        // Trailing button inside SPOILER is a sibling — clicking it must NOT reveal the spoiler
        onNodeWithTag("lindo.spoiler.trailing").performClick()
        assertEquals(1, trailingClicks)
        assertFalse(spoilerRevealed)

        // Clicking spoiler header itself reveals spoiler without re-triggering trailing button
        onNodeWithText("独立尾部剧透").performClick()
        assertTrue(spoilerRevealed)
        assertEquals(1, trailingClicks)

        // GrantedBadge CHIP & inline metric clickable targets >= 44x44.dp
        onNodeWithTag("lindo.granted.clickable")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertTrue(badgeClicked)

        onNodeWithText("赞").performClick()
        assertTrue(metricClicked)

        // Single-image LindoImageLightbox displays top-level caption fallback
        showSingleLightbox = true
        waitForIdle()
        onNodeWithText("单图模式说明文字").assertIsDisplayed()
    }

    @Test
    fun wave2P1_scrubber_openTabs_poll_inlineQuote_and_postHeaderLine() = runComposeUiTest {
        var jumpedFloor by mutableIntStateOf(0)
        var activeTab by mutableStateOf("t1")
        var closedTab by mutableStateOf<String?>(null)
        var closedAll by mutableStateOf(false)
        var selectedPollIds by mutableStateOf(emptySet<String>())
        var voteSubmitted by mutableIntStateOf(0)
        var quoteExpanded by mutableStateOf(false)
        var quoteJumped by mutableStateOf(false)
        var authorClicked by mutableStateOf(false)
        var revisionsOpened by mutableStateOf(false)

        setContent {
            LindoThemeProvider(reduceMotion = true) {
                Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
                    LindoOpenTabsBar(
                        items = listOf(
                            LindoOpenTabItem("t1", "主话题标签", unread = true),
                            LindoOpenTabItem("t2", "第二个标签"),
                        ),
                        activeId = activeTab,
                        onSelect = { activeTab = it },
                        onClose = { closedTab = it },
                        onCloseAll = { closedAll = true },
                        testTag = "lindo.openTabs",
                    )
                    LindoPostHeaderLine(
                        authorName = "jedilus",
                        authorUsername = "jedilus_dev",
                        isOp = true,
                        titleTag = "种子用户",
                        floorNumber = 18,
                        timestamp = "10 分钟前",
                        edited = true,
                        onAuthorClick = { authorClicked = true },
                        onInspectRevisions = { revisionsOpened = true },
                        testTag = "lindo.postHeader",
                    )
                    LindoInlineQuoteCard(
                        authorName = "neo",
                        isOp = true,
                        floorNumber = 1,
                        excerpt = "简短引用摘要",
                        fullContent = "完整展开后的父楼层正文",
                        expanded = quoteExpanded,
                        onExpandedChange = { quoteExpanded = it },
                        onJumpToSource = { quoteJumped = true },
                        testTag = "lindo.inlineQuote",
                    )
                    LindoPollCard(
                        title = "最喜欢的平台",
                        options = listOf(
                            LindoPollOption("a", "Android", votes = 60),
                            LindoPollOption("b", "Desktop", votes = 40),
                        ),
                        selectedIds = selectedPollIds,
                        onToggleOption = { id ->
                            selectedPollIds = if (id in selectedPollIds) emptySet() else setOf(id)
                        },
                        totalVotes = 100,
                        onSubmitVote = { voteSubmitted++ },
                        testTag = "lindo.poll",
                    )
                    LindoFloorScrubberRail(
                        currentFloor = 12,
                        totalFloors = 80,
                        onJumpToFloor = { jumpedFloor = it },
                        variant = LindoFloorScrubberVariant.BOTH,
                        testTag = "lindo.scrubber",
                    )
                }
            }
        }

        // OpenTabsBar sibling select & close >= 44x44.dp
        onNodeWithTag("lindo.openTabs.tab.t2")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals("t2", activeTab)
        onNodeWithTag("lindo.openTabs.tab.t1.close")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals("t1", closedTab)
        onNodeWithTag("lindo.openTabs.closeAll").performClick()
        assertTrue(closedAll)

        // PostHeaderLine sibling author & edited buttons >= 44x44.dp
        onNodeWithTag("lindo.postHeader.author")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        onNodeWithTag("lindo.postHeader.edited")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertTrue(authorClicked)
        assertTrue(revisionsOpened)

        // InlineQuoteCard sibling toggle & jump >= 44x44.dp
        onNodeWithTag("lindo.inlineQuote.toggle")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertTrue(quoteExpanded)
        onNodeWithText("完整展开后的父楼层正文").performScrollTo().assertIsDisplayed()
        onNodeWithTag("lindo.inlineQuote.jump")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertTrue(quoteJumped)

        // PollCard minSelections gating -> select -> submit
        onNodeWithTag("lindo.poll.submit").performScrollTo().assertIsNotEnabled()
        onNodeWithTag("lindo.poll.opt.a").performScrollTo().performClick()
        onNodeWithTag("lindo.poll.submit").performClick()
        assertEquals(1, voteSubmitted)

        // FloorScrubberRail jump-to-bottom + capsule >= 44x44.dp
        onNodeWithTag("lindo.scrubber.bottom")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals(80, jumpedFloor)
        onNodeWithTag("lindo.scrubber.pill")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
    }

    @Test
    fun wave2P1_chatBubble_composerBar_newItemsPill_emojiPicker_tagMultiInput_and_suggestionStrip() = runComposeUiTest {
        var replyClicks by mutableIntStateOf(0)
        var retryClicks by mutableIntStateOf(0)
        var composerText by mutableStateOf("你好")
        var sentCount by mutableIntStateOf(0)
        var newItemsClicked by mutableStateOf(false)
        var newItemsDismissed by mutableStateOf(false)
        var pickedEmoji by mutableStateOf<String?>(null)
        var tags by mutableStateOf(listOf("开源"))
        var pickedSuggestion by mutableStateOf<String?>(null)

        setContent {
            LindoThemeProvider(reduceMotion = true) {
                Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
                    LindoChatBubble(
                        isOwn = true,
                        timestamp = "15:40",
                        dateSeparator = "今天",
                        status = LindoChatMessageStatus.FAILED,
                        replyPreview = LindoChatReplyPreview("neo", "上一条消息"),
                        onRetry = { retryClicks++ },
                        onReply = { replyClicks++ },
                        testTag = "lindo.chatBubble",
                    ) {
                        Text("发送失败的消息")
                    }
                    LindoNewItemsPill(
                        label = "有新消息",
                        count = 128,
                        direction = LindoNewItemsDirection.DOWN,
                        bottomClearance = 12.dp,
                        onClick = { newItemsClicked = true },
                        onDismiss = { newItemsDismissed = true },
                        testTag = "lindo.newItems",
                    )
                    LindoChatComposerBar(
                        value = composerText,
                        onChange = { composerText = it },
                        onSend = { sentCount++ },
                        replyPreview = LindoChatReplyPreview("neo", "引用草稿"),
                        onCancelReply = {},
                        testTag = "lindo.chatComposer",
                    )
                    LindoEmojiPicker(
                        groups = listOf(
                            LindoEmojiGroup(
                                id = "smileys",
                                label = "表情",
                                icon = LindoIcons.Smile,
                                items = listOf(
                                    LindoEmojiItem("e1", ":rocket:", label = "火箭", unicode = "🚀"),
                                    LindoEmojiItem("e2", ":fire:", label = "火焰", unicode = "🔥"),
                                ),
                            ),
                        ),
                        onSelect = { pickedEmoji = it.code },
                        searchDebounceMs = 0L,
                        testTag = "lindo.emojiPicker",
                    )
                    LindoTagMultiInput(
                        tags = tags,
                        onChange = { tags = it },
                        suggestions = listOf("开源", "AI", "教程"),
                        maxTags = 3,
                        testTag = "lindo.tagMulti",
                    )
                    LindoSuggestionStrip(
                        items = listOf(
                            LindoSuggestionItem("s1", "@neo", secondary = "站长", kind = LindoSuggestionKind.MENTION),
                            LindoSuggestionItem("s2", "/poll", secondary = "插入投票", kind = LindoSuggestionKind.COMMAND),
                        ),
                        onSelect = { pickedSuggestion = it.id },
                        presentation = LindoSuggestionPresentation.STRIP,
                        testTag = "lindo.suggestion",
                    )
                }
            }
        }

        // ChatBubble retry & reply >= 44x44.dp
        onNodeWithText("今天").performScrollTo().assertIsDisplayed()
        onNodeWithTag("lindo.chatBubble.retry")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        onNodeWithTag("lindo.chatBubble.reply")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals(1, retryClicks)
        assertEquals(1, replyClicks)

        // NewItemsPill (LD-224) sibling action & dismiss >= 44x44.dp + 99+ cap
        onNodeWithText("99+").performScrollTo().assertIsDisplayed()
        onNodeWithTag("lindo.newItems.action")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        onNodeWithTag("lindo.newItems.dismiss")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertTrue(newItemsClicked)
        assertTrue(newItemsDismissed)

        // ChatComposerBar send button >= 44x44.dp
        onNodeWithTag("lindo.chatComposer.send")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals(1, sentCount)

        // EmojiPicker cell >= 44x44.dp
        onNodeWithTag("lindo.emojiPicker.item.e1")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals(":rocket:", pickedEmoji)

        // TagMultiInput adds suggestion & deduplicates existing "开源"
        onNodeWithTag("lindo.tagMulti.sug.AI").performScrollTo().performClick()
        assertEquals(listOf("开源", "AI"), tags)

        // SuggestionStrip chip >= 44x44.dp
        onNodeWithTag("lindo.suggestion.item.s2")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals("s2", pickedSuggestion)
    }

    @Test
    fun wave2P1_typographyPanel_tocPanel_revisionDiff_dataTable_and_accordion() = runComposeUiTest {
        var fontFamily by mutableStateOf(LindoReaderFontFamily.SYSTEM)
        var fontStep by mutableIntStateOf(2)
        var readingWidth by mutableStateOf(LindoReaderWidth.STANDARD)
        var paperTheme by mutableStateOf(LindoReaderPaperTheme.THEME)
        var selectedTocId by mutableStateOf<String?>(null)
        var revVersion by mutableIntStateOf(2)
        var expandedKeys by mutableStateOf(setOf("g1"))

        setContent {
            LindoThemeProvider(reduceMotion = true) {
                Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
                    LindoTypographyPanel(
                        fontFamily = fontFamily,
                        onFontFamilyChange = { fontFamily = it },
                        fontStep = fontStep,
                        onFontStepChange = { fontStep = it },
                        readingWidth = readingWidth,
                        onReadingWidthChange = { readingWidth = it },
                        paperTheme = paperTheme,
                        onPaperThemeChange = { paperTheme = it },
                        onReset = {
                            fontFamily = LindoReaderFontFamily.SYSTEM
                            fontStep = 2
                            paperTheme = LindoReaderPaperTheme.THEME
                        },
                        testTag = "lindo.typography",
                    )
                    LindoTocPanel(
                        headings = listOf(
                            LindoTocHeading("h1", "第一章 背景", level = 1, floorNumber = 1),
                            LindoTocHeading("h2", "1.1 细节", level = 2, floorNumber = 5),
                        ),
                        activeId = selectedTocId,
                        onSelect = { selectedTocId = it.id },
                        testTag = "lindo.toc",
                    )
                    LindoRevisionDiffView(
                        currentVersion = revVersion,
                        totalVersions = 3,
                        onVersionChange = { revVersion = it },
                        authorName = "jedilus",
                        timestamp = "12-25 15:00",
                        editReason = "修正措辞",
                        bodyDiff = listOf(
                            LindoDiffSegment(LindoDiffSegmentKind.UNCHANGED, "原句 "),
                            LindoDiffSegment(LindoDiffSegmentKind.REMOVED, "旧词"),
                            LindoDiffSegment(LindoDiffSegmentKind.ADDED, "新词"),
                        ),
                        testTag = "lindo.diff",
                    )
                    LindoDataTable(
                        caption = "性能对照",
                        columns = listOf(
                            LindoTableColumn("platform", "平台"),
                            LindoTableColumn("count", "组件数", align = LindoTableAlign.END),
                        ),
                        rows = listOf(
                            LindoTableRow("r1", listOf("Compose", "84")),
                            LindoTableRow("r2", listOf("SwiftUI", "84")),
                        ),
                        striped = true,
                        testTag = "lindo.table",
                    )
                    LindoAccordion(
                        items = listOf(
                            LindoAccordionItem("g1", "网络与代理", summaryText = "代理详细说明"),
                            LindoAccordionItem("g2", "外观与排版", subtitle = "字号与主题", summaryText = "排版详细说明"),
                        ),
                        expandedKeys = expandedKeys,
                        onExpandedKeysChange = { expandedKeys = it },
                        allowMultiple = false,
                        testTag = "lindo.accordion",
                    )
                }
            }
        }

        // TypographyPanel A+/Sepia buttons >= 44x44.dp
        onNodeWithTag("lindo.typography.stepInc")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals(3, fontStep)
        onNodeWithTag("lindo.typography.paper.sepia")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals(LindoReaderPaperTheme.SEPIA, paperTheme)

        // TocPanel select >= 44x44.dp
        onNodeWithTag("lindo.toc.item.h2")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals("h2", selectedTocId)

        // RevisionDiffView pager >= 44x44.dp
        onNodeWithText("第 2 / 3 版").performScrollTo().assertIsDisplayed()
        onNodeWithTag("lindo.diff.next")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals(3, revVersion)

        // DataTable caption & rows displayed
        onNodeWithText("性能对照").performScrollTo().assertIsDisplayed()
        onNodeWithText("Compose").performScrollTo().assertIsDisplayed()

        // Accordion single-expanded (`allowMultiple = false`)
        onNodeWithText("代理详细说明").performScrollTo().assertIsDisplayed()
        onNodeWithTag("lindo.accordion.g2")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals(setOf("g2"), expandedKeys)
        onNodeWithText("排版详细说明").performScrollTo().assertIsDisplayed()
    }

    @Test
    fun wave2P1Fixes_composerCanSendGuard_emojiTabPreservation_openTabsSubtitle_and_loadingPager() = runComposeUiTest {
        var sentClicks by mutableIntStateOf(0)
        var recentEmojis by mutableStateOf(listOf(LindoEmojiItem("r1", ":star:", unicode = "⭐")))
        var pickedInGroup by mutableStateOf<String?>(null)

        setContent {
            LindoThemeProvider(reduceMotion = true) {
                Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
                    LindoChatComposerBar(
                        value = "",
                        onChange = {},
                        onSend = { sentClicks++ },
                        canSend = true,
                        enabled = false,
                        testTag = "lindo.composer.disabled",
                    )
                    LindoChatComposerBar(
                        value = "",
                        onChange = {},
                        onSend = { sentClicks++ },
                        canSend = true,
                        sending = true,
                        testTag = "lindo.composer.sending",
                    )
                    LindoEmojiPicker(
                        groups = listOf(
                            LindoEmojiGroup(
                                id = "objects",
                                label = "物品",
                                items = listOf(LindoEmojiItem("o1", ":wrench:", label = "扳手", unicode = "🔧")),
                            ),
                        ),
                        recentItems = recentEmojis,
                        onSelect = { item ->
                            pickedInGroup = item.id
                            recentEmojis = listOf(item) + recentEmojis
                        },
                        showSearch = false,
                        testTag = "lindo.emoji.keepTab",
                    )
                    LindoOpenTabsBar(
                        items = listOf(
                            LindoOpenTabItem("p1", "置顶一", subtitle = "副标题一", pinned = true),
                            LindoOpenTabItem("p2", "置顶二", pinned = true),
                        ),
                        activeId = "p1",
                        onSelect = {},
                        onCloseAll = {},
                        testTag = "lindo.tabs.pinned",
                    )
                    LindoSuggestionStrip(
                        items = listOf(
                            LindoSuggestionItem("c1", "/poll", secondary = "投票", badgeText = "命令", kind = LindoSuggestionKind.COMMAND),
                        ),
                        onSelect = {},
                        presentation = LindoSuggestionPresentation.STRIP,
                        testTag = "lindo.sug.badge",
                    )
                    LindoRevisionDiffView(
                        currentVersion = 2,
                        totalVersions = 3,
                        onVersionChange = {},
                        bodyDiff = emptyList(),
                        loading = true,
                        testTag = "lindo.diff.loading",
                    )
                    LindoDataTable(
                        columns = listOf(LindoTableColumn("k", "列一"), LindoTableColumn("v", "列二")),
                        rows = emptyList(),
                        emptyLabel = "空表提示",
                        testTag = "lindo.table.empty",
                    )
                }
            }
        }

        // 1. Explicit canSend=true must NOT bypass enabled=false or sending=true
        onNodeWithTag("lindo.composer.disabled.send").performScrollTo().assertIsNotEnabled()
        onNodeWithTag("lindo.composer.sending.send").performScrollTo().assertIsNotEnabled()
        assertEquals(0, sentClicks)

        // 2. Switching to "objects" group and updating recentItems keeps "objects" tab selected
        onNodeWithTag("lindo.emoji.keepTab.group.objects").performScrollTo().performClick()
        onNodeWithTag("lindo.emoji.keepTab.item.o1").performScrollTo().performClick()
        assertEquals("o1", pickedInGroup)
        onNodeWithTag("lindo.emoji.keepTab.item.o1").assertIsDisplayed()

        // 3. OpenTabsBar renders subtitle and hides Close All when all tabs are pinned (non-closable)
        onNodeWithText("副标题一").performScrollTo().assertIsDisplayed()
        onNodeWithTag("lindo.tabs.pinned.closeAll").assertDoesNotExist()

        // 4. SuggestionStrip renders badgeText in STRIP mode
        onNodeWithText("命令").performScrollTo().assertIsDisplayed()

        // 5. RevisionDiffView disables prev/next when loading
        onNodeWithTag("lindo.diff.loading.prev").performScrollTo().assertIsNotEnabled()
        onNodeWithTag("lindo.diff.loading.next").performScrollTo().assertIsNotEnabled()

        // 6. DataTable empty state displays properly
        onNodeWithText("空表提示").performScrollTo().assertIsDisplayed()
    }

    @Test
    fun wave3P2_dateRangeBar_sideRail_quickEntryTile_pullRefresh_and_findBar() = runComposeUiTest {
        var appliedRange by mutableStateOf<Pair<String, String>?>(null)
        var railActive by mutableStateOf("home")
        var railCollapsed by mutableStateOf(false)
        var flyoutOpen by mutableStateOf(true)
        var tileClicks by mutableIntStateOf(0)
        var findQuery by mutableStateOf("Lindo")
        var findTotal by mutableIntStateOf(5)
        var findActive by mutableIntStateOf(2)
        var findCase by mutableStateOf(false)
        var findPrevCount by mutableIntStateOf(0)
        var findNextCount by mutableIntStateOf(0)
        var findClosed by mutableStateOf(false)

        setContent {
            LindoThemeProvider(reduceMotion = true) {
                Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
                    LindoDateRangeBar(
                        afterIso = "2026-12-20",
                        beforeIso = "2026-12-20",
                        presets = listOf(
                            LindoDateRangePreset("7d", "近 7 天", "2026-12-18", "2026-12-25"),
                        ),
                        applyOnPreset = false,
                        onApply = { a, b -> appliedRange = a to b },
                        testTag = "w3.dateRange",
                    )
                    LindoSideRail(
                        items = listOf(
                            LindoSideRailItem("home", "首页", icon = LindoIcons.Home, badgeCount = 3),
                            LindoSideRailItem("inbox", "消息", icon = LindoIcons.Bell, badgeDot = true),
                        ),
                        activeKey = railActive,
                        onSelect = { railActive = it },
                        collapsed = railCollapsed,
                        onToggleCollapse = { railCollapsed = !railCollapsed },
                        flyoutOpen = flyoutOpen,
                        flyoutContent = { Text("侧栏浮层内容") },
                        onCloseFlyout = { flyoutOpen = false },
                        modifier = Modifier.height(180.dp),
                        testTag = "w3.rail",
                    )
                    LindoQuickEntryTile(
                        title = "我的书签",
                        subtitle = "精选内容",
                        icon = LindoIcons.Bookmark,
                        badgeCount = 120,
                        onClick = { tileClicks++ },
                        testTag = "w3.tile",
                    )
                    LindoPullRefreshContainer(
                        refreshing = true,
                        onRefresh = {},
                        newItemsPillSlot = {
                            LindoNewItemsPill(label = "有新话题", count = 4, onClick = {})
                        },
                        testTag = "w3.pull",
                    ) {
                        Text("下拉容器正文")
                    }
                    LindoInTopicFindBar(
                        query = findQuery,
                        onQueryChange = { findQuery = it },
                        activeMatch = findActive,
                        totalMatches = findTotal,
                        caseSensitive = findCase,
                        onToggleCaseSensitive = { findCase = !findCase },
                        onPrev = { findPrevCount++ },
                        onNext = { findNextCount++ },
                        onClose = { findClosed = true },
                        testTag = "w3.find",
                    )
                }
            }
        }

        // 1. DateRangeBar: 429-safe stepping does NOT call onApply; inverted range disables Apply
        onNodeWithTag("w3.dateRange.after.nextDay")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals(null, appliedRange)
        onNodeWithTag("w3.dateRange.error").performScrollTo().assertIsDisplayed()
        onNodeWithTag("w3.dateRange.apply").assertIsNotEnabled()

        // Selecting preset updates draft without auto-applying, then explicit Apply fires (after, before)
        onNodeWithTag("w3.dateRange.preset.7d").performScrollTo().performClick()
        assertEquals(null, appliedRange)
        onNodeWithTag("w3.dateRange.apply").performScrollTo().performClick()
        assertEquals("2026-12-18" to "2026-12-25", appliedRange)

        // 2. SideRail: >= 44x44.dp targets, item selection, collapse & flyout close
        onNodeWithText("侧栏浮层内容").performScrollTo().assertIsDisplayed()
        onNodeWithTag("w3.rail.flyout.close")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertFalse(flyoutOpen)
        onNodeWithTag("w3.rail.item.inbox")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals("inbox", railActive)
        onNodeWithTag("w3.rail.toggle")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertTrue(railCollapsed)

        // 3. QuickEntryTile: >= 44x60.dp (with subtitle), 99+ cap & click
        onNodeWithTag("w3.tile")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(60.dp)
            .performClick()
        assertEquals(1, tileClicks)
        onNodeWithText("99+").assertIsDisplayed()

        // 4. PullRefreshContainer: renders indicator, newItemsPillSlot & content
        onNodeWithTag("w3.pull.indicator").performScrollTo().assertIsDisplayed()
        onNodeWithText("有新话题").performScrollTo().assertIsDisplayed()
        onNodeWithText("下拉容器正文").performScrollTo().assertIsDisplayed()

        // 5. InTopicFindBar: counter, >= 44x44.dp controls, callbacks & zero-match state
        onNodeWithTag("w3.find.counter").performScrollTo().assertIsDisplayed()
        onNodeWithText("2/5").assertIsDisplayed()
        onNodeWithTag("w3.find.case")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertTrue(findCase)
        onNodeWithTag("w3.find.prev")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        onNodeWithTag("w3.find.next")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        onNodeWithTag("w3.find.close")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals(1, findPrevCount)
        assertEquals(1, findNextCount)
        assertTrue(findClosed)

        findTotal = 0
        findActive = 0
        waitForIdle()
        onNodeWithText("无匹配").performScrollTo().assertIsDisplayed()
        onNodeWithTag("w3.find.prev").assertIsNotEnabled()
        onNodeWithTag("w3.find.next").assertIsNotEnabled()
    }

    @Test
    fun wave3P2_floatingEdgeFab_earlierRepliesDivider_actionSheet_and_inlineConfirmBar() = runComposeUiTest {
        var fabClicks by mutableIntStateOf(0)
        var fabLoading by mutableStateOf(false)
        var earlierState by mutableStateOf(LindoEarlierRepliesState.IDLE)
        var earlierLoads by mutableIntStateOf(0)
        var earlierRetries by mutableIntStateOf(0)
        var sheetOpen by mutableStateOf(true)
        var onlyOp by mutableStateOf(false)
        var actionFired by mutableStateOf(false)
        var confirmBusy by mutableStateOf(true)
        var confirmCount by mutableIntStateOf(0)
        var cancelCount by mutableIntStateOf(0)

        setContent {
            LindoThemeProvider(reduceMotion = true) {
                Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
                    LindoFloatingEdgeFab(
                        edge = LindoFabEdge.RIGHT,
                        loading = fabLoading,
                        onClick = { fabClicks++ },
                        testTag = "w3.fab",
                    )
                    LindoEarlierRepliesDivider(
                        state = earlierState,
                        remainingCount = 12,
                        delayMs = 140L,
                        onLoadEarlier = { earlierLoads++ },
                        onRetry = { earlierRetries++ },
                        testTag = "w3.earlier",
                    )
                    LindoInlineConfirmBar(
                        message = "确定要移除此收藏？",
                        description = "移除后可在历史记录重新找回",
                        busy = confirmBusy,
                        onConfirm = { confirmCount++ },
                        onCancel = { cancelCount++ },
                        testTag = "w3.confirm",
                    )
                }
                LindoActionSheet(
                    open = sheetOpen,
                    onDismiss = { sheetOpen = false },
                    title = "话题操作",
                    cancelLabel = "取消",
                    items = listOf(
                        LindoActionSheetItem(
                            id = "onlyOp",
                            title = "仅看楼主",
                            subtitle = "过滤其他楼层回复",
                            kind = LindoActionSheetItemKind.TOGGLE,
                            checked = onlyOp,
                            onToggle = { onlyOp = it },
                        ),
                        LindoActionSheetItem(
                            id = "copyLink",
                            title = "复制链接",
                            icon = LindoIcons.Link,
                            onSelect = { actionFired = true },
                        ),
                    ),
                    testTag = "w3.sheet",
                )
            }
        }

        // 1. ActionSheet: TOGGLE row flips checked and stays open; ACTION row fires & auto-closes
        onNodeWithTag("w3.sheet.item.onlyOp")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(48.dp)
            .performClick()
        assertTrue(onlyOp)
        assertTrue(sheetOpen)
        onNodeWithTag("w3.sheet.item.copyLink")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(48.dp)
            .performClick()
        assertTrue(actionFired)
        assertFalse(sheetOpen)

        // 2. FloatingEdgeFab: >= 44x44.dp, click fires when idle, blocked when loading
        onNodeWithTag("w3.fab")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals(1, fabClicks)
        fabLoading = true
        waitForIdle()
        onNodeWithTag("w3.fab").assertIsNotEnabled()

        // 3. EarlierRepliesDivider: IDLE -> LOADING anti-flash 140ms delay -> ERROR retry
        onNodeWithTag("w3.earlier.trigger")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals(1, earlierLoads)
        mainClock.autoAdvance = false
        earlierState = LindoEarlierRepliesState.LOADING
        mainClock.advanceTimeByFrame()
        onNodeWithTag("w3.earlier.loading").assertDoesNotExist()
        mainClock.advanceTimeBy(160L)
        mainClock.advanceTimeByFrame()
        onNodeWithTag("w3.earlier.loading").assertIsDisplayed()
        mainClock.autoAdvance = true
        earlierState = LindoEarlierRepliesState.ERROR
        waitForIdle()
        onNodeWithTag("w3.earlier.retry")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals(1, earlierRetries)

        // 4. InlineConfirmBar: busy disables cancel & confirm; idle allows both callbacks
        onNodeWithTag("w3.confirm.cancel").performScrollTo().assertIsNotEnabled()
        onNodeWithTag("w3.confirm.confirm").assertIsNotEnabled()
        confirmBusy = false
        waitForIdle()
        onNodeWithTag("w3.confirm.cancel").performScrollTo().performClick()
        onNodeWithTag("w3.confirm.confirm").performScrollTo().performClick()
        assertEquals(1, cancelCount)
        assertEquals(1, confirmCount)
    }

    @Test
    fun wave3P2_pinnedTopicsBar_topicMapStrip_reactionPicker_attachmentCard_activityRow_and_shortcutGuide() = runComposeUiTest {
        var pickedPinned by mutableStateOf<String?>(null)
        var pickedParticipant by mutableStateOf<String?>(null)
        var openedLink by mutableStateOf<String?>(null)
        var pickedReaction by mutableStateOf<String?>(null)
        var reactionClosed by mutableStateOf(false)
        var fileClicks by mutableIntStateOf(0)
        var fileRemoves by mutableIntStateOf(0)
        var imgRetries by mutableIntStateOf(0)
        var imgRemoves by mutableIntStateOf(0)
        var rowClicks by mutableIntStateOf(0)
        var rowTrailingClicks by mutableIntStateOf(0)

        setContent {
            LindoThemeProvider(reduceMotion = true) {
                Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
                    LindoPinnedTopicsBar(
                        items = listOf(
                            LindoPinnedTopicItem("p1", "置顶公告一", unread = true, category = "公告"),
                            LindoPinnedTopicItem("p2", "置顶公告二", category = "指南", timeAgo = "2小时前"),
                        ),
                        onSelect = { pickedPinned = it.id },
                        testTag = "w3.pinned",
                    )
                    LindoTopicMapStrip(
                        metrics = listOf(
                            LindoMetricItem("r", "回复", "88"),
                            LindoMetricItem("v", "浏览", "3.2k"),
                        ),
                        participants = listOf(
                            LindoTopicParticipant("neo", "Neo", postCount = 14),
                        ),
                        onSelectParticipant = { pickedParticipant = it },
                        links = listOf(
                            LindoTopicPopularLink("https://linux.do", "LINUX DO 主站", domain = "linux.do", clicks = 42),
                        ),
                        onOpenLink = { openedLink = it },
                        testTag = "w3.topicMap",
                    )
                    LindoReactionPicker(
                        options = listOf(
                            LindoReactionOption("heart", "❤️", "喜欢", count = 9),
                            LindoReactionOption("rocket", "🚀", "起飞", count = 4),
                        ),
                        selectedId = pickedReaction,
                        onSelect = { pickedReaction = it.id },
                        onClose = { reactionClosed = true },
                        testTag = "w3.reaction",
                    )
                    LindoFileAttachmentCard(
                        kind = LindoAttachmentKind.FILE,
                        fileName = "design-contract.md",
                        fileSizeLabel = "24 KB",
                        onClick = { fileClicks++ },
                        onRemove = { fileRemoves++ },
                        testTag = "w3.attachFile",
                    )
                    LindoFileAttachmentCard(
                        kind = LindoAttachmentKind.IMAGE,
                        fileName = "preview.png",
                        state = LindoAttachmentState.FAILED,
                        errorText = "网络超时",
                        onRetry = { imgRetries++ },
                        onRemove = { imgRemoves++ },
                        testTag = "w3.attachImg",
                    )
                    LindoActivityRow(
                        title = "收到一条新回复",
                        metaText = "3 分钟前 · 技术讨论",
                        excerpt = "这里是一段两行截断的摘要预览。",
                        unread = true,
                        selected = true,
                        onClick = { rowClicks++ },
                        trailing = {
                            LindoButton(
                                text = "已读",
                                onClick = { rowTrailingClicks++ },
                                size = LindoButtonSize.SM,
                                testTag = "w3.activity.trailingBtn",
                            )
                        },
                        testTag = "w3.activity",
                    )
                    LindoShortcutGuide(
                        title = "键盘快捷键",
                        groups = listOf(
                            LindoShortcutGroup(
                                id = "reader",
                                title = "阅读器",
                                items = listOf(
                                    LindoShortcutEntry("find", "帖内查找", listOf("⌘", "F"), "打开页内搜索条"),
                                ),
                            ),
                        ),
                        testTag = "w3.shortcuts",
                    )
                    LindoShortcutGuide(
                        groups = emptyList(),
                        emptyLabel = "当前页面无快捷键",
                        testTag = "w3.shortcutsEmpty",
                    )
                }
            }
        }

        // 1. PinnedTopicsBar: collapsed -> expand -> select
        onNodeWithText("2 置顶").performScrollTo().assertIsDisplayed()
        onNodeWithTag("w3.pinned.header")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        onNodeWithTag("w3.pinned.item.p2")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals("p2", pickedPinned)

        // 2. TopicMapStrip: participant click & collapsible links
        onNodeWithTag("w3.topicMap.participant.neo")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals("neo", pickedParticipant)
        onNodeWithTag("w3.topicMap.linksToggle")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        onNodeWithTag("w3.topicMap.link.0")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals("https://linux.do", openedLink)

        // 3. ReactionPicker: >= 44x44.dp option & sibling close
        onNodeWithTag("w3.reaction.option.rocket")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals("rocket", pickedReaction)
        onNodeWithTag("w3.reaction.close")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertTrue(reactionClosed)

        // 4. FileAttachmentCard: strict sibling body/remove & failed image retry/remove
        onNodeWithTag("w3.attachFile.remove")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals(0, fileClicks)
        assertEquals(1, fileRemoves)
        onNodeWithTag("w3.attachFile.body").performClick()
        assertEquals(1, fileClicks)
        onNodeWithTag("w3.attachImg.retry")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        onNodeWithTag("w3.attachImg.remove")
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals(1, imgRetries)
        assertEquals(1, imgRemoves)

        // 5. ActivityRow: strict sibling trailing button never triggers body onClick
        onNodeWithTag("w3.activity.trailingBtn").performScrollTo().performClick()
        assertEquals(0, rowClicks)
        assertEquals(1, rowTrailingClicks)
        onNodeWithTag("w3.activity.body").performScrollTo().performClick()
        assertEquals(1, rowClicks)

        // 6. ShortcutGuide: renders entries & empty state cleanly
        onNodeWithText("帖内查找").performScrollTo().assertIsDisplayed()
        onNodeWithText("⌘").performScrollTo().assertIsDisplayed()
        onNodeWithText("当前页面无快捷键").performScrollTo().assertIsDisplayed()
    }

    @Test
    fun wave3P2_floatingEdgeFab_boundedDragSnapsEdge_andSuppressesAccidentalClick() = runComposeUiTest {
        var clicks by mutableIntStateOf(0)
        var snappedEdge by mutableStateOf(LindoFabEdge.RIGHT)
        var snappedRatio by mutableStateOf(0.5f)
        var edgeCallbacks by mutableIntStateOf(0)

        setContent {
            LindoThemeProvider(reduceMotion = true) {
                Box(modifier = Modifier.size(width = 320.dp, height = 400.dp)) {
                    LindoFloatingEdgeFab(
                        edge = snappedEdge,
                        yRatio = snappedRatio,
                        onEdgeChange = { edge, ratio ->
                            edgeCallbacks++
                            snappedEdge = edge
                            snappedRatio = ratio
                        },
                        onClick = { clicks++ },
                        testTag = "w3.dragFab",
                    )
                }
            }
        }

        // Dragging across the bounded canvas snaps RIGHT -> LEFT and suppresses accidental click
        onNodeWithTag("w3.dragFab").performTouchInput {
            swipeLeft(startX = centerX, endX = centerX - 240f, durationMillis = 120L)
        }
        waitForIdle()
        assertEquals(1, edgeCallbacks)
        assertEquals(LindoFabEdge.LEFT, snappedEdge)
        assertEquals(0, clicks)

        // Plain click after drag still works normally
        onNodeWithTag("w3.dragFab").performClick()
        assertEquals(1, clicks)
    }

    @Test
    fun wave3P2Fixes_invalidIsoBlocksApply_longErrorKeepsRetryVisible_and_findBarImeSearch() = runComposeUiTest {
        var appliedRange by mutableStateOf<Pair<String, String>?>(null)
        var longRetryClicks by mutableIntStateOf(0)
        var findQuery by mutableStateOf("Lindo")
        var findTotal by mutableIntStateOf(4)
        var findNextClicks by mutableIntStateOf(0)

        setContent {
            LindoThemeProvider(reduceMotion = true) {
                Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
                    LindoDateRangeBar(
                        afterIso = "2026-12-18",
                        beforeIso = "2026-12-25",
                        onApply = { a, b -> appliedRange = a to b },
                        testTag = "w3fix.dateRange",
                    )
                    Box(modifier = Modifier.width(260.dp)) {
                        LindoEarlierRepliesDivider(
                            state = LindoEarlierRepliesState.ERROR,
                            errorText = "这是一段非常非常非常长的网络错误提示文案，用于验证窄屏下不会把重试按钮挤出屏幕",
                            onRetry = { longRetryClicks++ },
                            testTag = "w3fix.earlierLong",
                        )
                    }
                    LindoInTopicFindBar(
                        query = findQuery,
                        onQueryChange = { findQuery = it },
                        activeMatch = 1,
                        totalMatches = findTotal,
                        onPrev = {},
                        onNext = { findNextClicks++ },
                        onClose = {},
                        testTag = "w3fix.find",
                    )
                }
            }
        }

        // 1. Partial or calendar-invalid ISO input disables Apply and never emits invalid strings
        onNodeWithTag("w3fix.dateRange.after").performScrollTo().performTextReplacement("2026-12")
        onNodeWithTag("w3fix.dateRange.error").performScrollTo().assertIsDisplayed()
        onNodeWithTag("w3fix.dateRange.apply").assertIsNotEnabled()

        onNodeWithTag("w3fix.dateRange.after").performTextReplacement("2026-02-30")
        onNodeWithTag("w3fix.dateRange.apply").assertIsNotEnabled()
        assertEquals(null, appliedRange)

        onNodeWithTag("w3fix.dateRange.after").performTextReplacement("2026-12-19")
        onNodeWithTag("w3fix.dateRange.apply").performClick()
        assertEquals("2026-12-19" to "2026-12-25", appliedRange)

        // 2. Narrow container + long errorText keeps retry CTA fully visible & >= 44x44.dp
        onNodeWithTag("w3fix.earlierLong.retry")
            .performScrollTo()
            .assertIsDisplayed()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals(1, longRetryClicks)

        // 3. Soft-keyboard ImeAction.Search advances to next match when matches > 0, no-op when 0
        onNodeWithTag("w3fix.find.input").performScrollTo().performImeAction()
        assertEquals(1, findNextClicks)
        findTotal = 0
        waitForIdle()
        onNodeWithTag("w3fix.find.input").performImeAction()
        assertEquals(1, findNextClicks)
    }

    @Test
    fun phase3VisualAndRcFixes_bareSwitch44dp_singleSwitchRole_parseHost_railPrimaryAction_and_bottomNavLabel() = runComposeUiTest {
        // 1. Batch B P2: parseHostFallback handles uppercase schemes and protocol-relative URLs
        assertEquals("EXAMPLE.COM", parseHostFallback("HTTPS://EXAMPLE.COM/topic/1?raw=1"))
        assertEquals("foo.bar", parseHostFallback("HTTP://foo.bar#section"))
        assertEquals("cdn.linux.do", parseHostFallback("//cdn.linux.do/avatar.png"))
        assertEquals("外部站点", parseHostFallback("   "))

        var bareChecked by mutableStateOf(false)
        var sheetOpen by mutableStateOf(true)
        var sheetToggleChecked by mutableStateOf(false)
        var primaryClicks by mutableIntStateOf(0)
        var centerClicks by mutableIntStateOf(0)
        var pollShowResults by mutableStateOf(false)

        setContent {
            LindoThemeProvider(reduceMotion = true) {
                Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
                    LindoSwitch(
                        checked = bareChecked,
                        onCheckedChange = { bareChecked = it },
                        label = "纯开关",
                        testTag = "p3.bareSwitch",
                    )
                    LindoSideRail(
                        items = listOf(
                            LindoSideRailItem("home", "首页", icon = LindoIcons.Home, badgeCount = 128),
                            LindoSideRailItem("discover", "发现", icon = LindoIcons.Compass),
                        ),
                        activeKey = "home",
                        onSelect = {},
                        layout = LindoSideRailLayout.RAIL,
                        primaryAction = LindoSideRailPrimaryAction(
                            label = "发布",
                            onClick = { primaryClicks++ },
                            testTag = "p3.rail.publish",
                        ),
                        modifier = Modifier.height(240.dp),
                        testTag = "p3.rail",
                    )
                    LindoBottomNavBar(
                        items = listOf(
                            LindoBottomNavItem("home", "首页", icon = LindoIcons.Home),
                            LindoBottomNavItem("mine", "我的", icon = LindoIcons.User, badgeCount = 5),
                        ),
                        activeKey = "home",
                        onSelect = {},
                        centerAction = LindoBottomNavCenterAction(
                            label = "发帖",
                            onAction = { centerClicks++ },
                        ),
                        testTag = "p3.bottomNav",
                    )
                    LindoQuickEntryTile(
                        title = "单行入口",
                        icon = LindoIcons.Compass,
                        onClick = {},
                        testTag = "p3.singleLineTile",
                    )
                    LindoPollCard(
                        title = "单选视觉验证",
                        options = listOf(LindoPollOption("a", "选项一", votes = 10)),
                        selectedIds = setOf("a"),
                        onToggleOption = {},
                        showResults = pollShowResults,
                        onToggleResults = { pollShowResults = !pollShowResults },
                        testTag = "p3.poll",
                    )
                }
                LindoActionSheet(
                    open = sheetOpen,
                    onDismiss = { sheetOpen = false },
                    title = "单语义开关验证",
                    items = listOf(
                        LindoActionSheetItem(
                            id = "darkMode",
                            title = "护眼模式",
                            kind = LindoActionSheetItemKind.TOGGLE,
                            checked = sheetToggleChecked,
                            onToggle = { sheetToggleChecked = it },
                        ),
                    ),
                    testTag = "p3.sheet",
                )
            }
        }

        // 2. Batch B P2: LindoActionSheet TOGGLE row emits exactly 1 Role.Switch semantics node inside dialog
        val switchRoleMatcher = SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Switch)
        onAllNodes(switchRoleMatcher and hasAnyAncestor(isDialog())).assertCountEquals(1)
        onNodeWithTag("p3.sheet.item.darkMode").performClick()
        assertTrue(sheetToggleChecked)
        assertTrue(sheetOpen)
        sheetOpen = false
        waitForIdle()

        // 3. Batch A P1: bare LindoSwitch enforces >= 44x44.dp touch target
        onNodeWithTag("p3.bareSwitch")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertTrue(bareChecked)

        // 4. V1: LindoSideRail default RAIL layout with circular primaryAction & crimson 99+ pill
        onNodeWithTag("p3.rail.publish")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(44.dp)
            .performClick()
        assertEquals(1, primaryClicks)
        onNodeWithText("99+").assertIsDisplayed()

        // 5. V2: LindoBottomNavBar restores center action label ("发帖")
        onNodeWithText("发帖").performScrollTo().assertIsDisplayed().performClick()
        assertEquals(1, centerClicks)

        // 6. Tier-2: single-line QuickEntryTile >= 44x48.dp
        onNodeWithTag("p3.singleLineTile")
            .performScrollTo()
            .assertWidthIsAtLeast(44.dp)
            .assertHeightIsAtLeast(48.dp)

        // 7. V6: LindoPollCard header results toggle
        onNodeWithTag("p3.poll.results").performScrollTo().performClick()
        assertTrue(pollShowResults)
    }
}
