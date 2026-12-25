package do_.linux.lindoui.patterns

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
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
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.layout.LindoFloatingGlassBar
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens
import kotlin.math.roundToInt

enum class LindoFloorScrubberVariant { RAIL, PILL, BOTH }

/**
 * Unified vertical floor scrubber + 3-segment jump capsule (`LD-FLOOR-SCRUBBER`):
 * - Compact `172.dp` vertical rail with `accent @ 85%` filled progress segment, slim `9×22.dp` rimmed capsule thumb,
 *   and floating `#preview / total` scrub bubble (zero stacked chevron clutter on the vertical rail)
 * - Unified 3-segment floating glass pill `[ ↑ | cur / total 楼 | ↓ ]` composing `LindoFloatingGlassBar(compactPadding = true)`
 * - Every interactive control enforces `>= 44×44.dp` touch target
 */
@Composable
fun LindoFloorScrubberRail(
    currentFloor: Int,
    totalFloors: Int,
    onJumpToFloor: (Int) -> Unit,
    modifier: Modifier = Modifier,
    onScrubPreview: ((Int) -> Unit)? = null,
    variant: LindoFloorScrubberVariant = LindoFloorScrubberVariant.BOTH,
    currentDateLabel: String? = null,
    startDateLabel: String? = null,
    endDateLabel: String? = null,
    floorUnitLabel: String = "楼",
    onPillClick: (() -> Unit)? = null,
    showJumpEnds: Boolean = true,
    lightweightFlat: Boolean = false,
    testTag: String? = null,
) {
    val safeTotal = totalFloors.coerceAtLeast(1)
    val safeCurrent = currentFloor.coerceIn(1, safeTotal)
    var scrubFloor by remember(safeTotal) { mutableStateOf<Int?>(null) }
    val displayFloor = scrubFloor ?: safeCurrent
    val isFlat = lightweightFlat || LindoTheme.palette.isLightweight

    Column(
        modifier = modifier.then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier),
        horizontalAlignment = Alignment.End,
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        if (variant == LindoFloorScrubberVariant.RAIL || variant == LindoFloorScrubberVariant.BOTH) {
            ScrubberVerticalRailSection(
                displayFloor = displayFloor,
                totalFloors = safeTotal,
                scrubbing = scrubFloor != null,
                currentDateLabel = currentDateLabel,
                startDateLabel = startDateLabel,
                endDateLabel = endDateLabel,
                onPreview = { floor ->
                    scrubFloor = floor
                    onScrubPreview?.invoke(floor)
                },
                onCommit = { floor ->
                    scrubFloor = null
                    onJumpToFloor(floor)
                },
                onCancel = { scrubFloor = null },
                testTag = testTag,
            )
        }

        if (variant == LindoFloorScrubberVariant.PILL || variant == LindoFloorScrubberVariant.BOTH) {
            FloorJumpCapsule(
                displayFloor = displayFloor,
                totalFloors = safeTotal,
                floorUnitLabel = floorUnitLabel,
                showJumpEnds = showJumpEnds && safeTotal > 1,
                isFlat = isFlat,
                onJumpTop = {
                    scrubFloor = null
                    onJumpToFloor(1)
                },
                onJumpBottom = {
                    scrubFloor = null
                    onJumpToFloor(safeTotal)
                },
                onPillClick = onPillClick ?: { onJumpToFloor(displayFloor) },
                testTag = testTag,
            )
        }
    }
}

@Composable
private fun ScrubberVerticalRailSection(
    displayFloor: Int,
    totalFloors: Int,
    scrubbing: Boolean,
    currentDateLabel: String?,
    startDateLabel: String?,
    endDateLabel: String?,
    onPreview: (Int) -> Unit,
    onCommit: (Int) -> Unit,
    onCancel: () -> Unit,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    val density = LocalDensity.current
    val trackHeight = 172.dp
    val thumbHeight = 22.dp
    var trackHeightPx by remember { mutableFloatStateOf(with(density) { trackHeight.toPx() }) }
    val latestOnPreview by rememberUpdatedState(onPreview)
    val latestOnCommit by rememberUpdatedState(onCommit)
    val latestOnCancel by rememberUpdatedState(onCancel)
    val latestDisplay by rememberUpdatedState(displayFloor)

    val fraction = if (totalFloors <= 1) 0f else (displayFloor - 1).toFloat() / (totalFloors - 1).toFloat()
    val thumbHeightPx = with(density) { thumbHeight.toPx() }
    val usableRangePx = (trackHeightPx - thumbHeightPx).coerceAtLeast(1f)
    val thumbOffsetY = (fraction.coerceIn(0f, 1f) * usableRangePx).roundToInt()
    val filledProgressDp = with(density) { (thumbOffsetY + thumbHeightPx * 0.5f).coerceIn(0f, trackHeightPx).toDp() }

    fun floorAtY(y: Float, heightPx: Float): Int {
        if (totalFloors <= 1) return 1
        val ratio = (y / heightPx.coerceAtLeast(1f)).coerceIn(0f, 1f)
        return (1 + (ratio * (totalFloors - 1)).roundToInt()).coerceIn(1, totalFloors)
    }

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        if (scrubbing) {
            val bubbleShape = if (palette.isLightweight) RectangleShape else CircleShape
            Row(
                modifier = Modifier
                    .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.bubble") else Modifier)
                    .clip(bubbleShape)
                    .background(palette.surface.elevatedSurface)
                    .border(LindoTokens.HairlineWidth, palette.accent.copy(alpha = 0.55f), bubbleShape)
                    .padding(horizontal = 10.dp, vertical = 5.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Text(
                    text = "#$displayFloor / $totalFloors",
                    color = palette.accent,
                    style = TextStyle(fontSize = lindoMetaSp(12f), fontWeight = FontWeight.SemiBold, fontFeatureSettings = "tnum"),
                    maxLines = 1,
                    softWrap = false,
                )
                if (!currentDateLabel.isNullOrBlank()) {
                    Text(
                        text = currentDateLabel,
                        color = palette.surface.inkSecondary,
                        fontSize = lindoMetaSp(11.5f),
                        maxLines = 1,
                        softWrap = false,
                    )
                }
            }
        }

        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            if (!startDateLabel.isNullOrBlank()) {
                Text(text = startDateLabel, color = palette.surface.inkTertiary, fontSize = lindoMetaSp(10.5f), maxLines = 1)
            }

            Box(
                modifier = Modifier
                    .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.track") else Modifier)
                    .sizeIn(minWidth = LindoTokens.MobileMinHitTarget)
                    .height(trackHeight)
                    .onSizeChanged { if (it.height > 0) trackHeightPx = it.height.toFloat() }
                    .semantics {
                        contentDescription = "楼层进度 #$displayFloor / $totalFloors"
                        progressBarRangeInfo = ProgressBarRangeInfo(
                            current = displayFloor.toFloat(),
                            range = 1f..totalFloors.toFloat(),
                            steps = (totalFloors - 2).coerceAtLeast(0),
                        )
                    }
                    .pointerInput(totalFloors) {
                        detectTapGestures { offset ->
                            val target = floorAtY(offset.y, size.height.toFloat())
                            latestOnCommit(target)
                        }
                    }
                    .pointerInput(totalFloors) {
                        var dragFloor = latestDisplay
                        detectVerticalDragGestures(
                            onDragStart = { start ->
                                dragFloor = floorAtY(start.y, size.height.toFloat())
                                latestOnPreview(dragFloor)
                            },
                            onDragEnd = { latestOnCommit(dragFloor) },
                            onDragCancel = { latestOnCancel() },
                            onVerticalDrag = { change, _ ->
                                change.consume()
                                dragFloor = floorAtY(change.position.y, size.height.toFloat())
                                latestOnPreview(dragFloor)
                            },
                        )
                    },
                contentAlignment = Alignment.TopCenter,
            ) {
                val trackShape = if (palette.isLightweight) RectangleShape else CircleShape
                // Background track + filled accent progress segment
                Box(
                    modifier = Modifier
                        .width(4.dp)
                        .height(trackHeight)
                        .clip(trackShape)
                        .background(palette.surface.hairline),
                )
                Box(
                    modifier = Modifier
                        .width(4.dp)
                        .height(filledProgressDp)
                        .clip(trackShape)
                        .background(palette.accent.copy(alpha = 0.85f)),
                )
                // Slim rimmed capsule thumb
                Box(
                    modifier = Modifier
                        .offset { IntOffset(0, thumbOffsetY) }
                        .width(9.dp)
                        .height(thumbHeight)
                        .clip(trackShape)
                        .background(if (scrubbing) palette.accent else palette.surface.inkSecondary)
                        .border(LindoTokens.HairlineWidth, palette.surface.cardSurface, trackShape),
                )
            }

            if (!endDateLabel.isNullOrBlank()) {
                Text(text = endDateLabel, color = palette.surface.inkTertiary, fontSize = lindoMetaSp(10.5f), maxLines = 1)
            }
        }
    }
}

@Composable
private fun FloorJumpCapsule(
    displayFloor: Int,
    totalFloors: Int,
    floorUnitLabel: String,
    showJumpEnds: Boolean,
    isFlat: Boolean,
    onJumpTop: () -> Unit,
    onJumpBottom: () -> Unit,
    onPillClick: () -> Unit,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    val text = "$displayFloor / $totalFloors $floorUnitLabel"
    val segments: @Composable () -> Unit = {
        Row(verticalAlignment = Alignment.CenterVertically) {
            if (showJumpEnds) {
                CapsuleJumpButton(
                    icon = LindoIcons.ChevronUp,
                    contentDescription = "跳转到 1 楼",
                    onClick = onJumpTop,
                    testTag = testTag?.let { "$it.top" },
                )
                CapsuleSegmentHairline()
            }
            Box(
                modifier = Modifier
                    .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.pill") else Modifier)
                    .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                    .clickable(role = Role.Button, onClick = onPillClick)
                    .padding(horizontal = 12.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = text,
                    color = palette.surface.inkPrimary,
                    style = TextStyle(fontSize = lindoMetaSp(12f), fontWeight = FontWeight.Medium, fontFeatureSettings = "tnum"),
                    maxLines = 1,
                    softWrap = false,
                )
            }
            if (showJumpEnds) {
                CapsuleSegmentHairline()
                CapsuleJumpButton(
                    icon = LindoIcons.ChevronDown,
                    contentDescription = "跳转到 $totalFloors 楼",
                    onClick = onJumpBottom,
                    testTag = testTag?.let { "$it.bottom" },
                )
            }
        }
    }

    if (isFlat) {
        val shape = palette.shape(LindoRadiusToken.XS)
        Box(
            modifier = Modifier
                .clip(shape)
                .background(palette.surface.elevatedSurface)
                .border(LindoTokens.HairlineWidth, palette.surface.hairline, shape),
        ) {
            segments()
        }
    } else {
        LindoFloatingGlassBar(compactPadding = true) {
            segments()
        }
    }
}

@Composable
private fun CapsuleJumpButton(
    icon: ImageVector,
    contentDescription: String,
    onClick: () -> Unit,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    Box(
        modifier = Modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
            .clickable(role = Role.Button, onClick = onClick)
            .semantics { this.contentDescription = contentDescription },
        contentAlignment = Alignment.Center,
    ) {
        LindoIcon(imageVector = icon, contentDescription = null, size = 15.dp, tint = palette.surface.inkSecondary)
    }
}

@Composable
private fun CapsuleSegmentHairline() {
    Box(
        modifier = Modifier
            .width(LindoTokens.HairlineWidth)
            .height(18.dp)
            .background(LindoTheme.palette.surface.hairline),
    )
}
