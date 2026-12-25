// Lindo UI iOS / macOS SwiftUI — Visual Previews (Dark, Light, Lightweight + Max Font, WinterHearth ThemePack)
#if DEBUG
import SwiftUI

private struct LindoPreviewSampleBody: View {
    @State private var selectedScope = "a"
    @State private var activeTab = "home"

    var body: some View {
        LindoFullScreenPage(title: "Lindo UI 预览", subtitle: "Wave 3 · 99 组件") {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    LindoBrandMark(size: 28, showWordmark: true)
                    LindoPinnedTopicsBar(
                        items: [
                            LindoPinnedTopicItem(id: "p1", title: "Lindo UI v0.4 全量 99 组件上线说明", unread: true, category: "公告", timeAgo: "刚刚"),
                        ],
                        onSelect: { _ in }
                    )
                    HStack(spacing: 8) {
                        LindoQuickEntryTile(title: "我的收藏", subtitle: "24 条帖子", icon: "Bookmark", badgeCount: 3, accented: true, onClick: {})
                        LindoQuickEntryTile(title: "私信会话", subtitle: "需登录解锁", icon: "Mail", locked: true)
                    }
                    LindoInlineConfirmBar(
                        message: "确认撤回这条草稿吗？",
                        description: "撤回后无法恢复本地编辑记录。",
                        onConfirm: {},
                        onCancel: {}
                    )
                    LindoShortcutGuide(
                        groups: [
                            LindoShortcutGroup(id: "nav", title: "快捷导航", items: [
                                LindoShortcutEntry(id: "find", label: "帖内查找", keys: ["⌘", "F"]),
                                LindoShortcutEntry(id: "search", label: "全局搜索", keys: ["⌘", "K"]),
                            ]),
                        ],
                        columns: 1
                    )
                    LindoPostHeaderLine(
                        authorName: "Cornfield",
                        authorUsername: "@Cornfield68420",
                        isOp: true,
                        titleTag: "种子用户",
                        floorNumber: 12,
                        timestamp: "5 分钟前",
                        edited: true,
                        onAuthorClick: {},
                        onInspectRevisions: {}
                    )
                    LindoUserIdentityLockup(
                        displayName: "Cornfield Developer",
                        username: "@Cornfield68420",
                        trustLevel: 3,
                        titleTag: "种子用户",
                        variant: .compact,
                        copyableHandle: true
                    )
                    LindoProgressBar(progress: 0.68, label: "资源下载中", showPercent: true)
                    LindoPollCard(
                        title: "下个版本优先打磨哪项？",
                        options: [
                            LindoPollOption(id: "a", label: "阅读器排版与目录", votes: 28),
                            LindoPollOption(id: "b", label: "聊天与上传体验", votes: 19),
                        ],
                        selectedIds: ["a"],
                        totalVotes: 47,
                        hasVoted: true,
                        onToggleOption: { _ in }
                    )
                    LindoAccordion(
                        items: [
                            LindoAccordionItem(key: "faq1", title: "为什么验证提示从不标红？", summaryText: "站点安全确认属于中性安全流程，使用独立 verifyTint / verifyBg 语义令牌。"),
                        ],
                        defaultExpandedKeys: ["faq1"]
                    )
                    LindoNewItemsPill(label: "有新消息", count: 8, direction: .down, onClick: {})
                    LindoUploadStatusBar(
                        status: .needsVerify,
                        fileName: "screenshot-2026.png",
                        errorText: "上传前需要完成站点安全确认",
                        onRetry: {},
                        onDismiss: {}
                    )
                    LindoFormatToolbar(
                        items: [
                            LindoFormatAction(id: "bold", label: "加粗", icon: "Bold", shortcut: "⌘B"),
                            LindoFormatAction(id: "italic", label: "斜体", icon: "Italic", shortcut: "⌘I"),
                            LindoFormatAction(id: "code", label: "代码", icon: "Code", dividerAfter: true),
                            LindoFormatAction(id: "link", label: "链接", icon: "Link"),
                        ],
                        activeIds: ["bold"],
                        canUndo: true,
                        onUndo: {},
                        onAction: { _ in }
                    )
                    LindoStatusBanner(
                        kind: .verify,
                        title: "站点安全确认中，验证状态永不标红",
                        actionLabel: "立即验证",
                        onAction: {}
                    )
                    LindoTopicRow(
                        title: "Lindo UI 多端原生组件库 SwiftUI 预览",
                        authorName: "neo",
                        category: "开发调优",
                        tags: ["开源", "AI"],
                        likes: 42,
                        replies: 12,
                        views: "1.2k",
                        timeAgo: "刚刚",
                        unread: true
                    )
                    LindoRadioGroup(
                        options: [
                            LindoRadioOption(value: "a", label: "仅主帖 (#1)", description: "导出当前话题首楼内容"),
                            LindoRadioOption(value: "b", label: "全部已加载楼层"),
                        ],
                        selected: $selectedScope
                    )
                    HStack(spacing: 8) {
                        LindoButton("取消", variant: .tonal, action: {})
                        LindoButton("确认", variant: .primary, action: {})
                    }
                }
                .padding(16)
            }
            LindoBottomNavBar(
                items: [
                    LindoBottomNavItem(key: "home", label: "首页", icon: "Home", selectedIcon: "HomeSelected"),
                    LindoBottomNavItem(key: "discover", label: "发现", icon: "Compass", selectedIcon: "CompassSelected"),
                    LindoBottomNavItem(key: "messages", label: "消息", icon: "Bell", selectedIcon: "BellSelected", badgeCount: 12),
                    LindoBottomNavItem(key: "me", label: "我的", icon: "User", selectedIcon: "UserSelected", badgeDot: true),
                ],
                activeKey: activeTab,
                centerAction: LindoBottomNavCenterAction(label: "发布", icon: "Plus", onAction: {}),
                onSelect: { activeTab = $0 }
            )
        }
    }
}

struct LindoUI_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            LindoThemeRoot(isDark: true) {
                LindoPreviewSampleBody()
            }
            .previewDisplayName("Dark Default")

            LindoThemeRoot(isDark: false, brandTheme: .geekBlue) {
                LindoPreviewSampleBody()
            }
            .previewDisplayName("Light Geek Blue")

            LindoThemeRoot(isDark: true, isLightweight: true, fontScale: LindoFontScalePreset.maximum.scale) {
                LindoPreviewSampleBody()
            }
            .previewDisplayName("Lightweight 1.28x")

            LindoThemeRoot(isDark: true, themePackId: "winter_hearth") {
                LindoPreviewSampleBody()
            }
            .previewDisplayName("Winter Hearth Pack")
        }
    }
}
#endif
