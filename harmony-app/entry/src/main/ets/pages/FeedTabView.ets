import { LinDoCopy } from '../core/copy/LinDoCopy';
import { CategoryMeta, CurrentUserProfile, FeedSortKey, TopicSummary, TopPeriodKey } from '../core/model/LinuxDoModels';
import {
  DEFAULT_LIGHT_PALETTE,
  formatCompactNumber,
  LinDoPalette,
  resolveOfficialCategoryVisual,
  resolveOfficialTagVisual,
  TagVisualSpec,
  withHexAlpha
} from '../core/theme/LinDoPalette';
import {
  HARMONY_LIST_CACHED_COUNT,
  HARMONY_LIST_FLING_SPEED_LIMIT,
  HARMONY_LIST_FRICTION,
  HARMONY_REFRESH_OFFSET_VP,
  HARMONY_REFRESH_PULL_DOWN_RATIO
} from '../state/AppState';
import { TopicRow } from '../components/TopicRow';
import { OpenTopicBar, OpenTopicTabEntry } from '../ui/CommunityCustomization';
import { LinDoIcon } from '../ui/components/LinDoIcons';
import { SmartAvatar } from '../ui/components/SmartAvatarAndBadges';
import { AppIconArtworkKey } from '../ui/LinDoAppIcon';
import { LinDoBrandWordmark } from '../ui/LinDoBrand';
import {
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

class SortTabSpec {
  key: FeedSortKey;
  label: string;

  constructor(key: FeedSortKey, label: string) {
    this.key = key;
    this.label = label;
  }
}

class PeriodSpec {
  key: TopPeriodKey;
  label: string;

  constructor(key: TopPeriodKey, label: string) {
    this.key = key;
    this.label = label;
  }
}

const LOGGED_IN_SORTS: SortTabSpec[] = [
  new SortTabSpec('latest', LinDoCopy.SORT_LATEST),
  new SortTabSpec('top', LinDoCopy.SORT_TOP),
  new SortTabSpec('new', LinDoCopy.SORT_NEW),
  new SortTabSpec('unread', LinDoCopy.SORT_UNREAD),
  new SortTabSpec('follow', LinDoCopy.SORT_FOLLOW)
];

const GUEST_SORTS: SortTabSpec[] = [
  new SortTabSpec('latest', LinDoCopy.SORT_LATEST),
  new SortTabSpec('top', LinDoCopy.SORT_TOP)
];

const TOP_PERIODS: PeriodSpec[] = [
  new PeriodSpec('daily', LinDoCopy.PERIOD_DAILY),
  new PeriodSpec('weekly', LinDoCopy.PERIOD_WEEKLY),
  new PeriodSpec('monthly', LinDoCopy.PERIOD_MONTHLY),
  new PeriodSpec('yearly', LinDoCopy.PERIOD_YEARLY),
  new PeriodSpec('all', LinDoCopy.PERIOD_ALL)
];

/**
 * 1:1 复刻 Android v1.1.57 `CommunityHomeFeedPane`：
 * - 毛玻璃悬浮顶栏：游客无框登录按钮、隐藏右上角铃铛、激活搜索按钮呈 `tonalPill` 高亮、排序标签与右侧工具同行基线对齐；
 * - 无边框可展开分类条（支持再次点击取消选中、向下滚动自动收起）+ 无边框活跃筛选条（`父 · 子` 标题 + `Lv1..Lv3` 简标 + 官方标签图标 + 热门周期）；
 * - 顶部悬浮毛玻璃下拉刷新 /「已是最新」零度娘胶囊 +「N 条新动态」`PendingFeedStateMachine` 悬浮胶囊；
 * - 移动端置顶折叠条（`{N} 置顶` / `置顶` + `activeChipBg` 徽标 + 金色未读点 + 完整展开全部置顶 + `收起置顶`）；
 * - 保留 `initialized` 冷启动门控，绝不在首次加载或前台恢复时闪烁空态占位；支持空态/错误态下拉刷新、内联限流倒计时与分页重试。
 */
@Component
export struct FeedTabView {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop fontScale: number = 1.0;
  @Prop topAvoidVp: number = 0;
  @Prop bottomClearanceVp: number = 96;
  @Prop isLoggedIn: boolean = false;
  @Prop currentUser: CurrentUserProfile | null = null;
  @Prop @Watch('onFeedFilterChanged') sortKey: FeedSortKey = 'latest';
  @Prop @Watch('onFeedFilterChanged') topPeriod: TopPeriodKey = 'daily';
  @Prop categories: CategoryMeta[] = [];
  @Prop @Watch('onFeedFilterChanged') selectedCategory: CategoryMeta | null = null;
  @Prop selectedParentCategory: CategoryMeta | null = null;
  @Prop @Watch('onFeedFilterChanged') selectedTag: string = '';
  @Prop showHomeMotto: boolean = false;
  @Prop appIconArtwork: AppIconArtworkKey = 'happy';
  @Prop keepOpenTopics: boolean = false;
  @Prop openTopics: OpenTopicTabEntry[] = [];
  @Prop activeTopicId: number = 0;
  @Prop isCompact: boolean = true;
  @Prop isWideSplit: boolean = false;
  @Prop readerCollapsed: boolean = false;
  @Prop enableAnimations: boolean = true;
  @Prop visitedTopicIds: number[] = [];
  @Prop topics: TopicSummary[] = [];
  @Prop selectedTopicId: number = 0;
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
  @Prop @Watch('onRateLimitChanged') rateLimitUntilMs: number = 0;
  @Prop @Watch('onScrollToTopSignalChanged') scrollToTopSignal: number = 0;

  onSelectSort: (key: FeedSortKey) => void = () => {};
  onSelectPeriod: (period: TopPeriodKey) => void = () => {};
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
  onTriggerVerify: () => void = () => {};
  onOpenGuideUrl: (url: string) => void = () => {};
  onDismissLoopHint: () => void = () => {};
  onOpenSearch: () => void = () => {};
  onOpenMessages: () => void = () => {};
  onOpenProfile: () => void = () => {};
  onRequireLogin: () => void = () => {};
  onInspectUser: (username: string) => void = () => {};
  onToggleReaderPaneCollapse: () => void = () => {};

  @State private categoryBarExpanded: boolean = false;
  @State private pinnedTopicsExpanded: boolean = false;
  @State private headerHeightVp: number = 148;
  @State private pullRefreshStatus: RefreshStatus = RefreshStatus.Inactive;
  @State private pullOffsetVp: number = 0;
  @State private localRefreshing: boolean = false;
  @State private rateLimitRemainSecs: number = 0;

  private listScroller: ListScroller = new ListScroller();
  private lastFirstVisibleIdx: number = 0;
  private categoryExpandStartIdx: number = 0;
  private rateLimitTimerId: number = -1;
  private localRefreshFallbackTimerId: number = -1;

  aboutToAppear(): void {
    this.headerHeightVp = this.topAvoidVp + 112;
    this.localRefreshing = this.refreshing;
    this.syncRateLimitTimer();
  }

  aboutToDisappear(): void {
    this.clearRateLimitTimer();
    this.clearLocalRefreshFallback();
  }

  private clearLocalRefreshFallback(): void {
    if (this.localRefreshFallbackTimerId >= 0) {
      clearTimeout(this.localRefreshFallbackTimerId);
      this.localRefreshFallbackTimerId = -1;
    }
  }

  private onPropRefreshStateChanged(): void {
    this.localRefreshing = this.refreshing;
    if (!this.refreshing) {
      this.pullRefreshStatus = RefreshStatus.Inactive;
      this.pullOffsetVp = 0;
      this.clearLocalRefreshFallback();
    }
  }

  private onPropLoadingStateChanged(): void {
    if (!this.loading && !this.refreshing) {
      this.localRefreshing = false;
      this.pullRefreshStatus = RefreshStatus.Inactive;
      this.pullOffsetVp = 0;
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
        this.pullOffsetVp = 0;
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
        if (!this.loading && !this.refreshing) {
          this.onRefresh();
        }
      }
    }, 1000);
  }

  private onFeedFilterChanged(): void {
    this.pinnedTopicsExpanded = false;
    this.pullRefreshStatus = RefreshStatus.Inactive;
    this.pullOffsetVp = 0;
    this.localRefreshing = this.refreshing;
    this.clearLocalRefreshFallback();
    this.scrollFeedToTop(false);
  }

  private onScrollToTopSignalChanged(): void {
    if (this.scrollToTopSignal <= 0) {
      return;
    }
    if (this.lastFirstVisibleIdx > 0 && this.topics.length > 0) {
      this.scrollFeedToTop(this.enableAnimations);
    } else if (!this.loading && !this.refreshing) {
      this.onRefresh();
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

  private sortSpecs(): SortTabSpec[] {
    return this.isLoggedIn ? LOGGED_IN_SORTS : GUEST_SORTS;
  }

  private isPureLatest(): boolean {
    return this.sortKey === 'latest' && this.selectedCategory === null && this.selectedTag.trim().length === 0;
  }

  private getAllPinnedTopics(): TopicSummary[] {
    if (!this.isPureLatest()) {
      return [];
    }
    const out: TopicSummary[] = [];
    for (let i = 0; i < this.topics.length; i++) {
      if (this.topics[i].pinned) {
        out.push(this.topics[i]);
      }
    }
    return out;
  }

  private getBodyTopics(): TopicSummary[] {
    if (!this.isPureLatest()) {
      return this.topics;
    }
    const pinnedList: TopicSummary[] = this.getAllPinnedTopics();
    if (pinnedList.length === 0) {
      return this.topics;
    }
    const pinnedIds: Set<number> = new Set<number>();
    for (let i = 0; i < pinnedList.length; i++) {
      pinnedIds.add(pinnedList[i].id);
    }
    const out: TopicSummary[] = [];
    for (let i = 0; i < this.topics.length; i++) {
      if (!pinnedIds.has(this.topics[i].id)) {
        out.push(this.topics[i]);
      }
    }
    return out;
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
    return Math.max(0, topic.replyCount > 0 ? topic.replyCount : topic.postsCount - 1);
  }

  private isLastBodyTopic(idx: number): boolean {
    return idx >= this.getBodyTopics().length - 1;
  }

  private isVisited(topicId: number): boolean {
    return this.visitedTopicIds.indexOf(topicId) >= 0;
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
    return this.selectedCategory !== null || this.selectedTag.trim().length > 0 || this.sortKey === 'top';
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
      return this.pullOffsetVp >= 24;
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

  private handleScrollIndex(startIdx: number, endIdx: number): void {
    if (this.categoryBarExpanded && (startIdx > this.lastFirstVisibleIdx + 1 || startIdx > this.categoryExpandStartIdx)) {
      this.runSafeAnimateTo(200, () => {
        this.categoryBarExpanded = false;
      });
    }
    this.lastFirstVisibleIdx = startIdx;
    const bodyLen: number = this.getBodyTopics().length;
    if (this.loadMoreError && bodyLen > 6 && endIdx < bodyLen - 4) {
      this.onClearLoadMoreError();
    }
    if (this.hasMore && !this.loading && !this.refreshing && !this.loadMoreError && bodyLen > 0 && endIdx >= bodyLen - 3) {
      this.onLoadMore();
    }
  }

  private updateHeaderHeight(area: Area): void {
    const h: number = Number(area.height);
    if (h > 40 && Math.abs(h - this.headerHeightVp) > 1) {
      this.headerHeightVp = h;
    }
  }

  private pageBackground(): string {
    return this.isWideSplit ? this.palette.feedSurface : this.palette.cardSurface;
  }

  private headerFrostedBg(): string {
    return withHexAlpha(this.pageBackground(), this.palette.isDark ? 'CC' : 'D4');
  }

  private glassPillBg(): string {
    return this.palette.isDark ? '#C7101217' : '#CCFAFBFD';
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
      (this.isLastBodyTopic(idx) ? 'L' : 'M');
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
          Text('站点要求等待，' + this.formatRateLimitWait() + '后刷新')
            .fontSize(12.2)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.isDark ? '#FBBF24' : '#D97706')
            .layoutWeight(1)
          Text('立即重试')
            .fontSize(12)
            .fontWeight(600)
            .fontColor(this.palette.activeChipText)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .borderRadius(6)
            .onClick(() => {
              this.onRefresh();
            })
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
          .borderRadius(5)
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
                .borderRadius(3)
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
                .borderRadius(4)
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
                      .borderRadius(3)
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
          useIconArtwork: true,
          appIconArtwork: this.appIconArtwork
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
      .backgroundColor(this.glassPillBg())
      .backgroundBlurStyle(BlurStyle.Thin, { colorMode: this.palette.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT })
      .border({ width: 0.65, color: this.glassPillBorder() })
      .shadow({
        radius: 14,
        color: this.palette.isDark ? '#55000000' : '#1A0F172A',
        offsetX: 0,
        offsetY: 4
      })
      .alignItems(VerticalAlign.Center)
      .margin({ top: this.headerHeightVp + 8 })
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
      .backgroundColor(this.glassPillBg())
      .backgroundBlurStyle(BlurStyle.Thin, { colorMode: this.palette.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT })
      .border({ width: 0.65, color: this.glassPillBorder() })
      .shadow({
        radius: 14,
        color: this.palette.isDark ? '#55000000' : '#1A0F172A',
        offsetX: 0,
        offsetY: 4
      })
      .alignItems(VerticalAlign.Center)
      .margin({ top: this.headerHeightVp + 6 })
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
            useIconArtwork: true,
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
          this.pullOffsetVp = offset;
        })
        .onStateChange((status: RefreshStatus) => {
          this.pullRefreshStatus = status;
          if (status === RefreshStatus.Inactive || status === RefreshStatus.Done) {
            this.pullOffsetVp = 0;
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
                  : LinDoCopy.EMPTY_TOPICS,
                actionLabel: this.loadMoreError
                  ? LinDoCopy.RETRY
                  : (this.hasMore ? '继续加载' : LinDoCopy.REFRESH),
                palette: this.palette,
                enableAnimations: this.enableAnimations,
                onAction: () => {
                  if (this.loadMoreError || this.hasMore) {
                    this.onLoadMore();
                  } else {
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
          this.pullOffsetVp = offset;
        })
        .onStateChange((status: RefreshStatus) => {
          this.pullRefreshStatus = status;
          if (status === RefreshStatus.Inactive || status === RefreshStatus.Done) {
            this.pullOffsetVp = 0;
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
                        onRetry: () => {
                          this.onRefresh();
                        },
                        onRequireLogin: () => {
                          this.onRequireLogin();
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

            if (this.getAllPinnedTopics().length > 0) {
              ListItem() {
                this.renderPinnedGroup()
              }
            }

            ForEach(this.getBodyTopics(), (topic: TopicSummary, idx: number) => {
              ListItem() {
                TopicRow({
                  topic: topic,
                  palette: this.palette,
                  fontScale: this.fontScale,
                  selected: topic.id === this.selectedTopicId,
                  isCompact: this.isCompact,
                  isWideSplit: this.isWideSplit,
                  showDivider: !this.isLastBodyTopic(idx),
                  showExcerpt: this.sortKey === 'follow',
                  isVisitedRead: this.isVisited(topic.id),
                  enableAnimations: this.enableAnimations,
                  onOpenTopic: (t: TopicSummary) => {
                    this.onOpenTopic(t);
                  },
                  onInspectUser: (uname: string) => {
                    this.onInspectUser(uname);
                  }
                })
              }
            }, (topic: TopicSummary, idx: number) => this.topicItemKey(topic, idx))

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
                useIconArtwork: true,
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
          .onScrollIndex((start: number, end: number) => {
            this.handleScrollIndex(start, end);
          })
        }
        .pullDownRatio(HARMONY_REFRESH_PULL_DOWN_RATIO)
        .refreshOffset(HARMONY_REFRESH_OFFSET_VP)
        .pullToRefresh(true)
        .onOffsetChange((offset: number) => {
          this.pullOffsetVp = offset;
        })
        .onStateChange((status: RefreshStatus) => {
          this.pullRefreshStatus = status;
          if (status === RefreshStatus.Inactive || status === RefreshStatus.Done) {
            this.pullOffsetVp = 0;
          }
        })
        .onRefreshing(() => {
          this.handlePullRefreshing();
        })
        .width('100%')
        .height('100%')
      }

      // 悬浮毛玻璃状态胶囊（下拉刷新 / 刷新中 / 已是最新 / N 条新动态）
      this.renderFloatingFeedCapsule()

      // 顶部毛玻璃固定 Header + 可选 OpenTopicBar
      Column({ space: 0 }) {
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
                appIconArtwork: this.appIconArtwork
              })
            }
            .layoutWeight(1)
            .clip(true)
            .onClick(() => {
              this.scrollFeedToTop(this.enableAnimations);
              this.onRefresh();
            })

            Column().width(8)

            Stack({ alignContent: Alignment.Center }) {
              LinDoIcon({
                name: 'Search',
                sizeVp: 18.5,
                color: this.palette.inkSecondary
              })
            }
            .width(36)
            .height(36)
            .borderRadius(18)
            .stateStyles({
              normal: {
                .opacity(1.0)
              },
              pressed: {
                .opacity(0.65)
              }
            })
            .onClick(() => {
              this.onOpenSearch();
            })

            if (this.isWideSplit) {
              Column().width(2)
              Stack({ alignContent: Alignment.Center }) {
                LinDoIcon({
                  name: this.readerCollapsed ? 'PanelRightOpen' : 'PanelRightClose',
                  sizeVp: 18,
                  color: this.readerCollapsed ? this.palette.brandGold : this.palette.inkSecondary
                })
              }
              .width(34)
              .height(34)
              .borderRadius(17)
              .stateStyles({
                normal: {
                  .opacity(1.0)
                },
                pressed: {
                  .opacity(0.65)
                }
              })
              .onClick(() => {
                this.onToggleReaderPaneCollapse();
              })
            }

            Column().width(2)

            if (this.isLoggedIn && this.currentUser !== null) {
              Stack({ alignContent: Alignment.TopEnd }) {
                Stack({ alignContent: Alignment.Center }) {
                  LinDoIcon({ name: 'Bell', sizeVp: 18.5, color: this.palette.inkPrimary })
                }
                .width(36)
                .height(36)
                if (this.hasBellUnread()) {
                  Row()
                    .width(6.5)
                    .height(6.5)
                    .borderRadius(3.25)
                    .backgroundColor(this.palette.tabIndicatorColor)
                    .margin({ top: 6, right: 6 })
                }
              }
              .width(36)
              .height(36)
              .borderRadius(18)
              .stateStyles({
                normal: {
                  .opacity(1.0)
                },
                pressed: {
                  .opacity(0.65)
                }
              })
              .onClick(() => {
                this.onOpenMessages();
              })

              Column().width(4)

              SmartAvatar({
                avatarTemplate: this.currentUser.avatarTemplate,
                username: this.currentUser.username,
                primaryGroupName: this.currentUser.primaryGroupName,
                flairUrl: this.currentUser.flairUrl,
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
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          // 排序 Tabs + 右侧分类/刷新/视图切换（v1.1.59 紧凑移动端间距，无折叠搜索条）
          Row({ space: 0 }) {
            Scroll() {
              Row({ space: 13 }) {
                ForEach(this.sortSpecs(), (spec: SortTabSpec) => {
                  Stack({ alignContent: Alignment.Bottom }) {
                    Row() {
                      Text(spec.label)
                        .fontSize(16.2 * this.chromeScale())
                        .lineHeight(21 * this.chromeScale())
                        .fontWeight(this.sortKey === spec.key ? 600 : FontWeight.Normal)
                        .fontColor(this.sortKey === spec.key ? this.palette.inkPrimary : this.palette.inkSecondary)
                        .maxLines(1)
                    }
                    .height(30)
                    .alignItems(VerticalAlign.Center)

                    Row()
                      .width(14)
                      .height(2.5)
                      .borderRadius(1.25)
                      .backgroundColor(this.sortKey === spec.key ? this.palette.tabIndicatorColor : Color.Transparent)
                      .animation({
                        duration: this.enableAnimations ? 180 : 0,
                        curve: Curve.FastOutSlowIn
                      })
                  }
                  .height(30)
                  .onClick(() => {
                    this.onSelectSort(spec.key);
                  })
                }, (spec: SortTabSpec) => spec.key)
              }
              .alignItems(VerticalAlign.Center)
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring)
            .layoutWeight(1)

            Row({ space: 4 }) {
              Row({ space: 2 }) {
                Text(LinDoCopy.CATEGORY_FILTER_TOGGLE)
                  .fontSize(17 * this.chromeScale())
                  .lineHeight(22 * this.chromeScale())
                  .fontWeight(this.categoryBarExpanded || this.selectedCategory !== null ? 600 : FontWeight.Normal)
                  .fontColor(
                    this.categoryBarExpanded || this.selectedCategory !== null
                      ? this.palette.activeChipText
                      : this.palette.inkSecondary
                  )
                LinDoIcon({
                  name: this.categoryBarExpanded ? 'ChevronUp' : 'ChevronDown',
                  sizeVp: 16,
                  color: this.categoryBarExpanded || this.selectedCategory !== null
                    ? this.palette.activeChipText
                    : this.palette.inkSecondary
                })
              }
              .height(32)
              .padding({ left: 4, right: 4 })
              .alignItems(VerticalAlign.Center)
              .stateStyles({
                normal: {
                  .opacity(1.0)
                },
                pressed: {
                  .opacity(0.65)
                }
              })
              .onClick(() => {
                const next: boolean = !this.categoryBarExpanded;
                this.runSafeAnimateTo(200, () => {
                  this.categoryBarExpanded = next;
                });
                if (next) {
                  this.categoryExpandStartIdx = this.lastFirstVisibleIdx;
                }
              })

              Row() {
                LinDoIcon({
                  name: 'Refresh',
                  sizeVp: 16,
                  color: this.loading ? this.palette.inkTertiary : this.palette.inkSecondary
                })
              }
              .width(32)
              .height(32)
              .borderRadius(8)
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .stateStyles({
                normal: {
                  .opacity(1.0)
                },
                pressed: {
                  .opacity(0.6)
                }
              })
              .onClick(() => {
                if (!this.loading) {
                  this.onRefresh();
                }
              })

              Row() {
                LinDoIcon({
                  name: this.isCompact ? 'LayoutCompact' : 'LayoutCards',
                  sizeVp: 16,
                  color: this.palette.inkSecondary
                })
              }
              .width(32)
              .height(32)
              .borderRadius(8)
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .stateStyles({
                normal: {
                  .opacity(1.0)
                },
                pressed: {
                  .opacity(0.6)
                }
              })
              .onClick(() => {
                this.onToggleCompact();
              })
            }
            .margin({ left: 8 })
            .alignItems(VerticalAlign.Center)
          }
          .width('100%')
          .margin({ top: 12 })
          .alignItems(VerticalAlign.Center)

          // 可展开无边框版块选择条（1:1 对齐 Android：无胶囊底色，36vp 触控高，再点取消选中）
          if (this.categoryBarExpanded && this.categories.length > 0) {
            Scroll() {
              Row({ space: 16 }) {
                Row() {
                  Text(LinDoCopy.ALL_LABEL)
                    .fontSize(13)
                    .fontWeight(this.selectedCategory === null ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(this.selectedCategory === null ? this.palette.activeChipText : this.palette.inkSecondary)
                    .maxLines(1)
                }
                .constraintSize({ minHeight: 36 })
                .padding({ left: 2, right: 2 })
                .alignItems(VerticalAlign.Center)
                .onClick(() => {
                  this.onSelectCategory(null, null);
                  this.runSafeAnimateTo(200, () => {
                    this.categoryBarExpanded = false;
                  });
                })

                ForEach(this.categories, (cat: CategoryMeta) => {
                  Row({ space: 4 }) {
                    LinDoIcon({
                      name: this.categoryVisualIcon(cat),
                      sizeVp: 13,
                      color: this.categoryVisualColor(cat)
                    })
                    if (cat.readRestricted) {
                      LinDoIcon({
                        name: 'FaLock',
                        sizeVp: 10.5,
                        color: this.isCategoryHighlightedInBar(cat)
                          ? this.categoryVisualColor(cat)
                          : this.palette.inkSecondary
                      })
                    }
                    Text(cat.name)
                      .fontSize(13)
                      .fontWeight(this.isCategoryHighlightedInBar(cat) ? FontWeight.Bold : FontWeight.Normal)
                      .fontColor(
                        this.isCategoryHighlightedInBar(cat)
                          ? this.categoryVisualColor(cat)
                          : this.palette.inkSecondary
                      )
                      .maxLines(1)
                  }
                  .constraintSize({ minHeight: 36 })
                  .padding({ left: 2, right: 2 })
                  .borderRadius(6)
                  .alignItems(VerticalAlign.Center)
                  .onClick(() => {
                    if (this.selectedCategory !== null && this.selectedCategory.id === cat.id) {
                      this.onSelectCategory(null, null);
                    } else {
                      this.onSelectCategory(cat, cat.subcategories.length > 0 ? cat : null);
                    }
                    this.runSafeAnimateTo(200, () => {
                      this.categoryBarExpanded = false;
                    });
                  })
                }, (cat: CategoryMeta) => cat.id.toString())
              }
              .padding({ top: 6 })
              .alignItems(VerticalAlign.Center)
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring)
            .width('100%')
            .transition(this.panelTransition())
          }

          // 无边框活跃筛选条（分类 + Lv1..Lv3 子分类 + 官方图标标签 + 热门周期）
          if (this.hasActiveFilterStrip()) {
            Scroll() {
              Row({ space: 12 }) {
                if (this.selectedCategory !== null) {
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
                    LinDoIcon({ name: 'Close', sizeVp: 12, color: this.palette.inkTertiary })
                  }
                  .height(26)
                  .padding({ left: 2, right: 2 })
                  .borderRadius(6)
                  .alignItems(VerticalAlign.Center)
                  .onClick(() => {
                    this.onSelectCategory(null, null);
                  })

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
                    LinDoIcon({ name: 'Close', sizeVp: 12, color: this.palette.inkTertiary })
                  }
                  .height(26)
                  .padding({ left: 2, right: 2 })
                  .borderRadius(6)
                  .alignItems(VerticalAlign.Center)
                  .onClick(() => {
                    this.onClearTag();
                  })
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
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring)
            .width('100%')
            .transition(this.panelTransition())
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: this.topAvoidVp + 12, bottom: 9 })
        .backgroundColor(this.headerFrostedBg())
        .backgroundBlurStyle(BlurStyle.Thin, { colorMode: this.palette.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT })
        .border({
          width: { bottom: 0.5 },
          color: withHexAlpha(this.palette.hairline, this.palette.isDark ? 'C7' : 'D9')
        })

        if ((!this.isWideSplit || this.readerCollapsed) && this.keepOpenTopics && this.openTopics.length > 0) {
          OpenTopicBar({
            tabs: this.openTopics,
            activeTopicId: this.activeTopicId,
            palette: this.palette,
            enableAnimations: this.enableAnimations,
            onSelectTopic: (entry: OpenTopicTabEntry) => {
              this.onSelectOpenTopic(entry);
            },
            onCloseTopic: (tid: number) => {
              this.onCloseOpenTopic(tid);
            }
          })
        }
      }
      .width('100%')
      .onAreaChange((_oldA: Area, newA: Area) => {
        this.updateHeaderHeight(newA);
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.pageBackground())
  }
}
