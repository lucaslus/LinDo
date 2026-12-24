// Lindo UI iOS / macOS SwiftUI — L5 Patterns: LindoRankingList (1:1 parity with Android Compose)
import SwiftUI

public struct LindoRankingItem: Identifiable, Sendable, Equatable {
    public let id: String
    public let rank: Int
    public let title: String
    public let stats: String?
    public let category: String?

    public init(id: String, rank: Int, title: String, stats: String? = nil, category: String? = nil) {
        self.id = id
        self.rank = rank
        self.title = title
        self.stats = stats
        self.category = category
    }
}

/// LD-RANK-LIST: Editorial flat ranking list (`maxWidth: 840pt`, top ranks use brand `accent` NEVER danger red, auto-centered when category omitted).
public struct LindoRankingList<Period: Hashable & Sendable>: View {
    @Environment(\.lindoTheme) private var theme

    public let items: [LindoRankingItem]
    public let title: String?
    public let iconName: String?
    public let period: Binding<Period>?
    public let periodOptions: [LindoSegmentOption<Period>]
    public let selectedId: String?
    public let highlightTopCount: Int
    public let dense: Bool
    public let onSelectItem: ((LindoRankingItem) -> Void)?

    public init(
        items: [LindoRankingItem],
        title: String? = nil,
        iconName: String? = nil,
        period: Binding<Period>? = nil,
        periodOptions: [LindoSegmentOption<Period>] = [],
        selectedId: String? = nil,
        highlightTopCount: Int = 1,
        dense: Bool = false,
        onSelectItem: ((LindoRankingItem) -> Void)? = nil
    ) {
        self.items = items
        self.title = title
        self.iconName = iconName
        self.period = period
        self.periodOptions = periodOptions
        self.selectedId = selectedId
        self.highlightTopCount = highlightTopCount
        self.dense = dense
        self.onSelectItem = onSelectItem
    }

    public init(
        items: [LindoRankingItem],
        title: String? = nil,
        iconName: String? = nil,
        selectedId: String? = nil,
        highlightTopCount: Int = 1,
        dense: Bool = false,
        onSelectItem: ((LindoRankingItem) -> Void)? = nil
    ) where Period == String {
        self.init(
            items: items,
            title: title,
            iconName: iconName,
            period: nil,
            periodOptions: [],
            selectedId: selectedId,
            highlightTopCount: highlightTopCount,
            dense: dense,
            onSelectItem: onSelectItem
        )
    }

    public var body: some View {
        let p = theme.palette
        let showHeader = !(title?.isEmpty ?? true) || (period != nil && !periodOptions.isEmpty)

        VStack(spacing: 0) {
            if showHeader {
                LindoSectionHeader(title ?? "", iconName: iconName, size: .title) {
                    if let period, !periodOptions.isEmpty {
                        LindoSegmentedControl(options: periodOptions, selected: period)
                    }
                }
            }

            ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                let highlighted = item.rank <= highlightTopCount
                LindoListRow(
                    title: item.title,
                    description: item.category,
                    dense: dense,
                    selected: selectedId == item.id,
                    showDivider: idx < items.count - 1,
                    onClick: onSelectItem != nil ? { onSelectItem?(item) } : nil,
                    leading: {
                        Text("\(item.rank)")
                            .font(theme.readingFont(14, weight: .semibold).monospacedDigit())
                            .foregroundStyle(highlighted ? p.accent : p.surface.inkSecondary)
                            .frame(width: 24)
                    },
                    trailing: {
                        if let stats = item.stats, !stats.isEmpty {
                            Text(stats)
                                .font(theme.metaFont(12.5).monospacedDigit())
                                .foregroundStyle(p.surface.inkTertiary)
                                .lineLimit(1)
                        }
                    },
                    content: { EmptyView() }
                )
            }
        }
        .frame(maxWidth: LindoTokens.discoverMaxWidth)
    }
}
