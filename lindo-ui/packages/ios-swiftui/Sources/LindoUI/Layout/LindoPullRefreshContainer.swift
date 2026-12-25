// Lindo UI iOS / macOS SwiftUI — L3 Layout: LindoPullRefreshContainer (1:1 parity with Android Compose)
import SwiftUI

/// LD-PULL-REFRESH: Pull-to-refresh container encapsulating dead-zone, trigger threshold,
/// cancel-safe `@GestureState` tracking (zero idle `transform`), restrained pill indicator,
/// and an optional top-center `newItemsPillSlot` compatible with `LindoNewItemsPill`.
public struct LindoPullRefreshContainer<NewItemsPillSlot: View, Content: View>: View {
    @Environment(\.lindoTheme) private var theme
    @GestureState private var pullDistance: CGFloat = 0

    public let refreshing: Bool
    public let enabled: Bool
    public let deadZonePx: CGFloat
    public let thresholdPx: CGFloat
    public let pullLabel: String
    public let releaseLabel: String
    public let refreshingLabel: String
    public let accessibilityId: String?
    public let onRefresh: () -> Void

    private let hasNewItemsPill: Bool
    private let newItemsPillSlot: NewItemsPillSlot
    private let content: Content

    /// Creates a pull-to-refresh container with a top-center `newItemsPillSlot`.
    public init(
        refreshing: Bool,
        enabled: Bool = true,
        deadZonePx: CGFloat = 16,
        thresholdPx: CGFloat = 64,
        pullLabel: String = "下拉刷新",
        releaseLabel: String = "松开刷新",
        refreshingLabel: String = "正在刷新…",
        accessibilityId: String? = nil,
        onRefresh: @escaping () -> Void,
        @ViewBuilder newItemsPillSlot: () -> NewItemsPillSlot,
        @ViewBuilder content: () -> Content
    ) {
        self.refreshing = refreshing
        self.enabled = enabled
        self.deadZonePx = max(0, deadZonePx)
        self.thresholdPx = max(16, thresholdPx)
        self.pullLabel = pullLabel
        self.releaseLabel = releaseLabel
        self.refreshingLabel = refreshingLabel
        self.accessibilityId = accessibilityId
        self.onRefresh = onRefresh
        self.hasNewItemsPill = NewItemsPillSlot.self != EmptyView.self
        self.newItemsPillSlot = newItemsPillSlot()
        self.content = content()
    }

    /// Creates a pull-to-refresh container without a `newItemsPillSlot`.
    public init(
        refreshing: Bool,
        enabled: Bool = true,
        deadZonePx: CGFloat = 16,
        thresholdPx: CGFloat = 64,
        pullLabel: String = "下拉刷新",
        releaseLabel: String = "松开刷新",
        refreshingLabel: String = "正在刷新…",
        accessibilityId: String? = nil,
        onRefresh: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) where NewItemsPillSlot == EmptyView {
        self.init(
            refreshing: refreshing,
            enabled: enabled,
            deadZonePx: deadZonePx,
            thresholdPx: thresholdPx,
            pullLabel: pullLabel,
            releaseLabel: releaseLabel,
            refreshingLabel: refreshingLabel,
            accessibilityId: accessibilityId,
            onRefresh: onRefresh,
            newItemsPillSlot: { EmptyView() },
            content: content
        )
    }

    /// Computes effective damped pull distance beyond `deadZone`, returning `0` inside the dead zone.
    public static func effectivePullDistance(rawDy: CGFloat, deadZone: CGFloat, maxPull: CGFloat = 128) -> CGFloat {
        guard rawDy.isFinite, deadZone.isFinite, maxPull.isFinite else { return 0 }
        let net = rawDy - max(0, deadZone)
        guard net > 0 else { return 0 }
        return min(max(0, maxPull), net * 0.65)
    }

    /// Returns `true` when releasing at `effectivePull` should fire `onRefresh()`.
    public static func shouldTriggerRefresh(
        effectivePull: CGFloat,
        threshold: CGFloat,
        enabled: Bool,
        refreshing: Bool
    ) -> Bool {
        enabled && !refreshing && effectivePull.isFinite && effectivePull >= max(16, threshold)
    }

    public var body: some View {
        let p = theme.palette
        let showIndicator = refreshing || pullDistance > 0
        let readyToRelease = pullDistance >= thresholdPx
        let statusText: String = {
            if refreshing { return refreshingLabel }
            return readyToRelease ? releaseLabel : pullLabel
        }()
        let pillRadius: CGFloat = p.isLightweight ? 0 : p.radius(.pill)
        let pillShape = RoundedRectangle(cornerRadius: pillRadius, style: .continuous)

        ZStack(alignment: .top) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack(spacing: 8) {
                if showIndicator {
                    let pullProgress = thresholdPx > 0 ? min(1.0, max(0.0, pullDistance / thresholdPx)) : 0
                    HStack(spacing: 6) {
                        if refreshing {
                            LindoSpinner(size: 13, color: p.accent, label: refreshingLabel)
                        } else {
                            LindoIcon(
                                "Refresh",
                                size: 13,
                                color: readyToRelease ? p.accent : p.surface.inkSecondary
                            )
                            .rotationEffect(.degrees(theme.reduceMotion ? 0 : Double(pullProgress) * 180))
                        }
                        Text(statusText)
                            .font(theme.metaFont(12, weight: .medium))
                            .foregroundStyle(readyToRelease || refreshing ? p.surface.inkPrimary : p.surface.inkSecondary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(p.surface.elevatedSurface, in: pillShape)
                    .overlay {
                        pillShape.stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                    }
                    .shadow(color: p.semantic.scrimModal.opacity(p.isLightweight ? 0 : 0.14), radius: 8, y: 2)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(statusText)
                }

                if hasNewItemsPill {
                    newItemsPillSlot
                }
            }
            .padding(.top, showIndicator ? max(8, min(28, pullDistance * 0.3)) : 8)
            .allowsHitTesting(hasNewItemsPill)
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 10, coordinateSpace: .global)
                .updating($pullDistance) { value, state, _ in
                    guard enabled && !refreshing,
                          value.translation.height > 0,
                          abs(value.translation.height) > abs(value.translation.width) else {
                        state = 0
                        return
                    }
                    state = Self.effectivePullDistance(
                        rawDy: value.translation.height,
                        deadZone: deadZonePx,
                        maxPull: thresholdPx * 1.8
                    )
                }
                .onEnded { value in
                    guard abs(value.translation.height) > abs(value.translation.width) else { return }
                    let eff = Self.effectivePullDistance(
                        rawDy: value.translation.height,
                        deadZone: deadZonePx,
                        maxPull: thresholdPx * 1.8
                    )
                    if Self.shouldTriggerRefresh(
                        effectivePull: eff,
                        threshold: thresholdPx,
                        enabled: enabled,
                        refreshing: refreshing
                    ) {
                        onRefresh()
                    }
                },
            including: (enabled && !refreshing) ? .all : .none
        )
        .lindoAccessibilityId(accessibilityId)
    }
}
