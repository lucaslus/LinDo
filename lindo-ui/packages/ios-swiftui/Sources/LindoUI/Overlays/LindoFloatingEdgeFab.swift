// Lindo UI iOS / macOS SwiftUI — L4 Overlays: LindoFloatingEdgeFab (LD-EDGE-FAB, Wave 3 P2)
import Foundation
import SwiftUI

/// Magnetic resting horizontal edge for `LindoFloatingEdgeFab`.
public enum LindoFabEdge: String, Sendable, Equatable, Hashable, CaseIterable {
    case left
    case right
}

/// LD-EDGE-FAB: Magnetic edge-docking floating action button.
///
/// Composes `LindoFloatingGlassBar` when `!lightweightFlat && !palette.isLightweight` (never applies
/// direct blur outside `LindoNavigation.swift`), tracks drags in the stationary parent coordinate space
/// via `@GestureState` so OS gesture cancellation snaps cleanly back without firing `onClick`, and
/// enforces `>= 44×44pt` hit targets.
public struct LindoFloatingEdgeFab<Content: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let edge: LindoFabEdge
    public let yRatio: CGFloat
    public let minYRatio: CGFloat
    public let maxYRatio: CGFloat
    public let onEdgeChange: ((LindoFabEdge, CGFloat) -> Void)?
    public let onClick: () -> Void
    public let label: String
    public let loading: Bool
    public let draggable: Bool
    public let iconName: String
    public let lightweightFlat: Bool
    public let accessibilityId: String?

    private let hasCustomContent: Bool
    private let customContent: Content

    private struct DragSnapshot: Equatable {
        var active: Bool = false
        var translation: CGSize = .zero
    }

    @State private var dockedEdge: LindoFabEdge
    @State private var dockedYRatio: CGFloat
    @State private var lastDragEndUptime: TimeInterval = 0
    @GestureState private var dragSnapshot = DragSnapshot()

    private static var coordSpaceName: String { "lindo.floating_edge_fab.bounds" }
    private static var edgeMargin: CGFloat { 14 }
    private static var estimatedHalfWidth: CGFloat { 32 }
    private static var dragThreshold: CGFloat { 8 }

    /// Creates a floating edge FAB with custom inner `content`.
    public init(
        edge: LindoFabEdge = .right,
        yRatio: CGFloat = 0.78,
        minYRatio: CGFloat = 0.15,
        maxYRatio: CGFloat = 0.85,
        onEdgeChange: ((LindoFabEdge, CGFloat) -> Void)? = nil,
        onClick: @escaping () -> Void,
        label: String = "悬浮快捷操作",
        loading: Bool = false,
        draggable: Bool = true,
        iconName: String = "Refresh",
        lightweightFlat: Bool = false,
        accessibilityId: String? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.edge = edge
        self.yRatio = yRatio
        self.minYRatio = minYRatio
        self.maxYRatio = maxYRatio
        self.onEdgeChange = onEdgeChange
        self.onClick = onClick
        self.label = label
        self.loading = loading
        self.draggable = draggable
        self.iconName = iconName
        self.lightweightFlat = lightweightFlat
        self.accessibilityId = accessibilityId
        self.hasCustomContent = Content.self != EmptyView.self
        self.customContent = content()
        self._dockedEdge = State(initialValue: edge)
        self._dockedYRatio = State(initialValue: Self.clampedYRatio(yRatio, minYRatio: minYRatio, maxYRatio: maxYRatio))
    }

    /// Creates a floating edge FAB using a canonical `iconName` (defaults to `"Refresh"`).
    public init(
        edge: LindoFabEdge = .right,
        yRatio: CGFloat = 0.78,
        minYRatio: CGFloat = 0.15,
        maxYRatio: CGFloat = 0.85,
        onEdgeChange: ((LindoFabEdge, CGFloat) -> Void)? = nil,
        onClick: @escaping () -> Void,
        label: String = "悬浮快捷操作",
        loading: Bool = false,
        draggable: Bool = true,
        iconName: String = "Refresh",
        lightweightFlat: Bool = false,
        accessibilityId: String? = nil
    ) where Content == EmptyView {
        self.init(
            edge: edge,
            yRatio: yRatio,
            minYRatio: minYRatio,
            maxYRatio: maxYRatio,
            onEdgeChange: onEdgeChange,
            onClick: onClick,
            label: label,
            loading: loading,
            draggable: draggable,
            iconName: iconName,
            lightweightFlat: lightweightFlat,
            accessibilityId: accessibilityId,
            content: { EmptyView() }
        )
    }

    /// Clamps a raw vertical ratio into `[minYRatio, maxYRatio]` (bounded within `[0, 1]`),
    /// returning a safe default when given non-finite input.
    public static func clampedYRatio(
        _ raw: CGFloat,
        minYRatio: CGFloat = 0.15,
        maxYRatio: CGFloat = 0.85
    ) -> CGFloat {
        let safeMin = minYRatio.isFinite ? min(1, max(0, minYRatio)) : 0.15
        let safeMax = maxYRatio.isFinite ? min(1, max(0, maxYRatio)) : 0.85
        let lo = min(safeMin, safeMax)
        let hi = max(safeMin, safeMax)
        guard raw.isFinite else { return min(hi, max(lo, 0.78)) }
        return min(hi, max(lo, raw))
    }

    /// Resolves which horizontal edge the FAB should magnetically snap to based on container center X.
    public static func resolvedEdge(
        centerX: CGFloat,
        containerWidth: CGFloat,
        fallback: LindoFabEdge = .right
    ) -> LindoFabEdge {
        guard containerWidth.isFinite, containerWidth > 0, centerX.isFinite else {
            return fallback
        }
        return centerX < (containerWidth / 2) ? .left : .right
    }

    /// Returns `true` when drag distance reaches or exceeds `threshold` (`8pt` default),
    /// suppressing accidental tap invocation on release.
    public static func isDragDistance(_ translation: CGSize, threshold: CGFloat = 8) -> Bool {
        guard translation.width.isFinite, translation.height.isFinite, threshold.isFinite else {
            return false
        }
        return hypot(translation.width, translation.height) >= max(0, threshold)
    }

    @ViewBuilder
    private var fabButtonCore: some View {
        let p = theme.palette
        Button(action: {
            let sinceDrag = ProcessInfo.processInfo.systemUptime - lastDragEndUptime
            guard !loading, !dragSnapshot.active, sinceDrag >= 0.15 else { return }
            onClick()
        }) {
            Group {
                if loading {
                    LindoSpinner(size: 18, color: p.accent, label: nil)
                } else if hasCustomContent {
                    customContent
                } else {
                    LindoIcon(iconName, size: 19, color: p.surface.inkPrimary)
                }
            }
            .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(loading)
        .accessibilityLabel(label)
        .accessibilityValue(loading ? "加载中" : (dockedEdge == .left ? "停靠左侧" : "停靠右侧"))
        .lindoAccessibilityId(accessibilityId)
    }

    @ViewBuilder
    private var fabChrome: some View {
        let p = theme.palette
        Group {
            if !lightweightFlat && !p.isLightweight {
                LindoFloatingGlassBar(compactPadding: true) {
                    fabButtonCore
                }
                .shadow(color: p.semantic.scrimModal.opacity(0.20), radius: 9, y: 3)
            } else {
                let corner = p.radius(.pill)
                fabButtonCore
                    .background(
                        p.surface.elevatedSurface,
                        in: RoundedRectangle(cornerRadius: corner, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                    }
            }
        }
        .scaleEffect(dragSnapshot.active ? 0.95 : 1.0)
        .animation(theme.reduceMotion ? nil : .easeOut(duration: 0.12), value: dragSnapshot.active)
    }

    public var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let height = max(proxy.size.height, 1)
            let safeHalfW = min(Self.estimatedHalfWidth, width / 2)
            let leftX = min(width / 2, Self.edgeMargin + safeHalfW)
            let rightX = max(width / 2, width - Self.edgeMargin - safeHalfW)
            let anchorX = dockedEdge == .left ? leftX : rightX
            let clampedRatio = Self.clampedYRatio(dockedYRatio, minYRatio: minYRatio, maxYRatio: maxYRatio)
            let anchorY = height * clampedRatio

            let activeDx = draggable ? dragSnapshot.translation.width : 0
            let activeDy = draggable ? dragSnapshot.translation.height : 0
            let liveX = min(max(safeHalfW, anchorX + activeDx), max(safeHalfW, width - safeHalfW))
            let minY = height * Self.clampedYRatio(minYRatio, minYRatio: 0, maxYRatio: 1)
            let maxY = height * Self.clampedYRatio(maxYRatio, minYRatio: 0, maxYRatio: 1)
            let liveY = min(max(min(minY, maxY), anchorY + activeDy), max(minY, maxY))

            let dragGesture = DragGesture(
                minimumDistance: Self.dragThreshold,
                coordinateSpace: .named(Self.coordSpaceName)
            )
            .updating($dragSnapshot) { value, state, _ in
                guard draggable else { return }
                state = DragSnapshot(
                    active: Self.isDragDistance(value.translation, threshold: Self.dragThreshold),
                    translation: value.translation
                )
            }
            .onEnded { value in
                guard draggable, Self.isDragDistance(value.translation, threshold: Self.dragThreshold) else {
                    return
                }
                lastDragEndUptime = ProcessInfo.processInfo.systemUptime
                let finalX = anchorX + value.translation.width
                let finalY = anchorY + value.translation.height
                let nextEdge = Self.resolvedEdge(centerX: finalX, containerWidth: width, fallback: dockedEdge)
                let nextRatio = Self.clampedYRatio(
                    height > 0 ? (finalY / height) : clampedRatio,
                    minYRatio: minYRatio,
                    maxYRatio: maxYRatio
                )
                if theme.reduceMotion {
                    dockedEdge = nextEdge
                    dockedYRatio = nextRatio
                } else {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        dockedEdge = nextEdge
                        dockedYRatio = nextRatio
                    }
                }
                onEdgeChange?(nextEdge, nextRatio)
            }

            fabChrome
                .simultaneousGesture(dragGesture, including: draggable ? .all : .none)
                .position(x: liveX, y: liveY)
        }
        .coordinateSpace(name: Self.coordSpaceName)
        .onChange(of: edge) { next in
            dockedEdge = next
        }
        .onChange(of: yRatio) { next in
            dockedYRatio = Self.clampedYRatio(next, minYRatio: minYRatio, maxYRatio: maxYRatio)
        }
    }
}
