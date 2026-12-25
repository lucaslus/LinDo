package do_.linux.lindoui.patterns

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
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
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.testTag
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
import do_.linux.lindoui.primitives.LindoButton
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoButtonVariant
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

enum class LindoFloorActionBarSize { DEFAULT, COMPACT }

/**
 * Floor footer action bar (`LD-FLOOR-BAR`):
 * Supports `size`, `onOpenReactionPicker`, `reactionGlyphContent`, `copyMenuSlot`, and `extraActions` slot.
 * Every interactive button guarantees `>= 44.dp` touch target even in `COMPACT` visual density.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun LindoFloorActionBar(
    modifier: Modifier = Modifier,
    size: LindoFloorActionBarSize = LindoFloorActionBarSize.DEFAULT,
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
    copyMenuSlot: (@Composable () -> Unit)? = null,
    onMore: (() -> Unit)? = null,
    reactions: List<LindoFloorReaction> = emptyList(),
    onToggleReaction: ((String) -> Unit)? = null,
    onOpenReactionPicker: (() -> Unit)? = null,
    reactionGlyphContent: (@Composable (LindoFloorReaction) -> Unit)? = null,
    extraActions: (@Composable RowScope.() -> Unit)? = null,
    testTag: String? = null,
) {
    val isCompact = size == LindoFloorActionBarSize.COMPACT
    Row(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth()
            .padding(top = if (isCompact) 2.dp else 6.dp),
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
                FloorReactionChip(
                    reaction = r,
                    onToggleReaction = onToggleReaction,
                    reactionGlyphContent = reactionGlyphContent,
                )
            }
            if (onOpenReactionPicker != null) {
                LindoIconButton(
                    icon = LindoIcons.Smile,
                    contentDescription = "添加表情回应",
                    size = LindoButtonSize.SM,
                    onClick = onOpenReactionPicker,
                )
            }
            if (childReplyCount > 0 && onToggleChildReplies != null) {
                FloorChildRepliesToggle(
                    childReplyCount = childReplyCount,
                    expanded = childRepliesExpanded,
                    onToggle = onToggleChildReplies,
                )
            }
        }

        FloorTrailingActions(
            isCompact = isCompact,
            likeCount = likeCount,
            liked = liked,
            onToggleLike = onToggleLike,
            replyCount = replyCount,
            onReply = onReply,
            bookmarked = bookmarked,
            onToggleBookmark = onToggleBookmark,
            onCopy = onCopy,
            copyMenuSlot = copyMenuSlot,
            extraActions = extraActions,
            onMore = onMore,
        )
    }
}

@Composable
private fun FloorReactionChip(
    reaction: LindoFloorReaction,
    onToggleReaction: ((String) -> Unit)?,
    reactionGlyphContent: (@Composable (LindoFloorReaction) -> Unit)?,
) {
    val palette = LindoTheme.palette
    Box(
        modifier = Modifier.then(
            if (onToggleReaction != null) {
                Modifier
                    .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                    .clickable(role = Role.Button) { onToggleReaction(reaction.emoji) }
            } else {
                Modifier
            },
        ),
        contentAlignment = Alignment.Center,
    ) {
        Row(
            modifier = Modifier
                .clip(CircleShape)
                .background(if (reaction.active) palette.activeChipBg else palette.surface.subtleSurface)
                .border(LindoTokens.HairlineWidth, palette.surface.hairline, CircleShape)
                .padding(horizontal = 8.dp, vertical = 3.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            if (reactionGlyphContent != null) {
                reactionGlyphContent(reaction)
            } else {
                Text(reaction.emoji, fontSize = lindoMetaSp(12f))
            }
            Text(
                text = reaction.count.toString(),
                color = if (reaction.active) palette.activeChipFg else palette.surface.inkSecondary,
                fontSize = lindoMetaSp(12f),
            )
        }
    }
}

@Composable
private fun FloorChildRepliesToggle(
    childReplyCount: Int,
    expanded: Boolean,
    onToggle: () -> Unit,
) {
    val palette = LindoTheme.palette
    Row(
        modifier = Modifier
            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
            .clip(palette.shape(LindoRadiusToken.XS))
            .clickable(role = Role.Button, onClick = onToggle)
            .padding(horizontal = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(3.dp),
    ) {
        Text("$childReplyCount 条回复", color = palette.surface.inkSecondary, fontSize = lindoMetaSp(12.5f))
        LindoIcon(
            imageVector = if (expanded) LindoIcons.ChevronUp else LindoIcons.ChevronDown,
            size = 13.dp,
            tint = palette.surface.inkSecondary,
        )
    }
}

@Composable
private fun FloorTrailingActions(
    isCompact: Boolean,
    likeCount: Int,
    liked: Boolean,
    onToggleLike: (() -> Unit)?,
    replyCount: Int,
    onReply: (() -> Unit)?,
    bookmarked: Boolean,
    onToggleBookmark: (() -> Unit)?,
    onCopy: (() -> Unit)?,
    copyMenuSlot: (@Composable () -> Unit)?,
    extraActions: (@Composable RowScope.() -> Unit)?,
    onMore: (() -> Unit)?,
) {
    val palette = LindoTheme.palette
    val iconSize = if (isCompact) 14.dp else 16.dp
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(2.dp)) {
        if (onToggleLike != null) {
            val fg = if (liked) palette.semantic.likeFg else palette.surface.inkSecondary
            Row(
                modifier = Modifier
                    .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                    .clip(palette.shape(LindoRadiusToken.XS))
                    .clickable(role = Role.Button, onClick = onToggleLike)
                    .padding(horizontal = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterHorizontally),
            ) {
                LindoIcon(if (liked) LindoIcons.HeartFilled else LindoIcons.Heart, size = iconSize, tint = fg)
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
        if (copyMenuSlot != null) {
            copyMenuSlot()
        } else if (onCopy != null) {
            LindoIconButton(icon = LindoIcons.Copy, contentDescription = "复制本楼", size = LindoButtonSize.SM, onClick = onCopy)
        }
        if (onReply != null) {
            Row(
                modifier = Modifier
                    .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                    .clip(palette.shape(LindoRadiusToken.XS))
                    .clickable(role = Role.Button, onClick = onReply)
                    .padding(horizontal = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterHorizontally),
            ) {
                LindoIcon(LindoIcons.Reply, size = iconSize, tint = palette.surface.inkSecondary)
                Text(
                    text = if (replyCount > 0) replyCount.toString() else "回复",
                    color = palette.surface.inkSecondary,
                    fontSize = lindoMetaSp(12.5f),
                )
            }
        }
        extraActions?.invoke(this)
        if (onMore != null) {
            LindoIconButton(icon = LindoIcons.MoreHoriz, contentDescription = "更多操作", size = LindoButtonSize.SM, onClick = onMore)
        }
    }
}

enum class LindoTopicWatchingLevel { NORMAL, TRACKING, WATCHING, MUTED }

/**
 * Editorial TopicRow (`LD-TOPIC-ROW`):
 * Integrates `LindoAvatar`, clickable `LindoCategoryBadge` (`onSelectCategory`), clickable `LindoTagChip` (`onSelectTag`),
 * `readDimmed` muted title ink, `bookmarked`, `watchingLevel`, and custom `statusSlot`.
 */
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
    onSelectCategory: (() -> Unit)? = null,
    onSelectTag: ((String) -> Unit)? = null,
    likes: Int? = null,
    replies: Int? = null,
    views: String? = null,
    timeAgo: String? = null,
    unread: Boolean = false,
    readDimmed: Boolean = false,
    bookmarked: Boolean = false,
    watchingLevel: LindoTopicWatchingLevel? = null,
    statusSlot: (@Composable () -> Unit)? = null,
    pinned: Boolean = false,
    solved: Boolean = false,
    closed: Boolean = false,
    selected: Boolean = false,
    compact: Boolean? = null,
    showDivider: Boolean = true,
    testTag: String? = null,
    onClick: (() -> Unit)? = null,
) {
    val palette = LindoTheme.palette
    val defaults = LindoTheme.defaults
    val isCompact = compact ?: defaults.topicRowCompact
    val showAv = showAvatar ?: defaults.topicRowShowAvatar
    val hasFooter = !authorName.isNullOrEmpty() || !timeAgo.isNullOrEmpty() || !category.isNullOrEmpty() ||
        tags.isNotEmpty() || likes != null || replies != null || !views.isNullOrEmpty() ||
        bookmarked || (watchingLevel != null && watchingLevel != LindoTopicWatchingLevel.NORMAL) || statusSlot != null

    LindoListRow(
        modifier = modifier,
        dense = isCompact,
        selected = selected,
        unread = unread,
        showDivider = showDivider,
        alignTop = hasFooter || !excerpt.isNullOrEmpty(),
        testTag = testTag,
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
                    color = if (readDimmed) palette.surface.inkSecondary else palette.surface.inkPrimary,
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
                        if (!category.isNullOrEmpty()) {
                            LindoCategoryBadge(name = category, compact = isCompact, onClick = onSelectCategory)
                        }
                        tags.take(3).forEach { t ->
                            LindoTagChip(
                                tag = t,
                                compact = isCompact,
                                onClick = onSelectTag?.let { cb -> { cb(t) } },
                            )
                        }
                        if (bookmarked) {
                            LindoIcon(LindoIcons.BookmarkFilled, contentDescription = "已收藏", size = 12.5.dp, tint = palette.accent)
                        }
                        TopicWatchingIndicator(watchingLevel)
                        statusSlot?.invoke()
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
private fun TopicWatchingIndicator(level: LindoTopicWatchingLevel?) {
    val palette = LindoTheme.palette
    when (level) {
        LindoTopicWatchingLevel.WATCHING -> LindoIcon(LindoIcons.BellSelected, contentDescription = "关注中", size = 12.5.dp, tint = palette.accent)
        LindoTopicWatchingLevel.TRACKING -> LindoIcon(LindoIcons.Eye, contentDescription = "追踪中", size = 12.5.dp, tint = palette.surface.inkSecondary)
        LindoTopicWatchingLevel.MUTED -> LindoIcon(LindoIcons.EyeOff, contentDescription = "已静音", size = 12.5.dp, tint = palette.surface.inkTertiary)
        else -> Unit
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

@Immutable
data class LindoLightboxImage(
    val src: String,
    val alt: String? = null,
    val caption: String? = null,
)

/**
 * Multi-image dark-scrim ImageLightbox (`LD-LIGHTBOX`):
 * Supports multi-image navigation (`1 / N`, prev/next, keyboard arrows/`0`/`+`/`-`), double-tap zoom toggle (`1x <-> 2x`),
 * pan-drag when zoomed, custom `actions` slot, failed-image retry CTA, and backwards-compatible single-image `imageContent`.
 */
@Composable
fun LindoImageLightbox(
    open: Boolean,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
    images: List<LindoLightboxImage> = emptyList(),
    initialIndex: Int = 0,
    onIndexChange: ((Int) -> Unit)? = null,
    caption: String? = null,
    actions: (@Composable RowScope.() -> Unit)? = null,
    failed: Boolean = false,
    onRetry: (() -> Unit)? = null,
    testTag: String? = null,
    indexedImageContent: (@Composable (index: Int, image: LindoLightboxImage, modifier: Modifier) -> Unit)? = null,
    imageContent: (@Composable (Modifier) -> Unit)? = null,
) {
    if (!open) return
    val palette = LindoTheme.palette
    val totalCount = images.size
    var currentIndex by remember(open, totalCount, initialIndex) {
        mutableIntStateOf(if (totalCount > 0) initialIndex.coerceIn(0, totalCount - 1) else 0)
    }
    var zoom by remember(open, currentIndex) { mutableFloatStateOf(1f) }
    var panOffset by remember(open, currentIndex) { mutableStateOf(Offset.Zero) }
    val latestOnDismiss by rememberUpdatedState(onDismiss)
    val latestOnIndexChange by rememberUpdatedState(onIndexChange)

    fun selectIndex(next: Int) {
        if (totalCount <= 0) return
        val clamped = next.coerceIn(0, totalCount - 1)
        if (clamped != currentIndex) {
            currentIndex = clamped
            zoom = 1f
            panOffset = Offset.Zero
            latestOnIndexChange?.invoke(clamped)
        }
    }

    val currentImage = images.getOrNull(currentIndex)

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false),
    ) {
        Column(
            modifier = modifier
                .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
                .fillMaxSize()
                .background(palette.semantic.scrimLightbox)
                .focusable()
                .onPreviewKeyEvent { keyEvent ->
                    if (keyEvent.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                    when (keyEvent.key) {
                        Key.Escape -> { latestOnDismiss(); true }
                        Key.DirectionLeft -> { if (totalCount > 1) { selectIndex(currentIndex - 1); true } else false }
                        Key.DirectionRight -> { if (totalCount > 1) { selectIndex(currentIndex + 1); true } else false }
                        Key.Zero -> { zoom = 1f; panOffset = Offset.Zero; true }
                        Key.Equals, Key.Plus -> { zoom = (zoom + 0.25f).coerceAtMost(3f); true }
                        Key.Minus -> {
                            zoom = (zoom - 0.25f).coerceAtLeast(0.5f)
                            if (zoom <= 1f) panOffset = Offset.Zero
                            true
                        }
                        else -> false
                    }
                },
        ) {
            LightboxTopBar(
                totalCount = totalCount,
                currentIndex = currentIndex,
                zoom = zoom,
                onPrev = { selectIndex(currentIndex - 1) },
                onNext = { selectIndex(currentIndex + 1) },
                onZoomOut = {
                    zoom = (zoom - 0.25f).coerceAtLeast(0.5f)
                    if (zoom <= 1f) panOffset = Offset.Zero
                },
                onZoomIn = { zoom = (zoom + 0.25f).coerceAtMost(3f) },
                onResetZoom = { zoom = 1f; panOffset = Offset.Zero },
                actions = actions,
                onDismiss = onDismiss,
            )

            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth()
                    .padding(16.dp)
                    .pointerInput(currentIndex) {
                        detectTapGestures(
                            onDoubleTap = {
                                if (zoom > 1.05f) {
                                    zoom = 1f
                                    panOffset = Offset.Zero
                                } else {
                                    zoom = 2f
                                    panOffset = Offset.Zero
                                }
                            },
                        )
                    }
                    .pointerInput(currentIndex, zoom) {
                        if (zoom > 1.01f) {
                            detectDragGestures { change, dragAmount ->
                                change.consume()
                                panOffset += dragAmount
                            }
                        }
                    },
                contentAlignment = Alignment.Center,
            ) {
                if (failed) {
                    LightboxFailedState(onRetry = onRetry)
                } else {
                    val transformMod = Modifier.graphicsLayer(
                        scaleX = zoom,
                        scaleY = zoom,
                        translationX = panOffset.x,
                        translationY = panOffset.y,
                    )
                    when {
                        indexedImageContent != null && currentImage != null -> indexedImageContent(currentIndex, currentImage, transformMod)
                        imageContent != null -> imageContent(transformMod)
                        currentImage != null -> Text(
                            text = currentImage.alt?.takeIf { it.isNotBlank() } ?: currentImage.src,
                            color = LindoTokens.OnDarkInk.copy(alpha = 0.85f),
                            fontSize = lindoMetaSp(12.5f),
                            modifier = transformMod,
                        )
                    }
                }
            }

            val resolvedCaption = currentImage?.caption?.takeIf { it.isNotBlank() } ?: caption?.takeIf { it.isNotBlank() }
            if (resolvedCaption != null) {
                Box(
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 12.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = resolvedCaption,
                        color = LindoTokens.OnDarkInk.copy(alpha = 0.88f),
                        fontSize = lindoMetaSp(12.5f),
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
    }
}

@Composable
private fun LightboxTopBar(
    totalCount: Int,
    currentIndex: Int,
    zoom: Float,
    onPrev: () -> Unit,
    onNext: () -> Unit,
    onZoomOut: () -> Unit,
    onZoomIn: () -> Unit,
    onResetZoom: () -> Unit,
    actions: (@Composable RowScope.() -> Unit)?,
    onDismiss: () -> Unit,
) {
    Row(
        modifier = Modifier.fillMaxWidth().padding(12.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (totalCount > 1) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                LindoIconButton(
                    icon = LindoIcons.ChevronLeft,
                    contentDescription = "上一张",
                    tone = LindoIconButtonTone.ON_DARK,
                    enabled = currentIndex > 0,
                    onClick = onPrev,
                )
                Text(
                    text = "${currentIndex + 1} / $totalCount",
                    color = LindoTokens.OnDarkInk.copy(alpha = 0.88f),
                    fontSize = lindoMetaSp(12.5f),
                    fontWeight = FontWeight.Medium,
                )
                LindoIconButton(
                    icon = LindoIcons.ChevronRight,
                    contentDescription = "下一张",
                    tone = LindoIconButtonTone.ON_DARK,
                    enabled = currentIndex < totalCount - 1,
                    onClick = onNext,
                )
            }
        } else {
            Box(modifier = Modifier)
        }
        Row(
            horizontalArrangement = Arrangement.spacedBy(4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            actions?.invoke(this)
            LindoIconButton(
                icon = LindoIcons.ZoomOut,
                contentDescription = "缩小",
                tone = LindoIconButtonTone.ON_DARK,
                onClick = onZoomOut,
            )
            Box(
                modifier = Modifier
                    .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                    .clickable(role = Role.Button, onClick = onResetZoom),
                contentAlignment = Alignment.Center,
            ) {
                Text("${(zoom * 100).toInt()}%", color = LindoTokens.OnDarkInk.copy(alpha = 0.88f), fontSize = lindoMetaSp(12f))
            }
            LindoIconButton(
                icon = LindoIcons.ZoomIn,
                contentDescription = "放大",
                tone = LindoIconButtonTone.ON_DARK,
                onClick = onZoomIn,
            )
            LindoIconButton(
                icon = LindoIcons.Close,
                contentDescription = "关闭预览",
                tone = LindoIconButtonTone.ON_DARK,
                onClick = onDismiss,
            )
        }
    }
}

@Composable
private fun LightboxFailedState(onRetry: (() -> Unit)?) {
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        LindoIcon(imageVector = LindoIcons.AlertTriangle, size = 24.dp, tint = LindoTokens.OnDarkInk.copy(alpha = 0.82f))
        Text(
            text = "图片加载失败",
            color = LindoTokens.OnDarkInk.copy(alpha = 0.9f),
            fontSize = lindoReadingSp(14f),
            fontWeight = FontWeight.Medium,
        )
        if (onRetry != null) {
            LindoButton(
                text = "重试加载",
                onClick = onRetry,
                size = LindoButtonSize.SM,
                variant = LindoButtonVariant.TONAL,
                leadingIcon = LindoIcons.Refresh,
            )
        }
    }
}
