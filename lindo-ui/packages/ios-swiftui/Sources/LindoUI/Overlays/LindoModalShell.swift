// Lindo UI iOS / macOS SwiftUI — L4 Overlays: LindoModalShell & LindoConfirmDialog (1:1 parity with Android Compose)
import SwiftUI

public enum LindoModalSize: Sendable, Equatable, Hashable, CaseIterable {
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

/// Body padding preset for `LindoModalShell`.
public enum LindoModalPadding: String, Sendable, Equatable, Hashable, CaseIterable {
    case `default`
    case none
}

/// LD-MODAL: The ONE canonical centered modal shell (`md(14pt)` / lightweight `6pt`, `elevatedSurface`, `0.5pt` hairline,
/// elastic height, `padding`, `busy` dismiss guard, `expandable` toggle, and optional `dirtyGuardBanner` slot).
public struct LindoModalShell<HeaderActions: View, FooterLeading: View, Footer: View, DirtyGuardBanner: View, Content: View>: View {
    @Environment(\.lindoTheme) private var theme
    @State private var innerExpanded = false

    public let open: Bool
    public let onDismiss: () -> Void
    public let title: String?
    public let subtitle: String?
    public let iconName: String?
    public let iconTint: Color?
    public let size: LindoModalSize
    public let padding: LindoModalPadding
    public let busy: Bool
    public let expandable: Bool
    public let expanded: Bool?
    public let onExpandedChange: ((Bool) -> Void)?
    public let closeOnScrim: Bool?
    public let closeOnEscape: Bool?
    public let hideCloseButton: Bool
    public let showHeaderDivider: Bool
    public let showFooterDivider: Bool
    /// Optional UI automation identifier exposed via `.lindoAccessibilityId(...)`.
    public let accessibilityId: String?

    private let hasHeaderActions: Bool
    private let hasFooterLeading: Bool
    private let hasFooter: Bool
    private let hasDirtyGuardBanner: Bool
    private let headerActions: HeaderActions
    private let footerLeading: FooterLeading
    private let footer: Footer
    private let dirtyGuardBanner: DirtyGuardBanner
    private let content: Content

    /// Creates a modal shell with all custom slots including `dirtyGuardBanner`.
    public init(
        open: Bool,
        onDismiss: @escaping () -> Void,
        title: String? = nil,
        subtitle: String? = nil,
        iconName: String? = nil,
        iconTint: Color? = nil,
        size: LindoModalSize = .standard,
        padding: LindoModalPadding = .default,
        busy: Bool = false,
        expandable: Bool = false,
        expanded: Bool? = nil,
        onExpandedChange: ((Bool) -> Void)? = nil,
        closeOnScrim: Bool? = nil,
        closeOnEscape: Bool? = nil,
        hideCloseButton: Bool = false,
        showHeaderDivider: Bool = true,
        showFooterDivider: Bool = true,
        accessibilityId: String? = nil,
        @ViewBuilder headerActions: () -> HeaderActions,
        @ViewBuilder footerLeading: () -> FooterLeading,
        @ViewBuilder footer: () -> Footer,
        @ViewBuilder dirtyGuardBanner: () -> DirtyGuardBanner,
        @ViewBuilder content: () -> Content
    ) {
        self.open = open
        self.onDismiss = onDismiss
        self.title = title
        self.subtitle = subtitle
        self.iconName = iconName
        self.iconTint = iconTint
        self.size = size
        self.padding = padding
        self.busy = busy
        self.expandable = expandable
        self.expanded = expanded
        self.onExpandedChange = onExpandedChange
        self.closeOnScrim = closeOnScrim
        self.closeOnEscape = closeOnEscape
        self.hideCloseButton = hideCloseButton
        self.showHeaderDivider = showHeaderDivider
        self.showFooterDivider = showFooterDivider
        self.accessibilityId = accessibilityId
        self.hasHeaderActions = HeaderActions.self != EmptyView.self
        self.hasFooterLeading = FooterLeading.self != EmptyView.self
        self.hasFooter = Footer.self != EmptyView.self
        self.hasDirtyGuardBanner = DirtyGuardBanner.self != EmptyView.self
        self.headerActions = headerActions()
        self.footerLeading = footerLeading()
        self.footer = footer()
        self.dirtyGuardBanner = dirtyGuardBanner()
        self.content = content()
    }

    /// Creates a modal shell with header actions, footer leading, and footer slots.
    public init(
        open: Bool,
        onDismiss: @escaping () -> Void,
        title: String? = nil,
        subtitle: String? = nil,
        iconName: String? = nil,
        iconTint: Color? = nil,
        size: LindoModalSize = .standard,
        padding: LindoModalPadding = .default,
        busy: Bool = false,
        expandable: Bool = false,
        expanded: Bool? = nil,
        onExpandedChange: ((Bool) -> Void)? = nil,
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
    ) where DirtyGuardBanner == EmptyView {
        self.init(
            open: open,
            onDismiss: onDismiss,
            title: title,
            subtitle: subtitle,
            iconName: iconName,
            iconTint: iconTint,
            size: size,
            padding: padding,
            busy: busy,
            expandable: expandable,
            expanded: expanded,
            onExpandedChange: onExpandedChange,
            closeOnScrim: closeOnScrim,
            closeOnEscape: closeOnEscape,
            hideCloseButton: hideCloseButton,
            showHeaderDivider: showHeaderDivider,
            showFooterDivider: showFooterDivider,
            accessibilityId: accessibilityId,
            headerActions: headerActions,
            footerLeading: footerLeading,
            footer: footer,
            dirtyGuardBanner: { EmptyView() },
            content: content
        )
    }

    /// Creates a modal shell with header actions and footer slots.
    public init(
        open: Bool,
        onDismiss: @escaping () -> Void,
        title: String? = nil,
        subtitle: String? = nil,
        iconName: String? = nil,
        iconTint: Color? = nil,
        size: LindoModalSize = .standard,
        padding: LindoModalPadding = .default,
        busy: Bool = false,
        expandable: Bool = false,
        expanded: Bool? = nil,
        onExpandedChange: ((Bool) -> Void)? = nil,
        closeOnScrim: Bool? = nil,
        closeOnEscape: Bool? = nil,
        hideCloseButton: Bool = false,
        showHeaderDivider: Bool = true,
        showFooterDivider: Bool = true,
        accessibilityId: String? = nil,
        @ViewBuilder headerActions: () -> HeaderActions,
        @ViewBuilder footer: () -> Footer,
        @ViewBuilder content: () -> Content
    ) where FooterLeading == EmptyView, DirtyGuardBanner == EmptyView {
        self.init(
            open: open,
            onDismiss: onDismiss,
            title: title,
            subtitle: subtitle,
            iconName: iconName,
            iconTint: iconTint,
            size: size,
            padding: padding,
            busy: busy,
            expandable: expandable,
            expanded: expanded,
            onExpandedChange: onExpandedChange,
            closeOnScrim: closeOnScrim,
            closeOnEscape: closeOnEscape,
            hideCloseButton: hideCloseButton,
            showHeaderDivider: showHeaderDivider,
            showFooterDivider: showFooterDivider,
            accessibilityId: accessibilityId,
            headerActions: headerActions,
            footerLeading: { EmptyView() },
            footer: footer,
            dirtyGuardBanner: { EmptyView() },
            content: content
        )
    }

    /// Creates a modal shell with a footer slot.
    public init(
        open: Bool,
        onDismiss: @escaping () -> Void,
        title: String? = nil,
        subtitle: String? = nil,
        iconName: String? = nil,
        iconTint: Color? = nil,
        size: LindoModalSize = .standard,
        padding: LindoModalPadding = .default,
        busy: Bool = false,
        expandable: Bool = false,
        expanded: Bool? = nil,
        onExpandedChange: ((Bool) -> Void)? = nil,
        closeOnScrim: Bool? = nil,
        closeOnEscape: Bool? = nil,
        hideCloseButton: Bool = false,
        showHeaderDivider: Bool = true,
        showFooterDivider: Bool = true,
        accessibilityId: String? = nil,
        @ViewBuilder footer: () -> Footer,
        @ViewBuilder content: () -> Content
    ) where HeaderActions == EmptyView, FooterLeading == EmptyView, DirtyGuardBanner == EmptyView {
        self.init(
            open: open,
            onDismiss: onDismiss,
            title: title,
            subtitle: subtitle,
            iconName: iconName,
            iconTint: iconTint,
            size: size,
            padding: padding,
            busy: busy,
            expandable: expandable,
            expanded: expanded,
            onExpandedChange: onExpandedChange,
            closeOnScrim: closeOnScrim,
            closeOnEscape: closeOnEscape,
            hideCloseButton: hideCloseButton,
            showHeaderDivider: showHeaderDivider,
            showFooterDivider: showFooterDivider,
            accessibilityId: accessibilityId,
            headerActions: { EmptyView() },
            footerLeading: { EmptyView() },
            footer: footer,
            dirtyGuardBanner: { EmptyView() },
            content: content
        )
    }

    /// Creates a modal shell with body content only.
    public init(
        open: Bool,
        onDismiss: @escaping () -> Void,
        title: String? = nil,
        subtitle: String? = nil,
        iconName: String? = nil,
        iconTint: Color? = nil,
        size: LindoModalSize = .standard,
        padding: LindoModalPadding = .default,
        busy: Bool = false,
        expandable: Bool = false,
        expanded: Bool? = nil,
        onExpandedChange: ((Bool) -> Void)? = nil,
        closeOnScrim: Bool? = nil,
        closeOnEscape: Bool? = nil,
        hideCloseButton: Bool = false,
        showHeaderDivider: Bool = true,
        showFooterDivider: Bool = true,
        accessibilityId: String? = nil,
        @ViewBuilder content: () -> Content
    ) where HeaderActions == EmptyView, FooterLeading == EmptyView, Footer == EmptyView, DirtyGuardBanner == EmptyView {
        self.init(
            open: open,
            onDismiss: onDismiss,
            title: title,
            subtitle: subtitle,
            iconName: iconName,
            iconTint: iconTint,
            size: size,
            padding: padding,
            busy: busy,
            expandable: expandable,
            expanded: expanded,
            onExpandedChange: onExpandedChange,
            closeOnScrim: closeOnScrim,
            closeOnEscape: closeOnEscape,
            hideCloseButton: hideCloseButton,
            showHeaderDivider: showHeaderDivider,
            showFooterDivider: showFooterDivider,
            accessibilityId: accessibilityId,
            headerActions: { EmptyView() },
            footerLeading: { EmptyView() },
            footer: { EmptyView() },
            dirtyGuardBanner: { EmptyView() },
            content: content
        )
    }

    private var isExpanded: Bool {
        expanded ?? innerExpanded
    }

    private func toggleExpanded() {
        let next = !isExpanded
        if expanded == nil {
            innerExpanded = next
        }
        onExpandedChange?(next)
    }

    public var body: some View {
        if open {
            let p = theme.palette
            let r = p.radius(.md)
            let canScrimClose = !busy && (closeOnScrim ?? theme.defaults.modalCloseOnScrim)
            let canEscapeClose = !busy && (closeOnEscape ?? theme.defaults.modalCloseOnEscape)
            let hasHeader = !(title?.isEmpty ?? true)
                || !(subtitle?.isEmpty ?? true)
                || hasHeaderActions
                || expandable
                || !hideCloseButton
            let resolvedWidth: CGFloat = (expandable && isExpanded)
                ? max(size.maxWidth, LindoTokens.topicReaderMaxWidth)
                : size.maxWidth
            let resolvedAccessibilityId = (accessibilityId?.isEmpty == false ? accessibilityId : nil) ?? "lindo.modal.shell"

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
                                LindoIcon(iconName, size: 17, color: iconTint ?? p.accent)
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
                            if expandable {
                                LindoIconButton(
                                    iconName: isExpanded ? "Minimize" : "Maximize",
                                    label: isExpanded ? "还原弹窗宽度" : "展开弹窗宽度",
                                    size: .sm,
                                    action: toggleExpanded
                                )
                            }
                            if !hideCloseButton {
                                LindoIconButton(
                                    iconName: "Close",
                                    label: "关闭弹窗",
                                    size: .sm,
                                    enabled: !busy,
                                    action: { if !busy { onDismiss() } }
                                )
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

                    if hasDirtyGuardBanner {
                        dirtyGuardBanner
                            .padding(.horizontal, 16)
                            .padding(.top, 10)
                    }

                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            content
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, padding == .none ? 0 : 16)
                        .padding(.vertical, padding == .none ? 0 : 12)
                    }
                    .frame(maxHeight: (expandable && isExpanded) ? 680 : 520)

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
                .frame(maxWidth: resolvedWidth)
                .background(p.surface.elevatedSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: r, style: .continuous)
                        .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 20)
                .lindoAccessibilityId(resolvedAccessibilityId)
            }
            .lindoEscapeDismiss(active: open, enabled: canEscapeClose, onDismiss: onDismiss)
            .transition(theme.reduceMotion ? .identity : .opacity)
        }
    }
}

/// LD-CONFIRM: Standard confirmation dialog built on `LindoModalShell(.compact)` supporting 3-button
/// alternate actions, inline error caption, and header `titleAction` slot.
public struct LindoConfirmDialog<TitleAction: View, Extra: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let open: Bool
    public let onDismiss: () -> Void
    public let onConfirm: () -> Void
    public let title: String
    public let description: String?
    public let iconName: String?
    public let confirmLabel: String
    public let cancelLabel: String
    public let alternateLabel: String?
    public let onAlternate: (() -> Void)?
    public let errorText: String?
    public let hideCancel: Bool
    public let destructive: Bool
    public let loading: Bool
    /// Optional UI automation identifier forwarded to the underlying `LindoModalShell`.
    public let accessibilityId: String?
    private let hasTitleAction: Bool
    private let hasExtra: Bool
    private let titleAction: TitleAction
    private let extraContent: Extra

    /// Creates a confirmation dialog with `titleAction` and `extraContent` slots.
    public init(
        open: Bool,
        onDismiss: @escaping () -> Void,
        onConfirm: @escaping () -> Void,
        title: String,
        description: String? = nil,
        iconName: String? = nil,
        confirmLabel: String = "确认",
        cancelLabel: String = "取消",
        alternateLabel: String? = nil,
        onAlternate: (() -> Void)? = nil,
        errorText: String? = nil,
        hideCancel: Bool = false,
        destructive: Bool = false,
        loading: Bool = false,
        accessibilityId: String? = nil,
        @ViewBuilder titleAction: () -> TitleAction,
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
        self.alternateLabel = alternateLabel
        self.onAlternate = onAlternate
        self.errorText = errorText
        self.hideCancel = hideCancel
        self.destructive = destructive
        self.loading = loading
        self.accessibilityId = accessibilityId
        self.hasTitleAction = TitleAction.self != EmptyView.self
        self.hasExtra = Extra.self != EmptyView.self
        self.titleAction = titleAction()
        self.extraContent = extraContent()
    }

    /// Creates a confirmation dialog with an `extraContent` slot.
    public init(
        open: Bool,
        onDismiss: @escaping () -> Void,
        onConfirm: @escaping () -> Void,
        title: String,
        description: String? = nil,
        iconName: String? = nil,
        confirmLabel: String = "确认",
        cancelLabel: String = "取消",
        alternateLabel: String? = nil,
        onAlternate: (() -> Void)? = nil,
        errorText: String? = nil,
        hideCancel: Bool = false,
        destructive: Bool = false,
        loading: Bool = false,
        accessibilityId: String? = nil,
        @ViewBuilder extraContent: () -> Extra
    ) where TitleAction == EmptyView {
        self.init(
            open: open,
            onDismiss: onDismiss,
            onConfirm: onConfirm,
            title: title,
            description: description,
            iconName: iconName,
            confirmLabel: confirmLabel,
            cancelLabel: cancelLabel,
            alternateLabel: alternateLabel,
            onAlternate: onAlternate,
            errorText: errorText,
            hideCancel: hideCancel,
            destructive: destructive,
            loading: loading,
            accessibilityId: accessibilityId,
            titleAction: { EmptyView() },
            extraContent: extraContent
        )
    }

    /// Creates a standard confirmation dialog without custom slots.
    public init(
        open: Bool,
        onDismiss: @escaping () -> Void,
        onConfirm: @escaping () -> Void,
        title: String,
        description: String? = nil,
        iconName: String? = nil,
        confirmLabel: String = "确认",
        cancelLabel: String = "取消",
        alternateLabel: String? = nil,
        onAlternate: (() -> Void)? = nil,
        errorText: String? = nil,
        hideCancel: Bool = false,
        destructive: Bool = false,
        loading: Bool = false,
        accessibilityId: String? = nil
    ) where TitleAction == EmptyView, Extra == EmptyView {
        self.init(
            open: open,
            onDismiss: onDismiss,
            onConfirm: onConfirm,
            title: title,
            description: description,
            iconName: iconName,
            confirmLabel: confirmLabel,
            cancelLabel: cancelLabel,
            alternateLabel: alternateLabel,
            onAlternate: onAlternate,
            errorText: errorText,
            hideCancel: hideCancel,
            destructive: destructive,
            loading: loading,
            accessibilityId: accessibilityId,
            titleAction: { EmptyView() },
            extraContent: { EmptyView() }
        )
    }

    public var body: some View {
        let resolvedId = (accessibilityId?.isEmpty == false ? accessibilityId : nil) ?? "lindo.confirm_dialog"
        LindoModalShell(
            open: open,
            onDismiss: { if !loading { onDismiss() } },
            title: title,
            iconName: iconName,
            size: .compact,
            busy: loading,
            accessibilityId: resolvedId,
            headerActions: {
                if hasTitleAction { titleAction }
            },
            footer: {
                if !hideCancel {
                    LindoButton(cancelLabel, variant: .tonal, enabled: !loading, action: onDismiss)
                }
                if let alternateLabel, !alternateLabel.isEmpty, let onAlternate {
                    LindoButton(alternateLabel, variant: .ghost, enabled: !loading, action: onAlternate)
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
                if let errorText, !errorText.isEmpty {
                    LindoStatusBanner(kind: .error, title: errorText, variant: .inline)
                }
                if hasExtra { extraContent }
            }
        }
    }
}
