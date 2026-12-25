package do_.linux.lindoui.layout

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoChromeSp
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoIconButton
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

enum class LindoSideRailLayout { RAIL, SIDEBAR }

@Immutable
data class LindoSideRailItem(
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
data class LindoSideRailPrimaryAction(
    val label: String,
    val icon: ImageVector = LindoIcons.Plus,
    val onClick: () -> Unit,
    val testTag: String? = null,
)

/**
 * Desktop / tablet vertical navigation rail (`LD-SIDE-RAIL`):
 * - Default `RAIL` mode matches Lindo Desktop's `72.dp` stacked vertical icon+label rail with flush left-edge
 *   `3×22.dp` glowing accent bar, `54×46.dp` warm `9%` accent tile, crimson `unreadDot` count pill, and optional
 *   circular `36×36.dp` `primaryAction` publish button
 * - Opt-in `SIDEBAR` mode provides a `188.dp` expanded / `64.dp` collapsed horizontal sidebar
 */
@Composable
fun LindoSideRail(
    items: List<LindoSideRailItem>,
    activeKey: String,
    onSelect: (String) -> Unit,
    modifier: Modifier = Modifier,
    layout: LindoSideRailLayout = LindoSideRailLayout.RAIL,
    primaryAction: LindoSideRailPrimaryAction? = null,
    collapsed: Boolean = false,
    onToggleCollapse: (() -> Unit)? = null,
    header: (@Composable () -> Unit)? = null,
    footer: (@Composable () -> Unit)? = null,
    flyoutOpen: Boolean = false,
    flyoutContent: (@Composable () -> Unit)? = null,
    onCloseFlyout: (() -> Unit)? = null,
    ariaLabel: String = "主侧栏",
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val isRail = layout == LindoSideRailLayout.RAIL
    val railWidth = when {
        isRail -> 72.dp
        collapsed -> 64.dp
        else -> 188.dp
    }

    Row(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .semantics { contentDescription = ariaLabel },
    ) {
        Column(
            modifier = Modifier
                .width(railWidth)
                .fillMaxHeight()
                .background(palette.surface.navBarSurface)
                .padding(horizontal = if (isRail) 0.dp else 8.dp, vertical = 10.dp),
            horizontalAlignment = if (isRail || collapsed) Alignment.CenterHorizontally else Alignment.Start,
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            SideRailHeaderSection(
                isRail = isRail,
                collapsed = collapsed,
                header = header,
                onToggleCollapse = onToggleCollapse,
                testTag = testTag,
            )

            Column(
                modifier = Modifier
                    .weight(1f, fill = true)
                    .fillMaxWidth()
                    .verticalScroll(rememberScrollState())
                    .selectableGroup(),
                verticalArrangement = Arrangement.spacedBy(if (isRail) 4.dp else 2.dp),
                horizontalAlignment = if (isRail || collapsed) Alignment.CenterHorizontally else Alignment.Start,
            ) {
                items.forEach { item ->
                    if (isRail) {
                        SideRailStackedTile(
                            item = item,
                            selected = item.key == activeKey,
                            testTag = testTag?.let { "$it.item.${item.key}" },
                            onClick = { onSelect(item.key) },
                        )
                    } else {
                        SideRailSidebarItem(
                            item = item,
                            selected = item.key == activeKey,
                            collapsed = collapsed,
                            testTag = testTag?.let { "$it.item.${item.key}" },
                            onClick = { onSelect(item.key) },
                        )
                    }
                }
                if (primaryAction != null) {
                    SideRailPrimaryActionSlot(
                        action = primaryAction,
                        isRail = isRail,
                        collapsed = collapsed,
                        fallbackTag = testTag?.let { "$it.primaryAction" },
                    )
                }
            }

            if (footer != null) {
                Spacer(modifier = Modifier.height(4.dp))
                if (isRail) {
                    Box(
                        modifier = Modifier
                            .width(20.dp)
                            .height(LindoTokens.HairlineWidth)
                            .background(palette.surface.hairline),
                    )
                } else {
                    LindoDivider(soft = true)
                }
                Box(
                    modifier = Modifier.fillMaxWidth().padding(top = 6.dp),
                    contentAlignment = if (isRail || collapsed) Alignment.Center else Alignment.CenterStart,
                ) {
                    footer()
                }
            }
        }

        LindoDivider(vertical = true)

        if (flyoutOpen && flyoutContent != null) {
            SideRailFlyoutPane(
                onCloseFlyout = onCloseFlyout,
                testTag = testTag?.let { "$it.flyout" },
                content = flyoutContent,
            )
            LindoDivider(vertical = true)
        }
    }
}

@Composable
private fun SideRailHeaderSection(
    isRail: Boolean,
    collapsed: Boolean,
    header: (@Composable () -> Unit)?,
    onToggleCollapse: (() -> Unit)?,
    testTag: String?,
) {
    if (header == null && onToggleCollapse == null) return
    if (isRail) {
        if (header != null) {
            Box(modifier = Modifier.padding(bottom = 2.dp), contentAlignment = Alignment.Center) {
                header()
            }
        }
        if (onToggleCollapse != null) {
            LindoIconButton(
                icon = if (collapsed) LindoIcons.PanelLeftOpen else LindoIcons.PanelLeftClose,
                contentDescription = if (collapsed) "展开侧栏" else "收起侧栏",
                size = LindoButtonSize.SM,
                onClick = onToggleCollapse,
                testTag = testTag?.let { "$it.toggle" },
            )
        }
        return
    }
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = if (collapsed) Arrangement.Center else Arrangement.SpaceBetween,
    ) {
        if (header != null && !collapsed) {
            Box(modifier = Modifier.weight(1f)) { header() }
        }
        if (onToggleCollapse != null) {
            LindoIconButton(
                icon = if (collapsed) LindoIcons.PanelLeftOpen else LindoIcons.PanelLeftClose,
                contentDescription = if (collapsed) "展开侧栏" else "收起侧栏",
                size = LindoButtonSize.SM,
                onClick = onToggleCollapse,
                testTag = testTag?.let { "$it.toggle" },
            )
        }
    }
    if (header != null && collapsed) {
        Box(modifier = Modifier.padding(vertical = 2.dp), contentAlignment = Alignment.Center) {
            header()
        }
    }
}

@Composable
private fun SideRailStackedTile(
    item: LindoSideRailItem,
    selected: Boolean,
    testTag: String?,
    onClick: () -> Unit,
) {
    val palette = LindoTheme.palette
    val tileShape = RoundedCornerShape(if (palette.isLightweight) 8.dp else 11.dp)
    val tileBg = when {
        selected && palette.isLightweight -> palette.surface.selectedRowBg
        selected -> palette.accent.copy(alpha = 0.09f)
        else -> Color.Transparent
    }
    val tint = if (selected) palette.accent else palette.surface.inkSecondary.copy(alpha = 0.85f)
    val a11yLabel = sideRailA11yLabel(item)

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 52.dp)
            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .selectable(
                selected = selected,
                enabled = !item.disabled,
                role = Role.Tab,
                onClick = onClick,
            )
            .alpha(if (item.disabled) 0.45f else 1f)
            .semantics(mergeDescendants = true) { contentDescription = a11yLabel },
        contentAlignment = Alignment.Center,
    ) {
        if (selected) {
            val barShape = RoundedCornerShape(topEnd = 3.dp, bottomEnd = 3.dp)
            val glowColor = palette.accent.copy(alpha = 0.28f)
            Box(
                modifier = Modifier
                    .align(Alignment.CenterStart)
                    .size(width = 3.dp, height = 22.dp)
                    .then(
                        if (!palette.isLightweight) {
                            Modifier.drawBehind {
                                drawRoundRect(
                                    color = glowColor,
                                    topLeft = Offset(0f, -2.dp.toPx()),
                                    size = Size(size.width + 5.dp.toPx(), size.height + 4.dp.toPx()),
                                    cornerRadius = CornerRadius(4.dp.toPx(), 4.dp.toPx()),
                                )
                            }
                        } else {
                            Modifier
                        },
                    )
                    .clip(barShape)
                    .background(palette.accent),
            )
        }

        Column(
            modifier = Modifier
                .size(width = 54.dp, height = 46.dp)
                .clip(tileShape)
                .background(tileBg),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(2.dp, Alignment.CenterVertically),
        ) {
            Box(
                modifier = Modifier.size(width = 26.dp, height = 22.dp),
                contentAlignment = Alignment.Center,
            ) {
                SideRailItemIcon(item = item, selected = selected, tint = tint)
                if (item.badgeCount > 0) {
                    Box(modifier = Modifier.align(Alignment.TopEnd).offset(x = 9.dp, y = (-5).dp)) {
                        NavCrimsonUnreadPill(count = item.badgeCount)
                    }
                } else if (item.badgeDot) {
                    Box(
                        modifier = Modifier
                            .align(Alignment.TopEnd)
                            .offset(x = 3.dp, y = (-2).dp)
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
                fontWeight = FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@Composable
private fun SideRailPrimaryActionSlot(
    action: LindoSideRailPrimaryAction,
    isRail: Boolean,
    collapsed: Boolean,
    fallbackTag: String?,
) {
    val palette = LindoTheme.palette
    val resolvedTag = action.testTag ?: fallbackTag
    val circleShape = if (palette.isLightweight) RectangleShape else CircleShape

    if (isRail || collapsed) {
        Column(
            modifier = Modifier
                .padding(top = 6.dp)
                .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                .width(54.dp)
                .then(if (!resolvedTag.isNullOrBlank()) Modifier.testTag(resolvedTag) else Modifier)
                .clickable(role = Role.Button, onClick = action.onClick)
                .semantics(mergeDescendants = true) { contentDescription = action.label },
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterVertically),
        ) {
            Box(
                modifier = Modifier
                    .size(36.dp)
                    .clip(circleShape)
                    .background(palette.surface.tonalPill)
                    .border(LindoTokens.HairlineWidth, palette.surface.hairline, circleShape),
                contentAlignment = Alignment.Center,
            ) {
                LindoIcon(imageVector = action.icon, contentDescription = null, size = 18.dp, tint = palette.accent)
            }
            Text(
                text = action.label,
                color = palette.surface.inkSecondary,
                fontSize = lindoMetaSp(10.5f),
                fontWeight = FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        return
    }

    val shape = palette.shape(LindoRadiusToken.XS)
    Row(
        modifier = Modifier
            .padding(top = 6.dp)
            .fillMaxWidth()
            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
            .then(if (!resolvedTag.isNullOrBlank()) Modifier.testTag(resolvedTag) else Modifier)
            .clip(shape)
            .background(palette.surface.tonalPill)
            .border(LindoTokens.HairlineWidth, palette.surface.hairline, shape)
            .clickable(role = Role.Button, onClick = action.onClick)
            .padding(horizontal = 10.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        LindoIcon(imageVector = action.icon, contentDescription = null, size = 18.dp, tint = palette.accent)
        Text(
            text = action.label,
            color = palette.surface.inkPrimary,
            fontSize = lindoChromeSp(13.5f),
            fontWeight = FontWeight.Medium,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
private fun SideRailSidebarItem(
    item: LindoSideRailItem,
    selected: Boolean,
    collapsed: Boolean,
    testTag: String?,
    onClick: () -> Unit,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.XS)
    val tint = if (selected) palette.accent else palette.surface.inkSecondary
    val bg = if (selected) palette.accent.copy(alpha = 0.09f) else Color.Transparent
    val a11yLabel = sideRailA11yLabel(item)

    val modifier = Modifier
        .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
        .then(if (collapsed) Modifier else Modifier.fillMaxWidth())
        .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
        .clip(shape)
        .background(bg)
        .selectable(
            selected = selected,
            enabled = !item.disabled,
            role = Role.Tab,
            onClick = onClick,
        )
        .alpha(if (item.disabled) 0.45f else 1f)
        .semantics(mergeDescendants = true) { contentDescription = a11yLabel }

    if (collapsed) {
        Box(modifier = modifier, contentAlignment = Alignment.Center) {
            Box(contentAlignment = Alignment.Center) {
                SideRailItemIcon(item = item, selected = selected, tint = tint)
                if (item.badgeCount > 0) {
                    Box(modifier = Modifier.align(Alignment.TopEnd).offset(x = 8.dp, y = (-6).dp)) {
                        NavCrimsonUnreadPill(count = item.badgeCount)
                    }
                } else if (item.badgeDot) {
                    Box(
                        modifier = Modifier
                            .align(Alignment.TopEnd)
                            .offset(x = 4.dp, y = (-3).dp)
                            .size(7.dp)
                            .clip(CircleShape)
                            .background(palette.accent),
                    )
                }
            }
        }
    } else {
        Row(
            modifier = modifier.padding(horizontal = 10.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            SideRailItemIcon(item = item, selected = selected, tint = tint)
            Text(
                text = item.label,
                color = if (selected) palette.accent else palette.surface.inkPrimary,
                fontSize = lindoChromeSp(13.5f),
                fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f, fill = false),
            )
            if (item.badgeCount > 0) {
                NavCrimsonUnreadPill(count = item.badgeCount)
            } else if (item.badgeDot) {
                Box(
                    modifier = Modifier
                        .size(7.dp)
                        .clip(CircleShape)
                        .background(palette.accent),
                )
            }
        }
    }
}

/** Unified crimson unread count pill (`semantic.unreadDot` + `LindoTokens.OnDarkInk`) shared across Rail & BottomNav. */
@Composable
internal fun NavCrimsonUnreadPill(
    count: Int,
    modifier: Modifier = Modifier,
) {
    val palette = LindoTheme.palette
    val safeCount = count.coerceAtLeast(0)
    val label = if (safeCount > 99) "99+" else safeCount.toString()
    Box(
        modifier = modifier
            .widthIn(min = 15.dp)
            .height(15.dp)
            .clip(CircleShape)
            .background(palette.semantic.unreadDot)
            .padding(horizontal = 4.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            color = LindoTokens.OnDarkInk,
            style = TextStyle(
                fontSize = lindoMetaSp(9f),
                fontWeight = FontWeight.Bold,
                fontFeatureSettings = "tnum",
            ),
            maxLines = 1,
            softWrap = false,
        )
    }
}

private fun sideRailA11yLabel(item: LindoSideRailItem): String = when {
    item.badgeCount > 0 -> "${item.label}，${item.badgeCount} 条未读"
    item.badgeDot -> "${item.label}，有未读"
    else -> item.label
}

@Composable
private fun SideRailItemIcon(
    item: LindoSideRailItem,
    selected: Boolean,
    tint: Color,
) {
    val activeVec = if (selected) item.selectedIcon ?: item.icon else item.icon
    val activeName = if (selected) item.selectedIconName ?: item.iconName else item.iconName
    when {
        activeVec != null -> LindoIcon(imageVector = activeVec, size = 20.dp, tint = tint)
        !activeName.isNullOrBlank() -> LindoIcon(name = activeName, size = 20.dp, tint = tint)
        else -> LindoIcon(imageVector = LindoIcons.Home, size = 20.dp, tint = tint)
    }
}

@Composable
private fun SideRailFlyoutPane(
    onCloseFlyout: (() -> Unit)?,
    testTag: String?,
    content: @Composable () -> Unit,
) {
    val palette = LindoTheme.palette
    Column(
        modifier = Modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .widthIn(min = 200.dp, max = 280.dp)
            .fillMaxHeight()
            .background(palette.surface.elevatedSurface)
            .padding(8.dp),
    ) {
        if (onCloseFlyout != null) {
            Box(modifier = Modifier.fillMaxWidth(), contentAlignment = Alignment.CenterEnd) {
                LindoIconButton(
                    icon = LindoIcons.Close,
                    contentDescription = "关闭侧栏浮层",
                    size = LindoButtonSize.SM,
                    onClick = onCloseFlyout,
                    testTag = testTag?.let { "$it.close" },
                )
            }
        }
        Box(modifier = Modifier.weight(1f).fillMaxWidth()) {
            content()
        }
    }
}
