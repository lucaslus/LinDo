// Lindo UI iOS / macOS SwiftUI — L3 Layout: LindoQuickEntryTile (1:1 parity with Android Compose)
import SwiftUI

/// LD-QUICK-TILE: Compact grid / Bento quick-entry tile with icon, optional lock/chevron indicator,
/// title, optional subtitle, badge text or `99+` unread count, and merged VoiceOver semantics.
public struct LindoQuickEntryTile: View {
    @Environment(\.lindoTheme) private var theme

    public let title: String
    public let subtitle: String?
    public let icon: String
    public let badgeText: String?
    public let badgeCount: Int?
    public let locked: Bool
    public let accented: Bool
    public let showChevron: Bool?
    public let enabled: Bool
    public let accessibilityId: String?
    public let onClick: (() -> Void)?

    /// Creates a quick-entry Bento grid tile.
    public init(
        title: String,
        subtitle: String? = nil,
        icon: String,
        badgeText: String? = nil,
        badgeCount: Int? = nil,
        locked: Bool = false,
        accented: Bool = false,
        showChevron: Bool? = nil,
        enabled: Bool = true,
        accessibilityId: String? = nil,
        onClick: (() -> Void)? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.badgeText = badgeText
        self.badgeCount = badgeCount
        self.locked = locked
        self.accented = accented
        self.showChevron = showChevron
        self.enabled = enabled
        self.accessibilityId = accessibilityId
        self.onClick = onClick
    }

    /// Formats a merged VoiceOver label incorporating subtitle, badge count/text, and lock state.
    public var mergedAccessibilityLabel: String {
        var parts: [String] = [title]
        if let subtitle, !subtitle.isEmpty {
            parts.append(subtitle)
        }
        if let badgeCount, badgeCount > 0 {
            parts.append("\(badgeCount) 条未读")
        } else if let badgeText, !badgeText.isEmpty {
            parts.append(badgeText)
        }
        if locked {
            parts.append("需登录解锁")
        }
        return parts.joined(separator: "，")
    }

    public var body: some View {
        let p = theme.palette
        let r = p.radius(.sm)
        let shouldShowChevron = showChevron ?? (!locked && onClick != nil)
        let bg = accented ? p.activeChipBg : p.surface.subtleSurface
        let border = accented ? p.accent.opacity(0.35) : p.surface.hairline
        let iconTint = accented ? p.accent : p.surface.inkSecondary

        let hasSubtitle = !(subtitle?.isEmpty ?? true)
        let tileMinHeight: CGFloat = hasSubtitle ? 60 : 48
        let tileContent = VStack(alignment: .leading, spacing: hasSubtitle ? 6 : 4) {
            HStack(spacing: 6) {
                LindoIcon(icon, size: 18, color: iconTint)
                if !hasSubtitle {
                    Text(title)
                        .font(theme.readingFont(14, weight: .semibold))
                        .foregroundStyle(accented ? p.activeChipFg : p.surface.inkPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 0)
                if let badgeCount, badgeCount > 0 {
                    LindoBadge(kind: .count, count: badgeCount)
                } else if let badgeText, !badgeText.isEmpty {
                    LindoBadge(tone: accented ? .accent : .neutral, text: badgeText)
                }
                if locked {
                    LindoIcon("Lock", size: 13, color: p.surface.inkTertiary)
                } else if shouldShowChevron {
                    LindoIcon("ChevronRight", size: 13, color: p.surface.inkTertiary)
                }
            }

            if hasSubtitle {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(theme.readingFont(14, weight: .semibold))
                        .foregroundStyle(accented ? p.activeChipFg : p.surface.inkPrimary)
                        .lineLimit(1)
                    if let subtitle {
                        Text(subtitle)
                            .font(theme.metaFont(11.5))
                            .foregroundStyle(p.surface.inkTertiary)
                            .lineLimit(1)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, hasSubtitle ? 10 : 8)
        .frame(minWidth: LindoTokens.mobileMinHitTarget, maxWidth: .infinity, minHeight: tileMinHeight, alignment: .leading)
        .background(bg, in: RoundedRectangle(cornerRadius: r, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .stroke(border, lineWidth: LindoTokens.hairlineWidth)
        }
        .opacity(enabled ? 1.0 : 0.45)
        .contentShape(Rectangle())

        Group {
            if let onClick {
                Button(action: { if enabled { onClick() } }) {
                    tileContent
                }
                .buttonStyle(.plain)
                .disabled(!enabled)
            } else {
                tileContent
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(mergedAccessibilityLabel)
        .lindoAccessibilityId(accessibilityId)
    }
}
