package do_.linux.lindo.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.PointerIcon
import androidx.compose.ui.input.pointer.pointerHoverIcon
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import do_.linux.lindo.core.copy.LinDoFeedCopy
import do_.linux.lindo.ui.components.LinDoIcons

@Composable
internal fun FeedToolbar(
    authorized: Boolean, wide: Boolean, currentSort: FeedSortFilter,
    categoryOpen: Boolean, categorySelected: Boolean, tagOpen: Boolean, tagSelected: Boolean,
    loading: Boolean, failed: Boolean, compact: Boolean,
    onSort: (FeedSortFilter) -> Unit, onCategory: () -> Unit, onTag: () -> Unit,
    onRefresh: () -> Unit, onLayout: () -> Unit
) {
    val palette = LocalPalette.current
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val tight = maxWidth < 345.dp
        val target = if (tight) 33.dp else if (wide) 40.dp else 36.dp
        val height = with(LocalDensity.current) { maxOf(38.dp, 22.sp.toDp() + 8.dp) }
        val actions = Modifier.size(target, height).clip(LinDoTokens.ShapeXS).pointerHoverIcon(PointerIcon.Hand)
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            val sorts = if (authorized) {
                FeedSortFilter.entries
            } else {
                listOf(FeedSortFilter.LATEST, FeedSortFilter.HOT, FeedSortFilter.TOP)
            }
            Row(
                modifier = Modifier.weight(1f).horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(if (tight) 8.dp else if (wide) 16.dp else 11.dp)
            ) {
                sorts.forEach { sort ->
                    val active = sort == currentSort
                    Box(
                        Modifier.height(height).pointerHoverIcon(PointerIcon.Hand)
                            .semantics { selected = active }
                            .clickable(role = Role.Tab) { onSort(sort) },
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            sort.label, fontSize = LinDoTokens.CompactHeadline, lineHeight = 21.sp,
                            fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                            color = if (active) palette.inkPrimary else palette.inkSecondary,
                            maxLines = 1, softWrap = false
                        )
                        if (active) Box(
                            Modifier.align(Alignment.BottomCenter).padding(bottom = 2.dp)
                                .size(14.dp, 2.5.dp).background(palette.tabIndicatorColor, CircleShape)
                        )
                    }
                }
            }
            Spacer(Modifier.width(4.dp))
            FeedControl(
                actions.testTag("home_feed_category_filter_btn"), LinDoIcons.AppsGrid,
                if (categoryOpen) LinDoFeedCopy.COLLAPSE_CATEGORY_FILTER_DESC else LinDoFeedCopy.EXPAND_CATEGORY_FILTER_DESC,
                22, categoryOpen || categorySelected, onCategory
            )
            FeedControl(
                actions.testTag("home_feed_tag_filter_btn"), LinDoIcons.FaTag,
                if (tagOpen) LinDoFeedCopy.COLLAPSE_TAG_FILTER_DESC else LinDoFeedCopy.BROWSE_BY_TAG_DESC,
                17, tagOpen || tagSelected, onTag
            )
            Box(
                actions.testTag("home_feed_refresh_btn").clickable(enabled = !loading, role = Role.Button, onClick = onRefresh),
                contentAlignment = Alignment.Center
            ) {
                LinDoRefreshActionIcon(
                    isRefreshing = loading, contentDescription = LinDoFeedCopy.REFRESH_LIST_DESC.text,
                    size = 20.dp, tint = palette.inkSecondary, refreshingTint = palette.brandGold, failed = failed
                )
            }
            FeedControl(
                actions.testTag("home_feed_layout_btn"), if (compact) LinDoIcons.LayoutCompact else LinDoIcons.LayoutCards,
                LinDoFeedCopy.TOGGLE_FEED_LAYOUT_DESC, 19, false, onLayout
            )
        }
    }
}

internal enum class LatestFeedSubFilter(val key: String, val label: String) {
    ACTIVITY("activity", "按回复"),
    CREATED("created", "按发帖时间"),
    UNANSWERED("unanswered", "零回复新帖")
}

internal fun resolveFeedRequestOrderParam(sort: FeedSortFilter, subFilter: LatestFeedSubFilter): String? =
    if (sort == FeedSortFilter.LATEST && subFilter != LatestFeedSubFilter.ACTIVITY) "created" else null

internal fun feedSortFilterFromPrefKey(prefKey: String?, isAuthorized: Boolean): FeedSortFilter =
    when (resolveInitialFeedSortKey(prefKey, isAuthorized)) {
        "hot" -> FeedSortFilter.HOT
        "new" -> FeedSortFilter.NEW
        "unread" -> FeedSortFilter.UNREAD
        "follow" -> FeedSortFilter.FOLLOW
        else -> FeedSortFilter.LATEST
    }

internal fun requiresNetworkReloadOnSubFilterChange(
    sort: FeedSortFilter,
    prevOrder: String?,
    nextSubFilter: LatestFeedSubFilter,
    hasLoadedTopics: Boolean
): Boolean = when (sort) {
    FeedSortFilter.NEW -> false
    FeedSortFilter.LATEST -> {
        val nextOrder = resolveFeedRequestOrderParam(sort, nextSubFilter)
        !hasLoadedTopics || prevOrder != nextOrder
    }
    else -> false
}

internal fun filterZeroReplyTopics(
    topics: List<do_.linux.lindo.core.model.TopicSummary>,
    unansweredOnly: Boolean
): List<do_.linux.lindo.core.model.TopicSummary> =
    if (!unansweredOnly) topics else topics.filter { !it.pinned && it.postsCount <= 1 }

@Composable
internal fun LatestFeedSubFilterBar(
    currentSort: FeedSortFilter,
    selectedSubFilter: LatestFeedSubFilter,
    onSelect: (LatestFeedSubFilter) -> Unit,
    modifier: Modifier = Modifier
) {
    if (currentSort != FeedSortFilter.LATEST && currentSort != FeedSortFilter.NEW) return
    val palette = LocalPalette.current
    val options = if (currentSort == FeedSortFilter.LATEST) {
        LatestFeedSubFilter.entries
    } else {
        listOf(LatestFeedSubFilter.ACTIVITY, LatestFeedSubFilter.UNANSWERED)
    }
    Row(
        modifier = modifier
            .fillMaxWidth()
            .horizontalScroll(rememberScrollState())
            .padding(top = 6.dp, bottom = 2.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        options.forEach { opt ->
            val active = if (currentSort == FeedSortFilter.NEW && opt == LatestFeedSubFilter.ACTIVITY) {
                selectedSubFilter != LatestFeedSubFilter.UNANSWERED
            } else {
                selectedSubFilter == opt
            }
            val label = if (currentSort == FeedSortFilter.NEW && opt == LatestFeedSubFilter.ACTIVITY) {
                "全部新帖"
            } else {
                opt.label
            }
            Box(
                modifier = Modifier
                    .testTag("latest_subfilter_${opt.key}")
                    .clip(CircleShape)
                    .background(if (active) palette.activeChipBg else palette.subtleSurface)
                    .pointerHoverIcon(PointerIcon.Hand)
                    .semantics { selected = active }
                    .clickable(role = Role.Tab) { onSelect(opt) }
                    .padding(horizontal = 10.dp, vertical = 4.dp),
                contentAlignment = Alignment.Center
            ) {
                Text(
                    text = label,
                    fontSize = 11.5.sp,
                    fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                    color = if (active) palette.activeChipText else palette.inkSecondary,
                    maxLines = 1,
                    softWrap = false
                )
            }
        }
    }
}

@Composable
private fun FeedControl(
    modifier: Modifier, image: ImageVector, label: LinDoFeedCopy, size: Int,
    active: Boolean, onClick: () -> Unit
) {
    val palette = LocalPalette.current
    Box(
        modifier.semantics { if (active) selected = true }.clickable(role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        Icon(image, label.text, Modifier.size(size.dp), tint = if (active) palette.activeChipText else palette.inkSecondary)
    }
}
