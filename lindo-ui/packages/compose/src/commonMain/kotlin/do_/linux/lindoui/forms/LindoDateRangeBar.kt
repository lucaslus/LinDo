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
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.text.BasicTextField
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
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoButton
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoButtonVariant
import do_.linux.lindoui.primitives.LindoChip
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

@Immutable
data class LindoDateRangePreset(
    val id: String,
    val label: String,
    val afterIso: String,
    val beforeIso: String,
)

/**
 * 429-safe custom date range filter bar (`LD-DATE-RANGE-BAR`):
 * - Maintains local draft `afterIso`/`beforeIso` synced when upstream props change
 * - Editing text or stepping `±1d` NEVER fires `onApply` until explicit Apply button click
 * - Automatically detects inverted ranges (`afterIso > beforeIso`) and disables Apply
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun LindoDateRangeBar(
    afterIso: String,
    beforeIso: String,
    onApply: (afterIso: String, beforeIso: String) -> Unit,
    modifier: Modifier = Modifier,
    presets: List<LindoDateRangePreset> = emptyList(),
    applyOnPreset: Boolean = false,
    showDayStepper: Boolean = true,
    applyLabel: String = "应用",
    resetLabel: String = "重置",
    onReset: (() -> Unit)? = null,
    errorText: String? = null,
    enabled: Boolean = true,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    var draftAfter by remember(afterIso, beforeIso) { mutableStateOf(afterIso) }
    var draftBefore by remember(afterIso, beforeIso) { mutableStateOf(beforeIso) }

    val trimmedAfter = draftAfter.trim()
    val trimmedBefore = draftBefore.trim()
    val afterValid = shiftIsoDateByDaysKmp(trimmedAfter, 0) != null
    val beforeValid = shiftIsoDateByDaysKmp(trimmedBefore, 0) != null
    val isInverted = afterValid && beforeValid && trimmedAfter > trimmedBefore
    val hasFormatError = (trimmedAfter.isNotEmpty() && !afterValid) || (trimmedBefore.isNotEmpty() && !beforeValid)
    val resolvedError = when {
        !errorText.isNullOrBlank() -> errorText
        isInverted -> "开始日期不能晚于结束日期"
        hasFormatError -> "请输入有效日期 (YYYY-MM-DD)"
        else -> null
    }
    val hasError = !resolvedError.isNullOrBlank()
    val canApply = enabled && afterValid && beforeValid && !isInverted

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        if (presets.isNotEmpty()) {
            DateRangePresetRow(
                presets = presets,
                draftAfter = trimmedAfter,
                draftBefore = trimmedBefore,
                enabled = enabled,
                testTag = testTag,
                onSelectPreset = { preset ->
                    draftAfter = preset.afterIso
                    draftBefore = preset.beforeIso
                    val pAfter = preset.afterIso.trim()
                    val pBefore = preset.beforeIso.trim()
                    val presetValid = shiftIsoDateByDaysKmp(pAfter, 0) != null &&
                        shiftIsoDateByDaysKmp(pBefore, 0) != null &&
                        pAfter <= pBefore
                    if (applyOnPreset && enabled && presetValid) {
                        onApply(pAfter, pBefore)
                    }
                },
            )
        }

        FlowRow(
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
            itemVerticalAlignment = Alignment.CenterVertically,
        ) {
            DateRangeEndpointEditor(
                valueIso = draftAfter,
                placeholder = "开始日期",
                fieldLabel = "开始日期",
                hasError = hasError,
                enabled = enabled,
                showDayStepper = showDayStepper,
                testTag = testTag?.let { "$it.after" },
                onValueChange = { draftAfter = it },
                onStep = { delta ->
                    shiftIsoDateByDaysKmp(draftAfter, delta)?.let { draftAfter = it }
                },
            )
            Text(
                text = "至",
                color = palette.surface.inkTertiary,
                fontSize = lindoMetaSp(12.5f),
            )
            DateRangeEndpointEditor(
                valueIso = draftBefore,
                placeholder = "结束日期",
                fieldLabel = "结束日期",
                hasError = hasError,
                enabled = enabled,
                showDayStepper = showDayStepper,
                testTag = testTag?.let { "$it.before" },
                onValueChange = { draftBefore = it },
                onStep = { delta ->
                    shiftIsoDateByDaysKmp(draftBefore, delta)?.let { draftBefore = it }
                },
            )
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                LindoButton(
                    text = applyLabel,
                    onClick = { if (canApply) onApply(trimmedAfter, trimmedBefore) },
                    variant = LindoButtonVariant.PRIMARY,
                    size = LindoButtonSize.SM,
                    enabled = canApply,
                    testTag = testTag?.let { "$it.apply" },
                )
                if (onReset != null) {
                    LindoButton(
                        text = resetLabel,
                        onClick = {
                            if (enabled) {
                                draftAfter = afterIso
                                draftBefore = beforeIso
                                onReset()
                            }
                        },
                        variant = LindoButtonVariant.GHOST,
                        size = LindoButtonSize.SM,
                        enabled = enabled,
                        testTag = testTag?.let { "$it.reset" },
                    )
                }
            }
        }

        if (!resolvedError.isNullOrBlank()) {
            Text(
                text = resolvedError,
                color = palette.semantic.danger,
                fontSize = lindoMetaSp(12f),
                modifier = Modifier.then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.error") else Modifier),
            )
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun DateRangePresetRow(
    presets: List<LindoDateRangePreset>,
    draftAfter: String,
    draftBefore: String,
    enabled: Boolean,
    testTag: String?,
    onSelectPreset: (LindoDateRangePreset) -> Unit,
) {
    FlowRow(
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp),
        itemVerticalAlignment = Alignment.CenterVertically,
    ) {
        presets.forEach { preset ->
            val selected = preset.afterIso.trim() == draftAfter && preset.beforeIso.trim() == draftBefore
            LindoChip(
                label = preset.label,
                selected = selected,
                enabled = enabled,
                testTag = testTag?.let { "$it.preset.${preset.id}" },
                onClick = { onSelectPreset(preset) },
            )
        }
    }
}

@Composable
private fun DateRangeEndpointEditor(
    valueIso: String,
    placeholder: String,
    fieldLabel: String,
    hasError: Boolean,
    enabled: Boolean,
    showDayStepper: Boolean,
    testTag: String?,
    onValueChange: (String) -> Unit,
    onStep: (Int) -> Unit,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.SM)
    val canStep = enabled && shiftIsoDateByDaysKmp(valueIso, 1) != null

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        if (showDayStepper) {
            DateRangeStepButton(
                icon = LindoIcons.ChevronLeft,
                contentDescription = "${fieldLabel}前一天",
                enabled = canStep,
                testTag = testTag?.let { "$it.prevDay" },
                onClick = { onStep(-1) },
            )
        }
        Row(
            modifier = Modifier
                .widthIn(min = 128.dp, max = 148.dp)
                .heightIn(min = LindoTokens.MobileMinHitTarget)
                .clip(shape)
                .background(palette.surface.subtleSurface)
                .border(
                    width = LindoTokens.HairlineWidth,
                    color = if (hasError) palette.semantic.dangerBorder else palette.surface.hairline,
                    shape = shape,
                )
                .alpha(if (enabled) 1f else 0.45f)
                .padding(horizontal = 10.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            LindoIcon(imageVector = LindoIcons.Calendar, size = 14.dp, tint = palette.surface.inkSecondary)
            Box(modifier = Modifier.weight(1f), contentAlignment = Alignment.CenterStart) {
                if (valueIso.isEmpty()) {
                    Text(
                        text = placeholder,
                        color = palette.surface.inkTertiary,
                        fontSize = lindoReadingSp(13.5f),
                        maxLines = 1,
                    )
                }
                BasicTextField(
                    value = valueIso,
                    onValueChange = { next -> if (next.length <= 10) onValueChange(next) },
                    enabled = enabled,
                    singleLine = true,
                    textStyle = TextStyle(
                        color = palette.surface.inkPrimary,
                        fontSize = lindoReadingSp(13.5f),
                        fontFeatureSettings = "tnum",
                    ),
                    cursorBrush = SolidColor(palette.accent),
                    modifier = Modifier
                        .fillMaxWidth()
                        .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
                        .semantics { contentDescription = fieldLabel },
                )
            }
        }
        if (showDayStepper) {
            DateRangeStepButton(
                icon = LindoIcons.ChevronRight,
                contentDescription = "${fieldLabel}后一天",
                enabled = canStep,
                testTag = testTag?.let { "$it.nextDay" },
                onClick = { onStep(1) },
            )
        }
    }
}

@Composable
private fun DateRangeStepButton(
    icon: ImageVector,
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
