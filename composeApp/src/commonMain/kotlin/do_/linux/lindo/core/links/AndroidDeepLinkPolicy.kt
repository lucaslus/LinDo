package do_.linux.lindo.core.links

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import do_.linux.lindo.core.NativeLindoCoreBridge
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject

/**
 * Pure policy for Android incoming deep links (`LD-027`), delegated directly to `crates/lindo-core`.
 */
object AndroidDeepLinkPolicy {
    /**
     * Safely extracts the first allow-listed LINUX DO content link from `Intent.ACTION_SEND` plain text
     * (supporting mixed "title + URL" shares and trailing Chinese/ASCII punctuation).
     */
    fun extractFirstSharedInAppRouteUrl(sharedText: String?): String? {
        if (sharedText.isNullOrBlank()) return null
        return NativeLindoCoreBridge.callSyncNullableString(
            "extract_first_shared_in_app_route_url",
            buildJsonObject { put("sharedText", JsonPrimitive(sharedText)) }
        )
    }

    fun extractInAppRouteUrl(rawUri: String?): String? {
        if (rawUri.isNullOrBlank()) return null
        return NativeLindoCoreBridge.callSyncNullableString(
            "extract_in_app_route_url",
            buildJsonObject { put("uri", JsonPrimitive(rawUri)) }
        )
    }
}

/**
 * Cross-platform state holder for incoming OS deep links (`MainActivity.onCreate` / `onNewIntent`).
 */
object PlatformDeepLinkBridge {
    val pendingIncomingDeepLinkUrl = MutableStateFlow<String?>(null)
    val pendingIncomingQrLoginUri = MutableStateFlow<String?>(null)

    fun publish(rawUri: String?): Boolean {
        val route = AndroidDeepLinkPolicy.extractInAppRouteUrl(rawUri) ?: return false
        pendingIncomingDeepLinkUrl.value = route
        return true
    }

    fun consume(expected: String? = null): String? {
        val current = pendingIncomingDeepLinkUrl.value ?: return null
        if (expected != null && current != expected) return null
        pendingIncomingDeepLinkUrl.compareAndSet(current, null)
        return current
    }

    fun publishQrLogin(rawUri: String?): Boolean {
        val clean = rawUri?.trim()?.takeIf { it.isNotEmpty() } ?: return false
        if (!do_.linux.lindo.core.network.QrLoginManager.isQrLoginUri(clean)) return false
        pendingIncomingQrLoginUri.value = clean
        return true
    }

    fun consumeQrLogin(expected: String? = null): String? {
        val current = pendingIncomingQrLoginUri.value ?: return null
        if (expected != null && current != expected) return null
        pendingIncomingQrLoginUri.compareAndSet(current, null)
        return current
    }
}

/**
 * Android 12+ (`SDK_INT >= 31`) "Open by default" domain verification status & launcher bridge (`LD-027`).
 */
object PlatformAndroidSystemSettings {
    var supportsAppLinkDefaultSetting by mutableStateOf(false)
    var isLinuxDoDefaultOpenEnabled by mutableStateOf(false)
    var openAppLinkDefaultSettings: (() -> Unit)? = null

    var supportsNotificationSetting by mutableStateOf(false)
    var areOsNotificationsEnabled by mutableStateOf(true)
    var requestOrOpenNotificationSettings: (() -> Unit)? = null
}

/**
 * Pure package-selection policy for Android Custom Tabs & external browser fallback (`LD-099` / `#36`).
 *
 * Guarantees:
 * 1. `resolveCustomTabsPackage` ALWAYS respects the user's configured default browser:
 *    - When a real default browser is set (`defaultResolved`), use Custom Tabs ONLY if that default
 *      browser itself declares `CustomTabsService`; otherwise return `null` so the caller falls back
 *      to opening the URL in the user's default browser (NEVER bypass it to launch an OEM native
 *      browser or another installed browser).
 *    - When no default browser is set (`null` / system resolver such as `android` or Android 14+
 *      `com.android.intentresolver`), return a Custom Tabs package ONLY when there is a single
 *      unambiguous non-self candidate that supports Custom Tabs; when 2+ candidates exist, return
 *      `null` so Android shows the system browser chooser instead of silently picking the OEM browser.
 *    - Never falls back to arbitrary wildcard `http/https` apps like `com.hupu.shihuo`.
 * 2. `resolveExternalBrowserPackage` returns `defaultResolved` when a real default browser is set;
 *    when `defaultResolved` is `selfPkg` (or blank/chooser on a `linux.do` URL where self-loop avoidance
 *    is needed), it prefers `browserCategoryCandidates` (`CATEGORY_APP_BROWSER`); for external non-`linux.do`
 *    URLs with no explicit default browser, it returns `null` so Android dispatches an un-packaged `ACTION_VIEW`.
 */
object AndroidExternalBrowserPolicy {
    private val linuxDoHosts = setOf("linux.do", "www.linux.do")
    private val knownSystemResolverPackages = setOf(
        "android",
        "com.android.intentresolver",
        "com.google.android.intentresolver",
        "com.miui.resolver",
        "com.oplus.resolver",
        "com.coloros.resolver",
        "com.vivo.resolver",
        "com.huawei.android.internal.app",
        "com.hihonor.android.internal.app"
    )

    fun isLinuxDoHost(host: String?): Boolean =
        host?.trim()?.lowercase() in linuxDoHosts

    fun isSystemResolverPackage(pkg: String?): Boolean {
        val clean = pkg?.trim()?.lowercase().orEmpty()
        return clean.isEmpty() ||
            clean in knownSystemResolverPackages ||
            clean.startsWith("com.android.internal")
    }

    fun resolveCustomTabsPackage(
        selfPkg: String,
        defaultResolved: String?,
        candidates: List<String>,
        supportsCustomTabs: (String) -> Boolean
    ): String? {
        val cleanSelf = selfPkg.trim()
        val cleanDefault = defaultResolved?.trim().orEmpty()
        if (cleanDefault.isNotEmpty() &&
            cleanDefault != cleanSelf &&
            !isSystemResolverPackage(cleanDefault)
        ) {
            // Respect the user's chosen default browser: if it doesn't implement Custom Tabs
            // (e.g. Via / X浏览器 / 夸克 / UC / Alook), return null so we open in their default
            // browser instead of hijacking to the OEM native browser.
            return cleanDefault.takeIf(supportsCustomTabs)
        }
        val cleanCandidates = candidates
            .asSequence()
            .map { it.trim() }
            .filter { it.isNotEmpty() && it != cleanSelf && !isSystemResolverPackage(it) }
            .distinct()
            .toList()
        if (cleanCandidates.size == 1 && supportsCustomTabs(cleanCandidates[0])) {
            return cleanCandidates[0]
        }
        return null
    }

    fun resolveExternalBrowserPackage(
        selfPkg: String,
        defaultResolved: String?,
        browserCategoryCandidates: List<String>,
        allBrowsableCandidates: List<String> = emptyList(),
        isLinuxDoTarget: Boolean = false
    ): String? {
        val cleanSelf = selfPkg.trim()
        val cleanDefault = defaultResolved?.trim().orEmpty()
        if (cleanDefault.isNotEmpty() &&
            cleanDefault != cleanSelf &&
            !isSystemResolverPackage(cleanDefault)
        ) {
            return cleanDefault
        }
        val cleanBrowsers = browserCategoryCandidates
            .asSequence()
            .map { it.trim() }
            .filter { it.isNotEmpty() && it != cleanSelf && !isSystemResolverPackage(it) }
            .distinct()
            .toList()
        if (cleanDefault == cleanSelf || isLinuxDoTarget) {
            cleanBrowsers.firstOrNull()?.let { return it }
            if (isLinuxDoTarget) {
                return allBrowsableCandidates
                    .asSequence()
                    .map { it.trim() }
                    .firstOrNull { it.isNotEmpty() && it != cleanSelf && !isSystemResolverPackage(it) }
            }
        }
        return null
    }

    /**
     * Decides whether an external link should open inside Lindo's built-in WebView
     * (sharing the forum login CookieStore for third-party Connect OAuth sites)
     * rather than dispatching directly to the OS default browser.
     */
    fun shouldOpenExternalUrlInBuiltInWebView(
        url: String,
        preferInAppBrowser: Boolean,
        hasEmbeddedWebView: Boolean
    ): Boolean {
        if (!preferInAppBrowser || !hasEmbeddedWebView) return false
        val trimmed = url.trim()
        return trimmed.startsWith("https://", ignoreCase = true) ||
            trimmed.startsWith("http://", ignoreCase = true)
    }
}
