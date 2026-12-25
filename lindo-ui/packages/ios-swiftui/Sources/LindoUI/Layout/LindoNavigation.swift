// Lindo UI iOS / macOS SwiftUI — L3 Navigation: LindoTabs, LindoSplitPane, LindoFloatingGlassBar (1:1 parity with Android Compose)
import SwiftUI

/// Visual style for badge counts inside `LindoTabs`.
public enum LindoTabBadgeStyle: String, Sendable, Equatable, Hashable, CaseIterable {
    case text
    case pill
}

/// Tab descriptor for `LindoTabs`.
public struct LindoTabItem<Value: Hashable & Sendable>: Identifiable, Sendable, Equatable {
    public let value: Value
    public let label: String
    public let iconName: String?
    public let badge: String?
    public let iconOnly: Bool
    public let accessibilityLabel: String?
    public let enabled: Bool
    public var id: Value { value }

    public init(
        value: Value,
        label: String,
        iconName: String? = nil,
        badge: String? = nil,
        iconOnly: Bool = false,
        accessibilityLabel: String? = nil,
        enabled: Bool = true
    ) {
        self.value = value
        self.label = label
        self.iconName = iconName
        self.badge = badge
        self.iconOnly = iconOnly
        self.accessibilityLabel = accessibilityLabel
        self.enabled = enabled
    }
}

/// LD-TABS: Editorial underline channel tabs with optional leading/trailing slots, stable badge width,
/// pill badges, icon-only/custom tab slots, overflow edge fade & hairline bottom divider.
public struct LindoTabs<Value: Hashable & Sendable, Leading: View, Trailing: View, TabContent: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let items: [LindoTabItem<Value>]
    @Binding public var selected: Value
    public let showDivider: Bool
    public let badgeStyle: LindoTabBadgeStyle
    public let reserveBadgeWidth: Bool
    public let showOverflowFade: Bool
    public let iconOnly: Bool
    public let ariaLabel: String
    public let accessibilityId: String?
    public let onSelect: ((Value) -> Void)?
    private let hasLeading: Bool
    private let hasTrailing: Bool
    private let hasTabContent: Bool
    private let leading: Leading
    private let trailing: Trailing
    private let tabContent: ((LindoTabItem<Value>, Bool) -> TabContent)?

    /// Creates tabs with leading, trailing, and custom per-tab content slots.
    public init(
        items: [LindoTabItem<Value>],
        selected: Binding<Value>,
        showDivider: Bool = true,
        badgeStyle: LindoTabBadgeStyle = .text,
        reserveBadgeWidth: Bool = false,
        showOverflowFade: Bool = true,
        iconOnly: Bool = false,
        ariaLabel: String = "频道切换",
        accessibilityId: String? = nil,
        onSelect: ((Value) -> Void)? = nil,
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder tabContent: @escaping (LindoTabItem<Value>, Bool) -> TabContent
    ) {
        self.items = items
        self._selected = selected
        self.showDivider = showDivider
        self.badgeStyle = badgeStyle
        self.reserveBadgeWidth = reserveBadgeWidth
        self.showOverflowFade = showOverflowFade
        self.iconOnly = iconOnly
        self.ariaLabel = ariaLabel
        self.accessibilityId = accessibilityId
        self.onSelect = onSelect
        self.hasLeading = Leading.self != EmptyView.self
        self.hasTrailing = Trailing.self != EmptyView.self
        self.hasTabContent = TabContent.self != EmptyView.self
        self.leading = leading()
        self.trailing = trailing()
        self.tabContent = tabContent
    }

    /// Creates tabs with a leading slot and a trailing slot.
    public init(
        items: [LindoTabItem<Value>],
        selected: Binding<Value>,
        showDivider: Bool = true,
        badgeStyle: LindoTabBadgeStyle = .text,
        reserveBadgeWidth: Bool = false,
        showOverflowFade: Bool = true,
        iconOnly: Bool = false,
        ariaLabel: String = "频道切换",
        accessibilityId: String? = nil,
        onSelect: ((Value) -> Void)? = nil,
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder trailing: () -> Trailing
    ) where TabContent == EmptyView {
        self.items = items
        self._selected = selected
        self.showDivider = showDivider
        self.badgeStyle = badgeStyle
        self.reserveBadgeWidth = reserveBadgeWidth
        self.showOverflowFade = showOverflowFade
        self.iconOnly = iconOnly
        self.ariaLabel = ariaLabel
        self.accessibilityId = accessibilityId
        self.onSelect = onSelect
        self.hasLeading = Leading.self != EmptyView.self
        self.hasTrailing = Trailing.self != EmptyView.self
        self.hasTabContent = false
        self.leading = leading()
        self.trailing = trailing()
        self.tabContent = nil
    }

    /// Creates tabs with a trailing slot.
    public init(
        items: [LindoTabItem<Value>],
        selected: Binding<Value>,
        showDivider: Bool = true,
        badgeStyle: LindoTabBadgeStyle = .text,
        reserveBadgeWidth: Bool = false,
        showOverflowFade: Bool = true,
        iconOnly: Bool = false,
        ariaLabel: String = "频道切换",
        accessibilityId: String? = nil,
        onSelect: ((Value) -> Void)? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) where Leading == EmptyView, TabContent == EmptyView {
        self.init(
            items: items,
            selected: selected,
            showDivider: showDivider,
            badgeStyle: badgeStyle,
            reserveBadgeWidth: reserveBadgeWidth,
            showOverflowFade: showOverflowFade,
            iconOnly: iconOnly,
            ariaLabel: ariaLabel,
            accessibilityId: accessibilityId,
            onSelect: onSelect,
            leading: { EmptyView() },
            trailing: trailing
        )
    }

    /// Creates standard tabs without extra slots.
    public init(
        items: [LindoTabItem<Value>],
        selected: Binding<Value>,
        showDivider: Bool = true,
        badgeStyle: LindoTabBadgeStyle = .text,
        reserveBadgeWidth: Bool = false,
        showOverflowFade: Bool = true,
        iconOnly: Bool = false,
        ariaLabel: String = "频道切换",
        accessibilityId: String? = nil,
        onSelect: ((Value) -> Void)? = nil
    ) where Leading == EmptyView, Trailing == EmptyView, TabContent == EmptyView {
        self.init(
            items: items,
            selected: selected,
            showDivider: showDivider,
            badgeStyle: badgeStyle,
            reserveBadgeWidth: reserveBadgeWidth,
            showOverflowFade: showOverflowFade,
            iconOnly: iconOnly,
            ariaLabel: ariaLabel,
            accessibilityId: accessibilityId,
            onSelect: onSelect,
            leading: { EmptyView() },
            trailing: { EmptyView() }
        )
    }

    @ViewBuilder
    private func badgeView(badge: String?, active: Bool) -> some View {
        let p = theme.palette
        if let badge, !badge.isEmpty {
            Group {
                if badgeStyle == .pill {
                    LindoBadge(tone: active ? .accent : .neutral, text: badge)
                } else {
                    Text(badge)
                        .font(theme.metaFont(11.5).monospacedDigit())
                        .foregroundStyle(active ? p.accent : p.surface.inkTertiary)
                }
            }
            .frame(minWidth: reserveBadgeWidth ? 22 : nil, alignment: .leading)
        } else if reserveBadgeWidth {
            Color.clear
                .frame(width: 22, height: 1)
                .accessibilityHidden(true)
        }
    }

    public var body: some View {
        let p = theme.palette
        let scrollContent = ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(items) { item in
                    let active = item.value == selected
                    let renderIconOnly = iconOnly || item.iconOnly
                    Button(action: {
                        guard item.enabled else { return }
                        selected = item.value
                        onSelect?(item.value)
                    }) {
                        VStack(spacing: 0) {
                            if hasTabContent, let tabContent {
                                tabContent(item, active)
                                    .padding(.top, 10)
                                    .padding(.bottom, 8)
                            } else {
                                HStack(spacing: 5) {
                                    if let iconName = item.iconName {
                                        LindoIcon(iconName, size: renderIconOnly ? 16 : 14, color: active ? p.surface.inkPrimary : p.surface.inkSecondary)
                                    }
                                    if !renderIconOnly {
                                        Text(item.label)
                                            .font(theme.chromeFont(14, weight: active ? .semibold : .regular))
                                            .foregroundStyle(active ? p.surface.inkPrimary : p.surface.inkSecondary)
                                            .lineLimit(1)
                                    }
                                    badgeView(badge: item.badge, active: active)
                                }
                                .padding(.top, 10)
                                .padding(.bottom, 8)
                            }

                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(active ? p.accent : .clear)
                                .frame(width: 20, height: 2)
                        }
                        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                        .padding(.horizontal, renderIconOnly ? 6 : 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!item.enabled)
                    .opacity(item.enabled ? 1.0 : 0.45)
                    .accessibilityLabel(item.accessibilityLabel ?? item.label)
                    .accessibilityAddTraits(active ? [.isSelected] : [])
                }
            }
        }

        VStack(spacing: 0) {
            HStack(spacing: 4) {
                if hasLeading { leading }
                Group {
                    if showOverflowFade {
                        scrollContent.mask {
                            LinearGradient(
                                stops: [
                                    .init(color: p.surface.inkPrimary, location: 0),
                                    .init(color: p.surface.inkPrimary, location: 0.92),
                                    .init(color: .clear, location: 1.0),
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        }
                    } else {
                        scrollContent
                    }
                }
                if hasTrailing { trailing }
            }
            .padding(.horizontal, 12)

            if showDivider {
                LindoDivider(soft: true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ariaLabel)
        .lindoAccessibilityId(accessibilityId)
    }
}

/// LD-SPLIT: Responsive master-detail split pane for iPad / macOS wide viewports with optional
/// draggable resize sash (`28pt` hit target + double-tap reset) and collapsible rail/list panes.
public struct LindoSplitPane<Rail: View, ListPane: View, Detail: View>: View {
    @Environment(\.lindoTheme) private var theme
    @State private var currentListWidth: CGFloat
    @State private var dragStartWidth: CGFloat? = nil

    public let listWidth: CGFloat
    public let resizable: Bool
    public let minListWidth: CGFloat
    public let maxListWidth: CGFloat
    public let defaultListWidth: CGFloat
    public let onListWidthChange: ((CGFloat) -> Void)?
    public let railCollapsed: Bool
    public let onRailCollapsedChange: ((Bool) -> Void)?
    public let listCollapsed: Bool
    public let onListCollapsedChange: ((Bool) -> Void)?
    public let accessibilityId: String?

    private let hasRail: Bool
    private let hasDetail: Bool
    private let rail: Rail
    private let list: ListPane
    private let detail: Detail

    /// Creates a three-pane split view (`rail` + `list` + `detail`).
    public init(
        listWidth: CGFloat = 340,
        resizable: Bool = false,
        minListWidth: CGFloat = 260,
        maxListWidth: CGFloat = 520,
        defaultListWidth: CGFloat = 340,
        onListWidthChange: ((CGFloat) -> Void)? = nil,
        railCollapsed: Bool = false,
        onRailCollapsedChange: ((Bool) -> Void)? = nil,
        listCollapsed: Bool = false,
        onListCollapsedChange: ((Bool) -> Void)? = nil,
        accessibilityId: String? = nil,
        @ViewBuilder rail: () -> Rail,
        @ViewBuilder list: () -> ListPane,
        @ViewBuilder detail: () -> Detail
    ) {
        self.listWidth = listWidth
        self.resizable = resizable
        self.minListWidth = minListWidth
        self.maxListWidth = max(minListWidth, maxListWidth)
        self.defaultListWidth = defaultListWidth
        self.onListWidthChange = onListWidthChange
        self.railCollapsed = railCollapsed
        self.onRailCollapsedChange = onRailCollapsedChange
        self.listCollapsed = listCollapsed
        self.onListCollapsedChange = onListCollapsedChange
        self.accessibilityId = accessibilityId
        self._currentListWidth = State(initialValue: min(max(listWidth, minListWidth), max(minListWidth, maxListWidth)))
        self.hasRail = Rail.self != EmptyView.self
        self.hasDetail = Detail.self != EmptyView.self
        self.rail = rail()
        self.list = list()
        self.detail = detail()
    }

    /// Creates a two-pane split view (`list` + `detail`).
    public init(
        listWidth: CGFloat = 340,
        resizable: Bool = false,
        minListWidth: CGFloat = 260,
        maxListWidth: CGFloat = 520,
        defaultListWidth: CGFloat = 340,
        onListWidthChange: ((CGFloat) -> Void)? = nil,
        listCollapsed: Bool = false,
        onListCollapsedChange: ((Bool) -> Void)? = nil,
        accessibilityId: String? = nil,
        @ViewBuilder list: () -> ListPane,
        @ViewBuilder detail: () -> Detail
    ) where Rail == EmptyView {
        self.init(
            listWidth: listWidth,
            resizable: resizable,
            minListWidth: minListWidth,
            maxListWidth: maxListWidth,
            defaultListWidth: defaultListWidth,
            onListWidthChange: onListWidthChange,
            railCollapsed: false,
            onRailCollapsedChange: nil,
            listCollapsed: listCollapsed,
            onListCollapsedChange: onListCollapsedChange,
            accessibilityId: accessibilityId,
            rail: { EmptyView() },
            list: list,
            detail: detail
        )
    }

    private func clampedWidth(_ raw: CGFloat) -> CGFloat {
        min(maxListWidth, max(minListWidth, raw))
    }

    public var body: some View {
        let p = theme.palette
        let effectiveWidth = resizable ? currentListWidth : listWidth

        HStack(spacing: 0) {
            if hasRail && !railCollapsed {
                rail
                    .frame(maxHeight: .infinity)
                    .background(p.surface.navBarSurface)
                LindoDivider(vertical: true)
            }

            if !listCollapsed {
                list
                    .frame(width: hasDetail ? effectiveWidth : nil)
                    .frame(maxWidth: hasDetail ? effectiveWidth : .infinity, maxHeight: .infinity)
                    .background(p.surface.feedSurface)
            }

            if hasDetail {
                if !listCollapsed {
                    if resizable {
                        ZStack {
                            LindoDivider(vertical: true)
                        }
                        .frame(width: 28)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .padding(.horizontal, -13.75)
                        .gesture(
                            DragGesture(minimumDistance: 4)
                                .onChanged { value in
                                    let base = dragStartWidth ?? currentListWidth
                                    if dragStartWidth == nil {
                                        dragStartWidth = base
                                    }
                                    let next = clampedWidth(base + value.translation.width)
                                    currentListWidth = next
                                    onListWidthChange?(next)
                                }
                                .onEnded { _ in
                                    dragStartWidth = nil
                                }
                        )
                        .highPriorityGesture(
                            TapGesture(count: 2).onEnded {
                                let reset = clampedWidth(defaultListWidth)
                                currentListWidth = reset
                                onListWidthChange?(reset)
                            }
                        )
                        .accessibilityLabel("调整列表栏宽度")
                    } else {
                        LindoDivider(vertical: true)
                    }
                }
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(p.surface.canvas)
            }
        }
        .background(p.surface.canvas)
        .lindoAccessibilityId(accessibilityId)
        .onChange(of: listWidth) { next in
            currentListWidth = clampedWidth(next)
        }
    }
}

/// LD-GLASS-BAR: STRICT GLASS ALLOWLIST SOLE CARRIER.
/// Only for floating mobile bottom navigation, floating reader quick-nav pill, or floating refresh/scroll-top ball.
/// Automatically renders solid `elevatedSurface` (`0` radius when lightweight) or when `reduceMotion = true`.
public struct LindoFloatingGlassBar<Content: View>: View {
    @Environment(\.lindoTheme) private var theme
    public let compactPadding: Bool
    private let content: Content

    /// Creates a floating glass container. Pass `compactPadding: true` for crisp `44×44` circular FABs
    /// or tightly packed 3-segment jump pills.
    public init(compactPadding: Bool = false, @ViewBuilder content: () -> Content) {
        self.compactPadding = compactPadding
        self.content = content()
    }

    public var body: some View {
        let p = theme.palette
        let solid = p.isLightweight || theme.reduceMotion
        let shape = RoundedRectangle(cornerRadius: p.radius(.pill), style: .continuous)

        HStack(spacing: compactPadding ? 0 : 4) {
            content
        }
        .padding(.horizontal, compactPadding ? 0 : 8)
        .padding(.vertical, compactPadding ? 0 : 4)
        .background {
            if solid {
                shape.fill(p.surface.elevatedSurface)
            } else {
                shape
                    .fill(.ultraThinMaterial)
                    .overlay(shape.fill(p.surface.elevatedSurface.opacity(0.68)))
            }
        }
        .overlay {
            shape.stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
        }
    }
}
