package do_.linux.lindoui.patterns

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoIconButton
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoTokens

@Immutable
data class LindoReactionOption(
    val id: String,
    val emoji: String,
    val label: String? = null,
    val imageUrl: String? = null,
    val count: Int? = null,
)

/**
 * Quick emoji reaction tray (`LD-REACTION-PICKER`):
 * - Horizontal scrollable pill tray (`elevatedSurface` + `hairline` + pill/lightweight square)
 * - Highlights `selectedId` with `activeChipBg` + `accent` border and `selected` semantics
 * - Enforces `>= 44.dp x 44.dp` targets on every option and optional sibling close button
 */
@Composable
fun LindoReactionPicker(
    options: List<LindoReactionOption>,
    onSelect: (LindoReactionOption) -> Unit,
    modifier: Modifier = Modifier,
    selectedId: String? = null,
    onClose: (() -> Unit)? = null,
    glyphContent: (@Composable (LindoReactionOption) -> Unit)? = null,
    ariaLabel: String = "快捷表态",
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val trayShape = if (palette.isLightweight) RectangleShape else CircleShape

    Row(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .clip(trayShape)
            .background(palette.surface.subtleSurface)
            .border(LindoTokens.HairlineWidth, palette.surface.hairline, trayShape)
            .semantics { contentDescription = ariaLabel }
            .padding(horizontal = 6.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        Row(
            modifier = Modifier
                .weight(1f, fill = false)
                .horizontalScroll(rememberScrollState()),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            options.forEach { option ->
                ReactionOptionPill(
                    option = option,
                    isSelected = option.id == selectedId,
                    isLightweight = palette.isLightweight,
                    glyphContent = glyphContent,
                    testTag = testTag?.let { "$it.option.${option.id}" },
                    onClick = { onSelect(option) },
                )
            }
        }

        if (onClose != null) {
            LindoIconButton(
                icon = LindoIcons.Close,
                contentDescription = "关闭快捷表态",
                size = LindoButtonSize.SM,
                onClick = onClose,
                testTag = testTag?.let { "$it.close" },
            )
        }
    }
}

@Composable
private fun ReactionOptionPill(
    option: LindoReactionOption,
    isSelected: Boolean,
    isLightweight: Boolean,
    glyphContent: (@Composable (LindoReactionOption) -> Unit)?,
    testTag: String?,
    onClick: () -> Unit,
) {
    val palette = LindoTheme.palette
    val itemShape = if (isLightweight) RectangleShape else CircleShape
    val bg = if (isSelected) palette.activeChipBg else Color.Transparent
    val borderColor = if (isSelected) palette.accent.copy(alpha = 0.45f) else Color.Transparent
    val desc = buildList {
        add(option.label?.takeIf { it.isNotBlank() } ?: option.emoji)
        val count = option.count
        if (count != null && count > 0) add("$count")
        if (isSelected) add("已选择")
    }.joinToString("，")

    Row(
        modifier = Modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
            .clip(itemShape)
            .background(bg)
            .then(
                if (borderColor != Color.Transparent) {
                    Modifier.border(0.6.dp, borderColor, itemShape)
                } else {
                    Modifier
                },
            )
            .clickable(role = Role.Button, onClick = onClick)
            .semantics(mergeDescendants = true) {
                selected = isSelected
                contentDescription = desc
            }
            .padding(horizontal = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterHorizontally),
    ) {
        if (glyphContent != null) {
            Box(contentAlignment = Alignment.Center) { glyphContent(option) }
        } else {
            Text(
                text = option.emoji,
                fontSize = lindoReadingSp(18f),
                maxLines = 1,
            )
        }
        val count = option.count
        if (count != null && count > 0) {
            Text(
                text = count.toString(),
                color = if (isSelected) palette.accent else palette.surface.inkSecondary,
                style = TextStyle(
                    fontSize = lindoMetaSp(11.5f),
                    fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Medium,
                    fontFeatureSettings = "tnum",
                ),
                maxLines = 1,
            )
        }
    }
}
