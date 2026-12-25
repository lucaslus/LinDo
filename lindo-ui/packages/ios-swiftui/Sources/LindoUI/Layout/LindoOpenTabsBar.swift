// Lindo UI iOS / macOS SwiftUI — L3 Layout: LindoOpenTabsBar (1:1 parity with Android Compose)
import SwiftUI

/// Tab descriptor rendered inside `LindoOpenTabsBar`.
public struct LindoOpenTabItem: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let title: String
    public let subtitle: String?
    public let icon: String?
    public let unread: Bool
    public let pinned: Bool
    public let closable: Bool

    /// Creates an open tab descriptor (`closable` defaults to `!pinned`).
    public init(
        id: String,
        title: String,
        subtitle: String? = nil,
        icon: String? = nil,
        unread: Bool = false,
        pinned: Bool = false,
        closable: Bool? = nil
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.unread = unread
        self.pinned = pinned
        self.closable = closable ?? !pinned
    }
}

/// LD-OPEN-TABS: Multi-tab workspace bar with horizontal overflow navigation, unread indicator,
/// pinned protection, strict sibling select/close `>= 44×44pt` buttons (zero nested buttons),
/// optional `Cmd+W` active-tab close shortcut, and generic zero-`AnyView` trailing slot.
public struct LindoOpenTabsBar<Trailing: View>: View {
    @Environment(\.lindoTheme) private var theme
    @Environment(\.lindoEscapeStack) private var escapeStack

    public let items: [LindoOpenTabItem]
    public let activeId: String
    public let closeAllLabel: String
    public let enableShortcutClose: Bool
    public let draggableRegion: Bool
    public let ariaLabel: String
    public let accessibilityId: String?
    public let onSelect: (String) -> Void
    public let onClose: ((String) -> Void)?
    public let onCloseAll: (() -> Void)?
    private let hasTrailing: Bool
    private let trailing: Trailing

    /// Creates an open tabs bar with a custom trailing slot.
    public init(
        items: [LindoOpenTabItem],
        activeId: String,
        closeAllLabel: String = "全部关闭",
        enableShortcutClose: Bool = true,
        draggableRegion: Bool = false,
        ariaLabel: String = "已打开标签页",
        accessibilityId: String? = nil,
        onSelect: @escaping (String) -> Void,
        onClose: ((String) -> Void)? = nil,
        onCloseAll: (() -> Void)? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.items = items
        self.activeId = activeId
        self.closeAllLabel = closeAllLabel
        self.enableShortcutClose = enableShortcutClose
        self.draggableRegion = draggableRegion
        self.ariaLabel = ariaLabel
        self.accessibilityId = accessibilityId
        self.onSelect = onSelect
        self.onClose = onClose
        self.onCloseAll = onCloseAll
        self.hasTrailing = Trailing.self != EmptyView.self
        self.trailing = trailing()
    }

    /// Creates an open tabs bar without a trailing slot.
    public init(
        items: [LindoOpenTabItem],
        activeId: String,
        closeAllLabel: String = "全部关闭",
        enableShortcutClose: Bool = true,
        draggableRegion: Bool = false,
        ariaLabel: String = "已打开标签页",
        accessibilityId: String? = nil,
        onSelect: @escaping (String) -> Void,
        onClose: ((String) -> Void)? = nil,
        onCloseAll: (() -> Void)? = nil
    ) where Trailing == EmptyView {
        self.init(
            items: items,
            activeId: activeId,
            closeAllLabel: closeAllLabel,
            enableShortcutClose: enableShortcutClose,
            draggableRegion: draggableRegion,
            ariaLabel: ariaLabel,
            accessibilityId: accessibilityId,
            onSelect: onSelect,
            onClose: onClose,
            onCloseAll: onCloseAll,
            trailing: { EmptyView() }
        )
    }

    private var activeTabIndex: Int? {
        items.firstIndex(where: { $0.id == activeId })
    }

    private var activeClosableTab: LindoOpenTabItem? {
        items.first(where: { $0.id == activeId && $0.closable })
    }

    public var body: some View {
        let p = theme.palette
        let pillRadius = p.radius(.pill)
        let tabShape = RoundedRectangle(cornerRadius: pillRadius, style: .continuous)
        let hasClosableTabs = items.contains(where: { $0.closable })

        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                HStack(spacing: 4) {
                    if items.count > 3 {
                        LindoIconButton(iconName: "ChevronLeft", label: "向左滚动标签页", size: .sm) {
                            let idx = max(0, (activeTabIndex ?? 0) - 1)
                            if items.indices.contains(idx) {
                                withAnimation(theme.reduceMotion ? nil : .easeOut(duration: LindoTokens.motionFastSeconds)) {
                                    proxy.scrollTo(items[idx].id, anchor: .leading)
                                }
                            }
                        }
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(items) { item in
                                let active = item.id == activeId
                                let showClose = item.closable && onClose != nil
                                let spokenTitle = item.unread ? "\(item.title)，有未读更新" : item.title
                                let tabBg: Color = active
                                    ? (p.isLightweight ? p.surface.selectedRowBg : p.accent.opacity(0.11))
                                    : p.surface.subtleSurface
                                let tabBorder: Color = active ? p.accent.opacity(0.55) : p.surface.hairline

                                HStack(spacing: 0) {
                                    Button(action: { onSelect(item.id) }) {
                                        HStack(spacing: 6) {
                                            if item.pinned {
                                                LindoIcon("PinFilled", size: 12, color: active ? p.accent : p.surface.inkTertiary)
                                            } else if let icon = item.icon, !icon.isEmpty {
                                                LindoIcon(icon, size: 13, color: active ? p.accent : p.surface.inkSecondary)
                                            }
                                            VStack(alignment: .leading, spacing: 0) {
                                                Text(item.title)
                                                    .font(theme.metaFont(12.5, weight: active ? .semibold : .regular))
                                                    .foregroundStyle(active ? p.accent : p.surface.inkSecondary)
                                                    .lineLimit(1)
                                                if let subtitle = item.subtitle, !subtitle.isEmpty {
                                                    Text(subtitle)
                                                        .font(theme.metaFont(11.5))
                                                        .foregroundStyle(p.surface.inkTertiary)
                                                        .lineLimit(1)
                                                }
                                            }
                                            if item.unread {
                                                LindoBadge(kind: .dot, tone: .accent)
                                            }
                                        }
                                        .padding(.leading, 12)
                                        .padding(.trailing, showClose ? 4 : 12)
                                        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(spokenTitle)
                                    .accessibilityAddTraits(active ? [.isSelected] : [])

                                    if showClose, let onClose {
                                        Button(action: { onClose(item.id) }) {
                                            LindoIcon("Close", size: 11, color: p.surface.inkTertiary, accessibilityLabel: "关闭标签 \(item.title)")
                                                .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .frame(maxWidth: 220)
                                .background {
                                    tabShape
                                        .fill(tabBg)
                                        .padding(.vertical, 5)
                                }
                                .overlay {
                                    tabShape
                                        .stroke(tabBorder, lineWidth: active ? 0.75 : LindoTokens.hairlineWidth)
                                        .padding(.vertical, 5)
                                }
                                .id(item.id)
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    if items.count > 3 {
                        LindoIconButton(iconName: "ChevronRight", label: "向右滚动标签页", size: .sm) {
                            let idx = min(items.count - 1, (activeTabIndex ?? 0) + 1)
                            if items.indices.contains(idx) {
                                withAnimation(theme.reduceMotion ? nil : .easeOut(duration: LindoTokens.motionFastSeconds)) {
                                    proxy.scrollTo(items[idx].id, anchor: .trailing)
                                }
                            }
                        }
                    }

                    if hasClosableTabs, let onCloseAll {
                        Button(action: onCloseAll) {
                            Text(closeAllLabel)
                                .font(theme.metaFont(12, weight: .medium))
                                .foregroundStyle(p.surface.inkSecondary)
                                .lineLimit(1)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(p.surface.subtleSurface, in: tabShape)
                                .overlay {
                                    tabShape.stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                                }
                                .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(closeAllLabel)
                    }

                    if hasTrailing {
                        trailing
                    }
                }
                .padding(.horizontal, 8)
                .onChange(of: activeId) { next in
                    withAnimation(theme.reduceMotion ? nil : .easeOut(duration: LindoTokens.motionFastSeconds)) {
                        proxy.scrollTo(next, anchor: .center)
                    }
                }
            }

            LindoDivider(soft: true)
        }
        .background(p.surface.navBarSurface)
        .overlay {
            LindoEscapeStackObserver(stack: escapeStack) { observedStack in
                if enableShortcutClose && observedStack.topToken == nil, let tab = activeClosableTab, let onClose {
                    Button(action: { onClose(tab.id) }) { EmptyView() }
                        .keyboardShortcut("w", modifiers: .command)
                        .frame(width: 0, height: 0)
                        .opacity(0.001)
                        .accessibilityHidden(true)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ariaLabel)
        .lindoAccessibilityId(accessibilityId)
    }
}
