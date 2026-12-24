// @contract
// Owned state:    CookieSentinel (cookie parsing, quadruple key hygiene, clearance selection)
// Inputs/Events:  CookieQuadrupleKey, StoredCookieRecord, CookieVariant, CookieSentinel
// Forbidden:      overwriting newer healthy Host-Only _t with stale .linux.do _t
// Log tag:        [cf.cookie_hygiene]
// Targeted test:  scripts/fast-verify.sh --compose-only --ui-tests CoreDomainBddContractTest

package do_.linux.lindo.core.network

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import do_.linux.lindo.core.runUiSafeStateWrite
import do_.linux.lindo.core.copy.CloudDraftKind
import do_.linux.lindo.core.copy.PrivateMessagesViewMode
import do_.linux.lindo.core.copy.DiscourseNotificationKind
import do_.linux.lindo.core.copy.DiscourseUserActionKind
import do_.linux.lindo.core.copy.LinDoAuthCopy
import do_.linux.lindo.core.copy.LinDoCommonCopy
import do_.linux.lindo.core.copy.LinDoNetworkCopy
import do_.linux.lindo.core.copy.SmallActionKind
import do_.linux.lindo.core.copy.TopicNotificationLevel
import do_.linux.lindo.core.diagnostics.DiagnosticCategory
import do_.linux.lindo.core.diagnostics.LinDoDiagnosticLogger
import do_.linux.lindo.core.connect.ConnectStatsParser
import do_.linux.lindo.core.connect.ConnectTrustLevelReport
import do_.linux.lindo.core.connect.ConsolidatedTimingBatch
import do_.linux.lindo.core.connect.ScreenTrackEngine
import do_.linux.lindo.core.connect.UserPresenceService
import do_.linux.lindo.core.model.BadgeInjector
import do_.linux.lindo.core.model.BoostInputStats
import do_.linux.lindo.core.model.CommunitySearchResult
import do_.linux.lindo.core.model.CommunitySearchTagHit
import do_.linux.lindo.core.model.CommunitySearchUserHit
import do_.linux.lindo.core.model.FlairInfo
import do_.linux.lindo.core.model.GrantedBadge
import do_.linux.lindo.core.model.PollVoterEntry
import do_.linux.lindo.core.model.PostBoostItem
import do_.linux.lindo.core.model.PostItemModel
import do_.linux.lindo.core.model.PostLinkCountItem
import do_.linux.lindo.core.model.PostReactionItem
import do_.linux.lindo.core.model.PostRevisionDetail
import do_.linux.lindo.core.model.PrivateMessageSendResult
import do_.linux.lindo.core.model.ReactionUserEntry
import do_.linux.lindo.core.model.ReactionUserGroup
import do_.linux.lindo.core.model.SearchPageResult
import do_.linux.lindo.core.model.TopicDetailModel
import do_.linux.lindo.core.model.TopicSummary
import do_.linux.lindo.core.model.TopicUser
import do_.linux.lindo.core.model.PendingPostItem
import do_.linux.lindo.core.model.UserActivityItem
import do_.linux.lindo.core.model.UserFullProfileSummary
import do_.linux.lindo.core.model.UserNotificationItem
import do_.linux.lindo.core.model.UserStatus
import do_.linux.lindo.core.model.decodeDiscourseHtmlSnippet
import do_.linux.lindo.core.site.AuthorFeedbackSpec
import do_.linux.lindo.core.site.LinuxDoEmojiCatalog
import do_.linux.lindo.core.site.LinuxDoSiteRules
import io.ktor.client.HttpClient
import io.ktor.client.engine.okhttp.OkHttp
import okhttp3.MediaType.Companion.toMediaTypeOrNull
import okhttp3.ResponseBody.Companion.toResponseBody
import io.ktor.client.request.forms.formData
import io.ktor.client.request.forms.submitForm
import io.ktor.client.request.forms.submitFormWithBinaryData
import io.ktor.client.request.get
import kotlinx.coroutines.CancellationException
import io.ktor.client.request.header
import io.ktor.client.statement.bodyAsText
import io.ktor.http.Headers
import io.ktor.http.HttpHeaders
import io.ktor.http.Parameters
import java.security.KeyPairGenerator
import java.time.Duration
import java.time.Instant
import java.util.Base64
import java.util.UUID
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.cancelChildren
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.*
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/**
 * RFC 6265bis 4-元组 Cookie 实体 (`name`, `domain`, `path`, `hostOnly`)
 */

data class CookieQuadrupleKey(
    val name: String,
    val domain: String,
    val path: String = "/",
    val hostOnly: Boolean = true
)

data class StoredCookieRecord(
    val key: CookieQuadrupleKey,
    val value: String,
    val expiresAtEpochMs: Long? = null,
    val updatedAtEpochMs: Long = System.currentTimeMillis()
) {
    fun isExpired(nowMs: Long = System.currentTimeMillis()): Boolean {
        return expiresAtEpochMs != null && expiresAtEpochMs <= nowMs
    }
}

data class CookieVariant(
    val name: String,
    val value: String,
    val domain: String,
    val path: String = "/",
    val hostOnly: Boolean = true,
    val expiresAtEpochMs: Long? = null,
    val updatedAtEpochMs: Long = System.currentTimeMillis()
)

/**
 * 防掉登录哨兵：`CookieSentinel`
 */
object CookieSentinel {
    val criticalCookieNames = setOf("_t", "_forum_session", "cf_clearance")
    val cfTrustCookieNames = setOf("cf_clearance", "__cf_bm", "_cfuvid", "cf_chl_rc_i", "cf_chl_rc_ni")
    private val store = LinkedHashMap<CookieQuadrupleKey, StoredCookieRecord>()
    private val sessionRefreshMutex = Mutex()
    @Volatile
    private var lastObservedWinningT: String = ""
    @Volatile
    private var previousValidTToken: String = ""
    @Volatile
    private var previousValidTGeneration: Long = -1L

    private fun notifyIfAuthCookieChanged() {
        val currentT = resolveWinningCookies(targetHost = "linux.do")["_t"]?.value
            ?.takeUnless { it == "demo_session_token" }
            .orEmpty()
        val prevT = lastObservedWinningT
        if (currentT != prevT) {
            if (prevT.isNotBlank() && currentT.isNotBlank()) {
                previousValidTToken = prevT
                previousValidTGeneration = UserApiKeyAuthManager.sessionGeneration
            }
            lastObservedWinningT = currentT
            UserApiKeyAuthManager.bumpAuthStateTick()
        }
    }

    /**
     * 当 `_t` 轮换中途偶发落盘半截/旧连接重放导致新 `_t` 被判未登录时，消费同一会话代数内的上一枚有效 `_t` 兜底重试一次。
     */
    @Synchronized
    fun consumeFallbackTToken(expectedGeneration: Long, failedCurrentT: String?): String? {
        val candidate = previousValidTToken
        previousValidTToken = ""
        val gen = previousValidTGeneration
        previousValidTGeneration = -1L
        return candidate.takeIf {
            it.isNotBlank() &&
                it != "demo_session_token" &&
                gen == expectedGeneration &&
                it != failedCurrentT
        }
    }

    @Synchronized
    internal fun peekSameSessionRotatedFromToken(expectedGeneration: Long, activeT: String?): String? {
        if (activeT.isNullOrBlank() || activeT == "demo_session_token") return null
        val candidate = previousValidTToken
        return candidate.takeIf {
            it.isNotBlank() &&
                it != "demo_session_token" &&
                previousValidTGeneration == expectedGeneration &&
                it != activeT
        }
    }

    @Synchronized
    fun getCfClearanceUpdatedAtMs(): Long =
        resolveWinningCookies(targetHost = "linux.do")["cf_clearance"]?.updatedAtEpochMs ?: 0L

    @Synchronized
    fun restoreCfClearanceTimestamp(cfValue: String, savedUpdatedAtMs: Long, domain: String = "linux.do") {
        val clean = cfValue.trim()
        if (clean.isEmpty() || savedUpdatedAtMs <= 0L) return
        val normalizedDomain = domain.trim().lowercase().trimStart('.')
        val existing = resolveWinningCookies(targetHost = normalizedDomain)["cf_clearance"]
        if (existing != null && existing.value == clean) {
            store[existing.key] = existing.copy(updatedAtEpochMs = savedUpdatedAtMs)
        }
        CfClearanceAuthority.confirmHealthy(clean, nowMs = savedUpdatedAtMs)
    }

    @Synchronized
    fun putCookie(record: StoredCookieRecord) {
        if (record.value.isBlank() || record.isExpired()) {
            val normalizedDomain = record.key.domain.trim().lowercase().trimStart('.')
            val toRemove = store.keys.filter {
                it.name == record.key.name && matchesDomain(it, normalizedDomain)
            }
            toRemove.forEach { store.remove(it) }
            notifyIfAuthCookieChanged()
            return
        }
        store[record.key] = record
        notifyIfAuthCookieChanged()
    }

    fun ingestAndDeduplicate(variants: List<CookieVariant>, nowMs: Long = System.currentTimeMillis()): List<CookieVariant> {
        variants.forEach { v ->
            putCookie(
                StoredCookieRecord(
                    key = CookieQuadrupleKey(name = v.name, domain = v.domain, path = v.path, hostOnly = v.hostOnly),
                    value = v.value,
                    expiresAtEpochMs = v.expiresAtEpochMs,
                    updatedAtEpochMs = v.updatedAtEpochMs
                )
            )
        }
        return resolveWinningCookies(nowMs).values.map { r ->
            CookieVariant(
                name = r.key.name,
                value = r.value,
                domain = r.key.domain,
                path = r.key.path,
                hostOnly = r.key.hostOnly,
                expiresAtEpochMs = r.expiresAtEpochMs,
                updatedAtEpochMs = r.updatedAtEpochMs
            )
        }
    }

    @Synchronized
    fun resolveWinningCookies(
        nowMs: Long = System.currentTimeMillis(),
        targetHost: String = "linux.do"
    ): Map<String, StoredCookieRecord> {
        val normalizedTarget = targetHost.trim().lowercase().trimStart('.')
        val grouped = store.values
            .filter { record ->
                !record.isExpired(nowMs) &&
                    record.value.isNotBlank() &&
                    matchesDomain(record.key, normalizedTarget)
            }
            .groupBy { it.key.name }

        val winners = LinkedHashMap<String, StoredCookieRecord>()
        for ((name, candidates) in grouped) {
            val winner = candidates.sortedWith(
                compareByDescending<StoredCookieRecord> { it.key.hostOnly }
                    .thenByDescending { it.key.path.length }
                    .thenByDescending { it.updatedAtEpochMs }
            ).first()
            winners[name] = winner
        }
        return winners
    }

    private fun matchesDomain(key: CookieQuadrupleKey, targetHost: String): Boolean {
        val cookieDomain = key.domain.trim().lowercase().trimStart('.')
        return if (key.hostOnly) {
            cookieDomain == targetHost
        } else {
            targetHost == cookieDomain || targetHost.endsWith(".$cookieDomain")
        }
    }

    private val ephemeralRuntimeCookieNames = setOf("_rt")
    private val subresourceForbiddenSessionCookieNames = setOf("_rt", "_forum_session", "authentication_data")
    private val publicAnonymousSubresourcePrefixes = listOf(
        "/user_avatar/",
        "/letter_avatar",
        "/images/",
        "/stylesheets/",
        "/svg-sprite/",
        "/extra-locales/",
        "/favicon",
        "/manifest.webmanifest"
    )

    internal fun isPublicAnonymousSubresourcePath(urlPath: String?): Boolean {
        val cleanPath = urlPath?.trim()?.substringBefore('?')?.substringBefore('#')?.lowercase().orEmpty()
        if (cleanPath.isEmpty()) return false
        return publicAnonymousSubresourcePrefixes.any { cleanPath.startsWith(it) }
    }

    fun buildCookieHeader(
        nowMs: Long = System.currentTimeMillis(),
        targetHost: String = "linux.do",
        includeCloudflareCookies: Boolean = UserApiKeyAuthManager.webViewHttpExecutor == null &&
            !UserApiKeyAuthManager.requireBrowserTransportOnly,
        includeEphemeralRuntimeCookies: Boolean = false
    ): String {
        return resolveWinningCookies(nowMs, targetHost)
            .entries
            .filterNot { it.key == "_t" && it.value.value == "demo_session_token" }
            .filter { includeEphemeralRuntimeCookies || it.key !in ephemeralRuntimeCookieNames }
            .filter { includeCloudflareCookies || it.key !in cfTrustCookieNames }
            .joinToString("; ") { "${it.key}=${it.value.value}" }
    }

    /**
     * Builds a strictly read-only cookie header for native subresource loaders (OkHttp image/save-image,
     * redirect resolvers, Stagefright `VideoView`) that do NOT share WebView's TLS stack or consume `Set-Cookie`:
     * - Never exports ephemeral/mutable session rotation cookies (`_rt`, `_forum_session`, `authentication_data`);
     * - Never exports `_t` on public static subresources (`/user_avatar/`, `/letter_avatar*`, `/images/`, etc.);
     * - Exports read-only `_t` only on potentially access-controlled origin attachments (`/uploads/`, `/secure-uploads/`, etc.).
     */
    fun buildSubresourceCookieHeader(
        urlPath: String?,
        nowMs: Long = System.currentTimeMillis(),
        targetHost: String = "linux.do",
        includeCloudflareCookies: Boolean = UserApiKeyAuthManager.webViewHttpExecutor == null &&
            !UserApiKeyAuthManager.requireBrowserTransportOnly
    ): String {
        val omitAccountToken = isPublicAnonymousSubresourcePath(urlPath)
        return resolveWinningCookies(nowMs, targetHost)
            .entries
            .filterNot { it.key == "_t" && (omitAccountToken || it.value.value == "demo_session_token") }
            .filterNot { it.key in subresourceForbiddenSessionCookieNames }
            .filter { includeCloudflareCookies || it.key !in cfTrustCookieNames }
            .joinToString("; ") { "${it.key}=${it.value.value}" }
    }

    /**
     * 从系统 WebView / CookieManager 同步原始 Cookie 字符串（如 `_t=...; _forum_session=...; cf_clearance=...`）
     */
    fun ingestRawCookieString(
        rawCookieHeader: String?,
        domain: String = "linux.do",
        hostOnly: Boolean = false
    ) {
        if (rawCookieHeader.isNullOrBlank()) return
        val now = System.currentTimeMillis()
        val discourseHostOnlyNames = setOf("_t", "_forum_session", "_rt")
        rawCookieHeader.split(";").forEach { segment ->
            val trimmed = segment.trim()
            val eqIdx = trimmed.indexOf('=')
            if (eqIdx > 0) {
                val name = trimmed.substring(0, eqIdx).trim()
                val value = trimmed.substring(eqIdx + 1).trim()
                if (name.isNotEmpty()) {
                    val effectiveHostOnly = hostOnly || name in discourseHostOnlyNames
                    putCookie(
                        StoredCookieRecord(
                            key = CookieQuadrupleKey(
                                name = name,
                                domain = domain.trim().lowercase().trimStart('.'),
                                path = "/",
                                hostOnly = effectiveHostOnly
                            ),
                            value = value,
                            updatedAtEpochMs = now
                        )
                    )
                }
            }
        }
    }

    /**
     * 增量同步系统 WebView `CookieManager.getCookie("https://linux.do")` 中的最新凭证（如轮换后的 `_t`、`_forum_session` 及最新 `cf_clearance`）：
     * 严禁在 `CookieManager` 瞬态返回空串（如渲染进程切换、SQLite 尚未加载完成）或瞬时漏读 HttpOnly Cookie 时误删内存 `_t` 导致自动退出登录；
     * 显式退出与经服务端双次确认的会话失效均由 `clearAuthCookiesOnly()` 专门清理。
     */
    @Synchronized
    fun syncFromAuthoritativeBrowserCookieString(
        rawCookieHeader: String?,
        domain: String = "linux.do",
        verified: Boolean = false,
        allowAuthCookies: Boolean = true,
        verifiedIssueAtMs: Long = 0L
    ) {
        if (rawCookieHeader.isNullOrBlank()) return
        val effectiveCookieHeader = if (allowAuthCookies) {
            rawCookieHeader
        } else {
            // When logged out, never allow stale/in-flight WebKit snapshots to resurrect `_t` / `_forum_session`
            // back into CookieSentinel (only non-auth cookies like `cf_clearance` may be synced).
            rawCookieHeader.split(";")
                .map { it.trim() }
                .filter { seg ->
                    val name = seg.substringBefore('=').trim().lowercase()
                    name.isNotEmpty() && name !in setOf("_t", "_forum_session", "authentication_data", "_rt")
                }
                .joinToString("; ")
                .ifBlank { return }
        }
        val normalizedDomain = domain.trim().lowercase().trimStart('.')
        val existingWinnerT = resolveWinningCookies(targetHost = normalizedDomain)["_t"]?.value
        val observedTValues = mutableListOf<String>()
        val observedCfValues = mutableListOf<String>()
        val presentCookies = LinkedHashMap<String, String>()
        effectiveCookieHeader.split(";").forEach { segment ->
            val trimmed = segment.trim()
            val eqIdx = trimmed.indexOf('=')
            if (eqIdx > 0) {
                val name = trimmed.substring(0, eqIdx).trim()
                val value = trimmed.substring(eqIdx + 1).trim()
                if (name.isNotEmpty()) {
                    presentCookies[name] = value
                    if (name == "_t" && value.isNotEmpty() && value != "demo_session_token") {
                        observedTValues += value
                    } else if (name == "cf_clearance" && value.isNotEmpty()) {
                        observedCfValues += value
                    }
                }
            }
        }
        // CookieManager returns a snapshot, not Set-Cookie instructions. An empty _t is
        // not proof of logout. Resolve duplicates before touching the store so a shadow
        // value can never be recorded as a previous, usable login during a rotation.
        val preferredT = existingWinnerT?.takeIf { it in observedTValues } ?: observedTValues.lastOrNull()
        if (preferredT == null) presentCookies.remove("_t") else presentCookies["_t"] = preferredT
        // Major 3: Capture existing cf_clearance BEFORE ingestRawCookieString overwrites updatedAtEpochMs to now.
        val existingCfBeforeIngest = resolveWinningCookies(targetHost = normalizedDomain)["cf_clearance"]
        ingestRawCookieString(
            presentCookies.entries.joinToString("; ") { "${it.key}=${it.value}" },
            domain = domain, hostOnly = false
        )
        // 通过 CfClearanceAuthority 仲裁多变体与已受挑战失效票据：锁定保护健康的 incumbent，并在验证完成时立即晋升新 cf_clearance
        if (observedCfValues.isNotEmpty()) {
            val winnerCf = CfClearanceAuthority.selectWinner(observedCfValues, verified = verified)
            if (winnerCf != null) {
                if (verified) {
                    NetworkPolicyEngine.backgroundChallengeTracker.reset()
                    NetworkPolicyEngine.clearVerifyAttentionAndSnooze()
                }
                // Major 3 / M1: Preserve original issue timestamp on routine (!verified) syncs AND on
                // verified_without_rotation passes supplying `verifiedIssueAtMs`, so 10.5h/11h aging stays accurate.
                val effectiveUpdatedAtMs = when {
                    verified && verifiedIssueAtMs > 0L -> verifiedIssueAtMs
                    !verified &&
                        existingCfBeforeIngest != null &&
                        existingCfBeforeIngest.value == winnerCf &&
                        existingCfBeforeIngest.updatedAtEpochMs > 0L -> existingCfBeforeIngest.updatedAtEpochMs
                    else -> System.currentTimeMillis()
                }
                removeCookieByName("cf_clearance", domain = domain)
                putCookie(
                    StoredCookieRecord(
                        key = CookieQuadrupleKey(
                            name = "cf_clearance",
                            domain = normalizedDomain,
                            path = "/",
                            hostOnly = false
                        ),
                        value = winnerCf,
                        updatedAtEpochMs = effectiveUpdatedAtMs
                    )
                )
                presentCookies["cf_clearance"] = winnerCf
            } else {
                removeCookieByName("cf_clearance", domain = domain)
                presentCookies.remove("cf_clearance")
            }
        }
        // 当完整浏览器快照携带有效 `_t` 会话时：
        // 1) 同步淘汰浏览器侧已过期的 Cloudflare 信任 Cookie，防止旧 cf_clearance 被持久化并在冷启动时回灌；
        // 2) 同步淘汰浏览器侧已被服务端单次消费并清除的瞬态运行时 Cookie `_rt`，彻底杜绝内存中残留“僵尸 `_rt`”。
        val tVal = presentCookies["_t"]
        if (!tVal.isNullOrBlank() && tVal != "demo_session_token") {
            if ("_rt" !in presentCookies) {
                removeCookieByName("_rt", domain = domain)
            }
            if (!verified) {
                for (cfName in cfTrustCookieNames) {
                    if (cfName !in presentCookies) {
                        removeCookieByName(cfName, domain = domain)
                        if (cfName == "cf_clearance") {
                            CfClearanceAuthority.clearIncumbent()
                        }
                    }
                }
            }
        }
        notifyIfAuthCookieChanged()
    }

    @Synchronized
    fun removeCookieByName(name: String, domain: String = "linux.do") {
        val cleanName = name.trim()
        if (cleanName.isEmpty()) return
        val normalizedDomain = domain.trim().lowercase().trimStart('.')
        val toRemove = store.keys.filter {
            it.name == cleanName && matchesDomain(it, normalizedDomain)
        }
        toRemove.forEach { store.remove(it) }
        notifyIfAuthCookieChanged()
    }

    /**
     * Purges ONLY Cloudflare clearance/challenge cookies for [domain], strictly preserving
     * Discourse login session cookies (`_t`, `_forum_session`, `authentication_data`).
     */
    fun purgeCfCookiesOnly(domain: String = "linux.do") {
        for (cfName in ManualForceRefreshPolicy.CF_PURGEABLE_COOKIE_NAMES) {
            removeCookieByName(cfName, domain = domain)
        }
    }

    fun ingestSetCookieHeader(
        rawSetCookie: String?,
        domain: String = "linux.do"
    ) {
        if (rawSetCookie.isNullOrBlank()) return
        val segments = rawSetCookie.split(';')
        val firstPair = segments.firstOrNull()?.trim().orEmpty()
        val eqIdx = firstPair.indexOf('=')
        if (eqIdx <= 0) return
        val name = firstPair.substring(0, eqIdx).trim()
        if (name.isEmpty()) return
        val value = firstPair.substring(eqIdx + 1).trim()
        var effectiveDomain = domain.trim().lowercase().trimStart('.')
        var hasExplicitDomain = false
        var isExpiredDeletion = value.isEmpty() || value.equals("deleted", ignoreCase = true)
        for (i in 1 until segments.size) {
            val attr = segments[i].trim()
            val attrEq = attr.indexOf('=')
            if (attrEq > 0) {
                val attrName = attr.substring(0, attrEq).trim().lowercase()
                val attrVal = attr.substring(attrEq + 1).trim().trim('"')
                when (attrName) {
                    "domain" -> if (attrVal.isNotEmpty()) {
                        effectiveDomain = attrVal.lowercase().trimStart('.')
                        hasExplicitDomain = true
                    }
                    "max-age" -> {
                        val maxAge = attrVal.toLongOrNull()
                        if (maxAge != null && maxAge <= 0L) {
                            isExpiredDeletion = true
                        }
                    }
                    "expires" -> {
                        if (attrVal.contains("1970")) {
                            isExpiredDeletion = true
                        }
                    }
                }
            }
        }
        if (isExpiredDeletion) {
            removeCookieByName(name, effectiveDomain)
            val fallbackDomain = domain.trim().lowercase().trimStart('.')
            if (effectiveDomain != fallbackDomain) {
                removeCookieByName(name, fallbackDomain)
            }
            return
        }
        val discourseHostOnlyNames = setOf("_t", "_forum_session", "_rt")
        val effectiveHostOnly = !hasExplicitDomain || name in discourseHostOnlyNames
        putCookie(
            StoredCookieRecord(
                key = CookieQuadrupleKey(
                    name = name,
                    domain = effectiveDomain,
                    path = "/",
                    hostOnly = effectiveHostOnly
                ),
                value = value,
                updatedAtEpochMs = System.currentTimeMillis()
            )
        )
    }

    suspend fun <T> withSingleFlightRefresh(block: suspend () -> T): T {
        return sessionRefreshMutex.withLock {
            block()
        }
    }

    @Synchronized
    fun clear() {
        store.clear()
        previousValidTToken = ""
        previousValidTGeneration = -1L
        lastObservedWinningT = ""
        CfClearanceAuthority.reset()
        notifyIfAuthCookieChanged()
    }

    @Synchronized
    fun clearAll() {
        store.clear()
        previousValidTToken = ""
        previousValidTGeneration = -1L
        lastObservedWinningT = ""
        CfClearanceAuthority.reset()
        notifyIfAuthCookieChanged()
    }

    /**
     * 退出账号时仅清除 Discourse 会话 Cookie（`_t`、`_forum_session`），保留 Cloudflare 信任凭证（`cf_clearance`、`__cf_bm`、`_cfuvid`）以避免下次登录重新触发 Turnstile 验证
     */
    @Synchronized
    fun clearAuthCookiesOnly() {
        previousValidTToken = ""
        previousValidTGeneration = -1L
        lastObservedWinningT = ""
        val keysToRemove = store.keys.filter { it.name !in cfTrustCookieNames }
        keysToRemove.forEach { store.remove(it) }
        notifyIfAuthCookieChanged()
    }
}

internal fun ingestSetCookieHeader(rawSetCookie: String, domain: String = "linux.do") {
    CookieSentinel.ingestSetCookieHeader(rawSetCookie, domain)
}

/**
 * Pure, unit-testable policy helpers for Android's visible verification / login WebView engine:
 * - Navigation allowlist: never block subframes (Cloudflare Turnstile uses about:blank / blob: / about:srcdoc iframes).
 * - Entry target resolution: always open a real Discourse page (`verifyPageUrl` or `https://linux.do/`), never `/challenge`.
 * - `cf_clearance` duplicate/challenged hygiene: detect shadowed/stale variants via `CookieManagerCompat.getCookieInfo`
 *   and build exact expiry specs for `cf_clearance` ONLY (never touching `_t`, `_forum_session`, `__cf_bm`, or `_cfuvid`).
 * - Navigation-epoch completion gate: track main-frame HTTP/challenge errors by epoch rather than brittle exact URL equality.
 */
