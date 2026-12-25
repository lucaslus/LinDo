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
  supportsLindoViewTransition,
  runLindoThemeTransition,
  parseLindoPageLoaderStyle,
  type LindoAnyIconName,
  type LindoThemeTransitionMode,
  type LindoThemeTransitionOptions,
  type LindoPageLoaderVariant,
  type LindoPageLoaderStyle,
  type LindoResolvedPageLoaderStyle,
  type LindoPageLoaderRenderContext,
  type LindoLoadingDefaults,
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
  LindoProgressBar,
  type LindoProgressTone,
  type LindoProgressBarProps,
} from "./primitives/LindoProgressBar";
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
  type LindoDatePickerMode,
  type LindoDatePickerProps,
} from "./forms/LindoPickers";
export {
  LindoFormatToolbar,
  type LindoFormatToolbarLayout,
  type LindoFormatAction,
  type LindoFormatToolbarProps,
} from "./forms/LindoFormatToolbar";
export {
  LindoEmojiPicker,
  type LindoEmojiItem,
  type LindoEmojiGroup,
  type LindoEmojiPickerProps,
} from "./forms/LindoEmojiPicker";
export {
  LindoChatComposerBar,
  type LindoChatComposerBarProps,
} from "./forms/LindoChatComposerBar";
export {
  LindoTagMultiInput,
  type LindoTagMultiInputProps,
} from "./forms/LindoTagMultiInput";
export {
  LindoSuggestionStrip,
  type LindoSuggestionKind,
  type LindoSuggestionPresentation,
  type LindoSuggestionItem,
  type LindoSuggestionStripProps,
} from "./forms/LindoSuggestionStrip";
export {
  LindoDateRangeBar,
  type LindoDateRangePreset,
  type LindoDateRangeBarProps,
} from "./forms/LindoDateRangeBar";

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
  LindoFullScreenPage,
  type LindoFullScreenPageProps,
} from "./layout/LindoFullScreenPage";
export {
  LindoBottomNavBar,
  type LindoBottomNavItem,
  type LindoBottomNavCenterAction,
  type LindoBottomNavBarProps,
} from "./layout/LindoBottomNavBar";
export {
  LindoOpenTabsBar,
  type LindoOpenTabItem,
  type LindoOpenTabsBarProps,
} from "./layout/LindoOpenTabsBar";
export {
  LindoDataTable,
  type LindoTableAlign,
  type LindoTableColumn,
  type LindoTableRow,
  type LindoDataTableProps,
} from "./layout/LindoDataTable";
export {
  LindoAccordion,
  type LindoAccordionItem,
  type LindoAccordionProps,
} from "./layout/LindoAccordion";
export {
  LindoSideRail,
  type LindoSideRailLayout,
  type LindoSideRailItem,
  type LindoSideRailPrimaryAction,
  type LindoSideRailProps,
} from "./layout/LindoSideRail";
export {
  LindoPullRefreshContainer,
  type LindoPullRefreshContainerProps,
} from "./layout/LindoPullRefreshContainer";
export {
  LindoQuickEntryTile,
  type LindoQuickEntryTileProps,
} from "./layout/LindoQuickEntryTile";
export {
  LindoPageTopBar,
  LindoSettingActionRow,
  LindoMetricStrip,
  LindoReorderableList,
  LindoAppIconTile,
  type LindoPageTopBarProps,
  type LindoSettingActionRowProps,
  type LindoMetricItem,
  type LindoMetricStripLayout,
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
  type LindoAnchorPoint,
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
  type LindoToastPosition,
  type LindoToastHostProps,
  type LindoBottomOverlaySlot,
  type LindoBottomOverlayStackProps,
} from "./overlays/LindoStatusFeedback";
export {
  LindoLoadStateFooter,
  LindoLoadFailure,
  LindoExternalLinkDialog,
  LindoPageLoader,
  type LindoLoadFooterState,
  type LindoLoadStateFooterProps,
  type LindoLoadFailureVariant,
  type LindoLoadFailureProps,
  type LindoExternalLinkTier,
  type LindoExternalLinkDialogProps,
  type LindoPageLoaderProps,
} from "./overlays/LindoLoadAndSafety";
export {
  LindoUploadStatusBar,
  type LindoUploadStatus,
  type LindoUploadStatusBarProps,
} from "./overlays/LindoUploadStatusBar";
export {
  LindoNewItemsPill,
  type LindoNewItemsDirection,
  type LindoNewItemsTone,
  type LindoNewItemsPillProps,
} from "./overlays/LindoNewItemsPill";
export {
  LindoInTopicFindBar,
  type LindoInTopicFindBarProps,
} from "./overlays/LindoInTopicFindBar";
export {
  LindoFloatingEdgeFab,
  type LindoFabEdge,
  type LindoFloatingEdgeFabProps,
} from "./overlays/LindoFloatingEdgeFab";
export {
  LindoEarlierRepliesDivider,
  type LindoEarlierRepliesState,
  type LindoEarlierRepliesDividerProps,
} from "./overlays/LindoEarlierRepliesDivider";
export {
  LindoActionSheet,
  type LindoActionSheetItem,
  type LindoActionSheetProps,
} from "./overlays/LindoActionSheet";
export {
  LindoInlineConfirmBar,
  type LindoInlineConfirmBarProps,
} from "./overlays/LindoInlineConfirmBar";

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
  type LindoCalloutTone,
  type LindoContentBlockProps,
  type LindoSelectionQuoteBarProps,
} from "./patterns/LindoContentBlock";
export {
  LindoFloorActionBar,
  LindoTopicRow,
  LindoImageLightbox,
  type LindoFloorReaction,
  type LindoFloorActionBarSize,
  type LindoFloorActionBarProps,
  type LindoTopicWatchingLevel,
  type LindoTopicRowProps,
  type LindoLightboxImage,
  type LindoImageLightboxProps,
} from "./patterns/LindoCommunityReading";
export {
  LindoUserIdentityLockup,
  type LindoUserLockupVariant,
  type LindoUserIdentityLockupProps,
} from "./patterns/LindoUserIdentityLockup";
export {
  LindoBoostPill,
  LindoBoostStrip,
  LindoBoostComposer,
  type LindoBoostItem,
  type LindoBoostPillProps,
  type LindoBoostStripProps,
  type LindoBoostComposerProps,
} from "./patterns/LindoBoost";
export {
  LindoFloorScrubberRail,
  type LindoFloorScrubberVariant,
  type LindoFloorScrubberRailProps,
} from "./patterns/LindoFloorScrubberRail";
export {
  LindoPollCard,
  type LindoPollOption,
  type LindoPollCardProps,
} from "./patterns/LindoPollCard";
export {
  LindoInlineQuoteCard,
  type LindoInlineQuoteCardProps,
} from "./patterns/LindoInlineQuoteCard";
export {
  LindoChatBubble,
  type LindoChatReplyPreview,
  type LindoChatMessageStatus,
  type LindoChatBubbleProps,
} from "./patterns/LindoChatBubble";
export {
  LindoTypographyPanel,
  type LindoReaderFontFamily,
  type LindoReaderWidth,
  type LindoReaderPaperTheme,
  type LindoTypographyPanelProps,
} from "./patterns/LindoTypographyPanel";
export {
  LindoTocPanel,
  type LindoTocHeading,
  type LindoTocPanelProps,
} from "./patterns/LindoTocPanel";
export {
  LindoRevisionDiffView,
  type LindoDiffSegmentKind,
  type LindoDiffSegment,
  type LindoRevisionDiffViewProps,
} from "./patterns/LindoRevisionDiffView";
export {
  LindoPostHeaderLine,
  type LindoPostHeaderLineProps,
} from "./patterns/LindoPostHeaderLine";
export {
  LindoPinnedTopicsBar,
  type LindoPinnedTopicItem,
  type LindoPinnedTopicsBarProps,
} from "./patterns/LindoPinnedTopicsBar";
export {
  LindoTopicMapStrip,
  type LindoTopicParticipant,
  type LindoTopicPopularLink,
  type LindoTopicMapStripProps,
} from "./patterns/LindoTopicMapStrip";
export {
  LindoReactionPicker,
  type LindoReactionOption,
  type LindoReactionPickerProps,
} from "./patterns/LindoReactionPicker";
export {
  LindoFileAttachmentCard,
  type LindoAttachmentKind,
  type LindoAttachmentState,
  type LindoFileAttachmentCardProps,
} from "./patterns/LindoFileAttachmentCard";
export {
  LindoActivityRow,
  type LindoActivityRowProps,
} from "./patterns/LindoActivityRow";
export {
  LindoShortcutGuide,
  type LindoShortcutEntry,
  type LindoShortcutGroup,
  type LindoShortcutGuideProps,
} from "./patterns/LindoShortcutGuide";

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
export { LindoProgressBar as ProgressBar } from "./primitives/LindoProgressBar";
export { LindoFormatToolbar as FormatToolbar } from "./forms/LindoFormatToolbar";
export { LindoFullScreenPage as FullScreenPage } from "./layout/LindoFullScreenPage";
export { LindoBottomNavBar as BottomNavBar } from "./layout/LindoBottomNavBar";
export { LindoUploadStatusBar as UploadStatusBar } from "./overlays/LindoUploadStatusBar";
export { LindoUserIdentityLockup as UserIdentityLockup } from "./patterns/LindoUserIdentityLockup";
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
  LindoPageLoader as PageLoader,
} from "./overlays/LindoLoadAndSafety";
export {
  LindoBoostPill as BoostPill,
  LindoBoostStrip as BoostStrip,
  LindoBoostComposer as BoostComposer,
} from "./patterns/LindoBoost";
export { LindoFloorScrubberRail as FloorScrubberRail } from "./patterns/LindoFloorScrubberRail";
export { LindoOpenTabsBar as OpenTabsBar } from "./layout/LindoOpenTabsBar";
export { LindoPollCard as PollCard } from "./patterns/LindoPollCard";
export { LindoEmojiPicker as EmojiPicker } from "./forms/LindoEmojiPicker";
export { LindoInlineQuoteCard as InlineQuoteCard } from "./patterns/LindoInlineQuoteCard";
export { LindoChatBubble as ChatBubble } from "./patterns/LindoChatBubble";
export { LindoChatComposerBar as ChatComposerBar } from "./forms/LindoChatComposerBar";
export { LindoNewItemsPill as NewItemsPill } from "./overlays/LindoNewItemsPill";
export { LindoTagMultiInput as TagMultiInput } from "./forms/LindoTagMultiInput";
export { LindoTypographyPanel as TypographyPanel } from "./patterns/LindoTypographyPanel";
export { LindoTocPanel as TocPanel } from "./patterns/LindoTocPanel";
export { LindoRevisionDiffView as RevisionDiffView } from "./patterns/LindoRevisionDiffView";
export { LindoSuggestionStrip as SuggestionStrip } from "./forms/LindoSuggestionStrip";
export { LindoDataTable as DataTable } from "./layout/LindoDataTable";
export { LindoAccordion as Accordion } from "./layout/LindoAccordion";
export { LindoPostHeaderLine as PostHeaderLine } from "./patterns/LindoPostHeaderLine";
export { LindoInTopicFindBar as InTopicFindBar } from "./overlays/LindoInTopicFindBar";
export { LindoSideRail as SideRail } from "./layout/LindoSideRail";
export { LindoFloatingEdgeFab as FloatingEdgeFab } from "./overlays/LindoFloatingEdgeFab";
export { LindoPinnedTopicsBar as PinnedTopicsBar } from "./patterns/LindoPinnedTopicsBar";
export { LindoEarlierRepliesDivider as EarlierRepliesDivider } from "./overlays/LindoEarlierRepliesDivider";
export { LindoPullRefreshContainer as PullRefreshContainer } from "./layout/LindoPullRefreshContainer";
export { LindoDateRangeBar as DateRangeBar } from "./forms/LindoDateRangeBar";
export { LindoTopicMapStrip as TopicMapStrip } from "./patterns/LindoTopicMapStrip";
export { LindoActionSheet as ActionSheet } from "./overlays/LindoActionSheet";
export { LindoReactionPicker as ReactionPicker } from "./patterns/LindoReactionPicker";
export { LindoFileAttachmentCard as FileAttachmentCard } from "./patterns/LindoFileAttachmentCard";
export { LindoInlineConfirmBar as InlineConfirmBar } from "./overlays/LindoInlineConfirmBar";
export { LindoActivityRow as ActivityRow } from "./patterns/LindoActivityRow";
export { LindoQuickEntryTile as QuickEntryTile } from "./layout/LindoQuickEntryTile";
export { LindoShortcutGuide as ShortcutGuide } from "./patterns/LindoShortcutGuide";
