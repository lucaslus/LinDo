// Lindo UI iOS / macOS SwiftUI — L5 Patterns: LindoInlineQuoteCard (1:1 parity with Android Compose)
import SwiftUI

/// LD-INLINE-QUOTE: Expandable inline parent-post / reply quote card with avatar, OP badge, floor number,
/// strict sibling expand & jump-to-source `>= 44×44pt` controls, and zero-`AnyView` slots.
public struct LindoInlineQuoteCard<AvatarContent: View, ExpandedContent: View>: View {
    @Environment(\.lindoTheme) private var theme
    @State private var innerExpanded: Bool

    public let authorName: String
    public let authorUsername: String?
    public let authorAvatar: String?
    public let isOp: Bool
    public let floorNumber: Int?
    public let excerpt: String
    public let fullContent: String?
    public let expandable: Bool?
    public let expanded: Bool?
    public let defaultExpanded: Bool
    public let jumpLabel: String
    public let accessibilityId: String?
    public let onExpandedChange: ((Bool) -> Void)?
    public let onJumpToSource: (() -> Void)?

    private let hasCustomAvatar: Bool
    private let hasExpandedContent: Bool
    private let avatarContent: AvatarContent
    private let expandedContent: ExpandedContent

    /// Creates an inline quote card with custom `avatarContent` and `expandedContent` slots.
    public init(
        authorName: String,
        authorUsername: String? = nil,
        authorAvatar: String? = nil,
        isOp: Bool = false,
        floorNumber: Int? = nil,
        excerpt: String,
        fullContent: String? = nil,
        expandable: Bool? = nil,
        expanded: Bool? = nil,
        defaultExpanded: Bool = false,
        jumpLabel: String = "跳转原楼",
        accessibilityId: String? = nil,
        onExpandedChange: ((Bool) -> Void)? = nil,
        onJumpToSource: (() -> Void)? = nil,
        @ViewBuilder avatarContent: () -> AvatarContent,
        @ViewBuilder expandedContent: () -> ExpandedContent
    ) {
        self.authorName = authorName
        self.authorUsername = authorUsername
        self.authorAvatar = authorAvatar
        self.isOp = isOp
        self.floorNumber = floorNumber
        self.excerpt = excerpt
        self.fullContent = fullContent
        self.expandable = expandable
        self.expanded = expanded
        self.defaultExpanded = defaultExpanded
        self._innerExpanded = State(initialValue: expanded ?? defaultExpanded)
        self.jumpLabel = jumpLabel
        self.accessibilityId = accessibilityId
        self.onExpandedChange = onExpandedChange
        self.onJumpToSource = onJumpToSource
        self.hasCustomAvatar = AvatarContent.self != EmptyView.self
        self.hasExpandedContent = ExpandedContent.self != EmptyView.self
        self.avatarContent = avatarContent()
        self.expandedContent = expandedContent()
    }

    /// Creates an inline quote card with a custom `expandedContent` slot.
    public init(
        authorName: String,
        authorUsername: String? = nil,
        authorAvatar: String? = nil,
        isOp: Bool = false,
        floorNumber: Int? = nil,
        excerpt: String,
        fullContent: String? = nil,
        expandable: Bool? = nil,
        expanded: Bool? = nil,
        defaultExpanded: Bool = false,
        jumpLabel: String = "跳转原楼",
        accessibilityId: String? = nil,
        onExpandedChange: ((Bool) -> Void)? = nil,
        onJumpToSource: (() -> Void)? = nil,
        @ViewBuilder expandedContent: () -> ExpandedContent
    ) where AvatarContent == EmptyView {
        self.init(
            authorName: authorName,
            authorUsername: authorUsername,
            authorAvatar: authorAvatar,
            isOp: isOp,
            floorNumber: floorNumber,
            excerpt: excerpt,
            fullContent: fullContent,
            expandable: expandable,
            expanded: expanded,
            defaultExpanded: defaultExpanded,
            jumpLabel: jumpLabel,
            accessibilityId: accessibilityId,
            onExpandedChange: onExpandedChange,
            onJumpToSource: onJumpToSource,
            avatarContent: { EmptyView() },
            expandedContent: expandedContent
        )
    }

    /// Creates a standard inline quote card without custom slots.
    public init(
        authorName: String,
        authorUsername: String? = nil,
        authorAvatar: String? = nil,
        isOp: Bool = false,
        floorNumber: Int? = nil,
        excerpt: String,
        fullContent: String? = nil,
        expandable: Bool? = nil,
        expanded: Bool? = nil,
        defaultExpanded: Bool = false,
        jumpLabel: String = "跳转原楼",
        accessibilityId: String? = nil,
        onExpandedChange: ((Bool) -> Void)? = nil,
        onJumpToSource: (() -> Void)? = nil
    ) where AvatarContent == EmptyView, ExpandedContent == EmptyView {
        self.init(
            authorName: authorName,
            authorUsername: authorUsername,
            authorAvatar: authorAvatar,
            isOp: isOp,
            floorNumber: floorNumber,
            excerpt: excerpt,
            fullContent: fullContent,
            expandable: expandable,
            expanded: expanded,
            defaultExpanded: defaultExpanded,
            jumpLabel: jumpLabel,
            accessibilityId: accessibilityId,
            onExpandedChange: onExpandedChange,
            onJumpToSource: onJumpToSource,
            avatarContent: { EmptyView() },
            expandedContent: { EmptyView() }
        )
    }

    private var canExpand: Bool {
        expandable ?? (!(fullContent?.isEmpty ?? true) || hasExpandedContent)
    }

    private var isExpanded: Bool {
        expanded ?? innerExpanded
    }

    private func toggleExpanded() {
        guard canExpand else { return }
        let next = !isExpanded
        let apply = {
            if expanded == nil {
                innerExpanded = next
            }
            onExpandedChange?(next)
        }
        if theme.reduceMotion {
            apply()
        } else {
            withAnimation(.easeOut(duration: LindoTokens.motionNormalSeconds)) {
                apply()
            }
        }
    }

    public var body: some View {
        let p = theme.palette
        let r = p.radius(.sm)
        let currentlyExpanded = isExpanded
        let avatarURL = authorAvatar.flatMap { $0.isEmpty ? nil : URL(string: $0) }

        HStack(spacing: 0) {
            Rectangle()
                .fill(p.accent)
                .frame(width: 2.5)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    if hasCustomAvatar {
                        avatarContent
                            .frame(width: 20, height: 20)
                            .clipShape(Circle())
                    } else {
                        LindoAvatar(
                            name: authorName,
                            username: authorUsername ?? authorName,
                            autoSiteRules: false,
                            size: 20,
                            imageURL: avatarURL
                        )
                    }

                    Text(authorName)
                        .font(theme.metaFont(12.5, weight: .semibold))
                        .foregroundStyle(p.surface.inkPrimary)
                        .lineLimit(1)

                    if isOp {
                        LindoBadge(tone: .accent, text: "楼主")
                    }

                    if let floorNumber, floorNumber > 0 {
                        Text("#\(floorNumber)")
                            .font(theme.metaFont(11.5).monospacedDigit())
                            .foregroundStyle(p.surface.inkTertiary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 0)

                    if let onJumpToSource {
                        LindoIconButton(
                            iconName: "ArrowRight",
                            label: jumpLabel,
                            size: .sm,
                            action: onJumpToSource
                        )
                    }

                    if canExpand {
                        LindoIconButton(
                            iconName: currentlyExpanded ? "ChevronUp" : "ChevronDown",
                            label: currentlyExpanded ? "收起引用" : "展开引用",
                            size: .sm,
                            action: toggleExpanded
                        )
                    }
                }

                if currentlyExpanded {
                    if hasExpandedContent {
                        expandedContent
                    } else if let fullContent, !fullContent.isEmpty {
                        Text(fullContent)
                            .font(theme.readingFont(13.5))
                            .foregroundStyle(p.surface.inkBody)
                            .lineSpacing(3)
                    } else {
                        Text(excerpt)
                            .font(theme.readingFont(13.5))
                            .foregroundStyle(p.surface.inkBody)
                            .lineSpacing(3)
                    }
                } else {
                    Text(excerpt)
                        .font(theme.metaFont(12.5))
                        .foregroundStyle(p.surface.inkSecondary)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 10)
            .padding(.trailing, 6)
            .padding(.vertical, 8)
        }
        .background(p.surface.subtleSurface)
        .clipShape(RoundedRectangle(cornerRadius: r, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
        }
        .lindoAccessibilityId(accessibilityId)
    }
}
