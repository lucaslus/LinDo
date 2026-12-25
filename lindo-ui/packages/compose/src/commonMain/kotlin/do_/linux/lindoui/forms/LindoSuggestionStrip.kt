package do_.linux.lindoui.forms

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoAvatar
import do_.linux.lindoui.primitives.LindoBadge
import do_.linux.lindoui.primitives.LindoBadgeTone
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoIconButton
import do_.linux.lindoui.primitives.LindoSpinner
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

enum class LindoSuggestionKind { MENTION, EMOJI, COMMAND, CUSTOM }
enum class LindoSuggestionPresentation { POPOVER, STRIP }

@Immutable
data class LindoSuggestionItem(
    val id: String,
    val label: String,
    val secondary: String? = null,
    val avatarSrc: String? = null,
    val badgeText: String? = null,
    val kind: LindoSuggestionKind = LindoSuggestionKind.CUSTOM,
)

/**
 * Autocomplete suggestion strip / popover (`LD-SUGGESTION-STRIP`) for `@mention`, `:emoji:`, and `/` commands:
 * - Mobile defaults to horizontal scrollable `STRIP` above keyboard (`>= 44.dp x 44.dp` targets)
 * - Supports `POPOVER` vertical listbox presentation with active highlight and optional dismiss trigger
 */
@Composable
fun LindoSuggestionStrip(
    items: List<LindoSuggestionItem>,
    onSelect: (LindoSuggestionItem) -> Unit,
    modifier: Modifier = Modifier,
    open: Boolean = items.isNotEmpty(),
    activeIndex: Int = 0,
    onActiveIndexChange: ((Int) -> Unit)? = null,
    onDismiss: (() -> Unit)? = null,
    presentation: LindoSuggestionPresentation = LindoSuggestionPresentation.STRIP,
    loading: Boolean = false,
    ariaLabel: String = "输入建议",
    testTag: String? = null,
) {
    if (!open || (!loading && items.isEmpty())) return
    val palette = LindoTheme.palette
    val safeActive = if (items.isEmpty()) -1 else activeIndex.coerceIn(0, items.lastIndex)
    val rootMod = modifier
        .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
        .fillMaxWidth()
        .semantics { contentDescription = ariaLabel }

    if (presentation == LindoSuggestionPresentation.POPOVER) {
        val shape = palette.shape(LindoRadiusToken.SM)
        Column(
            modifier = rootMod
                .clip(shape)
                .background(palette.surface.elevatedSurface)
                .border(LindoTokens.HairlineWidth, palette.surface.hairline, shape)
                .heightIn(max = 240.dp)
                .verticalScroll(rememberScrollState()),
        ) {
            if (loading) {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    LindoSpinner(size = 14.dp, color = palette.accent)
                    Text("加载建议中…", color = palette.surface.inkSecondary, fontSize = lindoMetaSp(12.5f))
                }
            } else {
                items.forEachIndexed { idx, item ->
                    if (idx > 0) LindoDivider(soft = true)
                    SuggestionPopoverRow(
                        item = item,
                        active = idx == safeActive,
                        onSelect = {
                            onActiveIndexChange?.invoke(idx)
                            onSelect(item)
                        },
                        testTag = testTag?.let { "$it.item.${item.id}" },
                    )
                }
            }
        }
        return
    }

    Row(
        modifier = rootMod
            .background(palette.surface.subtleSurface)
            .padding(horizontal = 8.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        if (loading) {
            LindoSpinner(size = 14.dp, color = palette.accent)
            Text("加载建议中…", color = palette.surface.inkSecondary, fontSize = lindoMetaSp(12f), modifier = Modifier.weight(1f))
        } else {
            Row(
                modifier = Modifier.weight(1f).horizontalScroll(rememberScrollState()),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                items.forEachIndexed { idx, item ->
                    SuggestionStripChip(
                        item = item,
                        active = idx == safeActive,
                        onSelect = {
                            onActiveIndexChange?.invoke(idx)
                            onSelect(item)
                        },
                        testTag = testTag?.let { "$it.item.${item.id}" },
                    )
                }
            }
        }
        if (onDismiss != null) {
            LindoIconButton(
                icon = LindoIcons.Close,
                contentDescription = "收起建议",
                size = LindoButtonSize.SM,
                onClick = onDismiss,
            )
        }
    }
}

@Composable
private fun SuggestionStripChip(
    item: LindoSuggestionItem,
    active: Boolean,
    onSelect: () -> Unit,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    val pillShape = if (palette.isLightweight) palette.shape(LindoRadiusToken.XS) else CircleShape
    Box(
        modifier = Modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
            .clickable(role = Role.Button, onClick = onSelect)
            .semantics { selected = active },
        contentAlignment = Alignment.Center,
    ) {
        Row(
            modifier = Modifier
                .clip(pillShape)
                .background(if (active) palette.activeChipBg else palette.surface.elevatedSurface)
                .border(
                    width = LindoTokens.HairlineWidth,
                    color = if (active) palette.accent else palette.surface.hairline,
                    shape = pillShape,
                )
                .padding(horizontal = 10.dp, vertical = 5.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(5.dp),
        ) {
            SuggestionKindLeading(item = item)
            Text(
                text = item.label,
                color = if (active) palette.activeChipFg else palette.surface.inkPrimary,
                fontSize = lindoMetaSp(12.5f),
                fontWeight = if (active) FontWeight.SemiBold else FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (!item.secondary.isNullOrBlank()) {
                Text(
                    text = item.secondary,
                    color = palette.surface.inkTertiary,
                    fontSize = lindoMetaSp(11.5f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            if (!item.badgeText.isNullOrBlank()) {
                LindoBadge(tone = LindoBadgeTone.NEUTRAL, text = item.badgeText)
            }
        }
    }
}

@Composable
private fun SuggestionPopoverRow(
    item: LindoSuggestionItem,
    active: Boolean,
    onSelect: () -> Unit,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    Row(
        modifier = Modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth()
            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
            .background(if (active) palette.surface.selectedRowBg else Color.Transparent)
            .clickable(role = Role.Button, onClick = onSelect)
            .semantics { selected = active }
            .padding(horizontal = 12.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        SuggestionKindLeading(item = item)
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(1.dp)) {
            Text(
                text = item.label,
                color = if (active) palette.accent else palette.surface.inkPrimary,
                fontSize = lindoReadingSp(13.5f),
                fontWeight = if (active) FontWeight.SemiBold else FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (!item.secondary.isNullOrBlank()) {
                Text(
                    text = item.secondary,
                    color = palette.surface.inkTertiary,
                    fontSize = lindoMetaSp(12f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        if (!item.badgeText.isNullOrBlank()) {
            LindoBadge(tone = LindoBadgeTone.NEUTRAL, text = item.badgeText)
        }
    }
}

@Composable
private fun SuggestionKindLeading(item: LindoSuggestionItem) {
    val palette = LindoTheme.palette
    when (item.kind) {
        LindoSuggestionKind.MENTION -> LindoAvatar(
            name = item.label.removePrefix("@"),
            username = item.label.removePrefix("@"),
            size = 18.dp,
            autoSiteRules = false,
        )
        LindoSuggestionKind.EMOJI -> LindoIcon(imageVector = LindoIcons.Smile, size = 14.dp, tint = palette.accent)
        LindoSuggestionKind.COMMAND -> LindoIcon(imageVector = LindoIcons.Terminal, size = 14.dp, tint = palette.accent)
        LindoSuggestionKind.CUSTOM -> Unit
    }
}
