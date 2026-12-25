// Lindo UI iOS / macOS SwiftUI — L4 Overlays: LindoNewItemsPill (1:1 parity with Android Compose — fixes LD-224)
import SwiftUI

/// Arrow direction for `LindoNewItemsPill`.
public enum LindoNewItemsDirection: String, Sendable, Equatable, Hashable, CaseIterable {
    case up
    case down
}

/// Visual tone for `LindoNewItemsPill`.
public enum LindoNewItemsTone: String, Sendable, Equatable, Hashable, CaseIterable {
    case accent
    case neutral
}

/// LD-NEW-ITEMS-PILL: Floating new-items / jump-to-latest / back-to-top capsule with explicit `bottomClearance`
/// safe-zone avoidance (`LD-224`) and seamless `LindoOverlayStack` integration.
///
/// HARD REDLINE #6: Uses crisp solid `elevatedSurface` + `hairline` — NEVER frosted glass blur.
public struct LindoNewItemsPill: View {
    @Environment(\.lindoTheme) private var theme

    public let visible: Bool
    public let label: String
    public let count: Int?
    public let direction: LindoNewItemsDirection
    public let tone: LindoNewItemsTone
    public let bottomClearance: CGFloat
    public let accessibilityId: String?
    public let onClick: () -> Void
    public let onDismiss: (() -> Void)?

    /// Creates a floating new-items / jump-to-latest pill.
    public init(
        visible: Bool = true,
        label: String,
        count: Int? = nil,
        direction: LindoNewItemsDirection = .up,
        tone: LindoNewItemsTone = .accent,
        bottomClearance: CGFloat = 0,
        accessibilityId: String? = nil,
        onClick: @escaping () -> Void,
        onDismiss: (() -> Void)? = nil
    ) {
        self.visible = visible
        self.label = label
        self.count = count
        self.direction = direction
        self.tone = tone
        self.bottomClearance = max(0, bottomClearance)
        self.accessibilityId = accessibilityId
        self.onClick = onClick
        self.onDismiss = onDismiss
    }

    /// Formats a merged VoiceOver label incorporating optional `count`.
    public var mergedAccessibilityLabel: String {
        if let count, count > 0 {
            return "\(label)，\(count) 条"
        }
        return label
    }

    public var body: some View {
        if visible {
            let p = theme.palette
            let fg: Color = tone == .accent ? p.accent : p.surface.inkPrimary
            let iconName = direction == .up ? "ChevronUp" : "ChevronDown"
            let cornerRadius: CGFloat = p.isLightweight ? 0 : p.radius(.pill)
            let pillShape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

            HStack(spacing: 0) {
                Button(action: onClick) {
                    HStack(spacing: 5) {
                        LindoIcon(iconName, size: 13.5, color: fg)
                        Text(label)
                            .font(theme.metaFont(12.5, weight: .semibold))
                            .foregroundStyle(fg)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        if let count, count > 0 {
                            Text("· \(LindoBadge.formattedCount(count))")
                                .font(theme.metaFont(12, weight: .semibold).monospacedDigit())
                                .foregroundStyle(fg)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .padding(.leading, 14)
                    .padding(.trailing, onDismiss != nil ? 6 : 14)
                    .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(mergedAccessibilityLabel)

                if let onDismiss {
                    LindoDivider(vertical: true)
                        .frame(height: 14)
                    Button(action: onDismiss) {
                        LindoIcon("Close", size: 12, color: p.surface.inkTertiary, accessibilityLabel: "关闭提示")
                            .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .background {
                pillShape
                    .fill(p.surface.elevatedSurface)
                    .padding(.vertical, 5)
            }
            .overlay {
                pillShape
                    .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                    .padding(.vertical, 5)
            }
            .shadow(color: p.semantic.scrimModal.opacity(p.isLightweight ? 0 : 0.16), radius: 8, y: 2)
            .padding(.bottom, bottomClearance)
            .lindoAccessibilityId(accessibilityId)
            .transition(theme.reduceMotion ? .identity : .opacity.combined(with: .move(edge: .bottom)))
        }
    }
}
