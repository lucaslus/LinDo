package do_.linux.lindoui.forms

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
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
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoChromeSp
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.tokens.LindoBrandTheme
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens
import kotlin.math.abs
import kotlin.math.roundToInt

enum class LindoSegmentLayout { INLINE, GRID }

@Immutable
data class LindoSegmentOption<T>(
    val value: T,
    val label: String,
    val icon: ImageVector? = null,
    val visual: (@Composable () -> Unit)? = null,
    val enabled: Boolean = true,
)

/**
 * Single canonical segmented track (`LD-SEGMENT`, 2-5 exclusive modes):
 * Supports inline, wrapping `FlowRow` (`wrap = true`), equal-width `GRID` layout, and custom `visual` slots.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun <T> LindoSegmentedControl(
    options: List<LindoSegmentOption<T>>,
    selected: T,
    onSelect: (T) -> Unit,
    modifier: Modifier = Modifier,
    fullWidth: Boolean = false,
    wrap: Boolean = false,
    layout: LindoSegmentLayout = LindoSegmentLayout.INLINE,
    columns: Int = 2,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val trackShape = palette.shape(LindoRadiusToken.XS)
    val baseMod = modifier
        .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
        .then(if (fullWidth || layout == LindoSegmentLayout.GRID) Modifier.fillMaxWidth() else Modifier)
        .clip(trackShape)
        .background(palette.surface.subtleSurface)
        .border(LindoTokens.HairlineWidth, palette.surface.hairline, trackShape)
        .padding(2.dp)
        .selectableGroup()

    if (layout == LindoSegmentLayout.GRID) {
        val cols = columns.coerceAtLeast(1)
        val rows = options.chunked(cols)
        Column(modifier = baseMod, verticalArrangement = Arrangement.spacedBy(2.dp)) {
            rows.forEach { rowOpts ->
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(2.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    rowOpts.forEach { opt ->
                        SegmentOptionCell(
                            option = opt,
                            active = opt.value == selected,
                            onSelect = { onSelect(opt.value) },
                            modifier = Modifier.weight(1f),
                        )
                    }
                    repeat(cols - rowOpts.size) {
                        Spacer(modifier = Modifier.weight(1f))
                    }
                }
            }
        }
        return
    }

    if (wrap) {
        FlowRow(
            modifier = baseMod,
            horizontalArrangement = Arrangement.spacedBy(2.dp),
            verticalArrangement = Arrangement.spacedBy(2.dp),
            itemVerticalAlignment = Alignment.CenterVertically,
        ) {
            options.forEach { opt ->
                SegmentOptionCell(
                    option = opt,
                    active = opt.value == selected,
                    onSelect = { onSelect(opt.value) },
                    modifier = Modifier,
                )
            }
        }
        return
    }

    Row(
        modifier = baseMod,
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        options.forEach { opt ->
            SegmentOptionCell(
                option = opt,
                active = opt.value == selected,
                onSelect = { onSelect(opt.value) },
                modifier = if (fullWidth) Modifier.weight(1f) else Modifier,
            )
        }
    }
}

@Composable
private fun <T> SegmentOptionCell(
    option: LindoSegmentOption<T>,
    active: Boolean,
    onSelect: () -> Unit,
    modifier: Modifier,
) {
    val palette = LindoTheme.palette
    val trackShape = palette.shape(LindoRadiusToken.XS)
    val fg = if (active) palette.activeChipFg else palette.surface.inkSecondary
    Row(
        modifier = modifier
            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
            .clip(trackShape)
            .background(if (active) palette.activeChipBg else Color.Transparent)
            .selectable(
                selected = active,
                enabled = option.enabled,
                role = Role.RadioButton,
                onClick = onSelect,
            )
            .alpha(if (option.enabled) 1f else 0.45f)
            .padding(horizontal = 10.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(5.dp, Alignment.CenterHorizontally),
    ) {
        if (option.visual != null) {
            option.visual.invoke()
        } else if (option.icon != null) {
            LindoIcon(imageVector = option.icon, size = 14.dp, tint = fg)
        }
        Text(
            text = option.label,
            color = fg,
            fontSize = lindoChromeSp(13f),
            fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

enum class LindoRadioIndicator { RADIO, CHECK }

@Immutable
data class LindoRadioOption<T>(
    val value: T,
    val label: String,
    /** Optional description; when omitted, row auto-centers vertically for a crisp single-line look. */
    val description: String? = null,
    val enabled: Boolean = true,
)

/**
 * Flat hairline-separated exclusive radio rows (`LD-RADIO-GROUP`, replaces nested bordered cards inside modals).
 * Automatically uses `Alignment.CenterVertically` when `description == null`, and `Alignment.Top` when present.
 */
@Composable
fun <T> LindoRadioGroup(
    options: List<LindoRadioOption<T>>,
    selected: T,
    onSelect: (T) -> Unit,
    modifier: Modifier = Modifier,
    indicator: LindoRadioIndicator = LindoRadioIndicator.RADIO,
    showDividers: Boolean = true,
    dense: Boolean = false,
) {
    val palette = LindoTheme.palette
    Column(modifier = modifier.fillMaxWidth().selectableGroup()) {
        options.forEachIndexed { idx, opt ->
            if (showDividers && idx > 0) LindoDivider(soft = true)
            val active = opt.value == selected
            val desc = opt.description
            val hasDesc = !desc.isNullOrEmpty()
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = if (hasDesc && !dense) 52.dp else LindoTokens.MobileMinHitTarget)
                    .background(if (active) palette.surface.selectedRowBg else Color.Transparent)
                    .selectable(
                        selected = active,
                        enabled = opt.enabled,
                        role = Role.RadioButton,
                        onClick = { onSelect(opt.value) },
                    )
                    .alpha(if (opt.enabled) 1f else 0.45f)
                    .padding(horizontal = 12.dp, vertical = if (dense) 8.dp else 10.dp),
                verticalAlignment = if (hasDesc) Alignment.Top else Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                if (indicator == LindoRadioIndicator.RADIO) {
                    Box(
                        modifier = Modifier
                            .then(if (hasDesc) Modifier.padding(top = 2.dp) else Modifier)
                            .size(16.dp)
                            .border(
                                width = 1.5.dp,
                                color = if (active) palette.accent else palette.surface.inkTertiary,
                                shape = CircleShape,
                            ),
                        contentAlignment = Alignment.Center,
                    ) {
                        if (active) {
                            Box(Modifier.size(8.dp).clip(CircleShape).background(palette.accent))
                        }
                    }
                }
                Column(
                    modifier = Modifier.weight(1f),
                    verticalArrangement = Arrangement.spacedBy(2.dp),
                ) {
                    Text(
                        text = opt.label,
                        color = when {
                            indicator == LindoRadioIndicator.CHECK && active -> palette.activeChipFg
                            active -> palette.surface.inkPrimary
                            else -> palette.surface.inkBody
                        },
                        fontSize = lindoReadingSp(14f),
                        fontWeight = FontWeight.Medium,
                    )
                    if (!desc.isNullOrEmpty()) {
                        Text(
                            text = desc,
                            color = palette.surface.inkTertiary,
                            fontSize = lindoMetaSp(12f),
                        )
                    }
                }
                if (indicator == LindoRadioIndicator.CHECK && active) {
                    LindoIcon(imageVector = LindoIcons.Check, size = 15.dp, tint = palette.accent)
                }
            }
        }
    }
}

@Immutable
data class LindoDiscreteStep(val value: Float, val label: String)

/**
 * Discrete step slider (`LD-SLIDER`):
 * Live local preview (`previewContent`) during drag, discrete tick markers, flanking edge labels, and commit on release.
 */
@Composable
fun LindoDiscreteSlider(
    steps: List<LindoDiscreteStep>,
    value: Float,
    onCommit: (Float) -> Unit,
    modifier: Modifier = Modifier,
    onPreviewChange: ((Float) -> Unit)? = null,
    label: String? = null,
    showLabels: Boolean = true,
    showTicks: Boolean = true,
    startLabel: String? = null,
    endLabel: String? = null,
    previewContent: (@Composable (Float) -> Unit)? = null,
    enabled: Boolean = true,
    testTag: String? = null,
) {
    if (steps.isEmpty()) return
    val palette = LindoTheme.palette
    val committedIndex = remember(steps, value) {
        steps.indices.minByOrNull { abs(steps[it].value - value) } ?: 0
    }
    var dragIndex by remember(committedIndex) { mutableStateOf<Int?>(null) }
    val displayIndex = dragIndex ?: committedIndex

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth()
            .alpha(if (enabled) 1f else 0.45f),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        if (!label.isNullOrEmpty()) {
            Text(
                text = label,
                color = palette.surface.inkSecondary,
                fontSize = lindoMetaSp(12.5f),
                fontWeight = FontWeight.Medium,
            )
        }
        if (previewContent != null) {
            previewContent(steps[displayIndex].value)
        }
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            if (!startLabel.isNullOrEmpty()) {
                Text(text = startLabel, color = palette.surface.inkTertiary, fontSize = lindoMetaSp(12f))
            }
            Column(modifier = Modifier.weight(1f)) {
                Slider(
                    value = displayIndex.toFloat(),
                    onValueChange = { raw ->
                        val idx = raw.roundToInt().coerceIn(0, steps.lastIndex)
                        dragIndex = idx
                        onPreviewChange?.invoke(steps[idx].value)
                    },
                    onValueChangeFinished = {
                        val idx = dragIndex ?: displayIndex
                        dragIndex = null
                        onCommit(steps[idx].value)
                    },
                    valueRange = 0f..steps.lastIndex.coerceAtLeast(1).toFloat(),
                    steps = (steps.size - 2).coerceAtLeast(0),
                    enabled = enabled,
                    colors = SliderDefaults.colors(
                        thumbColor = palette.accent,
                        activeTrackColor = palette.accent,
                        inactiveTrackColor = palette.surface.tonalPill,
                    ),
                )
                if (showTicks && steps.size >= 2) {
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(horizontal = 8.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        steps.indices.forEach { idx ->
                            Box(
                                modifier = Modifier
                                    .size(if (idx == displayIndex) 6.dp else 4.dp)
                                    .clip(CircleShape)
                                    .background(if (idx <= displayIndex) palette.accent else palette.surface.hairline),
                            )
                        }
                    }
                }
            }
            if (!endLabel.isNullOrEmpty()) {
                Text(text = endLabel, color = palette.surface.inkTertiary, fontSize = lindoMetaSp(12f))
            }
        }
        if (showLabels) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                steps.forEachIndexed { idx, step ->
                    val current = idx == displayIndex
                    Box(
                        modifier = Modifier
                            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                            .clip(palette.shape(LindoRadiusToken.XS))
                            .clickable(enabled = enabled, role = Role.Button) {
                                dragIndex = null
                                onPreviewChange?.invoke(step.value)
                                onCommit(step.value)
                            }
                            .padding(horizontal = 4.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            text = step.label,
                            color = if (current) palette.accent else palette.surface.inkTertiary,
                            fontSize = lindoMetaSp(12f),
                            fontWeight = if (current) FontWeight.SemiBold else FontWeight.Normal,
                        )
                    }
                }
            }
        }
    }
}

/** Compact 7-color swatch selector (`LD-SWATCH`) — square in lightweight mode, `48.dp` tap target. */
@Composable
fun LindoThemeSwatchPicker(
    selected: LindoBrandTheme,
    onSelect: (LindoBrandTheme) -> Unit,
    modifier: Modifier = Modifier,
    themes: List<LindoBrandTheme> = LindoBrandTheme.entries,
) {
    val palette = LindoTheme.palette
    val swatchShape = if (palette.isLightweight) RectangleShape else CircleShape
    Row(
        modifier = modifier
            .horizontalScroll(rememberScrollState())
            .selectableGroup(),
        horizontalArrangement = Arrangement.spacedBy(2.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        themes.forEach { theme ->
            val active = theme == selected
            Box(
                modifier = Modifier
                    .size(LindoTokens.MobilePreferredHitTarget)
                    .clip(swatchShape)
                    .semantics { contentDescription = theme.label }
                    .selectable(selected = active, role = Role.RadioButton, onClick = { onSelect(theme) }),
                contentAlignment = Alignment.Center,
            ) {
                Box(
                    modifier = Modifier
                        .size(30.dp)
                        .border(if (active) 1.5.dp else 0.dp, if (active) palette.accent else Color.Transparent, swatchShape),
                    contentAlignment = Alignment.Center,
                ) {
                    Box(
                        modifier = Modifier.size(22.dp).clip(swatchShape).background(theme.swatch),
                        contentAlignment = Alignment.Center,
                    ) {
                        if (active) {
                            LindoIcon(
                                imageVector = LindoIcons.Check,
                                size = 13.dp,
                                tint = if (theme.swatch.luminance() > 0.30f) theme.darkPublishFg else theme.lightPublishFg,
                            )
                        }
                    }
                }
            }
        }
    }
}
