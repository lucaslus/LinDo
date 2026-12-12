import { TopicRow } from '../components/TopicRow';
import { LinDoCopy } from '../core/copy/LinDoCopy';
import {
  NotificationFilterKey,
  NotificationItem,
  PrivateMessageBoxKey,
  TopicSummary
} from '../core/model/LinuxDoModels';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette } from '../core/theme/LinDoPalette';
import {
  BackNavigationBridge,
  HARMONY_LIST_CACHED_COUNT,
  HARMONY_LIST_FLING_SPEED_LIMIT,
  HARMONY_LIST_FRICTION,
  HARMONY_REFRESH_OFFSET_VP,
  HARMONY_REFRESH_PULL_DOWN_RATIO
} from '../state/AppState';
import { LinDoIcon } from '../ui/components/LinDoIcons';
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

/**
 * 1:1 复刻 Android 消息页：
 * - 顶栏：左侧 `通知 / 私信 / 聊天` 标签（`16fp Bold` / `15fp Regular` + `20×2.5vp` 指示条 + 聊天 `8vp` `#EF4444` 未读红点）；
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
  @Prop currentUsername: string = '';
  @Prop isWideSplit: boolean = false;
  @Prop selectedTopicId: number = 0;
  @Prop chatUnread: boolean = false;
  @Prop globalUnreadCount: number = 0;
  @Prop unreadPmCount: number = 0;
  @Prop @Watch('onExternalSubTabChanged') selectedSubTab: MessagesViewTabKey = 'notifications';
  @Prop @Watch('onExternalFilterChanged') selectedFilter: NotificationFilterKey = 'all';
  @Prop enableAnimations: boolean = true;

  @Prop @Watch('onNotificationsDataChanged') notifications: NotificationItem[] = [];
  @Prop @Watch('onNotifLoadingChanged') notificationsLoading: boolean = false;
  @Prop notificationsInitialized: boolean = false;
  @Prop @Watch('onNotificationsDataChanged') notificationsLoadingMore: boolean = false;
  @Prop notificationsHasMore: boolean = false;
  @Prop notificationsError: string = '';

  @Prop pmTopics: TopicSummary[] = [];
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
  onInspectUser: (username: string) => void = () => {};
  onOpenChatWeb: () => void = () => {};
  onSubOverlayChanged: (active: boolean) => void = () => {};

  @State private subTab: MessagesViewTabKey = 'notifications';
  @State private notifFilter: NotificationFilterKey = 'all';
  @State private filterAutoFetches: number = 0;
  @State @Watch('notifySubOverlayState') private showMarkReadConfirm: boolean = false;
  @State @Watch('notifySubOverlayState') private showPmManagerSheet: boolean = false;
  @State private notifPullRefreshing: boolean = false;
  @State private pmPullRefreshing: boolean = false;
  @State private notifPullStatus: RefreshStatus = RefreshStatus.Inactive;
  @State private pmPullStatus: RefreshStatus = RefreshStatus.Inactive;
  private notifRefreshFallbackTimerId: number = -1;
  private pmRefreshFallbackTimerId: number = -1;
  private backInterceptorId: number = 0;

  aboutToAppear(): void {
    this.subTab = this.selectedSubTab;
    this.notifFilter = this.selectedFilter;
    this.backInterceptorId = BackNavigationBridge.register((): boolean => this.handleMessagesBackPress(), 10);
    this.maybeAutoFetchForEmptyFilter();
  }

  aboutToDisappear(): void {
    if (this.backInterceptorId > 0) {
      BackNavigationBridge.unregister(this.backInterceptorId);
      this.backInterceptorId = 0;
    }
    this.clearNotifRefreshTimer();
    this.clearPmRefreshTimer();
    this.onSubOverlayChanged(false);
  }

  private notifySubOverlayState(): void {
    this.onSubOverlayChanged(this.showMarkReadConfirm || this.showPmManagerSheet);
  }

  private handleMessagesBackPress(): boolean {
    if (this.showMarkReadConfirm) {
      this.showMarkReadConfirm = false;
      return true;
    }
    if (this.showPmManagerSheet) {
      this.showPmManagerSheet = false;
      return true;
    }
    return false;
  }

  private openPmManagerSheet(): void {
    this.showPmManagerSheet = true;
    if (this.isLoggedIn && !this.pmInitialized && !this.pmLoading) {
      this.onRefreshPm();
    }
  }

  onExternalSubTabChanged(): void {
    if (this.selectedSubTab !== 'chat' && this.selectedSubTab !== this.subTab) {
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
    this.maybeAutoFetchForEmptyFilter();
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
      this.openPmManagerSheet();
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

  private resolveLiveNotification(id: number, fallback: NotificationItem): NotificationItem {
    for (let i = 0; i < this.notifications.length; i++) {
      if (this.notifications[i].id === id) {
        return this.notifications[i];
      }
    }
    return fallback;
  }

  private isNotificationLastById(id: number): boolean {
    const list: NotificationItem[] = this.getFilteredNotifications();
    return list.length > 0 && list[list.length - 1].id === id;
  }

  private resolveLivePm(id: number, fallback: TopicSummary): TopicSummary {
    for (let i = 0; i < this.pmTopics.length; i++) {
      if (this.pmTopics[i].id === id) {
        return this.pmTopics[i];
      }
    }
    return fallback;
  }

  private isPmLastById(id: number): boolean {
    return this.pmTopics.length > 0 && this.pmTopics[this.pmTopics.length - 1].id === id;
  }

  private isPmVisitedRead(id: number, fallback: TopicSummary): boolean {
    const live: TopicSummary = this.resolveLivePm(id, fallback);
    return live.unreadPosts === 0 && !live.unseen;
  }

  private tabDotColor(tab: MessagesViewTabKey): string {
    if (tab === 'chat' && this.chatUnread) {
      return '#EF4444';
    }
    if (tab === 'pm' && this.hasUnreadPm()) {
      return '#0EA5E9';
    }
    if (tab === 'notifications' && this.countUnread() > 0) {
      return this.palette.brandGold;
    }
    return '';
  }

  private switchToSubTab(tab: MessagesViewTabKey): void {
    if (tab === 'chat') {
      this.onOpenChatWeb();
      return;
    }
    this.notifPullStatus = RefreshStatus.Inactive;
    this.pmPullStatus = RefreshStatus.Inactive;
    this.subTab = tab;
    this.onSelectSubTab(tab);
    if (!this.isLoggedIn) {
      return;
    }
    if (tab === 'pm') {
      if (this.pmBox !== 'inbox') {
        this.onSelectPmBox('inbox');
      } else if (!this.pmLoading) {
        this.onRefreshPm();
      }
    } else if (!this.notificationsLoading) {
      this.onRefreshNotifications();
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
    Column({ space: 4 }) {
      Row({ space: 4 }) {
        Text(label)
          .fontSize(this.subTab === tab ? 16 : 15)
          .fontWeight(this.subTab === tab ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.subTab === tab ? this.palette.inkPrimary : this.palette.inkSecondary)

        if (this.tabDotColor(tab).length > 0) {
          Row()
            .width(7.5)
            .height(7.5)
            .borderRadius(3.75)
            .backgroundColor(this.tabDotColor(tab))
            .margin({ bottom: 7 })
        }
      }
      .alignItems(VerticalAlign.Center)

      Column()
        .width(14)
        .height(3)
        .borderRadius(1.5)
        .backgroundColor(this.subTab === tab ? this.palette.tabIndicatorColor : Color.Transparent)
        .animation(this.enableAnimations ? { duration: 180, curve: Curve.EaseOut } : { duration: 0 })
    }
    .alignItems(HorizontalAlign.Center)
    .padding({ left: 3, right: 3, top: 6, bottom: 2 })
    .onClick(() => {
      this.switchToSubTab(tab);
    })
  }

  @Builder
  private notificationsBody() {
    Column() {
      // 6 枚筛选（全部/未读/回复/表态/提及/系统，1:1 对齐 Android GoogleM3FilterPill）
      Scroll() {
        Row({ space: 14 }) {
          ForEach(NOTIF_FILTERS, (f: NotifFilterTab) => {
            Text(f.label)
              .fontSize(13)
              .fontWeight(this.notifFilter === f.key ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.notifFilter === f.key ? this.palette.activeChipText : this.palette.inkSecondary)
              .textAlign(TextAlign.Center)
              .constraintSize({ minWidth: 44 })
              .padding({ left: 2, right: 2, top: 10, bottom: 10 })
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
        .padding({ left: 14, right: 14 })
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
        .refreshOffset(HARMONY_REFRESH_OFFSET_VP)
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
        Refresh({ refreshing: $$this.notifPullRefreshing, builder: this.notifRefreshBuilder() }) {
          List() {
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
                  showDivider: !this.isNotificationLastById(item.id),
                  readState: this.resolveLiveNotification(item.id, item).read ? 1 : 0,
                  enableAnimations: this.enableAnimations,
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
              if (this.notifFilter !== 'all' && this.notificationsHasMore && this.getFilteredNotifications().length < 10) {
                Row({ space: 6 }) {
                  if (this.notificationsLoadingMore) {
                    LinDoLoadingIndicator({
                      label: LinDoCopy.LOADING,
                      palette: this.palette,
                      compact: true,
                      enableAnimations: this.enableAnimations
                    })
                  } else {
                    Text('加载更早通知')
                      .fontSize(13.5)
                      .fontWeight(600)
                      .fontColor(this.palette.activeChipText)
                      .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                      .onClick(() => {
                        this.onLoadMoreNotifications();
                      })
                  }
                }
                .width('100%')
                .padding({ top: 8, bottom: 8 })
                .justifyContent(FlexAlign.Center)
              } else {
                LinearPulseLoadingFooter({
                  loading: this.notificationsLoadingMore,
                  hasMore: this.notificationsHasMore,
                  atEnd: !this.notificationsHasMore && !this.notificationsLoadingMore,
                  palette: this.palette,
                  enableAnimations: this.enableAnimations,
                  onLoadMore: () => {
                    this.onLoadMoreNotifications();
                  }
                })
              }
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
          .onReachEnd(() => {
            if (this.notificationsHasMore && !this.notificationsLoadingMore && !this.notificationsLoading) {
              this.onLoadMoreNotifications();
            }
          })
        }
        .pullDownRatio(HARMONY_REFRESH_PULL_DOWN_RATIO)
        .refreshOffset(HARMONY_REFRESH_OFFSET_VP)
        .pullToRefresh(true)
        .onStateChange((state: RefreshStatus) => {
          this.notifPullStatus = state;
        })
        .onRefreshing(() => {
          this.triggerNotifPullRefresh();
        })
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
                message: LinDoCopy.EMPTY_PRIVATE_MESSAGES,
                actionLabel: LinDoCopy.MSG_WRITE_PM,
                showMascot: true,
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
        .refreshOffset(HARMONY_REFRESH_OFFSET_VP)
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
          List() {
            ForEach(this.pmTopics, (pm: TopicSummary) => {
              ListItem() {
                TopicRow({
                  topic: this.resolveLivePm(pm.id, pm),
                  palette: this.palette,
                  fontScale: this.fontScale,
                  selected: this.isWideSplit && this.selectedTopicId === pm.id,
                  isCompact: true,
                  isWideSplit: this.isWideSplit,
                  showDivider: !this.isPmLastById(pm.id),
                  isVisitedRead: this.isPmVisitedRead(pm.id, pm),
                  onOpenTopic: (t: TopicSummary) => {
                    this.openPrivateMessageRow(t);
                  },
                  onInspectUser: (uname: string) => {
                    this.onInspectUser(uname);
                  }
                })
              }
            }, (pm: TopicSummary) => 'pm_' + pm.id.toString())

            ListItem() {
              LinearPulseLoadingFooter({
                loading: this.pmLoading && this.pmTopics.length > 0 && !this.pmPullRefreshing,
                hasMore: this.pmHasMore,
                atEnd: !this.pmHasMore && !this.pmLoading,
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
          .onReachEnd(() => {
            if (this.pmHasMore && !this.pmLoading) {
              this.onLoadMorePm();
            }
          })
        }
        .pullDownRatio(HARMONY_REFRESH_PULL_DOWN_RATIO)
        .refreshOffset(HARMONY_REFRESH_OFFSET_VP)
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
  private pmManagerSheet() {
    Column() {
      Row({ space: 6 }) {
        Stack({ alignContent: Alignment.Center }) {
          LinDoIcon({ name: 'ArrowLeft', sizeVp: 20, color: this.palette.inkPrimary })
        }
        .width(42)
        .height(42)
        .onClick(() => {
          this.showPmManagerSheet = false;
        })

        Text('站内私信')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.inkPrimary)
          .layoutWeight(1)

        Row({ space: 4 }) {
          LinDoIcon({ name: 'Edit', sizeVp: 14, color: this.palette.publishBtnContent })
          Text(LinDoCopy.MSG_WRITE_PM)
            .fontSize(12.5)
            .fontWeight(600)
            .fontColor(this.palette.publishBtnContent)
        }
        .height(32)
        .padding({ left: 11, right: 12 })
        .borderRadius(16)
        .backgroundColor(this.palette.publishBtnBg)
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.showPmManagerSheet = false;
          this.onComposePm();
        })

        Stack({ alignContent: Alignment.Center }) {
          LinDoIcon({ name: 'Refresh', sizeVp: 18, color: this.palette.inkPrimary })
        }
        .width(36)
        .height(36)
        .onClick(() => {
          this.onRefreshPm();
        })
      }
      .width('100%')
      .height(52 + this.topAvoidVp)
      .padding({ left: 8, right: 14, top: this.topAvoidVp })
      .backgroundColor(this.palette.cardSurface)
      .border({ width: { bottom: 0.5 }, color: this.palette.hairline })

      // 收件箱 / 已发送 / 归档
      Row({ space: 18 }) {
        ForEach(PM_BOXES, (box: PmBoxTab) => {
          Column({ space: 4 }) {
            Text(box.label)
              .fontSize(14)
              .fontWeight(this.pmBox === box.key ? 600 : FontWeight.Normal)
              .fontColor(this.pmBox === box.key ? this.palette.inkPrimary : this.palette.inkTertiary)
            Column()
              .width(18)
              .height(2)
              .borderRadius(1)
              .backgroundColor(this.pmBox === box.key ? this.palette.tabIndicatorColor : Color.Transparent)
          }
          .alignItems(HorizontalAlign.Center)
          .padding({ top: 10, bottom: 6 })
          .onClick(() => {
            this.onSelectPmBox(box.key);
          })
        }, (box: PmBoxTab) => 'pm_mgr_box_' + box.key)
      }
      .width('100%')
      .padding({ left: 16, right: 16 })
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
        Column() {
          LinDoEmptyState({
            message: this.pmBox === 'archive' ? '暂无归档会话' : LinDoCopy.EMPTY_PRIVATE_MESSAGES,
            actionLabel: this.pmBox === 'archive' ? '' : LinDoCopy.MSG_WRITE_PM,
            showMascot: this.pmBox !== 'archive',
            palette: this.palette,
            enableAnimations: this.enableAnimations,
            onAction: () => {
              this.onComposePm();
            }
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        List() {
          ForEach(this.pmTopics, (pm: TopicSummary) => {
            ListItem() {
              TopicRow({
                topic: this.resolveLivePm(pm.id, pm),
                palette: this.palette,
                fontScale: this.fontScale,
                selected: this.isWideSplit && this.selectedTopicId === pm.id,
                isCompact: true,
                isWideSplit: this.isWideSplit,
                showDivider: !this.isPmLastById(pm.id),
                isVisitedRead: this.isPmVisitedRead(pm.id, pm),
                onOpenTopic: (t: TopicSummary) => {
                  this.showPmManagerSheet = false;
                  this.openPrivateMessageRow(t);
                },
                onInspectUser: (uname: string) => {
                  this.onInspectUser(uname);
                }
              })
            }
          }, (pm: TopicSummary) => 'pm_mgr_' + pm.id.toString())

          ListItem() {
            LinearPulseLoadingFooter({
              loading: this.pmLoading && this.pmTopics.length > 0,
              hasMore: this.pmHasMore,
              atEnd: !this.pmHasMore && !this.pmLoading,
              palette: this.palette,
              enableAnimations: this.enableAnimations,
              onLoadMore: () => {
                this.onLoadMorePm();
              }
            })
          }

          ListItem() {
            Row().height(Math.max(24, this.bottomClearanceVp))
          }
        }
        .layoutWeight(1)
        .width('100%')
        .backgroundColor(this.palette.cardSurface)
        .friction(HARMONY_LIST_FRICTION)
        .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
        .cachedCount(HARMONY_LIST_CACHED_COUNT)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .onReachEnd(() => {
          if (this.pmHasMore && !this.pmLoading) {
            this.onLoadMorePm();
          }
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.cardSurface)
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
        Column() {
        // 2 行式「消息」顶栏：Row 1 标题与操作按钮，Row 2 通知 / 私信 / 聊天 标签
        Column() {
          Row({ space: 8 }) {
            Text(LinDoCopy.TAB_MESSAGES)
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)

            Blank()

            if (!this.isLoggedIn) {
              Text('登录')
                .fontSize(13.5)
                .fontWeight(600)
                .fontColor(this.palette.activeChipText)
                .padding({ left: 10, right: 6, top: 6, bottom: 6 })
                .onClick(() => {
                  this.onRequireLogin();
                })
            } else {
              if (this.subTab === 'notifications') {
                if (this.countUnread() > 0 || this.globalUnreadCount > 0) {
                  Text(LinDoCopy.MSG_MARK_ALL_READ)
                    .fontSize(12.5)
                    .fontWeight(600)
                    .fontColor(this.palette.inkSecondary)
                    .padding({ left: 6, right: 6, top: 6, bottom: 6 })
                    .onClick(() => {
                      this.showMarkReadConfirm = true;
                    })
                }
              } else {
                Text(LinDoCopy.MSG_MANAGE_PM)
                  .fontSize(12.5)
                  .fontWeight(600)
                  .fontColor(this.palette.activeChipText)
                  .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                  .borderRadius(14)
                  .backgroundColor(this.palette.subtleSurface)
                  .onClick(() => {
                    this.openPmManagerSheet();
                  })

                Stack({ alignContent: Alignment.Center }) {
                  LinDoIcon({ name: 'Edit', sizeVp: 17, color: this.palette.inkPrimary })
                }
                .width(34)
                .height(34)
                .onClick(() => {
                  this.onComposePm();
                })
              }

              Stack({ alignContent: Alignment.Center }) {
                LinDoIcon({ name: 'Refresh', sizeVp: 18, color: this.palette.inkPrimary })
              }
              .width(34)
              .height(34)
              .onClick(() => {
                if (this.subTab === 'notifications') {
                  this.onRefreshNotifications();
                } else {
                  this.onRefreshPm();
                }
              })
            }
          }
          .width('100%')
          .height(44 + this.topAvoidVp)
          .padding({ left: 16, right: 12, top: this.topAvoidVp })
          .alignItems(VerticalAlign.Center)

          if (this.isLoggedIn) {
            Row({ space: 20 }) {
              this.topNavTabItem('notifications', LinDoCopy.MSG_TAB_NOTIFICATIONS)
              this.topNavTabItem('pm', LinDoCopy.MSG_TAB_PRIVATE_MESSAGES)
              this.topNavTabItem('chat', LinDoCopy.MSG_TAB_CHAT)
            }
            .width('100%')
            .height(38)
            .padding({ left: 16, right: 16 })
            .alignItems(VerticalAlign.Center)
          }
        }
        .width('100%')
        .backgroundColor(this.palette.isDark ? '#C2101217' : '#C7F4F6F8')
        .backgroundBlurStyle(BlurStyle.Thin, { colorMode: this.palette.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT })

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
        } else {
          this.pmBody()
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

      if (this.isLoggedIn && this.showPmManagerSheet) {
        Stack() {
          this.pmManagerSheet()
        }
        .width('100%')
        .height('100%')
        .transition(this.pushSheetTransition())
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
