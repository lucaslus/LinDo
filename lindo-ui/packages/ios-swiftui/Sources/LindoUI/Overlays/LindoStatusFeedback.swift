// Lindo UI iOS / macOS SwiftUI — L4 Feedback: StatusBanner, EmptyState, ToastHost & OverlayStack (1:1 parity with Android Compose)
import SwiftUI

public enum LindoStatusKind: String, Sendable, Hashable {
    case info, verify, warning, error, success
}

public enum LindoStatusVariant: String, Sendable, Hashable {
    case banner, inline
}

/// LD-STATUS-BANNER: Unified status banner (`info | verify | warning | error | success`, `banner | inline`).
/// HARD REDLINE #4: `.verify` ALWAYS renders neutral `verifyBg` + accent `verifyTint` shield — NEVER red danger.
/// Auto-centers vertically when `description == nil`.
public struct LindoStatusBanner: View {
    @Environment(\.lindoTheme) private var theme

    public let kind: LindoStatusKind
    public let title: String
    public let variant: LindoStatusVariant
    public let description: String?
    public let iconName: String?
    public let hideIcon: Bool
    public let busy: Bool
    public let actionLabel: String?
    public let onAction: (() -> Void)?
    public let onDismiss: (() -> Void)?
    /// Optional UI automation identifier exposed via `.accessibilityIdentifier(...)`.
    public let accessibilityId: String?

    public init(
        kind: LindoStatusKind,
        title: String,
        variant: LindoStatusVariant = .banner,
        description: String? = nil,
        iconName: String? = nil,
        hideIcon: Bool = false,
        busy: Bool = false,
        actionLabel: String? = nil,
        onAction: (() -> Void)? = nil,
        onDismiss: (() -> Void)? = nil,
        accessibilityId: String? = nil
    ) {
        self.kind = kind
        self.title = title
        self.variant = variant
        self.description = description
        self.iconName = iconName
        self.hideIcon = hideIcon
        self.busy = busy
        self.actionLabel = actionLabel
        self.onAction = onAction
        self.onDismiss = onDismiss
        self.accessibilityId = accessibilityId
    }

    private var defaultIcon: String {
        switch kind {
        case .info: return "InfoCircle"
        case .verify: return "ShieldCheck"
        case .warning, .error: return "AlertTriangle"
        case .success: return "CheckCircle"
        }
    }

    private var colors: (bg: Color, border: Color, fg: Color, icon: Color) {
        let p = theme.palette
        switch kind {
        case .verify: return (p.verifyBg, p.surface.hairline, p.surface.inkPrimary, p.verifyTint)
        case .error: return (p.semantic.dangerBg, p.semantic.dangerBorder, p.semantic.danger, p.semantic.danger)
        case .warning: return (p.semantic.warningBg, p.semantic.warningBorder, p.semantic.warning, p.semantic.warning)
        case .success: return (p.semantic.successBg, p.semantic.successRail, p.semantic.success, p.semantic.success)
        case .info: return (p.semantic.infoBg, p.surface.hairline, p.semantic.info, p.semantic.info)
        }
    }

    public var body: some View {
        let c = colors
        let p = theme.palette
        let hasDesc = !(description?.isEmpty ?? true)
        let isInline = variant == .inline
        let r = p.radius(.sm)

        HStack(alignment: hasDesc ? .top : .center, spacing: 10) {
            if busy {
                LindoSpinner(size: 14, color: c.icon)
                    .padding(.top, hasDesc ? 2 : 0)
            } else if !hideIcon {
                LindoIcon(iconName ?? defaultIcon, size: isInline ? 15 : 16, color: c.icon)
                    .padding(.top, hasDesc ? 2 : 0)
            }

            VStack(alignment: .leading, spacing: hasDesc ? 2 : 0) {
                Text(title)
                    .font(isInline ? theme.metaFont(12.5) : theme.readingFont(14, weight: .medium))
                    .foregroundStyle((isInline && kind == .verify) ? p.surface.inkSecondary : c.fg)
                if hasDesc, let description {
                    Text(description)
                        .font(theme.metaFont(12))
                        .foregroundStyle(p.surface.inkSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let actionLabel, !actionLabel.isEmpty, let onAction {
                if isInline {
                    Button(action: onAction) {
                        HStack(spacing: 2) {
                            Text(actionLabel)
                                .font(theme.metaFont(12.5, weight: .medium))
                                .foregroundStyle(busy ? p.surface.inkSecondary : c.icon)
                            if !busy {
                                LindoIcon("ChevronRight", size: 13, color: c.icon)
                            }
                        }
                        .frame(minHeight: LindoTokens.mobileMinHitTarget)
                        .padding(.horizontal, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    LindoButton(
                        actionLabel,
                        variant: .tonal,
                        size: .sm,
                        action: onAction
                    )
                }
            }

            if let onDismiss {
                LindoIconButton(iconName: "Close", label: "关闭提示", size: .sm, action: onDismiss)
            }
        }
        .frame(maxWidth: .infinity, minHeight: isInline ? 38 : nil)
        .padding(.horizontal, isInline ? 4 : 12)
        .padding(.vertical, isInline ? 4 : 10)
        .background {
            if !isInline {
                RoundedRectangle(cornerRadius: r, style: .continuous).fill(c.bg)
            }
        }
        .overlay {
            if !isInline {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .stroke(c.border, lineWidth: LindoTokens.hairlineWidth)
            }
        }
        .accessibilityIdentifier(accessibilityId ?? "lindo.status_banner.\(kind.rawValue)")
    }
}

/// LD-EMPTY: Calm restrained empty state.
public struct LindoEmptyState<PrimaryAction: View, SecondaryAction: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let title: String
    public let description: String?
    public let iconName: String?
    public let compact: Bool
    private let hasPrimary: Bool
    private let hasSecondary: Bool
    private let primaryAction: PrimaryAction
    private let secondaryAction: SecondaryAction

    public init(
        _ title: String,
        description: String? = nil,
        iconName: String? = nil,
        compact: Bool = false,
        @ViewBuilder action: () -> PrimaryAction,
        @ViewBuilder secondaryAction: () -> SecondaryAction
    ) {
        self.title = title
        self.description = description
        self.iconName = iconName
        self.compact = compact
        self.hasPrimary = PrimaryAction.self != EmptyView.self
        self.hasSecondary = SecondaryAction.self != EmptyView.self
        self.primaryAction = action()
        self.secondaryAction = secondaryAction()
    }

    public init(
        _ title: String,
        description: String? = nil,
        iconName: String? = nil,
        compact: Bool = false
    ) where PrimaryAction == EmptyView, SecondaryAction == EmptyView {
        self.init(
            title,
            description: description,
            iconName: iconName,
            compact: compact,
            action: { EmptyView() },
            secondaryAction: { EmptyView() }
        )
    }

    public var body: some View {
        let p = theme.palette
        VStack(spacing: 8) {
            if let iconName {
                LindoIcon(iconName, size: compact ? 20 : 24, color: p.surface.inkTertiary)
            }
            Text(title)
                .font(theme.readingFont(14, weight: .medium))
                .foregroundStyle(p.surface.inkSecondary)
                .multilineTextAlignment(.center)
            if let description, !description.isEmpty {
                Text(description)
                    .font(theme.metaFont(12))
                    .foregroundStyle(p.surface.inkTertiary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
            }
            if hasPrimary || hasSecondary {
                HStack(spacing: 8) {
                    if hasPrimary { primaryAction }
                    if hasSecondary { secondaryAction }
                }
                .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, compact ? 24 : 40)
    }
}

public enum LindoToastTone: String, Sendable, Hashable {
    case neutral, success, danger
}

public struct LindoToastItem: Identifiable, Sendable, Equatable {
    public let id: String
    public let message: String
    public let tone: LindoToastTone

    public init(id: String, message: String, tone: LindoToastTone = .neutral) {
        self.id = id
        self.message = message
        self.tone = tone
    }
}

/// Single-line pill toast host paired with `LindoOverlayStack`.
public struct LindoToastHost: View {
    @Environment(\.lindoTheme) private var theme

    public let toasts: [LindoToastItem]
    public let onDismiss: ((String) -> Void)?

    public init(toasts: [LindoToastItem], onDismiss: ((String) -> Void)? = nil) {
        self.toasts = toasts
        self.onDismiss = onDismiss
    }

    public var body: some View {
        if !toasts.isEmpty {
            let p = theme.palette
            VStack(spacing: 8) {
                ForEach(toasts) { toast in
                    let fg: Color = {
                        switch toast.tone {
                        case .success: return p.semantic.success
                        case .danger: return p.semantic.danger
                        case .neutral: return p.surface.inkPrimary
                        }
                    }()
                    HStack(spacing: 8) {
                        if toast.tone == .success {
                            LindoIcon("CheckCircle", size: 14, color: fg)
                        } else if toast.tone == .danger {
                            LindoIcon("AlertTriangle", size: 14, color: fg)
                        }
                        Text(toast.message)
                            .font(theme.metaFont(12.5, weight: .medium))
                            .foregroundStyle(fg)
                            .lineLimit(1)
                        if let onDismiss {
                            Button(action: { onDismiss(toast.id) }) {
                                LindoIcon("Close", size: 12, color: fg.opacity(0.7), accessibilityLabel: "关闭通知")
                                    .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(p.surface.elevatedSurface, in: Capsule())
                    .overlay {
                        Capsule().stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
        }
    }
}

/// Strongly-typed zero-`AnyView` overlay slot for bottom overlay stacks.
public struct LindoTypedOverlaySlot<SlotContent: View>: Identifiable {
    public let id: String
    public let priority: Int
    public let content: SlotContent

    public init(id: String, priority: Int, @ViewBuilder content: () -> SlotContent) {
        self.id = id
        self.priority = priority
        self.content = content()
    }
}

/// Zero-`AnyView` generic alias for canonical bottom overlay slots.
public typealias LindoBottomOverlaySlot<SlotContent: View> = LindoTypedOverlaySlot<SlotContent>

/// LD-TOAST (`LindoOverlayStack`): Single priority-sorted vertical bottom overlay queue preventing bottom bar collisions.
/// Completely eliminates `AnyView` type erasure via generic `LindoTypedOverlaySlot<SlotContent>`.
public struct LindoOverlayStack<SlotContent: View>: View {
    private let typedSlots: [LindoTypedOverlaySlot<SlotContent>]

    /// Creates a priority-sorted overlay stack from strongly-typed slots.
    public init(typedSlots: [LindoTypedOverlaySlot<SlotContent>]) {
        self.typedSlots = typedSlots
    }

    /// Creates a priority-sorted overlay stack using the canonical `slots:` parameter label.
    public init(slots: [LindoBottomOverlaySlot<SlotContent>]) {
        self.typedSlots = slots
    }

    public var body: some View {
        if !typedSlots.isEmpty {
            let ordered = typedSlots.sorted { $0.priority > $1.priority }
            VStack(spacing: 8) {
                ForEach(ordered) { slot in
                    slot.content
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            .padding(.horizontal, 16)
            .accessibilityIdentifier("lindo.overlay_stack")
        }
    }
}
