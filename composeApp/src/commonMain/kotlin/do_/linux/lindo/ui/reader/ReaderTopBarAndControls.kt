// @contract
// Owned state:    none (stateless/local Compose top bars, bottom controls & PM invite dialog)
// Inputs/Events:  TopicReaderDesktopTopBar, TopicReaderFloatingTopBar, TopicReaderFloatingBottomActions, TopicPmInviteDialog, collapse/close/pin buttons
// Forbidden:      direct network policy engines or global mutable singletons
// Log tag:        [android.ui.reader_bars]
// Targeted test:  scripts/fast-verify.sh --compose-only

// @contract
// Owned state:    UI-scoped Compose remember/state (CommunityTopicReaderPane, top/bottom bars, PM invite dialog, button primitives)
// Inputs/Events:  same package do_.linux.lindo.ui
// Forbidden:      adding business/network policy logic inside UI composables; keep <60KB bytecode per @Composable
// Log tag:        [ui.topic_reader]
// Targeted test:  scripts/fast-verify.sh --compose-only

package do_.linux.lindo.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.PointerIcon
import androidx.compose.ui.input.pointer.pointerHoverIcon
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import do_.linux.lindo.core.copy.*
import do_.linux.lindo.core.model.PostItemModel
import do_.linux.lindo.core.network.MentionCandidate
import do_.linux.lindo.core.compose.*
import do_.linux.lindo.core.site.PinnedTopicEntry
import do_.linux.lindo.core.site.PinnedTopicsStore
import do_.linux.lindo.core.model.TopicRepliesFilterMode
import do_.linux.lindo.ui.components.LinDoIcons
import lindo.composeapp.generated.resources.*
import do_.linux.lindo.ui.components.SmartAvatar

@Composable
internal fun TopicReaderDesktopTopBar(
    topicId: Int,
    horizontalCenterInset: Dp,
    showBackButton: Boolean,
    isFeedPaneCollapsed: Boolean,
    showCollapsedTitleInTopBar: Boolean,
    expandTopBarTitle: Boolean,
    resolvedTitle: String,
    pinMetadata: PinnedTopicEntry,
    filterMode: TopicRepliesFilterMode,
    hasLoadedDetail: Boolean,
    hasLoadError: Boolean,
    isReaderRefreshing: Boolean,
    readerLastRefreshFailed: Boolean,
    isBookmarked: Boolean,
    showTopMoreMenu: Boolean,
    onBack: () -> Unit,
    onToggleFeedPaneCollapse: (() -> Unit)?,
    onToggleExpandTitle: () -> Unit,
    onCloseTopic: (() -> Unit)?,
    onRefreshClick: () -> Unit,
    onBookmarkClick: () -> Unit,
    onToggleMoreMenu: () -> Unit,
    secondaryStrips: @Composable () -> Unit
) {
    val palette = LocalPalette.current
    val collapsedModeLabel = when (filterMode) {
        TopicRepliesFilterMode.ONLY_OP -> LinDoReaderCopy.OP_ONLY_MODE.text
        TopicRepliesFilterMode.SUMMARY -> LinDoReaderCopy.HOT_REPLIES_MODE.text
        TopicRepliesFilterMode.ALL -> LinDoReaderCopy.TOPIC_HEADER_TITLE.text
    }
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 48.dp)
            .background(palette.cardSurface)
            .clipToBounds()
            .padding(
                start = 12.dp + horizontalCenterInset,
                end = 12.dp + horizontalCenterInset,
                top = if (onToggleFeedPaneCollapse == null) 6.dp else 0.dp,
                bottom = if (onToggleFeedPaneCollapse == null) 6.dp else 0.dp
            ),
        contentAlignment = if (showCollapsedTitleInTopBar) Alignment.TopStart else Alignment.CenterStart
    ) {
        ExpandableDesktopReaderTopBarRow(
            showCollapsedTitleInTopBar = showCollapsedTitleInTopBar,
            expandTopBarTitle = expandTopBarTitle,
            resolvedTitle = resolvedTitle,
            collapsedModeLabel = collapsedModeLabel,
            leadingGap = if (showBackButton) 6.dp else 8.dp,
            retreatExtraOffset = 16.dp + horizontalCenterInset,
            onToggleExpandTitle = onToggleExpandTitle,
            leadingButton = when {
                showBackButton -> ({
                    TonalCircleIconButton(
                        icon = LinDoIcons.ArrowLeft,
                        contentDescription = LinDoCommonCopy.BACK.text,
                        tint = palette.inkPrimary,
                        onClick = onBack
                    )
                })
                onToggleFeedPaneCollapse != null -> ({
                    FeedPaneCollapseHeaderButton(
                        isFeedPaneCollapsed = isFeedPaneCollapsed,
                        onClick = onToggleFeedPaneCollapse
                    )
                })
                else -> null
            },
            trailingActions = {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    if (onCloseTopic != null) {
                        ReaderCloseButton(size = 36.dp, onClick = onCloseTopic)
                        Spacer(modifier = Modifier.width(6.dp))
                    }
                    Box(
                        modifier = Modifier
                            .size(36.dp)
                            .testTag("reader_refresh_btn")
                            .pointerHoverIcon(PointerIcon.Hand)
                            .clickable(enabled = !isReaderRefreshing, onClick = onRefreshClick),
                        contentAlignment = Alignment.Center
                    ) {
                        LinDoRefreshActionIcon(
                            isRefreshing = isReaderRefreshing,
                            contentDescription = LinDoCommonCopy.REFRESH.text,
                            size = 18.5.dp,
                            tint = palette.inkSecondary,
                            refreshingTint = palette.brandGold,
                            failed = readerLastRefreshFailed || hasLoadError,
                            resetKey = topicId
                        )
                    }
                    Spacer(modifier = Modifier.width(2.dp))
                    ReaderPinTopicButton(
                        metadata = pinMetadata,
                        hasLoadedDetail = hasLoadedDetail
                    )
                    Spacer(modifier = Modifier.width(2.dp))
                    TonalCircleIconButton(
                        icon = if (isBookmarked) LinDoIcons.BookmarkFilled else LinDoIcons.Bookmark,
                        contentDescription = LinDoReaderCopy.BOOKMARK_ACTION.text,
                        tint = if (isBookmarked) palette.brandGold else palette.inkSecondary,
                        onClick = onBookmarkClick
                    )
                    Spacer(modifier = Modifier.width(2.dp))
                    TonalCircleIconButton(
                        icon = LinDoIcons.MoreHoriz,
                        contentDescription = LinDoReaderCopy.MORE_ACTIONS_DESC.text,
                        tint = if (showTopMoreMenu) palette.brandGold else palette.inkSecondary,
                        onClick = onToggleMoreMenu
                    )
                }
            }
        )
    }
    secondaryStrips()
}

@Composable
internal fun TopicReaderFloatingTopBar(
    modifier: Modifier,
    topicId: Int,
    horizontalCenterInset: Dp,
    showBackButton: Boolean,
    isFeedPaneCollapsed: Boolean,
    showCollapsedTitleInTopBar: Boolean,
    expandTopBarTitle: Boolean,
    resolvedTitle: String,
    pinMetadata: PinnedTopicEntry,
    filterMode: TopicRepliesFilterMode,
    hasLoadedDetail: Boolean,
    hasLoadError: Boolean,
    isReaderRefreshing: Boolean,
    readerLastRefreshFailed: Boolean,
    isBookmarked: Boolean,
    showTopMoreMenu: Boolean,
    onTopOverlayHeightsPx: (liveHeightPx: Int, collapsedHeightPx: Int) -> Unit,
    onBack: () -> Unit,
    onToggleFeedPaneCollapse: (() -> Unit)?,
    onTitlePillClick: () -> Unit,
    onCloseTopic: (() -> Unit)?,
    onRefreshClick: () -> Unit,
    onBookmarkClick: () -> Unit,
    onToggleMoreMenu: () -> Unit,
    secondaryStrips: @Composable () -> Unit
) {
    val palette = LocalPalette.current
    val extraHeightHolder = remember { ReaderTopBarExtraHeightHolder() }
    val collapsedModeLabel = when (filterMode) {
        TopicRepliesFilterMode.ONLY_OP -> LinDoReaderCopy.OP_ONLY_MODE.text
        TopicRepliesFilterMode.SUMMARY -> LinDoReaderCopy.HOT_REPLIES_MODE.text
        TopicRepliesFilterMode.ALL -> LinDoReaderCopy.TOPIC_HEADER_TITLE.text
    }
    Column(
        modifier = modifier
            .fillMaxWidth()
            .clipToBounds()
            .onSizeChanged {
                val extraPx = extraHeightHolder.value.coerceIn(0, it.height)
                onTopOverlayHeightsPx(it.height, it.height - extraPx)
            }
            .windowInsetsPadding(WindowInsets.statusBars)
            .padding(
                start = ReaderActionMargin + horizontalCenterInset,
                end = ReaderActionMargin + horizontalCenterInset,
                top = 6.dp,
                bottom = 6.dp
            )
            .testTag("topic_reader_top_glass_bar"),
        verticalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        ExpandableFloatingReaderTopBarRow(
            showCollapsedTitleInTopBar = showCollapsedTitleInTopBar,
            expandTopBarTitle = expandTopBarTitle,
            resolvedTitle = resolvedTitle,
            collapsedModeLabel = collapsedModeLabel,
            retreatExtraOffset = 16.dp + horizontalCenterInset,
            extraHeightHolder = extraHeightHolder,
            onTitlePillClick = onTitlePillClick,
            leadingButton = when {
                showBackButton -> ({
                    IconButton(
                        onClick = onBack,
                        modifier = Modifier
                            .size(42.dp)
                            .floatingGlass(palette, CircleShape)
                    ) {
                        Icon(
                            imageVector = LinDoIcons.ArrowLeft,
                            contentDescription = LinDoCommonCopy.BACK.text,
                            modifier = Modifier.size(19.dp),
                            tint = palette.inkPrimary
                        )
                    }
                })
                onToggleFeedPaneCollapse != null -> ({
                    FeedPaneCollapseHeaderButton(
                        isFeedPaneCollapsed = isFeedPaneCollapsed,
                        onClick = onToggleFeedPaneCollapse,
                        modifier = Modifier.size(42.dp)
                    )
                })
                else -> null
            },
            closeButton = onCloseTopic?.let { close ->
                { ReaderCloseButton(size = 32.dp, onClick = close) }
            },
            trailingCapsule = {
                Row(
                    modifier = Modifier
                        .height(42.dp)
                        .floatingGlass(palette, CircleShape)
                        .clip(CircleShape)
                        .padding(horizontal = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(1.dp)
                ) {
                    Box(
                        modifier = Modifier
                            .size(36.dp)
                            .testTag("reader_refresh_btn")
                            .clip(CircleShape)
                            .pointerHoverIcon(PointerIcon.Hand)
                            .clickable(enabled = !isReaderRefreshing, onClick = onRefreshClick),
                        contentAlignment = Alignment.Center
                    ) {
                        LinDoRefreshActionIcon(
                            isRefreshing = isReaderRefreshing,
                            contentDescription = LinDoCommonCopy.REFRESH.text,
                            size = 18.5.dp,
                            tint = palette.inkSecondary,
                            refreshingTint = palette.brandGold,
                            failed = readerLastRefreshFailed || hasLoadError,
                            resetKey = topicId
                        )
                    }
                    ReaderPinTopicButton(
                        metadata = pinMetadata,
                        hasLoadedDetail = hasLoadedDetail
                    )
                    TonalCircleIconButton(
                        icon = if (isBookmarked) LinDoIcons.BookmarkFilled else LinDoIcons.Bookmark,
                        contentDescription = LinDoReaderCopy.BOOKMARK_ACTION.text,
                        tint = if (isBookmarked) palette.brandGold else palette.inkSecondary,
                        onClick = onBookmarkClick
                    )
                    TonalCircleIconButton(
                        icon = LinDoIcons.MoreHoriz,
                        contentDescription = LinDoReaderCopy.MORE_ACTIONS_DESC.text,
                        tint = if (showTopMoreMenu) palette.brandGold else palette.inkSecondary,
                        onClick = onToggleMoreMenu
                    )
                }
            }
        )
        secondaryStrips()
    }
}

@Composable
internal fun TopicReaderFloatingBottomActions(
    modifier: Modifier,
    controlsBottom: Dp,
    navigationPillHeight: Dp,
    resumedFloorBanner: Int?,
    replyReturnFloor: Int?,
    canQuickEditMainPost: Boolean,
    isDetailInitialLoading: Boolean,
    loadingOpEdit: Boolean,
    isReplyLocked: Boolean,
    isTopicArchived: Boolean,
    readerAuthorized: Boolean,
    lotteryReplyLabel: String?,
    showQuickImmersive: Boolean = true,
    jumpControlsEnabled: Boolean,
    onFloatingActionsWidth: ((Dp) -> Unit)?,
    onFloatingActionsHeight: (Dp) -> Unit,
    onBackToTopClick: () -> Unit,
    onReturnFloorClick: (Int) -> Unit,
    onJumpToFirstCommentClick: () -> Unit = {},
    showJumpToFirstComment: Boolean = false,
    onQuickEditMainPost: () -> Unit,
    onToggleImmersiveReader: () -> Unit = {},
    onOpenTopicReply: () -> Unit,
    floorCounter: @Composable (Modifier) -> Unit
) {
    val palette = LocalPalette.current
    val density = LocalDensity.current
    DisposableEffect(onFloatingActionsWidth) {
        onDispose { onFloatingActionsWidth?.invoke(0.dp) }
    }
    Column(
        modifier = modifier
            .padding(end = ReaderActionMargin, bottom = controlsBottom)
            .onSizeChanged {
                with(density) {
                    onFloatingActionsHeight(it.height.toDp())
                    onFloatingActionsWidth?.invoke(it.width.toDp())
                }
            },
        horizontalAlignment = Alignment.End,
        verticalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        resumedFloorBanner?.let { resumedFloor ->
            Row(
                modifier = Modifier
                    .testTag("topic_resume_floor_pill")
                    .floatingGlass(palette)
                    .padding(start = 12.dp, end = 6.dp, top = 5.dp, bottom = 5.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Text(
                    text = "已定位到上次查看的第 $resumedFloor 楼",
                    fontSize = 12.sp,
                    color = palette.inkSecondary
                )
                Text(
                    text = "回主楼",
                    fontSize = 12.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = palette.activeChipText,
                    modifier = Modifier
                        .testTag("topic_resume_back_to_top_btn")
                        .clip(RoundedCornerShape(12.dp))
                        .clickable(enabled = jumpControlsEnabled, onClick = onBackToTopClick)
                        .padding(horizontal = 6.dp, vertical = 3.dp)
                )
            }
        }
        replyReturnFloor?.let { floor ->
            TextButton(
                onClick = { onReturnFloorClick(floor) },
                enabled = jumpControlsEnabled,
                modifier = Modifier.floatingGlass(palette)
            ) { Text(LinDoReaderCopy.RETURN_TO_FLOOR.format(floor), color = palette.inkPrimary) }
        }
        if (showJumpToFirstComment) {
            JumpToFirstCommentPill(
                enabled = jumpControlsEnabled,
                inFloatingGlass = true,
                onClick = onJumpToFirstCommentClick
            )
        }
        Row(
            modifier = Modifier.heightIn(min = navigationPillHeight),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            if (canQuickEditMainPost && !isDetailInitialLoading) {
                Row(
                    modifier = Modifier
                        .height(48.dp)
                        .floatingGlass(palette)
                        .clip(CircleShape)
                        .testTag("op_quick_edit_topic_button")
                        .clickable(enabled = !loadingOpEdit, onClick = onQuickEditMainPost)
                        .padding(horizontal = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp)
                ) {
                    Icon(
                        imageVector = LinDoIcons.Edit,
                        contentDescription = "编辑主贴",
                        modifier = Modifier.size(15.dp),
                        tint = palette.brandGold
                    )
                    Text(
                        text = if (loadingOpEdit) "加载…" else "主贴",
                        fontSize = 12.5.sp,
                        fontWeight = FontWeight.Medium,
                        color = palette.inkPrimary,
                        maxLines = 1
                    )
                }
            }
            floorCounter(Modifier.floatingGlass(palette))
            TopicReaderFloatingReplyAndImmersiveCapsule(
                showQuickImmersive = showQuickImmersive,
                isDetailInitialLoading = isDetailInitialLoading,
                isReplyLocked = isReplyLocked,
                isTopicArchived = isTopicArchived,
                readerAuthorized = readerAuthorized,
                lotteryReplyLabel = lotteryReplyLabel,
                onToggleImmersiveReader = onToggleImmersiveReader,
                onOpenTopicReply = onOpenTopicReply
            )
        }
    }
}

@Composable
internal fun TopicPmInviteDialog(
    query: String,
    onQueryChange: (String) -> Unit,
    error: String?,
    searching: Boolean,
    busy: Boolean,
    candidates: List<MentionCandidate>,
    onInvite: (String) -> Unit,
    onDismiss: () -> Unit
) {
    val palette = LocalPalette.current
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = palette.cardSurface,
        title = {
            Text(
                text = "邀请成员加入私信",
                fontSize = 16.sp,
                fontWeight = FontWeight.Bold,
                color = palette.inkPrimary
            )
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlinedTextField(
                    value = query,
                    onValueChange = onQueryChange,
                    singleLine = true,
                    enabled = !busy,
                    placeholder = {
                        Text("输入用户名搜索并邀请…", fontSize = 13.sp, color = palette.inkTertiary)
                    },
                    modifier = Modifier
                        .fillMaxWidth()
                        .testTag("pm_invite_search_input"),
                    colors = OutlinedTextFieldDefaults.colors(
                        focusedBorderColor = palette.activeChipText,
                        unfocusedBorderColor = palette.hairline,
                        focusedTextColor = palette.inkPrimary,
                        unfocusedTextColor = palette.inkPrimary
                    )
                )
                error?.let { err ->
                    Text(err, fontSize = 12.sp, color = Color(0xFFEF4444))
                }
                if (searching) {
                    Text("正在搜索用户…", fontSize = 12.sp, color = palette.inkTertiary)
                } else if (candidates.isNotEmpty()) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(max = 200.dp)
                            .verticalScroll(rememberScrollState()),
                        verticalArrangement = Arrangement.spacedBy(4.dp)
                    ) {
                        candidates.forEach { candidate ->
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clip(RoundedCornerShape(8.dp))
                                    .background(palette.subtleSurface)
                                    .clickable(enabled = !busy) { onInvite(candidate.handle) }
                                    .padding(horizontal = 10.dp, vertical = 7.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                SmartAvatar(
                                    username = candidate.handle,
                                    avatarTemplate = candidate.avatarUrl,
                                    animatedAvatar = null,
                                    size = 24.dp,
                                    enableAnimations = false
                                )
                                Column(Modifier.weight(1f)) {
                                    Text(
                                        text = candidate.displayName.ifBlank { candidate.handle },
                                        fontSize = 13.sp,
                                        fontWeight = FontWeight.Medium,
                                        color = palette.inkPrimary,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                    Text(
                                        text = "@${candidate.handle}",
                                        fontSize = 11.5.sp,
                                        color = palette.inkTertiary,
                                        maxLines = 1
                                    )
                                }
                                Text(
                                    text = if (busy) "邀请中…" else "邀请",
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = palette.activeChipText
                                )
                            }
                        }
                    }
                } else if (query.trim().removePrefix("@").isNotEmpty()) {
                    Text(
                        text = "未找到匹配建议，可直接点击下方按钮按用户名邀请",
                        fontSize = 11.8.sp,
                        color = palette.inkTertiary
                    )
                }
            }
        },
        confirmButton = {
            val cleanInput = query.trim().removePrefix("@")
            TextButton(
                enabled = cleanInput.isNotBlank() && !busy,
                onClick = { onInvite(cleanInput) }
            ) {
                Text(if (busy) "邀请中…" else "发送邀请", color = palette.activeChipText)
            }
        },
        dismissButton = {
            TextButton(
                enabled = !busy,
                onClick = onDismiss
            ) {
                Text(LinDoCommonCopy.CANCEL.text, color = palette.inkSecondary)
            }
        }
    )
}

@Composable
internal fun FeedPaneCollapseHeaderButton(
    isFeedPaneCollapsed: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier.size(48.dp)
) {
    val palette = LocalPalette.current
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    val pressed by interaction.collectIsPressedAsState()
    val focused by interaction.collectIsFocusedAsState()
    val tint = when {
        isFeedPaneCollapsed -> palette.brandGold
        pressed || focused -> palette.inkPrimary
        hovered -> androidx.compose.ui.graphics.lerp(palette.inkSecondary, palette.inkPrimary, 0.6f)
        else -> palette.inkSecondary
    }
    Box(
        modifier = modifier
            .testTag("reader_toggle_feed_pane_btn")
            .pointerHoverIcon(PointerIcon.Hand)
            .clickable(interactionSource = interaction, indication = null, role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        Icon(
            imageVector = if (isFeedPaneCollapsed) LinDoIcons.PanelLeftOpen else LinDoIcons.PanelLeftClose,
            contentDescription = if (isFeedPaneCollapsed) "展开话题列表" else "收起话题列表",
            modifier = Modifier.size(21.dp),
            tint = tint
        )
    }
}

@Composable
internal fun ReaderPaneCollapseHeaderButton(
    isReaderPaneCollapsed: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier.size(32.dp)
) {
    val palette = LocalPalette.current
    Box(
        modifier = modifier
            .clip(CircleShape)
            .testTag("feed_toggle_reader_pane_btn")
            .pointerHoverIcon(PointerIcon.Hand)
            .clickable(role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        Icon(
            imageVector = if (isReaderPaneCollapsed) LinDoIcons.PanelRightOpen else LinDoIcons.PanelRightClose,
            contentDescription = if (isReaderPaneCollapsed) "展开阅读区" else "收起阅读区",
            modifier = Modifier.size(18.dp),
            tint = palette.inkSecondary
        )
    }
}

@Composable
internal fun ReaderCloseButton(size: Dp, onClick: () -> Unit) {
    val palette = LocalPalette.current
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    val pressed by interaction.collectIsPressedAsState()
    val focused by interaction.collectIsFocusedAsState()
    val tint = when {
        pressed || focused -> palette.inkPrimary
        hovered -> androidx.compose.ui.graphics.lerp(palette.inkSecondary, palette.inkPrimary, 0.6f)
        else -> palette.inkSecondary
    }
    Box(
        modifier = Modifier.size(size)
            .pointerHoverIcon(PointerIcon.Hand)
            .clickable(interactionSource = interaction, indication = null, role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        Icon(LinDoIcons.Close, "关闭当前帖子", Modifier.size(19.dp), tint = tint)
    }
}

@Composable
internal fun ReaderPinTopicButton(
    metadata: PinnedTopicEntry,
    hasLoadedDetail: Boolean
) {
    val palette = LocalPalette.current
    val isPinned = PinnedTopicsStore.isPinned(metadata.topicId)
    LaunchedEffect(metadata, hasLoadedDetail, isPinned) {
        if (hasLoadedDetail && isPinned && metadata.title.isNotBlank()) {
            PinnedTopicsStore.updateMetadataIfPinned(
                topicId = metadata.topicId,
                title = metadata.title,
                categoryName = metadata.categoryName,
                categoryColorHex = metadata.categoryColorHex,
                categoryRestricted = metadata.categoryRestricted,
                tags = metadata.tags,
                authorUsername = metadata.authorUsername,
                authorAvatarTemplate = metadata.authorAvatarTemplate,
                opVerified = metadata.opVerified
            )
        }
    }
    TonalCircleIconButton(
        icon = if (isPinned) LinDoIcons.PinFilled else LinDoIcons.Pin,
        contentDescription = if (isPinned) "取消固定帖子" else "固定帖子",
        tint = if (isPinned) palette.brandGold else palette.inkSecondary,
        modifier = Modifier.testTag("reader_pin_btn"),
        onClick = {
            PinnedTopicsStore.toggle(
                topicId = metadata.topicId,
                title = metadata.title,
                categoryName = metadata.categoryName,
                categoryColorHex = metadata.categoryColorHex,
                categoryRestricted = metadata.categoryRestricted,
                tags = metadata.tags,
                authorUsername = metadata.authorUsername,
                authorAvatarTemplate = metadata.authorAvatarTemplate,
                opVerified = metadata.opVerified
            )
        }
    )
}

@Composable
internal fun TonalCircleIconButton(
    icon: ImageVector,
    contentDescription: String,
    tint: Color,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    Box(
        modifier = modifier
            .size(36.dp)
            .pointerHoverIcon(PointerIcon.Hand)
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        Icon(
            imageVector = icon,
            contentDescription = contentDescription,
            modifier = Modifier.size(19.dp),
            tint = tint
        )
    }
}

internal const val OfficialModeratorIcon = "https://cdn.ldstatic.com/svg-sprite/linux.do/icon/shield-halved.svg"

/**
 * Linux.do Web 帖子/评论楼层 (`article.onscreen-post`)：
 * - 头部：作者、身份信息、相对时间与当前楼层。
 * - 正文：干净通透的 AST 渲染（引用块、代码高亮与一键复制、配图、折叠块）
 * - 底部操作栏 (`nav.post-controls`)：
 *   - 左侧：**仅展示该楼层真实收到的表情回应 (`post.reactions`)**，绝不默认塞入未发生的假表情按钮！
 *   - 右侧：Web 风格清爽线性图标操作（`♡` 点赞、`😊+` 展开表情选择器、复制楼层链接、引用 `❝`、回复 `↩`）
 */
internal fun isPostOwnedByAccount(
    post: PostItemModel,
    accountId: Int?,
    accountUsername: String?
): Boolean {
    if (post.yours) return true
    if (accountId != null && accountId > 0 && post.userId > 0) {
        return post.userId == accountId
    }
    return !accountUsername.isNullOrBlank() && post.username.equals(accountUsername, ignoreCase = true)
}

internal fun isPostReactionBlocked(
    post: PostItemModel,
    accountId: Int?,
    accountUsername: String?,
    isDeletedPost: Boolean,
    isTopicArchived: Boolean,
    hasMyReaction: Boolean
): Boolean {
    if (isPostOwnedByAccount(post, accountId, accountUsername)) return true
    if (isDeletedPost || post.isSmallAction || isTopicArchived) return true
    if (!post.canLike && !hasMyReaction) return true
    return false
}

