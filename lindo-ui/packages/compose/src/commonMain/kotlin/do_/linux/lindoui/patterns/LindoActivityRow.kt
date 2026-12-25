package do_.linux.lindoui.patterns

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.tokens.LindoTokens

/**
 * Editorial flat hairline activity / bookmark / notification / PM row (`LD-ACTIVITY-ROW`):
 * - Matches `LindoListRow` styling (zero boxed card, optional unread tint & selected accent rail)
 * - 2-line clamped `title` & `excerpt`; omits null/blank `metaText`/`excerpt` without empty gaps
 * - Keeps `trailing` as a strict sibling OUTSIDE the clickable body so interactive trailing actions never nest
 */
@Composable
fun LindoActivityRow(
    title: String,
    modifier: Modifier = Modifier,
    metaText: String? = null,
    excerpt: String? = null,
    badgesSlot: (@Composable () -> Unit)? = null,
    leading: (@Composable () -> Unit)? = null,
    trailing: (@Composable () -> Unit)? = null,
    unread: Boolean = false,
    selected: Boolean = false,
    showDivider: Boolean = true,
    onClick: (() -> Unit)? = null,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val bg = when {
        selected -> palette.surface.selectedRowBg
        unread -> palette.accent.copy(alpha = palette.semantic.unreadRowTintAlpha)
        else -> Color.Transparent
    }
    val hasMeta = !metaText.isNullOrBlank()
    val hasExcerpt = !excerpt.isNullOrBlank()
    val multiLineBody = hasMeta || hasExcerpt || badgesSlot != null

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth(),
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .background(bg),
        ) {
            if (selected) {
                Box(modifier = Modifier.matchParentSize()) {
                    Box(
                        modifier = Modifier
                            .align(Alignment.CenterStart)
                            .padding(vertical = 8.dp)
                            .width(2.5.dp)
                            .fillMaxHeight()
                            .clip(RoundedCornerShape(topEnd = 2.dp, bottomEnd = 2.dp))
                            .background(palette.accent),
                    )
                }
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Row(
                    modifier = Modifier
                        .weight(1f)
                        .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.SettingRowMinHeight)
                        .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.body") else Modifier)
                        .then(
                            if (onClick != null) {
                                Modifier.clickable(role = Role.Button, onClick = onClick)
                            } else {
                                Modifier
                            },
                        )
                        .padding(
                            start = LindoTokens.PageHorizontalPadding,
                            end = if (trailing != null) 8.dp else LindoTokens.PageHorizontalPadding,
                            top = 12.dp,
                            bottom = 12.dp,
                        ),
                    verticalAlignment = if (multiLineBody) Alignment.Top else Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    if (leading != null) {
                        Box(modifier = if (multiLineBody) Modifier.padding(top = 2.dp) else Modifier) {
                            leading()
                        }
                    }
                    ActivityRowContentColumn(
                        title = title,
                        metaText = metaText,
                        excerpt = excerpt,
                        badgesSlot = badgesSlot,
                        unread = unread,
                        multiLineBody = multiLineBody,
                        modifier = Modifier.weight(1f),
                    )
                }

                if (trailing != null) {
                    Box(
                        modifier = Modifier.padding(end = LindoTokens.PageHorizontalPadding - 4.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        trailing()
                    }
                }
            }
        }

        if (showDivider) {
            LindoDivider(soft = true)
        }
    }
}

@Composable
private fun ActivityRowContentColumn(
    title: String,
    metaText: String?,
    excerpt: String?,
    badgesSlot: (@Composable () -> Unit)?,
    unread: Boolean,
    multiLineBody: Boolean,
    modifier: Modifier = Modifier,
) {
    val palette = LindoTheme.palette
    Column(
        modifier = modifier,
        verticalArrangement = Arrangement.spacedBy(if (multiLineBody) 4.dp else 0.dp),
    ) {
        if (!metaText.isNullOrBlank()) {
            Text(
                text = metaText,
                color = palette.surface.inkTertiary,
                fontSize = lindoMetaSp(12f),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        Text(
            text = title,
            color = palette.surface.inkPrimary,
            fontSize = lindoReadingSp(15f),
            fontWeight = if (unread) FontWeight.SemiBold else FontWeight.Medium,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
        )
        if (!excerpt.isNullOrBlank()) {
            Text(
                text = excerpt,
                color = palette.surface.inkSecondary,
                fontSize = lindoReadingSp(13.5f),
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
        }
        if (badgesSlot != null) {
            badgesSlot()
        }
    }
}
