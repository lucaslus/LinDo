package do_.linux.lindo

import do_.linux.lindo.core.connect.ScreenTrackEngine
import do_.linux.lindo.core.network.LinuxDoRepository
import do_.linux.lindo.core.network.NetworkPolicyEngine
import do_.linux.lindo.ech.EchGatewayManager
import do_.linux.lindo.ech.EchGatewayManager.RuntimeBindErrnoDisposition
import do_.linux.lindo.ui.PlatformSessionRecovery
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue

class AndroidVerifyHostAndBindRecoveryTest {

    private fun newTestWebViewHost(): AndroidLindoWebViewHost {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
        return AndroidLindoWebViewHost(
            scope = scope,
            getApiWebView = { null },
            ensureApiWebView = { null },
            getCookieManager = { error("CookieManager unused in host state contract test") },
            runOnCookieIo = { block -> block() },
            runWithNavLock = { block -> block() },
            openExternalBrowser = {},
            onParkWebViewInTinyHost = {},
            onPersistEncryptedSession = {}
        )
    }

    @Test
    fun postTurnstileHttp200OriginProbeCleanUnlocksMainFrameChallengeWithoutClobberingChallenge404() {
        val host = newTestWebViewHost()

        // 1. Initial topic navigation hits HTTP 403 Cloudflare Turnstile interactive challenge.
        host.notePageStarted("https://linux.do/t/3438630")
        val challengeEpoch = host.currentNavEpoch()
        host.noteMainFrameNavigation("https://linux.do/t/3438630", httpStatus = 403, isCfChallenge = true)
        host.noteModalChallengeDetected(interactive = true)
        assertTrue(host.mainFrameChallenge)
        assertTrue(host.interactiveRequired)
        assertEquals(403, host.mainFrameStatus)

        // 2. User ticks Turnstile checkbox -> WebView reloads https://linux.do/t/3438630 with HTTP 200.
        // Android WebViewClient does NOT invoke onReceivedHttpError for HTTP 200 (`mainFrameStatus == 0`).
        host.notePageStarted("https://linux.do/t/3438630")
        val solvedEpoch = host.currentNavEpoch()
        assertNotEquals(challengeEpoch, solvedEpoch)
        assertEquals(0, host.mainFrameStatus)

        // Even if an early transitional check saw challenge title before `#data-preloaded` rendered,
        // once `onPageFinished` probes `#data-preloaded, header.d-header` -> `"ok"`, `noteOriginProbeClean`
        // MUST clear `mainFrameChallenge` & `interactiveRequired` and promote `mainFrameStatus = 200`
        // so Rust's verify loop never wedges in `"main_frame_blocked"` waiting for manual close!
        host.noteModalChallengeDetected(interactive = false)
        assertTrue(host.mainFrameChallenge)
        host.noteOriginProbeClean("https://linux.do/t/3438630")
        assertEquals(200, host.mainFrameStatus)
        assertFalse(host.mainFrameChallenge)
        assertFalse(host.interactiveRequired)
        assertFalse(host.origin404)
        assertTrue(host.originCommitted)
        assertFalse(host.loading)

        // 3. Conversely, when `/challenge` finishes Turnstile and lands on Discourse's 404 `/challenge`
        // document (`origin404 == true, mainFrameStatus == 404`), `noteOriginProbeClean` MUST preserve
        // `404` + `origin404 == true` so Rust enters `HoldMaskAndSettleClearanceInPlace`.
        host.notePageStarted("https://linux.do/challenge")
        host.noteMainFrameNavigation("https://linux.do/challenge", httpStatus = 404, isCfChallenge = false)
        assertTrue(host.origin404)
        host.noteOriginProbeClean("https://linux.do/challenge")
        assertEquals(404, host.mainFrameStatus)
        assertTrue(host.origin404)
        assertFalse(host.mainFrameChallenge)
    }

    @Test
    fun dozeWakeTransientEnonet64RetriesBeforeTemporaryYieldWhileLockdownEpermYieldsImmediately() {
        // Waking from long Android Doze sleep briefly returns ENONET (64) or ENETUNREACH (101)
        // from netd before UID idle firewall rules lift: attempts 1..2 retry without killing ECH,
        // and attempt 3+ yields only temporarily (15s TTL).
        assertEquals(
            RuntimeBindErrnoDisposition.RETRY_TRANSIENT,
            EchGatewayManager.classifyRuntimeBindErrno(errno = 64, consecutiveTransientHits = 1)
        )
        assertEquals(
            RuntimeBindErrnoDisposition.RETRY_TRANSIENT,
            EchGatewayManager.classifyRuntimeBindErrno(errno = 64, consecutiveTransientHits = 2)
        )
        assertEquals(
            RuntimeBindErrnoDisposition.YIELD_TEMPORARY,
            EchGatewayManager.classifyRuntimeBindErrno(errno = 64, consecutiveTransientHits = 3)
        )
        assertEquals(
            RuntimeBindErrnoDisposition.RETRY_TRANSIENT,
            EchGatewayManager.classifyRuntimeBindErrno(errno = 101, consecutiveTransientHits = 1)
        )
        assertEquals(
            RuntimeBindErrnoDisposition.YIELD_TEMPORARY,
            EchGatewayManager.classifyRuntimeBindErrno(errno = 101, consecutiveTransientHits = 3)
        )

        // True OS VPN Lockdown ("Block connections without VPN") returns EPERM (1) / EACCES (13):
        // yields immediately on first hit so traffic falls back cleanly without stalling.
        assertEquals(
            RuntimeBindErrnoDisposition.YIELD_LOCKDOWN,
            EchGatewayManager.classifyRuntimeBindErrno(errno = 1, consecutiveTransientHits = 0)
        )
        assertEquals(
            RuntimeBindErrnoDisposition.YIELD_LOCKDOWN,
            EchGatewayManager.classifyRuntimeBindErrno(errno = 13, consecutiveTransientHits = 0)
        )
        assertEquals(
            RuntimeBindErrnoDisposition.IGNORE,
            EchGatewayManager.classifyRuntimeBindErrno(errno = 0, consecutiveTransientHits = 0)
        )
    }

    @Test
    fun systemHttpProxyEndpointAcceptsLanExclusionsAndPlatformProxyFallbackWhileRejectingForumExclusions() {
        // 1. Clash / FlClash / Sing-box / v2rayNG LAN exclusion lists MUST NOT reject SystemTlsBridge!
        assertEquals(
            "127.0.0.1" to 7890,
            EchGatewayManager.resolveSystemHttpProxyEndpointFromConfig(
                httpsProxyHost = "127.0.0.1",
                httpsProxyPort = "7890",
                exclusionList = listOf("localhost", "127.*", "10.*", "192.168.*")
            )
        )
        assertEquals(
            "127.0.0.1" to 7890,
            EchGatewayManager.resolveSystemHttpProxyEndpointFromConfig(
                httpsProxyHost = "",
                httpsProxyPort = "",
                platformProxyHost = "127.0.0.1",
                platformProxyPort = 7890,
                exclusionList = listOf("localhost,127.0.0.1,192.168.0.0/16")
            ),
            "Must fall back to ConnectivityManager.defaultProxy host:port when https.proxyHost is blank"
        )
        assertEquals(
            "::1" to 10809,
            EchGatewayManager.resolveSystemHttpProxyEndpointFromConfig(
                platformProxyHost = "[::1]",
                platformProxyPort = 10809,
                exclusionList = listOf("localhost", "127.*")
            )
        )

        // 2. Exclusions that genuinely bypass linux.do or ldstatic.com MUST still return null.
        assertEquals(
            null,
            EchGatewayManager.resolveSystemHttpProxyEndpointFromConfig(
                httpsProxyHost = "127.0.0.1",
                httpsProxyPort = "7890",
                exclusionList = listOf("localhost", "linux.do")
            )
        )
        assertEquals(
            null,
            EchGatewayManager.resolveSystemHttpProxyEndpointFromConfig(
                httpsProxyHost = "127.0.0.1",
                httpsProxyPort = "7890",
                exclusionList = listOf("*.ldstatic.com")
            )
        )
        assertEquals(
            null,
            EchGatewayManager.resolveSystemHttpProxyEndpointFromConfig(
                platformProxyHost = "127.0.0.1",
                platformProxyPort = 7890,
                httpNonProxyHosts = "localhost|*.linux.do"
            )
        )

        // 3. Self-port loopback, PAC, SOCKS, credentials, and non-numeric hostnames are rejected.
        assertEquals(
            null,
            EchGatewayManager.resolveSystemHttpProxyEndpointFromConfig(
                platformProxyHost = "127.0.0.1",
                platformProxyPort = 38297,
                selfPorts = setOf(38297)
            )
        )
        assertEquals(
            null,
            EchGatewayManager.resolveSystemHttpProxyEndpointFromConfig(
                platformProxyHost = "proxy.corp.example",
                platformProxyPort = 8080
            )
        )
        assertEquals(
            null,
            EchGatewayManager.resolveSystemHttpProxyEndpointFromConfig(
                platformProxyHost = "127.0.0.1",
                platformProxyPort = 7890,
                pacFileUrl = "http://127.0.0.1:7890/ proxy.pac"
            )
        )
    }

    @Test
    fun activeEchDirectDozeWakePhysHandleZeroKeepsGatewayAliveAndResetsOnRecoveryOrModeSwitch() {
        do_.linux.lindo.core.network.resetActiveEchDirectKeepaliveInCore("android_test")
        try {
            // 1. Given FORCE_DIRECT + VPN + EchDirect already active, when Doze wake cell -> wifi drops
            //    physHandle to 0L for 1..2 probes, Core returns KeepActiveAndRetry (+700ms).
            val hit1 = do_.linux.lindo.core.network.evaluateActiveEchDirectKeepaliveFromCore(
                mode = do_.linux.lindo.core.network.EchRoutingMode.FORCE_DIRECT,
                vpnNow = true,
                echDirectAlreadyActive = true,
                physHandle = 0L,
                canBindPhys = false,
                bindErrno = 0,
                scope = "android_test"
            )
            assertTrue(hit1.keepActive)
            assertEquals(do_.linux.lindo.core.network.ActiveEchDirectKeepaliveAction.KEEP_ACTIVE_AND_RETRY, hit1.action)
            assertEquals(700L, hit1.retryAfterMs)
            assertEquals(1, hit1.consecutiveTransientHits)

            val hit2 = do_.linux.lindo.core.network.evaluateActiveEchDirectKeepaliveFromCore(
                mode = do_.linux.lindo.core.network.EchRoutingMode.FORCE_DIRECT,
                vpnNow = true,
                echDirectAlreadyActive = true,
                physHandle = 0L,
                canBindPhys = false,
                bindErrno = 0,
                scope = "android_test"
            )
            assertTrue(hit2.keepActive)
            assertEquals(2, hit2.consecutiveTransientHits)

            // 2. When wlan0 comes online within the grace window, Core returns BindReady and resets counter.
            val recovered = do_.linux.lindo.core.network.evaluateActiveEchDirectKeepaliveFromCore(
                mode = do_.linux.lindo.core.network.EchRoutingMode.FORCE_DIRECT,
                vpnNow = true,
                echDirectAlreadyActive = true,
                physHandle = 4329024L,
                canBindPhys = true,
                bindErrno = 0,
                scope = "android_test"
            )
            assertFalse(recovered.keepActive)
            assertFalse(recovered.shouldYield)
            assertEquals(do_.linux.lindo.core.network.ActiveEchDirectKeepaliveAction.BIND_READY, recovered.action)
            assertEquals(0, recovered.consecutiveTransientHits)

            // 3. Manual / rescue-bar switch away from FORCE_DIRECT resets keepalive immediately and never blocks.
            val hitBeforeSwitch = do_.linux.lindo.core.network.evaluateActiveEchDirectKeepaliveFromCore(
                mode = do_.linux.lindo.core.network.EchRoutingMode.FORCE_DIRECT,
                vpnNow = true,
                echDirectAlreadyActive = true,
                physHandle = 0L,
                canBindPhys = false,
                scope = "android_test"
            )
            assertTrue(hitBeforeSwitch.keepActive)

            val switchedMode = do_.linux.lindo.core.network.evaluateActiveEchDirectKeepaliveFromCore(
                mode = do_.linux.lindo.core.network.EchRoutingMode.SMART_AUTO,
                vpnNow = true,
                echDirectAlreadyActive = true,
                physHandle = 0L,
                canBindPhys = false,
                scope = "android_test"
            )
            assertFalse(switchedMode.keepActive)
            assertEquals(do_.linux.lindo.core.network.ActiveEchDirectKeepaliveAction.NOT_APPLICABLE, switchedMode.action)

            // 4. Permanent lockdown EPERM(1) or >2 exhausted transient probes yield cleanly.
            val lockdown = do_.linux.lindo.core.network.evaluateActiveEchDirectKeepaliveFromCore(
                mode = do_.linux.lindo.core.network.EchRoutingMode.FORCE_DIRECT,
                vpnNow = true,
                echDirectAlreadyActive = true,
                physHandle = 4329024L,
                canBindPhys = false,
                bindErrno = 1,
                scope = "android_test"
            )
            assertFalse(lockdown.keepActive)
            assertTrue(lockdown.shouldYield)
            assertEquals(do_.linux.lindo.core.network.ActiveEchDirectKeepaliveAction.YIELD_TO_SYSTEM, lockdown.action)
        } finally {
            do_.linux.lindo.core.network.resetActiveEchDirectKeepaliveInCore("android_test")
        }
    }

    @Test
    fun setCookiesNeverWritesCfClearanceAndClearForumClearancePreservesChipsPartitioned() = runTest {
        val writtenSpecs = mutableListOf<Pair<String, String>>()
        var flushCalls = 0
        val fakeStore = object : AndroidLindoWebViewHost.BridgeCookieStoreOps {
            // Simulate duplicate host-only + CHIPS Partitioned + domain cf_clearance entries
            // requiring multi-round setCookie + flush convergence.
            private val clearanceEntries = mutableListOf(
                "stale_host_unpartitioned",
                "stale_host_partitioned",
                "stale_domain_old",
                "fresh_chips_winner"
            )

            override suspend fun setCookiesBatch(entries: List<Pair<String, String>>): Boolean {
                writtenSpecs += entries
                val hasMaxAgeZero = entries.any { it.second.contains("Max-Age=0") }
                val hasDomainPurge = entries.any { it.second.contains("Domain=.linux.do") && it.second.contains("Max-Age=0") }
                val hasPartitionedPurge = entries.any { it.second.contains("; SameSite=None; Partitioned") && it.second.contains("Max-Age=0") }
                if (hasMaxAgeZero && hasPartitionedPurge) {
                    // Simulate Chromium CookieManager expiring at most 1 matching variant per round.
                    if (hasDomainPurge) {
                        if (clearanceEntries.isNotEmpty()) clearanceEntries.removeAt(0)
                    } else {
                        val hostIdx = clearanceEntries.indexOfFirst { it.startsWith("stale_host_") }
                        if (hostIdx >= 0) clearanceEntries.removeAt(hostIdx)
                    }
                }
                for ((_, spec) in entries) {
                    if (spec.startsWith("cf_clearance=") && !spec.contains("Max-Age=0")) {
                        val v = spec.substringAfter("cf_clearance=").substringBefore(';')
                        clearanceEntries.add(v)
                    }
                }
                return true
            }

            override fun getCookieHeader(origin: String): String =
                (listOf("_t=live_session_t") + clearanceEntries.map { "cf_clearance=$it" }).joinToString("; ")

            override fun flush() {
                flushCalls++
            }
        }

        // 1. "setCookies" MUST write _t and _forum_session ONLY — never synthetic cf_clearance!
        val incoming = buildJsonArray {
            add(buildJsonObject { put("name", "_t"); put("value", "tok_123") })
            add(buildJsonObject { put("name", "_forum_session"); put("value", "sess_456") })
            add(buildJsonObject { put("name", "cf_clearance"); put("value", "FORBIDDEN_UNPARTITIONED_CF"); put("domain", ".linux.do") })
        }
        AndroidLindoWebViewHost.applyBridgeSetCookies(incoming, fakeStore)
        assertEquals(2, writtenSpecs.size)
        assertTrue(writtenSpecs.any { it.second.startsWith("_t=tok_123;") })
        assertTrue(writtenSpecs.any { it.second.startsWith("_forum_session=sess_456;") })
        assertFalse(writtenSpecs.any { it.second.startsWith("cf_clearance=") }, "setCookies must NEVER write cf_clearance")

        // 2. "clearForumClearance" with non-empty keepValue purges across multiple flushed rounds
        //    with `; SameSite=None; Partitioned` specs and re-seeds keepValue WITH `; Partitioned`!
        writtenSpecs.clear()
        flushCalls = 0
        AndroidLindoWebViewHost.clearForumClearanceCookies(keepValue = "fresh_chips_winner", store = fakeStore)
        assertTrue(flushCalls >= 3, "Multi-round CHIPS purge + reseed must flush across rounds (actual=$flushCalls)")
        assertTrue(
            writtenSpecs.any { it.second.contains("Max-Age=0") && it.second.contains("; SameSite=None; Partitioned") },
            "Expiry specs must include `; SameSite=None; Partitioned`"
        )
        val reseedSpec = writtenSpecs.last().second
        assertEquals(
            "cf_clearance=fresh_chips_winner; Domain=.linux.do; Path=/; Max-Age=39600; Secure; HttpOnly; SameSite=None; Partitioned",
            reseedSpec
        )
        assertEquals("_t=live_session_t; cf_clearance=fresh_chips_winner", fakeStore.getCookieHeader("https://linux.do"))
    }

    @Test
    fun challengeAndAuthUrlsAreExcludedFromOriginHealthyAndBinaryHelperInjection() {
        assertTrue(MainActivity.isChallengeOrAuthDocumentUrl("https://linux.do/challenge"))
        assertTrue(MainActivity.isChallengeOrAuthDocumentUrl("https://linux.do/challenge?force=1#lindo-verify"))
        assertTrue(MainActivity.isChallengeOrAuthDocumentUrl("https://linux.do/login"))
        assertTrue(MainActivity.isChallengeOrAuthDocumentUrl("https://linux.do/session/otp/token123"))

        assertFalse(MainActivity.isChallengeOrAuthDocumentUrl("https://linux.do/"))
        assertFalse(MainActivity.isChallengeOrAuthDocumentUrl("https://linux.do/about"))
        assertFalse(MainActivity.isChallengeOrAuthDocumentUrl("https://linux.do/__lindo_bridge__"))
        assertFalse(MainActivity.isChallengeOrAuthDocumentUrl("https://linux.do/t/topic/3438630"))
    }

    @OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)
    @Test
    fun verifiedEventSkipsSilentUiReloadAndDelaysAuxiliaryWakeupsDuringAutoReplay() = runTest {
        val testDispatcher = StandardTestDispatcher(testScheduler)
        val host = AndroidLindoWebViewHost(
            scope = CoroutineScope(SupervisorJob() + testDispatcher),
            getApiWebView = { null },
            ensureApiWebView = { null },
            getCookieManager = { error("unused") },
            runOnCookieIo = { block -> block() },
            runWithNavLock = { block -> block() },
            openExternalBrowser = {},
            onParkWebViewInTinyHost = {},
            onPersistEncryptedSession = {}
        )

        val bridgeCalls = mutableListOf<Pair<Boolean, Boolean>>()
        var legacySilentCalls = 0
        PlatformSessionRecovery.onBridgeVerified = { autoReplaying, refreshBlocked ->
            bridgeCalls += autoReplaying to refreshBlocked
        }
        PlatformSessionRecovery.onSilentVerifyPassed = { legacySilentCalls++ }
        try {
            // 1. silent = true -> zero foreground UI reload callbacks!
            host.handleCorePushEvent("lindo://verified", """{"silent":true,"autoReplaying":false,"refreshBlocked":false}""")
            assertTrue(bridgeCalls.isEmpty(), "Silent background refresh must not trigger foreground UI reloads")
            assertEquals(0, legacySilentCalls)

            // 2. autoReplaying = true -> notifies onBridgeVerified(true, false) immediately, while delaying
            //    ScreenTrackEngine.clearSendBlock() auxiliary wakeup by 800ms so Rust 1x replay runs solo!
            ScreenTrackEngine.resetForTest()
            ScreenTrackEngine.pauseAndDropForSiteVerification(nowMs = 10_000L)
            ScreenTrackEngine.consolidateBatch(777, 1500, mapOf(1 to 1500))
            assertEquals(null, ScreenTrackEngine.popNextSendableBatch(nowMs = 11_000L))

            host.handleCorePushEvent("lindo://verified", """{"silent":false,"autoReplaying":true,"refreshBlocked":false}""")
            assertEquals(listOf(true to false), bridgeCalls)
            advanceTimeBy(700L)
            assertEquals(null, ScreenTrackEngine.popNextSendableBatch(nowMs = 11_000L), "Auxiliary timings wakeup must wait 800ms while autoReplaying=true")
            advanceTimeBy(150L)
            assertTrue(ScreenTrackEngine.popNextSendableBatch(nowMs = 11_000L) != null, "Auxiliary timings wakeup fires after 800ms")
        } finally {
            host.unregister()
            do_.linux.lindo.core.network.discourseMessageBus.stop()
            LinuxDoRepository.clearTransientRateLimit()
            PlatformSessionRecovery.onBridgeVerified = null
            PlatformSessionRecovery.onSilentVerifyPassed = null
            ScreenTrackEngine.resetForTest()
        }
    }

    @Test
    fun sdk37PreStartHttpErrorCarryOverPreventsDoubleChallengeCountAndPreservesOrigin404() {
        val host = newTestWebViewHost()

        // 1. Android SDK 37 order: onReceivedHttpError(403 CF) fires ~107ms BEFORE onPageStarted.
        //    Pass #1 must stay mainFrameChallengeCount == 1 even after DOM probe runs.
        host.noteMainFrameNavigation("https://linux.do/challenge", httpStatus = 403, isCfChallenge = true, nowElapsedMs = 1_000L)
        assertEquals(1, host.mainFrameChallengeCount)
        assertTrue(host.notePageStarted("https://linux.do/challenge", nowElapsedMs = 1_107L))
        assertEquals(403, host.mainFrameStatus)
        assertTrue(host.mainFrameChallenge)
        assertFalse(host.origin404)
        assertFalse(host.originCommitted)
        host.noteModalChallengeDetected(interactive = false)
        assertEquals(1, host.mainFrameChallengeCount, "DOM probe on same document must not double-count pass #1 to 2")

        // 2. Genuine 2nd challenge reload on SDK 37 (while pass #1 already had HTTP error):
        //    counts once (1 -> 2) and survives its trailing onPageStarted.
        host.noteMainFrameNavigation("https://linux.do/challenge", httpStatus = 403, isCfChallenge = true, nowElapsedMs = 16_000L)
        assertEquals(2, host.mainFrameChallengeCount)
        assertTrue(host.notePageStarted("https://linux.do/challenge", nowElapsedMs = 16_104L))
        assertEquals(403, host.mainFrameStatus)
        assertTrue(host.mainFrameChallenge)
        host.noteModalChallengeDetected(interactive = false)
        assertEquals(2, host.mainFrameChallengeCount, "Pass #2 DOM probe must keep count at 2")

        // 3. Post-Turnstile redirect to /challenge origin 404 on SDK 37:
        //    onReceivedHttpError(404) followed 100ms later by onPageStarted MUST preserve origin404=true!
        host.noteMainFrameNavigation("https://linux.do/challenge", httpStatus = 404, isCfChallenge = false, nowElapsedMs = 20_000L)
        assertTrue(host.origin404)
        assertTrue(host.notePageStarted("https://linux.do/challenge", nowElapsedMs = 20_100L))
        assertEquals(404, host.mainFrameStatus)
        assertTrue(host.origin404, "Trailing onPageStarted must not wipe /challenge origin404")
        assertFalse(host.mainFrameChallenge)

        // 4. Normal SDK 29-36 order (onPageStarted BEFORE onReceivedHttpError):
        //    a subsequent HTTP 200 reload's onPageStarted MUST cleanly reset status to 0 with no stale carry-over.
        host.noteModalVerifyPassed()
        assertFalse(host.notePageStarted("https://linux.do/t/3456181", nowElapsedMs = 30_000L))
        host.noteMainFrameNavigation("https://linux.do/t/3456181", httpStatus = 403, isCfChallenge = true, nowElapsedMs = 30_250L)
        assertEquals(1, host.mainFrameChallengeCount)
        assertFalse(
            host.notePageStarted("https://linux.do/t/3456181", nowElapsedMs = 30_600L),
            "Post-start 403 on older WebView must never carry over into the next HTTP 200 navigation"
        )
        assertEquals(0, host.mainFrameStatus)
        assertFalse(host.mainFrameChallenge)
    }

    @Test
    fun routeChangeDropsStaleQueuedTimingsWithoutBlockingNewTopics() {
        ScreenTrackEngine.resetForTest()
        try {
            val epochBefore = ScreenTrackEngine.currentQueueEpoch()
            ScreenTrackEngine.consolidateBatch(3456181, 4500, mapOf(1 to 4500))
            assertTrue(ScreenTrackEngine.pendingBatchesCount > 0)

            ScreenTrackEngine.dropPendingBatchesForRouteChange()
            assertEquals(0, ScreenTrackEngine.pendingBatchesCount)
            assertTrue(ScreenTrackEngine.currentQueueEpoch() > epochBefore)
            assertEquals(null, ScreenTrackEngine.popNextSendableBatch(nowMs = 50_000L))

            // New topic read after route switch must flush immediately (not blocked for 90s).
            ScreenTrackEngine.consolidateBatch(3456999, 2500, mapOf(1 to 2500))
            val freshBatch = ScreenTrackEngine.popNextSendableBatch(nowMs = 50_100L)
            assertTrue(freshBatch != null && freshBatch.topicId == 3456999)
        } finally {
            ScreenTrackEngine.resetForTest()
        }
    }

    @Test
    fun visibleVerificationModalMasksSettledDiscourseSplashAndClearsImmediatelyOnChallenge() {
        val host = newTestWebViewHost()
        assertTrue(MainActivity.isChallengeOrAuthDocumentUrl("https://linux.do/challenge"))

        // Simulate visible verification modal (`modalVisible == true`, `bridgeModalLoginMode == false`)
        host.modalVisible = true

        // 1. When root `https://linux.do/` passes Turnstile and settles on Discourse forum shell (`#d-splash`),
        //    `noteOriginProbeClean` masks the viewport with "正在确认验证结果…" while Rust reprobes the blocked path.
        host.notePageStarted("https://linux.do/")
        host.noteOriginProbeClean("https://linux.do/")
        assertTrue(host.bridgeMaskVisible)
        assertEquals("正在确认验证结果…", host.bridgeMaskMessage)

        // 2. When Rust escalates to `https://linux.do/challenge` and receives HTTP 403 Cloudflare challenge,
        //    the mask MUST clear immediately so Turnstile is never covered.
        host.noteMainFrameNavigation("https://linux.do/challenge", httpStatus = 403, isCfChallenge = true)
        assertFalse(host.bridgeMaskVisible)
        host.noteModalChallengeDetected(interactive = true)
        assertTrue(host.interactiveRequired)
        assertFalse(host.bridgeMaskVisible)

        // 3. Once Turnstile on `/challenge` passes to Discourse origin 404 (`!isCfChallenge`),
        //    the mask activates immediately to conceal Discourse's 404 `#d-splash` HTML during settle.
        host.noteMainFrameNavigation("https://linux.do/challenge", httpStatus = 404, isCfChallenge = false)
        assertTrue(host.origin404)
        assertFalse(host.interactiveRequired)
        assertTrue(host.bridgeMaskVisible)
    }

    @Test
    fun announcementSingleTrackEvaluatorSupportsModalBannerDismissAndLiveDisable() {
        val enabledBanner = """
            {
              "schemaVersion": 1,
              "enabled": true,
              "id": "2026-12-31-proxy-first",
              "display": "banner",
              "level": "info",
              "title": "默认网络策略更新",
              "body": "当前版本默认采用代理优先模式。",
              "topicId": 3328943,
              "actionText": "查看详情"
            }
        """.trimIndent()
        val active = do_.linux.lindo.core.update.AppUpdateManager.evaluateAnnouncementRaw(
            rawJson = enabledBanner,
            platform = "android",
            appVersion = "1.2.6-beta.3",
            dismissedIds = emptyList()
        )
        assertTrue(active.active)
        assertEquals("banner", active.display)
        assertEquals(3328943, active.topicId)

        val dismissed = do_.linux.lindo.core.update.AppUpdateManager.evaluateAnnouncementRaw(
            rawJson = enabledBanner,
            platform = "android",
            appVersion = "1.2.6-beta.3",
            dismissedIds = listOf("2026-12-31-proxy-first")
        )
        assertFalse(dismissed.active)
        assertEquals("dismissed", dismissed.reason)

        val disabled = do_.linux.lindo.core.update.AppUpdateManager.evaluateAnnouncementRaw(
            rawJson = """{"schemaVersion":1,"enabled":false,"id":"2026-12-31-proxy-first"}""",
            platform = "android",
            appVersion = "1.2.6-beta.3",
            dismissedIds = emptyList()
        )
        assertFalse(disabled.active)
        assertEquals("disabled", disabled.reason)
    }

    @Test
    fun loginChallengePivotMintsTier2ViaChallengeAndNeverOffersForceDirect() {
        val policy = do_.linux.lindo.core.cf.AndroidVerificationEnginePolicy
        assertFalse(
            policy.canOfferForceDirectRecovery(
                do_.linux.lindo.core.network.EchRuntimeSnapshot(
                    supported = true,
                    active = false,
                    mode = do_.linux.lindo.core.network.EchRoutingMode.SMART_AUTO,
                    vpnActive = true,
                    hasIpv4Route = true
                ),
                do_.linux.lindo.core.network.EchRoutingMode.SMART_AUTO
            )
        )
        assertEquals(
            "pivot_to_tier2_challenge",
            policy.decideLoginChallengePivot(
                currentUrl = "https://linux.do/session/otp/tok",
                requestUrl = "https://linux.do/session/otp/tok",
                isMainFrame = true,
                statusCode = 403,
                isCfChallenge = true,
                alreadyPivotedToChallenge = false
            )
        )
        assertEquals(
            "pivot_to_tier2_challenge",
            policy.decideLoginChallengePivot(
                currentUrl = "https://linux.do/session/otp/tok",
                requestUrl = "https://linux.do/srv/pv",
                isMainFrame = false,
                statusCode = 403,
                isCfChallenge = true,
                alreadyPivotedToChallenge = false
            )
        )
        assertEquals(
            "return_from_tier2_challenge_to_login",
            policy.decideLoginChallengePivot(
                currentUrl = "https://linux.do/challenge",
                requestUrl = "https://linux.do/challenge",
                isMainFrame = true,
                statusCode = 404,
                isCfChallenge = false,
                alreadyPivotedToChallenge = true
            )
        )
        assertEquals(
            "none",
            policy.decideLoginChallengePivot(
                currentUrl = "https://linux.do/session/otp/tok",
                requestUrl = "https://linux.do/session/otp/tok",
                isMainFrame = true,
                statusCode = 403,
                isCfChallenge = true,
                alreadyPivotedToChallenge = true
            )
        )

        // SDK 37 regression: onReceivedHttpError(403, /challenge) fires ~10ms BEFORE onPageStarted(/challenge).
        // When /challenge's 403 Turnstile HTML finishes loading (`onPageFinished`), it MUST NEVER auto-complete
        // back to `startUrl` while DOM is `'cf'`, `'loading'`, `'other'`, or `'err'`; only an explicit settled
        // Discourse origin DOM (`'origin'`) or `onReceivedHttpError(404, !isCfChallenge)` may complete.
        assertEquals(
            "none",
            policy.decideLoginChallengePivot(
                currentUrl = "https://linux.do/challenge",
                requestUrl = "https://linux.do/challenge",
                isMainFrame = true,
                statusCode = 403,
                isCfChallenge = true,
                alreadyPivotedToChallenge = true
            )
        )
        assertFalse(policy.shouldCompleteTier2ChallengeOnSettledDom(true, false, "cf"))
        assertFalse(policy.shouldCompleteTier2ChallengeOnSettledDom(true, false, "loading"))
        assertFalse(policy.shouldCompleteTier2ChallengeOnSettledDom(true, false, "other"))
        assertFalse(policy.shouldCompleteTier2ChallengeOnSettledDom(true, false, null))
        assertFalse(policy.shouldCompleteTier2ChallengeOnSettledDom(true, true, "origin"))
        assertFalse(policy.shouldCompleteTier2ChallengeOnSettledDom(false, false, "origin"))
        assertTrue(policy.shouldCompleteTier2ChallengeOnSettledDom(true, false, "origin"))

        // Back-press hygiene: inside `login == true`, Back on `linux.do` dismisses the modal rather than
        // stepping backward into cached `/challenge` history, while external OAuth hosts still navigate back.
        assertFalse(
            policy.shouldNavigateBackInsideModal(
                login = true,
                canGoBack = true,
                currentUrl = "https://linux.do/session/otp/tok"
            )
        )
        assertFalse(
            policy.shouldNavigateBackInsideModal(
                login = true,
                canGoBack = true,
                currentUrl = "https://linux.do/challenge"
            )
        )
        assertTrue(
            policy.shouldNavigateBackInsideModal(
                login = true,
                canGoBack = true,
                currentUrl = "https://accounts.google.com/o/oauth2/v2/auth"
            )
        )
        assertTrue(
            policy.shouldNavigateBackInsideModal(
                login = false,
                canGoBack = true,
                currentUrl = "https://linux.do/t/topic/123"
            )
        )
        assertFalse(
            policy.shouldNavigateBackInsideModal(
                login = false,
                canGoBack = false,
                currentUrl = "https://linux.do/t/topic/123"
            )
        )
    }

    @Test
    fun onPageFinishedNeverPromotesClearanceCookiesDuringActiveChallengeOrAuthDocuments() {
        // Active 403 challenge loop or /challenge /login /session/otp documents MUST NOT promote
        // unverified `cf_clearance` values into `CfClearanceAuthority` (`cfHealthy=true`).
        assertFalse(
            AndroidLindoWebViewHost.shouldSyncBrowserCookiesOnPageFinished(
                url = "https://linux.do/challenge",
                mainFrameChallenge = true,
                bootstrapChallenged = true
            )
        )
        assertFalse(
            AndroidLindoWebViewHost.shouldSyncBrowserCookiesOnPageFinished(
                url = "https://linux.do/challenge",
                mainFrameChallenge = false,
                bootstrapChallenged = false
            )
        )
        assertFalse(
            AndroidLindoWebViewHost.shouldSyncBrowserCookiesOnPageFinished(
                url = "https://linux.do/t/3458137",
                mainFrameChallenge = true,
                bootstrapChallenged = false
            )
        )
        assertFalse(
            AndroidLindoWebViewHost.shouldSyncBrowserCookiesOnPageFinished(
                url = "https://linux.do/t/3458137",
                mainFrameChallenge = false,
                bootstrapChallenged = true
            )
        )
        assertFalse(
            AndroidLindoWebViewHost.shouldSyncBrowserCookiesOnPageFinished(
                url = "https://linux.do/login",
                mainFrameChallenge = false,
                bootstrapChallenged = false
            )
        )
        assertFalse(
            AndroidLindoWebViewHost.shouldSyncBrowserCookiesOnPageFinished(
                url = "https://linux.do/session/otp/abc123",
                mainFrameChallenge = false,
                bootstrapChallenged = false
            )
        )

        // Clean settled Discourse forum documents MUST still sync cookies normally.
        assertTrue(
            AndroidLindoWebViewHost.shouldSyncBrowserCookiesOnPageFinished(
                url = "https://linux.do/t/3458137",
                mainFrameChallenge = false,
                bootstrapChallenged = false
            )
        )
        assertTrue(
            AndroidLindoWebViewHost.shouldSyncBrowserCookiesOnPageFinished(
                url = "https://linux.do/",
                mainFrameChallenge = false,
                bootstrapChallenged = false
            )
        )
    }

    @Test
    fun bridgeManagedDocumentJsProbesStayDisabledOnChallengeAndAuthDocuments() {
        assertFalse(
            AndroidLindoWebViewHost.shouldRunBridgeDocumentJsProbes(
                url = "https://linux.do/challenge",
                mainFrameChallenge = true
            )
        )
        assertFalse(
            AndroidLindoWebViewHost.shouldRunBridgeDocumentJsProbes(
                url = "https://linux.do/challenge",
                mainFrameChallenge = false
            )
        )
        assertFalse(
            AndroidLindoWebViewHost.shouldRunBridgeDocumentJsProbes(
                url = "https://linux.do/",
                mainFrameChallenge = true
            )
        )
        assertFalse(
            AndroidLindoWebViewHost.shouldRunBridgeDocumentJsProbes(
                url = "https://linux.do/login",
                mainFrameChallenge = false
            )
        )
        assertFalse(
            AndroidLindoWebViewHost.shouldRunBridgeDocumentJsProbes(
                url = "https://linux.do/session/otp/abc123",
                mainFrameChallenge = false
            )
        )
        assertTrue(
            AndroidLindoWebViewHost.shouldRunBridgeDocumentJsProbes(
                url = "https://linux.do/",
                mainFrameChallenge = false
            )
        )
        assertTrue(
            AndroidLindoWebViewHost.shouldRunBridgeDocumentJsProbes(
                url = "https://linux.do/t/3458137",
                mainFrameChallenge = false
            )
        )
        assertTrue(
            AndroidLindoWebViewHost.shouldRunBridgeDocumentJsProbes(
                url = "https://linux.do/__lindo_bridge__",
                mainFrameChallenge = false
            )
        )
    }

    @Test
    fun coilStartupTrimMemoryGuardAndBrowseModalRedEnvelopeChallengeProtection() {
        // 1. Cold-start / re-entrant onTrimMemory(40 = TRIM_MEMORY_BACKGROUND) before ImageLoader
        // construction completes MUST clear AST caches without calling SingletonImageLoader.get(),
        // then clear both caches once newImageLoader finishes.
        val gate = AndroidCoilLifecycleGate()
        var coilClears = 0
        var astClears = 0
        assertFalse(gate.imageLoaderCreated)
        assertTrue(
            gate.onTrimMemory(
                level = android.content.ComponentCallbacks2.TRIM_MEMORY_BACKGROUND,
                clearCoilMemoryCache = { coilClears++ },
                clearAstCache = { astClears++ }
            )
        )
        assertEquals(0, coilClears)
        assertEquals(1, astClears)

        val built = gate.createImageLoader {
            // Re-entrant trimMemory during builder execution must still skip SingletonImageLoader.get().
            gate.onTrimMemory(
                level = android.content.ComponentCallbacks2.TRIM_MEMORY_BACKGROUND,
                clearCoilMemoryCache = { coilClears++ },
                clearAstCache = { astClears++ }
            )
            "configured_coil_loader"
        }
        assertEquals("configured_coil_loader", built)
        assertTrue(gate.imageLoaderCreated)
        assertEquals(0, coilClears)
        assertEquals(2, astClears)

        assertFalse(
            gate.onTrimMemory(
                level = android.content.ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN,
                clearCoilMemoryCache = { coilClears++ },
                clearAstCache = { astClears++ }
            )
        )
        assertEquals(0, coilClears)
        assertTrue(
            gate.onTrimMemory(
                level = android.content.ComponentCallbacks2.TRIM_MEMORY_BACKGROUND,
                clearCoilMemoryCache = { coilClears++ },
                clearAstCache = { astClears++ }
            )
        )
        assertEquals(1, coilClears)
        assertEquals(3, astClears)

        val policy = do_.linux.lindo.core.cf.AndroidVerificationEnginePolicy
        val browse = do_.linux.lindo.core.network.WebPagePurpose.BROWSE

        // 2. Algorithmic darkening / SDK < 33 FORCE_DARK_ON must stay OFF on all *.linux.do ecosystem
        // modals (red envelopes, CDK, Connect, Mini-Apps) and any modal that hit Cloudflare Turnstile,
        // while rejecting RFC 3986 userinfo host-spoofing (`https://x.linux.do:80@evil.com/...`).
        assertFalse(
            policy.shouldAllowModalAlgorithmicDarkening(
                isDark = true,
                login = false,
                purpose = browse,
                initialUrl = "https://credit.linux.do/redenvelope/123456",
                currentHost = "credit.linux.do",
                sawChallenge = false
            )
        )
        assertFalse(
            policy.shouldAllowModalAlgorithmicDarkening(
                isDark = true,
                login = false,
                purpose = browse,
                initialUrl = "https://linux.do/apps/019a2a58-0000-7000-8000-000000000001",
                currentHost = "linux.do",
                sawChallenge = false
            )
        )
        assertFalse(
            policy.shouldAllowModalAlgorithmicDarkening(
                isDark = true,
                login = false,
                purpose = browse,
                initialUrl = "https://cdk.linux.do/receive/gift-1",
                currentHost = "connect.linux.do",
                sawChallenge = false
            )
        )
        assertFalse(
            policy.shouldAllowModalAlgorithmicDarkening(
                isDark = true,
                login = false,
                purpose = browse,
                initialUrl = "https://example.com/post",
                currentHost = "example.com",
                sawChallenge = true
            )
        )
        assertTrue(
            policy.shouldAllowModalAlgorithmicDarkening(
                isDark = true,
                login = false,
                purpose = browse,
                initialUrl = "https://example.com/post",
                currentHost = "example.com",
                sawChallenge = false
            )
        )
        assertTrue(
            policy.shouldAllowModalAlgorithmicDarkening(
                isDark = true,
                login = false,
                purpose = browse,
                initialUrl = "https://credit.linux.do:80@evil.example/phish",
                currentHost = "evil.example",
                sawChallenge = false
            )
        )
        assertFalse(
            policy.shouldAllowModalAlgorithmicDarkening(
                isDark = false,
                login = false,
                purpose = browse,
                initialUrl = "https://example.com/post",
                currentHost = "example.com",
                sawChallenge = false
            )
        )

        // 3. Single-track Core challenge protection & post-challenge return URL resolution for BROWSE modals.
        assertTrue(
            policy.shouldEnableModalLinuxDoChallengeProtection(
                login = false,
                purpose = browse,
                initialUrl = "https://credit.linux.do/redenvelope/123456",
                currentUrl = "https://linux.do/session/sso_provider?sso=abc&sig=def"
            )
        )
        assertTrue(
            policy.shouldEnableModalLinuxDoChallengeProtection(
                login = false,
                purpose = browse,
                initialUrl = "https://linux.do/apps/019a",
                currentUrl = "https://linux.do/apps/019a"
            )
        )
        assertFalse(
            policy.shouldEnableModalLinuxDoChallengeProtection(
                login = false,
                purpose = browse,
                initialUrl = "https://github.com/lucaslus/LinDo",
                currentUrl = "https://github.com/lucaslus/LinDo"
            )
        )
        assertFalse(
            policy.shouldEnableModalLinuxDoChallengeProtection(
                login = false,
                purpose = browse,
                initialUrl = "https://foo.linux.do:80@evil.example/phish",
                currentUrl = "https://foo.linux.do:80@evil.example/phish"
            )
        )

        // OAuth/SSO/cloudflare/spoofed hops restart cleanly from startUrl; non-ephemeral pages preserve query+hash.
        assertEquals(
            "https://credit.linux.do/redenvelope/123456",
            policy.resolveModalPostChallengeReturnUrl(
                login = false,
                startUrl = "https://credit.linux.do/redenvelope/123456",
                prePivotUrl = "https://linux.do/session/sso_provider?sso=abc&sig=def"
            )
        )
        assertEquals(
            "https://linux.do/apps/019a2a58?next=/login&id=7#session",
            policy.resolveModalPostChallengeReturnUrl(
                login = false,
                startUrl = "https://linux.do/apps",
                prePivotUrl = "https://linux.do/apps/019a2a58?next=/login&id=7#session"
            )
        )
        assertEquals(
            "https://credit.linux.do/redenvelope/123456",
            policy.resolveModalPostChallengeReturnUrl(
                login = false,
                startUrl = "https://credit.linux.do/redenvelope/123456",
                prePivotUrl = "https://x.linux.do:80@evil.example/apps/1"
            )
        )
        assertFalse(
            policy.shouldNavigateBackInsideModal(
                login = false,
                canGoBack = true,
                currentUrl = "https://linux.do/challenge?pivot=1#mask"
            )
        )
        assertTrue(
            policy.shouldNavigateBackInsideModal(
                login = false,
                canGoBack = true,
                currentUrl = "https://linux.do/challenge-topic"
            )
        )
    }
}
