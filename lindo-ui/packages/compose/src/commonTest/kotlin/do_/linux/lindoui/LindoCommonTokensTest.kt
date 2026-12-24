package do_.linux.lindoui

import androidx.compose.ui.graphics.Color
import do_.linux.lindoui.tokens.LindoBrandTheme
import do_.linux.lindoui.tokens.LindoColorPreset
import do_.linux.lindoui.tokens.LindoThemePacks
import do_.linux.lindoui.tokens.LindoTokens
import do_.linux.lindoui.tokens.applying
import do_.linux.lindoui.tokens.computeLindoTieredFontScales
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue

/**
 * Pure KMP `commonTest` suite validating platform-independent token invariants,
 * full 7-brand × light/dark × standard/lightweight × ThemePack Verify-Never-Red matrix,
 * and NaN/non-positive font-scale safety.
 */
class LindoCommonTokensTest {

    @Test
    fun verifyNeverRedHoldsAcrossAll7BrandsModesLightweightAndThemePacks() {
        for (brand in LindoBrandTheme.entries) {
            for (isDark in listOf(false, true)) {
                val expectedVerifyTint = if (isDark) Color(0xFFFCD34D) else Color(0xFF92400E)
                val expectedVerifyBg = if (isDark) Color(0xFF1B202B) else Color(0xFFE5E7EB)
                for (preset in LindoColorPreset.entries) {
                    for (isLightweight in listOf(false, true)) {
                        val palette = LindoTokens.resolvePalette(
                            isDark = isDark,
                            preset = preset,
                            brandTheme = brand,
                            isLightweight = isLightweight,
                        )
                        assertEquals(
                            expectedVerifyTint,
                            palette.verifyTint,
                            "verifyTint must remain fixed non-red for brand=${brand.name} isDark=$isDark preset=${preset.name} lw=$isLightweight",
                        )
                        assertEquals(
                            expectedVerifyBg,
                            palette.verifyBg,
                            "verifyBg must remain fixed neutral for brand=${brand.name} isDark=$isDark",
                        )
                        assertNotEquals(palette.semantic.danger, palette.verifyTint)
                        for (pack in LindoThemePacks.builtIn) {
                            val packed = palette.applying(pack)
                            assertEquals(expectedVerifyTint, packed.verifyTint, "pack=${pack.id} must not mutate verifyTint")
                            assertEquals(expectedVerifyBg, packed.verifyBg, "pack=${pack.id} must not mutate verifyBg")
                        }
                    }
                }
            }
        }
    }

    @Test
    fun tieredFontScalesGuardNaNAndNonPositiveInputs() {
        val nanScales = computeLindoTieredFontScales(Float.NaN)
        assertEquals(1.0f, nanScales.reading)
        assertEquals(1.0f, nanScales.meta)
        assertEquals(1.0f, nanScales.chrome)

        val negScales = computeLindoTieredFontScales(-2.0f)
        assertEquals(1.0f, negScales.reading)
        assertTrue(negScales.meta in 0.94f..1.14f)
        assertTrue(negScales.chrome in 0.96f..1.08f)
    }
}
