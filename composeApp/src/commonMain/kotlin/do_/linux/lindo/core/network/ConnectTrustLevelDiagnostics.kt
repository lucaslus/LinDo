// @contract
// Owned state:    none (LinuxDoRepository extension functions; state/locks remain on LinuxDoRepository)
// Inputs/Events:  fetchConnectTrustLevelReport, fetchConnectTrustLevelReportInternal
// Forbidden:      changing lock/mutex acquisition order or introducing shadow state
// Log tag:        [net.connect_report]
// Targeted test:  scripts/fast-verify.sh --compose-only

// DO NOT ADD LOGIC: LinuxDoRepository forwarding shell; models/session/cf split to core/{cf,session,discourse}/*.kt.
package do_.linux.lindo.core.network

import do_.linux.lindo.core.network.LinuxDoRepository.ConnectRequest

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


suspend fun LinuxDoRepository.fetchConnectTrustLevelReportImpl(
    allowInteractiveEscalation: Boolean = false
): ConnectTrustLevelReport = withContext(Dispatchers.IO) {
    if (!UserApiKeyAuthManager.isAuthorized()) return@withContext ConnectStatsParser.buildSessionBaselineReport(0, 0)
    val key = ConnectRequest(UserApiKeyAuthManager.sessionGeneration, UserApiKeyAuthManager.currentUser?.username, allowInteractiveEscalation)
    val result = kotlinx.coroutines.CompletableDeferred<ConnectTrustLevelReport>()
    connectRequests.putIfAbsent(key, result)?.let { return@withContext it.await() }
    try {
        val report = fetchConnectTrustLevelReportInternal(key)
        if (UserApiKeyAuthManager.sessionGeneration != key.generation) throw CancellationException("Connect account changed")
        result.complete(report)
        report
    } catch (error: Throwable) {
        result.completeExceptionally(error)
        throw error
    } finally {
        connectRequests.remove(key, result)
    }
}

internal suspend fun LinuxDoRepository.fetchConnectTrustLevelReportInternalImpl(request: ConnectRequest): ConnectTrustLevelReport {
    val initialUsername = request.username?.trim().orEmpty()

    suspend fun parseAndCacheLiveHtml(html: String): ConnectTrustLevelReport? {
        if (html.isBlank() || looksLikeCloudflareChallenge(html)) return null
        val parsed = ConnectStatsParser.parseConnectHtml(html) ?: run {
            val level = ConnectStatsParser.promotionLevel(html) ?: return null
            if (initialUsername.isBlank()) return null
            val url = "https://linux.do/u/${encodeUrlSegment(initialUsername)}/summary.json"
            val summary = readApiObject(executeHttp(url, preserveFailure = true))["user_summary"] as? JsonObject ?: return null
            fun count(field: String) = (summary[field] as? JsonPrimitive)?.intOrNull?.takeIf { it >= 0 }
            val baseline = do_.linux.lindo.core.connect.ConnectProfileBaselineSummary(
                trustLevel = level,
                daysVisited = count("days_visited") ?: return null,
                topicsEntered = count("topics_entered") ?: return null,
                postsReadCount = count("posts_read_count") ?: return null,
                postCount = count("post_count") ?: return null,
                likesGiven = count("likes_given") ?: return null,
                likesReceived = count("likes_received") ?: return null,
                timeReadSeconds = count("time_read") ?: return null
            )
            ConnectStatsParser.parseConnectHtml(html, baseline) ?: return null
        }
        if (UserApiKeyAuthManager.sessionGeneration == request.generation) {
            do_.linux.lindo.core.connect.ConnectReportCache.put(initialUsername, parsed)
        }
        return parsed
    }

    val topLevelConnectFetcher = UserApiKeyAuthManager.webViewConnectHtmlFetcher
    val browserExec = UserApiKeyAuthManager.webViewHttpExecutor
    if (topLevelConnectFetcher != null) {
        try {
            val html = topLevelConnectFetcher(request.interactive)
            if (!html.isNullOrBlank()) {
                parseAndCacheLiveHtml(html)?.let { return it }
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Throwable) {
        }
    } else if (browserExec != null) {
        try {
            val res = browserExec(
                "https://connect.linux.do/",
                "GET",
                null,
                mapOf("Accept" to "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8")
            )
            if (res != null && res.first in 200..299) {
                parseAndCacheLiveHtml(res.second)?.let { return it }
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Throwable) {
        }
    }

    if (browserExec == null && topLevelConnectFetcher == null && !UserApiKeyAuthManager.requireBrowserTransportOnly) {
        try {
            val allowedHosts = setOf("connect.linux.do", "linux.do")
            val redirectStatuses = setOf(301, 302, 303, 307, 308)
            var currentUri = java.net.URI("https://connect.linux.do/")
            var clickedLogin = false
            var clickedApprove = false
            for (hop in 0..8) {
                val scheme = currentUri.scheme?.lowercase().orEmpty()
                val currentHost = currentUri.host?.lowercase().orEmpty()
                if (scheme != "https" || currentHost !in allowedHosts) break
                val cookieHeader = CookieSentinel.buildCookieHeader(targetHost = currentHost)
                val response = connectOAuthClient.get(currentUri.toString()) {
                    header("Accept", "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8")
                    UserApiKeyAuthManager.customUserAgent?.takeIf { it.isNotBlank() }?.let {
                        header("User-Agent", it)
                    }
                    if (cookieHeader.isNotEmpty()) {
                        header("Cookie", cookieHeader)
                    }
                }
                response.headers.getAll("Set-Cookie")?.forEach { setCookie ->
                    ingestSetCookieHeader(setCookie, domain = currentHost)
                }
                val status = response.status.value
                if (status in redirectStatuses) {
                    val location = response.headers["Location"]?.trim()?.takeIf { it.isNotEmpty() } ?: break
                    currentUri = runCatching { currentUri.resolve(location) }.getOrNull() ?: break
                    continue
                }
                if (status in 200..299) {
                    val html = response.bodyAsText()
                    if (!looksLikeCloudflareChallenge(html)) {
                        parseAndCacheLiveHtml(html)?.let { return it }
                        val doc = runCatching { org.jsoup.Jsoup.parse(html) }.getOrNull()
                        val approveHref = if (!clickedApprove) {
                            doc?.selectFirst("""a[href*="/oauth2/approve/"]""")?.attr("href")?.trim()?.takeIf { it.isNotEmpty() }
                        } else null
                        if (approveHref != null) {
                            clickedApprove = true
                            currentUri = runCatching { currentUri.resolve(approveHref) }.getOrNull() ?: break
                            continue
                        }
                        val loginHref = if (!clickedLogin && currentHost == "connect.linux.do") {
                            doc?.selectFirst("""a[href*="/login"], a[href*="/oauth"], a[href*="/auth"], a[href*="/oidc"]""")
                                ?.attr("href")?.trim()?.takeIf { it.isNotEmpty() }
                        } else null
                        if (loginHref != null) {
                            clickedLogin = true
                            currentUri = runCatching { currentUri.resolve(loginHref) }.getOrNull() ?: break
                            continue
                        }
                    }
                }
                break
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Throwable) {
        }
    }

    // 若当前账号已有缓存的 Connect 真实周期数据，优先以已知 username 直接零网络请求命中返回，避免在 429/风控波动时再连发 3 个 Profile 请求
    val knownUsername = initialUsername.ifBlank {
        UserApiKeyAuthManager.currentUser?.username?.trim()
            ?: UserApiKeyAuthManager.fullProfileCache?.username?.trim().orEmpty()
    }
    if (knownUsername.isNotBlank()) {
        do_.linux.lindo.core.connect.ConnectReportCache.get(knownUsername)?.let { cachedLive ->
            return cachedLive
        }
    }

    // The Connect document was unavailable or the user left the consent page.
    // Community lifetime totals are a separate dataset from the Connect report.
    if (topLevelConnectFetcher != null) return ConnectStatsParser.buildSessionBaselineReport(0, 0)

    val realProfile = try {
        fetchCurrentUserProfile() ?: UserApiKeyAuthManager.fullProfileCache
    } catch (cancelled: CancellationException) {
        throw cancelled
    } catch (_: Exception) {
        UserApiKeyAuthManager.fullProfileCache
    }
    val effectiveUsername = knownUsername.ifBlank {
        realProfile?.username?.trim().orEmpty()
    }
    if (effectiveUsername.isNotBlank() && effectiveUsername != knownUsername) {
        do_.linux.lindo.core.connect.ConnectReportCache.get(effectiveUsername)?.let { cachedLive ->
            return cachedLive
        }
    }

    if (realProfile != null) {
        return ConnectStatsParser.buildRealProfileConnectReport(
            username = realProfile.username,
            trustLevel = realProfile.trustLevel ?: 1,
            daysVisited = realProfile.daysVisited,
            topicsEntered = realProfile.topicsEntered,
            postsReadCount = realProfile.postsReadCount,
            topicCount = realProfile.topicCount,
            postCount = realProfile.postCount,
            likesGiven = realProfile.likesGiven,
            likesReceived = realProfile.likesReceived,
            timeReadSeconds = realProfile.timeReadSeconds
        )
    }

    return ConnectStatsParser.buildSessionBaselineReport(
        sessionTopicsEntered = ScreenTrackEngine.sessionTopicsEntered,
        sessionPostsRead = ScreenTrackEngine.sessionPostsRead
    )
}


