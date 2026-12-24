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

import do_.linux.lindo.core.links.NativeFeature
import do_.linux.lindo.core.links.resolveFeature
import do_.linux.lindo.core.update.AppUpdateManager
import do_.linux.lindo.core.network.QrLoginManager
import do_.linux.lindo.core.network.ForumConnectionStage
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.saveable.rememberSaveable
import coil3.disk.directory
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.awaitHorizontalTouchSlopOrCancellation
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.horizontalDrag
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.layout.requiredWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.wrapContentWidth
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.unit.Velocity
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.InlineTextContent
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.appendInlineContent
import androidx.compose.foundation.verticalScroll
import androidx.compose.ui.text.Placeholder
import androidx.compose.ui.text.PlaceholderVerticalAlign
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.VerticalDivider
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.key
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEvent
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.isAltPressed
import androidx.compose.ui.input.key.isCtrlPressed
import androidx.compose.ui.input.key.isMetaPressed
import androidx.compose.ui.input.key.isShiftPressed
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.PointerIcon
import androidx.compose.ui.input.pointer.pointerHoverIcon
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.zIndex
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import do_.linux.lindo.core.connect.ScreenTrackEngine
import do_.linux.lindo.core.connect.UserPresenceService
import do_.linux.lindo.core.copy.*
import do_.linux.lindo.core.model.ReaderScrollAnchor
import do_.linux.lindo.core.model.BadgeInjector
import do_.linux.lindo.core.model.BadgeType
import do_.linux.lindo.core.model.BoostInputStats
import do_.linux.lindo.core.model.CommunitySearchResult
import do_.linux.lindo.core.model.FlairInfo
import do_.linux.lindo.core.model.GrantedBadge
import do_.linux.lindo.core.model.afterTailUnloadedStreamIds
import do_.linux.lindo.core.model.decodeDiscourseHtmlSnippet
import do_.linux.lindo.core.model.mergeTopicPosts
import do_.linux.lindo.core.model.middleGapStreamIdsBetween
import do_.linux.lindo.core.model.previousUnloadedStreamIds
import do_.linux.lindo.core.model.remainingUnloadedStreamIds
import do_.linux.lindo.core.model.resolveContiguousJumpWindowPosts
import do_.linux.lindo.core.model.resolveJumpPostIndex
import do_.linux.lindo.core.model.PendingFeedApplyDecision
import do_.linux.lindo.core.model.PendingFeedSnapshot
import do_.linux.lindo.core.model.PostBoostItem
import do_.linux.lindo.core.model.PostItemModel
import do_.linux.lindo.core.model.PostReactionItem
import do_.linux.lindo.core.model.PrivateMessageSendOutcome
import do_.linux.lindo.core.model.TopicDetailModel
import do_.linux.lindo.core.model.TopicSummary
import do_.linux.lindo.core.model.TopicUser
import do_.linux.lindo.core.model.PendingPostItem
import do_.linux.lindo.core.model.UserActivityItem
import do_.linux.lindo.core.model.UserFullProfileSummary
import do_.linux.lindo.core.model.UserNotificationItem
import do_.linux.lindo.core.model.countEffectivePendingTopics
import do_.linux.lindo.core.model.evaluatePendingFeedPoll
import do_.linux.lindo.core.model.formatPendingNewCount
import do_.linux.lindo.core.model.resolvePendingFeedApply
import do_.linux.lindo.core.network.ApiFailureKind
import do_.linux.lindo.core.network.ApiReadException
import do_.linux.lindo.core.network.AuthenticatedUserProfile
import do_.linux.lindo.core.network.BrowseTagOption
import do_.linux.lindo.core.network.CloudDraftItem
import do_.linux.lindo.core.network.FollowUserEntry
import do_.linux.lindo.core.network.LinuxDoCategoryMeta
import do_.linux.lindo.core.network.LinuxDoRepository
import do_.linux.lindo.core.network.MentionCandidate
import do_.linux.lindo.core.network.NetworkRecoveryPolicy
import do_.linux.lindo.core.network.NotificationReadCoordinator
import do_.linux.lindo.core.network.forumUnread
import do_.linux.lindo.core.network.PlatformMediaPicker
import do_.linux.lindo.core.network.UploadedMediaResult
import do_.linux.lindo.core.network.UserAccountPreferencesSnapshot
import do_.linux.lindo.core.network.SavedAccounts
import do_.linux.lindo.core.network.UserApiKeyAuthManager
import do_.linux.lindo.core.network.WebPagePurpose
import do_.linux.lindo.core.network.webPagePurpose
import do_.linux.lindo.core.compose.*
import do_.linux.lindo.core.diagnostics.DiagnosticCategory
import do_.linux.lindo.core.diagnostics.LinDoDiagnosticLogger
import do_.linux.lindo.core.badge.UniversalBadgeEngine
import do_.linux.lindo.core.render.postPreviewText
import do_.linux.lindo.core.render.InlineReplyPreview
import do_.linux.lindo.core.render.inlineReplyPreview
import do_.linux.lindo.core.render.postQuoteMarkup
import do_.linux.lindo.core.render.DiscourseAstParser
import do_.linux.lindo.core.render.PostBlockNode
import do_.linux.lindo.core.site.LinuxDoEmojiCatalog
import do_.linux.lindo.core.site.LinuxDoSiteRules
import do_.linux.lindo.core.site.AuthorFeedbackSpec
import do_.linux.lindo.core.site.AdvancedSearchFilter
import do_.linux.lindo.core.site.PinnedTopicEntry
import do_.linux.lindo.core.site.PinnedTopicsStore
import do_.linux.lindo.core.site.buildAdvancedSearchQuery
import do_.linux.lindo.core.site.parseShortPostPermalink
import do_.linux.lindo.core.model.TopicFilterTransition
import do_.linux.lindo.core.model.TopicRepliesFilterMode
import do_.linux.lindo.core.model.CommunitySearchUserHit
import do_.linux.lindo.core.model.CommunitySearchTagHit
import do_.linux.lindo.ui.components.LinDoIcons
import do_.linux.lindo.ui.components.LocalIsWebModalActive
import do_.linux.lindo.ui.components.LocalLinDoListScrolling
import do_.linux.lindo.ui.components.LocalLinDoNetworkRestoreVersion
import do_.linux.lindo.ui.components.LocalOpenInAppWebUrl
import do_.linux.lindo.ui.components.LocalRequestGuestLogin
import do_.linux.lindo.ui.components.LocalSiteVerificationRestoreVersion
import do_.linux.lindo.ui.components.OfficialBadgeArtwork
import do_.linux.lindo.ui.components.PostGrantedBadgeIcon
import lindo.composeapp.generated.resources.*
import org.jetbrains.compose.resources.painterResource
import do_.linux.lindo.ui.components.SmartAvatar
import do_.linux.lindo.ui.components.UniversalBadgeChip
import do_.linux.lindo.ui.components.UserTitleTag
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withContext
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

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

