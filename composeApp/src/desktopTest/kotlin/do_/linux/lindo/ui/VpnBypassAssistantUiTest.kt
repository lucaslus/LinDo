package do_.linux.lindo.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.runDesktopComposeUiTest
import androidx.compose.ui.unit.dp
import do_.linux.lindo.core.network.DetectedMobileVpnApp
import do_.linux.lindo.core.network.EchRoutingPolicy
import do_.linux.lindo.core.network.EchRuntimeSnapshot
import do_.linux.lindo.core.network.MobileVpnBypassSnapshot
import do_.linux.lindo.core.network.VpnBypassAssistantBridge
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals

@OptIn(ExperimentalTestApi::class)
class VpnBypassAssistantUiTest {
    @BeforeTest
    fun prepare() {
        EchRoutingPolicy.resetForTest()
        EchRoutingPolicy.publishSnapshot(EchRuntimeSnapshot(supported = true))
        VpnBypassAssistantBridge.resetForTest()
    }

    @AfterTest
    fun tearDown() {
        VpnBypassAssistantBridge.resetForTest()
        EchRoutingPolicy.resetForTest()
    }

    @Test
    fun expandsShowsDetectedAppsAndOpensSelectedPackage() = runDesktopComposeUiTest(width = 390, height = 640) {
        val openedPackages = mutableListOf<String>()
        VpnBypassAssistantBridge.scanProvider = {
            MobileVpnBypassSnapshot(
                appPackageName = "do_.linux.lindo",
                vpnTransportActive = true,
                installedApps = listOf(
                    DetectedMobileVpnApp(
                        id = "flclash",
                        name = "FlClash",
                        packageName = "com.follow.clash",
                        guideZh = "工具 → 访问控制 → 黑名单排除 Lindo 后重连 VPN",
                        ruleSnippet = "rules:\n  - PROCESS-NAME,do_.linux.lindo,DIRECT"
                    ),
                    DetectedMobileVpnApp(
                        id = "v2rayng",
                        name = "v2rayNG",
                        packageName = "com.v2ray.ang",
                        guideZh = "设置 → 分应用代理 → 绕过模式勾选 Lindo 后重连 VPN",
                        ruleSnippet = "do_.linux.lindo"
                    )
                )
            )
        }
        VpnBypassAssistantBridge.openAppHandler = { pkg ->
            openedPackages += pkg
            true
        }

        val palette = buildLinDoPalette(false)
        setContent {
            MaterialTheme {
                CompositionLocalProvider(LocalPalette provides palette, LocalLinDoAnimations provides false) {
                    Column(Modifier.fillMaxSize().background(palette.canvas).padding(12.dp)) {
                        NetworkRoutingSetting(initialExpanded = true)
                    }
                }
            }
        }

        onAllNodesWithTag(VpnBypassTestTags.CONTENT).assertCountEquals(0)
        onNodeWithTag(VpnBypassTestTags.TOGGLE).performClick()
        waitForIdle()

        onNodeWithTag(VpnBypassTestTags.CONTENT).assertIsDisplayed()
        onNodeWithText("FlClash").assertIsDisplayed()
        onNodeWithText("v2rayNG").assertIsDisplayed()
        onNodeWithText("复制包名并打开 FlClash").performClick()
        waitForIdle()

        assertEquals(listOf("com.follow.clash"), openedPackages)
    }
}
