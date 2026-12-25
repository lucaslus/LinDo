// Lindo UI iOS / macOS SwiftUI — L1 Primitives: LindoProgressBar (1:1 parity with Android Compose)
import SwiftUI

/// Semantic fill tone for `LindoProgressBar`.
public enum LindoProgressTone: String, Sendable, Equatable, Hashable, CaseIterable {
    case accent
    case success
    case warning
    case danger
    case neutral
}

/// LD-PROGRESS: Unified determinate (`0...1`) and indeterminate (`nil`) linear progress bar.
///
/// Honors `theme.reduceMotion` and `theme.defaults.loadingAnimated`, formats percentage with
/// `.monospacedDigit()`, and exposes VoiceOver progress semantics.
public struct LindoProgressBar: View {
    @Environment(\.lindoTheme) private var theme
    @State private var indeterminatePhase: CGFloat = 0

    /// Normalized progress in `0...1`; `nil` switches to indeterminate mode.
    public let progress: CGFloat?
    /// Visual bar thickness in points (default `4`).
    public let height: CGFloat
    /// Semantic bar fill tone.
    public let tone: LindoProgressTone
    /// Optional leading label rendered above the track and used for accessibility.
    public let label: String?
    /// When `true` and `progress` is determinate, renders a right-aligned tabular percentage.
    public let showPercent: Bool
    /// Explicit animation override; falls back to `theme.defaults.loadingAnimated` while respecting `theme.reduceMotion`.
    public let animated: Bool?
    /// Optional UI automation identifier exposed via `.lindoAccessibilityId(...)`.
    public let accessibilityId: String?

    /// Creates a linear determinate or indeterminate progress bar.
    public init(
        progress: CGFloat? = nil,
        height: CGFloat = 4,
        tone: LindoProgressTone = .accent,
        label: String? = nil,
        showPercent: Bool = false,
        animated: Bool? = nil,
        accessibilityId: String? = nil
    ) {
        self.progress = progress
        self.height = height
        self.tone = tone
        self.label = label
        self.showPercent = showPercent
        self.animated = animated
        self.accessibilityId = accessibilityId
    }

    /// Clamps a finite raw progress value into `0...1`, returning `nil` for indeterminate or non-finite inputs.
    public static func clampedProgress(_ raw: CGFloat?) -> CGFloat? {
        guard let raw, raw.isFinite else { return nil }
        return min(1, max(0, raw))
    }

    private var effectiveAnimated: Bool {
        !theme.reduceMotion && (animated ?? theme.defaults.loadingAnimated)
    }

    private var fillColor: Color {
        let p = theme.palette
        switch tone {
        case .accent: return p.accent
        case .success: return p.semantic.success
        case .warning: return p.semantic.warning
        case .danger: return p.semantic.danger
        case .neutral: return p.surface.inkSecondary
        }
    }

    private func syncIndeterminateMotion(isIndeterminate: Bool) {
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) { indeterminatePhase = 0 }
        guard isIndeterminate && effectiveAnimated else { return }
        withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) {
            indeterminatePhase = 1
        }
    }

    public var body: some View {
        let p = theme.palette
        let clamped = Self.clampedProgress(progress)
        let isIndeterminate = clamped == nil
        let percent = clamped.map { Int(($0 * 100).rounded()) }
        let barHeight = max(2, height)
        let cornerRadius: CGFloat = p.isLightweight ? 0 : p.radius(.pill)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let showHeader = !(label?.isEmpty ?? true) || (showPercent && percent != nil)

        VStack(alignment: .leading, spacing: 6) {
            if showHeader {
                HStack(spacing: 8) {
                    if let label, !label.isEmpty {
                        Text(label)
                            .font(theme.metaFont(12, weight: .medium))
                            .foregroundStyle(p.surface.inkSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if showPercent, let percent {
                        Text("\(percent)%")
                            .font(theme.metaFont(12, weight: .medium).monospacedDigit())
                            .foregroundStyle(p.surface.inkSecondary)
                            .lineLimit(1)
                    }
                }
            }

            GeometryReader { geo in
                let totalWidth = max(0, geo.size.width)
                ZStack(alignment: .leading) {
                    shape.fill(p.surface.subtleSurface)

                    if let clamped {
                        shape
                            .fill(fillColor)
                            .frame(width: totalWidth * clamped)
                            .animation(
                                effectiveAnimated ? .easeOut(duration: LindoTokens.motionNormalSeconds) : nil,
                                value: clamped
                            )
                    } else {
                        let segmentWidth = totalWidth * 0.35
                        let travel = max(0, totalWidth - segmentWidth)
                        let offsetX = effectiveAnimated ? (travel * indeterminatePhase) : (travel * 0.5)
                        shape
                            .fill(fillColor)
                            .frame(width: segmentWidth)
                            .offset(x: offsetX)
                    }
                }
                .clipShape(shape)
            }
            .frame(height: barHeight)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel((label?.isEmpty == false ? label : nil) ?? "进度")
        .accessibilityValue(percent.map { "\($0)%" } ?? "进行中")
        .lindoAccessibilityId(accessibilityId)
        .onAppear {
            syncIndeterminateMotion(isIndeterminate: isIndeterminate)
        }
        .onChange(of: isIndeterminate) { next in
            syncIndeterminateMotion(isIndeterminate: next)
        }
        .onChange(of: effectiveAnimated) { _ in
            syncIndeterminateMotion(isIndeterminate: isIndeterminate)
        }
    }
}
