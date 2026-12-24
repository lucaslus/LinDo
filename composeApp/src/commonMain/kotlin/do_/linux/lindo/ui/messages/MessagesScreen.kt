// @contract
// Owned state:    UI-scoped Compose remember/state (CommunityMessagesScreen, PendingBrowserSessionNotice)
// Inputs/Events:  same package do_.linux.lindo.ui
// Forbidden:      adding business/network policy logic inside UI composables; keep <60KB bytecode per @Composable
// Log tag:        [ui.messages]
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
internal fun CommunityMessagesScreen(
    isAuthorized: Boolean,
    username: String,
    chatUnread: Boolean = false,
    chatUnreadCount: Int = 0,
    globalUnreadCount: Int = 0,
    pmUnreadCount: Int = 0,
    selectedSubTab: MessagesSubTab? = null,
    onSelectSubTab: ((MessagesSubTab) -> Unit)? = null,
    selectedCategoryFilter: NotificationCategoryFilter? = null,
    onSelectCategoryFilter: ((NotificationCategoryFilter) -> Unit)? = null,
    lists: MessageLists = remember(isAuthorized, username) { MessageLists(username.takeIf { isAuthorized }) },
    externalRefreshNonce: Int = 0,
    onRefreshStateChanged: ((loading: Boolean, failed: Boolean) -> Unit)? = null,
    onRequestLogin: () -> Unit,
    onSelectTopicId: (Int, String, Int?, Boolean) -> Unit,
    onSelectMessageTopic: (TopicSummary) -> Unit,
    onInspectUser: (String) -> Unit = {},
    onInspectBadge: (GrantedBadge) -> Unit = {},
    onUnreadCountSynced: (Int) -> Unit = {},
    onManagePrivateMessages: (PrivateMailboxStart?) -> Unit,
    onOpenWebUrl: (String) -> Unit,
    onMarkedAllRead: () -> Unit
) {
    val palette = LocalPalette.current
    val scope = rememberCoroutineScope()
    val netRestoreVer = LocalLinDoNetworkRestoreVersion.current
    var lastHandledNetRestoreVer by remember { mutableIntStateOf(netRestoreVer) }
    val siteVerifyVer = LocalSiteVerificationRestoreVersion.current
    var lastHandledSiteVerifyVer by remember { mutableIntStateOf(siteVerifyVer) }
    var showMarkAllConfirm by remember { mutableStateOf(false) }
    var markingAll by remember { mutableStateOf(false) }
    var markAllError by remember { mutableStateOf<String?>(null) }
    var internalSubTab by remember { mutableStateOf(MessagesSubTab.NOTIFICATIONS) }
    val subTab = selectedSubTab ?: internalSubTab
    fun updateSubTab(target: MessagesSubTab) {
        internalSubTab = target
        onSelectSubTab?.invoke(target)
    }
    var internalCategoryFilter by remember { mutableStateOf(NotificationCategoryFilter.ALL) }
    val categoryFilter = selectedCategoryFilter ?: internalCategoryFilter
    fun updateCategoryFilter(target: NotificationCategoryFilter) {
        internalCategoryFilter = target
        onSelectCategoryFilter?.invoke(target)
    }
    val notifListState = lists.notifications.list
    val pmListState = lists.inbox.list
    var notifications by lists.notifications.items
    var nextNotifPageUrl by lists.notifications.next
    var hasMoreNotifications by lists.notifications.more
    var isLoadingMoreNotifications by remember { mutableStateOf(false) }
    var loadMoreNotifJob by remember { mutableStateOf<kotlinx.coroutines.Job?>(null) }

    val notifStateVer = LinuxDoRepository.notificationsStateVersion
    LaunchedEffect(lists, notifStateVer, isAuthorized) {
        if (!isAuthorized) return@LaunchedEffect
        val cached = LinuxDoRepository.getCachedRecentNotifications(
            username.takeIf { it.isNotBlank() } ?: UserApiKeyAuthManager.currentUser?.username
        )
        if (cached.isNotEmpty() || notifications.isNotEmpty()) {
            notifications = mergeLiveCachedNotifications(notifications, cached)
        }
    }

    var privateMessages by lists.inbox.items
    var pmPage by lists.inbox.page
    var hasMorePm by lists.inbox.hasMore
    var isLoadingMorePm by remember { mutableStateOf(false) }
    var loadMorePmJob by remember { mutableStateOf<kotlinx.coroutines.Job?>(null) }
    var loadMoreNotifError by remember { mutableStateOf(false) }
    var loadMorePmError by remember { mutableStateOf(false) }

    var loadError by remember { mutableStateOf<String?>(null) }
    var reloadToken by remember(lists, subTab) { mutableIntStateOf(0) }
    var lastHandledExternalRefresh by remember { mutableIntStateOf(externalRefreshNonce) }
    var manualRecoveryRequested by remember { mutableStateOf(false) }
    var isLoading by remember { mutableStateOf(false) }
    var hasPendingNewNotifications by remember(lists) { mutableStateOf(false) }
    val triggerRefreshCurrentSubTab: () -> Unit = {
        hasPendingNewNotifications = false
        manualRecoveryRequested = true
        reloadToken++
    }
    LaunchedEffect(externalRefreshNonce, isAuthorized, subTab) {
        if (externalRefreshNonce != lastHandledExternalRefresh && isAuthorized && subTab != MessagesSubTab.CHAT) {
            lastHandledExternalRefresh = externalRefreshNonce
            hasPendingNewNotifications = false
            reloadToken++
        }
    }
    var lastAutoReloadUnread by remember(lists) { mutableIntStateOf(-1) }
    LaunchedEffect(isAuthorized, subTab, globalUnreadCount) {
        if (!isAuthorized || subTab != MessagesSubTab.NOTIFICATIONS) return@LaunchedEffect
        if (globalUnreadCount <= 0 || isLoading || loadError != null || !lists.notifications.loaded) return@LaunchedEffect
        val visibleUnread = notifications.count { !it.read && !it.isPrivateMessage }
        if (globalUnreadCount > visibleUnread && lastAutoReloadUnread != globalUnreadCount) {
            lastAutoReloadUnread = globalUnreadCount
            if (notifListState.isAtStart()) {
                hasPendingNewNotifications = false
                reloadToken++
            } else {
                // User is reading deeper notifications: never yank scroll to 0 or wipe page 2; show floating pill instead.
                hasPendingNewNotifications = true
            }
        } else if (globalUnreadCount <= visibleUnread) {
            hasPendingNewNotifications = false
        }
    }
    LaunchedEffect(isLoading, loadError) {
        onRefreshStateChanged?.invoke(isLoading, loadError != null)
    }
    var filterAutoFetches by remember(categoryFilter, reloadToken) { mutableIntStateOf(0) }

    fun loadMoreNotifications(isManualRetry: Boolean = false) {
        val cursorUrl = nextNotifPageUrl
        if (isLoading || isLoadingMoreNotifications || !hasMoreNotifications || cursorUrl.isNullOrBlank() || !isAuthorized) return
        val retryingAfterError = isManualRetry || loadMoreNotifError
        isLoadingMoreNotifications = true
        loadMoreNotifError = false
        loadMoreNotifJob = scope.launch {
            try {
                if (retryingAfterError) {
                    LinuxDoRepository.prepareForManualRecovery(explicitRetry = isManualRetry)
                }
                val nextPage = LinuxDoRepository.fetchUserNotificationsPage(nextPageUrl = cursorUrl)
                val merged = (notifications + nextPage.items).distinctBy { it.id }
                val addedCount = merged.size - notifications.size
                notifications = merged
                val resolvedNext = nextPage.nextPageUrl?.takeUnless { it == cursorUrl }
                nextNotifPageUrl = resolvedNext
                hasMoreNotifications = !resolvedNext.isNullOrBlank() && addedCount > 0
            } catch (cancelled: kotlinx.coroutines.CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                loadMoreNotifError = true
            } finally {
                isLoadingMoreNotifications = false
            }
        }
    }

    fun loadMorePrivateMessages(isManualRetry: Boolean = false) {
        if (isLoading || isLoadingMorePm || !hasMorePm || !isAuthorized) return
        val retryingAfterError = isManualRetry || loadMorePmError
        isLoadingMorePm = true
        loadMorePmError = false
        loadMorePmJob = scope.launch {
            try {
                if (retryingAfterError) {
                    LinuxDoRepository.prepareForManualRecovery(explicitRetry = isManualRetry)
                }
                val effectiveUsername = username.ifBlank {
                    LinuxDoRepository.fetchCurrentUserProfile()?.username.orEmpty()
                }
                if (effectiveUsername.isBlank()) {
                    hasMorePm = false
                    return@launch
                }
                val nextPage = pmPage + 1
                val nextBatch = LinuxDoRepository.fetchPrivateMessages(effectiveUsername, sent = false, page = nextPage)
                val merged = (privateMessages + nextBatch).distinctBy { it.id }
                val addedCount = merged.size - privateMessages.size
                privateMessages = merged
                pmPage = nextPage
                hasMorePm = nextBatch.size >= 20 && addedCount > 0
            } catch (cancelled: kotlinx.coroutines.CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                loadMorePmError = true
            } finally {
                isLoadingMorePm = false
            }
        }
    }

    LaunchedEffect(lists, isAuthorized, subTab, username, reloadToken) {
        loadMoreNotifJob?.cancel()
        loadMorePmJob?.cancel()
        isLoadingMoreNotifications = false
        isLoadingMorePm = false
        loadMoreNotifError = false
        loadMorePmError = false
        if (!isAuthorized) return@LaunchedEffect
        if (subTab == MessagesSubTab.CHAT) return@LaunchedEffect
        val (fromCrossTab, crossTabStale) = lists.consumeCrossTabEntry(
            isPrivateMessages = subTab == MessagesSubTab.PRIVATE_MESSAGES
        )
        val canResume = when (subTab) {
            MessagesSubTab.NOTIFICATIONS -> lists.notifications.canResumeNotifications(
                globalUnreadCount = globalUnreadCount,
                fromCrossTab = fromCrossTab,
                crossTabStale = crossTabStale
            )
            MessagesSubTab.PRIVATE_MESSAGES -> lists.inbox.canResumeMessages(crossTabStale = crossTabStale) &&
                (!pmListState.isAtStart() || pmUnreadCount <= privateMessages.count { isTopicUnreadInFeed(it) })
            MessagesSubTab.CHAT -> return@LaunchedEffect
        }
        if (!manualRecoveryRequested && reloadToken == 0 && canResume) {
            loadError = null
            return@LaunchedEffect
        }
        val shouldPrepareRecovery = manualRecoveryRequested
        manualRecoveryRequested = false
        hasPendingNewNotifications = false
        isLoading = true
        loadError = null
        try {
            if (shouldPrepareRecovery) {
                LinuxDoRepository.prepareForManualRecovery()
            }
            if (subTab == MessagesSubTab.NOTIFICATIONS) {
                val page = LinuxDoRepository.fetchUserNotificationsPage()
                notifications = page.items
                nextNotifPageUrl = page.nextPageUrl
                hasMoreNotifications = page.hasMore
                lists.notifications.loaded = true
                onUnreadCountSynced(UserApiKeyAuthManager.cachedUnreadNotificationCount)
                if (!notifListState.isAtStart()) {
                    notifListState.requestScrollToItem(0)
                }
            } else if (subTab == MessagesSubTab.PRIVATE_MESSAGES) {
                val effectiveUsername = username.ifBlank {
                    LinuxDoRepository.fetchCurrentUserProfile()?.username.orEmpty()
                }
                if (effectiveUsername.isNotBlank()) {
                    val loadedPm = LinuxDoRepository.fetchPrivateMessages(effectiveUsername, sent = false, page = 0)
                    lists.inbox.loaded = true
                    privateMessages = loadedPm
                    pmPage = 0
                    hasMorePm = loadedPm.size >= 20
                    if (!pmListState.isAtStart()) {
                        pmListState.requestScrollToItem(0)
                    }
                }
            }
        } catch (cancelled: kotlinx.coroutines.CancellationException) {
            throw cancelled
        } catch (error: Exception) {
            loadError = error.message ?: LinDoCommonCopy.LOAD_FAILED.text
        } finally {
            isLoading = false
        }
    }

    LaunchedEffect(netRestoreVer, siteVerifyVer) {
        val activeVerify = siteVerifyVer > 0 && siteVerifyVer != lastHandledSiteVerifyVer
        val passiveRestore = netRestoreVer > 0 && netRestoreVer != lastHandledNetRestoreVer
        if (activeVerify || passiveRestore) {
            lastHandledSiteVerifyVer = siteVerifyVer
            lastHandledNetRestoreVer = netRestoreVer
            if (activeVerify && markAllError.isVerificationRecoverableError()) {
                markAllError = null
            }
            if (isAuthorized) {
                if (!isLoading && loadError != null && (activeVerify || isTransientRecoverableLoadError(loadError))) {
                    manualRecoveryRequested = false
                    reloadToken++
                }
                if (subTab == MessagesSubTab.NOTIFICATIONS && loadMoreNotifError && !isLoadingMoreNotifications) {
                    loadMoreNotifications(isManualRetry = false)
                }
                if (subTab == MessagesSubTab.PRIVATE_MESSAGES && loadMorePmError && !isLoadingMorePm) {
                    loadMorePrivateMessages(isManualRetry = false)
                }
            }
        }
    }

    LaunchedEffect(lists, categoryFilter) {
        if (categoryFilter != lists.filter) {
            lists.filter = categoryFilter
            notifListState.requestScrollToItem(0)
        }
    }

    val filteredNotifications = remember(notifications, categoryFilter) {
        when (categoryFilter) {
            NotificationCategoryFilter.ALL -> notifications
            NotificationCategoryFilter.UNREAD -> notifications.filter { !it.read && !it.isPrivateMessage }
            else -> notifications.filter { DiscourseNotificationKind.fromCode(it.notificationType).category == categoryFilter }
        }
    }

    val activeListState = if (subTab == MessagesSubTab.PRIVATE_MESSAGES) pmListState else notifListState
    val animationsEnabled = LocalLinDoAnimations.current
    var lastHandledReselectNonce by remember(lists) { mutableIntStateOf(lists.reselectNonce) }
    var lastScrollToTopAtMs by remember(lists) { mutableStateOf(0L) }
    LaunchedEffect(lists.reselectNonce) {
        if (lists.reselectNonce != lastHandledReselectNonce) {
            lastHandledReselectNonce = lists.reselectNonce
            if (isAuthorized && !isLoading && subTab != MessagesSubTab.CHAT) {
                if (!activeListState.isAtStart()) {
                    lastScrollToTopAtMs = System.currentTimeMillis()
                    if (animationsEnabled) {
                        runCatching { activeListState.animateScrollToItem(0) }
                    } else {
                        activeListState.scrollToItem(0)
                    }
                } else if (System.currentTimeMillis() - lastScrollToTopAtMs >= 420L) {
                    triggerRefreshCurrentSubTab()
                }
            }
        }
    }

    LaunchedEffect(
        subTab,
        categoryFilter,
        filteredNotifications.isEmpty(),
        hasMoreNotifications,
        isLoading,
        isLoadingMoreNotifications,
        loadMoreNotifError
    ) {
        if (isAuthorized &&
            subTab == MessagesSubTab.NOTIFICATIONS &&
            categoryFilter != NotificationCategoryFilter.ALL &&
            filteredNotifications.isEmpty() && hasMoreNotifications &&
            !isLoading && !isLoadingMoreNotifications && !loadMoreNotifError &&
            filterAutoFetches < 2
        ) {
            filterAutoFetches++
            loadMoreNotifications()
        }
    }

    val messagesFloatingGlass = isAndroidRuntime
    var messagesHeaderHeightPx by remember { mutableIntStateOf(0) }
    val messagesDensity = LocalDensity.current
    val messagesStatusTopInset = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val messagesTopClearance = if (!messagesFloatingGlass) {
        0.dp
    } else if (messagesHeaderHeightPx > 0) {
        with(messagesDensity) { messagesHeaderHeightPx.toDp() }
    } else if (isAuthorized && subTab == MessagesSubTab.NOTIFICATIONS) {
        messagesStatusTopInset + 124.dp
    } else if (isAuthorized) {
        messagesStatusTopInset + 86.dp
    } else {
        messagesStatusTopInset + LinDoTokens.PageHeaderHeight
    }
    @Composable
    fun renderMessagesHeader(inGlassBar: Boolean) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .then(if (inGlassBar) Modifier else Modifier.background(palette.cardSurface))
        ) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(
                        start = LinDoTokens.PageHorizontalPadding,
                        end = LinDoTokens.PageHorizontalPadding,
                        top = 0.dp,
                        bottom = 0.dp
                    )
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(LinDoTokens.PageHeaderHeight),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = LinDoMessagesCopy.MESSAGES_TITLE.text,
                        fontSize = LinDoTokens.Display,
                        fontWeight = FontWeight.Bold,
                        letterSpacing = (-0.4).sp,
                        color = palette.inkPrimary,
                        modifier = Modifier.weight(1f)
                    )

                    when {
                        !isAuthorized -> TextButton(onClick = onRequestLogin) {
                            Text(LinDoCommonCopy.LOGIN.text, color = palette.activeChipText)
                        }
                        subTab == MessagesSubTab.NOTIFICATIONS -> LinDoNotificationActions(
                            canMarkAll = (notifications.any { !it.read } || globalUnreadCount > 0) && !markingAll,
                            enabled = !isLoading && !markingAll,
                            isRefreshing = isLoading,
                            failed = loadError != null,
                            onMarkAll = { showMarkAllConfirm = true },
                            onRefresh = triggerRefreshCurrentSubTab
                        )
                        else -> PrivateMessageActions(
                            onWrite = { onManagePrivateMessages(PrivateMailboxStart(username, mode = PrivateMessagesViewMode.COMPOSER)) },
                            manageEnabled = !isLoading && !isLoadingMorePm,
                            onManage = {
                                val canReuse = loadError == null && username.isNotBlank() && lists.inbox.loaded
                                onManagePrivateMessages(PrivateMailboxStart(
                                    owner = username, inbox = privateMessages.takeIf { canReuse },
                                    page = pmPage, hasMore = hasMorePm,
                                    onMoved = { message, archived ->
                                        val others = privateMessages.filterNot { it.id == message.id }
                                        privateMessages = if (archived) others else (others + message).sortedByDescending { it.lastPostedAtIso }
                                    }
                                ))
                            }
                        )
                    }
                }
                if (isAuthorized) {
                    val subTabs = MessagesSubTab.entries
                    val resolvedChatBadgeCount = when {
                        chatUnreadCount > 0 -> chatUnreadCount
                        chatUnread -> 1
                        else -> 0
                    }
                    LinDoSectionTabs(
                        labels = subTabs.map { it.labelCopy.text },
                        selectedIndex = subTabs.indexOf(subTab),
                        unreadCounts = subTabs.map {
                            when (it) {
                                MessagesSubTab.NOTIFICATIONS -> globalUnreadCount
                                MessagesSubTab.PRIVATE_MESSAGES -> pmUnreadCount
                                MessagesSubTab.CHAT -> resolvedChatBadgeCount
                            }
                        }
                    ) { idx ->
                        val target = subTabs.getOrElse(idx) { MessagesSubTab.NOTIFICATIONS }
                        if (target == MessagesSubTab.CHAT) {
                            onOpenWebUrl("https://linux.do/chat")
                        } else {
                            updateSubTab(target)
                        }
                    }
                }
            }

            if (subTab == MessagesSubTab.NOTIFICATIONS && isAuthorized) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .then(if (inGlassBar) Modifier else Modifier.background(palette.cardSurface))
                        .horizontalScroll(lists.filters)
                        .padding(horizontal = 12.dp)
                        .selectableGroup(),
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    NotificationCategoryFilter.entries.forEach { filter ->
                        GoogleM3FilterPill(
                            label = filter.labelCopy.text,
                            dotColor = null,
                            selected = categoryFilter == filter,
                            modifier = Modifier.widthIn(min = 48.dp).testTag("messages_filter_pill_${filter.name.lowercase()}")
                        ) {
                            updateCategoryFilter(filter)
                        }
                    }
                }
            }
            HorizontalDivider(
                thickness = 0.5.dp,
                color = if (inGlassBar) {
                    palette.hairline.copy(alpha = if (palette.isDark) 0.78f else 0.85f)
                } else {
                    palette.hairline
                }
            )
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(if (messagesFloatingGlass) palette.cardSurface else palette.canvas)
            .then(if (messagesFloatingGlass) Modifier else Modifier.windowInsetsPadding(WindowInsets.statusBars))
    ) {
    Column(
        modifier = Modifier.fillMaxSize()
    ) {
        if (!messagesFloatingGlass) {
            renderMessagesHeader(inGlassBar = false)
        }

        if (!isAuthorized) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(palette.cardSurface)
                    .padding(top = messagesTopClearance),
                contentAlignment = Alignment.Center
            ) {
                LinDoStatusNotice(
                    message = LinDoAuthCopy.GUEST_MESSAGES_NOTICE.text,
                    icon = LinDoIcons.FaLock,
                    iconSize = 19.dp,
                    actionLabel = LinDoCommonCopy.GO_LOGIN.text,
                    emphasizeAction = true,
                    onAction = onRequestLogin
                )
            }
        } else if (subTab == MessagesSubTab.PRIVATE_MESSAGES) {
            // Freeze the rows and branch conditions before creating the lazy item provider.
            // A refresh can start between composition and measure while the old list is still mounted.
            val rows = privateMessages
            val error = loadError
            if (isLoading && rows.isEmpty()) {
                Box(Modifier.fillMaxSize().padding(top = messagesTopClearance)) {
                    LinearShimmerTopicSkeletonList()
                }
            } else {
                MessagesPullRefreshBox(
                    listState = pmListState,
                    isEmpty = rows.isEmpty(),
                    isRefreshing = isLoading,
                    topClearance = messagesTopClearance,
                    floatingGlassHeader = messagesFloatingGlass,
                    onRefresh = triggerRefreshCurrentSubTab
                ) {
                LazyColumn(
                    state = pmListState,
                    modifier = Modifier
                        .fillMaxSize()
                        .background(palette.cardSurface),
                    contentPadding = PaddingValues(top = messagesTopClearance + 2.dp, bottom = 128.dp)
                ) {
                    if (error != null && rows.isEmpty()) {
                        item(key = "pm_error") {
                            Box(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 16.dp, vertical = 24.dp),
                                contentAlignment = Alignment.Center
                            ) {
                                LinDoStatePanel(
                                    state = LinDoMascotState.NetworkError,
                                    detail = error,
                                    onRetry = {
                                        manualRecoveryRequested = true
                                        reloadToken++
                                    }
                                )
                            }
                        }
                    } else if (rows.isEmpty()) {
                        item(key = "pm_empty") {
                            Box(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(vertical = 48.dp),
                                contentAlignment = Alignment.Center
                            ) {
                                LinDoEmptyState(message = LinDoMessagesCopy.EMPTY_PRIVATE_MESSAGES.text, showMascot = true)
                            }
                        }
                    } else {
                        itemsIndexed(rows, key = { _, m -> m.id }, contentType = { _, _ -> "topic" }) { idx, msg ->
                            PrivateMessageRow(message = msg, owner = username, onOpen = { onSelectMessageTopic(msg) })
                            if (idx < rows.lastIndex) {
                                HorizontalDivider(
                                    modifier = Modifier.padding(horizontal = 14.dp),
                                    thickness = 0.5.dp,
                                    color = palette.hairline
                                )
                            }
                        }
                        item(key = "pm_end_footer") {
                            LinearPulseLoadingFooter(
                                isLoadingMore = isLoadingMorePm,
                                hasMore = hasMorePm,
                                loadedCount = rows.size,
                                isError = loadMorePmError,
                                onLoadMore = { loadMorePrivateMessages(isManualRetry = loadMorePmError) }
                            )
                        }
                    }
                }
                }
            }
        } else {
            // Keep the skeleton outside LazyColumn. Its previous provider must not drop
            // all intervals when the loading flag flips before the next composition.
            val error = loadError
            val total = notifications.size
            val more = hasMoreNotifications
            if (isLoading && filteredNotifications.isEmpty()) {
                Box(Modifier.fillMaxSize().padding(top = messagesTopClearance)) {
                    LinearShimmerTopicSkeletonList()
                }
            } else {
                MessagesPullRefreshBox(
                    listState = notifListState,
                    isEmpty = filteredNotifications.isEmpty(),
                    isRefreshing = isLoading,
                    topClearance = messagesTopClearance,
                    floatingGlassHeader = messagesFloatingGlass,
                    onRefresh = triggerRefreshCurrentSubTab,
                    showPendingNewPill = hasPendingNewNotifications && !notifListState.isAtStart(),
                    onClickPendingNewPill = triggerRefreshCurrentSubTab
                ) {
                LazyColumn(
                    state = notifListState,
                    modifier = Modifier
                        .fillMaxSize()
                        .background(palette.cardSurface),
                    contentPadding = PaddingValues(top = messagesTopClearance + 2.dp, bottom = 128.dp)
                ) {
                    if (error != null && total > 0) {
                        item(key = "notif_refresh_error") {
                            LinDoLoadFailure(error) {
                                manualRecoveryRequested = true
                                reloadToken++
                            }
                        }
                    }
                    if (error != null && total == 0) {
                        item(key = "notif_error") {
                            Box(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 16.dp, vertical = 32.dp),
                                contentAlignment = Alignment.Center
                            ) {
                                LinDoStatePanel(
                                    state = LinDoMascotState.NetworkError,
                                    detail = error,
                                    onRetry = {
                                        manualRecoveryRequested = true
                                        reloadToken++
                                    }
                                )
                            }
                        }
                    } else if (filteredNotifications.isEmpty()) {
                        if (categoryFilter != NotificationCategoryFilter.ALL && more) {
                            item(key = "notif_filter_load_more") {
                                Column(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(vertical = 44.dp),
                                    horizontalAlignment = Alignment.CenterHorizontally
                                ) {
                                    if (isLoadingMoreNotifications || (filterAutoFetches < 2 && !loadMoreNotifError)) {
                                        LinDoLoadingIndicator(label = LinDoMessagesCopy.FILTERING_EARLIER_NOTIFICATIONS.text)
                                    } else {
                                        LinDoEmptyState(message = LinDoMessagesCopy.NO_MATCHING_LOADED_NOTIFICATIONS.text)
                                        Spacer(modifier = Modifier.height(10.dp))
                                        TextButton(onClick = { loadMoreNotifications(isManualRetry = loadMoreNotifError) }) {
                                            Text(
                                                text = if (loadMoreNotifError) {
                                                    LinDoCommonCopy.LOAD_FAILED_TAP_RETRY.text
                                                } else {
                                                    LinDoMessagesCopy.LOAD_EARLIER_NOTIFICATIONS.text
                                                },
                                                color = palette.activeChipText,
                                                fontSize = 13.5.sp,
                                                fontWeight = FontWeight.SemiBold
                                            )
                                        }
                                    }
                                }
                            }
                        } else {
                            item(key = "notif_empty") {
                                Box(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(vertical = 56.dp),
                                    contentAlignment = Alignment.Center
                                ) {
                                    LinDoEmptyState(message = LinDoMessagesCopy.EMPTY_NOTIFICATIONS.text, showMascot = true)
                                }
                            }
                        }
                    } else {
                        itemsIndexed(filteredNotifications, key = { _, item -> item.id }, contentType = { _, _ -> "notification" }) { _, item ->
                            val actor = item.actorUsername
                            LinDoNotificationRow(
                                item = item,
                                onInspectUser = onInspectUser,
                                onClick = {
                                    if (!item.read) {
                                        val updated = notifications.map {
                                            if (it.id == item.id) it.copy(read = true) else it
                                        }
                                        notifications = updated
                                        LinuxDoRepository.acknowledgeNotificationRead(item.id)
                                        onUnreadCountSynced(
                                            UserApiKeyAuthManager.cachedUnreadNotificationCount.coerceAtLeast(0)
                                        )
                                    }
                                    val kind = DiscourseNotificationKind.fromCode(item.notificationType)
                                    when {
                                        item.topicId > 0 -> {
                                            val focusFooter = kind.focusesPostFooterOnJump && item.badgeId <= 0
                                            onSelectTopicId(
                                                item.topicId,
                                                item.title,
                                                item.postNumber?.takeIf { it > 0 } ?: if (focusFooter) 1 else null,
                                                focusFooter
                                            )
                                        }
                                        item.badgeId > 0 -> onInspectBadge(
                                            GrantedBadge(
                                                id = item.badgeId,
                                                name = item.badgeName.ifBlank { item.title },
                                                description = LinDoMessagesCopy.GRANTED_BADGE_FALLBACK_DESC.text
                                            )
                                        )
                                        kind.isChat -> {
                                            val url = if (item.chatChannelId > 0) {
                                                "https://linux.do/chat/c/-/${item.chatChannelId}"
                                            } else {
                                                "https://linux.do/chat"
                                            }
                                            onOpenWebUrl(url)
                                        }
                                        kind.routesToPrivateMessages(item.topicId) -> {
                                            onManagePrivateMessages(null)
                                        }
                                        actor != null -> onInspectUser(actor)
                                    }
                                }
                            )
                        }
                        item(key = "notifications_end_footer") {
                            if (categoryFilter != NotificationCategoryFilter.ALL && more && filteredNotifications.size < 10) {
                                Box(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(vertical = 14.dp),
                                    contentAlignment = Alignment.Center
                                ) {
                                    if (isLoadingMoreNotifications) {
                                        LinDoLoadingIndicator(label = LinDoCommonCopy.LOADING.text)
                                    } else {
                                        TextButton(onClick = { loadMoreNotifications(isManualRetry = loadMoreNotifError) }) {
                                            Text(
                                                text = if (loadMoreNotifError) {
                                                    LinDoCommonCopy.LOAD_FAILED_TAP_RETRY.text
                                                } else {
                                                    LinDoMessagesCopy.LOAD_EARLIER_NOTIFICATIONS.text
                                                },
                                                color = palette.activeChipText,
                                                fontSize = 13.5.sp,
                                                fontWeight = FontWeight.SemiBold
                                            )
                                        }
                                    }
                                }
                            } else {
                                LinearPulseLoadingFooter(
                                    isLoadingMore = isLoadingMoreNotifications,
                                    hasMore = more,
                                    loadedCount = total,
                                    isError = loadMoreNotifError,
                                    onLoadMore = { loadMoreNotifications(isManualRetry = loadMoreNotifError) }
                                )
                            }
                        }
                    }
                }
                }
            }
        }
    }
    if (messagesFloatingGlass) {
        Column(
            modifier = Modifier
                .align(Alignment.TopCenter)
                .fillMaxWidth()
                .onSizeChanged { messagesHeaderHeightPx = it.height }
                .frostedTopBarGlass(palette)
                .windowInsetsPadding(WindowInsets.statusBars)
        ) {
            renderMessagesHeader(inGlassBar = true)
        }
    }
    }
    if (showMarkAllConfirm) LinDoConfirmDialog(
        title = LinDoMessagesCopy.CONFIRM_MARK_ALL_READ_TITLE.text,
        confirmLabel = LinDoMessagesCopy.MARK_AS_READ_ACTION.text,
        busy = markingAll,
        error = markAllError,
        onDismiss = { showMarkAllConfirm = false; markAllError = null }, onConfirm = {
            if (!markingAll) {
                markingAll = true
                markAllError = null
                scope.launch {
                    try {
                        val ok = LinuxDoRepository.markNotificationsRead()
                        if (ok) {
                            showMarkAllConfirm = false
                            notifications = notifications.map { it.copy(read = true) }
                            onMarkedAllRead()
                        } else {
                            markAllError = LinuxDoRepository.lastMutationErrorOr(LinDoMessagesCopy.MARK_READ_FAILED.text)
                        }
                    } catch (cancelled: kotlinx.coroutines.CancellationException) { throw cancelled }
                    catch (error: Exception) { markAllError = error.message ?: LinDoMessagesCopy.MARK_READ_FAILED.text }
                    finally { markingAll = false }
                }
            }
        })

}

internal fun formatReadDuration(seconds: Int): String {
    if (seconds <= 0) return LinDoCommonCopy.ZERO_MINUTES.text
    val hours = seconds / 3600
    val mins = (seconds % 3600) / 60
    return when {
        hours >= 24 -> LinDoCommonCopy.DURATION_DAYS_HOURS.format(hours / 24, hours % 24)
        hours > 0 -> LinDoCommonCopy.DURATION_HOURS_MINUTES.format(hours, mins)
        else -> LinDoCommonCopy.DURATION_MINUTES.format(mins.coerceAtLeast(1))
    }

}

@Composable
internal fun PendingBrowserSessionNotice(onOpenAccounts: () -> Unit) {
    val checking by LinuxDoRepository.sessionReseedGuard.checking.collectAsState()
    if (!checking) return
    val authTick by UserApiKeyAuthManager.authStateTick.collectAsState()
    if (!remember(authTick) { LinuxDoRepository.isBrowserSessionPending() }) return
    val palette = LocalPalette.current
    Text(
        text = if (LinuxDoRepository.hasAccountMismatch()) "登录账号不一致 · 管理账号"
            else "登录状态待确认 · 管理账号",
        color = palette.activeChipText,
        fontSize = 14.sp,
        modifier = Modifier.fillMaxWidth()
            .background(palette.activeChipBg, RoundedCornerShape(12.dp))
            .clickable(role = Role.Button, onClick = onOpenAccounts)
            .padding(horizontal = 14.dp, vertical = 12.dp)
    )
    Spacer(Modifier.height(12.dp))
}

