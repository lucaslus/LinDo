package do_.linux.lindoui.primitives

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoChromeSp
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

enum class LindoButtonVariant { PRIMARY, TONAL, GHOST, DANGER, DANGER_SOLID }
enum class LindoButtonSize { SM, MD }

/**
 * Canonical Lindo Button (`LD-BTN`):
 * - `xs(6.dp)` / lightweight `0.dp` radius (never pill-shaped dialog footers)
 * - Minimum `44.dp` accessible mobile hit height with compact visual inner height
 * - Single-line `maxLines = 1`, `TextOverflow.Ellipsis` protection
 * - Linear `LindoSpinner` when `loading = true`
 */
@Composable
fun LindoButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    variant: LindoButtonVariant = LindoButtonVariant.TONAL,
    size: LindoButtonSize = LindoButtonSize.MD,
    leadingIcon: ImageVector? = null,
    trailingIcon: ImageVector? = null,
    loading: Boolean = false,
    enabled: Boolean = true,
    fullWidth: Boolean = false,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val interactive = enabled && !loading
    val shape = palette.shape(LindoRadiusToken.XS)

    val bg = when (variant) {
        LindoButtonVariant.PRIMARY -> palette.publishBg
        LindoButtonVariant.TONAL -> palette.surface.subtleSurface
        LindoButtonVariant.GHOST -> Color.Transparent
        LindoButtonVariant.DANGER -> palette.semantic.dangerBg
        LindoButtonVariant.DANGER_SOLID -> palette.semantic.danger
    }
    val fg = when (variant) {
        LindoButtonVariant.PRIMARY -> palette.publishFg
        LindoButtonVariant.TONAL -> palette.surface.inkPrimary
        LindoButtonVariant.GHOST -> palette.surface.inkPrimary
        LindoButtonVariant.DANGER -> palette.semantic.danger
        LindoButtonVariant.DANGER_SOLID -> palette.semantic.onDanger
    }
    val borderColor = when (variant) {
        LindoButtonVariant.TONAL -> palette.surface.hairline
        LindoButtonVariant.DANGER -> palette.semantic.dangerBorder
        else -> Color.Transparent
    }
    val innerPad = if (size == LindoButtonSize.SM) {
        PaddingValues(horizontal = 10.dp, vertical = 6.dp)
    } else {
        PaddingValues(horizontal = 14.dp, vertical = 8.dp)
    }

    Box(
        modifier = modifier
            .then(if (testTag != null) Modifier.testTag(testTag) else Modifier)
            .then(if (fullWidth) Modifier.fillMaxWidth() else Modifier)
            .heightIn(min = LindoTokens.MobileMinHitTarget)
            .clip(shape)
            .clickable(enabled = interactive, role = Role.Button, onClick = onClick)
            .alpha(if (interactive) 1f else 0.45f),
        contentAlignment = Alignment.Center,
    ) {
        Row(
            modifier = Modifier
                .then(if (fullWidth) Modifier.fillMaxWidth() else Modifier)
                .heightIn(min = if (size == LindoButtonSize.SM) 32.dp else 36.dp)
                .clip(shape)
                .background(bg)
                .then(if (borderColor != Color.Transparent) Modifier.border(LindoTokens.HairlineWidth, borderColor, shape) else Modifier)
                .padding(innerPad),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
        ) {
            if (loading) {
                LindoSpinner(size = 14.dp, color = fg)
            } else if (leadingIcon != null) {
                LindoIcon(imageVector = leadingIcon, size = 15.dp, tint = fg)
            }
            Text(
                text = text,
                color = fg,
                fontSize = lindoChromeSp(13.5f),
                fontWeight = FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (!loading && trailingIcon != null) {
                LindoIcon(imageVector = trailingIcon, size = 15.dp, tint = fg)
            }
        }
    }
}

enum class LindoIconButtonTone { DEFAULT, ACCENT, DANGER, ON_DARK }

/** Canonical IconButton (`LD-ICON-BTN`) enforcing `>= 44.dp` mobile tap target. */
@Composable
fun LindoIconButton(
    icon: ImageVector,
    contentDescription: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    size: LindoButtonSize = LindoButtonSize.MD,
    tone: LindoIconButtonTone = LindoIconButtonTone.DEFAULT,
    active: Boolean = false,
    enabled: Boolean = true,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.XS)
    val tint = when {
        tone == LindoIconButtonTone.ON_DARK -> LindoTokens.OnDarkInk
        tone == LindoIconButtonTone.DANGER -> palette.semantic.danger
        active || tone == LindoIconButtonTone.ACCENT -> palette.accent
        else -> palette.surface.inkSecondary
    }
    Box(
        modifier = modifier
            .then(if (testTag != null) Modifier.testTag(testTag) else Modifier)
            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
            .clip(shape)
            .background(if (active) palette.activeChipBg else Color.Transparent)
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .semantics { this.contentDescription = contentDescription }
            .alpha(if (enabled) 1f else 0.45f),
        contentAlignment = Alignment.Center,
    ) {
        LindoIcon(
            imageVector = icon,
            contentDescription = null,
            size = if (size == LindoButtonSize.SM) 16.dp else 18.dp,
            tint = tint,
        )
    }
}
