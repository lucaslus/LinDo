package do_.linux.lindoui.overlays

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.selection.toggleable
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.forms.LindoSwitchTrack
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoButton
import do_.linux.lindoui.primitives.LindoButtonVariant
import do_.linux.lindoui.tokens.LindoTokens

enum class LindoActionSheetItemKind { ACTION, TOGGLE }

@Immutable
data class LindoActionSheetItem(
    val id: String,
    val title: String,
    val subtitle: String? = null,
    val icon: ImageVector? = null,
    val iconName: String? = null,
    val kind: LindoActionSheetItemKind = LindoActionSheetItemKind.ACTION,
    val checked: Boolean = false,
    val destructive: Boolean = false,
    val disabled: Boolean = false,
    val dividerBefore: Boolean = false,
    val onSelect: (() -> Unit)? = null,
    val onToggle: ((Boolean) -> Unit)? = null,
)

/**
 * Structured bottom action sheet (`LD-ACTION-SHEET`):
 * - Built strictly on `LindoBottomSheet` (inherits crisp elevatedSurface, zero raw Material `ModalBottomSheet`, zero blur)
 * - Flat hairline rows (`>= 48.dp` min height, centered when `subtitle` omitted)
 * - `ACTION` rows auto-dismiss when `closeOnAction = true`; `TOGGLE` rows reuse sibling `LindoSwitch` without nested buttons and stay open
 */
@Composable
fun LindoActionSheet(
    open: Boolean,
    onDismiss: () -> Unit,
    items: List<LindoActionSheetItem>,
    modifier: Modifier = Modifier,
    title: String? = null,
    subtitle: String? = null,
    cancelLabel: String? = null,
    closeOnAction: Boolean = true,
    testTag: String? = null,
) {
    LindoBottomSheet(
        open = open,
        onDismiss = onDismiss,
        modifier = modifier,
        title = title,
        subtitle = subtitle,
        testTag = testTag,
        footer = if (!cancelLabel.isNullOrBlank()) {
            {
                LindoButton(
                    text = cancelLabel,
                    onClick = onDismiss,
                    variant = LindoButtonVariant.TONAL,
                    fullWidth = true,
                    testTag = testTag?.let { "$it.cancel" },
                )
            }
        } else {
            null
        },
    ) {
        Column(modifier = Modifier.fillMaxWidth()) {
            items.forEachIndexed { index, item ->
                if (index > 0 && item.dividerBefore) {
                    LindoDivider()
                } else if (index > 0) {
                    LindoDivider(soft = true)
                }
                ActionSheetRow(
                    item = item,
                    closeOnAction = closeOnAction,
                    onDismiss = onDismiss,
                    testTag = testTag?.let { "$it.item.${item.id}" },
                )
            }
        }
    }
}

@Composable
private fun ActionSheetRow(
    item: LindoActionSheetItem,
    closeOnAction: Boolean,
    onDismiss: () -> Unit,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    val hasSubtitle = !item.subtitle.isNullOrBlank()
    val fgColor = if (item.destructive) palette.semantic.danger else palette.surface.inkPrimary
    val iconTint = if (item.destructive) palette.semantic.danger else palette.surface.inkSecondary
    val rowAlign = if (hasSubtitle) Alignment.Top else Alignment.CenterVertically

    if (item.kind == LindoActionSheetItemKind.TOGGLE) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = 48.dp)
                .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
                .toggleable(
                    value = item.checked,
                    enabled = !item.disabled,
                    role = Role.Switch,
                    onValueChange = { next -> item.onToggle?.invoke(next) },
                )
                .alpha(if (item.disabled) 0.45f else 1f)
                .padding(horizontal = 8.dp, vertical = 10.dp),
            verticalAlignment = rowAlign,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            ActionSheetItemLeadingIcon(item = item, tint = iconTint, hasSubtitle = hasSubtitle)
            ActionSheetItemLabels(
                title = item.title,
                subtitle = item.subtitle,
                titleColor = fgColor,
                modifier = Modifier.weight(1f),
            )
            LindoSwitchTrack(
                checked = item.checked,
                modifier = Modifier
                    .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.switch") else Modifier)
                    .then(if (hasSubtitle) Modifier.padding(top = 2.dp) else Modifier),
            )
        }
        return
    }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = 48.dp)
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .clickable(enabled = !item.disabled, role = Role.Button) {
                item.onSelect?.invoke()
                if (closeOnAction) onDismiss()
            }
            .alpha(if (item.disabled) 0.45f else 1f)
            .padding(horizontal = 8.dp, vertical = 10.dp),
        verticalAlignment = rowAlign,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        ActionSheetItemLeadingIcon(item = item, tint = iconTint, hasSubtitle = hasSubtitle)
        ActionSheetItemLabels(
            title = item.title,
            subtitle = item.subtitle,
            titleColor = fgColor,
            modifier = Modifier.weight(1f),
        )
    }
}

@Composable
private fun ActionSheetItemLeadingIcon(
    item: LindoActionSheetItem,
    tint: androidx.compose.ui.graphics.Color,
    hasSubtitle: Boolean,
) {
    val iconMod = if (hasSubtitle) Modifier.padding(top = 2.dp) else Modifier
    when {
        item.icon != null -> LindoIcon(imageVector = item.icon, size = 18.dp, tint = tint, modifier = iconMod)
        !item.iconName.isNullOrBlank() -> LindoIcon(name = item.iconName, size = 18.dp, tint = tint, modifier = iconMod)
    }
}

@Composable
private fun ActionSheetItemLabels(
    title: String,
    subtitle: String?,
    titleColor: androidx.compose.ui.graphics.Color,
    modifier: Modifier = Modifier,
) {
    val palette = LindoTheme.palette
    val hasSub = !subtitle.isNullOrBlank()
    Column(
        modifier = modifier,
        verticalArrangement = Arrangement.spacedBy(if (hasSub) 2.dp else 0.dp),
    ) {
        Text(
            text = title,
            color = titleColor,
            fontSize = lindoReadingSp(15f),
            fontWeight = FontWeight.Medium,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
        if (!subtitle.isNullOrBlank()) {
            Text(
                text = subtitle,
                color = palette.surface.inkTertiary,
                fontSize = lindoMetaSp(12f),
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}
