package do_.linux.lindoui.layout

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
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
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoBadge
import do_.linux.lindoui.primitives.LindoBadgeTone
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoTokens

@Immutable
data class LindoAccordionItem(
    val key: String,
    val title: String,
    val subtitle: String? = null,
    val summaryText: String? = null,
    val badgeText: String? = null,
    val disabled: Boolean = false,
)

/**
 * Multi-item flat hairline accordion (`LD-ACCORDION`, supports `LD-193` secondary settings groups & FAQ groups):
 * - Flat hairline-separated list (never stacked bordered cards)
 * - Controlled (`expandedKeys` + `onExpandedKeysChange`) or uncontrolled (`defaultExpandedKeys`)
 * - Respects `reduceMotion` and auto-centers vertically when `subtitle == null`
 */
@Composable
fun LindoAccordion(
    items: List<LindoAccordionItem>,
    modifier: Modifier = Modifier,
    expandedKeys: Set<String>? = null,
    defaultExpandedKeys: Set<String> = emptySet(),
    onExpandedKeysChange: ((Set<String>) -> Unit)? = null,
    allowMultiple: Boolean = true,
    showDividers: Boolean = true,
    testTag: String? = null,
    itemContent: (@Composable (LindoAccordionItem) -> Unit)? = null,
) {
    var internalKeys by remember(defaultExpandedKeys) { mutableStateOf(defaultExpandedKeys) }
    val activeKeys = expandedKeys ?: internalKeys

    fun toggleKey(key: String) {
        val next = if (key in activeKeys) {
            activeKeys - key
        } else if (allowMultiple) {
            activeKeys + key
        } else {
            setOf(key)
        }
        if (expandedKeys == null) internalKeys = next
        onExpandedKeysChange?.invoke(next)
    }

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth(),
    ) {
        items.forEachIndexed { idx, item ->
            if (showDividers && idx > 0) LindoDivider(soft = true)
            AccordionRowSection(
                item = item,
                expanded = item.key in activeKeys,
                onToggle = { toggleKey(item.key) },
                itemContent = itemContent,
                testTag = testTag?.let { "$it.${item.key}" },
            )
        }
    }
}

@Composable
private fun AccordionRowSection(
    item: LindoAccordionItem,
    expanded: Boolean,
    onToggle: () -> Unit,
    itemContent: (@Composable (LindoAccordionItem) -> Unit)?,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    val reduceMotion = LindoTheme.reduceMotion
    val sub = item.subtitle
    val hasSub = !sub.isNullOrEmpty()

    Column(modifier = Modifier.fillMaxWidth()) {
        Row(
            modifier = Modifier
                .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
                .fillMaxWidth()
                .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.SettingRowMinHeight)
                .clickable(enabled = !item.disabled, role = Role.Button, onClick = onToggle)
                .alpha(if (item.disabled) 0.45f else 1f)
                .semantics { stateDescription = if (expanded) "已展开" else "已收起" }
                .padding(horizontal = LindoTokens.PageHorizontalPadding, vertical = 12.dp),
            verticalAlignment = if (hasSub) Alignment.Top else Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(if (hasSub) 2.dp else 0.dp),
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Text(
                        text = item.title,
                        color = palette.surface.inkPrimary,
                        fontSize = lindoReadingSp(15f),
                        fontWeight = FontWeight.Medium,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f, fill = false),
                    )
                    if (!item.badgeText.isNullOrEmpty()) {
                        LindoBadge(tone = LindoBadgeTone.ACCENT, text = item.badgeText)
                    }
                }
                if (!sub.isNullOrEmpty()) {
                    Text(
                        text = sub,
                        color = palette.surface.inkTertiary,
                        fontSize = lindoMetaSp(12f),
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
            LindoIcon(
                imageVector = if (expanded) LindoIcons.ChevronUp else LindoIcons.ChevronDown,
                contentDescription = null,
                size = 14.dp,
                tint = palette.surface.inkTertiary,
                modifier = if (hasSub) Modifier.padding(top = 3.dp) else Modifier,
            )
        }

        AnimatedVisibility(
            visible = expanded,
            enter = if (reduceMotion) EnterTransition.None else expandVertically(expandFrom = Alignment.Top) + fadeIn(),
            exit = if (reduceMotion) ExitTransition.None else shrinkVertically(shrinkTowards = Alignment.Top) + fadeOut(),
        ) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(start = LindoTokens.PageHorizontalPadding, end = LindoTokens.PageHorizontalPadding, bottom = 12.dp),
            ) {
                if (itemContent != null) {
                    itemContent(item)
                } else if (!item.summaryText.isNullOrEmpty()) {
                    Text(
                        text = item.summaryText,
                        color = palette.surface.inkSecondary,
                        fontSize = lindoReadingSp(13.5f),
                        lineHeight = lindoReadingSp(20f),
                    )
                }
            }
        }
    }
}
