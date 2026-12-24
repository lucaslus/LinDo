// @contract
// Owned state:    none (MainActivity extension functions / modal composable; state remains on MainActivity)
// Inputs/Events:  computeTransportSignature, clearTempPreVerifyCfBackup, handleNetworkRestoreRecycle, dispatchNetworkRestoreRecycle, register/unregisterNetworkRecoveryMonitor
// Forbidden:      changing lock/mutex acquisition order or lifecycle callback sequence
// Log tag:        [webview.network_recovery]
// Targeted test:  scripts/fast-verify.sh --compose-only

package do_.linux.lindo

import do_.linux.lindo.ui.PlatformSessionRecovery

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import do_.linux.lindo.core.network.NetworkPolicyEngine
import do_.linux.lindo.core.network.LinuxDoRepository
import do_.linux.lindo.core.session.UserApiKeyAuthManager
import do_.linux.lindo.core.diagnostics.DiagnosticCategory
import do_.linux.lindo.core.diagnostics.LinDoDiagnosticLogger
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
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
    val (routeFlipped, currentTransportSig) = synchronized(networkMonitorLock) {
        val flipped = do_.linux.lindo.ech.EchGatewayManager.consumeRouteStackFlip() || pendingVpnRouteFlipped
        pendingVpnRouteFlipped = false
        flipped to activeTransportSignature
    }
    // M3: Notify Rust BridgeEngine AFTER ECH reconciliation with the real canonical route signature
    // (never a static "{}" before reconcile) so consecutive Wi-Fi/5G/VPN switches always recycle
    // pools and reset stale challenge cooldowns & screentrack state.
    val echSnap = do_.linux.lindo.core.network.EchRoutingPolicy.snapshot
    val realSig = "${echSnap.active}|${echSnap.listenPort}|${echSnap.mode.name}|${echSnap.vpnActive}|${echSnap.bypassVpnBound}|${echSnap.physicalIface}|${currentTransportSig}|${if (routeFlipped) System.nanoTime() else 0L}"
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
    var jobToCancel: Job? = null
    var jobToStart: Job? = null
    synchronized(networkMonitorLock) {
        if (!networkMonitorRegistered) return
        val elapsed = now - lastNetworkRestoreNotifyAtMs
        val waitMs = when {
            coalesceDelayMs > 0L -> coalesceDelayMs
            elapsed >= 2_500L -> {
                lastNetworkRestoreNotifyAtMs = now
                0L
            }
            else -> (2_500L - elapsed).coerceAtLeast(600L)
        }
        val token = ++trailingNetworkRestoreToken
        jobToCancel = trailingNetworkRestoreJob
        val scheduled = activityScope.launch(start = kotlinx.coroutines.CoroutineStart.LAZY) {
            if (waitMs > 0L) {
                delay(waitMs)
                val stillCurrent = synchronized(networkMonitorLock) {
                    if (!networkMonitorRegistered || trailingNetworkRestoreToken != token) {
                        false
                    } else {
                        lastNetworkRestoreNotifyAtMs = System.currentTimeMillis()
                        true
                    }
                }
                if (!stillCurrent) return@launch
            } else {
                val stillCurrent = synchronized(networkMonitorLock) {
                    networkMonitorRegistered && trailingNetworkRestoreToken == token
                }
                if (!stillCurrent) return@launch
            }
            handleNetworkRestoreRecycle()
        }
        trailingNetworkRestoreJob = scheduled
        jobToStart = scheduled
    }
    jobToCancel?.cancel()
    jobToStart?.start()
}

internal fun MainActivity.registerNetworkRecoveryMonitor() {
    val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return
    val callback = object : ConnectivityManager.NetworkCallback() {
        override fun onLost(network: Network) {
            val available = cm.activeNetwork != null
            do_.linux.lindo.core.runUiSafeStateWrite {
                PlatformSessionRecovery.networkAvailable = available
            }
            val lostPrevSig = synchronized(networkMonitorLock) {
                if (!networkMonitorRegistered) {
                    null
                } else if (network.networkHandle == activeValidatedNetworkHandle) {
                    val prev = activeTransportSignature.ifBlank { "none" }
                    activeValidatedNetworkHandle = 0L
                    activeTransportSignature = ""
                    hadNetworkInterruption = true
                    prev
                } else {
                    null
                }
            }
            if (lostPrevSig != null) {
                LinDoDiagnosticLogger.warn(
                    DiagnosticCategory.NETWORK,
                    "NetMonitor",
                    "[webview.network_recovery][lost] session_gen=${UserApiKeyAuthManager.sessionGeneration} req_id=- tab_id=api_host attempt=- prev=$lostPrevSig"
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
                synchronized(networkMonitorLock) {
                    if (networkMonitorRegistered && network.networkHandle == activeValidatedNetworkHandle) {
                        hadNetworkInterruption = true
                    }
                }
                return
            }
            val handle = network.networkHandle
            val rawSig = computeTransportSignature(cm, network, networkCapabilities)
            val effectiveSig = do_.linux.lindo.core.network.NetworkPolicyEngine.normalizeEffectiveNetworkSignature(rawSig)
            val physNow = do_.linux.lindo.core.network.NetworkPolicyEngine.extractPhysicalTransportSet(rawSig)

            var physJobToCancel: Job? = null
            var netJobToCancel: Job? = null
            var physJobToStart: Job? = null
            var netJobToStart: Job? = null

            synchronized(networkMonitorLock) {
                if (!networkMonitorRegistered) return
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
                        val token = ++physicalUplinkDebounceToken
                        physJobToCancel = physicalUplinkDebounceJob
                        val job = activityScope.launch(start = kotlinx.coroutines.CoroutineStart.LAZY) {
                            delay(2_000L)
                            val transition = synchronized(networkMonitorLock) {
                                if (!networkMonitorRegistered || physicalUplinkDebounceToken != token) {
                                    null
                                } else {
                                    val settledRaw = activeTransportSignature
                                    val settledPhys = do_.linux.lindo.core.network.NetworkPolicyEngine.extractPhysicalTransportSet(settledRaw)
                                    if (settledPhys.isEmpty() || settledPhys == lastCommittedPhysicalTransports) {
                                        null
                                    } else {
                                        val prevPhys = lastCommittedPhysicalTransports
                                        lastCommittedPhysicalTransports = settledPhys
                                        Triple(prevPhys, settledPhys, settledRaw)
                                    }
                                }
                            } ?: return@launch
                            val (prevPhys, settledPhys, settledRaw) = transition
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
                        physicalUplinkDebounceJob = job
                        physJobToStart = job
                    } else if (physNow == lastCommittedPhysicalTransports) {
                        ++physicalUplinkDebounceToken
                        physJobToCancel = physicalUplinkDebounceJob
                        physicalUplinkDebounceJob = null
                    }
                } else {
                    ++physicalUplinkDebounceToken
                    physJobToCancel = physicalUplinkDebounceJob
                    physicalUplinkDebounceJob = null
                    val token = ++networkChangeDebounceToken
                    netJobToCancel = networkChangeDebounceJob
                    val job = activityScope.launch(start = kotlinx.coroutines.CoroutineStart.LAZY) {
                        delay(MainActivity.NETWORK_CHANGE_DEBOUNCE_MS)
                        val transition = synchronized(networkMonitorLock) {
                            if (!networkMonitorRegistered || networkChangeDebounceToken != token) {
                                null
                            } else {
                                val settledRaw = activeTransportSignature.ifBlank { rawSig }
                                val settledEffective = do_.linux.lindo.core.network.NetworkPolicyEngine.normalizeEffectiveNetworkSignature(settledRaw)
                                if (!wasInterrupted && settledEffective == lastCommittedEffectiveNetSig) {
                                    null
                                } else {
                                    val prevSig = lastCommittedEffectiveNetSig.ifBlank { "none" }
                                    lastCommittedEffectiveNetSig = settledEffective
                                    lastCommittedPhysicalTransports = do_.linux.lindo.core.network.NetworkPolicyEngine.extractPhysicalTransportSet(settledRaw)
                                    if (prevSig != "none" && prevSig.contains("vpn") != settledEffective.contains("vpn")) {
                                        pendingVpnRouteFlipped = true
                                    }
                                    Triple(prevSig, settledEffective, settledRaw)
                                }
                            }
                        } ?: return@launch
                        val (prevSig, settledEffective, settledRaw) = transition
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
                    networkChangeDebounceJob = job
                    netJobToStart = job
                }
            }

            physJobToCancel?.cancel()
            netJobToCancel?.cancel()
            physJobToStart?.start()
            netJobToStart?.start()
        }

        override fun onLinkPropertiesChanged(network: Network, linkProperties: android.net.LinkProperties) {
            val matchesActive = synchronized(networkMonitorLock) {
                networkMonitorRegistered &&
                    activeValidatedNetworkHandle != 0L &&
                    network.networkHandle == activeValidatedNetworkHandle
            }
            if (!matchesActive) return
            val caps = runCatching { cm.getNetworkCapabilities(network) }.getOrNull() ?: return
            val hasValidatedInternet =
                caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
                    caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
            if (!hasValidatedInternet) return
            val rawSig = computeTransportSignature(cm, network, caps)
            val effectiveSig = do_.linux.lindo.core.network.NetworkPolicyEngine.normalizeEffectiveNetworkSignature(rawSig)
            var jobToCancel: Job? = null
            var jobToStart: Job? = null
            synchronized(networkMonitorLock) {
                if (!networkMonitorRegistered) return
                activeTransportSignature = rawSig
                if (lastCommittedEffectiveNetSig.isNotEmpty() && effectiveSig != lastCommittedEffectiveNetSig) {
                    val token = ++networkChangeDebounceToken
                    jobToCancel = networkChangeDebounceJob
                    val job = activityScope.launch(start = kotlinx.coroutines.CoroutineStart.LAZY) {
                        delay(MainActivity.NETWORK_CHANGE_DEBOUNCE_MS)
                        val transition = synchronized(networkMonitorLock) {
                            if (!networkMonitorRegistered || networkChangeDebounceToken != token) {
                                null
                            } else {
                                val settledRaw = activeTransportSignature.ifBlank { rawSig }
                                val settledEffective = do_.linux.lindo.core.network.NetworkPolicyEngine.normalizeEffectiveNetworkSignature(settledRaw)
                                if (settledEffective == lastCommittedEffectiveNetSig) {
                                    null
                                } else {
                                    val prevSig = lastCommittedEffectiveNetSig
                                    lastCommittedEffectiveNetSig = settledEffective
                                    if (prevSig.contains("vpn") != settledEffective.contains("vpn")) {
                                        pendingVpnRouteFlipped = true
                                    }
                                    Triple(prevSig, settledEffective, settledRaw)
                                }
                            }
                        } ?: return@launch
                        val (prevSig, settledEffective, settledRaw) = transition
                        LinDoDiagnosticLogger.info(
                            DiagnosticCategory.NETWORK,
                            "NetMonitor",
                            "Link properties changed ($prevSig -> $settledEffective, raw=$settledRaw)"
                        )
                        dispatchNetworkRestoreRecycle()
                    }
                    networkChangeDebounceJob = job
                    jobToStart = job
                }
            }
            jobToCancel?.cancel()
            jobToStart?.start()
        }
    }
    val initialNet = runCatching { cm.activeNetwork }.getOrNull()
    val initialCaps = runCatching { initialNet?.let { cm.getNetworkCapabilities(it) } }.getOrNull()
    val initiallyValidated = initialCaps != null &&
        initialCaps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
        initialCaps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
    val initialInternet = initialCaps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true
    val initialRawSig = if (initiallyValidated && initialNet != null) {
        computeTransportSignature(cm, initialNet, initialCaps)
    } else {
        ""
    }
    val claimed = synchronized(networkMonitorLock) {
        if (connectivityCallback != null || networkMonitorRegistered) {
            false
        } else {
            connectivityCallback = callback
            networkMonitorRegistered = true
            if (initiallyValidated && initialNet != null) {
                activeValidatedNetworkHandle = initialNet.networkHandle
                activeTransportSignature = initialRawSig
                lastCommittedEffectiveNetSig = do_.linux.lindo.core.network.NetworkPolicyEngine.normalizeEffectiveNetworkSignature(initialRawSig)
                lastCommittedPhysicalTransports = do_.linux.lindo.core.network.NetworkPolicyEngine.extractPhysicalTransportSet(initialRawSig)
                hadNetworkInterruption = false
            } else {
                activeValidatedNetworkHandle = 0L
                activeTransportSignature = ""
                lastCommittedEffectiveNetSig = ""
                lastCommittedPhysicalTransports = ""
                hadNetworkInterruption = true
            }
            true
        }
    }
    if (!claimed) return
    do_.linux.lindo.core.runUiSafeStateWrite {
        PlatformSessionRecovery.networkAvailable = initialInternet
    }
    val registeredOk = runCatching {
        cm.registerDefaultNetworkCallback(callback)
    }.isSuccess
    if (!registeredOk) {
        synchronized(networkMonitorLock) {
            if (connectivityCallback === callback) {
                connectivityCallback = null
                networkMonitorRegistered = false
            }
        }
        return
    }
    // If unregisterNetworkRecoveryMonitor() ran concurrently while registerDefaultNetworkCallback was
    // executing, unregister immediately so the NetworkCallback can never leak.
    val detachedDuringRegister = synchronized(networkMonitorLock) {
        connectivityCallback !== callback || !networkMonitorRegistered
    }
    if (detachedDuringRegister) {
        runCatching { cm.unregisterNetworkCallback(callback) }
    }
}

internal fun MainActivity.unregisterNetworkRecoveryMonitor() {
    val jobsAndCb = synchronized(networkMonitorLock) {
        networkMonitorRegistered = false
        ++trailingNetworkRestoreToken
        ++physicalUplinkDebounceToken
        ++networkChangeDebounceToken
        val j1 = networkChangeDebounceJob
        val j2 = physicalUplinkDebounceJob
        val j3 = trailingNetworkRestoreJob
        val cb = connectivityCallback
        networkChangeDebounceJob = null
        physicalUplinkDebounceJob = null
        trailingNetworkRestoreJob = null
        connectivityCallback = null
        listOf(j1, j2, j3) to cb
    }
    jobsAndCb.first.forEach { it?.cancel() }
    val cb = jobsAndCb.second ?: return
    val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return
    runCatching { cm.unregisterNetworkCallback(cb) }
}

