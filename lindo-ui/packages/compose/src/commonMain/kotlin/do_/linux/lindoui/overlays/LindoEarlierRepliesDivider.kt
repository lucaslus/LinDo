package do_.linux.lindoui.overlays

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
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
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.primitives.LindoButton
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoButtonVariant
import do_.linux.lindoui.primitives.LindoSpinner
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoTokens
import kotlinx.coroutines.delay

enum class LindoEarlierRepliesState { IDLE, LOADING, ERROR }

/**
 * Earlier-replies history loader divider (`LD-EARLIER-DIVIDER`):
 * - Centered hairline divider + pill trigger with optional `remainingCount` (`tabular-nums`)
 * - Cancels the `delayMs` (default `140ms`) anti-flash delay cleanly on state exit or disposal
 * - Renders semantic `danger` text + `>= 44.dp` retry CTA on `ERROR`
 */
@Composable
fun LindoEarlierRepliesDivider(
    modifier: Modifier = Modifier,
    state: LindoEarlierRepliesState = LindoEarlierRepliesState.IDLE,
    label: String = "加载更早回复",
    loadingLabel: String = "正在加载更早回复…",
    errorText: String = "加载更早回复失败",
    retryLabel: String = "重试",
    remainingCount: Int? = null,
    delayMs: Long = 140L,
    onLoadEarlier: (() -> Unit)? = null,
    onRetry: (() -> Unit)? = null,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val safeDelayMs = delayMs.coerceAtLeast(0L)
    var showLoadingIndicator by remember {
        mutableStateOf(state == LindoEarlierRepliesState.LOADING && safeDelayMs == 0L)
    }

    LaunchedEffect(state, safeDelayMs) {
        if (state == LindoEarlierRepliesState.LOADING) {
            if (safeDelayMs > 0L) {
                showLoadingIndicator = false
                delay(safeDelayMs)
            }
            showLoadingIndicator = true
        } else {
            showLoadingIndicator = false
        }
    }

    val pillShape = if (palette.isLightweight) RectangleShape else CircleShape
    val countSuffix = if (remainingCount != null && remainingCount > 0) " ($remainingCount)" else ""

    BoxWithConstraints(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth(),
    ) {
        val middleMaxWidth = (maxWidth - 64.dp).coerceAtLeast(160.dp)
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = LindoTokens.MobileMinHitTarget)
                .padding(horizontal = 12.dp, vertical = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Box(modifier = Modifier.weight(1f)) { LindoDivider(soft = true) }

            when (state) {
                LindoEarlierRepliesState.IDLE -> {
                    Row(
                        modifier = Modifier
                            .widthIn(max = middleMaxWidth)
                            .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.trigger") else Modifier)
                            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                            .clip(pillShape)
                            .background(palette.surface.subtleSurface)
                            .border(LindoTokens.HairlineWidth, palette.surface.hairline, pillShape)
                            .then(
                                if (onLoadEarlier != null) {
                                    Modifier.clickable(role = Role.Button, onClick = onLoadEarlier)
                                } else {
                                    Modifier
                                },
                            )
                            .padding(horizontal = 14.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        LindoIcon(imageVector = LindoIcons.ChevronUp, size = 13.dp, tint = palette.surface.inkSecondary)
                        Text(
                            text = "$label$countSuffix",
                            color = palette.surface.inkSecondary,
                            style = TextStyle(
                                fontSize = lindoMetaSp(12.5f),
                                fontWeight = FontWeight.Medium,
                                fontFeatureSettings = "tnum",
                            ),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
                LindoEarlierRepliesState.LOADING -> {
                    if (showLoadingIndicator) {
                        Row(
                            modifier = Modifier
                                .widthIn(max = middleMaxWidth)
                                .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.loading") else Modifier)
                                .heightIn(min = LindoTokens.MobileMinHitTarget)
                                .padding(horizontal = 8.dp)
                                .semantics { liveRegion = LiveRegionMode.Polite },
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            LindoSpinner(size = 13.dp, color = palette.accent, label = loadingLabel)
                            Text(
                                text = loadingLabel,
                                color = palette.surface.inkTertiary,
                                fontSize = lindoMetaSp(12f),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                }
                LindoEarlierRepliesState.ERROR -> {
                    Row(
                        modifier = Modifier
                            .widthIn(max = middleMaxWidth)
                            .semantics { liveRegion = LiveRegionMode.Polite },
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        LindoIcon(imageVector = LindoIcons.AlertTriangle, size = 14.dp, tint = palette.semantic.danger)
                        Text(
                            text = errorText,
                            color = palette.semantic.danger,
                            fontSize = lindoMetaSp(12.5f),
                            fontWeight = FontWeight.Medium,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f, fill = false),
                        )
                        if (onRetry != null) {
                            LindoButton(
                                text = retryLabel,
                                onClick = onRetry,
                                variant = LindoButtonVariant.TONAL,
                                size = LindoButtonSize.SM,
                                testTag = testTag?.let { "$it.retry" },
                            )
                        }
                    }
                }
            }

            Box(modifier = Modifier.weight(1f)) { LindoDivider(soft = true) }
        }
    }
}
