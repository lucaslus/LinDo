// @contract
// Owned state:    UI-scoped Compose remember/state (LinDoOverlayState, LinDoFeedAndReaderState)
// Inputs/Events:  same package do_.linux.lindo.ui
// Forbidden:      adding business/network policy logic inside UI composables; keep <60KB bytecode per @Composable
// Log tag:        [ui.root_states]
// Targeted test:  scripts/fast-verify.sh --compose-only

package do_.linux.lindo.ui.state

import do_.linux.lindo.ui.*
import do_.linux.lindo.ui.navigation.*
import do_.linux.lindo.core.links.NativeFeature
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import do_.linux.lindo.core.copy.*
import do_.linux.lindo.core.model.GrantedBadge
import do_.linux.lindo.core.model.PendingFeedSnapshot
import do_.linux.lindo.core.model.TopicDetailModel
import do_.linux.lindo.core.model.TopicSummary
import do_.linux.lindo.core.discourse.CloudDraftItem
import do_.linux.lindo.core.compose.*
import do_.linux.lindo.core.site.LinuxDoSiteRules
import lindo.composeapp.generated.resources.*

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
    var activeProfileSettingsGroup by mutableStateOf<String?>(null)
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
        activeProfileSettingsGroup = null
        showAuthSheet = false
        guestLoginPrompt = null
        showCreateTopicSheet = false
        pendingNewTopicDraft = null
        pendingReplyDraft = null
        pendingEditDraft = null
        inspectedUsername = null
        inspectedBadge = null
        qrLoginSheetMode = null
        qrLoginDeepLinkToken = null
        showGlobalSearchSheet = false
        returnToGlobalSearchAfterInspect = false
        showLogoutConfirm = false
        feature = null
        windowOtp = null
        pendingExternalLink = null
        blockedExternalLinkNotice = null
    }

    fun hasOpenOverlay(hasCommunityPage: Boolean): Boolean =
        activeWebLoginUrl != null ||
            showSiteVerifySheet ||
            showAuthSheet ||
            inspectedBadge != null ||
            inspectedUsername != null ||
            showAppIconPage ||
            activeProfileSettingsGroup != null ||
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
            activeProfileSettingsGroup != null ||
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

