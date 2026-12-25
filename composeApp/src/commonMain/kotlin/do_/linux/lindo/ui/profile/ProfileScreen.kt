// @contract
// Owned state:    UI-scoped Compose remember/state (CommunityProfileScreen, tiles, badge sheets)
// Inputs/Events:  same package do_.linux.lindo.ui
// Forbidden:      adding business/network policy logic inside UI composables; keep <60KB bytecode per @Composable
// Log tag:        [ui.profile]
// Targeted test:  scripts/fast-verify.sh --compose-only

package do_.linux.lindo.ui.profile

import do_.linux.lindo.ui.*
import do_.linux.lindo.ui.auth.*
import do_.linux.lindo.ui.components.*
import do_.linux.lindo.ui.home.*
import do_.linux.lindo.ui.messages.*
import do_.linux.lindo.ui.navigation.*
import do_.linux.lindo.ui.overlays.*
import do_.linux.lindo.ui.theme.*
import do_.linux.lindo.core.links.NativeFeature
import do_.linux.lindo.core.update.AppUpdateManager
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.key
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.pointer.PointerIcon
import androidx.compose.ui.input.pointer.pointerHoverIcon
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import do_.linux.lindo.core.copy.*
import do_.linux.lindo.core.model.GrantedBadge
import do_.linux.lindo.core.model.UserFullProfileSummary
import do_.linux.lindo.core.session.AuthenticatedUserProfile
import do_.linux.lindo.core.network.LinuxDoRepository
import do_.linux.lindo.core.network.SavedAccounts
import do_.linux.lindo.core.compose.*
import do_.linux.lindo.core.diagnostics.LinDoDiagnosticLogger
import do_.linux.lindo.core.badge.UniversalBadgeEngine
import do_.linux.lindo.core.site.LinuxDoSiteRules
import do_.linux.lindo.core.site.AuthorFeedbackSpec
import do_.linux.lindo.ui.components.LinDoIcons
import do_.linux.lindo.ui.components.LocalLinDoNetworkRestoreVersion
import do_.linux.lindo.ui.components.LocalSiteVerificationRestoreVersion
import do_.linux.lindo.ui.components.PostGrantedBadgeIcon
import lindo.composeapp.generated.resources.*
import do_.linux.lindo.ui.components.UniversalBadgeChip
import do_.linux.lindo.ui.components.UserTitleTag
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withContext
import kotlinx.coroutines.launch
import do_.linux.lindo.ui.composer.WorkbenchCompactInputBox

/**
 * 理想型社区（Warm Minimalist Editorial）「我的」页（对齐参考图 4 + 主题色选择器）：
 * 1. 顶栏：「我的」大标题 + 右侧主题切换图标
 * 2. 紧凑个人身份卡片（无 Linux.do 外圈头像 + 真实等级 + `@username` + 编辑/切换/退出）
 * 3. 顶部 4 项线性图标快捷栏：`我的收藏` | `阅读历史` | `草稿箱` | `我的活动`
 * 4. 暖米金成长激励横幅卡：「每一次分享，都有回响 · 查看等级、徽章与成长记录」
 * 5. 主题色与双模式布局卡片：支持 `官方黑白黄（默认）` / `理想绯红` / `极客海蓝` / `竹林青绿` 一键切换，以及 `精巧卡片 / 紧凑列表` 密度切换
 * 6. 极简双行功能菜单列表：`我的社区`、`关注与粉丝`、`社区积分`、`订阅与权益`、`生态服务`、`创作与管理`、`关于 Lindo`
 */
@Composable
internal fun CommunityProfileScreen(
    isDarkTheme: Boolean,
    wideSplitEnabled: Boolean = true,
    showWideLayoutOption: Boolean = false,
    onToggleWideSplit: () -> Unit = {},
    themeOption: BrandThemeOption = BrandThemeOption.WARM_ORANGE,
    themeStyle: LinDoVisualStyle = LinDoVisualStyle.STANDARD,
    isCompactFeed: Boolean = true,
    defaultSearchExpanded: Boolean = true,
    fontScale: Float,
    enableAnimations: Boolean,
    isAuthorized: Boolean,
    currentUser: AuthenticatedUserProfile?,
    fullProfile: UserFullProfileSummary?,
    onAutoRefreshProfile: () -> Unit,
    onSelectThemeOption: (BrandThemeOption) -> Unit = {},
    onSelectThemeStyle: (LinDoVisualStyle) -> Unit = {},
    onOpenAppIcon: (() -> Unit)? = null,
    onToggleCompactFeed: () -> Unit = {},
    onDefaultSearchExpandedChange: (Boolean) -> Unit = {},
    onToggleDark: () -> Unit,
    onChangeFontScale: (Float) -> Unit,
    onToggleAnimations: () -> Unit,
    onOpenNotifications: () -> Unit,
    onOpenMyTopics: () -> Unit = {},
    onOpenActivities: () -> Unit,
    onOpenBookmarks: () -> Unit,
    onOpenReadHistory: () -> Unit = {},
    onOpenCloudDrafts: () -> Unit = {},
    onOpenPrivateMessages: () -> Unit,
    onOpenFollowSheet: () -> Unit = {},
    onOpenAboutSheet: () -> Unit = {},
    onOpenDebugDiagnostics: () -> Unit = {},
    onInspectBadge: (GrantedBadge) -> Unit,
    onOpenBadgesCenter: () -> Unit = {},
    onOpenAuthSheet: () -> Unit,
    onGenerateQrLogin: () -> Unit = {},
    onScanQrLogin: () -> Unit = {},
    onTriggerManualSiteVerify: (() -> Unit)? = null,
    lastSiteVerifiedAtMs: Long? = null,
    onOpenWebUrl: (String) -> Unit = {},
    onOpenPinnedTopics: () -> Unit = {},
    onOpenFeedbackTopic: () -> Unit = { onOpenWebUrl("https://linux.do/t/topic/$LINDO_FEEDBACK_TOPIC_ID") },
    onMessageAuthor: () -> Unit = onOpenPrivateMessages,
    onRequestLogin: () -> Unit,
    onRequestGuestLogin: (String, String) -> Unit = { _, _ -> onRequestLogin() },
    onLogout: () -> Unit,
    listState: androidx.compose.foundation.lazy.LazyListState = androidx.compose.foundation.lazy.rememberLazyListState()
) {
    val palette = LocalPalette.current

    // 进入个人中心按冷却节流拉取个人资料，避免频繁切换底栏反复请求
    LaunchedEffect(isAuthorized, currentUser?.username) {
        if (isAuthorized) {
            onAutoRefreshProfile()
        }
    }

    val displayUsername = fullProfile?.username?.takeIf { it.isNotBlank() }
        ?: currentUser?.username?.takeIf { it.isNotBlank() && it != "linuxdo_user" }
        ?: ""
    val displayName = LinuxDoSiteRules.sanitizeNullableJsonText(fullProfile?.displayName)
        ?: LinuxDoSiteRules.sanitizeNullableJsonText(currentUser?.displayName)
        ?: displayUsername.ifBlank { LinDoMessagesCopy.SYNCING_PROFILE.text }
    val avatarUrl = fullProfile?.avatarTemplate?.takeIf { it.isNotBlank() }
        ?: currentUser?.avatarTemplate
    val trustLevel = fullProfile?.trustLevel ?: currentUser?.trustLevel
    val userTitle = LinuxDoSiteRules.sanitizeNullableJsonText(fullProfile?.title)
        ?: LinuxDoSiteRules.sanitizeNullableJsonText(currentUser?.userTitle)
    fun promptGuest(scenario: GuestGateScenario) =
        onRequestGuestLogin(scenario.titleCopy.text, scenario.subtitleCopy.text)

    var profileHeaderHeightPx by remember { mutableIntStateOf(0) }
    val profileDensity = LocalDensity.current
    val profileStatusTopInset = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val profileTopClearance = if (profileHeaderHeightPx > 0) {
        with(profileDensity) { profileHeaderHeightPx.toDp() }
    } else {
        profileStatusTopInset + LinDoTokens.PageHeaderHeight
    }
    @Composable
    fun renderProfileHeader(
        modifier: Modifier = Modifier,
        transparentBackground: Boolean = false
    ) {
        LinDoPageHeader(
            title = LinDoFeedCopy.TAB_PROFILE.text,
            modifier = modifier,
            transparentBackground = transparentBackground
        ) {
            Box(
                modifier = Modifier
                    .size(34.dp)
                    .clip(CircleShape)
                    .pointerHoverIcon(PointerIcon.Hand)
                    .clickable(onClick = onToggleDark),
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    imageVector = if (isDarkTheme) LinDoIcons.Sun else LinDoIcons.Moon,
                    contentDescription = if (isDarkTheme) {
                        LinDoMessagesCopy.SWITCH_LIGHT_SHORT_DESC.text
                    } else {
                        LinDoMessagesCopy.SWITCH_DARK_SHORT_DESC.text
                    },
                    modifier = Modifier.size(LinDoTokens.IconL),
                    tint = palette.inkPrimary
                )
            }
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(palette.cardSurface)
    ) {
        // Eagerly touch singleton snapshot holders in regular composition so LazyColumn scroll measure subcomposition never triggers lazy <clinit> inside an unapplied measure snapshot.
        remember {
            do_.linux.lindo.core.network.EchRoutingPolicy.mode
            CommunityCustomization.preferences
            AppUpdateManager.checking
        }
        Column(modifier = Modifier.fillMaxSize()) {

            BoxWithConstraints(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth()
                    .background(palette.cardSurface)
            ) {
                val wideSidePad = ((maxWidth - 768.dp) / 2f).coerceAtLeast(0.dp)
                LazyColumn(
                    state = listState,
                    modifier = Modifier
                        .fillMaxSize()
                        .background(palette.cardSurface),
                    contentPadding = PaddingValues(
                        start = wideSidePad,
                        end = wideSidePad,
                        top = profileTopClearance,
                        bottom = 128.dp
                    )
                ) {
            // 1. 个人信息与顶部 4 项线性图标快捷栏（统一 16dp 左右基准线）
            item {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(palette.cardSurface)
                        .padding(horizontal = LinDoTokens.PageHorizontalPadding, vertical = 16.dp)
                ) {
                    if (isAuthorized) PendingBrowserSessionNotice(onOpenAuthSheet)
                    BoxWithConstraints(Modifier.fillMaxWidth()) {
                        val fontScale = LocalDensity.current.fontScale
                        val shortcutWidth = 420.dp * fontScale
                        val inlineShortcuts = isAuthorized && maxWidth >= 660.dp * fontScale
                        val stackShortcutLabels = !inlineShortcuts && maxWidth < 432.dp * fontScale
                        FlowRow(
                            modifier = Modifier.fillMaxWidth(),
                            maxItemsInEachRow = if (inlineShortcuts) 2 else 1,
                            horizontalArrangement = Arrangement.spacedBy(14.dp),
                            verticalArrangement = Arrangement.spacedBy(14.dp),
                            itemVerticalAlignment = Alignment.CenterVertically
                        ) {
                            Row(
                                modifier = Modifier.weight(1f),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                if (isAuthorized) {
                                    GoogleAccountRingAvatar(
                                        letter = displayName.ifBlank { "L" },
                                        username = displayUsername.ifBlank { displayName.ifBlank { "L" } },
                                        avatarUrl = avatarUrl,
                                        animatedAvatar = fullProfile?.animatedAvatar ?: currentUser?.animatedAvatar,
                                        primaryGroupName = fullProfile?.primaryGroupName,
                                        flair = fullProfile?.flair,
                                        avatarSize = 52.dp
                                    )
                                } else {
                                    Box(
                                        modifier = Modifier
                                            .size(52.dp)
                                            .clip(CircleShape)
                                            .background(palette.subtleSurface)
                                            .border(0.5.dp, palette.hairline, CircleShape)
                                            .clickable {
                                                onRequestGuestLogin(
                                                    LinDoAuthCopy.GUEST_DEFAULT_TITLE.text,
                                                    LinDoAuthCopy.GUEST_PROFILE_WELCOME_SUBTITLE.text
                                                )
                                            },
                                        contentAlignment = Alignment.Center
                                    ) {
                                        Icon(
                                            imageVector = LinDoIcons.User,
                                            contentDescription = LinDoMessagesCopy.GUEST_DISPLAY_NAME.text,
                                            modifier = Modifier.size(22.dp),
                                            tint = palette.inkSecondary
                                        )
                                    }
                                }

                                Spacer(modifier = Modifier.width(12.dp))

                                Column(modifier = Modifier.weight(1f)) {
                                    if (isAuthorized) {
                                        Row(
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                                        ) {
                                            Text(
                                                text = displayName,
                                                fontSize = 18.sp,
                                                lineHeight = 22.sp,
                                                fontWeight = FontWeight.Bold,
                                                color = palette.inkPrimary,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis,
                                                modifier = Modifier.weight(1f, fill = false)
                                            )
                                            if (trustLevel != null) {
                                                Text(
                                                    text = "Lv.$trustLevel",
                                                    fontSize = 11.sp,
                                                    lineHeight = 15.sp,
                                                    fontWeight = FontWeight.SemiBold,
                                                    color = palette.activeChipText,
                                                    maxLines = 1,
                                                    modifier = Modifier
                                                        .background(palette.activeChipBg, CircleShape)
                                                        .padding(horizontal = 8.dp, vertical = 2.dp)
                                                        .semantics {
                                                            contentDescription = DiscourseTrustLevel.displayLabel(trustLevel)
                                                        }
                                                )
                                            }
                                        }

                                        if (displayUsername.isNotBlank() || userTitle != null) {
                                            Spacer(Modifier.height(4.dp))
                                            FlowRow(
                                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                                verticalArrangement = Arrangement.spacedBy(2.dp),
                                                itemVerticalAlignment = Alignment.CenterVertically
                                            ) {
                                                if (displayUsername.isNotBlank()) {
                                                    Text(
                                                        text = LinDoCommonCopy.AT_USERNAME.format(displayUsername),
                                                        fontSize = LinDoTokens.Meta,
                                                        lineHeight = 16.sp,
                                                        color = palette.inkSecondary,
                                                        maxLines = 1,
                                                        overflow = TextOverflow.Ellipsis
                                                    )
                                                }
                                                if (userTitle != null) UserTitleTag(title = userTitle)
                                            }
                                        }
                                    } else {
                                        Text(
                                            text = LinDoMessagesCopy.GUEST_DISPLAY_NAME.text,
                                            fontSize = 18.sp,
                                            lineHeight = 22.sp,
                                            fontWeight = FontWeight.Bold,
                                            color = palette.inkPrimary,
                                            maxLines = 1
                                        )
                                        Spacer(modifier = Modifier.height(3.dp))
                                        Text(
                                            text = LinDoMessagesCopy.GUEST_SYNC_HINT.text,
                                            fontSize = LinDoTokens.Meta,
                                            lineHeight = 15.sp,
                                            color = palette.inkSecondary,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis
                                        )
                                    }
                                }

                                if (!isAuthorized) {
                                    TextButton(
                                        onClick = onRequestLogin,
                                        contentPadding = PaddingValues(horizontal = 8.dp, vertical = 4.dp)
                                    ) {
                                        Text(
                                            text = LinDoCommonCopy.LOGIN.text,
                                            fontSize = 14.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            color = palette.activeChipText
                                        )
                                    }
                                }
                            }

                            val topActions = listOf(
                                Triple("我的帖子", LinDoIcons.BookOpen) {
                                    if (isAuthorized) onOpenMyTopics()
                                    else promptGuest(GuestGateScenario.ACTIVITIES)
                                },
                                Triple(LinDoMessagesCopy.QUICK_BOOKMARKS.text, LinDoIcons.Bookmark) {
                                    if (isAuthorized) onOpenBookmarks()
                                    else promptGuest(GuestGateScenario.BOOKMARKS_CENTER)
                                },
                                Triple(LinDoMessagesCopy.QUICK_HISTORY.text, LinDoIcons.HistoryClock) {
                                    if (isAuthorized) onOpenReadHistory()
                                    else promptGuest(GuestGateScenario.READ_HISTORY)
                                },
                                Triple(LinDoMessagesCopy.QUICK_DRAFTS.text, LinDoIcons.FileText) {
                                    if (isAuthorized) onOpenCloudDrafts()
                                    else promptGuest(GuestGateScenario.CLOUD_DRAFTS)
                                },
                                Triple(LinDoMessagesCopy.QUICK_ACTIVITY.text, LinDoIcons.Calendar) {
                                    if (isAuthorized) onOpenActivities()
                                    else promptGuest(GuestGateScenario.ACTIVITIES)
                                }
                            )

                            Row(
                                modifier = (if (inlineShortcuts) Modifier.width(shortcutWidth) else Modifier.fillMaxWidth())
                                    .background(palette.subtleSurface, LinDoTokens.ShapeM)
                                    .padding(4.dp)
                            ) {
                                topActions.forEach { (label, iconVec, action) ->
                                    val itemWeight = if (!stackShortcutLabels && label.length >= 4) 1.22f else 1f
                                    val target = Modifier
                                        .weight(itemWeight)
                                        .heightIn(min = 48.dp)
                                        .clip(LinDoTokens.ShapeS)
                                        .clickable(role = Role.Button, onClick = action)
                                        .padding(vertical = 4.dp)
                                    val content: @Composable () -> Unit = {
                                        Icon(iconVec, null, Modifier.size(18.dp), tint = palette.inkPrimary)
                                        Text(
                                            text = label,
                                            fontSize = if (stackShortcutLabels) 12.sp else 12.8.sp,
                                            fontWeight = FontWeight.Medium,
                                            color = palette.inkSecondary,
                                            maxLines = 1,
                                            softWrap = false,
                                            overflow = TextOverflow.Ellipsis
                                        )
                                    }
                                    if (stackShortcutLabels) {
                                        Column(
                                            target,
                                            verticalArrangement = Arrangement.spacedBy(2.dp, Alignment.CenterVertically),
                                            horizontalAlignment = Alignment.CenterHorizontally
                                        ) { content() }
                                    } else {
                                        Row(
                                            target,
                                            horizontalArrangement = Arrangement.spacedBy(5.dp, Alignment.CenterHorizontally),
                                            verticalAlignment = Alignment.CenterVertically
                                        ) { content() }
                                    }
                                }
                            }
                        }
                    }

                    if (isAuthorized) {
                        Spacer(modifier = Modifier.height(10.dp))
                        ProfileAssetQuickRow(
                            onOpenConnect = { onOpenWebUrl(PROFILE_CONNECT_URL) },
                            onOpenCredit = { onOpenWebUrl(PROFILE_CREDIT_URL) },
                            onOpenCdk = { onOpenWebUrl(PROFILE_CDK_URL) },
                            connectLabel = resolveConnectQuickChipLabel(trustLevel)
                        )
                    } else {
                        Spacer(modifier = Modifier.height(10.dp))
                        ProfileAssetQuickRow(
                            onOpenConnect = { promptGuest(GuestGateScenario.CONNECT) },
                            onOpenCredit = {
                                onRequestGuestLogin("登录后查看 Credit 积分", "登录 LINUX DO 账号后可访问 Credit 积分中心")
                            },
                            onOpenCdk = {
                                onRequestGuestLogin("登录后访问 CDK 分发", "登录 LINUX DO 账号后可发布与领取社区福利")
                            }
                        )
                    }

                    if (isAuthorized && fullProfile != null && fullProfile.badges.isNotEmpty()) {
                        Spacer(modifier = Modifier.height(12.dp))
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .horizontalScroll(rememberScrollState()),
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            fullProfile.badges.forEach { badge ->
                                UniversalBadgeChip(
                                    badge = badge,
                                    compact = true,
                                    onClick = onInspectBadge
                                )
                            }
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                modifier = Modifier
                                    .clip(RoundedCornerShape(6.dp))
                                    .clickable { onOpenBadgesCenter() }
                                    .padding(horizontal = 4.dp, vertical = 3.5.dp)
                            ) {
                                Text(
                                    text = LinDoMessagesCopy.ALL_BADGES_COUNT.format(
                                        fullProfile.badgeCount.coerceAtLeast(fullProfile.badges.distinctBy { it.id }.size)
                                    ),
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = palette.inkSecondary,
                                    maxLines = 1
                                )
                                Spacer(modifier = Modifier.width(2.dp))
                                Icon(
                                    imageVector = LinDoIcons.ChevronRight,
                                    contentDescription = null,
                                    modifier = Modifier.size(12.dp),
                                    tint = palette.inkTertiary
                                )
                            }
                        }
                    }
                }
                HorizontalDivider(thickness = 0.5.dp, color = palette.hairline)
            }

            // LD-193: 5 canonical default-collapsed top-level Accordion groups
            item(key = "settings_accordion_groups") {
                val customPrefs = CommunityCustomization.preferences
                val fontScalePreset = ReaderFontScalePreset.fromScale(fontScale)
                var openAppearance by remember { mutableStateOf(false) }
                var openReading by remember { mutableStateOf(false) }
                var openNavigation by remember { mutableStateOf(false) }
                var openAccount by remember { mutableStateOf(false) }
                var openNetwork by remember { mutableStateOf(false) }

                val appearanceSummary = "${appearanceLabel(AppAppearance.appearance)} · ${
                    if (themeStyle == LinDoVisualStyle.LIGHTWEIGHT) "轻量" else themeOption.label
                }"
                val readingSummary = "${FeedDensityMode.entries.first { it.isCompact == isCompactFeed }.labelCopy.text} · ${fontScalePreset.labelCopy.text} · ${
                    if (customPrefs.flatPostStreamLayout) "平铺" else "楼中楼"
                }"
                val defaultSortSummary = when (customPrefs.defaultFeedSort) {
                    "hot" -> "热门"
                    "new" -> "新帖"
                    "unread" -> "未读"
                    "follow" -> "关注"
                    else -> "动态"
                }
                val accountSummary = if (isAuthorized) {
                    currentUser?.username?.let { "@$it" }.orEmpty()
                } else if (SavedAccounts.accounts.isNotEmpty()) {
                    "已保存 ${SavedAccounts.accounts.size} 个账号"
                } else {
                    "未登录"
                }
                val networkSummary = do_.linux.lindo.core.network.EchRoutingPolicy.mode.labelZh

                Column(Modifier.fillMaxWidth().background(palette.cardSurface)) {
                    // 1. 外观与主题
                    SettingsAccordionGroup(
                        groupKey = "appearance",
                        icon = LinDoIcons.Palette,
                        title = "外观与主题",
                        summary = appearanceSummary,
                        expanded = openAppearance,
                        onToggle = { openAppearance = !openAppearance }
                    ) {
                        ExpandableSetting(LinDoIcons.Sun, "外观", appearanceLabel(AppAppearance.appearance),
                            valueVisual = { SettingsAppearanceVisual(AppAppearance.appearance, palette.inkSecondary) }) {
                            AppearanceChoices(AppAppearance.appearance, AppAppearance::selectAppearance)
                        }
                        ExpandableSetting(
                            LinDoIcons.Layers,
                            "界面主题",
                            themeStyle.label, share = NativeFeature.APPEARANCE
                        ) {
                            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                SettingsChoices(
                                    options = LinDoVisualStyle.entries,
                                    selected = themeStyle,
                                    label = { it.label },
                                    optionVisual = { style, tint ->
                                        Icon(
                                            imageVector = if (style == LinDoVisualStyle.LIGHTWEIGHT) LinDoIcons.Layers else LinDoIcons.Sparkles,
                                            contentDescription = null,
                                            modifier = Modifier.size(15.dp),
                                            tint = tint
                                        )
                                    },
                                    onSelect = onSelectThemeStyle
                                )
                                Text(
                                    text = if (themeStyle == LinDoVisualStyle.LIGHTWEIGHT) {
                                        "保留主题色，自动关闭装饰动效并隐藏看板娘形象"
                                    } else {
                                        "标准主题（默认）：保留毛玻璃层次、品牌主题色与社区视觉细节"
                                    },
                                    fontSize = 12.sp,
                                    lineHeight = 17.sp,
                                    color = palette.inkTertiary
                                )
                            }
                        }
                        val currentPreset = customPrefs.colorSchemePreset
                        ExpandableSetting(
                            LinDoIcons.Sliders,
                            "配色预设",
                            currentPreset.label,
                            valueVisual = {
                                Box(
                                    modifier = Modifier
                                        .size(16.dp)
                                        .clip(CircleShape)
                                        .background(if (isDarkTheme) currentPreset.darkSwatch else currentPreset.lightSwatch)
                                        .border(0.5.dp, palette.hairline, CircleShape)
                                )
                            }
                        ) {
                            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                SettingsChoices(
                                    options = LinDoColorSchemePreset.entries,
                                    selected = currentPreset,
                                    label = { it.label },
                                    optionVisual = { preset, _ ->
                                        Box(
                                            modifier = Modifier
                                                .size(13.dp)
                                                .clip(CircleShape)
                                                .background(if (isDarkTheme) preset.darkSwatch else preset.lightSwatch)
                                                .border(0.5.dp, palette.hairline, CircleShape)
                                        )
                                    },
                                    onSelect = { nextPreset ->
                                        CommunityCustomization.update(
                                            CommunityCustomization.preferences.copy(colorSchemePreset = nextPreset)
                                        )
                                    }
                                )
                                Text(
                                    text = currentPreset.description,
                                    fontSize = 12.sp,
                                    lineHeight = 17.sp,
                                    color = palette.inkTertiary
                                )
                            }
                        }
                        ExpandableSetting(
                            LinDoIcons.Palette,
                            LinDoMessagesCopy.ROW_THEME_COLOR.text,
                            themeOption.label,
                            valueVisual = { SettingsThemeSwatch(themeOption) }
                        ) {
                            SettingsThemeChoices(themeOption, onSelectThemeOption)
                        }
                        if (onOpenAppIcon != null) {
                            val icon = LocalLinDoAppIcon.current ?: LinDoAppIcon.Classic
                            LinDoSettingRow(
                                icon = LinDoIcons.AppsGrid,
                                title = LinDoMessagesCopy.ROW_APP_ICON.text,
                                showDivider = true,
                                onClick = onOpenAppIcon,
                                trailing = {
                                    val hideMascotNow = LocalLinDoHideMascot.current
                                    val displayedArtwork = icon.artwork.resolveDisplayedArtwork(hideMascotNow)
                                    LinDoLauncherIconTile(icon, Modifier.size(28.dp))
                                    Spacer(Modifier.width(8.dp))
                                    Text(
                                        displayedArtwork.label,
                                        fontSize = 13.sp,
                                        color = palette.inkTertiary
                                    )
                                    Spacer(Modifier.width(8.dp))
                                    Icon(LinDoIcons.ChevronRight, null, Modifier.size(14.dp), tint = palette.inkTertiary)
                                }
                            )
                        }
                        AppearanceMotionSwitchesSection(
                            enableAnimations = enableAnimations,
                            onToggleAnimations = onToggleAnimations,
                            showBottomDivider = false
                        )
                    }

                    // 2. 阅读与排版
                    SettingsAccordionGroup(
                        groupKey = "reading",
                        icon = LinDoIcons.BookOpen,
                        title = "阅读与排版",
                        summary = readingSummary,
                        expanded = openReading,
                        onToggle = { openReading = !openReading }
                    ) {
                        ExpandableSetting(
                            if (isCompactFeed) LinDoIcons.LayoutCompact else LinDoIcons.LayoutCards,
                            LinDoMessagesCopy.ROW_HOME_FEED_VIEW.text,
                            FeedDensityMode.entries.first { it.isCompact == isCompactFeed }.labelCopy.text,
                            valueVisual = { Icon(if (isCompactFeed) LinDoIcons.LayoutCompact else LinDoIcons.LayoutCards,
                                null, Modifier.size(18.dp), tint = palette.inkSecondary) }
                        ) {
                            SettingsChoices(FeedDensityMode.entries, FeedDensityMode.entries.first { it.isCompact == isCompactFeed },
                                label = { it.labelCopy.text },
                                optionVisual = { mode, tint -> Icon(if (mode.isCompact) LinDoIcons.LayoutCompact else LinDoIcons.LayoutCards,
                                    null, Modifier.size(16.dp), tint = tint) },
                                onSelect = { if (it.isCompact != isCompactFeed) onToggleCompactFeed() })
                        }
                        if (showWideLayoutOption) {
                            val wideMode = if (wideSplitEnabled) WideLayoutMode.SPLIT else WideLayoutMode.SINGLE
                            ExpandableSetting(LinDoIcons.KanbanBoard, "宽屏布局", wideMode.label) {
                                SettingsChoices(WideLayoutMode.entries, wideMode,
                                    label = { it.label },
                                    onSelect = { if (it.split != wideSplitEnabled) onToggleWideSplit() })
                            }
                        }
                        ExpandableSetting(LinDoIcons.Sliders, LinDoMessagesCopy.ROW_READING_FONT_SCALE.text, fontScalePreset.labelCopy.text,
                            valueVisual = { SettingsFontPreview(fontScalePreset.scale, palette.inkSecondary) }) {
                            SettingsFontSlider(fontScalePreset) { onChangeFontScale(it.scale) }
                        }
                        ReadingPreferencesSwitchesSection()
                    }

                    // 3. 导航与交互
                    SettingsAccordionGroup(
                        groupKey = "navigation",
                        icon = LinDoIcons.Compass,
                        title = "导航与交互",
                        summary = defaultSortSummary,
                        expanded = openNavigation,
                        onToggle = { openNavigation = !openNavigation }
                    ) {
                        NavigationInteractionSettingsSection()
                    }

                    // 4. 账号与社区
                    SettingsAccordionGroup(
                        groupKey = "account",
                        icon = LinDoIcons.User,
                        title = "账号与社区",
                        summary = accountSummary,
                        expanded = openAccount,
                        onToggle = { openAccount = !openAccount }
                    ) {
                        if (!isAuthorized || fullProfile?.badges.isNullOrEmpty()) {
                            LinDoSettingRow(
                                icon = LinDoIcons.Trophy,
                                title = LinDoMessagesCopy.ROW_BADGE_WALL.text,
                                onClick = onOpenBadgesCenter
                            )
                        }
                        LinDoSettingRow(
                            icon = LinDoIcons.Users,
                            title = LinDoMessagesCopy.ROW_FOLLOW_NETWORK.text,
                            onClick = {
                                if (isAuthorized) onOpenFollowSheet()
                                else promptGuest(GuestGateScenario.FOLLOW_LIST)
                            }
                        )
                        LinDoSettingRow(
                            icon = LinDoIcons.Sparkles,
                            title = "个人资料与站点偏好",
                            onClick = {
                                if (isAuthorized) onOpenWebUrl("https://linux.do/my/preferences")
                                else promptGuest(GuestGateScenario.PREFERENCES)
                            }
                        )
                        LinDoSettingRow(
                            icon = LinDoIcons.Globe,
                            title = LinDoAuthCopy.ACCOUNT_SESSION_TITLE.text,
                            value = accountSummary,
                            showDivider = true,
                            onClick = onOpenAuthSheet
                        )
                        LinDoSettingRow(
                            icon = LinDoIcons.QrCode,
                            title = "登录二维码",
                            value = if (isAuthorized) "生成登录码" else "扫码 / 口令登录",
                            showDivider = false,
                            onClick = {
                                if (isAuthorized) onGenerateQrLogin()
                                else onScanQrLogin()
                            }
                        )
                    }

                    // 5. 网络与系统
                    SettingsAccordionGroup(
                        groupKey = "network",
                        icon = LinDoIcons.Globe,
                        title = "网络与系统",
                        summary = networkSummary,
                        expanded = openNetwork,
                        onToggle = { openNetwork = !openNetwork }
                    ) {
                        if (!isAuthorized) GuestPreferenceRow()
                        NetworkRoutingSetting()

                        var showClearCacheDialog by remember { mutableStateOf(false) }
                        var cacheClearedStatus by remember { mutableStateOf<String?>(null) }
                        val context = coil3.compose.LocalPlatformContext.current
                        LaunchedEffect(cacheClearedStatus) {
                            if (cacheClearedStatus != null) {
                                delay(2800L)
                                cacheClearedStatus = null
                            }
                        }
                        suspend fun performLocalCacheClear() {
                            val imageLoader = coil3.SingletonImageLoader.get(context)
                            withContext(Dispatchers.IO) { imageLoader.diskCache?.clear() }
                            imageLoader.memoryCache?.clear()
                            LinuxDoRepository.clearAllLocalCaches()
                            cacheClearedStatus = "已清理"
                        }
                        LinDoSettingRow(
                            icon = LinDoIcons.Trash,
                            title = LinDoMessagesCopy.ROW_CLEAR_LOCAL_CACHE.text,
                            value = cacheClearedStatus.orEmpty(),
                            onClick = { showClearCacheDialog = true }
                        )
                        if (showClearCacheDialog) {
                            ClearCacheOptionsDialog(
                                onDismiss = { showClearCacheDialog = false },
                                onClearCache = { performLocalCacheClear() }
                            )
                        }

                        if (isAuthorized && currentUser != null) {
                            UserArchiveExportRow(currentUser.username, onOpenPrivateMessages, onOpenWebUrl)
                        }

                        var showFeedbackGuideDialog by remember { mutableStateOf(false) }
                        LinDoSettingRow(
                            icon = LinDoIcons.MessageCircle,
                            title = "问题与建议反馈",
                            value = "主贴 / @${AuthorFeedbackSpec.AUTHOR_USERNAME} / GitHub",
                            modifier = Modifier.testTag("profile_feedback_row"),
                            onClick = { showFeedbackGuideDialog = true }
                        )
                        if (showFeedbackGuideDialog) {
                            FeedbackGuideDialog(
                                onDismiss = { showFeedbackGuideDialog = false },
                                onOpenFeedbackTopic = onOpenFeedbackTopic,
                                onMessageAuthor = onMessageAuthor,
                                onOpenGitHubIssues = { onOpenWebUrl(LINDO_GITHUB_ISSUES_URL) }
                            )
                        }

                        LinDoSettingRow(
                            icon = LinDoIcons.FileText,
                            title = LinDoMessagesCopy.DIAGNOSTICS_SHEET_TITLE.text,
                            onClick = onOpenDebugDiagnostics
                        )

                        var updateCheckFeedback by remember { mutableStateOf<String?>(null) }
                        val settingScope = rememberCoroutineScope()
                        val latestUpdateInfo = AppUpdateManager.latestInfo
                        val isCheckingUpdate = AppUpdateManager.checking
                        LaunchedEffect(updateCheckFeedback) {
                            if (updateCheckFeedback != null) {
                                delay(2800L)
                                updateCheckFeedback = null
                            }
                        }
                        LinDoSettingRow(
                            icon = LinDoIcons.Download,
                            title = "检查更新",
                            onClick = {
                                settingScope.launch {
                                    val res = AppUpdateManager.checkForUpdates(openDialogWhenAvailable = true)
                                    res.onSuccess { info ->
                                        if (!info.hasUpdate) {
                                            updateCheckFeedback = "已是最新版本"
                                        }
                                    }.onFailure {
                                        if (AppUpdateManager.latestInfo?.hasUpdate != true) {
                                            updateCheckFeedback = AppUpdateManager.checkFailureLabel(it, "检查失败")
                                        }
                                    }
                                }
                            },
                            trailing = {
                                when {
                                    isCheckingUpdate -> {
                                        Text("检查中...", fontSize = 13.sp, color = palette.inkTertiary)
                                        Spacer(Modifier.width(6.dp))
                                    }
                                    latestUpdateInfo?.hasUpdate == true -> {
                                        Box(
                                            modifier = Modifier
                                                .size(6.dp)
                                                .clip(CircleShape)
                                                .background(palette.brandGold)
                                        )
                                        Spacer(Modifier.width(6.dp))
                                        Text(
                                            text = "v${latestUpdateInfo.latestVersionName}",
                                            fontSize = 13.sp,
                                            fontWeight = FontWeight.Medium,
                                            color = palette.inkPrimary
                                        )
                                        Spacer(Modifier.width(6.dp))
                                    }
                                    updateCheckFeedback != null -> {
                                        Text(updateCheckFeedback.orEmpty(), fontSize = 13.sp, color = palette.inkTertiary)
                                        Spacer(Modifier.width(6.dp))
                                    }
                                    else -> {
                                        Text("v${LinDoDiagnosticLogger.APP_VERSION_NAME}", fontSize = 13.sp, color = palette.inkTertiary)
                                        Spacer(Modifier.width(6.dp))
                                    }
                                }
                                Icon(LinDoIcons.ChevronRight, null, Modifier.size(14.dp), tint = palette.inkTertiary)
                            }
                        )

                        var showBetaConfirmDialog by remember { mutableStateOf(false) }
                        var betaCheckFeedback by remember { mutableStateOf<String?>(null) }
                        val isCheckingBeta = AppUpdateManager.betaChecking
                        LaunchedEffect(betaCheckFeedback) {
                            if (betaCheckFeedback != null) {
                                delay(4500L)
                                betaCheckFeedback = null
                            }
                        }
                        LinDoSettingRow(
                            icon = LinDoIcons.Sparkles,
                            title = "Beta 版本",
                            showDivider = betaCheckFeedback.isNullOrBlank(),
                            modifier = Modifier.testTag("profile_beta_update_row"),
                            onClick = {
                                if (!isCheckingBeta && !AppUpdateManager.downloading) {
                                    showBetaConfirmDialog = true
                                }
                            },
                            trailing = {
                                val betaTrailing = when {
                                    isCheckingBeta -> "检查中..."
                                    AppUpdateManager.downloading && AppUpdateManager.betaDialogVisible -> "下载中..."
                                    else -> "抢先体验"
                                }
                                Text(
                                    text = betaTrailing,
                                    fontSize = 13.sp,
                                    color = palette.inkTertiary,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                                Spacer(Modifier.width(6.dp))
                                Icon(LinDoIcons.ChevronRight, null, Modifier.size(14.dp), tint = palette.inkTertiary)
                            }
                        )
                        if (!betaCheckFeedback.isNullOrBlank()) {
                            Column(modifier = Modifier.fillMaxWidth()) {
                                Text(
                                    text = betaCheckFeedback.orEmpty(),
                                    fontSize = 12.sp,
                                    color = palette.inkSecondary,
                                    modifier = Modifier
                                        .testTag("profile_beta_feedback")
                                        .padding(start = 50.dp, end = LinDoTokens.PageHorizontalPadding, bottom = 10.dp)
                                )
                                HorizontalDivider(
                                    modifier = Modifier.padding(start = 50.dp),
                                    thickness = 0.5.dp,
                                    color = palette.hairline
                                )
                            }
                        }
                        if (showBetaConfirmDialog) {
                            BetaCheckPrompt({ showBetaConfirmDialog = false }) { betaCheckFeedback = it }
                        }

                        LinDoSettingRow(
                            icon = LinDoIcons.InfoCircle,
                            title = "关于 Lindo",
                            showDivider = false,
                            onClick = onOpenAboutSheet
                        )
                    }
                }
            }

            // 4. 列表最底部：退出登录（全宽平铺轻分割线风格）
            if (isAuthorized) {
                item {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(LinDoTokens.SettingRowHeight)
                            .background(palette.cardSurface)
                            .pointerHoverIcon(PointerIcon.Hand)
                            .rowClickable { onLogout() }
                            .padding(horizontal = LinDoTokens.PageHorizontalPadding),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.Center
                    ) {
                        Icon(
                            imageVector = LinDoIcons.LogOut,
                            contentDescription = LinDoAuthCopy.LOGOUT.text,
                            modifier = Modifier.size(LinDoTokens.IconS),
                            tint = Color(0xFFEF4444)
                        )
                        Spacer(modifier = Modifier.width(8.dp))
                        Text(
                            text = LinDoAuthCopy.LOGOUT_CURRENT_ACCOUNT.text,
                            fontSize = LinDoTokens.Body,
                            fontWeight = FontWeight.Medium,
                            color = Color(0xFFEF4444)
                        )
                    }
                    HorizontalDivider(thickness = 0.5.dp, color = palette.hairline)
                }
            }


                }
            }
        }
        Column(
            modifier = Modifier
                .align(Alignment.TopCenter)
                .fillMaxWidth()
                .onSizeChanged { profileHeaderHeightPx = it.height }
                .frostedTopBarGlass(palette)
                .windowInsetsPadding(WindowInsets.statusBars)
        ) {
            renderProfileHeader(transparentBackground = true)
        }
    }
}

@Composable
internal fun ProfileQuickEntryTile(
    icon: ImageVector,
    title: String,
    subtitle: String,
    highlightBadge: Boolean = false,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    val palette = LocalPalette.current
    Column(
        modifier = modifier
            .clip(RoundedCornerShape(14.dp))
            .background(palette.cardSurface)
            .border(0.5.dp, palette.hairline, RoundedCornerShape(14.dp))
            .clickable(onClick = onClick)
            .padding(horizontal = 11.dp, vertical = 11.dp)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Icon(
                imageVector = icon,
                contentDescription = title,
                modifier = Modifier.size(18.dp),
                tint = if (highlightBadge) palette.brandGold else palette.inkPrimary
            )
            Spacer(modifier = Modifier.weight(1f))
            Icon(
                imageVector = LinDoIcons.ChevronRight,
                contentDescription = null,
                modifier = Modifier.size(14.dp),
                tint = palette.inkTertiary
            )
        }
        Spacer(modifier = Modifier.height(8.dp))
        Text(
            text = title,
            fontSize = 13.sp,
            fontWeight = FontWeight.Bold,
            color = palette.inkPrimary,
            maxLines = 1
        )
        Spacer(modifier = Modifier.height(1.dp))
        Text(
            text = subtitle,
            fontSize = 11.sp,
            color = if (highlightBadge) palette.onSuccessContainer else palette.inkTertiary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}

@Composable
internal fun GoogleSegmentedSwitchTile(
    icon: ImageVector,
    title: String,
    subtitle: String,
    checked: Boolean,
    shape: RoundedCornerShape,
    onCheckedChange: (Boolean) -> Unit
) {
    val palette = LocalPalette.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(palette.cardSurface)
            .clickable { onCheckedChange(!checked) }
            .padding(horizontal = 16.dp, vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(
            imageVector = icon,
            contentDescription = null,
            modifier = Modifier.size(20.dp),
            tint = palette.accent
        )

        Spacer(modifier = Modifier.width(14.dp))

        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = title,
                fontSize = 15.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.inkPrimary
            )
            Spacer(modifier = Modifier.height(2.dp))
            Text(
                text = subtitle,
                fontSize = 12.sp,
                color = palette.inkSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }

        Spacer(modifier = Modifier.width(8.dp))

        Switch(
            checked = checked,
            onCheckedChange = onCheckedChange,
            colors = SwitchDefaults.colors(
                checkedThumbColor = Color.White,
                checkedTrackColor = palette.accent,
                checkedBorderColor = Color.Transparent,
                uncheckedThumbColor = palette.inkSecondary,
                uncheckedTrackColor = palette.subtleSurface,
                uncheckedBorderColor = Color.Transparent
            )
        )
    }
}

@Composable
internal fun GoogleSegmentedActionTile(
    icon: ImageVector,
    title: String,
    value: String,
    shape: RoundedCornerShape,
    showChevron: Boolean = true,
    onClick: () -> Unit
) {
    val palette = LocalPalette.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(palette.cardSurface)
            .clickable(enabled = showChevron, onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 15.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(
            imageVector = icon,
            contentDescription = null,
            modifier = Modifier.size(20.dp),
            tint = palette.accent
        )

        Spacer(modifier = Modifier.width(14.dp))

        Text(
            text = title,
            fontSize = 15.sp,
            fontWeight = FontWeight.SemiBold,
            color = palette.inkPrimary,
            modifier = Modifier.weight(1f)
        )

        Text(
            text = value,
            fontSize = 13.5.sp,
            fontWeight = FontWeight.Medium,
            color = palette.inkSecondary
        )

        if (showChevron) {
            Spacer(modifier = Modifier.width(4.dp))
            Icon(
                imageVector = LinDoIcons.ChevronRight,
                contentDescription = null,
                modifier = Modifier.size(17.dp),
                tint = palette.inkTertiary
            )
        }
    }
}

/** 徽章定义、获授信息和可用的头衔操作。 */
@Composable
internal fun BadgeDetailBottomSheet(
    badge: GrantedBadge,
    currentUsername: String = "",
    currentUserTitle: String = "",
    isAuthorized: Boolean = false,
    onDismiss: () -> Unit,
    onTitleUpdated: () -> Unit = {}
) {
    val palette = LocalPalette.current
    val scope = rememberCoroutineScope()
    val netRestoreVer = LocalLinDoNetworkRestoreVersion.current
    var lastHandledNetRestoreVer by remember { mutableIntStateOf(netRestoreVer) }
    val siteVerifyVer = LocalSiteVerificationRestoreVersion.current
    var lastHandledSiteVerifyVer by remember { mutableIntStateOf(siteVerifyVer) }

    var officialBadge by remember(badge.id) { mutableStateOf<GrantedBadge?>(null) }
    val effectiveBadge = officialBadge ?: badge

    val canSetTitle = isAuthorized && currentUsername.isNotBlank() &&
        officialBadge?.let { it.allowTitle && it.isEarned } == true

    var isEquippingTitle by remember(effectiveBadge.id) { mutableStateOf(false) }
    var titleEquipStatus by remember(effectiveBadge.id) { mutableStateOf<String?>(null) }
    var equippedNow by remember(effectiveBadge.name, currentUserTitle) {
        mutableStateOf(currentUserTitle.isNotBlank() && currentUserTitle.trim().equals(effectiveBadge.name.trim(), ignoreCase = true))
    }

    LaunchedEffect(badge.id, badge.count, badge.grantedAtText, badge.topicId) {
        val id = badge.id.takeIf { it > 0 } ?: return@LaunchedEffect
        officialBadge = LinuxDoRepository.fetchBadgeDefinition(id)?.let { def ->
            def.copy(
                isFirstTimeGrant = badge.isFirstTimeGrant,
                count = maxOf(badge.count, def.count),
                grantedAtText = badge.grantedAtText.ifBlank { def.grantedAtText },
                topicId = badge.topicId.takeIf { it > 0 } ?: def.topicId,
                topicTitle = badge.topicTitle.ifBlank { def.topicTitle },
                postNumber = badge.postNumber.takeIf { it > 0 } ?: def.postNumber
            )
        }
    }
    LaunchedEffect(netRestoreVer, siteVerifyVer) {
        val activeVerify = siteVerifyVer > 0 && siteVerifyVer != lastHandledSiteVerifyVer
        val passiveRestore = netRestoreVer > 0 && netRestoreVer != lastHandledNetRestoreVer
        if (activeVerify || passiveRestore) {
            lastHandledSiteVerifyVer = siteVerifyVer
            lastHandledNetRestoreVer = netRestoreVer
            if (activeVerify && titleEquipStatus.isSiteVerificationError()) {
                titleEquipStatus = null
            }
            val id = badge.id.takeIf { it > 0 } ?: return@LaunchedEffect
            if (officialBadge == null) {
                officialBadge = LinuxDoRepository.fetchBadgeDefinition(id)?.let { def ->
                    def.copy(
                        isFirstTimeGrant = badge.isFirstTimeGrant,
                        count = maxOf(badge.count, def.count),
                        grantedAtText = badge.grantedAtText.ifBlank { def.grantedAtText },
                        topicId = badge.topicId.takeIf { it > 0 } ?: def.topicId,
                        topicTitle = badge.topicTitle.ifBlank { def.topicTitle },
                        postNumber = badge.postNumber.takeIf { it > 0 } ?: def.postNumber
                    )
                }
            }
        }
    }

    LinDoFullScreenPage(
        onBack = onDismiss,
        containerColor = palette.cardSurface
    ) {
        LinDoPageTopBar(
            title = LinDoMessagesCopy.BADGE_DETAIL_TITLE.text,
            onBack = onDismiss
        )
        Column(
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp, vertical = 14.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Box(Modifier.width(40.dp), contentAlignment = Alignment.Center) {
                    PostGrantedBadgeIcon(effectiveBadge, size = 36.dp)
                }
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Text(
                            effectiveBadge.name, fontSize = 18.sp, fontWeight = FontWeight.Bold,
                            color = palette.inkPrimary, maxLines = 2, overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f, fill = false)
                        )
                        if (effectiveBadge.count > 1) {
                            Text(
                                text = LinDoCommonCopy.COUNT_MULTIPLIER.format(effectiveBadge.count),
                                fontSize = 13.sp,
                                fontWeight = FontWeight.Bold,
                                color = UniversalBadgeEngine.badgeTierColor(effectiveBadge.badgeType),
                                maxLines = 1,
                                softWrap = false
                            )
                        }
                    }
                    val metadata = listOfNotNull(
                        effectiveBadge.badgeType.labelZh,
                        LinDoMessagesCopy.BADGE_GRANTED_TIMES.format(effectiveBadge.count).takeIf { effectiveBadge.count > 1 },
                        LinDoMessagesCopy.BADGE_FROM_THIS_POST.text.takeIf { effectiveBadge.isFirstTimeGrant },
                        when {
                            equippedNow -> LinDoMessagesCopy.BADGE_CURRENT_TITLE.text
                            effectiveBadge.allowTitle && !canSetTitle -> LinDoMessagesCopy.BADGE_CAN_BE_TITLE.text
                            else -> null
                        }
                    )
                    Text(metadata.joinToString(" · "), fontSize = 12.sp, color = palette.inkSecondary)
                }
            }

            Spacer(modifier = Modifier.height(16.dp))
            Column(
                modifier = Modifier.fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Text(
                    text = effectiveBadge.plainDescription.ifBlank {
                        LinDoMessagesCopy.EMPTY_BADGE_DESCRIPTION.text
                    },
                    fontSize = 13.8.sp,
                    fontWeight = FontWeight.SemiBold,
                    lineHeight = 20.sp,
                    color = palette.inkPrimary
                )

                val longDesc = effectiveBadge.plainLongDescription
                if (longDesc.isNotBlank() && !longDesc.equals(effectiveBadge.plainDescription, ignoreCase = true)) {
                    Text(
                        text = longDesc,
                        fontSize = 12.4.sp,
                        lineHeight = 18.5.sp,
                        color = palette.inkSecondary
                    )
                }

                val grantDate = effectiveBadge.grantedAtText.takeIf { it.isNotBlank() }
                val grantMetadata = listOfNotNull(
                    LinDoMessagesCopy.BADGE_GLOBAL_GRANTS_COUNT.format(
                        formatCompactNumber(effectiveBadge.grantCount)
                    ).takeIf { effectiveBadge.grantCount > 0 },
                    grantDate?.let { LinDoMessagesCopy.BADGE_GRANTED_AT.format(it) },
                    LinDoMessagesCopy.BADGE_EARNED_SIMPLE.text.takeIf {
                        grantDate == null && officialBadge?.isEarned == true && !effectiveBadge.isFirstTimeGrant
                    }
                )
                if (grantMetadata.isNotEmpty()) {
                    Text(
                        grantMetadata.joinToString(" · "),
                        fontSize = 11.5.sp, color = palette.inkTertiary
                    )
                }

                if (canSetTitle && !equippedNow) {
                    TextButton(
                        enabled = !isEquippingTitle,
                            onClick = {
                            scope.launch {
                                isEquippingTitle = true
                                titleEquipStatus = null
                                val res = LinuxDoRepository.updateUserTitleResult(
                                    username = currentUsername,
                                    title = effectiveBadge.name
                                )
                                isEquippingTitle = false
                                if (res.isSuccess) {
                                    equippedNow = true
                                    titleEquipStatus = LinDoMessagesCopy.BADGE_TITLE_SET_SUCCESS.text
                                    onTitleUpdated()
                                } else {
                                    titleEquipStatus = res.exceptionOrNull()?.message ?: LinDoCommonCopy.SET_FAILED_RETRY.text
                                }
                            }
                        }
                    ) {
                        Text(
                            if (isEquippingTitle) {
                                LinDoCommonCopy.SETTING_ELLIPSIS.text
                            } else {
                                LinDoMessagesCopy.SET_AS_TITLE_ACTION.text
                            },
                            color = if (isEquippingTitle) palette.inkSecondary else palette.accent
                        )
                    }
                }
            }

            if (titleEquipStatus != null) {
                Spacer(modifier = Modifier.height(6.dp))
                if (titleEquipStatus.isSiteVerificationError()) {
                    LinDoFeedbackRow(message = titleEquipStatus!!, state = LinDoMascotState.NetworkError)
                } else {
                    Text(
                        text = titleEquipStatus!!,
                        fontSize = 11.8.sp,
                        fontWeight = FontWeight.Medium,
                        color = if (equippedNow) palette.brandGold else palette.inkSecondary
                    )
                }
            }
        }
    }
}

/**
 * 原生全站徽章墙与个人已获徽章中心独立页面 (`CommunityBadgesSheet`)
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun CommunityBadgesSheet(
    targetUsername: String,
    currentUserTitle: String = "",
    initialEarnedBadges: List<GrantedBadge> = emptyList(),
    initialEarnedCount: Int = 0,
    onEarnedCountResolved: (Int) -> Unit = {},
    onDismiss: () -> Unit,
    onInspectBadge: (GrantedBadge) -> Unit
) {
    val palette = LocalPalette.current
    val focusManager = LocalFocusManager.current
    val netRestoreVer = LocalLinDoNetworkRestoreVersion.current
    var lastHandledNetRestoreVer by remember { mutableIntStateOf(netRestoreVer) }
    val siteVerifyVer = LocalSiteVerificationRestoreVersion.current
    var lastHandledSiteVerifyVer by remember { mutableIntStateOf(siteVerifyVer) }

    var selectedTab by remember(targetUsername) {
        mutableStateOf(if (targetUsername.isBlank()) BadgesSheetTab.ALL_SITE else BadgesSheetTab.EARNED)
    }
    var tierFilter by remember { mutableStateOf(BadgeTierFilter.ALL) }
    var searchQuery by remember { mutableStateOf("") }

    var earnedBadges by remember(targetUsername) {
        val cached = LinuxDoRepository.getCachedUserBadges(targetUsername).orEmpty()
        val initialFull = if (cached.isNotEmpty()) {
            cached
        } else if (initialEarnedCount <= 0 || initialEarnedBadges.distinctBy { it.id }.size >= initialEarnedCount) {
            initialEarnedBadges.distinctBy { it.id }
        } else {
            emptyList()
        }
        mutableStateOf(initialFull)
    }
    var allSiteBadges by remember { mutableStateOf(LinuxDoRepository.cachedSiteBadges) }
    var isLoading by remember { mutableStateOf(LinuxDoRepository.cachedSiteBadges.isEmpty()) }
    var loadingOwned by remember(targetUsername) {
        mutableStateOf(targetUsername.isNotBlank() && LinuxDoRepository.getCachedUserBadges(targetUsername).isNullOrEmpty())
    }
    var ownedError by remember(targetUsername) { mutableStateOf(false) }
    var catalogError by remember { mutableStateOf(false) }
    var retryCatalog by remember { mutableIntStateOf(0) }
    var retryOwned by remember(targetUsername) { mutableIntStateOf(0) }
    var manualRetryOwned by remember(targetUsername) { mutableStateOf(false) }
    var manualRetryCatalog by remember { mutableStateOf(false) }

    LaunchedEffect(targetUsername, retryOwned) {
        val cleanUser = targetUsername.trim().removePrefix("@")
        if (cleanUser.isBlank()) return@LaunchedEffect
        val shouldPrepare = manualRetryOwned || ownedError
        manualRetryOwned = false
        loadingOwned = true
        ownedError = false
        try {
            if (shouldPrepare) {
                LinuxDoRepository.prepareForManualRecovery()
            }
            val loaded = LinuxDoRepository.fetchUserBadges(cleanUser)
            earnedBadges = loaded
            onEarnedCountResolved(loaded.distinctBy { it.id }.size)
        } catch (cancelled: kotlinx.coroutines.CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            if (earnedBadges.isEmpty() && initialEarnedBadges.isNotEmpty()) {
                earnedBadges = initialEarnedBadges.distinctBy { it.id }
            }
            ownedError = true
        } finally {
            loadingOwned = false
        }
    }
    LaunchedEffect(retryCatalog) {
        val shouldPrepare = manualRetryCatalog || catalogError
        manualRetryCatalog = false
        isLoading = true
        catalogError = false
        try {
            if (shouldPrepare) {
                LinuxDoRepository.prepareForManualRecovery()
            }
            allSiteBadges = LinuxDoRepository.fetchAllSiteBadges()
        } catch (cancelled: kotlinx.coroutines.CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            catalogError = allSiteBadges.isEmpty()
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
            if (ownedError && !loadingOwned && targetUsername.isNotBlank()) {
                manualRetryOwned = true
                retryOwned++
            }
            if ((catalogError || allSiteBadges.isEmpty()) && !isLoading) {
                manualRetryCatalog = true
                retryCatalog++
            }
        }
    }

    val siteBadgesWithOwnership = remember(allSiteBadges, earnedBadges) {
        val ownedById = earnedBadges.associateBy { it.id }
        allSiteBadges.map { badge ->
            ownedById[badge.id]?.let { owned ->
                badge.copy(isEarned = true, count = owned.count, grantedAtText = owned.grantedAtText)
            } ?: badge
        }
    }
    val sourceList = if (selectedTab == BadgesSheetTab.EARNED) earnedBadges else siteBadgesWithOwnership
    val debouncedBadgeQuery by rememberDebouncedValue(searchQuery, delayMs = 150L)
    val filteredBadges = remember(sourceList, tierFilter, debouncedBadgeQuery) {
        val q = debouncedBadgeQuery.trim()
        sourceList.filter { badge ->
            val matchesTier = when (tierFilter) {
                BadgeTierFilter.ALL -> true
                BadgeTierFilter.ALLOW_TITLE -> badge.allowTitle
                else -> badge.badgeTypeId == tierFilter.badgeTypeId
            }
            val matchesQuery = q.isEmpty() ||
                badge.name.contains(q, ignoreCase = true) ||
                badge.plainDescription.contains(q, ignoreCase = true) ||
                badge.plainLongDescription.contains(q, ignoreCase = true) ||
                badge.slug.contains(q, ignoreCase = true)
            matchesTier && matchesQuery
        }
    }

    val distinctEarnedCount = if (earnedBadges.isNotEmpty()) {
        if (ownedError) maxOf(initialEarnedCount, earnedBadges.distinctBy { it.id }.size)
        else earnedBadges.distinctBy { it.id }.size
    } else {
        initialEarnedCount
    }
    val totalGrantCount = remember(earnedBadges) {
        earnedBadges.sumOf { it.count.coerceAtLeast(1) }
    }
    val earnedTabLabel = if (distinctEarnedCount > 0 || !loadingOwned) {
        LinDoMessagesCopy.BADGES_TAB_EARNED_COUNT.format(distinctEarnedCount)
    } else {
        LinDoMessagesCopy.BADGES_TAB_EARNED.text
    }
    val siteTabLabel = if (allSiteBadges.isNotEmpty() || !isLoading) {
        LinDoMessagesCopy.BADGES_TAB_ALL_COUNT.format(allSiteBadges.size)
    } else {
        LinDoMessagesCopy.BADGES_TAB_ALL.text
    }

    LinDoFullScreenPage(
        onBack = onDismiss,
        containerColor = palette.cardSurface
    ) {
        LinDoPageTopBar(
            title = LinDoMessagesCopy.BADGES_SHEET_TITLE.text,
            onBack = onDismiss
        )
        Column(
            modifier = Modifier.fillMaxSize().padding(horizontal = 16.dp)
        ) {
            if (targetUsername.isNotBlank()) {
                val tabs = BadgesSheetTab.entries
                LinDoSectionTabs(
                    labels = tabs.map { tab ->
                        when (tab) {
                            BadgesSheetTab.EARNED -> earnedTabLabel
                            BadgesSheetTab.ALL_SITE -> siteTabLabel
                        }
                    },
                    selectedIndex = selectedTab.ordinal
                ) { index ->
                    focusManager.clearFocus()
                    tabs.getOrNull(index)?.let { selectedTab = it }
                }
            }

            Spacer(Modifier.height(12.dp))
            WorkbenchCompactInputBox(
                value = searchQuery,
                onValueChange = { searchQuery = it },
                placeholder = LinDoMessagesCopy.SEARCH_BADGES_PLACEHOLDER.text,
                leadingIcon = LinDoIcons.Search,
                modifier = Modifier.fillMaxWidth(),
                onSearch = { focusManager.clearFocus() }
            )

            Row(
                modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).selectableGroup(),
                horizontalArrangement = Arrangement.spacedBy(14.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                BadgeTierFilter.entries.forEach { tier ->
                    GoogleM3FilterPill(
                        label = tier.labelCopy.text,
                        dotColor = null,
                        selected = tierFilter == tier,
                        onClick = { tierFilter = tier }
                    )
                }
            }
            HorizontalDivider(thickness = 0.5.dp, color = palette.hairline)

            // 5. 徽章列表
            if ((if (selectedTab == BadgesSheetTab.EARNED) loadingOwned else isLoading) && sourceList.isEmpty()) {
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth(),
                    contentAlignment = Alignment.Center
                ) {
                    LinDoLoadingIndicator(label = LinDoMessagesCopy.SYNCING_SITE_BADGES.text)
                }
            } else if (selectedTab == BadgesSheetTab.EARNED && ownedError && sourceList.isEmpty()) {
                LinDoLoadFailure(LinDoMessagesCopy.EARNED_BADGES_LOAD_FAILED.text) {
                    manualRetryOwned = true
                    retryOwned++
                }
            } else if (selectedTab == BadgesSheetTab.ALL_SITE && catalogError) {
                LinDoLoadFailure(LinDoMessagesCopy.SITE_BADGES_LOAD_FAILED.text) {
                    manualRetryCatalog = true
                    retryCatalog++
                }
            } else if (filteredBadges.isEmpty()) {
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth(),
                    contentAlignment = Alignment.Center
                ) {
                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        LinDoEmptyState(
                            message = if (selectedTab == BadgesSheetTab.EARNED && searchQuery.isBlank() && tierFilter == BadgeTierFilter.ALL) {
                                LinDoMessagesCopy.NO_EARNED_BADGES_YET.text
                            } else {
                                LinDoMessagesCopy.NO_MATCHING_BADGES.text
                            }
                        )
                        if (selectedTab == BadgesSheetTab.EARNED) {
                            Spacer(modifier = Modifier.height(10.dp))
                            TextButton(onClick = {
                                focusManager.clearFocus()
                                selectedTab = BadgesSheetTab.ALL_SITE
                            }) {
                                Text(LinDoMessagesCopy.BROWSE_ALL_SITE_BADGES.text, color = palette.accent)
                            }
                        }
                    }
                }
            } else {
                LazyColumn(
                    modifier = Modifier.weight(1f).fillMaxWidth(),
                    contentPadding = PaddingValues(bottom = 20.dp)
                ) {
                    if (selectedTab == BadgesSheetTab.EARNED && totalGrantCount > distinctEarnedCount && searchQuery.isBlank() && tierFilter == BadgeTierFilter.ALL) {
                        item(key = "earned_badges_summary", contentType = "summary") {
                            Text(
                                text = LinDoMessagesCopy.EARNED_BADGES_SUMMARY.format(distinctEarnedCount, totalGrantCount),
                                fontSize = 11.5.sp,
                                color = palette.inkTertiary,
                                modifier = Modifier.padding(top = 12.dp, bottom = 2.dp)
                            )
                        }
                    }
                    itemsIndexed(filteredBadges, key = { _, badge -> badge.id }, contentType = { _, _ -> "badge" }) { index, badge ->
                        val startsGroup = badge.badgeGroupingName.isNotBlank() &&
                            filteredBadges.getOrNull(index - 1)?.badgeGroupingId != badge.badgeGroupingId
                        if (startsGroup) {
                            Text(
                                text = BadgeGroupingKind.localize(badge.badgeGroupingName),
                                fontSize = 12.sp,
                                fontWeight = FontWeight.Medium,
                                color = palette.inkSecondary,
                                modifier = Modifier.padding(top = 15.dp, bottom = 4.dp)
                            )
                        }

                        val isCurrentTitle = badge.isEarned && badge.allowTitle && currentUserTitle.isNotBlank() &&
                            currentUserTitle.trim().equals(badge.name.trim(), ignoreCase = true)
                        val description = remember(badge.name, badge.description, badge.longDescription) {
                            badge.plainDescription.takeUnless { it == badge.name }
                                ?: badge.plainLongDescription
                        }
                        val status = when {
                            isCurrentTitle -> LinDoMessagesCopy.BADGE_CURRENT_TITLE.text
                            selectedTab == BadgesSheetTab.ALL_SITE && badge.isEarned && badge.grantedAtText.isNotBlank() ->
                                LinDoMessagesCopy.BADGE_GRANTED_AT.format(badge.grantedAtText)
                            else -> ""
                        }

                        Row(
                            modifier = Modifier.fillMaxWidth().heightIn(min = 60.dp)
                                .rowClickable {
                                    focusManager.clearFocus()
                                    onInspectBadge(badge)
                                }
                                .padding(horizontal = 12.dp, vertical = 11.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(12.dp)
                        ) {
                            Box(Modifier.width(30.dp), contentAlignment = Alignment.Center) {
                                PostGrantedBadgeIcon(badge, size = 24.dp)
                            }
                            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                                ) {
                                    Text(
                                        badge.name, color = palette.inkPrimary, fontSize = 15.sp,
                                        fontWeight = FontWeight.SemiBold, maxLines = 2,
                                        overflow = TextOverflow.Ellipsis,
                                        modifier = Modifier.weight(1f, fill = false)
                                    )
                                    if ((selectedTab == BadgesSheetTab.EARNED || badge.isEarned) && badge.count > 1) {
                                        Text(
                                            text = LinDoCommonCopy.COUNT_MULTIPLIER.format(badge.count),
                                            fontSize = 11.5.sp,
                                            fontWeight = FontWeight.Bold,
                                            color = UniversalBadgeEngine.badgeTierColor(badge.badgeType),
                                            maxLines = 1,
                                            softWrap = false
                                        )
                                    }
                                }
                                if (description.isNotBlank()) {
                                    Text(
                                        description, color = palette.inkSecondary, fontSize = 12.5.sp,
                                        lineHeight = 17.sp, maxLines = 2, overflow = TextOverflow.Ellipsis
                                    )
                                }
                                if (status.isNotEmpty()) {
                                    Text(status, fontSize = 11.sp, color = palette.inkTertiary)
                                }
                            }
                            Icon(
                                LinDoIcons.ChevronRight, contentDescription = null,
                                modifier = Modifier.size(14.dp), tint = palette.inkTertiary
                            )
                        }
                        if (index < filteredBadges.lastIndex) {
                            HorizontalDivider(
                                modifier = Modifier.padding(start = 42.dp),
                                thickness = 0.5.dp, color = palette.hairline
                            )
                        }
                    }
                }
            }
        }
    }
}

