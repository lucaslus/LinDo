// Lindo UI iOS / macOS SwiftUI — L0 Theme Root, Tiered Typography, Silky Transitions & FlowLayout
import SwiftUI

public enum LindoRadiusToken: Sendable {
    case none, xs, sm, md, pill
}

public extension LindoPalette {
    func radius(_ token: LindoRadiusToken) -> CGFloat {
        switch token {
        case .none: return radius.none
        case .xs: return radius.xs
        case .sm: return radius.sm
        case .md: return radius.md
        case .pill: return radius.pill
        }
    }
}

/// Resolved immutable theme snapshot injected via `EnvironmentValues.lindoTheme`.
///
/// **IMPORTANT**: Always wrap your root view hierarchy in `LindoThemeRoot` so OS Dynamic Type
/// (`\.dynamicTypeSize`), Reduce Motion (`\.accessibilityReduceMotion`), and `isAttachedToThemeRoot == true`
/// propagate live. Reading `\.lindoTheme` outside `LindoThemeRoot` falls back to a static default snapshot
/// with `isAttachedToThemeRoot == false`.
public struct LindoThemeState: Sendable, Equatable {
    public let palette: LindoPalette
    public let fontScale: CGFloat
    public let fontScales: LindoTieredFontScales
    /// Effective reading multiplier preserving AX3/AX4/AX5 Dynamic Type progression above 1.35x.
    public let effectiveReadingScale: CGFloat
    /// Effective metadata multiplier matching SSOT `fontScales.meta` up to 1.35x and monotonically scaling through AX3–AX5.
    public let effectiveMetaScale: CGFloat
    /// Effective chrome multiplier matching SSOT `fontScales.chrome` up to 1.35x and monotonically scaling through AX3–AX5.
    public let effectiveChromeScale: CGFloat
    public let themePackId: String?
    public let themePack: LindoThemePack?
    public let reduceMotion: Bool
    public let defaults: LindoComponentDefaults
    /// `true` when constructed and injected by `LindoThemeRoot`; `false` on the bare default environment fallback.
    public let isAttachedToThemeRoot: Bool

    public var extensions: [String: String] {
        themePack?.extensions ?? [:]
    }

    public var animationKey: String {
        "\(palette.isDark)_\(palette.preset.rawValue)_\(palette.brandTheme.rawValue)_\(palette.isLightweight)_\(themePackId ?? "")"
    }

    public init(
        isDark: Bool = true,
        preset: LindoColorPreset = .lindoDefault,
        brandTheme: LindoBrandTheme = .officialGold,
        isLightweight: Bool = false,
        fontScale: CGFloat = 1.0,
        dynamicTypeMultiplier: CGFloat = 1.0,
        themePackId: String? = nil,
        reduceMotion: Bool = false,
        defaults: LindoComponentDefaults = LindoComponentDefaults(),
        isAttachedToThemeRoot: Bool = false
    ) {
        let base = LindoTokens.resolvePalette(
            isDark: isDark,
            preset: preset,
            brandTheme: brandTheme,
            isLightweight: isLightweight
        )
        let pack = LindoThemePackRegistry.find(id: themePackId)
        self.palette = base.applying(pack)
        let safeFontScale: CGFloat = (fontScale.isFinite && fontScale > 0) ? fontScale : 1.0
        let safeDtMultiplier: CGFloat = (dynamicTypeMultiplier.isFinite && dynamicTypeMultiplier > 0) ? dynamicTypeMultiplier : 1.0
        self.fontScale = safeFontScale
        let unbounded = safeFontScale * safeDtMultiplier
        let tiered = computeLindoTieredFontScales(unbounded)
        self.fontScales = tiered
        // Allow OS Accessibility AX1–AX5 Dynamic Type (including combined with max app fontScale=1.28)
        // to continue scaling monotonically without plateauing at 1.35x or saturating early at 1.85x,
        // while keeping standard 0.88–1.28x presets 100% identical to SSOT `computeLindoTieredFontScales`.
        let clampedReading = safeDtMultiplier > 1.0
            ? min(2.20, max(0.85, unbounded))
            : tiered.reading
        self.effectiveReadingScale = max(tiered.reading, clampedReading)
        let axOverflow = safeDtMultiplier > 1.0 ? max(0, unbounded - 1.28) : 0
        self.effectiveMetaScale = min(1.52, tiered.meta + axOverflow * 0.42)
        self.effectiveChromeScale = min(1.30, tiered.chrome + axOverflow * 0.24)
        self.themePackId = themePackId
        self.themePack = pack
        self.reduceMotion = reduceMotion
        self.defaults = defaults
        self.isAttachedToThemeRoot = isAttachedToThemeRoot
    }

    public func readingSize(_ base: CGFloat) -> CGFloat {
        (base * effectiveReadingScale * 10).rounded() / 10
    }

    public func metaSize(_ base: CGFloat) -> CGFloat {
        (base * effectiveMetaScale * 10).rounded() / 10
    }

    public func chromeSize(_ base: CGFloat) -> CGFloat {
        (base * effectiveChromeScale * 10).rounded() / 10
    }

    public func readingFont(_ base: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        .system(size: readingSize(base), weight: weight, design: design)
    }

    public func metaFont(_ base: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        .system(size: metaSize(base), weight: weight, design: design)
    }

    public func chromeFont(_ base: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        .system(size: chromeSize(base), weight: weight, design: design)
    }
}

private struct LindoThemeEnvironmentKey: EnvironmentKey {
    static let defaultValue = LindoThemeState()
}

public extension EnvironmentValues {
    var lindoTheme: LindoThemeState {
        get { self[LindoThemeEnvironmentKey.self] }
        set { self[LindoThemeEnvironmentKey.self] = newValue }
    }
}

/// Monotonic Dynamic Type scale factor preserving full AX1–AX5 progression (never flattens AX3/AX4/AX5).
public func lindoDynamicTypeScaleFactor(_ category: DynamicTypeSize) -> CGFloat {
    switch category {
    case .xSmall: return 0.88
    case .small: return 0.94
    case .medium, .large: return 1.0
    case .xLarge: return 1.06
    case .xxLarge: return 1.12
    case .xxxLarge: return 1.18
    case .accessibility1: return 1.24
    case .accessibility2: return 1.32
    case .accessibility3: return 1.44
    case .accessibility4: return 1.56
    case .accessibility5: return 1.70
    @unknown default: return 1.0
    }
}

/// LD-THEME: Root theme container propagating 4-axis theme, extensible `LindoThemePack`, Dynamic Type + nonlinear typography,
/// and silky 220ms `.easeInOut` transitions (instant when `reduceMotion = true`).
public struct LindoThemeRoot<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @StateObject private var escapeStack = LindoOverlayEscapeStack()

    private let isDark: Bool
    private let preset: LindoColorPreset
    private let brandTheme: LindoBrandTheme
    private let isLightweight: Bool
    private let fontScale: CGFloat
    private let respectDynamicType: Bool
    private let themePackId: String?
    private let reduceMotionOverride: Bool?
    private let animateThemeTransition: Bool
    private let defaults: LindoComponentDefaults
    private let content: Content

    public init(
        isDark: Bool = true,
        preset: LindoColorPreset = .lindoDefault,
        brandTheme: LindoBrandTheme = .officialGold,
        isLightweight: Bool = false,
        fontScale: CGFloat = 1.0,
        respectDynamicType: Bool = true,
        themePackId: String? = nil,
        reduceMotion: Bool? = nil,
        animateThemeTransition: Bool = true,
        defaults: LindoComponentDefaults = LindoComponentDefaults(),
        @ViewBuilder content: () -> Content
    ) {
        self.isDark = isDark
        self.preset = preset
        self.brandTheme = brandTheme
        self.isLightweight = isLightweight
        self.fontScale = fontScale
        self.respectDynamicType = respectDynamicType
        self.themePackId = themePackId
        self.reduceMotionOverride = reduceMotion
        self.animateThemeTransition = animateThemeTransition
        self.defaults = defaults
        self.content = content()
    }

    public var body: some View {
        let effectiveReduce = reduceMotionOverride ?? systemReduceMotion
        let dtMultiplier = respectDynamicType ? lindoDynamicTypeScaleFactor(dynamicTypeSize) : 1.0
        let state = LindoThemeState(
            isDark: isDark,
            preset: preset,
            brandTheme: brandTheme,
            isLightweight: isLightweight,
            fontScale: fontScale,
            dynamicTypeMultiplier: dtMultiplier,
            themePackId: themePackId,
            reduceMotion: effectiveReduce,
            defaults: defaults,
            isAttachedToThemeRoot: true
        )
        let shouldAnimate = animateThemeTransition && !effectiveReduce && defaults.enableThemeTransitions

        content
            .environment(\.lindoTheme, state)
            .environment(\.lindoEscapeStack, escapeStack)
            .preferredColorScheme(isDark ? .dark : .light)
            .animation(shouldAnimate ? .easeInOut(duration: 0.22) : nil, value: state.animationKey)
    }
}

public typealias LindoThemeProvider = LindoThemeRoot

/// Native SwiftUI horizontal wrapping flow layout (iOS 16+ / macOS 13+) replacing FlowRow cleanly.
public struct LindoFlowLayout: Layout {
    public var horizontalSpacing: CGFloat
    public var verticalSpacing: CGFloat

    public init(horizontalSpacing: CGFloat = 6, verticalSpacing: CGFloat = 6) {
        self.horizontalSpacing = horizontalSpacing
        self.verticalSpacing = verticalSpacing
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var maxRowWidth: CGFloat = 0

        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            if maxWidth.isFinite && size.width > maxWidth {
                size = subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            }
            if x > 0 && x + size.width > maxWidth {
                maxRowWidth = max(maxRowWidth, x - horizontalSpacing)
                x = 0
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            x += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
        maxRowWidth = max(maxRowWidth, max(0, x - horizontalSpacing))
        return CGSize(width: proposal.width ?? maxRowWidth, height: y + rowHeight)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            if bounds.width.isFinite && bounds.width > 0 && size.width > bounds.width {
                size = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            }
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
