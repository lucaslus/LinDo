// Lindo UI iOS / macOS SwiftUI — L4 Overlays: LindoBottomSheet (1:1 parity with Android Compose + native iOS .sheet)
import SwiftUI

/// Internal reusable sheet surface rendered inside `.sheet` (used by both `LindoBottomSheet` and `.lindoBottomSheet(...)`).
private struct LindoBottomSheetSurface<HeaderActions: View, Footer: View, Content: View>: View {
    @Environment(\.lindoTheme) private var theme

    @Binding var isPresented: Bool
    let title: String?
    let subtitle: String?
    let showHandle: Bool
    let hideCloseButton: Bool
    let hasHeaderActions: Bool
    let hasFooter: Bool
    let headerActions: HeaderActions
    let footer: Footer
    let content: Content

    var body: some View {
        let p = theme.palette
        let hasHeaderMeta = !(title?.isEmpty ?? true) || !(subtitle?.isEmpty ?? true) || hasHeaderActions
        let hasHeader = hasHeaderMeta || !hideCloseButton

        VStack(spacing: 0) {
            if showHandle {
                Capsule()
                    .fill(p.surface.hairline)
                    .frame(width: 32, height: 3.5)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
            }

            if hasHeader {
                HStack(spacing: 8) {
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
                        LindoIconButton(iconName: "Close", label: "关闭抽屉", size: .sm) {
                            isPresented = false
                        }
                    }
                }
                .padding(.leading, 16)
                .padding(.trailing, 6)
                .padding(.vertical, 6)

                if hasHeaderMeta {
                    LindoDivider(soft: true)
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if hasFooter {
                LindoDivider(soft: true)
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    footer
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
        .background(p.surface.elevatedSurface.ignoresSafeArea())
        .accessibilityIdentifier("lindo.bottom_sheet")
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.hidden)
    }
}

/// Idiomatic SwiftUI ViewModifier attaching a LindoBottomSheet directly to any host view (avoids 0×0 anchor views).
public struct LindoBottomSheetModifier<HeaderActions: View, Footer: View, SheetContent: View>: ViewModifier {
    @Environment(\.lindoTheme) private var theme
    @Environment(\.lindoEscapeStack) private var escapeStack

    @Binding public var isPresented: Bool
    public let title: String?
    public let subtitle: String?
    public let showHandle: Bool
    public let hideCloseButton: Bool
    private let hasHeaderActions: Bool
    private let hasFooter: Bool
    private let headerActions: () -> HeaderActions
    private let footer: () -> Footer
    private let sheetContent: () -> SheetContent

    public init(
        isPresented: Binding<Bool>,
        title: String? = nil,
        subtitle: String? = nil,
        showHandle: Bool = true,
        hideCloseButton: Bool = false,
        @ViewBuilder headerActions: @escaping () -> HeaderActions,
        @ViewBuilder footer: @escaping () -> Footer,
        @ViewBuilder content: @escaping () -> SheetContent
    ) {
        self._isPresented = isPresented
        self.title = title
        self.subtitle = subtitle
        self.showHandle = showHandle
        self.hideCloseButton = hideCloseButton
        self.hasHeaderActions = HeaderActions.self != EmptyView.self
        self.hasFooter = Footer.self != EmptyView.self
        self.headerActions = headerActions
        self.footer = footer
        self.sheetContent = content
    }

    public func body(content: Content) -> some View {
        content
            .lindoOverlayPresence(active: isPresented)
            .sheet(isPresented: $isPresented) {
                LindoBottomSheetSurface(
                    isPresented: $isPresented,
                    title: title,
                    subtitle: subtitle,
                    showHandle: showHandle,
                    hideCloseButton: hideCloseButton,
                    hasHeaderActions: hasHeaderActions,
                    hasFooter: hasFooter,
                    headerActions: headerActions(),
                    footer: footer(),
                    content: sheetContent()
                )
                .environment(\.lindoTheme, theme)
                .environment(\.lindoEscapeStack, escapeStack)
            }
    }
}

public extension View {
    /// Preferred SwiftUI modifier for presenting a canonical `LindoBottomSheet` with optional `headerActions` and `footer`.
    func lindoBottomSheet<HeaderActions: View, Footer: View, Content: View>(
        isPresented: Binding<Bool>,
        title: String? = nil,
        subtitle: String? = nil,
        showHandle: Bool = true,
        hideCloseButton: Bool = false,
        @ViewBuilder headerActions: @escaping () -> HeaderActions,
        @ViewBuilder footer: @escaping () -> Footer,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        modifier(
            LindoBottomSheetModifier(
                isPresented: isPresented,
                title: title,
                subtitle: subtitle,
                showHandle: showHandle,
                hideCloseButton: hideCloseButton,
                headerActions: headerActions,
                footer: footer,
                content: content
            )
        )
    }

    /// Preferred SwiftUI modifier for presenting a canonical `LindoBottomSheet` with a `footer` slot.
    func lindoBottomSheet<Footer: View, Content: View>(
        isPresented: Binding<Bool>,
        title: String? = nil,
        subtitle: String? = nil,
        showHandle: Bool = true,
        hideCloseButton: Bool = false,
        @ViewBuilder footer: @escaping () -> Footer,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        lindoBottomSheet(
            isPresented: isPresented,
            title: title,
            subtitle: subtitle,
            showHandle: showHandle,
            hideCloseButton: hideCloseButton,
            headerActions: { EmptyView() },
            footer: footer,
            content: content
        )
    }

    /// Preferred SwiftUI modifier for presenting a canonical `LindoBottomSheet`.
    func lindoBottomSheet<Content: View>(
        isPresented: Binding<Bool>,
        title: String? = nil,
        subtitle: String? = nil,
        showHandle: Bool = true,
        hideCloseButton: Bool = false,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        lindoBottomSheet(
            isPresented: isPresented,
            title: title,
            subtitle: subtitle,
            showHandle: showHandle,
            hideCloseButton: hideCloseButton,
            headerActions: { EmptyView() },
            footer: { EmptyView() },
            content: content
        )
    }
}

/// LD-SHEET: Adaptive-height mobile bottom sheet built on native SwiftUI `.sheet` with crisp `elevatedSurface` (zero blur),
/// restrained `32×3.5pt` handle, scene-scoped `lindoEscapeStack` registration, and visible close button even when `title` is omitted.
///
/// Prefer the `.lindoBottomSheet(...)` view modifier on a real host view in idiomatic SwiftUI screens;
/// this struct is preserved for 1:1 cross-platform parity across all 99 canonical Lindo UI symbols.
public struct LindoBottomSheet<HeaderActions: View, Footer: View, Content: View>: View {
    @Environment(\.lindoTheme) private var theme
    @Environment(\.lindoEscapeStack) private var escapeStack

    @Binding public var isPresented: Bool
    public let title: String?
    public let subtitle: String?
    public let showHandle: Bool
    public let hideCloseButton: Bool
    private let hasHeaderActions: Bool
    private let hasFooter: Bool
    private let headerActions: HeaderActions
    private let footer: Footer
    private let content: Content

    public init(
        isPresented: Binding<Bool>,
        title: String? = nil,
        subtitle: String? = nil,
        showHandle: Bool = true,
        hideCloseButton: Bool = false,
        @ViewBuilder headerActions: () -> HeaderActions,
        @ViewBuilder footer: () -> Footer,
        @ViewBuilder content: () -> Content
    ) {
        self._isPresented = isPresented
        self.title = title
        self.subtitle = subtitle
        self.showHandle = showHandle
        self.hideCloseButton = hideCloseButton
        self.hasHeaderActions = HeaderActions.self != EmptyView.self
        self.hasFooter = Footer.self != EmptyView.self
        self.headerActions = headerActions()
        self.footer = footer()
        self.content = content()
    }

    /// Creates a bottom sheet with a `footer` slot and no `headerActions`.
    public init(
        isPresented: Binding<Bool>,
        title: String? = nil,
        subtitle: String? = nil,
        showHandle: Bool = true,
        hideCloseButton: Bool = false,
        @ViewBuilder footer: () -> Footer,
        @ViewBuilder content: () -> Content
    ) where HeaderActions == EmptyView {
        self.init(
            isPresented: isPresented,
            title: title,
            subtitle: subtitle,
            showHandle: showHandle,
            hideCloseButton: hideCloseButton,
            headerActions: { EmptyView() },
            footer: footer,
            content: content
        )
    }

    public init(
        isPresented: Binding<Bool>,
        title: String? = nil,
        subtitle: String? = nil,
        showHandle: Bool = true,
        hideCloseButton: Bool = false,
        @ViewBuilder content: () -> Content
    ) where HeaderActions == EmptyView, Footer == EmptyView {
        self.init(
            isPresented: isPresented,
            title: title,
            subtitle: subtitle,
            showHandle: showHandle,
            hideCloseButton: hideCloseButton,
            headerActions: { EmptyView() },
            footer: { EmptyView() },
            content: content
        )
    }

    public var body: some View {
        EmptyView()
            .lindoOverlayPresence(active: isPresented)
            .sheet(isPresented: $isPresented) {
                LindoBottomSheetSurface(
                    isPresented: $isPresented,
                    title: title,
                    subtitle: subtitle,
                    showHandle: showHandle,
                    hideCloseButton: hideCloseButton,
                    hasHeaderActions: hasHeaderActions,
                    hasFooter: hasFooter,
                    headerActions: headerActions,
                    footer: footer,
                    content: content
                )
                .environment(\.lindoTheme, theme)
                .environment(\.lindoEscapeStack, escapeStack)
            }
    }
}
