// Lindo UI iOS / macOS SwiftUI — L2 Forms: LindoEmojiPicker (1:1 parity with Android Compose)
import SwiftUI

/// Single emoji entry rendered inside `LindoEmojiPicker`.
public struct LindoEmojiItem: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let code: String
    public let label: String?
    public let unicode: String?
    public let imageUrl: String?
    public let keywords: [String]

    /// Creates an emoji item descriptor.
    public init(
        id: String,
        code: String,
        label: String? = nil,
        unicode: String? = nil,
        imageUrl: String? = nil,
        keywords: [String] = []
    ) {
        self.id = id
        self.code = code
        self.label = label
        self.unicode = unicode
        self.imageUrl = imageUrl
        self.keywords = keywords
    }
}

/// Categorized emoji tab group for `LindoEmojiPicker`.
public struct LindoEmojiGroup: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let label: String
    public let icon: String?
    public let items: [LindoEmojiItem]

    /// Creates an emoji group descriptor.
    public init(
        id: String,
        label: String,
        icon: String? = nil,
        items: [LindoEmojiItem]
    ) {
        self.id = id
        self.label = label
        self.icon = icon
        self.items = items
    }
}

/// LD-EMOJI-PICKER: Debounced searchable emoji picker with group icon tabs, recent strip,
/// adaptive `>= 44×44pt` grid, and zero-`AnyView` custom emoji glyph slot.
public struct LindoEmojiPicker<EmojiContent: View>: View {
    @Environment(\.lindoTheme) private var theme
    @State private var rawQuery = ""
    @State private var debouncedQuery = ""
    @State private var activeGroupId = ""
    @State private var debounceTask: Task<Void, Never>? = nil

    public let groups: [LindoEmojiGroup]
    public let recentItems: [LindoEmojiItem]
    public let searchPlaceholder: String
    public let showSearch: Bool
    public let searchDebounceMs: Int
    public let columns: Int
    public let emptyLabel: String
    public let accessibilityId: String?
    public let onSelect: (LindoEmojiItem) -> Void
    private let hasCustomEmojiContent: Bool
    private let emojiContent: ((LindoEmojiItem) -> EmojiContent)?

    /// Creates an emoji picker with a custom per-emoji renderer slot.
    public init(
        groups: [LindoEmojiGroup],
        recentItems: [LindoEmojiItem] = [],
        searchPlaceholder: String = "搜索表情…",
        showSearch: Bool = true,
        searchDebounceMs: Int = 120,
        columns: Int = 7,
        emptyLabel: String = "未找到匹配的表情",
        accessibilityId: String? = nil,
        onSelect: @escaping (LindoEmojiItem) -> Void,
        @ViewBuilder emojiContent: @escaping (LindoEmojiItem) -> EmojiContent
    ) {
        self.groups = groups
        self.recentItems = recentItems
        self.searchPlaceholder = searchPlaceholder
        self.showSearch = showSearch
        self.searchDebounceMs = max(0, searchDebounceMs)
        self.columns = max(1, columns)
        self.emptyLabel = emptyLabel
        self.accessibilityId = accessibilityId
        self.onSelect = onSelect
        self.hasCustomEmojiContent = EmojiContent.self != EmptyView.self
        self.emojiContent = emojiContent
    }

    /// Creates a standard emoji picker rendering Unicode text or remote `imageUrl` glyphs.
    public init(
        groups: [LindoEmojiGroup],
        recentItems: [LindoEmojiItem] = [],
        searchPlaceholder: String = "搜索表情…",
        showSearch: Bool = true,
        searchDebounceMs: Int = 120,
        columns: Int = 7,
        emptyLabel: String = "未找到匹配的表情",
        accessibilityId: String? = nil,
        onSelect: @escaping (LindoEmojiItem) -> Void
    ) where EmojiContent == EmptyView {
        self.groups = groups
        self.recentItems = recentItems
        self.searchPlaceholder = searchPlaceholder
        self.showSearch = showSearch
        self.searchDebounceMs = max(0, searchDebounceMs)
        self.columns = max(1, columns)
        self.emptyLabel = emptyLabel
        self.accessibilityId = accessibilityId
        self.onSelect = onSelect
        self.hasCustomEmojiContent = false
        self.emojiContent = nil
    }

    /// Filters emoji items across `code`, `label`, and `keywords` (case-insensitive, deduplicated by `id`).
    public static func filterItems(query: String, in groups: [LindoEmojiGroup]) -> [LindoEmojiItem] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return [] }
        var seen = Set<String>()
        var matches: [LindoEmojiItem] = []
        for group in groups {
            for item in group.items where !seen.contains(item.id) {
                let hitCode = item.code.lowercased().contains(needle)
                let hitLabel = item.label?.lowercased().contains(needle) ?? false
                let hitKeyword = item.keywords.contains { $0.lowercased().contains(needle) }
                if hitCode || hitLabel || hitKeyword {
                    seen.insert(item.id)
                    matches.append(item)
                }
            }
        }
        return matches
    }

    private func scheduleDebounce(_ next: String) {
        debounceTask?.cancel()
        let trimmed = next.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || searchDebounceMs == 0 {
            debouncedQuery = next
            debounceTask = nil
            return
        }
        let delayNs = UInt64(searchDebounceMs) * 1_000_000
        debounceTask = Task {
            try? await Task.sleep(nanoseconds: delayNs)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                debouncedQuery = next
                debounceTask = nil
            }
        }
    }

    @ViewBuilder
    private func emojiButton(_ item: LindoEmojiItem) -> some View {
        let p = theme.palette
        let r = p.radius(.xs)
        let spoken = (item.label?.isEmpty == false ? item.label : nil) ?? item.code

        Button(action: { onSelect(item) }) {
            ZStack {
                if hasCustomEmojiContent, let emojiContent {
                    emojiContent(item)
                } else if let imageUrl = item.imageUrl, let url = URL(string: imageUrl), !imageUrl.isEmpty {
                    AsyncImage(url: url) { phase in
                        if case .success(let image) = phase {
                            image.resizable().scaledToFit().frame(width: 24, height: 24)
                        } else {
                            Text(item.unicode ?? ":\(item.code):")
                                .font(theme.readingFont(18))
                        }
                    }
                } else {
                    Text(item.unicode ?? ":\(item.code):")
                        .font(theme.readingFont(20))
                        .lineLimit(1)
                }
            }
            .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
            .background(Color.clear, in: RoundedRectangle(cornerRadius: r, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken)
    }

    public var body: some View {
        let p = theme.palette
        let r = p.radius(.sm)
        let trimmedQuery = debouncedQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let isSearching = !trimmedQuery.isEmpty
        let resolvedGroupId = groups.contains(where: { $0.id == activeGroupId })
            ? activeGroupId
            : (groups.first?.id ?? "")
        let activeItems: [LindoEmojiItem] = {
            if isSearching {
                return Self.filterItems(query: trimmedQuery, in: groups)
            }
            return groups.first(where: { $0.id == resolvedGroupId })?.items ?? []
        }()
        let gridCols = Array(repeating: GridItem(.flexible(minimum: LindoTokens.mobileMinHitTarget), spacing: 2), count: columns)

        VStack(alignment: .leading, spacing: 8) {
            if showSearch {
                LindoSearchInput(
                    value: $rawQuery,
                    placeholder: searchPlaceholder,
                    clearable: true,
                    onClear: {
                        rawQuery = ""
                        debouncedQuery = ""
                        debounceTask?.cancel()
                        debounceTask = nil
                    }
                )
            }

            if !isSearching && !recentItems.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("最近使用")
                        .font(theme.metaFont(11.5, weight: .medium))
                        .foregroundStyle(p.surface.inkTertiary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 2) {
                            ForEach(recentItems) { item in
                                emojiButton(item)
                            }
                        }
                    }
                }
            }

            if !isSearching && groups.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(groups) { group in
                            let selected = group.id == resolvedGroupId
                            let fg = selected ? p.activeChipFg : p.surface.inkSecondary
                            Button(action: { activeGroupId = group.id }) {
                                HStack(spacing: 4) {
                                    if let icon = group.icon, !icon.isEmpty {
                                        LindoIcon(icon, size: 15, color: fg)
                                    } else {
                                        Text(group.label)
                                            .font(theme.metaFont(12, weight: selected ? .semibold : .regular))
                                            .foregroundStyle(fg)
                                            .lineLimit(1)
                                    }
                                }
                                .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                                .padding(.horizontal, group.icon == nil ? 8 : 4)
                                .background(
                                    selected ? p.activeChipBg : .clear,
                                    in: RoundedRectangle(cornerRadius: p.radius(.xs), style: .continuous)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(group.label)
                            .accessibilityAddTraits(selected ? [.isSelected] : [])
                        }
                    }
                }
                LindoDivider(soft: true)
            }

            if activeItems.isEmpty {
                LindoEmptyState(emptyLabel, iconName: "Smile", compact: true)
            } else {
                ScrollView {
                    LazyVGrid(columns: gridCols, spacing: 2) {
                        ForEach(activeItems) { item in
                            emojiButton(item)
                        }
                    }
                }
                .frame(maxHeight: 260)
            }
        }
        .padding(10)
        .background(p.surface.elevatedSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
        }
        .lindoAccessibilityId(accessibilityId)
        .onAppear {
            if activeGroupId.isEmpty, let first = groups.first {
                activeGroupId = first.id
            }
        }
        .onChange(of: rawQuery) { next in
            scheduleDebounce(next)
        }
        .onDisappear {
            debounceTask?.cancel()
            debounceTask = nil
        }
    }
}
