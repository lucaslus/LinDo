package do_.linux.lindo.core.network

import do_.linux.lindo.core.NativeLindoCoreBridge
import kotlinx.coroutines.Job
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

private fun fallbackParseCookiePairs(raw: String): LinkedHashMap<String, String> {
    val out = LinkedHashMap<String, String>()
    raw.split(';').forEach { part ->
        val idx = part.indexOf('=')
        if (idx <= 0) return@forEach
        val name = part.substring(0, idx).trim()
        val value = part.substring(idx + 1).trim()
        if (name.isEmpty()) return@forEach
        // v1.1.73 parity: empty or placeholder `_t` duplicate must not shadow a valid rotated token.
        if (name == "_t" && (value.isEmpty() || value == "demo_session_token")) return@forEach
        if (value.isNotEmpty()) out[name] = value
    }
    return out
}

private fun fallbackUserAgentChanged(previous: String?, current: String): Boolean {
    val oldUa = previous?.substringAfter('|', "")?.trim().orEmpty()
    val newUa = current.substringAfter('|', "").trim()
    return oldUa.isNotEmpty() && newUa.isNotEmpty() && oldUa != newUa
}

internal fun fallbackSessionCookiesForRestore(browserCookies: String, savedCookies: String): String {
    val merged = fallbackParseCookiePairs(browserCookies)
    val saved = fallbackParseCookiePairs(savedCookies)
    for (authKey in listOf("_t", "_forum_session")) {
        if (merged[authKey].isNullOrEmpty()) {
            saved[authKey]?.takeIf { it.isNotEmpty() }?.let { merged[authKey] = it }
        }
    }
    return merged.entries.joinToString("; ") { "${it.key}=${it.value}" }
}

/** Only these cookies have a disk restore path. Keep live browser cookies in their original profile. */
internal fun accountCookieSnapshot(raw: String): String {
    fun fallback(): String {
        val parsed = fallbackParseCookiePairs(raw)
        return listOf("_t", "_forum_session")
            .mapNotNull { k -> parsed[k]?.let { "$k=$it" } }
            .joinToString("; ")
    }
    if (!NativeLindoCoreBridge.loaded) return fallback()
    return NativeLindoCoreBridge.callSyncStringOrNull(
        "ug_account_cookie_snapshot",
        buildJsonObject { put("raw", raw) }
    ) ?: fallback()
}

/** One attempt per process, shared by Activity recreation, the bridge and the login window. */
internal class StartupClearance {
    @Volatile private var cleanup: Job? = null

    fun userAgentChanged(previous: String?, current: String): Boolean {
        if (!NativeLindoCoreBridge.loaded) return fallbackUserAgentChanged(previous, current)
        return NativeLindoCoreBridge.callSyncBoolOrNull(
            "ug_user_agent_changed",
            buildJsonObject {
                put("previous", previous?.let(::JsonPrimitive) ?: JsonNull)
                put("current", current)
            }
        ) ?: fallbackUserAgentChanged(previous, current)
    }

    @Synchronized
    fun prepare(
        raw: String,
        previous: String?,
        current: String,
        readInfos: () -> List<String> = { emptyList() },
        start: () -> Job
    ): String {
        if (cleanup == null && userAgentChanged(previous, current)) {
            val stale = AndroidVerificationEnginePolicy.clearanceValues(raw, readInfos())
            stale.forEach { CfClearanceAuthority.noteChallenged(it) }
            CookieSentinel.purgeCfCookiesOnly()
            CfClearanceAuthority.clearIncumbent()
            cleanup = start()
            return ManualForceRefreshPolicy.stripRejectedStaleClearance(raw, stale)
        }
        val rejected = AndroidVerificationEnginePolicy.clearanceValues(raw, emptyList())
            .filterTo(mutableSetOf()) { cleanup?.isActive == true || CfClearanceAuthority.isChallenged(it) }
        return ManualForceRefreshPolicy.stripRejectedStaleClearance(raw, rejected)
    }

    suspend fun await() { cleanup?.join() }
}

/** Browser cookies win. Only missing account cookies may be restored from encrypted storage. */
internal fun sessionCookiesForRestoreWith(
    browserCookies: String,
    savedCookies: String,
    syncCallString: (String, JsonObject) -> String?
): String {
    return runCatching {
        syncCallString(
            "ug_session_cookies_for_restore",
            buildJsonObject {
                put("browserCookies", browserCookies)
                put("savedCookies", savedCookies)
            }
        )
    }.getOrNull() ?: fallbackSessionCookiesForRestore(browserCookies, savedCookies)
}

internal fun sessionCookiesForRestore(browserCookies: String, savedCookies: String): String {
    if (!NativeLindoCoreBridge.loaded) {
        return fallbackSessionCookiesForRestore(browserCookies, savedCookies)
    }
    return sessionCookiesForRestoreWith(
        browserCookies = browserCookies,
        savedCookies = savedCookies,
        syncCallString = { cmd, args -> NativeLindoCoreBridge.callSyncStringOrNull(cmd, args) }
    )
}
