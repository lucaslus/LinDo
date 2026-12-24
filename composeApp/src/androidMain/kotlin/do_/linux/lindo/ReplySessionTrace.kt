package do_.linux.lindo

import android.webkit.CookieManager
import android.webkit.WebView
import android.util.Base64
import androidx.webkit.Profile
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import do_.linux.lindo.core.diagnostics.DiagnosticCategory
import do_.linux.lindo.core.diagnostics.LinDoDiagnosticLogger
import do_.linux.lindo.core.session.UserApiKeyAuthManager
import java.security.MessageDigest

internal typealias ReplyCookieDigests = Map<String, List<String>>

/** Read-only observations at the reply URL, scoped to this Activity's most recent verification window. */
internal class ReplySessionTrace {
    private val names = listOf("_t", "_forum_session", "_rt", "cf_clearance")
    private data class Snapshot(
        val profile: String?,
        val viewId: Int,
        val accountGeneration: Long,
        val cookies: ReplyCookieDigests?
    )
    private data class Verified(val window: Long, val snapshot: Snapshot)
    private var verified: Verified? = null

    internal class Browser(
        val view: WebView?,
        val profile: String?,
        val manager: CookieManager?,
        val accountGeneration: Long,
        val window: Long?
    )

    // WebViewCompat must inspect the selected view on its UI thread.
    private fun browser(view: WebView?): Browser {
        val profile = runCatching {
            if (view == null) return@runCatching null
            if (WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)) {
                val actual = WebViewCompat.getProfile(view)
                actual.name to actual.cookieManager
            } else Profile.DEFAULT_PROFILE_NAME to CookieManager.getInstance()
        }.getOrNull()
        return Browser(view, profile?.first, profile?.second, UserApiKeyAuthManager.sessionGeneration, verified?.window)
    }

    fun prepareReply(view: WebView?): Browser? = if (verified != null) browser(view) else null

    fun readCookies(browser: Browser): ReplyCookieDigests? {
        val manager = browser.manager ?: return null
        return runCatching {
            val header = manager.getCookie("https://linux.do/posts.json").orEmpty()
            val digest = MessageDigest.getInstance("SHA-256")
            header.split(';').map { it.trim() }
                .filter { '=' in it && it.substringBefore('=') in names }
                .groupBy({ it.substringBefore('=') }) { pair ->
                    Base64.encodeToString(digest.digest(pair.substringAfter('=').toByteArray()), Base64.NO_WRAP)
                }
        }.getOrNull()
    }

    fun windowCompleted(window: Long, view: WebView?) {
        val actual = browser(view)
        val s = Snapshot(actual.profile, System.identityHashCode(view), actual.accountGeneration, readCookies(actual))
        verified = Verified(window, s)
        LinDoDiagnosticLogger.info(DiagnosticCategory.AUTH, "ReplySession",
            "Window completed (window=$window, view=${s.viewId}, profile=${s.profile ?: "unknown"}, accountGen=${s.accountGeneration}, cookiesRead=${s.cookies != null})")
    }

    fun beforeDispatch(view: WebView, sampled: Browser?, cookies: ReplyCookieDigests?,
                       request: String, generation: Long) {
        val baseline = verified
        if (baseline == null) {
            LinDoDiagnosticLogger.info(DiagnosticCategory.AUTH, "ReplySession",
                "Before reply (window=none_in_activity, request=$request, view=${System.identityHashCode(view)}, webViewGen=$generation, profile=${browser(view).profile ?: "unknown"})")
            return
        }
        val current = if (sampled != null && sampled.view === view && sampled.window == baseline.window &&
            sampled.accountGeneration == UserApiKeyAuthManager.sessionGeneration) {
            Snapshot(sampled.profile, System.identityHashCode(view), sampled.accountGeneration, cookies)
        } else {
            // A rebuild or another completion happened while queued. Attribute the observation to the final view.
            val actual = browser(view)
            Snapshot(actual.profile, System.identityHashCode(view), actual.accountGeneration, readCookies(actual))
        }
        val previous = baseline.snapshot
        val changes = names.joinToString(", ") { name ->
            val before = previous.cookies?.get(name)
            val after = current.cookies?.get(name)
            val state = when {
                previous.cookies == null || current.cookies == null -> "unknown"
                before == null && after == null -> "absent"
                before == null -> "appeared"
                after == null -> "missing"
                before != after -> "changed"
                else -> "same"
            }
            "${name}State=$state"
        }
        LinDoDiagnosticLogger.info(DiagnosticCategory.AUTH, "ReplySession",
            "Before reply (window=${baseline.window}, request=$request, view=${current.viewId}, webViewGen=$generation, profile=${current.profile ?: "unknown"}, accountGen=${current.accountGeneration}, $changes)")
    }
}
