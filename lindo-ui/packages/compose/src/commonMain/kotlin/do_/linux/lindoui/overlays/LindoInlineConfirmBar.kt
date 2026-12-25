package do_.linux.lindoui.overlays

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoButton
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoButtonVariant
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

/**
 * Inline confirmation strip (`LD-INLINE-CONFIRM`) avoiding modal-over-modal stacking:
 * - Uses `dangerBg`/`dangerBorder` when `destructive = true`, `subtleSurface`/`hairline` otherwise
 * - Wraps actions cleanly via `FlowRow` at `1.28x` max font scale
 * - Disables cancel and shows linear spinner on confirm button while `busy = true`
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun LindoInlineConfirmBar(
    message: String,
    onConfirm: () -> Unit,
    onCancel: () -> Unit,
    modifier: Modifier = Modifier,
    open: Boolean = true,
    description: String? = null,
    confirmLabel: String = "确认",
    cancelLabel: String = "取消",
    destructive: Boolean = true,
    busy: Boolean = false,
    testTag: String? = null,
) {
    if (!open) return
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.SM)
    val bg = if (destructive) palette.semantic.dangerBg else palette.surface.subtleSurface
    val borderColor = if (destructive) palette.semantic.dangerBorder else palette.surface.hairline
    val titleColor = if (destructive) palette.semantic.danger else palette.surface.inkPrimary
    val hasDesc = !description.isNullOrBlank()

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth()
            .clip(shape)
            .background(bg)
            .border(LindoTokens.HairlineWidth, borderColor, shape)
            .padding(horizontal = 12.dp, vertical = 10.dp)
            .semantics { liveRegion = LiveRegionMode.Polite },
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = if (hasDesc) Alignment.Top else Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            LindoIcon(
                imageVector = if (destructive) LindoIcons.AlertTriangle else LindoIcons.InfoCircle,
                size = 16.dp,
                tint = if (destructive) palette.semantic.danger else palette.accent,
                modifier = if (hasDesc) Modifier.padding(top = 2.dp) else Modifier,
            )
            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(if (hasDesc) 2.dp else 0.dp),
            ) {
                Text(
                    text = message,
                    color = titleColor,
                    fontSize = lindoReadingSp(13.5f),
                    fontWeight = FontWeight.Medium,
                )
                if (!description.isNullOrBlank()) {
                    Text(
                        text = description,
                        color = palette.surface.inkSecondary,
                        fontSize = lindoMetaSp(12f),
                    )
                }
            }
        }

        FlowRow(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.End),
            verticalArrangement = Arrangement.spacedBy(6.dp),
            itemVerticalAlignment = Alignment.CenterVertically,
        ) {
            LindoButton(
                text = cancelLabel,
                onClick = { if (!busy) onCancel() },
                variant = LindoButtonVariant.GHOST,
                size = LindoButtonSize.SM,
                enabled = !busy,
                testTag = testTag?.let { "$it.cancel" },
            )
            LindoButton(
                text = confirmLabel,
                onClick = { if (!busy) onConfirm() },
                variant = if (destructive) LindoButtonVariant.DANGER_SOLID else LindoButtonVariant.PRIMARY,
                size = LindoButtonSize.SM,
                loading = busy,
                enabled = !busy,
                testTag = testTag?.let { "$it.confirm" },
            )
        }
    }
}
