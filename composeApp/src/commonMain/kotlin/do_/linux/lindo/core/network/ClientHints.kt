package do_.linux.lindo.core.network

import do_.linux.lindo.core.NativeLindoCoreBridge
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put

/**
 * Chromium 标准低熵 Client Hints 生成器（严格对齐 Chromium `components/embedder_support/user_agent_utils.cc` GREASE 置换算法）：
 * 委托给 `crates/lindo-core` (`ug_client_hints_from_ua`)，在携带 Chrome UA 时生成与主版本吻合的
 * `sec-ch-ua`、`sec-ch-ua-mobile`、`sec-ch-ua-platform`。
 */
object ClientHints {
    fun fromUserAgent(userAgent: String?, productBrandOverride: String? = null): Map<String, String> {
        if (userAgent.isNullOrBlank()) return emptyMap()
        val res = NativeLindoCoreBridge.callSyncObject(
            "ug_client_hints_from_ua",
            buildJsonObject {
                put("userAgent", userAgent)
                put("productBrandOverride", productBrandOverride?.let(::JsonPrimitive) ?: JsonNull)
            }
        )
        if (res.isEmpty()) return emptyMap()
        return buildMap(res.size) {
            for ((k, v) in res) {
                v.jsonPrimitive.contentOrNull?.let { put(k, it) }
            }
        }
    }
}

/**
 * Strips Android WebView identity markers (`; wv` inside UA parentheses and legacy `Version/4.0`)
 * matching DuckDuckGo Android / FluxDO / CFluxDo stable production behavior.
 * Applied uniformly to every in-app Android WebView so Cloudflare `cf_clearance` UA binding and
 * Google OAuth compatibility stay 100% consistent across all WebViews.
 */
fun sanitizeAndroidWebViewUserAgent(rawUa: String?): String {
    val trimmed = rawUa?.trim().orEmpty()
    if (trimmed.isEmpty()) return ""
    if (!trimmed.contains("Android", ignoreCase = true)) return trimmed
    return trimmed
        .replace(Regex("""[;\s]*\bwv\b[;\s]*(?=\))"""), "")
        .replace(Regex("""[;\s]*\bwv\b(?=;)"""), "")
        .replace(Regex("""Version/[^ ]+ *"""), "")
        .replace(Regex("""\s{2,}"""), " ")
        .trim()
}
