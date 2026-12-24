package do_.linux.lindo

import do_.linux.lindo.core.copy.isSiteVerificationError
import do_.linux.lindo.core.network.CF_MITIGATED_CHALLENGE_PREFIX
import do_.linux.lindo.core.network.CfClearanceAuthority
import do_.linux.lindo.core.cf.CookieSentinel
import do_.linux.lindo.core.network.LinuxDoRepository
import do_.linux.lindo.core.network.NetworkPolicyEngine
import do_.linux.lindo.core.network.NetworkRecoveryPolicy
import do_.linux.lindo.core.session.UserApiKeyAuthManager
import do_.linux.lindo.core.policy.VerifyCoordinator
import do_.linux.lindo.core.policy.VerifyJoin
import do_.linux.lindo.core.policy.VerifyPresentation
import kotlinx.coroutines.runBlocking
import java.util.concurrent.atomic.AtomicInteger
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class RealServerChallengeFlowTest {

    @BeforeTest
    fun setUp() {
        NetworkRecoveryPolicy.androidEnabled = true
        UserApiKeyAuthManager.requireBrowserTransportOnly = true
        UserApiKeyAuthManager.platformHandlesChallengeAndRateLimit = true
        NetworkPolicyEngine.resetForTesting()
        CfClearanceAuthority.reset()
        CookieSentinel.clearAll()
        LinuxDoRepository.clearTransientRateLimit()
        LinuxDoRepository.clearChallengeCooldown()
    }

    @AfterTest
    fun tearDown() {
        NetworkRecoveryPolicy.androidVerifying = false
        NetworkRecoveryPolicy.androidEnabled = false
        UserApiKeyAuthManager.requireBrowserTransportOnly = false
        UserApiKeyAuthManager.platformHandlesChallengeAndRateLimit = false
        UserApiKeyAuthManager.webViewHttpExecutor = null
        NetworkPolicyEngine.resetForTesting()
        CfClearanceAuthority.reset()
        LinuxDoRepository.clearTransientRateLimit()
        LinuxDoRepository.clearChallengeCooldown()
    }

    @Test
    fun ineffectiveClearanceEnters60sCooldownAndManualVerifyAlwaysBypasses() {
        val c = VerifyCoordinator()
        val t0 = 1_000_000L

        val leader = c.joinOrStart(VerifyPresentation.BLOCKING, nowMs = t0) as VerifyJoin.Leader
        c.finishFlight(round = leader.round, passed = true, finalPresentation = VerifyPresentation.BLOCKING, nowMs = t0 + 500L)

        // Post-verify single retry still gets challenged -> 60s ineffective cooldown
        val remainMs = c.recordIneffectiveClearance(leader.round, nowMs = t0 + 700L)
        assertEquals(60_000L, remainMs)
        assertTrue(c.isInCooldown(t0 + 1_000L))
        assertTrue(c.hasUnresolvedIneffectiveClearance(t0 + 1_000L))

        // Automatic foreground challenge during 60s is blocked from opening verify UI
        val blocked = c.joinOrStart(VerifyPresentation.BLOCKING, nowMs = t0 + 15_000L)
        assertTrue(blocked is VerifyJoin.BlockedByCooldown && blocked.ineffective)

        // Explicit manual verify clears cooldown and starts immediately
        c.clearCooldownForManualVerify()
        assertFalse(c.isInCooldown(t0 + 16_000L))
        assertFalse(c.hasUnresolvedIneffectiveClearance(t0 + 16_000L))
        val manualLeader = c.joinOrStart(VerifyPresentation.MANUAL, nowMs = t0 + 16_000L)
        assertTrue(manualLeader is VerifyJoin.Leader)
    }

    @Test
    fun manualVerifyCompletionCoalescesImmediateReloadInto60sCooldownWhenStillBlocked() {
        val c = VerifyCoordinator()
        val t0 = 2_000_000L

        val manualRound = c.recordManualVerifyCompleted(nowMs = t0)
        // Auto-reload 200ms after manual verify closes hits CF challenge -> RecentPass (no 2nd modal!)
        val join = c.joinOrStart(VerifyPresentation.BLOCKING, nowMs = t0 + 200L)
        assertEquals(VerifyJoin.RecentPass(manualRound), join)

        // Replay still hits CF challenge -> enters 60s cooldown
        val remain = c.recordIneffectiveClearance(manualRound, nowMs = t0 + 400L)
        assertEquals(60_000L, remain)
        assertTrue(c.joinOrStart(VerifyPresentation.BLOCKING, nowMs = t0 + 1_000L) is VerifyJoin.BlockedByCooldown)
    }

    @Test
    fun threeConsecutiveFailedRoundsEnter30sCooldownWithRoundDedup() {
        val c = VerifyCoordinator()
        var now = 3_000_000L
        repeat(2) {
            val l = c.joinOrStart(VerifyPresentation.BLOCKING, nowMs = now) as VerifyJoin.Leader
            // Duplicate failure record on same round only counts once
            c.recordRoundFailure(l.round, nowMs = now + 100L)
            c.finishFlight(l.round, passed = false, finalPresentation = VerifyPresentation.BLOCKING, nowMs = now + 200L)
            assertFalse(c.isInCooldown(now + 300L))
            now += 1_000L
        }
        val l3 = c.joinOrStart(VerifyPresentation.BLOCKING, nowMs = now) as VerifyJoin.Leader
        c.finishFlight(l3.round, passed = false, finalPresentation = VerifyPresentation.BLOCKING, nowMs = now + 200L)
        assertTrue(c.isInCooldown(now + 300L))
        assertFalse(c.hasUnresolvedIneffectiveClearance(now + 300L))
        val b = c.joinOrStart(VerifyPresentation.BLOCKING, nowMs = now + 500L) as VerifyJoin.BlockedByCooldown
        assertTrue(b.remainMs in 29_000L..30_000L)
    }

    @Test
    fun actionErrorsReportHonestServerMessagesWithoutFabricatedLocal429s() = runBlocking {
        val hits = AtomicInteger(0)
        UserApiKeyAuthManager.webViewHttpExecutor = { url, _, _, _ ->
            hits.incrementAndGet()
            if (url.contains("/boosts.json")) {
                429 to "${CF_MITIGATED_CHALLENGE_PREFIX}<!doctype html><html><head><title>Just a moment...</title></head><body>cf_chl_opt</body></html>"
            } else {
                200 to """{"topic_list":{"topics":[]}}"""
            }
        }

        val c = NetworkPolicyEngine.verifyCoordinator
        val round = c.recordManualVerifyCompleted()
        c.recordIneffectiveClearance(round)

        val boostRes = LinuxDoRepository.createPostBoost(postId = 12345, raw = "测试起飞文案")
        assertFalse(boostRes.ok)
        assertEquals("站点安全检查返回 HTTP 429，请稍后再试", boostRes.errorMessage)
        assertFalse(boostRes.errorMessage.isSiteVerificationError())

        // Unrelated GET requests are NOT locally blocked during 60s ineffective cooldown AND do not wipe out the 60s cooldown
        val topics = LinuxDoRepository.fetchTopics(path = "latest.json")
        assertTrue(topics.isEmpty())
        assertEquals(2, hits.get(), "Both real requests must reach the transport without local fake-429 blocking")
        assertTrue(c.hasUnresolvedIneffectiveClearance(), "Unrelated 200 OK must not clear 60s ineffective-clearance cooldown")
    }
}
