// @contract
// Owned state:    none (LinuxDoRepository extension functions; state/locks remain on LinuxDoRepository)
// Inputs/Events:  fetchPublicUserCard, updateUserTitleResult, getCachedUserBadges, fetchUserBadges, fetchBadgeDefinition, fetchAllSiteBadges
// Forbidden:      changing lock/mutex acquisition order or introducing shadow state
// Log tag:        [discourse.profile]
// Targeted test:  scripts/fast-verify.sh --compose-only

package do_.linux.lindo.core.discourse

import do_.linux.lindo.core.network.*
import do_.linux.lindo.core.session.*
import do_.linux.lindo.core.model.BadgeInjector
import do_.linux.lindo.core.model.FlairInfo
import do_.linux.lindo.core.model.GrantedBadge
import do_.linux.lindo.core.model.UserFullProfileSummary
import do_.linux.lindo.core.site.LinuxDoSiteRules
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.*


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
        canChatUser = data["canChatUser"]?.jsonPrimitive?.booleanOrNull ?: true,
        canFollow = data["canFollow"]?.jsonPrimitive?.booleanOrNull ?: true,
        isFollowing = data["isFollowing"]?.jsonPrimitive?.booleanOrNull
            ?: (data["isFollowedHint"]?.jsonPrimitive?.booleanOrNull == true),
        isSuspended = data["isSuspended"]?.jsonPrimitive?.booleanOrNull == true,
        isPermanentlySuspended = data["isPermanentlySuspended"]?.jsonPrimitive?.booleanOrNull == true,
        suspendedAt = data["suspendedAt"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull.orEmpty().take(10),
        suspendedTill = data["suspendedTill"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull.orEmpty().take(10),
        suspendReason = data["suspendReason"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull?.trim().orEmpty(),
        isSilenced = data["isSilenced"]?.jsonPrimitive?.booleanOrNull == true,
        isPermanentlySilenced = data["isPermanentlySilenced"]?.jsonPrimitive?.booleanOrNull == true,
        silencedTill = data["silencedTill"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull.orEmpty().take(10),
        silenceReason = data["silenceReason"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull?.trim().orEmpty(),
        profileHidden = data["profileHidden"]?.jsonPrimitive?.booleanOrNull == true,
        inactive = data["inactive"]?.jsonPrimitive?.booleanOrNull == true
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

/**
 * 个人主页徽章双行墙紧凑磁盘快照缓存（最多保留最近 8 个账号，剥离大段 HTML `longDescription`，单账号仅 ~2KB）：
 * - 冷启动 0ms 同步还原已登录账号的已获徽章，彻底消除每次打开「我的」页面的骨架屏等待与失败塌缩。
 */
object UserBadgeDiskCache {
    private const val MAX_PERSISTED_ACCOUNTS = 8
    private val jsonCodec = Json {
        ignoreUnknownKeys = true
        encodeDefaults = false
    }
    private val diskMap = LinkedHashMap<String, List<GrantedBadge>>()
    var onPersist: ((String) -> Unit)? = null

    fun restore(rawJson: String?) {
        val text = rawJson?.trim().orEmpty()
        if (text.isEmpty()) return
        val restored = runCatching {
            val root = jsonCodec.parseToJsonElement(text) as? JsonObject ?: return
            val map = LinkedHashMap<String, List<GrantedBadge>>()
            for ((k, v) in root) {
                val cleanKey = k.trim().removePrefix("@").lowercase()
                if (cleanKey.isEmpty()) continue
                val arr = v as? JsonArray ?: continue
                val list = arr.mapNotNull { elem ->
                    runCatching { jsonCodec.decodeFromJsonElement(GrantedBadge.serializer(), elem) }.getOrNull()
                }
                if (list.isNotEmpty()) {
                    map[cleanKey] = list
                }
            }
            map
        }.getOrNull() ?: return
        if (restored.isEmpty()) return
        synchronized(badgeCacheLock) {
            for ((k, list) in restored) {
                diskMap.remove(k)
                diskMap[k] = list
            }
            while (diskMap.size > MAX_PERSISTED_ACCOUNTS) {
                val eldest = diskMap.keys.firstOrNull() ?: break
                diskMap.remove(eldest)
            }
            val merged = LinkedHashMap<String, List<GrantedBadge>>(diskMap.size + cachedUserBadgesByUsername.size)
            merged.putAll(diskMap)
            merged.putAll(cachedUserBadgesByUsername)
            cachedUserBadgesByUsername = merged
        }
    }

    fun get(username: String): List<GrantedBadge>? {
        val cleanKey = username.trim().removePrefix("@").lowercase()
        if (cleanKey.isEmpty()) return null
        return synchronized(badgeCacheLock) { diskMap[cleanKey] }
    }

    private fun encodeDiskMapLocked(): String = buildJsonObject {
        for ((k, list) in diskMap) {
            if (list.isEmpty()) continue
            put(
                k,
                JsonArray(
                    list.map { b ->
                        jsonCodec.encodeToJsonElement(
                            GrantedBadge.serializer(),
                            b.copy(longDescription = "")
                        )
                    }
                )
            )
        }
    }.toString()

    internal fun recordAndPersist(username: String, badges: List<GrantedBadge>) {
        val cleanKey = username.trim().removePrefix("@").lowercase()
        if (cleanKey.isEmpty() || badges.isEmpty()) return
        val encoded = synchronized(badgeCacheLock) {
            val compactList = badges.map { it.copy(longDescription = "") }
            diskMap.remove(cleanKey)
            diskMap[cleanKey] = compactList
            while (diskMap.size > MAX_PERSISTED_ACCOUNTS) {
                val eldest = diskMap.keys.firstOrNull() ?: break
                diskMap.remove(eldest)
            }
            encodeDiskMapLocked()
        }
        val persistCb = onPersist ?: return
        runCatching { persistCb(encoded) }
    }

    fun remove(username: String) {
        val cleanKey = username.trim().removePrefix("@").lowercase()
        if (cleanKey.isEmpty()) return
        var encoded: String? = null
        synchronized(badgeCacheLock) {
            if (diskMap.remove(cleanKey) != null) {
                encoded = encodeDiskMapLocked()
            }
            if (cachedUserBadgesByUsername.containsKey(cleanKey)) {
                cachedUserBadgesByUsername = LinkedHashMap(cachedUserBadgesByUsername).apply { remove(cleanKey) }
            }
        }
        val jsonOut = encoded ?: return
        runCatching { onPersist?.invoke(jsonOut) }
    }

    internal fun resetForTest() {
        onPersist = null
        synchronized(badgeCacheLock) {
            diskMap.clear()
            cachedUserBadgesByUsername = emptyMap()
        }
    }
}

fun LinuxDoRepository.getCachedUserBadgesImpl(username: String): List<GrantedBadge>? {
    val clean = username.trim().removePrefix("@").lowercase()
    if (clean.isBlank()) return null
    return cachedUserBadgesByUsername[clean] ?: UserBadgeDiskCache.get(clean)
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
            if (UserApiKeyAuthManager.currentUser?.username?.equals(clean, ignoreCase = true) == true ||
                UserApiKeyAuthManager.fullProfileCache?.username?.equals(clean, ignoreCase = true) == true
            ) {
                UserBadgeDiskCache.recordAndPersist(clean, parsed)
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


