package do_.linux.lindoui.foundations

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.tokens.LindoBrandTheme
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoTokens

/** Canonical vector icon renderer (`LD-ICON`) accepting a typed `ImageVector`. */
@Composable
fun LindoIcon(
    imageVector: ImageVector,
    contentDescription: String? = null,
    size: Dp = 16.dp,
    tint: Color = LocalContentColor.current,
    modifier: Modifier = Modifier,
) {
    Icon(
        imageVector = imageVector,
        contentDescription = contentDescription,
        tint = tint,
        modifier = modifier.size(size),
    )
}

/** Dynamic icon renderer resolving Provider custom icons -> global `LindoIconRegistry` -> 157 built-in icons. */
@Composable
fun LindoIcon(
    name: String,
    contentDescription: String? = null,
    size: Dp = 16.dp,
    tint: Color = LocalContentColor.current,
    modifier: Modifier = Modifier,
) {
    val providerIcons = LocalLindoCustomIcons.current
    val vector = providerIcons[name] ?: LindoIconRegistry.find(name) ?: LindoIcons.InfoCircle
    LindoIcon(
        imageVector = vector,
        contentDescription = contentDescription,
        size = size,
        tint = tint,
        modifier = modifier,
    )
}

enum class LindoBrandVariant { AUTO, AMBER, CERAMIC }

private object LindoBrandMarkTokens {
    private val darkSurface = LindoTokens.resolvePalette(isDark = true).surface
    private val lightSurface = LindoTokens.resolvePalette(isDark = false).surface

    val AmberBgTop: Color = darkSurface.canvas
    val AmberBgBottom: Color = darkSurface.navBarSurface
    val AmberInk: Color = darkSurface.inkPrimary
    val AmberBorder: Color = darkSurface.hairline
    val CeramicBgTop: Color = lightSurface.elevatedSurface
    val CeramicBgBottom: Color = lightSurface.canvas
    val CeramicInk: Color = lightSurface.inkPrimary
    val CeramicBorder: Color = lightSurface.hairline
    val LeafTop: Color = LindoBrandTheme.OFFICIAL_GOLD.darkAccent
    val LeafBottom: Color = LindoBrandTheme.OFFICIAL_GOLD.swatch
}

/**
 * Brand v4 `Lin · 双叶 Pro` mark (`LD-BRAND`):
 * Automatically selects dark Amber (`lin-amber`) on dark surfaces and light Ceramic (`lin-ceramic`) on light surfaces.
 */
@Composable
fun LindoBrandMark(
    size: Dp = 28.dp,
    variant: LindoBrandVariant = LindoBrandVariant.AUTO,
    showWordmark: Boolean = false,
    modifier: Modifier = Modifier,
) {
    val palette = LindoTheme.palette
    val isAmber = when (variant) {
        LindoBrandVariant.AMBER -> true
        LindoBrandVariant.CERAMIC -> false
        LindoBrandVariant.AUTO -> palette.isDark
    }
    val bgTop = if (isAmber) LindoBrandMarkTokens.AmberBgTop else LindoBrandMarkTokens.CeramicBgTop
    val bgBottom = if (isAmber) LindoBrandMarkTokens.AmberBgBottom else LindoBrandMarkTokens.CeramicBgBottom
    val inkColor = if (isAmber) LindoBrandMarkTokens.AmberInk else LindoBrandMarkTokens.CeramicInk
    val leafTop = LindoBrandMarkTokens.LeafTop
    val leafBottom = LindoBrandMarkTokens.LeafBottom
    val borderColor = if (isAmber) LindoBrandMarkTokens.AmberBorder else LindoBrandMarkTokens.CeramicBorder

    Row(
        modifier = modifier,
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Canvas(modifier = Modifier.size(size)) {
            val s = this.size.minDimension
            val radius = if (palette.isLightweight) 0f else s * 0.24f
            drawRoundRect(
                brush = Brush.linearGradient(listOf(bgTop, bgBottom)),
                cornerRadius = CornerRadius(radius, radius),
            )
            drawRoundRect(
                color = borderColor,
                cornerRadius = CornerRadius(radius, radius),
                style = Stroke(width = (s * 0.025f).coerceAtLeast(1f)),
            )
            val stroke = Stroke(width = s * 0.095f, cap = StrokeCap.Round, join = StrokeJoin.Round)
            // Stylized "L"
            val lPath = Path().apply {
                moveTo(s * 0.24f, s * 0.28f)
                lineTo(s * 0.24f, s * 0.72f)
                lineTo(s * 0.45f, s * 0.72f)
            }
            drawPath(lPath, color = inkColor, style = stroke)
            // Twin luminous leaves above "i"
            drawOval(
                brush = Brush.linearGradient(listOf(leafTop, leafBottom)),
                topLeft = Offset(s * 0.46f, s * 0.23f),
                size = Size(s * 0.11f, s * 0.14f),
            )
            drawLine(
                color = inkColor,
                start = Offset(s * 0.515f, s * 0.45f),
                end = Offset(s * 0.515f, s * 0.72f),
                strokeWidth = s * 0.088f,
                cap = StrokeCap.Round,
            )
            // Stylized "n"
            val nPath = Path().apply {
                moveTo(s * 0.62f, s * 0.72f)
                lineTo(s * 0.62f, s * 0.47f)
                cubicTo(s * 0.62f, s * 0.41f, s * 0.78f, s * 0.41f, s * 0.78f, s * 0.50f)
                lineTo(s * 0.78f, s * 0.72f)
            }
            drawPath(nPath, color = inkColor, style = stroke)
        }
        if (showWordmark) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    text = "Lin",
                    color = palette.surface.inkPrimary,
                    fontSize = lindoChromeSp(size.value * 0.62f),
                    fontWeight = FontWeight.Bold,
                )
                Text(
                    text = "Do",
                    color = palette.logoDo,
                    fontSize = lindoChromeSp(size.value * 0.62f),
                    fontWeight = FontWeight.Bold,
                )
            }
        }
    }
}

/** Physical 0.5.dp hairline divider (`LD-DIVIDER`). */
@Composable
fun LindoDivider(
    soft: Boolean = false,
    insetStart: Dp = 0.dp,
    insetEnd: Dp = 0.dp,
    vertical: Boolean = false,
    modifier: Modifier = Modifier,
) {
    val color = if (soft) LindoTheme.palette.surface.hairlineSoft else LindoTheme.palette.surface.hairline
    if (vertical) {
        Box(
            modifier = modifier
                .fillMaxHeight()
                .width(LindoTokens.HairlineWidth)
                .background(color),
        )
    } else {
        Box(
            modifier = modifier
                .fillMaxWidth()
                .padding(start = insetStart, end = insetEnd)
                .height(LindoTokens.HairlineWidth)
                .background(color),
        )
    }
}
