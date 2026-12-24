package do_.linux.lindoui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.assertHeightIsAtLeast
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertWidthIsAtLeast
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.runComposeUiTest
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.forms.LindoCheckbox
import do_.linux.lindoui.forms.LindoRadioGroup
import do_.linux.lindoui.forms.LindoRadioOption
import do_.linux.lindoui.forms.LindoSwitch
import do_.linux.lindoui.foundations.LindoAvatarGlow
import do_.linux.lindoui.foundations.LindoBadgeTier
import do_.linux.lindoui.foundations.LindoCommunityRegistry
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.LindoThemePackRegistry
import do_.linux.lindoui.foundations.LindoThemeProvider
import do_.linux.lindoui.foundations.computeLindoBoostStats
import do_.linux.lindoui.foundations.isLindoHolographicTitle
import do_.linux.lindoui.foundations.isLindoSquareAvatarUser
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.foundations.resolveLindoAvatarGlow
import do_.linux.lindoui.layout.LindoReorderableItem
import do_.linux.lindoui.layout.LindoReorderableList
import do_.linux.lindoui.overlays.LindoBottomSheet
import do_.linux.lindoui.overlays.LindoExternalLinkDialog
import do_.linux.lindoui.overlays.LindoStatusBanner
import do_.linux.lindoui.overlays.LindoStatusKind
import do_.linux.lindoui.overlays.LindoStatusVariant
import do_.linux.lindoui.patterns.LindoBoostComposer
import do_.linux.lindoui.primitives.LindoAvatar
import do_.linux.lindoui.patterns.LindoBoostItem
import do_.linux.lindoui.patterns.LindoBoostStrip
import do_.linux.lindoui.patterns.LindoCommandSearch
import do_.linux.lindoui.patterns.LindoContentBlock
import do_.linux.lindoui.patterns.LindoContentBlockKind
import do_.linux.lindoui.patterns.LindoTopicRow
import do_.linux.lindoui.primitives.LindoBadge
import do_.linux.lindoui.primitives.LindoBadgeKind
import do_.linux.lindoui.primitives.LindoCategoryBadge
import do_.linux.lindoui.primitives.LindoChip
import do_.linux.lindoui.primitives.LindoGrantedBadge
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
}
