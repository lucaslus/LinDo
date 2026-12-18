package do_.linux.lindo.core.network

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import do_.linux.lindo.core.NativeLindoCoreBridge
import do_.linux.lindo.core.runUiSafeStateWrite
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import java.net.InetAddress

enum class EchRoutingMode(
    val prefValue: String,
    val labelZh: String,
    val descZh: String
) {
    SMART_AUTO(
        prefValue = "smart_auto",
        labelZh = "智能推荐",
        descZh = "无代理时自动启用 ECH 免代理直连，开启代理或 VPN 时自动让行；切换实时生效，无需重启"
    ),
    SYSTEM_DEFAULT(
        prefValue = "system_default",
        labelZh = "跟随系统网络",
        descZh = "关闭内置 ECH 直连，完全沿用系统默认 DNS 与网络栈；切换实时生效，无需重启"
    );

    companion object {
        // Old direct-only preferences inherit the same proxy/VPN safeguards as smart mode.
        fun fromPref(raw: String?): EchRoutingMode = when (raw?.trim()?.lowercase()) {
            "system_default" -> SYSTEM_DEFAULT
            "ech_priority", "direct_only", "smart_bypass", "smart_auto" -> SMART_AUTO
            else -> SMART_AUTO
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
    private val handleId: Long = NativeLindoCoreBridge.callSyncLong(
        "ug_fakeip_create",
        buildJsonObject { put("provisional", provisional) }
    )

    private fun snap() = NativeLindoCoreBridge.callSyncObject(
        "ug_fakeip_snapshot",
        buildJsonObject { put("handle", handleId) }
    )

    val detected: Boolean get() = snap()["detected"]?.jsonPrimitive?.booleanOrNull ?: false
    val confirmed: Boolean get() = snap()["confirmed"]?.jsonPrimitive?.booleanOrNull ?: true
    val awaitingSecondPublic: Boolean get() = snap()["awaitingSecondPublic"]?.jsonPrimitive?.booleanOrNull ?: false

    fun discardHint() {
        NativeLindoCoreBridge.requireCallSync(
            "ug_fakeip_discard",
            buildJsonObject { put("handle", handleId) }
        )
    }

    fun observe(result: SystemDnsClassification) {
        NativeLindoCoreBridge.requireCallSync(
            "ug_fakeip_observe",
            buildJsonObject {
                put("handle", handleId)
                put("result", result.name)
            }
        )
    }
}

data class EchRuntimeSnapshot(
    val supported: Boolean = false,
    val active: Boolean = false,
    val mode: EchRoutingMode = EchRoutingMode.SMART_AUTO,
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
 * returned by OS DNS when the device sits behind an upstream transparent Fake-IP TUN/router
 * (e.g., macOS/Windows Clash TUN hosting an Android emulator, or an OpenWrt/Mihomo bypass gateway).
 * Mirrors Desktop's `is_fake_or_tun_ip` in `desktop-tauri/src-tauri/src/ech_desktop.rs`.
 */
fun isFakeOrTunIpv4Bytes(bytes: ByteArray?): Boolean {
    if (bytes == null || bytes.size != 4) return false
    val ip = "${bytes[0].toInt() and 0xFF}.${bytes[1].toInt() and 0xFF}.${bytes[2].toInt() and 0xFF}.${bytes[3].toInt() and 0xFF}"
    return isFakeOrTunIpv4String(ip)
}

fun isFakeOrTunIpv4String(ip: String?): Boolean = NativeLindoCoreBridge.callSyncBool(
    "ug_is_fake_or_tun_ipv4",
    buildJsonObject { put("ip", ip.orEmpty()) }
)

/** Only smart mode on an unproxied IPv4 route may start the direct ECH gateway. */
fun decideEchGatewayRoute(
    mode: EchRoutingMode,
    vpnNow: Boolean,
    hasSysProxy: Boolean,
    upstreamFakeIpDetected: Boolean = false,
    hasIpv4Route: Boolean = true
): EchRouteDecision {
    val obj = NativeLindoCoreBridge.callSyncObject(
        "ug_decide_ech_gateway_route",
        buildJsonObject {
            put("mode", mode.prefValue)
            put("vpnNow", vpnNow)
            put("hasSysProxy", hasSysProxy)
            put("upstreamFakeIpDetected", upstreamFakeIpDetected)
            put("hasIpv4Route", hasIpv4Route)
        }
    )
    return EchRouteDecision(
        shouldRun = obj["shouldRun"]?.jsonPrimitive?.booleanOrNull ?: false,
        bypassVpn = obj["bypassVpn"]?.jsonPrimitive?.booleanOrNull ?: false,
        yielded = obj["yielded"]?.jsonPrimitive?.booleanOrNull ?: false
    )
}

object EchRoutingPolicy {
    var mode by mutableStateOf(EchRoutingMode.SMART_AUTO)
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
            mode = EchRoutingMode.SMART_AUTO
            snapshot = EchRuntimeSnapshot()
        }
    }

    /**
     * Matches exact hosts routed through the local BoringSSL ECH terminator.
     * `challenges.cloudflare.com` and third-party domains intentionally return `false`
     * so Turnstile always runs end-to-end without TLS termination.
     */
    fun shouldMitmHost(host: String?): Boolean = NativeLindoCoreBridge.callSyncBool(
        "ug_should_mitm_host",
        buildJsonObject { put("host", host.orEmpty()) }
    )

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
        if (snap.mode == EchRoutingMode.SMART_AUTO &&
            (snap.vpnActive || snap.upstreamFakeIpDetected || snap.vpnLockdownYielded) &&
            !snap.active
        ) {
            return "检测到代理/VPN · 已自动使用代理通道（关闭代理后自动启用直连）"
        }
        if (snap.mode == EchRoutingMode.SMART_AUTO && !snap.hasIpv4Route && !snap.active) {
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
