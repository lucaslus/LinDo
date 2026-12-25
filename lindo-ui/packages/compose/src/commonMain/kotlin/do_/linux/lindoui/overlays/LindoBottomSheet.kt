package do_.linux.lindoui.overlays

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.Velocity
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoIconButton
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoTokens
import kotlin.math.roundToInt

/**
 * Adaptive-height bottom sheet (`LD-SHEET`):
 * - Top corners `md(14.dp)` / lightweight `0.dp`, crisp solid `elevatedSurface` (zero Material 28.dp bloat, zero backdrop blur)
 * - Supports downward swipe-to-dismiss on drag handle/header AND coordinated `NestedScrollConnection` with density-normalized fling threshold
 * - Set `scrollableContent = false` when hosting `LazyColumn` / `LazyVerticalGrid` to avoid nested infinite-height scroll crashes
 * - Preserves close button even when `title` is omitted unless `hideCloseButton = true`
 */
@Composable
fun LindoBottomSheet(
    open: Boolean,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
    title: String? = null,
    subtitle: String? = null,
    showHandle: Boolean = true,
    hideCloseButton: Boolean = false,
    scrollableContent: Boolean = true,
    maxWidth: Dp = 560.dp,
    testTag: String? = null,
    headerActions: (@Composable RowScope.() -> Unit)? = null,
    footer: (@Composable RowScope.() -> Unit)? = null,
    content: @Composable () -> Unit,
) {
    if (!open) return
    val palette = LindoTheme.palette
    val density = LocalDensity.current
    val dismissThresholdPx = with(density) { 96.dp.toPx() }
    val dismissVelocityPxPerSec = with(density) { 420.dp.toPx() }
    var dragOffsetPx by remember(open) { mutableFloatStateOf(0f) }

    val sheetShape = if (palette.isLightweight) RectangleShape else RoundedCornerShape(topStart = 14.dp, topEnd = 14.dp)
    val hasHeaderMeta = !title.isNullOrEmpty() || !subtitle.isNullOrEmpty() || headerActions != null
    val hasHeader = hasHeaderMeta || !hideCloseButton

    val currentOnDismiss by rememberUpdatedState(onDismiss)

    val settleOrDismiss: (Float) -> Unit = { velocityPx ->
        if (dragOffsetPx >= dismissThresholdPx || velocityPx > dismissVelocityPxPerSec) {
            dragOffsetPx = 0f
            currentOnDismiss()
        } else {
            dragOffsetPx = 0f
        }
    }

    val dragModifier = Modifier.draggable(
        orientation = Orientation.Vertical,
        state = rememberDraggableState { delta ->
            dragOffsetPx = (dragOffsetPx + delta).coerceAtLeast(0f)
        },
        onDragStopped = { velocity -> settleOrDismiss(velocity) },
    )

    // Coordinates drag-to-dismiss cleanly with inner Scroll / LazyColumn content at overscroll boundaries.
    val sheetNestedScroll = remember(dismissThresholdPx, dismissVelocityPxPerSec) {
        object : NestedScrollConnection {
            override fun onPreScroll(available: Offset, source: NestedScrollSource): Offset {
                if (source == NestedScrollSource.UserInput && available.y < 0f && dragOffsetPx > 0f) {
                    val consumed = available.y.coerceAtLeast(-dragOffsetPx)
                    dragOffsetPx = (dragOffsetPx + consumed).coerceAtLeast(0f)
                    return Offset(0f, consumed)
                }
                return Offset.Zero
            }

            override fun onPostScroll(consumed: Offset, available: Offset, source: NestedScrollSource): Offset {
                if (source == NestedScrollSource.UserInput && available.y > 0f) {
                    dragOffsetPx = (dragOffsetPx + available.y).coerceAtLeast(0f)
                    return Offset(0f, available.y)
                }
                return Offset.Zero
            }

            override suspend fun onPreFling(available: Velocity): Velocity {
                if (dragOffsetPx > 0f && available.y > 0f) {
                    settleOrDismiss(available.y)
                    return available
                }
                if (dragOffsetPx > 0f) {
                    dragOffsetPx = 0f
                }
                return Velocity.Zero
            }

            override suspend fun onPostFling(consumed: Velocity, available: Velocity): Velocity {
                if (dragOffsetPx > 0f) {
                    settleOrDismiss(available.y)
                }
                return Velocity.Zero
            }
        }
    }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false),
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(palette.semantic.scrimSheet)
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = onDismiss,
                ),
            contentAlignment = Alignment.BottomCenter,
        ) {
            Column(
                modifier = modifier
                    .then(if (testTag != null) Modifier.testTag(testTag) else Modifier)
                    .nestedScroll(sheetNestedScroll)
                    .offset { IntOffset(0, dragOffsetPx.roundToInt()) }
                    .widthIn(max = maxWidth)
                    .fillMaxWidth()
                    .heightIn(max = 620.dp)
                    .clip(sheetShape)
                    .background(palette.surface.elevatedSurface)
                    .border(LindoTokens.HairlineWidth, palette.surface.hairline, sheetShape)
                    .clickable(
                        interactionSource = remember { MutableInteractionSource() },
                        indication = null,
                        onClick = {},
                    ),
            ) {
                if (showHandle) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .then(dragModifier)
                            .padding(top = 10.dp, bottom = 6.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Box(
                            modifier = Modifier
                                .width(32.dp)
                                .height(3.5.dp)
                                .clip(CircleShape)
                                .background(palette.surface.hairline),
                        )
                    }
                }
                if (hasHeader) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .then(dragModifier)
                            .padding(start = 16.dp, end = 6.dp, top = 4.dp, bottom = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            if (!title.isNullOrEmpty()) {
                                Text(
                                    text = title,
                                    color = palette.surface.inkPrimary,
                                    fontSize = lindoReadingSp(17f),
                                    fontWeight = FontWeight.SemiBold,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                            if (!subtitle.isNullOrEmpty()) {
                                Text(
                                    text = subtitle,
                                    color = palette.surface.inkTertiary,
                                    fontSize = lindoMetaSp(12f),
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                        }
                        headerActions?.invoke(this)
                        if (!hideCloseButton) {
                            LindoIconButton(
                                icon = LindoIcons.Close,
                                contentDescription = "关闭抽屉",
                                size = LindoButtonSize.SM,
                                onClick = onDismiss,
                            )
                        }
                    }
                    if (hasHeaderMeta) {
                        LindoDivider(soft = true)
                    }
                }
                Box(
                    modifier = Modifier
                        .weight(1f, fill = false)
                        .fillMaxWidth()
                        .then(if (scrollableContent) Modifier.verticalScroll(rememberScrollState()) else Modifier),
                ) {
                    content()
                }
                if (footer != null) {
                    LindoDivider(soft = true)
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 16.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.End),
                        content = footer,
                    )
                }
            }
        }
    }
}
