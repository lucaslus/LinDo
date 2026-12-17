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
        EchRoutingPolicy.resetForTest()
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

    @Test
    fun beta4_postVerifyQuietExemptsActiveAuthDenialConfirmAndNormalizesHistoryReloginCopy() = runBlocking {
        val now = System.currentTimeMillis()
        repo.armPostVerifyBackgroundQuietWindow(now)

        // Passive session/home polls stay muted during the 20s post-verify quiet window
        assertNotNull(repo.backgroundDispatchPause("GET", "https://linux.do/session/current.json", sessionCheck = null))
        assertNotNull(repo.backgroundDispatchPause("GET", "https://linux.do/session/current.json", sessionCheck = "home"))
        assertNotNull(repo.backgroundDispatchPause("GET", "https://linux.do/session/current.json", sessionCheck = "profile-bg"))

        // Active auth-invalidation probes (auth-denial / confirm / fallback) MUST NOT be starved by post_verify_quiet
        assertNull(repo.backgroundDispatchPause("GET", "https://linux.do/session/current.json", sessionCheck = "auth-denial"))
        assertNull(repo.backgroundDispatchPause("GET", "https://linux.do/session/current.json", sessionCheck = "confirm"))
        assertNull(repo.backgroundDispatchPause("GET", "https://linux.do/session/current.json", sessionCheck = "fallback"))

        // Active background challenge cooldown still takes precedence over everything
        repo.noteBackgroundChallengeCooldown(isWrite = false, nowMs = now)
        assertNotNull(repo.backgroundDispatchPause("GET", "https://linux.do/session/current.json", sessionCheck = "confirm"))
        repo.clearBackgroundChallengeCooldown(force = true)

        // Zombie-authorized /read.json 403 not_logged_in surfaces explicit relogin copy & GUEST_LOGIN_REQUIRED classification
        auth.webViewHttpExecutor = { url, _, _, _ ->
            when {
                url.contains("/read.json") ->
                    403 to """{"errors":["糟糕，看起来您需要登录才能执行此操作。"],"error_type":"not_logged_in"}"""
                url.contains("/t/777.json") ->
                    403 to """{"errors":["您无权查看请求的话题。"],"error_type":"invalid_access"}"""
                else -> 200 to "{}"
            }
        }
        val authErr = assertFailsWith<ApiReadException> {
            repo.fetchReadHistoryTopics(page = 0, forceRefresh = true)
        }
        assertEquals(ApiFailureKind.Authentication, authErr.kind)
        assertEquals(do_.linux.lindo.core.copy.LinDoNetworkCopy.AUTH_EXPIRED_RELOGIN_RETRY.text, authErr.message)
        assertEquals(
            do_.linux.lindo.core.copy.UiErrorKind.GUEST_LOGIN_REQUIRED,
            do_.linux.lindo.core.copy.UiErrorKind.classify(authErr.message, isAuthorized = true)
        )

        // TL-restricted topic 403 invalid_access while authorized preserves server message & AUTH_OR_PERMISSION
        val restrictedDetail = repo.fetchTopicDetail(777, trackVisit = false)
        assertEquals("您无权查看请求的话题。", restrictedDetail.loadError)
        assertEquals(
            do_.linux.lindo.core.copy.UiErrorKind.AUTH_OR_PERMISSION,
            do_.linux.lindo.core.copy.UiErrorKind.classify(restrictedDetail.loadError, isAuthorized = true)
        )
    }

    @Test
    fun beta4_echStickyIpRotatesWithinFiveMinPostVerifyOnRepeated429AndAfterThreeTelemetryChallenges() {
        val det = ChallengeLoopDetector()
        val t0 = 1_000_000L

        // 1. Single cold challenge-429 without prior pass does NOT rotate
        det.noteChallenge429(t0)
        assertFalse(det.shouldRotateEchStickyIpOnChallenge429(echActive = true, verifying = false, nowMs = t0))
        // 2nd challenge-429 65s later within 10m window rotates sticky IP once
        det.noteChallenge429(t0 + 65_000L)
        assertTrue(det.shouldRotateEchStickyIpOnChallenge429(echActive = true, verifying = false, nowMs = t0 + 65_000L))

        // 2. Samsung SM-S9180 timeline: 1st verify pass followed 173s (< 5m) later by challenge-429 rotates sticky IP
        det.reset()
        det.noteVerifyPassed(t0)
        det.noteChallenge429(t0 + 173_000L)
        assertTrue(det.shouldRotateEchStickyIpOnChallenge429(echActive = true, verifying = false, nowMs = t0 + 173_000L))
        assertFalse(det.shouldRotateEchStickyIpOnChallenge429(echActive = true, verifying = false, nowMs = t0 + 180_000L))

        // 3. 3 consecutive telemetry challenges (POST /topics/timings -> 403 challenge) with healthy cf_clearance
        //    never poison cf_clearance or request prewarm, and request sticky-IP rotation on hit #3
        val bg = BackgroundChallengeTracker()
        val d1 = bg.onBackgroundChallenge(isWrite = true, hasHealthyClearance = true, nowMs = t0, isTelemetryPoll = true)
        val d2 = bg.onBackgroundChallenge(isWrite = true, hasHealthyClearance = true, nowMs = t0 + 90_000L, isTelemetryPoll = true)
        // Intervening healthy GET does NOT wipe telemetry write challenge streak
        bg.noteHealthyResponse(isWrite = false)
        val d3 = bg.onBackgroundChallenge(isWrite = true, hasHealthyClearance = true, nowMs = t0 + 180_000L, isTelemetryPoll = true)
        assertFalse(d1.rotateEchStickyIp)
        assertFalse(d2.rotateEchStickyIp)
        assertTrue(d3.rotateEchStickyIp)
        assertFalse(d3.invalidateClearance)
        assertFalse(d3.requestPrewarm)
    }

    @Test
    fun beta4_firstSoftChallenge429KeepsSameOpPaused30sWhileLimitingCrossOpLockoutTo6s() = runBlocking {
        assertEquals(
            6_000L,
            NetworkPolicyEngine.effectiveGlobalChallenge429CooldownMs(
                classifierRemainingMs = 30_000L,
                sessionHits = 1,
                missingClearanceColdChallenge = false
            )
        )
        assertEquals(
            30_000L,
            NetworkPolicyEngine.effectiveGlobalChallenge429CooldownMs(
                classifierRemainingMs = 30_000L,
                sessionHits = 2,
                missingClearanceColdChallenge = false
            )
        )
        assertEquals(
            30_000L,
            NetworkPolicyEngine.effectiveGlobalChallenge429CooldownMs(
                classifierRemainingMs = 30_000L,
                sessionHits = 1,
                missingClearanceColdChallenge = true
            )
        )

        repo.clearTransientRateLimit()
        val now = System.currentTimeMillis()
        val sameFeedUrl = "https://linux.do/latest.json?no_definitions=true&page=1"
        val sameFeedKey = challengeReadKey(auth.sessionGeneration, "GET", sameFeedUrl)
        NetworkPolicyEngine.cf429Classifier.challengeBackoff(now, sameFeedKey, manual = false)
        // Simulate state at t = +7s (6s cross-op burst guard elapsed, 30s same-op classifier backoff still active)
        repo.noteForegroundChallenge429Cooldown(0L)

        var dispatchedOtherTopic = 0
        var dispatchedSameFeed = 0
        auth.webViewHttpExecutor = { url, _, _, _ ->
            when {
                url.contains("/latest.json") -> {
                    dispatchedSameFeed++
                    200 to """{"users":[],"topic_list":{"topics":[]}}"""
                }
                url.contains("/t/3378948.json") -> {
                    dispatchedOtherTopic++
                    200 to """{"id":3378948,"title":"正常打开其他帖子","post_stream":{"stream":[1],"posts":[{"id":1,"post_number":1,"username":"alice","cooked":"<p>ok</p>"}]}}"""
                }
                else -> 200 to "{}"
            }
        }

        // Same challenged op (/latest.json?page=1) stays locally paused for the full 30s with challenge-429 recovery
        val sameOpErr = assertFailsWith<ApiReadException> {
            repo.fetchTopics(path = "latest.json", page = 1)
        }
        assertEquals(0, dispatchedSameFeed)
        assertTrue(sameOpErr.isChallenge429)

        // Different topic read (/t/3378948.json) is NOT locked out for 30s after the 6s cross-op damping window
        val otherDetail = repo.fetchTopicDetail(3378948, trackVisit = false)
        assertNull(otherDetail.loadError)
        assertEquals(1, dispatchedOtherTopic)
        assertTrue(NetworkPolicyEngine.cf429Classifier.hasPendingRead())
    }
}
