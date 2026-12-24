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

    fun evaluateSettleTick(
        parkedElapsedMs: Long,
        pageFinishedElapsedMs: Long?,
        rtRotatedWhileParked: Boolean,
        sessionStillMatches: Boolean
    ): Decision {
        val res = NativeLindoCoreBridge.callSyncObject(
            "ug_post_login_settle_evaluate",
            buildJsonObject {
                put("parkedElapsedMs", parkedElapsedMs)
                put("pageFinishedElapsedMs", pageFinishedElapsedMs?.let(::JsonPrimitive) ?: JsonNull)
                put("rtRotatedWhileParked", rtRotatedWhileParked)
                put("sessionStillMatches", sessionStillMatches)
            }
        )
        return when (res["decision"]?.jsonPrimitive?.contentOrNull) {
            "abort_session_changed" -> Decision.AbortSessionChanged
            "complete" -> if (!sessionStillMatches) {
                Decision.AbortSessionChanged
            } else {
                Decision.Complete(res["reason"]?.jsonPrimitive?.contentOrNull.orEmpty())
            }
            "continue" -> when {
                !sessionStillMatches -> Decision.AbortSessionChanged
                parkedElapsedMs >= HARD_MAX_PARK_MS -> Decision.Complete("hard_cap_fallback")
                else -> Decision.Continue
            }
            else -> when {
                !sessionStillMatches -> Decision.AbortSessionChanged
                parkedElapsedMs >= HARD_MAX_PARK_MS -> Decision.Complete("hard_cap_fallback")
                pageFinishedElapsedMs != null && pageFinishedElapsedMs >= UNROTATED_POST_FINISH_SETTLE_MS ->
                    Decision.Complete("post_finish_fallback")
                else -> Decision.Continue
            }
        }
    }
}
