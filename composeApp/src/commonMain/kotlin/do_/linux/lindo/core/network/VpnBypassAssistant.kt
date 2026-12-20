package do_.linux.lindo.core.network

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

internal object VpnBypassAssistantBridge {
    @Volatile
    var scanProvider: (() -> MobileVpnBypassSnapshot)? = null

    @Volatile
    var openAppHandler: ((String) -> Boolean)? = null

    fun resetForTest() {
        scanProvider = null
        openAppHandler = null
    }
}
