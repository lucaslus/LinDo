// Lindo UI iOS / macOS SwiftUI — L2 Forms: LindoSuggestionStrip (1:1 parity with Android Compose)
import SwiftUI

/// Trigger category for suggestions in `LindoSuggestionStrip`.
public enum LindoSuggestionKind: String, Sendable, Equatable, Hashable, CaseIterable {
    case mention
    case emoji
    case command
    case custom
}

/// Visual presentation mode for `LindoSuggestionStrip`.
public enum LindoSuggestionPresentation: String, Sendable, Equatable, Hashable, CaseIterable {
    case popover
    case strip
}

/// Suggestion candidate descriptor rendered by `LindoSuggestionStrip`.
public struct LindoSuggestionItem: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let label: String
    public let secondary: String?
    public let avatarSrc: String?
    public let badgeText: String?
    public let kind: LindoSuggestionKind

    /// Creates a suggestion candidate item.
    public init(
        id: String,
        label: String,
        secondary: String? = nil,
        avatarSrc: String? = nil,
        badgeText: String? = nil,
        kind: LindoSuggestionKind = .custom
    ) {
        self.id = id
        self.label = label
        self.secondary = secondary
        self.avatarSrc = avatarSrc
        self.badgeText = badgeText
        self.kind = kind
    }
}

/// LD-SUGGESTION-STRIP: Unified `@mention`, `:emoji:`, and `/` command suggestion strip (mobile default)
/// or elevated vertical listbox (`popover`), enforcing `>= 44×44pt` touch targets on every candidate.
public struct LindoSuggestionStrip: View {
    @Environment(\.lindoTheme) private var theme

    public let open: Bool?
    public let items: [LindoSuggestionItem]
    public let activeIndex: Int
    public let presentation: LindoSuggestionPresentation
    public let anchorPoint: CGPoint?
    public let loading: Bool
    public let ariaLabel: String
    public let accessibilityId: String?
    public let onSelect: (LindoSuggestionItem) -> Void
    public let onActiveIndexChange: ((Int) -> Void)?
    public let onDismiss: (() -> Void)?

    /// Creates a suggestion strip or popover candidate list.
    public init(
        open: Bool? = nil,
        items: [LindoSuggestionItem],
        activeIndex: Int = 0,
        presentation: LindoSuggestionPresentation = .strip,
        anchorPoint: CGPoint? = nil,
        loading: Bool = false,
        ariaLabel: String = "输入建议",
        accessibilityId: String? = nil,
        onSelect: @escaping (LindoSuggestionItem) -> Void,
        onActiveIndexChange: ((Int) -> Void)? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        self.open = open
        self.items = items
        self.activeIndex = activeIndex
        self.presentation = presentation
        self.anchorPoint = anchorPoint
        self.loading = loading
        self.ariaLabel = ariaLabel
        self.accessibilityId = accessibilityId
        self.onSelect = onSelect
        self.onActiveIndexChange = onActiveIndexChange
        self.onDismiss = onDismiss
    }

    private var isVisible: Bool {
        open ?? (!items.isEmpty || loading)
    }

    @ViewBuilder
    private func leadingVisual(for item: LindoSuggestionItem) -> some View {
        let p = theme.palette
        switch item.kind {
        case .mention:
            LindoAvatar(
                name: item.label,
                username: item.label,
                autoSiteRules: false,
                size: 20,
                imageURL: item.avatarSrc.flatMap { $0.isEmpty ? nil : URL(string: $0) }
            )
        case .emoji:
            LindoIcon("Smile", size: 14, color: p.accent)
        case .command:
            LindoIcon("Terminal", size: 14, color: p.accent)
        case .custom:
            EmptyView()
        }
    }

    public var body: some View {
        if isVisible {
            let p = theme.palette
            let r = p.radius(.sm)

            Group {
                if presentation == .popover {
                    VStack(spacing: 0) {
                        if loading {
                            HStack(spacing: 8) {
                                LindoSpinner(size: 14, color: p.surface.inkSecondary)
                                Text("正在匹配建议…")
                                    .font(theme.metaFont(12))
                                    .foregroundStyle(p.surface.inkSecondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: LindoTokens.mobileMinHitTarget)
                            .padding(.horizontal, 12)
                        } else {
                            ScrollView {
                                VStack(spacing: 0) {
                                    ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                                        if idx > 0 { LindoDivider(soft: true) }
                                        let active = idx == activeIndex
                                        Button(action: {
                                            onActiveIndexChange?(idx)
                                            onSelect(item)
                                        }) {
                                            HStack(spacing: 8) {
                                                leadingVisual(for: item)
                                                VStack(alignment: .leading, spacing: 1) {
                                                    Text(item.label)
                                                        .font(theme.metaFont(13, weight: active ? .semibold : .medium))
                                                        .foregroundStyle(active ? p.activeChipFg : p.surface.inkPrimary)
                                                        .lineLimit(1)
                                                    if let secondary = item.secondary, !secondary.isEmpty {
                                                        Text(secondary)
                                                            .font(theme.metaFont(11.5))
                                                            .foregroundStyle(p.surface.inkTertiary)
                                                            .lineLimit(1)
                                                    }
                                                }
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                if let badgeText = item.badgeText, !badgeText.isEmpty {
                                                    LindoBadge(tone: active ? .accent : .neutral, text: badgeText)
                                                }
                                            }
                                            .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(active ? p.surface.selectedRowBg : .clear)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityAddTraits(active ? [.isSelected] : [])
                                    }
                                }
                            }
                            .frame(maxHeight: 240)
                        }
                    }
                    .background(p.surface.elevatedSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: r, style: .continuous)
                            .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                    }
                } else {
                    HStack(spacing: 4) {
                        if loading {
                            HStack(spacing: 6) {
                                LindoSpinner(size: 13, color: p.surface.inkSecondary)
                                Text("加载中…")
                                    .font(theme.metaFont(12))
                                    .foregroundStyle(p.surface.inkSecondary)
                            }
                            .padding(.horizontal, 10)
                            .frame(minHeight: LindoTokens.mobileMinHitTarget)
                        } else {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                                        let active = idx == activeIndex
                                        Button(action: {
                                            onActiveIndexChange?(idx)
                                            onSelect(item)
                                        }) {
                                            HStack(spacing: 5) {
                                                leadingVisual(for: item)
                                                Text(item.label)
                                                    .font(theme.metaFont(12.5, weight: active ? .semibold : .medium))
                                                    .foregroundStyle(active ? p.activeChipFg : p.surface.inkPrimary)
                                                    .lineLimit(1)
                                                if let secondary = item.secondary, !secondary.isEmpty {
                                                    Text(secondary)
                                                        .font(theme.metaFont(11.5))
                                                        .foregroundStyle(p.surface.inkTertiary)
                                                        .lineLimit(1)
                                                }
                                            }
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(
                                                active ? p.activeChipBg : p.surface.subtleSurface,
                                                in: RoundedRectangle(cornerRadius: p.radius(.xs), style: .continuous)
                                            )
                                            .overlay {
                                                RoundedRectangle(cornerRadius: p.radius(.xs), style: .continuous)
                                                    .stroke(active ? p.accent.opacity(0.35) : p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                                            }
                                            .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityAddTraits(active ? [.isSelected] : [])
                                    }
                                }
                                .padding(.horizontal, 8)
                            }
                        }

                        if let onDismiss {
                            LindoIconButton(iconName: "Close", label: "关闭建议", size: .sm, action: onDismiss)
                        }
                    }
                    .background(p.surface.elevatedSurface)
                    .overlay(alignment: .top) { LindoDivider(soft: true) }
                    .overlay(alignment: .bottom) { LindoDivider(soft: true) }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(ariaLabel)
            .lindoAccessibilityId(accessibilityId)
        }
    }
}
