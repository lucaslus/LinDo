// Lindo UI iOS / macOS SwiftUI — L4 Feedback: StatusBanner, EmptyState, ToastHost & OverlayStack (1:1 parity with Android Compose)
import SwiftUI

public enum LindoStatusKind: String, Sendable, Equatable, Hashable, CaseIterable {
    case info, verify, warning, error, success
}

public enum LindoStatusVariant: String, Sendable, Equatable, Hashable, CaseIterable {
    case banner, inline
}

/// LD-STATUS-BANNER: Unified status banner (`info | verify | warning | error | success`, `banner | inline`)
/// with optional generic `action` ViewBuilder slot overriding string `actionLabel`/`onAction`.
/// HARD REDLINE #4: `.verify` ALWAYS renders neutral `verifyBg` + accent `verifyTint` shield — NEVER red danger.
/// Auto-centers vertically when `description == nil`.
public struct LindoStatusBanner<ActionSlot: View>: View {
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
    /// Optional UI automation identifier exposed via `.lindoAccessibilityId(...)`.
    public let accessibilityId: String?
    private let hasActionSlot: Bool
    private let actionSlot: ActionSlot

    /// Creates a status banner with a custom `action` view slot.
    public init(
        kind: LindoStatusKind,
        title: String,
        variant: LindoStatusVariant = .banner,
        description: String? = nil,
        iconName: String? = nil,
        hideIcon: Bool = false,
        busy: Bool = false,
        onDismiss: (() -> Void)? = nil,
        accessibilityId: String? = nil,
        @ViewBuilder action: () -> ActionSlot
    ) {
        self.kind = kind
        self.title = title
        self.variant = variant
        self.description = description
        self.iconName = iconName
        self.hideIcon = hideIcon
        self.busy = busy
        self.actionLabel = nil
        self.onAction = nil
        self.onDismiss = onDismiss
        self.accessibilityId = accessibilityId
        self.hasActionSlot = ActionSlot.self != EmptyView.self
        self.actionSlot = action()
    }

    /// Creates a status banner using string `actionLabel` / `onAction`.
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
    ) where ActionSlot == EmptyView {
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
        self.hasActionSlot = false
        self.actionSlot = EmptyView()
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
        let resolvedId = (accessibilityId?.isEmpty == false ? accessibilityId : nil) ?? "lindo.status_banner.\(kind.rawValue)"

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

            if hasActionSlot {
                actionSlot
            } else if let actionLabel, !actionLabel.isEmpty, let onAction {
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
                        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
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
        .lindoAccessibilityId(resolvedId)
    }
}

/// LD-EMPTY: Calm restrained empty state with optional custom `illustration` slot taking precedence over `iconName`.
public struct LindoEmptyState<Illustration: View, PrimaryAction: View, SecondaryAction: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let title: String
    public let description: String?
    public let iconName: String?
    public let compact: Bool
    public let accessibilityId: String?
    private let hasIllustration: Bool
    private let hasPrimary: Bool
    private let hasSecondary: Bool
    private let illustration: Illustration
    private let primaryAction: PrimaryAction
    private let secondaryAction: SecondaryAction

    /// Creates an empty state with custom `illustration`, `action`, and `secondaryAction` slots.
    public init(
        _ title: String,
        description: String? = nil,
        iconName: String? = nil,
        compact: Bool = false,
        accessibilityId: String? = nil,
        @ViewBuilder illustration: () -> Illustration,
        @ViewBuilder action: () -> PrimaryAction,
        @ViewBuilder secondaryAction: () -> SecondaryAction
    ) {
        self.title = title
        self.description = description
        self.iconName = iconName
        self.compact = compact
        self.accessibilityId = accessibilityId
        self.hasIllustration = Illustration.self != EmptyView.self
        self.hasPrimary = PrimaryAction.self != EmptyView.self
        self.hasSecondary = SecondaryAction.self != EmptyView.self
        self.illustration = illustration()
        self.primaryAction = action()
        self.secondaryAction = secondaryAction()
    }

    /// Creates an empty state with a custom `illustration` slot and no action buttons.
    public init(
        _ title: String,
        description: String? = nil,
        compact: Bool = false,
        accessibilityId: String? = nil,
        @ViewBuilder illustration: () -> Illustration
    ) where PrimaryAction == EmptyView, SecondaryAction == EmptyView {
        self.init(
            title,
            description: description,
            iconName: nil,
            compact: compact,
            accessibilityId: accessibilityId,
            illustration: illustration,
            action: { EmptyView() },
            secondaryAction: { EmptyView() }
        )
    }

    /// Creates an empty state with `action` and `secondaryAction` slots.
    public init(
        _ title: String,
        description: String? = nil,
        iconName: String? = nil,
        compact: Bool = false,
        accessibilityId: String? = nil,
        @ViewBuilder action: () -> PrimaryAction,
        @ViewBuilder secondaryAction: () -> SecondaryAction
    ) where Illustration == EmptyView {
        self.init(
            title,
            description: description,
            iconName: iconName,
            compact: compact,
            accessibilityId: accessibilityId,
            illustration: { EmptyView() },
            action: action,
            secondaryAction: secondaryAction
        )
    }

    /// Creates a standard empty state without custom slots.
    public init(
        _ title: String,
        description: String? = nil,
        iconName: String? = nil,
        compact: Bool = false,
        accessibilityId: String? = nil
    ) where Illustration == EmptyView, PrimaryAction == EmptyView, SecondaryAction == EmptyView {
        self.init(
            title,
            description: description,
            iconName: iconName,
            compact: compact,
            accessibilityId: accessibilityId,
            illustration: { EmptyView() },
            action: { EmptyView() },
            secondaryAction: { EmptyView() }
        )
    }

    public var body: some View {
        let p = theme.palette
        VStack(spacing: 8) {
            if hasIllustration {
                illustration
            } else if let iconName {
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
        .lindoAccessibilityId(accessibilityId)
    }
}

public enum LindoToastTone: String, Sendable, Equatable, Hashable, CaseIterable {
    case neutral, success, danger
}

/// Anchor alignment for `LindoToastHost` and `LindoOverlayStack`.
public enum LindoToastPosition: String, Sendable, Equatable, Hashable, CaseIterable {
    case bottomCenter = "bottom-center"
    case bottomLeft = "bottom-left"
}

/// Toast / snackbar item descriptor supporting optional primary & secondary actions and auto-dismiss duration (`0` = sticky).
public struct LindoToastItem: Identifiable, Sendable, Equatable {
    public let id: String
    public let message: String
    public let tone: LindoToastTone
    public let actionLabel: String?
    public let secondaryActionLabel: String?
    /// Auto-dismiss delay in milliseconds; `0` keeps the toast visible until dismissed.
    public let durationMs: Int
    public let onAction: (@Sendable () -> Void)?
    public let onSecondaryAction: (@Sendable () -> Void)?

    public init(
        id: String,
        message: String,
        tone: LindoToastTone = .neutral,
        actionLabel: String? = nil,
        onAction: (@Sendable () -> Void)? = nil,
        secondaryActionLabel: String? = nil,
        onSecondaryAction: (@Sendable () -> Void)? = nil,
        durationMs: Int = 3200
    ) {
        self.id = id
        self.message = message
        self.tone = tone
        self.actionLabel = actionLabel
        self.onAction = onAction
        self.secondaryActionLabel = secondaryActionLabel
        self.onSecondaryAction = onSecondaryAction
        self.durationMs = max(0, durationMs)
    }

    public static func == (lhs: LindoToastItem, rhs: LindoToastItem) -> Bool {
        lhs.id == rhs.id
            && lhs.message == rhs.message
            && lhs.tone == rhs.tone
            && lhs.actionLabel == rhs.actionLabel
            && lhs.secondaryActionLabel == rhs.secondaryActionLabel
            && lhs.durationMs == rhs.durationMs
    }
}

private struct LindoToastPillView: View {
    @Environment(\.lindoTheme) private var theme
    @State private var isHovered = false
    @State private var dismissTask: Task<Void, Never>? = nil

    let toast: LindoToastItem
    let pauseOnHover: Bool
    let onDismiss: ((String) -> Void)?

    private func scheduleAutoDismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        guard let onDismiss, toast.durationMs > 0 else { return }
        if pauseOnHover && isHovered { return }
        let ns = UInt64(toast.durationMs) * 1_000_000
        let id = toast.id
        dismissTask = Task {
            try? await Task.sleep(nanoseconds: ns)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                onDismiss(id)
                dismissTask = nil
            }
        }
    }

    var body: some View {
        let p = theme.palette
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
                .lineLimit(2)

            if let secondaryLabel = toast.secondaryActionLabel, !secondaryLabel.isEmpty,
               let onSecondary = toast.onSecondaryAction {
                Button(action: { onSecondary() }) {
                    Text(secondaryLabel)
                        .font(theme.metaFont(12, weight: .medium))
                        .foregroundStyle(p.surface.inkSecondary)
                        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                        .padding(.horizontal, 6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            if let actionLabel = toast.actionLabel, !actionLabel.isEmpty,
               let onAction = toast.onAction {
                Button(action: { onAction() }) {
                    Text(actionLabel)
                        .font(theme.metaFont(12, weight: .semibold))
                        .foregroundStyle(p.accent)
                        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                        .padding(.horizontal, 6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            if let onDismiss {
                Button(action: { onDismiss(toast.id) }) {
                    LindoIcon("Close", size: 12, color: fg.opacity(0.7), accessibilityLabel: "关闭通知")
                        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, onDismiss != nil ? 4 : 14)
        .padding(.vertical, 4)
        .background(p.surface.elevatedSurface, in: Capsule())
        .overlay {
            Capsule().stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
        }
        .onHover { hovering in
            isHovered = hovering
            if pauseOnHover {
                if hovering {
                    dismissTask?.cancel()
                    dismissTask = nil
                } else {
                    scheduleAutoDismiss()
                }
            }
        }
        .onAppear(perform: scheduleAutoDismiss)
        .onDisappear {
            dismissTask?.cancel()
            dismissTask = nil
        }
    }
}

/// Single-line pill toast / snackbar host paired with `LindoOverlayStack`.
public struct LindoToastHost: View {
    public let toasts: [LindoToastItem]
    public let position: LindoToastPosition
    public let pauseOnHover: Bool
    public let accessibilityId: String?
    public let onDismiss: ((String) -> Void)?

    public init(
        toasts: [LindoToastItem],
        position: LindoToastPosition = .bottomCenter,
        pauseOnHover: Bool = true,
        accessibilityId: String? = nil,
        onDismiss: ((String) -> Void)? = nil
    ) {
        self.toasts = toasts
        self.position = position
        self.pauseOnHover = pauseOnHover
        self.accessibilityId = accessibilityId
        self.onDismiss = onDismiss
    }

    public var body: some View {
        if !toasts.isEmpty {
            let alignment: HorizontalAlignment = position == .bottomLeft ? .leading : .center
            VStack(alignment: alignment, spacing: 8) {
                ForEach(toasts) { toast in
                    LindoToastPillView(toast: toast, pauseOnHover: pauseOnHover, onDismiss: onDismiss)
                }
            }
            .frame(maxWidth: .infinity, alignment: position == .bottomLeft ? .leading : .center)
            .padding(.horizontal, 16)
            .lindoAccessibilityId(accessibilityId)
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
    public let position: LindoToastPosition
    public let accessibilityId: String?
    private let typedSlots: [LindoTypedOverlaySlot<SlotContent>]

    /// Creates a priority-sorted overlay stack from strongly-typed slots.
    public init(
        typedSlots: [LindoTypedOverlaySlot<SlotContent>],
        position: LindoToastPosition = .bottomCenter,
        accessibilityId: String? = nil
    ) {
        self.typedSlots = typedSlots
        self.position = position
        self.accessibilityId = accessibilityId
    }

    /// Creates a priority-sorted overlay stack using the canonical `slots:` parameter label.
    public init(
        slots: [LindoBottomOverlaySlot<SlotContent>],
        position: LindoToastPosition = .bottomCenter,
        accessibilityId: String? = nil
    ) {
        self.typedSlots = slots
        self.position = position
        self.accessibilityId = accessibilityId
    }

    public var body: some View {
        if !typedSlots.isEmpty {
            let ordered = typedSlots.sorted { $0.priority > $1.priority }
            let resolvedId = (accessibilityId?.isEmpty == false ? accessibilityId : nil) ?? "lindo.overlay_stack"
            let frameAlignment: Alignment = position == .bottomLeft ? .leading : .center
            VStack(alignment: position == .bottomLeft ? .leading : .center, spacing: 8) {
                ForEach(ordered) { slot in
                    slot.content
                        .frame(maxWidth: .infinity, alignment: frameAlignment)
                }
            }
            .padding(.horizontal, 16)
            .zIndex(1500)
            .lindoAccessibilityId(resolvedId)
        }
    }
}
