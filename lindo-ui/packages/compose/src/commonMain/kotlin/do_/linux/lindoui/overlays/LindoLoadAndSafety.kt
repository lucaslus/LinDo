package do_.linux.lindoui.overlays

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.forms.LindoCheckbox
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoButton
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoButtonVariant
import do_.linux.lindoui.primitives.LindoCopyAction
import do_.linux.lindoui.primitives.LindoSpinner
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

enum class LindoLoadFooterState { IDLE, LOADING, END, ERROR }

/** Calm linear pagination footer (`LD-LOAD-FOOTER`, 13x in production `LinearPulseLoadingFooter`). */
@Composable
fun LindoLoadStateFooter(
    state: LindoLoadFooterState,
    modifier: Modifier = Modifier,
    loadingLabel: String = "正在加载更多…",
    endLabel: String = "已展示全部内容",
    errorLabel: String = "加载失败",
    retryLabel: String = "重试",
    onRetry: (() -> Unit)? = null,
) {
    if (state == LindoLoadFooterState.IDLE) return
    val palette = LindoTheme.palette
    Row(
        modifier = modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 16.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        when (state) {
            LindoLoadFooterState.LOADING -> {
                LindoSpinner(size = 14.dp, color = palette.surface.inkTertiary)
                Text(text = loadingLabel, color = palette.surface.inkTertiary, fontSize = lindoMetaSp(12f))
            }
            LindoLoadFooterState.END -> {
                Text(text = "— $endLabel —", color = palette.surface.inkTertiary, fontSize = lindoMetaSp(12f))
            }
            LindoLoadFooterState.ERROR -> {
                Text(text = errorLabel, color = palette.semantic.danger, fontSize = lindoMetaSp(12f))
                if (onRetry != null) {
                    LindoButton(text = retryLabel, onClick = onRetry, size = LindoButtonSize.SM, variant = LindoButtonVariant.TONAL)
                }
            }
            LindoLoadFooterState.IDLE -> Unit
        }
    }
}

/** Unified load failure panel (`LD-LOAD-FAILURE`, 21x in production `LinDoLoadFailure`). */
@Composable
fun LindoLoadFailure(
    modifier: Modifier = Modifier,
    title: String = "暂时无法加载内容",
    description: String? = null,
    retryLabel: String = "重新加载",
    onRetry: (() -> Unit)? = null,
    secondaryAction: (@Composable () -> Unit)? = null,
    compact: Boolean = false,
) {
    val palette = LindoTheme.palette
    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 24.dp, vertical = if (compact) 24.dp else 44.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        LindoIcon(
            imageVector = LindoIcons.AlertTriangle,
            size = if (compact) 20.dp else 24.dp,
            tint = palette.surface.inkTertiary,
        )
        Text(
            text = title,
            color = palette.surface.inkPrimary,
            fontSize = lindoReadingSp(14f),
            fontWeight = FontWeight.Medium,
            textAlign = TextAlign.Center,
        )
        if (!description.isNullOrEmpty()) {
            Text(
                text = description,
                color = palette.surface.inkTertiary,
                fontSize = lindoMetaSp(12f),
                textAlign = TextAlign.Center,
                modifier = Modifier.widthIn(max = 340.dp),
            )
        }
        if (onRetry != null || secondaryAction != null) {
            Row(
                modifier = Modifier.padding(top = 6.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                if (onRetry != null) {
                    LindoButton(
                        text = retryLabel,
                        onClick = onRetry,
                        size = LindoButtonSize.SM,
                        variant = LindoButtonVariant.PRIMARY,
                        leadingIcon = LindoIcons.Refresh,
                    )
                }
                secondaryAction?.invoke()
            }
        }
    }
}

/** External URL safety dialog (`LD-EXTERNAL-LINK`) built on canonical `LindoModalShell`. */
@Composable
fun LindoExternalLinkDialog(
    open: Boolean,
    url: String,
    onConfirm: (rememberHost: Boolean) -> Unit,
    onCancel: () -> Unit,
    hostname: String? = null,
    risky: Boolean = false,
    riskReason: String? = null,
    allowRememberHost: Boolean = true,
) {
    val palette = LindoTheme.palette
    var rememberHost by remember(open, url) { mutableStateOf(false) }
    val resolvedHost = remember(hostname, url) {
        hostname?.takeIf { it.isNotBlank() } ?: parseHostFallback(url)
    }
    val urlShape = palette.shape(LindoRadiusToken.SM)

    LindoModalShell(
        open = open,
        onDismiss = onCancel,
        size = LindoModalSize.COMPACT,
        icon = if (risky) LindoIcons.AlertTriangle else LindoIcons.Globe,
        title = if (risky) "注意外部链接风险" else "即将离开 LINUX DO",
        subtitle = "目标域名：$resolvedHost",
        footer = {
            LindoButton(text = "取消", onClick = onCancel, variant = LindoButtonVariant.TONAL)
            LindoButton(
                text = "继续访问",
                onClick = { onConfirm(rememberHost) },
                variant = if (risky) LindoButtonVariant.DANGER else LindoButtonVariant.PRIMARY,
                trailingIcon = LindoIcons.ExternalLink,
            )
        },
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            if (risky && !riskReason.isNullOrEmpty()) {
                LindoStatusBanner(kind = LindoStatusKind.WARNING, title = riskReason)
            }
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(urlShape)
                    .background(palette.surface.subtleSurface)
                    .border(LindoTokens.HairlineWidth, palette.surface.hairline, urlShape)
                    .padding(start = 12.dp, end = 4.dp, top = 8.dp, bottom = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Text(
                    text = url,
                    color = palette.surface.inkSecondary,
                    fontSize = lindoMetaSp(12f),
                    fontFamily = FontFamily.Monospace,
                    modifier = Modifier.weight(1f),
                )
                LindoCopyAction(text = url, label = "复制链接")
            }
            if (allowRememberHost && !risky) {
                LindoCheckbox(
                    checked = rememberHost,
                    onCheckedChange = { rememberHost = it },
                    label = "信任 $resolvedHost，以后不再提示",
                )
            }
        }
    }
}

private fun parseHostFallback(url: String): String {
    val clean = url.trim().removePrefix("https://").removePrefix("http://")
    val host = clean.substringBefore('/').substringBefore('?').substringBefore('#')
    return host.ifBlank { "外部站点" }
}
