package do_.linux.lindo

import do_.linux.lindo.core.links.AndroidExternalBrowserPolicy
import do_.linux.lindo.core.network.*
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.runBlocking
import java.util.concurrent.atomic.AtomicInteger
import kotlin.test.*

class V1166Beta3PolicyAndHistoryTest {
    private val fixture = Issue9SafetyTest()
    private val auth = UserApiKeyAuthManager
    private val repo = LinuxDoRepository
    private val selfPkg = "do_.linux.lindo"

    @BeforeTest
    fun setup() {
        fixture.setup()
        CfClearanceAuthority.reset()
        repo.clearReadHistoryPage0Cache()
        auth.restorePersistedSession(
            AuthenticatedUserProfile(1, "alice", "Alice"),
            null,
            "_t=restored; cf_clearance=fixture"
        )
        CfClearanceAuthority.confirmHealthy("fixture")
    }

    @AfterTest
    fun reset() {
        repo.clearReadHistoryPage0Cache()
        fixture.reset()
        CfClearanceAuthority.reset()
    }

    @Test
    fun t1_customTabsAndExternalBrowserFallbackCoversAllFiveDoDScenarios() {
        val shihuo = "com.hupu.shihuo"
        val xBrowser = "com.xbrowser.play"
        val chrome = "com.android.chrome"

        // ① 默认浏览器支持 Custom Tabs -> 直接返回默认浏览器
        assertEquals(
            chrome,
            AndroidExternalBrowserPolicy.resolveCustomTabsPackage(
                selfPkg = selfPkg,
                defaultResolved = chrome,
                candidates = listOf(shihuo, chrome, xBrowser),
                supportsCustomTabs = { it == chrome }
            )
        )

        // ② 默认浏览器（X 浏览器）不支持 Custom Tabs，但本机装有 Chrome 支持 CT -> 返回 Chrome
        assertEquals(
            chrome,
            AndroidExternalBrowserPolicy.resolveCustomTabsPackage(
                selfPkg = selfPkg,
                defaultResolved = xBrowser,
                candidates = listOf(shihuo, xBrowser, chrome),
                supportsCustomTabs = { it == chrome }
            )
        )

        // ③ 本机 0 个 CT 提供者 + 默认 X 浏览器 + 候选首位是「识货」-> CT 返回 null，外链回退到 X 浏览器（绝不选中识货）
        assertNull(
            AndroidExternalBrowserPolicy.resolveCustomTabsPackage(
                selfPkg = selfPkg,
                defaultResolved = xBrowser,
                candidates = listOf(shihuo, xBrowser),
                supportsCustomTabs = { false }
            )
        )
        assertEquals(
            xBrowser,
            AndroidExternalBrowserPolicy.resolveExternalBrowserPackage(
                selfPkg = selfPkg,
                defaultResolved = xBrowser,
                browserCategoryCandidates = listOf(xBrowser),
                allBrowsableCandidates = listOf(shihuo, xBrowser),
                isLinuxDoTarget = false
            )
        )

        // ④ 默认解析为 selfPkg 且 URL 是 linux.do 时防自环 -> 选中真实浏览器排除自身
        assertEquals(
            xBrowser,
            AndroidExternalBrowserPolicy.resolveExternalBrowserPackage(
                selfPkg = selfPkg,
                defaultResolved = selfPkg,
                browserCategoryCandidates = listOf(selfPkg, xBrowser),
                allBrowsableCandidates = listOf(selfPkg, shihuo, xBrowser),
                isLinuxDoTarget = true
            )
        )

        // ⑤ 外链域名非 linux.do 且无明确默认浏览器（null 或系统 ResolverActivity "android"）-> 返回 null 走不带 package 的 ACTION_VIEW
        assertNull(
            AndroidExternalBrowserPolicy.resolveExternalBrowserPackage(
                selfPkg = selfPkg,
                defaultResolved = null,
                browserCategoryCandidates = listOf(xBrowser),
                allBrowsableCandidates = listOf(shihuo, xBrowser),
                isLinuxDoTarget = false
            )
        )
        assertNull(
            AndroidExternalBrowserPolicy.resolveExternalBrowserPackage(
                selfPkg = selfPkg,
                defaultResolved = "android",
                browserCategoryCandidates = listOf(xBrowser),
                allBrowsableCandidates = listOf(shihuo, xBrowser),
                isLinuxDoTarget = false
            )
        )
    }

    @Test
    fun t5b_readHistoryPage0CachesWithin60sSingleFlightsAndArms429CooldownWithoutVerifyPollution() = runBlocking {
        val getCount = AtomicInteger(0)
        val samplePayload = """{"users":[{"id":1,"username":"alice","avatar_template":"/a/{size}.png"}],"topic_list":{"topics":[{"id":901,"title":"历史阅读帖","slug":"h","posts_count":3,"reply_count":2,"views":50,"like_count":2,"category_id":4,"posters":[{"extras":"latest","description":"Original Poster","user_id":1}]}]}}"""
        auth.webViewHttpExecutor = { url, _, _, _ ->
            if (url.contains("/read.json")) {
                getCount.incrementAndGet()
                kotlinx.coroutines.delay(40L)
                200 to samplePayload
            } else {
                200 to "{}"
            }
        }

        // 5 concurrent callers share a single /read.json page=0 network fetch
        val results = (1..5).map { async { repo.fetchReadHistoryTopics(page = 0) } }.awaitAll()
        assertEquals(1, getCount.get())
        results.forEach { list ->
            assertEquals(listOf(901), list.map { it.id })
        }

        // Re-entering within 60s hits short memory cache (0 extra requests)
        assertEquals(listOf(901), repo.fetchReadHistoryTopics(page = 0).map { it.id })
        assertEquals(1, getCount.get())

        // Manual refresh (forceRefresh = true) bypasses cache
        assertEquals(listOf(901), repo.fetchReadHistoryTopics(page = 0, forceRefresh = true).map { it.id })
        assertEquals(2, getCount.get())

        // Simulate /read.json returning HTTP 429 with explicit Retry-After / wait_seconds
        auth.webViewHttpExecutor = { url, _, _, _ ->
            if (url.contains("/read.json")) {
                getCount.incrementAndGet()
                429 to """{"errors":["您执行此操作的次数过多，请稍后再试。"],"error_type":"rate_limit","extras":{"wait_seconds":18}}"""
            } else {
                200 to "{}"
            }
        }
        val err = assertFailsWith<ApiReadException> {
            repo.fetchReadHistoryTopics(page = 0, forceRefresh = true)
        }
        assertEquals(ApiFailureKind.RateLimited, err.kind)
        assertFalse(err.isChallenge429)
        assertTrue(repo.getReadHistoryRateLimitRemainingMs() >= 10_000L)
        // Must NEVER pollute global site verification state on back navigation
        assertFalse(NetworkPolicyEngine.verifyAttentionNeeded)
        assertFalse(NetworkPolicyEngine.verifyCoordinator.isActive())
    }

    @Test
    fun foldableAspectGate_forcesSingleColumnOn16By10FlipPortraitWhilePreservingBookFoldAndTablets() {
        // 16:10 Pura X / flip foldable portrait (~640-660dp × 1024-1060dp, aspect ~1.60) -> single column
        assertFalse(do_.linux.lindo.ui.shouldUseWideSplitLayout(widthDp = 660f, heightDp = 1060f))
        assertFalse(do_.linux.lindo.ui.shouldUseWideSplitLayout(widthDp = 640f, heightDp = 1024f))
        // 16:10 unfolded landscape -> dual-pane split
        assertTrue(do_.linux.lindo.ui.shouldUseWideSplitLayout(widthDp = 1060f, heightDp = 660f))
        // Near-square book-style dual-foldable portrait (Galaxy Z Fold / Mate X / Find N) -> dual-pane split
        assertTrue(do_.linux.lindo.ui.shouldUseWideSplitLayout(widthDp = 673f, heightDp = 829f))
        assertTrue(do_.linux.lindo.ui.shouldUseWideSplitLayout(widthDp = 736f, heightDp = 816f))
        // Tablet portrait (>= 840dp) -> dual-pane split
        assertTrue(do_.linux.lindo.ui.shouldUseWideSplitLayout(widthDp = 840f, heightDp = 1194f))
    }

    @Test
    fun t3_hotAndTopSortTabsMatchWebOrderAndRouteHotJsonWithoutPeriodParam() = runBlocking {
        assertEquals(
            listOf("动态", "热门", "排行榜", "新帖", "未读", "关注"),
            do_.linux.lindo.ui.FeedSortFilter.entries.map { it.label }
        )
        assertEquals("hot.json", do_.linux.lindo.ui.FeedSortFilter.HOT.apiPath)
        assertEquals("top.json", do_.linux.lindo.ui.FeedSortFilter.TOP.apiPath)

        val seenUrls = mutableListOf<String>()
        val emptyTopicList = """{"users":[],"topic_list":{"topics":[]}}"""
        auth.webViewHttpExecutor = { url, _, _, _ ->
            seenUrls += url
            200 to emptyTopicList
        }
        repo.fetchTopics(path = "hot.json", page = 0)
        repo.fetchTopics(path = "hot.json", categoryId = 4, tag = "kotlin", page = 1)
        assertEquals(
            listOf(
                "https://linux.do/hot.json?no_definitions=true",
                "https://linux.do/tags/c/develop/4/kotlin/l/hot.json?no_definitions=true&page=1"
            ),
            seenUrls
        )
    }

    @Test
    fun t4_colorSchemePresetsApplyOfficialWebAndSoftCharcoalTokensWithoutAlteringDefault() {
        val defDark = do_.linux.lindo.ui.buildLinDoPalette(
            isDark = true,
            colorSchemePreset = do_.linux.lindo.ui.LinDoColorSchemePreset.LINDO_DEFAULT
        )
        assertEquals(androidx.compose.ui.graphics.Color(0xFF101217), defDark.canvas)

        val webDark = do_.linux.lindo.ui.buildLinDoPalette(
            isDark = true,
            colorSchemePreset = do_.linux.lindo.ui.LinDoColorSchemePreset.LINUXDO_WEB
        )
        assertEquals(androidx.compose.ui.graphics.Color(0xFF222222), webDark.canvas)
        assertEquals(androidx.compose.ui.graphics.Color(0xFF2A2A2A), webDark.cardSurface)
        assertEquals(androidx.compose.ui.graphics.Color(0xFFDDDDDD), webDark.inkPrimary)

        val webLight = do_.linux.lindo.ui.buildLinDoPalette(
            isDark = false,
            colorSchemePreset = do_.linux.lindo.ui.LinDoColorSchemePreset.LINUXDO_WEB
        )
        assertEquals(androidx.compose.ui.graphics.Color(0xFFFFFFFF), webLight.canvas)
        assertEquals(androidx.compose.ui.graphics.Color(0xFFF5F6F7), webLight.feedSurface)

        val charcoalDark = do_.linux.lindo.ui.buildLinDoPalette(
            isDark = true,
            colorSchemePreset = do_.linux.lindo.ui.LinDoColorSchemePreset.SOFT_CHARCOAL
        )
        assertEquals(androidx.compose.ui.graphics.Color(0xFF1C2128), charcoalDark.canvas)
        assertEquals(androidx.compose.ui.graphics.Color(0xFF22272E), charcoalDark.cardSurface)
        assertEquals(androidx.compose.ui.graphics.Color(0xFF373E47), charcoalDark.hairline)
    }
}
