// Lindo UI iOS / macOS SwiftUI — L5 Patterns: LindoCommandSearch (1:1 parity with Android Compose)
import SwiftUI

public enum LindoSearchScope: String, CaseIterable, Sendable, Hashable {
    case all, users
    public var label: String { self == .all ? "综合" : "用户" }
}

public enum LindoSearchSort: String, CaseIterable, Sendable, Hashable {
    case relevance, latest, likes, views
    public var label: String {
        switch self {
        case .relevance: return "相关性"
        case .latest: return "最新发帖"
        case .likes: return "最多获赞"
        case .views: return "最多浏览"
        }
    }
}

public struct LindoSearchResultItem: Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let meta: String?
    public let category: String?

    public init(id: String, title: String, meta: String? = nil, category: String? = nil) {
        self.id = id
        self.title = title
        self.meta = meta
        self.category = category
    }
}

/// LD-COMMAND-SEARCH: Global Command Search Panel built on `LindoModalShell(.search)` with elastic height,
/// recent searches collapsed to `<= 6` chips by default, and instant `linux.do/t/...` URL jump detection.
public struct LindoCommandSearch: View {
    @Environment(\.lindoTheme) private var theme
    @State private var scope: LindoSearchScope = .all
    @State private var sort: LindoSearchSort = .relevance
    @State private var showAllRecent = false

    public let open: Bool
    public let onDismiss: () -> Void
    @Binding public var query: String
    public let onSubmitSearch: (_ query: String, _ scope: LindoSearchScope, _ sort: LindoSearchSort) -> Void
    public let recentSearches: [String]
    public let onRemoveRecent: ((String) -> Void)?
    public let onClearRecent: (() -> Void)?
    public let hotKeywords: [String]
    public let results: [LindoSearchResultItem]?
    public let onSelectResult: ((LindoSearchResultItem) -> Void)?
    public let onOpenDirectUrl: ((String) -> Void)?
    public let showScopeBar: Bool
    public let showSortBar: Bool
    public let maxCollapsedRecent: Int
    public let hideCloseButton: Bool
    public let ariaLabel: String
    public let accessibilityId: String?

    public init(
        open: Bool,
        onDismiss: @escaping () -> Void,
        query: Binding<String>,
        onSubmitSearch: @escaping (_ query: String, _ scope: LindoSearchScope, _ sort: LindoSearchSort) -> Void,
        recentSearches: [String] = [],
        onRemoveRecent: ((String) -> Void)? = nil,
        onClearRecent: (() -> Void)? = nil,
        hotKeywords: [String] = [],
        results: [LindoSearchResultItem]? = nil,
        onSelectResult: ((LindoSearchResultItem) -> Void)? = nil,
        onOpenDirectUrl: ((String) -> Void)? = nil,
        showScopeBar: Bool = true,
        showSortBar: Bool = true,
        maxCollapsedRecent: Int = 6,
        hideCloseButton: Bool = true,
        ariaLabel: String = "全站搜索",
        accessibilityId: String? = nil
    ) {
        self.open = open
        self.onDismiss = onDismiss
        self._query = query
        self.onSubmitSearch = onSubmitSearch
        self.recentSearches = recentSearches
        self.onRemoveRecent = onRemoveRecent
        self.onClearRecent = onClearRecent
        self.hotKeywords = hotKeywords
        self.results = results
        self.onSelectResult = onSelectResult
        self.onOpenDirectUrl = onOpenDirectUrl
        self.showScopeBar = showScopeBar
        self.showSortBar = showSortBar
        self.maxCollapsedRecent = maxCollapsedRecent
        self.hideCloseButton = hideCloseButton
        self.ariaLabel = ariaLabel
        self.accessibilityId = accessibilityId
    }

    private func triggerSearch(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if detectLindoTopicLink(trimmed) != nil, let onOpenDirectUrl {
            onOpenDirectUrl(trimmed)
        } else {
            onSubmitSearch(trimmed, scope, sort)
        }
    }

    public var body: some View {
        let p = theme.palette
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let isDirectUrl = detectLindoTopicLink(trimmed) != nil
        let visibleRecent = showAllRecent ? recentSearches : Array(recentSearches.prefix(maxCollapsedRecent))
        let hiddenCount = max(0, recentSearches.count - visibleRecent.count)

        LindoModalShell(
            open: open,
            onDismiss: onDismiss,
            size: .search,
            hideCloseButton: hideCloseButton,
            showHeaderDivider: false,
            accessibilityId: (accessibilityId?.isEmpty == false ? accessibilityId : nil) ?? "lindo.command_search"
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    LindoSearchInput(value: $query, onSubmit: triggerSearch)
                    LindoButton("搜索", variant: .primary, size: .sm) {
                        triggerSearch(query)
                    }
                }

                if showScopeBar || showSortBar {
                    LindoFlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                        if showScopeBar {
                            LindoSegmentedControl(
                                options: LindoSearchScope.allCases.map { LindoSegmentOption(value: $0, label: $0.label) },
                                selected: $scope
                            )
                        }
                        if showSortBar {
                            ForEach(LindoSearchSort.allCases, id: \.self) { s in
                                LindoChip(s.label, selected: sort == s, onClick: { sort = s })
                            }
                        }
                    }
                }

                LindoDivider(soft: true)

                if isDirectUrl, let onOpenDirectUrl {
                    LindoListRow(
                        title: "直达帖子链接",
                        description: trimmed,
                        onClick: { onOpenDirectUrl(trimmed) },
                        leading: { LindoIcon("Link", size: 16, color: p.accent) },
                        trailing: { LindoIcon("ArrowRight", size: 14, color: p.surface.inkTertiary) },
                        content: { EmptyView() }
                    )
                }

                if let results, !trimmed.isEmpty {
                    if results.isEmpty {
                        LindoEmptyState(
                            "没有找到匹配内容",
                            description: "换个关键词，或直接粘贴 LINUX DO 帖子链接直达。",
                            iconName: "Search",
                            compact: true
                        )
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { idx, item in
                                LindoListRow(
                                    title: item.title,
                                    description: item.meta,
                                    showDivider: idx < results.count - 1,
                                    onClick: { onSelectResult?(item) },
                                    leading: { EmptyView() },
                                    trailing: {
                                        if let cat = item.category, !cat.isEmpty {
                                            LindoChip(cat)
                                        }
                                    },
                                    content: { EmptyView() }
                                )
                            }
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        if !visibleRecent.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("最近搜索")
                                        .font(theme.metaFont(12))
                                        .foregroundStyle(p.surface.inkTertiary)
                                    Spacer()
                                    if let onClearRecent {
                                        Button("清空记录", action: onClearRecent)
                                            .buttonStyle(.plain)
                                            .font(theme.metaFont(12, weight: .medium))
                                            .foregroundStyle(p.surface.inkSecondary)
                                            .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                                            .padding(.horizontal, 4)
                                    }
                                }
                                LindoFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                                    ForEach(visibleRecent, id: \.self) { kw in
                                        LindoChip(
                                            kw,
                                            onClick: {
                                                query = kw
                                                triggerSearch(kw)
                                            },
                                            onRemove: onRemoveRecent != nil ? { onRemoveRecent?(kw) } : nil
                                        )
                                    }
                                    if hiddenCount > 0 {
                                        LindoChip("展开其余 \(hiddenCount) 条", onClick: { showAllRecent = true })
                                    }
                                }
                            }
                        }

                        if !hotKeywords.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("热门关键词")
                                    .font(theme.metaFont(12))
                                    .foregroundStyle(p.surface.inkTertiary)
                                LindoFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                                    ForEach(hotKeywords, id: \.self) { kw in
                                        LindoChip(kw, onClick: {
                                            query = kw
                                            triggerSearch(kw)
                                        })
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .accessibilityLabel(ariaLabel)
    }
}
