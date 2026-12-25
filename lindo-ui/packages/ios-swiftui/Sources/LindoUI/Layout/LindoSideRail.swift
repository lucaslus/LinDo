// Lindo UI iOS / macOS SwiftUI — L3 Layout: LindoSideRail (1:1 visual fidelity with real Lindo Desktop SideRail)
import SwiftUI

/// Structural layout mode for `LindoSideRail`.
/// - `.rail` (default): Real Lindo `72pt` (`76pt` macOS) vertical stacked icon+label rail with left-edge glowing gold bar,
///   `54×46` warm `9%` accent tiles, top-right crimson unread pills, and optional circular `+` primary action.
/// - `.sidebar`: Opt-in `188pt` expandable/collapsible horizontal sidebar.
public enum LindoSideRailLayout: String, Sendable, Equatable, Hashable, CaseIterable {
    case rail
    case sidebar
}

/// Optional circular primary action descriptor for `LindoSideRail` (e.g. Lindo's circular `+` publish button).
public struct LindoSideRailPrimaryAction: Sendable, Equatable, Hashable {
    public let label: String
    public let iconName: String
    public let accessibilityId: String?

    /// Creates a primary action button descriptor for `LindoSideRail`.
    public init(
        label: String,
        iconName: String = "Plus",
        accessibilityId: String? = nil
    ) {
        self.label = label
        self.iconName = iconName
        self.accessibilityId = accessibilityId
    }
}

/// Destination item descriptor for `LindoSideRail`.
public struct LindoSideRailItem: Identifiable, Sendable, Equatable, Hashable {
    public let key: String
    public let label: String
    public let icon: String
    public let selectedIcon: String?
    public let badgeCount: Int
    public let badgeDot: Bool
    public let disabled: Bool
    public var id: String { key }

    /// Creates a side rail navigation item.
    public init(
        key: String,
        label: String,
        icon: String,
        selectedIcon: String? = nil,
        badgeCount: Int = 0,
        badgeDot: Bool = false,
        disabled: Bool = false
    ) {
        self.key = key
        self.label = label
        self.icon = icon
        self.selectedIcon = selectedIcon
        self.badgeCount = max(0, badgeCount)
        self.badgeDot = badgeDot
        self.disabled = disabled
    }
}

/// LD-SIDE-RAIL: Authentic Lindo `72pt` (`76pt` macOS) vertical stacked icon rail (with opt-in `.sidebar` mode),
/// flush left-edge `3×22pt` glowing accent indicator, `54×46` warm `9%` active tiles, unified crimson unread count pills,
/// optional circular primary action slot, merged VoiceOver labels, and LIFO Escape-dismissible flyout pane.
public struct LindoSideRail<Header: View, Footer: View, Flyout: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let items: [LindoSideRailItem]
    public let activeKey: String
    public let layout: LindoSideRailLayout
    public let collapsed: Bool
    public let primaryAction: LindoSideRailPrimaryAction?
    public let flyoutOpen: Bool
    public let ariaLabel: String
    public let accessibilityId: String?
    public let onSelect: (String) -> Void
    public let onPrimaryAction: (() -> Void)?
    public let onToggleCollapse: (() -> Void)?
    public let onCloseFlyout: (() -> Void)?

    private let hasHeader: Bool
    private let hasFooter: Bool
    private let hasFlyout: Bool
    private let header: Header
    private let footer: Footer
    private let flyoutContent: Flyout

    /// Creates a side rail with `header`, `footer`, and `flyoutContent` slots.
    public init(
        items: [LindoSideRailItem],
        activeKey: String,
        layout: LindoSideRailLayout = .rail,
        collapsed: Bool = false,
        primaryAction: LindoSideRailPrimaryAction? = nil,
        flyoutOpen: Bool = false,
        ariaLabel: String = "主侧栏",
        accessibilityId: String? = nil,
        onSelect: @escaping (String) -> Void,
        onPrimaryAction: (() -> Void)? = nil,
        onToggleCollapse: (() -> Void)? = nil,
        onCloseFlyout: (() -> Void)? = nil,
        @ViewBuilder header: () -> Header,
        @ViewBuilder footer: () -> Footer,
        @ViewBuilder flyoutContent: () -> Flyout
    ) {
        self.items = items
        self.activeKey = activeKey
        self.layout = layout
        self.collapsed = collapsed
        self.primaryAction = primaryAction
        self.flyoutOpen = flyoutOpen
        self.ariaLabel = ariaLabel
        self.accessibilityId = accessibilityId
        self.onSelect = onSelect
        self.onPrimaryAction = onPrimaryAction
        self.onToggleCollapse = onToggleCollapse
        self.onCloseFlyout = onCloseFlyout
        self.hasHeader = Header.self != EmptyView.self
        self.hasFooter = Footer.self != EmptyView.self
        self.hasFlyout = Flyout.self != EmptyView.self
        self.header = header()
        self.footer = footer()
        self.flyoutContent = flyoutContent()
    }

    /// Creates a side rail with `header` and `footer` slots.
    public init(
        items: [LindoSideRailItem],
        activeKey: String,
        layout: LindoSideRailLayout = .rail,
        collapsed: Bool = false,
        primaryAction: LindoSideRailPrimaryAction? = nil,
        ariaLabel: String = "主侧栏",
        accessibilityId: String? = nil,
        onSelect: @escaping (String) -> Void,
        onPrimaryAction: (() -> Void)? = nil,
        onToggleCollapse: (() -> Void)? = nil,
        @ViewBuilder header: () -> Header,
        @ViewBuilder footer: () -> Footer
    ) where Flyout == EmptyView {
        self.init(
            items: items,
            activeKey: activeKey,
            layout: layout,
            collapsed: collapsed,
            primaryAction: primaryAction,
            flyoutOpen: false,
            ariaLabel: ariaLabel,
            accessibilityId: accessibilityId,
            onSelect: onSelect,
            onPrimaryAction: onPrimaryAction,
            onToggleCollapse: onToggleCollapse,
            onCloseFlyout: nil,
            header: header,
            footer: footer,
            flyoutContent: { EmptyView() }
        )
    }

    /// Creates a standard side rail without custom slots.
    public init(
        items: [LindoSideRailItem],
        activeKey: String,
        layout: LindoSideRailLayout = .rail,
        collapsed: Bool = false,
        primaryAction: LindoSideRailPrimaryAction? = nil,
        ariaLabel: String = "主侧栏",
        accessibilityId: String? = nil,
        onSelect: @escaping (String) -> Void,
        onPrimaryAction: (() -> Void)? = nil,
        onToggleCollapse: (() -> Void)? = nil
    ) where Header == EmptyView, Footer == EmptyView, Flyout == EmptyView {
        self.init(
            items: items,
            activeKey: activeKey,
            layout: layout,
            collapsed: collapsed,
            primaryAction: primaryAction,
            flyoutOpen: false,
            ariaLabel: ariaLabel,
            accessibilityId: accessibilityId,
            onSelect: onSelect,
            onPrimaryAction: onPrimaryAction,
            onToggleCollapse: onToggleCollapse,
            onCloseFlyout: nil,
            header: { EmptyView() },
            footer: { EmptyView() },
            flyoutContent: { EmptyView() }
        )
    }

    /// Formats a merged VoiceOver label incorporating unread count or dot semantics.
    public static func accessibilitySummary(for item: LindoSideRailItem) -> String {
        if item.badgeCount > 0 {
            return "\(item.label)，\(item.badgeCount) 条未读"
        }
        if item.badgeDot {
            return "\(item.label)，有未读消息"
        }
        return item.label
    }

    private var defaultRailWidth: CGFloat {
        #if os(macOS) && !targetEnvironment(macCatalyst)
        return 76
        #else
        return 72
        #endif
    }

    @ViewBuilder
    private func crimsonUnreadPill(_ count: Int) -> some View {
        Text(LindoBadge.formattedCount(count))
            .font(theme.metaFont(9, weight: .bold).monospacedDigit())
            .foregroundStyle(LindoTokens.onDarkInk)
            .lineLimit(1)
            .padding(.horizontal, 4)
            .frame(minWidth: 15, minHeight: 15)
            .background(theme.palette.semantic.unreadDot, in: Capsule())
    }

    @ViewBuilder
    private func stackedRailItem(_ item: LindoSideRailItem) -> some View {
        let p = theme.palette
        let active = item.key == activeKey
        let iconName = (active ? item.selectedIcon : nil) ?? item.icon
        let fg: Color = active ? p.accent : p.surface.inkSecondary.opacity(0.85)
        let tileRadius: CGFloat = p.isLightweight ? 8 : 11
        let tileFill: Color = active
            ? (p.isLightweight ? p.surface.selectedRowBg : p.accent.opacity(0.09))
            : .clear

        Button(action: {
            guard !item.disabled else { return }
            onSelect(item.key)
        }) {
            ZStack(alignment: .leading) {
                if active {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(p.accent)
                        .frame(width: 3, height: 22)
                        .shadow(
                            color: p.isLightweight ? .clear : p.accent.opacity(0.42),
                            radius: p.isLightweight ? 0 : 4
                        )
                }

                VStack(spacing: 3) {
                    ZStack(alignment: .topTrailing) {
                        LindoIcon(iconName, size: 20, color: fg)
                            .frame(width: 26, height: 22)
                        if item.badgeCount > 0 {
                            crimsonUnreadPill(item.badgeCount)
                                .offset(x: 9, y: -5)
                        } else if item.badgeDot {
                            Circle()
                                .fill(p.accent)
                                .frame(width: 7, height: 7)
                                .offset(x: 3, y: -2)
                        }
                    }

                    Text(item.label)
                        .font(theme.metaFont(10.5, weight: .medium))
                        .foregroundStyle(fg)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(width: 54, height: 46)
                .background(
                    tileFill,
                    in: RoundedRectangle(cornerRadius: tileRadius, style: .continuous)
                )
                .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(item.disabled)
        .opacity(item.disabled ? 0.45 : 1.0)
        .accessibilityLabel(Self.accessibilitySummary(for: item))
        .accessibilityAddTraits(active ? [.isSelected] : [])
        .lindoAccessibilityId(item.key.isEmpty ? nil : "lindo.sideRail.item.\(item.key)")
    }

    @ViewBuilder
    private func sidebarRowItem(_ item: LindoSideRailItem) -> some View {
        let p = theme.palette
        let active = item.key == activeKey
        let iconName = (active ? item.selectedIcon : nil) ?? item.icon
        let fg = active ? p.activeChipFg : p.surface.inkSecondary
        let r = p.radius(.xs)

        Button(action: {
            guard !item.disabled else { return }
            onSelect(item.key)
        }) {
            HStack(spacing: 10) {
                ZStack(alignment: .topTrailing) {
                    LindoIcon(iconName, size: 19, color: fg)
                        .padding(2)
                    if collapsed {
                        if item.badgeCount > 0 {
                            crimsonUnreadPill(item.badgeCount)
                                .offset(x: 8, y: -6)
                        } else if item.badgeDot {
                            Circle()
                                .fill(p.accent)
                                .frame(width: 7, height: 7)
                                .offset(x: 3, y: -2)
                        }
                    }
                }

                if !collapsed {
                    Text(item.label)
                        .font(theme.chromeFont(13.5, weight: active ? .semibold : .regular))
                        .foregroundStyle(fg)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if item.badgeCount > 0 {
                        crimsonUnreadPill(item.badgeCount)
                    } else if item.badgeDot {
                        Circle()
                            .fill(p.accent)
                            .frame(width: 7, height: 7)
                    }
                }
            }
            .frame(
                minWidth: LindoTokens.mobileMinHitTarget,
                maxWidth: collapsed ? LindoTokens.mobileMinHitTarget : .infinity,
                minHeight: LindoTokens.mobileMinHitTarget
            )
            .padding(.horizontal, collapsed ? 0 : 10)
            .background(
                active ? p.activeChipBg : .clear,
                in: RoundedRectangle(cornerRadius: r, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(item.disabled)
        .opacity(item.disabled ? 0.45 : 1.0)
        .accessibilityLabel(Self.accessibilitySummary(for: item))
        .accessibilityAddTraits(active ? [.isSelected] : [])
        .lindoAccessibilityId(item.key.isEmpty ? nil : "lindo.sideRail.item.\(item.key)")
    }

    @ViewBuilder
    private func primaryActionButton(_ action: LindoSideRailPrimaryAction, isRail: Bool) -> some View {
        let p = theme.palette
        Button(action: { onPrimaryAction?() }) {
            if isRail || collapsed {
                VStack(spacing: 4) {
                    ZStack {
                        Circle()
                            .fill(p.surface.tonalPill)
                            .frame(width: 36, height: 36)
                            .overlay {
                                Circle().stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                            }
                        LindoIcon(action.iconName, size: 18, color: p.accent)
                    }
                    Text(action.label)
                        .font(theme.metaFont(10.5, weight: .medium))
                        .foregroundStyle(p.surface.inkSecondary)
                        .lineLimit(1)
                }
                .frame(minWidth: 54, minHeight: LindoTokens.mobileMinHitTarget)
                .contentShape(Rectangle())
            } else {
                HStack(spacing: 8) {
                    LindoIcon(action.iconName, size: 17, color: p.accent)
                    Text(action.label)
                        .font(theme.chromeFont(13.5, weight: .semibold))
                        .foregroundStyle(p.accent)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, minHeight: LindoTokens.mobileMinHitTarget)
                .padding(.horizontal, 10)
                .background(
                    p.surface.tonalPill,
                    in: RoundedRectangle(cornerRadius: p.radius(.xs), style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: p.radius(.xs), style: .continuous)
                        .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                }
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(action.label)
        .lindoAccessibilityId(action.accessibilityId ?? "lindo.sideRail.primaryAction")
    }

    public var body: some View {
        let p = theme.palette
        let isRailMode = layout == .rail
        let railWidth: CGFloat = isRailMode ? defaultRailWidth : (collapsed ? 64 : 188)

        HStack(spacing: 0) {
            VStack(alignment: (isRailMode || collapsed) ? .center : .leading, spacing: 6) {
                if hasHeader {
                    header
                        .padding(.horizontal, isRailMode ? 6 : 8)
                        .padding(.top, 10)
                }

                if !isRailMode, let onToggleCollapse {
                    HStack {
                        if !collapsed { Spacer(minLength: 0) }
                        LindoIconButton(
                            iconName: collapsed ? "PanelLeftOpen" : "PanelLeftClose",
                            label: collapsed ? "展开侧栏" : "收起侧栏",
                            size: .sm,
                            action: onToggleCollapse
                        )
                    }
                    .padding(.horizontal, 6)
                }

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: isRailMode ? 4 : 4) {
                        ForEach(items) { item in
                            if isRailMode {
                                stackedRailItem(item)
                            } else {
                                sidebarRowItem(item)
                            }
                        }

                        if let primaryAction {
                            primaryActionButton(primaryAction, isRail: isRailMode)
                                .padding(.top, 6)
                        }
                    }
                    .padding(.horizontal, isRailMode ? 0 : 8)
                    .padding(.vertical, 4)
                }

                Spacer(minLength: 0)

                if hasFooter {
                    if isRailMode {
                        Rectangle()
                            .fill(p.surface.hairline)
                            .frame(width: 20, height: LindoTokens.hairlineWidth)
                            .padding(.vertical, 4)
                    } else {
                        LindoDivider(soft: true)
                    }
                    footer
                        .padding(.horizontal, isRailMode ? 6 : 8)
                        .padding(.bottom, 10)
                }
            }
            .frame(width: railWidth)
            .frame(maxHeight: .infinity)
            .background(p.surface.navBarSurface)

            LindoDivider(vertical: true)

            if flyoutOpen && hasFlyout {
                VStack(alignment: .leading, spacing: 0) {
                    if let onCloseFlyout {
                        HStack {
                            Spacer(minLength: 0)
                            LindoIconButton(iconName: "Close", label: "关闭侧栏浮层", size: .sm, action: onCloseFlyout)
                        }
                        .padding(.horizontal, 6)
                        LindoDivider(soft: true)
                    }
                    flyoutContent
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .frame(minWidth: 220, maxWidth: 320)
                .frame(maxHeight: .infinity)
                .background(p.surface.elevatedSurface)
                .overlay(alignment: .trailing) {
                    LindoDivider(vertical: true)
                }
                .lindoEscapeDismiss(
                    active: flyoutOpen && hasFlyout && onCloseFlyout != nil,
                    enabled: true,
                    onDismiss: { onCloseFlyout?() }
                )
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ariaLabel)
        .lindoAccessibilityId(accessibilityId)
    }
}
