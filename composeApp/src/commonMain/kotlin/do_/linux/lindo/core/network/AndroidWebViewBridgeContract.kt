// @contract
// Owned state:    none (thin Android WebView URL & Retry-After bridge delegating to Rust core)
// Inputs/Events:  effectiveRetryAfter, isValidLinuxDoDocumentUrl
// Forbidden:      maintaining duplicate JS bridge templates or fallback timeout engines in Kotlin
// Log tag:        [network.webview_contract]
// Targeted test:  scripts/fast-verify.sh --compose-only

package do_.linux.lindo.core.network

import do_.linux.lindo.core.NativeLindoCoreBridge
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

object AndroidWebViewBridgeContract {
    internal fun effectiveRetryAfter(
        status: Int,
        retryAfter: String,
        rateLimitReset: String,
        nowMs: Long = System.currentTimeMillis()
    ): String = NetworkPolicyEngine.effectiveRetryAfter(status, retryAfter, rateLimitReset, nowMs)

    fun isValidLinuxDoDocumentUrl(url: String?): Boolean =
        NativeLindoCoreBridge.callSyncBool(
            "ug_is_valid_linux_do_doc_url",
            buildJsonObject { put("url", url.orEmpty()) }
        )
}
