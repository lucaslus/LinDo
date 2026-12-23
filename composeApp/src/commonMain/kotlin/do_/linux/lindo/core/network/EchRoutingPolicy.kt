package do_.linux.lindo.core.network

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import do_.linux.lindo.core.NativeLindoCoreBridge
import do_.linux.lindo.core.runUiSafeStateWrite
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import java.net.InetAddress

const val ECH_ROUTING_MODE_PREF_KEY_V3 = "ech_routing_mode_v3"

private fun fallbackParseMode(raw: String?): EchRoutingMode = when (raw?.trim()?.lowercase()) {
    "system_default", "off", "disabled" -> EchRoutingMode.SYSTEM_DEFAULT
    "smart_auto", "auto", "proxy_first", "ech_priority", "direct_only", "smart_bypass" -> EchRoutingMode.SMART_AUTO
    else -> EchRoutingMode.FORCE_DIRECT
}

internal fun resolveOrMigrateAndroidRoutingModeWith(
    storedV3Pref: String?,
    persistV3Pref: (String) -> Unit,
    syncCallObject: (String, kotlinx.serialization.json.JsonObject) -> kotlinx.serialization.json.JsonObject?
): EchRoutingMode {
    val res = runCatching {
        syncCallObject(
            "ug_ech_migrate_v71",
            buildJsonObject { put("storedV3Pref", storedV3Pref?.let(::JsonPrimitive) ?: JsonNull) }
        )
    }.getOrNull()
    val prefValue = res?.get("prefValue")?.jsonPrimitive?.contentOrNull
        ?: res?.get("mode")?.jsonPrimitive?.contentOrNull
    if (res == null || prefValue == null) {
        val clean = storedV3Pref?.trim().orEmpty()
        if (clean.isEmpty()) {
            persistV3Pref(EchRoutingMode.FORCE_DIRECT.prefValue)
            return EchRoutingMode.FORCE_DIRECT
        }
        return fallbackParseMode(clean)
    }
    val mode = when (prefValue) {
        "system_default" -> EchRoutingMode.SYSTEM_DEFAULT
        "smart_auto" -> EchRoutingMode.SMART_AUTO
        else -> EchRoutingMode.FORCE_DIRECT
    }
    if (res["persist"]?.jsonPrimitive?.booleanOrNull == true) {
        persistV3Pref(prefValue)
    }
    return mode
}

fun resolveOrMigrateAndroidRoutingMode(
    storedV3Pref: String?,
    persistV3Pref: (String) -> Unit
): EchRoutingMode {
    if (!NativeLindoCoreBridge.loaded) {
        val clean = storedV3Pref?.trim().orEmpty()
        if (clean.isEmpty()) {
            persistV3Pref(EchRoutingMode.FORCE_DIRECT.prefValue)
            return EchRoutingMode.FORCE_DIRECT
        }
        return fallbackParseMode(clean)
    }
    return resolveOrMigrateAndroidRoutingModeWith(
        storedV3Pref = storedV3Pref,
        persistV3Pref = persistV3Pref,
        syncCallObject = { cmd, args -> NativeLindoCoreBridge.callSyncObjectOrNull(cmd, args) }
    )
}

enum class EchRoutingMode(
    val prefValue: String,
    val labelZh: String,
    val descZh: String
) {
    SMART_AUTO(
        prefValue = "smart_auto",
        labelZh = "代理优先",
        descZh = "开启代理或 VPN 时优先使用代理通道，无代理时自动启用内置 ECH 直连；切换实时生效，无需重启"
    ),
    FORCE_DIRECT(
        prefValue = "ech_force_direct",
        labelZh = "内部默认",
        descZh = "默认启用内置 DoH + ECH 物理直连（开启代理或 VPN 时仍自动绕过异常代理分流）；切换实时生效，无需重启"
    ),
    SYSTEM_DEFAULT(
        prefValue = "system_default",
        labelZh = "跟随系统网络",
        descZh = "关闭内置 ECH 直连，完全沿用系统默认 DNS 与网络栈；切换实时生效，无需重启"
    );

    companion object {
        // Delegates mode normalization to crates/lindo-core (`ug_ech_parse_mode`).
        fun fromPref(raw: String?): EchRoutingMode {
            if (!NativeLindoCoreBridge.loaded) return fallbackParseMode(raw)
            val parsed = runCatching {
                NativeLindoCoreBridge.callSyncNullableString(
                    "ug_ech_parse_mode",
                    buildJsonObject { put("rawMode", raw.orEmpty()) }
                )
            }.getOrNull()
            return when (parsed) {
                "system_default" -> SYSTEM_DEFAULT
                "smart_auto" -> SMART_AUTO
                "ech_force_direct" -> FORCE_DIRECT
                else -> fallbackParseMode(raw)
            }
        }
    }
}

internal enum class SystemDnsClassification {
    FAKE_IP, PUBLIC, UNKNOWN;

    companion object {
        internal fun classifyFallback(addresses: List<InetAddress>): SystemDnsClassification {
            if (addresses.isEmpty()) return UNKNOWN
            if (addresses.any { addr ->
                    val b = addr.address
                    b.size == 4 && (b[0].toInt() and 0xFF) == 198 && (b[1].toInt() and 0xFF) in 18..19
                }) return FAKE_IP
            val allPublic = addresses.all { addr ->
                val b = addr.address
                if (b.size == 4) {
                    val o0 = b[0].toInt() and 0xFF
                    val o1 = b[1].toInt() and 0xFF
                    !addr.isAnyLocalAddress &&
                        !addr.isLoopbackAddress &&
                        !addr.isLinkLocalAddress &&
                        !addr.isSiteLocalAddress &&
                        !addr.isMulticastAddress &&
                        !isFakeOrTunIpv4Bytes(b) &&
                        o0 in 1..223 &&
                        !(o0 == 100 && o1 in 64..127)
                } else if (b.size == 16) {
                    val first = b[0].toInt() and 0xFF
                    val second = b[1].toInt() and 0xFF
                    val third = b[2].toInt() and 0xFF
                    val fourth = b[3].toInt() and 0xFF
                    first in 0x20..0x3f && !(first == 0x20 && second == 0x01 && third == 0x0d && fourth == 0xb8)
                } else {
                    false
                }
            }
            return if (allPublic) PUBLIC else UNKNOWN
        }

        internal fun classifyWith(
            addresses: List<InetAddress>,
            syncCallString: (String, kotlinx.serialization.json.JsonObject) -> String?
        ): SystemDnsClassification {
            val res = runCatching {
                syncCallString(
                    "ug_classify_system_dns",
                    buildJsonObject {
                        put("addresses", buildJsonArray {
                            addresses.forEach { add(JsonPrimitive(it.hostAddress.orEmpty())) }
                        })
                    }
                )
            }.getOrNull() ?: return classifyFallback(addresses)
            return when (res) {
                "FAKE_IP" -> FAKE_IP
                "PUBLIC" -> PUBLIC
                "UNKNOWN" -> UNKNOWN
                else -> classifyFallback(addresses)
            }
        }

        fun classify(addresses: List<InetAddress>): SystemDnsClassification {
            if (!NativeLindoCoreBridge.loaded) return classifyFallback(addresses)
            return classifyWith(
                addresses = addresses,
                syncCallString = { cmd, args -> NativeLindoCoreBridge.callSyncStringOrNull(cmd, args) }
            )
        }
    }
}

internal class FakeIpProbeHistory(provisional: Boolean = false) {
    @Volatile private var handleId: Long = createNativeHandle(provisional)
    @Volatile private var cachedDetected: Boolean = provisional
    @Volatile private var cachedConfirmed: Boolean = !provisional
    @Volatile private var cachedAwaitingSecondPublic: Boolean = false
    @Volatile private var fallbackConsecutivePublic: Int = 0
    @Volatile private var closed: Boolean = false

    private fun createNativeHandle(provisionalFlag: Boolean): Long {
        if (!NativeLindoCoreBridge.loaded) return 0L
        return runCatching {
            NativeLindoCoreBridge.callSyncLong(
                "ug_fakeip_create",
                buildJsonObject { put("provisional", provisionalFlag) }
            )
        }.getOrDefault(0L)
    }

    private fun applySnapshot(snap: kotlinx.serialization.json.JsonObject) {
        if (snap.isEmpty()) return
        cachedDetected = snap["detected"]?.jsonPrimitive?.booleanOrNull ?: cachedDetected
        cachedConfirmed = snap["confirmed"]?.jsonPrimitive?.booleanOrNull ?: cachedConfirmed
        cachedAwaitingSecondPublic = snap["awaitingSecondPublic"]?.jsonPrimitive?.booleanOrNull ?: cachedAwaitingSecondPublic
        fallbackConsecutivePublic = if (cachedAwaitingSecondPublic) 1 else 0
    }

    private fun applyDiscardFallback() {
        if (!cachedConfirmed) {
            cachedDetected = false
            cachedConfirmed = true
            cachedAwaitingSecondPublic = false
            fallbackConsecutivePublic = 0
        }
    }

    private fun applyObserveFallback(result: SystemDnsClassification) {
        if (result != SystemDnsClassification.UNKNOWN) {
            applyDiscardFallback()
        }
        when (result) {
            SystemDnsClassification.FAKE_IP -> {
                cachedDetected = true
                fallbackConsecutivePublic = 0
                cachedAwaitingSecondPublic = false
            }
            SystemDnsClassification.UNKNOWN -> {
                fallbackConsecutivePublic = 0
                cachedAwaitingSecondPublic = false
            }
            SystemDnsClassification.PUBLIC -> {
                if (cachedDetected) {
                    fallbackConsecutivePublic += 1
                    if (fallbackConsecutivePublic >= 2) {
                        cachedDetected = false
                        fallbackConsecutivePublic = 0
                        cachedAwaitingSecondPublic = false
                    } else {
                        cachedAwaitingSecondPublic = true
                    }
                }
            }
        }
    }

    private fun invokeNativeOrRehydrate(
        cmd: String,
        extra: kotlinx.serialization.json.JsonObjectBuilder.() -> Unit = {}
    ): kotlinx.serialization.json.JsonObject? {
        if (!NativeLindoCoreBridge.loaded) return null
        if (handleId <= 0L) {
            handleId = createNativeHandle(!cachedConfirmed)
        }
        if (handleId <= 0L) return null
        val first = NativeLindoCoreBridge.callSync(
            cmd,
            buildJsonObject {
                put("handle", handleId)
                extra()
            }
        )
        if (first is kotlinx.serialization.json.JsonObject) {
            return first
        }
        // Handle was evicted by the bounded 256-entry LRU pool (or transient error): destroy old handle before rehydrating.
        val prevHandle = handleId
        if (prevHandle > 0L) {
            runCatching {
                NativeLindoCoreBridge.callSync(
                    "ug_fakeip_destroy",
                    buildJsonObject { put("handle", prevHandle) }
                )
            }
        }
        val nextHandle = createNativeHandle(!cachedConfirmed)
        handleId = nextHandle
        if (nextHandle <= 0L) return null
        if (cachedConfirmed && cachedDetected) {
            NativeLindoCoreBridge.callSync(
                "ug_fakeip_observe",
                buildJsonObject {
                    put("handle", nextHandle)
                    put("result", SystemDnsClassification.FAKE_IP.name)
                }
            )
            if (cachedAwaitingSecondPublic) {
                NativeLindoCoreBridge.callSync(
                    "ug_fakeip_observe",
                    buildJsonObject {
                        put("handle", nextHandle)
                        put("result", SystemDnsClassification.PUBLIC.name)
                    }
                )
            }
        }
        val retried = NativeLindoCoreBridge.callSync(
            cmd,
            buildJsonObject {
                put("handle", nextHandle)
                extra()
            }
        )
        return retried as? kotlinx.serialization.json.JsonObject
    }

    val detected: Boolean get() = cachedDetected
    val confirmed: Boolean get() = cachedConfirmed
    val awaitingSecondPublic: Boolean get() = cachedAwaitingSecondPublic

    fun discardHint() {
        if (closed) return
        val snap = invokeNativeOrRehydrate("ug_fakeip_discard")
        if (snap != null) applySnapshot(snap) else applyDiscardFallback()
    }

    fun observe(result: SystemDnsClassification) {
        if (closed) return
        val snap = invokeNativeOrRehydrate("ug_fakeip_observe") {
            put("result", result.name)
        }
        if (snap != null) applySnapshot(snap) else applyObserveFallback(result)
    }

    fun close() {
        if (closed) return
        closed = true
        val h = handleId
        handleId = 0L
        if (h > 0L) {
            runCatching {
                NativeLindoCoreBridge.callSync(
                    "ug_fakeip_destroy",
                    buildJsonObject { put("handle", h) }
                )
            }
        }
    }
}

data class EchRuntimeSnapshot(
    val supported: Boolean = false,
    val active: Boolean = false,
    val mode: EchRoutingMode = EchRoutingMode.FORCE_DIRECT,
    val listenPort: Int = 0,
    val okhttpBridgePort: Int = 0,
    val tlsBridgeOnly: Boolean = false,
    val stickyIp: String = "",
    val bypassVpnRequested: Boolean = false,
    val bypassVpnBound: Boolean = false,
    val physicalIface: String = "",
    val vpnActive: Boolean = false,
    val upstreamFakeIpDetected: Boolean = false,
    val vpnLockdownYielded: Boolean = false,
    val lastBindErrno: Int = 0,
    val echHandshakeCount: Long = 0L,
    val lastEchAccepted: Boolean = false,
    val lastError: String = "",
    val hasIpv4Route: Boolean = true,
    val privateDnsActive: Boolean = false
)

data class EchRouteDecision(
    val shouldRun: Boolean,
    val bypassVpn: Boolean,
    val yielded: Boolean
)

/**
 * Detects RFC 2544 / Clash / Mihomo / Sing-box Fake-IP & TUN ranges (`198.18.0.0/15` and `172.19.0.0/16`)
 * via `crates/lindo-core` (`ug_is_fake_or_tun_ipv4`).
 */
fun isFakeOrTunIpv4Bytes(bytes: ByteArray?): Boolean {
    if (bytes == null || bytes.size != 4) return false
    val o0 = bytes[0].toInt() and 0xFF
    val o1 = bytes[1].toInt() and 0xFF
    return (o0 == 198 && (o1 == 18 || o1 == 19)) || (o0 == 172 && o1 == 19)
}

private fun fallbackIsFakeOrTunIpv4String(ip: String?): Boolean {
    val parts = ip?.trim()?.split('.') ?: return false
    if (parts.size != 4) return false
    val bytes = ByteArray(4)
    for (i in 0 until 4) {
        val v = parts[i].toIntOrNull() ?: return false
        if (v !in 0..255) return false
        bytes[i] = v.toByte()
    }
    return isFakeOrTunIpv4Bytes(bytes)
}

fun isFakeOrTunIpv4String(ip: String?): Boolean {
    if (!NativeLindoCoreBridge.loaded) return fallbackIsFakeOrTunIpv4String(ip)
    return runCatching {
        NativeLindoCoreBridge.callSyncBoolOrNull(
            "ug_is_fake_or_tun_ipv4",
            buildJsonObject { put("ip", ip.orEmpty()) }
        )
    }.getOrNull() ?: fallbackIsFakeOrTunIpv4String(ip)
}

private fun fallbackParseChromiumMajorVersion(versionName: String?): Int {
    val clean = versionName?.trim().orEmpty()
    if (clean.isEmpty()) return 0
    val leading = clean.substringBefore('.').takeWhile { it.isDigit() }
    return leading.toIntOrNull() ?: 0
}

fun parseChromiumMajorVersion(versionName: String?): Int {
    if (!NativeLindoCoreBridge.loaded) return fallbackParseChromiumMajorVersion(versionName)
    return runCatching {
        NativeLindoCoreBridge.callSyncIntOrNull(
            "ug_parse_chromium_major_version",
            buildJsonObject { put("versionName", versionName.orEmpty()) }
        )
    }.getOrNull() ?: fallbackParseChromiumMajorVersion(versionName)
}

private fun fallbackDecideEchGatewayRoute(
    mode: EchRoutingMode,
    vpnNow: Boolean,
    hasSysProxy: Boolean,
    upstreamFakeIpDetected: Boolean,
    hasIpv4Route: Boolean,
    canBindPhys: Boolean
): EchRouteDecision = when {
    mode == EchRoutingMode.SYSTEM_DEFAULT -> EchRouteDecision(shouldRun = false, bypassVpn = false, yielded = false)
    !hasIpv4Route -> EchRouteDecision(shouldRun = false, bypassVpn = false, yielded = false)
    mode == EchRoutingMode.SMART_AUTO -> {
        val shouldRun = !vpnNow && !hasSysProxy && !upstreamFakeIpDetected
        EchRouteDecision(shouldRun = shouldRun, bypassVpn = false, yielded = false)
    }
    vpnNow && !canBindPhys -> EchRouteDecision(shouldRun = false, bypassVpn = false, yielded = true)
    else -> EchRouteDecision(shouldRun = true, bypassVpn = vpnNow && canBindPhys, yielded = false)
}

/**
 * Pure routing decision for the native BoringSSL ECH gateway, delegated to `crates/lindo-core`
 * (`ug_decide_ech_gateway_route`):
 * - `SYSTEM_DEFAULT`: always off.
 * - `SMART_AUTO`: starts direct ECH on an unproxied IPv4 route, yielding cleanly to any proxy/VPN/Fake-IP.
 * - `FORCE_DIRECT`: forces direct ECH + DoH over IPv4 even with proxy/Fake-IP; when an active VPN is
 *   present, binds all sockets (`linux.do` + `challenges.cloudflare.com`) to the physical NIC only when
 *   `canBindPhys == true`, yielding cleanly (`yielded = true`) on system VPN lockdown instead of splitting exits.
 */
fun decideEchGatewayRoute(
    mode: EchRoutingMode,
    vpnNow: Boolean,
    hasSysProxy: Boolean,
    upstreamFakeIpDetected: Boolean = false,
    hasIpv4Route: Boolean = true,
    canBindPhys: Boolean = false
): EchRouteDecision {
    if (!NativeLindoCoreBridge.loaded) {
        return fallbackDecideEchGatewayRoute(mode, vpnNow, hasSysProxy, upstreamFakeIpDetected, hasIpv4Route, canBindPhys)
    }
    val res = runCatching {
        NativeLindoCoreBridge.callSyncObjectOrNull(
            "ug_decide_ech_gateway_route",
            buildJsonObject {
                put("mode", mode.prefValue)
                put("vpnNow", vpnNow)
                put("hasSysProxy", hasSysProxy)
                put("upstreamFakeIpDetected", upstreamFakeIpDetected)
                put("hasIpv4Route", hasIpv4Route)
                put("canBindPhys", canBindPhys)
            }
        )
    }.getOrNull()
    val shouldRun = res?.get("shouldRun")?.jsonPrimitive?.booleanOrNull
        ?: return fallbackDecideEchGatewayRoute(mode, vpnNow, hasSysProxy, upstreamFakeIpDetected, hasIpv4Route, canBindPhys)
    return EchRouteDecision(
        shouldRun = shouldRun,
        bypassVpn = res["bypassVpn"]?.jsonPrimitive?.booleanOrNull ?: false,
        yielded = res["yielded"]?.jsonPrimitive?.booleanOrNull ?: false
    )
}

object EchRoutingPolicy {
    var mode by mutableStateOf(EchRoutingMode.FORCE_DIRECT)
        private set

    var snapshot by mutableStateOf(EchRuntimeSnapshot())
        private set

    @Volatile
    var onSelectMode: ((EchRoutingMode) -> Unit)? = null

    @Volatile
    var onRotateStickyIpForChallenge: (() -> Unit)? = null

    @Volatile var clearNetworkMemory: (() -> Boolean)? = null

    @Volatile
    var leafVerifier: ((derBytes: ByteArray, expectedHost: String) -> Boolean)? = null

    fun selectMode(next: EchRoutingMode) {
        runUiSafeStateWrite {
            mode = next
        }
        onSelectMode?.invoke(next)
    }

    fun publishSnapshot(next: EchRuntimeSnapshot) {
        runUiSafeStateWrite {
            mode = next.mode
            snapshot = next
        }
    }

    fun resetForTest() {
        onSelectMode = null
        onRotateStickyIpForChallenge = null
        clearNetworkMemory = null
        leafVerifier = null
        runUiSafeStateWrite {
            mode = EchRoutingMode.FORCE_DIRECT
            snapshot = EchRuntimeSnapshot()
        }
    }

    /**
     * Matches exact hosts routed through the local BoringSSL ECH terminator.
     * `challenges.cloudflare.com` and third-party domains intentionally return `false`
     * so Turnstile always runs end-to-end without TLS termination.
     */
    fun shouldMitmHost(host: String?): Boolean {
        val clean = host?.trim()?.trimEnd('.')?.lowercase().orEmpty()
        if (clean.isEmpty()) return false
        return clean == "linux.do" ||
            clean.endsWith(".linux.do") ||
            clean == "ldstatic.com" ||
            clean.endsWith(".ldstatic.com") ||
            clean == "idcflare.com" ||
            clean.endsWith(".idcflare.com")
    }

    /**
     * Returns the local BoringSSL gateway port to use for OkHttp requests to `shouldMitmHost` targets:
     * - Full ECH direct mode (`active == true`, `listenPort > 0`), or
     * - OkHttp-only `SystemTlsBridge` mode (`tlsBridgeOnly == true`, `okhttpBridgePort > 0`) when VPN /
     *   soft-router Fake-IP / system HTTP proxy is active, keeping WebView `ProxyController` untouched while
     *   eliminating raw Java Conscrypt TLS traffic to Cloudflare (`*.ldstatic.com` & `linux.do`).
     */
    fun activeOkHttpGatewayPort(snap: EchRuntimeSnapshot = snapshot): Int = when {
        snap.active && snap.listenPort > 0 -> snap.listenPort
        snap.tlsBridgeOnly && snap.okhttpBridgePort > 0 -> snap.okhttpBridgePort
        else -> 0
    }

    fun verifyGatewayLeaf(derBytes: ByteArray, expectedHost: String?): Boolean {
        val clean = expectedHost?.trim()?.trimEnd('.')?.lowercase().orEmpty()
        val gatewayAcceptsMitm = snapshot.active || (snapshot.tlsBridgeOnly && snapshot.okhttpBridgePort > 0)
        if (!gatewayAcceptsMitm || !shouldMitmHost(clean) || derBytes.isEmpty()) {
            return false
        }
        return leafVerifier?.invoke(derBytes, clean) == true
    }

    fun statusSubtitle(): String {
        val snap = snapshot
        if (!snap.supported) return "当前平台不适用"
        if (snap.lastError.isNotBlank() && !snap.active) {
            return "网关异常：${snap.lastError.take(48)}"
        }
        if (snap.mode == EchRoutingMode.SYSTEM_DEFAULT) {
            return "已关闭 · 使用系统默认网络"
        }
        if (snap.mode == EchRoutingMode.FORCE_DIRECT && snap.vpnLockdownYielded && !snap.active) {
            return "当前 VPN 禁止绕过 · 已回退代理通道（可将代理切为全局模式或对 Lindo 分应用放行）"
        }
        if (snap.mode == EchRoutingMode.SMART_AUTO &&
            (snap.vpnActive || snap.upstreamFakeIpDetected || snap.vpnLockdownYielded) &&
            !snap.active
        ) {
            return "检测到代理/VPN · 已自动使用代理通道（关闭代理后自动启用直连）"
        }
        if ((snap.mode == EchRoutingMode.SMART_AUTO || snap.mode == EchRoutingMode.FORCE_DIRECT) &&
            !snap.hasIpv4Route && !snap.active
        ) {
            return "当前没有 IPv4 出站路由 · 跟随系统网络"
        }
        if (!snap.active) {
            return "正在初始化 ECH 通道…"
        }
        val netPart = when {
            snap.bypassVpnRequested && snap.vpnActive && snap.physicalIface.isNotBlank() ->
                "穿透 ${snap.physicalIface}"
            snap.physicalIface.isNotBlank() -> snap.physicalIface
            else -> "直连"
        }
        val ipPart = if (snap.stickyIp.isNotBlank()) " · 固定边缘 ${snap.stickyIp}" else ""
        return "已开启直连 ($netPart$ipPart)"
    }

    fun toDiagnosticLine(): String {
        val s = snapshot
        if (!s.supported) return "unsupported"
        return "mode=${s.mode.prefValue} active=${s.active} port=${s.listenPort} " +
            "stickyIp=${s.stickyIp.ifBlank { "pending" }} vpn=${s.vpnActive} " +
            "bypassReq=${s.bypassVpnRequested} bypassBound=${s.bypassVpnBound} " +
            "vpnYield=${s.vpnLockdownYielded} bindErrno=${s.lastBindErrno} " +
            "iface=${s.physicalIface.ifBlank { "none" }} echCount=${s.echHandshakeCount} " +
            "lastEch=${s.lastEchAccepted}" +
            (if (s.upstreamFakeIpDetected) " fakeIp=true" else "") +
            (if (!s.hasIpv4Route) " ipv4=false" else "") +
            (if (s.privateDnsActive) " privateDns=true" else "") +
            (if (s.tlsBridgeOnly && s.okhttpBridgePort > 0) " tlsBridge=true bridgePort=${s.okhttpBridgePort}" else "") +
            if (s.lastError.isNotBlank()) " err=${s.lastError}" else ""
    }
}
