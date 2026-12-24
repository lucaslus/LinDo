// @contract
// Owned state:    none (LinuxDoRepository extension functions; state/locks remain on LinuxDoRepository)
// Inputs/Events:  getCachedImagePayload, putCachedImagePayload, normalizeShortUploadKey, resolveUploadShortUrlSingleFlight, fetchLinuxDoBinarySingleFlight
// Forbidden:      changing lock/mutex acquisition order or introducing shadow state
// Log tag:        [discourse.upload_short_url]
// Targeted test:  scripts/fast-verify.sh --compose-only

// DO NOT ADD LOGIC: LinuxDoRepository forwarding shell; models/session/cf split to core/{cf,session,discourse}/*.kt.
package do_.linux.lindo.core.network

import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import do_.linux.lindo.core.site.LinuxDoSiteRules
import io.ktor.client.request.get
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.async
import kotlinx.serialization.json.*
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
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
