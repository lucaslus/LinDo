package do_.linux.lindoui.forms

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.overlays.LindoEmptyState
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens
import kotlinx.coroutines.delay

@Immutable
data class LindoEmojiItem(
    val id: String,
    val code: String,
    val label: String? = null,
    val unicode: String? = null,
    val imageUrl: String? = null,
    val keywords: List<String> = emptyList(),
)

@Immutable
data class LindoEmojiGroup(
    val id: String,
    val label: String,
    val icon: ImageVector? = null,
    val iconName: String? = null,
    val items: List<LindoEmojiItem>,
)

/**
 * Pure data-driven emoji picker (`LD-EMOJI-PICKER`):
 * - IME-safe debounced search across `code`, `label`, and `keywords`
 * - Group tabs + optional `recentItems` group + custom `emojiContent` slot
 * - Every tab & grid cell enforces `>= 44.dp x 44.dp` mobile hit targets
 */
@Composable
fun LindoEmojiPicker(
    groups: List<LindoEmojiGroup>,
    onSelect: (LindoEmojiItem) -> Unit,
    modifier: Modifier = Modifier,
    recentItems: List<LindoEmojiItem> = emptyList(),
    searchPlaceholder: String = "搜索表情…",
    showSearch: Boolean = true,
    searchDebounceMs: Long = 120L,
    columns: Int = 7,
    emojiContent: (@Composable (LindoEmojiItem) -> Unit)? = null,
    emptyLabel: String = "未找到匹配的表情",
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val allGroups = remember(groups, recentItems) {
        if (recentItems.isNotEmpty()) {
            listOf(LindoEmojiGroup(id = "__recent__", label = "最近", icon = LindoIcons.HistoryClock, items = recentItems)) + groups
        } else {
            groups
        }
    }
    var activeGroupId by remember {
        mutableStateOf(allGroups.firstOrNull()?.id.orEmpty())
    }
    val resolvedGroupId = activeGroupId.takeIf { id -> allGroups.any { it.id == id } }
        ?: allGroups.firstOrNull()?.id.orEmpty()
    var searchField by remember { mutableStateOf(TextFieldValue("")) }
    var committedQuery by remember { mutableStateOf("") }
    var debouncedQuery by remember { mutableStateOf("") }

    LaunchedEffect(committedQuery, searchDebounceMs) {
        if (searchDebounceMs <= 0L || committedQuery.isEmpty()) {
            debouncedQuery = committedQuery
        } else {
            delay(searchDebounceMs)
            debouncedQuery = committedQuery
        }
    }

    val normalizedQuery = debouncedQuery.trim().lowercase()
    val visibleItems = remember(allGroups, resolvedGroupId, normalizedQuery) {
        if (normalizedQuery.isEmpty()) {
            allGroups.firstOrNull { it.id == resolvedGroupId }?.items ?: allGroups.firstOrNull()?.items.orEmpty()
        } else {
            val seen = LinkedHashSet<String>()
            buildList {
                allGroups.forEach { g ->
                    if (g.id == "__recent__") return@forEach
                    g.items.forEach { item ->
                        if (item.id in seen) return@forEach
                        val matches = item.code.lowercase().contains(normalizedQuery) ||
                            (item.label?.lowercase()?.contains(normalizedQuery) == true) ||
                            item.keywords.any { it.lowercase().contains(normalizedQuery) }
                        if (matches) {
                            seen.add(item.id)
                            add(item)
                        }
                    }
                }
            }
        }
    }

    val shape = palette.shape(LindoRadiusToken.SM)
    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth()
            .clip(shape)
            .background(palette.surface.elevatedSurface)
            .border(LindoTokens.HairlineWidth, palette.surface.hairline, shape)
            .padding(8.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        if (showSearch) {
            LindoInput(
                value = searchField,
                onValueChange = { next ->
                    searchField = next
                    if (next.composition == null) {
                        committedQuery = next.text
                    }
                },
                placeholder = searchPlaceholder,
                leadingIcon = LindoIcons.Search,
                clearable = true,
                onClear = {
                    searchField = TextFieldValue("")
                    committedQuery = ""
                    debouncedQuery = ""
                },
                testTag = testTag?.let { "$it.search" },
            )
        }

        if (allGroups.size > 1 && normalizedQuery.isEmpty()) {
            EmojiGroupTabStrip(
                groups = allGroups,
                activeGroupId = resolvedGroupId,
                onSelectGroup = { activeGroupId = it },
                testTag = testTag,
            )
            LindoDivider(soft = true)
        }

        if (visibleItems.isEmpty()) {
            LindoEmptyState(
                title = emptyLabel,
                icon = LindoIcons.Smile,
                compact = true,
                testTag = testTag?.let { "$it.empty" },
            )
        } else {
            EmojiItemsGrid(
                items = visibleItems,
                columns = columns.coerceIn(4, 10),
                emojiContent = emojiContent,
                onSelect = onSelect,
                testTag = testTag,
            )
        }
    }
}

@Composable
private fun EmojiGroupTabStrip(
    groups: List<LindoEmojiGroup>,
    activeGroupId: String,
    onSelectGroup: (String) -> Unit,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    val tabShape = palette.shape(LindoRadiusToken.XS)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .horizontalScroll(rememberScrollState()),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        groups.forEach { group ->
            val isSelected = group.id == activeGroupId
            val fg = if (isSelected) palette.activeChipFg else palette.surface.inkSecondary
            Row(
                modifier = Modifier
                    .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.group.${group.id}") else Modifier)
                    .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                    .clip(tabShape)
                    .background(if (isSelected) palette.activeChipBg else Color.Transparent)
                    .clickable(role = Role.Tab) { onSelectGroup(group.id) }
                    .semantics {
                        selected = isSelected
                        contentDescription = group.label
                    }
                    .padding(horizontal = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterHorizontally),
            ) {
                when {
                    group.icon != null -> LindoIcon(imageVector = group.icon, contentDescription = null, size = 15.dp, tint = fg)
                    !group.iconName.isNullOrBlank() -> LindoIcon(name = group.iconName, contentDescription = null, size = 15.dp, tint = fg)
                    else -> Text(
                        text = group.label,
                        color = fg,
                        fontSize = lindoMetaSp(12f),
                        fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Normal,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
    }
}

@Composable
private fun EmojiItemsGrid(
    items: List<LindoEmojiItem>,
    columns: Int,
    emojiContent: (@Composable (LindoEmojiItem) -> Unit)?,
    onSelect: (LindoEmojiItem) -> Unit,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    val cellShape = palette.shape(LindoRadiusToken.XS)
    val rows = remember(items, columns) { items.chunked(columns) }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(max = 224.dp)
            .verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        rows.forEach { rowItems ->
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(2.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                rowItems.forEach { item ->
                    val a11y = item.label?.takeIf { it.isNotBlank() } ?: item.code
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.item.${item.id}") else Modifier)
                            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                            .clip(cellShape)
                            .clickable(role = Role.Button) { onSelect(item) }
                            .semantics { contentDescription = a11y },
                        contentAlignment = Alignment.Center,
                    ) {
                        if (emojiContent != null) {
                            emojiContent(item)
                        } else {
                            Text(
                                text = item.unicode?.takeIf { it.isNotBlank() } ?: item.code,
                                color = palette.surface.inkPrimary,
                                fontSize = if (!item.unicode.isNullOrBlank()) lindoReadingSp(18f) else lindoMetaSp(11.5f),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                }
                repeat(columns - rowItems.size) {
                    Spacer(modifier = Modifier.weight(1f))
                }
            }
        }
    }
}
