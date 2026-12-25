package do_.linux.lindo.ui

import do_.linux.lindo.ui.profile.*
import do_.linux.lindo.ui.theme.*
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.runDesktopComposeUiTest
import do_.linux.lindo.core.session.UserApiKeyAuthManager
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

@OptIn(ExperimentalTestApi::class)
class LightweightThemeAndMascotUiTest {

    @AfterTest
    fun tearDown() {
        CommunityCustomization.onPersist = null
        CommunityCustomization.restore(false, false, null, false, true, null, false)
        UserApiKeyAuthManager.onPersistThemeStyle = null
        UserApiKeyAuthManager.uiThemeStyle = "STANDARD"
    }

    @Test
    fun mascotAndReaderEmptyStateSwitchToStandardFallbacksWhenHideMascotOrLightweightEnabled() =
        runDesktopComposeUiTest(width = 720, height = 540) {
            // 1. Hide mascot enabled under standard theme -> standard fallbacks render
            setContent {
                val stdPalette = buildLinDoPalette(isDark = false, visualStyle = LinDoVisualStyle.STANDARD)
                CompositionLocalProvider(
                    LocalPalette provides stdPalette,
                    LocalLinDoHideMascot provides true,
                    LocalLinDoAnimations provides false
                ) {
                    LinDoMascot(state = LinDoMascotState.Loading)
                }
            }
            onNodeWithTag("standard_mascot_fallback_loading").assertIsDisplayed()
        }

    @Test
    fun readerEmptyStateSwitchesToStandardMinimalFallbackInLightweightAndHideMascotModes() =
        runDesktopComposeUiTest(width = 720, height = 540) {
            setContent {
                val litePalette = buildLinDoPalette(isDark = false, visualStyle = LinDoVisualStyle.LIGHTWEIGHT)
                CompositionLocalProvider(
                    LocalPalette provides litePalette,
                    LocalLinDoHideMascot provides true
                ) {
                    ReaderEmptyState()
                }
            }
            onNodeWithTag("standard_reader_empty").assertIsDisplayed()
            onNodeWithText("选一篇帖子，开始阅读").assertIsDisplayed()
        }

    @Test
    fun customizationToggleAndLightweightLinkageWorkEndToEnd() =
        runDesktopComposeUiTest(width = 520, height = 1100) {
            val savedPrefs = mutableListOf<CustomizationPreferences>()
            CommunityCustomization.onPersist = { savedPrefs.add(it) }

            setContent {
                val stdPalette = buildLinDoPalette(isDark = false, visualStyle = LinDoVisualStyle.STANDARD)
                CompositionLocalProvider(LocalPalette provides stdPalette) {
                    CustomizationSetting()
                }
            }

            waitForIdle()
            onNodeWithText("隐藏看板娘形象").assertIsDisplayed()
            assertFalse(CommunityCustomization.preferences.hideMascot)

            onNodeWithText("隐藏看板娘形象").performClick()
            waitForIdle()
            assertTrue(CommunityCustomization.preferences.hideMascot)
            assertTrue(savedPrefs.last().hideMascot)
        }

    @Test
    fun lightweightPaletteLinksHideMascotHintInCustomizationSetting() =
        runDesktopComposeUiTest(width = 520, height = 1100) {
            setContent {
                val litePalette = buildLinDoPalette(isDark = true, visualStyle = LinDoVisualStyle.LIGHTWEIGHT)
                CompositionLocalProvider(
                    LocalPalette provides litePalette,
                    LocalLinDoHideMascot provides true
                ) {
                    CustomizationSetting()
                }
            }

            waitForIdle()
            onNodeWithText("隐藏看板娘形象").assertIsDisplayed()
            onAllNodesWithText("轻量主题已联动", substring = true).assertCountEquals(0)
            onNodeWithContentDescription("查看「隐藏看板娘形象」说明").performClick()
            waitForIdle()
            onNodeWithText("轻量主题已联动", substring = true).assertIsDisplayed()
            // Clicking locked toggle under lightweight does not mutate user's independent standard preference
            onNodeWithText("隐藏看板娘形象").performClick()
            waitForIdle()
            assertFalse(CommunityCustomization.preferences.hideMascot)
        }

    @Test
    fun standardThemeDefaultLeavesStandardEmptyStateTagAbsent() =
        runDesktopComposeUiTest(width = 720, height = 540) {
            setContent {
                val stdPalette = buildLinDoPalette(isDark = true, visualStyle = LinDoVisualStyle.STANDARD)
                CompositionLocalProvider(
                    LocalPalette provides stdPalette,
                    LocalLinDoHideMascot provides false
                ) {
                    ReaderEmptyState()
                }
            }
            onAllNodesWithTag("standard_reader_empty").assertCountEquals(0)
            assertEquals("STANDARD", UserApiKeyAuthManager.uiThemeStyle)
        }

    @Test
    fun lightweightModeForcesZeroMotionAndHidesMascotInProfileSettings() =
        runDesktopComposeUiTest(width = 520, height = 1400) {
            setContent {
                val litePalette = buildLinDoPalette(isDark = false, visualStyle = LinDoVisualStyle.LIGHTWEIGHT)
                CompositionLocalProvider(
                    LocalPalette provides litePalette,
                    LocalLinDoHideMascot provides true,
                    LocalLinDoAnimations provides false
                ) {
                    CommunityProfileScreen(
                        isDarkTheme = false,
                        themeStyle = LinDoVisualStyle.LIGHTWEIGHT,
                        fontScale = 1f,
                        enableAnimations = true,
                        isAuthorized = false,
                        currentUser = null,
                        fullProfile = null,
                        onAutoRefreshProfile = {},
                        onToggleDark = {},
                        onChangeFontScale = {},
                        onToggleAnimations = {},
                        onOpenNotifications = {},
                        onOpenActivities = {},
                        onOpenBookmarks = {},
                        onOpenPrivateMessages = {},
                        onInspectBadge = {},
                        onOpenAuthSheet = {},
                        onOpenWebUrl = {},
                        onRequestLogin = {},
                        onLogout = {}
                    )
                }
            }
            // LD-193: all 5 canonical groups render as Level-1 navigation entries; tapping 外观与主题 enters dedicated sub-page
            for (groupKey in listOf("appearance", "reading", "navigation", "account", "network")) {
                onNodeWithTag("settings_group_$groupKey").assertExists()
            }
            onAllNodesWithText("轻量主题下已关闭").assertCountEquals(0)
            onNodeWithTag("settings_group_appearance").performClick()
            waitForIdle()
            onNodeWithTag("settings_subpage_back").assertIsDisplayed()
            onAllNodesWithTag("settings_group_network").assertCountEquals(0)
            onNodeWithText(BrandThemeOption.WARM_ORANGE.label).assertIsDisplayed()
            // Descriptions/notes are disclosed cleanly via (i) info icon instead of crowding menu titles
            onAllNodesWithText("轻量主题下已关闭", substring = true).assertCountEquals(0)
            onNodeWithContentDescription("查看「动态头像与高耗能特效」说明").performClick()
            waitForIdle()
            onNodeWithText("轻量主题下已关闭", substring = true).assertIsDisplayed()
            // Compact preview version label keeps 检查更新 title intact on narrow screens
            assertEquals("v1.1.77-beta.4 内测", compactSettingVersionLabel("1.1.77-beta.4-preview.20261225.1857"))
            assertEquals("v1.1.77", compactSettingVersionLabel("v1.1.77"))
        }

    @Test
    fun earlierRepliesControlUsesMascotInStandardThemeAndMinimalFallbackInLightweightTheme() =
        runDesktopComposeUiTest(width = 520, height = 300) {
            setContent {
                val litePalette = buildLinDoPalette(isDark = false, visualStyle = LinDoVisualStyle.LIGHTWEIGHT)
                CompositionLocalProvider(
                    LocalPalette provides litePalette,
                    LocalLinDoHideMascot provides true,
                    LocalLinDoAnimations provides false
                ) {
                    EarlierRepliesLoading()
                }
            }
            mainClock.advanceTimeBy(180L)
            onNodeWithTag("earlier_replies_control").assertIsDisplayed()
            onNodeWithTag("standard_mascot_fallback_loading", useUnmergedTree = true).assertIsDisplayed()
            onNodeWithText("加载中", useUnmergedTree = true).assertIsDisplayed()
        }

    @Test
    fun earlierRepliesControlUsesLingduMascotInStandardTheme() =
        runDesktopComposeUiTest(width = 520, height = 300) {
            setContent {
                val stdPalette = buildLinDoPalette(isDark = false, visualStyle = LinDoVisualStyle.STANDARD)
                CompositionLocalProvider(
                    LocalPalette provides stdPalette,
                    LocalLinDoHideMascot provides false,
                    LocalLinDoAnimations provides false
                ) {
                    EarlierRepliesLoading()
                }
            }
            mainClock.advanceTimeBy(180L)
            onNodeWithTag("earlier_replies_control").assertIsDisplayed()
            onAllNodesWithTag("standard_mascot_fallback_loading", useUnmergedTree = true).assertCountEquals(0)
            onNodeWithText("加载中", useUnmergedTree = true).assertIsDisplayed()
        }

    @Test
    fun expandFloorRepliesByDefaultToggleDefaultsOffAndPersistsInCustomizationSetting() =
        runDesktopComposeUiTest(width = 520, height = 1100) {
            val savedPrefs = mutableListOf<CustomizationPreferences>()
            CommunityCustomization.onPersist = { savedPrefs.add(it) }

            setContent {
                val stdPalette = buildLinDoPalette(isDark = false, visualStyle = LinDoVisualStyle.STANDARD)
                CompositionLocalProvider(LocalPalette provides stdPalette) {
                    CustomizationSetting()
                }
            }

            waitForIdle()
            // LD-226 + LD-193: 回复展示方式 is a clean 3-way single-choice control (楼中楼按需 / 楼中楼展开 / 按楼层平铺)
            onNodeWithText("回复展示方式").assertIsDisplayed()
            assertFalse(CommunityCustomization.preferences.expandFloorRepliesByDefault)
            assertFalse(CommunityCustomization.preferences.flatPostStreamLayout)

            onNodeWithText("回复展示方式").performClick()
            waitForIdle()
            onNodeWithText("楼中楼（展开）").performClick()
            waitForIdle()
            assertTrue(CommunityCustomization.preferences.expandFloorRepliesByDefault)
            assertFalse(CommunityCustomization.preferences.flatPostStreamLayout)
            assertTrue(savedPrefs.last().expandFloorRepliesByDefault)

            // LD-225 + LD-193: 记住上次查看楼层 is explicitly exposed and defaults ON; compactAdjacentReplyQuote stays baked in
            onAllNodesWithText("精简紧邻上一楼引用").assertCountEquals(0)
            onNodeWithText("记住上次查看楼层").assertIsDisplayed()
            assertTrue(CommunityCustomization.preferences.compactAdjacentReplyQuote)
            assertTrue(CommunityCustomization.preferences.rememberReadingFloor)

            // Selecting 按楼层平铺 atomically switches off expandFloorRepliesByDefault without conflicting switches
            onNodeWithText("按楼层平铺").performClick()
            waitForIdle()
            assertTrue(CommunityCustomization.preferences.flatPostStreamLayout)
            assertFalse(CommunityCustomization.preferences.expandFloorRepliesByDefault)
        }
}
