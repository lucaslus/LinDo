package do_.linux.lindo.core.network

import do_.linux.lindo.core.NativeLindoCoreBridge
import kotlinx.coroutines.Job
import kotlinx.serialization.json.JsonNull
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
        if (name.isNotEmpty() && value.isNotEmpty()) out[name] = value
    }
    return out
}

/** Only these cookies have a disk restore path. Keep live browser cookies in their original profile. */
internal fun accountCookieSnapshot(raw: String): String {
    if (!NativeLindoCoreBridge.loaded) {
        val parsed = fallbackParseCookiePairs(raw)
        return listOf("_t", "_forum_session")
            .mapNotNull { k -> parsed[k]?.let { "$k=$it" } }
            .joinToString("; ")
    }
    return NativeLindoCoreBridge.callSyncString(
        "ug_account_cookie_snapshot",
        buildJsonObject { put("raw", raw) }
    )
}

/** One attempt per process, shared by Activity recreation, the bridge and the login window. */
internal class StartupClearance {
    @Volatile private var cleanup: Job? = null

    fun userAgentChanged(previous: String?, current: String): Boolean =
        NativeLindoCoreBridge.callSyncBool(
            "ug_user_agent_changed",
            buildJsonObject {
                put("previous", previous?.let(::JsonPrimitive) ?: JsonNull)
                put("current", current)
            }
        )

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
internal fun sessionCookiesForRestore(browserCookies: String, savedCookies: String): String {
    if (!NativeLindoCoreBridge.loaded) {
        val live = fallbackParseCookiePairs(browserCookies)
        val saved = fallbackParseCookiePairs(savedCookies)
        return listOf("_t", "_forum_session")
            .mapNotNull { k -> if (live[k].isNullOrEmpty()) saved[k]?.let { "$k=$it" } else null }
            .joinToString("; ")
    }
    return NativeLindoCoreBridge.callSyncString(
        "ug_session_cookies_for_restore",
        buildJsonObject {
            put("browserCookies", browserCookies)
            put("savedCookies", savedCookies)
        }
    )
}
