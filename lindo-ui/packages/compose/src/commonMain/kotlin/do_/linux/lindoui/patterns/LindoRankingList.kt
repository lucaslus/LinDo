package do_.linux.lindoui.patterns

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.forms.LindoSegmentOption
import do_.linux.lindoui.forms.LindoSegmentedControl
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.layout.LindoListRow
import do_.linux.lindoui.layout.LindoSectionHeader
import do_.linux.lindoui.layout.LindoSectionHeaderSize
import do_.linux.lindoui.tokens.LindoTokens

@Immutable
data class LindoRankingItem(
    val id: String,
    val rank: Int,
    val title: String,
    val stats: String? = null,
    val category: String? = null,
)

/**
 * Editorial flat RankingList (`LD-RANK-LIST`):
 * - Max width `840.dp` so title & stats never separate across a 600.dp void
 * - Top ranks (`<= highlightTopCount`, default 1) use brand accent (NEVER danger red); others stay neutral
 * - Optional title header & optional category line (auto-centered single-line when category omitted)
 */
@Composable
fun <P> LindoRankingList(
    items: List<LindoRankingItem>,
    modifier: Modifier = Modifier,
    title: String? = null,
    icon: ImageVector? = null,
    period: P? = null,
    periodOptions: List<LindoSegmentOption<P>> = emptyList(),
    onPeriodChange: ((P) -> Unit)? = null,
    selectedId: String? = null,
    highlightTopCount: Int = 1,
    dense: Boolean = false,
    onSelectItem: ((LindoRankingItem) -> Unit)? = null,
) {
    val palette = LindoTheme.palette
    val showHeader = !title.isNullOrEmpty() || (period != null && periodOptions.isNotEmpty() && onPeriodChange != null)

    Column(modifier = modifier.widthIn(max = LindoTokens.DiscoverMaxWidth).fillMaxWidth()) {
        if (showHeader) {
            LindoSectionHeader(
                title = title.orEmpty(),
                icon = icon,
                size = LindoSectionHeaderSize.TITLE,
                action = if (period != null && periodOptions.isNotEmpty() && onPeriodChange != null) {
                    {
                        LindoSegmentedControl(
                            options = periodOptions,
                            selected = period,
                            onSelect = onPeriodChange,
                        )
                    }
                } else {
                    null
                },
            )
        }
        items.forEachIndexed { idx, item ->
            val highlighted = item.rank <= highlightTopCount
            LindoListRow(
                title = item.title,
                description = item.category,
                dense = dense,
                selected = selectedId == item.id,
                showDivider = idx < items.lastIndex,
                onClick = onSelectItem?.let { cb -> { cb(item) } },
                leading = {
                    Text(
                        text = item.rank.toString(),
                        color = if (highlighted) palette.accent else palette.surface.inkSecondary,
                        fontSize = lindoReadingSp(14f),
                        fontWeight = FontWeight.SemiBold,
                        textAlign = TextAlign.Center,
                        modifier = Modifier.width(24.dp),
                    )
                },
                trailing = if (!item.stats.isNullOrEmpty()) {
                    {
                        Text(
                            text = item.stats,
                            color = palette.surface.inkTertiary,
                            fontSize = lindoMetaSp(12.5f),
                            maxLines = 1,
                        )
                    }
                } else {
                    null
                },
            )
        }
    }
}
