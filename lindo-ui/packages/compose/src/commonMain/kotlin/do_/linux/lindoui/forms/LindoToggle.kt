package do_.linux.lindoui.forms

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

/**
 * Canonical Switch (`LD-SWITCH`):
 * - Supports bare switch OR inline `label` + optional `description`
 * - Auto-centers vertically (`Alignment.CenterVertically`) when `description == null`
 */
@Composable
fun LindoSwitch(
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
    label: String? = null,
    description: String? = null,
    showLabel: Boolean = false,
    enabled: Boolean = true,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val hasDesc = !description.isNullOrEmpty()
    val renderText = showLabel || hasDesc

    if (!renderText) {
        Box(
            modifier = modifier
                .then(if (testTag != null) Modifier.testTag(testTag) else Modifier)
                .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                .toggleable(value = checked, enabled = enabled, role = Role.Switch, onValueChange = onCheckedChange)
                .alpha(if (enabled) 1f else 0.45f)
                .semantics { if (!label.isNullOrEmpty()) contentDescription = label },
            contentAlignment = Alignment.Center,
        ) {
            LindoSwitchTrack(checked = checked)
        }
        return
    }

    Row(
        modifier = modifier
            .then(if (testTag != null) Modifier.testTag(testTag) else Modifier)
            .heightIn(min = LindoTokens.MobileMinHitTarget)
            .clip(palette.shape(LindoRadiusToken.XS))
            .toggleable(value = checked, enabled = enabled, role = Role.Switch, onValueChange = onCheckedChange)
            .alpha(if (enabled) 1f else 0.45f)
            .padding(horizontal = 4.dp, vertical = 4.dp),
        verticalAlignment = if (hasDesc) Alignment.Top else Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        LindoSwitchTrack(
            checked = checked,
            modifier = if (hasDesc) Modifier.padding(top = 2.dp) else Modifier,
        )
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            if (!label.isNullOrEmpty()) {
                Text(text = label, color = palette.surface.inkPrimary, fontSize = lindoReadingSp(14f))
            }
            if (!description.isNullOrEmpty()) {
                Text(text = description, color = palette.surface.inkTertiary, fontSize = lindoMetaSp(12f))
            }
        }
    }
}

/** Visual-only switch track shared with `LindoActionSheet` toggle rows (zero duplicate `Role.Switch`). */
@Composable
internal fun LindoSwitchTrack(
    checked: Boolean,
    modifier: Modifier = Modifier,
) {
    val palette = LindoTheme.palette
    val reduceMotion = LindoTheme.reduceMotion
    val trackColor by animateColorAsState(
        targetValue = if (checked) palette.accent else palette.surface.tonalPill,
        animationSpec = if (reduceMotion) snap() else tween(140),
        label = "lindoSwitchTrack",
    )
    val thumbOffset by animateDpAsState(
        targetValue = if (checked) 16.dp else 0.dp,
        animationSpec = if (reduceMotion) snap() else tween(140),
        label = "lindoSwitchThumb",
    )
    Box(
        modifier = modifier
            .size(width = 38.dp, height = 22.dp)
            .clip(CircleShape)
            .background(trackColor)
            .padding(2.dp),
        contentAlignment = Alignment.CenterStart,
    ) {
        Box(
            modifier = Modifier
                .offset(x = thumbOffset)
                .size(18.dp)
                .clip(CircleShape)
                .background(if (checked) palette.publishFg else palette.surface.elevatedSurface),
        )
    }
}

/**
 * Custom semantic Checkbox (`LD-CHECKBOX`):
 * - Unchecked border `1.25.dp inkTertiary` (matches production `.lindo-settings-check`)
 * - Auto-centers vertically when `description == null`, top-aligns when `description != null`
 */
@Composable
fun LindoCheckbox(
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
    label: String? = null,
    description: String? = null,
    indeterminate: Boolean = false,
    enabled: Boolean = true,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val hasDesc = !description.isNullOrEmpty()
    val filled = checked || indeterminate
    val boxShape = palette.shape(LindoRadiusToken.XS)

    Row(
        modifier = modifier
            .then(if (testTag != null) Modifier.testTag(testTag) else Modifier)
            .heightIn(min = LindoTokens.MobileMinHitTarget)
            .clip(boxShape)
            .toggleable(value = checked, enabled = enabled, role = Role.Checkbox, onValueChange = onCheckedChange)
            .alpha(if (enabled) 1f else 0.45f)
            .padding(horizontal = 4.dp, vertical = 4.dp),
        verticalAlignment = if (hasDesc) Alignment.Top else Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Box(
            modifier = Modifier
                .then(if (hasDesc) Modifier.padding(top = 2.dp) else Modifier)
                .size(18.dp)
                .clip(boxShape)
                .background(if (filled) palette.accent else palette.surface.subtleSurface)
                .border(
                    width = 1.25.dp,
                    color = if (filled) palette.accent else palette.surface.inkTertiary,
                    shape = boxShape,
                ),
            contentAlignment = Alignment.Center,
        ) {
            when {
                indeterminate -> Box(Modifier.size(width = 9.dp, height = 2.dp).background(palette.publishFg))
                checked -> LindoIcon(imageVector = LindoIcons.Check, size = 12.dp, tint = palette.publishFg)
            }
        }
        if (!label.isNullOrEmpty() || hasDesc) {
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                if (!label.isNullOrEmpty()) {
                    Text(text = label, color = palette.surface.inkPrimary, fontSize = lindoReadingSp(14f))
                }
                if (!description.isNullOrEmpty()) {
                    Text(text = description, color = palette.surface.inkTertiary, fontSize = lindoMetaSp(12f))
                }
            }
        }
    }
}
