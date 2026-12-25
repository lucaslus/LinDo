package do_.linux.lindoui.patterns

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
import androidx.compose.foundation.shape.CircleShape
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
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.layout.LindoMetricItem
import do_.linux.lindoui.layout.LindoMetricLayout
import do_.linux.lindoui.layout.LindoMetricStrip
import do_.linux.lindoui.primitives.LindoAvatar
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

@Immutable
data class LindoTopicParticipant(
    val username: String,
    val displayName: String? = null,
    val avatarSrc: String? = null,
    val postCount: Int? = null,
)

@Immutable
data class LindoTopicPopularLink(
    val url: String,
    val title: String,
    val domain: String? = null,
    val clicks: Int? = null,
)

/**
 * Topic overview strip (`LD-TOPIC-MAP`):
 * - Compact `radius.md` (`0` lw) `subtleSurface` strip matching real Lindo ReaderModeFeatures:
 *   - Row 1: inline tabular metrics (`LindoMetricStrip`) + right-aligned pill `"热门链接 (N)"` toggle (`accent` `Link` + `activeChipFg`)
 *   - Row 2: wrapped compact `CircleShape` (`0` lw) `cardSurface` avatar+count pills (`24.dp` `LindoAvatar` + tabular count)
 *   - Expanded links list separated by `0.5.dp` hairline
 */
@Composable
fun LindoTopicMapStrip(
    metrics: List<LindoMetricItem>,
    modifier: Modifier = Modifier,
    participants: List<LindoTopicParticipant> = emptyList(),
    onSelectParticipant: ((String) -> Unit)? = null,
    links: List<LindoTopicPopularLink> = emptyList(),
    onOpenLink: ((String) -> Unit)? = null,
    linksExpanded: Boolean? = null,
    defaultLinksExpanded: Boolean = false,
    onLinksExpandedChange: ((Boolean) -> Unit)? = null,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.MD)
    var internalLinksExpanded by remember { mutableStateOf(defaultLinksExpanded) }
    val isLinksExpanded = linksExpanded ?: internalLinksExpanded

    fun toggleLinks() {
        val next = !isLinksExpanded
        if (linksExpanded == null) internalLinksExpanded = next
        onLinksExpandedChange?.invoke(next)
    }

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth()
            .clip(shape)
            .background(palette.surface.subtleSurface)
            .border(LindoTokens.HairlineWidth, palette.surface.hairline, shape)
            .padding(horizontal = 14.dp, vertical = 10.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        if (metrics.isNotEmpty() || links.isNotEmpty()) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Box(modifier = Modifier.weight(1f)) {
                    if (metrics.isNotEmpty()) {
                        LindoMetricStrip(
                            items = metrics,
                            layout = LindoMetricLayout.INLINE,
                            testTag = testTag?.let { "$it.metrics" },
                        )
                    }
                }
                if (links.isNotEmpty()) {
                    TopicMapLinksTogglePill(
                        count = links.size,
                        expanded = isLinksExpanded,
                        onToggle = ::toggleLinks,
                        testTag = testTag?.let { "$it.linksToggle" },
                    )
                }
            }
        }

        if (participants.isNotEmpty()) {
            TopicMapParticipantsRow(
                participants = participants,
                onSelectParticipant = onSelectParticipant,
                testTag = testTag,
            )
        }

        if (links.isNotEmpty() && isLinksExpanded) {
            LindoDivider(soft = true)
            TopicMapLinksList(
                links = links,
                onOpenLink = onOpenLink,
                testTag = testTag,
            )
        }
    }
}

@Composable
private fun TopicMapLinksTogglePill(
    count: Int,
    expanded: Boolean,
    onToggle: () -> Unit,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    val pillShape = if (palette.isLightweight) RectangleShape else CircleShape
    Box(
        modifier = Modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
            .clip(pillShape)
            .clickable(role = Role.Button, onClick = onToggle),
        contentAlignment = Alignment.Center,
    ) {
        Row(
            modifier = Modifier
                .heightIn(min = 28.dp)
                .clip(pillShape)
                .background(if (expanded) palette.activeChipBg else palette.surface.cardSurface)
                .border(LindoTokens.HairlineWidth, palette.surface.hairline, pillShape)
                .padding(horizontal = 10.dp, vertical = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            LindoIcon(imageVector = LindoIcons.Link, size = 12.dp, tint = palette.accent)
            Text(
                text = "热门链接 ($count)",
                color = palette.activeChipFg,
                style = TextStyle(
                    fontSize = lindoMetaSp(11.5f),
                    fontWeight = FontWeight.Medium,
                    fontFeatureSettings = "tnum",
                ),
                maxLines = 1,
                softWrap = false,
            )
            LindoIcon(
                imageVector = if (expanded) LindoIcons.ChevronUp else LindoIcons.ChevronDown,
                size = 12.dp,
                tint = palette.activeChipFg,
            )
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun TopicMapParticipantsRow(
    participants: List<LindoTopicParticipant>,
    onSelectParticipant: ((String) -> Unit)?,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    val pillShape = if (palette.isLightweight) RectangleShape else CircleShape

    FlowRow(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp),
        itemVerticalAlignment = Alignment.CenterVertically,
    ) {
        participants.forEach { participant ->
            val label = participant.displayName?.takeIf { it.isNotBlank() } ?: participant.username
            val count = participant.postCount
            val a11yText = if (count != null && count > 0) "$label，$count 条回复" else label
            Box(
                modifier = Modifier
                    .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.participant.${participant.username}") else Modifier)
                    .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                    .clip(pillShape)
                    .then(
                        if (onSelectParticipant != null) {
                            Modifier.clickable(role = Role.Button) { onSelectParticipant(participant.username) }
                        } else {
                            Modifier
                        },
                    )
                    .semantics(mergeDescendants = true) { contentDescription = a11yText },
                contentAlignment = Alignment.Center,
            ) {
                Row(
                    modifier = Modifier
                        .clip(pillShape)
                        .background(palette.surface.cardSurface)
                        .border(LindoTokens.HairlineWidth, palette.surface.hairline, pillShape)
                        .padding(start = 3.dp, end = if (count != null && count > 0) 8.dp else 3.dp, top = 3.dp, bottom = 3.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp),
                ) {
                    LindoAvatar(
                        name = label,
                        username = participant.username,
                        size = 24.dp,
                    )
                    if (count != null && count > 0) {
                        Text(
                            text = count.toString(),
                            color = palette.surface.inkSecondary,
                            style = TextStyle(
                                fontSize = lindoMetaSp(11.5f),
                                fontWeight = FontWeight.Medium,
                                fontFeatureSettings = "tnum",
                            ),
                            maxLines = 1,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun TopicMapLinksList(
    links: List<LindoTopicPopularLink>,
    onOpenLink: ((String) -> Unit)?,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    Column(modifier = Modifier.fillMaxWidth()) {
        links.forEachIndexed { index, link ->
            if (index > 0) LindoDivider(soft = true)
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                    .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.link.$index") else Modifier)
                    .then(
                        if (onOpenLink != null) {
                            Modifier.clickable(role = Role.Button) { onOpenLink(link.url) }
                        } else {
                            Modifier
                        },
                    )
                    .padding(vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                LindoIcon(imageVector = LindoIcons.ExternalLink, size = 13.dp, tint = palette.surface.inkTertiary)
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = link.title,
                        color = palette.surface.inkPrimary,
                        fontSize = lindoReadingSp(13f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    if (!link.domain.isNullOrBlank()) {
                        Text(
                            text = link.domain,
                            color = palette.surface.inkTertiary,
                            fontSize = lindoMetaSp(11.5f),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
                val clicks = link.clicks
                if (clicks != null && clicks > 0) {
                    Text(
                        text = clicks.toString(),
                        color = palette.surface.inkTertiary,
                        style = TextStyle(
                            fontSize = lindoMetaSp(12f),
                            fontFeatureSettings = "tnum",
                        ),
                        maxLines = 1,
                    )
                }
            }
        }
    }
}
