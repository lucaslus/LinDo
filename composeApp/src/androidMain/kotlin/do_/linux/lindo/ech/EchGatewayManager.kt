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
import do_.linux.lindo.core.diagnostics.DiagnosticCategory
import do_.linux.lindo.core.diagnostics.LinDoDiagnosticLogger
import do_.linux.lindo.core.network.EchRoutingMode
import do_.linux.lindo.core.network.EchRoutingPolicy
import do_.linux.lindo.core.network.EchRuntimeSnapshot
import do_.linux.lindo.core.network.decideEchGatewayRoute
import do_.linux.lindo.core.network.isFakeOrTunIpv4Bytes
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONObject
import java.io.File
import java.net.Inet4Address
import java.net.InetAddress
import java.util.concurrent.Executors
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

    external fun nativeGenerateCaJson(): String
    external fun nativeStartGateway(certPem: String, keyPem: String, netHandle: Long, bypassVpn: Boolean): Int
    external fun nativeStopGateway()
    external fun nativeUpdateNetwork(netHandle: Long, bypassVpn: Boolean)
    external fun nativeCanBindNetwork(netHandle: Long): Boolean
    external fun nativeVerifyLeafDer(leafDer: ByteArray, host: String): Boolean
    external fun nativeRotateStickyIp()
    external fun nativeGetStatusJson(): String
    external fun nativeProbeDirect(netHandle: Long, bypassVpn: Boolean): String
}

object EchGatewayManager {
    private const val PREF_NAME = "lindo_auth_prefs"
    private const val PREF_KEY_MODE = "ech_routing_mode"
    private const val CA_DIR = "ech_ca"
    private const val CA_CERT_FILE = "ca_cert.pem"
    private const val CA_KEY_FILE = "ca_key.pem"
    private const val RUNTIME_ECH_FAILURE_BREAKER_THRESHOLD = 3L
    private const val DIRECT_PROBE_FAIL_TTL_MS = 120_000L
    private const val RUNTIME_BREAKER_COOLDOWN_MS = 300_000L
    private val FORUM_DIRECT_PROXY_HOSTS = listOf(
        "linux.do",
        "*.linux.do",
        "ldstatic.com",
        "*.ldstatic.com",
        "idcflare.com",
        "*.idcflare.com",
        "challenges.cloudflare.com"
    )

    private data class DirectProbeCache(
        val netSig: String,
        val directOk: Boolean,
        val sideRouterBypassConfirmed: Boolean,
        val exitLoc: String,
        val exitColo: String,
        val checkedAtMs: Long = System.currentTimeMillis(),
        val runtimeBroken: Boolean = false,
        val brokenUntilMs: Long = 0L
    ) {
        fun isExpired(nowMs: Long): Boolean {
            if (runtimeBroken) {
                return brokenUntilMs > 0L && nowMs >= brokenUntilMs
            }
            if (!directOk && !sideRouterBypassConfirmed) {
                return (nowMs - checkedAtMs) >= DIRECT_PROBE_FAIL_TTL_MS
            }
            return false
        }
    }

    private data class PhysicalNetInfo(
        val handle: Long,
        val rank: Int,
        val ifaceName: String
    )

    private data class Tuple4<A, B, C, D>(
        val first: A,
        val second: B,
        val third: C,
        val fourth: D
    )

    private val initialized = AtomicBoolean(false)
    private val reconcileExecutor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "lindo-ech-ctrl").apply { isDaemon = true }
    }
    private val dnsProbeExecutor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "lindo-ech-dns-probe").apply { isDaemon = true }
    }
    private val directProbeExecutor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "lindo-ech-direct-probe").apply { isDaemon = true }
    }
    private val mainHandler = Handler(Looper.getMainLooper())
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
    private var currentMode: EchRoutingMode = EchRoutingMode.SMART_AUTO
    private var lastAppliedMode: EchRoutingMode? = null
    private var vpnActive: Boolean = false
    private var upstreamFakeIpDetected: Boolean = false
    private var lastFakeIpProbeAtMs: Long = 0L
    private var lastFakeIpProbeNetSig: String = ""
    private var lastLoggedFakeIpSample: String = ""
    private var proxyTunnelUnreachable: Boolean = false
    private var vpnLockdownYielded: Boolean = false
    private var activeGatewayPort: Int = 0
    private var lastAppliedPort: Int = 0
    private var lastAppliedHandle: Long = -1L
    private var lastAppliedBypass: Boolean = false
    private var lastAppliedVpn: Boolean = false
    private var lastAppliedDualTrack: Boolean = false
    private var activeDualTrack: Boolean = false
    private var lastProbeSig: String = ""
    private var directProbeCache: DirectProbeCache? = null
    private var directProbeInFlightSig: String? = null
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
            LinDoDiagnosticLogger.error(
                DiagnosticCategory.SYSTEM,
                "EchGateway",
                "Failed to load liblindo_ech.so: ${NativeEchBridge.loadError}"
            )
            EchRoutingPolicy.publishSnapshot(
                EchRuntimeSnapshot(
                    supported = true,
                    active = false,
                    mode = EchRoutingMode.SYSTEM_DEFAULT,
                    lastError = NativeEchBridge.loadError.ifBlank { "native library load failed" }
                )
            )
            return
        }

        currentMode = if (testForceSystemDefault) {
            EchRoutingMode.SYSTEM_DEFAULT
        } else {
            EchRoutingMode.SMART_AUTO
        }

        EchRoutingPolicy.leafVerifier = { der, host ->
            NativeEchBridge.loaded && NativeEchBridge.nativeVerifyLeafDer(der, host)
        }
        EchRoutingPolicy.onSelectMode = { nextMode ->
            onModeSelected(nextMode)
        }

        connectivityManager = appContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        seedInitialNetworkSnapshot()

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
        if (!initialized.get() || !NativeEchBridge.loaded) return
        reconcileExecutor.execute {
            runCatching {
                NativeEchBridge.nativeRotateStickyIp()
                publishStatusFromNative()
            }
        }
    }

    /**
     * Called when `SMART_AUTO` yielded to an active VPN/proxy (e.g., AdGuard local filtering VPN
     * or a dead proxy) and direct WebView requests hit confirmed DNS poison / TCP blackhole.
     * Automatically promotes `SMART_AUTO` onto ECH for the current VPN session; returns `true`
     * if ECH fallback was newly armed.
     */
    fun isUpstreamFakeIpDetected(): Boolean = synchronized(stateLock) { upstreamFakeIpDetected }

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
            proxyTunnelUnreachable = false
            directProbeCache = null
            directProbeInFlightSig = null
            if (currentMode == nextMode) {
                false
            } else {
                currentMode = nextMode
                true
            }
        }
        if (changed) {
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
            override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) {
                val isVpn = caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) || detectVpnForApp(cm)
                synchronized(stateLock) {
                    if (vpnActive != isVpn) {
                        proxyTunnelUnreachable = false
                    }
                    vpnActive = isVpn
                }
                reconcileAsyncIfChanged()
            }

            override fun onLost(network: Network) {
                synchronized(stateLock) { proxyTunnelUnreachable = false }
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
                synchronized(stateLock) {
                    proxyTunnelUnreachable = false
                    vpnActive = true
                }
                reconcileAsyncIfChanged()
            }

            override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) {
                synchronized(stateLock) {
                    if (!vpnActive) {
                        proxyTunnelUnreachable = false
                    }
                    vpnActive = true
                }
                reconcileAsyncIfChanged()
            }

            override fun onLost(network: Network) {
                val stillVpn = detectVpnForApp(cm)
                synchronized(stateLock) {
                    proxyTunnelUnreachable = false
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
        // preserve live physicalCallback entries unless explicitly disqualified or lost via pCb.onLost.
        for (handle in existingSnapshot.keys) {
            if (handle !in candidates) {
                runCatching { Network.fromNetworkHandle(handle) }.getOrNull()?.let { candidates[handle] = it }
            }
        }
        val refreshed = LinkedHashMap<Long, PhysicalNetInfo>()
        for ((handle, net) in candidates) {
            val caps = runCatching { cm.getNetworkCapabilities(net) }.getOrNull()
            if (caps == null) {
                existingSnapshot[handle]?.let { refreshed[handle] = it }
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

    private fun isSystemHttpProxySet(): Boolean =
        !System.getProperty("http.proxyHost").isNullOrBlank() ||
            !System.getProperty("https.proxyHost").isNullOrBlank()

    private fun buildNetworkProbeSignatureLocked(vpnNow: Boolean, hasSysProxy: Boolean): String {
        val physSig = physicalNetworks.entries
            .sortedBy { it.key }
            .joinToString(",") { "${it.key}:${it.value.ifaceName}:${it.value.rank}" }
        return "$vpnNow|$hasSysProxy|$physSig"
    }

    /**
     * Non-blocking off-main-thread OS DNS probe for upstream transparent Fake-IP TUN/routers
     * (e.g., host Clash/Mihomo TUN behind Android Emulator NAT, or OpenWrt/Mihomo 旁路由 returning `198.18.0.0/15`).
     * Uses a tight bounded wait so cold-start `reconcileSync()` never risks ANR and avoids booting the local
     * ECH MITM gateway when Fake-IP DNS responds in ~1–5ms. If DNS is slow, updates asynchronously and triggers
     * a clean reconcile if the state changes.
     */
    private fun probeUpstreamFakeIpIfNeeded(
        netSig: String,
        force: Boolean,
        waitMs: Long
    ): Boolean {
        val now = System.currentTimeMillis()
        val cached = synchronized(stateLock) {
            if (!force && lastFakeIpProbeNetSig == netSig && (now - lastFakeIpProbeAtMs) < 15_000L) {
                upstreamFakeIpDetected
            } else {
                null
            }
        }
        if (cached != null) return cached

        val future = dnsProbeExecutor.submit<Pair<Boolean, String>> {
            val addrs = runCatching { InetAddress.getAllByName("linux.do") }.getOrNull().orEmpty()
            val fakeAddr = addrs.firstOrNull { addr ->
                addr is Inet4Address && isFakeOrTunIpv4Bytes(addr.address)
            }
            val detected = fakeAddr != null
            val sampleIp = fakeAddr?.hostAddress.orEmpty()
            val prev = synchronized(stateLock) {
                val p = upstreamFakeIpDetected
                upstreamFakeIpDetected = detected
                lastFakeIpProbeAtMs = System.currentTimeMillis()
                lastFakeIpProbeNetSig = netSig
                if (p != detected) {
                    proxyTunnelUnreachable = false
                }
                if (detected && sampleIp.isNotBlank() && lastLoggedFakeIpSample != sampleIp) {
                    lastLoggedFakeIpSample = sampleIp
                } else if (!detected) {
                    lastLoggedFakeIpSample = ""
                }
                p
            }
            if (detected && !prev) {
                android.util.Log.i(
                    "LinDoEch",
                    "Detected upstream Fake-IP DNS for linux.do ($sampleIp); SMART_AUTO yielding to transparent proxy/TUN"
                )
                LinDoDiagnosticLogger.info(
                    DiagnosticCategory.NETWORK,
                    "EchGateway",
                    "Detected upstream Fake-IP DNS ($sampleIp); SMART_AUTO yielding to transparent proxy/TUN"
                )
            } else if (!detected && prev) {
                android.util.Log.i(
                    "LinDoEch",
                    "Upstream Fake-IP DNS cleared on network change; SMART_AUTO eligible for ECH direct"
                )
                LinDoDiagnosticLogger.info(
                    DiagnosticCategory.NETWORK,
                    "EchGateway",
                    "Upstream Fake-IP DNS cleared on network change; SMART_AUTO eligible for ECH direct"
                )
            }
            detected to sampleIp
        }

        return try {
            future.get(waitMs, TimeUnit.MILLISECONDS).first
        } catch (_: TimeoutException) {
            // Do not stall startup on slow/offline OS DNS; reconcile asynchronously once lookup settles.
            val before = synchronized(stateLock) { upstreamFakeIpDetected }
            reconcileExecutor.execute {
                val settled = runCatching { future.get(2_500L, TimeUnit.MILLISECONDS).first }.getOrNull()
                if (settled != null && settled != before) {
                    runCatching { reconcileInternal(forceModeRefresh = false) }
                }
            }
            before
        } catch (_: Throwable) {
            synchronized(stateLock) { upstreamFakeIpDetected }
        }
    }

    private fun isReverseBypassSupported(): Boolean =
        runCatching {
            WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE_REVERSE_BYPASS)
        }.getOrDefault(false)

    private fun parseTraceFields(body: String): Triple<String, String, String> {
        var ip = ""
        var loc = ""
        var colo = ""
        body.lineSequence().forEach { rawLine ->
            val line = rawLine.trim()
            when {
                line.startsWith("ip=") -> ip = line.removePrefix("ip=").trim()
                line.startsWith("loc=") -> loc = line.removePrefix("loc=").trim().uppercase()
                line.startsWith("colo=") -> colo = line.removePrefix("colo=").trim().uppercase()
            }
        }
        return Triple(ip, loc, colo)
    }

    private fun fetchSystemTraceViaDefaultNetwork(): Triple<String, String, String>? =
        runCatching {
            val conn = java.net.URL("https://linux.do/cdn-cgi/trace").openConnection() as java.net.HttpURLConnection
            conn.connectTimeout = 2_500
            conn.readTimeout = 2_500
            conn.instanceFollowRedirects = false
            conn.setRequestProperty("User-Agent", "Mozilla/5.0")
            try {
                if (conn.responseCode !in 200..299) return@runCatching null
                val body = conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
                parseTraceFields(body).takeIf { it.first.isNotBlank() }
            } finally {
                conn.disconnect()
            }
        }.getOrNull()

    private fun scheduleDirectProbeIfNeeded(
        netSig: String,
        vpnNow: Boolean,
        physHandle: Long,
        fakeIpDetected: Boolean
    ) {
        if (!NativeEchBridge.loaded) return
        val nowStart = System.currentTimeMillis()
        val shouldStart = synchronized(stateLock) {
            val cached = directProbeCache
            if ((cached != null && cached.netSig == netSig && !cached.isExpired(nowStart)) ||
                directProbeInFlightSig == netSig
            ) {
                false
            } else {
                directProbeInFlightSig = netSig
                true
            }
        }
        if (!shouldStart) return
        directProbeExecutor.execute {
            val probeKind = if (vpnNow) "local_vpn" else "side_router"
            val result = runCatching {
                val raw = NativeEchBridge.nativeProbeDirect(if (vpnNow) physHandle else 0L, vpnNow)
                val obj = JSONObject(raw)
                val ok = obj.optBoolean("ok", false)
                val directIp = obj.optString("ip", "")
                val directLoc = obj.optString("loc", "").uppercase()
                val directColo = obj.optString("colo", "").uppercase()
                val err = obj.optString("error", "")
                if (!ok) {
                    LinDoDiagnosticLogger.info(
                        DiagnosticCategory.NETWORK,
                        "EchGateway",
                        "Direct exit probe failed (kind=$probeKind, err=${err.ifBlank { "unknown" }})"
                    )
                    DirectProbeCache(
                        netSig = netSig,
                        directOk = false,
                        sideRouterBypassConfirmed = false,
                        exitLoc = "",
                        exitColo = ""
                    )
                } else if (vpnNow) {
                    LinDoDiagnosticLogger.info(
                        DiagnosticCategory.NETWORK,
                        "EchGateway",
                        "Direct exit probe passed (kind=local_vpn, directExit=$directLoc/$directColo, echAccepted=${obj.optBoolean("echAccepted", false)})"
                    )
                    DirectProbeCache(
                        netSig = netSig,
                        directOk = true,
                        sideRouterBypassConfirmed = false,
                        exitLoc = directLoc,
                        exitColo = directColo
                    )
                } else {
                    val sysTrace = fetchSystemTraceViaDefaultNetwork()
                    val sysIp = sysTrace?.first.orEmpty()
                    val sysLoc = sysTrace?.second.orEmpty()
                    val sysColo = sysTrace?.third.orEmpty()
                    val bypassConfirmed = sysIp.isNotBlank() &&
                        directIp.isNotBlank() &&
                        directIp != sysIp &&
                        directLoc.equals("CN", ignoreCase = true)
                    LinDoDiagnosticLogger.info(
                        DiagnosticCategory.NETWORK,
                        "EchGateway",
                        "Direct exit probe completed (kind=side_router, directExit=$directLoc/$directColo, sysExit=${sysLoc.ifBlank { "none" }}/${sysColo.ifBlank { "none" }}, sameIp=${directIp == sysIp}, bypassConfirmed=$bypassConfirmed)"
                    )
                    DirectProbeCache(
                        netSig = netSig,
                        directOk = true,
                        sideRouterBypassConfirmed = bypassConfirmed,
                        exitLoc = if (bypassConfirmed) directLoc else sysLoc.ifBlank { directLoc },
                        exitColo = if (bypassConfirmed) directColo else sysColo.ifBlank { directColo }
                    )
                }
            }.getOrElse { err ->
                LinDoDiagnosticLogger.info(
                    DiagnosticCategory.NETWORK,
                    "EchGateway",
                    "Direct exit probe error (kind=$probeKind, err=${err.message ?: err::class.java.simpleName})"
                )
                DirectProbeCache(
                    netSig = netSig,
                    directOk = false,
                    sideRouterBypassConfirmed = false,
                    exitLoc = "",
                    exitColo = ""
                )
            }
            val accepted = synchronized(stateLock) {
                if (directProbeInFlightSig == netSig) {
                    directProbeCache = result
                    directProbeInFlightSig = null
                    true
                } else {
                    false
                }
            }
            if (accepted) {
                reconcileExecutor.execute {
                    runCatching { reconcileInternal(forceModeRefresh = false) }
                }
            }
        }
    }

    private fun reconcileInternal(forceModeRefresh: Boolean = false) = synchronized(reconcileLock) {
        val hasSysProxy = isSystemHttpProxySet()
        val (mode, vpnNow, bestPhys, netSig) = synchronized(stateLock) {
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
        val probeWaitMs = if (Looper.myLooper() == Looper.getMainLooper()) 250L else 450L
        val fakeIpDetected = if (mode != EchRoutingMode.SYSTEM_DEFAULT && !vpnNow && !hasSysProxy) {
            probeUpstreamFakeIpIfNeeded(netSig = netSig, force = forceModeRefresh, waitMs = probeWaitMs)
        } else {
            if (vpnNow || hasSysProxy) {
                synchronized(stateLock) {
                    upstreamFakeIpDetected = false
                    lastFakeIpProbeNetSig = netSig
                    lastFakeIpProbeAtMs = System.currentTimeMillis()
                }
            }
            false
        }
        val tunnelFallback = synchronized(stateLock) { proxyTunnelUnreachable }
        val physHandle = bestPhys?.handle ?: 0L
        val needPhysProbe = vpnNow && (mode == EchRoutingMode.ECH_PRIORITY || mode == EchRoutingMode.SMART_AUTO)
        val canBindPhys = needPhysProbe &&
            physHandle != 0L &&
            NativeEchBridge.nativeCanBindNetwork(physHandle)
        val reverseBypassSupported = isReverseBypassSupported()
        val probeSig = "$netSig|fakeIp=$fakeIpDetected|bind=$canBindPhys"
        val nowMs = System.currentTimeMillis()
        val cachedProbe = synchronized(stateLock) {
            lastProbeSig = probeSig
            val existing = directProbeCache
            if (existing != null && existing.netSig == probeSig && !existing.isExpired(nowMs)) {
                existing
            } else {
                if (existing != null && existing.netSig == probeSig && existing.isExpired(nowMs)) {
                    directProbeCache = null
                }
                null
            }
        }
        val needsDirectProbe = mode != EchRoutingMode.SYSTEM_DEFAULT &&
            !hasSysProxy &&
            reverseBypassSupported &&
            ((vpnNow && canBindPhys) || (!vpnNow && fakeIpDetected))
        if (needsDirectProbe && cachedProbe == null) {
            scheduleDirectProbeIfNeeded(
                netSig = probeSig,
                vpnNow = vpnNow,
                physHandle = physHandle,
                fakeIpDetected = fakeIpDetected
            )
        }
        val routeDecision = decideEchGatewayRoute(
            mode = mode,
            vpnNow = vpnNow,
            hasSysProxy = hasSysProxy,
            canBindPhys = canBindPhys,
            proxyTunnelUnreachable = tunnelFallback,
            upstreamFakeIpDetected = fakeIpDetected,
            directProbeOk = cachedProbe?.directOk == true && !cachedProbe.runtimeBroken,
            sideRouterBypassConfirmed = cachedProbe?.sideRouterBypassConfirmed == true && !cachedProbe.runtimeBroken,
            reverseBypassSupported = reverseBypassSupported
        )
        val shouldRun = routeDecision.shouldRun
        val bypassVpn = routeDecision.bypassVpn
        val yielded = routeDecision.yielded
        val dualTrack = shouldRun && routeDecision.dualTrack
        val (prevYielded, prevMode, prevDualTrack) = synchronized(stateLock) {
            val pYield = vpnLockdownYielded
            val pMode = lastAppliedMode
            val pDual = activeDualTrack
            vpnLockdownYielded = yielded
            lastAppliedMode = mode
            activeDualTrack = dualTrack
            Triple(pYield, pMode, pDual)
        }
        val initDone = initialReconcileDone.get()
        val modeChanged = forceModeRefresh || (initDone && prevMode != null && prevMode != mode)
        val dualTrackChanged = initDone && prevDualTrack != dualTrack

        if (shouldRun) {
            val (certPem, keyPem) = ensureCaMaterial()
            val needStart = synchronized(stateLock) { activeGatewayPort <= 0 }
            if (needStart) {
                val port = NativeEchBridge.nativeStartGateway(certPem, keyPem, physHandle, bypassVpn)
                if (port > 0) {
                    synchronized(stateLock) {
                        activeGatewayPort = port
                        lastAppliedHandle = physHandle
                        lastAppliedBypass = bypassVpn
                        lastAppliedVpn = vpnNow
                    }
                    publishStatusFromNative()
                    applyWebViewProxyOverride(port, dualTrack = dualTrack, notifyRouteChanged = initDone)
                    LinDoDiagnosticLogger.info(
                        DiagnosticCategory.NETWORK,
                        "EchGateway",
                        "Started BoringSSL ECH gateway on 127.0.0.1:$port (mode=${mode.prefValue}, route=${if (dualTrack) "dual" else "ech"}, vpn=$vpnNow, bypass=$bypassVpn, iface=${bestPhys?.ifaceName.orEmpty().ifBlank { "default" }})"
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
                    val bChanged = lastAppliedBypass != bypassVpn
                    if (lastAppliedHandle != physHandle ||
                        bChanged ||
                        lastAppliedVpn != vpnNow
                    ) {
                        lastAppliedHandle = physHandle
                        lastAppliedBypass = bypassVpn
                        lastAppliedVpn = vpnNow
                        true to bChanged
                    } else {
                        false to false
                    }
                }
                if (bypassChanged || dualTrackChanged) {
                    routeStackFlipped.set(true)
                }
                if (needNetUpdate) {
                    NativeEchBridge.nativeUpdateNetwork(physHandle, bypassVpn)
                }
                if (modeChanged || dualTrackChanged) {
                    NativeEchBridge.nativeRotateStickyIp()
                }
                publishStatusFromNative()
                val portNow = synchronized(stateLock) { activeGatewayPort }
                if (portNow > 0 && (!proxyOverrideActive || lastAppliedDualTrack != dualTrack)) {
                    applyWebViewProxyOverride(portNow, dualTrack = dualTrack, notifyRouteChanged = initDone)
                } else if (initDone && (bypassChanged || modeChanged || dualTrackChanged)) {
                    dispatchRouteChangedWhenProxySettled()
                }
                if (needNetUpdate || modeChanged || dualTrackChanged) {
                    if (modeChanged || dualTrackChanged) {
                        LinDoDiagnosticLogger.info(
                            DiagnosticCategory.NETWORK,
                            "EchGateway",
                            "Refreshed BoringSSL ECH gateway on 127.0.0.1:$portNow (mode=${mode.prefValue}, route=${if (dualTrack) "dual" else "ech"}, vpn=$vpnNow, bypass=$bypassVpn, iface=${bestPhys?.ifaceName.orEmpty().ifBlank { "default" }})"
                        )
                    }
                    scheduleDelayedStatusRefresh()
                }
            }
        } else {
            val wasRunning = synchronized(stateLock) {
                val r = activeGatewayPort > 0
                activeGatewayPort = 0
                lastAppliedHandle = -1L
                lastAppliedBypass = false
                lastAppliedVpn = vpnNow
                r
            }
            if (wasRunning || modeChanged) {
                NativeEchBridge.nativeRotateStickyIp()
            }
            if (yielded && (wasRunning || !prevYielded)) {
                LinDoDiagnosticLogger.warn(
                    DiagnosticCategory.NETWORK,
                    "EchGateway",
                    "Yielded ECH gateway to locked VPN tunnel (mode=${mode.prefValue}, iface=${bestPhys?.ifaceName.orEmpty().ifBlank { "none" }})"
                )
            } else if (wasRunning) {
                LinDoDiagnosticLogger.info(
                    DiagnosticCategory.NETWORK,
                    "EchGateway",
                    "Stopped BoringSSL ECH gateway (mode=${mode.prefValue}, vpn=$vpnNow)"
                )
            }
            if (proxyOverrideActive) {
                publishStatusFromNative()
                clearWebViewProxyOverride(
                    stopGatewayAfterClear = wasRunning,
                    notifyRouteChanged = initDone
                )
            } else {
                if (wasRunning) {
                    NativeEchBridge.nativeStopGateway()
                }
                publishStatusFromNative()
                if (initDone && (wasRunning || modeChanged)) {
                    dispatchRouteChangedWhenProxySettled()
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

    private fun applyWebViewProxyOverride(
        port: Int,
        dualTrack: Boolean = false,
        notifyRouteChanged: Boolean = false
    ) {
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE)) {
            if (notifyRouteChanged) {
                dispatchRouteChangedWhenProxySettled()
            }
            return
        }
        val effectiveDualTrack = dualTrack && isReverseBypassSupported()
        if (lastAppliedPort == port && proxyOverrideActive && lastAppliedDualTrack == effectiveDualTrack) {
            if (notifyRouteChanged) {
                dispatchRouteChangedWhenProxySettled()
            }
            return
        }
        if (!proxyOverrideActive || lastAppliedDualTrack != effectiveDualTrack) {
            routeStackFlipped.set(true)
        }
        lastAppliedPort = port
        lastAppliedDualTrack = effectiveDualTrack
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
                val builder = ProxyConfig.Builder()
                    .addProxyRule("http://127.0.0.1:$port")
                if (effectiveDualTrack) {
                    FORUM_DIRECT_PROXY_HOSTS.forEach { builder.addBypassRule(it) }
                    builder.setReverseBypassEnabled(true)
                } else {
                    builder.addDirect()
                }
                val cfg = builder.build()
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
                NativeEchBridge.nativeStopGateway()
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
        lastAppliedDualTrack = false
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
                                if (synchronized(stateLock) { activeGatewayPort == 0 }) {
                                    NativeEchBridge.nativeStopGateway()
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
                        if (synchronized(stateLock) { activeGatewayPort == 0 }) {
                            NativeEchBridge.nativeStopGateway()
                            publishStatusFromNative()
                        }
                    }
                }
            }
        }
    }

    private fun publishStatusFromNative() {
        val raw = if (NativeEchBridge.loaded) NativeEchBridge.nativeGetStatusJson() else "{}"
        val json = runCatching { JSONObject(raw) }.getOrNull() ?: JSONObject()
        val hasSysProxy = isSystemHttpProxySet()
        val (mode, vpnNow, phys) = synchronized(stateLock) {
            Triple(currentMode, vpnActive, bestPhysicalLocked())
        }
        val fakeIpNow = synchronized(stateLock) { upstreamFakeIpDetected }
        val (vpnYieldNow, desiredActive, dualTrackNow) = synchronized(stateLock) {
            Triple(vpnLockdownYielded, activeGatewayPort > 0, activeDualTrack)
        }
        val cachedProbe = synchronized(stateLock) { directProbeCache }
        val consecutiveFailures = json.optLong("consecutiveEchFailures", 0L)
        if (dualTrackNow && consecutiveFailures >= RUNTIME_ECH_FAILURE_BREAKER_THRESHOLD) {
            val nowMs = System.currentTimeMillis()
            val tripped = synchronized(stateLock) {
                val cur = directProbeCache
                if (cur != null && cur.runtimeBroken && nowMs < cur.brokenUntilMs) {
                    false
                } else {
                    val targetSig = cur?.netSig ?: lastProbeSig
                    directProbeCache = DirectProbeCache(
                        netSig = targetSig,
                        directOk = false,
                        sideRouterBypassConfirmed = false,
                        exitLoc = cur?.exitLoc.orEmpty(),
                        exitColo = cur?.exitColo.orEmpty(),
                        checkedAtMs = nowMs,
                        runtimeBroken = true,
                        brokenUntilMs = nowMs + RUNTIME_BREAKER_COOLDOWN_MS
                    )
                    directProbeInFlightSig = null
                    true
                }
            }
            if (tripped) {
                LinDoDiagnosticLogger.warn(
                    DiagnosticCategory.NETWORK,
                    "EchGateway",
                    "Dual-track ECH hit $consecutiveFailures consecutive upstream failures; falling back to system proxy/VPN"
                )
                reconcileExecutor.execute {
                    runCatching { reconcileInternal(forceModeRefresh = false) }
                }
            }
        }
        val nativeActive = desiredActive && json.optBoolean("active", false)
        val snap = EchRuntimeSnapshot(
            supported = true,
            active = nativeActive,
            mode = mode,
            listenPort = if (nativeActive) json.optInt("listenPort", 0) else 0,
            stickyIp = if (nativeActive) json.optString("stickyIp", "") else "",
            bypassVpnRequested = nativeActive && json.optBoolean("bypassVpnRequested", false),
            bypassVpnBound = nativeActive && json.optBoolean("bypassVpnBound", false),
            physicalIface = phys?.ifaceName.orEmpty(),
            vpnActive = vpnNow || hasSysProxy || fakeIpNow,
            localVpnActive = vpnNow,
            systemProxyActive = hasSysProxy,
            upstreamFakeIpDetected = fakeIpNow,
            dualTrackActive = nativeActive && dualTrackNow,
            directProbeExitLoc = cachedProbe?.exitLoc.orEmpty(),
            directProbeExitColo = cachedProbe?.exitColo.orEmpty(),
            vpnLockdownYielded = vpnYieldNow,
            lastBindErrno = json.optInt("lastBindErrno", 0),
            echHandshakeCount = json.optLong("echHandshakeCount", 0L),
            lastEchAccepted = json.optBoolean("lastEchAccepted", false),
            lastError = json.optString("lastError", NativeEchBridge.loadError)
        )
        val prevActiveCount = if (EchRoutingPolicy.snapshot.active) EchRoutingPolicy.snapshot.echHandshakeCount else 0L
        EchRoutingPolicy.publishSnapshot(snap)
        if (snap.active && prevActiveCount == 0L && snap.echHandshakeCount > 0L) {
            LinDoDiagnosticLogger.info(
                DiagnosticCategory.NETWORK,
                "EchGateway",
                "Live ECH active: ${EchRoutingPolicy.toDiagnosticLine()}"
            )
        }
    }
}
