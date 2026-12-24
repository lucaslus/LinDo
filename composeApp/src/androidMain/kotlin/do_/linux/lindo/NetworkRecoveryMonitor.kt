// @contract
// Owned state:    none (MainActivity extension functions / modal composable; state remains on MainActivity)
// Inputs/Events:  computeTransportSignature, clearTempPreVerifyCfBackup, handleNetworkRestoreRecycle, dispatchNetworkRestoreRecycle, register/unregisterNetworkRecoveryMonitor
// Forbidden:      changing lock/mutex acquisition order or lifecycle callback sequence
// Log tag:        [webview.network_recovery]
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


internal fun MainActivity.computeTransportSignature(
    cm: ConnectivityManager,
    network: Network?,
    caps: NetworkCapabilities?
): String {
    if (network == null || caps == null) return ""
    val transports = buildList {
        if (caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) add("wifi")
        if (caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)) add("cell")
        if (caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) add("vpn")
        if (caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)) add("eth")
    }.joinToString(",")
    val lp = runCatching { cm.getLinkProperties(network) }.getOrNull()
    val iface = lp?.interfaceName.orEmpty()
    val rawDnsServers = lp?.dnsServers.orEmpty()
    val stableDns = rawDnsServers
        .filterNot { it.isLinkLocalAddress }
        .mapNotNull { it.hostAddress?.substringBefore('%')?.trim()?.takeIf(String::isNotEmpty) }
        .distinct()
        .sorted()
    val dns = when {
        stableDns.isNotEmpty() -> stableDns.joinToString(",")
        rawDnsServers.isNotEmpty() -> "linklocal"
        else -> ""
    }
    return "$transports|$iface|$dns"
}

@Volatile
private var unconfirmedRestoredTempCf: String? = null

internal fun MainActivity.clearTempPreVerifyCfBackup() {
    unconfirmedRestoredTempCf = null
    runCatching {
        if (prefs.contains("pre_verify_temp_cf_value") ||
            prefs.contains("pre_verify_temp_cf_spec") ||
            prefs.contains("pre_verify_temp_cf_saved_at_ms")
        ) {
            prefs.edit()
                .remove("pre_verify_temp_cf_value")
                .remove("pre_verify_temp_cf_spec")
                .remove("pre_verify_temp_cf_saved_at_ms")
                .commit()
        }
    }
}

internal suspend fun MainActivity.handleNetworkRestoreRecycle() {
    do_.linux.lindo.ech.EchGatewayManager.awaitReconcileAndProxyReady()
    val routeFlipped = do_.linux.lindo.ech.EchGatewayManager.consumeRouteStackFlip() || pendingVpnRouteFlipped
    pendingVpnRouteFlipped = false
    // M3: Notify Rust BridgeEngine AFTER ECH reconciliation with the real canonical route signature
    // (never a static "{}" before reconcile) so consecutive Wi-Fi/5G/VPN switches always recycle
    // pools and reset stale challenge cooldowns & screentrack state.
    val echSnap = do_.linux.lindo.core.network.EchRoutingPolicy.snapshot
    val realSig = "${echSnap.active}|${echSnap.listenPort}|${echSnap.mode.name}|${echSnap.vpnActive}|${echSnap.bypassVpnBound}|${echSnap.physicalIface}|${activeTransportSignature}|${if (routeFlipped) System.nanoTime() else 0L}"
    val netSnapJson = kotlinx.serialization.json.buildJsonObject {
        put("signature", kotlinx.serialization.json.JsonPrimitive(realSig))
        put("active", kotlinx.serialization.json.JsonPrimitive(echSnap.active))
        put("listenPort", kotlinx.serialization.json.JsonPrimitive(echSnap.listenPort))
        put("vpnActive", kotlinx.serialization.json.JsonPrimitive(echSnap.vpnActive))
        put("bypassVpn", kotlinx.serialization.json.JsonPrimitive(echSnap.bypassVpnBound))
        put("physicalIface", kotlinx.serialization.json.JsonPrimitive(echSnap.physicalIface))
        put("routeFlipped", kotlinx.serialization.json.JsonPrimitive(routeFlipped))
    }.toString()
    do_.linux.lindo.core.NativeLindoCoreBridge.notifyNetworkChanged(netSnapJson)
    // Flush stale OkHttp connection pools & DoH cache on real network/VPN flips.
    LinuxDoRepository.evictHttpConnectionPools()
    do_.linux.lindo.core.network.SmartDohDns.clearCache()
    if (routeFlipped) {
        armPendingTransportRecycle("network_changed_recycle")
    }
    ensureHealthyApiWebView(forceCheck = false)
    withContext(Dispatchers.Main) {
        UserApiKeyAuthManager.notifyNetworkRestored()
    }
}

internal fun MainActivity.dispatchNetworkRestoreRecycle(coalesceDelayMs: Long = 0L) {
    do_.linux.lindo.ech.EchGatewayManager.refreshStatusAsync()
    val now = System.currentTimeMillis()
    val elapsed = now - lastNetworkRestoreNotifyAtMs
    if (coalesceDelayMs > 0L) {
        trailingNetworkRestoreJob?.cancel()
        trailingNetworkRestoreJob = activityScope.launch {
            delay(coalesceDelayMs)
            lastNetworkRestoreNotifyAtMs = System.currentTimeMillis()
            handleNetworkRestoreRecycle()
        }
    } else if (elapsed >= 2_500L) {
        trailingNetworkRestoreJob?.cancel()
        trailingNetworkRestoreJob = null
        lastNetworkRestoreNotifyAtMs = now
        activityScope.launch {
            handleNetworkRestoreRecycle()
        }
    } else {
        val waitMs = (2_500L - elapsed).coerceAtLeast(600L)
        trailingNetworkRestoreJob?.cancel()
        trailingNetworkRestoreJob = activityScope.launch {
            delay(waitMs)
            lastNetworkRestoreNotifyAtMs = System.currentTimeMillis()
            handleNetworkRestoreRecycle()
        }
    }
}

internal fun MainActivity.registerNetworkRecoveryMonitor() {
    if (connectivityCallback != null) return
    val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return
    val callback = object : ConnectivityManager.NetworkCallback() {
        override fun onLost(network: Network) {
            val available = cm.activeNetwork != null
            do_.linux.lindo.core.runUiSafeStateWrite {
                PlatformSessionRecovery.networkAvailable = available
            }
            if (network.networkHandle == activeValidatedNetworkHandle) {
                val prevSig = activeTransportSignature.ifBlank { "none" }
                activeValidatedNetworkHandle = 0L
                activeTransportSignature = ""
                hadNetworkInterruption = true
                LinDoDiagnosticLogger.warn(
                    DiagnosticCategory.NETWORK,
                    "NetMonitor",
                    "[webview.network_recovery][lost] session_gen=${UserApiKeyAuthManager.sessionGeneration} req_id=- tab_id=api_host attempt=- prev=$prevSig"
                )
            }
        }

        override fun onCapabilitiesChanged(network: Network, networkCapabilities: NetworkCapabilities) {
            val hasValidatedInternet =
                networkCapabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
                    networkCapabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
            val hasInternet = networkCapabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            do_.linux.lindo.core.runUiSafeStateWrite {
                PlatformSessionRecovery.networkAvailable = hasInternet
            }
            if (!hasValidatedInternet) {
                if (network.networkHandle == activeValidatedNetworkHandle) {
                    hadNetworkInterruption = true
                }
                return
            }
            val handle = network.networkHandle
            val rawSig = computeTransportSignature(cm, network, networkCapabilities)
            val effectiveSig = do_.linux.lindo.core.network.NetworkPolicyEngine.normalizeEffectiveNetworkSignature(rawSig)
            val physNow = do_.linux.lindo.core.network.NetworkPolicyEngine.extractPhysicalTransportSet(rawSig)
            if (activeValidatedNetworkHandle == 0L && !hadNetworkInterruption) {
                activeValidatedNetworkHandle = handle
                activeTransportSignature = rawSig
                lastCommittedEffectiveNetSig = effectiveSig
                lastCommittedPhysicalTransports = physNow
                return
            }
            val wasInterrupted = hadNetworkInterruption
            activeValidatedNetworkHandle = handle
            activeTransportSignature = rawSig
            hadNetworkInterruption = false
            // VPN 活跃且 tun 接口与 DNS 不变时：
            // 1) 三星 77ms 内的 wifi,vpn <-> cell,vpn 瞬态抖动不立即触发切网；
            // 2) 若物理承载真正发生持续迁移（如走出门从 Wi-Fi 切换到 5G 并保持 >= 2.0s），执行无感连接池回收与票据轮换放行！
            if (!wasInterrupted && effectiveSig == lastCommittedEffectiveNetSig) {
                if (physNow.isNotEmpty() &&
                    lastCommittedPhysicalTransports.isNotEmpty() &&
                    physNow != lastCommittedPhysicalTransports
                ) {
                    physicalUplinkDebounceJob?.cancel()
                    physicalUplinkDebounceJob = activityScope.launch {
                        delay(2_000L)
                        val settledRaw = activeTransportSignature
                        val settledPhys = do_.linux.lindo.core.network.NetworkPolicyEngine.extractPhysicalTransportSet(settledRaw)
                        if (settledPhys.isEmpty() || settledPhys == lastCommittedPhysicalTransports) return@launch
                        val prevPhys = lastCommittedPhysicalTransports
                        lastCommittedPhysicalTransports = settledPhys
                        armPendingTransportRecycle("network_changed_recycle")
                        do_.linux.lindo.core.network.NetworkPolicyEngine.resetOnNetworkChange()
                        PlatformSessionRecovery.forumConnection.clearIfNotChecking()
                        LinDoDiagnosticLogger.info(
                            DiagnosticCategory.NETWORK,
                            "NetMonitor",
                            "Physical uplink changed under VPN ($prevPhys -> $settledPhys, raw=$settledRaw)"
                        )
                        dispatchNetworkRestoreRecycle()
                    }
                } else if (physNow == lastCommittedPhysicalTransports) {
                    physicalUplinkDebounceJob?.cancel()
                }
                return
            }
            physicalUplinkDebounceJob?.cancel()
            networkChangeDebounceJob?.cancel()
            networkChangeDebounceJob = activityScope.launch {
                delay(MainActivity.NETWORK_CHANGE_DEBOUNCE_MS)
                val settledRaw = activeTransportSignature.ifBlank { rawSig }
                val settledEffective = do_.linux.lindo.core.network.NetworkPolicyEngine.normalizeEffectiveNetworkSignature(settledRaw)
                if (!wasInterrupted && settledEffective == lastCommittedEffectiveNetSig) return@launch
                val prevSig = lastCommittedEffectiveNetSig.ifBlank { "none" }
                lastCommittedEffectiveNetSig = settledEffective
                lastCommittedPhysicalTransports = do_.linux.lindo.core.network.NetworkPolicyEngine.extractPhysicalTransportSet(settledRaw)
                if (prevSig != "none" && prevSig.contains("vpn") != settledEffective.contains("vpn")) {
                    pendingVpnRouteFlipped = true
                }
                do_.linux.lindo.core.network.NetworkPolicyEngine.resetOnNetworkChange()
                PlatformSessionRecovery.forumConnection.clearIfNotChecking()
                val healthLine = do_.linux.lindo.core.network.NetworkPolicyEngine.buildHealthSnapshot(
                    profileName = MainActivity.activeWebViewProfileName,
                    webViewGeneration = apiWebViewGeneration.toInt(),
                    networkSignature = settledRaw
                ).toDiagnosticLine()
                LinDoDiagnosticLogger.info(
                    DiagnosticCategory.NETWORK,
                    "NetMonitor",
                    "Network changed ($prevSig -> $settledEffective, raw=$settledRaw, interrupted=$wasInterrupted) [$healthLine]"
                )
                dispatchNetworkRestoreRecycle()
            }
        }

        override fun onLinkPropertiesChanged(network: Network, linkProperties: android.net.LinkProperties) {
            if (network.networkHandle != activeValidatedNetworkHandle || activeValidatedNetworkHandle == 0L) return
            val caps = runCatching { cm.getNetworkCapabilities(network) }.getOrNull() ?: return
            val hasValidatedInternet =
                caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
                    caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
            if (!hasValidatedInternet) return
            val rawSig = computeTransportSignature(cm, network, caps)
            val effectiveSig = do_.linux.lindo.core.network.NetworkPolicyEngine.normalizeEffectiveNetworkSignature(rawSig)
            activeTransportSignature = rawSig
            if (lastCommittedEffectiveNetSig.isNotEmpty() && effectiveSig != lastCommittedEffectiveNetSig) {
                networkChangeDebounceJob?.cancel()
                networkChangeDebounceJob = activityScope.launch {
                    delay(MainActivity.NETWORK_CHANGE_DEBOUNCE_MS)
                    val settledRaw = activeTransportSignature.ifBlank { rawSig }
                    val settledEffective = do_.linux.lindo.core.network.NetworkPolicyEngine.normalizeEffectiveNetworkSignature(settledRaw)
                    if (settledEffective == lastCommittedEffectiveNetSig) return@launch
                    val prevSig = lastCommittedEffectiveNetSig
                    lastCommittedEffectiveNetSig = settledEffective
                    if (prevSig.contains("vpn") != settledEffective.contains("vpn")) {
                        pendingVpnRouteFlipped = true
                    }
                    LinDoDiagnosticLogger.info(
                        DiagnosticCategory.NETWORK,
                        "NetMonitor",
                        "Link properties changed ($prevSig -> $settledEffective, raw=$settledRaw)"
                    )
                    dispatchNetworkRestoreRecycle()
                }
            }
        }
    }
    val initialNet = runCatching { cm.activeNetwork }.getOrNull()
    val initialCaps = runCatching { initialNet?.let { cm.getNetworkCapabilities(it) } }.getOrNull()
    val initiallyValidated = initialCaps != null &&
        initialCaps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
        initialCaps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
    val initialInternet = initialCaps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true
    do_.linux.lindo.core.runUiSafeStateWrite {
        PlatformSessionRecovery.networkAvailable = initialInternet
    }
    if (initiallyValidated && initialNet != null) {
        activeValidatedNetworkHandle = initialNet.networkHandle
        activeTransportSignature = computeTransportSignature(cm, initialNet, initialCaps)
        lastCommittedEffectiveNetSig = do_.linux.lindo.core.network.NetworkPolicyEngine.normalizeEffectiveNetworkSignature(activeTransportSignature)
        lastCommittedPhysicalTransports = do_.linux.lindo.core.network.NetworkPolicyEngine.extractPhysicalTransportSet(activeTransportSignature)
        hadNetworkInterruption = false
    } else {
        activeValidatedNetworkHandle = 0L
        activeTransportSignature = ""
        lastCommittedEffectiveNetSig = ""
        lastCommittedPhysicalTransports = ""
        hadNetworkInterruption = true
    }
    runCatching {
        cm.registerDefaultNetworkCallback(callback)
        connectivityCallback = callback
    }
}

internal fun MainActivity.unregisterNetworkRecoveryMonitor() {
    networkChangeDebounceJob?.cancel()
    networkChangeDebounceJob = null
    physicalUplinkDebounceJob?.cancel()
    physicalUplinkDebounceJob = null
    trailingNetworkRestoreJob?.cancel()
    trailingNetworkRestoreJob = null
    val cb = connectivityCallback ?: return
    connectivityCallback = null
    val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return
    runCatching { cm.unregisterNetworkCallback(cb) }
}

