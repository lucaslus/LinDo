package do_.linux.lindoui.layout

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.selection.toggleable
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.forms.LindoSwitch
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoTokens

/**
 * Canonical expandable inline setting row (`LD-SETTING-EXPAND`, 1:1 from production `SettingsControls.kt`):
 * - Collapsed: `[Icon?] [Title + Subtitle?] [valueVisual? value?] [Chevron]`
 * - Expanded: inline indented choices respecting `reduceMotion`
 */
@Composable
fun LindoExpandableSettingRow(
    title: String,
    modifier: Modifier = Modifier,
    icon: ImageVector? = null,
    subtitle: String? = null,
    value: String? = null,
    valueVisual: (@Composable () -> Unit)? = null,
    headerAction: (@Composable () -> Unit)? = null,
    initialExpanded: Boolean = false,
    fullWidth: Boolean = false,
    showDivider: Boolean = true,
    content: @Composable ColumnScope.() -> Unit,
) {
    val palette = LindoTheme.palette
    val reduceMotion = LindoTheme.reduceMotion
    var expanded by remember { mutableStateOf(initialExpanded) }
    val hasSub = !subtitle.isNullOrEmpty()
    val contentInset = if (icon != null) 50.dp else LindoTokens.PageHorizontalPadding

    Column(modifier = modifier.fillMaxWidth()) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = LindoTokens.SettingRowMinHeight)
                .semantics { stateDescription = if (expanded) "已展开" else "已收起" }
                .clickable(role = Role.Button) { expanded = !expanded }
                .padding(horizontal = LindoTokens.PageHorizontalPadding, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            if (icon != null) {
                LindoIcon(imageVector = icon, size = 19.dp, tint = palette.surface.inkSecondary)
            }
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(if (hasSub) 2.dp else 0.dp)) {
                Text(
                    text = title,
                    color = palette.surface.inkPrimary,
                    fontSize = lindoReadingSp(15f),
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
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
            if (!expanded && (!value.isNullOrEmpty() || valueVisual != null)) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    valueVisual?.invoke()
                    if (!value.isNullOrEmpty()) {
                        Text(
                            text = value,
                            color = palette.surface.inkTertiary,
                            fontSize = lindoMetaSp(12.5f),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.widthIn(max = 120.dp),
                        )
                    }
                }
            }
            if (expanded && headerAction != null) headerAction()
            LindoIcon(
                imageVector = if (expanded) LindoIcons.ChevronUp else LindoIcons.ChevronDown,
                size = 14.dp,
                tint = palette.surface.inkTertiary,
            )
        }

        AnimatedVisibility(
            visible = expanded,
            enter = if (reduceMotion) EnterTransition.None else expandVertically(expandFrom = Alignment.Top) + fadeIn(),
            exit = if (reduceMotion) ExitTransition.None else shrinkVertically(shrinkTowards = Alignment.Top) + fadeOut(),
        ) {
            Column(
                modifier = Modifier
                    .padding(start = contentInset, end = LindoTokens.PageHorizontalPadding, bottom = 14.dp)
                    .then(if (fullWidth) Modifier.fillMaxWidth() else Modifier.widthIn(max = LindoTokens.SettingsMaxWidth).fillMaxWidth()),
                content = content,
            )
        }

        if (showDivider) LindoDivider(soft = true, insetStart = contentInset)
    }
}

/** Whole-row tappable instant switch setting row (`LD-SETTING-SWITCH`, mirrors `SettingsToggleRow` 20x). */
@Composable
fun LindoSwitchSettingRow(
    title: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
    icon: ImageVector? = null,
    description: String? = null,
    info: String? = null,
    statusNote: String? = null,
    enabled: Boolean = true,
    showDivider: Boolean = true,
) {
    val palette = LindoTheme.palette
    var infoOpen by remember { mutableStateOf(false) }
    val hasSecondary = !description.isNullOrEmpty() || !statusNote.isNullOrEmpty()
    val inset = if (icon != null) 50.dp else LindoTokens.PageHorizontalPadding

    Column(modifier = modifier.fillMaxWidth()) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = LindoTokens.SettingRowMinHeight)
                .toggleable(value = checked, enabled = enabled, role = Role.Switch, onValueChange = onCheckedChange)
                .alpha(if (enabled) 1f else 0.45f)
                .padding(horizontal = LindoTokens.PageHorizontalPadding, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            if (icon != null) {
                LindoIcon(imageVector = icon, size = 19.dp, tint = palette.surface.inkSecondary)
            }
            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(if (hasSecondary) 2.dp else 0.dp),
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Text(
                        text = title,
                        color = palette.surface.inkPrimary,
                        fontSize = lindoReadingSp(15f),
                        fontWeight = FontWeight.Medium,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    if (!info.isNullOrEmpty()) {
                        LindoIcon(
                            imageVector = LindoIcons.InfoCircle,
                            contentDescription = "查看说明",
                            size = 14.dp,
                            tint = palette.surface.inkTertiary,
                            modifier = Modifier.clickable { infoOpen = !infoOpen },
                        )
                    }
                }
                if (!description.isNullOrEmpty()) {
                    Text(text = description, color = palette.surface.inkTertiary, fontSize = lindoMetaSp(12f))
                }
                if (!statusNote.isNullOrEmpty()) {
                    Text(text = statusNote, color = palette.accent, fontSize = lindoMetaSp(12f))
                }
            }
            LindoSwitch(checked = checked, onCheckedChange = onCheckedChange, enabled = enabled)
        }
        if (!info.isNullOrEmpty() && infoOpen) {
            Text(
                text = info,
                color = palette.surface.inkSecondary,
                fontSize = lindoMetaSp(12f),
                modifier = Modifier.padding(start = inset, end = LindoTokens.PageHorizontalPadding, bottom = 12.dp),
            )
        }
        if (showDivider) LindoDivider(soft = true, insetStart = inset)
    }
}
