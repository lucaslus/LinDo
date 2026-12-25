// Lindo UI iOS / macOS SwiftUI — L4 Overlays: LindoPopoverMenu & LindoTooltip (1:1 parity with Android Compose)
import SwiftUI

public struct LindoMenuItem: Identifiable, Sendable {
    public let id: String
    public let label: String
    public let description: String?
    public let iconName: String?
    public let shortcut: String?
    public let checked: Bool
    public let destructive: Bool
    public let enabled: Bool
    public let dividerBefore: Bool
    public let onSelect: @MainActor @Sendable () -> Void

    public init(
        id: String,
        label: String,
        description: String? = nil,
        iconName: String? = nil,
        shortcut: String? = nil,
        checked: Bool = false,
        destructive: Bool = false,
        enabled: Bool = true,
        dividerBefore: Bool = false,
        onSelect: @escaping @MainActor @Sendable () -> Void
    ) {
        self.id = id
        self.label = label
        self.description = description
        self.iconName = iconName
        self.shortcut = shortcut
        self.checked = checked
        self.destructive = destructive
        self.enabled = enabled
        self.dividerBefore = dividerBefore
        self.onSelect = onSelect
    }
}

/// LD-POPOVER: Lightweight anchored popover menu (`sm(10pt)`, `elevatedSurface`, `0.5pt` hairline),
/// supporting optional coordinate `anchorPoint` and `.lindoAccessibilityId(...)`.
/// Auto-centers rows when `description == nil`.
public struct LindoPopoverMenu<Anchor: View>: View {
    @Environment(\.lindoTheme) private var theme
    @Environment(\.lindoEscapeStack) private var escapeStack

    @Binding public var isPresented: Bool
    public let items: [LindoMenuItem]
    public let anchorPoint: CGPoint?
    public let accessibilityId: String?
    private let anchor: Anchor

    public init(
        isPresented: Binding<Bool>,
        items: [LindoMenuItem],
        anchorPoint: CGPoint? = nil,
        accessibilityId: String? = nil,
        @ViewBuilder anchor: () -> Anchor
    ) {
        self._isPresented = isPresented
        self.items = items
        self.anchorPoint = anchorPoint
        self.accessibilityId = accessibilityId
        self.anchor = anchor()
    }

    public var body: some View {
        let p = theme.palette
        let attachment: PopoverAttachmentAnchor = anchorPoint.map {
            .rect(.rect(CGRect(origin: $0, size: CGSize(width: 1, height: 1))))
        } ?? .rect(.bounds)

        anchor
            .lindoOverlayPresence(active: isPresented)
            .popover(isPresented: $isPresented, attachmentAnchor: attachment) {
                VStack(spacing: 0) {
                    ForEach(items) { item in
                        if item.dividerBefore {
                            LindoDivider(soft: true)
                        }
                        let tint: Color = item.destructive ? p.semantic.danger : (item.checked ? p.accent : p.surface.inkPrimary)
                        let hasDesc = !(item.description?.isEmpty ?? true)

                        Button(action: {
                            guard item.enabled else { return }
                            isPresented = false
                            item.onSelect()
                        }) {
                            HStack(alignment: hasDesc ? .top : .center, spacing: 10) {
                                if let iconName = item.iconName {
                                    LindoIcon(iconName, size: 16, color: tint)
                                        .padding(.top, hasDesc ? 2 : 0)
                                }
                                VStack(alignment: .leading, spacing: hasDesc ? 2 : 0) {
                                    Text(item.label)
                                        .font(theme.readingFont(14))
                                        .foregroundStyle(tint)
                                        .lineLimit(1)
                                    if hasDesc, let description = item.description {
                                        Text(description)
                                            .font(theme.metaFont(12))
                                            .foregroundStyle(p.surface.inkTertiary)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)

                                if let shortcut = item.shortcut, !shortcut.isEmpty {
                                    LindoKbd(shortcut)
                                }
                                if item.checked {
                                    LindoIcon("Check", size: 14, color: p.accent)
                                }
                            }
                            .frame(minWidth: 180, minHeight: LindoTokens.mobileMinHitTarget)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!item.enabled)
                        .opacity(item.enabled ? 1.0 : 0.45)
                    }
                }
                .padding(.vertical, 4)
                .background(p.surface.elevatedSurface)
                .environment(\.lindoTheme, theme)
                .environment(\.lindoEscapeStack, escapeStack)
                .lindoAccessibilityId(accessibilityId)
            }
    }
}

/// LD-TOOLTIP: Calm bordered tooltip bubble (`xs(6pt)` radius, optional shortcut keycap).
public struct LindoTooltip: View {
    @Environment(\.lindoTheme) private var theme

    public let text: String
    public let shortcut: String?

    public init(_ text: String, shortcut: String? = nil) {
        self.text = text
        self.shortcut = shortcut
    }

    public var body: some View {
        let p = theme.palette
        let r = p.radius(.xs)
        HStack(spacing: 6) {
            Text(text)
                .font(theme.metaFont(12))
                .foregroundStyle(p.surface.inkPrimary)
            if let shortcut, !shortcut.isEmpty {
                LindoKbd(shortcut)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(p.surface.elevatedSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
        }
    }
}
