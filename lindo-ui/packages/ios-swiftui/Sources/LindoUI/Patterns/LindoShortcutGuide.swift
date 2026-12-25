// Lindo UI iOS / macOS SwiftUI — L5 Patterns: LindoShortcutGuide (LD-SHORTCUT-GUIDE, Wave 3 P2)
import SwiftUI

/// Single keyboard shortcut entry inside a `LindoShortcutGroup`.
public struct LindoShortcutEntry: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let label: String
    public let keys: [String]
    public let description: String?

    /// Creates a shortcut reference entry.
    public init(
        id: String,
        label: String,
        keys: [String],
        description: String? = nil
    ) {
        self.id = id
        self.label = label
        self.keys = keys
        self.description = description
    }
}

/// Named group of shortcuts rendered by `LindoShortcutGuide`.
public struct LindoShortcutGroup: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let title: String
    public let items: [LindoShortcutEntry]

    /// Creates a shortcut group.
    public init(
        id: String,
        title: String,
        items: [LindoShortcutEntry]
    ) {
        self.id = id
        self.title = title
        self.items = items
    }
}

/// LD-SHORTCUT-GUIDE: Responsive multi-column grouped keyboard shortcut reference reusing
/// `LindoKbd`, `LindoDivider`, and `LindoEmptyState` with flat hairline group sections (zero stacked cards).
public struct LindoShortcutGuide: View {
    @Environment(\.lindoTheme) private var theme

    public let groups: [LindoShortcutGroup]
    public let columns: Int
    public let title: String?
    public let emptyLabel: String
    public let accessibilityId: String?

    @State private var measuredWidth: CGFloat = 0

    /// Creates a grouped shortcut reference guide.
    public init(
        groups: [LindoShortcutGroup],
        columns: Int = 2,
        title: String? = nil,
        emptyLabel: String = "暂无快捷键",
        accessibilityId: String? = nil
    ) {
        self.groups = groups
        self.columns = Self.clampedColumns(columns)
        self.title = title
        self.emptyLabel = emptyLabel
        self.accessibilityId = accessibilityId
    }

    /// Clamps column count into the canonical `[1, 3]` range.
    public static func clampedColumns(_ raw: Int) -> Int {
        min(3, max(1, raw))
    }

    /// Computes responsive column count, collapsing to `1` column on narrow screens (`< 540pt`)
    /// and capping at `2` columns below `820pt`.
    public static func effectiveColumns(requested: Int, availableWidth: CGFloat) -> Int {
        let clamped = clampedColumns(requested)
        guard availableWidth.isFinite, availableWidth > 0 else { return clamped }
        if availableWidth < 540 { return 1 }
        if availableWidth < 820 { return min(2, clamped) }
        return clamped
    }

    /// Returns `true` when `token` sits strictly inside `keys` and acts as a visual separator
    /// (`"或"`, `"/"`, `"+"`) rather than a literal keycap (preserving single/chord-final `"/"` or `"+"`).
    public static func isInteriorSeparatorToken(_ token: String, at index: Int, totalCount: Int) -> Bool {
        guard index > 0 && index < totalCount - 1 else { return false }
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed == "或" || trimmed == "/" || trimmed == "+"
    }

    private var nonEmptyGroups: [LindoShortcutGroup] {
        groups.filter { !$0.items.isEmpty }
    }

    @ViewBuilder
    private func groupSection(_ group: LindoShortcutGroup) -> some View {
        let p = theme.palette

        VStack(alignment: .leading, spacing: 0) {
            Text(group.title)
                .font(theme.metaFont(12, weight: .semibold))
                .foregroundStyle(p.activeChipFg)
                .padding(.bottom, 6)

            LindoDivider(soft: true)

            ForEach(group.items) { entry in
                let hasDesc = !(entry.description?.isEmpty ?? true)
                HStack(alignment: hasDesc ? .top : .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: hasDesc ? 2 : 0) {
                        Text(entry.label)
                            .font(theme.readingFont(13.5))
                            .foregroundStyle(p.surface.inkPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        if hasDesc, let description = entry.description {
                            Text(description)
                                .font(theme.metaFont(11.5))
                                .foregroundStyle(p.surface.inkTertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if !entry.keys.isEmpty {
                        HStack(spacing: 4) {
                            ForEach(Array(entry.keys.enumerated()), id: \.offset) { keyIdx, key in
                                if Self.isInteriorSeparatorToken(key, at: keyIdx, totalCount: entry.keys.count) {
                                    Text(key)
                                        .font(theme.metaFont(11))
                                        .foregroundStyle(p.surface.inkTertiary)
                                } else {
                                    if keyIdx > 0 && !Self.isInteriorSeparatorToken(entry.keys[keyIdx - 1], at: keyIdx - 1, totalCount: entry.keys.count) {
                                        Text("+")
                                            .font(theme.metaFont(11))
                                            .foregroundStyle(p.surface.inkTertiary)
                                    }
                                    LindoKbd(key)
                                }
                            }
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .padding(.vertical, 7)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(
                    "\(entry.label)，快捷键 \(entry.keys.joined(separator: " + "))"
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    public var body: some View {
        let activeGroups = nonEmptyGroups
        let colCount = Self.effectiveColumns(requested: columns, availableWidth: measuredWidth)
        let gridColumns = Array(repeating: GridItem(.flexible(minimum: 180), spacing: 20, alignment: .top), count: colCount)

        VStack(alignment: .leading, spacing: 12) {
            if let title, !title.isEmpty {
                LindoSectionHeader(title, size: .title, showDivider: true)
            }

            if activeGroups.isEmpty {
                LindoEmptyState(emptyLabel, iconName: "Terminal", compact: true)
            } else {
                LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 18) {
                    ForEach(activeGroups) { group in
                        groupSection(group)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear {
                        let w = proxy.size.width
                        if w.isFinite && w > 0 { measuredWidth = w }
                    }
                    .onChange(of: proxy.size.width) { next in
                        if next.isFinite && next > 0 { measuredWidth = next }
                    }
            }
        }
        .lindoAccessibilityId(accessibilityId)
    }
}
