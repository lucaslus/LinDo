package do_.linux.lindoui.patterns

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoBadge
import do_.linux.lindoui.primitives.LindoBadgeTone
import do_.linux.lindoui.primitives.LindoUserTitleTag
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

/**
 * Adaptive 1-line / 2-line post floor header (`LD-POST-HEADER`):
 * - Measures trailing `#floorNumber · timestamp` + `edited` + `trailing` first; wraps cleanly to a 2nd line
 *   whenever remaining width for the author drops below `108.dp` (~7 CJK glyphs)
 * - Renders secondary identity (`@username`, `titleTag`) in a wrapping `FlowRow`
 * - All interactive controls (`onAuthorClick`, `onInspectRevisions`, `trailing`) are strict siblings (`>= 44.dp x 44.dp`)
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun LindoPostHeaderLine(
    authorName: String,
    modifier: Modifier = Modifier,
    authorUsername: String? = null,
    isOp: Boolean = false,
    titleTag: String? = null,
    merchantGroupTitle: Boolean = false,
    floorNumber: Int? = null,
    timestamp: String? = null,
    edited: Boolean = false,
    onAuthorClick: (() -> Unit)? = null,
    onInspectRevisions: (() -> Unit)? = null,
    trailing: (@Composable RowScope.() -> Unit)? = null,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val cleanHandle = authorUsername?.trim()?.trimStart('@')?.trim().orEmpty()
    val showHandle = cleanHandle.isNotEmpty() && !cleanHandle.equals(authorName.trim(), ignoreCase = true)
    val hasSecondaryLine = showHandle || !titleTag.isNullOrBlank()
    val hasMeta = (floorNumber != null && floorNumber > 0) || !timestamp.isNullOrBlank() || edited || trailing != null

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        if (!hasMeta) {
            PostHeaderAuthorCluster(
                authorName = authorName,
                isOp = isOp,
                onAuthorClick = onAuthorClick,
                testTag = testTag?.let { "$it.author" },
            )
        } else {
            AdaptiveAuthorMetaLine(
                author = {
                    PostHeaderAuthorCluster(
                        authorName = authorName,
                        isOp = isOp,
                        onAuthorClick = onAuthorClick,
                        testTag = testTag?.let { "$it.author" },
                    )
                },
                meta = {
                    PostHeaderMetaCluster(
                        floorNumber = floorNumber,
                        timestamp = timestamp,
                        edited = edited,
                        onInspectRevisions = onInspectRevisions,
                        trailing = trailing,
                        testTag = testTag,
                    )
                },
            )
        }

        if (hasSecondaryLine) {
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalArrangement = Arrangement.spacedBy(2.dp),
                itemVerticalAlignment = Alignment.CenterVertically,
            ) {
                if (showHandle) {
                    Text(
                        text = "@$cleanHandle",
                        color = palette.surface.inkTertiary,
                        fontSize = lindoMetaSp(12f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                if (!titleTag.isNullOrBlank()) {
                    LindoUserTitleTag(title = titleTag, merchantGroupTitle = merchantGroupTitle)
                }
            }
        }
    }
}

@Composable
private fun AdaptiveAuthorMetaLine(
    author: @Composable () -> Unit,
    meta: @Composable () -> Unit,
) {
    Layout(
        modifier = Modifier.fillMaxWidth(),
        content = {
            author()
            meta()
        },
    ) { measurables, constraints ->
        val maxW = constraints.maxWidth
        val gapPx = 8.dp.roundToPx()
        val minAuthorPx = 108.dp.roundToPx()
        val loose = constraints.copy(minWidth = 0, minHeight = 0)
        val metaPlaceable = measurables[1].measure(loose)
        val remaining = maxW - metaPlaceable.width - gapPx
        val stacked = remaining < minAuthorPx
        val authorMaxW = if (stacked) maxW else remaining.coerceAtLeast(0)
        val authorPlaceable = measurables[0].measure(loose.copy(maxWidth = authorMaxW))
        val stackGapPx = 2.dp.roundToPx()
        val totalHeight = if (stacked) {
            authorPlaceable.height + stackGapPx + metaPlaceable.height
        } else {
            maxOf(authorPlaceable.height, metaPlaceable.height)
        }
        layout(maxW, totalHeight) {
            if (stacked) {
                authorPlaceable.placeRelative(0, 0)
                metaPlaceable.placeRelative(0, authorPlaceable.height + stackGapPx)
            } else {
                authorPlaceable.placeRelative(0, (totalHeight - authorPlaceable.height) / 2)
                metaPlaceable.placeRelative(maxW - metaPlaceable.width, (totalHeight - metaPlaceable.height) / 2)
            }
        }
    }
}

@Composable
private fun PostHeaderAuthorCluster(
    authorName: String,
    isOp: Boolean,
    onAuthorClick: (() -> Unit)?,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Box(
            modifier = Modifier
                .weight(1f, fill = false)
                .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
                .then(
                    if (onAuthorClick != null) {
                        Modifier
                            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                            .clip(palette.shape(LindoRadiusToken.XS))
                            .clickable(role = Role.Button, onClick = onAuthorClick)
                    } else {
                        Modifier
                    },
                ),
            contentAlignment = Alignment.CenterStart,
        ) {
            Text(
                text = authorName,
                color = palette.surface.inkPrimary,
                fontSize = lindoReadingSp(14.5f),
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        if (isOp) {
            LindoBadge(tone = LindoBadgeTone.ACCENT, text = "楼主")
        }
    }
}

@Composable
private fun PostHeaderMetaCluster(
    floorNumber: Int?,
    timestamp: String?,
    edited: Boolean,
    onInspectRevisions: (() -> Unit)?,
    trailing: (@Composable RowScope.() -> Unit)?,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    val floorAndTime = buildList {
        if (floorNumber != null && floorNumber > 0) add("#$floorNumber")
        if (!timestamp.isNullOrBlank()) add(timestamp)
    }.joinToString(" · ")

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        if (floorAndTime.isNotEmpty()) {
            Text(
                text = floorAndTime,
                color = palette.surface.inkTertiary,
                style = TextStyle(fontSize = lindoMetaSp(12f), fontFeatureSettings = "tnum"),
                maxLines = 1,
                softWrap = false,
            )
        }
        if (edited) {
            if (onInspectRevisions != null) {
                Box(
                    modifier = Modifier
                        .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.edited") else Modifier)
                        .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                        .clip(palette.shape(LindoRadiusToken.XS))
                        .clickable(role = Role.Button, onClick = onInspectRevisions)
                        .semantics { contentDescription = "查看编辑历史" },
                    contentAlignment = Alignment.Center,
                ) {
                    LindoIcon(imageVector = LindoIcons.Edit, contentDescription = null, size = 13.dp, tint = palette.surface.inkTertiary)
                }
            } else {
                LindoIcon(imageVector = LindoIcons.Edit, contentDescription = "已编辑", size = 12.dp, tint = palette.surface.inkTertiary)
            }
        }
        trailing?.invoke(this)
    }
}
