// @contract
// Owned state:    UI-scoped Compose remember/state (BrandThemeOption, LinDoVisualStyle, LinDoThemePalette, color resolvers)
// Inputs/Events:  same package do_.linux.lindo.ui
// Forbidden:      adding business/network policy logic inside UI composables; keep <60KB bytecode per @Composable
// Log tag:        [ui.theme]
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

enum class BrandThemeOption(
    val key: String,
    val label: String,
    val swatchColor: Color,
    val logoDoColor: Color,
    val tabIndicatorColor: Color,
    val lightChipBg: Color,
    val lightChipText: Color,
    val darkChipBg: Color,
    val darkChipText: Color,
    val publishBtnBg: Color,
    val publishBtnContent: Color
) {
    WARM_ORANGE("WARM_ORANGE", LinDoFeedCopy.THEME_WARM_ORANGE.text,
        Color(0xFFF97316), Color(0xFFF97316), Color(0xFFF97316),
        Color(0xFFFFEDD5), Color(0xFF9A3412), Color(0xFF482913), Color(0xFFFDBA74),
        Color(0xFF9A3412), Color.White),
    OFFICIAL_GOLD(
        key = "OFFICIAL_GOLD",
        label = LinDoFeedCopy.THEME_OFFICIAL_GOLD.text,
        swatchColor = Color(0xFFF59E0B),
        logoDoColor = Color(0xFFF59E0B),
        tabIndicatorColor = Color(0xFFF59E0B),
        lightChipBg = Color(0xFFFEF3C7),
        lightChipText = Color(0xFFB45309),
        darkChipBg = Color(0xFF3F2E05),
        darkChipText = Color(0xFFFCD34D),
        publishBtnBg = Color(0xFF18181B),
        publishBtnContent = Color(0xFFFFB003)
    ),
    IDEAL_RED(
        key = "IDEAL_RED",
        label = LinDoFeedCopy.THEME_IDEAL_RED.text,
        swatchColor = Color(0xFFE03E3E),
        logoDoColor = Color(0xFFE03E3E),
        tabIndicatorColor = Color(0xFFE03E3E),
        lightChipBg = Color(0xFFFDF2F2),
        lightChipText = Color(0xFFB91C1C),
        darkChipBg = Color(0xFF3F1515),
        darkChipText = Color(0xFFF87171),
        publishBtnBg = Color(0xFFE03E3E),
        publishBtnContent = Color(0xFFFFFFFF)
    ),
    GEEK_BLUE(
        key = "GEEK_BLUE",
        label = LinDoFeedCopy.THEME_GEEK_BLUE.text,
        swatchColor = Color(0xFF2563EB),
        logoDoColor = Color(0xFF2563EB),
        tabIndicatorColor = Color(0xFF2563EB),
        lightChipBg = Color(0xFFEFF6FF),
        lightChipText = Color(0xFF1D4ED8),
        darkChipBg = Color(0xFF172554),
        darkChipText = Color(0xFF60A5FA),
        publishBtnBg = Color(0xFF2563EB),
        publishBtnContent = Color(0xFFFFFFFF)
    ),
    BAMBOO_GREEN(
        key = "BAMBOO_GREEN",
        label = LinDoFeedCopy.THEME_BAMBOO_GREEN.text,
        swatchColor = Color(0xFF059669),
        logoDoColor = Color(0xFF059669),
        tabIndicatorColor = Color(0xFF059669),
        lightChipBg = Color(0xFFECFDF5),
        lightChipText = Color(0xFF047857),
        darkChipBg = Color(0xFF064E3B),
        darkChipText = Color(0xFF34D399),
        publishBtnBg = Color(0xFF059669),
        publishBtnContent = Color(0xFFFFFFFF)
    ),
    SOFT_PURPLE("SOFT_PURPLE", LinDoFeedCopy.THEME_SOFT_PURPLE.text,
        Color(0xFF8B5CF6), Color(0xFF8B5CF6), Color(0xFF8B5CF6),
        Color(0xFFF3E8FF), Color(0xFF6D28D9), Color(0xFF30204B), Color(0xFFC4B5FD),
        Color(0xFF6D28D9), Color.White),
    CLEAR_TEAL("CLEAR_TEAL", LinDoFeedCopy.THEME_CLEAR_TEAL.text,
        Color(0xFF0891B2), Color(0xFF0891B2), Color(0xFF0891B2),
        Color(0xFFCFFAFE), Color(0xFF0E7490), Color(0xFF153C46), Color(0xFF67E8F9),
        Color(0xFF0E7490), Color.White);

    companion object {
        val displayOrder = listOf(WARM_ORANGE, OFFICIAL_GOLD, GEEK_BLUE, BAMBOO_GREEN, IDEAL_RED, SOFT_PURPLE, CLEAR_TEAL)
        fun fromKey(key: String?): BrandThemeOption {
            return entries.firstOrNull { it.key == key } ?: WARM_ORANGE
        }
    }
}

enum class LinDoVisualStyle(val key: String, val label: String) {
    STANDARD("STANDARD", "标准"),
    LIGHTWEIGHT("LIGHTWEIGHT", "轻量");

    companion object {
        fun fromKey(key: String?): LinDoVisualStyle =
            if (key?.trim().equals("LIGHTWEIGHT", ignoreCase = true)) LIGHTWEIGHT else STANDARD
    }
}

/**
 * 理想型社区设计规范调色盘（温润白底 · 莫兰迪柔色 · 可选主题色，默认 Linux.do 官方黑白黄）
 */
data class LinDoThemePalette(
    val isDark: Boolean,
    val themeOption: BrandThemeOption,
    val canvas: Color,
    val groupedCanvas: Color,
    val cardSurface: Color,
    val feedSurface: Color,
    val elevatedCardSurface: Color,
    val subtleSurface: Color,
    val navBarSurface: Color,
    val tonalPill: Color,
    val onTonalPill: Color,
    val inkPrimary: Color,
    val inkBody: Color,
    val inkSecondary: Color,
    val inkTertiary: Color,
    val hairline: Color,
    val accent: Color,
    val brandGold: Color,
    val logoDoColor: Color,
    val tabIndicatorColor: Color,
    val activeChipBg: Color,
    val activeChipText: Color,
    val publishBtnBg: Color,
    val publishBtnContent: Color,
    val successContainer: Color,
    val onSuccessContainer: Color,
    val visualStyle: LinDoVisualStyle = LinDoVisualStyle.STANDARD,
    val colorSchemePreset: LinDoColorSchemePreset = LinDoColorSchemePreset.LINDO_DEFAULT
) {
    /** Foreground for selected controls filled with the accessible accent tone. */
    val onAccent: Color get() = if (isDark) canvas else Color.White
    val isLightweight: Boolean get() = visualStyle == LinDoVisualStyle.LIGHTWEIGHT
}

internal fun buildLinDoPalette(
    isDark: Boolean,
    option: BrandThemeOption = BrandThemeOption.WARM_ORANGE,
    visualStyle: LinDoVisualStyle = LinDoVisualStyle.STANDARD,
    colorSchemePreset: LinDoColorSchemePreset = LinDoColorSchemePreset.LINDO_DEFAULT
): LinDoThemePalette {
    val base = if (visualStyle == LinDoVisualStyle.LIGHTWEIGHT) {
        if (!isDark) {
            LinDoThemePalette(
                isDark = false,
                themeOption = option,
                canvas = Color(0xFFFFFFFF),
                groupedCanvas = Color(0xFFFAFAFB),
                cardSurface = Color(0xFFFFFFFF),
                feedSurface = Color(0xFFFAFAFB),
                elevatedCardSurface = Color(0xFFFFFFFF),
                subtleSurface = Color(0xFFF3F4F6),
                navBarSurface = Color(0xFFF7F8FA),
                tonalPill = Color(0xFFEEF0F4),
                onTonalPill = Color(0xFF111827),
                inkPrimary = Color(0xFF111827),
                inkBody = Color(0xFF1F2937),
                inkSecondary = Color(0xFF525866),
                inkTertiary = Color(0xFF687080),
                hairline = Color(0xFFE9ECF0),
                accent = option.lightChipText,
                brandGold = option.lightChipText,
                logoDoColor = option.swatchColor,
                tabIndicatorColor = option.lightChipText,
                activeChipBg = androidx.compose.ui.graphics.lerp(Color.White, option.lightChipText, 0.08f),
                activeChipText = option.lightChipText,
                publishBtnBg = option.lightChipText,
                publishBtnContent = Color(0xFFFFFFFF),
                successContainer = Color(0xFFE6F5ED),
                onSuccessContainer = Color(0xFF166343),
                visualStyle = LinDoVisualStyle.LIGHTWEIGHT,
                colorSchemePreset = colorSchemePreset
            )
        } else {
            LinDoThemePalette(
                isDark = true,
                themeOption = option,
                canvas = Color(0xFF111214),
                groupedCanvas = Color(0xFF111214),
                cardSurface = Color(0xFF111214),
                feedSurface = Color(0xFF141619),
                elevatedCardSurface = Color(0xFF1A1D22),
                subtleSurface = Color(0xFF1A1D22),
                navBarSurface = Color(0xFF141619),
                tonalPill = Color(0xFF22252C),
                onTonalPill = Color(0xFFECEEF2),
                inkPrimary = Color(0xFFECEEF2),
                inkBody = Color(0xFFD4D7DD),
                inkSecondary = Color(0xFF949BA8),
                inkTertiary = Color(0xFF7D8492),
                hairline = Color(0xFF23262E),
                accent = option.darkChipText,
                brandGold = option.darkChipText,
                logoDoColor = option.swatchColor,
                tabIndicatorColor = option.darkChipText,
                activeChipBg = androidx.compose.ui.graphics.lerp(Color(0xFF111214), option.darkChipText, 0.13f),
                activeChipText = option.darkChipText,
                publishBtnBg = option.darkChipText,
                publishBtnContent = Color(0xFF111214),
                successContainer = Color(0xFF15352D),
                onSuccessContainer = Color(0xFF77DAB1),
                visualStyle = LinDoVisualStyle.LIGHTWEIGHT,
                colorSchemePreset = colorSchemePreset
            )
        }
    } else if (!isDark) {
        LinDoThemePalette(
            isDark = false,
            themeOption = option,
            canvas = Color(0xFFF4F6F8),
            groupedCanvas = Color(0xFFECEEF2),
            cardSurface = Color(0xFFF4F6F8),
            feedSurface = Color(0xFFECEEF2),
            elevatedCardSurface = Color(0xFFFAFBFD),
            subtleSurface = Color(0xFFE7E9ED),
            navBarSurface = Color(0xFFE5E7EB),
            tonalPill = Color(0xFFDFE1E5),
            onTonalPill = Color(0xFF161A22),
            inkPrimary = Color(0xFF161A22),
            inkBody = Color(0xFF242933),
            inkSecondary = Color(0xFF4F5665),
            inkTertiary = Color(0xFF5F6776),
            hairline = Color(0xFFD9DCE2),
            accent = option.lightChipText,
            brandGold = if (option == BrandThemeOption.OFFICIAL_GOLD) Color(0xFF936000) else option.lightChipText,
            logoDoColor = Color(0xFFF59E0B),
            tabIndicatorColor = option.lightChipText,
            activeChipBg = option.lightChipBg,
            activeChipText = option.lightChipText,
            publishBtnBg = if (option == BrandThemeOption.OFFICIAL_GOLD) option.swatchColor else option.lightChipText,
            publishBtnContent = if (option == BrandThemeOption.OFFICIAL_GOLD) Color(0xFF111827) else Color.White,
            successContainer = Color(0xFFDCFCE7),
            onSuccessContainer = Color(0xFF166534),
            colorSchemePreset = colorSchemePreset
        )
    } else {
        LinDoThemePalette(
            isDark = true,
            themeOption = option,
            canvas = Color(0xFF101217),
            groupedCanvas = Color(0xFF101217),
            cardSurface = Color(0xFF101217),
            feedSurface = Color(0xFF101217),
            elevatedCardSurface = Color(0xFF181B22),
            subtleSurface = Color(0xFF181B22),
            navBarSurface = Color(0xFF11141B),
            tonalPill = Color(0xFF212631),
            onTonalPill = Color(0xFFDADBDF),
            inkPrimary = Color(0xFFDADBDF),
            inkBody = Color(0xFFC9CBCF),
            inkSecondary = Color(0xFF969CA8),
            inkTertiary = Color(0xFF767E8D),
            hairline = Color(0xFF1E222B),
            accent = option.darkChipText,
            brandGold = option.darkChipText,
            logoDoColor = Color(0xFFF59E0B),
            tabIndicatorColor = option.darkChipText,
            activeChipBg = option.darkChipBg,
            activeChipText = option.darkChipText,
            publishBtnBg = option.darkChipText,
            publishBtnContent = Color(0xFF111827),
            successContainer = Color(0xFF143327),
            onSuccessContainer = Color(0xFF86EFAC),
            colorSchemePreset = colorSchemePreset
        )
    }

    return when (colorSchemePreset) {
        LinDoColorSchemePreset.LINDO_DEFAULT -> base
        LinDoColorSchemePreset.LINUXDO_WEB -> if (isDark) {
            base.copy(
                canvas = Color(0xFF222222),
                groupedCanvas = Color(0xFF1E1E1E),
                cardSurface = if (base.isLightweight) Color(0xFF222222) else Color(0xFF2A2A2A),
                feedSurface = Color(0xFF222222),
                elevatedCardSurface = Color(0xFF303030),
                subtleSurface = Color(0xFF1C1C1C),
                navBarSurface = Color(0xFF1C1C1C),
                tonalPill = Color(0xFF363636),
                onTonalPill = Color(0xFFDDDDDD),
                inkPrimary = Color(0xFFDDDDDD),
                inkBody = Color(0xFFD2D2D2),
                inkSecondary = Color(0xFF9A9A9A),
                inkTertiary = Color(0xFF7E7E7E),
                hairline = Color(0xFF383838)
            )
        } else {
            base.copy(
                canvas = Color(0xFFFFFFFF),
                groupedCanvas = Color(0xFFF5F6F7),
                cardSurface = Color(0xFFFFFFFF),
                feedSurface = Color(0xFFF5F6F7),
                elevatedCardSurface = Color(0xFFFFFFFF),
                subtleSurface = Color(0xFFF5F6F7),
                navBarSurface = Color(0xFFFFFFFF),
                tonalPill = Color(0xFFEAECEF),
                onTonalPill = Color(0xFF222222),
                inkPrimary = Color(0xFF222222),
                inkBody = Color(0xFF222222),
                inkSecondary = Color(0xFF646464),
                inkTertiary = Color(0xFF7A7A7A),
                hairline = Color(0xFFE5E7EB)
            )
        }
        LinDoColorSchemePreset.SOFT_CHARCOAL -> if (isDark) {
            base.copy(
                canvas = Color(0xFF1C2128),
                groupedCanvas = Color(0xFF191E24),
                cardSurface = if (base.isLightweight) Color(0xFF1C2128) else Color(0xFF22272E),
                feedSurface = Color(0xFF1C2128),
                elevatedCardSurface = Color(0xFF272D36),
                subtleSurface = Color(0xFF272D36),
                navBarSurface = Color(0xFF171B21),
                tonalPill = Color(0xFF2D333B),
                onTonalPill = Color(0xFFDCE3EA),
                inkPrimary = Color(0xFFDCE3EA),
                inkBody = Color(0xFFCDD5DF),
                inkSecondary = Color(0xFF909DAB),
                inkTertiary = Color(0xFF768390),
                hairline = Color(0xFF373E47)
            )
        } else {
            base.copy(
                canvas = Color(0xFFF2F4F7),
                groupedCanvas = Color(0xFFEAECEF),
                cardSurface = Color(0xFFF7F8FA),
                feedSurface = Color(0xFFEAECEF),
                elevatedCardSurface = Color(0xFFFFFFFF),
                subtleSurface = Color(0xFFE4E7EC),
                navBarSurface = Color(0xFFE9ECF1),
                tonalPill = Color(0xFFDCE0E6),
                onTonalPill = Color(0xFF1D242E),
                inkPrimary = Color(0xFF1D242E),
                inkBody = Color(0xFF2A323F),
                inkSecondary = Color(0xFF545E6D),
                inkTertiary = Color(0xFF6B7585),
                hairline = Color(0xFFD5DAE2)
            )
        }
    }
}

/**
 * 莫兰迪低饱和版块色彩映射（雾霾蓝 / 鼠尾草绿 / 暖琥珀金 / 浅绯粉）
 */
internal fun resolveMorandiCategoryColors(categoryName: String, isDark: Boolean): Pair<Color, Color> {
    return when {
        categoryName.contains("开发") || categoryName.contains("快讯") || categoryName.contains("读书") -> {
            if (isDark) Color(0xFF1E293B) to Color(0xFF93C5FD)
            else Color(0xFFEEF3F8) to Color(0xFF3B6E9C)
        }
        categoryName.contains("资源") || categoryName.contains("文档") || categoryName.contains("扬帆") -> {
            if (isDark) Color(0xFF143327) to Color(0xFF6EE7B7)
            else Color(0xFFEDF6F0) to Color(0xFF2E7D5B)
        }
        categoryName.contains("搞七") || categoryName.contains("福利") || categoryName.contains("市场") -> {
            if (isDark) Color(0xFF3B2A10) to Color(0xFFFCD34D)
            else Color(0xFFFDF6E9) to Color(0xFFB7791F)
        }
        else -> {
            if (isDark) Color(0xFF3B1A1F) to Color(0xFFFCA5A5)
            else Color(0xFFFCEFF0) to Color(0xFFC53030)
        }
    }
}

/** Android 运行时（折叠屏 / 平板宽屏沿用移动端底部导航；桌面 JVM 保持侧栏）。 */
internal val detectedAndroidRuntime: Boolean by lazy {
    System.getProperty("java.vm.name")?.contains("Dalvik", ignoreCase = true) == true
}

internal var isAndroidRuntimeOverrideForTest: Boolean? = null

internal val isAndroidRuntime: Boolean
    get() = isAndroidRuntimeOverrideForTest ?: detectedAndroidRuntime

/** 悬浮底栏占用高度（不含系统导航区）：外边距 10dp + 胶囊 58dp，再留 12dp 间距。 */
internal val FloatingNavClearance = 80.dp
internal val NavigationTopGap = 6.dp
internal val NavigationBottomGap = 10.dp
internal val ReaderActionMargin = 12.dp

internal val LightPalette = buildLinDoPalette(isDark = false, option = BrandThemeOption.WARM_ORANGE)
internal val DarkPalette = buildLinDoPalette(isDark = true, option = BrandThemeOption.WARM_ORANGE)

internal val LocalPalette = staticCompositionLocalOf { LightPalette }

internal fun buildMaterialSchemeFromPalette(palette: LinDoThemePalette) = if (palette.isDark) {
    darkColorScheme(
        primary = palette.brandGold,
        onPrimary = Color(0xFF101217),
        primaryContainer = palette.activeChipBg,
        onPrimaryContainer = palette.activeChipText,
        secondary = palette.brandGold,
        onSecondary = palette.onAccent,
        secondaryContainer = palette.activeChipBg,
        onSecondaryContainer = palette.activeChipText,
        tertiary = palette.brandGold,
        onTertiary = palette.onAccent,
        tertiaryContainer = palette.activeChipBg,
        onTertiaryContainer = palette.activeChipText,
        surfaceTint = palette.brandGold,
        inversePrimary = if (palette.isDark) palette.themeOption.lightChipText else palette.themeOption.darkChipText,
        background = palette.canvas,
        onBackground = palette.inkPrimary,
        surface = palette.cardSurface,
        onSurface = palette.inkPrimary,
        surfaceVariant = palette.subtleSurface,
        onSurfaceVariant = palette.inkSecondary,
        outlineVariant = palette.hairline
    )
} else {
    lightColorScheme(
        primary = palette.brandGold,
        onPrimary = Color.White,
        primaryContainer = palette.activeChipBg,
        onPrimaryContainer = palette.activeChipText,
        secondary = palette.brandGold,
        onSecondary = palette.onAccent,
        secondaryContainer = palette.activeChipBg,
        onSecondaryContainer = palette.activeChipText,
        tertiary = palette.brandGold,
        onTertiary = palette.onAccent,
        tertiaryContainer = palette.activeChipBg,
        onTertiaryContainer = palette.activeChipText,
        surfaceTint = palette.brandGold,
        inversePrimary = if (palette.isDark) palette.themeOption.lightChipText else palette.themeOption.darkChipText,
        background = palette.canvas,
        onBackground = palette.inkPrimary,
        surface = palette.cardSurface,
        onSurface = palette.inkPrimary,
        surfaceVariant = palette.subtleSurface,
        onSurfaceVariant = palette.inkSecondary,
        outlineVariant = palette.hairline
    )
}

internal val DarkMaterialScheme = buildMaterialSchemeFromPalette(DarkPalette)

internal val LocalFontScale = staticCompositionLocalOf { 0.92f }
internal val LocalTargetFontScale = staticCompositionLocalOf { 0.92f }

