package do_.linux.lindoui.patterns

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
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.forms.LindoSearchInput
import do_.linux.lindoui.forms.LindoSegmentOption
import do_.linux.lindoui.forms.LindoSegmentedControl
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.layout.LindoListRow
import do_.linux.lindoui.overlays.LindoEmptyState
import do_.linux.lindoui.overlays.LindoModalShell
import do_.linux.lindoui.overlays.LindoModalSize
import do_.linux.lindoui.primitives.LindoButton
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoButtonVariant
import do_.linux.lindoui.primitives.LindoChip
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

enum class LindoSearchScope(val label: String) { ALL("综合"), USERS("用户") }
enum class LindoSearchSort(val label: String) {
    RELEVANCE("相关性"),
    LATEST("最新发帖"),
    LIKES("最多获赞"),
    VIEWS("最多浏览"),
}

@Immutable
data class LindoSearchResultItem(
    val id: String,
    val title: String,
    val meta: String? = null,
    val category: String? = null,
)

private val TOPIC_URL_REGEX = Regex("^https?://linux\\.do/t/[^\\s]+", RegexOption.IGNORE_CASE)

/**
 * Global Command Search Panel (`LD-COMMAND-SEARCH`):
 * - Built on `LindoModalShell(SEARCH)` with elastic height (never 620.dp dead void)
 * - Collapses recent searches to `<= 6` chips by default
 * - Direct topic URL detection + jump row
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun LindoCommandSearch(
    open: Boolean,
    onDismiss: () -> Unit,
    query: String,
    onQueryChange: (String) -> Unit,
    onSubmitSearch: (query: String, scope: LindoSearchScope, sort: LindoSearchSort) -> Unit,
    recentSearches: List<String> = emptyList(),
    onRemoveRecent: ((String) -> Unit)? = null,
    onClearRecent: (() -> Unit)? = null,
    hotKeywords: List<String> = emptyList(),
    results: List<LindoSearchResultItem>? = null,
    onSelectResult: ((LindoSearchResultItem) -> Unit)? = null,
    onOpenDirectUrl: ((String) -> Unit)? = null,
    showScopeBar: Boolean = true,
    showSortBar: Boolean = true,
    maxCollapsedRecent: Int = 6,
    hideCloseButton: Boolean = true,
    ariaLabel: String = "全站搜索",
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    var scope by remember { mutableStateOf(LindoSearchScope.ALL) }
    var sort by remember { mutableStateOf(LindoSearchSort.RELEVANCE) }
    var showAllRecent by remember { mutableStateOf(false) }

    val trimmed = query.trim()
    val isDirectUrl = remember(trimmed) { TOPIC_URL_REGEX.matches(trimmed) }
    val visibleRecent = if (showAllRecent) recentSearches else recentSearches.take(maxCollapsedRecent)
    val hiddenCount = (recentSearches.size - visibleRecent.size).coerceAtLeast(0)

    LindoModalShell(
        open = open,
        onDismiss = onDismiss,
        modifier = Modifier.semantics { contentDescription = ariaLabel },
        size = LindoModalSize.SEARCH,
        hideCloseButton = hideCloseButton,
        showHeaderDivider = !hideCloseButton,
        testTag = testTag,
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                LindoSearchInput(
                    value = query,
                    onValueChange = onQueryChange,
                    onSubmit = { v ->
                        val t = v.trim()
                        if (TOPIC_URL_REGEX.matches(t) && onOpenDirectUrl != null) onOpenDirectUrl(t)
                        else onSubmitSearch(t, scope, sort)
                    },
                    modifier = Modifier.weight(1f),
                )
                LindoButton(
                    text = "搜索",
                    onClick = { onSubmitSearch(trimmed, scope, sort) },
                    variant = LindoButtonVariant.PRIMARY,
                    size = LindoButtonSize.SM,
                )
            }

            if (showScopeBar || showSortBar) {
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                    itemVerticalAlignment = Alignment.CenterVertically,
                ) {
                    if (showScopeBar) {
                        LindoSegmentedControl(
                            options = LindoSearchScope.entries.map { LindoSegmentOption(it, it.label) },
                            selected = scope,
                            onSelect = { scope = it },
                        )
                    }
                    if (showSortBar) {
                        LindoSearchSort.entries.forEach { s ->
                            LindoChip(label = s.label, selected = sort == s, onClick = { sort = s })
                        }
                    }
                }
            }

            LindoDivider(soft = true)

            if (isDirectUrl && onOpenDirectUrl != null) {
                LindoListRow(
                    title = "直达帖子链接",
                    description = trimmed,
                    leading = { LindoIcon(LindoIcons.Link, size = 16.dp, tint = palette.accent) },
                    trailing = { LindoIcon(LindoIcons.ArrowRight, size = 14.dp, tint = palette.surface.inkTertiary) },
                    onClick = { onOpenDirectUrl(trimmed) },
                )
            }

            if (results != null && trimmed.isNotEmpty()) {
                if (results.isEmpty()) {
                    LindoEmptyState(
                        title = "没有找到匹配内容",
                        description = "换个关键词，或直接粘贴 LINUX DO 帖子链接直达。",
                        icon = LindoIcons.Search,
                        compact = true,
                    )
                } else {
                    Column {
                        results.forEachIndexed { idx, item ->
                            LindoListRow(
                                title = item.title,
                                description = item.meta,
                                showDivider = idx < results.lastIndex,
                                trailing = item.category?.let { cat -> { LindoChip(label = cat) } },
                                onClick = { onSelectResult?.invoke(item) },
                            )
                        }
                    }
                }
            } else {
                SearchSuggestionsBody(
                    recentSearches = visibleRecent,
                    hiddenCount = hiddenCount,
                    hotKeywords = hotKeywords,
                    onPick = { kw ->
                        onQueryChange(kw)
                        onSubmitSearch(kw, scope, sort)
                    },
                    onRemoveRecent = onRemoveRecent,
                    onClearRecent = onClearRecent,
                    onExpandRecent = { showAllRecent = true },
                )
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun SearchSuggestionsBody(
    recentSearches: List<String>,
    hiddenCount: Int,
    hotKeywords: List<String>,
    onPick: (String) -> Unit,
    onRemoveRecent: ((String) -> Unit)?,
    onClearRecent: (() -> Unit)?,
    onExpandRecent: () -> Unit,
) {
    val palette = LindoTheme.palette
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (recentSearches.isNotEmpty()) {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text("最近搜索", color = palette.surface.inkTertiary, fontSize = lindoMetaSp(12f))
                    if (onClearRecent != null) {
                        Box(
                            modifier = Modifier
                                .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                                .clip(palette.shape(LindoRadiusToken.XS))
                                .clickable(role = Role.Button, onClick = onClearRecent)
                                .padding(horizontal = 8.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            Text(
                                text = "清空记录",
                                color = palette.surface.inkSecondary,
                                fontSize = lindoMetaSp(12f),
                                fontWeight = FontWeight.Medium,
                            )
                        }
                    }
                }
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    recentSearches.forEach { kw ->
                        LindoChip(
                            label = kw,
                            onClick = { onPick(kw) },
                            onRemove = onRemoveRecent?.let { rm -> { rm(kw) } },
                        )
                    }
                    if (hiddenCount > 0) {
                        LindoChip(label = "展开其余 $hiddenCount 条", onClick = onExpandRecent)
                    }
                }
            }
        }
        if (hotKeywords.isNotEmpty()) {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("热门关键词", color = palette.surface.inkTertiary, fontSize = lindoMetaSp(12f))
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    hotKeywords.forEach { kw ->
                        LindoChip(label = kw, onClick = { onPick(kw) })
                    }
                }
            }
        }
    }
}
