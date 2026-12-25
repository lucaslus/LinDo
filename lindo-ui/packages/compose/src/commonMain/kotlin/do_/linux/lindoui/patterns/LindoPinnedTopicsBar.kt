package do_.linux.lindoui.patterns

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.RectangleShape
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
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoBadge
import do_.linux.lindoui.primitives.LindoBadgeKind
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoTokens

@Immutable
data class LindoPinnedTopicItem(
    val id: String,
    val title: String,
    val unread: Boolean = false,
    val category: String? = null,
    val timeAgo: String? = null,
)

/**
 * Collapsible pinned topics strip (`LD-PINNED-BAR`):
 * - Renders nothing when `items.isEmpty()`
 * - Collapsed shows `PinFilled` + `${items.size} $pinnedLabel` + first title + unread dot + chevron
 * - Expanded reveals flat hairline list of `>= 44.dp` rows respecting `reduceMotion`
 */
@Composable
fun LindoPinnedTopicsBar(
    items: List<LindoPinnedTopicItem>,
    onSelect: (LindoPinnedTopicItem) -> Unit,
    modifier: Modifier = Modifier,
    expanded: Boolean? = null,
    defaultExpanded: Boolean = false,
    onExpandedChange: ((Boolean) -> Unit)? = null,
    pinnedLabel: String = "置顶",
    showDivider: Boolean = true,
    testTag: String? = null,
) {
    if (items.isEmpty()) return
    val palette = LindoTheme.palette
    val reduceMotion = LindoTheme.reduceMotion
    var internalExpanded by remember { mutableStateOf(defaultExpanded) }
    val isExpanded = expanded ?: internalExpanded
    val hasUnread = items.any { it.unread }
    val firstTitle = items.first().title

    fun toggleExpanded() {
        val next = !isExpanded
        if (expanded == null) internalExpanded = next
        onExpandedChange?.invoke(next)
    }

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth()
            .background(palette.surface.subtleSurface),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.header") else Modifier)
                .clickable(role = Role.Button, onClick = ::toggleExpanded)
                .semantics(mergeDescendants = true) {
                    val stateText = if (isExpanded) "已展开" else "已折叠"
                    contentDescription = "${items.size} 条$pinnedLabel，$stateText"
                }
                .padding(horizontal = LindoTokens.PageHorizontalPadding, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            val tagShape = if (palette.isLightweight) RectangleShape else RoundedCornerShape(5.dp)
            Row(
                modifier = Modifier
                    .clip(tagShape)
                    .background(palette.surface.tonalPill.copy(alpha = 0.55f))
                    .border(LindoTokens.HairlineWidth, palette.surface.hairline, tagShape)
                    .padding(horizontal = 6.dp, vertical = 2.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                LindoIcon(imageVector = LindoIcons.Pin, size = 12.dp, tint = palette.surface.inkTertiary)
                Text(
                    text = "${items.size} $pinnedLabel",
                    color = palette.surface.inkSecondary,
                    fontSize = lindoMetaSp(11.5f),
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                )
            }
            if (!isExpanded) {
                Text(
                    text = firstTitle,
                    color = palette.surface.inkSecondary,
                    fontSize = lindoReadingSp(13.5f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
            } else {
                Text(
                    text = "",
                    modifier = Modifier.weight(1f),
                )
            }
            if (!isExpanded && hasUnread) {
                Box(
                    modifier = Modifier
                        .size(5.5.dp)
                        .clip(CircleShape)
                        .background(palette.semantic.unreadDot),
                )
            }
            LindoIcon(
                imageVector = if (isExpanded) LindoIcons.ChevronUp else LindoIcons.ChevronDown,
                size = 14.dp,
                tint = palette.surface.inkTertiary,
            )
        }

        AnimatedVisibility(
            visible = isExpanded,
            enter = if (reduceMotion) EnterTransition.None else fadeIn() + expandVertically(),
            exit = if (reduceMotion) ExitTransition.None else fadeOut() + shrinkVertically(),
        ) {
            Column(modifier = Modifier.fillMaxWidth()) {
                items.forEach { item ->
                    LindoDivider(soft = true)
                    PinnedTopicEntryRow(
                        item = item,
                        testTag = testTag?.let { "$it.item.${item.id}" },
                        onClick = { onSelect(item) },
                    )
                }
            }
        }

        if (showDivider) {
            LindoDivider(soft = true)
        }
    }
}

@Composable
private fun PinnedTopicEntryRow(
    item: LindoPinnedTopicItem,
    testTag: String?,
    onClick: () -> Unit,
) {
    val palette = LindoTheme.palette
    val meta = listOfNotNull(
        item.category?.takeIf { it.isNotBlank() },
        item.timeAgo?.takeIf { it.isNotBlank() },
    ).joinToString(" · ")

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = LindoTokens.PageHorizontalPadding, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        if (item.unread) {
            LindoBadge(kind = LindoBadgeKind.DOT)
        }
        Text(
            text = item.title,
            color = palette.surface.inkPrimary,
            fontSize = lindoReadingSp(13.5f),
            fontWeight = if (item.unread) FontWeight.Medium else FontWeight.Normal,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f, fill = false),
        )
        if (meta.isNotEmpty()) {
            Text(
                text = meta,
                color = palette.surface.inkTertiary,
                fontSize = lindoMetaSp(11.5f),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}
