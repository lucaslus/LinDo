package do_.linux.lindoui.layout

import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoTokens

@Immutable
data class LindoBottomNavItem(
    val key: String,
    val label: String,
    val icon: ImageVector? = null,
    val iconName: String? = null,
    val selectedIcon: ImageVector? = null,
    val selectedIconName: String? = null,
    val badgeCount: Int = 0,
    val badgeDot: Boolean = false,
    val disabled: Boolean = false,
)

@Immutable
data class LindoBottomNavCenterAction(
    val label: String,
    val icon: ImageVector = LindoIcons.Plus,
    val iconName: String? = null,
    val onAction: () -> Unit,
)

/**
 * Unified mobile bottom navigation bar (`LD-BOTTOM-NAV`):
 * - Floating glass capsule (`maxWidth = 432.dp`, `24.dp` outer margin) composing `LindoFloatingGlassBar`
 * - Shared spring sliding translucent selection pill across slots (instant when `reduceMotion = true`)
 * - Center action follows Lindo's `去底色块` style: pure `22.dp` `accent` icon + bold `10.5sp` `accent` label
 * - Unified crimson `unreadDot` count pill (`15.dp`, `9sp` bold `OnDarkInk`) & `7.dp` `accent` dot
 * - Degrades cleanly in lightweight mode to docked full-width flat bar on `canvas` + top hairline (`RectangleShape`)
 */
@Composable
fun LindoBottomNavBar(
    items: List<LindoBottomNavItem>,
    activeKey: String,
    onSelect: (String) -> Unit,
    modifier: Modifier = Modifier,
    centerAction: LindoBottomNavCenterAction? = null,
    lightweightFlat: Boolean = false,
    ariaLabel: String = "主导航",
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val visibleItems = items.take(5)
    if (visibleItems.isEmpty() && centerAction == null) return
    val isFlat = lightweightFlat || palette.isLightweight
    val splitIndex = visibleItems.size / 2
    val leadingItems = if (centerAction != null) visibleItems.take(splitIndex) else visibleItems
    val trailingItems = if (centerAction != null) visibleItems.drop(splitIndex) else emptyList()

    val totalSlots = leadingItems.size + (if (centerAction != null) 1 else 0) + trailingItems.size
    val activeSlotIndex = computeActiveSlotIndex(
        leadingItems = leadingItems,
        trailingItems = trailingItems,
        hasCenterAction = centerAction != null,
        activeKey = activeKey,
    )

    val rootMod = modifier
        .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
        .fillMaxWidth()
        .semantics { contentDescription = ariaLabel }

    if (isFlat) {
        Column(modifier = rootMod.background(palette.surface.canvas)) {
            LindoDivider()
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 4.dp, vertical = 4.dp)
                    .selectableGroup(),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                BottomNavSlots(
                    leadingItems = leadingItems,
                    trailingItems = trailingItems,
                    centerAction = centerAction,
                    activeKey = activeKey,
                    isFlat = true,
                    onSelect = onSelect,
                )
            }
        }
        return
    }

    Box(
        modifier = rootMod.padding(horizontal = 24.dp, vertical = 8.dp),
        contentAlignment = Alignment.Center,
    ) {
        LindoFloatingGlassBar(
            modifier = Modifier
                .widthIn(max = 432.dp)
                .fillMaxWidth(),
            compactPadding = true,
        ) {
            FloatingBottomNavCapsuleBody(
                leadingItems = leadingItems,
                trailingItems = trailingItems,
                centerAction = centerAction,
                activeKey = activeKey,
                totalSlots = totalSlots,
                activeSlotIndex = activeSlotIndex,
                onSelect = onSelect,
            )
        }
    }
}

private fun computeActiveSlotIndex(
    leadingItems: List<LindoBottomNavItem>,
    trailingItems: List<LindoBottomNavItem>,
    hasCenterAction: Boolean,
    activeKey: String,
): Int {
    val leadIdx = leadingItems.indexOfFirst { it.key == activeKey }
    if (leadIdx >= 0) return leadIdx
    val trailIdx = trailingItems.indexOfFirst { it.key == activeKey }
    if (trailIdx >= 0) return leadingItems.size + (if (hasCenterAction) 1 else 0) + trailIdx
    return -1
}

@Composable
private fun FloatingBottomNavCapsuleBody(
    leadingItems: List<LindoBottomNavItem>,
    trailingItems: List<LindoBottomNavItem>,
    centerAction: LindoBottomNavCenterAction?,
    activeKey: String,
    totalSlots: Int,
    activeSlotIndex: Int,
    onSelect: (String) -> Unit,
) {
    val palette = LindoTheme.palette
    val reduceMotion = LindoTheme.reduceMotion

    BoxWithConstraints(
        modifier = Modifier
            .fillMaxWidth()
            .padding(4.dp),
    ) {
        val slotWidth = if (totalSlots > 0) maxWidth / totalSlots else 0.dp
        if (activeSlotIndex >= 0 && slotWidth > 0.dp) {
            val pillOffsetX by animateDpAsState(
                targetValue = slotWidth * activeSlotIndex,
                animationSpec = if (reduceMotion) snap() else spring(dampingRatio = 0.82f, stiffness = 420f),
                label = "lindoBottomNavSlideX",
            )
            val pillBrush = if (palette.isDark) {
                Brush.verticalGradient(
                    colors = listOf(
                        palette.accent.copy(alpha = 0.10f),
                        palette.accent.copy(alpha = 0.045f),
                    ),
                )
            } else {
                Brush.verticalGradient(
                    colors = listOf(
                        palette.activeChipBg.copy(alpha = 0.85f),
                        palette.activeChipBg.copy(alpha = 0.50f),
                    ),
                )
            }
            Box(
                modifier = Modifier
                    .offset(x = pillOffsetX)
                    .width(slotWidth)
                    .height(48.dp)
                    .clip(CircleShape)
                    .background(pillBrush)
                    .border(0.6.dp, palette.surface.hairline, CircleShape),
            )
        }

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .selectableGroup(),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            BottomNavSlots(
                leadingItems = leadingItems,
                trailingItems = trailingItems,
                centerAction = centerAction,
                activeKey = activeKey,
                isFlat = false,
                onSelect = onSelect,
            )
        }
    }
}

@Composable
private fun RowScope.BottomNavSlots(
    leadingItems: List<LindoBottomNavItem>,
    trailingItems: List<LindoBottomNavItem>,
    centerAction: LindoBottomNavCenterAction?,
    activeKey: String,
    isFlat: Boolean,
    onSelect: (String) -> Unit,
) {
    leadingItems.forEach { item ->
        BottomNavTabSlot(
            item = item,
            selected = item.key == activeKey,
            isFlat = isFlat,
            onClick = { onSelect(item.key) },
        )
    }
    if (centerAction != null) {
        BottomNavCenterSlot(action = centerAction, isFlat = isFlat)
    }
    trailingItems.forEach { item ->
        BottomNavTabSlot(
            item = item,
            selected = item.key == activeKey,
            isFlat = isFlat,
            onClick = { onSelect(item.key) },
        )
    }
}

@Composable
private fun RowScope.BottomNavTabSlot(
    item: LindoBottomNavItem,
    selected: Boolean,
    isFlat: Boolean,
    onClick: () -> Unit,
) {
    val palette = LindoTheme.palette
    val pillShape = if (isFlat) RectangleShape else CircleShape
    val tint = if (selected) palette.accent else palette.surface.inkSecondary
    val a11yLabel = when {
        item.badgeCount > 0 -> "${item.label}，${item.badgeCount} 条未读"
        item.badgeDot -> "${item.label}，有未读"
        else -> item.label
    }

    Column(
        modifier = Modifier
            .weight(1f)
            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = 48.dp)
            .clip(pillShape)
            .selectable(
                selected = selected,
                enabled = !item.disabled,
                role = Role.Tab,
                onClick = onClick,
            )
            .alpha(if (item.disabled) 0.45f else 1f)
            .semantics(mergeDescendants = true) { contentDescription = a11yLabel }
            .padding(horizontal = 4.dp, vertical = 4.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(2.dp, Alignment.CenterVertically),
    ) {
        Box(
            modifier = Modifier.size(width = 34.dp, height = 26.dp),
            contentAlignment = Alignment.Center,
        ) {
            BottomNavIcon(item = item, selected = selected, tint = tint)
            if (item.badgeCount > 0) {
                Box(
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .offset(x = 6.dp, y = (-3).dp),
                ) {
                    NavCrimsonUnreadPill(count = item.badgeCount)
                }
            } else if (item.badgeDot) {
                Box(
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .offset(x = 2.dp, y = (-1).dp)
                        .size(7.dp)
                        .clip(CircleShape)
                        .background(palette.accent),
                )
            }
        }
        Text(
            text = item.label,
            color = tint,
            fontSize = lindoMetaSp(10.5f),
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
private fun BottomNavIcon(
    item: LindoBottomNavItem,
    selected: Boolean,
    tint: Color,
) {
    val vector = if (selected) item.selectedIcon ?: item.icon else item.icon
    val name = if (selected) item.selectedIconName ?: item.iconName else item.iconName
    when {
        vector != null -> LindoIcon(imageVector = vector, contentDescription = null, size = 20.dp, tint = tint)
        !name.isNullOrBlank() -> LindoIcon(name = name, contentDescription = null, size = 20.dp, tint = tint)
        else -> LindoIcon(imageVector = LindoIcons.Home, contentDescription = null, size = 20.dp, tint = tint)
    }
}

@Composable
private fun RowScope.BottomNavCenterSlot(
    action: LindoBottomNavCenterAction,
    isFlat: Boolean,
) {
    val palette = LindoTheme.palette
    val slotShape = if (isFlat) RectangleShape else CircleShape
    Column(
        modifier = Modifier
            .weight(1f)
            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = 48.dp)
            .clip(slotShape)
            .clickable(role = Role.Button, onClick = action.onAction)
            .semantics(mergeDescendants = true) { contentDescription = action.label }
            .padding(horizontal = 4.dp, vertical = 4.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(2.dp, Alignment.CenterVertically),
    ) {
        Box(
            modifier = Modifier.size(width = 34.dp, height = 26.dp),
            contentAlignment = Alignment.Center,
        ) {
            if (!action.iconName.isNullOrBlank()) {
                LindoIcon(name = action.iconName, contentDescription = null, size = 22.dp, tint = palette.accent)
            } else {
                LindoIcon(imageVector = action.icon, contentDescription = null, size = 22.dp, tint = palette.accent)
            }
        }
        Text(
            text = action.label,
            color = palette.accent,
            fontSize = lindoMetaSp(10.5f),
            fontWeight = FontWeight.Bold,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}
