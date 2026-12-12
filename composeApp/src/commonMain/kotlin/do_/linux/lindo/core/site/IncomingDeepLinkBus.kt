package do_.linux.lindo.core.site

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/**
 * Android App Links (`https://linux.do/...`) 深链总线（论坛 #174）
 */
object IncomingDeepLinkBus {
    private val allowedHostRegex =
        Regex("""^https?://(?:www\.)?linux\.do(?:/.*)?$""", RegexOption.IGNORE_CASE)

    var pendingUrl by mutableStateOf<String?>(null)
        private set

    fun isSupportedForumLink(rawUrl: String?): Boolean {
        val trimmed = rawUrl?.trim().orEmpty()
        return trimmed.isNotEmpty() && allowedHostRegex.matches(trimmed)
    }

    fun dispatch(rawUrl: String?): Boolean {
        val trimmed = rawUrl?.trim().orEmpty()
        if (!isSupportedForumLink(trimmed)) return false
        pendingUrl = trimmed
        return true
    }

    fun consume(): String? {
        val current = pendingUrl
        pendingUrl = null
        return current
    }

    fun resetForTest() {
        pendingUrl = null
    }
}
