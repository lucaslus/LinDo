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

fun resolveOrMigrateAndroidRoutingMode(
    storedV3Pref: String?,
    persistV3Pref: (String) -> Unit
): EchRoutingMode {
    val res = NativeLindoCoreBridge.callSyncObject(
        "ug_ech_migrate_v71",
        buildJsonObject { put("storedV3Pref", storedV3Pref?.let(::JsonPrimitive) ?: JsonNull) }
    )
    val prefValue = res["prefValue"]?.jsonPrimitive?.contentOrNull
        ?: res["mode"]?.jsonPrimitive?.contentOrNull
        ?: EchRoutingMode.FORCE_DIRECT.prefValue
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
            val parsed = NativeLindoCoreBridge.callSyncString(
                "ug_ech_parse_mode",
                buildJsonObject { put("rawMode", raw.orEmpty()) }
            )
            return when (parsed) {
                "system_default" -> SYSTEM_DEFAULT
                "smart_auto" -> SMART_AUTO
                else -> FORCE_DIRECT
            }
        }
    }
}

internal enum class SystemDnsClassification {
    FAKE_IP, PUBLIC, UNKNOWN;

    companion object {
        fun classify(addresses: List<InetAddress>): SystemDnsClassification {
            val res = NativeLindoCoreBridge.callSyncString(
                "ug_classify_system_dns",
                buildJsonObject {
                    put("addresses", buildJsonArray {
                        addresses.forEach { add(JsonPrimitive(it.hostAddress.orEmpty())) }
                    })
                }
            )
            return when (res) {
                "FAKE_IP" -> FAKE_IP
                "PUBLIC" -> PUBLIC
                else -> UNKNOWN
            }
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
        // Handle was evicted by the bounded 256-entry LRU pool: rehydrate cleanly and retry once.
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

fun isFakeOrTunIpv4String(ip: String?): Boolean =
    NativeLindoCoreBridge.callSyncBool(
        "ug_is_fake_or_tun_ipv4",
        buildJsonObject { put("ip", ip.orEmpty()) }
    )

fun parseChromiumMajorVersion(versionName: String?): Int =
    NativeLindoCoreBridge.callSyncInt(
        "ug_parse_chromium_major_version",
        buildJsonObject { put("versionName", versionName.orEmpty()) }
    )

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
    val res = NativeLindoCoreBridge.callSyncObject(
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
    return EchRouteDecision(
        shouldRun = res["shouldRun"]?.jsonPrimitive?.booleanOrNull ?: false,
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
