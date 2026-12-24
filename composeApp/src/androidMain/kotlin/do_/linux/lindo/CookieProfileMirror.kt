// @contract
// Owned state:    none (cookie parsing, preloaded user guard, deep-link finalizer, customization mirror)
// Inputs/Events:  getAllCookieValues, getCookieValue, hasCookieNamed, shouldApplyPreloadedWebUser, finalizeIncomingAuthDeepLink, persist/restoreAndroidCommunityCustomization
// Forbidden:      owning WebView instances or logging raw cookie values
// Log tag:        [android.cookie_mirror]
// Targeted test:  scripts/fast-verify.sh --compose-only

package do_.linux.lindo

import do_.linux.lindo.ui.PlatformSessionRecovery
import coil3.disk.directory
import do_.linux.lindo.core.network.SavedAccounts
import do_.linux.lindo.core.network.AccountSessionGate

import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.Color
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebResourceError
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import android.provider.OpenableColumns
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.compose.BackHandler
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.browser.customtabs.CustomTabColorSchemeParams
import androidx.browser.customtabs.CustomTabsIntent
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.zIndex
import do_.linux.lindo.core.network.AndroidVerificationEnginePolicy
import do_.linux.lindo.core.network.AuthenticatedUserProfile
import do_.linux.lindo.core.network.CF_MITIGATED_CHALLENGE_PREFIX
import do_.linux.lindo.core.network.CfClearanceAuthority
import do_.linux.lindo.core.network.CookieSentinel
import do_.linux.lindo.core.network.ForegroundChallenge429Action
import do_.linux.lindo.core.network.NetworkPolicyEngine
import do_.linux.lindo.core.network.VerifyPresentation
import do_.linux.lindo.core.network.WebPagePurpose
import do_.linux.lindo.core.network.isCompactBrowseWebUrl
import do_.linux.lindo.core.network.webPagePurpose
import do_.linux.lindo.core.network.webPageToolbarLabel
import do_.linux.lindo.core.network.NetworkRecoveryPolicy
import do_.linux.lindo.core.network.LinuxDoRepository
import do_.linux.lindo.core.network.PlatformMediaPicker
import do_.linux.lindo.core.network.QrLoginManager
import do_.linux.lindo.core.network.UserApiKeyAuthManager
import do_.linux.lindo.core.network.accountCookieSnapshot
import do_.linux.lindo.core.network.sanitizeAndroidWebViewUserAgent
import do_.linux.lindo.ui.PlatformQrScanner
import do_.linux.lindo.core.site.LinuxDoSiteRules
import do_.linux.lindo.ui.AppAppearance
import do_.linux.lindo.ui.BrandThemeOption
import do_.linux.lindo.ui.LinDoIconBackground
import do_.linux.lindo.ui.BackNavigationBridge
import do_.linux.lindo.ui.LinDoReadRegressionPreview
import do_.linux.lindo.ui.LinDoApp
import do_.linux.lindo.ui.GuestStartup
import do_.linux.lindo.ui.GuestChoice
import do_.linux.lindo.ui.RecentSearches
import do_.linux.lindo.ui.AppLibrary
import do_.linux.lindo.ui.CommunityCustomization
import do_.linux.lindo.ui.CustomizationPreferences
import do_.linux.lindo.ui.DiscoverSection
import do_.linux.lindo.ui.LinDoBrandWordmark
import do_.linux.lindo.ui.LinDoMascotLoginTransitionView
import do_.linux.lindo.ui.LinDoLoadingIndicator
import do_.linux.lindo.ui.LinDoMascotGallery
import do_.linux.lindo.ui.LinDoMascotState
import do_.linux.lindo.ui.LinDoStatePanel
import do_.linux.lindo.ui.LocalLinDoDarkTheme
import do_.linux.lindo.ui.LocalPalette
import do_.linux.lindo.ui.LinDoWelcomeScreen
import do_.linux.lindo.ui.VerificationModalScaffold
import do_.linux.lindo.ui.WebModalInlineBanner
import do_.linux.lindo.ui.buildLinDoPalette
import do_.linux.lindo.ui.verificationModalSurfaceColor
import do_.linux.lindo.core.connect.ScreenTrackEngine
import do_.linux.lindo.core.connect.UserPresenceService
import do_.linux.lindo.core.copy.DebugPreviewScene
import do_.linux.lindo.core.copy.LinDoAuthCopy
import do_.linux.lindo.core.copy.LinDoCommonCopy
import do_.linux.lindo.core.copy.LinDoMessagesCopy
import do_.linux.lindo.core.copy.LinDoNetworkCopy
import do_.linux.lindo.core.diagnostics.DiagnosticCategory
import do_.linux.lindo.core.diagnostics.LinDoDiagnosticLogger
import do_.linux.lindo.core.update.AppUpdateManager
import do_.linux.lindo.ui.PlatformWebLoginHost
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import kotlin.coroutines.resume
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONObject
import org.json.JSONArray
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.cancel

internal fun getAllCookieValues(rawCookieHeader: String?, targetName: String): List<String> {
    if (rawCookieHeader.isNullOrBlank()) return emptyList()
    val values = mutableListOf<String>()
    rawCookieHeader.split(';').forEach { segment ->
        val trimmed = segment.trim()
        val eq = trimmed.indexOf('=')
        if (eq > 0) {
            val name = trimmed.substring(0, eq).trim()
            if (name == targetName) {
                trimmed.substring(eq + 1).trim().takeIf { it.isNotEmpty() }?.let { values += it }
            }
        }
    }
    return values
}

internal fun getCookieValue(rawCookieHeader: String?, targetName: String): String? {
    return getAllCookieValues(rawCookieHeader, targetName).lastOrNull()
}

internal fun hasCookieNamed(rawCookieHeader: String?, targetName: String): Boolean {
    val v = getCookieValue(rawCookieHeader, targetName) ?: return false
    return !(targetName == "_t" && v == "demo_session_token")
}

internal fun shouldApplyPreloadedWebUser(
    capturedGeneration: Long,
    currentGeneration: Long,
    accountSwitchBusy: Boolean,
    rawCookies: String,
    accountTransportBlocked: Boolean = false,
    boundWebViewGeneration: Long = 0L,
    currentWebViewGeneration: Long = 0L
): Boolean =
    capturedGeneration == currentGeneration &&
        boundWebViewGeneration == currentWebViewGeneration &&
        !accountSwitchBusy &&
        !accountTransportBlocked &&
        hasCookieNamed(rawCookies, "_t")

internal fun finalizeIncomingAuthDeepLink(
    clearPendingRsa: Boolean,
    isAuthorized: Boolean,
    prefs: KeystorePreferences,
    persistSession: () -> Unit
) {
    if (clearPendingRsa) {
        prefs.clearTransientUnreadable("pending_rsa_priv_b64", "pending_rsa_nonce")
        prefs.edit()
            .remove("pending_rsa_priv_b64")
            .remove("pending_rsa_nonce")
            .apply()
    }
    if (isAuthorized) {
        persistSession()
    }
}

internal fun logSessionCookieClear(reason: String) {
    LinDoDiagnosticLogger.info(DiagnosticCategory.AUTH, "CookieSweep",
        "Clearing browser session cookies (reason=$reason, sessionGen=${UserApiKeyAuthManager.sessionGeneration})")
}

internal fun csrfOwnerTag(rawCookieHeader: String?): String {
    val t = getCookieValue(rawCookieHeader, "_t")?.takeUnless { it == "demo_session_token" }.orEmpty()
    val fs = getCookieValue(rawCookieHeader, "_forum_session").orEmpty()
    return if (t.isEmpty() && fs.isEmpty()) "" else "${t.hashCode()}_${t.length}_${fs.hashCode()}_${fs.length}"
}

internal fun releaseNativeWebView(view: WebView, rendererGone: Boolean = false) {
    if (!NativeWebViewReleaseGuard.tryClaimRelease(view)) return
    MainActivity.postOnCookieIo { runCatching { MainActivity.currentWebViewCookieManager().flush() } }
    runCatching { view.visibility = View.GONE }
    runCatching { view.onPause() }
    runCatching { androidx.core.view.ViewCompat.setOnApplyWindowInsetsListener(view, null) }
    runCatching { (view.parent as? ViewGroup)?.removeView(view) }
    if (!rendererGone) {
        runCatching { view.stopLoading() }
        runCatching { view.setDownloadListener(null) }
        runCatching { view.removeJavascriptInterface("LinDoJsBridge") }
        runCatching { view.webChromeClient = null }
        runCatching { view.webViewClient = WebViewClient() }
        runCatching { view.loadUrl("about:blank") }
        runCatching { view.removeAllViews() }
    }
    runCatching { view.destroy() }
}

internal fun persistAndroidCommunityCustomization(
    prefs: SharedPreferences,
    custom: CustomizationPreferences
) {
    prefs.edit()
        .putBoolean("ui_show_home_motto", custom.showHomeMotto)
        .putBoolean("ui_keep_open_topics", custom.keepOpenTopics)
        .putBoolean("ui_auto_open_first_topic", custom.autoOpenFirstTopic)
        .putBoolean("ui_remember_reading_floor", custom.rememberReadingFloor)
        .putString("ui_nav_order", custom.navOrder.joinToString(",") { it.name })
        .putString("ui_discover_section_order", DiscoverSection.serialize(custom.discoverSectionOrder))
        .putBoolean("ui_hide_mascot", custom.hideMascot)
        .putBoolean("ui_expand_floor_replies_by_default", custom.expandFloorRepliesByDefault)
        .putBoolean("ui_show_exact_post_time", custom.showExactPostTime)
        .putBoolean("ui_compact_adjacent_reply_quote", custom.compactAdjacentReplyQuote)
        .putBoolean("ui_floating_refresh_button", custom.floatingRefreshButton)
        .putBoolean("ui_floating_refresh_on_right", custom.floatingRefreshOnRight)
        .putFloat("ui_floating_refresh_y_ratio", custom.floatingRefreshYRatio)
        .putBoolean("ui_vertical_floor_scrubber", custom.verticalFloorScrubber)
        .putBoolean("ui_flat_post_stream_layout", custom.flatPostStreamLayout)
        .putBoolean("ui_quick_silent_bookmark", custom.quickSilentBookmark)
        .putBoolean("ui_show_post_signatures", custom.showPostSignatures)
        .putBoolean("ui_play_animated_signatures", custom.playAnimatedSignatures)
        .putString("ui_reader_font_family", custom.readerFontFamily)
        .putInt("ui_reader_font_step", custom.readerFontStep)
        .putString("ui_reader_width_mode", custom.readerWidthMode)
        .putString("ui_reader_paper_mode", custom.readerPaperMode)
        .putBoolean("ui_open_external_links_in_app_tab", custom.openExternalLinksInAppTab)
        .putBoolean("ui_lock_phone_portrait", custom.lockPhonePortrait)
        .putBoolean("ui_pending_feed_new_topics_only", custom.pendingFeedNewTopicsOnly)
        .putString("ui_color_scheme_preset", custom.colorSchemePreset.key)
        .putString("ui_default_feed_sort", custom.defaultFeedSort)
        .putBoolean("ui_quick_immersive_reader", custom.quickImmersiveReader)
        .putBoolean("ui_default_immersive_reader", custom.defaultImmersiveReader)
        .apply()
}

internal fun restoreAndroidCommunityCustomization(prefs: SharedPreferences) {
    CommunityCustomization.restore(
        showMotto = prefs.getBoolean("ui_show_home_motto", false),
        keepTopics = prefs.getBoolean("ui_keep_open_topics", false),
        order = prefs.getString("ui_nav_order", null),
        autoOpenFirstTopic = prefs.getBoolean("ui_auto_open_first_topic", false),
        rememberReadingFloor = true,
        discoverSectionOrder = prefs.getString("ui_discover_section_order", null),
        hideMascot = prefs.getBoolean("ui_hide_mascot", false),
        floatingRefreshButton = prefs.getBoolean("ui_floating_refresh_button", false),
        floatingRefreshOnRight = prefs.getBoolean("ui_floating_refresh_on_right", true),
        floatingRefreshYRatio = prefs.getFloat("ui_floating_refresh_y_ratio", do_.linux.lindo.ui.FLOATING_REFRESH_DEFAULT_Y_RATIO),
        verticalFloorScrubber = prefs.getBoolean("ui_vertical_floor_scrubber", false),
        expandFloorRepliesByDefault = prefs.getBoolean("ui_expand_floor_replies_by_default", false),
        showExactPostTime = prefs.getBoolean("ui_show_exact_post_time", false),
        compactAdjacentReplyQuote = true,
        flatPostStreamLayout = prefs.getBoolean("ui_flat_post_stream_layout", false),
        quickSilentBookmark = prefs.getBoolean("ui_quick_silent_bookmark", false),
        showPostSignatures = prefs.getBoolean("ui_show_post_signatures", true),
        playAnimatedSignatures = prefs.getBoolean("ui_play_animated_signatures", true),
        readerFontFamily = prefs.getString("ui_reader_font_family", "sans") ?: "sans",
        readerFontStep = prefs.getInt("ui_reader_font_step", 0),
        readerWidthMode = prefs.getString("ui_reader_width_mode", "standard") ?: "standard",
        readerPaperMode = prefs.getString("ui_reader_paper_mode", "theme") ?: "theme",
        openExternalLinksInAppTab = prefs.getBoolean("ui_open_external_links_in_app_tab", true),
        lockPhonePortrait = prefs.getBoolean("ui_lock_phone_portrait", false),
        pendingFeedNewTopicsOnly = prefs.getBoolean("ui_pending_feed_new_topics_only", false),
        colorSchemePreset = prefs.getString("ui_color_scheme_preset", null),
        defaultFeedSort = prefs.getString("ui_default_feed_sort", null),
        quickImmersiveReader = prefs.getBoolean("ui_quick_immersive_reader", true),
        defaultImmersiveReader = prefs.getBoolean("ui_default_immersive_reader", false)
    )
}

