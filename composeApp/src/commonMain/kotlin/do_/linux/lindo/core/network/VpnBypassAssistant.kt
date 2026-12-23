package do_.linux.lindo.core.network

import do_.linux.lindo.core.NativeLindoCoreBridge
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

internal data class DetectedMobileVpnApp(
    val id: String,
    val name: String,
    val packageName: String,
    val guideZh: String,
    val ruleSnippet: String
)

internal data class MobileVpnBypassSnapshot(
    val appPackageName: String,
    val vpnTransportActive: Boolean,
    val installedApps: List<DetectedMobileVpnApp>
)

internal enum class VpnBypassRouteState {
    BYPASSED,
    BLOCKED,
    PROXY_MODE,
    NO_VPN
}

private fun fallbackResolveVpnBypassRouteState(
    vpnActive: Boolean,
    echSnapshot: EchRuntimeSnapshot
): VpnBypassRouteState {
    val modeIsForceDirect = echSnapshot.mode == EchRoutingMode.FORCE_DIRECT
    return when {
        echSnapshot.vpnLockdownYielded ||
            (vpnActive && modeIsForceDirect && !echSnapshot.active && echSnapshot.supported) ->
            VpnBypassRouteState.BLOCKED
        vpnActive && modeIsForceDirect && echSnapshot.active ->
            VpnBypassRouteState.BYPASSED
        vpnActive && !modeIsForceDirect ->
            VpnBypassRouteState.PROXY_MODE
        else ->
            VpnBypassRouteState.NO_VPN
    }
}

internal fun resolveVpnBypassRouteState(
    echSnapshot: EchRuntimeSnapshot,
    mobileSnapshot: MobileVpnBypassSnapshot?
): VpnBypassRouteState {
    val vpnActive = echSnapshot.vpnActive || mobileSnapshot?.vpnTransportActive == true
    if (!NativeLindoCoreBridge.loaded) {
        return fallbackResolveVpnBypassRouteState(vpnActive, echSnapshot)
    }
    val raw = runCatching {
        NativeLindoCoreBridge.callSyncNullableString(
            "ug_vpn_bypass_resolve_route_state",
            buildJsonObject {
                put("vpnActive", vpnActive)
                put("vpnLockdownYielded", echSnapshot.vpnLockdownYielded)
                put("modeIsForceDirect", echSnapshot.mode == EchRoutingMode.FORCE_DIRECT)
                put("echActive", echSnapshot.active)
                put("echSupported", echSnapshot.supported)
            }
        )
    }.getOrNull() ?: return fallbackResolveVpnBypassRouteState(vpnActive, echSnapshot)
    return runCatching { VpnBypassRouteState.valueOf(raw) }
        .getOrElse { fallbackResolveVpnBypassRouteState(vpnActive, echSnapshot) }
}

internal object VpnBypassAssistantBridge {
    @Volatile
    var scanProvider: (() -> MobileVpnBypassSnapshot)? = null

    @Volatile
    var openAppHandler: ((String) -> Boolean)? = null

    @Volatile
    var recheckHandler: (suspend () -> MobileVpnBypassSnapshot?)? = null

    fun resetForTest() {
        scanProvider = null
        openAppHandler = null
        recheckHandler = null
    }
}
