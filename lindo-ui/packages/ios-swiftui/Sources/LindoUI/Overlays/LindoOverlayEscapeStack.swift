// Lindo UI iOS / macOS SwiftUI — Scene/Window-Scoped LIFO Topmost Escape Coordinator for Multi-Overlay Stacks
import Combine
import SwiftUI

/// Coordinates Escape / Cancel keyboard dismissal and topmost-overlay shortcut gating across nested
/// `LindoModalShell`, `LindoImageLightbox`, `LindoBottomSheet`, `LindoPopoverMenu`, and other overlays
/// so ONLY the topmost active layer handles Escape or bare keyboard shortcuts.
///
/// Each `LindoThemeRoot` owns an isolated instance injected via `EnvironmentValues.lindoEscapeStack`,
/// enabling multi-window macOS / iPadOS scenes without cross-window interference; unrooted views fall
/// back safely to `LindoOverlayEscapeStack.shared`.
@MainActor
public final class LindoOverlayEscapeStack: ObservableObject {
    /// Backwards-compatible process-wide fallback stack used when outside `LindoThemeRoot`.
    public static let shared = LindoOverlayEscapeStack()

    private var stack: [UUID] = []

    /// Published token of the current topmost overlay; non-topmost overlays unmount their shortcuts.
    @Published public private(set) var topToken: UUID?

    public init() {}

    /// Current number of active overlays registered on the stack.
    public var depth: Int { stack.count }

    /// Registers `token` at the top of the LIFO overlay stack.
    public func push(_ token: UUID) {
        stack.removeAll { $0 == token }
        stack.append(token)
        topToken = stack.last
    }

    /// Removes `token` from the stack regardless of its position.
    public func pop(_ token: UUID) {
        stack.removeAll { $0 == token }
        topToken = stack.last
    }

    /// Returns `true` if and only if `token` is currently the topmost active overlay.
    public func isTopmost(_ token: UUID) -> Bool {
        stack.last == token
    }

    /// Clears all tokens (primarily for deterministic unit test teardown).
    public func reset() {
        stack.removeAll()
        topToken = nil
    }
}

private struct LindoEscapeStackEnvironmentKey: EnvironmentKey {
    static var defaultValue: LindoOverlayEscapeStack {
        MainActor.assumeIsolated { LindoOverlayEscapeStack.shared }
    }
}

public extension EnvironmentValues {
    /// Window/scene-scoped overlay escape coordinator injected by `LindoThemeRoot`
    /// (falls back to `LindoOverlayEscapeStack.shared` outside a theme root).
    var lindoEscapeStack: LindoOverlayEscapeStack {
        get { self[LindoEscapeStackEnvironmentKey.self] }
        set { self[LindoEscapeStackEnvironmentKey.self] = newValue }
    }
}

/// Subscribes a SwiftUI subtree live to `@Published` changes on a `LindoOverlayEscapeStack`
/// obtained from `@Environment(\.lindoEscapeStack)`.
internal struct LindoEscapeStackObserver<Content: View>: View {
    @ObservedObject var stack: LindoOverlayEscapeStack
    let content: (LindoOverlayEscapeStack) -> Content

    init(
        stack: LindoOverlayEscapeStack,
        @ViewBuilder content: @escaping (LindoOverlayEscapeStack) -> Content
    ) {
        self.stack = stack
        self.content = content
    }

    var body: some View {
        content(stack)
    }
}

private struct LindoEscapeDismissModifier: ViewModifier {
    let externalToken: UUID?
    let active: Bool
    let enabled: Bool
    let onDismiss: () -> Void

    @Environment(\.lindoEscapeStack) private var escapeStack
    @State private var fallbackToken = UUID()

    private var token: UUID {
        externalToken ?? fallbackToken
    }

    func body(content: Content) -> some View {
        content
            .overlay {
                LindoEscapeStackObserver(stack: escapeStack) { observedStack in
                    if active && enabled && observedStack.topToken == token {
                        Button(action: {
                            if observedStack.isTopmost(token) {
                                onDismiss()
                            }
                        }) {
                            EmptyView()
                        }
                        .keyboardShortcut(.cancelAction)
                        .frame(width: 0, height: 0)
                        .opacity(0.001)
                        .accessibilityHidden(true)
                    }
                }
            }
            .onAppear {
                if active {
                    escapeStack.push(token)
                }
            }
            .onChange(of: active) { isNowActive in
                if isNowActive {
                    escapeStack.push(token)
                } else {
                    escapeStack.pop(token)
                }
            }
            .onDisappear {
                escapeStack.pop(token)
            }
    }
}

private struct LindoOverlayPresenceModifier: ViewModifier {
    let active: Bool

    @Environment(\.lindoEscapeStack) private var escapeStack
    @State private var token = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear {
                if active {
                    escapeStack.push(token)
                }
            }
            .onChange(of: active) { isNowActive in
                if isNowActive {
                    escapeStack.push(token)
                } else {
                    escapeStack.pop(token)
                }
            }
            .onDisappear {
                escapeStack.pop(token)
            }
    }
}

public extension View {
    /// Registers an overlay in the active scene's LIFO `LindoOverlayEscapeStack` and wires Escape dismissal
    /// strictly to the topmost open layer.
    func lindoEscapeDismiss(active: Bool, enabled: Bool, onDismiss: @escaping () -> Void) -> some View {
        modifier(LindoEscapeDismissModifier(externalToken: nil, active: active, enabled: enabled, onDismiss: onDismiss))
    }

    /// Registers an overlay using a caller-owned `token` so the same token can gate additional
    /// topmost-only keyboard shortcuts (e.g. `LindoImageLightbox` arrow and zoom keys).
    func lindoEscapeDismiss(token: UUID, active: Bool, enabled: Bool, onDismiss: @escaping () -> Void) -> some View {
        modifier(LindoEscapeDismissModifier(externalToken: token, active: active, enabled: enabled, onDismiss: onDismiss))
    }

    /// Registers a native SwiftUI overlay (such as `.sheet` or `.popover`) on `lindoEscapeStack` while
    /// presented so background `Cmd+W` and Lightbox bare shortcuts pause cleanly.
    func lindoOverlayPresence(active: Bool) -> some View {
        modifier(LindoOverlayPresenceModifier(active: active))
    }
}
