package do_.linux.lindoui.patterns

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.forms.LindoDiscreteStep
import do_.linux.lindoui.forms.LindoSegmentOption
import do_.linux.lindoui.forms.LindoSegmentedControl
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoButton
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoButtonVariant
import do_.linux.lindoui.tokens.LindoFontScalePreset
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoThemePacks
import do_.linux.lindoui.tokens.LindoTokens
import do_.linux.lindoui.tokens.applying

enum class LindoReaderFontFamily(val label: String) {
    SYSTEM("系统"),
    SERIF("衬线"),
    MONO("等宽"),
}

enum class LindoReaderWidth(val label: String) {
    NARROW("窄版"),
    STANDARD("标准"),
    WIDE("宽版"),
}

enum class LindoReaderPaperTheme(val label: String) {
    THEME("跟随主题"),
    LIGHT("浅色"),
    SEPIA("护眼"),
    DARK("深色"),
}

private fun defaultTypographyFontSteps(): List<LindoDiscreteStep> =
    LindoFontScalePreset.entries.map { LindoDiscreteStep(value = it.scale, label = it.label) }

/**
 * Reader typography & paper-theme customization panel (`LD-TYPOGRAPHY-PANEL`):
 * - Uses `LindoSegmentedControl` for font family & reading width
 * - `A-` / step / `A+` controls with `>= 44.dp x 44.dp` targets and `tabular-nums`
 * - Paper theme swatches derived strictly from SSOT `LindoTokens.resolvePalette` + `LindoThemePacks.findById("warm_paper")`
 */
@Composable
fun LindoTypographyPanel(
    fontFamily: LindoReaderFontFamily,
    onFontFamilyChange: (LindoReaderFontFamily) -> Unit,
    fontStep: Int,
    onFontStepChange: (Int) -> Unit,
    readingWidth: LindoReaderWidth,
    onReadingWidthChange: (LindoReaderWidth) -> Unit,
    paperTheme: LindoReaderPaperTheme,
    onPaperThemeChange: (LindoReaderPaperTheme) -> Unit,
    modifier: Modifier = Modifier,
    fontSteps: List<LindoDiscreteStep> = defaultTypographyFontSteps(),
    showWidthControl: Boolean = true,
    onReset: (() -> Unit)? = null,
    resetLabel: String = "恢复默认",
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val safeSteps = if (fontSteps.isNotEmpty()) fontSteps else defaultTypographyFontSteps()
    val safeIndex = fontStep.coerceIn(0, safeSteps.lastIndex)
    val currentStep = safeSteps[safeIndex]

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(text = "字体", color = palette.surface.inkSecondary, fontSize = lindoMetaSp(12f), fontWeight = FontWeight.SemiBold)
            LindoSegmentedControl(
                options = LindoReaderFontFamily.entries.map { LindoSegmentOption(it, it.label) },
                selected = fontFamily,
                onSelect = onFontFamilyChange,
                fullWidth = true,
                testTag = testTag?.let { "$it.fontFamily" },
            )
        }

        TypographyFontStepRow(
            currentLabel = currentStep.label,
            stepIndex = safeIndex,
            maxIndex = safeSteps.lastIndex,
            onDecrement = { onFontStepChange((safeIndex - 1).coerceAtLeast(0)) },
            onIncrement = { onFontStepChange((safeIndex + 1).coerceAtMost(safeSteps.lastIndex)) },
            testTag = testTag,
        )

        if (showWidthControl) {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(text = "阅读宽度", color = palette.surface.inkSecondary, fontSize = lindoMetaSp(12f), fontWeight = FontWeight.SemiBold)
                LindoSegmentedControl(
                    options = LindoReaderWidth.entries.map { LindoSegmentOption(it, it.label) },
                    selected = readingWidth,
                    onSelect = onReadingWidthChange,
                    fullWidth = true,
                    testTag = testTag?.let { "$it.width" },
                )
            }
        }

        TypographyPaperThemeRow(
            selected = paperTheme,
            onSelect = onPaperThemeChange,
            testTag = testTag,
        )

        if (onReset != null) {
            LindoDivider(soft = true)
            Box(modifier = Modifier.fillMaxWidth(), contentAlignment = Alignment.CenterEnd) {
                LindoButton(
                    text = resetLabel,
                    onClick = onReset,
                    size = LindoButtonSize.SM,
                    variant = LindoButtonVariant.GHOST,
                    leadingIcon = LindoIcons.Undo,
                    testTag = testTag?.let { "$it.reset" },
                )
            }
        }
    }
}

@Composable
private fun TypographyFontStepRow(
    currentLabel: String,
    stepIndex: Int,
    maxIndex: Int,
    onDecrement: () -> Unit,
    onIncrement: () -> Unit,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    val btnShape = palette.shape(LindoRadiusToken.XS)
    val canDec = stepIndex > 0
    val canInc = stepIndex < maxIndex

    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(text = "字号", color = palette.surface.inkSecondary, fontSize = lindoMetaSp(12f), fontWeight = FontWeight.SemiBold)
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Box(
                modifier = Modifier
                    .weight(1f)
                    .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.stepDec") else Modifier)
                    .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                    .clip(btnShape)
                    .background(palette.surface.subtleSurface)
                    .border(LindoTokens.HairlineWidth, palette.surface.hairline, btnShape)
                    .clickable(enabled = canDec, role = Role.Button, onClick = onDecrement)
                    .alpha(if (canDec) 1f else 0.4f)
                    .semantics { contentDescription = "减小字号" },
                contentAlignment = Alignment.Center,
            ) {
                Text(text = "A-", color = palette.surface.inkPrimary, fontSize = lindoReadingSp(14f), fontWeight = FontWeight.SemiBold)
            }

            Box(
                modifier = Modifier.weight(1.1f),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = "$currentLabel (${stepIndex + 1}/${maxIndex + 1})",
                    color = palette.surface.inkPrimary,
                    style = TextStyle(fontSize = lindoMetaSp(12.5f), fontWeight = FontWeight.SemiBold, fontFeatureSettings = "tnum"),
                    maxLines = 1,
                )
            }

            Box(
                modifier = Modifier
                    .weight(1f)
                    .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.stepInc") else Modifier)
                    .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                    .clip(btnShape)
                    .background(palette.surface.subtleSurface)
                    .border(LindoTokens.HairlineWidth, palette.surface.hairline, btnShape)
                    .clickable(enabled = canInc, role = Role.Button, onClick = onIncrement)
                    .alpha(if (canInc) 1f else 0.4f)
                    .semantics { contentDescription = "增大字号" },
                contentAlignment = Alignment.Center,
            ) {
                Text(text = "A+", color = palette.surface.inkPrimary, fontSize = lindoReadingSp(14f), fontWeight = FontWeight.SemiBold)
            }
        }
    }
}

@Composable
private fun TypographyPaperThemeRow(
    selected: LindoReaderPaperTheme,
    onSelect: (LindoReaderPaperTheme) -> Unit,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    val lightPalette = remember { LindoTokens.resolvePalette(isDark = false) }
    val darkPalette = remember { LindoTokens.resolvePalette(isDark = true) }
    val sepiaPalette = remember {
        LindoTokens.resolvePalette(isDark = false).applying(LindoThemePacks.findById("warm_paper"))
    }
    val cellShape = palette.shape(LindoRadiusToken.XS)

    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(text = "纸色主题", color = palette.surface.inkSecondary, fontSize = lindoMetaSp(12f), fontWeight = FontWeight.SemiBold)
        Row(
            modifier = Modifier.fillMaxWidth().selectableGroup(),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            LindoReaderPaperTheme.entries.forEach { option ->
                val isSelected = option == selected
                val (swatchBg, swatchInk) = when (option) {
                    LindoReaderPaperTheme.THEME -> palette.surface.canvas to palette.surface.inkPrimary
                    LindoReaderPaperTheme.LIGHT -> lightPalette.surface.canvas to lightPalette.surface.inkPrimary
                    LindoReaderPaperTheme.SEPIA -> sepiaPalette.surface.canvas to sepiaPalette.surface.inkPrimary
                    LindoReaderPaperTheme.DARK -> darkPalette.surface.canvas to darkPalette.surface.inkPrimary
                }
                PaperThemeCell(
                    label = option.label,
                    swatchBg = swatchBg,
                    swatchInk = swatchInk,
                    selected = isSelected,
                    shape = cellShape,
                    onClick = { onSelect(option) },
                    testTag = testTag?.let { "$it.paper.${option.name.lowercase()}" },
                    modifier = Modifier.weight(1f),
                )
            }
        }
    }
}

@Composable
private fun PaperThemeCell(
    label: String,
    swatchBg: Color,
    swatchInk: Color,
    selected: Boolean,
    shape: androidx.compose.ui.graphics.Shape,
    onClick: () -> Unit,
    testTag: String?,
    modifier: Modifier,
) {
    val palette = LindoTheme.palette
    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
            .clip(shape)
            .background(if (selected) palette.activeChipBg else palette.surface.subtleSurface)
            .border(
                width = if (selected) 1.dp else LindoTokens.HairlineWidth,
                color = if (selected) palette.accent.copy(alpha = 0.65f) else palette.surface.hairline,
                shape = shape,
            )
            .selectable(selected = selected, role = Role.RadioButton, onClick = onClick)
            .semantics { this.selected = selected }
            .padding(horizontal = 4.dp, vertical = 6.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Box(
            modifier = Modifier
                .size(20.dp)
                .clip(if (palette.isLightweight) shape else CircleShape)
                .background(swatchBg)
                .border(LindoTokens.HairlineWidth, palette.surface.hairline, if (palette.isLightweight) shape else CircleShape),
            contentAlignment = Alignment.Center,
        ) {
            if (selected) {
                LindoIcon(imageVector = LindoIcons.Check, contentDescription = null, size = 11.dp, tint = swatchInk)
            }
        }
        Text(
            text = label,
            color = if (selected) palette.activeChipFg else palette.surface.inkSecondary,
            fontSize = lindoMetaSp(11f),
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}
