// @contract
// Owned state:    none (category metadata, tag options, account/follow/draft/upload DTOs)
// Inputs/Events:  LinuxDoCategoryMeta, BrowseTagOption, UserAccountPreferencesSnapshot, CloudDraftItem, etc.
// Forbidden:      mutable network state or UI dependencies
// Log tag:        [discourse.models]
// Targeted test:  scripts/fast-verify.sh --compose-only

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

data class LinuxDoCategoryMeta(
    val id: Int,
    val name: String,
    val slug: String,
    val colorHex: String,
    val description: String,
    val icon: String? = null,
    val readRestricted: Boolean = false,
    val parentId: Int? = null,
    val parentSlug: String? = null,
    val trustLevel: Int? = null,
    val subLabel: String? = null,
    val isVerifiedFromServer: Boolean = true,
    val hasServerParent: Boolean = false
) {
    val displayName: String
        get() = name.replace(Regex(",\\s*"), " · ")
}

internal data class ComposerTagOption(
    val name: String,
    val id: Int? = null,
    val count: Int? = null,
    val disabled: Boolean = false,
    val reason: String? = null
)

internal data class ComposerTagChoices(
    val options: List<ComposerTagOption>,
    val forbiddenMessage: String? = null,
    val requiredGroup: String? = null
)

data class BrowseTagOption(
    val name: String,
    val count: Int = 0
)

/**
 * Linux.do 核心数据仓库（100% 纯净线上社区内容）
 */
internal fun isSuccessfulApiResponse(status: Int, body: String): Boolean {
    if (status !in 200..299 || looksLikeCloudflareChallengeResponse(status, body)) return false
    val trimmed = body.trimStart()
    return trimmed.isEmpty() ||
        trimmed.startsWith("{") ||
        trimmed.startsWith("[") ||
        trimmed.equals("ok", ignoreCase = true)
}

internal data class ParsedManualAuthInput(
    val callbackUrl: String? = null,
    val cookieHeader: String? = null,
    val userAgent: String? = null,
    val bareToken: String? = null
)

private fun tokenizeCurlCommand(rawCmd: String): List<String> {
    var normalized = rawCmd
        .replace(Regex("""\\[ \t]*\r?\n"""), " ")
        .replace(Regex("""`[ \t]*\r?\n"""), " ")
    val looksLikeCmdCaretCurl = normalized.contains("^\"") || Regex("""\^[ \t]*\r?\n""").containsMatchIn(normalized)
    if (looksLikeCmdCaretCurl) {
        normalized = normalized.replace(Regex("""\^[ \t]*\r?\n"""), " ")
        val sb = StringBuilder(normalized.length)
        var idx = 0
        while (idx < normalized.length) {
            val ch = normalized[idx]
            if (ch == '^' && idx + 1 < normalized.length) {
                sb.append(normalized[idx + 1])
                idx += 2
            } else {
                sb.append(ch)
                idx++
            }
        }
        normalized = sb.toString()
    }

    val tokens = ArrayList<String>()
    val current = StringBuilder()
    var hasTokenChars = false
    var i = 0
    while (i < normalized.length) {
        val c = normalized[i]
        when {
            c.isWhitespace() -> {
                if (hasTokenChars) {
                    tokens.add(current.toString())
                    current.setLength(0)
                    hasTokenChars = false
                }
                i++
            }
            c == '$' && i + 1 < normalized.length && normalized[i + 1] == '\'' -> {
                hasTokenChars = true
                i += 2
                while (i < normalized.length && normalized[i] != '\'') {
                    if (normalized[i] == '\\' && i + 1 < normalized.length) {
                        val esc = normalized[i + 1]
                        when {
                            esc == 'n' -> { current.append('\n'); i += 2 }
                            esc == 'r' -> { current.append('\r'); i += 2 }
                            esc == 't' -> { current.append('\t'); i += 2 }
                            esc == 'x' && i + 3 < normalized.length -> {
                                val hex = normalized.substring(i + 2, i + 4).toIntOrNull(16)
                                if (hex != null) {
                                    current.append(hex.toChar())
                                    i += 4
                                } else {
                                    current.append(esc)
                                    i += 2
                                }
                            }
                            else -> { current.append(esc); i += 2 }
                        }
                    } else {
                        current.append(normalized[i])
                        i++
                    }
                }
                if (i < normalized.length && normalized[i] == '\'') i++
            }
            c == '\'' -> {
                hasTokenChars = true
                i++
                while (i < normalized.length && normalized[i] != '\'') {
                    current.append(normalized[i])
                    i++
                }
                if (i < normalized.length && normalized[i] == '\'') i++
            }
            c == '"' -> {
                hasTokenChars = true
                i++
                while (i < normalized.length && normalized[i] != '"') {
                    if (normalized[i] == '\\' && i + 1 < normalized.length) {
                        val esc = normalized[i + 1]
                        if (esc == '"' || esc == '\\' || esc == '$' || esc == '`') {
                            current.append(esc)
                        } else {
                            current.append('\\').append(esc)
                        }
                        i += 2
                    } else {
                        current.append(normalized[i])
                        i++
                    }
                }
                if (i < normalized.length && normalized[i] == '"') i++
            }
            c == '\\' && i + 1 < normalized.length -> {
                hasTokenChars = true
                current.append(normalized[i + 1])
                i += 2
            }
            else -> {
                hasTokenChars = true
                current.append(c)
                i++
            }
        }
    }
    if (hasTokenChars) {
        tokens.add(current.toString())
    }
    return tokens
}

internal fun parsePastedAuthOrCurlInput(rawInput: String): ParsedManualAuthInput {
    val cleaned = rawInput
        .replace("\u200B", "")
        .replace("\uFEFF", "")
        .trim()
    if (cleaned.isEmpty()) return ParsedManualAuthInput()

    // 1. Callback URL: discourse://auth_redirect?... or lindo://auth_redirect?...
    val callbackMatch = Regex("""(?i)\b((?:discourse|lindo)://auth_redirect[^\s"'`<>]*)""").find(cleaned)
    if (callbackMatch != null) {
        return ParsedManualAuthInput(callbackUrl = callbackMatch.groupValues[1].trim())
    }

    // 2. Browser DevTools Copy as cURL (bash / cmd / PowerShell) or PowerShell Invoke-WebRequest
    val lowerStart = cleaned.lowercase()
    val looksLikeCurl = lowerStart.startsWith("curl ") ||
        lowerStart.startsWith("curl\t") ||
        lowerStart.startsWith("curl\n") ||
        lowerStart.startsWith("curl\r") ||
        lowerStart.startsWith("curl.exe ") ||
        lowerStart.startsWith("curl\"") ||
        lowerStart.startsWith("curl'") ||
        Regex("""(?:^|\s)(?:-H|--header|-b|--cookie)\s""").containsMatchIn(cleaned)
    if (looksLikeCurl) {
        val tokens = tokenizeCurlCommand(cleaned)
        val cookieParts = ArrayList<String>()
        var extractedUa: String? = null
        var i = 0
        while (i < tokens.size) {
            val tok = tokens[i]
            when {
                tok == "-H" || tok == "--header" -> {
                    val headerVal = tokens.getOrNull(i + 1).orEmpty()
                    i += 2
                    val colonIdx = headerVal.indexOf(':')
                    if (colonIdx > 0) {
                        val hName = headerVal.substring(0, colonIdx).trim().lowercase()
                        val hValue = headerVal.substring(colonIdx + 1).trim()
                        if (hName == "cookie" && hValue.isNotEmpty()) {
                            cookieParts.add(hValue)
                        } else if (hName == "user-agent" && hValue.isNotEmpty()) {
                            extractedUa = hValue
                        }
                    }
                }
                tok.startsWith("--header=") -> {
                    val headerVal = tok.removePrefix("--header=")
                    val colonIdx = headerVal.indexOf(':')
                    if (colonIdx > 0) {
                        val hName = headerVal.substring(0, colonIdx).trim().lowercase()
                        val hValue = headerVal.substring(colonIdx + 1).trim()
                        if (hName == "cookie" && hValue.isNotEmpty()) {
                            cookieParts.add(hValue)
                        } else if (hName == "user-agent" && hValue.isNotEmpty()) {
                            extractedUa = hValue
                        }
                    }
                    i++
                }
                tok == "-b" || tok == "--cookie" -> {
                    val cVal = tokens.getOrNull(i + 1).orEmpty().trim()
                        .replace(Regex("""^(?i)cookie\s*:\s*"""), "")
                        .trim()
                    i += 2
                    if (cVal.contains('=')) {
                        cookieParts.add(cVal)
                    }
                }
                tok.startsWith("--cookie=") -> {
                    val cVal = tok.removePrefix("--cookie=").trim()
                        .replace(Regex("""^(?i)cookie\s*:\s*"""), "")
                        .trim()
                    if (cVal.contains('=')) {
                        cookieParts.add(cVal)
                    }
                    i++
                }
                tok == "-A" || tok == "--user-agent" -> {
                    val ua = tokens.getOrNull(i + 1).orEmpty().trim()
                    i += 2
                    if (ua.isNotEmpty()) extractedUa = ua
                }
                tok.startsWith("--user-agent=") -> {
                    val ua = tok.removePrefix("--user-agent=").trim()
                    if (ua.isNotEmpty()) extractedUa = ua
                    i++
                }
                else -> i++
            }
        }
        val mergedCookies = cookieParts.joinToString("; ").takeIf { it.isNotBlank() }
        if (mergedCookies != null || extractedUa != null) {
            return ParsedManualAuthInput(cookieHeader = mergedCookies, userAgent = extractedUa)
        }
    }

    if (cleaned.contains("System.Net.Cookie", ignoreCase = true) || cleaned.contains("Invoke-WebRequest", ignoreCase = true)) {
        val psCookies = Regex("""System\.Net\.Cookie\(\s*"([^"]+)"\s*,\s*"([^"]*)"\s*""", RegexOption.IGNORE_CASE)
            .findAll(cleaned)
            .map { "${it.groupValues[1]}=${it.groupValues[2]}" }
            .toList()
        val psUa = Regex("""-UserAgent\s+"([^"]+)"""", RegexOption.IGNORE_CASE).find(cleaned)?.groupValues?.getOrNull(1)?.trim()
        if (psCookies.isNotEmpty() || !psUa.isNullOrBlank()) {
            return ParsedManualAuthInput(
                cookieHeader = psCookies.joinToString("; ").takeIf { it.isNotBlank() },
                userAgent = psUa
            )
        }
    }

    // 3. Raw HTTP headers (Cookie: ... / User-Agent: ...) or semicolon cookie pairs
    var headerUa: String? = null
    val headerCookies = ArrayList<String>()
    val rawLines = cleaned.lines().map { it.trim() }.filter { it.isNotEmpty() }
    val hasExplicitHeaderLines = rawLines.any {
        it.startsWith("cookie:", ignoreCase = true) || it.startsWith("user-agent:", ignoreCase = true)
    }
    if (hasExplicitHeaderLines) {
        for (line in rawLines) {
            when {
                line.startsWith("cookie:", ignoreCase = true) -> {
                    val v = line.substringAfter(':').trim().trim('"', '\'', '`').trim()
                    if (v.isNotEmpty()) headerCookies.add(v)
                }
                line.startsWith("user-agent:", ignoreCase = true) -> {
                    val v = line.substringAfter(':').trim().trim('"', '\'', '`').trim()
                    if (v.isNotEmpty()) headerUa = v
                }
            }
        }
        val merged = headerCookies.joinToString("; ").takeIf { it.isNotBlank() }
        if (merged != null || headerUa != null) {
            return ParsedManualAuthInput(cookieHeader = merged, userAgent = headerUa)
        }
    }

    val unquoted = cleaned.let { s ->
        when {
            s.length >= 2 && s.first() == '\'' && s.last() == '\'' -> s.substring(1, s.length - 1).trim()
            s.length >= 2 && s.first() == '"' && s.last() == '"' -> s.substring(1, s.length - 1).trim()
            s.length >= 2 && s.first() == '`' && s.last() == '`' -> s.substring(1, s.length - 1).trim()
            else -> s
        }
    }.replace(Regex("""^(?i)cookie\s*:\s*"""), "").trim()

    if (unquoted.isNotEmpty() && !unquoted.contains("://")) {
        if (unquoted.contains('=')) {
            val normalizedPairs = unquoted
                .replace(Regex("""[\r\n]+"""), "; ")
                .split(';')
                .map { it.trim() }
                .filter { part ->
                    val eq = part.indexOf('=')
                    eq > 0 && part.substring(0, eq).trim().matches(Regex("""[A-Za-z0-9_.-]+"""))
                }
            if (normalizedPairs.isNotEmpty()) {
                return ParsedManualAuthInput(cookieHeader = normalizedPairs.joinToString("; "))
            }
        } else if (unquoted.length >= 16 && unquoted.none { it.isWhitespace() }) {
            // 4. Bare _t token
            return ParsedManualAuthInput(
                cookieHeader = "_t=$unquoted",
                bareToken = unquoted
            )
        }
    }

    return ParsedManualAuthInput()
}

internal fun AuthenticatedUserProfile.matchesIdentity(serverId: Int?, serverName: String): Boolean =
    if (serverId != null && userId > 0) userId == serverId else username.equals(serverName, ignoreCase = true)


data class UserAccountPreferencesSnapshot(
    val username: String,
    val displayName: String,
    val email: String,
    val bioRaw: String,
    val title: String,
    val location: String,
    val website: String,
    val trustLevel: Int,
    val createdAtText: String,
    val twoFactorEnabled: Boolean?,
    val hideProfileAndPresence: Boolean,
    val allowPrivateMessages: Boolean,
    val activeDeviceCount: Int? = null,
    val associatedAccounts: List<String> = emptyList(),
    val availableTitles: List<String> = emptyList(),
    val options: Map<String, Int> = emptyMap(),
    val canEditBio: Boolean = false
)

data class FollowUserEntry(
    val id: Int,
    val username: String,
    val displayName: String,
    val avatarUrl: String,
    val animatedAvatar: String? = null,
    val title: String = "",
    val trustLevel: Int? = null,
    val isFollowing: Boolean = false
)

data class CommunityAboutData(
    val title: String,
    val description: String,
    val topicCount: Int,
    val postCount: Int,
    val userCount: Int,
    val activeUsers7Days: Int,
    val activeUsers30Days: Int,
    val likeCount: Int,
    val admins: List<FollowUserEntry>,
    val moderators: List<FollowUserEntry>
)

/**
 * 跨平台媒体文件选择器与 WebView Multipart 桥接器
 */
object PlatformMediaPicker {
    var launchPicker: ((mimeType: String, onPicked: (fileName: String, mimeType: String, bytes: ByteArray) -> Unit) -> Unit)? = null
    var webViewBinaryUploadExecutor: (suspend (fileName: String, mimeType: String, bytes: ByteArray) -> Pair<Int, String>?)? = null
    var webViewUploadExecutor: (suspend (fileName: String, mimeType: String, base64Bytes: String) -> Pair<Int, String>?)? = null
}

data class UploadedMediaResult(
    val originalFilename: String,
    val shortUrl: String,
    val fullUrl: String,
    val width: Int,
    val height: Int,
    val humanFilesize: String,
    val isImage: Boolean,
    val markdownSnippet: String,
    val uploadId: Long? = null
)

data class MentionCandidate(
    val handle: String,
    val displayName: String,
    val avatarUrl: String,
    val isGroup: Boolean
)

typealias TopicPollSnapshot = LinuxDoRepository.PollVoteSnapshot

data class RemoteDraftLookup(
    val sequence: Int,
    val draft: CloudDraftItem?
)

data class CloudDraftItem(
    val draftKey: String,
    val sequence: Int,
    val title: String,
    val excerpt: String,
    val topicId: Int,
    val createdAtText: String,
    val raw: String = "",
    val categoryId: Int? = null,
    val tags: List<String> = emptyList(),
    val replyToPostNumber: Int? = null,
    val action: String = CloudDraftKind.TOPIC_REPLY.wireAction,
    val postId: Int? = null,
    val sequenceKnown: Boolean = true,
    val recipients: String = ""
)
