// @contract
// Owned state:    none (cookie parsing, preloaded user guard, deep-link finalizer, customization mirror)
// Inputs/Events:  getAllCookieValues, getCookieValue, hasCookieNamed, shouldApplyPreloadedWebUser, finalizeIncomingAuthDeepLink, persist/restoreAndroidCommunityCustomization
// Forbidden:      owning WebView instances or logging raw cookie values
// Log tag:        [android.cookie_mirror]
// Targeted test:  scripts/fast-verify.sh --compose-only

package do_.linux.lindo


import android.content.SharedPreferences
import android.view.View
import android.view.ViewGroup
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import do_.linux.lindo.core.session.UserApiKeyAuthManager
import do_.linux.lindo.ui.CommunityCustomization
import do_.linux.lindo.ui.CustomizationPreferences
import do_.linux.lindo.ui.DiscoverSection
import do_.linux.lindo.core.diagnostics.DiagnosticCategory
import do_.linux.lindo.core.diagnostics.LinDoDiagnosticLogger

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
        .putBoolean("ui_show_feed_created_time", custom.showFeedCreatedTime)
        .putBoolean("ui_show_feed_bookmark_badge", custom.showFeedBookmarkBadge)
        .putBoolean("ui_show_feed_topic_excerpt", custom.showFeedTopicExcerpt)
        .putBoolean("ui_hide_avatars", custom.hideAvatars)
        .putBoolean("ui_focus_scroll_auto_hide", custom.focusScrollAutoHide)
        .putBoolean("ui_enable_message_notifications", custom.enableMessageNotifications)
        .apply()
}

internal fun restoreAndroidCommunityCustomization(prefs: SharedPreferences) {
    CommunityCustomization.restore(
        showMotto = prefs.getBoolean("ui_show_home_motto", false),
        keepTopics = prefs.getBoolean("ui_keep_open_topics", false),
        order = prefs.getString("ui_nav_order", null),
        autoOpenFirstTopic = prefs.getBoolean("ui_auto_open_first_topic", false),
        rememberReadingFloor = prefs.getBoolean("ui_remember_reading_floor", true),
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
        defaultImmersiveReader = prefs.getBoolean("ui_default_immersive_reader", false),
        showFeedCreatedTime = prefs.getBoolean("ui_show_feed_created_time", false),
        showFeedBookmarkBadge = prefs.getBoolean("ui_show_feed_bookmark_badge", false),
        showFeedTopicExcerpt = prefs.getBoolean("ui_show_feed_topic_excerpt", false),
        hideAvatars = prefs.getBoolean("ui_hide_avatars", false),
        focusScrollAutoHide = prefs.getBoolean("ui_focus_scroll_auto_hide", false),
        enableMessageNotifications = prefs.getBoolean("ui_enable_message_notifications", true)
    )
}

