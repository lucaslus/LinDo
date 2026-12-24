// @contract
// Owned state:    none (LinuxDoRepository extension functions; state/locks remain on LinuxDoRepository)
// Inputs/Events:  fetchPublicUserCard, updateUserTitleResult, getCachedUserBadges, fetchUserBadges, fetchBadgeDefinition, fetchAllSiteBadges
// Forbidden:      changing lock/mutex acquisition order or introducing shadow state
// Log tag:        [discourse.profile]
// Targeted test:  scripts/fast-verify.sh --compose-only

// DO NOT ADD LOGIC: LinuxDoRepository forwarding shell; models/session/cf split to core/{cf,session,discourse}/*.kt.
package do_.linux.lindo.core.network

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


/**
 * 查看任意社区用户的公开名片与统计（经统一 Rust `fetch_public_user_profile` 并行 `HttpBatch`）
 */
suspend fun LinuxDoRepository.fetchPublicUserCardImpl(username: String): UserFullProfileSummary? = withContext(Dispatchers.IO) {
    val clean = username.trim()
    if (clean.isBlank()) return@withContext null
    val res = callDiscourse(
        "fetch_public_user_profile",
        buildJsonObject {
            put("username", clean)
            put("includeSummary", true)
            put("fallbackCardOnError", false)
        }
    )
    val data = res.getOrElse { throw discourseFailureToApiReadException(it) } as? JsonObject
        ?: throw ApiReadException(ApiFailureKind.InvalidPayload)
    val rawTpl = data["avatarTemplate"]?.jsonPrimitive?.contentOrNull.orEmpty()
    val avatarUrl = if (rawTpl.isNotBlank()) LinuxDoSiteRules.resolveStaticAvatarUrl(rawTpl, 120) else ""
    val animatedAvatar = data["animatedAvatar"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotBlank() }
    val primaryGroupName = data["primaryGroupName"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull
    val flairObj = data["flair"] as? JsonObject
    val flair = FlairInfo(
        url = flairObj?.get("url")?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull,
        name = flairObj?.get("name")?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull,
        bgColorHex = flairObj?.get("bgColorHex")?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull,
        fgColorHex = flairObj?.get("fgColorHex")?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull,
        groupId = flairObj?.get("groupId")?.takeUnless { it is JsonNull }?.jsonPrimitive?.intOrNull
    )
    cacheUserVisualMeta(
        username = clean,
        avatarTemplate = rawTpl,
        animatedAvatar = animatedAvatar,
        primaryGroupName = primaryGroupName,
        flair = flair
    )
    val statusObj = data["status"] as? JsonObject
    val statusText = statusObj?.get("description")?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull?.trim().orEmpty()
    val statusEmoji = statusObj?.get("emoji")?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull?.trim()?.takeIf { it.isNotEmpty() }
    val featuredBadges = (data["featuredBadges"] as? JsonArray).orEmpty().mapNotNull { el ->
        (el as? JsonObject)?.let { mapDiscourseBadgeItem(it) }
    }
    val allBadges = (data["badges"] as? JsonArray).orEmpty().mapNotNull { el ->
        (el as? JsonObject)?.let { mapDiscourseBadgeItem(it) }
    }
    val topBadges = (featuredBadges + allBadges).distinctBy { it.id }
    val cachedDistinctCount = getCachedUserBadges(clean)?.distinctBy { it.id }?.size ?: 0
    val reportedDaysVisited = data["reportedDaysVisited"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.intOrNull
    UserFullProfileSummary(
        id = data["id"]?.jsonPrimitive?.intOrNull ?: 0,
        username = clean,
        displayName = data["displayName"]?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotBlank() } ?: clean,
        avatarTemplate = avatarUrl,
        animatedAvatar = animatedAvatar,
        trustLevel = data["trustLevel"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.intOrNull,
        title = data["title"]?.jsonPrimitive?.contentOrNull.orEmpty(),
        bioExcerpt = data["bioExcerptText"]?.jsonPrimitive?.contentOrNull.orEmpty(),
        primaryGroupName = primaryGroupName,
        admin = data["admin"]?.jsonPrimitive?.booleanOrNull == true,
        moderator = data["moderator"]?.jsonPrimitive?.booleanOrNull == true,
        createdAtText = data["createdAt"]?.jsonPrimitive?.contentOrNull.orEmpty().take(10),
        daysVisited = data["daysVisited"]?.jsonPrimitive?.intOrNull ?: 0,
        reportedDaysVisited = reportedDaysVisited,
        communityScore = null,
        timeReadSeconds = data["timeReadSeconds"]?.jsonPrimitive?.intOrNull ?: 0,
        recentTimeReadSeconds = data["recentTimeReadSeconds"]?.jsonPrimitive?.intOrNull ?: 0,
        topicsEntered = data["topicsEntered"]?.jsonPrimitive?.intOrNull ?: 0,
        postsReadCount = data["postsReadCount"]?.jsonPrimitive?.intOrNull ?: 0,
        likesReceived = data["likesReceived"]?.jsonPrimitive?.intOrNull ?: 0,
        likesGiven = data["likesGiven"]?.jsonPrimitive?.intOrNull ?: 0,
        topicCount = data["topicCount"]?.jsonPrimitive?.intOrNull ?: 0,
        postCount = data["postCount"]?.jsonPrimitive?.intOrNull ?: 0,
        badgeCount = maxOf(
            data["rawBadgeCount"]?.jsonPrimitive?.intOrNull ?: 0,
            topBadges.size,
            cachedDistinctCount
        ),
        lastSeenText = formatRelativeTime(data["lastSeenAt"]?.jsonPrimitive?.contentOrNull),
        location = data["location"]?.jsonPrimitive?.contentOrNull.orEmpty(),
        websiteName = data["websiteName"]?.jsonPrimitive?.contentOrNull.orEmpty(),
        websiteUrl = data["websiteUrl"]?.jsonPrimitive?.contentOrNull.orEmpty(),
        statusText = statusText,
        solvedCount = data["solvedCount"]?.jsonPrimitive?.intOrNull ?: 0,
        badges = topBadges,
        flair = flair,
        statusEmoji = statusEmoji,
        canChatUser = data["canChatUser"]?.jsonPrimitive?.booleanOrNull ?: true
    )
}

suspend fun LinuxDoRepository.updateUserTitleResultImpl(
    username: String,
    title: String
): Result<Unit> = withContext(Dispatchers.IO) {
    val targetUsername = username.ifBlank { UserApiKeyAuthManager.currentUser?.username.orEmpty() }
    if (targetUsername.isBlank() || targetUsername == "linuxdo_user") {
        return@withContext Result.failure(ApiReadException(ApiFailureKind.Authentication))
    }
    try {
        val res = callDiscourse(
            "update_user_profile",
            buildJsonObject {
                put("username", targetUsername)
                put("title", title.trim())
            }
        )
        res.getOrElse { err ->
            val f = err as? LindoDiscourseClient.DiscourseCallFailure
            if (f != null && f.isUnauthenticated) onAuthenticationInvalidated?.invoke()
            throw discourseFailureToApiReadException(err)
        }
        fetchCurrentUserProfile()
        Result.success(Unit)
    } catch (ce: CancellationException) {
        throw ce
    } catch (t: Throwable) {
        Result.failure(t)
    }
}

internal val badgeCacheLock = Any()

@Volatile
internal var cachedUserBadgesByUsername: Map<String, List<GrantedBadge>> = emptyMap()

fun LinuxDoRepository.getCachedUserBadgesImpl(username: String): List<GrantedBadge>? {
    val clean = username.trim().removePrefix("@").lowercase()
    if (clean.isBlank()) return null
    return cachedUserBadgesByUsername[clean]
}

/**
 * 获取指定用户的完整已获徽章列表（经统一 Rust `fetch_user_badges`，含 `/user_badges.json` 回退）
 */
suspend fun LinuxDoRepository.fetchUserBadgesImpl(
    username: String,
    background: Boolean = false
): List<GrantedBadge> = withContext(Dispatchers.IO) {
    val clean = username.trim().removePrefix("@")
    if (clean.isBlank()) return@withContext emptyList()
    try {
        val res = callDiscourse(
            "fetch_user_badges",
            buildJsonObject {
                put("username", clean)
                put("background", background)
                put("allowUnderscoreFallback", true)
            }
        )
        val root = res.getOrElse { throw discourseFailureToApiReadException(it, isBackground = background) } as? JsonObject
            ?: throw ApiReadException(ApiFailureKind.InvalidPayload)
        BadgeInjector.readBadgeDefinitions(root["rawBadges"])
        val parsed = (root["badges"] as? JsonArray).orEmpty().mapNotNull { elem ->
            (elem as? JsonObject)?.let { mapDiscourseBadgeItem(it) }
        }
        if (parsed.isNotEmpty()) {
            val lowerKey = clean.lowercase()
            synchronized(badgeCacheLock) {
                val updated = LinkedHashMap<String, List<GrantedBadge>>(cachedUserBadgesByUsername.size + 1)
                updated.putAll(cachedUserBadgesByUsername)
                updated.remove(lowerKey)
                updated[lowerKey] = parsed
                while (updated.size > 200) {
                    val eldestKey = updated.keys.firstOrNull() ?: break
                    updated.remove(eldestKey)
                }
                cachedUserBadgesByUsername = updated
            }
            if (UserApiKeyAuthManager.fullProfileCache?.username?.equals(clean, ignoreCase = true) == true) {
                UserApiKeyAuthManager.fullProfileCache = UserApiKeyAuthManager.fullProfileCache?.copy(
                    badgeCount = parsed.distinctBy { it.id }.size
                )
            }
        }
        parsed
    } catch (cancelled: CancellationException) {
        throw cancelled
    } catch (apiErr: Exception) {
        getCachedUserBadges(clean)?.takeIf { it.isNotEmpty() }?.let { return@withContext it }
        val cached = UserApiKeyAuthManager.fullProfileCache
            ?.takeIf { it.username.equals(clean, ignoreCase = true) && it.badges.isNotEmpty() }
            ?.badges
        if (!cached.isNullOrEmpty()) return@withContext cached
        if (apiErr is ApiReadException &&
            (apiErr.kind == ApiFailureKind.Verification || apiErr.kind == ApiFailureKind.RateLimited)
        ) {
            throw apiErr
        }
        val cardBadges = runCatching { fetchPublicUserCard(clean)?.badges }.getOrNull()
        if (!cardBadges.isNullOrEmpty()) return@withContext cardBadges
        throw apiErr
    }
}

suspend fun LinuxDoRepository.fetchBadgeDefinitionImpl(badgeId: Int): GrantedBadge? = withContext(Dispatchers.IO) {
    if (badgeId <= 0) return@withContext null
    val root = callDiscourse(
        "fetch_badge_detail",
        buildJsonObject { put("badgeId", badgeId) }
    ).getOrNull() as? JsonObject ?: return@withContext null
    val badgeObj = root["badge"] as? JsonObject ?: return@withContext null
    mapDiscourseBadgeItem(badgeObj)
}

/** Loads the visible catalog in LinuxDo's badge-group order (via unified Rust `fetch_all_site_badges`). */
suspend fun LinuxDoRepository.fetchAllSiteBadgesImpl(
    force: Boolean = false,
    background: Boolean = false
): List<GrantedBadge> = withContext(Dispatchers.IO) {
    val ttlMs = 24L * 60L * 60L * 1000L
    if (!force && cachedSiteBadges.isNotEmpty() && System.currentTimeMillis() - badgesLastSyncedAtMs in 0 until ttlMs) {
        return@withContext cachedSiteBadges
    }
    siteBadgesSyncMutex.withLock {
        if (!force && cachedSiteBadges.isNotEmpty() && System.currentTimeMillis() - badgesLastSyncedAtMs in 0 until ttlMs) {
            return@withLock cachedSiteBadges
        }
        val res = callDiscourse(
            "fetch_all_site_badges",
            buildJsonObject {
                put("background", background)
                put("filterListableEnabled", true)
            }
        )
        val root = res.getOrElse { throw discourseFailureToApiReadException(it, isBackground = background) } as? JsonObject
            ?: throw ApiReadException(ApiFailureKind.InvalidPayload)
        BadgeInjector.readBadgeDefinitions(root["rawBadges"])
        val result = (root["badges"] as? JsonArray).orEmpty().mapNotNull { elem ->
            (elem as? JsonObject)?.let { mapDiscourseBadgeItem(it)?.copy(isEarned = false) }
        }
        if (result.isNotEmpty()) {
            cachedSiteBadges = result
            badgesLastSyncedAtMs = System.currentTimeMillis()
        }
        result
    }
}


