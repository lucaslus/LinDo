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

/**
 * Gemini 风格帖子详情阅读器：
 * - 顶栏：Tonal 圆形按钮 + 楼主身份胶囊
 * - 卡片式阅读流：主帖与回复均位于柔和的 `#FFFFFF` 圆角卡片中，告别杂乱分割线
 * - 底栏：Gemini 标志性悬浮胶囊输入栏（Floating Prompt Pill）
 */
@Composable
internal fun CommunityTopicReaderPane(
    summary: TopicSummary?,
    detail: TopicDetailModel?,
    targetPostNumber: Int? = null,
    resumedFromHistory: Boolean = false,
    targetPostFooter: Boolean = false,
    targetFloorJumpNonce: Int = 0,
    isAuthorized: Boolean = UserApiKeyAuthManager.isAuthorized(),
    initialReplyDraft: CloudDraftItem? = null,
    onConsumeReplyDraft: () -> Unit = {},
    composerExitInterceptor: ComposerExitInterceptor? = null,
    isLoading: Boolean,
    enableAnimations: Boolean,
    showBackButton: Boolean,
    navigationDockHeight: Dp = 0.dp,
    onFloatingActionsWidth: ((Dp) -> Unit)? = null,
    horizontalCenterInset: Dp = 0.dp,
    isFeedPaneCollapsed: Boolean = false,
    onToggleFeedPaneCollapse: (() -> Unit)? = null,
    onBack: () -> Unit,
    onRefresh: () -> Unit,
    onUnavailable: () -> Unit = onBack,
    onDetailUpdated: (TopicDetailModel) -> Unit,
    onInspectBadge: (GrantedBadge) -> Unit,
    onInspectUser: (String) -> Unit,
    onSelectTag: (String) -> Unit = {},
    onOpenWebUrl: (String) -> Unit = {},
    onRequestLogin: () -> Unit,
    pauseLiveUpdates: Boolean = false,
    onLivePosts: ((Int, List<PostItemModel>) -> Unit)? = null,
    openTopicsBar: (@Composable (Int?) -> Unit)? = null,
    openTabs: OpenTopicTabs? = null,
    onCloseTopic: (() -> Unit)? = null,
    resumedTabView: OpenTopicView? = null,
    onTopicEdited: (suspend (Int) -> Unit)? = null
) {
    val basePalette = LocalPalette.current
    val customPrefs = CommunityCustomization.preferences
    var immersiveReaderActive by remember(summary?.id) {
        mutableStateOf(summary != null && customPrefs.defaultImmersiveReader)
    }
    var showImmersiveTypographySheet by remember(summary?.id) { mutableStateOf(false) }
    var showTopicExportSheet by remember(summary?.id) { mutableStateOf(false) }
    val immersiveStyle = remember(
        immersiveReaderActive,
        customPrefs.readerFontFamily,
        customPrefs.readerFontStep,
        customPrefs.readerWidthMode,
        customPrefs.readerPaperMode
    ) {
        ImmersiveReaderStyle(
            active = immersiveReaderActive,
            fontFamilyKey = customPrefs.readerFontFamily,
            fontStep = customPrefs.readerFontStep,
            widthMode = customPrefs.readerWidthMode,
            paperMode = customPrefs.readerPaperMode
        )
    }
    ImmersiveFeedCollapseSyncEffect(
        immersiveActive = immersiveReaderActive,
        showBackButton = showBackButton,
        isFeedPaneCollapsed = isFeedPaneCollapsed,
        onToggleFeedPaneCollapse = onToggleFeedPaneCollapse
    )
    val palette = remember(basePalette, immersiveStyle) {
        applyImmersivePaperPalette(basePalette, immersiveStyle)
    }
    DisposableEffect(summary?.id) {
        if (summary != null) {
            ImmersiveReaderShortcutBridge.onToggle = {
                immersiveReaderActive = !immersiveReaderActive
            }
        }
        onDispose {
            ImmersiveReaderShortcutBridge.onToggle = null
        }
    }
    val fontScale = LocalFontScale.current
    val clipboardManager = LocalClipboardManager.current
    val scope = rememberCoroutineScope()

    if (summary == null) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(palette.canvas)
        ) {
            ReaderEmptyState()
            if (!showBackButton && onToggleFeedPaneCollapse != null) {
                Box(
                    modifier = Modifier
                        .align(Alignment.TopStart)
                        .windowInsetsPadding(WindowInsets.statusBars)
                        .padding(horizontal = 12.dp, vertical = 10.dp)
                ) {
                    FeedPaneCollapseHeaderButton(
                        isFeedPaneCollapsed = isFeedPaneCollapsed,
                        onClick = onToggleFeedPaneCollapse,
                        modifier = Modifier.size(if (isAndroidRuntime) 42.dp else 48.dp)
                    )
                }
            }

        }
        return
    }

    var isBookmarked by remember(summary.id, detail?.bookmarked) {
        mutableStateOf(detail?.bookmarked ?: false)
    }
    var topicBookmarkId by remember(summary.id, detail?.bookmarkId, detail?.posts) {
        mutableStateOf(
            detail?.bookmarkId
                ?: detail?.posts?.firstOrNull { it.postNumber == 1 }?.bookmarkId
                ?: LinuxDoRepository.cachedTopicBookmarkId(summary.id)
        )
    }
    var topicBookmarkName by remember(summary.id, detail?.bookmarkName) {
        mutableStateOf(
            detail?.bookmarkName
                ?: detail?.posts?.firstOrNull { it.postNumber == 1 }?.bookmarkName
        )
    }
    var topicBookmarkReminderAt by remember(summary.id, detail?.bookmarkReminderAt) {
        mutableStateOf(
            detail?.bookmarkReminderAt
                ?: detail?.posts?.firstOrNull { it.postNumber == 1 }?.bookmarkReminderAt
        )
    }
    val latestDetail by androidx.compose.runtime.rememberUpdatedState(detail)
    var showRemoveBookmark by remember(summary.id) { mutableStateOf(false) }
    var bookmarkBusy by remember(summary.id) { mutableStateOf(false) }
    var bookmarkError by remember(summary.id) { mutableStateOf<String?>(null) }
    fun setBookmark(value: Boolean) {
        if (bookmarkBusy) return
        launchTopicBookmarkToggle(
            topicId = summary.id,
            value = value,
            currentDetailSnapshot = detail,
            existingBookmarkId = topicBookmarkId,
            latestDetailProvider = { latestDetail },
            scope = scope,
            onBusyChanged = { bookmarkBusy = it },
            onErrorChanged = { bookmarkError = it },
            onBookmarkedChanged = { bookmarked, nextId ->
                isBookmarked = bookmarked
                topicBookmarkId = nextId
            },
            onDetailUpdated = onDetailUpdated,
            onDismissRemoveDialog = { showRemoveBookmark = false }
        )
    }
    val restoredView = resumedTabView?.takeIf { it.detail.id == summary.id }
    var filterMode by remember(summary.id) {
        mutableStateOf(restoredView?.filter ?: TopicRepliesFilterMode.ALL)
    }
    val onlyOpFilter = filterMode == TopicRepliesFilterMode.ONLY_OP
    val summaryFilter = filterMode == TopicRepliesFilterMode.SUMMARY
    var cachedAllDetail by remember(summary.id) { mutableStateOf<TopicDetailModel?>(null) }
    var changingReaderFilter by remember(summary.id) { mutableStateOf(false) }
    var showTopicToc by remember(summary.id) { mutableStateOf(false) }
    var showNotificationLevelSheet by remember(summary.id) { mutableStateOf(false) }
    val tocScrollController = remember(summary.id) { TocHeadingScrollController() }
    var showInTopicFind by remember(summary.id) { mutableStateOf(false) }
    var inTopicFindField by remember(summary.id) { mutableStateOf(TextFieldValue("")) }
    var committedInTopicFindQuery by remember(summary.id) { mutableStateOf("") }
    val debouncedInTopicFindQuery by rememberDebouncedValue(
        rawValue = committedInTopicFindQuery,
        delayMs = IN_TOPIC_FIND_DEBOUNCE_MS,
        resetKey = summary.id
    )
    var revisionPostId by remember(summary.id) { mutableStateOf<Int?>(null) }
    var reactionUsersPostId by remember(summary.id) { mutableStateOf<Int?>(null) }
    var bookmarkEditorTarget by remember(summary.id) { mutableStateOf<BookmarkEditorTarget?>(null) }
    LaunchedEffect(detail, filterMode) {
        if (filterMode == TopicRepliesFilterMode.ALL && detail != null && detail.id == summary.id && detail.posts.isNotEmpty()) {
            cachedAllDetail = detail
        }
    }
    var notificationLevel by remember(summary.id) {
        mutableStateOf(TopicNotificationLevel.fromCode(detail?.notificationLevel ?: 1))
    }
    LaunchedEffect(detail?.notificationLevel) {
        detail?.notificationLevel?.let { notificationLevel = TopicNotificationLevel.fromCode(it) }
    }
    val netRestoreVer = LocalLinDoNetworkRestoreVersion.current
    var lastHandledNetRestoreVer by remember { mutableIntStateOf(netRestoreVer) }
    val siteVerifyVer = LocalSiteVerificationRestoreVersion.current
    var lastHandledSiteVerifyVer by remember { mutableIntStateOf(siteVerifyVer) }
    var isLoadingMorePosts by remember(summary.id) { mutableStateOf(false) }
    var loadingEarlierPosts by remember(summary.id) { mutableStateOf(false) }
    var isLoadingGapPosts by remember(summary.id) { mutableStateOf(false) }
    val readerWindow = remember(summary.id, filterMode) { Any() }
    val currentReaderWindow by rememberUpdatedState(readerWindow)
    var appliedGapBatch by remember(readerWindow, detail?.posts, detail?.streamIds) { mutableStateOf<List<Int>?>(null) }
    val failedGaps = remember(readerWindow) { mutableStateMapOf<Int, String>() }
    val inlineReplyCache = remember(summary.id) { mutableStateMapOf<Int, InlineReplyResult>() }
    var isRefreshingTail by remember(summary.id) { mutableStateOf(false) }
    var tailRefreshFeedback by remember(summary.id) { mutableStateOf<String?>(null) }
    LaunchedEffect(tailRefreshFeedback) {
        if (tailRefreshFeedback != null) {
            delay(2_600L)
            tailRefreshFeedback = null
        }
    }
    var loadMorePostsError by remember(summary.id) { mutableStateOf(false) }
    var floorLoadError by remember(summary.id) { mutableStateOf<String?>(null) }
    var copiedShareLink by remember(summary.id) { mutableStateOf(false) }
    LaunchedEffect(copiedShareLink) {
        if (copiedShareLink) {
            delay(2000L)
            copiedShareLink = false
        }
    }
    var showFloorNavigator by remember(summary.id) { mutableStateOf(false) }

    // 回复编辑器状态
    var showReplySheet by remember(summary.id) { mutableStateOf(false) }
    var replyTargetPostNumber by remember(summary.id) { mutableStateOf<Int?>(null) }
    var replyTargetUsername by remember(summary.id) { mutableStateOf<String?>(null) }
    var replyInitialQuote by remember(summary.id) { mutableStateOf("") }
    var replyCloudDraft by remember(summary.id) { mutableStateOf<CloudDraftItem?>(null) }

    var pendingDeletePost by remember(summary.id) { mutableStateOf<PostItemModel?>(null) }
    var deletingPost by remember(summary.id) { mutableStateOf(false) }
    var deletePostError by remember(summary.id) { mutableStateOf<String?>(null) }

    // 编辑本人已发楼层状态
    var editingPost by remember(summary.id) { mutableStateOf<PostItemModel?>(null) }

    val catColor = remember(detail?.categoryColorHex ?: summary.categoryColorHex) {
        LinuxDoSiteRules.parseHexColor(detail?.categoryColorHex ?: summary.categoryColorHex)
    }
    val op = summary.originalPoster
    val posts = detail?.posts.orEmpty()
    val postsByNumber = remember(posts) { posts.associateBy { it.postNumber } }
    val repliesByParent = remember(posts) {
        posts.filter { it.replyToPostNumber != null }.groupBy { it.replyToPostNumber }
    }
    val inlineRepliesExpandedByPostId = remember(summary.id) { mutableStateMapOf<Int, Boolean>() }
    val effectiveOpUsername = remember(posts, op.username, detail?.originalPosterUsername) {
        detail?.originalPosterUsername ?: posts.firstOrNull { it.postNumber == 1 }?.username?.takeIf { it.isNotBlank() } ?: op.username
    }
    val streamIds = detail?.streamIds.orEmpty()
    val loadedIds = remember(posts) { posts.map { it.id }.toSet() }

    // 最佳解答 (discourse-solved) 与私信归档/参与者管理状态
    val readerGuestLoginGate = LocalRequestGuestLogin.current
    var solutionBusyPostId by remember(summary.id) { mutableStateOf<Int?>(null) }
    var readerActionNotice by remember(summary.id) { mutableStateOf<String?>(null) }
    val guestResume = LocalGuestReturn.current
    fun requestReplyLogin(post: PostItemModel? = null, quote: String = "") {
        guestResume?.waiting = GuestReply(summary.id, post?.postNumber, post?.id, quote)
        readerGuestLoginGate?.invoke(
            post?.let { "登录后回复 ${it.postNumber} 楼" } ?: GuestGateScenario.REPLY_TOPIC.titleCopy.text,
            post?.let { "登录后回到这里，继续回复 @${it.username}。" } ?: GuestGateScenario.REPLY_TOPIC.subtitleCopy.text
        ) ?: onRequestLogin()
    }
    LaunchedEffect(isAuthorized, guestResume?.ready, detail, isLoading) {
        val waiting = guestResume?.ready ?: return@LaunchedEffect
        if (!isAuthorized || waiting.topic != summary.id || isLoading || detail == null) return@LaunchedEffect
        guestResume.ready = null
        val target = posts.firstOrNull { it.id == waiting.post && it.postNumber == waiting.floor }
        if (detail.loadError != null || detail.unavailable || detail.closed || detail.archived ||
            detail.archetype != "regular" || (waiting.post != null && target == null)) {
            readerActionNotice = "暂时无法回复原楼层，请确认帖子状态"
        } else {
            replyTargetPostNumber = target?.postNumber
            replyTargetUsername = target?.username
            replyInitialQuote = if (target != null && waiting.quote.isNotBlank())
                postQuoteMarkup(target.username, target.postNumber, summary.id, waiting.quote) else ""
            replyCloudDraft = null
            showReplySheet = true
        }
    }
    LaunchedEffect(readerActionNotice) {
        if (readerActionNotice != null) {
            delay(2_400L)
            readerActionNotice = null
        }
    }
    var pmArchiveBusy by remember(summary.id) { mutableStateOf(false) }
    var showPmInviteDialog by remember(summary.id) { mutableStateOf(false) }
    var pmInviteQuery by remember(summary.id) { mutableStateOf("") }
    var pmInviteCandidates by remember(summary.id) { mutableStateOf<List<MentionCandidate>>(emptyList()) }
    var pmInviteSearching by remember(summary.id) { mutableStateOf(false) }
    var pmInviteBusy by remember(summary.id) { mutableStateOf(false) }
    var pmInviteError by remember(summary.id) { mutableStateOf<String?>(null) }
    var pendingRemovePmUser by remember(summary.id) { mutableStateOf<TopicUser?>(null) }
    var pmRemoveBusy by remember(summary.id) { mutableStateOf(false) }
    var pmRemoveError by remember(summary.id) { mutableStateOf<String?>(null) }

    LaunchedEffect(showPmInviteDialog, pmInviteQuery) {
        if (!showPmInviteDialog) {
            pmInviteCandidates = emptyList()
            pmInviteSearching = false
            return@LaunchedEffect
        }
        val q = pmInviteQuery.trim().removePrefix("@")
        if (q.isEmpty()) {
            pmInviteCandidates = emptyList()
            pmInviteSearching = false
            return@LaunchedEffect
        }
        pmInviteSearching = true
        delay(220L)
        val existing = latestDetail?.allowedUsers?.map { it.username.lowercase() }?.toSet().orEmpty()
        pmInviteCandidates = runCatching { LinuxDoRepository.searchMentionCandidates(q) }
            .getOrDefault(emptyList())
            .filter { !it.isGroup && it.handle.lowercase() !in existing }
            .take(8)
        pmInviteSearching = false
    }

    fun togglePostSolution(targetPost: PostItemModel, accept: Boolean) {
        if (solutionBusyPostId != null) return
        if (!UserApiKeyAuthManager.isAuthorized()) {
            readerGuestLoginGate?.invoke(
                "登录后采纳最佳解答",
                "登录社区账号后即可标记或取消本话题的最佳解答"
            ) ?: onRequestLogin()
            return
        }
        val prevDetail = latestDetail ?: return
        solutionBusyPostId = targetPost.id
        bookmarkError = null
        val optimisticPosts = prevDetail.posts.map { p ->
            when {
                p.id == targetPost.id -> p.copy(acceptedAnswer = accept)
                accept && p.acceptedAnswer -> p.copy(acceptedAnswer = false)
                else -> p
            }
        }
        onDetailUpdated(
            prevDetail.copy(
                posts = optimisticPosts,
                acceptedAnswerPostNumber = if (accept) targetPost.postNumber else null,
                hasAcceptedAnswer = accept
            )
        )
        scope.launch {
            try {
                val ok = if (accept) {
                    LinuxDoRepository.acceptPostSolution(targetPost.id)
                } else {
                    LinuxDoRepository.unacceptPostSolution(targetPost.id)
                }
                if (ok) {
                    readerActionNotice = if (accept) "已采纳 #${targetPost.postNumber} 为最佳解答" else "已取消采纳最佳解答"
                } else {
                    onDetailUpdated(prevDetail)
                    bookmarkError = LinuxDoRepository.lastMutationErrorOr(
                        if (accept) "采纳最佳解答失败" else "取消采纳失败"
                    )
                }
            } catch (cancelled: kotlinx.coroutines.CancellationException) {
                throw cancelled
            } catch (error: Exception) {
                onDetailUpdated(prevDetail)
                bookmarkError = error.message ?: if (accept) "采纳最佳解答失败" else "取消采纳失败"
            } finally {
                solutionBusyPostId = null
            }
        }
    }

    fun inviteUserToCurrentPm(rawUsername: String) {
        val clean = rawUsername.trim().removePrefix("@")
        if (clean.isBlank() || pmInviteBusy) return
        pmInviteBusy = true
        pmInviteError = null
        scope.launch {
            try {
                if (LinuxDoRepository.inviteUserToPm(summary.id, clean)) {
                    val matched = pmInviteCandidates.firstOrNull { it.handle.equals(clean, ignoreCase = true) }
                    latestDetail?.let { cur ->
                        if (cur.allowedUsers.none { it.username.equals(clean, ignoreCase = true) }) {
                            onDetailUpdated(
                                cur.copy(
                                    allowedUsers = cur.allowedUsers + TopicUser(
                                        id = 0,
                                        username = matched?.handle ?: clean,
                                        name = matched?.displayName?.takeIf { it.isNotBlank() },
                                        avatarTemplate = matched?.avatarUrl.orEmpty()
                                    )
                                )
                            )
                        }
                    }
                    showPmInviteDialog = false
                    pmInviteQuery = ""
                    readerActionNotice = "已邀请 @$clean 加入私信"
                    onRefresh()
                } else {
                    pmInviteError = LinuxDoRepository.lastMutationErrorOr("邀请用户失败，请检查用户名或权限")
                }
            } catch (cancelled: kotlinx.coroutines.CancellationException) {
                throw cancelled
            } catch (error: Exception) {
                pmInviteError = error.message ?: "邀请用户失败"
            } finally {
                pmInviteBusy = false
            }
        }
    }
    val afterTailPostIds = remember(streamIds, posts, loadedIds) {
        afterTailUnloadedStreamIds(streamIds, posts, loadedIds)
    }
    val previousPostIds = remember(streamIds, loadedIds) { previousUnloadedStreamIds(streamIds, loadedIds) }
    val floorJumpState = remember(summary.id) { TopicFloorJumpState() }
    val postCount = detail?.postsCount ?: summary.postsCount
    val totalFloorCount = remember(postCount, detail?.highestPostNumber, summary.highestPostNumber, posts) {
        maxOf(1, postCount, detail?.highestPostNumber ?: 0, summary.highestPostNumber, posts.maxOfOrNull { it.postNumber } ?: 1)
    }
    var filterError by remember(summary.id) { mutableStateOf<String?>(null) }
    var failedFilterTargetMode by remember(summary.id) { mutableStateOf<TopicRepliesFilterMode?>(null) }
    val replyJumpState = remember(summary.id) { PostReplyJumpState() }
    fun jumpToFloor(number: Int, returnTo: Int? = null, exact: Boolean = false, isManualRetry: Boolean = false) {
        launchTopicFloorJump(
            number = number,
            returnTo = returnTo,
            exact = exact,
            isManualRetry = isManualRetry,
            summary = summary,
            totalFloorCount = totalFloorCount,
            onlyOpFilter = onlyOpFilter,
            summaryFilter = summaryFilter,
            changingReaderFilter = changingReaderFilter,
            effectiveOpUsername = effectiveOpUsername,
            posts = posts,
            streamIds = streamIds,
            readerWindow = readerWindow,
            currentReaderWindowProvider = { currentReaderWindow },
            latestDetailProvider = { latestDetail },
            floorJumpState = floorJumpState,
            replyJumpState = replyJumpState,
            scope = scope,
            onDetailUpdated = onDetailUpdated
        )
    }

    val initialTargetPostIdx = remember(summary.id, targetPostNumber, targetFloorJumpNonce, posts.isEmpty()) {
        val targetFloor = targetPostNumber
        if (targetFloor != null && targetFloor > 1 && posts.isNotEmpty()) {
            resolveJumpPostIndex(posts, targetFloor, allowNearestFallback = true)
        } else {
            null
        }
    }
    val initialFirstVisibleIndex = if (initialTargetPostIdx != null && initialTargetPostIdx > 0) {
        initialTargetPostIdx + 1
    } else {
        0
    }
    val readerListState = remember(summary.id, targetFloorJumpNonce, posts.isEmpty()) {
        androidx.compose.foundation.lazy.LazyListState(
            firstVisibleItemIndex = restoredView?.firstIndex ?: initialFirstVisibleIndex,
            firstVisibleItemScrollOffset = restoredView?.offset ?: 0
        )
    }
    val currentReaderListState by rememberUpdatedState(readerListState)
    val pageAnchor = remember(readerWindow, readerListState) { ReaderPageAnchor() }
    androidx.compose.runtime.SideEffect {
        pageAnchor.applyIfReady(readerListState, posts, isLoading, detail?.loadError != null)
    }
    val floorByPostId = remember(posts) { posts.associate { it.id to it.postNumber } }
    val visibleFloorState = remember(readerListState, floorByPostId) {
        derivedStateOf {
            if (readerListState.firstVisibleItemIndex == 0) {
                readerListState.layoutInfo.visibleItemsInfo.firstNotNullOfOrNull {
                    floorByPostId[it.key as? Int]
                } ?: 1
            } else {
                readerListState.layoutInfo.visibleItemsInfo.asReversed().firstNotNullOfOrNull {
                    floorByPostId[it.key as? Int]
                } ?: 1
            }
        }
    }
    if (openTabs != null && detail?.id == summary.id && !changingReaderFilter) {
        SideEffect { openTabs.rememberView(detail, filterMode) }
        LaunchedEffect(openTabs, summary.id, readerListState, floorByPostId) {
            androidx.compose.runtime.snapshotFlow {
                val visible = readerListState.layoutInfo.visibleItemsInfo
                if (visible.isEmpty()) null else Triple(
                    readerListState.firstVisibleItemIndex, readerListState.firstVisibleItemScrollOffset,
                    visible.firstNotNullOfOrNull { floorByPostId[it.key as? Int] }
                )
            }.collect { position ->
                if (position != null) {
                    openTabs.rememberPosition(summary.id, position.first, position.second)
                    position.third?.let { openTabs.rememberFloor(summary.id, it) }
                }
            }
        }
    }
    TopicFloorJumpEffect(
        floorJumpState = floorJumpState,
        isLoading = isLoading,
        hasLoadError = detail?.loadError != null,
        posts = posts,
        readerListState = readerListState
    )

    // 若从云端草稿恢复话题回复，自动填充并展开回复抽屉
    LaunchedEffect(initialReplyDraft, summary.id) {
        val draft = initialReplyDraft ?: return@LaunchedEffect
        if (draft.topicId == summary.id) {
            replyTargetPostNumber = draft.replyToPostNumber
            replyTargetUsername = null
            replyInitialQuote = ""
            replyCloudDraft = draft
            showReplySheet = true
            onConsumeReplyDraft()
        }
    }

    // 首帧已由 LazyListState(firstVisibleItemIndex = initialFirstVisibleIndex) 直接落位到目标楼层，彻底杜绝闪现 1 楼内容；
    // 当来自 Boost/点赞/表态通知（targetPostFooter = true）时，直接滚至目标楼层底部的「赞与 Boost 展示区」并短暂跟随异步图片增高。
    val readerDensity = LocalDensity.current
    var jumpedToTargetFloor by remember(summary.id, targetPostNumber, targetPostFooter, targetFloorJumpNonce) { mutableStateOf(false) }
    var resumedFloorBanner by remember(summary.id, targetPostNumber, resumedFromHistory, targetPostFooter, targetFloorJumpNonce) {
        mutableStateOf<Int?>(null)
    }
    TopicReaderTargetAndHistoryEffects(
        topicId = summary.id,
        detail = detail,
        filterMode = filterMode,
        changingReaderFilter = changingReaderFilter,
        targetPostNumber = targetPostNumber,
        targetPostFooter = targetPostFooter,
        resumedFromHistory = resumedFromHistory,
        targetFloorJumpNonce = targetFloorJumpNonce,
        posts = posts,
        floorByPostId = floorByPostId,
        readerListState = readerListState,
        jumpedToTargetFloor = jumpedToTargetFloor,
        onJumpedToTargetFloor = { jumpedToTargetFloor = true },
        resumedFloorBanner = resumedFloorBanner,
        onResumedFloorBannerChange = { resumedFloorBanner = it },
        onHighlightFloor = { floorJumpState.highlightedFloor = it }
    )

    fun loadMoreFloorBatch(batchSize: Int = 20, earlier: Boolean = false, isManualRetry: Boolean = false) {
        val currentDetail = detail ?: return
        val candidateIds = if (earlier) previousPostIds else afterTailPostIds
        if (changingReaderFilter || isLoadingMorePosts || isLoadingGapPosts || candidateIds.isEmpty()) return
        val retryingAfterFloorError = isManualRetry || loadMorePostsError || floorLoadError != null
        // Claim the load synchronously so a double click cannot start two batches.
        isLoadingMorePosts = true
        loadingEarlierPosts = earlier
        scope.launch {
            loadMorePostsError = false
            floorLoadError = null
            try {
                if (retryingAfterFloorError) {
                    LinuxDoRepository.prepareForManualRecovery()
                }
                val batchIds = if (earlier) candidateIds.takeLast(batchSize) else candidateIds.take(batchSize)
                val knownAuthorBadges = currentDetail.posts.associate { it.userId to it.authorBadges }
                val useCache = earlier && filterMode == TopicRepliesFilterMode.ALL
                val cachedBatchPosts = if (useCache) batchIds.mapNotNull { floorJumpState.cachedPostsById[it] } else emptyList()
                val fetchIds = if (useCache) batchIds.filter { it !in floorJumpState.cachedPostsById } else batchIds
                val fetchedPosts = if (fetchIds.isEmpty()) {
                    emptyList()
                } else {
                    LinuxDoRepository.fetchMoreTopicPosts(summary.id, fetchIds, knownAuthorBadges)
                }
                if (filterMode == TopicRepliesFilterMode.ALL && fetchedPosts.isNotEmpty()) {
                    floorJumpState.recordPosts(fetchedPosts)
                }
                val morePosts = if (useCache) {
                    (cachedBatchPosts + fetchedPosts).distinctBy { it.id }.sortedBy { it.postNumber }
                } else {
                    fetchedPosts
                }
                if (morePosts.isNotEmpty()) {
                    prepareReaderPageEdge(morePosts, earlier)
                }
                if (readerWindow !== currentReaderWindow || readerListState !== currentReaderListState ||
                    latestDetail?.id != currentDetail.id) return@launch
                val missingIds = fetchIds.toSet() - fetchedPosts.map { it.id }.toSet()
                if (morePosts.isNotEmpty()) {
                    val prevPosts = latestDetail?.posts.orEmpty()
                    val merged = if (useCache) {
                        resolveContiguousJumpWindowPosts(
                            existingPosts = prevPosts,
                            anchorPosts = morePosts,
                            streamIds = latestDetail?.streamIds.orEmpty(),
                            cachedPostsById = floorJumpState.cachedPostsById,
                            isFiltered = false
                        )
                    } else {
                        mergeTopicPosts(prevPosts, morePosts)
                    }
                    if (earlier && merged.size > prevPosts.size) {
                        readerListState.layoutInfo.visibleItemsInfo.firstOrNull { it.key is Int }?.let {
                            pageAnchor.capture(merged, ReaderScrollAnchor(it.key as Int, it.offset))
                        }
                    }
                    latestDetail?.let { cur ->
                        val prunedStream = if (missingIds.isEmpty()) cur.streamIds else cur.streamIds.filterNot { it in missingIds }
                        onDetailUpdated(cur.copy(posts = merged, streamIds = prunedStream))
                    }
                } else if (missingIds.isNotEmpty()) {
                    latestDetail?.let { cur ->
                        onDetailUpdated(cur.copy(streamIds = cur.streamIds.filterNot { it in missingIds }))
                    }
                }
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (err: Throwable) {
                if (readerWindow !== currentReaderWindow || readerListState !== currentReaderListState) return@launch
                loadMorePostsError = true
                floorLoadError = err.message?.takeIf { it.isNotBlank() } ?: LinDoReaderCopy.FLOOR_LOAD_FAILED.text
            } finally {
                isLoadingMorePosts = false
            }
        }
    }

    fun refreshTailIncremental() {
        val currentDetail = latestDetail ?: return
        if (isRefreshingTail || isLoadingMorePosts || isLoadingGapPosts || changingReaderFilter) return
        isRefreshingTail = true
        tailRefreshFeedback = null
        scope.launch {
            try {
                if (summaryFilter) {
                    val refreshed = LinuxDoRepository.fetchTopicDetail(
                        topicId = summary.id,
                        summaryFallback = summary,
                        trackVisit = false,
                        filterSummary = true
                    )
                    if (refreshed.loadError == null) {
                        val added = (refreshed.posts.size - currentDetail.posts.size).coerceAtLeast(0)
                        onDetailUpdated(refreshed)
                        tailRefreshFeedback = if (added > 0) "已加载 $added 条新回复" else "已是最新回复"
                    } else {
                        tailRefreshFeedback = "检查新回复失败，可稍后重试"
                    }
                    return@launch
                }
                val lastFloor = currentDetail.posts.maxOfOrNull { it.postNumber } ?: 1
                val knownAuthorBadges = currentDetail.posts.associate { it.userId to it.authorBadges }
                val (newIds, incomingPosts) = LinuxDoRepository.fetchTopicTailNewPosts(
                    topicId = summary.id,
                    afterPostNumber = lastFloor,
                    loadedPosts = currentDetail.posts,
                    knownAuthorBadges = knownAuthorBadges
                )
                val latest = latestDetail ?: currentDetail
                val mergedResult = do_.linux.lindo.core.model.TopicTailRefresh.merge(
                    prevDetail = latest,
                    incomingStreamTailIds = newIds,
                    fetchedPosts = incomingPosts,
                    onlyOpFilter = onlyOpFilter
                )
                if (mergedResult.addedCount > 0 || newIds.isNotEmpty()) {
                    onDetailUpdated(mergedResult.detail)
                }
                tailRefreshFeedback = if (mergedResult.addedCount > 0) {
                    "已加载 ${mergedResult.addedCount} 条新回复"
                } else {
                    "已是最新回复"
                }
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (_: Throwable) {
                tailRefreshFeedback = "检查新回复失败，可稍后重试"
            } finally {
                isRefreshingTail = false
            }
        }
    }

    fun loadMiddleGapBatch(gapIds: List<Int>, fromBelow: Boolean, retry: Boolean) {
        val current = detail ?: return
        if (changingReaderFilter || filterMode != TopicRepliesFilterMode.ALL ||
            isLoadingMorePosts || isLoadingGapPosts || floorJumpState.isJumpBusy ||
            replyJumpState.hasActiveJump || gapIds.isEmpty()) return
        if (!retry && failedGaps.containsKey(gapIds.first())) return
        val batch = if (fromBelow) gapIds.takeLast(20) else gapIds.take(20)
        if (batch == appliedGapBatch) return
        launchMiddleGapBatchLoad(
            current = current,
            gapIds = gapIds,
            fromBelow = fromBelow,
            batch = batch,
            readerWindow = readerWindow,
            currentReaderWindowProvider = { currentReaderWindow },
            readerListState = readerListState,
            currentReaderListStateProvider = { currentReaderListState },
            latestDetailProvider = { latestDetail },
            pageAnchor = pageAnchor,
            scope = scope,
            failedGaps = failedGaps,
            onAppliedGapBatch = { appliedGapBatch = it },
            onDetailUpdated = onDetailUpdated,
            onLoadingChanged = { isLoadingGapPosts = it }
        )
    }

    // 当滚动接近当前已加载楼层末尾时，仅自动拉取末尾之后的下一批 20 条评论楼层（跳楼后不会失控级联拉取中间断层 C7）
    val shouldLoadMoreFloors by remember(
        readerListState, posts.size, afterTailPostIds.size, isLoadingMorePosts, isLoadingGapPosts, loadMorePostsError, changingReaderFilter, floorJumpState.isJumpBusy, replyJumpState.hasActiveJump
    ) {
        derivedStateOf {
            posts.isNotEmpty() && afterTailPostIds.isNotEmpty() && !isLoadingMorePosts && !isLoadingGapPosts &&
                !loadMorePostsError && !changingReaderFilter && !floorJumpState.isJumpBusy && !replyJumpState.hasActiveJump &&
                (readerListState.layoutInfo.visibleItemsInfo.lastOrNull()?.index ?: 0) >= posts.size - 2
        }
    }
    LaunchedEffect(shouldLoadMoreFloors, posts.size) {
        if (shouldLoadMoreFloors) loadMoreFloorBatch(20)
    }

    LaunchedEffect(readerListState, posts) {
        if (posts.isEmpty()) return@LaunchedEffect
        // Prepare a small window around the viewport off the main thread.
        androidx.compose.runtime.snapshotFlow { readerListState.firstVisibleItemIndex / 4 }.collectLatest { page ->
            withContext(Dispatchers.Default) {
                val first = (page * 4 - 4).coerceAtLeast(0)
                val end = (page * 4 + 12).coerceAtMost(posts.size)
                for (index in first until end) {
                    ensureActive()
                    val post = posts[index]
                    if (post.cookedHtml.length <= 32_000) {
                        DiscourseAstParser.parseOrGetCached(post.id, post.cookedHtml)
                    }
                }
            }
        }
    }

    val latestFloorByPostId by androidx.compose.runtime.rememberUpdatedState(floorByPostId)

    LaunchedEffect(summary.id, isAuthorized, readerListState, posts) {
        if (!isAuthorized || !UserApiKeyAuthManager.isAuthorized() || posts.isEmpty()) return@LaunchedEffect
        androidx.compose.runtime.snapshotFlow {
            readerListState.layoutInfo.visibleItemsInfo.mapNotNull { item ->
                latestFloorByPostId[item.key as? Int]
            }.toSet()
        }.collect { visiblePostNums ->
            ScreenTrackEngine.updateVisiblePosts(visiblePostNums, System.currentTimeMillis())
        }
    }

    LaunchedEffect(summary.id, isAuthorized) {
        if (!isAuthorized || !UserApiKeyAuthManager.isAuthorized()) return@LaunchedEffect
        val initVisible = currentReaderListState.layoutInfo.visibleItemsInfo.mapNotNull { item ->
            latestFloorByPostId[item.key as? Int]
        }.toSet()
        val matchedDetail = latestDetail?.takeIf { it.id == summary.id }
        val initReadPosts = matchedDetail?.posts?.asSequence()
            ?.filter { it.isRead }
            ?.map { it.postNumber }
            ?.toSet()
            .orEmpty()
        ScreenTrackEngine.onTopicEntered(
            topicId = summary.id,
            initialVisiblePosts = initVisible,
            initialReadPosts = initReadPosts,
            initialLastReadPostNumber = matchedDetail?.lastReadPostNumber ?: 0
        )
        ScreenTrackEngine.markTopicVisitedLocally(
            topicId = summary.id,
            initialFloor = matchedDetail?.lastReadPostNumber ?: 0
        )
        // 仅在前台可见时按 1s 步进累计阅读停留时长；切入后台时 collectLatest 自动取消循环零唤醒
        androidx.compose.runtime.snapshotFlow { UserPresenceService.isForegroundState }
            .collectLatest { isForeground ->
                if (!isForeground) {
                    ScreenTrackEngine.tickAndEnqueue(System.currentTimeMillis())
                    return@collectLatest
                }
                while (isAuthorized && UserApiKeyAuthManager.isAuthorized()) {
                    delay(1_000L)
                    val nowMs = System.currentTimeMillis()
                    val activeListState = currentReaderListState
                    if (activeListState.isScrollInProgress) ScreenTrackEngine.onUserScrolled(nowMs)
                    val visiblePostNums = activeListState.layoutInfo.visibleItemsInfo.mapNotNull { item ->
                        latestFloorByPostId[item.key as? Int]
                    }.toSet()
                    ScreenTrackEngine.updateVisiblePosts(visiblePostNums, nowMs)
                    ScreenTrackEngine.tickAndEnqueue(nowMs)
                }
            }
    }

    LaunchedEffect(summary.id, isAuthorized, detail?.id, detail?.lastReadPostNumber, posts) {
        if (!isAuthorized || !UserApiKeyAuthManager.isAuthorized()) return@LaunchedEffect
        val matchedDetail = detail?.takeIf { it.id == summary.id } ?: return@LaunchedEffect
        if (matchedDetail.loadError == null && !matchedDetail.unavailable && posts.isNotEmpty()) {
            forumUnread.readThrough(
                summary.id,
                maxOf(1, matchedDetail.lastReadPostNumber ?: 0, ScreenTrackEngine.getLocalViewedMaxFloor(summary.id))
            )
        }
        val alreadyRead = posts.asSequence().filter { it.isRead }.map { it.postNumber }.toList()
        ScreenTrackEngine.markAlreadyReadPosts(
            topicId = summary.id,
            postNumbers = alreadyRead,
            lastReadPostNumber = matchedDetail.lastReadPostNumber ?: 0
        )
    }

    // 当已读到话题实际最后一个可见楼层时，自动对齐推进至 highestPostNumber（解决末尾存在已删除/隐藏楼层导致 Feed 圆点残留的问题）
    LaunchedEffect(
        summary.id,
        isAuthorized,
        posts.size,
        afterTailPostIds.size,
        onlyOpFilter,
        summaryFilter,
        streamIds.size,
        detail?.postsCount,
        detail?.highestPostNumber,
        summary.highestPostNumber,
        summary.unreadPosts
    ) {
        if (!isAuthorized || !UserApiKeyAuthManager.isAuthorized()) return@LaunchedEffect
        if (onlyOpFilter || summaryFilter || afterTailPostIds.isNotEmpty() || posts.isEmpty()) return@LaunchedEffect
        // A partial ID stream can end at the current window even when later replies are confirmed.
        if (streamIds.size < (detail?.postsCount ?: 0)) return@LaunchedEffect
        val lastVisiblePost = posts.last()
        val effectiveHighest = maxOf(
            lastVisiblePost.postNumber,
            summary.highestPostNumber,
            detail?.highestPostNumber ?: 0,
            detail?.postsCount ?: 0
        )
        androidx.compose.runtime.snapshotFlow {
            ScreenTrackEngine.localReadVersion
            ScreenTrackEngine.isPostViewedLocally(summary.id, lastVisiblePost.postNumber) ||
                (lastVisiblePost.isRead && posts.size == 1 && summary.unreadPosts == 0)
        }.collect { tailViewed ->
            if (tailViewed) {
                ScreenTrackEngine.recordLocalTopicFloorViewed(summary.id, effectiveHighest)
                forumUnread.readThrough(summary.id, effectiveHighest)
            }
        }
    }
    LaunchedEffect(summary.id, isAuthorized, readerListState) {
        if (!isAuthorized || !UserApiKeyAuthManager.isAuthorized()) return@LaunchedEffect
        var wasScrolling = false
        androidx.compose.runtime.snapshotFlow { readerListState.isScrollInProgress }.collect { scrolling ->
            if (scrolling || wasScrolling) ScreenTrackEngine.onUserScrolled()
            wasScrolling = scrolling
        }
    }
    DisposableEffect(summary.id, isAuthorized) {
        onDispose {
            if (isAuthorized && UserApiKeyAuthManager.isAuthorized()) {
                ScreenTrackEngine.onTopicExited(summary.id)
            }
        }
    }

    var showTopMoreMenu by remember(summary.id) { mutableStateOf(false) }
    val requestGuestLogin = LocalRequestGuestLogin.current
    var expandTopBarTitle by remember(summary.id) { mutableStateOf(false) }
    var showAiSummaryPanel by remember(summary.id) { mutableStateOf(false) }
    var isLoadingAiSummary by remember(summary.id) { mutableStateOf(false) }
    var remoteAiSummary by remember(summary.id) { mutableStateOf<String?>(null) }
    BackNavigationBridge.Handler(enabled = showTopMoreMenu || showAiSummaryPanel) {
        if (showTopMoreMenu) {
            showTopMoreMenu = false
        } else {
            showAiSummaryPanel = false
        }
    }
    BackNavigationBridge.Handler(enabled = showFloorNavigator && isAndroidRuntime) {
        showFloorNavigator = false
    }
    val showCollapsedTitleInTopBar by remember(readerListState) {
        derivedStateOf {
            readerListState.firstVisibleItemIndex > 0 || readerListState.firstVisibleItemScrollOffset > 220
        }
    }
    LaunchedEffect(showCollapsedTitleInTopBar) {
        if (!showCollapsedTitleInTopBar) expandTopBarTitle = false
    }
    val allTopicTags = remember(detail?.tags, summary.tags) {
        detail?.tags?.ifEmpty { summary.tags } ?: summary.tags
    }
    val resolvedTitle = detail?.title ?: summary.title
    val resolvedCategoryName = detail?.categoryName ?: summary.categoryName
    val pinMetadata = remember(summary, detail, resolvedTitle, resolvedCategoryName, allTopicTags) {
        val opPost = detail?.posts?.firstOrNull { it.postNumber == 1 }
            ?: detail?.posts?.firstOrNull { it.isTopicOwner }
        val detailOpUsername = detail?.originalPosterUsername?.trim()?.takeIf { it.isNotEmpty() }
            ?: opPost?.username?.trim()?.takeIf { it.isNotEmpty() }
        val detailOpAvatar = detail?.originalPosterAvatarTemplate?.trim()?.takeIf { it.isNotEmpty() }
            ?: opPost?.avatarTemplate?.trim()?.takeIf {
                it.isNotEmpty() && (detailOpUsername == null || opPost.username.equals(detailOpUsername, ignoreCase = true))
            }
        val summaryOpUsername = summary.originalPoster.username.trim()
            .takeIf { it.isNotEmpty() && it != "linuxdo" }
        val summaryOpAvatar = summary.originalPoster.avatarTemplate.trim()
            .takeIf { it.isNotEmpty() && summaryOpUsername != null }
        val matchedCat = LinuxDoRepository.categories.firstOrNull {
            it.id == summary.categoryId || it.name == resolvedCategoryName || it.displayName == resolvedCategoryName
        }
        val resolvedPinAuthor = detailOpUsername ?: summaryOpUsername.orEmpty()
        val resolvedPinAvatar = if (detailOpUsername != null) {
            detailOpAvatar
                ?: summaryOpAvatar?.takeIf { summaryOpUsername.equals(detailOpUsername, ignoreCase = true) }
                .orEmpty()
        } else {
            summaryOpAvatar.orEmpty()
        }
        PinnedTopicEntry(
            topicId = summary.id,
            title = resolvedTitle,
            categoryName = resolvedCategoryName,
            categoryColorHex = detail?.categoryColorHex?.takeIf { it.isNotBlank() }
                ?: summary.categoryColorHex.takeIf { it.isNotBlank() }
                ?: matchedCat?.colorHex.orEmpty(),
            categoryRestricted = matchedCat?.readRestricted == true,
            tags = allTopicTags.take(5),
            authorUsername = resolvedPinAuthor,
            authorAvatarTemplate = resolvedPinAvatar,
            opVerified = !detailOpUsername.isNullOrEmpty() && resolvedPinAvatar.isNotEmpty()
        )
    }

    val localSmartDigest = remember(showAiSummaryPanel, posts, resolvedTitle) {
        if (!showAiSummaryPanel || posts.isEmpty()) {
            ""
        } else {
            fun cleanHtmlSnippet(html: String, maxChars: Int): String {
                val strippedQuotes = html.replace(Regex("<aside[\\s\\S]*?</aside>"), "")
                return decodeDiscourseHtmlSnippet(strippedQuotes)
                    .take(maxChars)
            }
            val opPost = posts.firstOrNull { it.postNumber == 1 } ?: return@remember ""
            val opText = cleanHtmlSnippet(opPost.cookedHtml, 180)
            val topReplies = posts.filter { it.postNumber != 1 }
                .sortedByDescending { p -> maxOf(p.likeCount, p.reactions.sumOf { it.count }) }
                .take(3)
            buildString {
                if (opText.isNotBlank()) {
                    append("• ")
                    append(LinDoReaderCopy.OP_BADGE.text)
                    append(" @")
                    append(opPost.displayName?.takeIf { it.isNotBlank() } ?: opPost.username)
                    append("：")
                    append(opText)
                }
                topReplies.forEach { reply ->
                    val rText = cleanHtmlSnippet(reply.cookedHtml, 110)
                    if (rText.isNotBlank()) {
                        if (isNotEmpty()) append("\n\n")
                        append("• #")
                        append(reply.postNumber)
                        append(" @")
                        append(reply.displayName?.takeIf { it.isNotBlank() } ?: reply.username)
                        append("：")
                        append(rText)
                    }
                }
            }
        }
    }

    fun switchReaderFilterMode(targetMode: TopicRepliesFilterMode) {
        if (changingReaderFilter || floorJumpState.fetchingJumpWindow || isLoadingMorePosts) return
        if (targetMode == filterMode && filterError == null) return
        val retryingAfterFilterError = filterError != null
        val prevMode = filterMode
        filterMode = targetMode
        filterError = null
        failedFilterTargetMode = null

        // Instant 0ms restore when switching back to 全部 if cached snapshot exists
        val cached = cachedAllDetail
        if (targetMode == TopicRepliesFilterMode.ALL && !retryingAfterFilterError && cached != null && cached.id == summary.id) {
            floorJumpState.clearPendingNavigation()
            loadMorePostsError = false
            floorLoadError = null
            onDetailUpdated(TopicFilterTransition.applyFilterResult(latestDetail, cached))
            if (currentReaderListState.firstVisibleItemIndex > 1) {
                scope.launch { runCatching { currentReaderListState.animateScrollToItem(1) } }
            }
            return
        }

        changingReaderFilter = true
        scope.launch(kotlinx.coroutines.Dispatchers.Main.immediate) {
            try {
                if (retryingAfterFilterError) {
                    LinuxDoRepository.prepareForManualRecovery()
                }
                val filtered = LinuxDoRepository.fetchTopicDetail(
                    topicId = summary.id,
                    summaryFallback = summary,
                    trackVisit = false,
                    filterUsername = if (targetMode == TopicRepliesFilterMode.ONLY_OP) effectiveOpUsername else null,
                    filterSummary = targetMode == TopicRepliesFilterMode.SUMMARY
                )
                val error = filtered.loadError
                if (error == null) {
                    floorJumpState.clearPendingNavigation()
                    failedFilterTargetMode = null
                    loadMorePostsError = false
                    floorLoadError = null
                    val seamless = TopicFilterTransition.applyFilterResult(latestDetail, filtered)
                    onDetailUpdated(seamless)
                    // Only glide smoothly to the replies divider if user was scrolled deep down into replies;
                    // NEVER jump back to scrollTop = 0 when user is reading right at the divider!
                    if (currentReaderListState.firstVisibleItemIndex > 1) {
                        runCatching { currentReaderListState.animateScrollToItem(1) }
                    }
                } else {
                    filterMode = prevMode
                    filterError = error
                    failedFilterTargetMode = targetMode
                }
            } catch (cancelled: kotlinx.coroutines.CancellationException) {
                throw cancelled
            } catch (err: Throwable) {
                filterMode = prevMode
                filterError = err.message?.takeIf { it.isNotBlank() } ?: LinDoCommonCopy.LOAD_FAILED.text
                failedFilterTargetMode = targetMode
            } finally {
                changingReaderFilter = false
            }
        }
    }

    fun toggleOnlyOpMode() {
        switchReaderFilterMode(
            if (filterMode == TopicRepliesFilterMode.ONLY_OP) TopicRepliesFilterMode.ALL else TopicRepliesFilterMode.ONLY_OP
        )
    }

    fun retryFailedReaderFilter() {
        switchReaderFilterMode(resolveRetryFilterMode(filterMode, failedFilterTargetMode))
    }

    LaunchedEffect(netRestoreVer, siteVerifyVer) {
        val activeVerify = siteVerifyVer > 0 && siteVerifyVer != lastHandledSiteVerifyVer
        val passiveRestore = netRestoreVer > 0 && netRestoreVer != lastHandledNetRestoreVer
        if (activeVerify || passiveRestore) {
            lastHandledSiteVerifyVer = siteVerifyVer
            lastHandledNetRestoreVer = netRestoreVer
            if (activeVerify) {
                if (inlineReplyCache.values.any { it.error != null }) {
                    inlineReplyCache.entries.removeAll { it.value.error != null }
                }
                if (failedGaps.isNotEmpty()) {
                    failedGaps.clear()
                }
                if (bookmarkError.isVerificationRecoverableError()) bookmarkError = null
                if (deletePostError.isVerificationRecoverableError()) deletePostError = null
            }
            val currentFloorErr = floorLoadError ?: LinDoReaderCopy.FLOOR_LOAD_FAILED.text.takeIf { loadMorePostsError }
            if (currentFloorErr != null && (activeVerify || isTransientRecoverableLoadError(currentFloorErr))) {
                floorLoadError = null
                loadMorePostsError = false
                val retryIds = if (loadingEarlierPosts) previousPostIds else afterTailPostIds
                if (retryIds.isNotEmpty() && !isLoadingMorePosts && !isLoadingGapPosts && !changingReaderFilter) {
                    loadMoreFloorBatch(20, earlier = loadingEarlierPosts, isManualRetry = false)
                }
            }
            if (floorJumpState.navigationError != null && (activeVerify || isTransientRecoverableLoadError(floorJumpState.navigationError))) {
                val target = floorJumpState.pendingJumpFloor
                if (target != null && !floorJumpState.fetchingJumpWindow && !changingReaderFilter) {
                    jumpToFloor(target, floorJumpState.pendingReturnFloor, floorJumpState.pendingJumpRequiresExact, isManualRetry = false)
                } else {
                    floorJumpState.navigationError = null
                }
            }
            if (filterError != null && (activeVerify || isTransientRecoverableLoadError(filterError))) {
                if (!changingReaderFilter && !floorJumpState.fetchingJumpWindow && !isLoadingMorePosts) {
                    retryFailedReaderFilter()
                } else {
                    filterError = null
                    failedFilterTargetMode = null
                }
            }
        }
    }

    var isInPlaceRefreshing by remember(summary.id) { mutableStateOf(false) }
    var inPlaceRefreshFromPull by remember(summary.id) { mutableStateOf(false) }
    var readerLastRefreshFailed by remember(summary.id) { mutableStateOf(false) }
    var readerRefreshNotice by remember(summary.id) { mutableStateOf<String?>(null) }
    var readerNeedsSiteVerify by remember(summary.id) { mutableStateOf(false) }
    LaunchedEffect(siteVerifyVer) {
        if (siteVerifyVer > 0 && readerNeedsSiteVerify) {
            readerNeedsSiteVerify = false
        }
    }
    LaunchedEffect(readerRefreshNotice) {
        if (readerRefreshNotice != null) {
            delay(2200L)
            readerRefreshNotice = null
        }
    }
    fun refreshTopicInPlace(fromPull: Boolean = false) {
        if (isInPlaceRefreshing || isLoading || changingReaderFilter || floorJumpState.fetchingJumpWindow) return
        val current = latestDetail
        if (current == null || current.posts.isEmpty()) {
            readerLastRefreshFailed = false
            onRefresh()
            return
        }
        isInPlaceRefreshing = true
        inPlaceRefreshFromPull = fromPull
        readerLastRefreshFailed = false
        readerRefreshNotice = null
        readerNeedsSiteVerify = false
        val curFloor = visibleFloorState.value
        val fetchTarget = if (!fromPull && !onlyOpFilter && curFloor > 12) curFloor else null
        val prevPostsCount = current.postsCount
        scope.launch {
            try {
                LinuxDoRepository.prepareForManualRecovery()
                val fresh = LinuxDoRepository.fetchTopicDetail(
                    topicId = summary.id,
                    summaryFallback = summary,
                    trackVisit = false,
                    filterUsername = effectiveOpUsername.takeIf { onlyOpFilter },
                    targetPostNumber = fetchTarget,
                    filterSummary = summaryFilter
                )
                if (fresh.unavailable) {
                    readerLastRefreshFailed = true
                    onUnavailable()
                } else if (fresh.loadError != null) {
                    readerLastRefreshFailed = true
                    if (fresh.loadError.isSiteVerificationError()) {
                        readerNeedsSiteVerify = true
                    } else {
                        readerRefreshNotice = fresh.loadError
                    }
                } else {
                    val basePosts = if (onlyOpFilter) {
                        emptyList()
                    } else if (fresh.streamIds.isNotEmpty()) {
                        val validIds = fresh.streamIds.toSet()
                        current.posts.filter { it.id in validIds }
                    } else {
                        current.posts
                    }
                    val mergedPosts = mergeTopicPosts(basePosts, fresh.posts)
                    floorJumpState.clearCache()
                    onDetailUpdated(fresh.copy(posts = mergedPosts))
                    val added = (fresh.postsCount - prevPostsCount).coerceAtLeast(0)
                    if (added > 0) {
                        readerRefreshNotice = "已更新，新增 $added 条回复"
                    } else if (fromPull) {
                        readerRefreshNotice = LinDoFeedCopy.PULL_UP_TO_DATE.text
                    }
                }
            } catch (cancelled: kotlinx.coroutines.CancellationException) {
                throw cancelled
            } catch (error: Exception) {
                readerLastRefreshFailed = true
                readerRefreshNotice = error.message ?: "刷新失败，请稍后重试"
            } finally {
                isInPlaceRefreshing = false
                inPlaceRefreshFromPull = false
            }
        }
    }
    val readerRefreshAction by rememberUpdatedState(::refreshTopicInPlace)
    TopicEarlierFloorPrefetchEffect(
        readerWindow = readerWindow,
        filterMode = filterMode,
        changingReaderFilter = changingReaderFilter,
        posts = posts,
        previousPostIds = previousPostIds,
        floorJumpState = floorJumpState,
        hasActiveReplyJump = replyJumpState.hasActiveJump,
        isLoading = isLoading,
        isInPlaceRefreshing = isInPlaceRefreshing,
        isLoadingMorePosts = isLoadingMorePosts,
        isLoadingGapPosts = isLoadingGapPosts,
        hasFloorError = loadMorePostsError || floorLoadError != null,
        readerListState = readerListState,
        onPrefetchEarlier = { loadMoreFloorBatch(earlier = true) }
    )
    var readerPullDownPx by remember(summary.id) { mutableStateOf(0f) }
    val readerPullDeadZonePx = with(readerDensity) { 28.dp.toPx() }
    val readerPullThresholdPx = with(readerDensity) { 88.dp.toPx() }
    val readerMaxPullPx = with(readerDensity) { 140.dp.toPx() }
    var requestedEarlier by remember(readerWindow, readerListState, previousPostIds) { mutableStateOf(false) }
    val onScrollTowardEarlier by rememberUpdatedState {
        if (!requestedEarlier && previousPostIds.isNotEmpty() && !isLoading && !isInPlaceRefreshing &&
            !floorJumpState.isJumpBusy && !changingReaderFilter && !isLoadingMorePosts && !isLoadingGapPosts &&
            !loadMorePostsError && floorLoadError == null) {
            requestedEarlier = true
            loadMoreFloorBatch(earlier = true)
        }
    }
    val canReaderPullRefresh by rememberUpdatedState(
        !isLoading && !isInPlaceRefreshing && !changingReaderFilter && !floorJumpState.fetchingJumpWindow && previousPostIds.isEmpty()
    )
    val readerPostsEmpty by rememberUpdatedState(posts.isEmpty())
    LaunchedEffect(readerListState, isLoading, isInPlaceRefreshing, readerPullThresholdPx) {
        androidx.compose.runtime.snapshotFlow { readerListState.isScrollInProgress }.collect { scrolling ->
            if (!scrolling && !isLoading && !isInPlaceRefreshing && readerPullDownPx > 0f) {
                val shouldRefresh = readerPullDownPx >= readerPullThresholdPx && canReaderPullRefresh
                readerPullDownPx = 0f
                if (shouldRefresh) readerRefreshAction(true)
            }
        }
    }
    val readerPullNestedScroll = remember(readerListState, readerPullThresholdPx, readerMaxPullPx) {
        object : NestedScrollConnection {
            override fun onPreScroll(available: Offset, source: NestedScrollSource): Offset {
                if (source == NestedScrollSource.UserInput && available.y > 0f &&
                    readerListState.firstVisibleItemIndex <= 3) {
                    onScrollTowardEarlier()
                }
                if (readerPullDownPx > 0f && available.y < 0f) {
                    val consumed = maxOf(available.y, -readerPullDownPx)
                    readerPullDownPx = (readerPullDownPx + consumed).coerceAtLeast(0f)
                    return Offset(0f, consumed)
                }
                return Offset.Zero
            }

            override fun onPostScroll(
                consumed: Offset,
                available: Offset,
                source: NestedScrollSource
            ): Offset {
                val atTop = readerPostsEmpty || (
                    readerListState.firstVisibleItemIndex == 0 &&
                        readerListState.firstVisibleItemScrollOffset == 0
                )
                if (source == NestedScrollSource.UserInput &&
                    available.y > 0f &&
                    consumed.y == 0f &&
                    canReaderPullRefresh &&
                    atTop
                ) {
                    readerPullDownPx = (readerPullDownPx + available.y * 0.45f).coerceAtMost(readerMaxPullPx)
                    return Offset(0f, available.y)
                }
                return Offset.Zero
            }

            override suspend fun onPreFling(available: Velocity): Velocity {
                if (readerPullDownPx >= readerPullThresholdPx && canReaderPullRefresh) {
                    readerPullDownPx = 0f
                    readerRefreshAction(true)
                } else {
                    readerPullDownPx = 0f
                }
                return Velocity.Zero
            }
        }
    }
    val isReaderRefreshing = isInPlaceRefreshing || isLoading
    val liveNotice = rememberLiveTopicReplies(
        topicId = summary.id,
        detail = detail,
        enabled = onLivePosts != null && !pauseLiveUpdates && !isReaderRefreshing && !changingReaderFilter &&
            !showReplySheet && !replyJumpState.hasActiveJump && !isLoadingMorePosts && !isLoadingGapPosts && !isRefreshingTail &&
            !floorJumpState.isJumpBusy && filterMode == TopicRepliesFilterMode.ALL &&
            detail?.id == summary.id && detail.loadError == null && detail.posts.isNotEmpty(),
        atTail = { floor ->
            val layout = readerListState.layoutInfo
            val tail = layout.visibleItemsInfo.firstOrNull { floorByPostId[it.key as? Int] == floor }
            tail != null && tail.offset + tail.size <= layout.viewportEndOffset + 32
        },
        onNewPosts = onLivePosts,
        onTopicEdited = onTopicEdited
    )
    LaunchedEffect(liveNotice.value, visibleFloorState, filterMode) {
        val notice = liveNotice.value ?: return@LaunchedEffect
        if (filterMode == TopicRepliesFilterMode.ALL) {
            androidx.compose.runtime.snapshotFlow { visibleFloorState.value }.first { it >= notice.first }
        }
        liveNotice.value = null
    }


    val isTopicImeVisible by rememberImeVisibleState()
    PostPublishJumpEffect(
        jumpState = replyJumpState,
        showReplySheet = showReplySheet,
        isTopicImeVisible = isTopicImeVisible,
        isLoading = isLoading,
        hasLoadError = detail?.loadError != null,
        posts = posts,
        readerListState = readerListState,
        onHighlightFloor = { floorJumpState.highlightedFloor = it }
    )

    val floatingActions = isAndroidRuntime
    val showReaderActions = detail?.unavailable != true && !isTopicImeVisible
    val immersiveChromeVisible = rememberImmersiveChromeVisible(readerListState, immersiveStyle.active)
    val systemBottom = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
    val sharesNavigationRow = onFloatingActionsWidth != null
    val controlsBottom = systemBottom + if (sharesNavigationRow) NavigationBottomGap else 8.dp
    val navigationPillHeight = (navigationDockHeight - systemBottom - NavigationTopGap - NavigationBottomGap).coerceAtLeast(0.dp)
    var floatingActionsHeight by remember { mutableStateOf(48.dp) }
    val readerAuthorized = UserApiKeyAuthManager.isAuthorized()
    val staffSummary = UserApiKeyAuthManager.fullProfileCache
    val isStaffUser = staffSummary?.admin == true || staffSummary?.moderator == true
    val isTopicArchived = detail?.archived == true
    val isTopicClosed = detail?.closed == true
    val isDetailInitialLoading = detail == null && isLoading
    val isReplyLocked = (isTopicArchived || isTopicClosed) && !isStaffUser
    val lotteryReplyLabel = remember(detail?.tags, summary.tags, detail?.replyCost, detail?.viewerParticipated) {
        do_.linux.lindo.core.model.resolveLotteryReplyButtonLabel(
            tags = detail?.tags ?: summary.tags,
            replyCost = detail?.replyCost ?: 0,
            viewerParticipated = detail?.viewerParticipated == true
        )
    }
    val opFloorPost = remember(posts) { posts.firstOrNull { it.postNumber == 1 } }
    val currentLoginUser = UserApiKeyAuthManager.currentUser
    val isCurrentUserTopicOp = readerAuthorized &&
        currentLoginUser != null &&
        effectiveOpUsername.isNotBlank() &&
        currentLoginUser.username.equals(effectiveOpUsername, ignoreCase = true)
    val canQuickEditMainPost = detail != null &&
        !isTopicArchived &&
        isCurrentUserTopicOp &&
        (if (opFloorPost != null) opFloorPost.canEdit else (detail.canEditTopic || streamIds.isNotEmpty()))
    var loadingOpEdit by remember(summary.id) { mutableStateOf(false) }

    fun triggerQuickEditMainPost() {
        val currentDetail = latestDetail ?: return
        if (loadingOpEdit) return
        val loadedOp = currentDetail.posts.firstOrNull { it.postNumber == 1 }
        if (loadedOp != null) {
            if (!loadedOp.canEdit) {
                readerActionNotice = "主贴暂不可编辑"
                return
            }
            editingPost = loadedOp
            return
        }
        loadingOpEdit = true
        scope.launch {
            try {
                val fetched = LinuxDoRepository.fetchTopicDetail(
                    topicId = currentDetail.id,
                    trackVisit = false,
                    targetPostNumber = 1
                )
                if (latestDetail?.id != currentDetail.id) return@launch
                val opPost = fetched.posts.firstOrNull { it.postNumber == 1 }
                when {
                    opPost == null -> readerActionNotice = "未能获取主贴内容，请稍后再试"
                    !opPost.canEdit -> readerActionNotice = "主贴暂不可编辑"
                    else -> editingPost = opPost
                }
            } catch (cancelled: kotlinx.coroutines.CancellationException) {
                throw cancelled
            } catch (error: Exception) {
                readerActionNotice = error.message ?: "加载主贴失败，请稍后重试"
            } finally {
                loadingOpEdit = false
            }
        }
    }

    fun openTopicReply() {
        if (!readerAuthorized) {
            requestReplyLogin()
            return
        }
        replyTargetPostNumber = null
        replyTargetUsername = null
        replyInitialQuote = ""
        replyCloudDraft = null
        showReplySheet = true
    }

    val windowWidthDp = with(readerDensity) { LocalWindowInfo.current.containerSize.width.toDp() }
    val effectiveHorizontalInset = computeImmersiveHorizontalInset(windowWidthDp, horizontalCenterInset, immersiveStyle)
    val firstReplyFloor = remember(posts) {
        posts.firstOrNull { it.postNumber > 1 && !it.isSmallAction }?.postNumber
            ?: posts.firstOrNull { it.postNumber > 1 }?.postNumber
            ?: 2
    }
    val showJumpToFirstComment = !isDetailInitialLoading &&
        visibleFloorState.value == 1 &&
        floorJumpState.replyReturnFloor == null &&
        resumedFloorBanner == null &&
        (posts.any { it.postNumber > 1 } || postCount >= 2)
    val floorCounter: @Composable (Modifier) -> Unit = { modifier ->
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            if (showJumpToFirstComment && !floatingActions) {
                JumpToFirstCommentPill(
                    enabled = !changingReaderFilter && !floorJumpState.fetchingJumpWindow,
                    inFloatingGlass = false,
                    onClick = {
                        resumedFloorBanner = null
                        jumpToFloor(firstReplyFloor, returnTo = 1)
                    }
                )
            }
            TopicFloorCounterButton(
                enabled = posts.isNotEmpty() && !changingReaderFilter && !floorJumpState.fetchingJumpWindow,
                fetchingJumpWindow = floorJumpState.fetchingJumpWindow,
                visibleFloorProvider = { visibleFloorState.value },
                totalFloorCount = totalFloorCount,
                onClick = { showFloorNavigator = !showFloorNavigator },
                onQuickJumpFloor = { targetFloor ->
                    resumedFloorBanner = null
                    jumpToFloor(targetFloor, exact = targetFloor == 1 || targetFloor >= totalFloorCount)
                },
                onJumpToTop = {
                    resumedFloorBanner = null
                    if (posts.any { it.postNumber == 1 }) {
                        scope.launch { runCatching { readerListState.animateScrollToItem(0) } }
                    } else {
                        jumpToFloor(1)
                    }
                },
                onJumpToBottom = {
                    resumedFloorBanner = null
                    jumpToFloor(totalFloorCount, exact = false)
                },
                floatingGlassStyle = floatingActions,
                modifier = modifier
            )
        }
    }

    var readerTopOverlayHeightPx by remember { mutableIntStateOf(0) }
    var readerCollapsedTopOverlayHeightPx by remember { mutableIntStateOf(0) }
    val readerStatusTopInset = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val readerTopClearance = if (!floatingActions) {
        0.dp
    } else if (readerTopOverlayHeightPx > 0) {
        with(readerDensity) { readerTopOverlayHeightPx.toDp() }
    } else {
        readerStatusTopInset + 54.dp
    }
    val readerListTopClearance = if (!floatingActions) {
        0.dp
    } else if (readerCollapsedTopOverlayHeightPx > 0) {
        with(readerDensity) { readerCollapsedTopOverlayHeightPx.toDp() }
    } else {
        readerTopClearance
    }

    fun handleTopBookmarkClick() {
        if (!UserApiKeyAuthManager.isAuthorized()) {
            requestGuestLogin?.invoke(
                GuestGateScenario.BOOKMARK_TOPIC.titleCopy.text,
                GuestGateScenario.BOOKMARK_TOPIC.subtitleCopy.text
            ) ?: onRequestLogin()
            return
        }
        if (!CommunityCustomization.preferences.quickSilentBookmark) {
            bookmarkEditorTarget = BookmarkEditorTarget.fromTopicHeader(
                topicId = summary.id,
                detail = detail,
                isBookmarked = isBookmarked,
                existingBookmarkId = topicBookmarkId,
                fallbackName = topicBookmarkName,
                fallbackReminderAt = topicBookmarkReminderAt
            )
            return
        }
        if (!bookmarkBusy) {
            if (isBookmarked) {
                bookmarkError = null
                showRemoveBookmark = true
            } else {
                setBookmark(true)
            }
        }
    }

    fun toggleArchivePrivateMessage() {
        val prevDetail = latestDetail ?: return
        val nextArchived = !prevDetail.archived
        pmArchiveBusy = true
        bookmarkError = null
        onDetailUpdated(prevDetail.copy(archived = nextArchived))
        scope.launch {
            try {
                if (LinuxDoRepository.archivePrivateMessage(summary.id, nextArchived)) {
                    readerActionNotice = if (nextArchived) "私信已归档" else "已移回收件箱"
                } else {
                    onDetailUpdated(prevDetail)
                    bookmarkError = LinuxDoRepository.lastMutationErrorOr(
                        if (nextArchived) "归档私信失败" else "移回收件箱失败"
                    )
                }
            } catch (cancelled: kotlinx.coroutines.CancellationException) {
                throw cancelled
            } catch (error: Exception) {
                onDetailUpdated(prevDetail)
                bookmarkError = error.message ?: "操作失败"
            } finally {
                pmArchiveBusy = false
            }
        }
    }

    @Composable
    fun renderReaderSecondaryStrips(inFloatingGlass: Boolean) {
        TopicReaderSecondaryStripsSection(
            topicId = summary.id,
            inFloatingGlass = inFloatingGlass,
            openTopicsBar = openTopicsBar,
            showTopMoreMenu = showTopMoreMenu,
            onDismissTopMoreMenu = { showTopMoreMenu = false },
            canQuickEditMainPost = canQuickEditMainPost,
            loadingOpEdit = loadingOpEdit,
            onQuickEditMainPost = ::triggerQuickEditMainPost,
            isPrivateMessage = detail?.archetype == "private_message",
            isPrivateMessageArchived = detail?.archived == true,
            isAuthorized = isAuthorized,
            pmArchiveBusy = pmArchiveBusy,
            onToggleArchivePm = ::toggleArchivePrivateMessage,
            onlyOpFilter = onlyOpFilter,
            onToggleOnlyOpMode = ::toggleOnlyOpMode,
            notificationLevel = notificationLevel,
            onOpenNotificationLevel = { showNotificationLevelSheet = true },
            copiedShareLink = copiedShareLink,
            onCopyShareLink = {
                clipboardManager.setText(AnnotatedString("https://linux.do/t/topic/${summary.id}"))
                copiedShareLink = true
            },
            onOpenOriginalWeb = { onOpenWebUrl("https://linux.do/t/topic/${summary.id}?web=1") },
            firstPostHtml = posts.firstOrNull { it.postNumber == 1 }?.cookedHtml.orEmpty(),
            onOpenTopicToc = { showTopicToc = true },
            showInTopicFind = showInTopicFind,
            onToggleInTopicFind = {
                showInTopicFind = !showInTopicFind
                if (!showInTopicFind) {
                    inTopicFindField = TextFieldValue("")
                    committedInTopicFindQuery = ""
                }
            },
            immersiveStyle = immersiveStyle,
            onToggleImmersiveReader = { immersiveReaderActive = !immersiveReaderActive },
            onOpenImmersiveSettings = { showImmersiveTypographySheet = true },
            canExportTopic = detail != null && detail.loadError == null && !detail.unavailable && posts.isNotEmpty(),
            onOpenExportSheet = { showTopicExportSheet = true },
            posts = posts,
            inTopicFindField = inTopicFindField,
            onInTopicFindFieldChange = { next ->
                do_.linux.lindo.core.network.NetworkPolicyEngine.noteUserTyping(
                    imeComposing = next.composition != null
                )
                val normalized = ImeInputGuard.normalizeSingleLine(next)
                inTopicFindField = normalized
                committedInTopicFindQuery = ImeInputGuard.resolveCommittedQuery(
                    previousCommitted = committedInTopicFindQuery,
                    currentField = normalized
                )
            },
            debouncedInTopicFindQuery = debouncedInTopicFindQuery,
            onCloseInTopicFind = {
                showInTopicFind = false
                inTopicFindField = TextFieldValue("")
                committedInTopicFindQuery = ""
            },
            onJumpToFloor = ::jumpToFloor,
            readerNeedsSiteVerify = readerNeedsSiteVerify,
            onOpenSiteVerify = { onOpenWebUrl("https://linux.do/t/topic/${summary.id}#lindo-verify") },
            showRemoveBookmark = showRemoveBookmark,
            bookmarkError = bookmarkError,
            readerActionNotice = readerActionNotice,
            navigationError = floorJumpState.navigationError,
            onRetryFloorJump = {
                floorJumpState.pendingJumpFloor?.let {
                    jumpToFloor(it, floorJumpState.pendingReturnFloor, floorJumpState.pendingJumpRequiresExact, isManualRetry = true)
                }
            },
            filterError = filterError,
            onRetryReaderFilter = ::retryFailedReaderFilter
        )
    }

    CompositionLocalProvider(
        LocalPalette provides palette,
        LocalImmersiveReaderStyle provides immersiveStyle
    ) {
    Box(modifier = Modifier.fillMaxSize()) {
    val isReaderComposerOverlayOpen = showReplySheet || editingPost != null
    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(palette.cardSurface)
            .then(if (floatingActions) Modifier else Modifier.windowInsetsPadding(WindowInsets.statusBars))
            .then(if (isReaderComposerOverlayOpen) Modifier else Modifier.windowInsetsPadding(WindowInsets.ime))
    ) {
        if (!floatingActions) {
            TopicReaderDesktopTopBar(
                topicId = summary.id,
                horizontalCenterInset = horizontalCenterInset,
                showBackButton = showBackButton,
                isFeedPaneCollapsed = isFeedPaneCollapsed,
                showCollapsedTitleInTopBar = showCollapsedTitleInTopBar,
                expandTopBarTitle = expandTopBarTitle,
                resolvedTitle = resolvedTitle,
                pinMetadata = pinMetadata,
                filterMode = filterMode,
                hasLoadedDetail = detail != null,
                hasLoadError = detail?.loadError != null,
                isReaderRefreshing = isReaderRefreshing,
                readerLastRefreshFailed = readerLastRefreshFailed,
                isBookmarked = isBookmarked,
                showTopMoreMenu = showTopMoreMenu,
                onBack = onBack,
                onToggleFeedPaneCollapse = onToggleFeedPaneCollapse,
                onToggleExpandTitle = {
                    val nextExpanded = !expandTopBarTitle
                    expandTopBarTitle = nextExpanded
                    if (nextExpanded) showTopMoreMenu = false
                },
                onCloseTopic = onCloseTopic,
                onRefreshClick = { refreshTopicInPlace(fromPull = false) },
                onBookmarkClick = ::handleTopBookmarkClick,
                onToggleMoreMenu = { showTopMoreMenu = !showTopMoreMenu },
                secondaryStrips = { renderReaderSecondaryStrips(inFloatingGlass = false) }
            )
        }
        val floorSelectionOwner = remember(summary.id) { mutableStateOf<Any?>(null) }
        LaunchedEffect(readerListState.isScrollInProgress) {
            if (readerListState.isScrollInProgress && floorSelectionOwner.value != null) {
                floorSelectionOwner.value = null
            }
        }
        Box(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth()
                .background(palette.cardSurface)
                .pointerInput(summary.id) {
                    val tapSlopPx = 10.dp.toPx()
                    awaitPointerEventScope {
                        while (true) {
                            val down = awaitPointerEvent(androidx.compose.ui.input.pointer.PointerEventPass.Initial)
                            val ownerAtDown = floorSelectionOwner.value
                            if (ownerAtDown == null) continue
                            val firstDown = down.changes.firstOrNull { it.pressed && !it.previousPressed } ?: continue
                            val downPos = firstDown.position
                            val downTime = firstDown.uptimeMillis
                            var maxDist = 0f
                            var upTime = downTime
                            var released = false
                            while (!released) {
                                val ev = awaitPointerEvent(androidx.compose.ui.input.pointer.PointerEventPass.Initial)
                                ev.changes.forEach { c ->
                                    val d = (c.position - downPos).getDistance()
                                    if (d > maxDist) maxDist = d
                                    upTime = c.uptimeMillis
                                }
                                if (ev.changes.none { it.pressed }) {
                                    released = true
                                }
                            }
                            if (maxDist <= tapSlopPx && upTime - downTime <= 280L && floorSelectionOwner.value == ownerAtDown) {
                                floorSelectionOwner.value = null
                            }
                        }
                    }
                }
                .nestedScroll(readerPullNestedScroll)
        ) {
        ListScrollingProvider(
            listState = readerListState,
            LocalInTopicFindQuery provides (if (showInTopicFind) debouncedInTopicFindQuery.trim() else ""),
            LocalTocHeadingScrollController provides tocScrollController,
            LocalActiveSelectionOwner provides floorSelectionOwner
        ) {
        LazyColumn(
            state = readerListState,
            modifier = Modifier
                .fillMaxSize()
                .background(palette.cardSurface),
            contentPadding = PaddingValues(
                start = effectiveHorizontalInset,
                end = effectiveHorizontalInset,
                top = readerListTopClearance,
                bottom = when {
                !floatingActions || isTopicImeVisible -> 24.dp
                showReaderActions -> maxOf(navigationDockHeight, controlsBottom + floatingActionsHeight) + ReaderActionMargin
                else -> maxOf(navigationDockHeight, controlsBottom)
            })
        ) {
            // 话题标题与版块/全量 Tag 头部区域（对标官方 Linux.do 移动 Web `#topic-title` 排版，直接衔接 #1 主帖）
            item(key = "header_${summary.id}", contentType = "header") {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .testTag("topic_reader_header_column")
                        .background(palette.cardSurface)
                        .padding(horizontal = 16.dp, vertical = 14.dp)
                ) {
                    // 完整多行话题大标题（不截断，字号与行高贴合官方 Discourse 移动端阅读比例）
                    Text(
                        text = resolvedTitle,
                        fontSize = 19.6f.sp,
                        fontWeight = FontWeight.Bold,
                        lineHeight = 27.0f.sp,
                        letterSpacing = if (palette.isDark) 0.08.sp else 0.sp,
                        color = palette.inkPrimary
                    )

                    Spacer(modifier = Modifier.height(10.dp))

                    // Linux.do Web 官方折行风格：版块图标 + 可选锁图标 + 版块名 + 带图标标签胶囊组
                    @OptIn(ExperimentalLayoutApi::class)
                    FlowRow(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                        itemVerticalAlignment = Alignment.CenterVertically
                    ) {
                        LinDoCategoryLabel(
                            name = resolvedCategoryName,
                            dotColor = catColor,
                            dotSize = 13.dp
                        )

                        allTopicTags.forEach { tag ->
                            LinDoTopicTagBadge(
                                tag = tag,
                                onClick = { onSelectTag(tag) }
                            )
                        }

                        detail?.acceptedAnswerPostNumber?.let { acceptedNum ->
                            val solvedTint = if (palette.isDark) Color(0xFF34D399) else Color(0xFF059669)
                            Row(
                                modifier = Modifier
                                    .height(22.dp)
                                    .testTag("topic_accepted_answer_pill")
                                    .clip(RoundedCornerShape(4.dp))
                                    .background(solvedTint.copy(alpha = if (palette.isDark) 0.13f else 0.10f))
                                    .pointerHoverIcon(PointerIcon.Hand)
                                    .clickable(onClickLabel = "跳转到最佳解答 #$acceptedNum") {
                                        jumpToFloor(acceptedNum)
                                    }
                                    .padding(horizontal = 6.5.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(3.5.dp)
                            ) {
                                Box(
                                    modifier = Modifier
                                        .size(12.dp)
                                        .clip(CircleShape)
                                        .background(solvedTint),
                                    contentAlignment = Alignment.Center
                                ) {
                                    Icon(
                                        imageVector = LinDoIcons.Check,
                                        contentDescription = null,
                                        modifier = Modifier.size(8.dp),
                                        tint = palette.cardSurface
                                    )
                                }
                                Text(
                                    text = "已解答 · #$acceptedNum",
                                    fontSize = 11.5.sp,
                                    lineHeight = 14.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = solvedTint,
                                    maxLines = 1,
                                    softWrap = false
                                )
                                Text(
                                    text = "↓",
                                    fontSize = 10.sp,
                                    lineHeight = 12.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = solvedTint.copy(alpha = 0.72f),
                                    maxLines = 1,
                                    softWrap = false
                                )
                            }
                        }
                    }

                    if (detail?.posts?.isNotEmpty() == true) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Text(
                                LinDoReaderCopy.TOPIC_VIEWS_AND_REPLIES_STATS.format(
                                    formatCompactNumber(detail.views),
                                    formatCompactNumber((postCount - 1).coerceAtLeast(0))
                                ),
                                modifier = Modifier.weight(1f).padding(end = 8.dp),
                                fontSize = 12.sp,
                                color = palette.inkSecondary,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                            Box(
                                modifier = Modifier
                                    .size(32.dp)
                                    .clip(CircleShape)
                                    .pointerHoverIcon(PointerIcon.Hand)
                                    .clickable(
                                        onClickLabel = if (showAiSummaryPanel) LinDoReaderCopy.COLLAPSE_SUMMARY.text else LinDoReaderCopy.SUMMARY_SHORT.text
                                    ) {
                                        showAiSummaryPanel = !showAiSummaryPanel
                                        if (showAiSummaryPanel && remoteAiSummary == null && !isLoadingAiSummary) {
                                            isLoadingAiSummary = true
                                            scope.launch {
                                                try {
                                                    remoteAiSummary = LinuxDoRepository.fetchTopicAiSummary(summary.id)
                                                } finally {
                                                    isLoadingAiSummary = false
                                                }
                                            }
                                        }
                                    },
                                contentAlignment = Alignment.Center
                            ) {
                                Icon(
                                    imageVector = LinDoIcons.Sparkles,
                                    contentDescription = if (showAiSummaryPanel) LinDoReaderCopy.COLLAPSE_SUMMARY.text else LinDoReaderCopy.SUMMARY_SHORT.text,
                                    modifier = Modifier.size(16.dp),
                                    tint = if (showAiSummaryPanel) palette.brandGold else palette.brandGold.copy(alpha = 0.85f)
                                )
                            }
                        }
                        AnimatedVisibility(visible = showAiSummaryPanel) {
                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(bottom = 6.dp)
                                    .clip(RoundedCornerShape(10.dp))
                                    .background(palette.cardSurface)
                                    .border(0.6.dp, palette.hairline, RoundedCornerShape(10.dp))
                                    .padding(12.dp)
                            ) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                                ) {
                                    Icon(
                                        imageVector = LinDoIcons.Sparkles,
                                        contentDescription = null,
                                        modifier = Modifier.size(14.dp),
                                        tint = palette.brandGold
                                    )
                                    Text(
                                        text = if (!remoteAiSummary.isNullOrBlank()) {
                                            LinDoReaderCopy.AI_SUMMARY_TITLE.text
                                        } else {
                                            LinDoReaderCopy.LOCAL_DIGEST_TITLE.text
                                        },
                                        fontSize = 12.5.sp,
                                        fontWeight = FontWeight.Bold,
                                        color = palette.inkPrimary,
                                        modifier = Modifier.weight(1f)
                                    )
                                    if (isLoadingAiSummary) {
                                        Text(
                                            text = LinDoCommonCopy.GENERATING.text,
                                            fontSize = 11.sp,
                                            color = palette.inkTertiary
                                        )
                                    }
                                }
                                Spacer(modifier = Modifier.height(6.dp))
                                val summaryBody = remoteAiSummary?.takeIf { it.isNotBlank() } ?: localSmartDigest
                                Text(
                                    text = summaryBody.ifBlank { LinDoReaderCopy.EMPTY_DIGEST.text },
                                    fontSize = 13.sp,
                                    lineHeight = 19.5.sp,
                                    color = palette.inkSecondary
                                )
                            }
                        }
                    }
                }
                HorizontalDivider(thickness = 0.6.dp, color = palette.hairline)
                if (previousPostIds.isNotEmpty() && loadingEarlierPosts && !isLoadingMorePosts &&
                    (loadMorePostsError || floorLoadError != null)) {
                    val needsVerification = floorLoadError.isSiteVerificationError()
                    EarlierRepliesControl(
                        enabled = !isLoadingGapPosts && !changingReaderFilter,
                        needsVerification = needsVerification,
                        onClick = {
                            if (needsVerification) {
                                onOpenWebUrl("https://linux.do/t/topic/${summary.id}#lindo-verify")
                            } else {
                                loadMoreFloorBatch(20, earlier = true, isManualRetry = floorLoadError != null)
                            }
                        }
                    )
                }
            }

            // 主帖之后直接进入回复区。
            if (isLoading && posts.isEmpty()) {
                item(key = "topic_loading_center") {
                    Box(
                        modifier = Modifier
                            .fillParentMaxHeight(0.72f)
                            .fillMaxWidth(),
                        contentAlignment = Alignment.Center
                    ) {
                        LinDoLoadingIndicator(
                            color = palette.inkSecondary,
                            label = LinDoCommonCopy.LOADING.text
                        )
                    }
                }
            } else if (!isLoading && detail?.loadError != null) {
                item(key = "topic_load_error") {
                    Box(
                        modifier = Modifier
                            .fillParentMaxHeight(0.70f)
                            .fillMaxWidth(),
                        contentAlignment = Alignment.Center
                    ) {
                        val needsSiteVerify = detail.loadError.isSiteVerificationError()
                        val needsLogin = isGuestLoginRequiredError(UserApiKeyAuthManager.isAuthorized(), detail.loadError)
                        LinDoStatePanel(
                            LinDoMascotState.NetworkError,
                            detail = detail.loadError,
                            onRetry = when {
                                needsSiteVerify -> ({ onOpenWebUrl("https://linux.do/t/topic/${summary.id}#lindo-verify") })
                                needsLogin -> ({
                                    requestGuestLogin?.invoke(
                                        GuestGateScenario.TOPIC_LOGIN_REQUIRED.titleCopy.text,
                                        GuestGateScenario.TOPIC_LOGIN_REQUIRED.subtitleCopy.text
                                    ) ?: onRequestLogin()
                                })
                                detail.unavailable -> onUnavailable
                                else -> onRefresh
                            },
                            actionLabel = when {
                                needsSiteVerify -> LinDoCommonCopy.OPEN_WEB_VERIFY.text
                                needsLogin -> LinDoCommonCopy.GO_LOGIN.text
                                detail.unavailable -> LinDoCommonCopy.BACK_TO_LIST.text
                                else -> LinDoCommonCopy.RETRY.text
                            },
                            showActionIcon = !needsLogin && !detail.unavailable && !needsSiteVerify,
                            emphasizeAction = needsLogin || needsSiteVerify,
                            isChallenge429 = detail.loadErrorIsChallenge429,
                            onVerify = { onOpenWebUrl("https://linux.do/t/topic/${summary.id}#lindo-verify") }
                        )
                    }
                }
            }

            itemsIndexed(
                posts, key = { _, it -> it.id },
                contentType = { _, post -> if (post.postNumber == 1) "original-post" else "reply" }
            ) { index, post ->
                val repliedPost = postsByNumber[post.replyToPostNumber]
                val childReplies = repliesByParent[post.postNumber].orEmpty()
                val prevVisiblePost = if (index > 0) posts[index - 1] else null
                val prevHasGap = prevVisiblePost != null && !changingReaderFilter &&
                    filterMode == TopicRepliesFilterMode.ALL &&
                    middleGapStreamIdsBetween(streamIds, prevVisiblePost.id, post.id, loadedIds).isNotEmpty()
                val isCompactAdjacentReply = CommunityCustomization.preferences.compactAdjacentReplyQuote &&
                    post.replyToPostNumber != null &&
                    post.replyToPostNumber > 0 &&
                    prevVisiblePost != null &&
                    prevVisiblePost.postNumber == post.replyToPostNumber &&
                    !prevVisiblePost.isSmallAction &&
                    !prevHasGap
                val isFloorUnread = rememberFloorUnread(summary.id, post, isAuthorized)
                val isReplyFloorDimmed = changingReaderFilter && post.postNumber > 1
                val defaultExpandInline = CommunityCustomization.preferences.expandFloorRepliesByDefault &&
                    !CommunityCustomization.preferences.flatPostStreamLayout
                val expandedParentIds = remember(
                    posts,
                    inlineRepliesExpandedByPostId.toMap(),
                    defaultExpandInline,
                    replyJumpState.forceExpandInlineParentId
                ) {
                    buildSet {
                        posts.forEach { p ->
                            val forced = replyJumpState.forceExpandInlineParentId == p.id &&
                                !CommunityCustomization.preferences.flatPostStreamLayout
                            val open = forced || (inlineRepliesExpandedByPostId[p.id] ?: defaultExpandInline)
                            if (open) add(p.id)
                        }
                    }
                }
                val renderedInlineIdsByParent = remember(posts, repliesByParent, inlineReplyCache.toMap()) {
                    posts.associate { p ->
                        val localIds = repliesByParent[p.postNumber].orEmpty().map { it.id }
                        val remoteIds = inlineReplyCache[p.id]?.posts.orEmpty().map { it.id }
                        p.id to (localIds + remoteIds).toSet()
                    }
                }
                val activeJumpFloors = remember(floorJumpState.highlightedFloor, floorJumpState.pendingJumpFloor) {
                    buildSet {
                        floorJumpState.highlightedFloor?.let { add(it) }
                        floorJumpState.pendingJumpFloor?.let { add(it) }
                    }
                }
                val localChildCountByFloor = remember(repliesByParent) {
                    repliesByParent.mapNotNull { (k, v) -> k?.let { it to v.size } }.toMap()
                }
                val hideAsInlinedChild = do_.linux.lindo.core.model.shouldHideInlinedChildFloor(
                    post = post,
                    flatPostStreamLayout = CommunityCustomization.preferences.flatPostStreamLayout,
                    filtered = filterMode != TopicRepliesFilterMode.ALL || changingReaderFilter,
                    expandedParentIds = expandedParentIds,
                    parentPostByFloor = postsByNumber,
                    localChildCountByFloor = localChildCountByFloor,
                    renderedInlineReplyIdsByParent = renderedInlineIdsByParent,
                    activeJumpFloors = activeJumpFloors
                )
                if (!hideAsInlinedChild) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .graphicsLayer { alpha = if (isReplyFloorDimmed) 0.48f else 1f }
                ) {
                CommunityPostFloor(
                    post = post,
                    repliedPost = repliedPost,
                    streamIds = streamIds,
                    childReplies = childReplies,
                    initiallyExpandInlineReplies = defaultExpandInline,
                    showInlineRepliesOverride = inlineRepliesExpandedByPostId[post.id],
                    onSetShowInlineRepliesOverride = { next -> inlineRepliesExpandedByPostId[post.id] = next },
                    compactAdjacentReplyQuote = isCompactAdjacentReply,
                    includeRemoteReplies = filterMode == TopicRepliesFilterMode.ALL && !changingReaderFilter,
                    inlineReplyCache = inlineReplyCache,
                    isTopicArchived = detail?.archived == true,
                    isUnread = isFloorUnread,
                    isJumpTarget = post.postNumber == floorJumpState.highlightedFloor,
                    loadingReplyTarget = floorJumpState.fetchingJumpWindow && floorJumpState.pendingReturnFloor == post.postNumber,
                    onOpenWebUrl = onOpenWebUrl,
                    originalUrl = "https://linux.do/t/topic/${summary.id}/${post.postNumber}",
                    opUsername = effectiveOpUsername,
                    fontScale = fontScale,
                    enableAnimations = enableAnimations,
                    onInspectBadge = onInspectBadge,
                    onInspectUser = onInspectUser,
                    onJumpToFloorNumber = { floor -> jumpToFloor(floor, returnTo = post.postNumber) },
                    onEditPost = { editingPost = it },
                    onDeletePost = { targetPost -> pendingDeletePost = targetPost; deletePostError = null },
                    onInspectRevisions = { pid -> revisionPostId = pid },
                    onInspectReactionUsers = { pid -> reactionUsersPostId = pid },
                    onOpenBookmarkReminder = { p ->
                        if (!UserApiKeyAuthManager.isAuthorized()) {
                            requestGuestLogin?.invoke(
                                GuestGateScenario.BOOKMARK_TOPIC.titleCopy.text,
                                GuestGateScenario.BOOKMARK_TOPIC.subtitleCopy.text
                            ) ?: onRequestLogin()
                        } else {
                            bookmarkEditorTarget = BookmarkEditorTarget.fromPost(p, summary.id)
                        }
                    },
                    onReplyFloor = { targetPost ->
                        if (!UserApiKeyAuthManager.isAuthorized()) {
                            requestReplyLogin(targetPost)
                        } else {
                            replyTargetPostNumber = targetPost.postNumber
                            replyTargetUsername = targetPost.username
                            replyInitialQuote = ""
                            replyCloudDraft = null
                            showReplySheet = true
                        }
                    },
                    onQuoteFloor = { targetPost, selection ->
                        if (!UserApiKeyAuthManager.isAuthorized()) {
                            requestReplyLogin(targetPost, selection ?: postPreviewText(targetPost.cookedHtml).take(160))
                        } else {
                            val quote = selection ?: postPreviewText(targetPost.cookedHtml).take(160)
                            replyTargetPostNumber = targetPost.postNumber
                            replyTargetUsername = targetPost.username
                            replyInitialQuote = if (quote.isNotBlank()) {
                                postQuoteMarkup(targetPost.username, targetPost.postNumber, summary.id, quote)
                            } else ""
                            replyCloudDraft = null
                            showReplySheet = true
                        }
                    },
                    onRequestLogin = onRequestLogin,
                    solutionBusy = solutionBusyPostId == post.id,
                    onToggleAcceptAnswer = { target, accept -> togglePostSolution(target, accept) },
                    onCopyFeedback = { readerActionNotice = it },
                    highlightedInlineReplyId = replyJumpState.highlightedInlineReplyId,
                    forceExpandInlineReplies = replyJumpState.forceExpandInlineParentId == post.id &&
                        !CommunityCustomization.preferences.flatPostStreamLayout
                )
                }
                }

                if (post.postNumber == 1) {
                    TopicReaderFirstFloorExtrasSection(
                        detail = detail,
                        postCount = postCount,
                        isAuthorized = isAuthorized,
                        enableAnimations = enableAnimations,
                        filterMode = filterMode,
                        changingReaderFilter = changingReaderFilter,
                        fetchingJumpWindow = floorJumpState.fetchingJumpWindow,
                        isLoadingMorePosts = isLoadingMorePosts,
                        onInspectUser = onInspectUser,
                        onOpenUrl = onOpenWebUrl,
                        onRemovePmUser = { member ->
                            pendingRemovePmUser = member
                            pmRemoveError = null
                        },
                        onInvitePmUser = {
                            pmInviteQuery = ""
                            pmInviteError = null
                            showPmInviteDialog = true
                        },
                        onSelectFilterMode = ::switchReaderFilterMode
                    )
                }

                val nextPost = posts.getOrNull(index + 1)
                val gapIds = remember(streamIds, loadedIds, post.id, nextPost?.id, changingReaderFilter, filterMode) {
                    if (nextPost != null && !changingReaderFilter && filterMode == TopicRepliesFilterMode.ALL) {
                        middleGapStreamIdsBetween(streamIds, post.id, nextPost.id, loadedIds)
                    } else emptyList()
                }
                if (gapIds.isNotEmpty()) {
                    TopicMiddleGapSlot(
                        upperPost = post,
                        gapIds = gapIds,
                        failure = failedGaps[gapIds.first()],
                        readerListState = readerListState,
                        floorByPostId = floorByPostId,
                        isLoadingMorePosts = isLoadingMorePosts,
                        isLoadingGapPosts = isLoadingGapPosts,
                        isJumpSuppressed = floorJumpState.isJumpBusy || replyJumpState.hasActiveJump,
                        onRequestGap = ::loadMiddleGapBatch,
                        lowerPostId = nextPost?.id
                    )
                }
            }

            // 无回复空状态 / 剩余未加载楼层与底部收尾条
            val hasZeroReplies = !isLoading &&
                !changingReaderFilter &&
                !floorJumpState.fetchingJumpWindow &&
                !isLoadingMorePosts &&
                posts.size == 1 &&
                posts.first().postNumber == 1 &&
                afterTailPostIds.isEmpty() &&
                (totalFloorCount <= 1 || onlyOpFilter || summaryFilter)
            if (hasZeroReplies) {
                item(key = "empty_replies", contentType = "footer") {
                    val topicClosed = detail?.closed == true || detail?.archived == true
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 24.dp, vertical = 34.dp),
                        horizontalArrangement = Arrangement.Center,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        LinDoMascot(
                            state = LinDoMascotState.Empty,
                            compact = true,
                            size = 20.dp,
                            animate = false,
                            useIconArtwork = true
                        )
                        Spacer(modifier = Modifier.width(7.dp))
                        when {
                            onlyOpFilter -> {
                                Text(
                                    text = "楼主暂无更多发言",
                                    fontSize = 12.5.sp,
                                    color = palette.inkTertiary
                                )
                                Text(
                                    text = " · ",
                                    fontSize = 12.5.sp,
                                    color = palette.inkTertiary.copy(alpha = 0.5f)
                                )
                                Text(
                                    text = "查看全部",
                                    fontSize = 12.5.sp,
                                    color = palette.activeChipText,
                                    modifier = Modifier.clickable { switchReaderFilterMode(TopicRepliesFilterMode.ALL) }
                                )
                            }
                            summaryFilter -> {
                                Text(
                                    text = "暂无精选热门回复",
                                    fontSize = 12.5.sp,
                                    color = palette.inkTertiary
                                )
                                Text(
                                    text = " · ",
                                    fontSize = 12.5.sp,
                                    color = palette.inkTertiary.copy(alpha = 0.5f)
                                )
                                Text(
                                    text = "查看全部",
                                    fontSize = 12.5.sp,
                                    color = palette.activeChipText,
                                    modifier = Modifier.clickable { switchReaderFilterMode(TopicRepliesFilterMode.ALL) }
                                )
                            }
                            topicClosed -> {
                                Text(
                                    text = "暂无回复 · 话题已关闭",
                                    fontSize = 12.5.sp,
                                    color = palette.inkTertiary
                                )
                            }
                            else -> {
                                Text(
                                    text = "暂无回复",
                                    fontSize = 12.5.sp,
                                    color = palette.inkTertiary
                                )
                                Text(
                                    text = " · ",
                                    fontSize = 12.5.sp,
                                    color = palette.inkTertiary.copy(alpha = 0.5f)
                                )
                                Text(
                                    text = "写下第一条",
                                    fontSize = 12.5.sp,
                                    color = palette.brandGold.copy(alpha = 0.88f),
                                    modifier = Modifier.clickable {
                                        if (!UserApiKeyAuthManager.isAuthorized()) {
                                            requestReplyLogin()
                                        } else {
                                            replyTargetPostNumber = null
                                            replyTargetUsername = null
                                            replyInitialQuote = ""
                                            replyCloudDraft = null
                                            showReplySheet = true
                                        }
                                    }
                                )
                            }
                        }
                    }
                }
            } else if (posts.isNotEmpty()) {
                item(key = "load_more_posts", contentType = "footer") {
                    LinearPulseLoadingFooter(
                        isLoadingMore = isLoadingMorePosts && !loadingEarlierPosts,
                        hasMore = afterTailPostIds.isNotEmpty(),
                        loadedCount = posts.size,
                        isError = !loadingEarlierPosts && (loadMorePostsError || floorLoadError != null),
                        autoLoadWhenVisible = false,
                        showLoadingDots = false,
                        errorText = floorLoadError ?: LinDoReaderCopy.FLOOR_LOAD_FAILED.text,
                        doneText = LinDoCommonCopy.NO_MORE.text,
                        onRefreshAtEnd = ::refreshTailIncremental,
                        isRefreshingAtEnd = isRefreshingTail,
                        endStatusText = tailRefreshFeedback,
                        onLoadMore = { loadMoreFloorBatch(20, isManualRetry = true) }
                    )
                }
            }

            // 相关推荐话题（原生直达站内阅读，不跳转 Web）
            val suggested = detail?.suggestedTopics.orEmpty()
            if (suggested.isNotEmpty() && afterTailPostIds.isEmpty() && !isLoading) {
                item(key = "suggested_topics_${summary.id}", contentType = "footer") {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 16.dp, vertical = 10.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        HorizontalDivider(thickness = 0.5.dp, color = palette.hairline)
                        Text(
                            text = "相关推荐话题",
                            fontSize = 13.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = palette.inkSecondary,
                            modifier = Modifier.padding(top = 4.dp)
                        )
                        suggested.forEach { item ->
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clip(RoundedCornerShape(8.dp))
                                    .background(palette.subtleSurface.copy(alpha = 0.55f))
                                    .clickable { onOpenWebUrl("https://linux.do/t/-/${item.id}") }
                                    .padding(horizontal = 12.dp, vertical = 9.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                SmartAvatar(
                                    username = item.originalPoster.username,
                                    avatarTemplate = item.originalPoster.avatarTemplate,
                                    animatedAvatar = item.originalPoster.animatedAvatar,
                                    primaryGroupName = item.originalPoster.primaryGroupName,
                                    flair = item.originalPoster.flair,
                                    size = 28.dp,
                                    enableAnimations = false
                                )
                                Spacer(Modifier.width(10.dp))
                                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                    Text(
                                        text = item.title,
                                        fontSize = 13.5.sp,
                                        fontWeight = FontWeight.Medium,
                                        color = palette.inkPrimary,
                                        maxLines = 2,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                    Text(
                                        text = "${item.categoryName} · ${item.replyCount} 回复",
                                        fontSize = 11.5.sp,
                                        color = palette.inkTertiary
                                    )
                                }
                                Icon(LinDoIcons.ChevronRight, null, Modifier.size(14.dp), tint = palette.inkTertiary)
                            }
                        }
                    }
                }
            }
        }
        }

        // 首楼顶部下拉刷新指示胶囊 & 原地刷新轻提示胶囊（Overlay 悬浮，零闪屏不挤推正文）
        val readerPullStage by remember(readerPullDeadZonePx, readerPullThresholdPx) {
            derivedStateOf {
                when {
                    readerPullDownPx >= readerPullThresholdPx -> PullRefreshStage.READY
                    readerPullDownPx > readerPullDeadZonePx -> PullRefreshStage.PULLING
                    else -> PullRefreshStage.IDLE
                }
            }
        }
        val showReaderPullOverlay = readerPullStage != PullRefreshStage.IDLE || (isInPlaceRefreshing && inPlaceRefreshFromPull)
        val activeNotice = readerRefreshNotice
        val unreadReplies = liveNotice.value
        // Loading is transient. Keep the header and every visible post at their original height.
        val fetchingEarlier = isLoadingMorePosts && loadingEarlierPosts
        if (fetchingEarlier && !showReaderPullOverlay && activeNotice == null) {
            Box(Modifier.align(Alignment.TopCenter).padding(top = readerTopClearance + 8.dp)) {
                EarlierRepliesLoading()
            }
        }
        if (!fetchingEarlier && !showReaderPullOverlay && activeNotice == null && unreadReplies != null &&
            !pauseLiveUpdates && !showReplySheet && filterMode == TopicRepliesFilterMode.ALL) {
            Box(Modifier.align(Alignment.TopCenter).padding(top = readerTopClearance + 8.dp)) {
                TextButton(
                    modifier = Modifier.floatingGlass(palette, CircleShape),
                    onClick = { jumpToFloor(unreadReplies.first, exact = true) }
                ) { Text("↓ ${unreadReplies.count} 条新回复", color = palette.inkPrimary) }
            }
        }
        if (showReaderPullOverlay || activeNotice != null) {
            val ready = readerPullStage == PullRefreshStage.READY
            val mascotState = when {
                isInPlaceRefreshing || showReaderPullOverlay -> LinDoMascotState.Refreshing
                else -> LinDoMascotState.End
            }
            val pillText = when {
                isInPlaceRefreshing -> LinDoFeedCopy.PULL_REFRESHING.text
                showReaderPullOverlay && ready -> LinDoFeedCopy.PULL_RELEASE_TO_REFRESH.text
                showReaderPullOverlay -> LinDoFeedCopy.PULL_DOWN_TO_REFRESH.text
                else -> activeNotice.orEmpty()
            }
            Box(
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .padding(top = readerTopClearance + 8.dp, start = 12.dp, end = 12.dp),
                contentAlignment = Alignment.Center
            ) {
                Row(
                    modifier = Modifier
                        .height(36.dp)
                        .then(
                            if (floatingActions) {
                                Modifier.floatingGlass(palette, CircleShape)
                            } else {
                                Modifier
                                    .shadow(
                                        elevation = if (palette.isDark) 6.dp else 3.dp,
                                        shape = CircleShape,
                                        clip = false,
                                        ambientColor = Color.Black.copy(alpha = 0.28f),
                                        spotColor = Color.Black.copy(alpha = 0.40f)
                                    )
                                    .background(palette.cardSurface.copy(alpha = 0.96f), CircleShape)
                                    .border(0.6.dp, palette.hairline, CircleShape)
                            }
                        )
                        .padding(horizontal = 14.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    LinDoMascot(
                        state = mascotState,
                        compact = true,
                        size = 20.dp,
                        animate = isInPlaceRefreshing || showReaderPullOverlay,
                        useIconArtwork = true
                    )
                    Text(
                        text = pillText,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.inkPrimary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    if (isInPlaceRefreshing) {
                        LinDoWaveDots(color = palette.inkSecondary, dotSize = 3.5.dp)
                    }
                }
            }
        }
        VerticalFloorScrubber(
            enabled = CommunityCustomization.preferences.verticalFloorScrubber &&
                !showFloorNavigator &&
                !isDetailInitialLoading && posts.isNotEmpty() && !changingReaderFilter && !floorJumpState.fetchingJumpWindow,
            currentFloor = visibleFloorState.value,
            totalFloors = totalFloorCount,
            onJump = { target -> jumpToFloor(target, exact = target <= 1) },
            modifier = Modifier.align(Alignment.CenterEnd)
        )
        }

        // Keep actions hidden when the topic itself is unavailable or when inline floor keyboard (e.g. Boost) is open.
        if (!floatingActions && showReaderActions) Column(
            modifier = Modifier
                .fillMaxWidth()
                .background(palette.cardSurface)
                .windowInsetsPadding(WindowInsets.navigationBars)
        ) {
            resumedFloorBanner?.let { resumedFloor ->
                Row(
                    modifier = Modifier
                        .align(Alignment.CenterHorizontally)
                        .padding(horizontal = 12.dp, vertical = 6.dp)
                        .testTag("topic_resume_floor_pill")
                        .clip(RoundedCornerShape(18.dp))
                        .background(palette.subtleSurface)
                        .border(0.6.dp, palette.hairline, RoundedCornerShape(18.dp))
                        .padding(start = 12.dp, end = 6.dp, top = 4.dp, bottom = 4.dp),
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
                            .clickable(enabled = !floorJumpState.fetchingJumpWindow && !changingReaderFilter) {
                                resumedFloorBanner = null
                                jumpToFloor(1)
                            }
                            .padding(horizontal = 6.dp, vertical = 3.dp)
                    )
                }
            }
            floorJumpState.replyReturnFloor?.let { floor ->
                TextButton(
                    enabled = !floorJumpState.fetchingJumpWindow && !changingReaderFilter,
                    onClick = { jumpToFloor(floor) },
                    modifier = Modifier.align(Alignment.End).padding(end = 10.dp)
                ) { Text(LinDoReaderCopy.RETURN_TO_FLOOR.format(floor), color = palette.activeChipText) }
            }
            HorizontalDivider(thickness = 0.5.dp, color = palette.hairline)
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(
                        start = 14.dp + horizontalCenterInset,
                        end = 14.dp + horizontalCenterInset,
                        top = 8.dp,
                        bottom = 8.dp
                    ),
                verticalAlignment = Alignment.CenterVertically
            ) {
                if (isDetailInitialLoading) {
                    Spacer(modifier = Modifier.weight(1f))
                } else if (isReplyLocked) {
                    Box(
                        modifier = Modifier.weight(1f),
                        contentAlignment = Alignment.CenterStart
                    ) {
                        Row(
                            modifier = Modifier
                                .heightIn(min = 38.dp)
                                .clip(RoundedCornerShape(19.dp))
                                .background(palette.subtleSurface.copy(alpha = 0.55f))
                                .border(0.5.dp, palette.hairline, RoundedCornerShape(19.dp))
                                .padding(horizontal = 14.dp, vertical = 7.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(7.dp)
                        ) {
                            Icon(LinDoIcons.FaLock, null, Modifier.size(13.dp), tint = palette.inkTertiary)
                            Text(
                                text = if (isTopicArchived) LinDoReaderCopy.TOPIC_ARCHIVED.text else LinDoReaderCopy.TOPIC_CLOSED.text,
                                fontSize = 13.sp,
                                color = palette.inkTertiary,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                    }
                } else if (readerAuthorized) {
                    Box(
                        modifier = Modifier.weight(1f),
                        contentAlignment = Alignment.CenterStart
                    ) {
                        Row(
                            modifier = Modifier
                                .widthIn(max = 380.dp)
                                .fillMaxWidth()
                                .heightIn(min = 40.dp)
                                .testTag("reader_bottom_reply_pill")
                                .readerReplySurface(palette)
                                .clickable(onClick = ::openTopicReply)
                                .padding(horizontal = 14.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Icon(
                                LinDoIcons.Edit,
                                null,
                                Modifier.size(15.dp),
                                tint = if (lotteryReplyLabel != null) palette.brandGold else palette.inkSecondary
                            )
                            Text(
                                lotteryReplyLabel ?: LinDoReaderCopy.REPLY_TOPIC_PLACEHOLDER.text,
                                fontSize = 13.sp,
                                color = palette.inkPrimary,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                    }
                } else {
                    Row(
                        modifier = Modifier
                            .heightIn(min = 38.dp)
                            .clip(RoundedCornerShape(19.dp))
                            .background(palette.subtleSurface.copy(alpha = 0.72f))
                            .border(0.5.dp, palette.hairline, RoundedCornerShape(19.dp))
                            .clickable { requestReplyLogin() }
                            .padding(horizontal = 14.dp, vertical = 7.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Icon(LinDoIcons.FaLock, null, Modifier.size(13.dp), tint = palette.inkTertiary)
                        Text(
                            LinDoAuthCopy.GUEST_REPLY_TOPIC_TITLE.text,
                            fontSize = 13.sp,
                            color = palette.inkSecondary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        Text(
                            LinDoCommonCopy.LOGIN.text,
                            fontSize = 13.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = palette.activeChipText
                        )
                    }
                    Spacer(modifier = Modifier.weight(1f))
                }

                Spacer(modifier = Modifier.width(8.dp))
                if (canQuickEditMainPost) {
                    Row(
                        modifier = Modifier
                            .heightIn(min = 38.dp)
                            .clip(RoundedCornerShape(19.dp))
                            .background(palette.subtleSurface.copy(alpha = 0.78f))
                            .border(0.5.dp, palette.hairline, RoundedCornerShape(19.dp))
                            .pointerHoverIcon(PointerIcon.Hand)
                            .testTag("op_quick_edit_topic_button")
                            .clickable(enabled = !loadingOpEdit) { triggerQuickEditMainPost() }
                            .padding(horizontal = 12.dp, vertical = 7.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(5.dp)
                    ) {
                        Icon(LinDoIcons.Edit, contentDescription = "编辑主贴", modifier = Modifier.size(14.dp), tint = palette.brandGold)
                        Text(
                            text = if (loadingOpEdit) "加载…" else "主贴",
                            fontSize = 12.5.sp,
                            fontWeight = FontWeight.Medium,
                            color = palette.inkPrimary,
                            maxLines = 1
                        )
                    }
                    Spacer(modifier = Modifier.width(8.dp))
                }
                floorCounter(Modifier)
            }
        }
    }

    if (floatingActions) {
        AndroidTopStatusScrim(palette)
        if (immersiveStyle.active) {
            LindoImmersiveFloatingTopBar(
                modifier = Modifier.align(Alignment.TopCenter),
                visible = immersiveChromeVisible || showTopMoreMenu,
                showBackButton = showBackButton,
                horizontalCenterInset = horizontalCenterInset,
                style = immersiveStyle,
                onBack = onBack,
                onOpenSettings = { showImmersiveTypographySheet = true },
                onExitImmersive = { immersiveReaderActive = false },
                onTopOverlayHeightPx = {
                    readerTopOverlayHeightPx = it
                    readerCollapsedTopOverlayHeightPx = it
                }
            )
        } else {
            TopicReaderFloatingTopBar(
                modifier = Modifier.align(Alignment.TopCenter),
                topicId = summary.id,
                horizontalCenterInset = horizontalCenterInset,
                showBackButton = showBackButton,
                isFeedPaneCollapsed = isFeedPaneCollapsed,
                showCollapsedTitleInTopBar = showCollapsedTitleInTopBar,
                expandTopBarTitle = expandTopBarTitle,
                resolvedTitle = resolvedTitle,
                pinMetadata = pinMetadata,
                filterMode = filterMode,
                hasLoadedDetail = detail != null,
                hasLoadError = detail?.loadError != null,
                isReaderRefreshing = isReaderRefreshing,
                readerLastRefreshFailed = readerLastRefreshFailed,
                isBookmarked = isBookmarked,
                showTopMoreMenu = showTopMoreMenu,
                onTopOverlayHeightsPx = { liveHeightPx, collapsedHeightPx ->
                    readerTopOverlayHeightPx = liveHeightPx
                    readerCollapsedTopOverlayHeightPx = collapsedHeightPx
                },
                onBack = onBack,
                onToggleFeedPaneCollapse = onToggleFeedPaneCollapse,
                onTitlePillClick = {
                    if (showCollapsedTitleInTopBar) {
                        val nextExpanded = !expandTopBarTitle
                        expandTopBarTitle = nextExpanded
                        if (nextExpanded) showTopMoreMenu = false
                    } else {
                        scope.launch { runCatching { readerListState.animateScrollToItem(0) } }
                    }
                },
                onCloseTopic = onCloseTopic,
                onRefreshClick = { refreshTopicInPlace(fromPull = false) },
                onBookmarkClick = ::handleTopBookmarkClick,
                onToggleMoreMenu = { showTopMoreMenu = !showTopMoreMenu },
                secondaryStrips = { renderReaderSecondaryStrips(inFloatingGlass = true) }
            )
        }
    }

    if (floatingActions && showReaderActions) {
        if (immersiveStyle.active) {
            AnimatedVisibility(
                visible = immersiveChromeVisible,
                modifier = Modifier
                    .align(Alignment.BottomEnd)
                    .padding(end = ReaderActionMargin, bottom = controlsBottom)
            ) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    floorCounter(Modifier.floatingGlass(palette))
                    if (customPrefs.quickImmersiveReader) {
                        Box(
                            modifier = Modifier
                                .size(48.dp)
                                .testTag("reader_quick_immersive_btn")
                                .floatingGlass(palette, CircleShape)
                                .clip(CircleShape)
                                .clickable(role = Role.Button) {
                                    showFloorNavigator = false
                                    immersiveReaderActive = false
                                },
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                imageVector = LinDoIcons.BookOpen,
                                contentDescription = "退出沉浸阅读",
                                tint = palette.brandGold,
                                modifier = Modifier.size(19.dp)
                            )
                        }
                    }
                }
            }
        } else {
            TopicReaderFloatingBottomActions(
                modifier = Modifier.align(Alignment.BottomEnd),
                controlsBottom = controlsBottom,
                navigationPillHeight = navigationPillHeight,
                resumedFloorBanner = resumedFloorBanner,
                replyReturnFloor = floorJumpState.replyReturnFloor,
                showJumpToFirstComment = showJumpToFirstComment && floatingActions,
                canQuickEditMainPost = canQuickEditMainPost,
                isDetailInitialLoading = isDetailInitialLoading,
                loadingOpEdit = loadingOpEdit,
                isReplyLocked = isReplyLocked,
                isTopicArchived = isTopicArchived,
                readerAuthorized = readerAuthorized,
                lotteryReplyLabel = lotteryReplyLabel,
                showQuickImmersive = customPrefs.quickImmersiveReader,
                jumpControlsEnabled = !floorJumpState.fetchingJumpWindow && !changingReaderFilter,
                onFloatingActionsWidth = onFloatingActionsWidth,
                onFloatingActionsHeight = { floatingActionsHeight = it },
                onBackToTopClick = {
                    resumedFloorBanner = null
                    jumpToFloor(1)
                },
                onReturnFloorClick = { jumpToFloor(it) },
                onJumpToFirstCommentClick = {
                    resumedFloorBanner = null
                    jumpToFloor(firstReplyFloor, returnTo = 1)
                },
                onQuickEditMainPost = ::triggerQuickEditMainPost,
                onToggleImmersiveReader = {
                    showTopMoreMenu = false
                    showFloorNavigator = false
                    immersiveReaderActive = true
                },
                onOpenTopicReply = ::openTopicReply,
                floorCounter = floorCounter
            )
        }
    }

        if (showImmersiveTypographySheet) {
            LindoImmersiveTypographySheet(
                onDismiss = { showImmersiveTypographySheet = false },
                onExitImmersive = { immersiveReaderActive = false }
            )
        }
        if (showTopicExportSheet && detail != null) {
            TopicExportSheet(
                detail = detail,
                opUsernameFallback = effectiveOpUsername,
                onDismiss = { showTopicExportSheet = false },
                onExportFeedback = { msg -> readerActionNotice = msg }
            )
        }
        if (floatingActions) {
            TopicVerticalGlassFloorRail(
                visible = showFloorNavigator,
                currentFloor = visibleFloorState.value,
                lastFloor = totalFloorCount,
                topClearance = readerTopClearance,
                bottomClearance = if (showReaderActions) controlsBottom + floatingActionsHeight + 10.dp else controlsBottom + 8.dp,
                endMargin = ReaderActionMargin,
                onDismiss = { showFloorNavigator = false },
                onJump = { number, exact ->
                    resumedFloorBanner = null
                    jumpToFloor(number, exact = exact)
                }
            )
        } else if (showFloorNavigator) {
        TopicFloorNavigator(
            currentFloor = visibleFloorState.value,
            lastFloor = totalFloorCount,
            onDismiss = { showFloorNavigator = false },
            onJump = { number, exact ->
                showFloorNavigator = false
                jumpToFloor(number, exact = exact)
            }
        )
    }

    if (showTopicToc) {
        val firstHtml = posts.firstOrNull { it.postNumber == 1 }?.cookedHtml.orEmpty()
        TopicTocDialog(
            firstPostHtml = firstHtml,
            onJumpTop = { scope.launch { runCatching { readerListState.animateScrollToItem(0) } } },
            onJumpHeading = { headingIdx, _ ->
                scope.launch {
                    val scrolled = tocScrollController.scrollToHeading(headingIdx)
                    if (!scrolled) {
                        runCatching { readerListState.animateScrollToItem(1) }
                        delay(120L)
                        tocScrollController.scrollToHeading(headingIdx)
                    }
                }
            },
            onDismiss = { showTopicToc = false }
        )
    }
    if (showNotificationLevelSheet) {
        TopicNotificationLevelDialog(
            current = notificationLevel,
            onSelect = { nextLevel ->
                val prevLevel = notificationLevel
                notificationLevel = nextLevel
                scope.launch {
                    val ok = LinuxDoRepository.setTopicNotificationLevel(summary.id, nextLevel)
                    if (ok) {
                        detail?.let { cur ->
                            onDetailUpdated(cur.copy(notificationLevel = nextLevel.code))
                        }
                        readerActionNotice = "通知级别已更新为：${nextLevel.shortTitle}"
                    } else {
                        notificationLevel = prevLevel
                        bookmarkError = LinuxDoRepository.lastMutationErrorOr(
                            LinDoReaderCopy.SUBSCRIPTION_UPDATE_FAILED.text
                        )
                    }
                }
            },
            onDismiss = { showNotificationLevelSheet = false }
        )
    }
    revisionPostId?.let { pid ->
        PostRevisionsDialog(postId = pid, onDismiss = { revisionPostId = null })
    }
    reactionUsersPostId?.let { pid ->
        ReactionUsersDialog(
            postId = pid,
            onInspectUser = onInspectUser,
            onDismiss = { reactionUsersPostId = null }
        )
    }
    bookmarkEditorTarget?.let { target ->
        BookmarkEditorDialog(
            target = target,
            accountUsername = UserApiKeyAuthManager.currentUser?.username,
            knownBookmarkNames = detail?.posts?.map { it.bookmarkName }.orEmpty() + listOfNotNull(detail?.bookmarkName, topicBookmarkName),
            onDismiss = { bookmarkEditorTarget = null },
            onSaved = { bmId, bmName, bmReminder ->
                val active = bmId != null && bmId > 0
                if (target.isTopicLevel || target.postNumber <= 1) {
                    isBookmarked = active
                    topicBookmarkId = bmId
                    topicBookmarkName = if (active) bmName else null
                    topicBookmarkReminderAt = if (active) bmReminder else null
                }
                latestDetail?.let { cur ->
                    val updatedPosts = cur.posts.map { p ->
                        val matches = (target.bookmarkableType == "Post" && p.id == target.bookmarkableId) ||
                            (target.isTopicLevel && p.postNumber == 1)
                        if (matches) {
                            p.copy(
                                bookmarkedByMe = active,
                                bookmarkId = bmId,
                                bookmarkName = if (active) bmName else null,
                                bookmarkReminderAt = if (active) bmReminder else null
                            )
                        } else p
                    }
                    onDetailUpdated(
                        if (target.isTopicLevel || target.postNumber <= 1) {
                            cur.copy(
                                bookmarked = active,
                                bookmarkId = bmId,
                                bookmarkName = if (active) bmName else null,
                                bookmarkReminderAt = if (active) bmReminder else null,
                                posts = updatedPosts
                            )
                        } else {
                            cur.copy(posts = updatedPosts)
                        }
                    )
                }
            }
        )
    }

    if (showRemoveBookmark) LinDoConfirmDialog(
        title = LinDoReaderCopy.CONFIRM_REMOVE_TOPIC_BOOKMARKS.text,
        confirmLabel = LinDoCommonCopy.REMOVE.text,
        busy = bookmarkBusy,
        error = bookmarkError,
        onDismiss = { showRemoveBookmark = false },
        onConfirm = { setBookmark(false) }
    )
    pendingDeletePost?.let { target ->
        LinDoConfirmDialog(
            title = LinDoReaderCopy.CONFIRM_DELETE_FLOOR_REPLY.format(target.postNumber),
            confirmLabel = LinDoCommonCopy.DELETE.text,
            busy = deletingPost,
            error = deletePostError,
            destructive = true,
            onDismiss = { pendingDeletePost = null }, onConfirm = {
                if (!deletingPost) {
                    deletingPost = true
                    scope.launch {
                        try {
                            if (LinuxDoRepository.deletePost(target.id)) {
                                val deletedParentFloor = target.replyToPostNumber?.takeIf { it > 0 }
                                inlineReplyCache.keys.toList().forEach { parentId ->
                                    inlineReplyCache[parentId]?.let { cached ->
                                        if (cached.posts.any { it.id == target.id }) {
                                            inlineReplyCache[parentId] = cached.copy(
                                                count = (cached.count - 1).coerceAtLeast(0),
                                                posts = cached.posts.filterNot { it.id == target.id }
                                            )
                                        }
                                    }
                                }
                                latestDetail?.let { current -> onDetailUpdated(current.copy(
                                    posts = current.posts
                                        .filterNot { it.id == target.id }
                                        .map { p ->
                                            if (deletedParentFloor != null && p.postNumber == deletedParentFloor) {
                                                p.copy(replyCount = (p.replyCount - 1).coerceAtLeast(0))
                                            } else p
                                        },
                                    streamIds = current.streamIds.filterNot { it == target.id },
                                    postsCount = (current.postsCount - 1).coerceAtLeast(1))) }
                                pendingDeletePost = null
                            } else deletePostError = LinuxDoRepository.lastMutationErrorOr(LinDoCommonCopy.DELETE_FAILED.text)
                        } catch (cancelled: kotlinx.coroutines.CancellationException) { throw cancelled }
                        catch (error: Exception) { deletePostError = error.message ?: LinDoCommonCopy.DELETE_FAILED.text }
                        finally { deletingPost = false }
                    }
                }
            })
    }

    pendingRemovePmUser?.let { member ->
        LinDoConfirmDialog(
            title = "移出私信参与者",
            detail = "确定将 @${member.username} 移出当前私信会话吗？",
            confirmLabel = LinDoCommonCopy.REMOVE.text,
            busy = pmRemoveBusy,
            error = pmRemoveError,
            destructive = true,
            onDismiss = { if (!pmRemoveBusy) pendingRemovePmUser = null },
            onConfirm = {
                if (pmRemoveBusy) return@LinDoConfirmDialog
                pmRemoveBusy = true
                pmRemoveError = null
                scope.launch {
                    try {
                        if (LinuxDoRepository.removeUserFromPm(summary.id, member.username)) {
                            latestDetail?.let { cur ->
                                onDetailUpdated(
                                    cur.copy(
                                        allowedUsers = cur.allowedUsers.filterNot {
                                            it.username.equals(member.username, ignoreCase = true)
                                        }
                                    )
                                )
                            }
                            pendingRemovePmUser = null
                            readerActionNotice = "已将 @${member.username} 移出私信"
                        } else {
                            pmRemoveError = LinuxDoRepository.lastMutationErrorOr("移除参与者失败")
                        }
                    } catch (cancelled: kotlinx.coroutines.CancellationException) {
                        throw cancelled
                    } catch (error: Exception) {
                        pmRemoveError = error.message ?: "移除参与者失败"
                    } finally {
                        pmRemoveBusy = false
                    }
                }
            }
        )
    }

    if (showPmInviteDialog) {
        TopicPmInviteDialog(
            query = pmInviteQuery,
            onQueryChange = {
                pmInviteQuery = it
                pmInviteError = null
            },
            error = pmInviteError,
            searching = pmInviteSearching,
            busy = pmInviteBusy,
            candidates = pmInviteCandidates,
            onInvite = ::inviteUserToCurrentPm,
            onDismiss = { if (!pmInviteBusy) showPmInviteDialog = false }
        )
    }

    editingPost?.let { target ->
        TrackComposerVerifyGuard()
        val curUser = UserApiKeyAuthManager.currentUser
        val isTargetYours = (curUser != null && curUser.userId > 0 && target.userId == curUser.userId) ||
            (curUser != null && curUser.username.isNotBlank() && target.username.equals(curUser.username, ignoreCase = true))
        val canEditMeta = (target.postNumber == 1) && (detail?.canEditTopic == true || isTargetYours || target.canEdit)
        ComposerSheet(
            action = ComposerAction.EDIT,
            topicDetail = detail,
            topicId = summary.id,
            topicTitle = detail?.title ?: summary.title,
            post = target,
            initialCategoryId = detail?.categoryId ?: summary.categoryId,
            initialTags = detail?.tags ?: summary.tags,
            canEditTopicMeta = canEditMeta,
            exitInterceptor = composerExitInterceptor,
            onDismiss = { editingPost = null },
            onPublished = { result ->
                val updatedPost = result.post
                val updatedTitle = result.title?.takeIf { it.isNotBlank() }
                val updatedCatId = result.updatedCategoryId
                val updatedCatMeta = updatedCatId?.let { LinuxDoRepository.findCategoryById(it) }
                val updatedTags = result.updatedTags
                latestDetail?.let { current ->
                    onDetailUpdated(
                        current.copy(
                            title = updatedTitle ?: current.title,
                            categoryId = updatedCatId ?: current.categoryId,
                            categoryName = updatedCatMeta?.displayName ?: current.categoryName,
                            categoryColorHex = updatedCatMeta?.colorHex ?: current.categoryColorHex,
                            tags = updatedTags ?: current.tags,
                            posts = if (updatedPost != null) {
                                current.posts.map {
                                    if (it.id == target.id) it.copy(cookedHtml = updatedPost.cookedHtml, raw = updatedPost.raw) else it
                                }
                            } else current.posts
                        )
                    )
                }
                if (updatedPost != null) {
                    inlineReplyCache.keys.toList().forEach { parentId ->
                        inlineReplyCache[parentId]?.let { cached ->
                            if (cached.posts.any { it.id == target.id }) {
                                inlineReplyCache[parentId] = cached.copy(
                                    posts = cached.posts.map {
                                        if (it.id == target.id) it.copy(cookedHtml = updatedPost.cookedHtml, raw = updatedPost.raw) else it
                                    }
                                )
                            }
                        }
                    }
                }
                editingPost = null
            }
        )
    }

    if (showReplySheet) {
        val targetFloorNum = replyTargetPostNumber
        val targetPost = remember(targetFloorNum, posts) {
            if (targetFloorNum != null && targetFloorNum > 1) {
                posts.firstOrNull { it.postNumber == targetFloorNum }
            } else {
                posts.firstOrNull { it.postNumber == 1 }
            }
        }
        val effectiveTopicTitle = detail?.title ?: summary.title
        val replyPreview = remember(targetPost?.cookedHtml, targetFloorNum) {
            if (targetFloorNum == null) null else targetPost?.cookedHtml?.let(::inlineReplyPreview)
        }
        val summaryHasRealOp = op.username.isNotBlank() && (op.username != "linuxdo" || op.avatarTemplate.isNotBlank())
        val replyAvatarUrl = if (targetFloorNum != null && targetFloorNum > 1) {
            targetPost?.avatarTemplate
        } else {
            targetPost?.avatarTemplate?.takeIf { it.isNotBlank() }
                ?: detail?.originalPosterAvatarTemplate?.takeIf { it.isNotBlank() }
                ?: op.avatarTemplate.takeIf { it.isNotBlank() }
        }
        val replyAnimatedAvatar = if (targetFloorNum != null && targetFloorNum > 1) {
            targetPost?.animatedAvatar
        } else {
            targetPost?.animatedAvatar
                ?: detail?.originalPosterAnimatedAvatar
                ?: op.animatedAvatar
        }
        val replyDisplayName = if (targetFloorNum != null && targetFloorNum > 1) {
            targetPost?.displayName?.ifBlank { targetPost.username } ?: replyTargetUsername
        } else {
            targetPost?.displayName?.ifBlank { targetPost.username }
                ?: detail?.originalPosterDisplayName?.takeIf { it.isNotBlank() }
                ?: (if (summaryHasRealOp) op.name?.takeIf { it.isNotBlank() } ?: op.username else null)
        }
        val resolvedReplyUsername = if (targetFloorNum != null && targetFloorNum > 1) {
            replyTargetUsername ?: targetPost?.username
        } else {
            targetPost?.username?.takeIf { it.isNotBlank() }
                ?: detail?.originalPosterUsername?.takeIf { it.isNotBlank() }
                ?: (if (summaryHasRealOp) op.username else null)
        }

        TopicReplyComposerSheet(
            topicDetail = detail,
            topicId = summary.id,
            topicTitle = effectiveTopicTitle,
            replyToPostNumber = replyTargetPostNumber,
            replyToUsername = resolvedReplyUsername,
            replyToDisplayName = replyDisplayName,
            replyToAvatarUrl = replyAvatarUrl,
            replyToAnimatedAvatar = replyAnimatedAvatar,
            replyToPreview = replyPreview,
            initialRaw = if (replyCloudDraft != null) "" else replyInitialQuote,
            initialDraft = replyCloudDraft,
            exitInterceptor = composerExitInterceptor,
            onDismiss = { showReplySheet = false },
            onPostCreated = { newPost ->
                showReplySheet = false
                floorJumpState.clearPendingNavigation()
                do_.linux.lindo.core.model.resolveLotteryPostReplyToast(
                    tags = latestDetail?.tags ?: summary.tags,
                    replyCost = latestDetail?.replyCost ?: 0
                )?.let { readerActionNotice = it }
                handleTopicReplyPublished(
                    topicId = summary.id,
                    summary = summary,
                    newPost = newPost,
                    requestedReplyToPostNumber = replyTargetPostNumber,
                    latestDetailProvider = { latestDetail },
                    filterMode = filterMode,
                    cachedAllDetail = cachedAllDetail,
                    inlineReplyCache = inlineReplyCache,
                    jumpState = replyJumpState,
                    scope = scope,
                    onResetFilterToAll = { updatedAll ->
                        filterMode = TopicRepliesFilterMode.ALL
                        filterError = null
                        failedFilterTargetMode = null
                        if (updatedAll != null) {
                            cachedAllDetail = updatedAll
                        }
                    },
                    onDetailUpdated = onDetailUpdated,
                    onRefreshFallback = onRefresh
                )
            }
        )
    }
    }
    }
}

