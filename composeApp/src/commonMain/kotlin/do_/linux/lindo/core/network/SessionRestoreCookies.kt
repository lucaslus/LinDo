package do_.linux.lindo.core.network

import do_.linux.lindo.core.cf.*
import do_.linux.lindo.core.policy.*
import do_.linux.lindo.core.NativeLindoCoreBridge
import kotlinx.coroutines.Job
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/**
 * Only these cookies have a disk restore path. Keep live browser cookies in their original profile.
 * Returns `null` if `lindo-core` JNI is unavailable or fails so callers preserve existing disk/memory
 * `_t` snapshots instead of wiping persisted sessions.
 */
internal fun accountCookieSnapshotOrNull(raw: String): String? {
    if (raw.isBlank()) return ""
    return NativeLindoCoreBridge.callSyncStringOrNull(
        "ug_account_cookie_snapshot",
        buildJsonObject { put("raw", raw) }
    )
}

internal fun accountCookieSnapshot(raw: String): String =
    accountCookieSnapshotOrNull(raw) ?: ""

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
    val fromCore = NativeLindoCoreBridge.callSyncStringOrNull(
        "ug_session_cookies_for_restore",
        buildJsonObject {
            put("browserCookies", browserCookies)
            put("savedCookies", savedCookies)
        }
    )
    if (fromCore != null) return fromCore
    // Fail-safe when JNI is unavailable: never drop persisted `_t` if browserCookies does not carry it.
    if (!browserCookies.contains("_t=") && savedCookies.isNotBlank()) {
        return if (browserCookies.isBlank()) savedCookies else "$browserCookies; $savedCookies"
    }
    return browserCookies
}
