package do_.linux.lindoui.layout

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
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
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Velocity
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.primitives.LindoSpinner
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoTokens

/**
 * Gesture-coordinated pull-to-refresh container (`LD-PULL-REFRESH`):
 * - Uses `NestedScrollConnection` with dead-zone (`deadZonePx`) and release threshold (`thresholdPx`)
 * - Triggers `onRefresh()` only when released past threshold while `enabled && !refreshing`
 * - Zero permanent `transform` / `offset` on content when idle
 * - Exposes `newItemsPillSlot` directly compatible with `LindoNewItemsPill`
 */
@Composable
fun LindoPullRefreshContainer(
    refreshing: Boolean,
    onRefresh: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    deadZonePx: Float = 16f,
    thresholdPx: Float = 64f,
    pullLabel: String = "下拉刷新",
    releaseLabel: String = "松开刷新",
    refreshingLabel: String = "正在刷新…",
    newItemsPillSlot: (@Composable () -> Unit)? = null,
    testTag: String? = null,
    content: @Composable BoxScope.() -> Unit,
) {
    val palette = LindoTheme.palette
    val safeDeadZone = deadZonePx.coerceAtLeast(0f)
    val safeThreshold = thresholdPx.coerceAtLeast(safeDeadZone + 1f)
    val maxPullPx = safeThreshold * 1.6f

    var pullDistancePx by remember { mutableFloatStateOf(0f) }

    val latestRefreshing by rememberUpdatedState(refreshing)
    val latestEnabled by rememberUpdatedState(enabled)
    val latestOnRefresh by rememberUpdatedState(onRefresh)
    val latestThreshold by rememberUpdatedState(safeThreshold)
    val latestMaxPull by rememberUpdatedState(maxPullPx)

    LaunchedEffect(enabled, refreshing) {
        if (!enabled || !refreshing) {
            pullDistancePx = 0f
        }
    }

    val connection = remember {
        object : NestedScrollConnection {
            override fun onPreScroll(available: Offset, source: NestedScrollSource): Offset {
                if (!latestEnabled || latestRefreshing) return Offset.Zero
                if (source == NestedScrollSource.UserInput && available.y < 0f && pullDistancePx > 0f) {
                    val consumed = available.y.coerceAtLeast(-pullDistancePx)
                    pullDistancePx = (pullDistancePx + consumed).coerceAtLeast(0f)
                    return Offset(0f, consumed)
                }
                return Offset.Zero
            }

            override fun onPostScroll(consumed: Offset, available: Offset, source: NestedScrollSource): Offset {
                if (!latestEnabled || latestRefreshing) return Offset.Zero
                if (source == NestedScrollSource.UserInput && available.y > 0f) {
                    val damped = available.y * 0.5f
                    pullDistancePx = (pullDistancePx + damped).coerceIn(0f, latestMaxPull)
                    return Offset(0f, available.y)
                }
                return Offset.Zero
            }

            override suspend fun onPreFling(available: Velocity): Velocity {
                if (pullDistancePx > 0f) {
                    val shouldTrigger = latestEnabled && !latestRefreshing && pullDistancePx >= latestThreshold
                    pullDistancePx = 0f
                    if (shouldTrigger) latestOnRefresh()
                }
                return Velocity.Zero
            }

            override suspend fun onPostFling(consumed: Velocity, available: Velocity): Velocity {
                if (pullDistancePx > 0f) {
                    val shouldTrigger = latestEnabled && !latestRefreshing && pullDistancePx >= latestThreshold
                    pullDistancePx = 0f
                    if (shouldTrigger) latestOnRefresh()
                }
                return Velocity.Zero
            }
        }
    }

    val showIndicator = refreshing || (enabled && pullDistancePx > safeDeadZone)
    val readyToRelease = !refreshing && pullDistancePx >= safeThreshold
    val indicatorLabel = when {
        refreshing -> refreshingLabel
        readyToRelease -> releaseLabel
        else -> pullLabel
    }

    Box(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .nestedScroll(connection),
    ) {
        content()

        if (showIndicator || newItemsPillSlot != null) {
            Column(
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .fillMaxWidth()
                    .padding(top = 8.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                if (showIndicator) {
                    PullRefreshStatusPill(
                        refreshing = refreshing,
                        readyToRelease = readyToRelease,
                        label = indicatorLabel,
                        isLightweight = palette.isLightweight,
                        testTag = testTag?.let { "$it.indicator" },
                    )
                }
                if (newItemsPillSlot != null) {
                    Box(contentAlignment = Alignment.Center) {
                        newItemsPillSlot()
                    }
                }
            }
        }
    }
}

@Composable
private fun PullRefreshStatusPill(
    refreshing: Boolean,
    readyToRelease: Boolean,
    label: String,
    isLightweight: Boolean,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    val pillShape = if (isLightweight) RectangleShape else CircleShape
    Row(
        modifier = Modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .clip(pillShape)
            .background(palette.surface.elevatedSurface)
            .border(LindoTokens.HairlineWidth, palette.surface.hairline, pillShape)
            .padding(horizontal = 12.dp, vertical = 6.dp)
            .semantics { liveRegion = LiveRegionMode.Polite },
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        if (refreshing) {
            LindoSpinner(size = 13.dp, color = palette.accent, label = label)
        } else {
            LindoIcon(
                imageVector = if (readyToRelease) LindoIcons.ChevronUp else LindoIcons.Refresh,
                size = 13.dp,
                tint = if (readyToRelease) palette.accent else palette.surface.inkSecondary,
            )
        }
        Text(
            text = label,
            color = if (refreshing || readyToRelease) palette.surface.inkPrimary else palette.surface.inkSecondary,
            fontSize = lindoMetaSp(12f),
            fontWeight = FontWeight.Medium,
            maxLines = 1,
        )
    }
}
