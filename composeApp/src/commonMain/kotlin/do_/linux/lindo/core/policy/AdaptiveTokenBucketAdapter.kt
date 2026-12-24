// @contract
// Owned state:    none (thin KMP adapter over Rust core AdaptiveTokenBucket handle)
// Inputs/Events:  AdaptiveTokenBucket
// Forbidden:      diverging burst/refill formulas from Rust core
// Log tag:        [policy.token_bucket]
// Targeted test:  scripts/fast-verify.sh --compose-only --ui-tests CoreDomainBddContractTest

package do_.linux.lindo.core.policy

import do_.linux.lindo.core.network.*
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put


class AdaptiveTokenBucket private constructor(
    private val handleId: Long,
    private val bucketName: String,
    private val defaultInitialRate: Double = 2.0,
    private val defaultMaxBurst: Double = 4.0
) : AutoCloseable {
    private val closed = java.util.concurrent.atomic.AtomicBoolean(false)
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
        maxBurst
    )

    companion object {
        internal fun sharedSingleton(bucketName: String): AdaptiveTokenBucket =
            if (bucketName == "media") {
                AdaptiveTokenBucket(
                    handleId = 0L,
                    bucketName = bucketName,
                    defaultInitialRate = 2.0,
                    defaultMaxBurst = 3.0
                )
            } else {
                AdaptiveTokenBucket(
                    handleId = 0L,
                    bucketName = bucketName,
                    defaultInitialRate = 2.0,
                    defaultMaxBurst = 6.0
                )
            }
    }

    private fun statusOrNull(): JsonObject = safeJniObject(
        "ug_bucket_status",
        buildJsonObject {
            put("scope", ANDROID_SCOPE)
            put("handle", handleId)
            put("bucket", bucketName)
        }
    )

    fun currentRate(): Double =
        statusOrNull()["rate"]?.jsonPrimitive?.doubleOrNull ?: defaultInitialRate

    fun total429s(): Int =
        statusOrNull()["total429s"]?.jsonPrimitive?.intOrNull ?: 0

    fun currentMaxBurst(): Double =
        statusOrNull()["maxBurst"]?.jsonPrimitive?.doubleOrNull ?: defaultMaxBurst

    fun reserveDelayMs(nowMs: Long = System.currentTimeMillis(), cost: Double = 1.0): Long =
        safeJniLong(
            "ug_bucket_reserve_delay_ms",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("handle", handleId)
                put("bucket", bucketName)
                put("nowMs", nowMs)
                put("cost", cost)
            }
        )

    fun onTrue429(nowMs: Long = System.currentTimeMillis()) {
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

    override fun close() {
        if (handleId > 0L && closed.compareAndSet(false, true)) {
            safeJniVoid("ug_bucket_destroy", buildJsonObject { put("handle", handleId) })
        }
    }
}

