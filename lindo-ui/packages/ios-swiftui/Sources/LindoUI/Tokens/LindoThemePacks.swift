// GENERATED FILE — DO NOT EDIT DIRECTLY. Add/edit lindo-ui/tokens/packs/*.pack.json and run `npm run tokens:build`.
import SwiftUI

public struct LindoSurfaceOverrides: Sendable, Equatable {
    public let canvas: Color?
    public let groupedCanvas: Color?
    public let cardSurface: Color?
    public let elevatedSurface: Color?
    public let feedSurface: Color?
    public let selectedRowBg: Color?
    public let subtleSurface: Color?
    public let navBarSurface: Color?
    public let tonalPill: Color?
    public let onTonalPill: Color?
    public let inkPrimary: Color?
    public let inkBody: Color?
    public let inkSecondary: Color?
    public let inkTertiary: Color?
    public let hairline: Color?
    public let hairlineSoft: Color?
    public let codeBg: Color?
    public let hoverOverlay: Color?
    public let pressOverlay: Color?

    public init(
        canvas: Color? = nil,
        groupedCanvas: Color? = nil,
        cardSurface: Color? = nil,
        elevatedSurface: Color? = nil,
        feedSurface: Color? = nil,
        selectedRowBg: Color? = nil,
        subtleSurface: Color? = nil,
        navBarSurface: Color? = nil,
        tonalPill: Color? = nil,
        onTonalPill: Color? = nil,
        inkPrimary: Color? = nil,
        inkBody: Color? = nil,
        inkSecondary: Color? = nil,
        inkTertiary: Color? = nil,
        hairline: Color? = nil,
        hairlineSoft: Color? = nil,
        codeBg: Color? = nil,
        hoverOverlay: Color? = nil,
        pressOverlay: Color? = nil
    ) {
        self.canvas = canvas
        self.groupedCanvas = groupedCanvas
        self.cardSurface = cardSurface
        self.elevatedSurface = elevatedSurface
        self.feedSurface = feedSurface
        self.selectedRowBg = selectedRowBg
        self.subtleSurface = subtleSurface
        self.navBarSurface = navBarSurface
        self.tonalPill = tonalPill
        self.onTonalPill = onTonalPill
        self.inkPrimary = inkPrimary
        self.inkBody = inkBody
        self.inkSecondary = inkSecondary
        self.inkTertiary = inkTertiary
        self.hairline = hairline
        self.hairlineSoft = hairlineSoft
        self.codeBg = codeBg
        self.hoverOverlay = hoverOverlay
        self.pressOverlay = pressOverlay
    }
}

public struct LindoBrandAccentOverrides: Sendable, Equatable {
    public let accent: Color?
    public let chipBg: Color?
    public let chipFg: Color?
    public let publishBg: Color?
    public let publishFg: Color?

    public init(
        accent: Color? = nil,
        chipBg: Color? = nil,
        chipFg: Color? = nil,
        publishBg: Color? = nil,
        publishFg: Color? = nil
    ) {
        self.accent = accent
        self.chipBg = chipBg
        self.chipFg = chipFg
        self.publishBg = publishBg
        self.publishFg = publishFg
    }
}

public struct LindoSemanticOverrides: Sendable, Equatable {
    public let danger: Color?
    public let dangerBg: Color?
    public let dangerBorder: Color?
    public let warning: Color?
    public let warningBg: Color?
    public let warningBorder: Color?
    public let success: Color?
    public let successBg: Color?
    public let successRail: Color?
    public let info: Color?
    public let infoBg: Color?
    public let likeFg: Color?

    public init(
        danger: Color? = nil,
        dangerBg: Color? = nil,
        dangerBorder: Color? = nil,
        warning: Color? = nil,
        warningBg: Color? = nil,
        warningBorder: Color? = nil,
        success: Color? = nil,
        successBg: Color? = nil,
        successRail: Color? = nil,
        info: Color? = nil,
        infoBg: Color? = nil,
        likeFg: Color? = nil
    ) {
        self.danger = danger
        self.dangerBg = dangerBg
        self.dangerBorder = dangerBorder
        self.warning = warning
        self.warningBg = warningBg
        self.warningBorder = warningBorder
        self.success = success
        self.successBg = successBg
        self.successRail = successRail
        self.info = info
        self.infoBg = infoBg
        self.likeFg = likeFg
    }
}

public struct LindoRadiusOverrides: Sendable, Equatable {
    public let none: CGFloat?
    public let xs: CGFloat?
    public let sm: CGFloat?
    public let md: CGFloat?
    public let pill: CGFloat?

    public init(
        none: CGFloat? = nil,
        xs: CGFloat? = nil,
        sm: CGFloat? = nil,
        md: CGFloat? = nil,
        pill: CGFloat? = nil
    ) {
        self.none = none
        self.xs = xs
        self.sm = sm
        self.md = md
        self.pill = pill
    }
}

public struct LindoThemePack: Sendable, Equatable, Identifiable {
    public let id: String
    public let label: String
    public let description: String
    public let kind: String
    public let brandSwatch: Color?
    public let brandLogoDo: Color?
    public let lightSurface: LindoSurfaceOverrides?
    public let darkSurface: LindoSurfaceOverrides?
    public let lightBrand: LindoBrandAccentOverrides?
    public let darkBrand: LindoBrandAccentOverrides?
    public let lightSemantic: LindoSemanticOverrides?
    public let darkSemantic: LindoSemanticOverrides?
    public let radius: LindoRadiusOverrides?
    public let extensions: [String: String]

    public init(
        id: String,
        label: String,
        description: String = "",
        kind: String = "custom",
        brandSwatch: Color? = nil,
        brandLogoDo: Color? = nil,
        lightSurface: LindoSurfaceOverrides? = nil,
        darkSurface: LindoSurfaceOverrides? = nil,
        lightBrand: LindoBrandAccentOverrides? = nil,
        darkBrand: LindoBrandAccentOverrides? = nil,
        lightSemantic: LindoSemanticOverrides? = nil,
        darkSemantic: LindoSemanticOverrides? = nil,
        radius: LindoRadiusOverrides? = nil,
        extensions: [String: String] = [:]
    ) {
        self.id = id
        self.label = label
        self.description = description
        self.kind = kind
        self.brandSwatch = brandSwatch
        self.brandLogoDo = brandLogoDo
        self.lightSurface = lightSurface
        self.darkSurface = darkSurface
        self.lightBrand = lightBrand
        self.darkBrand = darkBrand
        self.lightSemantic = lightSemantic
        self.darkSemantic = darkSemantic
        self.radius = radius
        self.extensions = extensions
    }
}

public enum LindoThemePacks {
    public static let builtIn: [LindoThemePack] = [
        LindoThemePack(
            id: "oled_midnight",
            label: "纯黑 OLED",
            description: "面向 OLED 屏幕的零发光纯黑阅读主题，极低眩光且保留清晰 0.5px 细分隔层级。",
            kind: "preset",
            brandSwatch: nil,
            brandLogoDo: nil,
            lightSurface: nil,
            darkSurface: LindoSurfaceOverrides(canvas: Color(lindoHex: 0x000000), groupedCanvas: Color(lindoHex: 0x000000), cardSurface: Color(lindoHex: 0x06070A), elevatedSurface: Color(lindoHex: 0x0D1016), feedSurface: Color(lindoHex: 0x000000), selectedRowBg: Color(lindoHex: 0x121620), subtleSurface: Color(lindoHex: 0x0D1016), navBarSurface: Color(lindoHex: 0x000000), tonalPill: Color(lindoHex: 0x161B24), onTonalPill: Color(lindoHex: 0xE2E4E9), inkPrimary: Color(lindoHex: 0xE4E6EB), inkBody: Color(lindoHex: 0xCECFD4), inkSecondary: Color(lindoHex: 0x949BA8), inkTertiary: Color(lindoHex: 0x7C8492), hairline: Color(lindoHex: 0xFFFFFF, opacity: 0.085), hairlineSoft: Color(lindoHex: 0xFFFFFF, opacity: 0.055), codeBg: Color(lindoHex: 0x0A0D12)),
            lightBrand: nil,
            darkBrand: nil,
            lightSemantic: nil,
            darkSemantic: nil,
            radius: nil,
            extensions: ["atmosphereTint": "transparent", "loadingStyle": "hairline-orbit", "surfaceTag": "OLED"]
        ),
        LindoThemePack(
            id: "warm_paper",
            label: "护眼暖纸",
            description: "柔和书页暖纸浅色与低蓝光深焙暗色，专为长文深度阅读打造。",
            kind: "preset",
            brandSwatch: nil,
            brandLogoDo: nil,
            lightSurface: LindoSurfaceOverrides(canvas: Color(lindoHex: 0xF7F3EA), groupedCanvas: Color(lindoHex: 0xF2ECE0), cardSurface: Color(lindoHex: 0xFAF7F0), elevatedSurface: Color(lindoHex: 0xFFFDF8), feedSurface: Color(lindoHex: 0xEFE9DC), selectedRowBg: Color(lindoHex: 0xFFFDF8), subtleSurface: Color(lindoHex: 0xE9E1D1), navBarSurface: Color(lindoHex: 0xECE5D6), tonalPill: Color(lindoHex: 0xE3DAC8), onTonalPill: Color(lindoHex: 0x231E18), inkPrimary: Color(lindoHex: 0x231E18), inkBody: Color(lindoHex: 0x332C24), inkSecondary: Color(lindoHex: 0x63594D), inkTertiary: Color(lindoHex: 0x6B6053), hairline: Color(lindoHex: 0x382C1C, opacity: 0.11), hairlineSoft: Color(lindoHex: 0x382C1C, opacity: 0.07), codeBg: Color(lindoHex: 0xECE5D6), hoverOverlay: Color(lindoHex: 0x382C1C, opacity: 0.045), pressOverlay: Color(lindoHex: 0x382C1C, opacity: 0.08)),
            darkSurface: LindoSurfaceOverrides(canvas: Color(lindoHex: 0x1B1815), groupedCanvas: Color(lindoHex: 0x181512), cardSurface: Color(lindoHex: 0x201C18), elevatedSurface: Color(lindoHex: 0x27221D), feedSurface: Color(lindoHex: 0x161310), selectedRowBg: Color(lindoHex: 0x2A241E), subtleSurface: Color(lindoHex: 0x241F1A), navBarSurface: Color(lindoHex: 0x13100E), tonalPill: Color(lindoHex: 0x2F2821), onTonalPill: Color(lindoHex: 0xE5DDD2), inkPrimary: Color(lindoHex: 0xE5DDD2), inkBody: Color(lindoHex: 0xD4CBBF), inkSecondary: Color(lindoHex: 0xA89E90), inkTertiary: Color(lindoHex: 0x94897B), hairline: Color(lindoHex: 0xF5E8D4, opacity: 0.08), hairlineSoft: Color(lindoHex: 0xF5E8D4, opacity: 0.05), codeBg: Color(lindoHex: 0x161310), hoverOverlay: Color(lindoHex: 0xF5E8D4, opacity: 0.05), pressOverlay: Color(lindoHex: 0xF5E8D4, opacity: 0.09)),
            lightBrand: nil,
            darkBrand: nil,
            lightSemantic: nil,
            darkSemantic: nil,
            radius: nil,
            extensions: ["atmosphereTint": "rgba(217, 148, 48, 0.04)", "loadingStyle": "ink-pulse", "surfaceTag": "PAPER"]
        ),
        LindoThemePack(
            id: "winter_hearth",
            label: "冬夜暖炉",
            description: "克制节日拓展主题示例：以松烟墨与暖炉琥珀做极淡氛围层，保持正文阅读零干扰。",
            kind: "seasonal",
            brandSwatch: Color(lindoHex: 0xD97757),
            brandLogoDo: Color(lindoHex: 0xD97757),
            lightSurface: LindoSurfaceOverrides(canvas: Color(lindoHex: 0xF7F6F3), groupedCanvas: Color(lindoHex: 0xF2F0EC), cardSurface: Color(lindoHex: 0xFBFAF8), elevatedSurface: Color(lindoHex: 0xFFFFFF), feedSurface: Color(lindoHex: 0xEFEDE8), selectedRowBg: Color(lindoHex: 0xFFFFFF), subtleSurface: Color(lindoHex: 0xEAE6DF), navBarSurface: Color(lindoHex: 0xECE9E2), tonalPill: Color(lindoHex: 0xE3DED5), onTonalPill: Color(lindoHex: 0x1D2228), inkPrimary: Color(lindoHex: 0x1D2228), inkBody: Color(lindoHex: 0x2B3139), inkSecondary: Color(lindoHex: 0x5A626D), inkTertiary: Color(lindoHex: 0x616873), hairline: Color(lindoHex: 0x1E293B, opacity: 0.09), hairlineSoft: Color(lindoHex: 0x1E293B, opacity: 0.058), codeBg: Color(lindoHex: 0xECE9E2)),
            darkSurface: LindoSurfaceOverrides(canvas: Color(lindoHex: 0x14181C), groupedCanvas: Color(lindoHex: 0x121619), cardSurface: Color(lindoHex: 0x181D22), elevatedSurface: Color(lindoHex: 0x1E252B), feedSurface: Color(lindoHex: 0x101417), selectedRowBg: Color(lindoHex: 0x212830), subtleSurface: Color(lindoHex: 0x1B2127), navBarSurface: Color(lindoHex: 0x0C1013), tonalPill: Color(lindoHex: 0x232B33), onTonalPill: Color(lindoHex: 0xE2E6EA), inkPrimary: Color(lindoHex: 0xE4E8EC), inkBody: Color(lindoHex: 0xCFD5DC), inkSecondary: Color(lindoHex: 0x9BA5B0), inkTertiary: Color(lindoHex: 0x86919E), hairline: Color(lindoHex: 0xFFF0DA, opacity: 0.075), hairlineSoft: Color(lindoHex: 0xFFF0DA, opacity: 0.048), codeBg: Color(lindoHex: 0x111519)),
            lightBrand: LindoBrandAccentOverrides(accent: Color(lindoHex: 0x9E472A), chipBg: Color(lindoHex: 0xFAEAE3), chipFg: Color(lindoHex: 0x9E472A), publishBg: Color(lindoHex: 0x9E472A), publishFg: Color(lindoHex: 0xFFFFFF)),
            darkBrand: LindoBrandAccentOverrides(accent: Color(lindoHex: 0xF3B67A), chipBg: Color(lindoHex: 0x3B281B), chipFg: Color(lindoHex: 0xF3B67A), publishBg: Color(lindoHex: 0xF3B67A), publishFg: Color(lindoHex: 0x161310)),
            lightSemantic: nil,
            darkSemantic: nil,
            radius: nil,
            extensions: ["atmosphereTint": "rgba(243, 182, 122, 0.05)", "snowAccent": "rgba(255, 255, 255, 0.52)", "loadingStyle": "ember-snow", "surfaceTag": "SEASONAL"]
        ),
    ]

    public static func find(id: String) -> LindoThemePack? {
        builtIn.first { $0.id == id }
    }
}

public extension LindoPalette {
    /// Applies any built-in or runtime-registered `LindoThemePack` (surface, brand, semantic, radius)
    /// on top of a resolved `LindoPalette` while keeping semantic `$ref` tokens in sync.
    func applying(_ pack: LindoThemePack?) -> LindoPalette {
        guard let pack = pack else { return self }
        let s = isDark ? pack.darkSurface : pack.lightSurface
        let b = isDark ? pack.darkBrand : pack.lightBrand
        let semOv = isDark ? pack.darkSemantic : pack.lightSemantic
        let rOv = pack.radius

        let nextSurface: LindoSurfacePalette
        if let s = s {
            nextSurface = LindoSurfacePalette(
                canvas: s.canvas ?? surface.canvas,
                groupedCanvas: s.groupedCanvas ?? surface.groupedCanvas,
                cardSurface: s.cardSurface ?? surface.cardSurface,
                elevatedSurface: s.elevatedSurface ?? surface.elevatedSurface,
                feedSurface: s.feedSurface ?? surface.feedSurface,
                selectedRowBg: s.selectedRowBg ?? surface.selectedRowBg,
                subtleSurface: s.subtleSurface ?? surface.subtleSurface,
                navBarSurface: s.navBarSurface ?? surface.navBarSurface,
                tonalPill: s.tonalPill ?? surface.tonalPill,
                onTonalPill: s.onTonalPill ?? surface.onTonalPill,
                inkPrimary: s.inkPrimary ?? surface.inkPrimary,
                inkBody: s.inkBody ?? surface.inkBody,
                inkSecondary: s.inkSecondary ?? surface.inkSecondary,
                inkTertiary: s.inkTertiary ?? surface.inkTertiary,
                hairline: s.hairline ?? surface.hairline,
                hairlineSoft: s.hairlineSoft ?? surface.hairlineSoft,
                codeBg: s.codeBg ?? surface.codeBg,
                hoverOverlay: s.hoverOverlay ?? surface.hoverOverlay,
                pressOverlay: s.pressOverlay ?? surface.pressOverlay
            )
        } else {
            nextSurface = surface
        }

        let nextAccent = b?.accent ?? accent
        let nextChipBg = b?.chipBg ?? activeChipBg
        let nextChipFg = b?.chipFg ?? activeChipFg
        let nextPublishBg = b?.publishBg ?? publishBg
        let nextPublishFg = b?.publishFg ?? publishFg
        let nextSwatch = pack.brandSwatch ?? swatch
        let nextLogoDo = pack.brandLogoDo ?? logoDo

        let resolvedSem = LindoTokens.resolveSemantic(
            isDark: isDark,
            surface: nextSurface,
            accent: nextAccent,
            activeChipBg: nextChipBg,
            activeChipFg: nextChipFg,
            publishBg: nextPublishBg,
            publishFg: nextPublishFg,
            swatch: nextSwatch,
            logoDo: nextLogoDo
        )
        let nextSemantic: LindoSemanticPalette
        if let semOv = semOv {
            nextSemantic = LindoSemanticPalette(
                danger: semOv.danger ?? resolvedSem.danger,
                dangerBg: semOv.dangerBg ?? resolvedSem.dangerBg,
                dangerBorder: semOv.dangerBorder ?? resolvedSem.dangerBorder,
                onDanger: resolvedSem.onDanger,
                warning: semOv.warning ?? resolvedSem.warning,
                warningBg: semOv.warningBg ?? resolvedSem.warningBg,
                warningBorder: semOv.warningBorder ?? resolvedSem.warningBorder,
                success: semOv.success ?? resolvedSem.success,
                successBg: semOv.successBg ?? resolvedSem.successBg,
                successRail: semOv.successRail ?? resolvedSem.successRail,
                info: semOv.info ?? resolvedSem.info,
                infoBg: semOv.infoBg ?? resolvedSem.infoBg,
                verifyTint: resolvedSem.verifyTint,
                verifyBg: resolvedSem.verifyBg,
                unreadRowTintAlpha: resolvedSem.unreadRowTintAlpha,
                unreadBadgeBg: resolvedSem.unreadBadgeBg,
                unreadBadgeFg: resolvedSem.unreadBadgeFg,
                unreadDot: resolvedSem.unreadDot,
                likeFg: semOv.likeFg ?? resolvedSem.likeFg,
                scrimModal: resolvedSem.scrimModal,
                scrimSheet: resolvedSem.scrimSheet,
                scrimLightbox: resolvedSem.scrimLightbox
            )
        } else {
            nextSemantic = resolvedSem
        }

        let nextRadius: LindoRadiusValues
        if let rOv = rOv {
            nextRadius = LindoRadiusValues(
                none: rOv.none ?? radius.none,
                xs: rOv.xs ?? radius.xs,
                sm: rOv.sm ?? radius.sm,
                md: rOv.md ?? radius.md,
                pill: rOv.pill ?? radius.pill
            )
        } else {
            nextRadius = radius
        }

        return LindoPalette(
            isDark: isDark,
            isLightweight: isLightweight,
            preset: preset,
            brandTheme: brandTheme,
            surface: nextSurface,
            semantic: nextSemantic,
            accent: nextAccent,
            activeChipBg: nextChipBg,
            activeChipFg: nextChipFg,
            publishBg: nextPublishBg,
            publishFg: nextPublishFg,
            radius: nextRadius,
            swatch: nextSwatch,
            logoDo: nextLogoDo
        )
    }
}
