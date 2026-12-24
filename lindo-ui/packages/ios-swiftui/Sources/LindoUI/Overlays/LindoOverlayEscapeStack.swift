// Lindo UI iOS / macOS SwiftUI — Shared LIFO Topmost Escape Coordinator for Multi-Overlay Stacks
import Combine
import SwiftUI

/// Coordinates Escape / Cancel keyboard dismissal across nested `LindoModalShell`,
/// `LindoImageLightbox`, and other overlays so ONLY the topmost active layer mounts
/// `.keyboardShortcut(.cancelAction)`, preventing SwiftUI multi-button shortcut swallowing.
@MainActor
public final class LindoOverlayEscapeStack: ObservableObject {
    /// Process-wide singleton stack tracking open overlay tokens in LIFO order.
    public static let shared = LindoOverlayEscapeStack()

    private var stack: [UUID] = []

    /// Published token of the current topmost overlay; non-topmost overlays unmount their cancel shortcut.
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

private struct LindoEscapeDismissModifier: ViewModifier {
    let active: Bool
    let enabled: Bool
    let onDismiss: () -> Void

    @State private var token = UUID()
    @ObservedObject private var escapeStack = LindoOverlayEscapeStack.shared

    func body(content: Content) -> some View {
        content
            .overlay {
                if active && enabled && escapeStack.topToken == token {
                    Button(action: {
                        if escapeStack.isTopmost(token) {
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
    /// Registers an overlay in the shared LIFO `LindoOverlayEscapeStack` and wires Escape dismissal
    /// strictly to the topmost open layer.
    func lindoEscapeDismiss(active: Bool, enabled: Bool, onDismiss: @escaping () -> Void) -> some View {
        modifier(LindoEscapeDismissModifier(active: active, enabled: enabled, onDismiss: onDismiss))
    }
}
