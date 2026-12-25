// GENERATED FILE — DO NOT EDIT DIRECTLY. Edit lindo-ui/tokens/*.json and run `npm run tokens:build`.
package do_.linux.lindoui.tokens

import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Immutable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

enum class LindoBrandTheme(
    val label: String,
    val swatch: Color,
    val logoDo: Color,
    val lightAccent: Color,
    val lightChipBg: Color,
    val lightChipFg: Color,
    val lightPublishBg: Color,
    val lightPublishFg: Color,
    val darkAccent: Color,
    val darkChipBg: Color,
    val darkChipFg: Color,
    val darkPublishBg: Color,
    val darkPublishFg: Color,
) {
    WARM_ORANGE(
        label = "橙",
        swatch = Color(0xFFF97316),
        logoDo = Color(0xFFF97316),
        lightAccent = Color(0xFF9A3412),
        lightChipBg = Color(0xFFFFEDD5),
        lightChipFg = Color(0xFF9A3412),
        lightPublishBg = Color(0xFF9A3412),
        lightPublishFg = Color(0xFFFFFFFF),
        darkAccent = Color(0xFFFDBA74),
        darkChipBg = Color(0xFF482913),
        darkChipFg = Color(0xFFFDBA74),
        darkPublishBg = Color(0xFFFDBA74),
        darkPublishFg = Color(0xFF111827),
    ),
    OFFICIAL_GOLD(
        label = "金",
        swatch = Color(0xFFF59E0B),
        logoDo = Color(0xFFF59E0B),
        lightAccent = Color(0xFFB45309),
        lightChipBg = Color(0xFFFEF3C7),
        lightChipFg = Color(0xFFB45309),
        lightPublishBg = Color(0xFFF59E0B),
        lightPublishFg = Color(0xFF111827),
        darkAccent = Color(0xFFFCD34D),
        darkChipBg = Color(0xFF3F2E05),
        darkChipFg = Color(0xFFFCD34D),
        darkPublishBg = Color(0xFFFCD34D),
        darkPublishFg = Color(0xFF111827),
    ),
    GEEK_BLUE(
        label = "蓝",
        swatch = Color(0xFF2563EB),
        logoDo = Color(0xFF2563EB),
        lightAccent = Color(0xFF1D4ED8),
        lightChipBg = Color(0xFFEFF6FF),
        lightChipFg = Color(0xFF1D4ED8),
        lightPublishBg = Color(0xFF1D4ED8),
        lightPublishFg = Color(0xFFFFFFFF),
        darkAccent = Color(0xFF60A5FA),
        darkChipBg = Color(0xFF172554),
        darkChipFg = Color(0xFF60A5FA),
        darkPublishBg = Color(0xFF60A5FA),
        darkPublishFg = Color(0xFF111827),
    ),
    BAMBOO_GREEN(
        label = "绿",
        swatch = Color(0xFF059669),
        logoDo = Color(0xFF059669),
        lightAccent = Color(0xFF047857),
        lightChipBg = Color(0xFFECFDF5),
        lightChipFg = Color(0xFF047857),
        lightPublishBg = Color(0xFF047857),
        lightPublishFg = Color(0xFFFFFFFF),
        darkAccent = Color(0xFF34D399),
        darkChipBg = Color(0xFF064E3B),
        darkChipFg = Color(0xFF34D399),
        darkPublishBg = Color(0xFF34D399),
        darkPublishFg = Color(0xFF111827),
    ),
    IDEAL_RED(
        label = "红",
        swatch = Color(0xFFE03E3E),
        logoDo = Color(0xFFE03E3E),
        lightAccent = Color(0xFFB91C1C),
        lightChipBg = Color(0xFFFDF2F2),
        lightChipFg = Color(0xFFB91C1C),
        lightPublishBg = Color(0xFFB91C1C),
        lightPublishFg = Color(0xFFFFFFFF),
        darkAccent = Color(0xFFF87171),
        darkChipBg = Color(0xFF3F1515),
        darkChipFg = Color(0xFFF87171),
        darkPublishBg = Color(0xFFF87171),
        darkPublishFg = Color(0xFF111827),
    ),
    SOFT_PURPLE(
        label = "紫",
        swatch = Color(0xFF8B5CF6),
        logoDo = Color(0xFF8B5CF6),
        lightAccent = Color(0xFF6D28D9),
        lightChipBg = Color(0xFFF3E8FF),
        lightChipFg = Color(0xFF6D28D9),
        lightPublishBg = Color(0xFF6D28D9),
        lightPublishFg = Color(0xFFFFFFFF),
        darkAccent = Color(0xFFC4B5FD),
        darkChipBg = Color(0xFF30204B),
        darkChipFg = Color(0xFFC4B5FD),
        darkPublishBg = Color(0xFFC4B5FD),
        darkPublishFg = Color(0xFF111827),
    ),
    CLEAR_TEAL(
        label = "青",
        swatch = Color(0xFF0891B2),
        logoDo = Color(0xFF0891B2),
        lightAccent = Color(0xFF0E7490),
        lightChipBg = Color(0xFFCFFAFE),
        lightChipFg = Color(0xFF0E7490),
        lightPublishBg = Color(0xFF0E7490),
        lightPublishFg = Color(0xFFFFFFFF),
        darkAccent = Color(0xFF67E8F9),
        darkChipBg = Color(0xFF153C46),
        darkChipFg = Color(0xFF67E8F9),
        darkPublishBg = Color(0xFF67E8F9),
        darkPublishFg = Color(0xFF111827),
    );
}

enum class LindoColorPreset(val key: String, val label: String) {
    LINDO_DEFAULT(key = "lindo_default", label = "Lindo 默认"),
    LINUXDO_WEB(key = "linuxdo_web", label = "官方网页版"),
    SOFT_CHARCOAL(key = "soft_charcoal", label = "柔和深灰");
}

enum class LindoFontScalePreset(val label: String, val scale: Float) {
    MINIMUM(label = "最小", scale = 0.88f),
    SMALL(label = "小", scale = 0.94f),
    STANDARD(label = "标准", scale = 1f),
    LARGE(label = "大", scale = 1.12f),
    MAXIMUM(label = "最大", scale = 1.28f);
}

@Immutable
data class LindoTieredFontScales(
    val reading: Float,
    val meta: Float,
    val chrome: Float,
)

fun computeLindoTieredFontScales(rawScale: Float): LindoTieredFontScales {
    val safe = if (rawScale.isFinite() && rawScale > 0f) rawScale else 1.0f
    val reading = safe.coerceIn(0.85f, 1.35f)
    val delta = reading - 1.0f
    return LindoTieredFontScales(
        reading = reading,
        meta = (1.0f + delta * 0.5f).coerceIn(0.94f, 1.14f),
        chrome = (1.0f + delta * 0.25f).coerceIn(0.96f, 1.08f),
    )
}

enum class LindoRadiusToken { NONE, XS, SM, MD, PILL }

@Immutable
data class LindoRadiusValues(
    val none: Dp,
    val xs: Dp,
    val sm: Dp,
    val md: Dp,
    val pill: Dp,
)

@Immutable
data class LindoSurfacePalette(
    val canvas: Color,
    val groupedCanvas: Color,
    val cardSurface: Color,
    val elevatedSurface: Color,
    val feedSurface: Color,
    val selectedRowBg: Color,
    val subtleSurface: Color,
    val navBarSurface: Color,
    val tonalPill: Color,
    val onTonalPill: Color,
    val inkPrimary: Color,
    val inkBody: Color,
    val inkSecondary: Color,
    val inkTertiary: Color,
    val hairline: Color,
    val hairlineSoft: Color,
    val codeBg: Color,
    val hoverOverlay: Color,
    val pressOverlay: Color,
)

@Immutable
data class LindoSemanticPalette(
    val danger: Color,
    val dangerBg: Color,
    val dangerBorder: Color,
    val onDanger: Color,
    val warning: Color,
    val warningBg: Color,
    val warningBorder: Color,
    val success: Color,
    val successBg: Color,
    val successRail: Color,
    val info: Color,
    val infoBg: Color,
    val verifyTint: Color,
    val verifyBg: Color,
    val unreadRowTintAlpha: Float,
    val unreadBadgeBg: Color,
    val unreadBadgeFg: Color,
    val unreadDot: Color,
    val likeFg: Color,
    val scrimModal: Color,
    val scrimSheet: Color,
    val scrimLightbox: Color,
)

@Immutable
data class LindoPalette(
    val isDark: Boolean,
    val isLightweight: Boolean,
    val preset: LindoColorPreset,
    val brandTheme: LindoBrandTheme,
    val surface: LindoSurfacePalette,
    val semantic: LindoSemanticPalette,
    val accent: Color,
    val activeChipBg: Color,
    val activeChipFg: Color,
    val publishBg: Color,
    val publishFg: Color,
    val radius: LindoRadiusValues,
    val swatch: Color = brandTheme.swatch,
    val logoDo: Color = brandTheme.logoDo,
) {
    /** Resolved from semantic.tokens.json ($ref-aware; verifyTint is fixed non-red amber/gold). */
    val verifyTint: Color get() = semantic.verifyTint
    val verifyBg: Color get() = semantic.verifyBg
    val unreadBadgeBg: Color get() = semantic.unreadBadgeBg

    fun shape(token: LindoRadiusToken): Shape = when (token) {
        LindoRadiusToken.NONE -> RectangleShape
        LindoRadiusToken.XS -> if (radius.xs == 0.dp) RectangleShape else RoundedCornerShape(radius.xs)
        LindoRadiusToken.SM -> if (radius.sm == 0.dp) RectangleShape else RoundedCornerShape(radius.sm)
        LindoRadiusToken.MD -> if (radius.md == 0.dp) RectangleShape else RoundedCornerShape(radius.md)
        LindoRadiusToken.PILL -> RoundedCornerShape(percent = 50)
    }
}

object LindoTokens {
    val StandardRadius = LindoRadiusValues(0.dp, 6.dp, 10.dp, 14.dp, 9999.dp)
    val LightweightRadius = LindoRadiusValues(0.dp, 0.dp, 0.dp, 6.dp, 9999.dp)

    val SpacingXs = 4.dp
    val SpacingSm = 8.dp
    val SpacingMd = 12.dp
    val SpacingLg = 16.dp
    val SpacingXl = 20.dp
    val SpacingXxl = 24.dp
    val HairlineWidth = 0.5.dp
    val PageHorizontalPadding = 16.dp
    val SettingRowMinHeight = 48.dp

    val MobileMinHitTarget = 44.dp
    val MobilePreferredHitTarget = 48.dp

    val ModalCompactMaxWidth = 420.dp
    val ModalStandardMaxWidth = 460.dp
    val ModalSearchMaxWidth = 640.dp
    val SettingsMaxWidth = 600.dp
    val DiscoverMaxWidth = 840.dp
    val TopicReaderMaxWidth = 900.dp

    const val MotionFastMs = 120
    const val MotionNormalMs = 200
    const val MotionSheetMs = 260
    const val MotionSpinnerMs = 720
    const val MotionRefreshSpinMs = 760
    const val MotionSkeletonPulseMs = 900
    const val MotionBrandPulseMs = 1400
    const val MotionCometSpinMs = 1350
    const val MotionWaveDotMs = 960

    val DisplaySize = 22.sp
    val TitleSize = 17.sp
    val HeadingSize = 16.sp
    val BodySize = 15.sp
    val SubSize = 14.sp
    val MetaSize = 12.5.sp
    val CaptionSize = 12.sp

    /** Dedicated high-contrast foreground tokens for fixed dark/light media scrims & bright swatches (decoupled from semantic.onDanger). */
    val OnDarkInk = Color(0xFFF8FAFC)
    val OnLightInk = Color(0xFF111827)

    private val StandardLightDefault = LindoSurfacePalette(
        canvas = Color(0xFFF4F6F8),
        groupedCanvas = Color(0xFFF4F6F8),
        cardSurface = Color(0xFFF8F9FB),
        elevatedSurface = Color(0xFFFFFFFF),
        feedSurface = Color(0xFFECEEF2),
        selectedRowBg = Color(0xFFFAFBFD),
        subtleSurface = Color(0xFFE5E7EB),
        navBarSurface = Color(0xFFE5E7EB),
        tonalPill = Color(0xFFDFE1E5),
        onTonalPill = Color(0xFF161A22),
        inkPrimary = Color(0xFF161A22),
        inkBody = Color(0xFF242933),
        inkSecondary = Color(0xFF4F5665),
        inkTertiary = Color(0xFF5F6776),
        hairline = Color(0x160F172A),
        hairlineSoft = Color(0x100F172A),
        codeBg = Color(0xFFE5E7EB),
        hoverOverlay = Color(0x0B0F172A),
        pressOverlay = Color(0x140F172A),
    )
    private val StandardLightWeb = LindoSurfacePalette(
        canvas = Color(0xFFFFFFFF),
        groupedCanvas = Color(0xFFF5F6F7),
        cardSurface = Color(0xFFFFFFFF),
        elevatedSurface = Color(0xFFFFFFFF),
        feedSurface = Color(0xFFF5F6F7),
        selectedRowBg = Color(0xFFF0F4F8),
        subtleSurface = Color(0xFFF5F6F7),
        navBarSurface = Color(0xFFFFFFFF),
        tonalPill = Color(0xFFEAECEF),
        onTonalPill = Color(0xFF222222),
        inkPrimary = Color(0xFF222222),
        inkBody = Color(0xFF222222),
        inkSecondary = Color(0xFF646464),
        inkTertiary = Color(0xFF6B6B6B),
        hairline = Color(0xFFE5E7EB),
        hairlineSoft = Color(0xFFEEF0F3),
        codeBg = Color(0xFFF5F6F7),
        hoverOverlay = Color(0x0A0F172A),
        pressOverlay = Color(0x120F172A),
    )
    private val StandardLightCharcoal = LindoSurfacePalette(
        canvas = Color(0xFFF2F4F7),
        groupedCanvas = Color(0xFFEAECEF),
        cardSurface = Color(0xFFF7F8FA),
        elevatedSurface = Color(0xFFFFFFFF),
        feedSurface = Color(0xFFEAECEF),
        selectedRowBg = Color(0xFFFFFFFF),
        subtleSurface = Color(0xFFE4E7EC),
        navBarSurface = Color(0xFFE9ECF1),
        tonalPill = Color(0xFFDCE0E6),
        onTonalPill = Color(0xFF1D242E),
        inkPrimary = Color(0xFF1D242E),
        inkBody = Color(0xFF2A323F),
        inkSecondary = Color(0xFF545E6D),
        inkTertiary = Color(0xFF5E6776),
        hairline = Color(0xFFD5DAE2),
        hairlineSoft = Color(0xFFE1E5EC),
        codeBg = Color(0xFFEAECEF),
        hoverOverlay = Color(0x0A0F172A),
        pressOverlay = Color(0x130F172A),
    )
    private val StandardDarkDefault = LindoSurfacePalette(
        canvas = Color(0xFF161A23),
        groupedCanvas = Color(0xFF161A23),
        cardSurface = Color(0xFF161A23),
        elevatedSurface = Color(0xFF1B202B),
        feedSurface = Color(0xFF11141B),
        selectedRowBg = Color(0xFF1C212E),
        subtleSurface = Color(0xFF1B202B),
        navBarSurface = Color(0xFF0C0E13),
        tonalPill = Color(0xFF212735),
        onTonalPill = Color(0xFFDADBDF),
        inkPrimary = Color(0xFFDADBDF),
        inkBody = Color(0xFFC9CBCF),
        inkSecondary = Color(0xFF9297A3),
        inkTertiary = Color(0xFF838A98),
        hairline = Color(0x0FFFFFFF),
        hairlineSoft = Color(0x0BFFFFFF),
        codeBg = Color(0xFF1B202B),
        hoverOverlay = Color(0x0DDADBDF),
        pressOverlay = Color(0x16DADBDF),
    )
    private val StandardDarkWeb = LindoSurfacePalette(
        canvas = Color(0xFF222222),
        groupedCanvas = Color(0xFF1E1E1E),
        cardSurface = Color(0xFF2A2A2A),
        elevatedSurface = Color(0xFF2F2F2F),
        feedSurface = Color(0xFF222222),
        selectedRowBg = Color(0xFF313131),
        subtleSurface = Color(0xFF1C1C1C),
        navBarSurface = Color(0xFF1C1C1C),
        tonalPill = Color(0xFF363636),
        onTonalPill = Color(0xFFDDDDDD),
        inkPrimary = Color(0xFFDDDDDD),
        inkBody = Color(0xFFD2D2D2),
        inkSecondary = Color(0xFFADADAD),
        inkTertiary = Color(0xFF969696),
        hairline = Color(0xFF383838),
        hairlineSoft = Color(0xFF2F2F2F),
        codeBg = Color(0xFF1B1B1B),
        hoverOverlay = Color(0x0DFFFFFF),
        pressOverlay = Color(0x16FFFFFF),
    )
    private val StandardDarkCharcoal = LindoSurfacePalette(
        canvas = Color(0xFF1C2128),
        groupedCanvas = Color(0xFF191E24),
        cardSurface = Color(0xFF22272E),
        elevatedSurface = Color(0xFF272D36),
        feedSurface = Color(0xFF1C2128),
        selectedRowBg = Color(0xFF292F38),
        subtleSurface = Color(0xFF272D36),
        navBarSurface = Color(0xFF171B21),
        tonalPill = Color(0xFF2D333B),
        onTonalPill = Color(0xFFDCE3EA),
        inkPrimary = Color(0xFFDCE3EA),
        inkBody = Color(0xFFCDD5DF),
        inkSecondary = Color(0xFF9CAAB8),
        inkTertiary = Color(0xFF8B98A6),
        hairline = Color(0xFF373E47),
        hairlineSoft = Color(0xFF2D333B),
        codeBg = Color(0xFF191E24),
        hoverOverlay = Color(0x0DDCE3EA),
        pressOverlay = Color(0x16DCE3EA),
    )
    private val LightweightLight = LindoSurfacePalette(
        canvas = Color(0xFFFFFFFF),
        groupedCanvas = Color(0xFFFAFAFB),
        cardSurface = Color(0xFFFFFFFF),
        elevatedSurface = Color(0xFFFFFFFF),
        feedSurface = Color(0xFFFAFAFB),
        selectedRowBg = Color(0xFFF2F4F7),
        subtleSurface = Color(0xFFF3F4F6),
        navBarSurface = Color(0xFFF7F8FA),
        tonalPill = Color(0xFFEEF0F4),
        onTonalPill = Color(0xFF111827),
        inkPrimary = Color(0xFF111827),
        inkBody = Color(0xFF1F2937),
        inkSecondary = Color(0xFF525866),
        inkTertiary = Color(0xFF687080),
        hairline = Color(0xFFE9ECF0),
        hairlineSoft = Color(0xFFF0F2F5),
        codeBg = Color(0xFFF3F4F6),
        hoverOverlay = Color(0x090F172A),
        pressOverlay = Color(0x110F172A),
    )
    private val LightweightDark = LindoSurfacePalette(
        canvas = Color(0xFF111214),
        groupedCanvas = Color(0xFF111214),
        cardSurface = Color(0xFF111214),
        elevatedSurface = Color(0xFF17191E),
        feedSurface = Color(0xFF141619),
        selectedRowBg = Color(0xFF1C1F24),
        subtleSurface = Color(0xFF1A1D22),
        navBarSurface = Color(0xFF141619),
        tonalPill = Color(0xFF22252C),
        onTonalPill = Color(0xFFECEEF2),
        inkPrimary = Color(0xFFECEEF2),
        inkBody = Color(0xFFD4D7DD),
        inkSecondary = Color(0xFF949BA8),
        inkTertiary = Color(0xFF7E8593),
        hairline = Color(0xFF23262E),
        hairlineSoft = Color(0xFF1C1F26),
        codeBg = Color(0xFF1A1D22),
        hoverOverlay = Color(0x0BECEEF2),
        pressOverlay = Color(0x14ECEEF2),
    )

    @Suppress("UNUSED_PARAMETER")
    fun resolveSemantic(
        isDark: Boolean,
        surface: LindoSurfacePalette,
        accent: Color,
        activeChipBg: Color,
        activeChipFg: Color,
        publishBg: Color,
        publishFg: Color,
        swatch: Color,
        logoDo: Color,
    ): LindoSemanticPalette = if (isDark) {
        LindoSemanticPalette(
            danger = Color(0xFFF87171),
            dangerBg = Color(0x1CF87171),
            dangerBorder = Color(0x6BF87171),
            onDanger = Color(0xFF111214),
            warning = Color(0xFFFBBF24),
            warningBg = Color(0x1CFBBF24),
            warningBorder = Color(0x5CFBBF24),
            success = Color(0xFF34D399),
            successBg = Color(0x2134D399),
            successRail = Color(0x9E34D399),
            info = Color(0xFF60A5FA),
            infoBg = Color(0x1F60A5FA),
            verifyTint = Color(0xFFFCD34D),
            verifyBg = Color(0xFF1B202B),
            unreadBadgeBg = accent,
            unreadBadgeFg = Color(0xFF111827),
            unreadDot = Color(0xFFEF4444),
            likeFg = Color(0xFFFB7185),
            scrimModal = Color(0x8F000000),
            scrimSheet = Color(0x85000000),
            scrimLightbox = Color(0xE0000000),
            unreadRowTintAlpha = 0.08f,
        )
    } else {
        LindoSemanticPalette(
            danger = Color(0xFFB91C1C),
            dangerBg = Color(0x17DC2626),
            dangerBorder = Color(0x5CDC2626),
            onDanger = Color(0xFFFFFFFF),
            warning = Color(0xFF92400E),
            warningBg = Color(0x17D97706),
            warningBorder = Color(0x57D97706),
            success = Color(0xFF065F46),
            successBg = Color(0x1A059669),
            successRail = Color(0x8C059669),
            info = Color(0xFF1D4ED8),
            infoBg = Color(0x172563EB),
            verifyTint = Color(0xFF92400E),
            verifyBg = Color(0xFFE5E7EB),
            unreadBadgeBg = accent,
            unreadBadgeFg = Color(0xFFFFFFFF),
            unreadDot = Color(0xFFD92D3F),
            likeFg = Color(0xFFE11D48),
            scrimModal = Color(0x6B0F172A),
            scrimSheet = Color(0x5C0F172A),
            scrimLightbox = Color(0xE0000000),
            unreadRowTintAlpha = 0.06f,
        )
    }

    fun resolvePalette(
        isDark: Boolean,
        preset: LindoColorPreset = LindoColorPreset.LINDO_DEFAULT,
        brandTheme: LindoBrandTheme = LindoBrandTheme.OFFICIAL_GOLD,
        isLightweight: Boolean = false,
    ): LindoPalette {
        val surface = when {
            isLightweight && isDark -> LightweightDark
            isLightweight -> LightweightLight
            isDark -> when (preset) {
                LindoColorPreset.LINDO_DEFAULT -> StandardDarkDefault
                LindoColorPreset.LINUXDO_WEB -> StandardDarkWeb
                LindoColorPreset.SOFT_CHARCOAL -> StandardDarkCharcoal
            }
            else -> when (preset) {
                LindoColorPreset.LINDO_DEFAULT -> StandardLightDefault
                LindoColorPreset.LINUXDO_WEB -> StandardLightWeb
                LindoColorPreset.SOFT_CHARCOAL -> StandardLightCharcoal
            }
        }
        val accent = if (isDark) brandTheme.darkAccent else brandTheme.lightAccent
        val activeChipBg = if (isDark) brandTheme.darkChipBg else brandTheme.lightChipBg
        val activeChipFg = if (isDark) brandTheme.darkChipFg else brandTheme.lightChipFg
        val publishBg = if (isDark) brandTheme.darkPublishBg else brandTheme.lightPublishBg
        val publishFg = if (isDark) brandTheme.darkPublishFg else brandTheme.lightPublishFg
        val semantic = resolveSemantic(
            isDark = isDark,
            surface = surface,
            accent = accent,
            activeChipBg = activeChipBg,
            activeChipFg = activeChipFg,
            publishBg = publishBg,
            publishFg = publishFg,
            swatch = brandTheme.swatch,
            logoDo = brandTheme.logoDo,
        )
        return LindoPalette(
            isDark = isDark,
            isLightweight = isLightweight,
            preset = preset,
            brandTheme = brandTheme,
            surface = surface,
            semantic = semantic,
            accent = accent,
            activeChipBg = activeChipBg,
            activeChipFg = activeChipFg,
            publishBg = publishBg,
            publishFg = publishFg,
            radius = if (isLightweight) LightweightRadius else StandardRadius,
            swatch = brandTheme.swatch,
            logoDo = brandTheme.logoDo,
        )
    }
}
