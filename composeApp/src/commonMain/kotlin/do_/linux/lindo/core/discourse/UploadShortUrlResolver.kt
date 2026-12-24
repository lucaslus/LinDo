// @contract
// Owned state:    none (LinuxDoRepository extension functions; state/locks remain on LinuxDoRepository)
// Inputs/Events:  getCachedImagePayload, putCachedImagePayload, normalizeShortUploadKey, resolveUploadShortUrlSingleFlight, fetchLinuxDoBinarySingleFlight
// Forbidden:      changing lock/mutex acquisition order or introducing shadow state
// Log tag:        [discourse.upload_short_url]
// Targeted test:  scripts/fast-verify.sh --compose-only

// DO NOT ADD LOGIC: LinuxDoRepository forwarding shell; models/session/cf split to core/{cf,session,discourse}/*.kt.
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


internal fun LinuxDoRepository.getCachedImagePayloadImpl(url: String): UserApiKeyAuthManager.BinaryHttpPayload? = synchronized(imageByteCache) {
    imageByteCache[url]
}

internal fun LinuxDoRepository.putCachedImagePayloadImpl(url: String, payload: UserApiKeyAuthManager.BinaryHttpPayload) {
    val itemBytes = payload.bytes.size
    if (itemBytes <= 0 || itemBytes > MAX_IMAGE_CACHE_SINGLE_BYTES) return
    synchronized(imageByteCache) {
        val previous = imageByteCache.put(url, payload)
        if (previous != null) {
            imageByteCacheTotalBytes = (imageByteCacheTotalBytes - previous.bytes.size).coerceAtLeast(0L)
        }
        imageByteCacheTotalBytes += itemBytes
        val iter = imageByteCache.entries.iterator()
        while (iter.hasNext() && (imageByteCache.size > MAX_IMAGE_CACHE_ENTRIES || imageByteCacheTotalBytes > MAX_IMAGE_CACHE_TOTAL_BYTES)) {
            val eldest = iter.next()
            imageByteCacheTotalBytes = (imageByteCacheTotalBytes - eldest.value.bytes.size).coerceAtLeast(0L)
            iter.remove()
        }
    }
}

internal val uploadShortUrlCache = java.util.concurrent.ConcurrentHashMap<String, String>()
internal val inFlightShortUrlLookups =
    java.util.concurrent.ConcurrentHashMap<String, kotlinx.coroutines.Deferred<String?>>()
internal val shortUploadPathRegex = Regex(
    """^https?://(?:www\.)?linux\.do/uploads/short-url/([A-Za-z0-9_.-]+)(?:[?#].*)?$""",
    RegexOption.IGNORE_CASE
)

internal fun LinuxDoRepository.normalizeShortUploadKeyImpl(rawUrl: String): String? =
    LindoDiscourseClient.normalizeShortUploadKey(rawUrl)

internal suspend fun LinuxDoRepository.resolveUploadShortUrlSingleFlightImpl(
    shortKey: String,
    bypassCache: Boolean = false
): String? {
    if (bypassCache) {
        uploadShortUrlCache.remove(shortKey)
    } else {
        uploadShortUrlCache[shortKey]?.let { return it }
    }
    if (!UserApiKeyAuthManager.isAuthorized() ||
        (!UserApiKeyAuthManager.hasValidWebSessionCookie() && UserApiKeyAuthManager.getApiKey().isNullOrBlank()) ||
        shouldPauseBackgroundSideTraffic() ||
        isRateLimitedNow() ||
        isAuthFailureCooldownActive() ||
        uncertainSession.get()?.active() == true
    ) {
        return null
    }
    val expectedGen = UserApiKeyAuthManager.sessionGeneration
    val deferred = inFlightShortUrlLookups.computeIfAbsent(shortKey) {
        binaryFetchScope.async {
            try {
                val res = try {
                    callDiscourse(
                        "fetch_upload_short_urls",
                        buildJsonObject {
                            put("shortUrls", buildJsonArray { add(JsonPrimitive(shortKey)) })
                            put("background", true)
                        }
                    ).getOrNull() as? JsonObject
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (_: Exception) {
                    null
                }
                val resolvedObj = res?.get("resolved") as? JsonObject ?: return@async null
                var resolvedForCaller: String? = null
                resolvedObj.forEach { (sUrl, targetEl) ->
                    val rawTarget = targetEl.jsonPrimitive.contentOrNull?.trim().orEmpty()
                    val fullUrl = do_.linux.lindo.core.site.LinuxDoSiteRules.resolveUrl(rawTarget)
                    if (fullUrl.isNotEmpty() && UserApiKeyAuthManager.sessionGeneration == expectedGen) {
                        putBounded(uploadShortUrlCache, sUrl, fullUrl, maxEntries = 400)
                        if (sUrl == shortKey) resolvedForCaller = fullUrl
                    }
                }
                resolvedForCaller
            } finally {
                inFlightShortUrlLookups.remove(shortKey)
            }
        }
    }
    return deferred.await()
}

internal suspend fun LinuxDoRepository.fetchLinuxDoBinarySingleFlightImpl(
    cleanUrl: String,
    fetcher: suspend (String) -> UserApiKeyAuthManager.BinaryHttpPayload?
): UserApiKeyAuthManager.BinaryHttpPayload? {
    getCachedImagePayload(cleanUrl)?.let { return it }
    val deferred = inFlightBinaryFetches.computeIfAbsent(cleanUrl) {
        binaryFetchScope.async {
            try {
                val result = fetcher(cleanUrl)
                if (result != null && result.status in 200..299 && result.bytes.isNotEmpty()) {
                    putCachedImagePayload(cleanUrl, result)
                }
                result
            } finally {
                inFlightBinaryFetches.remove(cleanUrl)
            }
        }
    }
    return deferred.await()
}
