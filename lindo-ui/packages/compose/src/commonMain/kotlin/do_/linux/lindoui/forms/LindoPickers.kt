package do_.linux.lindoui.forms

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoChip
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

@Immutable
data class LindoSelectOption<T>(
    val value: T,
    val label: String,
    val description: String? = null,
)

/** Themed dropdown selector (`LD-SELECT`) with optional description per option. */
@Composable
fun <T> LindoSelect(
    options: List<LindoSelectOption<T>>,
    selected: T,
    onSelect: (T) -> Unit,
    modifier: Modifier = Modifier,
    label: String? = null,
    placeholder: String = "请选择",
    enabled: Boolean = true,
) {
    val palette = LindoTheme.palette
    var expanded by remember { mutableStateOf(false) }
    val current = options.firstOrNull { it.value == selected }
    val shape = palette.shape(LindoRadiusToken.SM)

    Column(modifier = modifier, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        if (!label.isNullOrEmpty()) {
            Text(
                text = label,
                color = palette.surface.inkSecondary,
                fontSize = lindoMetaSp(12.5f),
                fontWeight = FontWeight.Medium,
            )
        }
        Box {
            Row(
                modifier = Modifier
                    .widthIn(min = 148.dp)
                    .heightIn(min = LindoTokens.MobileMinHitTarget)
                    .clip(shape)
                    .background(palette.surface.subtleSurface)
                    .border(
                        width = if (expanded) 1.dp else LindoTokens.HairlineWidth,
                        color = if (expanded) palette.accent else palette.surface.hairline,
                        shape = shape,
                    )
                    .clickable(enabled = enabled, role = Role.Button) { expanded = !expanded }
                    .alpha(if (enabled) 1f else 0.45f)
                    .padding(horizontal = 12.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Text(
                    text = current?.label ?: placeholder,
                    color = if (current != null) palette.surface.inkPrimary else palette.surface.inkTertiary,
                    fontSize = lindoReadingSp(14f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                LindoIcon(
                    imageVector = if (expanded) LindoIcons.ChevronUp else LindoIcons.ChevronDown,
                    size = 14.dp,
                    tint = palette.surface.inkTertiary,
                    modifier = Modifier.padding(start = 8.dp),
                )
            }

            DropdownMenu(
                expanded = expanded,
                onDismissRequest = { expanded = false },
                modifier = Modifier
                    .background(palette.surface.elevatedSurface)
                    .border(LindoTokens.HairlineWidth, palette.surface.hairline, shape),
            ) {
                options.forEach { opt ->
                    val active = opt.value == selected
                    DropdownMenuItem(
                        text = {
                            Column {
                                Text(
                                    text = opt.label,
                                    color = if (active) palette.accent else palette.surface.inkPrimary,
                                    fontSize = lindoReadingSp(14f),
                                    fontWeight = if (active) FontWeight.Medium else FontWeight.Normal,
                                )
                                if (!opt.description.isNullOrEmpty()) {
                                    Text(
                                        text = opt.description,
                                        color = palette.surface.inkTertiary,
                                        fontSize = lindoMetaSp(12f),
                                    )
                                }
                            }
                        },
                        trailingIcon = if (active) {
                            { LindoIcon(imageVector = LindoIcons.Check, size = 14.dp, tint = palette.accent) }
                        } else {
                            null
                        },
                        onClick = {
                            expanded = false
                            onSelect(opt.value)
                        },
                    )
                }
            }
        }
    }
}

@Immutable
data class LindoDatePreset(val label: String, val isoDate: String)

/** Fluid themed DatePicker (`LD-DATE`) with ISO trigger button + `<= 6` quick preset chips. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun LindoDatePicker(
    valueIso: String,
    onChangeIso: (String) -> Unit,
    modifier: Modifier = Modifier,
    label: String? = null,
    presets: List<LindoDatePreset> = emptyList(),
    errorText: String? = null,
    enabled: Boolean = true,
    onOpenPicker: (() -> Unit)? = null,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.SM)
    val hasError = !errorText.isNullOrEmpty()

    Column(modifier = modifier, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        if (!label.isNullOrEmpty()) {
            Text(
                text = label,
                color = palette.surface.inkSecondary,
                fontSize = lindoMetaSp(12.5f),
                fontWeight = FontWeight.Medium,
            )
        }
        FlowRow(
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
            itemVerticalAlignment = Alignment.CenterVertically,
        ) {
            Row(
                modifier = Modifier
                    .widthIn(min = 148.dp)
                    .heightIn(min = LindoTokens.MobileMinHitTarget)
                    .clip(shape)
                    .background(palette.surface.subtleSurface)
                    .border(
                        width = LindoTokens.HairlineWidth,
                        color = if (hasError) palette.semantic.dangerBorder else palette.surface.hairline,
                        shape = shape,
                    )
                    .then(
                        if (onOpenPicker != null) Modifier.clickable(enabled = enabled, role = Role.Button, onClick = onOpenPicker)
                        else Modifier,
                    )
                    .alpha(if (enabled) 1f else 0.45f)
                    .padding(horizontal = 12.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                LindoIcon(imageVector = LindoIcons.Calendar, size = 15.dp, tint = palette.surface.inkSecondary)
                Text(
                    text = valueIso.ifBlank { "选择日期" },
                    color = if (valueIso.isNotBlank()) palette.surface.inkPrimary else palette.surface.inkTertiary,
                    fontSize = lindoReadingSp(14f),
                )
            }
            presets.take(6).forEach { p ->
                LindoChip(
                    label = p.label,
                    selected = p.isoDate == valueIso,
                    enabled = enabled,
                    onClick = { onChangeIso(p.isoDate) },
                )
            }
        }
        if (hasError) {
            Text(text = errorText!!, color = palette.semantic.danger, fontSize = lindoMetaSp(12f))
        }
    }
}
