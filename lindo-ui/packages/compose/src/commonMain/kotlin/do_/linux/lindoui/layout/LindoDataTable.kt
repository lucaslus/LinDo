package do_.linux.lindoui.layout

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.overlays.LindoEmptyState
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

enum class LindoTableAlign { START, CENTER, END }

@Immutable
data class LindoTableColumn(
    val key: String,
    val header: String,
    val align: LindoTableAlign = LindoTableAlign.START,
    val minWidth: Dp = 88.dp,
)

@Immutable
data class LindoTableRow(
    val id: String,
    val cells: List<String>,
)

/**
 * Horizontally scrollable equal-height hairline data table (`LD-DATA-TABLE`):
 * - Computes finite concrete `tableWidth` so horizontal `LindoDivider`s & empty states never collapse inside `horizontalScroll`
 * - `subtleSurface` header row + `0.5.dp` hairline outer & inner grid borders
 * - Enforces per-column `minWidth` and `tabular-nums` (`tnum`) on `END`-aligned numeric columns
 */
@Composable
fun LindoDataTable(
    columns: List<LindoTableColumn>,
    rows: List<LindoTableRow>,
    modifier: Modifier = Modifier,
    caption: String? = null,
    dense: Boolean = false,
    striped: Boolean = false,
    emptyLabel: String = "暂无数据",
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.SM)

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        if (!caption.isNullOrBlank()) {
            Text(
                text = caption,
                color = palette.surface.inkSecondary,
                fontSize = lindoMetaSp(12.5f),
                fontWeight = FontWeight.Medium,
            )
        }

        if (columns.isEmpty()) {
            LindoEmptyState(title = emptyLabel, compact = true)
            return
        }

        BoxWithConstraints(
            modifier = Modifier
                .fillMaxWidth()
                .clip(shape)
                .border(LindoTokens.HairlineWidth, palette.surface.hairline, shape),
        ) {
            val baseWidths = columns.map { it.minWidth.coerceAtLeast(48.dp) }
            val minTotalWidth = baseWidths.fold(0.dp) { acc, w -> acc + w }
            val finiteContainer = if (maxWidth.value.isFinite()) maxWidth else minTotalWidth
            val tableWidth = maxOf(finiteContainer, minTotalWidth)
            val extraPerCol = if (tableWidth > minTotalWidth && columns.isNotEmpty()) {
                (tableWidth - minTotalWidth) / columns.size
            } else {
                0.dp
            }
            val resolvedWidths = baseWidths.map { it + extraPerCol }

            Box(modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState())) {
                Column(modifier = Modifier.width(tableWidth)) {
                    DataTableGridRow(
                        columns = columns,
                        columnWidths = resolvedWidths,
                        cells = columns.map { it.header },
                        isHeader = true,
                        dense = dense,
                        backgroundColor = palette.surface.subtleSurface,
                    )
                    if (rows.isEmpty()) {
                        LindoDivider(soft = true)
                        Box(modifier = Modifier.fillMaxWidth().padding(16.dp), contentAlignment = Alignment.Center) {
                            Text(text = emptyLabel, color = palette.surface.inkTertiary, fontSize = lindoMetaSp(12.5f))
                        }
                    } else {
                        rows.forEachIndexed { rowIdx, row ->
                            LindoDivider(soft = true)
                            val rowBg = if (striped && rowIdx % 2 == 1) {
                                palette.surface.subtleSurface.copy(alpha = 0.45f)
                            } else {
                                palette.surface.cardSurface
                            }
                            DataTableGridRow(
                                columns = columns,
                                columnWidths = resolvedWidths,
                                cells = columns.indices.map { idx -> row.cells.getOrElse(idx) { "" } },
                                isHeader = false,
                                dense = dense,
                                backgroundColor = rowBg,
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun DataTableGridRow(
    columns: List<LindoTableColumn>,
    columnWidths: List<Dp>,
    cells: List<String>,
    isHeader: Boolean,
    dense: Boolean,
    backgroundColor: Color,
) {
    val palette = LindoTheme.palette
    val hairline = palette.surface.hairline
    val vPad = if (dense) 6.dp else 10.dp
    val hPad = if (dense) 8.dp else 12.dp

    Layout(
        modifier = Modifier
            .background(backgroundColor)
            .drawBehind {
                val stroke = LindoTokens.HairlineWidth.toPx()
                var accX = 0f
                for (i in 0 until columns.lastIndex) {
                    accX += columnWidths[i].toPx()
                    drawLine(
                        color = hairline,
                        start = Offset(accX, 0f),
                        end = Offset(accX, size.height),
                        strokeWidth = stroke,
                    )
                }
            },
        content = {
            columns.forEachIndexed { idx, col ->
                val textAlign = when (col.align) {
                    LindoTableAlign.START -> TextAlign.Start
                    LindoTableAlign.CENTER -> TextAlign.Center
                    LindoTableAlign.END -> TextAlign.End
                }
                val cellText = cells.getOrElse(idx) { "" }
                Box(
                    modifier = Modifier
                        .width(columnWidths[idx])
                        .padding(horizontal = hPad, vertical = vPad),
                    contentAlignment = when (col.align) {
                        LindoTableAlign.START -> Alignment.CenterStart
                        LindoTableAlign.CENTER -> Alignment.Center
                        LindoTableAlign.END -> Alignment.CenterEnd
                    },
                ) {
                    Text(
                        text = cellText,
                        color = if (isHeader) palette.surface.inkPrimary else palette.surface.inkBody,
                        textAlign = textAlign,
                        style = TextStyle(
                            fontSize = if (isHeader) lindoMetaSp(12.5f) else lindoReadingSp(13.5f),
                            fontWeight = if (isHeader) FontWeight.SemiBold else FontWeight.Normal,
                            fontFeatureSettings = if (col.align == LindoTableAlign.END) "tnum" else null,
                        ),
                    )
                }
            }
        },
    ) { measurables, constraints ->
        val widthsPx = columnWidths.map { it.roundToPx() }
        val placeables = measurables.mapIndexed { idx, m ->
            val w = widthsPx[idx]
            m.measure(Constraints(minWidth = w, maxWidth = w, minHeight = 0, maxHeight = constraints.maxHeight))
        }
        val rowHeight = placeables.maxOfOrNull { it.height } ?: 0
        val totalWidth = widthsPx.sum()
        layout(totalWidth, rowHeight) {
            var x = 0
            placeables.forEachIndexed { idx, p ->
                p.placeRelative(x, (rowHeight - p.height) / 2)
                x += widthsPx[idx]
            }
        }
    }
}
