package do_.linux.lindoui.layout

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.key
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoBrandMark
import do_.linux.lindoui.foundations.LindoBrandVariant
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoBadge
import do_.linux.lindoui.primitives.LindoBadgeTone
import do_.linux.lindoui.primitives.LindoButton
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoButtonVariant
import do_.linux.lindoui.primitives.LindoIconButton
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

/** Canonical page/pane top bar (`LD-TOP-BAR`, 22x in production `LinDoPageTopBar`). */
@Composable
fun LindoPageTopBar(
    modifier: Modifier = Modifier,
    title: String? = null,
    subtitle: String? = null,
    onBack: (() -> Unit)? = null,
    backLabel: String = "返回",
    leading: (@Composable () -> Unit)? = null,
    trailing: (@Composable RowScope.() -> Unit)? = null,
    showDivider: Boolean = true,
) {
    val palette = LindoTheme.palette
    val hasSub = !subtitle.isNullOrEmpty()
    Column(modifier = modifier.fillMaxWidth().background(palette.surface.canvas)) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = 52.dp)
                .padding(horizontal = 8.dp, vertical = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            if (onBack != null) {
                LindoIconButton(icon = LindoIcons.ArrowLeft, contentDescription = backLabel, onClick = onBack)
            }
            if (leading != null) leading()
            Column(
                modifier = Modifier.weight(1f).padding(horizontal = 4.dp),
                verticalArrangement = Arrangement.spacedBy(if (hasSub) 2.dp else 0.dp),
            ) {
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
                if (hasSub) {
                    Text(
                        text = subtitle!!,
                        color = palette.surface.inkTertiary,
                        fontSize = lindoMetaSp(12f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
            if (trailing != null) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(2.dp),
                    content = trailing,
                )
            }
        }
        if (showDivider) LindoDivider(soft = true)
    }
}

/**
 * Flat setting/detail/navigation row (`LD-SETTING-ACTION`, 40x across Settings & Account).
 * Auto-centers vertically when `description == null`.
 */
@Composable
fun LindoSettingActionRow(
    title: String,
    modifier: Modifier = Modifier,
    icon: ImageVector? = null,
    description: String? = null,
    value: String? = null,
    trailing: (@Composable () -> Unit)? = null,
    showChevron: Boolean? = null,
    destructive: Boolean = false,
    enabled: Boolean = true,
    showDivider: Boolean = true,
    onClick: (() -> Unit)? = null,
) {
    val palette = LindoTheme.palette
    val hasDesc = !description.isNullOrEmpty()
    val chevron = showChevron ?: (onClick != null && trailing == null)
    val inset = if (icon != null) 50.dp else LindoTokens.PageHorizontalPadding

    Column(modifier = modifier.fillMaxWidth()) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = LindoTokens.SettingRowMinHeight)
                .then(
                    if (onClick != null) Modifier.clickable(enabled = enabled, role = Role.Button, onClick = onClick)
                    else Modifier,
                )
                .alpha(if (enabled) 1f else 0.45f)
                .padding(horizontal = LindoTokens.PageHorizontalPadding, vertical = 12.dp),
            verticalAlignment = if (hasDesc) Alignment.Top else Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            if (icon != null) {
                LindoIcon(
                    imageVector = icon,
                    size = 19.dp,
                    tint = if (destructive) palette.semantic.danger else palette.surface.inkSecondary,
                    modifier = if (hasDesc) Modifier.padding(top = 2.dp) else Modifier,
                )
            }
            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(if (hasDesc) 2.dp else 0.dp),
            ) {
                Text(
                    text = title,
                    color = if (destructive) palette.semantic.danger else palette.surface.inkPrimary,
                    fontSize = lindoReadingSp(15f),
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                if (hasDesc) {
                    Text(text = description!!, color = palette.surface.inkTertiary, fontSize = lindoMetaSp(12f))
                }
            }
            if (!value.isNullOrEmpty()) {
                Text(
                    text = value,
                    color = palette.surface.inkTertiary,
                    fontSize = lindoMetaSp(12.5f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.widthIn(max = 160.dp),
                )
            }
            if (trailing != null) trailing()
            if (chevron) {
                LindoIcon(imageVector = LindoIcons.ChevronRight, size = 14.dp, tint = palette.surface.inkTertiary)
            }
        }
        if (showDivider) LindoDivider(soft = true, insetStart = inset)
    }
}

enum class LindoMetricLayout { INLINE, CELLS }

@Immutable
data class LindoMetricItem(
    val id: String,
    val label: String,
    val value: String,
    val icon: ImageVector? = null,
    val onClick: (() -> Unit)? = null,
)

/** Tabular stat strip (`LD-METRIC-STRIP`, 18x across TopicMap/Profile/MyTopics). */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun LindoMetricStrip(
    items: List<LindoMetricItem>,
    modifier: Modifier = Modifier,
    layout: LindoMetricLayout = LindoMetricLayout.CELLS,
) {
    val palette = LindoTheme.palette
    if (layout == LindoMetricLayout.INLINE) {
        FlowRow(
            modifier = modifier,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp),
            itemVerticalAlignment = Alignment.CenterVertically,
        ) {
            items.forEachIndexed { idx, item ->
                if (idx > 0) {
                    Text("·", color = palette.surface.inkTertiary, fontSize = lindoMetaSp(12f))
                }
                Row(
                    modifier = Modifier.then(
                        if (item.onClick != null) Modifier.clickable(role = Role.Button, onClick = item.onClick)
                        else Modifier,
                    ),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    if (item.icon != null) LindoIcon(item.icon, size = 13.dp, tint = palette.surface.inkTertiary)
                    Text(item.value, color = palette.surface.inkPrimary, fontSize = lindoMetaSp(12.5f), fontWeight = FontWeight.SemiBold)
                    Text(item.label, color = palette.surface.inkTertiary, fontSize = lindoMetaSp(12f))
                }
            }
        }
        return
    }
    val cellShape = palette.shape(LindoRadiusToken.SM)
    Row(
        modifier = modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        items.forEach { item ->
            Column(
                modifier = Modifier
                    .weight(1f)
                    .clip(cellShape)
                    .background(palette.surface.subtleSurface)
                    .then(if (item.onClick != null) Modifier.clickable(role = Role.Button, onClick = item.onClick) else Modifier)
                    .padding(horizontal = 10.dp, vertical = 8.dp),
                verticalArrangement = Arrangement.spacedBy(2.dp),
            ) {
                Text(
                    text = item.value,
                    color = palette.surface.inkPrimary,
                    fontSize = lindoReadingSp(17f),
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                )
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    if (item.icon != null) LindoIcon(item.icon, size = 12.dp, tint = palette.surface.inkTertiary)
                    Text(
                        text = item.label,
                        color = palette.surface.inkTertiary,
                        fontSize = lindoMetaSp(12f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
    }
}

@Immutable
data class LindoReorderableItem(
    val id: String,
    val label: String,
    val description: String? = null,
    val icon: ImageVector? = null,
    val hidden: Boolean = false,
    val locked: Boolean = false,
)

/** Accessible Up/Down + visibility reorderable list (`LD-REORDER-LIST`, mirrors `ReorderableListEditor`). */
@Composable
fun LindoReorderableList(
    items: List<LindoReorderableItem>,
    onReorder: (List<String>) -> Unit,
    modifier: Modifier = Modifier,
    onToggleVisibility: ((String) -> Unit)? = null,
    onReset: (() -> Unit)? = null,
    resetLabel: String = "恢复默认顺序",
) {
    val palette = LindoTheme.palette
    val frameShape = palette.shape(LindoRadiusToken.SM)

    Column(modifier = modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(frameShape)
                .border(LindoTokens.HairlineWidth, palette.surface.hairline, frameShape),
        ) {
            items.forEachIndexed { idx, item ->
                key(item.id) {
                    if (idx > 0) LindoDivider(soft = true)
                    val hasDesc = !item.description.isNullOrEmpty()
                    val canMoveUp = idx > 0 && !item.locked && !items[idx - 1].locked
                    val canMoveDown = idx < items.lastIndex && !item.locked && !items[idx + 1].locked
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(min = LindoTokens.MobileMinHitTarget)
                            .alpha(if (item.hidden) 0.55f else 1f)
                            .padding(start = 12.dp, end = 4.dp, top = 4.dp, bottom = 4.dp),
                        verticalAlignment = if (hasDesc) Alignment.Top else Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        if (item.icon != null) {
                            LindoIcon(
                                imageVector = item.icon,
                                size = 16.dp,
                                tint = palette.surface.inkSecondary,
                                modifier = if (hasDesc) Modifier.padding(top = 4.dp) else Modifier,
                            )
                        }
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = item.label,
                                color = palette.surface.inkPrimary,
                                fontSize = lindoReadingSp(14f),
                                fontWeight = FontWeight.Medium,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            if (hasDesc) {
                                Text(text = item.description!!, color = palette.surface.inkTertiary, fontSize = lindoMetaSp(12f))
                            }
                        }
                        if (onToggleVisibility != null && !item.locked) {
                            LindoIconButton(
                                icon = if (item.hidden) LindoIcons.EyeOff else LindoIcons.Eye,
                                contentDescription = if (item.hidden) "显示 ${item.label}" else "隐藏 ${item.label}",
                                size = LindoButtonSize.SM,
                                onClick = { onToggleVisibility(item.id) },
                            )
                        }
                        LindoIconButton(
                            icon = LindoIcons.ChevronUp,
                            contentDescription = "上移 ${item.label}",
                            size = LindoButtonSize.SM,
                            enabled = canMoveUp,
                            onClick = {
                                if (!canMoveUp) return@LindoIconButton
                                val ids = items.map { it.id }.toMutableList()
                                val tmp = ids[idx - 1]
                                ids[idx - 1] = ids[idx]
                                ids[idx] = tmp
                                onReorder(ids)
                            },
                        )
                        LindoIconButton(
                            icon = LindoIcons.ChevronDown,
                            contentDescription = "下移 ${item.label}",
                            size = LindoButtonSize.SM,
                            enabled = canMoveDown,
                            onClick = {
                                if (!canMoveDown) return@LindoIconButton
                                val ids = items.map { it.id }.toMutableList()
                                val tmp = ids[idx + 1]
                                ids[idx + 1] = ids[idx]
                                ids[idx] = tmp
                                onReorder(ids)
                            },
                        )
                    }
                }
            }
        }
        if (onReset != null) {
            Box(modifier = Modifier.fillMaxWidth(), contentAlignment = Alignment.CenterEnd) {
                LindoButton(
                    text = resetLabel,
                    onClick = onReset,
                    variant = LindoButtonVariant.GHOST,
                    size = LindoButtonSize.SM,
                    leadingIcon = LindoIcons.Undo,
                )
            }
        }
    }
}

/** Selectable app-icon tile (`LD-APP-ICON-TILE`, mirrors `LinDoLauncherIconTile` & Brand v4 switcher). */
@Composable
fun LindoAppIconTile(
    modifier: Modifier = Modifier,
    label: String? = null,
    subtitle: String? = null,
    badge: String? = null,
    brandVariant: LindoBrandVariant = LindoBrandVariant.AUTO,
    iconSize: Dp = 44.dp,
    selected: Boolean = false,
    onClick: (() -> Unit)? = null,
    artwork: (@Composable () -> Unit)? = null,
) {
    val palette = LindoTheme.palette
    val tileShape = if (palette.isLightweight) RectangleShape else RoundedCornerShape(percent = 25)
    val frameShape = palette.shape(LindoRadiusToken.SM)

    Column(
        modifier = modifier
            .clip(frameShape)
            .background(if (selected) palette.surface.selectedRowBg else Color.Transparent)
            .border(
                width = LindoTokens.HairlineWidth,
                color = if (selected) palette.accent.copy(alpha = 0.45f) else Color.Transparent,
                shape = frameShape,
            )
            .then(
                if (onClick != null) Modifier.selectable(selected = selected, role = Role.RadioButton, onClick = onClick)
                else Modifier,
            )
            .padding(horizontal = 10.dp, vertical = 8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Box(
            modifier = Modifier
                .size(iconSize)
                .clip(tileShape)
                .background(palette.surface.subtleSurface)
                .border(
                    width = if (selected) 1.5.dp else LindoTokens.HairlineWidth,
                    color = if (selected) palette.accent else palette.surface.hairline,
                    shape = tileShape,
                ),
            contentAlignment = Alignment.Center,
        ) {
            if (artwork != null) artwork() else LindoBrandMark(size = iconSize, variant = brandVariant)
            if (selected) {
                Box(
                    modifier = Modifier
                        .align(Alignment.BottomEnd)
                        .padding(2.dp)
                        .size(15.dp)
                        .clip(CircleShape)
                        .background(palette.accent),
                    contentAlignment = Alignment.Center,
                ) {
                    LindoIcon(imageVector = LindoIcons.Check, size = 10.dp, tint = palette.publishFg)
                }
            }
        }
        if (!label.isNullOrEmpty() || !badge.isNullOrEmpty()) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                if (!label.isNullOrEmpty()) {
                    Text(
                        text = label,
                        color = if (selected) palette.surface.inkPrimary else palette.surface.inkSecondary,
                        fontSize = lindoMetaSp(12f),
                        fontWeight = FontWeight.Medium,
                        maxLines = 1,
                    )
                }
                if (!badge.isNullOrEmpty()) {
                    LindoBadge(tone = LindoBadgeTone.ACCENT, text = badge)
                }
            }
        }
        if (!subtitle.isNullOrEmpty()) {
            Text(text = subtitle, color = palette.surface.inkTertiary, fontSize = lindoMetaSp(11.5f), maxLines = 1)
        }
    }
}
