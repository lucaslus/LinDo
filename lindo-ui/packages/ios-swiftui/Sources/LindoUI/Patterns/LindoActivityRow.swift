// Lindo UI iOS / macOS SwiftUI — L5 Patterns: LindoActivityRow (LD-ACTIVITY-ROW, Wave 3 P2)
import SwiftUI

/// LD-ACTIVITY-ROW: Flat hairline activity/notification/bookmark row reusing `LindoListRow` editorial
/// styling (zero boxed card), with 2-line title & excerpt, optional `metaText`/`leading`/`badgesSlot`/`trailing`,
/// zero empty vertical gaps when optional text is omitted, and strict sibling `trailing` (zero nested buttons).
public struct LindoActivityRow<Leading: View, Badges: View, Trailing: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let metaText: String?
    public let title: String
    public let excerpt: String?
    public let unread: Bool
    public let selected: Bool
    public let showDivider: Bool
    public let onClick: (() -> Void)?
    public let accessibilityId: String?

    private let hasLeading: Bool
    private let hasBadges: Bool
    private let hasTrailing: Bool
    private let leading: Leading
    private let badgesSlot: Badges
    private let trailing: Trailing

    /// Creates an activity row with custom `leading`, `badgesSlot`, and `trailing` slots.
    public init(
        metaText: String? = nil,
        title: String,
        excerpt: String? = nil,
        unread: Bool = false,
        selected: Bool = false,
        showDivider: Bool = true,
        onClick: (() -> Void)? = nil,
        accessibilityId: String? = nil,
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder badgesSlot: () -> Badges,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.metaText = metaText
        self.title = title
        self.excerpt = excerpt
        self.unread = unread
        self.selected = selected
        self.showDivider = showDivider
        self.onClick = onClick
        self.accessibilityId = accessibilityId
        self.hasLeading = Leading.self != EmptyView.self
        self.hasBadges = Badges.self != EmptyView.self
        self.hasTrailing = Trailing.self != EmptyView.self
        self.leading = leading()
        self.badgesSlot = badgesSlot()
        self.trailing = trailing()
    }

    /// Creates an activity row with `leading` and `trailing` slots.
    public init(
        metaText: String? = nil,
        title: String,
        excerpt: String? = nil,
        unread: Bool = false,
        selected: Bool = false,
        showDivider: Bool = true,
        onClick: (() -> Void)? = nil,
        accessibilityId: String? = nil,
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder trailing: () -> Trailing
    ) where Badges == EmptyView {
        self.init(
            metaText: metaText,
            title: title,
            excerpt: excerpt,
            unread: unread,
            selected: selected,
            showDivider: showDivider,
            onClick: onClick,
            accessibilityId: accessibilityId,
            leading: leading,
            badgesSlot: { EmptyView() },
            trailing: trailing
        )
    }

    /// Creates an activity row with `badgesSlot` and `trailing` slots.
    public init(
        metaText: String? = nil,
        title: String,
        excerpt: String? = nil,
        unread: Bool = false,
        selected: Bool = false,
        showDivider: Bool = true,
        onClick: (() -> Void)? = nil,
        accessibilityId: String? = nil,
        @ViewBuilder badgesSlot: () -> Badges,
        @ViewBuilder trailing: () -> Trailing
    ) where Leading == EmptyView {
        self.init(
            metaText: metaText,
            title: title,
            excerpt: excerpt,
            unread: unread,
            selected: selected,
            showDivider: showDivider,
            onClick: onClick,
            accessibilityId: accessibilityId,
            leading: { EmptyView() },
            badgesSlot: badgesSlot,
            trailing: trailing
        )
    }

    /// Creates an activity row with a `leading` slot only.
    public init(
        metaText: String? = nil,
        title: String,
        excerpt: String? = nil,
        unread: Bool = false,
        selected: Bool = false,
        showDivider: Bool = true,
        onClick: (() -> Void)? = nil,
        accessibilityId: String? = nil,
        @ViewBuilder leading: () -> Leading
    ) where Badges == EmptyView, Trailing == EmptyView {
        self.init(
            metaText: metaText,
            title: title,
            excerpt: excerpt,
            unread: unread,
            selected: selected,
            showDivider: showDivider,
            onClick: onClick,
            accessibilityId: accessibilityId,
            leading: leading,
            badgesSlot: { EmptyView() },
            trailing: { EmptyView() }
        )
    }

    /// Creates an activity row with a `badgesSlot` only.
    public init(
        metaText: String? = nil,
        title: String,
        excerpt: String? = nil,
        unread: Bool = false,
        selected: Bool = false,
        showDivider: Bool = true,
        onClick: (() -> Void)? = nil,
        accessibilityId: String? = nil,
        @ViewBuilder badgesSlot: () -> Badges
    ) where Leading == EmptyView, Trailing == EmptyView {
        self.init(
            metaText: metaText,
            title: title,
            excerpt: excerpt,
            unread: unread,
            selected: selected,
            showDivider: showDivider,
            onClick: onClick,
            accessibilityId: accessibilityId,
            leading: { EmptyView() },
            badgesSlot: badgesSlot,
            trailing: { EmptyView() }
        )
    }

    /// Creates an activity row with a `trailing` slot only.
    public init(
        metaText: String? = nil,
        title: String,
        excerpt: String? = nil,
        unread: Bool = false,
        selected: Bool = false,
        showDivider: Bool = true,
        onClick: (() -> Void)? = nil,
        accessibilityId: String? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) where Leading == EmptyView, Badges == EmptyView {
        self.init(
            metaText: metaText,
            title: title,
            excerpt: excerpt,
            unread: unread,
            selected: selected,
            showDivider: showDivider,
            onClick: onClick,
            accessibilityId: accessibilityId,
            leading: { EmptyView() },
            badgesSlot: { EmptyView() },
            trailing: trailing
        )
    }

    /// Creates a standard activity row without custom slots.
    public init(
        metaText: String? = nil,
        title: String,
        excerpt: String? = nil,
        unread: Bool = false,
        selected: Bool = false,
        showDivider: Bool = true,
        onClick: (() -> Void)? = nil,
        accessibilityId: String? = nil
    ) where Leading == EmptyView, Badges == EmptyView, Trailing == EmptyView {
        self.init(
            metaText: metaText,
            title: title,
            excerpt: excerpt,
            unread: unread,
            selected: selected,
            showDivider: showDivider,
            onClick: onClick,
            accessibilityId: accessibilityId,
            leading: { EmptyView() },
            badgesSlot: { EmptyView() },
            trailing: { EmptyView() }
        )
    }

    @ViewBuilder
    private var textBlock: some View {
        let p = theme.palette
        let hasMeta = !(metaText?.isEmpty ?? true)
        let hasExcerpt = !(excerpt?.isEmpty ?? true)

        VStack(alignment: .leading, spacing: (hasMeta || hasExcerpt || hasBadges) ? 4 : 0) {
            if hasMeta, let metaText {
                HStack(spacing: 6) {
                    if unread {
                        LindoBadge(kind: .dot, tone: .accent)
                    }
                    Text(metaText)
                        .font(theme.metaFont(12))
                        .foregroundStyle(p.surface.inkTertiary)
                        .lineLimit(1)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if unread && !hasMeta {
                    LindoBadge(kind: .dot, tone: .accent)
                }
                Text(title)
                    .font(theme.readingFont(15, weight: unread ? .semibold : .medium))
                    .foregroundStyle(p.surface.inkPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }

            if hasExcerpt, let excerpt {
                Text(excerpt)
                    .font(theme.readingFont(13.5))
                    .foregroundStyle(p.surface.inkSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }

            if hasBadges {
                HStack(spacing: 6) {
                    badgesSlot
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    public var body: some View {
        let p = theme.palette
        let hasExtraLines = !(metaText?.isEmpty ?? true) || !(excerpt?.isEmpty ?? true) || hasBadges

        if hasTrailing, let onClick {
            // Strict sibling trailing layout: prevents nested buttons when `trailing` contains interactive controls.
            let bg: Color = {
                if selected { return p.surface.selectedRowBg }
                if unread { return p.accent.opacity(p.semantic.unreadRowTintAlpha) }
                return .clear
            }()

            VStack(spacing: 0) {
                ZStack(alignment: .leading) {
                    HStack(alignment: hasExtraLines ? .top : .center, spacing: 12) {
                        Button(action: onClick) {
                            HStack(alignment: hasExtraLines ? .top : .center, spacing: 12) {
                                if hasLeading { leading }
                                textBlock
                            }
                            .frame(maxWidth: .infinity, minHeight: LindoTokens.mobileMinHitTarget, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        trailing
                    }
                    .frame(minHeight: LindoTokens.settingRowMinHeight)
                    .padding(.horizontal, LindoTokens.pageHorizontalPadding)
                    .padding(.vertical, 12)

                    if selected {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(p.accent)
                            .frame(width: 2.5)
                            .padding(.vertical, 8)
                    }
                }
                .background(bg)

                if showDivider {
                    LindoDivider(soft: true)
                }
            }
            .lindoAccessibilityId(accessibilityId)
        } else {
            LindoListRow(
                alignTop: hasExtraLines,
                selected: selected,
                unread: unread,
                showDivider: showDivider,
                accessibilityId: accessibilityId,
                onClick: onClick,
                leading: { leading },
                trailing: { trailing },
                content: { textBlock }
            )
        }
    }
}
