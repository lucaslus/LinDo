// @contract
// Owned state:    none (thin KMP adapter over Rust core AdaptiveTokenBucket handle)
// Inputs/Events:  AdaptiveTokenBucket
// Forbidden:      diverging burst/refill formulas from Rust core
// Log tag:        [policy.token_bucket]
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

