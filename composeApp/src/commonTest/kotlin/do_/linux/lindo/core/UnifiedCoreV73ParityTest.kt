package do_.linux.lindo.core

import do_.linux.lindo.core.links.AndroidDeepLinkPolicy
import do_.linux.lindo.core.model.TopicSummary
import do_.linux.lindo.core.model.TopicUser
import do_.linux.lindo.core.model.UserNotificationItem
import do_.linux.lindo.core.network.AdaptiveTokenBucket
import do_.linux.lindo.core.network.AndroidPostLoginSettlePolicy
import do_.linux.lindo.core.network.AndroidVerificationEnginePolicy
import do_.linux.lindo.core.network.BackgroundRequestPacer
import do_.linux.lindo.core.network.Cf429AdaptiveClassifier
import do_.linux.lindo.core.network.CfClearanceAuthority
import do_.linux.lindo.core.network.ClientHints
import do_.linux.lindo.core.network.EchRouteDecision
import do_.linux.lindo.core.network.EchRoutingMode
import do_.linux.lindo.core.network.EchRoutingPolicy
import do_.linux.lindo.core.network.EchRuntimeSnapshot
import do_.linux.lindo.core.network.ForumCounts
import do_.linux.lindo.core.network.ForumUnread
import do_.linux.lindo.core.network.NetworkPolicyEngine
import do_.linux.lindo.core.network.NotificationReadCoordinator
import do_.linux.lindo.core.network.ReadingTimingBackoff
import do_.linux.lindo.core.network.decideEchGatewayRoute
import do_.linux.lindo.core.network.parseChromiumMajorVersion
import do_.linux.lindo.core.network.resolveOrMigrateAndroidRoutingMode
import do_.linux.lindo.core.network.sessionCookiesForRestore
import do_.linux.lindo.core.site.PinnedTopicsStore
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlin.math.min
import kotlin.random.Random
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * Differential parity tests proving live Rust `crates/lindo-core` JNI matches `v1.1.73`
 * expectations across every delegated policy & state machine.
 */
class UnifiedCoreV73ParityTest {

    @BeforeTest
    fun setUp() {
        assertTrue(
            NativeLindoCoreBridge.loaded,
            "Live Rust lindo-core JNI library must be loaded for parity verification (err=${NativeLindoCoreBridge.loadError})"
        )
        NetworkPolicyEngine.resetForTesting()
        CfClearanceAuthority.reset()
        EchRoutingPolicy.resetForTest()
        NotificationReadCoordinator.clear()
        PinnedTopicsStore.clear()
    }

    @AfterTest
    fun tearDown() {
        NetworkPolicyEngine.resetForTesting()
        CfClearanceAuthority.reset()
        EchRoutingPolicy.resetForTest()
        NotificationReadCoordinator.clear()
        PinnedTopicsStore.clear()
    }

    // --- 1. BackgroundRequestPacer ---

    private class RefBackgroundRequestPacer(
        private val minSpacingMs: Long = 1_500L,
        private val postForegroundHoldMs: Long = 2_000L,
        private val maxWaitMs: Long = 4_500L
    ) {
        private var lastBgSlotMs: Long = Long.MIN_VALUE
        private var foregroundQuietUntilMs: Long = Long.MIN_VALUE

        fun noteForegroundNavigation(nowMs: Long) {
            val nextUntil = nowMs + postForegroundHoldMs
            if (nextUntil > foregroundQuietUntilMs) foregroundQuietUntilMs = nextUntil
        }

        fun reserveDelayMs(nowMs: Long, isExemptInteractiveBg: Boolean = false): Long {
            if (isExemptInteractiveBg) return 0L
            var nextAllowed = nowMs
            if (foregroundQuietUntilMs > nextAllowed) nextAllowed = foregroundQuietUntilMs
            if (lastBgSlotMs != Long.MIN_VALUE) {
                val spaced = lastBgSlotMs + minSpacingMs
                if (spaced > nextAllowed) nextAllowed = spaced
            }
            val capped = min(nowMs + maxWaitMs, nextAllowed)
            lastBgSlotMs = capped
            return (capped - nowMs).coerceAtLeast(0L)
        }

        fun reset() {
            lastBgSlotMs = Long.MIN_VALUE
            foregroundQuietUntilMs = Long.MIN_VALUE
        }
    }

    @Test
    fun backgroundRequestPacerMatchesV73ModelAcrossBurstsAndRandomizedSteps() {
        val rust = BackgroundRequestPacer()
        val ref = RefBackgroundRequestPacer()

        // Deterministic foreground hold + burst capping + interactive exemption
        rust.noteForegroundNavigation(10_000L)
        ref.noteForegroundNavigation(10_000L)
        assertEquals(0L, rust.reserveDelayMs(10_000L, isExemptInteractiveBg = true))
        assertEquals(0L, ref.reserveDelayMs(10_000L, isExemptInteractiveBg = true))
        for (i in 0 until 8) {
            val t = 10_000L + i * 100L
            assertEquals(ref.reserveDelayMs(t), rust.reserveDelayMs(t), "burst step $i at $t")
        }

        // Randomized 200-step differential fuzz
        val rng = Random(0x1173BEEF)
        var now = 100_000L
        for (step in 0 until 200) {
            now += rng.nextLong(0L, 1_800L)
            when (rng.nextInt(10)) {
                0, 1 -> {
                    rust.noteForegroundNavigation(now)
                    ref.noteForegroundNavigation(now)
                }
                2 -> {
                    rust.reset()
                    ref.reset()
                }
                else -> {
                    val exempt = rng.nextInt(5) == 0
                    assertEquals(
                        ref.reserveDelayMs(now, exempt),
                        rust.reserveDelayMs(now, exempt),
                        "bgPacer mismatch at step=$step now=$now exempt=$exempt"
                    )
                }
            }
        }

        // Shared singleton integration with ug_net_note_fg_nav / ug_net_pace_outgoing_delay_ms
        NetworkPolicyEngine.resetForTesting()
        val t0 = 500_000L
        NetworkPolicyEngine.backgroundPacer.noteForegroundNavigation(t0)
        assertEquals(2_000L, NetworkPolicyEngine.backgroundPacer.reserveDelayMs(t0))
        val netPaceDelay = NativeLindoCoreBridge.callSyncLong(
            "ug_net_pace_outgoing_delay_ms",
            buildJsonObject {
                put("scope", "android")
                put("isBackground", true)
                put("echDirectActive", false)
                put("isExemptInteractiveBg", false)
                put("includeBgPacer", true)
                put("nowMs", t0)
            }
        )
        assertEquals(3_500L, netPaceDelay, "shared bg_pacer slot must be visible across ug_net_pace_outgoing_delay_ms")
    }

    // --- 2. FORCE_DIRECT + canBindPhys + VPN lockdown yield + v71 migration ---

    private fun refDecideEchRoute(
        mode: EchRoutingMode,
        vpnNow: Boolean,
        hasSysProxy: Boolean,
        upstreamFakeIpDetected: Boolean,
        hasIpv4Route: Boolean,
        canBindPhys: Boolean
    ): EchRouteDecision = when (mode) {
        EchRoutingMode.SYSTEM_DEFAULT -> EchRouteDecision(shouldRun = false, bypassVpn = false, yielded = false)
        EchRoutingMode.SMART_AUTO -> EchRouteDecision(
            shouldRun = hasIpv4Route && !vpnNow && !hasSysProxy && !upstreamFakeIpDetected,
            bypassVpn = false,
            yielded = false
        )
        EchRoutingMode.FORCE_DIRECT -> when {
            !hasIpv4Route -> EchRouteDecision(shouldRun = false, bypassVpn = false, yielded = false)
            !vpnNow -> EchRouteDecision(shouldRun = true, bypassVpn = false, yielded = false)
            canBindPhys -> EchRouteDecision(shouldRun = true, bypassVpn = true, yielded = false)
            else -> EchRouteDecision(shouldRun = false, bypassVpn = false, yielded = true)
        }
    }

    @Test
    fun echRoutingExhaustiveTruthTableV71MigrationAndChromiumMajorParsing() {
        // Mode normalization defaults to FORCE_DIRECT
        assertEquals(EchRoutingMode.FORCE_DIRECT, EchRoutingMode.fromPref(null))
        assertEquals(EchRoutingMode.FORCE_DIRECT, EchRoutingMode.fromPref(""))
        assertEquals(EchRoutingMode.FORCE_DIRECT, EchRoutingMode.fromPref("force_direct"))
        assertEquals(EchRoutingMode.FORCE_DIRECT, EchRoutingMode.fromPref("ech_force_direct"))
        assertEquals(EchRoutingMode.SMART_AUTO, EchRoutingMode.fromPref("smart_auto"))
        assertEquals(EchRoutingMode.SMART_AUTO, EchRoutingMode.fromPref("direct_only"))
        assertEquals(EchRoutingMode.SYSTEM_DEFAULT, EchRoutingMode.fromPref("system_default"))

        // One-time v71 migration
        val persisted = mutableListOf<String>()
        assertEquals(EchRoutingMode.FORCE_DIRECT, resolveOrMigrateAndroidRoutingMode(null) { persisted += it })
        assertEquals(listOf("ech_force_direct"), persisted)
        assertEquals(EchRoutingMode.SMART_AUTO, resolveOrMigrateAndroidRoutingMode("smart_auto") { persisted += it })
        assertEquals(EchRoutingMode.SYSTEM_DEFAULT, resolveOrMigrateAndroidRoutingMode("system_default") { persisted += it })
        assertEquals(1, persisted.size)

        // Exhaustive 96-case matrix
        for (mode in EchRoutingMode.entries) {
            for (vpn in listOf(false, true)) {
                for (proxy in listOf(false, true)) {
                    for (fakeIp in listOf(false, true)) {
                        for (ipv4 in listOf(false, true)) {
                            for (canBind in listOf(false, true)) {
                                val expected = refDecideEchRoute(mode, vpn, proxy, fakeIp, ipv4, canBind)
                                val actual = decideEchGatewayRoute(mode, vpn, proxy, fakeIp, ipv4, canBind)
                                assertEquals(
                                    expected,
                                    actual,
                                    "route mismatch for mode=$mode vpn=$vpn proxy=$proxy fakeIp=$fakeIp ipv4=$ipv4 canBind=$canBind"
                                )
                            }
                        }
                    }
                }
            }
        }

        // Chromium major parsing
        assertEquals(0, parseChromiumMajorVersion(null))
        assertEquals(0, parseChromiumMajorVersion(""))
        assertEquals(114, parseChromiumMajorVersion("114.0.5735.196"))
        assertEquals(116, parseChromiumMajorVersion("116.0.5845.92"))
        assertEquals(159, parseChromiumMajorVersion(" 159.0.8154.107 "))

        // Force-direct recovery eligibility
        val baseSnap = EchRuntimeSnapshot(
            supported = true,
            active = false,
            mode = EchRoutingMode.SMART_AUTO,
            hasIpv4Route = true,
            vpnLockdownYielded = false
        )
        assertTrue(AndroidVerificationEnginePolicy.canOfferForceDirectRecovery(baseSnap))
        assertFalse(AndroidVerificationEnginePolicy.canOfferForceDirectRecovery(baseSnap.copy(vpnLockdownYielded = true)))
        assertFalse(AndroidVerificationEnginePolicy.canOfferForceDirectRecovery(baseSnap.copy(mode = EchRoutingMode.FORCE_DIRECT)))
        assertFalse(AndroidVerificationEnginePolicy.canOfferForceDirectRecovery(baseSnap.copy(lastError = "native library missing")))
    }

    // --- 3. AndroidPostLoginSettlePolicy ---

    private fun refPostLoginSettle(
        parkedElapsedMs: Long,
        pageFinishedElapsedMs: Long?,
        rtRotatedWhileParked: Boolean,
        sessionStillMatches: Boolean
    ): AndroidPostLoginSettlePolicy.Decision {
        if (!sessionStillMatches) return AndroidPostLoginSettlePolicy.Decision.AbortSessionChanged
        val safeParkedMs = parkedElapsedMs.coerceAtLeast(0L)
        val safeFinishedMs = pageFinishedElapsedMs?.coerceAtLeast(0L)
        if (rtRotatedWhileParked && safeFinishedMs != null && safeFinishedMs >= 3_000L) {
            return AndroidPostLoginSettlePolicy.Decision.Complete("rt_rotated_and_settled")
        }
        if (safeFinishedMs != null && safeFinishedMs >= 6_500L) {
            return AndroidPostLoginSettlePolicy.Decision.Complete("post_finish_settled")
        }
        if (safeParkedMs >= 18_000L) {
            return AndroidPostLoginSettlePolicy.Decision.Complete("hard_cap_reached")
        }
        return AndroidPostLoginSettlePolicy.Decision.Continue
    }

    @Test
    fun postLoginSettlePolicyMatchesV72DecisionMatrix() {
        val parkedValues = listOf(-100L, 0L, 750L, 3_000L, 6_500L, 17_999L, 18_000L, 25_000L)
        val finishedValues = listOf(null, -10L, 0L, 2_999L, 3_000L, 6_499L, 6_500L, 9_000L)
        for (parked in parkedValues) {
            for (finished in finishedValues) {
                for (rotated in listOf(false, true)) {
                    for (matches in listOf(false, true)) {
                        val expected = refPostLoginSettle(parked, finished, rotated, matches)
                        val actual = AndroidPostLoginSettlePolicy.evaluateSettleTick(parked, finished, rotated, matches)
                        assertEquals(
                            expected,
                            actual,
                            "settle mismatch parked=$parked finished=$finished rotated=$rotated matches=$matches"
                        )
                    }
                }
            }
        }
    }

    // --- 4. ForumUnread ---

    private class RefForumUnread {
        var value: ForumCounts? = null
        private val notices = mutableMapOf<Int, Int>()
        private val inbox = mutableMapOf<Int, Int>()
        private var summaryPm = 0
        private var hasInbox = false
        private var hasPage = false
        var version = 0L

        private fun publish(notifications: Int) {
            value = ForumCounts(notifications.coerceAtLeast(0), maxOf(summaryPm, (notices.keys + inbox.keys).size))
        }

        fun reset() {
            version++
            notices.clear(); inbox.clear(); summaryPm = 0; hasInbox = false; hasPage = false; value = null
        }

        fun session(total: Int, privateMessages: Int?) {
            if (!hasInbox && privateMessages != null) summaryPm = privateMessages.coerceAtLeast(0)
            val regular = if (hasPage) value?.notifications ?: 0 else total - summaryPm
            publish(regular)
        }

        fun page(items: List<UserNotificationItem>, previous: Int) {
            version++
            hasPage = true
            notices.clear()
            for (item in items) {
                if (item.read) continue
                if (item.isPrivateMessage) {
                    val key = item.topicId.takeIf { it > 0 } ?: -item.id
                    notices[key] = maxOf(notices[key] ?: 0, item.postNumber.coerceAtLeast(1))
                }
            }
            val prevRegular = previous - maxOf(summaryPm, notices.size)
            val pageUnread = items.count { !it.read && !it.isPrivateMessage }
            val resolved = if (items.size < 60 || items.any { it.read }) pageUnread else maxOf(prevRegular.coerceAtLeast(0), pageUnread)
            publish(resolved)
        }

        fun markNotificationsRead() {
            for ((id, floor) in notices) if (id > 0) inbox[id] = maxOf(inbox[id] ?: 0, floor)
            page(emptyList(), 0)
        }

        fun inboxPage(rows: List<TopicSummary>, complete: Boolean, fallback: Int) {
            version++
            hasInbox = true
            if (complete) { inbox.clear(); summaryPm = 0 }
            for (row in rows) {
                if (row.unseen || row.unreadPosts > 0) {
                    inbox[row.id] = if (row.unreadPosts > 0) maxOf(row.highestPostNumber, row.postsCount, 1) else 1
                } else {
                    inbox.remove(row.id)
                    if ((notices[row.id] ?: 0) <= row.highestPostNumber) notices.remove(row.id)
                }
            }
            publish(value?.notifications ?: fallback)
        }

        fun readThrough(topicId: Int, floor: Int) {
            val latest = maxOf(notices[topicId] ?: 0, inbox[topicId] ?: 0)
            if (latest <= 0 || floor < latest) return
            version++; hasInbox = true; notices.remove(topicId); inbox.remove(topicId)
            summaryPm = (summaryPm - 1).coerceAtLeast(0)
            publish(value?.notifications ?: 0)
        }

        fun readOne(fallback: Int) {
            version++; hasPage = true; publish((value?.notifications ?: fallback) - 1)
        }
    }

    @Test
    fun forumUnreadMatchesV73ReferenceAcrossRandomizedTransitions() {
        val rust = ForumUnread()
        val ref = RefForumUnread()
        val rng = Random(0xF02A71)

        fun notif(id: Int, topicId: Int, postNo: Int, read: Boolean, pm: Boolean) = UserNotificationItem(
            id = id,
            notificationType = if (pm) 6 else 2,
            read = read,
            createdAtText = "1m",
            topicId = topicId,
            postNumber = postNo,
            title = "n$id"
        )

        fun row(id: Int, unseen: Boolean, unreadPosts: Int, highest: Int, count: Int) = TopicSummary(
            id = id,
            title = "pm$id",
            postsCount = count,
            highestPostNumber = highest,
            unseen = unseen,
            unreadPosts = unreadPosts,
            originalPoster = TopicUser(id = 1, username = "u")
        )

        for (step in 0 until 200) {
            when (rng.nextInt(7)) {
                0 -> {
                    val total = rng.nextInt(0, 12)
                    val pm = if (rng.nextBoolean()) rng.nextInt(0, 6) else null
                    rust.session(total, pm)
                    ref.session(total, pm)
                }
                1 -> {
                    val size = rng.nextInt(0, 8)
                    val items = List(size) { i ->
                        notif(
                            id = i + 1,
                            topicId = if (rng.nextInt(4) == 0) 0 else rng.nextInt(1, 5),
                            postNo = rng.nextInt(1, 10),
                            read = rng.nextBoolean(),
                            pm = rng.nextBoolean()
                        )
                    }
                    val prev = rng.nextInt(0, 10)
                    rust.page(items, prev)
                    ref.page(items, prev)
                }
                2 -> {
                    val rows = List(rng.nextInt(0, 5)) {
                        row(
                            id = rng.nextInt(1, 5),
                            unseen = rng.nextBoolean(),
                            unreadPosts = rng.nextInt(0, 3),
                            highest = rng.nextInt(1, 10),
                            count = rng.nextInt(1, 10)
                        )
                    }
                    val complete = rng.nextBoolean()
                    val fallback = rng.nextInt(0, 6)
                    rust.inboxPage(rows, complete, fallback)
                    ref.inboxPage(rows, complete, fallback)
                }
                3 -> {
                    val tid = rng.nextInt(1, 5)
                    val floor = rng.nextInt(0, 12)
                    rust.readThrough(tid, floor)
                    ref.readThrough(tid, floor)
                }
                4 -> {
                    val fallback = rng.nextInt(0, 6)
                    rust.readOne(fallback)
                    ref.readOne(fallback)
                }
                5 -> {
                    rust.markNotificationsRead()
                    ref.markNotificationsRead()
                }
                6 -> {
                    rust.reset()
                    ref.reset()
                }
            }
            assertEquals(ref.value, rust.counts.value, "ForumUnread counts mismatch at step $step")
            assertEquals(ref.version, rust.version, "ForumUnread version mismatch at step $step")
        }
    }

    // --- 5. ClientHints ---

    private fun refClientHints(userAgent: String?, brandOverride: String? = null): Map<String, String> {
        if (userAgent.isNullOrBlank()) return emptyMap()
        if (!userAgent.contains("Chrome/") && !userAgent.contains("CriOS/")) return emptyMap()
        val majorStr = Regex("""(?:Chrome|CriOS)/(\d+)\.""").find(userAgent)?.groupValues?.getOrNull(1) ?: return emptyMap()
        val seed = majorStr.toIntOrNull() ?: return emptyMap()
        if (seed < 89) return emptyMap()
        val greaseChars = listOf(" ", "(", ":", "-", ".", "/", ")", ";", "=", "?", "_")
        val greaseVersions = listOf("8", "99", "24")
        val brandOrders = listOf(
            intArrayOf(0, 1, 2), intArrayOf(0, 2, 1), intArrayOf(1, 0, 2),
            intArrayOf(1, 2, 0), intArrayOf(2, 0, 1), intArrayOf(2, 1, 0)
        )
        val greaseBrand = "Not${greaseChars[seed % greaseChars.size]}A${greaseChars[(seed + 1) % greaseChars.size]}Brand"
        val greaseVer = greaseVersions[seed % greaseVersions.size]
        val productBrand = brandOverride?.takeIf { it.isNotBlank() } ?: when {
            userAgent.contains("Edg/") || userAgent.contains("EdgA/") -> "Microsoft Edge"
            userAgent.contains("; wv)") || userAgent.contains(" wv)") -> "Android WebView"
            else -> "Google Chrome"
        }
        val pairs = arrayOf(greaseBrand to greaseVer, "Chromium" to majorStr, productBrand to majorStr)
        val secChUa = brandOrders[seed % brandOrders.size].joinToString(", ") { idx -> "\"${pairs[idx].first}\";v=\"${pairs[idx].second}\"" }
        val platform = when {
            userAgent.contains("Android", ignoreCase = true) -> "Android"
            userAgent.contains("Windows", ignoreCase = true) -> "Windows"
            userAgent.contains("Macintosh", ignoreCase = true) || userAgent.contains("Mac OS X", ignoreCase = true) -> "macOS"
            userAgent.contains("iPhone", ignoreCase = true) || userAgent.contains("iPad", ignoreCase = true) -> "iOS"
            else -> "Linux"
        }
        return mapOf(
            "sec-ch-ua" to secChUa,
            "sec-ch-ua-mobile" to if (userAgent.contains("Mobile", ignoreCase = true)) "?1" else "?0",
            "sec-ch-ua-platform" to "\"$platform\""
        )
    }

    @Test
    fun clientHintsMatchChromiumGreaseAlgorithmAcrossPlatformsAndNonChromiumUAs() {
        val uas = listOf(
            "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.6778.200 Mobile Safari/537.36",
            "Mozilla/5.0 (Linux; Android 13; K; wv) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/114.0.5735.196 Mobile Safari/537.36",
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36 Edg/128.0.0.0",
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36",
            "Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/125.0.6422.80 Mobile/15E148 Safari/604.1",
            "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/89.0.4389.90 Safari/537.36",
            "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/88.0.4324.96 Safari/537.36",
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_5) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15",
            "Mozilla/5.0 (X11; Linux x86_64; rv:128.0) Gecko/20100101 Firefox/128.0"
        )
        for (ua in uas) {
            assertEquals(refClientHints(ua), ClientHints.fromUserAgent(ua), "hints mismatch for $ua")
            assertEquals(
                refClientHints(ua, "Android WebView"),
                ClientHints.fromUserAgent(ua, "Android WebView"),
                "override mismatch for $ua"
            )
        }
        assertTrue(ClientHints.fromUserAgent(null).isEmpty())
        assertTrue(ClientHints.fromUserAgent("").isEmpty())
    }

    // --- 6. 429 backoff / cross-op cooldown + DNS signature + ReadingTimingBackoff ---

    @Test
    fun rateLimitBackoffCrossOpCooldownAndDnsNormalizationMatchV73() {
        val classifier = Cf429AdaptiveClassifier()
        assertEquals(NetworkPolicyEngine.FIRST_SOFT_CHALLENGE429_CROSS_OP_GUARD_MS, 6_000L)
        val firstBackoff = classifier.challengeBackoff(nowMs = 10_000L, target = "read_feed", manual = true)
        assertTrue(firstBackoff > 0L)
        assertTrue(classifier.isBackingOff(10_000L))
        assertTrue(classifier.isPausedRead("read_feed", 10_000L))
        assertTrue(classifier.currentConsecutiveHits() >= 1)

        val bucket = AdaptiveTokenBucket(initialRate = 2.0, minRate = 0.5, maxRate = 2.0, maxBurst = 3.0)
        bucket.onTrue429(nowMs = 20_000L)
        assertEquals(1, bucket.total429s())
        assertTrue(bucket.currentRate() < 2.0)

        assertEquals(12_000L, NetworkPolicyEngine.parseRetryAfterMillis(retryAfterHeader = "12", nowMs = 1_000L))

        val rtb = ReadingTimingBackoff()
        assertEquals(120_000L, rtb.record(1L, 10_000L))
        assertEquals(30_000L, rtb.remaining(1L, 100_000L))
        assertEquals(0L, rtb.remaining(2L, 100_000L))
        assertEquals(240_000L, rtb.record(1L, 100_000L))
        assertEquals(300_000L, rtb.record(1L, 180_000L))
        rtb.reset()
        assertEquals(0L, rtb.remaining(1L, 180_001L))

        // DNS link-local stripping + ordering normalization
        assertEquals(
            "1.1.1.1,8.8.8.8",
            NetworkPolicyEngine.normalizeDnsServerListSignature("8.8.8.8, fe80::face%wlan0, 1.1.1.1, 8.8.8.8")
        )
        assertEquals(
            "linklocal",
            NetworkPolicyEngine.normalizeDnsServerListSignature("fe80::1%wlan0")
        )
        assertEquals(
            "vpn|tun0|1.1.1.1,8.8.8.8",
            NetworkPolicyEngine.normalizeEffectiveNetworkSignature("wifi,vpn|tun0|8.8.8.8,fe80::1%wlan0,1.1.1.1")
        )
    }

    // --- 7. Soft-429 CF clearance rehabilitation & isolated reading-sync challenge ---

    @Test
    fun cfClearanceSoft429RehabilitationSettleAndRejectionTrackersAndReadingSync() {
        CfClearanceAuthority.reset()
        CfClearanceAuthority.confirmHealthy("cf_incumbent_001")
        assertTrue(CfClearanceAuthority.hasHealthyIncumbent())
        assertFalse(CfClearanceAuthority.isChallenged("cf_incumbent_001"))

        // Soft-429 clears healthy incumbent temporarily without hard-marking, and allows rehabilitation on healthy 2xx
        CfClearanceAuthority.noteChallenged("cf_incumbent_001", soft429 = true)
        assertTrue(CfClearanceAuthority.isChallenged("cf_incumbent_001"))
        assertFalse(CfClearanceAuthority.isHardChallenged("cf_incumbent_001"))
        assertFalse(CfClearanceAuthority.hasHealthyIncumbent())
        assertEquals("cf_stale", CfClearanceAuthority.selectWinner(listOf("cf_stale", "cf_incumbent_001"), verified = false))
        assertTrue(CfClearanceAuthority.rehabilitateSoft429IfConfirmed("cf_incumbent_001"))
        assertFalse(CfClearanceAuthority.isChallenged("cf_incumbent_001"))
        assertTrue(CfClearanceAuthority.hasHealthyIncumbent())
        assertEquals("cf_incumbent_001", CfClearanceAuthority.selectWinner(listOf("cf_stale", "cf_incumbent_001"), verified = false))

        // Hard challenge cannot be rehabilitated by a soft-429 recovery path
        CfClearanceAuthority.noteChallenged("cf_hard_bad", soft429 = false)
        assertTrue(CfClearanceAuthority.isHardChallenged("cf_hard_bad"))
        assertFalse(CfClearanceAuthority.rehabilitateSoft429IfConfirmed("cf_hard_bad"))

        // Critical challenge widget subresource filtering
        assertFalse(
            AndroidVerificationEnginePolicy.isCriticalChallengeWidgetSubresourceFailure(
                host = "challenges.cloudflare.com",
                description = "net::ERR_FAILED",
                path = "/cdn-cgi/challenge-platform/h/b/fo/123",
                errorCode = -1
            )
        )
        assertTrue(
            AndroidVerificationEnginePolicy.isCriticalChallengeWidgetSubresourceFailure(
                host = "challenges.cloudflare.com",
                description = "net::ERR_CONNECTION_RESET",
                path = "/turnstile/v0/api.js",
                errorCode = -101
            )
        )

        // ClearanceSettleTracker requires a fresh ticket stable for settleWindowMs
        val settle = AndroidVerificationEnginePolicy.ClearanceSettleTracker(
            initialClearances = setOf("cf_old"),
            startedAtMs = 1_000L,
            settleWindowMs = 1_250L,
            maxBudgetMs = 8_000L
        )
        assertFalse(settle.evaluateAll(listOf("cf_old", "cf_fresh"), 1_500L))
        assertNull(settle.settledClearance)
        assertTrue(settle.evaluateAll(listOf("cf_old", "cf_fresh"), 2_750L))
        assertEquals("cf_fresh", settle.settledClearance)

        // ClearanceRejectionTracker circuit-breaks on 2 distinct rejected fresh tickets
        val rej = AndroidVerificationEnginePolicy.ClearanceRejectionTracker(rejectionsBeforeAction = 2)
        rej.seedInitialClearance("tag_init")
        assertEquals(0, rej.onChallengedMainFrame("tag_init").freshRejectionsInPhase)
        assertEquals(1, rej.onChallengedMainFrame("tag_a").freshRejectionsInPhase)
        assertFalse(rej.isCircuitBroken())
        val tripped = rej.onChallengedMainFrame("tag_b")
        assertTrue(rej.isCircuitBroken())
        assertEquals(AndroidVerificationEnginePolicy.ClearanceRejectionAction.CIRCUIT_BREAK, tripped.action)
        rej.onForumReached()
        assertFalse(rej.isCircuitBroken())

        // Isolated reading-sync hint
        NetworkPolicyEngine.resetReadingSyncChallengeState(clearDismiss = true)
        assertFalse(NetworkPolicyEngine.noteTimingsHardChallenge("cf_r1"))
        assertFalse(NetworkPolicyEngine.noteTimingsHardChallenge("cf_r1"))
        assertTrue(NetworkPolicyEngine.noteTimingsHardChallenge("cf_r1"))
        assertTrue(NetworkPolicyEngine.readingSyncVerifyNeeded)
        assertFalse(NetworkPolicyEngine.verifyAttentionNeeded)
        NetworkPolicyEngine.noteTimingsHealthy()
        assertFalse(NetworkPolicyEngine.readingSyncVerifyNeeded)

        // PinnedTopicsStore snapshot state + DeepLink share extraction + SessionRestoreCookies + Notif PM exclusion
        PinnedTopicsStore.toggle(topicId = 42, title = "Unified Core", nowMs = 100L)
        assertTrue(PinnedTopicsStore.isPinned(42))
        assertFalse(PinnedTopicsStore.isPinned(99))
        assertEquals(
            "https://linux.do/t/rust/12345/2",
            AndroidDeepLinkPolicy.extractFirstSharedInAppRouteUrl("好帖推荐：《Rust》https://linux.do/t/rust/12345/2），快看！")
        )
        assertEquals(
            "_t=tok_live; cf_clearance=cf_live",
            sessionCookiesForRestore("_t=tok_live; _t=; _t=demo_session_token; cf_clearance=cf_live", "_t=tok_old")
        )
        val notifUnread = NotificationReadCoordinator.resolveAuthoritativeUnreadCount(
            pageZeroItems = listOf(
                UserNotificationItem(id = 1, notificationType = 6, read = false, createdAtText = "1m", topicId = 10, postNumber = 1, title = "PM"),
                UserNotificationItem(id = 2, notificationType = 2, read = false, createdAtText = "1m", topicId = 11, postNumber = 1, title = "Reply")
            ),
            previousCachedCount = 9,
            pageSizeLimit = 60
        )
        assertEquals(1, notifUnread, "PM notifications must be excluded from regular notification unread count")
    }
}
