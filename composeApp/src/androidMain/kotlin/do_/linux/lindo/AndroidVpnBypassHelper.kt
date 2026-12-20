package do_.linux.lindo

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import do_.linux.lindo.core.network.DetectedMobileVpnApp
import do_.linux.lindo.core.network.MobileVpnBypassSnapshot
import do_.linux.lindo.core.network.VpnBypassAssistantBridge

internal object AndroidVpnBypassHelper {
    private data class KnownVpnApp(
        val id: String,
        val name: String,
        val packageName: String,
        val guideBuilder: (String) -> String,
        val snippetBuilder: (String) -> String
    )

    private val KNOWN_VPN_APPS: List<KnownVpnApp> = listOf(
        KnownVpnApp(
            id = "cmfa",
            name = "Clash Meta for Android",
            packageName = "com.github.metacubex.clash.meta",
            guideBuilder = { "设置 → 网络 → 访问控制 → 黑名单模式（绕过选中应用） → 勾选 Lindo（$it）后重连 VPN" },
            snippetBuilder = { "rules:\n  - PROCESS-NAME,$it,DIRECT" }
        ),
        KnownVpnApp(
            id = "cfa",
            name = "Clash for Android",
            packageName = "com.github.kr328.clash",
            guideBuilder = { "设置 → 网络 → 访问控制 → 黑名单模式 → 勾选 Lindo（$it）后重连 VPN" },
            snippetBuilder = { "rules:\n  - PROCESS-NAME,$it,DIRECT" }
        ),
        KnownVpnApp(
            id = "flclash",
            name = "FlClash",
            packageName = "com.follow.clash",
            guideBuilder = { "工具 → 访问控制 → 开启并选黑名单（排除） → 勾选 Lindo（$it）后重连 VPN" },
            snippetBuilder = { "rules:\n  - PROCESS-NAME,$it,DIRECT" }
        ),
        KnownVpnApp(
            id = "clash_mi",
            name = "Clash Mi",
            packageName = "com.nebula.clashmi",
            guideBuilder = { "设置 → 分应用代理 → 黑名单排除 Lindo（$it）后重连 VPN" },
            snippetBuilder = { "rules:\n  - PROCESS-NAME,$it,DIRECT" }
        ),
        KnownVpnApp(
            id = "v2rayng",
            name = "v2rayNG",
            packageName = "com.v2ray.ang",
            guideBuilder = { "设置 → 分应用代理 → 开启并勾选绕过模式 → 勾选 Lindo（$it）后重连 VPN" },
            snippetBuilder = { it }
        ),
        KnownVpnApp(
            id = "sfa",
            name = "sing-box",
            packageName = "io.nekohasekai.sfa",
            guideBuilder = { "分应用代理选择 Exclude 勾选 Lindo；若使用配置请将 $it 加入 tun.exclude_package" },
            snippetBuilder = { "\"exclude_package\": [\"$it\"]" }
        ),
        KnownVpnApp(
            id = "nekobox",
            name = "NekoBox",
            packageName = "moe.nb4a",
            guideBuilder = { "设置 → 分应用代理 → 开启绕过模式 → 勾选 Lindo（$it）后重连 VPN" },
            snippetBuilder = { "\"package_name\": [\"$it\"], \"outbound\": \"direct\"" }
        ),
        KnownVpnApp(
            id = "surfboard",
            name = "Surfboard",
            packageName = "com.getsurfboard",
            guideBuilder = { "设置 → VPN 设置 → 绕过列表 → 勾选 Lindo（$it）后重连 VPN" },
            snippetBuilder = { it }
        ),
        KnownVpnApp(
            id = "wireguard",
            name = "WireGuard",
            packageName = "com.wireguard.android",
            guideBuilder = { "编辑隧道 → 所有应用 → 排除 Lindo（$it）后保存重连" },
            snippetBuilder = { it }
        ),
        KnownVpnApp(
            id = "mullvad",
            name = "Mullvad VPN",
            packageName = "com.mullvad.mullvadvpn",
            guideBuilder = { "设置 → Split tunneling → 排除 Lindo（$it）后自动生效" },
            snippetBuilder = { it }
        )
    )

    fun register(context: Context) {
        val appContext = context.applicationContext
        VpnBypassAssistantBridge.scanProvider = { scan(appContext) }
        VpnBypassAssistantBridge.openAppHandler = { pkg -> openPackage(appContext, pkg) }
    }

    private fun scan(context: Context): MobileVpnBypassSnapshot {
        val selfPackage = context.packageName.ifBlank { "do_.linux.lindo" }
        val vpnActive = runCatching {
            val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            val active = cm?.activeNetwork
            val caps = active?.let { cm.getNetworkCapabilities(it) }
            caps?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true
        }.getOrDefault(false)
        val pm = context.packageManager
        val installed = KNOWN_VPN_APPS.mapNotNull { candidate ->
            val exists = runCatching {
                @Suppress("DEPRECATION")
                pm.getPackageInfo(candidate.packageName, 0)
                true
            }.getOrDefault(false)
            if (!exists) null else DetectedMobileVpnApp(
                id = candidate.id,
                name = candidate.name,
                packageName = candidate.packageName,
                guideZh = candidate.guideBuilder(selfPackage),
                ruleSnippet = candidate.snippetBuilder(selfPackage)
            )
        }
        return MobileVpnBypassSnapshot(
            appPackageName = selfPackage,
            vpnTransportActive = vpnActive,
            installedApps = installed
        )
    }

    private fun openPackage(context: Context, packageName: String): Boolean {
        return runCatching {
            val intent = context.packageManager.getLaunchIntentForPackage(packageName) ?: return false
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            context.startActivity(intent)
            true
        }.getOrDefault(false)
    }
}
