package do_.linux.lindoui.patterns

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.overlays.LindoEmptyState
import do_.linux.lindoui.primitives.LindoKbd
import do_.linux.lindoui.tokens.LindoIcons

@Immutable
data class LindoShortcutEntry(
    val id: String,
    val label: String,
    val keys: List<String>,
    val description: String? = null,
)

@Immutable
data class LindoShortcutGroup(
    val id: String,
    val title: String,
    val items: List<LindoShortcutEntry>,
)

/**
 * Multi-column keyboard shortcut reference guide (`LD-SHORTCUT-GUIDE`):
 * - Flat hairline grouped layout reusing `LindoKbd` + `LindoDivider` (zero stacked bordered cards)
 * - Auto-collapses to 1 column on narrow viewports (`< 520.dp`), otherwise `columns.coerceIn(1, 3)`
 * - Renders calm `LindoEmptyState` when no groups/items exist
 */
@Composable
fun LindoShortcutGuide(
    groups: List<LindoShortcutGroup>,
    modifier: Modifier = Modifier,
    columns: Int = 2,
    title: String? = null,
    emptyLabel: String = "暂无快捷键",
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val nonEmptyGroups = groups.filter { it.items.isNotEmpty() }

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        if (!title.isNullOrBlank()) {
            Text(
                text = title,
                color = palette.surface.inkPrimary,
                fontSize = lindoReadingSp(16f),
                fontWeight = FontWeight.SemiBold,
            )
        }

        if (nonEmptyGroups.isEmpty()) {
            LindoEmptyState(
                title = emptyLabel,
                icon = LindoIcons.Terminal,
                compact = true,
                testTag = testTag?.let { "$it.empty" },
            )
            return
        }

        BoxWithConstraints(modifier = Modifier.fillMaxWidth()) {
            val effectiveColumns = if (maxWidth < 520.dp) 1 else columns.coerceIn(1, 3)
            Column(
                modifier = Modifier.fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(16.dp),
            ) {
                nonEmptyGroups.chunked(effectiveColumns).forEach { rowGroups ->
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(20.dp),
                        verticalAlignment = Alignment.Top,
                    ) {
                        rowGroups.forEach { group ->
                            ShortcutGroupColumn(
                                group = group,
                                testTag = testTag?.let { "$it.group.${group.id}" },
                                modifier = Modifier.weight(1f),
                            )
                        }
                        repeat(effectiveColumns - rowGroups.size) {
                            Spacer(modifier = Modifier.weight(1f))
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun ShortcutGroupColumn(
    group: LindoShortcutGroup,
    testTag: String?,
    modifier: Modifier = Modifier,
) {
    val palette = LindoTheme.palette
    Column(
        modifier = modifier.then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Text(
            text = group.title,
            color = palette.activeChipFg,
            fontSize = lindoMetaSp(12.5f),
            fontWeight = FontWeight.SemiBold,
            modifier = Modifier.padding(bottom = 2.dp),
        )
        LindoDivider()
        group.items.forEach { entry ->
            ShortcutEntryRow(entry = entry)
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ShortcutEntryRow(entry: LindoShortcutEntry) {
    val palette = LindoTheme.palette
    val hasDesc = !entry.description.isNullOrBlank()
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 8.dp),
        verticalAlignment = if (hasDesc) Alignment.Top else Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(if (hasDesc) 2.dp else 0.dp),
        ) {
            Text(
                text = entry.label,
                color = palette.surface.inkPrimary,
                fontSize = lindoReadingSp(13.5f),
                fontWeight = FontWeight.Medium,
            )
            if (!entry.description.isNullOrBlank()) {
                Text(
                    text = entry.description,
                    color = palette.surface.inkTertiary,
                    fontSize = lindoMetaSp(12f),
                )
            }
        }
        FlowRow(
            horizontalArrangement = Arrangement.spacedBy(4.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp),
            itemVerticalAlignment = Alignment.CenterVertically,
        ) {
            entry.keys.forEachIndexed { idx, key ->
                val isInteriorSeparator = idx > 0 && idx < entry.keys.lastIndex &&
                    (key == "或" || key == "/" || key == "+")
                if (isInteriorSeparator) {
                    Text(
                        text = key,
                        color = palette.surface.inkTertiary,
                        fontSize = lindoMetaSp(11.5f),
                        maxLines = 1,
                    )
                } else {
                    LindoKbd(text = key)
                }
            }
        }
    }
}
