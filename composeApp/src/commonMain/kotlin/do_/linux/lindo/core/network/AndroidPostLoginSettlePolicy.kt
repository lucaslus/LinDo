package do_.linux.lindo.core.network

import do_.linux.lindo.core.NativeLindoCoreBridge
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put

/**
 * Pure state-machine policy governing how long an authenticated Android login `WebView`
 * stays parked offscreen after the visible login dialog closes.
 *
 * Delegated to `crates/lindo-core` (`ug_post_login_settle_evaluate`) for cross-platform parity.
 */
object AndroidPostLoginSettlePolicy {
    const val POLL_INTERVAL_MS: Long = 750L

    /** Minimum time after `onPageFinished` even when `_rt` rotation has already been observed, so `/srv/pv` and trailing beacons finish. */
    const val MIN_POST_FINISH_SETTLE_MS: Long = 3_000L

    /** Post-`onPageFinished` grace window when `_rt` had already rotated before parking (or does not rotate again while parked). */
    const val UNROTATED_POST_FINISH_SETTLE_MS: Long = 6_500L

    /** Hard ceiling so slow cellular script downloads can still complete in the background without ever leaking a WebView. */
    const val HARD_MAX_PARK_MS: Long = 18_000L

    sealed interface Decision {
        data object Continue : Decision
        data object AbortSessionChanged : Decision
        data class Complete(val reason: String) : Decision
    }

    private fun fallbackEvaluateSettleTick(
        parkedElapsedMs: Long,
        pageFinishedElapsedMs: Long?,
        rtRotatedWhileParked: Boolean,
        sessionStillMatches: Boolean
    ): Decision {
        if (!sessionStillMatches) return Decision.AbortSessionChanged
        val safeParked = parkedElapsedMs.coerceAtLeast(0L)
        val safeFinished = pageFinishedElapsedMs?.coerceAtLeast(0L)
        if (rtRotatedWhileParked && safeFinished != null && safeFinished >= MIN_POST_FINISH_SETTLE_MS) {
            return Decision.Complete("rt_rotated_and_settled")
        }
        if (safeFinished != null && safeFinished >= UNROTATED_POST_FINISH_SETTLE_MS) {
            return Decision.Complete("post_finish_settled")
        }
        if (safeParked >= HARD_MAX_PARK_MS) {
            return Decision.Complete("hard_cap_reached")
        }
        return Decision.Continue
    }

    fun evaluateSettleTick(
        parkedElapsedMs: Long,
        pageFinishedElapsedMs: Long?,
        rtRotatedWhileParked: Boolean,
        sessionStillMatches: Boolean
    ): Decision {
        if (!NativeLindoCoreBridge.loaded) {
            return fallbackEvaluateSettleTick(parkedElapsedMs, pageFinishedElapsedMs, rtRotatedWhileParked, sessionStillMatches)
        }
        val res = runCatching {
            NativeLindoCoreBridge.callSyncObject(
                "ug_post_login_settle_evaluate",
                buildJsonObject {
                    put("parkedElapsedMs", parkedElapsedMs)
                    put("pageFinishedElapsedMs", pageFinishedElapsedMs?.let(::JsonPrimitive) ?: JsonNull)
                    put("rtRotatedWhileParked", rtRotatedWhileParked)
                    put("sessionStillMatches", sessionStillMatches)
                }
            )
        }.getOrNull() ?: return fallbackEvaluateSettleTick(
            parkedElapsedMs,
            pageFinishedElapsedMs,
            rtRotatedWhileParked,
            sessionStillMatches
        )
        return when (res["decision"]?.jsonPrimitive?.contentOrNull) {
            "abort_session_changed" -> Decision.AbortSessionChanged
            "complete" -> Decision.Complete(res["reason"]?.jsonPrimitive?.contentOrNull.orEmpty())
            "continue" -> Decision.Continue
            else -> fallbackEvaluateSettleTick(
                parkedElapsedMs,
                pageFinishedElapsedMs,
                rtRotatedWhileParked,
                sessionStillMatches
            )
        }
    }
}
