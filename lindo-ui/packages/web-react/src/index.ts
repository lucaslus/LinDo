// Tokens, Theme Packs, Community Rules & Icons
export * from "./tokens/tokens";
export * from "./tokens/themePacks";
export * from "./tokens/community";
export * from "./tokens/icons";
export { cn, isImeComposing } from "./utils/cn";

// L0 · Foundations & Extensibility Engine
export {
  registerLindoThemePack,
  unregisterLindoThemePack,
  getLindoThemePack,
  listLindoThemePacks,
  registerLindoIcons,
  unregisterLindoIcon,
  getRegisteredLindoIcon,
  applyLindoThemeOverrides,
  runLindoThemeTransition,
  type LindoAnyIconName,
  type LindoThemeTransitionMode,
  type LindoThemeTransitionOptions,
  type LindoComponentDefaults,
  type LindoThemeOverrideResult,
} from "./foundations/LindoExtensibility";
export {
  LindoThemeProvider,
  useLindoTheme,
  useLindoCustomIcons,
  useLindoThemeTransition,
  type LindoThemeContextValue,
  type LindoThemeProviderProps,
} from "./foundations/LindoThemeProvider";
export {
  LindoErrorBoundary,
  type LindoErrorBoundaryProps,
} from "./foundations/LindoErrorBoundary";
export { LindoIcon, type LindoIconProps } from "./foundations/LindoIcon";
export { LindoIconSvg, type LindoIconSvgProps } from "./foundations/LindoIconSvg";
export {
  LindoBrandMark,
  type LindoBrandMarkProps,
  type LindoBrandVariant,
} from "./foundations/LindoBrandMark";
export { LindoDivider, type LindoDividerProps } from "./foundations/LindoDivider";

// L1 · Primitives & Community Identity Primitives
export {
  LindoButtonBase,
  LindoIconSvgButton,
  type LindoButtonBaseProps,
  type LindoIconSvgButtonProps,
} from "./primitives/LindoButtonCore";
export {
  LindoButton,
  LindoIconButton,
  type LindoButtonProps,
  type LindoButtonSize,
  type LindoButtonVariant,
  type LindoIconButtonProps,
} from "./primitives/LindoButton";
export {
  LindoBadge,
  LindoChip,
  type LindoBadgeKind,
  type LindoBadgeProps,
  type LindoBadgeTone,
  type LindoChipProps,
} from "./primitives/LindoBadge";
export {
  LindoAvatar,
  type LindoAvatarFlair,
  type LindoAvatarProps,
  type LindoAvatarSize,
} from "./primitives/LindoAvatar";
export {
  LindoSpinner,
  LindoSkeleton,
  LindoKbd,
  type LindoSpinnerProps,
  type LindoSkeletonProps,
  type LindoKbdProps,
} from "./primitives/LindoFeedbackPrimitives";
export {
  LindoCategoryBadge,
  LindoTagChip,
  LindoUserTitleTag,
  LindoGrantedBadge,
  LindoRefreshButton,
  LindoCopyAction,
  type LindoCategoryBadgeProps,
  type LindoTagChipProps,
  type LindoUserTitleTagProps,
  type LindoGrantedBadgeProps,
  type LindoRefreshButtonProps,
  type LindoCopyActionProps,
} from "./primitives/LindoCommunityPrimitives";

// L2 · Forms & Pickers
export {
  LindoInput,
  LindoSearchInput,
  LindoTextArea,
  type LindoInputProps,
  type LindoSearchInputProps,
  type LindoTextAreaProps,
} from "./forms/LindoInput";
export {
  LindoSwitch,
  LindoCheckbox,
  type LindoSwitchProps,
  type LindoCheckboxProps,
} from "./forms/LindoToggle";
export {
  LindoSegmentedControl,
  LindoRadioGroup,
  LindoDiscreteSlider,
  LindoThemeSwatchPicker,
  type LindoBrandThemeEntry,
  type LindoSegmentOption,
  type LindoSegmentedControlProps,
  type LindoRadioOption,
  type LindoRadioGroupProps,
  type LindoDiscreteStep,
  type LindoDiscreteSliderProps,
  type LindoThemeSwatchPickerProps,
} from "./forms/LindoChoiceControls";
export {
  LindoSelect,
  LindoDatePicker,
  type LindoSelectOption,
  type LindoSelectProps,
  type LindoDatePreset,
  type LindoDatePickerProps,
} from "./forms/LindoPickers";

// L3 · Layout, Lists, Page Chrome & Settings
export {
  LindoListRow,
  LindoSectionHeader,
  type LindoListRowProps,
  type LindoSectionHeaderProps,
} from "./layout/LindoListRow";
export {
  LindoExpandableSettingRow,
  LindoSwitchSettingRow,
  type LindoExpandableSettingRowProps,
  type LindoSwitchSettingRowProps,
} from "./layout/LindoSettingsRows";
export {
  LindoTabs,
  LindoSplitPane,
  LindoFloatingGlassBar,
  type LindoTabItem,
  type LindoTabsProps,
  type LindoSplitPaneProps,
  type LindoFloatingGlassBarProps,
} from "./layout/LindoNavigation";
export {
  LindoPageTopBar,
  LindoSettingActionRow,
  LindoMetricStrip,
  LindoReorderableList,
  LindoAppIconTile,
  type LindoPageTopBarProps,
  type LindoSettingActionRowProps,
  type LindoMetricItem,
  type LindoMetricStripProps,
  type LindoReorderableItem,
  type LindoReorderableListProps,
  type LindoAppIconTileProps,
} from "./layout/LindoPageChrome";

// L4 · Overlays, Load States & Safety Feedback
export {
  LindoModalShell,
  LindoConfirmDialog,
  type LindoModalSize,
  type LindoModalShellProps,
  type LindoConfirmDialogProps,
} from "./overlays/LindoModalShell";
export {
  LindoBottomSheet,
  type LindoBottomSheetProps,
} from "./overlays/LindoBottomSheet";
export {
  LindoPopoverMenu,
  LindoTooltip,
  type LindoMenuItem,
  type LindoPopoverMenuProps,
  type LindoTooltipProps,
} from "./overlays/LindoPopoverMenu";
export {
  LindoStatusBanner,
  LindoEmptyState,
  LindoToastHost,
  LindoBottomOverlayStack,
  type LindoStatusKind,
  type LindoStatusVariant,
  type LindoStatusBannerProps,
  type LindoEmptyStateProps,
  type LindoToastItem,
  type LindoToastHostProps,
  type LindoBottomOverlaySlot,
  type LindoBottomOverlayStackProps,
} from "./overlays/LindoStatusFeedback";
export {
  LindoLoadStateFooter,
  LindoLoadFailure,
  LindoExternalLinkDialog,
  type LindoLoadFooterState,
  type LindoLoadStateFooterProps,
  type LindoLoadFailureProps,
  type LindoExternalLinkDialogProps,
} from "./overlays/LindoLoadAndSafety";

// L5 · Lindo Community Reading Patterns
export {
  LindoCommandSearch,
  type LindoSearchScope,
  type LindoSearchSort,
  type LindoSearchResultItem,
  type LindoCommandSearchProps,
} from "./patterns/LindoCommandSearch";
export {
  LindoRankingList,
  type LindoRankingItem,
  type LindoRankingListProps,
} from "./patterns/LindoRankingList";
export {
  LindoContentBlock,
  LindoSelectionQuoteBar,
  type LindoContentBlockKind,
  type LindoContentBlockProps,
  type LindoSelectionQuoteBarProps,
} from "./patterns/LindoContentBlock";
export {
  LindoFloorActionBar,
  LindoTopicRow,
  LindoImageLightbox,
  type LindoFloorReaction,
  type LindoFloorActionBarProps,
  type LindoTopicRowProps,
  type LindoImageLightboxProps,
} from "./patterns/LindoCommunityReading";
export {
  LindoBoostPill,
  LindoBoostStrip,
  LindoBoostComposer,
  type LindoBoostItem,
  type LindoBoostPillProps,
  type LindoBoostStripProps,
  type LindoBoostComposerProps,
} from "./patterns/LindoBoost";

// Clean unprefixed aliases for ergonomic Web/React imports
export {
  LindoButton as Button,
  LindoIconButton as IconButton,
} from "./primitives/LindoButton";
export {
  LindoBadge as Badge,
  LindoChip as Chip,
} from "./primitives/LindoBadge";
export { LindoAvatar as Avatar } from "./primitives/LindoAvatar";
export {
  LindoCategoryBadge as CategoryBadge,
  LindoTagChip as TagChip,
  LindoUserTitleTag as UserTitleTag,
  LindoGrantedBadge as GrantedBadge,
  LindoRefreshButton as RefreshButton,
  LindoCopyAction as CopyAction,
} from "./primitives/LindoCommunityPrimitives";
export {
  LindoInput as Input,
  LindoSearchInput as SearchInput,
  LindoTextArea as TextArea,
} from "./forms/LindoInput";
export {
  LindoSwitch as Switch,
  LindoCheckbox as Checkbox,
} from "./forms/LindoToggle";
export {
  LindoSegmentedControl as SegmentedControl,
  LindoRadioGroup as RadioGroup,
  LindoDiscreteSlider as DiscreteSlider,
  LindoThemeSwatchPicker as ThemeSwatchPicker,
} from "./forms/LindoChoiceControls";
export {
  LindoSelect as Select,
  LindoDatePicker as DatePicker,
} from "./forms/LindoPickers";
export {
  LindoListRow as ListRow,
  LindoSectionHeader as SectionHeader,
} from "./layout/LindoListRow";
export {
  LindoExpandableSettingRow as ExpandableSettingRow,
  LindoSwitchSettingRow as SwitchSettingRow,
} from "./layout/LindoSettingsRows";
export {
  LindoPageTopBar as PageTopBar,
  LindoSettingActionRow as SettingActionRow,
  LindoMetricStrip as MetricStrip,
  LindoReorderableList as ReorderableList,
  LindoAppIconTile as AppIconTile,
} from "./layout/LindoPageChrome";
export {
  LindoModalShell as ModalShell,
  LindoConfirmDialog as ConfirmDialog,
} from "./overlays/LindoModalShell";
export { LindoBottomSheet as BottomSheet } from "./overlays/LindoBottomSheet";
export {
  LindoPopoverMenu as PopoverMenu,
  LindoTooltip as Tooltip,
} from "./overlays/LindoPopoverMenu";
export {
  LindoStatusBanner as StatusBanner,
  LindoEmptyState as EmptyState,
  LindoToastHost as ToastHost,
} from "./overlays/LindoStatusFeedback";
export {
  LindoLoadStateFooter as LoadStateFooter,
  LindoLoadFailure as LoadFailure,
  LindoExternalLinkDialog as ExternalLinkDialog,
} from "./overlays/LindoLoadAndSafety";
export {
  LindoBoostPill as BoostPill,
  LindoBoostStrip as BoostStrip,
  LindoBoostComposer as BoostComposer,
} from "./patterns/LindoBoost";
