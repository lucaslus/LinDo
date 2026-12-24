// @contract
// Owned state:    none (LinuxDoRepository extension functions; state/locks remain on LinuxDoRepository)
// Inputs/Events:  cacheUserAvatar, cacheUserVisualMeta, getCachedUserAvatar, resolveUserAvatarTemplate, resolveNotificationActor, fetchTopicExcerpt, formatRelativeTime
// Forbidden:      changing lock/mutex acquisition order or introducing shadow state
// Log tag:        [cache.avatar_excerpt]
// Targeted test:  scripts/fast-verify.sh --compose-only

// DO NOT ADD LOGIC: LinuxDoRepository forwarding shell; models/session/cf split to core/{cf,session,discourse}/*.kt.
package do_.linux.lindo.core.network

import do_.linux.lindo.core.network.LinuxDoRepository.DetachedSessionGenerationContext

import do_.linux.lindo.core.network.LinuxDoRepository.UserVisualMeta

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


internal fun LinuxDoRepository.clearAvatarAndActorCachesForTestImpl() {
    inFlightAvatarJobs.values.forEach { it.cancel() }
    inFlightAvatarJobs.clear()
    synchronized(noAvatarUntil) { noAvatarUntil.clear() }
    userAvatarCache.clear()
    userVisualCache.clear()
    topicOpCache.clear()
    postAuthorCache.clear()
    rateLimitEpoch.incrementAndGet()
    rateLimitedUntilMs.set(0L)
    serverWaitDeadline.value = 0L
}

fun LinuxDoRepository.cacheUserAvatarImpl(username: String?, avatarTemplate: String?) {
    val systemActor = LinDoCommonCopy.SYSTEM_ACTOR.text
    val cleanName = username?.trim()?.removePrefix("@")?.lowercase()?.takeIf {
        it.isNotEmpty() && it != systemActor && it != "linuxdo" && !consolidatedCountExtractRegex.matches(it)
    } ?: return
    val cleanTpl = avatarTemplate?.trim()?.takeIf { it.isNotEmpty() } ?: return
    putBounded(userAvatarCache, cleanName, cleanTpl)
    val prev = userVisualCache[cleanName]
    if (prev == null || prev.avatarTemplate != cleanTpl) {
        putBounded(userVisualCache, cleanName, (prev ?: UserVisualMeta()).copy(avatarTemplate = cleanTpl))
    }
}

fun LinuxDoRepository.cacheUserVisualMetaImpl(
    username: String?,
    avatarTemplate: String? = null,
    animatedAvatar: String? = null,
    primaryGroupName: String? = null,
    flair: FlairInfo = FlairInfo()
) {
    val systemActor = LinDoCommonCopy.SYSTEM_ACTOR.text
    val cleanName = username?.trim()?.removePrefix("@")?.lowercase()?.takeIf {
        it.isNotEmpty() && it != systemActor && it != "linuxdo" && !consolidatedCountExtractRegex.matches(it)
    } ?: return
    val cleanTpl = avatarTemplate?.trim()?.takeIf { it.isNotEmpty() }
    if (cleanTpl != null) {
        putBounded(userAvatarCache, cleanName, cleanTpl)
    }
    val prev = userVisualCache[cleanName]
    val merged = UserVisualMeta(
        avatarTemplate = cleanTpl ?: prev?.avatarTemplate.orEmpty(),
        animatedAvatar = animatedAvatar?.trim()?.takeIf { it.isNotEmpty() } ?: prev?.animatedAvatar,
        primaryGroupName = primaryGroupName?.trim()?.takeIf { it.isNotEmpty() } ?: prev?.primaryGroupName,
        flair = if (flair.hasFlair) flair else (prev?.flair ?: FlairInfo())
    )
    if (merged.avatarTemplate.isNotEmpty() || merged.animatedAvatar != null || merged.primaryGroupName != null || merged.flair.hasFlair) {
        putBounded(userVisualCache, cleanName, merged)
    }
}

internal fun LinuxDoRepository.cacheTopicUserVisualsImpl(user: TopicUser) {
    cacheUserVisualMeta(
        username = user.username,
        avatarTemplate = user.avatarTemplate,
        animatedAvatar = user.animatedAvatar,
        primaryGroupName = user.primaryGroupName,
        flair = user.flair
    )
}

fun LinuxDoRepository.getCachedUserAvatarImpl(username: String): String? {
    val key = username.trim().removePrefix("@").lowercase().takeIf { it.isNotEmpty() } ?: return null
    return userAvatarCache[key]?.takeIf { it.isNotBlank() }
}

fun LinuxDoRepository.getCachedUserVisualMetaImpl(username: String): UserVisualMeta? {
    val key = username.trim().removePrefix("@").lowercase().takeIf { it.isNotEmpty() } ?: return null
    return userVisualCache[key]
}

suspend fun LinuxDoRepository.resolveUserAvatarTemplateImpl(username: String): String? = withContext(Dispatchers.IO) {
    val systemActor = LinDoCommonCopy.SYSTEM_ACTOR.text
    val clean = username.trim().removePrefix("@").takeIf {
        it.isNotEmpty() && it != systemActor && it != "linuxdo" && !consolidatedCountExtractRegex.matches(it)
    } ?: return@withContext null
    getCachedUserAvatar(clean)?.let { return@withContext it }
    val callerGen = UserApiKeyAuthManager.sessionGeneration
    val key = "$callerGen:${clean.lowercase()}"
    if (synchronized(noAvatarUntil) { (noAvatarUntil[key] ?: Long.MIN_VALUE) > System.nanoTime() }) {
        return@withContext null
    }
    // Start only after winning the map slot. A losing job must not remove the leader.
    val deferred = excerptPrefetchScope.async(DetachedSessionGenerationContext(callerGen),
        start = kotlinx.coroutines.CoroutineStart.LAZY) {
        avatarResolveSemaphore.withPermit {
            getCachedUserAvatar(clean)?.let { return@withPermit it }
            if (shouldPauseBackgroundSideTraffic()) return@withPermit null
            val cooldownRemain = (rateLimitedUntilMs.get() - System.currentTimeMillis()).coerceAtMost(3_000L)
            if (cooldownRemain > 0L) {
                kotlinx.coroutines.delay(cooldownRemain)
            }
            if (shouldPauseBackgroundSideTraffic()) return@withPermit null
            val cardData = callDiscourse(
                "fetch_user_card",
                buildJsonObject {
                    put("username", clean)
                    put("fallbackToProfileOnError", true)
                    put("background", true)
                }
            ).getOrNull() as? JsonObject
            if (cardData != null) {
                val tpl = cardData["avatarTemplate"]?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotBlank() }
                val anim = cardData["animatedAvatar"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotBlank() }
                val group = cardData["primaryGroupName"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotBlank() }
                val flObj = cardData["flair"] as? JsonObject
                val fl = FlairInfo(
                    url = flObj?.get("url")?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull,
                    name = flObj?.get("name")?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull,
                    bgColorHex = flObj?.get("bgColorHex")?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull,
                    fgColorHex = flObj?.get("fgColorHex")?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull,
                    groupId = flObj?.get("groupId")?.takeUnless { it is JsonNull }?.jsonPrimitive?.intOrNull
                )
                val rawRoot = cardData["rawRoot"] as? JsonObject
                val uObj = (rawRoot?.get("user") as? JsonObject) ?: rawRoot
                val returnedUsername = uObj?.get("username")?.jsonPrimitive?.contentOrNull
                if (tpl == null && rawRoot?.get("errors") == null &&
                    (returnedUsername == null || returnedUsername.equals(clean, true)) &&
                    callerGen == UserApiKeyAuthManager.sessionGeneration
                ) synchronized(noAvatarUntil) { noAvatarUntil[key] = System.nanoTime() + SHORT_SNAPSHOT_NS }
                if (!tpl.isNullOrBlank() || anim != null || group != null || fl.hasFlair) {
                    cacheUserVisualMeta(clean, tpl, anim, group, fl)
                }
                if (!tpl.isNullOrBlank()) {
                    return@withPermit tpl
                }
            }
            null
        }
    }
    val prev = inFlightAvatarJobs.putIfAbsent(key, deferred)
    if (prev != null) {
        deferred.cancel()
        return@withContext prev.await()
    }
    deferred.invokeOnCompletion { inFlightAvatarJobs.remove(key, deferred) }
    deferred.await()
}

/**
 * 补全被 Discourse `discourse-follow` 插件合并覆盖了 `display_username`（如 `"2 个回复"`）且缺失 `acting_user` 的话题/关注通知作者信息。
 */
suspend fun LinuxDoRepository.resolveNotificationActorImpl(item: UserNotificationItem): TopicUser? = withContext(Dispatchers.IO) {
    if (item.actorUsername != null) return@withContext null
    val kind = item.kind
    if (!kind.needsPostAuthorLookup) return@withContext null
    if (item.originalPostId <= 0 && item.topicId <= 0) return@withContext null
    val isFirstPostKind = kind == DiscourseNotificationKind.WATCHING_FIRST_POST ||
        kind == DiscourseNotificationKind.PLUGIN_FOLLOW_TOPIC

    if (item.originalPostId > 0) {
        postAuthorCache[item.originalPostId]?.let { return@withContext it }
    }
    if (item.topicId > 0 && (isFirstPostKind || item.postNumber <= 1)) {
        topicOpCache[item.topicId]?.let { return@withContext it }
    }

    val jobKey = if (item.originalPostId > 0) {
        "post:${item.originalPostId}"
    } else {
        "topic:${item.topicId}:${item.postNumber.coerceAtLeast(1)}"
    }
    inFlightNotificationActorJobs[jobKey]?.let { existing ->
        if (existing.isActive || existing.isCompleted) return@withContext existing.await()
    }
    val callerGen = UserApiKeyAuthManager.sessionGeneration
    val deferred = excerptPrefetchScope.async(DetachedSessionGenerationContext(callerGen)) {
        try {
            avatarResolveSemaphore.withPermit {
                if (item.originalPostId > 0) {
                    postAuthorCache[item.originalPostId]?.let { return@withPermit it }
                }
                if (item.topicId > 0 && (isFirstPostKind || item.postNumber <= 1)) {
                    topicOpCache[item.topicId]?.let { return@withPermit it }
                }
                if (shouldPauseBackgroundSideTraffic()) return@withPermit null
                val cooldownRemain = (rateLimitedUntilMs.get() - System.currentTimeMillis()).coerceAtMost(3_000L)
                if (cooldownRemain > 0L) {
                    kotlinx.coroutines.delay(cooldownRemain)
                }
                if (shouldPauseBackgroundSideTraffic()) return@withPermit null
                if (item.originalPostId > 0) {
                    val pData = callDiscourse(
                        "fetch_post_by_id",
                        buildJsonObject {
                            put("postId", item.originalPostId)
                            put("background", true)
                        }
                    ).getOrNull() as? JsonObject
                    val pObj = pData?.get("post") as? JsonObject
                    if (pObj != null) {
                        mapDiscoursePostItem(pObj = pObj, fallbackIdx = 0, topicId = item.topicId)
                        val resolved = postAuthorCache[item.originalPostId]
                        if (resolved != null && resolved.username.isNotBlank() && !resolved.username.startsWith("user_")) {
                            if (isFirstPostKind && item.topicId > 0) {
                                putBounded(topicOpCache, item.topicId, resolved)
                            }
                            return@withPermit resolved
                        }
                    }
                }

                if (item.topicId > 0) {
                    val targetFloor = if (isFirstPostKind) 1 else item.postNumber.coerceAtLeast(1)
                    val tData = callDiscourse(
                        "fetch_post_by_number",
                        buildJsonObject {
                            put("topicId", item.topicId)
                            put("postNumber", targetFloor)
                            put("background", true)
                        }
                    ).getOrNull() as? JsonObject
                    val pObj = tData?.get("post") as? JsonObject
                    if (pObj != null) {
                        val parsed = mapDiscoursePostItem(pObj = pObj, fallbackIdx = 0, topicId = item.topicId)
                        val resolved = parsed?.let { postAuthorCache[it.id] }
                        if (resolved != null) return@withPermit resolved
                    }
                }
                null
            }
        } finally {
            inFlightNotificationActorJobs.remove(jobKey)
        }
    }
    val prev = inFlightNotificationActorJobs.putIfAbsent(jobKey, deferred)
    if (prev != null && (prev.isActive || prev.isCompleted)) {
        deferred.cancel()
        return@withContext prev.await()
    }
    deferred.await()
}

internal val topicExcerptCache = java.util.concurrent.ConcurrentHashMap<Int, String>()
internal val topicBookmarkIdCache = java.util.concurrent.ConcurrentHashMap<Int, Int>()
internal val inFlightExcerptJobs = java.util.concurrent.ConcurrentHashMap<Int, Deferred<String?>>()
internal val excerptPrefetchJob = SupervisorJob()
internal val excerptPrefetchScope = CoroutineScope(excerptPrefetchJob + Dispatchers.IO)
// 限制后台摘要补全最大并发为 2（原为 8），彻底杜绝首屏瞬间突发 18+ 请求打满 WebView 连接池并触发 Linux.do 429 限流
internal val excerptFetchSemaphore = Semaphore(2)

fun LinuxDoRepository.hasCachedTopicExcerptImpl(topicId: Int): Boolean =
    topicId > 0 && topicExcerptCache.containsKey(topicId)

fun LinuxDoRepository.getCachedTopicExcerptImpl(topicId: Int): String? =
    topicExcerptCache[topicId]?.takeIf { it.isNotBlank() }

fun LinuxDoRepository.cacheTopicExcerptImpl(topicId: Int, excerpt: String) {
    if (topicId > 0) {
        putBounded(topicExcerptCache, topicId, excerpt.trim(), maxEntries = 600)
    }
}

/**
 * 首屏轻量预水合（仅对首屏前 4 条缺失摘要的非置顶话题做有界 240ms 预热，其余条目随列表滚动按需防抖加载），
 * 避免一次性发起 18 条后台请求导致点击帖子时触发 HTTP 429（「请求太频繁，请稍后再试」）。
 */
internal suspend fun LinuxDoRepository.hydrateFirstScreenExcerptsAndPrefetchRestImpl(topics: List<TopicSummary>): List<TopicSummary> {
    if (isRateLimitedNow() || shouldPauseBackgroundSideTraffic() || UserApiKeyAuthManager.uiCompactFeed) return topics
    val missingTopics = topics.filter { !it.pinned && it.id > 0 && it.excerpt.isNullOrBlank() && !topicExcerptCache.containsKey(it.id) }
    if (missingTopics.isEmpty()) return topics

    val firstScreenIds = missingTopics.take(4).map { it.id }
    firstScreenIds.forEach { tid -> startExcerptFetchAsync(tid) }

    withTimeoutOrNull(240L) {
        firstScreenIds.mapNotNull { inFlightExcerptJobs[it] }.awaitAll()
    }

    return topics.map { topic ->
        if (!topic.excerpt.isNullOrBlank()) {
            topic
        } else {
            val hydrated = getCachedTopicExcerpt(topic.id)
            if (!hydrated.isNullOrBlank()) topic.copy(excerpt = hydrated) else topic
        }
    }
}

internal fun LinuxDoRepository.startExcerptFetchAsyncImpl(topicId: Int): Deferred<String?> {
    inFlightExcerptJobs[topicId]?.let { existing ->
        if (existing.isActive || existing.isCompleted) return existing
    }
    val callerGen = UserApiKeyAuthManager.sessionGeneration
    val created = excerptPrefetchScope.async(DetachedSessionGenerationContext(callerGen)) {
        try {
            performTopicExcerptFetch(topicId)
        } finally {
            inFlightExcerptJobs.remove(topicId)
        }
    }
    val prev = inFlightExcerptJobs.putIfAbsent(topicId, created)
    if (prev != null && (prev.isActive || prev.isCompleted)) {
        created.cancel()
        return prev
    }
    return created
}

internal fun LinuxDoRepository.extractPlainExcerptFromHtmlImpl(cookedHtml: String?): String {
    val raw = cookedHtml?.trim().orEmpty()
    if (raw.isEmpty()) return ""
    val hasContentImage = raw.contains("<img", ignoreCase = true) &&
        !Regex("<img[^>]*class\\s*=\\s*[\"'][^\"']*(?:emoji|avatar)[^\"']*[\"']", RegexOption.IGNORE_CASE).containsMatchIn(raw)
    val cleanedHtml = raw
        .replace(Regex("<aside[\\s\\S]*?</aside>", RegexOption.IGNORE_CASE), " ")
        .replace(Regex("<div[^>]*class\\s*=\\s*[\"'][^\"']*meta[^\"']*[\"'][\\s\\S]*?</div>", RegexOption.IGNORE_CASE), " ")
    val stripped = decodeDiscourseHtmlSnippet(cleanedHtml)
    return when {
        stripped.isNotEmpty() -> if (stripped.length > 160) stripped.take(160) + "..." else stripped
        hasContentImage -> LinDoNetworkCopy.IMAGE_BRACKET_PLACEHOLDER.text
        else -> ""
    }
}

/**
 * 按需静默补全话题一楼纯文本摘要：
 * 仅请求轻量级单帖接口 `/posts/by_number/{topicId}/1.json`（仅约 2KB，天然不计入阅读），
 * 若遇前台点击导航或 429 冷却期自动退让，且绝不回退请求重型 `/t/{topicId}.json` 接口。
 */
suspend fun LinuxDoRepository.fetchTopicExcerptImpl(topicId: Int): String? = withContext(Dispatchers.IO) {
    if (topicId <= 0) return@withContext null
    topicExcerptCache[topicId]?.let { cached ->
        return@withContext cached.takeIf { it.isNotBlank() }
    }
    if (isRateLimitedNow() || shouldPauseBackgroundSideTraffic()) return@withContext null
    startExcerptFetchAsync(topicId).await()
}

internal suspend fun LinuxDoRepository.performTopicExcerptFetchImpl(topicId: Int): String? {
    topicExcerptCache[topicId]?.let { cached ->
        return cached.takeIf { it.isNotBlank() }
    }
    if (isRateLimitedNow() || shouldPauseBackgroundSideTraffic()) return null
    return excerptFetchSemaphore.withPermit {
        topicExcerptCache[topicId]?.let { cached ->
            return@withPermit cached.takeIf { it.isNotBlank() }
        }
        if (isRateLimitedNow() || shouldPauseBackgroundSideTraffic()) return@withPermit null
        if (isForegroundPriorityActive()) {
            kotlinx.coroutines.delay(320L)
            if (isRateLimitedNow() || shouldPauseBackgroundSideTraffic()) return@withPermit null
        }
        val bgHeaders = mapOf("Discourse-Background" to "true")
        val fastUrl = "https://linux.do/posts/by_number/" + topicId.toString() + "/1.json"
        val fastRes = executeHttp(url = fastUrl, method = "GET", extraHeaders = bgHeaders, preserveFailure = true)
        val statusCode = fastRes?.first ?: 0
        val fastBody = fastRes?.second
        if (fastBody != null && looksLikeCloudflareChallenge(fastBody)) {
            // executeHttp 已统一上报 noteBackgroundChallenge，此处直接返回避免单次摘要请求重复计次
            return@withPermit null
        }
        // executeHttp already applied background backoff. Do not turn a
        // local pause or a preview's 429 into a new foreground cooldown.
        if (statusCode == 429) return@withPermit null
        if (statusCode in 200..299 && fastBody != null && fastBody.trimStart().startsWith("{")) {
            val fastExtracted = runCatching {
                val root = json.parseToJsonElement(fastBody).jsonObject
                val cooked = root["cooked"]?.jsonPrimitive?.contentOrNull
                extractPlainExcerptFromHtml(cooked)
            }.getOrDefault("")
            putBounded(topicExcerptCache, topicId, fastExtracted, maxEntries = 600)
            kotlinx.coroutines.delay(80L)
            return@withPermit fastExtracted.takeIf { it.isNotBlank() }
        }
        if (statusCode in listOf(403, 404, 410)) {
            putBounded(topicExcerptCache, topicId, "", maxEntries = 600)
        }
        kotlinx.coroutines.delay(80L)
        null
    }
}

internal fun LinuxDoRepository.formatRelativeTimeImpl(isoString: String?): String {
    val raw = isoString?.trim().orEmpty()
    if (raw.isEmpty()) return ""
    return try {
        val instant = runCatching { Instant.parse(raw) }.getOrElse {
            java.time.OffsetDateTime.parse(raw).toInstant()
        }
        val now = Instant.now()
        val diffSec = Duration.between(instant, now).seconds.coerceAtLeast(0L)
        when {
            diffSec < 60 -> LinDoCommonCopy.ONE_MINUTE.text
            diffSec < 3600 -> LinDoCommonCopy.UNIT_MINUTES_AGO.format((diffSec / 60).coerceAtLeast(1))
            diffSec < 86400 -> LinDoCommonCopy.UNIT_HOURS_AGO.format((diffSec / 3600).coerceAtLeast(1))
            diffSec < 86400 * 30 -> LinDoCommonCopy.UNIT_DAYS_AGO.format((diffSec / 86400).coerceAtLeast(1))
            else -> {
                val zone = java.time.ZoneId.systemDefault()
                val targetDate = instant.atZone(zone)
                val currentYear = now.atZone(zone).year
                if (targetDate.year == currentYear) {
                    LinDoCommonCopy.DATE_MONTH_DAY.format(targetDate.monthValue, targetDate.dayOfMonth)
                } else {
                    LinDoCommonCopy.DATE_YEAR_MONTH.format(targetDate.year % 100, targetDate.monthValue)
                }
            }
        }
    } catch (_: Throwable) {
        ""
    }
}


