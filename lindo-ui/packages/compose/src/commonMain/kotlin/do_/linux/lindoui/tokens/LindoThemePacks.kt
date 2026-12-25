// GENERATED FILE — DO NOT EDIT DIRECTLY. Add/edit lindo-ui/tokens/packs/*.pack.json and run `npm run tokens:build`.
package do_.linux.lindoui.tokens

import androidx.compose.runtime.Immutable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

@Immutable
data class LindoSurfaceOverrides(
    val canvas: Color? = null,
    val groupedCanvas: Color? = null,
    val cardSurface: Color? = null,
    val elevatedSurface: Color? = null,
    val feedSurface: Color? = null,
    val selectedRowBg: Color? = null,
    val subtleSurface: Color? = null,
    val navBarSurface: Color? = null,
    val tonalPill: Color? = null,
    val onTonalPill: Color? = null,
    val inkPrimary: Color? = null,
    val inkBody: Color? = null,
    val inkSecondary: Color? = null,
    val inkTertiary: Color? = null,
    val hairline: Color? = null,
    val hairlineSoft: Color? = null,
    val codeBg: Color? = null,
    val hoverOverlay: Color? = null,
    val pressOverlay: Color? = null,
)

@Immutable
data class LindoBrandAccentOverrides(
    val accent: Color? = null,
    val chipBg: Color? = null,
    val chipFg: Color? = null,
    val publishBg: Color? = null,
    val publishFg: Color? = null,
)

@Immutable
data class LindoSemanticOverrides(
    val danger: Color? = null,
    val dangerBg: Color? = null,
    val dangerBorder: Color? = null,
    val warning: Color? = null,
    val warningBg: Color? = null,
    val warningBorder: Color? = null,
    val success: Color? = null,
    val successBg: Color? = null,
    val successRail: Color? = null,
    val info: Color? = null,
    val infoBg: Color? = null,
    val likeFg: Color? = null,
)

@Immutable
data class LindoRadiusOverrides(
    val none: Dp? = null,
    val xs: Dp? = null,
    val sm: Dp? = null,
    val md: Dp? = null,
    val pill: Dp? = null,
)

@Immutable
data class LindoThemePack(
    val id: String,
    val label: String,
    val description: String = "",
    val kind: String = "custom",
    val brandSwatch: Color? = null,
    val brandLogoDo: Color? = null,
    val lightSurface: LindoSurfaceOverrides? = null,
    val darkSurface: LindoSurfaceOverrides? = null,
    val lightBrand: LindoBrandAccentOverrides? = null,
    val darkBrand: LindoBrandAccentOverrides? = null,
    val lightSemantic: LindoSemanticOverrides? = null,
    val darkSemantic: LindoSemanticOverrides? = null,
    val radius: LindoRadiusOverrides? = null,
    val extensions: Map<String, String> = emptyMap(),
)

object LindoThemePacks {
    val builtIn: List<LindoThemePack> = listOf(
        LindoThemePack(
            id = "oled_midnight",
            label = "纯黑 OLED",
            description = "面向 OLED 屏幕的零发光纯黑阅读主题，极低眩光且保留清晰 0.5px 细分隔层级。",
            kind = "preset",
            brandSwatch = null,
            brandLogoDo = null,
            lightSurface = null,
            darkSurface = LindoSurfaceOverrides(canvas = Color(0xFF000000), groupedCanvas = Color(0xFF000000), cardSurface = Color(0xFF06070A), elevatedSurface = Color(0xFF0D1016), feedSurface = Color(0xFF000000), selectedRowBg = Color(0xFF121620), subtleSurface = Color(0xFF0D1016), navBarSurface = Color(0xFF000000), tonalPill = Color(0xFF161B24), onTonalPill = Color(0xFFE2E4E9), inkPrimary = Color(0xFFE4E6EB), inkBody = Color(0xFFCECFD4), inkSecondary = Color(0xFF949BA8), inkTertiary = Color(0xFF7C8492), hairline = Color(0x16FFFFFF), hairlineSoft = Color(0x0EFFFFFF), codeBg = Color(0xFF0A0D12)),
            lightBrand = null,
            darkBrand = null,
            lightSemantic = null,
            darkSemantic = null,
            radius = null,
            extensions = mapOf("atmosphereTint" to "transparent", "loadingStyle" to "hairline-orbit", "surfaceTag" to "OLED"),
        ),
        LindoThemePack(
            id = "warm_paper",
            label = "护眼暖纸",
            description = "柔和书页暖纸浅色与低蓝光深焙暗色，专为长文深度阅读打造。",
            kind = "preset",
            brandSwatch = null,
            brandLogoDo = null,
            lightSurface = LindoSurfaceOverrides(canvas = Color(0xFFF7F3EA), groupedCanvas = Color(0xFFF2ECE0), cardSurface = Color(0xFFFAF7F0), elevatedSurface = Color(0xFFFFFDF8), feedSurface = Color(0xFFEFE9DC), selectedRowBg = Color(0xFFFFFDF8), subtleSurface = Color(0xFFE9E1D1), navBarSurface = Color(0xFFECE5D6), tonalPill = Color(0xFFE3DAC8), onTonalPill = Color(0xFF231E18), inkPrimary = Color(0xFF231E18), inkBody = Color(0xFF332C24), inkSecondary = Color(0xFF63594D), inkTertiary = Color(0xFF6B6053), hairline = Color(0x1C382C1C), hairlineSoft = Color(0x12382C1C), codeBg = Color(0xFFECE5D6), hoverOverlay = Color(0x0B382C1C), pressOverlay = Color(0x14382C1C)),
            darkSurface = LindoSurfaceOverrides(canvas = Color(0xFF1B1815), groupedCanvas = Color(0xFF181512), cardSurface = Color(0xFF201C18), elevatedSurface = Color(0xFF27221D), feedSurface = Color(0xFF161310), selectedRowBg = Color(0xFF2A241E), subtleSurface = Color(0xFF241F1A), navBarSurface = Color(0xFF13100E), tonalPill = Color(0xFF2F2821), onTonalPill = Color(0xFFE5DDD2), inkPrimary = Color(0xFFE5DDD2), inkBody = Color(0xFFD4CBBF), inkSecondary = Color(0xFFA89E90), inkTertiary = Color(0xFF94897B), hairline = Color(0x14F5E8D4), hairlineSoft = Color(0x0DF5E8D4), codeBg = Color(0xFF161310), hoverOverlay = Color(0x0DF5E8D4), pressOverlay = Color(0x17F5E8D4)),
            lightBrand = null,
            darkBrand = null,
            lightSemantic = null,
            darkSemantic = null,
            radius = null,
            extensions = mapOf("atmosphereTint" to "rgba(217, 148, 48, 0.04)", "loadingStyle" to "ink-pulse", "surfaceTag" to "PAPER"),
        ),
        LindoThemePack(
            id = "winter_hearth",
            label = "冬夜暖炉",
            description = "克制节日拓展主题示例：以松烟墨与暖炉琥珀做极淡氛围层，保持正文阅读零干扰。",
            kind = "seasonal",
            brandSwatch = Color(0xFFD97757),
            brandLogoDo = Color(0xFFD97757),
            lightSurface = LindoSurfaceOverrides(canvas = Color(0xFFF7F6F3), groupedCanvas = Color(0xFFF2F0EC), cardSurface = Color(0xFFFBFAF8), elevatedSurface = Color(0xFFFFFFFF), feedSurface = Color(0xFFEFEDE8), selectedRowBg = Color(0xFFFFFFFF), subtleSurface = Color(0xFFEAE6DF), navBarSurface = Color(0xFFECE9E2), tonalPill = Color(0xFFE3DED5), onTonalPill = Color(0xFF1D2228), inkPrimary = Color(0xFF1D2228), inkBody = Color(0xFF2B3139), inkSecondary = Color(0xFF5A626D), inkTertiary = Color(0xFF616873), hairline = Color(0x171E293B), hairlineSoft = Color(0x0F1E293B), codeBg = Color(0xFFECE9E2)),
            darkSurface = LindoSurfaceOverrides(canvas = Color(0xFF14181C), groupedCanvas = Color(0xFF121619), cardSurface = Color(0xFF181D22), elevatedSurface = Color(0xFF1E252B), feedSurface = Color(0xFF101417), selectedRowBg = Color(0xFF212830), subtleSurface = Color(0xFF1B2127), navBarSurface = Color(0xFF0C1013), tonalPill = Color(0xFF232B33), onTonalPill = Color(0xFFE2E6EA), inkPrimary = Color(0xFFE4E8EC), inkBody = Color(0xFFCFD5DC), inkSecondary = Color(0xFF9BA5B0), inkTertiary = Color(0xFF86919E), hairline = Color(0x13FFF0DA), hairlineSoft = Color(0x0CFFF0DA), codeBg = Color(0xFF111519)),
            lightBrand = LindoBrandAccentOverrides(accent = Color(0xFF9E472A), chipBg = Color(0xFFFAEAE3), chipFg = Color(0xFF9E472A), publishBg = Color(0xFF9E472A), publishFg = Color(0xFFFFFFFF)),
            darkBrand = LindoBrandAccentOverrides(accent = Color(0xFFF3B67A), chipBg = Color(0xFF3B281B), chipFg = Color(0xFFF3B67A), publishBg = Color(0xFFF3B67A), publishFg = Color(0xFF161310)),
            lightSemantic = null,
            darkSemantic = null,
            radius = null,
            extensions = mapOf("atmosphereTint" to "rgba(243, 182, 122, 0.05)", "snowAccent" to "rgba(255, 255, 255, 0.52)", "loadingStyle" to "ember-snow", "surfaceTag" to "SEASONAL"),
        ),
    )

    fun findById(id: String): LindoThemePack? = builtIn.firstOrNull { it.id == id }
}

/** Applies any built-in or runtime-registered `LindoThemePack` (surface, brand, semantic, radius) on top of a resolved `LindoPalette`. */
fun LindoPalette.applying(pack: LindoThemePack?): LindoPalette {
    if (pack == null) return this
    val s = if (isDark) pack.darkSurface else pack.lightSurface
    val b = if (isDark) pack.darkBrand else pack.lightBrand
    val semOv = if (isDark) pack.darkSemantic else pack.lightSemantic
    val rOv = pack.radius

    val nextSurface = if (s == null) surface else surface.copy(
        canvas = s.canvas ?: surface.canvas,
        groupedCanvas = s.groupedCanvas ?: surface.groupedCanvas,
        cardSurface = s.cardSurface ?: surface.cardSurface,
        elevatedSurface = s.elevatedSurface ?: surface.elevatedSurface,
        feedSurface = s.feedSurface ?: surface.feedSurface,
        selectedRowBg = s.selectedRowBg ?: surface.selectedRowBg,
        subtleSurface = s.subtleSurface ?: surface.subtleSurface,
        navBarSurface = s.navBarSurface ?: surface.navBarSurface,
        tonalPill = s.tonalPill ?: surface.tonalPill,
        onTonalPill = s.onTonalPill ?: surface.onTonalPill,
        inkPrimary = s.inkPrimary ?: surface.inkPrimary,
        inkBody = s.inkBody ?: surface.inkBody,
        inkSecondary = s.inkSecondary ?: surface.inkSecondary,
        inkTertiary = s.inkTertiary ?: surface.inkTertiary,
        hairline = s.hairline ?: surface.hairline,
        hairlineSoft = s.hairlineSoft ?: surface.hairlineSoft,
        codeBg = s.codeBg ?: surface.codeBg,
        hoverOverlay = s.hoverOverlay ?: surface.hoverOverlay,
        pressOverlay = s.pressOverlay ?: surface.pressOverlay,
    )
    val nextAccent = b?.accent ?: accent
    val nextChipBg = b?.chipBg ?: activeChipBg
    val nextChipFg = b?.chipFg ?: activeChipFg
    val nextPublishBg = b?.publishBg ?: publishBg
    val nextPublishFg = b?.publishFg ?: publishFg
    val nextSwatch = pack.brandSwatch ?: swatch
    val nextLogoDo = pack.brandLogoDo ?: logoDo

    val resolvedSem = LindoTokens.resolveSemantic(
        isDark = isDark,
        surface = nextSurface,
        accent = nextAccent,
        activeChipBg = nextChipBg,
        activeChipFg = nextChipFg,
        publishBg = nextPublishBg,
        publishFg = nextPublishFg,
        swatch = nextSwatch,
        logoDo = nextLogoDo,
    )
    val nextSemantic = if (semOv == null) resolvedSem else resolvedSem.copy(
        danger = semOv.danger ?: resolvedSem.danger,
        dangerBg = semOv.dangerBg ?: resolvedSem.dangerBg,
        dangerBorder = semOv.dangerBorder ?: resolvedSem.dangerBorder,
        warning = semOv.warning ?: resolvedSem.warning,
        warningBg = semOv.warningBg ?: resolvedSem.warningBg,
        warningBorder = semOv.warningBorder ?: resolvedSem.warningBorder,
        success = semOv.success ?: resolvedSem.success,
        successBg = semOv.successBg ?: resolvedSem.successBg,
        successRail = semOv.successRail ?: resolvedSem.successRail,
        info = semOv.info ?: resolvedSem.info,
        infoBg = semOv.infoBg ?: resolvedSem.infoBg,
        likeFg = semOv.likeFg ?: resolvedSem.likeFg,
    )
    val nextRadius = if (rOv == null) radius else radius.copy(
        none = rOv.none ?: radius.none,
        xs = rOv.xs ?: radius.xs,
        sm = rOv.sm ?: radius.sm,
        md = rOv.md ?: radius.md,
        pill = rOv.pill ?: radius.pill,
    )

    return copy(
        surface = nextSurface,
        semantic = nextSemantic,
        accent = nextAccent,
        activeChipBg = nextChipBg,
        activeChipFg = nextChipFg,
        publishBg = nextPublishBg,
        publishFg = nextPublishFg,
        radius = nextRadius,
        swatch = nextSwatch,
        logoDo = nextLogoDo,
    )
}
