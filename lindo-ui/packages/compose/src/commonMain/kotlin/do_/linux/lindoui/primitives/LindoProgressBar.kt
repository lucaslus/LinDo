package do_.linux.lindoui.primitives

import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens
import kotlin.math.roundToInt

enum class LindoProgressTone { ACCENT, SUCCESS, WARNING, DANGER, NEUTRAL }

/**
 * Unified determinate (`0..1`) & indeterminate (`null`) linear progress bar (`LD-PROGRESS`).
 * Respects `reduceMotion`, lightweight sharp geometry, and `tabular-nums` percentage display.
 */
@Composable
fun LindoProgressBar(
    progress: Float? = null,
    modifier: Modifier = Modifier,
    height: Dp = 4.dp,
    tone: LindoProgressTone = LindoProgressTone.ACCENT,
    label: String? = null,
    showPercent: Boolean = false,
    animated: Boolean? = null,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val shouldAnimate = (animated ?: LindoTheme.defaults.loadingAnimated) && !LindoTheme.reduceMotion
    val clamped = progress?.takeIf { it.isFinite() }?.coerceIn(0f, 1f)
    val fillColor = when (tone) {
        LindoProgressTone.ACCENT -> palette.accent
        LindoProgressTone.SUCCESS -> palette.semantic.success
        LindoProgressTone.WARNING -> palette.semantic.warning
        LindoProgressTone.DANGER -> palette.semantic.danger
        LindoProgressTone.NEUTRAL -> palette.surface.inkSecondary
    }
    val trackColor = palette.surface.subtleSurface
    val trackShape = if (palette.isLightweight) RectangleShape else palette.shape(LindoRadiusToken.PILL)
    val showHeader = !label.isNullOrEmpty() || (showPercent && clamped != null)

    val displayProgress = if (clamped == null) {
        null
    } else if (shouldAnimate) {
        val anim by animateFloatAsState(
            targetValue = clamped,
            animationSpec = tween(durationMillis = LindoTokens.MotionNormalMs),
            label = "lindoProgressDeterminate",
        )
        anim
    } else {
        clamped
    }

    val sweepFraction = if (clamped == null && shouldAnimate) {
        val transition = rememberInfiniteTransition(label = "lindoProgressIndeterminate")
        val value by transition.animateFloat(
            initialValue = -0.35f,
            targetValue = 1.0f,
            animationSpec = infiniteRepeatable(tween(durationMillis = 1200, easing = LinearEasing)),
            label = "lindoProgressSweep",
        )
        value
    } else {
        0.325f
    }

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth()
            .semantics(mergeDescendants = true) {
                contentDescription = label?.takeIf { it.isNotBlank() } ?: "进度"
                progressBarRangeInfo = if (clamped != null) {
                    ProgressBarRangeInfo(current = clamped, range = 0f..1f)
                } else {
                    ProgressBarRangeInfo.Indeterminate
                }
            },
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        if (showHeader) {
            ProgressHeaderRow(label = label, clamped = clamped, showPercent = showPercent)
        }
        Canvas(
            modifier = Modifier
                .fillMaxWidth()
                .height(height.coerceAtLeast(2.dp))
                .clip(trackShape),
        ) {
            val radius = if (palette.isLightweight) 0f else size.height / 2f
            val corner = CornerRadius(radius, radius)
            drawRoundRect(color = trackColor, size = size, cornerRadius = corner)
            if (displayProgress != null) {
                val fillW = (size.width * displayProgress).coerceIn(0f, size.width)
                if (fillW > 0f) {
                    drawRoundRect(
                        color = fillColor,
                        size = Size(fillW, size.height),
                        cornerRadius = corner,
                    )
                }
            } else {
                val segW = size.width * 0.35f
                val startX = (size.width * sweepFraction).coerceIn(0f, size.width)
                val endX = (size.width * sweepFraction + segW).coerceIn(0f, size.width)
                val drawnW = (endX - startX).coerceAtLeast(0f)
                if (drawnW > 0f) {
                    drawRoundRect(
                        color = fillColor,
                        topLeft = Offset(startX, 0f),
                        size = Size(drawnW, size.height),
                        cornerRadius = corner,
                    )
                }
            }
        }
    }
}

@Composable
private fun ProgressHeaderRow(
    label: String?,
    clamped: Float?,
    showPercent: Boolean,
) {
    val palette = LindoTheme.palette
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (!label.isNullOrEmpty()) {
            Text(
                text = label,
                color = palette.surface.inkSecondary,
                fontSize = lindoMetaSp(12f),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f),
            )
        }
        if (showPercent && clamped != null) {
            Text(
                text = "${(clamped * 100f).roundToInt()}%",
                color = palette.surface.inkPrimary,
                style = TextStyle(
                    fontSize = lindoMetaSp(12f),
                    fontWeight = FontWeight.Medium,
                    fontFeatureSettings = "tnum",
                ),
                maxLines = 1,
            )
        }
    }
}
