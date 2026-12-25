package do_.linux.lindoui.forms

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

enum class LindoFormatToolbarLayout { SCROLL_ROW, TWO_ROW }

@Immutable
data class LindoFormatAction(
    val id: String,
    val label: String,
    val icon: ImageVector? = null,
    val iconName: String? = null,
    val shortcut: String? = null,
    val disabled: Boolean = false,
    val dividerAfter: Boolean = false,
    val row: Int = 1,
)

/**
 * Pure data-driven formatting toolbar (`LD-FORMAT-TOOLBAR`) consolidating composer & chat toolbars.
 * Contains zero BBCode/Markdown/Discourse logic; every item enforces `>= 44.dp x 44.dp` touch target.
 */
@Composable
fun LindoFormatToolbar(
    items: List<LindoFormatAction>,
    onAction: (String) -> Unit,
    modifier: Modifier = Modifier,
    layout: LindoFormatToolbarLayout = LindoFormatToolbarLayout.SCROLL_ROW,
    activeIds: Set<String> = emptySet(),
    canUndo: Boolean = false,
    onUndo: (() -> Unit)? = null,
    canRedo: Boolean = false,
    onRedo: (() -> Unit)? = null,
    trailing: (@Composable RowScope.() -> Unit)? = null,
    ariaLabel: String = "格式工具栏",
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val historyItems = buildList {
        if (onUndo != null) {
            add(
                LindoFormatAction(
                    id = "__lindo_undo__",
                    label = "撤销",
                    icon = LindoIcons.Undo,
                    disabled = !canUndo,
                    row = 1,
                ),
            )
        }
        if (onRedo != null) {
            add(
                LindoFormatAction(
                    id = "__lindo_redo__",
                    label = "重做",
                    icon = LindoIcons.Redo,
                    disabled = !canRedo,
                    dividerAfter = items.isNotEmpty(),
                    row = 1,
                ),
            )
        }
    }

    val dispatch: (String) -> Unit = { id ->
        when (id) {
            "__lindo_undo__" -> onUndo?.invoke()
            "__lindo_redo__" -> onRedo?.invoke()
            else -> onAction(id)
        }
    }

    val rootMod = modifier
        .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
        .fillMaxWidth()
        .semantics { contentDescription = ariaLabel }

    if (layout == LindoFormatToolbarLayout.TWO_ROW) {
        val explicitRow2 = items.any { it.row >= 2 }
        val (row1Base, row2Items) = if (explicitRow2) {
            items.filter { it.row <= 1 } to items.filter { it.row >= 2 }
        } else {
            val splitAt = (items.size + 1) / 2
            items.take(splitAt) to items.drop(splitAt)
        }
        val row1Items = historyItems + row1Base

        Column(
            modifier = rootMod
                .widthIn(max = 504.dp)
                .padding(horizontal = 4.dp),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            FormatToolbarBalancedLine(
                items = row1Items,
                activeIds = activeIds,
                onDispatch = dispatch,
                trailing = if (row2Items.isEmpty()) trailing else null,
            )
            if (row2Items.isNotEmpty()) {
                FormatToolbarBalancedLine(
                    items = row2Items,
                    activeIds = activeIds,
                    onDispatch = dispatch,
                    trailing = trailing,
                )
            }
        }
        return
    }

    Row(
        modifier = rootMod.padding(horizontal = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(
            modifier = Modifier
                .weight(1f)
                .horizontalScroll(rememberScrollState()),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            (historyItems + items).forEach { action ->
                FormatToolbarActionCell(
                    action = action,
                    active = action.id in activeIds,
                    onClick = { dispatch(action.id) },
                )
                if (action.dividerAfter) {
                    Box(
                        modifier = Modifier
                            .padding(horizontal = 4.dp)
                            .width(LindoTokens.HairlineWidth)
                            .height(18.dp)
                            .background(palette.surface.hairline),
                    )
                }
            }
        }
        if (trailing != null) {
            Box(
                modifier = Modifier
                    .padding(horizontal = 4.dp)
                    .width(LindoTokens.HairlineWidth)
                    .height(18.dp)
                    .background(palette.surface.hairline),
            )
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(2.dp),
                content = trailing,
            )
        }
    }
}

@Composable
private fun FormatToolbarBalancedLine(
    items: List<LindoFormatAction>,
    activeIds: Set<String>,
    onDispatch: (String) -> Unit,
    trailing: (@Composable RowScope.() -> Unit)?,
) {
    val palette = LindoTheme.palette
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(
            modifier = Modifier.weight(1f),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            items.forEach { action ->
                FormatToolbarActionCell(
                    action = action,
                    active = action.id in activeIds,
                    onClick = { onDispatch(action.id) },
                    modifier = Modifier.weight(1f),
                )
                if (action.dividerAfter) {
                    Box(
                        modifier = Modifier
                            .padding(horizontal = 2.dp)
                            .width(LindoTokens.HairlineWidth)
                            .height(18.dp)
                            .background(palette.surface.hairline),
                    )
                }
            }
        }
        if (trailing != null) {
            Box(
                modifier = Modifier
                    .padding(horizontal = 4.dp)
                    .width(LindoTokens.HairlineWidth)
                    .height(18.dp)
                    .background(palette.surface.hairline),
            )
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(2.dp),
                content = trailing,
            )
        }
    }
}

@Composable
private fun FormatToolbarActionCell(
    action: LindoFormatAction,
    active: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.XS)
    val tint = if (active) palette.activeChipFg else palette.surface.inkSecondary
    val a11yLabel = if (!action.shortcut.isNullOrBlank()) "${action.label} (${action.shortcut})" else action.label

    Box(
        modifier = modifier
            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
            .clip(shape)
            .background(if (active) palette.activeChipBg else Color.Transparent)
            .clickable(enabled = !action.disabled, role = Role.Button, onClick = onClick)
            .alpha(if (action.disabled) 0.4f else 1f)
            .semantics {
                contentDescription = a11yLabel
                selected = active
            },
        contentAlignment = Alignment.Center,
    ) {
        when {
            action.icon != null -> LindoIcon(imageVector = action.icon, contentDescription = null, size = 18.dp, tint = tint)
            !action.iconName.isNullOrBlank() -> LindoIcon(name = action.iconName, contentDescription = null, size = 18.dp, tint = tint)
            else -> Text(
                text = action.label.take(1),
                color = tint,
                fontSize = lindoMetaSp(13f),
                fontWeight = FontWeight.SemiBold,
            )
        }
    }
}
