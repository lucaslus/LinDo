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
        if (sharedText.isNullOrBlank() || !NativeLindoCoreBridge.loaded) return null
        return runCatching {
            NativeLindoCoreBridge.callSyncNullableString(
                "extract_first_shared_in_app_route_url",
                buildJsonObject { put("sharedText", JsonPrimitive(sharedText)) }
            )
        }.getOrNull()
    }

    fun extractInAppRouteUrl(rawUri: String?): String? {
        if (rawUri.isNullOrBlank() || !NativeLindoCoreBridge.loaded) return null
        return runCatching {
            NativeLindoCoreBridge.callSyncNullableString(
                "extract_in_app_route_url",
                buildJsonObject { put("uri", JsonPrimitive(rawUri)) }
            )
        }.getOrNull()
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
}

/**
 * Pure package-selection policy for Android Custom Tabs & external browser fallback (`LD-099` / `#36`).
 *
 * Guarantees:
 * 1. `resolveCustomTabsPackage` returns ONLY a package that genuinely declares `CustomTabsService`
 *    (preferring `defaultResolved` when it supports Custom Tabs, else the first supporting browser);
 *    when 0 apps support Custom Tabs it MUST return `null` and NEVER fall back to `candidates.first()`
 *    (which can be a non-browser app like `com.hupu.shihuo` abusing wildcard `http/https` `host="*"` intent-filters).
 * 2. `resolveExternalBrowserPackage` returns `defaultResolved` when a real default browser is set;
 *    when `defaultResolved` is `selfPkg` (or blank/chooser on a `linux.do` URL where self-loop avoidance
 *    is needed), it prefers `browserCategoryCandidates` (`CATEGORY_APP_BROWSER`); for external non-`linux.do`
 *    URLs with no explicit default browser, it returns `null` so Android dispatches an un-packaged `ACTION_VIEW`.
 */
object AndroidExternalBrowserPolicy {
    private val linuxDoHosts = setOf("linux.do", "www.linux.do")

    fun isLinuxDoHost(host: String?): Boolean =
        host?.trim()?.lowercase() in linuxDoHosts

    fun isSystemResolverPackage(pkg: String?): Boolean {
        val clean = pkg?.trim()?.lowercase().orEmpty()
        return clean.isEmpty() || clean == "android" || clean.startsWith("com.android.internal")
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
            !isSystemResolverPackage(cleanDefault) &&
            supportsCustomTabs(cleanDefault)
        ) {
            return cleanDefault
        }
        return candidates
            .asSequence()
            .map { it.trim() }
            .filter { it.isNotEmpty() && it != cleanSelf && !isSystemResolverPackage(it) }
            .distinct()
            .firstOrNull { supportsCustomTabs(it) }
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
}
