// @contract
// Owned state:    none (MainActivity extension functions / modal composable; state remains on MainActivity)
// Inputs/Events:  replaceAccountCookies, restoredProfile, restorePendingTimingsForActiveAccount, restoreSessionFromDisk, clearBrowserSessionCookies, ensureAuthCookies*, persistSessionToDisk
// Forbidden:      changing lock/mutex acquisition order or lifecycle callback sequence
// Log tag:        [store.session]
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


internal suspend fun MainActivity.replaceAccountCookies(raw: String) {
    withContext(Dispatchers.Main) {
        releaseParkedLoginWebView("switch_account")
        prefs.clearTransientUnreadable(
            "raw_cookies",
            "api_key",
            "pending_rsa_priv_b64",
            "pending_rsa_nonce",
            "composer_drafts"
        )
        composerDraftsDeferredForKeystore = false
        passedWebSession = null
        clearTempPreVerifyCfBackup()
        PlatformSessionRecovery.forumConnection.reset()
    }
    MainActivity.runOnCookieIo {
        val cm = MainActivity.currentWebViewCookieManager()
        clearBrowserSessionCookies(cm, "switch_account")
        suspend fun setWithTimeout(origin: String, value: String, timeoutMs: Long) {
            withTimeoutOrNull(timeoutMs) {
                suspendCancellableCoroutine<Unit> { continuation ->
                    cm.setCookie(origin, value) { if (continuation.isActive) continuation.resume(Unit) }
                }
            }
        }
        for (host in listOf("linux.do", "connect.linux.do", "credit.linux.do", "cdk.linux.do", "hub.linux.do", "lottery.linux.do")) {
            val origin = "https://$host"
            val names = cm.getCookie(origin).orEmpty().split(';').map { it.trim().substringBefore('=') }.toSet() + setOf("_t", "_forum_session")
            for (name in names.filter { it.isNotBlank() && it !in CookieSentinel.cfTrustCookieNames }) {
                setWithTimeout(origin, "$name=; Max-Age=0; Path=/; Secure; HttpOnly", 3_000L)
                setWithTimeout(origin, "$name=; Max-Age=0; Domain=$host; Path=/; Secure; HttpOnly", 3_000L)
                setWithTimeout(origin, "$name=; Max-Age=0; Domain=.$host; Path=/; Secure; HttpOnly", 3_000L)
            }
        }
        raw.split(';').map { it.trim() }.filter { it.substringBefore('=') in setOf("_t", "_forum_session") }.forEach {
            val attr = if (it.startsWith("_t=")) {
                "Path=/; Max-Age=5184000; Secure; HttpOnly; SameSite=Lax"
            } else {
                "Path=/; Secure; HttpOnly; SameSite=Lax"
            }
            setWithTimeout("https://linux.do", "$it; $attr", 5_000L)
        }
        cm.flush()
        val expected = getCookieValue(raw, "_t").orEmpty()
        check(getCookieValue(cm.getCookie("https://linux.do"), "_t").orEmpty() == expected) { "Account cookie replacement failed" }
    }
    withContext(Dispatchers.Main) {
        check(rebuildApiWebView(reason = "account_changed", force = true)) { "Account transport did not become ready" }
    }
}

// Optional settings and WebView initialization must not abort account restoration.
// Do not log exception messages here. They may contain preference values.
internal inline fun <T> restorePart(part: String, read: () -> T): T? = try {
    read()
} catch (e: Exception) {
    LinDoDiagnosticLogger.warn(DiagnosticCategory.AUTH, "SessionRestore",
        "Could not read $part (${e.javaClass.simpleName})")
    null
}

internal fun MainActivity.restoredProfile(username: String): AuthenticatedUserProfile = restorePart("profile metadata") {
    val displayName = prefs.getString("display_name", null)
    val avatarTemplate = prefs.getString("avatar_template", null)
    val trustLevel = prefs.getInt("trust_level", 1)
    val userId = prefs.getInt("user_id", 0)
    val userTitle = prefs.getString("user_title", null)

    AuthenticatedUserProfile(
        userId = userId,
        username = username,
        displayName = displayName ?: username,
        avatarTemplate = avatarTemplate.orEmpty(),
        animatedAvatar = prefs.getString("animated_avatar", null),
        userTitle = userTitle,
        canUseTemplates = if (prefs.contains("can_use_templates")) prefs.getBoolean("can_use_templates", false) else null,
        trustLevel = trustLevel
    ).sanitized()
} ?: AuthenticatedUserProfile(userId = 0, username = username, displayName = username)

internal fun MainActivity.restorePendingTimingsForActiveAccount() {
    val owner = UserApiKeyAuthManager.currentUser?.username?.trim()
        ?.takeIf { it.isNotEmpty() && it != "linuxdo_user" }
        ?: run {
            lastRestoredTimingsOwnerKey = null
            return
        }
    val genKey = "${UserApiKeyAuthManager.sessionGeneration}:${owner.lowercase()}"
    if (lastRestoredTimingsOwnerKey == genKey) return
    lastRestoredTimingsOwnerKey = genKey
    val raw = runCatching { screenTrackPrefs.getString("pending_v1_${owner.lowercase()}", null) }.getOrNull()
    val restored = ScreenTrackEngine.restorePendingQueueJson(raw, owner)
    if (restored > 0) {
        LinDoDiagnosticLogger.info(
            DiagnosticCategory.NETWORK,
            "ScreenTrack",
            "Restored $restored pending Connect timing batch(es) for $owner"
        )
    }
}

internal fun MainActivity.restoreSessionFromDisk() {
    val userAgent = restorePart("WebView user agent") {
        val sanitizedUa = sanitizeAndroidWebViewUserAgent(WebSettings.getDefaultUserAgent(this))
        UserApiKeyAuthManager.customUserAgent = sanitizedUa
        UserApiKeyAuthManager.androidWebViewClientHintsBrand = "Android WebView"
        sanitizedUa
    }
    restorePart("client IDs") {
        val savedClientId = prefs.getString("client_id", null)
        if (!savedClientId.isNullOrBlank()) {
            UserApiKeyAuthManager.restoreClientId(savedClientId)
        } else {
            prefs.edit().putString("client_id", UserApiKeyAuthManager.getClientId()).apply()
        }
        val savedQrClientId = prefs.getString("qr_client_id", null)
        if (!savedQrClientId.isNullOrBlank()) {
            UserApiKeyAuthManager.restoreQrClientId(savedQrClientId)
        } else {
            prefs.edit().putString("qr_client_id", UserApiKeyAuthManager.getOrCreateQrClientId()).apply()
        }
    }
    restorePart("pending authorization") {
        // 恢复跳转到系统浏览器前生成的 RSA 私钥与 nonce
        val savedPendingPrivKey = prefs.getString("pending_rsa_priv_b64", null)
        val savedPendingNonce = prefs.getString("pending_rsa_nonce", null)
        UserApiKeyAuthManager.restorePendingPrivateKeyBase64(savedPendingPrivKey, savedPendingNonce, prefs.getLong("pending_rsa_created_at", 0L))
    }
    val browserCookies = restorePart("browser cookies") {
        val cookieManager = MainActivity.currentWebViewCookieManager()
        cookieManager.setAcceptCookie(true)
        cookieManager.getCookie("https://linux.do").orEmpty()
    }.orEmpty()
    val webKitCookies = restorePart("browser upgrade") {
        userAgent?.let {
            BrowserEnvironmentReset.prepareStartupCookies(
                applicationContext, browserCookies, it, prefs.getString("user_agent", null)
            ) {
                // Only read metadata on an environment change. The cleanup job rechecks strictly.
                MainActivity.clearanceInfos(MainActivity.currentWebViewCookieManager(), strict = false)
            }
        }
    } ?: browserCookies
    clearTempPreVerifyCfBackup()
    sessionRestoreIncomplete = restorePart("active session") {
        val savedApiKey = prefs.getString("api_key", null)
        val savedCookies = prefs.getString("raw_cookies", "").orEmpty()
        // Restore identity in memory even if the browser currently holds only non-login cookies.
        val authoritativeCookies = do_.linux.lindo.core.network.sessionCookiesForRestore(webKitCookies, savedCookies)

        val hasLiveCredentials = hasCookieNamed(authoritativeCookies, "_t") || !savedApiKey.isNullOrBlank()
        val username = restorePart("profile name") { prefs.getString("username", null) }
        val userProfile = when {
            !username.isNullOrBlank() && username != "linuxdo_user" -> restoredProfile(username)
            hasLiveCredentials -> SavedAccounts.profileForActiveLogin(
                prefs.getString("saved_accounts", null), savedCookies, authoritativeCookies, savedApiKey
            )
            else -> null
        }
        val effectiveProfile = if (
            shouldRestoreProfileDuringKeystoreTransient(
                hasLiveCredentials = hasLiveCredentials,
                hasTransientSessionSecretError = prefs.hasAnyTransientlyUnreadable("raw_cookies", "api_key")
            )
        ) {
            userProfile
        } else {
            LinDoDiagnosticLogger.warn(
                DiagnosticCategory.AUTH,
                "Keystore",
                "Deferring profile restoration while session secrets are transiently unreadable and no live credentials exist"
            )
            null
        }

        // Hydrate persisted cf_clearance issue timestamp inside restorePersistedSession BEFORE
        // onAuthStateChanged / syncHostSessionAuth fires so cold-start preserves real 10.5h age.
        val restoredCf = getCookieValue(authoritativeCookies, "cf_clearance")
        val savedCfHash = prefs.getString("cf_clearance_hash", null)
        val savedCfUpdatedAtMs = prefs.getLong("cf_clearance_updated_at_ms", 0L)
        val verifiedCfUpdatedAtMs = if (!restoredCf.isNullOrBlank() &&
            savedCfUpdatedAtMs > 0L &&
            !savedCfHash.isNullOrBlank() &&
            sha256HexString(restoredCf) == savedCfHash
        ) {
            savedCfUpdatedAtMs
        } else {
            null
        }
        UserApiKeyAuthManager.restorePersistedSession(
            profile = effectiveProfile,
            apiKey = savedApiKey,
            rawCookies = authoritativeCookies,
            cfClearanceUpdatedAtMs = verifiedCfUpdatedAtMs
        )
        fun tTag(header: String) = LinDoDiagnosticLogger.secretTag("t", getCookieValue(header, "_t"))
        LinDoDiagnosticLogger.info(DiagnosticCategory.AUTH, "SessionRestore",
            "process=${LinDoDiagnosticLogger.processTag} account=${LinDoDiagnosticLogger.accountTag()} gen=${UserApiKeyAuthManager.sessionGeneration} " +
                "diskT=${tTag(savedCookies)} browserT=${tTag(webKitCookies)} resolvedT=${tTag(authoritativeCookies)} " +
                "secretsDeferred=${prefs.hasAnyTransientlyUnreadable("raw_cookies", "api_key")} apiKeyPresent=${!savedApiKey.isNullOrBlank()}")
        // A disk-only token must first reach the session endpoint. Do not let a
        // public feed or an unread poll race to restore it on the first screen.
        if (effectiveProfile != null && !hasCookieNamed(webKitCookies, "_t")) {
            LinuxDoRepository.noteBrowserSessionLoss(
                getCookieValue(authoritativeCookies, "_t"), UserApiKeyAuthManager.sessionGeneration, sessionDenied = false
            )
        }
        true
    } != true
    restorePart("appearance") {
        // 恢复用户的阅读密度/字号、深色模式、动效与主题色偏好（默认官方黑白黄，标准字号默认 0.92f）
        UserApiKeyAuthManager.uiFontScale = AppAppearance.restoreFontScale(
            if (prefs.contains("ui_font_scale_v4")) prefs.getFloat("ui_font_scale_v4", 1f) else null,
            if (prefs.contains("ui_font_scale_v3")) prefs.getFloat("ui_font_scale_v3", 1f) else null,
            prefs.getFloat("ui_font_scale_v2", 0.92f)
        )
        UserApiKeyAuthManager.uiDarkTheme = prefs.getBoolean("ui_dark_theme", false)
        UserApiKeyAuthManager.uiEnableAnimations = prefs.getBoolean("ui_enable_animations", false)
        UserApiKeyAuthManager.uiThemeAccent = prefs.getString("ui_theme_accent", "WARM_ORANGE") ?: "WARM_ORANGE"
        UserApiKeyAuthManager.uiThemeStyle = prefs.getString("ui_theme_style", "STANDARD") ?: "STANDARD"
        restoreAndroidCommunityCustomization(prefs)
        UserApiKeyAuthManager.uiCompactFeed = prefs.getBoolean("ui_compact_feed", true)
        UserApiKeyAuthManager.uiHomeSearchExpanded = prefs.getBoolean("ui_home_search_expanded", true)
        // 移动端默认对半分栏：分隔线与折叠屏铰链对齐，仍可拖拽调整
        UserApiKeyAuthManager.uiSplitFraction = prefs.getFloat("ui_split_fraction", 0.5f).coerceIn(0.28f, 0.62f)
        UserApiKeyAuthManager.uiWideSplitEnabled = prefs.getBoolean("ui_wide_split", true)
    }
    restorePart("reading state") {
        LinuxDoRepository.restoreReadTopics(prefs.getString("read_topic_posts", null))
        do_.linux.lindo.core.site.TopicLastViewedFloorStore.restore(
            prefs.getString("topic_last_viewed_floors", null)
        )
        do_.linux.lindo.core.site.PinnedTopicsStore.restore(
            prefs.getString("pinned_topics", null)
        )
        do_.linux.lindo.core.network.NotificationReadCoordinator.restore(
            prefs.getString("notification_read_ledger", null)
        )
        do_.linux.lindo.core.network.ChatReadCoordinator.restore(
            prefs.getString("chat_read_ledger", null)
        )
        prefs.edit().remove("discourse_fp_plugin_url").apply()
    }
    restorePart("notification count") {
        if (UserApiKeyAuthManager.isAuthorized()) {
            prefs.getInt("unread_notifications", 0)
                .takeIf { it > 0 }
                ?.let { UserApiKeyAuthManager.updateCachedUnreadNotifications(it) }
        }
    }
}

internal suspend fun MainActivity.clearBrowserSessionCookies(
    cookieManager: CookieManager,
    reason: String,
    names: List<String> = listOf("_t", "_forum_session", "authentication_data", "_rt"),
    stillValid: () -> Boolean = { true }
) =
    withContext(MainActivity.cookieIoDispatcher) {
        logSessionCookieClear(reason)
        suspend fun expire(origin: String, cookieStr: String) = withTimeoutOrNull(3_000L) {
            if (!stillValid()) throw CancellationException("Session changed during cookie cleanup")
            suspendCancellableCoroutine<Unit> { cont ->
                cookieManager.setCookie(origin, cookieStr) {
                    if (cont.isActive) cont.resume(Unit)
                }
            }
        }
        for (origin in listOf("https://linux.do", "https://www.linux.do")) {
            for (name in names) {
                expire(origin, "$name=; Max-Age=0; Path=/; Secure; HttpOnly")
                expire(origin, "$name=; Max-Age=0; Path=/; Secure")
                expire(origin, "$name=; Max-Age=0; Domain=linux.do; Path=/; Secure; HttpOnly")
                expire(origin, "$name=; Max-Age=0; Domain=.linux.do; Path=/; Secure; HttpOnly")
                expire(origin, "$name=; Max-Age=0; Domain=.linux.do; Path=/; Secure")
            }
        }
        cookieManager.flush()
    }

internal suspend fun MainActivity.ensureAuthCookiesInWebKit(
    cookieManager: CookieManager, stage: String = "session_read", forSessionProbe: Boolean = false
): String {
    val generation = UserApiKeyAuthManager.sessionGeneration
    return authCookieRestoreMutex.withLock {
        ensureAuthCookiesLocked(cookieManager, stage, forSessionProbe, generation)
    }
}

internal suspend fun MainActivity.ensureAuthCookiesLocked(
    cookieManager: CookieManager, stage: String, forSessionProbe: Boolean, generation: Long
): String =
    withContext(MainActivity.cookieIoDispatcher) {
        fun stillCurrent() = MainActivity.activeInstance === this@ensureAuthCookiesLocked && generation == UserApiKeyAuthManager.sessionGeneration &&
            cookieManager === MainActivity.currentWebViewCookieManager() && !NetworkRecoveryPolicy.androidSigningIn &&
            !NetworkRecoveryPolicy.androidVerifying && !SavedAccounts.busy
        if (!stillCurrent()) return@withContext ""
        // 始终在专用 LindoCookieIo HandlerThread 上操作 CookieManager（零主线程 Binder/SQLite 竞争），
        // 并保持 Chromium CookieManager 原生管理 cf_clearance / __cf_bm / _cfuvid（保留真实 Partitioned / Expires 属性），严禁手动删改或合成重插。
        suspend fun setCanonicalHostCookie(value: String) {
            if (!stillCurrent()) throw CancellationException("Session changed before cookie restore")
            val ok = kotlinx.coroutines.withTimeoutOrNull(5_000L) {
                suspendCancellableCoroutine<Boolean> { continuation ->
                    cookieManager.setCookie("https://linux.do", value) { accepted ->
                        if (continuation.isActive) {
                            continuation.resume(accepted)
                        }
                    }
                }
            }
            if (ok != true) {
                throw IllegalStateException("Session cookie restore failed or timed out")
            }
        }
        var latestCookies = cookieManager.getCookie("https://linux.do").orEmpty()
        var tValues = getAllCookieValues(latestCookies, "_t").filter { it != "demo_session_token" }

        // 对齐桌面端 WKHTTPCookieStore 防覆盖保护：当账号已登录但单次 getCookie 未读到 _t 时，
        // 先短暂等待 120ms 重读一次，防止 Chromium CookieManager 在旋转写入新 _t 瞬间的瞬态空读把刚轮换的新 _t 误覆盖回旧快照！
        if (UserApiKeyAuthManager.isAuthorized() && tValues.isEmpty() && !NetworkRecoveryPolicy.androidSigningIn) {
            val snapshot = CookieSentinel.resolveWinningCookies()["_t"]?.value
            if (snapshot != null && !LinuxDoRepository.sessionReseedGuard.canRestore(snapshot, generation, forSessionProbe)) {
                return@withContext latestCookies
            }
            kotlinx.coroutines.delay(120L)
            if (!stillCurrent()) return@withContext ""
            latestCookies = cookieManager.getCookie("https://linux.do").orEmpty()
            tValues = getAllCookieValues(latestCookies, "_t").filter { it != "demo_session_token" }
        }
        observeRuntimeCookie(cookieManager, latestCookies, stage)

        // 1. 未登录 / 已过期状态下若 Chromium CookieManager 仍残留失效 _t，立即彻底清除，杜绝回流至 CookieSentinel 造成无限「登录已过期」
        if (!UserApiKeyAuthManager.isAuthorized()) {
            if (tValues.isNotEmpty()) {
                clearBrowserSessionCookies(cookieManager, "signed_out_cookie") { stillCurrent() && !UserApiKeyAuthManager.isAuthorized() }
                return@withContext cookieManager.getCookie("https://linux.do").orEmpty()
            }
            return@withContext latestCookies
        }

        // 2. 正常单条 _t 快路径（零额外写开销）
        if (tValues.size == 1) {
            return@withContext latestCookies
        }

        // 3. 检测到多条重复 _t（如旧 Domain=.linux.do 与新 Host-Only linux.do 并存）：优先选择 Host-Only 变体，清除全部重复并仅重写唯一胜出 _t！
        if (tValues.size > 1) {
            val hostOnlyCandidate = runCatching {
                if (androidx.webkit.WebViewFeature.isFeatureSupported(androidx.webkit.WebViewFeature.GET_COOKIE_INFO)) {
                    androidx.webkit.CookieManagerCompat.getCookieInfo(cookieManager, "https://linux.do")
                        .lastOrNull { spec ->
                            val first = spec.substringBefore(';').trim()
                            val name = first.substringBefore('=').trim()
                            val value = first.substringAfter('=', "").trim()
                            name == "_t" && value.isNotEmpty() && value != "demo_session_token" &&
                                !spec.contains("domain=", ignoreCase = true)
                        }
                        ?.substringBefore(';')
                        ?.substringAfter('=', "")
                        ?.trim()
                        ?.takeIf { it.isNotEmpty() }
                } else null
            }.getOrNull()
            val winning = CookieSentinel.resolveWinningCookies(targetHost = "linux.do")
            val winnerT = hostOnlyCandidate
                ?: winning["_t"]?.value?.takeIf { it in tValues }
                ?: tValues.last()
            val variantTags = tValues.joinToString(",") { LinDoDiagnosticLogger.secretTag("t", it) }
            LinDoDiagnosticLogger.warn(
                DiagnosticCategory.AUTH,
                "CookieSweep",
                "Collapsed ${tValues.size} duplicate _t variants in Chromium CookieManager (variants=[$variantTags], winner=${LinDoDiagnosticLogger.secretTag("t", winnerT)}, hostOnlyHit=${hostOnlyCandidate != null})"
            )
            if (!LinuxDoRepository.sessionReseedGuard.canRestore(winnerT, generation, forSessionProbe)) {
                return@withContext latestCookies
            }
            clearBrowserSessionCookies(cookieManager, "duplicate_login_cookie", listOf("_t"), ::stillCurrent)
            setCanonicalHostCookie("_t=$winnerT; Path=/; Max-Age=5184000; Secure; HttpOnly; SameSite=Lax")
            cookieManager.flush()
            return@withContext cookieManager.getCookie("https://linux.do").orEmpty()
        }

        // 4. 已登录但 WebKit 经二次确认仍丢失 _t：从加密持久化快照恢复规范 Host-Only _t（仅在浏览器缺失 _forum_session 时才补写，绝不覆盖在位新会话）
        val winning = CookieSentinel.resolveWinningCookies(targetHost = "linux.do")
        val savedT = winning["_t"]?.value?.takeIf { it.isNotBlank() && it != "demo_session_token" }
            ?: return@withContext latestCookies
        if (!LinuxDoRepository.sessionReseedGuard.canRestore(savedT, generation, forSessionProbe)) {
            return@withContext latestCookies
        }
        // A live rotation can finish independently of the cookie dispatcher.
        val current = cookieManager.getCookie("https://linux.do").orEmpty()
        if (hasCookieNamed(current, "_t")) return@withContext current
        setCanonicalHostCookie("_t=$savedT; Path=/; Max-Age=5184000; Secure; HttpOnly; SameSite=Lax")
        if (!stillCurrent()) return@withContext ""
        val hadLiveForumSession = hasCookieNamed(cookieManager.getCookie("https://linux.do"), "_forum_session")
        var restoredForumSession = false
        if (!hadLiveForumSession) {
            winning["_forum_session"]?.value?.takeIf { it.isNotBlank() }?.let { fs ->
                setCanonicalHostCookie("_forum_session=$fs; Path=/; Secure; HttpOnly; SameSite=Lax")
                restoredForumSession = true
            }
        }

        cookieManager.flush()
        val restored = cookieManager.getCookie("https://linux.do").orEmpty()
        observeRuntimeCookie(cookieManager, restored, "restore $stage")
        LinDoDiagnosticLogger.info(
            DiagnosticCategory.AUTH,
            "CookieReseed",
            "Browser restore (stage=$stage, gen=$generation, probe=$forSessionProbe, requested=${LinDoDiagnosticLogger.secretTag("t", savedT)}, " +
                "observed=${LinDoDiagnosticLogger.secretTag("t", getCookieValue(restored, "_t"))}, fsRestored=$restoredForumSession, hadLiveFs=$hadLiveForumSession)"
        )
        check(hasCookieNamed(restored, "_t")) { "Session cookie is not ready" }
        restored
    }

internal fun MainActivity.configureSavedAccountsIfReadable(): Boolean {
    val appPrefs = prefs
    val raw = appPrefs.getString("saved_accounts", null)
    if (appPrefs.isTransientlyUnreadable("saved_accounts")) {
        savedAccountsDeferredForKeystore = true
        LinDoDiagnosticLogger.warn(
            DiagnosticCategory.AUTH,
            "SavedAccounts",
            "Deferring SavedAccounts initialization while saved_accounts is transiently unreadable"
        )
        return false
    }
    savedAccountsDeferredForKeystore = false
    SavedAccounts.configure(raw) { encoded ->
        if (appPrefs.isTransientlyUnreadable("saved_accounts")) {
            LinDoDiagnosticLogger.warn(
                DiagnosticCategory.AUTH,
                "SavedAccounts",
                "Skipping SavedAccounts persistence while saved_accounts is transiently unreadable"
            )
            return@configure
        }
        check(appPrefs.edit().putString("saved_accounts", encoded).commit()) { "Could not save account list" }
    }
    return true
}

@Volatile private var lastPersistedSessionTag: String? = null

internal fun MainActivity.sha256HexString(raw: String): String = runCatching {
    java.security.MessageDigest.getInstance("SHA-256")
        .digest(raw.toByteArray(Charsets.UTF_8))
        .joinToString("") { "%02x".format(it) }
}.getOrDefault("")

internal fun MainActivity.persistSessionToDisk() {
    if (sessionRestoreIncomplete || MainActivity.activeInstance !== this || LinuxDoRepository.hasAccountMismatch()) return
    runCatching {
        val generation = UserApiKeyAuthManager.sessionGeneration
        // A temporarily unavailable WebView must not prevent saving the confirmed in-memory login.
        val latestWebKitCookies = restorePart("browser snapshot") {
            val manager = MainActivity.currentWebViewCookieManager()
            manager.flush()
            manager.getCookie("https://linux.do").orEmpty()
        }.orEmpty()
        if (generation != UserApiKeyAuthManager.sessionGeneration || MainActivity.activeInstance !== this ||
            LinuxDoRepository.hasAccountMismatch()) return
        if (latestWebKitCookies.isNotBlank()) {
            CookieSentinel.syncFromAuthoritativeBrowserCookieString(
                latestWebKitCookies,
                allowAuthCookies = UserApiKeyAuthManager.isAuthorized()
            )
        }

        val rawCookiesUnreadable = prefs.isTransientlyUnreadable("raw_cookies")
        val apiKeyUnreadable = prefs.isTransientlyUnreadable("api_key")
        val pendingPrivUnreadable = prefs.isTransientlyUnreadable("pending_rsa_priv_b64")
        val sessionSecretsUnreadable = rawCookiesUnreadable || apiKeyUnreadable
        if (sessionSecretsUnreadable || pendingPrivUnreadable) {
            LinDoDiagnosticLogger.warn(
                DiagnosticCategory.AUTH,
                "Keystore",
                "Preserving transiently unreadable session secrets during persistSessionToDisk (keys=${prefs.transientlyUnreadableKeysSnapshot().joinToString(",")})"
            )
        }

        val editor = prefs.edit()
        // Major 3: Persist (cf_clearance_hash, cf_clearance_updated_at_ms) so 10.5h near-expiry
        // silent refresh retains accurate ticket age across cold starts.
        val liveCfRec = CookieSentinel.resolveWinningCookies(targetHost = "linux.do")["cf_clearance"]
        val liveCfVal = liveCfRec?.value?.takeIf { it.isNotBlank() }
        if (liveCfVal != null) {
            val authSnap = do_.linux.lindo.core.network.CfClearanceAuthority.snapshot()
            val effectiveCfTs = when {
                authSnap.updatedAtEpochMs > 0L && authSnap.incumbent == liveCfVal -> authSnap.updatedAtEpochMs
                liveCfRec.updatedAtEpochMs > 0L -> liveCfRec.updatedAtEpochMs
                else -> System.currentTimeMillis()
            }
            editor.putString("cf_clearance_hash", sha256HexString(liveCfVal))
            editor.putLong("cf_clearance_updated_at_ms", effectiveCfTs)
        } else {
            editor.remove("cf_clearance_hash")
            editor.remove("cf_clearance_updated_at_ms")
        }
        val user = UserApiKeyAuthManager.currentUser?.takeIf { it.username != "linuxdo_user" }
        val apiKey = UserApiKeyAuthManager.getApiKey()
        val mergedCookieHeader = accountCookieSnapshot(CookieSentinel.buildCookieHeader(targetHost = "linux.do"))
        if (!rawCookiesUnreadable) {
            if (mergedCookieHeader.isNotBlank() &&
                (user != null || !apiKey.isNullOrBlank() || hasCookieNamed(mergedCookieHeader, "_t"))
            ) {
                editor.putString("raw_cookies", mergedCookieHeader)
            } else {
                editor.remove("raw_cookies")
            }
        }
        if (!apiKeyUnreadable) {
            editor.putString("api_key", apiKey)
        }
        val pendingPrivKey = UserApiKeyAuthManager.exportPendingPrivateKeyBase64()
        if (!pendingPrivUnreadable) {
            editor.putString("pending_rsa_priv_b64", pendingPrivKey)
        }
        editor.putString("client_id", UserApiKeyAuthManager.getClientId())
        editor.putString("user_agent", UserApiKeyAuthManager.customUserAgent)
        if (user != null) {
            editor.putInt("user_id", user.userId)
            editor.putString("username", user.username)
            editor.putString("display_name", user.displayName)
            editor.putString("avatar_template", user.avatarTemplate)
            editor.putString("animated_avatar", user.animatedAvatar)
            editor.putString("user_title", user.userTitle)
            if (user.canUseTemplates == null) editor.remove("can_use_templates")
            else editor.putBoolean("can_use_templates", user.canUseTemplates)
            editor.putInt("trust_level", user.trustLevel)
            editor.putInt("unread_notifications", UserApiKeyAuthManager.cachedUnreadNotificationCount)
        } else if (!sessionSecretsUnreadable) {
            editor.remove("user_id")
            editor.remove("username")
            editor.remove("display_name")
            editor.remove("avatar_template")
            editor.remove("animated_avatar")
            editor.remove("user_title")
            editor.remove("can_use_templates")
            editor.remove("trust_level")
            if (UserApiKeyAuthManager.isAuthorized()) {
                editor.putInt("unread_notifications", UserApiKeyAuthManager.cachedUnreadNotificationCount)
            } else {
                editor.remove("unread_notifications")
            }
        }
        if (generation != UserApiKeyAuthManager.sessionGeneration || MainActivity.activeInstance !== this) return
        check(editor.commit()) { "Could not persist account session" }
        val savedT = if (rawCookiesUnreadable) "preserved" else
            LinDoDiagnosticLogger.secretTag("t", getCookieValue(mergedCookieHeader, "_t"))
        val state = "gen=$generation account=${LinDoDiagnosticLogger.accountTag(user?.username)} " +
            "t=$savedT deferred=$sessionSecretsUnreadable"
        if (lastPersistedSessionTag != state) {
            lastPersistedSessionTag = state
            LinDoDiagnosticLogger.info(DiagnosticCategory.AUTH, "SessionPersist", "[store.session][committed] session_gen=$generation req_id=- tab_id=- attempt=- $state")
        }
    }.onFailure { error ->
        LinDoDiagnosticLogger.warn(DiagnosticCategory.AUTH, "SessionPersist",
            "Account snapshot write failed (${error.javaClass.simpleName})")
    }
}

internal suspend fun MainActivity.importPrivateDebugCookies() {
    val source = java.io.File(filesDir, "lindo-session-import.json")
    if (!source.isFile) return
    try {
        val entries = withContext(Dispatchers.IO) { JSONArray(source.readText()) }
        val manager = MainActivity.currentWebViewCookieManager()
        manager.setAcceptCookie(true)
        suspend fun set(value: String) = suspendCancellableCoroutine<Unit> { continuation ->
            manager.setCookie("https://linux.do/", value) {
                if (continuation.isActive) continuation.resume(Unit)
            }
        }
        val accepted = mutableListOf<String>()
        for (index in 0 until entries.length()) {
            val cookie = entries.getJSONObject(index)
            if (cookie.optCleanString("domain").removePrefix(".") != "linux.do") continue
            if (cookie.has("expirationDate") && cookie.optDouble("expirationDate") * 1000 < System.currentTimeMillis()) continue
            val name = cookie.optCleanString("name")
            val value = cookie.optCleanString("value")
            if (name.isBlank() || value.isBlank() || name.any { it in "\r\n;=" } || value.any { it in "\r\n;" }) continue
            set("$name=; Max-Age=0; Path=/; Secure")
            set("$name=; Max-Age=0; Domain=.linux.do; Path=/; Secure")
            val domain = if (cookie.optBoolean("hostOnly", true)) "" else "; Domain=.linux.do"
            val httpOnly = if (cookie.optBoolean("httpOnly")) "; HttpOnly" else ""
            set("$name=$value; Path=/${domain}; Secure$httpOnly")
            accepted += "$name=$value"
        }
        manager.flush()
        CookieSentinel.clear()
        CookieSentinel.ingestRawCookieString(accepted.joinToString("; "))
        prefs.clearTransientUnreadable("raw_cookies")
        prefs.edit().putString("raw_cookies", accountCookieSnapshot(accepted.joinToString("; "))).apply()
        rebuildApiWebView(reason = "debug_cookie_import", force = true)
        withContext(Dispatchers.IO) { LinuxDoRepository.fetchCurrentUserProfile() }
        persistSessionToDisk()
        UserApiKeyAuthManager.onAuthStateChanged?.invoke()
    } finally {
        withContext(Dispatchers.IO) { source.delete() }
    }
}

