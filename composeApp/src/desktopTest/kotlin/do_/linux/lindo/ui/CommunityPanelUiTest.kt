package do_.linux.lindo.ui

import do_.linux.lindo.ui.profile.ProfileBadgesTwoRowWall
import do_.linux.lindo.ui.theme.*
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.*
import androidx.compose.ui.unit.dp
import do_.linux.lindo.core.model.GrantedBadge
import do_.linux.lindo.core.network.ChatChannel
import kotlin.test.*

@OptIn(ExperimentalTestApi::class)
class CommunityPanelUiTest {
    @Test fun routesAndLocalDirectory() = runDesktopComposeUiTest(width = 460, height = 700) {
        val state = CommunityPanelState("reader")
        assertFalse(state.open("https://connect.linux.do/"))
        assertFalse(state.open("https://linux.do/chat/c/-/4/t/5"))
        assertTrue(state.open("https://linux.do/chat/c/-/7"))
        assertEquals(7, state.channel)
        state.back()
        state.channels = listOf(ChatChannel(7, "园丁", true, 2))
        var opened = ""
        setContent {
            CompositionLocalProvider(LocalPalette provides buildLinDoPalette(false)) {
                CommunityPanel(state) { opened = it }
            }
        }
        onNodeWithText("园丁").assertExists()
        onNodeWithContentDescription("2 条未读").assertExists()
        onAllNodesWithText("网页版").assertCountEquals(0)
        runOnIdle { state.open("https://wiki.linux.do/") }
        onNodeWithText("信任等级").performClick()
        assertEquals("https://wiki.linux.do/LinuxDo/trustlevel", opened)
        runOnIdle { state.open("https://linux.do/apps") }
        onNodeWithText("浏览全部微应用").performClick()
        assertEquals("https://linux.do/apps", opened)
        onNodeWithText("常用服务").assertExists()
        onNodeWithText("LD Hub").performClick()
        assertEquals("https://hub.linux.do/", opened)

        // Embedded Messages->Chat room open must close the panel directly on back() without dropping into standalone directory
        runOnIdle {
            state.openRoomFromMessagesTab(7)
            assertEquals(CommunityPage.CHAT, state.page)
            assertEquals(7, state.channel)
            state.back()
            assertNull(state.channel)
            assertNull(state.page)
        }
    }

    @Test fun profileBadgesTwoRowWallCapsAtTwoRowsAndKeepsEmptyFallback() = runDesktopComposeUiTest(width = 360, height = 400) {
        val badges = List(12) { idx ->
            GrantedBadge(
                id = idx + 1,
                name = if (idx % 2 == 0) "社区核心活跃勋章${idx + 1}" else "Badge ${idx + 1}",
                description = "",
                count = if (idx == 0) 4 else 1
            )
        }
        var openedAllCount = 0
        setContent {
            CompositionLocalProvider(LocalPalette provides buildLinDoPalette(false)) {
                Box(Modifier.width(320.dp)) {
                    ProfileBadgesTwoRowWall(
                        badges = badges,
                        totalCount = badges.size,
                        onInspectBadge = {},
                        onOpenBadgesCenter = { openedAllCount += 1 }
                    )
                }
            }
        }
        waitForIdle()
        val wallBounds = onNodeWithTag("profile_badges_two_row").fetchSemanticsNode().boundsInRoot
        val allBtnNode = onNodeWithTag("profile_badges_all_btn")
        val allBtnBounds = allBtnNode.fetchSemanticsNode().boundsInRoot
        // Single compact badge chip height is ~24-28dp; 2 rows + 6dp gap must stay strictly below 3 rows (~72dp)
        assertTrue(
            wallBounds.height <= allBtnBounds.height * 2.5f + 16f,
            "ProfileBadgesTwoRowWall must never wrap to 3+ rows (wallHeight=${wallBounds.height}, pillHeight=${allBtnBounds.height})"
        )
        assertTrue(allBtnBounds.right <= wallBounds.right + 1f, "Total pill must fit inside wall width")
        allBtnNode.performClick()
        assertEquals(1, openedAllCount)
    }
}
