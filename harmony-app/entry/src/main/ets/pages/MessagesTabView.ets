import { GlassTitleBar } from '../ui/GlassTitleBar';
import { RefreshActionIcon } from '../ui/RefreshActionIcon';
import { TopicRow } from '../components/TopicRow';
import { LinDoCopy } from '../core/copy/LinDoCopy';
import {
  NotificationFilterKey,
  NotificationItem,
  PrivateMessageBoxKey,
  TopicSummary
} from '../core/model/LinuxDoModels';
import { ApiResult, DiscourseClient } from '../core/network/DiscourseClient';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import {
  BackNavigationBridge,
  HARMONY_LIST_CACHED_COUNT,
  HARMONY_LIST_FLING_SPEED_LIMIT,
  HARMONY_LIST_FRICTION,
  HARMONY_REFRESH_PULL_DOWN_RATIO
} from '../ui/layout/LayoutMetrics';
import { LinDoIcon } from '../components/LinDoIcon';
import { ChatPanelOverlay } from '../components/ChatPanelOverlay';
import {
  LinearPulseLoadingFooter,
  LinDoEmptyState,
  LinDoLoadFailure,
  LinDoLoadingIndicator,
  LinDoMascot,
  LinDoStatusNotice,
  LinDoWaveDots
} from '../ui/LinDoMascot';
import { LinDoNotificationRow } from '../ui/LinDoNotifications';

export type MessagesViewTabKey = 'notifications' | 'pm' | 'chat';

class NotifFilterTab {
  key: NotificationFilterKey;
  label: string;

  constructor(key: NotificationFilterKey, label: string) {
    this.key = key;
    this.label = label;
  }
}

class PmBoxTab {
  key: PrivateMessageBoxKey;
  label: string;

  constructor(key: PrivateMessageBoxKey, label: string) {
    this.key = key;
    this.label = label;
  }
}

// 1:1 对齐 Android `NotificationCategoryFilter`：全部 / 未读 / 回复 / 表态 / 提及 / 系统
const NOTIF_FILTERS: NotifFilterTab[] = [
  new NotifFilterTab('all', '全部'),
  new NotifFilterTab('unread', '未读'),
  new NotifFilterTab('replies', '回复'),
  new NotifFilterTab('reactions', '表态'),
  new NotifFilterTab('mentions', '提及'),
  new NotifFilterTab('system', '系统')
];

const PM_BOXES: PmBoxTab[] = [
  new PmBoxTab('inbox', '收件箱'),
  new PmBoxTab('sent', '已发送'),
  new PmBoxTab('archive', '归档')
];

const CHAT_FILTER_TABS: string[] = ['全部', '私聊', '频道', '未读'];

/**
 * 1:1 复刻 Android 消息页：
 * - 顶栏：左侧 `通知 / 私信 / 聊天` 标签（`16fp Bold` / `15fp Regular` + `20×2.5vp` 指示条 + 聊天未读数角标）；
 * - 通知页采用 6 枚筛选（全部/未读/回复/表态/提及/系统）+ 完整 Discourse 通知码映射 + 下拉刷新 + 筛选态加载更早通知；
 * - 完整保留 `notificationsInitialized` / `pmInitialized` 冷启动防闪烁门控。
 */
@Component
export struct MessagesTabView {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop fontScale: number = 1.0;
  @Prop topAvoidVp: number = 0;
  @Prop bottomClearanceVp: number = 96;
  @Prop isLoggedIn: boolean = false;
  @Prop currentUserId: number = 0;
  @Prop currentUsername: string = '';
  @Prop windowWidthVp: number = 390;
  @Prop isWideSplit: boolean = false;
  @Prop isTabActive: boolean = true;
  @Prop chatRoomOpen: boolean = false;
  @Prop selectedTopicId: number = 0;
  @Prop chatUnreadCount: number = 0;
  @Prop chatVerifyRestoreSignal: number = 0;
  @Prop chatNudgeSignal: number = 0;
  @Prop @Watch('onGlobalUnreadChanged') globalUnreadCount: number = 0;
  @Prop unreadPmCount: number = 0;
  @Prop @Watch('onJumpSignalChanged') jumpSignal: number = 0;
  @Prop @Watch('onExternalSubTabChanged') selectedSubTab: MessagesViewTabKey = 'notifications';
  @Prop @Watch('onExternalFilterChanged') selectedFilter: NotificationFilterKey = 'all';
  @Prop enableAnimations: boolean = true;
  @Prop homeReady: boolean = true;

  @Prop @Watch('onNotificationsDataChanged') notifications: NotificationItem[] = [];
  @Prop @Watch('onNotifLoadingChanged') notificationsLoading: boolean = false;
  @Prop pendingNotifications: boolean = false;
  @Prop @Watch('returnNotificationsToTop') notificationsTopSignal: number = 0;
  @Prop @Watch('returnPmToTop') pmTopSignal: number = 0;
  onNotificationPosition: (away: boolean) => void = () => {};
  @Prop notificationsInitialized: boolean = false;
  @Prop @Watch('maybeAutoFetchForEmptyFilter') notificationsLoadingMore: boolean = false;
  @Prop notificationsLoadMoreError: boolean = false;
  @Prop notificationsHasMore: boolean = false;
  @Prop notificationsError: string = '';

  @Prop @Watch('rebuildPmIndex') pmTopics: TopicSummary[] = [];
  @Prop pmBox: PrivateMessageBoxKey = 'inbox';
  @Prop @Watch('onPmLoadingChanged') pmLoading: boolean = false;
  @Prop pmInitialized: boolean = false;
  @Prop pmHasMore: boolean = false;
  @Prop pmError: string = '';

  onRequireLogin: () => void = () => {};
  onSelectSubTab: (tab: MessagesViewTabKey) => void = () => {};
  onSelectFilter: (filter: NotificationFilterKey) => void = () => {};
  onRefreshNotifications: () => void = () => {};
  onLoadMoreNotifications: () => void = () => {};
  onMarkAllRead: () => void = () => {};
  onMarkNotificationRead: (item: NotificationItem) => void = () => {};
  onOpenBadgeNotification: (item: NotificationItem) => void = () => {};
  onOpenChatChannel: (channelId: number, messageId: number) => void = () => {};
  onSelectPmBox: (box: PrivateMessageBoxKey) => void = () => {};
  onRefreshPm: () => void = () => {};
  onLoadMorePm: () => void = () => {};
  onComposePm: () => void = () => {};
  onOpenTopicFloor: (topicId: number, postNumber: number, focusPostFooter?: boolean) => void = () => {};
  onOpenPmTopic: (topic: TopicSummary, targetFloor: number) => void = () => {};
  onPmMoved: (topicId: number, archived: boolean) => void = () => {};
  onInspectUser: (username: string) => void = () => {};
  onOpenChatWeb: () => void = () => {};
  onTriggerVerify: () => void = () => {};
  onChatUnreadChanged: (count: number) => void = () => {};
  onToast: (msg: string) => void = () => {};
  onSubOverlayChanged: (active: boolean) => void = () => {};

  @State private subTab: MessagesViewTabKey = 'notifications';
  @State @Watch('rebuildNotificationIndex') private notifFilter: NotificationFilterKey = 'all';
  @State private chatFilter: string = '全部';
  @State private chatRefreshSignal: number = 0;
  @State private chatDirectoryLoading: boolean = false;
  @State private chatDirectoryFailed: boolean = false;
  @State private filterAutoFetches: number = 0;
  @State @Watch('notifySubOverlayState') private showMarkReadConfirm: boolean = false;
  @State @Watch('notifySubOverlayState') private pendingMovePm: TopicSummary | null = null;
  @State private movingPmBusy: boolean = false;
  @State private notifPullRefreshing: boolean = false;
  @State private pmPullRefreshing: boolean = false;
  @State private notifPullStatus: RefreshStatus = RefreshStatus.Inactive;
  @State private pmPullStatus: RefreshStatus = RefreshStatus.Inactive;
  @State private notifFirstVisibleIdx: number = 0;
  @State private pmFirstVisibleIdx: number = 0;
  private notifListScroller: ListScroller = new ListScroller();
  private pmListScroller: ListScroller = new ListScroller();
  private lastObservedGlobalUnread: number = -1;
  private notifRefreshFallbackTimerId: number = -1;
  private pmRefreshFallbackTimerId: number = -1;
  private backInterceptorId: number = 0;

  aboutToAppear(): void {
    this.subTab = this.selectedSubTab;
    this.notifFilter = this.selectedFilter;
    this.rebuildNotificationIndex();
    this.rebuildPmIndex();
    this.lastObservedGlobalUnread = this.globalUnreadCount;
    this.backInterceptorId = BackNavigationBridge.register((): boolean => this.handleMessagesBackPress(), 11);
    this.maybeAutoFetchForEmptyFilter();
  }

  aboutToDisappear(): void {
    if (this.backInterceptorId > 0) {
      BackNavigationBridge.unregister(this.backInterceptorId);
      this.backInterceptorId = 0;
    }
    this.clearNotifRefreshTimer();
    this.clearPmRefreshTimer();
    this.onNotificationPosition(false);
    this.onSubOverlayChanged(false);
  }

  private notifySubOverlayState(): void {
    this.onSubOverlayChanged(this.showMarkReadConfirm || this.pendingMovePm !== null);
  }

  private handleMessagesBackPress(): boolean {
    if (!this.isTabActive) {
      return false;
    }
    if (this.showMarkReadConfirm) {
      this.showMarkReadConfirm = false;
      return true;
    }
    if (this.pendingMovePm !== null) {
      if (!this.movingPmBusy) {
        this.pendingMovePm = null;
      }
      return true;
    }
    return false;
  }

  private async confirmMovePrivateMessage(): Promise<void> {
    const target: TopicSummary | null = this.pendingMovePm;
    if (target === null || this.movingPmBusy) {
      return;
    }
    const toArchive: boolean = this.pmBox !== 'archive';
    this.movingPmBusy = true;
    const res: ApiResult<boolean> = await DiscourseClient.archivePrivateMessage(target.id, toArchive);
    this.movingPmBusy = false;
    if (res.ok) {
      this.pendingMovePm = null;
      this.onPmMoved(target.id, toArchive);
      this.onToast(toArchive ? '已移入归档' : '已移回收件箱');
    } else if (res.challengeRequired) {
      this.pendingMovePm = null;
      this.onTriggerVerify();
    } else {
      this.onToast(res.errorMessage.length > 0 ? res.errorMessage : (toArchive ? '归档失败，请稍后重试' : '移回收件箱失败，请稍后重试'));
    }
  }

  onExternalSubTabChanged(): void {
    if (this.selectedSubTab !== this.subTab) {
      this.subTab = this.selectedSubTab;
    }
  }

  onExternalFilterChanged(): void {
    if (this.selectedFilter !== this.notifFilter) {
      this.notifFilter = this.selectedFilter;
      this.filterAutoFetches = 0;
      this.maybeAutoFetchForEmptyFilter();
    }
  }

  onNotificationsDataChanged(): void {
    this.rebuildNotificationIndex();
    this.maybeAutoFetchForEmptyFilter();
  }

  onGlobalUnreadChanged(): void {
    const prev: number = this.lastObservedGlobalUnread;
    this.lastObservedGlobalUnread = this.globalUnreadCount;
    if (
      this.isLoggedIn &&
      this.notificationsInitialized &&
      this.isTabActive && this.subTab === 'notifications' &&
      this.notifFirstVisibleIdx === 0 && !this.notificationsLoadingMore &&
      !this.notificationsLoading &&
      this.globalUnreadCount > this.countUnread() &&
      (prev < 0 || this.globalUnreadCount > prev)
    ) {
      this.onRefreshNotifications();
    }
  }

  onJumpSignalChanged(): void {
    if (this.jumpSignal > 0 && this.isLoggedIn) {
      this.triggerJumpPositioning();
    }
  }

  private findFirstUnreadNotifListIndex(): number {
    const items: NotificationItem[] = this.getFilteredNotifications();
    const headerOffset: number = this.notificationsError.length > 0 ? 1 : 0;
    for (let i = 0; i < items.length; i++) {
      if (!items[i].read) {
        return i + headerOffset;
      }
    }
    return -1;
  }

  private findFirstUnreadPmListIndex(): number {
    for (let i = 0; i < this.pmTopics.length; i++) {
      const pm: TopicSummary = this.pmTopics[i];
      if (pm.unreadPosts > 0 || pm.unseen) {
        return i;
      }
    }
    return -1;
  }

  private triggerJumpPositioning(): void {
    if (this.subTab === 'notifications') {
      if (this.getFilteredNotifications().length === 0) {
        return;
      }
      const unreadIdx: number = this.findFirstUnreadNotifListIndex();
      const targetIdx: number = (unreadIdx >= 0 && unreadIdx !== this.notifFirstVisibleIdx) ? unreadIdx : 0;
      try {
        this.notifListScroller.scrollToIndex(targetIdx, this.enableAnimations);
      } catch (_err) {
        // ignore scroller not attached yet
      }
      return;
    }
    if (this.subTab === 'pm') {
      if (this.pmTopics.length === 0) {
        return;
      }
      const unreadIdx: number = this.findFirstUnreadPmListIndex();
      const targetIdx: number = (unreadIdx >= 0 && unreadIdx !== this.pmFirstVisibleIdx) ? unreadIdx : 0;
      try {
        this.pmListScroller.scrollToIndex(targetIdx, this.enableAnimations);
      } catch (_err) {
        // ignore scroller not attached yet
      }
    }
  }

  private maybeAutoFetchForEmptyFilter(): void {
    if (
      this.isLoggedIn &&
      this.subTab === 'notifications' &&
      this.notifFilter !== 'all' &&
      this.notificationsInitialized &&
      !this.notificationsLoading &&
      !this.notificationsLoadingMore &&
      this.notificationsHasMore &&
      this.notificationsError.length === 0 &&
      this.filterAutoFetches < 2 &&
      this.getFilteredNotifications().length === 0
    ) {
      this.filterAutoFetches += 1;
      this.onLoadMoreNotifications();
    }
  }

  private clearNotifRefreshTimer(): void {
    if (this.notifRefreshFallbackTimerId >= 0) {
      clearTimeout(this.notifRefreshFallbackTimerId);
      this.notifRefreshFallbackTimerId = -1;
    }
  }

  private clearPmRefreshTimer(): void {
    if (this.pmRefreshFallbackTimerId >= 0) {
      clearTimeout(this.pmRefreshFallbackTimerId);
      this.pmRefreshFallbackTimerId = -1;
    }
  }

  onNotifLoadingChanged(): void {
    if (!this.notificationsLoading) {
      this.clearNotifRefreshTimer();
      this.notifPullRefreshing = false;
      this.notifPullStatus = RefreshStatus.Inactive;
    }
  }

  onPmLoadingChanged(): void {
    if (!this.pmLoading) {
      this.clearPmRefreshTimer();
      this.pmPullRefreshing = false;
      this.pmPullStatus = RefreshStatus.Inactive;
    }
  }

  private triggerNotifPullRefresh(): void {
    this.clearNotifRefreshTimer();
    this.notifPullStatus = RefreshStatus.Refresh;
    this.onRefreshNotifications();
    this.notifRefreshFallbackTimerId = setTimeout(() => {
      this.notifRefreshFallbackTimerId = -1;
      if (!this.notificationsLoading) {
        this.notifPullRefreshing = false;
        this.notifPullStatus = RefreshStatus.Inactive;
      }
    }, 1800);
  }

  private triggerPmPullRefresh(): void {
    this.clearPmRefreshTimer();
    this.pmPullStatus = RefreshStatus.Refresh;
    this.onRefreshPm();
    this.pmRefreshFallbackTimerId = setTimeout(() => {
      this.pmRefreshFallbackTimerId = -1;
      if (!this.pmLoading) {
        this.pmPullRefreshing = false;
        this.pmPullStatus = RefreshStatus.Inactive;
      }
    }, 1800);
  }

  private refreshLabelFor(status: RefreshStatus, active: boolean): string {
    if (active || status === RefreshStatus.Refresh) {
      return '刷新中';
    }
    if (status === RefreshStatus.OverDrag) {
      return '松开刷新';
    }
    return '下拉刷新';
  }

  @Builder
  private notifRefreshBuilder() {
    Row({ space: 6 }) {
      LinDoMascot({
        state: 'refreshing',
        sizeVp: 22,
        compact: true,
        animate: this.notifPullRefreshing || this.notifPullStatus === RefreshStatus.Refresh,
        enableAnimations: this.enableAnimations
      })
      Text(this.refreshLabelFor(this.notifPullStatus, this.notifPullRefreshing))
        .fontSize(12)
        .fontColor(this.palette.inkSecondary)
      if (this.notifPullRefreshing || this.notifPullStatus === RefreshStatus.Refresh) {
        LinDoWaveDots({
          colorHex: this.palette.inkSecondary,
          dotSizeVp: 3.5,
          enableAnimations: this.enableAnimations
        })
      }
    }
    .width('100%')
    .height(48)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private pmRefreshBuilder() {
    Row({ space: 6 }) {
      LinDoMascot({
        state: 'refreshing',
        sizeVp: 22,
        compact: true,
        animate: this.pmPullRefreshing || this.pmPullStatus === RefreshStatus.Refresh,
        enableAnimations: this.enableAnimations
      })
      Text(this.refreshLabelFor(this.pmPullStatus, this.pmPullRefreshing))
        .fontSize(12)
        .fontColor(this.palette.inkSecondary)
      if (this.pmPullRefreshing || this.pmPullStatus === RefreshStatus.Refresh) {
        LinDoWaveDots({
          colorHex: this.palette.inkSecondary,
          dotSizeVp: 3.5,
          enableAnimations: this.enableAnimations
        })
      }
    }
    .width('100%')
    .height(48)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
  }

  private countUnread(): number {
    let n: number = 0;
    for (let i = 0; i < this.notifications.length; i++) {
      if (!this.notifications[i].read) {
        n += 1;
      }
    }
    return n;
  }

  private countUnreadPmNotifications(): number {
    let n: number = 0;
    for (let i = 0; i < this.notifications.length; i++) {
      const it: NotificationItem = this.notifications[i];
      if (!it.read && (it.notificationType === 6 || it.notificationType === 7 || it.notificationType === 16)) {
        n += 1;
      }
    }
    return n;
  }

  private countUnreadPmTopics(): number {
    if (this.pmBox !== 'inbox') {
      return 0;
    }
    let n: number = 0;
    for (let i = 0; i < this.pmTopics.length; i++) {
      const pm: TopicSummary = this.pmTopics[i];
      if (pm.unseen || pm.unreadPosts > 0) {
        n += 1;
      }
    }
    return n;
  }

  private hasUnreadPm(): boolean {
    return this.unreadPmCount > 0 || this.countUnreadPmNotifications() > 0 || this.countUnreadPmTopics() > 0;
  }

  private resolvePmTargetFloor(live: TopicSummary): number {
    if (live.unreadPosts > 0 && live.lastReadPostNumber > 0) {
      return Math.min(Math.max(1, live.highestPostNumber), live.lastReadPostNumber + 1);
    }
    return live.lastReadPostNumber > 0 ? live.lastReadPostNumber : 1;
  }

  private openPrivateMessageRow(t: TopicSummary): void {
    const live: TopicSummary = this.resolveLivePm(t.id, t);
    const floor: number = this.resolvePmTargetFloor(live);
    this.onOpenPmTopic(live, floor);
  }

  private classifyNotificationCategory(t: number): NotificationFilterKey {
    // 对齐 Android `DiscourseNotificationKind` 枚举分类
    if (t === 2 || t === 3 || t === 9 || t === 11 || t === 38 || t === 802) {
      return 'replies';
    }
    if (t === 5 || t === 19 || t === 25 || t === 39 || t === 40 || t === 43 || t === 803 || t === 900) {
      return 'reactions';
    }
    if (t === 1 || t === 15 || t === 29 || t === 32 || t === 33) {
      return 'mentions';
    }
    return 'system';
  }

  private handleNotificationTap(item: NotificationItem): void {
    if (!item.read) {
      this.onMarkNotificationRead(item);
    }
    const t: number = item.notificationType;
    if (t === 12 || (item.badgeId > 0 && item.topicId <= 0)) {
      this.onOpenBadgeNotification(item);
      return;
    }
    if (item.chatChannelId > 0 || (t >= 29 && t <= 33)) {
      this.onOpenChatChannel(item.chatChannelId, item.chatMessageId);
      return;
    }
    if (t === 16 || (t === 6 && item.topicId <= 0)) {
      this.switchToSubTab('pm');
      return;
    }
    if (item.topicId > 0) {
      const focusFooter: boolean = item.badgeId <= 0 && this.classifyNotificationCategory(t) === 'reactions';
      this.onOpenTopicFloor(item.topicId, Math.max(1, item.postNumber), focusFooter);
      return;
    }
    if (t === 800 || item.actorUsername.trim().length > 0) {
      if (item.actorUsername.trim().length > 0) {
        this.onInspectUser(item.actorUsername.trim());
      }
    }
  }

  private getFilteredNotifications(): NotificationItem[] {
    if (this.notifFilter === 'all') {
      return this.notifications;
    }
    const out: NotificationItem[] = [];
    for (let i = 0; i < this.notifications.length; i++) {
      const item: NotificationItem = this.notifications[i];
      if (this.notifFilter === 'unread') {
        if (!item.read) {
          out.push(item);
        }
      } else if (this.classifyNotificationCategory(item.notificationType) === this.notifFilter) {
        out.push(item);
      }
    }
    return out;
  }

  @State private notifById: Map<number, NotificationItem> = new Map<number, NotificationItem>();
  @State private pmById: Map<number, TopicSummary> = new Map<number, TopicSummary>();
  @State private lastNotifId: number = -1;

  private rebuildNotificationIndex(): void {
    const next: Map<number, NotificationItem> = new Map<number, NotificationItem>();
    const filtered: NotificationItem[] = this.getFilteredNotifications();
    for (let i = 0; i < filtered.length; i++) {
      next.set(filtered[i].id, filtered[i]);
    }
    this.notifById = next;
    this.lastNotifId = filtered.length > 0 ? filtered[filtered.length - 1].id : -1;
  }

  private rebuildPmIndex(): void {
    const next: Map<number, TopicSummary> = new Map<number, TopicSummary>();
    for (let i = 0; i < this.pmTopics.length; i++) {
      next.set(this.pmTopics[i].id, this.pmTopics[i]);
    }
    this.pmById = next;
  }

  private resolveLiveNotification(id: number, fallback: NotificationItem): NotificationItem {
    return this.notifById.get(id) ?? fallback;
  }

  private resolveLivePm(id: number, fallback: TopicSummary): TopicSummary {
    return this.pmById.get(id) ?? fallback;
  }

  private isPmLastById(id: number): boolean {
    return this.pmTopics.length > 0 && this.pmTopics[this.pmTopics.length - 1].id === id;
  }

  private isPmVisitedRead(id: number, fallback: TopicSummary): boolean {
    const live: TopicSummary = this.resolveLivePm(id, fallback);
    return live.unreadPosts === 0 && !live.unseen;
  }

  private switchToSubTab(tab: MessagesViewTabKey): void {
    this.notifPullStatus = RefreshStatus.Inactive;
    this.pmPullStatus = RefreshStatus.Inactive;
    if (tab !== 'chat') {
      this.chatDirectoryLoading = false;
      this.chatDirectoryFailed = false;
    }
    this.subTab = tab;
    this.onSelectSubTab(tab);
    if (!this.isLoggedIn) {
      return;
    }
    if (tab === 'pm' && !this.pmInitialized && !this.pmLoading) {
      this.onRefreshPm();
    }
  }

  private returnNotificationsToTop(): void {
    this.notifFirstVisibleIdx = 0;
    this.onNotificationPosition(false);
    try {
      this.notifListScroller.scrollToIndex(0, false, ScrollAlign.START);
    } catch (_err) {
      // A newly mounted sub-tab already starts at index zero.
    }
  }

  private returnPmToTop(): void {
    this.pmFirstVisibleIdx = 0;
    try {
      this.pmListScroller.scrollToIndex(0, false, ScrollAlign.START);
    } catch (_err) {
      // A newly mounted sub-tab already starts at index zero.
    }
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

  @Builder
  private topNavTabItem(tab: MessagesViewTabKey, label: string) {
    Row() {
      Stack({ alignContent: Alignment.Bottom }) {
        Text(label)
          .fontSize(15)
          .fontWeight(this.subTab === tab ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.subTab === tab ? this.palette.inkPrimary : this.palette.inkSecondary)
          .height(48).maxLines(1)
        if (this.subTab === tab) {
          Row().width(14).height(3).borderRadius(1.5).backgroundColor(this.palette.tabIndicatorColor)
        }
      }
      if (tab === 'chat') {
        Stack({ alignContent: Alignment.Start }) {
          if (this.chatUnreadCount > 0) {
            Text(this.chatUnreadCount > 99 ? '99+' : this.chatUnreadCount.toString())
              .fontSize(10).lineHeight(11).fontWeight(FontWeight.Bold).fontColor(Color.White)
              .height(16).constraintSize({ minWidth: 16 })
              .padding({ left: this.chatUnreadCount < 10 ? 4 : 4.5, right: this.chatUnreadCount < 10 ? 4 : 4.5 })
              .textAlign(TextAlign.Center)
              .borderRadius(this.palette.isLightweight ? 3 : 8)
              .backgroundColor(this.palette.isLightweight ? '#E05A56' : '#D92D3F')
              .accessibilityText(this.chatUnreadCount.toString() + ' 条未读聊天')
          }
        }
        .constraintSize({ minWidth: 29 * this.fontScale }).margin({ left: 4 })
      }
    }
    .height(48).padding({ left: 3, right: 3 })
    .id('messages_header_tab_' + tab)
    .accessibilityDescription(this.subTab === tab ? '已选中' : '')
    .onClick(() => this.switchToSubTab(tab))
  }

  @Builder
  private pendingNotificationPill() {
    Row({ space: 5 }) {
      LinDoIcon({ name: 'Refresh', sizeVp: 13, color: this.palette.brandGold })
      Text('有新消息')
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette.brandGold)
        .maxLines(1)
    }
    .height(31)
    .padding({ left: 12, right: 12 })
    .margin({ top: 8 })
    .backgroundColor(this.palette.isDark ? '#1B202A' : this.palette.elevatedCardSurface)
    .borderRadius(this.palette.isLightweight ? 6 : 16)
    .border({ width: 0.6, color: withHexAlpha(this.palette.brandGold, '8C') })
    .onClick(() => {
      this.returnNotificationsToTop();
      this.onRefreshNotifications();
    })
  }

  @Builder
  private notificationsBody() {
    Column() {
      // 6 枚筛选（全部/未读/回复/表态/提及/系统，1:1 对齐 Android GoogleM3FilterPill）
      Scroll() {
        Row({ space: 4 }) {
          ForEach(NOTIF_FILTERS, (f: NotifFilterTab) => {
            Text(f.label)
              .fontSize(13)
              .fontWeight(this.notifFilter === f.key ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.notifFilter === f.key ? this.palette.activeChipText : this.palette.inkSecondary)
              .textAlign(TextAlign.Center)
              .constraintSize({ minWidth: 48, minHeight: 48 })
              .padding({ left: 2, right: 2 })
              .animation(this.enableAnimations ? { duration: 160, curve: Curve.EaseOut } : { duration: 0 })
              .onClick(() => {
                if (this.notifFilter !== f.key) {
                  this.notifFilter = f.key;
                  this.filterAutoFetches = 0;
                  this.onSelectFilter(f.key);
                  this.maybeAutoFetchForEmptyFilter();
                }
              })
          }, (f: NotifFilterTab) => 'nf_' + f.key)
        }
        .padding({ left: 12, right: 12 })
      }
      .width('100%')
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .backgroundColor(this.palette.cardSurface)
      .border({ width: { bottom: 0.5 }, color: this.palette.hairline })

      if (this.countUnread() === 0 && this.hasUnreadPm() && (this.notifFilter === 'all' || this.notifFilter === 'unread')) {
        Row({ space: 8 }) {
          LinDoIcon({ name: 'Inbox', sizeVp: 15, color: '#0EA5E9' })
          Text('你有未读私信，前往「私信」查看')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.inkPrimary)
            .layoutWeight(1)
          LinDoIcon({ name: 'ChevronRight', sizeVp: 14, color: this.palette.inkTertiary })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 10, bottom: 10 })
        .backgroundColor(this.palette.isDark ? '#380E7490' : '#140EA5E9')
        .border({ width: { bottom: 0.5 }, color: this.palette.hairline })
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.switchToSubTab('pm');
        })
      }

      if ((this.notificationsLoading || !this.notificationsInitialized) && this.notifications.length === 0 && this.notificationsError.length === 0) {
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
      } else if (this.notificationsError.length > 0 && this.notifications.length === 0) {
        Column() {
          LinDoStatusNotice({
            message: this.notificationsError,
            iconName: 'InfoCircle',
            actionLabel: LinDoCopy.RETRY,
            actionIconName: 'Refresh',
            emphasizeAction: false,
            showAction: true,
            palette: this.palette,
            onAction: () => {
              this.onRefreshNotifications();
            }
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else if (this.getFilteredNotifications().length === 0) {
        Refresh({ refreshing: $$this.notifPullRefreshing, builder: this.notifRefreshBuilder() }) {
          Scroll() {
            Column({ space: 10 }) {
              if (this.notifFilter !== 'all' && this.notificationsHasMore) {
                if (this.notificationsLoadingMore || (this.filterAutoFetches < 2 && this.notificationsError.length === 0)) {
                  LinDoLoadingIndicator({
                    label: '正在筛选更早通知',
                    palette: this.palette,
                    enableAnimations: this.enableAnimations
                  })
                } else {
                  LinDoEmptyState({
                    message: this.notifFilter === 'unread' ? '已加载通知中暂无未读通知' : '已加载通知中暂无此类通知',
                    actionLabel: '加载更早通知',
                    palette: this.palette,
                    enableAnimations: this.enableAnimations,
                    onAction: () => {
                      this.onLoadMoreNotifications();
                    }
                  })
                }
              } else {
                LinDoEmptyState({
                  message: this.notifFilter === 'unread' ? '暂无未读通知' : '暂无通知',
                  actionLabel: '刷新',
                  showMascot: this.notifFilter === 'all',
                  palette: this.palette,
                  enableAnimations: this.enableAnimations,
                  onAction: () => {
                    this.onRefreshNotifications();
                  }
                })
              }
            }
            .width('100%')
            .constraintSize({ minHeight: '100%' })
            .padding({ bottom: this.bottomClearanceVp })
            .justifyContent(FlexAlign.Center)
          }
          .width('100%')
          .height('100%')
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        }
        .pullDownRatio(HARMONY_REFRESH_PULL_DOWN_RATIO)
        .refreshOffset(88)
        .pullToRefresh(true)
        .onStateChange((state: RefreshStatus) => {
          this.notifPullStatus = state;
        })
        .onRefreshing(() => {
          this.triggerNotifPullRefresh();
        })
        .layoutWeight(1)
        .width('100%')
      } else {
        Stack({ alignContent: Alignment.Top }) {
          Refresh({ refreshing: $$this.notifPullRefreshing, builder: this.notifRefreshBuilder() }) {
            List({ scroller: this.notifListScroller }) {
              if (this.notificationsError.length > 0) {
                ListItem() {
                  LinDoLoadFailure({
                    message: this.notificationsError,
                    palette: this.palette,
                    onRetry: () => {
                      this.onRefreshNotifications();
                    }
                  })
                }
              }

              ForEach(this.getFilteredNotifications(), (item: NotificationItem) => {
                ListItem() {
                  LinDoNotificationRow({
                    item: this.resolveLiveNotification(item.id, item),
                    palette: this.palette,
                    fontScale: this.fontScale,
                    showDivider: item.id !== this.lastNotifId,
                    readState: this.resolveLiveNotification(item.id, item).read ? 1 : 0,
                    enableAnimations: this.enableAnimations,
                    homeReady: this.homeReady,
                    onTap: () => {
                      this.handleNotificationTap(this.resolveLiveNotification(item.id, item));
                    },
                    onInspectUser: (uname: string) => {
                      this.onInspectUser(uname);
                    }
                  })
                }
              }, (item: NotificationItem) => 'notif_' + item.id.toString())

              ListItem() {
                LinearPulseLoadingFooter({
                  loading: this.notificationsLoadingMore,
                  hasMore: this.notificationsHasMore,
                  atEnd: !this.notificationsHasMore && !this.notificationsLoadingMore && !this.notificationsLoadMoreError,
                  isError: this.notificationsLoadMoreError,
                  moreText: this.notifFilter !== 'all' ? '加载更早通知' : '加载更多',
                  palette: this.palette,
                  enableAnimations: this.enableAnimations,
                  onLoadMore: () => {
                    this.onLoadMoreNotifications();
                  }
                })
              }

              ListItem() {
                Row().height(this.bottomClearanceVp)
              }
            }
            .width('100%')
            .height('100%')
            .backgroundColor(this.palette.cardSurface)
            .friction(HARMONY_LIST_FRICTION)
            .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
            .cachedCount(HARMONY_LIST_CACHED_COUNT)
            .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
            .onScrollIndex((first: number, end: number) => {
              if ((this.notifFirstVisibleIdx > 0) !== (first > 0)) {
                this.onNotificationPosition(first > 0);
              }
              this.notifFirstVisibleIdx = first;
              const filteredLen: number = this.getFilteredNotifications().length;
              const allowAutoFilterLoad: boolean =
                this.notifFilter === 'all' || filteredLen >= 10 || first > 0;
              if (
                allowAutoFilterLoad &&
                this.notificationsHasMore &&
                !this.notificationsLoadingMore &&
                !this.notificationsLoading &&
                !this.notificationsLoadMoreError &&
                this.notificationsError.length === 0 &&
                filteredLen > 0 &&
                end >= filteredLen - 3
              ) {
                this.onLoadMoreNotifications();
              }
            })
            .onReachEnd(() => {
              const filteredLen: number = this.getFilteredNotifications().length;
              const allowAutoFilterLoad: boolean =
                this.notifFilter === 'all' || filteredLen >= 10 || this.notifFirstVisibleIdx > 0;
              if (
                allowAutoFilterLoad &&
                this.notificationsHasMore &&
                !this.notificationsLoadingMore &&
                !this.notificationsLoading &&
                !this.notificationsLoadMoreError &&
                this.notificationsError.length === 0
              ) {
                this.onLoadMoreNotifications();
              }
            })
          }
          .pullDownRatio(HARMONY_REFRESH_PULL_DOWN_RATIO)
          .refreshOffset(88)
          .pullToRefresh(true)
          .onStateChange((state: RefreshStatus) => {
            this.notifPullStatus = state;
          })
          .onRefreshing(() => {
            this.triggerNotifPullRefresh();
          })
          .width('100%')
          .height('100%')
          if (this.pendingNotifications && !this.notificationsLoading) {
            this.pendingNotificationPill()
          }
        }
        .layoutWeight(1)
        .width('100%')
      }
    }
    .layoutWeight(1)
    .width('100%')
  }

  @Builder
  private pmBody() {
    Column() {
      // 统一二级筛选栏：收件箱 / 已发送 / 归档（与通知页、聊天页 1:1 统一外观）
      Scroll() {
        Row({ space: 4 }) {
          ForEach(PM_BOXES, (box: PmBoxTab) => {
            Text(box.label)
              .fontSize(13)
              .fontWeight(this.pmBox === box.key ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.pmBox === box.key ? this.palette.activeChipText : this.palette.inkSecondary)
              .textAlign(TextAlign.Center)
              .constraintSize({ minWidth: 48, minHeight: 48 })
              .padding({ left: 6, right: 6 })
              .animation(this.enableAnimations ? { duration: 160, curve: Curve.EaseOut } : { duration: 0 })
              .onClick(() => {
                if (this.pmBox !== box.key) {
                  this.onSelectPmBox(box.key);
                }
              })
          }, (box: PmBoxTab) => 'pm_box_' + box.key)
        }
        .padding({ left: 12, right: 12 })
      }
      .width('100%')
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .backgroundColor(this.palette.cardSurface)
      .border({ width: { bottom: 0.5 }, color: this.palette.hairline })

      if ((this.pmLoading || !this.pmInitialized) && this.pmTopics.length === 0 && this.pmError.length === 0) {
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
      } else if (this.pmError.length > 0 && this.pmTopics.length === 0) {
        Column() {
          LinDoStatusNotice({
            message: this.pmError,
            iconName: 'InfoCircle',
            actionLabel: LinDoCopy.RETRY,
            actionIconName: 'Refresh',
            emphasizeAction: false,
            showAction: true,
            palette: this.palette,
            onAction: () => {
              this.onRefreshPm();
            }
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else if (this.pmTopics.length === 0) {
        Refresh({ refreshing: $$this.pmPullRefreshing, builder: this.pmRefreshBuilder() }) {
          Scroll() {
            Column() {
              LinDoEmptyState({
                message: this.pmBox === 'sent'
                  ? '暂无已发送私信'
                  : (this.pmBox === 'archive' ? '暂无归档私信' : LinDoCopy.EMPTY_PRIVATE_MESSAGES),
                actionLabel: this.pmBox === 'inbox' ? LinDoCopy.MSG_WRITE_PM : '',
                showMascot: this.pmBox === 'inbox',
                palette: this.palette,
                enableAnimations: this.enableAnimations,
                onAction: () => {
                  this.onComposePm();
                }
              })
            }
            .width('100%')
            .constraintSize({ minHeight: '100%' })
            .padding({ bottom: this.bottomClearanceVp })
            .justifyContent(FlexAlign.Center)
          }
          .width('100%')
          .height('100%')
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        }
        .pullDownRatio(HARMONY_REFRESH_PULL_DOWN_RATIO)
        .refreshOffset(88)
        .pullToRefresh(true)
        .onStateChange((state: RefreshStatus) => {
          this.pmPullStatus = state;
        })
        .onRefreshing(() => {
          this.triggerPmPullRefresh();
        })
        .layoutWeight(1)
        .width('100%')
      } else {
        Refresh({ refreshing: $$this.pmPullRefreshing, builder: this.pmRefreshBuilder() }) {
          List({ scroller: this.pmListScroller }) {
            ForEach(this.pmTopics, (pm: TopicSummary) => {
              ListItem() {
                Column() {
                  Row({ space: 0 }) {
                    TopicRow({
                      topic: this.resolveLivePm(pm.id, pm),
                      palette: this.palette,
                      fontScale: this.fontScale,
                      selected: this.isWideSplit && this.selectedTopicId === pm.id,
                      isCompact: true,
                      isWideSplit: this.isWideSplit,
                      showDivider: false,
                      isVisitedRead: this.isPmVisitedRead(pm.id, pm),
                      onOpenTopic: (t: TopicSummary) => {
                        this.openPrivateMessageRow(t);
                      },
                      onInspectUser: (uname: string) => {
                        this.onInspectUser(uname);
                      }
                    })
                      .layoutWeight(1)

                    if (this.pmBox === 'inbox' || this.pmBox === 'archive') {
                      Stack({ alignContent: Alignment.Center }) {
                        LinDoIcon({
                          name: this.pmBox === 'archive' ? 'Inbox' : 'Archive',
                          sizeVp: 18,
                          color: this.palette.inkSecondary
                        })
                      }
                      .width(44)
                      .height(44)
                      .margin({ right: 6 })
                      .id('pm_row_move_' + pm.id.toString())
                      .accessibilityText(this.pmBox === 'archive' ? '移回收件箱' : '归档私信')
                      .onClick(() => {
                        this.pendingMovePm = this.resolveLivePm(pm.id, pm);
                      })
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  if (!this.isPmLastById(pm.id)) {
                    Divider()
                      .color(this.palette.hairline)
                      .strokeWidth(0.5)
                      .margin({ left: 16, right: 16 })
                  }
                }
                .width('100%')
              }
            }, (pm: TopicSummary) => 'pm_' + pm.id.toString() + '_' + this.pmBox)

            ListItem() {
              LinearPulseLoadingFooter({
                loading: this.pmLoading && this.pmTopics.length > 0 && !this.pmPullRefreshing,
                hasMore: this.pmHasMore,
                atEnd: !this.pmHasMore && !this.pmLoading && this.pmError.length === 0,
                isError: this.pmError.length > 0,
                errorText: this.pmError.length > 0 ? this.pmError : '网络异常，点击重试',
                palette: this.palette,
                enableAnimations: this.enableAnimations,
                onLoadMore: () => {
                  this.onLoadMorePm();
                }
              })
            }

            ListItem() {
              Row().height(this.bottomClearanceVp)
            }
          }
          .width('100%')
          .height('100%')
          .backgroundColor(this.palette.cardSurface)
          .friction(HARMONY_LIST_FRICTION)
          .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
          .cachedCount(HARMONY_LIST_CACHED_COUNT)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .onScrollIndex((first: number, end: number) => {
            this.pmFirstVisibleIdx = first;
            if (
              this.pmHasMore &&
              !this.pmLoading &&
              this.pmError.length === 0 &&
              this.pmTopics.length > 0 &&
              end >= this.pmTopics.length - 3
            ) {
              this.onLoadMorePm();
            }
          })
          .onReachEnd(() => {
            if (this.pmHasMore && !this.pmLoading && this.pmError.length === 0) {
              this.onLoadMorePm();
            }
          })
        }
        .pullDownRatio(HARMONY_REFRESH_PULL_DOWN_RATIO)
        .refreshOffset(88)
        .pullToRefresh(true)
        .onStateChange((state: RefreshStatus) => {
          this.pmPullStatus = state;
        })
        .onRefreshing(() => {
          this.triggerPmPullRefresh();
        })
        .layoutWeight(1)
        .width('100%')
      }
    }
    .layoutWeight(1)
    .width('100%')
  }

  @Builder
  private chatBody() {
    Column() {
      // 统一二级筛选栏：全部 / 私聊 / 频道 / 未读（与通知页、私信页 1:1 统一外观）
      Scroll() {
        Row({ space: 4 }) {
          ForEach(CHAT_FILTER_TABS, (label: string) => {
            Text(label)
              .fontSize(13)
              .fontWeight(this.chatFilter === label ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.chatFilter === label ? this.palette.activeChipText : this.palette.inkSecondary)
              .textAlign(TextAlign.Center)
              .constraintSize({ minWidth: 48, minHeight: 48 })
              .padding({ left: 6, right: 6 })
              .animation(this.enableAnimations ? { duration: 160, curve: Curve.EaseOut } : { duration: 0 })
              .onClick(() => {
                this.chatFilter = label;
              })
          }, (label: string) => 'chat_f_' + label)
        }
        .padding({ left: 12, right: 12 })
      }
      .width('100%')
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .backgroundColor(this.palette.cardSurface)
      .border({ width: { bottom: 0.5 }, color: this.palette.hairline })

      ChatPanelOverlay({
        palette: this.palette,
        fontScale: this.fontScale,
        topAvoidVp: 0,
        bottomAvoidVp: this.bottomClearanceVp,
        windowWidthVp: this.windowWidthVp,
        covered: !this.isTabActive || this.chatRoomOpen,
        currentUserId: this.currentUserId,
        currentUsername: this.currentUsername,
        activeChannelId: 0,
        verifyRestoreSignal: this.chatVerifyRestoreSignal,
        nudgeSignal: this.chatNudgeSignal,
        enableAnimations: this.enableAnimations,
        embeddedDirectoryMode: true,
        externalFilter: this.chatFilter,
        directoryRefreshSignal: this.chatRefreshSignal,
        onChangeChannel: (chId: number) => {
          if (chId > 0) {
            this.onOpenChatChannel(chId, 0);
          }
        },
        onDirectoryStateChanged: (loading: boolean, failed: boolean) => {
          this.chatDirectoryLoading = loading;
          this.chatDirectoryFailed = failed;
        },
        onTriggerVerify: () => {
          this.onTriggerVerify();
        },
        onInspectUser: (uname: string) => {
          this.onInspectUser(uname);
        },
        onUnreadChanged: (count: number) => {
          this.onChatUnreadChanged(count);
        },
        onToast: (msg: string) => {
          this.onToast(msg);
        }
      })
        .layoutWeight(1)
        .width('100%')
    }
    .layoutWeight(1)
    .width('100%')
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
        Column() {
        Stack({ alignContent: Alignment.TopStart }) {
          GlassTitleBar({
            palette: this.palette,
            heightVp: this.topAvoidVp + (this.isLoggedIn ? 96 : 48),
            surfaceColor: this.palette.isLightweight ? this.palette.cardSurface : (this.palette.isDark ? '#C2101217' : '#C7F4F6F8'),
            surfaceShadow: { radius: 8, color: this.palette.isDark ? '#26000000' : '#0D0F172A', offsetX: 0, offsetY: 2 }
          })
          // 2 行式「消息」顶栏：Row 1 标题与操作按钮，Row 2 通知 / 私信 / 聊天 标签
          Column() {
            Row() {
              Text(LinDoCopy.TAB_MESSAGES)
                .fontSize(22)
                  .letterSpacing(-0.4)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.inkPrimary)

              Blank()

              if (!this.isLoggedIn) {
                Text('登录')
                  .fontSize(14)
                  .fontWeight(600)
                  .fontColor(this.palette.activeChipText)
                  .padding({ left: 10, right: 6, top: 6, bottom: 6 })
                  .id('messages_header_login')
                  .onClick(() => {
                    this.onRequireLogin();
                  })
              } else {
                if (this.subTab === 'notifications') {
                  if (this.countUnread() > 0 || this.globalUnreadCount > 0) {
                    Text(LinDoCopy.MSG_MARK_ALL_READ)
                      .fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.palette.inkSecondary)
                      .height(48).padding({ left: 12, right: 12 }).maxLines(1)
                      .enabled(!this.notificationsLoading)
                      .onClick(() => { this.showMarkReadConfirm = true; })
                  }
                  Stack({ alignContent: Alignment.Center }) {
                    RefreshActionIcon({ palette: this.palette, loading: this.notificationsLoading,
                      failed: this.notificationsError.length > 0, animate: this.enableAnimations })
                  }
                  .height(48).width(48).enabled(!this.notificationsLoading)
                  .accessibilityText('刷新通知')
                  .onClick(() => this.onRefreshNotifications())
                } else if (this.subTab === 'pm') {
                  Stack({ alignContent: Alignment.Center }) {
                    LinDoIcon({ name: 'Edit', sizeVp: 20, color: this.palette.activeChipText })
                  }
                  .width(48).height(48)
                  .id('messages_header_compose_pm')
                  .accessibilityText('写私信')
                  .onClick(() => this.onComposePm())
                  Stack({ alignContent: Alignment.Center }) {
                    RefreshActionIcon({ palette: this.palette, loading: this.pmLoading,
                      failed: this.pmError.length > 0, animate: this.enableAnimations })
                  }
                  .height(48).width(48).enabled(!this.pmLoading)
                  .accessibilityText('刷新私信')
                  .onClick(() => this.onRefreshPm())
                } else {
                  Stack({ alignContent: Alignment.Center }) {
                    RefreshActionIcon({ palette: this.palette, loading: this.chatDirectoryLoading,
                      failed: this.chatDirectoryFailed, animate: this.enableAnimations })
                  }
                  .height(48).width(48).enabled(!this.chatDirectoryLoading)
                  .accessibilityText('刷新聊天')
                  .onClick(() => {
                    this.chatRefreshSignal += 1;
                  })
                }
              }
            }
            .width('100%')
            .height(48 + this.topAvoidVp)
            .padding({ left: 16, right: 16, top: this.topAvoidVp })
            .alignItems(VerticalAlign.Center)

            if (this.isLoggedIn) {
              Scroll() {
                Row({ space: 18 }) {
                  this.topNavTabItem('notifications', LinDoCopy.MSG_TAB_NOTIFICATIONS)
                  this.topNavTabItem('pm', LinDoCopy.MSG_TAB_PRIVATE_MESSAGES)
                  this.topNavTabItem('chat', LinDoCopy.MSG_TAB_CHAT)
                }
              }
              .width('100%').height(48).padding({ left: 16, right: 16 })
              .align(Alignment.Start)
              .scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
            }
          }
          .width('100%')
        }
        .width('100%')

        Divider().color(this.palette.hairline).strokeWidth(0.5)

        if (!this.isLoggedIn) {
          Column() {
            LinDoStatusNotice({
              message: LinDoCopy.GUEST_MESSAGES_NOTICE,
              iconName: 'FaLock',
              actionLabel: LinDoCopy.GO_LOGIN,
              emphasizeAction: true,
              showAction: true,
              palette: this.palette,
              onAction: () => {
                this.onRequireLogin();
              }
            })
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .padding({ bottom: this.bottomClearanceVp })
        } else if (this.subTab === 'notifications') {
          this.notificationsBody()
        } else if (this.subTab === 'pm') {
          this.pmBody()
        } else {
          this.chatBody()
        }
        }
        .width('100%')
        .constraintSize({ maxWidth: 840 })
        .height('100%')
      }
      .width('100%')
      .height('100%')
      .alignItems(HorizontalAlign.Center)
      .backgroundColor(this.palette.cardSurface)

      if (this.pendingMovePm !== null) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#66000000')
            .transition(this.scrimTransition())
            .onClick(() => {
              if (!this.movingPmBusy) {
                this.pendingMovePm = null;
              }
            })

          Column({ space: 12 }) {
            Text(this.pmBox === 'archive' ? '移回收件箱？' : '归档这条私信？')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
              .width('100%')
            Text(
              this.pmBox === 'archive'
                ? ('将「' + this.pendingMovePm.title + '」移回私信收件箱？')
                : ('将「' + this.pendingMovePm.title + '」移入归档，随时可在归档中查看或恢复。')
            )
              .fontSize(13.5)
              .lineHeight(19)
              .fontColor(this.palette.inkSecondary)
              .width('100%')

            Row({ space: 10 }) {
              Button(LinDoCopy.CANCEL)
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .enabled(!this.movingPmBusy)
                .backgroundColor(this.palette.subtleSurface)
                .fontColor(this.palette.inkPrimary)
                .fontSize(13.5)
                .onClick(() => {
                  this.pendingMovePm = null;
                })
              Button(this.movingPmBusy ? '处理中…' : (this.pmBox === 'archive' ? '移回收件箱' : '归档'))
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .enabled(!this.movingPmBusy)
                .backgroundColor(this.palette.publishBtnBg)
                .fontColor(this.palette.publishBtnContent)
                .fontSize(13.5)
                .fontWeight(600)
                .onClick(() => {
                  this.confirmMovePrivateMessage();
                })
            }
            .width('100%')
          }
          .width('84%')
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

      if (this.showMarkReadConfirm) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#66000000')
            .transition(this.scrimTransition())
            .onClick(() => {
              this.showMarkReadConfirm = false;
            })

          Column({ space: 12 }) {
            Text('要将通知全部标为已读吗？')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
              .width('100%')
            Text('确认将当前账号下的所有未读消息通知标记为已读？')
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
                .fontSize(13.5)
                .onClick(() => {
                  this.showMarkReadConfirm = false;
                })
              Button('标为已读')
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .backgroundColor(this.palette.publishBtnBg)
                .fontColor(this.palette.publishBtnContent)
                .fontSize(13.5)
                .fontWeight(600)
                .onClick(() => {
                  this.showMarkReadConfirm = false;
                  this.onMarkAllRead();
                })
            }
            .width('100%')
          }
          .width('84%')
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
    }
    .width('100%')
    .height('100%')
  }
}
