package do_.linux.lindoui.layout

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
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
import do_.linux.lindoui.primitives.LindoBadgeKind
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
                if (subtitle != null && subtitle.isNotEmpty()) {
                    Text(
                        text = subtitle,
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
 * Supports `badgeText`, `dot`, `highlightValue`, `valueColor`, and auto-centers vertically when `description == null`.
 */
@Composable
fun LindoSettingActionRow(
    title: String,
    modifier: Modifier = Modifier,
    icon: ImageVector? = null,
    description: String? = null,
    value: String? = null,
    badgeText: String? = null,
    dot: Boolean = false,
    highlightValue: Boolean = false,
    valueColor: Color? = null,
    trailing: (@Composable () -> Unit)? = null,
    showChevron: Boolean? = null,
    destructive: Boolean = false,
    enabled: Boolean = true,
    showDivider: Boolean = true,
    testTag: String? = null,
    onClick: (() -> Unit)? = null,
) {
    val palette = LindoTheme.palette
    val hasDesc = !description.isNullOrEmpty()
    val chevron = showChevron ?: (onClick != null && trailing == null)
    val inset = if (icon != null) 50.dp else LindoTokens.PageHorizontalPadding
    val resolvedValueColor = valueColor ?: if (highlightValue) palette.accent else palette.surface.inkTertiary

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth(),
    ) {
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
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Text(
                        text = title,
                        color = if (destructive) palette.semantic.danger else palette.surface.inkPrimary,
                        fontSize = lindoReadingSp(15f),
                        fontWeight = FontWeight.Medium,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f, fill = false),
                    )
                    if (!badgeText.isNullOrEmpty()) {
                        LindoBadge(tone = LindoBadgeTone.ACCENT, text = badgeText)
                    }
                }
                if (description != null && description.isNotEmpty()) {
                    Text(text = description, color = palette.surface.inkTertiary, fontSize = lindoMetaSp(12f))
                }
            }
            if (dot) {
                LindoBadge(kind = LindoBadgeKind.DOT, tone = LindoBadgeTone.ACCENT)
            }
            if (!value.isNullOrEmpty()) {
                Text(
                    text = value,
                    color = resolvedValueColor,
                    fontSize = lindoMetaSp(12.5f),
                    fontWeight = if (highlightValue) FontWeight.Medium else FontWeight.Normal,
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

enum class LindoMetricLayout { INLINE, CELLS, WRAP_GRID, SCROLL }

@Immutable
data class LindoMetricItem(
    val id: String,
    val label: String,
    val value: String,
    val icon: ImageVector? = null,
    val onClick: (() -> Unit)? = null,
)

/**
 * Tabular stat strip (`LD-METRIC-STRIP`):
 * Supports `INLINE`, `CELLS`, multi-row `WRAP_GRID` (for 6-8 items without squashing), and horizontal `SCROLL`.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun LindoMetricStrip(
    items: List<LindoMetricItem>,
    modifier: Modifier = Modifier,
    layout: LindoMetricLayout = LindoMetricLayout.CELLS,
    columns: Int = 3,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val baseMod = modifier.then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)

    when (layout) {
        LindoMetricLayout.INLINE -> {
            FlowRow(
                modifier = baseMod,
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
                            if (item.onClick != null) {
                                Modifier
                                    .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                                    .clickable(role = Role.Button, onClick = item.onClick)
                            } else {
                                Modifier
                            },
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
        }
        LindoMetricLayout.WRAP_GRID -> {
            val cols = columns.coerceIn(1, 4)
            Column(modifier = baseMod.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                items.chunked(cols).forEach { rowItems ->
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        rowItems.forEach { item ->
                            MetricCellCard(item = item, modifier = Modifier.weight(1f))
                        }
                        repeat(cols - rowItems.size) {
                            Spacer(modifier = Modifier.weight(1f))
                        }
                    }
                }
            }
        }
        LindoMetricLayout.SCROLL -> {
            Row(
                modifier = baseMod.fillMaxWidth().horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                items.forEach { item ->
                    MetricCellCard(item = item, modifier = Modifier.widthIn(min = 76.dp))
                }
            }
        }
        LindoMetricLayout.CELLS -> {
            Row(
                modifier = baseMod.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                items.forEach { item ->
                    MetricCellCard(item = item, modifier = Modifier.weight(1f))
                }
            }
        }
    }
}

@Composable
private fun MetricCellCard(
    item: LindoMetricItem,
    modifier: Modifier,
) {
    val palette = LindoTheme.palette
    val cellShape = palette.shape(LindoRadiusToken.SM)
    Column(
        modifier = modifier
            .clip(cellShape)
            .background(palette.surface.subtleSurface)
            .then(
                if (item.onClick != null) {
                    Modifier
                        .heightIn(min = LindoTokens.MobileMinHitTarget)
                        .clickable(role = Role.Button, onClick = item.onClick)
                } else {
                    Modifier
                },
            )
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

@Immutable
data class LindoReorderableItem(
    val id: String,
    val label: String,
    val description: String? = null,
    val icon: ImageVector? = null,
    val hidden: Boolean = false,
    val locked: Boolean = false,
)

/**
 * Accessible drag + Up/Down + TalkBack `CustomAccessibilityAction` reorderable list (`LD-REORDER-LIST`).
 * Supports optional 6-dot drag handle (`showDragHandle`) and dirty-only reset visibility (`showResetOnlyWhenDirty`).
 */
@Composable
fun LindoReorderableList(
    items: List<LindoReorderableItem>,
    onReorder: (List<String>) -> Unit,
    modifier: Modifier = Modifier,
    onToggleVisibility: ((String) -> Unit)? = null,
    onReset: (() -> Unit)? = null,
    resetLabel: String = "恢复默认顺序",
    showDragHandle: Boolean = true,
    showResetOnlyWhenDirty: Boolean = false,
    isDirty: Boolean = false,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val frameShape = palette.shape(LindoRadiusToken.SM)
    val latestItems by rememberUpdatedState(items)
    val latestOnReorder by rememberUpdatedState(onReorder)

    fun swapIndices(fromIdx: Int, toIdx: Int) {
        val current = latestItems
        if (fromIdx !in current.indices || toIdx !in current.indices) return
        if (current[fromIdx].locked || current[toIdx].locked) return
        val ids = current.map { it.id }.toMutableList()
        val tmp = ids[toIdx]
        ids[toIdx] = ids[fromIdx]
        ids[fromIdx] = tmp
        latestOnReorder(ids)
    }

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(frameShape)
                .border(LindoTokens.HairlineWidth, palette.surface.hairline, frameShape),
        ) {
            items.forEachIndexed { idx, item ->
                key(item.id) {
                    if (idx > 0) LindoDivider(soft = true)
                    val canMoveUp = idx > 0 && !item.locked && !items[idx - 1].locked
                    val canMoveDown = idx < items.lastIndex && !item.locked && !items[idx + 1].locked
                    ReorderableListItemRow(
                        item = item,
                        showDragHandle = showDragHandle && !item.locked,
                        canMoveUp = canMoveUp,
                        canMoveDown = canMoveDown,
                        onMoveUp = { swapIndices(idx, idx - 1) },
                        onMoveDown = { swapIndices(idx, idx + 1) },
                        onToggleVisibility = onToggleVisibility,
                    )
                }
            }
        }
        if (onReset != null && (!showResetOnlyWhenDirty || isDirty)) {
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

@Composable
private fun ReorderableListItemRow(
    item: LindoReorderableItem,
    showDragHandle: Boolean,
    canMoveUp: Boolean,
    canMoveDown: Boolean,
    onMoveUp: () -> Unit,
    onMoveDown: () -> Unit,
    onToggleVisibility: ((String) -> Unit)?,
) {
    val palette = LindoTheme.palette
    val density = LocalDensity.current
    val stepThresholdPx = with(density) { 28.dp.toPx() }
    val latestCanUp by rememberUpdatedState(canMoveUp)
    val latestCanDown by rememberUpdatedState(canMoveDown)
    val latestUp by rememberUpdatedState(onMoveUp)
    val latestDown by rememberUpdatedState(onMoveDown)
    val desc = item.description
    val hasDesc = !desc.isNullOrEmpty()

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = LindoTokens.MobileMinHitTarget)
            .alpha(if (item.hidden) 0.55f else 1f)
            .semantics {
                val actions = buildList {
                    if (canMoveUp) {
                        add(CustomAccessibilityAction("上移 ${item.label}") { latestUp(); true })
                    }
                    if (canMoveDown) {
                        add(CustomAccessibilityAction("下移 ${item.label}") { latestDown(); true })
                    }
                }
                if (actions.isNotEmpty()) customActions = actions
            }
            .padding(start = if (showDragHandle) 2.dp else 12.dp, end = 4.dp, top = 4.dp, bottom = 4.dp),
        verticalAlignment = if (hasDesc) Alignment.Top else Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        if (showDragHandle) {
            DragGripHandle(
                label = item.label,
                stepThresholdPx = stepThresholdPx,
                onStepUp = { if (latestCanUp) latestUp() },
                onStepDown = { if (latestCanDown) latestDown() },
            )
        }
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
            if (!desc.isNullOrEmpty()) {
                Text(text = desc, color = palette.surface.inkTertiary, fontSize = lindoMetaSp(12f))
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
            onClick = onMoveUp,
        )
        LindoIconButton(
            icon = LindoIcons.ChevronDown,
            contentDescription = "下移 ${item.label}",
            size = LindoButtonSize.SM,
            enabled = canMoveDown,
            onClick = onMoveDown,
        )
    }
}

@Composable
private fun DragGripHandle(
    label: String,
    stepThresholdPx: Float,
    onStepUp: () -> Unit,
    onStepDown: () -> Unit,
) {
    val dotColor = LindoTheme.palette.surface.inkTertiary
    val latestUp by rememberUpdatedState(onStepUp)
    val latestDown by rememberUpdatedState(onStepDown)
    Box(
        modifier = Modifier
            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
            .semantics { contentDescription = "拖拽排序 $label" }
            .pointerInput(stepThresholdPx) {
                var accum = 0f
                detectVerticalDragGestures(
                    onDragEnd = { accum = 0f },
                    onDragCancel = { accum = 0f },
                    onVerticalDrag = { change, dragAmount ->
                        change.consume()
                        accum += dragAmount
                        if (accum >= stepThresholdPx) {
                            accum -= stepThresholdPx
                            latestDown()
                        } else if (accum <= -stepThresholdPx) {
                            accum += stepThresholdPx
                            latestUp()
                        }
                    },
                )
            },
        contentAlignment = Alignment.Center,
    ) {
        Canvas(modifier = Modifier.size(width = 10.dp, height = 14.dp)) {
            val r = 1.25.dp.toPx()
            val xs = listOf(size.width * 0.28f, size.width * 0.72f)
            val ys = listOf(size.height * 0.18f, size.height * 0.50f, size.height * 0.82f)
            for (x in xs) {
                for (y in ys) {
                    drawCircle(color = dotColor, radius = r, center = Offset(x, y))
                }
            }
        }
    }
}

/**
 * Selectable app-icon tile (`LD-APP-ICON-TILE`):
 * Supports custom `artwork`, dual-layer `baseImageContent`/`expressionImageContent` (or URL metadata),
 * `respectHideMascot` suppression, and `systemDark` independent preview.
 */
@Composable
fun LindoAppIconTile(
    modifier: Modifier = Modifier,
    label: String? = null,
    subtitle: String? = null,
    badge: String? = null,
    brandVariant: LindoBrandVariant = LindoBrandVariant.AUTO,
    iconSize: Dp = 44.dp,
    selected: Boolean = false,
    baseImageUrl: String? = null,
    expressionImageUrl: String? = null,
    baseImageContent: (@Composable (Modifier) -> Unit)? = null,
    expressionImageContent: (@Composable (Modifier) -> Unit)? = null,
    respectHideMascot: Boolean = false,
    systemDark: Boolean? = null,
    testTag: String? = null,
    onClick: (() -> Unit)? = null,
    artwork: (@Composable () -> Unit)? = null,
) {
    val palette = LindoTheme.palette
    val tileShape = if (palette.isLightweight) RectangleShape else RoundedCornerShape(percent = 25)
    val frameShape = palette.shape(LindoRadiusToken.SM)
    val resolvedVariant = if (brandVariant == LindoBrandVariant.AUTO && systemDark != null) {
        if (systemDark) LindoBrandVariant.AMBER else LindoBrandVariant.CERAMIC
    } else {
        brandVariant
    }
    val hasBase = baseImageContent != null || !baseImageUrl.isNullOrBlank()
    val hasExpr = !respectHideMascot && (expressionImageContent != null || !expressionImageUrl.isNullOrBlank())

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .clip(frameShape)
            .background(if (selected) palette.surface.selectedRowBg else Color.Transparent)
            .border(
                width = LindoTokens.HairlineWidth,
                color = if (selected) palette.accent.copy(alpha = 0.45f) else Color.Transparent,
                shape = frameShape,
            )
            .then(
                if (onClick != null) {
                    Modifier
                        .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                        .selectable(selected = selected, role = Role.RadioButton, onClick = onClick)
                } else {
                    Modifier
                },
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
            when {
                artwork != null -> artwork()
                hasBase -> {
                    Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                        if (baseImageContent != null) {
                            baseImageContent(Modifier.fillMaxSize())
                        } else {
                            LindoBrandMark(size = iconSize, variant = resolvedVariant)
                        }
                        if (hasExpr && expressionImageContent != null) {
                            expressionImageContent(Modifier.fillMaxSize())
                        }
                    }
                }
                else -> LindoBrandMark(size = iconSize, variant = resolvedVariant)
            }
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
