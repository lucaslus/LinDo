package do_.linux.lindoui.overlays

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.changedToUp
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.layout.LindoFloatingGlassBar
import do_.linux.lindoui.primitives.LindoSpinner
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoTokens
import kotlin.math.hypot
import kotlin.math.roundToInt

enum class LindoFabEdge { LEFT, RIGHT }

/**
 * Draggable edge-docked floating action button (`LD-EDGE-FAB`):
 * - Composes `LindoFloatingGlassBar` when `!lightweightFlat && !palette.isLightweight` (ZERO direct blur!)
 * - Stationary drag coordinate tracking (`.pointerInput` strictly BEFORE live `.offset`) with magnetic left/right edge snap
 * - Suppresses accidental click whenever drag travel `>= 8.dp` and resets cleanly on drag cancel
 * - Enforces `>= 44.dp x 44.dp` hit target
 */
@Composable
fun LindoFloatingEdgeFab(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    edge: LindoFabEdge = LindoFabEdge.RIGHT,
    yRatio: Float = 0.78f,
    minYRatio: Float = 0.15f,
    maxYRatio: Float = 0.85f,
    onEdgeChange: ((LindoFabEdge, Float) -> Unit)? = null,
    label: String = "悬浮快捷操作",
    loading: Boolean = false,
    draggable: Boolean = true,
    icon: ImageVector = LindoIcons.Refresh,
    lightweightFlat: Boolean = false,
    testTag: String? = null,
    content: (@Composable () -> Unit)? = null,
) {
    val palette = LindoTheme.palette
    val density = LocalDensity.current
    val safeMinRatio = minYRatio.coerceIn(0f, 1f)
    val safeMaxRatio = maxYRatio.coerceIn(safeMinRatio, 1f)
    val clampedYRatio = yRatio.coerceIn(safeMinRatio, safeMaxRatio)
    val useFlat = lightweightFlat || palette.isLightweight

    val latestOnClick by rememberUpdatedState(onClick)
    val latestOnEdgeChange by rememberUpdatedState(onEdgeChange)
    val latestLoading by rememberUpdatedState(loading)
    val latestMinRatio by rememberUpdatedState(safeMinRatio)
    val latestMaxRatio by rememberUpdatedState(safeMaxRatio)

    BoxWithConstraints(modifier = modifier) {
        val fabSizePx = with(density) { 44.dp.toPx() }
        val edgeMarginPx = with(density) { 12.dp.toPx() }
        val dragSuppressPx = with(density) { 8.dp.toPx() }
        val hasBoundedCanvas = constraints.hasBoundedWidth && constraints.hasBoundedHeight &&
            constraints.maxWidth > fabSizePx.roundToInt() && constraints.maxHeight > fabSizePx.roundToInt()

        if (!hasBoundedCanvas) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 12.dp, vertical = 4.dp),
                contentAlignment = if (edge == LindoFabEdge.LEFT) Alignment.CenterStart else Alignment.CenterEnd,
            ) {
                EdgeFabSurface(
                    label = label,
                    loading = loading,
                    dragging = false,
                    icon = icon,
                    useFlat = useFlat,
                    testTag = testTag,
                    content = content,
                    onClick = { if (!latestLoading) latestOnClick() },
                )
            }
            return@BoxWithConstraints
        }

        val containerW = constraints.maxWidth.toFloat()
        val containerH = constraints.maxHeight.toFloat()
        val settledX = if (edge == LindoFabEdge.LEFT) {
            edgeMarginPx
        } else {
            (containerW - fabSizePx - edgeMarginPx).coerceAtLeast(edgeMarginPx)
        }
        val settledY = ((containerH * clampedYRatio) - (fabSizePx / 2f))
            .coerceIn(edgeMarginPx, (containerH - fabSizePx - edgeMarginPx).coerceAtLeast(edgeMarginPx))

        var liveDragX by remember(edge, clampedYRatio) { mutableFloatStateOf(0f) }
        var liveDragY by remember(edge, clampedYRatio) { mutableFloatStateOf(0f) }
        var dragging by remember(edge, clampedYRatio) { mutableStateOf(false) }

        val latestSettledX by rememberUpdatedState(settledX)
        val latestSettledY by rememberUpdatedState(settledY)

        Box(modifier = Modifier.fillMaxSize()) {
            // Outer wrapper sits at stationary settled position; pointerInput is BEFORE live drag offset.
            Box(
                modifier = Modifier
                    .offset { IntOffset(settledX.roundToInt(), settledY.roundToInt()) }
                    .then(
                        if (draggable) {
                            Modifier.pointerInput(containerW, containerH, dragSuppressPx) {
                                awaitEachGesture {
                                    val down = awaitFirstDown(
                                        requireUnconsumed = false,
                                        pass = PointerEventPass.Initial,
                                    )
                                    val pointerId = down.id
                                    var travelPx = 0f
                                    var accumX = 0f
                                    var accumY = 0f
                                    var didDrag = false
                                    var liftedCleanly = false

                                    while (true) {
                                        val event = awaitPointerEvent(PointerEventPass.Initial)
                                        val change = event.changes.firstOrNull { it.id == pointerId } ?: break
                                        if (!change.pressed) {
                                            liftedCleanly = change.changedToUp()
                                            if (didDrag) change.consume()
                                            break
                                        }
                                        val delta = change.positionChange()
                                        if (delta.x != 0f || delta.y != 0f) {
                                            travelPx += hypot(delta.x, delta.y)
                                            accumX += delta.x
                                            accumY += delta.y
                                            if (travelPx >= dragSuppressPx) {
                                                didDrag = true
                                                dragging = true
                                                liveDragX = accumX
                                                liveDragY = accumY
                                                change.consume()
                                            }
                                        }
                                    }

                                    if (didDrag && liftedCleanly && containerW > 0f && containerH > 0f) {
                                        val finalCenterX = latestSettledX + (fabSizePx / 2f) + accumX
                                        val finalCenterY = latestSettledY + (fabSizePx / 2f) + accumY
                                        val snappedEdge = if (finalCenterX < containerW / 2f) {
                                            LindoFabEdge.LEFT
                                        } else {
                                            LindoFabEdge.RIGHT
                                        }
                                        val snappedRatio = (finalCenterY / containerH)
                                            .coerceIn(latestMinRatio, latestMaxRatio)
                                        latestOnEdgeChange?.invoke(snappedEdge, snappedRatio)
                                    }
                                    liveDragX = 0f
                                    liveDragY = 0f
                                    dragging = false
                                }
                            }
                        } else {
                            Modifier
                        },
                    )
                    .offset { IntOffset(liveDragX.roundToInt(), liveDragY.roundToInt()) },
            ) {
                EdgeFabSurface(
                    label = label,
                    loading = loading,
                    dragging = dragging,
                    icon = icon,
                    useFlat = useFlat,
                    testTag = testTag,
                    content = content,
                    onClick = { if (!dragging && !latestLoading) latestOnClick() },
                )
            }
        }
    }
}

@Composable
private fun EdgeFabSurface(
    label: String,
    loading: Boolean,
    dragging: Boolean,
    icon: ImageVector,
    useFlat: Boolean,
    testTag: String?,
    content: (@Composable () -> Unit)?,
    onClick: () -> Unit,
) {
    val palette = LindoTheme.palette
    val scale = if (dragging && !LindoTheme.reduceMotion) 0.95f else 1f
    val innerGlyph: @Composable () -> Unit = {
        when {
            loading -> LindoSpinner(size = 19.dp, color = palette.accent, label = label)
            content != null -> content()
            else -> LindoIcon(imageVector = icon, contentDescription = null, size = 19.dp, tint = palette.surface.inkPrimary)
        }
    }

    if (useFlat) {
        val shape = if (palette.isLightweight) RectangleShape else CircleShape
        Box(
            modifier = Modifier
                .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
                .graphicsLayer {
                    scaleX = scale
                    scaleY = scale
                }
                .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                .size(44.dp)
                .clip(shape)
                .background(palette.surface.elevatedSurface)
                .border(0.65.dp, palette.surface.hairline, shape)
                .clickable(enabled = !loading, role = Role.Button, onClick = onClick)
                .semantics { contentDescription = label },
            contentAlignment = Alignment.Center,
        ) {
            innerGlyph()
        }
    } else {
        LindoFloatingGlassBar(
            modifier = Modifier
                .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
                .graphicsLayer {
                    scaleX = scale
                    scaleY = scale
                }
                .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                .size(44.dp)
                .clickable(enabled = !loading, role = Role.Button, onClick = onClick)
                .semantics { contentDescription = label },
            compactPadding = true,
        ) {
            innerGlyph()
        }
    }
}
