package do_.linux.lindoui.patterns

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.layout.LindoListRow
import do_.linux.lindoui.primitives.LindoAvatar
import do_.linux.lindoui.primitives.LindoAvatarFlair
import do_.linux.lindoui.primitives.LindoAvatarSize
import do_.linux.lindoui.primitives.LindoBadge
import do_.linux.lindoui.primitives.LindoBadgeTone
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoCategoryBadge
import do_.linux.lindoui.primitives.LindoIconButton
import do_.linux.lindoui.primitives.LindoIconButtonTone
import do_.linux.lindoui.primitives.LindoTagChip
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

@Immutable
data class LindoFloorReaction(
    val emoji: String,
    val count: Int,
    val active: Boolean = false,
)

/**
 * Floor footer action bar (`LD-FLOOR-BAR`) mirroring production `PostFloorFooterBar.kt`:
 * Every individual button/reaction/child-replies toggle is optional and renders cleanly only when provided.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun LindoFloorActionBar(
    modifier: Modifier = Modifier,
    likeCount: Int = 0,
    liked: Boolean = false,
    onToggleLike: (() -> Unit)? = null,
    replyCount: Int = 0,
    onReply: (() -> Unit)? = null,
    childReplyCount: Int = 0,
    childRepliesExpanded: Boolean = false,
    onToggleChildReplies: (() -> Unit)? = null,
    bookmarked: Boolean = false,
    onToggleBookmark: (() -> Unit)? = null,
    solved: Boolean = false,
    onCopy: (() -> Unit)? = null,
    onMore: (() -> Unit)? = null,
    reactions: List<LindoFloorReaction> = emptyList(),
    onToggleReaction: ((String) -> Unit)? = null,
) {
    val palette = LindoTheme.palette
    Row(
        modifier = modifier.fillMaxWidth().padding(top = 6.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        FlowRow(
            modifier = Modifier.weight(1f),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp),
            itemVerticalAlignment = Alignment.CenterVertically,
        ) {
            if (solved) {
                LindoBadge(tone = LindoBadgeTone.SUCCESS, text = "已解答", icon = LindoIcons.CheckCircle)
            }
            reactions.forEach { r ->
                Box(
                    modifier = Modifier
                        .then(
                            if (onToggleReaction != null) {
                                Modifier
                                    .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                                    .clickable(role = Role.Button) { onToggleReaction(r.emoji) }
                            } else {
                                Modifier
                            },
                        ),
                    contentAlignment = Alignment.Center,
                ) {
                    Row(
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(if (r.active) palette.activeChipBg else palette.surface.subtleSurface)
                            .border(LindoTokens.HairlineWidth, palette.surface.hairline, CircleShape)
                            .padding(horizontal = 8.dp, vertical = 3.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        Text(r.emoji, fontSize = lindoMetaSp(12f))
                        Text(
                            text = r.count.toString(),
                            color = if (r.active) palette.activeChipFg else palette.surface.inkSecondary,
                            fontSize = lindoMetaSp(12f),
                        )
                    }
                }
            }
            if (childReplyCount > 0 && onToggleChildReplies != null) {
                Row(
                    modifier = Modifier
                        .heightIn(min = LindoTokens.MobileMinHitTarget)
                        .clip(palette.shape(LindoRadiusToken.XS))
                        .clickable(role = Role.Button, onClick = onToggleChildReplies)
                        .padding(horizontal = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(3.dp),
                ) {
                    Text("$childReplyCount 条回复", color = palette.surface.inkSecondary, fontSize = lindoMetaSp(12.5f))
                    LindoIcon(
                        imageVector = if (childRepliesExpanded) LindoIcons.ChevronUp else LindoIcons.ChevronDown,
                        size = 13.dp,
                        tint = palette.surface.inkSecondary,
                    )
                }
            }
        }

        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(2.dp)) {
            if (onToggleLike != null) {
                val fg = if (liked) palette.semantic.likeFg else palette.surface.inkSecondary
                Row(
                    modifier = Modifier
                        .heightIn(min = LindoTokens.MobileMinHitTarget)
                        .clip(palette.shape(LindoRadiusToken.XS))
                        .clickable(role = Role.Button, onClick = onToggleLike)
                        .padding(horizontal = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    LindoIcon(if (liked) LindoIcons.HeartFilled else LindoIcons.Heart, size = 16.dp, tint = fg)
                    if (likeCount > 0) Text(likeCount.toString(), color = fg, fontSize = lindoMetaSp(12.5f))
                }
            }
            if (onToggleBookmark != null) {
                LindoIconButton(
                    icon = if (bookmarked) LindoIcons.BookmarkFilled else LindoIcons.Bookmark,
                    contentDescription = if (bookmarked) "取消书签" else "收藏书签",
                    size = LindoButtonSize.SM,
                    active = bookmarked,
                    onClick = onToggleBookmark,
                )
            }
            if (onCopy != null) {
                LindoIconButton(icon = LindoIcons.Copy, contentDescription = "复制本楼", size = LindoButtonSize.SM, onClick = onCopy)
            }
            if (onReply != null) {
                Row(
                    modifier = Modifier
                        .heightIn(min = LindoTokens.MobileMinHitTarget)
                        .clip(palette.shape(LindoRadiusToken.XS))
                        .clickable(role = Role.Button, onClick = onReply)
                        .padding(horizontal = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    LindoIcon(LindoIcons.Reply, size = 16.dp, tint = palette.surface.inkSecondary)
                    Text(
                        text = if (replyCount > 0) replyCount.toString() else "回复",
                        color = palette.surface.inkSecondary,
                        fontSize = lindoMetaSp(12.5f),
                    )
                }
            }
            if (onMore != null) {
                LindoIconButton(icon = LindoIcons.MoreHoriz, contentDescription = "更多操作", size = LindoButtonSize.SM, onClick = onMore)
            }
        }
    }
}

/** Editorial TopicRow (`LD-TOPIC-ROW`) integrating `LindoAvatar` + `LindoCategoryBadge` + `LindoTagChip`. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun LindoTopicRow(
    title: String,
    modifier: Modifier = Modifier,
    authorName: String? = null,
    authorUsername: String? = null,
    authorPrimaryGroup: String? = null,
    authorFlair: LindoAvatarFlair? = null,
    authorAvatarContent: (@Composable (Modifier) -> Unit)? = null,
    showAvatar: Boolean? = null,
    excerpt: String? = null,
    category: String? = null,
    tags: List<String> = emptyList(),
    likes: Int? = null,
    replies: Int? = null,
    views: String? = null,
    timeAgo: String? = null,
    unread: Boolean = false,
    pinned: Boolean = false,
    solved: Boolean = false,
    closed: Boolean = false,
    selected: Boolean = false,
    compact: Boolean? = null,
    showDivider: Boolean = true,
    onClick: (() -> Unit)? = null,
) {
    val palette = LindoTheme.palette
    val defaults = LindoTheme.defaults
    val isCompact = compact ?: defaults.topicRowCompact
    val showAv = showAvatar ?: defaults.topicRowShowAvatar
    val hasFooter = !authorName.isNullOrEmpty() || !timeAgo.isNullOrEmpty() || !category.isNullOrEmpty() ||
        tags.isNotEmpty() || likes != null || replies != null || !views.isNullOrEmpty()

    LindoListRow(
        modifier = modifier,
        dense = isCompact,
        selected = selected,
        unread = unread,
        showDivider = showDivider,
        alignTop = hasFooter || !excerpt.isNullOrEmpty(),
        onClick = onClick,
        leading = if (showAv && !authorName.isNullOrEmpty()) {
            {
                LindoAvatar(
                    name = authorName,
                    username = authorUsername ?: authorName,
                    primaryGroupName = authorPrimaryGroup,
                    flair = authorFlair,
                    size = if (isCompact) LindoAvatarSize.SM.dp else LindoAvatarSize.MD.dp,
                    imageContent = authorAvatarContent,
                )
            }
        } else {
            null
        },
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(if (hasFooter || !excerpt.isNullOrEmpty()) 5.dp else 0.dp)) {
            Row(verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                if (pinned) LindoIcon(LindoIcons.PinFilled, size = 13.dp, tint = palette.accent, modifier = Modifier.padding(top = 4.dp))
                if (closed) LindoIcon(LindoIcons.Lock, size = 13.dp, tint = palette.surface.inkTertiary, modifier = Modifier.padding(top = 4.dp))
                if (solved) LindoIcon(LindoIcons.CheckCircle, size = 13.dp, tint = palette.semantic.success, modifier = Modifier.padding(top = 4.dp))
                Text(
                    text = title,
                    color = palette.surface.inkPrimary,
                    fontSize = lindoReadingSp(if (isCompact) 15f else 16f),
                    lineHeight = lindoReadingSp(if (isCompact) 21f else 23f),
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
            }
            if (!excerpt.isNullOrEmpty()) {
                Text(
                    text = excerpt,
                    color = palette.surface.inkSecondary,
                    fontSize = lindoMetaSp(12.5f),
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            if (hasFooter) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    FlowRow(
                        modifier = Modifier.weight(1f),
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalArrangement = Arrangement.spacedBy(4.dp),
                        itemVerticalAlignment = Alignment.CenterVertically,
                    ) {
                        if (!category.isNullOrEmpty()) LindoCategoryBadge(name = category, compact = isCompact)
                        tags.take(3).forEach { t -> LindoTagChip(tag = t, compact = isCompact) }
                        val meta = listOfNotNull(authorName, timeAgo).joinToString(" · ")
                        if (meta.isNotEmpty()) {
                            Text(meta, color = palette.surface.inkSecondary, fontSize = lindoMetaSp(12f), maxLines = 1)
                        }
                    }
                    TopicRowStats(likes = likes, replies = replies, views = views)
                }
            }
        }
    }
}

@Composable
private fun TopicRowStats(likes: Int?, replies: Int?, views: String?) {
    if (likes == null && replies == null && views.isNullOrEmpty()) return
    val tint = LindoTheme.palette.surface.inkTertiary
    Row(
        modifier = Modifier.padding(start = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (likes != null) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                LindoIcon(LindoIcons.Heart, size = 12.5.dp, tint = tint)
                Text(likes.toString(), color = tint, fontSize = lindoMetaSp(12f))
            }
        }
        if (replies != null) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                LindoIcon(LindoIcons.MessageCircle, size = 12.5.dp, tint = tint)
                Text(replies.toString(), color = tint, fontSize = lindoMetaSp(12f))
            }
        }
        if (!views.isNullOrEmpty()) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                LindoIcon(LindoIcons.Eye, size = 12.5.dp, tint = tint)
                Text(views, color = tint, fontSize = lindoMetaSp(12f))
            }
        }
    }
}

/** Clean dark-scrim ImageLightbox (`LD-LIGHTBOX`) with zoom controls & dismiss. */
@Composable
fun LindoImageLightbox(
    open: Boolean,
    onDismiss: () -> Unit,
    imageContent: @Composable (Modifier) -> Unit,
) {
    if (!open) return
    val palette = LindoTheme.palette
    var zoom by remember(open) { mutableFloatStateOf(1f) }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false),
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .background(palette.semantic.scrimLightbox),
        ) {
            val onDarkText = if (palette.isDark) palette.surface.inkPrimary else palette.semantic.onDanger
            Row(
                modifier = Modifier.fillMaxWidth().padding(12.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.End),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                LindoIconButton(
                    icon = LindoIcons.ZoomOut,
                    contentDescription = "缩小",
                    tone = LindoIconButtonTone.ON_DARK,
                    onClick = { zoom = (zoom - 0.25f).coerceAtLeast(0.5f) },
                )
                Text("${(zoom * 100).toInt()}%", color = onDarkText.copy(alpha = 0.88f), fontSize = lindoMetaSp(12f))
                LindoIconButton(
                    icon = LindoIcons.ZoomIn,
                    contentDescription = "放大",
                    tone = LindoIconButtonTone.ON_DARK,
                    onClick = { zoom = (zoom + 0.25f).coerceAtMost(3f) },
                )
                LindoIconButton(
                    icon = LindoIcons.Close,
                    contentDescription = "关闭预览",
                    tone = LindoIconButtonTone.ON_DARK,
                    onClick = onDismiss,
                )
            }
            Box(
                modifier = Modifier.weight(1f).fillMaxWidth().padding(16.dp),
                contentAlignment = Alignment.Center,
            ) {
                imageContent(Modifier.graphicsLayer(scaleX = zoom, scaleY = zoom))
            }
        }
    }
}
