// Lindo UI iOS / macOS SwiftUI — L5 Patterns: LindoPinnedTopicsBar (LD-PINNED-BAR, Wave 3 P2)
import SwiftUI

/// Descriptor for a pinned topic inside `LindoPinnedTopicsBar`.
public struct LindoPinnedTopicItem: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let title: String
    public let unread: Bool
    public let category: String?
    public let timeAgo: String?

    /// Creates a pinned topic entry.
    public init(
        id: String,
        title: String,
        unread: Bool = false,
        category: String? = nil,
        timeAgo: String? = nil
    ) {
        self.id = id
        self.title = title
        self.unread = unread
        self.category = category
        self.timeAgo = timeAgo
    }
}

/// LD-PINNED-BAR: Collapsible pinned-topics bar at the top of a feed.
/// Renders nothing when `items` is empty; collapsed header shows `PinFilled`, count badge, first title,
/// unread indicator, and chevron; expanding reveals flat hairline rows (`>= 44×44pt`).
public struct LindoPinnedTopicsBar: View {
    @Environment(\.lindoTheme) private var theme

    public let items: [LindoPinnedTopicItem]
    public let onSelect: (LindoPinnedTopicItem) -> Void
    public let expanded: Bool?
    public let defaultExpanded: Bool
    public let onExpandedChange: ((Bool) -> Void)?
    public let pinnedLabel: String
    public let showDivider: Bool
    public let accessibilityId: String?

    @State private var internalExpanded: Bool

    /// Creates a collapsible pinned-topics bar.
    public init(
        items: [LindoPinnedTopicItem],
        onSelect: @escaping (LindoPinnedTopicItem) -> Void,
        expanded: Bool? = nil,
        defaultExpanded: Bool = false,
        onExpandedChange: ((Bool) -> Void)? = nil,
        pinnedLabel: String = "置顶",
        showDivider: Bool = true,
        accessibilityId: String? = nil
    ) {
        self.items = items
        self.onSelect = onSelect
        self.expanded = expanded
        self.defaultExpanded = defaultExpanded
        self.onExpandedChange = onExpandedChange
        self.pinnedLabel = pinnedLabel
        self.showDivider = showDivider
        self.accessibilityId = accessibilityId
        self._internalExpanded = State(initialValue: expanded ?? defaultExpanded)
    }

    private var isExpanded: Bool {
        expanded ?? internalExpanded
    }

    /// Formats the collapsed summary badge text (`"<count> <pinnedLabel>"`).
    public static func headerBadgeText(count: Int, pinnedLabel: String = "置顶") -> String {
        "\(max(0, count)) \(pinnedLabel)"
    }

    private func toggleExpanded() {
        let next = !isExpanded
        if theme.reduceMotion {
            internalExpanded = next
        } else {
            withAnimation(.easeOut(duration: 0.16)) {
                internalExpanded = next
            }
        }
        onExpandedChange?(next)
    }

    public var body: some View {
        if !items.isEmpty {
            let p = theme.palette
            let hasUnread = items.contains(where: \.unread)
            let firstTitle = items.first?.title ?? ""
            let tagRadius: CGFloat = p.isLightweight ? 0 : 5

            VStack(spacing: 0) {
                Button(action: toggleExpanded) {
                    HStack(spacing: 8) {
                        HStack(spacing: 4) {
                            LindoIcon("Pin", size: 12, color: p.surface.inkTertiary)
                            Text(Self.headerBadgeText(count: items.count, pinnedLabel: pinnedLabel))
                                .font(theme.metaFont(11.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(p.surface.inkSecondary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            p.surface.tonalPill,
                            in: RoundedRectangle(cornerRadius: tagRadius, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: tagRadius, style: .continuous)
                                .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                        }

                        if !isExpanded {
                            Text(firstTitle)
                                .font(theme.readingFont(13.5, weight: .medium))
                                .foregroundStyle(p.surface.inkPrimary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            Spacer(minLength: 0)
                        }

                        if !isExpanded && hasUnread {
                            Circle()
                                .fill(p.accent)
                                .frame(width: 5.5, height: 5.5)
                        }

                        LindoIcon(
                            isExpanded ? "ChevronUp" : "ChevronDown",
                            size: 14,
                            color: p.surface.inkTertiary
                        )
                    }
                    .frame(maxWidth: .infinity, minHeight: LindoTokens.mobileMinHitTarget)
                    .padding(.horizontal, LindoTokens.pageHorizontalPadding)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    "\(Self.headerBadgeText(count: items.count, pinnedLabel: pinnedLabel))，\(firstTitle)\(hasUnread ? "，含未读" : "")"
                )
                .accessibilityValue(isExpanded ? "已展开" : "已折叠")

                if isExpanded {
                    LindoDivider(soft: true)
                    VStack(spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            Button(action: { onSelect(item) }) {
                                HStack(alignment: .center, spacing: 10) {
                                    if item.unread {
                                        LindoBadge(kind: .dot, tone: .accent)
                                    } else {
                                        LindoIcon("PinFilled", size: 12, color: p.surface.inkTertiary)
                                    }

                                    VStack(alignment: .leading, spacing: (!(item.category?.isEmpty ?? true) || !(item.timeAgo?.isEmpty ?? true)) ? 2 : 0) {
                                        Text(item.title)
                                            .font(theme.readingFont(14, weight: item.unread ? .semibold : .regular))
                                            .foregroundStyle(p.surface.inkPrimary)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)

                                        if !(item.category?.isEmpty ?? true) || !(item.timeAgo?.isEmpty ?? true) {
                                            HStack(spacing: 6) {
                                                if let category = item.category, !category.isEmpty {
                                                    Text(category)
                                                        .font(theme.metaFont(11.5))
                                                        .foregroundStyle(p.surface.inkSecondary)
                                                        .lineLimit(1)
                                                }
                                                if let timeAgo = item.timeAgo, !timeAgo.isEmpty {
                                                    Text(timeAgo)
                                                        .font(theme.metaFont(11.5).monospacedDigit())
                                                        .foregroundStyle(p.surface.inkTertiary)
                                                        .lineLimit(1)
                                                }
                                            }
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                    LindoIcon("ChevronRight", size: 13, color: p.surface.inkTertiary)
                                }
                                .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                                .padding(.horizontal, LindoTokens.pageHorizontalPadding)
                                .padding(.vertical, 8)
                                .background(
                                    item.unread ? p.accent.opacity(p.semantic.unreadRowTintAlpha) : .clear
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(item.title)\(item.unread ? "，未读" : "")")

                            if index < items.count - 1 {
                                LindoDivider(soft: true, insetStart: LindoTokens.pageHorizontalPadding)
                            }
                        }
                    }
                }

                if showDivider {
                    LindoDivider(soft: true)
                }
            }
            .background(p.surface.subtleSurface)
            .lindoAccessibilityId(accessibilityId)
            .onChange(of: expanded) { next in
                if let next {
                    internalExpanded = next
                }
            }
        }
    }
}
