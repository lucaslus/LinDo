// GENERATED FILE — DO NOT EDIT DIRECTLY. Edit lindo-ui/tokens/*.json and run `npm run tokens:build`.
import SwiftUI

public extension Color {
    init(lindoHex hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

public enum LindoBrandTheme: String, CaseIterable, Sendable, Equatable, Identifiable {
    case warmOrange = "WARM_ORANGE"
    case officialGold = "OFFICIAL_GOLD"
    case geekBlue = "GEEK_BLUE"
    case bambooGreen = "BAMBOO_GREEN"
    case idealRed = "IDEAL_RED"
    case softPurple = "SOFT_PURPLE"
    case clearTeal = "CLEAR_TEAL"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .warmOrange: return "橙"
        case .officialGold: return "金"
        case .geekBlue: return "蓝"
        case .bambooGreen: return "绿"
        case .idealRed: return "红"
        case .softPurple: return "紫"
        case .clearTeal: return "青"
        }
    }

    public var swatch: Color {
        switch self {
        case .warmOrange: return Color(lindoHex: 0xF97316)
        case .officialGold: return Color(lindoHex: 0xF59E0B)
        case .geekBlue: return Color(lindoHex: 0x2563EB)
        case .bambooGreen: return Color(lindoHex: 0x059669)
        case .idealRed: return Color(lindoHex: 0xE03E3E)
        case .softPurple: return Color(lindoHex: 0x8B5CF6)
        case .clearTeal: return Color(lindoHex: 0x0891B2)
        }
    }

    public var logoDo: Color {
        switch self {
        case .warmOrange: return Color(lindoHex: 0xF97316)
        case .officialGold: return Color(lindoHex: 0xF59E0B)
        case .geekBlue: return Color(lindoHex: 0x2563EB)
        case .bambooGreen: return Color(lindoHex: 0x059669)
        case .idealRed: return Color(lindoHex: 0xE03E3E)
        case .softPurple: return Color(lindoHex: 0x8B5CF6)
        case .clearTeal: return Color(lindoHex: 0x0891B2)
        }
    }

    public func accent(isDark: Bool) -> Color {
        switch self {
        case .warmOrange: return isDark ? Color(lindoHex: 0xFDBA74) : Color(lindoHex: 0x9A3412)
        case .officialGold: return isDark ? Color(lindoHex: 0xFCD34D) : Color(lindoHex: 0xB45309)
        case .geekBlue: return isDark ? Color(lindoHex: 0x60A5FA) : Color(lindoHex: 0x1D4ED8)
        case .bambooGreen: return isDark ? Color(lindoHex: 0x34D399) : Color(lindoHex: 0x047857)
        case .idealRed: return isDark ? Color(lindoHex: 0xF87171) : Color(lindoHex: 0xB91C1C)
        case .softPurple: return isDark ? Color(lindoHex: 0xC4B5FD) : Color(lindoHex: 0x6D28D9)
        case .clearTeal: return isDark ? Color(lindoHex: 0x67E8F9) : Color(lindoHex: 0x0E7490)
        }
    }

    public func chipBg(isDark: Bool) -> Color {
        switch self {
        case .warmOrange: return isDark ? Color(lindoHex: 0x482913) : Color(lindoHex: 0xFFEDD5)
        case .officialGold: return isDark ? Color(lindoHex: 0x3F2E05) : Color(lindoHex: 0xFEF3C7)
        case .geekBlue: return isDark ? Color(lindoHex: 0x172554) : Color(lindoHex: 0xEFF6FF)
        case .bambooGreen: return isDark ? Color(lindoHex: 0x064E3B) : Color(lindoHex: 0xECFDF5)
        case .idealRed: return isDark ? Color(lindoHex: 0x3F1515) : Color(lindoHex: 0xFDF2F2)
        case .softPurple: return isDark ? Color(lindoHex: 0x30204B) : Color(lindoHex: 0xF3E8FF)
        case .clearTeal: return isDark ? Color(lindoHex: 0x153C46) : Color(lindoHex: 0xCFFAFE)
        }
    }

    public func chipFg(isDark: Bool) -> Color {
        switch self {
        case .warmOrange: return isDark ? Color(lindoHex: 0xFDBA74) : Color(lindoHex: 0x9A3412)
        case .officialGold: return isDark ? Color(lindoHex: 0xFCD34D) : Color(lindoHex: 0xB45309)
        case .geekBlue: return isDark ? Color(lindoHex: 0x60A5FA) : Color(lindoHex: 0x1D4ED8)
        case .bambooGreen: return isDark ? Color(lindoHex: 0x34D399) : Color(lindoHex: 0x047857)
        case .idealRed: return isDark ? Color(lindoHex: 0xF87171) : Color(lindoHex: 0xB91C1C)
        case .softPurple: return isDark ? Color(lindoHex: 0xC4B5FD) : Color(lindoHex: 0x6D28D9)
        case .clearTeal: return isDark ? Color(lindoHex: 0x67E8F9) : Color(lindoHex: 0x0E7490)
        }
    }

    public func publishBg(isDark: Bool) -> Color {
        switch self {
        case .warmOrange: return isDark ? Color(lindoHex: 0xFDBA74) : Color(lindoHex: 0x9A3412)
        case .officialGold: return isDark ? Color(lindoHex: 0xFCD34D) : Color(lindoHex: 0xF59E0B)
        case .geekBlue: return isDark ? Color(lindoHex: 0x60A5FA) : Color(lindoHex: 0x1D4ED8)
        case .bambooGreen: return isDark ? Color(lindoHex: 0x34D399) : Color(lindoHex: 0x047857)
        case .idealRed: return isDark ? Color(lindoHex: 0xF87171) : Color(lindoHex: 0xB91C1C)
        case .softPurple: return isDark ? Color(lindoHex: 0xC4B5FD) : Color(lindoHex: 0x6D28D9)
        case .clearTeal: return isDark ? Color(lindoHex: 0x67E8F9) : Color(lindoHex: 0x0E7490)
        }
    }

    public func publishFg(isDark: Bool) -> Color {
        switch self {
        case .warmOrange: return isDark ? Color(lindoHex: 0x111827) : Color(lindoHex: 0xFFFFFF)
        case .officialGold: return isDark ? Color(lindoHex: 0x111827) : Color(lindoHex: 0x111827)
        case .geekBlue: return isDark ? Color(lindoHex: 0x111827) : Color(lindoHex: 0xFFFFFF)
        case .bambooGreen: return isDark ? Color(lindoHex: 0x111827) : Color(lindoHex: 0xFFFFFF)
        case .idealRed: return isDark ? Color(lindoHex: 0x111827) : Color(lindoHex: 0xFFFFFF)
        case .softPurple: return isDark ? Color(lindoHex: 0x111827) : Color(lindoHex: 0xFFFFFF)
        case .clearTeal: return isDark ? Color(lindoHex: 0x111827) : Color(lindoHex: 0xFFFFFF)
        }
    }
}

public enum LindoColorPreset: String, CaseIterable, Sendable, Equatable, Identifiable {
    case lindoDefault = "lindo_default"
    case linuxdoWeb = "linuxdo_web"
    case softCharcoal = "soft_charcoal"
    public var id: String { rawValue }
}

public enum LindoFontScalePreset: String, CaseIterable, Sendable, Equatable {
    case minimum = "最小"
    case small = "小"
    case standard = "标准"
    case large = "大"
    case maximum = "最大"

    public var scale: CGFloat {
        switch self {
        case .minimum: return 0.88
        case .small: return 0.94
        case .standard: return 1
        case .large: return 1.12
        case .maximum: return 1.28
        }
    }
}

public struct LindoTieredFontScales: Sendable, Equatable {
    public let reading: CGFloat
    public let meta: CGFloat
    public let chrome: CGFloat
}

public func computeLindoTieredFontScales(_ rawScale: CGFloat) -> LindoTieredFontScales {
    let safe = rawScale.isFinite && rawScale > 0 ? rawScale : 1.0
    let reading = min(1.35, max(0.85, safe))
    let delta = reading - 1.0
    let meta = min(1.14, max(0.94, 1.0 + delta * 0.5))
    let chrome = min(1.08, max(0.96, 1.0 + delta * 0.25))
    return LindoTieredFontScales(reading: reading, meta: meta, chrome: chrome)
}

public struct LindoRadiusValues: Sendable, Equatable {
    public let none: CGFloat
    public let xs: CGFloat
    public let sm: CGFloat
    public let md: CGFloat
    public let pill: CGFloat
}

public struct LindoSurfacePalette: Sendable, Equatable {
    public let canvas: Color
    public let groupedCanvas: Color
    public let cardSurface: Color
    public let elevatedSurface: Color
    public let feedSurface: Color
    public let selectedRowBg: Color
    public let subtleSurface: Color
    public let navBarSurface: Color
    public let tonalPill: Color
    public let onTonalPill: Color
    public let inkPrimary: Color
    public let inkBody: Color
    public let inkSecondary: Color
    public let inkTertiary: Color
    public let hairline: Color
    public let hairlineSoft: Color
    public let codeBg: Color
    public let hoverOverlay: Color
    public let pressOverlay: Color
}

public struct LindoSemanticPalette: Sendable, Equatable {
    public let danger: Color
    public let dangerBg: Color
    public let dangerBorder: Color
    public let onDanger: Color
    public let warning: Color
    public let warningBg: Color
    public let warningBorder: Color
    public let success: Color
    public let successBg: Color
    public let successRail: Color
    public let info: Color
    public let infoBg: Color
    public let verifyTint: Color
    public let verifyBg: Color
    public let unreadRowTintAlpha: Double
    public let unreadBadgeBg: Color
    public let unreadBadgeFg: Color
    public let unreadDot: Color
    public let likeFg: Color
    public let scrimModal: Color
    public let scrimSheet: Color
    public let scrimLightbox: Color
}

public struct LindoPalette: Sendable, Equatable {
    public let isDark: Bool
    public let isLightweight: Bool
    public let preset: LindoColorPreset
    public let brandTheme: LindoBrandTheme
    public let surface: LindoSurfacePalette
    public let semantic: LindoSemanticPalette
    public let accent: Color
    public let activeChipBg: Color
    public let activeChipFg: Color
    public let publishBg: Color
    public let publishFg: Color
    public let radius: LindoRadiusValues
    public let swatch: Color
    public let logoDo: Color

    /// Resolved from semantic.tokens.json (fixed non-red verifyTint & fixed neutral verifyBg — Verify-Never-Red redline).
    public var verifyTint: Color { semantic.verifyTint }
    public var verifyBg: Color { semantic.verifyBg }
    public var unreadBadgeBg: Color { semantic.unreadBadgeBg }
}

public enum LindoTokens {
    /// Dedicated high-contrast foreground tokens for fixed dark/light media scrims & bright color swatches (decoupled from semantic.onDanger).
    public static let onDarkInk = Color(lindoHex: 0xF8FAFC)
    public static let onLightInk = Color(lindoHex: 0x111827)

    public static let standardRadius = LindoRadiusValues(none: 0, xs: 6, sm: 10, md: 14, pill: 9999)
    public static let lightweightRadius = LindoRadiusValues(none: 0, xs: 0, sm: 0, md: 6, pill: 9999)

    public static let spacingXs: CGFloat = 4
    public static let spacingSm: CGFloat = 8
    public static let spacingMd: CGFloat = 12
    public static let spacingLg: CGFloat = 16
    public static let spacingXl: CGFloat = 20
    public static let spacingXxl: CGFloat = 24
    public static let hairlineWidth: CGFloat = 0.5
    public static let pageHorizontalPadding: CGFloat = 16
    public static let settingRowMinHeight: CGFloat = 48
    public static let mobileMinHitTarget: CGFloat = 44

    public static let modalCompactMaxWidth: CGFloat = 420
    public static let modalStandardMaxWidth: CGFloat = 460
    public static let modalSearchMaxWidth: CGFloat = 640
    public static let settingsMaxWidth: CGFloat = 600
    public static let discoverMaxWidth: CGFloat = 840
    public static let topicReaderMaxWidth: CGFloat = 900

    public static let motionFastSeconds: Double = 0.12
    public static let motionNormalSeconds: Double = 0.20
    public static let motionSheetSeconds: Double = 0.26
    public static let motionSpinnerSeconds: Double = 0.72
    public static let motionRefreshSpinSeconds: Double = 0.76
    public static let motionSkeletonPulseSeconds: Double = 0.90
    public static let motionBrandPulseSeconds: Double = 1.40
    public static let motionCometSpinSeconds: Double = 1.35
    public static let motionWaveDotSeconds: Double = 0.96

    static let standardLightDefault = LindoSurfacePalette(
        canvas: Color(lindoHex: 0xF4F6F8),
        groupedCanvas: Color(lindoHex: 0xF4F6F8),
        cardSurface: Color(lindoHex: 0xF8F9FB),
        elevatedSurface: Color(lindoHex: 0xFFFFFF),
        feedSurface: Color(lindoHex: 0xECEEF2),
        selectedRowBg: Color(lindoHex: 0xFAFBFD),
        subtleSurface: Color(lindoHex: 0xE5E7EB),
        navBarSurface: Color(lindoHex: 0xE5E7EB),
        tonalPill: Color(lindoHex: 0xDFE1E5),
        onTonalPill: Color(lindoHex: 0x161A22),
        inkPrimary: Color(lindoHex: 0x161A22),
        inkBody: Color(lindoHex: 0x242933),
        inkSecondary: Color(lindoHex: 0x4F5665),
        inkTertiary: Color(lindoHex: 0x5F6776),
        hairline: Color(lindoHex: 0x0F172A, opacity: 0.088),
        hairlineSoft: Color(lindoHex: 0x0F172A, opacity: 0.062),
        codeBg: Color(lindoHex: 0xE5E7EB),
        hoverOverlay: Color(lindoHex: 0x0F172A, opacity: 0.044),
        pressOverlay: Color(lindoHex: 0x0F172A, opacity: 0.078)
    )
    static let standardLightWeb = LindoSurfacePalette(
        canvas: Color(lindoHex: 0xFFFFFF),
        groupedCanvas: Color(lindoHex: 0xF5F6F7),
        cardSurface: Color(lindoHex: 0xFFFFFF),
        elevatedSurface: Color(lindoHex: 0xFFFFFF),
        feedSurface: Color(lindoHex: 0xF5F6F7),
        selectedRowBg: Color(lindoHex: 0xF0F4F8),
        subtleSurface: Color(lindoHex: 0xF5F6F7),
        navBarSurface: Color(lindoHex: 0xFFFFFF),
        tonalPill: Color(lindoHex: 0xEAECEF),
        onTonalPill: Color(lindoHex: 0x222222),
        inkPrimary: Color(lindoHex: 0x222222),
        inkBody: Color(lindoHex: 0x222222),
        inkSecondary: Color(lindoHex: 0x646464),
        inkTertiary: Color(lindoHex: 0x6B6B6B),
        hairline: Color(lindoHex: 0xE5E7EB),
        hairlineSoft: Color(lindoHex: 0xEEF0F3),
        codeBg: Color(lindoHex: 0xF5F6F7),
        hoverOverlay: Color(lindoHex: 0x0F172A, opacity: 0.04),
        pressOverlay: Color(lindoHex: 0x0F172A, opacity: 0.07)
    )
    static let standardLightCharcoal = LindoSurfacePalette(
        canvas: Color(lindoHex: 0xF2F4F7),
        groupedCanvas: Color(lindoHex: 0xEAECEF),
        cardSurface: Color(lindoHex: 0xF7F8FA),
        elevatedSurface: Color(lindoHex: 0xFFFFFF),
        feedSurface: Color(lindoHex: 0xEAECEF),
        selectedRowBg: Color(lindoHex: 0xFFFFFF),
        subtleSurface: Color(lindoHex: 0xE4E7EC),
        navBarSurface: Color(lindoHex: 0xE9ECF1),
        tonalPill: Color(lindoHex: 0xDCE0E6),
        onTonalPill: Color(lindoHex: 0x1D242E),
        inkPrimary: Color(lindoHex: 0x1D242E),
        inkBody: Color(lindoHex: 0x2A323F),
        inkSecondary: Color(lindoHex: 0x545E6D),
        inkTertiary: Color(lindoHex: 0x5E6776),
        hairline: Color(lindoHex: 0xD5DAE2),
        hairlineSoft: Color(lindoHex: 0xE1E5EC),
        codeBg: Color(lindoHex: 0xEAECEF),
        hoverOverlay: Color(lindoHex: 0x0F172A, opacity: 0.04),
        pressOverlay: Color(lindoHex: 0x0F172A, opacity: 0.075)
    )
    static let standardDarkDefault = LindoSurfacePalette(
        canvas: Color(lindoHex: 0x161A23),
        groupedCanvas: Color(lindoHex: 0x161A23),
        cardSurface: Color(lindoHex: 0x161A23),
        elevatedSurface: Color(lindoHex: 0x1B202B),
        feedSurface: Color(lindoHex: 0x11141B),
        selectedRowBg: Color(lindoHex: 0x1C212E),
        subtleSurface: Color(lindoHex: 0x1B202B),
        navBarSurface: Color(lindoHex: 0x0C0E13),
        tonalPill: Color(lindoHex: 0x212735),
        onTonalPill: Color(lindoHex: 0xDADBDF),
        inkPrimary: Color(lindoHex: 0xDADBDF),
        inkBody: Color(lindoHex: 0xC9CBCF),
        inkSecondary: Color(lindoHex: 0x9297A3),
        inkTertiary: Color(lindoHex: 0x838A98),
        hairline: Color(lindoHex: 0xFFFFFF, opacity: 0.058),
        hairlineSoft: Color(lindoHex: 0xFFFFFF, opacity: 0.042),
        codeBg: Color(lindoHex: 0x1B202B),
        hoverOverlay: Color(lindoHex: 0xDADBDF, opacity: 0.05),
        pressOverlay: Color(lindoHex: 0xDADBDF, opacity: 0.088)
    )
    static let standardDarkWeb = LindoSurfacePalette(
        canvas: Color(lindoHex: 0x222222),
        groupedCanvas: Color(lindoHex: 0x1E1E1E),
        cardSurface: Color(lindoHex: 0x2A2A2A),
        elevatedSurface: Color(lindoHex: 0x2F2F2F),
        feedSurface: Color(lindoHex: 0x222222),
        selectedRowBg: Color(lindoHex: 0x313131),
        subtleSurface: Color(lindoHex: 0x1C1C1C),
        navBarSurface: Color(lindoHex: 0x1C1C1C),
        tonalPill: Color(lindoHex: 0x363636),
        onTonalPill: Color(lindoHex: 0xDDDDDD),
        inkPrimary: Color(lindoHex: 0xDDDDDD),
        inkBody: Color(lindoHex: 0xD2D2D2),
        inkSecondary: Color(lindoHex: 0xADADAD),
        inkTertiary: Color(lindoHex: 0x969696),
        hairline: Color(lindoHex: 0x383838),
        hairlineSoft: Color(lindoHex: 0x2F2F2F),
        codeBg: Color(lindoHex: 0x1B1B1B),
        hoverOverlay: Color(lindoHex: 0xFFFFFF, opacity: 0.05),
        pressOverlay: Color(lindoHex: 0xFFFFFF, opacity: 0.085)
    )
    static let standardDarkCharcoal = LindoSurfacePalette(
        canvas: Color(lindoHex: 0x1C2128),
        groupedCanvas: Color(lindoHex: 0x191E24),
        cardSurface: Color(lindoHex: 0x22272E),
        elevatedSurface: Color(lindoHex: 0x272D36),
        feedSurface: Color(lindoHex: 0x1C2128),
        selectedRowBg: Color(lindoHex: 0x292F38),
        subtleSurface: Color(lindoHex: 0x272D36),
        navBarSurface: Color(lindoHex: 0x171B21),
        tonalPill: Color(lindoHex: 0x2D333B),
        onTonalPill: Color(lindoHex: 0xDCE3EA),
        inkPrimary: Color(lindoHex: 0xDCE3EA),
        inkBody: Color(lindoHex: 0xCDD5DF),
        inkSecondary: Color(lindoHex: 0x9CAAB8),
        inkTertiary: Color(lindoHex: 0x8B98A6),
        hairline: Color(lindoHex: 0x373E47),
        hairlineSoft: Color(lindoHex: 0x2D333B),
        codeBg: Color(lindoHex: 0x191E24),
        hoverOverlay: Color(lindoHex: 0xDCE3EA, opacity: 0.05),
        pressOverlay: Color(lindoHex: 0xDCE3EA, opacity: 0.085)
    )
    static let lightweightLight = LindoSurfacePalette(
        canvas: Color(lindoHex: 0xFFFFFF),
        groupedCanvas: Color(lindoHex: 0xFAFAFB),
        cardSurface: Color(lindoHex: 0xFFFFFF),
        elevatedSurface: Color(lindoHex: 0xFFFFFF),
        feedSurface: Color(lindoHex: 0xFAFAFB),
        selectedRowBg: Color(lindoHex: 0xF2F4F7),
        subtleSurface: Color(lindoHex: 0xF3F4F6),
        navBarSurface: Color(lindoHex: 0xF7F8FA),
        tonalPill: Color(lindoHex: 0xEEF0F4),
        onTonalPill: Color(lindoHex: 0x111827),
        inkPrimary: Color(lindoHex: 0x111827),
        inkBody: Color(lindoHex: 0x1F2937),
        inkSecondary: Color(lindoHex: 0x525866),
        inkTertiary: Color(lindoHex: 0x687080),
        hairline: Color(lindoHex: 0xE9ECF0),
        hairlineSoft: Color(lindoHex: 0xF0F2F5),
        codeBg: Color(lindoHex: 0xF3F4F6),
        hoverOverlay: Color(lindoHex: 0x0F172A, opacity: 0.036),
        pressOverlay: Color(lindoHex: 0x0F172A, opacity: 0.068)
    )
    static let lightweightDark = LindoSurfacePalette(
        canvas: Color(lindoHex: 0x111214),
        groupedCanvas: Color(lindoHex: 0x111214),
        cardSurface: Color(lindoHex: 0x111214),
        elevatedSurface: Color(lindoHex: 0x17191E),
        feedSurface: Color(lindoHex: 0x141619),
        selectedRowBg: Color(lindoHex: 0x1C1F24),
        subtleSurface: Color(lindoHex: 0x1A1D22),
        navBarSurface: Color(lindoHex: 0x141619),
        tonalPill: Color(lindoHex: 0x22252C),
        onTonalPill: Color(lindoHex: 0xECEEF2),
        inkPrimary: Color(lindoHex: 0xECEEF2),
        inkBody: Color(lindoHex: 0xD4D7DD),
        inkSecondary: Color(lindoHex: 0x949BA8),
        inkTertiary: Color(lindoHex: 0x7E8593),
        hairline: Color(lindoHex: 0x23262E),
        hairlineSoft: Color(lindoHex: 0x1C1F26),
        codeBg: Color(lindoHex: 0x1A1D22),
        hoverOverlay: Color(lindoHex: 0xECEEF2, opacity: 0.045),
        pressOverlay: Color(lindoHex: 0xECEEF2, opacity: 0.08)
    )

    public static func resolveSemantic(
        isDark: Bool,
        surface: LindoSurfacePalette,
        accent: Color,
        activeChipBg: Color,
        activeChipFg: Color,
        publishBg: Color,
        publishFg: Color,
        swatch: Color,
        logoDo: Color
    ) -> LindoSemanticPalette {
        _ = (activeChipBg, activeChipFg, publishBg, publishFg, swatch, logoDo)
        if isDark {
            return LindoSemanticPalette(
            danger: Color(lindoHex: 0xF87171),
            dangerBg: Color(lindoHex: 0xF87171, opacity: 0.11),
            dangerBorder: Color(lindoHex: 0xF87171, opacity: 0.42),
            onDanger: Color(lindoHex: 0x111214),
            warning: Color(lindoHex: 0xFBBF24),
            warningBg: Color(lindoHex: 0xFBBF24, opacity: 0.11),
            warningBorder: Color(lindoHex: 0xFBBF24, opacity: 0.36),
            success: Color(lindoHex: 0x34D399),
            successBg: Color(lindoHex: 0x34D399, opacity: 0.13),
            successRail: Color(lindoHex: 0x34D399, opacity: 0.62),
            info: Color(lindoHex: 0x60A5FA),
            infoBg: Color(lindoHex: 0x60A5FA, opacity: 0.12),
            verifyTint: Color(lindoHex: 0xFCD34D),
            verifyBg: Color(lindoHex: 0x1B202B),
            unreadRowTintAlpha: 0.08,
            unreadBadgeBg: accent,
            unreadBadgeFg: Color(lindoHex: 0x111827),
            unreadDot: Color(lindoHex: 0xEF4444),
            likeFg: Color(lindoHex: 0xFB7185),
            scrimModal: Color(lindoHex: 0x000000, opacity: 0.56),
            scrimSheet: Color(lindoHex: 0x000000, opacity: 0.52),
            scrimLightbox: Color(lindoHex: 0x000000, opacity: 0.88)
            )
        }
        return LindoSemanticPalette(
            danger: Color(lindoHex: 0xB91C1C),
            dangerBg: Color(lindoHex: 0xDC2626, opacity: 0.09),
            dangerBorder: Color(lindoHex: 0xDC2626, opacity: 0.36),
            onDanger: Color(lindoHex: 0xFFFFFF),
            warning: Color(lindoHex: 0x92400E),
            warningBg: Color(lindoHex: 0xD97706, opacity: 0.09),
            warningBorder: Color(lindoHex: 0xD97706, opacity: 0.34),
            success: Color(lindoHex: 0x065F46),
            successBg: Color(lindoHex: 0x059669, opacity: 0.1),
            successRail: Color(lindoHex: 0x059669, opacity: 0.55),
            info: Color(lindoHex: 0x1D4ED8),
            infoBg: Color(lindoHex: 0x2563EB, opacity: 0.09),
            verifyTint: Color(lindoHex: 0x92400E),
            verifyBg: Color(lindoHex: 0xE5E7EB),
            unreadRowTintAlpha: 0.06,
            unreadBadgeBg: accent,
            unreadBadgeFg: Color(lindoHex: 0xFFFFFF),
            unreadDot: Color(lindoHex: 0xD92D3F),
            likeFg: Color(lindoHex: 0xE11D48),
            scrimModal: Color(lindoHex: 0x0F172A, opacity: 0.42),
            scrimSheet: Color(lindoHex: 0x0F172A, opacity: 0.36),
            scrimLightbox: Color(lindoHex: 0x000000, opacity: 0.88)
        )
    }

    public static func resolvePalette(
        isDark: Bool,
        preset: LindoColorPreset = .lindoDefault,
        brandTheme: LindoBrandTheme = .officialGold,
        isLightweight: Bool = false
    ) -> LindoPalette {
        let surface: LindoSurfacePalette
        if isLightweight {
            surface = isDark ? lightweightDark : lightweightLight
        } else if isDark {
            switch preset {
            case .lindoDefault: surface = standardDarkDefault
            case .linuxdoWeb: surface = standardDarkWeb
            case .softCharcoal: surface = standardDarkCharcoal
            }
        } else {
            switch preset {
            case .lindoDefault: surface = standardLightDefault
            case .linuxdoWeb: surface = standardLightWeb
            case .softCharcoal: surface = standardLightCharcoal
            }
        }

        let accent = brandTheme.accent(isDark: isDark)
        let activeChipBg = brandTheme.chipBg(isDark: isDark)
        let activeChipFg = brandTheme.chipFg(isDark: isDark)
        let publishBg = brandTheme.publishBg(isDark: isDark)
        let publishFg = brandTheme.publishFg(isDark: isDark)
        let semantic = resolveSemantic(
            isDark: isDark,
            surface: surface,
            accent: accent,
            activeChipBg: activeChipBg,
            activeChipFg: activeChipFg,
            publishBg: publishBg,
            publishFg: publishFg,
            swatch: brandTheme.swatch,
            logoDo: brandTheme.logoDo
        )

        return LindoPalette(
            isDark: isDark,
            isLightweight: isLightweight,
            preset: preset,
            brandTheme: brandTheme,
            surface: surface,
            semantic: semantic,
            accent: accent,
            activeChipBg: activeChipBg,
            activeChipFg: activeChipFg,
            publishBg: publishBg,
            publishFg: publishFg,
            radius: isLightweight ? lightweightRadius : standardRadius,
            swatch: brandTheme.swatch,
            logoDo: brandTheme.logoDo
        )
    }
}
