package do_.linux.lindo.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import do_.linux.lindo.core.network.EchRoutingMode
import do_.linux.lindo.core.network.EchRoutingPolicy
import do_.linux.lindo.ui.components.LinDoIcons

/**
 * Extracted composable for Android/Compose network routing mode & custom DoH settings.
 * Lives in its own file to keep `CommunityProfileScreen` / `LinDoApp` well below the D8 register cap.
 */
@Composable
internal fun NetworkRoutingSettingsSection() {
    val palette = LocalPalette.current
    val snap = EchRoutingPolicy.snapshot
    if (!snap.supported) return

    val activeMode = EchRoutingPolicy.mode
    val savedDoh = EchRoutingPolicy.customDohUrl
    var dohDraft by remember(savedDoh) { mutableStateOf(savedDoh) }
    var dohFeedback by remember { mutableStateOf<Pair<Boolean, String>?>(null) }

    LaunchedEffect(dohFeedback) {
        if (dohFeedback != null) {
            kotlinx.coroutines.delay(3_200L)
            dohFeedback = null
        }
    }

    ExpandableSetting(
        icon = LinDoIcons.Globe,
        title = "网络模式与 DoH",
        value = activeMode.labelZh
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .testTag("settings_network_routing_panel"),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            SettingsChoices(
                options = EchRoutingMode.entries,
                selected = activeMode,
                label = { it.labelZh },
                onSelect = { next ->
                    if (next != activeMode) {
                        EchRoutingPolicy.selectMode(next)
                    }
                }
            )

            Text(
                text = EchRoutingPolicy.statusSubtitle(),
                fontSize = 12.5.sp,
                fontWeight = FontWeight.Medium,
                color = palette.activeChipText
            )
            Text(
                text = activeMode.descZh,
                fontSize = 12.sp,
                lineHeight = 17.sp,
                color = palette.inkSecondary
            )

            if (activeMode != EchRoutingMode.SYSTEM_DEFAULT) {
                Text(
                    text = "若处于旁路由/透明代理环境且频繁弹盾或 429，建议切换为「系统默认」模式。",
                    fontSize = 11.5.sp,
                    lineHeight = 16.sp,
                    color = palette.inkTertiary
                )
            }

            Spacer(Modifier.height(2.dp))
            Text(
                text = "自定义 DoH 地址（可选，留空使用内置国内 DoH）",
                fontSize = 12.sp,
                fontWeight = FontWeight.Medium,
                color = palette.inkSecondary
            )
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(10.dp))
                    .background(palette.subtleSurface)
                    .border(0.75.dp, palette.hairline, RoundedCornerShape(10.dp))
                    .padding(horizontal = 12.dp, vertical = 10.dp)
            ) {
                if (dohDraft.isEmpty()) {
                    Text(
                        text = "https://dns.alidns.com/dns-query",
                        fontSize = 13.sp,
                        color = palette.inkTertiary
                    )
                }
                BasicTextField(
                    value = dohDraft,
                    onValueChange = { dohDraft = it },
                    singleLine = true,
                    textStyle = TextStyle(
                        fontSize = 13.sp,
                        color = palette.inkPrimary
                    ),
                    cursorBrush = SolidColor(palette.activeChipText),
                    modifier = Modifier
                        .fillMaxWidth()
                        .testTag("settings_custom_doh_input")
                )
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(8.dp))
                        .background(palette.activeChipBg)
                        .clickable {
                            EchRoutingPolicy.updateCustomDohUrl(dohDraft)
                                .onSuccess { normalized ->
                                    dohDraft = normalized
                                    dohFeedback = true to if (normalized.isBlank()) {
                                        "已恢复内置 DoH"
                                    } else {
                                        "已保存自定义 DoH"
                                    }
                                }
                                .onFailure { err ->
                                    dohFeedback = false to (err.message ?: "DoH 地址无效")
                                }
                        }
                        .padding(horizontal = 12.dp, vertical = 7.dp)
                        .testTag("settings_custom_doh_save")
                ) {
                    Text(
                        text = "应用 DoH",
                        fontSize = 12.5.sp,
                        fontWeight = FontWeight.Medium,
                        color = palette.activeChipText
                    )
                }
                if (savedDoh.isNotBlank() || dohDraft.isNotBlank()) {
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(8.dp))
                            .background(palette.subtleSurface)
                            .border(0.75.dp, palette.hairline, RoundedCornerShape(8.dp))
                            .clickable {
                                dohDraft = ""
                                EchRoutingPolicy.updateCustomDohUrl("")
                                    .onSuccess {
                                        dohFeedback = true to "已恢复内置 DoH"
                                    }
                            }
                            .padding(horizontal = 12.dp, vertical = 7.dp)
                            .testTag("settings_custom_doh_reset")
                    ) {
                        Text(
                            text = "恢复默认",
                            fontSize = 12.5.sp,
                            color = palette.inkSecondary
                        )
                    }
                }
            }

            dohFeedback?.let { (ok, msg) ->
                Text(
                    text = msg,
                    fontSize = 12.sp,
                    color = if (ok) palette.activeChipText else MaterialTheme.colorScheme.error
                )
            }
        }
    }
}
