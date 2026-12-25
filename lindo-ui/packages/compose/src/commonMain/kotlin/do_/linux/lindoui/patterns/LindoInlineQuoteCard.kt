package do_.linux.lindoui.patterns

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoAvatar
import do_.linux.lindoui.primitives.LindoBadge
import do_.linux.lindoui.primitives.LindoBadgeTone
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

/**
 * Expandable parent-floor / reply quote card (`LD-INLINE-QUOTE`):
 * - Left `2.5.dp` rail + `subtleSurface` + `radius.sm` (lightweight `0`)
 * - Expand toggle & jump-to-source button are strict siblings (`>= 44.dp x 44.dp`, zero nested clickables)
 */
@Composable
fun LindoInlineQuoteCard(
    authorName: String,
    excerpt: String,
    modifier: Modifier = Modifier,
    authorUsername: String? = null,
    authorAvatar: String? = null,
    avatarContent: (@Composable (Modifier) -> Unit)? = null,
    isOp: Boolean = false,
    floorNumber: Int? = null,
    fullContent: String? = null,
    expandedContent: (@Composable () -> Unit)? = null,
    expandable: Boolean = !fullContent.isNullOrEmpty() || expandedContent != null,
    expanded: Boolean? = null,
    defaultExpanded: Boolean = false,
    onExpandedChange: ((Boolean) -> Unit)? = null,
    onJumpToSource: (() -> Unit)? = null,
    jumpLabel: String = "跳转原楼",
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    var internalExpanded by remember(defaultExpanded) { mutableStateOf(defaultExpanded) }
    val isExpanded = if (expandable) (expanded ?: internalExpanded) else false
    val shape = if (palette.isLightweight) {
        palette.shape(LindoRadiusToken.NONE)
    } else {
        RoundedCornerShape(topEnd = palette.radius.sm, bottomEnd = palette.radius.sm)
    }
    @Suppress("UNUSED_VARIABLE")
    val avatarUrlMeta = authorAvatar

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth()
            .clip(shape)
            .background(palette.surface.subtleSurface)
            .drawBehind {
                drawRect(color = palette.accent, topLeft = Offset.Zero, size = Size(2.5.dp.toPx(), size.height))
            }
            .padding(start = 12.dp, end = 6.dp, top = 4.dp, bottom = 8.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Row(
                modifier = Modifier
                    .weight(1f)
                    .padding(vertical = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                LindoAvatar(
                    name = authorName,
                    username = authorUsername ?: authorName,
                    size = 20.dp,
                    autoSiteRules = false,
                    imageContent = avatarContent,
                )
                Text(
                    text = authorName,
                    color = palette.surface.inkPrimary,
                    fontSize = lindoMetaSp(12.5f),
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                if (isOp) {
                    LindoBadge(tone = LindoBadgeTone.ACCENT, text = "楼主")
                }
                if (floorNumber != null && floorNumber > 0) {
                    Text(
                        text = "#$floorNumber",
                        color = palette.surface.inkTertiary,
                        style = TextStyle(fontSize = lindoMetaSp(12f), fontFeatureSettings = "tnum"),
                        maxLines = 1,
                    )
                }
            }

            if (expandable) {
                Box(
                    modifier = Modifier
                        .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.toggle") else Modifier)
                        .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                        .clip(palette.shape(LindoRadiusToken.XS))
                        .clickable(role = Role.Button) {
                            val next = !isExpanded
                            if (expanded == null) internalExpanded = next
                            onExpandedChange?.invoke(next)
                        }
                        .semantics {
                            contentDescription = if (isExpanded) "收起引用" else "展开引用"
                            stateDescription = if (isExpanded) "已展开" else "已收起"
                        },
                    contentAlignment = Alignment.Center,
                ) {
                    LindoIcon(
                        imageVector = if (isExpanded) LindoIcons.ChevronUp else LindoIcons.ChevronDown,
                        contentDescription = null,
                        size = 15.dp,
                        tint = palette.surface.inkSecondary,
                    )
                }
            }

            if (onJumpToSource != null) {
                Box(
                    modifier = Modifier
                        .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.jump") else Modifier)
                        .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                        .clip(palette.shape(LindoRadiusToken.XS))
                        .clickable(role = Role.Button, onClick = onJumpToSource)
                        .semantics { contentDescription = jumpLabel },
                    contentAlignment = Alignment.Center,
                ) {
                    LindoIcon(imageVector = LindoIcons.ArrowRight, contentDescription = null, size = 15.dp, tint = palette.accent)
                }
            }
        }

        Box(modifier = Modifier.fillMaxWidth().padding(end = 6.dp)) {
            if (isExpanded && expandedContent != null) {
                expandedContent()
            } else {
                val bodyText = if (isExpanded && !fullContent.isNullOrEmpty()) fullContent else excerpt
                Text(
                    text = bodyText,
                    color = palette.surface.inkSecondary,
                    fontSize = lindoReadingSp(13.5f),
                    lineHeight = lindoReadingSp(20f),
                    maxLines = if (isExpanded) Int.MAX_VALUE else 3,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}
