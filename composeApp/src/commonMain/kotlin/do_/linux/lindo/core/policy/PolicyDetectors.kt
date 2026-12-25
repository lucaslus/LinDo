// @contract
// Owned state:    ReadingTimingBackoff (delegates challenge/loop/blackhole detectors to Rust core)
// Inputs/Events:  BackgroundChallengeTracker, ChallengeLoopDetector, TimeoutBlackholeDetector, ManualForceRefreshPolicy
// Forbidden:      poisoning clearance tickets on background telemetry challenges
// Log tag:        [policy.detectors]
// Targeted test:  scripts/fast-verify.sh --compose-only --ui-tests CoreDomainBddContractTest

package do_.linux.lindo.core.policy

import do_.linux.lindo.core.network.*
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put


data class BackgroundChallengeDecision(
    val invalidateClearance: Boolean,
    val requestPrewarm: Boolean,
    val streak: Int,
    val writeStreak: Int,
    val rotateEchStickyIp: Boolean = false,
    val isTelemetryPoll: Boolean = false,
    val cooldownMs: Long = 30_000L
)

class BackgroundChallengeTracker private constructor(private val handleId: Long) : AutoCloseable {
    private val closed = java.util.concurrent.atomic.AtomicBoolean(false)
    constructor(
        staleResetWindowMs: Long = 30L * 60L * 1000L,
        readWaveWindowMs: Long = 5_000L
    ) : this(
        safeJniLong(
            "ug_bg_tracker_create",
            buildJsonObject {
                put("staleResetWindowMs", staleResetWindowMs)
                put("readWaveWindowMs", readWaveWindowMs)
                put("writeBypassesHealthyClearance", false)
            }
        )
    )

    companion object {
        internal fun sharedSingleton(): BackgroundChallengeTracker = BackgroundChallengeTracker(0L)
    }

    fun onBackgroundChallenge(
        isWrite: Boolean,
        hasHealthyClearance: Boolean,
        nowMs: Long = System.currentTimeMillis(),
        isTelemetryPoll: Boolean = false,
        url: String = ""
    ): BackgroundChallengeDecision {
        val obj = safeJniObject(
            "ug_bg_tracker_on_challenge",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("isWrite", isWrite)
                put("hasHealthyClearance", hasHealthyClearance)
                put("nowMs", nowMs)
                put("isTelemetryPoll", isTelemetryPoll)
                if (url.isNotEmpty()) put("url", url)
            }
        )
        return BackgroundChallengeDecision(
            invalidateClearance = obj["invalidateClearance"]?.jsonPrimitive?.booleanOrNull ?: false,
            requestPrewarm = obj["requestPrewarm"]?.jsonPrimitive?.booleanOrNull ?: false,
            streak = obj["streak"]?.jsonPrimitive?.intOrNull ?: 0,
            writeStreak = obj["writeStreak"]?.jsonPrimitive?.intOrNull ?: 0,
            rotateEchStickyIp = obj["rotateEchStickyIp"]?.jsonPrimitive?.booleanOrNull ?: false,
            isTelemetryPoll = obj["isTelemetryPoll"]?.jsonPrimitive?.booleanOrNull ?: isTelemetryPoll,
            cooldownMs = obj["cooldownMs"]?.jsonPrimitive?.longOrNull ?: 30_000L
        )
    }

    fun noteHealthyResponse(isWrite: Boolean) {
        safeJniVoid(
            "ug_bg_tracker_note_healthy",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("isWrite", isWrite)
            }
        )
    }

    fun hasUnresolvedWriteChallenges(): Boolean = safeJniBool(
        "ug_bg_tracker_has_unresolved_writes",
        buildJsonObject {
            put("scope", ANDROID_SCOPE)
            put("handle", handleId)
        }
    )

    fun reset() {
        safeJniVoid(
            "ug_bg_tracker_reset",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
            }
        )
    }

    override fun close() {
        if (handleId > 0L && closed.compareAndSet(false, true)) {
            safeJniVoid("ug_bg_tracker_destroy", buildJsonObject { put("handle", handleId) })
        }
    }
}

enum class ChallengeLoopNetworkEnv {
    SIDE_ROUTER_FAKE_IP,
    LOCAL_VPN,
    SYSTEM_PROXY,
    DIRECT
}

class ChallengeLoopDetector private constructor(private val handleId: Long) : AutoCloseable {
    private val closed = java.util.concurrent.atomic.AtomicBoolean(false)
    constructor(
        passWindowMs: Long = 15L * 60L * 1000L,
        postPass429WindowMs: Long = 10L * 60L * 1000L,
        recent429CountWindowMs: Long = 10L * 60L * 1000L,
        dismissTtlMs: Long = 24L * 3600L * 1000L
    ) : this(
        safeJniLong(
            "ug_loop_detector_create",
            buildJsonObject {
                put("passWindowMs", passWindowMs)
                put("postPass429WindowMs", postPass429WindowMs)
                put("recent429CountWindowMs", recent429CountWindowMs)
                put("dismissTtlMs", dismissTtlMs)
            }
        )
    )

    companion object {
        const val SHORT_POST_PASS_ROTATE_WINDOW_MS: Long = 5L * 60_000L
        const val STICKY_ROTATE_COOLDOWN_MS: Long = 60_000L
        internal fun sharedSingleton(): ChallengeLoopDetector = ChallengeLoopDetector(0L)
    }

    fun noteVerifyPassed(nowMs: Long = System.currentTimeMillis()) {
        safeJniVoid(
            "ug_loop_note_verify_passed",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("nowMs", nowMs)
            }
        )
    }

    fun noteChallenge429(nowMs: Long = System.currentTimeMillis(), background: Boolean = false): Boolean =
        safeJniBool(
            "ug_loop_note_challenge_429",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("nowMs", nowMs)
                put("background", background)
            }
        )

    fun isLoopDetected(nowMs: Long = System.currentTimeMillis()): Boolean =
        safeJniBool(
            "ug_loop_is_detected",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("nowMs", nowMs)
            }
        )

    fun shouldShowHint(networkSignature: String, nowMs: Long = System.currentTimeMillis()): Boolean =
        safeJniBool(
            "ug_loop_should_show_hint",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("networkSignature", networkSignature)
                put("nowMs", nowMs)
            }
        )

    fun dismissHint(networkSignature: String, nowMs: Long = System.currentTimeMillis()) {
        safeJniVoid(
            "ug_loop_dismiss_hint",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("networkSignature", networkSignature)
                put("nowMs", nowMs)
            }
        )
    }

    private fun loopStatus(nowMs: Long): JsonObject = safeJniObject(
        "ug_loop_status",
        buildJsonObject {
            put("scope", ANDROID_SCOPE)
            put("handle", handleId)
            put("nowMs", nowMs)
        }
    )

    fun recentChallenge429Count(nowMs: Long = System.currentTimeMillis()): Int =
        loopStatus(nowMs)["recentChallenge429Count"]?.jsonPrimitive?.intOrNull ?: 0

    fun lastPassAgeSecs(nowMs: Long = System.currentTimeMillis()): Long? =
        loopStatus(nowMs)["lastPassAgeSecs"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.longOrNull

    fun shouldRotateEchStickyIpOnChallenge429(
        echActive: Boolean,
        verifying: Boolean,
        nowMs: Long = System.currentTimeMillis()
    ): Boolean = safeJniBool(
        "ug_loop_should_rotate_sticky_ip",
        buildJsonObject {
            put("scope", ANDROID_SCOPE)
            put("handle", handleId)
            put("echActive", echActive)
            put("verifying", verifying)
            put("nowMs", nowMs)
        }
    )

    fun tryAcquireBackgroundStickyRotate(
        echActive: Boolean,
        verifying: Boolean,
        nowMs: Long = System.currentTimeMillis()
    ): Boolean = safeJniBool(
        "ug_loop_try_acquire_bg_sticky_rotate",
        buildJsonObject {
            put("scope", ANDROID_SCOPE)
            put("handle", handleId)
            put("echActive", echActive)
            put("verifying", verifying)
            put("nowMs", nowMs)
        }
    )

    fun reset(clearDismiss: Boolean = false) {
        safeJniVoid(
            "ug_loop_reset",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("clearDismiss", clearDismiss)
            }
        )
    }

    override fun close() {
        if (handleId > 0L && closed.compareAndSet(false, true)) {
            safeJniVoid("ug_loop_detector_destroy", buildJsonObject { put("handle", handleId) })
        }
    }
}

data class NetworkHealthSnapshot(
    val profileName: String,
    val webViewGeneration: Int,
    val networkSignature: String,
    val hasHealthyCfClearance: Boolean,
    val cfClearanceAgeSecs: Long?,
    val cfTotalRotations: Int,
    val verifyActive: Boolean,
    val verifyRound: Long,
    val verifyConsecutiveFailures: Int,
    val verifyCooldownRemainMs: Long,
    val verifyIneffectiveBreaker: Boolean,
    val apiRatePerSec: Double,
    val api429Total: Int,
    val mediaRatePerSec: Double,
    val media429Total: Int,
    val csrfInCooldown: Boolean,
    val recentChallenge429Count: Int = 0,
    val lastPassAgeSecs: Long? = null
) {
    fun toDiagnosticLine(): String {
        val lastPassStr = lastPassAgeSecs?.let { "${it}s" } ?: "none"
        return "profile=$profileName gen=$webViewGeneration net=$networkSignature cfHealthy=$hasHealthyCfClearance cfAge=${cfClearanceAgeSecs ?: -1}s cfRot=$cfTotalRotations verifyActive=$verifyActive round=$verifyRound fail=$verifyConsecutiveFailures cool=${verifyCooldownRemainMs}ms breaker=$verifyIneffectiveBreaker apiRate=${"%.2f".format(apiRatePerSec)} api429=$api429Total chl429=$recentChallenge429Count lastPassAge=$lastPassStr mediaRate=${"%.2f".format(mediaRatePerSec)} csrfCool=$csrfInCooldown"
    }
}

class TimeoutBlackholeDetector private constructor(private val handleId: Long) : AutoCloseable {
    private val closed = java.util.concurrent.atomic.AtomicBoolean(false)
    constructor(
        waveWindowMs: Long = 4_000L,
        requiredWaves: Int = 2,
        rotateCooldownMs: Long = 300_000L,
        maxGapMs: Long = 60_000L
    ) : this(
        safeJniLong(
            "ug_blackhole_create",
            buildJsonObject {
                put("waveWindowMs", waveWindowMs)
                put("requiredWaves", requiredWaves)
                put("rotateCooldownMs", rotateCooldownMs)
                put("maxGapMs", maxGapMs)
            }
        )
    )

    companion object {
        internal fun sharedSingleton(): TimeoutBlackholeDetector = TimeoutBlackholeDetector(0L)
    }

    fun waveCount(): Int = safeJniInt(
        "ug_blackhole_wave_count",
        buildJsonObject {
            put("scope", ANDROID_SCOPE)
            put("handle", handleId)
        }
    )

    fun noteHealthyResponse() {
        safeJniVoid(
            "ug_blackhole_note_healthy",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
            }
        )
    }

    fun markProfileRotated(nowMs: Long = System.currentTimeMillis()) {
        safeJniVoid(
            "ug_blackhole_mark_rotated",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("nowMs", nowMs)
            }
        )
    }

    fun shouldRotateProfile(nowMs: Long = System.currentTimeMillis()): Boolean =
        safeJniBool(
            "ug_blackhole_should_rotate",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("nowMs", nowMs)
            }
        )

    fun recordConnectTimeout(phase: String?, nowMs: Long = System.currentTimeMillis()): Boolean =
        safeJniBool(
            "ug_blackhole_record_timeout",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("phase", phase?.let(::JsonPrimitive) ?: JsonNull)
                put("nowMs", nowMs)
            }
        )

    fun resetForTesting() {
        safeJniVoid(
            "ug_blackhole_reset",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
            }
        )
    }

    override fun close() {
        if (handleId > 0L && closed.compareAndSet(false, true)) {
            safeJniVoid("ug_blackhole_destroy", buildJsonObject { put("handle", handleId) })
        }
    }
}

/** Only a failed fetch before headers is evidence. Shared CSRF waiters, body timeouts
 * and synthetic pauses must never turn into independent failures. */
internal fun bridgeConnectionFailurePhase(diag: String): String? {
    val phase = diag.substringAfter("] phase=", "").substringBefore(' ')
    return when (diag.substringBefore("]")) {
        "[BRIDGE_DIAG:js_timeout", "[BRIDGE_DIAG:js_fetch_err" -> phase.takeIf { it == "http_fetch" }
        "[BRIDGE_DIAG:csrf_timeout", "[BRIDGE_DIAG:csrf_net_err" -> phase.takeIf { it == "csrf_fetch" }
        else -> null
    }
}

/**
 * Thin instance-isolated JNI facade over `crates/lindo-core`'s canonical
 * `domains::screentrack::ReadingTimingBackoffDomain` (`ug_timing_backoff_*`).
 * Each instance owns an isolated Rust handle so constructing test instances never clobbers
 * global state and passing verification never prematurely clears an active timings backoff (P1-3).
 */
internal class ReadingTimingBackoff : AutoCloseable {
    private val handleId: Long = safeJniLong(
        "ug_timing_backoff_create",
        buildJsonObject {},
        default = 0L
    )
    private val closed = java.util.concurrent.atomic.AtomicBoolean(false)

    fun record(account: Long, now: Long): Long = safeJniLong(
        "ug_timing_backoff_record",
        buildJsonObject {
            put("handle", handleId)
            put("account", account)
            put("nowMs", now)
        },
        default = 120_000L
    )

    fun reset() {
        safeJniVoid(
            "ug_timing_backoff_reset",
            buildJsonObject { put("handle", handleId) }
        )
    }

    fun remaining(account: Long, now: Long): Long = safeJniLong(
        "ug_timing_backoff_remaining",
        buildJsonObject {
            put("handle", handleId)
            put("account", account)
            put("nowMs", now)
        },
        default = 0L
    )

    override fun close() {
        if (handleId > 0L && closed.compareAndSet(false, true)) {
            safeJniVoid("ug_timing_backoff_destroy", buildJsonObject { put("handle", handleId) })
        }
    }
}

object ManualForceRefreshPolicy {
    val CF_PURGEABLE_COOKIE_NAMES: Set<String> = setOf("cf_clearance")

    fun stripRejectedStaleClearance(
        rawCookies: String,
        purgedStaleClearances: Set<String>
    ): String = safeJniString(
        "ug_strip_rejected_stale_clearance",
        buildJsonObject {
            put("rawCookies", rawCookies)
            put("purgedStaleClearances", buildJsonArray { purgedStaleClearances.forEach { add(JsonPrimitive(it)) } })
        },
        default = rawCookies
    )

    fun buildExpiredSetCookieSpec(cookieName: String, rawAttrs: String): String =
        safeJniString(
            "ug_build_expired_set_cookie_spec",
            buildJsonObject {
                put("cookieName", cookieName)
                put("rawAttrs", rawAttrs)
            },
            default = "$cookieName=; Path=/; Max-Age=0"
        )
}

