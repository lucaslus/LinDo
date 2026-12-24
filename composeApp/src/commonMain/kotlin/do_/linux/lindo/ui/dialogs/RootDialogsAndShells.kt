// @contract
// Owned state:    UI-scoped Compose remember/state (ExternalLinkSafetyDialog, FlagPostDialog, ReadingSyncVerifyPill, LinDoRootThemeShell, overlay hosts)
// Inputs/Events:  same package do_.linux.lindo.ui
// Forbidden:      adding business/network policy logic inside UI composables; keep <60KB bytecode per @Composable
// Log tag:        [ui.root_dialogs]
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
 * 外链安全风险分级确认弹窗（1:1 对齐官方 Web Theme #128 与 PC 客户端 ExternalLinkSafetyModal）
 */
@Composable
internal fun ExternalLinkSafetyDialog(
    assessment: LinuxDoSiteRules.ExternalUrlAssessment,
    onDismiss: () -> Unit,
    onConfirm: (rememberHost: Boolean) -> Unit
) {
    val palette = LocalPalette.current
    val clipboardManager = LocalClipboardManager.current
    val scope = rememberCoroutineScope()
    val isRisky = assessment.tier == LinuxDoSiteRules.ExternalUrlSafetyTier.RISKY
    var rememberHost by remember(assessment.hostname) { mutableStateOf(false) }
    var copied by remember { mutableStateOf(false) }

    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = palette.cardSurface,
        titleContentColor = palette.inkPrimary,
        textContentColor = palette.inkSecondary,
        icon = {
            Icon(
                imageVector = if (isRisky) LinDoIcons.AlertTriangle else LinDoIcons.Globe,
                contentDescription = null,
                modifier = Modifier.size(24.dp),
                tint = if (isRisky) Color(0xFFF59E0B) else palette.inkPrimary
            )
        },
        title = {
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                Text(
                    text = if (isRisky) LinDoReaderCopy.EXTERNAL_LINK_RISKY_TITLE.text else LinDoReaderCopy.EXTERNAL_LINK_LEAVE_TITLE.text,
                    fontSize = 16.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = palette.inkPrimary
                )
                if (assessment.hostname.isNotEmpty()) {
                    Spacer(Modifier.height(4.dp))
                    Text(
                        text = LinDoReaderCopy.EXTERNAL_LINK_TARGET_HOST.format(assessment.hostname),
                        fontSize = 12.5.sp,
                        fontWeight = FontWeight.Medium,
                        color = palette.inkSecondary
                    )
                }
            }
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                if (isRisky && !assessment.riskReason.isNullOrBlank()) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(10.dp))
                            .background(Color(0xFFF59E0B).copy(alpha = 0.12f))
                            .border(0.6.dp, Color(0xFFF59E0B).copy(alpha = 0.38f), RoundedCornerShape(10.dp))
                            .padding(horizontal = 12.dp, vertical = 9.dp)
                    ) {
                        Text(
                            text = assessment.riskReason,
                            fontSize = 12.3.sp,
                            lineHeight = 18.sp,
                            color = palette.inkPrimary
                        )
                    }
                }

                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(10.dp))
                        .background(palette.subtleSurface)
                        .border(0.5.dp, palette.hairline, RoundedCornerShape(10.dp))
                        .padding(horizontal = 11.dp, vertical = 8.5.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = assessment.normalizedUrl,
                        modifier = Modifier.weight(1f),
                        fontSize = 12.sp,
                        lineHeight = 17.sp,
                        color = palette.inkSecondary,
                        maxLines = 3,
                        overflow = TextOverflow.Ellipsis
                    )
                    Spacer(Modifier.width(8.dp))
                    Text(
                        text = if (copied) LinDoReaderCopy.LINK_COPIED.text else LinDoReaderCopy.COPY_LINK.text,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Medium,
                        color = if (copied) palette.brandGold else palette.activeChipText,
                        modifier = Modifier
                            .clip(RoundedCornerShape(6.dp))
                            .clickable {
                                clipboardManager.setText(AnnotatedString(assessment.normalizedUrl))
                                copied = true
                                scope.launch {
                                    delay(1600L)
                                    copied = false
                                }
                            }
                            .padding(horizontal = 6.dp, vertical = 3.dp)
                    )
                }

                if (assessment.canRememberHost && !isRisky && assessment.hostname.isNotEmpty()) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(8.dp))
                            .clickable { rememberHost = !rememberHost }
                            .padding(vertical = 4.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Box(
                            modifier = Modifier
                                .size(17.dp)
                                .clip(RoundedCornerShape(5.dp))
                                .background(if (rememberHost) palette.publishBtnBg else Color.Transparent)
                                .border(
                                    width = if (rememberHost) 0.dp else 1.3.dp,
                                    color = if (rememberHost) Color.Transparent else palette.inkTertiary,
                                    shape = RoundedCornerShape(5.dp)
                                ),
                            contentAlignment = Alignment.Center
                        ) {
                            if (rememberHost) {
                                Icon(
                                    imageVector = LinDoIcons.Check,
                                    contentDescription = null,
                                    modifier = Modifier.size(12.dp),
                                    tint = palette.publishBtnContent
                                )
                            }
                        }
                        Spacer(Modifier.width(8.dp))
                        Text(
                            text = LinDoReaderCopy.EXTERNAL_LINK_TRUST_HOST.format(assessment.hostname),
                            fontSize = 12.5.sp,
                            color = palette.inkSecondary
                        )
                    }
                }
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) {
                Text(LinDoCommonCopy.CANCEL.text, color = palette.inkSecondary)
            }
        },
        confirmButton = {
            Button(
                onClick = { onConfirm(rememberHost) },
                colors = ButtonDefaults.buttonColors(
                    containerColor = palette.publishBtnBg,
                    contentColor = palette.publishBtnContent
                ),
                shape = RoundedCornerShape(999.dp)
            ) {
                Text(
                    text = LinDoReaderCopy.EXTERNAL_LINK_CONTINUE.text,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold
                )
            }
        }
    )
}

/**
 * 原生楼层举报原因选择弹窗（对齐官方 Discourse POST /post_actions.json）
 */
@Composable
internal fun FlagPostDialog(
    post: PostItemModel,
    onDismiss: () -> Unit,
    onSubmitted: () -> Unit
) {
    val palette = LocalPalette.current
    val scope = rememberCoroutineScope()
    var selectedType by remember { mutableIntStateOf(4) }
    var customMessage by remember { mutableStateOf("") }
    var submitting by remember { mutableStateOf(false) }
    var errorMsg by remember { mutableStateOf<String?>(null) }

    val reasons = remember {
        listOf(
            Triple(8, LinDoReaderCopy.FLAG_REASON_SPAM_TITLE.text, LinDoReaderCopy.FLAG_REASON_SPAM_DESC.text),
            Triple(4, LinDoReaderCopy.FLAG_REASON_INAPPROPRIATE_TITLE.text, LinDoReaderCopy.FLAG_REASON_INAPPROPRIATE_DESC.text),
            Triple(3, LinDoReaderCopy.FLAG_REASON_OFF_TOPIC_TITLE.text, LinDoReaderCopy.FLAG_REASON_OFF_TOPIC_DESC.text),
            Triple(7, LinDoReaderCopy.FLAG_REASON_OTHER_TITLE.text, LinDoReaderCopy.FLAG_REASON_OTHER_DESC.text)
        )
    }

    val needsDetail = selectedType == 7
    val canSubmit = !submitting && (!needsDetail || customMessage.trim().length >= 10)

    AlertDialog(
        onDismissRequest = { if (!submitting) onDismiss() },
        containerColor = palette.cardSurface,
        titleContentColor = palette.inkPrimary,
        textContentColor = palette.inkSecondary,
        title = {
            Column {
                Text(
                    text = LinDoReaderCopy.FLAG_MODAL_TITLE.format(post.postNumber),
                    fontSize = 16.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = palette.inkPrimary
                )
                Spacer(Modifier.height(3.dp))
                Text(
                    text = LinDoReaderCopy.FLAG_MODAL_SUBTITLE.format(post.username),
                    fontSize = 12.sp,
                    color = palette.inkTertiary
                )
            }
        },
        text = {
            Column(
                modifier = Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                reasons.forEach { (typeId, title, desc) ->
                    val active = selectedType == typeId
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(12.dp))
                            .background(if (active) palette.activeChipBg else palette.subtleSurface)
                            .border(
                                width = 0.6.dp,
                                color = if (active) palette.brandGold else palette.hairline,
                                shape = RoundedCornerShape(12.dp)
                            )
                            .clickable(enabled = !submitting) {
                                selectedType = typeId
                                errorMsg = null
                            }
                            .padding(horizontal = 12.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.Top
                    ) {
                        Box(
                            modifier = Modifier
                                .padding(top = 2.dp)
                                .size(16.dp)
                                .clip(CircleShape)
                                .border(
                                    width = if (active) 4.5.dp else 1.4.dp,
                                    color = if (active) palette.brandGold else palette.inkTertiary,
                                    shape = CircleShape
                                )
                        )
                        Spacer(Modifier.width(9.dp))
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = title,
                                fontSize = 13.5.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = palette.inkPrimary
                            )
                            Spacer(Modifier.height(2.dp))
                            Text(
                                text = desc,
                                fontSize = 11.8.sp,
                                lineHeight = 16.5.sp,
                                color = palette.inkSecondary
                            )
                        }
                    }
                }

                if (needsDetail) {
                    OutlinedTextField(
                        value = customMessage,
                        onValueChange = { customMessage = it },
                        enabled = !submitting,
                        placeholder = {
                            Text(
                                text = LinDoReaderCopy.FLAG_MESSAGE_PLACEHOLDER.text,
                                fontSize = 12.5.sp,
                                color = palette.inkTertiary
                            )
                        },
                        minLines = 3,
                        maxLines = 4,
                        modifier = Modifier.fillMaxWidth(),
                        shape = RoundedCornerShape(12.dp)
                    )
                }

                errorMsg?.let { err ->
                    Text(
                        text = err,
                        fontSize = 12.sp,
                        color = Color(0xFFEF4444)
                    )
                }
            }
        },
        dismissButton = {
            TextButton(enabled = !submitting, onClick = onDismiss) {
                Text(LinDoCommonCopy.CANCEL.text, color = palette.inkSecondary)
            }
        },
        confirmButton = {
            Button(
                enabled = canSubmit,
                onClick = {
                    submitting = true
                    errorMsg = null
                    scope.launch {
                        try {
                            val ok = LinuxDoRepository.flagPost(
                                postId = post.id,
                                flagTypeId = selectedType,
                                message = if (needsDetail) customMessage.trim() else ""
                            )
                            if (ok) {
                                onSubmitted()
                            } else {
                                errorMsg = LinDoReaderCopy.FLAG_SUBMIT_FAILED.text
                            }
                        } catch (e: kotlinx.coroutines.CancellationException) {
                            throw e
                        } catch (e: Throwable) {
                            errorMsg = e.message?.takeIf { it.isNotBlank() }
                                ?: LinDoReaderCopy.FLAG_SUBMIT_FAILED.text
                        } finally {
                            submitting = false
                        }
                    }
                },
                colors = ButtonDefaults.buttonColors(
                    containerColor = palette.publishBtnBg,
                    contentColor = palette.publishBtnContent
                ),
                shape = RoundedCornerShape(999.dp)
            ) {
                Text(
                    text = if (submitting) LinDoReaderCopy.FLAG_SUBMITTING_BUTTON.text else LinDoReaderCopy.FLAG_SUBMIT_BUTTON.text,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold
                )
            }
        }
    )
}

@Composable
internal fun ReadingSyncVerifyPill(
    modifier: Modifier,
    onVerify: () -> Unit,
    onDismiss: () -> Unit
) {
    val palette = LocalPalette.current
    Row(
        modifier = modifier,
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        Row(
            modifier = Modifier
                .testTag("reading_sync_verify_pill")
                .shadow(
                    elevation = 8.dp,
                    shape = CircleShape,
                    clip = false,
                    ambientColor = Color.Black.copy(alpha = 0.28f),
                    spotColor = Color.Black.copy(alpha = 0.38f)
                )
                .clip(CircleShape)
                .background(palette.cardSurface.copy(alpha = 0.94f), CircleShape)
                .border(0.5.dp, palette.hairline, CircleShape)
                .clickable(onClick = onVerify)
                .padding(horizontal = 13.dp, vertical = 7.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(7.dp)
        ) {
            Box(
                modifier = Modifier
                    .size(7.dp)
                    .clip(CircleShape)
                    .background(palette.brandGold)
            )
            Text(
                text = "阅读计数受阻 · 去验证",
                fontSize = 12.sp,
                fontWeight = FontWeight.Medium,
                color = palette.inkPrimary,
                maxLines = 1,
                softWrap = false
            )
            Icon(
                imageVector = LinDoIcons.ChevronRight,
                contentDescription = "刷新阅读计数安全确认",
                modifier = Modifier.size(13.dp),
                tint = palette.inkTertiary
            )
        }
        Box(
            modifier = Modifier
                .testTag("reading_sync_verify_dismiss")
                .size(31.dp)
                .shadow(
                    elevation = 8.dp,
                    shape = CircleShape,
                    clip = false,
                    ambientColor = Color.Black.copy(alpha = 0.28f),
                    spotColor = Color.Black.copy(alpha = 0.38f)
                )
                .clip(CircleShape)
                .background(palette.cardSurface.copy(alpha = 0.94f), CircleShape)
                .border(0.5.dp, palette.hairline, CircleShape)
                .clickable(onClick = onDismiss),
            contentAlignment = Alignment.Center
        ) {
            Icon(
                imageVector = LinDoIcons.Close,
                contentDescription = "忽略阅读计数提示",
                modifier = Modifier.size(14.dp),
                tint = palette.inkSecondary
            )
        }
    }
}


@Composable
internal fun LinDoRootThemeShell(
    palette: LinDoThemePalette,
    homeReady: Boolean,
    effectiveAnimations: Boolean,
    enableAnimations: Boolean,
    isDarkTheme: Boolean,
    effectiveHideMascot: Boolean,
    appIcon: LinDoAppIcon?,
    fontScale: Float,
    targetFontScale: Float,
    networkRestoreVersion: Int,
    siteVerificationRestoreVersion: Int,
    isWebModalActive: Boolean,
    openWebPage: (String) -> Unit,
    requestGuestLogin: (String, String) -> Unit,
    guestReturn: GuestReturn,
    featureOpen: (NativeFeature) -> Unit,
    macTitleBarInset: Dp,
    scaledDensity: Density,
    materialScheme: androidx.compose.material3.ColorScheme,
    appTypography: androidx.compose.material3.Typography,
    content: @Composable () -> Unit
) {
    val lightweightSharpShapes = remember {
        val sharp = RoundedCornerShape(0.dp)
        androidx.compose.material3.Shapes(
            extraSmall = sharp,
            small = sharp,
            medium = sharp,
            large = sharp,
            extraLarge = sharp
        )
    }
    CompositionLocalProvider(
        LocalPalette provides palette,
        do_.linux.lindo.ui.components.LocalAllowAvatarLookup provides homeReady,
        LocalLinDoAnimations provides effectiveAnimations,
        LocalLinDoAllowProgressSpin provides enableAnimations,
        LocalLinDoDarkTheme provides isDarkTheme,
        LocalLinDoHideMascot provides effectiveHideMascot,
        LocalLinDoAppIcon provides appIcon,
        LocalFontScale provides fontScale,
        LocalTargetFontScale provides targetFontScale,
        LocalLinDoNetworkRestoreVersion provides networkRestoreVersion,
        LocalSiteVerificationRestoreVersion provides siteVerificationRestoreVersion,
        LocalIsWebModalActive provides isWebModalActive,
        LocalOpenInAppWebUrl provides openWebPage,
        LocalRequestGuestLogin provides requestGuestLogin,
        LocalGuestReturn provides guestReturn,
        LocalFeatureOpen provides rememberUpdatedFeatureOpen(featureOpen),
        androidx.compose.ui.platform.LocalUriHandler provides featureUriHandler(featureOpen),
        LocalMacTitleBarInset provides macTitleBarInset,
        LocalDensity provides scaledDensity
    ) {
        MaterialTheme(
            colorScheme = materialScheme,
            shapes = if (palette.isLightweight) lightweightSharpShapes else MaterialTheme.shapes,
            typography = appTypography
        ) {
            val desktopIndication = remember(palette.isDark, palette.inkPrimary, palette.brandGold) {
                platformIndicationOverride(palette.isDark, palette.inkPrimary, palette.brandGold)
            }
            CompositionLocalProvider(
                *(if (desktopIndication != null) arrayOf(androidx.compose.foundation.LocalIndication provides desktopIndication) else emptyArray())
            ) {
                Surface(
                    modifier = Modifier.fillMaxSize(),
                    color = palette.canvas,
                    content = content
                )
            }
        }
    }
}

@Composable
internal fun androidx.compose.foundation.layout.BoxScope.LinDoSessionNoticesOverlay(
    useWide: Boolean,
    dockHeight: Dp,
    overlays: LinDoOverlayState,
    mobileShowingDetail: Boolean,
    showVerificationStatus: Boolean,
    showVerifyAttentionPill: Boolean,
    showReadingSyncPill: Boolean,
    forumStage: ForumConnectionStage,
    activeExpiredUser: String?,
    isVerificationModalOpen: () -> Boolean,
    handleConnectionAction: () -> Boolean,
    openEmbeddedPage: (String) -> Unit,
    scope: kotlinx.coroutines.CoroutineScope,
    hasEmbeddedWebLogin: Boolean,
    activeTopicSummary: TopicSummary?,
    onOpenTopicRetry: (TopicSummary) -> Unit,
    onRefreshTopics: () -> Unit,
    onRequestGuestLogin: (String, String) -> Unit,
    onClearExpiredBanner: () -> Unit
) {
    val palette = LocalPalette.current
    val sysNavBottom = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
    val dockClearanceBottom = maxOf(dockHeight + 8.dp, sysNavBottom + FloatingNavClearance)
    val horizontalCutoutMod = Modifier.windowInsetsPadding(
        WindowInsets.displayCutout.only(WindowInsetsSides.Horizontal)
    )
    val placeBottomStartOnAndroid = isAndroidRuntime && (useWide || mobileShowingDetail)
    val verifyPillAlign = if (placeBottomStartOnAndroid) Alignment.BottomStart else Alignment.BottomEnd
    val verifyPillMod = when {
        placeBottomStartOnAndroid -> {
            val bottomPad = if (useWide) {
                dockClearanceBottom
            } else {
                sysNavBottom + 14.dp
            }
            Modifier
                .align(verifyPillAlign)
                .then(horizontalCutoutMod)
                .imePadding()
                .padding(start = 14.dp, bottom = bottomPad)
        }
        isAndroidRuntime -> Modifier
            .align(verifyPillAlign)
            .then(horizontalCutoutMod)
            .imePadding()
            .padding(end = 16.dp, bottom = dockClearanceBottom)
        else -> Modifier
            .align(verifyPillAlign)
            .then(if (useWide) Modifier else Modifier.windowInsetsPadding(WindowInsets.navigationBars))
            .imePadding()
            .padding(bottom = if (useWide) 24.dp else FloatingNavClearance, end = 16.dp)
    }
    if (showVerificationStatus) {
        Row(
            modifier = verifyPillMod,
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            Row(
                modifier = Modifier
                    .testTag("verify_attention")
                    .shadow(
                        elevation = 8.dp,
                        shape = CircleShape,
                        clip = false,
                        ambientColor = Color.Black.copy(alpha = 0.28f),
                        spotColor = Color.Black.copy(alpha = 0.38f)
                    )
                    .clip(CircleShape)
                    .background(palette.cardSurface.copy(alpha = 0.94f), CircleShape)
                    .border(0.5.dp, palette.hairline, CircleShape)
                    .clickable {
                        if (isVerificationModalOpen() || overlays.openingVerifyModal) return@clickable
                        if (handleConnectionAction()) return@clickable
                        do_.linux.lindo.core.network.NetworkPolicyEngine.verifyCoordinator.clearCooldownForManualVerify()
                        LinuxDoRepository.clearChallengeCooldown()
                        PlatformWebLoginHost.armOneShotForceRefresh(false)
                        do_.linux.lindo.core.network.NetworkPolicyEngine.clearUserDismissedVerify()
                        do_.linux.lindo.core.network.NetworkPolicyEngine.updateVerifyAttentionNeeded(false)
                        PlatformSessionRecovery.verifyPillVisible = false
                        overlays.delayedVerifyPill = false
                        val customExpand = PlatformSessionRecovery.onExpandVerifyPill
                        if (PlatformSessionRecovery.verifySession != null) {
                            overlays.siteVerifyFromReadingSyncPill = false
                            overlays.showSiteVerifySheet = true
                        } else if (customExpand != null) {
                            overlays.openingVerifyModal = true
                            scope.launch {
                                kotlinx.coroutines.delay(1_200L)
                                overlays.openingVerifyModal = false
                            }
                            customExpand()
                        } else if (hasEmbeddedWebLogin) {
                            openEmbeddedPage("https://linux.do/challenge#lindo-verify")
                        } else {
                            overlays.siteVerifyFromReadingSyncPill = false
                            overlays.showSiteVerifySheet = true
                        }
                    }
                    .padding(horizontal = 13.dp, vertical = 7.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(7.dp)
            ) {
                Box(
                    modifier = Modifier
                        .size(7.dp)
                        .clip(CircleShape)
                        .background(palette.brandGold)
                )
                Text(
                    text = forumStage.label.ifEmpty { if (showVerifyAttentionPill) "需安全确认" else "安全校验中…" },
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.inkPrimary,
                    maxLines = 1,
                    softWrap = false
                )
                Icon(
                    imageVector = LinDoIcons.ChevronRight,
                    contentDescription = if (showVerifyAttentionPill) "打开安全确认" else "展开安全校验",
                    modifier = Modifier.size(13.dp),
                    tint = palette.inkTertiary
                )
            }
            if (showVerifyAttentionPill && !PlatformSessionRecovery.verifying && forumStage == ForumConnectionStage.Idle) {
                Box(
                    modifier = Modifier
                        .testTag("verify_pill_refresh_btn")
                        .size(31.dp)
                        .shadow(
                            elevation = 8.dp,
                            shape = CircleShape,
                            clip = false,
                            ambientColor = Color.Black.copy(alpha = 0.28f),
                            spotColor = Color.Black.copy(alpha = 0.38f)
                        )
                        .clip(CircleShape)
                        .background(palette.cardSurface.copy(alpha = 0.94f), CircleShape)
                        .border(0.5.dp, palette.hairline, CircleShape)
                        .clickable {
                            LinuxDoRepository.clearChallengeCooldown()
                            do_.linux.lindo.core.network.NetworkPolicyEngine.updateVerifyAttentionNeeded(false)
                            PlatformSessionRecovery.verifyPillVisible = false
                            overlays.delayedVerifyPill = false
                            val curTopic = activeTopicSummary
                            if (curTopic != null && (useWide || mobileShowingDetail)) {
                                onOpenTopicRetry(curTopic)
                            }
                            if (useWide || !mobileShowingDetail) {
                                onRefreshTopics()
                            }
                        },
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = LinDoIcons.Refresh,
                        contentDescription = "直接刷新重试",
                        modifier = Modifier.size(14.dp),
                        tint = palette.inkSecondary
                    )
                }
            }
        }
    } else if (showReadingSyncPill) {
        ReadingSyncVerifyPill(
            modifier = verifyPillMod,
            onVerify = {
                if (isVerificationModalOpen() || overlays.openingVerifyModal) return@ReadingSyncVerifyPill
                do_.linux.lindo.core.network.NetworkPolicyEngine.armReadingSyncForceVerify()
                do_.linux.lindo.core.network.NetworkPolicyEngine.verifyCoordinator.clearCooldownForManualVerify()
                LinuxDoRepository.clearChallengeCooldown()
                PlatformWebLoginHost.armOneShotForceRefresh(true)
                do_.linux.lindo.core.network.NetworkPolicyEngine.clearUserDismissedVerify()
                val customExpand = PlatformSessionRecovery.onExpandVerifyPill
                if (PlatformSessionRecovery.verifySession != null) {
                    overlays.siteVerifyFromReadingSyncPill = true
                    overlays.showSiteVerifySheet = true
                } else if (customExpand != null) {
                    overlays.openingVerifyModal = true
                    scope.launch {
                        kotlinx.coroutines.delay(1_200L)
                        overlays.openingVerifyModal = false
                    }
                    customExpand()
                } else if (hasEmbeddedWebLogin) {
                    openEmbeddedPage("https://linux.do/challenge#lindo-verify")
                } else {
                    overlays.siteVerifyFromReadingSyncPill = true
                    overlays.showSiteVerifySheet = true
                }
            },
            onDismiss = {
                val currentCf = do_.linux.lindo.core.network.CookieSentinel.resolveWinningCookies(targetHost = "linux.do")["cf_clearance"]?.value
                do_.linux.lindo.core.network.NetworkPolicyEngine.dismissReadingSyncVerifyHint(currentCf)
            }
        )
    }

    overlays.verificationFeedbackNotice?.let { noticeText ->
        val toastBottom = if (!isAndroidRuntime && useWide) 28.dp else dockClearanceBottom
        Row(
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .then(horizontalCutoutMod)
                .imePadding()
                .padding(bottom = toastBottom, start = 20.dp, end = 20.dp)
                .shadow(
                    elevation = 8.dp,
                    shape = CircleShape,
                    clip = false,
                    ambientColor = Color.Black.copy(alpha = 0.30f),
                    spotColor = Color.Black.copy(alpha = 0.42f)
                )
                .background(palette.cardSurface, CircleShape)
                .border(0.6.dp, palette.hairline, CircleShape)
                .padding(horizontal = 16.dp, vertical = 9.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                text = noticeText,
                color = palette.inkPrimary,
                fontSize = 13.sp
            )
        }
    }

    if (activeExpiredUser != null) {
        val expiredBottom = if (!isAndroidRuntime && useWide) 24.dp else dockClearanceBottom
        Row(
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .then(horizontalCutoutMod)
                .imePadding()
                .padding(bottom = expiredBottom, start = 20.dp, end = 20.dp)
                .shadow(
                    elevation = if (palette.isDark) 8.dp else 6.dp,
                    shape = CircleShape,
                    clip = false,
                    ambientColor = Color.Black.copy(alpha = if (palette.isDark) 0.40f else 0.10f),
                    spotColor = Color.Black.copy(alpha = if (palette.isDark) 0.50f else 0.14f)
                )
                .background(if (palette.isDark) palette.subtleSurface else palette.cardSurface, CircleShape)
                .border(0.5.dp, palette.hairline, CircleShape)
                .height(44.dp)
                .padding(start = 16.dp, end = 4.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                text = "登录已过期",
                color = palette.inkSecondary,
                fontSize = 13.sp,
                maxLines = 1
            )
            val reloginInteraction = remember { MutableInteractionSource() }
            val reloginHovered by reloginInteraction.collectIsHoveredAsState()
            val reloginPressed by reloginInteraction.collectIsPressedAsState()
            Box(
                modifier = Modifier
                    .padding(start = 6.dp)
                    .height(36.dp)
                    .background(
                        when {
                            reloginPressed -> palette.brandGold.copy(alpha = 0.16f)
                            reloginHovered -> palette.brandGold.copy(alpha = 0.10f)
                            else -> Color.Transparent
                        },
                        CircleShape
                    )
                    .pointerHoverIcon(PointerIcon.Hand)
                    .clickable(
                        interactionSource = reloginInteraction,
                        indication = null
                    ) {
                        onRequestGuestLogin("重新登录 LINUX DO", "登录已过期，请选择登录方式。")
                    }
                    .padding(horizontal = 10.dp),
                contentAlignment = Alignment.Center
            ) {
                Text(
                    text = "重新登录",
                    color = palette.brandGold,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1
                )
            }
            Box(
                modifier = Modifier
                    .padding(start = 2.dp)
                    .width(0.5.dp)
                    .height(16.dp)
                    .background(palette.hairline)
            )
            val closeInteraction = remember { MutableInteractionSource() }
            val closeHovered by closeInteraction.collectIsHoveredAsState()
            val closePressed by closeInteraction.collectIsPressedAsState()
            Box(
                modifier = Modifier
                    .size(36.dp)
                    .background(
                        when {
                            closePressed -> palette.inkTertiary.copy(alpha = 0.18f)
                            closeHovered -> palette.inkTertiary.copy(alpha = 0.10f)
                            else -> Color.Transparent
                        },
                        CircleShape
                    )
                    .pointerHoverIcon(PointerIcon.Hand)
                    .clickable(
                        interactionSource = closeInteraction,
                        indication = null
                    ) {
                        onClearExpiredBanner()
                    },
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    imageVector = LinDoIcons.Close,
                    contentDescription = "关闭提示",
                    modifier = Modifier.size(14.dp),
                    tint = palette.inkTertiary
                )
            }
        }
    }
}

@Composable
internal fun LinDoSecondaryBrowseSheets(
    overlays: LinDoOverlayState,
    appIcon: LinDoAppIcon?,
    onApplyAppIcon: ((LinDoAppIcon) -> Boolean)?,
    searchOwner: String,
    searchQuery: String,
    savedGlobalSearchState: GlobalSearchSessionState?,
    onSaveGlobalSearchState: (GlobalSearchSessionState?) -> Unit,
    listSession: Long,
    mobileDetailReturnSheet: MobileDetailReturnSheet?,
    notificationCount: Int,
    fullUserProfile: UserFullProfileSummary?,
    currentUser: AuthenticatedUserProfile?,
    onFullUserProfileChange: (UserFullProfileSummary?) -> Unit,
    onLiveUnreadNotificationCountChange: (Int) -> Unit,
    desktopProfileSubSheetStartPad: Dp,
    isWideLayout: Boolean,
    wideSplitEnabled: Boolean,
    isFeedPaneCollapsed: Boolean,
    isReaderPaneCollapsed: Boolean,
    onReaderPaneCollapseChange: (Boolean) -> Unit,
    onReaderClosedChange: (Boolean) -> Unit,
    macTitleBarInset: Dp,
    splitFraction: Float,
    knownTopics: List<TopicSummary>,
    isAuthorized: Boolean,
    community: CommunityPanelState,
    onOpenTopicById: (Int, String, Int?, Boolean, MobileDetailReturnSheet?, Boolean, String?) -> Unit,
    onOpenTopic: (TopicSummary, MobileDetailReturnSheet?) -> Unit,
    onSelectTagExternally: (String) -> Unit,
    onSyncUserProfile: (Boolean) -> Unit,
    onOpenWebPage: (String) -> Unit,
    onOpenSmartUrl: (String, MobileDetailReturnSheet?) -> Unit,
    onOpenDiagnosticChat: (Int) -> Unit
) {
    if (overlays.showAppIconPage && appIcon != null && onApplyAppIcon != null) {
        LinDoAppIconPage(
            current = appIcon,
            onDismiss = { overlays.showAppIconPage = false },
            onApply = onApplyAppIcon
        )
    }

    if (overlays.showGlobalSearchSheet) key(searchOwner) {
        GlobalSearchModalSheet(
            historyOwner = searchOwner,
            initialQuery = searchQuery,
            savedState = savedGlobalSearchState,
            onSaveState = onSaveGlobalSearchState,
            onDismiss = {
                overlays.showGlobalSearchSheet = false
            },
            onSelectResult = { tid, title, postNum ->
                overlays.showGlobalSearchSheet = false
                onOpenTopicById(tid, title, postNum, false, MobileDetailReturnSheet.GlobalSearch, false, null)
            },
            onInspectUser = { uname ->
                overlays.showGlobalSearchSheet = false
                overlays.returnToGlobalSearchAfterInspect = true
                overlays.inspectedUsername = uname
            },
            onSelectTag = { tag ->
                overlays.showGlobalSearchSheet = false
                overlays.returnToGlobalSearchAfterInspect = false
                onSelectTagExternally(tag)
            }
        )
    }

    if (overlays.showNotificationsSheet || mobileDetailReturnSheet == MobileDetailReturnSheet.Notifications) {
        val browse = remember(listSession, searchOwner) { NotificationList(LinuxDoRepository.getCachedRecentNotificationsPage()) }
        if (overlays.showNotificationsSheet) UserNotificationsSheet(
            browse = browse,
            globalUnreadCount = notificationCount,
            onDismiss = {
                overlays.showNotificationsSheet = false
                onSyncUserProfile(false)
            },
            onSelectNotification = { tid, title, postNum, focusFooter ->
                overlays.showNotificationsSheet = false
                if (tid > 0) onOpenTopicById(
                    tid,
                    title,
                    postNum,
                    true,
                    MobileDetailReturnSheet.Notifications,
                    focusFooter,
                    null
                )
            },
            onInspectUser = { uname ->
                overlays.inspectedUsername = uname
            },
            onInspectBadge = { badge ->
                overlays.inspectedBadge = badge
            },
            onOpenPrivateMessages = {
                overlays.showNotificationsSheet = false
                overlays.pmInitialRecipient = null
                overlays.pmInitialDraft = null
                overlays.showPrivateMessagesSheet = true
            },
            onOpenWebUrl = { url ->
                overlays.showNotificationsSheet = false
                onOpenSmartUrl(url, MobileDetailReturnSheet.Notifications)
            },
            onUnreadCountSynced = { unread ->
                onLiveUnreadNotificationCountChange(unread)
                onFullUserProfileChange(fullUserProfile?.copy(unreadNotifications = unread))
            }
        )
    }

    if (overlays.showMyTopicsSheet || mobileDetailReturnSheet == MobileDetailReturnSheet.MyTopics) {
        val uname = fullUserProfile?.username ?: currentUser?.username.orEmpty()
        val browse = remember(listSession, searchOwner, uname) { MobilePage<UserActivityItem>() }
        if (overlays.showMyTopicsSheet) {
            UserMyTopicsSheet(
                username = uname,
                browse = browse,
                onDismiss = { overlays.showMyTopicsSheet = false },
                onSelectTopic = { tid, title ->
                    overlays.showMyTopicsSheet = false
                    onOpenTopicById(tid, title, 1, false, MobileDetailReturnSheet.MyTopics, false, null)
                },
                modifier = Modifier.padding(start = desktopProfileSubSheetStartPad)
            )
        }
    }

    if (overlays.showActivitiesSheet || mobileDetailReturnSheet == MobileDetailReturnSheet.Activities) {
        val uname = fullUserProfile?.username ?: currentUser?.username.orEmpty()
        val browse = remember(listSession, searchOwner, uname) { ActivityList(overlays.activitiesInitialTab) }
        if (overlays.showActivitiesSheet) Box(Modifier.fillMaxSize().padding(start = desktopProfileSubSheetStartPad)) {
            UserActivitiesSheet(
                browse = browse,
                username = uname,
                onDismiss = { overlays.showActivitiesSheet = false },
                onSelectActivity = { tid, title, postNum ->
                    overlays.showActivitiesSheet = false
                    onOpenTopicById(tid, title, postNum, false, MobileDetailReturnSheet.Activities, false, null)
                }
            )
        }
    }

    if (overlays.showBookmarksSheet || mobileDetailReturnSheet == MobileDetailReturnSheet.Bookmarks) {
        val uname = fullUserProfile?.username ?: currentUser?.username.orEmpty()
        val browse = remember(listSession, searchOwner, uname) { MobilePage<UserActivityItem>() }
        if (overlays.showBookmarksSheet) Box(Modifier.fillMaxSize().padding(start = desktopProfileSubSheetStartPad)) {
            UserBookmarksSheet(
                browse = browse,
                username = uname,
                onDismiss = { overlays.showBookmarksSheet = false },
                onSelectBookmark = { tid, title, postNum ->
                    overlays.showBookmarksSheet = false
                    onOpenTopicById(tid, title, postNum, false, MobileDetailReturnSheet.Bookmarks, false, null)
                }
            )
        }
    }

    if (overlays.showPinnedTopicsSheet || mobileDetailReturnSheet == MobileDetailReturnSheet.PinnedTopics) {
        val wideAnchorLeftPane = isWideLayout && wideSplitEnabled && !isFeedPaneCollapsed
        val browse = remember(listSession, searchOwner) { LazyListState() }
        if (overlays.showPinnedTopicsSheet) PinnedTopicsSheet(
            listState = browse,
            onDismiss = { overlays.showPinnedTopicsSheet = false },
            onSelectTopic = { entry ->
                overlays.showPinnedTopicsSheet = false
                onReaderPaneCollapseChange(false)
                onReaderClosedChange(false)
                onOpenTopicById(
                    entry.topicId,
                    entry.title,
                    null,
                    false,
                    MobileDetailReturnSheet.PinnedTopics,
                    false,
                    entry.categoryName
                )
            },
            isWideLayout = wideAnchorLeftPane,
            macTitleBarInset = macTitleBarInset,
            splitFraction = splitFraction,
            isReaderPaneCollapsed = isReaderPaneCollapsed,
            knownTopics = knownTopics
        )
    }

    if (overlays.showReadHistorySheet || mobileDetailReturnSheet == MobileDetailReturnSheet.ReadHistory) {
        val browse = remember(listSession, searchOwner) { HistoryList() }
        if (overlays.showReadHistorySheet) Box(Modifier.fillMaxSize().padding(start = desktopProfileSubSheetStartPad)) {
            UserReadHistorySheet(
                browse = browse,
                onDismiss = { overlays.showReadHistorySheet = false },
                onSelectTopic = { topic ->
                    overlays.showReadHistorySheet = false
                    onOpenTopic(topic, MobileDetailReturnSheet.ReadHistory)
                }
            )
        }
    }

    if (overlays.showCloudDraftsSheet || mobileDetailReturnSheet == MobileDetailReturnSheet.CloudDrafts) {
        val browse = remember(listSession, searchOwner) { LazyListState() }
        if (overlays.showCloudDraftsSheet) Box(Modifier.fillMaxSize().padding(start = desktopProfileSubSheetStartPad)) {
            UserCloudDraftsSheet(
                listState = browse,
                onDismiss = { overlays.showCloudDraftsSheet = false },
                onOpenDraftTopic = { draft ->
                    overlays.showCloudDraftsSheet = false
                    when (CloudDraftKind.resolve(draft.action.trim(), draft.draftKey.trim())) {
                        CloudDraftKind.PRIVATE_MESSAGE -> {
                            overlays.pmInitialRecipient = draft.recipients.takeIf { it.isNotBlank() }
                            overlays.pmInitialDraft = draft
                            overlays.showPrivateMessagesSheet = true
                        }
                        CloudDraftKind.EDIT_POST -> {
                            overlays.pendingEditDraft = draft
                        }
                        CloudDraftKind.NEW_TOPIC -> {
                            overlays.pendingNewTopicDraft = draft
                            overlays.showCreateTopicSheet = true
                        }
                        CloudDraftKind.TOPIC_REPLY -> {
                            if (draft.topicId > 0) {
                                overlays.pendingReplyDraft = draft
                                onOpenTopicById(
                                    draft.topicId,
                                    draft.title,
                                    draft.replyToPostNumber,
                                    false,
                                    MobileDetailReturnSheet.CloudDrafts,
                                    false,
                                    null
                                )
                            } else {
                                overlays.pendingNewTopicDraft = draft
                                overlays.showCreateTopicSheet = true
                            }
                        }
                    }
                }
            )
        }
    }

    CommunityPanel(community, onOpenWebPage)

    if (overlays.showEditProfileSheet) {
        val uname = currentUser?.username.orEmpty()
        EditProfileModalSheet(
            username = uname,
            initial = overlays.editProfileRequest?.snapshot,
            fullProfile = fullUserProfile,
            onDismiss = { overlays.editProfileRequest = null },
            onOpenWeb = { onOpenWebPage("https://linux.do/my/preferences/profile") },
            onSaved = {
                overlays.editProfileRequest = null
                onSyncUserProfile(true)
            }
        )
    }

    if (overlays.showFollowSheet || mobileDetailReturnSheet == MobileDetailReturnSheet.Follow) {
        val uname = fullUserProfile?.username ?: currentUser?.username.orEmpty()
        val browse = remember(listSession, searchOwner, uname) { FollowList() }
        if (overlays.showFollowSheet) Box(Modifier.fillMaxSize().padding(start = desktopProfileSubSheetStartPad)) {
            UserFollowNetworkSheet(
                browse = browse,
                username = uname,
                onDismiss = { overlays.showFollowSheet = false },
                onInspectUser = { targetUser -> overlays.inspectedUsername = targetUser },
                onSelectActivity = { tid, title, postNum ->
                    overlays.showFollowSheet = false
                    onOpenTopicById(tid, title, postNum, false, MobileDetailReturnSheet.Follow, false, null)
                }
            )
        }
    }

    if (overlays.showAccountPreferencesSheet) {
        val uname = currentUser?.username.orEmpty()
        UserAccountPreferencesSheet(
            username = uname,
            onDismiss = { overlays.showAccountPreferencesSheet = false },
            onOpenEditProfile = {
                overlays.showAccountPreferencesSheet = false
                overlays.editProfileRequest = EditProfileRequest(it)
            },
            onOpenWeb = onOpenWebPage
        )
    }

    if (overlays.showAboutSheet) {
        LindoAboutPage(
            onDismiss = { overlays.showAboutSheet = false },
            onOpenLink = { url ->
                val ext = UserApiKeyAuthManager.openExternalUrlLauncher
                if (ext != null) ext(url) else onOpenWebPage(url)
            },
            onOpenDebugDiagnostics = { overlays.showDebugDiagnosticsSheet = true }
        )
    }

    if (isAuthorized && (overlays.showPrivateMessagesSheet || mobileDetailReturnSheet is MobileDetailReturnSheet.PrivateMessages)) {
        val uname = fullUserProfile?.username ?: currentUser?.username.orEmpty()
        val browse = remember(listSession, searchOwner, uname) { MailboxList(overlays.pmStart?.takeIf { it.owner == uname }) }
        if (overlays.showPrivateMessagesSheet) UserPrivateMessagesSheet(
            browse = browse,
            username = uname,
            initialRecipient = overlays.pmInitialRecipient,
            start = overlays.pmStart?.takeIf { it.owner == uname },
            initialDraft = overlays.pmInitialDraft,
            onDismiss = {
                overlays.showPrivateMessagesSheet = false
                overlays.pmStart = null
                overlays.pmInitialRecipient = null
                overlays.pmInitialDraft = null
            },
            onSelectMessageTopic = { topic, box ->
                overlays.showPrivateMessagesSheet = false
                overlays.pmStart = null
                overlays.pmInitialRecipient = null
                overlays.pmInitialDraft = null
                overlays.inspectedUsername = null
                onOpenTopic(topic, MobileDetailReturnSheet.PrivateMessages(uname, box))
            }
        )
    }

    if (overlays.showBadgesCenterSheet) {
        val selfUsername = fullUserProfile?.username ?: currentUser?.username
        val isSelfBadges = overlays.badgesCenterUsername == null ||
            (!selfUsername.isNullOrBlank() && overlays.badgesCenterUsername.equals(selfUsername, ignoreCase = true))
        CommunityBadgesSheet(
            targetUsername = overlays.badgesCenterUsername ?: fullUserProfile?.username ?: currentUser?.username.orEmpty(),
            currentUserTitle = if (isSelfBadges) fullUserProfile?.title ?: currentUser?.userTitle.orEmpty() else "",
            initialEarnedBadges = if (isSelfBadges) fullUserProfile?.badges.orEmpty() else emptyList(),
            initialEarnedCount = if (isSelfBadges) {
                fullUserProfile?.badgeCount?.coerceAtLeast(fullUserProfile?.badges?.distinctBy { it.id }?.size ?: 0) ?: 0
            } else 0,
            onEarnedCountResolved = { distinctCount ->
                if (isSelfBadges && distinctCount > 0) {
                    onFullUserProfileChange(
                        fullUserProfile?.let { p ->
                            if (p.badgeCount != distinctCount) p.copy(badgeCount = distinctCount) else p
                        }
                    )
                }
            },
            onDismiss = { overlays.showBadgesCenterSheet = false },
            onInspectBadge = { badge ->
                overlays.inspectedBadge = badge
            }
        )
    }
}

@Composable
internal fun LinDoDetailAndConfirmOverlays(
    overlays: LinDoOverlayState,
    themeStyle: LinDoVisualStyle,
    onUpdateThemeStyle: (LinDoVisualStyle) -> Unit,
    onOpenDiagnosticChat: (Int) -> Unit,
    onOpenWebPage: (String) -> Unit,
    onOpenSmartUrl: (String, MobileDetailReturnSheet?) -> Unit,
    selectedCategoryId: Int?,
    currentSort: FeedSortFilter,
    onReloadTopics: () -> Unit,
    onOpenTopicById: (Int, String, Int?, MobileDetailReturnSheet?) -> Unit,
    topics: List<TopicSummary>,
    activeTopicSummary: TopicSummary?,
    activeTopicDetail: TopicDetailModel?,
    scope: kotlinx.coroutines.CoroutineScope,
    onUpdateTopics: (List<TopicSummary>) -> Unit,
    onUpdateActiveSummary: (TopicSummary?) -> Unit,
    onUpdateActiveDetail: (TopicDetailModel?) -> Unit,
    listSession: Long,
    searchOwner: String,
    mobileDetailReturnSheet: MobileDetailReturnSheet?,
    fullUserProfile: UserFullProfileSummary?,
    currentUser: AuthenticatedUserProfile?,
    isAuthorized: Boolean,
    community: CommunityPanelState,
    guestReturn: GuestReturn,
    onRequestGuestLogin: (String, String) -> Unit,
    onSyncUserProfile: (Boolean) -> Unit,
    onTriggerPrimaryLogin: () -> Unit,
    onTriggerBrowserOneClickLogin: () -> Unit,
    onOpenQrLoginInstead: () -> Unit,
    onOpenAccountManagement: () -> Unit,
    openTabCount: Int,
    onPerformCloseAllTopics: () -> Unit
) {
    overlays.pendingExternalLink?.let { assessment ->
        ExternalLinkSafetyDialog(
            assessment = assessment,
            onDismiss = { overlays.pendingExternalLink = null },
            onConfirm = { rememberHost ->
                overlays.pendingExternalLink = null
                if (rememberHost && assessment.canRememberHost && assessment.hostname.isNotEmpty()) {
                    LinuxDoSiteRules.rememberTrustedExternalHost(assessment.hostname)
                }
                val ext = UserApiKeyAuthManager.openExternalUrlLauncher
                if (ext != null) ext(assessment.normalizedUrl)
                else onOpenWebPage(assessment.normalizedUrl)
            }
        )
    }

    overlays.blockedExternalLinkNotice?.let { reason ->
        LinDoConfirmDialog(
            title = LinDoReaderCopy.EXTERNAL_LINK_RISKY_TITLE.text,
            detail = reason,
            confirmLabel = "知道了",
            onDismiss = { overlays.blockedExternalLinkNotice = null },
            onConfirm = { overlays.blockedExternalLinkNotice = null }
        )
    }

    FeatureOverlay(overlays.feature, themeStyle, onUpdateThemeStyle, onOpenDiagnosticChat) { overlays.feature = null }

    val pendingMobileUpdate = if (AppUpdateManager.betaDialogVisible) {
        AppUpdateManager.betaUpdateInfo
    } else {
        AppUpdateManager.latestInfo
    }
    if ((AppUpdateManager.dialogVisible || AppUpdateManager.betaDialogVisible) && pendingMobileUpdate != null) {
        LindoAppUpdateDialog(
            info = pendingMobileUpdate,
            onOpenExternalUrl = { targetUrl ->
                UserApiKeyAuthManager.openExternalUrlLauncher?.invoke(targetUrl)
                    ?: onOpenSmartUrl(targetUrl, null)
            }
        )
    }

    if (overlays.showDebugDiagnosticsSheet) {
        DebugDiagnosticsSheet(
            onChat = onOpenDiagnosticChat,
            onExportNotice = { msg ->
                if (msg.isNotBlank()) overlays.verificationFeedbackNotice = msg
            },
            onDismiss = { overlays.showDebugDiagnosticsSheet = false }
        )
    }

    if (overlays.showCreateTopicSheet) {
        CreateTopicModalSheet(
            initialCategoryId = overlays.pendingNewTopicDraft?.categoryId ?: selectedCategoryId ?: 4,
            initialDraft = overlays.pendingNewTopicDraft,
            onDismiss = {
                overlays.showCreateTopicSheet = false
                overlays.pendingNewTopicDraft = null
            },
            onOpenPendingReview = {
                overlays.showCreateTopicSheet = false
                overlays.pendingNewTopicDraft = null
                overlays.activitiesInitialTab = UserActionFilterTab.PENDING
                overlays.showActivitiesSheet = true
            },
            onTopicCreated = { newTopicId, title ->
                overlays.showCreateTopicSheet = false
                overlays.pendingNewTopicDraft = null
                onReloadTopics()
                onOpenTopicById(newTopicId, title, null, null)
            }
        )
    }

    overlays.pendingEditDraft?.let { draft ->
        LinDoPendingEditDraftOverlay(
            draft = draft,
            topics = topics,
            activeTopicSummary = activeTopicSummary,
            activeTopicDetail = activeTopicDetail,
            scope = scope,
            onDismiss = { overlays.pendingEditDraft = null },
            onUpdateTopics = onUpdateTopics,
            onUpdateActiveSummary = onUpdateActiveSummary,
            onUpdateActiveDetail = onUpdateActiveDetail,
            onOpenTopicById = { tid, fallbackTitle, targetFloor ->
                onOpenTopicById(tid, fallbackTitle, targetFloor, null)
            }
        )
    }

    val cardOwner = overlays.inspectedUsername ?: (mobileDetailReturnSheet as? MobileDetailReturnSheet.UserProfile)?.username
    cardOwner?.let { uname ->
        val browse = remember(listSession, searchOwner, uname) { ProfileActivityList() }
        if (overlays.inspectedUsername != null) PublicUserCardSheet(
            browse = browse,
            username = uname,
            currentUsername = fullUserProfile?.username ?: currentUser?.username.orEmpty(),
            onDismiss = {
                overlays.inspectedUsername = null
                if (overlays.returnToGlobalSearchAfterInspect) {
                    overlays.returnToGlobalSearchAfterInspect = false
                    overlays.showGlobalSearchSheet = true
                }
            },
            onSendPrivateMessage = { targetUser ->
                if (isAuthorized) {
                    overlays.inspectedUsername = null
                    overlays.returnToGlobalSearchAfterInspect = false
                    overlays.pmInitialDraft = null
                    overlays.pmInitialRecipient = targetUser
                    overlays.showPrivateMessagesSheet = true
                } else {
                    guestReturn.privateRecipient = targetUser
                    onRequestGuestLogin(
                        LinDoAuthCopy.GUEST_PRIVATE_MESSAGE_TITLE.text,
                        LinDoAuthCopy.GUEST_PRIVATE_MESSAGE_SUBTITLE.format(targetUser)
                    )
                }
            },
            onStartDirectChat = { targetUser ->
                if (!isAuthorized) {
                    guestReturn.directChatRecipient = targetUser
                    onRequestGuestLogin(
                        "登录后发起一对一聊天",
                        "登录 LINUX DO 账号，与 @$targetUser 实时聊天"
                    )
                    Result.success(Unit)
                } else {
                    val cached = community.channels.orEmpty().firstOrNull {
                        it.direct && it.peer.equals(targetUser, ignoreCase = true)
                    }
                    if (cached != null) {
                        overlays.inspectedUsername = null
                        overlays.returnToGlobalSearchAfterInspect = false
                        community.openDirectChannel(cached)
                        Result.success(Unit)
                    } else {
                        runCatching { LinuxDoRepository.openOrCreateDirectChatChannel(targetUser) }
                            .map { created ->
                                overlays.inspectedUsername = null
                                overlays.returnToGlobalSearchAfterInspect = false
                                community.openDirectChannel(created)
                            }
                    }
                }
            },
            onSelectTopicId = { tid, title, postNum ->
                overlays.inspectedUsername = null
                overlays.returnToGlobalSearchAfterInspect = false
                onOpenTopicById(tid, title, postNum, MobileDetailReturnSheet.UserProfile(uname))
            },
            onInspectBadge = { badge ->
                overlays.inspectedBadge = badge
            },
            onOpenUserBadges = { targetUser ->
                overlays.inspectedUsername = null
                overlays.returnToGlobalSearchAfterInspect = false
                overlays.badgesCenterUsername = targetUser
                overlays.showBadgesCenterSheet = true
            },
            onOpenWebUrl = { url -> onOpenSmartUrl(url, MobileDetailReturnSheet.UserProfile(uname)) }
        )
    }

    overlays.inspectedBadge?.let { badge ->
        BadgeDetailBottomSheet(
            badge = badge,
            currentUsername = fullUserProfile?.username ?: currentUser?.username.orEmpty(),
            currentUserTitle = fullUserProfile?.title ?: currentUser?.userTitle.orEmpty(),
            isAuthorized = isAuthorized,
            onDismiss = { overlays.inspectedBadge = null },
            onTitleUpdated = { onSyncUserProfile(true) }
        )
    }

    overlays.guestLoginPrompt?.let { prompt ->
        GuestLoginGuideSheet(
            prompt = prompt,
            onPrimaryWebLogin = onTriggerPrimaryLogin,
            onBrowserOneClickAuth = onTriggerBrowserOneClickLogin,
            onScanQrLogin = {
                overlays.guestLoginPrompt = null
                onOpenQrLoginInstead()
            },
            onOpenSavedAccounts = onOpenAccountManagement.takeIf { SavedAccounts.accounts.isNotEmpty() },
            onDismiss = { guestReturn.clear(); overlays.guestLoginPrompt = null }
        )
    }

    if (overlays.showCloseAllTabsConfirm) {
        LinDoConfirmDialog(
            title = "关闭全部已打开帖子？",
            detail = "部分已打开帖子存在未提交草稿（关闭标签不会删除草稿箱记录），确认关闭全部 $openTabCount 篇帖子吗？",
            confirmLabel = "关闭全部",
            onDismiss = { overlays.showCloseAllTabsConfirm = false },
            onConfirm = {
                overlays.showCloseAllTabsConfirm = false
                onPerformCloseAllTopics()
            }
        )
    }
}

@Composable
internal fun LinDoAuthAndWebOverlays(
    overlays: LinDoOverlayState,
    authCompleting: Boolean,
    isAuthorized: Boolean,
    wasAuthorized: Boolean,
    currentUser: AuthenticatedUserProfile?,
    fullUserProfile: UserFullProfileSummary?,
    hasEmbeddedWebLogin: Boolean,
    verifyWaiters: MutableSet<(VerificationDialogResult) -> Unit>,
    siteVerificationRestoreVersion: Int,
    onIncrementSiteVerificationRestoreVersion: () -> Unit,
    onIncrementNetworkRestoreVersion: () -> Unit,
    onIncrementAuthVersion: () -> Unit,
    onRequestGuestLogin: () -> Unit,
    onTriggerPrimaryLogin: () -> Unit,
    onTriggerBrowserOneClickLogin: () -> Unit,
    onAddAccount: (Boolean) -> Unit,
    onSelectSavedAccount: (String) -> Unit,
    onOpenQrLoginInstead: () -> Unit,
    onOpenEmbeddedPage: (String) -> Unit,
    onCloseWebPage: () -> Unit,
    onFinishVerifyWaiters: (VerificationDialogResult) -> Unit,
    onCheckPassedConnection: (Boolean) -> Unit,
    onLogoutConfirmed: () -> Unit,
    onGuestModeChange: (Boolean) -> Unit,
    onClearActiveTopicAndReturnHome: () -> Unit,
    hasActiveTopicOrGuest: Boolean,
    scope: kotlinx.coroutines.CoroutineScope,
    community: CommunityPanelState,
    guestReturn: GuestReturn,
    onPostLoginRefresh: () -> Unit,
    onPostLoginRetryActiveTopic: () -> Unit
) {
    val palette = LocalPalette.current
    if (overlays.showAuthSheet && !authCompleting && !SavedAccounts.busy) {
        UserApiKeyAuthSheet(
            isAuthorized = isAuthorized,
            currentUser = currentUser,
            authStatusHint = overlays.authStatusHint,
            onRequestGuestLogin = onRequestGuestLogin,
            onPrimaryWebLogin = onTriggerPrimaryLogin,
            onBrowserOneClickAuth = {
                if (isAuthorized) onAddAccount(true) else onTriggerBrowserOneClickLogin()
            },
            onAddAccount = { onAddAccount(false) },
            onSelectAccount = onSelectSavedAccount,
            onScanQrLogin = {
                overlays.showAuthSheet = false
                onOpenQrLoginInstead()
            },
            onGenerateQrLogin = {
                overlays.showAuthSheet = false
                overlays.qrLoginDeepLinkToken = null
                overlays.qrLoginSheetMode = QrLoginMode.GENERATE
            },
            onLogout = {
                overlays.showLogoutConfirm = true
                overlays.showAuthSheet = false
            },
            onDismiss = { guestReturn.clear(); overlays.showAuthSheet = false }
        )
    }

    if (overlays.showSiteVerifySheet && !authCompleting) {
        SiteVerificationSheet(
            restoreVersionProvider = { siteVerificationRestoreVersion },
            onOpenBrowserVerify = {
                overlays.showSiteVerifySheet = false
                PlatformWebLoginHost.armOneShotForceRefresh(false)
                if (hasEmbeddedWebLogin) {
                    onOpenEmbeddedPage(overlays.pendingVerifyTargetUrl)
                } else {
                    UserApiKeyAuthManager.startBrowserOneClickAuth()
                }
            },
            onRetryVerified = { versionBeforeVerify ->
                overlays.showSiteVerifySheet = false
                overlays.siteVerifyFromReadingSyncPill = false
                PlatformSessionRecovery.preferredVerifyPageUrl = null
                PlatformWebLoginHost.armOneShotForceRefresh(false)
                PlatformSessionRecovery.verifying = false
                PlatformSessionRecovery.verifyPillVisible = false
                do_.linux.lindo.core.network.NetworkPolicyEngine.clearVerifyAttentionAndSnooze()
                do_.linux.lindo.core.network.NetworkPolicyEngine.cf429Classifier.reset()
                do_.linux.lindo.core.network.NetworkPolicyEngine.backgroundChallengeTracker.reset()
                do_.linux.lindo.core.network.NetworkPolicyEngine.resetReadingSyncChallengeState()
                do_.linux.lindo.core.connect.ScreenTrackEngine.clearSendBlock()
                if (verifyWaiters.isEmpty()) {
                    do_.linux.lindo.core.network.NetworkPolicyEngine.noteVerifyPassedForLoop()
                }
                LinuxDoRepository.clearChallengeCooldown()
                LinuxDoRepository.clearLocalChallengeRateLimitCooldown()
                LinuxDoRepository.armPostVerifyBackgroundQuietWindow()
                LinuxDoRepository.resumePendingSessionCheck(afterVerification = true)
                LinuxDoRepository.drainPendingNotificationReadsAsync()
                LinuxDoRepository.drainPendingChatReadsAsync()
                overlays.lastSiteVerifiedAtMs = System.currentTimeMillis()
                overlays.verificationFeedbackNotice = "安全验证已刷新"
                if (!hasEmbeddedWebLogin || siteVerificationRestoreVersion == versionBeforeVerify) {
                    onFinishVerifyWaiters(VerificationDialogResult.Passed)
                    onIncrementSiteVerificationRestoreVersion()
                }
            },
            onDismiss = {
                val fromReadingSyncOnly = overlays.siteVerifyFromReadingSyncPill &&
                    !do_.linux.lindo.core.network.NetworkPolicyEngine.verifyAttentionNeeded
                overlays.showSiteVerifySheet = false
                overlays.siteVerifyFromReadingSyncPill = false
                PlatformSessionRecovery.preferredVerifyPageUrl = null
                if (!hasEmbeddedWebLogin) onFinishVerifyWaiters(VerificationDialogResult.Dismissed)
                PlatformSessionRecovery.verifying = false
                do_.linux.lindo.core.network.NetworkPolicyEngine.onVerificationFinishedWithoutPass()
                if (!fromReadingSyncOnly) {
                    do_.linux.lindo.core.network.NetworkPolicyEngine.recordUserDismissedVerify()
                    PlatformSessionRecovery.verifyPillVisible = true
                }
                overlays.verificationFeedbackNotice = PlatformSessionRecovery.verificationMessage?.takeIf { it.isNotBlank() }
            },
            onCloseQuietly = {
                overlays.showSiteVerifySheet = false
                overlays.siteVerifyFromReadingSyncPill = false
                PlatformSessionRecovery.preferredVerifyPageUrl = null
                PlatformSessionRecovery.verifying = false
                do_.linux.lindo.core.network.NetworkPolicyEngine.onVerificationFinishedWithoutPass()
            }
        )
    }

    if (overlays.showLogoutConfirm) LinDoConfirmDialog(
        title = LinDoAuthCopy.CONFIRM_LOGOUT_TITLE.text,
        confirmLabel = LinDoAuthCopy.CONFIRM_LOGOUT_ACTION.text,
        destructive = true,
        onDismiss = { overlays.showLogoutConfirm = false },
        onConfirm = {
            overlays.showLogoutConfirm = false
            onLogoutConfirmed()
        }
    )

    overlays.qrLoginSheetMode?.let { initialQrMode ->
        val provider = currentUser?.username?.takeIf { isAuthorized && initialQrMode == QrLoginMode.GENERATE }
        key(initialQrMode, provider, overlays.qrLoginDeepLinkToken) {
            QrLoginSheet(
                isAuthorized = isAuthorized,
                username = fullUserProfile?.username ?: currentUser?.username.orEmpty(),
                avatarTemplate = fullUserProfile?.avatarTemplate ?: currentUser?.avatarTemplate,
                animatedAvatar = fullUserProfile?.animatedAvatar ?: currentUser?.animatedAvatar,
                initialMode = initialQrMode,
                initialToken = overlays.qrLoginDeepLinkToken,
                onDismiss = {
                    guestReturn.clear()
                    overlays.qrLoginSheetMode = null
                    overlays.qrLoginDeepLinkToken = null
                    if (SavedAccounts.adding) {
                        scope.launch { runCatching { SavedAccounts.cancelAdd() } }
                    }
                },
                onAccepted = {
                    overlays.qrLoginSheetMode = null
                    overlays.qrLoginDeepLinkToken = null
                    overlays.showAuthSheet = false
                    overlays.showSiteVerifySheet = false
                    overlays.guestLoginPrompt = null
                    overlays.authStatusHint = null
                }
            )
        }
    }

    overlays.activeWebLoginUrl?.let { loginUrl ->
        val generation = overlays.embeddedPageGeneration
        androidx.compose.runtime.key(generation) {
            DisposableEffect(loginUrl) {
                val remove = BackNavigationBridge.pushInterceptor { onCloseWebPage() }
                onDispose { remove() }
            }
            val renderer = PlatformWebLoginHost.webLoginRenderer
            if (renderer != null) {
                renderer(
                    loginUrl,
                    { if (overlays.activeWebLoginUrl == loginUrl && generation == overlays.embeddedPageGeneration) onCloseWebPage() },
                    success@{
                        if (overlays.activeWebLoginUrl != loginUrl || generation != overlays.embeddedPageGeneration) return@success
                        val wasAlreadyAuth = wasAuthorized
                        val pagePurpose = do_.linux.lindo.core.network.webPagePurpose(loginUrl)
                        val completingLogin = pagePurpose == do_.linux.lindo.core.network.WebPagePurpose.LOGIN
                        val completingVerify = pagePurpose == do_.linux.lindo.core.network.WebPagePurpose.VERIFICATION
                        overlays.activeWebLoginUrl = null

                        PlatformWebLoginHost.armOneShotForceRefresh(false)
                        do_.linux.lindo.core.network.NetworkPolicyEngine.clearVerifyAttentionAndSnooze()
                        PlatformSessionRecovery.verifying = false
                        PlatformSessionRecovery.verifyPillVisible = false
                        if (completingVerify) {
                            overlays.lastSiteVerifiedAtMs = System.currentTimeMillis()
                            val hadVerifyWaiters = verifyWaiters.isNotEmpty()
                            if (!hadVerifyWaiters) {
                                do_.linux.lindo.core.network.NetworkPolicyEngine.noteVerifyPassedForLoop()
                            }
                            if (PlatformSessionRecovery.checkForumConnection != null) {
                                overlays.showSiteVerifySheet = false
                                PlatformSessionRecovery.forumConnection.clearIfNotChecking()
                                overlays.verificationFeedbackNotice = null
                                onCheckPassedConnection(false)
                            } else {
                                do_.linux.lindo.core.network.NetworkPolicyEngine.cf429Classifier.reset()
                                do_.linux.lindo.core.network.NetworkPolicyEngine.backgroundChallengeTracker.reset()
                                LinuxDoRepository.clearChallengeCooldown()
                                LinuxDoRepository.clearLocalChallengeRateLimitCooldown()
                                LinuxDoRepository.armPostVerifyBackgroundQuietWindow()
                                overlays.verificationFeedbackNotice = "安全验证已刷新"
                                onFinishVerifyWaiters(VerificationDialogResult.Passed)
                                overlays.showSiteVerifySheet = false
                                if (hadVerifyWaiters) {
                                    scope.launch {
                                        kotlinx.coroutines.withTimeoutOrNull(3_000L) {
                                            while (do_.linux.lindo.core.network.NetworkPolicyEngine.verifyCoordinator.isActive()) {
                                                delay(25L)
                                            }
                                        }
                                        community.syncFromCoordinatorIfBound()
                                        LinuxDoRepository.drainPendingNotificationReadsAsync()
                                        LinuxDoRepository.drainPendingChatReadsAsync(community.owner)
                                        onIncrementSiteVerificationRestoreVersion()
                                    }
                                } else {
                                    community.syncFromCoordinatorIfBound()
                                    LinuxDoRepository.drainPendingNotificationReadsAsync()
                                    LinuxDoRepository.drainPendingChatReadsAsync(community.owner)
                                    onIncrementSiteVerificationRestoreVersion()
                                }
                            }
                            return@success
                        }
                        onFinishVerifyWaiters(VerificationDialogResult.Passed)
                        if (completingLogin && UserApiKeyAuthManager.isAuthorized()) {
                            LinuxDoRepository.armPostVerifyBackgroundQuietWindow()
                            overlays.windowOtp?.let(LinuxDoRepository::completeQrLogin)
                            overlays.windowOtp = null
                            if (wasAlreadyAuth || !hasActiveTopicOrGuest) {
                                LinDoDiagnosticLogger.info(DiagnosticCategory.AUTH, "WebLogin", "已关闭登录页并返回首页")
                                onClearActiveTopicAndReturnHome()
                            } else {
                                LinDoDiagnosticLogger.info(DiagnosticCategory.AUTH, "WebLogin", "已关闭登录页并保留当前阅读话题")
                            }
                        }
                        if (UserApiKeyAuthManager.isAuthorized()) {
                            overlays.showAuthSheet = false
                            overlays.showSiteVerifySheet = false
                            overlays.guestLoginPrompt = null
                            overlays.authStatusHint = null
                            onGuestModeChange(false)
                        }
                        onIncrementAuthVersion()
                        scope.launch {
                            LinuxDoRepository.prepareForManualRecovery()
                            onIncrementSiteVerificationRestoreVersion()
                            onIncrementNetworkRestoreVersion()
                            if (wasAlreadyAuth) {
                                onPostLoginRefresh()
                            }
                            onPostLoginRetryActiveTopic()
                        }
                    },
                    noChallenge@{
                        if (overlays.activeWebLoginUrl != loginUrl || generation != overlays.embeddedPageGeneration) return@noChallenge
                        overlays.activeWebLoginUrl = null
                        overlays.showSiteVerifySheet = false
                        overlays.verificationFeedbackNotice = null
                        PlatformWebLoginHost.armOneShotForceRefresh(false)
                        PlatformSessionRecovery.returnFromUnchallengedPage()
                        onFinishVerifyWaiters(VerificationDialogResult.OriginReachedWithoutChallenge)
                    }
                )
            }
        }
    }
    if ((authCompleting || SavedAccounts.busy) && overlays.activeWebLoginUrl == null) {
        Box(
            Modifier.fillMaxSize().background(palette.canvas)
                .testTag("auth_completion_loading")
                .pointerInput(Unit) {
                    awaitPointerEventScope { while (true) awaitPointerEvent().changes.forEach { it.consume() } }
                },
            contentAlignment = Alignment.Center
        ) {
            LinDoLoadingIndicator(label = if (SavedAccounts.busy) "切换中" else "登录中")
        }
    }
}
