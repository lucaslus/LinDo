// Lindo UI iOS / macOS SwiftUI — L3 Layout: LindoAccordion (1:1 parity with Android Compose — supports LD-193)
import SwiftUI

/// Collapsible section descriptor rendered inside `LindoAccordion`.
public struct LindoAccordionItem: Identifiable, Sendable, Equatable, Hashable {
    public let key: String
    public let title: String
    public let subtitle: String?
    public let summaryText: String?
    public let badgeText: String?
    public let disabled: Bool
    public var id: String { key }

    /// Creates an accordion section item.
    public init(
        key: String,
        title: String,
        subtitle: String? = nil,
        summaryText: String? = nil,
        badgeText: String? = nil,
        disabled: Bool = false
    ) {
        self.key = key
        self.title = title
        self.subtitle = subtitle
        self.summaryText = summaryText
        self.badgeText = badgeText
        self.disabled = disabled
    }
}

/// LD-ACCORDION: Flat hairline-separated multi/single-expandable accordion supporting both controlled
/// (`expandedKeys`) and uncontrolled (`defaultExpandedKeys`) expansion, plain-text FAQ summaries, and
/// generic zero-`AnyView` `itemContent` slots for nested settings groups (`LD-193`).
public struct LindoAccordion<ItemContent: View>: View {
    @Environment(\.lindoTheme) private var theme
    @State private var innerExpandedKeys: Set<String>

    public let items: [LindoAccordionItem]
    public let expandedKeys: Set<String>?
    public let defaultExpandedKeys: Set<String>
    public let onExpandedKeysChange: ((Set<String>) -> Void)?
    public let allowMultiple: Bool
    public let showDividers: Bool
    public let accessibilityId: String?
    private let hasItemContent: Bool
    private let itemContent: ((LindoAccordionItem) -> ItemContent)?

    /// Creates an accordion with a custom per-item expanded body slot.
    public init(
        items: [LindoAccordionItem],
        expandedKeys: Set<String>? = nil,
        defaultExpandedKeys: Set<String> = [],
        onExpandedKeysChange: ((Set<String>) -> Void)? = nil,
        allowMultiple: Bool = true,
        showDividers: Bool = true,
        accessibilityId: String? = nil,
        @ViewBuilder itemContent: @escaping (LindoAccordionItem) -> ItemContent
    ) {
        self.items = items
        self.expandedKeys = expandedKeys
        self.defaultExpandedKeys = defaultExpandedKeys
        self._innerExpandedKeys = State(initialValue: expandedKeys ?? defaultExpandedKeys)
        self.onExpandedKeysChange = onExpandedKeysChange
        self.allowMultiple = allowMultiple
        self.showDividers = showDividers
        self.accessibilityId = accessibilityId
        self.hasItemContent = ItemContent.self != EmptyView.self
        self.itemContent = itemContent
    }

    /// Creates an accordion rendering each item's `summaryText` when expanded.
    public init(
        items: [LindoAccordionItem],
        expandedKeys: Set<String>? = nil,
        defaultExpandedKeys: Set<String> = [],
        onExpandedKeysChange: ((Set<String>) -> Void)? = nil,
        allowMultiple: Bool = true,
        showDividers: Bool = true,
        accessibilityId: String? = nil
    ) where ItemContent == EmptyView {
        self.items = items
        self.expandedKeys = expandedKeys
        self.defaultExpandedKeys = defaultExpandedKeys
        self._innerExpandedKeys = State(initialValue: expandedKeys ?? defaultExpandedKeys)
        self.onExpandedKeysChange = onExpandedKeysChange
        self.allowMultiple = allowMultiple
        self.showDividers = showDividers
        self.accessibilityId = accessibilityId
        self.hasItemContent = false
        self.itemContent = nil
    }

    /// Pure toggle transition helper supporting both `allowMultiple = true` and exclusive single-item expansion.
    public static func togglingKey(_ key: String, in current: Set<String>, allowMultiple: Bool) -> Set<String> {
        if current.contains(key) {
            var next = current
            next.remove(key)
            return next
        }
        if allowMultiple {
            var next = current
            next.insert(key)
            return next
        }
        return [key]
    }

    private var activeExpandedKeys: Set<String> {
        expandedKeys ?? innerExpandedKeys
    }

    private func toggle(_ key: String) {
        let next = Self.togglingKey(key, in: activeExpandedKeys, allowMultiple: allowMultiple)
        let apply = {
            if expandedKeys == nil {
                innerExpandedKeys = next
            }
            onExpandedKeysChange?(next)
        }
        if theme.reduceMotion {
            apply()
        } else {
            withAnimation(.easeOut(duration: LindoTokens.motionNormalSeconds)) {
                apply()
            }
        }
    }

    public var body: some View {
        let p = theme.palette
        let currentKeys = activeExpandedKeys

        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                if showDividers && idx > 0 {
                    LindoDivider(soft: true)
                }
                let isExpanded = currentKeys.contains(item.key)
                let hasSub = !(item.subtitle?.isEmpty ?? true)

                VStack(alignment: .leading, spacing: 0) {
                    Button(action: {
                        guard !item.disabled else { return }
                        toggle(item.key)
                    }) {
                        HStack(alignment: hasSub ? .top : .center, spacing: 10) {
                            VStack(alignment: .leading, spacing: hasSub ? 2 : 0) {
                                HStack(spacing: 6) {
                                    Text(item.title)
                                        .font(theme.readingFont(15, weight: .medium))
                                        .foregroundStyle(p.surface.inkPrimary)
                                        .lineLimit(2)
                                    if let badgeText = item.badgeText, !badgeText.isEmpty {
                                        LindoBadge(tone: .accent, text: badgeText)
                                    }
                                }
                                if hasSub, let subtitle = item.subtitle {
                                    Text(subtitle)
                                        .font(theme.metaFont(12))
                                        .foregroundStyle(p.surface.inkTertiary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            LindoIcon(
                                isExpanded ? "ChevronUp" : "ChevronDown",
                                size: 14,
                                color: p.surface.inkTertiary
                            )
                            .padding(.top, hasSub ? 3 : 0)
                        }
                        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.settingRowMinHeight)
                        .padding(.horizontal, LindoTokens.pageHorizontalPadding)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(item.disabled)
                    .opacity(item.disabled ? 0.45 : 1.0)
                    .accessibilityLabel(item.title)
                    .accessibilityValue(isExpanded ? "已展开" : "已收起")
                    .lindoAccessibilityId(item.key.isEmpty ? nil : "lindo.accordion.item.\(item.key)")

                    if isExpanded {
                        VStack(alignment: .leading, spacing: 8) {
                            if hasItemContent, let itemContent {
                                itemContent(item)
                            } else if let summaryText = item.summaryText, !summaryText.isEmpty {
                                Text(summaryText)
                                    .font(theme.readingFont(13.5))
                                    .foregroundStyle(p.surface.inkSecondary)
                                    .lineSpacing(4)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, LindoTokens.pageHorizontalPadding)
                        .padding(.bottom, 12)
                        .transition(theme.reduceMotion ? .identity : .opacity)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lindoAccessibilityId(accessibilityId)
    }
}
