// Lindo UI iOS / macOS SwiftUI — L5 Community Reading: FloorActionBar, TopicRow, ImageLightbox (1:1 parity with Android Compose)
import SwiftUI

public struct LindoFloorReaction: Identifiable, Sendable, Equatable {
    public let emoji: String
    public let count: Int
    public let active: Bool
    public var id: String { emoji }

    public init(emoji: String, count: Int, active: Bool = false) {
        self.emoji = emoji
        self.count = count
        self.active = active
    }
}

/// LD-FLOOR-BAR: Floor footer action bar — every button/reaction/child-replies toggle is optional with `>= 44pt` mobile hit targets.
public struct LindoFloorActionBar: View {
    @Environment(\.lindoTheme) private var theme

    public let likeCount: Int
    public let liked: Bool
    public let onToggleLike: (() -> Void)?
    public let replyCount: Int
    public let onReply: (() -> Void)?
    public let childReplyCount: Int
    public let childRepliesExpanded: Bool
    public let onToggleChildReplies: (() -> Void)?
    public let bookmarked: Bool
    public let onToggleBookmark: (() -> Void)?
    public let solved: Bool
    public let onCopy: (() -> Void)?
    public let onMore: (() -> Void)?
    public let reactions: [LindoFloorReaction]
    public let onToggleReaction: ((String) -> Void)?

    public init(
        likeCount: Int = 0,
        liked: Bool = false,
        onToggleLike: (() -> Void)? = nil,
        replyCount: Int = 0,
        onReply: (() -> Void)? = nil,
        childReplyCount: Int = 0,
        childRepliesExpanded: Bool = false,
        onToggleChildReplies: (() -> Void)? = nil,
        bookmarked: Bool = false,
        onToggleBookmark: (() -> Void)? = nil,
        solved: Bool = false,
        onCopy: (() -> Void)? = nil,
        onMore: (() -> Void)? = nil,
        reactions: [LindoFloorReaction] = [],
        onToggleReaction: ((String) -> Void)? = nil
    ) {
        self.likeCount = likeCount
        self.liked = liked
        self.onToggleLike = onToggleLike
        self.replyCount = replyCount
        self.onReply = onReply
        self.childReplyCount = childReplyCount
        self.childRepliesExpanded = childRepliesExpanded
        self.onToggleChildReplies = onToggleChildReplies
        self.bookmarked = bookmarked
        self.onToggleBookmark = onToggleBookmark
        self.solved = solved
        self.onCopy = onCopy
        self.onMore = onMore
        self.reactions = reactions
        self.onToggleReaction = onToggleReaction
    }

    public var body: some View {
        let p = theme.palette
        HStack(spacing: 4) {
            LindoFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                if solved {
                    LindoBadge(tone: .success, text: "已解答", iconName: "CheckCircle")
                }
                ForEach(reactions) { r in
                    Button(action: { onToggleReaction?(r.emoji) }) {
                        HStack(spacing: 4) {
                            Text(r.emoji).font(theme.metaFont(12))
                            Text("\(r.count)")
                                .font(theme.metaFont(12).monospacedDigit())
                                .foregroundStyle(r.active ? p.activeChipFg : p.surface.inkSecondary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(r.active ? p.activeChipBg : p.surface.subtleSurface, in: Capsule())
                        .overlay(Capsule().stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth))
                        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if childReplyCount > 0, let onToggleChildReplies {
                    Button(action: onToggleChildReplies) {
                        HStack(spacing: 3) {
                            Text("\(childReplyCount) 条回复")
                                .font(theme.metaFont(12.5))
                                .foregroundStyle(p.surface.inkSecondary)
                            LindoIcon(childRepliesExpanded ? "ChevronUp" : "ChevronDown", size: 13, color: p.surface.inkSecondary)
                        }
                        .frame(minHeight: LindoTokens.mobileMinHitTarget)
                        .padding(.horizontal, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 2) {
                if let onToggleLike {
                    let fg = liked ? p.semantic.likeFg : p.surface.inkSecondary
                    Button(action: onToggleLike) {
                        HStack(spacing: 4) {
                            LindoIcon(liked ? "HeartFilled" : "Heart", size: 16, color: fg)
                            if likeCount > 0 {
                                Text("\(likeCount)")
                                    .font(theme.metaFont(12.5).monospacedDigit())
                                    .foregroundStyle(fg)
                            }
                        }
                        .frame(minHeight: LindoTokens.mobileMinHitTarget)
                        .padding(.horizontal, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                if let onToggleBookmark {
                    LindoIconButton(
                        iconName: bookmarked ? "BookmarkFilled" : "Bookmark",
                        label: bookmarked ? "取消书签" : "收藏书签",
                        size: .sm,
                        active: bookmarked,
                        action: onToggleBookmark
                    )
                }

                if let onCopy {
                    LindoIconButton(iconName: "Copy", label: "复制本楼", size: .sm, action: onCopy)
                }

                if let onReply {
                    Button(action: onReply) {
                        HStack(spacing: 4) {
                            LindoIcon("Reply", size: 16, color: p.surface.inkSecondary)
                            Text(replyCount > 0 ? "\(replyCount)" : "回复")
                                .font(theme.metaFont(12.5))
                                .foregroundStyle(p.surface.inkSecondary)
                        }
                        .frame(minHeight: LindoTokens.mobileMinHitTarget)
                        .padding(.horizontal, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                if let onMore {
                    LindoIconButton(iconName: "MoreHoriz", label: "更多操作", size: .sm, action: onMore)
                }
            }
        }
        .padding(.top, 6)
    }
}

/// LD-TOPIC-ROW: Editorial flat topic row integrating `LindoAvatar` + `LindoCategoryBadge` + `LindoTagChip`.
public struct LindoTopicRow: View {
    @Environment(\.lindoTheme) private var theme

    public let title: String
    public let authorName: String?
    public let authorUsername: String?
    public let authorPrimaryGroup: String?
    public let authorFlair: LindoAvatarFlair?
    public let authorAvatarURL: URL?
    public let showAvatar: Bool?
    public let excerpt: String?
    public let category: String?
    public let tags: [String]
    public let likes: Int?
    public let replies: Int?
    public let views: String?
    public let timeAgo: String?
    public let unread: Bool
    public let pinned: Bool
    public let solved: Bool
    public let closed: Bool
    public let selected: Bool
    public let compact: Bool?
    public let showDivider: Bool
    public let onClick: (() -> Void)?

    public init(
        title: String,
        authorName: String? = nil,
        authorUsername: String? = nil,
        authorPrimaryGroup: String? = nil,
        authorFlair: LindoAvatarFlair? = nil,
        authorAvatarURL: URL? = nil,
        showAvatar: Bool? = nil,
        excerpt: String? = nil,
        category: String? = nil,
        tags: [String] = [],
        likes: Int? = nil,
        replies: Int? = nil,
        views: String? = nil,
        timeAgo: String? = nil,
        unread: Bool = false,
        pinned: Bool = false,
        solved: Bool = false,
        closed: Bool = false,
        selected: Bool = false,
        compact: Bool? = nil,
        showDivider: Bool = true,
        onClick: (() -> Void)? = nil
    ) {
        self.title = title
        self.authorName = authorName
        self.authorUsername = authorUsername
        self.authorPrimaryGroup = authorPrimaryGroup
        self.authorFlair = authorFlair
        self.authorAvatarURL = authorAvatarURL
        self.showAvatar = showAvatar
        self.excerpt = excerpt
        self.category = category
        self.tags = tags
        self.likes = likes
        self.replies = replies
        self.views = views
        self.timeAgo = timeAgo
        self.unread = unread
        self.pinned = pinned
        self.solved = solved
        self.closed = closed
        self.selected = selected
        self.compact = compact
        self.showDivider = showDivider
        self.onClick = onClick
    }

    public var body: some View {
        let p = theme.palette
        let isCompact = compact ?? theme.defaults.topicRowCompact
        let showAv = (showAvatar ?? theme.defaults.topicRowShowAvatar) && !(authorName?.isEmpty ?? true)
        let hasFooter = !(authorName?.isEmpty ?? true) || !(timeAgo?.isEmpty ?? true) || !(category?.isEmpty ?? true)
            || !tags.isEmpty || likes != nil || replies != nil || !(views?.isEmpty ?? true)

        LindoListRow(
            alignTop: hasFooter || !(excerpt?.isEmpty ?? true),
            dense: isCompact,
            selected: selected,
            unread: unread,
            showDivider: showDivider,
            onClick: onClick,
            leading: {
                if showAv, let authorName {
                    LindoAvatar(
                        name: authorName,
                        username: authorUsername ?? authorName,
                        primaryGroupName: authorPrimaryGroup,
                        size: isCompact ? LindoAvatarSize.sm.rawValue : LindoAvatarSize.md.rawValue,
                        flair: authorFlair,
                        imageURL: authorAvatarURL
                    )
                }
            },
            trailing: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: (hasFooter || !(excerpt?.isEmpty ?? true)) ? 5 : 0) {
                    HStack(alignment: .top, spacing: 5) {
                        if pinned {
                            LindoIcon("PinFilled", size: 13, color: p.accent).padding(.top, 4)
                        }
                        if closed {
                            LindoIcon("Lock", size: 13, color: p.surface.inkTertiary).padding(.top, 4)
                        }
                        if solved {
                            LindoIcon("CheckCircle", size: 13, color: p.semantic.success).padding(.top, 4)
                        }
                        Text(title)
                            .font(theme.readingFont(isCompact ? 15 : 16, weight: .semibold))
                            .foregroundStyle(p.surface.inkPrimary)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if let excerpt, !excerpt.isEmpty {
                        Text(excerpt)
                            .font(theme.metaFont(12.5))
                            .foregroundStyle(p.surface.inkSecondary)
                            .lineLimit(2)
                    }

                    if hasFooter {
                        HStack(alignment: .center, spacing: 8) {
                            LindoFlowLayout(horizontalSpacing: 6, verticalSpacing: 4) {
                                if let category, !category.isEmpty {
                                    LindoCategoryBadge(category, compact: isCompact)
                                }
                                ForEach(Array(tags.prefix(3)), id: \.self) { t in
                                    LindoTagChip(t, compact: isCompact)
                                }
                                let meta = [authorName, timeAgo].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                                if !meta.isEmpty {
                                    Text(meta)
                                        .font(theme.metaFont(12))
                                        .foregroundStyle(p.surface.inkSecondary)
                                        .lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            statsView
                        }
                    }
                }
            }
        )
    }

    @ViewBuilder
    private var statsView: some View {
        let tint = theme.palette.surface.inkTertiary
        if likes != nil || replies != nil || !(views?.isEmpty ?? true) {
            HStack(spacing: 8) {
                if let likes {
                    HStack(spacing: 3) {
                        LindoIcon("Heart", size: 12.5, color: tint)
                        Text("\(likes)").font(theme.metaFont(12).monospacedDigit()).foregroundStyle(tint)
                    }
                }
                if let replies {
                    HStack(spacing: 3) {
                        LindoIcon("MessageCircle", size: 12.5, color: tint)
                        Text("\(replies)").font(theme.metaFont(12).monospacedDigit()).foregroundStyle(tint)
                    }
                }
                if let views, !views.isEmpty {
                    HStack(spacing: 3) {
                        LindoIcon("Eye", size: 12.5, color: tint)
                        Text(views).font(theme.metaFont(12).monospacedDigit()).foregroundStyle(tint)
                    }
                }
            }
        }
    }
}

/// LD-LIGHTBOX: Pure `scrimLightbox` full-screen image viewer with zoom controls & dismiss.
public struct LindoImageLightbox<ImageContent: View>: View {
    @Environment(\.lindoTheme) private var theme
    @State private var zoom: CGFloat = 1.0

    public let open: Bool
    public let onDismiss: () -> Void
    public let caption: String?
    private let imageContent: ImageContent

    public init(
        open: Bool,
        onDismiss: @escaping () -> Void,
        caption: String? = nil,
        @ViewBuilder imageContent: () -> ImageContent
    ) {
        self.open = open
        self.onDismiss = onDismiss
        self.caption = caption
        self.imageContent = imageContent()
    }

    public var body: some View {
        Group {
            if open {
                let p = theme.palette
                let onDarkText = LindoTokens.onDarkInk
                VStack(spacing: 0) {
                    HStack(spacing: 6) {
                        Spacer()
                        LindoIconButton(iconName: "ZoomOut", label: "缩小", tone: .onDark) {
                            zoom = max(0.5, zoom - 0.25)
                        }
                        Text("\(Int((zoom * 100).rounded()))%")
                            .font(theme.metaFont(12).monospacedDigit())
                            .foregroundStyle(onDarkText.opacity(0.9))
                        LindoIconButton(iconName: "ZoomIn", label: "放大", tone: .onDark) {
                            zoom = min(3.0, zoom + 0.25)
                        }
                        LindoIconButton(iconName: "Close", label: "关闭预览", tone: .onDark, action: onDismiss)
                    }
                    .padding(12)

                    ZStack {
                        Button(action: onDismiss) {
                            Color.clear
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("关闭图片预览")

                        imageContent
                            .scaleEffect(zoom)
                            .animation(theme.reduceMotion ? nil : .easeOut(duration: 0.15), value: zoom)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(16)

                    if let caption, !caption.isEmpty {
                        Text(caption)
                            .font(theme.metaFont(12.5))
                            .foregroundStyle(onDarkText.opacity(0.84))
                            .lineLimit(2)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 20)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(p.semantic.scrimLightbox.ignoresSafeArea())
                .accessibilityIdentifier("lindo.lightbox")
                .lindoEscapeDismiss(active: open, enabled: theme.defaults.modalCloseOnEscape, onDismiss: onDismiss)
                .onAppear { zoom = 1.0 }
            }
        }
        .onChange(of: open) { isNowOpen in
            if isNowOpen { zoom = 1.0 }
        }
    }
}
