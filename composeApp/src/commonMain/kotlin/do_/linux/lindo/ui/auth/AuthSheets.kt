// @contract
// Owned state:    UI-scoped Compose remember/state (UserApiKeyAuthSheet, SiteVerificationSheet, GuestLoginGuideSheet, GoogleWelcomeLoginScreen, composers)
// Inputs/Events:  same package do_.linux.lindo.ui
// Forbidden:      adding business/network policy logic inside UI composables; keep <60KB bytecode per @Composable
// Log tag:        [ui.auth_sheets]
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
 * 所有平台共用的账号登录与切换页面。
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun UserApiKeyAuthSheet(
    isAuthorized: Boolean,
    currentUser: AuthenticatedUserProfile?,
    authStatusHint: String? = null,
    onRequestGuestLogin: () -> Unit,
    onPrimaryWebLogin: () -> Unit,
    onBrowserOneClickAuth: () -> Unit,
    onAddAccount: () -> Unit,
    onSelectAccount: (String) -> Unit,
    onLogout: () -> Unit,
    onDismiss: () -> Unit,
    onScanQrLogin: (() -> Unit)? = null,
    onGenerateQrLogin: (() -> Unit)? = null
) {
    var managing by remember { mutableStateOf(false) }
    var adding by remember { mutableStateOf(false) }
    val accounts = SavedAccounts.accounts
    val back = { if (adding) adding = false else if (managing) managing = false else onDismiss() }
    LinDoFullScreenPage(onBack = back, containerColor = LocalPalette.current.cardSurface) {
        LinDoPageTopBar(
            title = if (adding) "添加账号" else LinDoAuthCopy.ACCOUNT_SESSION_TITLE.text,
            onBack = back,
            trailingContent = {
                if (!adding && accounts.isNotEmpty()) TextButton(onClick = { managing = !managing }) {
                    Text(if (managing) "完成" else "管理", color = LocalPalette.current.inkSecondary)
                }
            }
        )
        HorizontalDivider(thickness = 0.5.dp, color = LocalPalette.current.hairline)
        if (adding || (accounts.isEmpty() && !isAuthorized)) {
            LinDoWelcomeScreen(isDark = LocalPalette.current.isDark,
                onPrimaryWebLogin = if (adding) onAddAccount else onPrimaryWebLogin,
                onBrowserOneClickAuth = onBrowserOneClickAuth, onScanQrLogin = onScanQrLogin,
                onToggleDark = {}, showHeader = false, statusMessage = authStatusHint)
        } else {
            AccountSessionContent(if (isAuthorized) currentUser else null, authStatusHint,
                onPrimaryWebLogin, onBrowserOneClickAuth, onLogout,
                accounts = accounts, managing = managing, onAddAccount = {
                    if (isAuthorized) {
                        managing = false
                        adding = true
                    } else {
                        onRequestGuestLogin()
                    }
                },
                onSelectAccount = { name ->
                    if (accounts.any { it.profile.username.equals(name, true) && it.needsLogin }) {
                        if (isAuthorized) {
                            managing = false
                            adding = true
                        } else {
                            onRequestGuestLogin()
                        }
                    } else {
                        onSelectAccount(name)
                    }
                }, onRemoveAccount = SavedAccounts::forget,
                onScanQrLogin = onScanQrLogin,
                onGenerateQrLogin = onGenerateQrLogin)
        }
    }
}

/**
 * 所有平台共用的站点验证入口，平台适配器负责网页承载与结果接续。
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun SiteVerificationSheet(
    restoreVersionProvider: () -> Int,
    onOpenBrowserVerify: () -> Unit,
    onRetryVerified: (Int) -> Unit,
    onDismiss: () -> Unit,
    onCloseQuietly: () -> Unit = onDismiss
) {
    val getRestoreVersion by rememberUpdatedState(restoreVersionProvider)
    val verified by rememberUpdatedState(onRetryVerified)
    val dismiss by rememberUpdatedState(onDismiss)
    val closeQuietly by rememberUpdatedState(onCloseQuietly)
    val openWeb by rememberUpdatedState(onOpenBrowserVerify)
    LaunchedEffect(Unit) {
        PlatformSessionRecovery.verificationMessage = null
        val versionBeforeVerify = getRestoreVersion()
        val retryBeforeVerify = PlatformSessionRecovery.manualRetryVersion
        try {
            val handler = PlatformSessionRecovery.verifySession
            if (handler == null) openWeb()
            else if (handler()) verified(versionBeforeVerify)
            // C5: When OriginReachedWithoutChallenge already bumped manualRetryVersion, STILL close
            // `overlays.showSiteVerifySheet` via `closeQuietly()` (without re-arming the pill or
            // setting an error notice) so the sheet state NEVER sticks at `true`!
            else if (retryBeforeVerify == PlatformSessionRecovery.manualRetryVersion) dismiss()
            else closeQuietly()
        } catch (cancelled: kotlinx.coroutines.CancellationException) { throw cancelled }
        catch (_: Exception) {
            if (retryBeforeVerify == PlatformSessionRecovery.manualRetryVersion) {
                PlatformSessionRecovery.verificationMessage = "连接未完成，请重试"
                dismiss()
            } else {
                closeQuietly()
            }
        }
    }
}

/** 游客的登录方式选择。用户选定方式前保留当前浏览位置。 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun GuestLoginGuideSheet(
    prompt: GuestLoginPrompt,
    onPrimaryWebLogin: () -> Unit,
    onBrowserOneClickAuth: () -> Unit,
    onDismiss: () -> Unit,
    onScanQrLogin: (() -> Unit)? = null,
    onOpenSavedAccounts: (() -> Unit)? = null
) {
    val palette = LocalPalette.current
    if (LocalIsWebModalActive.current) return
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = palette.cardSurface,
        contentColor = palette.inkPrimary
    ) {
        LinDoScaledPopupContent {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .windowInsetsPadding(WindowInsets.navigationBars)
                    .padding(horizontal = 24.dp)
                    .padding(top = 4.dp, bottom = 20.dp),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                LinDoGlassAppIcon(tileSize = 52.dp)

                Spacer(modifier = Modifier.height(14.dp))

                Text(
                    text = prompt.title,
                    fontSize = 18.5.sp,
                    fontWeight = FontWeight.Bold,
                    letterSpacing = if (palette.isDark) 0.08.sp else 0.sp,
                    color = palette.inkPrimary,
                    textAlign = TextAlign.Center
                )

                Spacer(modifier = Modifier.height(6.dp))

                Text(
                    text = prompt.subtitle,
                    fontSize = 13.2.sp,
                    lineHeight = 19.sp,
                    color = palette.inkSecondary,
                    textAlign = TextAlign.Center
                )

                Spacer(modifier = Modifier.height(22.dp))

                LinDoPrimaryButton(
                    label = LinDoAuthCopy.IN_APP_WEB_LOGIN.text,
                    onClick = onPrimaryWebLogin
                )

                Spacer(modifier = Modifier.height(10.dp))

                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(46.dp)
                        .clip(RoundedCornerShape(12.dp))
                        .background(palette.subtleSurface)
                        .clickable(onClick = onBrowserOneClickAuth)
                        .padding(horizontal = 20.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.Center
                ) {
                    Icon(
                        imageVector = LinDoIcons.Globe,
                        contentDescription = null,
                        modifier = Modifier.size(15.dp),
                        tint = palette.inkPrimary
                    )
                    Spacer(modifier = Modifier.width(7.dp))
                    Text(
                        text = LinDoAuthCopy.SYSTEM_BROWSER_AUTH.text,
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.inkPrimary,
                        maxLines = 1
                    )
                }

                if (onScanQrLogin != null) {
                    Spacer(modifier = Modifier.height(10.dp))
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(44.dp)
                            .clip(RoundedCornerShape(12.dp))
                            .background(palette.subtleSurface)
                            .clickable(onClick = onScanQrLogin)
                            .padding(horizontal = 20.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.Center
                    ) {
                        Icon(
                            imageVector = LinDoIcons.QrCode,
                            contentDescription = null,
                            modifier = Modifier.size(15.dp),
                            tint = palette.inkPrimary
                        )
                        Spacer(modifier = Modifier.width(7.dp))
                        Text(
                            text = "扫码 / 口令登录",
                            fontSize = 14.sp,
                            fontWeight = FontWeight.Medium,
                            color = palette.inkPrimary,
                            maxLines = 1
                        )
                    }
                }

                Spacer(modifier = Modifier.height(10.dp))

                if (onOpenSavedAccounts != null) {
                    TextButton(onClick = onOpenSavedAccounts) { Text("已保存账号") }
                }

                Text(
                    text = LinDoAuthCopy.CONTINUE_AS_GUEST.text,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.inkTertiary,
                    modifier = Modifier
                        .clip(RoundedCornerShape(8.dp))
                        .clickable(onClick = onDismiss)
                        .padding(horizontal = 14.dp, vertical = 7.dp)
                )
            }
        }
    }
}

@Composable
internal fun GoogleWelcomeLoginScreen(
    statusMessage: String? = null,
    onOpenSavedAccounts: (() -> Unit)? = null,
    onPrimaryWebLogin: () -> Unit,
    onBrowserOneClickAuth: () -> Unit,
    onScanQrLogin: (() -> Unit)? = null,
    secondaryActionLabel: String = LinDoAuthCopy.SYSTEM_BROWSER_AUTH.text,
    secondaryActionIcon: ImageVector = LinDoIcons.Globe,
    onToggleDark: () -> Unit = {},
    onOpenAppIcon: (() -> Unit)? = null,
    onGuestBrowse: (() -> Unit)? = null
) {
    LinDoWelcomeScreen(
        isDark = LocalPalette.current.isDark,
        statusMessage = statusMessage,
        onOpenSavedAccounts = onOpenSavedAccounts,
        onPrimaryWebLogin = onPrimaryWebLogin,
        onBrowserOneClickAuth = onBrowserOneClickAuth,
        onScanQrLogin = onScanQrLogin,
        onToggleDark = onToggleDark,
        onOpenAppIcon = onOpenAppIcon,
        onGuestBrowse = onGuestBrowse,
        secondaryActionLabel = secondaryActionLabel,
        secondaryActionIcon = secondaryActionIcon
    )
}

/**
 * 官方功能 1：话题回复与楼层引用全屏级编辑器抽屉 (`POST /posts.json`)
 * 移动端优先设计：默认 94% 视口高度 (`skipPartiallyExpanded = true`)、大画布编辑区置顶、拇指区矢量图标工具栏置底
 */
@Composable
internal fun TrackComposerVerifyGuard() {
    DisposableEffect(Unit) {
        do_.linux.lindo.core.network.NetworkPolicyEngine.setComposerOpenState(true)
        if (UserApiKeyAuthManager.isAuthorized() &&
            (!do_.linux.lindo.core.network.CfClearanceAuthority.hasHealthyIncumbent() ||
                do_.linux.lindo.core.network.NetworkPolicyEngine.backgroundChallengeTracker.hasUnresolvedWriteChallenges())
        ) {
            runCatching { UserApiKeyAuthManager.onRequestClearancePrewarm?.invoke("composer_open") }
        }
        onDispose {
            do_.linux.lindo.core.network.NetworkPolicyEngine.setComposerOpenState(false)
        }
    }
}

@Composable
internal fun <T> SettingsChoices(
    options: List<T>,
    selected: T,
    label: (T) -> String,
    maxLines: Int,
    onSelect: (T) -> Unit
) {
    val palette = LocalPalette.current
    BoxWithConstraints(
        Modifier
            .widthIn(max = (options.size * 112 * LocalDensity.current.fontScale).dp)
            .fillMaxWidth()
            .selectableGroup()
    ) {
        Row(Modifier.fillMaxWidth().height(androidx.compose.foundation.layout.IntrinsicSize.Min)) {
            options.forEach { option ->
                val active = option == selected
                val interaction = remember { MutableInteractionSource() }
                Box(
                    Modifier
                        .weight(1f)
                        .fillMaxHeight()
                        .heightIn(min = 48.dp)
                        .selectable(
                            selected = active,
                            interactionSource = interaction,
                            indication = null,
                            role = androidx.compose.ui.semantics.Role.RadioButton,
                            onClick = { onSelect(option) }
                        )
                        .padding(horizontal = 2.dp, vertical = 6.dp),
                    contentAlignment = Alignment.Center
                ) {
                    val tint = if (active) palette.activeChipText else palette.inkSecondary
                    Row(
                        Modifier
                            .fillMaxSize()
                            .clip(RoundedCornerShape(7.dp))
                            .background(if (active) palette.activeChipBg else palette.subtleSurface.copy(alpha = 0.65f))
                            .rowStateLayer(interaction, radius = 7.dp)
                            .padding(horizontal = 4.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.Center
                    ) {
                        Text(
                            text = label(option),
                            fontSize = 13.sp,
                            lineHeight = 18.sp,
                            fontWeight = if (active) FontWeight.Medium else FontWeight.Normal,
                            color = tint,
                            textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                            maxLines = maxLines,
                            softWrap = maxLines > 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun TopicReplyComposerSheet(
    topicId: Int,
    topicDetail: TopicDetailModel? = null,
    topicTitle: String,
    replyToPostNumber: Int?,
    replyToUsername: String?,
    replyToDisplayName: String? = null,
    replyToAvatarUrl: String? = null,
    replyToAnimatedAvatar: String? = null,
    replyToPreview: InlineReplyPreview? = null,
    initialRaw: String = "",
    initialDraft: CloudDraftItem? = null,
    exitInterceptor: ComposerExitInterceptor? = null,
    onDismiss: () -> Unit,
    onPostCreated: (PostItemModel) -> Unit
) {
    TrackComposerVerifyGuard()
    ComposerSheet(
        ComposerAction.REPLY,
        topicId = topicId,
        topicDetail = topicDetail,
        topicTitle = topicTitle,
        replyToPostNumber = replyToPostNumber,
        replyToUsername = replyToUsername,
        replyToDisplayName = replyToDisplayName,
        replyToAvatarUrl = replyToAvatarUrl,
        replyToAnimatedAvatar = replyToAnimatedAvatar,
        replyToPreview = replyToPreview,
        initialRaw = initialRaw,
        initialDraft = initialDraft,
        exitInterceptor = exitInterceptor,
        onDismiss = onDismiss,
        onPublished = { it.post?.let(onPostCreated) }
    )
}

/**
 * 官方功能 2：发布全新话题全屏级工作台抽屉 (`POST /posts.json`)
 * 移动端优先重构：
 * 1. 默认 95% 视口全高展开 (`skipPartiallyExpanded = true`)，彻底告别局促小弹窗
 * 2. 顶部集成「版块选择 + 套用模板 + #标签快选/输入」，在标题上方一站式完成分类与标签配置
 * 3. 无边框沉浸式大字号标题输入 + 超大正文编辑画布在上方，矢量图标工具栏在底部拇指区
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun CreateTopicModalSheet(
    initialCategoryId: Int, initialDraft: CloudDraftItem? = null,
    onDismiss: () -> Unit,
    onOpenPendingReview: (() -> Unit)? = null,
    onTopicCreated: (Int, String) -> Unit
) {
    TrackComposerVerifyGuard()
    ComposerSheet(
        ComposerAction.NEW_TOPIC,
        initialCategoryId = initialCategoryId,
        initialDraft = initialDraft,
        onDismiss = onDismiss,
        onOpenPendingReview = onOpenPendingReview,
        onPublished = { onTopicCreated(it.topicId ?: 0, it.title.orEmpty()) }
    )
}

/**
 * ============================================================================
 * LinDo 全功能 Markdown & Discourse 扩展语法创作工作台 (`LinDoMarkdownWorkbench`)
 * 移动端原生悬浮 Dock 架构：
 * 1. 支持外部顶栏受控视图切换 (`externalViewMode`) 与弹性全高画布 (`fillAvailableHeight`)
 * 2. 中部核心：无边框沉浸式正文编辑画布 / 实时 AST 渲染预览，彻底告别局促小黑框
 * 3. 底部拇指区：紧贴软键盘上方的单行灵动创作 Dock 栏（左滑矢量工具 + 右侧固定撤销/重做/字数）
 * 4. 抽屉式子面板：表情、链接、格式、引用/列表、代码块、折叠/剧透、投票/表格一键展开与收起
 * ============================================================================
 */
