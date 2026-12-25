// Lindo UI iOS / macOS SwiftUI — L3 Layout & Lists: LindoListRow & LindoSectionHeader (1:1 parity with Android Compose)
import SwiftUI

/// LD-ROW: Editorial flat hairline list row — zero boxed cards, optional selected accent rail & unread tint.
/// Automatically centers vertically when single-line (`description == nil` and `alignTop == false`).
public struct LindoListRow<Leading: View, Trailing: View, Content: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let title: String?
    public let description: String?
    public let alignTop: Bool
    public let dense: Bool
    public let selected: Bool
    public let unread: Bool
    public let showDivider: Bool
    public let dividerInsetStart: CGFloat
    public let enabled: Bool
    /// Optional UI automation identifier exposed via `.accessibilityIdentifier(...)`.
    public let accessibilityId: String?
    public let onClick: (() -> Void)?

    private let hasLeading: Bool
    private let hasTrailing: Bool
    private let hasCustomContent: Bool
    private let leading: Leading
    private let trailing: Trailing
    private let content: Content

    public init(
        title: String? = nil,
        description: String? = nil,
        alignTop: Bool = false,
        dense: Bool = false,
        selected: Bool = false,
        unread: Bool = false,
        showDivider: Bool = true,
        dividerInsetStart: CGFloat = 0,
        enabled: Bool = true,
        accessibilityId: String? = nil,
        onClick: (() -> Void)? = nil,
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.description = description
        self.alignTop = alignTop
        self.dense = dense
        self.selected = selected
        self.unread = unread
        self.showDivider = showDivider
        self.dividerInsetStart = dividerInsetStart
        self.enabled = enabled
        self.accessibilityId = accessibilityId
        self.onClick = onClick
        self.hasLeading = Leading.self != EmptyView.self
        self.hasTrailing = Trailing.self != EmptyView.self
        self.hasCustomContent = Content.self != EmptyView.self
        self.leading = leading()
        self.trailing = trailing()
        self.content = content()
    }

    public init(
        title: String,
        description: String? = nil,
        alignTop: Bool = false,
        dense: Bool = false,
        selected: Bool = false,
        unread: Bool = false,
        showDivider: Bool = true,
        dividerInsetStart: CGFloat = 0,
        enabled: Bool = true,
        accessibilityId: String? = nil,
        onClick: (() -> Void)? = nil
    ) where Leading == EmptyView, Trailing == EmptyView, Content == EmptyView {
        self.init(
            title: title,
            description: description,
            alignTop: alignTop,
            dense: dense,
            selected: selected,
            unread: unread,
            showDivider: showDivider,
            dividerInsetStart: dividerInsetStart,
            enabled: enabled,
            accessibilityId: accessibilityId,
            onClick: onClick,
            leading: { EmptyView() },
            trailing: { EmptyView() },
            content: { EmptyView() }
        )
    }

    public var body: some View {
        let p = theme.palette
        let bg: Color = {
            if selected { return p.surface.selectedRowBg }
            if unread { return p.accent.opacity(p.semantic.unreadRowTintAlpha) }
            return .clear
        }()
        let hasDesc = !(description?.isEmpty ?? true)

        let rowSurface = ZStack(alignment: .leading) {
            HStack(alignment: alignTop ? .top : .center, spacing: 12) {
                if hasLeading { leading }

                Group {
                    if hasCustomContent {
                        content
                    } else {
                        VStack(alignment: .leading, spacing: hasDesc ? 2 : 0) {
                            if let title, !title.isEmpty {
                                Text(title)
                                    .font(theme.readingFont(15, weight: .medium))
                                    .foregroundStyle(p.surface.inkPrimary)
                                    .lineLimit(1)
                            }
                            if hasDesc, let description {
                                Text(description)
                                    .font(theme.metaFont(12))
                                    .foregroundStyle(p.surface.inkTertiary)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if hasTrailing { trailing }
            }
            .frame(minHeight: dense ? 44 : LindoTokens.settingRowMinHeight)
            .padding(.horizontal, LindoTokens.pageHorizontalPadding)
            .padding(.vertical, dense ? 8 : 12)

            if selected {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(p.accent)
                    .frame(width: 2.5)
                    .padding(.vertical, 8)
            }
        }
        .background(bg)
        .opacity(enabled ? 1.0 : 0.45)
        .contentShape(Rectangle())

        VStack(spacing: 0) {
            if let onClick {
                Button(action: { if enabled { onClick() } }) {
                    rowSurface
                }
                .buttonStyle(.plain)
                .disabled(!enabled)
            } else {
                rowSurface
            }

            if showDivider {
                LindoDivider(soft: true, insetStart: dividerInsetStart)
            }
        }
        .lindoAccessibilityId(accessibilityId)
    }
}

public enum LindoSectionHeaderSize: String, Sendable, Equatable, Hashable, CaseIterable {
    case compact, title
}

/// Vertical density mode for `LindoSectionHeader`.
public enum LindoSectionHeaderDensity: String, Sendable, Equatable, Hashable, CaseIterable {
    case `default`
    case compact
}

/// LD-SECTION: Restrained list/settings section header with optional icon, count, subtitle, compact density & trailing action.
public struct LindoSectionHeader<Action: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let title: String
    public let subtitle: String?
    public let iconName: String?
    public let count: String?
    public let size: LindoSectionHeaderSize
    public let density: LindoSectionHeaderDensity
    public let showDivider: Bool
    public let accessibilityId: String?
    private let hasAction: Bool
    private let action: Action

    public init(
        _ title: String,
        subtitle: String? = nil,
        iconName: String? = nil,
        count: String? = nil,
        size: LindoSectionHeaderSize = .compact,
        density: LindoSectionHeaderDensity = .default,
        showDivider: Bool = false,
        accessibilityId: String? = nil,
        @ViewBuilder action: () -> Action
    ) {
        self.title = title
        self.subtitle = subtitle
        self.iconName = iconName
        self.count = count
        self.size = size
        self.density = density
        self.showDivider = showDivider
        self.accessibilityId = accessibilityId
        self.hasAction = Action.self != EmptyView.self
        self.action = action()
    }

    public init(
        _ title: String,
        subtitle: String? = nil,
        iconName: String? = nil,
        count: String? = nil,
        size: LindoSectionHeaderSize = .compact,
        density: LindoSectionHeaderDensity = .default,
        showDivider: Bool = false,
        accessibilityId: String? = nil
    ) where Action == EmptyView {
        self.init(
            title,
            subtitle: subtitle,
            iconName: iconName,
            count: count,
            size: size,
            density: density,
            showDivider: showDivider,
            accessibilityId: accessibilityId,
            action: { EmptyView() }
        )
    }

    public var body: some View {
        let p = theme.palette
        let hasSub = !(subtitle?.isEmpty ?? true)
        let isCompactDensity = density == .compact

        VStack(spacing: 0) {
            HStack(alignment: hasSub ? .top : .center, spacing: 8) {
                VStack(alignment: .leading, spacing: hasSub ? 2 : 0) {
                    HStack(spacing: 6) {
                        if let iconName {
                            LindoIcon(iconName, size: size == .title ? 16 : 14, color: p.accent)
                        }
                        Text(title)
                            .font(
                                isCompactDensity
                                    ? theme.metaFont(12, weight: .semibold)
                                    : (size == .title ? theme.readingFont(17, weight: .semibold) : theme.metaFont(12.5, weight: .semibold))
                            )
                            .foregroundStyle(
                                isCompactDensity
                                    ? p.surface.inkTertiary
                                    : (size == .title ? p.surface.inkPrimary : p.surface.inkSecondary)
                            )
                            .lineLimit(1)
                        if let count, !count.isEmpty {
                            Text(count)
                                .font(theme.metaFont(12).monospacedDigit())
                                .foregroundStyle(p.surface.inkTertiary)
                        }
                    }
                    if hasSub, let subtitle {
                        Text(subtitle)
                            .font(theme.metaFont(12))
                            .foregroundStyle(p.surface.inkTertiary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if hasAction { action }
            }
            .padding(.horizontal, LindoTokens.pageHorizontalPadding)
            .padding(.top, isCompactDensity ? 10 : 10)
            .padding(.bottom, isCompactDensity ? 4 : 10)

            if showDivider {
                LindoDivider(soft: true)
            }
        }
        .lindoAccessibilityId(accessibilityId)
    }
}
