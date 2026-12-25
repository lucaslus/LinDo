// Lindo UI iOS / macOS SwiftUI — L5 Patterns: LindoFloorScrubberRail (1:1 parity with Android Compose)
import SwiftUI

/// Display composition variant for `LindoFloorScrubberRail`.
public enum LindoFloorScrubberVariant: String, Sendable, Equatable, Hashable, CaseIterable {
    case rail
    case pill
    case both
}

/// LD-FLOOR-SCRUBBER: Unified topic floor navigation family combining vertical drag scrubber rail,
/// live `#X / Y` preview bubble, optional start/end timeline labels & jump-end buttons, and `X / Y 楼` jump capsule.
///
/// HARD REDLINE #6: Composes `LindoFloatingGlassBar` directly in non-lightweight mode — NEVER applies raw glass materials.
public struct LindoFloorScrubberRail: View {
    @Environment(\.lindoTheme) private var theme
    @State private var scrubbingFloor: Int? = nil

    public let currentFloor: Int
    public let totalFloors: Int
    public let variant: LindoFloorScrubberVariant
    public let currentDateLabel: String?
    public let startDateLabel: String?
    public let endDateLabel: String?
    public let floorUnitLabel: String
    public let showJumpEnds: Bool
    public let lightweightFlat: Bool
    public let accessibilityId: String?
    public let onJumpToFloor: (Int) -> Void
    public let onScrubPreview: ((Int) -> Void)?
    public let onPillClick: (() -> Void)?

    /// Creates a floor scrubber rail and/or jump capsule.
    public init(
        currentFloor: Int,
        totalFloors: Int,
        variant: LindoFloorScrubberVariant = .both,
        currentDateLabel: String? = nil,
        startDateLabel: String? = nil,
        endDateLabel: String? = nil,
        floorUnitLabel: String = "楼",
        showJumpEnds: Bool = true,
        lightweightFlat: Bool = false,
        accessibilityId: String? = nil,
        onJumpToFloor: @escaping (Int) -> Void,
        onScrubPreview: ((Int) -> Void)? = nil,
        onPillClick: (() -> Void)? = nil
    ) {
        self.currentFloor = currentFloor
        self.totalFloors = totalFloors
        self.variant = variant
        self.currentDateLabel = currentDateLabel
        self.startDateLabel = startDateLabel
        self.endDateLabel = endDateLabel
        self.floorUnitLabel = floorUnitLabel
        self.showJumpEnds = showJumpEnds
        self.lightweightFlat = lightweightFlat
        self.accessibilityId = accessibilityId
        self.onJumpToFloor = onJumpToFloor
        self.onScrubPreview = onScrubPreview
        self.onPillClick = onPillClick
    }

    /// Maps a normalized `[0, 1]` vertical track ratio into a valid 1-based floor index (`1...max(1, totalFloors)`).
    public static func floorForRatio(_ ratio: CGFloat, totalFloors: Int) -> Int {
        let safeTotal = max(1, totalFloors)
        guard ratio.isFinite else { return 1 }
        let clamped = min(1, max(0, ratio))
        return min(safeTotal, max(1, Int((clamped * CGFloat(safeTotal - 1)).rounded()) + 1))
    }

    /// Clamps a raw floor number into `1...max(1, totalFloors)`.
    public static func clampedFloor(_ floor: Int, totalFloors: Int) -> Int {
        let safeTotal = max(1, totalFloors)
        return min(safeTotal, max(1, floor))
    }

    private var safeTotal: Int { max(1, totalFloors) }
    private var activeFloor: Int { Self.clampedFloor(scrubbingFloor ?? currentFloor, totalFloors: safeTotal) }
    private var progressRatio: CGFloat {
        safeTotal <= 1 ? 0 : CGFloat(activeFloor - 1) / CGFloat(safeTotal - 1)
    }

    @ViewBuilder
    private var jumpCapsule: some View {
        let p = theme.palette
        let flat = lightweightFlat || p.isLightweight
        let pillLabel = "\(activeFloor) / \(safeTotal) \(floorUnitLabel)"

        let centerButton = Button(action: {
            if let onPillClick {
                onPillClick()
            } else {
                onJumpToFloor(activeFloor)
            }
        }) {
            HStack(spacing: 5) {
                Text(pillLabel)
                    .font(theme.metaFont(12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(p.surface.inkPrimary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                if let currentDateLabel, !currentDateLabel.isEmpty {
                    Text(currentDateLabel)
                        .font(theme.metaFont(11.5))
                        .foregroundStyle(p.surface.inkTertiary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .padding(.horizontal, showJumpEnds ? 8 : 12)
            .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("当前第 \(activeFloor) 楼，共 \(safeTotal) 楼")

        let capsuleInner = HStack(spacing: 0) {
            if showJumpEnds {
                LindoIconButton(
                    iconName: "ChevronUp",
                    label: "回到首楼",
                    size: .sm,
                    enabled: activeFloor > 1
                ) {
                    onJumpToFloor(1)
                }
                LindoDivider(vertical: true, soft: true)
                    .frame(height: 18)
            }

            centerButton

            if showJumpEnds {
                LindoDivider(vertical: true, soft: true)
                    .frame(height: 18)
                LindoIconButton(
                    iconName: "ChevronDown",
                    label: "跳到末楼",
                    size: .sm,
                    enabled: activeFloor < safeTotal
                ) {
                    onJumpToFloor(safeTotal)
                }
            }
        }

        if flat {
            let r = p.radius(.xs)
            capsuleInner
                .background(p.surface.elevatedSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: r, style: .continuous)
                        .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                }
        } else {
            LindoFloatingGlassBar(compactPadding: true) {
                capsuleInner
            }
            .shadow(color: p.semantic.scrimModal.opacity(0.16), radius: 8, y: 2)
        }
    }

    @ViewBuilder
    private var verticalRail: some View {
        let p = theme.palette
        let bubbleRadius = p.radius(.pill)
        let isDragging = scrubbingFloor != nil

        HStack(alignment: .center, spacing: 8) {
            if let preview = scrubbingFloor {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("#\(preview) / \(safeTotal)")
                        .font(theme.metaFont(12.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(p.surface.inkPrimary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    if let currentDateLabel, !currentDateLabel.isEmpty {
                        Text(currentDateLabel)
                            .font(theme.metaFont(11.5))
                            .foregroundStyle(p.surface.inkTertiary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    p.surface.elevatedSurface,
                    in: RoundedRectangle(cornerRadius: bubbleRadius, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: bubbleRadius, style: .continuous)
                        .stroke(p.accent.opacity(0.55), lineWidth: LindoTokens.hairlineWidth)
                }
                .shadow(color: p.semantic.scrimModal.opacity(p.isLightweight ? 0 : 0.14), radius: 6, y: 2)
            }

            VStack(spacing: 4) {
                if let startDateLabel, !startDateLabel.isEmpty {
                    Text(startDateLabel)
                        .font(theme.metaFont(11))
                        .foregroundStyle(p.surface.inkTertiary)
                        .lineLimit(1)
                }

                GeometryReader { geo in
                    let h = max(1, geo.size.height)
                    let thumbHeight: CGFloat = 22
                    let travel = max(0, h - thumbHeight)
                    let thumbOffset = travel * progressRatio
                    let filledHeight = min(h, thumbOffset + thumbHeight / 2)

                    ZStack(alignment: .top) {
                        Capsule()
                            .fill(p.surface.hairline)
                            .frame(width: 3.5)
                            .frame(maxHeight: .infinity)

                        Capsule()
                            .fill(p.accent.opacity(0.85))
                            .frame(width: 3.5, height: filledHeight)

                        Capsule()
                            .fill(isDragging ? p.accent : p.accent.opacity(0.92))
                            .frame(width: 9, height: thumbHeight)
                            .overlay {
                                Capsule().stroke(p.surface.cardSurface, lineWidth: 0.5)
                            }
                            .offset(y: thumbOffset)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .local)
                            .onChanged { value in
                                let ratio = value.location.y / h
                                let floor = Self.floorForRatio(ratio, totalFloors: safeTotal)
                                if scrubbingFloor != floor {
                                    scrubbingFloor = floor
                                    onScrubPreview?(floor)
                                }
                            }
                            .onEnded { value in
                                let ratio = value.location.y / h
                                let floor = Self.floorForRatio(ratio, totalFloors: safeTotal)
                                scrubbingFloor = nil
                                onJumpToFloor(floor)
                            }
                    )
                }
                .frame(width: LindoTokens.mobileMinHitTarget, height: 170)
                .accessibilityElement()
                .accessibilityLabel("楼层进度轨")
                .accessibilityValue("第 \(activeFloor) 楼，共 \(safeTotal) 楼")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment:
                        onJumpToFloor(Self.clampedFloor(activeFloor + 1, totalFloors: safeTotal))
                    case .decrement:
                        onJumpToFloor(Self.clampedFloor(activeFloor - 1, totalFloors: safeTotal))
                    @unknown default:
                        break
                    }
                }

                if let endDateLabel, !endDateLabel.isEmpty {
                    Text(endDateLabel)
                        .font(theme.metaFont(11))
                        .foregroundStyle(p.surface.inkTertiary)
                        .lineLimit(1)
                }
            }
        }
    }

    public var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            if variant == .rail || variant == .both {
                verticalRail
            }
            if variant == .pill || variant == .both {
                jumpCapsule
            }
        }
        .lindoAccessibilityId(accessibilityId)
    }
}
