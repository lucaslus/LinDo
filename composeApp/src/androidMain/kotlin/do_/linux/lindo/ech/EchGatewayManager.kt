// @contract
// Owned state:    active gateway lifecycle & Android CA/proxy binding
// Inputs/Events:  start/stop/rotate/network-change
// Forbidden:      duplicating DoH/ECH TLS logic outside native-ech
// Log tag:        [ech.android_manager]
// Targeted test:  scripts/fast-verify.sh --compose-only

package do_.linux.lindo.ech

import android.content.Context
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.Uri
import android.net.http.SslCertificate
import android.net.http.SslError
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.content.ContextCompat
import androidx.webkit.ProxyConfig
import androidx.webkit.ProxyController
import androidx.webkit.WebViewFeature
import do_.linux.lindo.core.NativeLindoCoreBridge
import do_.linux.lindo.core.diagnostics.DiagnosticCategory
import do_.linux.lindo.core.diagnostics.LinDoDiagnosticLogger
import do_.linux.lindo.core.network.EchRoutingMode
import do_.linux.lindo.core.network.EchRoutingPolicy
import do_.linux.lindo.core.network.EchRuntimeSnapshot
import do_.linux.lindo.core.network.NetworkHistory
import do_.linux.lindo.core.network.ForumProxy
import do_.linux.lindo.core.network.FakeIpProbeHistory
import do_.linux.lindo.core.network.LinuxDoRepository
import do_.linux.lindo.core.network.NetworkRecoveryPolicy
import do_.linux.lindo.core.network.SystemDnsClassification
import do_.linux.lindo.core.network.decideEchGatewayRoute
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import org.json.JSONObject
import java.io.File
import java.net.Inet4Address
import java.util.concurrent.Executors
import java.util.concurrent.FutureTask
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException
import java.util.concurrent.atomic.AtomicBoolean

internal object NativeEchBridge {
    val loaded: Boolean
    val loadError: String

    init {
        var ok = false
        var errMsg = ""
        try {
            runCatching { System.loadLibrary("c++_shared") }
            System.loadLibrary("lindo_ech")
            ok = true
        } catch (t: Throwable) {
            errMsg = t.message ?: t::class.java.simpleName
        }
        loaded = ok
        loadError = errMsg
    }

    const val ROUTE_MODE_ECH_DIRECT = 0
    const val ROUTE_MODE_SYSTEM_TLS_BRIDGE = 1

    external fun nativeGenerateCaJson(): String
    external fun nativeStartGateway(certPem: String, keyPem: String, netHandle: Long, bypassVpn: Boolean): Int
    external fun nativeStartGatewayWithMode(
        certPem: String,
        keyPem: String,
        netHandle: Long,
        bypassVpn: Boolean,
        routeMode: Int,
        proxyHost: String,
        proxyPort: Int
    ): Int
    external fun nativeSetRouteMode(routeMode: Int, proxyHost: String, proxyPort: Int): Boolean
    external fun nativeStopGateway()
    external fun nativeUpdateNetwork(netHandle: Long, bypassVpn: Boolean)
    external fun nativeSetBrowserMajorVersion(major: Int)
    external fun nativeCanBindNetwork(netHandle: Long): Boolean
    external fun nativeVerifyLeafDer(leafDer: ByteArray, host: String): Boolean
    external fun nativeRotateStickyIp()
    external fun nativeRotateStickyIpForChallenge()
    external fun nativeGetStatusJson(): String
    external fun nativeTakeSessionEvidence(ray: String): String
}

object EchGatewayManager {
    private const val PREF_NAME = "lindo_auth_prefs"
    private const val PREF_KEY_MODE = do_.linux.lindo.core.network.ECH_ROUTING_MODE_PREF_KEY_V4
    private const val NETWORK_DNS_TTL_MS = 15_000L
    private const val NETWORK_DNS_WAIT_MS = 250L
    private const val CA_DIR = "ech_ca"
    private const val CA_CERT_FILE = "ca_cert.pem"
    private const val CA_KEY_FILE = "ca_key.pem"

    private data class PhysicalNetInfo(
        val handle: Long,
        val rank: Int,
        val ifaceName: String
    )

    private data class DnsNetwork(
        val network: Network,
        val key: String,
        val hasIpv4Route: Boolean?,
        val privateDnsActive: Boolean,
        val stableIdentity: String?
    )

    private data class Tuple4<A, B, C, D>(
        val first: A,
        val second: B,
        val third: C,
        val fourth: D
    )

    private val initialized = AtomicBoolean(false)
    private val lastStickyRotateAtMs = java.util.concurrent.atomic.AtomicLong(0L)
    private const val STICKY_ROTATE_COOLDOWN_MS = 4_000L
    private val reconcileExecutor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "lindo-ech-ctrl").apply { isDaemon = true }
    }
    private val dnsProbeExecutor = Executors.newFixedThreadPool(2) { r ->
        Thread(r, "lindo-ech-dns-probe").apply { isDaemon = true }
    }
    private val mainHandler by lazy { Handler(Looper.getMainLooper()) }
    private val stateLock = Any()
    private val reconcileLock = Any()

    private lateinit var appContext: Context
    private var connectivityManager: ConnectivityManager? = null
    private var physicalCallback: ConnectivityManager.NetworkCallback? = null
    private var defaultCallback: ConnectivityManager.NetworkCallback? = null
    private var vpnCallback: ConnectivityManager.NetworkCallback? = null
    @Volatile
    private var routeChangedListener: (() -> Unit)? = null

    private val physicalNetworks = LinkedHashMap<Long, PhysicalNetInfo>()
    @Volatile
    internal var testForceSystemDefault: Boolean = false
    private var currentMode: EchRoutingMode = EchRoutingMode.FORCE_DIRECT
    private var lastAppliedMode: EchRoutingMode? = null
    private var vpnActive: Boolean = false
    private var vpnLockdownYielded: Boolean = false
    private var runtimeBindYieldHandle: Long = -1L
    private var runtimeBindYieldUntilMs: Long = 0L
    private var transientBindErrnoHandle: Long = -1L
    private var transientBindErrnoHits: Int = 0
    private var transientBindRetryScheduled: Boolean = false
    private var hadTransientKeepaliveHold: Boolean = false
    private const val TRANSIENT_BIND_RETRY_DELAY_MS = 700L
    private const val TRANSIENT_BIND_YIELD_TTL_MS = 15_000L
    private var upstreamFakeIpDetected: Boolean = false
    private var lastFakeIpProbeAtMs: Long = 0L
    private var dnsNetworkKey: String? = null
    private var dnsGeneration = 0L
    private var dnsProbe: FutureTask<Boolean>? = null
    private var waitedForDnsStartup = false
    private var fakeIpHistory = FakeIpProbeHistory()
    private var historyKey: String? = null
    private val history by lazy {
        val file = android.util.AtomicFile(java.io.File(appContext.noBackupFilesDir, "routing-history-v1.json"))
        val encoded = runCatching {
            file.openRead().use { stream ->
                if (stream.channel.size() !in 1..16_384L) null else stream.bufferedReader().readText()
            }
        }.getOrNull()
        NetworkHistory(encoded, System.currentTimeMillis(), LinDoDiagnosticLogger.APP_BUILD) { data ->
            if (data.isEmpty()) {
                file.delete()
                check(!file.baseFile.exists())
            } else {
                val out = file.startWrite()
                try {
                    out.write(data.toByteArray(Charsets.UTF_8))
                    file.finishWrite(out)
                } catch (failure: Exception) {
                    file.failWrite(out)
                    throw failure
                }
            }
        }
    }

    private fun clearNetworkMemory(): Boolean {
        val cleared = synchronized(stateLock) {
            historyKey = null
            val previous = fakeIpHistory.detected
            fakeIpHistory.discardHint()
            if (previous != fakeIpHistory.detected) pendingDnsAdjustment = true
            runCatching { history.clear() }.isSuccess
        }
        reconcileAsyncIfChanged()
        return cleared
    }

    internal fun routeTicket(): Pair<Long, Boolean>? = synchronized(stateLock) {
        if (historyKey == null || currentMode != EchRoutingMode.SMART_AUTO || vpnActive) null
        else dnsGeneration to (activeGatewayPort > 0)
    }

    internal fun noteSuccessfulRead(ticket: Pair<Long, Boolean>?) {
        if (ticket == null) return
        reconcileExecutor.execute {
            synchronized(stateLock) {
                val key = historyKey ?: return@synchronized
                if (ticket.first == dnsGeneration && currentMode == EchRoutingMode.SMART_AUTO &&
                    !vpnActive && fakeIpHistory.confirmed && ticket.second != fakeIpHistory.detected
                ) history.success(key, ticket.second, System.currentTimeMillis())
            }
        }
    }
    private var pendingDnsAdjustment = false
    private var activeGatewayPort: Int = 0
    private var activeOkHttpBridgePort: Int = 0
    private var lastAppliedBridgeProxyKey: String = ""
    private var lastAppliedBridgeNetSig: String = ""
    private var lastAppliedPort: Int = 0
    private var lastAppliedHandle: Long = -1L
    private var lastAppliedBypass: Boolean = false
    private var lastAppliedVpn: Boolean = false
    @Volatile
    private var proxyOverrideActive: Boolean = false
    private val initialReconcileDone = AtomicBoolean(false)
    private val routeStackFlipped = AtomicBoolean(false)
    private val notifyRouteOnProxyComplete = AtomicBoolean(false)
    @Volatile
    private var pendingProxyDeferred: CompletableDeferred<Unit>? = null
    private var cachedCertPem: String = ""
    private var cachedKeyPem: String = ""

    fun clearRouteChangedListener() {
        routeChangedListener = null
    }

    fun initialize(context: Context, onRouteChanged: (() -> Unit)? = null) {
        if (!initialized.compareAndSet(false, true)) {
            routeChangedListener = onRouteChanged
            refreshStatusAsync()
            return
        }
        appContext = context.applicationContext
        routeChangedListener = onRouteChanged

        if (!NativeEchBridge.loaded) {
            val combinedErr = NativeEchBridge.loadError.ifBlank { "native library load failed" }
            LinDoDiagnosticLogger.error(
                DiagnosticCategory.SYSTEM,
                "EchGateway",
                "Failed to load liblindo_ech.so: $combinedErr"
            )
            EchRoutingPolicy.publishSnapshot(
                EchRuntimeSnapshot(
                    supported = true,
                    active = false,
                    mode = EchRoutingMode.SYSTEM_DEFAULT,
                    lastError = combinedErr
                )
            )
            initialized.set(false)
            return
        }

        currentMode = if (testForceSystemDefault) {
            EchRoutingMode.SYSTEM_DEFAULT
        } else {
            val prefs = appContext.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)
            val storedV3 = runCatching { prefs.getString(PREF_KEY_MODE, null) }.getOrNull()
            do_.linux.lindo.core.network.resolveOrMigrateAndroidRoutingMode(storedV3) { migratedValue ->
                runCatching { prefs.edit().putString(PREF_KEY_MODE, migratedValue).apply() }
            }
        }

        EchRoutingPolicy.leafVerifier = { der, host ->
            NativeEchBridge.loaded && NativeEchBridge.nativeVerifyLeafDer(der, host)
        }
        EchRoutingPolicy.clearNetworkMemory = ::clearNetworkMemory
        EchRoutingPolicy.onRotateStickyIpForChallenge = ::rotateStickyIpForChallengeAsync
        EchRoutingPolicy.onSelectMode = { nextMode ->
            onModeSelected(nextMode)
        }

        connectivityManager = appContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        seedInitialNetworkSnapshot()

        val webViewMajor = runCatching {
            val ver = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                android.webkit.WebView.getCurrentWebViewPackage()?.versionName
            } else null
            do_.linux.lindo.core.network.parseChromiumMajorVersion(ver)
        }.getOrDefault(0)
        runCatching { NativeEchBridge.nativeSetBrowserMajorVersion(webViewMajor) }

        // Ensure native gateway & WebView ProxyController are reconciled synchronously before callbacks or WebView init.
        reconcileSync()
        initialReconcileDone.set(true)
        registerNetworkCallbacks()
        scheduleDelayedStatusRefresh()
    }

    fun refreshStatusAsync() {
        if (!initialized.get() || !NativeEchBridge.loaded) return
        reconcileExecutor.execute {
            runCatching {
                seedInitialNetworkSnapshot()
                reconcileInternal()
            }
        }
    }

    fun rotateStickyIpAsync() {
        rotateStickyIpInternalAsync(forChallenge = false)
    }

    fun rotateStickyIpForChallengeAsync() {
        rotateStickyIpInternalAsync(forChallenge = true)
    }

    private fun rotateStickyIpInternalAsync(forChallenge: Boolean) {
        if (!initialized.get() || !NativeEchBridge.loaded) return
        val now = System.currentTimeMillis()
        val prev = lastStickyRotateAtMs.get()
        if (prev > 0L && now - prev < STICKY_ROTATE_COOLDOWN_MS) return
        if (!lastStickyRotateAtMs.compareAndSet(prev, now)) return
        reconcileExecutor.execute {
            runCatching {
                if (forChallenge) {
                    try {
                        NativeEchBridge.nativeRotateStickyIpForChallenge()
                    } catch (_: UnsatisfiedLinkError) {
                        NativeEchBridge.nativeRotateStickyIp()
                    }
                } else {
                    NativeEchBridge.nativeRotateStickyIp()
                }
                publishStatusFromNative()
            }
        }
    }

    fun isUpstreamFakeIpDetected(): Boolean = synchronized(stateLock) { upstreamFakeIpDetected }

    /**
     * Called when `SmartDohDns` observes a live TCP-reachable RFC 2544 Fake-IP (`198.18.0.0/15`) for
     * a forum/CDN host before our periodic probe settles. Invalidates the probe cache and schedules
     * an authoritative `linux.do` OS DNS probe + reconcile rather than blindly latching from a
     * non-forum host.
     */
    fun notifyExternalFakeIpObserved(hostname: String, sampleIp: String) {
        if (!initialized.get() || !NativeEchBridge.loaded) return
        if (!EchRoutingPolicy.shouldMitmHost(hostname)) return
        val shouldTriggerReprobe = synchronized(stateLock) {
            currentMode == EchRoutingMode.SMART_AUTO && !vpnActive && !upstreamFakeIpDetected &&
                android.os.SystemClock.elapsedRealtime() - lastFakeIpProbeAtMs >= NETWORK_DNS_TTL_MS
        }
        if (shouldTriggerReprobe) {
            LinDoDiagnosticLogger.info(
                DiagnosticCategory.NETWORK,
                "EchGateway",
                "Observed reachable Fake-IP via SmartDohDns ($hostname -> $sampleIp); triggering authoritative linux.do probe"
            )
            reconcileAsyncIfChanged()
        }
    }

    fun noteProxyTunnelUnreachable(): Boolean = false

    fun consumeRouteStackFlip(): Boolean = routeStackFlipped.getAndSet(false)

    fun hasPendingProxyOverride(): Boolean = pendingProxyDeferred?.isCompleted == false

    suspend fun awaitPendingProxyOverride(timeoutMs: Long = 1_500L) {
        if (pendingProxyDeferred == null) return
        withTimeoutOrNull(timeoutMs) {
            while (true) {
                val pending = pendingProxyDeferred ?: break
                if (pending.isCompleted) break
                pending.await()
            }
        }
    }

    suspend fun awaitReconcileAndProxyReady(timeoutMs: Long = 3_500L) {
        if (!initialized.get() || !NativeEchBridge.loaded) return
        withTimeoutOrNull(timeoutMs) {
            val reconcileDone = CompletableDeferred<Unit>()
            reconcileExecutor.execute {
                try {
                    seedInitialNetworkSnapshot()
                    reconcileInternal()
                } catch (_: Throwable) {
                } finally {
                    reconcileDone.complete(Unit)
                }
            }
            reconcileDone.await()
            while (true) {
                val pending = pendingProxyDeferred ?: break
                if (pending.isCompleted) break
                pending.await()
            }
        }
    }

    fun verifyWebViewSslError(error: SslError?, urlHost: String?): Boolean {
        if (error == null || !NativeEchBridge.loaded) {
            return false
        }
        val activeNow = EchRoutingPolicy.snapshot.active
        val candidateHost = urlHost?.trim()?.takeIf { it.isNotEmpty() }
            ?: error.url?.let { runCatching { Uri.parse(it).host }.getOrNull() }.orEmpty()
        val mitmMatch = EchRoutingPolicy.shouldMitmHost(candidateHost)
        val derBytes = extractDerBytes(error.certificate)
        val verified = activeNow && mitmMatch && derBytes != null &&
            EchRoutingPolicy.verifyGatewayLeaf(derBytes, candidateHost)
        if (!verified) {
            LinDoDiagnosticLogger.warn(
                DiagnosticCategory.NETWORK,
                "EchSslVerify",
                "Rejected WebView SslError host=$candidateHost active=$activeNow mitm=$mitmMatch derLen=${derBytes?.size ?: -1} primaryErr=${error.primaryError} url=${LinDoDiagnosticLogger.sanitizeUrl(error.url.orEmpty())}"
            )
        }
        return verified
    }

    private fun extractDerBytes(cert: SslCertificate?): ByteArray? {
        if (cert == null) return null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            cert.x509Certificate?.let { x509 ->
                runCatching { x509.encoded }.getOrNull()?.let { return it }
            }
        }
        return runCatching {
            val saved = SslCertificate.saveState(cert)
            saved?.getByteArray("x509-certificate")
        }.getOrNull()
    }

    private fun onModeSelected(nextMode: EchRoutingMode) {
        if (!initialized.get()) return
        appContext.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(PREF_KEY_MODE, nextMode.prefValue)
            .apply()
        val changed = synchronized(stateLock) {
            if (currentMode == nextMode) {
                false
            } else {
                currentMode = nextMode
                if (nextMode != EchRoutingMode.FORCE_DIRECT) {
                    runtimeBindYieldHandle = -1L
                    runtimeBindYieldUntilMs = 0L
                    transientBindErrnoHandle = -1L
                    transientBindErrnoHits = 0
                    transientBindRetryScheduled = false
                    hadTransientKeepaliveHold = false
                }
                resetDnsProbeLocked(null)
                true
            }
        }
        if (changed) {
            if (nextMode != EchRoutingMode.FORCE_DIRECT) {
                do_.linux.lindo.core.network.resetActiveEchDirectKeepaliveInCore("android")
            }
            LinDoDiagnosticLogger.info(
                DiagnosticCategory.NETWORK,
                "EchGateway",
                "User switched ECH routing mode -> ${nextMode.prefValue}"
            )
            reconcileExecutor.execute {
                runCatching {
                    seedInitialNetworkSnapshot()
                    reconcileInternal(forceModeRefresh = true)
                }
            }
            scheduleDelayedStatusRefresh()
        }
    }

    private fun reconcileSync() {
        runCatching {
            reconcileInternal()
        }.onFailure { err ->
            LinDoDiagnosticLogger.error(
                DiagnosticCategory.SYSTEM,
                "EchGateway",
                "Initial ECH gateway setup failed: ${err.message ?: err::class.java.simpleName}"
            )
        }
    }

    private fun scheduleDelayedStatusRefresh() {
        for (delayMs in longArrayOf(650L, 2200L, 5500L)) {
            mainHandler.postDelayed({
                if (initialized.get() && NativeEchBridge.loaded) {
                    reconcileExecutor.execute { runCatching { publishStatusFromNative() } }
                }
            }, delayMs)
        }
    }

    private fun registerNetworkCallbacks() {
        val cm = connectivityManager ?: return
        val physReq = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
            .build()

        val pCb = object : ConnectivityManager.NetworkCallback() {
            override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) {
                val iface = runCatching { cm.getLinkProperties(network)?.interfaceName.orEmpty() }.getOrDefault("")
                recordPhysicalNetwork(network, caps, iface)
                reconcileAsyncIfChanged()
            }

            override fun onLinkPropertiesChanged(network: Network, lp: LinkProperties) {
                val caps = runCatching { cm.getNetworkCapabilities(network) }.getOrNull() ?: return
                recordPhysicalNetwork(network, caps, lp.interfaceName.orEmpty())
                reconcileAsyncIfChanged()
            }

            override fun onLost(network: Network) {
                synchronized(stateLock) {
                    physicalNetworks.remove(network.networkHandle)
                }
                reconcileAsyncIfChanged()
            }
        }
        physicalCallback = pCb
        runCatching { cm.registerNetworkCallback(physReq, pCb) }

        val dCb = object : ConnectivityManager.NetworkCallback() {
            override fun onLinkPropertiesChanged(network: Network, lp: LinkProperties) {
                reconcileAsyncIfChanged()
            }

            override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) {
                val isVpn = caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) || detectVpnForApp(cm)
                synchronized(stateLock) {
                    vpnActive = isVpn
                }
                reconcileAsyncIfChanged()
            }

            override fun onLost(network: Network) {
                reconcileExecutor.execute {
                    runCatching {
                        seedInitialNetworkSnapshot()
                        reconcileInternal()
                    }
                }
            }
        }
        defaultCallback = dCb
        runCatching { cm.registerDefaultNetworkCallback(dCb) }

        val vpnReq = NetworkRequest.Builder()
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
            .addTransportType(NetworkCapabilities.TRANSPORT_VPN)
            .build()
        val vCb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                val activeVpn = detectVpnForApp(cm)
                synchronized(stateLock) {
                    vpnActive = activeVpn
                }
                reconcileAsyncIfChanged()
            }

            override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) {
                val activeVpn = detectVpnForApp(cm)
                synchronized(stateLock) {
                    vpnActive = activeVpn
                }
                reconcileAsyncIfChanged()
            }

            override fun onLost(network: Network) {
                val stillVpn = detectVpnForApp(cm)
                synchronized(stateLock) {
                    vpnActive = stillVpn
                }
                reconcileAsyncIfChanged()
            }
        }
        vpnCallback = vCb
        runCatching { cm.registerNetworkCallback(vpnReq, vCb) }
    }

    @Suppress("DEPRECATION")
    private fun detectVpnForApp(cm: ConnectivityManager): Boolean {
        val active = runCatching { cm.activeNetwork }.getOrNull()
        if (active != null) {
            return runCatching {
                cm.getNetworkCapabilities(active)?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true
            }.getOrDefault(false)
        }
        return runCatching {
            cm.allNetworks.any { net ->
                val caps = cm.getNetworkCapabilities(net)
                caps?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true &&
                    caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            }
        }.getOrDefault(false)
    }

    @Suppress("DEPRECATION")
    private fun seedInitialNetworkSnapshot() {
        val cm = connectivityManager ?: return
        val isVpn = detectVpnForApp(cm)
        val existingSnapshot = synchronized(stateLock) { LinkedHashMap(physicalNetworks) }
        val candidates = LinkedHashMap<Long, Network>()
        for (net in runCatching { cm.allNetworks }.getOrNull().orEmpty()) {
            candidates[net.networkHandle] = net
        }
        // Android 12+ / Samsung One UI under VPN may omit underlying NOT_VPN networks from allNetworks
        // or transiently return null from getNetworkCapabilities(net) while physicalCallback is still live;
        // preserve live physicalCallback entries ONLY while VPN is active so disconnected wlan0 handles
        // are evicted cleanly after dropping Wi-Fi to cellular.
        if (isVpn) {
            for (handle in existingSnapshot.keys) {
                if (handle !in candidates) {
                    runCatching { Network.fromNetworkHandle(handle) }.getOrNull()?.let { candidates[handle] = it }
                }
            }
        }
        val refreshed = LinkedHashMap<Long, PhysicalNetInfo>()
        for ((handle, net) in candidates) {
            val caps = runCatching { cm.getNetworkCapabilities(net) }.getOrNull()
            if (caps == null) {
                if (isVpn) {
                    existingSnapshot[handle]?.let { refreshed[handle] = it }
                }
                continue
            }
            val iface = runCatching { cm.getLinkProperties(net)?.interfaceName.orEmpty() }.getOrDefault("")
                .ifBlank { existingSnapshot[handle]?.ifaceName.orEmpty() }
            buildPhysicalNetInfo(handle, caps, iface)?.let { refreshed[handle] = it }
        }
        synchronized(stateLock) {
            vpnActive = isVpn
            physicalNetworks.clear()
            physicalNetworks.putAll(refreshed)
        }
    }

    private fun buildPhysicalNetInfo(
        handle: Long,
        caps: NetworkCapabilities,
        iface: String
    ): PhysicalNetInfo? {
        if (!caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) ||
            !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
        ) {
            return null
        }
        val rank = when {
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> 3
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> 2
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> 1
            else -> 0
        }
        return if (rank > 0) PhysicalNetInfo(handle = handle, rank = rank, ifaceName = iface) else null
    }

    private fun recordPhysicalNetwork(network: Network, caps: NetworkCapabilities, iface: String) {
        val handle = network.networkHandle
        val info = buildPhysicalNetInfo(handle, caps, iface)
        synchronized(stateLock) {
            if (info == null) {
                physicalNetworks.remove(handle)
            } else {
                physicalNetworks[handle] = info
            }
        }
    }

    private fun bestPhysicalLocked(): PhysicalNetInfo? =
        physicalNetworks.values.maxWithOrNull(compareBy<PhysicalNetInfo> { it.rank }.thenBy { it.ifaceName.isNotBlank() })

    private fun reconcileAsyncIfChanged() {
        reconcileExecutor.execute {
            runCatching { reconcileInternal() }
        }
    }

    private fun activeProxy() = runCatching { connectivityManager?.defaultProxy }.getOrNull()

    internal fun isSystemHttpProxySet(host: String = "linux.do"): Boolean {
        val proxy = activeProxy()
        val exclusions = proxy?.exclusionList.orEmpty()
            .flatMap { it.split(',', '|') }
            .map(String::trim)
            .filter(String::isNotEmpty)
            .joinToString("|")
        return ForumProxy.configured(
            host, !proxy?.host.isNullOrBlank(), !proxy?.pacFileUrl?.toString().isNullOrBlank(),
            exclusions
        )
    }

    private fun isIpv4Literal(host: String): Boolean {
        val parts = host.split('.')
        if (parts.size != 4) return false
        return parts.all { part -> part.isNotEmpty() && part.all(Char::isDigit) && part.toIntOrNull()?.let { it in 0..255 } == true }
    }

    private fun isPureNumericIpFallback(host: String): Boolean {
        if (isIpv4Literal(host)) return true
        if (!host.contains(':') || host.contains(":::")) return false
        val doubleColons = host.split("::")
        if (doubleColons.size > 2) return false
        val groups = doubleColons.flatMap { part ->
            if (part.isEmpty()) emptyList() else part.split(':')
        }
        if (groups.size > 8) return false
        if (doubleColons.size == 1 && groups.size != 8) return false
        return groups.all { g -> g.length in 1..4 && g.all { it.isDigit() || it in 'a'..'f' || it in 'A'..'F' } }
    }

    private fun isStrictNumericIp(host: String): Boolean {
        if (host.isEmpty()) return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            runCatching { android.net.InetAddresses.isNumericAddress(host) }.getOrNull()?.let { return it }
        }
        return isPureNumericIpFallback(host)
    }

    internal fun bypassesForumTargets(combinedBypass: String): Boolean {
        if (combinedBypass.isBlank()) return false
        val targets = listOf("linux.do", "cdn.ldstatic.com", "ldstatic.com")
        if (NativeLindoCoreBridge.loaded) {
            return targets.any { target ->
                !ForumProxy.applies(
                    host = target,
                    http = true,
                    socks = false,
                    pac = false,
                    bypass = combinedBypass
                )
            }
        }
        val patterns = combinedBypass.split('|', ',').map { it.trim().lowercase() }.filter { it.isNotEmpty() }
        for (pattern in patterns) {
            for (target in targets) {
                val matched = when {
                    pattern == "*" -> true
                    pattern.startsWith("*.") -> target == pattern.removePrefix("*.") || target.endsWith("." + pattern.removePrefix("*."))
                    pattern.startsWith(".") -> target == pattern.removePrefix(".") || target.endsWith(pattern)
                    pattern.startsWith("*") -> target.endsWith(pattern.removePrefix("*"))
                    pattern.endsWith("*") -> target.startsWith(pattern.removeSuffix("*"))
                    else -> target == pattern
                }
                if (matched) return true
            }
        }
        return false
    }

    /**
     * Resolves an explicit Android system HTTP proxy (`https.proxyHost:https.proxyPort`, falling back
     * as a paired tuple to `http.proxyHost:http.proxyPort`, and then to `ConnectivityManager.defaultProxy`
     * `proxy.host:proxy.port`) when it is a strict numeric IP or `localhost` without proxy credentials,
     * PAC/SOCKS, or exclusion rules that actually bypass forum targets (`linux.do` / `ldstatic.com`).
     * Standard LAN exclusion lists (`localhost,127.*,10.*,192.168.*`) are accepted.
     */
    internal fun resolveSystemHttpProxyEndpoint(): Pair<String, Int>? {
        val proxy = activeProxy()
        val selfPorts = synchronized(stateLock) { setOf(activeGatewayPort, activeOkHttpBridgePort) }
        return resolveSystemHttpProxyEndpointFromConfig(
            httpsProxyHost = System.getProperty("https.proxyHost"),
            httpsProxyPort = System.getProperty("https.proxyPort"),
            httpProxyHost = System.getProperty("http.proxyHost"),
            httpProxyPort = System.getProperty("http.proxyPort"),
            httpsProxyUser = System.getProperty("https.proxyUser"),
            httpProxyUser = System.getProperty("http.proxyUser"),
            socksProxyHost = System.getProperty("socksProxyHost"),
            httpNonProxyHosts = System.getProperty("http.nonProxyHosts"),
            httpsNonProxyHosts = System.getProperty("https.nonProxyHosts"),
            platformProxyHost = proxy?.host,
            platformProxyPort = proxy?.port ?: -1,
            pacFileUrl = proxy?.pacFileUrl?.toString(),
            exclusionList = proxy?.exclusionList?.toList().orEmpty(),
            selfPorts = selfPorts
        )
    }

    internal fun resolveSystemHttpProxyEndpointFromConfig(
        httpsProxyHost: String? = null,
        httpsProxyPort: String? = null,
        httpProxyHost: String? = null,
        httpProxyPort: String? = null,
        httpsProxyUser: String? = null,
        httpProxyUser: String? = null,
        socksProxyHost: String? = null,
        httpNonProxyHosts: String? = null,
        httpsNonProxyHosts: String? = null,
        platformProxyHost: String? = null,
        platformProxyPort: Int = -1,
        pacFileUrl: String? = null,
        exclusionList: List<String> = emptyList(),
        selfPorts: Set<Int> = emptySet()
    ): Pair<String, Int>? {
        if (!httpsProxyUser.isNullOrBlank() || !httpProxyUser.isNullOrBlank()) {
            return null
        }
        if (!pacFileUrl.isNullOrBlank() || !socksProxyHost.isNullOrBlank()) {
            return null
        }
        val normalizedExclusions = exclusionList
            .flatMap { it.split(',', '|') }
            .map(String::trim)
            .filter(String::isNotEmpty)
        val combinedBypass = buildList {
            if (normalizedExclusions.isNotEmpty()) add(normalizedExclusions.joinToString("|"))
            httpNonProxyHosts?.trim()?.takeIf(String::isNotEmpty)?.let(::add)
            httpsNonProxyHosts?.trim()?.takeIf(String::isNotEmpty)?.let(::add)
        }.joinToString("|")
        if (combinedBypass.isNotEmpty() && bypassesForumTargets(combinedBypass)) {
            return null
        }
        val cleanHttpsHost = httpsProxyHost?.trim()?.takeIf { it.isNotEmpty() }
        val cleanHttpHost = httpProxyHost?.trim()?.takeIf { it.isNotEmpty() }
        val cleanPlatformHost = platformProxyHost?.trim()?.takeIf { it.isNotEmpty() }
        val httpsCandidate = cleanHttpsHost?.let { host ->
            httpsProxyPort?.trim()?.toIntOrNull()?.takeIf { it in 1..65535 }?.let { host to it }
        }
        val httpCandidate = cleanHttpHost?.let { host ->
            httpProxyPort?.trim()?.toIntOrNull()?.takeIf { it in 1..65535 }?.let { host to it }
        }
        val platformCandidate = cleanPlatformHost?.let { host ->
            platformProxyPort.takeIf { it in 1..65535 }?.let { host to it }
        }
        val (rawHost, rawPort) = when {
            cleanHttpsHost != null -> httpsCandidate ?: return null
            cleanHttpHost != null -> httpCandidate ?: platformCandidate ?: return null
            else -> platformCandidate ?: return null
        }
        val cleanHost = rawHost.removePrefix("[").removeSuffix("]")
        val isLoopback = cleanHost.equals("localhost", ignoreCase = true) ||
            cleanHost == "127.0.0.1" ||
            cleanHost == "::1"
        if (isLoopback && rawPort in selfPorts) {
            return null
        }
        val supportedHost = cleanHost.equals("localhost", ignoreCase = true) || isStrictNumericIp(cleanHost)
        if (!supportedHost) return null
        return cleanHost to rawPort
    }

    private fun buildNetworkProbeSignatureLocked(vpnNow: Boolean, hasSysProxy: Boolean): String {
        val physSig = physicalNetworks.entries
            .sortedBy { it.key }
            .joinToString(",") { "${it.key}:${it.value.ifaceName}:${it.value.rank}" }
        return "$vpnNow|$hasSysProxy|$physSig"
    }

    private fun readDnsNetwork(): DnsNetwork? = runCatching {
        val cm = connectivityManager ?: return null
        val network = cm.activeNetwork ?: return null
        val links = cm.getLinkProperties(network)
        val privateDns = Build.VERSION.SDK_INT >= 28 && links?.isPrivateDnsActive == true
        val hasIpv4 = links?.takeIf { it.routes.any { route -> route.isDefaultRoute } }?.let {
            it.routes.any { route -> route.isDefaultRoute && route.destination.address is Inet4Address }
        }
        // The handle alone doesn't change if a router renews DNS or Android enables Private DNS.
        // Strip IPv6 link-local DNS (`fe80::...%wlan0`) so routine router RA refreshes don't churn probes.
        val privateDnsServer = if (Build.VERSION.SDK_INT >= 28) links?.privateDnsServerName else null
        val stableDnsServers = links?.dnsServers.orEmpty()
            .filterNot { it.isLinkLocalAddress }
            .mapNotNull { it.hostAddress?.substringBefore('%')?.trim()?.takeIf(String::isNotEmpty) }
            .distinct()
            .sorted()
            .ifEmpty { if (links?.dnsServers.orEmpty().isNotEmpty()) listOf("linklocal") else emptyList() }
        val stable = links?.let { networkIdentity(cm, network, it, privateDns, privateDnsServer) }
        val key = "${network.networkHandle}|${links?.interfaceName}|${links?.routes}|$stableDnsServers|$privateDns|$privateDnsServer|$stable"
        DnsNetwork(network, key, hasIpv4, privateDns, stable)
    }.getOrNull()

    @Suppress("DEPRECATION")
    private fun networkIdentity(cm: ConnectivityManager, network: Network, links: LinkProperties,
                                privateDns: Boolean, privateServer: String?): String? = runCatching {
        val caps = cm.getNetworkCapabilities(network) ?: return null
        if (caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) || links.dnsServers.isEmpty()) return null
        val wifi = if (Build.VERSION.SDK_INT >= 29) caps.transportInfo as? android.net.wifi.WifiInfo else null
        // Do not ask for location access. Redacted Wi-Fi and cellular can only
        // reuse the same continuous connection within a single device boot.
        val bssid = wifi?.bssid?.takeUnless { it.isBlank() || it == "02:00:00:00:00:00" || it == "00:00:00:00:00:00" }
        val wifiId = if (bssid != null && wifi.networkId >= 0) "${wifi.networkId}:$bssid" else null
        val boot = if (wifiId == null) android.provider.Settings.Global.getInt(
            appContext.contentResolver, android.provider.Settings.Global.BOOT_COUNT, -1
        ) else null
        val stableDnsForId = links.dnsServers
            .filterNot { it.isLinkLocalAddress }
            .mapNotNull { it.hostAddress?.substringBefore('%')?.trim()?.takeIf(String::isNotEmpty) }
            .distinct()
            .sorted()
            .ifEmpty { listOf("linklocal") }
        NetworkHistory.identity(
            wifiId, boot, network.networkHandle, links.interfaceName,
            links.routes.filter { it.isDefaultRoute }.mapNotNull { it.gateway?.hostAddress },
            stableDnsForId, privateDns, privateServer
        )
    }.getOrNull()

    private fun resetDnsProbeLocked(nextKey: String?) {
        historyKey = null
        dnsGeneration++
        dnsNetworkKey = nextKey
        dnsProbe = null
        waitedForDnsStartup = false
        fakeIpHistory.close()
        fakeIpHistory = FakeIpProbeHistory()
        lastFakeIpProbeAtMs = 0L
        pendingDnsAdjustment = false
    }

    private fun probeUpstreamFakeIp(network: DnsNetwork): Boolean {
        val (future, shouldWait) = synchronized(stateLock) {
            if (network.key != dnsNetworkKey) {
                resetDnsProbeLocked(network.key)
                historyKey = network.stableIdentity?.let { identity -> runCatching { history.key(identity) }.getOrNull() }
                fakeIpHistory.close()
                fakeIpHistory = FakeIpProbeHistory(historyKey?.let { history.hint(it, System.currentTimeMillis()) } == true)
            }
            if (!fakeIpHistory.confirmed && historyKey?.let { history.hint(it, System.currentTimeMillis()) } != true) {
                fakeIpHistory.discardHint()
                pendingDnsAdjustment = true
            }
            val now = android.os.SystemClock.elapsedRealtime()
            if (lastFakeIpProbeAtMs != 0L && now - lastFakeIpProbeAtMs < NETWORK_DNS_TTL_MS) {
                return fakeIpHistory.detected
            }
            val generation = dnsGeneration
            val task = dnsProbe ?: FutureTask {
                val current = synchronized(stateLock) { generation == dnsGeneration }
                current && runDnsProbe(network, dnsGenerationAtStart = generation)
            }.also { task ->
                dnsProbe = task
                dnsProbeExecutor.execute(task)
            }
            val shouldWait = !waitedForDnsStartup
            waitedForDnsStartup = true
            task to shouldWait
        }
        if (!shouldWait) return synchronized(stateLock) { fakeIpHistory.detected }
        return try {
            future.get(NETWORK_DNS_WAIT_MS, TimeUnit.MILLISECONDS)
        } catch (_: TimeoutException) {
            synchronized(stateLock) { fakeIpHistory.detected }
        } catch (_: java.util.concurrent.ExecutionException) {
            synchronized(stateLock) { fakeIpHistory.detected }
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
            synchronized(stateLock) { fakeIpHistory.detected }
        }
    }

    private fun runDnsProbe(network: DnsNetwork, dnsGenerationAtStart: Long): Boolean {
        try {
            val answer = runCatching { network.network.getAllByName("linux.do").toList() }.getOrNull().orEmpty()
            val classification = SystemDnsClassification.classify(answer)
            val isCurrentNetwork = readDnsNetwork()?.key == network.key && !isSystemHttpProxySet()
            val (detected, changed) = synchronized(stateLock) {
                if (dnsGenerationAtStart != dnsGeneration || dnsNetworkKey != network.key) return false
                dnsProbe = null
                if (!isCurrentNetwork || currentMode != EchRoutingMode.SMART_AUTO || vpnActive) return false
                val wasDetected = fakeIpHistory.detected
                fakeIpHistory.observe(classification)
                if (classification != SystemDnsClassification.UNKNOWN && !fakeIpHistory.awaitingSecondPublic) {
                    historyKey?.let { history.record(it, fakeIpHistory.detected, System.currentTimeMillis()) }
                }
                lastFakeIpProbeAtMs = android.os.SystemClock.elapsedRealtime()
                val changed = wasDetected != fakeIpHistory.detected
                if (changed) pendingDnsAdjustment = true
                fakeIpHistory.detected to changed
            }
            LinDoDiagnosticLogger.info(
                DiagnosticCategory.NETWORK,
                "EchGateway",
                "System DNS classified (result=${classification.name}, fakeIp=$detected, privateDns=${network.privateDnsActive})"
            )
            if (changed) reconcileAsyncIfChanged()
            // A single negative or unresolved startup hint needs a fresh DNS round even on an idle link.
            val needsFollowUp = synchronized(stateLock) { fakeIpHistory.awaitingSecondPublic || !fakeIpHistory.confirmed }
            if (needsFollowUp) mainHandler.postDelayed({
                if (synchronized(stateLock) { dnsGenerationAtStart == dnsGeneration }) reconcileAsyncIfChanged()
            }, NETWORK_DNS_TTL_MS + 50L)
            return detected
        } finally {
            synchronized(stateLock) {
                if (dnsGenerationAtStart == dnsGeneration && dnsNetworkKey == network.key) {
                    dnsProbe = null
                }
            }
        }
    }

    private fun reconcileInternal(forceModeRefresh: Boolean = false) = synchronized(reconcileLock) {
        var hasSysProxy = isSystemHttpProxySet()
        var (mode, vpnNow, bestPhys, netSig) = synchronized(stateLock) {
            val sig = buildNetworkProbeSignatureLocked(vpnActive, hasSysProxy)
            arrayOf(currentMode, vpnActive, bestPhysicalLocked(), sig)
        }.let { arr ->
            @Suppress("UNCHECKED_CAST")
            Tuple4(
                arr[0] as EchRoutingMode,
                arr[1] as Boolean,
                arr[2] as PhysicalNetInfo?,
                arr[3] as String
            )
        }
        var echDirectAlreadyActive = synchronized(stateLock) { activeGatewayPort > 0 }
        if (mode == EchRoutingMode.FORCE_DIRECT && vpnNow && bestPhys == null && echDirectAlreadyActive) {
            // Doze wake / cell <-> wifi transition (`onLost(rmnet_data0)` arriving before `wlan0` callback):
            // refresh network snapshot synchronously first to pick up an already-online physical NIC immediately.
            seedInitialNetworkSnapshot()
            hasSysProxy = isSystemHttpProxySet()
            val refreshed = synchronized(stateLock) {
                val sig = buildNetworkProbeSignatureLocked(vpnActive, hasSysProxy)
                arrayOf(currentMode, vpnActive, bestPhysicalLocked(), sig, activeGatewayPort > 0)
            }
            mode = refreshed[0] as EchRoutingMode
            vpnNow = refreshed[1] as Boolean
            bestPhys = refreshed[2] as PhysicalNetInfo?
            netSig = refreshed[3] as String
            echDirectAlreadyActive = refreshed[4] as Boolean
        }
        val network = readDnsNetwork()
        val probeAllowed = mode == EchRoutingMode.SMART_AUTO && !vpnNow && !hasSysProxy &&
            network != null && network.hasIpv4Route != false
        val observedFakeIp = if (probeAllowed) {
            probeUpstreamFakeIp(network)
        } else {
            synchronized(stateLock) { if (dnsNetworkKey != null) resetDnsProbeLocked(null) }
            false
        }
        if (synchronized(stateLock) { currentMode != mode || vpnActive != vpnNow } ||
            (probeAllowed && (readDnsNetwork()?.key != network?.key || isSystemHttpProxySet()))) {
            reconcileAsyncIfChanged()
            return@synchronized
        }
        val fakeIpDetected = synchronized(stateLock) {
            if (initialReconcileDone.get() && pendingDnsAdjustment && upstreamFakeIpDetected != observedFakeIp &&
                (NetworkRecoveryPolicy.androidVerifying || LinuxDoRepository.inFlightForegroundCount() > 0)) {
                mainHandler.postDelayed(::reconcileAsyncIfChanged, NETWORK_DNS_WAIT_MS)
                upstreamFakeIpDetected
            } else {
                pendingDnsAdjustment = false
                upstreamFakeIpDetected = observedFakeIp
                observedFakeIp
            }
        }
        val physHandle = bestPhys?.handle ?: 0L
        val nowMs = System.currentTimeMillis()
        val runtimeBindYielded = synchronized(stateLock) {
            transientBindRetryScheduled = false
            if (!vpnNow ||
                mode != EchRoutingMode.FORCE_DIRECT ||
                physHandle == 0L ||
                (runtimeBindYieldHandle != -1L && runtimeBindYieldHandle != physHandle) ||
                (runtimeBindYieldUntilMs > 0L && nowMs >= runtimeBindYieldUntilMs)
            ) {
                runtimeBindYieldHandle = -1L
                runtimeBindYieldUntilMs = 0L
                false
            } else {
                runtimeBindYieldHandle == physHandle
            }
        }
        val rawCanBindPhys = !runtimeBindYielded && vpnNow && physHandle != 0L && NativeEchBridge.loaded &&
            runCatching { NativeEchBridge.nativeCanBindNetwork(physHandle) }.getOrDefault(false)
        val probeErrno = if (!runtimeBindYielded && vpnNow && physHandle != 0L && !rawCanBindPhys && NativeEchBridge.loaded) {
            runCatching {
                org.json.JSONObject(NativeEchBridge.nativeGetStatusJson()).optInt("lastBindErrno", 0)
            }.getOrDefault(0)
        } else {
            0
        }
        val hasIpv4Route = network?.hasIpv4Route != false
        val effectiveBindErrno = when {
            rawCanBindPhys || physHandle == 0L -> 0
            runtimeBindYielded -> 1
            else -> probeErrno
        }
        val keepaliveDecision = do_.linux.lindo.core.network.evaluateActiveEchDirectKeepaliveFromCore(
            mode = mode,
            vpnNow = vpnNow,
            echDirectAlreadyActive = echDirectAlreadyActive && !runtimeBindYielded,
            physHandle = physHandle,
            canBindPhys = rawCanBindPhys,
            bindErrno = effectiveBindErrno,
            hasIpv4Route = hasIpv4Route,
            scope = "android",
            nowMs = android.os.SystemClock.elapsedRealtime()
        )
        if (keepaliveDecision.keepActive && synchronized(stateLock) { activeGatewayPort > 0 }) {
            val retryDelayMs = keepaliveDecision.retryAfterMs.coerceAtLeast(TRANSIENT_BIND_RETRY_DELAY_MS)
            val shouldSchedule = synchronized(stateLock) {
                hadTransientKeepaliveHold = true
                if (!transientBindRetryScheduled) {
                    transientBindRetryScheduled = true
                    true
                } else {
                    false
                }
            }
            LinDoDiagnosticLogger.warn(
                DiagnosticCategory.NETWORK,
                "EchGateway",
                "Keeping active EchDirect gateway alive during VPN wake/switch transition " +
                    "(reason=${keepaliveDecision.reason}, attempt=${keepaliveDecision.consecutiveTransientHits}, " +
                    "physHandle=$physHandle, bindErrno=$effectiveBindErrno, iface=${bestPhys?.ifaceName.orEmpty().ifBlank { "none" }}); " +
                    "re-probing in ${retryDelayMs}ms"
            )
            if (shouldSchedule) {
                mainHandler.postDelayed(::reconcileAsyncIfChanged, retryDelayMs)
            }
            return@synchronized
        }
        if (rawCanBindPhys) {
            synchronized(stateLock) {
                if (transientBindErrnoHandle == physHandle) {
                    transientBindErrnoHandle = -1L
                    transientBindErrnoHits = 0
                }
            }
        } else if (!runtimeBindYielded && vpnNow && physHandle != 0L) {
            if (isPermanentLockdownBindErrno(probeErrno)) {
                synchronized(stateLock) {
                    runtimeBindYieldHandle = physHandle
                    runtimeBindYieldUntilMs = 0L
                }
            } else if (keepaliveDecision.shouldYield && isTransientRadioWakeBindErrno(probeErrno)) {
                var scheduleFollowUp = false
                synchronized(stateLock) {
                    if (runtimeBindYieldHandle != physHandle || runtimeBindYieldUntilMs in 1L..nowMs) {
                        runtimeBindYieldHandle = physHandle
                        runtimeBindYieldUntilMs = nowMs + TRANSIENT_BIND_YIELD_TTL_MS
                        transientBindErrnoHits = 0
                        scheduleFollowUp = true
                    }
                }
                if (scheduleFollowUp) {
                    mainHandler.postDelayed(::reconcileAsyncIfChanged, TRANSIENT_BIND_YIELD_TTL_MS + 200L)
                }
            }
        }
        val canBindPhys = rawCanBindPhys
        val routeDecision = decideEchGatewayRoute(
            mode = mode,
            vpnNow = vpnNow,
            hasSysProxy = hasSysProxy,
            upstreamFakeIpDetected = fakeIpDetected,
            hasIpv4Route = hasIpv4Route,
            canBindPhys = canBindPhys
        )
        synchronized(stateLock) {
            vpnLockdownYielded = routeDecision.yielded
        }
        val shouldRun = routeDecision.shouldRun
        val bypassVpn = routeDecision.bypassVpn
        val prevMode = synchronized(stateLock) {
            val previous = lastAppliedMode
            lastAppliedMode = mode
            previous
        }
        val initDone = initialReconcileDone.get()
        val modeChanged = forceModeRefresh || (initDone && prevMode != null && prevMode != mode)

        if (shouldRun) {
            val (certPem, keyPem) = ensureCaMaterial()
            val (existingEchPort, existingBridgePort) = synchronized(stateLock) {
                activeGatewayPort to activeOkHttpBridgePort
            }
            if (existingEchPort <= 0 && existingBridgePort > 0) {
                // Bind target physical NIC & bypass flag FIRST while still in SystemTlsBridge (which
                // skips DoH warm-up), so promoting to EchDirect spawns exactly one DoH warm-up on the
                // correct interface without leaking through VPN or hitting a stale handle.
                NativeEchBridge.nativeUpdateNetwork(physHandle, bypassVpn)
                val switched = NativeEchBridge.nativeSetRouteMode(
                    NativeEchBridge.ROUTE_MODE_ECH_DIRECT,
                    "",
                    0
                )
                if (switched) {
                    synchronized(stateLock) {
                        activeGatewayPort = existingBridgePort
                        activeOkHttpBridgePort = 0
                        lastAppliedBridgeProxyKey = ""
                        lastAppliedBridgeNetSig = ""
                        lastAppliedHandle = physHandle
                        lastAppliedBypass = bypassVpn
                        lastAppliedVpn = vpnNow
                    }
                    publishStatusFromNative()
                    applyWebViewProxyOverride(existingBridgePort, notifyRouteChanged = initDone)
                    LinDoDiagnosticLogger.info(
                        DiagnosticCategory.NETWORK,
                        "EchGateway",
                        "Promoted BoringSSL gateway to ECH direct on 127.0.0.1:$existingBridgePort (mode=${mode.prefValue}, vpn=$vpnNow, bypass=$bypassVpn, iface=${bestPhys?.ifaceName.orEmpty().ifBlank { "default" }})"
                    )
                    scheduleDelayedStatusRefresh()
                } else {
                    stopNativeGatewayPreservingEvidence()
                    synchronized(stateLock) {
                        activeOkHttpBridgePort = 0
                        lastAppliedBridgeProxyKey = ""
                        lastAppliedBridgeNetSig = ""
                    }
                    val port = NativeEchBridge.nativeStartGatewayWithMode(
                        certPem,
                        keyPem,
                        physHandle,
                        bypassVpn,
                        NativeEchBridge.ROUTE_MODE_ECH_DIRECT,
                        "",
                        0
                    )
                    if (port > 0) {
                        synchronized(stateLock) {
                            activeGatewayPort = port
                            lastAppliedHandle = physHandle
                            lastAppliedBypass = bypassVpn
                            lastAppliedVpn = vpnNow
                        }
                        publishStatusFromNative()
                        applyWebViewProxyOverride(port, notifyRouteChanged = initDone)
                        LinDoDiagnosticLogger.info(
                            DiagnosticCategory.NETWORK,
                            "EchGateway",
                            "Started BoringSSL ECH gateway on 127.0.0.1:$port (mode=${mode.prefValue}, vpn=$vpnNow, bypass=$bypassVpn, iface=${bestPhys?.ifaceName.orEmpty().ifBlank { "default" }})"
                        )
                        scheduleDelayedStatusRefresh()
                    } else {
                        publishStatusFromNative()
                        if (initDone && modeChanged) {
                            dispatchRouteChangedWhenProxySettled()
                        }
                    }
                }
            } else if (existingEchPort <= 0) {
                val port = NativeEchBridge.nativeStartGatewayWithMode(
                    certPem,
                    keyPem,
                    physHandle,
                    bypassVpn,
                    NativeEchBridge.ROUTE_MODE_ECH_DIRECT,
                    "",
                    0
                )
                if (port > 0) {
                    synchronized(stateLock) {
                        activeGatewayPort = port
                        activeOkHttpBridgePort = 0
                        lastAppliedBridgeProxyKey = ""
                        lastAppliedBridgeNetSig = ""
                        lastAppliedHandle = physHandle
                        lastAppliedBypass = bypassVpn
                        lastAppliedVpn = vpnNow
                    }
                    publishStatusFromNative()
                    applyWebViewProxyOverride(port, notifyRouteChanged = initDone)
                    LinDoDiagnosticLogger.info(
                        DiagnosticCategory.NETWORK,
                        "EchGateway",
                        "Started BoringSSL ECH gateway on 127.0.0.1:$port (mode=${mode.prefValue}, vpn=$vpnNow, bypass=$bypassVpn, iface=${bestPhys?.ifaceName.orEmpty().ifBlank { "default" }})"
                    )
                    scheduleDelayedStatusRefresh()
                } else {
                    publishStatusFromNative()
                    if (initDone && modeChanged) {
                        dispatchRouteChangedWhenProxySettled()
                    }
                }
            } else {
                val (needNetUpdate, bypassChanged) = synchronized(stateLock) {
                    val recoveredFromKeepalive = hadTransientKeepaliveHold
                    hadTransientKeepaliveHold = false
                    val bChanged = lastAppliedBypass != bypassVpn
                    if (lastAppliedHandle != physHandle ||
                        bChanged ||
                        lastAppliedVpn != vpnNow ||
                        recoveredFromKeepalive
                    ) {
                        lastAppliedHandle = physHandle
                        lastAppliedBypass = bypassVpn
                        lastAppliedVpn = vpnNow
                        true to bChanged
                    } else {
                        false to false
                    }
                }
                if (bypassChanged) {
                    routeStackFlipped.set(true)
                }
                if (needNetUpdate) {
                    NativeEchBridge.nativeUpdateNetwork(physHandle, bypassVpn)
                }
                publishStatusFromNative()
                val portNow = synchronized(stateLock) { activeGatewayPort }
                if (portNow > 0 && !proxyOverrideActive) {
                    applyWebViewProxyOverride(portNow, notifyRouteChanged = initDone)
                } else if (initDone && (bypassChanged || modeChanged)) {
                    dispatchRouteChangedWhenProxySettled()
                }
                if (needNetUpdate || modeChanged) {
                    if (modeChanged) {
                        LinDoDiagnosticLogger.info(
                            DiagnosticCategory.NETWORK,
                            "EchGateway",
                            "Refreshed BoringSSL ECH gateway on 127.0.0.1:$portNow (mode=${mode.prefValue}, vpn=$vpnNow, bypass=$bypassVpn, iface=${bestPhys?.ifaceName.orEmpty().ifBlank { "default" }})"
                        )
                    }
                    scheduleDelayedStatusRefresh()
                }
            }
        } else {
            val sysProxyEndpoint = if (hasSysProxy) resolveSystemHttpProxyEndpoint() else null
            val sysProxySupportedForBridge = !hasSysProxy || sysProxyEndpoint != null
            val wantTlsBridge = mode != EchRoutingMode.SYSTEM_DEFAULT &&
                (vpnNow || fakeIpDetected || hasSysProxy) &&
                sysProxySupportedForBridge

            if (wantTlsBridge) {
                val bridgeHost = sysProxyEndpoint?.first.orEmpty()
                val bridgePortArg = sysProxyEndpoint?.second ?: 0
                val bridgeProxyKey = "$bridgeHost:$bridgePortArg"
                val (prevEchPort, prevBridgePort, prevBridgeKey, prevBridgeNetSig) = synchronized(stateLock) {
                    Tuple4(activeGatewayPort, activeOkHttpBridgePort, lastAppliedBridgeProxyKey, lastAppliedBridgeNetSig)
                }
                val prevVpn = synchronized(stateLock) { lastAppliedVpn }
                when {
                    prevEchPort > 0 -> {
                        val switched = NativeEchBridge.nativeSetRouteMode(
                            NativeEchBridge.ROUTE_MODE_SYSTEM_TLS_BRIDGE,
                            bridgeHost,
                            bridgePortArg
                        )
                        if (switched) {
                            // Reset stale physical handle/bypass state in Rust so future EchDirect
                            // promotion never inherits a dead NIC binding or bypass flag.
                            NativeEchBridge.nativeUpdateNetwork(0L, false)
                            synchronized(stateLock) {
                                activeGatewayPort = 0
                                activeOkHttpBridgePort = prevEchPort
                                lastAppliedBridgeProxyKey = bridgeProxyKey
                                lastAppliedBridgeNetSig = netSig
                                lastAppliedHandle = -1L
                                lastAppliedBypass = false
                                lastAppliedVpn = vpnNow
                            }
                            publishStatusFromNative()
                            if (proxyOverrideActive) {
                                clearWebViewProxyOverride(
                                    stopGatewayAfterClear = false,
                                    notifyRouteChanged = initDone
                                )
                            } else if (initDone) {
                                dispatchRouteChangedWhenProxySettled()
                            }
                            LinDoDiagnosticLogger.info(
                                DiagnosticCategory.NETWORK,
                                "EchGateway",
                                "Switched BoringSSL gateway to OkHttp-only SystemTlsBridge on 127.0.0.1:$prevEchPort (mode=${mode.prefValue}, vpn=$vpnNow, fakeIp=$fakeIpDetected, sysProxy=${bridgeHost.ifBlank { "none" }})"
                            )
                        } else {
                            synchronized(stateLock) {
                                activeGatewayPort = 0
                                activeOkHttpBridgePort = 0
                                lastAppliedBridgeProxyKey = ""
                                lastAppliedBridgeNetSig = ""
                                lastAppliedHandle = -1L
                                lastAppliedBypass = false
                                lastAppliedVpn = vpnNow
                                hadTransientKeepaliveHold = false
                            }
                            if (proxyOverrideActive) {
                                recordSessionEvidence()
                                publishStatusFromNative()
                                clearWebViewProxyOverride(
                                    stopGatewayAfterClear = true,
                                    notifyRouteChanged = initDone
                                )
                            } else {
                                stopNativeGatewayPreservingEvidence()
                                publishStatusFromNative()
                                if (initDone) {
                                    dispatchRouteChangedWhenProxySettled()
                                }
                            }
                        }
                    }
                    prevBridgePort <= 0 -> {
                        val (certPem, keyPem) = ensureCaMaterial()
                        val port = NativeEchBridge.nativeStartGatewayWithMode(
                            certPem,
                            keyPem,
                            0L,
                            false,
                            NativeEchBridge.ROUTE_MODE_SYSTEM_TLS_BRIDGE,
                            bridgeHost,
                            bridgePortArg
                        )
                        synchronized(stateLock) {
                            activeGatewayPort = 0
                            activeOkHttpBridgePort = if (port > 0) port else 0
                            lastAppliedBridgeProxyKey = if (port > 0) bridgeProxyKey else ""
                            lastAppliedBridgeNetSig = if (port > 0) netSig else ""
                            lastAppliedHandle = -1L
                            lastAppliedBypass = false
                            lastAppliedVpn = vpnNow
                        }
                        val hadProxyOverride = proxyOverrideActive
                        if (hadProxyOverride) {
                            clearWebViewProxyOverride(
                                stopGatewayAfterClear = false,
                                notifyRouteChanged = initDone
                            )
                        }
                        publishStatusFromNative()
                        if (port > 0) {
                            LinDoDiagnosticLogger.info(
                                DiagnosticCategory.NETWORK,
                                "EchGateway",
                                "Started OkHttp-only BoringSSL TLS bridge on 127.0.0.1:$port (mode=${mode.prefValue}, vpn=$vpnNow, fakeIp=$fakeIpDetected, sysProxy=${bridgeHost.ifBlank { "none" }})"
                            )
                        }
                        if (!hadProxyOverride && initDone && modeChanged) {
                            dispatchRouteChangedWhenProxySettled()
                        }
                    }
                    else -> {
                        val bridgeConfigChanged = prevBridgeKey != bridgeProxyKey ||
                            prevBridgeNetSig != netSig ||
                            prevVpn != vpnNow ||
                            modeChanged
                        if (bridgeConfigChanged) {
                            if (prevBridgeKey != bridgeProxyKey) {
                                NativeEchBridge.nativeSetRouteMode(
                                    NativeEchBridge.ROUTE_MODE_SYSTEM_TLS_BRIDGE,
                                    bridgeHost,
                                    bridgePortArg
                                )
                            }
                            NativeEchBridge.nativeUpdateNetwork(0L, false)
                            synchronized(stateLock) {
                                lastAppliedBridgeProxyKey = bridgeProxyKey
                                lastAppliedBridgeNetSig = netSig
                                lastAppliedVpn = vpnNow
                            }
                            publishStatusFromNative()
                        }
                        if (proxyOverrideActive) {
                            clearWebViewProxyOverride(
                                stopGatewayAfterClear = false,
                                notifyRouteChanged = initDone
                            )
                        } else if (initDone && modeChanged) {
                            dispatchRouteChangedWhenProxySettled()
                        }
                    }
                }
            } else {
                val (wasEchRunning, wasBridgeRunning) = synchronized(stateLock) {
                    val ech = activeGatewayPort > 0
                    val bridge = activeOkHttpBridgePort > 0
                    activeGatewayPort = 0
                    activeOkHttpBridgePort = 0
                    lastAppliedBridgeProxyKey = ""
                    lastAppliedBridgeNetSig = ""
                    lastAppliedHandle = -1L
                    lastAppliedBypass = false
                    lastAppliedVpn = vpnNow
                    hadTransientKeepaliveHold = false
                    ech to bridge
                }
                val wasAnyRunning = wasEchRunning || wasBridgeRunning
                if (wasAnyRunning) {
                    recordSessionEvidence()
                    LinDoDiagnosticLogger.info(
                        DiagnosticCategory.NETWORK,
                        "EchGateway",
                        "Stopped BoringSSL ECH gateway (mode=${mode.prefValue}, vpn=$vpnNow)"
                    )
                }
                if (proxyOverrideActive) {
                    publishStatusFromNative()
                    clearWebViewProxyOverride(
                        stopGatewayAfterClear = wasAnyRunning,
                        notifyRouteChanged = initDone
                    )
                } else {
                    if (wasAnyRunning) {
                        stopNativeGatewayPreservingEvidence()
                    }
                    publishStatusFromNative()
                    if (initDone && (wasEchRunning || modeChanged)) {
                        dispatchRouteChangedWhenProxySettled()
                    }
                }
            }
        }
    }

    private fun ensureCaMaterial(): Pair<String, String> {
        synchronized(stateLock) {
            if (cachedCertPem.isNotBlank() && cachedKeyPem.isNotBlank()) {
                return cachedCertPem to cachedKeyPem
            }
        }
        val dir = File(appContext.filesDir, CA_DIR).apply { mkdirs() }
        val certFile = File(dir, CA_CERT_FILE)
        val keyFile = File(dir, CA_KEY_FILE)
        if (certFile.isFile && keyFile.isFile) {
            val existingCert = runCatching { certFile.readText(Charsets.UTF_8) }.getOrDefault("")
            val existingKey = runCatching { keyFile.readText(Charsets.UTF_8) }.getOrDefault("")
            if (existingCert.contains("BEGIN CERTIFICATE") && existingKey.contains("PRIVATE KEY")) {
                synchronized(stateLock) {
                    cachedCertPem = existingCert
                    cachedKeyPem = existingKey
                }
                return existingCert to existingKey
            }
        }
        val rawJson = NativeEchBridge.nativeGenerateCaJson()
        val parsed = JSONObject(rawJson)
        val certPem = parsed.getString("certPem")
        val keyPem = parsed.getString("keyPem")
        certFile.writeText(certPem, Charsets.UTF_8)
        keyFile.writeText(keyPem, Charsets.UTF_8)
        runCatching {
            keyFile.setReadable(false, false)
            keyFile.setReadable(true, true)
            keyFile.setWritable(false, false)
            keyFile.setWritable(true, true)
        }
        synchronized(stateLock) {
            cachedCertPem = certPem
            cachedKeyPem = keyPem
        }
        return certPem to keyPem
    }

    private fun runOnMainSyncOrPost(block: () -> Unit) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            block()
        } else {
            mainHandler.post(block)
        }
    }

    private fun dispatchRouteChangedWhenProxySettled() {
        val pending = pendingProxyDeferred
        if (pending != null && !pending.isCompleted) {
            notifyRouteOnProxyComplete.set(true)
            if (pending.isCompleted && notifyRouteOnProxyComplete.getAndSet(false)) {
                routeChangedListener?.invoke()
            }
        } else {
            routeChangedListener?.invoke()
        }
    }

    private fun applyWebViewProxyOverride(port: Int, notifyRouteChanged: Boolean = false) {
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE)) {
            if (notifyRouteChanged) {
                dispatchRouteChangedWhenProxySettled()
            }
            return
        }
        if (lastAppliedPort == port && proxyOverrideActive) {
            if (notifyRouteChanged) {
                dispatchRouteChangedWhenProxySettled()
            }
            return
        }
        if (!proxyOverrideActive) {
            routeStackFlipped.set(true)
        }
        lastAppliedPort = port
        proxyOverrideActive = true
        if (notifyRouteChanged) {
            notifyRouteOnProxyComplete.set(true)
        }
        val prevDeferred = pendingProxyDeferred
        val deferred = CompletableDeferred<Unit>()
        pendingProxyDeferred = deferred
        val executor = ContextCompat.getMainExecutor(appContext)
        runOnMainSyncOrPost {
            runCatching {
                val cfg = ProxyConfig.Builder()
                    .addProxyRule("http://127.0.0.1:$port")
                    .addDirect()
                    .build()
                ProxyController.getInstance().setProxyOverride(cfg, executor) {
                    deferred.complete(Unit)
                    prevDeferred?.complete(Unit)
                    if (pendingProxyDeferred === deferred && notifyRouteOnProxyComplete.getAndSet(false)) {
                        routeChangedListener?.invoke()
                    }
                }
            }.onFailure { err ->
                proxyOverrideActive = false
                deferred.complete(Unit)
                prevDeferred?.complete(Unit)
                LinDoDiagnosticLogger.warn(
                    DiagnosticCategory.NETWORK,
                    "EchGateway",
                    "WebView ProxyController.setProxyOverride failed: ${err.message ?: err::class.java.simpleName}"
                )
                if (pendingProxyDeferred === deferred && notifyRouteOnProxyComplete.getAndSet(false)) {
                    routeChangedListener?.invoke()
                }
            }
        }
    }

    private fun clearWebViewProxyOverride(
        stopGatewayAfterClear: Boolean = false,
        notifyRouteChanged: Boolean = false
    ) {
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE)) {
            if (stopGatewayAfterClear) {
                stopNativeGatewayPreservingEvidence()
                publishStatusFromNative()
            }
            if (notifyRouteChanged) {
                dispatchRouteChangedWhenProxySettled()
            }
            return
        }
        if (proxyOverrideActive) {
            routeStackFlipped.set(true)
        }
        proxyOverrideActive = false
        lastAppliedPort = 0
        if (notifyRouteChanged) {
            notifyRouteOnProxyComplete.set(true)
        }
        val prevDeferred = pendingProxyDeferred
        val deferred = CompletableDeferred<Unit>()
        pendingProxyDeferred = deferred
        val executor = ContextCompat.getMainExecutor(appContext)
        runOnMainSyncOrPost {
            runCatching {
                ProxyController.getInstance().clearProxyOverride(executor) {
                    deferred.complete(Unit)
                    prevDeferred?.complete(Unit)
                    if (pendingProxyDeferred === deferred && notifyRouteOnProxyComplete.getAndSet(false)) {
                        routeChangedListener?.invoke()
                    }
                    if (stopGatewayAfterClear) {
                        mainHandler.postDelayed({
                            reconcileExecutor.execute {
                                if (synchronized(stateLock) { activeGatewayPort == 0 && activeOkHttpBridgePort == 0 }) {
                                    stopNativeGatewayPreservingEvidence()
                                    publishStatusFromNative()
                                }
                            }
                        }, 350L)
                    }
                }
            }.onFailure {
                deferred.complete(Unit)
                prevDeferred?.complete(Unit)
                if (pendingProxyDeferred === deferred && notifyRouteOnProxyComplete.getAndSet(false)) {
                    routeChangedListener?.invoke()
                }
                if (stopGatewayAfterClear) {
                    reconcileExecutor.execute {
                        if (synchronized(stateLock) { activeGatewayPort == 0 && activeOkHttpBridgePort == 0 }) {
                            stopNativeGatewayPreservingEvidence()
                            publishStatusFromNative()
                        }
                    }
                }
            }
        }
    }

    private fun stopNativeGatewayPreservingEvidence() {
        runCatching { recordSessionEvidence() }
        NativeEchBridge.nativeStopGateway()
    }

    // Read only pre-filtered evidence. A missing native sample (including VPN
    // pass-through or an older library) cannot establish that no cookie was set.
    fun recordSessionEvidence(ray: String = ""): Boolean {
        if (!NativeEchBridge.loaded) return false
        val rows = runCatching { NativeEchBridge.nativeTakeSessionEvidence(ray) }.getOrNull() ?: return false
        var matched = false
        for (line in rows.lineSequence()) {
            if (line.isBlank()) continue
            if (ray.isNotBlank() && line.contains(" cfRay=$ray ")) matched = true
            LinDoDiagnosticLogger.info(DiagnosticCategory.AUTH, "GatewayCookie", line)
        }
        return matched
    }

    fun proxyOverrideDiagnosticTag(): String {
        val port = lastAppliedPort
        return if (proxyOverrideActive && port > 0) "active:$port" else "cleared"
    }

    /** Cold-start sync helper invoked right after Rust `BridgeEngine` registers its host executor. */
    fun syncCurrentSnapshotToRustCore() {
        runCatching { publishStatusFromNative() }
    }

    private fun publishStatusFromNative() {
        val raw = if (NativeEchBridge.loaded) NativeEchBridge.nativeGetStatusJson() else "{}"
        val json = runCatching { JSONObject(raw) }.getOrNull() ?: JSONObject()
        val (mode, vpnNow, phys) = synchronized(stateLock) {
            Triple(currentMode, vpnActive, bestPhysicalLocked())
        }
        val fakeIpNow = synchronized(stateLock) { upstreamFakeIpDetected }
        val vpnYieldedNow = synchronized(stateLock) { vpnLockdownYielded }
        val (desiredActive, desiredBridgePort) = synchronized(stateLock) {
            (activeGatewayPort > 0) to activeOkHttpBridgePort
        }
        val dnsNet = readDnsNetwork()
        val nativeRunning = json.optBoolean("active", false)
        val nativeListenPort = json.optInt("listenPort", 0)
        val nativeActive = desiredActive && nativeRunning && nativeListenPort > 0
        val bridgeOnlyActive = !nativeActive && desiredBridgePort > 0 && nativeRunning && nativeListenPort > 0
        val snap = EchRuntimeSnapshot(
            supported = true,
            active = nativeActive,
            mode = mode,
            listenPort = if (nativeActive) nativeListenPort else 0,
            okhttpBridgePort = if (bridgeOnlyActive) nativeListenPort else 0,
            tlsBridgeOnly = bridgeOnlyActive,
            stickyIp = if (nativeActive && !json.isNull("stickyIp")) json.optString("stickyIp", "") else "",
            bypassVpnRequested = nativeActive && json.optBoolean("bypassVpnRequested", false),
            bypassVpnBound = nativeActive && json.optBoolean("bypassVpnBound", false),
            physicalIface = phys?.ifaceName.orEmpty(),
            vpnActive = vpnNow || isSystemHttpProxySet() || fakeIpNow,
            upstreamFakeIpDetected = fakeIpNow,
            vpnLockdownYielded = vpnYieldedNow && !nativeActive,
            lastBindErrno = json.optInt("lastBindErrno", 0),
            echHandshakeCount = json.optLong("echHandshakeCount", 0L),
            lastEchAccepted = json.optBoolean("lastEchAccepted", false),
            lastError = if (json.isNull("lastError")) NativeEchBridge.loadError else json.optString("lastError", NativeEchBridge.loadError),
            hasIpv4Route = dnsNet?.hasIpv4Route != false,
            privateDnsActive = dnsNet?.privateDnsActive == true
        )
        val prevActiveCount = if (EchRoutingPolicy.snapshot.active) EchRoutingPolicy.snapshot.echHandshakeCount else 0L
        EchRoutingPolicy.publishSnapshot(snap)
        if (NativeLindoCoreBridge.loaded) {
            runCatching {
                val syncRes = NativeLindoCoreBridge.callSync(
                    "ug_sync_host_ech_snapshot",
                    buildJsonObject {
                        put("supported", snap.supported)
                        put("active", snap.active)
                        put("mode", snap.mode.prefValue)
                        put("listenPort", snap.listenPort)
                        put("stickyIp", snap.stickyIp)
                        put("echHandshakeCount", snap.echHandshakeCount)
                        put("lastEchAccepted", snap.lastEchAccepted)
                        put("bypassVpnRequested", snap.bypassVpnRequested)
                        put("bypassVpnBound", snap.bypassVpnBound)
                        put("systemProxyDetected", isSystemHttpProxySet())
                        put("tunActive", vpnNow)
                        put("vpnActive", snap.vpnActive)
                        put("vpnYielded", snap.vpnLockdownYielded)
                        put("lastBindErrno", snap.lastBindErrno)
                        put("routeIface", snap.physicalIface)
                        put("upstreamFakeIpDetected", snap.upstreamFakeIpDetected)
                        put("lastError", snap.lastError)
                    }
                )
                if (syncRes == null) {
                    LinDoDiagnosticLogger.warn(
                        DiagnosticCategory.NETWORK,
                        "EchGateway",
                        "ug_sync_host_ech_snapshot returned null"
                    )
                }
            }
        }
        if (snap.active && snap.stickyIp.isNotBlank() && prevActiveCount == 0L && snap.echHandshakeCount > 0L) {
            LinDoDiagnosticLogger.info(
                DiagnosticCategory.NETWORK,
                "EchGateway",
                "Live ECH active: ${EchRoutingPolicy.toDiagnosticLine()}"
            )
        }
        // M5: Distinguish permanent OS VPN Lockdown (`EPERM=1`, `EACCES=13`) from transient
        // Doze UID-idle / radio-wake errors (`ENONET=64`, `ENETUNREACH=101`):
        // waking after long Doze sleep briefly returns `ENONET(64)` from `netd` for ~200-800ms
        // before Android lifts the UID firewall, so retry twice at +700ms before any bounded 15s yield.
        if (snap.active && snap.bypassVpnRequested && !snap.bypassVpnBound && isRuntimeBindYieldErrno(snap.lastBindErrno)) {
            val failedHandle = phys?.handle ?: synchronized(stateLock) { lastAppliedHandle }
            if (failedHandle > 0L) {
                handleBindErrnoFailure(
                    failedHandle = failedHandle,
                    errno = snap.lastBindErrno,
                    ifaceName = snap.physicalIface,
                    nowMs = System.currentTimeMillis(),
                    triggerReconcileOnYield = true,
                )
            }
        }
    }

    /**
     * Applies single-track `ug_classify_runtime_bind_errno` state transitions for physical NIC
     * socket bind failures (`ENONET=64`, `ENETUNREACH=101`, `EPERM=1`, `EACCES=13`).
     * Returns `true` when in `RETRY_TRANSIENT` (caller should keep an already-active `EchDirect`
     * gateway alive while waiting for the `+700ms` re-probe).
     */
    private fun handleBindErrnoFailure(
        failedHandle: Long,
        errno: Int,
        ifaceName: String,
        nowMs: Long,
        triggerReconcileOnYield: Boolean,
    ): Boolean {
        var scheduleDelayedRetryMs = 0L
        var logLine: String? = null
        var reconcileNow = false
        var retryingTransient = false
        synchronized(stateLock) {
            val hits = if (isTransientRadioWakeBindErrno(errno)) {
                if (transientBindErrnoHandle == failedHandle) {
                    transientBindErrnoHits + 1
                } else {
                    transientBindErrnoHandle = failedHandle
                    1
                }
            } else {
                0
            }
            if (hits > 0) {
                transientBindErrnoHits = hits
            }
            when (classifyRuntimeBindErrno(errno, hits)) {
                RuntimeBindErrnoDisposition.RETRY_TRANSIENT -> {
                    retryingTransient = true
                    if (!transientBindRetryScheduled) {
                        transientBindRetryScheduled = true
                        scheduleDelayedRetryMs = TRANSIENT_BIND_RETRY_DELAY_MS
                        logLine = "Transient physical socket bind error after Doze/wake (bindErrno=$errno, attempt=$hits, iface=$ifaceName); scheduling ${TRANSIENT_BIND_RETRY_DELAY_MS}ms re-probe"
                    }
                }
                RuntimeBindErrnoDisposition.YIELD_TEMPORARY -> {
                    if (runtimeBindYieldHandle != failedHandle || (runtimeBindYieldUntilMs in 1L..nowMs)) {
                        runtimeBindYieldHandle = failedHandle
                        runtimeBindYieldUntilMs = nowMs + TRANSIENT_BIND_YIELD_TTL_MS
                        transientBindErrnoHits = 0
                        reconcileNow = triggerReconcileOnYield
                        scheduleDelayedRetryMs = TRANSIENT_BIND_YIELD_TTL_MS + 200L
                        logLine = "Repeated physical socket bind failures (bindErrno=$errno, iface=$ifaceName); temporarily yielding bypass_vpn for ${TRANSIENT_BIND_YIELD_TTL_MS / 1000}s"
                    }
                }
                RuntimeBindErrnoDisposition.YIELD_LOCKDOWN -> {
                    if (runtimeBindYieldHandle != failedHandle || runtimeBindYieldUntilMs != 0L) {
                        runtimeBindYieldHandle = failedHandle
                        runtimeBindYieldUntilMs = 0L
                        reconcileNow = triggerReconcileOnYield
                        logLine = "Runtime physical socket bind denied by VPN lockdown (bindErrno=$errno, iface=$ifaceName); yielding bypass_vpn to SystemTlsBridge"
                    }
                }
                RuntimeBindErrnoDisposition.IGNORE -> {}
            }
        }
        logLine?.let {
            LinDoDiagnosticLogger.warn(DiagnosticCategory.NETWORK, "EchGateway", it)
        }
        if (reconcileNow) {
            reconcileExecutor.execute {
                runCatching { reconcileInternal() }
            }
        }
        if (scheduleDelayedRetryMs > 0L) {
            mainHandler.postDelayed(::reconcileAsyncIfChanged, scheduleDelayedRetryMs)
        }
        return retryingTransient
    }

    internal enum class RuntimeBindErrnoDisposition {
        IGNORE,
        RETRY_TRANSIENT,
        YIELD_TEMPORARY,
        YIELD_LOCKDOWN,
    }

    internal fun isPermanentLockdownBindErrno(errno: Int): Boolean =
        errno == 1 || errno == 13

    internal fun isTransientRadioWakeBindErrno(errno: Int): Boolean =
        errno == 64 || errno == 101

    internal fun isRuntimeBindYieldErrno(errno: Int): Boolean =
        isPermanentLockdownBindErrno(errno) || isTransientRadioWakeBindErrno(errno)

    internal fun classifyRuntimeBindErrno(
        errno: Int,
        consecutiveTransientHits: Int,
    ): RuntimeBindErrnoDisposition {
        val coreRes = if (NativeLindoCoreBridge.loaded) {
            runCatching {
                (NativeLindoCoreBridge.callSync(
                    "ug_classify_runtime_bind_errno",
                    buildJsonObject {
                        put("errno", errno)
                        put("consecutiveTransientHits", consecutiveTransientHits)
                    }
                ) as? kotlinx.serialization.json.JsonPrimitive)?.content
            }.getOrNull()
        } else {
            null
        }
        return when (coreRes) {
            "YIELD_LOCKDOWN" -> RuntimeBindErrnoDisposition.YIELD_LOCKDOWN
            "RETRY_TRANSIENT" -> RuntimeBindErrnoDisposition.RETRY_TRANSIENT
            "YIELD_TEMPORARY" -> RuntimeBindErrnoDisposition.YIELD_TEMPORARY
            "IGNORE" -> RuntimeBindErrnoDisposition.IGNORE
            else -> when {
                isPermanentLockdownBindErrno(errno) -> RuntimeBindErrnoDisposition.YIELD_LOCKDOWN
                isTransientRadioWakeBindErrno(errno) -> {
                    if (consecutiveTransientHits <= 2) {
                        RuntimeBindErrnoDisposition.RETRY_TRANSIENT
                    } else {
                        RuntimeBindErrnoDisposition.YIELD_TEMPORARY
                    }
                }
                else -> RuntimeBindErrnoDisposition.IGNORE
            }
        }
    }
}
