package do_.linux.lindoui.primitives

import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

/** Pure linear stroke spinner (`LD-SPINNER`) — zero bouncing mascot. */
@Composable
fun LindoSpinner(
    size: Dp = 16.dp,
    strokeWidth: Dp = 1.8.dp,
    color: Color = LocalContentColor.current,
    label: String = "加载中",
    animated: Boolean? = null,
    modifier: Modifier = Modifier,
) {
    val shouldAnimate = (animated ?: LindoTheme.defaults.loadingAnimated) && !LindoTheme.reduceMotion
    val angle = if (!shouldAnimate) {
        0f
    } else {
        val transition = rememberInfiniteTransition(label = "lindoSpinner")
        val value by transition.animateFloat(
            initialValue = 0f,
            targetValue = 360f,
            animationSpec = infiniteRepeatable(tween(LindoTokens.MotionSpinnerMs, easing = LinearEasing)),
            label = "lindoSpinnerAngle",
        )
        value
    }

    Canvas(
        modifier = modifier
            .size(size)
            .semantics { contentDescription = label },
    ) {
        val stroke = Stroke(width = strokeWidth.toPx(), cap = StrokeCap.Round)
        drawCircle(color = color.copy(alpha = 0.22f), style = stroke)
        drawArc(
            color = color,
            startAngle = angle - 90f,
            sweepAngle = 110f,
            useCenter = false,
            style = stroke,
        )
    }
}

/** Calm skeleton placeholder (`LD-SKELETON`) respecting `animated` & `reduceMotion`. */
@Composable
fun LindoSkeleton(
    height: Dp = 12.dp,
    width: Dp? = null,
    animated: Boolean? = null,
    modifier: Modifier = Modifier,
) {
    val palette = LindoTheme.palette
    val shouldAnimate = (animated ?: LindoTheme.defaults.loadingAnimated) && !LindoTheme.reduceMotion
    val alpha = if (!shouldAnimate) {
        0.72f
    } else {
        val transition = rememberInfiniteTransition(label = "lindoSkeleton")
        val value by transition.animateFloat(
            initialValue = 0.45f,
            targetValue = 0.92f,
            animationSpec = infiniteRepeatable(tween(LindoTokens.MotionSkeletonPulseMs, easing = LinearEasing), RepeatMode.Reverse),
            label = "lindoSkeletonAlpha",
        )
        value
    }
    Box(
        modifier = modifier
            .then(if (width != null) Modifier.width(width) else Modifier.fillMaxWidth())
            .height(height)
            .clip(palette.shape(LindoRadiusToken.XS))
            .background(palette.surface.tonalPill.copy(alpha = alpha)),
    )
}

/** Monospace keycap badge (`LD-KBD`). */
@Composable
fun LindoKbd(
    text: String,
    modifier: Modifier = Modifier,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.XS)
    Box(
        modifier = modifier
            .clip(shape)
            .background(palette.surface.subtleSurface)
            .border(LindoTokens.HairlineWidth, palette.surface.hairline, shape)
            .padding(horizontal = 5.dp, vertical = 1.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = text,
            color = palette.surface.inkSecondary,
            fontSize = lindoMetaSp(11.5f),
            fontFamily = FontFamily.Monospace,
            fontWeight = FontWeight.Medium,
            maxLines = 1,
        )
    }
}
