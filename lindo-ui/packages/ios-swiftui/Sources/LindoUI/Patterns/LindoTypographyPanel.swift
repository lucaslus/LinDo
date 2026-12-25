// Lindo UI iOS / macOS SwiftUI — L5 Patterns: LindoTypographyPanel (1:1 parity with Android Compose)
import SwiftUI

/// Reader typography font family option for `LindoTypographyPanel`.
public enum LindoReaderFontFamily: String, Sendable, Equatable, Hashable, CaseIterable {
    case system
    case serif
    case mono

    /// Localized display label.
    public var label: String {
        switch self {
        case .system: return "无衬线"
        case .serif: return "衬线"
        case .mono: return "等宽"
        }
    }
}

/// Reader content column width option for `LindoTypographyPanel`.
public enum LindoReaderWidth: String, Sendable, Equatable, Hashable, CaseIterable {
    case narrow
    case standard
    case wide

    /// Localized display label.
    public var label: String {
        switch self {
        case .narrow: return "窄版"
        case .standard: return "标准"
        case .wide: return "宽版"
        }
    }
}

/// Reader eye-care paper theme option for `LindoTypographyPanel`.
public enum LindoReaderPaperTheme: String, Sendable, Equatable, Hashable, CaseIterable {
    case theme
    case light
    case sepia
    case dark

    /// Localized display label.
    public var label: String {
        switch self {
        case .theme: return "跟随主题"
        case .light: return "浅色"
        case .sepia: return "护眼"
        case .dark: return "深色"
        }
    }
}

/// LD-TYPOGRAPHY-PANEL: Reader typography customization panel (font family, `A-/step/A+` font size,
/// reading width, and 4 SSOT-derived paper themes with zero hardcoded hex colors).
public struct LindoTypographyPanel: View {
    @Environment(\.lindoTheme) private var theme

    public let fontFamily: LindoReaderFontFamily
    public let fontStep: Int
    public let fontSteps: [LindoDiscreteStep]
    public let readingWidth: LindoReaderWidth
    public let paperTheme: LindoReaderPaperTheme
    public let showWidthControl: Bool
    public let resetLabel: String
    public let accessibilityId: String?
    public let onFontFamilyChange: (LindoReaderFontFamily) -> Void
    public let onFontStepChange: (Int) -> Void
    public let onReadingWidthChange: (LindoReaderWidth) -> Void
    public let onPaperThemeChange: (LindoReaderPaperTheme) -> Void
    public let onReset: (() -> Void)?

    /// Canonical 5-tier SSOT font scale steps matching `LindoFontScalePreset`.
    public static var defaultFontSteps: [LindoDiscreteStep] {
        LindoFontScalePreset.allCases.map { LindoDiscreteStep(value: $0.scale, label: $0.rawValue) }
    }

    /// Creates a typography customization panel.
    public init(
        fontFamily: LindoReaderFontFamily,
        fontStep: Int = 2,
        fontSteps: [LindoDiscreteStep] = LindoTypographyPanel.defaultFontSteps,
        readingWidth: LindoReaderWidth = .standard,
        paperTheme: LindoReaderPaperTheme = .theme,
        showWidthControl: Bool = true,
        resetLabel: String = "恢复默认",
        accessibilityId: String? = nil,
        onFontFamilyChange: @escaping (LindoReaderFontFamily) -> Void,
        onFontStepChange: @escaping (Int) -> Void,
        onReadingWidthChange: @escaping (LindoReaderWidth) -> Void,
        onPaperThemeChange: @escaping (LindoReaderPaperTheme) -> Void,
        onReset: (() -> Void)? = nil
    ) {
        self.fontFamily = fontFamily
        self.fontStep = fontStep
        self.fontSteps = fontSteps.isEmpty ? Self.defaultFontSteps : fontSteps
        self.readingWidth = readingWidth
        self.paperTheme = paperTheme
        self.showWidthControl = showWidthControl
        self.resetLabel = resetLabel
        self.accessibilityId = accessibilityId
        self.onFontFamilyChange = onFontFamilyChange
        self.onFontStepChange = onFontStepChange
        self.onReadingWidthChange = onReadingWidthChange
        self.onPaperThemeChange = onPaperThemeChange
        self.onReset = onReset
    }

    /// Resolves swatch background and foreground colors strictly from SSOT palettes and `warm_paper` ThemePack.
    public static func paperSwatchColors(
        for paper: LindoReaderPaperTheme,
        currentPalette: LindoPalette
    ) -> (bg: Color, fg: Color) {
        switch paper {
        case .theme:
            return (currentPalette.surface.canvas, currentPalette.surface.inkPrimary)
        case .light:
            let pal = LindoTokens.resolvePalette(isDark: false)
            return (pal.surface.canvas, pal.surface.inkPrimary)
        case .sepia:
            let pal = LindoTokens.resolvePalette(isDark: false).applying(LindoThemePacks.find(id: "warm_paper"))
            return (pal.surface.canvas, pal.surface.inkPrimary)
        case .dark:
            let pal = LindoTokens.resolvePalette(isDark: true)
            return (pal.surface.canvas, pal.surface.inkPrimary)
        }
    }

    public var body: some View {
        let p = theme.palette
        let r = p.radius(.sm)
        let safeStep = min(fontSteps.count - 1, max(0, fontStep))
        let currentStep = fontSteps[safeStep]

        let fontFamilyBinding = Binding<LindoReaderFontFamily>(
            get: { fontFamily },
            set: { onFontFamilyChange($0) }
        )
        let widthBinding = Binding<LindoReaderWidth>(
            get: { readingWidth },
            set: { onReadingWidthChange($0) }
        )

        VStack(alignment: .leading, spacing: 14) {
            // 1. Font family
            VStack(alignment: .leading, spacing: 6) {
                Text("字体")
                    .font(theme.metaFont(12, weight: .semibold))
                    .foregroundStyle(p.surface.inkSecondary)
                LindoSegmentedControl(
                    options: LindoReaderFontFamily.allCases.map { LindoSegmentOption(value: $0, label: $0.label) },
                    selected: fontFamilyBinding,
                    fullWidth: true
                )
            }

            // 2. Font size step (A- / label / A+)
            VStack(alignment: .leading, spacing: 6) {
                Text("字号")
                    .font(theme.metaFont(12, weight: .semibold))
                    .foregroundStyle(p.surface.inkSecondary)
                HStack(spacing: 8) {
                    LindoButton(
                        "A-",
                        variant: .tonal,
                        size: .sm,
                        enabled: safeStep > 0,
                        fullWidth: true,
                        accessibilityId: "lindo.typography.fontDec"
                    ) {
                        onFontStepChange(max(0, safeStep - 1))
                    }

                    let safeScale = currentStep.value.isFinite ? currentStep.value : 1.0
                    Text("\(currentStep.label) (\(Int((safeScale * 100).rounded()))%)")
                        .font(theme.metaFont(12.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(p.surface.inkPrimary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)

                    LindoButton(
                        "A+",
                        variant: .tonal,
                        size: .sm,
                        enabled: safeStep < fontSteps.count - 1,
                        fullWidth: true,
                        accessibilityId: "lindo.typography.fontInc"
                    ) {
                        onFontStepChange(min(fontSteps.count - 1, safeStep + 1))
                    }
                }
            }

            // 3. Reading width
            if showWidthControl {
                VStack(alignment: .leading, spacing: 6) {
                    Text("版心宽度")
                        .font(theme.metaFont(12, weight: .semibold))
                        .foregroundStyle(p.surface.inkSecondary)
                    LindoSegmentedControl(
                        options: LindoReaderWidth.allCases.map { LindoSegmentOption(value: $0, label: $0.label) },
                        selected: widthBinding,
                        fullWidth: true
                    )
                }
            }

            // 4. Paper theme swatches (derived purely from SSOT palettes & warm_paper pack)
            VStack(alignment: .leading, spacing: 6) {
                Text("纸色主题")
                    .font(theme.metaFont(12, weight: .semibold))
                    .foregroundStyle(p.surface.inkSecondary)
                HStack(spacing: 8) {
                    ForEach(LindoReaderPaperTheme.allCases, id: \.self) { paper in
                        let selected = paper == paperTheme
                        let swatch = Self.paperSwatchColors(for: paper, currentPalette: p)
                        let cardRadius = p.radius(.xs)
                        Button(action: { onPaperThemeChange(paper) }) {
                            VStack(spacing: 5) {
                                ZStack {
                                    Circle()
                                        .fill(swatch.bg)
                                    Text("文")
                                        .font(theme.metaFont(10, weight: .semibold))
                                        .foregroundStyle(swatch.fg)
                                }
                                .frame(width: 20, height: 20)
                                .overlay {
                                    Circle().stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                                }

                                Text(paper.label)
                                    .font(theme.metaFont(11.5, weight: selected ? .semibold : .regular))
                                    .foregroundStyle(selected ? p.activeChipFg : p.surface.inkSecondary)
                                    .lineLimit(1)
                            }
                            .padding(.vertical, 6)
                            .padding(.horizontal, 4)
                            .frame(minWidth: LindoTokens.mobileMinHitTarget, maxWidth: .infinity, minHeight: LindoTokens.mobileMinHitTarget)
                            .background(
                                selected ? p.activeChipBg : p.surface.subtleSurface,
                                in: RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
                                    .stroke(selected ? p.accent.opacity(0.65) : p.surface.hairline, lineWidth: selected ? 1 : LindoTokens.hairlineWidth)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("纸色：\(paper.label)")
                        .accessibilityAddTraits(selected ? [.isSelected] : [])
                    }
                }
            }

            if let onReset {
                LindoDivider(soft: true)
                HStack {
                    Spacer(minLength: 0)
                    LindoButton(resetLabel, variant: .ghost, size: .sm, leadingIcon: "Undo", action: onReset)
                }
            }
        }
        .padding(14)
        .background(p.surface.elevatedSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
        }
        .lindoAccessibilityId(accessibilityId)
    }
}
