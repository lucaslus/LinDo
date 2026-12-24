// @contract
// Owned state:    UI-scoped Compose remember/state (LinDoOverlayState, LinDoFeedAndReaderState)
// Inputs/Events:  same package do_.linux.lindo.ui
// Forbidden:      adding business/network policy logic inside UI composables; keep <60KB bytecode per @Composable
// Log tag:        [ui.root_states]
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

@androidx.compose.runtime.Stable
internal class LinDoOverlayState {
    var pendingReplyDraft by mutableStateOf<CloudDraftItem?>(null)
    var pendingNewTopicDraft by mutableStateOf<CloudDraftItem?>(null)
    var pendingEditDraft by mutableStateOf<CloudDraftItem?>(null)
    var inspectedBadge by mutableStateOf<GrantedBadge?>(null)
    var inspectedUsername by mutableStateOf<String?>(null)
    var showBadgesCenterSheet by mutableStateOf(false)
    var badgesCenterUsername by mutableStateOf<String?>(null)
    var showAppIconPage by mutableStateOf(false)
    var showAuthSheet by mutableStateOf(false)
    var qrLoginSheetMode by mutableStateOf<QrLoginMode?>(null)
    var qrLoginDeepLinkToken by mutableStateOf<String?>(null)
    var authStatusHint by mutableStateOf<String?>(null)
    var showSiteVerifySheet by mutableStateOf(false)
    var siteVerifyFromReadingSyncPill by mutableStateOf(false)
    var lastSiteVerifiedAtMs by mutableStateOf<Long?>(null)
    var verificationFeedbackNotice by mutableStateOf<String?>(null)
    var delayedVerifyPill by mutableStateOf(false)
    var showGlobalSearchSheet by mutableStateOf(false)
    var returnToGlobalSearchAfterInspect by mutableStateOf(false)
    var showCreateTopicSheet by mutableStateOf(false)
    var showNotificationsSheet by mutableStateOf(false)
    var showActivitiesSheet by mutableStateOf(false)
    var showMyTopicsSheet by mutableStateOf(false)
    var activitiesInitialTab by mutableStateOf(UserActionFilterTab.ALL)
    var showBookmarksSheet by mutableStateOf(false)
    var showPinnedTopicsSheet by mutableStateOf(false)
    var showReadHistorySheet by mutableStateOf(false)
    var showCloudDraftsSheet by mutableStateOf(false)
    var pmStart by mutableStateOf<PrivateMailboxStart?>(null)
    var showPrivateMessagesSheet by mutableStateOf(false)
    var pmInitialRecipient by mutableStateOf<String?>(null)
    var pmInitialDraft by mutableStateOf<CloudDraftItem?>(null)
    var showFollowSheet by mutableStateOf(false)
    var showAboutSheet by mutableStateOf(false)
    var showDebugDiagnosticsSheet by mutableStateOf(false)
    var showLogoutConfirm by mutableStateOf(false)
    var feature by mutableStateOf<NativeFeature?>(null)
    var guestLoginPrompt by mutableStateOf<GuestLoginPrompt?>(null)
    var activeWebLoginUrl by mutableStateOf<String?>(null)
    var editProfileRequest by mutableStateOf<EditProfileRequest?>(null)
    val showEditProfileSheet: Boolean get() = editProfileRequest != null
    var showAccountPreferencesSheet by mutableStateOf(false)
    var pendingVerifyTargetUrl by mutableStateOf("https://linux.do/challenge#lindo-verify")
    var embeddedPageGeneration by mutableStateOf(0L)
    var networkOpenedPageGeneration by mutableStateOf<Long?>(null)
    var openingVerifyModal by mutableStateOf(false)
    var windowOtp by mutableStateOf<String?>(null)
    var showCloseAllTabsConfirm by mutableStateOf(false)
    var pendingExternalLink by mutableStateOf<LinuxDoSiteRules.ExternalUrlAssessment?>(null)
    var blockedExternalLinkNotice by mutableStateOf<String?>(null)

    fun resetCommunityOverlays() {
        editProfileRequest = null
        showAccountPreferencesSheet = false
    }

    fun resetSessionOverlays() {
        showAccountPreferencesSheet = false
        editProfileRequest = null
        showPrivateMessagesSheet = false
        pmStart = null
        pmInitialRecipient = null
        pmInitialDraft = null
        showBookmarksSheet = false
        showPinnedTopicsSheet = false
        showCloudDraftsSheet = false
        showMyTopicsSheet = false
        showActivitiesSheet = false
        showNotificationsSheet = false
        showReadHistorySheet = false
        showFollowSheet = false
        showBadgesCenterSheet = false
        badgesCenterUsername = null
        showAuthSheet = false
        guestLoginPrompt = null
        showCreateTopicSheet = false
        pendingNewTopicDraft = null
        pendingReplyDraft = null
        pendingEditDraft = null
        inspectedUsername = null
        inspectedBadge = null
    }

    fun hasOpenOverlay(hasCommunityPage: Boolean): Boolean =
        activeWebLoginUrl != null ||
            showSiteVerifySheet ||
            showAuthSheet ||
            inspectedBadge != null ||
            inspectedUsername != null ||
            showAppIconPage ||
            pendingEditDraft != null ||
            showLogoutConfirm ||
            showBadgesCenterSheet ||
            showGlobalSearchSheet ||
            showCreateTopicSheet ||
            showNotificationsSheet ||
            showMyTopicsSheet ||
            showActivitiesSheet ||
            showBookmarksSheet ||
            showPinnedTopicsSheet ||
            showReadHistorySheet ||
            showCloudDraftsSheet ||
            showPrivateMessagesSheet ||
            hasCommunityPage ||
            showEditProfileSheet ||
            showFollowSheet ||
            showAccountPreferencesSheet ||
            showDebugDiagnosticsSheet ||
            showAboutSheet

    fun hasBlockingModalForSplitShortcut(hasCommunityPage: Boolean): Boolean =
        showGlobalSearchSheet ||
            showCreateTopicSheet ||
            showAuthSheet ||
            qrLoginSheetMode != null ||
            showSiteVerifySheet ||
            showNotificationsSheet ||
            showMyTopicsSheet ||
            showActivitiesSheet ||
            showBookmarksSheet ||
            showPinnedTopicsSheet ||
            showReadHistorySheet ||
            showCloudDraftsSheet ||
            showPrivateMessagesSheet ||
            hasCommunityPage ||
            showEditProfileSheet ||
            showFollowSheet ||
            showAccountPreferencesSheet ||
            showAboutSheet ||
            showDebugDiagnosticsSheet ||
            showBadgesCenterSheet ||
            showAppIconPage ||
            showLogoutConfirm ||
            inspectedBadge != null ||
            inspectedUsername != null ||
            guestLoginPrompt != null ||
            activeWebLoginUrl != null
}

@androidx.compose.runtime.Stable
internal class LinDoFeedAndReaderState(
    initialWideSplitEnabled: Boolean,
    initialAuthorized: Boolean
) {
    var wideSplitEnabled by mutableStateOf(initialWideSplitEnabled)
    var windowSupportsWide by mutableStateOf(false)
    var currentTab by mutableStateOf(MainTab.HOME)
    var selectedCategoryId by mutableStateOf<Int?>(null)
    var selectedTag by mutableStateOf<String?>(null)
    var currentSort by mutableStateOf(
        feedSortFilterFromPrefKey(CommunityCustomization.preferences.defaultFeedSort, initialAuthorized)
    )
    var latestSubFilter by mutableStateOf(LatestFeedSubFilter.ACTIVITY)
    var loadedLatestOrder by mutableStateOf<String?>(null)
    var currentTopPeriod by mutableStateOf(TopPeriodFilter.DAILY)
    var customTopRangeConfig by mutableStateOf<CustomTopRangeConfig?>(null)
    var searchQuery by mutableStateOf("")
    var pendingFeedSnapshot by mutableStateOf(PendingFeedSnapshot())
    var currentPage by mutableStateOf(0)
    var hasMoreTopics by mutableStateOf(true)
    var isLoadingTopics by mutableStateOf(initialAuthorized)
    var isLoadingMoreTopics by mutableStateOf(false)
    var loadMoreError by mutableStateOf(false)
    var loadMoreErrorMessage by mutableStateOf(LinDoCommonCopy.NETWORK_ERROR.text)
    var loadMoreErrorIsChallenge429 by mutableStateOf(false)
    var feedError by mutableStateOf<String?>(null)
    var feedErrorIsChallenge429 by mutableStateOf(false)
    var refreshUpToDateNotice by mutableStateOf(false)
    var loadTopicsJob by mutableStateOf<kotlinx.coroutines.Job?>(null)
    var loadMoreJob by mutableStateOf<kotlinx.coroutines.Job?>(null)
    var detailLoadJob by mutableStateOf<kotlinx.coroutines.Job?>(null)
    var feedGeneration by mutableIntStateOf(0)
    var activeTopicSummary by mutableStateOf<TopicSummary?>(null)
    var activeTopicDetail by mutableStateOf<TopicDetailModel?>(null)
    var activeTargetPostNumber by mutableStateOf<Int?>(null)
    var activeResumedFromHistory by mutableStateOf(false)
    var activeTargetFocusFooter by mutableStateOf(false)
    var targetFloorJumpNonce by mutableIntStateOf(0)
    var isLoadingDetail by mutableStateOf(false)
    var mobileShowingDetail by mutableStateOf(false)
    var mobileDetailReturnSheet by mutableStateOf<MobileDetailReturnSheet?>(null)
    var returnOriginTab by mutableStateOf<MainTab?>(null)
    var messagesSubTab by mutableStateOf(MessagesSubTab.NOTIFICATIONS)
    var messagesCategoryFilter by mutableStateOf(NotificationCategoryFilter.ALL)
    var messagesExternalRefreshNonce by mutableIntStateOf(0)
    var isLoadingMessagesScreen by mutableStateOf(false)
    var messagesScreenFailed by mutableStateOf(false)
    var discoverHotTopics by mutableStateOf<List<TopicSummary>>(emptyList())
    var isLoadingDiscoverHot by mutableStateOf(false)
}

