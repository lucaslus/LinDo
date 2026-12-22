package do_.linux.lindo.core.network

import do_.linux.lindo.core.NativeLindoCoreBridge
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put

enum class VerifyTicketOutcome {
    ROTATED,
    EXISTING_VALID,
    STALE_UNCHALLENGED_404,
    ABSENT
}

/**
 * Thin Kotlin facade over `crates/lindo-core`'s canonical `UnifiedCfClearanceAuthority`.
 */
object CfClearanceAuthority {
    private const val SCOPE = "android"
    const val CF_COLD_SEED_MAX_AGE_MS: Long = 12L * 3600L * 1000L
    const val CF_NATURAL_ROTATION_AGE_MS: Long = 11L * 3600L * 1000L

    data class Snapshot(
        val incumbent: String?,
        val challenged: String?,
        val updatedAtEpochMs: Long,
        val totalRotations: Int,
        val hasHealthyIncumbent: Boolean,
        val ageSecs: Long?,
        val freshVerifyRotatedAgeSecs: Long?
    )

    private fun snap(nowMs: Long = System.currentTimeMillis()) =
        NativeLindoCoreBridge.callSyncObject(
            "ug_cf_snapshot",
            buildJsonObject {
                put("scope", SCOPE)
                put("nowMs", nowMs)
            }
        )

    fun snapshot(nowMs: Long = System.currentTimeMillis()): Snapshot {
        val s = snap(nowMs)
        return Snapshot(
            incumbent = s["incumbent"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull,
            challenged = s["challenged"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull,
            updatedAtEpochMs = s["updatedAtEpochMs"]?.jsonPrimitive?.longOrNull ?: 0L,
            totalRotations = s["totalRotations"]?.jsonPrimitive?.intOrNull ?: 0,
            hasHealthyIncumbent = s["hasHealthyIncumbent"]?.jsonPrimitive?.booleanOrNull ?: false,
            ageSecs = s["ageSecs"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.longOrNull,
            freshVerifyRotatedAgeSecs = s["freshVerifyRotatedAgeSecs"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.longOrNull
        )
    }

    val incumbent: String?
        get() = snap()["incumbent"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull

    val challenged: String?
        get() = snap()["challenged"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull

    val updatedAtEpochMs: Long
        get() = snap()["updatedAtEpochMs"]?.jsonPrimitive?.longOrNull ?: 0L

    val totalRotations: Int
        get() = snap()["totalRotations"]?.jsonPrimitive?.intOrNull ?: 0

    fun isChallenged(value: String?): Boolean {
        val clean = value?.trim().orEmpty()
        if (clean.isEmpty()) return false
        return NativeLindoCoreBridge.callSyncBool(
            "ug_cf_is_challenged",
            buildJsonObject {
                put("scope", SCOPE)
                put("value", clean)
            }
        )
    }

    fun isHardChallenged(value: String?): Boolean {
        val clean = value?.trim().orEmpty()
        if (clean.isEmpty()) return false
        return NativeLindoCoreBridge.callSyncBool(
            "ug_cf_is_hard_challenged",
            buildJsonObject {
                put("scope", SCOPE)
                put("value", clean)
            }
        )
    }

    fun hasHealthyIncumbent(): Boolean =
        snap()["hasHealthyIncumbent"]?.jsonPrimitive?.booleanOrNull ?: false

    fun ageSecs(nowMs: Long = System.currentTimeMillis()): Long? =
        snap(nowMs)["ageSecs"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.longOrNull

    fun confirmHealthy(value: String?, nowMs: Long = System.currentTimeMillis()) {
        val clean = value?.trim().orEmpty()
        if (clean.isEmpty()) return
        NativeLindoCoreBridge.requireCallSync(
            "ug_cf_confirm_healthy",
            buildJsonObject {
                put("scope", SCOPE)
                put("value", clean)
                put("nowMs", nowMs)
            }
        )
    }

    fun noteVerifyRotated(value: String?, nowMs: Long = System.currentTimeMillis()) {
        val clean = value?.trim().orEmpty()
        if (clean.isEmpty()) return
        NativeLindoCoreBridge.requireCallSync(
            "ug_cf_note_verify_rotated",
            buildJsonObject {
                put("scope", SCOPE)
                put("value", clean)
                put("nowMs", nowMs)
            }
        )
    }

    fun isFreshlyRotatedWithin(
        value: String?,
        maxAgeMs: Long = 30_000L,
        nowMs: Long = System.currentTimeMillis()
    ): Boolean = NativeLindoCoreBridge.callSyncBool(
        "ug_cf_is_freshly_rotated_within",
        buildJsonObject {
            put("scope", SCOPE)
            put("value", value.orEmpty())
            put("maxAgeMs", maxAgeMs)
            put("nowMs", nowMs)
        }
    )

    fun freshVerifyRotatedAgeSecs(nowMs: Long = System.currentTimeMillis()): Long? =
        snap(nowMs)["freshVerifyRotatedAgeSecs"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.longOrNull

    fun noteChallenged(carriedValue: String? = null, soft429: Boolean = false) {
        NativeLindoCoreBridge.requireCallSync(
            "ug_cf_note_challenged",
            buildJsonObject {
                put("scope", SCOPE)
                put("carriedValue", carriedValue?.let(::JsonPrimitive) ?: JsonNull)
                put("soft429", soft429)
            }
        )
    }

    fun rehabilitateSoft429IfConfirmed(
        healthyValue: String? = null,
        nowMs: Long = System.currentTimeMillis()
    ): Boolean = NativeLindoCoreBridge.callSyncBool(
        "ug_cf_rehabilitate_soft_429",
        buildJsonObject {
            put("scope", SCOPE)
            put("healthyValue", healthyValue?.let(::JsonPrimitive) ?: JsonNull)
            put("nowMs", nowMs)
        }
    )

    fun evaluateVerifyOutcome(
        freshClearance: String?,
        previousClearance: String?,
        previousWasChallenged: Boolean
    ): VerifyTicketOutcome {
        val tag = NativeLindoCoreBridge.callSyncString(
            "ug_cf_evaluate_verify_outcome",
            buildJsonObject {
                put("freshClearance", freshClearance?.let(::JsonPrimitive) ?: JsonNull)
                put("previousClearance", previousClearance?.let(::JsonPrimitive) ?: JsonNull)
                put("previousWasChallenged", previousWasChallenged)
            }
        )
        return when (tag) {
            "ROTATED" -> VerifyTicketOutcome.ROTATED
            "EXISTING_VALID" -> VerifyTicketOutcome.EXISTING_VALID
            "STALE_UNCHALLENGED_404" -> VerifyTicketOutcome.STALE_UNCHALLENGED_404
            else -> VerifyTicketOutcome.ABSENT
        }
    }

    fun selectRotatedVerifyCandidate(
        observedClearances: Collection<String>,
        initialClearances: Set<String>,
        purgedStaleClearances: Set<String> = emptySet(),
        probedFailedClearances: Set<String> = emptySet()
    ): String? = NativeLindoCoreBridge.callSyncNullableString(
        "ug_cf_select_rotated_candidate",
        buildJsonObject {
            put("scope", SCOPE)
            put("observedClearances", buildJsonArray { observedClearances.forEach { add(JsonPrimitive(it)) } })
            put("initialClearances", buildJsonArray { initialClearances.forEach { add(JsonPrimitive(it)) } })
            put("purgedStaleClearances", buildJsonArray { purgedStaleClearances.forEach { add(JsonPrimitive(it)) } })
            put("probedFailedClearances", buildJsonArray { probedFailedClearances.forEach { add(JsonPrimitive(it)) } })
        }
    )

    fun selectWinner(
        observedValues: List<String>,
        verified: Boolean = false,
        nowMs: Long = System.currentTimeMillis()
    ): String? {
        val res = NativeLindoCoreBridge.callSyncObject(
            "ug_cf_select_winner",
            buildJsonObject {
                put("scope", SCOPE)
                put("observedValues", buildJsonArray { observedValues.forEach { add(JsonPrimitive(it)) } })
                put("verified", verified)
                put("nowMs", nowMs)
            }
        )
        return res["winner"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull
    }

    fun clearIncumbent() {
        NativeLindoCoreBridge.requireCallSync(
            "ug_cf_clear_incumbent",
            buildJsonObject { put("scope", SCOPE) }
        )
    }

    fun reset() {
        NativeLindoCoreBridge.requireCallSync(
            "ug_cf_reset",
            buildJsonObject { put("scope", SCOPE) }
        )
    }
}
