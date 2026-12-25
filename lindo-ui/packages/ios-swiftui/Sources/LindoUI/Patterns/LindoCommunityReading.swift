// Lindo UI iOS / macOS SwiftUI — L5 Community Reading: FloorActionBar, TopicRow, ImageLightbox (1:1 parity with Android Compose)
import SwiftUI

public struct LindoFloorReaction: Identifiable, Sendable, Equatable, Hashable {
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

/// Density size for `LindoFloorActionBar`.
public enum LindoFloorBarSize: String, Sendable, Equatable, Hashable, CaseIterable {
    case `default`
    case compact
}

/// LD-FLOOR-BAR: Floor footer action bar — every button/reaction/child-replies toggle is optional with `>= 44pt`
/// mobile hit targets, optional reaction picker trigger, custom reaction glyph renderer, copy menu slot,
/// `compact` nested-reply sizing, and `extraActions` trailing slot.
public struct LindoFloorActionBar<ExtraActions: View, ReactionGlyph: View, CopyMenu: View>: View {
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
    public let onOpenReactionPicker: (() -> Void)?
    public let size: LindoFloorBarSize
    public let accessibilityId: String?

    private let hasExtraActions: Bool
    private let hasReactionGlyph: Bool
    private let hasCopyMenu: Bool
    private let extraActions: ExtraActions
    private let reactionGlyphContent: ((LindoFloorReaction) -> ReactionGlyph)?
    private let copyMenuSlot: CopyMenu

    /// Creates a floor action bar with full `extraActions`, `reactionGlyphContent`, and `copyMenuSlot` slots.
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
        onToggleReaction: ((String) -> Void)? = nil,
        onOpenReactionPicker: (() -> Void)? = nil,
        size: LindoFloorBarSize = .default,
        accessibilityId: String? = nil,
        @ViewBuilder extraActions: () -> ExtraActions,
        @ViewBuilder reactionGlyphContent: @escaping (LindoFloorReaction) -> ReactionGlyph,
        @ViewBuilder copyMenuSlot: () -> CopyMenu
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
        self.onOpenReactionPicker = onOpenReactionPicker
        self.size = size
        self.accessibilityId = accessibilityId
        self.hasExtraActions = ExtraActions.self != EmptyView.self
        self.hasReactionGlyph = ReactionGlyph.self != EmptyView.self
        self.hasCopyMenu = CopyMenu.self != EmptyView.self
        self.extraActions = extraActions()
        self.reactionGlyphContent = reactionGlyphContent
        self.copyMenuSlot = copyMenuSlot()
    }

    /// Creates a floor action bar with an `extraActions` trailing slot.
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
        onToggleReaction: ((String) -> Void)? = nil,
        onOpenReactionPicker: (() -> Void)? = nil,
        size: LindoFloorBarSize = .default,
        accessibilityId: String? = nil,
        @ViewBuilder extraActions: () -> ExtraActions
    ) where ReactionGlyph == EmptyView, CopyMenu == EmptyView {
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
        self.onOpenReactionPicker = onOpenReactionPicker
        self.size = size
        self.accessibilityId = accessibilityId
        self.hasExtraActions = ExtraActions.self != EmptyView.self
        self.hasReactionGlyph = false
        self.hasCopyMenu = false
        self.extraActions = extraActions()
        self.reactionGlyphContent = nil
        self.copyMenuSlot = EmptyView()
    }

    /// Creates a standard floor action bar without custom slots.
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
        onToggleReaction: ((String) -> Void)? = nil,
        onOpenReactionPicker: (() -> Void)? = nil,
        size: LindoFloorBarSize = .default,
        accessibilityId: String? = nil
    ) where ExtraActions == EmptyView, ReactionGlyph == EmptyView, CopyMenu == EmptyView {
        self.init(
            likeCount: likeCount,
            liked: liked,
            onToggleLike: onToggleLike,
            replyCount: replyCount,
            onReply: onReply,
            childReplyCount: childReplyCount,
            childRepliesExpanded: childRepliesExpanded,
            onToggleChildReplies: onToggleChildReplies,
            bookmarked: bookmarked,
            onToggleBookmark: onToggleBookmark,
            solved: solved,
            onCopy: onCopy,
            onMore: onMore,
            reactions: reactions,
            onToggleReaction: onToggleReaction,
            onOpenReactionPicker: onOpenReactionPicker,
            size: size,
            accessibilityId: accessibilityId,
            extraActions: { EmptyView() }
        )
    }

    public var body: some View {
        let p = theme.palette
        let isCompact = size == .compact
        let iconSize: CGFloat = isCompact ? 14 : 16
        let textSize: CGFloat = isCompact ? 11.5 : 12.5

        HStack(spacing: 4) {
            LindoFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                if solved {
                    LindoBadge(tone: .success, text: "已解答", iconName: "CheckCircle")
                }
                ForEach(reactions) { r in
                    Button(action: { onToggleReaction?(r.emoji) }) {
                        HStack(spacing: 4) {
                            if hasReactionGlyph, let reactionGlyphContent {
                                reactionGlyphContent(r)
                            } else {
                                Text(r.emoji).font(theme.metaFont(isCompact ? 11.5 : 12))
                            }
                            Text("\(r.count)")
                                .font(theme.metaFont(isCompact ? 11.5 : 12).monospacedDigit())
                                .foregroundStyle(r.active ? p.activeChipFg : p.surface.inkSecondary)
                        }
                        .padding(.horizontal, isCompact ? 6 : 8)
                        .padding(.vertical, isCompact ? 2 : 3)
                        .background(r.active ? p.activeChipBg : p.surface.subtleSurface, in: Capsule())
                        .overlay(Capsule().stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth))
                        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if let onOpenReactionPicker {
                    LindoIconButton(
                        iconName: "Smile",
                        label: "添加表态",
                        size: .sm,
                        action: onOpenReactionPicker
                    )
                }
                if childReplyCount > 0, let onToggleChildReplies {
                    Button(action: onToggleChildReplies) {
                        HStack(spacing: 3) {
                            Text("\(childReplyCount) 条回复")
                                .font(theme.metaFont(textSize))
                                .foregroundStyle(p.surface.inkSecondary)
                            LindoIcon(childRepliesExpanded ? "ChevronUp" : "ChevronDown", size: 13, color: p.surface.inkSecondary)
                        }
                        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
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
                            LindoIcon(liked ? "HeartFilled" : "Heart", size: iconSize, color: fg)
                            if likeCount > 0 {
                                Text("\(likeCount)")
                                    .font(theme.metaFont(textSize).monospacedDigit())
                                    .foregroundStyle(fg)
                            }
                        }
                        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                        .padding(.horizontal, isCompact ? 6 : 8)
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

                if hasCopyMenu {
                    copyMenuSlot
                } else if let onCopy {
                    LindoIconButton(iconName: "Copy", label: "复制本楼", size: .sm, action: onCopy)
                }

                if let onReply {
                    Button(action: onReply) {
                        HStack(spacing: 4) {
                            LindoIcon("Reply", size: iconSize, color: p.surface.inkSecondary)
                            Text(replyCount > 0 ? "\(replyCount)" : "回复")
                                .font(theme.metaFont(textSize))
                                .foregroundStyle(p.surface.inkSecondary)
                        }
                        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                        .padding(.horizontal, isCompact ? 6 : 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                if hasExtraActions {
                    extraActions
                }

                if let onMore {
                    LindoIconButton(iconName: "MoreHoriz", label: "更多操作", size: .sm, action: onMore)
                }
            }
        }
        .padding(.top, isCompact ? 2 : 6)
        .lindoAccessibilityId(accessibilityId)
    }
}

/// Topic notification / watching level for `LindoTopicRow`.
public enum LindoTopicWatchingLevel: String, Sendable, Equatable, Hashable, CaseIterable {
    case normal
    case tracking
    case watching
    case muted
}

/// LD-TOPIC-ROW: Editorial flat topic row integrating `LindoAvatar` + `LindoCategoryBadge` + `LindoTagChip`,
/// supporting `readDimmed`, `bookmarked`, `watchingLevel`, `statusSlot`, and `onSelectCategory`/`onSelectTag`.
public struct LindoTopicRow<StatusSlot: View>: View {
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
    public let readDimmed: Bool
    public let pinned: Bool
    public let solved: Bool
    public let closed: Bool
    public let bookmarked: Bool
    public let watchingLevel: LindoTopicWatchingLevel
    public let selected: Bool
    public let compact: Bool?
    public let showDivider: Bool
    public let accessibilityId: String?
    public let onSelectCategory: (() -> Void)?
    public let onSelectTag: ((String) -> Void)?
    public let onClick: (() -> Void)?
    private let hasStatusSlot: Bool
    private let statusSlot: StatusSlot

    /// Creates a topic row with a custom `statusSlot`.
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
        readDimmed: Bool = false,
        pinned: Bool = false,
        solved: Bool = false,
        closed: Bool = false,
        bookmarked: Bool = false,
        watchingLevel: LindoTopicWatchingLevel = .normal,
        selected: Bool = false,
        compact: Bool? = nil,
        showDivider: Bool = true,
        accessibilityId: String? = nil,
        onSelectCategory: (() -> Void)? = nil,
        onSelectTag: ((String) -> Void)? = nil,
        onClick: (() -> Void)? = nil,
        @ViewBuilder statusSlot: () -> StatusSlot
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
        self.readDimmed = readDimmed
        self.pinned = pinned
        self.solved = solved
        self.closed = closed
        self.bookmarked = bookmarked
        self.watchingLevel = watchingLevel
        self.selected = selected
        self.compact = compact
        self.showDivider = showDivider
        self.accessibilityId = accessibilityId
        self.onSelectCategory = onSelectCategory
        self.onSelectTag = onSelectTag
        self.onClick = onClick
        self.hasStatusSlot = StatusSlot.self != EmptyView.self
        self.statusSlot = statusSlot()
    }

    /// Creates a standard topic row without a custom `statusSlot`.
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
        readDimmed: Bool = false,
        pinned: Bool = false,
        solved: Bool = false,
        closed: Bool = false,
        bookmarked: Bool = false,
        watchingLevel: LindoTopicWatchingLevel = .normal,
        selected: Bool = false,
        compact: Bool? = nil,
        showDivider: Bool = true,
        accessibilityId: String? = nil,
        onSelectCategory: (() -> Void)? = nil,
        onSelectTag: ((String) -> Void)? = nil,
        onClick: (() -> Void)? = nil
    ) where StatusSlot == EmptyView {
        self.init(
            title: title,
            authorName: authorName,
            authorUsername: authorUsername,
            authorPrimaryGroup: authorPrimaryGroup,
            authorFlair: authorFlair,
            authorAvatarURL: authorAvatarURL,
            showAvatar: showAvatar,
            excerpt: excerpt,
            category: category,
            tags: tags,
            likes: likes,
            replies: replies,
            views: views,
            timeAgo: timeAgo,
            unread: unread,
            readDimmed: readDimmed,
            pinned: pinned,
            solved: solved,
            closed: closed,
            bookmarked: bookmarked,
            watchingLevel: watchingLevel,
            selected: selected,
            compact: compact,
            showDivider: showDivider,
            accessibilityId: accessibilityId,
            onSelectCategory: onSelectCategory,
            onSelectTag: onSelectTag,
            onClick: onClick,
            statusSlot: { EmptyView() }
        )
    }

    public var body: some View {
        let p = theme.palette
        let isCompact = compact ?? theme.defaults.topicRowCompact
        let showAv = (showAvatar ?? theme.defaults.topicRowShowAvatar) && !(authorName?.isEmpty ?? true)
        let hasFooter = !(authorName?.isEmpty ?? true) || !(timeAgo?.isEmpty ?? true) || !(category?.isEmpty ?? true)
            || !tags.isEmpty || likes != nil || replies != nil || !(views?.isEmpty ?? true)
        let hasInteractiveMeta = onSelectCategory != nil || onSelectTag != nil
        let titleColor = readDimmed ? p.surface.inkSecondary : p.surface.inkPrimary

        let headerAndExcerpt = VStack(alignment: .leading, spacing: !(excerpt?.isEmpty ?? true) ? 5 : 0) {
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
                if bookmarked {
                    LindoIcon("BookmarkFilled", size: 13, color: p.accent).padding(.top, 4)
                }
                if watchingLevel == .watching {
                    LindoIcon("BellSelected", size: 13, color: p.accent).padding(.top, 4)
                } else if watchingLevel == .tracking {
                    LindoIcon("Bell", size: 13, color: p.surface.inkSecondary).padding(.top, 4)
                } else if watchingLevel == .muted {
                    LindoIcon("EyeOff", size: 13, color: p.surface.inkTertiary).padding(.top, 4)
                }
                Text(title)
                    .font(theme.readingFont(isCompact ? 15 : 16, weight: .semibold))
                    .foregroundStyle(titleColor)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if hasStatusSlot {
                    statusSlot
                }
            }

            if let excerpt, !excerpt.isEmpty {
                Text(excerpt)
                    .font(theme.metaFont(12.5))
                    .foregroundStyle(p.surface.inkSecondary)
                    .lineLimit(2)
            }
        }

        let footerSection = HStack(alignment: .center, spacing: 8) {
            LindoFlowLayout(horizontalSpacing: 6, verticalSpacing: 4) {
                if let category, !category.isEmpty {
                    LindoCategoryBadge(category, compact: isCompact, onClick: onSelectCategory)
                }
                ForEach(Array(tags.prefix(3)), id: \.self) { t in
                    LindoTagChip(
                        t,
                        compact: isCompact,
                        onClick: onSelectTag != nil ? { onSelectTag?(t) } : nil
                    )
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

        LindoListRow(
            alignTop: hasFooter || !(excerpt?.isEmpty ?? true),
            dense: isCompact,
            selected: selected,
            unread: unread,
            showDivider: showDivider,
            accessibilityId: accessibilityId,
            onClick: hasInteractiveMeta ? nil : onClick,
            leading: {
                if showAv, let authorName {
                    LindoAvatar(
                        name: authorName,
                        username: authorUsername ?? authorName,
                        primaryGroupName: authorPrimaryGroup,
                        size: isCompact ? LindoAvatarSize.sm.rawValue : LindoAvatarSize.md.rawValue,
                        flair: authorFlair,
                        imageURL: authorAvatarURL,
                        onClick: hasInteractiveMeta ? onClick : nil
                    )
                }
            },
            trailing: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: hasFooter ? 5 : 0) {
                    if hasInteractiveMeta, let onClick {
                        Button(action: onClick) {
                            headerAndExcerpt
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    } else {
                        headerAndExcerpt
                    }

                    if hasFooter {
                        footerSection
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

/// Image descriptor for multi-image gallery mode in `LindoImageLightbox`.
public struct LindoLightboxImage: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let src: String
    public let alt: String?
    public let caption: String?

    /// Creates a lightbox gallery image entry.
    public init(id: String? = nil, src: String, alt: String? = nil, caption: String? = nil) {
        self.id = (id?.isEmpty == false ? id : nil) ?? src
        self.src = src
        self.alt = alt
        self.caption = caption
    }
}

/// LD-LIGHTBOX: Pure `scrimLightbox` full-screen image viewer supporting single-image custom content or
/// multi-image gallery (`images[]`, `initialIndex`, prev/next, `1/N` counter, keyboard `←/→/0/+/-`),
/// double-tap `1x <-> 2x` zoom, drag-to-pan when zoomed, top-bar `actions` slot, and retryable load failure.
public struct LindoImageLightbox<ImageContent: View, Actions: View>: View {
    @Environment(\.lindoTheme) private var theme
    @Environment(\.lindoEscapeStack) private var escapeStack
    @State private var overlayToken = UUID()
    @State private var zoom: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var committedPan: CGSize = .zero
    @State private var currentIndex: Int = 0
    @State private var retryNonce: Int = 0

    public let open: Bool
    public let onDismiss: () -> Void
    public let caption: String?
    public let images: [LindoLightboxImage]
    public let initialIndex: Int
    public let onIndexChange: ((Int) -> Void)?
    public let failed: Bool
    public let onRetry: (() -> Void)?
    public let accessibilityId: String?
    private let hasCustomImage: Bool
    private let hasActions: Bool
    private let imageContent: ImageContent
    private let actions: Actions

    /// Creates a lightbox with custom `imageContent` and top-bar `actions` slots.
    public init(
        open: Bool,
        onDismiss: @escaping () -> Void,
        caption: String? = nil,
        images: [LindoLightboxImage] = [],
        initialIndex: Int = 0,
        onIndexChange: ((Int) -> Void)? = nil,
        failed: Bool = false,
        onRetry: (() -> Void)? = nil,
        accessibilityId: String? = nil,
        @ViewBuilder actions: () -> Actions,
        @ViewBuilder imageContent: () -> ImageContent
    ) {
        self.open = open
        self.onDismiss = onDismiss
        self.caption = caption
        self.images = images
        self.initialIndex = initialIndex
        self.onIndexChange = onIndexChange
        self.failed = failed
        self.onRetry = onRetry
        self.accessibilityId = accessibilityId
        self.hasCustomImage = ImageContent.self != EmptyView.self
        self.hasActions = Actions.self != EmptyView.self
        self.actions = actions()
        self.imageContent = imageContent()
    }

    /// Creates a lightbox with custom `imageContent` only (backwards-compatible initializer).
    public init(
        open: Bool,
        onDismiss: @escaping () -> Void,
        caption: String? = nil,
        images: [LindoLightboxImage] = [],
        initialIndex: Int = 0,
        onIndexChange: ((Int) -> Void)? = nil,
        failed: Bool = false,
        onRetry: (() -> Void)? = nil,
        accessibilityId: String? = nil,
        @ViewBuilder imageContent: () -> ImageContent
    ) where Actions == EmptyView {
        self.init(
            open: open,
            onDismiss: onDismiss,
            caption: caption,
            images: images,
            initialIndex: initialIndex,
            onIndexChange: onIndexChange,
            failed: failed,
            onRetry: onRetry,
            accessibilityId: accessibilityId,
            actions: { EmptyView() },
            imageContent: imageContent
        )
    }

    /// Creates a multi-image URL gallery lightbox with optional top-bar `actions`.
    public init(
        open: Bool,
        onDismiss: @escaping () -> Void,
        images: [LindoLightboxImage],
        initialIndex: Int = 0,
        onIndexChange: ((Int) -> Void)? = nil,
        failed: Bool = false,
        onRetry: (() -> Void)? = nil,
        accessibilityId: String? = nil,
        @ViewBuilder actions: () -> Actions
    ) where ImageContent == EmptyView {
        self.init(
            open: open,
            onDismiss: onDismiss,
            caption: nil,
            images: images,
            initialIndex: initialIndex,
            onIndexChange: onIndexChange,
            failed: failed,
            onRetry: onRetry,
            accessibilityId: accessibilityId,
            actions: actions,
            imageContent: { EmptyView() }
        )
    }

    /// Creates a multi-image URL gallery lightbox without extra action buttons.
    public init(
        open: Bool,
        onDismiss: @escaping () -> Void,
        images: [LindoLightboxImage],
        initialIndex: Int = 0,
        onIndexChange: ((Int) -> Void)? = nil,
        failed: Bool = false,
        onRetry: (() -> Void)? = nil,
        accessibilityId: String? = nil
    ) where ImageContent == EmptyView, Actions == EmptyView {
        self.init(
            open: open,
            onDismiss: onDismiss,
            caption: nil,
            images: images,
            initialIndex: initialIndex,
            onIndexChange: onIndexChange,
            failed: failed,
            onRetry: onRetry,
            accessibilityId: accessibilityId,
            actions: { EmptyView() },
            imageContent: { EmptyView() }
        )
    }

    private func clampedIndex(_ raw: Int) -> Int {
        guard !images.isEmpty else { return 0 }
        return min(images.count - 1, max(0, raw))
    }

    private func resetTransform() {
        zoom = 1.0
        panOffset = .zero
        committedPan = .zero
    }

    private func navigate(delta: Int) {
        guard images.count > 1 else { return }
        let next = (currentIndex + delta + images.count) % images.count
        currentIndex = next
        resetTransform()
        onIndexChange?(next)
    }

    private func adjustZoom(_ delta: CGFloat) {
        let next = min(3.0, max(0.5, zoom + delta))
        zoom = next
        if next <= 1.0 {
            panOffset = .zero
            committedPan = .zero
        }
    }

    private func toggleDoubleTapZoom() {
        if zoom > 1.05 {
            resetTransform()
        } else {
            zoom = 2.0
        }
    }

    @ViewBuilder
    private func mediaView(currentImage: LindoLightboxImage?) -> some View {
        let onDarkText = LindoTokens.onDarkInk
        if failed {
            VStack(spacing: 10) {
                LindoIcon("AlertTriangle", size: 28, color: onDarkText.opacity(0.85))
                Text("图片加载失败")
                    .font(theme.readingFont(14, weight: .medium))
                    .foregroundStyle(onDarkText)
                if let onRetry {
                    LindoButton("重新加载", variant: .tonal, size: .sm, leadingIcon: "Refresh", action: onRetry)
                }
            }
            .padding(20)
        } else if hasCustomImage {
            imageContent
        } else if let currentImage, let url = URL(string: currentImage.src) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFit()
                case .failure:
                    VStack(spacing: 10) {
                        LindoIcon("AlertTriangle", size: 28, color: onDarkText.opacity(0.85))
                        Text("图片加载失败")
                            .font(theme.readingFont(14, weight: .medium))
                            .foregroundStyle(onDarkText)
                        LindoButton("重试", variant: .tonal, size: .sm, leadingIcon: "Refresh") {
                            retryNonce += 1
                            onRetry?()
                        }
                    }
                case .empty:
                    LindoSpinner(size: 24, color: onDarkText)
                @unknown default:
                    LindoSpinner(size: 24, color: onDarkText)
                }
            }
            .id("\(currentImage.id)_\(retryNonce)")
        }
    }

    public var body: some View {
        Group {
            if open {
                let p = theme.palette
                let onDarkText = LindoTokens.onDarkInk
                let safeIdx = clampedIndex(currentIndex)
                let currentImage = images.isEmpty ? nil : images[safeIdx]
                let activeCaption = currentImage?.caption ?? caption
                let resolvedId = (accessibilityId?.isEmpty == false ? accessibilityId : nil) ?? "lindo.lightbox"

                VStack(spacing: 0) {
                    HStack(spacing: 6) {
                        if images.count > 1 {
                            Text("\(safeIdx + 1) / \(images.count)")
                                .font(theme.metaFont(12.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(onDarkText.opacity(0.9))
                                .padding(.leading, 8)
                        }
                        Spacer()
                        if hasActions {
                            HStack(spacing: 4) { actions }
                        }
                        LindoIconButton(iconName: "ZoomOut", label: "缩小", tone: .onDark) {
                            adjustZoom(-0.25)
                        }
                        Button(action: resetTransform) {
                            Text("\(Int((zoom * 100).rounded()))%")
                                .font(theme.metaFont(12).monospacedDigit())
                                .foregroundStyle(onDarkText.opacity(0.9))
                                .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("重置缩放比例")
                        LindoIconButton(iconName: "ZoomIn", label: "放大", tone: .onDark) {
                            adjustZoom(0.25)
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

                        mediaView(currentImage: currentImage)
                            .scaleEffect(zoom)
                            .offset(panOffset)
                            .animation(theme.reduceMotion ? nil : .easeOut(duration: 0.15), value: zoom)
                            .gesture(
                                DragGesture(minimumDistance: 4)
                                    .onChanged { value in
                                        guard zoom > 1.0 else { return }
                                        panOffset = CGSize(
                                            width: committedPan.width + value.translation.width,
                                            height: committedPan.height + value.translation.height
                                        )
                                    }
                                    .onEnded { _ in
                                        if zoom > 1.0 {
                                            committedPan = panOffset
                                        } else {
                                            panOffset = .zero
                                            committedPan = .zero
                                        }
                                    }
                            )
                            .highPriorityGesture(
                                TapGesture(count: 2).onEnded {
                                    if theme.reduceMotion {
                                        toggleDoubleTapZoom()
                                    } else {
                                        withAnimation(.easeOut(duration: 0.18)) {
                                            toggleDoubleTapZoom()
                                        }
                                    }
                                }
                            )

                        if images.count > 1 {
                            HStack {
                                LindoIconButton(iconName: "ChevronLeft", label: "上一张", tone: .onDark) {
                                    navigate(delta: -1)
                                }
                                Spacer()
                                LindoIconButton(iconName: "ChevronRight", label: "下一张", tone: .onDark) {
                                    navigate(delta: 1)
                                }
                            }
                            .padding(.horizontal, 8)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(16)

                    if let activeCaption, !activeCaption.isEmpty {
                        Text(activeCaption)
                            .font(theme.metaFont(12.5))
                            .foregroundStyle(onDarkText.opacity(0.84))
                            .lineLimit(2)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 20)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(p.semantic.scrimLightbox.ignoresSafeArea())
                .overlay {
                    LindoEscapeStackObserver(stack: escapeStack) { observedStack in
                        if observedStack.topToken == overlayToken {
                            HStack(spacing: 0) {
                                Button(action: { navigate(delta: -1) }) { EmptyView() }
                                    .keyboardShortcut(.leftArrow, modifiers: [])
                                Button(action: { navigate(delta: 1) }) { EmptyView() }
                                    .keyboardShortcut(.rightArrow, modifiers: [])
                                Button(action: resetTransform) { EmptyView() }
                                    .keyboardShortcut("0", modifiers: [])
                                Button(action: { adjustZoom(0.25) }) { EmptyView() }
                                    .keyboardShortcut("+", modifiers: [])
                                Button(action: { adjustZoom(-0.25) }) { EmptyView() }
                                    .keyboardShortcut("-", modifiers: [])
                            }
                            .frame(width: 0, height: 0)
                            .opacity(0.001)
                            .accessibilityHidden(true)
                        }
                    }
                }
                .lindoAccessibilityId(resolvedId)
                .lindoEscapeDismiss(
                    token: overlayToken,
                    active: open,
                    enabled: theme.defaults.modalCloseOnEscape,
                    onDismiss: onDismiss
                )
                .onAppear {
                    currentIndex = clampedIndex(initialIndex)
                    resetTransform()
                }
            }
        }
        .onChange(of: open) { isNowOpen in
            if isNowOpen {
                currentIndex = clampedIndex(initialIndex)
                resetTransform()
            }
        }
        .onChange(of: initialIndex) { next in
            currentIndex = clampedIndex(next)
            resetTransform()
        }
    }
}
