// Lindo UI iOS / macOS SwiftUI — L4 Overlays: LindoModalShell & LindoConfirmDialog (1:1 parity with Android Compose)
import SwiftUI

public enum LindoModalSize: Sendable, Hashable {
    case compact, standard, wide, search

    public var maxWidth: CGFloat {
        switch self {
        case .compact: return LindoTokens.modalCompactMaxWidth
        case .standard: return LindoTokens.modalStandardMaxWidth
        case .wide: return 720
        case .search: return LindoTokens.modalSearchMaxWidth
        }
    }
}

/// LD-MODAL: The ONE canonical centered modal shell (`md(14pt)` / lightweight `6pt`, `elevatedSurface`, `0.5pt` hairline, elastic height).
public struct LindoModalShell<HeaderActions: View, FooterLeading: View, Footer: View, Content: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let open: Bool
    public let onDismiss: () -> Void
    public let title: String?
    public let subtitle: String?
    public let iconName: String?
    public let size: LindoModalSize
    public let closeOnScrim: Bool?
    public let closeOnEscape: Bool?
    public let hideCloseButton: Bool
    public let showHeaderDivider: Bool
    public let showFooterDivider: Bool
    /// Optional UI automation identifier exposed via `.accessibilityIdentifier(...)`.
    public let accessibilityId: String?

    private let hasHeaderActions: Bool
    private let hasFooterLeading: Bool
    private let hasFooter: Bool
    private let headerActions: HeaderActions
    private let footerLeading: FooterLeading
    private let footer: Footer
    private let content: Content

    public init(
        open: Bool,
        onDismiss: @escaping () -> Void,
        title: String? = nil,
        subtitle: String? = nil,
        iconName: String? = nil,
        size: LindoModalSize = .standard,
        closeOnScrim: Bool? = nil,
        closeOnEscape: Bool? = nil,
        hideCloseButton: Bool = false,
        showHeaderDivider: Bool = true,
        showFooterDivider: Bool = true,
        accessibilityId: String? = nil,
        @ViewBuilder headerActions: () -> HeaderActions,
        @ViewBuilder footerLeading: () -> FooterLeading,
        @ViewBuilder footer: () -> Footer,
        @ViewBuilder content: () -> Content
    ) {
        self.open = open
        self.onDismiss = onDismiss
        self.title = title
        self.subtitle = subtitle
        self.iconName = iconName
        self.size = size
        self.closeOnScrim = closeOnScrim
        self.closeOnEscape = closeOnEscape
        self.hideCloseButton = hideCloseButton
        self.showHeaderDivider = showHeaderDivider
        self.showFooterDivider = showFooterDivider
        self.accessibilityId = accessibilityId
        self.hasHeaderActions = HeaderActions.self != EmptyView.self
        self.hasFooterLeading = FooterLeading.self != EmptyView.self
        self.hasFooter = Footer.self != EmptyView.self
        self.headerActions = headerActions()
        self.footerLeading = footerLeading()
        self.footer = footer()
        self.content = content()
    }

    public init(
        open: Bool,
        onDismiss: @escaping () -> Void,
        title: String? = nil,
        subtitle: String? = nil,
        iconName: String? = nil,
        size: LindoModalSize = .standard,
        closeOnScrim: Bool? = nil,
        closeOnEscape: Bool? = nil,
        hideCloseButton: Bool = false,
        showHeaderDivider: Bool = true,
        showFooterDivider: Bool = true,
        accessibilityId: String? = nil,
        @ViewBuilder footer: () -> Footer,
        @ViewBuilder content: () -> Content
    ) where HeaderActions == EmptyView, FooterLeading == EmptyView {
        self.init(
            open: open,
            onDismiss: onDismiss,
            title: title,
            subtitle: subtitle,
            iconName: iconName,
            size: size,
            closeOnScrim: closeOnScrim,
            closeOnEscape: closeOnEscape,
            hideCloseButton: hideCloseButton,
            showHeaderDivider: showHeaderDivider,
            showFooterDivider: showFooterDivider,
            accessibilityId: accessibilityId,
            headerActions: { EmptyView() },
            footerLeading: { EmptyView() },
            footer: footer,
            content: content
        )
    }

    public init(
        open: Bool,
        onDismiss: @escaping () -> Void,
        title: String? = nil,
        subtitle: String? = nil,
        iconName: String? = nil,
        size: LindoModalSize = .standard,
        closeOnScrim: Bool? = nil,
        closeOnEscape: Bool? = nil,
        hideCloseButton: Bool = false,
        showHeaderDivider: Bool = true,
        showFooterDivider: Bool = true,
        accessibilityId: String? = nil,
        @ViewBuilder content: () -> Content
    ) where HeaderActions == EmptyView, FooterLeading == EmptyView, Footer == EmptyView {
        self.init(
            open: open,
            onDismiss: onDismiss,
            title: title,
            subtitle: subtitle,
            iconName: iconName,
            size: size,
            closeOnScrim: closeOnScrim,
            closeOnEscape: closeOnEscape,
            hideCloseButton: hideCloseButton,
            showHeaderDivider: showHeaderDivider,
            showFooterDivider: showFooterDivider,
            accessibilityId: accessibilityId,
            headerActions: { EmptyView() },
            footerLeading: { EmptyView() },
            footer: { EmptyView() },
            content: content
        )
    }

    public var body: some View {
        if open {
            let p = theme.palette
            let r = p.radius(.md)
            let canScrimClose = closeOnScrim ?? theme.defaults.modalCloseOnScrim
            let canEscapeClose = closeOnEscape ?? theme.defaults.modalCloseOnEscape
            let hasHeader = !(title?.isEmpty ?? true) || !(subtitle?.isEmpty ?? true) || hasHeaderActions || !hideCloseButton

            ZStack {
                Button(action: {
                    if canScrimClose { onDismiss() }
                }) {
                    p.semantic.scrimModal
                        .ignoresSafeArea()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(canScrimClose ? "关闭弹窗背景" : "弹窗背景")
                .accessibilityHidden(!canScrimClose)

                VStack(spacing: 0) {
                    if hasHeader {
                        HStack(spacing: 8) {
                            if let iconName {
                                LindoIcon(iconName, size: 17, color: p.accent)
                            }
                            VStack(alignment: .leading, spacing: !(subtitle?.isEmpty ?? true) ? 2 : 0) {
                                if let title, !title.isEmpty {
                                    Text(title)
                                        .font(theme.readingFont(17, weight: .semibold))
                                        .foregroundStyle(p.surface.inkPrimary)
                                        .lineLimit(1)
                                }
                                if let subtitle, !subtitle.isEmpty {
                                    Text(subtitle)
                                        .font(theme.metaFont(12))
                                        .foregroundStyle(p.surface.inkTertiary)
                                        .lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            if hasHeaderActions {
                                HStack(spacing: 4) { headerActions }
                            }
                            if !hideCloseButton {
                                LindoIconButton(iconName: "Close", label: "关闭弹窗", size: .sm, action: onDismiss)
                            }
                        }
                        .frame(minHeight: 48)
                        .padding(.leading, 16)
                        .padding(.trailing, 6)
                        .padding(.vertical, 6)

                        if showHeaderDivider {
                            LindoDivider(soft: true)
                        }
                    }

                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            content
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                    .frame(maxHeight: 520)

                    if hasFooter || hasFooterLeading {
                        if showFooterDivider {
                            LindoDivider(soft: true)
                        }
                        HStack(spacing: 8) {
                            if hasFooterLeading { footerLeading }
                            Spacer(minLength: 0)
                            if hasFooter {
                                HStack(spacing: 8) { footer }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                }
                .frame(maxWidth: size.maxWidth)
                .background(p.surface.elevatedSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: r, style: .continuous)
                        .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 20)
                .accessibilityIdentifier(accessibilityId ?? "lindo.modal.shell")
            }
            .lindoEscapeDismiss(active: open, enabled: canEscapeClose, onDismiss: onDismiss)
            .transition(theme.reduceMotion ? .identity : .opacity)
        }
    }
}

/// LD-CONFIRM: Standard confirmation dialog built on `LindoModalShell(.compact)`.
public struct LindoConfirmDialog<Extra: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let open: Bool
    public let onDismiss: () -> Void
    public let onConfirm: () -> Void
    public let title: String
    public let description: String?
    public let iconName: String?
    public let confirmLabel: String
    public let cancelLabel: String
    public let hideCancel: Bool
    public let destructive: Bool
    public let loading: Bool
    /// Optional UI automation identifier forwarded to the underlying `LindoModalShell`.
    public let accessibilityId: String?
    private let hasExtra: Bool
    private let extraContent: Extra

    public init(
        open: Bool,
        onDismiss: @escaping () -> Void,
        onConfirm: @escaping () -> Void,
        title: String,
        description: String? = nil,
        iconName: String? = nil,
        confirmLabel: String = "确认",
        cancelLabel: String = "取消",
        hideCancel: Bool = false,
        destructive: Bool = false,
        loading: Bool = false,
        accessibilityId: String? = nil,
        @ViewBuilder extraContent: () -> Extra
    ) {
        self.open = open
        self.onDismiss = onDismiss
        self.onConfirm = onConfirm
        self.title = title
        self.description = description
        self.iconName = iconName
        self.confirmLabel = confirmLabel
        self.cancelLabel = cancelLabel
        self.hideCancel = hideCancel
        self.destructive = destructive
        self.loading = loading
        self.accessibilityId = accessibilityId
        self.hasExtra = Extra.self != EmptyView.self
        self.extraContent = extraContent()
    }

    public init(
        open: Bool,
        onDismiss: @escaping () -> Void,
        onConfirm: @escaping () -> Void,
        title: String,
        description: String? = nil,
        iconName: String? = nil,
        confirmLabel: String = "确认",
        cancelLabel: String = "取消",
        hideCancel: Bool = false,
        destructive: Bool = false,
        loading: Bool = false,
        accessibilityId: String? = nil
    ) where Extra == EmptyView {
        self.init(
            open: open,
            onDismiss: onDismiss,
            onConfirm: onConfirm,
            title: title,
            description: description,
            iconName: iconName,
            confirmLabel: confirmLabel,
            cancelLabel: cancelLabel,
            hideCancel: hideCancel,
            destructive: destructive,
            loading: loading,
            accessibilityId: accessibilityId,
            extraContent: { EmptyView() }
        )
    }

    public var body: some View {
        LindoModalShell(
            open: open,
            onDismiss: { if !loading { onDismiss() } },
            title: title,
            iconName: iconName,
            size: .compact,
            accessibilityId: accessibilityId ?? "lindo.confirm_dialog",
            footer: {
                if !hideCancel {
                    LindoButton(cancelLabel, variant: .tonal, enabled: !loading, action: onDismiss)
                }
                LindoButton(
                    confirmLabel,
                    variant: destructive ? .dangerSolid : .primary,
                    loading: loading,
                    action: onConfirm
                )
            }
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if let description, !description.isEmpty {
                    Text(description)
                        .font(theme.readingFont(14))
                        .foregroundStyle(theme.palette.surface.inkSecondary)
                        .lineSpacing(4)
                }
                if hasExtra { extraContent }
            }
        }
    }
}
