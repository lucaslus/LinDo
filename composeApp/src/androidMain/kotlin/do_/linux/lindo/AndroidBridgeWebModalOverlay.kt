package do_.linux.lindo

import android.widget.FrameLayout
import androidx.activity.compose.BackHandler
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView

/**
 * Full-screen overlay that hosts `MainActivity`'s single persistent `apiWebView` whenever Rust
 * `BridgeEngine` sends `"show"` (for interactive Cloudflare Turnstile verification or login).
 *
 * Uses strict single-WebView reparenting: the live `apiWebView` is moved directly from the 1x1
 * hidden parking host into this modal's `FrameLayout`, and unconditionally returned to the tiny
 * host inside `DisposableEffect.onDispose` when closed. Kept compact as a dedicated composable to
 * remain far below the 60 KB Android D8 bytecode threshold.
 */
@Composable
internal fun AndroidBridgeWebModalOverlay(
    host: AndroidLindoWebViewHost,
    isDarkTheme: Boolean,
    onAttachWebView: (FrameLayout) -> Unit,
    onParkWebView: () -> Unit,
    onReloadWebView: () -> Unit
) {
    if (!host.bridgeModalVisible) return

    val bgColor = if (isDarkTheme) Color(0xFF141518) else Color(0xFFFAFAFB)
    val barColor = if (isDarkTheme) Color(0xFF1C1E23) else Color(0xFFFFFFFF)
    val inkPrimary = if (isDarkTheme) Color(0xFFF3F4F6) else Color(0xFF18181B)
    val inkSecondary = if (isDarkTheme) Color(0xFF9CA3AF) else Color(0xFF6B7280)
    val dividerColor = if (isDarkTheme) Color(0xFF2B2E36) else Color(0xFFE5E7EB)
    val accentBg = Color(0xFFE89B2D)

    BackHandler(enabled = true) {
        host.noteModalDismissedByUser()
    }

    DisposableEffect(Unit) {
        onDispose {
            onParkWebView()
        }
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(bgColor)
            .statusBarsPadding()
            .navigationBarsPadding()
            .imePadding()
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .height(52.dp)
                .background(barColor)
                .padding(horizontal = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Box(
                modifier = Modifier
                    .heightIn(min = 44.dp)
                    .clip(RoundedCornerShape(8.dp))
                    .semantics {
                        role = Role.Button
                        contentDescription = "关闭验证窗口"
                    }
                    .clickable { host.noteModalDismissedByUser() }
                    .padding(horizontal = 10.dp, vertical = 6.dp),
                contentAlignment = Alignment.Center
            ) {
                Text(
                    text = "关闭",
                    color = inkSecondary,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Medium
                )
            }
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = if (host.bridgeModalLoginMode) "登录 LINUX DO" else "站点安全验证",
                    color = inkPrimary,
                    fontSize = 15.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                val subtitle = host.bridgeCurrentUrl.removePrefix("https://").ifBlank { "linux.do" }
                Text(
                    text = subtitle,
                    color = inkSecondary,
                    fontSize = 11.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
            if (host.bridgeRescueVisible) {
                val switching = host.bridgeSwitchingDirect
                val rescueLabel = host.bridgeRescueLabel.ifBlank { "切换内置直连" }
                Box(
                    modifier = Modifier
                        .heightIn(min = 44.dp)
                        .clip(RoundedCornerShape(999.dp))
                        .background(if (switching) accentBg.copy(alpha = 0.6f) else accentBg)
                        .semantics {
                            role = Role.Button
                            contentDescription = if (switching) "正在切换网络模式" else rescueLabel
                        }
                        .clickable(enabled = !switching) {
                            host.switchNetworkMode(host.bridgeRescueTargetMode, onReloadWebView)
                        }
                        .padding(horizontal = 12.dp, vertical = 6.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = if (switching) "切换中…" else rescueLabel,
                        color = Color.White,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                }
            }
            Box(
                modifier = Modifier
                    .heightIn(min = 44.dp)
                    .clip(RoundedCornerShape(8.dp))
                    .semantics {
                        role = Role.Button
                        contentDescription = "刷新验证页面"
                    }
                    .clickable { onReloadWebView() }
                    .padding(horizontal = 10.dp, vertical = 6.dp),
                contentAlignment = Alignment.Center
            ) {
                Text(
                    text = "刷新",
                    color = inkPrimary,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Medium
                )
            }
        }
        HorizontalDivider(thickness = 0.5.dp, color = dividerColor)
        if (host.bridgeLoading) {
            LinearProgressIndicator(
                modifier = Modifier.fillMaxWidth().height(2.dp),
                color = accentBg,
                trackColor = dividerColor
            )
        }
        val attachEpoch = host.webViewAttachEpoch
        var lastAttachedEpoch by remember { mutableIntStateOf(-1) }
        Box(modifier = Modifier.weight(1f).fillMaxWidth()) {
            AndroidView(
                modifier = Modifier.fillMaxSize(),
                factory = { ctx ->
                    FrameLayout(ctx).also { container ->
                        // Prevent Android 15–17 edge-to-edge double-inset squashing inside WebView
                        ViewCompat.setOnApplyWindowInsetsListener(container) { _, _ ->
                            WindowInsetsCompat.CONSUMED
                        }
                        lastAttachedEpoch = attachEpoch
                        onAttachWebView(container)
                    }
                },
                update = { container ->
                    if (lastAttachedEpoch != attachEpoch) {
                        lastAttachedEpoch = attachEpoch
                        onAttachWebView(container)
                    }
                }
            )
            if (host.bridgeMaskVisible) {
                val maskBg = if (host.bridgeMaskDark) Color(0xFF141518) else Color(0xFFFAFAFB)
                val maskInk = if (host.bridgeMaskDark) Color(0xFFF3F4F6) else Color(0xFF18181B)
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .background(maskBg)
                        .clickable(
                            interactionSource = remember { MutableInteractionSource() },
                            indication = null,
                            onClick = {}
                        ),
                    contentAlignment = Alignment.Center
                ) {
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                        modifier = Modifier.padding(horizontal = 28.dp)
                    ) {
                        CircularProgressIndicator(
                            modifier = Modifier.size(32.dp),
                            color = accentBg,
                            strokeWidth = 3.dp
                        )
                        Spacer(Modifier.height(2.dp))
                        Text(
                            text = host.bridgeMaskMessage.ifBlank { "验证已通过，正在返回…" },
                            color = maskInk,
                            fontSize = 14.sp,
                            fontWeight = FontWeight.Medium
                        )
                    }
                }
            }
        }
    }
}
