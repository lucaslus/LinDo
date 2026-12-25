// Lindo UI iOS / macOS SwiftUI — L3 Layout: LindoBottomNavBar (1:1 parity with Android Compose)
import SwiftUI

/// Destination descriptor for `LindoBottomNavBar` (maximum 5 destinations).
public struct LindoBottomNavItem: Identifiable, Sendable, Equatable, Hashable {
    public let key: String
    public let label: String
    public let icon: String
    public let selectedIcon: String?
    public let badgeCount: Int
    public let badgeDot: Bool
    public let disabled: Bool
    public var id: String { key }

    /// Creates a bottom navigation destination item.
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
        self.badgeCount = badgeCount
        self.badgeDot = badgeDot
        self.disabled = disabled
    }
}

/// Optional center action descriptor (e.g. compose `+`) rendered between primary bottom nav items.
public struct LindoBottomNavCenterAction {
    public let label: String
    public let icon: String
    public let onAction: () -> Void

    /// Creates a center navigation bar action descriptor.
    public init(
        label: String,
        icon: String = "Plus",
        onAction: @escaping () -> Void
    ) {
        self.label = label
        self.icon = icon
        self.onAction = onAction
    }
}

/// LD-BOTTOM-NAV: Unified mobile bottom navigation bar (`<= 5` destinations, optional center action,
/// dot/count badges, and automatic flat fallback in lightweight mode).
///
/// HARD REDLINE #6: Composes `LindoFloatingGlassBar` directly and NEVER applies raw SwiftUI glass materials.
public struct LindoBottomNavBar: View {
    @Environment(\.lindoTheme) private var theme
    @Namespace private var activeIndicatorNamespace

    public let items: [LindoBottomNavItem]
    public let activeKey: String
    public let centerAction: LindoBottomNavCenterAction?
    public let lightweightFlat: Bool
    public let ariaLabel: String
    public let accessibilityId: String?
    public let onSelect: (String) -> Void

    /// Creates a bottom navigation bar capped to at most 5 destinations.
    public init(
        items: [LindoBottomNavItem],
        activeKey: String,
        centerAction: LindoBottomNavCenterAction? = nil,
        lightweightFlat: Bool = false,
        ariaLabel: String = "主导航",
        accessibilityId: String? = nil,
        onSelect: @escaping (String) -> Void
    ) {
        self.items = items
        self.activeKey = activeKey
        self.centerAction = centerAction
        self.lightweightFlat = lightweightFlat
        self.ariaLabel = ariaLabel
        self.accessibilityId = accessibilityId
        self.onSelect = onSelect
    }

    /// Returns the clamped destinations (at most 5 items).
    public var visibleItems: [LindoBottomNavItem] {
        Array(items.prefix(5))
    }

    /// Formats a merged VoiceOver label including unread badge count or dot semantics.
    public static func accessibilitySummary(for item: LindoBottomNavItem) -> String {
        if item.badgeCount > 0 {
            return "\(item.label)，\(item.badgeCount) 条未读"
        }
        if item.badgeDot {
            return "\(item.label)，有未读消息"
        }
        return item.label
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
    private func tabButton(_ item: LindoBottomNavItem, flat: Bool) -> some View {
        let p = theme.palette
        let active = item.key == activeKey
        let iconName = (active ? item.selectedIcon : nil) ?? item.icon
        let fg = active ? p.accent : p.surface.inkSecondary
        let pillGradient = LinearGradient(
            colors: p.isDark
                ? [p.accent.opacity(0.10), p.accent.opacity(0.045)]
                : [p.activeChipBg.opacity(0.85), p.activeChipBg.opacity(0.50)],
            startPoint: .top,
            endPoint: .bottom
        )

        Button(action: {
            guard !item.disabled else { return }
            if theme.reduceMotion {
                onSelect(item.key)
            } else {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                    onSelect(item.key)
                }
            }
        }) {
            VStack(spacing: 2) {
                ZStack(alignment: .topTrailing) {
                    LindoIcon(iconName, size: 20, color: fg)
                        .frame(width: 34, height: 26)
                    if item.badgeCount > 0 {
                        crimsonUnreadPill(item.badgeCount)
                            .offset(x: 5, y: -3)
                    } else if item.badgeDot {
                        Circle()
                            .fill(p.accent)
                            .frame(width: 7, height: 7)
                            .offset(x: 1, y: 1)
                    }
                }
                Text(item.label)
                    .font(theme.metaFont(10.5, weight: active ? .semibold : .medium))
                    .foregroundStyle(fg)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, minHeight: LindoTokens.mobileMinHitTarget)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background {
                if active && !flat {
                    Capsule()
                        .fill(pillGradient)
                        .overlay {
                            Capsule()
                                .stroke(p.surface.hairline.opacity(0.9), lineWidth: 0.6)
                        }
                        .matchedGeometryEffect(
                            id: "lindo.bottomNav.activeIndicator",
                            in: activeIndicatorNamespace,
                            isSource: true
                        )
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(item.disabled)
        .opacity(item.disabled ? 0.45 : 1.0)
        .accessibilityLabel(Self.accessibilitySummary(for: item))
        .accessibilityAddTraits(active ? [.isSelected] : [])
        .lindoAccessibilityId(item.key.isEmpty ? nil : "lindo.bottomNav.tab.\(item.key)")
    }

    @ViewBuilder
    private func centerActionButton(_ action: LindoBottomNavCenterAction) -> some View {
        let p = theme.palette
        Button(action: action.onAction) {
            VStack(spacing: 2) {
                LindoIcon(action.icon, size: 22, color: p.accent)
                    .frame(width: 34, height: 26)
                if !action.label.isEmpty {
                    Text(action.label)
                        .font(theme.metaFont(10.5, weight: .bold))
                        .foregroundStyle(p.accent)
                        .lineLimit(1)
                }
            }
            .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(action.label.isEmpty ? "新建" : action.label)
        .lindoAccessibilityId("lindo.bottomNav.centerAction")
    }

    @ViewBuilder
    private func navRow(flat: Bool) -> some View {
        let clamped = visibleItems
        let splitIdx = clamped.count / 2
        let leadingItems = Array(clamped.prefix(splitIdx))
        let trailingItems = Array(clamped.dropFirst(splitIdx))

        HStack(spacing: 2) {
            ForEach(leadingItems) { item in
                tabButton(item, flat: flat)
            }
            if let centerAction {
                centerActionButton(centerAction)
            }
            ForEach(trailingItems) { item in
                tabButton(item, flat: flat)
            }
        }
    }

    public var body: some View {
        let p = theme.palette
        let flat = lightweightFlat || p.isLightweight

        Group {
            if flat {
                VStack(spacing: 0) {
                    LindoDivider()
                    navRow(flat: true)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                }
                .frame(maxWidth: .infinity)
                .background(p.surface.canvas)
            } else {
                LindoFloatingGlassBar {
                    navRow(flat: false)
                }
                .frame(maxWidth: 432)
                .padding(.horizontal, 24)
                .padding(.vertical, 6)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ariaLabel)
        .lindoAccessibilityId(accessibilityId)
    }
}
