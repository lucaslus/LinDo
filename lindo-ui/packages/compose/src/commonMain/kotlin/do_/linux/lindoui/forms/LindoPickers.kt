package do_.linux.lindoui.forms

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.text.BasicTextField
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
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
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

/** Themed dropdown selector (`LD-SELECT`) with explicit popup shape, containerColor & optional option descriptions. */
@Composable
fun <T> LindoSelect(
    options: List<LindoSelectOption<T>>,
    selected: T,
    onSelect: (T) -> Unit,
    modifier: Modifier = Modifier,
    label: String? = null,
    placeholder: String = "请选择",
    enabled: Boolean = true,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    var expanded by remember { mutableStateOf(false) }
    val current = options.firstOrNull { it.value == selected }
    val shape = palette.shape(LindoRadiusToken.SM)

    Column(
        modifier = modifier.then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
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
                shape = shape,
                containerColor = palette.surface.elevatedSurface,
                tonalElevation = 0.dp,
                border = BorderStroke(LindoTokens.HairlineWidth, palette.surface.hairline),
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

enum class LindoDatePickerMode { SINGLE, RANGE }

@Immutable
data class LindoDatePreset(val label: String, val isoDate: String, val endIsoDate: String? = null)

/**
 * Fluid themed DatePicker (`LD-DATE`):
 * Supports single & range modes, optional `HH:mm` time selection, `±1 day` steppers (`>= 44.dp` targets),
 * and up to 6 quick preset chips — 100% pure KMP `commonMain` calendar arithmetic.
 */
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
    mode: LindoDatePickerMode = LindoDatePickerMode.SINGLE,
    endValueIso: String = "",
    onRangeChange: ((startIso: String, endIso: String) -> Unit)? = null,
    includeTime: Boolean = false,
    timeValue: String = "",
    onTimeChange: ((String) -> Unit)? = null,
    showDayStepper: Boolean = false,
    onOpenPicker: (() -> Unit)? = null,
    onOpenEndPicker: (() -> Unit)? = null,
    onOpenTimePicker: (() -> Unit)? = null,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val hasError = !errorText.isNullOrEmpty()

    Column(
        modifier = modifier.then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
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
            DateTriggerWithStepper(
                valueIso = valueIso,
                placeholder = if (mode == LindoDatePickerMode.RANGE) "开始日期" else "选择日期",
                hasError = hasError,
                enabled = enabled,
                showDayStepper = showDayStepper,
                onStep = { delta ->
                    shiftIsoDateByDaysKmp(valueIso, delta)?.let { shifted ->
                        onChangeIso(shifted)
                        if (mode == LindoDatePickerMode.RANGE) {
                            onRangeChange?.invoke(shifted, endValueIso)
                        }
                    }
                },
                onOpenPicker = onOpenPicker,
                testTag = testTag,
            )

            if (mode == LindoDatePickerMode.RANGE) {
                Text(text = "—", color = palette.surface.inkTertiary, fontSize = lindoMetaSp(12.5f))
                DateTriggerWithStepper(
                    valueIso = endValueIso,
                    placeholder = "结束日期",
                    hasError = hasError,
                    enabled = enabled,
                    showDayStepper = showDayStepper,
                    onStep = { delta ->
                        shiftIsoDateByDaysKmp(endValueIso, delta)?.let { shifted ->
                            onRangeChange?.invoke(valueIso, shifted)
                        }
                    },
                    onOpenPicker = onOpenEndPicker,
                    testTag = testTag?.let { "$it.end" },
                )
            }

            if (includeTime) {
                DateTimeSlot(
                    timeValue = timeValue,
                    onTimeChange = onTimeChange,
                    onOpenTimePicker = onOpenTimePicker,
                    hasError = hasError,
                    enabled = enabled,
                    testTag = testTag?.let { "$it.time" },
                )
            }

            presets.take(6).forEach { p ->
                val isSelected = if (mode == LindoDatePickerMode.RANGE && p.endIsoDate != null) {
                    p.isoDate == valueIso && p.endIsoDate == endValueIso
                } else {
                    p.isoDate == valueIso
                }
                LindoChip(
                    label = p.label,
                    selected = isSelected,
                    enabled = enabled,
                    onClick = {
                        onChangeIso(p.isoDate)
                        if (mode == LindoDatePickerMode.RANGE) {
                            onRangeChange?.invoke(p.isoDate, p.endIsoDate ?: endValueIso)
                        }
                    },
                )
            }
        }
        if (errorText != null && errorText.isNotEmpty()) {
            Text(text = errorText, color = palette.semantic.danger, fontSize = lindoMetaSp(12f))
        }
    }
}

@Composable
private fun DateTriggerWithStepper(
    valueIso: String,
    placeholder: String,
    hasError: Boolean,
    enabled: Boolean,
    showDayStepper: Boolean,
    onStep: (Int) -> Unit,
    onOpenPicker: (() -> Unit)?,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.SM)
    val canStep = enabled && shiftIsoDateByDaysKmp(valueIso, 1) != null

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        if (showDayStepper) {
            DateDayStepButton(
                icon = LindoIcons.ChevronLeft,
                contentDescription = "前一天",
                enabled = canStep,
                testTag = testTag?.let { "$it.prevDay" },
                onClick = { onStep(-1) },
            )
        }
        Row(
            modifier = Modifier
                .widthIn(min = 136.dp)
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
                text = valueIso.ifBlank { placeholder },
                color = if (valueIso.isNotBlank()) palette.surface.inkPrimary else palette.surface.inkTertiary,
                fontSize = lindoReadingSp(14f),
            )
        }
        if (showDayStepper) {
            DateDayStepButton(
                icon = LindoIcons.ChevronRight,
                contentDescription = "后一天",
                enabled = canStep,
                testTag = testTag?.let { "$it.nextDay" },
                onClick = { onStep(1) },
            )
        }
    }
}

@Composable
private fun DateDayStepButton(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    contentDescription: String,
    enabled: Boolean,
    testTag: String?,
    onClick: () -> Unit,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.XS)
    Box(
        modifier = Modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
            .clip(shape)
            .background(palette.surface.subtleSurface)
            .border(LindoTokens.HairlineWidth, palette.surface.hairline, shape)
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .alpha(if (enabled) 1f else 0.45f)
            .semantics { this.contentDescription = contentDescription },
        contentAlignment = Alignment.Center,
    ) {
        LindoIcon(imageVector = icon, contentDescription = null, size = 15.dp, tint = palette.surface.inkSecondary)
    }
}

@Composable
private fun DateTimeSlot(
    timeValue: String,
    onTimeChange: ((String) -> Unit)?,
    onOpenTimePicker: (() -> Unit)?,
    hasError: Boolean,
    enabled: Boolean,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.SM)
    Row(
        modifier = Modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .widthIn(min = 96.dp)
            .heightIn(min = LindoTokens.MobileMinHitTarget)
            .clip(shape)
            .background(palette.surface.subtleSurface)
            .border(
                width = LindoTokens.HairlineWidth,
                color = if (hasError) palette.semantic.dangerBorder else palette.surface.hairline,
                shape = shape,
            )
            .then(
                if (onOpenTimePicker != null) Modifier.clickable(enabled = enabled, role = Role.Button, onClick = onOpenTimePicker)
                else Modifier,
            )
            .alpha(if (enabled) 1f else 0.45f)
            .padding(horizontal = 10.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        LindoIcon(imageVector = LindoIcons.HistoryClock, size = 15.dp, tint = palette.surface.inkSecondary)
        if (onTimeChange != null && onOpenTimePicker == null) {
            Box(modifier = Modifier.widthIn(min = 48.dp, max = 64.dp), contentAlignment = Alignment.CenterStart) {
                if (timeValue.isEmpty()) {
                    Text(text = "HH:mm", color = palette.surface.inkTertiary, fontSize = lindoReadingSp(14f))
                }
                BasicTextField(
                    value = timeValue,
                    onValueChange = { next -> if (next.length <= 5) onTimeChange(next) },
                    enabled = enabled,
                    singleLine = true,
                    textStyle = TextStyle(color = palette.surface.inkPrimary, fontSize = lindoReadingSp(14f)),
                    cursorBrush = SolidColor(palette.accent),
                )
            }
        } else {
            Text(
                text = timeValue.ifBlank { "HH:mm" },
                color = if (timeValue.isNotBlank()) palette.surface.inkPrimary else palette.surface.inkTertiary,
                fontSize = lindoReadingSp(14f),
            )
        }
    }
}

/** Pure KMP Gregorian `YYYY-MM-DD` day-stepper (zero `java.time` dependency in `commonMain`). */
internal fun shiftIsoDateByDaysKmp(iso: String, deltaDays: Int): String? {
    val parts = iso.trim().split("-")
    if (parts.size != 3) return null
    var year = parts[0].toIntOrNull() ?: return null
    var month = parts[1].toIntOrNull() ?: return null
    var day = parts[2].toIntOrNull() ?: return null
    if (month !in 1..12) return null
    val dim0 = daysInMonthKmp(year, month)
    if (day !in 1..dim0) return null

    var remaining = deltaDays
    while (remaining > 0) {
        val dim = daysInMonthKmp(year, month)
        if (day < dim) {
            day++
        } else {
            day = 1
            if (month < 12) month++ else {
                month = 1
                year++
            }
        }
        remaining--
    }
    while (remaining < 0) {
        if (day > 1) {
            day--
        } else {
            if (month > 1) {
                month--
            } else {
                month = 12
                year--
            }
            day = daysInMonthKmp(year, month)
        }
        remaining++
    }
    val y = year.toString().padStart(4, '0')
    val m = month.toString().padStart(2, '0')
    val d = day.toString().padStart(2, '0')
    return "$y-$m-$d"
}

private fun daysInMonthKmp(year: Int, month: Int): Int = when (month) {
    1, 3, 5, 7, 8, 10, 12 -> 31
    4, 6, 9, 11 -> 30
    2 -> if ((year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)) 29 else 28
    else -> 30
}
