// Lindo UI iOS / macOS SwiftUI — L5 Patterns: LindoReactionPicker (LD-REACTION-PICKER, Wave 3 P2)
import SwiftUI

/// Descriptor for a single quick-reaction option in `LindoReactionPicker`.
public struct LindoReactionOption: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let emoji: String
    public let label: String?
    public let imageUrl: String?
    public let count: Int?

    /// Creates a reaction option.
    public init(
        id: String,
        emoji: String,
        label: String? = nil,
        imageUrl: String? = nil,
        count: Int? = nil
    ) {
        self.id = id
        self.emoji = emoji
        self.label = label
        self.imageUrl = imageUrl
        self.count = count
    }
}

/// LD-REACTION-PICKER: Horizontal scrollable quick-reaction pill tray (`elevatedSurface` + `hairline` +
/// pill radius, lightweight `0`), supporting optional custom `glyphContent` slot, selected accent state,
/// tabular counts, and `>= 44×44pt` touch targets.
public struct LindoReactionPicker<GlyphContent: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let options: [LindoReactionOption]
    public let selectedId: String?
    public let onSelect: (LindoReactionOption) -> Void
    public let onClose: (() -> Void)?
    public let ariaLabel: String
    public let accessibilityId: String?

    private let hasGlyphContent: Bool
    private let glyphContent: ((LindoReactionOption) -> GlyphContent)?

    /// Creates a quick-reaction picker with a custom per-option `glyphContent` renderer.
    public init(
        options: [LindoReactionOption],
        selectedId: String? = nil,
        onSelect: @escaping (LindoReactionOption) -> Void,
        onClose: (() -> Void)? = nil,
        ariaLabel: String = "快捷表态",
        accessibilityId: String? = nil,
        @ViewBuilder glyphContent: @escaping (LindoReactionOption) -> GlyphContent
    ) {
        self.options = options
        self.selectedId = selectedId
        self.onSelect = onSelect
        self.onClose = onClose
        self.ariaLabel = ariaLabel
        self.accessibilityId = accessibilityId
        self.hasGlyphContent = GlyphContent.self != EmptyView.self
        self.glyphContent = glyphContent
    }

    /// Creates a standard quick-reaction picker rendering emoji text or `imageUrl` thumbnails.
    public init(
        options: [LindoReactionOption],
        selectedId: String? = nil,
        onSelect: @escaping (LindoReactionOption) -> Void,
        onClose: (() -> Void)? = nil,
        ariaLabel: String = "快捷表态",
        accessibilityId: String? = nil
    ) where GlyphContent == EmptyView {
        self.options = options
        self.selectedId = selectedId
        self.onSelect = onSelect
        self.onClose = onClose
        self.ariaLabel = ariaLabel
        self.accessibilityId = accessibilityId
        self.hasGlyphContent = false
        self.glyphContent = nil
    }

    /// Merged VoiceOver label combining option label/emoji, optional count, and selection state.
    public static func accessibilityLabel(for option: LindoReactionOption, selected: Bool) -> String {
        var parts = [(option.label?.isEmpty == false ? option.label : nil) ?? option.emoji]
        if let count = option.count, count > 0 {
            parts.append("\(count)")
        }
        if selected {
            parts.append("已选")
        }
        return parts.joined(separator: "，")
    }

    @ViewBuilder
    private func glyphView(for option: LindoReactionOption) -> some View {
        if hasGlyphContent, let glyphContent {
            glyphContent(option)
        } else if let imageUrl = option.imageUrl, let url = URL(string: imageUrl) {
            AsyncImage(url: url) { phase in
                if case .success(let img) = phase {
                    img.resizable().scaledToFit()
                } else {
                    Text(option.emoji).font(theme.readingFont(18))
                }
            }
            .frame(width: 20, height: 20)
        } else {
            Text(option.emoji)
                .font(theme.readingFont(18))
        }
    }

    public var body: some View {
        let p = theme.palette
        let trayRadius = p.radius(.pill)

        HStack(spacing: 2) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(options) { option in
                        let isSelected = option.id == selectedId
                        let itemRadius = p.radius(.pill)

                        Button(action: { onSelect(option) }) {
                            HStack(spacing: 4) {
                                glyphView(for: option)
                                if let count = option.count, count > 0 {
                                    Text("\(count)")
                                        .font(theme.metaFont(12, weight: isSelected ? .semibold : .regular).monospacedDigit())
                                        .foregroundStyle(isSelected ? p.activeChipFg : p.surface.inkSecondary)
                                        .lineLimit(1)
                                }
                            }
                            .padding(.horizontal, (option.count ?? 0) > 0 ? 10 : 8)
                            .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                            .background(
                                isSelected ? p.activeChipBg : .clear,
                                in: RoundedRectangle(cornerRadius: itemRadius, style: .continuous)
                            )
                            .overlay {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: itemRadius, style: .continuous)
                                        .stroke(p.accent.opacity(0.45), lineWidth: 0.6)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Self.accessibilityLabel(for: option, selected: isSelected))
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 6)
            }

            if let onClose {
                LindoDivider(vertical: true, soft: true)
                    .frame(height: 22)
                LindoIconButton(
                    iconName: "Close",
                    label: "关闭\(ariaLabel)",
                    size: .sm,
                    action: onClose
                )
            }
        }
        .padding(.vertical, 3)
        .padding(.trailing, onClose == nil ? 0 : 2)
        .background(
            p.surface.subtleSurface,
            in: RoundedRectangle(cornerRadius: trayRadius, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: trayRadius, style: .continuous)
                .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
        }
        .shadow(color: p.semantic.scrimModal.opacity(p.isLightweight ? 0 : 0.14), radius: 8, y: 2)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ariaLabel)
        .lindoAccessibilityId(accessibilityId)
    }
}
