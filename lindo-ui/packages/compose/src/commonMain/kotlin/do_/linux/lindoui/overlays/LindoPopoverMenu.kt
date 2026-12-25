package do_.linux.lindoui.overlays

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoKbd
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

@Immutable
data class LindoMenuItem(
    val id: String,
    val label: String,
    val description: String? = null,
    val icon: ImageVector? = null,
    val shortcut: String? = null,
    val checked: Boolean = false,
    val destructive: Boolean = false,
    val enabled: Boolean = true,
    val dividerBefore: Boolean = false,
    val onSelect: () -> Unit,
)

/**
 * Lightweight anchored popover menu (`LD-POPOVER`) — never pops a full-screen scrim for 2-5 actions.
 * Explicitly specifies `shape`, `containerColor`, `border`, and optional `offset` / `testTag`.
 */
@Composable
fun LindoPopoverMenu(
    expanded: Boolean,
    onDismiss: () -> Unit,
    items: List<LindoMenuItem>,
    modifier: Modifier = Modifier,
    offset: DpOffset = DpOffset.Zero,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.SM)

    DropdownMenu(
        expanded = expanded,
        onDismissRequest = onDismiss,
        offset = offset,
        shape = shape,
        containerColor = palette.surface.elevatedSurface,
        tonalElevation = 0.dp,
        border = BorderStroke(LindoTokens.HairlineWidth, palette.surface.hairline),
        modifier = modifier.then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier),
    ) {
        items.forEach { item ->
            if (item.dividerBefore) LindoDivider(soft = true)
            val tint = when {
                item.destructive -> palette.semantic.danger
                item.checked -> palette.accent
                else -> palette.surface.inkPrimary
            }
            DropdownMenuItem(
                enabled = item.enabled,
                leadingIcon = if (item.icon != null) {
                    { LindoIcon(imageVector = item.icon, size = 16.dp, tint = tint) }
                } else {
                    null
                },
                text = {
                    Column {
                        Text(text = item.label, color = tint, fontSize = lindoReadingSp(14f))
                        if (!item.description.isNullOrEmpty()) {
                            Text(text = item.description, color = palette.surface.inkTertiary, fontSize = lindoMetaSp(12f))
                        }
                    }
                },
                trailingIcon = if (!item.shortcut.isNullOrEmpty() || item.checked) {
                    {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            if (!item.shortcut.isNullOrEmpty()) LindoKbd(text = item.shortcut)
                            if (item.checked) LindoIcon(imageVector = LindoIcons.Check, size = 14.dp, tint = palette.accent)
                        }
                    }
                } else {
                    null
                },
                onClick = {
                    onDismiss()
                    item.onSelect()
                },
            )
        }
    }
}

/** Calm bordered tooltip bubble (`LD-TOOLTIP`) with optional shortcut keycap. */
@Composable
fun LindoTooltip(
    text: String,
    modifier: Modifier = Modifier,
    shortcut: String? = null,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.XS)
    Box(
        modifier = modifier
            .clip(shape)
            .background(palette.surface.elevatedSurface)
            .border(LindoTokens.HairlineWidth, palette.surface.hairline, shape)
            .padding(horizontal = 8.dp, vertical = 4.dp),
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Text(text = text, color = palette.surface.inkPrimary, fontSize = lindoMetaSp(12f))
            if (!shortcut.isNullOrEmpty()) LindoKbd(text = shortcut)
        }
    }
}
