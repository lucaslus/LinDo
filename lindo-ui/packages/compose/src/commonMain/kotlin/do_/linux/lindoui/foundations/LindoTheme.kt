package do_.linux.lindoui.foundations

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.material3.LocalContentColor
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.sp
import do_.linux.lindoui.tokens.LindoBrandTheme
import do_.linux.lindoui.tokens.LindoColorPreset
import do_.linux.lindoui.tokens.LindoPalette
import do_.linux.lindoui.tokens.LindoSemanticPalette
import do_.linux.lindoui.tokens.LindoSurfacePalette
import do_.linux.lindoui.tokens.LindoThemePack
import do_.linux.lindoui.tokens.LindoTieredFontScales
import do_.linux.lindoui.tokens.LindoTokens
import do_.linux.lindoui.tokens.applying
import do_.linux.lindoui.tokens.computeLindoTieredFontScales

val LocalLindoPalette = compositionLocalOf {
    LindoTokens.resolvePalette(isDark = true)
}
val LocalLindoFontScales = compositionLocalOf {
    computeLindoTieredFontScales(1.0f)
}
val LocalLindoReduceMotion = compositionLocalOf { false }
val LocalLindoThemePack = compositionLocalOf<LindoThemePack?> { null }
val LocalLindoThemeExtensions = compositionLocalOf<Map<String, String>> { emptyMap() }
val LocalLindoComponentDefaults = compositionLocalOf { LindoComponentDefaults() }
val LocalLindoCustomIcons = compositionLocalOf<Map<String, ImageVector>> { emptyMap() }
val LocalLindoPageLoaderIndicator =
    compositionLocalOf<(@Composable (animated: Boolean, compact: Boolean) -> Unit)?> { null }

/** Ergonomic theme accessor mirroring MaterialTheme / SwiftUI Environment. */
object LindoTheme {
    val palette: LindoPalette
        @Composable @ReadOnlyComposable get() = LocalLindoPalette.current

    val fontScales: LindoTieredFontScales
        @Composable @ReadOnlyComposable get() = LocalLindoFontScales.current

    val reduceMotion: Boolean
        @Composable @ReadOnlyComposable get() = LocalLindoReduceMotion.current

    val themePack: LindoThemePack?
        @Composable @ReadOnlyComposable get() = LocalLindoThemePack.current

    val extensions: Map<String, String>
        @Composable @ReadOnlyComposable get() = LocalLindoThemeExtensions.current

    val defaults: LindoComponentDefaults
        @Composable @ReadOnlyComposable get() = LocalLindoComponentDefaults.current

    val pageLoaderIndicator: (@Composable (animated: Boolean, compact: Boolean) -> Unit)?
        @Composable @ReadOnlyComposable get() = LocalLindoPageLoaderIndicator.current
}

@Composable
@ReadOnlyComposable
private fun safeSystemFontScale(): Float {
    val raw = LocalDensity.current.fontScale
    return if (raw.isFinite() && raw > 0f) raw.coerceAtLeast(0.5f) else 1f
}

/**
 * Three-tier nonlinear typography helpers synced 1:1 with `foundation.tokens.json`.
 * Compensates for `LocalDensity.current.fontScale` locally instead of overriding `LocalDensity`,
 * achieving zero double-scaling AND zero pollution of host-app native `.sp` text.
 */
@Composable
@ReadOnlyComposable
fun lindoReadingSp(base: Float): TextUnit {
    val safeBase = if (base.isFinite() && base > 0f) base else 14f
    val osScale = safeSystemFontScale()
    return (safeBase * LindoTheme.fontScales.reading / osScale).sp
}

@Composable
@ReadOnlyComposable
fun lindoMetaSp(base: Float): TextUnit {
    val safeBase = if (base.isFinite() && base > 0f) base else 12f
    val osScale = safeSystemFontScale()
    return (safeBase * LindoTheme.fontScales.meta / osScale).sp
}

@Composable
@ReadOnlyComposable
fun lindoChromeSp(base: Float): TextUnit {
    val safeBase = if (base.isFinite() && base > 0f) base else 13f
    val osScale = safeSystemFontScale()
    return (safeBase * LindoTheme.fontScales.chrome / osScale).sp
}

private fun lerpSurfacePalette(from: LindoSurfacePalette, to: LindoSurfacePalette, fraction: Float): LindoSurfacePalette {
    val t = fraction.coerceIn(0f, 1f)
    if (t <= 0f) return from
    if (t >= 1f) return to
    return to.copy(
        canvas = lerp(from.canvas, to.canvas, t),
        groupedCanvas = lerp(from.groupedCanvas, to.groupedCanvas, t),
        cardSurface = lerp(from.cardSurface, to.cardSurface, t),
        elevatedSurface = lerp(from.elevatedSurface, to.elevatedSurface, t),
        feedSurface = lerp(from.feedSurface, to.feedSurface, t),
        selectedRowBg = lerp(from.selectedRowBg, to.selectedRowBg, t),
        subtleSurface = lerp(from.subtleSurface, to.subtleSurface, t),
        navBarSurface = lerp(from.navBarSurface, to.navBarSurface, t),
        tonalPill = lerp(from.tonalPill, to.tonalPill, t),
        onTonalPill = lerp(from.onTonalPill, to.onTonalPill, t),
        inkPrimary = lerp(from.inkPrimary, to.inkPrimary, t),
        inkBody = lerp(from.inkBody, to.inkBody, t),
        inkSecondary = lerp(from.inkSecondary, to.inkSecondary, t),
        inkTertiary = lerp(from.inkTertiary, to.inkTertiary, t),
        hairline = lerp(from.hairline, to.hairline, t),
        hairlineSoft = lerp(from.hairlineSoft, to.hairlineSoft, t),
        codeBg = lerp(from.codeBg, to.codeBg, t),
        hoverOverlay = lerp(from.hoverOverlay, to.hoverOverlay, t),
        pressOverlay = lerp(from.pressOverlay, to.pressOverlay, t),
    )
}

private fun lerpSemanticPalette(from: LindoSemanticPalette, to: LindoSemanticPalette, fraction: Float): LindoSemanticPalette {
    val t = fraction.coerceIn(0f, 1f)
    if (t <= 0f) return from
    if (t >= 1f) return to
    return to.copy(
        danger = lerp(from.danger, to.danger, t),
        dangerBg = lerp(from.dangerBg, to.dangerBg, t),
        dangerBorder = lerp(from.dangerBorder, to.dangerBorder, t),
        onDanger = lerp(from.onDanger, to.onDanger, t),
        warning = lerp(from.warning, to.warning, t),
        warningBg = lerp(from.warningBg, to.warningBg, t),
        warningBorder = lerp(from.warningBorder, to.warningBorder, t),
        success = lerp(from.success, to.success, t),
        successBg = lerp(from.successBg, to.successBg, t),
        successRail = lerp(from.successRail, to.successRail, t),
        info = lerp(from.info, to.info, t),
        infoBg = lerp(from.infoBg, to.infoBg, t),
        verifyTint = lerp(from.verifyTint, to.verifyTint, t),
        verifyBg = lerp(from.verifyBg, to.verifyBg, t),
        unreadRowTintAlpha = from.unreadRowTintAlpha + (to.unreadRowTintAlpha - from.unreadRowTintAlpha) * t,
        unreadBadgeBg = lerp(from.unreadBadgeBg, to.unreadBadgeBg, t),
        unreadBadgeFg = lerp(from.unreadBadgeFg, to.unreadBadgeFg, t),
        unreadDot = lerp(from.unreadDot, to.unreadDot, t),
        likeFg = lerp(from.likeFg, to.likeFg, t),
        scrimModal = lerp(from.scrimModal, to.scrimModal, t),
        scrimSheet = lerp(from.scrimSheet, to.scrimSheet, t),
        scrimLightbox = lerp(from.scrimLightbox, to.scrimLightbox, t),
    )
}

private fun lerpPalette(from: LindoPalette, to: LindoPalette, fraction: Float): LindoPalette {
    val t = fraction.coerceIn(0f, 1f)
    if (t <= 0f) return from
    if (t >= 1f) return to
    return to.copy(
        surface = lerpSurfacePalette(from.surface, to.surface, t),
        semantic = lerpSemanticPalette(from.semantic, to.semantic, t),
        swatch = lerp(from.swatch, to.swatch, t),
        logoDo = lerp(from.logoDo, to.logoDo, t),
        accent = lerp(from.accent, to.accent, t),
        activeChipBg = lerp(from.activeChipBg, to.activeChipBg, t),
        activeChipFg = lerp(from.activeChipFg, to.activeChipFg, t),
        publishBg = lerp(from.publishBg, to.publishBg, t),
        publishFg = lerp(from.publishFg, to.publishFg, t),
    )
}

/**
 * Root 4D theme provider (`LD-THEME`) with extensible `LindoThemePack`, custom icons,
 * global component defaults, flicker-free single-`Animatable` `220ms` full-palette transition,
 * and OS accessibility font scaling (`respectSystemFontScale = true`) folded once through
 * Lindo's 3-tier nonlinear scale without overriding or polluting host `LocalDensity.fontScale`.
 */
@Composable
fun LindoThemeProvider(
    isDark: Boolean = true,
    preset: LindoColorPreset = LindoColorPreset.LINDO_DEFAULT,
    brandTheme: LindoBrandTheme = LindoBrandTheme.OFFICIAL_GOLD,
    isLightweight: Boolean = false,
    themePack: LindoThemePack? = null,
    themePackId: String? = null,
    fontScale: Float = 1.0f,
    respectSystemFontScale: Boolean = true,
    reduceMotion: Boolean = false,
    animateThemeTransition: Boolean = true,
    componentDefaults: LindoComponentDefaults = LindoComponentDefaults(),
    customIcons: Map<String, ImageVector> = emptyMap(),
    pageLoaderIndicator: (@Composable (animated: Boolean, compact: Boolean) -> Unit)? = null,
    modifier: Modifier = Modifier,
    paintCanvasBackground: Boolean = false,
    content: @Composable () -> Unit,
) {
    val resolvedPack = remember(themePack, themePackId) {
        themePack ?: themePackId?.let { LindoThemePackRegistry.find(it) }
    }
    val rawPalette = remember(isDark, preset, brandTheme, isLightweight, resolvedPack) {
        LindoTokens.resolvePalette(
            isDark = isDark,
            preset = preset,
            brandTheme = brandTheme,
            isLightweight = isLightweight,
        ).applying(resolvedPack)
    }

    val shouldAnimate = animateThemeTransition && !reduceMotion
    var fromPalette by remember { mutableStateOf(rawPalette) }
    var targetPalette by remember { mutableStateOf(rawPalette) }
    val progress = remember { Animatable(1f) }

    LaunchedEffect(rawPalette, shouldAnimate) {
        if (!shouldAnimate) {
            fromPalette = rawPalette
            targetPalette = rawPalette
            progress.snapTo(1f)
            return@LaunchedEffect
        }
        if (rawPalette == targetPalette) return@LaunchedEffect
        fromPalette = lerpPalette(fromPalette, targetPalette, progress.value)
        targetPalette = rawPalette
        progress.snapTo(0f)
        progress.animateTo(
            targetValue = 1f,
            animationSpec = tween(durationMillis = 220, easing = FastOutSlowInEasing),
        )
        fromPalette = rawPalette
    }

    // Zero 1-frame flash: when `rawPalette != targetPalette` on the first frame before LaunchedEffect starts,
    // keep rendering the current visual color (`lerpPalette(fromPalette, targetPalette, progress.value)`)
    // instead of momentarily jumping to `rawPalette` and snapping back.
    val effectivePalette = if (!shouldAnimate) {
        rawPalette
    } else if (rawPalette != targetPalette) {
        lerpPalette(fromPalette, targetPalette, progress.value)
    } else if (progress.value >= 0.999f) {
        targetPalette
    } else {
        lerpPalette(fromPalette, targetPalette, progress.value)
    }

    // Fold OS accessibility fontScale ONCE through Lindo's nonlinear tiered scale while leaving
    // host `LocalDensity` untouched (`lindoReadingSp` / `lindoMetaSp` / `lindoChromeSp` divide
    // by `LocalDensity.current.fontScale` locally so host `.sp` text is never polluted).
    val parentDensity = LocalDensity.current
    val combinedScale = if (respectSystemFontScale) fontScale * parentDensity.fontScale else fontScale
    val fontScales = remember(combinedScale) { computeLindoTieredFontScales(combinedScale) }

    CompositionLocalProvider(
        LocalLindoPalette provides effectivePalette,
        LocalLindoFontScales provides fontScales,
        LocalLindoReduceMotion provides reduceMotion,
        LocalLindoThemePack provides resolvedPack,
        LocalLindoThemeExtensions provides (resolvedPack?.extensions ?: emptyMap()),
        LocalLindoComponentDefaults provides componentDefaults,
        LocalLindoCustomIcons provides customIcons,
        LocalLindoPageLoaderIndicator provides pageLoaderIndicator,
        LocalContentColor provides effectivePalette.surface.inkPrimary,
    ) {
        if (paintCanvasBackground || modifier != Modifier) {
            Box(
                modifier = modifier.then(
                    if (paintCanvasBackground) Modifier.background(effectivePalette.surface.canvas) else Modifier
                ),
            ) {
                content()
            }
        } else {
            content()
        }
    }
}
