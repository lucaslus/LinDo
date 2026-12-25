// Lindo UI iOS / macOS SwiftUI — L2 Forms: LindoFormatToolbar (1:1 parity with Android Compose)
import SwiftUI

/// Layout mode for `LindoFormatToolbar`.
public enum LindoFormatToolbarLayout: String, Sendable, Equatable, Hashable, CaseIterable {
    case scrollRow = "scroll-row"
    case twoRow = "two-row"
}

/// Pure data-driven action descriptor rendered inside `LindoFormatToolbar`.
public struct LindoFormatAction: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let label: String
    public let icon: String
    public let shortcut: String?
    public let disabled: Bool
    public let dividerAfter: Bool
    public let row: Int

    /// Creates a formatting toolbar action descriptor.
    public init(
        id: String,
        label: String,
        icon: String,
        shortcut: String? = nil,
        disabled: Bool = false,
        dividerAfter: Bool = false,
        row: Int = 1
    ) {
        self.id = id
        self.label = label
        self.icon = icon
        self.shortcut = shortcut
        self.disabled = disabled
        self.dividerAfter = dividerAfter
        self.row = row
    }
}

/// LD-FORMAT-TOOLBAR: Pure configuration-driven formatting toolbar for editors and chat composers.
///
/// Enforces `>= 44×44pt` touch targets on every action, optional Undo/Redo pair, single-row horizontal
/// scrolling or balanced two-row layout, and a generic zero-`AnyView` trailing slot.
public struct LindoFormatToolbar<Trailing: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let items: [LindoFormatAction]
    public let layout: LindoFormatToolbarLayout
    public let activeIds: Set<String>
    public let canUndo: Bool
    public let onUndo: (() -> Void)?
    public let canRedo: Bool
    public let onRedo: (() -> Void)?
    public let ariaLabel: String
    public let accessibilityId: String?
    public let onAction: (String) -> Void
    private let hasTrailing: Bool
    private let trailing: Trailing

    /// Creates a formatting toolbar with a custom trailing slot.
    public init(
        items: [LindoFormatAction],
        layout: LindoFormatToolbarLayout = .scrollRow,
        activeIds: Set<String> = [],
        canUndo: Bool = false,
        onUndo: (() -> Void)? = nil,
        canRedo: Bool = false,
        onRedo: (() -> Void)? = nil,
        ariaLabel: String = "格式工具栏",
        accessibilityId: String? = nil,
        onAction: @escaping (String) -> Void,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.items = items
        self.layout = layout
        self.activeIds = activeIds
        self.canUndo = canUndo
        self.onUndo = onUndo
        self.canRedo = canRedo
        self.onRedo = onRedo
        self.ariaLabel = ariaLabel
        self.accessibilityId = accessibilityId
        self.onAction = onAction
        self.hasTrailing = Trailing.self != EmptyView.self
        self.trailing = trailing()
    }

    /// Creates a formatting toolbar without a trailing slot.
    public init(
        items: [LindoFormatAction],
        layout: LindoFormatToolbarLayout = .scrollRow,
        activeIds: Set<String> = [],
        canUndo: Bool = false,
        onUndo: (() -> Void)? = nil,
        canRedo: Bool = false,
        onRedo: (() -> Void)? = nil,
        ariaLabel: String = "格式工具栏",
        accessibilityId: String? = nil,
        onAction: @escaping (String) -> Void
    ) where Trailing == EmptyView {
        self.init(
            items: items,
            layout: layout,
            activeIds: activeIds,
            canUndo: canUndo,
            onUndo: onUndo,
            canRedo: canRedo,
            onRedo: onRedo,
            ariaLabel: ariaLabel,
            accessibilityId: accessibilityId,
            onAction: onAction,
            trailing: { EmptyView() }
        )
    }

    private var hasHistoryControls: Bool {
        onUndo != nil || onRedo != nil
    }

    private func splitTwoRows() -> (first: [LindoFormatAction], second: [LindoFormatAction]) {
        let explicitSecond = items.filter { $0.row == 2 }
        if !explicitSecond.isEmpty {
            return (items.filter { $0.row != 2 }, explicitSecond)
        }
        guard items.count > 4 else { return (items, []) }
        let mid = (items.count + 1) / 2
        return (Array(items.prefix(mid)), Array(items.dropFirst(mid)))
    }

    @ViewBuilder
    private func actionButton(_ item: LindoFormatAction) -> some View {
        let p = theme.palette
        let active = activeIds.contains(item.id)
        let r = p.radius(.xs)
        let tint = active ? p.activeChipFg : p.surface.inkSecondary
        let spokenLabel = item.shortcut.map { "\(item.label)（\($0)）" } ?? item.label

        Button(action: {
            if !item.disabled { onAction(item.id) }
        }) {
            LindoIcon(item.icon, size: 17, color: tint)
                .frame(minWidth: 32, minHeight: 32)
                .background(
                    active ? p.activeChipBg : .clear,
                    in: RoundedRectangle(cornerRadius: r, style: .continuous)
                )
                .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(item.disabled)
        .opacity(item.disabled ? 0.45 : 1.0)
        .accessibilityLabel(spokenLabel)
        .accessibilityAddTraits(active ? [.isSelected] : [])
        .lindoAccessibilityId(item.id.isEmpty ? nil : "lindo.formatToolbar.action.\(item.id)")
    }

    @ViewBuilder
    private var historyButtons: some View {
        if hasHistoryControls {
            HStack(spacing: 2) {
                if let onUndo {
                    LindoIconButton(
                        iconName: "Undo",
                        label: "撤销",
                        size: .sm,
                        enabled: canUndo,
                        accessibilityId: "lindo.formatToolbar.undo",
                        action: onUndo
                    )
                }
                if let onRedo {
                    LindoIconButton(
                        iconName: "Redo",
                        label: "重做",
                        size: .sm,
                        enabled: canRedo,
                        accessibilityId: "lindo.formatToolbar.redo",
                        action: onRedo
                    )
                }
            }
            if !items.isEmpty {
                LindoDivider(vertical: true)
                    .frame(height: 18)
                    .padding(.horizontal, 4)
            }
        }
    }

    @ViewBuilder
    private func itemsRow(_ rowItems: [LindoFormatAction], includeHistory: Bool) -> some View {
        HStack(spacing: 2) {
            if includeHistory {
                historyButtons
            }
            ForEach(rowItems) { item in
                actionButton(item)
                if item.dividerAfter {
                    LindoDivider(vertical: true)
                        .frame(height: 18)
                        .padding(.horizontal, 4)
                }
            }
        }
    }

    @ViewBuilder
    private func balancedRow(_ rowItems: [LindoFormatAction], includeHistory: Bool) -> some View {
        HStack(spacing: 2) {
            if includeHistory {
                historyButtons
            }
            ForEach(rowItems) { item in
                actionButton(item)
                    .frame(maxWidth: .infinity)
                if item.dividerAfter {
                    LindoDivider(vertical: true)
                        .frame(height: 18)
                }
            }
        }
        .frame(maxWidth: 504)
    }

    public var body: some View {
        let p = theme.palette
        Group {
            if layout == .twoRow {
                let rows = splitTwoRows()
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        balancedRow(rows.first, includeHistory: true)
                        if hasTrailing {
                            trailing
                        }
                    }
                    if !rows.second.isEmpty {
                        balancedRow(rows.second, includeHistory: false)
                    }
                }
            } else {
                HStack(spacing: 4) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        itemsRow(items, includeHistory: true)
                    }
                    if hasTrailing {
                        LindoDivider(vertical: true)
                            .frame(height: 18)
                            .padding(.horizontal, 2)
                        trailing
                    }
                }
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(p.surface.cardSurface)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ariaLabel)
        .lindoAccessibilityId(accessibilityId)
    }
}
