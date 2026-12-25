// Lindo UI iOS / macOS SwiftUI — L5 Patterns: LindoTocPanel (1:1 parity with Android Compose)
import SwiftUI

/// Heading entry descriptor for `LindoTocPanel` (clamped to `H1...H4`).
public struct LindoTocHeading: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let text: String
    public let level: Int
    public let floorNumber: Int?

    /// Creates a table-of-contents heading item with `level` clamped to `1...4`.
    public init(
        id: String,
        text: String,
        level: Int = 1,
        floorNumber: Int? = nil
    ) {
        self.id = id
        self.text = text
        self.level = min(4, max(1, level))
        self.floorNumber = floorNumber
    }
}

/// LD-TOC-PANEL: Hierarchical H1–H4 table-of-contents outline panel with active accent rail,
/// jump callbacks, `>= 44×44pt` rows, and restrained `LindoEmptyState` when empty.
public struct LindoTocPanel: View {
    @Environment(\.lindoTheme) private var theme

    public let headings: [LindoTocHeading]
    public let activeId: String?
    public let title: String
    public let emptyTitle: String
    public let accessibilityId: String?
    public let onSelect: (LindoTocHeading) -> Void
    public let onClose: (() -> Void)?

    /// Creates a table-of-contents outline panel.
    public init(
        headings: [LindoTocHeading],
        activeId: String? = nil,
        title: String = "目录大纲",
        emptyTitle: String = "当前帖子暂无标题目录",
        accessibilityId: String? = nil,
        onSelect: @escaping (LindoTocHeading) -> Void,
        onClose: (() -> Void)? = nil
    ) {
        self.headings = headings
        self.activeId = activeId
        self.title = title
        self.emptyTitle = emptyTitle
        self.accessibilityId = accessibilityId
        self.onSelect = onSelect
        self.onClose = onClose
    }

    public var body: some View {
        let p = theme.palette
        let r = p.radius(.sm)

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                LindoIcon("BookOpen", size: 15, color: p.accent)
                Text(title)
                    .font(theme.readingFont(14.5, weight: .semibold))
                    .foregroundStyle(p.surface.inkPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let onClose {
                    LindoIconButton(iconName: "Close", label: "关闭目录", size: .sm, action: onClose)
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, onClose != nil ? 4 : 14)
            .padding(.vertical, 8)

            LindoDivider(soft: true)

            if headings.isEmpty {
                LindoEmptyState(emptyTitle, iconName: "BookOpen", compact: true)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(headings.enumerated()), id: \.element.id) { idx, heading in
                            if idx > 0 {
                                LindoDivider(soft: true)
                            }
                            let active = heading.id == activeId
                            let indent = CGFloat(min(4, max(1, heading.level)) - 1) * 12

                            Button(action: { onSelect(heading) }) {
                                ZStack(alignment: .leading) {
                                    HStack(spacing: 8) {
                                        Text(heading.text)
                                            .font(theme.readingFont(heading.level == 1 ? 14 : 13.5, weight: active ? .semibold : .regular))
                                            .foregroundStyle(active ? p.accent : p.surface.inkPrimary)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                            .frame(maxWidth: .infinity, alignment: .leading)

                                        if let floorNumber = heading.floorNumber, floorNumber > 0 {
                                            Text("#\(floorNumber)")
                                                .font(theme.metaFont(11.5).monospacedDigit())
                                                .foregroundStyle(p.surface.inkTertiary)
                                                .lineLimit(1)
                                        }
                                    }
                                    .padding(.leading, 14 + indent)
                                    .padding(.trailing, 14)
                                    .padding(.vertical, 8)
                                    .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)

                                    if active {
                                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                                            .fill(p.accent)
                                            .frame(width: 2.5)
                                            .padding(.vertical, 8)
                                    }
                                }
                                .background(active ? p.surface.selectedRowBg : .clear)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(heading.floorNumber.map { "\(heading.text)，第 \($0) 楼" } ?? heading.text)
                            .accessibilityAddTraits(active ? [.isSelected] : [])
                        }
                    }
                }
                .frame(maxHeight: 360)
            }
        }
        .background(p.surface.elevatedSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
        }
        .lindoAccessibilityId(accessibilityId)
    }
}
