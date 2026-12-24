// @contract
// Owned state:    none (thin KMP adapter over Rust core Cf429AdaptiveClassifier handle)
// Inputs/Events:  challengeReadKey, Cf429AdaptiveClassifier
// Forbidden:      hard-blacklisting soft challenge-429 tickets in Kotlin
// Log tag:        [policy.cf429_classifier]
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

