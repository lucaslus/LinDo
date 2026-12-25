// Lindo UI iOS / macOS SwiftUI — L4 Overlays: LindoInlineConfirmBar (LD-INLINE-CONFIRM, Wave 3 P2)
import SwiftUI

/// LD-INLINE-CONFIRM: Inline confirmation bar (`dangerBg`/`dangerBorder` when destructive,
/// `subtleSurface`/`hairline` otherwise) preventing modal-over-modal stacking.
/// Wraps gracefully at 1.28× font scale and disables cancel while showing a linear spinner when `busy`.
public struct LindoInlineConfirmBar: View {
    @Environment(\.lindoTheme) private var theme

    public let open: Bool
    public let message: String
    public let description: String?
    public let confirmLabel: String
    public let cancelLabel: String
    public let destructive: Bool
    public let busy: Bool
    public let onConfirm: () -> Void
    public let onCancel: () -> Void
    public let accessibilityId: String?

    /// Creates an inline confirmation bar.
    public init(
        open: Bool = true,
        message: String,
        description: String? = nil,
        confirmLabel: String = "确认",
        cancelLabel: String = "取消",
        destructive: Bool = true,
        busy: Bool = false,
        onConfirm: @escaping () -> Void,
        onCancel: @escaping () -> Void,
        accessibilityId: String? = nil
    ) {
        self.open = open
        self.message = message
        self.description = description
        self.confirmLabel = confirmLabel
        self.cancelLabel = cancelLabel
        self.destructive = destructive
        self.busy = busy
        self.onConfirm = onConfirm
        self.onCancel = onCancel
        self.accessibilityId = accessibilityId
    }

    public var body: some View {
        if open {
            let p = theme.palette
            let r = p.radius(.sm)
            let bg = destructive ? p.semantic.dangerBg : p.surface.subtleSurface
            let border = destructive ? p.semantic.dangerBorder : p.surface.hairline
            let iconColor = destructive ? p.semantic.danger : p.surface.inkSecondary
            let msgColor = destructive ? p.semantic.danger : p.surface.inkPrimary
            let hasDesc = !(description?.isEmpty ?? true)

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: hasDesc ? .top : .center, spacing: 8) {
                    LindoIcon(
                        destructive ? "AlertTriangle" : "InfoCircle",
                        size: 16,
                        color: iconColor
                    )
                    .padding(.top, hasDesc ? 2 : 0)

                    VStack(alignment: .leading, spacing: hasDesc ? 2 : 0) {
                        Text(message)
                            .font(theme.readingFont(14, weight: .medium))
                            .foregroundStyle(msgColor)
                            .fixedSize(horizontal: false, vertical: true)

                        if hasDesc, let description {
                            Text(description)
                                .font(theme.metaFont(12))
                                .foregroundStyle(p.surface.inkSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    LindoFlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                        LindoButton(
                            cancelLabel,
                            variant: .tonal,
                            size: .sm,
                            enabled: !busy,
                            action: onCancel
                        )
                        .frame(minWidth: LindoTokens.mobileMinHitTarget)

                        LindoButton(
                            confirmLabel,
                            variant: destructive ? .dangerSolid : .primary,
                            size: .sm,
                            loading: busy,
                            enabled: !busy,
                            action: onConfirm
                        )
                        .frame(minWidth: LindoTokens.mobileMinHitTarget)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(bg, in: RoundedRectangle(cornerRadius: r, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .stroke(border, lineWidth: LindoTokens.hairlineWidth)
            }
            .lindoAccessibilityId(accessibilityId)
        }
    }
}
