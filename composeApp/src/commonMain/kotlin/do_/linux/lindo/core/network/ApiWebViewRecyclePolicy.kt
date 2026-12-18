package do_.linux.lindo.core.network

import do_.linux.lindo.core.NativeLindoCoreBridge
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/**
 * Pure coalescing policy for Android persistent `apiWebView` transport recycles, delegated to `crates/lindo-core`.
 */
internal object ApiWebViewRecyclePolicy {
    const val LONG_PAUSE_RECYCLE_THRESHOLD_MS: Long = 300_000L
    const val SAME_ROUTE_RECYCLE_COALESCE_WINDOW_MS: Long = 5_000L

    fun buildRouteSignature(
        echActive: Boolean,
        echListenPort: Int,
        echBridgePort: Int,
        networkSignature: String
    ): String = NativeLindoCoreBridge.callSyncString(
        "ug_recycle_build_route_sig",
        buildJsonObject {
            put("echActive", echActive)
            put("echListenPort", echListenPort)
            put("echBridgePort", echBridgePort)
            put("networkSignature", networkSignature)
        }
    )

    fun shouldArmLongResumeRecycle(
        pausedAtMs: Long,
        pausedMs: Long,
        lastRebuildAtMs: Long,
        nowMs: Long
    ): Boolean = NativeLindoCoreBridge.callSyncBool(
        "ug_recycle_should_arm_long_resume",
        buildJsonObject {
            put("pausedAtMs", pausedAtMs)
            put("pausedMs", pausedMs)
            put("lastRebuildAtMs", lastRebuildAtMs)
            put("nowMs", nowMs)
        }
    )

    fun shouldSkipRedundantNetworkRecycle(
        reason: String,
        hasReadyHealthyWebView: Boolean,
        currentRouteSignature: String,
        lastBuiltRouteSignature: String,
        lastRebuildAtMs: Long,
        nowMs: Long
    ): Boolean = NativeLindoCoreBridge.callSyncBool(
        "ug_recycle_should_skip_redundant",
        buildJsonObject {
            put("reason", reason)
            put("hasReadyHealthyWebView", hasReadyHealthyWebView)
            put("currentRouteSignature", currentRouteSignature)
            put("lastBuiltRouteSignature", lastBuiltRouteSignature)
            put("lastRebuildAtMs", lastRebuildAtMs)
            put("nowMs", nowMs)
        }
    )
}
