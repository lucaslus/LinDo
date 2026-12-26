// @contract
// Owned state:    profile/settings/connect UI state
// Inputs/Events:  SessionStore, DiscourseClient, EchGatewayBridge
// Forbidden:      mutating sessionGen outside AccountSession flow
// Log tag:        [harmony.profile]
// Targeted test:  node scripts/test-harmony-static-gates.mjs

import { ControlMaterial } from '../core/theme/ImmersiveGlass';
import { TopicTitleText } from '../components/TopicTitleText';
import { inputMethod } from '@kit.IMEKit';
import { UniversalBadgeEngine } from '../core/badge/UniversalBadgeEngine';
import { LinDoCopy } from '../core/copy/LinDoCopy';
import { DiagnosticLogger } from '../core/diagnostics/DiagnosticLogger';
import {
  BookmarkRowItem,
  CurrentUserProfile,
  FollowFeedRow,
  formatRelativeTime,
  GrantedBadgeItem,
  stripHtmlToPlainText,
  TopicSummary,
  TopicUser,
  UserActivityRow
} from '../core/model/LinuxDoModels';
import { ApiResult, BookmarkPageResult, DiscourseClient, FeedPageResult, UserSummaryStats } from '../core/network/DiscourseClient';
import { EchGatewayBridge } from '../core/network/EchGatewayBridge';
import { EchImageCache } from '../core/network/EchImageCache';
import { BookmarkTagHistoryStore } from '../core/site/BookmarkTagStore';
import {
  LocalDraftEntry,
  ReadHistoryEntry,
  SavedAccountEntry,
  SessionStore
} from '../core/storage/SessionStore';
import {
  AppearanceMode,
  BRAND_THEMES,
  BrandThemeKey,
  ColorSchemePreset,
  colorSchemePresetLabel,
  normalizeColorSchemePreset,
  BrandThemeSpec,
  DEFAULT_LIGHT_PALETTE,
  FONT_SCALE_LABELS,
  FONT_SCALE_PRESETS,
  LinDoPalette,
  withHexAlpha
} from '../core/theme/LinDoPalette';
import {
  APP_STORAGE_KEYBOARD_HEIGHT_VP,
  BackNavigationBridge,
  HARMONY_LIST_CACHED_COUNT,
  HARMONY_LIST_FLING_SPEED_LIMIT,
  HARMONY_LIST_FRICTION
} from '../ui/layout/LayoutMetrics';
import {
  BookmarkEditorDialog,
  BookmarkEditorTarget,
  BookmarkParsedMetaBadges
} from '../ui/BookmarkEditorDialog';
import {
  CustomizationSetting,
  DEFAULT_DISCOVER_SECTION_ORDER,
  DEFAULT_NAV_ORDER,
  DiscoverSectionKey,
  NavigationItemKey,
  parseDiscoverSectionOrder,
  parseNavOrder,
  serializeDiscoverSectionOrder,
  serializeNavOrder
} from '../ui/CommunityCustomization';
import { DebugDiagnosticsSheet } from '../ui/DebugDiagnosticsSheet';
import { DraftsSheet } from '../ui/DraftsSheet';
import { APP_ICON_ARTWORKS, AppIconArtworkKey, AppIconBgKey, LinDoIconArtworkView, LinDoLauncherIconTile } from '../ui/LinDoAppIcon';
import {
  LinearPulseLoadingFooter,
  LinDoEmptyState,
  LinDoLoadingIndicator,
  LinDoStatusNotice
} from '../ui/LinDoMascot';
import { LindoAboutPage } from '../ui/LindoAboutPage';
import {
  ExpandableSettingRow,
  SettingsActionRow,
  SettingsAppearanceChoices,
  SettingsChoiceItem,
  SettingsChoices,
  SettingsFontSlider,
  SettingsGroupEntryRow,
  SettingsGroupHeader,
  SettingsThemeChoices,
  SettingsToggleRow
} from '../ui/SettingsControls';
import { LinDoIcon } from '../components/LinDoIcon';
import {
  BadgeDetailBottomSheet,
  PostGrantedBadgeIcon,
  SmartAvatar,
  UniversalBadgeChip,
  UserTitleTag
} from '../ui/components/SmartAvatarAndBadges';

@Component
struct ProfileShortcutTile {
  @Prop icon: string = '';
  @Prop label: string = '';
  @Prop stacked: boolean = true;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  onClickTile: () => void = () => {};
  @State private pressed: boolean = false;

  build() {
    Flex({
      direction: this.stacked ? FlexDirection.Column : FlexDirection.Row,
      justifyContent: FlexAlign.Center, alignItems: ItemAlign.Center
    }) {
      LinDoIcon({ name: this.icon, sizeVp: 18, color: this.palette.inkPrimary })
      Text(this.label)
        .margin({ top: this.stacked ? 2 : 0, left: this.stacked ? 0 : 6 })
        .minFontSize(10)
        .maxFontSize(this.stacked ? 12 : 12.8)
        .fontSize(this.stacked ? 12 : 12.8)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette.inkSecondary)
        .maxLines(1)
    }
    .layoutWeight(1)
    .height(48)
    .padding({ top: 4, bottom: 4 })
    .borderRadius(10)
    .backgroundColor(this.pressed ? this.palette.cardSurface : Color.Transparent)
    .onTouch((ev: TouchEvent) => {
      if (ev.type === TouchType.Down) {
        this.pressed = true;
      } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
        this.pressed = false;
      }
    })
    .onClick(() => {
      this.onClickTile();
    })
  }
}

@Component
struct ProfileSubSheetHeader {
  @Prop title: string = '';
  @Prop rightLabel: string = '';
  @Prop backId: string = 'profile_subsheet_back';
  @Prop topAvoidVp: number = 0;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  onBack: () => void = () => {};
  onRightClick: () => void = () => {};

  build() {
    Column() {
      Row({ space: 8 }) {
        Stack({ alignContent: Alignment.Center }) {
          LinDoIcon({ name: 'ArrowLeft', sizeVp: 20, color: this.palette.inkPrimary })
        }
        .id(this.backId)
        .width(42)
        .height(42)
        .accessibilityText('返回')
        .onClick(() => {
          this.onBack();
        })

        Text(this.title)
          .layoutWeight(1)
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.inkPrimary)
          .maxLines(1)

        if (this.rightLabel.length > 0) {
          Text(this.rightLabel)
            .fontSize(13)
            .fontWeight(600)
            .fontColor(this.palette.accent)
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .borderRadius(12)
            .backgroundColor(withHexAlpha(this.palette.accent, '16'))
            .onClick(() => {
              this.onRightClick();
            })
        }
      }
      .width('100%')
      .height(52 + this.topAvoidVp)
      .padding({ left: 8, right: 16, top: this.topAvoidVp })
      .backgroundColor(this.palette.cardSurface)
      .alignItems(VerticalAlign.Center)

      Divider().color(this.palette.hairline).strokeWidth(0.5)
    }
    .width('100%')
  }
}

type ProfileSubSheet =
  'none' | 'bookmarks' | 'history' | 'drafts' | 'activity' | 'badges' | 'follow' | 'connect' | 'about' | 'diagnostics';
type BadgeWallMode = 'earned' | 'all';
type ActivityFilterTabKey = '1,4,5' | '4' | '5' | '1' | 'pending';
type FollowSubTabKey = 'feed' | 'following' | 'followers';

class ConnectProgressBarItem {
  key: string;
  label: string;
  current: number;
  target: number;
  unit: string;

  constructor(key: string, label: string, current: number, target: number, unit: string = '') {
    this.key = key;
    this.label = label;
    this.current = current;
    this.target = target;
    this.unit = unit;
  }

  isMet(): boolean {
    return this.target > 0 && this.current >= this.target;
  }

  ratio(): number {
    if (this.target <= 0) {
      return 0;
    }
    return Math.max(0, Math.min(1, this.current / this.target));
  }
}

class ConnectStatTileItem {
  key: string;
  label: string;
  valueText: string;

  constructor(key: string, label: string, valueText: string) {
    this.key = key;
    this.label = label;
    this.valueText = valueText;
  }
}

class ActivityTabOption {
  filter: ActivityFilterTabKey;
  label: string;

  constructor(filter: ActivityFilterTabKey, label: string) {
    this.filter = filter;
    this.label = label;
  }
}

class BadgeTierOption {
  tierId: number;
  label: string;

  constructor(tierId: number, label: string) {
    this.tierId = tierId;
    this.label = label;
  }
}

class FollowTabOption {
  key: FollowSubTabKey;
  label: string;

  constructor(key: FollowSubTabKey, label: string) {
    this.key = key;
    this.label = label;
  }
}

const ACTIVITY_TABS: ActivityTabOption[] = [
  new ActivityTabOption('1,4,5', '全部'),
  new ActivityTabOption('4', '话题'),
  new ActivityTabOption('5', '回复'),
  new ActivityTabOption('1', '赞过'),
  new ActivityTabOption('pending', '待审')
];

const FOLLOW_TABS: FollowTabOption[] = [
  new FollowTabOption('feed', '关注动态'),
  new FollowTabOption('following', '正在关注'),
  new FollowTabOption('followers', '关注者')
];

const BADGE_TIERS: BadgeTierOption[] = [
  new BadgeTierOption(0, '全部'),
  new BadgeTierOption(1, '金'),
  new BadgeTierOption(2, '银'),
  new BadgeTierOption(3, '铜')
];

/**
 * 1:1 复刻 Android `我的` 与设置页：
 * - 单一连续 `cardSurface` 表面 + 组间全宽发丝线 + 组内 `50vp` 缩进分隔线（取消 8vp 灰底条）；
 * - 52vp `SmartAvatar` + `18fp Bold` 昵称 + `Lv.N` + `@username` + `UserTitleTag`；
 * - 14vp 圆角 `subtleSurface` 5 个入口（我的帖子 / 收藏 / 历史[含搜索] / 草稿[DraftsSheet] / 活动[4 筛选]）；
 * - 徽章横滚条 + 社区徽章墙（已获 / 全站 + 搜索 + 金银铜筛选）；
 * - 严格对齐 4 分组（社区与账号 / 外观 / 阅读 / 通用）与独立红色退出行。
 */
@Component
export struct ProfileTabView {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop fontScale: number = 1.0;
  @Prop fontScaleIndex: number = 2;
  @Prop appearanceMode: AppearanceMode = 'system';
  @Prop themeKey: BrandThemeKey = 'WARM_ORANGE';
  @Prop colorSchemePreset: ColorSchemePreset = 'lindo_default';
  @Prop browseOnGuestStartup: boolean = false;
  @Prop isCompactFeed: boolean = true;
  @Prop wideSplitEnabled: boolean = true;
  @Prop enableAnimations: boolean = true;
  @Prop heavyEffectsEnabled: boolean = false;
  @Prop showHomeMotto: boolean = false;
  @Prop autoOpenFirstTopic: boolean = false;
  @Prop keepOpenTopics: boolean = false;
  @Prop rememberReadingFloor: boolean = true;
  @Prop flatPostStreamLayout: boolean = false;
  @Prop expandFloorRepliesByDefault: boolean = false;
  @Prop quickSilentBookmark: boolean = false;
  @Prop showPostSignatures: boolean = true;
  @Prop playAnimatedSignatures: boolean = true;
  @Prop pendingFeedNewTopicsOnly: boolean = false;
  @Prop lockPhonePortrait: boolean = false;
  @Prop @Watch('onNavOrderCsvChanged') navOrderCsv: string = 'HOME,DISCOVER,PUBLISH,MESSAGES,PROFILE';
  @Prop @Watch('onDiscoverOrderCsvChanged') discoverSectionOrderCsv: string = 'HOT_TOPICS,CATEGORIES,TAGS,ECOSYSTEM';
  @Prop appIconArtwork: AppIconArtworkKey = 'lin_auto';
  @Prop appIconBg: AppIconBgKey = 'system';
  @Prop isWideSplit: boolean = false;
  @Prop isTabActive: boolean = true;
  @Prop windowSupportsWide: boolean = false;
  @Prop windowWidthVp: number = 390;
  @Prop hasUpdate: boolean = false;
  @Prop previewChannel: boolean = false;
  @Prop latestVersion: string = '';
  @Prop betaChecking: boolean = false;
  @Prop echRoutingMode: string = 'ech_force_direct';
  @Prop echActiveRouteLabel: string = '';
  @Prop networkTestRunning: boolean = false;
  @Prop networkTestResult: string = '';

  @Prop topAvoidVp: number = 0;
  @Prop bottomClearanceVp: number = 96;
  @Prop @Watch('onCurrentUserChanged') currentUser: CurrentUserProfile | null = null;
  @Prop savedAccounts: SavedAccountEntry[] = [];
  @Prop userBadges: GrantedBadgeItem[] = [];
  @Prop historyCount: number = 0;
  @Prop draftCount: number = 0;
  @Prop @Watch('onExternalBadgeSignal') openBadgesSignal: number = 0;
  @Prop openFeatureTarget: string = '';
  @Prop @Watch('onFeatureSignalChanged') openFeatureSeq: number = 0;

  onConsumeOpenBadgesSignal: () => void = () => {};
  onWebLogin: () => void = () => {};
  onOpenQrLogin: () => void = () => {};
  onOpenAccountSwitcher: () => void = () => {};
  onLogout: () => void = () => {};
  onInspectSelf: () => void = () => {};
  onInspectUser: (username: string) => void = () => {};
  onUpdateUserTitle: (nextTitle: string) => void = () => {};
  onOpenConnect: () => void = () => {};
  onOpenPortalUrl: (url: string, title: string) => void = () => {};
  onMessageAuthor: () => void = () => {};
  onOpenTopicFloor: (topicId: number, postNumber: number) => void = () => {};
  onOpenDraftInComposer: (draft: LocalDraftEntry) => void = () => {};
  onDraftsOrHistoryChanged: () => void = () => {};
  onSelectAppearance: (mode: AppearanceMode) => void = () => {};
  onSelectTheme: (key: BrandThemeKey) => void = () => {};
  onSelectColorSchemePreset: (preset: ColorSchemePreset) => void = () => {};
  onSetBrowseOnGuestStartup: (browse: boolean) => void = () => {};
  onSelectFontScaleIndex: (idx: number) => void = () => {};
  onToggleCompactFeed: (val: boolean) => void = () => {};
  onToggleWideSplit: (val: boolean) => void = () => {};
  onToggleLightweight: (val: boolean) => void = () => {};
  onToggleAnimations: (val: boolean) => void = () => {};
  onEchRoutingModeChange: (mode: string) => void = () => {};
  onTestConnection: () => void = () => {};
  onClearNetworkMemory: () => void = () => {};
  onToggleShowHomeMotto: (val: boolean) => void = () => {};
  onToggleAutoOpenFirstTopic: (val: boolean) => void = () => {};
  onToggleKeepOpenTopics: (val: boolean) => void = () => {};
  onToggleRememberReadingFloor: (val: boolean) => void = () => {};
  onToggleFlatPostStreamLayout: (val: boolean) => void = () => {};
  onToggleExpandFloorRepliesByDefault: (val: boolean) => void = () => {};
  onToggleQuickSilentBookmark: (val: boolean) => void = () => {};
  onToggleShowPostSignatures: (val: boolean) => void = () => {};
  onTogglePlayAnimatedSignatures: (val: boolean) => void = () => {};
  onTogglePendingFeedNewTopicsOnly: (val: boolean) => void = () => {};
  onToggleLockPhonePortrait: (val: boolean) => void = () => {};
  onUpdateNavOrderCsv: (csv: string) => void = () => {};
  onUpdateDiscoverSectionOrderCsv: (csv: string) => void = () => {};
  onOpenAppIconPicker: () => void = () => {};
  onCheckUpdate: () => void = () => {};
  onCheckBetaUpdate: () => void = () => {};
  onToggleDarkQuick: () => void = () => {};
  onTriggerVerify: () => void = () => {};
  onToast: (msg: string) => void = () => {};
  onSubOverlayChanged: (active: boolean) => void = () => {};

  // 二级子页与弹窗
  @State @Watch('notifySubOverlayState') private activeSheet: ProfileSubSheet = 'none';
  @State @Watch('notifySubOverlayState') private activeSettingsGroup: string = '';
  @State private parsedNavOrder: NavigationItemKey[] = DEFAULT_NAV_ORDER;
  @State private parsedDiscoverOrder: DiscoverSectionKey[] = DEFAULT_DISCOVER_SECTION_ORDER;
  @StorageProp(APP_STORAGE_KEYBOARD_HEIGHT_VP) private keyboardHeightVp: number = 0;
  @State @Watch('notifySubOverlayState') private showLogoutConfirm: boolean = false;
  @State @Watch('notifySubOverlayState') private showExportConfirm: boolean = false;
  @State @Watch('notifySubOverlayState') private showClearCacheConfirm: boolean = false;
  @State @Watch('notifySubOverlayState') private showClearHistoryConfirm: boolean = false;
  @State @Watch('notifySubOverlayState') private showFeedbackDialog: boolean = false;
  @State @Watch('notifySubOverlayState') private showBetaConfirm: boolean = false;
  @State private appIconRowPressed: boolean = false;
  @State private logoutRowPressed: boolean = false;
  @State private exportingData: boolean = false;
  @State private removingBookmarkId: number = 0;
  @State @Watch('notifySubOverlayState') private editingBookmarkRow: BookmarkRowItem | null = null;

  // 子页数据源
  @State private bookmarks: BookmarkRowItem[] = [];
  @State private bookmarksPage: number = 0;
  @State private bookmarksHasMore: boolean = false;
  @State private bookmarksLoading: boolean = false;
  @State private bookmarksLoadingMore: boolean = false;
  @State private bookmarksLoadMoreError: boolean = false;
  @State private bookmarksError: string = '';

  @State private readHistory: ReadHistoryEntry[] = [];
  @State private historyQuery: string = '';
  @State private historyPage: number = 0;
  @State private historyHasMore: boolean = false;
  @State private historyLoadingMore: boolean = false;
  @State private historyLoadError: string = '';
  @State private historyNeedsVerification: boolean = false;
  @State private drafts: LocalDraftEntry[] = [];

  @State private myTopicsOnly: boolean = false;
  @State private activityRows: UserActivityRow[] = [];
  @State private activityFilter: ActivityFilterTabKey = '1,4,5';
  @State private activityLoading: boolean = false;
  @State private activityLoadingMore: boolean = false;
  @State private activityLoadMoreError: boolean = false;
  @State private activityHasMore: boolean = false;
  @State private activityError: string = '';

  // 社区徽章墙状态
  @State private badgeMode: BadgeWallMode = 'earned';
  @State private badgeQuery: string = '';
  @State private badgeTierFilter: number = 0;
  @State private badgeAllowTitleOnly: boolean = false;
  @State private allCommunityBadges: GrantedBadgeItem[] = [];
  @State private allBadgesLoading: boolean = false;
  @State @Watch('notifySubOverlayState') private selectedBadgeDetail: GrantedBadgeItem | null = null;
  @State private badgeTitleBusy: boolean = false;

  // 关注网络子页状态
  @State private followSubTab: FollowSubTabKey = 'feed';
  @State private followLoading: boolean = false;
  @State private followError: string = '';
  @State private followFeedRows: FollowFeedRow[] = [];
  @State private followingUsers: TopicUser[] = [];
  @State private followerUsers: TopicUser[] = [];

  // Connect 升级与积分成长子页状态 (LD-127)
  @State private connectStats: UserSummaryStats | null = null;
  @State private connectLoading: boolean = false;
  @State private connectError: string = '';
  @State private connectNeedsVerification: boolean = false;

  private backInterceptorId: number = 0;
  private mainScroller: Scroller = new Scroller();
  private disposed: boolean = false;
  private bookmarksReqSeq: number = 0;
  private historyReqSeq: number = 0;
  private activityReqSeq: number = 0;
  private followReqSeq: number = 0;
  private connectReqSeq: number = 0;
  private lastUserKey: string = '';

  aboutToAppear(): void {
    this.disposed = false;
    this.parsedNavOrder = parseNavOrder(this.navOrderCsv);
    this.parsedDiscoverOrder = parseDiscoverSectionOrder(this.discoverSectionOrderCsv);
    this.lastUserKey = this.currentUser !== null ? this.currentUser.username : '';
    this.backInterceptorId = BackNavigationBridge.register((): boolean => this.handleProfileBackPress(), 10);
    if (this.openBadgesSignal > 0) {
      this.activeSheet = 'badges';
      this.onConsumeOpenBadgesSignal();
    }
    if (this.openFeatureSeq > 0) {
      this.applyOpenFeatureTarget();
    }
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.bookmarksReqSeq += 1;
    this.historyReqSeq += 1;
    this.activityReqSeq += 1;
    this.followReqSeq += 1;
    this.connectReqSeq += 1;
    if (this.backInterceptorId > 0) {
      BackNavigationBridge.unregister(this.backInterceptorId);
      this.backInterceptorId = 0;
    }
    this.onSubOverlayChanged(false);
  }

  private notifySubOverlayState(): void {
    const active: boolean = this.activeSheet !== 'none' ||
      this.activeSettingsGroup.length > 0 ||
      this.selectedBadgeDetail !== null ||
      this.editingBookmarkRow !== null ||
      this.showLogoutConfirm ||
      this.showExportConfirm ||
      this.showClearCacheConfirm ||
      this.showClearHistoryConfirm ||
      this.showFeedbackDialog ||
      this.showBetaConfirm;
    this.onSubOverlayChanged(active);
  }

  private handleProfileBackPress(): boolean {
    if (!this.isTabActive) {
      return false;
    }
    if (this.editingBookmarkRow !== null) {
      this.editingBookmarkRow = null;
      return true;
    }
    if (this.showLogoutConfirm) {
      this.showLogoutConfirm = false;
      return true;
    }
    if (this.showExportConfirm) {
      this.showExportConfirm = false;
      return true;
    }
    if (this.showClearCacheConfirm) {
      this.showClearCacheConfirm = false;
      return true;
    }
    if (this.showClearHistoryConfirm) {
      this.showClearHistoryConfirm = false;
      return true;
    }
    if (this.showFeedbackDialog) {
      this.showFeedbackDialog = false;
      return true;
    }
    if (this.showBetaConfirm) {
      this.showBetaConfirm = false;
      return true;
    }
    if (this.selectedBadgeDetail !== null) {
      this.selectedBadgeDetail = null;
      return true;
    }
    if (this.activeSheet !== 'none') {
      this.dismissKeyboard();
      this.activeSheet = 'none';
      return true;
    }
    if (this.activeSettingsGroup.length > 0) {
      this.dismissKeyboard();
      this.activeSettingsGroup = '';
      return true;
    }
    return false;
  }

  private onNavOrderCsvChanged(): void {
    this.parsedNavOrder = parseNavOrder(this.navOrderCsv);
  }

  private onDiscoverOrderCsvChanged(): void {
    this.parsedDiscoverOrder = parseDiscoverSectionOrder(this.discoverSectionOrderCsv);
  }

  private onCurrentUserChanged(): void {
    const nextKey: string = this.currentUser !== null ? this.currentUser.username : '';
    if (nextKey === this.lastUserKey) {
      return;
    }
    this.lastUserKey = nextKey;
    this.bookmarksReqSeq += 1;
    this.historyReqSeq += 1;
    this.activityReqSeq += 1;
    this.followReqSeq += 1;
    this.connectReqSeq += 1;
    this.bookmarks = [];
    this.bookmarksPage = 0;
    this.bookmarksHasMore = false;
    this.bookmarksLoading = false;
    this.bookmarksLoadingMore = false;
    this.bookmarksLoadMoreError = false;
    this.bookmarksError = '';
    this.activityRows = [];
    this.activityLoading = false;
    this.activityLoadingMore = false;
    this.activityLoadMoreError = false;
    this.activityHasMore = false;
    this.activityError = '';
    this.followFeedRows = [];
    this.followingUsers = [];
    this.followerUsers = [];
    this.followLoading = false;
    this.followError = '';
    this.connectReqSeq += 1;
    this.connectStats = null;
    this.connectLoading = false;
    this.connectError = '';
    this.connectNeedsVerification = false;
    this.historyLoadingMore = false;
    this.selectedBadgeDetail = null;
    this.removingBookmarkId = 0;
    this.editingBookmarkRow = null;
    if (this.activeSheet === 'drafts') {
      this.drafts = SessionStore.loadDrafts(nextKey);
    } else if (this.activeSheet === 'history') {
      this.openHistorySheet();
    } else if (this.activeSheet === 'connect' && nextKey.length > 0) {
      this.loadConnectSummary();
    } else if (
      nextKey.length === 0 &&
      (this.activeSheet === 'bookmarks' || this.activeSheet === 'activity' || this.activeSheet === 'follow')
    ) {
      this.activeSheet = 'none';
    }
  }

  private dismissKeyboard(): void {
    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch (_err) {
      // ignore
    }
    try {
      inputMethod.getController().stopInputSession().catch(() => {
        // ignore
      });
    } catch (_err) {
      // ignore
    }
  }

  private onExternalBadgeSignal(): void {
    if (this.openBadgesSignal > 0) {
      this.activeSheet = 'badges';
      this.onConsumeOpenBadgesSignal();
    }
  }

  private onFeatureSignalChanged(): void {
    if (this.openFeatureSeq > 0) {
      this.applyOpenFeatureTarget();
    }
  }

  private applyOpenFeatureTarget(): void {
    const target: string = this.openFeatureTarget.trim();
    if (target === 'root') {
      this.activeSheet = 'none';
      this.activeSettingsGroup = '';
      this.dismissKeyboard();
      try {
        this.mainScroller.scrollEdge(Edge.Top);
      } catch (_err) {
        // A newly mounted profile is already at its root.
      }
      return;
    }
    if (target === 'diagnostics') {
      this.activeSheet = 'diagnostics';
      return;
    }
    if (target === 'beta') {
      this.activeSheet = 'none';
      if (this.previewChannel) {
        this.onCheckUpdate();
        return;
      }
      if (!this.betaChecking) {
        this.showBetaConfirm = true;
      }
      return;
    }
    if (target === 'network') {
      this.activeSheet = 'none';
      this.activeSettingsGroup = 'network';
      return;
    }
    if (target === 'appearance') {
      this.activeSheet = 'none';
      this.activeSettingsGroup = 'appearance';
    }
  }

  private openBookmarksSheet(): void {
    if (this.currentUser === null) {
      this.onWebLogin();
      return;
    }
    this.activeSheet = 'bookmarks';
    this.loadBookmarks();
  }

  private async loadBookmarks(reset: boolean = true): Promise<void> {
    if (this.currentUser === null) {
      return;
    }
    if (!reset && (this.bookmarksLoading || this.bookmarksLoadingMore || !this.bookmarksHasMore)) {
      return;
    }
    const seq: number = ++this.bookmarksReqSeq;
    const owner: string = this.currentUser.username;
    const targetPage: number = reset ? 0 : this.bookmarksPage + 1;
    if (reset) {
      this.bookmarksLoading = true;
      this.bookmarksLoadingMore = false;
      this.bookmarksLoadMoreError = false;
      this.bookmarksError = '';
      this.bookmarksPage = 0;
      this.bookmarksHasMore = false;
    } else {
      this.bookmarksLoadingMore = true;
      this.bookmarksLoadMoreError = false;
    }
    const res: ApiResult<BookmarkPageResult> = await DiscourseClient.fetchUserBookmarksPage(owner, targetPage);
    if (this.disposed || seq !== this.bookmarksReqSeq || this.currentUser === null || this.currentUser.username !== owner) {
      return;
    }
    this.bookmarksLoading = false;
    this.bookmarksLoadingMore = false;
    if (res.ok && res.data !== null) {
      const incoming: BookmarkRowItem[] = res.data.items;
      BookmarkTagHistoryStore.ingestBookmarkNames(owner, incoming.map((b: BookmarkRowItem) => b.name));
      if (reset) {
        this.bookmarks = incoming;
        this.bookmarksPage = 0;
        this.bookmarksHasMore = res.data.hasMore;
      } else {
        const merged: BookmarkRowItem[] = this.bookmarks.slice();
        const seen: Set<number> = new Set<number>();
        for (let i = 0; i < merged.length; i++) {
          seen.add(merged[i].id);
        }
        let added: number = 0;
        for (let i = 0; i < incoming.length; i++) {
          if (!seen.has(incoming[i].id)) {
            merged.push(incoming[i]);
            added += 1;
          }
        }
        this.bookmarks = merged;
        this.bookmarksPage = targetPage;
        this.bookmarksHasMore = res.data.hasMore && added > 0;
      }
    } else if (reset) {
      this.bookmarksError = res.errorMessage.length > 0 ? res.errorMessage : '无法加载收藏列表';
    } else {
      this.bookmarksLoadMoreError = true;
    }
  }

  private mergeReadTopics(base: ReadHistoryEntry[], remoteTopics: TopicSummary[]): ReadHistoryEntry[] {
    const merged: ReadHistoryEntry[] = base.slice();
    const seen: Set<number> = new Set<number>();
    for (let i = 0; i < merged.length; i++) {
      seen.add(merged[i].topicId);
    }
    for (let i = 0; i < remoteTopics.length; i++) {
      const t: TopicSummary = remoteTopics[i];
      if (t.id <= 0 || seen.has(t.id)) {
        continue;
      }
      seen.add(t.id);
      const entry: ReadHistoryEntry = new ReadHistoryEntry();
      entry.topicId = t.id;
      entry.title = t.title;
      entry.categoryName = t.categoryName;
      entry.lastFloor = Math.max(1, t.lastReadPostNumber);
      entry.visitedAtMs = Date.now() - (i + 1) * 60000;
      merged.push(entry);
    }
    return merged;
  }

  private openHistorySheet(): void {
    this.historyReqSeq += 1;
    this.readHistory = SessionStore.loadReadHistory(this.currentUser?.username ?? '');
    this.historyQuery = '';
    this.historyPage = 0;
    this.historyLoadingMore = false;
    this.historyLoadError = '';
    this.historyNeedsVerification = false;
    this.historyHasMore = this.currentUser !== null;
    this.activeSheet = 'history';
    if (this.currentUser !== null) {
      this.loadMoreRemoteHistory(true);
    }
  }

  private async loadMoreRemoteHistory(reset: boolean = false): Promise<void> {
    if (this.currentUser === null || this.historyLoadingMore ||
      (!reset && (!this.historyHasMore || this.readHistory.length === 0))) {
      return;
    }
    if (DiscourseClient.getServerRateLimitUntilMs() > Date.now()) {
      this.historyLoadError = '访问太频繁，请稍后再试';
      this.historyNeedsVerification = false;
      return;
    }
    const seq: number = ++this.historyReqSeq;
    const owner: string = this.currentUser.username;
    const targetPage: number = reset ? 0 : this.historyPage;
    const retrying: boolean = this.historyLoadError.length > 0;
    this.historyLoadingMore = true;
    this.historyLoadError = '';
    this.historyNeedsVerification = false;
    const res: ApiResult<FeedPageResult> = await DiscourseClient.fetchReadTopics(targetPage, retrying);
    if (this.disposed || seq !== this.historyReqSeq || this.currentUser === null || this.currentUser.username !== owner) {
      return;
    }
    this.historyLoadingMore = false;
    if (res.ok && res.data !== null) {
      this.historyPage = res.data.nextPage;
      this.readHistory = this.mergeReadTopics(this.readHistory, res.data.topics);
      this.historyHasMore = res.data.hasMore;
    } else {
      this.historyLoadError = res.errorMessage.length > 0 ? res.errorMessage : '浏览历史加载失败';
      this.historyNeedsVerification = res.challengeRequired;
    }
  }

  private filteredHistory(): ReadHistoryEntry[] {
    const q: string = this.historyQuery.trim().toLowerCase();
    if (q.length === 0) {
      return this.readHistory;
    }
    const rawTokens: string[] = q.split(/\s+/);
    const tokens: string[] = [];
    for (let i = 0; i < rawTokens.length; i++) {
      if (rawTokens[i].length > 0) {
        tokens.push(rawTokens[i]);
      }
    }
    if (tokens.length === 0) {
      return this.readHistory;
    }
    const out: ReadHistoryEntry[] = [];
    for (let i = 0; i < this.readHistory.length; i++) {
      const h: ReadHistoryEntry = this.readHistory[i];
      const hay: string = (h.title + ' ' + h.categoryName).toLowerCase();
      let allMatched: boolean = true;
      for (let t = 0; t < tokens.length; t++) {
        if (!hay.includes(tokens[t])) {
          allMatched = false;
          break;
        }
      }
      if (allMatched) {
        out.push(h);
      }
    }
    return out;
  }

  private openDraftsSheet(): void {
    const owner: string = this.currentUser !== null ? this.currentUser.username : '';
    this.drafts = SessionStore.loadDrafts(owner);
    this.activeSheet = 'drafts';
  }

  private async removeBookmark(bm: BookmarkRowItem): Promise<void> {
    if (bm.id <= 0 || this.removingBookmarkId > 0) {
      return;
    }
    this.removingBookmarkId = bm.id;
    const res: ApiResult<number> = await DiscourseClient.togglePostBookmark(bm.bookmarkableId, bm.id);
    this.removingBookmarkId = 0;
    if (res.ok) {
      this.bookmarks = this.bookmarks.filter((item: BookmarkRowItem) => item.id !== bm.id);
      this.onToast('已取消收藏');
    } else {
      this.onToast(res.errorMessage.length > 0 ? res.errorMessage : '移除书签失败，请稍后重试');
    }
  }

  private clearAllDraftsNow(): void {
    const owner: string = this.currentUser !== null ? this.currentUser.username : '';
    SessionStore.clearDraftsForOwner(owner);
    this.drafts = [];
    this.onDraftsOrHistoryChanged();
    this.onToast('已清空全部本地草稿');
  }

  private earnedBadgesTotalGrants(): number {
    let total: number = 0;
    for (let i = 0; i < this.userBadges.length; i++) {
      total += Math.max(1, this.userBadges[i].earnedCount);
    }
    return total;
  }

  private cleanBadgeDesc(raw: string): string {
    return stripHtmlToPlainText(raw, false).trim();
  }

  private deleteDraftByKey(draftKey: string): void {
    const owner: string = this.currentUser !== null ? this.currentUser.username : '';
    SessionStore.deleteDraft(owner, draftKey);
    this.drafts = SessionStore.loadDrafts(owner);
    this.onDraftsOrHistoryChanged();
  }

  private openActivitySheet(initialFilter: ActivityFilterTabKey = '1,4,5', topicsOnly: boolean = false): void {
    if (this.currentUser === null) {
      this.onWebLogin();
      return;
    }
    this.myTopicsOnly = topicsOnly;
    this.activityFilter = initialFilter;
    this.activeSheet = 'activity';
    this.loadActivity(true);
  }

  private async loadActivity(reset: boolean = true): Promise<void> {
    if (this.currentUser === null) {
      return;
    }
    if (!reset && (this.activityLoadingMore || !this.activityHasMore || this.activityFilter === 'pending')) {
      return;
    }
    const seq: number = ++this.activityReqSeq;
    const owner: string = this.currentUser.username;
    const filterKey: ActivityFilterTabKey = this.activityFilter;
    if (reset) {
      this.activityLoading = true;
      this.activityLoadingMore = false;
      this.activityLoadMoreError = false;
      this.activityError = '';
      this.activityHasMore = false;
    } else {
      this.activityLoadingMore = true;
      this.activityLoadMoreError = false;
    }
    if (filterKey === 'pending') {
      const pRes: ApiResult<UserActivityRow[]> = await DiscourseClient.fetchUserPendingPosts(owner);
      if (this.disposed || seq !== this.activityReqSeq || this.currentUser === null || this.currentUser.username !== owner) {
        return;
      }
      this.activityLoading = false;
      this.activityHasMore = false;
      if (pRes.ok && pRes.data !== null) {
        this.activityRows = pRes.data;
      } else {
        this.activityError = pRes.errorMessage.length > 0 ? pRes.errorMessage : '无法加载待审列表';
      }
      return;
    }
    const offset: number = reset ? 0 : this.activityRows.length;
    const res: ApiResult<UserActivityRow[]> = await DiscourseClient.fetchUserActions(
      owner,
      filterKey,
      offset
    );
    if (this.disposed || seq !== this.activityReqSeq || this.currentUser === null || this.currentUser.username !== owner) {
      return;
    }
    this.activityLoading = false;
    this.activityLoadingMore = false;
    if (res.ok && res.data !== null) {
      this.activityRows = reset ? res.data : this.activityRows.concat(res.data);
      this.activityHasMore = res.data.length >= 20;
    } else if (reset) {
      this.activityError = res.errorMessage.length > 0 ? res.errorMessage : '无法加载个人动态';
    } else {
      this.activityLoadMoreError = true;
    }
  }

  private openFollowSheet(): void {
    if (this.currentUser === null) {
      this.onWebLogin();
      return;
    }
    this.followSubTab = 'feed';
    this.activeSheet = 'follow';
    this.loadFollowTab();
  }

  private async loadFollowTab(): Promise<void> {
    if (this.currentUser === null) {
      return;
    }
    const seq: number = ++this.followReqSeq;
    const owner: string = this.currentUser.username;
    const tabKey: FollowSubTabKey = this.followSubTab;
    this.followLoading = true;
    this.followError = '';
    if (tabKey === 'feed') {
      const res: ApiResult<FollowFeedRow[]> = await DiscourseClient.fetchUserFollowFeed(owner);
      if (this.disposed || seq !== this.followReqSeq || this.currentUser === null || this.currentUser.username !== owner) {
        return;
      }
      this.followLoading = false;
      if (res.ok && res.data !== null) {
        this.followFeedRows = res.data;
      } else {
        this.followError = res.errorMessage.length > 0 ? res.errorMessage : '无法加载关注动态';
      }
      return;
    }
    const kind: 'following' | 'followers' = tabKey === 'following' ? 'following' : 'followers';
    const res: ApiResult<TopicUser[]> = await DiscourseClient.fetchUserFollowUsers(owner, kind);
    if (this.disposed || seq !== this.followReqSeq || this.currentUser === null || this.currentUser.username !== owner) {
      return;
    }
    this.followLoading = false;
    if (res.ok && res.data !== null) {
      if (tabKey === 'following') {
        this.followingUsers = res.data;
      } else {
        this.followerUsers = res.data;
      }
    } else {
      this.followError = res.errorMessage.length > 0 ? res.errorMessage : '无法加载关注列表';
    }
  }

  private async ensureAllBadgesLoaded(): Promise<void> {
    if (this.allCommunityBadges.length > 0 || this.allBadgesLoading) {
      return;
    }
    this.allBadgesLoading = true;
    const res: ApiResult<GrantedBadgeItem[]> = await DiscourseClient.fetchAllCommunityBadges();
    this.allBadgesLoading = false;
    if (res.ok && res.data !== null) {
      this.allCommunityBadges = res.data;
    } else if (res.errorMessage.length > 0) {
      this.onToast(res.errorMessage);
    }
  }

  private visibleBadges(): GrantedBadgeItem[] {
    const baseList: GrantedBadgeItem[] = this.badgeMode === 'all' ? this.allCommunityBadges : this.userBadges;
    const q: string = this.badgeQuery.trim().toLowerCase();
    const out: GrantedBadgeItem[] = [];
    for (let i = 0; i < baseList.length; i++) {
      const b: GrantedBadgeItem = baseList[i];
      if (this.badgeAllowTitleOnly && !b.allowTitle) {
        continue;
      }
      if (this.badgeTierFilter > 0 && b.badgeTypeId !== this.badgeTierFilter) {
        continue;
      }
      if (q.length > 0 && !b.name.toLowerCase().includes(q) && !b.description.toLowerCase().includes(q)) {
        continue;
      }
      out.push(b);
    }
    return out;
  }

  private async handleBadgeTitleMutation(badge: GrantedBadgeItem | null, clear: boolean): Promise<void> {
    if (this.currentUser === null || this.badgeTitleBusy) {
      return;
    }
    const targetBadgeId: number = clear || badge === null ? 0 : badge.userBadgeId;
    if (!clear && targetBadgeId <= 0) {
      this.onToast('暂不支持将此徽章设为头衔');
      return;
    }
    this.badgeTitleBusy = true;
    const res: ApiResult<boolean> = await DiscourseClient.setUserBadgeTitle(this.currentUser.username, targetBadgeId);
    this.badgeTitleBusy = false;
    if (res.ok) {
      const nextTitle: string = clear || badge === null ? '' : badge.name;
      this.onUpdateUserTitle(nextTitle);
      this.selectedBadgeDetail = null;
      this.onToast(clear ? '已取消个人头衔' : ('已将「' + nextTitle + '」设为头衔'));
    } else {
      this.onToast(res.errorMessage.length > 0 ? res.errorMessage : '设置头衔失败');
    }
  }

  private estimateBadgeChipWidthVp(label: string, earnedCount: number = 1): number {
    const effectiveScale: number = Math.max(1.0, this.fontScale);
    let textWidth: number = 0;
    for (let i = 0; i < label.length; i++) {
      const code: number = label.charCodeAt(i);
      textWidth += code > 255 ? 12.2 : 7.0;
    }
    const clampedTextW: number = Math.min(168, textWidth * effectiveScale);
    const countW: number = earnedCount > 1 ? Math.ceil((10 + earnedCount.toString().length * 7.2) * effectiveScale) : 0;
    return Math.ceil(clampedTextW + countW + 44);
  }

  private badgePreviewStrip(): GrantedBadgeItem[] {
    if (this.userBadges.length === 0) {
      return [];
    }
    const effectiveScale: number = Math.max(1.0, this.fontScale);
    const maxWidth: number = Math.max(240, Math.min(this.windowWidthVp, 768) - 32);
    const gap: number = 6;
    const totalLabel: string = '全部 ' + this.userBadges.length.toString() + ' 枚';
    const totalPillW: number = Math.ceil((totalLabel.length * 10.2 * effectiveScale) + 34);
    const picked: GrantedBadgeItem[] = [];
    let row: number = 0;
    let rowW: number = 0;

    for (let i = 0; i < this.userBadges.length; i++) {
      const b: GrantedBadgeItem = this.userBadges[i];
      const chipW: number = Math.min(maxWidth, this.estimateBadgeChipWidthVp(b.name, b.earnedCount));
      if (row === 0) {
        const nextW: number = rowW === 0 ? chipW : rowW + gap + chipW;
        if (rowW === 0 || nextW <= maxWidth) {
          picked.push(b);
          rowW = nextW;
        } else {
          row = 1;
          rowW = 0;
          if (chipW + gap + totalPillW <= maxWidth) {
            picked.push(b);
            rowW = chipW;
          } else {
            break;
          }
        }
      } else {
        const nextW: number = rowW === 0 ? chipW : rowW + gap + chipW;
        if (nextW + gap + totalPillW <= maxWidth) {
          picked.push(b);
          rowW = nextW;
        } else {
          break;
        }
      }
    }
    return picked;
  }

  private currentAppearanceLabel(): string {
    if (this.appearanceMode === 'light') {
      return '浅色';
    }
    if (this.appearanceMode === 'dark') {
      return '深色';
    }
    return '跟随系统';
  }

  private currentThemeLabel(): string {
    for (let i = 0; i < BRAND_THEMES.length; i++) {
      if (BRAND_THEMES[i].key === this.themeKey) {
        return BRAND_THEMES[i].label;
      }
    }
    return '橙';
  }

  private currentThemeSwatchHex(): string {
    for (let i = 0; i < BRAND_THEMES.length; i++) {
      if (BRAND_THEMES[i].key === this.themeKey) {
        return BRAND_THEMES[i].swatchColor;
      }
    }
    return this.palette.brandGold;
  }

  private densityChoiceItems(): SettingsChoiceItem[] {
    return [
      new SettingsChoiceItem('compact', '紧凑'),
      new SettingsChoiceItem('comfortable', '宽松')
    ];
  }

  private inlineProfileActions(): boolean {
    return this.currentUser !== null && Math.min(this.windowWidthVp, 768) - 32 >= 640 * this.fontScale;
  }

  @Builder
  private profileActions(inline: boolean) {
    Row() {
      ProfileShortcutTile({
        icon: 'BookOpen',
        label: '我的帖子',
        stacked: !inline && this.windowWidthVp - 32 < 432 * this.fontScale,
        palette: this.palette,
        onClickTile: () => {
          this.openActivitySheet('4', true);
        }
      })
      ProfileShortcutTile({
        icon: 'Bookmark',
        label: '收藏',
        stacked: !inline && this.windowWidthVp - 32 < 432 * this.fontScale,
        palette: this.palette,
        onClickTile: () => {
          this.openBookmarksSheet();
        }
      })
      ProfileShortcutTile({
        icon: 'HistoryClock',
        label: '历史',
        stacked: !inline && this.windowWidthVp - 32 < 432 * this.fontScale,
        palette: this.palette,
        onClickTile: () => {
          this.openHistorySheet();
        }
      })
      ProfileShortcutTile({
        icon: 'FileText',
        label: '草稿',
        stacked: !inline && this.windowWidthVp - 32 < 432 * this.fontScale,
        palette: this.palette,
        onClickTile: () => {
          this.openDraftsSheet();
        }
      })
      ProfileShortcutTile({
        icon: 'Calendar',
        label: '活动',
        stacked: !inline && this.windowWidthVp - 32 < 432 * this.fontScale,
        palette: this.palette,
        onClickTile: () => {
          this.openActivitySheet('1,4,5');
        }
      })
    }
    .width(inline ? 384 * this.fontScale : '100%')
    .padding(4)
    .borderRadius(14)
    .backgroundColor(this.palette.subtleSurface)
  }

  private normalizedEchRoutingMode(): string {
    const raw: string = this.echRoutingMode.trim().toLowerCase();
    if (raw === 'system_default') {
      return 'system_default';
    }
    if (raw === 'smart_auto') {
      return 'smart_auto';
    }
    return 'ech_force_direct';
  }

  private echRoutingChoiceItems(): SettingsChoiceItem[] {
    return [
      new SettingsChoiceItem('ech_force_direct', '内部默认'),
      new SettingsChoiceItem('smart_auto', '代理优先'),
      new SettingsChoiceItem('system_default', '跟随系统网络')
    ];
  }

  private currentEchRoutingLabel(): string {
    if (!EchGatewayBridge.isProxyOverrideSupported()) {
      return '当前使用系统网络';
    }
    const mode: string = this.normalizedEchRoutingMode();
    if (mode === 'system_default') {
      return '跟随系统网络';
    }
    if (mode === 'smart_auto') {
      return '代理优先';
    }
    return '内部默认';
  }

  private currentEchRoutingDesc(): string {
    if (!EchGatewayBridge.isProxyOverrideSupported()) {
      return '当前系统无法校验直连证书链，暂用系统网络。升级到 API 20 及以上后将应用所选策略。';
    }
    const mode: string = this.normalizedEchRoutingMode();
    if (mode === 'system_default') {
      return '关闭内置 ECH 直连，完全沿用系统默认 DNS、代理与网络栈；切换实时生效，无需重启';
    }
    if (mode === 'smart_auto') {
      return '检测到系统代理或 VPN 时优先走代理链路；无代理时自动启用内置 ECH 免代理直连；切换实时生效';
    }
    return '默认启用内置 ECH 免代理直连（开启代理或非锁定 VPN 时自动绑定物理网卡直连）；切换实时生效';
  }

  @Builder
  private renderEchRoutingChoices() {
    Column({ space: 8 }) {
      SettingsChoices({
        options: this.echRoutingChoiceItems(),
        selectedKey: this.normalizedEchRoutingMode(),
        palette: this.palette,
        enableAnimations: this.enableAnimations,
        onSelect: (k: string) => {
          if (k !== this.normalizedEchRoutingMode()) {
            this.onEchRoutingModeChange(k);
          }
        }
      })

      Text(this.currentEchRoutingDesc())
        .fontSize(12)
        .lineHeight(18)
        .fontColor(this.palette.inkSecondary)
        .width('100%')

      if (this.echActiveRouteLabel.trim().length > 0) {
        Row({ space: 6 }) {
          Row()
            .width(6)
            .height(6)
            .borderRadius(3)
            .backgroundColor(
              this.normalizedEchRoutingMode() === 'system_default'
                ? this.palette.inkTertiary
                : '#10B981'
            )
          Text('当前链路：' + this.echActiveRouteLabel.trim())
            .fontSize(11.5)
            .lineHeight(16.5)
            .fontColor(this.palette.inkTertiary)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .borderRadius(8)
        .backgroundColor(this.palette.subtleSurface)
        .alignItems(VerticalAlign.Center)
      }

      Row({ space: 8 }) {
        Text(this.networkTestRunning ? '测试中…' : '测试连接')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.activeChipText)
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .borderRadius(999)
          .backgroundColor(this.palette.activeChipBg)
          .onClick(() => {
            if (!this.networkTestRunning) {
              this.onTestConnection();
            }
          })

        Text('清除网络记忆')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.inkSecondary)
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .borderRadius(999)
          .backgroundColor(this.palette.subtleSurface)
          .border({ width: 0.5, color: this.palette.hairline })
          .onClick(() => {
            this.onClearNetworkMemory();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.networkTestResult.trim().length > 0) {
        Text(this.networkTestResult.trim())
          .fontSize(11.5)
          .lineHeight(16.5)
          .fontColor(this.palette.inkSecondary)
          .width('100%')

        if (
          !this.networkTestRunning &&
          EchGatewayBridge.isProxyOverrideSupported() &&
          this.normalizedEchRoutingMode() === 'system_default' &&
          !this.networkTestResult.trim().startsWith('站点已响应') &&
          !EchGatewayBridge.hasVpnDetected() &&
          !EchGatewayBridge.hasSystemHttpProxyDetected() &&
          !EchGatewayBridge.isFakeIpDetected()
        ) {
          Row({ space: 8 }) {
            Text('未检测到代理或 VPN，直连建议开启内部默认')
              .fontSize(11.5)
              .lineHeight(16)
              .fontColor(this.palette.inkSecondary)
              .layoutWeight(1)
            Text('切回内部默认')
              .fontSize(11.8)
              .fontWeight(600)
              .fontColor(this.palette.accent)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .onClick(() => {
                this.onEchRoutingModeChange('ech_force_direct');
              })
          }
          .width('100%')
          .padding({ left: 2, right: 2, top: 2, bottom: 2 })
          .alignItems(VerticalAlign.Center)
        }
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private renderVisualStyleChoices() {
    SettingsChoices({
      options: [new SettingsChoiceItem('standard', '标准', 'Sparkles'),
        new SettingsChoiceItem('lightweight', '轻量', 'Layers')],
      selectedKey: this.palette.isLightweight ? 'lightweight' : 'standard',
      palette: this.palette,
      enableAnimations: this.enableAnimations,
      onSelect: (key: string) => this.onToggleLightweight(key === 'lightweight')
    })
  }

  @Builder
  private renderAppearanceChoices() {
    SettingsAppearanceChoices({
      selected: this.appearanceMode,
      palette: this.palette,
      enableAnimations: this.enableAnimations,
      onSelect: (mode: AppearanceMode) => {
        this.onSelectAppearance(mode);
      }
    })
  }

  @Builder
  private renderColorSchemeChoices() {
    SettingsChoices({
      options: [
        new SettingsChoiceItem('lindo_default', colorSchemePresetLabel('lindo_default')),
        new SettingsChoiceItem('linuxdo_web', colorSchemePresetLabel('linuxdo_web')),
        new SettingsChoiceItem('soft_charcoal', colorSchemePresetLabel('soft_charcoal'))
      ],
      selectedKey: this.colorSchemePreset,
      palette: this.palette,
      enableAnimations: this.enableAnimations,
      onSelect: (key: string) => this.onSelectColorSchemePreset(normalizeColorSchemePreset(key))
    })
  }

  @Builder
  private renderThemeChoices() {
    SettingsThemeChoices({
      selected: this.themeKey,
      palette: this.palette,
      onSelect: (k: BrandThemeKey) => {
        this.onSelectTheme(k);
      }
    })
  }

  @Builder
  private renderDensityChoices() {
    SettingsChoices({
      options: this.densityChoiceItems(),
      selectedKey: this.isCompactFeed ? 'compact' : 'comfortable',
      palette: this.palette,
      enableAnimations: this.enableAnimations,
      onSelect: (k: string) => {
        this.onToggleCompactFeed(k === 'compact');
      }
    })
  }

  @Builder
  private renderFontSlider() {
    SettingsFontSlider({
      fontScaleIndex: this.fontScaleIndex,
      palette: this.palette,
      onSelectIndex: (idx: number) => {
        this.onSelectFontScaleIndex(idx);
      }
    })
  }

  private replyLayoutModeKey(): string {
    if (this.flatPostStreamLayout) {
      return 'flat';
    }
    return this.expandFloorRepliesByDefault ? 'classic_expanded' : 'classic_collapsed';
  }

  private replyLayoutModeLabel(): string {
    const key: string = this.replyLayoutModeKey();
    if (key === 'flat') {
      return '按楼层平铺';
    }
    return key === 'classic_expanded' ? '楼中楼（展开）' : '楼中楼（按需）';
  }

  private signatureModeKey(): string {
    if (!this.showPostSignatures) {
      return 'off';
    }
    return (this.palette.isLightweight || !this.playAnimatedSignatures) ? 'static' : 'animated';
  }

  private signatureModeLabel(): string {
    const key: string = this.signatureModeKey();
    if (key === 'off') {
      return '关闭';
    }
    return key === 'static' ? '静态显示' : '动态播放';
  }

  private bookmarkModeLabel(): string {
    return this.quickSilentBookmark ? '直接收藏' : '备注与提醒';
  }

  @Builder
  private renderReplyLayoutChoices() {
    SettingsChoices({
      options: [
        new SettingsChoiceItem('classic_collapsed', '楼中楼（按需）'),
        new SettingsChoiceItem('classic_expanded', '楼中楼（展开）'),
        new SettingsChoiceItem('flat', '按楼层平铺')
      ],
      selectedKey: this.replyLayoutModeKey(),
      palette: this.palette,
      enableAnimations: this.enableAnimations,
      onSelect: (key: string) => {
        this.onToggleFlatPostStreamLayout(key === 'flat');
        this.onToggleExpandFloorRepliesByDefault(key === 'classic_expanded');
      }
    })
  }

  @Builder
  private renderSignatureModeChoices() {
    SettingsChoices({
      options: [
        new SettingsChoiceItem('off', '关闭'),
        new SettingsChoiceItem('static', '静态显示'),
        new SettingsChoiceItem('animated', '动态播放')
      ],
      selectedKey: this.signatureModeKey(),
      palette: this.palette,
      enableAnimations: this.enableAnimations,
      onSelect: (key: string) => {
        this.onToggleShowPostSignatures(key !== 'off');
        this.onTogglePlayAnimatedSignatures(key === 'animated');
      }
    })
  }

  @Builder
  private renderBookmarkModeChoices() {
    SettingsChoices({
      options: [
        new SettingsChoiceItem('modal', '备注与提醒'),
        new SettingsChoiceItem('silent', '直接收藏')
      ],
      selectedKey: this.quickSilentBookmark ? 'silent' : 'modal',
      palette: this.palette,
      enableAnimations: this.enableAnimations,
      onSelect: (key: string) => {
        this.onToggleQuickSilentBookmark(key === 'silent');
      }
    })
  }

  @Builder
  private renderAppearanceGroupBody() {
    ExpandableSettingRow({
      iconName: 'Sun',
      title: '外观',
      valueText: this.currentAppearanceLabel(),
      appearanceModeValue: this.appearanceMode,
      palette: this.palette,
      enableAnimations: this.enableAnimations,
      contentBuilder: () => {
        this.renderAppearanceChoices()
      }
    })

    ExpandableSettingRow({
      iconName: 'Layers',
      title: '界面主题',
      valueText: this.palette.isLightweight ? '轻量' : '标准',
      info: '标准主题保留毛玻璃层次、品牌主题色与社区视觉细节；轻量主题保留主题色，同时自动关闭装饰动效并隐藏看板娘形象。',
      palette: this.palette,
      enableAnimations: this.enableAnimations,
      contentBuilder: () => {
        this.renderVisualStyleChoices()
      }
    })

    ExpandableSettingRow({
      iconName: 'Sliders',
      title: '配色预设',
      valueText: colorSchemePresetLabel(this.colorSchemePreset),
      palette: this.palette,
      enableAnimations: this.enableAnimations,
      contentBuilder: () => {
        this.renderColorSchemeChoices()
      }
    })

    ExpandableSettingRow({
      iconName: 'Palette',
      title: '主题色',
      valueText: this.currentThemeLabel(),
      swatchHex: this.currentThemeSwatchHex(),
      fullWidth: true,
      palette: this.palette,
      enableAnimations: this.enableAnimations,
      contentBuilder: () => {
        this.renderThemeChoices()
      }
    })

    Row({ space: 14 }) {
      LinDoIcon({ name: 'AppsGrid', sizeVp: 20, color: this.palette.inkSecondary })
      Text(LinDoCopy.PROFILE_APP_ICON)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette.inkPrimary)
        .layoutWeight(1)
      LinDoLauncherIconTile({
        artwork: this.appIconArtwork,
        bgKey: this.appIconBg,
        sizeVp: 26,
        systemDark: this.palette.isDark
      })
      Text(this.currentAppIconLabel())
        .fontSize(13)
        .fontColor(this.palette.inkTertiary)
      LinDoIcon({ name: 'ChevronRight', sizeVp: 14, color: this.palette.inkTertiary })
    }
    .width('100%')
    .constraintSize({ minHeight: 50 })
    .padding({ left: 16, right: 16, top: 10, bottom: 10 })
    .alignItems(VerticalAlign.Center)
    .backgroundColor(this.appIconRowPressed ? this.palette.subtleSurface : Color.Transparent)
    .onTouch((ev: TouchEvent) => {
      if (ev.type === TouchType.Down) {
        this.appIconRowPressed = true;
      } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
        this.appIconRowPressed = false;
      }
    })
    .onClick(() => {
      this.onOpenAppIconPicker();
    })
    this.rowInsetDivider()

    SettingsToggleRow({
      iconName: 'Sparkles',
      title: '动态头像与高耗能特效',
      info: this.palette.isLightweight
        ? '轻量主题下已自动关闭，以减少电量与资源占用。'
        : '开启列表与个人页的动态头像（GIF/WebP）与图片加载扫光等高耗能特效（默认关闭以省电降耗）；基础界面过渡与加载动画默认保持开启。',
      enabledRow: !this.palette.isLightweight,
      checked: this.heavyEffectsEnabled,
      palette: this.palette,
      onChange: (val: boolean) => {
        this.onToggleAnimations(val);
      }
    })

    SettingsToggleRow({
      iconName: 'Quote',
      title: '首页顶部标语',
      showDivider: false,
      checked: this.showHomeMotto,
      palette: this.palette,
      onChange: (val: boolean) => {
        this.onToggleShowHomeMotto(val);
      }
    })
  }

  @Builder
  private renderReadingGroupBody() {
    ExpandableSettingRow({
      iconName: this.isCompactFeed ? 'LayoutCompact' : 'LayoutCards',
      title: '首页列表视图',
      valueText: this.isCompactFeed ? '紧凑' : '宽松',
      palette: this.palette,
      enableAnimations: this.enableAnimations,
      contentBuilder: () => {
        this.renderDensityChoices()
      }
    })

    if (this.windowSupportsWide) {
      SettingsToggleRow({
        iconName: 'ColumnsSplit',
        title: '宽屏布局',
        checked: this.wideSplitEnabled,
        palette: this.palette,
        onChange: (val: boolean) => {
          this.onToggleWideSplit(val);
        }
      })
    }

    ExpandableSettingRow({
      iconName: 'Sliders',
      title: '阅读字号',
      valueText: this.currentFontScaleLabel(),
      fontBadgeLabel: 'Aa',
      fontPreviewScale: this.currentFontScale(),
      fullWidth: true,
      palette: this.palette,
      enableAnimations: this.enableAnimations,
      contentBuilder: () => {
        this.renderFontSlider()
      }
    })

    ExpandableSettingRow({
      iconName: 'MessageCircle',
      title: '回复展示方式',
      valueText: this.replyLayoutModeLabel(),
      info: '楼中楼（按需/展开）保留全部主楼层完整不消失，并在父楼下方展示关联子回复串；按楼层平铺则严格按 #1 到末楼顺序展示。',
      palette: this.palette,
      enableAnimations: this.enableAnimations,
      contentBuilder: () => {
        this.renderReplyLayoutChoices()
      }
    })

    SettingsToggleRow({
      iconName: 'Bookmark',
      title: '记住上次查看楼层',
      checked: this.rememberReadingFloor,
      palette: this.palette,
      onChange: (val: boolean) => {
        this.onToggleRememberReadingFloor(val);
      }
    })

    ExpandableSettingRow({
      iconName: 'Edit',
      title: '楼层个人签名',
      valueText: this.signatureModeLabel(),
      info: this.palette.isLightweight
        ? '轻量主题下自动以静态方式展示签名，减少资源占用。'
        : '',
      palette: this.palette,
      enableAnimations: this.enableAnimations,
      contentBuilder: () => {
        this.renderSignatureModeChoices()
      }
    })

    SettingsToggleRow({
      iconName: 'Bell',
      title: '仅提醒新发布的话题',
      info: '首页「动态」流仅统计全新话题，忽略旧帖回帖顶起。',
      showDivider: false,
      checked: this.pendingFeedNewTopicsOnly,
      palette: this.palette,
      onChange: (val: boolean) => {
        this.onTogglePendingFeedNewTopicsOnly(val);
      }
    })
  }

  @Builder
  private renderNavigationGroupBody() {
    if (this.windowSupportsWide || this.isWideSplit) {
      SettingsToggleRow({
        iconName: 'Layers',
        title: '多标签页阅读',
        hint: '在阅读区顶部保留已打开的话题标签栏',
        checked: this.keepOpenTopics,
        palette: this.palette,
        onChange: (val: boolean) => {
          this.onToggleKeepOpenTopics(val);
        }
      })
    }

    SettingsToggleRow({
      iconName: 'BookOpen',
      title: '启动后自动打开首帖',
      checked: this.autoOpenFirstTopic,
      palette: this.palette,
      onChange: (val: boolean) => {
        this.onToggleAutoOpenFirstTopic(val);
      }
    })

    ExpandableSettingRow({
      iconName: 'Bookmark',
      title: '收藏点击行为',
      valueText: this.bookmarkModeLabel(),
      info: '直接收藏点击图标后立即加入书签；备注与提醒会在收藏时弹窗设置备注与提醒。',
      palette: this.palette,
      enableAnimations: this.enableAnimations,
      contentBuilder: () => {
        this.renderBookmarkModeChoices()
      }
    })

    SettingsToggleRow({
      iconName: 'Lock',
      title: '锁定手机竖屏浏览',
      checked: this.lockPhonePortrait,
      palette: this.palette,
      onChange: (val: boolean) => {
        this.onToggleLockPhonePortrait(val);
      }
    })

    CustomizationSetting({
      palette: this.palette,
      orderOnly: true,
      navOrder: this.parsedNavOrder,
      discoverSectionOrder: this.parsedDiscoverOrder,
      isWideSplit: this.isWideSplit,
      enableAnimations: this.enableAnimations,
      showDivider: false,
      onUpdateNavOrder: (nextOrder: NavigationItemKey[]) => {
        this.onUpdateNavOrderCsv(serializeNavOrder(nextOrder));
      },
      onUpdateDiscoverSectionOrder: (nextOrder: DiscoverSectionKey[]) => {
        this.onUpdateDiscoverSectionOrderCsv(serializeDiscoverSectionOrder(nextOrder));
      }
    })
  }

  @Builder
  private renderAccountGroupBody() {
    SettingsActionRow({
      iconName: 'Users',
      title: '关注与粉丝',
      palette: this.palette,
      onTap: () => {
        this.openFollowSheet();
      }
    })
    this.rowInsetDivider()

    SettingsActionRow({
      iconName: 'Globe',
      title: '账号管理',
      valueText: this.accountSessionSummary(),
      palette: this.palette,
      onTap: () => {
        this.onOpenAccountSwitcher();
      }
    })
    this.rowInsetDivider()

    SettingsActionRow({
      iconName: 'QrCode',
      title: '登录二维码',
      palette: this.palette,
      onTap: () => {
        this.onOpenQrLogin();
      }
    })
  }

  @Builder
  private renderNetworkGroupBody() {
    if (this.currentUser === null) {
      SettingsToggleRow({
        iconName: 'User',
        title: '下次打开直接看帖',
        hint: '未登录时直接进入首页，跳过欢迎页',
        checked: this.browseOnGuestStartup,
        palette: this.palette,
        onChange: (browse: boolean) => this.onSetBrowseOnGuestStartup(browse)
      })
    }

    ExpandableSettingRow({
      iconName: 'Globe',
      title: '网络设置',
      valueText: this.currentEchRoutingLabel(),
      palette: this.palette,
      enableAnimations: this.enableAnimations,
      contentBuilder: () => {
        this.renderEchRoutingChoices()
      }
    })

    SettingsActionRow({
      iconName: 'Trash',
      title: '清理本地缓存',
      palette: this.palette,
      onTap: () => {
        this.showClearCacheConfirm = true;
      }
    })
    this.rowInsetDivider()

    if (this.currentUser !== null) {
      SettingsActionRow({
        iconName: 'Download',
        title: '导出我的数据',
        palette: this.palette,
        onTap: () => {
          this.showExportConfirm = true;
        }
      })
      this.rowInsetDivider()
    }

    SettingsActionRow({
      iconName: 'MessageCircle',
      title: '问题与建议反馈',
      palette: this.palette,
      onTap: () => {
        this.showFeedbackDialog = true;
      }
    })
    this.rowInsetDivider()

    SettingsActionRow({
      iconName: 'FileText',
      title: '导出诊断日志',
      palette: this.palette,
      onTap: () => {
        this.activeSheet = 'diagnostics';
      }
    })
    this.rowInsetDivider()

    SettingsActionRow({
      iconName: 'Download',
      title: '检查更新',
      valueText: this.hasUpdate && this.latestVersion.length > 0
        ? ('v' + this.latestVersion)
        : LinDoCopy.VERSION_LABEL,
      showDot: this.hasUpdate,
      palette: this.palette,
      onTap: () => {
        this.onCheckUpdate();
      }
    })
    this.rowInsetDivider()

    if (!this.previewChannel) {
      SettingsActionRow({
        iconName: 'Sparkles',
        title: 'Beta 版本',
        valueText: this.betaChecking ? '检查中…' : '',
        palette: this.palette,
        onTap: () => {
          if (!this.betaChecking) {
            this.showBetaConfirm = true;
          }
        }
      })
      this.rowInsetDivider()
    }

    SettingsActionRow({
      iconName: 'InfoCircle',
      title: '关于 Lindo',
      palette: this.palette,
      onTap: () => {
        this.activeSheet = 'about';
      }
    })
  }

  private currentAppIconLabel(): string {
    for (let i = 0; i < APP_ICON_ARTWORKS.length; i++) {
      if (APP_ICON_ARTWORKS[i].key === this.appIconArtwork) {
        return APP_ICON_ARTWORKS[i].label;
      }
    }
    return '开心';
  }

  private currentFontScaleLabel(): string {
    const idx: number = Math.max(0, Math.min(FONT_SCALE_LABELS.length - 1, this.fontScaleIndex));
    return FONT_SCALE_LABELS[idx];
  }

  private currentFontScale(): number {
    const idx: number = Math.max(0, Math.min(FONT_SCALE_PRESETS.length - 1, this.fontScaleIndex));
    return FONT_SCALE_PRESETS[idx];
  }

  private currentDisplayName(): string {
    if (this.currentUser === null) {
      return LinDoCopy.GUEST_PROFILE_TITLE;
    }
    return this.currentUser.name.trim().length > 0 ? this.currentUser.name.trim() : this.currentUser.username;
  }

  private clearLocalCacheNow(includeLogs: boolean): void {
    const removed: number = EchImageCache.clearDiskCache();
    if (includeLogs) {
      DiagnosticLogger.clear();
      this.onToast('已清理缓存与诊断日志');
      return;
    }
    this.onToast(removed > 0 ? ('已清理图片与本地缓存（' + removed.toString() + ' 项）') : '已清理图片与解析缓存');
  }

  private async confirmExportData(): Promise<void> {
    if (this.exportingData) {
      return;
    }
    if (this.currentUser === null) {
      this.showExportConfirm = false;
      this.onWebLogin();
      return;
    }
    this.exportingData = true;
    const res: ApiResult<boolean> = await DiscourseClient.requestUserDataExport();
    this.exportingData = false;
    this.showExportConfirm = false;
    if (res.ok) {
      this.onToast('已向 LINUX DO 提交个人数据导出请求，完成后将通过站内私信发送下载链接');
    } else {
      this.onToast(res.errorMessage.length > 0 ? res.errorMessage : '提交导出请求失败');
    }
  }

  @Builder
  private rowInsetDivider() {
    Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 50, right: 16 })
  }

  private pushSheetTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.move(TransitionEdge.END))
        .animation({ duration: 220, curve: Curve.FastOutSlowIn }),
      TransitionEffect.OPACITY.combine(TransitionEffect.move(TransitionEdge.END))
        .animation({ duration: 180, curve: Curve.EaseIn })
    ).combine(TransitionEffect.IDENTITY);
  }

  private scrimTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut });
  }

  private dialogCardTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.94, y: 0.94 }))
        .animation({ duration: 180, curve: Curve.FastOutSlowIn }),
      TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.96, y: 0.96 }))
        .animation({ duration: 140, curve: Curve.EaseIn })
    ).combine(TransitionEffect.IDENTITY);
  }

  private bottomSheetTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.move(TransitionEdge.BOTTOM).combine(TransitionEffect.OPACITY)
        .animation({ duration: 220, curve: Curve.FastOutSlowIn }),
      TransitionEffect.move(TransitionEdge.BOTTOM).combine(TransitionEffect.OPACITY)
        .animation({ duration: 180, curve: Curve.EaseIn })
    ).combine(TransitionEffect.IDENTITY);
  }

  private accountSessionSummary(): string {
    if (this.currentUser !== null && this.currentUser.username.trim().length > 0) {
      return '@' + this.currentUser.username.trim();
    }
    if (this.savedAccounts.length > 0) {
      return '已保存 ' + this.savedAccounts.length.toString() + ' 个账号';
    }
    return '登录 / 切换账号';
  }

  private settingsGroupTitle(groupKey: string): string {
    if (groupKey === 'appearance') {
      return LinDoCopy.PROFILE_GROUP_APPEARANCE;
    }
    if (groupKey === 'reading') {
      return LinDoCopy.PROFILE_GROUP_READING;
    }
    if (groupKey === 'navigation') {
      return LinDoCopy.PROFILE_GROUP_NAVIGATION;
    }
    if (groupKey === 'account') {
      return LinDoCopy.PROFILE_GROUP_ACCOUNT;
    }
    return LinDoCopy.PROFILE_GROUP_GENERAL;
  }

  @Builder
  private settingsGroupSubPage() {
    Column() {
      ProfileSubSheetHeader({
        title: this.settingsGroupTitle(this.activeSettingsGroup),
        backId: 'settings_subpage_back',
        topAvoidVp: this.topAvoidVp,
        palette: this.palette,
        onBack: () => {
          this.activeSettingsGroup = '';
        }
      })

      Scroll() {
        Column() {
          Column() {
            if (this.activeSettingsGroup === 'appearance') {
              this.renderAppearanceGroupBody()
            } else if (this.activeSettingsGroup === 'reading') {
              this.renderReadingGroupBody()
            } else if (this.activeSettingsGroup === 'navigation') {
              this.renderNavigationGroupBody()
            } else if (this.activeSettingsGroup === 'account') {
              this.renderAccountGroupBody()
            } else if (this.activeSettingsGroup === 'network') {
              this.renderNetworkGroupBody()
            }
            Column()
              .width('100%')
              .height(this.bottomClearanceVp + 24)
          }
          .width('100%')
          .constraintSize({ maxWidth: 768 })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .layoutWeight(1)
      .width('100%')
      .friction(HARMONY_LIST_FRICTION)
      .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      .backgroundColor(this.palette.cardSurface)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.cardSurface)
  }

  @Builder
  private bookmarksSubSheet() {
    Column() {
      ProfileSubSheetHeader({
        title: '我的收藏',
        rightLabel: LinDoCopy.REFRESH,
        topAvoidVp: this.topAvoidVp,
        palette: this.palette,
        onBack: () => {
          this.activeSheet = 'none';
        },
        onRightClick: () => {
          this.loadBookmarks();
        }
      })

      if (this.bookmarksLoading) {
        Column() {
          LinDoLoadingIndicator({
            label: LinDoCopy.LOADING,
            palette: this.palette,
            enableAnimations: this.enableAnimations
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else if (this.bookmarksError.length > 0) {
        Column() {
          LinDoStatusNotice({
            message: this.bookmarksError,
            iconName: 'InfoCircle',
            actionLabel: LinDoCopy.RETRY,
            actionIconName: 'Refresh',
            emphasizeAction: false,
            showAction: true,
            palette: this.palette,
            onAction: () => {
              this.loadBookmarks();
            }
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else if (this.bookmarks.length === 0) {
        Column() {
          LinDoEmptyState({
            message: '暂无收藏的书签',
            actionLabel: '',
            showMascot: true,
            palette: this.palette,
            enableAnimations: this.enableAnimations
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        List() {
          ForEach(this.bookmarks, (bm: BookmarkRowItem) => {
            ListItem() {
              Column({ space: 5 }) {
                Row({ space: 6 }) {
                  if (bm.postNumber > 1) {
                    Text('#' + bm.postNumber.toString() + ' 楼')
                      .fontSize(11)
                      .fontColor(this.palette.onTonalPill)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .borderRadius(6)
                      .backgroundColor(this.palette.tonalPill)
                  }
                  if (bm.username.length > 0) {
                    Text('@' + bm.username)
                      .fontSize(11.5)
                      .fontColor(this.palette.inkTertiary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  } else {
                    Text('收藏书签')
                      .fontSize(11.5)
                      .fontColor(this.palette.inkTertiary)
                  }
                  Blank()
                  if (bm.createdAtIso.length > 0) {
                    Text(formatRelativeTime(bm.createdAtIso))
                      .fontSize(11)
                      .fontColor(this.palette.inkTertiary)
                  }
                  if (bm.id > 0) {
                    Row({ space: 2 }) {
                      Stack({ alignContent: Alignment.Center }) {
                        LinDoIcon({ name: 'Edit', sizeVp: 13.5, color: this.palette.inkTertiary })
                      }
                      .width(26)
                      .height(26)
                      .onClick(() => {
                        if (this.removingBookmarkId !== bm.id) {
                          this.editingBookmarkRow = bm;
                        }
                      })

                      Stack({ alignContent: Alignment.Center }) {
                        if (this.removingBookmarkId === bm.id) {
                          LoadingProgress().width(13.5).height(13.5).color(this.palette.inkTertiary)
                        } else {
                          LinDoIcon({ name: 'Trash', sizeVp: 14, color: this.palette.inkTertiary })
                        }
                      }
                      .width(26)
                      .height(26)
                      .onClick(() => {
                        this.removeBookmark(bm);
                      })
                    }
                    .alignItems(VerticalAlign.Center)
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                TopicTitleText({
                  title: bm.title.length > 0 ? bm.title : ('话题 #' + bm.topicId.toString()),
                  fancyTitle: bm.fancyTitle,
                  fontSizeVp: 14.5 * this.fontScale,
                  fontWeightVal: FontWeight.Medium,
                  lineHeightVp: 21 * this.fontScale,
                  fontColorVal: this.palette.inkPrimary,
                  maxLinesVal: 2
                })
                  .width('100%')

                if (bm.excerpt.length > 0) {
                  Text(bm.excerpt)
                    .fontSize(12.5 * this.fontScale)
                    .fontColor(this.palette.inkSecondary)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                }

                if (bm.name.trim().length > 0 || bm.reminderAtIso.trim().length > 0) {
                  BookmarkParsedMetaBadges({
                    rawBookmarkName: bm.name,
                    rawReminderIso: bm.reminderAtIso,
                    palette: this.palette
                  })
                }

                Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ top: 6 })
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 12, bottom: 4 })
              .onClick(() => {
                if (bm.topicId > 0) {
                  if (this.isWideSplit) {
                    this.activeSheet = 'none';
                  }
                  this.onOpenTopicFloor(bm.topicId, Math.max(1, bm.postNumber));
                }
              })
            }
          }, (bm: BookmarkRowItem) => 'bm_' + bm.id.toString() + '_' + bm.name + '_' + bm.reminderAtIso)

          ListItem() {
            LinearPulseLoadingFooter({
              loading: this.bookmarksLoadingMore,
              hasMore: this.bookmarksHasMore,
              atEnd: !this.bookmarksHasMore && !this.bookmarksLoadingMore && !this.bookmarksLoadMoreError,
              isError: this.bookmarksLoadMoreError,
              moreText: '加载更多书签',
              palette: this.palette,
              enableAnimations: this.enableAnimations,
              onLoadMore: () => {
                this.loadBookmarks(false);
              }
            })
          }

          ListItem() {
            Row().height(this.bottomClearanceVp)
          }
        }
        .layoutWeight(1)
        .width('100%')
        .friction(HARMONY_LIST_FRICTION)
        .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
        .cachedCount(HARMONY_LIST_CACHED_COUNT)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .onScrollIndex((_first: number, end: number) => {
          if (
            this.bookmarksHasMore &&
            !this.bookmarksLoading &&
            !this.bookmarksLoadingMore &&
            !this.bookmarksLoadMoreError &&
            this.bookmarks.length > 0 &&
            end >= this.bookmarks.length - 3
          ) {
            this.loadBookmarks(false);
          }
        })
        .onReachEnd(() => {
          if (
            this.bookmarksHasMore &&
            !this.bookmarksLoading &&
            !this.bookmarksLoadingMore &&
            !this.bookmarksLoadMoreError
          ) {
            this.loadBookmarks(false);
          }
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.cardSurface)
  }

  @Builder
  private historySubSheet() {
    Column() {
      ProfileSubSheetHeader({
        title: '浏览历史',
        rightLabel: this.readHistory.length > 0 ? '清空' : '',
        topAvoidVp: this.topAvoidVp,
        palette: this.palette,
        onBack: () => {
          this.dismissKeyboard();
          this.activeSheet = 'none';
        },
        onRightClick: () => {
          this.showClearHistoryConfirm = true;
        }
      })

      Row({ space: 8 }) {
        LinDoIcon({ name: 'Search', sizeVp: 15, color: this.palette.inkTertiary })
        TextInput({ text: this.historyQuery, placeholder: '搜索浏览历史标题或版块…' })
          .layoutWeight(1)
          .height(34)
          .fontSize(13.5)
          .fontColor(this.palette.inkPrimary)
          .placeholderColor(this.palette.inkTertiary)
          .backgroundColor(Color.Transparent)
          .padding({ left: 0, right: 0 })
          .onChange((val: string) => {
            this.historyQuery = val;
          })
        if (this.historyQuery.length > 0) {
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'Close', sizeVp: 13, color: this.palette.inkTertiary })
          }
          .width(24)
          .height(24)
          .onClick(() => {
            this.historyQuery = '';
          })
        }
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 6, bottom: 6 })
      .backgroundColor(this.palette.subtleSurface)
      .border({ width: { bottom: 0.5 }, color: this.palette.hairline })

      if (this.filteredHistory().length === 0) {
        Column() {
          LinDoEmptyState({
            message: this.historyLoadingMore ? '正在加载浏览历史…' :
              (this.historyLoadError.length > 0 ? this.historyLoadError :
                (this.readHistory.length === 0 ? '暂无浏览历史' : '没有匹配该关键词的历史记录')),
            actionLabel: this.historyNeedsVerification ? '去验证' : (this.historyLoadError.length > 0 ? '重试' : ''),
            palette: this.palette,
            enableAnimations: this.enableAnimations,
            onAction: () => {
              if (this.historyNeedsVerification) {
                this.onTriggerVerify();
              } else {
                this.loadMoreRemoteHistory(this.historyPage === 0);
              }
            }
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        List() {
          ForEach(this.filteredHistory(), (item: ReadHistoryEntry) => {
            ListItem() {
              Column({ space: 5 }) {
                Text(item.title)
                  .fontSize(14.5 * this.fontScale)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.inkPrimary)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')

                Row({ space: 8 }) {
                  if (item.categoryName.length > 0) {
                    Text(item.categoryName)
                      .fontSize(11.5)
                      .fontColor(this.palette.onTonalPill)
                      .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                      .borderRadius(8)
                      .backgroundColor(this.palette.tonalPill)
                  }
                  Text('读至第 ' + item.lastFloor.toString() + ' 楼')
                    .fontSize(11.5)
                    .fontColor(this.palette.inkSecondary)
                  Blank()
                }
                .width('100%')

                Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ top: 6 })
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 12, bottom: 4 })
              .onClick(() => {
                this.dismissKeyboard();
                if (this.isWideSplit) {
                  this.activeSheet = 'none';
                }
                this.onOpenTopicFloor(item.topicId, item.lastFloor);
              })
            }
          }, (item: ReadHistoryEntry) => 'hist_' + item.topicId.toString() + '_' + item.lastFloor.toString())

          ListItem() {
            LinearPulseLoadingFooter({
              loading: this.historyLoadingMore,
              hasMore: this.historyHasMore,
              atEnd: !this.historyHasMore && !this.historyLoadingMore && this.historyLoadError.length === 0,
              isError: this.historyLoadError.length > 0,
              errorText: this.historyLoadError,
              challengeRequired: this.historyNeedsVerification,
              moreText: '加载更多云端历史',
              palette: this.palette,
              enableAnimations: this.enableAnimations,
              onLoadMore: () => {
                this.loadMoreRemoteHistory(this.historyPage === 0);
              },
              onVerify: () => {
                this.onTriggerVerify();
              }
            })
          }

          ListItem() {
            Row().height(this.keyboardHeightVp > 0 ? 12 : this.bottomClearanceVp)
          }
        }
        .layoutWeight(1)
        .width('100%')
        .friction(HARMONY_LIST_FRICTION)
        .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
        .cachedCount(HARMONY_LIST_CACHED_COUNT)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .onScrollIndex((_first: number, end: number) => {
          const filteredLen: number = this.filteredHistory().length;
          if (
            this.historyQuery.trim().length === 0 &&
            this.historyHasMore &&
            !this.historyLoadingMore &&
            this.historyLoadError.length === 0 &&
            !this.historyNeedsVerification &&
            filteredLen > 0 &&
            end >= filteredLen - 3
          ) {
            this.loadMoreRemoteHistory(this.historyPage === 0);
          }
        })
        .onReachEnd(() => {
          if (
            this.historyQuery.trim().length === 0 &&
            this.historyHasMore &&
            !this.historyLoadingMore &&
            this.historyLoadError.length === 0 &&
            !this.historyNeedsVerification
          ) {
            this.loadMoreRemoteHistory(this.historyPage === 0);
          }
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.cardSurface)
  }

  @Builder
  private activitySubSheet() {
    Column() {
      ProfileSubSheetHeader({
        title: this.myTopicsOnly ? '我的帖子' : '我的动态',
        rightLabel: LinDoCopy.REFRESH,
        topAvoidVp: this.topAvoidVp,
        palette: this.palette,
        onBack: () => {
          this.activeSheet = 'none';
        },
        onRightClick: () => {
          this.loadActivity(true);
        }
      })

      if (!this.myTopicsOnly) {
        // 5 筛选标签：全部 / 话题 / 回复 / 赞过 / 待审
        Scroll() {
          Row({ space: 18 }) {
            ForEach(ACTIVITY_TABS, (tab: ActivityTabOption) => {
              Column({ space: 4 }) {
                Text(tab.label)
                  .fontSize(13.5)
                  .fontWeight(this.activityFilter === tab.filter ? 600 : FontWeight.Normal)
                  .fontColor(this.activityFilter === tab.filter ? this.palette.inkPrimary : this.palette.inkTertiary)
                Column()
                  .width(18)
                  .height(2)
                  .borderRadius(1)
                  .backgroundColor(this.activityFilter === tab.filter ? this.palette.tabIndicatorColor : Color.Transparent)
                  .animation(this.enableAnimations ? { duration: 180, curve: Curve.EaseOut } : { duration: 0 })
              }
              .padding({ top: 8, bottom: 4 })
              .alignItems(HorizontalAlign.Center)
              .onClick(() => {
                if (this.activityFilter !== tab.filter) {
                  this.activityFilter = tab.filter;
                  this.loadActivity(true);
                }
              })
            }, (tab: ActivityTabOption) => 'acttab_' + tab.filter)
          }
          .padding({ left: 16, right: 16 })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
        .backgroundColor(this.palette.cardSurface)
        .border({ width: { bottom: 0.5 }, color: this.palette.hairline })
      }

      if (this.activityLoading) {
        Column() {
          LinDoLoadingIndicator({
            label: LinDoCopy.LOADING,
            palette: this.palette,
            enableAnimations: this.enableAnimations
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else if (this.activityError.length > 0) {
        Column() {
          LinDoStatusNotice({
            message: this.activityError,
            iconName: 'InfoCircle',
            actionLabel: LinDoCopy.RETRY,
            actionIconName: 'Refresh',
            emphasizeAction: false,
            showAction: true,
            palette: this.palette,
            onAction: () => {
              this.loadActivity(true);
            }
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else if (this.activityRows.length === 0) {
        Column() {
          LinDoEmptyState({
            message: this.myTopicsOnly ? '暂未发布过话题' : (this.activityFilter === 'pending' ? '当前没有待审核发帖' : '近期暂无此类公开动态'),
            actionLabel: '',
            palette: this.palette,
            enableAnimations: this.enableAnimations
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        List() {
          ForEach(this.activityRows, (row: UserActivityRow, idx: number) => {
            ListItem() {
              Column({ space: 5 }) {
                Row({ space: 6 }) {
                  Text('#' + row.postNumber.toString() + ' 楼')
                    .fontSize(11)
                    .fontColor(this.palette.onTonalPill)
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    .borderRadius(6)
                    .backgroundColor(this.palette.tonalPill)
                  Text(row.title)
                    .layoutWeight(1)
                    .fontSize(14.5 * this.fontScale)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.inkPrimary)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .width('100%')

                if (row.excerpt.length > 0) {
                  Text(row.excerpt)
                    .fontSize(12.5 * this.fontScale)
                    .fontColor(this.palette.inkSecondary)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                }
                if (row.createdAtIso.length > 0) {
                  Text(formatRelativeTime(row.createdAtIso))
                    .fontSize(11)
                    .fontColor(this.palette.inkTertiary)
                }
                Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ top: 6 })
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 12, bottom: 4 })
              .onClick(() => {
                if (row.topicId > 0) {
                  if (this.isWideSplit) {
                    this.activeSheet = 'none';
                  }
                  this.onOpenTopicFloor(row.topicId, Math.max(1, row.postNumber));
                }
              })
            }
          }, (row: UserActivityRow, idx: number) => 'myact_' + row.topicId.toString() + '_' + row.postNumber.toString() + '_' + idx.toString())

          if (this.activityFilter !== 'pending') {
            ListItem() {
              LinearPulseLoadingFooter({
                loading: this.activityLoadingMore,
                hasMore: this.activityHasMore,
                atEnd: !this.activityHasMore && !this.activityLoadingMore && !this.activityLoadMoreError,
                isError: this.activityLoadMoreError,
                palette: this.palette,
                enableAnimations: this.enableAnimations,
                onLoadMore: () => {
                  this.loadActivity(false);
                }
              })
            }
          }

          ListItem() {
            Row().height(this.bottomClearanceVp)
          }
        }
        .layoutWeight(1)
        .width('100%')
        .friction(HARMONY_LIST_FRICTION)
        .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
        .cachedCount(HARMONY_LIST_CACHED_COUNT)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .onScrollIndex((_first: number, end: number) => {
          if (
            this.activityFilter !== 'pending' &&
            this.activityHasMore &&
            !this.activityLoading &&
            !this.activityLoadingMore &&
            !this.activityLoadMoreError &&
            this.activityError.length === 0 &&
            this.activityRows.length > 0 &&
            end >= this.activityRows.length - 3
          ) {
            this.loadActivity(false);
          }
        })
        .onReachEnd(() => {
          if (
            this.activityFilter !== 'pending' &&
            this.activityHasMore &&
            !this.activityLoading &&
            !this.activityLoadingMore &&
            !this.activityLoadMoreError &&
            this.activityError.length === 0
          ) {
            this.loadActivity(false);
          }
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.cardSurface)
  }

  @Builder
  private followSubSheet() {
    Column() {
      ProfileSubSheetHeader({
        title: '关注网络',
        rightLabel: LinDoCopy.REFRESH,
        topAvoidVp: this.topAvoidVp,
        palette: this.palette,
        onBack: () => {
          this.activeSheet = 'none';
        },
        onRightClick: () => {
          this.loadFollowTab();
        }
      })

      Row({ space: 20 }) {
        ForEach(FOLLOW_TABS, (ft: FollowTabOption) => {
          Column({ space: 4 }) {
            Text(ft.label)
              .fontSize(13.5)
              .fontWeight(this.followSubTab === ft.key ? 600 : FontWeight.Normal)
              .fontColor(this.followSubTab === ft.key ? this.palette.inkPrimary : this.palette.inkTertiary)
            Column()
              .width(20)
              .height(2)
              .borderRadius(1)
              .backgroundColor(this.followSubTab === ft.key ? this.palette.tabIndicatorColor : Color.Transparent)
              .animation(this.enableAnimations ? { duration: 180, curve: Curve.EaseOut } : { duration: 0 })
          }
          .padding({ top: 8, bottom: 4 })
          .alignItems(HorizontalAlign.Center)
          .onClick(() => {
            if (this.followSubTab !== ft.key) {
              this.followSubTab = ft.key;
              this.loadFollowTab();
            }
          })
        }, (ft: FollowTabOption) => 'flw_tab_' + ft.key)
      }
      .width('100%')
      .padding({ left: 16, right: 16 })
      .backgroundColor(this.palette.cardSurface)
      .border({ width: { bottom: 0.5 }, color: this.palette.hairline })

      if (this.followLoading) {
        Column() {
          LinDoLoadingIndicator({
            label: LinDoCopy.LOADING,
            palette: this.palette,
            enableAnimations: this.enableAnimations
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else if (this.followError.length > 0) {
        Column() {
          LinDoStatusNotice({
            message: this.followError,
            iconName: 'InfoCircle',
            actionLabel: LinDoCopy.RETRY,
            actionIconName: 'Refresh',
            emphasizeAction: false,
            showAction: true,
            palette: this.palette,
            onAction: () => {
              this.loadFollowTab();
            }
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else if (this.followSubTab === 'feed') {
        if (this.followFeedRows.length === 0) {
          Column() {
            LinDoEmptyState({
              message: '关注的佬友近期暂无动态',
              actionLabel: '',
              palette: this.palette,
              enableAnimations: this.enableAnimations
            })
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else {
          List() {
            ForEach(this.followFeedRows, (row: FollowFeedRow, idx: number) => {
              ListItem() {
                Column({ space: 6 }) {
                  Row({ space: 8 }) {
                    SmartAvatar({
                      avatarTemplate: row.avatarTemplate,
                      username: row.username,
                      sizeVp: 26,
                      palette: this.palette
                    })
                    Text(row.displayName.length > 0 ? row.displayName : ('@' + row.username))
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.inkPrimary)
                      .layoutWeight(1)
                    if (row.createdAtIso.length > 0) {
                      Text(formatRelativeTime(row.createdAtIso))
                        .fontSize(11.5)
                        .fontColor(this.palette.inkTertiary)
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  Text(row.title)
                    .fontSize(14.5 * this.fontScale)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.palette.inkPrimary)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')

                  if (row.excerpt.length > 0) {
                    Text(row.excerpt)
                      .fontSize(12.5 * this.fontScale)
                      .fontColor(this.palette.inkSecondary)
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                  }

                  Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ top: 6 })
                }
                .width('100%')
                .padding({ left: 16, right: 16, top: 10, bottom: 4 })
                .onClick(() => {
                  if (this.isWideSplit) {
                    this.activeSheet = 'none';
                  }
                  this.onOpenTopicFloor(row.topicId, Math.max(1, row.postNumber));
                })
              }
            }, (row: FollowFeedRow, idx: number) => 'flw_feed_' + row.topicId.toString() + '_' + row.postNumber.toString() + '_' + idx.toString())

            ListItem() {
              Row().height(this.bottomClearanceVp)
            }
          }
          .layoutWeight(1)
          .width('100%')
          .friction(HARMONY_LIST_FRICTION)
          .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
          .cachedCount(HARMONY_LIST_CACHED_COUNT)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        }
      } else {
        if ((this.followSubTab === 'following' ? this.followingUsers : this.followerUsers).length === 0) {
          Column() {
            LinDoEmptyState({
              message: this.followSubTab === 'following' ? '暂未关注任何佬友' : '暂无粉丝关注',
              actionLabel: '',
              palette: this.palette,
              enableAnimations: this.enableAnimations
            })
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else {
          List() {
            ForEach(
              this.followSubTab === 'following' ? this.followingUsers : this.followerUsers,
              (u: TopicUser) => {
                ListItem() {
                  Row({ space: 12 }) {
                    SmartAvatar({
                      avatarTemplate: u.avatarTemplate,
                      username: u.username,
                      primaryGroupName: u.primaryGroupName,
                      flairUrl: u.flairUrl,
                      sizeVp: 40,
                      palette: this.palette
                    })
                    Column({ space: 2 }) {
                      Row({ space: 6 }) {
                        Text(u.name.trim().length > 0 ? u.name : u.username)
                          .fontSize(14.5)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.palette.inkPrimary)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .flexShrink(1)
                        if (u.trustLevel >= 0) {
                          Text('Lv.' + u.trustLevel.toString())
                            .fontSize(11)
                            .fontWeight(FontWeight.Bold)
                            .fontColor(this.palette.brandGold)
                        }
                      }
                      .alignItems(VerticalAlign.Center)
                      Text('@' + u.username)
                        .fontSize(12)
                        .fontColor(this.palette.inkTertiary)
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    LinDoIcon({ name: 'ChevronRight', sizeVp: 14, color: this.palette.inkTertiary })
                  }
                  .width('100%')
                  .padding({ left: 16, right: 16, top: 10, bottom: 10 })
                  .border({ width: { bottom: 0.5 }, color: this.palette.hairline })
                  .onClick(() => {
                    if (this.isWideSplit) {
                      this.activeSheet = 'none';
                    }
                    this.onInspectUser(u.username);
                  })
                }
              },
              (u: TopicUser) => this.followSubTab + '_' + u.username
            )

            ListItem() {
              Row().height(this.bottomClearanceVp)
            }
          }
          .layoutWeight(1)
          .width('100%')
          .friction(HARMONY_LIST_FRICTION)
          .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
          .cachedCount(HARMONY_LIST_CACHED_COUNT)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        }
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.cardSurface)
  }

  @Builder
  private badgesSubSheet() {
    Column() {
      ProfileSubSheetHeader({
        title: '社区徽章墙',
        rightLabel: '网页版',
        topAvoidVp: this.topAvoidVp,
        palette: this.palette,
        onBack: () => {
          this.dismissKeyboard();
          this.activeSheet = 'none';
        },
        onRightClick: () => {
          this.activeSheet = 'none';
          this.onOpenPortalUrl(LinDoCopy.DISCOVER_BADGES_URL, '全站徽章墙');
        }
      })

      // 已获徽章 / 全站徽章切换 + 搜索 + 金/银/铜筛选
      Column({ space: 8 }) {
        Row({ space: 6 }) {
          Row() {
            Text('已获徽章 (' + this.userBadges.length.toString() + ')')
              .fontSize(13)
              .fontWeight(this.badgeMode === 'earned' ? 600 : FontWeight.Normal)
              .fontColor(this.badgeMode === 'earned' ? this.palette.inkPrimary : this.palette.inkSecondary)
          }
          .layoutWeight(1)
          .height(34)
          .borderRadius(10)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(this.badgeMode === 'earned' ? this.palette.cardSurface : Color.Transparent)
          .onClick(() => {
            this.badgeMode = 'earned';
          })

          Row() {
            Text('全站徽章')
              .fontSize(13)
              .fontWeight(this.badgeMode === 'all' ? 600 : FontWeight.Normal)
              .fontColor(this.badgeMode === 'all' ? this.palette.inkPrimary : this.palette.inkSecondary)
          }
          .layoutWeight(1)
          .height(34)
          .borderRadius(10)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(this.badgeMode === 'all' ? this.palette.cardSurface : Color.Transparent)
          .onClick(() => {
            this.badgeMode = 'all';
            this.ensureAllBadgesLoaded();
          })
        }
        .width('100%')
        .padding(3)
        .borderRadius(12)
        .backgroundColor(this.palette.subtleSurface)

        Column({ space: 8 }) {
          Row({ space: 6 }) {
            LinDoIcon({ name: 'Search', sizeVp: 14, color: this.palette.inkTertiary })
            TextInput({ text: this.badgeQuery, placeholder: '搜索徽章名称或解锁条件…' })
              .layoutWeight(1)
              .height(32)
              .fontSize(13)
              .fontColor(this.palette.inkPrimary)
              .placeholderColor(this.palette.inkTertiary)
              .backgroundColor(Color.Transparent)
              .padding({ left: 0, right: 0 })
              .onChange((val: string) => {
                this.badgeQuery = val;
              })
            if (this.badgeQuery.length > 0) {
              Stack({ alignContent: Alignment.Center }) {
                LinDoIcon({ name: 'Close', sizeVp: 12, color: this.palette.inkTertiary })
              }
              .width(22)
              .height(22)
              .onClick(() => {
                this.badgeQuery = '';
              })
            }
          }
          .width('100%')
          .padding({ left: 10, right: 10 })
          .borderRadius(10)
          .backgroundColor(this.palette.subtleSurface)

          Row({ space: 6 }) {
            ForEach(BADGE_TIERS, (t: BadgeTierOption) => {
              Text(t.label)
                .fontSize(12)
                .fontWeight(this.badgeTierFilter === t.tierId ? 600 : FontWeight.Normal)
                .fontColor(this.badgeTierFilter === t.tierId ? this.palette.activeChipText : this.palette.inkSecondary)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(10)
                .backgroundColor(this.badgeTierFilter === t.tierId ? this.palette.activeChipBg : this.palette.subtleSurface)
                .onClick(() => {
                  this.badgeTierFilter = t.tierId;
                })
            }, (t: BadgeTierOption) => 'bt_' + t.tierId.toString())
          }
          .width('100%')
        }
        .width('100%')

        Row() {
          Text('仅看可设为个人头衔的徽章')
            .fontSize(12.5)
            .fontColor(this.palette.inkSecondary)
            .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.badgeAllowTitleOnly })
            .selectedColor(this.palette.brandGold)
            .attributeModifier(new ControlMaterial(this.palette.isLightweight))
            .onChange((v: boolean) => {
              this.badgeAllowTitleOnly = v;
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        if (this.badgeMode === 'earned' && this.userBadges.length > 0) {
          Text('共解锁 ' + this.userBadges.length.toString() + ' 种徽章，累计获授 ' + this.earnedBadgesTotalGrants().toString() + ' 次')
            .fontSize(11.5)
            .fontColor(this.palette.inkTertiary)
            .width('100%')
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 10, bottom: 10 })
      .backgroundColor(this.palette.cardSurface)
      .border({ width: { bottom: 0.5 }, color: this.palette.hairline })

      if (this.badgeMode === 'all' && this.allBadgesLoading) {
        Column() {
          LinDoLoadingIndicator({
            label: '加载全站徽章',
            palette: this.palette,
            enableAnimations: this.enableAnimations
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else if (this.visibleBadges().length === 0) {
        Column() {
          LinDoEmptyState({
            message: this.badgeMode === 'earned' && this.currentUser === null
              ? '登录后同步个人徽章'
              : '没有符合筛选条件的徽章',
            actionLabel: '',
            palette: this.palette,
            enableAnimations: this.enableAnimations
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        List() {
          ForEach(this.visibleBadges(), (b: GrantedBadgeItem) => {
            ListItem() {
              Row({ space: 12 }) {
                Column() {
                  PostGrantedBadgeIcon({
                    badge: b,
                    sizeVp: 26
                  })
                }
                .width(44)
                .height(44)
                .borderRadius(12)
                .backgroundColor(this.palette.subtleSurface)
                .justifyContent(FlexAlign.Center)
                .alignItems(HorizontalAlign.Center)

                Column({ space: 3 }) {
                  Row({ space: 6 }) {
                    Text(b.name)
                      .fontSize(14.5)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.palette.inkPrimary)
                    Text(UniversalBadgeEngine.badgeTierName(b.badgeTypeId))
                      .fontSize(10.5)
                      .fontWeight(600)
                      .fontColor('#111827')
                      .padding({ left: 6, right: 6, top: 1, bottom: 1 })
                      .borderRadius(6)
                      .backgroundColor(UniversalBadgeEngine.badgeTierColor(b.badgeTypeId))
                    if (b.earnedCount > 1) {
                      Text('×' + b.earnedCount.toString())
                        .fontSize(11.5)
                        .fontColor(this.palette.inkSecondary)
                    }
                  }
                  if (this.cleanBadgeDesc(b.description).length > 0) {
                    Text(this.cleanBadgeDesc(b.description))
                      .fontSize(12)
                      .fontColor(this.palette.inkSecondary)
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 12, bottom: 12 })
              .border({ width: { bottom: 0.5 }, color: this.palette.hairline })
              .onClick(() => {
                this.selectedBadgeDetail = b;
              })
            }
          }, (b: GrantedBadgeItem, idx: number) => 'myb_' + this.badgeMode + '_' + b.id.toString() + '_' + idx.toString())

          ListItem() {
            Row().height(this.keyboardHeightVp > 0 ? 12 : this.bottomClearanceVp)
          }
        }
        .layoutWeight(1)
        .width('100%')
        .friction(HARMONY_LIST_FRICTION)
        .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
        .cachedCount(HARMONY_LIST_CACHED_COUNT)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .onScrollIndex((_first: number, end: number) => {
          const filteredLen: number = this.filteredHistory().length;
          if (
            this.historyQuery.trim().length === 0 &&
            this.historyHasMore &&
            !this.historyLoadingMore &&
            this.historyLoadError.length === 0 &&
            !this.historyNeedsVerification &&
            filteredLen > 0 &&
            end >= filteredLen - 3
          ) {
            this.loadMoreRemoteHistory(this.historyPage === 0);
          }
        })
        .onReachEnd(() => {
          if (
            this.historyQuery.trim().length === 0 &&
            this.historyHasMore &&
            !this.historyLoadingMore &&
            this.historyLoadError.length === 0 &&
            !this.historyNeedsVerification
          ) {
            this.loadMoreRemoteHistory(this.historyPage === 0);
          }
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.cardSurface)
  }

  private connectRowValueText(): string {
    if (this.currentUser !== null) {
      if (this.currentUser.trustLevel >= 0 && this.currentUser.trustLevel <= 1) {
        return 'Lv.' + this.currentUser.trustLevel.toString() + ' → Lv.' + (this.currentUser.trustLevel + 1).toString() + ' 进度';
      }
      return '保级 / 积分 / CDK';
    }
    return '升级进度 / 积分';
  }

  private openConnectSheet(): void {
    this.activeSheet = 'connect';
    if (this.currentUser !== null && this.connectStats === null && !this.connectLoading) {
      this.loadConnectSummary();
    }
  }

  private async loadConnectSummary(): Promise<void> {
    if (this.currentUser === null) {
      return;
    }
    const seq: number = ++this.connectReqSeq;
    const owner: string = this.currentUser.username;
    this.connectLoading = true;
    this.connectError = '';
    this.connectNeedsVerification = false;
    const res: ApiResult<UserSummaryStats> = await DiscourseClient.fetchUserSummaryStats(owner);
    if (this.disposed || seq !== this.connectReqSeq || this.currentUser === null || this.currentUser.username !== owner) {
      return;
    }
    this.connectLoading = false;
    if (res.ok && res.data !== null) {
      this.connectStats = res.data;
    } else {
      this.connectError = res.errorMessage.length > 0 ? res.errorMessage : '无法加载个人成长进度';
      this.connectNeedsVerification = res.challengeRequired;
    }
  }

  private connectPromotionBars(): ConnectProgressBarItem[] {
    const tl: number = this.currentUser !== null ? this.currentUser.trustLevel : 1;
    const stats: UserSummaryStats = this.connectStats !== null ? this.connectStats : new UserSummaryStats();
    const readMinutes: number = Math.floor(Math.max(0, stats.timeReadSecs) / 60);
    if (tl <= 0) {
      return [
        new ConnectProgressBarItem('topics', '浏览话题', stats.topicsEntered, 5),
        new ConnectProgressBarItem('posts_read', '已读帖子', stats.postsReadCount, 30),
        new ConnectProgressBarItem('read_time', '阅读时间', readMinutes, 10, ' 分钟')
      ];
    }
    return [
      new ConnectProgressBarItem('days', '访问天数', stats.daysVisited, 15, ' 天'),
      new ConnectProgressBarItem('likes_given', '送出赞', stats.likesGiven, 1),
      new ConnectProgressBarItem('likes_received', '获赞', stats.likesReceived, 1),
      new ConnectProgressBarItem('replies', '发表回复', stats.postCount, 3),
      new ConnectProgressBarItem('topics', '浏览话题', stats.topicsEntered, 20),
      new ConnectProgressBarItem('posts_read', '已读帖子', stats.postsReadCount, 100),
      new ConnectProgressBarItem('read_time', '阅读时间', readMinutes, 60, ' 分钟')
    ];
  }

  private connectMetCount(bars: ConnectProgressBarItem[]): number {
    let count: number = 0;
    for (let i = 0; i < bars.length; i++) {
      if (bars[i].isMet()) {
        count += 1;
      }
    }
    return count;
  }

  private connectCumulativeStatTiles(): ConnectStatTileItem[] {
    const stats: UserSummaryStats = this.connectStats !== null ? this.connectStats : new UserSummaryStats();
    const readMinutes: number = Math.floor(Math.max(0, stats.timeReadSecs) / 60);
    return [
      new ConnectStatTileItem('days', '访问天数', stats.daysVisited.toString() + ' 天'),
      new ConnectStatTileItem('topics', '浏览话题', stats.topicsEntered.toString()),
      new ConnectStatTileItem('posts_read', '已读帖子', stats.postsReadCount.toString()),
      new ConnectStatTileItem('topics_created', '创建话题', stats.topicCount.toString()),
      new ConnectStatTileItem('posts_created', '发表回复', stats.postCount.toString()),
      new ConnectStatTileItem('likes_given', '送出赞', stats.likesGiven.toString()),
      new ConnectStatTileItem('likes_received', '获赞', stats.likesReceived.toString()),
      new ConnectStatTileItem('read_time', '阅读时间', readMinutes.toString() + ' 分钟')
    ];
  }

  @Builder
  private profileAssetQuickChip(label: string, iconName: string, iconColor: string, onClickChip: () => void) {
    Row({ space: 5 }) {
      LinDoIcon({ name: iconName, sizeVp: 14.5, color: iconColor })
      Text(label)
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette.inkPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .layoutWeight(1)
    .constraintSize({ minHeight: 36 })
    .padding({ left: 8, right: 8, top: 6, bottom: 6 })
    .borderRadius(this.palette.isLightweight ? 0 : 10)
    .backgroundColor(this.palette.subtleSurface)
    .border({ width: 0.5, color: this.palette.hairline })
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      onClickChip();
    })
  }

  @Builder
  private profileAssetQuickRow() {
    Row({ space: 8 }) {
      this.profileAssetQuickChip('Connect', 'ShieldCheck', '#3B82F6', () => {
        this.openConnectSheet();
      })
      this.profileAssetQuickChip('Credit 积分', 'Coins', '#F59E0B', () => {
        this.onOpenPortalUrl('https://credit.linux.do/', 'Credit 积分');
      })
      this.profileAssetQuickChip('CDK', 'Gift', '#EC4899', () => {
        this.onOpenPortalUrl('https://cdk.linux.do/', 'CDK 分发');
      })
    }
    .width('100%')
  }

  @Builder
  private connectPortalEntryRow(iconName: string, iconColor: string, title: string, subtitle: string, action: () => void) {
    Row({ space: 12 }) {
      Stack({ alignContent: Alignment.Center }) {
        LinDoIcon({ name: iconName, sizeVp: 18, color: iconColor })
      }
      .width(36)
      .height(36)
      .borderRadius(10)
      .backgroundColor(withHexAlpha(iconColor, '1A'))

      Column({ space: 2 }) {
        Text(title)
          .fontSize(14.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.inkPrimary)
        Text(subtitle)
          .fontSize(12)
          .lineHeight(16.5)
          .fontColor(this.palette.inkSecondary)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      LinDoIcon({ name: 'ChevronRight', sizeVp: 14, color: this.palette.inkTertiary })
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 12, bottom: 12 })
    .onClick(() => {
      action();
    })
  }

  @Builder
  private connectSubSheet() {
    Column() {
      ProfileSubSheetHeader({
        title: 'Connect 保级与成长',
        rightLabel: this.currentUser !== null ? LinDoCopy.REFRESH : '网页版',
        topAvoidVp: this.topAvoidVp,
        palette: this.palette,
        onBack: () => {
          this.activeSheet = 'none';
        },
        onRightClick: () => {
          if (this.currentUser !== null) {
            this.loadConnectSummary();
          } else {
            this.activeSheet = 'none';
            this.onOpenConnect();
          }
        }
      })

      Scroll() {
        Column({ space: 14 }) {
          if (this.currentUser === null) {
            Column({ space: 10 }) {
              Text('登录后查看实时升级进度与社区资产')
                .fontSize(15.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.inkPrimary)
                .width('100%')
              Text('支持原生查看 Lv.0 → Lv.1（3 项）与 Lv.1 → Lv.2（7 维度进度条）晋升门槛，以及 Lv.2+ 的 Connect 100 天保级面板与 Credit 积分。')
                .fontSize(12.8)
                .lineHeight(18.5)
                .fontColor(this.palette.inkSecondary)
                .width('100%')
              Button(LinDoCopy.IN_APP_WEB_LOGIN)
                .type(ButtonType.Capsule)
                .width('100%')
                .height(40)
                .backgroundColor(this.palette.publishBtnBg)
                .fontColor(this.palette.publishBtnContent)
                .fontSize(13.5)
                .fontWeight(FontWeight.Medium)
                .onClick(() => {
                  this.activeSheet = 'none';
                  this.onWebLogin();
                })
            }
            .width('100%')
            .padding(16)
            .borderRadius(16)
            .backgroundColor(this.palette.subtleSurface)
            .border({ width: 0.5, color: this.palette.hairline })
          } else if (this.connectLoading && this.connectStats === null) {
            Column() {
              LinDoLoadingIndicator({
                label: '正在同步个人成长数据…',
                palette: this.palette,
                enableAnimations: this.enableAnimations
              })
            }
            .width('100%')
            .padding({ top: 36, bottom: 36 })
            .justifyContent(FlexAlign.Center)
          } else if (this.connectError.length > 0 && this.connectStats === null) {
            Column() {
              LinDoStatusNotice({
                message: this.connectError,
                iconName: 'InfoCircle',
                actionLabel: this.connectNeedsVerification ? '去验证' : LinDoCopy.RETRY,
                actionIconName: 'Refresh',
                emphasizeAction: this.connectNeedsVerification,
                showAction: true,
                palette: this.palette,
                onAction: () => {
                  if (this.connectNeedsVerification) {
                    this.onTriggerVerify();
                  } else {
                    this.loadConnectSummary();
                  }
                }
              })
            }
            .width('100%')
            .padding({ top: 20, bottom: 20 })
          } else if (this.currentUser.trustLevel <= 1) {
            Column({ space: 12 }) {
              Row({ space: 8 }) {
                Column({ space: 2 }) {
                  Text('Lv.' + this.currentUser.trustLevel.toString() + ' → Lv.' + (this.currentUser.trustLevel + 1).toString() + ' 晋升进度')
                    .fontSize(16)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.palette.inkPrimary)
                  Text('达到 Lv.2 后将解锁 LINUX DO Connect 100 天保级详情面板')
                    .fontSize(12)
                    .fontColor(this.palette.inkSecondary)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Text(
                  '已达标 ' +
                  this.connectMetCount(this.connectPromotionBars()).toString() +
                  ' / ' +
                  this.connectPromotionBars().length.toString()
                )
                  .fontSize(11.5)
                  .fontWeight(600)
                  .fontColor(
                    this.connectMetCount(this.connectPromotionBars()) >= this.connectPromotionBars().length
                      ? '#10B981'
                      : this.palette.activeChipText
                  )
                  .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                  .borderRadius(999)
                  .backgroundColor(
                    this.connectMetCount(this.connectPromotionBars()) >= this.connectPromotionBars().length
                      ? withHexAlpha('#10B981', '1F')
                      : this.palette.activeChipBg
                  )
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              ForEach(this.connectPromotionBars(), (bar: ConnectProgressBarItem) => {
                Column({ space: 5 }) {
                  Row() {
                    Text(bar.label)
                      .fontSize(13.2)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.inkPrimary)
                      .layoutWeight(1)
                    Text(bar.current.toString() + bar.unit + ' / ' + bar.target.toString() + bar.unit)
                      .fontSize(12.2)
                      .fontWeight(600)
                      .fontColor(bar.isMet() ? '#10B981' : this.palette.inkSecondary)
                  }
                  .width('100%')

                  Stack({ alignContent: Alignment.Start }) {
                    Row()
                      .width('100%')
                      .height(7)
                      .borderRadius(3.5)
                      .backgroundColor(this.palette.hairline)
                    Row()
                      .width((Math.round(bar.ratio() * 1000) / 10).toString() + '%')
                      .height(7)
                      .borderRadius(3.5)
                      .backgroundColor(bar.isMet() ? '#10B981' : this.palette.accent)
                  }
                  .width('100%')
                  .height(7)
                }
                .width('100%')
              }, (bar: ConnectProgressBarItem) => 'conn_bar_' + bar.key + '_' + bar.current.toString())
            }
            .width('100%')
            .padding(16)
            .borderRadius(16)
            .backgroundColor(this.palette.subtleSurface)
            .border({ width: 0.5, color: this.palette.hairline })
          } else {
            Column({ space: 12 }) {
              Row({ space: 8 }) {
                Column({ space: 2 }) {
                  Text('当前信任等级 Lv.' + this.currentUser.trustLevel.toString() + ' · @' + this.currentUser.username)
                    .fontSize(15.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.palette.inkPrimary)
                  Text('个人累计互动统计（100 天滚动保级指标可在 Connect 面板查看）')
                    .fontSize(12)
                    .fontColor(this.palette.inkSecondary)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')

              Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
                ForEach(this.connectCumulativeStatTiles(), (tile: ConnectStatTileItem) => {
                  Column({ space: 3 }) {
                    Text(tile.valueText)
                      .fontSize(15)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.palette.inkPrimary)
                      .maxLines(1)
                    Text(tile.label)
                      .fontSize(11.5)
                      .fontColor(this.palette.inkTertiary)
                      .maxLines(1)
                  }
                  .width('48%')
                  .padding({ left: 12, right: 12, top: 10, bottom: 10 })
                  .margin({ bottom: 8 })
                  .borderRadius(12)
                  .backgroundColor(this.palette.cardSurface)
                  .border({ width: 0.5, color: this.palette.hairline })
                  .alignItems(HorizontalAlign.Start)
                }, (tile: ConnectStatTileItem) => 'conn_tile_' + tile.key + '_' + tile.valueText)
              }
              .width('100%')

              Button('打开 Connect 100 天保级面板')
                .type(ButtonType.Capsule)
                .width('100%')
                .height(40)
                .backgroundColor(this.palette.publishBtnBg)
                .fontColor(this.palette.publishBtnContent)
                .fontSize(13.5)
                .fontWeight(600)
                .onClick(() => {
                  this.activeSheet = 'none';
                  this.onOpenConnect();
                })
            }
            .width('100%')
            .padding(16)
            .borderRadius(16)
            .backgroundColor(this.palette.subtleSurface)
            .border({ width: 0.5, color: this.palette.hairline })
          }

          Column() {
            this.connectPortalEntryRow(
              'ShieldCheck',
              '#3B82F6',
              'LINUX DO Connect',
              '查看 100 天保级考核详情、DeepLX 密钥与社区授权',
              () => {
                this.activeSheet = 'none';
                this.onOpenConnect();
              }
            )
            Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 62, right: 14 })
            this.connectPortalEntryRow(
              'Coins',
              '#F59E0B',
              'Credit 社区积分',
              '查看社区积分余额、流转记录与红包明细',
              () => {
                this.activeSheet = 'none';
                this.onOpenPortalUrl('https://credit.linux.do/', 'Credit 积分');
              }
            )
            Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 62, right: 14 })
            this.connectPortalEntryRow(
              'Gift',
              '#EC4899',
              'CDK 分发中心',
              '领取与发布社区福利激活码',
              () => {
                this.activeSheet = 'none';
                this.onOpenPortalUrl('https://cdk.linux.do/', 'CDK 分发');
              }
            )
          }
          .width('100%')
          .borderRadius(16)
          .backgroundColor(this.palette.subtleSurface)
          .border({ width: 0.5, color: this.palette.hairline })

          Row().height(this.bottomClearanceVp)
        }
        .width('100%')
        .constraintSize({ maxWidth: 768 })
        .padding({ left: 16, right: 16, top: 14 })
      }
      .layoutWeight(1)
      .width('100%')
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.cardSurface)
  }

  @Builder
  private feedbackOption(icon: string, title: string, subtitle: string, action: () => void) {
    Row({ space: 13 }) {
      LinDoIcon({ name: icon, sizeVp: 18, color: this.palette.inkSecondary })
      Column({ space: 2 }) {
        Text(title)
          .fontSize(14.2)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.inkPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(subtitle)
          .fontSize(12)
          .lineHeight(16.5)
          .fontColor(this.palette.inkTertiary)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      LinDoIcon({ name: 'ChevronRight', sizeVp: 14, color: this.palette.inkTertiary })
    }
    .width('100%')
    .padding({ top: 12, bottom: 12 })
    .onClick(() => {
      this.showFeedbackDialog = false;
      action();
    })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
        // 48vp 顶栏：左侧 "我的"，右侧快速明暗切换
        Column() {
          Row() {
            Text(LinDoCopy.TAB_PROFILE)
              .fontSize(22)
              .letterSpacing(-0.4)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
              .layoutWeight(1)

            Stack({ alignContent: Alignment.Center }) {
              LinDoIcon({
                name: this.palette.isDark ? 'Sun' : 'Moon',
                sizeVp: 22,
                color: this.palette.inkPrimary
              })
            }
            .width(34)
            .height(34)
            .accessibilityText(this.palette.isDark ? '切换浅色模式' : '切换深色模式')
            .onClick(() => {
              this.onToggleDarkQuick();
            })
          }
          .width('100%')
          .constraintSize({ maxWidth: 768 })
          .height(48)
          .padding({ left: 16, right: 16 })
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .padding({ top: this.topAvoidVp })
        .alignItems(HorizontalAlign.Center)
        .backgroundColor(this.palette.cardSurface)
        .border({ width: { bottom: 0.5 }, color: this.palette.hairline })

        Scroll(this.mainScroller) {
          Column() {
            Column() {
            // 1. Hero 身份区
            if (this.currentUser !== null) {
              Row({ space: 12 }) {
                SmartAvatar({
                  avatarTemplate: this.currentUser.avatarTemplate,
                  animatedAvatar: this.currentUser.animatedAvatar,
                  motionEnabled: this.enableAnimations,
                  username: this.currentUser.username,
                  primaryGroupName: this.currentUser.primaryGroupName,
                  flairUrl: this.currentUser.flairUrl,
                  sizeVp: 52,
                  palette: this.palette,
                  onTap: () => {
                    this.onInspectSelf();
                  }
                })

                Column({ space: 4 }) {
                  Row({ space: 6 }) {
                    Text(this.currentDisplayName())
                      .fontSize(18)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.palette.inkPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .flexShrink(1)
                    if (this.currentUser.trustLevel >= 0) {
                      Text('Lv.' + this.currentUser.trustLevel.toString())
                        .fontSize(11)
                        .fontWeight(600)
                        .fontColor(this.palette.activeChipText)
                        .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                        .borderRadius(6)
                        .backgroundColor(this.palette.activeChipBg)
                        .flexShrink(0)
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  Row({ space: 6 }) {
                    Text('@' + this.currentUser.username)
                      .fontSize(12.5)
                      .fontColor(this.palette.inkTertiary)
                      .maxLines(1)
                    UserTitleTag({
                      title: this.currentUser.title,
                      primaryGroupName: this.currentUser.primaryGroupName,
                      palette: this.palette,
                      fontSizeFp: 12
                    })
                  }
                  .alignItems(VerticalAlign.Center)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                .onClick(() => {
                  this.onInspectSelf();
                })

                Row({ space: 4 }) {
                  LinDoIcon({ name: 'Users', sizeVp: 14, color: this.palette.inkPrimary })
                  Text(this.savedAccounts.length > 1 ? ('切换 (' + this.savedAccounts.length.toString() + ')') : LinDoCopy.SWITCH_ACCOUNT)
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.inkPrimary)
                }
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .borderRadius(14)
                .backgroundColor(this.palette.subtleSurface)
                .onClick(() => {
                  this.onOpenAccountSwitcher();
                })
                if (this.inlineProfileActions()) {
                  this.profileActions(true)
                }
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 16, bottom: 14 })
              .alignItems(VerticalAlign.Center)
            } else {
              Column({ space: 12 }) {
                Row({ space: 12 }) {
                  Column() {
                    LinDoIconArtworkView({
                      artwork: this.palette.isLightweight ? 'official' : this.appIconArtwork,
                      sizeVp: 40,
                      isDark: this.palette.isDark
                    })
                  }
                  .width(52)
                  .height(52)
                  .borderRadius(26)
                  .backgroundColor(this.palette.subtleSurface)
                  .justifyContent(FlexAlign.Center)
                  .alignItems(HorizontalAlign.Center)

                  Column({ space: 3 }) {
                    Text(LinDoCopy.GUEST_PROFILE_TITLE)
                      .fontSize(18)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.palette.inkPrimary)
                    Text(LinDoCopy.GUEST_PROFILE_SUBTITLE)
                      .fontSize(12.5)
                      .fontColor(this.palette.inkSecondary)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')

                Row({ space: 10 }) {
                  Button(LinDoCopy.IN_APP_WEB_LOGIN)
                    .type(ButtonType.Capsule)
                    .layoutWeight(1)
                    .height(38)
                    .backgroundColor(this.palette.publishBtnBg)
                    .fontColor(this.palette.publishBtnContent)
                    .fontSize(13.5)
                    .fontWeight(FontWeight.Medium)
                    .onClick(() => {
                      this.onWebLogin();
                    })
                  Button(LinDoCopy.QR_SHORT_LOGIN)
                    .type(ButtonType.Capsule)
                    .layoutWeight(1)
                    .height(38)
                    .backgroundColor(this.palette.subtleSurface)
                    .fontColor(this.palette.inkPrimary)
                    .fontSize(13.5)
                    .onClick(() => {
                      this.onOpenQrLogin();
                    })
                }
                .width('100%')
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 14, bottom: 12 })
            }

            if (!this.inlineProfileActions()) {
              Column() {
                this.profileActions(false)
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 2, bottom: 10 })
            }

            if (this.currentUser !== null) {
              Column() {
                this.profileAssetQuickRow()
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 0, bottom: 10 })
            }

            // 3. 个人徽章（默认最多两行，第二行末尾显示总数，点击查看全部；0 枚时仍保留入口）
            if (this.currentUser !== null) {
              Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
                ForEach(this.badgePreviewStrip(), (b: GrantedBadgeItem) => {
                  Row() {
                    UniversalBadgeChip({
                      badge: b,
                      palette: this.palette,
                      compact: true,
                      onTap: () => {
                        this.selectedBadgeDetail = b;
                      }
                    })
                  }
                  .margin({ right: 6, bottom: 6 })
                }, (b: GrantedBadgeItem) => 'strip_b_' + b.id.toString())

                Row({ space: 2 }) {
                  Text(this.userBadges.length > 0 ? ('全部 ' + this.userBadges.length.toString() + ' 枚') : '徽章')
                    .fontSize(11.5)
                    .fontWeight(600)
                    .fontColor(this.palette.inkSecondary)
                  LinDoIcon({ name: 'ChevronRight', sizeVp: 12, color: this.palette.inkTertiary })
                }
                .padding({ left: 8, right: 6, top: 4, bottom: 4 })
                .margin({ bottom: 6 })
                .borderRadius(this.palette.isLightweight ? 0 : 6)
                .backgroundColor(this.palette.subtleSurface)
                .border({ width: 0.5, color: this.palette.hairline })
                .alignItems(VerticalAlign.Center)
                .id('profile_badges_all_btn')
                .onClick(() => {
                  this.activeSheet = 'badges';
                })
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 4, bottom: 6 })
            }

            Divider().color(this.palette.hairline).strokeWidth(0.5)

            // LD-193: 5 canonical top-level setting group entries pushing dedicated secondary pages
            SettingsGroupEntryRow({
              groupKey: 'appearance',
              iconName: 'Palette',
              title: LinDoCopy.PROFILE_GROUP_APPEARANCE,
              palette: this.palette,
              onTap: () => {
                this.activeSettingsGroup = 'appearance';
              }
            })

            SettingsGroupEntryRow({
              groupKey: 'reading',
              iconName: 'BookOpen',
              title: LinDoCopy.PROFILE_GROUP_READING,
              palette: this.palette,
              onTap: () => {
                this.activeSettingsGroup = 'reading';
              }
            })

            SettingsGroupEntryRow({
              groupKey: 'navigation',
              iconName: 'Compass',
              title: LinDoCopy.PROFILE_GROUP_NAVIGATION,
              palette: this.palette,
              onTap: () => {
                this.activeSettingsGroup = 'navigation';
              }
            })

            SettingsGroupEntryRow({
              groupKey: 'account',
              iconName: 'User',
              title: LinDoCopy.PROFILE_GROUP_ACCOUNT,
              palette: this.palette,
              onTap: () => {
                this.activeSettingsGroup = 'account';
              }
            })

            SettingsGroupEntryRow({
              groupKey: 'network',
              iconName: 'Sliders',
              title: LinDoCopy.PROFILE_GROUP_GENERAL,
              showDivider: this.currentUser !== null,
              palette: this.palette,
              onTap: () => {
                this.activeSettingsGroup = 'network';
              }
            })

            // 退出登录（柔和微红，融入一级菜单最末项）
            if (this.currentUser !== null) {
              Row({ space: 0 }) {
                LinDoIcon({
                  name: 'LogOut',
                  sizeVp: 20,
                  color: this.palette.isDark ? '#D97979' : '#C45B5B'
                })
                Column().width(14)
                Text(LinDoCopy.LOGOUT)
                  .fontSize(15.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.isDark ? '#D97979' : '#C45B5B')
                  .layoutWeight(1)
                  .maxLines(1)
              }
              .id('profile_logout_row')
              .width('100%')
              .constraintSize({ minHeight: 54 })
              .padding({ left: 16, right: 16, top: 12, bottom: 12 })
              .alignItems(VerticalAlign.Center)
              .backgroundColor(this.logoutRowPressed ? this.palette.subtleSurface : this.palette.cardSurface)
              .onTouch((ev: TouchEvent) => {
                if (ev.type === TouchType.Down) {
                  this.logoutRowPressed = true;
                } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
                  this.logoutRowPressed = false;
                }
              })
              .onClick(() => {
                this.showLogoutConfirm = true;
              })
            }
            Divider().color(this.palette.hairline).strokeWidth(0.5)

            Column()
              .width('100%')
              .height(this.bottomClearanceVp + 16)
            }
            .width('100%')
            .constraintSize({ maxWidth: 768 })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
          .backgroundColor(this.palette.cardSurface)
        }
        .layoutWeight(1)
        .width('100%')
        .friction(HARMONY_LIST_FRICTION)
        .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .backgroundColor(this.palette.cardSurface)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.palette.cardSurface)

      // 一级设置分组推入的独立二级设置子页（位于 activeSheet 之下，支持三级跳转再逐层返回）
      if (this.activeSettingsGroup.length > 0) {
        Stack() {
          this.settingsGroupSubPage()
        }
        .width('100%')
        .height('100%')
        .transition(this.pushSheetTransition())
      }

      // 二级子页路由（附带平滑推入/退出动效，并完整透传 enableAnimations）
      if (this.activeSheet === 'bookmarks') {
        Stack() {
          this.bookmarksSubSheet()
        }
        .width('100%')
        .height('100%')
        .transition(this.pushSheetTransition())
      } else if (this.activeSheet === 'history') {
        Stack() {
          this.historySubSheet()
        }
        .width('100%')
        .height('100%')
        .transition(this.pushSheetTransition())
      } else if (this.activeSheet === 'drafts') {
        Stack() {
          DraftsSheet({
            drafts: this.drafts,
            owner: this.currentUser !== null ? this.currentUser.username : '',
            isLoggedIn: this.currentUser !== null,
            palette: this.palette,
            topAvoidVp: this.topAvoidVp,
            bottomAvoidVp: this.bottomClearanceVp,
            enableAnimations: this.enableAnimations,
            onOpenDraft: (d: LocalDraftEntry) => {
              this.activeSheet = 'none';
              this.onOpenDraftInComposer(d);
            },
            onDeleteDraft: (draftKey: string) => {
              this.deleteDraftByKey(draftKey);
            },
            onClearAllDrafts: () => {
              this.clearAllDraftsNow();
            },
            onClose: () => {
              this.activeSheet = 'none';
            },
            onToast: (msg: string) => {
              this.onToast(msg);
            }
          })
        }
        .width('100%')
        .height('100%')
        .transition(this.pushSheetTransition())
      } else if (this.activeSheet === 'activity') {
        Stack() {
          this.activitySubSheet()
        }
        .width('100%')
        .height('100%')
        .transition(this.pushSheetTransition())
      } else if (this.activeSheet === 'badges') {
        Stack() {
          this.badgesSubSheet()
        }
        .width('100%')
        .height('100%')
        .transition(this.pushSheetTransition())
      } else if (this.activeSheet === 'follow') {
        Stack() {
          this.followSubSheet()
        }
        .width('100%')
        .height('100%')
        .transition(this.pushSheetTransition())
      } else if (this.activeSheet === 'connect') {
        Stack() {
          this.connectSubSheet()
        }
        .width('100%')
        .height('100%')
        .transition(this.pushSheetTransition())
      } else if (this.activeSheet === 'about') {
        Stack() {
          LindoAboutPage({
            palette: this.palette,
            topAvoidVp: this.topAvoidVp,
            bottomAvoidVp: this.bottomClearanceVp,
            hasUpdate: this.hasUpdate,
            latestVersion: this.latestVersion,
            enableAnimations: this.enableAnimations,
            appIconArtwork: this.appIconArtwork,
            onCheckUpdate: () => {
              this.onCheckUpdate();
            },
            onOpenWebUrl: (url: string, title: string) => {
              this.onOpenPortalUrl(url, title);
            },
            onInspectUser: (uname: string) => {
              this.activeSheet = 'none';
              this.onInspectUser(uname);
            },
            onDebugUnlocked: () => {
              this.activeSheet = 'diagnostics';
            },
            onClose: () => {
              this.activeSheet = 'none';
            },
            onToast: (msg: string) => {
              this.onToast(msg);
            }
          })
        }
        .width('100%')
        .height('100%')
        .transition(this.pushSheetTransition())
      } else if (this.activeSheet === 'diagnostics') {
        Stack() {
          DebugDiagnosticsSheet({
            palette: this.palette,
            topAvoidVp: this.topAvoidVp,
            bottomAvoidVp: this.bottomClearanceVp,
            isLoggedIn: this.currentUser !== null,
            currentUsername: this.currentUser !== null ? this.currentUser.username : '',
            enableAnimations: this.enableAnimations,
            onClose: () => {
              this.activeSheet = 'none';
            },
            onToast: (msg: string) => {
              this.onToast(msg);
            },
            onOpenChatChannel: (channelId: number) => {
              this.onOpenPortalUrl('https://linux.do/chat/c/-/' + channelId.toString(), '聊天');
            }
          })
        }
        .width('100%')
        .height('100%')
        .transition(this.pushSheetTransition())
      }

      if (this.selectedBadgeDetail !== null) {
        BadgeDetailBottomSheet({
          badge: this.selectedBadgeDetail,
          palette: this.palette,
          bottomAvoidVp: this.bottomClearanceVp,
          canSetAsTitle: this.currentUser !== null && this.selectedBadgeDetail.granted && this.selectedBadgeDetail.userBadgeId > 0,
          isCurrentTitle: this.currentUser !== null && this.currentUser.title.trim() === this.selectedBadgeDetail.name.trim(),
          busy: this.badgeTitleBusy,
          enableAnimations: this.enableAnimations,
          onSetTitle: (b: GrantedBadgeItem) => {
            this.handleBadgeTitleMutation(b, false);
          },
          onClearTitle: () => {
            this.handleBadgeTitleMutation(null, true);
          },
          onDismiss: () => {
            this.selectedBadgeDetail = null;
          }
        })
      }

      if (this.showClearCacheConfirm) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#66000000')
            .transition(this.scrimTransition())
            .onClick(() => {
              this.showClearCacheConfirm = false;
            })
          Column({ space: 12 }) {
            Text('清理本地缓存')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
              .width('100%')
            Text('请选择需要清理的范围。保留诊断日志有助于排查网络异常或崩溃问题。')
              .fontSize(13.5)
              .lineHeight(19)
              .fontColor(this.palette.inkSecondary)
              .width('100%')

            Column({ space: 8 }) {
              Column({ space: 2 }) {
                Text('仅清理图片与数据缓存')
                  .fontSize(14)
                  .fontWeight(600)
                  .fontColor(this.palette.inkPrimary)
                Text('释放图片磁盘缓存，保留诊断日志与已存账号')
                  .fontSize(11.5)
                  .fontColor(this.palette.inkSecondary)
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 10, bottom: 10 })
              .borderRadius(12)
              .backgroundColor(this.palette.subtleSurface)
              .alignItems(HorizontalAlign.Start)
              .onClick(() => {
                this.showClearCacheConfirm = false;
                this.clearLocalCacheNow(false);
              })

              Column({ space: 2 }) {
                Text('同时清理缓存与诊断日志')
                  .fontSize(14)
                  .fontWeight(600)
                  .fontColor(this.palette.dangerText)
                Text('一并清空本地磁盘缓存与全部诊断崩溃日志')
                  .fontSize(11.5)
                  .fontColor(this.palette.inkSecondary)
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 10, bottom: 10 })
              .borderRadius(12)
              .backgroundColor(this.palette.dangerBg)
              .alignItems(HorizontalAlign.Start)
              .onClick(() => {
                this.showClearCacheConfirm = false;
                this.clearLocalCacheNow(true);
              })
            }
            .width('100%')

            Button(LinDoCopy.CANCEL)
              .type(ButtonType.Capsule)
              .width('100%')
              .height(40)
              .backgroundColor(this.palette.subtleSurface)
              .fontColor(this.palette.inkPrimary)
              .onClick(() => {
                this.showClearCacheConfirm = false;
              })
          }
          .width('86%')
          .constraintSize({ maxWidth: 360 })
          .padding(18)
          .borderRadius(20)
          .backgroundColor(this.palette.elevatedCardSurface)
          .transition(this.dialogCardTransition())
        }
        .width('100%')
        .height('100%')
        .transition(this.scrimTransition())
      }

      if (this.showFeedbackDialog) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#66000000')
            .transition(this.scrimTransition())
            .onClick(() => {
              this.showFeedbackDialog = false;
            })
          Scroll() {
            Column() {
              Row() {
                Text('问题与建议反馈')
                  .fontSize(16)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.palette.inkPrimary)
                  .layoutWeight(1)
                Stack() {
                  LinDoIcon({ name: 'Close', sizeVp: 17, color: this.palette.inkSecondary })
                }
                .width(34)
                .height(34)
                .accessibilityText('关闭')
                .onClick(() => { this.showFeedbackDialog = false; })
              }
              .width('100%')
              this.feedbackOption('BookOpen', '社区主贴与更新日志', '应用内打开官方主贴，查看版本说明与留言交流',
                () => { this.onOpenTopicFloor(3328943, 0); })
              Divider().color(this.palette.hairline).strokeWidth(0.5)
              this.feedbackOption('MessageCircle', '私信作者 @' + DiscourseClient.AUTHOR_FEEDBACK_USERNAME,
                '通过站内私信直接沟通问题与建议', () => { this.onMessageAuthor(); })
              Divider().color(this.palette.hairline).strokeWidth(0.5)
              this.feedbackOption('ExternalLink', '前往 GitHub Issues', '提交 Bug 复现步骤或功能提案', () => {
                this.onOpenPortalUrl('https://github.com/lucaslus/LinDo/issues', '问题与建议反馈');
              })
            }
            .width('100%')
          }
          .width('88%')
          .constraintSize({ maxWidth: 360, maxHeight: '88%' })
          .padding(18)
          .borderRadius(20)
          .backgroundColor(this.palette.elevatedCardSurface)
          .transition(this.dialogCardTransition())
        }
        .width('100%')
        .height('100%')
        .transition(this.scrimTransition())
      }

      if (this.showClearHistoryConfirm) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#66000000')
            .transition(this.scrimTransition())
            .onClick(() => {
              this.showClearHistoryConfirm = false;
            })
          Column({ space: 12 }) {
            Text('清空本地浏览历史')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
            Text('确定要清除本机记录的所有最近阅读话题历史吗？（不影响社区云端已读同步）')
              .fontSize(13.5)
              .lineHeight(19)
              .fontColor(this.palette.inkSecondary)
              .width('100%')
            Row({ space: 10 }) {
              Button(LinDoCopy.CANCEL)
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .backgroundColor(this.palette.subtleSurface)
                .fontColor(this.palette.inkPrimary)
                .onClick(() => {
                  this.showClearHistoryConfirm = false;
                })
              Button('确认清空')
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .backgroundColor('#EF4444')
                .fontColor('#FFFFFF')
                .fontWeight(600)
                .onClick(() => {
                  this.showClearHistoryConfirm = false;
                  SessionStore.clearReadHistory();
                  this.readHistory = [];
                  this.historyQuery = '';
                  this.onDraftsOrHistoryChanged();
                  this.onToast('已清空本地浏览历史');
                })
            }
            .width('100%')
          }
          .width('86%')
          .constraintSize({ maxWidth: 360 })
          .padding(18)
          .borderRadius(20)
          .backgroundColor(this.palette.elevatedCardSurface)
          .transition(this.dialogCardTransition())
        }
        .width('100%')
        .height('100%')
        .transition(this.scrimTransition())
      }

      if (this.showExportConfirm) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#66000000')
            .transition(this.scrimTransition())
            .onClick(() => {
              this.showExportConfirm = false;
            })

          Column({ space: 12 }) {
            Text('导出我的数据')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
            Text('将向 LINUX DO 发起个人数据（发帖、私信、书签与资料）归档导出请求，服务器打包完成后会发送站内私信通知。')
              .fontSize(13.5)
              .lineHeight(19)
              .fontColor(this.palette.inkSecondary)
              .width('100%')

            Row({ space: 10 }) {
              Button(LinDoCopy.CANCEL)
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .backgroundColor(this.palette.subtleSurface)
                .fontColor(this.palette.inkPrimary)
                .onClick(() => {
                  this.showExportConfirm = false;
                })
              Button(this.exportingData ? '请求中…' : '确认导出')
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .backgroundColor(this.palette.publishBtnBg)
                .fontColor(this.palette.publishBtnContent)
                .fontWeight(600)
                .enabled(!this.exportingData)
                .onClick(() => {
                  this.confirmExportData();
                })
            }
            .width('100%')
          }
          .width('86%')
          .constraintSize({ maxWidth: 370 })
          .padding(18)
          .borderRadius(20)
          .backgroundColor(this.palette.elevatedCardSurface)
          .transition(this.dialogCardTransition())
        }
        .width('100%')
        .height('100%')
        .transition(this.scrimTransition())
      }

      if (this.showBetaConfirm) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#66000000')
            .transition(this.scrimTransition())
            .onClick(() => {
              this.showBetaConfirm = false;
            })
          Column({ space: 12 }) {
            Text('检查 Beta 尝鲜版本')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
              .width('100%')
            Text('Beta 通道包含最新实验特性与问题修复，稳定性可能弱于正式版。是否立即检查并查看最新 Beta 预发布版本？')
              .fontSize(13.5)
              .lineHeight(19)
              .fontColor(this.palette.inkSecondary)
              .width('100%')
            Row({ space: 10 }) {
              Button(LinDoCopy.CANCEL)
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .backgroundColor(this.palette.subtleSurface)
                .fontColor(this.palette.inkPrimary)
                .onClick(() => {
                  this.showBetaConfirm = false;
                })
              Button('检查 Beta 更新')
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .backgroundColor(this.palette.publishBtnBg)
                .fontColor(this.palette.publishBtnContent)
                .fontWeight(600)
                .onClick(() => {
                  this.showBetaConfirm = false;
                  this.onCheckBetaUpdate();
                })
            }
            .width('100%')
          }
          .width('86%')
          .constraintSize({ maxWidth: 360 })
          .padding(18)
          .borderRadius(20)
          .backgroundColor(this.palette.elevatedCardSurface)
          .transition(this.dialogCardTransition())
        }
        .width('100%')
        .height('100%')
        .transition(this.scrimTransition())
      }

      if (this.showLogoutConfirm) {
        Stack({ alignContent: Alignment.Bottom }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#66000000')
            .transition(this.scrimTransition())
            .onClick(() => {
              this.showLogoutConfirm = false;
            })

          Column({ space: 12 }) {
            Row()
              .width(36)
              .height(4)
              .borderRadius(2)
              .backgroundColor(this.palette.hairline)

            Text('退出当前账号')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
            Text('退出后可随时通过「切换账号」重新恢复已保存的登录态，或重新扫码/网页登录。')
              .fontSize(13)
              .lineHeight(19)
              .fontColor(this.palette.inkSecondary)
              .width('100%')

            Row({ space: 10 }) {
              Button(LinDoCopy.CANCEL)
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(42)
                .backgroundColor(this.palette.subtleSurface)
                .fontColor(this.palette.inkPrimary)
                .onClick(() => {
                  this.showLogoutConfirm = false;
                })
              Button('确认退出')
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(42)
                .backgroundColor(this.palette.dangerBg)
                .fontColor(this.palette.dangerText)
                .fontWeight(FontWeight.Medium)
                .onClick(() => {
                  this.showLogoutConfirm = false;
                  this.onLogout();
                })
            }
            .width('100%')
          }
          .width('100%')
          .constraintSize({ maxWidth: 460 })
          .padding({ left: 20, right: 20, top: 10, bottom: Math.max(24, this.bottomClearanceVp) })
          .borderRadius({ topLeft: 18, topRight: 18 })
          .backgroundColor(this.palette.elevatedCardSurface)
          .transition(this.bottomSheetTransition())
        }
        .width('100%')
        .height('100%')
        .transition(this.scrimTransition())
      }

      if (this.editingBookmarkRow !== null) {
        BookmarkEditorDialog({
          target: BookmarkEditorTarget.fromBookmarkRow(this.editingBookmarkRow),
          accountUsername: this.currentUser !== null ? this.currentUser.username : '',
          knownBookmarkNames: this.bookmarks.map((b: BookmarkRowItem) => b.name),
          palette: this.palette,
          bottomAvoidVp: this.bottomClearanceVp,
          enableAnimations: this.enableAnimations,
          onSaved: (bid: number, savedName: string, savedReminderIso: string) => {
            if (this.editingBookmarkRow !== null) {
              const prevId: number = this.editingBookmarkRow.id;
              if (bid <= 0) {
                this.bookmarks = this.bookmarks.filter((item: BookmarkRowItem) => item.id !== prevId);
              } else {
                this.bookmarks = this.bookmarks.map((item: BookmarkRowItem) => {
                  if (item.id === prevId) {
                    const cp: BookmarkRowItem = new BookmarkRowItem();
                    cp.id = bid;
                    cp.bookmarkableId = item.bookmarkableId;
                    cp.bookmarkableType = item.bookmarkableType;
                    cp.topicId = item.topicId;
                    cp.postNumber = item.postNumber;
                    cp.title = item.title;
                    cp.excerpt = item.excerpt;
                    cp.username = item.username;
                    cp.avatarTemplate = item.avatarTemplate;
                    cp.name = savedName;
                    cp.reminderAtIso = savedReminderIso;
                    cp.createdAtIso = item.createdAtIso;
                    return cp;
                  }
                  return item;
                });
              }
            }
          },
          onChallengeRequired: () => {
            this.editingBookmarkRow = null;
            this.onTriggerVerify();
          },
          onToast: (msg: string) => {
            this.onToast(msg);
          },
          onDismiss: () => {
            this.editingBookmarkRow = null;
          }
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}
