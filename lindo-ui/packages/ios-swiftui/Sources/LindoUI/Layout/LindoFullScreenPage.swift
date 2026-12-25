// Lindo UI iOS / macOS SwiftUI — L3 Layout: LindoFullScreenPage (1:1 parity with Android Compose)
import SwiftUI

/// LD-FULLSCREEN-PAGE: Canonical full-screen sub-page shell unifying safe areas, top bar,
/// keyboard avoidance, and optional sticky footer across mobile platforms and `NavigationStack`.
public struct LindoFullScreenPage<TopBar: View, TopBarTrailing: View, Footer: View, Content: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let title: String?
    public let subtitle: String?
    public let onBack: (() -> Void)?
    public let backLabel: String
    public let containerColor: Color?
    public let imePadding: Bool
    public let showTopBarDivider: Bool
    public let accessibilityId: String?

    private let hasCustomTopBar: Bool
    private let hasTopBarTrailing: Bool
    private let hasFooter: Bool
    private let topBar: TopBar
    private let topBarTrailing: TopBarTrailing
    private let footer: Footer
    private let content: Content

    /// Creates a full-screen page with full custom top bar, top-bar trailing, and footer slots.
    public init(
        title: String? = nil,
        subtitle: String? = nil,
        onBack: (() -> Void)? = nil,
        backLabel: String = "返回",
        containerColor: Color? = nil,
        imePadding: Bool = true,
        showTopBarDivider: Bool = true,
        accessibilityId: String? = nil,
        @ViewBuilder topBar: () -> TopBar,
        @ViewBuilder topBarTrailing: () -> TopBarTrailing,
        @ViewBuilder footer: () -> Footer,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.onBack = onBack
        self.backLabel = backLabel
        self.containerColor = containerColor
        self.imePadding = imePadding
        self.showTopBarDivider = showTopBarDivider
        self.accessibilityId = accessibilityId
        self.hasCustomTopBar = TopBar.self != EmptyView.self
        self.hasTopBarTrailing = TopBarTrailing.self != EmptyView.self
        self.hasFooter = Footer.self != EmptyView.self
        self.topBar = topBar()
        self.topBarTrailing = topBarTrailing()
        self.footer = footer()
        self.content = content()
    }

    /// Creates a full-screen page with built-in `LindoPageTopBar`, trailing header actions, and a sticky footer.
    public init(
        title: String? = nil,
        subtitle: String? = nil,
        onBack: (() -> Void)? = nil,
        backLabel: String = "返回",
        containerColor: Color? = nil,
        imePadding: Bool = true,
        showTopBarDivider: Bool = true,
        accessibilityId: String? = nil,
        @ViewBuilder topBarTrailing: () -> TopBarTrailing,
        @ViewBuilder footer: () -> Footer,
        @ViewBuilder content: () -> Content
    ) where TopBar == EmptyView {
        self.init(
            title: title,
            subtitle: subtitle,
            onBack: onBack,
            backLabel: backLabel,
            containerColor: containerColor,
            imePadding: imePadding,
            showTopBarDivider: showTopBarDivider,
            accessibilityId: accessibilityId,
            topBar: { EmptyView() },
            topBarTrailing: topBarTrailing,
            footer: footer,
            content: content
        )
    }

    /// Creates a full-screen page with built-in `LindoPageTopBar` and trailing header actions.
    public init(
        title: String? = nil,
        subtitle: String? = nil,
        onBack: (() -> Void)? = nil,
        backLabel: String = "返回",
        containerColor: Color? = nil,
        imePadding: Bool = true,
        showTopBarDivider: Bool = true,
        accessibilityId: String? = nil,
        @ViewBuilder topBarTrailing: () -> TopBarTrailing,
        @ViewBuilder content: () -> Content
    ) where TopBar == EmptyView, Footer == EmptyView {
        self.init(
            title: title,
            subtitle: subtitle,
            onBack: onBack,
            backLabel: backLabel,
            containerColor: containerColor,
            imePadding: imePadding,
            showTopBarDivider: showTopBarDivider,
            accessibilityId: accessibilityId,
            topBar: { EmptyView() },
            topBarTrailing: topBarTrailing,
            footer: { EmptyView() },
            content: content
        )
    }

    /// Creates a full-screen page with a sticky footer and built-in `LindoPageTopBar`.
    public init(
        title: String? = nil,
        subtitle: String? = nil,
        onBack: (() -> Void)? = nil,
        backLabel: String = "返回",
        containerColor: Color? = nil,
        imePadding: Bool = true,
        showTopBarDivider: Bool = true,
        accessibilityId: String? = nil,
        @ViewBuilder footer: () -> Footer,
        @ViewBuilder content: () -> Content
    ) where TopBar == EmptyView, TopBarTrailing == EmptyView {
        self.init(
            title: title,
            subtitle: subtitle,
            onBack: onBack,
            backLabel: backLabel,
            containerColor: containerColor,
            imePadding: imePadding,
            showTopBarDivider: showTopBarDivider,
            accessibilityId: accessibilityId,
            topBar: { EmptyView() },
            topBarTrailing: { EmptyView() },
            footer: footer,
            content: content
        )
    }

    /// Creates a full-screen page with a custom top bar slot.
    public init(
        onBack: (() -> Void)? = nil,
        containerColor: Color? = nil,
        imePadding: Bool = true,
        accessibilityId: String? = nil,
        @ViewBuilder topBar: () -> TopBar,
        @ViewBuilder content: () -> Content
    ) where TopBarTrailing == EmptyView, Footer == EmptyView {
        self.init(
            title: nil,
            subtitle: nil,
            onBack: onBack,
            backLabel: "返回",
            containerColor: containerColor,
            imePadding: imePadding,
            showTopBarDivider: true,
            accessibilityId: accessibilityId,
            topBar: topBar,
            topBarTrailing: { EmptyView() },
            footer: { EmptyView() },
            content: content
        )
    }

    /// Creates a full-screen page with standard `LindoPageTopBar` and main body content.
    public init(
        title: String? = nil,
        subtitle: String? = nil,
        onBack: (() -> Void)? = nil,
        backLabel: String = "返回",
        containerColor: Color? = nil,
        imePadding: Bool = true,
        showTopBarDivider: Bool = true,
        accessibilityId: String? = nil,
        @ViewBuilder content: () -> Content
    ) where TopBar == EmptyView, TopBarTrailing == EmptyView, Footer == EmptyView {
        self.init(
            title: title,
            subtitle: subtitle,
            onBack: onBack,
            backLabel: backLabel,
            containerColor: containerColor,
            imePadding: imePadding,
            showTopBarDivider: showTopBarDivider,
            accessibilityId: accessibilityId,
            topBar: { EmptyView() },
            topBarTrailing: { EmptyView() },
            footer: { EmptyView() },
            content: content
        )
    }

    public var body: some View {
        let p = theme.palette
        let bg = containerColor ?? p.surface.canvas
        let shouldShowDefaultTopBar = !(title?.isEmpty ?? true)
            || !(subtitle?.isEmpty ?? true)
            || onBack != nil
            || hasTopBarTrailing

        let layout = VStack(spacing: 0) {
            if hasCustomTopBar {
                topBar
            } else if shouldShowDefaultTopBar {
                LindoPageTopBar(
                    title: title,
                    subtitle: subtitle,
                    onBack: onBack,
                    backLabel: backLabel,
                    showDivider: showTopBarDivider,
                    leading: { EmptyView() },
                    trailing: {
                        if hasTopBarTrailing {
                            topBarTrailing
                        }
                    }
                )
            }

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            if hasFooter {
                LindoDivider(soft: true)
                footer
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(bg.ignoresSafeArea())
        .navigationBarBackButtonHidden(onBack != nil)
        .lindoAccessibilityId(accessibilityId)

        if imePadding {
            layout
        } else {
            layout.ignoresSafeArea(.keyboard, edges: .bottom)
        }
    }
}
