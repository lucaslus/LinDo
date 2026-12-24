// @contract
// Owned state:    SessionReseedGuard (prevents stale cookie reseed racing session transitions)
// Inputs/Events:  reseed guard checks
// Forbidden:      logging out user on transient missing _t cookie
// Log tag:        [session.reseed_guard]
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

internal class SessionReseedGuard {
    // A denial can arrive while a request using the same account and cookie is in flight.
    // Compare and update under this guard's monitor, never across browser I/O.
    @Volatile var revision = 0L
        private set
    @Volatile private var mismatchedSession: Long? = null
    fun hasMismatch(session: Long) = mismatchedSession == session

    @Synchronized
    fun noteMismatch(session: Long) {
        if (session < (generation ?: session)) return
        mismatchedSession = session
        revision++
        pending.value = true
    }

    private var generation: Long? = null
    private var suspect: String? = null
    // Keep both the current and the one possible rotation fallback. Denying the
    // replacement must not make an explicitly rejected predecessor usable again.
    private val denied = linkedSetOf<String>()
    private var revoked: String? = null
    private val pending = MutableStateFlow(false)
    val checking: StateFlow<Boolean> get() = pending

    @Synchronized
    fun noteSuspect(token: String, session: Long, sessionDenied: Boolean = false) {
        if (session < (generation ?: session)) return
        if (generation != session) {
            generation = session
            revoked = null
            denied.clear()
        }
        revision++
        suspect = token
        if (sessionDenied) {
            denied.remove(token)
            denied.add(token)
            if (denied.size > 2) denied.remove(denied.first())
        }
        pending.value = true
    }

    @Synchronized
    fun noteRevoked(token: String, session: Long) {
        if (session < (generation ?: session)) return
        noteSuspect(token, session)
        revoked = token
    }

    @Synchronized
    fun noteConfirmed(
        token: String?,
        session: Long,
        identityConfirmed: Boolean = false,
        rotatedFrom: String? = null
    ) {
        if (hasMismatch(session)) {
            if (!identityConfirmed) return
            mismatchedSession = null
            pending.value = generation == session && suspect != null && token != null &&
                (suspect == token || (rotatedFrom != null && suspect == rotatedFrom))
        }
        val matchesSuspect = suspect == token ||
            (rotatedFrom != null && suspect == rotatedFrom && revoked != rotatedFrom)
        if (token != null && generation == session && revoked != token &&
            (matchesSuspect || (identityConfirmed && suspect != null && token !in denied))
        ) {
            if (rotatedFrom != null) denied.remove(rotatedFrom)
            suspect = null
            denied.remove(token)
            pending.value = false
        }
    }

    // A private endpoint denial or a missing browser cookie pauses routine restores.
    // Only the session endpoint may test the saved credential. Never reinsert it after
    // that endpoint rejected it or when the server explicitly signalled logout.
    @Synchronized
    fun canRestore(token: String, session: Long, forSessionProbe: Boolean = false): Boolean =
        !hasMismatch(session) &&
            (generation != session || (token != revoked && token !in denied && (token != suspect || forSessionProbe)))

    @Synchronized
    fun canAcceptRotatedTokenForProbe(
        token: String,
        session: Long,
        allowMismatch: Boolean = false
    ): Boolean =
        (allowMismatch || !hasMismatch(session)) &&
            (generation != session || token != revoked)

    @Synchronized
    fun reset() {
        revision++
        mismatchedSession = null
        generation = null
        suspect = null
        denied.clear()
        revoked = null
        pending.value = false
    }
}

