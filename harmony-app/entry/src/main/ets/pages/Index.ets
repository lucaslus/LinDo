import { common, Want } from '@kit.AbilityKit';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { detectBarcode, scanBarcode, scanCore } from '@kit.ScanKit';
import { ComposerMode, ComposerOverlay } from '../components/ComposerOverlay';
import { FloatingBottomNav } from '../components/FloatingBottomNav';
import { GlobalSearchOverlay } from '../components/GlobalSearchOverlay';
import { HiddenApiWebHost } from '../components/HiddenApiWebHost';
import { ImageLightboxOverlay } from '../components/ImageLightboxOverlay';
import { PublicUserCardOverlay } from '../components/PublicUserCardOverlay';
import { WebModalOverlay } from '../components/WebModalOverlay';
import { BrowserOAuthPayload, BrowserOAuthRequest, QrLoginCodec, QrParseResult } from '../core/auth/QrLoginCodec';
import { LinDoCopy } from '../core/copy/LinDoCopy';
import { DiagnosticLogger } from '../core/diagnostics/DiagnosticLogger';
import {
  CategoryMeta,
  countEffectivePendingTopics,
  CurrentUserProfile,
  EcosystemPortal,
  evaluatePendingFeedPoll,
  FeedSortKey,
  GrantedBadgeItem,
  MainTabKey,
  NotificationFilterKey,
  NotificationItem,
  PendingFeedApplyDecision,
  PendingFeedSnapshot,
  PostItem,
  PrivateMessageBoxKey,
  resolvePendingFeedApply,
  STALE_PENDING_SNAPSHOT_MS,
  TopicDetail,
  TopicSummary,
  TopPeriodKey
} from '../core/model/LinuxDoModels';
import { ArkWebApiBridge } from '../core/network/ArkWebApiBridge';
import { ApiResult, DiscourseClient, FeedPageResult, NotificationPageResult } from '../core/network/DiscourseClient';
import { APP_STORAGE_ECH_READY, EchGatewayBridge } from '../core/network/EchGatewayBridge';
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
import {
  AppearanceMode,
  BrandThemeKey,
  buildLinDoPalette,
  FONT_SCALE_PRESETS,
  LinDoPalette,
  withHexAlpha
} from '../core/theme/LinDoPalette';
import { AppUpdateManager, UpdateCheckInfo } from '../core/update/AppUpdateManager';
import EntryAbility, {
  APP_STORAGE_APP_IN_FOREGROUND,
  APP_STORAGE_BOTTOM_AVOID_VP,
  APP_STORAGE_KEYBOARD_HEIGHT_VP,
  APP_STORAGE_LEFT_AVOID_VP,
  APP_STORAGE_PENDING_DEEP_LINK,
  APP_STORAGE_RIGHT_AVOID_VP,
  APP_STORAGE_SYSTEM_DARK,
  APP_STORAGE_TOP_AVOID_VP,
  APP_STORAGE_WINDOW_HEIGHT_VP,
  APP_STORAGE_WINDOW_WIDTH_VP
} from '../entryability/EntryAbility';
import {
  BackNavigationBridge,
  computeSplitPaneLeftWidthVp,
  computeUpdatedSplitFractionAfterDrag,
  DEFAULT_MOBILE_SPLIT_FRACTION,
  shouldUseWideSplitLayout,
  WebModalMode
} from '../state/AppState';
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
  upsertOpenTopicTab
} from '../ui/CommunityCustomization';
import {
  AppIconArtworkKey,
  AppIconBgKey,
  LinDoAppIconPage,
  normalizeAppIconArtwork,
  normalizeAppIconBg
} from '../ui/LinDoAppIcon';
import { LindoAppUpdateDialog, LindoAppUpdateNotice } from '../ui/LindoAppUpdateDialog';
import { QrLoginSheet, QrOverlayMode } from '../ui/QrLoginSheet';
import { ExternalLinkSafetyDialog } from '../ui/Wave2RichMediaViews';
import { DiscoverTabView } from './DiscoverTabView';
import { FeedTabView } from './FeedTabView';
import { MessagesTabView, MessagesViewTabKey } from './MessagesTabView';
import { ProfileTabView } from './ProfileTabView';
import { clearPendingTopicTimings, TopicDetailView } from './TopicDetailView';
import { GuestLoginGuideSheet, WelcomeView } from './WelcomeView';

const TOPIC_DETAIL_CACHE_TTL_MS: number = 90_000;
const TOPIC_DETAIL_CACHE_MAX: number = 28;
const HOT_TOPICS_CACHE_TTL_MS: number = 300_000;
const FEED_REQUEST_TIMEOUT_MS: number = 34_000;

class CachedTopicDetailEntry {
  detail: TopicDetail;
  cachedAtMs: number;

  constructor(detail: TopicDetail, cachedAtMs: number) {
    this.detail = detail;
    this.cachedAtMs = cachedAtMs;
  }
}

class CachedHotTopicsEntry {
  topics: TopicSummary[];
  cachedAtMs: number;

  constructor(topics: TopicSummary[], cachedAtMs: number) {
    this.topics = topics;
    this.cachedAtMs = cachedAtMs;
  }
}

@Entry
@Component
struct Index {
  @StorageProp(APP_STORAGE_TOP_AVOID_VP) topAvoidVp: number = 0;
  @StorageProp(APP_STORAGE_BOTTOM_AVOID_VP) bottomAvoidVp: number = 0;
  @StorageProp(APP_STORAGE_LEFT_AVOID_VP) leftAvoidVp: number = 0;
  @StorageProp(APP_STORAGE_RIGHT_AVOID_VP) rightAvoidVp: number = 0;
  @StorageProp(APP_STORAGE_WINDOW_WIDTH_VP) @Watch('onWindowGeometryChanged') windowWidthVp: number = 390;
  @StorageProp(APP_STORAGE_WINDOW_HEIGHT_VP) @Watch('onWindowGeometryChanged') windowHeightVp: number = 844;
  @StorageProp(APP_STORAGE_KEYBOARD_HEIGHT_VP) keyboardHeightVp: number = 0;
  @StorageProp(APP_STORAGE_SYSTEM_DARK) @Watch('rebuildPalette') systemDark: boolean = false;
  @StorageProp(APP_STORAGE_ECH_READY) echReady: boolean = false;
  @StorageProp(APP_STORAGE_APP_IN_FOREGROUND) appInForeground: boolean = true;
  @StorageLink(APP_STORAGE_PENDING_DEEP_LINK) @Watch('onIncomingDeepLinkChanged') pendingDeepLink: string = '';

  // 外观与交互偏好
  @State private appearanceMode: AppearanceMode = 'system';
  @State private themeKey: BrandThemeKey = 'WARM_ORANGE';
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
  @State private enableAnimations: boolean = true;
  @State private showHomeMotto: boolean = false;
  @State private autoOpenFirstTopic: boolean = false;
  @State private keepOpenTopics: boolean = false;
  @State private rememberReadingFloor: boolean = true;
  @State private navOrderCsv: string = 'HOME,DISCOVER,PUBLISH,MESSAGES,PROFILE';
  @State private parsedNavOrder: NavigationItemKey[] = parseNavOrder('HOME,DISCOVER,PUBLISH,MESSAGES,PROFILE');
  @State private discoverSectionOrderCsv: string = 'HOT_TOPICS,CATEGORIES,TAGS,ECOSYSTEM';
  @State private parsedDiscoverSectionOrder: DiscoverSectionKey[] = parseDiscoverSectionOrder('HOT_TOPICS,CATEGORIES,TAGS,ECOSYSTEM');
  @State private appIconArtwork: AppIconArtworkKey = 'happy';
  @State private appIconBg: AppIconBgKey = 'system';
  @State private echRoutingMode: string = 'smart_auto';
  @State private echActiveRouteLabel: string = '';
  @State private palette: LinDoPalette = buildLinDoPalette(false, 'WARM_ORANGE');

  // 入口与导航态
  @State private showWelcome: boolean = true;
  @State private activeTab: MainTabKey = 'home';

  // 会话与多账号态
  @State private currentUser: CurrentUserProfile | null = null;
  @State private savedAccounts: SavedAccountEntry[] = [];
  @State private userBadges: GrantedBadgeItem[] = [];
  @State private showAccountSwitcher: boolean = false;

  // 首页 Feed 态
  @State private feedSort: FeedSortKey = 'latest';
  @State private topPeriod: TopPeriodKey = 'daily';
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
  private lastPendingInstantApplyAtMs: number = 0;
  private unsubscribeReadRecovery: (() => void) | null = null;
  private pendingWebLoginFloorSync: boolean = false;
  private browserOAuthRedeeming: boolean = false;
  private pendingBrowserOAuthUriAfterVerify: string = '';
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
  @State private notificationsInitialized: boolean = false;
  @State private notificationsLoadingMore: boolean = false;
  @State private notificationsHasMore: boolean = false;
  @State private notificationsError: string = '';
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
  @State private chatUnread: boolean = false;
  private lastChatUnreadPollMs: number = 0;
  private warmupTimerIds: number[] = [];

  // 应用更新、验证引导与图标定制弹窗
  @State private hasAppUpdate: boolean = false;
  @State private updateInfo: UpdateCheckInfo | null = null;
  @State private updateChecking: boolean = false;
  @State private betaUpdateChecking: boolean = false;
  @State private updateDialogIsBeta: boolean = false;
  @State private showUpdateDialog: boolean = false;
  @State private showUpdateNotice: boolean = false;
  private updateNoticeTimerId: number = -1;
  @State private showAppIconPage: boolean = false;
  @State private loopHintVisible: boolean = false;

  // 搜索 / 外链安全 / 游客登录引导 / 个人名片 / 灯箱 / 编辑器 / Profile 信号
  @State private searchSessionMounted: boolean = false;
  @State private searchPausedForTopic: boolean = false;
  @State private showGlobalSearch: boolean = false;
  @State private globalSearchQuery: string = '';
  @State private searchQuerySeq: number = 0;
  @State private searchVerifyRetrySignal: number = 0;
  @State private pendingExternalAssessment: ExternalUrlAssessment | null = null;
  @State private showGuestGuide: boolean = false;
  @State private guestGuideTitle: string = '登录后参与社区互动';
  @State private guestGuideSubtitle: string = '点赞、回复、发帖及查看私有版块需要先登录你的 LINUX DO 账号。';
  @State private inspectUsername: string = '';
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

  aboutToAppear(): void {
    this.loopHintVisible = ArkWebApiBridge.shared().isLoopHintVisible();
    ArkWebApiBridge.shared().setChallengeHandler(() => {
      if (!this.showWelcome && this.webModalMode === 'none') {
        this.feedChallenge = true;
      }
    });
    ArkWebApiBridge.shared().setLoopHintHandler((visible: boolean) => {
      this.loopHintVisible = visible;
    });
    ArkWebApiBridge.shared().setSessionExpiredHandler(() => {
      this.handlePassiveSessionExpired();
    });
    DiscourseClient.setTopicReadFloorListener((tid: number, confirmedFloor: number) => {
      this.recordConfirmedReadFloor(tid, confirmedFloor);
    });
    TopicLastViewedFloorStore.onPersist = (encoded: string) => {
      SessionStore.saveLastViewedFloors(encoded);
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
    this.bootstrapApp();
  }

  private startForegroundPollTimers(): void {
    this.stopForegroundPollTimers();
    this.pendingFeedPollTimerId = setInterval(() => {
      this.pollPendingNewTopicsOnce();
    }, 180000);
    this.notifChatPollTimerId = setInterval(() => {
      this.pollForegroundNotifAndChatOnce();
    }, 180000);
  }

  private stopForegroundPollTimers(): void {
    if (this.pendingFeedPollTimerId >= 0) {
      clearInterval(this.pendingFeedPollTimerId);
      this.pendingFeedPollTimerId = -1;
    }
    if (this.notifChatPollTimerId >= 0) {
      clearInterval(this.notifChatPollTimerId);
      this.notifChatPollTimerId = -1;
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
        this.webModalMode !== 'none' ||
        ArkWebApiBridge.shared().isBackgroundChallengeCooldownActive() ||
        DiscourseClient.getServerRateLimitUntilMs() > Date.now()
      ) {
        return;
      }
      task();
    }, delayMs);
    this.warmupTimerIds.push(id);
  }

  private pollForegroundNotifAndChatOnce(): void {
    const nowMs: number = Date.now();
    if (
      !this.appInForeground ||
      this.lastHiddenAtMs > 0 ||
      this.showWelcome ||
      this.currentUser === null ||
      this.webModalMode !== 'none' ||
      ArkWebApiBridge.shared().isBackgroundChallengeCooldownActive() ||
      DiscourseClient.getServerRateLimitUntilMs() > nowMs
    ) {
      return;
    }
    if ((nowMs - this.lastNotifPollMs) >= 60000) {
      this.refreshUnreadNotificationsQuietly();
    }
    if ((nowMs - this.lastChatUnreadPollMs) >= 60000) {
      this.refreshDirectChatUnread();
    }
  }

  private refreshEchStatusState(): void {
    this.echRoutingMode = EchGatewayBridge.getRoutingMode();
    this.echActiveRouteLabel = EchGatewayBridge.getStatusSubtitle();
  }

  private async handleEchRoutingModeChange(mode: string): Promise<void> {
    await EchGatewayBridge.setRoutingMode(mode);
    this.refreshEchStatusState();
    this.showToast('已更新 ECH 链路策略');
  }

  private handleEchRouteChanged(reason: string): void {
    ArkWebApiBridge.shared().recycleHiddenBridge(reason);
    this.refreshEchStatusState();
    if (this.showWelcome || !this.appInForeground || this.lastHiddenAtMs > 0 || this.webModalMode !== 'none') {
      return;
    }
    if ((this.feedError.length > 0 || this.feedChallenge) && !this.feedLoading && !this.feedRefreshing) {
      DiscourseClient.prepareForManualRecovery();
      this.loadFeed(true, false);
    }
    if (this.activeTopicId > 0 && (this.topicError.length > 0 || this.topicChallenge) && !this.topicLoading) {
      DiscourseClient.prepareForManualRecovery();
      this.openTopic(this.activeTopicId, this.highlightedPostNumber, true, false, true);
    }
  }

  private handleReadRecoveryCanary(): void {
    if (
      !this.appInForeground ||
      this.lastHiddenAtMs > 0 ||
      this.showWelcome ||
      this.webModalMode !== 'none' ||
      this.feedChallenge ||
      this.topicChallenge
    ) {
      return;
    }
    if (this.feedError.length > 0 && !this.feedLoading && !this.feedRefreshing) {
      this.loadFeed(true, false);
    } else if (this.loadMoreError && !this.feedLoading && this.feedHasMore) {
      this.loadFeed(false, false);
    }
    if (this.activeTopicId > 0 && this.topicError.length > 0 && !this.topicLoading) {
      this.openTopic(this.activeTopicId, this.highlightedPostNumber, true, false, false);
    }
    if (this.searchSessionMounted && this.showGlobalSearch) {
      this.searchVerifyRetrySignal += 1;
    }
  }

  onPageHide(): void {
    this.lastHiddenAtMs = Date.now();
    this.stopForegroundPollTimers();
    TopicLastViewedFloorStore.flushPendingPersist();
  }

  onPageShow(): void {
    const nowMs: number = Date.now();
    const pausedMs: number = this.lastHiddenAtMs > 0 ? Math.max(0, nowMs - this.lastHiddenAtMs) : 0;
    if (pausedMs >= 60000 && this.webModalMode === 'verify') {
      this.webModalMode = 'none';
      DiagnosticLogger.info('NETWORK', 'SiteVerify', 'Auto-dismissed stale verify modal after long background resume');
    }
    this.lastHiddenAtMs = 0;
    this.startForegroundPollTimers();
    this.refreshEchStatusState();

    if (!this.echReady) {
      return;
    }
    if (pausedMs >= 15000) {
      // reapStaleRequests 内部已统一处理 >= 300s 休眠的去重重建，避免与 EntryAbility.onForeground 重复回收隐藏桥
      ArkWebApiBridge.shared().reapStaleRequests(pausedMs);
    }
    ArkWebApiBridge.shared().ensureOriginLoaded();
    if (!this.showWelcome && this.topics.length === 0 && !this.feedLoading && !this.feedChallenge && this.webModalMode === 'none') {
      this.feedLoading = true;
      this.loadFeed(true, false);
    } else if (
      !this.showWelcome &&
      this.topics.length > 0 &&
      !this.feedLoading &&
      !this.feedRefreshing &&
      !this.feedChallenge &&
      !ArkWebApiBridge.shared().isBackgroundChallengeCooldownActive() &&
      this.webModalMode === 'none' &&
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
      this.webModalMode === 'none'
    ) {
      if ((nowMs - this.lastChatUnreadPollMs) >= 60000) {
        this.refreshDirectChatUnread();
      }
      if ((nowMs - this.lastNotifPollMs) >= 60000) {
        this.refreshUnreadNotificationsQuietly();
      }
    }
  }

  aboutToDisappear(): void {
    ArkWebApiBridge.shared().setChallengeHandler(null);
    ArkWebApiBridge.shared().setLoopHintHandler(null);
    ArkWebApiBridge.shared().setSessionExpiredHandler(null);
    DiscourseClient.setTopicReadFloorListener(null);
    EchGatewayBridge.setRouteChangedListener(null);
    if (this.unsubscribeReadRecovery !== null) {
      this.unsubscribeReadRecovery();
      this.unsubscribeReadRecovery = null;
    }
    BackNavigationBridge.clear();
    this.stopForegroundPollTimers();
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

  onBackPress(): boolean {
    // 严格按屏幕真实 Z-order 从顶到底依次消费返回键，绝不越层误关底层浮层
    if (this.pendingExternalAssessment !== null) {
      this.pendingExternalAssessment = null;
      return true;
    }
    if (this.showUpdateDialog) {
      this.showUpdateDialog = false;
      return true;
    }
    if (this.webModalMode !== 'none') {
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
    if (this.inspectUsername.length > 0) {
      if (BackNavigationBridge.tryDispatchAtLayer(60)) {
        return true;
      }
      this.inspectUsername = '';
      return true;
    }
    if (this.showGlobalSearch) {
      this.showGlobalSearch = false;
      this.searchPausedForTopic = false;
      this.searchSessionMounted = false;
      return true;
    }
    // 优先处理阅读器内部打开的子抽屉与弹窗（layer 20），避免在窄屏从书签/历史打开帖子时误穿透关掉底层 Tab 子页
    if (this.isReaderPaneVisible() && BackNavigationBridge.tryDispatchAtLayer(20)) {
      return true;
    }
    if (!this.isWideSplitLayout() && this.mobileShowingDetail && this.activeTopicId > 0) {
      this.clearActiveTopicReader();
      this.readerClosedByUser = true;
      this.syncLocalMetrics();
      if (this.searchPausedForTopic) {
        this.showGlobalSearch = true;
        this.searchPausedForTopic = false;
      }
      return true;
    }
    // 处理 MessagesTabView / ProfileTabView 内部打开的子抽屉与弹窗（layer 10）
    if (BackNavigationBridge.tryDispatchAtLayer(10)) {
      return true;
    }
    if (this.isWideSplitLayout()) {
      if (this.feedCollapsed) {
        this.feedCollapsed = false;
        return true;
      }
      if (this.readerCollapsed) {
        this.readerCollapsed = false;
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
    return true;
  }

  private effectiveDockTrailingWidthVp(): number {
    if (this.isWideSplitLayout() && this.activeTab === 'home' && !this.readerCollapsed && this.activeTopicDetail !== null) {
      return this.readerActionsWidthVp;
    }
    return 0;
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
        this.searchSessionMounted = false;
      }
      this.tryAutoOpenFirstTopicIfEligible();
    } else {
      // 宽屏 -> 窄屏（如折叠屏合盖或进入分屏）：复位折叠栏态，若当前为主动打开的帖子则保留在全屏阅读器中
      this.feedCollapsed = false;
      this.readerCollapsed = false;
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
      const firstNonPinned: TopicSummary | null = this.findFirstNonPinnedTopic(this.topics);
      if (firstNonPinned !== null) {
        this.openTopic(firstNonPinned.id, 0, false, false, false, true);
      }
    }
  }

  private currentFontScale(): number {
    return FONT_SCALE_PRESETS[this.fontScaleIndex] ?? 1.0;
  }

  private rebuildPalette(): void {
    const isDark: boolean = this.appearanceMode === 'dark' ||
      (this.appearanceMode === 'system' && this.systemDark);
    this.palette = buildLinDoPalette(isDark, this.themeKey);
    EntryAbility.syncSystemBarForDarkMode(isDark);
  }

  private showToast(message: string): void {
    this.toastBanner = message;
    if (this.toastTimerId >= 0) {
      clearTimeout(this.toastTimerId);
    }
    this.toastTimerId = setTimeout(() => {
      this.toastBanner = '';
      this.toastTimerId = -1;
    }, 2600);
  }

  private syncLocalMetrics(): void {
    const owner: string = this.currentUser !== null ? this.currentUser.username : '';
    SessionStore.setActiveReadHistoryOwner(owner);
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
    this.fontScaleIndex = snap.fontScaleIndex;
    this.isCompactFeed = snap.isCompactFeed;
    this.wideSplitEnabled = snap.wideSplitEnabled;
    this.splitFraction = snap.splitFraction;
    this.enableAnimations = snap.enableAnimations;
    this.showHomeMotto = snap.showHomeMotto;
    this.autoOpenFirstTopic = snap.autoOpenFirstTopic;
    this.keepOpenTopics = snap.keepOpenTopics;
    this.rememberReadingFloor = snap.rememberReadingFloor;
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

  private async bootstrapApp(): Promise<void> {
    const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    await SessionStore.init(ctx);
    await SessionStore.whenReady();
    TopicLastViewedFloorStore.restore(SessionStore.loadLastViewedFloors());
    const trustedHosts: string[] = SessionStore.loadTrustedExternalHosts();
    for (let i = 0; i < trustedHosts.length; i++) {
      LinuxDoSiteRules.rememberTrustedExternalHost(trustedHosts[i]);
    }
    const snap: StoredPreferencesSnapshot = this.hydrateCachedStateSync();
    await EchGatewayBridge.initializeAndApply(ctx);
    this.refreshEchStatusState();
    this.savedAccounts = await SessionStore.loadSavedAccounts();

    // P1-B2: 若上次「添加账号」中途闪退/被杀进程，启动时自动恢复备份会话凭证
    const crashBackupCookies: string = await SessionStore.loadPendingAddAccountBackupCookies();
    if (crashBackupCookies.length > 0) {
      if (!ArkWebApiBridge.shared().hasAuthCookie()) {
        DiagnosticLogger.info('AUTH', 'Bootstrap', 'Restoring interrupted add-account backup cookies');
        await ArkWebApiBridge.shared().runUnderAccountSwitchGate(async () => {
          await ArkWebApiBridge.shared().applyAccountCookies(crashBackupCookies);
        });
      }
      await SessionStore.clearPendingAddAccountBackupCookies();
    }

    const restoredCookies: boolean = await ArkWebApiBridge.shared().restoreAuthCookiesFromStore();
    const hasCookie: boolean = restoredCookies || ArkWebApiBridge.shared().hasAuthCookie();

    if (hasCookie || snap.guestEntered) {
      this.showWelcome = false;
      if (this.topics.length === 0) {
        this.feedLoading = true;
      }
    }

    if (this.pendingDeepLink.length > 0) {
      this.onIncomingDeepLinkChanged();
    }

    await this.refreshSessionAndInitialData();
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
    const cookies: string = ArkWebApiBridge.shared().getAuthCookiePair();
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
    await SessionStore.upsertSavedAccount(entry);
    this.savedAccounts = await SessionStore.loadSavedAccounts();
  }

  private async refreshSessionAndInitialData(): Promise<void> {
    this.clearWarmupTimers();
    const sessSeq: number = this.accountSessionSeq;
    const wasShowingWelcome: boolean = this.showWelcome;
    let feedPromise: Promise<void> | null = !wasShowingWelcome ? this.loadFeed(true, false) : null;
    const catPromise: Promise<void> = this.loadCategories().then(() => {
      if (sessSeq === this.accountSessionSeq && this.topics.length > 0) {
        this.topics = DiscourseClient.backfillTopicCategories(this.topics);
      }
    });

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
      SessionStore.saveLastUsername(userRes.data.username);
      SessionStore.setActiveReadHistoryOwner(userRes.data.username);
      this.syncLocalMetrics();
      await this.persistCurrentUserAccount(userRes.data);
      if (sessSeq !== this.accountSessionSeq) {
        return;
      }
      if (wasShowingWelcome || this.showWelcome) {
        this.feedLoading = true;
        this.feedInitialized = false;
        this.showWelcome = false;
        feedPromise = this.loadFeed(true, false);
      }
    } else if (userRes.challengeRequired) {
      this.feedChallenge = true;
      if (this.topics.length === 0 && this.feedError.length === 0) {
        this.feedError = '需要完成站点安全验证';
      }
    }

    if (feedPromise !== null) {
      await feedPromise;
    }
    await catPromise;
    if (sessSeq !== this.accountSessionSeq) {
      return;
    }

    // P0-N2: 错峰后台预热（替代单拍 7 请求突发，严防触发 Cloudflare 429）
    this.scheduleWarmupStep(1200, sessSeq, () => {
      this.triggerUpdateCheck(false);
      if (this.currentUser !== null) {
        this.loadUserBadges(this.currentUser.username);
      }
    });
    this.scheduleWarmupStep(2800, sessSeq, () => {
      if (this.currentUser !== null) {
        this.loadNotifications(true);
      }
    });
    this.scheduleWarmupStep(4400, sessSeq, () => {
      if (!this.hotInitialized && !this.hotLoading) {
        this.loadHotTopics(false);
      }
      if (this.currentUser !== null && this.currentUser.unreadPrivateMessages > 0) {
        this.loadPrivateMessages(true);
      }
    });
    this.scheduleWarmupStep(6000, sessSeq, () => {
      if (this.currentUser !== null) {
        this.refreshDirectChatUnread();
      }
      DiscourseClient.fetchSiteEmojis();
    });
  }

  private cloneCurrentUser(src: CurrentUserProfile): CurrentUserProfile {
    const copy: CurrentUserProfile = new CurrentUserProfile();
    copy.id = src.id;
    copy.username = src.username;
    copy.name = src.name;
    copy.avatarTemplate = src.avatarTemplate;
    copy.trustLevel = src.trustLevel;
    copy.title = src.title;
    copy.flairUrl = src.flairUrl;
    copy.primaryGroupName = src.primaryGroupName;
    copy.admin = src.admin;
    copy.moderator = src.moderator;
    copy.canInviteToForum = src.canInviteToForum;
    copy.unreadNotifications = src.unreadNotifications;
    copy.unreadHighPriorityNotifications = src.unreadHighPriorityNotifications;
    copy.allUnreadNotificationsCount = src.allUnreadNotificationsCount;
    copy.unreadPrivateMessages = src.unreadPrivateMessages;
    return copy;
  }

  private refreshDirectChatUnread(): void {
    if (this.currentUser === null) {
      return;
    }
    const sessSeq: number = this.accountSessionSeq;
    const uid: number = this.currentUser.id;
    this.lastChatUnreadPollMs = Date.now();
    DiscourseClient.fetchDirectChatUnread(uid).then((unread: boolean) => {
      if (sessSeq === this.accountSessionSeq && this.currentUser !== null && this.currentUser.id === uid) {
        this.chatUnread = unread;
      }
    });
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

  private reconcileUnreadFromNotifications(items: NotificationItem[]): void {
    if (this.currentUser === null) {
      return;
    }
    const prevEffective: number = this.currentUser.effectiveUnreadCount;
    const notifUnread: number = DiscourseClient.resolveAuthoritativeUnreadCount(items, prevEffective, 60);
    let unreadPmNotifs: number = 0;
    for (let i = 0; i < items.length; i++) {
      const it: NotificationItem = items[i];
      if (!it.read && (it.notificationType === 6 || it.notificationType === 7 || it.notificationType === 16)) {
        unreadPmNotifs += 1;
      }
    }
    const inboxUnreadPm: number = this.countUnreadPmTopicsInInbox();
    let resolvedPmUnread: number = this.currentUser.unreadPrivateMessages;
    if (inboxUnreadPm >= 0) {
      resolvedPmUnread = Math.max(unreadPmNotifs, inboxUnreadPm);
    } else if (unreadPmNotifs > 0) {
      resolvedPmUnread = unreadPmNotifs;
    } else if (notifUnread === 0 && items.length > 0 && this.currentUser.unreadPrivateMessages === 0) {
      resolvedPmUnread = 0;
    }
    const totalEffective: number = Math.max(notifUnread, resolvedPmUnread);
    if (
      notifUnread !== this.currentUser.unreadNotifications ||
      this.currentUser.unreadHighPriorityNotifications !== 0 ||
      totalEffective !== this.currentUser.allUnreadNotificationsCount ||
      resolvedPmUnread !== this.currentUser.unreadPrivateMessages
    ) {
      const nextUser: CurrentUserProfile = this.cloneCurrentUser(this.currentUser);
      nextUser.unreadNotifications = notifUnread;
      nextUser.unreadHighPriorityNotifications = 0;
      nextUser.allUnreadNotificationsCount = totalEffective;
      nextUser.unreadPrivateMessages = resolvedPmUnread;
      this.currentUser = nextUser;
    }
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
        const isPmNotif: boolean = item.notificationType === 6 || item.notificationType === 7;
        const matchByFloor: boolean = confirmedFloor > 0 &&
          DiscourseClient.isNotificationAutoReadableByFloor(item) &&
          confirmedFloor >= item.postNumber;
        if ((markAllPmForTopic && isPmNotif) || matchByFloor) {
          DiscourseClient.acknowledgeLocalNotificationRead(item.id);
          DiscourseClient.markNotificationRead(item.id);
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

  private refreshUnreadNotificationsQuietly(): void {
    if (this.currentUser === null) {
      return;
    }
    const sessSeq: number = this.accountSessionSeq;
    this.lastNotifPollMs = Date.now();
    DiscourseClient.fetchNotificationsPage('', true).then((res: ApiResult<NotificationPageResult>) => {
      if (sessSeq !== this.accountSessionSeq || this.currentUser === null) {
        return;
      }
      if (res.ok && res.data !== null) {
        const overlaid: NotificationItem[] = DiscourseClient.overlayNotificationReadStates(
          res.data.items,
          this.localReadFloors
        );
        this.mergeQuietNotificationsPageZero(overlaid, res.data.nextPageUrl);
        this.reconcileUnreadFromNotifications(overlaid);
      }
    });
  }

  private triggerUpdateNoticeAutoHide(): void {
    if (this.updateNoticeTimerId >= 0) {
      clearTimeout(this.updateNoticeTimerId);
    }
    this.showUpdateNotice = true;
    this.updateNoticeTimerId = setTimeout(() => {
      this.showUpdateNotice = false;
      this.updateNoticeTimerId = -1;
    }, 15000);
  }

  private async triggerUpdateCheck(openDialog: boolean): Promise<void> {
    if (openDialog) {
      this.updateDialogIsBeta = false;
      this.showUpdateDialog = true;
      this.showUpdateNotice = false;
    }
    if (this.updateChecking) {
      return;
    }
    this.updateChecking = true;
    const info: UpdateCheckInfo = await AppUpdateManager.checkForUpdates(openDialog);
    this.updateChecking = false;
    if (!this.updateDialogIsBeta) {
      this.updateInfo = info;
    }
    this.hasAppUpdate = AppUpdateManager.hasAvailableUpdate();
    if (!openDialog && info.shouldAutoPrompt) {
      this.triggerUpdateNoticeAutoHide();
    }
  }

  private async triggerBetaUpdateCheck(): Promise<void> {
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

  private async loadUserBadges(username: string): Promise<void> {
    const sessSeq: number = this.accountSessionSeq;
    const res: ApiResult<GrantedBadgeItem[]> = await DiscourseClient.fetchUserBadges(username);
    if (
      sessSeq === this.accountSessionSeq &&
      this.currentUser !== null &&
      this.currentUser.username === username &&
      res.ok &&
      res.data !== null
    ) {
      this.userBadges = res.data;
    }
  }

  private onIncomingDeepLinkChanged(): void {
    const uri: string = this.pendingDeepLink.trim();
    if (uri.length === 0) {
      return;
    }
    this.pendingDeepLink = '';
    if (QrLoginCodec.isQrLoginUri(uri)) {
      this.qrInputText = uri;
      this.showQrSheet = true;
      this.redeemQrText(uri);
      return;
    }
    if (QrLoginCodec.isBrowserOAuthRedirectUri(uri)) {
      this.handleBrowserOAuthRedirectUri(uri, false);
      return;
    }
    let candidateUrl: string = uri;
    const lower: string = uri.toLowerCase();
    if (lower.startsWith('lindo://linux.do/')) {
      candidateUrl = 'https://linux.do/' + uri.slice('lindo://linux.do/'.length);
    } else if (lower.startsWith('lindo://')) {
      candidateUrl = 'https://linux.do/' + uri.slice('lindo://'.length).replace(/^\/+/, '');
    }
    const route: LinuxDoInternalRoute | null = LinuxDoSiteRules.parseInternalRoute(candidateUrl);
    if (route !== null) {
      this.showWelcome = false;
      this.handleInternalRoute(route);
    }
  }

  private async loadCategories(): Promise<void> {
    this.categoriesLoading = true;
    const res: ApiResult<CategoryMeta[]> = await DiscourseClient.fetchCategories();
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
      this.webModalMode !== 'none' ||
      this.feedLoading ||
      this.feedRefreshing ||
      this.feedChallenge ||
      (!allowEmpty && this.topics.length === 0) ||
      (this.feedSort !== 'latest' && this.feedSort !== 'new' && this.feedSort !== 'unread') ||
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
    this.pendingFeedSnapshot = evaluatePendingFeedPoll(
      this.pendingFeedSnapshot,
      this.topics,
      freshMapped,
      Date.now(),
      allowEmptyNow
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
    this.lastFeedSyncedAtMs = Date.now();
    if (decision.resetPageToZero) {
      this.feedPage = 1;
      this.feedHasMore = nextHasMore;
    }
    this.lastPendingInstantApplyAtMs = Date.now();
    this.homeScrollToTopSignal += 1;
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
      !this.showComposer &&
      this.inspectUsername.length === 0 &&
      this.webModalMode === 'none' &&
      !this.showQrSheet &&
      !this.showAccountSwitcher &&
      !this.showGuestGuide &&
      !this.showAppIconPage &&
      this.lightboxImages.length === 0 &&
      this.pendingExternalAssessment === null &&
      (this.isWideSplitLayout() || this.activeTopicId <= 0);
  }

  private async fetchTopicFeedWithTimeout(
    sort: FeedSortKey,
    period: TopPeriodKey,
    catId: number,
    catSlug: string,
    page: number,
    tag: string,
    username: string
  ): Promise<ApiResult<FeedPageResult>> {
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
      return await Promise.race([
        DiscourseClient.fetchTopicFeed(sort, period, catId, catSlug, page, tag, username, false),
        timeoutPromise
      ]);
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
      if (!isManualRefresh) {
        this.refreshUpToDateNotice = false;
        if (this.refreshUpToDateTimerId >= 0) {
          clearTimeout(this.refreshUpToDateTimerId);
          this.refreshUpToDateTimerId = -1;
        }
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
    this.feedLoading = true;
    const targetPage: number = reset ? 0 : this.feedPage;
    const catId: number = this.selectedCategory !== null ? this.selectedCategory.id : 0;
    const catSlug: string = this.selectedCategory !== null ? this.selectedCategory.slug : '';

    const res: ApiResult<FeedPageResult> = await this.fetchTopicFeedWithTimeout(
      this.feedSort,
      this.topPeriod,
      catId,
      catSlug,
      targetPage,
      this.selectedTag,
      this.currentUser !== null ? this.currentUser.username : ''
    );

    if (reqSeq !== this.feedRequestSeq || sessSeq !== this.accountSessionSeq) {
      return;
    }

    this.feedLoading = false;
    this.feedRefreshing = false;
    this.feedInitialized = true;
    this.rateLimitUntilMs = DiscourseClient.getServerRateLimitUntilMs();

    if (res.ok && res.data !== null) {
      this.lastFeedSyncedAtMs = Date.now();
      const incoming: TopicSummary[] = this.applyLocalReadFloorsToList(res.data.topics);
      if (reset) {
        this.topics = incoming;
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

  private closeOpenTopicTab(tid: number): void {
    this.openTopics = removeOpenTopicTab(this.openTopics, tid);
    if (this.activeTopicId === tid) {
      if (this.openTopics.length > 0) {
        this.openTopic(this.openTopics[this.openTopics.length - 1].id, 0);
      } else {
        this.clearActiveTopicReader();
        this.readerClosedByUser = true;
      }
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
    fromAutoOpen: boolean = false
  ): Promise<void> {
    if (topicId <= 0) {
      return;
    }
    DiagnosticLogger.recordBreadcrumb('Reader', 'openTopic#' + topicId.toString() + ' floor=' + targetFloor.toString());
    if (!fromAutoOpen) {
      this.mobileShowingDetail = true;
      if (this.isWideSplitLayout() && this.activeTab !== 'home') {
        this.activeTab = 'home';
      }
    }
    // 站内跳楼快速路径（对齐 Android LinDoApp.kt:3606）：当前话题已加载且目标楼层已在列表中，直接定位无需清屏重拉
    if (!forceReload && topicId === this.activeTopicId && this.activeTopicDetail !== null && !this.topicLoading && targetFloor > 0) {
      for (let i = 0; i < this.activeTopicDetail.posts.length; i++) {
        if (this.activeTopicDetail.posts[i].postNumber === targetFloor) {
          this.activeResumedFromHistory = false;
          this.activeResumedFloor = 0;
          this.dispatchTopicScrollRequest(targetFloor, false, focusPostFooter);
          return;
        }
      }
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
    const savedTabScroll: OpenTopicScrollState | null = this.keepOpenTopics
      ? getOpenTopicScrollState(this.openTopics, topicId)
      : null;
    const openTabFloor: number = cachedTab !== null ? cachedTab.lastViewedFloor : 0;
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

    const shouldTrackVisit: boolean = !fromAutoOpen;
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
    return copy;
  }

  private async loadNotifications(reset: boolean = true): Promise<void> {
    if (this.currentUser === null) {
      return;
    }
    const sessSeq: number = this.accountSessionSeq;
    if (reset) {
      const reqSeq: number = ++this.notifRequestSeq;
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
        this.notificationsNextUrl = res.data.nextPageUrl;
        this.notificationsHasMore = res.data.nextPageUrl.length > 0;
        this.reconcileUnreadFromNotifications(overlaid);
      } else {
        this.notificationsError = res.errorMessage;
      }
      return;
    }
    if (this.notificationsLoading || this.notificationsLoadingMore || !this.notificationsHasMore || this.notificationsNextUrl.length === 0) {
      return;
    }
    const reqSeq: number = ++this.notifRequestSeq;
    this.notificationsLoadingMore = true;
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
      this.showToast('触发站点安全确认，请下拉刷新并完成验证');
    } else if (res.errorMessage.length > 0) {
      this.showToast(res.errorMessage);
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
    await DiscourseClient.markNotificationRead(item.id);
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
      this.showToast('已全部标为已读');
    } else if (res.challengeRequired) {
      this.openWebModal('verify', LinDoCopy.WEB_MODAL_VERIFY_TITLE, 'https://linux.do/');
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
      this.pmError = '';
    }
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
    } else if (res.challengeRequired) {
      if (!reset) {
        this.showToast('触发站点安全确认，请下拉刷新并完成验证');
      } else {
        this.openWebModal('verify', LinDoCopy.WEB_MODAL_VERIFY_TITLE, 'https://linux.do/');
      }
    } else {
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

  private openWebModal(mode: WebModalMode, title: string, url: string, compactSheet: boolean = false): void {
    this.webModalMode = mode;
    this.webModalTitle = title;
    this.webModalUrl = url;
    this.webModalCompactSheet = mode === 'browse' && (compactSheet || LinuxDoSiteRules.isCompactBrowseWebUrl(url));
  }

  private async startWebLoginFlow(title: string = LinDoCopy.WEB_MODAL_LOGIN_TITLE): Promise<void> {
    if (this.currentUser !== null) {
      await this.persistCurrentUserAccount(this.currentUser);
      const backup: string = ArkWebApiBridge.shared().getAuthCookiePair();
      this.pendingAddAccountBackupCookies = backup;
      await SessionStore.savePendingAddAccountBackupCookies(backup);
      await ArkWebApiBridge.shared().runUnderAccountSwitchGate(async () => {
        await ArkWebApiBridge.shared().clearAuthCookiesOnlyForAddAccount();
        await ArkWebApiBridge.shared().clearSubdomainCookies();
      });
    } else {
      this.pendingAddAccountBackupCookies = '';
      await SessionStore.clearPendingAddAccountBackupCookies();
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
        uri: req.authUrl
      };
      ctx.startAbility(want).catch((err: BusinessError) => {
        DiagnosticLogger.warn('AUTH', 'BrowserOAuth', 'startAbility failed: ' + err.message);
        SessionStore.clearPendingBrowserOAuth();
        this.showToast('无法拉起系统浏览器，请改用应用内网页登录');
      });
    } catch (err) {
      DiagnosticLogger.warn('AUTH', 'BrowserOAuth', 'generateBrowserOAuthRequest failed: ' + JSON.stringify(err));
      await SessionStore.clearPendingBrowserOAuth();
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
      await SessionStore.clearPendingBrowserOAuth();
      this.showToast('浏览器授权已超时，请重新发起');
      return;
    }
    const payload: BrowserOAuthPayload | null = await QrLoginCodec.decryptBrowserOAuthRedirect(
      rawUri,
      pending.privateKeyPem,
      pending.nonce
    );
    if (payload === null || payload.otp.trim().length === 0) {
      await SessionStore.clearPendingBrowserOAuth();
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
      // 严禁把 DiscourseClient HTTP 请求包入 runUnderAccountSwitchGate，避免自死锁
      res = await DiscourseClient.exchangeUserApiKeyOtp(payload.otp, payload.apiKey, '');
    } finally {
      this.browserOAuthRedeeming = false;
    }
    if (res.ok && res.data !== null) {
      this.pendingBrowserOAuthUriAfterVerify = '';
      await SessionStore.clearPendingBrowserOAuth();
      await SessionStore.clearPendingAddAccountBackupCookies();
      this.pendingAddAccountBackupCookies = '';
      ArkWebApiBridge.shared().notifyLoginSucceeded();
      await ArkWebApiBridge.shared().runUnderAccountSwitchGate(async () => {
        await ArkWebApiBridge.shared().clearSubdomainCookies();
      });
      this.resetAccountScopedState(false);
      this.savedAccounts = await SessionStore.loadSavedAccounts();
      this.restoreOrClearFloorsForUsername(res.data.username);
      this.currentUser = res.data;
      this.showWelcome = false;
      this.showGuestGuide = false;
      this.showAccountSwitcher = false;
      this.feedLoading = true;
      this.feedInitialized = false;
      SessionStore.saveLastUsername(res.data.username);
      SessionStore.setActiveReadHistoryOwner(res.data.username);
      this.syncLocalMetrics();
      await this.persistCurrentUserAccount(res.data);
      this.showToast('已登录 @' + res.data.username);
      await this.refreshSessionAndInitialData();
    } else if (res.challengeRequired) {
      if (!isAutoRetry) {
        this.pendingBrowserOAuthUriAfterVerify = rawUri;
        this.showToast('需要完成站点安全确认后继续授权');
        this.openWebModal('verify', LinDoCopy.WEB_MODAL_VERIFY_TITLE, 'https://linux.do/');
      } else {
        this.pendingBrowserOAuthUriAfterVerify = '';
        await SessionStore.clearPendingBrowserOAuth();
        this.showToast('安全确认后仍受限，请改用应用内网页登录');
      }
    } else {
      this.pendingBrowserOAuthUriAfterVerify = '';
      await SessionStore.clearPendingBrowserOAuth();
      this.showToast(res.errorMessage.length > 0 ? res.errorMessage : '浏览器授权失败，请重试');
    }
  }

  private handleCloseWebModal(): void {
    const wasLogin: boolean = this.webModalMode === 'login';
    const wasVerify: boolean = this.webModalMode === 'verify';
    const wasChat: boolean = this.webModalIsChat;
    this.webModalMode = 'none';
    this.webModalCompactSheet = false;
    this.webModalIsChat = false;
    if (wasVerify && this.pendingBrowserOAuthUriAfterVerify.length > 0) {
      this.pendingBrowserOAuthUriAfterVerify = '';
      SessionStore.clearPendingBrowserOAuth();
    }
    if (wasLogin && this.pendingAddAccountBackupCookies.length > 0 && !ArkWebApiBridge.shared().hasAuthCookie()) {
      const backup: string = this.pendingAddAccountBackupCookies;
      this.pendingAddAccountBackupCookies = '';
      SessionStore.clearPendingAddAccountBackupCookies();
      ArkWebApiBridge.shared().runUnderAccountSwitchGate(async () => {
        await ArkWebApiBridge.shared().applyAccountCookies(backup);
      });
    } else if (wasLogin) {
      this.pendingAddAccountBackupCookies = '';
      SessionStore.clearPendingAddAccountBackupCookies();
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
      const want: Want = {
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

  private async handleInternalRoute(route: LinuxDoInternalRoute): Promise<void> {
    if (route.kind === 'topic') {
      if (route.topicId > 0) {
        this.openTopic(route.topicId, route.postNumber);
      }
      return;
    }
    if (route.kind === 'post') {
      if (route.postId <= 0) {
        return;
      }
      const res: ApiResult<PostItem> = await DiscourseClient.fetchPostById(route.postId);
      if (res.ok && res.data !== null && res.data.topicId > 0) {
        this.openTopic(res.data.topicId, res.data.postNumber > 0 ? res.data.postNumber : 1);
      } else if (res.challengeRequired) {
        this.openWebModal('verify', LinDoCopy.WEB_MODAL_VERIFY_TITLE, 'https://linux.do/');
      } else {
        this.openWebModal('browse', '站内帖子', 'https://linux.do/p/' + route.postId.toString());
      }
      return;
    }
    if (route.kind === 'user') {
      if (route.username.trim().length > 0) {
        this.inspectUsername = route.username.trim();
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
    }
  }

  private openExternalUrlSafely(rawUrl: string, anchorText: string = ''): void {
    const clean: string = rawUrl.trim();
    if (clean.length === 0) {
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
      this.openSystemBrowserDirect(assessment.normalizedUrl);
      return;
    }
    this.pendingExternalAssessment = assessment;
  }

  private openChatChannel(channelId: number, messageId: number): void {
    let chatUrl: string = 'https://linux.do/chat';
    if (channelId > 0) {
      chatUrl = 'https://linux.do/chat/c/-/' + channelId.toString();
      if (messageId > 0) {
        chatUrl += '/' + messageId.toString();
      }
    }
    this.webModalIsChat = true;
    this.openWebModal('browse', 'LINUX DO 聊天', chatUrl);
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

  private openQrLoginModal(): void {
    this.qrStatusMsg = '';
    this.qrNeedsVerify = false;
    this.qrOverlayMode = this.currentUser !== null ? 'generate' : 'scan';
    this.showQrSheet = true;
    if (this.currentUser !== null && this.qrGeneratedUri.length === 0) {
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
    this.accountSessionSeq += 1;
    this.feedRequestSeq += 1;
    this.topicRequestSeq += 1;
    this.pmRequestSeq += 1;
    this.hotRequestSeq += 1;
    this.notifRequestSeq += 1;
    this.currentUser = null;
    this.showGlobalSearch = false;
    this.searchSessionMounted = false;
    this.searchPausedForTopic = false;
    this.inspectUsername = '';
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
    this.notificationsLoading = false;
    this.notificationsLoadingMore = false;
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
    this.chatUnread = false;
    this.lastNotifPollMs = 0;
    this.lastChatUnreadPollMs = 0;
    this.qrGeneratedUri = '';
    this.pendingQrRawAfterVerify = '';
    this.qrAutoRetriedAfterVerify = false;
    this.pendingBrowserOAuthUriAfterVerify = '';
    this.pendingWebLoginFloorSync = false;
    this.localReadFloors.clear();
    clearPendingTopicTimings();
    DiscourseClient.clearAccountScopedCaches();
    SessionStore.clearCachedCategories();
    if (this.selectedCategory !== null && this.selectedCategory.readRestricted) {
      this.selectedCategory = null;
      this.selectedParentCategory = null;
    }
    if (isLogout) {
      SessionStore.setActiveReadHistoryOwner('');
      TopicLastViewedFloorStore.clear(true);
      if (this.feedSort === 'new' || this.feedSort === 'unread' || this.feedSort === 'follow') {
        this.feedSort = 'latest';
      }
    }
  }

  private async handlePassiveSessionExpired(): Promise<void> {
    if (this.currentUser === null) {
      return;
    }
    const expiredUsername: string = this.currentUser.username;
    await SessionStore.markSavedAccountNeedsLogin(expiredUsername, true);
    this.savedAccounts = await SessionStore.loadSavedAccounts();
    await ArkWebApiBridge.shared().runUnderAccountSwitchGate(async () => {
      await ArkWebApiBridge.shared().clearSubdomainCookies();
      await ArkWebApiBridge.shared().clearAllSessionData();
    });
    this.resetAccountScopedState(true);
    this.feedLoading = true;
    this.feedInitialized = false;
    this.syncLocalMetrics();
    this.showToast('登录状态已过期，请重新登录');
    this.loadCategories();
    await this.loadFeed(true, false);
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
      });
      this.resetAccountScopedState(false);
      this.savedAccounts = await SessionStore.loadSavedAccounts();
      // 按新账号恢复或清空阅读楼层记忆，避免把上一个账号的楼层写入新账号
      this.restoreOrClearFloorsForUsername(res.data.username);
      this.currentUser = res.data;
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
      this.loadUserBadges(res.data.username);
      this.showToast('已登录 @' + res.data.username);
      this.loadCategories();
      await this.loadFeed(true, false);
      this.loadHotTopics(true);
      this.loadNotifications(true);
      this.refreshDirectChatUnread();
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

  private async switchToSavedAccount(acc: SavedAccountEntry): Promise<void> {
    if (acc.needsLogin || acc.cookies.trim().length === 0) {
      this.reloginSavedAccount(acc);
      return;
    }
    if (this.currentUser !== null) {
      await this.persistCurrentUserAccount(this.currentUser);
    }
    const ok: boolean = await ArkWebApiBridge.shared().runUnderAccountSwitchGate<boolean>(async () => {
      await ArkWebApiBridge.shared().clearSubdomainCookies();
      return await ArkWebApiBridge.shared().applyAccountCookies(acc.cookies);
    });
    if (!ok) {
      this.showToast('恢复账号凭证失败，请重新登录');
      this.reloginSavedAccount(acc);
      return;
    }
    this.showAccountSwitcher = false;
    this.showGuestGuide = false;
    this.showWelcome = false;
    this.resetAccountScopedState(false);
    SessionStore.setActiveReadHistoryOwner(acc.username);
    TopicLastViewedFloorStore.restore(acc.lastViewedFloors);
    SessionStore.saveLastViewedFloors(acc.lastViewedFloors);
    this.feedLoading = true;
    this.feedInitialized = false;
    this.showToast('正在切换至 @' + acc.username);
    await this.refreshSessionAndInitialData();
  }

  private async handleLogout(): Promise<void> {
    await ArkWebApiBridge.shared().runUnderAccountSwitchGate(async () => {
      await ArkWebApiBridge.shared().clearSubdomainCookies();
      await ArkWebApiBridge.shared().clearAllSessionData();
    });
    this.resetAccountScopedState(true);
    this.feedLoading = true;
    this.feedInitialized = false;
    this.syncLocalMetrics();
    this.showToast('已退出登录');
    this.loadCategories();
    await this.loadFeed(true, false);
  }

  private async removeSavedAccount(username: string): Promise<void> {
    await SessionStore.removeSavedAccount(username);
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
    });
    // B-2: 保留楼层记忆至 refreshSessionAndInitialData 查明登录用户名后再按账号精准恢复或清空
    this.resetAccountScopedState(false);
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
        palette: this.palette,
        fontScale: this.currentFontScale(),
        topAvoidVp: this.topAvoidVp,
        bottomClearanceVp: 96 + this.bottomAvoidVp,
        isLoggedIn: this.currentUser !== null,
        currentUser: this.currentUser,
        sortKey: this.feedSort,
        topPeriod: this.topPeriod,
        categories: this.categories,
        selectedCategory: this.selectedCategory,
        selectedParentCategory: this.selectedParentCategory,
        selectedTag: this.selectedTag,
        showHomeMotto: this.showHomeMotto,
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
        notificationUnreadCount: this.currentUser !== null ? this.currentUser.effectiveUnreadCount : 0,
        refreshUpToDateNotice: this.refreshUpToDateNotice,
        pendingNewCount: this.pendingNewCount,
        rateLimitUntilMs: this.rateLimitUntilMs,
        scrollToTopSignal: this.homeScrollToTopSignal,
        onSelectOpenTopic: (entry: OpenTopicTabEntry) => {
          this.openTopic(entry.id, 0);
        },
        onCloseOpenTopic: (tid: number) => {
          this.closeOpenTopicTab(tid);
        },
        onToggleReaderPaneCollapse: () => {
          const next: boolean = !this.readerCollapsed;
          this.readerCollapsed = next;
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
          this.loadFeed(true, false, true);
        },
        onSelectPeriod: (period: TopPeriodKey) => {
          const changed: boolean = period !== this.topPeriod;
          this.topPeriod = period;
          this.loadFeed(true, false, changed);
        },
        onSelectCategory: (cat: CategoryMeta | null, parent: CategoryMeta | null) => {
          if (cat !== null && cat.readRestricted && this.currentUser === null) {
            this.promptGuestLogin('登录后浏览受限版块');
            return;
          }
          const prevCatId: number = this.selectedCategory !== null ? this.selectedCategory.id : 0;
          const nextCatId: number = cat !== null ? cat.id : 0;
          const changed: boolean = prevCatId !== nextCatId || this.selectedTag.length > 0 ||
            (cat !== null && this.feedSort === 'follow');
          this.selectedCategory = cat;
          this.selectedParentCategory = parent;
          this.selectedTag = '';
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
          this.globalSearchQuery = '';
          this.searchPausedForTopic = false;
          this.searchSessionMounted = true;
          this.showGlobalSearch = true;
        },
        onOpenMessages: () => {
          this.messagesSubTab = 'notifications';
          this.activeTab = 'messages';
          if (this.currentUser !== null) {
            this.loadNotifications(true);
            if (!this.pmInitialized || (this.pmBox === 'inbox' && this.currentUser.unreadPrivateMessages > 0)) {
              this.loadPrivateMessages(true);
            }
            this.refreshDirectChatUnread();
          }
        },
        onOpenProfile: () => {
          this.activeTab = 'profile';
        },
        onRequireLogin: () => {
          this.promptGuestLogin('登录后查看个人关注与未读消息');
        },
        onInspectUser: (uname: string) => {
          this.inspectUsername = uname;
        }
      })
        .visibility(this.activeTab === 'home' ? Visibility.Visible : Visibility.None)

      if (this.activeTab === 'discover') {
        DiscoverTabView({
          palette: this.palette,
          fontScale: this.currentFontScale(),
          topAvoidVp: this.topAvoidVp,
          bottomClearanceVp: 96 + this.bottomAvoidVp,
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
          scrollToTopSignal: this.discoverScrollToTopSignal,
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
          onOpenPortal: (portal: EcosystemPortal) => {
            if (portal.requiresAuth && this.currentUser === null) {
              this.promptGuestLogin('登录后访问 ' + portal.title);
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
      } else if (this.activeTab === 'messages') {
        MessagesTabView({
          palette: this.palette,
          fontScale: this.currentFontScale(),
          topAvoidVp: this.topAvoidVp,
          bottomClearanceVp: 96 + this.bottomAvoidVp,
          isLoggedIn: this.currentUser !== null,
          currentUsername: this.currentUser !== null ? this.currentUser.username : '',
          isWideSplit: this.isWideSplitLayout(),
          selectedTopicId: this.isWideSplitLayout() ? this.activeTopicId : 0,
          chatUnread: this.chatUnread,
          globalUnreadCount: this.currentUser !== null ? this.currentUser.effectiveUnreadCount : 0,
          unreadPmCount: this.currentUser !== null ? this.currentUser.unreadPrivateMessages : 0,
          selectedSubTab: this.messagesSubTab,
          selectedFilter: this.messagesFilter,
          enableAnimations: this.enableAnimations,
          notifications: this.notifications,
          notificationsLoading: this.notificationsLoading,
          notificationsInitialized: this.notificationsInitialized,
          notificationsLoadingMore: this.notificationsLoadingMore,
          notificationsHasMore: this.notificationsHasMore,
          notificationsError: this.notificationsError,
          pmTopics: this.pmTopics,
          pmBox: this.pmBox,
          pmLoading: this.pmLoading,
          pmInitialized: this.pmInitialized,
          pmHasMore: this.pmHasMore,
          pmError: this.pmError,
          onRequireLogin: () => {
            this.promptGuestLogin('登录后查看通知、私信与聊天');
          },
          onSelectSubTab: (tab: MessagesViewTabKey) => {
            if (tab !== 'chat') {
              this.messagesSubTab = tab;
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
          onInspectUser: (uname: string) => {
            this.inspectUsername = uname;
          },
          onOpenChatWeb: () => {
            this.openChatChannel(0, 0);
          },
          onSubOverlayChanged: (active: boolean) => {
            this.messagesSubOverlayActive = active;
          }
        })
      } else if (this.activeTab === 'profile') {
        ProfileTabView({
          palette: this.palette,
          fontScale: this.currentFontScale(),
          fontScaleIndex: this.fontScaleIndex,
          appearanceMode: this.appearanceMode,
          themeKey: this.themeKey,
          isCompactFeed: this.isCompactFeed,
          wideSplitEnabled: this.wideSplitEnabled,
          enableAnimations: this.enableAnimations,
          showHomeMotto: this.showHomeMotto,
          autoOpenFirstTopic: this.autoOpenFirstTopic,
          keepOpenTopics: this.keepOpenTopics,
          rememberReadingFloor: this.rememberReadingFloor,
          navOrderCsv: this.navOrderCsv,
          discoverSectionOrderCsv: this.discoverSectionOrderCsv,
          appIconArtwork: this.appIconArtwork,
          appIconBg: this.appIconBg,
          echRoutingMode: this.echRoutingMode,
          echActiveRouteLabel: this.echActiveRouteLabel,
          isWideSplit: this.isWideSplitLayout(),
          windowSupportsWide: this.windowSupportsWideLayout(),
          windowWidthVp: this.windowWidthVp,
          hasUpdate: this.hasAppUpdate,
          latestVersion: this.updateInfo !== null && !this.updateDialogIsBeta ? this.updateInfo.latestVersion : '',
          betaChecking: this.betaUpdateChecking,
          topAvoidVp: this.topAvoidVp,
          bottomClearanceVp: 96 + this.bottomAvoidVp,
          currentUser: this.currentUser,
          savedAccounts: this.savedAccounts,
          userBadges: this.userBadges,
          historyCount: this.historyCount,
          draftCount: this.draftCount,
          openBadgesSignal: this.openBadgesSignal,
          onConsumeOpenBadgesSignal: () => {
            this.openBadgesSignal = 0;
          },
          onWebLogin: () => {
            this.startWebLoginFlow(LinDoCopy.WEB_MODAL_LOGIN_TITLE);
          },
          onBrowserAuthLogin: () => {
            this.startBrowserOAuthFlow();
          },
          onReloginAccount: (acc: SavedAccountEntry) => {
            this.reloginSavedAccount(acc);
          },
          onEchRoutingModeChange: (mode: string) => {
            this.handleEchRoutingModeChange(mode);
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
              this.inspectUsername = this.currentUser.username;
            }
          },
          onInspectUser: (uname: string) => {
            this.inspectUsername = uname;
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
          onOpenPortalUrl: (url: string, title: string) => {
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
          onToggleAnimations: (val: boolean) => {
            this.enableAnimations = val;
            SessionStore.saveEnableAnimations(val);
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
          onSwitchAccount: (acc: SavedAccountEntry) => {
            this.switchToSavedAccount(acc);
          },
          onRemoveSavedAccount: (uname: string) => {
            this.removeSavedAccount(uname);
          },
          onCheckUpdate: () => {
            this.triggerUpdateCheck(true);
          },
          onCheckBetaUpdate: () => {
            this.triggerBetaUpdateCheck();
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
    .gesture(
      GestureGroup(
        GestureMode.Parallel,
        TapGesture({ count: 2 })
          .onAction(() => {
            this.draggingSplitter = false;
            this.splitFraction = DEFAULT_MOBILE_SPLIT_FRACTION;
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

  @Builder
  private buildRootFloatingNavigation() {
    FloatingBottomNav({
      activeTab: this.activeTab,
      palette: this.palette,
      unreadCount: this.currentUser !== null ? this.currentUser.effectiveUnreadCount : 0,
      chatUnread: this.chatUnread,
      hasUpdate: this.hasAppUpdate,
      navOrder: this.parsedNavOrder,
      appIconArtwork: this.appIconArtwork,
      isWideSplit: this.isWideSplitLayout(),
      trailingActionsWidthVp: this.effectiveDockTrailingWidthVp(),
      bottomAvoidVp: this.bottomAvoidVp,
      enableAnimations: this.enableAnimations,
      onSelectTab: (tab: MainTabKey) => {
        if (tab !== this.activeTab) {
          this.profileSubOverlayActive = false;
          this.messagesSubOverlayActive = false;
          if (!this.isWideSplitLayout()) {
            this.mobileShowingDetail = false;
          }
        }
        this.activeTab = tab;
        if (tab === 'messages' && this.currentUser !== null) {
          if (this.messagesSubTab === 'notifications' || !this.notificationsInitialized) {
            this.loadNotifications(true);
          }
          if (
            this.messagesSubTab === 'pm' ||
            !this.pmInitialized ||
            (this.pmBox === 'inbox' && this.currentUser.unreadPrivateMessages > 0)
          ) {
            this.loadPrivateMessages(true);
          }
          this.refreshDirectChatUnread();
        }
        if (tab === 'discover') {
          if (this.categories.length === 0) {
            this.loadCategories();
          }
          if (!this.hotInitialized && !this.hotLoading) {
            this.loadHotTopics();
          }
        }
      },
      onRetapActiveTab: (tab: MainTabKey) => {
        if (tab === 'home') {
          if (!this.isWideSplitLayout() && this.mobileShowingDetail && this.activeTopicId > 0) {
            this.searchPausedForTopic = false;
            this.clearActiveTopicReader();
            this.readerClosedByUser = true;
            this.syncLocalMetrics();
            return;
          }
          if (this.isWideSplitLayout() && this.feedCollapsed) {
            this.feedCollapsed = false;
            return;
          }
          if (this.pendingNewCount > 0 && this.isPendingSnapshotFresh()) {
            this.applyPendingNewTopics();
            return;
          }
          this.homeScrollToTopSignal += 1;
        } else if (tab === 'discover') {
          this.discoverScrollToTopSignal += 1;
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
      palette: this.palette,
      fontScale: this.currentFontScale(),
      topAvoidVp: this.topAvoidVp,
      bottomAvoidVp: this.bottomAvoidVp,
      showBackButton: showBack,
      isWideSplit: this.isWideSplitLayout(),
      feedCollapsed: this.feedCollapsed,
      keepOpenTopics: this.keepOpenTopics,
      openTopics: this.openTopics,
      enableAnimations: this.enableAnimations,
      isLoggedIn: this.currentUser !== null,
      isStaffUser: this.isStaffUserNow(),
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
      onOpenTopicStateChanged: (tid: number, scrollIndex: number, scrollOffset: number, filterMode: string) => {
        if (this.keepOpenTopics) {
          saveOpenTopicState(this.openTopics, tid, scrollIndex, scrollOffset, filterMode);
        }
      },
      onReadingFloorChanged: (tid: number, floor: number) => {
        const tab: OpenTopicTabEntry | null = this.keepOpenTopics ? findOpenTopicTab(this.openTopics, tid) : null;
        if (tab !== null) {
          tab.lastViewedFloor = floor;
        }
      },
      onBack: () => {
        this.clearActiveTopicReader();
        this.readerClosedByUser = true;
        this.syncLocalMetrics();
        if (this.searchPausedForTopic) {
          this.showGlobalSearch = true;
          this.searchPausedForTopic = false;
        }
      },
      onToggleFeedPaneCollapse: () => {
        const next: boolean = !this.feedCollapsed;
        this.feedCollapsed = next;
        if (next) {
          this.readerCollapsed = false;
        }
      },
      onSelectOpenTopic: (entry: OpenTopicTabEntry) => {
        this.openTopic(entry.id, 0);
      },
      onCloseTopic: (tid: number) => {
        this.closeOpenTopicTab(tid);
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
        if (compactSheet === true || LinuxDoSiteRules.isCompactBrowseWebUrl(url)) {
          const spec: ForumSpecialEmbedSpec | null = LinuxDoSiteRules.classifyForumSpecialEmbed(url, false, title);
          this.openWebModal('browse', title.length > 0 ? title : (spec !== null ? spec.title : '社区微应用'), url, true);
          return;
        }
        const route: LinuxDoInternalRoute | null = LinuxDoSiteRules.parseInternalRoute(url);
        if (route !== null) {
          if (title === '网页浏览') {
            this.handleInternalRoute(route);
          } else {
            this.openWebModal('browse', title, url);
          }
        } else {
          this.openExternalUrlSafely(url, title);
        }
      },
      onOpenInternalRoute: (route: LinuxDoInternalRoute) => {
        this.handleInternalRoute(route);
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
        this.inspectUsername = uname;
      },
      onOpenTopicFloor: (tid: number, floor: number) => {
        this.openTopic(tid, floor);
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
          topAvoidVp: this.topAvoidVp,
          bottomAvoidVp: this.bottomAvoidVp,
          savedAccountCount: this.savedAccounts.length,
          showHomeMotto: this.showHomeMotto,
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
          onBrowseGuest: () => {
            SessionStore.saveGuestEntered(true);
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
                  maxWidth: this.isWideSplitLayout() && this.activeTab === 'home' && this.readerCollapsed ? 860 : 10000
                })
                .height('100%')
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
                  this.buildTopicDetailView(!this.isWideSplitLayout())
                }
                .width('100%')
                .constraintSize({
                  maxWidth: (this.isWideSplitLayout() && this.feedCollapsed) || (!this.isWideSplitLayout() && this.windowSupportsWideLayout())
                    ? 860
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
                  this.showUpdateNotice = false;
                  this.showUpdateDialog = true;
                },
                onDismiss: () => {
                  if (this.updateInfo !== null && this.updateInfo.tagName.trim().length > 0) {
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
          }
        }
        .width('100%')
        .height('100%')
        .padding({ left: this.leftAvoidVp, right: this.rightAvoidVp })
        .backgroundColor(this.palette.cardSurface)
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
            onClose: () => {
              this.showGlobalSearch = false;
              this.searchPausedForTopic = false;
              this.searchSessionMounted = false;
            },
            onOpenTopicFloor: (tid: number, pnum: number) => {
              this.showGlobalSearch = false;
              if (this.isWideSplitLayout()) {
                this.searchPausedForTopic = false;
                this.searchSessionMounted = false;
              } else {
                this.searchPausedForTopic = true;
              }
              this.openTopic(tid, pnum);
            },
            onInspectUser: (uname: string) => {
              this.inspectUsername = uname;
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
              this.searchSessionMounted = false;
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
            onClose: () => {
              this.inspectUsername = '';
            },
            onOpenTopicFloor: (tid: number, pnum: number) => {
              this.inspectUsername = '';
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
              this.inspectUsername = '';
              this.openComposerForPm(targetUsername);
            },
            onRequireLogin: () => {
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
              this.openWebModal('verify', LinDoCopy.WEB_MODAL_VERIFY_TITLE, 'https://linux.do/');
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

      // 全屏内嵌 ArkWeb 模态层（置于 QrLoginSheet / 引导抽屉之上以承载就地安全确认）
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
            loopHintVisible: this.loopHintVisible,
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
            onVerifyPassed: () => {
              this.webModalMode = 'none';
              this.webModalCompactSheet = false;
              this.webModalIsChat = false;
              this.feedChallenge = false;
              this.topicChallenge = false;
              this.hotChallenge = false;
              this.qrNeedsVerify = false;
              DiscourseClient.prepareForManualRecovery();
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
              }
              if (this.searchSessionMounted && this.showGlobalSearch) {
                this.searchVerifyRetrySignal += 1;
              }
              if (this.activeTopicId > 0) {
                this.openTopic(this.activeTopicId, this.highlightedPostNumber, true);
              }
              if (!this.showWelcome) {
                if (this.currentUser === null && ArkWebApiBridge.shared().hasAuthCookie()) {
                  this.refreshSessionAndInitialData();
                } else {
                  this.loadCategories();
                  this.loadFeed(true, false);
                }
                if (this.activeTab === 'discover') {
                  this.loadHotTopics(true);
                }
              }
            },
            onResetEnv: () => {
              this.showToast('已重置浏览器安全环境');
            },
            onOpenExternalGuide: (guideUrl: string) => {
              this.openSystemBrowserDirect(guideUrl);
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
            onDownload: (url: string) => {
              this.showUpdateDialog = false;
              this.openSystemBrowserDirect(url);
            },
            onSkipRelease: (tagName: string) => {
              if (tagName.trim().length > 0) {
                SessionStore.saveLastPromptedRelease(tagName.trim());
              }
              this.showUpdateNotice = false;
              this.showUpdateDialog = false;
              this.showToast('已跳过此版本更新提醒');
            },
            onClose: () => {
              this.showUpdateDialog = false;
            }
          })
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
            onOpenOnce: (targetUrl: string) => {
              this.pendingExternalAssessment = null;
              this.openSystemBrowserDirect(targetUrl);
            },
            onTrustAndOpen: (host: string, targetUrl: string) => {
              SessionStore.addTrustedExternalHost(host);
              this.pendingExternalAssessment = null;
              this.openSystemBrowserDirect(targetUrl);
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

      // 顶部轻提示条
      if (this.toastBanner.length > 0) {
        Row() {
          Text(this.toastBanner)
            .fontSize(13)
            .fontColor(this.palette.onAccent)
            .backgroundColor(this.palette.accent)
            .borderRadius(18)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
            .shadow({ radius: 12, color: '#33000000', offsetX: 0, offsetY: 4 })
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ top: this.topAvoidVp + 12, left: 20, right: 20 })
        .hitTestBehavior(HitTestMode.None)
        .transition(this.toastDropTransition())
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.canvas)
  }
}
