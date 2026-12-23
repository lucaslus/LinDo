package do_.linux.lindo.core.network

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import do_.linux.lindo.core.NativeLindoCoreBridge
import do_.linux.lindo.core.runUiSafeStateWrite
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong
import kotlin.coroutines.AbstractCoroutineContextElement
import kotlin.coroutines.CoroutineContext
import kotlin.math.max

private const val ANDROID_SCOPE = "android"

private fun safeJniVoid(cmd: String, args: JsonObject = JsonObject(emptyMap())) {
    if (!NativeLindoCoreBridge.loaded) return
    runCatching { NativeLindoCoreBridge.callSync(cmd, args) }
}

private fun safeJniObject(cmd: String, args: JsonObject = JsonObject(emptyMap())): JsonObject {
    if (!NativeLindoCoreBridge.loaded) return JsonObject(emptyMap())
    return runCatching { NativeLindoCoreBridge.callSyncObject(cmd, args) }.getOrDefault(JsonObject(emptyMap()))
}

private fun safeJniBool(cmd: String, args: JsonObject = JsonObject(emptyMap()), default: Boolean = false): Boolean {
    if (!NativeLindoCoreBridge.loaded) return default
    return runCatching { NativeLindoCoreBridge.callSyncBool(cmd, args, default) }.getOrDefault(default)
}

private fun safeJniInt(cmd: String, args: JsonObject = JsonObject(emptyMap()), default: Int = 0): Int {
    if (!NativeLindoCoreBridge.loaded) return default
    return runCatching { NativeLindoCoreBridge.callSyncInt(cmd, args, default) }.getOrDefault(default)
}

private fun safeJniLong(cmd: String, args: JsonObject = JsonObject(emptyMap()), default: Long = 0L): Long {
    if (!NativeLindoCoreBridge.loaded) return default
    return runCatching { NativeLindoCoreBridge.callSyncLong(cmd, args, default) }.getOrDefault(default)
}

private fun safeJniNullableLong(cmd: String, args: JsonObject = JsonObject(emptyMap())): Long? {
    if (!NativeLindoCoreBridge.loaded) return null
    return runCatching { NativeLindoCoreBridge.callSyncNullableLong(cmd, args) }.getOrNull()
}

private fun safeJniString(cmd: String, args: JsonObject = JsonObject(emptyMap()), default: String = ""): String {
    if (!NativeLindoCoreBridge.loaded) return default
    return runCatching { NativeLindoCoreBridge.callSyncNullableString(cmd, args) ?: default }.getOrDefault(default)
}

enum class VerifyPresentation(val level: Int) {
    SILENT(0),
    PILL(1),
    BLOCKING(2),
    MANUAL(3);

    fun allowsPillUi(): Boolean = level >= PILL.level
    fun allowsPanelUi(): Boolean = level >= BLOCKING.level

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
class VerifyCoordinator private constructor(private val handleId: Long) {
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
            else -> {
                val existing = active
                if (!NativeLindoCoreBridge.loaded && existing != null) {
                    if (requested.level > existing.presentation.get()) {
                        existing.presentation.set(requested.level)
                        existing.listeners.forEach { runCatching { it(requested) } }
                    }
                    VerifyJoin.Follower(existing.round, existing.deferred)
                } else {
                    val r = res["round"]?.jsonPrimitive?.longOrNull ?: 1L
                    val pres = AtomicInteger(requested.level)
                    val deferred = CompletableDeferred<VerifyOutcome>()
                    val flight = ActiveFlight(r, pres, deferred)
                    active = flight
                    VerifyJoin.Leader(r, pres, flight.listeners)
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
}

sealed interface ForegroundChallenge429Action {
    data object Ignore : ForegroundChallenge429Action
    data class Backoff(val remainingMs: Long) : ForegroundChallenge429Action
}

internal fun challengeReadKey(generation: Long, method: String, url: String): String =
    safeJniString(
        "ug_challenge_read_key",
        buildJsonObject {
            put("generation", generation)
            put("method", method)
            put("url", url)
        },
        default = "$generation:${method.uppercase()}:${url.substringBefore('?')}"
    )

class Cf429AdaptiveClassifier private constructor(private val handleId: Long) {
    constructor() : this(safeJniLong("ug_cf429_create"))

    companion object {
        internal fun sharedSingleton(): Cf429AdaptiveClassifier = Cf429AdaptiveClassifier(0L)
    }

    private fun status(target: String? = null, nowMs: Long = System.currentTimeMillis()): JsonObject =
        safeJniObject(
            "ug_cf429_status",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("target", target?.let(::JsonPrimitive) ?: JsonNull)
                put("nowMs", nowMs)
            }
        )

    fun markManualRetry(nowMs: Long = System.currentTimeMillis()) {
        safeJniVoid(
            "ug_cf429_mark_manual_retry",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("nowMs", nowMs)
            }
        )
    }

    fun consumeRetry(target: String?, nowMs: Long = System.currentTimeMillis()): Boolean =
        safeJniBool(
            "ug_cf429_consume_retry",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("target", target?.let(::JsonPrimitive) ?: JsonNull)
                put("nowMs", nowMs)
            }
        )

    fun challengeBackoff(nowMs: Long, target: String? = "default", manual: Boolean = true): Long =
        safeJniLong(
            "ug_cf429_challenge_backoff",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("nowMs", nowMs)
                put("target", target?.let(::JsonPrimitive) ?: JsonNull)
                put("manual", manual)
            },
            default = 30_000L
        )

    fun currentConsecutiveHits(): Int = status()["consecutiveHits"]?.jsonPrimitive?.intOrNull ?: 0

    fun totalHitsSinceReset(): Int = status()["sessionHits"]?.jsonPrimitive?.intOrNull ?: 0

    fun backoffRemainingMs(nowMs: Long = System.currentTimeMillis()): Long =
        status(nowMs = nowMs)["backoffRemainingMs"]?.jsonPrimitive?.longOrNull ?: 0L

    fun isBackingOff(nowMs: Long = System.currentTimeMillis()): Boolean =
        status(nowMs = nowMs)["isBackingOff"]?.jsonPrimitive?.booleanOrNull ?: false

    fun isBackingOffOrHasPendingRead(nowMs: Long = System.currentTimeMillis()): Boolean {
        val snap = status(nowMs = nowMs)
        return (snap["isBackingOff"]?.jsonPrimitive?.booleanOrNull == true) ||
            (snap["hasPendingRead"]?.jsonPrimitive?.booleanOrNull == true)
    }

    fun confirm(target: String?, nowMs: Long = System.currentTimeMillis(), manualRetry: Boolean = false): Boolean =
        safeJniBool(
            "ug_cf429_confirm",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("target", target?.let(::JsonPrimitive) ?: JsonNull)
                put("nowMs", nowMs)
                put("manualRetry", manualRetry)
            }
        )

    fun hasPendingRead(): Boolean = status()["hasPendingRead"]?.jsonPrimitive?.booleanOrNull ?: false

    fun isPausedRead(target: String, nowMs: Long): Boolean =
        status(target = target, nowMs = nowMs)["isPausedRead"]?.jsonPrimitive?.booleanOrNull ?: false

    fun reset() {
        safeJniVoid(
            "ug_cf429_reset",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
            }
        )
    }
}

class AdaptiveTokenBucket private constructor(
    private val handleId: Long,
    private val bucketName: String,
    private val fallbackInitialRate: Double = 2.0,
    private val fallbackMinRate: Double = 0.5,
    private val fallbackMaxRate: Double = 2.0,
    private val fallbackMaxBurst: Double = 4.0
) {
    private val fallbackLock = Any()
    private var fallbackRate: Double = fallbackInitialRate
    private var fallbackTokens: Double = fallbackMaxBurst
    private var fallbackLastRefillMs: Long = 0L
    private var fallbackTotal429s: Int = 0

    constructor(
        initialRate: Double = 3.4,
        minRate: Double = 1.0,
        maxRate: Double = 4.2,
        maxBurst: Double = 4.5
    ) : this(
        safeJniLong(
            "ug_bucket_create",
            buildJsonObject {
                put("initialRate", initialRate)
                put("minRate", minRate)
                put("maxRate", maxRate)
                put("maxBurst", maxBurst)
                put("nowMs", System.currentTimeMillis())
            }
        ),
        "api",
        initialRate,
        minRate,
        maxRate,
        maxBurst
    )

    companion object {
        internal fun sharedSingleton(bucketName: String): AdaptiveTokenBucket =
            if (bucketName == "media") {
                AdaptiveTokenBucket(
                    handleId = 0L,
                    bucketName = bucketName,
                    fallbackInitialRate = 2.0,
                    fallbackMinRate = 0.8,
                    fallbackMaxRate = 2.5,
                    fallbackMaxBurst = 3.0
                )
            } else {
                AdaptiveTokenBucket(
                    handleId = 0L,
                    bucketName = bucketName,
                    fallbackInitialRate = 2.0,
                    fallbackMinRate = 0.5,
                    fallbackMaxRate = 2.0,
                    fallbackMaxBurst = 6.0
                )
            }
    }

    private fun statusOrNull(): JsonObject? {
        if (!NativeLindoCoreBridge.loaded) return null
        return runCatching {
            NativeLindoCoreBridge.callSyncObjectOrNull(
                "ug_bucket_status",
                buildJsonObject {
                    put("scope", ANDROID_SCOPE)
                    put("handle", handleId)
                    put("bucket", bucketName)
                }
            )
        }.getOrNull()
    }

    private fun fallbackReserveDelayMs(nowMs: Long, cost: Double): Long =
        synchronized(fallbackLock) {
            if (fallbackLastRefillMs == 0L) fallbackLastRefillMs = nowMs
            val effectiveBurst = if (fallbackTotal429s == 0 || fallbackRate >= fallbackInitialRate) {
                fallbackMaxBurst
            } else {
                (fallbackMaxBurst * (fallbackRate / fallbackInitialRate.coerceAtLeast(0.1)))
                    .coerceIn(2.0, fallbackMaxBurst)
            }
            val elapsedSec = ((nowMs - fallbackLastRefillMs).coerceAtLeast(0L)) / 1000.0
            fallbackTokens = (fallbackTokens + elapsedSec * fallbackRate).coerceAtMost(effectiveBurst)
            fallbackLastRefillMs = nowMs
            val c = cost.coerceAtLeast(0.01)
            if (fallbackTokens >= c) {
                fallbackTokens -= c
                0L
            } else {
                val deficit = c - fallbackTokens
                fallbackTokens -= c
                ((deficit / fallbackRate.coerceAtLeast(0.2)) * 1000.0)
                    .toLong()
                    .coerceIn(0L, 4_000L)
            }
        }

    fun currentRate(): Double =
        statusOrNull()?.get("rate")?.jsonPrimitive?.doubleOrNull
            ?: synchronized(fallbackLock) { fallbackRate }

    fun total429s(): Int =
        statusOrNull()?.get("total429s")?.jsonPrimitive?.intOrNull
            ?: synchronized(fallbackLock) { fallbackTotal429s }

    fun currentMaxBurst(): Double =
        statusOrNull()?.get("maxBurst")?.jsonPrimitive?.doubleOrNull
            ?: fallbackMaxBurst

    fun reserveDelayMs(nowMs: Long = System.currentTimeMillis(), cost: Double = 1.0): Long {
        if (!NativeLindoCoreBridge.loaded) {
            return fallbackReserveDelayMs(nowMs, cost)
        }
        return runCatching {
            NativeLindoCoreBridge.callSyncNullableLong(
                "ug_bucket_reserve_delay_ms",
                buildJsonObject {
                    put("scope", ANDROID_SCOPE)
                    put("handle", handleId)
                    put("bucket", bucketName)
                    put("nowMs", nowMs)
                    put("cost", cost)
                }
            )
        }.getOrNull() ?: fallbackReserveDelayMs(nowMs, cost)
    }

    fun onTrue429(nowMs: Long = System.currentTimeMillis()) {
        if (!NativeLindoCoreBridge.loaded) {
            synchronized(fallbackLock) {
                fallbackTotal429s += 1
                fallbackRate = (fallbackRate * 0.55).coerceAtLeast(fallbackMinRate)
                fallbackTokens = fallbackTokens.coerceAtMost(0.0)
                fallbackLastRefillMs = nowMs
            }
            return
        }
        safeJniVoid(
            "ug_bucket_on_true_429",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("bucket", bucketName)
                put("nowMs", nowMs)
            }
        )
    }

    fun onSuccess2xx() {
        if (!NativeLindoCoreBridge.loaded) {
            synchronized(fallbackLock) {
                fallbackRate = (fallbackRate + 0.12).coerceAtMost(fallbackMaxRate)
            }
            return
        }
        safeJniVoid(
            "ug_bucket_on_success_2xx",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("bucket", bucketName)
            }
        )
    }

    fun reset() {
        if (!NativeLindoCoreBridge.loaded) {
            synchronized(fallbackLock) {
                fallbackRate = fallbackInitialRate
                fallbackTokens = fallbackMaxBurst
                fallbackLastRefillMs = 0L
                fallbackTotal429s = 0
            }
            return
        }
        safeJniVoid(
            "ug_bucket_reset",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("bucket", bucketName)
                put("nowMs", System.currentTimeMillis())
            }
        )
    }
}

class SlidingWindowPacer private constructor(
    private val handleId: Long,
    private val fallbackMaxPerWindow: Int = 6,
    private val fallbackWindowMs: Long = 3_000L
) {
    private val fallbackLock = Any()
    private val fallbackDepartures = ArrayDeque<Long>()
    private var fallbackNextQueuedSlotMs: Long? = null

    constructor(
        maxPerWindow: Int = 6,
        windowMs: Long = 3_000L
    ) : this(
        safeJniLong(
            "ug_pacer_create",
            buildJsonObject {
                put("maxPerWindow", maxPerWindow)
                put("windowMs", windowMs)
            }
        ),
        maxPerWindow,
        windowMs
    )

    companion object {
        internal fun sharedSingleton(): SlidingWindowPacer = SlidingWindowPacer(handleId = 0L)
    }

    fun reserveDelayMs(nowMs: Long = System.currentTimeMillis()): Long {
        if (!NativeLindoCoreBridge.loaded) {
            return synchronized(fallbackLock) {
                val cutoff = nowMs - fallbackWindowMs
                while (fallbackDepartures.isNotEmpty() && fallbackDepartures.first() <= cutoff) {
                    fallbackDepartures.removeFirst()
                }
                val available = if (fallbackDepartures.size >= fallbackMaxPerWindow) {
                    fallbackDepartures.removeFirst() + fallbackWindowMs
                } else {
                    nowMs
                }
                val departure = maxOf(nowMs, available, fallbackNextQueuedSlotMs ?: nowMs)
                fallbackNextQueuedSlotMs = if (departure > nowMs) departure + 100L else null
                fallbackDepartures.addLast(departure)
                (departure - nowMs).coerceAtLeast(0L)
            }
        }
        return safeJniLong(
            "ug_pacer_reserve_delay_ms",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("nowMs", nowMs)
            }
        )
    }

    fun reset() {
        if (!NativeLindoCoreBridge.loaded) {
            synchronized(fallbackLock) {
                fallbackDepartures.clear()
                fallbackNextQueuedSlotMs = null
            }
            return
        }
        safeJniVoid(
            "ug_pacer_reset",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
            }
        )
    }
}

class EchDirectMicroPacer private constructor(
    private val handleId: Long,
    private val fallbackFreeBurst: Int = 3,
    private val fallbackWindowMs: Long = 6_000L,
    private val fallbackStepSpacingMs: Long = 280L,
    private val fallbackMaxWaitMs: Long = 1_400L
) {
    private val fallbackLock = Any()
    private val fallbackRecent = ArrayDeque<Long>()

    constructor(
        freeBurst: Int = 3,
        windowMs: Long = 6_000L,
        stepSpacingMs: Long = 280L,
        maxWaitMs: Long = 1_400L
    ) : this(
        safeJniLong(
            "ug_ech_pacer_create",
            buildJsonObject {
                put("freeBurst", freeBurst)
                put("windowMs", windowMs)
                put("stepSpacingMs", stepSpacingMs)
                put("maxWaitMs", maxWaitMs)
            }
        ),
        freeBurst,
        windowMs,
        stepSpacingMs,
        maxWaitMs
    )

    companion object {
        internal fun sharedSingleton(): EchDirectMicroPacer = EchDirectMicroPacer(handleId = 0L)
    }

    fun reserveDelayMs(echActive: Boolean, nowMs: Long = System.currentTimeMillis()): Long {
        if (!NativeLindoCoreBridge.loaded) {
            if (!echActive) return 0L
            return synchronized(fallbackLock) {
                val cutoff = nowMs - fallbackWindowMs
                while (fallbackRecent.isNotEmpty() && fallbackRecent.first() <= cutoff) {
                    fallbackRecent.removeFirst()
                }
                val overflow = (fallbackRecent.size + 1 - fallbackFreeBurst).coerceAtLeast(0)
                fallbackRecent.addLast(nowMs)
                if (overflow == 0) 0L else (overflow * fallbackStepSpacingMs).coerceAtMost(fallbackMaxWaitMs)
            }
        }
        return safeJniLong(
            "ug_ech_pacer_reserve_delay_ms",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("echActive", echActive)
                put("nowMs", nowMs)
            }
        )
    }

    fun reset() {
        if (!NativeLindoCoreBridge.loaded) {
            synchronized(fallbackLock) { fallbackRecent.clear() }
            return
        }
        safeJniVoid(
            "ug_ech_pacer_reset",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
            }
        )
    }
}

/**
 * Dedicated background-lane pacer (`Discourse-Background: true`), delegated to `crates/lindo-core`
 * (`ug_bg_pacer_*`).
 */
class BackgroundRequestPacer private constructor(
    private val handleId: Long,
    private val fallbackMinSpacingMs: Long = 1_500L,
    private val fallbackPostForegroundHoldMs: Long = 2_000L,
    private val fallbackMaxWaitMs: Long = 4_500L
) {
    private val fallbackLock = Any()
    private var fallbackLastFgAtMs: Long = 0L
    private var fallbackNextSlotMs: Long = 0L

    constructor(
        minSpacingMs: Long = 1_500L,
        postForegroundHoldMs: Long = 2_000L,
        maxWaitMs: Long = 4_500L
    ) : this(
        safeJniLong(
            "ug_bg_pacer_create",
            buildJsonObject {
                put("minSpacingMs", minSpacingMs)
                put("postForegroundHoldMs", postForegroundHoldMs)
                put("maxWaitMs", maxWaitMs)
            }
        ),
        minSpacingMs,
        postForegroundHoldMs,
        maxWaitMs
    )

    companion object {
        internal fun sharedSingleton(): BackgroundRequestPacer = BackgroundRequestPacer(handleId = 0L)
    }

    fun noteForegroundNavigation(nowMs: Long = System.currentTimeMillis()) {
        if (!NativeLindoCoreBridge.loaded) {
            synchronized(fallbackLock) {
                if (nowMs > fallbackLastFgAtMs) fallbackLastFgAtMs = nowMs
            }
            return
        }
        safeJniVoid(
            "ug_bg_pacer_note_fg",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("nowMs", nowMs)
            }
        )
    }

    fun reserveDelayMs(
        nowMs: Long = System.currentTimeMillis(),
        isExemptInteractiveBg: Boolean = false
    ): Long {
        if (!NativeLindoCoreBridge.loaded) {
            if (isExemptInteractiveBg) return 0L
            return synchronized(fallbackLock) {
                val fgReady = if (fallbackLastFgAtMs > 0L) fallbackLastFgAtMs + fallbackPostForegroundHoldMs else 0L
                val earliest = maxOf(nowMs, fgReady, fallbackNextSlotMs)
                val waitMs = (earliest - nowMs).coerceAtLeast(0L).coerceAtMost(fallbackMaxWaitMs)
                fallbackNextSlotMs = nowMs + waitMs + fallbackMinSpacingMs
                waitMs
            }
        }
        return safeJniLong(
            "ug_bg_pacer_reserve_delay_ms",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("nowMs", nowMs)
                put("isExemptInteractiveBg", isExemptInteractiveBg)
            }
        )
    }

    fun reset() {
        if (!NativeLindoCoreBridge.loaded) {
            synchronized(fallbackLock) {
                fallbackLastFgAtMs = 0L
                fallbackNextSlotMs = 0L
            }
            return
        }
        safeJniVoid(
            "ug_bg_pacer_reset",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
            }
        )
    }
}

enum class RequestPriority(val weight: Int) {
    LOW(0),
    NORMAL(1),
    HIGH(2)
}

/**
 * 3 级优先级并发门控（含 4s Aging 防饥饿 + 后台配额上限；纯协程挂起保留在 Kotlin 层以零阻塞 JNI）。
 */
class PriorityGate(
    private val maxInflight: Int = 4,
    private val maxLowInflight: Int = 1,
    private val agingBoostAfterMs: Long = 4_000L
) {
    private class Waiter(
        val seq: Long,
        val priority: RequestPriority,
        val enqueuedAtMs: Long,
        val deferred: CompletableDeferred<Permit>
    )

    inner class Permit internal constructor(private val isLow: Boolean) {
        private var released = false
        fun release() {
            synchronized(lock) {
                if (released) return
                released = true
                releasePermitLocked(isLow)
            }
        }
    }

    private val lock = Any()
    private val seqGen = AtomicLong(0L)
    private var inflight = 0
    private var lowInflight = 0
    private val waiters = mutableListOf<Waiter>()

    suspend fun acquire(priority: RequestPriority, nowMs: Long = System.currentTimeMillis()): Permit {
        val waiter: Waiter = synchronized(lock) {
            val isLow = priority == RequestPriority.LOW
            val canEnter = inflight < maxInflight && (!isLow || lowInflight < maxLowInflight) &&
                (waiters.isEmpty() || pickNextEligibleIndexLocked(nowMs) < 0)
            if (canEnter) {
                inflight += 1
                if (isLow) lowInflight += 1
                return Permit(isLow)
            }
            val w = Waiter(seqGen.incrementAndGet(), priority, nowMs, CompletableDeferred())
            waiters.add(w)
            w
        }
        return try {
            waiter.deferred.await()
        } catch (cancelled: Throwable) {
            synchronized(lock) { waiters.remove(waiter) }
            if (waiter.deferred.isCompleted && !waiter.deferred.isCancelled) {
                runCatching {
                    @OptIn(ExperimentalCoroutinesApi::class)
                    waiter.deferred.getCompleted().release()
                }
            }
            throw cancelled
        }
    }

    private fun releasePermitLocked(wasLow: Boolean) {
        inflight = (inflight - 1).coerceAtLeast(0)
        if (wasLow) lowInflight = (lowInflight - 1).coerceAtLeast(0)
        val nowMs = System.currentTimeMillis()
        while (inflight < maxInflight && waiters.isNotEmpty()) {
            val eligibleIdx = pickNextEligibleIndexLocked(nowMs)
            if (eligibleIdx < 0) break
            val next = waiters.removeAt(eligibleIdx)
            if (next.deferred.isCancelled) continue
            val isLow = next.priority == RequestPriority.LOW
            inflight += 1
            if (isLow) lowInflight += 1
            if (!next.deferred.complete(Permit(isLow))) {
                inflight = (inflight - 1).coerceAtLeast(0)
                if (isLow) lowInflight = (lowInflight - 1).coerceAtLeast(0)
            }
        }
    }

    fun resetForTesting() {
        val toCancel: List<Waiter>
        synchronized(lock) {
            toCancel = waiters.toList()
            waiters.clear()
            inflight = 0
            lowInflight = 0
        }
        toCancel.forEach { it.deferred.cancel() }
    }

    private fun pickNextEligibleIndexLocked(nowMs: Long): Int {
        var bestIdx = -1
        var bestScore = Int.MIN_VALUE
        var bestSeq = Long.MAX_VALUE
        for (i in waiters.indices) {
            val w = waiters[i]
            if (w.priority == RequestPriority.LOW && lowInflight >= maxLowInflight) continue
            val aged = if ((nowMs - w.enqueuedAtMs) >= agingBoostAfterMs) 1 else 0
            val score = (w.priority.weight + aged).coerceAtMost(RequestPriority.HIGH.weight)
            if (score > bestScore || (score == bestScore && w.seq < bestSeq)) {
                bestScore = score
                bestSeq = w.seq
                bestIdx = i
            }
        }
        return bestIdx
    }
}

/**
 * Pure per-request retry budget (zero global FFI handles per HTTP request — eliminates P0-2 handle leaks).
 */
class AttemptBudget(
    method: String,
    private val maxTransientRetries: Int = 2,
    private val maxCfReplays: Int = 1
) {
    val isIdempotent: Boolean = when (method.trim().uppercase()) {
        "GET", "HEAD", "OPTIONS" -> true
        else -> false
    }
    private var transientUsed: Int = 0
    private var cfReplaysUsed: Int = 0

    fun canRetryTransient(): Boolean = isIdempotent && transientUsed < maxTransientRetries

    fun consumeTransient(): Boolean {
        if (!canRetryTransient()) return false
        transientUsed += 1
        return true
    }

    fun consumeCfReplay(): Boolean {
        if (cfReplaysUsed >= maxCfReplays) return false
        cfReplaysUsed += 1
        return true
    }
}

/**
 * Pure per-request active deadline (zero global FFI handles per HTTP request — eliminates P0-2 handle leaks).
 */
class CallDeadline(
    private val budgetMs: Long,
    private val startedAtMs: Long = System.currentTimeMillis()
) {
    private var pausedAtMs: Long? = null
    private var pausedTotalMs: Long = 0L

    @Synchronized
    fun pause(nowMs: Long = System.currentTimeMillis()) {
        if (pausedAtMs == null) {
            pausedAtMs = nowMs
        }
    }

    @Synchronized
    fun resume(nowMs: Long = System.currentTimeMillis()) {
        val pausedAt = pausedAtMs ?: return
        if (nowMs > pausedAt) {
            pausedTotalMs += (nowMs - pausedAt)
        }
        pausedAtMs = null
    }

    @Synchronized
    fun elapsedActiveMs(nowMs: Long = System.currentTimeMillis()): Long {
        val activePaused = pausedAtMs?.let { (nowMs - it).coerceAtLeast(0L) } ?: 0L
        return ((nowMs - startedAtMs) - pausedTotalMs - activePaused).coerceAtLeast(0L)
    }

    fun remainingMs(nowMs: Long = System.currentTimeMillis()): Long =
        (budgetMs - elapsedActiveMs(nowMs)).coerceAtLeast(0L)

    fun isExpired(nowMs: Long = System.currentTimeMillis()): Boolean =
        remainingMs(nowMs) <= 0L

    companion object {
        fun forRequest(isRead: Boolean, isBackground: Boolean, nowMs: Long = System.currentTimeMillis()): CallDeadline {
            val budget = when {
                isBackground -> 18_000L
                isRead -> 28_000L
                else -> 38_000L
            }
            return CallDeadline(budgetMs = budget, startedAtMs = nowMs)
        }
    }
}

class ActiveCallDeadlineContext(
    val deadline: CallDeadline,
    val manualRetryKey: String? = null,
    // Kept local to the coroutine, including when the Android bridge has to rebuild the WebView.
    val sessionCheck: String? = null
) : AbstractCoroutineContextElement(ActiveCallDeadlineContext) {
    companion object Key : CoroutineContext.Key<ActiveCallDeadlineContext>
}

class ActiveUploadTypeContext(
    val uploadType: String
) : AbstractCoroutineContextElement(ActiveUploadTypeContext) {
    companion object Key : CoroutineContext.Key<ActiveUploadTypeContext>
}

class BridgeCallDiagSink : AbstractCoroutineContextElement(BridgeCallDiagSink) {
    companion object Key : CoroutineContext.Key<BridgeCallDiagSink>

    @Volatile var targetDispatched: Boolean? = null
    @Volatile var challengeHeader: Boolean = false
    @Volatile var requestTag: String? = null
    @Volatile var responseSource: String? = null
    @Volatile var rateLimitReset: String? = null
    @Volatile var queueWaitMs: Long? = null
    @Volatile var readyWaitMs: Long? = null
    @Volatile var cfRay: String? = null
    @Volatile var server: String? = null
    @Volatile var retryAfter: String? = null
    @Volatile var cfTag: String? = null
    @Volatile var tTag: String? = null
    @Volatile var hasRt: Boolean? = null
    @Volatile var rtTag: String? = null
    @Volatile var loggedOutHeader: Boolean = false
    @Volatile var csrfMode: String? = null
    @Volatile var refPath: String? = null
    @Volatile var isBackground: Boolean? = null

    internal fun challengeEvidence(): String =
        if (challengeHeader) "cfMitigated=challenge" else "challengeSource=client"

    fun formatCompactMeta(): String = buildList {
        cfTag?.takeIf { it.isNotBlank() }?.let { add("cf=$it") }
        tTag?.takeIf { it.isNotBlank() }?.let { add("t=$it") }
        hasRt?.let { add("rt=$it") }
        rtTag?.takeIf { it.isNotBlank() && it != "rt#none" }?.let { add("rtTag=$it") }
        if (loggedOutHeader) add("loggedOutHdr=true")
        csrfMode?.takeIf { it.isNotBlank() }?.let { add("csrf=$it") }
        requestTag?.let { add("request=$it") }
        add("source=${responseSource ?: "unknown"}")
        queueWaitMs?.let { add("bridgeQueueMs=$it") }
        readyWaitMs?.let { add("bridgeReadyMs=$it") }
        refPath?.takeIf { it.isNotBlank() }?.let { add("ref=$it") }
        isBackground?.let { add("bg=$it") }
        targetDispatched?.let { add("targetDispatched=$it") }
    }.joinToString(" ")
}

data class BackgroundChallengeDecision(
    val invalidateClearance: Boolean,
    val requestPrewarm: Boolean,
    val streak: Int,
    val writeStreak: Int,
    val rotateEchStickyIp: Boolean = false
)

class BackgroundChallengeTracker private constructor(private val handleId: Long) {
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
        isTelemetryPoll: Boolean = false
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
            }
        )
        return BackgroundChallengeDecision(
            invalidateClearance = obj["invalidateClearance"]?.jsonPrimitive?.booleanOrNull ?: false,
            requestPrewarm = obj["requestPrewarm"]?.jsonPrimitive?.booleanOrNull ?: false,
            streak = obj["streak"]?.jsonPrimitive?.intOrNull ?: 0,
            writeStreak = obj["writeStreak"]?.jsonPrimitive?.intOrNull ?: 0,
            rotateEchStickyIp = obj["rotateEchStickyIp"]?.jsonPrimitive?.booleanOrNull ?: false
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
}

enum class ChallengeLoopNetworkEnv {
    SIDE_ROUTER_FAKE_IP,
    LOCAL_VPN,
    SYSTEM_PROXY,
    DIRECT
}

class ChallengeLoopDetector private constructor(private val handleId: Long) {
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

class TimeoutBlackholeDetector private constructor(private val handleId: Long) {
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
 * Instance-isolated per-session `POST /topics/timings` backoff (`120s -> 240s -> 300s`, `<4s` dedupe,
 * `600s` idle reset; matches `crates/lindo-core/src/domains/screentrack.rs::ReadingTimingBackoffDomain`).
 * Kept isolated per instance so constructing a test instance never clobbers global state and passing
 * verification never prematurely clears an active timings backoff (P1-3).
 */
internal class ReadingTimingBackoff {
    private var owner: Long = -1L
    private var untilMs: Long = 0L
    private var durationMs: Long = 0L
    private var lastHitAtMs: Long = 0L

    @Synchronized
    fun record(account: Long, now: Long): Long {
        val elapsed = now - lastHitAtMs
        if (durationMs == 0L || owner != account || elapsed !in 0L..IDLE_RESET_MS) {
            durationMs = 0L
        } else if (elapsed < DEDUPE_MS) {
            return remaining(account, now)
        }
        owner = account
        lastHitAtMs = now
        durationMs = (durationMs * 2L).coerceIn(MIN_BACKOFF_MS, MAX_BACKOFF_MS)
        untilMs = now + durationMs
        return durationMs
    }

    @Synchronized
    fun reset() {
        owner = -1L
        untilMs = 0L
        durationMs = 0L
        lastHitAtMs = 0L
    }

    @Synchronized
    fun remaining(account: Long, now: Long): Long =
        if (owner == account && now >= lastHitAtMs) (untilMs - now).coerceAtLeast(0L) else 0L

    companion object {
        private const val MIN_BACKOFF_MS = 120_000L
        private const val MAX_BACKOFF_MS = 300_000L
        private const val IDLE_RESET_MS = 600_000L
        private const val DEDUPE_MS = 4_000L
    }
}

enum class SilentVerifyTrigger { FOREGROUND, PREWARM }

enum class SilentProbeSignal {
    PENDING,
    PASSED,
    INTERACTIVE_REQUIRED,
    GONE
}

sealed interface SilentVerifyStep {
    data object Continue : SilentVerifyStep
    data object Pass : SilentVerifyStep
    data object HoldForTyping : SilentVerifyStep
    data class Escalate(val reason: String) : SilentVerifyStep
    data class Abandon(val reason: String) : SilentVerifyStep
    data class Fail(val reason: String) : SilentVerifyStep
}

object SilentVerifyPolicy {
    const val FOREGROUND_BUDGET_MS = 8_000L
    const val PREWARM_BUDGET_MS = 20_000L
    const val PILL_AFTER_MS = 2_000L
    const val USER_DISMISS_SNOOZE_MS = 180_000L
    const val ACTIVE_TYPING_GUARD_MS = 2_500L

    fun budgetMs(trigger: SilentVerifyTrigger): Long = when (trigger) {
        SilentVerifyTrigger.FOREGROUND -> FOREGROUND_BUDGET_MS
        SilentVerifyTrigger.PREWARM -> PREWARM_BUDGET_MS
    }

    @Suppress("UNUSED_PARAMETER")
    fun isInteractiveConfirmed(interactiveBegin: Boolean, widgetMountedDurationMs: Long = 0L): Boolean =
        interactiveBegin

    fun shouldShowPill(trigger: SilentVerifyTrigger, elapsedMs: Long): Boolean =
        trigger == SilentVerifyTrigger.FOREGROUND && elapsedMs >= PILL_AFTER_MS

    fun shouldAllowProactivePrewarm(isAuthorized: Boolean, reason: String): Boolean =
        isAuthorized && reason.isNotBlank()

    fun decide(
        trigger: SilentVerifyTrigger,
        signal: SilentProbeSignal,
        elapsedMs: Long,
        appForeground: Boolean,
        userRequestedPanel: Boolean = false,
        isForegroundWrite: Boolean = false,
        isUserDismissSnoozed: Boolean = false,
        isUserActivelyTyping: Boolean = false
    ): SilentVerifyStep {
        val obj = safeJniObject(
            "ug_silent_verify_decide",
            buildJsonObject {
                put("trigger", trigger.name)
                put("signal", signal.name)
                put("elapsedMs", elapsedMs)
                put("appForeground", appForeground)
                put("userRequestedPanel", userRequestedPanel)
                put("isForegroundWrite", isForegroundWrite)
                put("isUserDismissSnoozed", isUserDismissSnoozed)
                put("isUserActivelyTyping", isUserActivelyTyping)
            }
        )
        val reason = obj["reason"]?.jsonPrimitive?.contentOrNull.orEmpty()
        return when (obj["step"]?.jsonPrimitive?.contentOrNull) {
            "pass" -> SilentVerifyStep.Pass
            "hold_for_typing" -> SilentVerifyStep.HoldForTyping
            "escalate" -> SilentVerifyStep.Escalate(reason)
            "abandon" -> SilentVerifyStep.Abandon(reason)
            "fail" -> SilentVerifyStep.Fail(reason)
            else -> SilentVerifyStep.Continue
        }
    }

    fun backgroundChallengeArmsGlobalPause(isBackgroundRequest: Boolean): Boolean = !isBackgroundRequest
}

enum class ForceRefreshEval {
    WAIT_FOR_CHALLENGE,
    PROBE_CSRF_ONCE,
    PASS_NEW_TICKET,
    PASS_CLEAN_IP_NO_COOKIE,
    REJECT_STALE_UNCHANGED,
    REJECT_CHALLENGED_OR_FAILED
}

enum class RotatedXhrProbeOutcome {
    CONFIRMED_PASS,
    ADOPT_ROTATED_UNDER_RATE_LIMIT,
    TRANSIENT_ABORT_RETRYABLE,
    REJECT_MARK_CHALLENGED,
    REJECT_DO_NOT_REPOLL
}

object ManualForceRefreshPolicy {
    val CF_PURGEABLE_COOKIE_NAMES: Set<String> = setOf("cf_clearance")

    fun allowForceRefresh(
        requestedForceRefresh: Boolean,
        presentation: VerifyPresentation,
        isExplicitSettingsTrigger: Boolean,
        appForeground: Boolean
    ): Boolean = requestedForceRefresh &&
        presentation == VerifyPresentation.MANUAL &&
        isExplicitSettingsTrigger &&
        appForeground

    fun shouldPurgeBeforeInitialLoad(
        forceRefresh: Boolean,
        alreadyPurgedInModal: Boolean,
        isVerificationFlow: Boolean
    ): Boolean = forceRefresh && isVerificationFlow && !alreadyPurgedInModal

    fun evaluateOutcome(
        forceRefresh: Boolean,
        freshClearance: String?,
        purgedStaleClearances: Set<String>,
        originReached: Boolean,
        hasChallengeOrWidget: Boolean,
        csrfProbeStatus: Int? = null,
        csrfProbeChallenged: Boolean = false
    ): ForceRefreshEval {
        val tag = safeJniString(
            "ug_manual_force_refresh_eval",
            buildJsonObject {
                put("forceRefresh", forceRefresh)
                put("freshClearance", freshClearance?.let(::JsonPrimitive) ?: JsonNull)
                put("purgedStaleClearances", buildJsonArray { purgedStaleClearances.forEach { add(JsonPrimitive(it)) } })
                put("originReached", originReached)
                put("hasChallengeOrWidget", hasChallengeOrWidget)
                put("csrfProbeStatus", csrfProbeStatus?.let(::JsonPrimitive) ?: JsonNull)
                put("csrfProbeChallenged", csrfProbeChallenged)
            }
        )
        return ForceRefreshEval.entries.firstOrNull { it.name == tag } ?: ForceRefreshEval.WAIT_FOR_CHALLENGE
    }

    fun evaluateRotatedXhrProbe(
        status: Int,
        challenged: Boolean,
        candidateRotated: Boolean = false,
        candidatePostChallengeNavs: Int = 0,
        transientRetryCount: Int = 0,
        maxTransientRetries: Int = 0
    ): RotatedXhrProbeOutcome {
        val tag = safeJniString(
            "ug_evaluate_rotated_xhr_probe",
            buildJsonObject {
                put("status", status)
                put("challenged", challenged)
                put("candidateRotated", candidateRotated)
                put("candidatePostChallengeNavs", candidatePostChallengeNavs)
                put("transientRetryCount", transientRetryCount)
                put("maxTransientRetries", maxTransientRetries)
            }
        )
        return RotatedXhrProbeOutcome.entries.firstOrNull { it.name == tag }
            ?: RotatedXhrProbeOutcome.REJECT_DO_NOT_REPOLL
    }

    fun shouldHoldPostChallengeConfirmMask(
        postChallengeNavCount: Int,
        elapsedSincePostChallengeNavMs: Long,
        hasUnfailedRotatedCandidate: Boolean,
        isRotatedProbeInFlight: Boolean,
        documentReady: Boolean = true,
        elapsedSinceDocReadyMs: Long = elapsedSincePostChallengeNavMs,
        settleGraceMs: Long = 650L,
        maxConfirmHoldMs: Long = 4_500L
    ): Boolean = safeJniBool(
        "ug_should_hold_post_challenge_mask",
        buildJsonObject {
            put("postChallengeNavCount", postChallengeNavCount)
            put("elapsedSincePostChallengeNavMs", elapsedSincePostChallengeNavMs)
            put("hasUnfailedRotatedCandidate", hasUnfailedRotatedCandidate)
            put("isRotatedProbeInFlight", isRotatedProbeInFlight)
            put("documentReady", documentReady)
            put("elapsedSinceDocReadyMs", elapsedSinceDocReadyMs)
            put("settleGraceMs", settleGraceMs)
            put("maxConfirmHoldMs", maxConfirmHoldMs)
        }
    )

    fun shouldCompleteVerifyOnUserDismiss(
        observedClearances: Collection<String>,
        initialClearances: Set<String>,
        purgedStaleClearances: Set<String> = emptySet(),
        probedFailedClearances: Set<String> = emptySet()
    ): Boolean = CfClearanceAuthority.selectRotatedVerifyCandidate(
        observedClearances = observedClearances,
        initialClearances = initialClearances,
        purgedStaleClearances = purgedStaleClearances,
        probedFailedClearances = probedFailedClearances
    ) != null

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

object NetworkPolicyEngine {
    const val CF_NEAR_EXPIRY_SILENT_REFRESH_SECS: Long = 10L * 3600L + 1800L
    const val FIRST_SOFT_CHALLENGE429_CROSS_OP_GUARD_MS: Long = 6_000L

    val verifyCoordinator = VerifyCoordinator.sharedSingleton()
    val cf429Classifier = Cf429AdaptiveClassifier.sharedSingleton()
    val slidingWindowPacer = SlidingWindowPacer.sharedSingleton()
    val echDirectMicroPacer = EchDirectMicroPacer.sharedSingleton()
    val backgroundPacer = BackgroundRequestPacer.sharedSingleton()
    val apiTokenBucket = AdaptiveTokenBucket.sharedSingleton("api")
    val mediaTokenBucket = AdaptiveTokenBucket.sharedSingleton("media")
    val priorityGate = PriorityGate(maxInflight = 3, maxLowInflight = 1)
    val timeoutBlackholeDetector = TimeoutBlackholeDetector.sharedSingleton()
    val backgroundChallengeTracker = BackgroundChallengeTracker.sharedSingleton()
    val challengeLoopDetector = ChallengeLoopDetector.sharedSingleton()

    private fun status(nowMs: Long = System.currentTimeMillis()): JsonObject =
        safeJniObject(
            "ug_net_query_status",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("nowMs", nowMs)
            }
        )

    fun isMediaInCooldown(nowMs: Long = System.currentTimeMillis()): Boolean =
        status(nowMs)["mediaInCooldown"]?.jsonPrimitive?.booleanOrNull ?: false

    fun noteMediaRateLimit(
        isChallenge: Boolean,
        retryAfterHeader: String? = null,
        nowMs: Long = System.currentTimeMillis()
    ): Long = safeJniLong(
        "ug_net_note_media_rate_limit",
        buildJsonObject {
            put("scope", ANDROID_SCOPE)
            put("isChallenge", isChallenge)
            put("retryAfterHeader", retryAfterHeader?.let(::JsonPrimitive) ?: JsonNull)
            put("nowMs", nowMs)
        },
        default = if (isChallenge) 8_000L else 4_000L
    )

    fun clearMediaCooldown() {
        safeJniVoid(
            "ug_net_clear_media_cooldown",
            buildJsonObject { put("scope", ANDROID_SCOPE) }
        )
    }

    var challengeLoopHintVisible by mutableStateOf(false)
        private set

    fun refreshChallengeLoopHintState(nowMs: Long = System.currentTimeMillis()) {
        val visible = challengeLoopDetector.shouldShowHint(currentEffectiveNetworkSignature(), nowMs)
        runUiSafeStateWrite { challengeLoopHintVisible = visible }
    }

    fun noteVerifyPassedForLoop(nowMs: Long = System.currentTimeMillis()) {
        challengeLoopDetector.noteVerifyPassed(nowMs)
        refreshChallengeLoopHintState(nowMs)
    }

    fun noteChallenge429ForLoop(nowMs: Long = System.currentTimeMillis(), background: Boolean = false): Boolean {
        val detected = challengeLoopDetector.noteChallenge429(nowMs, background)
        refreshChallengeLoopHintState(nowMs)
        return detected
    }

    fun dismissChallengeLoopHint(nowMs: Long = System.currentTimeMillis()) {
        challengeLoopDetector.dismissHint(currentEffectiveNetworkSignature(), nowMs)
        runUiSafeStateWrite { challengeLoopHintVisible = false }
    }

    fun currentChallengeLoopNetworkEnv(): ChallengeLoopNetworkEnv {
        val ech = EchRoutingPolicy.snapshot
        val hasSystemHttpProxy = !ech.upstreamFakeIpDetected &&
            ech.vpnActive &&
            !currentEffectiveNetworkSignature().startsWith("vpn|")
        return when {
            ech.upstreamFakeIpDetected -> ChallengeLoopNetworkEnv.SIDE_ROUTER_FAKE_IP
            hasSystemHttpProxy -> ChallengeLoopNetworkEnv.SYSTEM_PROXY
            ech.vpnActive -> ChallengeLoopNetworkEnv.LOCAL_VPN
            else -> ChallengeLoopNetworkEnv.DIRECT
        }
    }

    @Volatile
    var liveRuntimeMetaProvider: (() -> Triple<String, Int, String>)? = null

    @Volatile
    var tempCfBackupProvider: (() -> String?)? = null

    var verifyAttentionNeeded by mutableStateOf(false)
        private set

    const val TIMINGS_HARD_CHALLENGE_THRESHOLD = 3
    const val READING_SYNC_DISMISS_SNOOZE_MS = 30L * 60L * 1000L
    const val READING_SYNC_UNRESOLVED_VERIFY_SNOOZE_MS = 15L * 60L * 1000L

    /** 仅当 `POST /topics/timings` 连续遭遇硬挑战时点亮的非打断提示：绝不设置 `verifyAttentionNeeded`，不暂停后台读或聊天 */
    var readingSyncVerifyNeeded by mutableStateOf(false)
        private set

    internal fun syncVerifyAttentionFromCore(needed: Boolean) {
        runUiSafeStateWrite { verifyAttentionNeeded = needed }
    }

    internal fun syncReadingSyncVerifyFromCore(needed: Boolean) {
        runUiSafeStateWrite { readingSyncVerifyNeeded = needed }
    }

    fun hasUnresolvedTimingsChallenge(): Boolean {
        val res = safeJniObject(
            "ug_net_reading_sync_status",
            buildJsonObject { put("scope", ANDROID_SCOPE) }
        )
        return res["hasUnresolved"]?.jsonPrimitive?.booleanOrNull ?: false
    }

    fun noteTimingsHardChallenge(
        carriedCf: String? = null,
        nowMs: Long = System.currentTimeMillis()
    ): Boolean {
        val res = safeJniObject(
            "ug_net_note_reading_sync_challenge",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("carriedCf", carriedCf?.let(::JsonPrimitive) ?: JsonNull)
                put("netSig", currentEffectiveNetworkSignature())
                put("nowMs", nowMs)
            }
        )
        val needed = res["readingSyncVerifyNeeded"]?.jsonPrimitive?.booleanOrNull ?: false
        runUiSafeStateWrite { readingSyncVerifyNeeded = needed }
        return res["triggered"]?.jsonPrimitive?.booleanOrNull ?: false
    }

    fun noteTimingsHealthy() {
        val res = safeJniObject(
            "ug_net_note_reading_sync_healthy",
            buildJsonObject { put("scope", ANDROID_SCOPE) }
        )
        val needed = res["readingSyncVerifyNeeded"]?.jsonPrimitive?.booleanOrNull ?: false
        runUiSafeStateWrite { readingSyncVerifyNeeded = needed }
    }

    fun dismissReadingSyncVerifyHint(
        carriedCf: String? = null,
        nowMs: Long = System.currentTimeMillis()
    ) {
        val res = safeJniObject(
            "ug_net_dismiss_reading_sync_hint",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("carriedCf", carriedCf?.let(::JsonPrimitive) ?: JsonNull)
                put("netSig", currentEffectiveNetworkSignature())
                put("nowMs", nowMs)
            }
        )
        val needed = res["readingSyncVerifyNeeded"]?.jsonPrimitive?.booleanOrNull ?: false
        runUiSafeStateWrite { readingSyncVerifyNeeded = needed }
    }

    fun armReadingSyncForceVerify() {
        val res = safeJniObject(
            "ug_net_arm_reading_sync_force_verify",
            buildJsonObject { put("scope", ANDROID_SCOPE) }
        )
        val needed = res["readingSyncVerifyNeeded"]?.jsonPrimitive?.booleanOrNull ?: false
        runUiSafeStateWrite { readingSyncVerifyNeeded = needed }
    }

    fun onVerificationFinishedWithoutPass(nowMs: Long = System.currentTimeMillis()) {
        val res = safeJniObject(
            "ug_net_on_verify_finished_without_pass",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("netSig", currentEffectiveNetworkSignature())
                put("nowMs", nowMs)
            }
        )
        val needed = res["readingSyncVerifyNeeded"]?.jsonPrimitive?.booleanOrNull ?: false
        runUiSafeStateWrite { readingSyncVerifyNeeded = needed }
    }

    fun consumeForceRefreshClearanceOnNextManualVerify(): Boolean =
        safeJniBool(
            "ug_net_consume_reading_sync_force_verify",
            buildJsonObject { put("scope", ANDROID_SCOPE) }
        )

    fun resetReadingSyncChallengeState(clearDismiss: Boolean = true) {
        val res = safeJniObject(
            "ug_net_reset_reading_sync_challenge",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("clearDismiss", clearDismiss)
            }
        )
        val needed = res["readingSyncVerifyNeeded"]?.jsonPrimitive?.booleanOrNull ?: false
        runUiSafeStateWrite { readingSyncVerifyNeeded = needed }
    }

    var pendingInteractiveVerifyFromBackground: Boolean
        get() = status()["pendingInteractiveVerifyFromBackground"]?.jsonPrimitive?.booleanOrNull ?: false
        set(value) {
            safeJniVoid(
                "ug_net_set_pending_interactive_bg",
                buildJsonObject {
                    put("scope", ANDROID_SCOPE)
                    put("pending", value)
                }
            )
        }

    @Volatile
    var onClearVerifyUiIndicators: (() -> Unit)? = null

    @Volatile
    var onClearStaleConnectionStage: (() -> Unit)? = null

    fun updateVerifyAttentionNeeded(needed: Boolean) {
        safeJniVoid(
            "ug_net_set_verify_attention",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("needed", needed)
            }
        )
        runUiSafeStateWrite { verifyAttentionNeeded = needed }
    }

    fun isNoRetryAfterChallenge429(
        status: Int,
        rawBody: String?,
        retryAfterHeader: String? = null,
        rateLimitResetHeader: String? = null,
        nowMs: Long = System.currentTimeMillis()
    ): Boolean = safeJniBool(
        "ug_is_no_retry_after_challenge_429",
        buildJsonObject {
            put("status", status)
            put("rawBody", rawBody?.let(::JsonPrimitive) ?: JsonNull)
            put("retryAfterHeader", retryAfterHeader?.let(::JsonPrimitive) ?: JsonNull)
            put("rateLimitResetHeader", rateLimitResetHeader?.let(::JsonPrimitive) ?: JsonNull)
            put("nowMs", nowMs)
        }
    )

    fun effectiveGlobalChallenge429CooldownMs(
        classifierRemainingMs: Long,
        sessionHits: Int,
        missingClearanceColdChallenge: Boolean
    ): Long = safeJniLong(
        "ug_effective_global_challenge_429_cooldown_ms",
        buildJsonObject {
            put("classifierRemainingMs", classifierRemainingMs)
            put("sessionHits", sessionHits)
            put("missingClearanceColdChallenge", missingClearanceColdChallenge)
        },
        default = if (missingClearanceColdChallenge || sessionHits >= 2) classifierRemainingMs else minOf(classifierRemainingMs, FIRST_SOFT_CHALLENGE429_CROSS_OP_GUARD_MS)
    )

    fun handleForegroundChallenge429(
        status: Int,
        rawBody: String?,
        retryAfterHeader: String? = null,
        rateLimitResetHeader: String? = null,
        nowMs: Long = System.currentTimeMillis(),
        operation: String? = "default",
        manualRetry: Boolean = true
    ): ForegroundChallenge429Action {
        val res = safeJniObject(
            "ug_net_fg_handle_challenge_429",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("status", status)
                put("rawBody", rawBody?.let(::JsonPrimitive) ?: JsonNull)
                put("retryAfterHeader", retryAfterHeader?.let(::JsonPrimitive) ?: JsonNull)
                put("rateLimitResetHeader", rateLimitResetHeader?.let(::JsonPrimitive) ?: JsonNull)
                put("nowMs", nowMs)
                put("operation", operation?.let(::JsonPrimitive) ?: JsonNull)
                put("manualRetry", manualRetry)
                put("requireChallengeHtml", true)
            }
        )
        if (res["kind"]?.jsonPrimitive?.contentOrNull != "backoff") {
            return ForegroundChallenge429Action.Ignore
        }
        val showHint = challengeLoopDetector.shouldShowHint(currentEffectiveNetworkSignature(), nowMs)
        runUiSafeStateWrite {
            challengeLoopHintVisible = showHint
            verifyAttentionNeeded = true
        }
        return ForegroundChallenge429Action.Backoff(res["cooldownMs"]?.jsonPrimitive?.longOrNull ?: 30_000L)
    }

    fun currentEffectiveNetworkSignature(): String =
        normalizeEffectiveNetworkSignature(liveRuntimeMetaProvider?.invoke()?.third.orEmpty()).ifBlank { "default" }

    fun recordUserDismissedVerify(
        networkSignature: String = currentEffectiveNetworkSignature(),
        nowMs: Long = System.currentTimeMillis()
    ) {
        safeJniVoid(
            "ug_net_record_user_dismiss_verify",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("networkSignature", networkSignature)
                put("nowMs", nowMs)
            }
        )
        runUiSafeStateWrite { verifyAttentionNeeded = true }
    }

    fun isProactiveVerifySnoozed(
        networkSignature: String = currentEffectiveNetworkSignature(),
        nowMs: Long = System.currentTimeMillis()
    ): Boolean = safeJniBool(
        "ug_net_is_snoozed",
        buildJsonObject {
            put("scope", ANDROID_SCOPE)
            put("networkSignature", networkSignature)
            put("nowMs", nowMs)
        }
    )

    fun proactiveVerifySnoozeRemainMs(
        networkSignature: String = currentEffectiveNetworkSignature(),
        nowMs: Long = System.currentTimeMillis()
    ): Long = safeJniLong(
        "ug_net_snooze_remain_ms",
        buildJsonObject {
            put("scope", ANDROID_SCOPE)
            put("networkSignature", networkSignature)
            put("nowMs", nowMs)
        }
    )

    fun clearUserDismissedVerify() {
        safeJniVoid(
            "ug_net_clear_user_dismiss_verify",
            buildJsonObject { put("scope", ANDROID_SCOPE) }
        )
    }

    fun noteForegroundWriteChallenge() {
        safeJniVoid(
            "ug_net_set_fg_write_challenge",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("pending", true)
            }
        )
    }

    fun hasUnresolvedForegroundWriteChallenge(): Boolean =
        status()["hasUnresolvedForegroundWriteChallenge"]?.jsonPrimitive?.booleanOrNull ?: false

    fun clearVerifyAttentionAndSnooze() {
        val res = safeJniObject(
            "ug_net_clear_verify_attention_and_snooze",
            buildJsonObject { put("scope", ANDROID_SCOPE) }
        )
        runUiSafeStateWrite { verifyAttentionNeeded = false }
        val verifyActive = res["verifyActive"]?.jsonPrimitive?.booleanOrNull ?: false
        val had = res["hadAttentionOrSnooze"]?.jsonPrimitive?.booleanOrNull ?: false
        if (!verifyActive) {
            if (had) {
                onClearVerifyUiIndicators?.invoke()
            } else {
                onClearStaleConnectionStage?.invoke()
            }
        }
    }

    fun clearVerifyAttentionUiPreservingSnooze() {
        val res = safeJniObject(
            "ug_net_clear_verify_attention_preserving_snooze",
            buildJsonObject { put("scope", ANDROID_SCOPE) }
        )
        runUiSafeStateWrite { verifyAttentionNeeded = false }
        val verifyActive = res["verifyActive"]?.jsonPrimitive?.booleanOrNull ?: false
        val hadAttention = res["hadAttention"]?.jsonPrimitive?.booleanOrNull ?: false
        if (!verifyActive) {
            onClearVerifyUiIndicators?.invoke()
            if (!hadAttention) {
                onClearStaleConnectionStage?.invoke()
            }
        }
    }

    @Volatile
    private var lastCoreTypingActivityNotifyMs: Long = 0L
    @Volatile
    private var lastCoreImeComposing: Boolean = false

    fun noteUserTyping(nowMs: Long = System.currentTimeMillis(), imeComposing: Boolean = false) {
        safeJniVoid(
            "ug_net_note_user_typing",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("nowMs", nowMs)
                put("imeComposing", imeComposing)
            }
        )
        if (NativeLindoCoreBridge.isAsyncCoreStarted()) {
            val imeChanged = imeComposing != lastCoreImeComposing
            if (imeChanged || (nowMs - lastCoreTypingActivityNotifyMs) >= 800L) {
                lastCoreTypingActivityNotifyMs = nowMs
                lastCoreImeComposing = imeComposing
                NativeLindoCoreBridge.notifyUiActivity(
                    buildJsonObject {
                        put("composerOpen", true)
                        put("typingActive", true)
                        put("typingAtMs", nowMs)
                        put("imeComposing", imeComposing)
                    }.toString()
                )
            }
        }
    }

    fun setComposerOpenState(open: Boolean, nowMs: Long = System.currentTimeMillis()) {
        safeJniVoid(
            "ug_net_set_composer_open",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("open", open)
                put("nowMs", nowMs)
            }
        )
        if (NativeLindoCoreBridge.isAsyncCoreStarted()) {
            if (!open) {
                lastCoreImeComposing = false
            }
            NativeLindoCoreBridge.notifyUiActivity(
                buildJsonObject {
                    put("composerOpen", open)
                    if (!open) {
                        put("typingActive", false)
                        put("imeComposing", false)
                    }
                }.toString()
            )
        }
    }

    fun isUserActivelyTyping(
        nowMs: Long = System.currentTimeMillis(),
        latestDraftUpdatedAtMs: Long = 0L
    ): Boolean = safeJniBool(
        "ug_net_is_user_actively_typing",
        buildJsonObject {
            put("scope", ANDROID_SCOPE)
            put("nowMs", nowMs)
            put("latestDraftUpdatedAtMs", latestDraftUpdatedAtMs)
        }
    )

    fun consumePendingInteractiveVerify(): Boolean =
        safeJniBool(
            "ug_net_consume_pending_interactive_bg",
            buildJsonObject { put("scope", ANDROID_SCOPE) }
        )

    fun isSessionCookieAllowedForProfileMigration(cookieName: String): Boolean =
        safeJniBool(
            "ug_is_session_cookie_allowed_migration",
            buildJsonObject { put("cookieName", cookieName) }
        )

    fun normalizeDnsServerListSignature(rawDnsCsv: String): String =
        safeJniString(
            "ug_normalize_dns_sig",
            buildJsonObject { put("rawDnsCsv", rawDnsCsv) },
            default = rawDnsCsv.trim()
        )

    fun normalizeEffectiveNetworkSignature(rawSig: String): String =
        safeJniString(
            "ug_normalize_net_sig",
            buildJsonObject { put("rawSig", rawSig) },
            default = rawSig.trim()
        )

    fun extractPhysicalTransportSet(rawSig: String): String =
        safeJniString(
            "ug_extract_physical_transports",
            buildJsonObject { put("rawSig", rawSig) }
        )

    fun isCsrfInCooldown(nowMs: Long = System.currentTimeMillis()): Boolean =
        status(nowMs)["csrfInCooldown"]?.jsonPrimitive?.booleanOrNull ?: false

    fun noteCsrfRefreshFailed(nowMs: Long = System.currentTimeMillis(), cooldownMs: Long = 30_000L) {
        safeJniVoid(
            "ug_net_note_csrf_failed",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("nowMs", nowMs)
                put("cooldownMs", cooldownMs)
            }
        )
    }

    fun clearCsrfCooldown() {
        safeJniVoid(
            "ug_net_clear_csrf_cooldown",
            buildJsonObject { put("scope", ANDROID_SCOPE) }
        )
    }

    fun isLogoutExemptFromSessionRecovery(method: String, url: String): Boolean =
        safeJniBool(
            "ug_is_logout_exempt_recovery",
            buildJsonObject {
                put("method", method)
                put("url", url)
            }
        )

    fun shouldTriggerNearExpirySilentRefresh(
        ageSecs: Long?,
        activeFgRequests: Int,
        isVerifying: Boolean
    ): Boolean = safeJniBool(
        "ug_should_near_expiry_silent_refresh",
        buildJsonObject {
            put("ageSecs", ageSecs?.let(::JsonPrimitive) ?: JsonNull)
            put("activeFgRequests", activeFgRequests)
            put("isVerifying", isVerifying)
        }
    )

    fun buildHealthSnapshot(
        profileName: String = "default",
        webViewGeneration: Int = 0,
        networkSignature: String = "unknown",
        nowMs: Long = System.currentTimeMillis()
    ): NetworkHealthSnapshot {
        val vSnap = verifyCoordinator.snapshot(nowMs)
        return NetworkHealthSnapshot(
            profileName = profileName,
            webViewGeneration = webViewGeneration,
            networkSignature = networkSignature,
            hasHealthyCfClearance = CfClearanceAuthority.hasHealthyIncumbent(),
            cfClearanceAgeSecs = CfClearanceAuthority.ageSecs(nowMs),
            cfTotalRotations = CfClearanceAuthority.totalRotations,
            verifyActive = vSnap.active,
            verifyRound = vSnap.round,
            verifyConsecutiveFailures = vSnap.consecutiveFailures,
            verifyCooldownRemainMs = vSnap.cooldownRemainMs,
            verifyIneffectiveBreaker = vSnap.cooldownIsIneffective,
            apiRatePerSec = apiTokenBucket.currentRate(),
            api429Total = apiTokenBucket.total429s(),
            mediaRatePerSec = mediaTokenBucket.currentRate(),
            media429Total = mediaTokenBucket.total429s(),
            csrfInCooldown = isCsrfInCooldown(nowMs),
            recentChallenge429Count = challengeLoopDetector.recentChallenge429Count(nowMs),
            lastPassAgeSecs = challengeLoopDetector.lastPassAgeSecs(nowMs)
        )
    }

    internal fun parseLocalServerRetryAfterMillis(
        retryAfterHeader: String?,
        rateLimitResetHeader: String?,
        bodyText: String?,
        nowMs: Long
    ): Long? {
        val maxWaitMs = 604_800_000L
        retryAfterHeader?.trim()?.takeIf { it.isNotEmpty() }?.let { raw ->
            raw.toDoubleOrNull()?.let { secs ->
                if (secs > 0.0) return (kotlin.math.ceil(secs).toLong() * 1_000L).coerceIn(1_000L, maxWaitMs)
            }
            val parsedDateMs = runCatching {
                val fmt = java.text.SimpleDateFormat("EEE, dd MMM yyyy HH:mm:ss z", java.util.Locale.US)
                fmt.timeZone = java.util.TimeZone.getTimeZone("GMT")
                fmt.parse(raw)?.time
            }.getOrNull()
            if (parsedDateMs != null && parsedDateMs > nowMs) {
                return (parsedDateMs - nowMs).coerceIn(1_000L, maxWaitMs)
            }
        }
        rateLimitResetHeader?.trim()?.takeIf { it.isNotEmpty() }?.let { raw ->
            raw.toLongOrNull()?.let { v ->
                if (v > 0L) {
                    val deltaMs = when {
                        v >= 1_000_000_000_000L -> v - nowMs
                        v >= 1_000_000_000L -> (v * 1_000L) - nowMs
                        else -> v * 1_000L
                    }
                    if (deltaMs > 0L) return deltaMs.coerceIn(1_000L, maxWaitMs)
                }
            }
        }
        bodyText?.trim()?.takeIf { it.startsWith("{") }?.let { b ->
            val m = Regex(""""(?:wait_seconds|time_left|retry_after)"\s*:\s*([0-9]+(?:\.[0-9]+)?)""").find(b)
            m?.groupValues?.getOrNull(1)?.toDoubleOrNull()?.let { secs ->
                if (secs > 0.0) return (kotlin.math.ceil(secs).toLong() * 1_000L).coerceIn(1_000L, maxWaitMs)
            }
        }
        return null
    }

    fun parseRetryAfterMillis(
        retryAfterHeader: String? = null,
        rateLimitResetHeader: String? = null,
        bodyText: String? = null,
        nowMs: Long = System.currentTimeMillis()
    ): Long {
        if (!NativeLindoCoreBridge.loaded) {
            return parseLocalServerRetryAfterMillis(retryAfterHeader, rateLimitResetHeader, bodyText, nowMs) ?: 4_000L
        }
        return safeJniLong(
            "ug_parse_retry_after_ms",
            buildJsonObject {
                put("retryAfterHeader", retryAfterHeader?.let(::JsonPrimitive) ?: JsonNull)
                put("rateLimitResetHeader", rateLimitResetHeader?.let(::JsonPrimitive) ?: JsonNull)
                put("bodyText", bodyText?.let(::JsonPrimitive) ?: JsonNull)
                put("nowMs", nowMs)
            },
            default = parseLocalServerRetryAfterMillis(retryAfterHeader, rateLimitResetHeader, bodyText, nowMs) ?: 4_000L
        )
    }

    internal fun effectiveRetryAfter(
        status: Int,
        retryAfter: String,
        rateLimitReset: String,
        nowMs: Long = System.currentTimeMillis()
    ): String = safeJniString(
        "ug_effective_retry_after",
        buildJsonObject {
            put("status", status)
            put("retryAfter", retryAfter)
            put("rateLimitReset", rateLimitReset)
            put("nowMs", nowMs)
        },
        default = retryAfter
    )

    internal fun serverRetryAfterMillisWith(
        retryAfterHeader: String? = null,
        rateLimitResetHeader: String? = null,
        bodyText: String? = null,
        nowMs: Long = System.currentTimeMillis(),
        syncCall: (String, JsonObject) -> JsonElement?
    ): Long? {
        val raw = runCatching {
            syncCall(
                "ug_server_retry_after_ms",
                buildJsonObject {
                    put("retryAfterHeader", retryAfterHeader?.let(::JsonPrimitive) ?: JsonNull)
                    put("rateLimitResetHeader", rateLimitResetHeader?.let(::JsonPrimitive) ?: JsonNull)
                    put("bodyText", bodyText?.let(::JsonPrimitive) ?: JsonNull)
                    put("nowMs", nowMs)
                }
            )
        }.getOrNull() ?: return parseLocalServerRetryAfterMillis(retryAfterHeader, rateLimitResetHeader, bodyText, nowMs)
        if (raw is JsonNull) return null
        return (raw as? JsonPrimitive)?.longOrNull
            ?: parseLocalServerRetryAfterMillis(retryAfterHeader, rateLimitResetHeader, bodyText, nowMs)
    }

    fun serverRetryAfterMillis(
        retryAfterHeader: String? = null,
        rateLimitResetHeader: String? = null,
        bodyText: String? = null,
        nowMs: Long = System.currentTimeMillis()
    ): Long? {
        if (!NativeLindoCoreBridge.loaded) {
            return parseLocalServerRetryAfterMillis(retryAfterHeader, rateLimitResetHeader, bodyText, nowMs)
        }
        return serverRetryAfterMillisWith(
            retryAfterHeader = retryAfterHeader,
            rateLimitResetHeader = rateLimitResetHeader,
            bodyText = bodyText,
            nowMs = nowMs,
            syncCall = { cmd, args -> NativeLindoCoreBridge.callSync(cmd, args) }
        )
    }

    fun resetOnNetworkChange() {
        safeJniVoid(
            "ug_net_reset_on_network_change",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("keepRateLimit", true)
                put("resetCfAuth", true)
            }
        )
        runUiSafeStateWrite {
            challengeLoopHintVisible = false
            readingSyncVerifyNeeded = false
        }
    }

    fun resetForTesting() {
        synchronized(verifyCoordinator) {
            clearVerifyAttentionAndSnooze()
            verifyCoordinator.resetForTesting()
            safeJniVoid(
                "ug_net_reset_for_testing",
                buildJsonObject {
                    put("scope", ANDROID_SCOPE)
                    put("resetCfAuth", false)
                }
            )
            priorityGate.resetForTesting()
        }
        runUiSafeStateWrite {
            challengeLoopHintVisible = false
            verifyAttentionNeeded = false
            readingSyncVerifyNeeded = false
        }
        onClearVerifyUiIndicators?.invoke()
    }
}
