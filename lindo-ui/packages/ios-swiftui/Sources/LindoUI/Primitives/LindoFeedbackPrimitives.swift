// Lindo UI iOS / macOS SwiftUI — L1 Primitives: LindoSpinner, LindoSkeleton, LindoKbd (1:1 parity with Android Compose)
import SwiftUI

/// LD-SPINNER: Pure linear stroke arc spinner — zero bouncing mascot, dynamically reacts to runtime `reduceMotion` & `animated`.
public struct LindoSpinner: View {
    @Environment(\.lindoTheme) private var theme
    @State private var angle: Double = 0

    public let size: CGFloat
    public let strokeWidth: CGFloat
    public let color: Color?
    public let label: String?
    public let animated: Bool?

    public init(
        size: CGFloat = 16,
        strokeWidth: CGFloat = 1.8,
        color: Color? = nil,
        label: String? = "加载中",
        animated: Bool? = nil
    ) {
        self.size = size
        self.strokeWidth = strokeWidth
        self.color = color
        self.label = label
        self.animated = animated
    }

    private var effectiveAnimated: Bool {
        !theme.reduceMotion && (animated ?? theme.defaults.loadingAnimated)
    }

    private func syncMotion() {
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) { angle = 0 }
        guard effectiveAnimated else { return }
        withAnimation(.linear(duration: LindoTokens.motionSpinnerSeconds).repeatForever(autoreverses: false)) {
            angle = 360
        }
    }

    public var body: some View {
        let tint = color ?? theme.palette.surface.inkSecondary
        ZStack {
            Circle()
                .stroke(tint.opacity(0.22), lineWidth: strokeWidth)
            Circle()
                .trim(from: 0, to: 0.32)
                .stroke(tint, style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round))
                .rotationEffect(.degrees((effectiveAnimated ? angle : 0) - 90))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(label == nil || label?.isEmpty == true)
        .accessibilityLabel(label ?? "")
        .onAppear(perform: syncMotion)
        .onChange(of: effectiveAnimated) { _ in
            syncMotion()
        }
    }
}

/// LD-SKELETON: Calm low-contrast decorative skeleton placeholder — dynamically reacts to runtime `reduceMotion` & `animated` and hidden from VoiceOver.
public struct LindoSkeleton: View {
    @Environment(\.lindoTheme) private var theme
    @State private var high = false

    public let height: CGFloat
    public let width: CGFloat?
    public let animated: Bool?

    public init(height: CGFloat = 12, width: CGFloat? = nil, animated: Bool? = nil) {
        self.height = height
        self.width = width
        self.animated = animated
    }

    private var effectiveAnimated: Bool {
        !theme.reduceMotion && (animated ?? theme.defaults.loadingAnimated)
    }

    private func syncMotion() {
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) { high = false }
        guard effectiveAnimated else { return }
        withAnimation(.easeInOut(duration: LindoTokens.motionSkeletonPulseSeconds).repeatForever(autoreverses: true)) {
            high = true
        }
    }

    public var body: some View {
        let opacity = !effectiveAnimated ? 0.72 : (high ? 0.92 : 0.45)
        RoundedRectangle(cornerRadius: theme.palette.radius(.xs), style: .continuous)
            .fill(theme.palette.surface.tonalPill.opacity(opacity))
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil)
            .accessibilityHidden(true)
            .onAppear(perform: syncMotion)
            .onChange(of: effectiveAnimated) { _ in
                syncMotion()
            }
    }
}

/// LD-KBD: Monospace keycap badge with 0.5pt hairline & xs radius.
public struct LindoKbd: View {
    @Environment(\.lindoTheme) private var theme
    public let text: String

    public init(_ text: String) {
        self.text = text
    }

    public var body: some View {
        let r = theme.palette.radius(.xs)
        Text(text)
            .font(theme.metaFont(11.5, weight: .medium, design: .monospaced))
            .foregroundStyle(theme.palette.surface.inkSecondary)
            .lineLimit(1)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(theme.palette.surface.subtleSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .stroke(theme.palette.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
            }
    }
}
