package do_.linux.lindoui.layout

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoChromeSp
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.primitives.LindoBadge
import do_.linux.lindoui.primitives.LindoBadgeTone
import do_.linux.lindoui.tokens.LindoTokens

enum class LindoTabBadgeStyle { TEXT, PILL }

@Immutable
data class LindoTabItem<T>(
    val value: T,
    val label: String,
    val icon: ImageVector? = null,
    val badge: String? = null,
    val iconOnly: Boolean = false,
    val enabled: Boolean = true,
)

/**
 * Editorial channel tabs (`LD-TABS`) with `leading`/`trailing` slots, `ariaLabel`, stable `reserveBadgeWidth`,
 * `badgeStyle` (`TEXT` / `PILL`), icon-only mode, custom `tabContent`, and subtle overflow edge fade masks.
 */
@Composable
fun <T> LindoTabs(
    items: List<LindoTabItem<T>>,
    selected: T,
    onSelect: (T) -> Unit,
    modifier: Modifier = Modifier,
    leading: (@Composable () -> Unit)? = null,
    trailing: (@Composable () -> Unit)? = null,
    ariaLabel: String = "频道切换",
    badgeStyle: LindoTabBadgeStyle = LindoTabBadgeStyle.TEXT,
    reserveBadgeWidth: Boolean = false,
    showOverflowFade: Boolean = true,
    iconOnly: Boolean = false,
    tabContent: (@Composable (item: LindoTabItem<T>, active: Boolean) -> Unit)? = null,
    showDivider: Boolean = true,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val scrollState = rememberScrollState()
    val fadeBg = palette.surface.canvas

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth()
            .semantics { contentDescription = ariaLabel },
    ) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            if (leading != null) leading()
            Box(
                modifier = Modifier
                    .weight(1f)
                    .then(
                        if (showOverflowFade) {
                            Modifier.drawWithContent {
                                drawContent()
                                val fadeWidth = 18.dp.toPx().coerceAtMost(size.width * 0.25f)
                                if (scrollState.canScrollBackward && fadeWidth > 0f) {
                                    drawRect(
                                        brush = Brush.horizontalGradient(
                                            colors = listOf(fadeBg, fadeBg.copy(alpha = 0f)),
                                            startX = 0f,
                                            endX = fadeWidth,
                                        ),
                                        topLeft = Offset.Zero,
                                        size = Size(fadeWidth, size.height),
                                    )
                                }
                                if (scrollState.canScrollForward && fadeWidth > 0f) {
                                    drawRect(
                                        brush = Brush.horizontalGradient(
                                            colors = listOf(fadeBg.copy(alpha = 0f), fadeBg),
                                            startX = size.width - fadeWidth,
                                            endX = size.width,
                                        ),
                                        topLeft = Offset(size.width - fadeWidth, 0f),
                                        size = Size(fadeWidth, size.height),
                                    )
                                }
                            }
                        } else {
                            Modifier
                        },
                    ),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth().horizontalScroll(scrollState),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    items.forEach { item ->
                        TabCellItem(
                            item = item,
                            active = item.value == selected,
                            badgeStyle = badgeStyle,
                            reserveBadgeWidth = reserveBadgeWidth,
                            iconOnly = iconOnly || item.iconOnly,
                            tabContent = tabContent,
                            onClick = { onSelect(item.value) },
                        )
                    }
                }
            }
            if (trailing != null) trailing()
        }
        if (showDivider) LindoDivider(soft = true)
    }
}

@Composable
private fun <T> TabCellItem(
    item: LindoTabItem<T>,
    active: Boolean,
    badgeStyle: LindoTabBadgeStyle,
    reserveBadgeWidth: Boolean,
    iconOnly: Boolean,
    tabContent: (@Composable (item: LindoTabItem<T>, active: Boolean) -> Unit)?,
    onClick: () -> Unit,
) {
    val palette = LindoTheme.palette
    Column(
        modifier = Modifier
            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
            .clickable(enabled = item.enabled, role = Role.Tab, onClick = onClick)
            .alpha(if (item.enabled) 1f else 0.45f)
            .semantics {
                this.selected = active
                if (iconOnly) contentDescription = item.label
            }
            .padding(horizontal = if (iconOnly) 6.dp else 10.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.SpaceBetween,
    ) {
        if (tabContent != null) {
            Box(modifier = Modifier.padding(top = 10.dp, bottom = 8.dp), contentAlignment = Alignment.Center) {
                tabContent(item, active)
            }
        } else {
            Row(
                modifier = Modifier.padding(top = 10.dp, bottom = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(5.dp),
            ) {
                if (item.icon != null) {
                    LindoIcon(
                        imageVector = item.icon,
                        contentDescription = null,
                        size = if (iconOnly) 18.dp else 14.dp,
                        tint = if (active) palette.surface.inkPrimary else palette.surface.inkSecondary,
                    )
                }
                if (!iconOnly) {
                    Text(
                        text = item.label,
                        color = if (active) palette.surface.inkPrimary else palette.surface.inkSecondary,
                        fontSize = lindoChromeSp(14f),
                        fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                        maxLines = 1,
                    )
                }
                if (!item.badge.isNullOrEmpty() || reserveBadgeWidth) {
                    Box(
                        modifier = if (reserveBadgeWidth) Modifier.widthIn(min = 22.dp) else Modifier,
                        contentAlignment = Alignment.Center,
                    ) {
                        if (!item.badge.isNullOrEmpty()) {
                            if (badgeStyle == LindoTabBadgeStyle.PILL) {
                                LindoBadge(
                                    tone = if (active) LindoBadgeTone.ACCENT else LindoBadgeTone.NEUTRAL,
                                    text = item.badge,
                                )
                            } else {
                                Text(
                                    text = item.badge,
                                    color = if (active) palette.accent else palette.surface.inkTertiary,
                                    fontSize = lindoMetaSp(11.5f),
                                )
                            }
                        }
                    }
                }
            }
        }
        Box(
            modifier = Modifier
                .width(20.dp)
                .height(2.dp)
                .clip(RoundedCornerShape(topStart = 2.dp, topEnd = 2.dp))
                .background(if (active) palette.accent else Color.Transparent),
        )
    }
}

/**
 * Responsive master-detail split pane (`LD-SPLIT`) for foldables / tablets / wide screens:
 * Supports optional draggable `28.dp` resize sash (double-tap resets to `defaultListWidth`) and collapsible rail/list panes.
 */
@Composable
fun LindoSplitPane(
    list: @Composable () -> Unit,
    modifier: Modifier = Modifier,
    rail: (@Composable () -> Unit)? = null,
    detail: (@Composable () -> Unit)? = null,
    listWidth: Dp = 340.dp,
    resizable: Boolean = false,
    minListWidth: Dp = 260.dp,
    maxListWidth: Dp = 520.dp,
    defaultListWidth: Dp = 340.dp,
    onListWidthChange: ((Dp) -> Unit)? = null,
    railCollapsed: Boolean = false,
    onRailCollapsedChange: ((Boolean) -> Unit)? = null,
    listCollapsed: Boolean = false,
    onListCollapsedChange: ((Boolean) -> Unit)? = null,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val density = LocalDensity.current
    var liveListWidth by remember(listWidth) { mutableStateOf(listWidth.coerceIn(minListWidth, maxListWidth)) }
    val latestOnWidthChange by rememberUpdatedState(onListWidthChange)
    val latestMin by rememberUpdatedState(minListWidth)
    val latestMax by rememberUpdatedState(maxListWidth)
    val latestDefault by rememberUpdatedState(defaultListWidth)

    // Keep unused collapse callbacks referenced safely for controlled toggle consumers
    val showList = detail == null || !listCollapsed
    @Suppress("UNUSED_VARIABLE")
    val railToggleHook = onRailCollapsedChange
    @Suppress("UNUSED_VARIABLE")
    val listToggleHook = onListCollapsedChange

    Row(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth()
            .background(palette.surface.canvas),
    ) {
        if (!railCollapsed && rail != null) {
            Box(modifier = Modifier.fillMaxHeight().background(palette.surface.navBarSurface)) {
                rail()
            }
            LindoDivider(vertical = true)
        }
        if (showList) {
            Box(
                modifier = Modifier
                    .then(if (detail != null) Modifier.width(liveListWidth) else Modifier.weight(1f))
                    .fillMaxHeight()
                    .background(palette.surface.feedSurface),
            ) {
                list()
            }
        }
        if (detail != null) {
            if (showList) {
                if (resizable) {
                    SplitResizeSash(
                        testTag = testTag?.let { "$it.sash" },
                        onDragDeltaPx = { deltaPx ->
                            val deltaDp = with(density) { deltaPx.toDp() }
                            val next = (liveListWidth + deltaDp).coerceIn(latestMin, latestMax)
                            if (next != liveListWidth) {
                                liveListWidth = next
                                latestOnWidthChange?.invoke(next)
                            }
                        },
                        onReset = {
                            val resetWidth = latestDefault.coerceIn(latestMin, latestMax)
                            liveListWidth = resetWidth
                            latestOnWidthChange?.invoke(resetWidth)
                        },
                    )
                } else {
                    LindoDivider(vertical = true)
                }
            }
            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxHeight()
                    .background(palette.surface.canvas),
            ) {
                detail()
            }
        }
    }
}

@Composable
private fun SplitResizeSash(
    testTag: String?,
    onDragDeltaPx: (Float) -> Unit,
    onReset: () -> Unit,
) {
    val latestOnDrag by rememberUpdatedState(onDragDeltaPx)
    val latestOnReset by rememberUpdatedState(onReset)
    Box(
        modifier = Modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .width(28.dp)
            .fillMaxHeight()
            .semantics { contentDescription = "拖拽调整分栏宽度，双击重置" }
            .pointerInput(Unit) {
                detectTapGestures(onDoubleTap = { latestOnReset() })
            }
            .pointerInput(Unit) {
                detectHorizontalDragGestures { change, dragAmount ->
                    change.consume()
                    latestOnDrag(dragAmount)
                }
            },
        contentAlignment = Alignment.Center,
    ) {
        LindoDivider(vertical = true)
    }
}

/**
 * STRICT GLASS ALLOWLIST CARRIER (`LD-GLASS-BAR`):
 * ONLY for floating mobile bottom navigation, floating reader quick-nav pill, or floating refresh/scroll-top ball.
 * Automatically renders solid elevatedSurface + `RectangleShape` in lightweight mode or solid when `reduceMotion = true`.
 * Set `compactPadding = true` for circular FABs or custom-padded capsules.
 */
@Composable
fun LindoFloatingGlassBar(
    modifier: Modifier = Modifier,
    compactPadding: Boolean = false,
    content: @Composable RowScope.() -> Unit,
) {
    val palette = LindoTheme.palette
    val reduceMotion = LindoTheme.reduceMotion
    val bgAlpha = if (palette.isLightweight || reduceMotion) 1f else 0.88f
    val barShape = if (palette.isLightweight) RectangleShape else CircleShape
    Row(
        modifier = modifier
            .clip(barShape)
            .background(palette.surface.elevatedSurface.copy(alpha = bgAlpha))
            .border(LindoTokens.HairlineWidth, palette.surface.hairline, barShape)
            .then(
                if (compactPadding) Modifier
                else Modifier.padding(horizontal = 8.dp, vertical = 4.dp),
            ),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = if (compactPadding) Arrangement.Center else Arrangement.spacedBy(4.dp),
        content = content,
    )
}
