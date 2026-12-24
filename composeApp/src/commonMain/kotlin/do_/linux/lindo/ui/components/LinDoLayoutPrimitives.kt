// @contract
// Owned state:    UI-scoped Compose remember/state (LinDoTokens, headers, badges, chips, PlatformWebLoginHost, GoogleAccountRingAvatar)
// Inputs/Events:  same package do_.linux.lindo.ui
// Forbidden:      adding business/network policy logic inside UI composables; keep <60KB bytecode per @Composable
// Log tag:        [ui.layout_primitives]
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

object LinDoTokens {
    val Display = 22.sp
    val Title = 18.sp
    val Headline = 17.sp
    val CompactHeadline = 15.5.sp
    val Body = 16.sp
    val Sub = 14.sp
    val Meta get() = 12.5.sp
    val Caption get() = 12.sp

    val RadiusXS = 6.dp
    val RadiusS = 10.dp
    val RadiusM = 14.dp
    val ShapeXS = RoundedCornerShape(RadiusXS)
    val ShapeS = RoundedCornerShape(RadiusS)
    val ShapeM = RoundedCornerShape(RadiusM)
    val ShapeFull = CircleShape

    val IconXS = 14.dp
    val IconS = 16.dp
    val IconM = 20.dp
    val IconL = 22.dp

    val PageHorizontalPadding = 16.dp
    val PageHeaderHeight = 48.dp
    val SettingRowHeight = 46.dp
}

@Composable
internal fun LinDoPageHeader(
    title: String,
    modifier: Modifier = Modifier,
    transparentBackground: Boolean = false,
    trailingContent: @Composable androidx.compose.foundation.layout.RowScope.() -> Unit = {}
) {
    val palette = LocalPalette.current
    Row(
        modifier = modifier
            .fillMaxWidth()
            .height(LinDoTokens.PageHeaderHeight)
            .then(if (transparentBackground) Modifier else Modifier.background(palette.cardSurface))
            .padding(horizontal = LinDoTokens.PageHorizontalPadding),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            text = title,
            fontSize = LinDoTokens.Display,
            fontWeight = FontWeight.Bold,
            letterSpacing = (-0.4).sp,
            color = palette.inkPrimary,
            modifier = Modifier.weight(1f)
        )
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp),
            content = trailingContent
        )
    }
    HorizontalDivider(
        thickness = 0.5.dp,
        color = if (transparentBackground) {
            palette.hairline.copy(alpha = if (palette.isDark) 0.78f else 0.85f)
        } else {
            palette.hairline
        }
    )
}

@Composable
internal fun LinDoSectionHeader(
    title: String,
    actionLabel: String? = null,
    onActionClick: (() -> Unit)? = null
) {
    val palette = LocalPalette.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(
                start = LinDoTokens.PageHorizontalPadding,
                end = LinDoTokens.PageHorizontalPadding,
                top = 18.dp,
                bottom = 8.dp
            ),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            text = title,
            fontSize = LinDoTokens.Title,
            fontWeight = FontWeight.Bold,
            color = palette.inkPrimary,
            modifier = Modifier.weight(1f)
        )
        if (!actionLabel.isNullOrBlank()) {
            Row(
                modifier = if (onActionClick != null) Modifier.clickable(onClick = onActionClick) else Modifier,
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(2.dp)
            ) {
                Text(
                    text = actionLabel,
                    fontSize = LinDoTokens.Meta,
                    color = palette.inkTertiary
                )
                Icon(
                    imageVector = LinDoIcons.ChevronRight,
                    contentDescription = null,
                    modifier = Modifier.size(LinDoTokens.IconXS),
                    tint = palette.inkTertiary
                )
            }
        }
    }
}

internal fun resolveOfficialCategoryVisual(
    categoryName: String,
    fallbackColor: Color? = null,
    iconNameOverride: String? = null,
    restrictedOverride: Boolean? = null
): Triple<ImageVector, Color, Boolean> {
    val trimmed = categoryName.trim()
    val base = trimmed.substringBefore(",").trim()
    val iconKey = (iconNameOverride ?: LinuxDoRepository.resolveCategoryIconName(trimmed)).orEmpty().lowercase()

    val iconAndOfficialColor: Pair<ImageVector, Color> = when {
        iconKey == "code" || base.contains("开发") -> LinDoIcons.FaCode to Color(0xFF32C3C3)
        iconKey == "droplet" || base.contains("搞七") || base.contains("日常") -> LinDoIcons.FaDroplet to Color(0xFF3AB54A)
        iconKey == "piggy-bank" || base.contains("福利") || base.contains("羊毛") -> LinDoIcons.FaPiggyBank to Color(0xFFE45735)
        iconKey == "square-share-nodes" || base.contains("资源荟萃") -> LinDoIcons.FaShareNodes to Color(0xFF12A89D)
        iconKey == "hard-drive" || base.contains("网盘") -> LinDoIcons.FaHardDrive to Color(0xFF16B176)
        iconKey == "book" || base.contains("文档") -> LinDoIcons.FaBook to Color(0xFF9CB6C4)
        iconKey == "briefcase" || base.contains("非我") || base.contains("招聘") -> LinDoIcons.FaBriefcase to Color(0xFFA8C6FE)
        iconKey == "book-open-reader" || base.contains("读书") -> LinDoIcons.FaBookOpenReader to Color(0xFFE0D900)
        iconKey == "newspaper" || base.contains("快讯") || base.contains("前沿") -> LinDoIcons.FaNewspaper to Color(0xFFBB8FCE)
        iconKey == "rss" || base.contains("记忆") -> LinDoIcons.FaRss to Color(0xFFF7941D)
        iconKey == "seedling" || base.contains("国产") -> LinDoIcons.FaSeedling to Color(0xFFD12C25)
        iconKey == "hurricane" || base.contains("虫洞") || base.contains("广场") -> LinDoIcons.FaHurricane to Color(0xFFFF00F7)
        iconKey == "comments" || base.contains("运营") || base.contains("反馈") -> LinDoIcons.FaComments to Color(0xFF808281)
        iconKey == "bullhorn" || base.contains("公告") -> LinDoIcons.FaBullhorn to Color(0xFFF1592A)
        iconKey == "award" || base.contains("悬赏") -> LinDoIcons.FaAward to Color(0xFFC4B512)
        iconKey == "users" || base.contains("活动") -> LinDoIcons.FaUsers to Color(0xFF38571A)
        iconKey == "clone" || base.contains("模板") -> LinDoIcons.FaClone to Color(0xFF04A407)
        iconKey == "store" || base.contains("跳蚤") || base.contains("市场") -> LinDoIcons.FaStore to Color(0xFFED207B)
        iconKey == "rocket" || base.contains("扬帆") || base.contains("起航") -> LinDoIcons.FaRocket to Color(0xFFF7941D)
        iconKey == "coins" || base.contains("积分") || base.contains("乐园") -> LinDoIcons.FaCoins to Color(0xFFE0D900)
        iconKey == "lightbulb" || base.contains("孵化") -> LinDoIcons.FaLightbulb to Color(0xFFF7941D)
        iconKey == "water" || base.contains("深海") || base.contains("幽域") -> LinDoIcons.FaWater to Color(0xFF12A89D)
        else -> LinDoIcons.FaCode to (fallbackColor ?: Color(0xFF32C3C3))
    }

    val isRestricted = restrictedOverride ?: LinuxDoRepository.isCategoryRestricted(trimmed)
    return Triple(iconAndOfficialColor.first, iconAndOfficialColor.second, isRestricted)
}

internal fun resolveOfficialTagVisual(tagName: String): Pair<ImageVector, Color>? {
    val clean = tagName.trim().removePrefix("#").trim()
    val lower = clean.lowercase()
    return when {
        clean == "纯水" || clean.contains("水") -> LinDoIcons.FaFaucet to Color(0xFFF7941D)
        clean == "快问快答" || clean.contains("问答") || clean.contains("求助") -> LinDoIcons.FaCircleQuestion to Color(0xFF32C3C3)
        clean == "人工智能" || lower in setOf("ai", "chatgpt", "claude", "claudecode", "gemini", "openai", "deepseek", "codex", "cursor", "mcp") ->
            LinDoIcons.FaRobot to Color(0xFFA8C6FE)
        clean == "公告" || clean.contains("站务") -> LinDoIcons.FaBullhorn to Color(0xFFF1592A)
        clean == "原创" -> LinDoIcons.FaFeatherPointed to Color(0xFF3AB54A)
        clean == "抽奖" || clean.contains("福利") || clean.contains("公益") || clean.contains("羊毛") ->
            LinDoIcons.FaGift to Color(0xFFE45735)
        clean == "精华神帖" || clean.contains("精华") -> LinDoIcons.FaFire to Color(0xFFF59E0B)
        clean == "集中帖" || clean.contains("合集") -> LinDoIcons.FaLayerGroup to Color(0xFF12A89D)
        clean == "树洞" || clean == "情感" || clean == "病友" -> LinDoIcons.FaTree to Color(0xFF16B176)
        clean.contains("网盘") || clean.contains("夸克") || clean.contains("云盘") -> LinDoIcons.FaCloud to Color(0xFF38BDF8)
        clean == "软件开发" || clean == "配置优化" || clean.contains("开源") || clean == "教程" || clean == "软件调试" || lower == "linux" ->
            LinDoIcons.FaCode to Color(0xFF32C3C3)
        clean == "网络安全" -> LinDoIcons.FaShieldHalved to Color(0xFF10B981)
        lower in setOf("vps", "nas", "pt", "docker") || clean.contains("服务") -> LinDoIcons.FaServer to Color(0xFF60A5FA)
        clean in setOf("影视", "电影", "动漫") -> LinDoIcons.FaFilm to Color(0xFFBB8FCE)
        clean == "游戏" -> LinDoIcons.FaGamepad to Color(0xFFF472B6)
        clean in setOf("读书", "书籍") -> LinDoIcons.FaBook to Color(0xFFE0D900)
        clean in setOf("职场", "求职") -> LinDoIcons.FaBriefcase to Color(0xFFA8C6FE)
        clean == "金融经济" || lower == "aff" -> LinDoIcons.FaCoins to Color(0xFFFADB14)
        else -> null
    }
}

@Composable
internal fun LinDoCategoryLabel(
    name: String,
    dotColor: Color,
    dotSize: Dp = 13.dp
) {
    val palette = LocalPalette.current
    val normalizedName = remember(name) {
        name.replace(Regex(",\\s*"), " · ").trim()
    }
    val (categoryIcon, officialColor, isRestricted) = remember(name, dotColor) {
        resolveOfficialCategoryVisual(name, fallbackColor = dotColor)
    }
    val iconSize = if (dotSize < 10.dp) 12.5.dp else dotSize
    Row(
        modifier = Modifier.height(22.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        Icon(
            imageVector = categoryIcon,
            contentDescription = null,
            modifier = Modifier.size(iconSize),
            tint = officialColor
        )
        if (isRestricted) {
            Icon(
                imageVector = LinDoIcons.FaLock,
                contentDescription = LinDoFeedCopy.RESTRICTED_CATEGORY_DESC.text,
                modifier = Modifier.size(iconSize * 0.85f),
                tint = palette.inkSecondary
            )
        }
        Text(
            text = normalizedName,
            fontSize = 12.5.sp,
            lineHeight = 14.sp,
            fontWeight = FontWeight.Normal,
            color = if (palette.isLightweight) palette.inkTertiary else palette.inkSecondary,
            maxLines = 1,
            softWrap = false
        )
    }
}

@Composable
internal fun LinDoTopicTagBadge(
    tag: String,
    onClick: (() -> Unit)? = null
) {
    val palette = LocalPalette.current
    val cleanTag = remember(tag) { tag.trim().removePrefix("#").trim() }
    val tagVisual = remember(cleanTag) { resolveOfficialTagVisual(cleanTag) }
    val chipBg = if (palette.isLightweight) Color.Transparent else if (palette.isDark) Color(0xFF2B2D31) else palette.tonalPill
    val chipShape = if (palette.isLightweight) RectangleShape else RoundedCornerShape(4.dp)
    Row(
        modifier = Modifier
            .height(22.dp)
            .clip(chipShape)
            .background(chipBg)
            .then(if (palette.isLightweight) Modifier.border(0.75.dp, palette.hairline, chipShape) else Modifier)
            .then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier)
            .padding(horizontal = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        if (tagVisual != null) {
            Icon(
                imageVector = tagVisual.first,
                contentDescription = null,
                modifier = Modifier.size(11.dp),
                tint = tagVisual.second
            )
        } else {
            Icon(
                imageVector = LinDoIcons.FaTag,
                contentDescription = null,
                modifier = Modifier.size(9.5.dp),
                tint = palette.inkTertiary
            )
        }
        Text(
            text = cleanTag,
            fontSize = 11.5.sp,
            lineHeight = 14.sp,
            fontWeight = FontWeight.Normal,
            color = if (palette.isLightweight) palette.inkTertiary else palette.inkSecondary,
            maxLines = 1,
            softWrap = false,
            overflow = TextOverflow.Ellipsis
        )
    }
}

@Composable
internal fun LinDoStatItem(
    icon: ImageVector,
    text: String
) {
    val palette = LocalPalette.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(3.dp)
    ) {
        Icon(
            imageVector = icon,
            contentDescription = null,
            modifier = Modifier.size(LinDoTokens.IconXS),
            tint = palette.inkTertiary
        )
        Text(
            text = text,
            fontSize = LinDoTokens.Meta,
            fontWeight = FontWeight.Normal,
            color = palette.inkTertiary,
            maxLines = 1,
            softWrap = false
        )
    }
}

@Composable
internal fun LinDoTagChip(
    name: String,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    val palette = LocalPalette.current
    val cleanTag = remember(name) { name.trim().removePrefix("#").trim() }
    val tagVisual = remember(cleanTag) { resolveOfficialTagVisual(cleanTag) }
    Row(
        modifier = modifier
            .heightIn(min = 46.dp)
            .clip(RoundedCornerShape(10.dp))
            .pointerHoverIcon(PointerIcon.Hand)
            .clickable(onClick = onClick)
            .padding(horizontal = 10.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        if (tagVisual != null) {
            Icon(
                imageVector = tagVisual.first,
                contentDescription = null,
                modifier = Modifier.size(13.5.dp),
                tint = tagVisual.second
            )
        } else {
            Icon(
                imageVector = LinDoIcons.FaTag,
                contentDescription = null,
                modifier = Modifier.size(12.dp),
                tint = palette.inkTertiary
            )
        }
        Text(
            text = cleanTag,
            fontSize = 13.5.sp,
            fontWeight = FontWeight.Medium,
            color = palette.inkPrimary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f)
        )
    }
}

@Composable
internal fun LinDoGroupHeader(text: String) {
    val palette = LocalPalette.current
    Text(
        text = text,
        fontSize = LinDoTokens.Meta,
        fontWeight = FontWeight.Medium,
        color = palette.inkTertiary,
        modifier = Modifier.padding(
            start = LinDoTokens.PageHorizontalPadding,
            end = LinDoTokens.PageHorizontalPadding,
            top = 10.dp,
            bottom = 4.dp
        )
    )
}

@Composable
internal fun LinDoSettingRow(
    icon: ImageVector,
    title: String,
    value: String? = null,
    showDivider: Boolean = true,
    onClick: (() -> Unit)? = null,
    modifier: Modifier = Modifier,
    trailing: (@Composable () -> Unit)? = null
) {
    val palette = LocalPalette.current
    Row(
        modifier = modifier
            .fillMaxWidth()
            .height(LinDoTokens.SettingRowHeight)
            .let {
                if (onClick != null) {
                    it.pointerHoverIcon(PointerIcon.Hand).rowClickable(onClick = onClick)
                } else {
                    it
                }
            }
            .padding(horizontal = LinDoTokens.PageHorizontalPadding),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(
            imageVector = icon,
            contentDescription = title,
            modifier = Modifier.size(LinDoTokens.IconM),
            tint = palette.inkSecondary
        )
        Spacer(modifier = Modifier.width(14.dp))
        Text(
            text = title,
            fontSize = LinDoTokens.Body,
            fontWeight = FontWeight.Normal,
            color = palette.inkPrimary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f)
        )
        if (trailing != null) {
            trailing()
        } else {
            if (!value.isNullOrBlank()) {
                Text(
                    text = value,
                    fontSize = LinDoTokens.Sub,
                    color = palette.inkTertiary,
                    maxLines = 1
                )
                Spacer(modifier = Modifier.width(6.dp))
            }
            Icon(
                imageVector = LinDoIcons.ChevronRight,
                contentDescription = null,
                modifier = Modifier.size(LinDoTokens.IconXS),
                tint = palette.inkTertiary
            )
        }
    }
    if (showDivider) {
        HorizontalDivider(
            modifier = Modifier.padding(start = 50.dp, end = LinDoTokens.PageHorizontalPadding),
            thickness = 0.5.dp,
            color = palette.hairline
        )
    }
}

@Composable
internal fun LinDoPageTopBar(
    title: String,
    onBack: () -> Unit,
    subtitle: String? = null,
    navigationIcon: ImageVector = LinDoIcons.ArrowLeft,
    titleLeading: (@Composable () -> Unit)? = null,
    trailingContent: @Composable androidx.compose.foundation.layout.RowScope.() -> Unit = {}
) {
    val palette = LocalPalette.current
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .then(
                if (isAndroidRuntime) {
                    Modifier.frostedTopBarGlass(palette)
                } else {
                    Modifier.background(palette.cardSurface)
                }
            )
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = 52.dp)
                .padding(start = 4.dp, end = 12.dp, top = 2.dp, bottom = 2.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            IconButton(onClick = onBack) {
                Icon(
                    imageVector = navigationIcon,
                    contentDescription = LinDoCommonCopy.BACK.text,
                    modifier = Modifier.size(20.dp),
                    tint = palette.inkPrimary
                )
            }
            Spacer(modifier = Modifier.width(2.dp))
            if (titleLeading != null) {
                titleLeading()
                Spacer(Modifier.width(10.dp))
            }
            Row(
                modifier = Modifier.weight(1f),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Text(
                    text = title,
                    fontSize = 17.sp,
                    fontWeight = FontWeight.Bold,
                    color = palette.inkPrimary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false)
                )
                if (!subtitle.isNullOrBlank()) {
                    Text(
                        text = subtitle,
                        fontSize = 12.sp,
                        color = palette.inkSecondary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            }
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                content = trailingContent
            )
        }
        HorizontalDivider(
            thickness = 0.5.dp,
            color = if (isAndroidRuntime) {
                palette.hairline.copy(alpha = if (palette.isDark) 0.78f else 0.85f)
            } else {
                palette.hairline
            }
        )
    }
}

/**
 * 原生平台内置 WebView 登录宿主桥接器
 */
object PlatformWebLoginHost {
    var webLoginRenderer: (@Composable (
        initialUrl: String,
        onDismiss: () -> Unit,
        onLoginSuccess: () -> Unit,
        onOriginReachedWithoutChallenge: () -> Unit
    ) -> Unit)? = null

    @Volatile
    private var pendingOneShotForceRefresh: Boolean = false

    fun armOneShotForceRefresh(allowed: Boolean) {
        pendingOneShotForceRefresh = allowed
    }

    fun consumeOneShotForceRefresh(isVerificationFlow: Boolean): Boolean {
        val armed = pendingOneShotForceRefresh
        pendingOneShotForceRefresh = false
        return isVerificationFlow && armed
    }

    fun peekOneShotForceRefreshForTest(): Boolean = pendingOneShotForceRefresh

    fun resetForTest() {
        pendingOneShotForceRefresh = false
    }
}

internal fun formatSiteVerifyStatusLabel(
    isVerifying: Boolean,
    attentionNeeded: Boolean,
    lastVerifiedAtMs: Long?,
    nowMs: Long = System.currentTimeMillis()
): String = when {
    isVerifying -> "校验中…"
    attentionNeeded -> "待验证"
    lastVerifiedAtMs != null -> {
        val elapsedMs = (nowMs - lastVerifiedAtMs).coerceAtLeast(0L)
        when {
            elapsedMs < 60_000L -> "刚刚已验证"
            elapsedMs < 60L * 60_000L -> "${(elapsedMs / 60_000L).coerceAtLeast(1L)} 分钟前已验证"
            else -> "刷新验证票据"
        }
    }
    else -> "刷新验证票据"
}

/**
 * Linux.do 标志性黑·白·琥珀金三色立体微徽章（与桌面玻璃拟态启动图标同源）
 */
@Composable
internal fun GeminiSparkleIcon(
    size: Dp = 18.dp,
    modifier: Modifier = Modifier
) {
    Canvas(modifier = modifier.size(size)) {
        val r = this.size.minDimension / 2f
        val center = Offset(this.size.width / 2f, this.size.height / 2f)
        // 外圈亮瓷白描边底
        drawCircle(
            color = Color(0xFFE4E4E7),
            radius = r,
            center = center
        )
        val innerR = r * 0.88f
        val clipPath = Path().apply {
            addOval(
                androidx.compose.ui.geometry.Rect(
                    left = center.x - innerR,
                    top = center.y - innerR,
                    right = center.x + innerR,
                    bottom = center.y + innerR
                )
            )
        }
        val d = innerR * 2f
        val topY = center.y - innerR
        val b1 = d * 0.32f
        val b2 = d * 0.36f
        val b3 = d - b1 - b2
        drawContext.canvas.save()
        drawContext.canvas.clipPath(clipPath)
        // 顶部曜石黑
        drawRect(
            color = Color(0xFF141417),
            topLeft = Offset(center.x - innerR, topY),
            size = Size(d, b1)
        )
        // 中部晶透白
        drawRect(
            color = Color(0xFFFFFFFF),
            topLeft = Offset(center.x - innerR, topY + b1),
            size = Size(d, b2)
        )
        // 底部琥珀金
        drawRect(
            color = Color(0xFFFFB003),
            topLeft = Offset(center.x - innerR, topY + b1 + b2),
            size = Size(d, b3)
        )
        drawContext.canvas.restore()
    }
}

/**
 * 纯净圆角用户头像（移除外围 Linux.do 双色圆环，保持清爽现代全尺寸圆形裁切与 0.5dp 微描边）
 */
@Composable
internal fun GoogleAccountRingAvatar(
    letter: String = "L",
    username: String = letter,
    avatarUrl: String? = null,
    avatarSize: Dp = 76.dp,
    strokeWidth: Dp = 0.5.dp,
    onClick: (() -> Unit)? = null,
    animatedAvatar: String? = null,
    primaryGroupName: String? = null,
    flair: FlairInfo? = null
) {
    val palette = LocalPalette.current
    val resolvedUsername = username.trim().ifBlank { letter.trim().ifBlank { "L" } }
    val interactionSource = remember { MutableInteractionSource() }
    val isHovered by interactionSource.collectIsHoveredAsState()
    val isPressed by interactionSource.collectIsPressedAsState()
    val isSquareAvatar = SpecialUserGroup.fromGroupName(primaryGroupName).usesMerchantBadgeStyle
    Box(
        modifier = Modifier.size(avatarSize).let { base ->
            if (onClick != null) {
                base
                    .pointerHoverIcon(PointerIcon.Hand)
                    .clickable(
                        interactionSource = interactionSource,
                        indication = null,
                        onClick = onClick
                    )
                    .drawBehind {
                        if (isHovered || isPressed) {
                            val ringAlpha = if (isPressed) 0.34f else 0.22f
                            val ringStroke = 2.dp.toPx()
                            if (isSquareAvatar) {
                                val r = (size.minDimension * 0.22f).coerceIn(5.dp.toPx(), 12.dp.toPx())
                                drawRoundRect(
                                    color = palette.inkPrimary.copy(alpha = ringAlpha),
                                    cornerRadius = androidx.compose.ui.geometry.CornerRadius(r, r),
                                    style = Stroke(width = ringStroke)
                                )
                            } else {
                                drawCircle(
                                    color = palette.inkPrimary.copy(alpha = ringAlpha),
                                    radius = size.minDimension / 2f - ringStroke * 0.25f,
                                    style = Stroke(width = ringStroke)
                                )
                            }
                        }
                    }
            } else {
                base
            }
        },
        contentAlignment = Alignment.Center
    ) {
        SmartAvatar(
            username = resolvedUsername,
            avatarTemplate = avatarUrl,
            animatedAvatar = animatedAvatar,
            primaryGroupName = primaryGroupName,
            size = avatarSize,
            flair = flair,
            enableAnimations = LocalLinDoAnimations.current
        )
    }
}

internal val lindoSingletonImageLoaderConfigured = java.util.concurrent.atomic.AtomicBoolean(false)

@Suppress("unused")
internal val lindoCoreSingletonStatesWarmedUp: Boolean = run {
    // Eagerly initialize all singleton Compose State holders in GlobalSnapshot before any UI
    // Recomposer or background Dispatchers.IO coroutine starts, preventing Snapshot.kt:2108 races
    // when a singleton object (<clinit>) would otherwise be first loaded mid-recomposition.
    LinuxDoEmojiCatalog.catalogVersion
    LinuxDoRepository.readTopicsVersion
    LinuxDoRepository.categoryCatalogVersion
    UserPresenceService.isForegroundState
    ScreenTrackEngine.sessionTopicsEntered
    androidx.compose.runtime.snapshots.Snapshot.sendApplyNotifications()
    true
}

