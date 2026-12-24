// Lindo UI iOS / macOS SwiftUI — L3 Navigation: LindoTabs, LindoSplitPane, LindoFloatingGlassBar (1:1 parity with Android Compose)
import SwiftUI

public struct LindoTabItem<Value: Hashable & Sendable>: Identifiable, Sendable {
    public let value: Value
    public let label: String
    public let iconName: String?
    public let badge: String?
    public let enabled: Bool
    public var id: Value { value }

    public init(value: Value, label: String, iconName: String? = nil, badge: String? = nil, enabled: Bool = true) {
        self.value = value
        self.label = label
        self.iconName = iconName
        self.badge = badge
        self.enabled = enabled
    }
}

/// LD-TABS: Editorial underline channel tabs with smooth horizontal scroll & hairline bottom divider.
public struct LindoTabs<Value: Hashable & Sendable, Trailing: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let items: [LindoTabItem<Value>]
    @Binding public var selected: Value
    public let showDivider: Bool
    public let onSelect: ((Value) -> Void)?
    private let hasTrailing: Bool
    private let trailing: Trailing

    public init(
        items: [LindoTabItem<Value>],
        selected: Binding<Value>,
        showDivider: Bool = true,
        onSelect: ((Value) -> Void)? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.items = items
        self._selected = selected
        self.showDivider = showDivider
        self.onSelect = onSelect
        self.hasTrailing = Trailing.self != EmptyView.self
        self.trailing = trailing()
    }

    public init(
        items: [LindoTabItem<Value>],
        selected: Binding<Value>,
        showDivider: Bool = true,
        onSelect: ((Value) -> Void)? = nil
    ) where Trailing == EmptyView {
        self.init(items: items, selected: selected, showDivider: showDivider, onSelect: onSelect, trailing: { EmptyView() })
    }

    public var body: some View {
        let p = theme.palette
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(items) { item in
                            let active = item.value == selected
                            Button(action: {
                                guard item.enabled else { return }
                                selected = item.value
                                onSelect?(item.value)
                            }) {
                                VStack(spacing: 0) {
                                    HStack(spacing: 5) {
                                        if let iconName = item.iconName {
                                            LindoIcon(iconName, size: 14, color: active ? p.surface.inkPrimary : p.surface.inkSecondary)
                                        }
                                        Text(item.label)
                                            .font(theme.chromeFont(14, weight: active ? .semibold : .regular))
                                            .foregroundStyle(active ? p.surface.inkPrimary : p.surface.inkSecondary)
                                            .lineLimit(1)
                                        if let badge = item.badge, !badge.isEmpty {
                                            Text(badge)
                                                .font(theme.metaFont(11.5))
                                                .foregroundStyle(active ? p.accent : p.surface.inkTertiary)
                                        }
                                    }
                                    .padding(.top, 10)
                                    .padding(.bottom, 8)

                                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                                        .fill(active ? p.accent : .clear)
                                        .frame(width: 20, height: 2)
                                }
                                .frame(minHeight: LindoTokens.mobileMinHitTarget)
                                .padding(.horizontal, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(!item.enabled)
                            .opacity(item.enabled ? 1.0 : 0.45)
                        }
                    }
                }
                if hasTrailing { trailing }
            }
            .padding(.horizontal, 12)

            if showDivider {
                LindoDivider(soft: true)
            }
        }
    }
}

/// LD-SPLIT: Responsive master-detail split pane for iPad / macOS wide viewports.
public struct LindoSplitPane<Rail: View, ListPane: View, Detail: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let listWidth: CGFloat
    private let hasRail: Bool
    private let hasDetail: Bool
    private let rail: Rail
    private let list: ListPane
    private let detail: Detail

    public init(
        listWidth: CGFloat = 340,
        @ViewBuilder rail: () -> Rail,
        @ViewBuilder list: () -> ListPane,
        @ViewBuilder detail: () -> Detail
    ) {
        self.listWidth = listWidth
        self.hasRail = Rail.self != EmptyView.self
        self.hasDetail = Detail.self != EmptyView.self
        self.rail = rail()
        self.list = list()
        self.detail = detail()
    }

    public init(
        listWidth: CGFloat = 340,
        @ViewBuilder list: () -> ListPane,
        @ViewBuilder detail: () -> Detail
    ) where Rail == EmptyView {
        self.init(listWidth: listWidth, rail: { EmptyView() }, list: list, detail: detail)
    }

    public var body: some View {
        let p = theme.palette
        HStack(spacing: 0) {
            if hasRail {
                rail
                    .frame(maxHeight: .infinity)
                    .background(p.surface.navBarSurface)
                LindoDivider(vertical: true)
            }

            list
                .frame(width: hasDetail ? listWidth : nil)
                .frame(maxWidth: hasDetail ? listWidth : .infinity, maxHeight: .infinity)
                .background(p.surface.feedSurface)

            if hasDetail {
                LindoDivider(vertical: true)
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(p.surface.canvas)
            }
        }
        .background(p.surface.canvas)
    }
}

/// LD-GLASS-BAR: STRICT GLASS ALLOWLIST SOLE CARRIER.
/// Only for floating mobile bottom navigation, floating reader quick-nav pill, or floating refresh/scroll-top ball.
/// Automatically renders solid `elevatedSurface` in lightweight mode or when `reduceMotion = true`.
public struct LindoFloatingGlassBar<Content: View>: View {
    @Environment(\.lindoTheme) private var theme
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        let p = theme.palette
        let solid = p.isLightweight || theme.reduceMotion

        HStack(spacing: 4) {
            content
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background {
            if solid {
                Capsule().fill(p.surface.elevatedSurface)
            } else {
                Capsule()
                    .fill(.ultraThinMaterial)
                    .overlay(Capsule().fill(p.surface.elevatedSurface.opacity(0.68)))
            }
        }
        .overlay {
            Capsule().stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
        }
    }
}
