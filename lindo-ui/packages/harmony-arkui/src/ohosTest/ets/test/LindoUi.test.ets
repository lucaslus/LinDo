// Lindo UI HarmonyOS NEXT — Minimal @ohos/hypium On-Device / Emulator Test Suite
import { describe, it, expect, afterEach } from '@ohos/hypium';
import {
  applyLindoThemePack,
  computeLindoBoostStats,
  computeLindoTieredFontScales,
  LINDO_ICON_NAMES,
  LindoIconRegistry,
  LindoSharedMotionTicker,
  LindoThemePackRegistry,
  resolveLindoCategoryVisual,
  resolveLindoPalette
} from '../../../../Index';

export default function lindoUiHypiumTests(): void {
  describe('LindoUiArkuiSuite', () => {
    afterEach(() => {
      LindoSharedMotionTicker.reset();
      LindoIconRegistry.clearCustom();
      LindoThemePackRegistry.clearCustom();
    });

    it('verifyNeverRed_evenUnderIdealRed_and_nonlinearFontScales', 0, () => {
      const dark = resolveLindoPalette(true, 'lindo_default', 'OFFICIAL_GOLD', false);
      expect(dark.verifyTint).assertEqual('#FCD34D');
      expect(dark.verifyTint === dark.semantic.danger).assertFalse();
      expect(dark.verifyBg).assertEqual('#1B202B');

      // P0-1 Redline #4 (Verify-Never-Red): IDEAL_RED brand MUST NEVER turn verifyTint red!
      const idealRedDark = resolveLindoPalette(true, 'lindo_default', 'IDEAL_RED', false);
      expect(idealRedDark.accent).assertEqual('#F87171');
      expect(idealRedDark.verifyTint).assertEqual('#FCD34D');
      expect(idealRedDark.verifyTint === idealRedDark.semantic.danger).assertFalse();

      const idealRedLight = resolveLindoPalette(false, 'lindo_default', 'IDEAL_RED', false);
      expect(idealRedLight.accent).assertEqual('#B91C1C');
      expect(idealRedLight.verifyTint).assertEqual('#92400E');
      expect(idealRedLight.verifyTint === idealRedLight.semantic.danger).assertFalse();

      const scales = computeLindoTieredFontScales(1.28);
      expect(scales.reading).assertEqual(1.28);
      expect(scales.meta <= 1.15).assertTrue();
      expect(scales.chrome <= 1.08).assertTrue();
    });

    it('sharedMotionTicker_sharesSingleInterval_and_cleansUp', 0, () => {
      const a: () => void = () => {};
      const b: () => void = () => {};
      LindoSharedMotionTicker.subscribePulse(a);
      LindoSharedMotionTicker.subscribePulse(b);
      expect(LindoSharedMotionTicker.pulseSubscriberCount()).assertEqual(2);
      expect(LindoSharedMotionTicker.hasActivePulseTimer()).assertTrue();

      LindoSharedMotionTicker.unsubscribePulse(a);
      LindoSharedMotionTicker.unsubscribePulse(b);
      expect(LindoSharedMotionTicker.pulseSubscriberCount()).assertEqual(0);
      expect(LindoSharedMotionTicker.hasActivePulseTimer()).assertFalse();
    });

    it('canonicalIcons_themePacks_and_communityRules', 0, () => {
      expect(LINDO_ICON_NAMES.length).assertEqual(157);
      const winter = LindoThemePackRegistry.findById('winter_hearth');
      expect(winter !== undefined).assertTrue();
      if (winter !== undefined) {
        const applied = applyLindoThemePack(resolveLindoPalette(true, 'lindo_default', 'OFFICIAL_GOLD', false), winter);
        expect(applied.accent).assertEqual('#F3B67A');
        expect(applied.verifyTint).assertEqual('#FCD34D');
      }
      const deepSea = resolveLindoCategoryVisual('深海幽域');
      expect(deepSea.restricted).assertTrue();
      expect(computeLindoBoostStats('🚀 前排支持').canSubmit).assertTrue();
    });
  });
}
