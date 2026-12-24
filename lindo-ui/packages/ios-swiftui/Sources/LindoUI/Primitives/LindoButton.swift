// Lindo UI iOS / macOS SwiftUI — L1 Primitives: LindoButton & LindoIconButton (1:1 parity with Android Compose)
import SwiftUI

public enum LindoButtonVariant: String, Sendable, Hashable {
    case primary, tonal, ghost, danger, dangerSolid
}

public enum LindoButtonSize: String, Sendable, Hashable {
    case sm, md
}

/// LD-BTN: Canonical Lindo Button (`xs(6pt)` / lightweight `0pt`, `>= 44pt` hit target, single-line protection, linear spinner).
public struct LindoButton: View {
    @Environment(\.lindoTheme) private var theme

    public let text: String
    public let variant: LindoButtonVariant
    public let size: LindoButtonSize
    public let leadingIcon: String?
    public let trailingIcon: String?
    public let loading: Bool
    public let enabled: Bool
    public let fullWidth: Bool
    /// Optional UI automation identifier exposed via `.accessibilityIdentifier(...)`.
    public let accessibilityId: String?
    public let action: () -> Void

    public init(
        _ text: String,
        variant: LindoButtonVariant = .tonal,
        size: LindoButtonSize = .md,
        leadingIcon: String? = nil,
        trailingIcon: String? = nil,
        loading: Bool = false,
        enabled: Bool = true,
        fullWidth: Bool = false,
        accessibilityId: String? = nil,
        action: @escaping () -> Void
    ) {
        self.text = text
        self.variant = variant
        self.size = size
        self.leadingIcon = leadingIcon
        self.trailingIcon = trailingIcon
        self.loading = loading
        self.enabled = enabled
        self.fullWidth = fullWidth
        self.accessibilityId = accessibilityId
        self.action = action
    }

    private var isInteractive: Bool { enabled && !loading }

    private var bgColor: Color {
        let p = theme.palette
        switch variant {
        case .primary: return p.publishBg
        case .tonal: return p.surface.subtleSurface
        case .ghost: return .clear
        case .danger: return p.semantic.dangerBg
        case .dangerSolid: return p.semantic.danger
        }
    }

    private var fgColor: Color {
        let p = theme.palette
        switch variant {
        case .primary: return p.publishFg
        case .tonal, .ghost: return p.surface.inkPrimary
        case .danger: return p.semantic.danger
        case .dangerSolid: return p.semantic.onDanger
        }
    }

    private var borderColor: Color? {
        let p = theme.palette
        switch variant {
        case .tonal: return p.surface.hairline
        case .danger: return p.semantic.dangerBorder
        default: return nil
        }
    }

    public var body: some View {
        let radius = theme.palette.radius(.xs)
        Button(action: {
            if isInteractive { action() }
        }) {
            HStack(spacing: 6) {
                if loading {
                    LindoSpinner(size: 14, color: fgColor)
                } else if let leadingIcon {
                    LindoIcon(leadingIcon, size: 15, color: fgColor)
                }
                Text(text)
                    .font(theme.chromeFont(13.5, weight: .medium))
                    .foregroundStyle(fgColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if !loading, let trailingIcon {
                    LindoIcon(trailingIcon, size: 15, color: fgColor)
                }
            }
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: size == .sm ? 32 : 36)
            .padding(.horizontal, size == .sm ? 10 : 14)
            .padding(.vertical, size == .sm ? 6 : 8)
            .background(bgColor, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                if let borderColor {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .stroke(borderColor, lineWidth: LindoTokens.hairlineWidth)
                }
            }
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: LindoTokens.mobileMinHitTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isInteractive)
        .opacity(isInteractive ? 1.0 : 0.45)
        .lindoAccessibilityId(accessibilityId)
    }
}

public enum LindoIconButtonTone: String, Sendable, Hashable {
    case `default`, accent, danger, onDark
}

/// LD-ICON-BTN: Canonical IconButton enforcing `>= 44pt` mobile tap target.
public struct LindoIconButton: View {
    @Environment(\.lindoTheme) private var theme

    public let iconName: String
    public let label: String
    public let size: LindoButtonSize
    public let tone: LindoIconButtonTone
    public let colorOverride: Color?
    public let active: Bool
    public let enabled: Bool
    /// Optional UI automation identifier exposed via `.accessibilityIdentifier(...)`.
    public let accessibilityId: String?
    public let action: () -> Void

    public init(
        iconName: String,
        label: String,
        size: LindoButtonSize = .md,
        tone: LindoIconButtonTone = .default,
        colorOverride: Color? = nil,
        active: Bool = false,
        enabled: Bool = true,
        accessibilityId: String? = nil,
        action: @escaping () -> Void
    ) {
        self.iconName = iconName
        self.label = label
        self.size = size
        self.tone = tone
        self.colorOverride = colorOverride
        self.active = active
        self.enabled = enabled
        self.accessibilityId = accessibilityId
        self.action = action
    }

    private var tintColor: Color {
        if let colorOverride { return colorOverride }
        let p = theme.palette
        if tone == .onDark { return LindoTokens.onDarkInk }
        if tone == .danger { return p.semantic.danger }
        if active || tone == .accent { return p.accent }
        return p.surface.inkSecondary
    }

    public var body: some View {
        let radius = theme.palette.radius(.xs)
        Button(action: {
            if enabled { action() }
        }) {
            LindoIcon(iconName, size: size == .sm ? 16 : 18, color: tintColor)
                .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                .background(
                    active ? theme.palette.activeChipBg : .clear,
                    in: RoundedRectangle(cornerRadius: radius, style: .continuous)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1.0 : 0.45)
        .accessibilityLabel(label)
        .lindoAccessibilityId(accessibilityId)
    }
}
