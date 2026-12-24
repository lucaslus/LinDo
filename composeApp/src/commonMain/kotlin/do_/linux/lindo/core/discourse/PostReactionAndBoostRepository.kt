// @contract
// Owned state:    none (LinuxDoRepository extension functions; state/locks remain on LinuxDoRepository)
// Inputs/Events:  getPostReactionSnapshot, getPostBoostSnapshot, extractActionErrorMessage, togglePostReactionDetailed, createPostBoost, deletePostBoost
// Forbidden:      changing lock/mutex acquisition order or introducing shadow state
// Log tag:        [discourse.reactions]
// Targeted test:  scripts/fast-verify.sh --compose-only

// DO NOT ADD LOGIC: LinuxDoRepository forwarding shell; models/session/cf split to core/{cf,session,discourse}/*.kt.
package do_.linux.lindo.core.network

import do_.linux.lindo.core.network.LinuxDoRepository.PostReactionSnapshot
import do_.linux.lindo.core.network.LinuxDoRepository.PostBoostSnapshot
import do_.linux.lindo.core.network.LinuxDoRepository.ReactionToggleResult
import do_.linux.lindo.core.network.LinuxDoRepository.BoostMutationResult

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


fun LinuxDoRepository.getPostReactionSnapshotImpl(postId: Int): PostReactionSnapshot? = postReactionSnapshots[postId]
fun LinuxDoRepository.getPostBoostSnapshotImpl(postId: Int): PostBoostSnapshot? = postBoostSnapshots[postId]

internal fun LinuxDoRepository.extractActionErrorMessageImpl(res: Pair<Int, String>?, defaultMsg: String): String {
    if (res == null || res.first == 0) {
        return LinDoNetworkCopy.CSRF_OR_CHANNEL_UNAVAILABLE.text
    }
    val (status, body) = res
    val isCfChallenge = looksLikeCloudflareChallengeResponse(status, body)
    if (isCfChallenge) {
        if (status == 429) return LinDoNetworkCopy.SITE_CHECK_RATE_LIMITED.text
        return LinDoNetworkCopy.SITE_VERIFICATION_REQUIRED.text
    }
    val trimmed = body.removePrefix(CF_MITIGATED_CHALLENGE_PREFIX).trimStart()
    var errorType = DiscourseErrorType.OTHER
    if (trimmed.startsWith("{")) {
        runCatching {
            val root = json.parseToJsonElement(trimmed).jsonObject
            errorType = DiscourseErrorType.fromRaw(root["error_type"]?.jsonPrimitive?.contentOrNull)
            if (!isCfChallenge && (status == 401 || (status == 403 && errorType == DiscourseErrorType.NOT_LOGGED_IN))) {
                onAuthenticationInvalidated?.invoke()
            }
            val messages = when (val errs = root["errors"]) {
                is JsonArray -> errs.mapNotNull { (it as? JsonPrimitive)?.contentOrNull?.takeIf(String::isNotBlank) }
                is JsonPrimitive -> listOfNotNull(errs.contentOrNull?.takeIf(String::isNotBlank))
                else -> emptyList()
            }.ifEmpty {
                listOfNotNull(
                    (root["error"] as? JsonPrimitive)?.contentOrNull?.takeIf(String::isNotBlank),
                    (root["message"] as? JsonPrimitive)?.contentOrNull?.takeIf(String::isNotBlank)
                )
            }
            if (messages.isNotEmpty()) {
                val rawText = org.jsoup.Jsoup.parse(messages.joinToString("；")).text().trim()
                if (rawText.equals("BAD CSRF", ignoreCase = true) || rawText.contains("CSRF", ignoreCase = true)) {
                    return LinDoNetworkCopy.CSRF_TOKEN_EXPIRED.text
                }
                if (rawText.isNotEmpty()) {
                    return rawText.take(180)
                }
            }
        }
    } else if (!isCfChallenge && status == 401) {
        onAuthenticationInvalidated?.invoke()
    }
    if (isCfChallenge) {
        return LinDoNetworkCopy.SITE_VERIFICATION_REQUIRED.text
    }
    return when (status) {
        401 -> LinDoNetworkCopy.AUTH_EXPIRED_FOR_ACTION.text
        403 -> if (errorType == DiscourseErrorType.NOT_LOGGED_IN) {
            LinDoNetworkCopy.AUTH_EXPIRED_FOR_ACTION.text
        } else {
            LinDoNetworkCopy.ACTION_FORBIDDEN_SELF_OR_LOCKED.text
        }
        404, 410 -> LinDoNetworkCopy.TARGET_POST_MISSING_OR_DELETED.text
        422 -> LinDoNetworkCopy.ACTION_UNPROCESSABLE.text
        429 -> LinDoNetworkCopy.ACTION_RATE_LIMITED.text
        else -> defaultMsg
    }
}

internal fun LinuxDoRepository.cookedBoostToInlineTextImpl(cookedHtml: String): String {
    if (cookedHtml.isBlank()) return ""
    return try {
        val doc = org.jsoup.Jsoup.parseBodyFragment(cookedHtml)
        doc.select("img").forEach { img ->
            val src = img.attr("src").trim()
            val title = img.attr("title").trim()
            val alt = img.attr("alt").trim()
            val token = when {
                title.startsWith(":") && title.endsWith(":") && title.length > 2 -> title
                alt.startsWith(":") && alt.endsWith(":") && alt.length > 2 -> alt
                title.isNotEmpty() -> ":${title.removeSurrounding(":")}:"
                alt.isNotEmpty() -> alt
                else -> ""
            }
            if (token.startsWith(":") && token.endsWith(":") && src.isNotEmpty()) {
                LinuxDoEmojiCatalog.registerSingleEmojiUrl(token, src)
            }
            img.replaceWith(org.jsoup.nodes.TextNode(token))
        }
        doc.body().text().replace(Regex("\\s+"), " ").trim()
    } catch (_: Throwable) {
        cookedHtml.replace(Regex("<[^>]+>"), "").trim()
    }
}

/**
 * 多表情互动回应（经统一 Rust `toggle_post_reaction` 状态机，含 404 核心点赞兜底并持久化快照）
 */
suspend fun LinuxDoRepository.togglePostReactionDetailedImpl(
    postId: Int,
    reactionId: String = "heart"
): ReactionToggleResult = withContext(Dispatchers.IO) {
    val cleanReaction = reactionId.trim().removeSurrounding(":").ifBlank { "heart" }
    val res = callDiscourse(
        "toggle_post_reaction",
        buildJsonObject {
            put("postId", postId)
            put("reactionId", cleanReaction)
            put("allowCoreLikeFallback", true)
        }
    )
    res.fold(
        onSuccess = { data ->
            val obj = data as? JsonObject
            val hasReactionFields = obj?.get("hasReactionFields")?.jsonPrimitive?.booleanOrNull == true
            val postObj = obj?.get("post") as? JsonObject
            if (hasReactionFields && postObj != null) {
                val parsedPost = mapDiscoursePostItem(postObj, 0, useReactionSnapshot = false)
                if (parsedPost != null) {
                    val serverReactions = parsedPost.reactions
                    val serverMyReaction = parsedPost.myReactionId
                    putBounded(
                        postReactionSnapshots,
                        postId,
                        PostReactionSnapshot(
                            myReactionId = serverMyReaction,
                            reactions = serverReactions
                        ),
                        maxEntries = 600
                    )
                    return@fold ReactionToggleResult(
                        ok = true,
                        myReactionId = serverMyReaction,
                        reactions = serverReactions
                    )
                }
            }
            ReactionToggleResult(ok = true)
        },
        onFailure = { err ->
            val f = err as? LindoDiscourseClient.DiscourseCallFailure
            if (f?.isUnauthenticated == true) onAuthenticationInvalidated?.invoke()
            if (f?.status == 429 && f.isChallenge) f.rateLimitedMs?.takeIf { it > 0L }?.let { noteRateLimitHit(it) }
            ReactionToggleResult(
                ok = false,
                errorMessage = f?.messageZh?.takeIf { it.isNotBlank() } ?: LinDoNetworkCopy.REACTION_NOT_APPLIED.text
            )
        }
    )
}

/**
 * 发送小火箭 Boost（经统一 Rust `create_post_boost` 状态机）
 * 支持表情（含站点自定义 `:shortcode:`）+ 16 个可见字符以内的短评（最多 5 个表情）
 */
suspend fun LinuxDoRepository.createPostBoostImpl(
    postId: Int,
    raw: String,
    refererUrl: String? = null
): BoostMutationResult = withContext(Dispatchers.IO) {
    val trimmed = raw.trim()
    val stats = BoostInputStats.compute(trimmed)
    if (stats.isEmpty) {
        return@withContext BoostMutationResult(ok = false, errorMessage = LinDoNetworkCopy.BOOST_EMPTY_INPUT.text)
    }
    if (stats.exceedsLength) {
        return@withContext BoostMutationResult(
            ok = false,
            errorMessage = LinDoNetworkCopy.BOOST_LENGTH_EXCEEDED.format(
                BoostInputStats.MAX_BOOST_VISIBLE_LENGTH,
                stats.visibleLength
            )
        )
    }
    if (stats.exceedsEmojiLimit) {
        return@withContext BoostMutationResult(
            ok = false,
            errorMessage = LinDoNetworkCopy.BOOST_EMOJI_EXCEEDED.format(
                BoostInputStats.MAX_BOOST_EMOJI_COUNT,
                stats.emojiCount
            )
        )
    }

    val cleanReferer = refererUrl?.trim()?.takeIf { it.startsWith("https://linux.do/") } ?: "https://linux.do/"
    val res = callDiscourse(
        "create_post_boost",
        buildJsonObject {
            put("postId", postId)
            put("raw", trimmed)
            put("referer", cleanReferer)
        }
    )
    res.fold(
        onSuccess = { data ->
            val bObj = (data as? JsonObject)?.get("boost") as? JsonObject
            val createdBoost = bObj?.let { b ->
                val bid = b["id"]?.jsonPrimitive?.longOrNull?.takeIf { it > 0L } ?: return@let null
                val bCooked = b["cooked"]?.jsonPrimitive?.contentOrNull.orEmpty()
                val bRaw = b["raw"]?.jsonPrimitive?.contentOrNull?.trim().orEmpty()
                val uObj = b["user"] as? JsonObject
                PostBoostItem(
                    id = bid,
                    cookedHtml = bCooked.ifBlank { trimmed },
                    plainText = cookedBoostToInlineText(bCooked).ifBlank { bRaw.ifBlank { trimmed } },
                    userId = uObj?.get("id")?.jsonPrimitive?.intOrNull ?: 0,
                    username = uObj?.get("username")?.jsonPrimitive?.contentOrNull.orEmpty(),
                    displayName = uObj?.get("name")?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotBlank() },
                    avatarTemplate = uObj?.get("avatarTemplate")?.jsonPrimitive?.contentOrNull.orEmpty(),
                    canDelete = b["canDelete"]?.jsonPrimitive?.booleanOrNull ?: true,
                    canFlag = b["canFlag"]?.jsonPrimitive?.booleanOrNull ?: false
                )
            }
            val currentUser = UserApiKeyAuthManager.currentUser
            val resolvedBoost = createdBoost ?: PostBoostItem(
                id = System.currentTimeMillis(),
                cookedHtml = trimmed,
                plainText = trimmed,
                userId = currentUser?.userId ?: 0,
                username = currentUser?.username ?: "me",
                displayName = currentUser?.displayName,
                avatarTemplate = currentUser?.avatarTemplate.orEmpty(),
                canDelete = true,
                canFlag = false
            )
            val existing = postBoostSnapshots[postId]?.boosts.orEmpty()
            val updatedList = (existing.filterNot { it.id == resolvedBoost.id } + resolvedBoost)
            putBounded(
                postBoostSnapshots,
                postId,
                PostBoostSnapshot(boosts = updatedList, canBoost = false),
                maxEntries = 600
            )
            BoostMutationResult(ok = true, boost = resolvedBoost)
        },
        onFailure = { err ->
            val f = err as? LindoDiscourseClient.DiscourseCallFailure
            if (f?.isUnauthenticated == true) onAuthenticationInvalidated?.invoke()
            if (f?.status == 429 && f.isChallenge) f.rateLimitedMs?.takeIf { it > 0L }?.let { noteRateLimitHit(it) }
            val disableCanBoost = f?.code == "boost_limit"
            if (disableCanBoost) {
                val existing = postBoostSnapshots[postId]?.boosts.orEmpty()
                putBounded(
                    postBoostSnapshots,
                    postId,
                    PostBoostSnapshot(boosts = existing, canBoost = false),
                    maxEntries = 600
                )
            }
            BoostMutationResult(
                ok = false,
                errorMessage = f?.messageZh?.takeIf { it.isNotBlank() } ?: LinDoNetworkCopy.BOOST_SEND_FAILED.text,
                disableCanBoost = disableCanBoost
            )
        }
    )
}

/**
 * 删除自己发送的小火箭 Boost (`DELETE /discourse-boosts/boosts/{boostId}.json`)
 */
suspend fun LinuxDoRepository.deletePostBoostImpl(postId: Int, boostId: Long): BoostMutationResult = withContext(Dispatchers.IO) {
    val res = callDiscourse("delete_post_boost", buildJsonObject { put("boostId", boostId) })
    res.fold(
        onSuccess = {
            postBoostSnapshots.computeIfPresent(postId) { _, snap ->
                val remaining = snap.boosts.filterNot { it.id == boostId }
                if (remaining.size == snap.boosts.size) snap else snap.copy(boosts = remaining, canBoost = true)
            }
            BoostMutationResult(ok = true)
        },
        onFailure = { err ->
            val f = err as? LindoDiscourseClient.DiscourseCallFailure
            if (f?.isUnauthenticated == true) onAuthenticationInvalidated?.invoke()
            if (f?.status == 429 && f.isChallenge) f.rateLimitedMs?.takeIf { it > 0L }?.let { noteRateLimitHit(it) }
            val msg = when {
                f?.isChallenge == true && f.status != 429 -> LinDoNetworkCopy.SITE_VERIFICATION_REQUIRED.text
                else -> f?.messageZh?.takeIf { it.isNotBlank() } ?: LinDoNetworkCopy.BOOST_DELETE_FAILED.text
            }
            BoostMutationResult(
                ok = false,
                errorMessage = msg
            )
        }
    )
}


