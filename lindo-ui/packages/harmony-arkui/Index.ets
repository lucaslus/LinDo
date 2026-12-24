// @lindo/ui-arkui — Lindo UI Native ArkUI HAR Public Exports (61 Canonical Components + SSOT Tokens & 157 Icons)

// Tokens & SSOT
export {
  LindoBrandThemeKey,
  LindoColorPresetKey,
  LindoBrandThemeSpec,
  LINDO_BRAND_THEMES,
  LINDO_FONT_SCALE_PRESETS,
  LINDO_FONT_SCALE_LABELS,
  LindoTieredFontScales,
  computeLindoTieredFontScales,
  LindoRadiusTokens,
  LINDO_RADIUS_STANDARD,
  LINDO_RADIUS_LIGHTWEIGHT,
  LindoSurfacePalette,
  LindoSemanticPalette,
  LindoPalette,
  findLindoBrandTheme,
  resolveLindoSemanticPalette,
  resolveLindoPalette,
  LindoMetrics
} from './src/main/ets/tokens/LindoTokens';

export {
  LindoCategoryVisualRule,
  LindoTagVisualRule,
  LINDO_DEFAULT_CATEGORY_ICON_NAME,
  LINDO_DEFAULT_CATEGORY_COLOR,
  LINDO_DEFAULT_TAG_ICON_NAME,
  LINDO_RESTRICTED_CATEGORY_KEYWORDS,
  LINDO_CATEGORY_RULES,
  LINDO_TAG_RULES,
  LINDO_SQUARE_AVATAR_USERS,
  LINDO_BLUE_GLOW_USERS,
  LINDO_GOLD_GLOW_GROUPS,
  LINDO_BLUE_GLOW_COLOR,
  LINDO_GOLD_GLOW_COLOR,
  LINDO_HOLOGRAPHIC_TITLES,
  LINDO_HOLOGRAPHIC_GRADIENT_DARK,
  LINDO_HOLOGRAPHIC_GRADIENT_LIGHT,
  LINDO_BADGE_GOLD_COLOR,
  LINDO_BADGE_SILVER_COLOR,
  LINDO_BADGE_BRONZE_COLOR,
  LINDO_BOOST_MAX_LENGTH,
  LINDO_BOOST_MAX_EMOJIS,
  LINDO_BOOST_QUICK_EMOJIS,
  LINDO_BOOST_QUICK_PHRASES
} from './src/main/ets/tokens/LindoCommunityTokens';

export {
  LindoSurfaceOverrides,
  LindoBrandAccentOverrides,
  LindoSemanticOverrides,
  LindoRadiusOverrides,
  LindoThemeExtensionEntry,
  LindoThemePack,
  LINDO_BUILTIN_THEME_PACKS,
  applyLindoThemePack
} from './src/main/ets/tokens/LindoThemePacks';

export {
  LindoIconPathSpec,
  LindoIconVectorSpec,
  LINDO_ICON_NAMES,
  getLindoBuiltinIconSpec
} from './src/main/ets/tokens/LindoIcons';

// L0 — Foundations & Extensibility
export {
  LindoComponentDefaults,
  DEFAULT_LINDO_COMPONENT_DEFAULTS,
  LindoComponentDefaultsPatch,
  mergeLindoComponentDefaults,
  LindoThemePackRegistry,
  LindoSharedMotionTicker,
  LindoIconRegistry,
  LindoCommunityRegistry,
  LindoCategoryVisual,
  resolveLindoCategoryVisual,
  LindoTagVisual,
  resolveLindoTagVisual,
  LindoAvatarGlowKind,
  isLindoSquareAvatarUser,
  resolveLindoAvatarGlow,
  resolveLindoAvatarGlowColor,
  isLindoHolographicTitle,
  LindoBadgeTier,
  resolveLindoBadgeTierFromId,
  resolveLindoBadgeTierLabel,
  resolveLindoBadgeTierColor,
  lindoHexLuminance,
  LindoBoostStats,
  computeLindoBoostStats,
  LindoTopicLinkMatch,
  detectLindoTopicLink
} from './src/main/ets/foundations/LindoExtensibility';

export {
  LINDO_THEME_PROVIDE_KEY,
  LINDO_THEME_TRANSITION_MS,
  LindoRadiusSlot,
  LindoThemeState,
  createLindoThemeState,
  lindoReadingFp,
  lindoMetaFp,
  lindoChromeFp,
  lindoRadiusVp,
  lindoWithAlpha,
  runLindoThemeTransition,
  LindoThemeProvider
} from './src/main/ets/foundations/LindoTheme';

export {
  LindoIcon,
  LindoBrandVariant,
  LindoBrandMark,
  LindoDividerOrientation,
  LindoDivider
} from './src/main/ets/foundations/LindoFoundations';

// L1 — Primitives
export {
  LindoButtonVariant,
  LindoButtonSize,
  LindoButton,
  LindoIconButtonTone,
  LindoIconButton
} from './src/main/ets/primitives/LindoButton';

export {
  LindoBadgeKind,
  LindoBadgeTone,
  LindoBadge,
  LindoChip
} from './src/main/ets/primitives/LindoBadge';

export {
  LindoAvatarShape,
  LindoAvatarRing,
  LindoAvatarGlowOverride,
  LindoAvatarFlair,
  LindoAvatarSizes,
  LindoAvatar
} from './src/main/ets/primitives/LindoAvatar';

export {
  LindoSpinner,
  LindoSkeleton,
  LindoKbd
} from './src/main/ets/primitives/LindoFeedbackPrimitives';

export {
  LindoCategoryBadge,
  LindoTagChip,
  LindoUserTitleTag,
  LindoGrantedBadgeVariant,
  LindoGrantedBadge,
  LindoRefreshButton,
  LindoCopyActionVariant,
  LindoCopyAction
} from './src/main/ets/primitives/LindoCommunityPrimitives';

// L2 — Forms
export {
  LindoInput,
  LindoSearchInput,
  LindoTextArea
} from './src/main/ets/forms/LindoInput';

export {
  LindoSwitch,
  LindoCheckbox
} from './src/main/ets/forms/LindoToggle';

export {
  LindoSegmentOption,
  LindoSegmentedControl,
  LindoRadioIndicator,
  LindoRadioOption,
  LindoRadioGroup,
  LindoDiscreteStep,
  LindoDiscreteSlider,
  LindoThemeSwatchPicker
} from './src/main/ets/forms/LindoChoiceControls';

export {
  LindoSelectOption,
  LindoSelect,
  LindoDatePreset,
  LindoDatePicker
} from './src/main/ets/forms/LindoPickers';

// L3 — Layout & Lists
export {
  LindoListRow,
  LindoSectionHeaderSize,
  LindoSectionHeader
} from './src/main/ets/layout/LindoListRow';

export {
  LindoExpandableSettingRow,
  LindoSwitchSettingRow
} from './src/main/ets/layout/LindoSettingsRows';

export {
  LindoTabItem,
  LindoTabs,
  LindoSplitPane,
  LindoFloatingGlassBar
} from './src/main/ets/layout/LindoNavigation';

export {
  LindoPageTopBar,
  LindoSettingActionRow,
  LindoMetricLayout,
  LindoMetricItem,
  LindoMetricStrip,
  LindoReorderableItem,
  LindoReorderableList,
  LindoAppIconTile
} from './src/main/ets/layout/LindoPageChrome';

// L4 — Overlays & Feedback
export {
  LindoModalSize,
  LindoModalShell,
  LindoConfirmDialog
} from './src/main/ets/overlays/LindoModalShell';

export {
  LindoBottomSheet
} from './src/main/ets/overlays/LindoBottomSheet';

export {
  LindoMenuItem,
  LindoPopoverMenu,
  LindoTooltip
} from './src/main/ets/overlays/LindoPopoverMenu';

export {
  LindoStatusKind,
  LindoStatusVariant,
  LindoStatusBanner,
  LindoEmptyState,
  LindoToastTone,
  LindoToastItem,
  LindoToastHost,
  LindoOverlayStack
} from './src/main/ets/overlays/LindoStatusFeedback';

export {
  LindoLoadFooterState,
  LindoLoadStateFooter,
  LindoLoadFailure,
  LindoExternalLinkDialog
} from './src/main/ets/overlays/LindoLoadAndSafety';

// L5 — Community Patterns
export {
  LindoSearchScope,
  LindoSearchSort,
  LindoSearchResultItem,
  LindoCommandSearch
} from './src/main/ets/patterns/LindoCommandSearch';

export {
  LindoRankingItem,
  LindoRankingList
} from './src/main/ets/patterns/LindoRankingList';

export {
  LindoContentBlockKind,
  LindoContentBlock,
  LindoSelectionQuoteBar
} from './src/main/ets/patterns/LindoContentBlock';

export {
  LindoFloorReaction,
  LindoFloorActionBar,
  LindoTopicRow,
  LindoImageLightbox
} from './src/main/ets/patterns/LindoCommunityReading';

export {
  LindoBoostItem,
  LindoBoostPill,
  LindoBoostStrip,
  LindoBoostComposer
} from './src/main/ets/patterns/LindoBoost';
