package do_.linux.lindoui.patterns

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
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
import androidx.compose.ui.semantics.selected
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
import do_.linux.lindoui.overlays.LindoEmptyState
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoIconButton
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoTokens

@Immutable
data class LindoTocHeading(
    val id: String,
    val text: String,
    val level: Int = 1,
    val floorNumber: Int? = null,
)

/**
 * H1–H4 indented Table of Contents outline panel (`LD-TOC-PANEL`):
 * - Active heading shows `2.5.dp` accent left bar + `selectedRowBg`
 * - `>= 44.dp` touch target rows; reuses `LindoEmptyState(compact = true)` when empty
 */
@Composable
fun LindoTocPanel(
    headings: List<LindoTocHeading>,
    onSelect: (LindoTocHeading) -> Unit,
    modifier: Modifier = Modifier,
    activeId: String? = null,
    title: String = "目录大纲",
    emptyTitle: String = "当前帖子暂无标题目录",
    onClose: (() -> Unit)? = null,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth(),
    ) {
        if (title.isNotEmpty() || onClose != null) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(start = 14.dp, end = 6.dp, top = 6.dp, bottom = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                LindoIcon(imageVector = LindoIcons.ListBullet, size = 15.dp, tint = palette.accent)
                Text(
                    text = title,
                    color = palette.surface.inkPrimary,
                    fontSize = lindoReadingSp(15f),
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                if (onClose != null) {
                    LindoIconButton(
                        icon = LindoIcons.Close,
                        contentDescription = "关闭目录",
                        size = LindoButtonSize.SM,
                        onClick = onClose,
                        testTag = testTag?.let { "$it.close" },
                    )
                }
            }
            LindoDivider(soft = true)
        }

        if (headings.isEmpty()) {
            LindoEmptyState(
                title = emptyTitle,
                icon = LindoIcons.ListBullet,
                compact = true,
                testTag = testTag?.let { "$it.empty" },
            )
            return
        }

        Column(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(max = 360.dp)
                .verticalScroll(rememberScrollState()),
        ) {
            headings.forEachIndexed { idx, heading ->
                if (idx > 0) LindoDivider(soft = true)
                TocHeadingRow(
                    heading = heading,
                    active = heading.id == activeId,
                    onClick = { onSelect(heading) },
                    testTag = testTag?.let { "$it.item.${heading.id}" },
                )
            }
        }
    }
}

@Composable
private fun TocHeadingRow(
    heading: LindoTocHeading,
    active: Boolean,
    onClick: () -> Unit,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    val safeLevel = heading.level.coerceIn(1, 4)
    val indent = ((safeLevel - 1) * 12).dp

    Box(
        modifier = Modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth()
            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
            .background(if (active) palette.surface.selectedRowBg else Color.Transparent)
            .clickable(role = Role.Button, onClick = onClick)
            .semantics { selected = active },
        contentAlignment = Alignment.CenterStart,
    ) {
        if (active) {
            Box(
                modifier = Modifier
                    .align(Alignment.CenterStart)
                    .width(2.5.dp)
                    .height(24.dp)
                    .clip(RoundedCornerShape(topEnd = 2.dp, bottomEnd = 2.dp))
                    .background(palette.accent),
            )
        }
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(start = 14.dp + indent, end = 14.dp, top = 10.dp, bottom = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text(
                text = heading.text,
                color = if (active) palette.accent else if (safeLevel <= 2) palette.surface.inkPrimary else palette.surface.inkSecondary,
                fontSize = if (safeLevel <= 2) lindoReadingSp(13.5f) else lindoMetaSp(12.5f),
                fontWeight = if (active || safeLevel == 1) FontWeight.SemiBold else FontWeight.Normal,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f),
            )
            if (heading.floorNumber != null && heading.floorNumber > 0) {
                Text(
                    text = "#${heading.floorNumber}",
                    color = palette.surface.inkTertiary,
                    style = TextStyle(fontSize = lindoMetaSp(11.5f), fontFeatureSettings = "tnum"),
                    maxLines = 1,
                )
            }
        }
    }
}
