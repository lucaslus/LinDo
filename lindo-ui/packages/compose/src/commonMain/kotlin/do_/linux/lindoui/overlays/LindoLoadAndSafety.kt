package do_.linux.lindoui.overlays

import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.forms.LindoCheckbox
import do_.linux.lindoui.foundations.LindoBrandMark
import do_.linux.lindoui.foundations.LindoBrandVariant
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoIconRegistry
import do_.linux.lindoui.foundations.LindoPageLoaderStyle
import do_.linux.lindoui.foundations.LindoPageLoaderVariant
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.LocalLindoCustomIcons
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.foundations.parseLindoPageLoaderStyle
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin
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
    animated: Boolean? = null,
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
                LindoSpinner(size = 14.dp, color = palette.surface.inkTertiary, animated = animated)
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

enum class LindoLoadFailureVariant { PANEL, INLINE }

/**
 * Unified load failure panel (`LD-LOAD-FAILURE`):
 * - `PANEL`: centered vertical failure panel
 * - `INLINE`: true compact horizontal single-row failure strip `[AlertTriangle] [title + desc?] [actions]`
 */
@Composable
fun LindoLoadFailure(
    modifier: Modifier = Modifier,
    title: String = "暂时无法加载内容",
    description: String? = null,
    retryLabel: String = "重新加载",
    onRetry: (() -> Unit)? = null,
    secondaryActionLabel: String? = null,
    onSecondaryAction: (() -> Unit)? = null,
    secondaryAction: (@Composable () -> Unit)? = null,
    variant: LindoLoadFailureVariant = LindoLoadFailureVariant.PANEL,
    compact: Boolean = false,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val baseMod = modifier.then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)

    if (variant == LindoLoadFailureVariant.INLINE) {
        val shape = palette.shape(LindoRadiusToken.SM)
        Row(
            modifier = baseMod
                .fillMaxWidth()
                .clip(shape)
                .background(palette.surface.subtleSurface)
                .border(LindoTokens.HairlineWidth, palette.surface.hairline, shape)
                .padding(horizontal = 12.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            LindoIcon(imageVector = LindoIcons.AlertTriangle, size = 16.dp, tint = palette.surface.inkTertiary)
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    text = title,
                    color = palette.surface.inkPrimary,
                    fontSize = lindoReadingSp(13.5f),
                    fontWeight = FontWeight.Medium,
                )
                if (!description.isNullOrEmpty()) {
                    Text(text = description, color = palette.surface.inkTertiary, fontSize = lindoMetaSp(12f))
                }
            }
            LoadFailureActions(
                retryLabel = retryLabel,
                onRetry = onRetry,
                secondaryActionLabel = secondaryActionLabel,
                onSecondaryAction = onSecondaryAction,
                secondaryAction = secondaryAction,
            )
        }
        return
    }

    Column(
        modifier = baseMod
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
        if (onRetry != null || secondaryAction != null || (!secondaryActionLabel.isNullOrEmpty() && onSecondaryAction != null)) {
            Row(
                modifier = Modifier.padding(top = 6.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                LoadFailureActions(
                    retryLabel = retryLabel,
                    onRetry = onRetry,
                    secondaryActionLabel = secondaryActionLabel,
                    onSecondaryAction = onSecondaryAction,
                    secondaryAction = secondaryAction,
                )
            }
        }
    }
}

@Composable
private fun LoadFailureActions(
    retryLabel: String,
    onRetry: (() -> Unit)?,
    secondaryActionLabel: String?,
    onSecondaryAction: (() -> Unit)?,
    secondaryAction: (@Composable () -> Unit)?,
) {
    Row(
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
        if (secondaryAction != null) {
            secondaryAction()
        } else if (!secondaryActionLabel.isNullOrEmpty() && onSecondaryAction != null) {
            LindoButton(
                text = secondaryActionLabel,
                onClick = onSecondaryAction,
                size = LindoButtonSize.SM,
                variant = LindoButtonVariant.TONAL,
            )
        }
    }
}

enum class LindoExternalLinkTier { SAFE, EXTERNAL, RISKY }

/**
 * 3-tier External URL safety dialog (`LD-EXTERNAL-LINK`: `SAFE` / `EXTERNAL` / `RISKY`) built on `LindoModalShell`.
 * Preserves backwards-compatible `risky: Boolean` fallback when `tier` is omitted.
 */
@Composable
fun LindoExternalLinkDialog(
    open: Boolean,
    url: String,
    onConfirm: (rememberHost: Boolean) -> Unit,
    onCancel: () -> Unit,
    hostname: String? = null,
    tier: LindoExternalLinkTier? = null,
    risky: Boolean = false,
    riskReason: String? = null,
    allowRememberHost: Boolean = true,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val resolvedTier = tier ?: if (risky) LindoExternalLinkTier.RISKY else LindoExternalLinkTier.EXTERNAL
    val isRisky = resolvedTier == LindoExternalLinkTier.RISKY
    val isSafe = resolvedTier == LindoExternalLinkTier.SAFE
    var rememberHost by remember(open, url) { mutableStateOf(false) }
    val resolvedHost = remember(hostname, url) {
        hostname?.takeIf { it.isNotBlank() } ?: parseHostFallback(url)
    }
    val urlShape = palette.shape(LindoRadiusToken.SM)

    val dialogIcon = when (resolvedTier) {
        LindoExternalLinkTier.SAFE -> LindoIcons.ShieldCheck
        LindoExternalLinkTier.EXTERNAL -> LindoIcons.Globe
        LindoExternalLinkTier.RISKY -> LindoIcons.AlertTriangle
    }
    val dialogIconTint = when (resolvedTier) {
        LindoExternalLinkTier.SAFE -> palette.semantic.success
        LindoExternalLinkTier.EXTERNAL -> palette.accent
        LindoExternalLinkTier.RISKY -> palette.semantic.danger
    }
    val dialogTitle = when (resolvedTier) {
        LindoExternalLinkTier.SAFE -> "外部链接确认"
        LindoExternalLinkTier.EXTERNAL -> "即将离开 LINUX DO"
        LindoExternalLinkTier.RISKY -> "注意外部链接风险"
    }
    val confirmLabel = if (isSafe) "前往链接" else "继续访问"

    LindoModalShell(
        open = open,
        onDismiss = onCancel,
        size = LindoModalSize.COMPACT,
        icon = dialogIcon,
        iconTint = dialogIconTint,
        title = dialogTitle,
        subtitle = "目标域名：$resolvedHost",
        testTag = testTag,
        footer = {
            LindoButton(text = "取消", onClick = onCancel, variant = LindoButtonVariant.TONAL)
            LindoButton(
                text = confirmLabel,
                onClick = { onConfirm(if (isRisky) false else rememberHost) },
                variant = if (isRisky) LindoButtonVariant.DANGER else LindoButtonVariant.PRIMARY,
                trailingIcon = LindoIcons.ExternalLink,
            )
        },
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            if (isRisky) {
                LindoStatusBanner(
                    kind = LindoStatusKind.WARNING,
                    title = riskReason?.takeIf { it.isNotBlank() } ?: "该链接存在潜在安全风险，请谨慎访问",
                )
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
            if (allowRememberHost && !isRisky) {
                LindoCheckbox(
                    checked = rememberHost,
                    onCheckedChange = { rememberHost = it },
                    label = "信任 $resolvedHost，以后不再提示",
                )
            }
        }
    }
}

internal fun parseHostFallback(url: String): String {
    val trimmed = url.trim()
    val lower = trimmed.lowercase()
    val clean = when {
        lower.startsWith("https://") -> trimmed.drop(8)
        lower.startsWith("http://") -> trimmed.drop(7)
        trimmed.startsWith("//") -> trimmed.drop(2)
        else -> trimmed
    }
    val host = clean.substringBefore('/').substringBefore('?').substringBefore('#')
    return host.ifBlank { "外部站点" }
}

/**
 * Theme- & Brand-linked full-page / section loader (`LD-PAGE-LOADER`):
 * - Inline buttons & footers keep restrained linear `LindoSpinner` (Redline #6).
 * - Full-page / section loading supports calm Brand v4 `LindoBrandMark` + linear orbiting accent arc,
 *   automatic `ThemePack.extensions["loadingVariant"]` / `extensions["loadingIcon"]` linkage,
 *   global `LindoThemeProvider(pageLoaderIndicator = ...)` override, and per-call `indicator` slot.
 */
@Composable
fun LindoPageLoader(
    modifier: Modifier = Modifier,
    label: String = "正在加载…",
    description: String? = null,
    variant: LindoPageLoaderVariant = LindoPageLoaderVariant.AUTO,
    loadingStyle: LindoPageLoaderStyle = LindoPageLoaderStyle.AUTO,
    brandVariant: LindoBrandVariant? = null,
    animated: Boolean? = null,
    compact: Boolean = false,
    testTag: String? = null,
    indicator: (@Composable (animated: Boolean) -> Unit)? = null,
) {
    val palette = LindoTheme.palette
    val defaults = LindoTheme.defaults
    val extensions = LindoTheme.extensions
    val customIcons = LocalLindoCustomIcons.current
    val globalIndicator = LindoTheme.pageLoaderIndicator
    val shouldAnimate = (animated ?: defaults.loadingAnimated) && !LindoTheme.reduceMotion

    val packVariant = when (extensions["loadingVariant"]?.lowercase()) {
        "spinner" -> LindoPageLoaderVariant.SPINNER
        "brand" -> LindoPageLoaderVariant.BRAND
        else -> null
    }
    val resolvedVariant = when {
        variant != LindoPageLoaderVariant.AUTO -> variant
        packVariant != null -> packVariant
        defaults.pageLoaderVariant != LindoPageLoaderVariant.AUTO -> defaults.pageLoaderVariant
        else -> LindoPageLoaderVariant.BRAND
    }
    val resolvedStyle = when {
        loadingStyle != LindoPageLoaderStyle.AUTO -> loadingStyle
        else -> parseLindoPageLoaderStyle(extensions["loadingStyle"])
            ?: defaults.pageLoaderStyle.takeIf { it != LindoPageLoaderStyle.AUTO }
            ?: LindoPageLoaderStyle.AMBER_COMET
    }
    val resolvedBrandVariant = brandVariant ?: defaults.brandVariant
    val packIconName = extensions["loadingIcon"]?.trim().orEmpty()
    val packIconVector = remember(packIconName, customIcons) {
        if (packIconName.isEmpty()) null else customIcons[packIconName] ?: LindoIconRegistry.find(packIconName)
    }

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth()
            .padding(horizontal = 24.dp, vertical = if (compact) 24.dp else 44.dp)
            .semantics { contentDescription = label },
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        when {
            indicator != null -> indicator(shouldAnimate)
            variant == LindoPageLoaderVariant.AUTO && globalIndicator != null -> globalIndicator(shouldAnimate, compact)
            resolvedVariant == LindoPageLoaderVariant.SPINNER -> {
                LindoSpinner(
                    size = if (compact) 20.dp else 24.dp,
                    color = palette.accent,
                    label = label,
                    animated = shouldAnimate,
                )
            }
            else -> {
                LindoBrandLoaderRing(
                    compact = compact,
                    animated = shouldAnimate,
                    loadingStyle = resolvedStyle,
                    brandVariant = resolvedBrandVariant,
                    packIcon = packIconVector,
                )
            }
        }

        if (label.isNotEmpty()) {
            Text(
                text = label,
                color = palette.surface.inkSecondary,
                fontSize = lindoReadingSp(14f),
                fontWeight = FontWeight.Medium,
                textAlign = TextAlign.Center,
            )
        }
        if (!description.isNullOrEmpty()) {
            Text(
                text = description,
                color = palette.surface.inkTertiary,
                fontSize = lindoMetaSp(12f),
                textAlign = TextAlign.Center,
                modifier = Modifier.widthIn(max = 320.dp),
            )
        }
    }
}

@Composable
private fun LindoBrandLoaderRing(
    compact: Boolean,
    animated: Boolean,
    loadingStyle: LindoPageLoaderStyle,
    brandVariant: LindoBrandVariant,
    packIcon: androidx.compose.ui.graphics.vector.ImageVector?,
) {
    val palette = LindoTheme.palette
    val markSize = if (compact) 30.dp else 38.dp
    val ringSize = markSize + 20.dp
    val isHairline = loadingStyle == LindoPageLoaderStyle.HAIRLINE_ORBIT

    val transition = if (animated) rememberInfiniteTransition(label = "lindoBrandLoader") else null
    val angle = if (transition == null) {
        0f
    } else {
        val dur = if (isHairline) LindoTokens.MotionSpinnerMs else LindoTokens.MotionCometSpinMs
        val value by transition.animateFloat(
            initialValue = 0f,
            targetValue = 360f,
            animationSpec = infiniteRepeatable(tween(dur, easing = LinearEasing)),
            label = "lindoBrandLoaderDeg",
        )
        value
    }
    val sweepDeg = if (transition == null || isHairline) {
        92f
    } else {
        val value by transition.animateFloat(
            initialValue = 54f,
            targetValue = 148f,
            animationSpec = infiniteRepeatable(
                tween(LindoTokens.MotionCometSpinMs / 2, easing = FastOutSlowInEasing),
                RepeatMode.Reverse,
            ),
            label = "lindoBrandLoaderSweep",
        )
        value
    }
    val emblemAlpha = if (transition == null) {
        1f
    } else {
        val value by transition.animateFloat(
            initialValue = 0.86f,
            targetValue = 1f,
            animationSpec = infiniteRepeatable(
                tween(LindoTokens.MotionBrandPulseMs, easing = FastOutSlowInEasing),
                RepeatMode.Reverse,
            ),
            label = "lindoBrandLoaderAlpha",
        )
        value
    }

    Box(modifier = Modifier.size(ringSize), contentAlignment = Alignment.Center) {
        Canvas(modifier = Modifier.size(ringSize)) {
            val trackStroke = Stroke(width = (if (isHairline) 1.3f else 1.7f).dp.toPx(), cap = StrokeCap.Round)
            val arcStroke = Stroke(width = (if (isHairline) 1.5f else 2.1f).dp.toPx(), cap = StrokeCap.Round)
            val radius = size.minDimension / 2f
            drawCircle(color = palette.surface.hairline, style = trackStroke)
            if (loadingStyle == LindoPageLoaderStyle.INK_PULSE) {
                val dashPx = 3.dp.toPx()
                val gapPx = 5.dp.toPx()
                val pulseScale = 0.78f + (emblemAlpha - 0.86f) * 0.45f
                drawCircle(
                    color = palette.accent.copy(alpha = 0.48f),
                    radius = radius * pulseScale,
                    style = Stroke(
                        width = 1.1.dp.toPx(),
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(dashPx, gapPx)),
                    ),
                )
            }
            drawArc(
                color = palette.accent,
                startAngle = angle - 90f,
                sweepAngle = sweepDeg,
                useCenter = false,
                style = arcStroke,
            )
            if (loadingStyle == LindoPageLoaderStyle.EMBER_SNOW) {
                val revRad = ((-angle * 0.5f) - 90f) * (PI / 180.0)
                val dotR = 2.dp.toPx()
                val p1 = Offset(center.x + (radius * cos(revRad)).toFloat(), center.y + (radius * sin(revRad)).toFloat())
                val p2Rad = revRad + 2.1
                val p2 = Offset(center.x + (radius * cos(p2Rad)).toFloat(), center.y + (radius * sin(p2Rad)).toFloat())
                drawCircle(color = palette.surface.inkPrimary.copy(alpha = 0.85f), radius = dotR, center = p1)
                drawCircle(color = palette.accent.copy(alpha = 0.9f), radius = dotR * 0.8f, center = p2)
            } else if (loadingStyle == LindoPageLoaderStyle.LANTERN_GLOW) {
                val rad1 = ((angle * 0.65f) - 90f) * (PI / 180.0)
                val rad2 = rad1 + PI
                val dotR = 2.2.dp.toPx()
                val p1 = Offset(center.x + (radius * cos(rad1)).toFloat(), center.y + (radius * sin(rad1)).toFloat())
                val p2 = Offset(center.x + (radius * cos(rad2)).toFloat(), center.y + (radius * sin(rad2)).toFloat())
                drawCircle(color = palette.semantic.likeFg, radius = dotR, center = p1)
                drawCircle(color = palette.accent, radius = dotR * 0.85f, center = p2)
            }
        }
        Box(modifier = Modifier.alpha(emblemAlpha), contentAlignment = Alignment.Center) {
            if (packIcon != null) {
                LindoIcon(imageVector = packIcon, size = markSize * 0.62f, tint = palette.accent)
            } else {
                LindoBrandMark(size = markSize, variant = brandVariant)
            }
        }
    }
}
