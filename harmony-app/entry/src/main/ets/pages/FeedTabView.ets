import { TitleGlass } from '../core/theme/ImmersiveGlass';
import { BasicListDataSource, KeyedListEntry } from '../core/model/BasicListDataSource';
import { GlassTitleBar } from '../ui/GlassTitleBar';
import { LengthMetrics } from '@kit.ArkUI';
import { FeedToolbar } from '../ui/FeedToolbar';
import { FeedTagFilterPanel } from '../ui/FeedTagFilterPanel';
import { LinDoCopy } from '../core/copy/LinDoCopy';
import { CategoryMeta, CurrentUserProfile, FeedSortKey, LatestFeedSubFilter, TopicSummary, TopPeriodKey } from '../core/model/LinuxDoModels';
import {
  DEFAULT_LIGHT_PALETTE,
  FOCUS_SCROLL_AUTO_HIDE_KEY,
  formatCompactNumber,
  LinDoPalette,
  resolveOfficialCategoryVisual,
  resolveOfficialTagVisual,
  TagVisualSpec,
  withHexAlpha
} from '../core/theme/LinDoPalette';
import {
  APP_STORAGE_FEED_SCROLLING,
  BackNavigationBridge,
  HARMONY_LIST_CACHED_COUNT,
  HARMONY_LIST_FLING_SPEED_LIMIT,
  HARMONY_LIST_FRICTION,
  HARMONY_REFRESH_OFFSET_VP,
  HARMONY_REFRESH_PULL_DOWN_RATIO
} from '../ui/layout/LayoutMetrics';
import { TopicRow } from '../components/TopicRow';
import { OpenTopicBar, OpenTopicTabEntry } from '../ui/CommunityCustomization';
import { LinDoIcon } from '../components/LinDoIcon';
import { SmartAvatar } from '../ui/components/SmartAvatarAndBadges';
import { AppIconArtworkKey } from '../ui/LinDoAppIcon';
import { AppAnnouncementInfo } from '../core/update/AppUpdateManager';
import { AppAnnouncementBannerCard } from '../ui/AppAnnouncementControls';
import { LinDoBrandWordmark } from '../ui/LinDoBrand';
import {
  InPlaceNetworkSwitchStrip,
  LinearPulseLoadingFooter,
  LinDoEmptyState,
  LinDoLoadFailure,
  LinDoLoadingIndicator,
  LinDoMascot,
  LinDoStatusNotice,
  LinDoWaveDots
} from '../ui/LinDoMascot';
import { TypographyScalePolicy } from '../ui/TypographyScalePolicy';
import { VerificationInlineStatus } from '../ui/VerificationInlineStatus';
import { CustomTopRangeBar, CustomTopRangeConfig } from '../ui/CustomTopRangeBar';

class PeriodSpec {
  key: TopPeriodKey;
  label: string;

  constructor(key: TopPeriodKey, label: string) {
    this.key = key;
    this.label = label;
  }
}

const TOP_PERIODS: PeriodSpec[] = [
  new PeriodSpec('daily', LinDoCopy.PERIOD_DAILY),
  new PeriodSpec('weekly', LinDoCopy.PERIOD_WEEKLY),
  new PeriodSpec('monthly', LinDoCopy.PERIOD_MONTHLY),
  new PeriodSpec('quarterly', LinDoCopy.PERIOD_QUARTERLY),
  new PeriodSpec('yearly', LinDoCopy.PERIOD_YEARLY),
  new PeriodSpec('all', LinDoCopy.PERIOD_ALL),
  new PeriodSpec('custom', LinDoCopy.PERIOD_CUSTOM)
];

class FeedBodyRowEntry implements KeyedListEntry {
  readonly renderKey: string;
  readonly topic: TopicSummary;
  readonly idx: number;
  readonly showDivider: boolean;

  constructor(renderKey: string, topic: TopicSummary, idx: number, showDivider: boolean) {
    this.renderKey = renderKey;
    this.topic = topic;
    this.idx = idx;
    this.showDivider = showDivider;
  }
}

/**
 * 1:1 复刻 Android v1.1.57 `CommunityHomeFeedPane`：
 * - 毛玻璃悬浮顶栏：游客无框登录按钮、隐藏右上角铃铛、激活搜索按钮呈 `tonalPill` 高亮、排序标签与右侧工具同行基线对齐；
 * - 可展开的分类和标签面板（支持再次点击取消选中、向下滚动自动收起）+ 无边框活跃筛选条（`父 · 子` 标题 + `Lv1..Lv3` 简标 + 官方标签图标 + 热门周期）；
 * - 顶部悬浮毛玻璃下拉刷新 /「已是最新」零度娘胶囊 +「N 条新动态」`PendingFeedStateMachine` 悬浮胶囊；
 * - 移动端置顶折叠条（`{N} 置顶` / `置顶` + `activeChipBg` 徽标 + 金色未读点 + 完整展开全部置顶 + `收起置顶`）；
 * - 保留 `initialized` 冷启动门控，绝不在首次加载或前台恢复时闪烁空态占位；支持空态/错误态下拉刷新、内联限流倒计时与分页重试。
 */
@Component
export struct FeedTabView {
  @Prop @Watch('onFeedDataInputsChanged') palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop @Watch('onFeedDataInputsChanged') fontScale: number = 1.0;
  @Prop topAvoidVp: number = 0;
  @Prop bottomClearanceVp: number = 96;
  @Prop isLoggedIn: boolean = false;
  @Prop currentUser: CurrentUserProfile | null = null;
  @Prop @Watch('onFeedFilterChanged') sortKey: FeedSortKey = 'latest';
  @Prop @Watch('onFeedFilterChanged') latestSubFilter: LatestFeedSubFilter = 'activity';
  @Prop mutedCategoryNewFallback: boolean = false;
  @Prop @Watch('onFeedFilterChanged') topPeriod: TopPeriodKey = 'daily';
  @Prop categories: CategoryMeta[] = [];
  @Prop @Watch('onFeedFilterChanged') selectedCategory: CategoryMeta | null = null;
  @Prop selectedParentCategory: CategoryMeta | null = null;
  @Prop @Watch('onFeedFilterChanged') selectedTag: string = '';
  @Prop showHomeMotto: boolean = false;
  @Prop @Watch('onFeedDataInputsChanged') showFeedCreatedTime: boolean = false;
  @Prop @Watch('onFeedDataInputsChanged') showFeedBookmarkBadge: boolean = false;
  @Prop @Watch('onFeedDataInputsChanged') showFeedTopicExcerpt: boolean = false;
  @Prop hideMascot: boolean = false;
  @Prop appIconArtwork: AppIconArtworkKey = 'emblem_auto';
  @Prop keepOpenTopics: boolean = false;
  @Prop openTopics: OpenTopicTabEntry[] = [];
  @Prop activeTopicId: number = 0;
  @Prop @Watch('onFeedDataInputsChanged') isCompact: boolean = true;
  @Prop @Watch('onFeedDataInputsChanged') isWideSplit: boolean = false;
  @Prop readerCollapsed: boolean = false;
  @Prop @Watch('onFeedDataInputsChanged') enableAnimations: boolean = true;
  private listScrolling: boolean = false;
  @Prop @Watch('onFeedDataInputsChanged') visitedTopicIds: number[] = [];
  @Prop @Watch('onFeedDataInputsChanged') topics: TopicSummary[] = [];
  @Prop @Watch('onFeedDataInputsChanged') selectedTopicId: number = 0;
  @Prop @Watch('onPropLoadingStateChanged') loading: boolean = false;
  @Prop initialized: boolean = false;
  @Prop @Watch('onPropRefreshStateChanged') refreshing: boolean = false;
  @Prop hasMore: boolean = false;
  @Prop loadMoreError: boolean = false;
  @Prop loadMoreErrorMessage: string = '';
  @Prop errorMessage: string = '';
  @Prop challengeRequired: boolean = false;
  @Prop loopHintVisible: boolean = false;
  @Prop notificationUnreadCount: number = 0;
  @Prop refreshUpToDateNotice: boolean = false;
  @Prop pendingNewCount: number = 0;
  @Prop pendingNewTopicsOnly: boolean = false;
  @Prop customTopRangeConfig: CustomTopRangeConfig | null = null;
  @Prop @Watch('onRateLimitChanged') rateLimitUntilMs: number = 0;
  @Prop @Watch('onScrollToTopSignalChanged') scrollToTopSignal: number = 0;
  @Prop echRoutingMode: string = 'smart_auto';
  @Prop networkTestRunning: boolean = false;
  @Prop networkTestResult: string = '';
  @Prop pinnedTopicCount: number = 0;
  @StorageProp(FOCUS_SCROLL_AUTO_HIDE_KEY) @Watch('onFocusScrollAutoHideChanged') private focusScrollAutoHide: boolean = false;
  @State private focusHeaderHidden: boolean = false;
  private focusScrollAccumVp: number = 0;
  onFocusChromeVisibleChange: (visible: boolean) => void = () => {};

  onSelectSort: (key: FeedSortKey) => void = () => {};
  onSelectLatestSubFilter: (sub: LatestFeedSubFilter) => void = () => {};
  onSwitchCategoryToLatestCreated: () => void = () => {};
  onSelectPeriod: (period: TopPeriodKey) => void = () => {};
  onApplyCustomTopRange: (config: CustomTopRangeConfig) => void = () => {};
  @Prop tagBarExpanded: boolean = false;
  onSetTagBar: (open: boolean) => void = () => {};
  onSelectFeedTag: (tag: string) => void = () => {};
  onSelectCategory: (cat: CategoryMeta | null, parent: CategoryMeta | null) => void = () => {};
  onClearTag: () => void = () => {};
  onToggleCompact: () => void = () => {};
  onRefresh: () => void = () => {};
  onLoadMore: () => void = () => {};
  onClearLoadMoreError: () => void = () => {};
  onApplyPendingNewTopics: () => void = () => {};
  onOpenTopic: (topic: TopicSummary) => void = () => {};
  onSelectOpenTopic: (entry: OpenTopicTabEntry) => void = () => {};
  onCloseOpenTopic: (topicId: number) => void = () => {};
  onCloseAllOpenTopics: () => void = () => {};
  onTriggerVerify: () => void = () => {};
  onOpenGuideUrl: (url: string) => void = () => {};
  onDismissLoopHint: () => void = () => {};
  onOpenSearch: () => void = () => {};
  onOpenMessages: () => void = () => {};
  onOpenProfile: () => void = () => {};
  onRequireLogin: () => void = () => {};
  onInspectUser: (username: string) => void = () => {};
  onToggleReaderPaneCollapse: () => void = () => {};
  onEchRoutingModeChange: (mode: string) => void = () => {};
  onSwitchNetworkModeAndRetry: (mode: string) => void = () => {};
  onTestConnection: () => void = () => {};
  onOpenPinnedTopics: () => void = () => {};
  @Prop activeAnnouncement: AppAnnouncementInfo | null = null;
  onOpenAnnouncementTopic: (topicId: number) => void = () => {};
  onDismissAnnouncement: (id: string) => void = () => {};

  @State private categoryBarExpanded: boolean = false;
  @State private pinnedTopicsExpanded: boolean = false;
  @State private headerHeightVp: number = 148;
  @State private pullRefreshStatus: RefreshStatus = RefreshStatus.Inactive;
  @State private pullDragPastThreshold: boolean = false;
  @State private localRefreshing: boolean = false;
  @State private rateLimitRemainSecs: number = 0;
  @State private scrolledRefreshErrorBanner: boolean = false;

  private listScroller: ListScroller = new ListScroller();
  private lastFirstVisibleIdx: number = 0;
  private filterScrollVp: number = 0;
  @State private paneHeight: number = 800;
  private rateLimitTimerId: number = -1;
  private localRefreshFallbackTimerId: number = -1;
  private scrolledRefreshErrorTimerId: number = -1;
  private wasRefreshingForErrorNotice: boolean = false;
  private backInterceptorId: number = 0;
  private pinnedTopicsCache: TopicSummary[] = [];
  private bodyTopicsCache: TopicSummary[] = [];
  private visitedSetCache: Set<number> = new Set<number>();
  private readonly bodyDataSource: BasicListDataSource<FeedBodyRowEntry> = new BasicListDataSource<FeedBodyRowEntry>();

  aboutToAppear(): void {
    this.headerHeightVp = this.topAvoidVp + 105;
    this.localRefreshing = this.refreshing;
    this.rebuildFeedCaches();
    this.syncRateLimitTimer();
    this.backInterceptorId = BackNavigationBridge.register((): boolean => {
      if (this.categoryBarExpanded || this.tagBarExpanded) {
        this.dismissFilters();
        return true;
      }
      return false;
    }, 9);
  }

  aboutToDisappear(): void {
    BackNavigationBridge.unregister(this.backInterceptorId);
    this.backInterceptorId = 0;
    this.setFeedScrolling(false);
    this.clearRateLimitTimer();
    this.clearLocalRefreshFallback();
    this.clearScrolledRefreshErrorTimer();
  }

  private clearScrolledRefreshErrorTimer(): void {
    if (this.scrolledRefreshErrorTimerId >= 0) {
      clearTimeout(this.scrolledRefreshErrorTimerId);
      this.scrolledRefreshErrorTimerId = -1;
    }
  }

  private setFeedScrolling(scrolling: boolean): void {
    if (this.listScrolling === scrolling) {
      return;
    }
    this.listScrolling = scrolling;
    AppStorage.setOrCreate(APP_STORAGE_FEED_SCROLLING, scrolling);
  }

  private updatePullOffset(offset: number): void {
    const past: boolean = offset >= 24;
    if (past !== this.pullDragPastThreshold) {
      this.pullDragPastThreshold = past;
    }
  }

  private clearLocalRefreshFallback(): void {
    if (this.localRefreshFallbackTimerId >= 0) {
      clearTimeout(this.localRefreshFallbackTimerId);
      this.localRefreshFallbackTimerId = -1;
    }
  }

  private onPropRefreshStateChanged(): void {
    const prevRefreshing: boolean = this.wasRefreshingForErrorNotice;
    this.wasRefreshingForErrorNotice = this.refreshing;
    this.localRefreshing = this.refreshing;
    if (this.refreshing) {
      this.scrolledRefreshErrorBanner = false;
      this.clearScrolledRefreshErrorTimer();
      return;
    }
    this.pullRefreshStatus = RefreshStatus.Inactive;
    this.pullDragPastThreshold = false;
    this.clearLocalRefreshFallback();
    if (prevRefreshing && this.errorMessage.length > 0 && this.lastFirstVisibleIdx > 0 && this.topics.length > 0) {
      this.scrolledRefreshErrorBanner = true;
      this.clearScrolledRefreshErrorTimer();
      this.scrolledRefreshErrorTimerId = setTimeout(() => {
        this.scrolledRefreshErrorBanner = false;
        this.scrolledRefreshErrorTimerId = -1;
      }, 3000);
    }
  }

  private onPropLoadingStateChanged(): void {
    if (!this.loading && !this.refreshing) {
      this.localRefreshing = false;
      this.pullRefreshStatus = RefreshStatus.Inactive;
      this.pullDragPastThreshold = false;
      this.clearLocalRefreshFallback();
    }
  }

  private handlePullRefreshing(): void {
    this.localRefreshing = true;
    this.onRefresh();
    this.clearLocalRefreshFallback();
    this.localRefreshFallbackTimerId = setTimeout(() => {
      if (!this.refreshing && !this.loading) {
        this.localRefreshing = false;
        this.pullRefreshStatus = RefreshStatus.Inactive;
        this.pullDragPastThreshold = false;
      }
      this.localRefreshFallbackTimerId = -1;
    }, 1800);
  }

  private clearRateLimitTimer(): void {
    if (this.rateLimitTimerId >= 0) {
      clearInterval(this.rateLimitTimerId);
      this.rateLimitTimerId = -1;
    }
  }

  private onRateLimitChanged(): void {
    this.syncRateLimitTimer();
  }

  private syncRateLimitTimer(): void {
    this.clearRateLimitTimer();
    const remainMs: number = Math.max(0, this.rateLimitUntilMs - Date.now());
    this.rateLimitRemainSecs = remainMs > 0 ? Math.ceil(remainMs / 1000) : 0;
    if (this.rateLimitRemainSecs <= 0) {
      return;
    }
    this.rateLimitTimerId = setInterval(() => {
      const rem: number = Math.max(0, this.rateLimitUntilMs - Date.now());
      this.rateLimitRemainSecs = rem > 0 ? Math.ceil(rem / 1000) : 0;
      if (this.rateLimitRemainSecs <= 0) {
        this.clearRateLimitTimer();
      }
    }, 1000);
  }

  private onFeedFilterChanged(): void {
    this.pinnedTopicsExpanded = false;
    this.focusScrollAccumVp = 0;
    if (this.focusHeaderHidden) {
      this.focusHeaderHidden = false;
      this.onFocusChromeVisibleChange(true);
    }
    this.pullRefreshStatus = RefreshStatus.Inactive;
    this.pullDragPastThreshold = false;
    this.localRefreshing = this.refreshing;
    this.clearLocalRefreshFallback();
    this.setFeedScrolling(false);
    this.rebuildFeedCaches();
    this.scrollFeedToTop(false);
  }

  private feedRebuildScheduled: boolean = false;

  private onFeedDataInputsChanged(): void {
    if (this.feedRebuildScheduled) {
      return;
    }
    this.feedRebuildScheduled = true;
    Promise.resolve().then(() => {
      this.feedRebuildScheduled = false;
      this.rebuildFeedCaches();
    });
  }

  private rebuildFeedCaches(): void {
    const nextVisited: Set<number> = new Set<number>();
    for (let i = 0; i < this.visitedTopicIds.length; i++) {
      nextVisited.add(this.visitedTopicIds[i]);
    }
    this.visitedSetCache = nextVisited;

    const pureLatest: boolean = this.isPureLatest();
    const pinned: TopicSummary[] = [];
    const pinnedIds: Set<number> = new Set<number>();
    if (pureLatest) {
      for (let i = 0; i < this.topics.length; i++) {
        if (this.topics[i].pinned) {
          pinned.push(this.topics[i]);
          pinnedIds.add(this.topics[i].id);
        }
      }
    }
    this.pinnedTopicsCache = pinned;

    const unansweredOnly: boolean = (this.sortKey === 'latest' || this.sortKey === 'new') &&
      this.latestSubFilter === 'unanswered';
    const body: TopicSummary[] = [];
    if (!pureLatest || pinned.length === 0) {
      for (let i = 0; i < this.topics.length; i++) {
        const t: TopicSummary = this.topics[i];
        if (unansweredOnly && (t.pinned || t.postsCount > 1)) {
          continue;
        }
        body.push(t);
      }
    } else {
      for (let i = 0; i < this.topics.length; i++) {
        const t: TopicSummary = this.topics[i];
        if (!pinnedIds.has(t.id)) {
          if (unansweredOnly && (t.pinned || t.postsCount > 1)) {
            continue;
          }
          body.push(t);
        }
      }
    }
    this.bodyTopicsCache = body;

    const showExcerpt: boolean = this.sortKey === 'follow' || this.showFeedTopicExcerpt;
    const fontScaleKey: string = Math.round(this.fontScale * 100).toString();
    const styleKey: string =
      (this.isCompact ? 'c' : 'w') +
      (this.isWideSplit ? 's' : 'p') +
      (showExcerpt ? 'e' : 'n') +
      (this.showFeedCreatedTime ? 'ct1' : 'ct0') +
      (this.showFeedBookmarkBadge ? 'bm1' : 'bm0') +
      (this.enableAnimations ? 'a' : 'm') +
      (this.palette.isDark ? 'd' : 'l') +
      this.palette.canvas + '_' + fontScaleKey;
    const rows: FeedBodyRowEntry[] = [];
    const bodyLen: number = body.length;
    for (let idx = 0; idx < bodyLen; idx++) {
      const topic: TopicSummary = body[idx];
      const isLast: boolean = idx >= bodyLen - 1;
      const selected: boolean = topic.id === this.selectedTopicId;
      const visited: boolean = nextVisited.has(topic.id);
      const baseKey: string = this.topicItemKeyForLength(topic, isLast);
      const renderKey: string = baseKey + '_' + (selected ? '1' : '0') + (visited ? '1' : '0') +
        (topic.bookmarked ? 'b' : 'u') + '_' + styleKey;
      rows.push(new FeedBodyRowEntry(renderKey, topic, idx, !isLast));
    }
    this.bodyDataSource.sync(rows);
  }

  private onScrollToTopSignalChanged(): void {
    if (this.scrollToTopSignal <= 0) {
      return;
    }
    if (this.topics.length > 0) {
      this.scrollFeedToTop(this.enableAnimations);
    }
  }

  private scrollFeedToTop(smooth: boolean): void {
    try {
      this.listScroller.scrollToIndex(0, smooth);
    } catch (_err) {
      // Ignore if List is not currently mounted (e.g. loading/empty state).
    }
  }

  private chromeScale(): number {
    return TypographyScalePolicy.tiered(this.fontScale).chrome;
  }

  private isPureLatest(): boolean {
    return this.sortKey === 'latest' &&
      this.latestSubFilter === 'activity' &&
      this.selectedCategory === null &&
      this.selectedTag.trim().length === 0;
  }

  private getAllPinnedTopics(): TopicSummary[] {
    return this.pinnedTopicsCache;
  }

  private getBodyTopics(): TopicSummary[] {
    return this.bodyTopicsCache;
  }

  private isTopicUnread(topic: TopicSummary): boolean {
    const hasVisited: boolean = this.isVisited(topic.id) || topic.lastReadPostNumber >= 1;
    if (topic.unseen && !hasVisited) {
      return true;
    }
    if (topic.unreadPosts <= 0) {
      return false;
    }
    const highest: number = Math.max(topic.highestPostNumber, topic.postsCount, 1);
    const readFloor: number = Math.max(0, topic.lastReadPostNumber);
    const unread: number = Math.min(topic.unreadPosts, Math.max(0, highest - readFloor));
    return unread > 0;
  }

  private repliesOf(topic: TopicSummary): number {
    return Math.max(0, topic.postsCount - 1, topic.replyCount);
  }

  private isLastBodyTopic(idx: number): boolean {
    return idx >= this.bodyTopicsCache.length - 1;
  }

  private isVisited(topicId: number): boolean {
    return this.visitedSetCache.has(topicId);
  }

  private cleanTagName(tag: string): string {
    return tag.trim().replace(/^#/, '').trim();
  }

  private activeTagVisual(): TagVisualSpec {
    return resolveOfficialTagVisual(this.cleanTagName(this.selectedTag));
  }

  private activeCategoryDisplayName(): string {
    if (this.selectedCategory === null) {
      return '';
    }
    const raw: string = this.selectedCategory.name.trim();
    if (raw.includes(',') || raw.includes('，')) {
      return raw.replace(/[,，]\s*/g, ' · ').trim();
    }
    if (
      this.selectedParentCategory !== null &&
      this.selectedParentCategory.id !== this.selectedCategory.id &&
      this.selectedParentCategory.name.trim().length > 0
    ) {
      return this.selectedParentCategory.name.trim() + ' · ' + raw;
    }
    return raw;
  }

  private shortSubcategoryLabel(name: string): string {
    const commaIdx: number = name.indexOf(',');
    if (commaIdx >= 0 && commaIdx < name.length - 1) {
      return name.slice(commaIdx + 1).trim();
    }
    const cnCommaIdx: number = name.indexOf('，');
    if (cnCommaIdx >= 0 && cnCommaIdx < name.length - 1) {
      return name.slice(cnCommaIdx + 1).trim();
    }
    return name;
  }

  private hasBellUnread(): boolean {
    if (this.notificationUnreadCount > 0) {
      return true;
    }
    return this.currentUser !== null && this.currentUser.effectiveUnreadCount > 0;
  }

  private activeFilterParent(): CategoryMeta | null {
    if (this.selectedParentCategory !== null && this.selectedParentCategory.subcategories.length > 0) {
      return this.selectedParentCategory;
    }
    if (this.selectedCategory !== null && this.selectedCategory.subcategories.length > 0) {
      return this.selectedCategory;
    }
    return null;
  }

  private isCategoryHighlightedInBar(cat: CategoryMeta): boolean {
    if (this.selectedParentCategory !== null && this.selectedParentCategory.id === cat.id) {
      return true;
    }
    return this.selectedCategory !== null && this.selectedCategory.id === cat.id;
  }

  private hasActiveFilterStrip(): boolean {
    return this.selectedCategory !== null ||
      this.selectedTag.trim().length > 0 ||
      this.sortKey === 'top';
  }

  private isMutedCategoryEmptyHint(): boolean {
    return !this.loadMoreError &&
      !this.hasMore &&
      this.selectedCategory !== null &&
      (this.sortKey === 'new' || this.sortKey === 'unread');
  }

  private categoryVisualColor(cat: CategoryMeta): string {
    return resolveOfficialCategoryVisual(cat.name, cat.slug, cat.colorHex).colorHex;
  }

  private categoryVisualIcon(cat: CategoryMeta): string {
    return resolveOfficialCategoryVisual(cat.name, cat.slug, cat.colorHex).iconName;
  }

  private isPullingOverlayActive(): boolean {
    if (this.topics.length === 0 && this.loading) {
      return false;
    }
    if (this.pullRefreshStatus === RefreshStatus.OverDrag || this.pullRefreshStatus === RefreshStatus.Refresh) {
      return true;
    }
    if (this.pullRefreshStatus === RefreshStatus.Drag) {
      return this.pullDragPastThreshold;
    }
    return (this.refreshing || this.localRefreshing) && this.topics.length > 0;
  }

  private shouldShowPullOrUpToDatePill(): boolean {
    return this.isPullingOverlayActive() || this.refreshUpToDateNotice;
  }

  private isActivelyRefreshingPill(): boolean {
    return this.refreshing || this.localRefreshing || this.pullRefreshStatus === RefreshStatus.Refresh;
  }

  private pullPillLabel(): string {
    if (this.isActivelyRefreshingPill()) {
      return LinDoCopy.REFRESHING;
    }
    if (this.pullRefreshStatus === RefreshStatus.OverDrag) {
      return '松开刷新';
    }
    if (this.pullRefreshStatus === RefreshStatus.Drag) {
      return '下拉刷新';
    }
    return '已是最新';
  }

  private formatPendingCountBanner(): string {
    const label: string = this.pendingNewCount > 99 ? '99+' : this.pendingNewCount.toString();
    if (this.sortKey === 'latest' && this.pendingNewTopicsOnly) {
      return LinDoCopy.format(LinDoCopy.NEW_CREATED_TOPICS_BANNER, [label]);
    }
    if (this.sortKey === 'new') {
      return LinDoCopy.format(LinDoCopy.NEW_TOPICS_BANNER, [label]);
    }
    if (this.sortKey === 'unread') {
      return LinDoCopy.format(LinDoCopy.NEW_UNREAD_BANNER, [label]);
    }
    return LinDoCopy.format(LinDoCopy.NEW_DYNAMIC_BANNER, [label]);
  }

  private formatRateLimitWait(): string {
    const secs: number = this.rateLimitRemainSecs;
    if (secs >= 3600) {
      const h: number = Math.floor(secs / 3600);
      const m: number = Math.floor((secs % 3600) / 60);
      return m > 0 ? (h.toString() + ' 小时 ' + m.toString() + ' 分') : (h.toString() + ' 小时');
    }
    if (secs >= 60) {
      const m: number = Math.floor(secs / 60);
      const s: number = secs % 60;
      return s > 0 ? (m.toString() + ' 分 ' + s.toString() + ' 秒') : (m.toString() + ' 分钟');
    }
    return secs.toString() + ' 秒';
  }

  private dismissFilters(): void {
    if (this.categoryBarExpanded || this.tagBarExpanded) {
      this.runSafeAnimateTo(200, () => {
        this.categoryBarExpanded = false;
        this.onSetTagBar(false);
      });
    }
  }

  private toggleFilter(tags: boolean): void {
    const open: boolean = tags ? !this.tagBarExpanded : !this.categoryBarExpanded;
    this.filterScrollVp = 0;
    this.runSafeAnimateTo(200, () => {
      this.categoryBarExpanded = !tags && open;
      this.onSetTagBar(tags && open);
    });
  }

  private onFocusScrollAutoHideChanged(): void {
    this.focusScrollAccumVp = 0;
    if (!this.focusScrollAutoHide && this.focusHeaderHidden) {
      this.focusHeaderHidden = false;
      this.onFocusChromeVisibleChange(true);
    }
  }

  private isFocusHeaderHidden(): boolean {
    return this.focusScrollAutoHide &&
      this.focusHeaderHidden &&
      this.topics.length > 0 &&
      !this.categoryBarExpanded &&
      !this.tagBarExpanded;
  }

  private handleFilterScroll(offset: number, source: ScrollSource): void {
    const isUserInput: boolean =
      source === ScrollSource.DRAG ||
      source === ScrollSource.OTHER_USER_INPUT ||
      source === ScrollSource.SCROLL_BAR;
    if (!isUserInput) {
      return;
    }
    if (this.categoryBarExpanded || this.tagBarExpanded) {
      this.filterScrollVp = Math.max(0, this.filterScrollVp + offset);
      if (this.getUIContext().vp2px(this.filterScrollVp) > 24) {
        this.dismissFilters();
      }
      return;
    }
    if (this.focusScrollAutoHide && Math.abs(offset) > 0.5) {
      if ((offset > 0 && this.focusScrollAccumVp < 0) || (offset < 0 && this.focusScrollAccumVp > 0)) {
        this.focusScrollAccumVp = 0;
      }
      this.focusScrollAccumVp += offset;
      if (this.focusScrollAccumVp > 28 && !this.focusHeaderHidden && this.lastFirstVisibleIdx > 0) {
        this.focusHeaderHidden = true;
        this.focusScrollAccumVp = 0;
        this.onFocusChromeVisibleChange(false);
      } else if (this.focusScrollAccumVp < -22 && this.focusHeaderHidden) {
        this.focusHeaderHidden = false;
        this.focusScrollAccumVp = 0;
        this.onFocusChromeVisibleChange(true);
      }
    }
  }

  private handleScrollIndex(startIdx: number, endIdx: number): void {
    this.lastFirstVisibleIdx = startIdx;
    if (startIdx === 0 && this.focusHeaderHidden) {
      this.focusHeaderHidden = false;
      this.focusScrollAccumVp = 0;
      this.onFocusChromeVisibleChange(true);
    }
    const bodyLen: number = this.getBodyTopics().length;
    if (this.loadMoreError && bodyLen > 6 && endIdx < bodyLen - 4) {
      this.onClearLoadMoreError();
    }
    if (this.hasMore && !this.loading && !this.refreshing && !this.loadMoreError && bodyLen > 0 && endIdx >= bodyLen - 3) {
      this.onLoadMore();
    }
  }

  private updateHeaderHeight(size: SizeOptions): void {
    const h: number = Number(size.height);
    if (Number.isFinite(h) && h > 40 && Math.abs(h - this.headerHeightVp) > 1) {
      this.headerHeightVp = h;
    }
  }

  private pageBackground(): string {
    return this.isWideSplit ? this.palette.feedSurface : this.palette.cardSurface;
  }

  private headerFrostedBg(): string {
    if (this.palette.isLightweight) {
      return this.palette.cardSurface;
    }
    return withHexAlpha(this.pageBackground(), this.palette.isDark ? 'CC' : 'D4');
  }

  private glassPillBg(): string {
    return this.palette.isLightweight ? this.palette.elevatedCardSurface : (this.palette.isDark ? '#C7101217' : '#CCFAFBFD');
  }

  private glassPillBorder(): string {
    return this.palette.isDark ? '#42969CA8' : '#294F5665';
  }

  private pressedSurfaceBg(): string {
    return this.palette.isDark ? '#1A1E28' : '#E9ECF1';
  }

  private runSafeAnimateTo(durationMs: number, updater: () => void): void {
    if (!this.enableAnimations || durationMs <= 0) {
      updater();
      return;
    }
    try {
      this.getUIContext().animateTo({ duration: durationMs, curve: Curve.FastOutSlowIn }, updater);
    } catch (_err) {
      updater();
    }
  }

  private panelTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.OPACITY
      .animation({ duration: 200, curve: Curve.FastOutSlowIn })
      .combine(TransitionEffect.translate({ y: -10 }));
  }

  private capsuleTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.OPACITY
      .animation({ duration: 200, curve: Curve.FastOutSlowIn })
      .combine(TransitionEffect.translate({ y: -12 }))
      .combine(TransitionEffect.scale({ x: 0.94, y: 0.94 }));
  }

  private unreadDotTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    const disappear: TransitionEffect = TransitionEffect.OPACITY
      .animation({ duration: 850, curve: Curve.FastOutSlowIn })
      .combine(TransitionEffect.scale({ x: 0.85, y: 0.85 }));
    return TransitionEffect.asymmetric(TransitionEffect.IDENTITY, disappear).combine(TransitionEffect.IDENTITY);
  }

  private isAuthOrPermissionErrorText(msg: string): boolean {
    const lower: string = msg.toLowerCase();
    return msg.includes('登录') || msg.includes('权限') || msg.includes('受限') || msg.includes('等级') ||
      lower.includes('401') || lower.includes('403') || lower.includes('trust level');
  }

  private isGuestLoginRequiredError(): boolean {
    return !this.challengeRequired && !this.isLoggedIn && this.isAuthOrPermissionErrorText(this.errorMessage);
  }

  private isTrustLevelRestrictedError(): boolean {
    return !this.challengeRequired && this.isLoggedIn && this.isAuthOrPermissionErrorText(this.errorMessage);
  }

  private emptyStateErrorIcon(): string {
    if (this.challengeRequired) {
      return 'ShieldCheck';
    }
    if (this.isGuestLoginRequiredError() || this.isTrustLevelRestrictedError()) {
      return 'FaLock';
    }
    return 'InfoCircle';
  }

  private emptyStateErrorActionLabel(): string {
    if (this.challengeRequired) {
      return LinDoCopy.GO_VERIFY;
    }
    if (this.isGuestLoginRequiredError()) {
      return LinDoCopy.GO_LOGIN;
    }
    if (this.isTrustLevelRestrictedError()) {
      return '';
    }
    return LinDoCopy.RETRY;
  }

  private emptyStateErrorActionIcon(): string {
    if (this.challengeRequired) {
      return 'ShieldCheck';
    }
    if (this.isGuestLoginRequiredError() || this.isTrustLevelRestrictedError()) {
      return '';
    }
    return 'Refresh';
  }

  private topicItemKey(topic: TopicSummary, idx: number): string {
    return this.topicItemKeyForLength(topic, this.isLastBodyTopic(idx));
  }

  private topicItemKeyForLength(topic: TopicSummary, isLast: boolean): string {
    return topic.id.toString() + '_' +
      topic.title + '_' +
      topic.lastReadPostNumber.toString() + '_' +
      topic.unreadPosts.toString() + '_' +
      (topic.unseen ? '1' : '0') + '_' +
      topic.postsCount.toString() + '_' +
      topic.likeCount.toString() + '_' +
      topic.views.toString() + '_' +
      topic.replyCount.toString() + '_' +
      (topic.hasAcceptedAnswer ? 's' : 'n') + '_' +
      topic.categoryName + '_' +
      (isLast ? 'L' : 'M');
  }

  @Builder
  private categoryOption(cat: CategoryMeta | null, selected: boolean) {
    Row({ space: 5 }) {
      if (cat !== null) {
        LinDoIcon({ name: this.categoryVisualIcon(cat), sizeVp: 12.5, color: this.categoryVisualColor(cat) })
        if (cat.readRestricted) {
          LinDoIcon({ name: 'FaLock', sizeVp: 10, color: selected ? this.palette.activeChipText : this.palette.inkTertiary })
        }
      }
      Text(cat === null ? LinDoCopy.ALL_LABEL : cat.name)
        .fontSize(12.5).fontWeight(selected ? 600 : FontWeight.Medium)
        .fontColor(selected ? this.palette.activeChipText : this.palette.inkSecondary)
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
    }
    .constraintSize({ minHeight: 30, maxWidth: '100%' })
    .padding({ left: cat === null ? 11 : 9, right: cat === null ? 11 : 9, top: 5, bottom: 5 })
    .borderRadius(this.palette.isLightweight ? 0 : 16)
    .backgroundColor(selected ? this.palette.tonalPill : this.palette.cardSurface)
    .border({ width: 0.5, color: selected ? withHexAlpha(this.palette.brandGold, '59') : this.palette.hairline })
    .accessibilityDescription(selected ? '已选中' : '')
    .onClick(() => {
      if (cat === null || this.selectedCategory?.id === cat.id) {
        this.onSelectCategory(null, null);
      } else {
        this.onSelectCategory(cat, cat.subcategories.length > 0 ? cat : null);
      }
      this.dismissFilters();
    })
  }

  @Builder
  private renderRateLimitBanner() {
    if (this.rateLimitRemainSecs > 0) {
      Column({ space: 0 }) {
        Row({ space: 8 }) {
          LinDoIcon({
            name: 'AlertTriangle',
            sizeVp: 15,
            color: this.palette.isDark ? '#FBBF24' : '#D97706'
          })
          Text('站点要求等待，请 ' + this.formatRateLimitWait() + ' 后再试')
            .fontSize(12.2)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.isDark ? '#FBBF24' : '#D97706')
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 8, bottom: 8 })
        .backgroundColor(this.palette.isDark ? '#24FBBF24' : '#1AD97706')
        .alignItems(VerticalAlign.Center)

        Divider().color(this.palette.hairline).strokeWidth(0.5)
      }
      .width('100%')
    }
  }

  @Builder
  private emptyRefreshBuilder() {
    Row().width(1).height(1)
  }

  @Builder
  private renderPinnedGroup() {
    Column({ space: 0 }) {
      if (!this.pinnedTopicsExpanded || this.getAllPinnedTopics().length === 1) {
        // 折叠态单行置顶栏（v1.1.59 中性极简标签，去高亮蓝底）
        Row({ space: 8 }) {
          Row({ space: 3.5 }) {
            LinDoIcon({ name: 'PinFilled', sizeVp: 10.5, color: this.palette.inkSecondary })
            Text(this.getAllPinnedTopics().length > 1 ? (this.getAllPinnedTopics().length.toString() + ' ' + LinDoCopy.PINNED_BADGE) : LinDoCopy.PINNED_BADGE)
              .fontSize(11)
              .fontWeight(600)
              .fontColor(this.palette.inkSecondary)
          }
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(this.palette.isLightweight ? 0 : 5)
          .backgroundColor(this.palette.subtleSurface)
          .border({ width: 0.5, color: this.palette.hairline })
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            const list: TopicSummary[] = this.getAllPinnedTopics();
            if (list.length > 1) {
              this.runSafeAnimateTo(220, () => {
                this.pinnedTopicsExpanded = true;
              });
            } else if (list.length === 1) {
              this.onOpenTopic(list[0]);
            }
          })

          Row({ space: 6 }) {
            Text(this.getAllPinnedTopics()[0].title)
              .fontSize((this.isCompact ? 13 : 13.6) * this.chromeScale())
              .fontWeight(FontWeight.Medium)
              .fontColor(
                this.selectedTopicId === this.getAllPinnedTopics()[0].id
                  ? this.palette.inkPrimary
                  : this.palette.inkSecondary
              )
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .flexShrink(1)

            if (this.isTopicUnread(this.getAllPinnedTopics()[0])) {
              Row()
                .width(6)
                .height(6)
                .borderRadius(this.palette.isLightweight ? 0 : 3)
                .backgroundColor(this.palette.brandGold)
                .flexShrink(0)
                .transition(this.unreadDotTransition())
            }
          }
          .layoutWeight(1)
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            const list: TopicSummary[] = this.getAllPinnedTopics();
            if (list.length > 0) {
              this.onOpenTopic(list[0]);
            }
          })

          if (this.getAllPinnedTopics().length > 1) {
            Stack({ alignContent: Alignment.Center }) {
              LinDoIcon({ name: 'ChevronDown', sizeVp: 14, color: this.palette.inkTertiary })
            }
            .width(28)
            .height(28)
            .borderRadius(14)
            .onClick(() => {
              this.runSafeAnimateTo(220, () => {
                this.pinnedTopicsExpanded = true;
              });
            })
          } else {
            LinDoIcon({ name: 'ChevronRight', sizeVp: 14, color: this.palette.inkTertiary })
              .onClick(() => {
                const list: TopicSummary[] = this.getAllPinnedTopics();
                if (list.length > 0) {
                  this.onOpenTopic(list[0]);
                }
              })
          }
        }
        .width('100%')
        .padding({
          left: 16,
          right: this.getAllPinnedTopics().length > 1 ? 12 : 16,
          top: this.isCompact ? 7 : 9,
          bottom: this.isCompact ? 7 : 9
        })
        .backgroundColor(this.pageBackground())
        .alignItems(VerticalAlign.Center)
      } else {
        // 展开态：完整展示全部 N 条置顶（不截断）+「收起置顶」
        Column({ space: 0 }) {
          ForEach(this.getAllPinnedTopics(), (pinItem: TopicSummary, pIdx: number) => {
            Column({ space: 0 }) {
              Row({ space: 8 }) {
                Row({ space: 3 }) {
                  LinDoIcon({ name: 'PinFilled', sizeVp: 10, color: this.palette.inkSecondary })
                  Text(LinDoCopy.PINNED_BADGE)
                    .fontSize(10.5)
                    .fontWeight(600)
                    .fontColor(this.palette.inkSecondary)
                }
                .padding({ left: 5.5, right: 5.5, top: 1.5, bottom: 1.5 })
                .borderRadius(this.palette.isLightweight ? 0 : 4)
                .backgroundColor(this.palette.subtleSurface)
                .border({ width: 0.5, color: this.palette.hairline })
                .alignItems(VerticalAlign.Center)
                .flexShrink(0)

                Row({ space: 6 }) {
                  Text(pinItem.title)
                    .fontSize((this.isCompact ? 13.2 : 13.8) * this.chromeScale())
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.inkPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .flexShrink(1)

                  if (this.isTopicUnread(pinItem)) {
                    Row()
                      .width(6)
                      .height(6)
                      .borderRadius(this.palette.isLightweight ? 0 : 3)
                      .backgroundColor(this.palette.brandGold)
                      .flexShrink(0)
                      .transition(this.unreadDotTransition())
                  }
                }
                .layoutWeight(1)
                .alignItems(VerticalAlign.Center)

                Text(formatCompactNumber(this.repliesOf(pinItem)) + ' 回复')
                  .fontSize(11.5)
                  .fontColor(this.palette.inkTertiary)
                  .maxLines(1)
                  .flexShrink(0)
              }
              .width('100%')
              .padding({
                left: 16,
                right: 16,
                top: this.isCompact ? 8 : 10,
                bottom: this.isCompact ? 8 : 10
              })
              .backgroundColor(
                this.selectedTopicId === pinItem.id
                  ? withHexAlpha(this.palette.subtleSurface, 'B8')
                  : this.pageBackground()
              )
              .stateStyles({
                normal: {
                  .opacity(1.0)
                },
                pressed: {
                  .opacity(0.68)
                }
              })
              .alignItems(VerticalAlign.Center)
              .onClick(() => {
                this.onOpenTopic(pinItem);
              })

              if (pIdx < this.getAllPinnedTopics().length - 1) {
                Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 16, right: 16 })
              }
            }
          }, (pinItem: TopicSummary, pIdx: number) => 'pin_exp_' + pinItem.id.toString() + '_' +
            pinItem.title + '_' + pinItem.postsCount.toString() + '_' +
            pinItem.lastReadPostNumber.toString() + '_' + pinItem.unreadPosts.toString() + '_' +
            (pinItem.unseen ? '1' : '0') + '_' + (pIdx === this.getAllPinnedTopics().length - 1 ? 'l' : 'm'))

          Row({ space: 4 }) {
            LinDoIcon({ name: 'ChevronUp', sizeVp: 13.5, color: this.palette.inkTertiary })
            Text('收起置顶')
              .fontSize(11.5)
              .fontColor(this.palette.inkTertiary)
          }
          .width('100%')
          .constraintSize({ minHeight: 32 })
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .backgroundColor(this.pageBackground())
          .onClick(() => {
            this.runSafeAnimateTo(220, () => {
              this.pinnedTopicsExpanded = false;
            });
          })
        }
        .width('100%')
        .transition(this.panelTransition())
      }

      Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 16, right: 16 })
    }
    .width('100%')
  }

  @Builder
  private renderFloatingFeedCapsule() {
    if (this.shouldShowPullOrUpToDatePill()) {
      Row({ space: 6 }) {
        LinDoMascot({
          state: this.isPullingOverlayActive() ? 'refreshing' : 'end',
          sizeVp: 22,
          compact: true,
          animate: this.isPullingOverlayActive(),
          enableAnimations: this.enableAnimations,
          appIconArtwork: this.appIconArtwork,
          isDark: this.palette.isDark
        })
        Text(this.pullPillLabel())
          .fontSize(12)
          .fontWeight(600)
          .fontColor(this.palette.inkPrimary)
          .maxLines(1)
        if (this.isActivelyRefreshingPill()) {
          LinDoWaveDots({
            colorHex: this.palette.inkSecondary,
            dotSizeVp: 3.5,
            enableAnimations: this.enableAnimations
          })
        }
      }
      .height(38)
      .padding({ left: 14, right: 14 })
      .borderRadius(19)
      .attributeModifier(new TitleGlass(this.palette, this.glassPillBg(),
        { width: 0.65, color: this.glassPillBorder() },
        { radius: 14, color: this.palette.isDark ? '#55000000' : '#1A0F172A', offsetX: 0, offsetY: 4 }, false, false))
      .alignItems(VerticalAlign.Center)
      .margin({ top: 8 })
      .hitTestBehavior(HitTestMode.None)
      .transition(this.capsuleTransition())
    } else if (this.scrolledRefreshErrorBanner) {
      Row({ space: 6 }) {
        LinDoIcon({ name: 'AlertTriangle', sizeVp: 13.5, color: this.palette.dangerText })
        Text('刷新失败，已保留原列表')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.inkPrimary)
          .maxLines(1)
      }
      .height(32)
      .padding({ left: 13, right: 13 })
      .borderRadius(this.palette.isLightweight ? 0 : 16)
      .attributeModifier(new TitleGlass(this.palette, this.glassPillBg(),
        { width: 0.65, color: this.glassPillBorder() },
        { radius: 14, color: this.palette.isDark ? '#55000000' : '#1A0F172A', offsetX: 0, offsetY: 4 },
        false, false))
      .alignItems(VerticalAlign.Center)
      .margin({ top: 6 })
      .hitTestBehavior(HitTestMode.None)
      .transition(this.capsuleTransition())
    } else if (this.pendingNewCount > 0 && !this.loading && !this.refreshing) {
      Row({ space: 5.5 }) {
        LinDoIcon({ name: 'Refresh', sizeVp: 13, color: this.palette.brandGold })
        Text(this.formatPendingCountBanner())
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.brandGold)
          .maxLines(1)
      }
      .height(30)
      .padding({ left: 13.5, right: 13.5 })
      .borderRadius(15)
      .attributeModifier(new TitleGlass(this.palette, this.glassPillBg(),
        { width: 0.65, color: this.glassPillBorder() },
        { radius: 14, color: this.palette.isDark ? '#55000000' : '#1A0F172A', offsetX: 0, offsetY: 4 },
        false, false))
      .alignItems(VerticalAlign.Center)
      .margin({ top: 6 })
      .stateStyles({
        normal: {
          .opacity(1.0)
        },
        pressed: {
          .opacity(0.76)
        }
      })
      .onClick(() => {
        this.scrollFeedToTop(this.enableAnimations);
        this.onApplyPendingNewTopics();
      })
      .transition(this.capsuleTransition())
    }
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      // 主体帖子流（保留 initialized 冷启动门控，杜绝首帧闪现空态「刷新」占位）
      if ((this.loading || !this.initialized) && this.topics.length === 0 && this.errorMessage.length === 0 && !this.challengeRequired) {
        Column() {
          LinDoLoadingIndicator({
            label: LinDoCopy.LOADING,
            palette: this.palette,
            enableAnimations: this.enableAnimations,
            compact: false,
            appIconArtwork: this.appIconArtwork
          })
        }
        .width('100%')
        .height('100%')
        .padding({ top: this.headerHeightVp + 24, bottom: this.bottomClearanceVp })
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else if ((this.errorMessage.length > 0 || this.challengeRequired) && this.topics.length === 0) {
        Refresh({ refreshing: $$this.localRefreshing, builder: this.emptyRefreshBuilder() }) {
          Scroll() {
            Column({ space: 10 }) {
              this.renderRateLimitBanner()
              LinDoStatusNotice({
                message: this.errorMessage.length > 0 ? this.errorMessage : '需要完成站点安全验证',
                iconName: this.emptyStateErrorIcon(),
                actionLabel: this.emptyStateErrorActionLabel(),
                actionIconName: this.emptyStateErrorActionIcon(),
                emphasizeAction: this.challengeRequired || this.isGuestLoginRequiredError(),
                showAction: !this.isTrustLevelRestrictedError(),
                secondaryActionLabel: this.challengeRequired ? LinDoCopy.RETRY : '',
                secondaryActionIconName: this.challengeRequired ? 'Refresh' : '',
                palette: this.palette,
                compact: false,
                onAction: () => {
                  if (this.challengeRequired) {
                    this.onTriggerVerify();
                  } else if (this.isGuestLoginRequiredError()) {
                    this.onRequireLogin();
                  } else {
                    this.onRefresh();
                  }
                },
                onSecondaryAction: () => {
                  this.onRefresh();
                }
              })

              if (this.challengeRequired && this.loopHintVisible) {
                VerificationInlineStatus({
                  palette: this.palette,
                  message: '当前网络出口近期频繁触发站点安全检查',
                  showRetry: false,
                  showLoopHint: true,
                  onVerify: () => {
                    this.onTriggerVerify();
                  },
                  onRetry: () => {
                    this.onRefresh();
                  },
                  onOpenGuideUrl: (url: string) => {
                    this.onOpenGuideUrl(url);
                  },
                  onDismissLoopHint: () => {
                    this.onDismissLoopHint();
                  }
                })
              } else if (
                !this.isGuestLoginRequiredError() &&
                !this.isTrustLevelRestrictedError()
              ) {
                Column({ space: 8 }) {
                  InPlaceNetworkSwitchStrip({
                    errorMessage: this.errorMessage,
                    rateLimitRemainSecs: this.rateLimitRemainSecs,
                    challengeRequired: this.challengeRequired,
                    echRoutingMode: this.echRoutingMode,
                    compact: false,
                    palette: this.palette,
                    onSwitchModeAndRetry: (nextMode: string) => {
                      this.onSwitchNetworkModeAndRetry(nextMode);
                    }
                  })
                  Row({ space: 8 }) {
                    Text(this.networkTestRunning ? '测试中…' : '测试连接')
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.brandGold)
                      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                      .borderRadius(6)
                      .backgroundColor(withHexAlpha(this.palette.brandGold, '18'))
                      .onClick(() => {
                        if (!this.networkTestRunning) {
                          this.onTestConnection();
                        }
                      })
                  }
                  if (this.networkTestResult.trim().length > 0) {
                    Text(this.networkTestResult.trim())
                      .fontSize(11.5)
                      .fontColor(this.palette.inkSecondary)
                      .textAlign(TextAlign.Center)
                  }
                }
                .padding({ left: 16, right: 16, top: 4 })
                .alignItems(HorizontalAlign.Center)
              }
            }
            .width('100%')
            .constraintSize({ minHeight: '100%' })
            .padding({ top: this.headerHeightVp + 24, bottom: this.bottomClearanceVp })
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
          }
          .width('100%')
          .height('100%')
          .friction(HARMONY_LIST_FRICTION)
          .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        }
        .pullDownRatio(HARMONY_REFRESH_PULL_DOWN_RATIO)
        .refreshOffset(HARMONY_REFRESH_OFFSET_VP)
        .pullToRefresh(true)
        .onOffsetChange((offset: number) => {
          this.updatePullOffset(offset);
        })
        .onStateChange((status: RefreshStatus) => {
          this.pullRefreshStatus = status;
          if (status === RefreshStatus.Inactive || status === RefreshStatus.Done) {
            this.pullDragPastThreshold = false;
          }
        })
        .onRefreshing(() => {
          this.handlePullRefreshing();
        })
        .width('100%')
        .height('100%')
      } else if (this.topics.length === 0) {
        Refresh({ refreshing: $$this.localRefreshing, builder: this.emptyRefreshBuilder() }) {
          Scroll() {
            Column({ space: 8 }) {
              this.renderRateLimitBanner()
              LinDoEmptyState({
                message: this.loadMoreError && this.loadMoreErrorMessage.trim().length > 0
                  ? this.loadMoreErrorMessage
                  : (this.sortKey === 'top' && this.topPeriod === 'custom' && this.customTopRangeConfig === null
                    ? '选择上方日期区间并点击「应用」查询热榜'
                    : (this.isMutedCategoryEmptyHint()
                      ? ('该版块可能未纳入「' + (this.sortKey === 'new' ? '新帖' : '未读') + '」提醒，暂无符合条件的话题')
                      : LinDoCopy.EMPTY_TOPICS)),
                actionLabel: this.loadMoreError
                  ? LinDoCopy.RETRY
                  : (this.hasMore
                    ? '继续加载'
                    : (this.isMutedCategoryEmptyHint()
                      ? '按最新发布查看该版块'
                      : (this.sortKey === 'top' && this.topPeriod === 'custom' && this.customTopRangeConfig === null ? '' : LinDoCopy.REFRESH))),
                palette: this.palette,
                enableAnimations: this.enableAnimations,
                onAction: () => {
                  if (this.loadMoreError || this.hasMore) {
                    this.onLoadMore();
                  } else if (this.isMutedCategoryEmptyHint()) {
                    this.onSwitchCategoryToLatestCreated();
                  } else if (!(this.sortKey === 'top' && this.topPeriod === 'custom' && this.customTopRangeConfig === null)) {
                    this.onRefresh();
                  }
                }
              })
            }
            .width('100%')
            .constraintSize({ minHeight: '100%' })
            .padding({ top: this.headerHeightVp + 24, bottom: this.bottomClearanceVp })
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
          }
          .width('100%')
          .height('100%')
          .friction(HARMONY_LIST_FRICTION)
          .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        }
        .pullDownRatio(HARMONY_REFRESH_PULL_DOWN_RATIO)
        .refreshOffset(HARMONY_REFRESH_OFFSET_VP)
        .pullToRefresh(true)
        .onOffsetChange((offset: number) => {
          this.updatePullOffset(offset);
        })
        .onStateChange((status: RefreshStatus) => {
          this.pullRefreshStatus = status;
          if (status === RefreshStatus.Inactive || status === RefreshStatus.Done) {
            this.pullDragPastThreshold = false;
          }
        })
        .onRefreshing(() => {
          this.handlePullRefreshing();
        })
        .width('100%')
        .height('100%')
      } else {
        Refresh({ refreshing: $$this.localRefreshing, builder: this.emptyRefreshBuilder() }) {
          List({ space: 0, scroller: this.listScroller }) {
            ListItem() {
              Column().height(this.headerHeightVp + 2)
            }

            if ((this.challengeRequired || this.errorMessage.length > 0) && !this.loading) {
              ListItem() {
                Column({ space: 0 }) {
                  if (this.challengeRequired) {
                    VerificationInlineStatus({
                      palette: this.palette,
                      message: this.errorMessage.length > 0 ? this.errorMessage : '部分请求需要安全确认，可继续浏览已加载内容',
                      showRetry: true,
                      showLoopHint: this.loopHintVisible,
                      onVerify: () => {
                        this.onTriggerVerify();
                      },
                      onRetry: () => {
                        this.onRefresh();
                      },
                      onOpenGuideUrl: (url: string) => {
                        this.onOpenGuideUrl(url);
                      },
                      onDismissLoopHint: () => {
                        this.onDismissLoopHint();
                      }
                    })
                  } else {
                    Row() {
                      LinDoLoadFailure({
                        message: this.errorMessage,
                        actionLabel: LinDoCopy.RETRY,
                        palette: this.palette,
                        compact: true,
                        challengeRequired: false,
                        isGuestLogin: this.isGuestLoginRequiredError(),
                        echRoutingMode: this.echRoutingMode,
                        rateLimitRemainSecs: this.rateLimitRemainSecs,
                        enableNetworkSwitch: true,
                        onRetry: () => {
                          this.onRefresh();
                        },
                        onRequireLogin: () => {
                          this.onRequireLogin();
                        },
                        onSwitchModeAndRetry: (nextMode: string) => {
                          this.onSwitchNetworkModeAndRetry(nextMode);
                        }
                      })
                    }
                    .width('100%')
                    .padding({ left: 4, right: 4, top: 2, bottom: 2 })
                  }
                  Divider().color(this.palette.hairline).strokeWidth(0.5)
                }
                .width('100%')
                .backgroundColor(this.pageBackground())
              }
            }

            if (this.rateLimitRemainSecs > 0) {
              ListItem() {
                this.renderRateLimitBanner()
              }
            }

            if (this.mutedCategoryNewFallback && this.sortKey === 'new' && this.selectedCategory !== null) {
              ListItem() {
                Row({ space: 6 }) {
                  LinDoIcon({ name: 'InfoCircle', sizeVp: 13, color: this.palette.inkTertiary })
                  Text('该版块可能未纳入新帖提醒，已为你按最新发布展示')
                    .fontSize(12)
                    .fontColor(this.palette.inkSecondary)
                    .layoutWeight(1)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .width('100%')
                .padding({ left: 16, right: 16, top: 7, bottom: 7 })
                .backgroundColor(this.palette.subtleSurface)
                .border({ width: { bottom: 0.5 }, color: this.palette.hairline })
                .alignItems(VerticalAlign.Center)
              }
            }

            if (this.activeAnnouncement !== null &&
              this.activeAnnouncement.active &&
              this.activeAnnouncement.display === 'banner') {
              ListItem() {
                Row() {
                  AppAnnouncementBannerCard({
                    palette: this.palette,
                    info: this.activeAnnouncement,
                    onOpenTopic: (tid: number) => {
                      this.onOpenAnnouncementTopic(tid);
                    },
                    onDismiss: (id: string) => {
                      this.onDismissAnnouncement(id);
                    }
                  })
                }
                .width('100%')
                .padding({ left: 12, right: 12, top: 6, bottom: 4 })
              }
            }

            if (this.getAllPinnedTopics().length > 0) {
              ListItem() {
                this.renderPinnedGroup()
              }
            }

            LazyForEach(this.bodyDataSource, (entry: FeedBodyRowEntry) => {
              ListItem() {
                TopicRow({
                  topic: entry.topic,
                  palette: this.palette,
                  fontScale: this.fontScale,
                  selected: entry.topic.id === this.selectedTopicId,
                  isCompact: this.isCompact,
                  isWideSplit: this.isWideSplit,
                  showDivider: entry.showDivider,
                  showExcerpt: this.sortKey === 'follow' || this.showFeedTopicExcerpt,
                  showCreatedTime: this.showFeedCreatedTime,
                  showBookmarkBadge: this.showFeedBookmarkBadge,
                  isVisitedRead: this.isVisited(entry.topic.id),
                  enableAnimations: this.enableAnimations,
                  scrollScope: 'feed',
                  onOpenTopic: (t: TopicSummary) => {
                    this.onOpenTopic(t);
                  },
                  onInspectUser: (uname: string) => {
                    this.onInspectUser(uname);
                  }
                })
                .id('home_topic_' + entry.topic.id.toString())
              }
            }, (entry: FeedBodyRowEntry) => entry.renderKey)

            ListItem() {
              LinearPulseLoadingFooter({
                loading: this.hasMore && this.loading && !this.refreshing,
                atEnd: !this.hasMore && !this.loadMoreError && this.topics.length > 0,
                hasMore: this.hasMore,
                isError: this.loadMoreError,
                errorText: this.loadMoreErrorMessage,
                challengeRequired: this.challengeRequired,
                palette: this.palette,
                enableAnimations: this.enableAnimations,
                appIconArtwork: this.appIconArtwork,
                onLoadMore: () => {
                  this.onLoadMore();
                },
                onVerify: () => {
                  this.onTriggerVerify();
                }
              })
            }

            ListItem() {
              Column().height(this.bottomClearanceVp)
            }
          }
          .width('100%')
          .height('100%')
          .friction(HARMONY_LIST_FRICTION)
          .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
          .cachedCount(HARMONY_LIST_CACHED_COUNT)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .onWillScroll((offset: number, _state: ScrollState, source: ScrollSource) => {
            this.handleFilterScroll(offset, source);
          })
          .onScrollStart(() => { this.setFeedScrolling(true); })
          .onScrollStop(() => { this.setFeedScrolling(false); })
          .onScrollIndex((start: number, end: number) => {
            this.handleScrollIndex(start, end);
          })
        }
        .pullDownRatio(HARMONY_REFRESH_PULL_DOWN_RATIO)
        .refreshOffset(HARMONY_REFRESH_OFFSET_VP)
        .pullToRefresh(true)
        .onOffsetChange((offset: number) => {
          this.updatePullOffset(offset);
        })
        .onStateChange((status: RefreshStatus) => {
          this.pullRefreshStatus = status;
          if (status === RefreshStatus.Inactive || status === RefreshStatus.Done) {
            this.pullDragPastThreshold = false;
          }
        })
        .onRefreshing(() => {
          this.handlePullRefreshing();
        })
        .width('100%')
        .height('100%')
      }

      Column() {
        Stack({ alignContent: Alignment.TopStart }) {
          GlassTitleBar({
            palette: this.palette,
            heightVp: this.headerHeightVp,
            surfaceColor: this.headerFrostedBg(),
            surfaceBorder: { width: { bottom: 0.5 }, color: withHexAlpha(this.palette.hairline, this.palette.isDark ? 'C7' : 'D9') },
            surfaceShadow: { radius: 8, color: this.palette.isDark ? '#26000000' : '#0D0F172A', offsetX: 0, offsetY: 2 }
          })
          Column({ space: 0 }) {
            // Row 1: 品牌字标 + 搜索圆按钮 + 铃铛（仅登录可见）+ 头像/无框登录
            Row({ space: 0 }) {
              Row() {
                LinDoBrandWordmark({
                  palette: this.palette,
                  fontSizeVp: 24.5,
                  showIcon: true,
                  iconSizeVp: 35,
                  showMotto: this.showHomeMotto,
                  appIconArtwork: this.appIconArtwork,
                  hideMascot: this.hideMascot
                })
              }
              .layoutWeight(1)
              .clip(true)
              .onClick(() => {
                this.scrollFeedToTop(this.enableAnimations);
                this.onRefresh();
              })

              Column().width(4)

              Stack({ alignContent: Alignment.TopEnd }) {
                Stack({ alignContent: Alignment.Center }) {
                  LinDoIcon({
                    name: 'Pin',
                    sizeVp: 18.5,
                    color: this.pinnedTopicCount > 0 ? this.palette.brandGold : this.palette.inkPrimary
                  })
                }
                .width(40)
                .height(40)
                if (this.pinnedTopicCount > 0) {
                  Row()
                    .width(5)
                    .height(5)
                    .borderRadius(this.palette.isLightweight ? 0 : 2.5)
                    .backgroundColor(this.palette.brandGold)
                    .margin({ top: 8, right: 8 })
                }
              }
              .width(40)
              .height(40)
              .borderRadius(this.palette.isLightweight ? 0 : 20)
              .stateStyles({
                normal: {
                  .opacity(1.0)
                },
                pressed: {
                  .opacity(0.65)
                }
              })
              .accessibilityText('固定帖子，' + this.pinnedTopicCount.toString() + ' 个')
              .onClick(() => {
                this.onOpenPinnedTopics();
              })

              Stack({ alignContent: Alignment.Center }) {
                LinDoIcon({
                  name: 'Search',
                  sizeVp: 18.5,
                  color: this.palette.inkPrimary
                })
              }
              .width(40)
              .height(40)
              .borderRadius(this.palette.isLightweight ? 0 : 20)
              .stateStyles({
                normal: {
                  .opacity(1.0)
                },
                pressed: {
                  .opacity(0.65)
                }
              })
              .id('home_global_search')
              .accessibilityText('全站搜索')
              .onClick(() => {
                this.onOpenSearch();
              })

              if (this.isLoggedIn && this.currentUser !== null) {
                Stack({ alignContent: Alignment.TopEnd }) {
                  Stack({ alignContent: Alignment.Center }) {
                    LinDoIcon({ name: 'Bell', sizeVp: 18.5, color: this.palette.inkPrimary })
                  }
                  .width(40)
                  .height(40)
                  if (this.hasBellUnread()) {
                    Row()
                      .width(7.5)
                      .height(7.5)
                      .borderRadius(this.palette.isLightweight ? 0 : 3.75)
                      .backgroundColor('#D92D3F')
                      .margin({ top: 7, right: 7 })
                  }
                }
                .width(40)
                .height(40)
                .borderRadius(this.palette.isLightweight ? 0 : 20)
                .stateStyles({
                  normal: {
                    .opacity(1.0)
                  },
                  pressed: {
                    .opacity(0.65)
                  }
                })
                .accessibilityText('通知')
                .onClick(() => {
                  this.onOpenMessages();
                })

                Column().width(4)

                SmartAvatar({
                  avatarTemplate: this.currentUser.avatarTemplate,
                  animatedAvatar: this.currentUser.animatedAvatar,
                  motionEnabled: this.enableAnimations,
                  username: this.currentUser.username,
                  primaryGroupName: this.currentUser.primaryGroupName,
                  sizeVp: 32,
                  palette: this.palette,
                  onTap: () => {
                    this.onOpenProfile();
                  }
                })
              } else {
                Text(LinDoCopy.LOGIN)
                  .fontSize(14)
                  .fontWeight(600)
                  .fontColor(this.palette.activeChipText)
                  .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                  .onClick(() => {
                    this.onRequireLogin();
                  })
              }
              if (this.isWideSplit) {
                Column().width(4)
                Stack({ alignContent: Alignment.Center }) {
                  LinDoIcon({
                    name: this.readerCollapsed ? 'PanelRightOpen' : 'PanelRightClose',
                    sizeVp: 18,
                    color: this.palette.inkSecondary
                  })
                }
                .width(32)
                .height(32)
                .borderRadius(16)
                .stateStyles({
                  normal: {
                    .opacity(1.0)
                  },
                  pressed: {
                    .opacity(0.65)
                  }
                })
                .accessibilityGroup(true)
                .accessibilityText(this.readerCollapsed ? '展开阅读区' : '收起阅读区')
                .focusable(true)
                .onClick(() => {
                  this.onToggleReaderPaneCollapse();
                })
              }

            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            FeedToolbar({
              palette: this.palette,
              wide: this.isWideSplit,
              authorized: this.isLoggedIn,
              chromeScale: this.chromeScale(),
              sortKey: this.sortKey,
              latestSubFilter: this.latestSubFilter,
              categoryOpen: this.categoryBarExpanded,
              categorySelected: this.selectedCategory !== null,
              tagOpen: this.tagBarExpanded,
              tagSelected: this.selectedTag.length > 0,
              compact: this.isCompact,
              loading: this.refreshing || (this.loading && this.topics.length === 0),
              failed: this.errorMessage.length > 0 || this.challengeRequired,
              animate: this.enableAnimations,
              onSort: (key: FeedSortKey) => this.onSelectSort(key),
              onSelectSubFilter: (sub: LatestFeedSubFilter) => this.onSelectLatestSubFilter(sub),
              onCategory: () => this.toggleFilter(false),
              onTag: () => this.toggleFilter(true),
              onRefresh: () => this.onRefresh(),
              onLayout: () => this.onToggleCompact()
            })
              .margin({ top: 10 })

            if (this.categoryBarExpanded) {
              Scroll() {
                Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(7), cross: LengthMetrics.vp(7) } }) {
                  this.categoryOption(null, this.selectedCategory === null)
                  ForEach(this.categories, (cat: CategoryMeta) => {
                    this.categoryOption(cat, this.isCategoryHighlightedInBar(cat))
                  }, (cat: CategoryMeta) => cat.id.toString())
                }.width('100%')
              }
              .width('100%')
              .id('home_category_filter_panel')
              .constraintSize({ maxHeight: Math.min(292, Math.max(80, this.paneHeight - this.topAvoidVp - 180)) })
              .scrollBar(BarState.Auto)
              .margin({ top: 8 }).padding(10)
              .backgroundColor(this.palette.subtleSurface)
              .borderRadius(this.palette.isLightweight ? 0 : 12)
              .border({ width: 0.5, color: this.palette.hairline })
              .transition(this.panelTransition())
            } else if (this.tagBarExpanded) {
              FeedTagFilterPanel({
                palette: this.palette,
                selectedTag: this.selectedTag,
                topics: this.topics,
                maxFlowHeight: Math.min(188, Math.max(38, this.paneHeight - this.topAvoidVp - 256)),
                onSubmitTag: (tag: string) => this.onSelectFeedTag(tag),
                onDismiss: () => this.onSetTagBar(false)
              })
                .transition(this.panelTransition())
            }

            // 无边框活跃筛选条（分类 + Lv1..Lv3 子分类 + 官方图标标签 + 热门周期）
            if (this.hasActiveFilterStrip()) {
              Scroll() {
                Row({ space: 12 }) {
                  if (this.selectedCategory !== null) {
                    Row() {
                      Row({ space: 4 }) {
                        LinDoIcon({
                          name: this.categoryVisualIcon(this.selectedCategory),
                          sizeVp: 13,
                          color: this.categoryVisualColor(this.selectedCategory)
                        })
                        if (this.selectedCategory.readRestricted) {
                          LinDoIcon({ name: 'FaLock', sizeVp: 10.5, color: this.palette.inkSecondary })
                        }
                        Text(this.activeCategoryDisplayName())
                          .fontSize(12.5)
                          .fontWeight(600)
                          .fontColor(this.palette.inkPrimary)
                          .maxLines(1)
                      }
                      .height(26).padding({ left: 2, right: 4 })
                      .accessibilityText('切换分类 ' + this.activeCategoryDisplayName())
                      .onClick(() => this.toggleFilter(false))
                      Stack() {
                        LinDoIcon({ name: 'Close', sizeVp: 12, color: this.palette.inkTertiary })
                      }
                      .width(22).height(26)
                      .accessibilityText('清除分类筛选')
                      .onClick(() => this.onSelectCategory(null, null))
                    }
                    .height(26).borderRadius(6)

                    if (this.activeFilterParent() !== null) {
                      Column().width(0.5).height(12).backgroundColor(this.palette.hairline)

                      Row({ space: 14 }) {
                        Column({ space: 2 }) {
                          Text(LinDoCopy.ALL_LABEL)
                            .fontSize(12)
                            .fontWeight(
                              this.selectedCategory.id === (this.activeFilterParent() as CategoryMeta).id
                                ? FontWeight.Bold
                                : FontWeight.Normal
                            )
                            .fontColor(
                              this.selectedCategory.id === (this.activeFilterParent() as CategoryMeta).id
                                ? this.palette.activeChipText
                                : this.palette.inkTertiary
                            )
                          Row()
                            .width(10)
                            .height(2)
                            .borderRadius(1)
                            .backgroundColor(
                              this.selectedCategory.id === (this.activeFilterParent() as CategoryMeta).id
                                ? this.palette.tabIndicatorColor
                                : Color.Transparent
                            )
                        }
                        .padding({ left: 4, right: 4, top: 2, bottom: 2 })
                        .alignItems(HorizontalAlign.Center)
                        .onClick(() => {
                          this.onSelectCategory(this.activeFilterParent(), this.activeFilterParent());
                        })

                        ForEach((this.activeFilterParent() as CategoryMeta).subcategories, (sub: CategoryMeta) => {
                          Column({ space: 2 }) {
                            Row({ space: 2.5 }) {
                              if (sub.readRestricted) {
                                LinDoIcon({
                                  name: 'FaLock',
                                  sizeVp: 9.5,
                                  color: this.selectedCategory !== null && this.selectedCategory.id === sub.id
                                    ? this.palette.activeChipText
                                    : this.palette.inkTertiary
                                })
                              }
                              Text(this.shortSubcategoryLabel(sub.name))
                                .fontSize(12)
                                .fontWeight(
                                  this.selectedCategory !== null && this.selectedCategory.id === sub.id
                                    ? FontWeight.Bold
                                    : FontWeight.Normal
                                )
                                .fontColor(
                                  this.selectedCategory !== null && this.selectedCategory.id === sub.id
                                    ? this.palette.activeChipText
                                    : this.palette.inkTertiary
                                )
                            }
                            .alignItems(VerticalAlign.Center)

                            Row()
                              .width(10)
                              .height(2)
                              .borderRadius(1)
                              .backgroundColor(
                                this.selectedCategory !== null && this.selectedCategory.id === sub.id
                                  ? this.palette.tabIndicatorColor
                                  : Color.Transparent
                              )
                          }
                          .padding({ left: 4, right: 4, top: 2, bottom: 2 })
                          .alignItems(HorizontalAlign.Center)
                          .onClick(() => {
                            if (this.selectedCategory !== null && this.selectedCategory.id === sub.id) {
                              this.onSelectCategory(this.activeFilterParent(), this.activeFilterParent());
                            } else {
                              this.onSelectCategory(sub, this.activeFilterParent());
                            }
                          })
                        }, (sub: CategoryMeta) => sub.id.toString())
                      }
                      .alignItems(VerticalAlign.Center)
                    }
                  }

                  if (this.selectedTag.trim().length > 0) {
                    Row() {
                      Row({ space: 4 }) {
                        LinDoIcon({
                          name: this.activeTagVisual().iconName,
                          sizeVp: this.activeTagVisual().isFallback ? 10.5 : 12,
                          color: !this.activeTagVisual().isFallback && this.activeTagVisual().colorHex.length > 0
                            ? this.activeTagVisual().colorHex
                            : this.palette.activeChipText
                        })
                        Text(this.cleanTagName(this.selectedTag))
                          .fontSize(12.5)
                          .fontWeight(600)
                          .fontColor(this.palette.inkPrimary)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .constraintSize({ maxWidth: 180 })
                      }
                      .height(26)
                      .padding({ left: 7, right: 5 })
                      .accessibilityText('修改或切换标签 ' + this.selectedTag)
                      .onClick(() => this.toggleFilter(true))
                      Column().width(0.5).height(12).backgroundColor(this.palette.hairline)
                      Stack() {
                        LinDoIcon({ name: 'Close', sizeVp: 12, color: this.palette.inkTertiary })
                      }
                      .width(24).height(26)
                      .accessibilityText('清除标签筛选')
                      .onClick(() => {
                        this.dismissFilters();
                        this.onClearTag();
                      })
                    }
                    .height(26)
                    .borderRadius(this.palette.isLightweight ? 0 : 6)
                    .border({ width: 0.5, color: this.palette.hairline })
                    .backgroundColor(withHexAlpha(this.palette.subtleSurface, this.palette.isDark ? '8C' : 'B8'))
                  }

                  if (this.sortKey === 'top') {
                    if (this.selectedCategory !== null || this.selectedTag.trim().length > 0) {
                      Column().width(0.5).height(12).backgroundColor(this.palette.hairline)
                    }
                    ForEach(TOP_PERIODS, (pd: PeriodSpec) => {
                      Text(pd.label)
                        .fontSize(12)
                        .fontWeight(this.topPeriod === pd.key ? FontWeight.Bold : FontWeight.Normal)
                        .fontColor(this.topPeriod === pd.key ? this.palette.activeChipText : this.palette.inkTertiary)
                        .padding({ left: 4, right: 4, top: 2, bottom: 2 })
                        .borderRadius(6)
                        .onClick(() => {
                          this.onSelectPeriod(pd.key);
                        })
                    }, (pd: PeriodSpec) => pd.key)
                  }
                }
                .padding({ top: 6 })
                .alignItems(VerticalAlign.Center)
              }
              .scrollable(ScrollDirection.Horizontal)
              .align(Alignment.Start)
              .scrollBar(BarState.Off)
              .edgeEffect(EdgeEffect.Spring)
              .width('100%')
              .transition(this.panelTransition())

              if (this.sortKey === 'top' && this.topPeriod === 'custom') {
                CustomTopRangeBar({
                  palette: this.palette,
                  committedConfig: this.customTopRangeConfig,
                  isLoggedIn: this.isLoggedIn,
                  isLoading: this.loading,
                  onApply: (cfg: CustomTopRangeConfig) => {
                    this.onApplyCustomTopRange(cfg);
                  },
                  onRequireLogin: () => {
                    this.onRequireLogin();
                  }
                })
              }
            }
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: this.topAvoidVp + 12, bottom: 9 })
          .onSizeChange((_oldS: SizeOptions, newS: SizeOptions) => {
            this.updateHeaderHeight(newS);
          })
        }
        .width('100%')
        .visibility(this.isFocusHeaderHidden() ? Visibility.None : Visibility.Visible)
        .hitTestBehavior(HitTestMode.Transparent)
        this.renderFloatingFeedCapsule()
      }
      .width('100%')
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.pageBackground())
    .onSizeChange((_oldS: SizeOptions, newS: SizeOptions) => {
      const h: number = Number(newS.height);
      if (Number.isFinite(h) && h > 0 && h !== this.paneHeight) {
        this.paneHeight = h;
      }
    })
  }
}
