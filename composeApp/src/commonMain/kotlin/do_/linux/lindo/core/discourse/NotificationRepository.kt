// @contract
// Owned state:    none (LinuxDoRepository extension functions; state/locks remain on LinuxDoRepository)
// Inputs/Events:  markNotificationsRead, acknowledgeNotificationRead, drainPendingNotificationReadsAsync, drainPendingChatReadsAsync, markSingleNotificationRead
// Forbidden:      changing lock/mutex acquisition order or introducing shadow state
// Log tag:        [discourse.notifications]
// Targeted test:  scripts/fast-verify.sh --compose-only

// DO NOT ADD LOGIC: LinuxDoRepository forwarding shell; models/session/cf split to core/{cf,session,discourse}/*.kt.
package do_.linux.lindo.core.network

import do_.linux.lindo.core.network.LinuxDoRepository.DetachedSessionGenerationContext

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
 * 一键将全部未读通知标记为已读（经统一 Rust `mark_notifications_read`）
 */
suspend fun LinuxDoRepository.markNotificationsReadImpl(): Boolean = withContext(Dispatchers.IO) {
    val generation = UserApiKeyAuthManager.sessionGeneration
    val knownIds = synchronized(recentNotificationsLock) {
        recentNotificationsItems.map { it.id }
    }
    val res = callDiscourse(
        "mark_notifications_read",
        buildJsonObject { put("background", false) }
    )
    val ok = res.fold(
        onSuccess = {
            recordBooleanMutationError(null)
            true
        },
        onFailure = { recordDiscourseBooleanFailure(it) }
    )
    if (generation != UserApiKeyAuthManager.sessionGeneration) return@withContext false
    if (ok) {
        val activeOwner = UserApiKeyAuthManager.currentUser?.username?.trim()
            ?.takeIf { it.isNotEmpty() && it != "linuxdo_user" }
        NotificationReadCoordinator.ensureOwner(activeOwner)
        NotificationReadCoordinator.acknowledgeAllRead(knownIds)
        var cacheChanged = false
        synchronized(recentNotificationsLock) {
            markAllNotificationsVersion++
            if (recentNotificationsItems.isNotEmpty()) {
                val updated = recentNotificationsItems.map { item ->
                    if (item.read) {
                        item
                    } else {
                        cacheChanged = true
                        item.copy(read = true)
                    }
                }
                if (cacheChanged) {
                    recentNotificationsItems = updated
                }
            }
        }
        forumUnread.markNotificationsRead()
        if (cacheChanged) {
            bumpNotificationsStateVersion()
        }
    }
    ok
}

internal fun LinuxDoRepository.isPermanentDiscourseReadFailureImpl(err: Throwable?): Boolean {
    val f = err as? LindoDiscourseClient.DiscourseCallFailure ?: return false
    return !f.isChallenge && !f.isUnauthenticated && f.status in setOf(400, 404, 410, 422)
}

/**
 * 在通知被点击跳转的瞬间同步落账，并投递到独立协程作用域经统一 Rust `mark_notifications_read` 回写，
 * 即使来源面板或弹窗下一帧即被卸载/关闭，也绝不因 UI 作用域取消而丢失已读回写。
 */
fun LinuxDoRepository.acknowledgeNotificationReadImpl(notificationId: Int) {
    if (notificationId <= 0 || !UserApiKeyAuthManager.isAuthorized()) return
    recordLocalNotificationReadLocked(notificationId)
    if (shouldDeferBackgroundNotificationDrain()) {
        return
    }
    val startGen = UserApiKeyAuthManager.sessionGeneration
    launchDetachedDraftOp {
        if (!UserApiKeyAuthManager.isAuthorized() ||
            UserApiKeyAuthManager.sessionGeneration != startGen ||
            shouldDeferBackgroundNotificationDrain()
        ) {
            return@launchDetachedDraftOp
        }
        val res = callDiscourse(
            "mark_notifications_read",
            buildJsonObject {
                put("notificationId", notificationId)
                put("background", true)
            }
        )
        if (UserApiKeyAuthManager.sessionGeneration == startGen) {
            if (res.isSuccess) {
                NotificationReadCoordinator.onServerMarkReadConfirmed(notificationId)
            } else if (isPermanentDiscourseReadFailure(res.exceptionOrNull())) {
                NotificationReadCoordinator.discardPendingId(notificationId)
            }
        }
    }
}

internal fun LinuxDoRepository.isPermanentPerItemNotificationReadErrorImpl(res: Pair<Int, String>?): Boolean {
    if (res == null) return false
    val (status, rawBody) = res
    if (status !in setOf(400, 404, 410, 422)) return false
    if (rawBody.startsWith(CF_MITIGATED_CHALLENGE_PREFIX)) return false
    if (looksLikeCloudflareChallenge(rawBody)) return false
    return true
}

fun LinuxDoRepository.drainPendingNotificationReadsAsyncImpl() {
    if (!UserApiKeyAuthManager.isAuthorized() ||
        NotificationReadCoordinator.snapshotPendingIds().isEmpty() ||
        shouldDeferBackgroundNotificationDrain()
    ) {
        return
    }
    if (!pendingNotificationReadDrainActive.compareAndSet(false, true)) {
        return
    }
    val startGen = UserApiKeyAuthManager.sessionGeneration
    detachedDraftScope.launch(DetachedSessionGenerationContext(startGen)) {
        try {
            val pendingIds = NotificationReadCoordinator.snapshotPendingIds()
            for (id in pendingIds) {
                if (!UserApiKeyAuthManager.isAuthorized() || UserApiKeyAuthManager.sessionGeneration != startGen) {
                    break
                }
                if (shouldDeferBackgroundNotificationDrain()) {
                    break
                }
                val res = callDiscourse(
                    "mark_notifications_read",
                    buildJsonObject {
                        put("notificationId", id)
                        put("background", true)
                    }
                )
                if (UserApiKeyAuthManager.sessionGeneration != startGen) {
                    break
                }
                if (res.isSuccess) {
                    NotificationReadCoordinator.onServerMarkReadConfirmed(id)
                } else if (isPermanentDiscourseReadFailure(res.exceptionOrNull())) {
                    NotificationReadCoordinator.discardPendingId(id)
                    continue
                } else {
                    break
                }
            }
        } finally {
            pendingNotificationReadDrainActive.set(false)
        }
    }
}

fun LinuxDoRepository.drainPendingChatReadsAsyncImpl(owner: String? = UserApiKeyAuthManager.currentUser?.username) {
    val resolvedOwner = owner?.trim()?.takeIf { it.isNotEmpty() && it != "linuxdo_user" }
        ?: UserApiKeyAuthManager.currentUser?.username?.trim()?.takeIf { it.isNotEmpty() && it != "linuxdo_user" }
        ?: return
    if (!UserApiKeyAuthManager.isAuthorized() ||
        !UserApiKeyAuthManager.currentUser?.username.equals(resolvedOwner, ignoreCase = true) ||
        ChatReadCoordinator.snapshotPendingReads(resolvedOwner).isEmpty() ||
        shouldDeferBackgroundNotificationDrain() ||
        isBackgroundReadWaiting(System.currentTimeMillis()) ||
        isBackgroundChallengeCooldownActive() ||
        hasActiveServerRateLimitWait() ||
        getTransientRateLimitRemainingMs() > 0
    ) {
        return
    }
    if (!pendingChatReadDrainActive.compareAndSet(false, true)) {
        return
    }
    val startGen = UserApiKeyAuthManager.sessionGeneration
    detachedDraftScope.launch(DetachedSessionGenerationContext(startGen)) {
        try {
            val pending = ChatReadCoordinator.snapshotPendingReads(resolvedOwner)
            for ((channelId, messageId) in pending) {
                if (!UserApiKeyAuthManager.isAuthorized() ||
                    UserApiKeyAuthManager.sessionGeneration != startGen ||
                    !UserApiKeyAuthManager.currentUser?.username.equals(resolvedOwner, ignoreCase = true)
                ) {
                    break
                }
                if (shouldDeferBackgroundNotificationDrain() ||
                    isBackgroundReadWaiting(System.currentTimeMillis()) ||
                    isBackgroundChallengeCooldownActive() ||
                    hasActiveServerRateLimitWait() ||
                    getTransientRateLimitRemainingMs() > 0
                ) {
                    break
                }
                val res = callDiscourse(
                    "mark_chat_read",
                    buildJsonObject {
                        put("channelId", channelId)
                        put("messageId", messageId)
                        put("background", true)
                    }
                )
                if (UserApiKeyAuthManager.sessionGeneration != startGen) {
                    break
                }
                if (res.isSuccess) {
                    ChatReadCoordinator.onServerMarkReadConfirmed(resolvedOwner, channelId, messageId)
                } else if (isPermanentDiscourseReadFailure(res.exceptionOrNull())) {
                    ChatReadCoordinator.discardPendingChannel(resolvedOwner, channelId)
                    continue
                } else {
                    break
                }
            }
        } finally {
            pendingChatReadDrainActive.set(false)
        }
    }
}

/**
 * 将单条未读通知标记为已读（经统一 Rust `mark_notifications_read`）
 */
suspend fun LinuxDoRepository.markSingleNotificationReadImpl(notificationId: Int): Boolean = withContext(Dispatchers.IO) {
    if (notificationId <= 0) return@withContext false
    recordLocalNotificationReadLocked(notificationId)
    val res = callDiscourse(
        "mark_notifications_read",
        buildJsonObject {
            put("notificationId", notificationId)
            put("background", true)
        }
    )
    if (res.isSuccess) {
        recordBooleanMutationError(null)
        NotificationReadCoordinator.onServerMarkReadConfirmed(notificationId)
        true
    } else {
        val err = res.exceptionOrNull()
        if (isPermanentDiscourseReadFailure(err)) {
            NotificationReadCoordinator.discardPendingId(notificationId)
        }
        recordDiscourseBooleanFailure(err ?: Exception("标记通知已读失败"))
        false
    }
}


