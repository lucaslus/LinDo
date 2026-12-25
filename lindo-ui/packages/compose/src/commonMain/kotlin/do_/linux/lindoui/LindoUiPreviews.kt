package do_.linux.lindoui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.forms.LindoChatComposerBar
import do_.linux.lindoui.forms.LindoDateRangeBar
import do_.linux.lindoui.forms.LindoDateRangePreset
import do_.linux.lindoui.forms.LindoFormatAction
import do_.linux.lindoui.forms.LindoFormatToolbar
import do_.linux.lindoui.forms.LindoFormatToolbarLayout
import do_.linux.lindoui.forms.LindoRadioGroup
import do_.linux.lindoui.forms.LindoRadioOption
import do_.linux.lindoui.forms.LindoTagMultiInput
import do_.linux.lindoui.foundations.LindoBrandMark
import do_.linux.lindoui.foundations.LindoThemeProvider
import do_.linux.lindoui.layout.LindoAccordion
import do_.linux.lindoui.layout.LindoAccordionItem
import do_.linux.lindoui.layout.LindoBottomNavBar
import do_.linux.lindoui.layout.LindoBottomNavCenterAction
import do_.linux.lindoui.layout.LindoBottomNavItem
import do_.linux.lindoui.layout.LindoFullScreenPage
import do_.linux.lindoui.layout.LindoMetricItem
import do_.linux.lindoui.layout.LindoQuickEntryTile
import do_.linux.lindoui.overlays.LindoEarlierRepliesDivider
import do_.linux.lindoui.overlays.LindoFloatingEdgeFab
import do_.linux.lindoui.overlays.LindoInTopicFindBar
import do_.linux.lindoui.overlays.LindoInlineConfirmBar
import do_.linux.lindoui.overlays.LindoNewItemsPill
import do_.linux.lindoui.overlays.LindoStatusBanner
import do_.linux.lindoui.overlays.LindoStatusKind
import do_.linux.lindoui.overlays.LindoUploadStatus
import do_.linux.lindoui.overlays.LindoUploadStatusBar
import do_.linux.lindoui.patterns.LindoActivityRow
import do_.linux.lindoui.patterns.LindoChatBubble
import do_.linux.lindoui.patterns.LindoFileAttachmentCard
import do_.linux.lindoui.patterns.LindoInlineQuoteCard
import do_.linux.lindoui.patterns.LindoPinnedTopicItem
import do_.linux.lindoui.patterns.LindoPinnedTopicsBar
import do_.linux.lindoui.patterns.LindoPollCard
import do_.linux.lindoui.patterns.LindoPollOption
import do_.linux.lindoui.patterns.LindoPostHeaderLine
import do_.linux.lindoui.patterns.LindoReactionOption
import do_.linux.lindoui.patterns.LindoReactionPicker
import do_.linux.lindoui.patterns.LindoShortcutEntry
import do_.linux.lindoui.patterns.LindoShortcutGroup
import do_.linux.lindoui.patterns.LindoShortcutGuide
import do_.linux.lindoui.patterns.LindoTopicMapStrip
import do_.linux.lindoui.patterns.LindoTopicParticipant
import do_.linux.lindoui.patterns.LindoTopicRow
import do_.linux.lindoui.patterns.LindoUserIdentityLockup
import do_.linux.lindoui.patterns.LindoUserLockupVariant
import do_.linux.lindoui.primitives.LindoButton
import do_.linux.lindoui.primitives.LindoButtonVariant
import do_.linux.lindoui.primitives.LindoProgressBar
import do_.linux.lindoui.tokens.LindoBrandTheme
import do_.linux.lindoui.tokens.LindoFontScalePreset
import do_.linux.lindoui.tokens.LindoIcons
import org.jetbrains.compose.ui.tooling.preview.Preview

@Preview
@Composable
private fun LindoUiDarkPreview() {
    LindoThemeProvider(isDark = true, paintCanvasBackground = true) {
        LindoPreviewSampleBody()
    }
}

@Preview
@Composable
private fun LindoUiLightPreview() {
    LindoThemeProvider(isDark = false, brandTheme = LindoBrandTheme.GEEK_BLUE, paintCanvasBackground = true) {
        LindoPreviewSampleBody()
    }
}

@Preview
@Composable
private fun LindoUiLightweightMaxFontPreview() {
    LindoThemeProvider(
        isDark = true,
        isLightweight = true,
        fontScale = LindoFontScalePreset.MAXIMUM.scale,
        paintCanvasBackground = true,
    ) {
        LindoPreviewSampleBody()
    }
}

@Preview
@Composable
private fun LindoUiWinterHearthPreview() {
    LindoThemeProvider(
        isDark = true,
        themePackId = "winter_hearth",
        paintCanvasBackground = true,
    ) {
        LindoPreviewSampleBody()
    }
}

@Preview
@Composable
private fun LindoUiWave1P0DarkPreview() {
    LindoThemeProvider(isDark = true, paintCanvasBackground = true) {
        LindoWave1P0PreviewBody()
    }
}

@Preview
@Composable
private fun LindoUiWave1P0LightweightPreview() {
    LindoThemeProvider(
        isDark = false,
        isLightweight = true,
        fontScale = LindoFontScalePreset.MAXIMUM.scale,
        paintCanvasBackground = true,
    ) {
        LindoWave1P0PreviewBody()
    }
}

@Composable
private fun LindoWave1P0PreviewBody() {
    LindoFullScreenPage(
        title = "Wave 1 P0 组件总览",
        subtitle = "6 个核心公用组件",
        onBack = {},
        footer = {
            LindoBottomNavBar(
                items = listOf(
                    LindoBottomNavItem("home", "首页", LindoIcons.Home, selectedIcon = LindoIcons.HomeSelected),
                    LindoBottomNavItem("discover", "发现", LindoIcons.Compass, selectedIcon = LindoIcons.CompassSelected),
                    LindoBottomNavItem("messages", "消息", LindoIcons.Bell, selectedIcon = LindoIcons.BellSelected, badgeCount = 12),
                    LindoBottomNavItem("me", "我的", LindoIcons.User, selectedIcon = LindoIcons.UserSelected, badgeDot = true),
                ),
                activeKey = "home",
                onSelect = {},
                centerAction = LindoBottomNavCenterAction(label = "发布", onAction = {}),
            )
        },
    ) {
        Column(
            modifier = Modifier.padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            LindoUserIdentityLockup(
                displayName = "Cornfield Developer",
                username = "@Cornfield689201",
                trustLevel = 3,
                titleTag = "种子用户",
                variant = LindoUserLockupVariant.HERO,
                copyableHandle = true,
            )
            LindoProgressBar(progress = 0.68f, label = "正在下载安装包…", showPercent = true)
            LindoUploadStatusBar(
                status = LindoUploadStatus.NEEDS_VERIFY,
                fileName = "screenshot-2026.png",
                count = 2,
                onRetry = {},
                onDismiss = {},
            )
            LindoFormatToolbar(
                items = listOf(
                    LindoFormatAction("bold", "加粗", LindoIcons.Bold, shortcut = "⌘B"),
                    LindoFormatAction("italic", "斜体", LindoIcons.Italic),
                    LindoFormatAction("code", "代码", LindoIcons.Code, dividerAfter = true),
                    LindoFormatAction("quote", "引用", LindoIcons.Quote, row = 2),
                ),
                onAction = {},
                layout = LindoFormatToolbarLayout.SCROLL_ROW,
                activeIds = setOf("bold"),
                canUndo = true,
                onUndo = {},
                canRedo = false,
                onRedo = {},
            )
        }
    }
}

@Preview
@Composable
private fun LindoUiWave2P1Preview() {
    LindoThemeProvider(isDark = true, paintCanvasBackground = true) {
        Column(
            modifier = Modifier.padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            LindoPostHeaderLine(
                authorName = "jedilus",
                authorUsername = "jedilus",
                isOp = true,
                titleTag = "种子用户",
                floorNumber = 12,
                timestamp = "5 分钟前",
                edited = true,
            )
            LindoInlineQuoteCard(
                authorName = "neo",
                isOp = true,
                floorNumber = 1,
                excerpt = "欢迎体验 Lindo UI Wave 2 社区阅读器与聊天组件。",
                fullContent = "完整展开的父楼层正文内容。",
                onJumpToSource = {},
            )
            LindoPollCard(
                title = "你最常用的客户端？",
                options = listOf(
                    LindoPollOption("a", "Android", votes = 42),
                    LindoPollOption("b", "Desktop", votes = 58),
                ),
                selectedIds = setOf("a"),
                onToggleOption = {},
                totalVotes = 100,
                hasVoted = true,
            )
            LindoChatBubble(senderName = "neo", timestamp = "15:30") {
                Text("Wave 2 气泡组件已就绪")
            }
            LindoNewItemsPill(label = "有新消息", count = 5, onClick = {})
            LindoTagMultiInput(tags = listOf("开源", "AI"), onChange = {}, suggestions = listOf("教程"))
            LindoAccordion(
                items = listOf(LindoAccordionItem("q1", "常见问题", summaryText = "展开后可见详细解答")),
                defaultExpandedKeys = setOf("q1"),
            )
            LindoChatComposerBar(value = "", onChange = {}, onSend = {})
        }
    }
}

@Preview
@Composable
private fun LindoWave3P2ShowcasePreview() {
    LindoThemeProvider(brandTheme = LindoBrandTheme.OFFICIAL_GOLD, isDark = false, paintCanvasBackground = true) {
        Column(
            modifier = Modifier.padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            LindoInTopicFindBar(
                query = "Lindo",
                onQueryChange = {},
                activeMatch = 2,
                totalMatches = 5,
                onPrev = {},
                onNext = {},
                onClose = {},
            )
            LindoPinnedTopicsBar(
                items = listOf(
                    LindoPinnedTopicItem("p1", "站点发版公告与组件规范", unread = true, category = "公告"),
                    LindoPinnedTopicItem("p2", "新人引导手册", category = "指南"),
                ),
                onSelect = {},
            )
            LindoDateRangeBar(
                afterIso = "2026-12-01",
                beforeIso = "2026-12-25",
                presets = listOf(LindoDateRangePreset("7d", "近 7 天", "2026-12-18", "2026-12-25")),
                onApply = { _, _ -> },
            )
            LindoTopicMapStrip(
                metrics = listOf(
                    LindoMetricItem("replies", "回复", "42"),
                    LindoMetricItem("views", "浏览", "1.8k"),
                ),
                participants = listOf(LindoTopicParticipant("neo", "Neo", postCount = 12)),
            )
            LindoReactionPicker(
                options = listOf(
                    LindoReactionOption("heart", "❤️", "喜欢", count = 8),
                    LindoReactionOption("rocket", "🚀", "起飞", count = 3),
                ),
                selectedId = "heart",
                onSelect = {},
            )
            LindoFileAttachmentCard(fileName = "lindo-spec-v0.4.pdf", fileSizeLabel = "1.2 MB", onRemove = {})
            LindoEarlierRepliesDivider(remainingCount = 14, onLoadEarlier = {})
            LindoInlineConfirmBar(message = "确认删除此草稿？", onConfirm = {}, onCancel = {})
            LindoActivityRow(title = "回复了你的话题", metaText = "刚刚 · 开发调优", excerpt = "Wave 3 组件全部收官。", unread = true)
            LindoQuickEntryTile(title = "书签收藏", subtitle = "我的精华列表", icon = LindoIcons.Bookmark, badgeCount = 4, onClick = {})
            LindoFloatingEdgeFab(onClick = {})
            LindoShortcutGuide(
                groups = listOf(
                    LindoShortcutGroup("nav", "阅读导航", listOf(LindoShortcutEntry("f", "帖内查找", listOf("⌘", "F")))),
                ),
            )
        }
    }
}

@Composable
private fun LindoPreviewSampleBody() {
    Column(
        modifier = Modifier.padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        LindoBrandMark(size = 28.dp, showWordmark = true)
        LindoStatusBanner(
            kind = LindoStatusKind.VERIFY,
            title = "站点安全确认中，验证状态永不标红",
            actionLabel = "立即验证",
            onAction = {},
        )
        LindoTopicRow(
            title = "Lindo UI 多端原生组件库五维审查修复预览",
            authorName = "neo",
            category = "开发调优",
            tags = listOf("开源", "AI"),
            likes = 42,
            replies = 12,
            views = "1.2k",
            timeAgo = "刚刚",
            unread = true,
        )
        LindoRadioGroup(
            options = listOf(
                LindoRadioOption("a", "仅主帖 (#1)", "导出当前话题首楼内容"),
                LindoRadioOption("b", "全部已加载楼层"),
            ),
            selected = "a",
            onSelect = {},
        )
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            LindoButton(text = "取消", onClick = {}, variant = LindoButtonVariant.TONAL)
            LindoButton(text = "确认", onClick = {}, variant = LindoButtonVariant.PRIMARY)
        }
    }
}
