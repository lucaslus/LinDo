// @contract
// Owned state:    none (thin KMP adapter over Rust core VerifyCoordinator handle)
// Inputs/Events:  VerifyPresentation, VerifyOutcome, VerifyHealthSnapshot, VerifyCoordinator
// Forbidden:      duplicating verify state-machine rules in Kotlin
// Log tag:        [policy.verify_coordinator]
// Targeted test:  scripts/fast-verify.sh --compose-only --ui-tests CoreDomainBddContractTest

package do_.linux.lindo.core.policy

import do_.linux.lindo.core.network.*
import do_.linux.lindo.core.NativeLindoCoreBridge
import kotlinx.coroutines.CompletableDeferred
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import java.util.concurrent.atomic.AtomicInteger


enum class VerifyPresentation(val level: Int) {
    SILENT(0),
    PILL(1),
    BLOCKING(2),
    MANUAL(3);

    companion object {
        fun fromLevel(level: Int): VerifyPresentation = entries.firstOrNull { it.level == level } ?: MANUAL
    }
}

data class VerifyOutcome(
    val passed: Boolean,
    val round: Long,
    val ineffectiveBlocked: Boolean = false,
    val cooldownRemainMs: Long = 0L
)

data class VerifyHealthSnapshot(
    val active: Boolean = false,
    val round: Long = 0L,
    val consecutiveFailures: Int = 0,
    val cooldownRemainMs: Long = 0L,
    val cooldownIsIneffective: Boolean = false,
    val silentBackoffRemainMs: Long = 0L,
    val lastPassedAgeSecs: Long? = null
)

sealed interface VerifyJoin {
    class Leader(
        val round: Long,
        private val presentationAtom: AtomicInteger,
        val onEscalated: MutableList<(VerifyPresentation) -> Unit> = mutableListOf()
    ) : VerifyJoin {
        fun currentPresentation(): VerifyPresentation = VerifyPresentation.fromLevel(presentationAtom.get())
    }

    class Follower(
        val round: Long,
        val deferred: CompletableDeferred<VerifyOutcome>
    ) : VerifyJoin

    data class RecentPass(val round: Long) : VerifyJoin

    data class BlockedByCooldown(
        val remainMs: Long,
        val ineffective: Boolean
    ) : VerifyJoin
}

/**
 * 权威单飞过盾协调器：状态机由 `crates/lindo-core` 托管，Kotlin 仅持有协程 `CompletableDeferred` 与升舱监听。
 */
class VerifyCoordinator private constructor(private val handleId: Long) : AutoCloseable {
    constructor() : this(safeJniLong("ug_verify_create"))

    companion object {
        const val MAX_FAILURES_BEFORE_COOLDOWN = 3
        const val FAILURE_COOLDOWN_MS = 30_000L
        const val INEFFECTIVE_COOLDOWN_MS = 60_000L
        const val SILENT_BACKOFF_MS = 45_000L
        const val RECENT_PASS_COALESCE_MS = 8_000L
        const val REPLY_PROMPT_QUIET_MS = 5L * 60_000L
        const val PILL_DELAY_MS = 2_000L

        internal fun sharedSingleton(): VerifyCoordinator = VerifyCoordinator(0L)
    }

    private class ActiveFlight(
        val round: Long,
        val presentation: AtomicInteger,
        val deferred: CompletableDeferred<VerifyOutcome>,
        val listeners: MutableList<(VerifyPresentation) -> Unit> = mutableListOf()
    )

    private var active: ActiveFlight? = null
    private val closed = java.util.concurrent.atomic.AtomicBoolean(false)

    private fun baseArgs(nowMs: Long = System.currentTimeMillis()): JsonObject = buildJsonObject {
        put("scope", ANDROID_SCOPE)
        put("handle", handleId)
        put("nowMs", nowMs)
    }

    @Synchronized
    fun isActive(): Boolean = active != null

    @Synchronized
    fun currentRound(): Long = rawSnapshot()["round"]?.jsonPrimitive?.longOrNull ?: 0L

    @Synchronized
    fun lastPassedRound(): Long =
        rawSnapshot()["lastPassedRound"]?.jsonPrimitive?.longOrNull ?: 0L

    @Synchronized
    fun recentPassRoundForReply(nowMs: Long = System.currentTimeMillis()): Long? =
        safeJniNullableLong(
            "ug_verify_recent_pass_round_for_reply",
            baseArgs(nowMs)
        )

    @Synchronized
    fun hasUnresolvedIneffectiveClearance(nowMs: Long = System.currentTimeMillis()): Boolean =
        safeJniBool(
            "ug_verify_has_unresolved_ineffective",
            baseArgs(nowMs)
        )

    @Synchronized
    fun isInCooldown(nowMs: Long = System.currentTimeMillis()): Boolean =
        safeJniBool(
            "ug_verify_is_in_cooldown",
            baseArgs(nowMs)
        )

    @Synchronized
    fun clearCooldownForManualVerify() {
        safeJniVoid(
            "ug_verify_clear_cooldown_manual",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
            }
        )
    }

    @Synchronized
    fun recordManualVerifyCompleted(nowMs: Long = System.currentTimeMillis()): Long =
        safeJniLong("ug_verify_record_manual_completed", baseArgs(nowMs))

    suspend fun awaitActiveFlightIfAny(upgradeTo: VerifyPresentation? = null): VerifyOutcome? {
        val deferred = synchronized(this) {
            val currentFlight = active ?: return null
            if (upgradeTo != null) {
                val res = safeJniObject(
                    "ug_verify_upgrade_active",
                    buildJsonObject {
                        put("scope", ANDROID_SCOPE)
                        put("handle", handleId)
                        put("upgradeTo", upgradeTo.level)
                    }
                )
                if (res["upgraded"]?.jsonPrimitive?.booleanOrNull == true) {
                    val lvl = res["presentation"]?.jsonPrimitive?.intOrNull ?: upgradeTo.level
                    currentFlight.presentation.set(lvl)
                    val upgraded = VerifyPresentation.fromLevel(lvl)
                    currentFlight.listeners.forEach { runCatching { it(upgraded) } }
                }
            }
            currentFlight.deferred
        }
        return runCatching { deferred.await() }.getOrNull()
    }

    @Synchronized
    fun joinOrStart(
        requested: VerifyPresentation,
        nowMs: Long = System.currentTimeMillis(),
        isPostPassReplay: Boolean = false
    ): VerifyJoin {
        val res = safeJniObject(
            "ug_verify_join_or_start",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("requestedLevel", requested.level)
                put("nowMs", nowMs)
                put("isPostPassReplay", isPostPassReplay)
            }
        )
        return when (res["kind"]?.jsonPrimitive?.contentOrNull) {
            "follower" -> {
                val currentFlight = active
                val r = res["round"]?.jsonPrimitive?.longOrNull ?: (currentFlight?.round ?: 0L)
                if (currentFlight != null && res["upgraded"]?.jsonPrimitive?.booleanOrNull == true) {
                    val lvl = res["presentation"]?.jsonPrimitive?.intOrNull ?: requested.level
                    currentFlight.presentation.set(lvl)
                    val upgraded = VerifyPresentation.fromLevel(lvl)
                    currentFlight.listeners.forEach { runCatching { it(upgraded) } }
                }
                VerifyJoin.Follower(r, currentFlight?.deferred ?: CompletableDeferred(VerifyOutcome(false, r)))
            }
            "blocked" -> VerifyJoin.BlockedByCooldown(
                remainMs = res["remainMs"]?.jsonPrimitive?.longOrNull ?: 0L,
                ineffective = res["ineffective"]?.jsonPrimitive?.booleanOrNull ?: false
            )
            "recent_pass" -> VerifyJoin.RecentPass(
                round = res["round"]?.jsonPrimitive?.longOrNull ?: 0L
            )
            "leader" -> {
                val r = res["round"]?.jsonPrimitive?.longOrNull ?: 1L
                val existing = active
                if (existing != null) {
                    if (existing.round == r) {
                        return VerifyJoin.Follower(existing.round, existing.deferred)
                    }
                    // Never strand waiters of a superseded flight if Rust rolled over rounds.
                    existing.deferred.complete(VerifyOutcome(false, existing.round))
                }
                val pres = AtomicInteger(requested.level)
                val deferred = CompletableDeferred<VerifyOutcome>()
                val flight = ActiveFlight(r, pres, deferred)
                active = flight
                VerifyJoin.Leader(r, pres, flight.listeners)
            }
            else -> {
                // Unknown/missing FFI response must NEVER overwrite an active in-flight leader
                // (which would strand existing followers) or spawn duplicate verification modals.
                val currentFlight = active
                if (currentFlight != null) {
                    VerifyJoin.Follower(currentFlight.round, currentFlight.deferred)
                } else {
                    VerifyJoin.BlockedByCooldown(remainMs = 0L, ineffective = false)
                }
            }
        }
    }

    @Synchronized
    fun finishFlight(
        round: Long,
        passed: Boolean,
        finalPresentation: VerifyPresentation,
        nowMs: Long = System.currentTimeMillis(),
        abandoned: Boolean = false
    ): VerifyOutcome {
        val flight = active?.takeIf { it.round == round } ?: return VerifyOutcome(false, round)
        var outcome = VerifyOutcome(passed = passed, round = round)
        try {
            val res = NativeLindoCoreBridge.callSyncObject(
                "ug_verify_finish_flight",
                buildJsonObject {
                    put("scope", ANDROID_SCOPE)
                    put("handle", handleId)
                    put("round", round)
                    put("passed", passed)
                    put("finalLevel", finalPresentation.level)
                    put("nowMs", nowMs)
                    put("abandoned", abandoned)
                }
            )
            outcome = VerifyOutcome(
                passed = res["passed"]?.jsonPrimitive?.booleanOrNull ?: passed,
                round = res["round"]?.jsonPrimitive?.longOrNull ?: round,
                ineffectiveBlocked = res["ineffectiveBlocked"]?.jsonPrimitive?.booleanOrNull ?: false,
                cooldownRemainMs = res["cooldownRemainMs"]?.jsonPrimitive?.longOrNull ?: 0L
            )
            return outcome
        } catch (_: Throwable) {
            // Clear only Rust's active_round without wiping cooldowns/round counter or overriding MainActivity's result.
            runCatching {
                NativeLindoCoreBridge.callSync(
                    "ug_verify_abort_active",
                    buildJsonObject {
                        put("scope", ANDROID_SCOPE)
                        put("handle", handleId)
                        put("round", round)
                    }
                )
            }
            return outcome
        } finally {
            if (active === flight) {
                active = null
            }
            flight.deferred.complete(outcome)
        }
    }

    @Synchronized
    fun recordRoundFailure(round: Long?, nowMs: Long = System.currentTimeMillis()): Long =
        safeJniLong(
            "ug_verify_record_round_failure",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("round", round?.let(::JsonPrimitive) ?: JsonNull)
                put("nowMs", nowMs)
            }
        )

    @Synchronized
    fun recordIneffectiveClearance(round: Long, nowMs: Long = System.currentTimeMillis()): Long =
        safeJniLong(
            "ug_verify_record_ineffective",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("round", round)
                put("nowMs", nowMs)
            }
        )

    @Synchronized
    fun resetOnHealthyResponse() {
        safeJniVoid(
            "ug_verify_reset_healthy",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
            }
        )
    }

    @Synchronized
    fun resetOnSessionChange(otpStartPassedRound: Long? = null) {
        safeJniVoid(
            "ug_verify_reset_session",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("otpStartPassedRound", otpStartPassedRound?.let(::JsonPrimitive) ?: JsonNull)
            }
        )
    }

    @Synchronized
    fun resetForTesting() {
        active?.deferred?.cancel()
        active = null
        safeJniVoid(
            "ug_verify_reset_testing",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
            }
        )
    }

    private fun rawSnapshot(nowMs: Long = System.currentTimeMillis()): JsonObject =
        safeJniObject("ug_verify_snapshot", baseArgs(nowMs))

    @Synchronized
    fun snapshot(nowMs: Long = System.currentTimeMillis()): VerifyHealthSnapshot =
        rawSnapshot(nowMs).let { s ->
            VerifyHealthSnapshot(
                active = active != null || (s["active"]?.jsonPrimitive?.booleanOrNull == true),
                round = s["round"]?.jsonPrimitive?.longOrNull ?: 0L,
                consecutiveFailures = s["consecutiveFailures"]?.jsonPrimitive?.intOrNull ?: 0,
                cooldownRemainMs = s["cooldownRemainMs"]?.jsonPrimitive?.longOrNull ?: 0L,
                cooldownIsIneffective = s["cooldownIsIneffective"]?.jsonPrimitive?.booleanOrNull ?: false,
                silentBackoffRemainMs = s["silentBackoffRemainMs"]?.jsonPrimitive?.longOrNull ?: 0L,
                lastPassedAgeSecs = s["lastPassedAgeSecs"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.longOrNull
            )
        }

    @Synchronized
    override fun close() {
        if (handleId > 0L && closed.compareAndSet(false, true)) {
            safeJniVoid("ug_verify_destroy", buildJsonObject { put("handle", handleId) })
        }
    }
}

sealed interface ForegroundChallenge429Action {
    data object Ignore : ForegroundChallenge429Action
    data class Backoff(val remainingMs: Long) : ForegroundChallenge429Action
}

