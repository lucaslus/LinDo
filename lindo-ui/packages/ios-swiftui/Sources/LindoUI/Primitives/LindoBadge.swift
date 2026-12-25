// Lindo UI iOS / macOS SwiftUI — L1 Primitives: LindoBadge & LindoChip (1:1 parity with Android Compose)
import SwiftUI

public enum LindoBadgeKind: String, Sendable, Hashable {
    case dot, count, trustLevel, semantic
}

public enum LindoBadgeTone: String, Sendable, Hashable {
    case neutral, accent, success, warning, danger, info
}

/// LD-BADGE: Unread dot, 99+ count, unified `Lv.N` trust level, and semantic pill with merged accessibility semantics.
public struct LindoBadge: View {
    @Environment(\.lindoTheme) private var theme

    public let kind: LindoBadgeKind
    public let tone: LindoBadgeTone
    public let count: Int
    public let maxCount: Int
    public let level: Int
    public let text: String?
    public let iconName: String?
    /// Optional UI automation identifier exposed via `.lindoAccessibilityId(...)`.
    public let accessibilityId: String?

    /// Creates a canonical Lindo badge.
    public init(
        kind: LindoBadgeKind = .semantic,
        tone: LindoBadgeTone = .neutral,
        count: Int = 0,
        maxCount: Int = 99,
        level: Int = 0,
        text: String? = nil,
        iconName: String? = nil,
        accessibilityId: String? = nil
    ) {
        self.kind = kind
        self.tone = tone
        self.count = count
        self.maxCount = max(1, maxCount)
        self.level = level
        self.text = text
        self.iconName = iconName
        self.accessibilityId = accessibilityId
    }

    /// Formats an unread count capped at `maxCount+` (default `"99+"`).
    public static func formattedCount(_ count: Int, maxCount: Int = 99) -> String {
        let safeMax = max(1, maxCount)
        let safeCount = max(0, count)
        return safeCount > safeMax ? "\(safeMax)+" : "\(safeCount)"
    }

    /// Contextual screen-reader description merging count/level semantics.
    public var mergedAccessibilityLabel: String {
        switch kind {
        case .dot:
            return "未读"
        case .count:
            return "\(max(0, count)) 条未读"
        case .trustLevel:
            return "信任等级 Lv.\(max(0, level))"
        case .semantic:
            return text ?? ""
        }
    }

    private var semanticColors: (bg: Color, fg: Color) {
        let p = theme.palette
        switch tone {
        case .accent: return (p.activeChipBg, p.activeChipFg)
        case .success: return (p.semantic.successBg, p.semantic.success)
        case .warning: return (p.semantic.warningBg, p.semantic.warning)
        case .danger: return (p.semantic.dangerBg, p.semantic.danger)
        case .info: return (p.semantic.infoBg, p.semantic.info)
        case .neutral: return (p.surface.subtleSurface, p.surface.inkSecondary)
        }
    }

    public var body: some View {
        let p = theme.palette
        Group {
            switch kind {
            case .dot:
                Circle()
                    .fill(tone == .accent ? p.accent : p.semantic.unreadDot)
                    .frame(width: 7, height: 7)
            case .count:
                Text(Self.formattedCount(count, maxCount: maxCount))
                    .font(theme.metaFont(11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(p.semantic.unreadBadgeFg)
                    .lineLimit(1)
                    .padding(.horizontal, 5)
                    .frame(minWidth: 18, minHeight: 18)
                    .background(p.unreadBadgeBg, in: Capsule())
            case .trustLevel:
                let r = p.radius(.xs)
                Text("Lv.\(max(0, level))")
                    .font(theme.metaFont(11.5, weight: .medium))
                    .foregroundStyle(p.surface.inkSecondary)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(p.surface.subtleSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: r, style: .continuous)
                            .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                    }
            case .semantic:
                let colors = semanticColors
                let r = p.radius(.xs)
                HStack(spacing: 4) {
                    if let iconName {
                        LindoIcon(iconName, size: 12, color: colors.fg)
                    }
                    if let text, !text.isEmpty {
                        Text(text)
                            .font(theme.metaFont(11.5, weight: .medium))
                            .foregroundStyle(colors.fg)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(colors.bg, in: RoundedRectangle(cornerRadius: r, style: .continuous))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(mergedAccessibilityLabel)
        .lindoAccessibilityId(accessibilityId)
    }
}

/// LD-CHIP: Uniform `xs(6pt)` / lightweight `0pt` radius interactive chip with optional leading `dotColor`.
public struct LindoChip: View {
    @Environment(\.lindoTheme) private var theme

    public let label: String
    public let iconName: String?
    /// Optional 6pt leading color dot (e.g. category or status dot).
    public let dotColor: Color?
    public let selected: Bool
    public let showCheckWhenSelected: Bool
    public let enabled: Bool
    /// Optional UI automation identifier exposed via `.lindoAccessibilityId(...)`.
    public let accessibilityId: String?
    public let onClick: (() -> Void)?
    public let onRemove: (() -> Void)?

    public init(
        _ label: String,
        iconName: String? = nil,
        dotColor: Color? = nil,
        selected: Bool = false,
        showCheckWhenSelected: Bool = false,
        enabled: Bool = true,
        accessibilityId: String? = nil,
        onClick: (() -> Void)? = nil,
        onRemove: (() -> Void)? = nil
    ) {
        self.label = label
        self.iconName = iconName
        self.dotColor = dotColor
        self.selected = selected
        self.showCheckWhenSelected = showCheckWhenSelected
        self.enabled = enabled
        self.accessibilityId = accessibilityId
        self.onClick = onClick
        self.onRemove = onRemove
    }

    public var body: some View {
        let p = theme.palette
        let fg = selected ? p.activeChipFg : p.surface.inkSecondary
        let bg = selected ? p.activeChipBg : p.surface.subtleSurface
        let border = selected ? p.accent.opacity(0.34) : p.surface.hairline
        let r = p.radius(.xs)

        let labelPart = HStack(spacing: 4) {
            if let dotColor {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6, height: 6)
            }
            if selected && showCheckWhenSelected {
                LindoIcon("Check", size: 12, color: fg)
            } else if let iconName {
                LindoIcon(iconName, size: 12, color: fg)
            }
            Text(label)
                .font(theme.metaFont(12, weight: .medium))
                .foregroundStyle(fg)
                .lineLimit(1)
        }

        let pill = HStack(spacing: 4) {
            if let onClick, onRemove != nil {
                Button(action: { if enabled { onClick() } }) {
                    labelPart
                        .frame(minHeight: LindoTokens.mobileMinHitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!enabled)
            } else {
                labelPart
            }
            if let onRemove {
                Button(action: {
                    if enabled { onRemove() }
                }) {
                    LindoIcon("Close", size: 11, color: fg)
                        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!enabled)
                .accessibilityLabel("移除 \(label)")
            }
        }
        .frame(minHeight: 28)
        .padding(.leading, 8)
        .padding(.trailing, onRemove != nil ? 4 : 8)
        .padding(.vertical, 3)
        .background(bg, in: RoundedRectangle(cornerRadius: r, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .stroke(border, lineWidth: LindoTokens.hairlineWidth)
        }
        .opacity(enabled ? 1.0 : 0.45)

        Group {
            if let onClick, onRemove == nil {
                Button(action: { if enabled { onClick() } }) {
                    pill
                        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!enabled)
            } else if onRemove != nil {
                pill.frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
            } else {
                pill
            }
        }
        .lindoAccessibilityId(accessibilityId)
    }
}
