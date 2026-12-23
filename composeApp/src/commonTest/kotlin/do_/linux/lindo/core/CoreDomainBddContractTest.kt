package do_.linux.lindo.core

import do_.linux.lindo.core.connect.ScreenTrackEngine
import do_.linux.lindo.core.copy.isSiteVerificationError
import do_.linux.lindo.core.links.AndroidDeepLinkPolicy
import do_.linux.lindo.core.model.TopicSummary
import do_.linux.lindo.core.model.TopicUser
import do_.linux.lindo.core.model.UserNotificationItem
import do_.linux.lindo.core.network.AndroidPostLoginSettlePolicy
import do_.linux.lindo.core.network.AndroidVerificationEnginePolicy
import do_.linux.lindo.core.network.AttemptBudget
import do_.linux.lindo.core.network.BackgroundRequestPacer
import do_.linux.lindo.core.network.CF_MITIGATED_CHALLENGE_PREFIX
import do_.linux.lindo.core.network.CallDeadline
import do_.linux.lindo.core.network.Cf429AdaptiveClassifier
import do_.linux.lindo.core.network.CfClearanceAuthority
import do_.linux.lindo.core.network.ClientHints
import do_.linux.lindo.core.network.CookieSentinel
import do_.linux.lindo.core.network.EchRouteDecision
import do_.linux.lindo.core.network.EchRoutingMode
import do_.linux.lindo.core.network.EchRoutingPolicy
import do_.linux.lindo.core.network.FakeIpProbeHistory
import do_.linux.lindo.core.network.ForumCounts
import do_.linux.lindo.core.network.ForumUnread
import do_.linux.lindo.core.network.NetworkPolicyEngine
import do_.linux.lindo.core.network.NetworkRecoveryPolicy
import do_.linux.lindo.core.network.NotificationReadCoordinator
import do_.linux.lindo.core.network.QrLoginManager
import do_.linux.lindo.core.network.QrParseResult
import do_.linux.lindo.core.network.ReadingTimingBackoff
import do_.linux.lindo.core.network.SlidingWindowPacer
import do_.linux.lindo.core.network.SystemDnsClassification
import do_.linux.lindo.core.network.VerifyJoin
import do_.linux.lindo.core.network.VerifyPresentation
import do_.linux.lindo.core.network.checkedApiBody
import do_.linux.lindo.core.network.decideEchGatewayRoute
import do_.linux.lindo.core.network.isFakeOrTunIpv4Bytes
import do_.linux.lindo.core.network.isSuccessfulApiResponse
import do_.linux.lindo.core.network.readApiObject
import do_.linux.lindo.core.network.looksLikeCloudflareChallenge
import do_.linux.lindo.core.network.looksLikeCloudflareChallengeResponse
import do_.linux.lindo.core.network.parseChromiumMajorVersion
import do_.linux.lindo.core.network.resolveOrMigrateAndroidRoutingMode
import do_.linux.lindo.core.network.resolveOrMigrateAndroidRoutingModeWith
import do_.linux.lindo.core.network.sessionCookiesForRestoreWith
import do_.linux.lindo.core.site.PinnedTopicsStore
import do_.linux.lindo.core.site.TopicLastViewedFloorStore
import do_.linux.lindo.core.site.resolveTopicOpenFloor
import kotlinx.coroutines.launch
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * Behavioral contract tests for Android's Kotlin facades over `crates/lindo-core`.
 * Protects user-visible invariants without shadow reference mirrors or version-bucket suites.
 */
class CoreDomainBddContractTest {

    @BeforeTest
    fun setUp() {
        assertTrue(
            NativeLindoCoreBridge.loaded,
            "Live Rust lindo-core JNI library must load (err=${NativeLindoCoreBridge.loadError})"
        )
        NetworkPolicyEngine.resetForTesting()
        CfClearanceAuthority.reset()
        EchRoutingPolicy.resetForTest()
        NotificationReadCoordinator.clear()
        PinnedTopicsStore.resetForTest()
        TopicLastViewedFloorStore.resetForTest()
    }

    @AfterTest
    fun tearDown() {
        NetworkPolicyEngine.resetForTesting()
        CfClearanceAuthority.reset()
        EchRoutingPolicy.resetForTest()
        NotificationReadCoordinator.clear()
        PinnedTopicsStore.resetForTest()
        TopicLastViewedFloorStore.resetForTest()
    }

    @Test
    fun givenAnonymousChallenge429_whenConfirmedAfterBackoff_thenClassifierClearsWithoutNullLockout() {
        val classifier = Cf429AdaptiveClassifier()
        val waitMs = classifier.challengeBackoff(nowMs = 10_000L, target = null, manual = false)
        assertEquals(30_000L, waitMs)
        assertFalse(classifier.hasPendingRead(), "null target must not arm a literal \"null\" pending operation")
        assertTrue(classifier.confirm(target = "GET /latest.json", nowMs = 45_000L))
        assertFalse(classifier.isBackingOff(nowMs = 45_000L))
    }

    @Test
    fun givenHundredsOfRequests_whenCreatingAttemptBudgetAndCallDeadline_thenPureValueBudgetNeverExhaustsHandles() {
        repeat(600) { idx ->
            val readBudget = AttemptBudget("GET", maxTransientRetries = 1, maxCfReplays = 1)
            assertTrue(readBudget.isIdempotent)
            assertTrue(readBudget.canRetryTransient())
            assertTrue(readBudget.consumeTransient())
            assertFalse(readBudget.consumeTransient())
            assertTrue(readBudget.consumeCfReplay())
            assertFalse(readBudget.consumeCfReplay())

            val writeBudget = AttemptBudget("POST", maxTransientRetries = 2, maxCfReplays = 1)
            assertFalse(writeBudget.isIdempotent)
            assertFalse(writeBudget.consumeTransient())

            val deadline = CallDeadline(budgetMs = 5_000L, startedAtMs = 1_000L + idx)
            assertEquals(3_500L, deadline.remainingMs(2_500L + idx))
            assertFalse(deadline.isExpired(2_500L + idx))
            assertTrue(deadline.isExpired(6_000L + idx))
        }
    }

    @Test
    fun givenActiveReadingTimingBackoff_whenReadingSyncResetOrSeparateInstanceUsed_thenBackoffIsIsolatedAndPreserved() {
        val backoffA = ReadingTimingBackoff()
        val backoffB = ReadingTimingBackoff()
        assertEquals(120_000L, backoffA.record(account = 1L, now = 10_000L))
        assertEquals(0L, backoffB.remaining(account = 1L, now = 11_000L), "instances must stay isolated")

        assertEquals(
            120_000L,
            NativeLindoCoreBridge.callSyncLong(
                "ug_net_defer_reading_timings",
                buildJsonObject {
                    put("scope", "android")
                    put("sessionGen", 7)
                    put("nowMs", 20_000L)
                }
            )
        )
        NetworkPolicyEngine.noteTimingsHealthy()
        assertEquals(
            119_000L,
            NativeLindoCoreBridge.callSyncLong(
                "ug_net_reading_timings_remaining_ms",
                buildJsonObject {
                    put("scope", "android")
                    put("sessionGen", 7)
                    put("nowMs", 21_000L)
                }
            ),
            "noteTimingsHealthy must not wipe an active timings backoff"
        )
        NetworkPolicyEngine.resetReadingSyncChallengeState()
        assertEquals(
            118_000L,
            NativeLindoCoreBridge.callSyncLong(
                "ug_net_reading_timings_remaining_ms",
                buildJsonObject {
                    put("scope", "android")
                    put("sessionGen", 7)
                    put("nowMs", 22_000L)
                }
            ),
            "resetReadingSyncChallengeState must not wipe an active timings backoff"
        )
        NativeLindoCoreBridge.requireCallSync(
            "ug_net_reset_reading_timings",
            buildJsonObject { put("scope", "android") }
        )
    }

    @Test
    fun givenHealthyClearanceAndAttentionFlag_whenResetForTestingRuns_thenClearanceSurvivesAndAttentionResets() {
        CfClearanceAuthority.confirmHealthy("cf_live_ticket", nowMs = 10_000L)
        NetworkPolicyEngine.updateVerifyAttentionNeeded(true)
        NetworkPolicyEngine.resetForTesting()

        assertFalse(NetworkPolicyEngine.verifyAttentionNeeded)
        val snap = CfClearanceAuthority.snapshot(nowMs = 11_000L)
        assertTrue(snap.hasHealthyIncumbent)
        assertEquals("cf_live_ticket", snap.incumbent)
        // Blank inputs short-circuit cleanly without corrupting state
        CfClearanceAuthority.confirmHealthy(null, nowMs = 12_000L)
        CfClearanceAuthority.noteVerifyRotated("   ", nowMs = 12_000L)
        assertEquals("cf_live_ticket", CfClearanceAuthority.snapshot(nowMs = 12_000L).incumbent)
    }

    @Test
    fun givenAndroidErrorCodesAndChromiumVersions_whenClassified_thenLegacyChromeAndAndroidAuthSchemeAreNotDropped() {
        assertEquals(70, parseChromiumMajorVersion("70.0.0.0"))
        assertEquals(116, parseChromiumMajorVersion("116-beta.0.1"))
        assertEquals(0, parseChromiumMajorVersion("invalid"))

        // Android WebView ERROR_UNSUPPORTED_AUTH_SCHEME (-3) is NOT Chromium ERR_ABORTED (-3)
        assertTrue(
            AndroidVerificationEnginePolicy.isCriticalChallengeWidgetSubresourceFailure(
                host = "challenges.cloudflare.com",
                description = "ERROR_UNSUPPORTED_AUTH_SCHEME",
                path = "/turnstile/v0/api.js",
                errorCode = -3
            )
        )
        assertFalse(
            AndroidVerificationEnginePolicy.isCriticalChallengeWidgetSubresourceFailure(
                host = "challenges.cloudflare.com",
                description = "net::ERR_ABORTED",
                path = "/turnstile/v0/api.js",
                errorCode = -3
            )
        )
        assertFalse(
            AndroidVerificationEnginePolicy.isCriticalChallengeWidgetSubresourceFailure(
                host = "challenges.cloudflare.com",
                description = "net::ERR_FAILED",
                path = "/cdn-cgi/challenge-platform/h/g/fo/123",
                errorCode = -1
            )
        )
    }

    @Test
    fun givenDeepLinksAndQrPayloads_whenParsed_thenStrictEncodingAndExpiryRulesAreEnforced() {
        // Plus sign in path is preserved literally, while encoded backslash and illegal URI chars are rejected
        assertEquals(
            "https://linux.do/t/c++17/12345",
            AndroidDeepLinkPolicy.extractInAppRouteUrl("https://linux.do/t/c++17/12345")
        )
        assertNull(AndroidDeepLinkPolicy.extractInAppRouteUrl("https://linux.do/t/foo%5cbar/123"))
        assertNull(AndroidDeepLinkPolicy.extractInAppRouteUrl("https://linux.do/t/bad space/123"))
        // CJK deep link with 800 Chinese characters (~2400 UTF-8 bytes, < 2048 UTF-16 code units) is allowed
        val cjkSlug = "测".repeat(800)
        assertNotNull(AndroidDeepLinkPolicy.extractInAppRouteUrl("https://linux.do/t/$cjkSlug/42"))

        // Missing exp, malformed %ZZ, opaque URI, and negative version are rejected
        assertIs<QrParseResult.Invalid>(
            QrLoginManager.parsePayload("lindo://qr-login?v=2&k=ak_1&o=otp_1&u=alice", nowMs = 1_000L)
        )
        assertIs<QrParseResult.Invalid>(
            QrLoginManager.parsePayload("lindo://qr-login?v=2&k=ak_%ZZ&o=otp_1&u=alice&exp=0", nowMs = 1_000L)
        )
        assertIs<QrParseResult.Invalid>(
            QrLoginManager.parsePayload("lindo:qr-login?v=2&k=ak_1&o=otp_1&u=alice&exp=0", nowMs = 1_000L)
        )
        assertIs<QrParseResult.Invalid>(
            QrLoginManager.parsePayload("lindo://qr-login?v=-1&k=ak_1&o=otp_1&u=alice&exp=0", nowMs = 1_000L)
        )
        val valid = QrLoginManager.parsePayload(
            QrLoginManager.encodePayload("ak_ok", "otp_ok", "alice", 0L),
            nowMs = 1_000L
        )
        assertIs<QrParseResult.Valid>(valid)
        assertEquals("alice", valid.payload.username)

        // Explicit empty exp= remains non-expiring (0L) matching v1.1.76
        val emptyExp = QrLoginManager.parsePayload("lindo://qr-login?v=2&k=ak_1&o=otp_1&u=alice&exp=", nowMs = 1_000L)
        assertIs<QrParseResult.Valid>(emptyExp)
        assertEquals(0L, emptyExp.payload.expiresAtEpochMs)

        // P1: Non-ASCII deep links & shares must never panic across JNI
        assertNull(AndroidDeepLinkPolicy.extractInAppRouteUrl("https://linux.do/中文"))
        assertNull(AndroidDeepLinkPolicy.extractInAppRouteUrl("https://linux.do/%E4%B8%AD%E6%96%87"))
        assertNull(AndroidDeepLinkPolicy.extractInAppRouteUrl("https://linux.do/é"))
        assertEquals("https://linux.do/u/张三", AndroidDeepLinkPolicy.extractInAppRouteUrl("https://linux.do/u/张三"))
        assertEquals("https://linux.do/tag/中文", AndroidDeepLinkPolicy.extractInAppRouteUrl("https://linux.do/tag/中文"))
        assertEquals(
            "https://linux.do/u/张三",
            AndroidDeepLinkPolicy.extractFirstSharedInAppRouteUrl("分享 https://linux.do/中文 和 https://linux.do/u/张三！")
        )

        // P2: 200 OK large body without synthetic challenge tag short-circuits without crossing JNI
        val largeJson = "{\"topic_list\":\"" + "x".repeat(32_768) + "challenges.cloudflare.com\"}"
        assertFalse(looksLikeCloudflareChallengeResponse(200, largeJson))
        assertTrue(looksLikeCloudflareChallengeResponse(200, CF_MITIGATED_CHALLENGE_PREFIX + "paused"))
    }

    @Test
    fun givenHotPathHelpers_whenQueriedRepeatedly_thenCachingBatchingAndLruContractsHold() {
        // NotificationReadCoordinator batch filter & floor callback short-circuit
        NotificationReadCoordinator.ensureOwner("alice")
        NotificationReadCoordinator.acknowledgeSingleRead(101, wasUnreadOnServer = true)
        assertEquals(setOf(101), NotificationReadCoordinator.filterLocallyReadIds(listOf(-1, 0, 101, 102)))

        var floorLookupCalls = 0
        NotificationReadCoordinator.overlayNotifications(
            items = listOf(
                UserNotificationItem(id = 201, notificationType = 5, read = false, createdAtText = "1m", topicId = 10, postNumber = 2, count = 1, title = "like"),
                UserNotificationItem(id = 202, notificationType = 2, read = false, createdAtText = "1m", topicId = 11, postNumber = 3, count = 2, title = "grouped"),
                UserNotificationItem(id = 203, notificationType = 2, read = false, createdAtText = "1m", topicId = 12, postNumber = 4, count = 1, title = "reply")
            ),
            confirmedFloorForTopic = {
                floorLookupCalls++
                5
            }
        )
        assertEquals(1, floorLookupCalls, "confirmedFloorForTopic must only be called for auto-readable single notifications")

        // PinnedTopicsStore thread-safe pin + resetForTest clears onPersist
        var persistedCount = 0
        PinnedTopicsStore.onPersist = { persistedCount++ }
        PinnedTopicsStore.toggle(topicId = 999, title = "Pin Test", categoryName = "Dev", nowMs = 1_000L)
        assertTrue(PinnedTopicsStore.isPinned(999))
        assertEquals(1, persistedCount)
        PinnedTopicsStore.resetForTest()
        assertFalse(PinnedTopicsStore.isPinned(999))
        assertNull(PinnedTopicsStore.onPersist)

        // TopicLastViewedFloorStore touchOnSame=true keeps revisited topic fresh in LRU
        TopicLastViewedFloorStore.record(1, 5)
        for (id in 2..TopicLastViewedFloorStore.MAX_ENTRIES) {
            TopicLastViewedFloorStore.record(id, 1)
        }
        TopicLastViewedFloorStore.record(1, 5) // touch same floor
        TopicLastViewedFloorStore.record(TopicLastViewedFloorStore.MAX_ENTRIES + 1, 1)
        assertEquals(5, TopicLastViewedFloorStore.get(1), "revisiting same floor must refresh LRU recency")
        assertNull(TopicLastViewedFloorStore.get(2), "oldest unvisited topic should be evicted")

        // resolveTopicOpenFloor (P3-3): localLastViewedFloor <= 0 does not fall through to serverLastReadFloor
        assertEquals(
            null,
            resolveTopicOpenFloor(
                explicitTargetFloor = null,
                isManualRetry = false,
                bypassCache = false,
                openTabFloor = null,
                rememberReadingFloor = true,
                localLastViewedFloor = 0,
                serverLastReadFloor = 10,
                topicHighestPostNumber = 20
            ).targetFloor
        )

        // Routing hot paths + FakeIpProbeHistory snapshot caching & close
        assertTrue(EchRoutingPolicy.shouldMitmHost("linux.do."))
        assertTrue(EchRoutingPolicy.shouldMitmHost("cdn.ldstatic.com"))
        assertFalse(EchRoutingPolicy.shouldMitmHost("challenges.cloudflare.com"))
        assertTrue(isFakeOrTunIpv4Bytes(byteArrayOf(198.toByte(), 18, 0, 1)))
        assertTrue(isFakeOrTunIpv4Bytes(byteArrayOf(172.toByte(), 19, 0, 2)))
        assertFalse(isFakeOrTunIpv4Bytes(byteArrayOf(1, 1, 1, 1)))

        val persistedModes = mutableListOf<String>()
        assertEquals(EchRoutingMode.FORCE_DIRECT, resolveOrMigrateAndroidRoutingMode(null) { persistedModes += it })
        assertEquals(listOf("ech_force_direct"), persistedModes)
        assertEquals(
            EchRouteDecision(shouldRun = true, bypassVpn = true, yielded = false),
            decideEchGatewayRoute(EchRoutingMode.FORCE_DIRECT, vpnNow = true, hasSysProxy = false, canBindPhys = true)
        )

        val fakeIp = FakeIpProbeHistory(provisional = true)
        assertTrue(fakeIp.detected)
        assertFalse(fakeIp.confirmed)
        // First PUBLIC immediately discards provisional hint
        fakeIp.observe(SystemDnsClassification.PUBLIC)
        assertFalse(fakeIp.detected)
        assertTrue(fakeIp.confirmed)
        // Confirmed FAKE_IP requires 2 consecutive PUBLIC observations to clear
        fakeIp.observe(SystemDnsClassification.FAKE_IP)
        assertTrue(fakeIp.detected)
        fakeIp.observe(SystemDnsClassification.PUBLIC)
        assertTrue(fakeIp.detected)
        assertTrue(fakeIp.awaitingSecondPublic)
        fakeIp.observe(SystemDnsClassification.PUBLIC)
        assertFalse(fakeIp.detected)
        assertFalse(fakeIp.awaitingSecondPublic)
        fakeIp.close()

        val ua = "Mozilla/5.0 (Linux; Android 15) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.6778.200 Mobile Safari/537.36"
        val ch1 = ClientHints.fromUserAgent(ua)
        val ch2 = ClientHints.fromUserAgent(ua)
        assertTrue(ch1.isNotEmpty())
        assertEquals(ch1, ch2)
    }

    @Test
    fun givenVerifyCoordinatorPostLoginSettleAndForumUnread_whenDrivenThroughLifecycle_thenStateTransitionsHold() {
        val leader = assertIs<VerifyJoin.Leader>(
            NetworkPolicyEngine.verifyCoordinator.joinOrStart(VerifyPresentation.BLOCKING)
        )
        assertTrue(NetworkPolicyEngine.verifyCoordinator.snapshot().active)
        NetworkPolicyEngine.verifyCoordinator.finishFlight(leader.round, passed = true, finalPresentation = VerifyPresentation.BLOCKING)
        assertFalse(NetworkPolicyEngine.verifyCoordinator.snapshot().active)

        assertEquals(
            AndroidPostLoginSettlePolicy.Decision.AbortSessionChanged,
            AndroidPostLoginSettlePolicy.evaluateSettleTick(1_000L, 1_000L, false, sessionStillMatches = false)
        )
        assertEquals(
            AndroidPostLoginSettlePolicy.Decision.Complete("rt_rotated_and_settled"),
            AndroidPostLoginSettlePolicy.evaluateSettleTick(4_000L, 3_000L, rtRotatedWhileParked = true, sessionStillMatches = true)
        )
        assertEquals(
            AndroidPostLoginSettlePolicy.Decision.Complete("hard_cap_reached"),
            AndroidPostLoginSettlePolicy.evaluateSettleTick(18_000L, null, rtRotatedWhileParked = false, sessionStillMatches = true)
        )

        val unreadNotified = mutableListOf<Int>()
        val unread = ForumUnread(onChange = { unreadNotified += it })
        unread.session(total = 4, privateMessages = 1)
        assertEquals(3, unread.counts.value?.notifications)
        assertEquals(1, unread.counts.value?.privateMessages)
        unread.page(
            items = listOf(
                UserNotificationItem(id = 1, notificationType = 2, read = false, createdAtText = "1m", topicId = 50, postNumber = 2, title = "r1"),
                UserNotificationItem(id = 2, notificationType = 6, read = false, createdAtText = "1m", topicId = 88, postNumber = 1, title = "pm")
            ),
            previous = 4
        )
        assertEquals(1, unread.counts.value?.notifications)
        assertEquals(1, unread.counts.value?.privateMessages)
        unread.inboxPage(
            rows = listOf(
                TopicSummary(
                    id = 88,
                    title = "PM",
                    postsCount = 2,
                    highestPostNumber = 2,
                    unseen = true,
                    unreadPosts = 1,
                    originalPoster = TopicUser(id = 1, username = "u")
                )
            ),
            complete = true,
            fallback = 3
        )
        unread.readThrough(topicId = 88, floor = 2)
        assertEquals(0, unread.counts.value?.privateMessages)
        unread.readOne(fallback = 1)
        assertEquals(0, unread.counts.value?.notifications)
        unread.markNotificationsRead()
        unread.reset()
        assertNull(unread.counts.value)
        assertTrue(unreadNotified.isNotEmpty() && unreadNotified.last() == 0)
        unread.close()

        // Kotlin<->Rust JSON field contract for BackgroundRequestPacer & SlidingWindowPacer
        val bgPacer = BackgroundRequestPacer()
        bgPacer.noteForegroundNavigation(10_000L)
        assertEquals(0L, bgPacer.reserveDelayMs(10_000L, isExemptInteractiveBg = true))
        assertEquals(2_000L, bgPacer.reserveDelayMs(10_000L))
        assertEquals(3_500L, bgPacer.reserveDelayMs(10_000L))
        assertEquals(4_500L, bgPacer.reserveDelayMs(10_000L))
        bgPacer.reset()

        val swPacer = SlidingWindowPacer(maxPerWindow = 6, windowMs = 3_000L)
        repeat(6) { assertEquals(0L, swPacer.reserveDelayMs(50_000L)) }
        assertEquals(3_000L, swPacer.reserveDelayMs(50_000L))
        swPacer.reset()

        // Shared singleton BackgroundRequestPacer visibility across ug_net_pace_outgoing_delay_ms
        NetworkPolicyEngine.resetForTesting()
        NetworkPolicyEngine.backgroundPacer.noteForegroundNavigation(500_000L)
        assertEquals(2_000L, NetworkPolicyEngine.backgroundPacer.reserveDelayMs(500_000L))
        val sharedDelay = NativeLindoCoreBridge.callSyncLong(
            "ug_net_pace_outgoing_delay_ms",
            buildJsonObject {
                put("scope", "android")
                put("isBackground", true)
                put("echDirectActive", false)
                put("isExemptInteractiveBg", false)
                put("includeBgPacer", true)
                put("nowMs", 500_000L)
            }
        )
        assertEquals(3_500L, sharedDelay)

        // P2: FakeIpProbeHistory survives >256 handle LRU eviction without throwing
        val firstFakeIp = FakeIpProbeHistory(provisional = false)
        firstFakeIp.observe(SystemDnsClassification.FAKE_IP)
        val overflow = List(270) { FakeIpProbeHistory(provisional = false) }
        // First handle is now evicted from Rust's 256-entry pool; observe/discardHint must rehydrate cleanly
        firstFakeIp.observe(SystemDnsClassification.PUBLIC)
        assertTrue(firstFakeIp.detected)
        assertTrue(firstFakeIp.awaitingSecondPublic)
        firstFakeIp.observe(SystemDnsClassification.PUBLIC)
        assertFalse(firstFakeIp.detected)
        firstFakeIp.close()
        overflow.forEach { it.close() }

        // Review 1 P0: Non-idempotent writes (POST/PUT/DELETE) blocked at Cloudflare edge MUST allow 1 CF replay
        // while still disallowing blind transient retries, and foreground write deadline covers 36s WebView timeout.
        val postBudget = AttemptBudget("POST")
        assertFalse(postBudget.isIdempotent)
        assertFalse(postBudget.canRetryTransient())
        assertTrue(postBudget.consumeCfReplay(), "POST blocked by Cloudflare WAF must replay once after verification")
        assertFalse(postBudget.consumeCfReplay(), "Second CF replay must be capped by maxCfReplays")
        val writeDeadline = CallDeadline.forRequest(isRead = false, isBackground = false, nowMs = 1_000L)
        assertTrue(writeDeadline.remainingMs(1_000L) >= 36_000L, "Foreground write deadline must cover 36s WebView timeout")

        // Review 1/2 P3: Single-arg looksLikeCloudflareChallenge short-circuits JSON objects & arrays
        assertFalse(looksLikeCloudflareChallenge("  {\"topic_list\":{\"topics\":[]}}"))
        assertFalse(looksLikeCloudflareChallenge("\n[{\"id\":1}]"))

        // Review 2 P1-B: Multi-threaded concurrent ForumUnread updates + reset always converge monotonically
        val concurrentUnread = ForumUnread()
        val threads = (1..6).map { worker ->
            Thread {
                for (step in 1..25) {
                    concurrentUnread.session(total = worker * 10 + step, privateMessages = step % 3)
                }
            }
        }
        threads.forEach { it.start() }
        threads.forEach { it.join() }
        concurrentUnread.reset()
        assertNull(concurrentUnread.counts.value, "Final reset() must never be overwritten by stale worker snapshot")
        concurrentUnread.session(total = 7, privateMessages = 2)
        assertEquals(ForumCounts(notifications = 5, privateMessages = 2), concurrentUnread.counts.value)
        concurrentUnread.close()

        // Round 4: Closed ForumUnread safely ignores post-close mutations without crashing or mutating evicted handles
        assertEquals(7, concurrentUnread.session(total = 99, privateMessages = 5))
        concurrentUnread.reset()
        assertEquals(ForumCounts(notifications = 5, privateMessages = 2), concurrentUnread.counts.value)

        // Round 4: Status-aware 2xx `/raw/...` markdown & JSON bodies mentioning Cloudflare Turnstile snippets
        // MUST pass `checkedApiBody`, `readApiObject`, and `isSuccessfulApiResponse` without falsely triggering verification
        val rawMarkdownQuotingTurnstile =
            "调试记录：遇到 https://challenges.cloudflare.com/turnstile/v0/api.js 和 cf-turnstile 组件"
        assertEquals(rawMarkdownQuotingTurnstile, checkedApiBody(200 to rawMarkdownQuotingTurnstile))
        val jsonQuotingTurnstile =
            """{"post":{"raw":"See https://challenges.cloudflare.com/ and cf-turnstile"}}"""
        assertTrue(isSuccessfulApiResponse(200, jsonQuotingTurnstile))
        assertNotNull(readApiObject(200 to jsonQuotingTurnstile)["post"])
    }

    @Test
    fun givenWaiterOnLockedDispatcherWhenScreenTrackConsolidatesThenNoAbBaDeadlockOccurs() {
        ScreenTrackEngine.resetForTest()
        val dispatcherLock = Any()
        val workerHoldingDispatcherLock = java.util.concurrent.CountDownLatch(1)
        val allowWorkerToAcquireScreenTrackLock = java.util.concurrent.CountDownLatch(1)
        val waiterWokeUp = java.util.concurrent.CountDownLatch(1)
        val executor = java.util.concurrent.Executors.newSingleThreadExecutor()
        val lockedDispatcher = object : kotlinx.coroutines.CoroutineDispatcher() {
            override fun dispatch(context: kotlin.coroutines.CoroutineContext, block: Runnable) {
                synchronized(dispatcherLock) {
                    // Reproduces Compose FlushCoroutineDispatcher invoking ScreenTrackEngine while holding its own monitor.
                    ScreenTrackEngine.getLocalViewedMaxFloor(9901)
                }
                executor.execute(block)
            }
        }
        val scope = kotlinx.coroutines.CoroutineScope(kotlinx.coroutines.SupervisorJob() + lockedDispatcher)
        try {
            val waiterJob = scope.launch {
                ScreenTrackEngine.awaitFlushSignalOrTimeout(3_000L)
                waiterWokeUp.countDown()
            }
            // Wait briefly for waiterJob to suspend on flushSignal.receive()
            Thread.sleep(60)
            val contendingReader = Thread {
                synchronized(dispatcherLock) {
                    workerHoldingDispatcherLock.countDown()
                    allowWorkerToAcquireScreenTrackLock.await(2, java.util.concurrent.TimeUnit.SECONDS)
                    ScreenTrackEngine.getLocalViewedMaxFloor(9901)
                }
            }
            contendingReader.start()
            assertTrue(workerHoldingDispatcherLock.await(2, java.util.concurrent.TimeUnit.SECONDS))

            val producerDone = java.util.concurrent.CountDownLatch(1)
            val producer = Thread {
                ScreenTrackEngine.consolidateBatch(
                    topicId = 9901,
                    topicTimeMs = 1_500,
                    timingsMs = mapOf(1 to 1_500)
                )
                producerDone.countDown()
            }
            producer.start()
            // Give producer a moment to enter & exit ScreenTrackEngine.lock and reach drainFlushSignalOutsideLock()
            Thread.sleep(60)
            allowWorkerToAcquireScreenTrackLock.countDown()

            assertTrue(producerDone.await(3, java.util.concurrent.TimeUnit.SECONDS), "consolidateBatch deadlocked against dispatcherLock")
            assertTrue(waiterWokeUp.await(3, java.util.concurrent.TimeUnit.SECONDS), "flushSignal waiter must wake up after consolidateBatch")
            contendingReader.join(2_000)
            producer.join(2_000)
            waiterJob.cancel()
        } finally {
            scope.coroutineContext[kotlinx.coroutines.Job]?.cancel()
            executor.shutdownNow()
            ScreenTrackEngine.resetForTest()
        }
    }

    @Test
    fun givenEvictedForumUnreadClosedRejectionTrackerAndSmartBypassPrefThenAllBehaveSafely() {
        // 1. ForumUnread survives >256 handle LRU eviction even after >10 prior page() version bumps (version stays monotonic!)
        val firstUnread = ForumUnread()
        for (i in 1..12) {
            firstUnread.page(
                items = listOf(
                    UserNotificationItem(id = i, notificationType = 2, read = false, createdAtText = "1m", topicId = 100 + i, postNumber = 1, title = "r$i")
                ),
                previous = 0
            )
        }
        val versionBeforeEviction = firstUnread.version
        assertTrue(versionBeforeEviction >= 12L)
        assertEquals(ForumCounts(notifications = 1, privateMessages = 0), firstUnread.counts.value)
        val overflow = List(270) { ForumUnread() }
        firstUnread.page(
            items = listOf(
                UserNotificationItem(id = 201, notificationType = 2, read = false, createdAtText = "1m", topicId = 301, postNumber = 1, title = "r201"),
                UserNotificationItem(id = 202, notificationType = 6, read = false, createdAtText = "1m", topicId = 302, postNumber = 1, title = "pm202")
            ),
            previous = 0
        )
        assertTrue(
            firstUnread.version > versionBeforeEviction,
            "Rehydrated ForumUnread must preserve monotonic version (was $versionBeforeEviction, now ${firstUnread.version})"
        )
        assertEquals(ForumCounts(notifications = 1, privateMessages = 1), firstUnread.counts.value)
        firstUnread.close()
        overflow.forEach { it.close() }

        // 2. ClearanceRejectionTracker safely ignores post-close WebView callbacks without throwing
        val tracker = AndroidVerificationEnginePolicy.ClearanceRejectionTracker(rejectionsBeforeAction = 2)
        tracker.seedInitialClearance("cf#init")
        tracker.close()
        val afterClose = tracker.onChallengedMainFrame("cf#fresh", inAutoResetCooldown = false)
        assertEquals(AndroidVerificationEnginePolicy.ClearanceRejectionAction.NONE, afterClose.action)
        assertFalse(tracker.isCircuitBroken())

        // 3. EchRoutingMode parses legacy smart_bypass consistently to SMART_AUTO
        assertEquals(EchRoutingMode.SMART_AUTO, EchRoutingMode.fromPref("smart_bypass"))
        assertEquals(EchRoutingMode.SMART_AUTO, EchRoutingMode.fromPref("ech_priority"))

        // 4. Major 3: CookieSentinel preserves original cf_clearance timestamp across routine (!verified)
        //    syncs and restores historical issue timestamp across restarts; Minor 3 recognizes "安全验证".
        CfClearanceAuthority.reset()
        CookieSentinel.clearAll()
        val elevenHoursAgo = System.currentTimeMillis() - 11L * 3600L * 1000L
        CookieSentinel.syncFromAuthoritativeBrowserCookieString(
            "_t=tok_age; cf_clearance=cf_stable_11h",
            verified = false,
            allowAuthCookies = true
        )
        CookieSentinel.restoreCfClearanceTimestamp("cf_stable_11h", elevenHoursAgo)
        assertEquals(elevenHoursAgo, CookieSentinel.getCfClearanceUpdatedAtMs())
        // Routine sync with unchanged cf_clearance MUST NOT reset updatedAtEpochMs to now
        CookieSentinel.syncFromAuthoritativeBrowserCookieString(
            "_t=tok_age; cf_clearance=cf_stable_11h",
            verified = false,
            allowAuthCookies = true
        )
        assertEquals(
            elevenHoursAgo,
            CookieSentinel.getCfClearanceUpdatedAtMs(),
            "Routine cookie sync with unchanged cf_clearance must preserve historical issue timestamp"
        )
        assertTrue("需要完成安全验证后重试".isSiteVerificationError())
    }

    @Test
    fun givenSyncDispatchReturnsNull_whenRoutingAndPolicyFallbacksRun_thenPreferencesAndCookiesHold() {
        // B7/D7 (Round 13): Exercise ALL production dispatch-failure wrappers directly with injected null syncCall
        var persisted: String? = null
        assertEquals(
            EchRoutingMode.SYSTEM_DEFAULT,
            resolveOrMigrateAndroidRoutingModeWith("system_default", { persisted = it }) { _, _ -> null }
        )
        assertNull(persisted)

        // DNS fallback via production `classifyWith` wrapper
        assertEquals(
            SystemDnsClassification.FAKE_IP,
            SystemDnsClassification.classifyWith(
                listOf(java.net.InetAddress.getByName("198.18.0.10"))
            ) { _, _ -> null }
        )

        // CfClearanceAuthority fallback via production `selectWinnerWith` wrapper
        assertEquals(
            "cf_latest",
            CfClearanceAuthority.selectWinnerWith(
                listOf("cf_older", "cf_latest"),
                verified = false,
                nowMs = 1_000L
            ) { _, _ -> null }
        )

        // HTTP Retry-After fallback via production `serverRetryAfterMillisWith` wrapper
        // (aligned with Rust whole-second ceil: 4.2 -> 5_000L, 4 -> 4_000L)
        assertEquals(
            7_000L,
            NetworkPolicyEngine.serverRetryAfterMillisWith(
                retryAfterHeader = "7",
                nowMs = 1_000L
            ) { _, _ -> null }
        )
        assertEquals(
            5_000L,
            NetworkPolicyEngine.serverRetryAfterMillisWith(
                bodyText = """{"retry_after":4.2}""",
                nowMs = 1_000L
            ) { _, _ -> null }
        )
        assertEquals(
            4_000L,
            NetworkPolicyEngine.serverRetryAfterMillisWith(
                bodyText = """{"time_left":4}""",
                nowMs = 1_000L
            ) { _, _ -> null }
        )

        // SessionRestoreCookies fallback via production `sessionCookiesForRestoreWith` wrapper
        val restored = sessionCookiesForRestoreWith(
            "cf_clearance=live_cf",
            "_t=saved_t; cf_clearance=stale_cf"
        ) { _, _ -> null }
        assertTrue(restored.contains("cf_clearance=live_cf"))
        assertTrue(restored.contains("_t=saved_t"))
        assertFalse(restored.contains("stale_cf"))
    }
}
