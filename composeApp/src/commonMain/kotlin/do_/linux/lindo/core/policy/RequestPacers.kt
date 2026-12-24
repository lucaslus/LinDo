// @contract
// Owned state:    PriorityGate coroutine semaphore/waiters (pacers delegate to Rust core)
// Inputs/Events:  SlidingWindowPacer, EchDirectMicroPacer, BackgroundRequestPacer, PriorityGate, AttemptBudget, CallDeadline
// Forbidden:      starving interactive writes behind background telemetry polls
// Log tag:        [policy.request_pacers]
// Targeted test:  scripts/fast-verify.sh --compose-only --ui-tests CoreDomainBddContractTest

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

