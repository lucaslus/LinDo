package do_.linux.lindo.ui

import do_.linux.lindo.ui.components.*
import do_.linux.lindo.ui.navigation.*
import do_.linux.lindo.ui.theme.*
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.border
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import do_.linux.lindo.core.copy.LinDoFeedCopy
import do_.linux.lindo.core.links.PlatformAndroidSystemSettings
import do_.linux.lindo.core.model.TopicDetailModel
import do_.linux.lindo.core.model.TopicRepliesFilterMode
import do_.linux.lindo.core.model.TopicSummary
import do_.linux.lindo.ui.components.LinDoIcons
import kotlin.math.roundToInt

internal enum class NavigationItem(val tab: MainTab?) {
    HOME(MainTab.HOME), DISCOVER(MainTab.DISCOVER), PUBLISH(null), MESSAGES(MainTab.MESSAGES), PROFILE(MainTab.PROFILE);

    val label: String get() = tab?.title ?: "发布"

    companion object {
        fun restore(raw: String?): List<NavigationItem> {
            val saved = raw.orEmpty().split(',').mapNotNull { id -> entries.find { it.name == id } }
            return (saved + entries).distinct()
        }
    }
}

internal enum class DiscoverSection(val key: String, val label: String) {
    HOT_TOPICS("hot-topics", "热门话题"),
    CATEGORIES("categories", LinDoFeedCopy.SECTION_COMMUNITY_CATEGORIES.text),
    TAGS("tags", LinDoFeedCopy.SECTION_POPULAR_TAGS.text),
    ECOSYSTEM("ecosystem", LinDoFeedCopy.SECTION_OFFICIAL_ECOSYSTEM.text);

    val icon: ImageVector
        get() = when (this) {
            HOT_TOPICS -> LinDoIcons.Flame
            CATEGORIES -> LinDoIcons.AppsGrid
            TAGS -> LinDoIcons.FaTag
            ECOSYSTEM -> LinDoIcons.Sparkles
        }

    companion object {
        fun restore(raw: String?): List<DiscoverSection> {
            val saved = raw.orEmpty()
                .split(',')
                .map { it.trim() }
                .filter { it.isNotEmpty() }
                .mapNotNull { id ->
                    entries.find {
                        it.name.equals(id, ignoreCase = true) || it.key.equals(id, ignoreCase = true)
                    }
                }
            return (saved + entries).distinct()
        }

        fun serialize(order: List<DiscoverSection>): String =
            (order + entries).distinct().joinToString(",") { it.name }
    }
}

internal fun normalizeReaderFontFamily(raw: String?): String = when (raw?.trim()?.lowercase()) {
    "serif" -> "serif"
    "mono" -> "mono"
    else -> "sans"
}

internal fun normalizeReaderFontStep(step: Int): Int = step.coerceIn(-2, 6)

internal fun normalizeReaderWidthMode(raw: String?): String = when (raw?.trim()?.lowercase()) {
    "narrow" -> "narrow"
    "wide" -> "wide"
    "full" -> "full"
    else -> "standard"
}

enum class LinDoColorSchemePreset(
    val key: String,
    val label: String,
    val description: String,
    val lightSwatch: Color,
    val darkSwatch: Color
) {
    LINDO_DEFAULT(
        key = "lindo_default",
        label = "Lindo 默认",
        description = "温润白瓷浅色与沉静深蓝黑夜色（默认）",
        lightSwatch = Color(0xFFF4F6F8),
        darkSwatch = Color(0xFF101217)
    ),
    LINUXDO_WEB(
        key = "linuxdo_web",
        label = "官方网页版",
        description = "严格对标 Linux.do 官网亮白与柔和炭灰阶（不死黑、不刺眼）",
        lightSwatch = Color(0xFFFFFFFF),
        darkSwatch = Color(0xFF222222)
    ),
    SOFT_CHARCOAL(
        key = "soft_charcoal",
        label = "柔和深灰",
        description = "低眩光温和蓝灰层级（对标 GitHub Dark Dimmed 长时间护眼阅读）",
        lightSwatch = Color(0xFFF2F4F7),
        darkSwatch = Color(0xFF1C2128)
    );

    companion object {
        fun fromKey(raw: String?): LinDoColorSchemePreset = when (raw?.trim()?.lowercase()) {
            "linuxdo_web" -> LINUXDO_WEB
            "soft_charcoal" -> SOFT_CHARCOAL
            else -> LINDO_DEFAULT
        }
    }
}

internal fun normalizeReaderPaperMode(raw: String?): String = when (raw?.trim()?.lowercase()) {
    "light" -> "light"
    "sepia" -> "sepia"
    "dark" -> "dark"
    else -> "theme"
}

internal enum class DefaultFeedSortOption(
    val prefKey: String,
    val label: String,
    val requiresAuth: Boolean = false
) {
    LATEST("latest", "动态"),
    HOT("hot", "热门"),
    NEW("new", "新帖", requiresAuth = true),
    UNREAD("unread", "未读", requiresAuth = true),
    FOLLOW("follow", "关注", requiresAuth = true);

    companion object {
        fun fromKey(raw: String?): DefaultFeedSortOption {
            val clean = raw?.trim()?.lowercase().orEmpty()
            return entries.firstOrNull { it.prefKey == clean } ?: LATEST
        }

        fun normalizeKey(raw: String?): String = fromKey(raw).prefKey
    }
}

internal fun resolveInitialFeedSortKey(prefKey: String?, isAuthorized: Boolean): String {
    val opt = DefaultFeedSortOption.fromKey(prefKey)
    return if (opt.requiresAuth && !isAuthorized) DefaultFeedSortOption.LATEST.prefKey else opt.prefKey
}

internal data class CustomizationPreferences(
    val showHomeMotto: Boolean = false,
    val keepOpenTopics: Boolean = false,
    val navOrder: List<NavigationItem> = NavigationItem.entries.toList(),
    val autoOpenFirstTopic: Boolean = false,
    val rememberReadingFloor: Boolean = true,
    val discoverSectionOrder: List<DiscoverSection> = DiscoverSection.entries.toList(),
    val hideMascot: Boolean = false,
    val expandFloorRepliesByDefault: Boolean = false,
    val compactAdjacentReplyQuote: Boolean = true,
    val floatingRefreshButton: Boolean = false,
    val floatingRefreshOnRight: Boolean = true,
    val floatingRefreshYRatio: Float = FLOATING_REFRESH_DEFAULT_Y_RATIO,
    val verticalFloorScrubber: Boolean = false,
    val showExactPostTime: Boolean = false,
    val flatPostStreamLayout: Boolean = false,
    val quickSilentBookmark: Boolean = false,
    val showPostSignatures: Boolean = true,
    val playAnimatedSignatures: Boolean = true,
    val readerFontFamily: String = "sans",
    val readerFontStep: Int = 0,
    val readerWidthMode: String = "standard",
    val readerPaperMode: String = "theme",
    val openExternalLinksInAppTab: Boolean = true,
    val lockPhonePortrait: Boolean = false,
    val pendingFeedNewTopicsOnly: Boolean = false,
    val colorSchemePreset: LinDoColorSchemePreset = LinDoColorSchemePreset.LINDO_DEFAULT,
    val defaultFeedSort: String = DefaultFeedSortOption.LATEST.prefKey,
    val quickImmersiveReader: Boolean = true,
    val defaultImmersiveReader: Boolean = false
)

internal object CommunityCustomization {
    var preferences by mutableStateOf(CustomizationPreferences())
        private set
    var onPersist: ((CustomizationPreferences) -> Unit)? = null

    fun restore(
        showMotto: Boolean,
        keepTopics: Boolean,
        order: String?,
        autoOpenFirstTopic: Boolean = false,
        rememberReadingFloor: Boolean = true,
        discoverSectionOrder: String? = null,
        hideMascot: Boolean = false,
        floatingRefreshButton: Boolean = false,
        floatingRefreshOnRight: Boolean = true,
        floatingRefreshYRatio: Float = FLOATING_REFRESH_DEFAULT_Y_RATIO,
        verticalFloorScrubber: Boolean = false,
        expandFloorRepliesByDefault: Boolean = false,
        compactAdjacentReplyQuote: Boolean = true,
        showExactPostTime: Boolean = false,
        flatPostStreamLayout: Boolean = false,
        quickSilentBookmark: Boolean = false,
        showPostSignatures: Boolean = true,
        playAnimatedSignatures: Boolean = true,
        readerFontFamily: String = "sans",
        readerFontStep: Int = 0,
        readerWidthMode: String = "standard",
        readerPaperMode: String = "theme",
        openExternalLinksInAppTab: Boolean = true,
        lockPhonePortrait: Boolean = false,
        pendingFeedNewTopicsOnly: Boolean = false,
        colorSchemePreset: String? = null,
        defaultFeedSort: String? = null,
        quickImmersiveReader: Boolean = true,
        defaultImmersiveReader: Boolean = false
    ) {
        preferences = CustomizationPreferences(
            showHomeMotto = showMotto,
            keepOpenTopics = false,
            navOrder = NavigationItem.restore(order),
            autoOpenFirstTopic = autoOpenFirstTopic,
            rememberReadingFloor = rememberReadingFloor,
            discoverSectionOrder = DiscoverSection.restore(discoverSectionOrder),
            hideMascot = hideMascot,
            showExactPostTime = showExactPostTime,
            expandFloorRepliesByDefault = expandFloorRepliesByDefault,
            compactAdjacentReplyQuote = compactAdjacentReplyQuote,
            floatingRefreshButton = floatingRefreshButton,
            floatingRefreshOnRight = floatingRefreshOnRight,
            floatingRefreshYRatio = clampFloatingRefreshYRatio(floatingRefreshYRatio),
            verticalFloorScrubber = verticalFloorScrubber,
            flatPostStreamLayout = flatPostStreamLayout,
            quickSilentBookmark = quickSilentBookmark,
            showPostSignatures = showPostSignatures,
            playAnimatedSignatures = playAnimatedSignatures,
            readerFontFamily = normalizeReaderFontFamily(readerFontFamily),
            readerFontStep = normalizeReaderFontStep(readerFontStep),
            readerWidthMode = normalizeReaderWidthMode(readerWidthMode),
            readerPaperMode = normalizeReaderPaperMode(readerPaperMode),
            openExternalLinksInAppTab = openExternalLinksInAppTab,
            lockPhonePortrait = lockPhonePortrait,
            pendingFeedNewTopicsOnly = pendingFeedNewTopicsOnly,
            colorSchemePreset = LinDoColorSchemePreset.fromKey(colorSchemePreset),
            defaultFeedSort = DefaultFeedSortOption.normalizeKey(defaultFeedSort),
            quickImmersiveReader = quickImmersiveReader,
            defaultImmersiveReader = defaultImmersiveReader
        )
    }

    fun update(next: CustomizationPreferences) {
        val sanitized = next.copy(
            keepOpenTopics = false,
            readerFontFamily = normalizeReaderFontFamily(next.readerFontFamily),
            readerFontStep = normalizeReaderFontStep(next.readerFontStep),
            readerWidthMode = normalizeReaderWidthMode(next.readerWidthMode),
            readerPaperMode = normalizeReaderPaperMode(next.readerPaperMode),
            defaultFeedSort = DefaultFeedSortOption.normalizeKey(next.defaultFeedSort)
        )
        preferences = sanitized
        onPersist?.invoke(sanitized)
    }
}

@Composable
internal fun PostTimeSetting(showDivider: Boolean = true) {
    SettingsToggleRow(
        icon = LinDoIcons.Calendar,
        title = "显示具体发帖时间",
        checked = CommunityCustomization.preferences.showExactPostTime,
        info = "将「3 小时前」这类相对时间改为本地具体日期与分钟（如 12-17 03:20），方便核对精确时间线。",
        showDivider = showDivider
    ) { enabled ->
        CommunityCustomization.update(CommunityCustomization.preferences.copy(showExactPostTime = enabled))
    }
}

@Composable
internal fun AppearanceMotionSwitchesSection(
    enableAnimations: Boolean,
    onToggleAnimations: () -> Unit,
    showBottomDivider: Boolean = false
) {
    val prefs = CommunityCustomization.preferences
    val palette = LocalPalette.current

    SettingsToggleRow(
        icon = LinDoIcons.Sparkles,
        title = "界面过渡与头像动效",
        checked = if (palette.isLightweight) false else enableAnimations,
        statusNote = if (palette.isLightweight) "轻量主题下已关闭" else null,
        info = "开启页面切换过渡动画，并在浏览停留时展示动态头像与等级光环；轻量主题下会自动关闭以减少资源消耗。",
        enabled = !palette.isLightweight
    ) {
        if (it != enableAnimations) onToggleAnimations()
    }

    SettingsToggleRow(
        icon = LinDoIcons.User,
        title = "隐藏看板娘形象",
        checked = prefs.hideMascot || palette.isLightweight,
        statusNote = if (palette.isLightweight) "轻量主题已联动" else null,
        info = "隐藏导航栏、空白页与加载提示中的零度娘插画，让界面保持简洁素净，适合办公等低调场景。",
        enabled = !palette.isLightweight
    ) {
        CommunityCustomization.update(prefs.copy(hideMascot = it))
    }

    SettingsToggleRow(
        icon = LinDoIcons.Quote,
        title = "首页顶部标语",
        checked = prefs.showHomeMotto,
        info = "在首页话题列表顶部展示社区格言「真诚 · 友善 · 团结 · 专业」。",
        showDivider = showBottomDivider
    ) {
        CommunityCustomization.update(prefs.copy(showHomeMotto = it))
    }
}

@Composable
internal fun ReadingPreferencesSwitchesSection() {
    val prefs = CommunityCustomization.preferences
    val palette = LocalPalette.current

    val replyModeKey = when {
        prefs.flatPostStreamLayout -> "flat"
        prefs.expandFloorRepliesByDefault -> "classic_expanded"
        else -> "classic_collapsed"
    }
    val replyModeLabel = when (replyModeKey) {
        "flat" -> "按楼层平铺"
        "classic_expanded" -> "楼中楼（展开）"
        else -> "楼中楼（按需）"
    }
    ExpandableSetting(LinDoIcons.MessageCircle, "回复展示方式", replyModeLabel) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            SettingsChoices(
                options = listOf("classic_collapsed", "classic_expanded", "flat"),
                selected = replyModeKey,
                label = {
                    when (it) {
                        "flat" -> "按楼层平铺"
                        "classic_expanded" -> "楼中楼（展开）"
                        else -> "楼中楼（按需）"
                    }
                },
                fillRow = true,
                onSelect = { next ->
                    CommunityCustomization.update(
                        prefs.copy(
                            flatPostStreamLayout = next == "flat",
                            expandFloorRepliesByDefault = next == "classic_expanded"
                        )
                    )
                }
            )
            Text(
                text = when (replyModeKey) {
                    "flat" -> "严格按 #1 到末楼顺序平铺展示，不折叠子回复；点按引用条可原地查看原楼。"
                    "classic_expanded" -> "保留全部主楼层完整不消失，并在每层父楼下方自动展开关联子回复串。"
                    else -> "保留全部主楼层完整不消失，需要查看某层子回复时点按展开（默认）。"
                },
                fontSize = 12.sp,
                lineHeight = 17.sp,
                color = palette.inkTertiary
            )
        }
    }

    val immersiveModeKey = when {
        prefs.defaultImmersiveReader -> "default_on"
        prefs.quickImmersiveReader -> "quick"
        else -> "menu_only"
    }
    val immersiveModeLabel = when (immersiveModeKey) {
        "default_on" -> "默认开启"
        "quick" -> "快捷按钮"
        else -> "菜单开启"
    }
    ExpandableSetting(LinDoIcons.BookOpen, "沉浸阅读模式", immersiveModeLabel) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            SettingsChoices(
                options = listOf("menu_only", "quick", "default_on"),
                selected = immersiveModeKey,
                label = {
                    when (it) {
                        "default_on" -> "默认开启"
                        "quick" -> "快捷按钮"
                        else -> "菜单开启"
                    }
                },
                fillRow = true,
                onSelect = { next ->
                    CommunityCustomization.update(
                        prefs.copy(
                            quickImmersiveReader = next != "menu_only",
                            defaultImmersiveReader = next == "default_on"
                        )
                    )
                }
            )
            Text(
                text = when (immersiveModeKey) {
                    "default_on" -> "打开帖子时默认进入沉浸阅读模式，并保留右下角快捷开关随时退出。"
                    "quick" -> "在帖子右下角评论按钮左侧显示沉浸阅读快捷开关，单手一键切换。"
                    else -> "隐藏右下角快捷按钮，仍可在顶栏「更多」菜单中使用沉浸阅读。"
                },
                fontSize = 12.sp,
                lineHeight = 17.sp,
                color = palette.inkTertiary
            )
        }
    }

    SettingsToggleRow(
        icon = LinDoIcons.Bookmark,
        title = "记住上次查看楼层",
        checked = prefs.rememberReadingFloor,
        info = "重新进入看过的长帖时自动定位到上次停靠的楼层，并可在顶部提示条一键返回主楼。"
    ) {
        CommunityCustomization.update(prefs.copy(rememberReadingFloor = it))
    }

    PostTimeSetting(showDivider = true)

    val forceStaticSig = palette.isLightweight
    val sigModeKey = when {
        !prefs.showPostSignatures -> "off"
        forceStaticSig || !prefs.playAnimatedSignatures -> "static"
        else -> "animated"
    }
    val sigModeLabel = when (sigModeKey) {
        "off" -> "关闭"
        "static" -> "静态显示"
        else -> "动态播放"
    }
    ExpandableSetting(LinDoIcons.Edit, "楼层个人签名", sigModeLabel) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            SettingsChoices(
                options = listOf("off", "static", "animated"),
                selected = sigModeKey,
                label = {
                    when (it) {
                        "off" -> "关闭"
                        "static" -> "静态显示"
                        else -> "动态播放"
                    }
                },
                fillRow = true,
                onSelect = { next ->
                    CommunityCustomization.update(
                        prefs.copy(
                            showPostSignatures = next != "off",
                            playAnimatedSignatures = next == "animated"
                        )
                    )
                }
            )
            Text(
                text = if (forceStaticSig && sigModeKey != "off") {
                    "轻量主题下自动以静态方式展示签名，减少电量与资源占用。"
                } else {
                    "控制帖子与回复底部的个性化签名档展示与动图播放方式。"
                },
                fontSize = 12.sp,
                lineHeight = 17.sp,
                color = palette.inkTertiary
            )
        }
    }

    SettingsToggleRow(
        icon = LinDoIcons.Bell,
        title = "仅提醒新发布的话题",
        checked = prefs.pendingFeedNewTopicsOnly,
        info = "首页「动态」流顶部的新帖提示条只统计刚发布的新话题，忽略老帖子因为新增回复而被顶起的变动。",
        showDivider = false
    ) {
        CommunityCustomization.update(prefs.copy(pendingFeedNewTopicsOnly = it))
    }
}

@Composable
internal fun NavigationInteractionSettingsSection() {
    val prefs = CommunityCustomization.preferences
    val palette = LocalPalette.current

    SettingsToggleRow(
        icon = LinDoIcons.BookOpen,
        title = "启动后自动打开首帖",
        checked = prefs.autoOpenFirstTopic,
        info = "在平板或桌面宽屏双栏模式下进入首页时，自动在右侧阅读区加载列表第一篇话题，免去空白等待。"
    ) {
        CommunityCustomization.update(prefs.copy(autoOpenFirstTopic = it))
    }

    val bookmarkModeKey = if (prefs.quickSilentBookmark) "silent" else "modal"
    ExpandableSetting(
        LinDoIcons.Bookmark,
        "收藏点击行为",
        if (bookmarkModeKey == "silent") "直接收藏" else "备注与提醒"
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            SettingsChoices(
                options = listOf("modal", "silent"),
                selected = bookmarkModeKey,
                label = { if (it == "silent") "直接收藏" else "备注与提醒" },
                fillRow = true,
                onSelect = { next ->
                    CommunityCustomization.update(prefs.copy(quickSilentBookmark = next == "silent"))
                }
            )
            Text(
                text = if (bookmarkModeKey == "silent") {
                    "点击收藏图标立即加入书签；收藏后仍可在收藏列表中补充备注。"
                } else {
                    "点击收藏图标时弹出备注与定时提醒设置窗，方便按主题整理收藏。"
                },
                fontSize = 12.sp,
                lineHeight = 17.sp,
                color = palette.inkTertiary
            )
        }
    }

    SettingsToggleRow(
        icon = LinDoIcons.Refresh,
        title = "悬浮刷新按钮",
        checked = prefs.floatingRefreshButton,
        info = "在屏幕边缘提供一个可自由上下拖动吸附的快捷刷新圆钮，单手浏览或长帖阅读时刷新更顺手。"
    ) {
        CommunityCustomization.update(prefs.copy(floatingRefreshButton = it))
    }

    SettingsToggleRow(
        icon = LinDoIcons.Layers,
        title = "右侧纵向楼层滑块",
        checked = prefs.verticalFloorScrubber,
        info = "在长帖阅读页右侧边缘提供纵向快速拖动滑块，松手即可直达目标楼层；已预留侧滑返回安全边距。"
    ) {
        CommunityCustomization.update(prefs.copy(verticalFloorScrubber = it))
    }

    SettingsToggleRow(
        icon = LinDoIcons.Globe,
        title = "内置浏览器打开外链",
        checked = prefs.openExternalLinksInAppTab,
        info = "点击外部网页链接时使用系统安全内置标签页打开，无需跳出应用，也不会共享客户端登录凭据。"
    ) {
        CommunityCustomization.update(prefs.copy(openExternalLinksInAppTab = it))
    }
    SettingsToggleRow(
        icon = LinDoIcons.Lock,
        title = "锁定手机竖屏浏览",
        checked = prefs.lockPhonePortrait,
        info = "侧躺刷帖时保持竖屏显示不自动旋转；平板与折叠屏展开状态下自动豁免。"
    ) {
        CommunityCustomization.update(prefs.copy(lockPhonePortrait = it))
    }
    if (PlatformAndroidSystemSettings.supportsAppLinkDefaultSetting) {
        val defaultOpenEnabled = PlatformAndroidSystemSettings.isLinuxDoDefaultOpenEnabled
        var appLinkInfoOpen by remember { mutableStateOf(false) }
        Column(Modifier.fillMaxWidth()) {
            Row(
                Modifier
                    .fillMaxWidth()
                    .testTag("customization_default_open_links_row")
                    .clickable(role = Role.Button) {
                        PlatformAndroidSystemSettings.openAppLinkDefaultSettings?.invoke()
                    }
                    .heightIn(min = LinDoTokens.SettingRowHeight)
                    .padding(horizontal = LinDoTokens.PageHorizontalPadding),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Icon(LinDoIcons.Link, null, Modifier.size(20.dp), tint = palette.inkSecondary)
                Spacer(Modifier.width(6.dp))
                Row(
                    Modifier.weight(1f),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text("默认打开站内链接", fontSize = 15.sp, color = palette.inkPrimary)
                    Spacer(Modifier.width(4.dp))
                    Box(
                        modifier = Modifier
                            .size(26.dp)
                            .clip(RoundedCornerShape(13.dp))
                            .background(if (appLinkInfoOpen) palette.activeChipBg else Color.Transparent)
                            .clickable(role = Role.Button) { appLinkInfoOpen = !appLinkInfoOpen }
                            .semantics { contentDescription = "查看「默认打开站内链接」说明" },
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            LinDoIcons.InfoCircle,
                            null,
                            Modifier.size(14.dp),
                            tint = if (appLinkInfoOpen) palette.activeChipText else palette.inkTertiary
                        )
                    }
                }
                Text(
                    text = if (defaultOpenEnabled) "已开启" else "去开启",
                    fontSize = 13.sp,
                    fontWeight = if (defaultOpenEnabled) FontWeight.SemiBold else FontWeight.Medium,
                    color = if (defaultOpenEnabled) palette.brandGold else palette.activeChipText
                )
                Icon(
                    LinDoIcons.ChevronRight,
                    contentDescription = null,
                    modifier = Modifier.size(14.dp),
                    tint = palette.inkTertiary
                )
            }
            if (appLinkInfoOpen) {
                Text(
                    text = "在系统设置中勾选关联 linux.do 域名后，点击外部聊天或浏览器里的分享链接即可直接拉起 Lindo。",
                    fontSize = 12.sp,
                    lineHeight = 18.sp,
                    color = palette.inkSecondary,
                    modifier = Modifier.padding(
                        start = 50.dp,
                        end = LinDoTokens.PageHorizontalPadding,
                        bottom = 10.dp
                    )
                )
            }
            androidx.compose.material3.HorizontalDivider(
                modifier = Modifier.padding(start = 50.dp, end = LinDoTokens.PageHorizontalPadding),
                thickness = 0.5.dp,
                color = palette.hairline
            )
        }
    }

    var editingDefaultFeedSort by remember { mutableStateOf(false) }
    val activeDefaultFeedSort = DefaultFeedSortOption.fromKey(prefs.defaultFeedSort)
    Row(
        Modifier.fillMaxWidth()
            .testTag("customization_default_feed_sort_toggle")
            .semantics { stateDescription = if (editingDefaultFeedSort) "已展开" else "已收起" }
            .clickable(role = Role.Button) { editingDefaultFeedSort = !editingDefaultFeedSort }
            .heightIn(min = LinDoTokens.SettingRowHeight)
            .padding(horizontal = LinDoTokens.PageHorizontalPadding),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(LinDoIcons.Flame, null, Modifier.size(20.dp), tint = palette.inkSecondary)
        Spacer(Modifier.width(6.dp))
        Text("启动默认首页页签", fontSize = 15.sp, color = palette.inkPrimary)
        Text(
            activeDefaultFeedSort.label,
            Modifier.weight(1f), fontSize = 13.sp, maxLines = 1, textAlign = TextAlign.End,
            overflow = TextOverflow.Ellipsis, color = palette.inkTertiary
        )
        Icon(if (editingDefaultFeedSort) LinDoIcons.ChevronUp else LinDoIcons.ChevronDown,
            null, Modifier.size(14.dp), tint = palette.inkTertiary)
    }
    if (editingDefaultFeedSort) {
        Column(
            Modifier
                .fillMaxWidth()
                .padding(start = 50.dp, end = LinDoTokens.PageHorizontalPadding, bottom = 10.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            Row(
                Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                DefaultFeedSortOption.entries.forEach { option ->
                    val active = option == activeDefaultFeedSort
                    val segShape = if (palette.isLightweight) RectangleShape else RoundedCornerShape(7.dp)
                    Box(
                        Modifier
                            .testTag("default_feed_sort_choice_${option.prefKey}")
                            .heightIn(min = 34.dp)
                            .clip(segShape)
                            .background(if (active) palette.activeChipBg else palette.subtleSurface.copy(alpha = 0.7f))
                            .then(
                                if (palette.isLightweight) {
                                    Modifier.border(
                                        0.75.dp,
                                        if (active) palette.accent.copy(alpha = 0.35f) else palette.hairline,
                                        segShape
                                    )
                                } else Modifier
                            )
                            .semantics { selected = active }
                            .clickable(role = Role.RadioButton) {
                                CommunityCustomization.update(prefs.copy(defaultFeedSort = option.prefKey))
                            }
                            .padding(horizontal = 12.dp, vertical = 6.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = option.label,
                            fontSize = 13.sp,
                            fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                            color = if (active) palette.activeChipText else palette.inkSecondary,
                            maxLines = 1,
                            softWrap = false
                        )
                    }
                }
            }
            Text(
                text = "未登录时选择「新帖 / 未读 / 关注」会自动回退到「动态」。",
                fontSize = 12.sp,
                lineHeight = 17.sp,
                color = palette.inkTertiary
            )
        }
    }
    androidx.compose.material3.HorizontalDivider(
        modifier = Modifier.padding(start = 50.dp, end = LinDoTokens.PageHorizontalPadding),
        thickness = 0.5.dp,
        color = palette.hairline
    )

    var editingOrder by remember { mutableStateOf(false) }
    Row(
        Modifier.fillMaxWidth()
            .semantics { stateDescription = if (editingOrder) "已展开" else "已收起" }
            .clickable(role = Role.Button) { editingOrder = !editingOrder }
            .heightIn(min = LinDoTokens.SettingRowHeight)
            .padding(horizontal = LinDoTokens.PageHorizontalPadding),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(LinDoIcons.Layers, null, Modifier.size(20.dp), tint = palette.inkSecondary)
        Spacer(Modifier.width(6.dp))
        Text("主导航栏排序", fontSize = 15.sp, color = palette.inkPrimary)
        Text(
            if (editingOrder) "拖动排序" else prefs.navOrder.joinToString(" · ") { it.label },
            Modifier.weight(1f), fontSize = 13.sp, maxLines = 1, textAlign = TextAlign.End,
            overflow = TextOverflow.Ellipsis, color = palette.inkTertiary
        )
        Icon(if (editingOrder) LinDoIcons.ChevronUp else LinDoIcons.ChevronDown,
            null, Modifier.size(14.dp), tint = palette.inkTertiary)
    }
    if (editingOrder) {
        Box(
            Modifier
                .fillMaxWidth()
                .padding(start = 50.dp, end = LinDoTokens.PageHorizontalPadding, bottom = 10.dp)
        ) {
            ReorderableListEditor(
                order = prefs.navOrder,
                defaultOrder = NavigationItem.entries.toList(),
                labelOf = { it.label },
                iconOf = { it.tab?.unselectedIcon ?: LinDoIcons.Plus },
                resetTag = "nav_order_reset_btn",
                onOrderChanged = { next ->
                    CommunityCustomization.update(prefs.copy(navOrder = next))
                }
            )
        }
    }
    androidx.compose.material3.HorizontalDivider(
        modifier = Modifier.padding(start = 50.dp, end = LinDoTokens.PageHorizontalPadding),
        thickness = 0.5.dp,
        color = palette.hairline
    )

    var editingDiscoverOrder by remember { mutableStateOf(false) }
    Row(
        Modifier.fillMaxWidth()
            .testTag("customization_discover_order_toggle")
            .semantics { stateDescription = if (editingDiscoverOrder) "已展开" else "已收起" }
            .clickable(role = Role.Button) { editingDiscoverOrder = !editingDiscoverOrder }
            .heightIn(min = LinDoTokens.SettingRowHeight)
            .padding(horizontal = LinDoTokens.PageHorizontalPadding),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(LinDoIcons.Compass, null, Modifier.size(20.dp), tint = palette.inkSecondary)
        Spacer(Modifier.width(6.dp))
        Text("发现页板块排序", fontSize = 15.sp, color = palette.inkPrimary)
        Text(
            if (editingDiscoverOrder) "拖动排序" else prefs.discoverSectionOrder.joinToString(" · ") { it.label },
            Modifier.weight(1f), fontSize = 13.sp, maxLines = 1, textAlign = TextAlign.End,
            overflow = TextOverflow.Ellipsis, color = palette.inkTertiary
        )
        Icon(if (editingDiscoverOrder) LinDoIcons.ChevronUp else LinDoIcons.ChevronDown,
            null, Modifier.size(14.dp), tint = palette.inkTertiary)
    }
    if (editingDiscoverOrder) {
        Box(
            Modifier
                .fillMaxWidth()
                .padding(start = 50.dp, end = LinDoTokens.PageHorizontalPadding, bottom = 10.dp)
        ) {
            ReorderableListEditor(
                order = prefs.discoverSectionOrder,
                defaultOrder = DiscoverSection.entries.toList(),
                labelOf = { it.label },
                iconOf = { it.icon },
                resetTag = "discover_order_reset_btn",
                onOrderChanged = { next ->
                    CommunityCustomization.update(prefs.copy(discoverSectionOrder = next))
                }
            )
        }
    }
}

@Composable
internal fun CustomizationSetting() {
    var localAnimations by remember { mutableStateOf(true) }
    Column(Modifier.fillMaxWidth()) {
        AppearanceMotionSwitchesSection(
            enableAnimations = localAnimations,
            onToggleAnimations = { localAnimations = !localAnimations },
            showBottomDivider = true
        )
        ReadingPreferencesSwitchesSection()
        androidx.compose.material3.HorizontalDivider(thickness = 0.5.dp, color = LocalPalette.current.hairline)
        NavigationInteractionSettingsSection()
    }
}

@Composable
private fun <T : Any> ReorderableListEditor(
    order: List<T>,
    defaultOrder: List<T>,
    labelOf: (T) -> String,
    iconOf: (T) -> ImageVector,
    resetTag: String,
    onOrderChanged: (List<T>) -> Unit
) {
    val palette = LocalPalette.current
    fun move(from: Int, to: Int): Boolean {
        if (to !in order.indices || from == to) return false
        val next = order.toMutableList().apply { add(to, removeAt(from)) }
        onOrderChanged(next)
        return true
    }
    val rowHeight = 48.dp
    val heightPx = with(LocalDensity.current) { rowHeight.toPx() }
    val animations = LocalLinDoAnimations.current
    var held by remember(order) { mutableStateOf<T?>(null) }
    var dy by remember(order) { mutableFloatStateOf(0f) }
    val from = order.indexOf(held)
    val dest = (from + (dy / heightPx).roundToInt()).coerceIn(order.indices)
    val slots = if (from < 0) order else order.toMutableList().apply { add(dest, removeAt(from)) }

    Column(Modifier.fillMaxWidth()) {
        val listShape = if (palette.isLightweight) RectangleShape else RoundedCornerShape(10.dp)
        Box(Modifier.fillMaxWidth().background(palette.subtleSurface, listShape).height(rowHeight * order.size)) {
            order.forEachIndexed { index, item -> key(item) {
                val dragging = held == item
                val target = if (dragging) index * heightPx + dy else slots.indexOf(item) * heightPx
                val position by animateFloatAsState(target,
                    animationSpec = if (dragging || !animations) snap() else tween(155))
                val shape = listShape
                val itemLabel = labelOf(item)
                Row(
                    Modifier.fillMaxWidth().height(rowHeight)
                        .offset { IntOffset(0, position.roundToInt()) }
                        .zIndex(if (dragging) 1f else 0f)
                        .graphicsLayer {
                            shadowElevation = if (dragging) 5.dp.toPx() else 0f
                            this.shape = shape
                        }
                        .background(if (dragging) palette.cardSurface else Color.Transparent, shape)
                        .then(if (dragging) Modifier.border(1.dp, palette.brandGold.copy(alpha = .65f), shape) else Modifier)
                        .semantics {
                            customActions = buildList {
                                if (index > 0) add(CustomAccessibilityAction("上移") { move(index, index - 1) })
                                if (index < order.lastIndex) add(CustomAccessibilityAction("下移") { move(index, index + 1) })
                            }
                        }.padding(start = 14.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Icon(iconOf(item), null, Modifier.size(16.dp), tint = palette.inkSecondary)
                    Spacer(Modifier.width(10.dp))
                    Text(itemLabel, Modifier.weight(1f), color = palette.inkPrimary, fontSize = 14.sp)
                    Box(Modifier.size(rowHeight).semantics { contentDescription = "拖动排序：" + itemLabel }.pointerInput(order) {
                        detectVerticalDragGestures(
                            onDragStart = { held = item; dy = 0f },
                            onDragCancel = { held = null; dy = 0f },
                            onDragEnd = {
                                val to = index + (dy / heightPx).roundToInt()
                                held = null
                                dy = 0f
                                move(index, to)
                            }
                        ) { change, distance ->
                            change.consume()
                            dy = (dy + distance).coerceIn(-index * heightPx, (order.lastIndex - index) * heightPx)
                        }
                    }, contentAlignment = Alignment.Center) {
                        val gripColor = if (dragging) palette.brandGold else palette.inkSecondary
                        Canvas(Modifier.size(10.dp, 15.dp)) {
                            val step = 5.dp.toPx()
                            for (x in 0..1) for (y in 0..2) {
                                drawCircle(gripColor, 1.3.dp.toPx(), Offset((x + .5f) * step, (y + .5f) * step))
                            }
                        }
                    }
                }
            } }
        }
        if (order != defaultOrder) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = 6.dp, bottom = 2.dp),
                horizontalArrangement = Arrangement.End
            ) {
                Row(
                    modifier = Modifier
                        .testTag(resetTag)
                        .clip(RoundedCornerShape(8.dp))
                        .clickable(role = Role.Button) { onOrderChanged(defaultOrder) }
                        .padding(horizontal = 10.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    Icon(LinDoIcons.Refresh, null, Modifier.size(13.dp), tint = palette.inkSecondary)
                    Text("恢复默认", fontSize = 12.5.sp, color = palette.inkSecondary)
                }
            }
        }
    }
}

internal data class OpenTopicView(
    val detail: TopicDetailModel,
    val filter: TopicRepliesFilterMode,
    val firstIndex: Int = 0,
    val offset: Int = 0
)

/** Background tabs retain data and position. Only the foreground reader collects live updates. */
internal class OpenTopicTabs {
    val topics = mutableStateListOf<TopicSummary>()
    private val views = mutableMapOf<Int, OpenTopicView>()
    private val floors = mutableMapOf<Int, Int>()

    fun open(topic: TopicSummary) {
        val index = topics.indexOfFirst { it.id == topic.id }
        if (index < 0) topics.add(topic)
        else if (topics[index].title != topic.title) topics[index] = topic
    }

    fun rememberView(detail: TopicDetailModel, filter: TopicRepliesFilterMode) {
        if (topics.none { it.id == detail.id }) return
        if (detail.unavailable || detail.loadError != null) {
            views.remove(detail.id)
        } else if (detail.posts.isNotEmpty()) {
            val old = views[detail.id]
            if (old?.detail === detail && old.filter == filter) return
            views[detail.id] = OpenTopicView(detail, filter, old?.firstIndex ?: 0, old?.offset ?: 0)
        }
    }

    fun rememberPosition(id: Int, index: Int, offset: Int) {
        val view = views[id] ?: return
        views[id] = view.copy(firstIndex = index, offset = offset)
    }

    fun view(id: Int): OpenTopicView? = views[id]

    fun rememberFloor(id: Int, floor: Int) { if (floor > 0) floors[id] = floor }
    fun floor(id: Int): Int? = floors[id]
    fun remove(id: Int) {
        topics.removeAll { it.id == id }
        floors.remove(id)
        views.remove(id)
    }

    fun clearAll() {
        topics.clear()
        floors.clear()
        views.clear()
    }

    fun retainOnly(keepIds: Set<Int>) {
        topics.removeAll { it.id !in keepIds }
        floors.keys.retainAll(keepIds)
        views.keys.retainAll(keepIds)
    }
}

internal class TopicReaderBackStack<R>(private val maxDepth: Int = 10) {
    data class Entry<R>(
        val summary: TopicSummary,
        val view: OpenTopicView?,
        val floor: Int?,
        val returnSheet: R?
    )

    val entries = mutableStateListOf<Entry<R>>()
    val isNotEmpty: Boolean get() = entries.isNotEmpty()

    fun push(entry: Entry<R>) {
        entries.removeAll { it.summary.id == entry.summary.id }
        while (entries.size >= maxDepth) {
            entries.removeAt(0)
        }
        entries.add(entry)
    }

    fun pop(): Entry<R>? = if (entries.isEmpty()) null else entries.removeAt(entries.lastIndex)

    fun clear() {
        entries.clear()
    }

    fun removeTopic(topicId: Int) {
        entries.removeAll { it.summary.id == topicId }
    }

    fun topicIds(): Set<Int> = entries.mapTo(linkedSetOf()) { it.summary.id }
}

@Composable
internal fun OpenTopicBar(
    tabs: OpenTopicTabs,
    activeId: Int?,
    select: (TopicSummary) -> Unit,
    close: (Int) -> Unit,
    closeAll: (() -> Unit)? = null
) {
    if (tabs.topics.isEmpty()) return
    val palette = LocalPalette.current
    val listState = rememberLazyListState()
    val animations = LocalLinDoAnimations.current
    val index = tabs.topics.indexOfFirst { it.id == activeId }
    LaunchedEffect(activeId, index) {
        val layout = listState.layoutInfo
        if (index < 0 || layout.visibleItemsInfo.any {
            it.index == index && it.offset >= layout.viewportStartOffset && it.offset + it.size <= layout.viewportEndOffset
        }) return@LaunchedEffect
        if (animations) listState.animateScrollToItem(index) else listState.scrollToItem(index)
    }
    val shape = RoundedCornerShape(50)
    LazyRow(state = listState, horizontalArrangement = Arrangement.spacedBy(6.dp),
        contentPadding = PaddingValues(horizontal = 8.dp, vertical = 4.dp)) {
        items(tabs.topics, key = { it.id }) { topic ->
            val active = activeId == topic.id
            val highlight = if (active) palette.brandGold else palette.inkPrimary
            Row(Modifier.floatingGlass(palette, shape, elevation = 2.dp).clip(shape)
                .background(Brush.verticalGradient(listOf(highlight.copy(alpha = if (active) .13f else .06f), Color.Transparent)))
                .then(if (active) Modifier.border(1.dp, highlight.copy(alpha = .55f), shape) else Modifier),
                verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.widthIn(max = 164.dp).heightIn(min = 48.dp).clickable(enabled = !active) { select(topic) }
                    .padding(start = 12.dp, end = 2.dp), contentAlignment = Alignment.CenterStart) {
                    Text(topic.title, color = if (active) palette.brandGold else palette.inkPrimary,
                        fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                IconButton(onClick = { close(topic.id) }, modifier = Modifier.size(48.dp)) {
                    Icon(LinDoIcons.Close, "关闭帖子：" + topic.title, Modifier.size(17.dp), tint = palette.inkSecondary)
                }
            }
        }
        if (closeAll != null && tabs.topics.size >= 2) {
            item(key = "__close_all_tabs__") {
                Box(
                    Modifier
                        .heightIn(min = 48.dp)
                        .testTag("open_topics_close_all_btn")
                        .floatingGlass(palette, shape, elevation = 2.dp)
                        .clip(shape)
                        .clickable(role = Role.Button, onClick = closeAll)
                        .padding(horizontal = 13.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = "关闭全部",
                        color = palette.inkSecondary,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Medium,
                        maxLines = 1
                    )
                }
            }
        }
    }
}
