// Lindo UI HarmonyOS NEXT — Minimal @ohos/hypium On-Device / Emulator Test Suite
import { describe, it, expect, afterEach } from '@ohos/hypium';
import {
  addLindoTag,
  applyLindoThemePack,
  canApplyLindoDateRange,
  canSubmitLindoPoll,
  clampLindoFabYRatio,
  clampLindoFloor,
  clampLindoLightboxIndex,
  clampLindoProgress,
  clampLindoRevisionVersion,
  clampLindoShortcutColumns,
  clampLindoSplitWidth,
  clampLindoTocLevel,
  computeLindoBoostStats,
  computeLindoPollPercent,
  computeLindoPullRefreshOffset,
  computeLindoScrubFloor,
  computeLindoTieredFontScales,
  DEFAULT_LINDO_COMPONENT_DEFAULTS,
  filterLindoTagSuggestions,
  formatLindoBadgeCount,
  formatLindoFindMatchCounter,
  formatLindoProgressPercent,
  isLindoDateRangeInverted,
  isLindoIsoDateValid,
  isLindoPullRefreshArmed,
  LINDO_ICON_NAMES,
  LindoIconRegistry,
  LindoMetrics,
  LindoSharedMotionTicker,
  LindoThemePackRegistry,
  mergeLindoComponentDefaults,
  normalizeLindoTagCandidate,
  normalizeLindoUserHandle,
  removeLastLindoTag,
  resolveLindoCategoryVisual,
  resolveLindoExternalLinkTier,
  resolveLindoFabEdgeSnap,
  resolveLindoPalette,
  resolveLindoRefreshShouldAnimate,
  shiftLindoIsoDate,
  sliceLindoBottomNavItems,
  toggleLindoAccordionKeys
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

      LindoSharedMotionTicker.subscribeBrandPulse(a);
      expect(LindoSharedMotionTicker.brandPulseSubscriberCount()).assertEqual(1);
      expect(LindoSharedMotionTicker.hasActiveBrandPulseTimer()).assertTrue();
      LindoSharedMotionTicker.unsubscribeBrandPulse(a);
      expect(LindoSharedMotionTicker.hasActiveBrandPulseTimer()).assertFalse();

      expect(LindoMetrics.MOTION_SPINNER_MS).assertEqual(720);
      expect(LindoMetrics.MOTION_REFRESH_SPIN_MS).assertEqual(760);
      expect(LindoMetrics.MOTION_SKELETON_PULSE_MS).assertEqual(900);
      expect(LindoMetrics.MOTION_BRAND_PULSE_MS).assertEqual(1400);
      expect(DEFAULT_LINDO_COMPONENT_DEFAULTS.loadingAnimated).assertTrue();
      expect(DEFAULT_LINDO_COMPONENT_DEFAULTS.pageLoaderVariant).assertEqual('brand');
      expect(DEFAULT_LINDO_COMPONENT_DEFAULTS.brandVariant).assertEqual('auto');
      const patched = mergeLindoComponentDefaults(DEFAULT_LINDO_COMPONENT_DEFAULTS, {
        loadingAnimated: false,
        pageLoaderVariant: 'spinner',
        brandVariant: 'obsidian_gold'
      });
      expect(patched.loadingAnimated).assertFalse();
      expect(patched.pageLoaderVariant).assertEqual('spinner');
      expect(patched.brandVariant).assertEqual('obsidian_gold');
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

    it('wave1_blockers_and_p0_domain_contracts', 0, () => {
      // Blocker #5 (LD-211): functional refresh keeps spinning under reduceMotion by default
      expect(resolveLindoRefreshShouldAnimate(true, true, true, true)).assertTrue();
      expect(resolveLindoRefreshShouldAnimate(true, true, false, true)).assertFalse();
      expect(resolveLindoRefreshShouldAnimate(false, true, true, false)).assertFalse();

      // Blocker #7: 3-tier external link safety enum + legacy risky fallback
      expect(resolveLindoExternalLinkTier('safe', false)).assertEqual('safe');
      expect(resolveLindoExternalLinkTier('external', false)).assertEqual('external');
      expect(resolveLindoExternalLinkTier('external', true)).assertEqual('risky');
      expect(resolveLindoExternalLinkTier('risky', false)).assertEqual('risky');

      // P0-1 ProgressBar, P0-5 BottomNavBar, P0-6 UserIdentityLockup (LD-222)
      expect(clampLindoProgress(-1)).assertEqual(-1);
      expect(clampLindoProgress(1.5)).assertEqual(1);
      expect(formatLindoProgressPercent(0.5)).assertEqual('50%');
      expect(sliceLindoBottomNavItems(['a', 'b', 'c', 'd', 'e', 'f']).length).assertEqual(5);
      expect(normalizeLindoUserHandle('@@Cornfield6789')).assertEqual('@Cornfield6789');

      // §3.2 helpers
      expect(formatLindoBadgeCount(120, 99)).assertEqual('99+');
      expect(shiftLindoIsoDate('2026-12-25', 1)).assertEqual('2026-12-26');
      expect(clampLindoSplitWidth(180, 260, 520)).assertEqual(260);
      expect(clampLindoLightboxIndex(5, 3)).assertEqual(2);
    });

    it('wave2_p1_domain_contracts', 0, () => {
      expect(clampLindoFloor(0, 50)).assertEqual(1);
      expect(computeLindoScrubFloor(100, 200, 101)).assertEqual(51);
      expect(computeLindoPollPercent(1, 4)).assertEqual(25);
      expect(canSubmitLindoPoll(2, 1, 2, false, false)).assertTrue();
      expect(canSubmitLindoPoll(3, 1, 2, false, false)).assertFalse();
      expect(normalizeLindoTagCandidate('#ArkTS')).assertEqual('ArkTS');
      expect(addLindoTag(['rust'], '#RUST', 5).length).assertEqual(1);
      expect(removeLastLindoTag(['a', 'b']).length).assertEqual(1);
      expect(filterLindoTagSuggestions(['Rust', 'ArkTS'], ['rust'], 'a').length).assertEqual(1);
      expect(toggleLindoAccordionKeys(['a'], 'b', false).length).assertEqual(1);
      expect(clampLindoRevisionVersion(9, 4)).assertEqual(4);
      expect(clampLindoTocLevel(5)).assertEqual(4);
    });

    it('wave3_p2_domain_contracts', 0, () => {
      expect(clampLindoFabYRatio(0.05, 0.15, 0.85)).assertEqual(0.15);
      expect(resolveLindoFabEdgeSnap(80, 400, 'right')).assertEqual('left');
      expect(computeLindoPullRefreshOffset(12, 16, 64)).assertEqual(0);
      expect(isLindoPullRefreshArmed(64, 64)).assertTrue();
      expect(isLindoIsoDateValid('2026-12-25')).assertTrue();
      expect(isLindoIsoDateValid('2026-02-30')).assertFalse();
      expect(isLindoDateRangeInverted('2026-12-26', '2026-12-25')).assertTrue();
      expect(canApplyLindoDateRange('2026-12-01', '2026-12-25', '', true)).assertTrue();
      expect(canApplyLindoDateRange('2026-12-01', '2026-12-25', 'transient 429', true)).assertTrue();
      expect(canApplyLindoDateRange('2026-12-26', '2026-12-25', '', true)).assertFalse();
      expect(formatLindoFindMatchCounter('rust', 0, 0)).assertEqual('无匹配');
      expect(formatLindoFindMatchCounter('rust', 2, 5)).assertEqual('2/5');
      expect(clampLindoShortcutColumns(5)).assertEqual(3);
    });
  });
}
