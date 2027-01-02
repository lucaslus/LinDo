// @contract
// Owned state:    ArkUI page navigation, active tab/topic/sheet state, bootstrap orchestration
// Inputs/Events:  EntryAbility AppStorage keys, DiscourseClient, ArkWebApiBridge
// Forbidden:      bypassing HarmonyLindoWebViewHost exclusive flow lease
// Log tag:        [harmony.index]
// Targeted test:  node scripts/test-harmony-static-gates.mjs

import { KeyCode } from '@kit.InputKit';
import { common, Want } from '@kit.AbilityKit';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { detectBarcode, scanBarcode, scanCore } from '@kit.ScanKit';
import { ChatPanelOverlay } from '../components/ChatPanelOverlay';
import { CommunityDirectoryMode, CommunityDirectoryOverlay } from '../components/CommunityDirectoryOverlay';
import { ComposerMode, ComposerOverlay } from '../components/ComposerOverlay';
import { FloatingBottomNav } from '../components/FloatingBottomNav';
import { GlobalSearchOverlay } from '../components/GlobalSearchOverlay';
import { HiddenApiWebHost } from '../components/HiddenApiWebHost';
import { ImageLightboxOverlay } from '../components/ImageLightboxOverlay';
import { LinDoIcon } from '../components/LinDoIcon';
import { PublicUserCardOverlay } from '../components/PublicUserCardOverlay';
import { WebModalOverlay } from '../components/WebModalOverlay';
import { BrowserOAuthPayload, BrowserOAuthRequest, QrLoginCodec, QrParseResult } from '../core/auth/QrLoginCodec';
import { LinDoCopy } from '../core/copy/LinDoCopy';
import { DiagnosticLogger } from '../core/diagnostics/DiagnosticLogger';
import { HarmonyDeepLinkPolicy, MiniAppLibrary } from '../core/links/DeepLinkPolicy';
import { FeatureLinks, NativeFeature } from '../core/links/FeatureLinks';
import {
  asArray,
  asRecord,
  CategoryMeta,
  countEffectivePendingTopics,
  CurrentUserProfile,
  EcosystemPortal,
  evaluatePendingFeedPoll,
  FeedSortKey,
  LatestFeedSubFilter,
  GrantedBadgeItem,
  MainTabKey,
  NotificationFilterKey,
  NotificationItem,
  PendingFeedApplyDecision,
  PendingFeedSnapshot,
  PostItem,
  PrivateMessageBoxKey,
  readBool,
  readNum,
  readStr,
  resolvePendingFeedApply,
  STALE_PENDING_SNAPSHOT_MS,
  TopicDetail,
  TopicSummary,
  TopPeriodKey
} from '../core/model/LinuxDoModels';
import { ArkWebApiBridge } from '../core/network/ArkWebApiBridge';
import { ApiResult, DiscourseClient, FeedPageResult, NotificationPageResult } from '../core/network/DiscourseClient';
import { ChatRuntimeStore, messageBadgeTotal } from '../core/network/DirectChatUnread';
import { APP_STORAGE_ECH_READY, EchGatewayBridge } from '../core/network/EchGatewayBridge';
import { EchImageCache } from '../core/network/EchImageCache';
import {
  APP_STORAGE_BRIDGE_MASK_DARK,
  APP_STORAGE_BRIDGE_MODAL_VISIBLE,
  CoreVerifiedEventMeta,
  HarmonyLindoWebViewHost,
} from '../core/network/HarmonyLindoWebViewHost';
import { LindoDiscourseClient } from '../core/network/LindoDiscourseClient';
import { NetworkPolicyEngine } from '../core/network/NetworkPolicyEngine';
import { RichImageItem } from '../core/render/DiscourseRichParser';
import {
  LocalDraftEntry,
  PendingBrowserOAuth,
  ReadHistoryEntry,
  SavedAccountEntry,
  SessionStore,
  StoredPreferencesSnapshot
} from '../core/storage/SessionStore';
import {
  ExternalUrlAssessment,
  ExternalUrlSafetyTier,
  ForumSpecialEmbedSpec,
  LinuxDoInternalRoute,
  LinuxDoSiteRules
} from '../core/site/LinuxDoSiteRules';
import {
  TopicLastViewedFloorStore,
  TopicOpenFloorResolution
} from '../core/site/TopicLastViewedFloorStore';
import { PinnedTopicEntry, PinnedTopicsStore } from '../core/site/PinnedTopicsStore';
import {
  AppearanceMode,
  FOCUS_SCROLL_AUTO_HIDE_KEY,
  HEAVY_EFFECTS_ENABLED_KEY,
  HIDE_AVATARS_ENABLED_KEY,
  LIGHTWEIGHT_STYLE_KEY,
  BrandThemeKey,
  ColorSchemePreset,
  buildLinDoPalette,
  FONT_SCALE_PRESETS,
  LinDoPalette,
  withHexAlpha
} from '../core/theme/LinDoPalette';
import { AppAnnouncementInfo, AppUpdateManager, UpdateCheckInfo } from '../core/update/AppUpdateManager';
import { AppAnnouncementModalDialog } from '../ui/AppAnnouncementControls';
import { CustomTopRangeConfig } from '../ui/CustomTopRangeBar';
import { HarmonyLocalNotificationBridge, HarmonyMessagesRouteTab } from '../core/notify/HarmonyLocalNotificationBridge';
import { HarmonyMessageBusClient, HarmonyPushedNotificationMeta } from '../core/network/HarmonyMessageBusClient';
import { TopicTimingsQueue } from './topic/TopicTimingsQueue';
import EntryAbility, {
  APP_STORAGE_APP_IN_FOREGROUND,
  APP_STORAGE_BOTTOM_AVOID_VP,
  APP_STORAGE_FOLD_STATUS,
  APP_STORAGE_KEYBOARD_HEIGHT_VP,
  APP_STORAGE_LEFT_AVOID_VP,
  APP_STORAGE_PENDING_DEEP_LINK,
  APP_STORAGE_PENDING_OPEN_MESSAGES_TAB,
  APP_STORAGE_RIGHT_AVOID_VP,
  APP_STORAGE_SYSTEM_DARK,
  APP_STORAGE_TOP_AVOID_VP,
  APP_STORAGE_WINDOW_HEIGHT_VP,
  APP_STORAGE_WINDOW_WIDTH_VP
} from '../entryability/EntryAbility';
import {
  APP_STORAGE_MEDIA_RECOVERY_EPOCH,
  BackNavigationBridge,
  CENTERED_READER_MAX_WIDTH_VP,
  computeSplitPaneLeftWidthVp,
  computeUpdatedSplitFractionAfterDrag,
  DEFAULT_MOBILE_SPLIT_FRACTION,
  floatingDockClearanceVp,
  ReaderDwellReadTracker,
  shouldUseWideSplitLayout,
  WIDE_LANDSCAPE_MIN_WIDTH_VP,
  WebModalMode,
  COLLAPSED_FEED_MAX_WIDTH_VP
} from '../ui/layout/LayoutMetrics';
import { AccountSettingsContent } from '../ui/AccountSettingsContent';
import {
  cacheOpenTopicView,
  DiscoverSectionKey,
  findOpenTopicTab,
  getOpenTopicScrollState,
  NavigationItemKey,
  OpenTopicScrollState,
  OpenTopicTabEntry,
  parseDiscoverSectionOrder,
  parseNavOrder,
  removeOpenTopicTab,
  saveOpenTopicState,
  TopicBackStackEntry,
  TopicReaderBackStack,
  upsertOpenTopicTab
} from '../ui/CommunityCustomization';
import {
  AppIconArtworkKey,
  AppIconBgKey,
  LinDoAppIconPage,
  normalizeAppIconArtwork,
  normalizeAppIconBg,
  reconcilePendingDesktopIconReset
} from '../ui/LinDoAppIcon';
import { LindoAppUpdateDialog, LindoAppUpdateNotice } from '../ui/LindoAppUpdateDialog';
import { PinnedTopicsSheet } from '../ui/PinnedTopicsDrawer';
import { QrLoginSheet, QrOverlayMode } from '../ui/QrLoginSheet';
import {
  LinDoBottomToastPill,
  ReadingSyncVerifyFloatingPill,
  SessionExpiredBannerPill,
  VerifyAttentionFloatingPill
} from '../ui/SessionNoticeOverlays';
import { LinDoFloatingRefreshButton } from '../ui/FloatingRefreshButton';
import { ExternalLinkSafetyDialog } from '../ui/Wave2RichMediaViews';
import { DiscoverTabView } from './DiscoverTabView';
import { FeedTabView } from './FeedTabView';
import { MessagesTabView, MessagesViewTabKey } from './MessagesTabView';
import { ProfileTabView } from './ProfileTabView';
import {
  clearPendingTopicTimings,
  pauseAndDropPendingTopicTimingsForColdVerify,
  TopicDetailView
} from './TopicDetailView';
import { GuestLoginGuideSheet, WelcomeView } from './WelcomeView';
import {
  CachedHotTopicsEntry,
  CachedTopicDetailEntry,
  FEED_REQUEST_TIMEOUT_MS,
  HOT_TOPICS_CACHE_TTL_MS,
  TOPIC_DETAIL_CACHE_MAX,
  TOPIC_DETAIL_CACHE_TTL_MS
} from '../core/ui/TopicDetailCache';
import { QrAndOAuthFlowCoordinator } from '../auth/QrAndOAuthFlowCoordinator';

@Entry
@Component
struct Index {
  @StorageProp(APP_STORAGE_TOP_AVOID_VP) topAvoidVp: number = 0;
  @StorageProp(APP_STORAGE_BOTTOM_AVOID_VP) bottomAvoidVp: number = 0;
  @StorageProp(APP_STORAGE_LEFT_AVOID_VP) leftAvoidVp: number = 0;
  @StorageProp(APP_STORAGE_RIGHT_AVOID_VP) rightAvoidVp: number = 0;
  @StorageProp(APP_STORAGE_FOLD_STATUS) @Watch('onWindowGeometryChanged') foldStatus: number = 0;
  @StorageProp(APP_STORAGE_WINDOW_WIDTH_VP) @Watch('onWindowGeometryChanged') windowWidthVp: number = 390;
  @StorageProp(APP_STORAGE_WINDOW_HEIGHT_VP) @Watch('onWindowGeometryChanged') windowHeightVp: number = 844;
  @StorageProp(APP_STORAGE_KEYBOARD_HEIGHT_VP) keyboardHeightVp: number = 0;
  @StorageProp(APP_STORAGE_SYSTEM_DARK) @Watch('rebuildPalette') systemDark: boolean = false;
  @StorageProp(APP_STORAGE_ECH_READY) echReady: boolean = false;
  @StorageProp(APP_STORAGE_APP_IN_FOREGROUND) appInForeground: boolean = true;
  @StorageProp(APP_STORAGE_BRIDGE_MODAL_VISIBLE) bridgeModalVisible: boolean = false;
  @StorageLink(APP_STORAGE_PENDING_DEEP_LINK) @Watch('onIncomingDeepLinkChanged') pendingDeepLink: string = '';
  @StorageLink(APP_STORAGE_PENDING_OPEN_MESSAGES_TAB) @Watch('onPendingOpenMessagesTabChanged') pendingOpenMessagesTab: string = '';

  // 外观与交互偏好
  @State private appearanceMode: AppearanceMode = 'system';
  @State private verifyAttentionNeeded: boolean = false;
  @State private readingSyncVerifyNeeded: boolean = false;
  @State private sessionExpiredBannerUser: string = '';
  @State private qrDeepLinkMasked: boolean = false;
  @State private themeKey: BrandThemeKey = 'WARM_ORANGE';
  @State private colorSchemePreset: ColorSchemePreset = 'lindo_default';
  @State private fontScaleIndex: number = 2;
  @State private isCompactFeed: boolean = true;
  @State private wideSplitEnabled: boolean = true;
  @State private splitFraction: number = DEFAULT_MOBILE_SPLIT_FRACTION;
  @State private draggingSplitter: boolean = false;
  @State private feedCollapsed: boolean = false;
  @State private readerCollapsed: boolean = false;
  @State private mobileShowingDetail: boolean = false;
  @State private profileSubOverlayActive: boolean = false;
  @State private messagesSubOverlayActive: boolean = false;
  @State private readerModalOverlayActive: boolean = false;
  private dragStartLeftWidthVp: number = 0;
  private prevWideSplitState: boolean = false;
  private readerManuallyExpanded: boolean = false;
  private readerManuallyCollapsed: boolean = false;
  private notifPollFailureStreak: number = 0;
  private notifPollNextAllowedMs: number = 0;
  private mediaRecoveryEpochCounter: number = 0;
  private animationPreference: boolean = false;
  private lightweight: boolean = false;
  @State private enableAnimations: boolean = true;
  @State private heavyEffectsEnabled: boolean = false;
  @State private showHomeMotto: boolean = false;
  @State private defaultFeedSort: string = 'latest';
  @State private autoOpenFirstTopic: boolean = false;
  @State private keepOpenTopics: boolean = false;
  @State private rememberReadingFloor: boolean = true;
  @State private flatPostStreamLayout: boolean = false;
  @State private expandFloorRepliesByDefault: boolean = false;
  @State private showExactPostTime: boolean = false;
  @State private compactAdjacentReplyQuote: boolean = true;
  @State private quickImmersiveReader: boolean = false;
  @State private defaultImmersiveReader: boolean = false;
  @State private quickSilentBookmark: boolean = false;
  @State private showPostSignatures: boolean = true;
  @State private playAnimatedSignatures: boolean = true;
  @State private readerFontFamily: string = 'sans';
  @State private readerFontStep: number = 0;
  @State private readerWidthMode: string = 'standard';
  @State private readerPaperMode: string = 'theme';
  @State private lockPhonePortrait: boolean = false;
  @State private floatingRefreshButton: boolean = false;
  @State private floatingRefreshOnRight: boolean = true;
  @State private floatingRefreshYRatio: number = 0.82;
  @State private verticalFloorScrubber: boolean = true;
  @State private openExternalLinksInAppTab: boolean = true;
  @State private pendingFeedNewTopicsOnly: boolean = false;
  @State private showFeedCreatedTime: boolean = false;
  @State private showFeedBookmarkBadge: boolean = false;
  @State private showFeedTopicExcerpt: boolean = false;
  @State private hideAvatars: boolean = false;
  @State private focusScrollAutoHide: boolean = false;
  @State private homeFocusChromeVisible: boolean = true;
  @State private enableMessageNotifications: boolean = true;
  @State private navOrderCsv: string = 'HOME,DISCOVER,PUBLISH,MESSAGES,PROFILE';
  @State private parsedNavOrder: NavigationItemKey[] = parseNavOrder('HOME,DISCOVER,PUBLISH,MESSAGES,PROFILE');
  @State private discoverSectionOrderCsv: string = 'HOT_TOPICS,CATEGORIES,TAGS,ECOSYSTEM';
  @State private parsedDiscoverSectionOrder: DiscoverSectionKey[] = parseDiscoverSectionOrder('HOT_TOPICS,CATEGORIES,TAGS,ECOSYSTEM');
  @State private appIconArtwork: AppIconArtworkKey = 'emblem_auto';
  @State private appIconBg: AppIconBgKey = 'system';
  @State private echRoutingMode: string = 'smart_auto';
  @State private echActiveRouteLabel: string = '';
  @State private networkTestRunning: boolean = false;
  @State private networkTestResult: string = '';
  @State private homeReadyForSession: boolean = false;
  @State private palette: LinDoPalette = buildLinDoPalette(false, 'WARM_ORANGE');

  // 入口与导航态
  @State private showWelcome: boolean = true;
  @State private sessionRestoreDeferred: boolean = false;
  @State private browseOnGuestStartup: boolean = false;
  @State @Watch('onActiveTabChanged') private activeTab: MainTabKey = 'home';
  @State private visitedDiscoverTab: boolean = false;
  @State private visitedMessagesTab: boolean = false;
  @State private visitedProfileTab: boolean = false;
  @State private messagesJumpSignal: number = 0;
  @State private profileFeatureTarget: string = '';
  @State private profileFeatureSeq: number = 0;
  private metaHeld: boolean = false;
  private lastHomeRetapMs: number = 0;
  private lastHomeRefreshMs: number = 0;
  private lastMessagesRetapMs: number = 0;
  private postVerifyUnreadTimerId: number = -1;
  private leftNotificationsAtMs: number = 0;
  private leftPmAtMs: number = 0;
  private previousTab: MainTabKey = 'home';
  @State private notificationsTopSignal: number = 0;
  @State private pmTopSignal: number = 0;
  @State private chatTopSignal: number = 0;

  // 会话与多账号态
  @State private currentUser: CurrentUserProfile | null = null;
  @State private savedAccounts: SavedAccountEntry[] = [];
  @State private userBadges: GrantedBadgeItem[] = [];
  @State private userBadgesLoading: boolean = false;
  @State private userBadgesLoaded: boolean = false;
  @State private userBadgesAttempted: boolean = false;
  @State private showAccountSwitcher: boolean = false;

  // 首页 Feed 态
  @State private feedSort: FeedSortKey = 'latest';
  @State private latestSubFilter: LatestFeedSubFilter = 'activity';
  @State private feedMutedCategoryNewFallback: boolean = false;
  @State private topPeriod: TopPeriodKey = 'daily';
  @State private customTopRangeConfig: CustomTopRangeConfig | null = null;
  @State private selectedCategory: CategoryMeta | null = null;
  @State private selectedParentCategory: CategoryMeta | null = null;
  @State private selectedTag: string = '';
  @State private visitedTopicIds: number[] = [];
  @State private historyCount: number = 0;
  @State private draftCount: number = 0;
  @State private topics: TopicSummary[] = [];
  @State private feedPage: number = 0;
  @State private feedHasMore: boolean = false;
  @State private feedLoading: boolean = false;
  @State private feedInitialized: boolean = false;
  @State private feedRefreshing: boolean = false;
  @State private feedError: string = '';
  @State private feedChallenge: boolean = false;
  @State private refreshUpToDateNotice: boolean = false;
  @State private pendingNewCount: number = 0;
  @State private loadMoreError: boolean = false;
  @State private loadMoreErrorMessage: string = '';
  @State private rateLimitUntilMs: number = 0;
  @State private homeScrollToTopSignal: number = 0;
  @State private discoverScrollToTopSignal: number = 0;
  private lastFeedSyncedAtMs: number = 0;
  private refreshUpToDateTimerId: number = -1;
  private pendingFeedSnapshot: PendingFeedSnapshot = new PendingFeedSnapshot();
  private pendingFeedHasMore: boolean = true;
  private pendingFeedPollTimerId: number = -1;
  private notifChatPollTimerId: number = -1;
  private bgUnreadProbeTimerId: number = -1;
  private bgUnreadProbeDelayMs: number = 45000;
  private lastPendingInstantApplyAtMs: number = 0;
  private unsubscribeReadRecovery: (() => void) | null = null;
  private pendingWebLoginFloorSync: boolean = false;
  private browserOAuthRedeeming: boolean = false;
  private pendingBrowserOAuthUriAfterVerify: string = '';
  private lastCoreVerifyHandledAtMs: number = 0;
  private webModalIsChat: boolean = false;
  private localReadFloors: Map<number, number> = new Map<number, number>();
  private feedRequestSeq: number = 0;
  private topicRequestSeq: number = 0;
  private pmRequestSeq: number = 0;
  private hotRequestSeq: number = 0;
  private notifRequestSeq: number = 0;
  private accountSessionSeq: number = 0;
  private lastHiddenAtMs: number = 0;
  private lastNotifPollMs: number = 0;
  private lastRootBackPressMs: number = 0;

  // 帖子阅读态
  @State private activeTopicId: number = 0;
  @State private activeTopicDetail: TopicDetail | null = null;
  @State private topicLoading: boolean = false;
  @State private topicError: string = '';
  @State private topicChallenge: boolean = false;
  @State private highlightedPostNumber: number = 0;
  @State private scrollToPostNumber: number = 0;
  @State private scrollToPostSeq: number = 0;
  @State private scrollToPostAlignTail: boolean = false;
  @State private scrollToPostFocusFooter: boolean = false;
  @State private activeResumedFromHistory: boolean = false;
  @State private activeResumedFloor: number = 0;
  @State private activeResumedBannerSeq: number = 0;
  @State private activeInitialScrollIndex: number = 0;
  @State private activeInitialScrollOffset: number = 0;
  @State private activeInitialFilterMode: string = '';
  @State private openTopics: OpenTopicTabEntry[] = [];
  private topicDetailUiCache: Map<number, CachedTopicDetailEntry> = new Map<number, CachedTopicDetailEntry>();
  private topicBackStack: TopicReaderBackStack = new TopicReaderBackStack(10);
  @State private topicBackStackDepth: number = 0;
  private activeLiveScrollIndex: number = 0;
  private activeLiveScrollOffset: number = 0;
  private activeLiveFilterMode: string = 'all';
  private activeLiveReadingFloor: number = 1;
  @State private showCloseAllTopicsConfirm: boolean = false;
  private pendingDirectChatRecipientAfterLogin: string = '';
  private startingDirectChatBusy: boolean = false;
  @State private readerClosedByUser: boolean = false;
  @State private readerActionsWidthVp: number = 0;

  // 发现与消息态
  @State private categories: CategoryMeta[] = [];
  @State private categoriesLoading: boolean = false;
  @State private hotTopics: TopicSummary[] = [];
  @State private hotLoading: boolean = false;
  @State private hotInitialized: boolean = false;
  @State private hotPeriod: 'daily' | 'weekly' = 'daily';
  @State private hotError: string = '';
  @State private hotChallenge: boolean = false;
  private hotTopicsByPeriod: Map<string, CachedHotTopicsEntry> = new Map<string, CachedHotTopicsEntry>();

  @State private notifications: NotificationItem[] = [];
  @State private notificationsLoading: boolean = false;
  @State private pendingNotifications: boolean = false;
  private notificationsAwayFromTop: boolean = false;
  @State private notificationsInitialized: boolean = false;
  @State private notificationsLoadingMore: boolean = false;
  @State private notificationsLoadMoreError: boolean = false;
  @State private notificationsHasMore: boolean = false;
  @State private notificationsError: string = '';
  private notificationsScrollTopOnReset: boolean = false;
  private pmScrollTopOnReset: boolean = false;
  @State private messagesSubTab: MessagesViewTabKey = 'notifications';
  @State private messagesFilter: NotificationFilterKey = 'all';
  private notificationsNextUrl: string = '';

  @State private pmTopics: TopicSummary[] = [];
  @State private pmBox: PrivateMessageBoxKey = 'inbox';
  @State private pmPage: number = 0;
  @State private pmHasMore: boolean = false;
  @State private pmLoading: boolean = false;
  @State private pmInitialized: boolean = false;
  @State private pmError: string = '';
  @State private chatUnreadCount: number = 0;
  private chatPollFailureStreak: number = 0;
  private chatPollNextAllowedMs: number = 0;
  private chatPollInFlight: boolean = false;
  private notifPollInFlight: boolean = false;
  private pendingForcedNotifPoll: boolean = false;
  private pendingPushedPmHint: number = -1;
  private pendingForcedChatPoll: boolean = false;
  private messageCenterReadySeq: number = -1;
  private lastChatUnreadPollMs: number = 0;
  private latestPushNotif: HarmonyPushedNotificationMeta | null = null;
  private latestPushNotifOwner: string = '';
  private latestPushNotifSeq: number = 0;
  private lastEvaluatedPushNotifSeq: number = 0;
  private warmupTimerIds: number[] = [];

  // 应用更新、验证引导与图标定制弹窗
  @State private hasAppUpdate: boolean = false;
  @State private updateInfo: UpdateCheckInfo | null = null;
  @State private updateChecking: boolean = false;
  @State private betaUpdateChecking: boolean = false;
  @State private updateDialogIsBeta: boolean = false;
  @State private showUpdateDialog: boolean = false;
  @State private showUpdateNotice: boolean = false;
  @State private activeAnnouncement: AppAnnouncementInfo | null = null;
  private updateNoticeTimerId: number = -1;
  private updateOpenSeq: number = 0;
  private deferredPreviewNotice: boolean = false;
  @State private showAppIconPage: boolean = false;
  @State private loopHintVisible: boolean = false;

  // 搜索 / 外链安全 / 游客登录引导 / 个人名片 / 灯箱 / 编辑器 / Profile 信号
  @State private searchSessionMounted: boolean = false;
  @State private searchPausedForTopic: boolean = false;
  @State private showGlobalSearch: boolean = false;
  @State private pinnedTopics: PinnedTopicEntry[] = [];
  @State private showBrowseTags: boolean = false;
  @State private showPinnedTopicsSheet: boolean = false;
  @State private pinnedSheetPausedForTopic: boolean = false;
  private activePinnedOwnerKey: string = '';
  @State private showNativeChatPanel: boolean = false;
  @State private nativeChatChannelId: number = 0;
  @State private nativeChatPeerHint: string = '';
  @State private chatPausedForTopic: boolean = false;
  @State private chatVerifyRestoreSignal: number = 0;
  @State private chatNudgeSignal: number = 0;
  @State private communityDirectoryMode: CommunityDirectoryMode = 'none';
  @State private globalSearchQuery: string = '';
  @State private searchQuerySeq: number = 0;
  @State private searchVerifyRetrySignal: number = 0;
  @State private userCardRetrySignal: number = 0;
  @State private pendingExternalAssessment: ExternalUrlAssessment | null = null;
  @State private showGuestGuide: boolean = false;
  @State private guestGuideTitle: string = '登录后参与社区互动';
  @State private guestGuideSubtitle: string = '点赞、回复、发帖及查看私有版块需要先登录你的 LINUX DO 账号。';
  @State @Watch('onInspectUsernameChanged') private inspectUsername: string = '';
  @State private inspectUserHideChatAction: boolean = false;
  @State private userCardPausedForTopic: boolean = false;
  @State private lightboxImages: RichImageItem[] = [];
  @State private lightboxIndex: number = 0;
  @State private openBadgesSignal: number = 0;

  @State private showComposer: boolean = false;
  @State private composerMode: ComposerMode = 'new_topic';
  @State private composerTopicId: number = 0;
  @State private composerReplyFloor: number = 0;
  @State private composerReplyUser: string = '';
  @State private composerQuote: string = '';
  @State private composerEditPostId: number = 0;
  @State private composerInitialRaw: string = '';
  @State private composerInitialTitle: string = '';
  @State private composerInitialCatId: number = 0;
  @State private composerInitialTags: string[] = [];
  @State private composerInitialRecipients: string = '';
  @State private composerInitialDraftKey: string = '';

  // WebView 全屏模态（登录 / Cloudflare 验证 / 生态页 / 紧凑微应用浮窗）
  @State private webModalMode: WebModalMode = 'none';
  private coreSiteVerifyInFlight: boolean = false;
  @State private webModalTitle: string = '';
  @State private webModalUrl: string = '';
  @State private webModalCompactSheet: boolean = false;
  private pendingAddAccountBackupCookies: string = '';

  // 跨设备扫码 / 口令登录弹层
  @State private showQrSheet: boolean = false;
  @State private qrOverlayMode: QrOverlayMode = 'scan';
  @State private qrInputText: string = '';
  @State private qrStatusMsg: string = '';
  @State private qrBusy: boolean = false;
  @State private qrGenerating: boolean = false;
  @State private qrGeneratedUri: string = '';
  @State private qrNeedsVerify: boolean = false;
  private pendingQrRawAfterVerify: string = '';
  private qrAutoRetriedAfterVerify: boolean = false;

  // 轻提示条
  @State private toastBanner: string = '';
  private toastTimerId: number = -1;
  private postVerifyAuxWakeTimerId: number = -1;

  aboutToAppear(): void {
    this.loopHintVisible = ArkWebApiBridge.shared().isLoopHintVisible();
    ArkWebApiBridge.shared().setChallengeHandler(() => {
      if (!this.showWelcome && !this.isAnyWebModalActive()) {
        this.feedChallenge = true;
      }
    });
    ArkWebApiBridge.shared().setLoopHintHandler((visible: boolean) => {
      this.loopHintVisible = visible;
    });
    ArkWebApiBridge.shared().setSessionExpiredHandler((expectedSessionGen: number) => {
      this.handlePassiveSessionExpired(expectedSessionGen);
    });
    ArkWebApiBridge.shared().setColdChallengePauseTimingsHandler(() => {
      pauseAndDropPendingTopicTimingsForColdVerify();
    });
    HarmonyLindoWebViewHost.shared().bindOpenBrowserHandler((url: string) => {
      this.openSystemBrowserDirect(url);
    });
    HarmonyLindoWebViewHost.shared().bindPushEventHandlers({
      onCfAttentionChanged: (needed: boolean) => {
        NetworkPolicyEngine.setVerifyAttentionNeeded(needed);
        this.verifyAttentionNeeded = needed;
      },
      onReadingSyncVerifyChanged: (needed: boolean) => {
        this.readingSyncVerifyNeeded = needed;
      },
      onMessageBusRecovered: () => {
        HarmonyMessageBusClient.shared().onVerifiedOrRecovered();
      },
      onCoreVerified: (meta: CoreVerifiedEventMeta) => {
        this.handleCoreSiteVerifyPassed(meta);
      },
      onOriginWithoutChallenge: () => {
        this.showToast('已返回原页面，可稍后重试');
      },
      onAuthNotice: (msg: string) => {
        this.showToast(msg);
      },
      onSessionExpired: (expiredUsername: string, eventSessionGen: number) => {
        if (this.currentUser === null) {
          return;
        }
        const liveGen: number = ArkWebApiBridge.shared().getSessionGen();
        if (expiredUsername.length === 0 && eventSessionGen < 0) {
          return;
        }
        if (expiredUsername.length > 0 &&
          expiredUsername.toLowerCase() !== this.currentUser.username.toLowerCase()) {
          return;
        }
        if (eventSessionGen >= 0 && eventSessionGen !== liveGen) {
          return;
        }
        this.handlePassiveSessionExpired(liveGen, true);
      },
      onSessionLoginHint: (username: string, needed: boolean) => {
        if (!needed || this.currentUser === null) {
          return;
        }
        const cleanUser: string = username.trim();
        if (cleanUser.length > 0 &&
          cleanUser.toLowerCase() !== this.currentUser.username.toLowerCase()) {
          return;
        }
        const hint: string = cleanUser.length > 0
          ? ('账号 @' + cleanUser + ' 登录状态可能已失效，请重新登录')
          : '当前登录状态可能已失效，请重新登录';
        DiagnosticLogger.warn('AUTH', 'SessionHint', hint);
        this.showToast(hint);
      },
    });
    DiagnosticLogger.setUiStateSnapshotProvider(() => {
      return 'tab=' + this.activeTab +
        ' theme=' + this.themeKey +
        ' dark=' + (this.palette.isDark ? '1' : '0') +
        ' anim=' + (this.enableAnimations ? '1' : '0') +
        ' compact=' + (this.isCompactFeed ? '1' : '0') +
        ' wide=' + (this.isWideSplitLayout() ? '1' : '0') +
        ' readerCollapsed=' + (this.readerCollapsed ? '1' : '0') +
        ' openTopics=' + this.openTopics.length.toString() +
        ' pinned=' + this.pinnedTopics.length.toString() +
        ' route=' + EchGatewayBridge.getDiagnosticSummary();
    });
    DiscourseClient.setTopicReadFloorListener((tid: number, confirmedFloor: number) => {
      this.recordConfirmedReadFloor(tid, confirmedFloor);
    });
    TopicLastViewedFloorStore.onPersist = (encoded: string) => {
      SessionStore.saveLastViewedFloors(encoded);
    };
    ChatRuntimeStore.onPersist = (encoded: string) => {
      SessionStore.saveChatReadLedger(encoded);
    };
    DiscourseClient.setNotificationReadLedgerPersister((encoded: string) => {
      SessionStore.saveNotificationReadLedger(encoded);
    });
    PinnedTopicsStore.onPersist = (encoded: string) => {
      SessionStore.savePinnedTopicsRaw(encoded, this.currentUser !== null ? this.currentUser.username : '');
    };
    PinnedTopicsStore.onChanged = (entries: PinnedTopicEntry[]) => {
      this.pinnedTopics = entries;
    };
    EchGatewayBridge.setRouteChangedListener((reason: string) => {
      this.handleEchRouteChanged(reason);
    });
    this.unsubscribeReadRecovery = NetworkPolicyEngine.subscribeReadRecovery(() => {
      this.handleReadRecoveryCanary();
    });
    this.startForegroundPollTimers();
    this.hydrateCachedStateSync();
    this.prevWideSplitState = this.isWideSplitLayout();
    if (this.prevWideSplitState && this.activeTopicId <= 0 && !this.autoOpenFirstTopic) {
      this.readerCollapsed = true;
    }
    this.startBootstrap();
    setTimeout(() => {
      this.refreshAppAnnouncement(true);
    }, 1400);
  }

  private async refreshAppAnnouncement(force: boolean): Promise<void> {
    const next: AppAnnouncementInfo | null = await AppUpdateManager.checkAnnouncement(force);
    this.activeAnnouncement = AppUpdateManager.filterUndismissedAnnouncement(next);
  }

  private dismissAppAnnouncement(id: string): void {
    const clean: string = id.trim();
    if (clean.length > 0) {
      AppUpdateManager.dismissAnnouncement(clean);
    }
    if (this.activeAnnouncement !== null && this.activeAnnouncement.id === clean) {
      this.activeAnnouncement = null;
    }
  }

  private startBootstrap(): void {
    const startupSeq: number = this.accountSessionSeq;
    if (this.bootstrappingSeq === startupSeq) {
      return;
    }
    this.bootstrappingSeq = startupSeq;
    this.bootstrapApp(startupSeq).catch(() => {
      if (startupSeq !== this.accountSessionSeq) {
        return;
      }
      this.pendingHomeSessionSeq = startupSeq;
      DiagnosticLogger.warn('SYSTEM', 'Bootstrap', 'Startup interrupted, keeping stored session for retry');
      this.feedLoading = false;
      this.feedRefreshing = false;
      this.feedError = '启动未完成，请稍后重试';
    }).finally(() => {
      if (this.bootstrappingSeq === startupSeq) {
        this.bootstrappingSeq = -1;
      }
    });
  }

  private bumpMediaRecoveryEpoch(): void {
    this.mediaRecoveryEpochCounter += 1;
    AppStorage.setOrCreate<number>(APP_STORAGE_MEDIA_RECOVERY_EPOCH, this.mediaRecoveryEpochCounter);
  }

  private ensureMessageCenterReadyForSession(): void {
    if (!this.homeReadyForSession || this.currentUser === null || this.showWelcome) {
      return;
    }
    if (this.appInForeground) {
      HarmonyLocalNotificationBridge.requestPermissionIfNeeded();
    }
    if (this.messageCenterReadySeq !== this.accountSessionSeq) {
      this.messageCenterReadySeq = this.accountSessionSeq;
      HarmonyMessageBusClient.shared().syncAccount(this.currentUser.id, this.appInForeground);
      this.evaluateLocalMessageNotifications();
    }
    if (this.pendingOpenMessagesTab.length > 0) {
      this.onPendingOpenMessagesTabChanged();
    }
  }

  private startForegroundPollTimers(): void {
    this.stopForegroundPollTimers();
    HarmonyMessageBusClient.shared().bindCallbacks({
      onNotificationEvent: (pushedPmUnread: number, pushedNotif?: HarmonyPushedNotificationMeta | null) => {
        if (this.currentUser !== null && pushedNotif !== undefined && pushedNotif !== null) {
          const ownerLower: string = this.currentUser.username.trim().toLowerCase();
          if (pushedNotif.read) {
            if (this.latestPushNotif !== null && this.latestPushNotifOwner === ownerLower && this.latestPushNotif.id === pushedNotif.id) {
              this.latestPushNotif = null;
            }
          } else if (!pushedNotif.isPm && ownerLower.length > 0) {
            if (this.latestPushNotif === null || this.latestPushNotifOwner !== ownerLower || pushedNotif.id >= this.latestPushNotif.id) {
              this.latestPushNotif = pushedNotif;
              this.latestPushNotifOwner = ownerLower;
              this.latestPushNotifSeq += 1;
            }
          }
        }
        if (pushedPmUnread >= 0 && this.currentUser !== null) {
          const curPm: number = Math.max(0, this.currentUser.unreadPrivateMessages);
          const canApplyPmHint: boolean = !this.pmInitialized || pushedPmUnread > curPm;
          if (canApplyPmHint && pushedPmUnread !== curPm) {
            const nonPm: number = Math.max(
              0,
              this.currentUser.unreadNotifications + Math.max(0, this.currentUser.unreadHighPriorityNotifications)
            );
            const nextUser: CurrentUserProfile = this.cloneCurrentUser(this.currentUser);
            nextUser.unreadPrivateMessages = pushedPmUnread;
            nextUser.allUnreadNotificationsCount = nonPm + pushedPmUnread;
            this.currentUser = nextUser;
            this.evaluateLocalMessageNotifications();
          }
        }
        this.refreshUnreadNotificationsQuietly(true, pushedPmUnread);
      },
      onChatEvent: () => {
        this.refreshDirectChatUnread(true);
      },
      canPollNow: () => {
        return this.homeReadyForSession &&
          this.appInForeground &&
          this.lastHiddenAtMs === 0 &&
          !this.showWelcome &&
          this.currentUser !== null &&
          !this.isAnyWebModalActive() &&
          !ArkWebApiBridge.shared().isBackgroundChallengeCooldownActive() &&
          DiscourseClient.getServerRateLimitUntilMs() <= Date.now();
      }
    });
    if (this.currentUser !== null && this.homeReadyForSession) {
      HarmonyMessageBusClient.shared().syncAccount(this.currentUser.id, this.appInForeground);
    }
    this.pendingFeedPollTimerId = setInterval(() => {
      this.pollPendingNewTopicsOnce();
    }, 180000);
    this.notifChatPollTimerId = setInterval(() => {
      this.pollForegroundNotifAndChatOnce();
    }, 5000); // Locally deferred polls recheck eligibility without dispatching HTTP before the deadline.
  }

  private stopForegroundPollTimers(): void {
    HarmonyMessageBusClient.shared().stop();
    if (this.pendingFeedPollTimerId >= 0) {
      clearInterval(this.pendingFeedPollTimerId);
      this.pendingFeedPollTimerId = -1;
    }
    if (this.notifChatPollTimerId >= 0) {
      clearInterval(this.notifChatPollTimerId);
      this.notifChatPollTimerId = -1;
    }
    if (this.postVerifyAuxWakeTimerId >= 0) {
      clearTimeout(this.postVerifyAuxWakeTimerId);
      this.postVerifyAuxWakeTimerId = -1;
    }
  }

  private clearWarmupTimers(): void {
    for (let i = 0; i < this.warmupTimerIds.length; i++) {
      clearTimeout(this.warmupTimerIds[i]);
    }
    this.warmupTimerIds = [];
  }

  private scheduleWarmupStep(delayMs: number, sessSeq: number, task: () => void): void {
    const id: number = setTimeout(() => {
      const idx: number = this.warmupTimerIds.indexOf(id);
      if (idx >= 0) {
        this.warmupTimerIds.splice(idx, 1);
      }
      if (
        this.showWelcome ||
        !this.appInForeground ||
        this.lastHiddenAtMs > 0 ||
        sessSeq !== this.accountSessionSeq ||
        this.isAnyWebModalActive() ||
        ArkWebApiBridge.shared().isBackgroundChallengeCooldownActive() ||
        DiscourseClient.getServerRateLimitUntilMs() > Date.now()
      ) {
        return;
      }
      task();
    }, delayMs);
    this.warmupTimerIds.push(id);
  }

  private isAnyWebModalActive(): boolean {
    return this.webModalMode !== 'none' || HarmonyLindoWebViewHost.shared().isBridgeModalVisible();
  }

  private pollForegroundNotifAndChatOnce(): void {
    const nowMs: number = Date.now();
    if (
      !this.homeReadyForSession ||
      !this.appInForeground ||
      this.lastHiddenAtMs > 0 ||
      this.showWelcome ||
      this.currentUser === null ||
      this.isAnyWebModalActive() ||
      ArkWebApiBridge.shared().isBackgroundChallengeCooldownActive() ||
      DiscourseClient.getServerRateLimitUntilMs() > nowMs
    ) {
      return;
    }
    if (this.currentUser !== null) {
      if (this.enableMessageNotifications) {
        HarmonyLocalNotificationBridge.requestPermissionIfNeeded();
      }
      HarmonyMessageBusClient.shared().syncAccount(this.currentUser.id, true);
    }
    const mbLive: boolean = HarmonyMessageBusClient.shared().isLiveConnected;
    const notifIntervalMs: number = mbLive ? 90000 : 30000;
    const chatIntervalMs: number = mbLive ? 60000 : 30000;
    if (nowMs >= this.notifPollNextAllowedMs && (nowMs - this.lastNotifPollMs) >= notifIntervalMs) {
      this.refreshUnreadNotificationsQuietly();
    }
    if (nowMs >= this.chatPollNextAllowedMs && (nowMs - this.lastChatUnreadPollMs) >= chatIntervalMs) {
      this.refreshDirectChatUnread();
    }
  }

  private refreshEchStatusState(): void {
    this.echRoutingMode = EchGatewayBridge.getRoutingMode();
    this.echActiveRouteLabel = EchGatewayBridge.getStatusSubtitle();
  }

  private async handleEchRoutingModeChange(mode: string): Promise<void> {
    this.networkTestResult = '';
    await EchGatewayBridge.setRoutingMode(mode);
    await EchGatewayBridge.awaitReconcileAndProxyReady(2500);
    this.refreshEchStatusState();
    this.showToast('已更新网络接入模式');
  }

  private resolveStartupFeedSort(rawSort: string, isAuthed: boolean): FeedSortKey {
    if (rawSort === 'hot' || rawSort === 'top') {
      return rawSort;
    }
    if (isAuthed && (rawSort === 'new' || rawSort === 'unread' || rawSort === 'follow')) {
      return rawSort;
    }
    return 'latest';
  }

  private healPinnedOpMetadataFromFeed(feedList: TopicSummary[]): void {
    if (this.pinnedTopics.length === 0 || feedList.length === 0) {
      return;
    }
    const byId: Map<number, TopicSummary> = new Map<number, TopicSummary>();
    for (let i = 0; i < feedList.length; i++) {
      byId.set(feedList[i].id, feedList[i]);
    }
    for (let i = 0; i < this.pinnedTopics.length; i++) {
      const entry: PinnedTopicEntry = this.pinnedTopics[i];
      if (entry.opVerified && entry.authorUsername.trim().length > 0 && entry.authorAvatarTemplate.trim().length > 0) {
        continue;
      }
      const topic: TopicSummary | undefined = byId.get(entry.topicId);
      if (topic === undefined) {
        continue;
      }
      const opAuthor: string = topic.originalPoster.username.trim();
      const opAvatar: string = topic.originalPoster.avatarTemplate.trim();
      if (opAuthor.length === 0) {
        continue;
      }
      const cat: CategoryMeta | undefined = topic.categoryId > 0
        ? DiscourseClient.getCategoryById(topic.categoryId)
        : undefined;
      PinnedTopicsStore.updateMetadataIfPinned(
        topic.id,
        topic.title.trim().length > 0 ? topic.title : entry.title,
        topic.categoryName.trim().length > 0 ? topic.categoryName : entry.categoryName,
        topic.categoryColorHex.trim().length > 0 ? topic.categoryColorHex : entry.categoryColorHex,
        cat !== undefined ? cat.readRestricted : entry.categoryRestricted,
        topic.tags.length > 0 ? topic.tags : entry.tags,
        opAuthor,
        opAvatar.length > 0 ? opAvatar : entry.authorAvatarTemplate,
        true
      );
    }
  }

  private async handleSwitchNetworkModeAndRetryDiscover(mode: string): Promise<void> {
    if (this.echRoutingMode !== mode) {
      await EchGatewayBridge.setRoutingMode(mode);
      await EchGatewayBridge.awaitReconcileAndProxyReady(2500);
      this.refreshEchStatusState();
    }
    DiscourseClient.prepareForManualRecovery();
    this.loadCategories();
    this.loadHotTopics(true);
  }

  private async handleSwitchNetworkModeAndRetrySearch(mode: string): Promise<void> {
    if (this.echRoutingMode !== mode) {
      await EchGatewayBridge.setRoutingMode(mode);
      await EchGatewayBridge.awaitReconcileAndProxyReady(2500);
      this.refreshEchStatusState();
    }
    DiscourseClient.prepareForManualRecovery();
    this.searchVerifyRetrySignal += 1;
  }

  private async handleSwitchNetworkModeAndRetryUserCard(mode: string): Promise<void> {
    if (this.echRoutingMode !== mode) {
      await EchGatewayBridge.setRoutingMode(mode);
      await EchGatewayBridge.awaitReconcileAndProxyReady(2500);
      this.refreshEchStatusState();
    }
    DiscourseClient.prepareForManualRecovery();
    this.userCardRetrySignal += 1;
  }

  private isFloatingRefreshLoading(): boolean {
    if (!this.isWideSplitLayout() && this.mobileShowingDetail && this.activeTopicId > 0) {
      return this.topicLoading;
    }
    if (this.activeTab === 'home') {
      return this.feedRefreshing || this.feedLoading;
    }
    if (this.activeTab === 'discover') {
      return this.hotLoading;
    }
    if (this.activeTab === 'messages') {
      return this.messagesSubTab === 'pm' ? this.pmLoading : this.notificationsLoading;
    }
    return false;
  }

  private isFloatingRefreshFailed(): boolean {
    if (!this.isWideSplitLayout() && this.mobileShowingDetail && this.activeTopicId > 0) {
      return this.topicError.length > 0 || this.topicChallenge;
    }
    if (this.activeTab === 'home') {
      return this.feedError.length > 0 || this.feedChallenge;
    }
    if (this.activeTab === 'discover') {
      return this.hotError.length > 0 || this.hotChallenge;
    }
    return false;
  }

  private triggerFloatingRefreshAction(): void {
    if (!this.isWideSplitLayout() && this.mobileShowingDetail && this.activeTopicId > 0) {
      this.openTopic(this.activeTopicId, this.highlightedPostNumber, true, false, true);
      return;
    }
    if (this.activeTab === 'home') {
      if (this.isWideSplitLayout() && this.activeTopicId > 0 && !this.readerCollapsed && this.feedCollapsed) {
        this.openTopic(this.activeTopicId, this.highlightedPostNumber, true, false, true);
      } else {
        this.loadFeed(true, true);
      }
      return;
    }
    if (this.activeTab === 'discover') {
      this.loadCategories();
      this.loadHotTopics(true);
      return;
    }
    if (this.activeTab === 'messages' && this.currentUser !== null) {
      if (this.messagesSubTab === 'pm') {
        this.loadPrivateMessages(true);
      } else if (this.messagesSubTab === 'notifications') {
        this.loadNotifications(true);
      } else {
        this.refreshDirectChatUnread();
      }
      return;
    }
    if (this.activeTab === 'profile' && this.currentUser !== null) {
      this.loadUserBadges(this.currentUser.username, false);
    }
  }

  private openExternalTargetDirect(targetUrl: string, titleHint: string = ''): void {
    const clean: string = targetUrl.trim();
    if (clean.length === 0) {
      return;
    }
    const lower: string = clean.toLowerCase();
    if (this.openExternalLinksInAppTab && !lower.startsWith('mailto:') && !lower.startsWith('tel:')) {
      this.openWebModal('browse', titleHint.trim().length > 0 ? titleHint.trim() : '网页浏览', clean);
    } else {
      this.openSystemBrowserDirect(clean);
    }
  }

  private async handleSwitchNetworkModeAndRetryTopic(mode: string): Promise<void> {
    if (this.echRoutingMode !== mode) {
      await EchGatewayBridge.setRoutingMode(mode);
      await EchGatewayBridge.awaitReconcileAndProxyReady(2500);
      this.refreshEchStatusState();
    }
    DiscourseClient.prepareForManualRecovery();
    if (this.activeTopicId > 0) {
      this.openTopic(this.activeTopicId, this.highlightedPostNumber, true, false, true);
    }
  }

  private async handleSwitchNetworkModeAndRetryFeed(mode: string): Promise<void> {
    this.networkTestResult = '';
    if (this.echRoutingMode !== mode) {
      await EchGatewayBridge.setRoutingMode(mode);
      await EchGatewayBridge.awaitReconcileAndProxyReady(2500);
      this.refreshEchStatusState();
    }
    DiscourseClient.prepareForManualRecovery();
    await this.loadFeed(true, true);
  }

  private async handleTestForumConnection(): Promise<void> {
    if (this.networkTestRunning) {
      return;
    }
    this.networkTestRunning = true;
    this.networkTestResult = '';
    try {
      const res: ApiResult<string> = await DiscourseClient.testForumConnection();
      const msg: string = (res.data !== null && res.data.length > 0)
        ? res.data
        : (res.errorMessage.length > 0 ? res.errorMessage : '站点连接未完成，请检查当前网络');
      this.networkTestResult = msg;
      this.showToast(msg);
    } finally {
      this.networkTestRunning = false;
      this.refreshEchStatusState();
    }
  }

  private handleClearNetworkMemory(): void {
    this.networkTestResult = '';
    ArkWebApiBridge.shared().resetNetworkMemoryState();
    EchGatewayBridge.clearNetworkMemory();
    this.refreshEchStatusState();
    this.showToast('已清除网络记忆并重新评估链路');
  }

  private onActiveTabChanged(): void {
    this.closeBrowseTags();
    if (this.previousTab === 'messages' && this.activeTab !== 'messages') {
      this.leftNotificationsAtMs = Date.now();
      this.leftPmAtMs = this.leftNotificationsAtMs;
    }
    this.previousTab = this.activeTab;
    if (this.activeTab === 'discover') {
      this.visitedDiscoverTab = true;
    } else if (this.activeTab === 'messages') {
      this.visitedMessagesTab = true;
    } else if (this.activeTab === 'profile') {
      this.visitedProfileTab = true;
    }
  }

  private resumeMessages(nowMs: number): void {
    if (this.currentUser === null) {
      return;
    }
    this.evaluateLocalMessageNotifications();
    if (this.messagesSubTab === 'chat') {
      this.chatTopSignal += 1;
      if (!ChatRuntimeStore.hasFreshSnapshot(this.currentUser.username, 30000, nowMs)) {
        this.refreshDirectChatUnread();
      }
      return;
    }
    if (this.messagesSubTab === 'pm') {
      const stale: boolean = this.leftPmAtMs > 0 && nowMs - this.leftPmAtMs >= 30000;
      this.leftPmAtMs = 0;
      const inboxUnread: number = this.pmBox === 'inbox' ? this.currentUser.unreadPrivateMessages : 0;
      const visibleUnreadPm: number = this.countUnreadPmTopicsInInbox();
      const hasNewUnreadPm: boolean = this.pmBox === 'inbox' && inboxUnread > visibleUnreadPm;
      this.pmTopSignal += 1;
      if (this.pmLoading) {
        this.pmScrollTopOnReset = true;
      } else if (stale || !this.pmInitialized || hasNewUnreadPm) {
        this.pmScrollTopOnReset = true;
        this.loadPrivateMessages(true);
      }
      return;
    }
    const stale: boolean = this.leftNotificationsAtMs > 0 && nowMs - this.leftNotificationsAtMs >= 30000;
    this.leftNotificationsAtMs = 0;
    const visibleUnread: number = this.countVisibleUnreadNotifications();
    const newUnread: boolean = this.currentUser.effectiveUnreadCount > visibleUnread;
    this.notificationsTopSignal += 1;
    this.notificationsAwayFromTop = false;
    if (this.notificationsLoading) {
      this.notificationsScrollTopOnReset = true;
    } else if (stale || !this.notificationsInitialized || this.pendingNotifications || newUnread) {
      this.pendingNotifications = false;
      this.notificationsScrollTopOnReset = true;
      this.loadNotifications(true);
    }
  }

  private countVisibleUnreadNotifications(): number {
    let unread: number = 0;
    for (let i = 0; i < this.notifications.length; i++) {
      if (!this.notifications[i].read) {
        unread += 1;
      }
    }
    return unread;
  }

  private schedulePostVerifyUnreadSync(): void {
    if (this.postVerifyUnreadTimerId >= 0) {
      clearTimeout(this.postVerifyUnreadTimerId);
      this.postVerifyUnreadTimerId = -1;
    }
    if (this.currentUser === null) {
      return;
    }
    const sessSeq: number = this.accountSessionSeq;
    this.postVerifyUnreadTimerId = setTimeout(() => {
      this.postVerifyUnreadTimerId = -1;
      if (
        sessSeq !== this.accountSessionSeq ||
        this.currentUser === null ||
        this.showWelcome ||
        !this.appInForeground ||
        this.lastHiddenAtMs > 0 ||
        this.isAnyWebModalActive()
      ) {
        return;
      }
      this.refreshUnreadNotificationsQuietly();
      this.refreshDirectChatUnread();
    }, Math.max(1800, ArkWebApiBridge.shared().getPostVerifyBackgroundQuietRemainingMs() + 250));
  }

  /**
   * 验证通过 / 路由切换 / 金丝雀恢复时仅重拉单个当前可见且报错的前台视图，杜绝并发请求风暴（对齐 Android v1.1.63）。
   * 当 `onlySettledErrors === true`（Rust 1x auto-replay 已在途）时，仅重拉已落入错误/挑战态的视图，跳过空白或加载中页面。
   */
  private recoverSingleVisibleSurface(includeChallengeSurfaces: boolean, onlySettledErrors: boolean = false): void {
    if (this.showNativeChatPanel && !this.chatPausedForTopic) {
      if (!onlySettledErrors) {
        this.chatVerifyRestoreSignal += 1;
      }
      return;
    }
    if (this.searchSessionMounted && this.showGlobalSearch) {
      if (!onlySettledErrors) {
        this.searchVerifyRetrySignal += 1;
      }
      return;
    }
    if (
      this.isReaderPaneVisible() &&
      this.activeTopicId > 0 &&
      !this.topicLoading &&
      ((includeChallengeSurfaces && this.topicChallenge) ||
        this.topicError.length > 0 ||
        (!onlySettledErrors && this.activeTopicDetail === null))
    ) {
      this.openTopic(this.activeTopicId, this.highlightedPostNumber, true, false, false);
      return;
    }
    if (!onlySettledErrors && includeChallengeSurfaces && this.currentUser === null && ArkWebApiBridge.shared().hasAuthCookie()) {
      this.refreshSessionAndInitialData();
      return;
    }
    if (this.activeTab === 'home') {
      if (
        !this.feedLoading &&
        !this.feedRefreshing &&
        ((includeChallengeSurfaces && this.feedChallenge) ||
          this.feedError.length > 0 ||
          (!onlySettledErrors && this.topics.length === 0))
      ) {
        this.loadFeed(true, false);
      } else if (this.loadMoreError && !this.feedLoading && this.feedHasMore) {
        this.loadFeed(false, false);
      }
      return;
    }
    if (this.activeTab === 'discover') {
      if (
        !this.hotLoading &&
        ((includeChallengeSurfaces && this.hotChallenge) ||
          this.hotError.length > 0 ||
          (!onlySettledErrors && this.hotTopics.length === 0))
      ) {
        this.loadHotTopics(true);
      } else if (!onlySettledErrors && this.categories.length === 0 && !this.categoriesLoading) {
        this.loadCategories();
      }
      return;
    }
    if (this.activeTab === 'messages' && this.currentUser !== null) {
      if (this.messagesSubTab === 'notifications') {
        if (!this.notificationsLoading &&
          (this.notificationsError.length > 0 || (!onlySettledErrors && !this.notificationsInitialized))) {
          this.loadNotifications(true);
        }
      } else if (this.messagesSubTab === 'pm') {
        if (!this.pmLoading &&
          (this.pmError.length > 0 || (!onlySettledErrors && !this.pmInitialized))) {
          this.loadPrivateMessages(true);
        }
      }
      return;
    }
    if (!onlySettledErrors && this.activeTab === 'profile' && this.currentUser !== null && !this.userBadgesLoaded) {
      this.ensureUserBadgesLoaded();
    }
  }

  private handleNativeFeatureLink(feature: NativeFeature): void {
    this.showWelcome = false;
    if (feature.slug === 'apps') {
      this.communityDirectoryMode = 'apps';
      return;
    }
    if (feature.slug === 'shortcuts') {
      this.showToast('操作快捷键仅限桌面端使用');
      return;
    }
    if (!this.isWideSplitLayout()) {
      this.mobileShowingDetail = false;
    }
    this.visitedProfileTab = true;
    this.activeTab = 'profile';
    this.profileFeatureTarget = feature.slug;
    this.profileFeatureSeq += 1;
    this.ensureUserBadgesLoaded();
  }

  private handleEchRouteChanged(reason: string): void {
    // Major 5: When Rust BridgeEngine owns the single ArkWeb host, `notifyCoreNetworkChanged`
    // already serializes bridge recycle under Rust `nav_lock`; avoid a racing parallel `recycleHiddenBridge`.
    if (!HarmonyLindoWebViewHost.shared().isAsyncBridgeReady()) {
      ArkWebApiBridge.shared().recycleHiddenBridge(reason);
    }
    TopicTimingsQueue.dropPendingBatchesForRouteChange();
    this.refreshEchStatusState();
    this.bumpMediaRecoveryEpoch();
    if (this.showWelcome || !this.appInForeground || this.lastHiddenAtMs > 0 || this.isAnyWebModalActive()) {
      return;
    }
    const needsRecovery: boolean =
      this.feedError.length > 0 ||
      this.feedChallenge ||
      this.hotError.length > 0 ||
      this.hotChallenge ||
      (this.activeTopicId > 0 && (this.topicError.length > 0 || this.topicChallenge)) ||
      (this.activeTab === 'profile' && this.currentUser !== null && !this.userBadgesLoaded);
    if (needsRecovery) {
      DiscourseClient.prepareForManualRecovery(false);
      this.recoverSingleVisibleSurface(true);
    }
  }

  private handleReadRecoveryCanary(): void {
    if (
      !this.appInForeground ||
      this.lastHiddenAtMs > 0 ||
      this.showWelcome ||
      this.isAnyWebModalActive() ||
      this.feedChallenge ||
      this.topicChallenge
    ) {
      return;
    }
    this.recoverSingleVisibleSurface(false);
  }

  private stopBackgroundUnreadProbe(): void {
    if (this.bgUnreadProbeTimerId >= 0) {
      clearTimeout(this.bgUnreadProbeTimerId);
      this.bgUnreadProbeTimerId = -1;
    }
    this.bgUnreadProbeDelayMs = 45000;
  }

  private scheduleNextBackgroundUnreadProbe(): void {
    if (this.bgUnreadProbeTimerId >= 0) {
      clearTimeout(this.bgUnreadProbeTimerId);
      this.bgUnreadProbeTimerId = -1;
    }
    if (
      this.appInForeground && this.lastHiddenAtMs === 0 ||
      !this.enableMessageNotifications ||
      this.currentUser === null ||
      !this.homeReadyForSession ||
      this.showWelcome ||
      this.isAnyWebModalActive()
    ) {
      return;
    }
    const waitMs: number = this.bgUnreadProbeDelayMs;
    this.bgUnreadProbeDelayMs = Math.min(300000, waitMs * 2);
    this.bgUnreadProbeTimerId = setTimeout(() => {
      this.bgUnreadProbeTimerId = -1;
      if (
        (this.appInForeground && this.lastHiddenAtMs === 0) ||
        !this.enableMessageNotifications ||
        this.currentUser === null ||
        !this.homeReadyForSession ||
        this.showWelcome ||
        this.isAnyWebModalActive()
      ) {
        return;
      }
      const nowMs: number = Date.now();
      if (
        !ArkWebApiBridge.shared().isBackgroundChallengeCooldownActive() &&
        DiscourseClient.getServerRateLimitUntilMs() <= nowMs
      ) {
        this.refreshUnreadNotificationsQuietly();
        this.refreshDirectChatUnread(false, true);
      }
      this.scheduleNextBackgroundUnreadProbe();
    }, waitMs);
  }

  private pruneTopicDetailCacheForBackground(): void {
    if (this.topicDetailUiCache.size <= 1) {
      return;
    }
    const keepId: number = this.activeTopicId;
    const kept: CachedTopicDetailEntry | undefined = keepId > 0 ? this.topicDetailUiCache.get(keepId) : undefined;
    this.topicDetailUiCache.clear();
    if (keepId > 0 && kept !== undefined) {
      this.topicDetailUiCache.set(keepId, kept);
    }
  }

  onPageHide(): void {
    this.updateOpenSeq++;
    this.lastHiddenAtMs = Date.now();
    this.stopForegroundPollTimers();
    this.pruneTopicDetailCacheForBackground();
    TopicLastViewedFloorStore.flushPendingPersist();
    this.bgUnreadProbeDelayMs = 45000;
    this.scheduleNextBackgroundUnreadProbe();
  }

  onPageShow(): void {
    this.stopBackgroundUnreadProbe();
    DiscourseClient.resumeNotificationReads();
    const nowMs: number = Date.now();
    const pausedMs: number = this.lastHiddenAtMs > 0 ? Math.max(0, nowMs - this.lastHiddenAtMs) : 0;
    this.lastHiddenAtMs = 0;
    this.startForegroundPollTimers();
    this.refreshAppAnnouncement(false);
    if (pausedMs > 0 && this.homeReadyForSession && !this.showWelcome && !this.showUpdateDialog &&
      AppUpdateManager.usesPreviewChannel()) {
      this.triggerUpdateCheck(false);
    }
    this.refreshEchStatusState();
    // Round 14 (🔴 #6): Always consume pending background renderer-exit recovery before early return.
    ArkWebApiBridge.shared().recoverPendingRendererExitIfNeeded();

    // An initial onPageShow can race cookie restoration and dispatch a second feed under the guest owner.
    if (!this.echReady || this.bootstrappingSeq === this.accountSessionSeq) {
      return;
    }
    // 对齐 Android v1.1.61 凭证恢复安全：若冷启时 Asset Store 因锁屏/瞬时故障未能读取凭证，切回前台自动重试恢复
    if ((this.sessionRestoreDeferred || SessionStore.isSessionRestoreIncomplete()) &&
      this.currentUser === null && !this.isAnyWebModalActive()) {
      this.startBootstrap();
      return;
    }
    if (pausedMs >= 15000) {
      // reapStaleRequests 内部已统一处理 >= 300s 休眠的去重重建，避免与 EntryAbility.onForeground 重复回收隐藏桥
      ArkWebApiBridge.shared().reapStaleRequests(pausedMs);
    }
    ArkWebApiBridge.shared().recoverPendingRendererExitIfNeeded();
    if (!HarmonyLindoWebViewHost.shared().isAsyncBridgeReady()) {
      ArkWebApiBridge.shared().ensureOriginLoaded();
    }
    if (!this.showWelcome && this.topics.length === 0 && !this.feedLoading && !this.feedChallenge && !this.isAnyWebModalActive()) {
      this.feedLoading = true;
      this.loadFeed(true, false);
    } else if (
      !this.showWelcome &&
      this.topics.length > 0 &&
      !this.feedLoading &&
      !this.feedRefreshing &&
      !this.feedChallenge &&
      !ArkWebApiBridge.shared().isBackgroundChallengeCooldownActive() &&
      !this.isAnyWebModalActive() &&
      this.lastFeedSyncedAtMs > 0 &&
      (nowMs - this.lastFeedSyncedAtMs) >= 90000
    ) {
      // 切回前台且已有列表时，走非破坏性新动态轮询，绝不强行重置滚动位置
      this.pollPendingNewTopicsOnce();
    }
    if (
      !this.showWelcome &&
      this.currentUser !== null &&
      !ArkWebApiBridge.shared().isBackgroundChallengeCooldownActive() &&
      !this.isAnyWebModalActive()
    ) {
      // 切回前台 10s 去重阈值 + 2s/2.5s 错峰延后，既能及时感知新消息，又避免切回瞬间 3 路齐射撞限流
      const sessSeq: number = this.accountSessionSeq;
      if (nowMs >= this.notifPollNextAllowedMs && (nowMs - this.lastNotifPollMs) >= 10000) {
        this.scheduleWarmupStep(2000, sessSeq, () => {
          const checkNow: number = Date.now();
          if (checkNow >= this.notifPollNextAllowedMs && (checkNow - this.lastNotifPollMs) >= 10000) {
            this.refreshUnreadNotificationsQuietly();
          }
        });
      }
      if ((nowMs - this.lastChatUnreadPollMs) >= 10000) {
        this.scheduleWarmupStep(2500, sessSeq, () => {
          if ((Date.now() - this.lastChatUnreadPollMs) >= 10000) {
            this.refreshDirectChatUnread();
          }
        });
      }
    }
  }

  aboutToDisappear(): void {
    HarmonyLindoWebViewHost.shared().unbindModalHandlers();
    this.updateOpenSeq++;
    this.accountSessionSeq += 1;
    this.pendingHomeSessionSeq = -1;
    TopicLastViewedFloorStore.flushPendingPersist();
    TopicLastViewedFloorStore.onPersist = null;
    ChatRuntimeStore.onPersist = null;
    DiscourseClient.setNotificationReadLedgerPersister(null);
    PinnedTopicsStore.onPersist = null;
    PinnedTopicsStore.onChanged = null;
    if (this.postVerifyUnreadTimerId >= 0) {
      clearTimeout(this.postVerifyUnreadTimerId);
      this.postVerifyUnreadTimerId = -1;
    }
    if (this.postVerifyAuxWakeTimerId >= 0) {
      clearTimeout(this.postVerifyAuxWakeTimerId);
      this.postVerifyAuxWakeTimerId = -1;
    }
    this.closeBrowseTags();
    ArkWebApiBridge.shared().setChallengeHandler(null);
    ArkWebApiBridge.shared().setLoopHintHandler(null);
    ArkWebApiBridge.shared().setSessionExpiredHandler(null);
    ArkWebApiBridge.shared().setColdChallengePauseTimingsHandler(null);
    DiagnosticLogger.setUiStateSnapshotProvider(null);
    DiscourseClient.setTopicReadFloorListener(null);
    EchGatewayBridge.setRouteChangedListener(null);
    if (this.unsubscribeReadRecovery !== null) {
      this.unsubscribeReadRecovery();
      this.unsubscribeReadRecovery = null;
    }
    BackNavigationBridge.clear();
    this.stopForegroundPollTimers();
    this.stopBackgroundUnreadProbe();
    this.clearWarmupTimers();
    if (this.refreshUpToDateTimerId >= 0) {
      clearTimeout(this.refreshUpToDateTimerId);
      this.refreshUpToDateTimerId = -1;
    }
    if (this.toastTimerId >= 0) {
      clearTimeout(this.toastTimerId);
      this.toastTimerId = -1;
    }
    if (this.updateNoticeTimerId >= 0) {
      clearTimeout(this.updateNoticeTimerId);
      this.updateNoticeTimerId = -1;
    }
  }

  private closeBrowseTags(): void {
    this.showBrowseTags = false;
  }

  onBackPress(): boolean {
    // 严格按屏幕真实 Z-order 从顶到底依次消费返回键，绝不越层误关底层浮层
    if (HarmonyLindoWebViewHost.shared().isBridgeModalVisible()) {
      if (BackNavigationBridge.tryDispatchAtLayer(110)) {
        return true;
      }
      HarmonyLindoWebViewHost.shared().noteModalDismissedByUser();
      return true;
    }
    if (this.pendingExternalAssessment !== null) {
      this.pendingExternalAssessment = null;
      return true;
    }
    if (this.showCloseAllTopicsConfirm) {
      this.showCloseAllTopicsConfirm = false;
      return true;
    }
    if (this.showUpdateDialog) {
      this.closeUpdateDialog();
      return true;
    }
    if (this.isAnyWebModalActive()) {
      if (BackNavigationBridge.tryDispatchAtLayer(100)) {
        return true;
      }
      this.handleCloseWebModal();
      return true;
    }
    if (this.showGuestGuide) {
      this.showGuestGuide = false;
      return true;
    }
    if (this.showAppIconPage) {
      this.showAppIconPage = false;
      return true;
    }
    if (this.showQrSheet) {
      this.showQrSheet = false;
      this.qrNeedsVerify = false;
      this.pendingQrRawAfterVerify = '';
      this.qrAutoRetriedAfterVerify = false;
      return true;
    }
    if (this.showAccountSwitcher) {
      if (BackNavigationBridge.tryDispatchAtLayer(55)) {
        return true;
      }
      this.showAccountSwitcher = false;
      return true;
    }
    if (this.lightboxImages.length > 0) {
      if (BackNavigationBridge.tryDispatchAtLayer(80)) {
        return true;
      }
      this.lightboxImages = [];
      return true;
    }
    if (this.showComposer) {
      if (BackNavigationBridge.tryDispatchAtLayer(70)) {
        return true;
      }
      this.showComposer = false;
      this.syncLocalMetrics();
      return true;
    }
    if (this.inspectUsername.length > 0 && !this.userCardPausedForTopic) {
      if (BackNavigationBridge.tryDispatchAtLayer(60)) {
        return true;
      }
      this.inspectUsername = '';
      return true;
    }
    if (this.showNativeChatPanel && !this.chatPausedForTopic) {
      if (BackNavigationBridge.tryDispatchAtLayer(52)) {
        return true;
      }
      this.showNativeChatPanel = false;
      this.nativeChatChannelId = 0;
      this.nativeChatPeerHint = '';
      this.chatNudgeSignal += 1;
      return true;
    }
    if (this.communityDirectoryMode !== 'none') {
      if (BackNavigationBridge.tryDispatchAtLayer(51)) {
        return true;
      }
      this.communityDirectoryMode = 'none';
      return true;
    }
    if (this.showGlobalSearch) {
      this.showGlobalSearch = false;
      this.searchPausedForTopic = false;
      this.searchSessionMounted = false;
      return true;
    }
    if (this.showPinnedTopicsSheet && !this.pinnedSheetPausedForTopic) {
      this.showPinnedTopicsSheet = false;
      this.pinnedSheetPausedForTopic = false;
      return true;
    }
    // 优先处理阅读器内部打开的子抽屉与弹窗（layer 20），避免在窄屏从书签/历史打开帖子时误穿透关掉底层 Tab 子页
    if (this.isReaderPaneVisible() && BackNavigationBridge.tryDispatchAtLayer(20)) {
      return true;
    }
    if (this.showBrowseTags) {
      this.closeBrowseTags();
      return true;
    }
    if (!this.isWideSplitLayout() && this.mobileShowingDetail && this.activeTopicId > 0) {
      if (this.popTopicBackStack()) {
        return true;
      }
      this.clearActiveTopicReader();
      this.readerClosedByUser = true;
      this.syncLocalMetrics();
      if (this.userCardPausedForTopic && this.inspectUsername.length > 0) {
        this.userCardPausedForTopic = false;
      }
      if (this.searchPausedForTopic) {
        this.showGlobalSearch = true;
        this.searchPausedForTopic = false;
      }
      if (this.pinnedSheetPausedForTopic) {
        this.showPinnedTopicsSheet = true;
        this.pinnedSheetPausedForTopic = false;
      }
      if (this.chatPausedForTopic) {
        this.chatPausedForTopic = false;
      }
      return true;
    }
    if (this.isWideSplitLayout() && this.activeTab === 'home' && !this.readerCollapsed && this.activeTopicId > 0) {
      if (this.popTopicBackStack()) {
        return true;
      }
    }
    // 仅派发当前活跃 Tab 内部打开的子抽屉与弹窗（messages -> layer 11, profile -> layer 10）
    if (this.activeTab === 'messages' && BackNavigationBridge.tryDispatchAtLayer(11)) {
      return true;
    }
    if (this.activeTab === 'profile' && BackNavigationBridge.tryDispatchAtLayer(10)) {
      return true;
    }
    if (this.activeTab === 'home' && BackNavigationBridge.tryDispatchAtLayer(9)) {
      return true;
    }
    if (this.isWideSplitLayout()) {
      if (this.feedCollapsed) {
        this.feedCollapsed = false;
        return true;
      }
      if (this.readerCollapsed && (this.activeTopicId > 0 || this.readerManuallyCollapsed)) {
        this.readerCollapsed = false;
        this.readerManuallyCollapsed = false;
        return true;
      }
    }
    if (this.activeTab !== 'home') {
      this.activeTab = 'home';
      return true;
    }
    if (!this.showWelcome) {
      const now: number = Date.now();
      if (now - this.lastRootBackPressMs > 2000) {
        this.lastRootBackPressMs = now;
        this.showToast('再按一次退出 Lindo');
        return true;
      }
    }
    return false;
  }

  private windowSupportsWideLayout(): boolean {
    return shouldUseWideSplitLayout(this.windowWidthVp, this.windowHeightVp);
  }

  private isWideSplitLayout(): boolean {
    return this.wideSplitEnabled && this.windowSupportsWideLayout();
  }

  private usableContentWidthVp(): number {
    return Math.max(300, this.windowWidthVp - this.leftAvoidVp - this.rightAvoidVp);
  }

  private computedLeftPaneWidthVp(): number {
    return computeSplitPaneLeftWidthVp(this.usableContentWidthVp(), this.splitFraction);
  }

  private computedRightPaneWidthVp(): number {
    if (!this.isWideSplitLayout()) {
      return this.usableContentWidthVp();
    }
    if (this.feedCollapsed) {
      return Math.min(CENTERED_READER_MAX_WIDTH_VP, this.usableContentWidthVp());
    }
    return Math.max(280, this.usableContentWidthVp() - this.computedLeftPaneWidthVp() - 1);
  }

  private handlePaneShortcut(event: KeyEvent): boolean {
    if (event.keyCode === KeyCode.KEYCODE_META_LEFT || event.keyCode === KeyCode.KEYCODE_META_RIGHT) {
      this.metaHeld = event.type === KeyType.Down;
      return false;
    }
    if (event.type !== KeyType.Down || this.keyboardHeightVp > 0 || !this.isWideSplitLayout() || this.activeTab !== 'home' ||
      this.showComposer || this.showGlobalSearch || this.showNativeChatPanel || this.readerModalOverlayActive ||
      this.showBrowseTags || this.showPinnedTopicsSheet || this.showQrSheet || this.showUpdateDialog || this.isAnyWebModalActive() ||
      (!this.metaHeld && !event.getModifierKeyState?.(['Ctrl'])) || event.getModifierKeyState?.(['Alt']) ||
      event.getModifierKeyState?.(['Shift'])) {
      return false;
    }
    if (event.keyCode === KeyCode.KEYCODE_DPAD_LEFT) {
      if (this.readerCollapsed) {
        this.readerCollapsed = false;
        this.readerManuallyExpanded = true;
        this.readerManuallyCollapsed = false;
      } else if (this.activeTopicId > 0) {
        this.feedCollapsed = true;
      }
    } else if (event.keyCode === KeyCode.KEYCODE_DPAD_RIGHT) {
      if (this.feedCollapsed) {
        this.feedCollapsed = false;
      } else {
        this.readerCollapsed = true;
        this.readerManuallyExpanded = false;
        this.readerManuallyCollapsed = true;
        this.readerActionsWidthVp = 0;
      }
    } else {
      return false;
    }
    return true;
  }

  private isWideHomeDualPaneVisible(): boolean {
    return this.isWideSplitLayout() && this.activeTab === 'home' && !this.feedCollapsed && !this.readerCollapsed;
  }

  private isReaderPaneVisible(): boolean {
    if (this.isWideSplitLayout()) {
      return this.activeTab === 'home' && !this.readerCollapsed;
    }
    return this.mobileShowingDetail && this.activeTopicId > 0;
  }

  private isPrimaryTabPaneVisible(): boolean {
    if (this.isWideSplitLayout()) {
      return true;
    }
    return !(this.mobileShowingDetail && this.activeTopicId > 0);
  }

  private primaryPaneWidthValue(): Length {
    if (this.isWideSplitLayout() && this.activeTab === 'home' && !this.readerCollapsed) {
      return this.feedCollapsed ? 0 : this.computedLeftPaneWidthVp();
    }
    return '100%';
  }

  private primaryInnerWidthValue(): Length {
    if (this.isWideSplitLayout() && this.activeTab === 'home' && !this.readerCollapsed) {
      return this.computedLeftPaneWidthVp();
    }
    return '100%';
  }

  private shouldShowFloatingBottomNav(): boolean {
    if (this.keyboardHeightVp > 0) {
      return false;
    }
    if (!this.isWideSplitLayout() && this.mobileShowingDetail && this.activeTopicId > 0) {
      return false;
    }
    if (this.activeTab === 'profile' && this.profileSubOverlayActive) {
      return false;
    }
    if (this.activeTab === 'messages' && this.messagesSubOverlayActive) {
      return false;
    }
    if (this.isReaderPaneVisible() && this.readerModalOverlayActive) {
      return false;
    }
    if (this.showPinnedTopicsSheet || this.communityDirectoryMode !== 'none') {
      return false;
    }
    if (this.focusScrollAutoHide && this.activeTab === 'home' && !this.homeFocusChromeVisible && this.topics.length > 0) {
      return false;
    }
    return true;
  }

  private effectiveDockTrailingWidthVp(): number {
    if (this.isWideSplitLayout() && this.isReaderPaneVisible() && this.activeTopicDetail !== null &&
      !this.stacksReaderAboveDock()) {
      const readerRightInset: number = this.feedCollapsed
        ? Math.max(0, (this.usableContentWidthVp() - CENTERED_READER_MAX_WIDTH_VP) / 2) : 0;
      return Math.max(240, this.readerActionsWidthVp) + readerRightInset;
    }
    return 0;
  }

  private stacksReaderAboveDock(): boolean {
    return this.isWideSplitLayout() && this.isReaderPaneVisible() && this.activeTopicDetail !== null &&
      this.usableContentWidthVp() < WIDE_LANDSCAPE_MIN_WIDTH_VP;
  }

  private rootDockClearanceVp(): number {
    return floatingDockClearanceVp(this.bottomAvoidVp,
      this.palette.isLightweight && this.effectiveDockTrailingWidthVp() === 0);
  }

  private splitFeedDockClearanceVp(): number {
    return this.isWideHomeDualPaneVisible() && this.activeTopicDetail !== null && this.shouldShowFloatingBottomNav()
      ? this.rootDockClearanceVp() : 0;
  }

  private onWindowGeometryChanged(): void {
    const nowWide: boolean = this.isWideSplitLayout();
    if (nowWide === this.prevWideSplitState) {
      return;
    }
    this.prevWideSplitState = nowWide;
    if (nowWide) {
      // 窄屏 -> 宽屏（如折叠屏展开）：正在阅读的帖子无缝并入右侧分栏并切回 HOME，对齐 Android LinDoApp.kt:2997-3002
      if (this.mobileShowingDetail && this.activeTopicId > 0 && this.activeTab !== 'home') {
        this.activeTab = 'home';
      }
      if (this.searchPausedForTopic && !this.showGlobalSearch) {
        this.searchPausedForTopic = false;
      }
      if (this.pinnedSheetPausedForTopic && !this.showPinnedTopicsSheet) {
        this.pinnedSheetPausedForTopic = false;
      }
      if (this.activeTopicId > 0) {
        this.readerCollapsed = false;
        this.readerManuallyCollapsed = false;
      } else if (!this.autoOpenFirstTopic && !this.readerManuallyExpanded) {
        this.readerCollapsed = true;
      }
      this.tryAutoOpenFirstTopicIfEligible();
    } else {
      // 宽屏 -> 窄屏（如折叠屏合盖或进入分屏）：复位折叠栏态，若当前为主动打开的帖子则保留在全屏阅读器中
      this.feedCollapsed = false;
      this.readerCollapsed = false;
      this.readerManuallyCollapsed = false;
      this.draggingSplitter = false;
    }
  }

  private tryAutoOpenFirstTopicIfEligible(): void {
    if (
      this.isWideSplitLayout() &&
      !this.readerCollapsed &&
      this.autoOpenFirstTopic &&
      this.activeTopicId <= 0 &&
      !this.readerClosedByUser &&
      this.topics.length > 0
    ) {
      let candidate: TopicSummary | null = null;
      for (let i = 0; i < this.topics.length; i++) {
        const t: TopicSummary = this.topics[i];
        if (t.pinned) {
          continue;
        }
        if (this.currentUser === null && t.categoryId > 0) {
          const cat: CategoryMeta | undefined = DiscourseClient.getCategoryById(t.categoryId);
          if (cat !== undefined && cat.readRestricted) {
            continue;
          }
        }
        candidate = t;
        break;
      }
      if (candidate !== null) {
        this.openTopic(candidate.id, 0, false, false, false, true);
      }
    }
  }

  private currentFontScale(): number {
    return FONT_SCALE_PRESETS[this.fontScaleIndex] ?? 1.0;
  }

  private rebuildPalette(): void {
    const isDark: boolean = this.appearanceMode === 'dark' ||
      (this.appearanceMode === 'system' && this.systemDark);
    this.enableAnimations = !this.lightweight;
    this.heavyEffectsEnabled = this.animationPreference && !this.lightweight;
    this.palette = buildLinDoPalette(isDark, this.themeKey, this.lightweight, this.colorSchemePreset);
    AppStorage.setOrCreate<boolean>(LIGHTWEIGHT_STYLE_KEY, this.lightweight);
    AppStorage.setOrCreate<boolean>(HEAVY_EFFECTS_ENABLED_KEY, this.heavyEffectsEnabled);
    AppStorage.setOrCreate<boolean>(APP_STORAGE_BRIDGE_MASK_DARK, isDark);
    EntryAbility.syncSystemBarForDarkMode(isDark);
  }

  private hasFullScreenOverlayCoveringDock(): boolean {
    return this.inspectUsername.length > 0 ||
      (this.showNativeChatPanel && !this.chatPausedForTopic) ||
      (this.showGlobalSearch && !this.searchPausedForTopic) ||
      this.showComposer ||
      this.lightboxImages.length > 0 ||
      this.isAnyWebModalActive() ||
      this.showAccountSwitcher ||
      this.showQrSheet ||
      this.showAppIconPage;
  }

  private toastBottomOffsetVp(): number {
    if (this.keyboardHeightVp > 0) {
      return 16;
    }
    if (this.hasFullScreenOverlayCoveringDock() || !this.shouldShowFloatingBottomNav()) {
      return Math.max(24, this.bottomAvoidVp + 20);
    }
    return floatingDockClearanceVp(this.bottomAvoidVp, this.palette.isLightweight) +
      (this.sessionExpiredBannerUser.length > 0 && this.currentUser === null ? 60 : 10);
  }

  private showToast(message: string): void {
    const clean: string = message.trim();
    if (clean.length === 0) {
      return;
    }
    if (this.toastTimerId >= 0) {
      clearTimeout(this.toastTimerId);
      this.toastTimerId = -1;
    }
    this.toastBanner = clean;
    const durationMs: number = (clean.startsWith('已复制') || clean.startsWith('已保存')) ? 2200 : 2600;
    this.toastTimerId = setTimeout(() => {
      this.toastBanner = '';
      this.toastTimerId = -1;
    }, durationMs);
  }

  private syncPinnedTopicsOwner(forceReload: boolean = false): void {
    const owner: string = this.currentUser !== null ? this.currentUser.username : '';
    const scopeKey: string = SessionStore.getActiveAccountScopeKey(owner);
    if (forceReload || scopeKey !== this.activePinnedOwnerKey) {
      this.activePinnedOwnerKey = scopeKey;
      PinnedTopicsStore.restore(SessionStore.loadPinnedTopicsRaw(owner));
    }
  }

  private isTopicIdPinned(topicId: number): boolean {
    if (topicId <= 0) {
      return false;
    }
    for (let i = 0; i < this.pinnedTopics.length; i++) {
      if (this.pinnedTopics[i].topicId === topicId) {
        return true;
      }
    }
    return false;
  }

  private resolveOpAvatarFromDetailOrKnown(detail: TopicDetail | null, topicId: number,
    authorUsername: string): string {
    const authorKey: string = authorUsername.trim().toLowerCase();
    if (authorKey.length === 0) {
      return '';
    }
    if (detail !== null) {
      for (let i = 0; i < detail.posts.length; i++) {
        const post = detail.posts[i];
        if (post.postNumber === 1 && post.username.trim().toLowerCase() === authorKey &&
          post.avatarTemplate.trim().length > 0) {
          return post.avatarTemplate.trim();
        }
      }
    }
    const known: TopicSummary | null = this.findKnownTopicSummary(topicId);
    return known !== null && known.originalPoster.username.trim().toLowerCase() === authorKey
      ? known.originalPoster.avatarTemplate.trim()
      : '';
  }

  private syncPinnedTopicMetadataFromDetail(detail: TopicDetail | null): void {
    if (detail === null || detail.id <= 0 || !PinnedTopicsStore.isPinned(detail.id)) {
      return;
    }
    const cat: CategoryMeta | undefined = detail.categoryId > 0
      ? DiscourseClient.getCategoryById(detail.categoryId)
      : undefined;
    const opAuthor: string = detail.opUsername.trim().length > 0
      ? detail.opUsername.trim()
      : (detail.posts.length > 0 && detail.posts[0].postNumber === 1 ? detail.posts[0].username.trim() : '');
    PinnedTopicsStore.updateMetadataIfPinned(
      detail.id,
      detail.title,
      detail.categoryName,
      detail.categoryColorHex,
      cat !== undefined && cat.readRestricted,
      detail.tags,
      opAuthor,
      this.resolveOpAvatarFromDetailOrKnown(detail, detail.id, opAuthor),
      opAuthor.length > 0
    );
  }

  private togglePinActiveTopic(): void {
    const tid: number = this.activeTopicDetail !== null ? this.activeTopicDetail.id : this.activeTopicId;
    if (tid <= 0) {
      return;
    }
    const detail: TopicDetail | null = this.activeTopicDetail;
    const known: TopicSummary | null = this.findKnownTopicSummary(tid);
    const title: string = detail !== null && detail.title.trim().length > 0
      ? detail.title
      : (known !== null ? known.title : ('话题 #' + tid.toString()));
    const catId: number = detail !== null && detail.categoryId > 0
      ? detail.categoryId
      : (known !== null ? known.categoryId : 0);
    const cat: CategoryMeta | undefined = catId > 0 ? DiscourseClient.getCategoryById(catId) : undefined;
    const catName: string = detail !== null && detail.categoryName.trim().length > 0
      ? detail.categoryName
      : (known !== null ? known.categoryName : '');
    const catColor: string = detail !== null && detail.categoryColorHex.trim().length > 0
      ? detail.categoryColorHex
      : (known !== null ? known.categoryColorHex : '');
    const tags: string[] = detail !== null && detail.tags.length > 0
      ? detail.tags
      : (known !== null ? known.tags : []);
    const authorUsername: string = detail !== null && detail.opUsername.trim().length > 0
      ? detail.opUsername.trim()
      : (known !== null ? known.originalPoster.username.trim() : '');
    const avatarTemplate: string = this.resolveOpAvatarFromDetailOrKnown(detail, tid, authorUsername);
    const nowPinned: boolean = PinnedTopicsStore.toggle(
      tid,
      title,
      catName,
      Date.now(),
      catColor,
      cat !== undefined && cat.readRestricted,
      tags,
      authorUsername,
      avatarTemplate
    );
    this.showToast(nowPinned ? '已固定帖子' : '已取消固定');
  }

  private syncLocalMetrics(): void {
    const owner: string = this.currentUser !== null ? this.currentUser.username : '';
    SessionStore.setActiveReadHistoryOwner(owner);
    this.syncPinnedTopicsOwner();
    const history: ReadHistoryEntry[] = SessionStore.loadReadHistory(owner);
    const ids: number[] = [];
    for (let i = 0; i < history.length; i++) {
      ids.push(history[i].topicId);
    }
    this.visitedTopicIds = ids;
    this.historyCount = history.length;
    this.draftCount = SessionStore.loadDrafts(owner).length;
  }

  private hydrateCachedStateSync(): StoredPreferencesSnapshot {
    const snap: StoredPreferencesSnapshot = SessionStore.loadPreferences();
    this.appearanceMode = snap.appearance;
    this.themeKey = snap.themeKey;
    this.colorSchemePreset = snap.colorSchemePreset;
    this.browseOnGuestStartup = snap.guestChoice === 'browse';
    this.fontScaleIndex = snap.fontScaleIndex;
    this.isCompactFeed = snap.isCompactFeed;
    this.wideSplitEnabled = snap.wideSplitEnabled;
    this.splitFraction = snap.splitFraction;
    this.animationPreference = snap.enableAnimations;
    this.lightweight = snap.lightweight;
    this.showHomeMotto = snap.showHomeMotto;
    this.defaultFeedSort = snap.defaultFeedSort;
    this.autoOpenFirstTopic = snap.autoOpenFirstTopic;
    this.keepOpenTopics = false;
    this.rememberReadingFloor = snap.rememberReadingFloor;
    this.flatPostStreamLayout = snap.flatPostStreamLayout;
    this.expandFloorRepliesByDefault = snap.expandFloorRepliesByDefault;
    this.showExactPostTime = snap.showExactPostTime;
    this.compactAdjacentReplyQuote = snap.compactAdjacentReplyQuote;
    this.quickImmersiveReader = snap.quickImmersiveReader;
    this.defaultImmersiveReader = snap.defaultImmersiveReader;
    this.quickSilentBookmark = snap.quickSilentBookmark;
    this.showPostSignatures = snap.showPostSignatures;
    this.playAnimatedSignatures = snap.playAnimatedSignatures;
    this.readerFontFamily = snap.readerFontFamily;
    this.readerFontStep = snap.readerFontStep;
    this.readerWidthMode = snap.readerWidthMode;
    this.readerPaperMode = snap.readerPaperMode;
    this.lockPhonePortrait = snap.lockPhonePortrait;
    this.floatingRefreshButton = snap.floatingRefreshButton;
    this.floatingRefreshOnRight = snap.floatingRefreshOnRight;
    this.floatingRefreshYRatio = snap.floatingRefreshYRatio;
    this.verticalFloorScrubber = snap.verticalFloorScrubber;
    this.openExternalLinksInAppTab = snap.openExternalLinksInAppTab;
    this.pendingFeedNewTopicsOnly = snap.pendingFeedNewTopicsOnly;
    this.showFeedCreatedTime = snap.showFeedCreatedTime;
    this.showFeedBookmarkBadge = snap.showFeedBookmarkBadge;
    this.showFeedTopicExcerpt = snap.showFeedTopicExcerpt;
    this.hideAvatars = snap.hideAvatars;
    this.focusScrollAutoHide = snap.focusScrollAutoHide;
    this.homeFocusChromeVisible = true;
    AppStorage.setOrCreate<boolean>(HIDE_AVATARS_ENABLED_KEY, snap.hideAvatars);
    AppStorage.setOrCreate<boolean>(FOCUS_SCROLL_AUTO_HIDE_KEY, snap.focusScrollAutoHide);
    this.enableMessageNotifications = snap.enableMessageNotifications;
    EntryAbility.syncPreferredOrientation(snap.lockPhonePortrait);
    this.navOrderCsv = snap.navOrder;
    this.parsedNavOrder = parseNavOrder(snap.navOrder);
    this.discoverSectionOrderCsv = snap.discoverSectionOrder;
    this.parsedDiscoverSectionOrder = parseDiscoverSectionOrder(snap.discoverSectionOrder);
    this.appIconArtwork = normalizeAppIconArtwork(snap.appIconArtwork);
    this.appIconBg = normalizeAppIconBg(snap.appIconBg, this.appIconArtwork);
    this.echRoutingMode = snap.echRoutingMode;
    this.echActiveRouteLabel = EchGatewayBridge.getStatusSubtitle();
    if (snap.lastUsername.trim().length > 0) {
      SessionStore.setActiveReadHistoryOwner(snap.lastUsername);
    }
    this.rebuildPalette();
    this.syncLocalMetrics();
    if (this.categories.length === 0) {
      const cachedCatsRaw: string = SessionStore.loadCategoriesSnapshot();
      if (cachedCatsRaw.length > 0) {
        const hydrated: CategoryMeta[] = DiscourseClient.hydrateCachedCategories(cachedCatsRaw);
        if (hydrated.length > 0) {
          this.categories = hydrated;
        }
      }
    }
    if (snap.lastUsername.length > 0 || snap.guestEntered || ArkWebApiBridge.shared().hasAuthCookie()) {
      this.showWelcome = false;
      if (this.topics.length === 0) {
        this.feedLoading = true;
      }
    }
    return snap;
  }

  private async bootstrapApp(startupSeq: number): Promise<void> {
    const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    await SessionStore.init(ctx);
    EchImageCache.initIfNeeded(ctx);
    await SessionStore.whenReady();
    if (startupSeq !== this.accountSessionSeq) {
      return;
    }
    TopicLastViewedFloorStore.restore(SessionStore.loadLastViewedFloors());
    const savedChatLedger: string = SessionStore.loadChatReadLedger();
    if (savedChatLedger.length > 0 && !ChatRuntimeStore.restoreReadLedger(savedChatLedger)) {
      DiagnosticLogger.warn('STORAGE', 'Startup', 'Failed to restore chat read ledger');
    }
    const savedNotifLedger: string = SessionStore.loadNotificationReadLedger();
    if (savedNotifLedger.length > 0 && !DiscourseClient.restoreNotificationReadLedger(savedNotifLedger)) {
      DiagnosticLogger.warn('STORAGE', 'Startup', 'Failed to restore notification read ledger');
    }
    const trustedHosts: string[] = SessionStore.loadTrustedExternalHosts();
    for (let i = 0; i < trustedHosts.length; i++) {
      LinuxDoSiteRules.rememberTrustedExternalHost(trustedHosts[i]);
    }
    const snap: StoredPreferencesSnapshot = this.hydrateCachedStateSync();
    void reconcilePendingDesktopIconReset(
      () => SessionStore.hasPendingDesktopIconReset(),
      () => SessionStore.clearPendingDesktopIconReset()
    );
    this.syncPinnedTopicsOwner(true);
    await EchGatewayBridge.initializeAndApply(ctx);
    if (startupSeq !== this.accountSessionSeq) {
      return;
    }
    this.refreshEchStatusState();
    await ArkWebApiBridge.shared().prepareStartupBrowser();
    if (startupSeq !== this.accountSessionSeq) {
      return;
    }
    const accounts: SavedAccountEntry[] = await SessionStore.loadSavedAccounts();

    // P1-B2: 若上次「添加账号」中途闪退/被杀进程，启动时自动恢复备份会话凭证
    const crashBackupCookies: string = await SessionStore.loadPendingAddAccountBackupCookies();
    if (startupSeq !== this.accountSessionSeq) {
      return;
    }
    this.savedAccounts = accounts;
    if (crashBackupCookies.length > 0) {
      if (!ArkWebApiBridge.shared().hasAuthCookie()) {
        DiagnosticLogger.info('AUTH', 'Bootstrap', 'Restoring interrupted add-account backup cookies');
        await ArkWebApiBridge.shared().applyAccountCookies(crashBackupCookies);
      }
      await SessionStore.clearPendingAddAccountBackupCookies();
    }

    if (startupSeq !== this.accountSessionSeq) {
      return;
    }
    const restoredCookies: boolean = await ArkWebApiBridge.shared().restoreAuthCookiesFromStore();
    if (startupSeq !== this.accountSessionSeq) {
      return;
    }
    const hasCookie: boolean = restoredCookies || ArkWebApiBridge.shared().hasAuthCookie();
    this.sessionRestoreDeferred = !hasCookie && SessionStore.isSessionRestoreIncomplete();
    // A remembered username does not prove authorization. Keep protected
    // credentials intact and postpone guest/sign-in actions while storage is unavailable.
    this.showWelcome = this.sessionRestoreDeferred || (!hasCookie && !snap.guestEntered);
    if (this.topics.length === 0) {
      this.feedLoading = !this.showWelcome;
    }
    if (this.sessionRestoreDeferred) {
      return;
    }
    if (this.pendingDeepLink.length > 0) {
      this.onIncomingDeepLinkChanged();
    }
    if (this.topics.length === 0) {
      this.feedSort = this.resolveStartupFeedSort(this.defaultFeedSort, hasCookie);
    }
    if (hasCookie) {
      // C7: Hydrate Rust BridgeEngine with HUKS-restored cookies before firing initial authenticated requests.
      HarmonyLindoWebViewHost.shared().syncHostSessionAuth(
        true,
        SessionStore.loadLastUsername().trim(),
        0,
        ArkWebApiBridge.shared().getSessionGen()
      );
      await this.refreshSessionAndInitialData();
    } else if (!this.showWelcome) {
      await this.loadFeed(true, false);
    }
  }

  private restoreOrClearFloorsForUsername(username: string): void {
    const cleanLower: string = username.trim().toLowerCase();
    let restoredFloors: string = '';
    if (cleanLower.length > 0) {
      for (let i = 0; i < this.savedAccounts.length; i++) {
        if (this.savedAccounts[i].username.toLowerCase() === cleanLower) {
          restoredFloors = this.savedAccounts[i].lastViewedFloors;
          break;
        }
      }
    }
    if (restoredFloors.length > 0) {
      TopicLastViewedFloorStore.restore(restoredFloors);
      SessionStore.saveLastViewedFloors(restoredFloors);
    } else {
      TopicLastViewedFloorStore.clear(true);
    }
  }

  private async persistCurrentUserAccount(profile: CurrentUserProfile): Promise<void> {
    const bridge = ArkWebApiBridge.shared();
    if (!bridge.matchesAccount(profile.username, bridge.getSessionGen())) {
      return;
    }
    const cookies: string = bridge.getAuthCookiePair();
    if (cookies.length === 0) {
      return;
    }
    TopicLastViewedFloorStore.flushPendingPersist();
    const entry: SavedAccountEntry = new SavedAccountEntry();
    entry.username = profile.username;
    entry.displayName = profile.displayName;
    entry.avatarTemplate = profile.avatarTemplate;
    entry.trustLevel = profile.trustLevel;
    entry.primaryGroupName = profile.primaryGroupName;
    entry.cookies = cookies;
    entry.lastViewedFloors = TopicLastViewedFloorStore.exportEncoded();
    entry.savedAtMs = Date.now();
    entry.needsLogin = false;
    try {
      await SessionStore.upsertSavedAccount(entry);
    } catch (_) {
      this.showToast('未能安全保存账号，请稍后再试');
      return;
    }
    this.savedAccounts = await SessionStore.loadSavedAccounts();
  }

  private schedulePostHomeWarmup(sessSeq: number): void {
    this.clearWarmupTimers();
    // 对齐 Android v1.1.61 启动克制：仅在首页首屏成功加载 (`homeReadyForSession`) 后再错峰执行后台预热，避免冷启多请求抢跑触发 429
    this.scheduleWarmupStep(700, sessSeq, () => {
      this.loadCategories(true).then(() => {
        if (sessSeq === this.accountSessionSeq && this.topics.length > 0) {
          this.topics = DiscourseClient.backfillTopicCategories(this.topics);
        }
      });
    });
    this.scheduleWarmupStep(1600, sessSeq, () => {
      this.triggerUpdateCheck(false);
      if (this.currentUser !== null) {
        this.loadUserBadges(this.currentUser.username, true);
      }
    });
    this.scheduleWarmupStep(2800, sessSeq, () => {
      if (this.currentUser !== null && !this.notificationsInitialized) {
        this.refreshUnreadNotificationsQuietly();
      }
    });
    this.scheduleWarmupStep(4400, sessSeq, () => {
      if (!this.hotInitialized && !this.hotLoading) {
        this.loadHotTopics(false);
      }
    });
    this.scheduleWarmupStep(1500, sessSeq, () => {
      if (this.currentUser !== null) {
        this.refreshDirectChatUnread();
      }
    });
    this.scheduleWarmupStep(4500, sessSeq, () => {
      DiscourseClient.fetchSiteEmojis();
    });
  }

  // Keep the initial session read behind a successful home read, including manual
  // recovery after a challenged cold start. Never consume another account's request.
  private bootstrappingSeq: number = -1;
  private pendingHomeSessionSeq: number = -1;
  private coldFeedRecoveryAvailable: boolean = true;

  private async refreshSessionAndInitialData(sessionFirst: boolean = false): Promise<void> {
    this.clearWarmupTimers();
    this.homeReadyForSession = false;
    const sessSeq: number = this.accountSessionSeq;
    // 冷启动用首页作为首个请求，避免验证时并发请求 session。显式登录、切号和关注列表必须先确认账号。
    this.pendingHomeSessionSeq = -1;
    if (!sessionFirst && !this.showWelcome && !this.pendingWebLoginFloorSync && this.feedSort !== 'follow') {
      this.pendingHomeSessionSeq = sessSeq;
      await this.loadFeed(true, false);
      return;
    }
    await this.finishInitialSession(sessSeq, true);
  }

  private async finishInitialSession(
    sessSeq: number,
    loadAfterSession: boolean,
    coldStartConfirmRetried: boolean = false
  ): Promise<void> {
    const userRes: ApiResult<CurrentUserProfile> = await DiscourseClient.fetchCurrentUser();
    if (sessSeq !== this.accountSessionSeq) {
      return;
    }
    if (userRes.ok && userRes.data !== null) {
      if (this.pendingWebLoginFloorSync) {
        this.pendingWebLoginFloorSync = false;
        this.savedAccounts = await SessionStore.loadSavedAccounts();
        if (sessSeq !== this.accountSessionSeq) {
          return;
        }
        this.restoreOrClearFloorsForUsername(userRes.data.username);
      }
      this.currentUser = userRes.data;
      this.hydrateCachedUserBadges(userRes.data.username);
      this.sessionExpiredBannerUser = '';
      HarmonyLindoWebViewHost.shared().syncHostSessionAuth(
        true,
        userRes.data.username,
        userRes.data.id,
        ArkWebApiBridge.shared().getSessionGen()
      );
      SessionStore.saveLastUsername(userRes.data.username);
      SessionStore.setActiveReadHistoryOwner(userRes.data.username);
      this.syncLocalMetrics();
      await this.persistCurrentUserAccount(userRes.data);
      if (sessSeq !== this.accountSessionSeq) {
        return;
      }
      if (loadAfterSession || this.showWelcome) {
        this.feedLoading = true;
        this.feedInitialized = false;
        this.showWelcome = false;
        await this.loadFeed(true, false);
      }
    } else if (userRes.challengeRequired) {
      this.feedChallenge = true;
      if (this.topics.length === 0 && this.feedError.length === 0) {
        this.feedError = '需要完成站点安全验证';
      }
      if (loadAfterSession && !this.showWelcome) {
        this.feedLoading = false;
        this.feedRefreshing = false;
        this.pendingHomeSessionSeq = sessSeq;
      }
    } else if (userRes.authRequired) {
      const bridge: ArkWebApiBridge = ArkWebApiBridge.shared();
      const lastUser: string = SessionStore.loadLastUsername().trim();
      const hadAuthSignal: boolean = (userRes.status === 404 || userRes.status === 403) &&
        (bridge.hasAuthCookie() || lastUser.length > 0);
      if (hadAuthSignal && !coldStartConfirmRetried) {
        const genSnap: number = bridge.getSessionGen();
        const verdict: 'alive' | 'expired' | 'unknown' =
          await bridge.confirmColdStartExpiryOrRecover(genSnap, lastUser);
        if (sessSeq !== this.accountSessionSeq) {
          return;
        }
        if (verdict === 'alive') {
          await this.finishInitialSession(sessSeq, loadAfterSession, true);
          return;
        }
        if (verdict === 'unknown') {
          DiagnosticLogger.info(
            'AUTH',
            'Startup',
            'Deferred cold-start authRequired (inconclusive confirmation; preserving session for next sync)'
          );
          this.pendingHomeSessionSeq = sessSeq;
          if (loadAfterSession && !this.showWelcome) {
            await this.loadFeed(true, false);
          }
          return;
        }
      }
      DiagnosticLogger.warn(
        'AUTH',
        'Startup',
        'Cold-start /session/current.json confirmed authRequired (status=' + String(userRes.status) +
          ', hasCookie=' + (bridge.hasAuthCookie() ? '1' : '0') +
          ', lastUser=' + (lastUser.length > 0 ? DiagnosticLogger.secretTag('user', lastUser) : 'none') + ')'
      );
      this.currentUser = null;
      HarmonyLindoWebViewHost.shared().syncHostSessionAuth(
        false,
        '',
        0,
        bridge.getSessionGen()
      );
      if (loadAfterSession && !this.showWelcome) {
        await this.loadFeed(true, false);
      }
    } else if (loadAfterSession && !this.showWelcome) {
      await this.loadFeed(true, false);
    }

    if (sessSeq !== this.accountSessionSeq) {
      return;
    }
    // A successful feed read can be followed by a transient session failure.
    // Keep the next successful feed refresh eligible to confirm the same account.
    if (!userRes.ok && !userRes.authRequired && ArkWebApiBridge.shared().hasAuthCookie()) {
      this.pendingHomeSessionSeq = sessSeq;
    }
    if (this.homeReadyForSession && this.pendingHomeSessionSeq !== sessSeq) {
      this.ensureMessageCenterReadyForSession();
      this.schedulePostHomeWarmup(sessSeq);
    }
    if (this.currentUser !== null && this.pendingDirectChatRecipientAfterLogin.length > 0) {
      const chatTarget: string = this.pendingDirectChatRecipientAfterLogin;
      this.pendingDirectChatRecipientAfterLogin = '';
      if (chatTarget.toLowerCase() !== this.currentUser.username.toLowerCase()) {
        this.startDirectChatWithUser(chatTarget);
      }
    }
  }

  private cloneCurrentUser(src: CurrentUserProfile): CurrentUserProfile {
    const copy: CurrentUserProfile = new CurrentUserProfile();
    copy.id = src.id;
    copy.username = src.username;
    copy.name = src.name;
    copy.avatarTemplate = src.avatarTemplate;
    copy.animatedAvatar = src.animatedAvatar;
    copy.trustLevel = src.trustLevel;
    copy.title = src.title;
    copy.flairUrl = src.flairUrl;
    copy.primaryGroupName = src.primaryGroupName;
    copy.admin = src.admin;
    copy.moderator = src.moderator;
    copy.canInviteToForum = src.canInviteToForum;
    copy.canUseTemplates = src.canUseTemplates;
    copy.unreadNotifications = src.unreadNotifications;
    copy.unreadHighPriorityNotifications = src.unreadHighPriorityNotifications;
    copy.allUnreadNotificationsCount = src.allUnreadNotificationsCount;
    copy.unreadPrivateMessages = src.unreadPrivateMessages;
    return copy;
  }

  private refreshDirectChatUnread(force: boolean = false, allowBackground: boolean = false): void {
    const nowMs: number = Date.now();
    if (this.currentUser === null || (!allowBackground && (!this.appInForeground ||
      this.lastHiddenAtMs > 0)) || this.showWelcome || this.isAnyWebModalActive()) {
      return;
    }
    if (this.chatPollInFlight) {
      if (force) {
        this.pendingForcedChatPoll = true;
      }
      return;
    }
    const uname: string = this.currentUser.username;
    if (!force && ChatRuntimeStore.hasFreshSnapshot(uname, 8000, nowMs)) {
      this.chatUnreadCount = ChatRuntimeStore.directUnreadCount();
      this.lastChatUnreadPollMs = ChatRuntimeStore.lastSnapshotAtMs;
      return;
    }
    if ((!force && nowMs < this.chatPollNextAllowedMs) || DiscourseClient.isDirectChatSnapshotLocallyDeferred(nowMs)) {
      return;
    }
    const sessSeq: number = this.accountSessionSeq;
    const uid: number = this.currentUser.id;
    this.pendingForcedChatPoll = false;
    this.chatPollInFlight = true;
    this.lastChatUnreadPollMs = nowMs;
    DiscourseClient.pollDirectChatUnreadBackground(uid, uname)
      .catch((): 'failed' => 'failed')
      .then((outcome: 'ok' | 'deferred' | 'failed') => {
        if (sessSeq !== this.accountSessionSeq) {
          return;
        }
        this.chatPollInFlight = false;
        const hadPendingForce: boolean = this.pendingForcedChatPoll;
        this.pendingForcedChatPoll = false;
        if (this.currentUser === null || this.currentUser.id !== uid) {
          return;
        }
        if (outcome === 'deferred') {
          this.chatPollNextAllowedMs = Date.now() + 6000;
          if (hadPendingForce) {
            this.lastChatUnreadPollMs = 0;
          }
          return;
        }
        if (outcome === 'failed') {
          this.chatPollFailureStreak = Math.min(3, this.chatPollFailureStreak + 1);
          this.chatPollNextAllowedMs = Date.now() + this.chatPollFailureStreak * 60000;
          return;
        }
        if (ChatRuntimeStore.getOwner() === uname.trim().toLowerCase()) {
          this.chatPollFailureStreak = 0;
          this.chatPollNextAllowedMs = 0;
          this.chatUnreadCount = ChatRuntimeStore.directUnreadCount();
          this.evaluateLocalMessageNotifications();
          if (this.isChatViewActive()) {
            this.chatNudgeSignal += 1;
          }
        }
        if (hadPendingForce && Date.now() >= this.chatPollNextAllowedMs) {
          this.refreshDirectChatUnread(true);
        }
      });
  }

  private isChatViewActive(): boolean {
    return this.showNativeChatPanel || (this.activeTab === 'messages' && this.messagesSubTab === 'chat');
  }

  private countUnreadPmTopicsInInbox(): number {
    if (this.pmBox !== 'inbox' || !this.pmInitialized) {
      return -1;
    }
    let count: number = 0;
    for (let i = 0; i < this.pmTopics.length; i++) {
      const pm: TopicSummary = this.pmTopics[i];
      if (pm.unseen || pm.unreadPosts > 0) {
        count += 1;
      }
    }
    return count;
  }

  private reconcileUnreadFromNotifications(items: NotificationItem[], pushedPmHint: number = -1): void {
    if (this.currentUser === null) {
      return;
    }
    const prevEffective: number = this.currentUser.effectiveUnreadCount;
    const prevPm: number = Math.max(0, this.currentUser.unreadPrivateMessages);
    const prevNonPm: number = Math.max(0, prevEffective - prevPm);
    const nonPmUnread: number = DiscourseClient.resolveAuthoritativeUnreadCount(items, prevNonPm, 60);
    const unreadPmTopics: Set<number> = new Set<number>();
    let sawAnyReadRow: boolean = false;
    for (let i = 0; i < items.length; i++) {
      const it: NotificationItem = items[i];
      if (it.read) {
        sawAnyReadRow = true;
      }
      if (it.isPrivateMessage === true || it.notificationType === 6 || it.notificationType === 7) {
        if (!it.read) {
          unreadPmTopics.add(it.topicId > 0 ? it.topicId : -it.id);
        }
      }
    }
    const unreadPmNotifs: number = unreadPmTopics.size;
    const pageCoversAllUnread: boolean = items.length > 0 && (items.length < 60 || sawAnyReadRow);
    const inboxUnreadPm: number = this.countUnreadPmTopicsInInbox();
    let resolvedPmUnread: number = prevPm;
    if (inboxUnreadPm >= 0) {
      resolvedPmUnread = Math.max(unreadPmNotifs, inboxUnreadPm, pushedPmHint >= 0 ? pushedPmHint : 0);
    } else if (pushedPmHint >= 0) {
      resolvedPmUnread = Math.max(unreadPmNotifs, pushedPmHint);
    } else if (pageCoversAllUnread) {
      resolvedPmUnread = unreadPmNotifs;
    } else if (unreadPmNotifs > 0) {
      resolvedPmUnread = Math.max(prevPm, unreadPmNotifs);
    }
    const totalEffective: number = nonPmUnread + resolvedPmUnread;
    if (
      nonPmUnread !== this.currentUser.unreadNotifications ||
      this.currentUser.unreadHighPriorityNotifications !== 0 ||
      totalEffective !== this.currentUser.allUnreadNotificationsCount ||
      resolvedPmUnread !== this.currentUser.unreadPrivateMessages
    ) {
      const nextUser: CurrentUserProfile = this.cloneCurrentUser(this.currentUser);
      nextUser.unreadNotifications = nonPmUnread;
      nextUser.unreadHighPriorityNotifications = 0;
      nextUser.allUnreadNotificationsCount = totalEffective;
      nextUser.unreadPrivateMessages = resolvedPmUnread;
      this.currentUser = nextUser;
      if (totalEffective > prevEffective && this.isChatViewActive()) {
        if (this.showNativeChatPanel && this.nativeChatChannelId > 0) {
          this.chatNudgeSignal += 1;
        } else {
          this.refreshDirectChatUnread();
        }
      }
    }
    this.evaluateLocalMessageNotifications();
  }

  private onInspectUsernameChanged(): void {
    if (this.inspectUsername.trim().length === 0) {
      this.inspectUserHideChatAction = false;
    }
  }

  private openInspectUserCard(uname: string, hideChatAction: boolean = false): void {
    const clean: string = uname.trim();
    if (clean.length === 0) {
      return;
    }
    this.userCardPausedForTopic = false;
    this.inspectUserHideChatAction = hideChatAction;
    this.inspectUsername = clean;
  }

  private evaluateLocalMessageNotifications(): void {
    if (this.currentUser === null || !this.homeReadyForSession) {
      return;
    }
    const owner: string = this.currentUser.username.trim();
    if (owner.length === 0) {
      return;
    }
    const ownerLower: string = owner.toLowerCase();
    const activeSurface: string = this.isChatViewActive()
      ? 'messages_chat'
      : this.activeTab !== 'messages'
        ? 'other'
        : this.messagesSubTab === 'pm'
          ? 'messages_pm'
          : 'messages_notifications';
    const pmCount: number = Math.max(0, this.currentUser.unreadPrivateMessages);
    const notifCount: number = Math.max(0, this.currentUser.effectiveUnreadCount - pmCount);
    if (notifCount <= 0 || this.latestPushNotifOwner !== ownerLower) {
      this.latestPushNotif = null;
    }
    let latestNotifId: number = 0;
    let latestActor: string = '';
    let latestTitle: string = '';
    if (notifCount > 0) {
      for (let i = 0; i < this.notifications.length; i++) {
        const it: NotificationItem = this.notifications[i];
        const isPm: boolean = it.isPrivateMessage === true || it.notificationType === 6 || it.notificationType === 7;
        if (!it.read && !isPm) {
          latestNotifId = it.id;
          latestActor = it.actorUsername;
          latestTitle = it.fancyTitle.length > 0 ? it.fancyTitle : it.displayExcerpt;
          break;
        }
      }
    }
    let fromLivePush: boolean = false;
    if (notifCount > 0 && this.latestPushNotif !== null && this.latestPushNotifOwner === ownerLower) {
      if (this.latestPushNotif.id > latestNotifId) {
        latestNotifId = this.latestPushNotif.id;
        latestActor = this.latestPushNotif.actor;
        latestTitle = this.latestPushNotif.title;
        if (this.latestPushNotifSeq > this.lastEvaluatedPushNotifSeq) {
          fromLivePush = true;
        }
      }
      if (this.latestPushNotifSeq > this.lastEvaluatedPushNotifSeq) {
        this.lastEvaluatedPushNotifSeq = this.latestPushNotifSeq;
      }
    }
    const chatReady: boolean = ChatRuntimeStore.getOwner() === ownerLower &&
      ChatRuntimeStore.lastSnapshotAtMs > 0;
    HarmonyLocalNotificationBridge.evaluateAndDeliver({
      owner: owner,
      notifications: notifCount,
      privateMessages: pmCount,
      chatUnread: Math.max(0, this.chatUnreadCount),
      appInForeground: this.appInForeground && this.lastHiddenAtMs === 0,
      activeSurface: activeSurface,
      enabled: this.enableMessageNotifications,
      forumReady: true,
      chatReady: chatReady,
      latestNotificationId: latestNotifId,
      latestActor: latestActor,
      latestTitle: latestTitle,
      fromLivePush: fromLivePush
    });
  }

  private onPendingOpenMessagesTabChanged(): void {
    const raw: string = this.pendingOpenMessagesTab.trim();
    if (raw.length === 0 || this.currentUser === null) {
      return;
    }
    const routeTab: HarmonyMessagesRouteTab | null = HarmonyLocalNotificationBridge.parsePendingRouteSignal(raw);
    this.pendingOpenMessagesTab = '';
    if (routeTab === null) {
      return;
    }
    this.showNativeChatPanel = false;
    this.nativeChatChannelId = 0;
    this.nativeChatPeerHint = '';
    this.chatPausedForTopic = false;
    this.userCardPausedForTopic = false;
    this.inspectUsername = '';
    this.showGlobalSearch = false;
    this.searchPausedForTopic = false;
    this.searchSessionMounted = false;
    this.showPinnedTopicsSheet = false;
    this.pinnedSheetPausedForTopic = false;
    this.communityDirectoryMode = 'none';
    this.lightboxImages = [];
    this.showAppIconPage = false;
    this.mobileShowingDetail = false;
    this.messagesSubTab = routeTab;
    this.activeTab = 'messages';
    this.visitedMessagesTab = true;
    this.resumeMessages(Date.now());
  }

  private reconcileUnreadFromPmInbox(): void {
    if (this.currentUser === null || this.pmBox !== 'inbox' || !this.pmInitialized) {
      return;
    }
    this.reconcileUnreadFromNotifications(this.notifications);
  }

  private markTopicNotificationsReadByFloor(
    topicId: number,
    confirmedFloor: number,
    markAllPmForTopic: boolean = false
  ): void {
    if (topicId <= 0 || this.notifications.length === 0) {
      return;
    }
    let changed: boolean = false;
    const nextList: NotificationItem[] = [];
    for (let i = 0; i < this.notifications.length; i++) {
      const item: NotificationItem = this.notifications[i];
      if (!item.read && item.topicId === topicId) {
        const isPmNotif: boolean = item.isPrivateMessage === true || item.notificationType === 6 || item.notificationType === 7;
        const matchByFloor: boolean = confirmedFloor > 0 &&
          DiscourseClient.isNotificationAutoReadableByFloor(item) &&
          confirmedFloor >= item.postNumber;
        if ((markAllPmForTopic && isPmNotif) || matchByFloor) {
          DiscourseClient.acknowledgeLocalNotificationRead(item.id);
          DiscourseClient.enqueueAutoMarkNotificationRead(item.id);
          nextList.push(this.cloneNotificationWithRead(item, true));
          changed = true;
          continue;
        }
      }
      nextList.push(item);
    }
    if (changed) {
      this.notifications = nextList;
      this.reconcileUnreadFromNotifications(nextList);
    }
  }

  private mergeQuietNotificationsPageZero(pageZero: NotificationItem[], nextPageUrl: string): void {
    // Let quiet polls update the badge without replacing page two or moving the list.
    if (this.notificationsAwayFromTop && this.notifications.length > 0) {
      if (pageZero.length > 0 && pageZero[0].id > this.notifications[0].id) {
        this.pendingNotifications = true;
      }
      return;
    }
    this.pendingNotifications = false;
    if (this.notifications.length <= 60) {
      this.notifications = pageZero;
      this.notificationsNextUrl = nextPageUrl;
      this.notificationsHasMore = nextPageUrl.length > 0;
      this.notificationsInitialized = true;
      return;
    }
    const seenIds: Set<number> = new Set<number>();
    const merged: NotificationItem[] = [];
    for (let i = 0; i < pageZero.length; i++) {
      seenIds.add(pageZero[i].id);
      merged.push(pageZero[i]);
    }
    for (let i = 0; i < this.notifications.length; i++) {
      if (!seenIds.has(this.notifications[i].id)) {
        merged.push(this.notifications[i]);
      }
    }
    this.notifications = merged;
    this.notificationsInitialized = true;
  }

  private refreshUnreadNotificationsQuietly(force: boolean = false, pushedPmHint: number = -1): void {
    if (this.currentUser === null) {
      return;
    }
    if (this.notifPollInFlight || this.notificationsLoading || this.notificationsLoadingMore) {
      if (force) {
        this.pendingForcedNotifPoll = true;
        if (pushedPmHint >= 0) {
          this.pendingPushedPmHint = pushedPmHint;
        }
      }
      return;
    }
    const now: number = Date.now();
    const sessSeq: number = this.accountSessionSeq;
    const reqSeq: number = this.notifRequestSeq;
    if (
      (!force && this.lastNotifPollMs > 0 && now >= this.lastNotifPollMs && (now - this.lastNotifPollMs) < 8000) ||
      (!force && now < this.notifPollNextAllowedMs) ||
      DiscourseClient.isDirectChatSnapshotLocallyDeferred()
    ) {
      return;
    }
    this.pendingForcedNotifPoll = false;
    this.pendingPushedPmHint = -1;
    this.notifPollInFlight = true;
    this.lastNotifPollMs = now;
    let pollSucceeded: boolean = false;
    DiscourseClient.fetchNotificationsPage('', true).then((res: ApiResult<NotificationPageResult>) => {
      if (sessSeq !== this.accountSessionSeq || reqSeq !== this.notifRequestSeq || this.currentUser === null) {
        return;
      }
      if (res.ok && res.data !== null) {
        pollSucceeded = true;
        this.notifPollFailureStreak = 0;
        this.notifPollNextAllowedMs = 0;
        const overlaid: NotificationItem[] = DiscourseClient.overlayNotificationReadStates(
          res.data.items,
          this.localReadFloors
        );
        this.mergeQuietNotificationsPageZero(overlaid, res.data.nextPageUrl);
        this.reconcileUnreadFromNotifications(overlaid, pushedPmHint);
      } else if (res.localCooldown) {
        this.notifPollNextAllowedMs = Date.now() + 6000;
        if (this.pendingForcedNotifPoll) {
          this.lastNotifPollMs = 0;
        }
      } else {
        this.notifPollFailureStreak = Math.min(3, this.notifPollFailureStreak + 1);
        const backoffMs: number = Math.min(180_000, 60_000 * Math.pow(2, this.notifPollFailureStreak - 1));
        this.notifPollNextAllowedMs = Date.now() + backoffMs;
      }
    }).catch(() => {
      if (sessSeq === this.accountSessionSeq && reqSeq === this.notifRequestSeq) {
        this.notifPollFailureStreak = Math.min(3, this.notifPollFailureStreak + 1);
        this.notifPollNextAllowedMs = Date.now() + this.notifPollFailureStreak * 60000;
      }
    }).finally(() => {
      if (sessSeq === this.accountSessionSeq) {
        this.notifPollInFlight = false;
        const hadPending: boolean = this.pendingForcedNotifPoll;
        const followHint: number = this.pendingPushedPmHint;
        this.pendingForcedNotifPoll = false;
        this.pendingPushedPmHint = -1;
        if (hadPending && pollSucceeded && Date.now() >= this.notifPollNextAllowedMs) {
          this.refreshUnreadNotificationsQuietly(true, followHint);
        }
      }
    });
  }

  private clearUpdateNoticeTimer(): void {
    if (this.updateNoticeTimerId >= 0) {
      clearTimeout(this.updateNoticeTimerId);
      this.updateNoticeTimerId = -1;
    }
  }

  private armUpdateNoticeDismissTimer(): void {
    this.clearUpdateNoticeTimer();
    if (!this.showUpdateNotice) {
      return;
    }
    this.updateNoticeTimerId = setTimeout(() => {
      this.showUpdateNotice = false;
      this.updateNoticeTimerId = -1;
    }, 15000);
  }

  private triggerUpdateNoticeAutoHide(): void {
    this.clearUpdateNoticeTimer();
    this.showUpdateNotice = true;
    if (this.canShowUpdateNoticeBanner()) {
      this.armUpdateNoticeDismissTimer();
    }
  }

  private closeUpdateDialog(): void {
    this.updateOpenSeq++;
    this.showUpdateDialog = false;
  }

  private async openPreviewTask(): Promise<void> {
    const displayed = this.updateInfo;
    if (this.updateChecking || !this.showUpdateDialog || displayed === null || displayed.preview === null) {
      return;
    }
    const seq = ++this.updateOpenSeq;
    this.updateChecking = true;
    try {
      // A task can be withdrawn, replaced or expire while a notice is on screen.
      const checked = await AppUpdateManager.checkForUpdates(true);
      this.updateInfo = checked;
      this.hasAppUpdate = AppUpdateManager.hasAvailableUpdate();
      if (seq !== this.updateOpenSeq || !this.showUpdateDialog || !this.appInForeground || this.lastHiddenAtMs > 0) {
        return;
      }
      const link = AppUpdateManager.confirmedPreviewLink(displayed, checked);
      if (!link) {
        if (checked.hasUpdate) {
          this.showToast('测试版本已变更，请确认最新说明');
        }
        return;
      }
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await ctx.openLink(link, { appLinkingOnly: true });
      if (seq === this.updateOpenSeq) {
        this.closeUpdateDialog();
      }
    } catch (_err) {
      if (seq === this.updateOpenSeq && this.showUpdateDialog) {
        this.showToast('请打开华为应用市场，在「应用尝鲜」中查找 Lindo');
      }
    } finally {
      this.updateChecking = false;
    }
  }

  private async triggerUpdateCheck(openDialog: boolean): Promise<void> {
    const preview = AppUpdateManager.usesPreviewChannel();
    if (preview && !openDialog) {
      this.hasAppUpdate = AppUpdateManager.hasAvailableUpdate();
      if (!this.hasAppUpdate) {
        this.showUpdateNotice = false;
      }
      if (!this.appInForeground || this.lastHiddenAtMs > 0 || this.showUpdateDialog || this.updateChecking) {
        return;
      }
      if (!AppUpdateManager.previewCheckDue()) {
        if (this.deferredPreviewNotice && this.hasAppUpdate) {
          this.deferredPreviewNotice = false;
          this.triggerUpdateNoticeAutoHide();
        }
        return;
      }
    }
    this.deferredPreviewNotice = false;
    if (openDialog) {
      this.updateDialogIsBeta = false;
      this.showUpdateDialog = true;
      this.showUpdateNotice = false;
    }
    if (this.updateChecking) {
      return;
    }
    const seq = this.updateOpenSeq;
    this.updateChecking = true;
    const info: UpdateCheckInfo = await AppUpdateManager.checkForUpdates(openDialog);
    this.updateChecking = false;
    const effectiveInfo: UpdateCheckInfo = (!openDialog && preview && info.errorMessage.length > 0 && AppUpdateManager.hasAvailableUpdate())
      ? (AppUpdateManager.getLatestInfo() ?? info)
      : info;
    if (!this.updateDialogIsBeta) {
      this.updateInfo = effectiveInfo;
    }
    this.hasAppUpdate = AppUpdateManager.hasAvailableUpdate();
    if (preview && !this.hasAppUpdate) {
      this.showUpdateNotice = false;
    }
    if (!openDialog && !this.showUpdateDialog && info.errorMessage.length === 0 && info.shouldAutoPrompt) {
      if (preview && (!this.appInForeground || this.lastHiddenAtMs > 0)) {
        this.deferredPreviewNotice = true;
        return;
      }
      if (!preview || seq === this.updateOpenSeq) {
        this.triggerUpdateNoticeAutoHide();
      }
    }
  }

  private async triggerBetaUpdateCheck(): Promise<void> {
    if (AppUpdateManager.usesPreviewChannel()) {
      return this.triggerUpdateCheck(true);
    }
    this.updateDialogIsBeta = true;
    this.showUpdateDialog = true;
    this.showUpdateNotice = false;
    if (this.betaUpdateChecking) {
      return;
    }
    this.betaUpdateChecking = true;
    this.updateChecking = true;
    const betaInfo: UpdateCheckInfo = await AppUpdateManager.checkBetaUpdate();
    this.betaUpdateChecking = false;
    this.updateChecking = false;
    this.updateInfo = betaInfo;
  }

  private hydrateCachedUserBadges(username: string): void {
    const clean: string = username.trim().replace(/^@/, '');
    if (clean.length === 0 || this.userBadges.length > 0) {
      return;
    }
    const raw: string = SessionStore.loadUserBadgesRaw(clean);
    if (raw.length === 0) {
      return;
    }
    try {
      const arr: Object[] = asArray(JSON.parse(raw) as Object);
      const restored: GrantedBadgeItem[] = [];
      for (let i = 0; i < arr.length; i++) {
        const rec: Record<string, Object> | null = asRecord(arr[i]);
        if (rec === null) {
          continue;
        }
        const id: number = readNum(rec, 'id', 0);
        const name: string = readStr(rec, 'name', '').trim();
        if (id <= 0 || name.length === 0) {
          continue;
        }
        const item: GrantedBadgeItem = new GrantedBadgeItem();
        item.id = id;
        item.userBadgeId = readNum(rec, 'userBadgeId', 0);
        item.name = name;
        item.description = readStr(rec, 'description', '');
        item.badgeTypeId = readNum(rec, 'badgeTypeId', 3);
        item.badgeGroupingId = readNum(rec, 'badgeGroupingId', 0);
        item.badgeGroupingName = readStr(rec, 'badgeGroupingName', '');
        item.earnedCount = Math.max(1, readNum(rec, 'earnedCount', 1));
        item.grantCount = Math.max(0, readNum(rec, 'grantCount', 0));
        item.grantedAtIso = readStr(rec, 'grantedAtIso', '');
        item.iconName = readStr(rec, 'iconName', '');
        item.imageUrl = readStr(rec, 'imageUrl', '');
        item.allowTitle = readBool(rec, 'allowTitle', false);
        item.granted = true;
        restored.push(item);
      }
      if (restored.length > 0) {
        this.userBadges = restored;
      }
    } catch (_err) {
      // Ignore malformed cache
    }
  }

  private persistCompactUserBadges(username: string, badges: GrantedBadgeItem[]): void {
    const clean: string = username.trim().replace(/^@/, '');
    if (clean.length === 0 || badges.length === 0) {
      return;
    }
    try {
      const compact: GrantedBadgeItem[] = [];
      for (let i = 0; i < badges.length; i++) {
        const b: GrantedBadgeItem = badges[i];
        const copy: GrantedBadgeItem = new GrantedBadgeItem();
        copy.id = b.id;
        copy.userBadgeId = b.userBadgeId;
        copy.name = b.name;
        copy.description = b.description;
        copy.longDescription = '';
        copy.badgeTypeId = b.badgeTypeId;
        copy.badgeGroupingId = b.badgeGroupingId;
        copy.badgeGroupingName = b.badgeGroupingName;
        copy.earnedCount = b.earnedCount;
        copy.grantCount = b.grantCount;
        copy.grantedAtIso = b.grantedAtIso;
        copy.iconName = b.iconName;
        copy.imageUrl = b.imageUrl;
        copy.allowTitle = b.allowTitle;
        copy.granted = true;
        compact.push(copy);
      }
      SessionStore.saveUserBadgesRaw(clean, JSON.stringify(compact));
    } catch (_err) {
      // Ignore storage failure
    }
  }

  private ensureUserBadgesLoaded(): void {
    if (this.currentUser !== null && !this.userBadgesLoaded && !this.userBadgesLoading) {
      this.hydrateCachedUserBadges(this.currentUser.username);
      // Visible PROFILE tab without cached badges MUST run as foreground (`isBackground = false`)
      // so it preempts background ReadingSync `/challenge` locks instead of starving for 22s.
      this.loadUserBadges(this.currentUser.username, this.userBadges.length > 0);
    }
  }

  private async loadUserBadges(username: string, isBackground: boolean = false): Promise<void> {
    const sessSeq: number = this.accountSessionSeq;
    this.hydrateCachedUserBadges(username);
    if (this.userBadges.length === 0) {
      this.userBadgesLoading = true;
    }
    let succeeded: boolean = false;
    try {
      const res: ApiResult<GrantedBadgeItem[]> = await DiscourseClient.fetchUserBadges(username, isBackground);
      if (
        sessSeq === this.accountSessionSeq &&
        this.currentUser !== null &&
        this.currentUser.username === username &&
        res.ok &&
        res.data !== null
      ) {
        this.userBadges = res.data;
        this.persistCompactUserBadges(username, res.data);
        succeeded = true;
      }
    } finally {
      if (sessSeq === this.accountSessionSeq) {
        this.userBadgesLoading = false;
        this.userBadgesAttempted = true;
        if (succeeded) {
          this.userBadgesLoaded = true;
        }
      }
    }
  }

  private onIncomingDeepLinkChanged(): void {
    const uri: string = this.pendingDeepLink.trim();
    if (uri.length === 0) {
      return;
    }
    this.pendingDeepLink = '';
    if (QrLoginCodec.isQrLoginUri(uri)) {
      // 安全要求：外部深链传入的 QR 登录口令绝不静默自动兑换，必须展示目标账号并等待用户手动点击确认登录
      const parsed: QrParseResult = QrLoginCodec.parsePayload(uri);
      if (!parsed.valid || parsed.payload === null) {
        this.showToast(parsed.errorMessage.length > 0 ? parsed.errorMessage : '无效或已过期的登录二维码');
        return;
      }
      const targetAcct: string = parsed.payload.username.trim().length > 0
        ? '@' + parsed.payload.username.trim()
        : '未知账号';
      this.qrOverlayMode = 'scan';
      this.qrInputText = uri;
      this.qrDeepLinkMasked = true;
      this.qrStatusMsg = '收到来自外部链接的登录口令（目标账号 ' + targetAcct + '），请核对为本人账号后再点击「确认登录」';
      this.qrNeedsVerify = false;
      this.showQrSheet = true;
      return;
    }
    if (QrLoginCodec.isBrowserOAuthRedirectUri(uri)) {
      this.handleBrowserOAuthRedirectUri(uri, false);
      return;
    }
    const directFeature: NativeFeature | null = FeatureLinks.resolveFeature(uri);
    if (directFeature !== null) {
      this.handleNativeFeatureLink(directFeature);
      return;
    }
    let validatedUrl: string | null = HarmonyDeepLinkPolicy.extractInAppRouteUrl(uri);
    if (validatedUrl === null) {
      const lower: string = uri.toLowerCase();
      if (lower.startsWith('lindo://linux.do/')) {
        validatedUrl = HarmonyDeepLinkPolicy.extractInAppRouteUrl('https://linux.do/' + uri.slice('lindo://linux.do/'.length));
      } else if (lower.startsWith('lindo://') && !lower.startsWith('lindo://go/')) {
        validatedUrl = HarmonyDeepLinkPolicy.extractInAppRouteUrl('https://linux.do/' + uri.slice('lindo://'.length).replace(/^\/+/, ''));
      }
    }
    if (validatedUrl === null) {
      return;
    }
    const mappedFeature: NativeFeature | null = FeatureLinks.resolveFeature(validatedUrl);
    if (mappedFeature !== null) {
      this.handleNativeFeatureLink(mappedFeature);
      return;
    }
    const route: LinuxDoInternalRoute | null = LinuxDoSiteRules.parseInternalRoute(validatedUrl);
    if (route !== null) {
      if (this.showWelcome && this.currentUser === null) {
        SessionStore.saveGuestEntered(true);
        this.showWelcome = false;
        if (this.topics.length === 0) {
          this.loadFeed(true, false);
        }
      } else {
        this.showWelcome = false;
      }
      this.handleInternalRoute(route);
    }
  }

  private async loadCategories(isBackground: boolean = false): Promise<void> {
    this.categoriesLoading = true;
    const res: ApiResult<CategoryMeta[]> = await DiscourseClient.fetchCategories(isBackground);
    this.categoriesLoading = false;
    if (res.ok && res.data !== null) {
      this.categories = res.data;
      SessionStore.saveCategoriesSnapshot(DiscourseClient.serializeCategoriesSnapshot(res.data));
    }
  }

  private fallbackNonPinnedHomeHotTopics(): TopicSummary[] {
    const out: TopicSummary[] = [];
    for (let i = 0; i < this.topics.length && out.length < 5; i++) {
      if (!this.topics[i].pinned) {
        out.push(this.topics[i]);
      }
    }
    return out;
  }

  private async loadHotTopics(forceNetwork: boolean = false): Promise<void> {
    const targetPeriod: 'daily' | 'weekly' = this.hotPeriod;
    const nowMs: number = Date.now();
    if (!forceNetwork) {
      const cached: CachedHotTopicsEntry | undefined = this.hotTopicsByPeriod.get(targetPeriod);
      if (cached !== undefined && cached.topics.length > 0 && (nowMs - cached.cachedAtMs) < HOT_TOPICS_CACHE_TTL_MS) {
        this.hotTopics = this.applyLocalReadFloorsToList(cached.topics);
        this.hotInitialized = true;
        this.hotError = '';
        this.hotChallenge = false;
        return;
      }
    } else {
      DiscourseClient.prepareForManualRecovery();
    }
    const reqSeq: number = ++this.hotRequestSeq;
    const sessSeq: number = this.accountSessionSeq;
    this.hotLoading = true;
    this.hotError = '';
    this.hotChallenge = false;
    const res: ApiResult<FeedPageResult> = await DiscourseClient.fetchTopicFeed(
      'top',
      targetPeriod,
      0,
      '',
      0,
      '',
      '',
      true
    );
    if (reqSeq !== this.hotRequestSeq || sessSeq !== this.accountSessionSeq) {
      return;
    }
    this.rateLimitUntilMs = DiscourseClient.getServerRateLimitUntilMs();
    if (res.ok && res.data !== null) {
      const collected: TopicSummary[] = [];
      const seenIds: Set<number> = new Set<number>();
      for (let i = 0; i < res.data.topics.length && collected.length < 10; i++) {
        const item: TopicSummary = res.data.topics[i];
        if (!item.pinned && !seenIds.has(item.id)) {
          seenIds.add(item.id);
          collected.push(item);
        }
      }
      // P1-B5: 每日热门不足 10 条时自动用每周热门去重补齐（对齐 Android fetchDiscoverHotTopics）
      if (targetPeriod === 'daily' && collected.length < 10) {
        const weeklyRes: ApiResult<FeedPageResult> = await DiscourseClient.fetchTopicFeed(
          'top',
          'weekly',
          0,
          '',
          0,
          '',
          '',
          true
        );
        if (reqSeq !== this.hotRequestSeq || sessSeq !== this.accountSessionSeq) {
          return;
        }
        if (weeklyRes.ok && weeklyRes.data !== null) {
          for (let i = 0; i < weeklyRes.data.topics.length && collected.length < 10; i++) {
            const wItem: TopicSummary = weeklyRes.data.topics[i];
            if (!wItem.pinned && !seenIds.has(wItem.id)) {
              seenIds.add(wItem.id);
              collected.push(wItem);
            }
          }
        }
      }
      this.hotLoading = false;
      this.hotInitialized = true;
      const mapped: TopicSummary[] = this.applyLocalReadFloorsToList(collected);
      if (mapped.length > 0) {
        this.hotTopicsByPeriod.set(targetPeriod, new CachedHotTopicsEntry(mapped, Date.now()));
      }
      if (this.hotPeriod === targetPeriod) {
        this.hotTopics = mapped.length > 0 ? mapped : this.fallbackNonPinnedHomeHotTopics();
        this.hotError = '';
        this.hotChallenge = false;
      }
    } else if (this.hotPeriod === targetPeriod) {
      this.hotLoading = false;
      this.hotInitialized = true;
      this.hotError = res.errorMessage.length > 0 ? res.errorMessage : '加载热门话题失败';
      this.hotChallenge = res.challengeRequired;
    } else {
      this.hotLoading = false;
      this.hotInitialized = true;
    }
  }

  private triggerRefreshUpToDateNotice(): void {
    if (this.refreshUpToDateTimerId >= 0) {
      clearTimeout(this.refreshUpToDateTimerId);
    }
    this.refreshUpToDateNotice = true;
    this.refreshUpToDateTimerId = setTimeout(() => {
      this.refreshUpToDateNotice = false;
      this.refreshUpToDateTimerId = -1;
    }, 2200);
  }

  private findFirstNonPinnedTopic(list: TopicSummary[]): TopicSummary | null {
    for (let i = 0; i < list.length; i++) {
      if (!list[i].pinned) {
        return list[i];
      }
    }
    return list.length > 0 ? list[0] : null;
  }

  private applyLocalReadFloorsToList(list: TopicSummary[]): TopicSummary[] {
    if (this.localReadFloors.size === 0) {
      return list;
    }
    let changed: boolean = false;
    const out: TopicSummary[] = [];
    for (let i = 0; i < list.length; i++) {
      const t: TopicSummary = list[i];
      const localFloor: number | undefined = this.localReadFloors.get(t.id);
      if (localFloor !== undefined && localFloor > 0) {
        const effRead: number = Math.max(t.lastReadPostNumber, localFloor);
        const effHighest: number = Math.max(t.highestPostNumber, effRead);
        const effUnread: number = Math.min(t.unreadPosts, Math.max(0, effHighest - effRead));
        if (t.unseen || effRead !== t.lastReadPostNumber || effUnread !== t.unreadPosts) {
          const copy: TopicSummary = t.clone();
          copy.unseen = false;
          copy.lastReadPostNumber = effRead;
          copy.highestPostNumber = effHighest;
          copy.unreadPosts = effUnread;
          out.push(copy);
          changed = true;
          continue;
        }
      }
      out.push(t);
    }
    return changed ? out : list;
  }

  private patchSummaryFromDetail(src: TopicSummary, detail: TopicDetail, effectiveLastRead: number): TopicSummary {
    const copy: TopicSummary = src.clone();
    copy.unseen = false;
    copy.postsCount = Math.max(src.postsCount, detail.postsCount);
    copy.highestPostNumber = Math.max(src.highestPostNumber, detail.highestPostNumber, effectiveLastRead);
    copy.lastReadPostNumber = Math.max(src.lastReadPostNumber, effectiveLastRead);
    copy.unreadPosts = Math.min(src.unreadPosts, Math.max(0, copy.highestPostNumber - copy.lastReadPostNumber));
    copy.replyCount = Math.max(src.replyCount, Math.max(0, copy.postsCount - 1));
    copy.views = Math.max(src.views, detail.views);
    if (detail.likeCount >= 0 && (detail.likeCount > 0 || src.likeCount > 0)) {
      copy.likeCount = detail.likeCount;
    }
    copy.bookmarked = detail.bookmarked;
    copy.hasAcceptedAnswer = detail.hasAcceptedAnswer || detail.acceptedAnswerPostNumber > 0;
    copy.closed = detail.closed;
    copy.archived = detail.archived;
    if (detail.title.trim().length > 0) {
      copy.title = detail.title;
    }
    if (detail.categoryId > 0) {
      copy.categoryId = detail.categoryId;
      if (detail.categoryName.length > 0) {
        copy.categoryName = detail.categoryName;
        copy.categoryColorHex = detail.categoryColorHex;
      }
    }
    copy.tags = detail.tags.slice();
    return copy;
  }

  private syncTopicDetailToLists(
    detail: TopicDetail,
    targetFloor: number = 0,
    recordHistory: boolean = true
  ): void {
    if (detail.id <= 0) {
      return;
    }
    const prevFloor: number = this.localReadFloors.get(detail.id) ?? 0;
    const effectiveLastRead: number = Math.max(1, prevFloor, detail.lastReadPostNumber, targetFloor);
    this.localReadFloors.set(detail.id, effectiveLastRead);

    let feedChanged: boolean = false;
    const nextFeed: TopicSummary[] = [];
    for (let i = 0; i < this.topics.length; i++) {
      if (this.topics[i].id === detail.id) {
        nextFeed.push(this.patchSummaryFromDetail(this.topics[i], detail, effectiveLastRead));
        feedChanged = true;
      } else {
        nextFeed.push(this.topics[i]);
      }
    }
    if (feedChanged) {
      this.topics = nextFeed;
      this.pendingNewCount = countEffectivePendingTopics(this.pendingFeedSnapshot, this.topics);
    }

    let hotChanged: boolean = false;
    const nextHot: TopicSummary[] = [];
    for (let i = 0; i < this.hotTopics.length; i++) {
      if (this.hotTopics[i].id === detail.id) {
        nextHot.push(this.patchSummaryFromDetail(this.hotTopics[i], detail, effectiveLastRead));
        hotChanged = true;
      } else {
        nextHot.push(this.hotTopics[i]);
      }
    }
    if (hotChanged) {
      this.hotTopics = nextHot;
    }

    let pmChanged: boolean = false;
    const nextPm: TopicSummary[] = [];
    for (let i = 0; i < this.pmTopics.length; i++) {
      if (this.pmTopics[i].id === detail.id) {
        nextPm.push(this.patchSummaryFromDetail(this.pmTopics[i], detail, effectiveLastRead));
        pmChanged = true;
      } else {
        nextPm.push(this.pmTopics[i]);
      }
    }
    if (pmChanged) {
      this.pmTopics = nextPm;
      this.reconcileUnreadFromPmInbox();
    }
    this.markTopicNotificationsReadByFloor(detail.id, effectiveLastRead, detail.archetype === 'private_message');

    if (recordHistory && effectiveLastRead > prevFloor) {
      SessionStore.recordVisitedTopic(detail.id, detail.title, detail.categoryName, effectiveLastRead);
      this.syncLocalMetrics();
    }
  }

  private recordConfirmedReadFloor(topicId: number, floor: number): void {
    if (topicId <= 0 || floor <= 0) {
      return;
    }
    const prev: number = this.localReadFloors.get(topicId) ?? 0;
    if (floor <= prev) {
      return;
    }
    this.localReadFloors.set(topicId, floor);
    const nextTopics: TopicSummary[] = this.applyLocalReadFloorsToList(this.topics);
    if (nextTopics !== this.topics) {
      this.topics = nextTopics;
      this.pendingNewCount = countEffectivePendingTopics(this.pendingFeedSnapshot, this.topics);
    }
    const nextHot: TopicSummary[] = this.applyLocalReadFloorsToList(this.hotTopics);
    if (nextHot !== this.hotTopics) {
      this.hotTopics = nextHot;
    }
    const nextPm: TopicSummary[] = this.applyLocalReadFloorsToList(this.pmTopics);
    if (nextPm !== this.pmTopics) {
      this.pmTopics = nextPm;
      this.reconcileUnreadFromPmInbox();
    }
    this.markTopicNotificationsReadByFloor(topicId, floor, false);
    if (this.activeTopicDetail !== null && this.activeTopicDetail.id === topicId && floor > this.activeTopicDetail.lastReadPostNumber) {
      const updatedDetail: TopicDetail = this.activeTopicDetail.cloneWithPosts(this.activeTopicDetail.posts);
      updatedDetail.lastReadPostNumber = floor;
      this.activeTopicDetail = updatedDetail;
      this.putCachedTopicDetail(updatedDetail);
      if (this.keepOpenTopics) {
        cacheOpenTopicView(this.openTopics, updatedDetail);
      }
    }
  }

  private allowEmptyPendingPoll(): boolean {
    return (this.feedSort === 'new' || this.feedSort === 'unread') &&
      this.feedInitialized &&
      this.feedError.length === 0;
  }

  private async pollPendingNewTopicsOnce(): Promise<void> {
    const allowEmpty: boolean = this.allowEmptyPendingPoll();
    if (
      !this.appInForeground ||
      this.lastHiddenAtMs > 0 ||
      this.showWelcome ||
      this.activeTab !== 'home' ||
      this.isAnyWebModalActive() ||
      this.feedLoading ||
      this.feedRefreshing ||
      this.feedChallenge ||
      (!allowEmpty && this.topics.length === 0) ||
      (this.feedSort !== 'latest' && this.feedSort !== 'new' && this.feedSort !== 'unread') ||
      this.latestSubFilter !== 'activity' ||
      ArkWebApiBridge.shared().isBackgroundChallengeCooldownActive() ||
      DiscourseClient.getServerRateLimitUntilMs() > Date.now()
    ) {
      return;
    }
    const capturedSort: FeedSortKey = this.feedSort;
    const capturedCatId: number = this.selectedCategory !== null ? this.selectedCategory.id : 0;
    const capturedCatSlug: string = this.selectedCategory !== null ? this.selectedCategory.slug : '';
    const capturedTag: string = this.selectedTag;
    const capturedFeedSeq: number = this.feedRequestSeq;
    const capturedSessSeq: number = this.accountSessionSeq;

    const res: ApiResult<FeedPageResult> = await DiscourseClient.fetchTopicFeed(
      capturedSort,
      this.topPeriod,
      capturedCatId,
      capturedCatSlug,
      0,
      capturedTag,
      this.currentUser !== null ? this.currentUser.username : '',
      true
    );
    if (
      capturedFeedSeq !== this.feedRequestSeq ||
      capturedSessSeq !== this.accountSessionSeq ||
      !res.ok ||
      res.data === null ||
      res.data.topics.length === 0
    ) {
      return;
    }
    const freshMapped: TopicSummary[] = this.applyLocalReadFloorsToList(res.data.topics);
    this.pendingFeedHasMore = res.data.hasMore;
    const allowEmptyNow: boolean = this.allowEmptyPendingPoll();
    const onlyNewTopics: boolean = this.feedSort === 'latest' && this.pendingFeedNewTopicsOnly;
    this.pendingFeedSnapshot = evaluatePendingFeedPoll(
      this.pendingFeedSnapshot,
      this.topics,
      freshMapped,
      Date.now(),
      allowEmptyNow,
      onlyNewTopics
    );
    this.pendingNewCount = countEffectivePendingTopics(this.pendingFeedSnapshot, this.topics, allowEmptyNow);
  }

  private isPendingSnapshotFresh(): boolean {
    const nowMs: number = Date.now();
    return this.pendingFeedSnapshot.freshPage0.length > 0 &&
      this.pendingFeedSnapshot.fetchedAtMs > 0 &&
      nowMs >= this.pendingFeedSnapshot.fetchedAtMs &&
      (nowMs - this.pendingFeedSnapshot.fetchedAtMs) < STALE_PENDING_SNAPSHOT_MS;
  }

  private applyPendingNewTopics(): void {
    const decision: PendingFeedApplyDecision = resolvePendingFeedApply(
      this.pendingFeedSnapshot,
      this.topics,
      Date.now()
    );
    const nextHasMore: boolean = this.pendingFeedHasMore;
    this.pendingFeedSnapshot = new PendingFeedSnapshot();
    this.pendingFeedHasMore = true;
    this.pendingNewCount = 0;
    if (decision.fetchLivePageZero) {
      this.loadFeed(true, false);
      this.homeScrollToTopSignal += 1;
      return;
    }
    this.topics = this.applyLocalReadFloorsToList(decision.nextTopics);
    this.pendingFeedSnapshot = this.buildBaselinePendingSnapshot(this.topics);
    this.lastFeedSyncedAtMs = Date.now();
    if (decision.resetPageToZero) {
      this.feedPage = 1;
      this.feedHasMore = nextHasMore;
    }
    this.lastPendingInstantApplyAtMs = Date.now();
    this.homeScrollToTopSignal += 1;
  }

  private buildBaselinePendingSnapshot(topicList: TopicSummary[]): PendingFeedSnapshot {
    let maxId: number = 0;
    for (let i = 0; i < topicList.length; i++) {
      if (topicList[i].id > maxId) {
        maxId = topicList[i].id;
      }
    }
    const onlyNew: boolean = this.feedSort === 'latest' && this.pendingFeedNewTopicsOnly;
    const snap: PendingFeedSnapshot = new PendingFeedSnapshot();
    snap.baselineMaxTopicId = maxId;
    snap.newTopicsOnly = onlyNew;
    return snap;
  }

  private detailPushTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.move(TransitionEdge.END))
        .animation({ duration: 240, curve: Curve.FastOutSlowIn }),
      TransitionEffect.OPACITY.combine(TransitionEffect.move(TransitionEdge.END))
        .animation({ duration: 200, curve: Curve.FastOutSlowIn })
    ).combine(TransitionEffect.IDENTITY);
  }

  private modalLiftTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 24 }))
        .animation({ duration: 220, curve: Curve.FastOutSlowIn }),
      TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 18 }))
        .animation({ duration: 165, curve: Curve.EaseIn })
    ).combine(TransitionEffect.IDENTITY);
  }

  private opacityFadeTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({ duration: 195, curve: Curve.FastOutSlowIn }),
      TransitionEffect.OPACITY.animation({ duration: 150, curve: Curve.EaseIn })
    ).combine(TransitionEffect.IDENTITY);
  }

  private noticeSlideUpTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 18 }))
        .animation({ duration: 200, curve: Curve.FastOutSlowIn }),
      TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 14 }))
        .animation({ duration: 150, curve: Curve.EaseIn })
    ).combine(TransitionEffect.IDENTITY);
  }

  private toastDropTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -16 }))
        .animation({ duration: 190, curve: Curve.FastOutSlowIn }),
      TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -12 }))
        .animation({ duration: 150, curve: Curve.EaseIn })
    ).combine(TransitionEffect.IDENTITY);
  }

  private canShowUpdateNoticeBanner(): boolean {
    return this.showUpdateNotice &&
      this.updateInfo !== null &&
      !this.showUpdateDialog &&
      this.keyboardHeightVp <= 0 &&
      !this.showGlobalSearch &&
      !this.showPinnedTopicsSheet &&
      this.communityDirectoryMode === 'none' &&
      !this.showComposer &&
      this.inspectUsername.length === 0 &&
      !this.isAnyWebModalActive() &&
      !this.showQrSheet &&
      !this.showAccountSwitcher &&
      !this.showGuestGuide &&
      !this.showAppIconPage &&
      this.lightboxImages.length === 0 &&
      this.pendingExternalAssessment === null &&
      (this.isWideSplitLayout() || this.activeTopicId <= 0);
  }

  private fetchTopicFeedWithTimeout(
    sort: FeedSortKey,
    period: TopPeriodKey,
    catId: number,
    catSlug: string,
    page: number,
    tag: string,
    username: string,
    singleAttempt: boolean = false,
    latestSubFilter: LatestFeedSubFilter = this.latestSubFilter
  ): Promise<ApiResult<FeedPageResult>> {
    return this.waitForFeedRequest(
      DiscourseClient.fetchTopicFeed(
        sort, period, catId, catSlug, page, tag, username, false, singleAttempt, latestSubFilter
      )
    );
  }

  private async waitForFeedRequest(request: Promise<ApiResult<FeedPageResult>>): Promise<ApiResult<FeedPageResult>> {
    let timeoutId: number = -1;
    try {
      const timeoutPromise: Promise<ApiResult<FeedPageResult>> = new Promise<ApiResult<FeedPageResult>>(
        (resolve: (value: ApiResult<FeedPageResult>) => void) => {
          timeoutId = setTimeout(() => {
            timeoutId = -1;
            resolve(new ApiResult<FeedPageResult>(false, null, 0, '加载超时，请检查网络后重试'));
          }, FEED_REQUEST_TIMEOUT_MS);
        }
      );
      return await Promise.race([request, timeoutPromise]);
    } catch (_err) {
      return new ApiResult<FeedPageResult>(false, null, 0, '加载失败，请重试');
    } finally {
      if (timeoutId >= 0) {
        clearTimeout(timeoutId);
        timeoutId = -1;
      }
    }
  }

  private async loadFeed(
    reset: boolean,
    isManualRefresh: boolean = false,
    isFilterSwitch: boolean = false
  ): Promise<void> {
    if (!reset && (this.feedLoading || !this.feedHasMore)) {
      return;
    }
    const hadPreviousError: boolean = this.feedError.length > 0 || this.feedChallenge || this.loadMoreError;
    if (isManualRefresh || (reset && hadPreviousError) || (!reset && this.loadMoreError)) {
      DiscourseClient.prepareForManualRecovery();
    }
    const reqSeq: number = ++this.feedRequestSeq;
    const sessSeq: number = this.accountSessionSeq;
    const prevTopRegular: TopicSummary | null = (reset && isManualRefresh && this.topics.length > 0)
      ? this.findFirstNonPinnedTopic(this.topics)
      : null;

    if (reset) {
      this.refreshUpToDateNotice = false;
      if (this.refreshUpToDateTimerId >= 0) {
        clearTimeout(this.refreshUpToDateTimerId);
        this.refreshUpToDateTimerId = -1;
      }
      if (isFilterSwitch) {
        this.topics = [];
        this.feedPage = 0;
        this.feedHasMore = false;
        this.feedRefreshing = false;
      } else {
        this.feedRefreshing = this.topics.length > 0;
      }
      this.feedError = '';
      this.feedChallenge = false;
      this.loadMoreError = false;
      this.loadMoreErrorMessage = '';
      this.pendingFeedSnapshot = new PendingFeedSnapshot();
      this.pendingNewCount = 0;
    } else {
      this.loadMoreError = false;
      this.loadMoreErrorMessage = '';
    }
    if (this.feedSort === 'top' && this.topPeriod === 'custom' && this.customTopRangeConfig === null) {
      this.topics = [];
      this.feedPage = 0;
      this.feedHasMore = false;
      this.feedLoading = false;
      this.feedRefreshing = false;
      this.feedInitialized = true;
      this.feedError = '';
      this.feedChallenge = false;
      this.loadMoreError = false;
      this.loadMoreErrorMessage = '';
      this.pendingFeedSnapshot = new PendingFeedSnapshot();
      this.pendingNewCount = 0;
      return;
    }
    this.feedLoading = true;
    try {
      const targetPage: number = reset ? 0 : this.feedPage;
      const catId: number = this.selectedCategory !== null ? this.selectedCategory.id : 0;
      const catSlug: string = this.selectedCategory !== null ? this.selectedCategory.slug : '';

      const activeCustomRange: CustomTopRangeConfig | null =
        (this.feedSort === 'top' && this.topPeriod === 'custom') ? this.customTopRangeConfig : null;
      const coldStart = this.coldFeedRecoveryAvailable && reset && !isManualRefresh && !isFilterSwitch &&
        this.pendingHomeSessionSeq === sessSeq && activeCustomRange === null && this.topics.length === 0;
      const initialGeneration = ArkWebApiBridge.shared().getSessionGen();
      let res: ApiResult<FeedPageResult> = activeCustomRange !== null
        ? await this.waitForFeedRequest(DiscourseClient.fetchCustomRangeTopTopics(
            activeCustomRange.afterDate,
            activeCustomRange.beforeDate,
            activeCustomRange.orderBy,
            catId,
            catSlug,
            this.selectedTag,
            reset ? 1 : Math.max(2, this.feedPage),
            isManualRefresh
          ))
        : await this.fetchTopicFeedWithTimeout(
            this.feedSort,
            this.topPeriod,
            catId,
            catSlug,
            targetPage,
            this.selectedTag,
            this.currentUser !== null ? this.currentUser.username : '',
            coldStart
          );

      if (reqSeq !== this.feedRequestSeq || sessSeq !== this.accountSessionSeq) {
        return;
      }

      // Only the first idempotent home GET can recover once. Keep auth changes, CF and 429 gates intact.
      if (coldStart) {
        this.coldFeedRecoveryAvailable = false;
        if (!res.ok && !res.challengeRequired &&
          (res.status === 0 || res.status === 502 || res.status === 503 || res.status === 504)) {
          const bridge: ArkWebApiBridge = ArkWebApiBridge.shared();
          DiagnosticLogger.info('NETWORK', 'ColdFeed', 'Initial GET interrupted status=' + res.status.toString());
          await new Promise<void>((resolve: () => void) => { setTimeout(resolve, 400); });
          if (reqSeq !== this.feedRequestSeq || sessSeq !== this.accountSessionSeq) {
            return;
          }
          if (bridge.getSessionGen() === initialGeneration && bridge.isAppInForeground() && !bridge.isSigningIn() && !bridge.isVerifying() &&
            !bridge.isBackgroundChallengeCooldownActive() && DiscourseClient.getCfBlockUntilMs() <= Date.now() &&
            DiscourseClient.getServerRateLimitUntilMs() <= Date.now()) {
            if (!HarmonyLindoWebViewHost.shared().isAsyncBridgeReady()) {
              bridge.ensureOriginLoaded();
            }
            res = await this.fetchTopicFeedWithTimeout(
              this.feedSort, this.topPeriod, catId, catSlug, targetPage, this.selectedTag,
              this.currentUser !== null ? this.currentUser.username : '', true
            );
            if (reqSeq !== this.feedRequestSeq || sessSeq !== this.accountSessionSeq) {
              return;
            }
            DiagnosticLogger.info('NETWORK', 'ColdFeed', 'Single recovery result status=' + res.status.toString());
          }
        }
      }

      this.feedLoading = false;
      this.feedRefreshing = false;
      this.feedInitialized = true;
      this.rateLimitUntilMs = DiscourseClient.getServerRateLimitUntilMs();

      if (res.ok && res.data !== null) {
        this.lastFeedSyncedAtMs = Date.now();
        const becameHomeReady: boolean = !this.homeReadyForSession;
        this.homeReadyForSession = true;
        if (becameHomeReady && this.currentUser !== null) {
          this.ensureMessageCenterReadyForSession();
        }
        if (becameHomeReady && this.pendingHomeSessionSeq !== sessSeq && this.warmupTimerIds.length === 0) {
          this.schedulePostHomeWarmup(sessSeq);
        }
        const incoming: TopicSummary[] = this.applyLocalReadFloorsToList(res.data.topics);
        this.healPinnedOpMetadataFromFeed(incoming);
        if (reset) {
          this.feedMutedCategoryNewFallback = res.data.mutedCategoryNewFallback;
          this.topics = incoming;
          this.pendingFeedSnapshot = this.buildBaselinePendingSnapshot(incoming);
          if (isManualRefresh && prevTopRegular !== null) {
            const nextTopRegular: TopicSummary | null = this.findFirstNonPinnedTopic(incoming);
            if (
              nextTopRegular !== null &&
              nextTopRegular.id === prevTopRegular.id &&
              nextTopRegular.postsCount <= prevTopRegular.postsCount
            ) {
              this.triggerRefreshUpToDateNotice();
            }
          }
        } else {
          const merged: TopicSummary[] = this.topics.slice();
          const existingIds: Set<number> = new Set<number>();
          for (let i = 0; i < merged.length; i++) {
            existingIds.add(merged[i].id);
          }
          for (let i = 0; i < incoming.length; i++) {
            if (!existingIds.has(incoming[i].id)) {
              merged.push(incoming[i]);
            }
          }
          this.topics = merged;
        }
        this.feedHasMore = res.data.hasMore;
        this.feedPage = res.data.nextPage;
        this.feedError = '';
        this.feedChallenge = false;
        this.loadMoreError = false;
        this.loadMoreErrorMessage = '';
        if (this.pendingHomeSessionSeq === sessSeq) {
          this.pendingHomeSessionSeq = -1;
          await this.finishInitialSession(sessSeq, false);
          if (reqSeq !== this.feedRequestSeq || sessSeq !== this.accountSessionSeq) {
            return;
          }
        }
        if (reset) {
          this.tryAutoOpenFirstTopicIfEligible();
        }
      } else if (!reset && this.topics.length > 0) {
        this.loadMoreError = true;
        this.loadMoreErrorMessage = res.errorMessage.length > 0 ? res.errorMessage : '加载更多失败，请重试';
        if (res.challengeRequired) {
          this.feedChallenge = true;
        }
      } else if (this.topics.length > 0) {
        this.feedError = res.errorMessage;
        this.feedChallenge = res.challengeRequired;
        if (isManualRefresh && !res.challengeRequired) {
          this.showToast(res.errorMessage.length > 0 ? res.errorMessage : '刷新失败，请稍后重试');
        }
      } else {
        this.topics = [];
        this.feedPage = 0;
        this.feedHasMore = false;
        this.feedError = res.errorMessage;
        this.feedChallenge = res.challengeRequired;
      }
    } finally {
      if (reqSeq === this.feedRequestSeq && sessSeq === this.accountSessionSeq) {
        this.feedLoading = false;
        this.feedRefreshing = false;
        this.feedInitialized = true;
      }
    }
  }

  private upsertOpenTabFromDetail(detail: TopicDetail): void {
    if (!this.keepOpenTopics) {
      return;
    }
    let matched: TopicSummary | null = null;
    for (let i = 0; i < this.topics.length; i++) {
      if (this.topics[i].id === detail.id) {
        matched = this.topics[i];
        break;
      }
    }
    const summary: TopicSummary = new TopicSummary();
    if (matched !== null) {
      summary.id = matched.id;
      summary.slug = matched.slug;
      summary.title = detail.title.trim().length > 0 ? detail.title : matched.title;
      summary.categoryId = detail.categoryId > 0 ? detail.categoryId : matched.categoryId;
      summary.categoryName = detail.categoryName.length > 0 ? detail.categoryName : matched.categoryName;
      summary.categoryColorHex = matched.categoryColorHex;
      summary.tags = detail.tags.length > 0 ? detail.tags.slice() : matched.tags.slice();
      summary.postsCount = Math.max(detail.postsCount, matched.postsCount);
      summary.highestPostNumber = Math.max(detail.highestPostNumber, matched.highestPostNumber);
      summary.originalPoster = matched.originalPoster;
    } else {
      summary.id = detail.id;
      summary.title = detail.title;
      summary.categoryId = detail.categoryId;
      summary.categoryName = detail.categoryName;
      summary.tags = detail.tags.slice();
      summary.postsCount = detail.postsCount;
      summary.highestPostNumber = detail.highestPostNumber;
    }
    this.openTopics = upsertOpenTopicTab(this.openTopics, summary);
  }

  private clearTopicBackStack(): void {
    this.topicBackStack.clear();
    this.topicBackStackDepth = 0;
  }

  private buildCurrentActiveTopicSummary(): TopicSummary {
    const existingTab: OpenTopicTabEntry | null = findOpenTopicTab(this.openTopics, this.activeTopicId);
    if (existingTab !== null) {
      return existingTab.topic;
    }
    const known: TopicSummary | null = this.findKnownTopicSummary(this.activeTopicId);
    if (known !== null) {
      return known;
    }
    const s: TopicSummary = new TopicSummary();
    s.id = this.activeTopicId;
    if (this.activeTopicDetail !== null && this.activeTopicDetail.id === this.activeTopicId) {
      s.title = this.activeTopicDetail.title;
      s.categoryId = this.activeTopicDetail.categoryId;
      s.categoryName = this.activeTopicDetail.categoryName;
      s.tags = this.activeTopicDetail.tags.slice();
      s.postsCount = this.activeTopicDetail.postsCount;
      s.highestPostNumber = this.activeTopicDetail.highestPostNumber;
    }
    return s;
  }

  private popTopicBackStack(): boolean {
    if (!this.topicBackStack.isNotEmpty) {
      return false;
    }
    const prev: TopicBackStackEntry | null = this.topicBackStack.pop();
    this.topicBackStackDepth = this.topicBackStack.size;
    if (prev === null || prev.summary.id <= 0) {
      return false;
    }
    const resumeFloor: number = (prev.scrollIndex <= 0 && prev.scrollOffset <= 0 && prev.floor > 1) ? prev.floor : 0;
    this.openTopic(prev.summary.id, resumeFloor, false, false, false, false, false, prev);
    return true;
  }

  private performCloseAllOpenTopics(): void {
    this.showCloseAllTopicsConfirm = false;
    this.clearTopicBackStack();
    this.openTopics = [];
    this.readerManuallyExpanded = false;
    this.clearActiveTopicReader();
    this.readerClosedByUser = true;
    this.syncLocalMetrics();
  }

  private requestCloseAllOpenTopics(): void {
    if (this.openTopics.length === 0) {
      return;
    }
    const openIds: Set<number> = new Set<number>();
    for (let i = 0; i < this.openTopics.length; i++) {
      openIds.add(this.openTopics[i].id);
    }
    let hasSavedDraft: boolean = false;
    if (this.currentUser !== null && this.currentUser.username.trim().length > 0) {
      const drafts: LocalDraftEntry[] = SessionStore.loadDrafts(this.currentUser.username);
      for (let i = 0; i < drafts.length; i++) {
        const d: LocalDraftEntry = drafts[i];
        if (d.topicId > 0 && openIds.has(d.topicId) && (d.raw.trim().length > 0 || d.title.trim().length > 0)) {
          hasSavedDraft = true;
          break;
        }
      }
    }
    if (hasSavedDraft) {
      this.showCloseAllTopicsConfirm = true;
    } else {
      this.performCloseAllOpenTopics();
    }
  }

  private async startDirectChatWithUser(targetUsername: string): Promise<void> {
    const target: string = targetUsername.trim();
    if (target.length === 0) {
      return;
    }
    if (this.currentUser === null) {
      this.pendingDirectChatRecipientAfterLogin = target;
      this.userCardPausedForTopic = false;
      this.inspectUsername = '';
      this.promptGuestLogin('登录后发起私聊');
      return;
    }
    if (this.startingDirectChatBusy) {
      return;
    }
    this.startingDirectChatBusy = true;
    const res: ApiResult<number> = await DiscourseClient.openOrCreateDirectChatChannel(
      target,
      this.currentUser.username
    );
    this.startingDirectChatBusy = false;
    if (res.ok && res.data !== null && res.data > 0) {
      ChatRuntimeStore.upsertDirectChannel(
        this.currentUser.username,
        res.data,
        target,
        DiscourseClient.getCachedUserAvatar(target)
      );
      this.userCardPausedForTopic = false;
      this.inspectUsername = '';
      this.openChatChannel(res.data, 0, target);
    } else if (res.challengeRequired) {
      this.openWebModal('verify', LinDoCopy.WEB_MODAL_VERIFY_TITLE, 'https://linux.do/challenge', false, true);
    } else {
      this.showToast(res.errorMessage.length > 0 ? res.errorMessage : '无法向该用户发起聊天');
    }
  }

  private closeOpenTopicTab(tid: number): void {
    this.openTopics = removeOpenTopicTab(this.openTopics, tid);
    if (this.activeTopicId !== tid) {
      this.topicBackStack.removeTopic(tid);
      this.topicBackStackDepth = this.topicBackStack.size;
      return;
    }
    this.clearTopicBackStack();
    if (this.openTopics.length > 0) {
      this.openTopic(this.openTopics[this.openTopics.length - 1].id, 0);
    } else {
      this.clearActiveTopicReader();
      this.readerClosedByUser = true;
    }
  }

  private dispatchTopicScrollRequest(floor: number, alignTail: boolean, focusPostFooter: boolean = false): void {
    if (floor <= 0) {
      return;
    }
    this.highlightedPostNumber = floor;
    this.scrollToPostNumber = floor;
    this.scrollToPostAlignTail = alignTail;
    this.scrollToPostFocusFooter = focusPostFooter;
    this.scrollToPostSeq += 1;
  }

  private clearActiveTopicReader(): void {
    TopicLastViewedFloorStore.flushPendingPersist();
    this.activeTopicId = 0;
    this.activeTopicDetail = null;
    this.mobileShowingDetail = false;
    this.feedCollapsed = false;
    this.readerActionsWidthVp = 0;
    this.readerModalOverlayActive = false;
    this.highlightedPostNumber = 0;
    this.scrollToPostNumber = 0;
    this.scrollToPostAlignTail = false;
    this.scrollToPostFocusFooter = false;
    this.activeResumedFromHistory = false;
    this.activeResumedFloor = 0;
    this.activeInitialScrollIndex = 0;
    this.activeInitialScrollOffset = 0;
    this.activeInitialFilterMode = '';
    this.activeLiveScrollIndex = 0;
    this.activeLiveScrollOffset = 0;
    this.activeLiveFilterMode = 'all';
    this.activeLiveReadingFloor = 1;
    if (this.isWideSplitLayout() && this.openTopics.length === 0 && !this.readerManuallyExpanded) {
      this.readerCollapsed = true;
    }
  }

  private findKnownTopicSummary(topicId: number): TopicSummary | null {
    for (let i = 0; i < this.topics.length; i++) {
      if (this.topics[i].id === topicId) {
        return this.topics[i];
      }
    }
    for (let i = 0; i < this.hotTopics.length; i++) {
      if (this.hotTopics[i].id === topicId) {
        return this.hotTopics[i];
      }
    }
    for (let i = 0; i < this.pmTopics.length; i++) {
      if (this.pmTopics[i].id === topicId) {
        return this.pmTopics[i];
      }
    }
    return null;
  }

  private detailHasFloor(detail: TopicDetail, destFloor: number): boolean {
    if (detail.posts.length === 0) {
      return false;
    }
    const needFloor: number = destFloor > 1 ? destFloor : 1;
    for (let i = 0; i < detail.posts.length; i++) {
      if (detail.posts[i].postNumber === needFloor) {
        return true;
      }
    }
    return false;
  }

  private getCachedTopicDetail(topicId: number, destFloor: number): TopicDetail | null {
    const entry: CachedTopicDetailEntry | undefined = this.topicDetailUiCache.get(topicId);
    if (entry === undefined) {
      return null;
    }
    if ((Date.now() - entry.cachedAtMs) > TOPIC_DETAIL_CACHE_TTL_MS) {
      this.topicDetailUiCache.delete(topicId);
      return null;
    }
    const knownSummary: TopicSummary | null = this.findKnownTopicSummary(topicId);
    if (
      knownSummary !== null &&
      (knownSummary.highestPostNumber > entry.detail.highestPostNumber || knownSummary.postsCount > entry.detail.postsCount)
    ) {
      this.topicDetailUiCache.delete(topicId);
      return null;
    }
    if (!this.detailHasFloor(entry.detail, destFloor)) {
      return null;
    }
    // LRU touch
    this.topicDetailUiCache.delete(topicId);
    this.topicDetailUiCache.set(topicId, entry);
    return entry.detail;
  }

  private putCachedTopicDetail(incoming: TopicDetail, replace: boolean = false): void {
    if (incoming.id <= 0) {
      return;
    }
    const nowMs: number = Date.now();
    let toStore: TopicDetail = incoming;
    const existing: CachedTopicDetailEntry | undefined = this.topicDetailUiCache.get(incoming.id);
    if (
      !replace &&
      existing !== undefined &&
      (nowMs - existing.cachedAtMs) <= TOPIC_DETAIL_CACHE_TTL_MS &&
      existing.detail.posts.length > 0
    ) {
      const mergedByNum: Map<number, PostItem> = new Map<number, PostItem>();
      for (let i = 0; i < existing.detail.posts.length; i++) {
        mergedByNum.set(existing.detail.posts[i].postNumber, existing.detail.posts[i]);
      }
      for (let i = 0; i < incoming.posts.length; i++) {
        mergedByNum.set(incoming.posts[i].postNumber, incoming.posts[i]);
      }
      const mergedPosts: PostItem[] = [];
      mergedByNum.forEach((p: PostItem) => {
        mergedPosts.push(p);
      });
      mergedPosts.sort((a: PostItem, b: PostItem) => a.postNumber - b.postNumber);
      toStore = incoming.cloneWithPosts(mergedPosts);
      if (existing.detail.streamIds.length > toStore.streamIds.length) {
        const preservedStream: number[] = existing.detail.streamIds.slice();
        for (let i = 0; i < incoming.posts.length; i++) {
          const pid: number = incoming.posts[i].id;
          if (pid > 0 && preservedStream.indexOf(pid) < 0) {
            preservedStream.push(pid);
          }
        }
        toStore.streamIds = preservedStream;
      }
    }
    if (this.topicDetailUiCache.has(incoming.id)) {
      this.topicDetailUiCache.delete(incoming.id);
    }
    this.topicDetailUiCache.set(incoming.id, new CachedTopicDetailEntry(toStore, nowMs));
    while (this.topicDetailUiCache.size > TOPIC_DETAIL_CACHE_MAX) {
      const oldest = this.topicDetailUiCache.keys().next();
      if (oldest.done) {
        break;
      }
      this.topicDetailUiCache.delete(oldest.value);
    }
  }

  private hasUnloadedTailBeforeNewReply(detail: TopicDetail, newPostNumber: number): boolean {
    if (detail.posts.length === 0) {
      return true;
    }
    const lastLoaded: PostItem = detail.posts[detail.posts.length - 1];
    return newPostNumber > lastLoaded.postNumber + 1;
  }

  private mergePostIntoDetail(detail: TopicDetail, incoming: PostItem, isEdit: boolean): TopicDetail {
    const mergedPost: PostItem = incoming.cloneUpdated();
    let existing: PostItem | null = null;
    for (let i = 0; i < detail.posts.length; i++) {
      const candidate: PostItem = detail.posts[i];
      if ((mergedPost.id > 0 && candidate.id === mergedPost.id) || candidate.postNumber === mergedPost.postNumber) {
        existing = candidate;
        break;
      }
    }

    if (existing !== null) {
      if (mergedPost.authorBadges.length === 0 && existing.authorBadges.length > 0) {
        mergedPost.authorBadges = existing.authorBadges.slice();
      }
      if (isEdit) {
        if (mergedPost.reactions.length === 0 && existing.reactions.length > 0) {
          mergedPost.reactions = existing.reactions.slice();
        }
        if (mergedPost.boosts.length === 0 && existing.boosts.length > 0) {
          mergedPost.boosts = existing.boosts.slice();
        }
        if (mergedPost.likeCount === 0 && existing.likeCount > 0) {
          mergedPost.likeCount = existing.likeCount;
          mergedPost.likedByMe = existing.likedByMe;
        }
        if (mergedPost.myReactionId.length === 0 && existing.myReactionId.length > 0) {
          mergedPost.myReactionId = existing.myReactionId;
        }
        if (mergedPost.replyCount === 0 && existing.replyCount > 0) {
          mergedPost.replyCount = existing.replyCount;
        }
        if (mergedPost.replyToPostNumber <= 0 && existing.replyToPostNumber > 0) {
          mergedPost.replyToPostNumber = existing.replyToPostNumber;
          mergedPost.replyToUsername = existing.replyToUsername;
          mergedPost.replyToAvatarTemplate = existing.replyToAvatarTemplate;
        }
        if (!mergedPost.bookmarked && existing.bookmarked) {
          mergedPost.bookmarked = existing.bookmarked;
          mergedPost.bookmarkId = existing.bookmarkId;
          mergedPost.bookmarkName = existing.bookmarkName;
          mergedPost.bookmarkReminderAtIso = existing.bookmarkReminderAtIso;
        } else if (mergedPost.bookmarked && mergedPost.bookmarkReminderAtIso.length === 0 && existing.bookmarkReminderAtIso.length > 0) {
          mergedPost.bookmarkReminderAtIso = existing.bookmarkReminderAtIso;
        }
        mergedPost.isAcceptedAnswer = existing.isAcceptedAnswer;
        mergedPost.canAcceptAnswer = existing.canAcceptAnswer;
        mergedPost.isRead = existing.isRead;
      }
    } else if (!isEdit) {
      if (mergedPost.authorBadges.length === 0 && mergedPost.userId > 0) {
        for (let i = 0; i < detail.posts.length; i++) {
          if (detail.posts[i].userId === mergedPost.userId && detail.posts[i].authorBadges.length > 0) {
            mergedPost.authorBadges = detail.posts[i].authorBadges.slice();
            break;
          }
        }
      }
      if (mergedPost.replyToPostNumber > 0 && mergedPost.replyToUsername.length === 0) {
        for (let i = 0; i < detail.posts.length; i++) {
          if (detail.posts[i].postNumber === mergedPost.replyToPostNumber) {
            mergedPost.replyToUsername = detail.posts[i].username;
            mergedPost.replyToAvatarTemplate = detail.posts[i].avatarTemplate;
            break;
          }
        }
      }
      mergedPost.isRead = true;
    }

    const nextPosts: PostItem[] = [];
    let replaced: boolean = false;
    for (let i = 0; i < detail.posts.length; i++) {
      const p: PostItem = detail.posts[i];
      if ((mergedPost.id > 0 && p.id === mergedPost.id) || p.postNumber === mergedPost.postNumber) {
        nextPosts.push(mergedPost);
        replaced = true;
      } else if (!isEdit && existing === null && mergedPost.replyToPostNumber > 0 && p.postNumber === mergedPost.replyToPostNumber) {
        const parentCopy: PostItem = p.cloneUpdated();
        parentCopy.replyCount += 1;
        nextPosts.push(parentCopy);
      } else {
        nextPosts.push(p);
      }
    }
    if (!replaced) {
      nextPosts.push(mergedPost);
      nextPosts.sort((a: PostItem, b: PostItem) => a.postNumber - b.postNumber);
    }

    const nextStreamIds: number[] = detail.streamIds.slice();
    if (mergedPost.id > 0 && !nextStreamIds.includes(mergedPost.id)) {
      nextStreamIds.push(mergedPost.id);
    }

    const updated: TopicDetail = detail.cloneWithPosts(nextPosts);
    updated.streamIds = nextStreamIds;
    if (existing === null) {
      updated.postsCount = Math.max(detail.postsCount + 1, nextPosts.length);
    }
    updated.highestPostNumber = Math.max(detail.highestPostNumber, mergedPost.postNumber);
    updated.lastReadPostNumber = Math.max(detail.lastReadPostNumber, mergedPost.postNumber);
    return updated;
  }

  private async refreshActiveTopicInPlace(
    tid: number,
    targetFloor: number,
    alignTail: boolean,
    fallbackPost: PostItem | null,
    isEdit: boolean,
    dispatchScrollAfter: boolean = true
  ): Promise<void> {
    const reqSeq: number = ++this.topicRequestSeq;
    const sessSeq: number = this.accountSessionSeq;
    const res: ApiResult<TopicDetail> = await DiscourseClient.fetchTopicDetail(tid, targetFloor > 0 ? targetFloor : 0);
    if (reqSeq !== this.topicRequestSeq || sessSeq !== this.accountSessionSeq || this.activeTopicId !== tid) {
      return;
    }
    this.rateLimitUntilMs = DiscourseClient.getServerRateLimitUntilMs();
    if (res.ok && res.data !== null) {
      let hydrated: TopicDetail = res.data;
      if (fallbackPost !== null && fallbackPost.id > 0) {
        let found: boolean = false;
        for (let i = 0; i < hydrated.posts.length; i++) {
          if (hydrated.posts[i].id === fallbackPost.id || hydrated.posts[i].postNumber === fallbackPost.postNumber) {
            found = true;
            break;
          }
        }
        if (!found) {
          hydrated = this.mergePostIntoDetail(hydrated, fallbackPost, isEdit);
        }
      }
      this.activeTopicDetail = hydrated;
      this.syncPinnedTopicMetadataFromDetail(hydrated);
      this.putCachedTopicDetail(hydrated, true);
      if (this.keepOpenTopics) {
        this.upsertOpenTabFromDetail(hydrated);
        cacheOpenTopicView(this.openTopics, hydrated);
      }
      const maxLoadedFloor: number = hydrated.posts.length > 0
        ? hydrated.posts[hydrated.posts.length - 1].postNumber
        : 1;
      const actualMax: number = Math.max(1, hydrated.highestPostNumber, maxLoadedFloor);
      const resolvedFloor: number = targetFloor > 0
        ? Math.min(targetFloor, actualMax)
        : maxLoadedFloor;
      this.syncTopicDetailToLists(hydrated, resolvedFloor, true);
      if (dispatchScrollAfter && resolvedFloor > 0) {
        this.dispatchTopicScrollRequest(resolvedFloor, alignTail);
      }
    }
  }

  private async handleSubmittedReplyOrEdit(
    tid: number,
    pnum: number,
    submittedPost?: PostItem | null
  ): Promise<void> {
    const wasEdit: boolean = this.composerMode === 'edit';
    const editedOp: boolean = wasEdit && (pnum === 1 || this.composerReplyFloor === 1);
    this.showComposer = false;
    this.syncLocalMetrics();

    const validPost: PostItem | null = (submittedPost !== null && submittedPost !== undefined && submittedPost.id > 0)
      ? submittedPost
      : null;
    const targetFloor: number = (validPost !== null && validPost.postNumber > 0) ? validPost.postNumber : pnum;

    if (!wasEdit && validPost === null && targetFloor <= 0) {
      this.showToast('内容已提交审核，通过后将显示');
      return;
    }
    this.showToast(wasEdit ? '修改已保存' : '回复已发送');

    if (tid <= 0) {
      return;
    }
    if (tid === this.activeTopicId && this.activeTopicDetail !== null) {
      if (validPost !== null) {
        const needTailRefresh: boolean = !wasEdit && this.hasUnloadedTailBeforeNewReply(this.activeTopicDetail, targetFloor);
        const updated: TopicDetail = this.mergePostIntoDetail(this.activeTopicDetail, validPost, wasEdit);
        this.activeTopicDetail = updated;
        this.syncPinnedTopicMetadataFromDetail(updated);
        this.putCachedTopicDetail(updated);
        if (this.keepOpenTopics) {
          this.upsertOpenTabFromDetail(updated);
          cacheOpenTopicView(this.openTopics, updated);
        }
        this.syncTopicDetailToLists(updated, targetFloor, true);
        this.dispatchTopicScrollRequest(targetFloor, !wasEdit);
        if (needTailRefresh || editedOp) {
          this.refreshActiveTopicInPlace(tid, targetFloor, !wasEdit, validPost, wasEdit, needTailRefresh);
        }
      } else {
        const fallbackFloor: number = targetFloor > 0 ? targetFloor : (wasEdit ? 1 : 0);
        this.refreshActiveTopicInPlace(tid, fallbackFloor, !wasEdit, null, wasEdit);
      }
      return;
    }
    this.openTopic(tid, targetFloor, true);
  }

  private async openTopic(
    topicId: number,
    targetFloor: number = 0,
    forceReload: boolean = false,
    focusPostFooter: boolean = false,
    isManualRetry: boolean = false,
    fromAutoOpen: boolean = false,
    pushBackStack: boolean = false,
    restoredBackEntry: TopicBackStackEntry | null = null
  ): Promise<void> {
    if (topicId <= 0) {
      return;
    }
    DiagnosticLogger.recordBreadcrumb('Reader', 'openTopic#' + topicId.toString() + ' floor=' + targetFloor.toString());
    if (!fromAutoOpen) {
      this.closeBrowseTags();
      this.mobileShowingDetail = true;
      if (this.isWideSplitLayout() && this.activeTab !== 'home') {
        this.activeTab = 'home';
      }
    }
    // 站内跳楼快速路径（对齐 Android LinDoApp.kt:3606）：当前话题已加载且目标楼层已在列表中，直接定位无需清屏重拉
    if (!forceReload && restoredBackEntry === null && topicId === this.activeTopicId && this.activeTopicDetail !== null && !this.topicLoading && targetFloor > 0) {
      for (let i = 0; i < this.activeTopicDetail.posts.length; i++) {
        if (this.activeTopicDetail.posts[i].postNumber === targetFloor) {
          this.activeResumedFromHistory = false;
          this.activeResumedFloor = 0;
          this.dispatchTopicScrollRequest(targetFloor, false, focusPostFooter);
          return;
        }
      }
    }

    if (pushBackStack && this.activeTopicId > 0 && this.activeTopicId !== topicId) {
      const prevTab: OpenTopicTabEntry | null = this.keepOpenTopics
        ? findOpenTopicTab(this.openTopics, this.activeTopicId)
        : null;
      const prevScroll: OpenTopicScrollState | null = this.keepOpenTopics
        ? getOpenTopicScrollState(this.openTopics, this.activeTopicId)
        : null;
      const savedIdx: number = prevScroll !== null ? prevScroll.scrollIndex : this.activeLiveScrollIndex;
      const savedOff: number = prevScroll !== null ? prevScroll.scrollOffset : this.activeLiveScrollOffset;
      const savedFilter: string = (prevScroll !== null && prevScroll.filterMode.length > 0)
        ? prevScroll.filterMode
        : this.activeLiveFilterMode;
      const savedFloor: number = (prevTab !== null && prevTab.lastViewedFloor > 0)
        ? prevTab.lastViewedFloor
        : this.activeLiveReadingFloor;
      const retSource: string = this.userCardPausedForTopic
        ? 'userCard'
        : (this.searchPausedForTopic ? 'search' : '');
      this.topicBackStack.push(
        new TopicBackStackEntry(
          this.buildCurrentActiveTopicSummary(),
          savedIdx,
          savedOff,
          savedFilter,
          savedFloor,
          retSource
        )
      );
      this.topicBackStackDepth = this.topicBackStack.size;
    } else if (restoredBackEntry === null && !pushBackStack && !isManualRetry && !forceReload && this.activeTopicId !== topicId) {
      this.clearTopicBackStack();
    }

    const knownSummary: TopicSummary | null = this.findKnownTopicSummary(topicId);
    const serverLastReadFloor: number = knownSummary !== null
      ? Math.max(knownSummary.lastReadPostNumber, this.localReadFloors.get(topicId) ?? 0)
      : (this.localReadFloors.get(topicId) ?? 0);
    const highestPostNumber: number = knownSummary !== null
      ? Math.max(knownSummary.highestPostNumber, knownSummary.postsCount)
      : 0;
    const cachedTab: OpenTopicTabEntry | null = this.keepOpenTopics
      ? findOpenTopicTab(this.openTopics, topicId)
      : null;
    const restoredScroll: OpenTopicScrollState | null = restoredBackEntry !== null
      ? new OpenTopicScrollState(restoredBackEntry.scrollIndex, restoredBackEntry.scrollOffset, restoredBackEntry.filterMode)
      : null;
    const savedTabScroll: OpenTopicScrollState | null = restoredScroll !== null
      ? restoredScroll
      : (this.keepOpenTopics ? getOpenTopicScrollState(this.openTopics, topicId) : null);
    const openTabFloor: number = restoredBackEntry !== null && restoredBackEntry.floor > 0
      ? restoredBackEntry.floor
      : (cachedTab !== null ? cachedTab.lastViewedFloor : 0);
    const resolution: TopicOpenFloorResolution = TopicLastViewedFloorStore.resolveTopicOpenFloor(
      targetFloor,
      isManualRetry,
      forceReload,
      openTabFloor,
      this.rememberReadingFloor,
      TopicLastViewedFloorStore.get(topicId),
      serverLastReadFloor,
      highestPostNumber
    );
    let destFloor: number = resolution.targetFloor;
    let resumedFromHistory: boolean = resolution.resumedFromHistory;

    const reqSeq: number = ++this.topicRequestSeq;
    const sessSeq: number = this.accountSessionSeq;
    this.readerClosedByUser = false;
    if (this.isWideSplitLayout() && this.readerCollapsed) {
      this.readerCollapsed = false;
    }
    if (isManualRetry || forceReload) {
      DiscourseClient.prepareForManualRecovery();
    }
    this.activeTopicId = topicId;
    this.highlightedPostNumber = destFloor;
    this.scrollToPostAlignTail = false;
    this.scrollToPostFocusFooter = focusPostFooter;
    this.scrollToPostNumber = destFloor > 0 ? destFloor : 0;
    this.activeResumedFromHistory = false;
    this.activeResumedFloor = 0;
    const hasExplicitTarget: boolean = targetFloor > 0 || focusPostFooter;
    this.activeInitialScrollIndex = (!hasExplicitTarget && savedTabScroll !== null) ? savedTabScroll.scrollIndex : 0;
    this.activeInitialScrollOffset = (!hasExplicitTarget && savedTabScroll !== null) ? savedTabScroll.scrollOffset : 0;
    this.activeInitialFilterMode = (savedTabScroll !== null && savedTabScroll.filterMode.length > 0)
      ? savedTabScroll.filterMode
      : '';
    this.activeLiveScrollIndex = this.activeInitialScrollIndex;
    this.activeLiveScrollOffset = this.activeInitialScrollOffset;
    this.activeLiveFilterMode = this.activeInitialFilterMode.length > 0 ? this.activeInitialFilterMode : 'all';
    this.activeLiveReadingFloor = destFloor > 0 ? destFloor : 1;
    this.topicError = '';
    this.topicChallenge = false;

    // 90s 详情内存缓存命中（含过滤态标签页优先恢复、记忆楼层与多标签页缓存）
    if (!forceReload && !focusPostFooter) {
      if (
        cachedTab !== null &&
        cachedTab.filterMode !== 'all' &&
        cachedTab.cachedDetail !== null &&
        this.detailHasFloor(cachedTab.cachedDetail, destFloor)
      ) {
        this.activeTopicDetail = cachedTab.cachedDetail;
        this.topicLoading = false;
        this.upsertOpenTabFromDetail(cachedTab.cachedDetail);
        if (destFloor > 0 && targetFloor > 0) {
          this.dispatchTopicScrollRequest(destFloor, false, false);
        }
        return;
      }
      const freshCached: TopicDetail | null = this.getCachedTopicDetail(topicId, destFloor);
      if (freshCached !== null) {
        this.activeTopicDetail = freshCached;
        this.topicLoading = false;
        this.upsertOpenTabFromDetail(freshCached);
        cacheOpenTopicView(this.openTopics, freshCached);
        this.activeResumedFromHistory = resumedFromHistory && destFloor > 1 && this.activeInitialScrollIndex <= 0;
        this.activeResumedFloor = this.activeResumedFromHistory ? destFloor : 0;
        if (this.activeResumedFromHistory) {
          this.activeResumedBannerSeq += 1;
        }
        if (destFloor > 0 && (targetFloor > 0 || this.activeInitialScrollIndex <= 0)) {
          this.dispatchTopicScrollRequest(destFloor, false, false);
        }
        return;
      }
      if (cachedTab !== null && cachedTab.cachedDetail !== null && this.detailHasFloor(cachedTab.cachedDetail, destFloor)) {
        this.activeTopicDetail = cachedTab.cachedDetail;
        this.topicLoading = false;
      } else if (this.activeTopicDetail === null || this.activeTopicDetail.id !== topicId) {
        this.activeTopicDetail = null;
        this.topicLoading = true;
      }
    } else if (!forceReload || this.activeTopicDetail === null || this.activeTopicDetail.id !== topicId) {
      this.activeTopicDetail = null;
      this.topicLoading = true;
    }

    const shouldTrackVisit: boolean = !fromAutoOpen &&
      (this.currentUser !== null || ArkWebApiBridge.shared().hasAuthCookie());
    let res: ApiResult<TopicDetail> = await DiscourseClient.fetchTopicDetail(
      topicId,
      destFloor,
      '',
      false,
      shouldTrackVisit,
      false
    );
    if (reqSeq !== this.topicRequestSeq || sessSeq !== this.accountSessionSeq || this.activeTopicId !== topicId) {
      return;
    }
    // 记忆楼层已被删除/不可用时自动清理本地记录并回退主楼重试
    if (
      !res.ok &&
      !res.challengeRequired &&
      destFloor > 1 &&
      (res.status === 404 || res.status === 410 || res.status === 422 ||
        res.errorMessage.includes('不存在') || res.errorMessage.includes('不可用'))
    ) {
      DiagnosticLogger.info('NETWORK', 'Reader', 'Remembered floor #' + destFloor.toString() + ' unavailable for topic ' + topicId.toString() + '; falling back to OP');
      TopicLastViewedFloorStore.remove(topicId, true);
      destFloor = 0;
      resumedFromHistory = false;
      this.highlightedPostNumber = 0;
      this.scrollToPostNumber = 0;
      res = await DiscourseClient.fetchTopicDetail(topicId, 0, '', false, shouldTrackVisit, false);
      if (reqSeq !== this.topicRequestSeq || sessSeq !== this.accountSessionSeq || this.activeTopicId !== topicId) {
        return;
      }
    }

    this.topicLoading = false;
    this.rateLimitUntilMs = DiscourseClient.getServerRateLimitUntilMs();
    if (res.ok && res.data !== null) {
      this.activeTopicDetail = res.data;
      this.syncPinnedTopicMetadataFromDetail(res.data);
      this.putCachedTopicDetail(res.data, forceReload);
      this.upsertOpenTabFromDetail(res.data);
      cacheOpenTopicView(this.openTopics, res.data);
      if (!fromAutoOpen) {
        this.syncTopicDetailToLists(res.data, destFloor, false);
        SessionStore.recordVisitedTopic(
          res.data.id,
          res.data.title,
          res.data.categoryName,
          Math.max(destFloor > 0 ? destFloor : 1, res.data.lastReadPostNumber)
        );
        this.syncLocalMetrics();
      }
      this.activeResumedFromHistory = resumedFromHistory && !focusPostFooter && destFloor > 1 && this.activeInitialScrollIndex <= 0;
      this.activeResumedFloor = this.activeResumedFromHistory ? destFloor : 0;
      if (this.activeResumedFromHistory) {
        this.activeResumedBannerSeq += 1;
      }
      if (destFloor > 0 && (targetFloor > 0 || focusPostFooter || this.activeInitialScrollIndex <= 0)) {
        this.dispatchTopicScrollRequest(destFloor, false, focusPostFooter);
      }
    } else if (this.activeTopicDetail === null) {
      this.topicError = res.errorMessage;
      this.topicChallenge = res.challengeRequired;
    } else if (res.challengeRequired) {
      this.topicChallenge = true;
    }
  }

  private cloneNotificationWithRead(src: NotificationItem, read: boolean): NotificationItem {
    const copy: NotificationItem = new NotificationItem();
    copy.id = src.id;
    copy.notificationType = src.notificationType;
    copy.isPrivateMessage = src.isPrivateMessage;
    copy.read = read;
    copy.createdAtIso = src.createdAtIso;
    copy.topicId = src.topicId;
    copy.postNumber = src.postNumber;
    copy.slug = src.slug;
    copy.fancyTitle = src.fancyTitle;
    copy.actorUsername = src.actorUsername;
    copy.actingAvatarTemplate = src.actingAvatarTemplate;
    copy.displayExcerpt = src.displayExcerpt;
    copy.reactionIcon = src.reactionIcon;
    copy.count = src.count;
    copy.badgeId = src.badgeId;
    copy.badgeName = src.badgeName;
    copy.chatChannelId = src.chatChannelId;
    copy.chatMessageId = src.chatMessageId;
    copy.groupName = src.groupName;
    copy.customActionLabel = src.customActionLabel;
    return copy;
  }

  private async loadNotifications(reset: boolean = true): Promise<void> {
    if (this.currentUser === null) {
      return;
    }
    const sessSeq: number = this.accountSessionSeq;
    if (reset) {
      const reqSeq: number = ++this.notifRequestSeq;
      this.notificationsLoadingMore = false;
      this.notificationsLoadMoreError = false;
      this.notificationsLoading = true;
      this.notificationsError = '';
      this.lastNotifPollMs = Date.now();
      const res: ApiResult<NotificationPageResult> = await DiscourseClient.fetchNotificationsPage('', false);
      if (reqSeq !== this.notifRequestSeq || sessSeq !== this.accountSessionSeq) {
        return;
      }
      this.notificationsLoading = false;
      this.notificationsInitialized = true;
      if (res.ok && res.data !== null) {
        const overlaid: NotificationItem[] = DiscourseClient.overlayNotificationReadStates(
          res.data.items,
          this.localReadFloors
        );
        this.notifications = overlaid;
        this.pendingNotifications = false;
        this.notificationsNextUrl = res.data.nextPageUrl;
        this.notificationsHasMore = res.data.nextPageUrl.length > 0;
        this.reconcileUnreadFromNotifications(overlaid);
        if (this.notificationsScrollTopOnReset) {
          this.notificationsScrollTopOnReset = false;
          this.notificationsTopSignal += 1;
          this.notificationsAwayFromTop = false;
        }
      } else {
        this.notificationsScrollTopOnReset = false;
        this.notificationsError = res.errorMessage;
      }
      return;
    }
    if (this.notificationsLoading || this.notificationsLoadingMore || !this.notificationsHasMore || this.notificationsNextUrl.length === 0) {
      return;
    }
    const reqSeq: number = ++this.notifRequestSeq;
    this.notificationsLoadingMore = true;
    this.notificationsLoadMoreError = false;
    const res: ApiResult<NotificationPageResult> = await DiscourseClient.fetchNotificationsPage(this.notificationsNextUrl, false);
    if (reqSeq !== this.notifRequestSeq || sessSeq !== this.accountSessionSeq) {
      return;
    }
    this.notificationsLoadingMore = false;
    if (res.ok && res.data !== null) {
      const overlaidPage: NotificationItem[] = DiscourseClient.overlayNotificationReadStates(
        res.data.items,
        this.localReadFloors
      );
      const merged: NotificationItem[] = this.notifications.slice();
      const existingIds: Set<number> = new Set<number>();
      for (let i = 0; i < merged.length; i++) {
        existingIds.add(merged[i].id);
      }
      let addedCount: number = 0;
      for (let i = 0; i < overlaidPage.length; i++) {
        if (!existingIds.has(overlaidPage[i].id)) {
          merged.push(overlaidPage[i]);
          addedCount += 1;
        }
      }
      this.notifications = merged;
      this.notificationsNextUrl = res.data.nextPageUrl;
      this.notificationsHasMore = addedCount > 0 && res.data.nextPageUrl.length > 0;
    } else if (res.challengeRequired) {
      this.notificationsLoadMoreError = true;
      this.showToast('触发站点安全确认，请下拉刷新并完成验证');
    } else if (res.errorMessage.length > 0) {
      this.notificationsLoadMoreError = true;
      this.showToast(res.errorMessage);
    } else {
      this.notificationsLoadMoreError = true;
    }
  }

  private async handleMarkSingleNotificationRead(item: NotificationItem): Promise<void> {
    if (item.read) {
      return;
    }
    DiscourseClient.acknowledgeLocalNotificationRead(item.id);
    const nextList: NotificationItem[] = [];
    for (let i = 0; i < this.notifications.length; i++) {
      const n: NotificationItem = this.notifications[i];
      nextList.push(n.id === item.id ? this.cloneNotificationWithRead(n, true) : n);
    }
    this.notifications = nextList;
    this.reconcileUnreadFromNotifications(nextList);
    DiscourseClient.enqueueAutoMarkNotificationRead(item.id);
  }

  private async handleMarkAllRead(): Promise<void> {
    const res: ApiResult<boolean> = await DiscourseClient.markAllNotificationsRead();
    if (res.ok) {
      const knownIds: number[] = [];
      const updated: NotificationItem[] = [];
      for (let i = 0; i < this.notifications.length; i++) {
        knownIds.push(this.notifications[i].id);
        updated.push(this.cloneNotificationWithRead(this.notifications[i], true));
      }
      DiscourseClient.acknowledgeAllNotificationsRead(knownIds);
      this.notifications = updated;
      if (this.currentUser !== null) {
        const nextUser: CurrentUserProfile = this.cloneCurrentUser(this.currentUser);
        nextUser.unreadNotifications = 0;
        nextUser.unreadHighPriorityNotifications = 0;
        nextUser.allUnreadNotificationsCount = 0;
        nextUser.unreadPrivateMessages = 0;
        this.currentUser = nextUser;
      }
      this.latestPushNotif = null;
      this.evaluateLocalMessageNotifications();
      this.showToast('已全部标为已读');
    } else if (res.challengeRequired) {
      this.openWebModal('verify', LinDoCopy.WEB_MODAL_VERIFY_TITLE, 'https://linux.do/challenge', false, true);
    } else {
      this.showToast(res.errorMessage.length > 0 ? res.errorMessage : '操作失败');
    }
  }

  private async loadPrivateMessages(reset: boolean): Promise<void> {
    if (this.currentUser === null) {
      return;
    }
    const reqSeq: number = ++this.pmRequestSeq;
    const sessSeq: number = this.accountSessionSeq;
    if (reset) {
      this.pmPage = 0;
    }
    this.pmError = '';
    this.pmLoading = true;
    const targetPage: number = reset ? 0 : this.pmPage;
    const res: ApiResult<FeedPageResult> = await DiscourseClient.fetchPrivateMessages(
      this.currentUser.username,
      this.pmBox,
      targetPage
    );
    if (reqSeq !== this.pmRequestSeq || sessSeq !== this.accountSessionSeq) {
      return;
    }
    this.pmLoading = false;
    if (reset) {
      this.pmInitialized = true;
    }
    if (res.ok && res.data !== null) {
      const incoming: TopicSummary[] = this.applyLocalReadFloorsToList(res.data.topics);
      if (reset) {
        this.pmTopics = incoming;
      } else {
        const merged: TopicSummary[] = this.pmTopics.slice();
        const existingIds: Set<number> = new Set<number>();
        for (let i = 0; i < merged.length; i++) {
          existingIds.add(merged[i].id);
        }
        for (let i = 0; i < incoming.length; i++) {
          if (!existingIds.has(incoming[i].id)) {
            merged.push(incoming[i]);
          }
        }
        this.pmTopics = merged;
      }
      this.pmHasMore = res.data.hasMore;
      this.pmPage = res.data.nextPage;
      if (reset && this.pmBox === 'inbox') {
        this.reconcileUnreadFromPmInbox();
      }
      if (reset && this.pmScrollTopOnReset) {
        this.pmScrollTopOnReset = false;
        this.pmTopSignal += 1;
      }
    } else if (res.challengeRequired) {
      this.pmScrollTopOnReset = false;
      if (!reset) {
        this.pmError = '触发站点安全确认，请下拉刷新并完成验证';
        this.showToast('触发站点安全确认，请下拉刷新并完成验证');
      } else {
        this.openWebModal('verify', LinDoCopy.WEB_MODAL_VERIFY_TITLE, 'https://linux.do/');
      }
    } else {
      this.pmScrollTopOnReset = false;
      this.pmError = res.errorMessage;
    }
  }

  private promptGuestLogin(
    title: string = '登录后参与社区互动',
    subtitle: string = '点赞、回复、发帖及查看私有版块需要先登录你的 LINUX DO 账号。'
  ): void {
    this.guestGuideTitle = title;
    this.guestGuideSubtitle = subtitle;
    this.showGuestGuide = true;
  }

  private openComposerForNewTopic(): void {
    this.closeBrowseTags();
    if (this.currentUser === null) {
      this.promptGuestLogin('登录后发布新话题', '需要登录 LINUX DO 账号后才能发起讨论和编辑主题。');
      return;
    }
    this.composerMode = 'new_topic';
    this.composerTopicId = 0;
    this.composerReplyFloor = 0;
    this.composerReplyUser = '';
    this.composerQuote = '';
    this.composerEditPostId = 0;
    this.composerInitialRaw = '';
    this.composerInitialTitle = '';
    this.composerInitialCatId = this.selectedCategory !== null ? this.selectedCategory.id : 0;
    this.composerInitialTags = [];
    this.composerInitialRecipients = '';
    this.composerInitialDraftKey = '';
    this.showComposer = true;
  }

  private openComposerForReply(topicId: number, postNumber: number, targetAuthor: string, quotedText: string): void {
    if (this.currentUser === null) {
      this.promptGuestLogin('登录后参与回复讨论', '需要登录 LINUX DO 账号后才能在帖子内回复互动。');
      return;
    }
    this.composerMode = 'reply';
    this.composerTopicId = topicId;
    this.composerReplyFloor = postNumber;
    this.composerReplyUser = targetAuthor;
    this.composerQuote = quotedText;
    this.composerEditPostId = 0;
    this.composerInitialRaw = '';
    this.composerInitialTitle = '';
    this.composerInitialCatId = 0;
    this.composerInitialTags = [];
    this.composerInitialRecipients = '';
    this.composerInitialDraftKey = '';
    this.showComposer = true;
  }

  private openComposerForEdit(post: PostItem): void {
    if (this.currentUser === null) {
      this.promptGuestLogin('登录后编辑帖子内容');
      return;
    }
    this.composerMode = 'edit';
    this.composerTopicId = this.activeTopicId;
    this.composerReplyFloor = post.postNumber;
    this.composerReplyUser = '';
    this.composerQuote = '';
    this.composerEditPostId = post.id;
    this.composerInitialRaw = '';
    if (post.postNumber === 1 && this.activeTopicDetail !== null && this.activeTopicDetail.id === this.activeTopicId) {
      const fallbackSummary: TopicSummary | null = this.findKnownTopicSummary(this.activeTopicId);
      this.composerInitialTitle = this.activeTopicDetail.title;
      this.composerInitialCatId = this.activeTopicDetail.categoryId;
      this.composerInitialTags = this.activeTopicDetail.tags.length > 0
        ? this.activeTopicDetail.tags.slice()
        : (fallbackSummary !== null ? fallbackSummary.tags.slice() : []);
    } else {
      this.composerInitialTitle = '';
      this.composerInitialCatId = 0;
      this.composerInitialTags = [];
    }
    this.composerInitialRecipients = '';
    this.composerInitialDraftKey = '';
    this.showComposer = true;
  }

  private openComposerForPm(targetUsername: string): void {
    if (this.currentUser === null) {
      this.promptGuestLogin('登录后发送站内私信');
      return;
    }
    this.composerMode = 'new_pm';
    this.composerTopicId = 0;
    this.composerReplyFloor = 0;
    this.composerReplyUser = '';
    this.composerQuote = '';
    this.composerEditPostId = 0;
    this.composerInitialRaw = '';
    this.composerInitialTitle = '';
    this.composerInitialCatId = 0;
    this.composerInitialTags = [];
    this.composerInitialRecipients = targetUsername;
    this.composerInitialDraftKey = '';
    this.showComposer = true;
  }

  private openComposerFromDraft(draft: LocalDraftEntry): void {
    if (this.currentUser === null) {
      this.promptGuestLogin('登录后继续编辑草稿');
      return;
    }
    if (draft.action === 'new_topic') {
      this.composerMode = 'new_topic';
    } else if (draft.action === 'new_pm') {
      this.composerMode = 'new_pm';
    } else if (draft.action === 'edit' && draft.editPostId > 0) {
      this.composerMode = 'edit';
    } else {
      this.composerMode = 'reply';
    }
    this.composerTopicId = draft.topicId;
    this.composerReplyFloor = draft.replyToPostNumber;
    this.composerReplyUser = '';
    this.composerQuote = '';
    this.composerEditPostId = draft.action === 'edit' ? draft.editPostId : 0;
    this.composerInitialRaw = draft.raw;
    this.composerInitialTitle = draft.title;
    this.composerInitialCatId = draft.categoryId;
    if (draft.tags.length > 0) {
      this.composerInitialTags = draft.tags.slice();
    } else if (draft.action === 'edit' && draft.topicId > 0 && draft.replyToPostNumber <= 1) {
      const activeTags: string[] = (this.activeTopicDetail !== null && this.activeTopicDetail.id === draft.topicId)
        ? this.activeTopicDetail.tags
        : [];
      const fallbackSummary: TopicSummary | null = this.findKnownTopicSummary(draft.topicId);
      this.composerInitialTags = activeTags.length > 0
        ? activeTags.slice()
        : (fallbackSummary !== null ? fallbackSummary.tags.slice() : []);
    } else {
      this.composerInitialTags = [];
    }
    this.composerInitialRecipients = draft.recipients;
    this.composerInitialDraftKey = draft.draftKey;
    this.showComposer = true;
  }

  private handleCoreSiteVerifyPassed(meta?: CoreVerifiedEventMeta): void {
    const isSilent: boolean = meta !== undefined && meta.silent;
    const isAutoReplaying: boolean = meta !== undefined && meta.autoReplaying;
    const refreshBlocked: boolean = meta !== undefined ? meta.refreshBlocked : true;
    const now: number = Date.now();
    // M9: Deduplicate overlapping `lindo://verified` push event and `site_verify` completion.
    if (!isSilent) {
      if (now - this.lastCoreVerifyHandledAtMs < 1500) {
        return;
      }
      this.lastCoreVerifyHandledAtMs = now;
    }
    this.verifyAttentionNeeded = false;
    this.readingSyncVerifyNeeded = false;
    NetworkPolicyEngine.setVerifyAttentionNeeded(false);
    // Major 1: Synchronously clear verifying & background challenge cooldown BEFORE
    // `bumpMediaRecoveryEpoch()` so `PostRichContent.canResumePostImage()` is already true.
    ArkWebApiBridge.shared().clearPostVerifyCooldowns();
    TopicTimingsQueue.resumeAfterVerify();
    ArkWebApiBridge.shared().noteVerifyPassed(!isSilent).catch(() => {});
    this.bumpMediaRecoveryEpoch();
    const wakeVerifySessionSeq: number = this.accountSessionSeq;
    if (this.postVerifyAuxWakeTimerId >= 0) {
      clearTimeout(this.postVerifyAuxWakeTimerId);
      this.postVerifyAuxWakeTimerId = -1;
    }
    this.postVerifyAuxWakeTimerId = setTimeout(() => {
      this.postVerifyAuxWakeTimerId = -1;
      if (wakeVerifySessionSeq === this.accountSessionSeq) {
        HarmonyMessageBusClient.shared().onVerifiedOrRecovered();
      }
    }, 800);
    if (isSilent) {
      return;
    }
    const hadFeedChallenge: boolean = this.feedChallenge;
    const hadTopicChallenge: boolean = this.topicChallenge;
    const hadHotChallenge: boolean = this.hotChallenge;
    this.feedChallenge = false;
    this.topicChallenge = false;
    this.hotChallenge = false;
    this.qrNeedsVerify = false;
    DiscourseClient.prepareForManualRecovery(false);
    this.showToast('安全确认已通过');
    const pendingOAuthUri: string = this.pendingBrowserOAuthUriAfterVerify;
    this.pendingBrowserOAuthUriAfterVerify = '';
    if (pendingOAuthUri.length > 0) {
      this.handleBrowserOAuthRedirectUri(pendingOAuthUri, true);
      return;
    }
    const pendingQr: string = this.pendingQrRawAfterVerify;
    this.pendingQrRawAfterVerify = '';
    if (pendingQr.length > 0 && !this.qrAutoRetriedAfterVerify) {
      this.qrAutoRetriedAfterVerify = true;
      this.showQrSheet = true;
      this.redeemQrText(pendingQr, true);
      return;
    }
    if (this.showQrSheet && this.qrOverlayMode === 'generate' && this.qrGeneratedUri.length === 0) {
      this.generateCrossDeviceQr();
      return;
    }
    if (!this.showWelcome) {
      if (hadTopicChallenge && this.topicError.length === 0 && (!isAutoReplaying || this.activeTopicDetail === null)) {
        this.topicError = '需要完成站点安全验证';
      }
      if (hadFeedChallenge && this.feedError.length === 0) {
        this.feedError = '需要完成站点安全验证';
      }
      if (hadHotChallenge && this.hotError.length === 0) {
        this.hotError = '需要完成站点安全验证';
      }
      const onlySettledErrors: boolean = isAutoReplaying || !refreshBlocked;
      this.recoverSingleVisibleSurface(true, onlySettledErrors);
      if (!onlySettledErrors && this.activeTab === 'profile' && this.currentUser !== null && !this.userBadgesLoaded) {
        this.ensureUserBadgesLoaded();
      }
      this.schedulePostVerifyUnreadSync();
    }
  }

  private openWebModal(
    mode: WebModalMode,
    title: string,
    url: string,
    compactSheet: boolean = false,
    forceRefresh: boolean = false
  ): void {
    if (mode === 'verify') {
      // Round 14 (🔴 #8a): Guard against double-tap re-entry BEFORE awaiting cold-start readiness so
      // duplicate clicks never fire a second `site_verify` or clear pending OAuth/QR callbacks.
      if (this.coreSiteVerifyInFlight) {
        return;
      }
      this.coreSiteVerifyInFlight = true;
      const startVerify = async (): Promise<void> => {
        if (!await HarmonyLindoWebViewHost.shared().awaitAsyncBridgeReady(1500)) {
          this.coreSiteVerifyInFlight = false;
          this.showToast('核心网络组件未就绪，请稍后重试');
          return;
        }
        const cleanUrl: string = url.trim();
        const effectiveForceRefresh: boolean =
          forceRefresh || HarmonyLindoWebViewHost.isChallengeOrAuthPathUrl(cleanUrl);
        const effectiveUrl: string = effectiveForceRefresh &&
          (cleanUrl.length === 0 || cleanUrl === 'https://linux.do/' || cleanUrl === 'https://linux.do')
          ? 'https://linux.do/challenge'
          : cleanUrl;
        const verifyArgs: Record<string, Object> = {};
        verifyArgs['login'] = false;
        verifyArgs['isDark'] = this.palette.isDark;
        verifyArgs['manual'] = true;
        verifyArgs['forceRefresh'] = effectiveForceRefresh;
        if (effectiveUrl.startsWith('https://linux.do/')) {
          verifyArgs['url'] = effectiveUrl;
        }
        HarmonyLindoWebViewHost.shared().beginCoreExclusiveFlow();
        pauseAndDropPendingTopicTimingsForColdVerify();
        let flowReleased: boolean = false;
        const releaseFlow = (): void => {
          if (!flowReleased) {
            flowReleased = true;
            this.coreSiteVerifyInFlight = false;
            HarmonyLindoWebViewHost.shared().endCoreExclusiveFlow();
          }
        };
        try {
          const res = await LindoDiscourseClient.invokeCoreAsync('site_verify', verifyArgs);
          // Major 5: Release exclusive lease BEFORE recovery triggers media/QR/OAuth retries.
          releaseFlow();
          if (res.ok && res.data === true) {
            this.handleCoreSiteVerifyPassed();
          } else {
            // M9 / R10: Verification cancelled/dismissed — unconditionally clear persisted OAuth state
            // and in-memory callbacks so stale persisted pending OAuth never lingers across cancel/restart.
            QrAndOAuthFlowCoordinator.clearPendingBrowserOAuth();
            this.pendingBrowserOAuthUriAfterVerify = '';
            this.pendingQrRawAfterVerify = '';
            this.readingSyncVerifyNeeded = NetworkPolicyEngine.isReadingSyncVerifyNeeded();
          }
        } catch (_err) {
          releaseFlow();
          QrAndOAuthFlowCoordinator.clearPendingBrowserOAuth();
          this.pendingBrowserOAuthUriAfterVerify = '';
          this.pendingQrRawAfterVerify = '';
          this.readingSyncVerifyNeeded = NetworkPolicyEngine.isReadingSyncVerifyNeeded();
        } finally {
          releaseFlow();
        }
      };
      startVerify().catch(() => {
        this.coreSiteVerifyInFlight = false;
      });
      return;
    }
    if (mode === 'browse') {
      const owner: string = this.currentUser !== null ? this.currentUser.username : '';
      MiniAppLibrary.record(owner, url, title);
    }
    this.webModalMode = mode;
    this.webModalTitle = title;
    this.webModalUrl = url;
    this.webModalCompactSheet = mode === 'browse' && (compactSheet || LinuxDoSiteRules.isCompactBrowseWebUrl(url));
  }

  private async startWebLoginFlow(title: string = LinDoCopy.WEB_MODAL_LOGIN_TITLE): Promise<void> {
    this.pendingBrowserOAuthUriAfterVerify = '';
    QrAndOAuthFlowCoordinator.clearPendingBrowserOAuth();
    if (this.currentUser !== null) {
      await this.persistCurrentUserAccount(this.currentUser);
      const backup: string = ArkWebApiBridge.shared().getAuthCookiePair();
      this.pendingAddAccountBackupCookies = backup;
      if (!await SessionStore.savePendingAddAccountBackupCookies(backup)) {
        this.pendingAddAccountBackupCookies = '';
        this.showToast('无法安全备份当前账号，已取消添加');
        return;
      }
      if (!await ArkWebApiBridge.shared().clearAuthCookiesOnlyForAddAccount()) {
        this.showToast('账号切换未完成，请稍后重试');
        return;
      }
    } else {
      this.pendingAddAccountBackupCookies = '';
      await SessionStore.clearPendingAddAccountBackupCookies();
      // 未登录态若 ArkWeb 仍残留已失效的旧 `_t`，先清理登录 Cookie（保留 cf_clearance）再进入登录页
      if (ArkWebApiBridge.shared().hasAuthCookie()) {
        await ArkWebApiBridge.shared().clearAuthCookiesOnlyForAddAccount();
      }
    }
    this.webModalIsChat = false;
    this.openWebModal('login', title, 'https://linux.do/login', false);
  }

  private async startBrowserOAuthFlow(): Promise<void> {
    try {
      if (this.currentUser !== null) {
        await this.persistCurrentUserAccount(this.currentUser);
      }
      const req: BrowserOAuthRequest = await QrLoginCodec.generateBrowserOAuthRequest('Lindo');
      await SessionStore.savePendingBrowserOAuth(
        new PendingBrowserOAuth(req.privateKeyPem, req.nonce, req.createdAtMs)
      );
      const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const want: Want = {
        action: 'ohos.want.action.viewData',
        entities: ['entity.system.browsable'],
        uri: req.authUrl
      };
      ctx.startAbility(want).catch((err: BusinessError) => {
        DiagnosticLogger.warn('AUTH', 'BrowserOAuth', 'startAbility failed: ' + err.message);
        QrAndOAuthFlowCoordinator.clearPendingBrowserOAuth();
        this.showToast('无法拉起系统浏览器，请改用应用内网页登录');
      });
    } catch (err) {
      DiagnosticLogger.warn('AUTH', 'BrowserOAuth', 'generateBrowserOAuthRequest failed: ' + JSON.stringify(err));
      await QrAndOAuthFlowCoordinator.clearPendingBrowserOAuth();
      this.showToast('启动系统浏览器授权失败，请重试');
    }
  }

  private async handleBrowserOAuthRedirectUri(rawUri: string, isAutoRetry: boolean = false): Promise<void> {
    if (this.browserOAuthRedeeming) {
      return;
    }
    const pending: PendingBrowserOAuth | null = await SessionStore.loadPendingBrowserOAuth();
    if (pending === null || pending.privateKeyPem.length === 0 || pending.nonce.length === 0) {
      this.showToast('浏览器授权会话已失效，请重新发起');
      return;
    }
    const ageMs: number = Date.now() - pending.createdAtMs;
    if (ageMs < 0 || ageMs > QrLoginCodec.BROWSER_OAUTH_MAX_AGE_MS) {
      await QrAndOAuthFlowCoordinator.clearPendingBrowserOAuth();
      this.showToast('浏览器授权已超时，请重新发起');
      return;
    }
    const payload: BrowserOAuthPayload | null = await QrLoginCodec.decryptBrowserOAuthRedirect(
      rawUri,
      pending.privateKeyPem,
      pending.nonce
    );
    if (payload === null || payload.otp.trim().length === 0) {
      await QrAndOAuthFlowCoordinator.clearPendingBrowserOAuth();
      this.showToast('浏览器授权回调校验失败，请重试');
      return;
    }
    this.browserOAuthRedeeming = true;
    this.showToast('正在完成浏览器一键授权…');
    let res: ApiResult<CurrentUserProfile>;
    try {
      if (this.currentUser !== null) {
        await this.persistCurrentUserAccount(this.currentUser);
      }
      res = await DiscourseClient.exchangeUserApiKeyOtp(payload.otp, payload.apiKey, '');
    } finally {
      this.browserOAuthRedeeming = false;
    }
    if (res.ok && res.data !== null) {
      this.pendingBrowserOAuthUriAfterVerify = '';
      await QrAndOAuthFlowCoordinator.clearPendingBrowserOAuth();
      await SessionStore.clearPendingAddAccountBackupCookies();
      this.pendingAddAccountBackupCookies = '';
      ArkWebApiBridge.shared().notifyLoginSucceeded();
      await ArkWebApiBridge.shared().runUnderAccountSwitchGate(async () => {
        await ArkWebApiBridge.shared().clearSubdomainCookies();
      }).catch(() => this.showToast('清理子域会话超时，请稍后重试'));
      this.resetAccountScopedState(false);
      this.savedAccounts = await SessionStore.loadSavedAccounts();
      this.restoreOrClearFloorsForUsername(res.data.username);
      this.currentUser = res.data;
      this.hydrateCachedUserBadges(res.data.username);
      this.showWelcome = false;
      this.showGuestGuide = false;
      this.showAccountSwitcher = false;
      this.feedLoading = true;
      this.feedInitialized = false;
      SessionStore.saveLastUsername(res.data.username);
      SessionStore.setActiveReadHistoryOwner(res.data.username);
      this.syncLocalMetrics();
      await this.persistCurrentUserAccount(res.data);
      HarmonyLindoWebViewHost.shared().syncHostSessionAuth(
        true,
        res.data.username,
        res.data.id,
        ArkWebApiBridge.shared().getSessionGen()
      );
      this.showToast('已登录 @' + res.data.username);
      await this.refreshSessionAndInitialData();
    } else if (res.challengeRequired) {
      if (!isAutoRetry) {
        this.pendingBrowserOAuthUriAfterVerify = rawUri;
        this.showToast('需要完成站点安全确认后继续授权');
        this.openWebModal('verify', LinDoCopy.WEB_MODAL_VERIFY_TITLE, 'https://linux.do/');
      } else {
        this.pendingBrowserOAuthUriAfterVerify = '';
        await QrAndOAuthFlowCoordinator.clearPendingBrowserOAuth();
        this.showToast('安全确认后仍受限，请改用应用内网页登录');
      }
    } else {
      this.pendingBrowserOAuthUriAfterVerify = '';
      await QrAndOAuthFlowCoordinator.clearPendingBrowserOAuth();
      this.showToast(res.errorMessage.length > 0 ? res.errorMessage : '浏览器授权失败，请重试');
    }
  }

  private handleCloseWebModal(): void {
    const wasLogin: boolean = this.webModalMode === 'login';
    const wasChat: boolean = this.webModalIsChat;
    this.webModalMode = 'none';
    this.webModalCompactSheet = false;
    this.webModalIsChat = false;
    if (wasLogin && this.pendingAddAccountBackupCookies.length > 0 && !ArkWebApiBridge.shared().hasAuthCookie()) {
      const backup: string = this.pendingAddAccountBackupCookies;
      const activeUser: CurrentUserProfile | null = this.currentUser;
      const expectedUsername: string = activeUser !== null ? activeUser.username : '';
      const expectedGen: number = ArkWebApiBridge.shared().getSessionGen();
      this.pendingAddAccountBackupCookies = '';
      SessionStore.clearPendingAddAccountBackupCookies();
      if (expectedUsername.length > 0) {
        ArkWebApiBridge.shared().applyAccountCookies(backup, expectedGen).then(async (applied: boolean) => {
          const restoredGen: number = expectedGen + 1;
          if (!applied ||
            this.currentUser === null ||
            this.currentUser.username !== expectedUsername ||
            ArkWebApiBridge.shared().getSessionGen() !== restoredGen
          ) {
            return;
          }
          ArkWebApiBridge.shared().setCsrfOwner(expectedUsername, true);
          const persisted: boolean = await ArkWebApiBridge.shared().persistVerifiedSessionCookiesSerialized(
            backup,
            restoredGen,
            expectedUsername
          );
          if (!persisted ||
            this.currentUser === null ||
            this.currentUser.username !== expectedUsername ||
            ArkWebApiBridge.shared().getSessionGen() !== restoredGen
          ) {
            return;
          }
          HarmonyLindoWebViewHost.shared().syncHostSessionAuth(
            true,
            expectedUsername,
            this.currentUser.id,
            restoredGen,
            ArkWebApiBridge.shared().readCookies()
          );
        }).catch(() => {
          // ignore restore error
        });
      }
    } else if (wasLogin) {
      this.pendingAddAccountBackupCookies = '';
      SessionStore.clearPendingAddAccountBackupCookies();
      if (this.currentUser === null) {
        ArkWebApiBridge.shared().clearAuthCookiesOnlyForAddAccount().catch(() => {
          // ignore cleanup failure
        }).finally(() => {
          if (this.currentUser === null && !ArkWebApiBridge.shared().isSigningIn()) {
            HarmonyLindoWebViewHost.shared().syncHostSessionAuth(
              false,
              '',
              0,
              ArkWebApiBridge.shared().getSessionGen(),
              ArkWebApiBridge.shared().readCookies()
            );
          }
        });
      }
    }
    if (wasChat && this.currentUser !== null) {
      this.refreshDirectChatUnread();
    }
  }

  private openSystemBrowserDirect(url: string): void {
    const clean: string = url.trim();
    if (clean.length === 0) {
      return;
    }
    try {
      const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const lowerClean: string = clean.toLowerCase();
      const want: Want = (lowerClean.startsWith('https://') || lowerClean.startsWith('http://'))
        ? {
            action: 'ohos.want.action.viewData',
            entities: ['entity.system.browsable'],
            uri: clean
          }
        : {
            action: 'ohos.want.action.viewData',
            uri: clean
          };
      ctx.startAbility(want).catch((err: BusinessError) => {
        DiagnosticLogger.warn('SYSTEM', 'ExternalOpen', 'startAbility failed: ' + err.message);
        this.openWebModal('browse', '浏览网页', clean);
      });
    } catch (_err) {
      this.openWebModal('browse', '浏览网页', clean);
    }
  }

  private findCategoryByIdOrSlug(catId: number, catSlug: string): CategoryMeta | null {
    if (catId > 0) {
      const cached: CategoryMeta | null = DiscourseClient.getCategoryById(catId) ?? null;
      if (cached !== null) {
        return cached;
      }
      for (let i = 0; i < this.categories.length; i++) {
        if (this.categories[i].id === catId) {
          return this.categories[i];
        }
        for (let j = 0; j < this.categories[i].subcategories.length; j++) {
          if (this.categories[i].subcategories[j].id === catId) {
            return this.categories[i].subcategories[j];
          }
        }
      }
    }
    const slugLower: string = catSlug.trim().toLowerCase();
    if (slugLower.length > 0) {
      for (let i = 0; i < this.categories.length; i++) {
        if (this.categories[i].slug.toLowerCase() === slugLower) {
          return this.categories[i];
        }
        for (let j = 0; j < this.categories[i].subcategories.length; j++) {
          if (this.categories[i].subcategories[j].slug.toLowerCase() === slugLower) {
            return this.categories[i].subcategories[j];
          }
        }
      }
    }
    return null;
  }

  private async handleInternalRoute(route: LinuxDoInternalRoute, fromReader: boolean = false): Promise<void> {
    if (route.kind === 'topic') {
      if (route.topicId > 0) {
        this.openTopic(route.topicId, route.postNumber, false, false, false, false, fromReader);
      }
      return;
    }
    if (route.kind === 'post') {
      if (route.postId <= 0) {
        return;
      }
      const res: ApiResult<PostItem> = await DiscourseClient.fetchPostById(route.postId);
      if (res.ok && res.data !== null && res.data.topicId > 0) {
        this.openTopic(res.data.topicId, res.data.postNumber > 0 ? res.data.postNumber : 1, false, false, false, false, fromReader);
      } else if (res.challengeRequired) {
        this.openWebModal('verify', LinDoCopy.WEB_MODAL_VERIFY_TITLE, 'https://linux.do/');
      } else {
        this.openWebModal('browse', '站内帖子', 'https://linux.do/p/' + route.postId.toString());
      }
      return;
    }
    if (route.kind === 'user') {
      if (route.username.trim().length > 0) {
        this.openInspectUserCard(route.username.trim(), false);
      }
      return;
    }
    if (route.kind === 'category') {
      const matched: CategoryMeta | null = this.findCategoryByIdOrSlug(route.categoryId, route.categorySlug);
      if (matched !== null) {
        if (matched.readRestricted && this.currentUser === null) {
          this.promptGuestLogin('登录后浏览受限版块');
          return;
        }
        if (!this.isWideSplitLayout()) {
          this.clearActiveTopicReader();
        }
        this.selectedCategory = matched;
        this.selectedParentCategory = matched.parentCategoryId > 0
          ? this.findCategoryByIdOrSlug(matched.parentCategoryId, '')
          : (matched.subcategories.length > 0 ? matched : null);
        this.selectedTag = '';
        if (this.feedSort === 'follow') {
          this.feedSort = 'latest';
        }
        this.activeTab = 'home';
        this.loadFeed(true, false, true);
      } else {
        const fallbackUrl: string = route.categoryId > 0
          ? ('https://linux.do/c/' + encodeURIComponent(route.categorySlug) + '/' + route.categoryId.toString())
          : 'https://linux.do/categories';
        this.openWebModal('browse', '社区版块', fallbackUrl);
      }
      return;
    }
    if (route.kind === 'tag' && route.tag.trim().length > 0) {
      if (!this.isWideSplitLayout()) {
        this.clearActiveTopicReader();
      }
      this.selectedTag = route.tag.trim();
      this.selectedCategory = null;
      this.selectedParentCategory = null;
      if (this.feedSort === 'follow') {
        this.feedSort = 'latest';
      }
      this.activeTab = 'home';
      this.loadFeed(true, false, true);
      return;
    }
    if (route.kind === 'search') {
      if (!this.isWideSplitLayout()) {
        this.clearActiveTopicReader();
      }
      this.globalSearchQuery = route.searchQuery;
      this.searchQuerySeq += 1;
      this.searchPausedForTopic = false;
      this.searchSessionMounted = true;
      this.showGlobalSearch = true;
      return;
    }
    if (route.kind === 'chat') {
      this.openChatChannel(route.chatChannelId, route.chatMessageId);
      return;
    }
    if (route.kind === 'badges') {
      if (!this.isWideSplitLayout()) {
        this.mobileShowingDetail = false;
      }
      this.visitedProfileTab = true;
      this.activeTab = 'profile';
      this.openBadgesSignal += 1;
      this.ensureUserBadgesLoaded();
    }
  }

  private openCommunityDirectoryIfRootUrl(rawUrl: string): boolean {
    const clean: string = rawUrl.trim();
    if (clean === 'https://linux.do/apps' || clean === 'https://linux.do/apps/') {
      this.communityDirectoryMode = 'apps';
      return true;
    }
    if (clean === 'https://wiki.linux.do/' || clean === 'https://wiki.linux.do') {
      this.communityDirectoryMode = 'wiki';
      return true;
    }
    return false;
  }

  private openExternalUrlSafely(rawUrl: string, anchorText: string = ''): void {
    const clean: string = rawUrl.trim();
    if (clean.length === 0) {
      return;
    }
    if (this.openCommunityDirectoryIfRootUrl(clean)) {
      return;
    }
    const featureTarget: NativeFeature | null = FeatureLinks.resolveFeature(clean);
    if (featureTarget !== null) {
      this.handleNativeFeatureLink(featureTarget);
      return;
    }
    const route: LinuxDoInternalRoute | null = LinuxDoSiteRules.parseInternalRoute(clean);
    if (route !== null) {
      this.handleInternalRoute(route);
      return;
    }
    const assessment: ExternalUrlAssessment = LinuxDoSiteRules.classifyExternalUrl(clean, anchorText);
    if (assessment.tier === ExternalUrlSafetyTier.BLOCKED) {
      this.showToast(assessment.riskReason.length > 0 ? assessment.riskReason : '已拦截不安全链接');
      return;
    }
    if (assessment.tier === ExternalUrlSafetyTier.INTERNAL) {
      if (assessment.normalizedUrl.toLowerCase().startsWith('mailto:')) {
        this.openSystemBrowserDirect(assessment.normalizedUrl);
      } else {
        const specialSpec: ForumSpecialEmbedSpec | null = LinuxDoSiteRules.classifyForumSpecialEmbed(
          assessment.normalizedUrl,
          false,
          anchorText
        );
        const modalTitle: string = specialSpec !== null ? specialSpec.title : '站内页面';
        const useCompact: boolean = specialSpec !== null && specialSpec.compactSheet;
        this.openWebModal('browse', modalTitle, assessment.normalizedUrl, useCompact);
      }
      return;
    }
    if (assessment.tier === ExternalUrlSafetyTier.TRUSTED) {
      this.openExternalTargetDirect(assessment.normalizedUrl, anchorText);
      return;
    }
    this.pendingExternalAssessment = assessment;
  }

  private openChatChannel(channelId: number, _messageId: number, peerHint: string = ''): void {
    if (this.currentUser === null) {
      this.promptGuestLogin('登录后使用社区聊天');
      return;
    }
    if (channelId <= 0) {
      if (!this.isWideSplitLayout()) {
        this.mobileShowingDetail = false;
      }
      this.communityDirectoryMode = 'none';
      this.inspectUsername = '';
      this.showGlobalSearch = false;
      this.showPinnedTopicsSheet = false;
      this.visitedMessagesTab = true;
      this.activeTab = 'messages';
      this.messagesSubTab = 'chat';
      this.showNativeChatPanel = false;
      this.nativeChatChannelId = 0;
      this.nativeChatPeerHint = '';
      return;
    }
    this.chatPausedForTopic = false;
    this.nativeChatPeerHint = peerHint.trim();
    this.nativeChatChannelId = channelId;
    this.showNativeChatPanel = true;
  }

  private openChatInWebModal(chatUrl: string): void {
    const cleanUrl: string = chatUrl.trim().length > 0 ? chatUrl.trim() : 'https://linux.do/chat';
    this.webModalIsChat = true;
    this.openWebModal('browse', 'LINUX DO 聊天', cleanUrl);
  }

  private isStaffUserNow(): boolean {
    return this.currentUser !== null && (this.currentUser.admin || this.currentUser.moderator);
  }

  private currentOpUsername(): string {
    if (this.activeTopicDetail === null || this.activeTopicDetail.id !== this.composerTopicId) {
      return '';
    }
    return this.activeTopicDetail.opUsername;
  }

  private currentOpCookedHtml(): string {
    if (this.activeTopicDetail === null || this.activeTopicDetail.id !== this.composerTopicId) {
      return '';
    }
    for (let i = 0; i < this.activeTopicDetail.posts.length; i++) {
      if (this.activeTopicDetail.posts[i].postNumber === 1) {
        return this.activeTopicDetail.posts[i].cookedHtml;
      }
    }
    return '';
  }

  private copyPlainTextToClipboard(text: string, okToast: string): void {
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setData(data).then(() => {
        this.showToast(okToast);
      });
    } catch (_err) {
      this.showToast('复制失败');
    }
  }

  private async generateCrossDeviceQr(): Promise<void> {
    if (this.qrGenerating || this.currentUser === null) {
      return;
    }
    const sessSeq: number = this.accountSessionSeq;
    this.qrGenerating = true;
    this.qrStatusMsg = '';
    this.qrGeneratedUri = '';
    const res: ApiResult<string> = await DiscourseClient.generateCrossDeviceQrUri(this.currentUser.username);
    if (sessSeq !== this.accountSessionSeq) {
      this.qrGenerating = false;
      return;
    }
    if (!res.ok || res.data === null || res.data.trim().length === 0) {
      this.qrGenerating = false;
      if (res.challengeRequired) {
        this.qrNeedsVerify = true;
        this.qrStatusMsg = '当前需要通过安全验证后再生成登录口令';
        this.openWebModal('verify', LinDoCopy.WEB_MODAL_VERIFY_TITLE, 'https://linux.do/');
        return;
      }
      this.qrStatusMsg = res.errorMessage.length > 0 ? res.errorMessage : '生成登录二维码失败';
      return;
    }
    this.qrNeedsVerify = false;
    this.qrGeneratedUri = res.data.trim();
    this.qrGenerating = false;
  }

  private async pickQrFromAlbum(): Promise<void> {
    if (!canIUse('SystemCapability.Multimedia.Scan.ScanBarcode')) {
      this.qrStatusMsg = '当前设备不支持系统识图，请使用口令粘贴登录';
      return;
    }
    try {
      const picker: photoAccessHelper.PhotoViewPicker = new photoAccessHelper.PhotoViewPicker();
      const opts: photoAccessHelper.PhotoSelectOptions = new photoAccessHelper.PhotoSelectOptions();
      opts.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      opts.maxSelectNumber = 1;
      const result: photoAccessHelper.PhotoSelectResult = await picker.select(opts);
      const uris: string[] = result.photoUris;
      if (uris.length === 0) {
        return;
      }
      const decodeOpts: scanBarcode.ScanOptions = {
        scanTypes: [scanCore.ScanType.QR_CODE],
        enableMultiMode: false,
        enableAlbum: true
      };
      const results: Array<scanBarcode.ScanResult> = await detectBarcode.decode({ uri: uris[0] }, decodeOpts);
      if (results.length > 0 && (results[0].originalValue ?? '').trim().length > 0) {
        const scanned: string = (results[0].originalValue ?? '').trim();
        this.qrInputText = scanned;
        await this.redeemQrText(scanned);
      } else {
        this.qrStatusMsg = '未能从图片识别到 Lindo 登录二维码，请换一张或粘贴口令';
      }
    } catch (_err) {
      this.qrStatusMsg = '相册识图取消或未能识别到二维码';
    }
  }

  private openQrLoginModal(mode?: QrOverlayMode): void {
    // Adding another account always redeems a code, even with an active session.
    this.qrOverlayMode = this.currentUser === null || mode === 'scan' ? 'scan' : 'generate';
    if (this.qrOverlayMode === 'scan') {
      this.pendingBrowserOAuthUriAfterVerify = '';
      QrAndOAuthFlowCoordinator.clearPendingBrowserOAuth();
    }
    this.qrStatusMsg = '';
    this.qrNeedsVerify = false;
    this.showQrSheet = true;
    if (this.qrOverlayMode === 'generate' && this.qrGeneratedUri.length === 0) {
      this.generateCrossDeviceQr();
    }
  }

  private copyQrGeneratedUri(): void {
    if (this.qrGeneratedUri.length === 0) {
      return;
    }
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.qrGeneratedUri);
      pasteboard.getSystemPasteboard().setData(data).then(() => {
        this.showToast('已复制跨设备登录口令');
      });
    } catch (_err) {
      this.showToast('复制失败');
    }
  }

  private findCategoryByName(catName: string): CategoryMeta | null {
    for (let i = 0; i < this.categories.length; i++) {
      if (this.categories[i].name === catName) {
        return this.categories[i];
      }
      for (let j = 0; j < this.categories[i].subcategories.length; j++) {
        if (this.categories[i].subcategories[j].name === catName) {
          return this.categories[i].subcategories[j];
        }
      }
    }
    return null;
  }

  private async launchSystemQrScanner(): Promise<void> {
    if (!canIUse('SystemCapability.Multimedia.Scan.ScanBarcode')) {
      this.qrStatusMsg = '当前设备不支持系统扫码，请直接粘贴口令登录';
      return;
    }
    const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const options: scanBarcode.ScanOptions = {
      scanTypes: [scanCore.ScanType.QR_CODE],
      enableMultiMode: false,
      enableAlbum: true
    };
    try {
      const result: scanBarcode.ScanResult = await scanBarcode.startScanForResult(ctx, options);
      const scannedText: string = (result.originalValue ?? '').trim();
      if (scannedText.length > 0) {
        this.qrInputText = scannedText;
        await this.redeemQrText(scannedText);
      }
    } catch (err) {
      const bErr: BusinessError = err as BusinessError;
      if (bErr.code !== 1000500002) {
        this.qrStatusMsg = '扫码失败，可直接粘贴口令登录';
      }
    }
  }

  private resetAccountScopedState(isLogout: boolean): void {
    this.pendingHomeSessionSeq = -1;
    this.accountSessionSeq += 1;
    this.feedRequestSeq += 1;
    this.topicRequestSeq += 1;
    this.pmRequestSeq += 1;
    this.hotRequestSeq += 1;
    this.notifRequestSeq += 1;
    this.currentUser = null;
    ReaderDwellReadTracker.clearAll();
    LindoDiscourseClient.clearCache(false);
    // C7: Only clear Rust auth state on genuine logout (`isLogout === true`); during account switch or
    // login completion the caller immediately syncs the new account's cookies with `isLoggedIn = true`.
    if (isLogout) {
      HarmonyLindoWebViewHost.shared().syncHostSessionAuth(
        false,
        '',
        0,
        ArkWebApiBridge.shared().getSessionGen()
      );
    }
    this.showGlobalSearch = false;
    this.searchSessionMounted = false;
    this.searchPausedForTopic = false;
    this.inspectUsername = '';
    this.userCardPausedForTopic = false;
    this.visitedDiscoverTab = false;
    this.visitedMessagesTab = false;
    this.visitedProfileTab = false;
    this.leftNotificationsAtMs = 0;
    this.leftPmAtMs = 0;
    if (this.postVerifyUnreadTimerId >= 0) {
      clearTimeout(this.postVerifyUnreadTimerId);
      this.postVerifyUnreadTimerId = -1;
    }
    if (this.postVerifyAuxWakeTimerId >= 0) {
      clearTimeout(this.postVerifyAuxWakeTimerId);
      this.postVerifyAuxWakeTimerId = -1;
    }
    this.showComposer = false;
    this.activeTopicId = 0;
    this.activeTopicDetail = null;
    this.topicLoading = false;
    this.topicError = '';
    this.topicChallenge = false;
    this.highlightedPostNumber = 0;
    this.scrollToPostNumber = 0;
    this.scrollToPostAlignTail = false;
    this.scrollToPostFocusFooter = false;
    this.activeResumedFromHistory = false;
    this.activeResumedFloor = 0;
    this.activeInitialScrollIndex = 0;
    this.activeInitialScrollOffset = 0;
    this.activeInitialFilterMode = '';
    this.openTopics = [];
    this.clearTopicBackStack();
    this.showCloseAllTopicsConfirm = false;
    this.topicDetailUiCache.clear();
    this.categories = [];
    this.topics = [];
    this.feedPage = 0;
    this.feedHasMore = false;
    this.feedError = '';
    this.feedChallenge = false;
    this.feedRefreshing = false;
    this.refreshUpToDateNotice = false;
    this.loadMoreError = false;
    this.loadMoreErrorMessage = '';
    this.clearWarmupTimers();
    this.homeReadyForSession = false;
    this.notifPollFailureStreak = 0;
    this.notifPollNextAllowedMs = 0;
    if (this.refreshUpToDateTimerId >= 0) {
      clearTimeout(this.refreshUpToDateTimerId);
      this.refreshUpToDateTimerId = -1;
    }
    this.pendingFeedSnapshot = new PendingFeedSnapshot();
    this.pendingFeedHasMore = true;
    this.pendingNewCount = 0;
    this.rateLimitUntilMs = 0;
    this.lastFeedSyncedAtMs = 0;
    this.notifications = [];
    this.notificationsNextUrl = '';
    this.notificationsHasMore = false;
    this.pendingNotifications = false;
    this.notificationsAwayFromTop = false;
    this.notificationsLoading = false;
    this.notificationsLoadingMore = false;
    this.notificationsLoadMoreError = false;
    this.notificationsScrollTopOnReset = false;
    this.pmScrollTopOnReset = false;
    this.notificationsInitialized = false;
    this.notificationsError = '';
    this.messagesSubTab = 'notifications';
    this.messagesFilter = 'all';
    this.pmTopics = [];
    this.pmBox = 'inbox';
    this.pmPage = 0;
    this.pmHasMore = false;
    this.pmLoading = false;
    this.pmInitialized = false;
    this.pmError = '';
    this.hotTopics = [];
    this.hotTopicsByPeriod.clear();
    this.hotError = '';
    this.hotChallenge = false;
    this.hotInitialized = false;
    this.userBadges = [];
    this.userBadgesLoading = false;
    this.userBadgesLoaded = false;
    this.userBadgesAttempted = false;
    this.chatUnreadCount = 0;
    this.latestPushNotif = null;
    this.latestPushNotifOwner = '';
    this.latestPushNotifSeq = 0;
    this.lastEvaluatedPushNotifSeq = 0;
    HarmonyLocalNotificationBridge.reset();
    HarmonyMessageBusClient.shared().resetForSession();
    this.chatPollFailureStreak = 0;
    this.chatPollNextAllowedMs = 0;
    this.chatPollInFlight = false;
    this.notifPollInFlight = false;
    this.pendingForcedNotifPoll = false;
    this.pendingPushedPmHint = -1;
    this.pendingForcedChatPoll = false;
    this.messageCenterReadySeq = -1;
    this.lastNotifPollMs = 0;
    this.lastChatUnreadPollMs = 0;
    this.qrGeneratedUri = '';
    this.pendingQrRawAfterVerify = '';
    this.qrAutoRetriedAfterVerify = false;
    this.pendingBrowserOAuthUriAfterVerify = '';
    this.pendingWebLoginFloorSync = false;
    this.localReadFloors.clear();
    this.showPinnedTopicsSheet = false;
    this.pinnedSheetPausedForTopic = false;
    this.showNativeChatPanel = false;
    this.nativeChatChannelId = 0;
    this.nativeChatPeerHint = '';
    this.chatPausedForTopic = false;
    clearPendingTopicTimings();
    this.closeBrowseTags();
    DiscourseClient.clearAccountScopedCaches();
    SessionStore.clearCachedCategories();
    if (this.selectedCategory !== null && this.selectedCategory.readRestricted) {
      this.selectedCategory = null;
      this.selectedParentCategory = null;
    }
    if (isLogout) {
      SessionStore.setActiveReadHistoryOwner('');
      TopicLastViewedFloorStore.clear(true);
      this.syncPinnedTopicsOwner(true);
      if (this.feedSort === 'new' || this.feedSort === 'unread' || this.feedSort === 'follow') {
        this.feedSort = 'latest';
      }
    }
  }

  private isTopicPublicForGuest(topic: TopicSummary): boolean {
    if (topic.archetype === 'private_message') {
      return false;
    }
    if (topic.categoryId > 0) {
      const cat: CategoryMeta | undefined = DiscourseClient.getCategoryById(topic.categoryId);
      if (cat !== undefined && cat.readRestricted) {
        return false;
      }
    }
    return true;
  }

  private async handlePassiveSessionExpired(
    expectedSessionGen: number,
    authoritativeCoreExpiry: boolean = false
  ): Promise<void> {
    if (
      this.currentUser === null ||
      expectedSessionGen !== ArkWebApiBridge.shared().getSessionGen() ||
      ArkWebApiBridge.shared().isSigningIn()
    ) {
      return;
    }
    const expiredUsername: string = this.currentUser.username;
    const preservedHasMore: boolean = this.feedHasMore;
    const preservedPage: number = this.feedPage;

    if (!await ArkWebApiBridge.shared().clearAllSessionData(expectedSessionGen, true, authoritativeCoreExpiry)) {
      return;
    }
    // 保留非受限公开列表并清空旧账号未读标记（仅在 clearAllSessionData 成功确认后克隆更新，绝不提前原地修改 this.topics）
    const preservedPublicTopics: TopicSummary[] = [];
    for (let i = 0; i < this.topics.length; i++) {
      if (this.isTopicPublicForGuest(this.topics[i])) {
        const cleanTopic: TopicSummary = this.topics[i];
        cleanTopic.unreadPosts = 0;
        cleanTopic.unseen = false;
        preservedPublicTopics.push(cleanTopic);
      }
    }
    const clearedGen: number = ArkWebApiBridge.shared().getSessionGen();
    try {
      await SessionStore.markSavedAccountNeedsLogin(expiredUsername, true);
    } catch (_) {
      DiagnosticLogger.warn('AUTH', 'Index', 'Unable to mark expired account');
    }
    this.savedAccounts = await SessionStore.loadSavedAccounts();
    if (clearedGen !== ArkWebApiBridge.shared().getSessionGen() || ArkWebApiBridge.shared().isSigningIn()) {
      return;
    }
    SessionStore.saveGuestChoice('expired');
    this.resetAccountScopedState(true);
    this.sessionExpiredBannerUser = expiredUsername.length > 0 ? expiredUsername : 'guest';
    this.syncLocalMetrics();
    this.showToast('登录状态已过期，已切换为游客浏览，请重新登录');
    if (preservedPublicTopics.length > 0 && this.feedSort !== 'new' && this.feedSort !== 'unread' && this.feedSort !== 'follow') {
      this.topics = preservedPublicTopics;
      this.feedPage = preservedPage;
      this.feedHasMore = preservedHasMore;
      this.feedLoading = false;
      this.feedInitialized = true;
      this.homeReadyForSession = true;
      return;
    }
    const canReloadNow: boolean = !this.isAnyWebModalActive() &&
      !ArkWebApiBridge.shared().isVerifying() &&
      !ArkWebApiBridge.shared().isBackgroundChallengeCooldownActive() &&
      DiscourseClient.getServerRateLimitUntilMs() <= Date.now();
    if (canReloadNow) {
      this.feedLoading = true;
      this.feedInitialized = false;
      await this.loadFeed(true, false);
    }
  }

  private async redeemQrText(rawText: string, isAutoRetry: boolean = false): Promise<void> {
    if (this.qrBusy) {
      return;
    }
    if (!isAutoRetry) {
      this.qrAutoRetriedAfterVerify = false;
    }
    const parsed: QrParseResult = QrLoginCodec.parsePayload(rawText);
    if (!parsed.valid || parsed.payload === null) {
      this.qrStatusMsg = parsed.errorMessage;
      return;
    }
    this.qrBusy = true;
    this.qrStatusMsg = '正在兑换登录会话…';
    let res: ApiResult<CurrentUserProfile>;
    try {
      if (this.currentUser !== null) {
        await this.persistCurrentUserAccount(this.currentUser);
      }
      res = await DiscourseClient.redeemQrLogin(parsed.payload);
    } finally {
      this.qrBusy = false;
    }
    if (res.ok && res.data !== null) {
      this.qrAutoRetriedAfterVerify = false;
      this.pendingAddAccountBackupCookies = '';
      await SessionStore.clearPendingAddAccountBackupCookies();
      ArkWebApiBridge.shared().notifyLoginSucceeded();
      await ArkWebApiBridge.shared().runUnderAccountSwitchGate(async () => {
        await ArkWebApiBridge.shared().clearSubdomainCookies();
      }).catch(() => this.showToast('清理子域会话超时，请稍后重试'));
      this.resetAccountScopedState(false);
      this.savedAccounts = await SessionStore.loadSavedAccounts();
      // 按新账号恢复或清空阅读楼层记忆，避免把上一个账号的楼层写入新账号
      this.restoreOrClearFloorsForUsername(res.data.username);
      this.currentUser = res.data;
      this.hydrateCachedUserBadges(res.data.username);
      this.feedLoading = true;
      this.feedInitialized = false;
      SessionStore.saveLastUsername(res.data.username);
      SessionStore.setActiveReadHistoryOwner(res.data.username);
      this.showWelcome = false;
      this.showQrSheet = false;
      this.qrNeedsVerify = false;
      this.qrInputText = '';
      this.qrStatusMsg = '';
      this.syncLocalMetrics();
      await this.persistCurrentUserAccount(res.data);
      HarmonyLindoWebViewHost.shared().syncHostSessionAuth(
        true,
        res.data.username,
        res.data.id,
        ArkWebApiBridge.shared().getSessionGen()
      );
      this.loadUserBadges(res.data.username);
      this.showToast('已登录 @' + res.data.username);
      this.loadCategories();
      await this.loadFeed(true, false);
      this.loadHotTopics(true);
      this.loadNotifications(true);
      this.refreshDirectChatUnread();
      if (this.pendingDirectChatRecipientAfterLogin.length > 0) {
        const chatTarget: string = this.pendingDirectChatRecipientAfterLogin;
        this.pendingDirectChatRecipientAfterLogin = '';
        if (chatTarget.toLowerCase() !== res.data.username.toLowerCase()) {
          this.startDirectChatWithUser(chatTarget);
        }
      }
    } else if (res.challengeRequired) {
      this.qrNeedsVerify = true;
      if (!isAutoRetry && !this.qrAutoRetriedAfterVerify) {
        this.pendingQrRawAfterVerify = rawText;
        this.qrStatusMsg = '当前触发站点安全确认，请先完成验证后继续兑换';
        this.openWebModal('verify', LinDoCopy.WEB_MODAL_VERIFY_TITLE, 'https://linux.do/');
      } else {
        this.pendingQrRawAfterVerify = '';
        this.qrStatusMsg = '安全确认后仍受限，请检查网络代理或手动点“去验证”重试';
      }
    } else {
      this.qrNeedsVerify = false;
      this.qrStatusMsg = res.errorMessage;
    }
  }

  private reloginSavedAccount(acc: SavedAccountEntry): void {
    this.showAccountSwitcher = false;
    this.showGuestGuide = false;
    this.startWebLoginFlow('重新登录 @' + acc.username);
  }

  private switchToSavedAccountByUsername(username: string): void {
    const lower: string = username.trim().toLowerCase();
    for (let i = 0; i < this.savedAccounts.length; i++) {
      if (this.savedAccounts[i].username.toLowerCase() === lower) {
        this.switchToSavedAccount(this.savedAccounts[i]);
        return;
      }
    }
  }

  private accountSwitching: boolean = false;

  private async switchToSavedAccount(acc: SavedAccountEntry): Promise<void> {
    if (this.accountSwitching) {
      return;
    }
    this.accountSwitching = true;
    try {
      this.pendingBrowserOAuthUriAfterVerify = '';
      this.pendingDirectChatRecipientAfterLogin = '';
      QrAndOAuthFlowCoordinator.clearPendingBrowserOAuth();
      if (this.currentUser !== null) {
        if (this.currentUser.username.toLowerCase() === acc.username.toLowerCase()) {
          this.showAccountSwitcher = false;
          return;
        }
        await this.persistCurrentUserAccount(this.currentUser);
      }
      // 重新读取最新持久化的多账号快照，确保后台轮换过的新 `_t` 被准确采用（LD-117）
      const latestAccounts: SavedAccountEntry[] = await SessionStore.loadSavedAccounts();
      this.savedAccounts = latestAccounts;
      let targetAcc: SavedAccountEntry = acc;
      for (let i = 0; i < latestAccounts.length; i++) {
        if (latestAccounts[i].username.toLowerCase() === acc.username.toLowerCase()) {
          targetAcc = latestAccounts[i];
          break;
        }
      }
      if (targetAcc.needsLogin || targetAcc.cookies.trim().length === 0) {
        this.reloginSavedAccount(targetAcc);
        return;
      }
      const expectedGen: number = ArkWebApiBridge.shared().getSessionGen();
      const ok: boolean = await ArkWebApiBridge.shared().applyAccountCookies(targetAcc.cookies, expectedGen);
      if (!ok) {
        this.showToast('切换账号未完成，请重试');
        return;
      }
      this.showAccountSwitcher = false;
      this.showGuestGuide = false;
      this.showWelcome = false;
      this.resetAccountScopedState(false);
      // C7: Sync switched account cookies into Rust BridgeEngine BEFORE refreshing session data.
      HarmonyLindoWebViewHost.shared().syncHostSessionAuth(
        true,
        targetAcc.username,
        0,
        ArkWebApiBridge.shared().getSessionGen(),
        targetAcc.cookies
      );
      SessionStore.setActiveReadHistoryOwner(targetAcc.username);
      this.syncPinnedTopicsOwner(true);
      TopicLastViewedFloorStore.restore(targetAcc.lastViewedFloors);
      SessionStore.saveLastViewedFloors(targetAcc.lastViewedFloors);
      this.feedLoading = true;
      this.feedInitialized = false;
      this.showToast('正在切换至 @' + targetAcc.username);
      await this.refreshSessionAndInitialData(true);
      if (this.currentUser === null && !this.feedChallenge && !ArkWebApiBridge.shared().isVerifying()) {
        await SessionStore.markSavedAccountNeedsLogin(targetAcc.username, true);
        this.savedAccounts = await SessionStore.loadSavedAccounts();
        this.showToast('@' + targetAcc.username + ' 登录已失效，请重新登录');
      }
    } finally {
      this.accountSwitching = false;
    }
  }

  private async handleLogout(): Promise<void> {
    this.pendingBrowserOAuthUriAfterVerify = '';
    this.pendingDirectChatRecipientAfterLogin = '';
    QrAndOAuthFlowCoordinator.clearPendingBrowserOAuth();
    if (!await ArkWebApiBridge.shared().clearAllSessionData()) {
      this.showToast('退出未完成，请稍后重试');
      return;
    }
    SessionStore.saveGuestChoice('welcome');
    this.resetAccountScopedState(true);
    this.feedLoading = true;
    this.feedInitialized = false;
    this.syncLocalMetrics();
    this.showToast('已退出登录');
    await this.loadFeed(true, false);
  }

  private async removeSavedAccount(username: string): Promise<void> {
    try {
      await SessionStore.removeSavedAccount(username);
    } catch (_) {
      this.showToast('移除账号失败，请稍后重试');
      return;
    }
    SessionStore.saveUserBadgesRaw(username, '');
    this.savedAccounts = await SessionStore.loadSavedAccounts();
    this.showToast('已移除 @' + username);
  }

  private async finishWebModalLoginSucceeded(): Promise<void> {
    this.pendingAddAccountBackupCookies = '';
    await SessionStore.clearPendingAddAccountBackupCookies();
    this.webModalMode = 'none';
    this.webModalCompactSheet = false;
    this.webModalIsChat = false;
    this.showWelcome = false;
    this.showGuestGuide = false;
    this.showAccountSwitcher = false;
    ArkWebApiBridge.shared().notifyLoginSucceeded();
    await ArkWebApiBridge.shared().runUnderAccountSwitchGate(async () => {
      await ArkWebApiBridge.shared().clearSubdomainCookies();
    }).catch(() => this.showToast('清理子域会话超时，请稍后重试'));
    // B-2: 保留楼层记忆至 refreshSessionAndInitialData 查明登录用户名后再按账号精准恢复或清空
    this.resetAccountScopedState(false);
    // C7/M4: Sync freshly logged-in web modal cookies into Rust BridgeEngine BEFORE refreshing session data,
    // hydrating `CfClearanceAuthority` first if `cf_clearance` is present and passing explicit readCookies +
    // deferBrowserTSweep=true so Rust keeps authenticated state intact until `refreshSessionAndInitialData` resolves username.
    const loginRawCookies: string = ArkWebApiBridge.shared().readCookies();
    const loginCf: string = HarmonyLindoWebViewHost.extractCookieValue(loginRawCookies, 'cf_clearance');
    if (loginCf.length > 0) {
      NetworkPolicyEngine.cfClearanceAuthority.noteVerifyRotated(loginCf);
    }
    HarmonyLindoWebViewHost.shared().syncHostSessionAuth(
      true,
      '',
      0,
      ArkWebApiBridge.shared().getSessionGen(),
      loginRawCookies,
      true
    );
    this.pendingWebLoginFloorSync = true;
    this.feedLoading = true;
    this.feedInitialized = false;
    this.showToast('登录成功');
    await this.refreshSessionAndInitialData();
  }

  private toggleThemeModeQuick(): void {
    const nextIsDark: boolean = !this.palette.isDark;
    const nextMode: AppearanceMode = nextIsDark ? 'dark' : 'light';
    this.appearanceMode = nextMode;
    SessionStore.saveAppearance(nextMode);
    this.rebuildPalette();
  }

  @Builder
  private primaryTabArea() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 常驻首页 Feed 实例（仅切换显隐，避免切 Tab 或折叠/展开时丢失滚动位置）
      FeedTabView({
        tagBarExpanded: this.showBrowseTags,
        onSetTagBar: (open: boolean) => { this.showBrowseTags = open; },
        onSelectFeedTag: (value: string) => {
          this.closeBrowseTags();
          if (this.selectedTag !== value) {
            this.selectedTag = value;
            if (value.length > 0 && this.feedSort === 'follow') {
              this.feedSort = 'latest';
            }
            this.loadFeed(true, false, true);
          }
        },
        palette: this.palette,
        fontScale: this.currentFontScale(),
        topAvoidVp: this.topAvoidVp,
        bottomClearanceVp: this.shouldShowFloatingBottomNav() ? Math.max(96 + this.bottomAvoidVp, this.rootDockClearanceVp() + 20) : (this.bottomAvoidVp + 16),
        isLoggedIn: this.currentUser !== null,
        currentUser: this.currentUser,
        sortKey: this.feedSort,
        latestSubFilter: this.latestSubFilter,
        mutedCategoryNewFallback: this.feedMutedCategoryNewFallback,
        topPeriod: this.topPeriod,
        categories: this.categories,
        selectedCategory: this.selectedCategory,
        selectedParentCategory: this.selectedParentCategory,
        selectedTag: this.selectedTag,
        showHomeMotto: this.showHomeMotto,
        showFeedCreatedTime: this.showFeedCreatedTime,
        showFeedBookmarkBadge: this.showFeedBookmarkBadge,
        showFeedTopicExcerpt: this.showFeedTopicExcerpt,
        hideMascot: this.lightweight,
        appIconArtwork: this.appIconArtwork,
        keepOpenTopics: this.keepOpenTopics,
        openTopics: this.openTopics,
        activeTopicId: this.activeTopicId,
        isCompact: this.isCompactFeed,
        isWideSplit: this.isWideSplitLayout(),
        readerCollapsed: this.readerCollapsed,
        enableAnimations: this.enableAnimations,
        visitedTopicIds: this.visitedTopicIds,
        topics: this.topics,
        selectedTopicId: this.isWideSplitLayout() ? this.activeTopicId : 0,
        loading: this.feedLoading,
        initialized: this.feedInitialized,
        refreshing: this.feedRefreshing,
        hasMore: this.feedHasMore,
        loadMoreError: this.loadMoreError,
        loadMoreErrorMessage: this.loadMoreErrorMessage,
        errorMessage: this.feedError,
        challengeRequired: this.feedChallenge,
        loopHintVisible: this.loopHintVisible,
        notificationUnreadCount: this.currentUser !== null ? messageBadgeTotal(this.currentUser.effectiveUnreadCount, this.chatUnreadCount) : 0,
        refreshUpToDateNotice: this.refreshUpToDateNotice,
        pendingNewCount: this.latestSubFilter === 'activity' ? this.pendingNewCount : 0,
        pendingNewTopicsOnly: this.feedSort === 'latest' && this.pendingFeedNewTopicsOnly,
        customTopRangeConfig: this.customTopRangeConfig,
        rateLimitUntilMs: this.rateLimitUntilMs,
        scrollToTopSignal: this.homeScrollToTopSignal,
        echRoutingMode: this.echRoutingMode,
        networkTestRunning: this.networkTestRunning,
        networkTestResult: this.networkTestResult,
        pinnedTopicCount: this.pinnedTopics.length,
        onFocusChromeVisibleChange: (visible: boolean) => {
          if (this.homeFocusChromeVisible !== visible) {
            this.homeFocusChromeVisible = visible;
          }
        },
        activeAnnouncement: this.activeAnnouncement,
        onOpenAnnouncementTopic: (tid: number) => {
          if (tid > 0) {
            this.openTopic(tid, 0);
          }
        },
        onDismissAnnouncement: (id: string) => {
          this.dismissAppAnnouncement(id);
        },
        onOpenPinnedTopics: () => {
          this.closeBrowseTags();
          this.showPinnedTopicsSheet = true;
        },
        onEchRoutingModeChange: (mode: string) => {
          this.handleEchRoutingModeChange(mode);
        },
        onSwitchNetworkModeAndRetry: (mode: string) => {
          this.handleSwitchNetworkModeAndRetryFeed(mode);
        },
        onTestConnection: () => {
          this.handleTestForumConnection();
        },
        onSelectOpenTopic: (entry: OpenTopicTabEntry) => {
          this.openTopic(entry.id, 0);
        },
        onCloseOpenTopic: (tid: number) => {
          this.closeOpenTopicTab(tid);
        },
        onCloseAllOpenTopics: () => {
          this.requestCloseAllOpenTopics();
        },
        onToggleReaderPaneCollapse: () => {
          const next: boolean = !this.readerCollapsed;
          this.readerCollapsed = next;
          this.readerManuallyExpanded = !next;
          this.readerManuallyCollapsed = next;
          if (next) {
            this.feedCollapsed = false;
            this.readerActionsWidthVp = 0;
          }
        },
        onSelectSort: (key: FeedSortKey) => {
          const changed: boolean = key !== this.feedSort ||
            (key === 'follow' && (this.selectedCategory !== null || this.selectedTag.length > 0));
          if (!changed) {
            // v1.1.59 对齐：重按当前排序 Tab 时优先应用新动态，否则回顶/刷新
            if (this.pendingNewCount > 0) {
              this.applyPendingNewTopics();
            } else {
              this.homeScrollToTopSignal += 1;
            }
            return;
          }
          if (key === 'follow') {
            this.selectedCategory = null;
            this.selectedParentCategory = null;
            this.selectedTag = '';
          }
          this.feedSort = key;
          this.latestSubFilter = 'activity';
          this.feedMutedCategoryNewFallback = false;
          this.loadFeed(true, false, true);
        },
        onSelectLatestSubFilter: (sub: LatestFeedSubFilter) => {
          const targetSort: FeedSortKey = this.feedSort === 'new' ? 'new' : 'latest';
          if (sub === this.latestSubFilter && this.feedSort === targetSort) {
            return;
          }
          const prevSub: LatestFeedSubFilter = this.latestSubFilter;
          const prevSort: FeedSortKey = this.feedSort;
          this.feedSort = targetSort;
          this.latestSubFilter = sub;
          this.feedMutedCategoryNewFallback = false;
          if (sub !== 'activity') {
            this.pendingNewCount = 0;
          }
          const sameBackendQuery: boolean =
            prevSort === 'new' && targetSort === 'new' && prevSub === sub;
          if (!sameBackendQuery || this.topics.length === 0) {
            this.loadFeed(true, false, true);
          }
        },
        onSwitchCategoryToLatestCreated: () => {
          this.feedSort = 'latest';
          this.latestSubFilter = 'created';
          this.feedMutedCategoryNewFallback = false;
          this.loadFeed(true, false, true);
        },
        onSelectPeriod: (period: TopPeriodKey) => {
          if (period === 'custom' && this.currentUser === null) {
            this.promptGuestLogin('登录后使用自定义热榜区间');
            return;
          }
          const changed: boolean = period !== this.topPeriod;
          this.topPeriod = period;
          this.loadFeed(true, false, changed);
        },
        onApplyCustomTopRange: (cfg: CustomTopRangeConfig) => {
          this.customTopRangeConfig = cfg;
          this.topPeriod = 'custom';
          this.loadFeed(true, false, true);
        },
        onSelectCategory: (cat: CategoryMeta | null, parent: CategoryMeta | null) => {
          if (cat !== null && cat.readRestricted && this.currentUser === null) {
            this.promptGuestLogin('登录后浏览受限版块');
            return;
          }
          const prevCatId: number = this.selectedCategory !== null ? this.selectedCategory.id : 0;
          const nextCatId: number = cat !== null ? cat.id : 0;
          const changed: boolean = prevCatId !== nextCatId ||
            (cat !== null && this.feedSort === 'follow');
          this.selectedCategory = cat;
          this.selectedParentCategory = parent;
          if (cat !== null && this.feedSort === 'follow') {
            this.feedSort = 'latest';
          }
          this.loadFeed(true, false, changed);
        },
        onClearTag: () => {
          const changed: boolean = this.selectedTag.length > 0;
          this.selectedTag = '';
          this.loadFeed(true, false, changed);
        },
        onToggleCompact: () => {
          this.isCompactFeed = !this.isCompactFeed;
          SessionStore.saveCompactFeed(this.isCompactFeed);
        },
        onRefresh: () => {
          if ((Date.now() - this.lastPendingInstantApplyAtMs) < 600) {
            return;
          }
          this.loadFeed(true, true);
        },
        onLoadMore: () => {
          this.loadFeed(false, false);
        },
        onClearLoadMoreError: () => {
          this.loadMoreError = false;
          this.loadMoreErrorMessage = '';
        },
        onApplyPendingNewTopics: () => {
          this.applyPendingNewTopics();
        },
        onOpenTopic: (topic: TopicSummary) => {
          this.openTopic(topic.id, 0);
        },
        onTriggerVerify: () => {
          this.openWebModal('verify', LinDoCopy.WEB_MODAL_VERIFY_TITLE, 'https://linux.do/');
        },
        onOpenGuideUrl: (guideUrl: string) => {
          this.openWebModal('browse', '验证排查方法', guideUrl);
        },
        onDismissLoopHint: () => {
          ArkWebApiBridge.shared().dismissChallengeLoopHint();
          this.loopHintVisible = false;
        },
        onOpenSearch: () => {
          this.closeBrowseTags();
          this.globalSearchQuery = '';
          this.searchPausedForTopic = false;
          this.searchSessionMounted = true;
          this.showGlobalSearch = true;
        },
        onOpenMessages: () => {
          this.messagesSubTab = 'notifications';
          this.activeTab = 'messages';
          if (this.currentUser !== null) {
            this.resumeMessages(Date.now());
            if (!ChatRuntimeStore.hasFreshSnapshot(this.currentUser.username, 30000)) {
              this.refreshDirectChatUnread();
            }
          }
        },
        onOpenProfile: () => {
          this.activeTab = 'profile';
          this.ensureUserBadgesLoaded();
        },
        onRequireLogin: () => {
          this.promptGuestLogin('登录后查看个人关注与未读消息');
        },
        onInspectUser: (uname: string) => {
          this.openInspectUserCard(uname, false);
        }
      })
        .visibility(this.activeTab === 'home' ? Visibility.Visible : Visibility.None)

      if (this.visitedDiscoverTab || this.activeTab === 'discover') {
        DiscoverTabView({
          palette: this.palette,
          fontScale: this.currentFontScale(),
          topAvoidVp: this.topAvoidVp,
          bottomClearanceVp: this.shouldShowFloatingBottomNav() ? Math.max(96 + this.bottomAvoidVp, this.rootDockClearanceVp() + 20) : (this.bottomAvoidVp + 16),
          isLoggedIn: this.currentUser !== null,
          categories: this.categories,
          categoriesLoading: this.categoriesLoading,
          hotTopics: this.hotTopics.length > 0
            ? this.hotTopics
            : ((!this.hotChallenge && this.hotError.length === 0) ? this.fallbackNonPinnedHomeHotTopics() : []),
          hotLoading: this.hotLoading,
          hotInitialized: this.hotInitialized,
          hotPeriod: this.hotPeriod,
          hotError: this.hotError,
          hotChallenge: this.hotChallenge,
          discoverSectionOrder: this.parsedDiscoverSectionOrder,
          enableAnimations: this.enableAnimations,
          appIconArtwork: this.appIconArtwork,
          echRoutingMode: this.echRoutingMode,
          scrollToTopSignal: this.discoverScrollToTopSignal,
          onSwitchNetworkModeAndRetry: (mode: string) => {
            this.handleSwitchNetworkModeAndRetryDiscover(mode);
          },
          onSwitchHotPeriod: (period: 'daily' | 'weekly') => {
            if (period !== this.hotPeriod) {
              this.hotPeriod = period;
              const cached: CachedHotTopicsEntry | undefined = this.hotTopicsByPeriod.get(period);
              const fresh: boolean = cached !== undefined &&
                cached.topics.length > 0 &&
                (Date.now() - cached.cachedAtMs) < HOT_TOPICS_CACHE_TTL_MS;
              this.hotTopics = fresh && cached !== undefined ? this.applyLocalReadFloorsToList(cached.topics) : [];
              this.hotError = '';
              this.hotChallenge = false;
            }
            this.loadHotTopics(false);
          },
          onRefreshHot: () => {
            this.loadCategories();
            this.loadHotTopics(true);
          },
          onTriggerVerify: () => {
            this.openWebModal('verify', LinDoCopy.WEB_MODAL_VERIFY_TITLE, 'https://linux.do/');
          },
          onOpenTopic: (tid: number) => {
            this.openTopic(tid, 0);
          },
          onSelectCategory: (cat: CategoryMeta, parent: CategoryMeta | null) => {
            if (cat.readRestricted && this.currentUser === null) {
              this.promptGuestLogin('登录后浏览受限版块');
              return;
            }
            this.selectedCategory = cat;
            this.selectedParentCategory = parent;
            this.selectedTag = '';
            if (this.feedSort === 'follow') {
              this.feedSort = 'latest';
            }
            this.activeTab = 'home';
            this.loadFeed(true, false, true);
          },
          onSelectTag: (tag: string) => {
            this.selectedTag = tag;
            this.selectedCategory = null;
            this.selectedParentCategory = null;
            if (this.feedSort === 'follow') {
              this.feedSort = 'latest';
            }
            this.activeTab = 'home';
            this.loadFeed(true, false, true);
          },
          onOpenMiniApps: () => {
            this.communityDirectoryMode = 'apps';
          },
          onOpenPortal: (portal: EcosystemPortal) => {
            if (portal.requiresAuth && this.currentUser === null) {
              this.promptGuestLogin('登录后访问 ' + portal.title);
              return;
            }
            if (this.openCommunityDirectoryIfRootUrl(portal.url)) {
              return;
            }
            this.openWebModal('browse', portal.title, portal.url);
          },
          onOpenSearch: () => {
            this.globalSearchQuery = '';
            this.searchPausedForTopic = false;
            this.searchSessionMounted = true;
            this.showGlobalSearch = true;
          }
        })
          .visibility(this.activeTab === 'discover' ? Visibility.Visible : Visibility.None)
      }

      if (this.visitedMessagesTab || this.activeTab === 'messages') {
        MessagesTabView({
          palette: this.palette,
          fontScale: this.currentFontScale(),
          topAvoidVp: this.topAvoidVp,
          bottomClearanceVp: this.shouldShowFloatingBottomNav() ? Math.max(96 + this.bottomAvoidVp, this.rootDockClearanceVp() + 20) : (this.bottomAvoidVp + 16),
          isLoggedIn: this.currentUser !== null,
          currentUserId: this.currentUser !== null ? this.currentUser.id : 0,
          currentUsername: this.currentUser !== null ? this.currentUser.username : '',
          windowWidthVp: this.windowWidthVp,
          isWideSplit: this.isWideSplitLayout(),
          isTabActive: this.activeTab === 'messages',
          chatRoomOpen: this.showNativeChatPanel,
          selectedTopicId: this.isWideSplitLayout() ? this.activeTopicId : 0,
          chatUnreadCount: this.chatUnreadCount,
          chatVerifyRestoreSignal: this.chatVerifyRestoreSignal,
          chatNudgeSignal: this.chatNudgeSignal,
          globalUnreadCount: this.currentUser !== null ? this.currentUser.effectiveUnreadCount : 0,
          unreadPmCount: this.currentUser !== null ? this.currentUser.unreadPrivateMessages : 0,
          jumpSignal: this.messagesJumpSignal,
          selectedSubTab: this.messagesSubTab,
          selectedFilter: this.messagesFilter,
          enableAnimations: this.enableAnimations,
          homeReady: this.homeReadyForSession,
          notifications: this.notifications,
          notificationsLoading: this.notificationsLoading,
          pendingNotifications: this.pendingNotifications,
          notificationsTopSignal: this.notificationsTopSignal,
          pmTopSignal: this.pmTopSignal,
          chatTopSignal: this.chatTopSignal,
          onNotificationPosition: (away: boolean) => { this.notificationsAwayFromTop = away; },
          notificationsInitialized: this.notificationsInitialized,
          notificationsLoadingMore: this.notificationsLoadingMore,
          notificationsLoadMoreError: this.notificationsLoadMoreError,
          notificationsHasMore: this.notificationsHasMore,
          notificationsError: this.notificationsError,
          pmTopics: this.pmTopics,
          pmBox: this.pmBox,
          pmLoading: this.pmLoading,
          pmInitialized: this.pmInitialized,
          pmHasMore: this.pmHasMore,
          pmError: this.pmError,
          echRoutingMode: this.echRoutingMode,
          onRequireLogin: () => {
            this.promptGuestLogin('登录后查看通知、私信与聊天');
          },
          onSwitchNetworkModeAndRetry: (nextMode: string) => {
            this.handleEchRoutingModeChange(nextMode).then(() => {
              if (this.messagesSubTab === 'pm') {
                this.loadPrivateMessages(true);
              } else {
                this.loadNotifications(true);
              }
            });
          },
          onSelectSubTab: (tab: MessagesViewTabKey) => {
            this.messagesSubTab = tab;
            if (tab === 'notifications' || (tab === 'pm' && this.pmBox === 'inbox')) {
              this.resumeMessages(Date.now());
            } else if (tab === 'chat' && this.currentUser !== null) {
              if (ChatRuntimeStore.hasFreshSnapshot(this.currentUser.username, 30000)) {
                this.chatUnreadCount = ChatRuntimeStore.directUnreadCount();
              }
            }
          },
          onSelectFilter: (filter: NotificationFilterKey) => {
            this.messagesFilter = filter;
          },
          onRefreshNotifications: () => {
            this.loadNotifications(true);
            this.refreshDirectChatUnread();
          },
          onLoadMoreNotifications: () => {
            this.loadNotifications(false);
          },
          onMarkAllRead: () => {
            this.handleMarkAllRead();
          },
          onMarkNotificationRead: (item: NotificationItem) => {
            this.handleMarkSingleNotificationRead(item);
          },
          onOpenBadgeNotification: (_item: NotificationItem) => {
            this.activeTab = 'profile';
            this.openBadgesSignal += 1;
            this.ensureUserBadgesLoaded();
          },
          onOpenChatChannel: (channelId: number, messageId: number) => {
            this.openChatChannel(channelId, messageId);
          },
          onSelectPmBox: (box: PrivateMessageBoxKey) => {
            if (box !== this.pmBox) {
              this.pmBox = box;
              this.pmTopics = [];
              this.pmInitialized = false;
            }
            this.loadPrivateMessages(true);
          },
          onRefreshPm: () => {
            this.loadPrivateMessages(true);
          },
          onLoadMorePm: () => {
            this.loadPrivateMessages(false);
          },
          onComposePm: () => {
            this.openComposerForPm('');
          },
          onOpenTopicFloor: (tid: number, pnum: number, focusFooter?: boolean) => {
            this.openTopic(tid, pnum, true, focusFooter === true);
          },
          onOpenPmTopic: (pm: TopicSummary, targetFloor: number) => {
            this.markTopicNotificationsReadByFloor(pm.id, Math.max(1, targetFloor), true);
            this.openTopic(pm.id, targetFloor, true);
          },
          onPmMoved: (topicId: number, _archived: boolean) => {
            this.pmTopics = this.pmTopics.filter((item: TopicSummary) => item.id !== topicId);
            this.reconcileUnreadFromPmInbox();
          },
          onInspectUser: (uname: string) => {
            this.openInspectUserCard(uname, false);
          },
          onOpenChatWeb: () => {
            this.messagesSubTab = 'chat';
          },
          onTriggerVerify: () => {
            this.openWebModal('verify', LinDoCopy.WEB_MODAL_VERIFY_TITLE, 'https://linux.do/');
          },
          onChatUnreadChanged: (count: number) => {
            if (this.currentUser !== null && ChatRuntimeStore.getOwner() === this.currentUser.username.trim().toLowerCase()) {
              this.chatUnreadCount = count;
              this.lastChatUnreadPollMs = ChatRuntimeStore.lastSnapshotAtMs;
              this.evaluateLocalMessageNotifications();
            }
          },
          onToast: (msg: string) => {
            this.showToast(msg);
          },
          onSubOverlayChanged: (active: boolean) => {
            this.messagesSubOverlayActive = active;
          }
        })
          .visibility(this.activeTab === 'messages' ? Visibility.Visible : Visibility.None)
      }

      if (this.visitedProfileTab || this.activeTab === 'profile') {
        ProfileTabView({
          palette: this.palette,
          fontScale: this.currentFontScale(),
          fontScaleIndex: this.fontScaleIndex,
          appearanceMode: this.appearanceMode,
          themeKey: this.themeKey,
          colorSchemePreset: this.colorSchemePreset,
          browseOnGuestStartup: this.browseOnGuestStartup,
          isCompactFeed: this.isCompactFeed,
          wideSplitEnabled: this.wideSplitEnabled,
          enableAnimations: this.enableAnimations,
          heavyEffectsEnabled: this.heavyEffectsEnabled,
          hideMascot: this.lightweight,
          showHomeMotto: this.showHomeMotto,
          defaultFeedSort: this.defaultFeedSort,
          autoOpenFirstTopic: this.autoOpenFirstTopic,
          keepOpenTopics: this.keepOpenTopics,
          rememberReadingFloor: this.rememberReadingFloor,
          flatPostStreamLayout: this.flatPostStreamLayout,
          expandFloorRepliesByDefault: this.expandFloorRepliesByDefault,
          showExactPostTime: this.showExactPostTime,
          quickImmersiveReader: this.quickImmersiveReader,
          defaultImmersiveReader: this.defaultImmersiveReader,
          quickSilentBookmark: this.quickSilentBookmark,
          showPostSignatures: this.showPostSignatures,
          playAnimatedSignatures: this.playAnimatedSignatures,
          pendingFeedNewTopicsOnly: this.pendingFeedNewTopicsOnly,
          showFeedCreatedTime: this.showFeedCreatedTime,
          showFeedBookmarkBadge: this.showFeedBookmarkBadge,
          showFeedTopicExcerpt: this.showFeedTopicExcerpt,
          hideAvatars: this.hideAvatars,
          focusScrollAutoHide: this.focusScrollAutoHide,
          enableMessageNotifications: this.enableMessageNotifications,
          lockPhonePortrait: this.lockPhonePortrait,
          floatingRefreshButton: this.floatingRefreshButton,
          verticalFloorScrubber: this.verticalFloorScrubber,
          openExternalLinksInAppTab: this.openExternalLinksInAppTab,
          navOrderCsv: this.navOrderCsv,
          discoverSectionOrderCsv: this.discoverSectionOrderCsv,
          appIconArtwork: this.appIconArtwork,
          appIconBg: this.appIconBg,
          echRoutingMode: this.echRoutingMode,
          echActiveRouteLabel: this.echActiveRouteLabel,
          networkTestRunning: this.networkTestRunning,
          networkTestResult: this.networkTestResult,
          isWideSplit: this.isWideSplitLayout(),
          isTabActive: this.activeTab === 'profile',
          windowSupportsWide: shouldUseWideSplitLayout(
            Math.max(this.windowWidthVp, this.windowHeightVp),
            Math.min(this.windowWidthVp, this.windowHeightVp)
          ),
          windowWidthVp: this.windowWidthVp,
          hasUpdate: this.hasAppUpdate,
          latestVersion: this.updateInfo !== null && !this.updateDialogIsBeta ? this.updateInfo.latestVersion : '',
          previewChannel: AppUpdateManager.usesPreviewChannel(),
          betaChecking: this.betaUpdateChecking,
          topAvoidVp: this.topAvoidVp,
          bottomClearanceVp: 96 + this.bottomAvoidVp,
          currentUser: this.currentUser,
          savedAccounts: this.savedAccounts,
          userBadges: this.userBadges,
          userBadgesLoading: this.currentUser !== null &&
            this.userBadges.length === 0 &&
            (this.userBadgesLoading || !this.userBadgesAttempted),
          historyCount: this.historyCount,
          draftCount: this.draftCount,
          openBadgesSignal: this.openBadgesSignal,
          openFeatureTarget: this.profileFeatureTarget,
          openFeatureSeq: this.profileFeatureSeq,
          onConsumeOpenBadgesSignal: () => {
            this.openBadgesSignal = 0;
          },
          onWebLogin: () => {
            this.startWebLoginFlow(LinDoCopy.WEB_MODAL_LOGIN_TITLE);
          },
          onEchRoutingModeChange: (mode: string) => {
            this.handleEchRoutingModeChange(mode);
          },
          onTestConnection: () => {
            this.handleTestForumConnection();
          },
          onClearNetworkMemory: () => {
            this.handleClearNetworkMemory();
          },
          onOpenQrLogin: () => {
            this.openQrLoginModal();
          },
          onOpenAccountSwitcher: () => {
            this.showAccountSwitcher = true;
          },
          onLogout: () => {
            this.handleLogout();
          },
          onInspectSelf: () => {
            if (this.currentUser !== null) {
              this.openInspectUserCard(this.currentUser.username, false);
            }
          },
          onInspectUser: (uname: string) => {
            this.openInspectUserCard(uname, false);
          },
          onUpdateUserTitle: (nextTitle: string) => {
            if (this.currentUser !== null) {
              const updated: CurrentUserProfile = this.cloneCurrentUser(this.currentUser);
              updated.title = nextTitle;
              this.currentUser = updated;
            }
          },
          onOpenConnect: () => {
            this.openWebModal('browse', LinDoCopy.WEB_MODAL_CONNECT_TITLE, 'https://connect.linux.do/');
          },
          onMessageAuthor: () => {
            this.openComposerForPm(DiscourseClient.AUTHOR_FEEDBACK_USERNAME);
          },
          onOpenPortalUrl: (url: string, title: string) => {
            if (this.openCommunityDirectoryIfRootUrl(url)) {
              return;
            }
            const portalRoute: LinuxDoInternalRoute | null = LinuxDoSiteRules.parseInternalRoute(url);
            if (portalRoute !== null && portalRoute.kind === 'chat') {
              this.openChatChannel(portalRoute.chatChannelId, portalRoute.chatMessageId);
              return;
            }
            if (url.startsWith('https://linux.do') || url.startsWith('https://connect.linux.do')) {
              this.openWebModal('browse', title, url);
            } else {
              this.openExternalUrlSafely(url, title);
            }
          },
          onOpenTopicFloor: (tid: number, pnum: number) => {
            this.openTopic(tid, pnum);
          },
          onOpenDraftInComposer: (draft: LocalDraftEntry) => {
            this.openComposerFromDraft(draft);
          },
          onDraftsOrHistoryChanged: () => {
            this.syncLocalMetrics();
          },
          onSelectAppearance: (mode: AppearanceMode) => {
            this.appearanceMode = mode;
            SessionStore.saveAppearance(mode);
            this.rebuildPalette();
          },
          onSelectTheme: (key: BrandThemeKey) => {
            this.themeKey = key;
            SessionStore.saveTheme(key);
            this.rebuildPalette();
          },
          onSetBrowseOnGuestStartup: (browse: boolean) => {
            this.browseOnGuestStartup = browse;
            SessionStore.saveGuestChoice(browse ? 'browse' : 'welcome');
          },
          onSelectColorSchemePreset: (preset: ColorSchemePreset) => {
            this.colorSchemePreset = preset;
            SessionStore.saveColorSchemePreset(preset);
            this.rebuildPalette();
          },
          onSelectFontScaleIndex: (idx: number) => {
            this.fontScaleIndex = idx;
            SessionStore.saveFontScaleIndex(idx);
          },
          onToggleCompactFeed: (val: boolean) => {
            this.isCompactFeed = val;
            SessionStore.saveCompactFeed(val);
          },
          onToggleWideSplit: (val: boolean) => {
            this.wideSplitEnabled = val;
            SessionStore.saveWideSplitEnabled(val);
            this.onWindowGeometryChanged();
          },
          onToggleLightweight: (val: boolean) => {
            this.lightweight = val;
            SessionStore.saveLightweight(val);
            this.rebuildPalette();
          },
          onToggleAnimations: (val: boolean) => {
            if (this.lightweight) {
              return;
            }
            this.animationPreference = val;
            this.heavyEffectsEnabled = val && !this.lightweight;
            AppStorage.setOrCreate<boolean>(HEAVY_EFFECTS_ENABLED_KEY, this.heavyEffectsEnabled);
            SessionStore.saveEnableAnimations(val);
          },
          onSelectDefaultFeedSort: (sort: string) => {
            this.defaultFeedSort = sort;
            SessionStore.saveDefaultFeedSort(sort);
          },
          onToggleShowHomeMotto: (val: boolean) => {
            this.showHomeMotto = val;
            SessionStore.saveShowHomeMotto(val);
          },
          onToggleAutoOpenFirstTopic: (val: boolean) => {
            this.autoOpenFirstTopic = val;
            SessionStore.saveAutoOpenFirstTopic(val);
          },
          onToggleKeepOpenTopics: (val: boolean) => {
            this.keepOpenTopics = val;
            SessionStore.saveKeepOpenTopics(val);
            if (!val) {
              this.openTopics = [];
            } else if (this.activeTopicDetail !== null) {
              this.upsertOpenTabFromDetail(this.activeTopicDetail);
            }
          },
          onToggleRememberReadingFloor: (val: boolean) => {
            this.rememberReadingFloor = val;
            SessionStore.saveRememberReadingFloor(val);
          },
          onToggleFlatPostStreamLayout: (val: boolean) => {
            this.flatPostStreamLayout = val;
            SessionStore.saveFlatPostStreamLayout(val);
          },
          onToggleExpandFloorRepliesByDefault: (val: boolean) => {
            this.expandFloorRepliesByDefault = val;
            SessionStore.saveExpandFloorRepliesByDefault(val);
          },
          onToggleShowExactPostTime: (val: boolean) => {
            this.showExactPostTime = val;
            SessionStore.saveShowExactPostTime(val);
          },
          onSelectImmersiveReaderMode: (quick: boolean, defaultOn: boolean) => {
            this.quickImmersiveReader = quick;
            this.defaultImmersiveReader = defaultOn;
            SessionStore.saveQuickImmersiveReader(quick);
            SessionStore.saveDefaultImmersiveReader(defaultOn);
          },
          onToggleQuickSilentBookmark: (val: boolean) => {
            this.quickSilentBookmark = val;
            SessionStore.saveQuickSilentBookmark(val);
          },
          onToggleShowPostSignatures: (val: boolean) => {
            this.showPostSignatures = val;
            SessionStore.saveShowPostSignatures(val);
          },
          onTogglePlayAnimatedSignatures: (val: boolean) => {
            this.playAnimatedSignatures = val;
            SessionStore.savePlayAnimatedSignatures(val);
          },
          onTogglePendingFeedNewTopicsOnly: (val: boolean) => {
            this.pendingFeedNewTopicsOnly = val;
            SessionStore.savePendingFeedNewTopicsOnly(val);
            this.pendingFeedSnapshot = this.buildBaselinePendingSnapshot(this.topics);
            this.pendingNewCount = 0;
          },
          onToggleShowFeedCreatedTime: (val: boolean) => {
            this.showFeedCreatedTime = val;
            SessionStore.saveShowFeedCreatedTime(val);
          },
          onToggleShowFeedBookmarkBadge: (val: boolean) => {
            this.showFeedBookmarkBadge = val;
            SessionStore.saveShowFeedBookmarkBadge(val);
          },
          onToggleShowFeedTopicExcerpt: (val: boolean) => {
            this.showFeedTopicExcerpt = val;
            SessionStore.saveShowFeedTopicExcerpt(val);
          },
          onToggleHideAvatars: (val: boolean) => {
            this.hideAvatars = val;
            AppStorage.setOrCreate<boolean>(HIDE_AVATARS_ENABLED_KEY, val);
            SessionStore.saveHideAvatars(val);
          },
          onToggleFocusScrollAutoHide: (val: boolean) => {
            this.focusScrollAutoHide = val;
            this.homeFocusChromeVisible = true;
            AppStorage.setOrCreate<boolean>(FOCUS_SCROLL_AUTO_HIDE_KEY, val);
            SessionStore.saveFocusScrollAutoHide(val);
          },
          onToggleEnableMessageNotifications: (val: boolean) => {
            this.enableMessageNotifications = val;
            SessionStore.saveEnableMessageNotifications(val);
            this.evaluateLocalMessageNotifications();
            if (val) {
              HarmonyLocalNotificationBridge.requestOrOpenNotificationSettings();
            } else {
              this.stopBackgroundUnreadProbe();
            }
          },
          onToggleLockPhonePortrait: (val: boolean) => {
            this.lockPhonePortrait = val;
            SessionStore.saveLockPhonePortrait(val);
            EntryAbility.syncPreferredOrientation(val);
          },
          onToggleFloatingRefreshButton: (val: boolean) => {
            this.floatingRefreshButton = val;
            SessionStore.saveFloatingRefreshButton(val);
          },
          onToggleVerticalFloorScrubber: (val: boolean) => {
            this.verticalFloorScrubber = val;
            SessionStore.saveVerticalFloorScrubber(val);
          },
          onToggleOpenExternalLinksInAppTab: (val: boolean) => {
            this.openExternalLinksInAppTab = val;
            SessionStore.saveOpenExternalLinksInAppTab(val);
          },
          onUpdateNavOrderCsv: (csv: string) => {
            this.navOrderCsv = csv;
            this.parsedNavOrder = parseNavOrder(csv);
            SessionStore.saveNavOrder(csv);
          },
          onUpdateDiscoverSectionOrderCsv: (csv: string) => {
            this.discoverSectionOrderCsv = csv;
            this.parsedDiscoverSectionOrder = parseDiscoverSectionOrder(csv);
            SessionStore.saveDiscoverSectionOrder(csv);
          },
          onOpenAppIconPicker: () => {
            this.showAppIconPage = true;
          },
          onCheckUpdate: () => {
            this.triggerUpdateCheck(true);
          },
          onCheckBetaUpdate: () => {
            this.triggerBetaUpdateCheck();
          },
          onTriggerVerify: () => {
            this.openWebModal('verify', LinDoCopy.WEB_MODAL_VERIFY_TITLE, 'https://linux.do/');
          },
          onToggleDarkQuick: () => {
            this.toggleThemeModeQuick();
          },
          onToast: (msg: string) => {
            this.showToast(msg);
          },
          onSubOverlayChanged: (active: boolean) => {
            this.profileSubOverlayActive = active;
          }
        })
          .visibility(this.activeTab === 'profile' ? Visibility.Visible : Visibility.None)
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private buildResizableSplitHandle() {
    Stack({ alignContent: Alignment.Center }) {
      Stack({ alignContent: Alignment.Center }) {
        Column()
          .width(this.draggingSplitter ? 3 : 2)
          .height(this.draggingSplitter ? 28 : 20)
          .borderRadius(99)
          .backgroundColor(
            this.draggingSplitter
              ? this.palette.tabIndicatorColor
              : withHexAlpha(this.palette.inkTertiary, this.palette.isDark ? '8F' : '66')
          )
      }
      .width(this.draggingSplitter ? 5 : 4)
      .height(this.draggingSplitter ? 44 : 34)
      .borderRadius(99)
      .backgroundColor(withHexAlpha(this.palette.cardSurface, 'EB'))
      .border({
        width: 0.5,
        color: this.draggingSplitter ? this.palette.tabIndicatorColor : this.palette.hairline
      })
    }
    .width(24)
    .height('100%')
    .position({ x: this.computedLeftPaneWidthVp() - 12 + 0.5, y: 0 })
    .focusable(true)
    .accessibilityGroup(true)
    .accessibilityText('分栏宽度，列表占 ' +
      Math.round(100 * this.computedLeftPaneWidthVp() / Math.max(1, this.usableContentWidthVp())).toString() + '%')
    .accessibilityDescription('左右方向键调整分栏宽度，回车或双击恢复对半分栏')
    .onKeyEvent((event: KeyEvent): boolean => {
      if (event.type !== KeyType.Down || this.metaHeld || event.getModifierKeyState?.(['Ctrl']) ||
        event.getModifierKeyState?.(['Alt']) || event.getModifierKeyState?.(['Shift'])) {
        return false;
      }
      if (event.keyCode === KeyCode.KEYCODE_ENTER) {
        this.splitFraction = DEFAULT_MOBILE_SPLIT_FRACTION;
      } else if (event.keyCode === KeyCode.KEYCODE_DPAD_LEFT || event.keyCode === KeyCode.KEYCODE_DPAD_RIGHT) {
        this.splitFraction = computeUpdatedSplitFractionAfterDrag(this.usableContentWidthVp(),
          this.computedLeftPaneWidthVp(), event.keyCode === KeyCode.KEYCODE_DPAD_LEFT ? -24 : 24);
      } else {
        return false;
      }
      SessionStore.saveSplitFraction(this.splitFraction);
      return true;
    })
    .gesture(
      GestureGroup(
        GestureMode.Parallel,
        TapGesture({ count: 2 })
          .onAction(() => {
            this.draggingSplitter = false;
            if (this.enableAnimations) {
              try {
                this.getUIContext().animateTo({ duration: 240, curve: Curve.FastOutSlowIn }, () => {
                  this.splitFraction = DEFAULT_MOBILE_SPLIT_FRACTION;
                });
              } catch (_err) {
                this.splitFraction = DEFAULT_MOBILE_SPLIT_FRACTION;
              }
            } else {
              this.splitFraction = DEFAULT_MOBILE_SPLIT_FRACTION;
            }
            SessionStore.saveSplitFraction(DEFAULT_MOBILE_SPLIT_FRACTION);
            this.showToast('已重置为对半分栏');
          }),
        PanGesture({ fingers: 1, direction: PanDirection.Horizontal, distance: 3 })
          .onActionStart(() => {
            this.draggingSplitter = true;
            this.dragStartLeftWidthVp = this.computedLeftPaneWidthVp();
          })
          .onActionUpdate((ev: GestureEvent) => {
            this.splitFraction = computeUpdatedSplitFractionAfterDrag(
              this.usableContentWidthVp(),
              this.dragStartLeftWidthVp,
              ev.offsetX
            );
          })
          .onActionEnd(() => {
            this.draggingSplitter = false;
            SessionStore.saveSplitFraction(this.splitFraction);
          })
          .onActionCancel(() => {
            this.draggingSplitter = false;
            SessionStore.saveSplitFraction(this.splitFraction);
          })
      )
    )
  }

  private handleBottomNavTabSelect(tab: MainTabKey): void {
    if (tab === 'profile') {
      this.profileFeatureTarget = 'root';
      this.profileFeatureSeq += 1;
      this.ensureUserBadgesLoaded();
    }
    if (tab !== this.activeTab) {
      this.userCardPausedForTopic = false;
      this.inspectUsername = '';
      this.mobileShowingDetail = false;
      this.searchPausedForTopic = false;
      this.pinnedSheetPausedForTopic = false;
      this.lastHomeRetapMs = 0;
    }
    this.activeTab = tab;
    if (tab === 'messages' && this.currentUser !== null) {
      const nowMs: number = Date.now();
      this.resumeMessages(nowMs);
      if (!ChatRuntimeStore.hasFreshSnapshot(this.currentUser.username, 30000, nowMs)) {
        this.refreshDirectChatUnread();
      }
    }
    if (tab === 'discover') {
      if (this.categories.length === 0) {
        this.loadCategories();
      }
      if (!this.hotInitialized && !this.hotLoading) {
        this.loadHotTopics();
      }
    }
  }

  @Builder
  private buildRootFloatingNavigation() {
    FloatingBottomNav({
      activeTab: this.activeTab,
      palette: this.palette,
      unreadCount: this.currentUser !== null ? messageBadgeTotal(this.currentUser.effectiveUnreadCount, this.chatUnreadCount) : 0,
      hasUpdate: this.hasAppUpdate,
      navOrder: this.parsedNavOrder,
      appIconArtwork: this.appIconArtwork,
      hideMascot: this.lightweight,
      isWideSplit: this.isWideSplitLayout(),
      trailingActionsWidthVp: this.effectiveDockTrailingWidthVp(),
      availableWidthVp: this.usableContentWidthVp(),
      bottomAvoidVp: this.bottomAvoidVp,
      enableAnimations: this.enableAnimations,
      onSelectTab: (tab: MainTabKey) => {
        this.handleBottomNavTabSelect(tab);
      },
      onRetapActiveTab: (tab: MainTabKey) => {
        if (tab === 'home') {
          if (!this.isWideSplitLayout() && this.mobileShowingDetail && this.activeTopicId > 0) {
            this.searchPausedForTopic = false;
            this.pinnedSheetPausedForTopic = false;
            this.userCardPausedForTopic = false;
            this.clearActiveTopicReader();
            this.readerClosedByUser = true;
            this.syncLocalMetrics();
            return;
          }
          if (this.isWideSplitLayout() && this.feedCollapsed) {
            this.feedCollapsed = false;
            return;
          }
          const now: number = Date.now();
          const refresh: boolean = now - this.lastHomeRetapMs <= 450 && now - this.lastHomeRefreshMs >= 500;
          this.lastHomeRetapMs = refresh ? 0 : now;
          if (refresh) {
            this.lastHomeRefreshMs = now;
            if (this.pendingNewCount > 0 && this.isPendingSnapshotFresh()) {
              this.applyPendingNewTopics();
              return;
            }
            this.loadFeed(true, true);
          }
          this.homeScrollToTopSignal += 1;
        } else if (tab === 'discover') {
          this.discoverScrollToTopSignal += 1;
        } else if (tab === 'messages') {
          const now: number = Date.now();
          if (this.currentUser !== null) {
            if (this.messagesSubTab === 'chat') {
              this.chatTopSignal += 1;
              if (!ChatRuntimeStore.hasFreshSnapshot(this.currentUser.username, 30000, now)) {
                this.refreshDirectChatUnread();
              }
            } else if (this.messagesSubTab === 'pm') {
              this.pmTopSignal += 1;
              if (this.pmLoading) {
                this.pmScrollTopOnReset = true;
              } else if (this.pmBox === 'inbox' &&
                this.currentUser.unreadPrivateMessages > this.countUnreadPmTopicsInInbox()) {
                this.pmScrollTopOnReset = true;
                this.loadPrivateMessages(true);
              }
            } else {
              this.notificationsTopSignal += 1;
              this.notificationsAwayFromTop = false;
              if (this.notificationsLoading) {
                this.notificationsScrollTopOnReset = true;
              } else if (this.pendingNotifications ||
                  this.currentUser.effectiveUnreadCount > this.countVisibleUnreadNotifications()) {
                this.pendingNotifications = false;
                this.notificationsScrollTopOnReset = true;
                this.loadNotifications(true);
              }
            }
          }
          if (now - this.lastMessagesRetapMs <= 450) {
            this.lastMessagesRetapMs = 0;
            this.messagesJumpSignal += 1;
          } else {
            this.lastMessagesRetapMs = now;
          }
        }
      },
      onTapPublish: () => {
        this.openComposerForNewTopic();
      }
    })
      .visibility(this.shouldShowFloatingBottomNav() ? Visibility.Visible : Visibility.None)
  }

  @Builder
  private buildTopicDetailView(showBack: boolean) {
    TopicDetailView({
      paneActive: this.isReaderPaneVisible() && !this.isAnyWebModalActive() && !this.showComposer &&
        (!this.showNativeChatPanel || this.chatPausedForTopic) && (!this.showGlobalSearch || this.searchPausedForTopic) &&
        (this.inspectUsername.length === 0 || this.userCardPausedForTopic),
      palette: this.palette,
      fontScale: this.currentFontScale(),
      topAvoidVp: this.topAvoidVp,
      bottomAvoidVp: this.bottomAvoidVp,
      dockClearanceVp: this.shouldShowFloatingBottomNav() ? this.rootDockClearanceVp() : 0,
      stackedDockVp: this.stacksReaderAboveDock() ? this.rootDockClearanceVp() : 0,
      showBackButton: showBack,
      isWideSplit: this.isWideSplitLayout(),
      feedCollapsed: this.feedCollapsed,
      keepOpenTopics: this.keepOpenTopics,
      openTopics: this.openTopics,
      enableAnimations: this.enableAnimations,
      appIconArtwork: this.appIconArtwork,
      hideMascot: this.lightweight,
      showExactPostTime: this.showExactPostTime,
      compactAdjacentReplyQuote: this.compactAdjacentReplyQuote,
      quickImmersiveReader: this.quickImmersiveReader,
      defaultImmersiveReader: this.defaultImmersiveReader,
      verticalFloorScrubber: this.verticalFloorScrubber,
      echRoutingMode: this.echRoutingMode,
      isLoggedIn: this.currentUser !== null,
      isStaffUser: this.isStaffUserNow(),
      currentUserId: this.currentUser !== null ? this.currentUser.id : 0,
      currentUsername: this.currentUser !== null ? this.currentUser.username : '',
      detail: this.activeTopicDetail,
      loading: this.topicLoading,
      errorMessage: this.topicError,
      challengeRequired: this.topicChallenge,
      highlightedPostNumber: this.highlightedPostNumber,
      scrollToPostNumber: this.scrollToPostNumber,
      scrollToPostSeq: this.scrollToPostSeq,
      scrollToPostAlignTail: this.scrollToPostAlignTail,
      scrollToPostFocusFooter: this.scrollToPostFocusFooter,
      rememberReadingFloor: this.rememberReadingFloor,
      resumedFromHistory: this.activeResumedFromHistory,
      resumedFloor: this.activeResumedFloor,
      resumedBannerSeq: this.activeResumedBannerSeq,
      initialScrollIndex: this.activeInitialScrollIndex,
      initialScrollOffset: this.activeInitialScrollOffset,
      initialFilterMode: this.activeInitialFilterMode,
      flatPostStreamLayout: this.flatPostStreamLayout,
      expandFloorRepliesByDefault: this.expandFloorRepliesByDefault,
      quickSilentBookmark: this.quickSilentBookmark,
      showPostSignatures: this.showPostSignatures,
      playAnimatedSignatures: this.playAnimatedSignatures,
      isTopicPinned: this.isTopicIdPinned(this.activeTopicId),
      paneWidthVp: this.computedRightPaneWidthVp(),
      readerFontFamily: this.readerFontFamily,
      readerFontStep: this.readerFontStep,
      readerWidthMode: this.readerWidthMode,
      readerPaperMode: this.readerPaperMode,
      onChangeReaderFontFamily: (family: string) => {
        this.readerFontFamily = family;
        SessionStore.saveReaderFontFamily(family);
      },
      onChangeReaderFontStep: (step: number) => {
        this.readerFontStep = step;
        SessionStore.saveReaderFontStep(step);
      },
      onChangeReaderWidthMode: (mode: string) => {
        this.readerWidthMode = mode;
        SessionStore.saveReaderWidthMode(mode);
      },
      onChangeReaderPaperMode: (mode: string) => {
        this.readerPaperMode = mode;
        SessionStore.saveReaderPaperMode(mode);
      },
      onTogglePinTopic: () => {
        this.togglePinActiveTopic();
      },
      onOpenTopicStateChanged: (tid: number, scrollIndex: number, scrollOffset: number, filterMode: string) => {
        if (tid === this.activeTopicId) {
          this.activeLiveScrollIndex = scrollIndex;
          this.activeLiveScrollOffset = scrollOffset;
          this.activeLiveFilterMode = filterMode;
        }
        if (this.keepOpenTopics) {
          saveOpenTopicState(this.openTopics, tid, scrollIndex, scrollOffset, filterMode);
        }
      },
      onReadingFloorChanged: (tid: number, floor: number) => {
        if (tid === this.activeTopicId) {
          this.activeLiveReadingFloor = floor;
        }
        const tab: OpenTopicTabEntry | null = this.keepOpenTopics ? findOpenTopicTab(this.openTopics, tid) : null;
        if (tab !== null) {
          tab.lastViewedFloor = floor;
        }
      },
      onBack: () => {
        if (this.popTopicBackStack()) {
          return;
        }
        this.clearActiveTopicReader();
        this.readerClosedByUser = true;
        this.syncLocalMetrics();
        if (this.userCardPausedForTopic && this.inspectUsername.length > 0) {
          this.userCardPausedForTopic = false;
        }
        if (this.searchPausedForTopic) {
          this.showGlobalSearch = true;
          this.searchPausedForTopic = false;
        }
        if (this.pinnedSheetPausedForTopic) {
          this.showPinnedTopicsSheet = true;
          this.pinnedSheetPausedForTopic = false;
        }
      },
      onToggleFeedPaneCollapse: () => {
        const next: boolean = !this.feedCollapsed;
        this.feedCollapsed = next;
        if (next) {
          this.readerCollapsed = false;
        }
      },
      onSetFeedCollapsedForImmersive: (collapsed: boolean) => {
        this.feedCollapsed = collapsed;
        if (collapsed) {
          this.readerCollapsed = false;
        }
      },
      onSwitchNetworkModeAndRetry: (mode: string) => {
        this.handleSwitchNetworkModeAndRetryTopic(mode);
      },
      onSelectOpenTopic: (entry: OpenTopicTabEntry) => {
        this.openTopic(entry.id, 0);
      },
      onCloseTopic: (tid: number) => {
        this.closeOpenTopicTab(tid);
      },
      onCloseAllTopics: () => {
        this.requestCloseAllOpenTopics();
      },
      onActionsWidthChange: (w: number) => {
        this.readerActionsWidthVp = w;
      },
      onModalOverlayChanged: (active: boolean) => {
        this.readerModalOverlayActive = active;
      },
      onReload: () => {
        if (this.activeTopicId > 0) {
          this.openTopic(this.activeTopicId, this.highlightedPostNumber, true, false, true);
        }
      },
      onDetailUpdated: (updated: TopicDetail, isFiltered?: boolean) => {
        if (this.activeTopicId !== updated.id) {
          return;
        }
        this.activeTopicDetail = updated;
        this.syncPinnedTopicMetadataFromDetail(updated);
        if (isFiltered !== true) {
          const hadDeletion: boolean = this.activeTopicDetail !== null &&
            updated.posts.length < (this.topicDetailUiCache.get(updated.id)?.detail.posts.length ?? 0);
          this.putCachedTopicDetail(updated, hadDeletion);
          if (this.keepOpenTopics) {
            cacheOpenTopicView(this.openTopics, updated);
          }
        } else if (this.keepOpenTopics) {
          cacheOpenTopicView(this.openTopics, updated);
        }
        this.syncTopicDetailToLists(updated, 0, true);
      },
      onTriggerVerify: () => {
        this.openWebModal('verify', LinDoCopy.WEB_MODAL_VERIFY_TITLE, 'https://linux.do/');
      },
      onOpenInWeb: (url: string, title: string, compactSheet?: boolean) => {
        const featureTarget: NativeFeature | null = FeatureLinks.resolveFeature(url);
        if (featureTarget !== null) {
          this.handleNativeFeatureLink(featureTarget);
          return;
        }
        if (compactSheet === true || LinuxDoSiteRules.isCompactBrowseWebUrl(url)) {
          const spec: ForumSpecialEmbedSpec | null = LinuxDoSiteRules.classifyForumSpecialEmbed(url, false, title);
          this.openWebModal('browse', title.length > 0 ? title : (spec !== null ? spec.title : '社区微应用'), url, true);
          return;
        }
        const route: LinuxDoInternalRoute | null = LinuxDoSiteRules.parseInternalRoute(url);
        if (route !== null) {
          if (title === '网页浏览') {
            this.handleInternalRoute(route, true);
          } else {
            this.openWebModal('browse', title, url);
          }
        } else {
          this.openExternalUrlSafely(url, title);
        }
      },
      onOpenInternalRoute: (route: LinuxDoInternalRoute) => {
        this.handleInternalRoute(route, true);
      },
      onOpenComposerReply: (tid: number, floor: number, targetAuthor: string, quotedText: string) => {
        this.openComposerForReply(tid, floor, targetAuthor, quotedText);
      },
      onOpenComposerEdit: (post: PostItem) => {
        this.openComposerForEdit(post);
      },
      onRequireLogin: () => {
        this.promptGuestLogin('登录后参与话题回复与互动');
      },
      onInspectUser: (uname: string) => {
        this.openInspectUserCard(uname, false);
      },
      onOpenTopicFloor: (tid: number, floor: number) => {
        this.openTopic(tid, floor, false, false, false, false, true);
      },
      onOpenImages: (imgs: RichImageItem[], idx: number) => {
        this.lightboxImages = imgs;
        this.lightboxIndex = idx;
      },
      onSelectTag: (tag: string) => {
        this.searchPausedForTopic = false;
        if (!this.isWideSplitLayout()) {
          this.clearActiveTopicReader();
        }
        this.selectedTag = tag;
        this.selectedCategory = null;
        this.selectedParentCategory = null;
        if (this.feedSort === 'follow') {
          this.feedSort = 'latest';
        }
        this.activeTab = 'home';
        this.loadFeed(true, false, true);
      },
      onSelectCategoryName: (catName: string) => {
        const matched: CategoryMeta | null = this.findCategoryByName(catName);
        if (matched === null) {
          return;
        }
        if (matched.readRestricted && this.currentUser === null) {
          this.promptGuestLogin('登录后浏览受限版块');
          return;
        }
        this.searchPausedForTopic = false;
        if (!this.isWideSplitLayout()) {
          this.clearActiveTopicReader();
        }
        this.selectedCategory = matched;
        this.selectedParentCategory = matched.parentCategoryId > 0
          ? (DiscourseClient.getCategoryById(matched.parentCategoryId) ?? null)
          : (matched.subcategories.length > 0 ? matched : null);
        this.selectedTag = '';
        if (this.feedSort === 'follow') {
          this.feedSort = 'latest';
        }
        this.activeTab = 'home';
        this.loadFeed(true, false, true);
      },
      onToast: (msg: string) => {
        this.showToast(msg);
      }
    })
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 待 ECH 代理注入就绪后再挂载隐蔽常驻 API WebView 宿主，确保首帧即走 ECH 通道
      if (this.echReady) {
        HiddenApiWebHost()
      }

      // 主页面内容
      if (this.showWelcome) {
        WelcomeView({
          palette: this.palette,
          sessionRestoreDeferred: this.sessionRestoreDeferred,
          onRetrySessionRestore: () => {
            this.startBootstrap();
          },
          topAvoidVp: this.topAvoidVp,
          bottomAvoidVp: this.bottomAvoidVp,
          savedAccountCount: this.savedAccounts.length,
          enableAnimations: this.enableAnimations,
          echRoutingMode: this.echRoutingMode,
          networkTestRunning: this.networkTestRunning,
          onEchRoutingModeChange: (mode: string) => {
            this.handleEchRoutingModeChange(mode);
          },
          onTestConnection: () => {
            this.handleTestForumConnection();
          },
          onClearNetworkMemory: () => {
            this.handleClearNetworkMemory();
          },
          appIconArtwork: this.appIconArtwork,
          onToggleThemeMode: () => {
            this.toggleThemeModeQuick();
          },
          onOpenIconPicker: () => {
            this.showAppIconPage = true;
          },
          onWebLogin: () => {
            this.startWebLoginFlow(LinDoCopy.WEB_MODAL_LOGIN_TITLE);
          },
          onBrowserAuthLogin: () => {
            this.startBrowserOAuthFlow();
          },
          onQrTokenLogin: () => {
            this.openQrLoginModal();
          },
          onOpenSwitchAccount: () => {
            this.showAccountSwitcher = true;
          },
          onBrowseGuest: (remember: boolean) => {
            this.browseOnGuestStartup = remember;
            SessionStore.saveGuestChoice(remember ? 'browse' : 'welcome');
            this.feedLoading = true;
            this.feedInitialized = false;
            this.showWelcome = false;
            this.loadFeed(true);
            this.loadHotTopics();
          }
        })
      } else {
        // 统一单一稳定组件树（1:1 对齐 Android 折叠屏/平板/直板机无重建状态连续性）
        Stack({ alignContent: Alignment.Bottom }) {
          Stack({ alignContent: Alignment.TopStart }) {
            Row({ space: 0 }) {
              // 主 Tab 面板（宽屏 HOME 模式下与右栏并排支持平滑折叠；Discover/Messages/Profile 宽屏全宽展示）
              Column() {
                Stack({ alignContent: Alignment.TopStart }) {
                  this.primaryTabArea()
                }
                .width(this.primaryInnerWidthValue())
                .constraintSize({
                  maxWidth: this.isWideSplitLayout() && this.activeTab === 'home' && this.readerCollapsed ? COLLAPSED_FEED_MAX_WIDTH_VP : 10000
                })
                .border(
                  this.isWideSplitLayout() && this.activeTab === 'home' && this.readerCollapsed
                    ? { width: { left: 0.5, right: 0.5 }, color: this.palette.hairline }
                    : { width: 0, color: Color.Transparent }
                )
                .height('100%')
                .clip(true)
              }
              .width(this.primaryPaneWidthValue())
              .height('100%')
              .clip(true)
              .alignItems(HorizontalAlign.Center)
              .backgroundColor(
                this.isWideSplitLayout() && this.activeTab === 'home' && this.readerCollapsed
                  ? this.palette.feedSurface
                  : this.palette.cardSurface
              )
              .hitTestBehavior(
                this.isWideSplitLayout() && this.activeTab === 'home' && this.feedCollapsed
                  ? HitTestMode.None
                  : HitTestMode.Default
              )
              .visibility(this.isPrimaryTabPaneVisible() ? Visibility.Visible : Visibility.None)
              .animation(
                this.draggingSplitter || !this.enableAnimations || !this.isWideSplitLayout() || this.activeTab !== 'home'
                  ? { duration: 0 }
                  : { duration: 205, curve: Curve.FastOutSlowIn }
              )

              // 1vp 垂直分栏发丝线（拖拽时高亮为 1.5vp 主题色）
              Column()
                .width(this.isWideHomeDualPaneVisible() ? (this.draggingSplitter ? 1.5 : 1) : 0)
                .height('100%')
                .backgroundColor(
                  this.draggingSplitter
                    ? withHexAlpha(this.palette.tabIndicatorColor, 'D9')
                    : this.palette.hairline
                )
                .visibility(this.isWideHomeDualPaneVisible() ? Visibility.Visible : Visibility.None)

              // 阅读器面板（同一实例在单栏/双栏/左栏折叠间无缝复用，绝不销毁重建丢楼层）
              Column() {
                Column() {
                  this.buildTopicDetailView(!this.isWideSplitLayout() || this.topicBackStackDepth > 0)
                }
                .width('100%')
                .constraintSize({
                  maxWidth: (this.isWideSplitLayout() && this.feedCollapsed) ||
                    (!this.isWideSplitLayout() && (this.windowSupportsWideLayout() || this.usableContentWidthVp() > CENTERED_READER_MAX_WIDTH_VP))
                    ? CENTERED_READER_MAX_WIDTH_VP
                    : 10000
                })
                .height('100%')
              }
              .layoutWeight(1)
              .height('100%')
              .alignItems(HorizontalAlign.Center)
              .backgroundColor(this.palette.canvas)
              .visibility(this.isReaderPaneVisible() ? Visibility.Visible : Visibility.None)
            }
            .width('100%')
            .height('100%')

            // 1:1 复刻 Android `LinDoResizableSplitHandleOverlay`（24vp 跨缝热区 + 双击复位 0.5 折痕中轴）
            if (this.isWideHomeDualPaneVisible()) {
              this.buildResizableSplitHandle()
            }
          }
          .width('100%')
          .height('100%')

          .focusable(true)
          .onBlur(() => {
            this.metaHeld = false;
          })
          .onKeyEvent((event: KeyEvent): boolean => this.handlePaneShortcut(event))

          // 根级跨屏居中悬浮导航栏（宽屏不再挤压在左栏，自动避让右栏 FAB 且在子页/弹窗下隐藏）
          this.buildRootFloatingNavigation()

          // 根级更新提示胶囊（宽屏靠右下、窄屏居中，对齐 Android LinDoApp.kt:5220-5225）
          if (this.canShowUpdateNoticeBanner() && this.updateInfo !== null) {
            Row() {
              LindoAppUpdateNotice({
                palette: this.palette,
                latestVersion: this.updateInfo.latestVersion,
                bottomOffsetVp: 96 + this.bottomAvoidVp,
                onOpenDialog: () => {
                  this.clearUpdateNoticeTimer();
                  this.showUpdateNotice = false;
                  this.showUpdateDialog = true;
                },
                onDismiss: () => {
                  this.clearUpdateNoticeTimer();
                  if (this.updateInfo !== null && this.updateInfo.preview === null &&
                    this.updateInfo.tagName.trim().length > 0) {
                    SessionStore.saveLastPromptedRelease(this.updateInfo.tagName.trim());
                  }
                  this.showUpdateNotice = false;
                }
              })
            }
            .width('100%')
            .justifyContent(this.isWideSplitLayout() ? FlexAlign.End : FlexAlign.Center)
            .hitTestBehavior(HitTestMode.Transparent)
            .transition(this.noticeSlideUpTransition())
            .onAppear(() => {
              this.armUpdateNoticeDismissTimer();
            })
            .onDisAppear(() => {
              this.clearUpdateNoticeTimer();
            })
          }
        }
        .width('100%')
        .height('100%')
        .padding({ left: this.leftAvoidVp, right: this.rightAvoidVp })
        .backgroundColor(this.palette.cardSurface)
      }

      // 悬浮刷新球（位于主内容/底栏之上、全部全屏模态与抽屉之下，支持自由拖拽吸附左右边缘并持久化）
      if (this.floatingRefreshButton && !this.showWelcome && !this.bridgeModalVisible &&
        this.webModalMode === 'none' && !this.showComposer && !this.showGlobalSearch &&
        !this.showPinnedTopicsSheet && this.communityDirectoryMode === 'none' &&
        this.lightboxImages.length === 0 && !this.showNativeChatPanel &&
        this.inspectUsername.length === 0 && !this.showAccountSwitcher && !this.showQrSheet &&
        !this.showAppIconPage && !this.showGuestGuide && !this.showUpdateDialog &&
        !this.showCloseAllTopicsConfirm && this.pendingExternalAssessment === null) {
        LinDoFloatingRefreshButton({
          palette: this.palette,
          containerWidthVp: this.windowWidthVp,
          containerHeightVp: this.windowHeightVp,
          leftInsetVp: Math.max(12, this.leftAvoidVp + 10),
          rightInsetVp: Math.max(12, this.rightAvoidVp + 10),
          topInsetVp: this.topAvoidVp + 68,
          bottomInsetVp: this.shouldShowFloatingBottomNav()
            ? floatingDockClearanceVp(this.bottomAvoidVp, this.palette.isLightweight) + 16
            : Math.max(24, this.bottomAvoidVp + 18),
          onRight: this.floatingRefreshOnRight,
          yRatio: this.floatingRefreshYRatio,
          isRefreshing: this.isFloatingRefreshLoading(),
          failed: this.isFloatingRefreshFailed(),
          enableAnimations: this.enableAnimations,
          onRefresh: () => {
            this.triggerFloatingRefreshAction();
          },
          onPositionChange: (nextOnRight: boolean, nextYRatio: number) => {
            this.floatingRefreshOnRight = nextOnRight;
            this.floatingRefreshYRatio = nextYRatio;
            SessionStore.saveFloatingRefreshPosition(nextOnRight, nextYRatio);
          }
        })
      }

      // 固定帖子底部半屏抽屉（移动端全宽底部半屏，折叠屏/平板宽屏锚定左侧列表列且不压暗右侧阅读区）
      if (this.showPinnedTopicsSheet) {
        Stack() {
          PinnedTopicsSheet({
            entries: this.pinnedTopics,
            knownTopics: this.topics.concat(this.hotTopics),
            categories: this.categories,
            palette: this.palette,
            bottomAvoidVp: this.bottomAvoidVp,
            isWideSplit: this.isWideSplitLayout() && this.activeTab === 'home',
            isReaderPaneCollapsed: this.readerCollapsed,
            leftPaneWidthVp: this.computedLeftPaneWidthVp(),
            windowWidthVp: this.usableContentWidthVp(),
            windowHeightVp: this.windowHeightVp,
            onDismiss: () => {
              this.showPinnedTopicsSheet = false;
              this.pinnedSheetPausedForTopic = false;
            },
            onSelectTopic: (entry: PinnedTopicEntry) => {
              this.showPinnedTopicsSheet = false;
              if (this.isWideSplitLayout()) {
                this.pinnedSheetPausedForTopic = false;
              } else {
                this.pinnedSheetPausedForTopic = true;
              }
              this.openTopic(entry.topicId, 0);
            },
            onMoveTopic: (tid: number, moveUp: boolean) => {
              PinnedTopicsStore.move(tid, moveUp);
            },
            onUnpinTopic: (tid: number) => {
              PinnedTopicsStore.unpin(tid);
            }
          })
        }
        .width('100%')
        .height('100%')
        .padding({ left: this.leftAvoidVp, right: this.rightAvoidVp })
        .transition(this.opacityFadeTransition())
      }

      // 全站搜索浮层（浏览命中话题时保持会话实例不销毁，返回后恢复查询与滚动位置）
      if (this.searchSessionMounted) {
        Stack() {
          GlobalSearchOverlay({
            palette: this.palette,
            fontScale: this.currentFontScale(),
            topAvoidVp: this.topAvoidVp,
            bottomAvoidVp: this.bottomAvoidVp,
            categories: this.categories,
            initialQuery: this.globalSearchQuery,
            searchQuerySeq: this.searchQuerySeq,
            verifyRetrySignal: this.searchVerifyRetrySignal,
            currentUsername: this.currentUser !== null ? this.currentUser.username : '',
            isLoggedIn: this.currentUser !== null,
            visitedTopicIds: this.visitedTopicIds,
            enableAnimations: this.enableAnimations,
            echRoutingMode: this.echRoutingMode,
            onSwitchNetworkModeAndRetry: (mode: string) => {
              this.handleSwitchNetworkModeAndRetrySearch(mode);
            },
            onClose: () => {
              this.showGlobalSearch = false;
              this.searchPausedForTopic = false;
            },
            onOpenTopicFloor: (tid: number, pnum: number) => {
              this.showGlobalSearch = false;
              if (this.isWideSplitLayout()) {
                this.searchPausedForTopic = false;
              } else {
                this.searchPausedForTopic = true;
              }
              this.openTopic(tid, pnum);
            },
            onInspectUser: (uname: string) => {
              this.openInspectUserCard(uname, false);
            },
            onChallengeRequired: () => {
              this.openWebModal('verify', LinDoCopy.WEB_MODAL_VERIFY_TITLE, 'https://linux.do/');
            },
            onRequireLogin: () => {
              this.promptGuestLogin('登录后查看完整搜索结果');
            },
            onSelectTag: (tag: string) => {
              this.showGlobalSearch = false;
              this.searchPausedForTopic = false;
              if (!this.isWideSplitLayout()) {
                this.clearActiveTopicReader();
              }
              this.selectedTag = tag;
              this.selectedCategory = null;
              this.selectedParentCategory = null;
              if (this.feedSort === 'follow') {
                this.feedSort = 'latest';
              }
              this.activeTab = 'home';
              this.loadFeed(true, false, true);
            }
          })
        }
        .width('100%')
        .height('100%')
        .visibility(this.showGlobalSearch ? Visibility.Visible : Visibility.None)
        .hitTestBehavior(this.showGlobalSearch ? HitTestMode.Default : HitTestMode.None)
        .transition(this.modalLiftTransition())
      }

      // 原生应用广场 & 社区 Wiki 目录面板（对齐 Android MiniAppsPanel / WikiDirectory）
      if (this.communityDirectoryMode !== 'none') {
        Stack() {
          CommunityDirectoryOverlay({
            palette: this.palette,
            topAvoidVp: this.topAvoidVp,
            bottomAvoidVp: this.bottomAvoidVp,
            ownerUsername: this.currentUser !== null ? this.currentUser.username : '',
            mode: this.communityDirectoryMode,
            onClose: () => {
              this.communityDirectoryMode = 'none';
            },
            onOpenWebUrl: (url: string, title: string, compactSheet: boolean) => {
              this.openWebModal('browse', title, url, compactSheet);
            },
            onToast: (msg: string) => {
              this.showToast(msg);
            }
          })
        }
        .width('100%')
        .height('100%')
        .transition(this.modalLiftTransition())
      }

      // 原生社区聊天面板（目录 + 房间时间线，对齐 Android ChatPanel / CommunityPanel）
      if (this.showNativeChatPanel && this.currentUser !== null) {
        Stack() {
          ChatPanelOverlay({
            palette: this.palette,
            covered: this.chatPausedForTopic || this.lightboxImages.length > 0 || this.inspectUsername.length > 0 ||
              this.isAnyWebModalActive() || this.showAccountSwitcher || this.showQrSheet || this.showComposer ||
              this.showAppIconPage || this.showGuestGuide || this.showUpdateDialog || this.showCloseAllTopicsConfirm ||
              this.pendingExternalAssessment !== null,
            fontScale: this.currentFontScale(),
            topAvoidVp: this.topAvoidVp,
            bottomAvoidVp: this.bottomAvoidVp,
            windowWidthVp: this.windowWidthVp,
            currentUserId: this.currentUser.id,
            currentUsername: this.currentUser.username,
            activeChannelId: this.nativeChatChannelId,
            peerHintUsername: this.nativeChatPeerHint,
            verifyRestoreSignal: this.chatVerifyRestoreSignal,
            nudgeSignal: this.chatNudgeSignal,
            enableAnimations: this.enableAnimations,
            onChangeChannel: (nextChId: number) => {
              if (nextChId <= 0) {
                this.showNativeChatPanel = false;
                this.nativeChatChannelId = 0;
                this.nativeChatPeerHint = '';
                this.chatPausedForTopic = false;
                this.chatNudgeSignal += 1;
                return;
              }
              this.nativeChatChannelId = nextChId;
            },
            onClose: () => {
              this.showNativeChatPanel = false;
              this.nativeChatChannelId = 0;
              this.nativeChatPeerHint = '';
              this.chatPausedForTopic = false;
              this.chatNudgeSignal += 1;
            },
            onOpenWebChat: (webUrl: string) => {
              this.openChatInWebModal(webUrl);
            },
            onTriggerVerify: () => {
              this.openWebModal('verify', LinDoCopy.WEB_MODAL_VERIFY_TITLE, 'https://linux.do/');
            },
            onInspectUser: (uname: string, hideChatAction?: boolean) => {
              this.openInspectUserCard(uname, hideChatAction === true);
            },
            onOpenLightbox: (urls: string[], idx: number) => {
              const items: RichImageItem[] = [];
              for (let i = 0; i < urls.length; i++) {
                items.push(new RichImageItem(urls[i], '', 0, 0, urls[i]));
              }
              this.lightboxImages = items;
              this.lightboxIndex = idx;
            },
            onOpenUrl: (targetUrl: string) => {
              const feat: NativeFeature | null = FeatureLinks.resolveFeature(targetUrl);
              if (feat !== null) {
                this.showNativeChatPanel = false;
                this.chatPausedForTopic = false;
                this.handleNativeFeatureLink(feat);
                return;
              }
              const route: LinuxDoInternalRoute | null = LinuxDoSiteRules.parseInternalRoute(targetUrl);
              if (route !== null) {
                if (route.kind === 'chat') {
                  this.nativeChatPeerHint = '';
                  this.nativeChatChannelId = route.chatChannelId;
                  return;
                }
                if (route.kind === 'user') {
                  this.openInspectUserCard(route.username, false);
                  return;
                }
                if (route.kind === 'topic' || route.kind === 'post') {
                  if (!this.isWideSplitLayout()) {
                    this.chatPausedForTopic = true;
                  } else {
                    this.showNativeChatPanel = false;
                  }
                  this.handleInternalRoute(route);
                  return;
                }
                this.showNativeChatPanel = false;
                this.chatPausedForTopic = false;
                this.handleInternalRoute(route);
                return;
              }
              this.openExternalUrlSafely(targetUrl);
            },
            onUnreadChanged: (count: number) => {
              if (this.currentUser !== null && ChatRuntimeStore.getOwner() === this.currentUser.username.trim().toLowerCase()) {
                this.chatUnreadCount = count;
                this.lastChatUnreadPollMs = ChatRuntimeStore.lastSnapshotAtMs;
                this.evaluateLocalMessageNotifications();
              }
            },
            onToast: (msg: string) => {
              this.showToast(msg);
            }
          })
        }
        .width('100%')
        .height('100%')
        .visibility(this.chatPausedForTopic ? Visibility.None : Visibility.Visible)
        .hitTestBehavior(this.chatPausedForTopic ? HitTestMode.None : HitTestMode.Default)
        .transition(this.modalLiftTransition())
      }

      // 用户公开名片浮层
      if (this.inspectUsername.length > 0) {
        Stack() {
          PublicUserCardOverlay({
            username: this.inspectUsername,
            viewerUsername: this.currentUser !== null ? this.currentUser.username : '',
            isLoggedIn: this.currentUser !== null,
            palette: this.palette,
            fontScale: this.currentFontScale(),
            topAvoidVp: this.topAvoidVp,
            bottomAvoidVp: this.bottomAvoidVp,
            enableAnimations: this.enableAnimations,
            echRoutingMode: this.echRoutingMode,
            retrySignal: this.userCardRetrySignal,
            showDirectChatAction: !this.inspectUserHideChatAction,
            onSwitchNetworkModeAndRetry: (nextMode: string) => {
              this.handleSwitchNetworkModeAndRetryUserCard(nextMode);
            },
            onClose: () => {
              this.userCardPausedForTopic = false;
              this.inspectUsername = '';
            },
            onOpenTopicFloor: (tid: number, pnum: number) => {
              if (this.isWideSplitLayout()) {
                this.userCardPausedForTopic = false;
                this.inspectUsername = '';
              } else {
                this.userCardPausedForTopic = true;
              }
              if (this.showNativeChatPanel) {
                if (this.isWideSplitLayout()) {
                  this.showNativeChatPanel = false;
                } else {
                  this.chatPausedForTopic = true;
                }
              }
              if (this.searchSessionMounted && this.showGlobalSearch) {
                this.showGlobalSearch = false;
                if (this.isWideSplitLayout()) {
                  this.searchPausedForTopic = false;
                  this.searchSessionMounted = false;
                } else {
                  this.searchPausedForTopic = true;
                }
              }
              this.openTopic(tid, pnum);
            },
            onOpenExternalUrl: (url: string) => {
              this.openExternalUrlSafely(url);
            },
            onSendPm: (targetUsername: string) => {
              this.userCardPausedForTopic = false;
              this.inspectUsername = '';
              this.openComposerForPm(targetUsername);
            },
            onStartDirectChat: (targetUsername: string) => {
              this.startDirectChatWithUser(targetUsername);
            },
            onRequireLogin: () => {
              this.userCardPausedForTopic = false;
              this.inspectUsername = '';
              this.promptGuestLogin('登录后关注用户或发送私信');
            },
            onToast: (msg: string) => {
              this.showToast(msg);
            }
          })
        }
        .width('100%')
        .height('100%')
        .visibility(this.userCardPausedForTopic ? Visibility.None : Visibility.Visible)
        .hitTestBehavior(this.userCardPausedForTopic ? HitTestMode.None : HitTestMode.Default)
        .transition(this.modalLiftTransition())
      }

      // 发帖 / 回复 / 编辑 / 私信 完整编辑器浮层
      if (this.showComposer) {
        Stack() {
          ComposerOverlay({
            mode: this.composerMode,
            palette: this.palette,
            fontScale: this.currentFontScale(),
            topAvoidVp: this.topAvoidVp,
            bottomAvoidVp: this.bottomAvoidVp,
            enableAnimations: this.enableAnimations,
            currentUsername: this.currentUser !== null ? this.currentUser.username : '',
            categories: this.categories,
            topicId: this.composerTopicId,
            replyToPostNumber: this.composerReplyFloor,
            replyToUsername: this.composerReplyUser,
            initialQuote: this.composerQuote,
            editPostId: this.composerEditPostId,
            initialRaw: this.composerInitialRaw,
            initialTitle: this.composerInitialTitle,
            initialCategoryId: this.composerInitialCatId,
            initialTags: this.composerInitialTags,
            initialRecipients: this.composerInitialRecipients,
            initialDraftKey: this.composerInitialDraftKey,
            canUseTemplates: this.currentUser !== null && this.currentUser.canUseTemplates,
            opUsername: this.currentOpUsername(),
            opCookedHtml: this.currentOpCookedHtml(),
            onClose: () => {
              this.showComposer = false;
              this.syncLocalMetrics();
            },
            onSubmittedTopic: (newTopicId: number) => {
              const wasPm: boolean = this.composerMode === 'new_pm';
              this.showComposer = false;
              this.syncLocalMetrics();
              if (newTopicId > 0) {
                this.showToast(wasPm ? '私信已发送' : '话题已发布');
              } else {
                this.showToast(wasPm ? '私信已提交审核，通过后将发送' : '话题已提交审核，通过后将发布');
              }
              if (wasPm) {
                this.loadPrivateMessages(true);
              } else {
                this.loadFeed(true, false);
              }
              if (newTopicId > 0) {
                this.openTopic(newTopicId, 1, true);
              }
            },
            onSubmittedReplyOrEdit: (tid: number, pnum: number, submittedPost?: PostItem | null) => {
              this.handleSubmittedReplyOrEdit(tid, pnum, submittedPost);
            },
            onChallengeRequired: () => {
              this.openWebModal('verify', LinDoCopy.WEB_MODAL_VERIFY_TITLE, 'https://linux.do/challenge', false, true);
            },
            onToast: (msg: string) => {
              this.showToast(msg);
            }
          })
        }
        .width('100%')
        .height('100%')
        .transition(this.modalLiftTransition())
      }

      // 全屏图片灯箱
      if (this.lightboxImages.length > 0) {
        Stack() {
          ImageLightboxOverlay({
            lightweight: this.lightweight,
            images: this.lightboxImages,
            initialIndex: this.lightboxIndex,
            topAvoidVp: this.topAvoidVp,
            bottomAvoidVp: this.bottomAvoidVp,
            enableAnimations: this.enableAnimations,
            onClose: () => {
              this.lightboxImages = [];
            },
            onOpenExternal: (url: string) => {
              this.openExternalUrlSafely(url);
            },
            onToast: (msg: string) => {
              this.showToast(msg);
            }
          })
        }
        .width('100%')
        .height('100%')
        .transition(this.opacityFadeTransition())
      }

      // 账号切换与管理页
      if (this.showAccountSwitcher) {
        Stack() {
          AccountSettingsContent({
            appIconArtwork: this.appIconArtwork,
            palette: this.palette,
            topAvoidVp: this.topAvoidVp,
            bottomAvoidVp: this.bottomAvoidVp,
            currentUser: this.currentUser,
            savedAccounts: this.savedAccounts,
            enableAnimations: this.enableAnimations,
            backLayer: 55,
            onSwitchAccount: (acc: SavedAccountEntry) => {
              this.switchToSavedAccount(acc);
            },
            onReloginAccount: (acc: SavedAccountEntry) => {
              this.reloginSavedAccount(acc);
            },
            onRemoveAccount: (uname: string) => {
              this.removeSavedAccount(uname);
            },
            onWebLogin: () => {
              this.showAccountSwitcher = false;
              this.startWebLoginFlow(LinDoCopy.WEB_MODAL_LOGIN_TITLE);
            },
            onBrowserAuthAddAccount: () => {
              this.showAccountSwitcher = false;
              this.startBrowserOAuthFlow();
            },
            onScanQrLogin: () => {
              this.showAccountSwitcher = false;
              this.openQrLoginModal('scan');
            },
            onOpenQrLogin: () => {
              this.showAccountSwitcher = false;
              this.openQrLoginModal();
            },
            onLogout: () => {
              this.showAccountSwitcher = false;
              this.handleLogout();
            },
            onClose: () => {
              this.showAccountSwitcher = false;
            }
          })
        }
        .width('100%')
        .height('100%')
        .transition(this.modalLiftTransition())
      }

      // 跨设备扫码 / 相册识图 / 口令登录 Sheet
      if (this.showQrSheet) {
        Stack() {
          QrLoginSheet({
            palette: this.palette,
            topAvoidVp: this.topAvoidVp,
            bottomAvoidVp: this.bottomAvoidVp,
            isLoggedIn: this.currentUser !== null,
            currentUsername: this.currentUser !== null ? this.currentUser.username : '',
            currentAvatarTemplate: this.currentUser !== null ? this.currentUser.avatarTemplate : '',
            overlayMode: this.qrOverlayMode,
            qrGenerating: this.qrGenerating,
            qrGeneratedUri: this.qrGeneratedUri,
            qrBusy: this.qrBusy,
            qrStatusMsg: this.qrStatusMsg,
            qrInputText: this.qrInputText,
            deepLinkMaskedToken: this.qrDeepLinkMasked,
            needsVerify: this.qrNeedsVerify,
            enableAnimations: this.enableAnimations,
            onChangeOverlayMode: (mode: QrOverlayMode) => {
              this.qrOverlayMode = mode;
              if (mode === 'generate' && this.qrGeneratedUri.length === 0) {
                this.generateCrossDeviceQr();
              }
            },
            onRegenerateQr: () => {
              this.generateCrossDeviceQr();
            },
            onCopyGeneratedUri: () => {
              this.copyQrGeneratedUri();
            },
            onChangeInputText: (val: string) => {
              this.qrInputText = val;
              this.qrDeepLinkMasked = false;
              if (this.qrStatusMsg.includes('来自外部链接')) {
                this.qrStatusMsg = '';
              }
            },
            onSwitchToManualPaste: () => {
              this.qrDeepLinkMasked = false;
              this.qrInputText = '';
              this.qrStatusMsg = '';
            },
            onRedeemInput: () => {
              this.redeemQrText(this.qrInputText);
            },
            onScanCamera: () => {
              this.launchSystemQrScanner();
            },
            onPickFromAlbum: () => {
              this.pickQrFromAlbum();
            },
            onTriggerVerify: () => {
              this.openWebModal('verify', LinDoCopy.WEB_MODAL_VERIFY_TITLE, 'https://linux.do/');
            },
            onClose: () => {
              this.showQrSheet = false;
              this.qrDeepLinkMasked = false;
              this.qrNeedsVerify = false;
              this.pendingQrRawAfterVerify = '';
              this.qrAutoRetriedAfterVerify = false;
            }
          })
        }
        .width('100%')
        .height('100%')
        .transition(this.opacityFadeTransition())
      }

      // 应用图标自定义页
      if (this.showAppIconPage) {
        Stack() {
          LinDoAppIconPage({
            palette: this.palette,
            topAvoidVp: this.topAvoidVp,
            bottomAvoidVp: this.bottomAvoidVp,
            currentArtwork: this.appIconArtwork,
            currentBg: this.appIconBg,
            enableAnimations: this.enableAnimations,
            onApplyIcon: (artwork: AppIconArtworkKey, bg: AppIconBgKey) => {
              this.appIconArtwork = artwork;
              this.appIconBg = bg;
              SessionStore.saveAppIconArtwork(artwork);
              SessionStore.saveAppIconBg(bg);
            },
            onClose: () => {
              this.showAppIconPage = false;
            },
            onToast: (msg: string) => {
              this.showToast(msg);
            }
          })
        }
        .width('100%')
        .height('100%')
        .transition(this.modalLiftTransition())
      }

      // 游客互动友好登录引导抽屉
      if (this.showGuestGuide) {
        Stack() {
          GuestLoginGuideSheet({
            palette: this.palette,
            title: this.guestGuideTitle,
            subtitle: this.guestGuideSubtitle,
            bottomAvoidVp: this.bottomAvoidVp,
            appIconArtwork: this.appIconArtwork,
            appIconBg: this.appIconBg,
            enableAnimations: this.enableAnimations,
            savedAccounts: this.savedAccounts,
            onWebLogin: () => {
              this.showGuestGuide = false;
              this.startWebLoginFlow(LinDoCopy.WEB_MODAL_LOGIN_TITLE);
            },
            onBrowserAuthLogin: () => {
              this.showGuestGuide = false;
              this.startBrowserOAuthFlow();
            },
            onQrLogin: () => {
              this.showGuestGuide = false;
              this.openQrLoginModal();
            },
            onSwitchSavedAccount: (uname: string) => {
              this.showGuestGuide = false;
              this.switchToSavedAccountByUsername(uname);
            },
            onOpenSavedAccounts: () => {
              this.showGuestGuide = false;
              this.showAccountSwitcher = true;
            },
            onContinueGuest: () => {
              this.showGuestGuide = false;
            }
          })
        }
        .width('100%')
        .height('100%')
        .transition(this.opacityFadeTransition())
      }

      // 全屏内嵌 ArkWeb 模态层（承载登录与生态浏览；安全验证统一走 Rust BridgeEngine 单通道）
      if (this.webModalMode !== 'none') {
        Stack() {
          WebModalOverlay({
            mode: this.webModalMode,
            title: this.webModalTitle,
            url: this.webModalUrl,
            compactSheet: this.webModalCompactSheet,
            palette: this.palette,
            topAvoidVp: this.topAvoidVp,
            bottomAvoidVp: this.bottomAvoidVp,
            windowWidthVp: this.windowWidthVp,
            enableAnimations: this.enableAnimations,
            onClose: () => {
              this.handleCloseWebModal();
            },
            onOpenInSystemBrowser: (targetUrl: string) => {
              this.openSystemBrowserDirect(targetUrl);
            },
            onLoginSucceeded: () => {
              this.finishWebModalLoginSucceeded();
            },
            onToast: (msg: string) => {
              this.showToast(msg);
            }
          })
        }
        .width('100%')
        .height('100%')
        .transition(this.opacityFadeTransition())
      }

      if (this.activeAnnouncement !== null &&
        this.activeAnnouncement.active &&
        this.activeAnnouncement.display === 'modal' &&
        !this.showWelcome &&
        !this.showUpdateDialog &&
        !this.isAnyWebModalActive()) {
        Stack() {
          AppAnnouncementModalDialog({
            palette: this.palette,
            info: this.activeAnnouncement,
            onOpenTopic: (tid: number) => {
              if (this.activeAnnouncement !== null) {
                this.dismissAppAnnouncement(this.activeAnnouncement.id);
              }
              if (tid > 0) {
                this.openTopic(tid, 0);
              }
            },
            onDismiss: (id: string) => {
              this.dismissAppAnnouncement(id);
            }
          })
        }
        .width('100%')
        .height('100%')
        .zIndex(960)
        .transition(this.opacityFadeTransition())
      }

      // 应用版本检查弹窗（正式版 + Beta 通道共用）
      if (this.showUpdateDialog) {
        Stack() {
          LindoAppUpdateDialog({
            palette: this.palette,
            checking: this.updateChecking,
            info: this.updateInfo,
            enableAnimations: this.enableAnimations,
            onRecheck: () => {
              if (this.updateDialogIsBeta) {
                this.triggerBetaUpdateCheck();
              } else {
                this.triggerUpdateCheck(true);
              }
            },
            onOpenPreview: () => {
              this.openPreviewTask();
            },
            onDownload: (url: string) => {
              if (AppUpdateManager.usesPreviewChannel()) {
                return;
              }
              this.closeUpdateDialog();
              this.openSystemBrowserDirect(url);
            },
            onSkipRelease: (tagName: string) => {
              if (tagName.trim().length > 0) {
                SessionStore.saveLastPromptedRelease(tagName.trim());
              }
              this.showUpdateNotice = false;
              this.closeUpdateDialog();
              this.showToast('已跳过此版本更新提醒');
            },
            onClose: () => {
              this.closeUpdateDialog();
            }
          })
        }
        .width('100%')
        .height('100%')
        .transition(this.opacityFadeTransition())
      }

      // 关闭全部已打开帖子确认弹窗（存在关联草稿时触发，对齐 Android showCloseAllTabsConfirm）
      if (this.showCloseAllTopicsConfirm) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#73000000')
            .onClick(() => {
              this.showCloseAllTopicsConfirm = false;
            })
          Column({ space: 14 }) {
            Text('关闭全部已打开帖子？')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
              .width('100%')
            Text('部分已打开帖子存在未发送的本地草稿（草稿本身仍会保留在「我的 → 草稿」中），确定全部关闭吗？')
              .fontSize(13.5)
              .lineHeight(19)
              .fontColor(this.palette.inkSecondary)
              .width('100%')
            Row({ space: 10 }) {
              Button('取消')
                .type(ButtonType.Normal)
                .layoutWeight(1)
                .height(40)
                .borderRadius(10)
                .fontColor(this.palette.inkPrimary)
                .backgroundColor(this.palette.subtleSurface)
                .onClick(() => {
                  this.showCloseAllTopicsConfirm = false;
                })
              Button('全部关闭')
                .type(ButtonType.Normal)
                .layoutWeight(1)
                .height(40)
                .borderRadius(10)
                .fontColor('#FFFFFF')
                .backgroundColor('#EF4444')
                .onClick(() => {
                  this.performCloseAllOpenTopics();
                })
            }
            .width('100%')
          }
          .width('84%')
          .constraintSize({ maxWidth: 340 })
          .padding(18)
          .borderRadius(16)
          .backgroundColor(this.palette.cardSurface)
        }
        .width('100%')
        .height('100%')
        .transition(this.opacityFadeTransition())
      }

      // 外链安全确认弹窗
      if (this.pendingExternalAssessment !== null) {
        Stack() {
          ExternalLinkSafetyDialog({
            assessment: this.pendingExternalAssessment,
            palette: this.palette,
            enableAnimations: this.enableAnimations,
            preferInApp: this.openExternalLinksInAppTab,
            onOpenOnce: (targetUrl: string) => {
              this.pendingExternalAssessment = null;
              this.openExternalTargetDirect(targetUrl);
            },
            onOpenAlternative: (targetUrl: string) => {
              this.pendingExternalAssessment = null;
              const clean: string = targetUrl.trim();
              if (this.openExternalLinksInAppTab) {
                this.openSystemBrowserDirect(clean);
              } else {
                this.openWebModal('browse', '网页浏览', clean);
              }
            },
            onTrustAndOpen: (host: string, targetUrl: string) => {
              SessionStore.addTrustedExternalHost(host);
              this.pendingExternalAssessment = null;
              this.openExternalTargetDirect(targetUrl);
            },
            onCopyUrl: (targetUrl: string) => {
              this.copyPlainTextToClipboard(targetUrl, '已复制链接');
            },
            onDismiss: () => {
              this.pendingExternalAssessment = null;
            }
          })
        }
        .width('100%')
        .height('100%')
        .transition(this.opacityFadeTransition())
      }

      // 常驻非侵入「需安全确认」悬浮胶囊 / 连续 3 次 CF 403 阅读同步手动验证胶囊
      if (this.verifyAttentionNeeded &&
        !this.showWelcome && !this.bridgeModalVisible && this.webModalMode === 'none') {
        Stack({
          alignContent: (this.isWideSplitLayout() || this.mobileShowingDetail)
            ? Alignment.BottomStart
            : Alignment.BottomEnd
        }) {
          VerifyAttentionFloatingPill({
            palette: this.palette,
            label: '需安全确认',
            showQuickRefresh: true,
            alignStart: this.isWideSplitLayout() || this.mobileShowingDetail,
            bottomOffsetVp: this.keyboardHeightVp > 0
              ? 14
              : (this.mobileShowingDetail && !this.isWideSplitLayout()
                ? this.bottomAvoidVp + 68
                : floatingDockClearanceVp(this.bottomAvoidVp, this.palette.isLightweight) + 8),
            onVerify: () => {
              this.verifyAttentionNeeded = false;
              NetworkPolicyEngine.setVerifyAttentionNeeded(false);
              DiscourseClient.prepareForManualRecovery(false);
              this.openWebModal('verify', '站点安全验证', 'https://linux.do/challenge', false, true);
            },
            onQuickRefresh: () => {
              this.verifyAttentionNeeded = false;
              NetworkPolicyEngine.setVerifyAttentionNeeded(false);
              DiscourseClient.prepareForManualRecovery(false);
              if (this.activeTopicId > 0 && (this.isWideSplitLayout() || this.mobileShowingDetail)) {
                this.openTopic(this.activeTopicId, this.highlightedPostNumber, true, false, false);
              }
              if (this.isWideSplitLayout() || !this.mobileShowingDetail) {
                this.loadFeed(true, true);
              }
            }
          })
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.Transparent)
        .zIndex(950)
      } else if (this.readingSyncVerifyNeeded && this.currentUser !== null &&
        !this.showWelcome && !this.bridgeModalVisible && this.webModalMode === 'none') {
        Stack({
          alignContent: (this.isWideSplitLayout() || this.mobileShowingDetail)
            ? Alignment.BottomStart
            : Alignment.BottomEnd
        }) {
          ReadingSyncVerifyFloatingPill({
            palette: this.palette,
            alignStart: this.isWideSplitLayout() || this.mobileShowingDetail,
            bottomOffsetVp: this.keyboardHeightVp > 0
              ? 14
              : (this.mobileShowingDetail && !this.isWideSplitLayout()
                ? this.bottomAvoidVp + 68
                : floatingDockClearanceVp(this.bottomAvoidVp, this.palette.isLightweight) + 8),
            onVerify: () => {
              NetworkPolicyEngine.armReadingSyncForceVerify();
              DiscourseClient.prepareForManualRecovery(false);
              this.openWebModal('verify', '站点安全验证', 'https://linux.do/challenge', false, true);
            },
            onDismiss: () => {
              const latestCf: string = ArkWebApiBridge.extractCookieValue(
                ArkWebApiBridge.shared().readCookies(),
                'cf_clearance'
              ).trim();
              this.readingSyncVerifyNeeded = false;
              NetworkPolicyEngine.dismissReadingSyncVerifyNotice(latestCf);
            }
          })
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.Transparent)
        .zIndex(950)
      }

      // 常驻底部「登录已过期 · 重新登录 | ×」胶囊（1:1 对齐 Android LinDoSessionNoticesOverlay）
      if (this.sessionExpiredBannerUser.length > 0 && this.currentUser === null && !this.showWelcome &&
        !this.bridgeModalVisible && this.webModalMode === 'none') {
        Stack({ alignContent: Alignment.Bottom }) {
          SessionExpiredBannerPill({
            palette: this.palette,
            bottomOffsetVp: this.keyboardHeightVp > 0
              ? 14
              : floatingDockClearanceVp(this.bottomAvoidVp, this.palette.isLightweight) + 8,
            onRelogin: () => {
              this.promptGuestLogin('重新登录 LINUX DO', '登录已过期，请选择登录方式。');
            },
            onDismiss: () => {
              this.sessionExpiredBannerUser = '';
            }
          })
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.Transparent)
        .zIndex(955)
      }

      // 底部居中高对比悬浮提示胶囊（三端统一样式，全屏浮层下自动回落至自然底距）
      if (this.toastBanner.length > 0) {
        Stack({ alignContent: Alignment.Bottom }) {
          LinDoBottomToastPill({
            palette: this.palette,
            message: this.toastBanner,
            bottomOffsetVp: this.toastBottomOffsetVp()
          })
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.None)
        .zIndex(2000)
        .transition(this.opacityFadeTransition())
      }
    }
    .width('100%')
    .height('100%')
    .onTouch((ev: TouchEvent) => {
      if (ev.type === TouchType.Down || ev.type === TouchType.Up) {
        ArkWebApiBridge.shared().markUserActivity();
        HarmonyMessageBusClient.shared().markUserActivity();
      }
    })
    .onKeyEvent((ev: KeyEvent): boolean => {
      if (ev.type === KeyType.Down) {
        ArkWebApiBridge.shared().markUserActivity();
        HarmonyMessageBusClient.shared().markUserActivity();
      }
      return false;
    })
    .backgroundColor(this.palette.canvas)
  }
}
